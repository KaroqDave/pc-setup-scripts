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
  -jq -claude -opencode -codex -valorant
  -league -ddu -noafterburner -nortss -nocpuz
  -nogpuz -nogit -nogithubcli -nopwsh -nopython
  -nonodejs -nobuildtools -norust -nocmake -noninja
  -noripgrep -nofd -nojq -noclaude -noopencode
  -nocodex -novalorant -noleague -noddu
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
              Claude Code, OpenCode, Codex CLI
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
  [switch]$claude, [switch]$opencode, [switch]$codex, [switch]$valorant,
  [switch]$league, [switch]$ddu, [switch]$noafterburner, [switch]$nortss,
  [switch]$nocpuz, [switch]$nogpuz, [switch]$nogit, [switch]$nogithubcli,
  [switch]$nopwsh, [switch]$nopython, [switch]$nonodejs, [switch]$nobuildtools,
  [switch]$norust, [switch]$nocmake, [switch]$noninja, [switch]$noripgrep,
  [switch]$nofd, [switch]$nojq, [switch]$noclaude, [switch]$noopencode,
  [switch]$nocodex, [switch]$novalorant, [switch]$noleague, [switch]$noddu,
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
# Normalize once, before UAC. Only these switches can reach a scheduled task.
# One selection tree for the menu, saved profiles, checks and installation.
function Get-AppParents {
  @{
    steam='gaming'; runtimes='gaming'
    vscode='dev'; cursor='dev'; aitools='dev'; hwinfo='tuning'; obs='other'
    afterburner='tuning'; rtss='tuning'; cpuz='tuning'; gpuz='tuning'
    git='dev'; githubcli='dev'; pwsh='dev'; python='dev'
    nodejs='dev'; buildtools='dev'; rust='dev'; cmake='dev'
    ninja='dev'; ripgrep='dev'; fd='dev'; jq='dev'
    claude='aitools'; opencode='aitools'; codex='aitools'
    valorant='riot'; league='riot'
    ddu='other'
  }
}

function Get-SingleApps {
  'armoury','lghub','firefox','chrome','magician','nvidiaapp','discord','vlc',
  'sevenzip','battlenet','epic','ea','ubisoft','gog'
}

function Get-AppSelection($chosen, $skipGaming) {
  $parents = Get-AppParents
  $on = @{}
  if ($chosen.noapps) { return $on }
  foreach ($group in 'tuning','other','riot') {
    $on[$group] = $chosen[$group] -or $chosen.all
  }
  $on.gaming = ($chosen.gaming -or $chosen.all -or (-not $skipGaming)) -and -not $chosen.nogaming
  $on.dev = ($chosen.dev -or $chosen.all) -and -not $chosen.nodev
  $on.aitools = $chosen.aitools -or ($on.dev -and -not $chosen.noaitools)
  foreach ($name in $parents.Keys) {
    if ($name -ne 'aitools') {
      $on[$name] = $chosen[$name] -or ($on[$parents[$name]] -and -not $chosen["no$name"])
    }
  }
  foreach ($name in Get-SingleApps) { $on[$name] = [bool]$chosen[$name] }
  return $on
}

function Get-SetupSwitches {
  @(
    'appsonly','driversonly','nogpu','noupdate','norestart','nodrivers','noapps'
    'utc','tweaks','notweaks','gaming','nogaming','tuning','riot','other','dev','nodev','all'
    'noaura','nochipset','noboard','chipsetonly','gpuonly','boardonly','bluetoothonly'
    Get-SingleApps
    foreach ($pick in ((Get-AppParents).Keys | Sort-Object)) { $pick; "no$pick" }
  )
}

function Get-LocalConfigPath($name) {
  if ($name -notmatch '^(?:\.[\\/])?([a-z0-9][a-z0-9._ -]{0,80}\.json)\z') {
    throw 'Use a JSON filename in the setup folder.'
  }
  $leaf = $Matches[1]
  if ($leaf -eq 'windows-setup-resume.json' -or $leaf -match '^(con|prn|aux|nul|com\d|lpt\d)\.') { throw 'Reserved filename.' }
  $path = Join-Path $ConfigRoot $leaf
  if ([IO.File]::Exists($path) -and ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'Choose a regular file.'
  }
  $path
}

function Read-SetupConfig($name) {
  $file = Get-LocalConfigPath $name
  if ((Get-Item -LiteralPath $file -ErrorAction Stop).Length -gt 16384) { throw 'Configuration is too large.' }
  $raw = [IO.File]::ReadAllText($file)
  # This schema has no free text or escapes. Reject duplicates before
  # ConvertFrom-Json can merge them (Windows PowerShell is case-insensitive).
  if ($raw -notmatch '^\s*\{' -or $raw -match '[^a-zA-Z0-9",:{}\[\]\s-]') { throw 'Invalid configuration format.' }
  $seen = @{}
  foreach ($m in [regex]::Matches($raw, '"([^"]*)"\s*:')) {
    if ($seen.ContainsKey($m.Groups[1].Value)) { throw 'Duplicate configuration key.' }
    $seen[$m.Groups[1].Value] = $true
  }
  $obj = ConvertFrom-Json -InputObject $raw -ErrorAction Stop
  $result = @{profile='minimal'; flags=@(); omit=@()}
  $maps = @{
    root = @{ windowsUpdate='!noupdate'; gamingTweaks='tweaks'; development='dev'; dualBoot='utc' }
    drivers = @{ chipset='!nochipset'; graphics='!nogpu'; motherboard='!noboard' }
    applications = @{ armouryCrate='armoury'; corsairAura='!noaura'; logitechGHub='lghub'; samsungMagician='magician' }
  }
  foreach ($key in (@(Get-SingleApps) + @((Get-AppParents).Keys) | Where-Object { $_ -notin 'armoury','lghub','magician' })) {
    $maps.applications[$key] = $key
  }
  $allowed = Get-SetupSwitches
  foreach ($prop in $obj.PSObject.Properties) {
    $v = $prop.Value
    if ($prop.Name -eq 'profile' -and $v -is [string] -and $v -in 'minimal','gaming','developer','workstation','default') {
      $result.profile = $v
    } elseif ($prop.Name -eq 'options' -and $v -is [array]) {
      foreach ($key in $v) {
        if ($key -isnot [string] -or $key -notin $allowed) { throw 'Unknown saved option.' }
        $result.flags += $key.ToLowerInvariant()
      }
    } else {
      $section = 'root'
      $items = @($prop)
      if ($prop.Name -in 'drivers','applications' -and $v -is [pscustomobject]) {
        $section = $prop.Name
        $items = $v.PSObject.Properties
      }
      foreach ($item in $items) {
        $flag = $maps[$section][$item.Name]
        if (-not $flag -or $item.Value -isnot [bool]) { throw "Invalid option $($item.Name). Use a supported boolean." }
        if ($item.Value -xor $flag.StartsWith('!')) { $result.flags += $flag.TrimStart('!') }
        else { $result.omit += $flag.TrimStart('!') }
      }
    }
  }
  if (-not $seen.Count) { throw 'Empty configuration.' }
  return $result
}

function Resolve-SetupOptions($preset, $file, $explicitFlags) {
  $data = @{flags=@(); omit=@()}
  if ($preset -eq 'custom' -and -not $file) { $file = 'my-pc.json' }
  if ($file) {
    $data = Read-SetupConfig $file
    if (-not $preset -or $preset -eq 'custom') { $preset = $data.profile }
  }
  $keys = @()
  if ($preset -and $preset -ne 'default') {
    if ($preset -notin 'minimal','gaming','developer','workstation') { throw 'Unknown profile. See -help.' }
    if ($preset -in 'minimal','developer') { $keys += 'nogaming' }
    if ($preset -in 'gaming','workstation') { $keys += 'gaming' }
    if ($preset -in 'developer','workstation') { $keys += 'dev' }
  }
  if ('gaming' -in $explicitFlags -and 'nogaming' -in $explicitFlags) { throw 'Choose either -gaming or -nogaming.' }
  if ('dev' -in $explicitFlags -and 'nodev' -in $explicitFlags) { throw 'Choose either -dev or -nodev.' }
  $keys += $data.flags
  if ('all' -in $explicitFlags) {
    if ('nogaming' -notin $explicitFlags) { $keys = @($keys | Where-Object { $_ -ne 'nogaming' }) }
    if ('nodev' -notin $explicitFlags) { $keys = @($keys | Where-Object { $_ -ne 'nodev' }) }
  }
  if ('nogaming' -in $explicitFlags) {
    $keys = @($keys | Where-Object { $_ -notin 'gaming','steam','runtimes' })
  } elseif ('gaming' -in $explicitFlags) {
    $keys = @($keys | Where-Object { $_ -ne 'nogaming' })
  }
  if ('nodev' -in $explicitFlags) {
    $keys = @($keys | Where-Object { $_ -ne 'dev' })
  } elseif ('dev' -in $explicitFlags) {
    $keys = @($keys | Where-Object { $_ -ne 'nodev' })
  }
  # Remember an explicit app selection before exclusions remove its last member.
  # Otherwise app-only mode would silently fall back to the default gaming stack.
  $parents = Get-AppParents
  $appKeys = @($parents.Keys) + @(Get-SingleApps) + @('gaming','tuning','dev','other','riot','all')
  $hadSelection = @($keys | Where-Object { $_ -in $appKeys }).Count -gt 0
  $keys = @($keys | Where-Object { $_ -notin $data.omit })
  if ('tweaks' -in $explicitFlags) { $keys = @($keys | Where-Object { $_ -ne 'notweaks' }) }
  # A group can select an app without its individual flag. Preserve exclusions
  # as ordinary switches so export, elevation and sign-in use the same selection.
  foreach ($app in $parents.Keys) {
    $exclude = "no$app"
    if ($app -in $explicitFlags) {
      if ($exclude -in $explicitFlags) { throw "Choose either -$app or -$exclude." }
      $keys = @($keys | Where-Object { $_ -ne $exclude })
    } elseif ($app -in $data.omit -or $exclude -in $explicitFlags -or $exclude -in $keys) {
      $keys = @($keys | Where-Object { $_ -ne $app })
      if ($app -in $data.omit) { $keys += $exclude }
    }
  }
  $keys += @($explicitFlags)
  if ('appsonly' -in $keys -and $hadSelection -and -not @($keys | Where-Object { $_ -in $appKeys }).Count) {
    throw 'Choose at least one app.'
  }
  $allowed = Get-SetupSwitches
  foreach ($key in $keys) {
    if ($key -notin $allowed) { throw 'Unknown setup selection.' }
  }
  ($keys | Sort-Object -Unique | ForEach-Object { "-$($_.ToLowerInvariant())" }) -join ' '
}

function Export-SetupConfig($name, $options) {
  $file = Get-LocalConfigPath $name
  $keys = @($options -split ' ' | Where-Object { $_ } | ForEach-Object { $_.Substring(1) })
  $json = @{profile='default'; options=$keys} | ConvertTo-Json
  $stream = [IO.File]::Open($file, 'CreateNew', 'Write', 'None')
  try {
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    $stream.Write($bytes, 0, $bytes.Length)
  } finally { $stream.Dispose() }
  Write-Host "Saved $file"
}

function Show-SetupHelp {
  Write-Host "PC setup $SetupVersion"
  $header = [IO.File]::ReadAllText($PSCommandPath).Split([string[]]@('#>'),2,[StringSplitOptions]::None)[0]
  Write-Host $header.Substring(2)
  Write-Host @'
Running with no arguments opens the interactive menu.
Default CLI setup includes updates, drivers and the gaming stack (game
runtimes and Steam). Minimal skips gaming apps. Gaming adds runtimes and
Steam. Developer selects dev tools. Workstation combines gaming and dev.
Other launchers (Battle.net, Epic, EA, Ubisoft, GOG) and 7-Zip are optional.
Use -nogaming to skip gaming apps, -noaura to omit the Corsair plugin.
Maintenance modes exclude settings, updates and each other.
Use -undotweaks and -health alone.
Run the same command after a pause or use the menu to resume.
  .\windows-setup.cmd -preview -profile gaming -firefox -tweaks
  .\windows-setup.cmd -appsonly -discord -obs -vlc
  .\windows-setup.cmd -appsonly -nvidiaapp
  .\windows-setup.cmd -exportconfig my-pc.json -profile gaming
  .\windows-setup.cmd -config my-pc.json
'@
}

# Keep the original flags for UAC and restart. Derive the effective switches
# identically on every launch, before any report or installer is selected.
function Resolve-SetupScope($options) {
  $flags = $options -split ' '
  $apps = $flags -contains '-appsonly'
  $only = @($flags | Where-Object { $_ -in '-chipsetonly','-gpuonly','-boardonly','-bluetoothonly' })
  $drivers = $flags -contains '-driversonly' -or $only.Count -gt 0
  if ($only.Count -gt 1 -or ($only.Count -and '-driversonly' -in $flags) -or
      ('-chipsetonly' -in $flags -and '-nochipset' -in $flags) -or
      ('-gpuonly' -in $flags -and '-nogpu' -in $flags) -or
      (('-boardonly' -in $flags -or '-bluetoothonly' -in $flags) -and '-noboard' -in $flags)) {
    throw 'Choose one driver task without conflicting exclusions.'
  }
  if ($drivers -and '-nogpu' -in $flags -and '-nochipset' -in $flags -and '-noboard' -in $flags) {
    throw 'All drivers excluded. Choose one driver task.'
  }
  $chosen = @{}
  foreach ($flag in $flags) { if ($flag) { $chosen[$flag.Substring(1)] = $true } }
  $parents = Get-AppParents
  $leaves = @($parents.Keys | Where-Object { $_ -ne 'aitools' }) + @(Get-SingleApps)
  $selected = @($leaves + @('gaming','tuning','dev','other','riot','all','aitools') |
      Where-Object { $chosen[$_] }).Count -gt 0
  # Only gaming exclusions (such as -nosteam) make sense with the implicit gaming stack.
  $otherExclusions = @($parents.Keys | Where-Object { $parents[$_] -ne 'gaming' -and $chosen["no$_"] })
  $skipGaming = ($apps -and ($selected -or $otherExclusions.Count)) -or $chosen.nogaming
  $on = Get-AppSelection $chosen $skipGaming
  $picks = @($leaves | Where-Object { $on[$_] -and -not $drivers } | Sort-Object)
  if (($apps -and ($drivers -or '-noapps' -in $flags)) -or
      ($drivers -and ($selected -or '-nodrivers' -in $flags)) -or
      (($apps -or $drivers) -and ('-tweaks' -in $flags -or '-utc' -in $flags))) {
    throw 'Choose one maintenance mode. Omit conflicting app, driver and settings flags.'
  }
  if ($apps -and -not $picks.Count) { throw 'Choose at least one app.' }
  [pscustomobject]@{
    Picks = $picks
    SkipGaming = $skipGaming
    SkipChipset = '-nochipset' -in $flags -or ($only.Count -and '-chipsetonly' -notin $only)
    SkipGpu = '-nogpu' -in $flags -or ($only.Count -and '-gpuonly' -notin $only)
    SkipBoard = '-noboard' -in $flags -or ($only.Count -and '-boardonly' -notin $only -and '-bluetoothonly' -notin $only)
    SkipDrivers = $apps -or '-nodrivers' -in $flags
    SkipApps = $drivers -or '-noapps' -in $flags
    SkipUpdates = $drivers -or $apps -or '-noupdate' -in $flags
  }
}

function Select-SavedProfile {
  $ErrorActionPreference = 'Stop'
  while ($true) {
    $files = @(foreach ($file in Get-ChildItem -LiteralPath $ConfigRoot -File -Filter '*.json' | Sort-Object Name) {
      try {
        $options = Resolve-SetupOptions '' $file.Name @()
        $null = Resolve-SetupScope $options
        $file.Name
      } catch { continue }
    })
    if (-not $files.Count) { Write-Host 'No valid profiles. Use S to save one.'; return }
    for ($i=0; $i -lt $files.Count; $i++) { Write-Host "$($i+1) $($files[$i])" }
    $index = Read-Host 'Profile number or B back'
    if ($index -eq 'b' -or -not $index) { return }
    if ($index -notmatch '^[1-9]\d{0,5}$' -or [int]$index -gt $files.Count) { continue }
    $name = $files[[int]$index-1]
    try {
      $path = Get-LocalConfigPath $name
      $action = Read-Host 'E load and edit, R rename, D delete, B back'
      if ($action -eq 'e') { return $name }
      if ($action -eq 'r') {
        $target = Get-LocalConfigPath (Read-Host 'New JSON filename')
        [IO.File]::Move($path,$target)
      }
      if ($action -eq 'd' -and (Read-Host "Type $name to delete this profile") -ceq $name) {
        [IO.File]::Delete($path)
      }
    } catch { Write-Host $_.Exception.Message }
  }
}

function Get-PlanSummary($options, $plan) {
  $flags = $options -split ' '
  $drivers = @()
  if (-not $plan.SkipDrivers) {
    if (-not $plan.SkipGpu) { $drivers += 'graphics' }
    if (-not $plan.SkipChipset) { $drivers += 'chipset' }
    if ('-bluetoothonly' -in $flags) { $drivers += 'Bluetooth' }
    elseif (-not $plan.SkipBoard) { $drivers += 'board' }
  }
  $settings = @()
  if ('-tweaks' -in $flags -and '-notweaks' -notin $flags) { $settings += 'gaming' }
  if ('-utc' -in $flags) { $settings += 'UTC' }
  "Windows Update: $(-not $plan.SkipUpdates)   Script restarts: $(-not $plan.SkipUpdates -and '-norestart' -notin $flags)"
  "Drivers: $(if ($drivers) { $drivers -join ', ' } else { 'none' })"
  "Settings: $(if ($settings) { $settings -join ', ' } else { 'none' })"
  $line = 'Selected apps:'
  if (-not $plan.Picks.Count) { $line += ' none' }
  foreach ($pick in $plan.Picks) {
    if ($line.Length + $pick.Length -gt 77) { $line; $line = ' ' }
    $line += " $pick"
  }
  $line
  if ('armoury' -in $plan.Picks) { "Aura plugin on compatible kits: $('-noaura' -notin $flags)" }
}

function Save-SetupDiagnostics($preset, $options) {
  $ErrorActionPreference = 'Stop'
  $plan = Resolve-SetupScope $options
  $summary = Get-PlanSummary $options $plan
  & (Join-Path $PSScriptRoot 'windows-diagnostics.ps1') -SetupVersion $SetupVersion -SetupProfile $preset -Selections $options -Plan $summary
}

function Start-SetupMenu {
  Write-Host "PC setup $SetupVersion"
  $groups = Get-AppParents
  $allGroups = 'gaming','tuning','dev','other','riot'
  $appKeys = @($groups.Keys) + @(Get-SingleApps) + $allGroups + @('all')
  foreach ($class in 'Win32_Processor','Win32_VideoController','Win32_BaseBoard','Win32_PhysicalMemory','Win32_DiskDrive') {
    foreach ($part in Get-CimInstance $class -ErrorAction SilentlyContinue) {
      Write-Host "$($part.Name) $($part.Product) $($part.Model) $(if ($part.Capacity) { "$($part.Capacity / 1GB) GB" })"
    }
  }
  $chosen = @{}
  :mainMenu while ($true) {
    Write-Host ''
    Write-Host 'Main Menu'
    Write-Host '  1 Recommended gaming    Updates, drivers, gaming stack'
    Write-Host '  2 Choose profile        minimal, gaming, developer, workstation, custom'
    Write-Host '  3 Customize             Start from minimal and pick options'
    Write-Host '  4 Drivers only          Graphics, chipset and board drivers'
    Write-Host '  5 Apps only             Install or update selected apps'
    Write-Host '  6 Check                 Inspect system without changes'
    Write-Host '  7 Diagnostics           Collect local diagnostic archive'
    Write-Host '  8 Guide                 Write setup guide'
    Write-Host '  9 Resume                Resume interrupted setup'
    Write-Host '  M Saved profiles        Edit, rename or delete saved JSON profiles'
    Write-Host '  H Health                Hardware and GPU status check'
    Write-Host '  Q Exit'
    $action = Read-Host 'Choose'
    switch ($action) {
      '1' { $chosen = @{profile='gaming'} }
      '2' {
        $choice = Read-Host 'minimal, gaming, developer, workstation or custom'
        if ($null -eq $choice) { return }
        if ($choice -eq 'b' -or -not $choice) { continue mainMenu }
        if ($choice -notin 'minimal','gaming','developer','workstation','custom') {
          Write-Host 'Unknown profile. Choose minimal, gaming, developer, workstation or custom.'
          continue mainMenu
        }
        $chosen = @{profile=$choice}
      }
      '3' { $chosen = @{nogaming=$true} }
      '4' {
        Write-Host '  1 All drivers (driversonly)   2 GPU (gpuonly)   3 Chipset (chipsetonly)'
        Write-Host '  4 Board (boardonly)           5 Bluetooth (bluetoothonly)   B Back'
        $driverPick = Read-Host 'Choose driver task'
        if ($null -eq $driverPick) { return }
        if ($driverPick -eq 'b' -or -not $driverPick) { continue mainMenu }
        $driverMap = @{ '1'='driversonly'; '2'='gpuonly'; '3'='chipsetonly'; '4'='boardonly'; '5'='bluetoothonly' }
        $driverTask = if ($driverMap.ContainsKey($driverPick)) { $driverMap[$driverPick] } else { $driverPick }
        if ($driverTask -notin 'driversonly','gpuonly','chipsetonly','boardonly','bluetoothonly') {
          Write-Host 'Choose a listed driver task.'
          continue mainMenu
        }
        $chosen = @{}; $chosen[$driverTask] = $true
      }
      '5' { $chosen = @{appsonly=$true; nogaming=$true} }
      'm' {
        $name = Select-SavedProfile
        if (-not $name) { continue mainMenu }
        $chosen = @{profile='custom'; config=$name}
      }
      '6' { & $PSCommandPath -check; return }
      '7' { & $PSCommandPath -diagnostics; return }
      '8' { & $PSCommandPath -guide; return }
      '9' {
        $resumePath = Join-Path $PSScriptRoot 'windows-setup-resume.json'
        if (-not (Test-Path -LiteralPath $resumePath -PathType Leaf)) {
          Write-Host 'No interrupted setup found (windows-setup-resume.json is not present).'
          continue mainMenu
        }
        try {
          $saved = Get-Content -LiteralPath $resumePath -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
          if ($saved.Options -isnot [string]) { throw 'Missing resume options.' }
          foreach ($flag in ($saved.Options -split ' ')) {
            if (-not $flag) { continue }
            if ($flag -notmatch '^-[a-z]+$' -or $flag.Substring(1) -notin (Get-SetupSwitches)) { throw 'Invalid resume options.' }
            $chosen[$flag.Substring(1)] = $true
          }
        } catch {
          Write-Host "Cannot resume setup: $($_.Exception.Message)"
          $chosen = @{}
          continue mainMenu
        }
        & $PSCommandPath @chosen
        return
      }
      'h' { & $PSCommandPath -health; return }
      'q' { return }
      default {
        if ($null -eq $action -or $action -eq '') { return }
        Write-Host 'Choose a listed option.'
        continue mainMenu
      }
    }
    # Show the resolved choices so a user can uncheck a single app or group.
    $menuProfile = if ($chosen.profile) { $chosen.profile } else { 'custom' }
    $resolved = ''
    if ($chosen.profile) {
      try {
        $resolved = Resolve-SetupOptions $chosen.profile $chosen.config @()
        $null = Resolve-SetupScope $resolved
      }
      catch { Write-Host $_.Exception.Message; $chosen = @{}; continue }
      Write-Host "Loaded $($chosen.profile)"
      $chosen = @{}
      foreach ($flag in ($resolved -split ' ')) {
        if ($flag) { $chosen[$flag.Substring(1)] = $true }
      }
    }
    # Older profiles may carry the hidden -notweaks switch. Off is the default.
    if ($chosen.notweaks) {
      $chosen.Remove('tweaks')
      $chosen.Remove('notweaks')
    }
    $sections = [ordered]@{
      'System & Drivers'  = @('noupdate','norestart','nogpu','nochipset','noboard','nodrivers','noapps','tweaks','utc')
      'Gaming'            = @('gaming','runtimes','steam','battlenet','epic','ea','ubisoft','gog','riot','valorant','league')
      'Browsers & Apps'   = @('firefox','chrome','discord','obs','vlc','sevenzip','ddu','other')
      'Hardware & Tuning' = @('tuning','hwinfo','afterburner','rtss','cpuz','gpuz','nvidiaapp','lghub','magician','armoury','noaura')
      'Development'       = @('dev','git','githubcli','pwsh','python','nodejs','buildtools','rust','cmake','ninja','ripgrep','fd','jq','vscode','cursor','aitools','claude','opencode','codex','all')
    }
    if ($chosen.driversonly -or $chosen.gpuonly -or $chosen.chipsetonly -or $chosen.boardonly -or $chosen.bluetoothonly) {
      $sections = [ordered]@{
        'Driver Options' = @('nogpu','nochipset','noboard','noapps')
      }
    } elseif ($chosen.appsonly) {
      # A saved apps-only plan may have implicit gaming apps. Make them explicit
      # so toggling the last app off cannot silently restore the whole group.
      if (-not $chosen.nogaming) {
        $scope = Resolve-SetupScope $resolved
        if (-not $scope.SkipGaming) {
          foreach ($app in 'steam','runtimes') {
            if (-not $chosen["no$app"]) { $chosen[$app] = $true }
          }
        }
        $chosen.nogaming = $true
      }
      $sections.Remove('System & Drivers')
    }
    $list = @(foreach ($secKeys in $sections.Values) { $secKeys })
    while ($true) {
      $on = Get-AppSelection $chosen $chosen.nogaming
      Write-Host ''
      Write-Host "Profile: $menuProfile   [x] included   [ ] skipped"
      $idx = 0
      foreach ($secName in $sections.Keys) {
        Write-Host "`n $secName"
        $col = 0
        foreach ($key in $sections[$secName]) {
          $idx++
          $checked = if ($key -in $appKeys) { $on[$key] -or ($key -eq 'all' -and $chosen.all -and -not $chosen.noapps) } else { [bool]$chosen[$key] }
          $mark = if ($checked) { 'x' } else { ' ' }
          Write-Host (' {0,2} [{1}] {2,-14}' -f $idx,$mark,$key) -NoNewline
          $col++
          if ($col % 3 -eq 0) { Write-Host }
        }
        if ($col % 3 -ne 0) { Write-Host }
      }
      Write-Host ''
      Write-Host 'P Preview   C Check   D Diagnostics   S Save   R Run   B Back   Q Exit'
      $reply = Read-Host 'Action or numbers to toggle (e.g. 2 3)'
      if ($reply -eq 'q' -or -not $reply) { return }
      if ($reply -eq 'b') { break }
      if ($reply -in 'p','c','d','s','r') {
        try {
          $options = Resolve-SetupOptions '' '' @($chosen.Keys)
          $null = Resolve-SetupScope $options
        } catch { Write-Host $_.Exception.Message; continue }
      }
      if ($reply -eq 'p') { & $PSCommandPath -preview @chosen; continue }
      if ($reply -eq 'c') { & $PSCommandPath -check @chosen; continue }
      if ($reply -eq 'd') {
        try { Save-SetupDiagnostics $menuProfile $options }
        catch { Write-Host $_.Exception.Message }
        continue
      }
      if ($reply -eq 's') {
        try { Export-SetupConfig (Read-Host 'New filename e.g. my-pc.json') $options }
        catch { Write-Host $_.Exception.Message }
        continue
      }
      if ($reply -eq 'r') { & $PSCommandPath @chosen; return }
      foreach ($number in ($reply -split ' +')) {
        if ($number -match '^[1-9]\d?$' -and [int]$number -le $list.Count) {
          $key = $list[[int]$number - 1]
          if ($chosen.noapps -and $key -in $appKeys) { Write-Host 'Uncheck noapps first.'; continue }
          # Expand -all before dropping one group. Preserve individual opt-ins.
          if ($key -in $allGroups -and $chosen.all) {
            $chosen.Remove('all')
            foreach ($group in $allGroups) { $chosen[$group] = $true }
          }
          if ($key -eq 'all') {
            if ($chosen.all) {
              $chosen.Remove('all')
              $chosen.nogaming = $true
            } else {
              $chosen.Remove('nogaming'); $chosen.Remove('nodev')
              $chosen.all = $true
            }
          } elseif ($key -eq 'gaming') {
            $on = Get-AppSelection $chosen $chosen.nogaming
            $chosen.Remove('gaming'); $chosen.Remove('nogaming')
            $chosen.Remove('steam'); $chosen.Remove('runtimes')
            $chosen.Remove('nosteam'); $chosen.Remove('noruntimes')
            if ($on.gaming) { $chosen.nogaming = $true } else { $chosen.gaming = $true }
          } elseif ($key -eq 'dev') {
            $on = Get-AppSelection $chosen $chosen.nogaming
            $chosen.Remove('dev'); $chosen.Remove('nodev')
            if (-not $on.dev) { $chosen.dev = $true }
          } elseif ($groups.ContainsKey($key)) {
            $on = Get-AppSelection $chosen $chosen.nogaming
            $chosen.Remove($key)
            $chosen.Remove("no$key")
            if ($on[$key]) {
              if ($on[$groups[$key]]) { $chosen["no$key"] = $true }
            } elseif (-not $on[$groups[$key]]) { $chosen[$key] = $true }
          } elseif ($chosen[$key]) { $chosen.Remove($key) } else { $chosen[$key] = $true }
        }
      }
    }
    $chosen = @{}
  }
}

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
$SetupScript   = $PSCommandPath
$ScriptDir     = Split-Path -Parent $PSCommandPath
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

# Count distinct actions, not repeated scans of the same item after a restart.
function Add-RunAction($state, $category, $item) {
  if (-not $state -or -not $item) { return }
  $entry = "$category|$item"
  if ($state.Actions -notcontains $entry) { $state.Actions += $entry }
}

function Get-RunSummary($state) {
  $fields = foreach ($key in 'Windows updates','Installer attempts','Installer completions','Drivers','Apps installed','Apps updated','Settings','Skipped','Failed') {
    $count = @($state.Actions | Where-Object { $_ -like "$key|*" }).Count
    "$key $count"
  }
  $elapsed = [timespan]::FromTicks([math]::Max([long]0, [datetime]::UtcNow.Ticks - [long]$state.StartTicks))
  $fields += "Verified checks $([int]$script:NOk) / manual steps $($script:Manual.Count) / unverified $([int]$script:NCheck)"
  $fields += "Awaiting verification $([int][bool]($state.PendingInstall -or $state.Driver))"
  $fields += "Pending restart $([int][bool]$state.Waiting)"
  $fields += "Restarts observed $($state.Boots)"
  $fields += "Elapsed $([int][math]::Floor($elapsed.TotalMinutes))m $($elapsed.Seconds)s"
  'Run summary (distinct actions across restarts)' + [Environment]::NewLine + ($fields -join ' / ')
}

$script:StageNumber = 0
function Step($t) { $script:StageNumber++; Write-Host ''; Write-Host "==> [$script:StageNumber] $t" -ForegroundColor Cyan }
function Skip($t) { Add-RunAction $progress 'Skipped' $t; Write-Host "    already done: $t" }
function Info($t) { Write-Host "    $t" }
function Warn($t) { Write-Host "    ! $t" -ForegroundColor Yellow }
function Fail($t) { Add-RunAction $progress 'Failed' $t; Write-Host "    ! $t" -ForegroundColor Red; $script:Failed.Add($t) }

# App list ----------------------------------------------------------------
# Edit freely. Group: base = always, the others only with their flag (or -all).
# Id:       winget package id (check one with:  winget search <name>)
# Path:     file that proves the app is installed (faster than asking winget)
# Args:     extra winget arguments
# Fallback: the vendor's own download, used if winget fails (for example when the
#           vendor replaced the installer and winget's checksum no longer matches)
$Apps = @(
  @{ Group = 'gaming'; Name = 'Visual C++ runtime 2015-2022 (64-bit)'; Pick = 'runtimes'; Id = 'Microsoft.VCRedist.2015+.x64' }
  @{ Group = 'gaming'; Name = 'Visual C++ runtime 2015-2022 (32-bit)'; Pick = 'runtimes'; Id = 'Microsoft.VCRedist.2015+.x86' }
  @{ Group = 'gaming'; Name = 'DirectX legacy runtime (older games)';  Pick = 'runtimes'; Id = 'Microsoft.DirectX'
     Path = "$env:SystemRoot\System32\d3dx9_43.dll" }
  @{ Group = 'gaming'; Name = '.NET 10 Desktop Runtime'; Pick = 'runtimes'; Id = 'Microsoft.DotNet.DesktopRuntime.10'
     Path = "$env:ProgramFiles\dotnet\shared\Microsoft.WindowsDesktop.App\10.*" }
  @{ Group = 'gaming'; Name = 'Steam'; Pick = 'steam'; Id = 'Valve.Steam'
     Path = "$PF86\Steam\steam.exe"
     Fallback = @{ Url = 'https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe'; Signer = 'Valve'; Args = '/S' } }

  @{ Group = 'launchers'; Name = 'Battle.net'; Pick = 'battlenet'; Id = 'Blizzard.BattleNet'
     Path = "$PF86\Battle.net\Battle.net Launcher.exe"
     Args = @('--location', "$PF86\Battle.net")
     Fallback = @{ Url = 'https://downloader.battle.net/download/getInstaller?os=win&installer=Battle.net-Setup.exe'; Signer = 'Blizzard'
                   Args = "--lang=enUS --installpath=`"$PF86\Battle.net`"" } }
  @{ Group = 'launchers'; Name = 'Epic Games Launcher'; Pick = 'epic'; Id = 'EpicGames.EpicGamesLauncher' }
  @{ Group = 'launchers'; Name = 'EA app';              Pick = 'ea'; Id = 'ElectronicArts.EADesktop' }
  @{ Group = 'launchers'; Name = 'Ubisoft Connect';     Pick = 'ubisoft'; Id = 'Ubisoft.Connect' }
  @{ Group = 'launchers'; Name = 'GOG Galaxy';          Pick = 'gog'; Id = 'GOG.Galaxy' }

  @{ Group = 'sevenzip'; Name = '7-Zip'; Pick = 'sevenzip'; Id = '7zip.7zip'; Path = "$env:ProgramFiles\7-Zip\7z.exe" }
  @{ Group = 'discord'; Name = 'Discord'; Id = 'Discord.Discord' }
  @{ Group = 'vlc'; Name = 'VLC media player'; Id = 'VideoLAN.VLC' }
  @{ Group = 'firefox'; Name = 'Mozilla Firefox'; Id = 'Mozilla.Firefox'
     Path = "$env:ProgramFiles\Mozilla Firefox\firefox.exe" }
  @{ Group = 'chrome';  Name = 'Google Chrome';   Id = 'Google.Chrome'
     Path = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe" }

  @{ Group = 'tuning'; Name = 'MSI Afterburner';     Pick = 'afterburner'; Id = 'Guru3D.Afterburner' }
  @{ Group = 'tuning'; Name = 'RivaTuner Statistics Server (Afterburner overlay)'; Pick = 'rtss'; Id = 'Guru3D.RTSS' }
  @{ Group = 'lghub';  Name = 'Logitech G HUB';      Id = 'Logitech.GHUB'
     Path = "$env:ProgramFiles\LGHUB\lghub.exe"; Interactive = $true }
  @{ Group = 'hwinfo'; Name = 'HWiNFO'; Pick = 'hwinfo'; Id = 'REALiX.HWiNFO' }
  @{ Group = 'tuning'; Name = 'CPU-Z';               Pick = 'cpuz'; Id = 'CPUID.CPU-Z' }
  @{ Group = 'tuning'; Name = 'GPU-Z';               Pick = 'gpuz'; Id = 'TechPowerUp.GPU-Z' }

  # Riot ids are per region: RiotGames.Valorant.<EU|NA|AP|KR|BR|LATAM>, RiotGames.LeagueOfLegends.<EUW|EUNE|NA|...>
  @{ Group = 'riot';   Name = 'Valorant (EU)';           Pick = 'valorant'; Id = 'RiotGames.Valorant.EU' }
  @{ Group = 'riot';   Name = 'League of Legends (EUW)'; Pick = 'league'; Id = 'RiotGames.LeagueOfLegends.EUW' }

  @{ Group = 'other';  Name = 'Display Driver Uninstaller'; Pick = 'ddu'; Id = 'Wagnardsoft.DisplayDriverUninstaller' }
  @{ Group = 'other';  Name = 'OBS Studio';                 Pick = 'obs'; Id = 'OBSProject.OBSStudio' }

  @{ Group = 'dev';    Name = 'Git';                Pick = 'git'; Id = 'Git.Git' }
  @{ Group = 'dev';    Name = 'GitHub CLI';         Pick = 'githubcli'; Id = 'GitHub.cli' }
  @{ Group = 'dev';    Name = 'VS Code';            Pick = 'vscode'; Id = 'Microsoft.VisualStudioCode' }
  @{ Group = 'dev';    Name = 'Cursor';             Pick = 'cursor'; Id = 'Anysphere.Cursor' }
  @{ Group = 'dev';    Name = 'PowerShell 7';       Pick = 'pwsh'; Id = 'Microsoft.PowerShell' }
  @{ Group = 'dev';    Name = 'Python 3.14';        Pick = 'python'; Id = 'Python.Python.3.14' }
  @{ Group = 'dev';    Name = 'Node.js LTS';        Pick = 'nodejs'; Id = 'OpenJS.NodeJS.LTS' }
  # The MSVC compiler and Windows SDK: Rust needs its linker, and so does most C/C++.
  # About 5 GB; --override replaces winget's switches to pick the C++ workload.
  @{ Group = 'dev';    Name = 'C++ Build Tools (MSVC, for Rust and C++)'; Pick = 'buildtools'; Id = 'Microsoft.VisualStudio.BuildTools'
     Args = @('--override', '--wait --quiet --norestart --nocache --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended') }
  @{ Group = 'dev';    Name = 'Rust (rustup)';      Pick = 'rust'; Id = 'Rustlang.Rustup' }
  @{ Group = 'dev';    Name = 'CMake';              Pick = 'cmake'; Id = 'Kitware.CMake' }
  @{ Group = 'dev';    Name = 'Ninja';              Pick = 'ninja'; Id = 'Ninja-build.Ninja' }
  @{ Group = 'dev';    Name = 'ripgrep';            Pick = 'ripgrep'; Id = 'BurntSushi.ripgrep.MSVC' }
  @{ Group = 'dev';    Name = 'fd';                 Pick = 'fd'; Id = 'sharkdp.fd' }
  @{ Group = 'dev';    Name = 'jq';                 Pick = 'jq'; Id = 'jqlang.jq' }
  @{ Group = 'dev';    Name = 'Claude Code';        Pick = 'claude'; Id = 'Anthropic.ClaudeCode' }
  @{ Group = 'dev';    Name = 'OpenCode';           Pick = 'opencode'; Id = 'Anomaly.OpenCode' }
  @{ Group = 'dev';    Name = 'Codex CLI';          Pick = 'codex'; Id = 'OpenAI.Codex' }
)
$ArmouryApp = @{ Name = 'ASUS Armoury Crate'; Id = 'Asus.ArmouryCrate'; Interactive = $true }
$ArmouryPage = 'https://www.asus.com/supportonly/armoury%20crate/helpdesk_download/'
$CorsairAura = @{
  Name = 'CORSAIR RGB Memory Plugin for ASUS AURA SYNC'
  Version = [version]'2.2.115'
  Url = 'https://assets.corsair.com/raw/upload/v1792451350/exe-files/CorsairPluginForAuraSync-2.2.115.zip'
  Sha256 = 'B389D083F16BF1D05EEEAFFCADCB226C28EB17AFE74F83EA5F0EEB459B7ECC1F'
  Page = 'https://www.corsair.com/de/de/s/downloads#more-downloads'
}
$MagicianPage = 'https://semiconductor.samsung.com/consumer-storage/support/tools/'
$MagicianUrl = 'https://download.semiconductor.samsung.com/resources/software-resources/Samsung_Magician_Installer_Official_9.0.1.950.exe'
$MagicianSha256 = 'D46CF61AA5B5073138E9D063E91F1861776315A14DFCA3FFD8724611C21588D8'
# Apps that update themselves. winget often reports an "update" for them that
# isn't one (the launcher already updated itself), so they are only installed.
$SelfUpdating = @(
  'Asus.ArmouryCrate', 'Logitech.GHUB', 'Mozilla.Firefox', 'Google.Chrome',
  'Valve.Steam', 'Blizzard.BattleNet', 'EpicGames.EpicGamesLauncher', 'ElectronicArts.EADesktop',
  'Ubisoft.Connect', 'GOG.Galaxy', 'RiotGames.Valorant.EU', 'RiotGames.LeagueOfLegends.EUW',
  'Microsoft.VisualStudioCode', 'Anysphere.Cursor', 'Anthropic.ClaudeCode',
  'Microsoft.VisualStudio.BuildTools', 'Rustlang.Rustup', 'Microsoft.DirectX'
)
# Headings for the app report.
$AppGroups = [ordered]@{
  gaming    = @{ Title = 'Gaming (-gaming)' }
  launchers = @{ Title = 'Optional launchers' }
  sevenzip  = @{ Title = '7-Zip (-sevenzip)' }
  discord   = @{ Title = 'Discord (-discord)' }
  vlc       = @{ Title = 'VLC (-vlc)' }
  firefox   = @{ Title = 'Mozilla Firefox (-firefox)' }
  chrome    = @{ Title = 'Google Chrome (-chrome)' }
  lghub     = @{ Title = 'Logitech G HUB (-lghub)' }
  hwinfo    = @{ Title = 'HWiNFO (-hwinfo or -tuning)' }
  tuning    = @{ Title = 'Tuning and monitoring (-tuning)' }
  riot      = @{ Title = 'Riot games (-riot)' }
  other     = @{ Title = 'Other tools (-other)' }
  dev       = @{ Title = 'Dev tools (-dev)' }
}

# WinGet distinguishes a restart needed before installation from one
# needed to finish it. A restarted run always checks the app again.
function Get-WingetResult($code) {
  switch ($code) {
    { $_ -in 0,0x8A150061,0x8A15002B,0x8A15010D } { return 'done' }
    { $_ -in 3010,0x8A150109 } { return 'finish' }
    { $_ -eq 0x8A15010A } { return 'retry' }
    { $_ -in 1641,0x8A15010B } { return 'restarting' }
    default { return 'failed' }
  }
}

function Request-WingetRestart($id, $result, $progress) {
  if ($progress.WinGetRestarts -contains $id) {
    throw "$id requested another restart. Check the installation manually before retrying."
  }
  if ($result -eq 'retry') { $progress.PendingInstall = $null }
  else { Add-RunAction $progress 'Installer completions' $id }
  $progress.WinGetRestarts += $id
  Register-UpdateResume $progress
  if ($result -eq 'retry') { Info "$id requires a restart before installation. Setup will recheck and retry it." }
  else { Info "Setup will recheck $id after restart." }
  if ($result -ne 'restarting') { Request-UpdateRestart $progress }
  else { Write-Host (Get-RunSummary $progress) }
  exit 0
}

# Hardware and registry ----------------------------------------------------
function Get-Reg($path, $name) { (Get-ItemProperty -Path $path -Name $name -ErrorAction SilentlyContinue).$name }

function Get-Board {
  if ($script:BoardInfo) { return $script:BoardInfo }
  $b = Get-CimInstance Win32_BaseBoard
  $bios = Get-CimInstance Win32_BIOS
  $script:BoardInfo = [pscustomobject]@{
    Maker   = "$($b.Manufacturer)".Trim()
    Model   = "$($b.Product)".Trim()
    Bios    = "$($bios.SMBIOSBIOSVersion)".Trim()
    BiosDate = if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString('yyyy-MM-dd') } else { '?' }
  }
  return $script:BoardInfo
}
function Get-Cpu {
  if (-not $script:CpuInfo) { $script:CpuInfo = Get-CimInstance Win32_Processor | Select-Object -First 1 }
  return $script:CpuInfo
}
function Test-AmdCpu { (Get-Cpu).Manufacturer -eq 'AuthenticAMD' }
function Test-X3D { (Get-Cpu).Name -match '\b[79]9[05]0X3D\b' }
# Chassis type, not Win32_Battery: a desktop on a USB UPS also reports a battery.
function Test-Laptop {
  $t = @((Get-CimInstance Win32_SystemEnclosure).ChassisTypes)
  [bool]($t | Where-Object { $_ -in 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 })
}
# Invoke-RestMethod in PS 5.1 only decodes JSON when the server says it is JSON;
# NVIDIA's driver lookup answers as text/html. So decode it here, always.
# Keep a partial response private until a bounded request completes. All
# installer callers still validate the publisher or the published digest.
function Invoke-VendorRequest($url, $destination) {
  # Windows PowerShell renders progress for each chunk of large installers.
  $ProgressPreference = 'SilentlyContinue'
  $request = @{ Uri = $url; UseBasicParsing = $true; TimeoutSec = 30; ErrorAction = 'Stop' }
  if ($destination) {
    $partial = "$destination.partial"
    $request.OutFile = $partial
    $request.TimeoutSec = 900
    if ($url -match '^https://drivers\.amd\.com/') {
      $request.Headers = @{ Referer = 'https://www.amd.com/' }
      $request.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
    }
  }
  for ($attempt = 1; $attempt -le 3; $attempt++) {
    try {
      if (-not $destination) { return (Invoke-WebRequest @request).Content }
      Info "Downloading $(Split-Path -Leaf $destination) (attempt $attempt of 3)"
      Invoke-WebRequest @request | Out-Null
      [IO.File]::Move($partial, $destination)
      return
    } catch {
      $status = [int]$_.Exception.Response.StatusCode
      if ($attempt -eq 3 -or $status -in 400,401,403,404,410) { throw }
      Warn "Request failed. Retrying $url"
      Start-Sleep -Seconds (2 * $attempt)
    } finally {
      if ($destination -and (Test-Path -LiteralPath $partial)) {
        Remove-Item -LiteralPath $partial -Force -ErrorAction Stop
      }
    }
  }
}
function Get-Json($url) { Invoke-VendorRequest $url | ConvertFrom-Json -ErrorAction Stop }
function Test-AsusBoard { (Get-Board).Maker -match 'ASUS' }
function Get-BoardSupportUrl {
  $b = Get-Board
  if (Test-AsusBoard) { return "https://www.asus.com/supportonly/$($b.Model -replace ' ', '-')/helpdesk_download/" }
  'https://www.bing.com/search?q=' + [uri]::EscapeDataString("$($b.Maker) $($b.Model) support drivers BIOS")
}

# Real GPUs only (PCI devices). A GPU without a driver shows up as
# "Microsoft Basic Display Adapter", so the vendor comes from the PCI id.
function Get-Gpus {
  # A failed query must never be treated as an empty adapter list.
  try { $controllers = @(Get-CimInstance Win32_VideoController -ErrorAction Stop) }
  catch {
    if ($nogpu -or $nodrivers) { return }
    throw "Cannot query display adapters. Check Device Manager and retry. $($_.Exception.Message)"
  }
  $controllers | Where-Object {
    $_.PNPDeviceID -like 'PCI\*' -and $_.ConfigManagerErrorCode -notin 22, 45
  } | ForEach-Object {
    $vendor = 'Other'
    if ($_.PNPDeviceID -match 'VEN_10DE') { $vendor = 'NVIDIA' }
    elseif ($_.PNPDeviceID -match 'VEN_1002') { $vendor = 'AMD' }
    elseif ($_.PNPDeviceID -match 'VEN_8086') { $vendor = 'Intel' }
    # Without a vendor driver the name is "Microsoft Basic Display Adapter" (translated
    # on non-English Windows), so a real driver shows as the vendor's name.
    $named = $_.Name -match 'NVIDIA|AMD|Radeon|Intel|Arc'
    [pscustomobject]@{ Vendor = $vendor; Name = $_.Name; Id = $_.PNPDeviceID; DriverVersion = $_.DriverVersion; Problem = $_.ConfigManagerErrorCode; HasDriver = ($named -and $_.ConfigManagerErrorCode -in $null, 0); Hz = $_.CurrentRefreshRate; Width = $_.CurrentHorizontalResolution; Height = $_.CurrentVerticalResolution }
  }
}
# The GPU this script installs a driver for. NVIDIA wins over AMD so the iGPU of
# a Ryzen CPU next to a GeForce card does not trigger a second GPU installer.
function Get-MainGpuVendor($cards = @(Get-Gpus)) {
  $v = @($cards | ForEach-Object { $_.Vendor })
  foreach ($x in 'NVIDIA', 'AMD', 'Intel') { if ($v -contains $x) { return $x } }
  return 'None'
}

# Match one active PCI display. Never infer a model from the chassis alone.
# Hybrid laptops also have a non-NVIDIA controller.
function Get-NvidiaCard {
  $cards = @(Get-Gpus | Where-Object { $_.Vendor -eq 'NVIDIA' })
  if ($cards.Count -ne 1) { throw "Found $($cards.Count) active NVIDIA adapters. Review drivers individually." }
  $cards[0]
}

function Get-NvidiaInstalled($expectedId) {
  $g = Get-NvidiaCard
  if ($expectedId -and $g.Id -ne $expectedId) { throw 'The NVIDIA adapter changed. Check Device Manager.' }
  if ($g.Problem -eq 28) { return $null }
  if ($g.Problem) { throw "NVIDIA device problem (Code $($g.Problem)). Check Device Manager before replacing its driver." }
  $rows = @(Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceClass='DISPLAY'" -ErrorAction Stop |
    Where-Object { $_.DeviceID -eq $g.Id })
  if (-not $g.HasDriver -and ($rows.Count -eq 0 -or
      ($rows.Count -eq 1 -and $rows[0].DriverProviderName -match '^Microsoft\b'))) { return $null }
  # Windows 32.0.16.2114 corresponds to NVIDIA 621.14. Require the active
  # adapter and its signed driver record to agree before comparing versions.
  if ($rows.Count -ne 1 -or $rows[0].IsSigned -ne $true -or
      $rows[0].DriverProviderName -notmatch '^NVIDIA\b' -or
      -not $g.HasDriver -or $rows[0].DriverVersion -ne $g.DriverVersion -or
      $g.DriverVersion -notmatch '^\d+\.\d+\.1(\d)\.(\d{1,4})$') {
    throw 'NVIDIA signature, provider or version unverified. Check Device Manager.'
  }
  $d = $Matches[1] + $Matches[2].PadLeft(4,'0')
  [version]('{0}.{1}' -f $d.Substring(0,3), $d.Substring(3))
}

function Get-GeForceModel($card) {
  if ($card.Name -match '^(?:NVIDIA )?(GeForce .+)$') { return $Matches[1].Trim() }
  if ($card.HasDriver -or $card.Id -notmatch '^PCI\\VEN_10DE&DEV_([A-F0-9]{4})\b') { return }
  $device = $Matches[1]
  $subsystem = ''
  if ($card.Id -match '&SUBSYS_([A-F0-9]{4})([A-F0-9]{4})\b') {
    $subsystem = "$($Matches[2]) $($Matches[1])"
  }
  # Before the first driver installation Windows may only know the PCI ID.
  # NVIDIA publishes device, subsystem vendor, subsystem device in that order.
  $table = Invoke-VendorRequest 'https://raw.githubusercontent.com/NVIDIA/open-gpu-kernel-modules/main/README.md'
  $generic = @()
  $specific = @()
  foreach ($line in ($table -split '\n')) {
    if ($line -match "^\|\s*(.+?)\s*\|\s*$device(?:\s+([0-9A-F]{4})\s+([0-9A-F]{4}))?\s*\|\s*$") {
      if (-not $Matches[2]) { $generic += $Matches[1] }
      elseif ("$($Matches[2]) $($Matches[3])" -eq $subsystem) { $specific += $Matches[1] }
    }
  }
  if ($specific.Count) { $generic = $specific }
  $models = @($generic | Sort-Object -Unique)
  if ($models.Count -eq 1 -and $models[0] -match '^(?:NVIDIA )?(GeForce .+)$') { return $Matches[1] }
}

$script:NvLatest = $null
function Get-NvidiaLatest {
  try {
    $g = Get-NvidiaCard
    if ($script:NvLatest -and $script:NvLatest.DeviceId -eq $g.Id -and $script:NvLatest.Name -eq $g.Name) {
      return $script:NvLatest
    }
    $model = Get-GeForceModel $g
    if (-not $model) { throw 'Cannot identify one supported GeForce model. Use NVIDIA or OEM support.' }
    $notebook = $model -match 'Laptop GPU|Notebook'
    if ((Test-Laptop) -and -not $notebook) { throw 'Laptop model unclear. Check the notebook manufacturer.' }
    [xml]$x = Invoke-VendorRequest 'https://www.nvidia.com/Download/API/lookupValueSearch.aspx?TypeID=3'
    $hits = @($x.LookupValueSearch.LookupValues.LookupValue | Where-Object {
      ($_.Name -replace '^NVIDIA ', '') -eq $model
    })
    if ($hits.Count -ne 1 -or $hits[0].ParentID -notmatch '^\d+$' -or $hits[0].Value -notmatch '^\d+$') {
      throw "No unique NVIDIA catalog entry for $model."
    }
    $hit = $hits[0]
    $osId = if ($OsBuild -ge 22000) { 135 } else { 57 }
    $platform = if ($osId -eq 135) { 'win11' } else { 'win10' }
    $u = 'https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php' +
         "?func=DriverManualLookup&psid=$($hit.ParentID)&pfid=$($hit.Value)&osID=$osId&languageCode=1033" +
         '&beta=null&isWHQL=1&dltype=-1&dch=1&upCRD=0'
    $r = Get-Json $u
    $info = @($r.IDS)[0].downloadInfo
    $url = [uri]::UnescapeDataString([string]$info.DownloadURL)
    $family = if ($notebook) { 'notebook' } else { 'desktop' }
    $v = [regex]::Escape([string]$info.Version)
    $supported = foreach ($series in $info.series) {
      foreach ($product in $series.products) {
        [uri]::UnescapeDataString([string]$product.productName) -replace '^NVIDIA ', ''
      }
    }
    if ($info.Success -ne '1' -or $info.IsWHQL -ne '1' -or $info.IsBeta -ne '0' -or $info.IsCRD -ne '0' -or
        [uri]::UnescapeDataString([string]$info.Name) -ne 'GeForce Game Ready Driver' -or
        $url -notmatch "-$platform-" -or $info.Is64Bit -ne '1' -or $model -notin @($supported) -or $info.Version -notmatch '^\d{3}\.\d{2}$' -or
        $url -notmatch "^https://(?:[a-z0-9-]+\.)*download\.nvidia\.com/Windows/$v/$v-$family-[a-z0-9-]+-whql\.exe\z") {
      throw "NVIDIA returned no verified $family WHQL package for $model."
    }
    $script:NvLatest = [pscustomobject]@{
      Version=[version]$info.Version; Url=$url; DeviceId=$g.Id; Model=$model; Name=$g.Name
      Size=$info.DownloadURLFileSize
    }
    return $script:NvLatest
  } catch { Warn "NVIDIA driver search failed: $($_.Exception.Message)" }
}

$AmdSupport = 'https://www.amd.com/en/support/download/drivers.html'
$AmdProducts = 'https://www.amd.com/en/support/downloads/drivers.html'
function Get-AmdGpuPage {
  # Navi 48 also appears as a Basic Display Adapter before the first install.
  $rx = Get-Gpus | Where-Object {
    $_.Name -match 'RX 9070 XT' -or (-not $_.HasDriver -and $_.Id -match 'VEN_1002&DEV_7550')
  }
  if ($rx) { return "$AmdProducts/graphics/radeon-rx/radeon-rx-9000-series/amd-radeon-rx-9070-xt.html" }
  return $AmdSupport
}
function Get-AmdChipsetPage {
  $model = (Get-Board).Model
  if ($model -match '\b(X[68]70E?|B650E?|B850|B840|A620)\b') {
    return "$AmdProducts/chipsets/am5/$($Matches[1].ToLowerInvariant()).html"
  }
  if ($model -match '\b(X[345]70|B[345]50|A[35]20)\b') {
    return "$AmdProducts/chipsets/am4/$($Matches[1].ToLowerInvariant()).html"
  }
  return $AmdSupport
}
function Get-AmdRole($device) {
  # Known AMD APU iGPUs and discrete Radeon RX cards are distinguishable before a driver loads.
  if ($device.Id -match 'VEN_1002&DEV_(13C0|1506|150E|1586|15BF|15C8|1636|1638|164C|164E|1681)\b') { return 'integrated' }
  if ($device.Id -match 'VEN_1002&DEV_(7550|744C|747E|7480)\b' -or $device.Name -match 'Radeon.*\b(RX|PRO|VII)\s*\d|\bRadeon\s+VII\b') { return 'dedicated' }
  if ($device.Name -match '^AMD Radeon(\(TM\))?(\s+\d+M)? Graphics$') { return 'integrated' }
  return 'unknown'
}

function Get-AmdDisplays($release) {
  $devices = @(Get-Gpus | Where-Object { $_.Vendor -eq 'AMD' })
  if (-not $devices.Count) { return }
  $dedicated = @($devices | Where-Object { (Get-AmdRole $_) -eq 'dedicated' }).Count -gt 0
  $records = @{}
  $known = $true
  try {
    foreach ($row in Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceClass='DISPLAY'" -ErrorAction Stop) {
      if ($row.DeviceID) { $records[$row.DeviceID] = $row }
    }
  } catch { $known = $false; Warn "Cannot read display driver signatures. $($_.Exception.Message)" }
  foreach ($device in $devices) {
    $role = Get-AmdRole $device
    $row = $records[$device.Id]
    $version = ConvertTo-Version $row.DriverVersion
    $provider = "$($row.DriverProviderName)"
    $state = 'unknown'
    if ($device.Problem -and $device.Problem -ne 28) { $state = 'problem' }
    elseif ($known) {
      if ($row -and $row.IsSigned -eq $false) { $state = 'unsigned' }
      elseif ($provider -match '^Microsoft' -or (-not $row -and (-not $device.HasDriver -or $device.Problem -eq 28))) {
        $state = 'missing'
      } elseif ($device.HasDriver -and $row.IsSigned -eq $true -and $provider -match '^(Advanced Micro Devices|AMD|ATI)\b' -and
                $version -and $version -eq (ConvertTo-Version $device.DriverVersion)) {
        $state = 'signed'
        # Adrenalin release numbers and Windows driver versions use different
        # schemes. Multiple branches may be listed. Never pick the largest.
        if ($release.StoreVersions -contains $version) { $state = 'listed' }
        elseif ($release.StoreVersions -and $device.Id -match 'VEN_1002&DEV_(7550|13C0|164E)\b') {
          $versions = @($release.StoreVersions | Sort-Object)
          if ($version -lt $versions[0]) { $state = 'older' }
          else {
            # Compare revisions only within an explicitly listed Store build.
            # Another GPU's branch cannot establish currency for this adapter.
            $sameBuild = @($versions | Where-Object {
              $_.Major -eq $version.Major -and $_.Minor -eq $version.Minor -and $_.Build -eq $version.Build
            })
            if ($sameBuild.Count -and $version -lt $sameBuild[0]) { $state = 'older' }
            else { $state = 'unlisted' }
          }
        }
      }
    }
    [pscustomobject]@{
      Role = $role; Device = $device; State = $state; Provider = $provider; Version = $version
      Secondary = ($dedicated -and $role -eq 'integrated')
    }
  }
}

function Test-AmdSetupNeeded($displays, $installed, $have, $new) {
  $primary = @($displays | Where-Object { -not $_.Secondary })
  if (-not $primary.Count -or @($primary | Where-Object { $_.State -in 'problem','unsigned','unknown' }).Count) { return $false }
  if (@($primary | Where-Object { $_.State -in 'missing','older' }).Count) { return $true }
  # Windows can supply a signed driver without installing the control panel.
  # Check for the app separately, regardless of the driver source or version.
  if ($noapps -and -not $IncludeAdrenalin) { return $false }
  if (-not $installed) { return $true }
  return [bool]($installed -and $have -and $new -and $have -lt $new.Version)
}

function Show-AmdDisplays($release) {
  foreach ($display in Get-AmdDisplays $release) {
    $g = $display.Device
    $label = "AMD $($display.Role) graphics - $($g.Name) ($($display.Provider) $($display.Version))"
    if ($display.State -eq 'listed') { Pass "$label signed, version in AMD release notes" }
    elseif ($display.State -in 'signed','unlisted') {
      Unverified "$label signed and loaded. Confirm the driver branch in AMD Software."
    }
    elseif ($display.State -eq 'problem') { Unverified "$label Device Manager code $($g.Problem). Check the device before replacing its driver." }
    elseif ($display.State -eq 'unsigned') { Unverified "$label unsigned driver. Review in Device Manager." }
    elseif ($display.Secondary) { Unverified "$label ($($g.Id)). Check Device Manager after reboot. See section 5." }
    elseif ($display.State -eq 'older') { Outdated "$label older than AMD's listed driver versions" }
    elseif ($display.State -eq 'unknown') { Unverified "$label check driver signature and version in Device Manager" }
    else { Absent "$label ($($g.Id))" }
  }
}

function Show-IntelDisplays {
  $devices = @(Get-Gpus | Where-Object { $_.Vendor -eq 'Intel' })
  if (-not $devices.Count) { return }
  $records = @{}
  $known = $true
  try {
    foreach ($row in Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceClass='DISPLAY'" -ErrorAction Stop) {
      if ($row.DeviceID) { $records[$row.DeviceID] = $row }
    }
  } catch { $known = $false; Warn "Cannot read Intel display driver signatures. $($_.Exception.Message)" }
  foreach ($g in $devices) {
    $row = $records[$g.Id]
    $provider = "$($row.DriverProviderName)"
    $version = "$($g.DriverVersion)"
    $label = "Intel graphics - $($g.Name) ($provider $version)"
    if ($g.Problem -and $g.Problem -ne 28) {
      Unverified "$label Device Manager code $($g.Problem). Check Device Manager."
    } elseif (-not $known) {
      Unverified "$label check driver signature and version in Device Manager"
    } elseif ($row -and $row.IsSigned -eq $false) {
      Unverified "$label unsigned driver. Review in Device Manager."
    } elseif ($provider -match '^Microsoft' -or (-not $row -and (-not $g.HasDriver -or $g.Problem -eq 28))) {
      Absent "$label ($($g.Id))"
    } elseif ($g.HasDriver -and $row.IsSigned -eq $true -and $provider -match '^Intel\b' -and $row.DriverVersion -eq $g.DriverVersion) {
      Pass "$label signed Intel driver loaded"
    } else {
      Unverified "$label check driver signature and version in Device Manager"
    }
  }
}

function Find-AmdLink($page, $pattern) {
  try {
    $html = Invoke-VendorRequest $page
    return @([regex]::Matches($html, $pattern) | ForEach-Object { $_.Value } | Sort-Object -Unique)
  } catch { Warn "AMD lookup failed for $page : $($_.Exception.Message)"; return $null }
}
$UninstallKeys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
function Get-AmdChipsetInstalled {
  $e = Get-ItemProperty $UninstallKeys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like 'AMD Chipset Software*' } | Select-Object -First 1
  if ($e) { return ConvertTo-Version $e.DisplayVersion }
  return $null
}
$script:ChipLatest = $null
function Get-AmdChipsetLatest {
  if ($script:ChipLatest) { return $script:ChipLatest }
  $page = Get-AmdChipsetPage
  # The desktop AM4/AM5 driver is shared. Keep the existing lookup for
  # desktops whose board model does not name the chipset.
  if ($page -eq $AmdSupport) {
    if (Test-Laptop) { return $null }
    $page = "$AmdProducts/chipsets/am5/x870e.html"
  }
  $links = Find-AmdLink $page 'https://drivers\.amd\.com/drivers/amd_chipset_software_[0-9.]+\.exe'
  $script:ChipLatest = $links | ForEach-Object {
    if ($_ -match '_([0-9.]+)\.exe$') { [pscustomobject]@{ Version = (ConvertTo-Version $Matches[1]); Url = $_ } }
  } | Where-Object { $_.Version } | Sort-Object Version | Select-Object -Last 1
  return $script:ChipLatest
}
function Test-AmdSoftware {
  Test-Path -LiteralPath "$env:ProgramFiles\AMD\CNext\CNext\RadeonSoftware.exe" -PathType Leaf
}
# Adrenalin version as AMD names it (26.10.2), not the Windows driver number
# (32.0.x), which can't be compared with the download.
function Get-AmdSoftwareInstalled {
  if (-not (Test-AmdSoftware)) { return $null }
  $v = Get-Reg 'HKLM:\SOFTWARE\AMD\CN' 'RadeonSoftwareVersion'
  if (-not $v) {
    $e = Get-ItemProperty $UninstallKeys -ErrorAction SilentlyContinue |
      Where-Object { $_.DisplayName -match '^AMD Software' -and "$($_.DisplayVersion)" -match '^\d{2}\.\d{1,2}\.\d+' } | Select-Object -First 1
    if ($e) { $v = $e.DisplayVersion }
  }
  return ConvertTo-Version $v
}
# Newest Adrenalin: the version is in the name of AMD's installer
# (amd-software-adrenalin-edition-26.10.2-minimalsetup-...exe).
$script:AmdSwLatest = $null
function Get-AmdSoftwareLatest {
  if ($script:AmdSwLatest) { return $script:AmdSwLatest }
  $page = Get-AmdGpuPage
  # The RX product page lists both the full package and Auto-Detect. Use
  # the full WHQL package only for a named 9070 XT on Windows 11. A PCI ID
  # alone can identify several models before the first driver is loaded.
  $pattern = 'https://drivers\.amd\.com/drivers/installer/[^"''<> ]+minimalsetup[^"''<> ]+\.exe'
  if ($OsBuild -ge 22000 -and $page -ne $AmdSupport -and
      @(Get-Gpus | Where-Object { $_.Name -match '\bRX 9070 XT\b' }).Count) {
    $pattern += '|https://drivers\.amd\.com/drivers/whql-amd-software-adrenalin-edition-\d+\.\d+\.\d+-win11[-\w]*\.exe'
  }
  $packages = @(Find-AmdLink $page $pattern | ForEach-Object {
    if ($_ -match 'adrenalin-edition-(\d+\.\d+\.\d+)') {
      [pscustomobject]@{ Version = (ConvertTo-Version $Matches[1]); Url = $_; Full = ($_ -notmatch '/installer/') }
    }
  } | Where-Object { $_.Version } | Sort-Object Full, Version -Descending)
  if (-not $packages.Count) { return $null }
  $script:AmdSwLatest = $packages[0]
  $fallback = $packages | Where-Object {
    $script:AmdSwLatest.Full -and -not $_.Full -and $_.Version -eq $script:AmdSwLatest.Version
  } | Select-Object -First 1
  $script:AmdSwLatest | Add-Member -NotePropertyName FallbackUrl -NotePropertyValue $fallback.Url
  $v = $script:AmdSwLatest.Version.ToString().Replace('.', '-')
  $notes = "https://www.amd.com/en/resources/support-articles/release-notes/RN-RAD-WIN-$v.html"
  $versions = @()
  try {
    $html = Invoke-VendorRequest $notes
    $plain = [Net.WebUtility]::HtmlDecode(($html -replace '<[^>]+>', ' '))
    $versions = @([regex]::Matches($plain, '(?i)Windows\s+Driver\s+Store\s+Version\s*:?\s*(\d+\.\d+\.\d+\.\d+)') |
      ForEach-Object { ConvertTo-Version $_.Groups[1].Value } | Where-Object { $_ } | Sort-Object -Unique)
  } catch { Warn 'AMD driver versions unavailable. Checking locally installed drivers only.' }
  $script:AmdSwLatest | Add-Member -NotePropertyName StoreVersions -NotePropertyValue $versions
  return $script:AmdSwLatest
}

# ASUS mainboard drivers -------------------------------------------------------
# The same driver list the ASUS support page shows, read from ASUS's own support
# API. The list names the hardware ids each package is for, so the check
# compares the driver each matching device runs with the package version,
# without downloading anything. Every ASUS driver zip also has an AsusSetup.ini
# with the same ids and the silent install command (ASUS DriverHub uses it); the
# install step checks it again before installing. Packages the list has no
# hardware ids for are checked through that file once and recorded in
# $AsusStateFile.
#
# Left out: chipset (installed from AMD directly, newer), GPU drivers, BIOS,
# RAID and the utilities (Armoury Crate, AI Advisor, ...).
$AsusSkip = 'VGA|Graphic|Chipset|BIOS|Firmware|SATA|RAID|Software|Utilit|Manual'
# The same by package title, for such packages filed under "Others".
$AsusSkipTitle = 'Chipset|BIOS|Firmware|VGA|Graphic'
# Only hardware ids that name one device count: with a device id (DEV_/PID_,
# also the codec prefix HDAUDIO\FUNC_01&VEN_10EC&DEV_) or a full ACPI id. A
# vendor-only or class id (PCI\VEN_10EC, USB\CLASS_E0) would match unrelated
# hardware of the same maker and is ignored.
function Select-DeviceIds($ids) {
  @($ids | Where-Object { $_ -match '(DEV|PID)_' -or $_ -match '^ACPI\\[A-Z0-9]{7,}' })
}

$script:AsusList = $null
function Get-AsusPackages {
  if ($null -ne $script:AsusList) { return $script:AsusList }
  $script:AsusList = @()
  try {
    $model = (Get-Board).Model
    $m = [uri]::EscapeDataString($model)
    $r = Get-Json "https://www.asus.com/support/webapi/Product/CheckModelExists?website=global&model=$m"
    $pdid = $r.Result.Obj.productId
    if (-not $pdid) { Warn "ASUS support does not know the model '$model'"; return $script:AsusList }
    $osid = if ($OsBuild -ge 22000) { 52 } else { 45 }   # Windows 11 / 10, 64-bit
    $d = Get-Json "https://www.asus.com/support/api/product.asmx/GetPDDrivers?website=global&model=$m&pdid=$pdid&osid=$osid&cpu="
    # The hardware ids (HardwareInfoList) are in the support site's newer API; ask
    # it too if the first answer has none. Without ids the install step still works.
    $hasIds = @($d.Result.Obj | ForEach-Object { $_.Files } | Where-Object { $_.HardwareInfoList }).Count
    if (-not $hasIds) {
      try {
        $d2 = Get-Json "https://www.asus.com/support/webapi/product/GetPDDrivers?website=global&model=$m&pdid=$pdid&osid=$osid&cpu=$m&mode=&active="
        if ($d2.Result.Obj) { $d = $d2 }
      } catch {}
    }
    $seen = @{}
    foreach ($cat in $d.Result.Obj) {
      if ($cat.Name -match $AsusSkip) { continue }
      $files = $cat.Files | Sort-Object -Descending {
        try { [datetime]::ParseExact($_.ReleaseDate, 'yyyy/MM/dd', [Globalization.CultureInfo]::InvariantCulture) } catch { [datetime]::MinValue } }
      foreach ($f in $files) {
        $url = ($f.DownloadUrl.Global -split '\?')[0]
        $file = $url -replace '^.*/', ''
        if ($file -notmatch '\.zip$') { continue }
        if ($f.Title -match $AsusSkipTitle) { continue }
        # Newest package per driver: the title without version numbers and the
        # "for Windows ..." part. "Realtek RTL8922AE WiFi driver" and "MediaTek
        # MT7925/7927 WiFi Driver" are both kept, because a board can ship with
        # either chip. Older packages under another title are skipped at install
        # time for hardware a newer package already covered.
        $key = ($f.Title -split '(?i)\s+for\s+win')[0] -replace '(?i)\bv?\d+(\.\d+)+', '' -replace '[^A-Za-z0-9]+', ' '
        # ASUS renames packages between releases. Match chip IDs, keeping
        # variants with distinct hardware lists separate.
        $label = "$($f.Title) $file"
        if ($label -match '(?i)(?:RTL\s*|Realtek_)8125') { $key = 'RTL8125' }
        elseif ($label -match '8922AE') { $key = 'RTL8922AE' }
        elseif ($label -match 'MT7925[/_](?:79)?27') { $key = 'MT7925/7927' }
        elseif ($label -match '(ITE|Realtek)\s+(?:USB Connector|UCM)') { $key = "$($Matches[1]) UCM" }
        $family = $cat.Name + '|' + $key.Trim().ToLowerInvariant()
        # "PCI\VEN_10EC&DEV_8125&REV_05" -> "PCI\VEN_10EC&DEV_8125": any revision.
        $hw = Select-DeviceIds @(@($f.HardwareInfoList) | ForEach-Object { "$($_.hardwareid)".Trim().ToUpperInvariant() -replace '&REV_.*$', '' } |
          Where-Object { $_ } | Sort-Object -Unique)
        $family += '|' + ($hw -join ',')
        # A checksumless entry cannot be installed and must not hide a
        # verifiable package. Keep it for reference only.
        if ("$($f.sha256)" -notmatch '^[a-f0-9]{64}$') {
          if ($seen.ContainsKey($family)) { continue }
          $family += '|unverified'
        }
        if ($seen.ContainsKey($family)) { continue }
        $seen[$family] = $true
        $short = ($f.Title.Trim() -split '(?i)\s+for\s+win')[0].TrimEnd(' ', '.', '-')
        $script:AsusList += [pscustomobject]@{
          Category = $cat.Name; Title = $f.Title.Trim(); Short = $short; Version = $f.Version; Url = $url; Sha256 = $f.sha256
          File = $file; HwIds = $hw }
      }
    }
  } catch { Warn "ASUS driver list failed: $($_.Exception.Message)" }
  return $script:AsusList
}
# Cache only facts from a verified archive. Legacy filename/outcome pairs
# cannot establish which drivers are installed on the current machine.
function Get-AsusState {
  $cache = @{}
  if (Test-Path -LiteralPath $AsusStateFile) {
    foreach ($line in Get-Content -LiteralPath $AsusStateFile) {
      $fields = $line.Split("`t")
      if ($fields.Count -ne 3 -or $fields[0] -notmatch '^[a-f0-9]{64}$') { continue }
      $ids = @(Select-DeviceIds ($fields[2].Split(',')))
      if ($ids.Count) {
        $cache[$fields[0]] = @{ Ids = $ids; Version = (ConvertTo-Version $fields[1]) }
      }
    }
  }
  return $cache
}
function Save-AsusMetadata($package, $ids, $version) {
  $cache = Get-AsusState
  if ($cache.ContainsKey($package.Sha256)) {
    $old = $cache[$package.Sha256].Ids
    if (-not @($ids | Where-Object { $old -notcontains $_ }).Count) { return }
    $ids = @($old) + @($ids | Where-Object { $old -notcontains $_ })
  }
  $line = "$($package.Sha256)`t$version`t$($ids -join ',')"
  try { Add-Content -LiteralPath $AsusStateFile -Value $line -Encoding ASCII -ErrorAction Stop }
  catch { Fail "Could not cache ASUS hardware IDs: $($_.Exception.Message)" }
}

# Every device in this PC: its hardware ids and the driver it runs now.
# Only hardware ids, not compatible ids (those are generic: "any Realtek PCI
# device"), and only devices that are connected now, not ones Windows
# remembers from before (error 45 = not present).
$script:DevInv = $null
function Get-DeviceInventory {
  if ($null -ne $script:DevInv) { return $script:DevInv }
  $drv = @{}
  Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop | ForEach-Object {
    if ($_.DeviceID) { $drv[$_.DeviceID] = [pscustomobject]@{ Version = (ConvertTo-Version $_.DriverVersion); Provider = "$($_.DriverProviderName)"; Signed = $_.IsSigned; Inf = $_.InfName } } }
  $script:DevInv = @(Get-CimInstance Win32_PnPEntity -ErrorAction Stop | Where-Object { $_.Present -ne $false -and $_.ConfigManagerErrorCode -ne 45 } | ForEach-Object {
    $d = $drv[$_.PNPDeviceID]
    [pscustomobject]@{
      Id = $_.PNPDeviceID; Name = "$($_.Name)"
      Problem = $_.ConfigManagerErrorCode; Signed = $d.Signed; Inf = $d.Inf
      Class = $_.PNPClass; Service = $_.Service; Present = $_.Present
      Compatible = $_.CompatibleID  # Only to exclude siblings from Bluetooth recovery.
      Hw = @(@($_.HardwareID) | Where-Object { $_ } | ForEach-Object { $_.ToUpperInvariant() })
      Version = $(if ($d) { $d.Version } else { $null }); Provider = $(if ($d) { $d.Provider } else { '' }) } })
  return $script:DevInv
}
# Devices with a hardware id that starts with one of $ids. ASUS lists id prefixes
# (HDAUDIO\FUNC_01&VEN_10EC&DEV_ = every Realtek codec).
function Find-Devices($ids) {
  @(Get-DeviceInventory | Where-Object {
    $d = $_; @($d.Hw | Where-Object { $h = $_; @($ids | Where-Object { $h.StartsWith($_, [StringComparison]::Ordinal) }).Count }).Count })
}

# A current driver on one device must not hide a missing or old sibling.
function Get-DriverStatus($devices, $want) {
  $devices = @($devices | Where-Object { $_.Problem -ne 22 })
  $issues = foreach ($device in $devices) {
    if ($device.Problem -and $device.Problem -ne 28) { "$($device.Name) code $($device.Problem)" }
    elseif ($device.Problem -ne 28 -and $device.Version -and $device.Provider -and
            $device.Provider -notmatch 'Microsoft' -and $device.Signed -ne $true) {
      "$($device.Name) signature unverified"
    }
  }
  $vendor = @($devices | Where-Object { $_.Problem -ne 28 -and $_.Version -and $_.Provider -and $_.Provider -notmatch 'Microsoft' })
  $have = $null
  if (-not $devices.Count) { $status = 'notpc' }
  elseif ($issues) { $status = 'problem' }
  elseif ($vendor.Count -lt $devices.Count) { $status = 'missing' }
  else {
    $have = ($vendor | Sort-Object Version | Select-Object -First 1).Version
    $status = if (-not $want) { 'manual' } elseif ($have -lt $want) { 'update' } else { 'ok' }
  }
  [pscustomobject]@{ Status = $status; Have = $have; Detail = ($issues -join ', ') }
}

# Do not generalize a Code 43 to "missing". A working vendor driver can
# report a hardware fault too. Identify Windows' USB stack across languages.
function Test-BluetoothTarget($package, $devices) {
  if ($package.Category -ne 'Bluetooth' -or $package.Sha256 -notmatch '^[a-f0-9]{64}$' -or
      @($devices).Count -ne 1) { return $false }
  $d = $devices[0]
  # A failed device can be missing from Win32_PnPSignedDriver.
  $generic = $d.Inf -eq 'bth.inf' -or ($d.Service -eq 'BTHUSB' -and -not $d.Inf)
  return [bool]($d.Present -eq $true -and $d.Problem -eq 43 -and $d.Class -eq 'Bluetooth' -and
    $d.Id -match '^USB\\VID_[0-9A-F]{4}&PID_[0-9A-F]{4}\b' -and
    $generic -and (-not $d.Provider -or $d.Provider -match '^Microsoft\b'))
}

function Get-BluetoothTarget($package) {
  $radios = @(Get-DeviceInventory | Where-Object { Test-BluetoothTarget $package @($_) })
  if ($radios.Count -eq 1) { return $radios[0] }
}

$script:AsusStatus = $null
function Get-AsusStatus([switch]$AllCandidates) {
  if (-not $AllCandidates -and $null -ne $script:AsusStatus) { return $script:AsusStatus }
  $cache = Get-AsusState
  $all = foreach ($p in @(Get-AsusPackages)) {
    if ($bluetoothonly -and $p.Category -ne 'Bluetooth') { continue }
    $s = [pscustomobject]@{ Package = $p; Status = 'unknown'; Detail = ''; Want = (ConvertTo-Version $p.Version); Have = $null; Key = $p.File }
    $ids = $p.HwIds
    if ($p.Sha256 -and $cache.ContainsKey($p.Sha256)) {
      $entry = $cache[$p.Sha256]
      $ids = $entry.Ids
      if ($entry.Version) { $s.Want = $entry.Version }
    }
    if ($ids) {
      $devices = @(Find-Devices $ids)
      $result = Get-DriverStatus $devices $s.Want
      $s.Status = $result.Status
      if (Test-BluetoothTarget $p $devices) { $s.Status = 'repair' }
      $s.Detail = $result.Detail
      $s.Have = $result.Have
      if ($devices.Count) { $s.Key = ($devices.Id | Sort-Object) -join '|' }
    }
    if ("$($p.Sha256)" -notmatch '^[a-f0-9]{64}$') {
      if ($s.Status -eq 'unknown') { $s.Status = 'catalog' }
      elseif ($s.Status -in 'missing','update') { $s.Status = 'manual' }
    }
    $s
  }
  if ($AllCandidates) { return $all }
  # Several packages for the same devices (an older and a newer driver line):
  # only the newest one counts. The list order (newest first) is kept.
  $best = [ordered]@{}
  foreach ($s in $all) {
    $cur = $best[$s.Key]
    if (-not $cur -or ($s.Want -and (-not $cur.Want -or $s.Want -gt $cur.Want))) { $best[$s.Key] = $s }
  }
  $script:AsusStatus = @($best.Values)
  return $script:AsusStatus
}
# Packages the install step has to look at.
function Get-AsusPending {
  # Reporting needs one row per device group. Installation must retain other
  # applicable packages in case the preferred package fails.
  @(Get-AsusStatus -AllCandidates | Where-Object {
    $_.Status -in 'update', 'missing', 'unknown', 'repair' -or
      ($_.Status -eq 'notpc' -and $_.Package.Category -eq 'Bluetooth' -and (Get-BluetoothTarget $_.Package))
  } |
    Sort-Object Want -Descending | ForEach-Object { $_.Package })
}

function Test-AsusOverlap($devices, $handled, $want) {
  # An ASUS command installs the whole package. It cannot exclude a sibling
  # that already received a newer driver.
  foreach ($device in $devices) {
    if ($handled.ContainsKey($device.Id)) { return $true }
    if ($want -and $device.Provider -and $device.Provider -notmatch 'Microsoft' -and
        $device.Version -and $device.Version -gt $want) { return $true }
  }
  return $false
}
# "V6.0.9600.1", "1125.27.50.919 (WHQL)" -> [version]; $null if there is none.
function ConvertTo-Version($v) {
  if ("$v" -match '\d+(\.\d+){1,3}') { try { return [version]$Matches[0] } catch {} }
  return $null
}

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

# Apps ---------------------------------------------------------------------
function Test-CorsairMemory {
  # SMBIOS can expose a vendor code. Use known RGB kit families, never
  # infer lighting from the manufacturer alone (CMK Vengeance is non-RGB).
  foreach ($stick in (Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)) {
    if ($stick.PartNumber -match '^\s*CM(H|T|P|W|N|R)\d+GX[45]M\d+') { return $true }
  }
  return $false
}

function Get-CorsairAura {
  Get-ItemProperty $UninstallKeys -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -eq $CorsairAura.Name } |
    Sort-Object { ConvertTo-Version $_.DisplayVersion } -Descending | Select-Object -First 1
}

function Get-NvidiaAppVersion {
  $app = Get-ItemProperty -Path $UninstallKeys -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -match '^NVIDIA app(?:\s+\d[\d.]*)?$' -and $_.Publisher -match '^NVIDIA\b' } |
    Select-Object -First 1
  if ($app) {
    $version = ConvertTo-Version $app.DisplayVersion
    if (-not $version) { throw 'NVIDIA App installed, version unreadable. Check updates in the app.' }
    return $version
  }
}

function Get-NvidiaAppDownload {
  $page = Invoke-VendorRequest 'https://www.nvidia.com/en-us/software/nvidia-app/'
  $pattern = 'https://us\.download\.nvidia\.com/nvapp/client/(\d+\.\d+\.\d+\.\d+)/x64/NVIDIA_app_v\1_x64\.exe\b'
  $matchesFound = [regex]::Matches($page, $pattern)
  if (-not $matchesFound.Count) { throw 'Check https://www.nvidia.com/en-us/software/nvidia-app/ for the x64 installer.' }
  $matchesFound | ForEach-Object {
    [pscustomobject]@{Version=[version]$_.Groups[1].Value; Url=$_.Value}
  } | Sort-Object Version -Descending | Select-Object -First 1
}

function Test-Magician {
  # Both 32-bit and 64-bit uninstall entries include custom install locations.
  $entry = Get-ItemProperty $UninstallKeys -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -match '^Samsung Magician(?:\s|$)' } | Select-Object -First 1
  return [bool]$entry
}

function Test-Winget { [bool](Get-Command winget.exe -ErrorAction SilentlyContinue) }
function Test-WingetList($app, [switch]$Updates) {
  if (-not (Test-Winget)) { throw 'WinGet is unavailable' }
  $options = @('list', '--id', $app.Id, '--exact', '--source', 'winget', '--disable-interactivity')
  if ($Updates) { $options += '--upgrade-available' }
  if ($Mode -eq 'apply') { $options += '--accept-source-agreements' }
  $output = & winget @options 2>$null
  $code = $LASTEXITCODE
  # NO_APPLICATIONS_FOUND and UPDATE_NOT_APPLICABLE are expected negatives.
  if ($code -eq 0x8A150014 -or ($Updates -and $code -eq 0x8A15002B)) { return $false }
  if ($code -ne 0) { throw "WinGet query failed (exit $code)" }
  if (-not $Updates) { return $true }
  # list can succeed but print only a localized "no upgrades" message.
  # The table separator survives translations and truncated package IDs.
  return [bool]($output -match '^\s*-{3,}\s*$')
}
function Test-App($app) {
  if ($app.Id -eq $ArmouryApp.Id -and (Get-AppxPackage -Name '*ArmouryCrate' -ErrorAction SilentlyContinue)) { return $true }
  if ($app.Path -and (Test-Path $app.Path)) { return $true }
  return Test-WingetList $app
}
function Test-AppUpdate($app) {
  if ($SelfUpdating -contains $app.Id) { return $false }
  return Test-WingetList $app -Updates
}
function Get-SelectedApps {
  $Apps | Where-Object {
    $pick = if ($_.Pick) { $_.Pick } else { $_.Group }
    $pick -in $scope.Picks
  }
}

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

The app list sits at the top of windows-setup.ps1. Add or remove lines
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
      claude          (Claude Code; opencode and codex work the same way)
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
      The ids are in the app list at the top of the script.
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
  Samsung 990 PRO drives
      Check both firmware versions and drive health in Samsung Magician.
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

# Finish servicing Windows before querying vendor catalogs or installing apps.
$ResumeOwner = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$ResumeTask = Get-ResumeTaskName
$ResumeDescription = "Resume Windows updates for $SetupScript"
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

function Install-SelectedApps {
  if ($noapps) { return }
  Step 'Runtimes, launchers and apps'
  if (Test-Winget) {
    foreach ($a in Get-SelectedApps) { Install-App $a }
    if ($armoury) { Install-App $ArmouryApp }
  }
  if ($armoury -and -not $noaura) { Install-CorsairAura }
  if ($magician) { Install-Magician }
  if ($nvidiaapp) { Install-NvidiaApp }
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
