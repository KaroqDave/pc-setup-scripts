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
  AMD      Mesa (RADV Vulkan) with video acceleration, and the ROCm runtime
           (HIP, OpenCL) for local AI tools
  Intel    Mesa (ANV Vulkan) with video acceleration
On a two-CCD Ryzen X3D (7900X3D, 7950X3D, 9900X3D, 9950X3D) it also adds the
x3d-mode helper (cache/frequency switch) and hooks it into GameMode.

On by default, each one can be skipped with its flag:
  Dev tools (--no-dev)
    compilers, Git, GitHub CLI, Python with uv, Node.js, Rust, VS Code, Cursor,
    Claude Code, OpenCode, Codex CLI, Distrobox with rootless Podman.
    VS Code and Cursor come from the AUR (paru) when CachyOS's repos lack them.
  Gaming (--no-gaming)
    Steam, Proton-CachyOS, GameMode, MangoHud, gamescope, Lutris, GOverlay,
    Heroic, ProtonUp-Qt, Protontricks, GPU Screen Recorder, ntsync, 16 GB
    shader cache, and dlss-swapper on NVIDIA. Apps CachyOS's repos don't have
    come from Flathub.
  Tuning (--no-tuning)
    BBR (if the kernel doesn't default to it), file-watcher limit, audio fixes,
    monthly Btrfs check, firewall (ufw) with KDE Connect and Steam's local ports
    open, 10 parallel downloads, weekly package cache cleanup
  Snapshots (--no-snapshots)
    a snapshot before and after every pacman run (snapper + snap-pac), Btrfs
    Assistant, and the snapshots in the boot menu (Limine or GRUB)

Optional extras with flags (combine freely):
  bash cachyos-setup.sh --sunshine   Sunshine: stream games to Moonlight clients
  bash cachyos-setup.sh --lact       LACT: GPU fan curves, power limit, clocks
  bash cachyos-setup.sh --sunshine --lact

Only look, change nothing:   bash cachyos-setup.sh --check
Skip parts:                  --no-update  --no-dev  --no-gaming
                             --no-tuning  --no-snapshots

Files the script writes, all in this folder:
  cachyos-setup-guide.txt   the guide: Steam launch options, GameMode and X3D,
                            MangoHud, DLSS or FSR, Proton, snapshots, updates,
                            settings changed and how to undo them, and at the
                            end the same report as --check.
                            Refreshed after every run, or on its own with:
                              bash cachyos-setup.sh --guide
Outside this folder it only writes the system settings it sets up (/etc,
~/.config, /usr/local). Section 14 of the guide lists each file and setting,
and how to undo it. AUR builds leave nothing behind: the script removes the
build files it added to ~/.cache/paru after each AUR install.
