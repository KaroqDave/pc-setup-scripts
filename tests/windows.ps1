# Load only the functions under test. Never invoke setup on a runner.
$ErrorActionPreference = 'Stop'
$file = Join-Path $PSScriptRoot '../windows/windows-setup.ps1'
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    (Resolve-Path $file).Path, [ref]$null, [ref]$errors)
if ($errors) { throw ($errors -join "`n") }
$names = 'Select-DeviceIds', 'Get-AsusState', 'Save-AsusMetadata', 'ConvertTo-Version',
    'Get-DriverStatus', 'Get-AsusStatus', 'Find-Devices', 'Test-WingetList',
    'Test-App', 'Test-AppUpdate', 'Get-SetupExitCode', 'Install-App', 'Test-DesktopOwner',
    'Get-SelectedApps', 'Install-SelectedApps', 'Test-Magician', 'Install-Magician',
    'Get-Gpus', 'Get-AmdRole', 'Get-AmdDisplays', 'Test-AmdSetupNeeded', 'Get-BiosChecklist',
    'New-UpdateProgress', 'Get-UpdateBatch', 'Select-WindowsUpdates', 'Invoke-UpdateRounds', 'Get-ResumeTaskName',
    'Register-UpdateResume', 'Read-UpdateProgress', 'Remove-UpdateResume', 'Request-UpdateRestart'
foreach ($fn in $ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]}, $true)) {
    if ($names -contains $fn.Name) { . ([scriptblock]::Create($fn.Extent.Text)) }
}

function Assert-Equal($actual, $expected) {
    if ($actual -ne $expected) { throw "Expected $expected, got $actual (line $($MyInvocation.ScriptLineNumber))" }
}

$package = [pscustomobject]@{ File = 'driver.zip'; Version = '2.0'; Sha256 = ('A' * 64) }
$hardware = 'PCI\VEN_10EC&DEV_8125'
$first = [pscustomobject]@{ Id = 'A'; Hw = @($hardware); Provider = 'Realtek'; Version = [version]'3.0' }
$second = [pscustomobject]@{ Id = 'B'; Hw = @($hardware); Provider = ''; Version = $null }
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
    $package.Sha256 = 'B' * 64
    Assert-Equal (Read-Status) 'unknown'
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
                              [switch]$all, [switch]$noapps, [switch]$offline) {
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
    function Get-CimInstance { $gpuList }
    $rx = @{ Name='AMD Radeon RX 9070 XT'; PNPDeviceID='PCI\VEN_1002&DEV_7550&SUBSYS_1234'; ConfigManagerErrorCode=0 }
    $igpu = @{ Name='Microsoft Basic Display Adapter'; PNPDeviceID='PCI\VEN_1002&DEV_13C0&REV_C1'; ConfigManagerErrorCode=0 }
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
    function Install-UpdateBatch($batch) {
        if ($badInstall) { throw 'install failed' }
        $script:installed += $batch[0].Type
        return $restart
    }
    $system = @{ Type=1; Title='System'; Identity=@{UpdateID='A'; RevisionNumber=1} }
    $driver = @{ Type=2; Title='Driver'; Identity=@{UpdateID='B'; RevisionNumber=2} }
    $offers = @(
        $system
        $driver
        @{ Type=1; BrowseOnly=$true }
        @{ Type=1; Categories=@(@{CategoryID='3689bdc8-b205-4af4-8d4a-a63924c5e9d5'}) }
        @{ Type=2; DriverClass='Display'; DriverManufacturer='Advanced Micro Devices, Inc.' }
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
    Assert-Throws { Invoke-UpdateRounds $state } '*still running*'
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
    Assert-Throws { Invoke-UpdateRounds (New-UpdateProgress) } '*install failed*'
    $broken = $true
    Assert-Throws { Invoke-UpdateRounds (New-UpdateProgress) } '*scan failed*'
}
Test-Servicing

function Test-ResumeLifecycle {
    # Exercise the real task builders on Windows. Never register or launch a task.
    function Test-DesktopOwner { $true }
    function Get-BootStamp { $bootStamp }
    function Confirm-UpdateRestart { $script:asked++; return $answer }
    function Restart-AfterUpdates { $script:reboots++ }
    function Warn {}
    $script:asked = 0
    $script:reboots = 0
    function Info {}
    function Register-ScheduledTask($Action, $Principal, $Trigger, $TaskName, $Description) {
        if ($deny) { throw 'registration denied' }
        $script:savedTask = @{ Action=$Action; Principal=$Principal; Trigger=$Trigger; TaskName=$TaskName; Description=$Description }
    }
    function Get-ScheduledTask { $script:savedTask }
    function Unregister-ScheduledTask { $script:savedTask = $null }
    if ($env:OS -eq 'Windows_NT') {
        $ResumeOwner = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    } else {
        $ResumeOwner = 'test'
        function New-ScheduledTaskAction($Argument) { @{Arguments=$Argument} }
        function New-ScheduledTaskPrincipal($RunLevel) { @{RunLevel=$RunLevel} }
        function New-ScheduledTaskTrigger { @{Delay='';EndBoundary=''} }
        function New-ScheduledTaskSettingsSet { @{} }
    }
    $PSCommandPath = 'C:\Setup Folder\windows-setup.ps1'
    $ResumeFile = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
    $ResumeTask = Get-ResumeTaskName
    $ResumeDescription = 'Test task'
    $SetupOptions = '-armoury -gaming -hwinfo -magician -norestart -tweaks'
    $bootStamp = '1'
    $norestart = $true
    try {
        $state = New-UpdateProgress
        Register-UpdateResume $state
        Request-UpdateRestart
        Assert-Equal $script:asked 0
        $norestart = $false
        $answer = $false
        Request-UpdateRestart
        Assert-Equal $script:reboots 0
        $answer = $true
        Request-UpdateRestart
        Assert-Equal $script:reboots 1
        Assert-Equal ($savedTask.Action.Arguments.EndsWith("-resume $SetupOptions")) $true
        Assert-Equal ("$($savedTask.Principal.RunLevel)" -in 'Limited','0') $true
        Assert-Throws { Read-UpdateProgress } '*waiting for a restart*'
        $bootStamp = '2'
        $restored = Read-UpdateProgress
        Assert-Equal $restored.Restarts 1
        Assert-Equal $restored.Options $SetupOptions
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
