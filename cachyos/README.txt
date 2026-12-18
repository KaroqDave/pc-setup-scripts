CACHYOS SETUP

1. Run it as your normal user, not root (it asks for your sudo password):
     bash cachyos-setup.sh
2. Reboot when it says so.
3. Run it once more to check that everything is in place.

CachyOS already brings a tuned kernel, zram, Proton-CachyOS and most gaming
packages, so this script mostly checks and fills the gaps. It never replaces
CachyOS's own settings (cachyos-settings).

Always checked: system update, CachyOS's system settings, full codecs, and the
graphics stack for the card it finds:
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
    AMD graphics also get ROCm (HIP and OpenCL). Check GPU access with rocminfo.
    VS Code and Cursor come from the AUR (paru) when CachyOS's repos lack them.
  Gaming (--no-gaming)
    Steam, Proton-CachyOS, GameMode, MangoHud, gamescope, Lutris, GOverlay,
    Heroic, ProtonUp-Qt, Protontricks, GPU Screen Recorder, ntsync, 16 GB
    shader cache, and dlss-swapper on NVIDIA. Apps CachyOS's repos don't have
    come from Flathub. On AMD this adds 32-bit Mesa and Vulkan for Steam.
    On a dual-CCD Ryzen X3D such as the 9950X3D, set CPPC Dynamic Preferred
    Cores to Driver in the BIOS. Setup adds GameMode hooks for cache preference
    when the kernel driver is active. It leaves all cores available.
  Tuning (--no-tuning)
    BBR (if the kernel doesn't default to it), file-watcher limit, audio fixes,
    monthly Btrfs check, firewall, 10 parallel downloads, package cache cleanup
  Snapshots (--no-snapshots)
    a snapshot before and after every pacman run (snapper + snap-pac), Btrfs
    Assistant, and the snapshots in the boot menu (Limine or GRUB)

Optional extras with flags (combine freely):
  bash cachyos-setup.sh --sunshine   Sunshine: stream games to Moonlight clients
  bash cachyos-setup.sh --lact       LACT: GPU fan curves, power limit, clocks
  bash cachyos-setup.sh --sunshine --lact
Review AUR recipes before approving any build.

Sharing ports stay closed by setup unless you specify a trusted private LAN.
Example for a home network (use your own subnet, requires Python 3 and tuning):
  bash cachyos-setup.sh --lan=192.168.1.0/24 --sunshine
This scopes KDE Connect, discovery, Steam and Sunshine rules to the LAN.
Review any older rules separately. Sunshine KMS capture may need manual setup.
Setup leaves Linux capabilities unchanged.

Downloaded installer scripts must match pinned SHA-256 hashes. If one
changes, install the tool separately or use an updated release.
Setup and check return nonzero for errors or incomplete work. A reboot
notice alone is fine. After reboot, check again with the same flags.

Only look, change nothing:   bash cachyos-setup.sh --check
Skip parts:                  --no-update  --no-dev  --no-gaming
                             --no-tuning  --no-snapshots

Files the script writes, all in this folder:
  .installer-*               temporary download, removed after use
  cachyos-setup-guide.txt   the guide: Steam launch options, GameMode and X3D,
                            MangoHud, DLSS or FSR, Proton, snapshots, updates,
                            settings changed and how to undo them, and at the
                            end the same report as --check.
                            Refreshed after every run, or on its own with:
                              bash cachyos-setup.sh --guide
Outside this folder it only writes the system settings it sets up (/etc,
~/.config, /usr/local). Section 14 of the guide lists each file and setting,
and how to undo it. AUR builds use a temporary .aur-* cache next to the script.
Run from a writable Linux filesystem. Setup removes its cache on exit.
