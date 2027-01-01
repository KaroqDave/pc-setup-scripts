# Windows 10/11, PowerShell 5.1. Called by windows-setup.cmd -diagnostics.
# Includes NVIDIA display events, drivers, services and app versions.
# Create a text-only ZIP next to this file. Review before sharing.
# No uploads, new event subscriptions, policy changes, driver queries online,
# memory dump contents, command lines or full registry exports.
[CmdletBinding()]
param(
    [ValidateRange(1,30)][int]$Days = 7,
    [ValidatePattern('^(development|v[0-9]+\.[0-9]+\.[0-9]+)$')][string]$SetupVersion = 'development',
    [ValidateSet('default','minimal','gaming','developer','workstation','custom')][string]$SetupProfile = 'default',
    [ValidatePattern('^(-[a-z]+( -[a-z]+)*)?$')][string]$Selections = '',
    [ValidatePattern('^[a-zA-Z0-9 ,:-]+$')][string[]]$Plan = @()
)

$ErrorActionPreference = 'Stop'
$since = (Get-Date).AddDays(-$Days)
$notes = New-Object 'System.Collections.Generic.List[string]'
$files = [ordered]@{}
$gpu = 'nvlddmkm|nvidia|igdkmd|Intel.*Graphics|VEN_10DE|amdkmd|amdwddm|amduw|amdfendr|amdfend|atikmp|atikmd|radeon|adrenalin|AMDSoftware|AMDRSS|AMD Crash|AMD External|AMD Install|AMD.*Display|Advanced Micro Devices.*Display|VEN_1002|dxgkrnl|dxgmms|LiveKernelEvent|BlueScreen|dwm\.exe|DisplayDriverUninstaller|DDU v'
$apps = "$gpu|Armoury|AuraService|iCUE|RTSS|Afterburner|HWiNFO|GPU.?Tweak|GameBar|Discord|Overwolf|lghub|Wallpaper32|Wallpaper64|RzChroma|ASUS.*service|AMDRyzenMaster|AMD.*V-Cache"
$device = "$gpu|PCI Express|PCIe|WHEA|HardwareError|Watchdog|stornvme|storport|volmgr|BugCheck|Kernel-Power"
function Clean([string]$text) {
    if ($env:USERPROFILE) { $text = $text -replace [regex]::Escape($env:USERPROFILE),'[profile]' }
    if ($env:COMPUTERNAME) { $text = $text -replace ('(?i)\b'+[regex]::Escape($env:COMPUTERNAME)+'\b'),'[computer]' }
    $text = $text -replace '(?i)[a-z]:\\Users\\[^\\/\r\n"<>]+','[profile]'
    $text = $text -replace 'S-1-5-21-(\d+-){3}\d+','[user-sid]'
    $text = $text -replace '(?i)\b[\w.%+-]+@[\w.-]+\.[a-z]{2,}\b','[email]'
    $text = $text -replace '(?i)https?://[^\s"''<>]+','[url]'
    $text = $text -replace '(?i)\[computer\]\\[^\\\s"''<>]+','[computer]\[user]'
    $text = $text -replace '(?i)\b(?:[a-f0-9]{2}[:-]){5}[a-f0-9]{2}\b','[address]'
    $text = $text -replace '\b(?:10\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])|192\.168)\.\d{1,3}\.\d{1,3}\b','[address]'
    if ($env:USERNAME) { $text = $text -replace ('(?i)\b'+[regex]::Escape($env:USERNAME)+'\b'),'[user]' }
    $text = $text -replace '(?im)^.*(?:command[\s_-]*line|befehlszeile|\bcmd(?:\.exe|line)?\s*[:=]|\b(?:cmd|powershell|pwsh)\.exe\s|password|api[_-]?key|(?:access[_-]?)?token|(?:auth|secret)\s*[:=]).*$', '[sensitive line omitted]'
    $text = $text -replace '(?i)\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b','[guid]'
    $text
}
function Section($name,[scriptblock]$read) {
    Write-Host "Reading $name ..."
    try {
        $body = (& $read | Out-String -Width 8192).Trim()
        if ($body) { $files["$name.txt"] = Clean $body }
        else { $notes.Add("$name - no matching records found.") }
    } catch { $notes.Add("$name - $($_.Exception.Message)") }
}
function Inventory($class,$fields) {
    try {
        "[$class]"
        Get-CimInstance -ClassName $class -OperationTimeoutSec 20 | Format-List -Property $fields | Out-String -Width 1024
    } catch { $notes.Add("$class - $($_.Exception.Message)") }
}
Section 'Setup' {
    "Setup version: $SetupVersion"
    "Profile: $SetupProfile"
    "Selected switches: $Selections"
    $Plan
}
Section 'System' {
    "Collected locally at $((Get-Date).ToString('o'))"
    "Time zone $([TimeZoneInfo]::Local.Id)"
    "Event window starts $($since.ToString('o'))"
    "Running PowerShell $($PSVersionTable.PSVersion)"
    Inventory Win32_OperatingSystem @('Caption','BuildNumber','Version','LastBootUpTime','InstallDate')
    Inventory Win32_BaseBoard @('Manufacturer','Product','Version')
    Inventory Win32_BIOS @('SMBIOSBIOSVersion','ReleaseDate')
    Inventory Win32_Processor @('Name','NumberOfCores','NumberOfLogicalProcessors')
    Inventory Win32_PhysicalMemory @('Manufacturer','PartNumber','Capacity','Speed','ConfiguredClockSpeed')
    Inventory Win32_DiskDrive @('Model','FirmwareRevision','Status')
    Inventory Win32_VideoController @('Name','PNPDeviceID','DriverVersion','DriverDate','InfFilename','ConfigManagerErrorCode','Status','CurrentHorizontalResolution','CurrentVerticalResolution','CurrentRefreshRate')
    Get-CimInstance -Namespace root\cimv2\power -ClassName Win32_PowerPlan -Filter 'IsActive=True' -OperationTimeoutSec 15 |
        Select-Object -ExpandProperty ElementName
}
Section 'Display-drivers' {
    Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceClass='DISPLAY' OR DeviceID LIKE 'PCI%VEN_1002%' OR DeviceID LIKE 'PCI%VEN_10DE%'" -OperationTimeoutSec 30 |
        Format-List DeviceName,DeviceID,DriverProviderName,DriverVersion,DriverDate,InfName,IsSigned,Signer
}
Section 'Display-devices' {
    Get-CimInstance Win32_PnPEntity -Filter "PNPClass='Display' OR DeviceID LIKE 'PCI%VEN_1002%' OR DeviceID LIKE 'PCI%VEN_10DE%'" -OperationTimeoutSec 20 |
        Format-List Name,DeviceID,Service,Present,ConfigManagerErrorCode,Status
}
Section 'GPU-device-details' {
    # Query existing PnP properties only. Unsupported properties are omitted.
    $fields = 'DEVPKEY_Device_DriverVersion','DEVPKEY_Device_DriverDate','DEVPKEY_Device_DriverInfPath',
        'DEVPKEY_Device_DriverProvider','DEVPKEY_Device_InstallDate','DEVPKEY_Device_FirstInstallDate',
        'DEVPKEY_Device_LastArrivalDate','DEVPKEY_Device_ProblemCode','DEVPKEY_Device_ProblemStatus',
        'DEVPKEY_Device_LocationInfo','DEVPKEY_Device_Parent','DEVPKEY_PciDevice_CurrentLinkSpeed',
        'DEVPKEY_PciDevice_CurrentLinkWidth','DEVPKEY_PciDevice_MaxLinkSpeed','DEVPKEY_PciDevice_MaxLinkWidth'
    foreach ($card in Get-PnpDevice -Class Display -PresentOnly) {
        "$($card.FriendlyName)  $($card.Status)"
        Get-PnpDeviceProperty -InstanceId $card.InstanceId -ErrorAction SilentlyContinue |
            Where-Object { $_.KeyName -in $fields -and $null -ne $_.Data } |
            ForEach-Object { "$($_.KeyName) = $($_.Data)" }
    }
}
Section 'Graphics-settings' {
    $settings = [ordered]@{
        'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' = 'HwSchMode','TdrLevel','TdrDelay','TdrDdiDelay','TdrLimitTime','TdrLimitCount'
        'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' = 'OverlayTestMode'
        'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' = 'DirectXUserGlobalSettings'
        'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' = 'HiberbootEnabled'
        'HKLM:\SOFTWARE\AMD\CN' = 'RadeonSoftwareVersion','DriverVersion'
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' = 'DisplayVersion','CurrentBuild','UBR'
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' = 'ExcludeWUDriversInQualityUpdate'
        'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl' = 'CrashDumpEnabled','LogEvent','AutoReboot'
    }
    foreach ($key in $settings.Keys) {
        "[$key]"
        $values = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
        foreach ($prop in $settings[$key]) {
            $v = $values.$prop
            if ($null -eq $v) { $v = '(not set or unavailable)' }
            "$prop = $v"
        }
    }
}
Section 'Related-apps' {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty -Path $keys -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -match "AMD|$apps|NVIDIA.*(Graphics|Display|App|PhysX|Grafik|Control Panel)|RivaTuner|Samsung Magician" } |
        Format-List DisplayName,DisplayVersion,InstallDate
    'Related processes running now'
    Get-Process | Where-Object { $_.ProcessName -match "^AMD|^NVIDIA|^NVDisplay|^nvcontainer|$apps" } | Select-Object -ExpandProperty ProcessName -Unique
}
Section 'Startup-and-services' {
    Get-CimInstance Win32_StartupCommand -OperationTimeoutSec 20 |
        Where-Object { $_.Name -match "^AMD|^NVIDIA|^NVDisplay|^nvcontainer|$apps" } | Select-Object -ExpandProperty Name -Unique
    Get-CimInstance Win32_Service -OperationTimeoutSec 20 |
        Where-Object { $_.DisplayName -match "^AMD|^NVIDIA|^NVDisplay|^nvcontainer|$apps" } | Format-List DisplayName,State,StartMode
}

# Preserve event IDs and named payloads even if the message DLL is missing
# after a driver removal. Limit the size and scope of each query.
$timeline = New-Object 'System.Collections.Generic.List[string]'
$seen = @{}
$signIns = [Collections.Generic.List[datetime]]::new()
$findings = [Collections.Generic.List[string]]::new()
$crashes = @{}
function Add-CrashFinding($lines) {
    $data = @{}
    foreach ($line in $lines) {
        if ($line -match '^([^=]+)=(.*)$') { $data[$Matches[1]] = $Matches[2] }
    }
    if ($data.EventType -notin 'LiveKernelEvent','BlueScreen') { return }
    try { $at = [datetime]::FromFileTimeUtc([long]$data.EventTime).ToLocalTime() } catch { return }
    $code = $data['Sig[0].Value']
    $key = "$($data.EventTime)/$code"
    if ($at -lt $since -or $crashes.ContainsKey($key)) { return }
    $crashes[$key] = $true
    $last = $signIns | Where-Object { $_ -le $at } | Sort-Object -Descending | Select-Object -First 1
    $delay = if ($last) { ' / {0:F1}s since last recorded sign-in' -f ($at - $last).TotalSeconds } else { '' }
    $findings.Add("$($at.ToString('o'))  $($data.EventType) $code$delay  $($data['Response.BucketId'])")
}
function Events($label,$log,$criteria,$match,[int]$limit,[switch]$TimesOnly) {
    $query = @{ LogName=$log; StartTime=$since }
    foreach ($k in $criteria.Keys) { $query[$k] = $criteria[$k] }
    $count = 0
    try {
        Get-WinEvent -FilterHashtable $query -MaxEvents $limit -ErrorAction Stop | ForEach-Object {
            $ev = $_
            $uid = "$log/$($ev.RecordId)"
            if ($seen.ContainsKey($uid)) { return }
            $msg = ''
            $raw = ''
            if (-not $TimesOnly) {
                try { $msg = $ev.Message } catch {}
                try { $raw = $ev.ToXml() } catch {}
                if ($match -and "$($ev.ProviderName) $msg $raw" -notmatch $match) { return }
            }
            $seen[$uid] = $true
            $count++
            $head = "$($ev.TimeCreated.ToString('o'))  $($ev.ProviderName)  ID $($ev.Id)  Level $($ev.Level)  [$uid]"
            $timeline.Add($head)
            if ($TimesOnly -and $ev.Id -eq 21) { $signIns.Add($ev.TimeCreated) }
            if ($ev.ProviderName -match 'WHEA-Logger|^Display$|^amduw|^nvlddmkm' -or
                ($ev.ProviderName -match 'Kernel-PnP' -and $ev.Id -eq 411)) {
                $findings.Add($head)
            }
            if ($ev.ProviderName -match 'WindowsUpdateClient' -and $ev.Id -in 19,20,43 -and
                "$msg $raw" -match 'Display|Grafik|Radeon|NVIDIA') {
                $findings.Add("$head  $msg")
            }
            $head
            if ($msg) { $msg }
            if ($raw -and $ev.ProviderName -match 'WHEA|Display|^nvlddmkm|^AMD|^ati|Kernel-Power|BugCheck|WER-SystemErrorReporting|DxgKrnl|Kernel-PnP|WindowsUpdateClient') {
                $raw -replace '<Computer>[^<]+</Computer>','<Computer>redacted</Computer>'
            }
            ''
        }
    } catch {
        if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') { $notes.Add("$label - $($_.Exception.Message)") }
    }
    $notes.Add("$label - $count unique events saved, query limited to $limit recent records.")
}
Section 'System-events' {
    Events 'WHEA' System @{ProviderName='Microsoft-Windows-WHEA-Logger'} '' 150
    Events 'Display resets' System @{Id=4101} '' 250
    Events 'Boot and shutdown' System @{Id=12,13,41,1001,1074,6005,6006,6008} 'Kernel-General|Kernel-Power|EventLog|BugCheck|WER-SystemErrorReporting|USER32' 450
    Events 'System warnings and failures' System @{Level=1,2,3} "$device|^disk |^Ntfs |Kernel-PnP|DriverFrameworks|Display|$apps" 5000
    # A missing provider aborts a combined query on Windows PowerShell.
    foreach ($source in 'Display','AMD*','nvlddmkm','igdkmd*') {
        Events $source System @{ProviderName=$source} '' 350
    }
}
Section 'Application-events' {
    Events 'Application failures and WER' Application @{Id=1000,1001,1002,1026} "$apps|AppHang.*AMD|d3d11|d3d12|dxgi|hardwareerror|MoAppCrash.*AMD" 3500
    Events 'Other application errors' Application @{Level=1,2,3} "$apps|AMDCIM|amdx|dxgi" 2000
}
Section 'Install-and-boot-events' {
    Events 'Driver updates' System @{ProviderName='Microsoft-Windows-WindowsUpdateClient'} 'AMD|Advanced Micro Devices|Radeon|Display|NVIDIA|Grafik|KB\d{6,8}' 500
    Events 'Windows Update' 'Microsoft-Windows-WindowsUpdateClient/Operational' @{} 'AMD|Advanced Micro Devices|Radeon|Display|NVIDIA|Grafik' 1500
    Events 'PnP' 'Microsoft-Windows-Kernel-PnP/Configuration' @{} "$gpu|4d36e968-e325-11ce-bfc1-08002be10318" 4000
    Events 'Device setup' 'Microsoft-Windows-DeviceSetupManager/Admin' @{} $gpu 1500
    Events 'Code integrity' 'Microsoft-Windows-CodeIntegrity/Operational' @{} "$gpu|\\amd\w+\.sys" 800
    Events 'Graphics kernel' 'Microsoft-Windows-DxgKrnl/Operational' @{Level=1,2,3} '' 350
    Events 'Login and shell times only' 'Microsoft-Windows-TerminalServices-LocalSessionManager/Operational' @{Id=21,22,25} '' 120 -TimesOnly
    Events 'Boot durations' 'Microsoft-Windows-Diagnostics-Performance/Operational' @{Id=100} '' 50
}
Section 'Timeline' { $timeline | Sort-Object }

Section 'Reliability' {
    $from = $since.ToUniversalTime().ToString('yyyyMMddHHmmss.000000') + '+000'
    Get-CimInstance Win32_ReliabilityRecords -Filter "TimeGenerated >= '$from'" -OperationTimeoutSec 30 |
        Where-Object { "$($_.SourceName) $($_.ProductName) $($_.Message)" -match "$device|$apps|WindowsUpdateClient|EventLog|Hardwarefehler" } |
        Sort-Object TimeGenerated -Descending | Select-Object -First 300 |
        Format-List TimeGenerated,SourceName,EventIdentifier,ProductName,Message
}
Section 'Crash-signatures' {
    foreach ($store in 'ReportArchive','ReportQueue') {
        $base = "$env:ProgramData\Microsoft\Windows\WER\$store"
        Get-ChildItem -LiteralPath $base -Directory -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -ge $since -and $_.Name -match "^(Kernel_|BlueScreen|LiveKernelEvent)|$apps" } |
            Sort-Object LastWriteTime -Descending | Select-Object -First 100 | ForEach-Object {
                $report = Join-Path $_.FullName 'Report.wer'
                if (Test-Path -LiteralPath $report -PathType Leaf -ErrorAction SilentlyContinue) {
                    "$($_.LastWriteTime.ToString('o'))  $store"
                    $lines = Get-Content -LiteralPath $report -ErrorAction SilentlyContinue |
                        Where-Object { $_ -match '^(EventType|EventTime|FriendlyEventName|AppName|AppVersion|Sig\[\d+\]\.(Name|Value)|Response\.BucketId|Response\.LegacyBucketId|ReportType)=' }
                    $lines
                    Add-CrashFinding $lines
                    ''
                }
            }
    }
}
Section 'Dump-inventory-only' {
    foreach ($path in "$env:SystemRoot\LiveKernelReports","$env:SystemRoot\Minidump") {
        Get-ChildItem -LiteralPath $path -Filter '*.dmp' -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -ge $since } |
            ForEach-Object { "$($_.LastWriteTime.ToString('o'))  $($_.Directory.Name)\$($_.Name)  $($_.Length) bytes" }
    }
    Get-Item -LiteralPath "$env:SystemRoot\MEMORY.DMP" -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -ge $since } |
        ForEach-Object { "$($_.LastWriteTime.ToString('o'))  MEMORY.DMP  $($_.Length) bytes" }
}
Section 'SetupAPI-display' {
    # Keep the latest relevant sections, including an incomplete final install.
    $log = Join-Path $env:SystemRoot 'INF\setupapi.dev.log'
    $tail = (Get-Content -LiteralPath $log -Tail 60000) -join [Environment]::NewLine
    $sections = @([regex]::Split($tail,'(?m)(?=^>>>\s+\[)') | Where-Object {
        $_ -match 'VEN_1002|VEN_10DE|VEN_8086|4d36e968-e325-11ce-bfc1-08002be10318|amdkmd|amdwddm|Radeon|nvlddmkm|NVIDIA|igdkmd|u0\d{5,}\.inf|BasicDisplay\.inf|C:\\AMD\\'
    } | Select-Object -Last 35)
    foreach ($block in $sections) {
        $block -split '\r?\n' | Where-Object {
            $_ -notmatch '^\s*cmd\s*:' -and $_ -match '^(>>>|<<<|!!!|!)|VEN_1002|VEN_10DE|VEN_8086|amdkmd|amdwddm|Radeon|nvlddmkm|NVIDIA|igdkmd|C:\\AMD\\|\.inf\b|Driver (Date|Version|Rank)|Signer|Problem|Error|Failure|Reboot|Restart|4d36e968-e325-11ce-bfc1-08002be10318'
        } | Select-Object -Last 180
    }
}
Section 'AMD-installer' {
    foreach ($path in "$env:ProgramFiles\AMD\CIM\Log","$env:ProgramFiles\AMD\CIM\Reports","$env:ProgramFiles\AMD\CIM\Reports\Report", "$env:SystemDrive\AMD\CIM\Log") {
        Get-ChildItem -LiteralPath $path -File -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -ge $since -and $_.Extension -in '.log','.txt','.xml','.json' } |
            Sort-Object LastWriteTime -Descending | Select-Object -First 10 | ForEach-Object {
                "$($_.LastWriteTime.ToString('o'))  $($_.Name)"
                Get-Content -LiteralPath $_.FullName -Tail 2000 -ErrorAction SilentlyContinue |
                    Where-Object { $_ -match 'error|fail|warning|success|display|driver|version|reboot|restart|result|status|return code|exit code|timeout|Radeon|Adrenalin|install' -and $_ -notmatch 'command\s*line|password|token|apikey' } |
                    Select-Object -Last 180 | ForEach-Object { $_.Substring(0,[Math]::Min(600,$_.Length)) }
            }
    }
}

Section 'Summary' {
    'Selected driver, hardware and crash events in local time'
    '117 and 141 indicate graphics timeouts. Timing alone does not establish a cause.'
    'Check Startup-and-services and Timeline for possible correlations.'
    'See Collection-notes for missing logs and limits.'
    if ($findings.Count) { $findings | Sort-Object }
    else { 'No matching events recorded in the available logs.' }
}
$intro = @(
    'Times reflect this PC. Event XML and some Windows reports use UTC.'
    'Event data covers the requested interval subject to log retention and query limits.'
    'SetupAPI includes recent matching sections, which may predate the event window.'
    'Some optional channels can be missing or disabled. Missing records do not rule out a fault.'
    'Kernel-Power 41 after forced power-off records an unclean shutdown, not its cause.'
    'No dump contents included. Check the text for private information before sharing.'
    ''
)
$files['Collection-notes.txt'] = Clean (($intro + $notes.ToArray()) -join [Environment]::NewLine)
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$destination = Join-Path $PSScriptRoot ("windows-diagnostics-{0}.zip" -f (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
$zip = [IO.Compression.ZipFile]::Open($destination,[IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($name in $files.Keys) {
        $entry = $zip.CreateEntry($name)
        $writer = [IO.StreamWriter]::new($entry.Open(),[Text.Encoding]::UTF8)
        try { $writer.WriteLine($files[$name]) } finally { $writer.Dispose() }
    }
} finally { $zip.Dispose() }
Write-Host "Created $destination" -ForegroundColor Green
if (-not $files.Contains('System-events.txt')) { Write-Warning 'No System events found. Check Collection-notes.txt and try an administrator terminal.' }
