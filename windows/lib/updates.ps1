# Windows Update filtering, rounds, preflight checks and restart resume lifecycle.
# Dot-sourced by windows-setup.ps1 (Windows PowerShell 5.1 compatible).

# Windows Update -----------------------------------------------------------
# Only filter this session's offers. Windows can also install drivers in the
# background independently of the Windows Update Agent (WUA) calls below.
function Get-WindowsUpdates {
  $session = New-Object -ComObject Microsoft.Update.Session -ErrorAction Stop
  $result = $session.CreateUpdateSearcher().Search('IsInstalled=0 and IsHidden=0')
  if ($result.ResultCode -ne 2) { throw "Incomplete Windows Update scan (result $($result.ResultCode))." }
  Select-WindowsUpdates $result.Updates
}

function Test-SkipDisplayUpdate($offer, $mainVendor, $gpuIds) {
  # Software-classified bundles can contain drivers. WUA installs the
  # bundle as a unit, so inspect its children before trusting its type.
  foreach ($child in $offer.BundledUpdates) {
    if (Test-SkipDisplayUpdate $child $mainVendor $gpuIds) { return $true }
  }
  if ($offer.Type -eq 1) { return $false }
  $class = "$($offer.DriverClass)".Trim()
  if ($class -in 'MEDIA','AudioEndpoint','Monitor','System','Net','Bluetooth','Firmware','USB') { return $false }
  if (-not $class -and $offer.Title -match '\b(Audio|MEDIA|Monitor)\b') { return $false }
  $id = "$($offer.DriverHardwareID)".Trim()
  $text = "$($offer.DriverManufacturer) $($offer.DriverProvider) $($offer.Title) $($offer.DriverModel)"
  $pci = if ($id -match '^(PCI\\VEN_[0-9A-F]{4}&DEV_[0-9A-F]{4})\b') { $Matches[1] }
  $amdId = $id -match '^PCI\\VEN_1002(&|$)'
  $amd = $amdId -or $text -match '\b(Advanced Micro Devices|AMD|ATI|Radeon)\b'
  $display = ($pci -and $gpuIds -contains $pci) -or $id -match '&CC_03[0-9a-f]{2,4}\b' -or
             $class -match '^(Display( adapters?)?|Grafikkarten?|\{4d36e968-e325-11ce-bfc1-08002be10318\})$' -or
             $text -match '\b(Display|Grafikkarten?|Radeon|GeForce|Quadro)\b'
  if ($nogpu -and $display) { return $true }
  if ($amd -and ($display -or ($amdId -and -not $class))) { return $true }
  if (-not $class -and $id -match '^PCI\\VEN_10DE\b' -and ($nogpu -or $mainVendor -eq 'NVIDIA')) { return $true }
  if (-not $display) { return $false }
  if ($mainVendor -eq 'NVIDIA') {
    if ($id -match '^PCI\\VEN_10DE\b' -or $text -match '\b(NVIDIA|GeForce|Quadro)\b') { return $true }
    return ($id -notmatch '^PCI\\VEN_[0-9A-F]{4}\b' -and $text -notmatch '\bIntel\b')
  }
  # Do not let an unidentified display offer replace the primary Radeon.
  return ($mainVendor -eq 'AMD' -and $id -notmatch '^PCI\\VEN_(8086|10DE)\b' -and $text -notmatch '\b(Intel|NVIDIA)\b')
}

function Test-ExcludedDriver($offer) {
  # The update catalog does not reliably distinguish chipset from board.
  if ($offer.Type -eq 2 -and ($nodrivers -or $nochipset -or $noboard -or $offer.DriverClass -eq 'Firmware')) { return $true }
  foreach ($child in $offer.BundledUpdates) {
    if (Test-ExcludedDriver $child) { return $true }
  }
  return $false
}

function Select-WindowsUpdates($offers) {
  $cards = @(Get-Gpus)
  $mainVendor = Get-MainGpuVendor $cards
  $gpuIds = @($cards | ForEach-Object {
    if ($_.Id -match '^(PCI\\VEN_[0-9A-F]{4}&DEV_[0-9A-F]{4})\b') { $Matches[1] }
  })
  $script:DisplayOffers = @()
  $drivers = [ordered]@{}
  $hardware = $null
  foreach ($u in $offers) {
    if (Test-SkipDisplayUpdate $u $mainVendor $gpuIds) {
      $script:DisplayOffers += $u.Title
      if ($Mode -eq 'apply') { Info "Skipping Windows Update display driver: $($u.Title)" }
      continue
    }
    if ($u.BrowseOnly -or (Test-ExcludedDriver $u)) { continue }
    # Feature upgrades (new Windows version) are left to Settings > Windows Update.
    # Matched by category id, because category names are translated.
    if (@($u.Categories | Where-Object { $_.CategoryID -eq '3689bdc8-b205-4af4-8d4a-a63924c5e9d5' }).Count) { continue }
    if ($u.Type -ne 2 -or -not $u.DriverHardwareID) { $u; continue }
    # Hardware IDs of different specificity can describe the same device.
    # Group only unambiguous aliases. WUA reevaluates applicability next scan.
    if ($null -eq $hardware) {
      $hardware = @{}
      foreach ($pnp in Get-CimInstance Win32_PnPEntity -Filter "Present=True" -ErrorAction Stop) {
        foreach ($id in $pnp.HardwareID) {
          if (-not $id) { continue }
          if ($hardware.ContainsKey($id)) { $hardware[$id] = $null }
          else { $hardware[$id] = $pnp.PNPDeviceID }
        }
      }
    }
    $id = $u.DriverHardwareID
    if ($hardware[$id]) { $id = $hardware[$id] }
    $key = "$($u.DriverClass)|$id"
    $drivers[$key] = @($drivers[$key] | Where-Object { $_ }) + $u
  }
  foreach ($group in $drivers.Values) {
    # Explicit expressions work on both WUA objects and PowerShell 5.1
    # dictionaries. The driver date takes priority over the version.
    $group | Sort-Object -Descending -Property @{
      Expression = { if ($_.DriverVerDate) { [datetime]$_.DriverVerDate } else { [datetime]::MinValue } }
    }, @{
      Expression = { ConvertTo-Version (($_.Title -split ' - ')[-1]) }
    } | Select-Object -First 1
  }
}
$script:WuPending = $null
function Get-WuPendingCached([switch]$Refresh) {
  if ($Refresh) { $script:WuPending = $null }
  if ($null -eq $script:WuPending) {
    $script:WuError = $null
    try { $script:WuPending = @(Get-WindowsUpdates) }
    catch { $script:WuPending = @(); $script:WuError = "Windows Update search failed: $($_.Exception.Message)" }
  }
  return $script:WuPending
}

function Test-RebootPending {
  (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
  (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
}

# Windows Update can offer more packages after any successful install or boot.
# Keep the counters across boots. No commands or installer paths come from JSON.
function New-UpdateProgress {
  [pscustomobject]@{
    StartTicks = [datetime]::UtcNow.Ticks; Boots = 0; Actions = @(); PendingInstall = $null
    Rounds = 0; Restarts = 0; Tried = @(); Boot = ''; Owner = ''; Options = ''
    RunId = [guid]::NewGuid().ToString('N'); Waiting = $false
    Driver = ''; Target = ''; TaskKey = $ResumeTask; WinGetRestarts = @(); PreviousDisplays = @(); TargetVersions = @()
    HadAdrenalin = $false
    DownloadFailures = @()
  }
}

function Get-UpdateBatch($updates) {
  $batch = @($updates | Where-Object { $_.Type -eq 1 })
  if (-not $batch.Count -and -not $nodrivers) {
    $batch = @($updates | Where-Object { $_.Type -eq 2 })
  }
  $exclusive = $batch | Where-Object { $_.InstallationBehavior.Impact -eq 2 } | Select-Object -First 1
  if ($exclusive) { return $exclusive }
  return $batch
}

function Save-InstallAttempt($progress, $updates) {
  foreach ($u in $updates) {
    $progress.Tried += "$($u.Identity.UpdateID)/$($u.Identity.RevisionNumber)"
  }
  $progress.Rounds++
  Register-UpdateResume $progress -Checkpoint
}

function Install-UpdateBatch($batch, $progress) {
  $session = New-Object -ComObject Microsoft.Update.Session -ErrorAction Stop
  $coll = New-Object -ComObject Microsoft.Update.UpdateColl -ErrorAction Stop
  foreach ($u in $batch) {
    Info $u.Title
    if (-not $u.EulaAccepted) { $u.AcceptEula() }
    [void]$coll.Add($u)
  }
  $dl = $session.CreateUpdateDownloader()
  $dl.Updates = $coll
  $download = $dl.Download()
  $attempts = @()
  $ready = New-Object -ComObject Microsoft.Update.UpdateColl -ErrorAction Stop
  for ($i = 0; $i -lt $coll.Count; $i++) {
    $u = $coll.Item($i)
    if ($u.IsDownloaded) { [void]$ready.Add($u); $attempts += $u }
    else {
      $progress.DownloadFailures += "$($u.Identity.UpdateID)/$($u.Identity.RevisionNumber)"
      Warn ('Download failed for {0} (0x{1:X8}). Will rescan.' -f $u.Title, $download.GetUpdateResult($i).HResult) }
  }
  if ($ready.Count -lt $coll.Count) { Register-UpdateResume $progress -Checkpoint }
  if (-not $ready.Count) { return $false }
  $installer = $session.CreateUpdateInstaller()
  $installer.Updates = $ready
  if ($installer.IsBusy) { throw 'Another installer started during download. Retry setup after it finishes.' }
  if ($installer.RebootRequiredBeforeInstallation -or (Test-RebootPending)) { return $true }
  # No installation attempt is consumed by a download, busy installer or reboot.
  Save-InstallAttempt $progress $attempts
  $result = $installer.Install()
  $restart = [bool]$result.RebootRequired
  for ($i = 0; $i -lt $ready.Count; $i++) {
    $item = $result.GetUpdateResult($i)
    if ($item.RebootRequired) { $restart = $true }
    if ($item.ResultCode -eq 2) {
      Add-RunAction $progress 'Windows updates' $ready.Item($i).Identity.UpdateID
      Info "Installed $($ready.Item($i).Title)"
    }
    else { Warn ('Update failed for {0} (0x{1:X8}). Will rescan.' -f $ready.Item($i).Title, $item.HResult) }
  }
  # The next scan omits successful and superseded updates. A failed sibling
  # must never hide a successful update's restart request.
  Register-UpdateResume $progress -Checkpoint
  if ($result.ResultCode -ne 2) { Warn "Windows Update result $($result.ResultCode). Checking again." }
  return $restart
}

function Test-StorageBudget($systemFree, $folderFree, [bool]$sameDrive) {
  # Minimum working room only. Selected games, tools and updates can need more.
  $work = if ($nodrivers -or $nogpu) { 512MB } else { 3GB }
  $os = if ('buildtools' -in $scope.Picks) { 6GB } elseif (-not $noupdate) { 3GB } else { 1GB }
  if ($sameDrive) { $os += $work }
  if ($systemFree -lt $os -or $folderFree -lt $work) {
    throw "Low disk space. Allow at least $($os / 1GB) GB on the system drive and $($work / 1GB) GB in the setup folder (included if on the same drive)."
  }
}

function Test-DriverInstallerBusy($parent, $since) {
  # AMD and NVIDIA launchers can exit before a child installer finishes.
  # Exclude persistent control panels, services and tray processes.
  $workers = Get-CimInstance Win32_Process -Filter "Name LIKE '%setup%' OR Name LIKE '%install%' OR Name='msiexec.exe' OR Name LIKE '%-whql.exe'" -ErrorAction Stop
  foreach ($worker in $workers) {
    if ($worker.CreationDate -lt $since) { continue }
    if ($worker.ParentProcessId -eq $parent -or $worker.Name -match '^AMD.*(Setup|Installer)' -or
        $worker.Name -match '^\d{3}\.\d{2}-(desktop|notebook)-.*-whql\.exe$' -or
        $worker.ExecutablePath -match '\\NVIDIA\\DisplayDriver\\|\\NVIDIA Corporation\\(Downloader|Installer2)\\|\\nvidia-\d+\.\d+\\' -or
        $worker.ExecutablePath -match '\\AMD\\|\\AMD_Chipset' -or
        ($worker.Name -eq 'msiexec.exe' -and $worker.CommandLine -match '(?i)\\AMD\\|chipset')) { return $true }
  }
  return $false
}

function Test-SetupDrives {
  $folder = [IO.Path]::GetPathRoot($ScriptDir)
  if ($folder -notmatch '^[a-z]:\\$') { throw 'Extract setup to a local drive before running it.' }
  $system = [IO.DriveInfo]::new($env:SystemDrive)
  $work = [IO.DriveInfo]::new($folder)
  $estimate = Get-StorageEstimate $scope
  if ($system.Name -eq $work.Name) {
    $estimate += $(if ($nodrivers -or $nogpu) { 512MB } else { 3GB })
  }
  if ($system.AvailableFreeSpace -lt $estimate) {
    Warn "Below the fresh setup estimate of $($estimate / 1GB) GiB on the system drive. Existing apps may need less."
  }
  Test-StorageBudget $system.AvailableFreeSpace $work.AvailableFreeSpace ($system.Name -eq $work.Name)
}

function Invoke-Preflight {
  Test-SetupDrives
  # The sign-in task can run while services are still coming up. Limit the
  # wait and keep the checkpoint intact if the problem persists.
  $recovering = $resume -or $pendingResume
  $limit = if ($recovering) { 60 } else { 12 }
  for ($i = 0; ; $i++) {
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\InProgress') {
      $reason = 'Windows Installer is busy.'
      if (-not $recovering) { throw "$reason Finish the current installation first." }
    } elseif (-not $nodrivers -and (Test-DriverInstallerBusy -1 ([datetime]::MinValue))) {
      $reason = 'A driver installer is still running.'
      if (-not $recovering) { throw "$reason Wait for it to finish." }
    } elseif (($noupdate -and $noapps -and $nodrivers) -or (Test-NetworkReady)) {
      return
    } else { $reason = 'No active network connection.' }
    if ($i -ge $limit) { throw "$reason Resolve the problem and rerun the same command." }
    if ($i % 6 -eq 0) { Info "$reason Waiting before retrying." }
    Start-Sleep -Seconds 5
  }
}

function Test-NetworkReady { [Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable() }

function Test-UpdateBusy {
  $session = New-Object -ComObject Microsoft.Update.Session -ErrorAction Stop
  return $session.CreateUpdateInstaller().IsBusy
}

function Wait-UpdateIdle {
  for ($wait = 0; (Test-UpdateBusy); $wait++) {
    if ($wait -ge 120) { throw 'Another Windows Update installation is still running after one hour.' }
    Info "Waiting for Windows Update to finish ($wait of 120 half-minute waits)."
    Start-Sleep -Seconds 30
  }
}

function Assert-DriverReady {
  Wait-UpdateIdle
  if (Test-RebootPending) {
    throw 'Windows needs a restart before driver installation. Restart and sign in, then rerun the same command if needed.'
  }
}

function Invoke-UpdateRounds($progress) {
  $ErrorActionPreference = 'Stop'
  $races = 0
  while ($true) {
    Wait-UpdateIdle
    if (Test-RebootPending) { return 'restart' }
    for ($retry = 0; ; $retry++) {
      try {
        if (-not (Test-NetworkReady)) { throw 'No network connection.' }
        $updates = @(Get-WindowsUpdates)
        break
      } catch {
        if ($retry -ge 15) { throw }
        Warn "Scan failed. Retry $($retry + 1) of 15 in 20 seconds. $($_.Exception.Message)"
        Start-Sleep -Seconds 20
      }
    }
    if (Test-UpdateBusy) {
      if (++$races -gt 12) { throw 'Windows Update repeatedly started during the scan. Retry later.' }
      continue
    }
    if (Test-RebootPending) { return 'restart' }
    $batch = @(Get-UpdateBatch $updates)
    if (-not $batch.Count) { return 'ready' }
    if ($progress.Rounds -ge 12) { throw 'Stopped after 12 Windows Update rounds. Check Windows Update in Settings.' }
    foreach ($u in $batch) {
      $key = "$($u.Identity.UpdateID)/$($u.Identity.RevisionNumber)"
      if (@($progress.Tried -eq $key).Count -ge 2) {
        throw "Windows repeatedly offered $($u.Title). Check Windows Update in Settings."
      }
      if (-not $u.IsDownloaded -and @($progress.DownloadFailures -eq $key).Count -ge 3) {
        throw "Three downloads failed for $($u.Title). Check Windows Update in Settings."
      }
    }
    $kind = if ($batch[0].Type -eq 1) { 'system' } else { 'driver' }
    Info "Preparing round $($progress.Rounds + 1) with $($batch.Count) $kind update(s)"
    if (Install-UpdateBatch $batch $progress) { return 'restart' }
  }
}

function Get-BootStamp {
  (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime.ToFileTimeUtc().ToString()
}

function Get-ResumeTaskName {
  $sha = [Security.Cryptography.SHA256]::Create()
  try {
    $bytes = [Text.Encoding]::UTF8.GetBytes("$ResumeOwner|$($SetupScript.ToLowerInvariant())")
    'PC-Setup-Resume-' + ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').Substring(0, 20)
  } finally { $sha.Dispose() }
}

function Get-ResumeTask {
  $task = Get-ScheduledTask -TaskPath '\' -ErrorAction Stop | Where-Object { $_.TaskName -eq $ResumeTask }
  if ($task -and $task.Description -ne $ResumeDescription) { throw "Unrelated task named $ResumeTask. Check Task Scheduler." }
  return $task
}

function Remove-UpdateResume {
  if (Get-ResumeTask) {
    Unregister-ScheduledTask -TaskName $ResumeTask -TaskPath '\' -Confirm:$false -ErrorAction Stop
  }
  if (Test-Path -LiteralPath $ResumeFile -PathType Leaf) {
    Remove-Item -LiteralPath $ResumeFile -Force -ErrorAction Stop
  }
}

function Read-UpdateProgress([switch]$Inspect) {
  $saved = Get-Content -LiteralPath $ResumeFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
  if ($saved.Owner -ne $ResumeOwner -or $saved.Options -ne $SetupOptions -or
      ($saved.TaskKey -and $saved.TaskKey -ne $ResumeTask) -or
      "$($saved.Restarts)" -notmatch '^[0-6]$' -or "$($saved.Rounds)" -notmatch '^([0-9]|1[012])$' -or
      $saved.RunId -notmatch '^[a-f0-9]{32}$' -or $saved.Waiting -isnot [bool] -or
      $saved.Driver -notin '', 'chipset', 'graphics' -or -not $saved.Boot -or $null -eq $saved.Tried) {
    throw 'Resume details differ. Use the same account and flags or run -cancelresume.'
  }
  if ($saved.Driver -and -not ($saved.Target -as [version])) { throw 'Invalid driver checkpoint.' }
  if ($saved.Driver -eq 'graphics' -and (-not $saved.PreviousDisplays -or
      ($saved.PreviousAdrenalin -and -not ($saved.PreviousAdrenalin -as [version])) -or
      @($saved.TargetVersions | Where-Object { -not ($_ -as [version]) }).Count -or
      @($saved.PreviousDisplays | Where-Object { $_.Version -and -not ($_.Version -as [version]) }).Count -or
      @($saved.PreviousDisplays | Where-Object { $_.Id -notmatch '^PCI\\VEN_1002&DEV_[0-9A-F]{4}\b' }).Count)) {
    throw 'Invalid Radeon checkpoint.'
  }
  if ($saved.PSObject.Properties['HadAdrenalin'] -and $saved.HadAdrenalin -isnot [bool]) {
    throw 'Invalid Adrenalin checkpoint.'
  }
  if ($saved.BluetoothAttempt -and ($saved.BluetoothAttempt.Id -notmatch '^USB\\VID_[0-9A-F]{4}&PID_[0-9A-F]{4}\b' -or
      -not ($saved.BluetoothAttempt.Version -as [version]))) { throw 'Invalid Bluetooth checkpoint.' }
  if ($saved.PSObject.Properties['WinGetRestarts'] -and
      ($saved.WinGetRestarts -isnot [array] -or $saved.WinGetRestarts.Count -gt 6 -or
       @($saved.WinGetRestarts | Where-Object { $_ -notmatch '^[a-z0-9._+-]+$' }).Count)) {
    throw 'Invalid WinGet restart history.'
  }
  if (($saved.Driver -and $nodrivers) -or ($saved.Driver -eq 'graphics' -and $nogpu) -or
      ($saved.Driver -eq 'chipset' -and $nochipset) -or ($saved.BluetoothAttempt -and $noboard)) {
    throw 'Driver checkpoint conflicts with the selected mode.'
  }
  if (-not $Inspect -and $saved.Waiting -and $saved.Boot -eq (Get-BootStamp)) {
    throw 'Still waiting for a restart. Restart Windows and sign in again.'
  }
  if (-not $saved.PSObject.Properties['HadAdrenalin']) {
    # Old checkpoints cannot prove a new app installation.
    $saved | Add-Member -NotePropertyName HadAdrenalin -NotePropertyValue $true
  }
  if (-not $saved.PSObject.Properties['PendingInstall']) {
    $saved | Add-Member -NotePropertyName PendingInstall -NotePropertyValue $null
  }
  $job = $saved.PendingInstall
  if ($job -and ($saved.Driver -or $job.Id -notmatch '^[a-z0-9._+-]+$' -or
      $job.Group -notin 'Drivers','Apps installed','Apps updated' -or
      ($job.Group -eq 'Drivers' -and ($job.Id -ne 'NVIDIA' -or $nogpu -or $nodrivers -or -not ($job.Version -as [version]))))) {
    throw 'Invalid installer checkpoint.'
  }
  if ($job.DeviceId -and ($job.Id -ne 'NVIDIA' -or $job.DeviceId -notmatch '^PCI\\VEN_10DE&DEV_[0-9A-F]{4}\b')) {
    throw 'Invalid NVIDIA adapter checkpoint.'
  }
  if (-not $saved.PSObject.Properties['StartTicks']) {
    $saved | Add-Member -NotePropertyName StartTicks -NotePropertyValue ([datetime]::UtcNow.Ticks)
    $saved | Add-Member -NotePropertyName Boots -NotePropertyValue 0
  }
  if (-not ($saved.StartTicks -as [long]) -or $saved.StartTicks -lt 1 -or
      "$($saved.Boots)" -notmatch '^[0-9]{1,6}$' -or
      ($saved.PSObject.Properties['Actions'] -and $saved.Actions -isnot [array])) {
    throw 'Invalid run history.'
  }
  foreach ($field in 'Actions','DownloadFailures','PreviousDisplays','TargetVersions','WinGetRestarts') {
    if (-not $saved.PSObject.Properties[$field]) {
      $saved | Add-Member -NotePropertyName $field -NotePropertyValue @()
    }
  }
  return $saved
}

function Get-ResumeArguments {
  ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -resume {1}' -f $SetupScript, $SetupOptions).TrimEnd()
}
function Test-ResumeAccount($user) {
  if (-not $user) { return $false }
  if ($user -eq $ResumeOwner) { return $true }
  try {
    return ([Security.Principal.NTAccount]::new($user).Translate([Security.Principal.SecurityIdentifier]).Value -eq $ResumeOwner)
  } catch { return $false }
}
function Test-ResumeReady($progress, [switch]$IgnoreExpiry) {
  if (-not (Test-Path -LiteralPath $ResumeFile -PathType Leaf)) { return $false }
  $saved = Read-UpdateProgress -Inspect
  $task = Get-ResumeTask
  if ($saved.RunId -ne $progress.RunId -or -not $task -or $task.State -notin 'Ready','Running',3,4 -or
      $task.Settings.Enabled -ne $true -or -not (Test-Path -LiteralPath $SetupScript -PathType Leaf) -or
      @($task.Actions).Count -ne 1 -or @($task.Triggers).Count -ne 1) { return $false }
  $action = @($task.Actions)[0]
  $trigger = @($task.Triggers)[0]
  if ($action.Execute -ne "$PSHOME\powershell.exe" -or "$($action.Arguments)".TrimEnd() -cne (Get-ResumeArguments) -or
      $trigger.Delay -ne 'PT30S' -or
      $trigger.CimClass.CimClassName -ne 'MSFT_TaskLogonTrigger' -or $trigger.Enabled -ne $true -or
      $task.Principal.LogonType -notin 'Interactive',3 -or $task.Principal.RunLevel -notin 'Limited',0 -or
      -not (Test-ResumeAccount $trigger.UserId) -or -not (Test-ResumeAccount $task.Principal.UserId)) { return $false }
  # Leave enough time for shutdown, boot, sign-in and the delayed trigger.
  try {
    $now = [datetimeoffset]::Now
    if ($trigger.StartBoundary -and [datetimeoffset]$trigger.StartBoundary -gt $now) { return $false }
    if (-not $trigger.EndBoundary) { return $false }
    $end = [datetimeoffset]$trigger.EndBoundary
    return ($IgnoreExpiry -or $end -gt $now.AddMinutes(10))
  } catch { return $false }
}

function Save-UpdateProgress($progress, [switch]$Create) {
  # Write on the same volume so an interrupted checkpoint leaves the old
  # complete record available. Replace fails if cancellation removed it.
  $temp = "$ResumeFile.$([guid]::NewGuid().ToString('N')).tmp"
  try {
    [IO.File]::WriteAllText($temp, ($progress | ConvertTo-Json -Depth 5 -Compress))
    if ($Create) { [IO.File]::Move($temp, $ResumeFile) }
    else { [IO.File]::Replace($temp, $ResumeFile, [NullString]::Value) }
  } finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
  }
}

function Register-UpdateResume($progress, [switch]$Checkpoint, [switch]$Recover) {
  $ErrorActionPreference = 'Stop'
  if (-not (Test-DesktopOwner)) { throw 'Run setup from your own signed-in administrator account to resume.' }
  if (-not $Checkpoint) {
    if ($progress.Restarts -ge 6) { throw 'Stopped after six restarts. Review update and driver results before using -cancelresume.' }
    $progress.Restarts++
  }
  $progress.Waiting = -not $Checkpoint
  $progress.Boot = Get-BootStamp
  $existing = [bool]$progress.Owner
  if ($existing) {
    if (Test-ResumeReady $progress) {
      Save-UpdateProgress $progress
      return
    }
    # Only a manual relaunch can recover a missing or expired task. Never
    # recreate a task during a countdown or after explicit cancellation.
    if (-not $Recover -or -not $Checkpoint -or $resume -or
        -not (Test-Path -LiteralPath $SetupScript -PathType Leaf)) {
      throw 'Resume cancelled or unavailable. Check Task Scheduler.'
    }
    $saved = Read-UpdateProgress -Inspect
    if ($saved.RunId -ne $progress.RunId -or $saved.TaskKey -ne $ResumeTask) {
      throw 'Resume state changed or belongs to an older setup folder. Check the original task before retrying.'
    }
    if (Get-ResumeTask) {
      if (-not (Test-ResumeReady $progress -IgnoreExpiry)) { throw 'Resume task changed. Inspect Task Scheduler.' }
      Unregister-ScheduledTask -TaskName $ResumeTask -TaskPath '\' -Confirm:$false -ErrorAction Stop
    }
    Info 'Restoring the sign-in task from validated setup progress.'
  }
  $progress | Add-Member -NotePropertyName TaskKey -NotePropertyValue $ResumeTask -Force
  $progress.Owner = $ResumeOwner
  $progress.Options = $SetupOptions
  $action = New-ScheduledTaskAction -Execute "$PSHOME\powershell.exe" -Argument (Get-ResumeArguments)
  $principal = New-ScheduledTaskPrincipal -UserId $ResumeOwner -LogonType Interactive -RunLevel Limited
  $trigger = New-ScheduledTaskTrigger -AtLogOn -User $ResumeOwner
  $trigger.Enabled = $true
  $trigger.Delay = 'PT30S'
  $trigger.EndBoundary = (Get-Date).AddDays(7).ToString('s')
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -DeleteExpiredTaskAfter (New-TimeSpan -Minutes 5)
  Save-UpdateProgress $progress -Create:(-not $existing)
  try {
    Register-ScheduledTask -TaskName $ResumeTask -TaskPath '\' -Description $ResumeDescription -Action $action -Trigger $trigger -Settings $settings -Principal $principal | Out-Null
  } catch {
    if (-not $existing) { Remove-Item -LiteralPath $ResumeFile -Force -ErrorAction SilentlyContinue }
    throw
  }
}

function Confirm-UpdateRestart {
  & "$env:SystemRoot\System32\choice.exe" /C PR /T 60 /D R /M 'P = postpone, R = restart now' | Out-Host
  return ($LASTEXITCODE -eq 2)
}

function Restart-AfterUpdates {
  # A nonzero shutdown timeout would force-close applications.
  & "$env:SystemRoot\System32\shutdown.exe" /r /t 0
  if ($LASTEXITCODE -ne 0) { Warn 'Restart Windows manually to continue.' }
}

function Request-UpdateRestart($progress) {
  $ErrorActionPreference = 'Stop'
  Write-Host (Get-RunSummary $progress)
  Info 'Restart and sign in to the same account. Accept the setup prompt to continue.'
  if ($norestart -or $noupdate) { Info 'Automatic restart disabled. Restart Windows when ready.'; return }
  Wait-UpdateIdle
  if (-not (Test-ResumeReady $progress)) { Warn 'Resume unavailable. Automatic restart cancelled.'; return }
  Warn 'Save your work. Windows will restart in 60 seconds. Press P to postpone.'
  if (-not (Confirm-UpdateRestart)) { Info 'Restart postponed.'; return }
  # Never restart silently after a long wait. Require a manual restart if
  # servicing began again, or if the sign-in task disappeared during the timer.
  if ((Test-UpdateBusy) -or -not (Test-ResumeReady $progress)) {
    Warn 'Automatic restart cancelled. Wait for updates to finish, then check resume status before restarting manually.'
    return
  }
  Restart-AfterUpdates
}

function Clear-RunDownloads {
  if (-not $script:OwnDownloads) { return }
  if ($script:KeepDownloads) { Warn "Kept installer files in $Downloads. Remove this folder once installers finish."; return }
  try {
    Remove-Item -LiteralPath $Downloads -Recurse -Force -ErrorAction Stop
    if ($createdRoot) {
      try { [IO.Directory]::Delete($DownloadRoot) } catch { Warn "Kept $DownloadRoot" }
    }
  } catch { Warn "Cleanup incomplete for $Downloads. $($_.Exception.Message)" }
}
