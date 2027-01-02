LINUX SETUP (FEDORA, ATOMIC, BAZZITE, CACHYOS, ARCH, UBUNTU, MINT, POP!_OS)

Supported distributions
  - Fedora 44/45+ Workstation / KDE (dnf and rpm)
  - Bazzite and Fedora Atomic: Silverblue / Kinoite (rpm-ostree + Flatpak/brew)
  - CachyOS, Arch Linux and EndeavourOS (pacman, paru/yay)
  - Ubuntu/Kubuntu (24.04+), Linux Mint (22+, Ubuntu-based) and Pop!_OS (24.04+)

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
  Browsers & Apps, and Development with plain-English descriptions and * group
  markers. Enter numbers or ranges (e.g. 2 5 or 14-18) to toggle items, then
  P preview, C check, D diagnostics, S save profile, R run, B back, or Q exit.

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
             --vscode --cursor --antigravity --claude --opencode --codex --agy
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
  / Atomic pre-installed Steam/Lutris on Bazzite; updates via ujust or
           rpm-ostree + Flatpak; installs desktop apps from Flathub and CLI
           dev tools via Homebrew (brew) without rpm-ostree layering.
  Arch     CachyOS, Arch Linux and EndeavourOS: keeps kernel and settings
  family   intact, checks [multilib] on Arch/EndeavourOS, verifies NVIDIA
           modules for every installed kernel or AMD/Intel Mesa, installs CPU
           microcode, gaming libs, Steam, Lutris, ProtonPlus, and uses repo
           packages first with paru/yay AUR (or Flathub fallback for VS Code).
  Ubuntu   Ubuntu/Kubuntu, Linux Mint 22+ and Pop!_OS 24.04+: enables universe,
  family   multiverse (Ubuntu) and i386 multiarch, uses Canonical pre-signed
           linux-modules-nvidia-* (or system76-driver-nvidia on Pop!_OS) or
           Mesa RADV/ANV, installs CPU microcode, native Steam/Lutris +
           ProtonPlus, avoids Snap browser stubs, and adds Flatpak + Flathub.

What setup intentionally leaves alone
  Network, firewall, memory, audio, Btrfs snapshots, GameMode/X3D configs and
  controller defaults are left untouched so the system stays clean.

Easy Anti-Cheat Linux v2 (opt-in, separate commands or Menu > E)
  bash linux-setup.sh --check --eac  (all distros: hardware, taint/MOK, TPM
                                      log, Steam EAC runtime, ujust/sbctl)
  bash linux-setup.sh --eac          (Fedora: grubby per-entry; Atomic:
                                      rpm-ostree kargs; CachyOS: eac-setup;
                                      Ubuntu/Mint: global or dedicated entry
                                      + 'Reboot into EAC v2' Start Menu app)
  bash linux-setup.sh --eac-boot     (one-shot cold reboot into dedicated EAC
                                      entry on CachyOS or Ubuntu/Mint)
  bash linux-setup.sh --undo-eac     (Fedora, Atomic, Ubuntu/Mint: verified
                                      rollback using <distro>-eac-args.txt)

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
