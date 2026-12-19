# Exercise the shipping parsers with representative hardware. No setup or installs.
param([switch]$Signatures)
$ErrorActionPreference = 'Stop'
$file = Join-Path $PSScriptRoot '../windows/windows-setup.ps1'
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    (Resolve-Path $file).Path, [ref]$null, [ref]$errors)
if ($errors) { throw ($errors -join [Environment]::NewLine) }
$names = 'Get-AmdGpuPage','Get-AmdChipsetPage','Find-AmdLink','Get-AmdSoftwareLatest',
    'Get-AmdChipsetLatest','Get-AsusPackages','Get-NvidiaLatest','Select-DeviceIds',
    'Get-Json','ConvertTo-Version','Invoke-VendorRequest','Get-Installer','Info','Warn'
foreach ($stmt in $ast.EndBlock.Statements) {
    if (($stmt -is [Management.Automation.Language.FunctionDefinitionAst] -and $names -contains $stmt.Name) -or
        ($stmt -is [Management.Automation.Language.AssignmentStatementAst] -and
         $stmt.Left.Extent.Text -in '$Apps','$AmdProducts','$AmdSupport','$AsusSkip','$AsusSkipTitle')) {
        . ([scriptblock]::Create($stmt.Extent.Text))
    }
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
function Test-Laptop { $false }
function Get-Gpus {
    @{Vendor='AMD'; Name='AMD Radeon RX 9070 XT'}
    @{Vendor='NVIDIA'; Name='NVIDIA GeForce RTX 5090'}
}
$chip = Get-AmdChipsetLatest
$gpu = Get-AmdSoftwareLatest
$nv = Get-NvidiaLatest
$board = @(Get-AsusPackages | Where-Object {
    $_.Url -match '^https://[a-z0-9.-]+\.asus\.com/' -and $_.Sha256 -match '^[a-f0-9]{64}$'
})
Write-Host "AMD X870 $($chip.Version), Radeon $($gpu.Version), NVIDIA $($nv.Version), ASUS packages $($board.Count)"
if (-not $chip.Version -or -not $gpu.Version -or -not $gpu.StoreVersions) { throw 'Check AMD catalogs and release notes' }
if (-not $nv.Version -or $nv.Url -notmatch '^https://[a-z0-9.-]+\.nvidia\.com/') { throw 'Check NVIDIA driver lookup' }
if (-not $board.Count -or 'Bluetooth' -notin $board.Category) { throw 'Check the ASUS X870 driver catalog' }
