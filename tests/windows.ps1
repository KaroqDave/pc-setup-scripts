# Load only the functions under test. Never invoke setup on a runner.
$ErrorActionPreference = 'Stop'
$file = Join-Path $PSScriptRoot '../windows/windows-setup.ps1'
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    (Resolve-Path $file).Path, [ref]$null, [ref]$errors)
if ($errors) { throw ($errors -join "`n") }
$names = 'Invoke-VendorRequest','Get-NvidiaExtractor','Save-InstallAttempt','Get-ResumeArguments',
    'Test-ResumeAccount','Get-AsusPackages','Get-DeviceInventory','Select-DeviceIds', 'Get-AsusState', 'Save-AsusMetadata', 'ConvertTo-Version',
    'Get-DriverStatus', 'Get-AsusStatus', 'Get-AsusPending', 'Test-AsusOverlap', 'Find-Devices', 'Test-WingetList',
    'Test-App', 'Test-AppUpdate', 'Get-SetupExitCode', 'Install-App', 'Test-DesktopOwner',
    'Get-SelectedApps', 'Install-SelectedApps', 'Test-Magician', 'Install-Magician',
    'Get-Gpus', 'Get-AmdRole', 'Get-AmdDisplays', 'Test-AmdSetupNeeded', 'Get-BiosChecklist',
    'New-UpdateProgress', 'Get-UpdateBatch', 'Select-WindowsUpdates', 'Invoke-UpdateRounds', 'Get-ResumeTaskName',
    'Wait-UpdateIdle', 'Get-ResumeTask', 'Test-ResumeReady', 'Save-UpdateProgress',
    'Get-GraphicsPreference','Test-SecondaryDisplayOffer','Test-AmdCompletion','Complete-AmdStage',
    'Invoke-AmdInstaller','Wait-DriverInstaller','Clear-RunDownloads','Get-WuPendingCached','Install-UpdateBatch',
    'Register-UpdateResume', 'Read-UpdateProgress', 'Remove-UpdateResume', 'Request-UpdateRestart'
foreach ($fn in $ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]}, $true)) {
    if ($names -contains $fn.Name) { . ([scriptblock]::Create($fn.Extent.Text)) }
}

function Assert-Equal($actual, $expected) {
    if ($actual -ne $expected) { throw "Expected $expected, got $actual (line $($MyInvocation.ScriptLineNumber))" }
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
$queryOutput = @('Name Id Version Available', '-----------------', 'Example.App 1 2')
Assert-Equal (Test-AppUpdate $app) $true
$queryCode = 5
function Fail($message) { $script:failure = $message }
Install-App $app
if ($failure -notlike '*exit 5*') { throw 'Unexpected WinGet errors must stop installation' }

# Use the actual app list and switches, with no downloads or installer processes.
function Get-OptionalInstalls([switch]$hwinfo, [switch]$magician, [switch]$tuning,
                              [switch]$firefox, [switch]$chrome,
                              [switch]$lghub, [switch]$gaming, [switch]$all, [switch]$noapps, [switch]$offline) {
    foreach ($stmt in $ast.EndBlock.Statements) {
        if ($stmt -is [System.Management.Automation.Language.AssignmentStatementAst] -and
            $stmt.Left.Extent.Text -in '$Apps', '$AppGroups') {
            . ([scriptblock]::Create($stmt.Extent.Text))
        }
    }
    function Step {}
    function Test-Winget { -not $offline }
    function Install-App($app) { if ($app.Group -ne 'base') { $app.Id } }
    function Install-Magician { 'Magician' }
    Install-SelectedApps
}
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

function Test-MagicianInstall {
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
    Assert-Equal (Install-Magician) $null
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
    Assert-Equal (Test-AmdSetupNeeded $pair $false $null $latest) $false
    $offer = @{ DriverHardwareID='PCI\VEN_1002&DEV_13C0'; DriverManufacturer=$provider }
    Assert-Equal (Test-SecondaryDisplayOffer $offer $pair) $true
    function Get-MainGpuVendor { 'AMD' }
    $offer.Type = 2
    $offer.DriverClass = 'Display'
    Assert-Equal @(Select-WindowsUpdates @($offer)).Count 1
    $offer.Title = 'AMD - Display - 32.0.10.1'
    $better = $offer.Clone()
    $better.Title = 'AMD - Display - 32.0.10.20'
    $better.DriverHardwareID = 'PCI\VEN_1002&DEV_13C0&REV_C1'
    $optional = $offer.Clone()
    $optional.BrowseOnly = $true
    $optional.DriverVerDate = (Get-Date)
    Assert-Equal (@(Select-WindowsUpdates @($optional,$offer,$better)).Title -join ',') $better.Title
    $offer.DriverVerDate = (Get-Date)
    $better.DriverVerDate = $offer.DriverVerDate.AddDays(-1)
    Assert-Equal (@(Select-WindowsUpdates @($better,$offer)).Title -join ',') $offer.Title
    $latest.StoreVersions = @([version]'32.0.8.2',[version]'32.0.10.2')
    Assert-Equal (@(Get-AmdDisplays $latest)[1].State) 'older'
    $latest.StoreVersions = @([version]'32.0.8.2',[version]'32.0.11.2')
    Assert-Equal (@(Get-AmdDisplays $latest)[1].State) 'unlisted'
    $offer.DriverHardwareID = 'PCI\VEN_1002&DEV_7550'
    Assert-Equal (Test-SecondaryDisplayOffer $offer $pair) $false
    Assert-Equal @(Select-WindowsUpdates @($offer)).Count 0
    $offer.DriverHardwareID = 'PCI\VEN_1002'
    Assert-Equal (Test-SecondaryDisplayOffer $offer $pair) $false
    $latest.StoreVersions = @([version]'32.0.11.2', [version]'32.0.12.3')
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays $latest) $true $v $latest) $true
    $signed = $false
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays) $true $v $latest) $true
    $signed = $true
    $provider = 'Microsoft'
    Assert-Equal (Test-AmdSetupNeeded @(Get-AmdDisplays) $true $v $latest) $true
    $provider = 'Advanced Micro Devices, Inc.'
    Assert-Equal (Test-AmdSetupNeeded $pair $true ([version]'25.1') $latest) $true
    $rx.Name = 'Microsoft Basic Display Adapter'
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

function Test-Servicing {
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
        if ($script:scans -eq 1) { return @($driver, $system) }
        if ($script:scans -eq 2) { return $driver }
    }
    function Install-UpdateBatch($batch,$progress) {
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
    Assert-Equal @($warnings -like '*Bad download*').Count 1
    Assert-Equal @($warnings -like '*Bad install*').Count 1
}

function Test-DriverStages {
    function Register-UpdateResume($progress, [switch]$Checkpoint) {
        $script:steps += "save-$($progress.Driver)-$Checkpoint"
    }
    function Request-UpdateRestart { $script:steps += 'restart' }
    function Invoke-Installer { $script:steps += 'launch'; return $rc }
    function Test-RebootPending { $false }
    function Start-Sleep {}
    function Info {}
    function Get-AmdChipsetInstalled { $actual }
    function Get-AmdSoftwareLatest { @{StoreVersions=@([version]'32.0.1.1')} }
    function Get-AmdSoftwareInstalled { $null }
    function Get-AmdDisplays { @{Secondary=$false;State=$driverStatus;Device=@{Id=$gpu};Version=[version]'32.0.1.1'} }
    $InstallerOk = @(0,3010,1641)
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
$script:LASTEXITCODE = 0  # Clear the simulated WinGet exit code.
Write-Host 'Windows behavior checks passed'
