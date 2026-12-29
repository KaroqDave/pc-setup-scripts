# PC setup scripts

Quick setup scripts for a fresh install. Each one checks what is already done
and only does what is missing, so it is safe to re-run.

| Folder | System | What it sets up |
|---|---|---|
| [`fedora/`](fedora/) | Fedora 44/45 KDE | NVIDIA + CUDA with kernel build and GPU checks or AMD Mesa with optional ROCm, codecs, dev tools, AI coding CLIs, gaming tools, optional LAN, X3D and Btrfs snapshots, per-entry EAC v2 setup and undo. Saved profiles, Rust toolchain and app dependency checks, disk estimates, X3D rollback, verification and diagnostics |
| [`cachyos/`](cachyos/) | CachyOS KDE (Arch-based) | Checks what CachyOS already brings, then adds the rest: NVIDIA runtime and per-kernel module checks or AMD firmware and RADV, optional ROCm, dev tools (AUR via paru), AI coding CLIs, gaming apps, optional LAN, X3D and Btrfs snapshots, CachyOS EAC v2 checks and NVIDIA Flatpak runtime checks. Saved profiles, Rust toolchain and app dependency checks, disk estimates, X3D rollback, verification and diagnostics |
| [`windows/`](windows/) | Windows 10/11 | Windows Update with sign-in recovery through WinGet and AMD display drivers excluded, BIOS checklist, GeForce Game Ready drivers and optional NVIDIA App, AMD Adrenalin and signed Radeon driver checks, AMD chipset recovery, ASUS driver checks and Bluetooth Code 43 recovery, optional Firefox, Chrome, HWiNFO, Samsung Magician, Logitech G HUB and Armoury Crate with Corsair Aura Sync support, game runtimes, Steam, Battle.net, more launchers, tools, dev tools and gaming settings that leave graphics preferences unchanged. Saved profiles with apps-only safeguards, individual developer and monitoring tools, disk estimates, selective drivers, gaming settings backup, restart recovery and diagnostics |

## Download

See the [changelog](CHANGELOG.md) for recent fixes and new options.
Download the archive for your system and `SHA256SUMS.txt` from the
[latest release](../../releases/latest). Older versions are on the
[Releases](../../releases) page.

- `fedora-setup-vX.Y.Z.tar.gz`: unpack with `tar xzf`, then `bash fedora-setup.sh`
- `cachyos-setup-vX.Y.Z.tar.gz`: unpack with `tar xzf`, then `bash cachyos-setup.sh`
- `windows-setup-vX.Y.Z.zip`: unzip on the PC, then double-click `windows-setup.cmd`
- `SHA256SUMS.txt`: checksums of all archives

Before extracting, compare the archive's SHA-256 with its entry in
`SHA256SUMS.txt`. For example, for v1.9.1 use
`sha256sum fedora-setup-v1.9.1.tar.gz` on Linux or
`Get-FileHash .\windows-setup-v1.9.1.zip -Algorithm SHA256` in PowerShell.
Use the actual filename you downloaded.

To publish a release, select **Actions > Release > Run workflow**, choose
the branch and enter an unused version in the form `vX.Y.Z`. Alternatively,
tag the tested commit and push that tag. The workflow runs the checks
before building and publishing all three archives and their checksums.
A matching version heading in `CHANGELOG.md` supplies the release notes.
Otherwise GitHub generates them.

## Choose and preview a setup

Double-click `windows-setup.cmd` or use `--menu` on Linux for hardware details,
a profile and optional selections. Preview before choosing Run. Commands with
flags and automatic Windows resume skip the menu. The PowerShell script and
Linux scripts keep their original defaults when run without arguments.

| Profile | Selection |
|---|---|
| `minimal` | System updates and essential drivers |
| `gaming` | Minimal plus game runtimes, tools and launchers. Linux adds codecs |
| `developer` | Minimal plus development tools and editors. Linux adds codecs |
| `workstation` | Gaming and developer combined |
| `custom` | Load `my-pc.json` from the extracted folder |

### Edit your selection

A checkmark (`[x]`) shows what the profile includes. Enter space-separated
numbers to change several choices. Press **P** to preview, **C** to check
the PC against your choices, **D** to collect diagnostics, **S** to save
a new JSON file or **R** to run setup. **B** goes back and **Q** exits.
Use **M** on the main menu for saved profiles. Choose a file by number,
then **E** to edit it, **R** to rename it or **D** to delete it. Confirm
deletion by typing the filename. Save edits under a new name. Setup keeps
the original until you delete it. Keep separate folders for each platform.

On Linux, choose **9** to edit `my-pc.json`. On Windows, choose **2** then
`custom`. Windows **9** resumes an interrupted setup.

On Linux, `--profile developer --no-cursor` keeps VS Code and skips Cursor.
Use `--profile gaming --no-steam --no-heroic` to keep the gaming tools
without selecting either launcher. Individual choices apply in order,
with command-line options following saved ones. Excluding an app leaves
existing installations alone. Package managers can add dependencies.

Windows gaming settings remain opt-in. Linux profiles leave ROCm off until
you add `--rocm`. Existing full Linux runs still select ROCm on AMD by default.
On Linux, choosing an individual app starts from minimal when no profile
is given. An exclusion on its own modifies the default setup. Use
`--apps-only` for app maintenance without a system upgrade.
On Windows use `-appsonly` for just the selected apps and prerequisites.
The Apps menu starts empty. If you remove the last saved app from a
Windows apps-only plan, choose a replacement before running. For example,
use `-preview -config tools.json -nocodex -python` to replace Codex with
Python. Use `-appsonly` alone for the base apps or `-appsonly -nosteam`
to omit Steam from that set.

Selecting `all` includes the dev, gaming,
tuning, other and Riot groups. Turn off groups or individual items before
running. For example, `-appsonly -python -git -nodejs -codex` selects four
tools. Use `-dev -noclaude -nocodex` to keep OpenCode. Rust projects using
MSVC also need `-buildtools` unless you already have the compiler and SDK.

```powershell
.\windows-setup.cmd -preview -profile gaming -tweaks -armoury -lghub -hwinfo -magician -firefox
.\windows-setup.cmd -exportconfig my-pc.json -profile gaming -tweaks -armoury -lghub -hwinfo -magician -firefox
.\windows-setup.cmd -profile custom
```

```bash
bash fedora-setup.sh --export-config my-pc.json --profile gaming --x3d --browsers
bash fedora-setup.sh --preview --profile custom

bash cachyos-setup.sh --export-config my-pc.json --profile developer --rocm
bash cachyos-setup.sh --config my-pc.json
```

Preview shows the selection, planned actions, skipped work and estimated
disk space. Estimates are planning allowances for fresh installs and exclude
game libraries. Linux shows system and home space separately. Add them on a
shared drive. Windows reserves installer workspace separately. Setup warns
below the estimate and stops below its minimum working space.

Preview queries inventory and may query catalogs. It does not install, write
setup files, elevate or reboot. Availability, final download sizes and reboot
counts can change during setup. Plan for installer prompts and save your work.

Use a new local JSON filename. Exports save options only and exit. On Linux
the file contains a profile and an array of switches such as
`{"profile":"minimal","options":["--steam","--python"]}`. Windows exports
resolved switches without leading dashes and also accepts named selections.
Set an app to `false` under `applications` to exclude it from a group.
For example, `{"profile":"developer","applications":{"cursor":false}}`
keeps the other developer tools. Use `-cursor` to override that exclusion.

```json
{
  "profile": "gaming",
  "windowsUpdate": true,
  "drivers": {"chipset": true, "graphics": true, "motherboard": true},
  "applications": {
    "firefox": true, "chrome": false, "armouryCrate": true,
    "corsairAura": true, "logitechGHub": true,
    "hwinfo": true, "samsungMagician": true
  },
  "gamingTweaks": true, "development": false, "dualBoot": false
}
```

Use the format for the target system. Commands, paths and credentials are
rejected in the file. CLI selections extend the saved choices. Windows
checkpoints the resolved switches so edits to a config cannot change a
pending run. Keep the setup folder until the last sign-in. On Linux rerun the
same command to continue. Use `-help` or `--help` for conflicts and recovery.

## Checking the result

The generated guide starts with your selections and relevant follow-up
steps. Reference sections cover optional features. Review **Next steps**
after a check or setup. On NVIDIA systems using Heroic or gaming Flatpaks,
apps-only checks include the matching GL and GL32 runtimes. If Flathub
lags a driver update, update Flatpak runtimes and check again later.

On Fedora and CachyOS, `--check --apps-only --rust` verifies the account's
default rustup toolchain, including the compiler, Cargo, rust-analyzer,
Clippy and rustfmt. Setup uses stable when there is no default and keeps
a configured default. Project overrides do not change the setup target.

After reboot, use the verification command printed at the end of setup or
saved in the guide. It includes your selection flags. On Linux, NVIDIA
module checks compare the on-disk version with the installed driver. Resolve
mismatches before booting an affected kernel.

On Fedora and CachyOS, `--health` checks each NVIDIA card’s PCI binding,
the loaded module, installed libraries and `nvidia-smi`. It also reports
DRM modesetting and available VRAM and temperature readings. The scripts
ignore NVIDIA devices assigned to `vfio-pci`. Recognized legacy hardware or
driver packages stop automatic graphics setup for manual branch selection.
The generated guides include a per-game Steam option for hybrid laptops.

Setup and check return zero when the selected steps are complete. A reboot
notice alone is fine. Missing items, pending Windows updates, failed checks,
manual steps or errors produce a nonzero exit code. Guide mode returns zero
when the file was written successfully.

On Linux, use `--lan=192.168.1.0/24` with **your own trusted private IPv4
subnet** to add sharing rules. Omit it on public networks. Steam sharing rules are added only when Steam is selected.
The scripts keep existing individual exceptions. Review older rules with
`sudo ufw status numbered` or `firewall-cmd --list-all`. Sunshine KMS capture
may require manual setup. Neither script grants it extra capabilities.

The scripts check downloaded vendor installer scripts against pinned SHA-256
hashes. If a vendor changes a script, setup skips it or stops. Use an updated
setup release or install the tool from its official source. Review AUR build
recipes when prompted on CachyOS.

## Maintenance and diagnostics

From PowerShell in the extracted Windows folder, run
`.\windows-setup.cmd -appsonly -firefox` to install Firefox if missing,
or `.\windows-setup.cmd -driversonly -nogpu` for chipset and board drivers.
Firefox and Chrome handle updates themselves. Both maintenance modes skip
Windows Update rounds, scripted restarts and settings.
Vendor installers can still restart Windows. Keep the folder in place.
Use `-check` with the same options to verify your selections.

Before installing, Windows checks free space, network availability and busy
installers. The final summary counts distinct actions, observed restarts and
elapsed time across sign-ins. A step can complete and later be skipped.
Linux checks for a writable folder, free space and package manager activity,
and warns about DNS failures. Linux totals include native package additions
and version changes, including dependencies, skipped steps and elapsed time.

Run `-diagnostics` on Windows or `--diagnostics` on Linux. Add a profile
or config to describe a specific plan, or use **D** in the selection menu.
For example, use `-diagnostics -profile developer` on Windows or
`--diagnostics --config my-pc.json` on Linux. Each command
creates a local archive with text reports, without elevation or uploads.
Reports filter command lines and common identifiers. Windows includes driver
history and recent events. Crash dumps are listed
by metadata only. Linux checks the selected apps and includes hardware, failed
services and filtered kernel messages from this boot. Some sources may
require extra permissions and will be missing. Review for personal details
before sharing and delete the archive when finished.

## Linux defaults and Easy Anti-Cheat Linux v2

Normal setup leaves the distro's network, memory, audio, controller, shader
cache, package manager and disk maintenance settings alone. Snapper and
GameMode X3D switching require explicit flags. Older overrides stay in place.
Save your previous guide before running a new version if you want to undo them.

**Fedora** follows [Epic's Fedora instructions](https://www.easy.ac/support/articles#linux-setup)
for games such as Fortnite. Use these commands separately from normal setup.
Enable Secure Boot with trusted keys, TPM 2.0 (AMD fTPM) and IOMMU (AMD-Vi).
Keep disk recovery keys handy. Run the check first on a standard Fedora kernel.

```bash
bash fedora/fedora-setup.sh --check --eac
bash fedora/fedora-setup.sh --eac
# Reboot manually, then repeat the check.
```

The prompt lists missing arguments for each current boot entry.
Setup leaves persistent boot defaults alone. Check again after kernel changes. Epic specifies `lockdown=integrity`, `iommu.passthrough=0`,
`intel_iommu=on` (including on AMD) and `sysctl.kernel.kexec_load_disabled=1`.
These can affect unsigned drivers, hibernation, hardware utilities, passthrough
and crash dumps. Conflicting entries stop setup. Keep `fedora-eac-args.txt`
beside the script. To remove the recorded additions, run
`bash fedora/fedora-setup.sh --undo-eac` and reboot. If any recorded boot entry is missing, undo stops and keeps the file.
Review `sudo grubby --info=ALL` before retrying. Check newer kernels
separately. For v1.6.2 records, also review `/etc/kernel/cmdline`,
`/etc/default/grub` and GRUB kernelopts for inherited options.
A local check can flag conflicting options or unreadable security settings.
Epic decides whether a game can start.

**CachyOS** has a [dedicated signed EAC kernel and boot entry](https://wiki.cachyos.org/configuration/easy_anti_cheat/).
Run `bash cachyos/cachyos-setup.sh --check --eac` for basic checks. Follow the
wiki's motherboard instructions before using `sudo eac-setup`. Boot into CachyOS
EAC and use `sudo eac-status` for the full check. Setup never enrolls keys for EAC.

For sandboxed launchers such as Heroic Flatpak, follow Epic's **Flatpak**
section to install its standalone helper separately. The scripts do not run
that download as root. Neither local checks nor the Steam runtime guarantee
game access. Epic checks the boot chain, keys and loaded modules.

## Fedora

Run as your normal user, not root (it asks for your sudo password).

```bash
bash fedora/fedora-setup.sh --check              # look only
bash fedora/fedora-setup.sh                      # set up
bash fedora/fedora-setup.sh --no-gaming --lact   # skip gaming, add LACT
```

| Flag | What it does |
|---|---|
| `--version` | Print the release version without running setup |
| `--help`, `--menu`, `--health` | Show usage, edit and manage profiles or check NVIDIA hardware |
| `--preview`, `--profile NAME` | Plan without sudo or select a profile |
| `--config FILE`, `--export-config FILE` | Load or save a local JSON selection with Python 3 |
| `--drivers-only`, `--apps-only` | Driver stack alone or selected apps without a full upgrade. Includes Steam dependencies and relevant NVIDIA Flatpak runtime checks |
| `--dev-core`, `--python`, `--node`, `--rust`, `--editors`, `--ai-tools`, `--containers` | Choose development groups individually. Rust checks the default toolchain and its components |
| `--rocm`, `--steam`, `--heroic`, `--browsers` | AMD compute, Steam, Heroic or Firefox and Chromium |
| `--vscode`, `--cursor`, `--claude`, `--opencode`, `--codex` | Select individual editors and AI tools |
| `--firefox`, `--chromium`, `--gaming-tools` | Select either browser or the gaming utilities separately |
| `--no-steam`, `--no-heroic`, `--no-gaming-tools`, `--no-firefox`, `--no-chromium` | Omit launchers, gaming utilities or browsers |
| `--no-dev-core`, `--no-python`, `--no-node`, `--no-rust`, `--no-containers`, `--no-rocm` | Omit development groups |
| `--no-vscode`, `--no-cursor`, `--no-claude`, `--no-opencode`, `--no-codex` | Omit individual editors or AI tools |
| `--undo-x3d` | Remove recorded, unchanged X3D files. Reboot afterward |
| `--diagnostics` | Save a local report for the current selection |
| `--check` | Show what is installed and active, change nothing (no sudo needed) |
| `--guide` | Only write the guide (no sudo needed) |
| `--no-update` | Skip the full `dnf upgrade` at the start |
| `--no-dev` | Skip AMD ROCm and dev tools: compilers, Git, Python, Node.js, Rust, VS Code, Cursor, Claude Code, OpenCode, Codex CLI, Distrobox |
| `--no-gaming` | Skip gaming: 32-bit Mesa, Steam, GameMode, X3D helper, MangoHud, gamescope, Lutris, Heroic, ProtonUp-Qt, dlss-swapper (NVIDIA) |
| `--x3d` | Enable GameMode cache switching on supported two-CCD Ryzen X3D CPUs. Requires gaming and adds a passwordless sudo rule limited to two mode changes |
| `--snapshots` | Create a Btrfs root snapshot before the main upgrade and configure the dnf hook |
| `--no-tuning`, `--no-snapshots` | Compatibility flags. `--no-tuning` also rejects `--lan` |
| `--check --eac` | Only check EAC Linux v2 prerequisites, without sudo |
| `--eac`, `--undo-eac` | Standalone commands to add or undo Epic's Fedora boot arguments with confirmation |
| `--lan=CIDR` | Allow and check KDE Connect, mDNS and selected Steam or Sunshine ports from a trusted private subnet. Requires an active supported firewall and Python 3 |
| `--sunshine` | Install Sunshine for Moonlight and check the user service |
| `--lact` | Also install LACT (GPU fan curves, power limit, clocks) |

LAN sharing, Sunshine and LACT are optional. The script finds
the graphics card itself (NVIDIA wins over a Ryzen iGPU) and only sets up the
x3d-mode helper with `--x3d` on a two-CCD Ryzen X3D. On an RX 9070 XT, the
report checks the card's own amdgpu binding. The guide includes a Steam launch
option for games that pick the integrated GPU. See `fedora/README.txt`.
The tracked guide is an example. Releases omit it. Run `--guide` to generate
one using the installed hardware.

## CachyOS

Run as your normal user, not root (it asks for your sudo password). The flags
are the same as on Fedora.

```bash
bash cachyos/cachyos-setup.sh --check              # look only
bash cachyos/cachyos-setup.sh                      # set up
bash cachyos/cachyos-setup.sh --no-gaming --lact   # skip gaming, add LACT
```

| Flag | What it does |
|---|---|
| `--version` | Print the release version without running setup |
| `--help`, `--menu`, `--health` | Show usage, edit and manage profiles or check NVIDIA hardware |
| `--preview`, `--profile NAME` | Plan without sudo or select a profile |
| `--config FILE`, `--export-config FILE` | Load or save a local JSON selection with Python 3 |
| `--drivers-only`, `--apps-only` | Driver stack alone or selected apps without a full upgrade. Includes Steam dependencies and relevant NVIDIA Flatpak runtime checks |
| `--dev-core`, `--python`, `--node`, `--rust`, `--editors`, `--ai-tools`, `--containers` | Choose development groups individually. Rust checks the default toolchain and its components |
| `--rocm`, `--steam`, `--heroic`, `--browsers` | AMD compute, Steam, Heroic or Firefox and Chromium |
| `--vscode`, `--cursor`, `--claude`, `--opencode`, `--codex` | Select individual editors and AI tools |
| `--firefox`, `--chromium`, `--gaming-tools` | Select either browser or the gaming utilities separately |
| `--no-steam`, `--no-heroic`, `--no-gaming-tools`, `--no-firefox`, `--no-chromium` | Omit launchers, gaming utilities or browsers |
| `--no-dev-core`, `--no-python`, `--no-node`, `--no-rust`, `--no-containers`, `--no-rocm` | Omit development groups |
| `--no-vscode`, `--no-cursor`, `--no-claude`, `--no-opencode`, `--no-codex` | Omit individual editors or AI tools |
| `--undo-x3d` | Remove recorded, unchanged X3D files. Reboot afterward |
| `--diagnostics` | Save a local report for the current selection |
| `--check` | Show what is installed and active, change nothing (no sudo needed) |
| `--guide` | Only write the guide (no sudo needed) |
| `--no-update` | Skip the full `pacman -Syu` at the start |
| `--no-dev` | Skip AMD ROCm and dev tools: compilers, Git, GitHub CLI, Python with uv, Node.js, Rust, VS Code, Cursor, Claude Code, OpenCode, Codex CLI, Distrobox |
| `--no-gaming` | Skip gaming: 32-bit drivers, Steam, Proton-CachyOS, GameMode, X3D helper, MangoHud, gamescope, Lutris, GOverlay, Heroic, ProtonUp-Qt, Protontricks, GPU Screen Recorder, dlss-swapper (NVIDIA) |
| `--x3d` | Enable GameMode cache switching on supported two-CCD Ryzen X3D CPUs. Requires gaming and adds a passwordless sudo rule limited to two mode changes |
| `--snapshots` | Snapshot Btrfs root before upgrading if Snapper is present. Otherwise ask before an uncovered upgrade. Install snap-pac for later transactions |
| `--no-tuning`, `--no-snapshots` | Compatibility flags. `--no-tuning` also rejects `--lan` |
| `--check --eac` | Only check EAC Linux v2 prerequisites, without sudo |
| `--eac` | Same read-only check as `--check --eac`. See the CachyOS wiki for setup |
| `--lan=CIDR` | Allow and check KDE Connect, mDNS and selected Steam or Sunshine ports from a trusted private subnet. Requires an active supported firewall and Python 3 |
| `--sunshine` | Install Sunshine for Moonlight and check the user service |
| `--lact` | Also install LACT (GPU fan curves, power limit, clocks) |

What is different from Fedora:

- **CachyOS does a lot already.** Its kernel, zram, sysctl and I/O settings
  (`cachyos-settings`) stay as they are. Review the pacman update prompt.
- **Packages:** from CachyOS's repos first. VS Code and Cursor come from the
  AUR through paru if the repos lack them; Heroic, ProtonUp-Qt, Protontricks and
  GPU Screen Recorder from Flathub. A package no repo has is reported and
  skipped instead of stopping the run.
- **AMD** processors get microcode. The RX 9070 XT check verifies the card's
  own driver binding, even with Ryzen integrated graphics. On a 9950X3D,
  `--x3d` enables GameMode switching when the X3D driver is active.
- **NVIDIA:** every installed kernel (for example `linux-cachyos` and
  `linux-cachyos-lts`) gets its module, so the second kernel in the boot menu
  has a driver. The dedicated EAC kernel uses distro-signed modules from `eac-setup`.
- **Snapshots** use snap-pac with `--snapshots`. Setup leaves the boot menu alone.
- **Firewall** uses ufw or the active firewalld setup. Sharing needs `--lan`.

Details: `cachyos/README.txt`; the full guide (`cachyos-setup-guide.txt`) is
written on the first run.

## Windows

On a fresh Windows 11 desktop, connect to the internet and extract the ZIP
to a local folder. Save your work. Double-click `windows-setup.cmd` or run
this example in PowerShell from the extracted folder.

```powershell
.\windows-setup.cmd -gaming -tweaks -armoury -hwinfo -magician
```

**Windows Update, drivers and WinGet can request automatic restarts.** Press **P** during the
60-second countdown to postpone. Keep the folder in place. Sign back in with
the same administrator account and accept UAC after about 30 seconds. Setup
resumes with your flags. It uses a temporary sign-in task with normal user
rights and saves no password. Vendor installers may need confirmation.

Setup waits up to five minutes for a network connection and busy installers
on resume. Driver maintenance pauses for pending Windows servicing restarts.
If setup cannot read the GPU inventory, check Device Manager before retrying.
Setup checks both Adrenalin and driver versions to prevent downgrades.

Setup saves progress before launching WinGet and vendor installers, including
fallbacks. After an interruption it checks the recorded target before it
continues. If that check fails, inspect the installation before cancelling
recovery. Installer attempts and completions count distinct targets. App and
driver totals require verification. A pending restart is shown separately.

Setup installs system updates in rounds, then eligible Windows Update drivers.
It skips feature upgrades, optional updates, firmware-class drivers
and primary NVIDIA display drivers. It excludes AMD display drivers for both
dedicated and integrated graphics, including after restarts. Setup skips
bundles containing an excluded driver. Other eligible
drivers, including AMD system drivers, remain available. Setup waits until
no eligible updates or restarts are pending before installing vendor drivers
and applications.
Setup waits up to one hour per busy period, retries failed scans for five
minutes and rescans after partial results. The final report scans again.
Setup selects one driver offer per identified device and class per scan.
Limits are 12 install rounds, six restarts, three failed downloads and two
install attempts per update revision. Setup checks the task, trigger, account,
script path and flags before a scripted restart.
After an interruption, rerun the same command. With valid progress, a
manual run can restore a missing or expired task. A disabled or modified task
needs review. Setup allows one WinGet restart per package and checks the
app again at sign-in. Resolve persistent failures in
Settings before using `-cancelresume` to reset recovery. Restart when prompted
and add `-check` to the original command to verify.

Other examples

```bat
windows-setup.cmd -check              :: look only
windows-setup.cmd                     :: open the menu
windows-setup.cmd -gaming -tuning     :: plus more launchers and tuning tools
windows-setup.cmd -firefox            :: default setup plus Mozilla Firefox
windows-setup.cmd -hwinfo -magician   :: default setup plus hardware and SSD monitoring
windows-setup.cmd -tweaks -armoury    :: gaming settings and Armoury Crate
```

| Flag | What it does |
|---|---|
| `-version` | Print the release version without running setup |
| `-help`, `-menu`, `-preview` | Usage, interactive selection or a read-only plan |
| `-profile NAME`, `-config FILE`, `-exportconfig FILE` | Choose, load or save selections |
| `-health` | Read hardware status, NVIDIA telemetry, display recoveries in the last week and Windows Update history. Verify HDR and Smart Access Memory manually |
| `-chipsetonly`, `-gpuonly`, `-boardonly`, `-bluetoothonly` | Pick one driver task without update rounds or scripted restarts. Unverified hardware returns exit code 1. GPU includes Adrenalin unless `-noapps`. Bluetooth limits ASUS packages to that category |
| `-nochipset`, `-noboard` | Omit that vendor step. Both also skip Windows Update driver offers because chipset and board categories overlap |
| `-nosteam`, `-nobattlenet`, `-noruntimes`, `-nosevenzip` | Skip individual base apps |
| `-noepic`, `-noea`, `-noubisoft`, `-nogog` | Skip individual launchers |
| `-afterburner`, `-rtss`, `-cpuz`, `-gpuz` | Select monitoring tools individually |
| `-noafterburner`, `-nortss`, `-nocpuz`, `-nogpuz` | Exclude monitoring tools individually |
| `-git`, `-githubcli`, `-pwsh`, `-python`, `-nodejs` | Select developer tools individually |
| `-nogit`, `-nogithubcli`, `-nopwsh`, `-nopython`, `-nonodejs` | Exclude developer tools individually |
| `-buildtools`, `-rust`, `-cmake`, `-ninja`, `-ripgrep`, `-fd`, `-jq` | Select build and command-line tools individually |
| `-nobuildtools`, `-norust`, `-nocmake`, `-noninja`, `-noripgrep`, `-nofd`, `-nojq` | Exclude build and command-line tools individually |
| `-claude`, `-opencode`, `-codex` | Select coding CLIs individually |
| `-noclaude`, `-noopencode`, `-nocodex` | Exclude coding CLIs individually |
| `-valorant`, `-league`, `-ddu` | Select Valorant (EU), League of Legends (EUW) and Display Driver Uninstaller individually |
| `-novalorant`, `-noleague`, `-noddu` | Exclude Valorant (EU), League of Legends (EUW) and Display Driver Uninstaller individually |
| `-noobs`, `-nohwinfo`, `-novscode`, `-nocursor`, `-noaitools` | Exclude apps from tool groups |
| `-nobase`, `-noaura` | Omit automatic base apps or skip the Corsair memory plugin |
| `-steam`, `-battlenet`, `-epic`, `-ea`, `-ubisoft`, `-gog` | Choose launchers individually |
| `-discord`, `-obs`, `-vlc`, `-runtimes`, `-sevenzip`, `-vscode`, `-cursor`, `-aitools` | Select apps, game runtimes, editors or the three coding CLIs |
| `-undotweaks` | Restore previous gaming values and power plan in the original account. Confirm before overwriting later edits. No app, UTC, driver or update rollback |
| `-diagnostics` | Save a local diagnostic ZIP. Optionally add a profile or config. Keep `windows-diagnostics.ps1` next to setup |
| `-appsonly` | Base apps by default. Explicit selections install only those apps and prerequisites. Empty saved selections stop setup |
| `-driversonly` | Only vendor driver steps, with the same Radeon driver-only option as `-noapps` |
| `-nogpu` | Skip GPU setup and display offers in setup's Windows Update rounds. Leave chipset and board steps enabled |
| `-check` | Show what is installed, what has a newer version, change nothing (no admin needed) |
| `-guide` | Only write the guide (no admin needed) |
| `-noupdate` | Skip the script’s Windows Update rounds and automatic restarts. Windows can still update independently |
| `-norestart` | Disable scripted restarts. Resume still runs at sign-in. Vendor installers may initiate their own restarts |
| `-cancelresume` | Remove the pending sign-in task and progress. Setup rechecks cancellation and servicing activity after the countdown |
| `-nodrivers` | Skip all driver steps, including Windows Update drivers and Bluetooth recovery |
| `-noapps` | Skip apps including 7-Zip, G HUB, Armoury Crate and Samsung Magician. Allow driver-only Radeon setup and ignore Adrenalin app updates. NVIDIA setup can run interactively |
| `-utc` | Use UTC for the hardware clock on a dual-boot PC. Independent of `-tweaks` and `-all` |
| `-tweaks` | Enable Game Mode, disable background recording, mouse acceleration and Fast Startup, and select Balanced on dual-CCD X3D. Leaves GPU scheduling, windowed optimizations and VRR alone |
| `-resetgraphics` | Run alone to clear enabled overrides used by older releases. Includes identical manual settings. Keeps explicit Off values. Restart afterward |
| `-gaming` | Also install Epic Games, EA app, Ubisoft Connect, GOG Galaxy |
| `-nvidiaapp` | Install the NVIDIA App separately on a working GeForce system. Excluded from `-all` and `-noapps` |
| `-hwinfo` | Add HWiNFO through WinGet without the other tuning tools |
| `-tuning` | Also install MSI Afterburner + RivaTuner, HWiNFO, CPU-Z, GPU-Z |
| `-riot` | Also install Valorant, League of Legends |
| `-other` | Also install Display Driver Uninstaller, OBS Studio |
| `-dev` | Also install Git, GitHub CLI, VS Code, Cursor, PowerShell 7, Python, Node.js, Rust with the C++ Build Tools, CMake, Ninja, ripgrep, fd, jq, Claude Code, OpenCode, Codex CLI |
| `-all` | All app groups above. Gaming settings, browsers, G HUB, Samsung Magician and Armoury Crate stay opt-in |
| `-firefox` | Install missing Firefox via WinGet. Firefox manages updates |
| `-chrome` | Install missing Chrome via WinGet. Chrome manages updates |
| `-lghub` | Install Logitech G HUB through WinGet. Follow the installer and update in G HUB |
| `-magician` | Open Samsung Magician setup if missing. The script checks Samsung’s signature and the installer’s SHA-256 hash |
| `-armoury` | Install ASUS Armoury Crate through WinGet and offer the Aura Sync memory plugin for recognized Corsair RGB kits |

Use either browser flag or combine them. Both browsers manage their own
updates. Setup leaves your default browser unchanged. To choose Firefox,
open Settings > Apps > Default apps > Firefox and select **Set default**.

With `-armoury`, setup checks memory part numbers. For recognized Corsair
RGB kits, it opens the [Corsair RGB Memory Plugin for ASUS Aura Sync](https://www.corsair.com/de/de/s/downloads#more-downloads)
installer after verifying the ZIP checksum and Corsair's signature. This also
works if Armoury Crate is already installed. Setup skips plugin version 2.2.115
or newer and leaves iCUE alone. After restarting, check **Armoury Crate > Aura
Sync** for your RAM. Remove the plugin under **Settings > Apps**.

The default run includes Windows updates, GPU and chipset drivers, ASUS mainboard
drivers, game runtimes, 7-Zip, Steam, Battle.net. The script compares each
driver and app with the newest version: `-check` marks newer ones as `UPDATE`,
and a normal run installs only what is missing or outdated. On dual-CCD Ryzen
X3D systems, check the optimizer service and Xbox Game Bar rows after reboot.
The report also shows Samsung 990 PRO firmware revisions. Setup leaves SSD
firmware alone. Use Samsung Magician itself for app updates.
`-dev` is roughly the Windows side of the Fedora dev setup; WSL is left out on
purpose (see the guide). Details: `windows/README.txt`; the full guide
(`windows-setup-guide.txt`) is written on the first run.

### GeForce on Windows

Run `.\windows-setup.cmd -check -gpuonly` to check a single active GeForce,
including on a PC with integrated graphics. Setup looks up unnamed adapters
in NVIDIA’s PCI table and requires a matching WHQL Game Ready package for
the model, Windows version and desktop or notebook hardware. It checks the
installer signature and verifies the signed driver on the same adapter.
Multiple NVIDIA cards, unknown models and device errors need manual review.
Use `-nogpu` if you manage Studio or OEM graphics drivers separately.

Run `.\windows-setup.cmd -gpuonly` for the driver. If the vendor installer
opens, select the driver alone to skip its app offer. To add the app later,
run `.\windows-setup.cmd -appsonly -nvidiaapp`. The app updates itself.

### Ryzen X3D and Radeon

The [Windows README](windows/README.txt) has a short pre-install BIOS checklist
for ASUS X870, including UEFI, fTPM, Secure Boot, Resizable BAR, memory and
X3D settings. The generated guide adapts the checklist to the PC. Setup leaves
firmware settings alone.

Setup checks for **AMD Software Adrenalin Edition** separately from the
signed display driver. If Windows already supplied the driver and the app
is missing, setup offers AMD's installer. A healthy driver on an unknown
branch needs explicit confirmation before replacement. Review the installed
version before typing `YES`. Windows Update history can suggest a source
but cannot prove how the active driver was installed. Choose **Default** and leave
**Factory Reset** off. Use `-noapps` to allow a driver-only installation.

On Windows 11 with a recognized RX 9070 XT, setup prefers AMD's full WHQL
package for the selected release and can fall back to AMD Auto-Detect.
After downloading, setup checks Windows Update activity and the live driver
again. A device error, an unsigned driver or a driver newer than all listed
versions requires manual review. Setup checks the app version and the same
primary adapter after installation, including across restarts. Adding
Adrenalin can leave a healthy signed driver unchanged. Disabled
adapters are skipped. A missing secondary iGPU alone never triggers a
second Adrenalin installation. Check unresolved devices in Device Manager.

**After AMD Cleanup Utility**, Windows may download a driver independently.
Setup leaves Windows Update policies unchanged. To avoid a background download,
get the full Adrenalin installer from AMD before disconnecting, install it
offline, restart and reconnect. Auto-Detect and the setup script need internet
access.

AMD setup waits for installer workers and verifies the result before moving
on. Closing AMD Chipset Software after installation can return code `2`.
Setup checks for the target version or a pending restart before requesting
a reboot. It verifies the chipset version again at sign-in before proceeding.
Without either signal, setup pauses for a manual restart and verification.

The gaming report distinguishes saved preferences from Windows defaults. Check
GPU and monitor support in Windows Graphics settings.

### ASUS mainboard drivers

Windows Update often has no drivers for the board, so on ASUS boards the script
gets them straight from ASUS. No DriverHub or Armoury Crate needed.

- **Source:** the same driver list your board's ASUS support page shows. The
  script looks up the model Windows reports.
- **What it installs:** LAN, Wi-Fi, Bluetooth, audio and USB-C drivers. For each
  driver it takes only the newest package and checks the download against the
  SHA-256 checksum that ASUS publishes.
- **Only what fits:** each ASUS package lists the hardware it is for. The
  script installs a package only if that hardware is in the PC and the installed
  driver is older or Windows' generic one. For example, if a board can come
  with Realtek or MediaTek Wi-Fi, only the chip you have gets a driver.
- Setup normally runs the silent install command from ASUS.
- **Bluetooth Code 43** on a generic USB adapter can trigger one recovery
  attempt per setup run, including across restarts. Setup requires an exact
  USB ID and interface match in one Bluetooth INF with a signed catalog in
  the verified ASUS archive. This also covers models omitted from ASUS's
  setup list. It skips ambiguous matches and uses PnPUtil without removing
  devices or forcing a driver. After installation or restart it checks the
  same adapter, driver health, signature, provider, version and published
  INF checksum. Verify pairing in Windows. If the error persists, see
  Device Manager and the setup guide.
- **Left out:** chipset (installed from AMD directly, which is newer), the GPU
  driver for the CPU's built-in graphics, BIOS, RAID, and utilities such as
  Armoury Crate. Use `-armoury` to install it separately.
- **Driver status** comes from all matching devices on each run. Setup
  caches hardware IDs and version by the verified archive hash in
  `asus-drivers.txt`. It ignores older filename and outcome records.
  Setup checks Device Manager errors and signing status. It skips downloads
  without a published checksum. Verified archives with unknown IDs show as
  `check` until setup inspects them. Vendor requests have bounded retries.
  Delete the cache to refresh metadata.

Other board makers (MSI, Gigabyte, ASRock) have no public driver list, so the
script links to the board's support page instead.

## Files the scripts create

Every download includes `VERSION.txt`. Keep it next to setup so help,
previews and diagnostic reports can show the release. Source checkouts
without this file display `development`. Diagnostics describe the requested
plan and effective app and system settings. They omit the config filename
and filter private IPv4 and MAC addresses. Check the contents before sharing.

All three can export local JSON files of selections. **M** manages these
files in the setup folder. Use a new filename for each export. Linux checks
the 16 KiB limit before creating a profile. Windows keeps resume data separate. Windows preserves
app exclusions across exports and restarts. On Linux, a saved
`--x3d` selection still requires gaming tools. Preview it with
`--preview --config my-pc.json` before applying it. Keep the Windows
`backups/gaming-settings.json` for `-undotweaks` and the Linux
`fedora-x3d-files.txt` or `cachyos-x3d-files.txt` for `--undo-x3d`.
A successful restore removes its record. Edited X3D files require manual
review. Fedora's EAC rollback is separate.

The scripts keep their files in their own folders. Windows also uses a temporary
`PC-Setup-Resume-*` task in Task Scheduler through updates, drivers and apps. Setup removes
the task and progress after app setup or on cancellation. The task expires after
seven days. If the folder moved, remove the task whose description shows the
old path and delete that folder's `windows-setup-resume.json`.

| Script | Files |
|---|---|
| Fedora | `fedora-diagnostics-*.tar.gz` optional local report<br>`fedora-setup-guide.txt`: GPU selection, EAC v2 instructions and the `--check` report. `fedora-eac-args.txt` records hashed entry IDs and additions retained until verified EAC rollback |
| CachyOS | `cachyos-diagnostics-*.tar.gz` optional local report<br>`cachyos-setup-guide.txt` with GPU selection, EAC v2 instructions, snapshot coverage and the `--check` report. The guide preserves verification flags. Temporary `.aur-*` cache during AUR builds |
| Windows | `windows-diagnostics-*.zip` optional local report<br>`windows-setup-guide.txt`: the guide with browser and G HUB instructions and the `-check` report<br>`windows-setup.log`: log across update restarts, including skipped display offers<br>`windows-setup-resume.json`: run timing, pending installer, action totals, separate download and install counts, driver checkpoints, NVIDIA adapter ID, adapter versions, prior Adrenalin state, Bluetooth recovery attempt, task identity and WinGet restart history<br>`asus-drivers.txt`: verified ASUS package hashes, hardware IDs and versions<br>`downloads\`: temporary installers, including the NVIDIA App, Samsung Magician and the Corsair Aura Sync plugin. Cleanup preserves files for installers that may still be running |

The diagnostics can include NVIDIA device IDs and driver events. Review them before sharing.

Both Linux scripts remove temporary `.installer-*` files after use.

Outside their folders they only change what they are meant to set up: system
settings, installed apps and drivers. CachyOS gives paru or yay a temporary cache in
the script folder for each AUR install. Cleanup removes only that directory.

The Windows script needs about 3 GB free in its folder during a run (the NVIDIA
driver package is unpacked there). Use a local folder so the same path will be
available at sign-in.
The guides are refreshed at the end of every run, or on demand with `--guide`
(Fedora, CachyOS) and `-guide` (Windows).

## Checks

Every push checks the documented flags and runs mocked behavior tests, `shellcheck` on the Linux scripts, a parse
of the Windows script in Windows PowerShell 5.1 (the version it runs in), and
the line endings each system needs (LF for the
`.sh` files, CRLF for the Windows files). Before publishing, the release workflow verifies the checksums,
extracts the downloads, compares the files with the tested checkout and
checks the exact VERSION.txt contents and runs the help and version commands
from each archive. Publishing requires a single matching changelog section
with completed release notes. Tests load saved v1.8.0 selections.

The **Vendor checks** workflow runs every Monday at 06:17 UTC or manually
from Actions. It checks pinned downloads, fallback executable signatures
and publishers, exact WinGet manifest IDs and versions, and the Samsung
and Corsair catalogs. It searches Corsair's public downloads catalog for
the ASUS Aura Sync memory plugin and compares the latest listed version
with the pinned ZIP. A newer version fails the check for review.
It exercises the Windows driver parsers against AMD, ASUS and NVIDIA using sample hardware. Dynamic catalogs can
require manual version checks. Review failures before changing a pin. The
workflow never runs the downloaded installers or updates checksums.
