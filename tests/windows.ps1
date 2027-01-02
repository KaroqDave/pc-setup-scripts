# Load only the functions under test. Never invoke setup on a runner.
$ErrorActionPreference = 'Stop'
$file = Join-Path $PSScriptRoot '../windows/windows-setup.ps1'
$files = @((Resolve-Path $file).Path) +
    @(Get-ChildItem (Join-Path $PSScriptRoot '../windows/lib/*.ps1') | Sort-Object Name | ForEach-Object { $_.FullName })
$asts = @(foreach ($f in $files) {
    $errors = $null
    $parsed = [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$errors)
    if ($errors) { throw ($errors -join "`n") }
    $parsed
})
$ast = $asts[0]
$names = 'Assert-DriverReady','Start-InstallRecord','Test-InstallRecord','Finish-InstallRecord',
    'Complete-VendorInstall','Get-CheckCommand','Add-RunAction','Get-RunSummary','Test-StorageBudget','Get-LocalConfigPath','Read-SetupConfig','Get-AppParents','Get-SingleApps','Get-AppSelection','Get-SetupSwitches','Resolve-SetupOptions','Resolve-SetupScope','Invoke-Preflight','Invoke-VendorRequest','Get-NvidiaExtractor','Save-InstallAttempt','Get-ResumeArguments',
    'Read-NvidiaSmi','Get-ReBarState','Get-NvidiaCard','Get-NvidiaInstalled','Get-GeForceModel','Get-NvidiaLatest','Install-NvidiaDriver',
    'Install-NvidiaApp','Get-NvidiaAppDownload','Get-NvidiaAppVersion',
    'Get-WingetResult','Request-WingetRestart','Test-ExcludedDriver','Test-RadeonInstall',
    'Get-BluetoothTarget','Get-BluetoothIds','Get-BluetoothProvider','Test-BluetoothBinding','Reset-GraphicsPreferences',
    'Test-BluetoothTarget','Get-BluetoothInf','Confirm-BluetoothRecovery','Invoke-BluetoothRecovery',
    'Test-ResumeAccount','Get-AsusPackages','Get-DeviceInventory','Select-DeviceIds', 'Get-AsusState', 'Save-AsusMetadata', 'ConvertTo-Version',
    'Get-DriverStatus', 'Get-AsusStatus', 'Get-AsusPending', 'Test-AsusOverlap', 'Find-Devices', 'Test-WingetList',
    'Test-App', 'Test-AppUpdate', 'Get-SetupExitCode', 'Install-App', 'Test-DesktopOwner',
    'Get-SelectedApps', 'Install-SelectedApps', 'Test-Magician', 'Install-Magician',
    'Get-CorsairAura', 'Test-CorsairMemory', 'Install-CorsairAura',
    'Find-AmdLink','Get-AmdGpuPage','Get-AmdChipsetPage','Get-AmdSoftwareLatest','Get-AmdSoftwareInstalled','Test-AmdSoftware',
    'Invoke-RadeonSetup','Wait-AmdVerification','Get-Gpus', 'Get-AmdRole', 'Get-AmdDisplays', 'Test-AmdSetupNeeded', 'Get-BiosChecklist',
    'New-UpdateProgress', 'Get-UpdateBatch', 'Select-WindowsUpdates', 'Invoke-UpdateRounds', 'Get-ResumeTaskName',
    'Wait-UpdateIdle', 'Get-ResumeTask', 'Test-ResumeReady', 'Save-UpdateProgress',
    'Get-GraphicsPreference','Test-SkipDisplayUpdate','Get-MainGpuVendor','Test-AmdCompletion','Complete-AmdStage',
    'Invoke-AmdInstaller','Test-DriverInstallerBusy','Wait-DriverInstaller','Clear-RunDownloads','Get-WuPendingCached','Install-UpdateBatch',
    'Register-UpdateResume', 'Read-UpdateProgress', 'Remove-UpdateResume', 'Request-UpdateRestart'
foreach ($parsedAst in $asts) {
    foreach ($fn in $parsedAst.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]}, $true)) {
        if ($names -contains $fn.Name) { . ([scriptblock]::Create($fn.Extent.Text)) }
    }
}

function Assert-Equal($actual, $expected) {
    if ($actual -ne $expected) { throw "Expected $expected, got $actual (line $($MyInvocation.ScriptLineNumber))" }
}

function Test-GraphicsReset {
    $tweaksBlock = $ast.FindAll({param($n)
        $n -is [System.Management.Automation.Language.IfStatementAst] -and
        $n.Extent.Text.StartsWith('if ($DoTweaks) {') -and $n.Extent.Text.Contains("Step 'Gaming settings'")
    }, $true)
    Assert-Equal $tweaksBlock.Count 1
    Assert-Equal ($tweaksBlock[0].Extent.Text -match 'RegGfx|RegDxUser|HwSchMode|DirectXUserGlobalSettings|Reset-GraphicsPreferences') $false
    $fixture = @{ Hags=2; User='VRROptimizeEnable=1;Other=3;SwapEffectUpgradeEnable=0;'; Writes=0 }
    function Test-DesktopOwner { $owner }
    function Get-Reg($path,$name) {
        if ($name -eq 'HwSchMode') { return $fixture.Hags }
        return $fixture.User
    }
    function Info {}
    function Remove-ItemProperty($Name) {
        if ($Name -eq 'HwSchMode') { $fixture.Hags=$null } else { $fixture.User=$null }
        $fixture.Writes++
    }
    function Set-ItemProperty($Name,$Value) {
        Assert-Equal $Name 'DirectXUserGlobalSettings'
        $fixture.User=$Value
        $fixture.Writes++
    }
    $owner=$false
    Assert-Throws { Reset-GraphicsPreferences } '*administrator*'
    Assert-Equal $fixture.Writes 0
    $owner=$true
    Reset-GraphicsPreferences
    Assert-Equal $fixture.Hags $null
    Assert-Equal $fixture.User 'Other=3;SwapEffectUpgradeEnable=0;'
    $fixture.Hags=1
    Reset-GraphicsPreferences
    Assert-Equal $fixture.Writes 2
    $fixture.User='SwapEffectUpgradeEnable=1;VRROptimizeEnable=1;'
    Reset-GraphicsPreferences
    Assert-Equal $fixture.Hags 1
    Assert-Equal $fixture.User $null
}

function Test-Catalog {
    $AsusSkip = 'VGA'
    $AsusSkipTitle = 'Chipset'
    $script:AsusList = $null
    $script:DevInv = $null
    function Warn($msg) { throw $msg }
    function Get-Board { @{Model='TUF GAMING X870-PLUS WIFI'} }
    function Get-Json($url) {
        if ($url -match 'CheckModel') { return @{Result=@{Obj=@{productId=1}}} }
        $files = foreach ($name in 'RTL 8125','Realtek RTL8125','MT7925/7927','RTL8922AE','Legacy') {
            $new = $name -in 'RTL 8125','MT7925/7927','RTL8922AE'
            @{ Title="$name Driver"; ReleaseDate=$(if ($new) {'2026/01/01'} else {'2024/01/01'})
               DownloadUrl=@{Global="https://example.invalid/$name.zip"}; sha256=$(if ($new) {'A'*64}) }
        }
        @{Result=@{Obj=@(@{Name='Network'; Files=$files})}}
    }
    function Get-AsusState { @{} }
    Assert-Equal @(Get-AsusPackages).Count 4
    Assert-Equal @(Get-AsusPending).Count 3
    Assert-Equal @(Get-AsusPending | Where-Object { -not $_.Sha256 }).Count 0
    function Get-CimInstance($class) {
        if ($class -eq 'Win32_PnPSignedDriver') {
            @{DeviceID='A';DriverVersion='3.0';DriverProviderName='Realtek';IsSigned=$signed}
        } else { @{PNPDeviceID='A';ConfigManagerErrorCode=$code;Name='LAN'} }
    }
    foreach ($code in 10,31,43,28,22,0) {
        $script:DevInv = $null
        $signed = $code -ne 0
        $expected = switch ($code) {28 {'missing'} 22 {'notpc'} default {'problem'}}
        Assert-Equal (Get-DriverStatus @(Get-DeviceInventory) ([version]'2.0')).Status $expected
    }
}
Test-Catalog

function Test-BluetoothRecovery {
    $id = 'USB\VID_13D3&PID_3588&MI_00'
    $other = 'USB\VID_0489&PID_E11E&MI_00'
    $pkg = @{ Category='Bluetooth'; File='bt.zip'; Sha256='A'*64; Version='1.1147.0.610' }
    $want = [version]$pkg.Version
    $radio = @{ PNPDeviceID="$id\123"; HardwareID=@($id); PNPClass='Bluetooth'; Present=$true
        Service='BTHUSB'; Name='Generic Bluetooth Adapter'; ConfigManagerErrorCode=43 }
    $generic = @{ DeviceID=$radio.PNPDeviceID; DriverProviderName='Microsoft'; InfName='bth.inf'
        IsSigned=$true; DriverVersion='10.0.26100.1' }
    $vendor = @{ DeviceID=$radio.PNPDeviceID; DriverProviderName='MediaTek'; InfName='oem1.inf'
        IsSigned=$true; DriverVersion=$pkg.Version }
    $fixture = @{ Driver=$generic; Launches=0; Failures=0; Restarts=0; Checkpoints=0; Trust='Valid'; Exit=0 }
    function Get-CimInstance($class) {
        if ($class -eq 'Win32_PnPSignedDriver') { $fixture.Driver }
        else { $radio; if ($sibling) { $sibling } }
    }
    function Get-AsusPackages { $pkg }
    function Get-AsusState { $cache }
    function Get-FileHash($LiteralPath) {
        if ($fixture.BadInf -and (Split-Path -Leaf $LiteralPath) -eq 'oem1.inf') { return @{ Hash='b'*64 } }
        @{ Hash='a'*64 }
    }
    function Get-AuthenticodeSignature($LiteralPath) {
        Assert-Equal (Split-Path -Leaf $LiteralPath) 'bt.cat'
        @{ Status=$fixture.Trust }
    }
    function Info {}
    function Warn {}
    function Assert-DriverReady {}
    function Fail { $fixture.Failures++ }
    function Start-Sleep {}
    function Register-UpdateResume($progress,[switch]$Checkpoint) {
        Assert-Equal $progress.BluetoothAttempt.Id $radio.PNPDeviceID
        if ($Checkpoint) { $fixture.Checkpoints++ }
    }
    function Request-UpdateRestart { $fixture.Restarts++ }
    function Invoke-Installer($file,$arguments,$workDir,$timeoutSec,[switch]$Driver) {
        Assert-Equal (Split-Path -Leaf $file) 'pnputil.exe'
        Assert-Equal $arguments ('/add-driver "' + $path + '" /install')
        Assert-Equal $Driver.IsPresent $true
        $fixture.Launches++
        Assert-Equal $fixture.Checkpoints $fixture.Launches
        if ($fixture.Fixed) { $fixture.Driver=$vendor; $radio.ConfigManagerErrorCode=0 }
        return $fixture.Exit
    }
    $script:Manual = New-Object System.Collections.Generic.List[string]
    $script:DevInv = $null
    $cache = @{}
    Assert-Equal (Get-AsusStatus -AllCandidates).Status 'unknown'
    $cache[$pkg.Sha256] = @{Ids=@($id); Version=$want}
    Assert-Equal (Get-AsusStatus -AllCandidates).Status 'repair'
    Assert-Equal @(Get-AsusPending).Count 1
    $target = Get-DeviceInventory
    Assert-Equal (Get-DriverStatus @($target) $want).Status 'problem'
    foreach ($change in @(
        @{Problem=10}, @{Problem=22}, @{Problem=0}, @{Present=$false}, @{Class='Net'},
        @{Provider='MediaTek'}, @{Inf='oem1.inf';Service='Other'}, @{Id='PCI\VEN_1002&DEV_7550'}
    )) {
        $copy = $target.PSObject.Copy()
        foreach ($k in $change.Keys) { $copy.$k = $change[$k] }
        Assert-Equal (Test-BluetoothTarget $pkg @($copy)) $false
    }
    Assert-Equal (Test-BluetoothTarget $pkg @($target,$target)) $false
    $noRecord = $target.PSObject.Copy()
    $noRecord.Provider = ''
    $noRecord.Inf = $null
    Assert-Equal (Test-BluetoothTarget $pkg @($noRecord)) $true
    $noRecord.Name = 'Generischer Bluetooth-Adapter'
    Assert-Equal (Test-BluetoothTarget $pkg @($noRecord)) $true
    $noRecord.Inf = 'oem1.inf'
    Assert-Equal (Test-BluetoothTarget $pkg @($noRecord)) $false
    $pkg.Category='Wireless'
    Assert-Equal @(Get-AsusPending).Count 0
    $pkg.Category='Bluetooth'
    $hash=$pkg.Sha256
    $pkg.Sha256=''
    $pkg.HwIds=@($id)
    Assert-Equal @(Get-AsusPending).Count 0
    $pkg.Sha256=$hash

    $root = $env:SystemRoot
    $dir = Join-Path ([IO.Path]::GetTempPath()) ("Bluetooth test " + [guid]::NewGuid())
    $path = Join-Path $dir 'bt.inf'
    $text = @"
[Version]
Class = Bluetooth
Provider = %ProviderName%
ClassGuid = {e0cbf06c-cd8b-4647-bb8a-263b43f0f974}
DriverVer = 06/08/2026,1.1147.0.610
CatalogFile.NTamd64 = bt.cat
[Manufacturer]
%Vendor%=Test,NTamd64.10.0...16299
[Test.NTamd64.10.0...16299]
%Name%=Install, $id
%Other%=Install, $other
[Strings]
ProviderName = "MediaTek Inc."
"@
    try {
        if (-not $root) { $env:SystemRoot=$dir }
        [void][IO.Directory]::CreateDirectory($dir)
        Set-Content -LiteralPath $path -Value $text -Encoding ASCII
        Assert-Equal @(Get-BluetoothInf $dir $target @('USB\VID_13D3&PID_3588') $want).Count 0
        Assert-Equal @(Get-BluetoothInf $dir $target @($id) ([version]'1.0')).Count 0
        foreach ($invalid in @($text.Replace('Bluetooth','MEDIA'), $text.Replace($id,"$id&REV_0001"),
            $text.Replace('%Name%', ';%Name%'), $text.Replace($other,'USB\Class_E0'))) {
            Set-Content -LiteralPath $path -Value $invalid -Encoding ASCII
            Assert-Equal @(Get-BluetoothInf $dir $target @($id) $want).Count 0
        }
        Set-Content -LiteralPath $path -Value $text -Encoding Unicode
        $rev = $target.PSObject.Copy()
        $rev.Hw = @($id.Replace('&MI_00','&REV_0100&MI_00'))
        Assert-Equal @(Get-BluetoothInf $dir $rev @($other) $want).Count 1
        Assert-Equal @(Get-BluetoothInf $dir $rev @($id.Replace('MI_00','MI_01')) $want).Count 0
        Assert-Equal @(Get-BluetoothInf $dir $rev @($id.Replace('&MI_00','&REV_0200&MI_00')) $want).Count 0
        $cache[$hash].Ids = @($other)
        Assert-Equal @(Get-AsusPending).Count 1
        $cache[$hash].Ids = @($id)
        function Try-Recovery {
            Invoke-BluetoothRecovery $pkg $dir @($id) $want @{} (New-UpdateProgress)
        }
        $sibling = @{PNPDeviceID="$other\456"; HardwareID=@($other); ConfigManagerErrorCode=22}
        Assert-Equal (Try-Recovery) $false
        $sibling.HardwareID = @()
        $sibling.CompatibleID = @($other)
        Assert-Equal (Try-Recovery) $false
        $sibling = $null
        $fixture.Trust='NotTrusted'
        Assert-Equal (Try-Recovery) $false
        $fixture.Trust='Valid'
        $extra = Join-Path $dir 'copy.inf'
        Copy-Item -LiteralPath $path -Destination $extra
        Assert-Equal (Try-Recovery) $false
        Remove-Item -LiteralPath $extra
        Assert-Equal $fixture.Launches 0
        Assert-Equal $script:Manual.Count 4
        $state = New-UpdateProgress
        $fixture.Exit = 3010
        Assert-Equal (Invoke-BluetoothRecovery $pkg $dir @($id) $want @{} $state) $true
        Assert-Equal $fixture.Restarts 1
        $saved = $state | ConvertTo-Json | ConvertFrom-Json
        Assert-Equal (Invoke-BluetoothRecovery $pkg $dir @($id) $want @{} $saved) $false
        Assert-Equal $fixture.Launches 1
        $fixture.Exit = 5
        Assert-Equal (Try-Recovery) $false
        Assert-Equal $fixture.Failures 1
        $fixture.Exit = 0
        Assert-Equal (Try-Recovery) $false
        Assert-Equal $fixture.Failures 2
        $fixture.Fixed = $true
        Assert-Equal (Try-Recovery) $false
        Assert-Equal $fixture.Launches 4
        Assert-Equal $fixture.Failures 2
        Confirm-BluetoothRecovery $saved.BluetoothAttempt
        Assert-Equal $fixture.Failures 2
        Assert-Equal @(Get-AsusPending).Count 0
        Assert-Equal (Try-Recovery) $false
        Assert-Equal $fixture.Launches 4
        $fixture.BadInf = $true
        Confirm-BluetoothRecovery $saved.BluetoothAttempt
        Assert-Equal $fixture.Failures 3
        $fixture.BadInf = $false
        $vendor.DriverProviderName = 'Realtek'
        Confirm-BluetoothRecovery $saved.BluetoothAttempt
        Assert-Equal $fixture.Failures 4
        $vendor.DriverProviderName = 'MediaTek'
        $vendor.IsSigned = $false
        Confirm-BluetoothRecovery $saved.BluetoothAttempt
        Assert-Equal $fixture.Failures 5

        # A package may list the adapter only in the signed INF.
        $fixture.Driver = $generic
        $radio.ConfigManagerErrorCode = 43
        $vendor.IsSigned = $true
        $cache[$hash].Ids = @($other)
        $script:DevInv = $null
        function Save-AsusMetadata($package,$ids,$version) {
            Assert-Equal $ids[0] $id
            $cache[$hash].Ids += $ids
        }
        Assert-Equal (Invoke-BluetoothRecovery $pkg $dir @($other) $want @{} (New-UpdateProgress) -Probe) $false
        Assert-Equal $fixture.Launches 5
        Assert-Equal $fixture.Failures 5
        Assert-Equal @(Get-AsusPending).Count 0
    } finally {
        $env:SystemRoot = $root
        $script:DevInv = $null
        $script:AsusStatus = $null
        $script:Manual.Clear()
        Remove-Item -LiteralPath $dir -Recurse -Force
    }
}
Test-BluetoothRecovery


$package = [pscustomobject]@{ File = 'driver.zip'; Version = '2.0'; Sha256 = ('A' * 64) }
$hardware = 'PCI\VEN_10EC&DEV_8125'
$first = [pscustomobject]@{ Id = 'A'; Hw = @($hardware); Signed = $true; Provider = 'Realtek'; Version = [version]'3.0' }
$second = [pscustomobject]@{ Id = 'B'; Hw = @($hardware); Signed = $true; Provider = ''; Version = $null }
function Get-AsusPackages { $package }
function Get-DeviceInventory { $first; $second }
function Read-Status {
    $script:AsusStatus = $null
    (Get-AsusStatus).Status
}
$AsusStateFile = [IO.Path]::GetTempFileName()
try {
    Set-Content -LiteralPath $AsusStateFile -Value "driver.zip`tinstalled" -Encoding ASCII
    Assert-Equal (Read-Status) 'unknown'
    Save-AsusMetadata $package @($hardware) ([version]'2.5')
    Assert-Equal (Read-Status) 'missing'
    $second.Provider = 'Realtek'
    $second.Version = [version]'2.1'
    Assert-Equal (Read-Status) 'update'
    $second.Version = [version]'2.5'
    Assert-Equal (Read-Status) 'ok'
    $second.Provider = 'Microsoft'
    Assert-Equal (Read-Status) 'missing'
    Assert-Equal (Test-AsusOverlap @($first,$second) @{} ([version]'2.5')) $true
    Assert-Equal (Test-AsusOverlap @($first,$second) @{A=$true} ([version]'4.0')) $true
    Assert-Equal (Test-AsusOverlap @($first,$second) @{} ([version]'4.0')) $false
    $package.Sha256 = 'B' * 64
    Assert-Equal (Read-Status) 'unknown'
    function Test-AsusFallback {
        function Get-AsusPackages {
            foreach ($version in '4.0','5.0') {
                [pscustomobject]@{File="$version.zip";Version=$version;Sha256=('C'*64);HwIds=@($hardware)}
            }
        }
        $script:AsusStatus = $null
        Assert-Equal @(Get-AsusStatus).Count 1
        Assert-Equal (@(Get-AsusPending).Version -join ',') '5.0,4.0'
    }
    Test-AsusFallback
} finally {
    Remove-Item -LiteralPath $AsusStateFile
}

function Test-Winget { $true }
function winget {
    if ($args[0] -ne 'list') { throw 'Unexpected installation' }
    $script:LASTEXITCODE = $script:queryCode
    $script:queryOutput
}
$Mode = 'check'
$app = @{ Name = 'Sample'; Id = 'Example.App' }
$queryCode = 0x8A150014
Assert-Equal (Test-App $app) $false
$queryCode = 0
$queryOutput = 'No upgrades'
Assert-Equal (Test-AppUpdate $app) $false
$queryOutput = 'Kein verfuegbares Upgrade gefunden.'
Assert-Equal (Test-AppUpdate $app) $false
$queryOutput = @('Name Id Version Verfuegbar', '-----------------', 'Example.App 1 2')
Assert-Equal (Test-AppUpdate $app) $true
$queryOutput = @('Name Id Version Available', '-----------------', 'Example.App 1 2')
Assert-Equal (Test-AppUpdate $app) $true
$queryCode = 5
function Fail($message) { $script:failure = $message }
Install-App $app
if ($failure -notlike '*exit 5*') { throw 'Unexpected WinGet errors must stop installation' }

# Use the actual app list and switches, with no downloads or installer processes.
function Get-OptionalInstalls([switch]$nvidiaapp,[switch]$appsonly,[switch]$nodejs,[switch]$python,[switch]$codex,[switch]$noafterburner,[switch]$nocodex,[switch]$hwinfo, [switch]$magician, [switch]$tuning,
                              [switch]$firefox, [switch]$chrome, [switch]$armoury,
                              [switch]$lghub, [switch]$gaming, [switch]$all, [switch]$noapps, [switch]$offline) {
    $flags = ($PSBoundParameters.Keys | ForEach-Object { "-$_" }) -join ' '
    $scope = Resolve-SetupScope $flags
    foreach ($parsedAst in $asts) {
        foreach ($stmt in $parsedAst.EndBlock.Statements) {
            if ($stmt -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                $stmt.Left.Extent.Text -in '$Apps', '$AppGroups', '$ArmouryApp') {
                . ([scriptblock]::Create($stmt.Extent.Text))
            }
        }
    }
    function Step {}
    function Test-Winget { -not $offline }
    function Install-App($app) { if ($appsonly -or $app.Group -ne 'gaming') { $app.Id } }
    function Install-NvidiaApp { 'NVIDIA.App' }
    function Install-Magician { 'Magician' }
    function Install-CorsairAura { 'CorsairAura' }
    Install-SelectedApps
}
Assert-Equal ((Get-OptionalInstalls -appsonly -python -nodejs -codex) -join ',') 'Python.Python.3.14,OpenJS.NodeJS.LTS,OpenAI.Codex'
$filtered = @(Get-OptionalInstalls -appsonly -all -noafterburner -nocodex)
Assert-Equal ($filtered -contains 'OpenAI.Codex') $false
Assert-Equal ($filtered -contains 'Guru3D.Afterburner') $false
Assert-Equal ($filtered -contains 'CPUID.CPU-Z') $true
Assert-Equal ($filtered -contains 'Anomaly.OpenCode') $true
Assert-Equal ((Get-OptionalInstalls -appsonly -nvidiaapp) -join ',') 'NVIDIA.App'
Assert-Equal ((Get-OptionalInstalls -nvidiaapp -noapps) -join ',') ''
Assert-Equal ((Get-OptionalInstalls -appsonly -firefox) -join ',') 'Mozilla.Firefox'
Assert-Equal ((Get-OptionalInstalls -appsonly -magician) -join ',') 'Magician'
Assert-Equal ((Get-OptionalInstalls -appsonly -armoury) -join ',') 'Asus.ArmouryCrate,CorsairAura'
Assert-Equal (@(Get-OptionalInstalls -appsonly) -contains 'Valve.Steam') $true
Assert-Equal (@(Get-OptionalInstalls -appsonly -gaming) -contains 'Valve.Steam') $true
Assert-Equal (@(Get-OptionalInstalls -appsonly -gaming) -contains 'Blizzard.BattleNet') $false
Assert-Equal (@(Get-OptionalInstalls -gaming) -contains 'Logitech.GHUB') $false
Assert-Equal ((Get-OptionalInstalls -firefox) -join ',') 'Mozilla.Firefox'
Assert-Equal ((Get-OptionalInstalls -chrome) -join ',') 'Google.Chrome'
Assert-Equal ((Get-OptionalInstalls -firefox -chrome) -join ',') 'Mozilla.Firefox,Google.Chrome'
Assert-Equal ((Get-OptionalInstalls -firefox -chrome -noapps) -join ',') ''
Assert-Equal ((Get-OptionalInstalls -firefox -chrome -offline) -join ',') ''
Assert-Equal ((Get-OptionalInstalls -lghub) -join ',') 'Logitech.GHUB'
Assert-Equal ((Get-OptionalInstalls -lghub -noapps) -join ',') ''
Assert-Equal ((Get-OptionalInstalls -lghub -offline) -join ',') ''
Assert-Equal ((Get-OptionalInstalls) -join ',') ''
Assert-Equal ((Get-OptionalInstalls -hwinfo) -join ',') 'REALiX.HWiNFO'
Assert-Equal ((Get-OptionalInstalls -magician) -join ',') 'Magician'
Assert-Equal ((Get-OptionalInstalls -hwinfo -magician) -join ',') 'REALiX.HWiNFO,Magician'
Assert-Equal ((Get-OptionalInstalls -magician -offline) -join ',') 'Magician'
Assert-Equal ((Get-OptionalInstalls -hwinfo -magician -noapps) -join ',') ''
$tuningIds = @(Get-OptionalInstalls -hwinfo -tuning)
Assert-Equal ((Get-OptionalInstalls -tuning) -join ',') ($tuningIds -join ',')
Assert-Equal $tuningIds.Count 5
Assert-Equal @($tuningIds -eq 'REALiX.HWiNFO').Count 1
$allIds = @(Get-OptionalInstalls -all)
Assert-Equal @($allIds -eq 'REALiX.HWiNFO').Count 1
foreach ($id in 'Mozilla.Firefox','Google.Chrome') {
    Assert-Equal ($allIds -contains $id) $false
    Assert-Equal (@(Get-OptionalInstalls -gaming) -contains $id) $false
    Assert-Equal @((Get-OptionalInstalls -all -firefox -chrome) -eq $id).Count 1
}
Assert-Equal ($allIds -contains 'Logitech.GHUB') $false
Assert-Equal ($allIds -contains 'Magician') $false

Assert-Equal ($allIds -contains 'CorsairAura') $false
Assert-Equal ((Get-OptionalInstalls -armoury) -join ',') 'Asus.ArmouryCrate,CorsairAura'
Assert-Equal ((Get-OptionalInstalls -armoury -noapps) -join ',') ''

function Test-CorsairInstall {
    function Start-Sleep {}
    $progress = New-UpdateProgress
    function Register-UpdateResume {}
    function Request-WingetRestart($id,$result) {
        Assert-Equal $id 'Corsair.Aura'
        Assert-Equal $result 'finish'
    }
    foreach ($parsedAst in $asts) {
        foreach ($stmt in $parsedAst.EndBlock.Statements) {
            if ($stmt -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                $stmt.Left.Extent.Text -in '$CorsairAura', '$ArmouryApp') {
                . ([scriptblock]::Create($stmt.Extent.Text))
            }
        }
    }
    $InstallerOk = @(0, 3010, 1641)
    $Downloads = $PSScriptRoot
    $state = @{ Downloads=0; Extracts=0; Runs=0; Version=$null }
    function Get-CimInstance { $memory }
    function Get-ItemProperty {
        @{ DisplayName='CORSAIR iCUE'; DisplayVersion='5.1' }
        if ($state.Version) {
            @{ DisplayName='CORSAIR RGB Memory Plugin for ASUS AURA SYNC'; DisplayVersion=$state.Version }
        }
    }
    function Skip { 'skipped' }
    function Warn { 'warning' }
    function Info {}
    function Fail($msg) { $msg }
    function Test-App($app) { $app.Id -eq 'Asus.ArmouryCrate' -and $installed }
    function Invoke-VendorRequest($url, $destination) { $state.Downloads++ }
    function Get-FileHash { @{ Hash=$hash } }
    function Expand-Archive { $state.Extracts++ }
    function Get-AuthenticodeSignature { @{ Status=$status; SignerCertificate=@{ Subject=$subject } } }
    function Invoke-Installer($file, $arguments) {
        Assert-Equal (Split-Path -Leaf $file) "CorsairPluginForAuraSync-$($CorsairAura.Version).exe"
        Assert-Equal ($arguments -join ' ') '/norestart'
        $state.Runs++
        if ($register) { $state.Version = $CorsairAura.Version.ToString() }
        return $code
    }

    $memory = @{ Manufacturer='Other'; PartNumber='ABC' }
    $installed = $true
    Assert-Equal (Install-CorsairAura) $null
    Assert-Equal $state.Downloads 0
    $memory = @($memory, @{ Manufacturer='Unknown'; PartNumber=' CMH64GX5M2B6000Z30 ' })
    Assert-Equal (Test-CorsairMemory) $true
    $memory = @{ Manufacturer='Corsair' }
    Assert-Equal (Test-CorsairMemory) $false
    $memory.PartNumber = 'CMK64GX5M2B6000Z30'
    Assert-Equal (Test-CorsairMemory) $false
    $memory.PartNumber = 'CMH64GX5M2B6000Z30'
    $installed = $false
    Assert-Equal ((Install-CorsairAura) -like '*Finish Armoury Crate*') $true
    $installed = $true
    $state.Version = 'unknown'
    Assert-Equal (Install-CorsairAura) 'warning'
    $state.Version = '9.0.0'
    Assert-Equal (Install-CorsairAura) 'skipped'
    Assert-Equal $state.Downloads 0

    $state.Version = '1.0.0'
    $hash = 'bad'
    Assert-Equal ((Install-CorsairAura) -like '*checksum mismatch*') $true
    Assert-Equal $state.Extracts 0
    $hash = $CorsairAura.Sha256
    $subject = 'CN=Other Publisher'
    $status = 'Valid'
    Assert-Equal ((Install-CorsairAura) -like '*Invalid Corsair*') $true
    $subject = 'CN="Corsair Memory, Inc.", O="Corsair Memory, Inc.", C=US'
    $status = 'NotTrusted'
    Assert-Equal ((Install-CorsairAura) -like '*Invalid Corsair*') $true
    Assert-Equal $state.Runs 0
    $status = 'Valid'
    $code = 1602
    Assert-Equal ((Install-CorsairAura) -like '*exit 1602*') $true
    $code = 0
    Assert-Equal ((Install-CorsairAura) -like '*Could not verify*') $true
    $register = $true
    Assert-Equal (Install-CorsairAura) $null
    Assert-Equal (Install-CorsairAura) 'skipped'
    $state.Version = $null
    $code = 3010
    Assert-Equal (Install-CorsairAura) $null
    Assert-Equal $state.Runs 4
}
Test-CorsairInstall

function Test-MagicianInstall {
    function Start-Sleep {}
    $progress = New-UpdateProgress
    function Register-UpdateResume {}
    function Get-ItemProperty { @{ DisplayName = $displayName } }
    function Skip { 'skipped' }
    function Info {}
    function Fail { 'failed' }
    function Get-Installer($url, $signer) {
        if ($subject -match $signer) { return 'stub.exe' }
    }
    function Get-FileHash { @{ Hash = $hash } }
    function Invoke-Installer { $script:launches++; return $code }
    $script:launches = 0
    $InstallerOk = @(0, 3010, 1641)
    $MagicianSha256 = 'expected'
    $displayName = 'Samsung Magician version 9.0.1'
    Assert-Equal (Install-Magician) 'skipped'
    $displayName = 'Samsung USB Driver'
    $subject = 'CN=Other Publisher'
    $hash = 'expected'
    Assert-Equal (Install-Magician) 'failed'
    $subject = 'CN="Samsung Electronics Co., Ltd.", O="Samsung Electronics Co., Ltd.", C=KR'
    $hash = 'wrong'
    Assert-Equal (Install-Magician) 'failed'
    Assert-Equal $script:launches 0
    $hash = 'expected'
    $code = 0
    Assert-Equal (Install-Magician) 'failed'
    Assert-Equal ($progress.Actions -contains 'Apps installed|Samsung.Magician') $false
    Assert-Equal ($progress.Actions -contains 'Installer completions|Samsung.Magician') $true
    Assert-Equal $script:launches 1
    $code = 2
    Assert-Equal (Install-Magician) 'failed'
}
Test-MagicianInstall

function Assert-Throws($action, $pattern) {
    try { & $action } catch {
        if ($_.Exception.Message -like $pattern) { return }
        throw
    }
    throw "Expected an error matching $pattern"
}

Test-GraphicsReset

function Test-MaintenancePreflight {
    function Info {}
    $resume=$false
    $pendingResume=$false
    $fixture = @{Sleeps=0; ReadyAfter=2; MSI=$false; Driver=$false}
    function Test-SetupDrives {}
    function Start-Sleep { $fixture.Sleeps++ }
    function Test-NetworkReady { $fixture.Sleeps -ge $fixture.ReadyAfter }
    function Test-Path { $fixture.MSI }
    function Test-DriverInstallerBusy { $fixture.Driver }
    $nodrivers = $false
    $noapps = $false
    $noupdate = $true
    Invoke-Preflight
    Assert-Equal $fixture.Sleeps 2
    $fixture.MSI = $true
    Assert-Throws { Invoke-Preflight } '*Windows Installer is busy*'
    $fixture.MSI = $false
    $fixture.Driver = $true
    Assert-Throws { Invoke-Preflight } '*driver installer*'
    $nodrivers = $true
    $fixture.ReadyAfter = 100
    Assert-Throws { Invoke-Preflight } '*No active network*'
    Assert-Equal $fixture.Sleeps 14
    $noapps = $true
    Invoke-Preflight
    Assert-Equal $fixture.Sleeps 14
    $noapps=$false
    $nodrivers=$false
    $resume=$true
    $fixture.Sleeps=0
    $fixture.ReadyAfter=30
    function Test-Path { $fixture.Sleeps -lt 3 }
    function Test-DriverInstallerBusy { $fixture.Sleeps -lt 7 }
    Invoke-Preflight
    Assert-Equal $fixture.Sleeps 30
    $fixture.ReadyAfter=120
    Assert-Throws { Invoke-Preflight } '*No active network*'
    Assert-Equal $fixture.Sleeps 90
    function Wait-UpdateIdle {}
    function Test-RebootPending { $true }
    Assert-Throws { Assert-DriverReady } '*needs a restart*'
}
Test-MaintenancePreflight

function Test-Maintenance {
    $selected = Resolve-SetupScope '-appsonly -chrome'
    Assert-Equal $selected.SkipGaming $true
    Assert-Equal $selected.SkipApps $false
    Assert-Equal $selected.SkipUpdates $true
    Assert-Equal $selected.SkipDrivers $true
    $selected = Resolve-SetupScope '-driversonly -nogpu'
    Assert-Equal $selected.SkipApps $true
    Assert-Equal $selected.SkipDrivers $false
    Assert-Equal $selected.SkipUpdates $true
    foreach ($flags in '-appsonly -noapps','-driversonly -nodrivers','-driversonly -gaming',
        '-appsonly -driversonly','-appsonly -tweaks','-driversonly -utc') {
        Assert-Throws { Resolve-SetupScope $flags } '*conflicting*'
    }
    $nodrivers=$false
    $nogpu=$false
    $noupdate=$false
    $scope = Resolve-SetupScope '-appsonly -buildtools'
    Assert-Throws { Test-StorageBudget 6GB 6GB $true } '*Low disk*'
    $scope = Resolve-SetupScope '-appsonly -dev -nobuildtools'
    Test-StorageBudget 6GB 6GB $true
    Test-StorageBudget 7GB 7GB $true
    Assert-Throws { Test-StorageBudget 4GB 4GB $true } '*Low disk*'
    Assert-Throws { Test-StorageBudget 10GB 1GB $false } '*Low disk*'
    $nogpu=$true
    Test-StorageBudget 4GB 1GB $false
    $assign = $ast.EndBlock.Statements | Where-Object {
        $_ -is [System.Management.Automation.Language.AssignmentStatementAst] -and $_.Left.Extent.Text -eq '$SetupOptions'
    }
    $options = [scriptblock]::Create($ast.ParamBlock.Extent.Text + "`n" + $assign.Extent.Text + "`n" + '$SetupOptions')
    Assert-Equal (& $options -nogpu -driversonly -resume) '-driversonly -nogpu'
    Assert-Equal (& $options -appsonly -hwinfo -elevated) '-appsonly -hwinfo'
}
Test-Maintenance

function Test-InterruptedInstall {
    function Start-Sleep {}
    function Assert-DriverReady { $fixture.DriverChecks++ }
    function Info {}
    function Warn {}
    function Register-UpdateResume($progress,[switch]$Checkpoint) {
        $fixture.Saved = $progress | ConvertTo-Json -Depth 5 | ConvertFrom-Json
    }
    function Test-App { $fixture.Present }
    function Test-AppUpdate { $false }
    function winget {
        Assert-Equal $fixture.Saved.PendingInstall.Id 'Mozilla.Firefox'
        throw 'Power lost'
    }
    $SetupOptions = '-appsonly -firefox'
    Assert-Equal (Get-CheckCommand) '.\windows-setup.cmd -check -appsonly -firefox'
    $fixture = @{Present=$false;DriverChecks=0}
    $progress = New-UpdateProgress
    $Apps = @(@{Id='Mozilla.Firefox';Name='Firefox'})
    Assert-Throws { Install-App $Apps[0] } 'Power lost'
    $progress=$fixture.Saved
    Assert-Throws { Finish-InstallRecord -Interrupted } '*after interruption*'
    $fixture.Present=$true
    Finish-InstallRecord -Interrupted
    Assert-Equal $fixture.Saved.PendingInstall $null
    Assert-Equal ($progress.Actions -contains 'Apps installed|Mozilla.Firefox') $true
    function Get-NvidiaInstalled { [version]'620.1' }
    Start-InstallRecord 'NVIDIA' 'Drivers' '621.47' 'PCI\VEN_10DE&DEV_2B85'
    Assert-Equal $fixture.Saved.PendingInstall.DeviceId 'PCI\VEN_10DE&DEV_2B85'
    Assert-Throws { Finish-InstallRecord -Interrupted } '*after interruption*'
    function Get-NvidiaInstalled { [version]'621.47' }
    Finish-InstallRecord -Interrupted
    Assert-Equal ($progress.Actions -contains 'Drivers|NVIDIA') $true
    Assert-Equal $fixture.DriverChecks 1
    $fixture.Polls=0
    function Test-App { $fixture.Polls++; return ($fixture.Polls -gt 1) }
    Start-InstallRecord 'Mozilla.Firefox' 'Apps installed'
    Finish-InstallRecord
    Assert-Equal $fixture.Polls 2
    function Request-WingetRestart($id,$result) {
        Assert-Equal $id 'Samsung.Magician'
        Assert-Equal $result 'restarting'
        throw 'Simulated vendor restart'
    }
    Start-InstallRecord 'Samsung.Magician' 'Apps installed'
    Assert-Throws { Complete-VendorInstall 1641 } '*vendor restart*'
    $progress = $fixture.Saved
    function Test-Magician { $true }
    Assert-Equal ($progress.Actions -contains 'Apps installed|Samsung.Magician') $false
    Finish-InstallRecord -Interrupted
    Assert-Equal ($progress.Actions -contains 'Apps installed|Samsung.Magician') $true
    function Get-CimInstance { throw 'unavailable' }
    $nodrivers=$false
    $nogpu=$false
    Assert-Throws { Get-MainGpuVendor } '*Cannot query display*'
    function Get-CimInstance {}
    Assert-Equal (Get-MainGpuVendor) 'None'
    foreach ($parsedAst in $asts) {
        foreach ($stmt in $parsedAst.EndBlock.Statements) {
            if ($stmt -is [Management.Automation.Language.AssignmentStatementAst] -and
                $stmt.Left.Extent.Text -eq '$SelfUpdating') { . ([scriptblock]::Create($stmt.Extent.Text)) }
        }
    }
    foreach ($id in 'Mozilla.Firefox','Google.Chrome') {
        Assert-Equal ($SelfUpdating -contains $id) $true
    }
}
Test-InterruptedInstall

function Test-WingetRestarts {
    foreach ($code in 0,0x8A150061,0x8A15002B,0x8A15010D) { Assert-Equal (Get-WingetResult $code) 'done' }
    foreach ($code in 3010,0x8A150109) { Assert-Equal (Get-WingetResult $code) 'finish' }
    foreach ($code in 1641,0x8A15010B) { Assert-Equal (Get-WingetResult $code) 'restarting' }
    Assert-Equal (Get-WingetResult 0x8A15010A) 'retry'
    Assert-Equal (Get-WingetResult 5) 'failed'
    $progress = New-UpdateProgress
    function Register-UpdateResume($progress) {
        Assert-Equal $progress.WinGetRestarts[0] $app.Id
    }
    function Request-UpdateRestart { throw 'Simulated WinGet restart' }
    function Info {}
    Assert-Throws { Request-WingetRestart $app.Id 'retry' $progress } 'Simulated WinGet restart'
    Assert-Throws { Request-WingetRestart $app.Id 'retry' $progress } '*another restart*'
    function Register-UpdateResume {}
    $progress = New-UpdateProgress
    function Test-App { $exists }
    function Test-AppUpdate { $true }
    function winget { $script:LASTEXITCODE = $code }
    function Request-WingetRestart($id, $result, $progress) { return "$id $result" }
    $exists=$true
    $code=3010
    Assert-Equal (Install-App $app) 'Example.App finish'
    $progress = New-UpdateProgress
    $exists=$false
    $code=0x8A15010A
    Assert-Equal (Install-App $app) 'Example.App retry'
}
Test-WingetRestarts

function Test-DisplaySelection {
    function Get-CimInstance($class) {
        if ($class -eq 'Win32_PnPSignedDriver') {
            @{ DeviceID=$rx.PNPDeviceID; IsSigned=$signed; DriverProviderName=$provider; DriverVersion='32.0.10.1' }
        } elseif ($class -eq 'Win32_PnPEntity') {
            @{ PNPDeviceID=$igpu.PNPDeviceID; HardwareID=@('PCI\VEN_1002&DEV_13C0','PCI\VEN_1002&DEV_13C0&REV_C1') }
        } else { $gpuList }
    }
    $signed = $true
    $provider = 'Advanced Micro Devices, Inc.'
    $rx = @{ Name='AMD Radeon RX 9070 XT'; PNPDeviceID='PCI\VEN_1002&DEV_7550&SUBSYS_1234'; ConfigManagerErrorCode=0 }
    $igpu = @{ Name='Microsoft Basic Display Adapter'; PNPDeviceID='PCI\VEN_1002&DEV_13C0&REV_C1'; ConfigManagerErrorCode=0 }
    $rx.DriverVersion = '32.0.10.1'
    $gpuList = @($rx)
    $v = [version]'26.1.1'
    $latest = @{ Version=$v }
    Assert-Equal @(Get-AmdDisplays).Count 1
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays) $true $v $latest) $false
    $gpuList = @($igpu, $rx)
    $pair = @(Get-AmdDisplays)
    Assert-Equal $pair[0].Secondary $true
    Assert-Equal $pair[1].Role 'dedicated'
    Assert-Equal (Test-AmdSetupNeeded $pair $true $v $latest) $false
    Assert-Equal (Test-AmdSetupNeeded $pair $false $null $latest) $true
    $noapps = $true
    Assert-Equal (Test-AmdSetupNeeded $pair $false $null $latest) $false
    $noapps = $false
    Assert-Equal (Test-AmdSetupNeeded @($pair[0]) $false $null $latest) $false
    $offer = @{ Type=2; DriverClass='Display'; DriverHardwareID='PCI\VEN_1002&DEV_13C0'; DriverManufacturer=$provider }
    # Even an exact iGPU match next to a healthy dedicated GPU must be skipped.
    Assert-Equal @(Select-WindowsUpdates @($offer)).Count 0
    $latest.StoreVersions = @([version]'32.0.8.2',[version]'32.0.10.2')
    Assert-Equal (@(Get-AmdDisplays $latest)[1].State) 'older'
    $latest.StoreVersions = @([version]'32.0.8.2',[version]'32.0.11.2')
    Assert-Equal (@(Get-AmdDisplays $latest)[1].State) 'unlisted'
    $latest.StoreVersions = @([version]'32.0.11.2', [version]'32.0.12.3')
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays $latest) $true $v $latest) $true
    $noapps = $true
    Assert-Equal (Test-AmdSetupNeeded $pair $true ([version]'25.1') $latest) $false
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays $latest) $false $null $latest) $true
    $noapps = $false
    $rx.ConfigManagerErrorCode = 43
    Assert-Equal (Get-AmdDisplays)[1].State 'problem'
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays) $false $null $latest) $false
    $rx.ConfigManagerErrorCode = 0
    $signed = $false
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays) $true $v $latest) $false
    $signed = $true
    $provider = 'Microsoft'
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays) $true $v $latest) $true
    $provider = 'Advanced Micro Devices, Inc.'
    Assert-Equal (Test-AmdSetupNeeded $pair $true ([version]'25.1') $latest) $true
    $rx.Name = 'Microsoft Basic Display Adapter'
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays) $true $v $latest) $false
    $provider = 'Microsoft'
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays) $true $v $latest) $true
    $igpu.ConfigManagerErrorCode = 22
    Assert-Equal @(Get-AmdDisplays).Count 1
    $gpuList = @($igpu)
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays) $false $null $latest) $false
    $igpu.ConfigManagerErrorCode = 0
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays) $true $v $latest) $true
    function Test-AsusBoard { $true }
    function Test-X3D { $true }
    function Test-AmdCpu { $true }
    $gpuList = @($rx)
    $guideText = (Get-BiosChecklist) -join ' '
    foreach ($word in 'Smart Access Memory','X3D Turbo','ASUS UEFI','EXPO') {
        Assert-Equal ($guideText.Contains($word)) $true
    }
}
Test-DisplaySelection

function Test-DisplayUpdates {
    function Get-CimInstance($class) {
        if ($class -eq 'Win32_VideoController') { $gpus }
        if ($class -eq 'Win32_PnPEntity') {
            @{ PNPDeviceID='PCI\VEN_10EC&DEV_8125&REV_05'; HardwareID=@('PCI\VEN_10EC&DEV_8125','PCI\VEN_10EC&DEV_8125&REV_05') }
        }
    }
    $rx = @{ Name='Microsoft Basic Display Adapter'; PNPDeviceID='PCI\VEN_1002&DEV_7550'; ConfigManagerErrorCode=0 }
    $nvidia = @{ Name='NVIDIA'; PNPDeviceID='PCI\VEN_10DE&DEV_1234'; ConfigManagerErrorCode=0 }
    $display = @{ Type=2; DriverClass='Display'; DriverHardwareID=$rx.PNPDeviceID; IsDownloaded=$true }
    $offers = @(
        $display
        @{ Type=2; DriverClass='Display'; DriverManufacturer='Advanced Micro Devices, Inc.' }
        @{ Type=2; DriverClass='Display'; DriverProvider='ATI Technologies' }
        @{ Type=2; DriverClass='Grafikkarte'; DriverHardwareID='PCI\VEN_1002&DEV_164E' }
        @{ Type=2; DriverClass='Display'; DriverModel='AMD Radeon Graphics' }
        @{ Type=2; Title='Advanced Micro Devices, Inc. - Display - 32.0.31044.16' }
        @{ Type=2; DriverHardwareID=$rx.PNPDeviceID }
        @{ Type=2; Title='Driver bundle'; BundledUpdates=@($display) }
    )
    $gpus = @($rx)
    Assert-Equal (Get-MainGpuVendor) 'AMD'
    Assert-Equal @(Select-WindowsUpdates $offers).Count 0
    $Mode = 'apply'
    $messages = New-Object System.Collections.Generic.List[string]
    function Info($text) { $messages.Add($text) }
    $gpus = @()
    Assert-Equal @(Select-WindowsUpdates $offers).Count 0
    Assert-Equal $messages.Count $offers.Count
    Assert-Equal ($messages[0] -like 'Skipping Windows Update display driver*') $true
    $gpus = @($nvidia,$rx)
    Assert-Equal (Get-MainGpuVendor) 'NVIDIA'
    Assert-Equal @(Select-WindowsUpdates $offers).Count 0
    $intel = @{ Type=2; DriverClass='Display'; DriverManufacturer='Intel Corporation'; Title='Intel graphics' }
    $classless = @{ Type=2; DriverHardwareID='PCI\VEN_10DE&DEV_9999' }
    $unknown = @{ Type=2; DriverClass='Display' }
    $named = @{ Type=2; DriverClass='Carte graphique'; DriverModel='GeForce RTX 5090' }
    $audio = @{ Type=2; DriverClass='MEDIA'; DriverManufacturer='NVIDIA'; Title='HD Audio' }
    Assert-Equal @(Select-WindowsUpdates @($classless,$unknown,@{Type=1;BundledUpdates=@($named)})).Count 0
    Assert-Equal @(Select-WindowsUpdates @($audio)).Count 1
    $geforce = @{ Type=2; DriverClass='Display'; DriverManufacturer='NVIDIA Corporation'; Title='NVIDIA graphics' }
    Assert-Equal (@(Select-WindowsUpdates @($intel,$geforce)).Title -join ',') 'Intel graphics'

    $gpus = @($rx)
    $localized = @{ Type=2; DriverClass='Carte graphique'; DriverHardwareID=$rx.PNPDeviceID + '&REV_01' }
    $bundle = @{ Type=1; BundledUpdates=@(@{Type=1; BundledUpdates=@($localized)}) }
    Assert-Equal @(Select-WindowsUpdates @($bundle)).Count 0
    Assert-Equal @(Select-WindowsUpdates @($intel)).Count 1
    $nogpu = $true
    Assert-Equal @(Select-WindowsUpdates @($intel,$geforce,$display)).Count 0
    Assert-Equal @(Select-WindowsUpdates @(@{Type=1; BundledUpdates=@($intel)})).Count 0
    Assert-Equal @(Select-WindowsUpdates @(@{Type=2;DriverClass='System';Title='AMD chipset'})).Count 1
    $nogpu = $false
    $bundle.BundledUpdates = @(@{ Type=2; DriverClass='Firmware' })
    Assert-Equal @(Select-WindowsUpdates @($bundle)).Count 0
    $bundle.BundledUpdates = @(@{ Type=2; DriverClass='Net' })
    Assert-Equal @(Select-WindowsUpdates @($bundle)).Count 1
    $nodrivers = $true
    Assert-Equal @(Select-WindowsUpdates @($bundle)).Count 0
    $nodrivers = $false
    $system = @{ Type=2; DriverClass='System'; Title='Advanced Micro Devices, Inc - System - 2.2.0.130' }
    $audio = @{ Type=2; DriverClass='MEDIA'; DriverHardwareID='PCI\VEN_1002&DEV_AB40'; Title='AMD Display Audio' }
    $unclassified = $audio.Clone()
    $unclassified.Remove('DriverClass')
    Assert-Equal @(Select-WindowsUpdates @($unclassified)).Count 1
    $lan = @{ Type=2; DriverClass='Net'; DriverHardwareID='PCI\VEN_10EC&DEV_8125'; Title='Realtek - Net - 1.0.0.1' }
    $better = $lan.Clone()
    $better.Title = 'Realtek - Net - 1.0.0.20'
    $better.DriverHardwareID = 'PCI\VEN_10EC&DEV_8125&REV_05'
    $optional = $lan.Clone()
    $optional.BrowseOnly = $true
    $optional.DriverVerDate = (Get-Date)
    $kept = @(Select-WindowsUpdates ($offers + @($system,$audio,$optional,$lan,$better)))
    Assert-Equal ($kept.Title -join ',') "$($system.Title),$($audio.Title),$($better.Title)"
    $lan.DriverVerDate = (Get-Date)
    $better.DriverVerDate = $lan.DriverVerDate.AddDays(-1)
    Assert-Equal (@(Select-WindowsUpdates @($better,$lan)).Title -join ',') $lan.Title
}
Test-DisplayUpdates

function Test-Servicing {
    function Get-Gpus {}
    function Info {}
    function Warn {}
    function Start-Sleep {}
    function Test-NetworkReady { $true }
    function Register-UpdateResume {}
    function Test-UpdateBusy { $busy }
    function Get-MainGpuVendor { 'AMD' }
    function Test-RebootPending { $pending }
    function Get-WindowsUpdates {
        $script:scans++
        if ($broken) { throw 'scan failed' }
        if ($repeat) { return $system }
        # The same display offer persists across sign-in and the final scan.
        $display = @{ Type=2; DriverClass='Display'; DriverManufacturer='AMD'; Title='AMD - Display' }
        if ($script:scans -eq 1) { return Select-WindowsUpdates @($display,$driver,$system) }
        if ($script:scans -eq 2) { return Select-WindowsUpdates @($display,$driver) }
        Select-WindowsUpdates @($display)
    }
    function Install-UpdateBatch($batch,$progress) {
        Assert-Equal @($batch | Where-Object { $_.DriverClass -eq 'Display' }).Count 0
        if ($badInstall) { throw 'install failed' }
        Save-InstallAttempt $progress $batch
        $script:installed += $batch[0].Type
        return $restart
    }
    $system = @{ Type=1; Title='System'; Identity=@{UpdateID='A'; RevisionNumber=1} }
    $driver = @{ Type=2; Title='Driver'; Identity=@{UpdateID='B'; RevisionNumber=2} }
    $offers = @(
        $system
        $driver
        @{ Type=1; BrowseOnly=$true }
        @{ Type=2; BrowseOnly=$true; Title="Optional driver" }
        @{ Type=1; Categories=@(@{CategoryID='3689bdc8-b205-4af4-8d4a-a63924c5e9d5'}) }
        @{ Type=2; DriverClass='Display'; DriverManufacturer='Advanced Micro Devices, Inc.' }
        @{ Type=2; DriverClass='Display' }
        @{ Type=2; DriverClass='Firmware' }
    )
    Assert-Equal (@(Select-WindowsUpdates $offers).Title -join ',') 'System,Driver'
    $exclusive = @{ Type=1; Title='Exclusive'; InstallationBehavior=@{Impact=2} }
    Assert-Equal (Get-UpdateBatch @($system, $exclusive)).Title 'Exclusive'
    $script:scans = 0
    $script:installed = @()
    $pending = $true
    $state = New-UpdateProgress
    Assert-Equal (Invoke-UpdateRounds $state) 'restart'
    Assert-Equal $script:scans 0
    $pending = $false
    $busy = $true
    $pending = $true
    Assert-Throws { Invoke-UpdateRounds $state } '*still running*'
    $pending = $false
    $busy = $false
    $restart = $true
    Assert-Equal (Invoke-UpdateRounds $state) 'restart'
    Assert-Equal ($script:installed -join ',') '1'
    $restart = $false
    $state = $state | ConvertTo-Json | ConvertFrom-Json
    Assert-Equal (Invoke-UpdateRounds $state) 'ready'
    Assert-Equal ($script:installed -join ',') '1,2'
    Assert-Equal $state.Rounds 2
    $nodrivers = $true
    Assert-Equal (Select-WindowsUpdates $offers).Title 'System'
    Assert-Equal @(Get-UpdateBatch @($driver)).Count 0
    $repeat = $true
    Assert-Throws { Invoke-UpdateRounds $state } '*repeatedly offered*'
    $state.Rounds = 12
    Assert-Throws { Invoke-UpdateRounds $state } '*12 Windows Update rounds*'
    $badInstall = $true
    $early = New-UpdateProgress
    1..2 | ForEach-Object { Assert-Throws { Invoke-UpdateRounds $early } '*install failed*' }
    Assert-Equal $early.Rounds 0
    Assert-Equal $early.Tried.Count 0
    $early.DownloadFailures = @('A/1','A/1','A/1')
    Assert-Throws { Invoke-UpdateRounds $early } '*Three downloads failed*'
    $broken = $true
    Assert-Throws { Invoke-UpdateRounds (New-UpdateProgress) } '*scan failed*'
}
Test-Servicing

function Test-ResumeLifecycle {
    # Exercise the real task builders on Windows. Never register or launch a task.
    function Test-DesktopOwner { $true }
    function Get-BootStamp { $bootStamp }
    function Test-UpdateBusy { $script:busy }
    function Confirm-UpdateRestart {
        $script:asked++
        if ($duringTimer -eq 'cancel') { Remove-UpdateResume }
        if ($duringTimer -eq 'busy') { $script:busy = $true }
        return $answer
    }
    $script:busy = $false
    function Restart-AfterUpdates { $script:reboots++ }
    function Warn {}
    $script:asked = 0
    $script:reboots = 0
    function Info {}
    function Register-ScheduledTask($Action, $Principal, $Trigger, $TaskName, $Description) {
        if ($deny) { throw 'registration denied' }
        $script:savedTask = @{ State='Ready'; Settings=@{Enabled=$true}; Actions=@($Action); Triggers=@($Trigger); Principal=$Principal; Trigger=$Trigger; TaskName=$TaskName; Description=$Description }
    }
    function Get-ScheduledTask { $script:savedTask }
    function Unregister-ScheduledTask { $script:savedTask = $null }
    if ($env:OS -eq 'Windows_NT') {
        $ResumeOwner = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    } else {
        $ResumeOwner = 'test'
        function New-ScheduledTaskAction($Argument,$Execute) { @{Arguments=$Argument;Execute=$Execute} }
        function New-ScheduledTaskPrincipal($RunLevel,$UserId,$LogonType) { @{RunLevel=$RunLevel;UserId=$UserId;LogonType=$LogonType} }
        function New-ScheduledTaskTrigger($User) { @{UserId=$User;CimClass=@{CimClassName='MSFT_TaskLogonTrigger'};Delay='';EndBoundary=''} }
        function New-ScheduledTaskSettingsSet { @{} }
    }
    $SetupScript = (Resolve-Path $file).Path
    $ResumeFile = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
    $ResumeTask = Get-ResumeTaskName
    $ResumeDescription = 'Test task'
    # Bind the real script parameters in the same scope as the resume whitelist.
    $assignment = $ast.EndBlock.Statements | Where-Object {
        $_ -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $_.Left.Extent.Text -eq '$SetupOptions'
    }
    $optionsBlock = [scriptblock]::Create($ast.ParamBlock.Extent.Text + "`n" +
        $assignment.Extent.Text + "`n" + 'return $SetupOptions')
    $SetupOptions = & $optionsBlock -firefox -armoury -chrome -gaming -hwinfo -lghub -magician -norestart -tweaks
    Assert-Equal $SetupOptions '-armoury -chrome -firefox -gaming -hwinfo -lghub -magician -norestart -tweaks'
    $ConfigRoot = [IO.Path]::GetDirectoryName($ResumeFile)
    $localName = [IO.Path]::GetRandomFileName() + '.json'
    $localFile = Join-Path $ConfigRoot $localName
    try {
        [IO.File]::WriteAllText($localFile,'{"profile":"workstation","applications":{"firefox":true,"cursor":false},"gamingTweaks":true}')
        $SetupOptions = & $optionsBlock -config $localName -norestart
        Assert-Equal ($SetupOptions -match '-gaming') $true
        Assert-Equal ($SetupOptions -match '-nocursor') $true
        Assert-Equal ((Get-ResumeArguments) -match '-nocursor') $true
        Assert-Equal ($SetupOptions -match '-config') $false
        Assert-Equal ($SetupOptions -match '-tweaks') $true
    } finally { [IO.File]::Delete($localFile) }
    $bootStamp = '1'
    $norestart = $true
    try {
        $state = New-UpdateProgress
        Register-UpdateResume $state
        Request-UpdateRestart $state
        Assert-Equal $script:asked 0
        $norestart = $false
        $answer = $false
        Request-UpdateRestart $state
        Assert-Equal $script:reboots 0
        $answer = $true
        Request-UpdateRestart $state
        Assert-Equal $script:reboots 1
        foreach ($change in @(
            @{obj=$savedTask.Triggers[0];key='Enabled';value=$false}
            @{obj=$savedTask.Triggers[0];key='UserId';value='S-1-5-18'}
            @{obj=$savedTask.Triggers[0];key='EndBoundary';value=(Get-Date).AddDays(-1).ToString('s')}
            @{obj=$savedTask.Actions[0];key='Execute';value='wrong.exe'}
            @{obj=$savedTask.Actions[0];key='Arguments';value='-resume -all'}
            @{obj=$savedTask.Settings;key='Enabled';value=$false}
            @{obj=$savedTask;key='State';value='Disabled'}
            @{obj=$savedTask.Principal;key='UserId';value='S-1-5-18'}
        )) {
            $obj = $change.obj
            $key = $change.key
            $previous = $obj.$key
            $obj.$key = $change.value
            Request-UpdateRestart $state
            Assert-Equal $script:reboots 1
            $obj.$key = $previous
        }
        $path = $SetupScript
        $SetupScript = "$path.missing"
        Assert-Equal (Test-ResumeReady $state) $false
        $SetupScript = $path
        Assert-Equal (Test-ResumeReady $state) $true
        $duringTimer = 'busy'
        Request-UpdateRestart $state
        Assert-Equal $script:reboots 1
        $script:busy = $false
        Assert-Equal ($savedTask.Actions[0].Arguments.EndsWith("-resume $SetupOptions")) $true
        Assert-Equal ("$($savedTask.Principal.RunLevel)" -in 'Limited','0') $true
        Assert-Throws { Read-UpdateProgress } '*waiting for a restart*'
        $bootStamp = '2'
        $restored = Read-UpdateProgress
        Assert-Equal $restored.Restarts 1
        Assert-Equal $restored.Options $SetupOptions
        Register-UpdateResume $restored -Checkpoint
        Assert-Equal (Read-UpdateProgress).Waiting $false
        $progress = $restored
        Start-InstallRecord 'Samsung.Magician' 'Apps installed'
        $progress = Read-UpdateProgress
        Assert-Equal $progress.PendingInstall.Id 'Samsung.Magician'
        function Test-Magician { $true }
        Finish-InstallRecord -Interrupted
        $restored = Read-UpdateProgress
        Assert-Equal $restored.PendingInstall $null
        Assert-Equal ($restored.Actions -contains 'Apps installed|Samsung.Magician') $true
        Add-RunAction $restored 'Apps updated' 'Test.App'
        Add-RunAction $restored 'Apps updated' 'Test.App'
        $restored.WinGetRestarts += 'Microsoft.VCRedist.2015+.x64'
        $restored.WinGetRestarts += 'Microsoft.AppInstaller'
        Register-UpdateResume $restored -Checkpoint
        $savedTask.Settings.Enabled = $false
        Assert-Throws { Register-UpdateResume $restored -Checkpoint -Recover } '*task changed*'
        $savedTask.Settings.Enabled = $true
        $savedTask.Triggers[0].EndBoundary = (Get-Date).AddDays(-1).ToString('s')
        $command = $savedTask.Actions[0].Arguments
        $savedTask.Actions[0].Arguments = 'changed'
        Assert-Throws { Register-UpdateResume $restored -Checkpoint -Recover } '*task changed*'
        $savedTask.Actions[0].Arguments = $command
        Register-UpdateResume $restored -Checkpoint -Recover
        Assert-Equal (Test-ResumeReady $restored) $true
        $script:savedTask = $null
        Assert-Throws { Register-UpdateResume $restored -Checkpoint } '*unavailable*'
        Register-UpdateResume $restored -Checkpoint -Recover
        Assert-Equal (Test-ResumeReady $restored) $true
        Assert-Equal (Read-UpdateProgress).Restarts 1
        Assert-Equal (Read-UpdateProgress).WinGetRestarts[1] 'Microsoft.AppInstaller'
        Assert-Equal ((Get-RunSummary (Read-UpdateProgress)) -match 'Apps updated 1 /') $true
        $duringTimer = 'cancel'
        Request-UpdateRestart $restored
        Assert-Equal $script:reboots 1
        Assert-Equal (Test-Path -LiteralPath $ResumeFile) $false
        Register-UpdateResume (New-UpdateProgress) -Checkpoint
        $SetupOptions = '-other'
        Assert-Throws { Read-UpdateProgress } '*same account and flags*'
        Remove-UpdateResume
        Assert-Equal (Test-Path -LiteralPath $ResumeFile) $false
        Assert-Equal $savedTask $null
        $restored.Restarts = 6
        Assert-Throws { Register-UpdateResume $restored } '*six restarts*'
        $deny = $true
        Assert-Throws { Register-UpdateResume (New-UpdateProgress) } '*registration denied*'
        Assert-Equal (Test-Path -LiteralPath $ResumeFile) $false
    } finally {
        if (Test-Path -LiteralPath $ResumeFile) { Remove-Item -LiteralPath $ResumeFile }
    }
}
Test-ResumeLifecycle

function Test-PartialUpdates {
    # Exercise result processing without contacting Windows Update.
    function Info {}
    function Warn($message) { $script:warnings += $message }
    function Test-RebootPending { $false }
    $script:warnings = @()
    $session = [pscustomobject]@{}
    $download = [pscustomobject]@{ Updates=$null }
    $download | Add-Member ScriptMethod Download { return $downloadResult }
    $downloadResult = [pscustomobject]@{}
    $downloadResult | Add-Member ScriptMethod GetUpdateResult { @{ HResult=5 } }
    $result = [pscustomobject]@{ RebootRequired=$true; ResultCode=3 }
    $result | Add-Member ScriptMethod GetUpdateResult {
        param($index)
        if ($index -eq 0) { return @{ResultCode=2} }
        return @{ResultCode=4; HResult=5}
    }
    $installer = [pscustomobject]@{Updates=$null;IsBusy=$false;RebootRequiredBeforeInstallation=$false}
    $installer | Add-Member ScriptMethod Install { $result }
    $session | Add-Member ScriptMethod CreateUpdateDownloader { $download }
    $session | Add-Member ScriptMethod CreateUpdateInstaller { $installer }
    function New-Object($ComObject) {
        if ($ComObject -like '*Session') { return $session }
        return ,([Collections.ArrayList]::new())
    }
    $offers = @(
        @{ EulaAccepted=$true; IsDownloaded=$true; Title='Successful' }
        @{ EulaAccepted=$true; IsDownloaded=$true; Title='Bad install' }
        @{ EulaAccepted=$true; IsDownloaded=$false; Title='Bad download' }
    )
    function Register-UpdateResume {}
    $state = New-UpdateProgress
    foreach ($u in $offers) { $u.Identity = @{ UpdateID=$u.Title;RevisionNumber=1 } }
    $installer.RebootRequiredBeforeInstallation = $true
    Assert-Equal (Install-UpdateBatch $offers[0] $state) $true
    Assert-Equal $state.Rounds 0
    $installer.RebootRequiredBeforeInstallation = $false
    Assert-Equal (Install-UpdateBatch $offers $state) $true
    Assert-Equal ($state.Tried -join ',') 'Successful/1,Bad install/1'
    Assert-Equal ($state.DownloadFailures -join ',') 'Bad download/1'
    Assert-Equal $installer.Updates.Count 2
    Assert-Equal ($state.Actions -join ',') 'Windows updates|Successful'
    Assert-Equal @($warnings -like '*Bad download*').Count 1
    Assert-Equal @($warnings -like '*Bad install*').Count 1
}

# Reproduce the signed Windows driver and missing Adrenalin app on a 9070 XT.
# Run discovery, selection, the real checkpoint logic and verification together.
function Test-RadeonSetup {
    function Confirm-RadeonBranch { return $true }
    $AmdSupport = 'https://www.amd.com/en/support/download/drivers.html'
    $AmdProducts = 'https://www.amd.com/en/support/downloads/drivers.html'
    $full = 'https://drivers.amd.com/drivers/whql-amd-software-adrenalin-edition-26.12.1-win11-b.exe'
    $web = 'https://drivers.amd.com/drivers/installer/26.20/whql/amd-software-adrenalin-edition-26.12.1-minimalsetup-261214_web.exe'
    $OsBuild = 26100
    $InstallerOk = @(0,3010,1641)
    $id = 'PCI\VEN_1002&DEV_7550&SUBSYS_1234'
    $device = @{ Name='AMD Radeon RX 9070 XT'; PNPDeviceID=$id; ConfigManagerErrorCode=0; DriverVersion='32.0.31044.16' }
    $fixture = @{ App=$false; Version='26.12.1'; Downloads=@(); Launches=0 }
    $script:Manual = [Collections.Generic.List[string]]::new()
    function Info {}
    function Skip {}
    function Warn {}
    function Start-Sleep {}
    function Start-Process { throw 'Unexpected manual fallback' }
    function Test-UpdateBusy { [bool]$fixture.Busy }
    function Wait-UpdateIdle { $fixture.Waits++ }
    function Test-RebootPending { [bool]$fixture.Pending }
    function Request-UpdateRestart { $fixture.Restart++ }
    function Register-UpdateResume {}
    function Test-Path($LiteralPath) { $fixture.App -and $LiteralPath -like '*\CNext\CNext\RadeonSoftware.exe' }
    function Get-Reg { $fixture.Version }
    function Get-CimInstance($class) {
        if ($class -eq 'Win32_VideoController') { return $device }
        if ($class -eq 'Win32_PnPSignedDriver') {
            return @{ DeviceID=$id; IsSigned=$true; DriverProviderName='Advanced Micro Devices, Inc.'; DriverVersion=$device.DriverVersion }
        }
        throw "Unexpected class $class"
    }
    function Invoke-VendorRequest($url) {
        if ($url -like '*RN-RAD-WIN-26-12-1.html') {
            return 'Windows Driver Store Version 32.0.21045.35002, Windows Driver Store Version 32.0.32031.5009'
        }
        if ($url -like '*/amd-radeon-rx-9070-xt.html') { return "$web $full" }
        throw "Unexpected lookup $url"
    }
    function Get-Installer($url,$signer) {
        Assert-Equal $signer 'Advanced Micro Devices'
        $fixture.Downloads += $url
        if ($fixture.Replace) { $device.DriverVersion = $fixture.Replace }
        if ($failFull -and $url -eq $full) { return $null }
        return 'verified.exe'
    }
    function Invoke-Installer($file,[switch]$Driver) {
        Assert-Equal $file 'verified.exe'
        Assert-Equal $Driver.IsPresent $true
        $fixture.Launches++
        return 3010
    }

    $script:AmdSwLatest = $null
    $release = Get-AmdSoftwareLatest
    Assert-Equal $release.Url $full
    Assert-Equal $release.FallbackUrl $web
    Assert-Equal (Get-AmdDisplays $release).State 'unlisted'
    $state = New-UpdateProgress
    Assert-Equal (Invoke-RadeonSetup $state) $true
    Assert-Equal ($fixture.Downloads -join ',') $full
    Assert-Equal $state.PreviousDisplays[0].Version '32.0.31044.16'
    $state = $state | ConvertTo-Json -Depth 5 | ConvertFrom-Json
    $device.DriverVersion = '32.0.32031.5009'
    Assert-Equal (Test-AmdCompletion $state) $false
    Assert-Throws { Complete-AmdStage $state } '*Adrenalin is missing*'
    $noapps = $true
    Assert-Equal (Test-AmdCompletion $state) $true
    $noapps = $false
    $fixture.App = $true
    $fixture.Version = '26.11.1'
    Assert-Equal (Test-AmdCompletion $state) $false
    $fixture.Version = '26.12.1'
    Complete-AmdStage $state
    Assert-Equal $state.Driver ''
    Assert-Equal (Invoke-RadeonSetup $state) $false
    Assert-Equal $fixture.Launches 1

    # A release-matching driver alone still needs the app. Simulate a
    # failed full download and an app-only install via AMD Auto-Detect.
    $fixture.App = $false
    $failFull = $true
    $fixture.Downloads = @()
    Assert-Equal (Invoke-RadeonSetup $state) $true
    Assert-Equal ($fixture.Downloads -join ',') "$full,$web"
    Assert-Equal $fixture.Launches 2
    $fixture.App = $true
    Assert-Equal (Test-AmdCompletion $state) $true
    $state.TargetVersions = @()
    Assert-Equal (Test-AmdCompletion $state) $true
    $device.DriverVersion = '32.0.31044.16'
    Assert-Equal (Test-AmdCompletion $state) $false

    $fixture.App = $false
    $device.DriverVersion = '32.0.33000.1'
    Assert-Equal (Invoke-RadeonSetup (New-UpdateProgress)) $false
    Assert-Equal $fixture.Launches 2
    Assert-Equal $script:Manual.Count 1
    $script:Manual.Clear()
    $script:AmdSwLatest = $null
    $device.DriverVersion = '32.0.31044.16'
    $fixture.Replace = '32.0.33000.1'
    Assert-Equal (Invoke-RadeonSetup (New-UpdateProgress)) $false
    $fixture.Replace = $null
    $device.ConfigManagerErrorCode = 43
    Assert-Equal (Invoke-RadeonSetup (New-UpdateProgress)) $false
    $device.ConfigManagerErrorCode = 0
    $device.DriverVersion = '32.0.31044.16'
    $fixture.Busy = $true
    $state = New-UpdateProgress
    Assert-Throws { Invoke-RadeonSetup $state } '*Windows Update started*'
    Assert-Equal $state.Driver ''
    Assert-Equal $fixture.Launches 2
    Assert-Equal $fixture.Waits 4
    $fixture.Busy = $false
    $fixture.Pending = $true
    Assert-Equal (Invoke-RadeonSetup $state) $true
    Assert-Equal $fixture.Launches 2
    Assert-Equal $fixture.Restart 3
    $fixture.Pending = $false
    Assert-Equal (Invoke-RadeonSetup $state) $true
    $fixture.App = $true
    $fixture.Version = 'unreadable'
    Assert-Equal (Test-AmdCompletion $state) $false
    $fixture.Version = '26.12.1'
    Assert-Equal (Test-AmdCompletion $state) $true
    $fixture.Version = '26.11.1'
    $state = New-UpdateProgress
    Assert-Equal (Invoke-RadeonSetup $state) $true
    $state = $state | ConvertTo-Json -Depth 5 | ConvertFrom-Json
    Assert-Equal (Test-AmdCompletion $state) $false
    $fixture.Version = '26.12.1'
    Assert-Equal (Test-AmdCompletion $state) $true
    $script:AmdSwLatest = $null
    $fixture.Version = '26.12.2'
    $device.DriverVersion = '32.0.32031.4000'
    $before = $fixture.Downloads.Count
    Assert-Equal (Invoke-RadeonSetup (New-UpdateProgress)) $false
    Assert-Equal $fixture.Downloads.Count $before
    Assert-Equal ($script:Manual[-1] -like '*downgrade*') $true
    $script:Manual.Clear()
    $script:AmdSwLatest = $null
    $OsBuild = 19045
    Assert-Equal (Get-AmdSoftwareLatest).Url $web
    $script:AmdSwLatest = $null
    $OsBuild = 26100
    $device.Name = 'Microsoft Basic Display Adapter'
    Assert-Equal (Get-AmdSoftwareLatest).Url $web
    $script:AmdSwLatest = $null
}
Test-RadeonSetup

function Test-DriverStages {
    function Test-UpdateBusy { $false }
    function Register-UpdateResume($progress, [switch]$Checkpoint) {
        $script:steps += "save-$($progress.Driver)-$Checkpoint"
    }
    function Request-UpdateRestart { $script:steps += 'restart' }
    function Invoke-Installer { $script:steps += 'launch'; return $rc }
    function Test-RebootPending { $pending }
    function Start-Sleep {}
    function Info {}
    function Get-AmdChipsetInstalled { $actual }
    function Get-AmdSoftwareLatest { @{StoreVersions=@([version]'32.0.1.1')} }
    function Test-AmdSoftware { $true }
    function Get-AmdSoftwareInstalled { [version]'26.1.1' }
    function Get-AmdDisplays { @{Secondary=$false;State=$driverStatus;Device=@{Id=$gpu};Version=[version]'32.0.1.1'} }
    $InstallerOk = @(0,3010,1641)
    $state = New-UpdateProgress
    $script:steps = @()
    $pending = $false
    $actual = [version]'8.11.26.148'
    $rc = 2
    Assert-Equal (Invoke-AmdInstaller 'stub' 'chipset' $actual $state) $true
    Assert-Equal ($steps -join ',') 'save-chipset-True,launch,save-chipset-False,restart'
    $state = $state | ConvertTo-Json -Depth 5 | ConvertFrom-Json
    Assert-Equal $state.Driver 'chipset'
    $actual = [version]'8.0'
    Assert-Throws { Complete-AmdStage $state } '*could not be verified*'
    $actual = [version]'8.11.26.148'
    Complete-AmdStage $state
    Assert-Equal $state.Driver ''
    $script:steps = @()
    $actual = $null
    Assert-Throws { Invoke-AmdInstaller 'stub' 'chipset' '8.11.26.148' $state } '*code 2*unconfirmed*'
    Assert-Equal ($steps -join ',') 'save-chipset-True,launch'
    $pending = $true
    Assert-Throws { Invoke-AmdInstaller 'stub' 'chipset' '8.11.26.148' $state } '*Windows Update started*'
    Assert-Equal $state.Driver ''
    $pending = $false
    function Invoke-Installer { $script:steps += 'launch'; $fixture.AfterLaunch=$true; return $rc }
    $fixture = @{AfterLaunch=$false}
    function Test-RebootPending { $fixture.AfterLaunch }
    Assert-Equal (Invoke-AmdInstaller 'stub' 'chipset' '8.11.26.148' $state) $true
    function Test-RebootPending { $pending }
    Assert-Equal $state.Driver 'chipset'
    $pending = $false
    $actual = [version]'8.11.26.148'
    Complete-AmdStage $state
    $driverStatus = 'listed'
    $gpu = 'RX'
    Assert-Throws { Invoke-AmdInstaller 'stub' 'graphics' '26.1.1' $state } '*installer failed (code 2)*'
    $state = New-UpdateProgress
    $script:steps = @()
    $actual = [version]'8.0'
    $rc = 3010
    Assert-Equal (Invoke-AmdInstaller 'stub' 'chipset' $actual $state) $true
    Assert-Equal ($steps -join ',') 'save-chipset-True,launch,save-chipset-False,restart'
    Complete-AmdStage $state
    Assert-Equal $state.Driver ''
    $rc = 0
    $driverStatus = 'listed'
    $gpu = 'RX'
    Assert-Equal (Invoke-AmdInstaller 'stub' 'graphics' '26.1.1' $state) $false
    Assert-Equal $state.Driver ''
    $rc = 1641
    Assert-Equal (Invoke-AmdInstaller 'stub' 'graphics' '26.1.1' $state) $true
    Assert-Equal @($steps -eq 'restart').Count 1
    $state = $state | ConvertTo-Json -Depth 5 | ConvertFrom-Json
    $gpu = 'other'
    Assert-Equal (Test-AmdCompletion $state) $false
    $gpu = 'RX'
    Assert-Equal (Test-AmdCompletion $state) $true
    $driverStatus = 'signed'
    Assert-Equal (Test-AmdCompletion $state) $false
    $state.TargetVersions = @()
    Assert-Equal (Test-AmdCompletion $state) $false
    $state.PreviousDisplays[0].Version = '32.0.1.0'
    Assert-Equal (Test-AmdCompletion $state) $true
    $driverStatus = 'missing'
    Assert-Throws { Complete-AmdStage $state } '*could not be verified*'
    Assert-Equal $state.Driver 'graphics'
    $rc = 1
    Assert-Throws { Invoke-AmdInstaller 'stub' 'graphics' '26.1.1' $state } '*installer failed*'
    $script:polls = 0
    function Test-DriverInstallerBusy { ++$script:polls -le 3 }
    Wait-DriverInstaller 123 (Get-Date) (Get-Date).AddSeconds(30)
    Assert-Equal $script:polls 6
    Assert-Throws { Wait-DriverInstaller 123 (Get-Date) (Get-Date).AddSeconds(-1) } '*timed out*'
}

function Test-NetworkAndExtractor {
    function Warn {}
    function Info {}
    function Start-Sleep {}
    function Invoke-WebRequest($Uri,$TimeoutSec,$OutFile) {
        $script:timeouts += $TimeoutSec
        if ($OutFile) { [IO.File]::WriteAllText($OutFile,'partial') }
        throw 'timeout'
    }
    $script:timeouts = @()
    $dest = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
    Assert-Throws { Invoke-VendorRequest 'https://example.invalid' } '*timeout*'
    Assert-Throws { Invoke-VendorRequest 'https://example.invalid' $dest } '*timeout*'
    Assert-Equal ($timeouts -join ',') '30,30,30,900,900,900'
    Assert-Equal (Test-Path -LiteralPath "$dest.partial") $false
    Assert-Equal (Test-Path -LiteralPath $dest) $false
    function Test-Path { $available }
    function Install-App { throw 'Unexpected app install' }
    $noapps = $true
    $available = $false
    Assert-Equal (Get-NvidiaExtractor) $null
    $noapps = $false
    $sevenzip = $false
    Assert-Equal (Get-NvidiaExtractor) $null
    $available = $true
    Assert-Equal ((Get-NvidiaExtractor) -like '*7z.exe') $true
}
Test-NetworkAndExtractor

function Test-ReportingAndCleanup {
    function Warn {}
    $OsBuild = 26100
    Assert-Equal (Get-GraphicsPreference $null 2 19041) 'default'
    Assert-Equal (Get-GraphicsPreference 2 2 19041) 'enabled'
    Assert-Equal (Get-GraphicsPreference 1 2 19041) 'disabled'
    $OsBuild = 19045
    Assert-Equal (Get-GraphicsPreference 1 1 22621) 'unsupported'
    function Get-WindowsUpdates { 'new' }
    $script:WuPending = @('old')
    Assert-Equal (Get-WuPendingCached -Refresh) 'new'
    $DownloadRoot = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
    $Downloads = Join-Path $DownloadRoot 'ours'
    $other = Join-Path $DownloadRoot 'other'
    $createdRoot = $true
    try {
        [void][IO.Directory]::CreateDirectory($Downloads)
        [void][IO.Directory]::CreateDirectory($other)
        $script:OwnDownloads = $true
        $script:KeepDownloads = $true
        Clear-RunDownloads
        Assert-Equal (Test-Path -LiteralPath $Downloads) $true
        $script:KeepDownloads = $false
        Clear-RunDownloads
        Assert-Equal (Test-Path -LiteralPath $Downloads) $false
        Assert-Equal (Test-Path -LiteralPath $other) $true
    } finally { Remove-Item -LiteralPath $DownloadRoot -Recurse -Force }
}

Test-PartialUpdates
Test-DriverStages
Test-ReportingAndCleanup

function Get-CimInstance { return $null }
Assert-Equal (Test-DesktopOwner) $false
$NReboot = 1
Assert-Equal (Get-SetupExitCode) 0
$NMissing = 1
Assert-Equal (Get-SetupExitCode) 1
$NMissing = 0
$Manual = @('pending')
Assert-Equal (Get-SetupExitCode) 1
function Test-NvidiaTelemetry {
    function Test-Path { $true }
    function New-Object {
        $fake = [pscustomobject]@{StartInfo=@{};ExitCode=$fixture.Exit;StandardOutput=$stream;StandardError=$stream}
        $fake | Add-Member ScriptMethod Start { $true }
        $fake | Add-Member ScriptMethod WaitForExit { param($ms) $fixture.Wait=$ms; $fixture.Responds }
        $fake | Add-Member ScriptMethod Kill { $fixture.Killed=$true }
        $fake | Add-Member ScriptMethod Dispose { $fixture.Disposed=$true }
        $fake
    }
    $fixture = @{Exit=0; Responds=$true}
    $stream = [pscustomobject]@{}
    $stream | Add-Member ScriptMethod ReadToEndAsync {
        $task = [pscustomobject]@{Result='BAR1 Memory Usage  Total : 256 MiB'}
        $task | Add-Member ScriptMethod Wait { $true }
        $task
    }
    Assert-Equal ((Get-ReBarState) -like '*256 MiB*Confirm*') $true
    $fixture.Exit = 1
    Assert-Equal (Get-ReBarState) $null
    $fixture.Responds = $false
    $fixture.Disposed = $false
    Assert-Equal (Get-ReBarState) $null
    Assert-Equal $fixture.Killed $true
    Assert-Equal $fixture.Disposed $true
    Assert-Equal $fixture.Wait 8000
}
Test-NvidiaTelemetry

function Test-NvidiaWorkers {
    $worker = @{Name='setup.exe';ParentProcessId=123;CreationDate=(Get-Date)
        ExecutablePath='C:\NVIDIA\DisplayDriver\621.47\setup.exe'}
    function Get-CimInstance { $worker }
    Assert-Equal (Test-DriverInstallerBusy 456 ([datetime]::MinValue)) $true
    Assert-Equal (Test-DriverInstallerBusy 456 (Get-Date).AddSeconds(30)) $false
    $worker.ExecutablePath = 'C:\Downloads\other\setup.exe'
    Assert-Equal (Test-DriverInstallerBusy 456 ([datetime]::MinValue)) $false
    $worker.Name = '621.47-notebook-win10-win11-64bit-international-dch-whql.exe'
    Assert-Equal (Test-DriverInstallerBusy 456 ([datetime]::MinValue)) $true
}
Test-NvidiaWorkers

function Test-Nvidia {
    $OsBuild = 26100
    $script:NvLatest = $null
    $script:Manual = New-Object 'System.Collections.Generic.List[string]'
    $card = @{Vendor='NVIDIA';Id='PCI\VEN_10DE&DEV_2B85&SUBSYS_11941D05';Name='Basic';Problem=0;HasDriver=$false}
    $row = @{DeviceID=$card.Id;DriverProviderName='Microsoft';IsSigned=$true}
    $fixture = @{Cards=@(@{Vendor='AMD'},$card); Downloads=0; Runs=0}
    function Get-Gpus { $fixture.Cards }
    function Get-CimInstance { $row }
    function Test-Laptop { $fixture.Notebook }
    function Warn {}
    function Skip {}
    function Info {}
    function Assert-DriverReady {}
    function Get-NvidiaExtractor {}
    function Test-DriverInstallerBusy { $fixture.Busy }
    function Remove-Item {}
    function Get-ItemProperty { $fixture.App }
    function Get-Installer($url,$signer) {
        Assert-Equal ($signer -match 'NVIDIA Corporation') $true
        $fixture.Downloads++
        if ($fixture.Race) { $row.DriverVersion = $card.DriverVersion = '32.0.16.2200' }
        'mock.exe'
    }
    function Invoke-Installer { $fixture.Runs++; 0 }
    function Start-InstallRecord($id,$group,$version,$deviceId) {
        $fixture.Job = @{Id=$id;Version=$version;DeviceId=$deviceId}
    }
    function Complete-VendorInstall {}
    $fixture.Table = "| NVIDIA GeForce RTX 5090 | 2B85 |"
    $fixture.AppUrl = 'https://us.download.nvidia.com/nvapp/client/11.0.9.603/x64/NVIDIA_app_v11.0.9.603_x64.exe'
    function Invoke-VendorRequest($url) {
        if ($url -like '*README.md') { return $fixture.Table }
        if ($url -like '*nvidia-app/*') { return $fixture.AppUrl }
        "<LookupValueSearch><LookupValues><LookupValue><Name>$model</Name><ParentID>9</ParentID><Value>1</Value></LookupValue></LookupValues></LookupValueSearch>"
    }
    $model = 'GeForce RTX 5090'
    $pkg = @{Name='GeForce%20Game%20Ready%20Driver';Success='1';IsWHQL='1';IsBeta='0';IsCRD='0';Is64Bit='1';Version='621.47'
        DownloadURL='https://us.download.nvidia.com/Windows/621.47/621.47-desktop-win10-win11-64bit-international-dch-whql.exe'
        series=@(@{products=@(@{productName='NVIDIA%20GeForce%20RTX%205090'})})}
    function Get-Json($url) { $fixture.Query=$url; @{IDS=@(@{downloadInfo=$pkg})} }

    Assert-Equal (Get-NvidiaInstalled) $null
    Assert-Equal (Get-NvidiaLatest).Model $model
    Assert-Equal ($fixture.Query -match 'osID=135&') $true
    $script:NvLatest = $null
    $fixture.Table += "`n| GeForce RTX 3080 | 2B85 |"
    Assert-Equal (Get-NvidiaLatest) $null
    $fixture.Table += "`n| GeForce RTX 3060 Laptop GPU | 2B85 1D05 1194 |"
    Assert-Equal (Get-GeForceModel $card) 'GeForce RTX 3060 Laptop GPU'
    $fixture.Table = '| NVIDIA GeForce RTX 5090 | 2B85 |'
    $fixture.Notebook = $true
    Assert-Equal (Get-NvidiaLatest) $null
    $fixture.Notebook = $false
    $pkg.IsBeta = '1'
    Assert-Equal (Get-NvidiaLatest) $null
    $pkg.IsBeta = '0'
    $pkg.DownloadURL = $pkg.DownloadURL.Replace('desktop','notebook')
    Assert-Equal (Get-NvidiaLatest) $null
    $pkg.DownloadURL = $pkg.DownloadURL.Replace('notebook','desktop')
    $pkg.series[0].products[0].productName = 'GeForce RTX 4090'
    Assert-Equal (Get-NvidiaLatest) $null
    $pkg.series[0].products[0].productName = $model

    Install-NvidiaDriver
    Assert-Equal $fixture.Runs 1
    Assert-Equal $fixture.Job.DeviceId $card.Id
    Assert-Equal (Test-InstallRecord $fixture.Job) $false
    $card.Name = "NVIDIA $model"
    $card.HasDriver = $true
    $row.DriverProviderName = 'NVIDIA'
    $row.DriverVersion = $card.DriverVersion = '32.0.16.2147'
    Assert-Equal (Get-NvidiaInstalled) ([version]'621.47')
    Assert-Equal (Test-InstallRecord $fixture.Job) $true
    Install-NvidiaDriver
    Assert-Equal $fixture.Downloads 1
    Assert-Throws { Get-NvidiaInstalled 'another' } '*changed*'
    $row.IsSigned = $false
    Assert-Throws { Get-NvidiaInstalled } '*unverified*'
    $row.IsSigned = $true
    $card.Problem = 43
    Assert-Throws { Get-NvidiaInstalled } '*43*'
    $card.Problem = 0
    $row.DriverVersion = $card.DriverVersion = '32.0.16.2114'
    $fixture.Busy = $true
    Assert-Throws { Install-NvidiaDriver } '*Another driver installer*'
    Assert-Equal $fixture.Runs 1
    $fixture.Busy = $false
    $fixture.Race = $true
    Install-NvidiaDriver
    Assert-Equal $fixture.Downloads 3
    Assert-Equal $fixture.Runs 1
    $fixture.Race = $false

    Install-NvidiaApp
    Assert-Equal $fixture.Runs 2
    Assert-Equal $fixture.Job.Id 'NVIDIA.App'
    $fixture.App = @{DisplayName='NVIDIA app';Publisher='NVIDIA Corporation';DisplayVersion='11.0.9.603'}
    Assert-Equal (Test-InstallRecord $fixture.Job) $true
    Install-NvidiaApp
    Assert-Equal $fixture.Downloads 4
    $fixture.AppUrl = $fixture.AppUrl.Replace('/11.0.9.603/', '/11.0.9.600/')
    Assert-Throws { Get-NvidiaAppDownload } '*x64 installer*'
    $fixture.Cards += $card
    Assert-Throws { Get-NvidiaCard } '*2 active*'
}
Test-Nvidia

function Test-HardwareGeneralization {
    $AmdProducts = 'https://www.amd.com/en/support/downloads/drivers.html'
    $AmdSupport = 'https://www.amd.com/en/support/download/drivers.html'
    $board = @{ Maker='ASUS'; Model='ROG STRIX X870E-E' }
    function Get-Board { $board }
    Assert-Equal (Get-AmdChipsetPage) "$AmdProducts/chipsets/am5/x870e.html"
    $board = @{ Maker='MSI'; Model='MAG B550 TOMAHAWK' }
    Assert-Equal (Get-AmdChipsetPage) "$AmdProducts/chipsets/am4/b550.html"
    $board = @{ Maker='Gigabyte'; Model='X570 AORUS ELITE' }
    Assert-Equal (Get-AmdChipsetPage) "$AmdProducts/chipsets/am4/x570.html"
    $board = @{ Maker='OEM'; Model='CustomBoard' }
    Assert-Equal (Get-AmdChipsetPage) $AmdSupport
    Assert-Equal (Get-AmdRole @{ Id='PCI\VEN_1002&DEV_744C'; Name='Microsoft Basic Display Adapter' }) 'dedicated'
    Assert-Equal (Get-AmdRole @{ Id='PCI\VEN_1002&DEV_15BF'; Name='Microsoft Basic Display Adapter' }) 'integrated'
    Assert-Equal (Get-AmdRole @{ Id='PCI\VEN_1002&DEV_9999'; Name='AMD Radeon 780M Graphics' }) 'integrated'
    Assert-Equal (Get-AmdRole @{ Id='PCI\VEN_1002&DEV_9999'; Name='AMD Radeon RX 7900 XTX' }) 'dedicated'

    # -upgrade skips uninstalled apps without calling winget install.
    $script:skippedUpgrade = @()
    $script:wingetCalls = 0
    function Test-App { $false }
    function Test-AppUpdate { $false }
    function Test-Winget { $true }
    function Skip($msg) { $script:skippedUpgrade += $msg }
    function Fail($msg) { throw "Unexpected fail: $msg" }
    function winget { $script:wingetCalls++ }
    $upgrade = $true
    Install-App @{ Name='Discord'; Id='Discord.Discord' }
    $upgrade = $false
    Assert-Equal $script:wingetCalls 0
    Assert-Equal ($script:skippedUpgrade -join ',') 'Discord (not installed)'
}
Test-HardwareGeneralization
$script:LASTEXITCODE = 0  # Clear the simulated WinGet exit code.
Write-Host 'Windows behavior checks passed'
