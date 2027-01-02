# Windows setup option resolution, JSON profiles and interactive menu.
# Dot-sourced by windows-setup.ps1 (Windows PowerShell 5.1 compatible).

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
    antigravity='aitools'; claude='aitools'; opencode='aitools'; codex='aitools'; agy='aitools'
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
    'appsonly','upgrade','driversonly','nogpu','noupdate','norestart','nodrivers','noapps'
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
  $header = [IO.File]::ReadAllText($SetupScript).Split([string[]]@('#>'),2,[StringSplitOptions]::None)[0]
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
  $upgradeOnly = $flags -contains '-upgrade'
  $apps = ($flags -contains '-appsonly') -or $upgradeOnly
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
  if ($upgradeOnly -and -not $selected -and -not $chosen.nogaming) {
    foreach ($leaf in $leaves) {
      if ($leaf -notin 'armoury','magician','nvidiaapp' -and -not $chosen["no$leaf"]) {
        $chosen[$leaf] = $true
      }
    }
    $skipGaming = $false
  }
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
    UpgradeOnly = $upgradeOnly
    SkipGaming = $skipGaming
    SkipChipset = '-nochipset' -in $flags -or ($only.Count -and '-chipsetonly' -notin $only)
    SkipGpu = '-nogpu' -in $flags -or ($only.Count -and '-gpuonly' -notin $only)
    SkipBoard = '-noboard' -in $flags -or ($only.Count -and '-boardonly' -notin $only -and '-bluetoothonly' -notin $only)
    SkipDrivers = $apps -or '-nodrivers' -in $flags
    SkipApps = $drivers -or '-noapps' -in $flags
    SkipUpdates = $drivers -or $apps -or '-noupdate' -in $flags
  }
}

function Invoke-MenuPause {
  $cmd = Get-Command Read-Host -ErrorAction SilentlyContinue
  if ($cmd -and $cmd.CommandType -eq 'Cmdlet' -and [Environment]::UserInteractive) {
    try {
      if (-not [Console]::IsInputRedirected) {
        Write-Host ''
        $null = Read-Host 'Press Enter to return to selection'
      }
    } catch { }
  }
}

function Get-MenuItemLabel($key) {
  $labels = @{
    noupdate='Skip Win Update'; norestart='No auto-restart'; nogpu='Skip GPU driver'
    nochipset='Skip chipset'; noboard='Skip board drvs'; nodrivers='Skip all drivers'
    noapps='Skip all apps'; tweaks='Gaming tweaks'; utc='UTC clock (dual)'
    gaming='* All gaming'; runtimes='VC++/DX/.NET'; steam='Steam'
    battlenet='Battle.net'; epic='Epic Games'; ea='EA app'
    ubisoft='Ubisoft Connect'; gog='GOG Galaxy'; riot='* All Riot'
    valorant='Valorant (EU)'; league='League (EUW)'; firefox='Mozilla Firefox'
    chrome='Google Chrome'; discord='Discord'; obs='OBS Studio'
    vlc='VLC player'; sevenzip='7-Zip'; ddu='DDU driver clean'
    other='* DDU + OBS'; tuning='* All tuning'; hwinfo='HWiNFO'
    afterburner='MSI Afterburner'; rtss='RivaTuner OSD'; cpuz='CPU-Z'
    gpuz='GPU-Z'; nvidiaapp='NVIDIA App'; lghub='Logitech G HUB'
    magician='Samsung Magician'; armoury='Armoury Crate'; noaura='Skip Aura Sync'
    dev='* All dev tools'; git='Git'; githubcli='GitHub CLI (gh)'
    pwsh='PowerShell 7'; python='Python 3.14'; nodejs='Node.js LTS'
    buildtools='MSVC C++ (~5GB)'; rust='Rust (rustup)'; cmake='CMake'
    ninja='Ninja build'; ripgrep='ripgrep (rg)'; fd='fd file finder'
    jq='jq JSON tool'; vscode='VS Code'; cursor='Cursor editor'
    aitools='* All AI tools'; antigravity='Antigravity App'; claude='Claude Code CLI'
    opencode='OpenCode CLI'; codex='Codex CLI'; agy='Antigravity CLI'
    all='* All app groups'
  }
  if ($labels.ContainsKey($key)) { return $labels[$key] }
  return ''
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
    Write-Host ''
    Write-Host '------------------------------------------------------------------------' -ForegroundColor DarkGray
    Write-Host 'Saved profiles' -ForegroundColor Cyan
    if (-not $files.Count) {
      Write-Host '  No valid profiles found yet.'
      Write-Host '  Tip: Pick a setup option and press S in the selection screen to save one.'
      return
    }
    for ($i=0; $i -lt $files.Count; $i++) { Write-Host ("  {0,2}  {1}" -f ($i+1), $files[$i]) }
    Write-Host ''
    $index = Read-Host 'Profile number (or B to go back)'
    if ($index -eq 'b' -or -not $index) { return }
    if ($index -notmatch '^[1-9]\d{0,5}$' -or [int]$index -gt $files.Count) { continue }
    $name = $files[[int]$index-1]
    try {
      $path = Get-LocalConfigPath $name
      Write-Host ''
      Write-Host "Selected profile: $name" -ForegroundColor White
      Write-Host '  [E] Load & edit   [R] Rename   [D] Delete   [B] Back'
      $action = Read-Host 'Action'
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
  if ($plan.UpgradeOnly) { "App mode: upgrade already-installed apps only (-upgrade)" }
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
  & (Join-Path $ScriptDir 'windows-diagnostics.ps1') -SetupVersion $SetupVersion -SetupProfile $preset -Selections $options -Plan $summary
}

function Start-SetupMenu {
  Write-Host '========================================================================' -ForegroundColor Cyan
  Write-Host "  PC setup $SetupVersion  -  Windows" -ForegroundColor White
  Write-Host '========================================================================' -ForegroundColor Cyan
  $groups = Get-AppParents
  $allGroups = 'gaming','tuning','dev','other','riot'
  $appKeys = @($groups.Keys) + @(Get-SingleApps) + $allGroups + @('all')
  $leafKeys = @($groups.Keys | Where-Object { $_ -ne 'aitools' }) + @(Get-SingleApps)
  $cpus = @(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue)
  foreach ($part in $cpus) { if ($part.Name) { Write-Host "  CPU    $($part.Name.Trim())" } }
  $boards = @(Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue)
  foreach ($part in $boards) {
    $bName = (@($part.Manufacturer, $part.Product) | Where-Object { $_ }) -join ' '
    if ($bName) { Write-Host "  Board  $bName" }
  }
  $ramBytes = 0
  foreach ($part in (Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)) {
    if ($part.Capacity) { $ramBytes += [long]$part.Capacity }
  }
  if ($ramBytes -gt 0) { Write-Host ("  RAM    {0:N0} GB" -f ($ramBytes / 1GB)) }
  foreach ($part in (Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)) {
    if ($part.Name) { Write-Host "  GPU    $($part.Name.Trim())" }
  }
  foreach ($part in (Get-CimInstance Win32_DiskDrive -ErrorAction SilentlyContinue)) {
    if ($part.Model) { Write-Host "  Disk   $($part.Model.Trim())" }
  }
  $chosen = @{}
  :mainMenu while ($true) {
    Write-Host ''
    Write-Host '  New here? Start with [1] Recommended gaming or [2] Choose profile.' -ForegroundColor Yellow
    Write-Host '  Nothing changes until you review your selection and confirm with R.' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host 'Main Menu' -ForegroundColor White
    Write-Host ''
    Write-Host ' Setup' -ForegroundColor Cyan
    Write-Host '  1  Recommended gaming    Updates, drivers, and gaming stack'
    Write-Host '  2  Choose profile        Pick minimal, gaming, developer, workstation, or saved'
    Write-Host '  3  Customize             Start minimal and pick everything yourself'
    Write-Host '  4  Drivers only          Install or update GPU, chipset, or board drivers'
    Write-Host '  5  Apps only             Install selected apps without Windows Update'
    Write-Host ''
    Write-Host ' Tools & Checks' -ForegroundColor Cyan
    Write-Host '  6  Check system          Inspect what is installed (read-only, no changes)'
    Write-Host '  7  Diagnostics           Collect local troubleshooting archive'
    Write-Host '  8  Write guide           Generate the offline setup guide file'
    Write-Host '  H  Hardware health       Inspect disks, GPU, display events, and updates'
    Write-Host '  U  Update apps           Upgrade already-installed apps only'
    Write-Host ''
    Write-Host ' Profiles & Recovery' -ForegroundColor Cyan
    Write-Host '  9  Resume                Resume interrupted setup'
    Write-Host '  M  Saved profiles        Load, rename, or delete saved JSON profiles'
    Write-Host '  Q  Exit'
    Write-Host ''
    $action = Read-Host 'Choose'
    switch ($action) {
      '1' { $chosen = @{profile='gaming'} }
      '2' {
        Write-Host ''
        Write-Host 'Choose a starting profile (you can customize every item next):' -ForegroundColor Cyan
        Write-Host '  1  minimal       Windows Update and drivers only'
        Write-Host '  2  gaming        Updates, drivers, and gaming stack (runtimes + Steam)'
        Write-Host '  3  developer     Updates, drivers, and dev tools (editors, AI tools)'
        Write-Host '  4  workstation   Gaming and developer combined'
        Write-Host '  5  custom        Load saved my-pc.json from this folder'
        Write-Host '  B  Back'
        $choice = Read-Host 'Profile (1-5 or name, B back)'
        if ($null -eq $choice) { return }
        if ($choice -eq 'b' -or -not $choice) { continue mainMenu }
        $profileMap = @{ '1'='minimal'; '2'='gaming'; '3'='developer'; '4'='workstation'; '5'='custom' }
        if ($profileMap.ContainsKey($choice)) { $choice = $profileMap[$choice] }
        if ($choice -notin 'minimal','gaming','developer','workstation','custom') {
          Write-Host 'Unknown profile. Choose minimal, gaming, developer, workstation or custom.'
          continue mainMenu
        }
        $chosen = @{profile=$choice}
      }
      '3' { $chosen = @{nogaming=$true} }
      '4' {
        Write-Host ''
        Write-Host 'Drivers only (skips Windows Update, apps, and scripted restarts):' -ForegroundColor Cyan
        Write-Host '  1  All vendor drivers   GPU, chipset, and ASUS mainboard drivers'
        Write-Host '  2  GPU driver           NVIDIA GeForce or AMD Adrenalin (+ app)'
        Write-Host '  3  Chipset driver       AMD AM4/AM5 or Intel chipset package'
        Write-Host '  4  Mainboard drivers    ASUS LAN, Wi-Fi, Bluetooth, audio, USB-C'
        Write-Host '  5  Bluetooth fix        ASUS Bluetooth Code 43 recovery only'
        Write-Host '  B  Back'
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
      '6' { & $SetupScript -check; return }
      '7' { & $SetupScript -diagnostics; return }
      '8' { & $SetupScript -guide; return }
      '9' {
        $resumePath = Join-Path $ScriptDir 'windows-setup-resume.json'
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
        & $SetupScript @chosen
        return
      }
      'u' { $chosen = @{appsonly=$true; upgrade=$true} }
      'h' { & $SetupScript -health; return }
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
      'Development'       = @('dev','git','githubcli','pwsh','python','nodejs','buildtools','rust','cmake','ninja','ripgrep','fd','jq','vscode','cursor','aitools','antigravity','claude','opencode','codex','agy','all')
    }
    if ($chosen.driversonly -or $chosen.gpuonly -or $chosen.chipsetonly -or $chosen.boardonly -or $chosen.bluetoothonly) {
      $sections = [ordered]@{
        'Driver Options' = @('nogpu','nochipset','noboard','noapps')
      }
    } elseif ($chosen.appsonly) {
      # A saved apps-only plan may have implicit gaming apps. Make them explicit
      # so toggling the last app off cannot silently restore the whole group.
      if (-not $chosen.nogaming -and -not $chosen.upgrade) {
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
      $selCount = @($leafKeys | Where-Object { $on[$_] }).Count
      $modeLabel = if ($chosen.upgrade) { 'Upgrade already-installed apps only (-upgrade; leave all unchecked to check every app)' }
        elseif ($chosen.driversonly -or $chosen.gpuonly -or $chosen.chipsetonly -or $chosen.boardonly -or $chosen.bluetoothonly) { 'Driver maintenance only (no Windows Update or apps)' }
        elseif ($chosen.appsonly) { 'Apps only (no Windows Update or driver changes)' }
        else { 'Full setup (Windows Update, drivers + selected apps)' }
      Write-Host ''
      Write-Host '------------------------------------------------------------------------' -ForegroundColor DarkGray
      Write-Host "Profile: $menuProfile   Selected: $selCount   [x] included   [ ] skipped   (*) group" -ForegroundColor White
      Write-Host "Scope: $modeLabel" -ForegroundColor DarkGray
      if ($chosen.appsonly -and -not $chosen.upgrade -and $selCount -eq 0) {
        Write-Host 'Tip: Enter numbers below to pick apps (e.g. 2 5 or 14-18), then P or R.' -ForegroundColor Yellow
      }
      $idx = 0
      foreach ($secName in $sections.Keys) {
        Write-Host "`n $secName" -ForegroundColor Cyan
        $col = 0
        foreach ($key in $sections[$secName]) {
          $idx++
          $checked = if ($key -in $appKeys) { $on[$key] -or ($key -eq 'all' -and $chosen.all -and -not $chosen.noapps) } else { [bool]$chosen[$key] }
          $mark = if ($checked) { 'x' } else { ' ' }
          $label = Get-MenuItemLabel $key
          $fg = if ($checked) { 'Green' } elseif ($label.StartsWith('*')) { 'Yellow' } else { 'Gray' }
          Write-Host (' {0,2} [{1}] {2,-12} {3,-18}' -f $idx,$mark,$key,$label) -ForegroundColor $fg -NoNewline
          $col++
          if ($col % 2 -eq 0) { Write-Host }
        }
        if ($col % 2 -ne 0) { Write-Host }
      }
      Write-Host ''
      Write-Host '------------------------------------------------------------------------' -ForegroundColor DarkGray
      Write-Host ' Actions:' -ForegroundColor White
      Write-Host '   [R] Run setup     [P] Preview plan   [C] Check system   [S] Save profile'
      Write-Host '   [D] Diagnostics   [B] Back to menu   [Q] Exit'
      $reply = Read-Host 'Toggle numbers (e.g. 2 5 or 14-18) or action'
      if ($reply -eq 'q' -or -not $reply) { return }
      if ($reply -eq 'b') { break }
      if ($reply -in 'p','c','d','s','r') {
        try {
          $options = Resolve-SetupOptions '' '' @($chosen.Keys)
          $null = Resolve-SetupScope $options
        } catch { Write-Host $_.Exception.Message; continue }
      }
      if ($reply -eq 'p') { & $SetupScript -preview @chosen; Invoke-MenuPause; continue }
      if ($reply -eq 'c') { & $SetupScript -check @chosen; Invoke-MenuPause; continue }
      if ($reply -eq 'd') {
        try { Save-SetupDiagnostics $menuProfile $options }
        catch { Write-Host $_.Exception.Message }
        Invoke-MenuPause
        continue
      }
      if ($reply -eq 's') {
        try { Export-SetupConfig (Read-Host 'New filename e.g. my-pc.json') $options }
        catch { Write-Host $_.Exception.Message }
        Invoke-MenuPause
        continue
      }
      if ($reply -eq 'r') {
        Write-Host ''
        Write-Host '------------------------------------------------------------------------' -ForegroundColor DarkGray
        Write-Host "Ready to run setup: $options"
        $planNow = Resolve-SetupScope $options
        Get-PlanSummary $options $planNow | ForEach-Object { Write-Host $_ }
        $confirm = Read-Host 'Proceed with setup? [y/N]'
        if ($confirm -ne 'y') {
          Write-Host 'Cancelled. Returning to selection menu.'
          continue
        }
        & $SetupScript @chosen; return
      }
      foreach ($token in (($reply -replace ',', ' ') -split '\s+' | Where-Object { $_ })) {
        $indices = @()
        if ($token -match '^([1-9]\d?)-([1-9]\d?)$') {
          $s = [int]$Matches[1]; $e = [int]$Matches[2]
          if ($s -le $e -and $e -le $list.Count) { $indices = $s..$e }
          else { Write-Host 'Choose a listed number, range (e.g. 5-7), or action.'; continue }
        } elseif ($token -match '^[1-9]\d?$' -and [int]$token -le $list.Count) {
          $indices = @([int]$token)
        } else {
          Write-Host 'Choose a listed number, range (e.g. 5-7), or action.'
          continue
        }
        foreach ($num in $indices) {
          $key = $list[$num - 1]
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
