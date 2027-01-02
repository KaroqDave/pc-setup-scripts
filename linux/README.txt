LINUX SETUP (FEDORA, BAZZITE, CACHYOS, UBUNTU AND KUBUNTU)

Supported distributions
  - Fedora 44/45+ (dnf and rpm)
  - Bazzite (Fedora Atomic / Universal Blue immutable image)
  - CachyOS (Arch-based, pacman and paru)
  - Ubuntu and Kubuntu 24.04 LTS, 26.04 LTS, 26.10 and newer (apt and dpkg)

Keep lib/ and distros/ next to linux-setup.sh in the same folder. The script
detects the running distribution from /etc/os-release and loads the matching
backend automatically.

Getting started
  1. Run as your normal user, not root (it asks for sudo when needed):
       bash linux-setup.sh
     Running with no arguments opens the interactive menu (same as --menu).
     Explicit flags skip the menu.
  2. Reboot when prompted. On Fedora or Ubuntu with an NVIDIA card and
     Secure Boot on, a new locally signed module shows a blue MOK screen on
     the first reboot: Enroll MOK > Continue > Yes > enter your password.
  3. Check again with bash linux-setup.sh --check and your setup flags.

Profiles and menu
  The interactive menu uses the same layout and profiles as Windows setup:
    1 Recommended gaming   2 Choose profile   3 Customize   4 Drivers only
    5 Apps only            6 Check            7 Diagnostics 8 Guide
    9 Resume               E Anti-Cheat       M Profiles    H Health
    Q Exit
  Inside the selection screen, items are grouped into System & Extras, Gaming,
  Browsers & Apps, and Development. Enter space-separated numbers to toggle
  items or groups. Press P to preview, C to check, D for diagnostics, S to
  save a JSON profile, R to run, B to go back, or Q to exit.

  Profiles:
    --profile minimal      System updates and GPU/CPU drivers only
    --profile gaming       Minimal + codecs + universal gaming stack
                           (GPU 32-bit/Vulkan deps + Steam, Lutris, ProtonPlus)
    --profile developer    Minimal + codecs + dev tools and editors
    --profile workstation  Gaming and developer combined
    --profile custom       Load my-pc.json from this folder

  Without a profile, individual flags start from minimal:
    Gaming:  --gaming --steam --lutris --protonplus
    Apps:    --browsers --firefox --chromium --discord --obs --vlc
    Dev:     --dev --dev-core --python --node --rust --editors --ai-tools
             --vscode --cursor --claude --opencode --codex
    Extras:  --flatpak --rocm
  Use --no- before any app or group name to exclude it from a profile/group:
    bash linux-setup.sh --preview --profile developer --no-cursor
    bash linux-setup.sh --preview --profile gaming --firefox --flatpak
  --drivers-only skips upgrades and apps. --apps-only installs only selected
  apps and dependencies (including 32-bit gaming libs when needed).
  --export-config my-pc.json saves options only; reload with --config or
  --profile custom.

What each distribution backend sets up
  Fedora   RPM Fusion, NVIDIA akmods + CUDA (with MOK signing key when Secure
           Boot is on) or AMD/Intel Mesa + full-codec VA-API, 32-bit gaming
           libs, Steam, Lutris, ProtonPlus, optional Flatpak and grubby EAC v2.
  Bazzite  Immutable image: skips GPU drivers, 32-bit gaming libs, codecs and
           pre-installed Steam/Lutris/ProtonPlus; updates via ujust/rpm-ostree
           + Flatpak; installs missing apps from Flathub and CLI dev tools via
           Homebrew (brew) without rpm-ostree layering.
  CachyOS  Keeps CachyOS kernel, zram and settings intact. Verifies NVIDIA
           modules for every installed kernel or AMD/Intel Mesa, adds amd-ucode,
           checks/installs missing 32-bit gaming libs, Steam, Lutris and
           ProtonPlus, and uses CachyOS repos first with AUR fallback via paru.
  Ubuntu   Enables universe, multiverse and i386 multiarch (for gaming), uses
           Canonical pre-signed linux-modules-nvidia-* packages with desktop
           open drivers for NVIDIA (avoiding local DKMS/MOK where supported) or
           Mesa RADV/ANV for AMD/Intel, installs CPU microcode, native
           Steam/Lutris + ProtonPlus, official APT repos for VS Code, Cursor
           and Mozilla Firefox (avoiding Snap browser stubs), and --flatpak
           adds Flatpak + Flathub + Discover/GNOME Software integration.

What setup intentionally leaves alone
  Network, firewall, memory, audio, Btrfs snapshots, GameMode/X3D configs and
  controller defaults are left untouched so the system stays clean.

Easy Anti-Cheat Linux v2 (opt-in, separate commands)
  bash linux-setup.sh --check --eac  (all distros; runs ujust check-anticheat
                                      on Bazzite and checks eac-setup/kernel
                                      on CachyOS)
  bash linux-setup.sh --eac          (Fedora: grubby per-entry; Bazzite:
                                      rpm-ostree kargs; CachyOS: eac-setup +
                                      linux-cachyos-eac; Ubuntu: GRUB drop-in)
  bash linux-setup.sh --undo-eac     (Fedora, Bazzite, Ubuntu: verified rollback
                                      using <distro>-eac-args.txt)

Verification, health and diagnostics
  --check        Inspect system against your selections without changes
  --health       Hardware overview + NVIDIA/AMD/Intel GPU runtime and RTC check
  --diagnostics  Save a local <distro>-diagnostics-*.tar.gz archive (no sudo)
  --guide        Write <distro>-setup-guide.txt without making system changes

Files the script writes, all in this folder:
  <distro>-setup-guide.txt       guide and current --check report
  <distro>-setup.log             private log (mode 600) of setup apply runs
  <distro>-diagnostics-*.tar.gz  optional local report from --diagnostics
  <distro>-eac-args.txt          EAC boot arg record for --undo-eac (Fedora,
                                 Bazzite, Ubuntu)
  .installer-* / .aur-*          temporary caches, removed after use
