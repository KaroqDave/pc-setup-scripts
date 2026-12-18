# Load only the functions under test. Never invoke setup on a runner.
$ErrorActionPreference = 'Stop'
$file = Join-Path $PSScriptRoot '../windows/windows-setup.ps1'
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    (Resolve-Path $file).Path, [ref]$null, [ref]$errors)
if ($errors) { throw ($errors -join "`n") }
$names = 'Select-DeviceIds', 'Get-AsusState', 'Save-AsusMetadata', 'ConvertTo-Version',
    'Get-DriverStatus', 'Get-AsusStatus', 'Find-Devices', 'Test-WingetList',
    'Test-App', 'Test-AppUpdate', 'Get-SetupExitCode', 'Install-App', 'Test-DesktopOwner'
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
