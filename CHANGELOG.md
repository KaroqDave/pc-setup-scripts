# PC setup scripts

## v2.3.0

### Interactive menu UX overhaul (Linux and Windows)

- **Grouped Main Menu with first-run orientation:** reorganized both Linux and
  Windows main menus into **Setup**, **Tools & Checks**, and **Profiles &
  Recovery** sections with a clear header banner, formatted hardware summary
  (including clean total RAM on Windows), and a "New here?" prompt explaining
  where to start and confirming nothing changes until `R`.
- **Numbered profile and driver pickers:** choosing **2 Choose profile** now
  shows a numbered list (`1`-`5`) with plain-English descriptions of each
  profile (still accepting typed names like `workstation` or `gaming`). Windows
  **4 Drivers only** and Linux **E Anti-Cheat (EAC v2)** now show structured
  submenus with clear per-item descriptions and distro-specific context.
- **2-column labeled Selection Screen with range toggles:** replaced the raw
  3-column flag wall with a clean 2-column layout (fitting 80-column terminals)
  showing plain-English descriptions beside every key, `*` markers on group
  toggles, live selected-app count, TTY-aware color highlighting (green checked,
  yellow groups, cyan headings), comma and range toggle support (e.g. `2 5` or
  `14-18`), and interactive Enter-pauses after Preview, Check, Diagnostics and
  Save so output never scrolls away before you can read it.

### Google Antigravity App and CLI (`agy`) install options

- **Linux (`--antigravity`, `--agy`, `--no-antigravity`, `--no-agy`):**
  - Included in `--dev` and `--ai-tools`, and individually toggleable in the
    Development menu or via CLI flags.
  - **Antigravity App (`--antigravity`):** configures Google's official
    `antigravity-app-debian` APT repository and installs `antigravity-app` on
    Ubuntu, Kubuntu, Linux Mint and Pop!_OS; installs `antigravity` from AUR
    via `paru`/`yay` on CachyOS, Arch and EndeavourOS; detects installed
    binaries or `Antigravity*.AppImage` in `~/Applications` / `~/.local/bin`
    and guides Fedora, Bazzite and Fedora Atomic users to Google's official
    auto-updating Linux AppImage at `https://antigravity.google/download`.
  - **Antigravity CLI (`--agy`):** installs `agy` across all supported Linux
    distributions using Google's official bootstrapper
    (`https://antigravity.google/cli/install.sh`) verified against its pinned
    SHA-256 hash.
- **Windows (`-antigravity`, `-agy`, `-noantigravity`, `-noagy`):**
  - Included in `-dev` and `-aitools`, and individually toggleable in the
    Development menu or via CLI flags.
  - Installs **Antigravity** (`Google.Antigravity`) and **Antigravity CLI**
    (`Google.AntigravityCLI`) via WinGet, marked self-updating so WinGet does
    not report false update loops.

### Upgrading

- Extract v2.3.0 into a fresh folder. Existing v2.x saved profiles and EAC
  rollback records remain compatible.

## v2.2.8

### Start Menu launcher for dedicated Ubuntu / Kubuntu / Linux Mint EAC boot

- **One-click Start Menu shortcut ("Reboot into EAC v2"):** when choosing
  **2 Dedicated EAC entry** during `bash linux-setup.sh --eac` on Ubuntu,
  Kubuntu or Linux Mint, setup now installs a desktop application entry
  (`/usr/local/share/applications/pc-setup-eac-boot.desktop`) and a root-owned
  helper (`/usr/local/sbin/pc-setup-eac-boot`) invoked via `pkexec`.
- Clicking **Reboot into EAC v2** in KDE Plasma Application Launcher, GNOME
  App Grid or Cinnamon/MATE/XFCE Start Menu prompts once via polkit, queues
  `grub-reboot pc-setup-eac` and runs `systemctl reboot` for a clean cold
  UEFI/TPM measured boot into the EAC v2 entry (returning automatically to your
  normal boot on the next restart).
- **Verified rollback:** both `/usr/local/share/applications/pc-setup-eac-boot.desktop`
  and `/usr/local/sbin/pc-setup-eac-boot` are SHA-256 recorded in
  `<distro>-eac-args.txt`, verified by `--check --eac`, and automatically
  removed by `--undo-eac` alongside the GRUB entry files.

### Upgrading

- Extract v2.2.8 into a fresh folder. Existing v2.x profiles and EAC rollback
  records remain compatible.

## v2.2.7

### Deep EAC Linux v2 attestation, Ubuntu/Mint entry choice and `--eac-boot`

- **Deeper `--check --eac` diagnostics across all Linux distros:**
  - Audits out-of-tree kernel module taint (`taint & 4096`) listing offending
    modules from `/sys/module/*/taint`, checks enrolled local `akmods`/DKMS MOK
    keys, and flags locally signed NVIDIA `akmods` modules on Fedora and Fedora
    Atomic instead of silently passing.
  - Verifies the TPM 2.0 measured boot event log
    (`/sys/kernel/security/tpm0/binary_bios_measurements`) when readable and
    checks for the Steam Proton EasyAntiCheat Runtime (AppID `1826330`) in
    native and Flatpak Steam libraries.
- **Ubuntu, Kubuntu and Linux Mint EAC boot mode choice + `--eac-boot`:**
  - `--eac` now lets you choose **1 Global (default)** (standard GRUB drop-in,
    no extra boot entry) or **2 Dedicated `[EAC v2]` GRUB boot entry**
    (`/etc/grub.d/42_pc_setup_eac` + `/etc/default/grub.d/90-pc-setup-eac-saved.cfg`),
    with `CONFIG_BPF_LSM=y` verification before adding `bpf` to `lsm=` and
    SHA-256-verified `--undo-eac` rollback for both modes.
  - Added `--eac-boot` and **Menu > E > 3 (Reboot into EAC)** for a clean
    one-shot cold reboot into a dedicated EAC boot entry (`sudo eac-setup boot`
    on CachyOS / Arch+CachyOS repos, or `sudo grub-reboot pc-setup-eac` +
    `systemctl reboot` on Ubuntu/Mint dedicated entry mode) so UEFI Secure Boot
    and TPM 2.0 measured boot checks stay intact.
- **Fedora kernel-update top-up:** re-running `--eac` after a Fedora kernel
  update now validates existing `fedora-eac-args.txt` records and appends EAC
  args to newly installed kernel entries without requiring a full `--undo-eac`
  first.
- **Bazzite / Fedora Atomic staged kargs:** `--check --eac` now inspects
  `rpm-ostree kargs` and marks already-staged parameters as `REBOOT` instead of
  `MISSING`.
- **Arch / EndeavourOS & Pop!_OS EAC improvements:** Arch and EndeavourOS
  automatically detect CachyOS repositories (`eac-setup` / `linux-cachyos-eac`)
  when configured, and report `sbctl status` when installed; Pop!_OS
  `--check --eac` inspects `systemd-boot` (`kernelstub`) and System76 kernel
  status instead of running Ubuntu-only checks.

### Upgrading

- Extract v2.2.7 into a fresh folder, keeping `lib/` + `distros/` next to
  `linux-setup.sh` (Linux) and `lib/` next to `windows-setup.ps1` (Windows).
  Existing v2.x JSON profiles and global `ubuntu-eac-args.txt` records remain
  compatible.

## v2.2.1

### Hardware generalization and `--health` parity

- **Linux discrete AMD GPU detection:** generalized beyond `0x7550` (Navi 48)
  to detect discrete Radeon RX/PRO cards via PCI metadata, `lspci` and sysfs
  VRAM alongside AMD or Intel iGPUs, skipping `vfio-pci`-bound devices across
  all GPU vendors.
- **Linux `--health` for AMD and Intel:** added `amd_runtime` (`amdgpu` module,
  PCI binding, VRAM/temperature telemetry, RADV ICD) and `intel_runtime`
  (`xe`/`i915` module, PCI binding, temperature, Intel Vulkan ICD) alongside
  `nvidia_runtime`, plus a dual-boot RTC check via `timedatectl`.
- **Windows hardware checks:** `-health` now reports health and temperature for
  all physical NVMe/SSD drives (no longer limited to Samsung 990 PRO) and
  summarizes active AMD and Intel GPUs alongside NVIDIA; `-check` verifies
  signed Intel display drivers; AMD chipset lookup covers AM4 boards (`X570`,
  `B550`, `A520`, `X470`, `B450`, etc.) in addition to AM5, and AMD GPU role
  detection covers RX 7000 and Radeon 780M/890M iGPUs.

### Expanded Linux distribution support

- **Arch Linux and EndeavourOS:** share the Arch/pacman backend with CachyOS,
  checking `[multilib]` for 32-bit gaming, detecting `systemd-boot`, falling
  back to Flathub for VS Code when no AUR helper is installed, reporting Arch
  Secure Boot EAC prerequisites cleanly without modifying boot entries, and
  tailoring guide and NVIDIA messages per distro.
- **Linux Mint (22+, Ubuntu-based) and Pop!_OS (24.04+):** share the APT
  backend with Ubuntu/Kubuntu, keeping Mint and Pop!_OS's native Flatpak
  stores intact, detecting HWE kernel flavors directly from installed packages
  on Mint, supporting `system76-driver-nvidia` and `kernelstub` EAC guardrails
  on Pop!_OS, and cleanly rejecting Debian-based LMDE.
- **Fedora Silverblue and Fedora Kinoite (Fedora Atomic):** share the
  immutable `rpm-ostree` / Flathub / Homebrew backend with Bazzite, updating
  via `rpm-ostree upgrade` + `flatpak update`, installing desktop and gaming
  apps from Flathub, supporting `rpm-ostree kargs` EAC v2 setup and rollback,
  and generating Silverblue/Kinoite-specific setup guides.

### Modular Windows architecture, `-upgrade` mode and menu parity

- **Modular Windows codebase:** split `windows/windows-setup.ps1` into a lean
  orchestrator plus six Windows PowerShell 5.1 modules under `windows/lib/`
  (`options.ps1`, `catalog.ps1`, `hardware.ps1`, `updates.ps1`, `report.ps1`,
  `install.ps1`), packaged with CRLF line endings inside
  `windows-setup-vX.Y.Z.zip`.
- **Windows `-upgrade` mode:** added `-upgrade` (and Main Menu `U Update apps`)
  to upgrade already-installed selected apps without installing missing apps or
  running Windows Update/drivers.
- **Linux EAC v2 menu and persistent setup log:** added `E Anti-Cheat (EAC v2)`
  to the Linux Main Menu (Check readiness / Enable / Undo), and added private
  local logging (`<distro>-setup.log`, mode `0600`, rotated above 5 MiB, with
  `INT`/`TERM` FIFO cleanup) for apply runs plus a redacted `setup-log.txt`
  tail in `--diagnostics`.
- **Interactive run confirmation and menu polish:** pressing **R (Run)** inside
  the selection menu on both Linux and Windows shows a short summary and asks
  for confirmation (`Proceed with setup? [y/N]`) before starting setup
  (explicit CLI flags stay non-interactive); `9 Resume` handles missing state
  gracefully; invalid inputs re-prompt instead of exiting; Windows `4 Drivers
  only` accepts numbered choices (`1`-`5`) as well as flag names.

### Upgrading

- Extract v2.2.1 into a fresh folder, keeping `lib/` next to
  `windows-setup.ps1` (Windows) and `lib/` + `distros/` next to
  `linux-setup.sh` (Linux). Existing v2.0.0 JSON profiles work unchanged.

## v2.0.0

### Unified Linux and Windows experience

- Both platforms now open the same interactive menu by default when run with
  no arguments. Explicit CLI flags continue to bypass the menu.
- Menu selections are organized into matching categories (`System & Drivers /
  Extras`, `Gaming`, `Browsers & Apps`, `Hardware & Tuning` on Windows, and
  `Development`) with consistent profile names (`minimal`, `gaming`,
  `developer`, `workstation`, `custom`).
- `--gaming` / `-gaming` is now a lean, universal gaming stack:
  - **Windows:** installs only the required game runtimes (Visual C++, DirectX
    legacy, .NET 10 Desktop Runtime) and Steam. Battle.net, Epic, EA, Ubisoft,
    GOG and 7-Zip remain optional toggles. Replaced `-nobase` with `-nogaming`
    and added `-nodev`.
  - **Linux:** installs the needed GPU 32-bit/Vulkan gaming dependencies for
    NVIDIA, AMD or Intel, plus Steam, Lutris and ProtonPlus — skipping
    components already pre-installed on gaming distros. Added `--discord`,
    `--obs` and `--vlc` for cross-platform app parity.

### Unified Linux script, Ubuntu/Kubuntu and Bazzite

- Replaced separate Linux scripts with one modular `linux/linux-setup.sh`
  (`lib/common.sh` + `distros/`) that auto-detects **Fedora 44/45+**,
  **Bazzite**, **CachyOS**, and **Ubuntu/Kubuntu (24.04 LTS, 26.04 LTS,
  26.10+)**.
- **Bazzite:** skips image-managed GPU drivers, 32-bit gaming libs, codecs and
  pre-installed gaming apps; updates via `ujust update` (or `rpm-ostree
  upgrade` + `flatpak update`); installs missing desktop apps from Flathub and
  CLI dev tools via Homebrew (`brew`) without `rpm-ostree` layering.
- **Ubuntu and Kubuntu:** enables `universe`, `multiverse` and `i386`
  multiarch, installs desktop NVIDIA open drivers with Canonical pre-signed
  `linux-modules-nvidia-*` packages (avoiding local DKMS/MOK where supported),
  avoids Canonical's Snap browser stubs via Mozilla's official APT repo or
  Flathub, and configures Flatpak + Flathub + KDE Discover / GNOME Software
  integration with `--flatpak`.
- Removed unneeded Linux system tweaks and gaming extras (`--x3d`,
  `--undo-x3d`, `--snapshots`, `--lan`, `--no-tuning`, `--sunshine`, `--lact`,
  `--containers`, GameMode, MangoHud, gamescope, GOverlay, Heroic, ProtonUp-Qt,
  Protontricks, GPU Screen Recorder and `dlss-swapper`).

### EAC Linux v2 and GPU/Flatpak hardening

- **CachyOS:** `--eac` verifies UEFI/TPM 2.0/IOMMU, installs
  `linux-cachyos-eac` (+ prebuilt NVIDIA EAC module on NVIDIA) and runs
  CachyOS's official `eac-setup`.
- **Bazzite:** `--check --eac` integrates `ujust check-anticheat`; `--eac` and
  `--undo-eac` apply and roll back verified `rpm-ostree kargs` using
  `bazzite-eac-args.txt`.
- **Ubuntu/Kubuntu:** `--eac` verifies official signed Ubuntu kernel and
  switches NVIDIA DKMS installs to Canonical pre-signed
  `linux-modules-nvidia-*` modules before writing a guard-railed GRUB drop-in
  (`/etc/default/grub.d/90-pc-setup-eac.cfg`, preserving AppArmor and adding
  `bpf` to `lsm=` if needed) with SHA-256 verified `--undo-eac` rollback.
- **Fedora:** retains verified per-entry `grubby` EAC v2 setup and rollback.
- Hardened NVIDIA, AMD and Intel stacks across Linux: 64/32-bit Vulkan loaders
  for Steam and Lutris, Intel CPU microcode (`intel-ucode` / `intel-microcode`)
  and Intel VA-API checks, NVIDIA suspend/hibernate/resume services, and fixed
  system-vs-user Flathub remote checks in `flathub_ready()`.
- Updated Windows diagnostics `SetupAPI-display` collection to include NVIDIA
  and Intel display install logs alongside AMD.

### Upgrading

- Extract the v2.0.0 download into a fresh folder. On Linux, replace old
  `fedora/` or `cachyos/` copies with the unified `linux/` archive (keeping
  `lib/` and `distros/` beside `linux-setup.sh`).
- Saved v1.x profiles that reference removed flags (`--x3d`, `--no-heroic`,
  `-nobase`, etc.) should be recreated or edited before running. Keep any old
  rollback files (`*-x3d-files.txt`, `fedora-eac-args.txt`,
  `backups\gaming-settings.json`) with the script version that created them.

## v1.9.1

### Windows

- Removing the last app from a saved apps-only plan now stops setup.
  Previously this could select Steam, Battle.net, 7-Zip and the runtimes.
  You can still use `-appsonly` alone for the base apps.
- Enabling gaming tweaks in the menu or with `-tweaks` now overrides an
  older profile's disabled setting. Tweaks remain off by default.

### Fedora and CachyOS

- Rust checks now verify the default toolchain and its components.
  Setup adds missing components to that toolchain and selects stable
  if no default is configured. Project overrides stay independent.
- The Apps menu stays open when you try to run an empty selection.
  Malformed JSON and duplicate filenames now produce short messages.
  Exports that exceed the profile size limit stop before writing a file.

### Upgrading

- Extract the new download into a separate folder. Copy your saved
  profiles for the same platform and preview them before running.
  Finish pending Windows installs in their original folder and keep
  rollback records with the scripts that created them.

## v1.9.0

### Manage saved profiles

- Press **M** on the main menu to choose a saved profile by number.
  Use **E** to edit, **R** to rename or **D** to delete. Save edits under
  a new name with **S**. Deleting a profile requires its filename.
- Windows now shows the groups included by **all** and lets you uncheck
  them. Apps-only setup rejects groups with every app excluded.
- Choose 22 additional Windows tools and games individually. Try
  `-preview -appsonly -python -git -nodejs -codex` or
  `-preview -profile developer -nobuildtools -noclaude`.

### Preview and verify

- Preview shows the planned work and estimated space for a fresh install.
  The guide includes tips for selected apps and hardware. Outstanding
  checks, reboot reminders and suggested fixes appear under **Next steps**.
- Fedora and CachyOS now check both NVIDIA graphics runtimes for
  selected Flatpak games in apps-only mode.
- Diagnostics include effective choices and filter more private details.
  Review the archive before sharing it.

### Upgrading

- Extract the new download into its own folder. Copy your saved v1.8.0
  profiles for the same platform and preview them before running.
  Finish pending Windows installs in their original folder. Keep rollback
  records with the scripts that created them.
- Release checks now validate the changelog and exact version metadata.

## v1.8.0

### Customize a profile

- **Fedora and CachyOS** show the apps included in each profile. Enter
  several numbers to change them together. Reopen a saved setup to edit
  the same choices. Use **B** to return to the profile list.
- Choose VS Code, Cursor, Claude Code, OpenCode, Codex CLI, Firefox and
  Chromium separately. Keep the gaming tools without either launcher.
  Try `--preview --profile gaming --no-heroic --firefox`.
- **Windows** shows inherited app choices. Unchecking Cursor in a developer
  profile keeps the other development tools. The Apps menu starts empty
  and asks for a selection before running.
- Linux only adds Steam sharing rules when both Steam and LAN sharing
  are selected. Diagnostic reports mask subnet addresses.

### Check the plan and collect diagnostics

- Press **P** to preview, **C** to check installed items, **D** to collect
  diagnostics or **S** to save. These actions leave installation to **R**.
- Run `--version` on Linux or `-version` on Windows to identify the download.
  Keep the included `VERSION.txt` next to the scripts.
- Diagnostics include the setup version, selected profile and options.
  The Linux report checks the selected apps. Review the local archive for
  personal information before sharing it.

### Upgrading

Extract the new archive into its own folder. Existing profile files work
with this version. Finish any pending Windows setup from its original
folder before switching. Keep rollback files with the scripts that made
them.

## v1.7.3

- Windows honors app exclusions after export and restart. Driver-only checks
  flag hardware they cannot verify.
- Steam checks include 32-bit graphics dependencies in Linux apps-only mode.
- Releases verify the extracted archives and checksums before publishing.

## v1.7.2

- Fedora and CachyOS load saved `--x3d` selections.
