# PC setup scripts

Quick setup scripts for a fresh install. Each one checks what is already done
and only does what is missing, so it is safe to re-run.

| Folder | System | What it sets up |
|---|---|---|
| [`linux/`](linux/) | Fedora (Workstation, KDE, Silverblue, Kinoite), Bazzite, CachyOS, Arch Linux, EndeavourOS, Ubuntu/Kubuntu (24.04+), Linux Mint (22+), Pop!_OS (24.04+) | Auto-detects the Linux distribution from `/etc/os-release`: NVIDIA + CUDA/OpenCL with kernel module and GPU runtime checks or AMD/Intel Mesa with optional ROCm, codecs, universal gaming stack (GPU 32-bit/Vulkan deps + Steam, Lutris, ProtonPlus, skipping what the distro pre-installs), everyday apps (Firefox, Chromium, Discord, OBS Studio, VLC), dev tools, AI coding CLIs, optional Flatpak + Flathub (avoiding Ubuntu Snap browser stubs) and separate EAC v2 checks/setup. Unified interactive menu, saved profiles, Rust toolchain checks, disk estimates, verification and diagnostics |
| [`windows/`](windows/) | Windows 10/11 | Modular PowerShell 5.1 setup (`windows-setup.ps1` + `lib/`): Windows Update with sign-in recovery through WinGet and AMD display drivers excluded, BIOS checklist, GeForce Game Ready drivers and optional NVIDIA App, AMD Adrenalin and signed Radeon driver checks, AMD chipset recovery (AM4/AM5), Intel signed display driver checks, ASUS driver checks and Bluetooth Code 43 recovery, lean gaming stack (game runtimes + Steam), optional launchers (Battle.net, Epic, EA, Ubisoft, GOG), Firefox, Chrome, Discord, OBS Studio, VLC, 7-Zip, HWiNFO, tuning/monitoring tools, Samsung Magician, Logitech G HUB, Armoury Crate with Corsair Aura Sync, dev tools, `-upgrade` mode for installed apps and opt-in gaming tweaks. Unified interactive menu, saved profiles, disk estimates, selective drivers, gaming settings backup, restart recovery and diagnostics |

## Download

See the [changelog](CHANGELOG.md) for recent fixes and new options.
Download the archive for your system and `SHA256SUMS.txt` from the
[latest release](../../releases/latest). Older versions are on the
[Releases](../../releases) page.

- `linux-setup-vX.Y.Z.tar.gz`: unpack with `tar xzf`, then `bash linux-setup.sh`
- `windows-setup-vX.Y.Z.zip`: unzip on the PC, then double-click `windows-setup.cmd`
- `SHA256SUMS.txt`: checksums of all archives

Before extracting, compare the archive's SHA-256 with its entry in
`SHA256SUMS.txt`. For example, for v2.0.0 use
`sha256sum linux-setup-v2.0.0.tar.gz` on Linux or
`Get-FileHash .\windows-setup-v2.0.0.zip -Algorithm SHA256` in PowerShell.
Use the actual filename you downloaded.

To publish a release, select **Actions > Release > Run workflow**, choose
the branch and enter an unused version in the form `vX.Y.Z`. Alternatively,
tag the tested commit and push that tag. The workflow runs the checks
before building and publishing both archives and their checksums.
A matching version heading in `CHANGELOG.md` supplies the release notes.
Otherwise GitHub generates them.

## Unified menu and profiles

Running `bash linux-setup.sh` or `windows-setup.cmd` / `windows-setup.ps1`
with **no arguments** opens the same interactive menu on both platforms
(explicit flags skip the menu).

```text
Main Menu
  Setup
    1  Recommended gaming    Updates, drivers, and gaming stack
    2  Choose profile        Pick minimal, gaming, developer, workstation, or saved
    3  Customize             Start minimal and pick everything yourself
    4  Drivers only          Install or update graphics/system drivers only
    5  Apps only             Install selected apps without a full OS upgrade

  Tools & Checks
    6  Check system          Inspect what is installed (read-only, no changes)
    7  Diagnostics           Collect local troubleshooting archive
    8  Write guide           Generate the offline setup guide file
    H  Hardware health       Inspect GPU, drivers, disks/RTC status
    U  Update apps           Upgrade already-installed apps only (Windows)
    E  Anti-Cheat (EAC v2)   Check, enable, reboot into, or undo EAC v2 (Linux)

  Profiles & Recovery
    9  Resume                Resume saved / interrupted setup
    M  Saved profiles        Load, rename, or delete saved JSON profiles
    Q  Exit
```

| Profile | Linux | Windows |
|---|---|---|
| `minimal` | System updates and GPU/CPU drivers | Windows Update and GPU/chipset/board drivers |
| `gaming` | Minimal + codecs + `--gaming` (GPU 32-bit/Vulkan deps, Steam, Lutris, ProtonPlus) | Minimal + `-gaming` (game runtimes + Steam) |
| `developer` | Minimal + codecs + `--dev` (compilers, Python, Node, Rust, VS Code, Cursor, AI CLIs) | Minimal + `-dev` (Git, gh, pwsh, Python, Node, Build Tools, Rust, CMake, Ninja, rg, fd, jq, VS Code, Cursor, AI CLIs) |
| `workstation` | Gaming and developer combined | Gaming and developer combined |
| `custom` | Load `my-pc.json` from the setup folder | Load `my-pc.json` from the setup folder |

### Edit your selection

Inside the selection screen, options are organized into matching categories
(**System & Drivers / Extras**, **Gaming**, **Browsers & Apps**,
**Hardware & Tuning** on Windows, and **Development**) in a 2-column layout
with plain-English descriptions next to every item. A checkmark (`[x]`) shows
what is included, and `*` marks group toggles (such as `* All gaming` or
`* All dev tools`). Enter space- or comma-separated numbers or ranges (for
example `2 5` or `14-18`) to toggle items or groups. Press **P** to preview,
**C** to check, **D** to collect diagnostics, **S** to save a new JSON profile,
**R** to review and confirm before running, **B** to go back, or **Q** to exit.
Use **M** on the main menu to edit, rename or delete saved profiles.

- **Universal gaming option (`--gaming` / `-gaming`):**
  - On **Linux**, `--gaming` installs the needed graphics/32-bit/Vulkan gaming
    dependencies for NVIDIA, AMD or Intel, plus **Steam**, **Lutris** and
    **ProtonPlus** — nothing else, and distros like **Bazzite** and **CachyOS**
    skip components they already pre-install.
  - On **Windows**, `-gaming` installs only the required game runtimes
    (Visual C++, DirectX legacy, .NET 10 Desktop Runtime) and **Steam**.
    Other launchers (Battle.net, Epic, EA, Ubisoft, GOG) and 7-Zip remain
    optional toggles.
- **Individual overrides:** use `--no-<name>` (Linux) or `-no<name>` (Windows)
  to exclude a member from a profile or group. For example,
  `--profile developer --no-cursor` on Linux or `-dev -nocursor` on Windows.
- **Apps-only mode:** `--apps-only` (Linux) or `-appsonly` (Windows) installs
  only the selected apps and their dependencies without a full system upgrade.
  The Apps menu starts empty so you pick exactly what you want.
- **Opt-in extras:** Windows gaming tweaks (`-tweaks`), hardware utilities and
  extra launchers stay opt-in; Linux Flatpak setup (`--flatpak`) and AMD ROCm
  (`--rocm`) stay opt-in.

```powershell
.\windows-setup.cmd -preview -profile gaming -tweaks -firefox -discord
.\windows-setup.cmd -exportconfig my-pc.json -profile gaming -tweaks -firefox
.\windows-setup.cmd -profile custom
```

```bash
bash linux-setup.sh --export-config my-pc.json --profile gaming --firefox --flatpak
bash linux-setup.sh --preview --profile custom
bash linux-setup.sh --config my-pc.json
```

Preview shows the selection, planned actions, skipped work and estimated
disk space without installing, writing setup files, elevating or rebooting.

Use a new local JSON filename for exports. On Linux the file contains a
`profile` and `options` array (`{"profile":"gaming","options":["--firefox","--flatpak"]}`)
and works across Fedora, Bazzite, CachyOS and Ubuntu/Kubuntu. Windows exports
resolved switches without leading dashes and also accepts named selections:

```json
{
  "profile": "gaming",
  "windowsUpdate": true,
  "drivers": {"chipset": true, "graphics": true, "motherboard": true},
  "applications": {
    "firefox": true, "chrome": false, "discord": true,
    "battlenet": true, "armouryCrate": true, "corsairAura": true
  },
  "gamingTweaks": true, "development": false, "dualBoot": false
}
```

## Checking the result

The generated guide starts with your selections and relevant follow-up steps.
Review **Next steps** after a check or setup. On NVIDIA Linux systems using
Flatpak apps (such as ProtonPlus or `--flatpak`), checks include the matching
GL and GL32 runtimes.

On Linux, `--check --apps-only --rust` verifies the account's default rustup
toolchain (`rustc`, `cargo`, `rust-analyzer`, `clippy`, `rustfmt`). Setup uses
`stable` when there is no default and keeps any configured default.

On Linux, `--health` checks GPU PCI binding, loaded kernel modules, telemetry
and Vulkan ICD status across NVIDIA (`nvidia-smi` + DRM modesetting), AMD
(`amdgpu`, VRAM/temp, RADV ICD) and Intel (`xe`/`i915`, temp, Intel ICD), plus
dual-boot RTC status. Cards assigned to `vfio-pci` are ignored, and recognized
legacy NVIDIA hardware stops automatic graphics setup for manual branch
selection. On Windows, `-health` checks all physical disks, active GPU status
(NVIDIA, AMD or Intel), display recovery events and Windows Update driver
history.

Setup and check return zero when the selected steps are complete. A reboot
notice alone is fine. Missing items, pending Windows updates, failed checks,
manual steps or errors produce a nonzero exit code.

The scripts check downloaded vendor installer scripts against pinned SHA-256
hashes. If a vendor changes a script, setup skips it or stops.

## Maintenance and diagnostics

From PowerShell on Windows, run `.\windows-setup.cmd -appsonly -firefox` to
install Firefox if missing, or `.\windows-setup.cmd -driversonly -nogpu` for
chipset and board drivers. On Linux, use `--apps-only` or `--drivers-only` the
same way.

Run `-diagnostics` on Windows or `--diagnostics` on Linux (optionally with a
profile or config, or press **D** in the menu). Each creates a local archive
with text reports without elevation or uploads, filtering private addresses,
command lines and common identifiers. Review before sharing and delete when
finished.

## Linux defaults and Easy Anti-Cheat Linux v2

Normal Linux setup leaves the distro's network, firewall, memory, audio,
snapshot, GameMode/X3D, controller and kernel tuning defaults untouched.

**Fedora** follows [Epic's Fedora instructions](https://www.easy.ac/support/articles#linux-setup)
for games such as Fortnite. Use these commands separately from normal setup.
Enable Secure Boot with trusted keys, TPM 2.0 (AMD fTPM) and IOMMU (AMD-Vi).
Keep disk recovery keys handy. Run the check first on a standard Fedora kernel.

```bash
bash linux/linux-setup.sh --check --eac
bash linux/linux-setup.sh --eac
# Reboot manually, then repeat the check.
```

Epic specifies `lockdown=integrity`, `iommu.passthrough=0`, `intel_iommu=on`
(including on AMD) and `sysctl.kernel.kexec_load_disabled=1`. Setup updates
current Fedora entries individually with `grubby` (and can top up newly
installed kernel entries when `--eac` is re-run) and keeps `fedora-eac-args.txt`
for verified rollback via `bash linux/linux-setup.sh --undo-eac`. On NVIDIA,
`--check --eac` inspects `modinfo -F signer nvidia` and flags locally signed
`akmods` MOK keys.

**CachyOS (and Arch / EndeavourOS with CachyOS repos)** uses the official
[EAC kernel and tooling](https://wiki.cachyos.org/configuration/easy_anti_cheat/):
`--check --eac` verifies UEFI, Secure Boot, TPM 2.0, IOMMU, `eac-setup`,
`eac-status`, `linux-cachyos-eac` (plus prebuilt NVIDIA EAC module on NVIDIA),
TPM measured boot log and Proton EasyAntiCheat Runtime; `--eac` checks hardware
prerequisites, installs `linux-cachyos-eac` and runs `sudo eac-setup` to create
an isolated EAC boot entry without touching your normal kernel; `--eac-boot`
(or **Menu > E > 3**) performs a one-shot UEFI reboot (`sudo eac-setup boot`)
into the EAC entry. On stock Arch/EndeavourOS without CachyOS repos,
`--check --eac` also reports `sbctl status` when installed.

**Bazzite & Fedora Atomic (Silverblue / Kinoite)** integrate `rpm-ostree kargs`
(and `ujust check-anticheat` on Bazzite): `--check --eac` runs runtime checks,
detects staged kargs in pending deployments as `REBOOT`, and audits out-of-tree
taint and MOK keys; `--eac` records added kargs in `<distro>-eac-args.txt` and
applies them via `rpm-ostree kargs --append-if-missing`; `--undo-eac` removes
only the recorded kargs. (Avoid Secure Boot/lockdown on Steam Deck handhelds.)

**Ubuntu, Kubuntu and Linux Mint (22+)** use Canonical's pre-signed kernel
modules and let you choose between two GRUB modes during `--eac`:
- **Global (default):** writes `/etc/default/grub.d/90-pc-setup-eac.cfg` (no
  extra boot entry).
- **Dedicated `[EAC v2]` GRUB boot entry:** keeps your normal boot untouched,
  adds `/etc/grub.d/42_pc_setup_eac` (`--id pc-setup-eac`),
  `/etc/default/grub.d/90-pc-setup-eac-saved.cfg`, a one-click Start Menu
  launcher (**Reboot into EAC v2**,
  `/usr/local/share/applications/pc-setup-eac-boot.desktop`) backed by
  `pkexec /usr/local/sbin/pc-setup-eac-boot`, and CLI `--eac-boot` (**Menu >
  E > 3**). Clicking the Start Menu shortcut or running `--eac-boot` performs
  a clean one-shot cold UEFI reboot (`grub-reboot pc-setup-eac` +
  `systemctl reboot`) so Secure Boot and TPM 2.0 measured boot checks stay
  intact.

On both modes, `--eac` verifies `CONFIG_BPF_LSM=y`, switches NVIDIA DKMS
installs to Canonical's pre-signed `linux-modules-nvidia-*` package (no custom
MOK key needed), preserves AppArmor while appending `bpf` to `lsm=` if needed,
and stores SHA-256 hashes in `<distro>-eac-args.txt` for verified `--undo-eac`.
On **Pop!_OS**, `--check --eac` inspects `systemd-boot` (`kernelstub`) and
System76 kernel status without touching GRUB.

## Linux

Run as your normal user, not root (it asks for your sudo password). Keep `lib/`
and `distros/` in the same folder as `linux-setup.sh`. The script detects
Fedora (Workstation/KDE/Silverblue/Kinoite), Bazzite, CachyOS, Arch Linux,
EndeavourOS, Ubuntu/Kubuntu (24.04+), Linux Mint (22+) and Pop!_OS (24.04+)
automatically.

```bash
bash linux/linux-setup.sh                               # open interactive menu
bash linux/linux-setup.sh --check                       # look only
bash linux/linux-setup.sh --profile gaming --flatpak    # gaming + Flatpak/Flathub
bash linux/linux-setup.sh --profile minimal             # updates + drivers only
```

| Flag | What it does |
|---|---|
| `--version` | Print the release version without running setup |
| `--help`, `--menu`, `--health` | Show usage, open the interactive menu or check hardware/NVIDIA |
| `--preview`, `--profile NAME` | Plan without sudo or select `minimal`, `gaming`, `developer`, `workstation` or `custom` |
| `--config FILE`, `--export-config FILE` | Load or save a local JSON selection with Python 3 |
| `--drivers-only`, `--apps-only` | Driver stack alone or selected apps and dependencies without a full upgrade |
| `--gaming`, `--no-gaming` | Universal gaming stack: GPU 32-bit/Vulkan gaming deps + Steam, Lutris and ProtonPlus |
| `--steam`, `--lutris`, `--protonplus` | Select individual gaming apps |
| `--no-steam`, `--no-lutris`, `--no-protonplus` | Omit individual gaming apps |
| `--browsers`, `--firefox`, `--chromium` | Select browsers |
| `--discord`, `--obs`, `--vlc` | Select Discord, OBS Studio or VLC |
| `--no-firefox`, `--no-chromium`, `--no-discord`, `--no-obs`, `--no-vlc` | Omit everyday apps |
| `--dev`, `--no-dev` | Select or skip all development tools |
| `--dev-core`, `--python`, `--node`, `--rust`, `--editors`, `--ai-tools` | Select development groups individually |
| `--vscode`, `--cursor`, `--antigravity`, `--claude`, `--opencode`, `--codex`, `--agy` | Select individual editors and AI tools (Antigravity App and `agy` CLI) |
| `--no-dev-core`, `--no-python`, `--no-node`, `--no-rust` | Omit development groups |
| `--no-vscode`, `--no-cursor`, `--no-antigravity`, `--no-claude`, `--no-opencode`, `--no-codex`, `--no-agy` | Omit individual editors or AI tools |
| `--flatpak`, `--no-flatpak` | Set up Flatpak and Flathub, add software store integration on Ubuntu/Kubuntu, check NVIDIA Flatpak runtimes and prefer Flathub over Ubuntu Snap browsers |
| `--rocm`, `--no-rocm` | Opt into or omit AMD ROCm compute packages |
| `--diagnostics` | Save a local report for the current selection |
| `--check` | Show what is installed and active, change nothing (no sudo needed) |
| `--guide` | Only write the guide (no sudo needed) |
| `--no-update` | Skip the full system upgrade at the start |
| `--eac`, `--eac-boot`, `--undo-eac` | Configure, reboot once into a dedicated EAC entry (CachyOS / Ubuntu / Mint) or undo EAC v2 (`--check --eac` checks readiness, taint/MOK, TPM log and Steam runtime) |

### Distribution notes

- **Fedora (44/45+):** Enables RPM Fusion when needed, builds NVIDIA `akmod`
  modules (creating and queuing a MOK Secure Boot key if Secure Boot is on) or
  installs AMD/Intel Mesa with full-codec VA-API, installs 32-bit gaming libs,
  Steam, Lutris and ProtonPlus (Flathub), and supports per-entry EAC v2 setup.
- **Bazzite & Fedora Atomic (Silverblue / Kinoite):** Immutable Fedora Atomic
  images. Bazzite skips pre-installed GPU drivers, 32-bit gaming libs, codecs,
  Steam and Lutris and updates via `ujust update`. Stock Silverblue and Kinoite
  update via `rpm-ostree upgrade` + `flatpak update`, install desktop and gaming
  apps from Flathub and CLI dev tools via Homebrew (`brew`) without `rpm-ostree`
  layering, and support `rpm-ostree kargs` EAC v2 setup/rollback.
- **CachyOS, Arch Linux & EndeavourOS:** Keeps the distro's kernel and settings
  intact. Verifies an NVIDIA module for every installed kernel (prebuilt or DKMS)
  or AMD/Intel Mesa, installs CPU microcode, checks `[multilib]` on Arch/EndeavourOS,
  checks/installs missing gaming libs, Steam, Lutris and ProtonPlus, and uses
  repo packages first with `paru`/`yay` AUR (or Flathub fallback for VS Code).
- **Ubuntu/Kubuntu (24.04+), Linux Mint (22+) & Pop!_OS (24.04+):** Enables
  `universe`, `multiverse` (Ubuntu) and `i386` multiarch (for gaming), uses
  Canonical pre-signed `linux-modules-nvidia-*` packages with `ubuntu-drivers`
  (or `system76-driver-nvidia` on Pop!_OS) for NVIDIA or Mesa RADV/ANV for AMD
  and Intel, installs CPU microcode, native `steam-installer`, `lutris` and
  ProtonPlus. Avoids Ubuntu's transitional Snap browser stubs via Mozilla's
  official `.deb` APT repo or Flathub; Mint and Pop!_OS keep their native
  Flatpak-enabled app stores without adding Discover/GNOME Software plugins.
  (Debian-based LMDE is cleanly rejected.)

Details: `linux/README.txt`; the full guide (`<distro>-setup-guide.txt`) is
written on the first run or with `--guide`.

## Windows

On a fresh Windows 11 desktop, connect to the internet and extract the ZIP to a
local folder. Save your work. Double-click `windows-setup.cmd` to open the
interactive menu, or run with flags in PowerShell:

```powershell
.\windows-setup.cmd -profile gaming -tweaks -firefox -discord
```

**Windows Update, drivers and WinGet can request automatic restarts.** Press
**P** during the 60-second countdown to postpone. Keep the folder in place.
Sign back in with the same administrator account and accept UAC after about 30
seconds. Setup resumes with your flags using a temporary sign-in task (no
password saved).

Setup installs Windows system updates first, then eligible Windows Update
drivers while excluding feature upgrades, optional updates, firmware-class
drivers, all AMD display drivers (including iGPU) and primary NVIDIA display
drivers. Limits are 12 install rounds, six restarts, three failed downloads and
two install attempts per revision. Use `-cancelresume` to clear pending
recovery if needed.

Other examples

```bat
windows-setup.cmd                       :: open the interactive menu
windows-setup.cmd -check                :: look only
windows-setup.cmd -profile gaming       :: updates, drivers, runtimes + Steam
windows-setup.cmd -gaming -battlenet -epic -firefox
windows-setup.cmd -appsonly -discord -obs -vlc
windows-setup.cmd -tweaks -armoury      :: gaming tweaks and Armoury Crate
```

| Flag | What it does |
|---|---|
| `-version` | Print the release version without running setup |
| `-help`, `-menu`, `-preview` | Usage, interactive menu or a read-only plan |
| `-profile NAME`, `-config FILE`, `-exportconfig FILE` | Choose, load or save selections |
| `-health` | Read hardware status, NVIDIA telemetry, display recoveries in the last week and Windows Update history |
| `-chipsetonly`, `-gpuonly`, `-boardonly`, `-bluetoothonly` | Pick one driver task without update rounds or scripted restarts |
| `-nochipset`, `-noboard` | Omit that vendor step (also skips overlapping Windows Update driver offers) |
| `-gaming`, `-nogaming` | Lean gaming stack: game runtimes (VC++, DirectX, .NET 10) and Steam |
| `-runtimes`, `-steam`, `-noruntimes`, `-nosteam` | Select or exclude game runtimes or Steam individually |
| `-battlenet`, `-epic`, `-ea`, `-ubisoft`, `-gog` | Optional extra game launchers |
| `-sevenzip`, `-discord`, `-obs`, `-vlc` | Optional utility and media/chat apps |
| `-firefox`, `-chrome` | Install missing Firefox or Chrome via WinGet (self-updating) |
| `-afterburner`, `-rtss`, `-cpuz`, `-gpuz`, `-hwinfo` | Select monitoring tools individually |
| `-noafterburner`, `-nortss`, `-nocpuz`, `-nogpuz`, `-nohwinfo` | Exclude monitoring tools individually |
| `-tuning` | Monitoring group: MSI Afterburner + RivaTuner, HWiNFO, CPU-Z, GPU-Z |
| `-riot`, `-valorant`, `-league`, `-novalorant`, `-noleague` | Select or exclude Riot Games (Valorant EU, League of Legends EUW) |
| `-other`, `-ddu`, `-noddu`, `-noobs` | Display Driver Uninstaller and OBS Studio group/exclusions |
| `-dev`, `-nodev` | Select or skip all developer tools |
| `-git`, `-githubcli`, `-pwsh`, `-python`, `-nodejs` | Select developer tools individually |
| `-nogit`, `-nogithubcli`, `-nopwsh`, `-nopython`, `-nonodejs` | Exclude developer tools individually |
| `-buildtools`, `-rust`, `-cmake`, `-ninja`, `-ripgrep`, `-fd`, `-jq` | Select build and command-line tools individually |
| `-nobuildtools`, `-norust`, `-nocmake`, `-noninja`, `-noripgrep`, `-nofd`, `-nojq` | Exclude build and command-line tools individually |
| `-vscode`, `-cursor`, `-aitools`, `-novscode`, `-nocursor`, `-noaitools` | Select or exclude editors or the AI tools group |
| `-antigravity`, `-claude`, `-opencode`, `-codex`, `-agy` | Select Antigravity App or coding CLIs individually |
| `-noantigravity`, `-noclaude`, `-noopencode`, `-nocodex`, `-noagy` | Exclude Antigravity App or coding CLIs individually |
| `-all` | All app groups (`-gaming`, `-tuning`, `-riot`, `-other`, `-dev`) |
| `-lghub` | Install Logitech G HUB through WinGet (separate from `-all`) |
| `-nvidiaapp` | Install the NVIDIA App separately on a working GeForce system |
| `-magician` | Open Samsung Magician setup if missing (verified signature + SHA-256) |
| `-armoury`, `-noaura` | Install ASUS Armoury Crate and offer the verified Corsair Aura Sync RAM plugin |
| `-undotweaks` | Restore previous gaming values and power plan in the original account |
| `-diagnostics` | Save a local diagnostic ZIP (`windows-diagnostics.ps1` next to setup) |
| `-appsonly` | Gaming stack by default, or only the explicit app flags you specify |
| `-upgrade` | Upgrade already-installed selected apps only (implies `-appsonly`, skips missing apps) |
| `-driversonly` | Only vendor driver steps, no Windows Update |
| `-nogpu` | Skip GPU setup and display offers in Windows Update rounds |
| `-nodrivers` | Skip all driver steps, including Windows Update drivers and Bluetooth recovery |
| `-noapps` | Skip apps and allow driver-only Radeon setup |
| `-check` | Show what is installed and what has a newer version, change nothing (no admin needed) |
| `-guide` | Only write the guide (no admin needed) |
| `-noupdate` | Skip Windows Update rounds and scripted restarts |
| `-norestart` | Disable scripted restarts (resume still runs at sign-in) |
| `-cancelresume` | Remove the pending sign-in task and progress, then exit |
| `-utc` | Use UTC for the hardware clock on a dual-boot PC |
| `-tweaks` | Enable Game Mode, disable DVR, mouse acceleration and Fast Startup, and select Balanced on dual-CCD X3D |
| `-resetgraphics` | Run alone to clear legacy graphics overrides from older releases |

### GeForce, Radeon and ASUS mainboard drivers

- **GeForce:** matches a WHQL Game Ready package to the card, Windows version
  and desktop/notebook class, verifies signatures and checks the active
  adapter. Use `-gpuonly` for driver-only or `-appsonly -nvidiaapp` to add the
  NVIDIA App separately.
- **Radeon:** checks AMD Software Adrenalin Edition separately from the signed
  display driver, prefers AMD's full WHQL package on RX 9070 XT with
  Auto-Detect fallback, and verifies chipset/GPU versions across restarts. Use
  `-noapps` for driver-only Radeon setup.
- **ASUS mainboards:** downloads only matching LAN, Wi-Fi, Bluetooth, audio and
  USB-C drivers from ASUS with SHA-256 verification and single-attempt PnPUtil
  recovery for generic USB Bluetooth Code 43. Other board makers get a direct
  support link.

Details: `windows/README.txt`; the full guide (`windows-setup-guide.txt`) is
written on the first run.

## Files the scripts create

Every download includes `VERSION.txt`. Keep it next to setup so help, previews
and diagnostic reports show the release. Both platforms save all files in their
own folders.

| Script | Files |
|---|---|
| Linux | `<distro>-setup-guide.txt`: selections, driver notes and `--check` report<br>`<distro>-setup.log`: private log (`0600`) of setup apply runs (redacted tail included in `--diagnostics`)<br>`<distro>-diagnostics-*.tar.gz`: optional local diagnostic archive<br>`<distro>-eac-args.txt`: EAC boot change record for `--undo-eac` (Fedora, Bazzite, Ubuntu)<br>`.installer-*` and `.aur-*` (CachyOS): temporary downloads and AUR caches removed after use |
| Windows | `windows-setup-guide.txt`: guide, BIOS checklist and `-check` report<br>`windows-diagnostics-*.zip`: optional local diagnostic archive<br>`windows-setup.log`: log across update restarts<br>`windows-setup-resume.json`: progress, checkpoints and restart recovery state<br>`backups\gaming-settings.json`: saved values for `-undotweaks`<br>`asus-drivers.txt`: verified ASUS package metadata cache<br>`downloads\`: temporary installers, cleaned up on exit |

## Checks

Every push checks the documented flags (`tests/flags.py`), runs mocked behavior
tests (`tests/linux.sh`, `tests/windows.ps1`, `tests/options.ps1`,
`tests/diagnostics.ps1`), runs `shellcheck` on all Linux scripts, parses
`windows-setup.ps1` in Windows PowerShell 5.1, and verifies LF/CRLF line
endings. The Release workflow verifies archive checksums and contents via
`tests/release.sh`, and the weekly **Vendor checks** workflow checks pinned
installer hashes, WinGet IDs and vendor catalogs.
