# Windows setup signed downloads, driver recovery, app and GPU installers.
# Dot-sourced by windows-setup.ps1 (Windows PowerShell 5.1 compatible).

# Downloads a file and checks its digital signature, so a blocked download (a web
# page instead of the installer) or a tampered file is never run.
function Get-Installer($url, $signer, $name) {
  if (-not $name) { $name = ($url -split '[/?=&]')[-1] }
  if ($name -notmatch '\.exe$') { $name += '.exe' }
  $out = Join-Path $Downloads $name
  if (-not (Test-Path $out)) {
    try { Invoke-VendorRequest $url $out }
    catch { Warn "Download failed: $($_.Exception.Message)"; return $null }
  }
  # A real installer starts with "MZ"; anything else is a web page the server sent instead.
  $head = [byte[]]::new(2)
  $fs = [IO.File]::OpenRead($out); try { [void]$fs.Read($head, 0, 2) } finally { $fs.Close() }
  if ($head[0] -ne 0x4D -or $head[1] -ne 0x5A) {
    Warn "$name download was blocked (the server sent a web page, not the installer). Use the vendor page instead."
    Remove-Item $out -Force -ErrorAction SilentlyContinue
    return $null
  }
  $sig = Get-AuthenticodeSignature $out
  if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch $signer) {
    Warn "$name is not a valid installer signed by $signer (got: $($sig.Status))"
    Remove-Item $out -Force -ErrorAction SilentlyContinue
    return $null
  }
  return $out
}

# Wait for the process and any driver setup workers. Leave files in place and
# stop setup on timeout. Tray apps and launchers can outlive their installer.
$InstallerOk = @(0, 3010, 1641)   # 3010/1641 = done, reboot needed
function Invoke-Installer($file, $arguments, $workDir, $timeoutSec = 1800, [switch]$Minimized, [switch]$Driver) {
  $started = (Get-Date).AddSeconds(-1)
  $params = @{ FilePath = $file; PassThru = $true; ErrorAction = 'Stop' }
  if ($arguments) { $params.ArgumentList = $arguments }
  if ($workDir) { $params.WorkingDirectory = $workDir }
  if ($Minimized) { $params.WindowStyle = 'Minimized' }
  try { $proc = Start-Process @params } catch { Warn "could not start $file : $($_.Exception.Message)"; return $null }
  $script:KeepDownloads = $true
  $null = $proc.Handle
  if (-not $proc.WaitForExit($timeoutSec * 1000)) { throw "Still running after $timeoutSec seconds. Check $file before retrying." }
  if ($proc.ExitCode -eq 1641 -and -not $Driver -and -not $progress.PendingInstall) {
    throw 'Installer initiated a restart. Rerun setup after signing in.'
  }
  if ($Driver -and $proc.ExitCode -ne 1641) {
    Wait-DriverInstaller $proc.Id $started ($started.AddSeconds($timeoutSec + 10))
  }
  if ($proc.ExitCode -ne 1641) { $script:KeepDownloads = $false }
  if ($InstallerOk -contains $proc.ExitCode -and $proc.ExitCode -ne 0) { $script:NeedReboot = $true }
  return $proc.ExitCode
}

# Only support explicit USB models in the manufacturer's x64 sections.
# PnPUtil /install can update every matching device, including siblings
# outside the list in AsusSetup.ini. Reject ambiguous or broader models.
function Get-BluetoothProvider($name) {
  # Only normalize common suffixes. Never accept a different vendor.
  ("$name" -replace '(?i)[,\s]+(Inc|Corp|Corporation|Ltd)\.?$', '').Trim()
}

# USB devices normally expose both forms. Never discard an interface or
# manufacture a revision when Windows only reports the shorter form.
function Get-BluetoothIds($ids) {
  foreach ($id in $ids) {
    if (-not $id) { continue }
    $id
    if ($id -match '&REV_[0-9A-F]{4}(?=&MI_|$)') { $id -replace '&REV_[0-9A-F]{4}(?=&MI_|$)', '' }
  }
}

function Get-BluetoothInf($dir, $target, $ids, $want) {
  # Some ASUS INIs omit models or list only a revision-specific alias.
  # Respect any listed interface/revision for this VID/PID. Always require
  # an exact Windows hardware ID in the signed INF itself.
  if ($target.Id -notmatch '^(USB\\VID_[0-9A-F]{4}&PID_[0-9A-F]{4})\b') { return }
  $baseId = $Matches[1]
  $listed = @($ids | Where-Object { $_ -eq $baseId -or $_ -like "$baseId&*" })
  $exact = @(Get-BluetoothIds $target.Hw | Where-Object { $_ -eq $baseId -or $_ -like "$baseId&*" })
  if ($listed.Count -and -not @($exact | Where-Object { $listed -contains $_ }).Count) { return }
  if (-not $exact.Count -or -not $want) { return }
  foreach ($inf in Get-ChildItem -LiteralPath $dir -Filter '*.inf' -Recurse -File -ErrorAction Stop) {
    $sections = @{}
    $section = ''
    foreach ($line in Get-Content -LiteralPath $inf.FullName -ErrorAction Stop) {
      $line = ($line -split ';',2)[0].Trim()
      if ($line -match '^\[([^\]]+)\]$') { $section = $Matches[1]; continue }
      if ($line -and $section) {
        if (-not $sections[$section]) { $sections[$section] = New-Object System.Collections.Generic.List[string] }
        $sections[$section].Add($line)
      }
    }
    $version = @{}
    foreach ($line in $sections['Version']) {
      if ($line -match '^([\w.]+)\s*=\s*(.+)$') { $version[$Matches[1]] = $Matches[2].Trim('"') }
    }
    if ($version.Class -ne 'Bluetooth' -or $version.ClassGuid -ne '{e0cbf06c-cd8b-4647-bb8a-263b43f0f974}' -or
        (ConvertTo-Version ($version.DriverVer -split ',')[-1]) -ne $want) { continue }
    $provider = $version.Provider
    if ($provider -match '^%([^%]+)%$') {
      $key = [regex]::Escape($Matches[1])
      $provider = $null
      foreach ($line in $sections['Strings']) {
        if ($line -match "^$key\s*=\s*(.+)$") { $provider = $Matches[1].Trim('"'); break }
      }
    }
    $provider = Get-BluetoothProvider $provider
    if (-not $provider -or $provider -match '^Microsoft\b') { continue }
    $catalog = $version['CatalogFile.NTamd64']
    if (-not $catalog) { $catalog = $version.CatalogFile }
    if ($catalog -notmatch '^[\w.-]+\.cat$') { continue }

    $models = @()
    $unsupported = $false
    foreach ($maker in $sections['Manufacturer']) {
      if ($maker -notmatch '^[^=]+=\s*([\w.-]+)\s*,(.+)$') { $unsupported = $true; break }
      $base = $Matches[1]
      foreach ($platform in $Matches[2].Split(',')) {
        if ($platform.Trim() -notmatch '^NTamd64(\.[0-9.]*)?$') { $unsupported = $true; break }
        foreach ($line in $sections["$base.$($platform.Trim())"]) {
          if ($line -notmatch '^[^=]+=\s*[\w.-]+\s*,\s*(USB\\VID_[0-9A-F]{4}&PID_[0-9A-F]{4}(?:&REV_[0-9A-F]{4})?(?:&MI_[0-9A-F]{2})?)$') {
            $unsupported = $true
            break
          }
          $models += $Matches[1]
        }
      }
    }
    if ($unsupported -or -not @($exact | Where-Object { $models -contains $_ }).Count) { continue }
    $others = @(Get-DeviceInventory | Where-Object { $_.Id -ne $target.Id } |
      ForEach-Object { Get-BluetoothIds $_.Hw; Get-BluetoothIds $_.Compatible } | Where-Object { $_ -and $models -contains $_ })
    if ($others.Count) { continue }
    # The ASUS archive hash covers the INF and payload. Windows also checks
    # package membership against the signed catalog when staging the driver.
    $cat = Join-Path $inf.DirectoryName $catalog
    if ((Get-AuthenticodeSignature -LiteralPath $cat -ErrorAction Stop).Status -eq 'Valid') {
      [pscustomobject]@{
        Name = $inf.Name; FullName = $inf.FullName; Provider = $provider
        Hash = (Get-FileHash -LiteralPath $inf.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
        HardwareId = ($exact | Where-Object { $models -contains $_ } | Select-Object -First 1)
      }
    }
  }
}

function Test-BluetoothBinding($device, $attempt) {
  # Windows publishes third-party INFs as oemNN.inf. Compare file content,
  # never a filename or command taken from the resume file.
  if (-not $attempt.Provider -or "$($attempt.InfHash)" -notmatch '^[a-f0-9]{64}$' -or
      $device.Inf -notmatch '^oem\d+\.inf$' -or
      (Get-BluetoothProvider $device.Provider) -ne $attempt.Provider) { return $false }
  $published = Join-Path $env:SystemRoot "INF\$($device.Inf)"
  try { return (Get-FileHash -LiteralPath $published -Algorithm SHA256 -ErrorAction Stop).Hash -eq $attempt.InfHash }
  catch { return $false }
}

function Confirm-BluetoothRecovery($attempt) {
  # Staging a package can return success without changing the active driver.
  for ($i = 0; $i -lt 5; $i++) {
    if ($i) { Start-Sleep -Seconds 2 }
    $script:DevInv = $null
    $script:AsusStatus = $null
    $d = Get-DeviceInventory | Where-Object { $_.Id -eq $attempt.Id } | Select-Object -First 1
    if ($d.Present -eq $true -and $d.Class -eq 'Bluetooth' -and $d.Problem -eq 0 -and
        $d.Signed -eq $true -and $d.Provider -and $d.Provider -notmatch '^Microsoft\b' -and
        $d.Version -ge [version]$attempt.Version -and (Test-BluetoothBinding $d $attempt)) {
      Add-RunAction $progress 'Installer completions' "Bluetooth $($attempt.Version)"
      Add-RunAction $progress 'Drivers' "Bluetooth $($attempt.Version)"
      Info "Verified Bluetooth adapter: $($d.Name), $($d.Provider) $($d.Version)"
      return
    }
  }
  Fail 'Bluetooth recovery unverified. Restart and check the adapter in Device Manager before retrying.'
}

function Invoke-BluetoothRecovery($package, $dir, $ids, $want, $handled, $progress, [switch]$Probe) {
  # Recheck after the download. Never rely on cached IDs or a device that
  # Windows may have fixed, removed or disabled in the meantime.
  $script:DevInv = $null
  $devices = @(Find-Devices $ids)
  if ($Probe -and -not $devices.Count) { $devices = @(Get-BluetoothTarget $package) }
  if (-not (Test-BluetoothTarget $package $devices)) {
    Warn 'Bluetooth device changed during setup. Skipping recovery.'
    return $false
  }
  $target = $devices[0]
  if ($handled.ContainsKey($target.Id) -or $progress.BluetoothAttempt) { return $false }
  try {
    $infs = @(Get-BluetoothInf $dir $target $ids $want)
    if ($Probe -and -not $infs.Count) { return $false }
    if ($infs.Count -ne 1) { throw 'No unique, signed Bluetooth INF matched the hardware.' }
  } catch {
    $script:Manual.Add("Bluetooth Code 43: $($_.Exception.Message) Check Device Manager.")
    return $false
  }
  $handled[$target.Id] = $true
  if ($Probe) { Save-AsusMetadata $package @($infs[0].HardwareId) $want }
  $attempt = @{ Id = $target.Id; Version = "$want"; Provider = $infs[0].Provider; InfHash = $infs[0].Hash }
  Assert-DriverReady
  Add-RunAction $progress 'Installer attempts' "Bluetooth $want"
  $progress | Add-Member -NotePropertyName BluetoothAttempt -NotePropertyValue $attempt
  Register-UpdateResume $progress -Checkpoint
  Info "Bluetooth Code 43: installing $($infs[0].Name) $want with PnPUtil."
  $exe = Join-Path $env:SystemRoot 'System32\pnputil.exe'
  $rc = Invoke-Installer $exe ('/add-driver "' + $infs[0].FullName + '" /install') $dir 300 -Driver
  $script:DevInv = $null
  $script:AsusStatus = $null
  if ($rc -in 3010,1641) {
    Register-UpdateResume $progress
    if ($rc -eq 3010) { Request-UpdateRestart $progress }
    return $true
  }
  if ($null -eq $rc) { Fail 'Could not start PnPUtil for Bluetooth recovery.' }
  elseif ($rc -ne 0) { Fail "Bluetooth Code 43: PnPUtil failed (exit $rc). Check Device Manager." }
  else { Confirm-BluetoothRecovery $attempt }
  return $false
}

function Wait-DriverInstaller($parent, $since, $deadline) {
  $idle = 0
  while ($idle -lt 3) {
    if ((Get-Date) -ge $deadline) { throw 'Driver installer timed out. Check running installers before retrying.' }
    Start-Sleep -Seconds 2
    if (Test-DriverInstallerBusy $parent $since) { $idle = 0 } else { $idle++ }
  }
}

function Test-AmdCompletion($progress) {
  if ($progress.Driver -eq 'chipset') {
    $chip = Get-AmdChipsetInstalled
    return [bool]($chip -and $chip -ge [version]$progress.Target)
  }
  $appChanged = $false
  if (-not $noapps -or $IncludeAdrenalin) {
    $software = Get-AmdSoftwareInstalled
    if (-not $software -or $software -lt [version]$progress.Target -or
        ($progress.PreviousAdrenalin -and $software -lt [version]$progress.PreviousAdrenalin)) { return $false }
    $previous = $progress.PreviousAdrenalin -as [version]
    $appChanged = $progress.HadAdrenalin -eq $false -or ($previous -and $software -gt $previous)
  }
  # Compare the same physical adapters against the release requested before
  # launch. A catalog update between boots must not change the target.
  $release = @{ StoreVersions = @($progress.TargetVersions | Where-Object { $_ } | ForEach-Object { [version]$_ }) }
  $primary = @(Get-AmdDisplays $release | Where-Object { -not $_.Secondary })
  if (-not $primary.Count -or -not $progress.PreviousDisplays) { return $false }
  foreach ($old in $progress.PreviousDisplays) {
    $now = @($primary | Where-Object { $_.Device.Id -eq $old.Id })
    if ($now.Count -ne 1 -or $now[0].State -notin 'signed','listed','unlisted') { return $false }
    if ($old.Version -and $old.State -ne 'missing' -and $now[0].Version -lt [version]$old.Version) { return $false }
    # An app update can leave a healthy driver unchanged. An unlisted
    # driver branch still needs manual review.
    $same = $old.Version -and $old.State -in 'listed','signed','unlisted' -and $now[0].Version -eq [version]$old.Version
    if ($same -and $appChanged) { continue }
    if ($release.StoreVersions.Count -and $now[0].State -ne 'listed') { return $false }
    if ($same -and $now[0].State -ne 'listed') { return $false }
  }
  return $true
}

function Wait-AmdVerification($progress) {
  # Installer workers can finish before Windows publishes the new version.
  for ($i = 0; $i -lt 12; $i++) {
    if (Test-AmdCompletion $progress) { return $true }
    Start-Sleep -Seconds 5
  }
  return $false
}

function Complete-AmdStage($progress) {
  if (-not $progress.Driver) { return }
  if (-not (Wait-AmdVerification $progress)) {
    if ($progress.Driver -eq 'graphics' -and (-not $noapps -or $IncludeAdrenalin) -and -not (Test-AmdSoftware)) {
      throw 'Adrenalin is missing. Finish the AMD Default installation, then restart. Use -cancelresume before a fresh attempt.'
    }
    throw "AMD $($progress.Driver) could not be verified. Check the installer and restart. Use -cancelresume before a fresh attempt."
  }
  if ($progress.Driver -eq 'graphics') {
    Info 'Verified the signed primary Radeon driver and requested installation mode. Check driver currency in the report.'
  } else { Info "Verified AMD $($progress.Driver) installation." }
  Add-RunAction $progress 'Installer completions' "AMD $($progress.Driver) $($progress.Target)"
  Add-RunAction $progress 'Drivers' "AMD $($progress.Driver) $($progress.Target)"
  $progress.Driver = ''
  $progress.Target = ''
  Register-UpdateResume $progress -Checkpoint
}

function Invoke-AmdInstaller($file, $label, $target, $progress, $verifiedDisplays) {
  # Save the stage before launch in case the installer initiates a reboot.
  Add-RunAction $progress 'Installer attempts' "AMD $label $target"
  $progress.Driver = $label
  $progress.Target = "$target"
  if ($label -eq 'graphics') {
    $progress.HadAdrenalin = [bool]((-not $noapps -or $IncludeAdrenalin) -and (Test-AmdSoftware))
    $previous = if ($progress.HadAdrenalin) { Get-AmdSoftwareInstalled }
    $progress | Add-Member -NotePropertyName PreviousAdrenalin -NotePropertyValue "$previous" -Force
    $release = Get-AmdSoftwareLatest
    $progress.TargetVersions = @($release.StoreVersions | Where-Object { $_ } | ForEach-Object { "$_" })
    if (-not $verifiedDisplays) { $verifiedDisplays = @(Get-AmdDisplays $release) }
    $progress.PreviousDisplays = @($verifiedDisplays | Where-Object { -not $_.Secondary } | ForEach-Object {
      @{ Id = $_.Device.Id; Version = "$($_.Version)"; State = $_.State }
    })
    if (-not $progress.PreviousDisplays) { throw 'Cannot identify the primary Radeon before installation.' }
  }
  Register-UpdateResume $progress -Checkpoint
  if ((Test-UpdateBusy) -or (Test-RebootPending)) {
    $progress.Driver = ''
    $progress.Target = ''
    Register-UpdateResume $progress -Checkpoint
    throw "Windows Update started or needs a restart. Finish servicing Windows before retrying AMD $label setup."
  }
  $rc = Invoke-Installer $file -Driver
  # Closing a successful chipset install instead of restarting in AMD's
  # window can return 2. Never treat it as a generic success code.
  if ($label -eq 'chipset' -and $rc -eq 2) {
    Info 'AMD chipset setup returned code 2. Checking the installed version.'
    if (-not (Wait-AmdVerification $progress) -and -not (Test-RebootPending)) {
      throw "AMD chipset setup returned code 2 and version $target is unconfirmed. Restart Windows once to resume verification."
    }
    # Keep the stage pending. The next sign-in must verify the target again,
    # even if Windows reports a reboot before the version is visible.
    Info 'Restart needed to finish verifying the AMD chipset installation.'
    $rc = 3010
  }
  if ($null -eq $rc -or $InstallerOk -notcontains $rc) {
    throw "AMD $label installer failed (code $rc). Check the installer. Use -cancelresume before retrying."
  }
  if ($rc -eq 1641) {
    Register-UpdateResume $progress
    Info 'The AMD installer initiated a reboot. Sign in again to continue.'
    return $true
  }
  if ($rc -eq 3010 -or (Test-RebootPending)) {
    Register-UpdateResume $progress
    Request-UpdateRestart $progress
    return $true
  }
  $script:KeepDownloads = $true
  Complete-AmdStage $progress
  $script:KeepDownloads = $false
  return $false
}

function Confirm-RadeonBranch($display, $new) {
  $key = "$($display.Device.Id)|$($display.Version)|$($new.Version)"
  if ($script:ApprovedBranches -contains $key) { return $true }
  Warn "Signed Radeon driver $($display.Version) is on an unverified branch."
  try { $answer = Read-Host "Replace it using AMD Software $($new.Version)? Type YES to continue" }
  catch { return $false }
  if ($answer -ne 'YES') { return $false }
  $script:ApprovedBranches = @($script:ApprovedBranches) + $key
  return $true
}

function Test-RadeonInstall($displays, $new) {
  $primary = @($displays | Where-Object { -not $_.Secondary })
  if (-not $primary.Count -or @($primary | Where-Object { $_.State -in 'problem','unsigned','unknown' }).Count) {
    $script:Manual.Add('Radeon device or driver health is uncertain. Check Device Manager before installing.')
    return $false
  }
  $panel = Test-AmdSoftware
  $installed = (-not $noapps -or $IncludeAdrenalin) -and $panel
  $have = if ($panel) { Get-AmdSoftwareInstalled }
  if (-not (Test-AmdSetupNeeded $displays $installed $have $new)) {
    if (@($primary | Where-Object { $_.State -ne 'listed' }).Count) {
      Warn 'Primary Radeon version unverified. Check AMD Software before replacing a signed driver.'
    } elseif ($noapps -and -not $IncludeAdrenalin) { Skip 'Radeon driver present (-noapps)' }
    elseif ($have) { Skip "AMD Software: Adrenalin Edition $have" }
    else { Warn 'Could not compare versions. Check for updates in AMD Software.' }
    return $false
  }
  if ($panel -and (-not $have -or -not $new.Version -or $have -gt $new.Version)) {
    $script:Manual.Add("Cannot rule out an Adrenalin downgrade (installed $have, offered $($new.Version)). Check AMD Software.")
    return $false
  }
  foreach ($display in $primary) {
    if ($display.State -eq 'missing' -or -not $display.Version) { continue }
    if ($new.StoreVersions -and -not @($new.StoreVersions | Where-Object { $_ -ge $display.Version }).Count) {
      $script:Manual.Add("Radeon $($display.Version) is newer than all listed drivers. Review $(Get-AmdGpuPage) before replacing it.")
      return $false
    }
  }
  foreach ($display in $primary) {
    if ($new -and $display.State -in 'signed','unlisted' -and -not (Confirm-RadeonBranch $display $new)) {
      $script:Manual.Add('Signed Radeon driver retained. Review AMD Software before retrying with -gpuonly.')
      return $false
    }
  }
  return $true
}

function Invoke-RadeonSetup($progress) {
  $new = Get-AmdSoftwareLatest
  $displays = @(Get-AmdDisplays $new)
  if (-not (Test-RadeonInstall $displays $new)) { return $false }
  $exe = if ($new) { Get-Installer $new.Url 'Advanced Micro Devices' }
  if (-not $exe -and $new.FallbackUrl) {
    Warn 'Full package unavailable. Trying the same Adrenalin release through AMD Auto-Detect.'
    $exe = Get-Installer $new.FallbackUrl 'Advanced Micro Devices'
  }
  if (-not $exe) {
    Start-Process (Get-AmdGpuPage)
    $script:Manual.Add('AMD graphics: download AMD Software from the support page and run its installer.')
    return $false
  }
  # Windows can install a driver independently during a multi-GB download.
  # Re-evaluate the live adapters, including downgrade guards, before launch.
  Wait-UpdateIdle
  if (Test-RebootPending) {
    Register-UpdateResume $progress
    Request-UpdateRestart $progress
    return $true
  }
  $fresh = @(Get-AmdDisplays $new)
  $before = @($displays | Where-Object { -not $_.Secondary } | ForEach-Object { $_.Device.Id } | Sort-Object)
  $after = @($fresh | Where-Object { -not $_.Secondary } | ForEach-Object { $_.Device.Id } | Sort-Object)
  if (($before -join '|') -ne ($after -join '|') -or (Get-MainGpuVendor) -ne 'AMD') {
    $script:Manual.Add('Display adapters changed during download. Check Device Manager before trying again.')
    return $false
  }
  if (-not (Test-RadeonInstall $fresh $new)) { return $false }
  Info "Starting AMD Software: Adrenalin Edition $($new.Version)."
  if ($noapps -and -not $IncludeAdrenalin) { Info 'Follow the installer. Driver Only is allowed with -noapps.' }
  else { Info 'Choose Default installation to include Adrenalin. Leave Factory Reset unchecked.' }
  return Invoke-AmdInstaller $exe 'graphics' $new.Version $progress $fresh
}

# Save before launch. A vendor-initiated reboot can kill PowerShell before
# the child returns. Never take paths or installer commands from the record.
function Start-InstallRecord($id, $group, $version = '', $deviceId = '') {
  if ($progress.PendingInstall) { throw 'Another installer is awaiting verification.' }
  if ($group -eq 'Drivers' -or $id -eq 'Intel.IntelDriverAndSupportAssistant') { Assert-DriverReady }
  $progress.PendingInstall = [pscustomobject]@{ Id = $id; Group = $group; Version = "$version" }
  if ($deviceId) {
    $progress.PendingInstall | Add-Member -NotePropertyName DeviceId -NotePropertyValue $deviceId
  }
  Add-RunAction $progress 'Installer attempts' $id
  Register-UpdateResume $progress -Checkpoint
}

function Test-InstallRecord($job) {
  switch ($job.Id) {
    'NVIDIA' { return ((Get-NvidiaInstalled $job.DeviceId) -ge [version]$job.Version) }
    'NVIDIA.App' { return ($job.Version -and (Get-NvidiaAppVersion) -ge [version]$job.Version) }
    'Samsung.Magician' { return (Test-Magician) }
    'Corsair.Aura' { return ((ConvertTo-Version (Get-CorsairAura).DisplayVersion) -ge $CorsairAura.Version) }
    'Microsoft.AppInstaller' {
      $app = @{ Id = 'Microsoft.AppInstaller' }
      if (-not (Test-Winget)) { return $false }
    }
    'Intel.IntelDriverAndSupportAssistant' { $app = @{ Id = 'Intel.IntelDriverAndSupportAssistant' } }
    default {
      $app = @($Apps + @($ArmouryApp) | Where-Object { $_.Id -eq $job.Id }) | Select-Object -First 1
      if (-not $app) { return $false }
    }
  }
  if (-not (Test-App $app)) { return $false }
  return ($job.Group -ne 'Apps updated' -or -not (Test-AppUpdate $app))
}

function Finish-InstallRecord([switch]$Interrupted, [switch]$Failed) {
  $job = $progress.PendingInstall
  if (-not $job) { return }
  if (-not $Failed) {
    # Give Windows time to publish registration and device changes.
    $verified = $false
    for ($i = 0; $i -lt 3; $i++) {
      if ($i) { Start-Sleep -Seconds 3 }
      try { $verified = Test-InstallRecord $job } catch { Warn $_.Exception.Message }
      if ($verified) { break }
    }
    if ($verified -or -not $Interrupted) { Add-RunAction $progress 'Installer completions' $job.Id }
    if ($verified) {
      Add-RunAction $progress $job.Group $job.Id
      Info "Verified $($job.Id)"
    } elseif ($Interrupted) {
      throw "Could not verify $($job.Id) after interruption. Check the installer. Use -cancelresume before retrying."
    } else {
      Fail "Could not verify $($job.Id). Check installation and rerun with -check."
    }
  }
  $progress.PendingInstall = $null
  Register-UpdateResume $progress -Checkpoint
}

function Complete-VendorInstall($code) {
  $id = $progress.PendingInstall.Id
  if ($code -in 3010,1641) {
    $result = if ($code -eq 1641) { 'restarting' } else { 'finish' }
    Request-WingetRestart $id $result $progress
    return
  }
  if ($null -eq $code -or $code -ne 0) {
    Fail "$id installer failed (exit $code)"
    Finish-InstallRecord -Failed
  } else { Finish-InstallRecord }
}

function Install-CorsairAura {
  if (-not (Test-CorsairMemory)) {
    Info "No recognized Corsair RGB kit. For manual setup see $($CorsairAura.Page)"
    return
  }
  $name = $CorsairAura.Name
  $plugin = Get-CorsairAura
  $have = ConvertTo-Version $plugin.DisplayVersion
  if ($plugin -and -not $have) { Warn "$name version unknown. Check Installed apps before updating."; return }
  if ($have -ge $CorsairAura.Version) { Skip "$name $have"; return }

  try {
    if (-not (Test-App $ArmouryApp)) { throw 'Finish Armoury Crate setup first, then rerun with -armoury.' }
    $zip = Join-Path $Downloads 'CorsairAura.zip'
    $dir = Join-Path $Downloads 'CorsairAura'
    Invoke-VendorRequest $CorsairAura.Url $zip
    if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256 -ErrorAction Stop).Hash -ne $CorsairAura.Sha256) {
      throw 'ZIP checksum mismatch.'
    }
    Expand-Archive -LiteralPath $zip -DestinationPath $dir -ErrorAction Stop
    $file = Join-Path $dir "CorsairPluginForAuraSync-$($CorsairAura.Version).exe"
    $sig = Get-AuthenticodeSignature -LiteralPath $file -ErrorAction Stop
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch '^CN="?Corsair Memory, Inc\."?(,|$)') {
      throw 'Invalid Corsair installer signature.'
    }
  } catch {
    Fail "$name - $($_.Exception.Message) See $($CorsairAura.Page)"
    return
  }
  Info "Follow the $name installer."
  $group = if ($plugin) { 'Apps updated' } else { 'Apps installed' }
  Start-InstallRecord 'Corsair.Aura' $group
  Complete-VendorInstall (Invoke-Installer $file @('/norestart'))
}

function Install-NvidiaApp {
  try {
    if (Get-NvidiaAppVersion) { Skip 'NVIDIA App'; return }
    $card = Get-NvidiaCard
    if (-not (Get-NvidiaInstalled $card.Id) -or -not (Get-GeForceModel $card)) {
      throw 'Check the GeForce driver first, then retry with -appsonly -nvidiaapp.'
    }
    $package = Get-NvidiaAppDownload
  } catch { $script:Manual.Add("NVIDIA App skipped. $($_.Exception.Message)"); return }
  $exe = Get-Installer $package.Url '^CN="?NVIDIA Corporation"?(,|$)'
  if (-not $exe) { Fail 'NVIDIA App download or signature check failed.'; return }
  if (Get-NvidiaAppVersion) { Skip 'NVIDIA App'; return }
  Info "Follow the NVIDIA App $($package.Version) installer."
  Start-InstallRecord 'NVIDIA.App' 'Apps installed' $package.Version
  Complete-VendorInstall (Invoke-Installer $exe)
}

function Install-Magician {
  if (Test-Magician) { Skip 'Samsung Magician'; return }
  # Samsung distributes Magician directly. Pin the Windows package as well
  # as checking its publisher so a different signed utility cannot run.
  $file = Get-Installer $MagicianUrl '^CN="?Samsung Electronics Co\., Ltd\."?(,|$)'
  if (-not $file -or (Get-FileHash -LiteralPath $file -Algorithm SHA256 -ErrorAction SilentlyContinue).Hash -ne $MagicianSha256) {
    Fail "Could not verify the Samsung Magician installer. Download it from $MagicianPage"
    return
  }
  Info 'Follow the Samsung Magician installer to finish setup.'
  Start-InstallRecord 'Samsung.Magician' 'Apps installed'
  Complete-VendorInstall (Invoke-Installer $file)
}

function Install-App($app) {
  $src = if ($app.Source) { $app.Source } else { 'winget' }
  try {
    $installed = Test-App $app
    $update = $installed -and (Test-AppUpdate $app)
  } catch { Fail "$($app.Name): $($_.Exception.Message). Skipping installation."; return }
  if ($installed) {
    if (-not $update) {
      Skip $app.Name
      if ($app.Id -in 'Mozilla.Firefox','Google.Chrome') { Info 'The browser manages its own updates.' }
      return
    }
    Info "updating $($app.Name)"
    Start-InstallRecord $app.Id 'Apps updated'
    & winget upgrade --id $app.Id --exact --source $src --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
    $code = $LASTEXITCODE
    $result = Get-WingetResult $code
    if ($result -eq 'done') { Finish-InstallRecord; return }
    if ($result -eq 'failed') { Finish-InstallRecord -Failed; Fail "$($app.Name) did not update (winget code $code)" }
    else { Request-WingetRestart $app.Id $result $progress }
    return
  }
  if ($upgrade -and -not $installed) {
    Skip "$($app.Name) (not installed)"
    return
  }
  if (-not (Test-Winget)) { Fail "$($app.Name): winget is missing"; return }
  Info "installing $($app.Name)"
  $ui = if ($app.Interactive) { '--interactive' } else { '--silent' }
  $a = @('install', '--id', $app.Id, '--exact', '--source', $src, $ui,
         '--accept-package-agreements', '--accept-source-agreements')
  if (-not $app.Interactive) { $a += '--disable-interactivity' }
  if ($app.Args) { $a += $app.Args }
  Start-InstallRecord $app.Id 'Apps installed'
  & winget @a
  $code = $LASTEXITCODE
  $result = Get-WingetResult $code
  if ($result -eq 'done') {
    Finish-InstallRecord
    return
  }
  if ($result -ne 'failed') { Request-WingetRestart $app.Id $result $progress; return }
  Finish-InstallRecord -Failed
  if ($app.Fallback) {
    Warn "winget failed ($code), using the download from the vendor"
    $exe = Get-Installer $app.Fallback.Url $app.Fallback.Signer
    if ($exe) {
      Start-InstallRecord $app.Id 'Apps installed'
      Complete-VendorInstall (Invoke-Installer $exe $app.Fallback.Args)
      return
    }
  }
  if ($app.Id -eq 'Logitech.GHUB') { $script:Manual.Add('Logitech G HUB: https://www.logitechg.com/en-us/innovation/g-hub.html') }
  if ($app.Id -eq $ArmouryApp.Id) { $script:Manual.Add("Armoury Crate: use the installer at $ArmouryPage") }
  Fail "$($app.Name) did not install (winget code $code)"
}

function Install-NvidiaDriver {
  try {
    $adapter = Get-NvidiaCard
    $have = Get-NvidiaInstalled $adapter.Id
    $new = Get-NvidiaLatest
    if (-not $new -or $new.DeviceId -ne $adapter.Id) { throw 'Check the exact driver at https://www.nvidia.com/en-us/drivers/' }
    if ($have -and $have -ge $new.Version) { Skip "NVIDIA driver $have"; return }
  } catch { $script:Manual.Add("NVIDIA driver skipped. $($_.Exception.Message)"); return }

  Info "NVIDIA $($new.Model) WHQL $($new.Version) $($new.Size)"
  $exe = Get-Installer $new.Url '^CN="?NVIDIA Corporation"?(,|$)'
  if (-not $exe) { Fail 'NVIDIA driver download or signature check failed.'; return }
  $extractor = Get-NvidiaExtractor
  $setup = $exe
  $options = @()
  if ($extractor) {
    $dir = Join-Path $Downloads "nvidia-$($new.Version)"
    & $extractor x $exe "-o$dir" -y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "NVIDIA extraction failed ($LASTEXITCODE)." }
    $setup = Join-Path $dir 'setup.exe'
    if (-not (Test-Path -LiteralPath $setup -PathType Leaf)) { throw 'Missing NVIDIA setup.exe.' }
    $options = @('-s', '-noreboot', '-noeula')
  } else { Info 'Follow the installer. Choose Graphics Driver only unless you want the NVIDIA App.' }

  # Windows may have replaced the basic driver during the download.
  Assert-DriverReady
  if (Test-DriverInstallerBusy -1 ([datetime]::MinValue)) {
    throw 'Another driver installer started. Wait for it to finish and recheck with -check -gpuonly.'
  }
  $current = Get-NvidiaInstalled $new.DeviceId
  if ($current -and $current -ge $new.Version) { Skip "NVIDIA driver $current"; return }
  if ($have -ne $current -or (Get-GeForceModel (Get-NvidiaCard)) -ne $new.Model) {
    throw 'NVIDIA adapter or driver changed during download. Recheck with -check -gpuonly.'
  }
  Info 'Starting NVIDIA setup. The screen may flicker.'
  Start-InstallRecord 'NVIDIA' 'Drivers' $new.Version $new.DeviceId
  Complete-VendorInstall (Invoke-Installer $setup $options -Driver)
  if ($extractor) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
  Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
}

function Get-NvidiaExtractor {
  $path = "$env:ProgramFiles\7-Zip\7z.exe"
  if (-not $noapps -and $sevenzip -and -not (Test-Path -LiteralPath $path)) {
    Install-App ($Apps | Where-Object { $_.Id -eq '7zip.7zip' })
  }
  if (Test-Path -LiteralPath $path) { return $path }
}

function Ensure-Winget {
  if (Test-Winget) { return $true }
  Info 'winget not found, registering App Installer'
  try { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop } catch {}
  $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
  if (Test-Winget) { return $true }
  Info 'downloading App Installer from Microsoft'
  try {
    $f = Join-Path $Downloads 'AppInstaller.msixbundle'
    Invoke-VendorRequest 'https://aka.ms/getwinget' $f
    Add-AppxPackage -Path $f -ErrorAction Stop
  } catch { Warn $_.Exception.Message }
  return (Test-Winget)
}

function Install-SelectedApps {
  if ($noapps) { return }
  Step $(if ($upgrade) { 'Upgrading installed apps' } else { 'Runtimes, launchers and apps' })
  if (Test-Winget) {
    foreach ($a in Get-SelectedApps) { Install-App $a }
    if ($armoury) { Install-App $ArmouryApp }
  }
  if (-not $upgrade) {
    if ($armoury -and -not $noaura) { Install-CorsairAura }
    if ($magician) { Install-Magician }
    if ($nvidiaapp) { Install-NvidiaApp }
  }
}
