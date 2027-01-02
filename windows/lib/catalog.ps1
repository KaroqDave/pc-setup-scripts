# Windows setup logging helpers, app catalog and WinGet queries.
# Dot-sourced by windows-setup.ps1 (Windows PowerShell 5.1 compatible).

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
  @{ Group = 'dev';    Name = 'Antigravity';        Pick = 'antigravity'; Id = 'Google.Antigravity' }
  @{ Group = 'dev';    Name = 'Claude Code';        Pick = 'claude'; Id = 'Anthropic.ClaudeCode' }
  @{ Group = 'dev';    Name = 'OpenCode';           Pick = 'opencode'; Id = 'Anomaly.OpenCode' }
  @{ Group = 'dev';    Name = 'Codex CLI';          Pick = 'codex'; Id = 'OpenAI.Codex' }
  @{ Group = 'dev';    Name = 'Antigravity CLI';    Pick = 'agy'; Id = 'Google.AntigravityCLI' }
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
  'Microsoft.VisualStudioCode', 'Anysphere.Cursor', 'Google.Antigravity',
  'Google.AntigravityCLI', 'Anthropic.ClaudeCode',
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

