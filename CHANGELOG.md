# PC setup scripts

## v2.2.0

### Modular Windows architecture and app upgrade mode

- **Modular Windows codebase:** split `windows/windows-setup.ps1` into a lean
  orchestrator plus six Windows PowerShell 5.1 modules under `windows/lib/`
  (`options.ps1`, `catalog.ps1`, `hardware.ps1`, `updates.ps1`, `report.ps1`,
  `install.ps1`), packaged inside `windows-setup-vX.Y.Z.zip`.
- **Windows `-upgrade` mode:** added `-upgrade` (and Main Menu `U Update apps`)
  to upgrade already-installed apps without installing missing apps or running
  Windows Update/drivers.
- **Interactive run confirmation:** pressing **R (Run)** inside the interactive
  selection menu on both Linux and Windows now shows a short summary and asks
  for confirmation (`Proceed with setup? [y/N]`) before starting setup.
  Explicit CLI runs remain non-interactive.

### Expanded Linux distribution support

- **Arch Linux and EndeavourOS:** share the Arch/pacman backend with CachyOS,
  checking `[multilib]` for 32-bit gaming, detecting `systemd-boot`, falling
  back to Flathub for VS Code when no AUR helper is installed, and reporting
  Arch Secure Boot EAC prerequisites cleanly without modifying boot entries.
- **Linux Mint (22+, Ubuntu-based) and Pop!_OS (24.04+):** share the APT
  backend with Ubuntu/Kubuntu, keeping Mint and Pop!_OS's native Flatpak
  stores intact, supporting `system76-driver-nvidia` on Pop!_OS, declining
  GRUB EAC edits on `kernelstub`-based Pop!_OS, and cleanly rejecting
  Debian-based LMDE.
- **Fedora Silverblue and Fedora Kinoite (Fedora Atomic):** share the
  immutable `rpm-ostree` / Flathub / Homebrew backend with Bazzite, updating
  via `rpm-ostree upgrade` + `flatpak update`, installing desktop/gaming apps
  from Flathub, and supporting `rpm-ostree kargs` EAC v2 setup and rollback.

### Upgrading

- Extract v2.2.0 into a fresh folder, keeping `lib/` next to
  `windows-setup.ps1` (Windows) and `lib/` + `distros/` next to
  `linux-setup.sh` (Linux). Existing v2.x JSON profiles work unchanged.

## v2.1.0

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
  all NVMe/SSD drives (no longer limited to Samsung 990 PRO) and summarizes
  active AMD and Intel GPUs alongside NVIDIA; `-check` verifies signed Intel
  display drivers; AMD chipset lookup now covers AM4 boards (`B550`, `X570`,
  `B450`, etc.) in addition to AM5, and AMD GPU role detection covers RX 7000
  and Radeon 780M/890M iGPUs.

### Menu, EAC discoverability and Linux logging

- **Linux EAC v2 menu:** added `E Anti-Cheat (EAC v2)` to the Linux Main Menu
  with Check readiness, Enable EAC v2 and Undo EAC v2 actions.
- **Linux persistent setup log:** setup apply runs now append to a private
  `<distro>-setup.log` (`0600`, rotated above 5 MiB) in the setup folder;
  `--diagnostics` includes a redacted tail (`setup-log.txt`) when present.
- **Menu polish across both platforms:** `9 Resume` now returns cleanly to the
  menu with a clear message when no resume state or `my-pc.json` exists;
  invalid menu inputs re-prompt instead of exiting; Windows `4 Drivers only`
  accepts numbered choices (`1`-`5`) as well as flag names.

### Upgrading

- Extract v2.1.0 into a fresh folder. Existing v2.0.0 JSON profiles work
  unchanged on both Linux and Windows.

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
