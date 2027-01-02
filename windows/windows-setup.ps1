<#
Windows 10/11 setup
Installs: Windows updates in rounds with recovery through WinGet setup,
          NVIDIA drivers or AMD Software Adrenalin Edition, the AMD chipset
          driver (or Intel's driver assistant), the newest ASUS mainboard drivers
          that match this PC's hardware, and the lean gaming stack (game
          runtimes and Steam).
          Verifies app and driver results across restarts. Waits for servicing
          and checks Radeon versions before launching an installer.
          Tries a matching ASUS driver for generic USB Bluetooth Code 43.
          See the BIOS checklist.
          Skips AMD display drivers in all Windows Update rounds, including
          integrated graphics. Rechecks eligible updates at the end.
          More launchers, apps, dev tools and gaming settings are opt-in.
Save work first. Scripted restarts use a 60-second timer. P postpones.
A vendor installer can also initiate its own restart.
Sign in again and approve UAC. Keep the setup folder in place until finished.
It compares what is installed with the newest version first and only installs
what is missing or outdated, so it is safe to re-run at any time.

Running with no arguments (or double-clicking windows-setup.cmd) opens the
interactive menu. Explicit flags skip it.
  -help      show defaults, examples and recovery
  -menu      choose, preview, save or resume a setup
  -profile minimal|gaming|developer|workstation|custom
  -config FILE / -exportconfig FILE   load or save local JSON options
  -preview   show the plan without elevation or setup changes
  -health    read-only health and recent display events
  -undotweaks  restore backed-up gaming settings
  -chipsetonly -gpuonly -boardonly -bluetoothonly   pick one driver task
  -nochipset -noboard -nogaming -nodev -noaura   skip components or groups
  -nosteam -noruntimes -noobs -nohwinfo -novscode -nocursor -noaitools
  -steam -runtimes -battlenet -epic -ea -ubisoft -gog -sevenzip
  -discord -obs -vlc -vscode -cursor -aitools   select individual installs
  Select or exclude individual tools. M manages local profiles.
  -afterburner -rtss -cpuz -gpuz -git
  -githubcli -pwsh -python -nodejs -buildtools
  -rust -cmake -ninja -ripgrep -fd
  -jq -antigravity -claude -opencode -codex -agy
  -valorant -league -ddu -noafterburner -nortss
  -nocpuz -nogpuz -nogit -nogithubcli -nopwsh
  -nopython -nonodejs -nobuildtools -norust -nocmake
  -noninja -noripgrep -nofd -nojq -noantigravity
  -noclaude -noopencode -nocodex -noagy -novalorant
  -noleague -noddu
Or in PowerShell:  powershell -ExecutionPolicy Bypass -File .\windows-setup.ps1
  -check      show what is installed, what has an update, change nothing (no admin needed)
  -guide      only write the instructions file (no admin needed)
  -noupdate   skip Windows Update and script-initiated restarts
  -norestart  disable script-initiated restarts, still resume at sign-in
  -cancelresume  remove this folder's pending task and progress, then exit
  -version      show the release version
  -diagnostics  save a local ZIP, optionally with -profile or -config
  -appsonly   gaming stack by default or just the app flags you specify
              excluding the last saved app stops setup
  -upgrade    upgrade already-installed selected apps only (implies -appsonly;
              never installs missing apps)
  -driversonly  vendor drivers only, no Windows Update
  -nogpu      skip graphics installation, keep chipset and board drivers
  -nodrivers  skip the GPU, chipset and mainboard drivers
  -noapps     skip apps and allow a driver-only Radeon installation
  -firefox    install Mozilla Firefox through WinGet (separate from -all)
  -chrome     install Google Chrome through WinGet (separate from -all)
  -lghub      install Logitech G HUB through WinGet (separate from -all)
  -nvidiaapp  add the NVIDIA App on a GeForce PC (separate from -all)
  -magician   run Samsung Magician setup for SSDs (separate from -all)
  -armoury    ASUS Armoury Crate and Aura Sync for known Corsair RGB kits
              (separate from -all)
  -utc        use UTC for the hardware clock (dual boot, independent of -tweaks)
  -tweaks     gaming settings without changing GPU scheduling, VRR or windowed games
  -resetgraphics  clear enabled graphics overrides and exit (run alone)
  App groups (combine as you like, -all for all groups):
  -gaming     game runtimes (VC++, DirectX, .NET) and Steam
  -hwinfo     HWiNFO without the other tuning tools
  -tuning     MSI Afterburner + RivaTuner, HWiNFO, CPU-Z, GPU-Z
  -riot       Valorant, League of Legends
  -other      Display Driver Uninstaller, OBS Studio
  -dev        dev tools: Git, GitHub CLI, VS Code, Cursor, PowerShell 7, Python,
              Node.js, Rust + C++ build tools, CMake, Ninja, ripgrep, fd, jq,
              Antigravity, Claude Code, OpenCode, Codex CLI, Antigravity CLI
#>
param(
  [switch]$help, [switch]$version, [switch]$menu, [switch]$preview, [switch]$health,
  [switch]$undotweaks,
  [string]$profile, [string]$config, [string]$exportconfig,
  [switch]$nogaming, [switch]$nodev,
  [switch]$afterburner, [switch]$rtss, [switch]$cpuz, [switch]$gpuz,
  [switch]$git, [switch]$githubcli, [switch]$pwsh, [switch]$python,
  [switch]$nodejs, [switch]$buildtools, [switch]$rust, [switch]$cmake,
  [switch]$ninja, [switch]$ripgrep, [switch]$fd, [switch]$jq,
  [switch]$antigravity, [switch]$claude, [switch]$opencode, [switch]$codex, [switch]$agy,
  [switch]$valorant, [switch]$league, [switch]$ddu, [switch]$noafterburner, [switch]$nortss,
  [switch]$nocpuz, [switch]$nogpuz, [switch]$nogit, [switch]$nogithubcli,
  [switch]$nopwsh, [switch]$nopython, [switch]$nonodejs, [switch]$nobuildtools,
  [switch]$norust, [switch]$nocmake, [switch]$noninja, [switch]$noripgrep,
  [switch]$nofd, [switch]$nojq, [switch]$noantigravity, [switch]$noclaude,
  [switch]$noopencode, [switch]$nocodex, [switch]$noagy, [switch]$novalorant,
  [switch]$noleague, [switch]$noddu,
  [switch]$nosteam, [switch]$noruntimes,
  [switch]$noobs, [switch]$nohwinfo, [switch]$novscode, [switch]$nocursor, [switch]$noaitools,
  [switch]$noaura,
  [switch]$nochipset,
  [switch]$noboard,
  [switch]$chipsetonly,
  [switch]$gpuonly,
  [switch]$boardonly,
  [switch]$bluetoothonly,
  [switch]$steam,
  [switch]$battlenet,
  [switch]$epic,
  [switch]$ea,
  [switch]$ubisoft,
  [switch]$gog,
  [switch]$discord,
  [switch]$obs,
  [switch]$vlc,
  [switch]$runtimes,
  [switch]$vscode,
  [switch]$cursor,
  [switch]$aitools,
  [switch]$sevenzip,
  [switch]$check,
  [switch]$guide,
  [switch]$noupdate,
  [switch]$norestart,
  [switch]$cancelresume,
  [switch]$resume,   # set by this folder's sign-in task
  [switch]$appsonly,
  [switch]$upgrade,
  [switch]$driversonly,
  [switch]$nogpu,
  [switch]$diagnostics,
  [switch]$nodrivers,
  [switch]$noapps,
  [switch]$armoury,
  [switch]$lghub,
  [switch]$firefox,
  [switch]$chrome,
  [switch]$utc,
  [switch]$tweaks,
  [switch]$resetgraphics,
  [switch]$notweaks,  # old flag, tweaks are off by default now; kept so old commands still run
  [switch]$gaming,
  [switch]$tuning,
  [switch]$hwinfo,
  [switch]$magician,
  [switch]$nvidiaapp,
  [switch]$riot,
  [switch]$other,
  [switch]$dev,
  [switch]$all,
  [switch]$elevated   # set by the script itself when it restarts as admin
)

# Native tools (winget, 7z) write to stderr; "Stop" would turn that into errors
# in Windows PowerShell 5.1. Failures are checked by exit code instead.
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'   # the progress bar makes downloads 10x slower in PS 5.1
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$ConfigRoot = $PSScriptRoot
$SetupVersion = 'development'
$versionFile = Join-Path $PSScriptRoot 'VERSION.txt'
if (Test-Path -LiteralPath $versionFile -PathType Leaf) {
  $tag = Get-Content -LiteralPath $versionFile -TotalCount 1
  if ($tag -match '^v[0-9]+\.[0-9]+\.[0-9]+$') { $SetupVersion = $tag }
}
$SetupScript = $PSCommandPath
$ScriptDir   = $PSScriptRoot
$LibDir      = Join-Path $ScriptDir 'lib'
foreach ($mod in 'options.ps1','catalog.ps1','hardware.ps1','updates.ps1','report.ps1','install.ps1') {
  if (-not (Test-Path -LiteralPath (Join-Path $LibDir $mod) -PathType Leaf)) {
    Write-Error "Missing lib\$mod next to windows-setup.ps1. Extract the complete windows-setup archive and keep its lib\ folder intact."
    exit 1
  }
}
. (Join-Path $LibDir 'options.ps1')

# Simple binding permits -ea (EA app), reserved by advanced functions.
# Reject unbound input before any action, including elevation.
if ($args.Count) { throw 'Unknown arguments. See -help.' }
if ($version) { Write-Host $SetupVersion; exit 0 }
if ($help) { Show-SetupHelp; exit 0 }
if ($menu -or $PSBoundParameters.Count -eq 0) {
  if ($menu -and $PSBoundParameters.Count -ne 1) { throw 'Use -menu alone.' }
  Start-SetupMenu
  exit $LASTEXITCODE
}
foreach ($key in 'profile','config','exportconfig') {
  if ($PSBoundParameters.ContainsKey($key) -and -not $PSBoundParameters[$key]) { throw "Missing value for -$key" }
}
if ($diagnostics -and @($PSBoundParameters.Keys | Where-Object { $_ -notin 'diagnostics','profile','config' }).Count) {
  throw 'Run -diagnostics by itself or with -profile or -config.'
}
$single = @('undotweaks','resetgraphics','cancelresume','health' | Where-Object { $PSBoundParameters[$_] })
if ($single.Count -and @($PSBoundParameters.Keys | Where-Object { $_ -ne 'elevated' }).Count -ne 1) {
  throw "Run -$($single[0]) by itself."
}
if (@('check','guide','preview','resume','exportconfig' | Where-Object { $PSBoundParameters[$_] }).Count -gt 1) {
  throw 'Choose just one output or resume mode.'
}
$Mode = 'apply'
if ($guide) { $Mode = 'guide' }
if ($check -or $health) { $Mode = 'check' }
if ($preview) { $Mode = 'preview' }
$SetupOptions = Resolve-SetupOptions $profile $config @($PSBoundParameters.Keys | Where-Object {
  $_ -in (Get-SetupSwitches) -and $PSBoundParameters[$_]
})
foreach ($flag in ($SetupOptions -split ' ')) {
  if ($flag) { Set-Variable -Name $flag.Substring(1) -Value ([switch]$true) }
}
$DoTweaks = [bool]($tweaks -and -not $notweaks)

if ($diagnostics) {
  try {
    $ErrorActionPreference = 'Stop'
    $preset = if ($profile) { $profile } elseif ($config) { 'custom' } else { 'default' }
    Save-SetupDiagnostics $preset $SetupOptions
  } catch { Write-Error $_; exit 1 }
  exit 0
}
$scope = Resolve-SetupScope $SetupOptions
if ($exportconfig) { Export-SetupConfig $exportconfig $SetupOptions; exit 0 }
if ($upgrade) { $appsonly = $true }
$nochipset = $scope.SkipChipset
$nogpu = $scope.SkipGpu
$noboard = $scope.SkipBoard
$nodrivers = $scope.SkipDrivers -or ($nochipset -and $nogpu -and $noboard)
$IncludeAdrenalin = ($gpuonly -and -not $noapps) -or $health
$noapps = $scope.SkipApps
$noupdate = $scope.SkipUpdates

function Test-Admin {
  $id = [Security.Principal.WindowsIdentity]::GetCurrent()
  ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if ($Mode -eq 'apply' -and -not (Test-Admin)) {
  Write-Host 'Asking for admin rights...'
  $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-elevated')
  if ($elevated) { Write-Error 'Administrator rights are required for setup.'; exit 1 }
  if ($undotweaks) { $argList += '-undotweaks' }
  if ($resetgraphics) { $argList += '-resetgraphics' }
  if ($resume) { $argList += '-resume' }
  if ($cancelresume) { $argList += '-cancelresume' }
  if ($SetupOptions) { $argList += $SetupOptions }
  try {
    $child = Start-Process powershell.exe -Verb RunAs -ArgumentList $argList -PassThru -ErrorAction Stop
    $null = $child.Handle
    $child.WaitForExit()
    exit $child.ExitCode
  } catch { Write-Error $_.Exception.Message; exit 1 }
}

# Everything the script writes stays in its own folder: the guide, the log of the
# last run, the list of handled ASUS packages, and a private subfolder for each run.
$ResumeFile    = Join-Path $ScriptDir 'windows-setup-resume.json'
$GuideFile     = Join-Path $ScriptDir 'windows-setup-guide.txt'
$LogFile       = Join-Path $ScriptDir 'windows-setup.log'
$AsusStateFile = Join-Path $ScriptDir 'asus-drivers.txt'
$DownloadRoot  = Join-Path $ScriptDir 'downloads'
$Downloads     = Join-Path $DownloadRoot ([IO.Path]::GetRandomFileName())
$PF86      = ${env:ProgramFiles(x86)}

$script:NeedReboot = $false
$script:Failed = New-Object System.Collections.Generic.List[string]
$script:Manual = New-Object System.Collections.Generic.List[string]

. (Join-Path $LibDir 'catalog.ps1')
. (Join-Path $LibDir 'hardware.ps1')
. (Join-Path $LibDir 'updates.ps1')
. (Join-Path $LibDir 'report.ps1')

# --- Modes without changes ------------------------------------------------------
if ($preview) {
  Write-Host "PC setup $SetupVersion"
  Write-Host "Preview of setup $SetupOptions"
  Get-PlanSummary $SetupOptions $scope | ForEach-Object { Write-Host $_ }
  Write-Host "Estimated system space for a fresh setup: $((Get-StorageEstimate $scope) / 1GB) GiB plus installer workspace."
  Write-Host 'PENDING items need installation or review. Catalog availability and hardware checks can change the plan.'
  if (-not $noupdate) { Write-Host 'Windows Update will run first. Several restarts may be needed.' }
  if (-not $nodrivers -or -not $noapps) { Write-Host 'Vendor installers may request a restart.' }
  if ($norestart -or $noupdate) { Write-Host 'Script-initiated restarts disabled.' }
  Report -BeforeSetup
  exit 0
}
if ($health) { $noapps = $true }
if ($Mode -eq 'check') { Report; exit (Get-SetupExitCode) }
if ($Mode -eq 'guide') { Write-GuideFile; Write-Host "Wrote $GuideFile"; exit }

# --- Apply ----------------------------------------------------------------------
. (Join-Path $LibDir 'install.ps1')

# Finish servicing Windows before querying vendor catalogs or installing apps.
$ResumeOwner = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$ResumeTask = Get-ResumeTaskName
$ResumeDescription = "Resume Windows updates for $SetupScript"

if ($cancelresume) {
  try {
    if (Test-Path -LiteralPath $ResumeFile -PathType Leaf) {
      $record = Get-Content -LiteralPath $ResumeFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
      if ($record.Owner -ne $ResumeOwner) { throw 'Cancel from the account that started setup.' }
    }
    Remove-UpdateResume
    Info 'Resume cancelled. Installed updates are unchanged.'
    exit 0
  } catch { Write-Error $_; exit 1 }
}
# A manual launch and the delayed sign-in task can arrive together.
$runLock = [Threading.Mutex]::new($false, 'Global\PCSetupWindowsInstall')
try { $locked = $runLock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
if (-not $locked) { $runLock.Dispose(); Write-Error 'Setup is already running.'; exit 1 }
$script:OwnDownloads = $false
$script:KeepDownloads = $false
$logging = $false
try {
$pendingResume = Test-Path -LiteralPath $ResumeFile -PathType Leaf
if ($undotweaks) {
  if ($pendingResume) { throw 'Finish or cancel setup before restoring settings.' }
  Invoke-GamingSettings -Undo
  Info 'Gaming settings restored. Sign out or reboot to finish.'
  exit 0
}
if ($resetgraphics) {
  if ($pendingResume) { throw 'Finish or cancel pending setup before resetting graphics.' }
  Reset-GraphicsPreferences
  exit 0
}
if ($resume -and -not $pendingResume) {
  try { Remove-UpdateResume } catch { Write-Error $_ }
  Write-Error 'Resume file missing. Start setup manually.'
  exit 1
}
try { Start-Transcript -Path $LogFile -Append:$pendingResume -Force -ErrorAction Stop | Out-Null; $logging = $true } catch { Warn 'Could not start the setup log.' }
try {
  if ($pendingResume) {
    $progress = Read-UpdateProgress
    if ($progress.Boot -ne (Get-BootStamp)) { $progress.Boots++ }
    Register-UpdateResume $progress -Checkpoint -Recover:(-not $resume)
    Info "Continuing after restart $($progress.Restarts)."
  } else { $progress = New-UpdateProgress }
  Step 'Pre-install checks'
  Invoke-Preflight
  if ($noupdate -and -not $nodrivers) { Assert-DriverReady }
  if (-not $noupdate) {
    Step 'Windows Update'
    $stage = Invoke-UpdateRounds $progress
    if ($stage -eq 'restart') {
      Register-UpdateResume $progress
      Request-UpdateRestart $progress
      exit 0
    }
    if ($stage -ne 'ready') { throw 'Windows Update did not finish.' }
    Info 'Windows Update complete.'
  }
} catch {
  Fail "Setup paused before vendor drivers and apps. $($_.Exception.Message)"
  if ($progress -and $progress.StartTicks) { Write-Host (Get-RunSummary $progress) }
  Warn 'Resolve the issue above and run the same command again.'
  if ($elevated) { Read-Host ' Press Enter to close' | Out-Null }
  exit 1
}

$createdRoot = -not (Test-Path -LiteralPath $DownloadRoot)
New-Item -ItemType Directory -Path $Downloads -ErrorAction Stop | Out-Null
$script:OwnDownloads = $true

if ($DoTweaks -and -not (Test-DesktopOwner)) {
  $DoTweaks = $false
  $script:Manual.Add('Gaming settings skipped. Run -tweaks from the signed-in desktop account with its own admin rights.')
}

if (-not $nodrivers -and (Test-DriverInstallerBusy -1 ([datetime]::MinValue))) {
  throw 'A driver installer is already running. Wait for it to finish before retrying.'
}
if ($progress.Driver) { Complete-AmdStage $progress }
if ($progress.PendingInstall) { Finish-InstallRecord -Interrupted }
Step 'Current state'
Report -BeforeSetup

$needAppSource = -not $noapps -and ($armoury -or @(Get-SelectedApps).Count)
if ($needAppSource -or (-not $nodrivers -and ((-not $nogpu -and (Get-MainGpuVendor) -eq 'Intel') -or (-not $nochipset -and -not (Test-AmdCpu))))) {
  Step 'Preparing winget'
  if (Ensure-Winget) {
    & winget source update --name winget --disable-interactivity | Out-Null
    if ($LASTEXITCODE -eq 0) {
      Info 'winget ready'
      $upgradeSource = $false
      if (-not $noupdate -and -not $noapps) {
        try { $upgradeSource = Test-WingetList @{ Id = 'Microsoft.AppInstaller' } -Updates }
        catch { Warn 'Check App Installer updates in Microsoft Store > Library.' }
      }
      if ($upgradeSource) {
        Start-InstallRecord 'Microsoft.AppInstaller' 'Apps updated'
        & winget upgrade --id Microsoft.AppInstaller --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
        $code = $LASTEXITCODE
        $result = Get-WingetResult $code
        if ($code -eq 0) { Finish-InstallRecord }
        elseif ($result -in 'done','failed') { Finish-InstallRecord -Failed }
        if ($result -in 'finish','retry','restarting') { Request-WingetRestart 'Microsoft.AppInstaller' $result $progress }
        elseif ($result -eq 'failed' -and $code -ne 0x8A150014) {
          Warn 'Check App Installer updates in Microsoft Store > Library.'
        }
      }
    }
    else { Warn 'Could not refresh the winget catalog. Versions may be outdated.' }
  }
  else { Fail 'winget is missing: update "App Installer" in the Microsoft Store, then run again' }
}

if (-not $nodrivers) {
  $script:DevInv = $null; $script:AsusStatus = $null  # Windows Update may have installed drivers
  Assert-DriverReady
  if (-not $nochipset) {
    Step 'Chipset driver'
    if (Test-AmdCpu) {
      $have = Get-AmdChipsetInstalled; $new = Get-AmdChipsetLatest
      if ($have -and -not $new) { Warn "Could not check AMD chipset $have for updates. See $(Get-AmdChipsetPage)" }
      elseif ($have -and $have -ge $new.Version) { Skip "AMD chipset driver $have" }
      else {
        $exe = if ($new) { Get-Installer $new.Url 'Advanced Micro Devices' } else { $null }
        if ($exe) {
          Info "starting the AMD chipset installer $($new.Version): follow its window"
          if (Invoke-AmdInstaller $exe 'chipset' $new.Version $progress) { exit 0 }
        } else {
          Start-Process (Get-AmdChipsetPage)
          $script:Manual.Add('AMD chipset driver: download "AMD Chipset Drivers" on the AMD page that opened and run it')
        }
      }
    } else {
      Install-App @{ Name = 'Intel Driver & Support Assistant'; Id = 'Intel.IntelDriverAndSupportAssistant' }
      if ($nogpu) { $script:Manual.Add('Intel: choose chipset updates only in Driver & Support Assistant.') }
      else { $script:Manual.Add('Intel: review updates in Driver & Support Assistant.') }
    }
  }
  if (-not $nogpu) {
    $gpu = Get-MainGpuVendor
    Step "GPU driver ($gpu)"
    switch ($gpu) {
      'NVIDIA' { Install-NvidiaDriver }
      'AMD' {
        if (Invoke-RadeonSetup $progress) { exit 0 }
      }
      'Intel' { Install-App @{ Name = 'Intel Driver & Support Assistant'; Id = 'Intel.IntelDriverAndSupportAssistant' } }
      default { Skip 'no graphics card found' }
    }
  }
  if (-not $noboard) {
    if (Test-AsusBoard) {
      Step 'Mainboard drivers (ASUS)'
      $handled = @{}
      if ($progress.BluetoothAttempt) {
        $handled[$progress.BluetoothAttempt.Id] = $true
        Confirm-BluetoothRecovery $progress.BluetoothAttempt
      }
      $pending = @(Get-AsusPending)
      if (@(Get-AsusPackages).Count -eq 0) { Fail "could not read the ASUS driver list, get them from $(Get-BoardSupportUrl)" }
      elseif ($pending.Count -eq 0) { Skip 'no automatic ASUS driver updates pending' }
      else {

        # Devices a newer package already covered in this run. The list is newest
        # first, so an older package for the same chip is never installed over it.
        foreach ($p in $pending) {
          Info "$($p.Category): $($p.Title)"
          if (-not $p.Url -or $p.Url -notmatch '^https://[a-z0-9.-]+\.asus\.com/' -or $p.File -match '[\\:]' -or $p.Sha256 -notmatch '^[a-f0-9]{64}$' -or -not $p.Sha256) {
            Fail "ASUS $($p.Title): missing or invalid download URL or SHA-256"
            continue
          }
          $zip = Join-Path $Downloads $p.File
          if (-not (Test-Path -LiteralPath $zip)) {
            try { Invoke-VendorRequest $p.Url $zip }
            catch { Fail "ASUS download failed: $($_.Exception.Message)"; continue }
          }
          if (-not (Test-Path -LiteralPath $zip) -or (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $p.Sha256) {
            Fail "ASUS $($p.Title): download failed or checksum does not match"
            Remove-Item $zip -Force -ErrorAction SilentlyContinue
            continue
          }
          # Short folder name: some ASUS zips nest deep enough to pass the 260-char path limit.
          $dir = Join-Path $Downloads 'asus'
          # Do not let an INF from an earlier package survive into this one.
          if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction Stop }
          try { Expand-Archive -LiteralPath $zip -DestinationPath $dir -Force -ErrorAction Stop }
          catch { Fail "ASUS $($p.Title): could not unpack ($($_.Exception.Message))"; continue }
          $ini = Get-ChildItem $dir -Recurse -Filter 'AsusSetup.ini' | Select-Object -First 1
          $cfg = @{}
          if ($ini) {
            foreach ($l in Get-Content $ini.FullName) {
              if ($l -match '^\s*([A-Za-z0-9_]+)\s*=\s*(.*?)\s*(;;.*)?$' -and -not $cfg.ContainsKey($Matches[1])) { $cfg[$Matches[1]] = $Matches[2] }
            }
          }
          $ids = @(Select-DeviceIds @("$($cfg['HardwareID'])".Split(',') | ForEach-Object { $_.Trim().ToUpperInvariant() } | Where-Object { $_ }))
          $want = ConvertTo-Version $cfg['Version']
          if (-not $want) { $want = ConvertTo-Version $p.Version }
          if ($ids.Count) { Save-AsusMetadata $p $ids $want }
          $match = @(Find-Devices $ids)
          if (-not $match.Count -and $p.Category -eq 'Bluetooth' -and (Get-BluetoothTarget $p)) {
            if (Invoke-BluetoothRecovery $p $dir $ids $want $handled $progress -Probe) { exit 0 }
            Remove-Item -LiteralPath $dir, $zip -Recurse -Force -ErrorAction SilentlyContinue
            continue
          }
          if ($ids.Count -eq 0) {
            Info '  no automatic install in this package, skipped'
            $script:Manual.Add("ASUS $($p.Title): install it from $(Get-BoardSupportUrl)")
            Remove-Item $dir, $zip -Recurse -Force -ErrorAction SilentlyContinue
            continue
          }
          if ($match.Count -eq 0) {
            Info '  not for the hardware in this PC'
            Remove-Item $dir, $zip -Recurse -Force -ErrorAction SilentlyContinue
            continue
          }
          $fresh = @($match | Where-Object { -not $handled.ContainsKey($_.Id) })
          if ($fresh.Count -eq 0) {
            Info '  a newer package for this hardware was already used'
            Remove-Item $dir, $zip -Recurse -Force -ErrorAction SilentlyContinue
            continue
          }
          if (Test-BluetoothTarget $p $match) {
            if (Invoke-BluetoothRecovery $p $dir $ids $want $handled $progress) { exit 0 }
            Remove-Item -LiteralPath $dir, $zip -Recurse -Force -ErrorAction SilentlyContinue
            continue
          }
          $result = Get-DriverStatus $fresh $want
          if ($result.Status -in 'problem','notpc') {
            if ($result.Status -eq 'problem') { $script:Manual.Add("ASUS $($p.Short) - $($result.Detail). Check Device Manager.") }
            continue
          }
          if ($result.Status -eq 'ok') {
            foreach ($dv in $fresh) { $handled[$dv.Id] = $true }
            Skip "ASUS $($p.Short) $($result.Have)"
            Remove-Item $dir, $zip -Recurse -Force -ErrorAction SilentlyContinue
            continue
          }
          if (Test-AsusOverlap $match $handled $want) {
            $script:Manual.Add("ASUS $($p.Title) overlaps a current or newer driver. Review the remaining devices manually.")
            continue
          }
          if (-not $cfg['SilentInstallRun'] -or -not $want) {
            $script:Manual.Add("ASUS $($p.Title): verify version and install from $(Get-BoardSupportUrl)")
            continue
          }
          $haveText = if ($result.Have) { $result.Have } else { 'missing or generic' }
          $wd = Join-Path $ini.DirectoryName "$($cfg['SilentInstallPath'])"
          if (-not (Test-Path $wd)) { $wd = $ini.DirectoryName }
          Info "  installing $want silently (installed: $haveText)"
          $timeout = 900
          if ("$($cfg['InstallFinishTimeOutSecond'])" -match '^\d+$') { $timeout = [math]::Max(300, [int]$cfg['InstallFinishTimeOutSecond'] * 2) }
          # cmd /s /c "..." keeps the quotes inside the ASUS command intact. Minimized,
          # not hidden, so a window that asks something can still be found.
          Assert-DriverReady
          Add-RunAction $progress 'Installer attempts' $p.File
          Register-UpdateResume $progress -Checkpoint
          $rc = Invoke-Installer cmd.exe ('/s /c "' + $cfg['SilentInstallRun'] + '"') $wd $timeout -Minimized -Driver
          if ($InstallerOk -contains $rc) {
            foreach ($dv in $fresh) { $handled[$dv.Id] = $true }
            Add-RunAction $progress 'Installer completions' $p.File
            Info "  done (exit code $rc)"
            if ($rc -in 3010,1641) {
              Register-UpdateResume $progress
              if ($rc -eq 3010) { Request-UpdateRestart $progress }
              exit 0
            }
            Remove-Item $dir, $zip -Recurse -Force -ErrorAction SilentlyContinue
          } else {
            $script:DevInv = $null   # Retry candidates against the actual state after a partial failure.
            Fail "ASUS $($p.Title): installer $(if ($null -eq $rc) { 'did not finish' } else { "exit code $rc" })"
          }
        }
      }
    } else {
      Step 'Mainboard drivers'
      Info "$((Get-Board).Maker) boards are not automated (only ASUS has a public driver list)."
      $script:Manual.Add("Mainboard drivers: $(Get-BoardSupportUrl)")
    }
  }
}


Install-SelectedApps
if ($progress.Owner) { Remove-UpdateResume }

if ($utc) {
  function Set-Reg($path, $name, $value, $type, $label) {
    if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
    if ("$(Get-Reg $path $name)" -eq "$value") { Skip $label; return }
    try { New-ItemProperty -Path $path -Name $name -Value $value -PropertyType $type -Force -ErrorAction Stop | Out-Null }
    catch { Fail "$label : $($_.Exception.Message)"; return }
    Add-RunAction $progress 'Settings' $label
    Info "set: $label"
  }
  Set-Reg $RegTime 'RealTimeIsUniversal' 1 DWord 'Hardware clock in UTC'
}
if ($DoTweaks) {
  Step 'Gaming settings'
  Invoke-GamingSettings
}

Step 'Final state'
$script:DevInv = $null; $script:AsusStatus = $null   # drivers may have changed
Report
$summary = Get-RunSummary $progress
$script:Lines.Add($summary)
Write-Host $summary
Write-GuideFile -ReuseReport

Step 'Done'
Write-Host " Verify in this folder with $(Get-CheckCommand)"
if ($script:Failed.Count) {
  Write-Host ' These did not work (details above and in the log):' -ForegroundColor Red
  foreach ($f in $script:Failed) { Write-Host "  - $f" }
}
if ($script:Manual.Count) {
  Write-Host ' Still to do by hand:' -ForegroundColor Yellow
  foreach ($m in $script:Manual) { Write-Host "  - $m" }
}
Write-Host " Board drivers and BIOS: $(Get-BoardSupportUrl)"
Write-Host " Guide: $GuideFile"
if ($script:NeedReboot -or (Test-RebootPending)) {
  Write-Host ' Restart now, then run -check with your original flags to verify setup.' -ForegroundColor Yellow
}
$resultCode = Get-SetupExitCode
} catch {
  Fail "Setup stopped. $($_.Exception.Message)"
  if ($progress -and $progress.StartTicks) { Write-Host (Get-RunSummary $progress) }
  $resultCode = 1
} finally {
  Clear-RunDownloads
  if ($logging) { try { Stop-Transcript | Out-Null } catch {} }
  $runLock.ReleaseMutex()
  $runLock.Dispose()
}
if ($elevated) { Read-Host ' Press Enter to close' | Out-Null }
exit $resultCode
