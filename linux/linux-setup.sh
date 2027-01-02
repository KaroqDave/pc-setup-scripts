#!/usr/bin/env bash
# Linux PC setup (Fedora, Silverblue/Kinoite, Bazzite, CachyOS, Arch,
# EndeavourOS, Ubuntu/Kubuntu 24.04+, Linux Mint 22+, Pop!_OS 24.04+)
# Detects the running distribution from /etc/os-release and sets up:
#   the graphics stack for the card it finds (NVIDIA: driver, CUDA/OpenCL and
#   VA-API; AMD: firmware, Mesa and RADV Vulkan; Intel: Mesa and ANV Vulkan),
#   codecs, universal gaming stack (GPU gaming dependencies + Steam, Lutris
#   and ProtonPlus, skipping what the distro already pre-installs), everyday
#   apps (Firefox, Chromium, Discord, OBS Studio, VLC), dev tools (compilers,
#   Python, Node.js, Rust, VS Code, Cursor, Antigravity, Claude Code, OpenCode,
#   Codex CLI, Antigravity CLI), optional Flatpak + Flathub, AMD ROCm and
#   separate EAC v2 checks/setup.
# It checks what is already set up first and only does what is missing, so it is
# safe to re-run at any time.
#
# Run as your normal user (not root):  bash linux-setup.sh
# Running with no arguments opens the interactive menu. Explicit flags skip it.
# Checks NVIDIA kernel modules, PCI binding, nvidia-smi and DRM modesetting.
# Skips VFIO-bound NVIDIA cards and stops for recognized legacy branches.
#   --menu          interactive menu to pick, preview, run or manage profiles
#   --version       show the release version
#   --help          show flags, defaults and recovery
#   --profile NAME  minimal, gaming, developer, workstation or custom
#   --config FILE   load local JSON, custom defaults to my-pc.json
#   --export-config FILE  save options and exit (new file only)
#   --preview       plan only, no sudo, updates, installs or guide
#   --check         show what is installed/active and change nothing (no sudo needed)
#   --guide         only write the instructions file (no sudo needed)
#   --health        hardware overview with NVIDIA, AMD and Intel GPU checks
#   --diagnostics   save local setup, kernel and graphics details without sudo
#   --drivers-only  essential driver stack without system upgrade or apps
#   --apps-only     apps and dependencies only, including gaming graphics libs
#   --no-update     skip the full system package upgrade at the start
#   --gaming        gaming dependencies + Steam, Lutris and ProtonPlus
#   --no-gaming     skip gaming apps and 32-bit gaming graphics packages
#   --steam --lutris --protonplus   select individual gaming apps
#   --no-steam --no-lutris --no-protonplus   omit individual gaming apps
#   --browsers --firefox --chromium   select browsers
#   --discord --obs --vlc   select everyday desktop apps
#   --no-firefox --no-chromium --no-discord --no-obs --no-vlc   omit apps
#   --dev --no-dev  select or skip all development tools
#   --dev-core --python --node --rust --editors --ai-tools   select dev groups
#   --vscode --cursor --antigravity --claude --opencode --codex --agy
#   --no-dev-core --no-python --no-node --no-rust   omit dev groups
#   --no-vscode --no-cursor --no-antigravity --no-claude --no-opencode
#   --no-codex --no-agy   omit individual dev tools
#   --flatpak       set up Flatpak + Flathub (and avoid Snap browsers on Ubuntu)
#   --no-flatpak    keep optional Flatpak setup off (default)
#   --rocm          AMD compute runtime (opt-in on AMD GPUs)
#   --no-rocm       omit AMD ROCm
#   --eac           configure EAC v2 (Fedora/Ubuntu/Mint/Atomic; CachyOS eac-setup)
#   --eac-boot      one-shot reboot into dedicated EAC boot entry (CachyOS/Ubuntu/Mint)
#   --undo-eac      remove recorded EAC v2 boot changes (Fedora, Atomic, Ubuntu/Mint)
#   --check --eac   check EAC Linux v2 readiness on the current boot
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

Supported distributions: Fedora (Workstation/KDE/Silverblue/Kinoite), Bazzite,
CachyOS, Arch Linux, EndeavourOS, Ubuntu/Kubuntu (24.04+), Linux Mint (22+)
and Pop!_OS (24.04+).
Running with no arguments opens the interactive menu.
Minimal selects updates and drivers. Gaming (default for --check/--guide) adds
codecs, gaming GPU dependencies, Steam, Lutris and ProtonPlus. Developer adds
codecs and dev tools. Workstation combines gaming and developer.
Add --flatpak to configure Flatpak + Flathub and prefer Flathub over Ubuntu Snaps.
Individual package flags start from minimal unless a profile is supplied.
Use --apps-only with app flags. Use --drivers-only alone.
Preview, check and guide are separate modes. Rerun to resume after a stop.
  bash linux-setup.sh
  bash linux-setup.sh --preview --profile gaming --firefox --flatpak
  bash linux-setup.sh --apps-only --python --node
  bash linux-setup.sh --export-config my-pc.json --profile workstation
  bash linux-setup.sh --profile custom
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
OS_VARIANT_ID="$(. /etc/os-release 2>/dev/null && printf '%s' "${VARIANT_ID:-}" || true)"
# shellcheck source=/dev/null
OS_NAME="$(. /etc/os-release 2>/dev/null && printf '%s' "${PRETTY_NAME:-${NAME:-}}" || true)"
# shellcheck source=/dev/null
OS_VERSION_ID="$(. /etc/os-release 2>/dev/null && printf '%s' "${VERSION_ID:-}" || true)"
# shellcheck source=/dev/null
OS_UBUNTU_CODENAME="$(. /etc/os-release 2>/dev/null && printf '%s' "${UBUNTU_CODENAME:-}" || true)"
OS_NAME="${OS_NAME:-a system without /etc/os-release}"

if [[ $OS_ID == bazzite || $OS_VARIANT_ID == bazzite* ]] ||
   [[ -r /usr/share/ublue-os/image-info.json && "$(cat /usr/share/ublue-os/image-info.json 2>/dev/null || true)" == *'"image-name":"bazzite'* ]]; then
  OS_ID=bazzite
elif [[ $OS_ID == fedora && ( $OS_VARIANT_ID == silverblue || $OS_VARIANT_ID == kinoite || -e /run/ostree-booted ) ]]; then
  case "$OS_VARIANT_ID" in
    silverblue|kinoite) OS_ID="$OS_VARIANT_ID" ;;
    *) OS_ID=fedora-atomic ;;
  esac
fi

case "$OS_ID" in
  bazzite|silverblue|kinoite|fedora-atomic)
    if [[ $OS_ID != bazzite ]] && { ! command -v rpm-ostree >/dev/null 2>&1 || ! command -v rpm >/dev/null 2>&1; }; then
      echo "$OS_NAME detected, but rpm-ostree and rpm are required." >&2
      exit 1
    fi
    if [[ ! -r $SETUP_DIR/lib/common.sh || ! -r $SETUP_DIR/distros/bazzite.sh ]]; then
      echo "Missing lib/common.sh or distros/bazzite.sh next to linux-setup.sh." >&2
      echo "Extract the complete linux-setup archive and keep its folder structure intact." >&2
      exit 1
    fi
    # shellcheck source=lib/common.sh
    source "$SETUP_DIR/lib/common.sh"
    # shellcheck source=distros/bazzite.sh
    source "$SETUP_DIR/distros/bazzite.sh"
    ;;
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
  cachyos|arch|endeavouros)
    if ! command -v pacman >/dev/null 2>&1; then
      echo "$OS_NAME detected, but pacman is required." >&2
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
  ubuntu|linuxmint|pop)
    if ! command -v apt-get >/dev/null 2>&1 || ! command -v dpkg-query >/dev/null 2>&1; then
      echo "$OS_NAME detected, but apt-get and dpkg-query are required." >&2
      exit 1
    fi
    case "$OS_ID" in
      ubuntu)
        if [[ ! $OS_VERSION_ID =~ ^([0-9]+)\.([0-9]+)(\.[0-9]+)?$ ]] || (( 10#${BASH_REMATCH[1]} < 24 )); then
          echo "Ubuntu/Kubuntu 24.04 LTS or newer is required (found: $OS_NAME)." >&2
          exit 1
        fi ;;
      linuxmint)
        if [[ -z $OS_UBUNTU_CODENAME ]]; then
          echo "Ubuntu-based Linux Mint 22+ is required; LMDE (Debian edition) is not supported." >&2
          exit 1
        fi
        if [[ ! $OS_VERSION_ID =~ ^([0-9]+)(\.[0-9]+)?$ ]] || (( 10#${BASH_REMATCH[1]} < 22 )); then
          echo "Linux Mint 22 or newer is required (found: $OS_NAME)." >&2
          exit 1
        fi ;;
      pop)
        if [[ ! $OS_VERSION_ID =~ ^([0-9]+)\.([0-9]+)(\.[0-9]+)?$ ]] || (( 10#${BASH_REMATCH[1]} < 24 )); then
          echo "Pop!_OS 24.04 or newer is required (found: $OS_NAME)." >&2
          exit 1
        fi ;;
    esac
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
    echo "Supported: Fedora, Silverblue/Kinoite, Bazzite, CachyOS, Arch, EndeavourOS, Ubuntu/Kubuntu, Linux Mint (22+) and Pop!_OS (24.04+)." >&2
    echo "On Windows use windows/windows-setup.cmd." >&2
    exit 1
    ;;
esac

run_linux_setup "$@"
