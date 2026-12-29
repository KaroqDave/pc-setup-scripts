CACHYOS SETUP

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
  --undo-x3d checks cachyos-x3d-files.txt and removes unchanged files
  created by --x3d. Keep the record. Review edited files manually.
  Reboot after undo. Other settings, apps, drivers and updates stay in place.

1. Run it as your normal user, not root (it asks for your sudo password):
     bash cachyos-setup.sh
2. Reboot when it says so.
3. Check again with bash cachyos-setup.sh --check and your setup flags.

CachyOS already brings a tuned kernel, zram, Proton-CachyOS and most gaming
packages, so this script mostly checks and fills the gaps. It never replaces
CachyOS's own settings (cachyos-settings).

Setup checks for updates, codecs and graphics drivers.
  NVIDIA   driver with CUDA, OpenCL and video acceleration, and a kernel module
           for every installed kernel (CachyOS's prebuilt one, or DKMS)
  AMD      GPU firmware, Mesa, RADV Vulkan, Vulkan tools and VA-API
  Intel    Mesa (ANV Vulkan) with video acceleration
AMD processors get amd-ucode. Reboot after kernel or microcode updates.
For an RX 9070 XT, check the Navi 48 driver row and run vulkaninfo --summary.
If a game picks the Ryzen iGPU, see the per-game launch option in the guide.
The report shows AMD P-State when available and checks the SSD TRIM timer.
CachyOS keeps control of the CPU scheduler, power policy and I/O schedulers.

On by default, each one can be skipped with its flag:
  Dev tools (--no-dev)
    compilers, Git, GitHub CLI, Python with uv, Node.js, Rust, VS Code, Cursor,
    Claude Code, OpenCode, Codex CLI, Distrobox with rootless Podman.
    Default AMD setup includes ROCm. Named profiles need --rocm.
    VS Code and Cursor come from the AUR (paru) when CachyOS's repos lack them.
  Gaming (--no-gaming)
    Steam, GameMode, MangoHud, gamescope, Lutris, GOverlay, Heroic,
    ProtonUp-Qt, Protontricks, GPU Screen Recorder, 32-bit graphics libraries
    and dlss-swapper on NVIDIA. Includes Proton-CachyOS. NVIDIA Flatpak
    runtimes are checked after gaming apps have been installed.

Setup keeps the distro defaults for memory, networking, audio, controllers,
shader caches, disk checks and package manager settings. Existing changes
from older releases stay in place. Save the previous guide before updating.
Review the full pacman update before accepting. If rootless Podman needs
subordinate IDs, see section 14 in the guide.

Optional flags for regular setup
  --x3d          GameMode hooks for two-CCD chips such as the 9950X3D.
                 Needs CPPC Dynamic Preferred Cores set to Driver. Adds a
                 passwordless sudo rule for two specific mode changes.
  --snapshots    On Btrfs root with Snapper, snapshot before upgrading.
                 Without Snapper, setup asks before an uncovered upgrade.
                 Install snap-pac for later pacman transactions.
                 Leaves the boot menu alone. See section 11 for undo.
  --no-tuning and --no-snapshots still work. Do not mix --no-tuning and --lan.
  --x3d needs gaming tools. Check [custom] and [cpu] in ~/.config/gamemode.ini.
  Use sudo -l to check the passwordless commands separately.

Easy Anti-Cheat Linux v2 for games such as Fortnite (separate commands)
  bash cachyos-setup.sh --check --eac
This is a basic read-only check. The distro provides a dedicated signed
kernel and boot entry. Read the guide below, including the ASUS notes.
Have disk recovery keys ready. Use sudo eac-setup only as directed by the
wiki. Then boot into CachyOS EAC and run sudo eac-status.
  https://wiki.cachyos.org/configuration/easy_anti_cheat/
Epic checks boot measurements, keys and drivers. Game access can still fail.
  https://www.easy.ac/support/articles#linux-setup

Optional extras with flags (combine freely):
  bash cachyos-setup.sh --sunshine   Sunshine: stream games to Moonlight clients
  bash cachyos-setup.sh --lact       LACT: GPU fan curves, power limit, clocks
  bash cachyos-setup.sh --sunshine --lact
Review AUR recipes before approving any build.

Repeat --lan and --sunshine with --check to verify firewall rules and the
Sunshine user service. UNVERIFIED counts as incomplete. Review protected
rules as administrator.
Setup only adds firewall rules with --lan. Use your own trusted subnet.
Requires Python 3 and active firewalld or ufw.
  bash cachyos-setup.sh --lan=192.168.1.0/24 --sunshine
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
bash cachyos-setup.sh --health to check PCI binding, module and library
versions, nvidia-smi, VRAM, temperature and DRM modesetting. Setup ignores
NVIDIA devices bound to vfio-pci. If it detects older hardware or a legacy
driver branch, choose the supported driver manually before graphics setup.
The guide includes a per-game launch option for hybrid laptops.

Setup checks free space (1 GiB minimum on /, /var and home), folder access
and package manager activity. DNS problems trigger a warning. Allow more
room for large updates and development tools. The final summary includes
native packages added or changed, skipped steps and elapsed time.

Run bash cachyos-setup.sh --diagnostics to collect setup version, profile,
selected checks, hardware details, failed services and recent kernel
messages about graphics and hardware. No sudo or upload. Review the text
for private details before sharing it. Delete the archive when finished.
Add --profile or --config to check a particular setup plan.

Only look, change nothing:   bash cachyos-setup.sh --check
Skip parts:                  --no-update  --no-dev  --no-gaming

Files the script writes, all in this folder:
  cachyos-diagnostics-*.tar.gz   optional local report from --diagnostics
  .installer-*               temporary download, removed after use
  cachyos-setup-guide.txt   the guide: Steam launch options, GameMode and X3D,
                            MangoHud, DLSS or FSR, Proton, snapshots, updates,
                            settings changed and how to undo them, and at the
                            end the same report as --check.
                            Refreshed after every run, or on its own with:
                              bash cachyos-setup.sh --guide
Sections 11, 13 and 14 explain the system changes and how to undo them.
AUR builds use a temporary .aur-* cache next to the script. Run from a
writable Linux filesystem. Setup removes its cache on exit.
