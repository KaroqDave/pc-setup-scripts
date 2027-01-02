# Exercise the shipping parsers with representative hardware. No setup or installs.
param([switch]$Signatures, [switch]$CheckDefinitions)
$ErrorActionPreference = 'Stop'
$files = @((Resolve-Path (Join-Path $PSScriptRoot '../windows/windows-setup.ps1')).Path) +
    @(Get-ChildItem (Join-Path $PSScriptRoot '../windows/lib/*.ps1') | Sort-Object Name | ForEach-Object { $_.FullName })
$asts = foreach ($f in $files) {
    $errors = $null
    $parsed = [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$errors)
    if ($errors) { throw ($errors -join [Environment]::NewLine) }
    $parsed
}
$names = 'Get-AmdGpuPage','Get-AmdChipsetPage','Find-AmdLink','Get-AmdSoftwareLatest',
    'Get-AmdChipsetLatest','Get-AsusPackages','Get-NvidiaCard','Get-GeForceModel','Get-NvidiaLatest','Get-NvidiaAppDownload','Select-DeviceIds',
    'Get-Json','ConvertTo-Version','Invoke-VendorRequest','Get-Installer','Info','Warn'
$functions = @(foreach ($ast in $asts) {
    $ast.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $names
    }, $true)
})
foreach ($name in $names) {
    $matchesForName = @($functions | Where-Object { $_.Name -eq $name })
    if ($matchesForName.Count -ne 1) { throw "Expected one definition for $name" }
    . ([scriptblock]::Create($matchesForName[0].Extent.Text))
}
foreach ($ast in $asts) {
    foreach ($stmt in $ast.EndBlock.Statements) {
        if ($stmt -is [Management.Automation.Language.AssignmentStatementAst] -and
            $stmt.Left.Extent.Text -in '$Apps','$AmdProducts','$AmdSupport','$AsusSkip','$AsusSkipTitle') {
            . ([scriptblock]::Create($stmt.Extent.Text))
        }
    }
}
if ($CheckDefinitions) {
    if (-not $AmdProducts -or -not $AsusSkip -or @($Apps | Where-Object { $_.Fallback }).Count -lt 2) {
        throw 'Missing vendor definitions'
    }
    Write-Host 'Vendor audit definitions loaded'
    return
}
if ($Signatures) {
    $Downloads = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
    [void][IO.Directory]::CreateDirectory($Downloads)
    try {
        $fallbacks = @($Apps | Where-Object { $_.Fallback })
        if ($fallbacks.Count -lt 2) { throw 'Missing fallback definitions' }
        foreach ($app in $fallbacks) {
            if (-not (Get-Installer $app.Fallback.Url $app.Fallback.Signer)) {
                throw "Failed to verify the signed fallback for $($app.Name)"
            }
            Write-Host "Verified publisher for $($app.Name)"
        }
    } finally { Remove-Item -LiteralPath $Downloads -Recurse -Force }
    exit 0
}

$OsBuild = 26100
function Get-Board { @{Model='TUF GAMING X870-PLUS WIFI'} }
$testMobile = $false
function Test-Laptop { $testMobile }
function Get-Gpus {
    @{Vendor='AMD'; Name='AMD Radeon RX 9070 XT'}
    $dev = if ($testMobile) { '2C18' } else { '2B85' }
    @{Vendor='NVIDIA'; Name='Microsoft Basic Display Adapter'; Id="PCI\VEN_10DE&DEV_$dev"}
}
$chip = Get-AmdChipsetLatest
$gpu = Get-AmdSoftwareLatest
$nv = Get-NvidiaLatest
$testMobile = $true
$mobile = Get-NvidiaLatest
$testMobile = $false
if ($mobile.Model -ne 'GeForce RTX 5090 Laptop GPU' -or $mobile.Url -notlike '*-notebook-*') {
    throw 'Check NVIDIA notebook driver lookup'
}
$nvApp = Get-NvidiaAppDownload
if ($nv.Model -ne 'GeForce RTX 5090' -or -not $nvApp.Version) { throw 'Check NVIDIA model table and app page' }
$board = @(Get-AsusPackages | Where-Object {
    $_.Url -match '^https://[a-z0-9.-]+\.asus\.com/' -and $_.Sha256 -match '^[a-f0-9]{64}$'
})
Write-Host "AMD X870 $($chip.Version), Radeon $($gpu.Version), NVIDIA $($nv.Version), notebook $($mobile.Version), NVIDIA App $($nvApp.Version), ASUS packages $($board.Count)"
if (-not $chip.Version -or -not $gpu.Version -or -not $gpu.StoreVersions) { throw 'Check AMD catalogs and release notes' }
if (-not $nv.Version -or $nv.Url -notmatch '^https://[a-z0-9.-]+\.nvidia\.com/') { throw 'Check NVIDIA driver lookup' }
if (-not $board.Count -or 'Bluetooth' -notin $board.Category) { throw 'Check the ASUS X870 driver catalog' }
