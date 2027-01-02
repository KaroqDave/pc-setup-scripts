# Windows setup hardware detection and NVIDIA, AMD, Intel and ASUS driver catalogs.
# Dot-sourced by windows-setup.ps1 (Windows PowerShell 5.1 compatible).

# Hardware and registry ----------------------------------------------------
function Get-Reg($path, $name) { (Get-ItemProperty -Path $path -Name $name -ErrorAction SilentlyContinue).$name }

function Get-Board {
  if ($script:BoardInfo) { return $script:BoardInfo }
  $b = Get-CimInstance Win32_BaseBoard
  $bios = Get-CimInstance Win32_BIOS
  $script:BoardInfo = [pscustomobject]@{
    Maker   = "$($b.Manufacturer)".Trim()
    Model   = "$($b.Product)".Trim()
    Bios    = "$($bios.SMBIOSBIOSVersion)".Trim()
    BiosDate = if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString('yyyy-MM-dd') } else { '?' }
  }
  return $script:BoardInfo
}
function Get-Cpu {
  if (-not $script:CpuInfo) { $script:CpuInfo = Get-CimInstance Win32_Processor | Select-Object -First 1 }
  return $script:CpuInfo
}
function Test-AmdCpu { (Get-Cpu).Manufacturer -eq 'AuthenticAMD' }
function Test-X3D { (Get-Cpu).Name -match '\b[79]9[05]0X3D\b' }
# Chassis type, not Win32_Battery: a desktop on a USB UPS also reports a battery.
function Test-Laptop {
  $t = @((Get-CimInstance Win32_SystemEnclosure).ChassisTypes)
  [bool]($t | Where-Object { $_ -in 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 })
}
# Invoke-RestMethod in PS 5.1 only decodes JSON when the server says it is JSON;
# NVIDIA's driver lookup answers as text/html. So decode it here, always.
# Keep a partial response private until a bounded request completes. All
# installer callers still validate the publisher or the published digest.
function Invoke-VendorRequest($url, $destination) {
  # Windows PowerShell renders progress for each chunk of large installers.
  $ProgressPreference = 'SilentlyContinue'
  $request = @{ Uri = $url; UseBasicParsing = $true; TimeoutSec = 30; ErrorAction = 'Stop' }
  if ($destination) {
    $partial = "$destination.partial"
    $request.OutFile = $partial
    $request.TimeoutSec = 900
    if ($url -match '^https://drivers\.amd\.com/') {
      $request.Headers = @{ Referer = 'https://www.amd.com/' }
      $request.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
    }
  }
  for ($attempt = 1; $attempt -le 3; $attempt++) {
    try {
      if (-not $destination) { return (Invoke-WebRequest @request).Content }
      Info "Downloading $(Split-Path -Leaf $destination) (attempt $attempt of 3)"
      Invoke-WebRequest @request | Out-Null
      [IO.File]::Move($partial, $destination)
      return
    } catch {
      $status = [int]$_.Exception.Response.StatusCode
      if ($attempt -eq 3 -or $status -in 400,401,403,404,410) { throw }
      Warn "Request failed. Retrying $url"
      Start-Sleep -Seconds (2 * $attempt)
    } finally {
      if ($destination -and (Test-Path -LiteralPath $partial)) {
        Remove-Item -LiteralPath $partial -Force -ErrorAction Stop
      }
    }
  }
}
function Get-Json($url) { Invoke-VendorRequest $url | ConvertFrom-Json -ErrorAction Stop }
function Test-AsusBoard { (Get-Board).Maker -match 'ASUS' }
function Get-BoardSupportUrl {
  $b = Get-Board
  if (Test-AsusBoard) { return "https://www.asus.com/supportonly/$($b.Model -replace ' ', '-')/helpdesk_download/" }
  'https://www.bing.com/search?q=' + [uri]::EscapeDataString("$($b.Maker) $($b.Model) support drivers BIOS")
}

# Real GPUs only (PCI devices). A GPU without a driver shows up as
# "Microsoft Basic Display Adapter", so the vendor comes from the PCI id.
function Get-Gpus {
  # A failed query must never be treated as an empty adapter list.
  try { $controllers = @(Get-CimInstance Win32_VideoController -ErrorAction Stop) }
  catch {
    if ($nogpu -or $nodrivers) { return }
    throw "Cannot query display adapters. Check Device Manager and retry. $($_.Exception.Message)"
  }
  $controllers | Where-Object {
    $_.PNPDeviceID -like 'PCI\*' -and $_.ConfigManagerErrorCode -notin 22, 45
  } | ForEach-Object {
    $vendor = 'Other'
    if ($_.PNPDeviceID -match 'VEN_10DE') { $vendor = 'NVIDIA' }
    elseif ($_.PNPDeviceID -match 'VEN_1002') { $vendor = 'AMD' }
    elseif ($_.PNPDeviceID -match 'VEN_8086') { $vendor = 'Intel' }
    # Without a vendor driver the name is "Microsoft Basic Display Adapter" (translated
    # on non-English Windows), so a real driver shows as the vendor's name.
    $named = $_.Name -match 'NVIDIA|AMD|Radeon|Intel|Arc'
    [pscustomobject]@{ Vendor = $vendor; Name = $_.Name; Id = $_.PNPDeviceID; DriverVersion = $_.DriverVersion; Problem = $_.ConfigManagerErrorCode; HasDriver = ($named -and $_.ConfigManagerErrorCode -in $null, 0); Hz = $_.CurrentRefreshRate; Width = $_.CurrentHorizontalResolution; Height = $_.CurrentVerticalResolution }
  }
}
# The GPU this script installs a driver for. NVIDIA wins over AMD so the iGPU of
# a Ryzen CPU next to a GeForce card does not trigger a second GPU installer.
function Get-MainGpuVendor($cards = @(Get-Gpus)) {
  $v = @($cards | ForEach-Object { $_.Vendor })
  foreach ($x in 'NVIDIA', 'AMD', 'Intel') { if ($v -contains $x) { return $x } }
  return 'None'
}

# Match one active PCI display. Never infer a model from the chassis alone.
# Hybrid laptops also have a non-NVIDIA controller.
function Get-NvidiaCard {
  $cards = @(Get-Gpus | Where-Object { $_.Vendor -eq 'NVIDIA' })
  if ($cards.Count -ne 1) { throw "Found $($cards.Count) active NVIDIA adapters. Review drivers individually." }
  $cards[0]
}

function Get-NvidiaInstalled($expectedId) {
  $g = Get-NvidiaCard
  if ($expectedId -and $g.Id -ne $expectedId) { throw 'The NVIDIA adapter changed. Check Device Manager.' }
  if ($g.Problem -eq 28) { return $null }
  if ($g.Problem) { throw "NVIDIA device problem (Code $($g.Problem)). Check Device Manager before replacing its driver." }
  $rows = @(Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceClass='DISPLAY'" -ErrorAction Stop |
    Where-Object { $_.DeviceID -eq $g.Id })
  if (-not $g.HasDriver -and ($rows.Count -eq 0 -or
      ($rows.Count -eq 1 -and $rows[0].DriverProviderName -match '^Microsoft\b'))) { return $null }
  # Windows 32.0.16.2114 corresponds to NVIDIA 621.14. Require the active
  # adapter and its signed driver record to agree before comparing versions.
  if ($rows.Count -ne 1 -or $rows[0].IsSigned -ne $true -or
      $rows[0].DriverProviderName -notmatch '^NVIDIA\b' -or
      -not $g.HasDriver -or $rows[0].DriverVersion -ne $g.DriverVersion -or
      $g.DriverVersion -notmatch '^\d+\.\d+\.1(\d)\.(\d{1,4})$') {
    throw 'NVIDIA signature, provider or version unverified. Check Device Manager.'
  }
  $d = $Matches[1] + $Matches[2].PadLeft(4,'0')
  [version]('{0}.{1}' -f $d.Substring(0,3), $d.Substring(3))
}

function Get-GeForceModel($card) {
  if ($card.Name -match '^(?:NVIDIA )?(GeForce .+)$') { return $Matches[1].Trim() }
  if ($card.HasDriver -or $card.Id -notmatch '^PCI\\VEN_10DE&DEV_([A-F0-9]{4})\b') { return }
  $device = $Matches[1]
  $subsystem = ''
  if ($card.Id -match '&SUBSYS_([A-F0-9]{4})([A-F0-9]{4})\b') {
    $subsystem = "$($Matches[2]) $($Matches[1])"
  }
  # Before the first driver installation Windows may only know the PCI ID.
  # NVIDIA publishes device, subsystem vendor, subsystem device in that order.
  $table = Invoke-VendorRequest 'https://raw.githubusercontent.com/NVIDIA/open-gpu-kernel-modules/main/README.md'
  $generic = @()
  $specific = @()
  foreach ($line in ($table -split '\n')) {
    if ($line -match "^\|\s*(.+?)\s*\|\s*$device(?:\s+([0-9A-F]{4})\s+([0-9A-F]{4}))?\s*\|\s*$") {
      if (-not $Matches[2]) { $generic += $Matches[1] }
      elseif ("$($Matches[2]) $($Matches[3])" -eq $subsystem) { $specific += $Matches[1] }
    }
  }
  if ($specific.Count) { $generic = $specific }
  $models = @($generic | Sort-Object -Unique)
  if ($models.Count -eq 1 -and $models[0] -match '^(?:NVIDIA )?(GeForce .+)$') { return $Matches[1] }
}

$script:NvLatest = $null
function Get-NvidiaLatest {
  try {
    $g = Get-NvidiaCard
    if ($script:NvLatest -and $script:NvLatest.DeviceId -eq $g.Id -and $script:NvLatest.Name -eq $g.Name) {
      return $script:NvLatest
    }
    $model = Get-GeForceModel $g
    if (-not $model) { throw 'Cannot identify one supported GeForce model. Use NVIDIA or OEM support.' }
    $notebook = $model -match 'Laptop GPU|Notebook'
    if ((Test-Laptop) -and -not $notebook) { throw 'Laptop model unclear. Check the notebook manufacturer.' }
    [xml]$x = Invoke-VendorRequest 'https://www.nvidia.com/Download/API/lookupValueSearch.aspx?TypeID=3'
    $hits = @($x.LookupValueSearch.LookupValues.LookupValue | Where-Object {
      ($_.Name -replace '^NVIDIA ', '') -eq $model
    })
    if ($hits.Count -ne 1 -or $hits[0].ParentID -notmatch '^\d+$' -or $hits[0].Value -notmatch '^\d+$') {
      throw "No unique NVIDIA catalog entry for $model."
    }
    $hit = $hits[0]
    $osId = if ($OsBuild -ge 22000) { 135 } else { 57 }
    $platform = if ($osId -eq 135) { 'win11' } else { 'win10' }
    $u = 'https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php' +
         "?func=DriverManualLookup&psid=$($hit.ParentID)&pfid=$($hit.Value)&osID=$osId&languageCode=1033" +
         '&beta=null&isWHQL=1&dltype=-1&dch=1&upCRD=0'
    $r = Get-Json $u
    $info = @($r.IDS)[0].downloadInfo
    $url = [uri]::UnescapeDataString([string]$info.DownloadURL)
    $family = if ($notebook) { 'notebook' } else { 'desktop' }
    $v = [regex]::Escape([string]$info.Version)
    $supported = foreach ($series in $info.series) {
      foreach ($product in $series.products) {
        [uri]::UnescapeDataString([string]$product.productName) -replace '^NVIDIA ', ''
      }
    }
    if ($info.Success -ne '1' -or $info.IsWHQL -ne '1' -or $info.IsBeta -ne '0' -or $info.IsCRD -ne '0' -or
        [uri]::UnescapeDataString([string]$info.Name) -ne 'GeForce Game Ready Driver' -or
        $url -notmatch "-$platform-" -or $info.Is64Bit -ne '1' -or $model -notin @($supported) -or $info.Version -notmatch '^\d{3}\.\d{2}$' -or
        $url -notmatch "^https://(?:[a-z0-9-]+\.)*download\.nvidia\.com/Windows/$v/$v-$family-[a-z0-9-]+-whql\.exe\z") {
      throw "NVIDIA returned no verified $family WHQL package for $model."
    }
    $script:NvLatest = [pscustomobject]@{
      Version=[version]$info.Version; Url=$url; DeviceId=$g.Id; Model=$model; Name=$g.Name
      Size=$info.DownloadURLFileSize
    }
    return $script:NvLatest
  } catch { Warn "NVIDIA driver search failed: $($_.Exception.Message)" }
}

$AmdSupport = 'https://www.amd.com/en/support/download/drivers.html'
$AmdProducts = 'https://www.amd.com/en/support/downloads/drivers.html'
function Get-AmdGpuPage {
  # Navi 48 also appears as a Basic Display Adapter before the first install.
  $rx = Get-Gpus | Where-Object {
    $_.Name -match 'RX 9070 XT' -or (-not $_.HasDriver -and $_.Id -match 'VEN_1002&DEV_7550')
  }
  if ($rx) { return "$AmdProducts/graphics/radeon-rx/radeon-rx-9000-series/amd-radeon-rx-9070-xt.html" }
  return $AmdSupport
}
function Get-AmdChipsetPage {
  $model = (Get-Board).Model
  if ($model -match '\b(X[68]70E?|B650E?|B850|B840|A620)\b') {
    return "$AmdProducts/chipsets/am5/$($Matches[1].ToLowerInvariant()).html"
  }
  if ($model -match '\b(X[345]70|B[345]50|A[35]20)\b') {
    return "$AmdProducts/chipsets/am4/$($Matches[1].ToLowerInvariant()).html"
  }
  return $AmdSupport
}
function Get-AmdRole($device) {
  # Known AMD APU iGPUs and discrete Radeon RX cards are distinguishable before a driver loads.
  if ($device.Id -match 'VEN_1002&DEV_(13C0|1506|150E|1586|15BF|15C8|1636|1638|164C|164E|1681)\b') { return 'integrated' }
  if ($device.Id -match 'VEN_1002&DEV_(7550|744C|747E|7480)\b' -or $device.Name -match 'Radeon.*\b(RX|PRO|VII)\s*\d|\bRadeon\s+VII\b') { return 'dedicated' }
  if ($device.Name -match '^AMD Radeon(\(TM\))?(\s+\d+M)? Graphics$') { return 'integrated' }
  return 'unknown'
}

function Get-AmdDisplays($release) {
  $devices = @(Get-Gpus | Where-Object { $_.Vendor -eq 'AMD' })
  if (-not $devices.Count) { return }
  $dedicated = @($devices | Where-Object { (Get-AmdRole $_) -eq 'dedicated' }).Count -gt 0
  $records = @{}
  $known = $true
  try {
    foreach ($row in Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceClass='DISPLAY'" -ErrorAction Stop) {
      if ($row.DeviceID) { $records[$row.DeviceID] = $row }
    }
  } catch { $known = $false; Warn "Cannot read display driver signatures. $($_.Exception.Message)" }
  foreach ($device in $devices) {
    $role = Get-AmdRole $device
    $row = $records[$device.Id]
    $version = ConvertTo-Version $row.DriverVersion
    $provider = "$($row.DriverProviderName)"
    $state = 'unknown'
    if ($device.Problem -and $device.Problem -ne 28) { $state = 'problem' }
    elseif ($known) {
      if ($row -and $row.IsSigned -eq $false) { $state = 'unsigned' }
      elseif ($provider -match '^Microsoft' -or (-not $row -and (-not $device.HasDriver -or $device.Problem -eq 28))) {
        $state = 'missing'
      } elseif ($device.HasDriver -and $row.IsSigned -eq $true -and $provider -match '^(Advanced Micro Devices|AMD|ATI)\b' -and
                $version -and $version -eq (ConvertTo-Version $device.DriverVersion)) {
        $state = 'signed'
        # Adrenalin release numbers and Windows driver versions use different
        # schemes. Multiple branches may be listed. Never pick the largest.
        if ($release.StoreVersions -contains $version) { $state = 'listed' }
        elseif ($release.StoreVersions -and $device.Id -match 'VEN_1002&DEV_(7550|13C0|164E)\b') {
          $versions = @($release.StoreVersions | Sort-Object)
          if ($version -lt $versions[0]) { $state = 'older' }
          else {
            # Compare revisions only within an explicitly listed Store build.
            # Another GPU's branch cannot establish currency for this adapter.
            $sameBuild = @($versions | Where-Object {
              $_.Major -eq $version.Major -and $_.Minor -eq $version.Minor -and $_.Build -eq $version.Build
            })
            if ($sameBuild.Count -and $version -lt $sameBuild[0]) { $state = 'older' }
            else { $state = 'unlisted' }
          }
        }
      }
    }
    [pscustomobject]@{
      Role = $role; Device = $device; State = $state; Provider = $provider; Version = $version
      Secondary = ($dedicated -and $role -eq 'integrated')
    }
  }
}

function Test-AmdSetupNeeded($displays, $installed, $have, $new) {
  $primary = @($displays | Where-Object { -not $_.Secondary })
  if (-not $primary.Count -or @($primary | Where-Object { $_.State -in 'problem','unsigned','unknown' }).Count) { return $false }
  if (@($primary | Where-Object { $_.State -in 'missing','older' }).Count) { return $true }
  # Windows can supply a signed driver without installing the control panel.
  # Check for the app separately, regardless of the driver source or version.
  if ($noapps -and -not $IncludeAdrenalin) { return $false }
  if (-not $installed) { return $true }
  return [bool]($installed -and $have -and $new -and $have -lt $new.Version)
}

function Show-AmdDisplays($release) {
  foreach ($display in Get-AmdDisplays $release) {
    $g = $display.Device
    $label = "AMD $($display.Role) graphics - $($g.Name) ($($display.Provider) $($display.Version))"
    if ($display.State -eq 'listed') { Pass "$label signed, version in AMD release notes" }
    elseif ($display.State -in 'signed','unlisted') {
      Unverified "$label signed and loaded. Confirm the driver branch in AMD Software."
    }
    elseif ($display.State -eq 'problem') { Unverified "$label Device Manager code $($g.Problem). Check the device before replacing its driver." }
    elseif ($display.State -eq 'unsigned') { Unverified "$label unsigned driver. Review in Device Manager." }
    elseif ($display.Secondary) { Unverified "$label ($($g.Id)). Check Device Manager after reboot. See section 5." }
    elseif ($display.State -eq 'older') { Outdated "$label older than AMD's listed driver versions" }
    elseif ($display.State -eq 'unknown') { Unverified "$label check driver signature and version in Device Manager" }
    else { Absent "$label ($($g.Id))" }
  }
}

function Show-IntelDisplays {
  $devices = @(Get-Gpus | Where-Object { $_.Vendor -eq 'Intel' })
  if (-not $devices.Count) { return }
  $records = @{}
  $known = $true
  try {
    foreach ($row in Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceClass='DISPLAY'" -ErrorAction Stop) {
      if ($row.DeviceID) { $records[$row.DeviceID] = $row }
    }
  } catch { $known = $false; Warn "Cannot read Intel display driver signatures. $($_.Exception.Message)" }
  foreach ($g in $devices) {
    $row = $records[$g.Id]
    $provider = "$($row.DriverProviderName)".Trim()
    $version = "$($g.DriverVersion)".Trim()
    $detail = (@($provider, $version) | Where-Object { $_ }) -join ' '
    $label = if ($detail) { "Intel graphics - $($g.Name) ($detail)" } else { "Intel graphics - $($g.Name)" }
    if ($g.Problem -and $g.Problem -ne 28) {
      Unverified "$label Device Manager code $($g.Problem). Check Device Manager."
    } elseif (-not $known) {
      Unverified "$label check driver signature and version in Device Manager"
    } elseif ($row -and $row.IsSigned -eq $false) {
      Unverified "$label unsigned driver. Review in Device Manager."
    } elseif ($provider -match '^Microsoft' -or (-not $row -and (-not $g.HasDriver -or $g.Problem -eq 28))) {
      Absent "$label ($($g.Id))"
    } elseif ($g.HasDriver -and $row.IsSigned -eq $true -and $provider -match '^Intel\b' -and $row.DriverVersion -eq $g.DriverVersion) {
      Pass "$label signed Intel driver loaded"
    } else {
      Unverified "$label check driver signature and version in Device Manager"
    }
  }
}

function Find-AmdLink($page, $pattern) {
  try {
    $html = Invoke-VendorRequest $page
    return @([regex]::Matches($html, $pattern) | ForEach-Object { $_.Value } | Sort-Object -Unique)
  } catch { Warn "AMD lookup failed for $page : $($_.Exception.Message)"; return $null }
}
$UninstallKeys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
function Get-AmdChipsetInstalled {
  $e = Get-ItemProperty $UninstallKeys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like 'AMD Chipset Software*' } | Select-Object -First 1
  if ($e) { return ConvertTo-Version $e.DisplayVersion }
  return $null
}
$script:ChipLatest = $null
function Get-AmdChipsetLatest {
  if ($script:ChipLatest) { return $script:ChipLatest }
  $page = Get-AmdChipsetPage
  # The desktop AM4/AM5 driver is shared. Keep the existing lookup for
  # desktops whose board model does not name the chipset.
  if ($page -eq $AmdSupport) {
    if (Test-Laptop) { return $null }
    $page = "$AmdProducts/chipsets/am5/x870e.html"
  }
  $links = Find-AmdLink $page 'https://drivers\.amd\.com/drivers/amd_chipset_software_[0-9.]+\.exe'
  $script:ChipLatest = $links | ForEach-Object {
    if ($_ -match '_([0-9.]+)\.exe$') { [pscustomobject]@{ Version = (ConvertTo-Version $Matches[1]); Url = $_ } }
  } | Where-Object { $_.Version } | Sort-Object Version | Select-Object -Last 1
  return $script:ChipLatest
}
function Test-AmdSoftware {
  Test-Path -LiteralPath "$env:ProgramFiles\AMD\CNext\CNext\RadeonSoftware.exe" -PathType Leaf
}
# Adrenalin version as AMD names it (26.10.2), not the Windows driver number
# (32.0.x), which can't be compared with the download.
function Get-AmdSoftwareInstalled {
  if (-not (Test-AmdSoftware)) { return $null }
  $v = Get-Reg 'HKLM:\SOFTWARE\AMD\CN' 'RadeonSoftwareVersion'
  if (-not $v) {
    $e = Get-ItemProperty $UninstallKeys -ErrorAction SilentlyContinue |
      Where-Object { $_.DisplayName -match '^AMD Software' -and "$($_.DisplayVersion)" -match '^\d{2}\.\d{1,2}\.\d+' } | Select-Object -First 1
    if ($e) { $v = $e.DisplayVersion }
  }
  return ConvertTo-Version $v
}
# Newest Adrenalin: the version is in the name of AMD's installer
# (amd-software-adrenalin-edition-26.10.2-minimalsetup-...exe).
$script:AmdSwLatest = $null
function Get-AmdSoftwareLatest {
  if ($script:AmdSwLatest) { return $script:AmdSwLatest }
  $page = Get-AmdGpuPage
  # The RX product page lists both the full package and Auto-Detect. Use
  # the full WHQL package only for a named 9070 XT on Windows 11. A PCI ID
  # alone can identify several models before the first driver is loaded.
  $pattern = 'https://drivers\.amd\.com/drivers/installer/[^"''<> ]+minimalsetup[^"''<> ]+\.exe'
  if ($OsBuild -ge 22000 -and $page -ne $AmdSupport -and
      @(Get-Gpus | Where-Object { $_.Name -match '\bRX 9070 XT\b' }).Count) {
    $pattern += '|https://drivers\.amd\.com/drivers/whql-amd-software-adrenalin-edition-\d+\.\d+\.\d+-win11[-\w]*\.exe'
  }
  $packages = @(Find-AmdLink $page $pattern | ForEach-Object {
    if ($_ -match 'adrenalin-edition-(\d+\.\d+\.\d+)') {
      [pscustomobject]@{ Version = (ConvertTo-Version $Matches[1]); Url = $_; Full = ($_ -notmatch '/installer/') }
    }
  } | Where-Object { $_.Version } | Sort-Object Full, Version -Descending)
  if (-not $packages.Count) { return $null }
  $script:AmdSwLatest = $packages[0]
  $fallback = $packages | Where-Object {
    $script:AmdSwLatest.Full -and -not $_.Full -and $_.Version -eq $script:AmdSwLatest.Version
  } | Select-Object -First 1
  $script:AmdSwLatest | Add-Member -NotePropertyName FallbackUrl -NotePropertyValue $fallback.Url
  $v = $script:AmdSwLatest.Version.ToString().Replace('.', '-')
  $notes = "https://www.amd.com/en/resources/support-articles/release-notes/RN-RAD-WIN-$v.html"
  $versions = @()
  try {
    $html = Invoke-VendorRequest $notes
    $plain = [Net.WebUtility]::HtmlDecode(($html -replace '<[^>]+>', ' '))
    $versions = @([regex]::Matches($plain, '(?i)Windows\s+Driver\s+Store\s+Version\s*:?\s*(\d+\.\d+\.\d+\.\d+)') |
      ForEach-Object { ConvertTo-Version $_.Groups[1].Value } | Where-Object { $_ } | Sort-Object -Unique)
  } catch { Warn 'AMD driver versions unavailable. Checking locally installed drivers only.' }
  $script:AmdSwLatest | Add-Member -NotePropertyName StoreVersions -NotePropertyValue $versions
  return $script:AmdSwLatest
}

# ASUS mainboard drivers -------------------------------------------------------
# The same driver list the ASUS support page shows, read from ASUS's own support
# API. The list names the hardware ids each package is for, so the check
# compares the driver each matching device runs with the package version,
# without downloading anything. Every ASUS driver zip also has an AsusSetup.ini
# with the same ids and the silent install command (ASUS DriverHub uses it); the
# install step checks it again before installing. Packages the list has no
# hardware ids for are checked through that file once and recorded in
# $AsusStateFile.
#
# Left out: chipset (installed from AMD directly, newer), GPU drivers, BIOS,
# RAID and the utilities (Armoury Crate, AI Advisor, ...).
$AsusSkip = 'VGA|Graphic|Chipset|BIOS|Firmware|SATA|RAID|Software|Utilit|Manual'
# The same by package title, for such packages filed under "Others".
$AsusSkipTitle = 'Chipset|BIOS|Firmware|VGA|Graphic'
# Only hardware ids that name one device count: with a device id (DEV_/PID_,
# also the codec prefix HDAUDIO\FUNC_01&VEN_10EC&DEV_) or a full ACPI id. A
# vendor-only or class id (PCI\VEN_10EC, USB\CLASS_E0) would match unrelated
# hardware of the same maker and is ignored.
function Select-DeviceIds($ids) {
  @($ids | Where-Object { $_ -match '(DEV|PID)_' -or $_ -match '^ACPI\\[A-Z0-9]{7,}' })
}

$script:AsusList = $null
function Get-AsusPackages {
  if ($null -ne $script:AsusList) { return $script:AsusList }
  $script:AsusList = @()
  try {
    $model = (Get-Board).Model
    $m = [uri]::EscapeDataString($model)
    $r = Get-Json "https://www.asus.com/support/webapi/Product/CheckModelExists?website=global&model=$m"
    $pdid = $r.Result.Obj.productId
    if (-not $pdid) { Warn "ASUS support does not know the model '$model'"; return $script:AsusList }
    $osid = if ($OsBuild -ge 22000) { 52 } else { 45 }   # Windows 11 / 10, 64-bit
    $d = Get-Json "https://www.asus.com/support/api/product.asmx/GetPDDrivers?website=global&model=$m&pdid=$pdid&osid=$osid&cpu="
    # The hardware ids (HardwareInfoList) are in the support site's newer API; ask
    # it too if the first answer has none. Without ids the install step still works.
    $hasIds = @($d.Result.Obj | ForEach-Object { $_.Files } | Where-Object { $_.HardwareInfoList }).Count
    if (-not $hasIds) {
      try {
        $d2 = Get-Json "https://www.asus.com/support/webapi/product/GetPDDrivers?website=global&model=$m&pdid=$pdid&osid=$osid&cpu=$m&mode=&active="
        if ($d2.Result.Obj) { $d = $d2 }
      } catch {}
    }
    $seen = @{}
    foreach ($cat in $d.Result.Obj) {
      if ($cat.Name -match $AsusSkip) { continue }
      $files = $cat.Files | Sort-Object -Descending {
        try { [datetime]::ParseExact($_.ReleaseDate, 'yyyy/MM/dd', [Globalization.CultureInfo]::InvariantCulture) } catch { [datetime]::MinValue } }
      foreach ($f in $files) {
        $url = ($f.DownloadUrl.Global -split '\?')[0]
        $file = $url -replace '^.*/', ''
        if ($file -notmatch '\.zip$') { continue }
        if ($f.Title -match $AsusSkipTitle) { continue }
        # Newest package per driver: the title without version numbers and the
        # "for Windows ..." part. "Realtek RTL8922AE WiFi driver" and "MediaTek
        # MT7925/7927 WiFi Driver" are both kept, because a board can ship with
        # either chip. Older packages under another title are skipped at install
        # time for hardware a newer package already covered.
        $key = ($f.Title -split '(?i)\s+for\s+win')[0] -replace '(?i)\bv?\d+(\.\d+)+', '' -replace '[^A-Za-z0-9]+', ' '
        # ASUS renames packages between releases. Match chip IDs, keeping
        # variants with distinct hardware lists separate.
        $label = "$($f.Title) $file"
        if ($label -match '(?i)(?:RTL\s*|Realtek_)8125') { $key = 'RTL8125' }
        elseif ($label -match '8922AE') { $key = 'RTL8922AE' }
        elseif ($label -match 'MT7925[/_](?:79)?27') { $key = 'MT7925/7927' }
        elseif ($label -match '(ITE|Realtek)\s+(?:USB Connector|UCM)') { $key = "$($Matches[1]) UCM" }
        $family = $cat.Name + '|' + $key.Trim().ToLowerInvariant()
        # "PCI\VEN_10EC&DEV_8125&REV_05" -> "PCI\VEN_10EC&DEV_8125": any revision.
        $hw = Select-DeviceIds @(@($f.HardwareInfoList) | ForEach-Object { "$($_.hardwareid)".Trim().ToUpperInvariant() -replace '&REV_.*$', '' } |
          Where-Object { $_ } | Sort-Object -Unique)
        $family += '|' + ($hw -join ',')
        # A checksumless entry cannot be installed and must not hide a
        # verifiable package. Keep it for reference only.
        if ("$($f.sha256)" -notmatch '^[a-f0-9]{64}$') {
          if ($seen.ContainsKey($family)) { continue }
          $family += '|unverified'
        }
        if ($seen.ContainsKey($family)) { continue }
        $seen[$family] = $true
        $short = ($f.Title.Trim() -split '(?i)\s+for\s+win')[0].TrimEnd(' ', '.', '-')
        $script:AsusList += [pscustomobject]@{
          Category = $cat.Name; Title = $f.Title.Trim(); Short = $short; Version = $f.Version; Url = $url; Sha256 = $f.sha256
          File = $file; HwIds = $hw }
      }
    }
  } catch { Warn "ASUS driver list failed: $($_.Exception.Message)" }
  return $script:AsusList
}
# Cache only facts from a verified archive. Legacy filename/outcome pairs
# cannot establish which drivers are installed on the current machine.
function Get-AsusState {
  $cache = @{}
  if (Test-Path -LiteralPath $AsusStateFile) {
    foreach ($line in Get-Content -LiteralPath $AsusStateFile) {
      $fields = $line.Split("`t")
      if ($fields.Count -ne 3 -or $fields[0] -notmatch '^[a-f0-9]{64}$') { continue }
      $ids = @(Select-DeviceIds ($fields[2].Split(',')))
      if ($ids.Count) {
        $cache[$fields[0]] = @{ Ids = $ids; Version = (ConvertTo-Version $fields[1]) }
      }
    }
  }
  return $cache
}
function Save-AsusMetadata($package, $ids, $version) {
  $cache = Get-AsusState
  if ($cache.ContainsKey($package.Sha256)) {
    $old = $cache[$package.Sha256].Ids
    if (-not @($ids | Where-Object { $old -notcontains $_ }).Count) { return }
    $ids = @($old) + @($ids | Where-Object { $old -notcontains $_ })
  }
  $line = "$($package.Sha256)`t$version`t$($ids -join ',')"
  try { Add-Content -LiteralPath $AsusStateFile -Value $line -Encoding ASCII -ErrorAction Stop }
  catch { Fail "Could not cache ASUS hardware IDs: $($_.Exception.Message)" }
}

# Every device in this PC: its hardware ids and the driver it runs now.
# Only hardware ids, not compatible ids (those are generic: "any Realtek PCI
# device"), and only devices that are connected now, not ones Windows
# remembers from before (error 45 = not present).
$script:DevInv = $null
function Get-DeviceInventory {
  if ($null -ne $script:DevInv) { return $script:DevInv }
  $drv = @{}
  Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop | ForEach-Object {
    if ($_.DeviceID) { $drv[$_.DeviceID] = [pscustomobject]@{ Version = (ConvertTo-Version $_.DriverVersion); Provider = "$($_.DriverProviderName)"; Signed = $_.IsSigned; Inf = $_.InfName } } }
  $script:DevInv = @(Get-CimInstance Win32_PnPEntity -ErrorAction Stop | Where-Object { $_.Present -ne $false -and $_.ConfigManagerErrorCode -ne 45 } | ForEach-Object {
    $d = $drv[$_.PNPDeviceID]
    [pscustomobject]@{
      Id = $_.PNPDeviceID; Name = "$($_.Name)"
      Problem = $_.ConfigManagerErrorCode; Signed = $d.Signed; Inf = $d.Inf
      Class = $_.PNPClass; Service = $_.Service; Present = $_.Present
      Compatible = $_.CompatibleID  # Only to exclude siblings from Bluetooth recovery.
      Hw = @(@($_.HardwareID) | Where-Object { $_ } | ForEach-Object { $_.ToUpperInvariant() })
      Version = $(if ($d) { $d.Version } else { $null }); Provider = $(if ($d) { $d.Provider } else { '' }) } })
  return $script:DevInv
}
# Devices with a hardware id that starts with one of $ids. ASUS lists id prefixes
# (HDAUDIO\FUNC_01&VEN_10EC&DEV_ = every Realtek codec).
function Find-Devices($ids) {
  @(Get-DeviceInventory | Where-Object {
    $d = $_; @($d.Hw | Where-Object { $h = $_; @($ids | Where-Object { $h.StartsWith($_, [StringComparison]::Ordinal) }).Count }).Count })
}

# A current driver on one device must not hide a missing or old sibling.
function Get-DriverStatus($devices, $want) {
  $devices = @($devices | Where-Object { $_.Problem -ne 22 })
  $issues = foreach ($device in $devices) {
    if ($device.Problem -and $device.Problem -ne 28) { "$($device.Name) code $($device.Problem)" }
    elseif ($device.Problem -ne 28 -and $device.Version -and $device.Provider -and
            $device.Provider -notmatch 'Microsoft' -and $device.Signed -ne $true) {
      "$($device.Name) signature unverified"
    }
  }
  $vendor = @($devices | Where-Object { $_.Problem -ne 28 -and $_.Version -and $_.Provider -and $_.Provider -notmatch 'Microsoft' })
  $have = $null
  if (-not $devices.Count) { $status = 'notpc' }
  elseif ($issues) { $status = 'problem' }
  elseif ($vendor.Count -lt $devices.Count) { $status = 'missing' }
  else {
    $have = ($vendor | Sort-Object Version | Select-Object -First 1).Version
    $status = if (-not $want) { 'manual' } elseif ($have -lt $want) { 'update' } else { 'ok' }
  }
  [pscustomobject]@{ Status = $status; Have = $have; Detail = ($issues -join ', ') }
}

# Do not generalize a Code 43 to "missing". A working vendor driver can
# report a hardware fault too. Identify Windows' USB stack across languages.
function Test-BluetoothTarget($package, $devices) {
  if ($package.Category -ne 'Bluetooth' -or $package.Sha256 -notmatch '^[a-f0-9]{64}$' -or
      @($devices).Count -ne 1) { return $false }
  $d = $devices[0]
  # A failed device can be missing from Win32_PnPSignedDriver.
  $generic = $d.Inf -eq 'bth.inf' -or ($d.Service -eq 'BTHUSB' -and -not $d.Inf)
  return [bool]($d.Present -eq $true -and $d.Problem -eq 43 -and $d.Class -eq 'Bluetooth' -and
    $d.Id -match '^USB\\VID_[0-9A-F]{4}&PID_[0-9A-F]{4}\b' -and
    $generic -and (-not $d.Provider -or $d.Provider -match '^Microsoft\b'))
}

function Get-BluetoothTarget($package) {
  $radios = @(Get-DeviceInventory | Where-Object { Test-BluetoothTarget $package @($_) })
  if ($radios.Count -eq 1) { return $radios[0] }
}

$script:AsusStatus = $null
function Get-AsusStatus([switch]$AllCandidates) {
  if (-not $AllCandidates -and $null -ne $script:AsusStatus) { return $script:AsusStatus }
  $cache = Get-AsusState
  $all = foreach ($p in @(Get-AsusPackages)) {
    if ($bluetoothonly -and $p.Category -ne 'Bluetooth') { continue }
    $s = [pscustomobject]@{ Package = $p; Status = 'unknown'; Detail = ''; Want = (ConvertTo-Version $p.Version); Have = $null; Key = $p.File }
    $ids = $p.HwIds
    if ($p.Sha256 -and $cache.ContainsKey($p.Sha256)) {
      $entry = $cache[$p.Sha256]
      $ids = $entry.Ids
      if ($entry.Version) { $s.Want = $entry.Version }
    }
    if ($ids) {
      $devices = @(Find-Devices $ids)
      $result = Get-DriverStatus $devices $s.Want
      $s.Status = $result.Status
      if (Test-BluetoothTarget $p $devices) { $s.Status = 'repair' }
      $s.Detail = $result.Detail
      $s.Have = $result.Have
      if ($devices.Count) { $s.Key = ($devices.Id | Sort-Object) -join '|' }
    }
    if ("$($p.Sha256)" -notmatch '^[a-f0-9]{64}$') {
      if ($s.Status -eq 'unknown') { $s.Status = 'catalog' }
      elseif ($s.Status -in 'missing','update') { $s.Status = 'manual' }
    }
    $s
  }
  if ($AllCandidates) { return $all }
  # Several packages for the same devices (an older and a newer driver line):
  # only the newest one counts. The list order (newest first) is kept.
  $best = [ordered]@{}
  foreach ($s in $all) {
    $cur = $best[$s.Key]
    if (-not $cur -or ($s.Want -and (-not $cur.Want -or $s.Want -gt $cur.Want))) { $best[$s.Key] = $s }
  }
  $script:AsusStatus = @($best.Values)
  return $script:AsusStatus
}
# Packages the install step has to look at.
function Get-AsusPending {
  # Reporting needs one row per device group. Installation must retain other
  # applicable packages in case the preferred package fails.
  @(Get-AsusStatus -AllCandidates | Where-Object {
    $_.Status -in 'update', 'missing', 'unknown', 'repair' -or
      ($_.Status -eq 'notpc' -and $_.Package.Category -eq 'Bluetooth' -and (Get-BluetoothTarget $_.Package))
  } |
    Sort-Object Want -Descending | ForEach-Object { $_.Package })
}

function Test-AsusOverlap($devices, $handled, $want) {
  # An ASUS command installs the whole package. It cannot exclude a sibling
  # that already received a newer driver.
  foreach ($device in $devices) {
    if ($handled.ContainsKey($device.Id)) { return $true }
    if ($want -and $device.Provider -and $device.Provider -notmatch 'Microsoft' -and
        $device.Version -and $device.Version -gt $want) { return $true }
  }
  return $false
}
# "V6.0.9600.1", "1125.27.50.919 (WHQL)" -> [version]; $null if there is none.
function ConvertTo-Version($v) {
  if ("$v" -match '\d+(\.\d+){1,3}') { try { return [version]$Matches[0] } catch {} }
  return $null
}

# Apps ---------------------------------------------------------------------
function Test-CorsairMemory {
  # SMBIOS can expose a vendor code. Use known RGB kit families, never
  # infer lighting from the manufacturer alone (CMK Vengeance is non-RGB).
  foreach ($stick in (Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)) {
    if ($stick.PartNumber -match '^\s*CM(H|T|P|W|N|R)\d+GX[45]M\d+') { return $true }
  }
  return $false
}

function Get-CorsairAura {
  Get-ItemProperty $UninstallKeys -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -eq $CorsairAura.Name } |
    Sort-Object { ConvertTo-Version $_.DisplayVersion } -Descending | Select-Object -First 1
}

function Get-NvidiaAppVersion {
  $app = Get-ItemProperty -Path $UninstallKeys -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -match '^NVIDIA app(?:\s+\d[\d.]*)?$' -and $_.Publisher -match '^NVIDIA\b' } |
    Select-Object -First 1
  if ($app) {
    $version = ConvertTo-Version $app.DisplayVersion
    if (-not $version) { throw 'NVIDIA App installed, version unreadable. Check updates in the app.' }
    return $version
  }
}

function Get-NvidiaAppDownload {
  $page = Invoke-VendorRequest 'https://www.nvidia.com/en-us/software/nvidia-app/'
  $pattern = 'https://us\.download\.nvidia\.com/nvapp/client/(\d+\.\d+\.\d+\.\d+)/x64/NVIDIA_app_v\1_x64\.exe\b'
  $matchesFound = [regex]::Matches($page, $pattern)
  if (-not $matchesFound.Count) { throw 'Check https://www.nvidia.com/en-us/software/nvidia-app/ for the x64 installer.' }
  $matchesFound | ForEach-Object {
    [pscustomobject]@{Version=[version]$_.Groups[1].Value; Url=$_.Value}
  } | Sort-Object Version -Descending | Select-Object -First 1
}

function Test-Magician {
  # Both 32-bit and 64-bit uninstall entries include custom install locations.
  $entry = Get-ItemProperty $UninstallKeys -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -match '^Samsung Magician(?:\s|$)' } | Select-Object -First 1
  return [bool]$entry
}
