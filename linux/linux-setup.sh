#!/usr/bin/env bash
# Linux PC setup (Fedora 44/45+, CachyOS, Ubuntu/Kubuntu 24.04 LTS and newer)
# Detects the running distribution from /etc/os-release and sets up:
#   the graphics stack for the card it finds (NVIDIA: driver, CUDA/OpenCL and
#   VA-API; AMD: firmware, Mesa and RADV Vulkan; Intel: Mesa and ANV Vulkan),
#   codecs, dev tools including optional AMD ROCm, Rust, VS Code, Cursor,
#   Claude Code, OpenCode, Codex CLI and gaming tools.
#   Optional Flatpak + Flathub setup, X3D switching and Btrfs snapshots.
#   Separate EAC v2 mode. Checks GameMode sections, LAN rules and Sunshine.
# It checks what is already set up first and only does what is missing, so it is
# safe to re-run at any time.
#
# Run as your normal user (not root):  bash linux-setup.sh
# Checks NVIDIA kernel modules, PCI binding, nvidia-smi and DRM modesetting.
# Skips VFIO-bound NVIDIA cards and stops for recognized legacy branches.
#   --diagnostics   save local setup, kernel and graphics details without sudo
#   Setup checks disk and network readiness and summarizes package changes.
#   --check         show what is installed/active and change nothing (no sudo needed)
#   --guide         only write the instructions file (no sudo needed)
#   --no-update     skip the full system package upgrade at the start
#   --no-dev        skip dev tools, AMD ROCm and the AI coding CLIs
#   --no-gaming     skip gaming tools and 32-bit graphics packages
#   --flatpak       set up Flatpak + Flathub (and avoid Snap browsers on Ubuntu)
#   --no-flatpak    keep optional Flatpak setup off (default)
#   --eac           Fedora: configure Epic's EAC v2 boot args; others: check only
#   --undo-eac      Fedora only: remove boot arguments recorded by --eac
#   --check --eac   only check EAC Linux v2 on the current boot
#   --x3d           enable GameMode hooks on two-CCD Ryzen X3D (requires gaming)
#   --snapshots     opt into Snapper transaction snapshots on Btrfs root
#   --no-snapshots  keep snapshots off (default)
#   --no-tuning     compatibility flag, also disallows --lan
#   --lan=CIDR      allow sharing from a private IPv4 subnet (default: none)
#   --sunshine      also install Sunshine (stream games to Moonlight clients)
#   --lact          also install LACT (GPU fan curves, power limit, clocks)
#   --help          show flags, defaults and recovery
#   --version       show the release version
#   --menu          edit selections or manage saved profiles with M
#   Preview estimates space. Check lists next steps for outstanding items.
#   --vscode --cursor --claude --opencode --codex --firefox --chromium
#   --gaming-tools  gaming utilities independently of Steam and Heroic
#   Omit individual apps or groups with these switches:
#   --no-dev-core --no-python --no-node --no-rust --no-containers --no-rocm
#   --no-vscode --no-cursor --no-claude --no-opencode --no-codex
#   --no-steam --no-heroic --no-gaming-tools --no-firefox --no-chromium
#   --profile NAME  minimal, gaming, developer, workstation or custom
#   --config FILE   load local JSON, custom defaults to my-pc.json
#   --export-config FILE  save options and exit (new file only)
#   --preview       plan only, no sudo, updates, installs or guide
#   --health        hardware overview with NVIDIA runtime verification
#   --drivers-only  essential driver stack without system upgrade or apps
#   --apps-only     apps and dependencies only, including Steam graphics libs
#   --dev-core --python --node --rust --editors --ai-tools --containers
#   Rust checks the default rustup toolchain and its installed components.
#   --rocm          AMD compute runtime (separate from new profiles)
#   --steam --heroic --browsers  individual launchers or Firefox + Chromium
#   --undo-x3d      remove only recorded, unchanged X3D files
set -euo pipefail

SCRIPT_PATH="$(readlink -f "$0")"
SETUP_DIR="$(dirname "$SCRIPT_PATH")"
SETUP_VERSION=development
if [[ -f $SETUP_DIR/VERSION.txt ]] && read -r release < "$SETUP_DIR/VERSION.txt" &&
   [[ $release =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then SETUP_VERSION=$release; fi
if [[ ${1:-} == --version ]]; then echo "$SETUP_VERSION"; exit; fi
if [[ ${1:-} == --help ]]; then
  echo "PC setup $SETUP_VERSION"
  sed -n '2,/^set -euo pipefail/{ /^#/s/^# *//p; }' "$SCRIPT_PATH"
  cat <<'HELP'

Supported distributions: Fedora, CachyOS and Ubuntu/Kubuntu (24.04 LTS+).
Default setup includes development, ROCm on AMD and gaming.
Minimal selects updates and drivers. Gaming adds codecs and games.
Developer adds tools. Workstation combines both. Add --rocm explicitly.
Add --flatpak to configure Flatpak + Flathub and prefer Flathub over Ubuntu Snaps.
Individual package flags start from minimal unless a profile is supplied.
Use --apps-only with app flags. Use --drivers-only or --undo-x3d alone.
Preview, check and guide are separate modes. Rerun to resume after a stop.
  --preview --profile gaming --browsers --flatpak
  --apps-only --python --node
  --export-config my-pc.json --profile workstation --rocm
  --profile custom
HELP
  exit
fi

if [[ $EUID -eq 0 ]]; then
  echo "Run this as your normal user, not root. It uses sudo where needed." >&2
  exit 1
fi

# Read in a subshell: os-release sets NAME, VERSION, ID, ... which would leak in.
# shellcheck source=/dev/null
OS_ID="$(. /etc/os-release 2>/dev/null && printf '%s' "${ID:-}" || true)"
# shellcheck source=/dev/null
OS_NAME="$(. /etc/os-release 2>/dev/null && printf '%s' "${PRETTY_NAME:-${NAME:-}}" || true)"
# shellcheck source=/dev/null
OS_VERSION_ID="$(. /etc/os-release 2>/dev/null && printf '%s' "${VERSION_ID:-}" || true)"
OS_NAME="${OS_NAME:-a system without /etc/os-release}"

case "$OS_ID" in
  fedora)
    if ! command -v dnf >/dev/null 2>&1 || ! command -v rpm >/dev/null 2>&1; then
      echo "Fedora detected, but dnf and rpm are required." >&2
      exit 1
    fi
    if [[ ! -r $SETUP_DIR/lib/common.sh || ! -r $SETUP_DIR/distros/fedora.sh ]]; then
      echo "Missing lib/common.sh or distros/fedora.sh next to linux-setup.sh." >&2
      echo "Extract the complete linux-setup archive and keep its folder structure intact." >&2
      exit 1
    fi
    # shellcheck source=lib/common.sh
    source "$SETUP_DIR/lib/common.sh"
    # shellcheck source=distros/fedora.sh
    source "$SETUP_DIR/distros/fedora.sh"
    ;;
  cachyos)
    if ! command -v pacman >/dev/null 2>&1; then
      echo "CachyOS detected, but pacman is required." >&2
      exit 1
    fi
    if [[ ! -r $SETUP_DIR/lib/common.sh || ! -r $SETUP_DIR/distros/cachyos.sh ]]; then
      echo "Missing lib/common.sh or distros/cachyos.sh next to linux-setup.sh." >&2
      echo "Extract the complete linux-setup archive and keep its folder structure intact." >&2
      exit 1
    fi
    # shellcheck source=lib/common.sh
    source "$SETUP_DIR/lib/common.sh"
    # shellcheck source=distros/cachyos.sh
    source "$SETUP_DIR/distros/cachyos.sh"
    ;;
  ubuntu)
    if ! command -v apt-get >/dev/null 2>&1 || ! command -v dpkg-query >/dev/null 2>&1; then
      echo "Ubuntu detected, but apt-get and dpkg-query are required." >&2
      exit 1
    fi
    if [[ ! $OS_VERSION_ID =~ ^([0-9]+)\.([0-9]+)(\.[0-9]+)?$ ]] || (( 10#${BASH_REMATCH[1]} < 24 )); then
      echo "Ubuntu/Kubuntu 24.04 LTS or newer is required (found: $OS_NAME)." >&2
      exit 1
    fi
    if [[ ! -r $SETUP_DIR/lib/common.sh || ! -r $SETUP_DIR/distros/ubuntu.sh ]]; then
      echo "Missing lib/common.sh or distros/ubuntu.sh next to linux-setup.sh." >&2
      echo "Extract the complete linux-setup archive and keep its folder structure intact." >&2
      exit 1
    fi
    # shellcheck source=lib/common.sh
    source "$SETUP_DIR/lib/common.sh"
    # shellcheck source=distros/ubuntu.sh
    source "$SETUP_DIR/distros/ubuntu.sh"
    ;;
  *)
    echo "Unsupported Linux distribution: $OS_NAME (ID=${OS_ID:-unknown})." >&2
    echo "Supported distributions: Fedora, CachyOS and Ubuntu/Kubuntu (24.04 LTS+)." >&2
    echo "On Windows use windows/windows-setup.cmd." >&2
    exit 1
    ;;
esac

run_linux_setup "$@"
