# Run the shipping front end against simulated inventory. Remove all apply code.
$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
$null = [IO.Directory]::CreateDirectory($root)
$source = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '../windows/windows-setup.ps1'))
$libSourceDir = Join-Path $PSScriptRoot '../windows/lib'
Copy-Item -LiteralPath $libSourceDir -Destination (Join-Path $root 'lib') -Recurse
$testScript = Join-Path $root 'setup.ps1'
function Expect($condition, $why) { if (-not $condition) { throw $why } }
function Reject([scriptblock]$action) {
    try { & $action } catch { return }
    throw "Expected rejection of $action"
}
function Get-CimInstance { }
function Read-Host { $answers.Dequeue() }
function Start-Process { throw 'Unexpected elevation or installer' }
$fixture = @'
function Get-Board { @{Maker='ASUS'; Model='X870'} }
function Get-Cpu { @{Name='9950X3D'; Manufacturer='AuthenticAMD'} }
function Get-Gpus { @() }
function Get-Reg { }
function Get-BoardSupportUrl { 'test' }
function Test-RebootPending { $false }
function Get-TpmState { 'unknown' }
function Get-SecureBootState { 'unknown' }
function Get-RamInfo { '64GB' }
function Get-ActivePlan { 'test' }
function Test-Winget { $true }
function Test-App($app) { $app.Id -eq 'VideoLAN.VLC' }
function Test-AppUpdate { $true }
function Get-AsusPackages { @() }
function Get-WindowsUpdates { throw 'offline' }
function Get-AmdChipsetLatest {}
function Get-AmdChipsetInstalled {}
function Get-Service {}
function Get-AppxPackage {}
function Get-CorsairAura {}
function Test-Magician { $false }
function Get-PhysicalDisk {
    [pscustomobject]@{ FriendlyName='WD_BLACK SN850X 2TB'; HealthStatus='Healthy' }
}
function Get-StorageReliabilityCounter {
    [pscustomobject]@{ Temperature=39 }
}
function Get-WinEvent { @{ProviderName='Display'} }
function Get-ItemProperty {}
function Get-UpdateHistorySearcher { throw 'history unavailable' }
function Write-GuideFile { throw 'Unexpected write' }
'@
try {
    $text = $source.Substring(0,$source.IndexOf('# --- Apply '))
    $text = $text.Replace('# --- Modes without changes', $fixture + "`n# --- Modes without changes")
    $text = $text.Replace('function Test-Admin {', "function Test-Admin { throw 'Unexpected admin request'")
    [IO.File]::WriteAllText($testScript, $text + "`nthrow 'Preview fell through'")
    $nv = (& $testScript -preview -appsonly -nvidiaapp 6>&1 | Out-String)
    Expect ($nv -match 'NVIDIA App skipped' -and $nv -notmatch 'INSTALL +Steam') $nv
    $apps = (& $testScript -preview -appsonly -discord -obs -vlc 6>&1 | Out-String)
    Expect ($apps -match 'INSTALL +Discord' -and $apps -match 'INSTALL +OBS Studio' -and $apps -match 'UPDATE +VLC') $apps
    Expect ($apps -notmatch 'Steam|Battle.net|Afterburner|Installing') 'Unexpected apps'
    $upg = (& $testScript -preview -upgrade 6>&1 | Out-String)
    Expect ($upg -match 'UPDATE +VLC' -and $upg -match 'skipped by -upgrade' -and $upg -notmatch 'INSTALL +(Steam|Discord|OBS Studio)') $upg
    Reject { & $testScript -preview -upgrade -driversonly }
    $result = (& $testScript -preview -profile gaming -armoury -lghub -hwinfo -magician -firefox -tweaks 6>&1 | Out-String)
    foreach ($label in 'Steam','Visual C\+\+','Logitech G HUB','Samsung Magician','Firefox','HWiNFO','Armoury Crate','offline','CHANGE +Mouse') {
        Expect ($result -match $label) "Missing $label in $result"
    }
    Expect ($result -notmatch 'Battle.net|Epic Games|EA app|7-Zip|GitHub CLI|Hardware clock in UTC|Afterburner') 'Unexpected profile selection'
    $minimal = (& $testScript -preview -profile minimal 6>&1 | Out-String)
    Expect ($minimal -notmatch 'Steam|Battle.net|VLC|Armoury Crate|GitHub CLI|WinGet') $minimal
    $small = (& $testScript -preview -profile gaming -nogaming -epic 6>&1 | Out-String)
    Expect ($small -match 'Epic Games' -and $small -notmatch 'Steam|Battle.net|Visual C\+\+') $small
    $status = (& $testScript -health 6>&1 | Out-String)
    Expect ($status -match 'Display recovery events in 7 days: 1' -and $status -match 'history unverified' -and $status -match 'WD_BLACK SN850X 2TB Healthy, 39 C') $status
    $answers = [Collections.Queue]::new()
    function MenuChoice($screen,$key) {
        $m = [regex]::Match($screen, "(\d+) \[[ x]\] $key\s")
        Expect $m.Success "Missing menu entry $key"
        $m.Groups[1].Value
    }
    function MenuRun($entries) {
        foreach ($answer in $entries) { $answers.Enqueue($answer) }
        & $testScript -menu 6>&1 | Out-String
    }
    $start = MenuRun @('5','q')
    $menuEdge = MenuRun @('9','z','2','invalid','4','2','p','r','n','q')
    Expect ($menuEdge -match 'No interrupted setup found' -and $menuEdge -match 'Choose a listed option' -and $menuEdge -match 'Unknown profile' -and $menuEdge -match 'No graphics card found' -and $menuEdge -match 'Ready to run setup: -gpuonly' -and $menuEdge -match 'Cancelled\. Returning to selection menu') $menuEdge
    $upgMenu = MenuRun @('u','p','q')
    Expect ($upgMenu -match 'UPDATE +VLC' -and $upgMenu -notmatch 'INSTALL +Steam') $upgMenu
    # Numbered profile picker (2 -> 3 developer) and range toggle (discord..vlc).
    $numProf = MenuRun @('2','3','q')
    Expect ($numProf -match 'Profile: developer' -and $numProf -match 'Antigravity App') $numProf
    $rangeArg = "$(MenuChoice $start 'discord')-$(MenuChoice $start 'vlc')"
    $rangeMenu = MenuRun @('5',$rangeArg,'p','q')
    Expect ($rangeMenu -match 'INSTALL +Discord' -and $rangeMenu -match 'INSTALL +OBS Studio' -and $rangeMenu -match 'UPDATE +VLC') $rangeMenu
    $allIndex = MenuChoice $start 'all'
    $allMenu = MenuRun @('5',$allIndex,'p','q')
    foreach ($key in 'dev','gaming','riot','other','tuning','buildtools','codex','nodejs') {
        Expect ($allMenu -match "\[x\] $key\s") "Inherited choice missing for $key"
    }
    $drop = @('dev','riot','afterburner' | ForEach-Object { MenuChoice $start $_ }) -join ' '
    $subset = MenuRun @('5',$allIndex,$drop,'p','q')
    Expect ($subset -notmatch 'INSTALL +(Git|C\+\+|Valorant|MSI Afterburner)' -and $subset -match 'INSTALL +CPU-Z') $subset
    $emptyGroup = @('gaming','steam','runtimes' | ForEach-Object { MenuChoice $start $_ }) -join ' '
    $empty = MenuRun @('5',$emptyGroup,'p','q')
    Expect ($empty -match 'Choose at least one app') $empty
    Reject { & $testScript -preview -appsonly -gaming -nosteam -noruntimes }
    Reject { & $testScript -preview -appsonly -aitools -noantigravity -noclaude -noopencode -nocodex -noagy }
    Reject { & $testScript -preview -python -nopython }
    Reject { & $testScript -preview -gaming -nogaming }
    Reject { & $testScript -preview -dev -nodev }
    $single = (& $testScript -preview -appsonly -git -nodejs -python -antigravity -codex -agy -rust -gpuz 6>&1 | Out-String)
    foreach ($name in 'Git','Python','Node.js','Antigravity','Codex CLI','Antigravity CLI','Rust','GPU-Z') {
        Expect ($single -match "INSTALL +$name") $single
    }
    Expect ($single -match 'Plan: INSTALL 8' -and $single -notmatch 'GitHub CLI|Afterburner|Claude Code|C\+\+') $single
    $build = (& $testScript -preview -appsonly -buildtools 6>&1 | Out-String)
    Expect ($build -match '7 GiB' -and $build -match 'INSTALL +C\+\+') $build
    $check = (& $testScript -check -appsonly -git 6>&1 | Out-String)
    Expect ($LASTEXITCODE -eq 1 -and $check -match 'Next steps' -and $check -match 'Rerun the same selection') $check

    foreach ($answer in '1','p','q') { $answers.Enqueue($answer) }
    $menu = (& $testScript -menu 6>&1 | Out-String)
    Expect ($menu -match 'Preview of setup .*?-gaming' -and -not $answers.Count) 'Menu did not preview gaming'
    Expect ($menu -match 'INSTALL +Steam' -and $menu -notmatch 'INSTALL +(Battle.net|Epic Games|7-Zip)') 'Menu gaming included bloat'
    Expect (@(Get-ChildItem -LiteralPath $root -Force).Count -eq 2) 'Preview created files'
    # Load a real 1.8 export, preserve its exclusions and override one child.
    Copy-Item (Join-Path $PSScriptRoot 'fixtures/windows-v1.8.0.json') (Join-Path $root 'old.json')
    $old = (& $testScript -preview -config old.json 6>&1 | Out-String)
    Expect ($old -match 'INSTALL +Python' -and $old -notmatch 'INSTALL +(Cursor|Claude Code|Codex CLI)') $old
    [IO.File]::WriteAllText((Join-Path $root 'unrelated.json'),'{}')
    [IO.File]::WriteAllText((Join-Path $root 'windows-setup-resume.json'),'{"profile":"gaming"}')
    $edit = MenuRun @('m','1','r','unrelated.json','1','r','saved.json','1','e',(MenuChoice $start 'codex'),'p','s','edited.json','q')
    Expect ($edit -match 'INSTALL +Codex CLI' -and $edit -notmatch 'INSTALL +Claude Code|windows-setup-resume.json') $edit
    $again = (& $testScript -preview -config edited.json 6>&1 | Out-String)
    Expect ($again -match 'INSTALL +Codex CLI' -and $again -notmatch 'INSTALL +(Cursor|Claude Code)') $again
    $null = MenuRun @('m','1','d','wrong','1','d','edited.json','b','q')
    Expect (-not (Test-Path (Join-Path $root 'edited.json'))) 'Profile was not deleted'
    Expect (Test-Path (Join-Path $root 'saved.json')) 'Renamed profile was lost'
    Expect ([IO.File]::ReadAllText((Join-Path $root 'unrelated.json')) -eq '{}') 'Unrelated file changed'
    Expect (Test-Path (Join-Path $root 'windows-setup-resume.json')) 'Resume file changed'
    $answers.Clear()
    # Removing a saved selection must never turn on unrelated base apps.
    foreach ($key in 'codex','steam') {
        $params = @{appsonly=$true; exportconfig="$key.json"}
        $params[$key] = $true
        & $testScript @params
        $override = @{preview=$true; config="$key.json"}
        $override["no$key"] = $true
        Reject { & $testScript @override }
        $override.firefox = $true
        $replaced = (& $testScript @override 6>&1 | Out-String)
        Expect ($replaced -match 'INSTALL +Mozilla Firefox' -and $replaced -notmatch 'INSTALL +(Steam|Battle.net|Codex CLI)') $replaced
    }
    Reject { & $testScript -preview -appsonly -nopython }
    $baseOnly = (& $testScript -preview -appsonly -nosteam 6>&1 | Out-String)
    Expect ($baseOnly -match 'INSTALL +Visual C\+\+' -and $baseOnly -notmatch 'INSTALL +(Steam|Battle.net)') $baseOnly
    $legacy = Join-Path $root 'my-pc.json'
    [IO.File]::WriteAllText($legacy,'{"profile":"minimal","options":["notweaks"]}')
    $screen = MenuRun @('2','custom','q')
    $enabled = MenuRun @('2','custom',(MenuChoice $screen 'tweaks'),'p','q')
    Expect ($enabled -match 'CHANGE +Mouse' -and $enabled -match 'Settings: gaming') $enabled
    $enabled = (& $testScript -preview -profile custom -tweaks 6>&1 | Out-String)
    Expect ($enabled -match 'CHANGE +Mouse') $enabled
    [IO.File]::Delete($legacy)
    # Allow guide writes only in the isolated test folder.
    $guideScript = $text.Replace("function Write-GuideFile { throw 'Unexpected write' }", '')
    [IO.File]::WriteAllText($testScript, $guideScript)
    $null = & $testScript -guide -appsonly -python 6>&1
    $guide = [IO.File]::ReadAllText((Join-Path $root 'windows-setup-guide.txt'))
    Expect ($guide -match 'Selected apps: python' -and $guide -match 'run python --version' -and
        $guide -notmatch 'Launch Steam once' -and $guide -match 'Next steps') 'Guide did not reflect the plan'
    [IO.File]::WriteAllText($testScript, $text)
    foreach ($answer in '2','developer','q') { $answers.Enqueue($answer) }
    $menu = (& $testScript -menu 6>&1 | Out-String)
    Expect ($menu -match '(\d+) \[x\] cursor\s') 'Menu missed inherited Cursor selection'
    $cursorIndex = [regex]::Match($menu, '(\d+) \[x\] cursor\s').Groups[1].Value
    foreach ($answer in '2','developer',$cursorIndex,'p','s','menu.json','q') { $answers.Enqueue($answer) }
    $menu = (& $testScript -menu 6>&1 | Out-String)
    Expect ($menu -match 'INSTALL +VS Code' -and $menu -notmatch 'INSTALL +Cursor') $menu
    $menuSaved = (& $testScript -preview -config menu.json 6>&1 | Out-String)
    Expect ($menuSaved -match '-nocursor' -and $menuSaved -notmatch 'INSTALL +Cursor') $menuSaved
    foreach ($answer in '5','p','q') { $answers.Enqueue($answer) }
    $empty = (& $testScript -menu 6>&1 | Out-String)
    Expect ($empty -match 'Choose at least one app' -and $empty -cnotmatch 'INSTALL') $empty
    & $testScript -exportconfig my-pc.json -profile gaming -tweaks -armoury -firefox
    $first = (& $testScript -preview -profile custom 6>&1 | Out-String)
    $second = (& $testScript -preview -profile gaming -tweaks -armoury -firefox 6>&1 | Out-String)
    Expect ($first -eq $second) 'Saved options do not reproduce the original preview'
    foreach ($preset in 'minimal','gaming','developer','workstation','default') {
        $file = "$preset.json"
        & $testScript -exportconfig $file -profile $preset
        $direct = (& $testScript -preview -profile $preset 6>&1 | Out-String)
        $saved = (& $testScript -preview -config $file 6>&1 | Out-String)
        Expect ($saved -eq $direct) "Export changed the $preset preview"
    }
    Reject { & $testScript -exportconfig my-pc.json }
    Reject { & $testScript -exportconfig windows-setup-resume.json }
    Reject { & $testScript -preview -config ../outside.json }
    Reject { & $testScript -preview -guide }
    Reject { & $testScript -preview -undotweaks }
    Reject { & $testScript -preview -gpuonly -nogpu }
    Reject { & $testScript -preview -boardonly -chipsetonly }
    Reject { & $testScript -preview -bluetoothonly -appsonly }
    Reject { & $testScript -preview -profile invalid }
    Reject { & $testScript -preview -cursor -nocursor }
    $path = Join-Path $root 'my-pc.json'
    foreach ($bad in '{','{}','{"profile":"gaming","profile":"developer"}','{"options":["resume"]}',
        '{"options":["-dev"]}','{"applications":{"firefox":"true"}}','{"drivers":{"command":true}}',
        '{"options":["firefox -dev"]}','{"config":"other"}','{"password":"secret"}') {
        [IO.File]::WriteAllText($path,$bad)
        Reject { & $testScript -preview -profile custom }
    }
    [IO.File]::WriteAllText($path,'{"profile":"gaming","windowsUpdate":false,"drivers":{"graphics":false,"motherboard":false},"applications":{"firefox":true,"chrome":false,"corsairAura":false,"steam":false},"gamingTweaks":true,"development":false,"dualBoot":false}')
    $custom = (& $testScript -preview -config .\my-pc.json -chrome 6>&1 | Out-String)
    Expect ($custom -match '-noaura' -and $custom -match '-nogpu' -and $custom -match 'Google Chrome' -and
        $custom -match 'Firefox' -and $custom -notmatch 'INSTALL +Steam|GitHub CLI|offline') $custom
    [IO.File]::WriteAllText($path,'{"profile":"developer","applications":{"vscode":false,"cursor":false,"aiTools":false}}')
    $limited = (& $testScript -preview -profile custom 6>&1 | Out-String)
    Expect ($limited -match 'INSTALL +GitHub CLI' -and $limited -notmatch 'INSTALL +(VS Code|Cursor|Antigravity|Antigravity CLI|Codex CLI|Claude Code|OpenCode)') $limited
    & $testScript -exportconfig limited.json -profile custom
    Expect ((& $testScript -preview -config limited.json 6>&1 | Out-String) -eq $limited) 'Lost exclusions on export'
    $override = (& $testScript -preview -config limited.json -cursor 6>&1 | Out-String)
    Expect ($override -match 'INSTALL +Cursor' -and $override -notmatch 'INSTALL +VS Code') $override
    [IO.File]::WriteAllText($path,'{"profile":"default","applications":{"steam":false}}')
    $base = (& $testScript -preview -profile custom 6>&1 | Out-String)
    Expect ($base -match 'INSTALL +Visual C\+\+' -and $base -notmatch 'INSTALL +(Steam|7-Zip|Battle.net)') $base
    [IO.File]::WriteAllText($path,'{"profile":"default","options":["all"],"applications":{"steam":false,"obs":false,"hwinfo":false}}')
    $groups = (& $testScript -preview -profile custom 6>&1 | Out-String)
    Expect ($groups -match 'INSTALL +CPU-Z' -and $groups -notmatch 'INSTALL +(Steam|OBS Studio|HWiNFO)') $groups
    $result = (& $testScript -preview -appsonly -ea -vscode -cursor -aitools 6>&1 | Out-String)
    Expect ($result -match 'EA app' -and $result -match 'VS Code' -and $result -match 'Antigravity' -and $result -match 'Antigravity CLI' -and $result -match 'Codex CLI' -and $result -notmatch 'GitHub CLI') $result
    foreach ($flag in 'chipsetonly','gpuonly','boardonly','bluetoothonly') {
        $params = @{preview=$true}
        $params[$flag] = $true
        $result = (& $testScript @params 6>&1 | Out-String)
        Expect (($result -match 'AMD chipset driver') -eq ($flag -eq 'chipsetonly')) $result
        Expect (($result -match 'ASUS mainboard drivers') -eq ($flag -in 'boardonly','bluetoothonly')) $result
        Expect (($result -match 'No graphics card found') -eq ($flag -eq 'gpuonly')) $result
        Expect ($result -notmatch 'Steam|offline') $result
    }

    $gpuCheck = (& $testScript -check -gpuonly 6>&1 | Out-String)
    Expect ($LASTEXITCODE -eq 1 -and $gpuCheck -match 'check +No graphics card') $gpuCheck
    $intelFixture = $text.Replace('function Get-Gpus { @() }', @'
function Get-Gpus {
    @([pscustomobject]@{ Vendor='Intel'; Name='Intel(R) Arc(TM) B580 Graphics'; Id='PCI\VEN_8086&DEV_E20B'; DriverVersion='32.0.101.6651'; Problem=0; HasDriver=$true; Hz=144; Width=2560; Height=1440 })
}
function Get-CimInstance($ClassName, $Filter) {
    if ($ClassName -eq 'Win32_PnPSignedDriver') {
        @([pscustomobject]@{ DeviceID='PCI\VEN_8086&DEV_E20B'; DriverProviderName='Intel Corporation'; DriverVersion='32.0.101.6651'; IsSigned=$true })
    }
}
'@)
    [IO.File]::WriteAllText($testScript, $intelFixture)
    $intelHealth = (& $testScript -health 6>&1 | Out-String)
    Expect ($intelHealth -match 'Intel GPU: Intel\(R\) Arc\(TM\) B580 Graphics, driver 32\.0\.101\.6651, 2560x1440 @ 144 Hz') $intelHealth
    $intelCheck = (& $testScript -check -gpuonly 6>&1 | Out-String)
    Expect ($intelCheck -match 'OK +Intel graphics - Intel\(R\) Arc\(TM\) B580 Graphics .*signed Intel driver loaded') $intelCheck
    [IO.File]::WriteAllText($testScript, $text.Replace("Maker='ASUS'", "Maker='MSI'"))
    $boardCheck = (& $testScript -check -boardonly 6>&1 | Out-String)
    Expect ($LASTEXITCODE -eq 1 -and $boardCheck -match 'check +Mainboard drivers') $boardCheck

    $boardFixture = $text.Replace('function Get-AsusPackages { @() }', 'function Get-AsusPackages { @(1) }')
    $boardFixture = $boardFixture.Replace('# --- Modes without changes', @'
function Get-AsusStatus { @{Status='ok'; Have='1.0'; Package=@{Category='LAN'; Short='fixture'}} }
# --- Modes without changes
'@)
    [IO.File]::WriteAllText($testScript, $boardFixture.Replace("Status='ok'", "Status='notpc'"))
    $unmatched = (& $testScript -check -boardonly 6>&1 | Out-String)
    Expect ($LASTEXITCODE -eq 1 -and $unmatched -match 'No matching mainboard') $unmatched
    # Finish with the success case so the Actions shell sees its exit code.
    [IO.File]::WriteAllText($testScript, $boardFixture)
    $verified = (& $testScript -check -boardonly 6>&1 | Out-String)
    Expect ($LASTEXITCODE -eq 0 -and $verified -match 'OK +ASUS LAN') $verified

    $astFiles = @((Resolve-Path (Join-Path $PSScriptRoot '../windows/windows-setup.ps1')).Path) +
        @(Get-ChildItem (Join-Path $PSScriptRoot '../windows/lib/*.ps1') | Sort-Object Name | ForEach-Object { $_.FullName })
    foreach ($af in $astFiles) {
        $ast = [Management.Automation.Language.Parser]::ParseFile($af,[ref]$null,[ref]$null)
        foreach ($fn in $ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]},$true)) {
            if ($fn.Name -in 'Get-GamingSettings','Invoke-GamingSettings','Confirm-RadeonBranch','Get-AsusStatus','Get-AsusPending') {
                . ([scriptblock]::Create($fn.Extent.Text))
            }
        }
    }
    function Get-AsusPackages {
        foreach ($kind in 'LAN','Bluetooth','Wireless') {
            @{Category=$kind; File=$kind; Sha256=('a'*64)}
        }
    }
    function ConvertTo-Version {}
    function Get-AsusState { @{} }
    $bluetoothonly = $true
    Expect ((@(Get-AsusPending).Category -join ',') -eq 'Bluetooth') 'Bluetooth selector leaked'
    function Warn {}
    $answers.Enqueue('no')
    $answers.Enqueue('YES')
    $answers.Enqueue('no')
    $display=@{Device=@{Id='GPU'};Version='1.0'}
    $offer=@{Version='2.1'}
    Expect (-not (Confirm-RadeonBranch $display $offer)) 'Unknown driver accepted silently'
    Expect (Confirm-RadeonBranch $display $offer) 'User confirmation lost'
    Expect (Confirm-RadeonBranch $display $offer) 'Duplicate prompt on same adapter'
    $display.Version='1.1'
    Expect (-not (Confirm-RadeonBranch $display $offer)) 'Approval reused on different version'

    function Test-DesktopOwner { $true }
    function Test-X3D { $true }
    function Add-RunAction {}
    function Info {}
    function Skip {}
    function Get-GamingValue($spec) { $values[$spec.Name] }
    function New-ItemProperty($Name,$Value) { $values[$Name] = $Value }
    function Remove-ItemProperty($Name) { $values.Remove($Name) }
    function powercfg($command,$id) { $values.PowerPlan=$id; $script:LASTEXITCODE=0 }
    $ResumeOwner='test'
    $RegGameBar=$RegDvr1=$RegDvr2=$RegPower=$RegMouse=$root
    $BalancedPlan=[guid]::NewGuid().ToString()
    $plan=[guid]::NewGuid().ToString()
    $BackupDir=Join-Path $root 'backups'
    $BackupFile=Join-Path $BackupDir 'gaming-settings.json'
    $values=@{PowerPlan=$plan;MouseSpeed='1';MouseThreshold1='6';AutoGameModeEnabled=0}
    Invoke-GamingSettings
    Expect ($values.PowerPlan -eq $BalancedPlan -and $values.MouseSpeed -eq '0') 'Settings not applied'
    Invoke-GamingSettings
    $values.MouseSpeed='2'
    $answers.Enqueue('n')
    Reject { Invoke-GamingSettings -Undo }
    Expect ($values.MouseSpeed -eq '2' -and [IO.File]::Exists($BackupFile)) 'Manual edit lost'
    $answers.Enqueue('YES')
    Invoke-GamingSettings -Undo
    Expect ($values.PowerPlan -eq $plan -and $values.MouseSpeed -eq '1' -and $values.Count -eq 4) 'Original values not restored'
    Expect (-not [IO.File]::Exists($BackupFile)) 'Stale backup'
    Write-Host 'Windows selection, preview, AMD confirmation and rollback tests passed'
} finally {
    Remove-Item -Recurse -Force -LiteralPath $root
}
