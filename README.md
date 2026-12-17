# PC setup scripts

Quick setup scripts for a fresh install. Each one checks what is already done
and only does what is missing, so it is safe to re-run.

| Folder | System | What it sets up |
|---|---|---|
| [`fedora/`](fedora/) | Fedora 44/45 KDE | NVIDIA + CUDA or AMD Mesa (ROCm with dev tools), codecs, dev tools, AI coding CLIs, gaming tools, system tuning, Btrfs snapshots |
| [`cachyos/`](cachyos/) | CachyOS KDE (Arch-based) | Checks what CachyOS already brings, then adds the rest: NVIDIA module for every kernel or AMD ROCm, dev tools (AUR via paru), AI coding CLIs, gaming apps, firewall, Btrfs snapshots in the boot menu |
| [`windows/`](windows/) | Windows 10/11 | Windows updates, NVIDIA/AMD GPU driver, AMD chipset driver, ASUS mainboard drivers, optional Armoury Crate, game runtimes, Steam, Battle.net, more launchers, tools, dev tools and gaming settings by flag |

## Download

Every version is on the [Releases](../../releases) page:

- `fedora-setup-vX.Y.Z.tar.gz`: unpack with `tar xzf`, then `bash fedora-setup.sh`
- `cachyos-setup-vX.Y.Z.tar.gz`: unpack with `tar xzf`, then `bash cachyos-setup.sh`
- `windows-setup-vX.Y.Z.zip`: unzip on the PC, then double-click `windows-setup.cmd`
- `SHA256SUMS.txt`: checksums of all archives

New release: `git tag v1.2.0 && git push origin v1.2.0`, or without git:
Actions > Release > Run workflow, enter the version. A GitHub Action
builds the archives and publishes the release.

## Fedora

Run as your normal user, not root (it asks for your sudo password).

```bash
bash fedora/fedora-setup.sh --check              # look only
bash fedora/fedora-setup.sh                      # set up
bash fedora/fedora-setup.sh --no-gaming --lact   # skip gaming, add LACT
```

| Flag | What it does |
|---|---|
| `--check` | Show what is installed and active, change nothing (no sudo needed) |
| `--guide` | Only write the guide (no sudo needed) |
| `--no-update` | Skip the full `dnf upgrade` at the start |
| `--no-dev` | Skip AMD ROCm and dev tools: compilers, Git, Python, Node.js, Rust, VS Code, Cursor, Claude Code, OpenCode, Codex CLI, Distrobox |
| `--no-gaming` | Skip gaming: 32-bit Mesa, Steam, GameMode, X3D helper, MangoHud, gamescope, Lutris, Heroic, ProtonUp-Qt, dlss-swapper (NVIDIA) and the shader cache setup |
| `--no-tuning` | Skip system tuning: sysctl, zram, audio fixes, firewall, monthly Btrfs check |
| `--no-snapshots` | Skip snapper and the snapshot before every dnf transaction |
| `--sunshine` | Also install Sunshine (stream games to Moonlight) |
| `--lact` | Also install LACT (GPU fan curves, power limit, clocks) |

Everything is on by default except `--sunshine` and `--lact`. The script finds
the graphics card itself (NVIDIA wins over a Ryzen iGPU) and only sets up the
x3d-mode helper for gaming on a two-CCD Ryzen X3D. On an RX 9070 XT, the
report checks the card's own amdgpu binding. The guide includes a Steam launch
option for games that pick the integrated GPU. Details:
`fedora/README.txt`; the full guide is `fedora/fedora-setup-guide.txt`.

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
| `--check` | Show what is installed and active, change nothing (no sudo needed) |
| `--guide` | Only write the guide (no sudo needed) |
| `--no-update` | Skip the full `pacman -Syu` at the start |
| `--no-dev` | Skip dev tools: compilers, Git, GitHub CLI, Python with uv, Node.js, Rust, VS Code, Cursor, Claude Code, OpenCode, Codex CLI, Distrobox |
| `--no-gaming` | Skip gaming: Steam, Proton-CachyOS, GameMode, MangoHud, gamescope, Lutris, GOverlay, Heroic, ProtonUp-Qt, Protontricks, GPU Screen Recorder, dlss-swapper (NVIDIA) and the shader cache setup |
| `--no-tuning` | Skip system tuning: BBR, audio fixes, firewall, monthly Btrfs check, pacman downloads and cache cleanup |
| `--no-snapshots` | Skip snapper, snap-pac and the boot menu snapshots |
| `--sunshine` | Also install Sunshine (stream games to Moonlight) |
| `--lact` | Also install LACT (GPU fan curves, power limit, clocks) |

What is different from Fedora:

- **CachyOS does a lot already.** Its kernel, zram, sysctl and I/O settings
  (`cachyos-settings`) stay as they are; `--check` shows them as `INFO`. The
  script only adds what's missing.
- **Packages:** from CachyOS's repos first. VS Code and Cursor come from the
  AUR through paru if the repos lack them; Heroic, ProtonUp-Qt, Protontricks and
  GPU Screen Recorder from Flathub. A package no repo has is reported and
  skipped instead of stopping the run.
- **NVIDIA:** every installed kernel (for example `linux-cachyos` and
  `linux-cachyos-lts`) gets its module, so the second kernel in the boot menu
  doesn't end at a black screen. No Secure Boot key is needed.
- **Snapshots:** before *and* after every pacman run, and they show up in the
  Limine or GRUB boot menu, so a broken update can be booted around.
- **Firewall:** ufw, with KDE Connect, mDNS and Steam's local ports open.

Details: `cachyos/README.txt`; the full guide (`cachyos-setup-guide.txt`) is
written on the first run.

## Windows

Copy the `windows` folder to the PC and double-click `windows-setup.cmd`, or run
it from a terminal in that folder with flags:

```bat
windows-setup.cmd -check              :: look only
windows-setup.cmd                     :: set up
windows-setup.cmd -gaming -tuning     :: plus more launchers and tuning tools
windows-setup.cmd -tweaks -armoury    :: gaming settings and Armoury Crate
```

| Flag | What it does |
|---|---|
| `-check` | Show what is installed, what has a newer version, change nothing (no admin needed) |
| `-guide` | Only write the guide (no admin needed) |
| `-noupdate` | Skip Windows Update |
| `-nodrivers` | Skip all driver steps, including Windows Update drivers |
| `-noapps` | Skip app groups and Armoury Crate |
| `-tweaks` | Also apply the gaming settings (Game Mode, GPU scheduling, mouse acceleration off, Fast Startup off, ...). Off by default; `-check` shows them either way |
| `-gaming` | Also install Epic Games, EA app, Ubisoft Connect, GOG Galaxy |
| `-tuning` | Also install MSI Afterburner + RivaTuner, HWiNFO, CPU-Z, GPU-Z |
| `-riot` | Also install Valorant, League of Legends |
| `-other` | Also install Display Driver Uninstaller, OBS Studio |
| `-dev` | Also install Git, GitHub CLI, VS Code, Cursor, PowerShell 7, Python, Node.js, Rust with the C++ Build Tools, CMake, Ninja, ripgrep, fd, jq, Claude Code, OpenCode, Codex CLI |
| `-all` | All app groups above. Gaming settings and Armoury Crate stay opt-in |
| `-armoury` | Run the interactive ASUS Armoury Crate installer through WinGet |

The default run includes Windows updates, GPU and chipset drivers, ASUS mainboard
drivers, game runtimes, 7-Zip, Steam, Battle.net. The script compares each
driver and app with the newest version: `-check` marks newer ones as `UPDATE`,
and a normal run installs only what is missing or outdated. On dual-CCD Ryzen
X3D systems, check the optimizer service and Xbox Game Bar rows after reboot.
The report also shows Samsung 990 PRO firmware revisions.
`-dev` is roughly the Windows side of the Fedora dev setup; WSL is left out on
purpose (see the guide). Details: `windows/README.txt`; the full guide
(`windows-setup-guide.txt`) is written on the first run.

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
- **How:** silently, with ASUS's own install command from the package.
- **Left out:** chipset (installed from AMD directly, which is newer), the GPU
  driver for the CPU's built-in graphics, BIOS, RAID, and utilities such as
  Armoury Crate. Use `-armoury` to install it separately.
- **Check:** `-check` compares the driver each matching device runs with the
  package version (`OK` / `UPDATE` / `MISSING`), using the hardware ids in the
  ASUS list, so nothing is downloaded. Packages ASUS lists without hardware ids
  show as `check` until a setup run has opened them once; those are recorded in
  `asus-drivers.txt` next to the script. Delete a line there to look at a
  package again.
- **First run:** downloads about 300 MB once. Each package is deleted after it's
  handled.

Other board makers (MSI, Gigabyte, ASRock) have no public driver list, so the
script links to the board's support page instead.

## Files the scripts create

Each script writes its own files only into its own folder:

| Script | Files |
|---|---|
| Fedora | `fedora-setup-guide.txt`: the guide with per-game GPU selection on Navi 48 and the `--check` report |
| CachyOS | `cachyos-setup-guide.txt`: the guide, with the `--check` report at the end |
| Windows | `windows-setup-guide.txt`: the guide, with the `-check` report at the end<br>`windows-setup.log`: everything the last run printed<br>`asus-drivers.txt`: ASUS packages without hardware ids already handled<br>`downloads\`: only this run's temporary subfolder is removed |

Outside their folders they only change what they are meant to set up: system
settings, installed apps and drivers. The CachyOS script also removes the build
files paru (or yay) keeps in `~/.cache` after each AUR install, when the run
created them.

The Windows script needs about 3 GB free in its folder during a run (the NVIDIA
driver package is unpacked there). If you run it from a USB stick, those
downloads go to the stick.
The guides are refreshed at the end of every run, or on demand with `--guide`
(Fedora, CachyOS) and `-guide` (Windows).

## Checks

Every push runs the Lint workflow: `shellcheck` on the Linux scripts, a parse
of the Windows script in Windows PowerShell 5.1 (the version it runs in), and
the line endings each system needs (LF for the
`.sh` files, CRLF for the Windows files). A release only builds what passes.
