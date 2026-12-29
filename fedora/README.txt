FEDORA SETUP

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
  Without a profile, individual selectors start from minimal. Choose
  --dev-core --python --node --rust --editors --ai-tools --containers
  --steam --heroic --gaming-tools or --browsers (Firefox and Chromium).
  Pick --vscode --cursor --claude --opencode --codex --firefox --chromium
  separately. Use --no- before an individual name to skip it. Examples:
    --preview --profile developer --no-cursor --no-claude
    --preview --profile gaming --no-heroic --firefox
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
  --undo-x3d checks fedora-x3d-files.txt and removes unchanged files
  created by --x3d. Keep the record. Review edited files manually.
  Reboot after undo. Other settings, apps, drivers and updates stay in place.

1. Run it as your normal user, not root (it asks for your sudo password):
     bash fedora-setup.sh
2. Reboot when it says so. With an NVIDIA card and Secure Boot on, the first
   reboot shows a blue MOK screen: Enroll MOK > Continue > Yes > the password
   you set.
3. Check again with bash fedora-setup.sh --check and your setup flags.

Setup checks for updates, RPM Fusion, codecs and graphics drivers.
  NVIDIA   driver + CUDA (with a Secure Boot signing key if Secure Boot is on)
           and NVIDIA video acceleration
  AMD      Mesa (RADV Vulkan), Vulkan tools and full-codec video acceleration.
           The kernel includes amdgpu. No extra Secure Boot key is needed.
On an RX 9070 XT, check the Navi 48 driver row and run vulkaninfo --summary.
If a game uses the Ryzen iGPU, see the Steam launch option in the guide.

On by default, each one can be skipped with its flag:
  Dev tools (--no-dev)
    compilers, Git, Python, Node.js, Rust, VS Code, Cursor, Claude Code,
    OpenCode, Codex CLI, Distrobox, AMD ROCm (HIP and OpenCL)
  Gaming (--no-gaming)
    Steam, GameMode, MangoHud, gamescope, Lutris, GOverlay, Heroic,
    ProtonUp-Qt, Protontricks, GPU Screen Recorder, 32-bit graphics libraries
    and dlss-swapper on NVIDIA.

Setup keeps the distro defaults for memory, networking, audio, controllers,
shader caches, disk checks and package manager settings. Existing changes
from older releases stay in place. Save the previous guide before updating.
Review any removals proposed by dnf for the codec packages.

Optional flags for regular setup
  --x3d          GameMode hooks for two-CCD chips such as the 9950X3D.
                 Needs CPPC Dynamic Preferred Cores set to Driver. Adds a
                 passwordless sudo rule for two specific mode changes.
  --snapshots    Install Snapper, snapshot Btrfs root before the main
                 upgrade and set up snapshots for later dnf transactions.
                 Leaves the boot menu alone. See section 11 for undo.
  --no-tuning and --no-snapshots still work. Do not mix --no-tuning and --lan.
  --x3d needs gaming tools. Check [custom] and [cpu] in ~/.config/gamemode.ini.
  Use sudo -l to check the passwordless commands separately.

Easy Anti-Cheat Linux v2 for games such as Fortnite (separate commands)
  bash fedora-setup.sh --check --eac
  bash fedora-setup.sh --eac
On standard Fedora, enable Secure Boot, TPM 2.0 and IOMMU in firmware first.
Back up disk recovery keys. Review the prompt before adding Epic's boot
arguments to current entries. Lockdown and disabling kexec can affect
drivers, hardware utilities, hibernation and crash dumps. Reboot and check
again. Keep fedora-eac-args.txt for undo. To revert and reboot manually
  bash fedora-setup.sh --undo-eac
Undo handles partial runs. Boot defaults stay unchanged. Check new kernels
separately. For v1.6.2 changes, also review /etc/kernel/cmdline, GRUB
defaults and kernelopts. Check unreadable security settings as admin.
For Heroic Flatpak, also follow Epic's Flatpak helper instructions.
Epic checks boot measurements, keys and drivers. Game access can still fail.
  https://www.easy.ac/support/articles#linux-setup

Optional extras with flags (combine freely):
  bash fedora-setup.sh --sunshine   Sunshine: stream games to Moonlight clients
  bash fedora-setup.sh --lact       LACT: GPU fan curves, power limit, clocks
  bash fedora-setup.sh --sunshine --lact

Repeat --lan and --sunshine with --check to verify firewall rules and the
Sunshine user service. UNVERIFIED counts as incomplete. Review protected
rules as administrator.
Setup only adds firewall rules with --lan. Use your own trusted subnet.
Requires Python 3 and active firewalld.
  bash fedora-setup.sh --lan=192.168.1.0/24 --sunshine
This scopes KDE Connect, discovery, Steam and Sunshine rules to the LAN.
Review any older rules separately. Sunshine KMS capture may need manual setup.
Setup leaves Linux capabilities unchanged.

Downloaded installer scripts must match pinned SHA-256 hashes. If one
changes, install the tool separately or use an updated release.
Setup and check return nonzero for errors or incomplete work. A reboot
notice alone is fine. After reboot, check again with the same flags.

The guide and final output include a check command with your setup options.
NVIDIA module versions must match the installed driver. Resolve a mismatch
before booting that kernel. Diagnostics filter kernel command lines.

On NVIDIA, use --drivers-only for graphics setup. After reboot, run
bash fedora-setup.sh --health to check PCI binding, module and library
versions, nvidia-smi, VRAM, temperature and DRM modesetting. Setup ignores
NVIDIA devices bound to vfio-pci. If it detects older hardware or a legacy
driver branch, choose the supported driver manually before graphics setup.
The guide includes a per-game launch option for hybrid laptops.
Keep fedora-eac-args.txt until undo succeeds. Missing boot entries stop
rollback. Check sudo grubby --info=ALL and review changed entries manually.

Setup checks free space (1 GiB minimum on /, /var and home), folder access
and package manager activity. DNS problems trigger a warning. Allow more
room for large updates and development tools. The final summary includes
native packages added or changed, skipped steps and elapsed time.

Run bash fedora-setup.sh --diagnostics to collect setup version, profile,
selected checks, hardware details, failed services and recent kernel
messages about graphics and hardware. No sudo or upload. Review the text
for private details before sharing it. Delete the archive when finished.
Add --profile or --config to check a particular setup plan.

Only look, change nothing:   bash fedora-setup.sh --check
Skip parts:                  --no-update  --no-dev  --no-gaming

Files the script writes, all in this folder:
  fedora-diagnostics-*.tar.gz   optional local report from --diagnostics
  fedora-eac-args.txt        entry ID hashes and boot flags for --undo-eac
  .installer-*               temporary download, removed after use
  fedora-setup-guide.txt    the guide: Steam launch options, GameMode and X3D,
                            MangoHud, DLSS or FSR, Proton, snapshots, driver
                            updates, settings changed and how to undo them,
                            and at the end the same report as --check.
                            Refreshed after every run, or on its own with:
                              bash fedora-setup.sh --guide
Sections 11, 13 and 14 explain the system changes and how to undo them.
