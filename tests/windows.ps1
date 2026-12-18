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
    'Get-SelectedApps', 'Install-SelectedApps', 'Test-Magician', 'Install-Magician'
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
