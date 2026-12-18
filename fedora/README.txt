FEDORA SETUP

1. Run it as your normal user, not root (it asks for your sudo password):
     bash fedora-setup.sh
2. Reboot when it says so. With an NVIDIA card and Secure Boot on, the first
   reboot shows a blue MOK screen: Enroll MOK > Continue > Yes > the password
   you set.
3. Run it once more to check that everything is in place.

Always installed: system update, RPM Fusion, full codecs, and the graphics
stack for the card it finds:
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
    ProtonUp-Qt, Protontricks, GPU Screen Recorder, ntsync, 16 GB shader
    cache, 32-bit Mesa on AMD and dlss-swapper on NVIDIA.
    GameMode switches cache preference on two-CCD Ryzen X3D processors
    such as the 9950X3D. Set CPPC Dynamic Preferred Cores to Driver.
  Tuning (--no-tuning)
    BBR, zstd zram, audio fixes, monthly Btrfs check, tighter firewall,
    faster dnf downloads
  Snapshots (--no-snapshots)
    a snapshot before every dnf transaction (snapper), Btrfs Assistant

Optional extras with flags (combine freely):
  bash fedora-setup.sh --sunshine   Sunshine: stream games to Moonlight clients
  bash fedora-setup.sh --lact       LACT: GPU fan curves, power limit, clocks
  bash fedora-setup.sh --sunshine --lact

Sharing ports stay closed by setup unless you specify a trusted private LAN.
Example for a home network (use your own subnet, requires Python 3 and tuning):
  bash fedora-setup.sh --lan=192.168.1.0/24 --sunshine
This scopes KDE Connect, discovery, Steam and Sunshine rules to the LAN.
Review any older rules separately. Sunshine KMS capture may need manual setup.
Setup leaves Linux capabilities unchanged.

Downloaded installer scripts must match pinned SHA-256 hashes. If one
changes, install the tool separately or use an updated release.
Setup and check return nonzero for errors or incomplete work. A reboot
notice alone is fine. After reboot, check again with the same flags.

Only look, change nothing:   bash fedora-setup.sh --check
Skip parts:                  --no-update  --no-dev  --no-gaming
                             --no-tuning  --no-snapshots

Files the script writes, all in this folder:
  .installer-*               temporary download, removed after use
  fedora-setup-guide.txt    the guide: Steam launch options, GameMode and X3D,
                            MangoHud, DLSS or FSR, Proton, snapshots, driver
                            updates, settings changed and how to undo them,
                            and at the end the same report as --check.
                            Refreshed after every run, or on its own with:
                              bash fedora-setup.sh --guide
Outside this folder it only writes the system settings it sets up (/etc,
~/.config, /usr/local/bin). Section 14 of the guide lists each file.
