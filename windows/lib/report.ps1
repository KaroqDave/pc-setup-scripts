# Windows setup gaming settings, health checks, status report and guide generator.
# Dot-sourced by windows-setup.ps1 (Windows PowerShell 5.1 compatible).

# Gaming settings ------------------------------------------------------------
$RegGameBar = 'HKCU:\Software\Microsoft\GameBar'
$RegDvr1    = 'HKCU:\System\GameConfigStore'
$RegDvr2    = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'
$RegGfx     = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
$RegDxUser  = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
$RegMouse   = 'HKCU:\Control Panel\Mouse'
$RegPower   = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'
$RegTime    = 'HKLM:\SYSTEM\CurrentControlSet\Control\TimeZoneInformation'
$BalancedPlan = '381b4222-f694-41f0-9685-ff5bb260df2e'

# Backups contain values only. Paths, types and target values come from the
# script, including on restore. Do not lose the original on a rerun.
$BackupDir = Join-Path $ScriptDir 'backups'
$BackupFile = Join-Path $BackupDir 'gaming-settings.json'
function Get-GamingSettings {
  @(
    @{Path=$RegGameBar; Name='AutoGameModeEnabled'; Target=1; Type='DWord'; Label='Game Mode on'}
    @{Path=$RegDvr1; Name='GameDVR_Enabled'; Target=0; Type='DWord'; Label='Background game recording off'}
    @{Path=$RegDvr2; Name='AppCaptureEnabled'; Target=0; Type='DWord'; Label='Game Bar captures off'}
    foreach ($key in 'MouseSpeed','MouseThreshold1','MouseThreshold2') {
      @{Path=$RegMouse; Name=$key; Target='0'; Type='String'; Label="Mouse acceleration off ($key)"}
    }
    @{Path=$RegPower; Name='HiberbootEnabled'; Target=0; Type='DWord'; Label='Fast Startup off'}
    @{Name='PowerPlan'; Target=$BalancedPlan; Type='Plan'; Label='Balanced power plan (X3D)'}
  )
}

function Get-GamingValue($spec) {
  if ($spec.Type -eq 'Plan') {
    $id = Get-ActivePlan
    if (-not ($id -as [guid])) { throw 'Cannot read the active power plan.' }
    return $id
  }
  $key = Get-Item -LiteralPath $spec.Path -ErrorAction SilentlyContinue -ErrorVariable readFailure
  if (-not $key) {
    if ($readFailure -and $readFailure[0].CategoryInfo.Category -ne 'ObjectNotFound') { throw $readFailure[0] }
    return $null
  }
  if ($spec.Name -notin $key.GetValueNames()) { return $null }
  if ($key.GetValueKind($spec.Name).ToString() -ne $spec.Type) { throw "Unexpected type for $($spec.Name)." }
  $value = $key.GetValue($spec.Name)
  if ($spec.Type -eq 'String' -and $value -notmatch '^-?\d{1,10}$') {
    throw "Cannot safely back up $($spec.Name)."
  }
  return $value
}

function Invoke-GamingSettings([switch]$Undo) {
  $ErrorActionPreference = 'Stop'
  if (-not (Test-DesktopOwner)) { throw 'Use the desktop administrator account that applied the settings.' }
  foreach ($path in $BackupDir,$BackupFile) {
    if ((Test-Path -LiteralPath $path) -and ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)) {
      throw 'Check the backup folder for links.'
    }
  }
  $specs = @(Get-GamingSettings)
  $original = @{}
  $exists = Test-Path -LiteralPath $BackupFile -PathType Leaf
  if ($exists) {
    $backup = [IO.File]::ReadAllText($BackupFile) | ConvertFrom-Json
    if ($backup.Owner -ne $ResumeOwner -or $backup.Values -isnot [pscustomobject]) { throw 'Wrong account or invalid gaming backup.' }
    foreach ($field in $backup.Values.PSObject.Properties) {
      $spec = $specs | Where-Object { $_.Name -eq $field.Name }
      $v = $field.Value
      if (-not $spec -or ($spec.Type -eq 'Plan' -and -not ($v -as [guid])) -or
          ($null -ne $v -and $spec.Type -eq 'String' -and ($v -isnot [string] -or $v -notmatch '^-?\d{1,10}$')) -or
          ($null -ne $v -and $spec.Type -eq 'DWord' -and ($v -isnot [int] -and $v -isnot [long]))) {
        throw 'Invalid gaming backup value.'
      }
      $original[$spec.Name] = $v
    }
  } elseif ($Undo) { throw 'No gaming backup in this setup folder.' }
  $changes = @()
  $retain = $false
  foreach ($spec in $specs) {
    $name = $spec.Name
    if ($Undo -and -not $original.ContainsKey($name)) { continue }
    if (-not $Undo -and $name -eq 'PowerPlan' -and -not (Test-X3D)) { continue }
    $now = Get-GamingValue $spec
    $desired = $spec.Target
    if ($Undo) { $desired = $original[$name] }
    if ($now -eq $desired -or (-not $Undo -and $name -eq 'AutoGameModeEnabled' -and $null -eq $now)) {
      Skip $spec.Label
      continue
    }
    if ($original.ContainsKey($name) -and $now -ne $spec.Target) {
      if ((Read-Host "$name has changed since setup. Type YES to overwrite") -ne 'YES') {
        $retain = $true
        Warn "Kept $name. Backup retained."
        continue
      }
    }
    if (-not $original.ContainsKey($name)) { $original[$name] = $now }
    $changes += @{Setting=$spec; Value=$desired}
  }
  if (-not $Undo -and $changes.Count) {
    $null = [IO.Directory]::CreateDirectory($BackupDir)
    $tmp = Join-Path $BackupDir ([IO.Path]::GetRandomFileName())
    $json = @{Owner=$ResumeOwner; Values=$original} | ConvertTo-Json
    [IO.File]::WriteAllText($tmp, $json)
    if ($exists) { [IO.File]::Replace($tmp, $BackupFile, [NullString]::Value) }
    else { [IO.File]::Move($tmp, $BackupFile) }
  }
  foreach ($change in $changes) {
    $spec = $change.Setting
    $value = $change.Value
    if ($spec.Type -eq 'Plan') {
      powercfg /setactive $value
      if ($LASTEXITCODE) { throw 'Could not change the active power plan.' }
    } elseif ($null -eq $value) {
      Remove-ItemProperty -LiteralPath $spec.Path -Name $spec.Name
    } else {
      if (-not (Test-Path -LiteralPath $spec.Path)) { New-Item -Path $spec.Path -Force | Out-Null }
      New-ItemProperty -LiteralPath $spec.Path -Name $spec.Name -Value $value -PropertyType $spec.Type -Force | Out-Null
    }
    if ((Get-GamingValue $spec) -ne $value) { throw "Could not verify $($spec.Name)." }
    Add-RunAction $progress 'Settings' $spec.Name
    Info "Verified $($spec.Name)"
  }
  if ($Undo -and -not $retain) { Remove-Item -LiteralPath $BackupFile }
  if ($retain) { throw 'Kept manual changes. Review the gaming backup before retrying.' }
}

function Get-DxSettings {
  $map = [ordered]@{}
  $cur = Get-Reg $RegDxUser 'DirectXUserGlobalSettings'
  if ($cur) { foreach ($kv in $cur.Split(';')) { if ($kv -match '^(.+?)=(.*)$') { $map[$Matches[1]] = $Matches[2] } } }
  return $map
}
# Registry preferences cannot prove effective GPU or monitor support.
$OsBuild = [Environment]::OSVersion.Version.Build
function Get-GraphicsPreference($value, $on, $minimum) {
  if ($OsBuild -lt $minimum) { return 'unsupported' }
  if ($null -eq $value -or "$value" -eq '') { return 'default' }
  if ("$value" -eq "$on") { return 'enabled' }
  return 'disabled'
}
function Show-GraphicsPreference($name, $state) {
  Note "$name preference: $state (managed in Windows Graphics settings)"
}

function Reset-GraphicsPreferences {
  if (-not (Test-DesktopOwner)) { throw 'Run this from your signed-in administrator account.' }
  # Earlier releases did not save previous settings. Only clear the enabled
  # values they wrote. Keep explicit Off values and unrelated DirectX entries.
  if ((Get-Reg $RegGfx 'HwSchMode') -eq 2) {
    Remove-ItemProperty -LiteralPath $RegGfx -Name HwSchMode -ErrorAction Stop
  }
  $name = 'DirectXUserGlobalSettings'
  $raw = Get-Reg $RegDxUser $name
  if ($raw) {
    $remaining = @($raw.Split(';') | Where-Object { $_ -notmatch '^(SwapEffectUpgradeEnable|VRROptimizeEnable)=1$' }) -join ';'
    if ($remaining -cne $raw) {
      if ($remaining.Trim(';')) { Set-ItemProperty -LiteralPath $RegDxUser -Name $name -Value $remaining -ErrorAction Stop }
      else { Remove-ItemProperty -LiteralPath $RegDxUser -Name $name -ErrorAction Stop }
    }
  }
  Info 'Enabled graphics overrides cleared. Restart Windows for changes to take effect.'
}

function Test-MouseAccelOff { (Get-Reg $RegMouse 'MouseSpeed') -eq '0' -and (Get-Reg $RegMouse 'MouseThreshold1') -eq '0' -and (Get-Reg $RegMouse 'MouseThreshold2') -eq '0' }
function Test-DvrOff { (Get-Reg $RegDvr1 'GameDVR_Enabled') -eq 0 -and (Get-Reg $RegDvr2 'AppCaptureEnabled') -eq 0 }
function Get-ActivePlan { if ((powercfg /getactivescheme) -match '([0-9a-f]{8}-[0-9a-f-]{27})') { $Matches[1] } }
# UAC can use a different account. Check the owner SID of the shell in this
# session before writing personal settings, including when started elevated.
function Test-DesktopOwner {
  try {
    $sessionId = (Get-Process -Id $PID).SessionId
    $shell = Get-CimInstance Win32_Process -Filter "Name='explorer.exe' AND SessionId=$sessionId" -ErrorAction Stop |
      Select-Object -First 1
    if (-not $shell) { return $false }
    $owner = Invoke-CimMethod -InputObject $shell -MethodName GetOwnerSid -ErrorAction Stop
    return ($owner.ReturnValue -eq 0 -and $owner.Sid -eq [Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
  } catch { return $false }
}

# Info shown in the report but not counted -------------------------------------
function Get-SecureBootState {
  try { if (Confirm-SecureBootUEFI -ErrorAction Stop) { 'on' } else { 'off' } } catch { 'unknown (needs admin, or legacy BIOS)' }
}
function Get-TpmState {
  try { $t = Get-CimInstance -Namespace root\cimv2\Security\MicrosoftTpm -ClassName Win32_Tpm -ErrorAction Stop
        if ($t.IsEnabled_InitialValue) { "on (version $($t.SpecVersion.Split(',')[0]))" } else { 'off' } } catch { 'unknown (needs admin)' }
}
# A stalled GPU query must not stall setup. Only stop our own query process.
function Read-NvidiaSmi($query) {
  $smi = "$env:SystemRoot\System32\nvidia-smi.exe"
  if (-not (Test-Path -LiteralPath $smi -PathType Leaf)) { return }
  $proc = New-Object System.Diagnostics.Process
  try {
    $proc.StartInfo.FileName = $smi
    $proc.StartInfo.Arguments = $query
    $proc.StartInfo.UseShellExecute = $false
    $proc.StartInfo.CreateNoWindow = $true
    $proc.StartInfo.RedirectStandardOutput = $true
    $proc.StartInfo.RedirectStandardError = $true
    if (-not $proc.Start()) { return }
    $output = $proc.StandardOutput.ReadToEndAsync()
    $null = $proc.StandardError.ReadToEndAsync()
    if (-not $proc.WaitForExit(8000)) { $proc.Kill(); return }
    if ($proc.ExitCode -eq 0 -and $output.Wait(500)) { $output.Result.Trim() }
  } catch { return } finally { $proc.Dispose() }
}

function Get-ReBarState {
  $q = Read-NvidiaSmi '-q -d MEMORY'
  if ($q -match 'BAR1 Memory Usage\s+Total\s+:\s+(\d+) MiB') {
    return "BAR1 reports $($Matches[1]) MiB. Confirm in NVIDIA Control Panel > System Information."
  }
  return $null
}
function Get-RamInfo {
  $m = @(Get-CimInstance Win32_PhysicalMemory)
  $gb = [math]::Round((($m | Measure-Object Capacity -Sum).Sum) / 1GB)
  "$gb GB, running at $(($m | Select-Object -First 1).ConfiguredClockSpeed) MT/s"
}

# Status report ----------------------------------------------------------------
$script:Lines = New-Object System.Collections.Generic.List[string]
$script:NOk = 0; $script:NMissing = 0; $script:NUpdate = 0; $script:NReboot = 0
function Row($tag, $text, $color) {
  if ($preview) {
    if ($tag -eq 'OK') { $tag = 'UNCHANGED' }
    elseif ($tag -eq 'MISSING') { $tag = 'PENDING' }
    elseif ($tag -eq 'off') { $tag = 'SKIP' }
  }
  $line = '  {0,-8} {1}' -f $tag, $text
  if ($tag -cin 'MISSING','UPDATE','REBOOT','check','INSTALL','CHANGE','PENDING','SKIP') {
    $script:ActionsByTag[$tag] += @($text)
  }
  $script:Lines.Add($line)
  if ($color) { Write-Host $line -ForegroundColor $color } else { Write-Host $line }
}
function Section($t) { $script:Lines.Add(''); $script:Lines.Add(" $t"); Write-Host ''; Write-Host " $t" }
function Pass($t)    { Row 'OK' $t; $script:NOk++ }
function Absent($t)  { Row 'MISSING' $t 'Yellow'; $script:NMissing++ }
function Outdated($t) { Row 'UPDATE' $t 'Yellow'; $script:NUpdate++ }
function WaitReboot($t) { Row 'REBOOT' $t 'Yellow'; $script:NReboot++ }
function Item($label, [scriptblock]$test) { if (& $test) { Pass $label } else { Absent $label } }
function Note($label) { Row 'info' $label }
function Unverified($label) { Row 'check' $label 'Yellow'; $script:NCheck++ }
function Get-SetupExitCode {
  if ($script:Failed.Count -or $script:Manual.Count -or $script:NMissing -or $script:NUpdate -or $script:NCheck) { return 1 }
  return 0
}
# Installed version against the newest one.
function Compare-Version($label, $have, $new) {
  if (-not $have) { Absent "$label not installed$(if ($new) { " (newest: $new)" })" }
  elseif ($new -and $have -lt $new) { Outdated "$label $have, newer: $new" }
  elseif (-not $new) { Unverified "$label $have (latest version unavailable)" }
  else { Pass "$label $have" }
}
# Gaming settings: counted with -tweaks, otherwise only shown.
function Setting($label, [scriptblock]$test) {
  if ($preview -and $DoTweaks -and -not (& $test)) { Row 'CHANGE' $label; $script:NMissing++; return }
  if ($DoTweaks) { Item $label $test } elseif (& $test) { Row 'OK' $label } else { Row 'off' $label }
}
# An app: counted when its group is on, otherwise only shown.
function AppRow($app, $counted) {
  try {
    $installed = Test-App $app
    $update = $installed -and (Test-AppUpdate $app)
  } catch {
    $message = "$($app.Name): $($_.Exception.Message)"
    if ($counted) { Unverified $message } else { Note $message }
    return
  }
  if ($upgrade -and -not $installed) {
    Row 'off' "$($app.Name) (not installed; skipped by -upgrade)"
    return
  }
  if ($preview -and -not $installed -and $counted) { Row 'INSTALL' $app.Name; $script:NMissing++; return }
  if (-not $installed) { if ($counted) { Absent $app.Name } else { Row 'off' $app.Name }; return }
  if ($update) {
    if ($counted) { Outdated "$($app.Name): newer version available" } else { Row 'update' "$($app.Name): newer version available" }
  } elseif ($counted) { Pass $app.Name } else { Row 'OK' $app.Name }
}

function Get-UpdateHistorySearcher {
  (New-Object -ComObject Microsoft.Update.Session -ErrorAction Stop).CreateUpdateSearcher()
}

function Show-HardwareHealth {
  Section 'Hardware health'
  if (Test-X3D) {
    $svc = Get-Service amd3dvcacheSvc -ErrorAction SilentlyContinue
    if ($svc) { Note "X3D optimizer service: $($svc.Status)" }
    else { Note 'X3D optimizer service unverified. Check AMD chipset installation.' }
    # Kernel event 55 reports the processor power management interface on boot.
    try {
      $event = Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-Kernel-Processor-Power'; Id=55} -MaxEvents 1 -ErrorAction Stop
      if ($event.Message -match 'CPPC|Collaborative Processor Performance') { Note 'Windows reports CPPC support.' }
    } catch {}
    Note 'Preferred core policy unverified. Check CPPC Auto in BIOS.'
  }
  try {
    $devices = @(Get-DeviceInventory)
    foreach ($d in $devices) {
      if ($d.Problem -and $d.Problem -ne 22) { Note "Device Manager code $($d.Problem) on $($d.Name)" }
    }
    $radios = @($devices | Where-Object { $_.Class -eq 'Bluetooth' -and $_.Id -like 'USB\*' })
    foreach ($radio in $radios) {
      $detail = "$($radio.Name) $($radio.Provider) $($radio.Version)"
      if ($radio.Present -and $radio.Signed -and $radio.Problem -eq 0 -and $radio.Provider -and $radio.Provider -notmatch '^Microsoft' -and $radio.Version) {
        Note "Bluetooth active with signed vendor driver: $detail"
      } elseif ($bluetoothonly) { Unverified "Bluetooth: $detail. Check Device Manager after reboot." }
      else { Note "Bluetooth unverified: $detail. Check Device Manager after reboot." }
    }
    if (-not $radios.Count) {
      if ($bluetoothonly) { Unverified 'USB Bluetooth radio not detected. Check Device Manager and BIOS.' }
      else { Note 'USB Bluetooth radio not detected.' }
    }
  } catch {
    if ($bluetoothonly) { Unverified 'Cannot verify Bluetooth. Check Device Manager.' }
    else { Note 'Device status unverified. Check Device Manager.' }
  }
  if (Test-CorsairMemory) {
    $plugin = Get-CorsairAura
    Note "Corsair RGB memory detected. Aura plugin: $(if ($plugin) { $plugin.DisplayVersion } else { 'not detected' })"
  }
  try {
    foreach ($disk in Get-PhysicalDisk -ErrorAction Stop) {
      $temp = 'temperature unverified'
      try {
        $counter = $disk | Get-StorageReliabilityCounter -ErrorAction Stop
        if ($counter.Temperature -gt 0) { $temp = "$($counter.Temperature) C" }
      } catch {}
      Note "$($disk.FriendlyName) $($disk.HealthStatus), $temp"
    }
  } catch { Note 'Disk health unverified. Check drive vendor tools or Storage Health.' }
  $hdr = @(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\MonitorDataStore\*' -Name AdvancedColorEnabled -ErrorAction SilentlyContinue |
    ForEach-Object { $_.AdvancedColorEnabled })
  if ($hdr.Count) { Note "Saved advanced color flags: $($hdr -join ', ') (can include disconnected displays)" }
  Note 'Verify active HDR per monitor in Settings > Display > HDR.'
  $mainGpu = Get-MainGpuVendor
  if ($mainGpu -eq 'NVIDIA') {
    $metrics = Read-NvidiaSmi '--query-gpu=name,driver_version,memory.total,temperature.gpu --format=csv,noheader'
    if ($metrics) {
      foreach ($row in ($metrics -split '\r?\n')) { Note "NVIDIA GPU, driver, VRAM, temperature (C): $row" }
    } else { Note 'NVIDIA driver communication unverified. Run nvidia-smi after reboot.' }
  } elseif ($mainGpu -in 'AMD','Intel') {
    foreach ($card in (Get-Gpus | Where-Object { $_.Vendor -eq $mainGpu })) {
      $mode = if ($card.Width -and $card.Height -and $card.Hz) { ", $($card.Width)x$($card.Height) @ $($card.Hz) Hz" } else { '' }
      $err = if ($card.Problem) { " (Code $($card.Problem))" } else { '' }
      Note "$mainGpu GPU: $($card.Name), driver $($card.DriverVersion)$mode$err"
    }
  }
  if ($health) {
    try {
      $events = @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=4101; StartTime=(Get-Date).AddDays(-7)} -ErrorAction Stop |
        Where-Object { $_.ProviderName -eq 'Display' })
      Note "Display recovery events in 7 days: $($events.Count). Review Event Viewer for details."
    } catch {
      if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { Note 'No display recovery events (4101) found in 7 days.' }
      else { Note 'Display event history unverified.' }
    }
    try {
      $search = Get-UpdateHistorySearcher
      $count = [Math]::Min(200, $search.GetTotalHistoryCount())
      if ($count) {
        foreach ($entry in $search.QueryHistory(0,$count)) {
          if ($entry.Operation -eq 1 -and $entry.ResultCode -eq 2 -and $entry.Title -match 'AMD|Advanced Micro Devices|Radeon|NVIDIA|GeForce' -and $entry.Title -match 'Display|Grafikkarte') {
            Note "Windows Update history: $($entry.Date) $($entry.Title)"
            break
          }
        }
      }
    } catch { Note 'Windows Update driver history unverified.' }
  }
}

# Fresh-install planning allowances. Existing installs need less working room.
function Get-StorageEstimate($plan) {
  $gb = if ($plan.SkipUpdates) { 1 } else { 3 }
  if ('buildtools' -in $plan.Picks) { $gb += 6 }
  if ('rust' -in $plan.Picks) { $gb += 2 }
  if ('steam' -in $plan.Picks) { $gb += 2 }
  foreach ($tool in 'epic','ea','gog','ubisoft','battlenet','python','nodejs','armoury') {
    if ($tool -in $plan.Picks) { $gb++ }
  }
  $gb * 1GB
}

function Report([switch]$BeforeSetup) {
  $script:ActionsByTag = @{}
  $script:Lines.Clear(); $script:NCheck = 0; $script:NOk = 0; $script:NMissing = 0; $script:NUpdate = 0; $script:NReboot = 0
  $os = Get-CimInstance Win32_OperatingSystem
  $ver = Get-Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'DisplayVersion'
  $b = Get-Board
  $head = @(
    " $($os.Caption) $ver (build $($os.BuildNumber))"
    " Mainboard: $($b.Maker) $($b.Model), BIOS $($b.Bios) from $($b.BiosDate)"
    " CPU: $((Get-Cpu).Name.Trim())"
  )
  foreach ($g in Get-Gpus) { $head += " GPU: $($g.Name) (driver $($g.DriverVersion))" }
  foreach ($l in $head) { $script:Lines.Add($l); Write-Host $l }

  Section 'Base'
  if (-not $noapps -and ($armoury -or @(Get-SelectedApps).Count)) { Item 'winget (App Installer)' { Test-Winget } }
  if (Test-RebootPending) { WaitReboot 'Windows is waiting for a reboot' } else { Pass 'No reboot pending' }
  if (-not $noupdate) {
    Write-Host '    (asking Windows Update, this can take a minute)'
    $wu = @(Get-WuPendingCached -Refresh:(-not $BeforeSetup))
    if (-not $script:WuError) {
      foreach ($offer in $script:DisplayOffers) { Note "Excluded Windows Update display offer: $offer" }
    }
    $drv = @($wu | Where-Object { $_.Type -eq 2 }).Count
    $sw = $wu.Count - $drv
    if ($script:WuError) { Unverified $script:WuError }
    elseif ($wu.Count -eq 0) { Pass 'Windows Update: no eligible updates pending' }
    else { Absent "Windows Update: $sw system and $drv driver update(s) pending" }
  }

  if (-not $nodrivers) {
    Section 'Drivers'
    if (-not $nogpu) {
      switch (Get-MainGpuVendor) {
        'NVIDIA' {
          try {
            $installed = Get-NvidiaInstalled
            $new = Get-NvidiaLatest
            if ($new) {
              Compare-Version "NVIDIA WHQL driver for $($new.Model)" $installed $new.Version
              if ($preview -and $new.Size -and (-not $installed -or $installed -lt $new.Version)) {
                Note "NVIDIA download: $($new.Size)"
              }
            } else { Unverified "NVIDIA driver $installed. Check https://www.nvidia.com/en-us/drivers/" }
          } catch { Unverified $_.Exception.Message }
        }
        'AMD' {
          $new = Get-AmdSoftwareLatest; $nv = $(if ($new) { $new.Version })
          Show-AmdDisplays $new
          if ($new) { Note "AMD package $($new.Version): $(if ($new.Full) { 'WHQL' } else { 'Auto-Detect' })" }
          if (-not (Test-AmdSoftware)) { Note 'A Windows-supplied driver can lack Adrenalin. Driver origin alone is unverified.' }
          if ($preview) { Note 'Unknown signed branches need confirmation. Newer known versions are kept.' }
          if ($noapps -and -not $IncludeAdrenalin) { Note 'Driver-only Radeon check. Adrenalin is optional with -noapps.' }
          elseif (-not (Test-AmdSoftware)) { Absent 'AMD Software: Adrenalin Edition (select Default in the AMD installer)' }
          elseif (-not (Get-AmdSoftwareInstalled)) {
            Unverified "AMD Software: Adrenalin Edition (installed, version not readable$(if ($nv) { "; newest: $nv" }))"
          } else { Compare-Version 'AMD Software: Adrenalin Edition' (Get-AmdSoftwareInstalled) $nv }
        }
        'Intel' {
          Show-IntelDisplays
          AppRow @{ Name = 'Intel Driver & Support Assistant'; Id = 'Intel.IntelDriverAndSupportAssistant' } $true
          if ($gpuonly -or $driversonly) { Unverified 'Verify the graphics driver in Intel Driver & Support Assistant.' }
        }
        default {
          if ($gpuonly -or $driversonly) { Unverified 'No graphics card found. Check Device Manager.' }
          else { Note 'No graphics card found' }
        }
      }
    }
    if (-not $nochipset) {
      if (Test-AmdCpu) {
        $new = Get-AmdChipsetLatest
        if (Test-X3D) {
          Item 'AMD 3D V-Cache optimizer service installed' { Get-Service -Name amd3dvcacheSvc -ErrorAction SilentlyContinue }
          Item 'Xbox Game Bar for X3D game detection' { Get-AppxPackage -Name Microsoft.XboxGamingOverlay -ErrorAction SilentlyContinue }
        }
        Compare-Version 'AMD chipset driver' (Get-AmdChipsetInstalled) $(if ($new) { $new.Version })
      } else {
        AppRow @{ Name = 'Intel Driver & Support Assistant (chipset)'; Id = 'Intel.IntelDriverAndSupportAssistant' } $true
        if ($chipsetonly -or $driversonly) { Unverified 'Verify the chipset driver on the board support page.' }
      }
    }
    if (-not $noboard) {
      if (Test-AsusBoard) {
        if (@(Get-AsusPackages).Count -eq 0) { Absent 'ASUS mainboard drivers (could not read the ASUS driver list)' }
        else {
          Write-Host '    (comparing the ASUS driver list with the drivers of this PC)'
          $st = @(Get-AsusStatus)
          if (($boardonly -or $bluetoothonly -or $driversonly) -and
              -not @($st | Where-Object { $_.Status -notin 'catalog','notpc' }).Count) {
            Unverified 'No matching mainboard driver could be verified. Check the ASUS support page.'
          }
          foreach ($s in $st) {
            $name = "ASUS $($s.Package.Category): $($s.Package.Short)"
            switch ($s.Status) {
              'ok'      {
                if ($progress -and $progress.Actions -contains "Installer completions|$($s.Package.File)") {
                  Add-RunAction $progress 'Drivers' $s.Package.File
                }
                Pass "$name $(if ($s.Have) { $s.Have } else { $s.Want })" }
              'update'  { Outdated "$name $($s.Have), newer: $($s.Want)" }
              'missing' { Absent "$name $($s.Want) (the device has no driver or only Windows' generic one)" }
              'repair'  { Unverified "$name - $($s.Detail). Generic Bluetooth driver. Setup checks for an exact INF match." }
              'problem' { Unverified "$name - $($s.Detail). Check Device Manager." }
              'catalog' { Note "$name skipped. ASUS lists no checksum or matching hardware IDs." }
              'manual'  { Unverified "$name : no automatic install, get it from the support page" }
              'unknown' { Unverified "$name $($s.Want) (no hardware ids from ASUS, the setup run checks it)" }
            }
          }
          if (-not @($st | Where-Object { $_.Status -eq 'repair' }).Count -and
              @(Get-DeviceInventory | Where-Object { $_.Class -eq 'Bluetooth' -and $_.Problem -eq 43 }).Count) {
            Unverified 'Bluetooth Code 43. Check Device Manager for the active driver and hardware ID.'
          }
          $notPc = @($st | Where-Object { $_.Status -eq 'notpc' }).Count
          if ($notPc) { Note "$notPc ASUS package(s) are for hardware this PC doesn't have" }
        }
      } else {
        $message = "Mainboard drivers: not automated for $($b.Maker), see the support link below"
        if ($boardonly -or $bluetoothonly -or $driversonly) { Unverified $message }
        else { Note $message }
      }
    }
  }

  if (-not $noapps) {
    if ($armoury -or (-not $appsonly -and -not $nogaming -and -not $BeforeSetup -and (Test-AsusBoard))) {
      Section 'ASUS software (-armoury)'
      AppRow $ArmouryApp $armoury
      if ($armoury -and -not $noaura) {
        if (Test-CorsairMemory) {
          $plugin = Get-CorsairAura
          $version = ConvertTo-Version $plugin.DisplayVersion
          if ($plugin -and -not $version) { Unverified "$($CorsairAura.Name) version unknown" }
          else { Compare-Version $CorsairAura.Name $version $CorsairAura.Version }
        } else { Note 'No recognized Corsair RGB kit. See the guide for manual Aura Sync setup.' }
      }
    }
    if ($nvidiaapp) {
      Section 'NVIDIA App (-nvidiaapp)'
      try {
        $appVersion = Get-NvidiaAppVersion
        if ($appVersion) { Pass "NVIDIA App $appVersion (updates itself)" }
        elseif ((Get-MainGpuVendor) -ne 'NVIDIA') { Unverified 'NVIDIA App skipped. No active NVIDIA GPU.' }
        elseif (($nodrivers -or $nogpu) -and
                (-not (Get-NvidiaInstalled) -or -not (Get-GeForceModel (Get-NvidiaCard)))) {
          Unverified 'NVIDIA App requires a working GeForce driver. Check with -check -gpuonly.'
        } else { Absent 'NVIDIA App' }
      } catch { Unverified $_.Exception.Message }
    }
    if ($magician -or (-not $appsonly -and -not $nogaming -and -not $BeforeSetup)) {
      Section 'SSD tools (-magician)'
      if ($magician) { Item 'Samsung Magician' { Test-Magician } }
      elseif (Test-Magician) { Row 'OK' 'Samsung Magician' }
      else { Row 'off' 'Samsung Magician' }
    }
    $selected = @(Get-SelectedApps)
    foreach ($grp in $AppGroups.Keys) {
      $rows = @($Apps | Where-Object { $_.Group -eq $grp -and
          (($_ -in $selected) -or (-not $BeforeSetup -and -not $appsonly -and -not $nogaming)) })
      if (-not $rows.Count) { continue }
      Section $AppGroups[$grp].Title
      foreach ($a in $rows) { AppRow $a ($a -in $selected) }
    }
  }

  Section $(if ($DoTweaks) { 'Gaming settings (-tweaks)' } else { 'Gaming settings (only shown; -tweaks applies them)' })
  Setting 'Game Mode on' { (Get-Reg $RegGameBar 'AutoGameModeEnabled') -ne 0 }
  Show-GraphicsPreference 'GPU scheduling' (Get-GraphicsPreference (Get-Reg $RegGfx 'HwSchMode') 2 19041)
  $dx = Get-DxSettings
  Show-GraphicsPreference 'Windowed optimizations' (Get-GraphicsPreference $dx['SwapEffectUpgradeEnable'] 1 22621)
  Show-GraphicsPreference 'Variable refresh rate' (Get-GraphicsPreference $dx['VRROptimizeEnable'] 1 18362)
  Note 'Verify actual GPU and monitor support in Settings > Display > Graphics.'
  Setting 'Background game recording off (Game Bar itself stays)' { Test-DvrOff }
  Setting 'Mouse acceleration off' { Test-MouseAccelOff }
  Setting 'Fast Startup off' { (Get-Reg $RegPower 'HiberbootEnabled') -eq 0 }
  if (Test-X3D) { Setting 'Balanced power plan (needed by the X3D V-Cache driver)' { (Get-ActivePlan) -eq $BalancedPlan } }
  if ($utc) { Item 'Hardware clock in UTC (-utc)' { (Get-Reg $RegTime 'RealTimeIsUniversal') -eq 1 } }

  Section 'Info (check in the BIOS if needed, see the guide)'
  Note "Secure Boot: $(Get-SecureBootState)   TPM: $(Get-TpmState)"
  foreach ($disk in Get-CimInstance Win32_DiskDrive) {
    if ($disk.Model -match '990 PRO') { Note "$($disk.Model) firmware: $($disk.FirmwareRevision)" }
  }
  Note "RAM: $(Get-RamInfo) (if your kit is rated higher, enable EXPO/XMP)"
  $rebar = if ((Get-MainGpuVendor) -eq 'NVIDIA') { Get-ReBarState }
  if ((Get-MainGpuVendor) -eq 'AMD') { Note 'Verify Smart Access Memory in AMD Software. See BIOS checklist.' }
  if (Test-X3D) { Note 'Verify CPPC Auto, SMT enabled and X3D Turbo off in BIOS.' }
  if ($rebar) { Note "Resizable BAR: $rebar" }
  foreach ($g in Get-Gpus) { if ($g.Hz) { Note "$($g.Name): $($g.Width)x$($g.Height) at $($g.Hz) Hz" } }
  Note "Board drivers and BIOS: $(Get-BoardSupportUrl)"
  if (-not $BeforeSetup -or $bluetoothonly) { Show-HardwareHealth }

  $sum = ' Summary: {0} OK, {1} with an update, {2} missing, {3} waiting for a reboot, {4} unverified' -f $script:NOk, $script:NUpdate, $script:NMissing, $script:NReboot, $script:NCheck
  $script:Lines.Add(''); $script:Lines.Add($sum); Write-Host ''; Write-Host $sum
  if ($preview) {
    $excluded = if ($noapps) { $Apps.Count } else { $Apps.Count - $selected.Count }
    Write-Host "Outside this selection: $excluded catalog entries."
    $counts = foreach ($tag in 'INSTALL','UPDATE','CHANGE','SKIP','PENDING','check','REBOOT') {
      "$tag $($script:ActionsByTag[$tag].Count)"
    }
    Write-Host "Plan: $($counts -join ', ')"
  } elseif (-not $BeforeSetup) {
    $next = @(
      foreach ($tag in 'MISSING','UPDATE','check','REBOOT') {
        foreach ($text in $script:ActionsByTag[$tag]) { "$tag  $text" }
      }
      foreach ($item in $script:Failed) { "Failed: $item" }
      foreach ($item in $script:Manual) { "Manual: $item" }
      if ($script:NeedReboot -or $script:NReboot) { 'Restart Windows before verifying again.' }
      if ($script:NUpdate -or $script:NMissing) { 'Rerun the same selection to install outstanding items.' }
      if ($script:NCheck) { 'Review unverified items in Device Manager or the vendor catalog.' }
    )
    if ($next.Count) {
      Section 'Next steps'
      foreach ($line in $next) { $script:Lines.Add($line); Write-Host $line }
    }
  }
}

# Instructions file --------------------------------------------------------------
function Get-BiosChecklist {
  'Use UEFI for a fresh install. Keep CSM off, TPM 2.0 and Secure Boot on.'
  'Before firmware changes, save your BitLocker recovery key if encrypted.'
  'Do not clear the TPM. Setup never changes BIOS settings.'
  'Enable Above 4G Decoding and Re-Size BAR (Enabled or Auto).'
  if (Test-AmdCpu) {
    'Use AMD fTPM. For supported memory, try EXPO after testing at defaults.'
    'Check stability before keeping the profile. Leave voltages on Auto.'
  } else { 'Use XMP only if the memory kit supports it and runs stably.' }
  if (Test-X3D) {
    'Keep CPPC and preferred cores on Auto. Keep SMT enabled and PBO on Auto.'
    'Leave X3D Turbo / Gaming Mode off to retain both CCDs and all threads.'
  }
  if (Test-AsusBoard) {
    'ASUS UEFI: press F7 for Advanced Mode. Check Ai Tweaker for memory,'
    'Advanced > PCI Subsystem Settings for BAR and Boot for Secure Boot.'
    'Names vary by BIOS version. Use Windows UEFI mode for Secure Boot.'
  }
  if (@(Get-AmdDisplays | Where-Object { $_.Role -eq 'dedicated' }).Count) {
    'Use PCIe / PEG as primary and connect monitors to the Radeon card.'
    'Leave the iGPU on Auto for backup video or disable it if unused.'
    'Check Smart Access Memory in AMD Software after setup.'
  }
}

function Get-CheckCommand {
  ('.\windows-setup.cmd -check ' + $SetupOptions).TrimEnd()
}

function Write-GuideFile([switch]$ReuseReport) {
  $b = Get-Board
  $tips = @(
    if ('steam' -in $scope.Picks) { 'Launch Steam once to finish its updates.' }
    if ('rust' -in $scope.Picks) {
      'Run rustup show in a new terminal. MSVC builds need C++ Build Tools.'
    }
    if ('python' -in $scope.Picks) { 'Open a new terminal and run python --version.' }
    if ($DoTweaks) { 'Keep the gaming settings backup to restore your previous values.' }
    if (-not $nodrivers -and -not $nochipset -and (Test-X3D)) { 'Check the AMD optimizer and Xbox Game Bar after reboot.' }
    if (-not $nodrivers -and -not $nogpu) {
      $vendor = Get-MainGpuVendor
      if ($vendor) { "Verify the $vendor display driver in Device Manager." }
      else { 'Check display adapters in Device Manager.' }
    }
  )
  $g = @"
WINDOWS SETUP GUIDE
Written by windows-setup.ps1 on $(Get-Date -Format 'yyyy-MM-dd HH:mm')
Run the setup:      double-click windows-setup.cmd
Check in this folder with the same selections
$(Get-CheckCommand)
Refresh this file in this folder with .\windows-setup.cmd -guide $SetupOptions
Log of the last run: $LogFile

Your setup $SetupVersion
$(Get-PlanSummary $SetupOptions $scope | Out-String -Width 80)
$($tips -join "`r`n")
M manages saved profiles. Save edits under a new name with S.
The reference sections below also cover optional components.

CONTENTS
  1. What the script does          6. Launchers and dev tools
  2. Keeping drivers up to date    7. Anti-cheat
  3. Mainboard drivers and BIOS    8. Gaming settings (-tweaks)
  4. BIOS checklist                9. Troubleshooting
  5. NVIDIA / AMD settings        10. Current system state


1. WHAT THE SCRIPT DOES
-----------------------
Setup checks free space, active installers and network availability first.
The final summary counts distinct actions across restarts and elapsed time.
Installer completion alone does not count as a verified app or driver.
Setup saves progress before launching installers. After an interruption,
check unverified installations before using -cancelresume to try again.
A step completed on one boot can show as skipped on the next. Use -check
with the same options to verify what is installed.

Profiles and maintenance
  Running with no arguments opens the interactive menu. Use -help for flags.
  -profile minimal installs updates and drivers. Gaming adds game runtimes
  and Steam. Developer adds dev tools to minimal. Workstation combines both.
  Other launchers (Battle.net, Epic, EA, Ubisoft, GOG) and 7-Zip are opt-in.
  Use -version to check the release. In the menu, toggle items or groups by
  number. P previews, C checks, D collects diagnostics, S saves and B goes back.
  -preview prints a plan with no setup writes or elevation. Catalog and
  WinGet checks may use the network. A pending item can need manual review.
  -exportconfig my-pc.json saves options only. Use -config my-pc.json or
  -profile custom to reuse them. Choose a new filename in this folder.
  Resuming after sign-in uses the original switches even if the file changes.
  Set individual apps to false in applications to exclude them from groups.
  For example, -dev -nocursor skips Cursor. An explicit -cursor overrides a
  saved exclusion. Driver-only checks return 1 for unverified hardware.
  -appsonly accepts individual choices such as -steam -battlenet -epic -ea
  -ubisoft -gog -discord -obs -vlc -runtimes -sevenzip -vscode -cursor
  -aitools. Use -nogaming to skip gaming apps or -noaura to omit Aura Sync.
  -upgrade updates only already-installed selected apps (implies -appsonly
  and never installs missing apps; run alone to upgrade all installed apps).
  Choose one of -chipsetonly -gpuonly -boardonly -bluetoothonly for a
  driver task without Windows Update, other apps or scripted restarts.
  -gpuonly includes Adrenalin unless you add -noapps. Type YES only if you
  want to replace a signed Radeon driver on an unverified branch.
  -nochipset or -noboard also skips Windows Update driver offers because
  the catalog cannot reliably identify board and chipset components.
  -health checks hardware, display events and Windows Update history.
  Confirm active HDR in Display settings and Smart Access Memory in AMD
  Software. A history entry cannot prove the source of a loaded driver.
  -undotweaks restores gaming settings from backups\gaming-settings.json.
  Keep this folder. Use the same account. Review later edits when asked.
  Sign out or reboot afterward. Apps, updates, UTC and drivers stay in place.

Maintenance from PowerShell in this folder
  .\windows-setup.cmd -appsonly -firefox
  .\windows-setup.cmd -driversonly -nogpu
Setup installs missing browsers. Firefox and Chrome manage their own updates.
Setup waits up to five minutes for networking and installers on resume.
Restart before installing drivers if Windows requests it. Adrenalin setup
stops if it cannot rule out replacing a newer application.
Use -appsonly alone for the gaming stack (runtimes and Steam). With app flags, only those selections
run, including their prerequisites. Removing the last saved app stops setup.
Select a replacement or use the Apps menu to start over.
Use -driversonly for vendor drivers.
Both modes skip Windows Update rounds, scripted restarts and tweaks. Vendor
installers can still restart Windows. Sign back in with the same account.
Use -nogpu to skip graphics setup and display offers in setup's update
rounds. Windows can still update drivers independently.

Run .\windows-setup.cmd -diagnostics to save a local ZIP of hardware,
setup version and selections. Add -profile or -config to describe a plan.
It includes drivers and recent events. Keep windows-diagnostics.ps1 nearby. No
admin rights are required. The ZIP contains text, including dump metadata.
Review it for private details before sharing. Delete it when finished.

In this order, skipping everything that is already up to date:
  - Finish Windows system updates first. Check again after each round.
    Eligible drivers follow. Firmware-class updates, feature upgrades,
    optional updates, AMD display drivers (including integrated graphics)
    and primary NVIDIA display drivers stay out of every round. Setup also
    skips bundles containing an excluded driver.
    Use -nodrivers to skip drivers or -noupdate to skip Windows
    Update and script-initiated restarts. The final report scans again.
    Setup waits up to an hour per busy period and retries failed scans for
    five minutes. It rescans after partial failures and honors restarts.
    Setup allows 12 install rounds and six restarts. Each revision has
    separate limits of three failed downloads and two install attempts.
    Setup checks the task, trigger, account and command before restarting.
    Save work. Press P during the 60-second countdown to postpone a restart.
    -norestart disables all scripted restart countdowns.
    Vendor installers can request or start restarts themselves. Sign back in
    with the same administrator account and approve UAC. Keep this folder
    in place. Setup retains its sign-in task and windows-setup-resume.json
    through app installation, then removes both. The file records one
    Bluetooth repair attempt and at most one WinGet restart per package.
    After a restart, setup checks the app again before trying to install it.
    Rerun the same command to restore a missing or expired task from the
    saved progress. A changed or disabled task requires manual review.
    If interrupted, use the same flags. If a driver cannot be verified,
    inspect it before cancelling recovery and starting a new attempt.
    Run windows-setup.cmd -cancelresume here to cancel a pending resume.
    If you moved the folder, remove PC-Setup-Resume-* for the original
    script path in Task Scheduler and delete its resume file. Tasks expire
    after seven days. If you hit a limit, resolve the issue in Settings
    before using -cancelresume to reset the counters. A timeout can leave
    files under downloads. Delete the logged subfolder only after the
    installer finishes.
  - Chipset: AMD Chipset Software on Ryzen (includes the X3D driver),
    Intel Driver & Support Assistant on Intel.
    AMD chipset code 2 after Close triggers a version check. Sign back in
    after restarting so setup can verify the target before continuing.
  - GPU driver:
      NVIDIA  signed Game Ready WHQL driver for one identified GeForce.
              Checks the model, desktop or notebook package and driver version.
              A basic display adapter needs a match in NVIDIA's PCI table.
              Unknown, multiple or unsupported cards need manual review.
              Use -nogpu to manage Studio or OEM drivers yourself.
              Add -nvidiaapp to request the separate NVIDIA App installer.
              For just the app after the driver is installed, run
              windows-setup.cmd -appsonly -nvidiaapp
      AMD     Adrenalin even if Windows already installed a display driver.
              Choose Default in the installer. Leave Factory Reset off.
      Intel   Intel Driver & Support Assistant.
  - Mainboard drivers (ASUS boards): LAN, Wi-Fi, Bluetooth, audio, USB and
    the rest from the ASUS support page, see section 3.
  - With -noapps, NVIDIA setup uses an existing 7-Zip or opens the
    vendor installer. Vendor downloads have timeouts and limited retries.
  - Gaming stack (-gaming; skip with -nogaming or -noapps):
      Visual C++ 2015-2022 (32+64-bit), DirectX legacy runtime, .NET 10
      Desktop Runtime and Steam.
  - Optional extra launchers and utilities (individual opt-in switches):
      -battlenet (Battle.net), -epic (Epic Games), -ea (EA app),
      -ubisoft (Ubisoft Connect), -gog (GOG Galaxy), -sevenzip (7-Zip),
      -discord (Discord), -obs (OBS Studio), -vlc (VLC media player).
  - Optional browsers via WinGet (excluded from -all and -noapps)
      Use -firefox for Mozilla Firefox, -chrome for Google Chrome or both.
      Each browser handles its own updates. To choose a default, open
      Settings > Apps > Default apps. Remove browsers under Installed apps.
  - Logitech G HUB (-lghub only, excluded from -all and -noapps)
      Follow the WinGet installer and update in G HUB. To remove it, use
      Settings > Apps > Installed apps. For a manual install, visit
      https://www.logitechg.com/en-us/innovation/g-hub.html
  - Optional ASUS software (-armoury only, excluded from -all and -noapps):
      Follow the Armoury Crate installer. Skip Aura Creator if you do not
      need it. Update in Armoury Crate. To remove it, use the uninstall tool:
      $ArmouryPage
      For recognized Corsair RGB kits, follow the memory plugin installer,
      even if Armoury Crate was already installed. Setup checks the ZIP hash
      and Corsair's signature. It does not install iCUE. After restarting,
      check Armoury Crate > Aura Sync for your memory. Remove the plugin in
      Settings > Apps > Installed apps. If RAM detection failed, see
      $($CorsairAura.Page)
  - App groups (combine them, or -all for all groups):
      -gaming   Game runtimes (VC++, DirectX, .NET 10) and Steam
      -hwinfo   HWiNFO without the other tuning tools
      -tuning   MSI Afterburner + RivaTuner (its overlay), HWiNFO, CPU-Z, GPU-Z
      -riot     Valorant, League of Legends (EU servers, see the app list)
      -other    Display Driver Uninstaller, OBS Studio
      -dev      Git, GitHub CLI, VS Code, Cursor, PowerShell 7, Python 3.14,
                Node.js LTS, C++ Build Tools + Rust, CMake, Ninja, ripgrep,
                fd, jq, Claude Code, OpenCode, Codex CLI (see section 6)
  - Samsung Magician (-magician only, separate from -all)
      Follow Samsung's signed installer. Use the app for updates. To remove
      it, open Settings > Apps. Setup never flashes SSD firmware.
      $MagicianPage
    For the default setup plus both tools, run windows-setup.cmd -hwinfo -magician
  - Gaming settings, only with -tweaks, see section 8.

The app list sits in windows\lib\catalog.ps1. Add or remove lines
there; find package ids with:  winget search <name>
After driver setup, restart when prompted. Verify with -check and your flags.


2. KEEPING DRIVERS UP TO DATE
-----------------------------
Re-run the script (or -check to only look). It compares the installed NVIDIA
driver, AMD Software (Adrenalin), AMD chipset driver and, on ASUS boards, the
driver of every device a mainboard package is for with the newest version, and
shows UPDATE where a newer one exists. Apps installed with winget get UPDATE
too (launchers that update themselves are left out). The setup run installs
exactly those. In between:
  NVIDIA  NVIDIA App > Drivers. "Game Ready" is right for gaming.
  AMD     AMD Software > Settings (gear) > System > Check for updates.
          With a Radeon and Ryzen integrated graphics, check both in Device
          Manager. Connect your gaming monitor to the Radeon. Check Smart
          Access Memory in AMD Software after enabling Resizable BAR.
  Apps    winget upgrade --all    (updates everything installed with winget)

Clean GPU driver install (after problems or when switching NVIDIA <-> AMD):
  run with -other to get Display Driver Uninstaller, boot into Safe Mode,
  run DDU "Clean and restart", then run this script again.

After AMD Cleanup Utility:
  To avoid a background driver download, get the full Adrenalin installer
  from AMD before disconnecting. Run that installer offline, restart, then
  reconnect. Auto-Detect and this setup script need Internet access.


3. MAINBOARD DRIVERS AND BIOS
-----------------------------
Your board: $($b.Maker) $($b.Model), BIOS $($b.Bios) from $($b.BiosDate)
Support page: $(Get-BoardSupportUrl)

ASUS boards: the script reads the same driver list as the ASUS support page
(no DriverHub or Armoury Crate needed). For each chip it takes the newest
package, checks the download against the SHA-256 checksum ASUS publishes, and
installs it silently with ASUS's own install command, but only if:
  - the package is for hardware this PC has (a board can come with a Realtek
    or a MediaTek Wi-Fi chip; only the one you have is installed), and
  - the installed driver is older, or is Windows' generic driver.
For a generic USB Bluetooth adapter with Code 43, setup tries PnPUtil once
with a single Bluetooth INF in the verified ASUS archive. If ASUS omits
a model from its setup list, setup checks the INF for a matching USB ID
and interface. It checks the catalog signature and skips ambiguous matches.
After install or restart, setup checks the same adapter, driver signature,
provider, version and published INF checksum. Check pairing in Windows.
Use -nodrivers to skip recovery. For rollback, open Device
Manager > Bluetooth > adapter > Properties > Driver > Roll Back Driver.
Left out on purpose: chipset (comes from AMD directly and is newer), GPU
drivers, BIOS, RAID, and the ASUS utilities (Armoury Crate, AI Advisor).
The check compares versions with the hardware ids from the ASUS list, without
downloading anything. Setup skips archives without a valid SHA-256 and
inspects verified packages for hardware IDs. Check Device Manager for error
codes or unverified drivers. Setup caches IDs and version by archive hash.
Each run checks all matching devices again. Old outcome records are ignored.
Cache file:
  $AsusStateFile
Delete a line there (or the whole file) to make the script look at that
package again.

Other boards (MSI, Gigabyte, ASRock): they have no public driver list, so use
the support page above, or the maker's tool:
  MSI       MSI Center (winget install MSI.MSICenter)
  Gigabyte  Gigabyte Control Center
  ASRock    the support page (Download > Drivers / BIOS)
Update the BIOS from the BIOS itself (ASUS EZ Flash, MSI M-Flash, Gigabyte Q-Flash,
ASRock Instant Flash) with the file on a FAT32 USB stick. A BIOS update resets
the BIOS settings: check section 4 again afterwards.
On Ryzen X3D CPUs a recent BIOS matters: it carries the AGESA updates that make
the V-Cache scheduling work properly.


4. BIOS CHECKLIST
-----------------
$(Get-BiosChecklist | Out-String)

5. NVIDIA / AMD SETTINGS
------------------------
NVIDIA (NVIDIA App and NVIDIA Control Panel):
  - Run windows-setup.cmd -check -gpuonly after reboot. Use -health for
    nvidia-smi details. Check Resizable BAR under System Information.
  - G-SYNC on (Control Panel > Set up G-SYNC, full screen and windowed).
  - Vertical sync "On" in the Control Panel, off in the games.
  - In games: NVIDIA Reflex "On" (or On + Boost). With G-SYNC + V-Sync + Reflex
    the frame rate stays under the refresh rate by itself.
  - NVIDIA App > Graphics > per game: DLSS overrides (newer DLSS model,
    Frame Generation) for games that ship an old DLSS.
  - Instant replay / recording: NVIDIA App overlay (Alt+Z).
AMD (AMD Software):
  - Setup checks the provider, signature and loaded version per adapter.
    After downloading, setup rechecks the primary GPU, driver version and
    Windows Update activity. Resolve device errors before trying again.
    Setup verifies the same primary adapter and Adrenalin version after
    installation. Adding the app can leave a healthy driver unchanged.
    With -noapps, only the driver matters. Choose Driver Only if wanted.
    Check unlisted versions in AMD Software and Device Manager.
    A missing secondary iGPU alone never triggers another full install.
    Check any unresolved iGPU in Device Manager after restarting.
    Setup leaves Windows Update policies alone. Windows can still install
    drivers independently, including while setup waits for a restart.
  - If a display driver times out, leave tuning at defaults. Check Device
    Manager and Reliability Monitor (perfmon /rel) before another install.
Both: Settings > Display > Advanced display: pick the highest refresh rate.
The report shows the refresh rate the display runs at now.


6. LAUNCHERS AND DEV TOOLS
--------------------------
Launchers:
  - Put game libraries on the fastest drive. Steam: Settings > Storage.
    Battle.net: Settings > Downloads > Default install location.
  - Battle.net is installed to $PF86\Battle.net.
  - Turn off "start with Windows" in each launcher you do not use daily.
  - EA, Ubisoft and Battle.net games bought on Steam still need their launcher.

Dev tools (-dev):
  - Open a new terminal after the install: only new ones see the new PATH.
  - First steps:
      git config --global user.name "Your Name"
      git config --global user.email "you@example.com"
      gh auth login
      claude          (Claude Code; opencode, codex and agy work the same way)
    Each AI tool asks you to sign in on its first start.
  - The C++ Build Tools are installed before Rust because Rust on Windows uses
    Microsoft's linker. Check:  rustc --version   cargo --version
    They are large (about 5 GB) and the install takes a while.
  - Python: use the "py" launcher, for example  py -m pip install <package>
  - Updates for all of them:  winget upgrade --all
  - Linux on Windows (the Distrobox of Windows) is WSL. The script leaves it
    out because it turns on Windows' virtual machine platform and needs a
    reboot. When you want it:  wsl --install   (installs Ubuntu)


7. ANTI-CHEAT
-------------
  - Valorant / League (Vanguard): Windows 11 needs TPM 2.0 and Secure Boot on.
  - Battlefield 6 (Javelin), Call of Duty (Ricochet): Secure Boot on.
  - FACEIT: Memory integrity (Core isolation) may be required. Leave it on.
  - Do not use "debloat" scripts that remove Xbox/Game Bar services: some games
    and the X3D V-Cache driver depend on them.


8. GAMING SETTINGS (-tweaks) AND HOW TO UNDO THEM
-------------------------------------------------
Gaming settings require -tweaks and the signed-in desktop account.
Setup leaves GPU scheduling, windowed optimizations and variable refresh rate
alone. Check these under Settings > System > Display > Graphics.
To remove enabled overrides used by older releases, run this by itself:
  windows-setup.cmd -resetgraphics
This clears enabled GPU scheduling for the PC and the two enabled DirectX
preferences for your account. Earlier versions did not save previous values.
Manually enabled overrides can look identical and will also be cleared.
Explicit Off values and other settings stay. Restart Windows. To re-enable
a preference, use Graphics settings.
  Game Mode on
      Settings > Gaming > Game Mode.
  Background game recording off (Game Bar and its overlay stay)
      Settings > Gaming > Captures > "Record what happened".
  Mouse acceleration off ("Enhance pointer precision", after sign-out)
      Settings > Bluetooth & devices > Mouse > Additional mouse settings
      > Pointer Options.
  Fast Startup off
      Control Panel > Power Options > Choose what the power buttons do.
      Fast Startup is half-hibernation: drivers do not fully reload on shutdown
      and a dual-boot Linux sees the Windows drives as locked.
  Balanced power plan (dual-CCD Ryzen X3D only)
      AMD's V-Cache driver decides which cores a game uses, and it needs the
      Balanced plan. Other plans can put games on the wrong CCD.
      Control Panel > Power Options.
  Hardware clock in UTC (only with -utc, independent of -tweaks)
      Linux keeps the hardware clock in UTC, Windows in local time; without this
      the clock is off by 1-2 hours after switching. Undo:
      reg delete HKLM\SYSTEM\CurrentControlSet\Control\TimeZoneInformation /v RealTimeIsUniversal /f


9. TROUBLESHOOTING
------------------
  "winget is not recognized"
      Microsoft Store > Library > update "App Installer", then run again.
  An app fails to install
      Run the line by hand to see the reason:
        winget install --id <Id> --exact --source winget
      The ids are in the app list in windows\lib\catalog.ps1.
  Bluetooth still reports Code 43
      Restart and check Device Manager. If the error remains, download the
      Bluetooth package for your adapter from the board support page.
      Extract it, then use Update driver > Browse my computer for drivers
      and include subfolders. Check pairing after the next restart.
  An ASUS driver shows UPDATE although it is current
      ASUS and the driver sometimes number the same version differently.
      The row shows both numbers; compare them on the ASUS support page.
  An ASUS driver should be installed again
      Delete its line in $AsusStateFile and run the script.
  AMD download opens a web page instead
      AMD sometimes blocks scripted downloads. Click Download on the page that
      opened, run the file, then run the script again.
  X3D: games stutter or use the wrong cores
      Check that "AMD 3D V-Cache Performance Optimizer" exists in services.msc,
      the power plan is Balanced, and Game Bar is installed. Restore Game Bar
      from Microsoft Store and repair AMD Chipset Software if needed.
  NVMe / SSD drives
      Check firmware versions and drive health in the drive vendor's tool
      (for example Samsung Magician) or with windows-setup.cmd -health.
      Back up before firmware changes. Setup does not flash SSD firmware.
  Everything the script printed is in the log: $LogFile


10. CURRENT SYSTEM STATE
------------------------
The same report as -check, from when this file was written.
OK = installed and current   UPDATE = a newer version exists   MISSING = not set up
REBOOT = takes effect after a reboot   off = optional and not installed/set
update = optional, installed, newer version exists (not counted)
check = unverified, for example an unavailable catalog or unexamined ASUS ZIP
Setup and check return nonzero for failed or incomplete work. A reboot
alone does not count as a failure. Guide mode only reports file creation.
info = for your information, not counted

"@
  if (-not $ReuseReport) { Report }
  $g += ($script:Lines -join "`r`n")
  Set-Content -LiteralPath $GuideFile -Value $g -Encoding UTF8 -ErrorAction Stop
}
