LINUX SETUP (FEDORA, CACHYOS, UBUNTU AND KUBUNTU)

Supported distributions
  - Fedora 44/45+ (dnf and rpm)
  - CachyOS (Arch-based, pacman and paru)
  - Ubuntu and Kubuntu 24.04 LTS, 26.04 LTS, 26.10 and newer (apt and dpkg)

 Keep lib/ and distros/ next to linux-setup.sh in the same folder. The script
 detects the running distribution from /etc/os-release and loads the matching
 backend automatically.

Profiles and maintenance
  Choose M on the main menu to manage saved profiles. Pick a number,
  then E to edit, R to rename or D to delete. Confirm deletion by typing
  the filename. Save edits under a new name with S.
  Preview shows the plan and estimates free space for a fresh install.
  Check the guide for selected apps and review Next steps after setup.
  Add system and home estimates if both directories share a drive.
  Apps-only checks verify GL and GL32 for selected NVIDIA Flatpak games.
  Use --version to identify the release. Keep VERSION.txt with setup.
  In --menu, [x] marks included apps. Enter one or more numbers to toggle.
  P previews, C checks, D collects diagnostics, S saves and B goes back.
  --profile minimal selects updates and drivers. Gaming adds codecs and
  gaming tools. Developer adds codecs and dev tools to minimal. Workstation
  combines both. Add --rocm for AMD compute with any of these profiles.
  Add --flatpak to configure Flatpak + Flathub (and avoid Snap browsers on
  Ubuntu and Kubuntu).
  Without a profile, individual selectors start from minimal. Choose
  --dev-core --python --node --rust --editors --ai-tools --containers
  --steam --heroic --gaming-tools or --browsers (Firefox and Chromium).
  Pick --vscode --cursor --claude --opencode --codex --firefox --chromium
  separately. Use --no- before an individual name to skip it. Examples:
    --preview --profile developer --no-cursor --no-claude
    --preview --profile gaming --no-heroic --firefox --flatpak
  For individual apps the last choice wins. Excluding an app leaves any
  installed copy in place. Package managers can still add dependencies.
  --drivers-only skips upgrades and apps. Use --apps-only with app flags
  for just those apps and dependencies. Keep package databases current.
  --check --apps-only --steam also verifies 32-bit graphics libraries.
  --rust checks the default rustup toolchain, Cargo, rust-analyzer,
  Clippy and rustfmt. Setup selects stable when no default is set.
  Project overrides do not change which toolchain setup checks.
  --preview prints a plan without sudo or installation. --health displays
  local hardware details. Rerun the same command after an interruption.
  --export-config my-pc.json saves options only. Load with --profile custom
  or --config my-pc.json. Use Python 3 and a new filename in this folder.
  To save X3D switching, add --profile gaming --x3d when exporting.
  Review the saved choices with --preview --profile custom.
  --undo-x3d checks <distro>-x3d-files.txt and removes unchanged files
  created by --x3d. Keep the record. Review edited files manually.
  Reboot after undo. Other settings, apps, drivers and updates stay in place.

1. Run it as your normal user, not root (it asks for your sudo password):
     bash linux-setup.sh
2. Reboot when it says so. On Fedora or Ubuntu with an NVIDIA card and
   Secure Boot on, a new locally signed module shows a blue MOK screen on
   the first reboot: Enroll MOK > Continue > Yes > enter your password.
3. Check again with bash linux-setup.sh --check and your setup flags.

What each distribution backend sets up
  Fedora   RPM Fusion, NVIDIA akmods + CUDA (with MOK signing key when Secure
           Boot is on) or AMD Mesa + full-codec VA-API, COPR for Sunshine and
           LACT, dnf5 Snapper actions and optional grubby EAC v2 boot args.
  CachyOS  Keeps CachyOS's kernel, zram and cachyos-settings intact. Checks
           NVIDIA modules for every installed kernel or AMD/Intel Mesa, adds
           amd-ucode, uses CachyOS repos first with AUR fallback via paru and
           snap-pac for Btrfs snapshots.
  Ubuntu   Enables universe, multiverse and i386 multiarch (for gaming), uses
           ubuntu-drivers for NVIDIA or Mesa RADV/ANV for AMD/Intel, installs
           amd64-microcode, uses official APT repos for VS Code, Cursor and
           Mozilla Firefox (avoiding Snap browser stubs), and optionally adds
           Flatpak + Flathub + KDE Discover or GNOME Software integration.

On an RX 9070 XT, check the Navi 48 driver row and run vulkaninfo --summary.
If a game uses the Ryzen iGPU, see the Steam launch option in the guide.

On by default, each one can be skipped with its flag:
  Dev tools (--no-dev)
    compilers, Git, Python, Node.js, Rust, VS Code, Cursor, Claude Code,
    OpenCode, Codex CLI, Distrobox, AMD ROCm (HIP and OpenCL/rocminfo)
  Gaming (--no-gaming)
    Steam, GameMode, MangoHud, gamescope, Lutris, GOverlay, Heroic,
    ProtonUp-Qt, Protontricks, GPU Screen Recorder, 32-bit graphics libraries
    and dlss-swapper on NVIDIA.

Optional flags for regular setup
  --flatpak      Install Flatpak, configure Flathub, add KDE Discover or GNOME
                 Software Flatpak support on Ubuntu/Kubuntu, check matching
                 NVIDIA Flatpak GL runtimes, and prefer Flathub browsers on
                 Ubuntu instead of Snap packages.
  --x3d          GameMode hooks for two-CCD chips such as the 9950X3D.
                 Needs CPPC Dynamic Preferred Cores set to Driver. Adds a
                 passwordless sudo rule for two specific mode changes.
  --snapshots    Configure Snapper on a Btrfs root filesystem, snapshot /
                 before the main upgrade and add transaction hooks (dnf5 on
                 Fedora, snap-pac on CachyOS, apt pre-invoke on Ubuntu).
  --sunshine     Install Sunshine for Moonlight clients and check user service.
  --lact         Install LACT (GPU fan curves, power limit, clocks).
  --lan=CIDR     Allow KDE Connect, mDNS and selected Steam or Sunshine ports
                 from a trusted private IPv4 subnet (firewalld or ufw).
  --no-tuning and --no-snapshots still work. Do not mix --no-tuning and --lan.

Easy Anti-Cheat Linux v2 for games such as Fortnite (separate commands)
  bash linux-setup.sh --check --eac
  bash linux-setup.sh --eac          (Fedora edits grubby entries; CachyOS and
                                      Ubuntu run a read-only prerequisite check)
  bash linux-setup.sh --undo-eac     (Fedora only, requires fedora-eac-args.txt)
Enable Secure Boot, TPM 2.0 and IOMMU in firmware first and keep disk recovery
keys handy. On CachyOS, see
  https://wiki.cachyos.org/configuration/easy_anti_cheat/
for sudo eac-setup and the signed EAC boot entry. Epic checks boot measurements,
keys and loaded modules independently:
  https://www.easy.ac/support/articles#linux-setup

Downloaded installer scripts must match pinned SHA-256 hashes. If one
changes, install the tool separately or use an updated release.
Setup and check return nonzero for errors or incomplete work. A reboot
notice alone is fine. After reboot, check again with the same flags.

On NVIDIA, use --drivers-only for graphics setup. After reboot, run
bash linux-setup.sh --health to check PCI binding, module and library
versions, nvidia-smi, VRAM, temperature and DRM modesetting. Setup ignores
NVIDIA devices bound to vfio-pci and stops for recognized legacy branches.

Setup checks free space (1 GiB minimum on /, /var and home), folder access
and package manager activity. DNS problems trigger a warning. The final
summary includes native packages added or changed, skipped steps and time.

Run bash linux-setup.sh --diagnostics to collect setup version, distro,
profile, selected checks, hardware details, failed services and filtered
kernel graphics messages. No sudo or upload. Review before sharing.

Only look, change nothing:   bash linux-setup.sh --check
Skip parts:                  --no-update  --no-dev  --no-gaming

Files the script writes, all in this folder:
  <distro>-diagnostics-*.tar.gz  optional local report from --diagnostics
  <distro>-x3d-files.txt         files created by --x3d, for --undo-x3d
  fedora-eac-args.txt            Fedora entry ID hashes and flags for --undo-eac
  .installer-* / .aur-*          temporary files/caches, removed after use
  <distro>-setup-guide.txt       the guide and current --check report,
                                 refreshed after every run or with --guide.
Sections 11, 13 and 14 of the guide explain system changes and how to undo them.
