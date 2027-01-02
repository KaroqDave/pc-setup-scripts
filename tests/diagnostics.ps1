# Run the diagnostics entry point against isolated fixture paths and event data.
$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ('PC setup ' + [guid]::NewGuid())
$eventTime = (Get-Date).AddMinutes(-3)
$source = Join-Path $PSScriptRoot '../windows'
$fixture = Join-Path $root 'Mock'
function Get-CimInstance($ClassName) {
    [pscustomobject]@{Name='Radeon';DisplayName='AMD';DeviceName='RX 9070 XT';DriverVersion='32.0.1.1';Caption='Windows'}
}
function Get-ItemProperty { [pscustomobject]@{DisplayName='NVIDIA App';HwSchMode=2} }
function Get-PnpDevice { [pscustomobject]@{ FriendlyName='Radeon'; InstanceId='PCI';Status='OK' } }
function Get-PnpDeviceProperty { [pscustomobject]@{ KeyName='DEVPKEY_Device_InstallDate'; Data='test-install-date' } }
function Get-Process {}
function Get-WinEvent($FilterHashtable) {
    if ($FilterHashtable.LogName -like '*Dxg*') { throw 'Optional channel unavailable' }
    $login = $FilterHashtable.LogName -like '*Session*'
    $ev = [pscustomobject]@{
        TimeCreated=$eventTime.AddSeconds(-10); ProviderName='Display'; Level=2; Id=4101
        RecordId=1; Message='amdwddmg C:\Users\SampleUser\trace S-1-5-21-1-1-1-2 test@example.invalid 192.168.9.33 AA:BB:CC:DD:EE:FF'
    }
    if ($login) { $ev.Id=21; $ev.Message='PRIVATE_LOGIN_NAME' }
    $ev | Add-Member ScriptMethod ToXml { '<Event><Computer>PRIVATE_NAME</Computer><Data>PCI Express</Data></Event>' }
    $ev
}
function Test-Admin { throw 'Diagnostics must not request elevation' }
try {
    $wer = Join-Path $fixture 'Microsoft/Windows/WER/ReportArchive/Kernel_141_sample'
    $dump = Join-Path $fixture 'LiveKernelReports/WATCHDOG'
    foreach ($directory in $wer,$dump) { [void][IO.Directory]::CreateDirectory($directory) }
    Set-Content -LiteralPath (Join-Path $wer 'Report.wer') -Encoding Unicode -Value @(
        'EventType=LiveKernelEvent', "EventTime=$($eventTime.ToFileTimeUtc())", 'Sig[0].Value=141', 'Private=SECRET_CONTENT')
    Set-Content -LiteralPath (Join-Path $dump 'sample.dmp') -Value 'SECRET_CONTENT'
    [void][IO.Directory]::CreateDirectory((Join-Path $fixture 'INF'))
    Set-Content -LiteralPath (Join-Path $fixture 'INF/setupapi.dev.log') -Value @(
        '>>>  [Device Install - PCI\VEN_1002&DEV_7550]',
        '     cmd: C:\AMD\Setup.exe /user=VisibleName /custom=PRIVATE_ARGUMENT',
        '     inf: C:\AMD\known.inf')
    $setup = Join-Path $root 'windows-setup.ps1'
    Copy-Item (Join-Path $source 'windows-setup.ps1') $setup
    Copy-Item (Join-Path $source 'lib') (Join-Path $root 'lib') -Recurse
    $collector = Get-Content -LiteralPath (Join-Path $source 'windows-diagnostics.ps1') -Raw
    foreach ($var in 'SystemRoot','SystemDrive','ProgramData','ProgramFiles') {
        $collector = $collector.Replace('$env:' + $var, '$fixture')
    }
    Set-Content -LiteralPath (Join-Path $root 'windows-diagnostics.ps1') -Value $collector -Encoding ASCII
    try {
        & $setup -diagnostics -gaming
        throw 'Mixed mode accepted'
    } catch { if ($_.Exception.Message -notlike '*diagnostics by itself*') { throw } }
    Set-Content -LiteralPath (Join-Path $root 'VERSION.txt') -Value 'v1.8.0' -Encoding ASCII
    & $setup -diagnostics -profile developer
    $archives = @(Get-ChildItem -LiteralPath $root -Filter 'windows-diagnostics-*.zip')
    if ($archives.Count -ne 1 -or (Test-Path (Join-Path $root 'windows-setup.log'))) { throw 'Wrong output' }
    $zip = [IO.Compression.ZipFile]::OpenRead($archives[0].FullName)
    try {
        $body = foreach ($entry in $zip.Entries) {
            if ($entry.Name -notlike '*.txt') { throw 'Unexpected binary in archive' }
            $reader = [IO.StreamReader]::new($entry.Open())
            try { $reader.ReadToEnd() } finally { $reader.Dispose() }
        }
        $text = $body -join ' '
        foreach ($needle in 'Selected apps:', 'buildtools', 'Windows Update: True', 'Settings: none', 'Setup version: v1.8.0','Profile: developer','Selected switches: -dev -nogaming','NVIDIA App','known.inf','HwSchMode = 2','sample.dmp','test-install-date','Optional channel unavailable',
            'LiveKernelEvent 141 / 10','PCI Express') {
            if (-not $text.Contains($needle)) { throw "Missing $needle" }
        }
        if ($text -match '192.168.9.33|AA:BB:CC|PRIVATE_ARGUMENT|VisibleName|SECRET_CONTENT|PRIVATE_LOGIN_NAME|PRIVATE_NAME|SampleUser|test@example|S-1-5-21-') {
            throw 'Unexpected private content in the archive'
        }
    } finally { $zip.Dispose() }
} finally {
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
Write-Host 'Windows diagnostics checks passed'
