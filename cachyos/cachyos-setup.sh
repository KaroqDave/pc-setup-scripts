#!/usr/bin/env bash
# CachyOS KDE: dev + local AI + gaming setup, the CachyOS side of fedora-setup.sh
# CachyOS already brings a tuned kernel, zram, its own Proton and most gaming
# packages. This script checks that, then adds what a fresh install leaves out:
#   the graphics stack for the card it finds (NVIDIA: module for every installed
#   kernel, CUDA/OpenCL, VA-API; AMD: firmware, Mesa and RADV), codecs, dev tools, Rust,
#   VS Code, Cursor, Claude Code, OpenCode, Codex CLI and gaming apps.
#   AMD CPUs get microcode. Named profiles require --rocm for AMD compute.
#   Optional X3D switching and Btrfs snapshots. Separate EAC v2 mode.
#   Checks GameMode sections, LAN rules and the Sunshine user service.
# It checks what is already set up first and only does what is missing, so it is
# safe to re-run at any time.
#
# Run as your normal user (not root):  bash cachyos-setup.sh
# Checks NVIDIA kernel modules, PCI binding, nvidia-smi and DRM modesetting.
# Skips VFIO-bound NVIDIA cards and stops for recognized legacy branches.
#   --diagnostics   save local setup, kernel and graphics details without sudo
#   Setup checks disk and network readiness and summarizes package changes.
#   --check         show what is installed/active and change nothing (no sudo needed)
#   --guide         only write the instructions file (no sudo needed)
#   --no-update     skip the full "pacman -Syu" at the start
#   --no-dev        skip dev tools, AMD ROCm and the AI coding CLIs
#   --no-gaming     skip gaming tools and 32-bit graphics packages
#   --eac           only check CachyOS EAC v2 prerequisites (read-only)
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

Default setup includes development, ROCm on AMD and gaming.
Minimal selects updates and drivers. Gaming adds codecs and games.
Developer adds tools. Workstation combines both. Add --rocm explicitly.
Individual package flags start from minimal unless a profile is supplied.
Use --apps-only with app flags. Use --drivers-only or --undo-x3d alone.
Preview, check and guide are separate modes. Rerun to resume after a stop.
  --preview --profile gaming --browsers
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
OS_NAME="${OS_NAME:-a system without /etc/os-release}"
if [[ $OS_ID != cachyos ]] || ! command -v pacman >/dev/null 2>&1; then
  echo "This script is made for CachyOS (this is: $OS_NAME)." >&2
  echo "On Fedora use fedora/fedora-setup.sh, on Windows windows/windows-setup.cmd." >&2
  exit 1
fi

die() { echo "$*" >&2; exit 1; }

overview() {
  printf 'CPU   %s\n' "$(awk -F ': ' '/^model name/{print $2; exit}' /proc/cpuinfo)"
  printf 'Board %s\n' "$(cat /sys/class/dmi/id/board_name 2>/dev/null || echo unverified)"
  awk '/MemTotal/{printf "RAM   %.1f GiB usable\n",$2/1048576}' /proc/meminfo
  lspci 2>/dev/null | grep -Ei 'VGA|3D controller|Display controller' || echo 'GPU names unverified'
  lsblk -d -o NAME,MODEL,SIZE,REV 2>/dev/null || echo 'Storage unverified'
}

config_path() {
  local leaf="${1#./}"
  [[ $leaf =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*\.json$ && ! -L $SETUP_DIR/$leaf ]] ||
    die "Use a regular JSON filename in the setup folder."
  printf '%s/%s' "$SETUP_DIR" "$leaf"
}

read_config() {
  python3 -I - "$1" <<'PYCFG'
import json, re, sys
def unique(pairs):
    if len(dict(pairs)) != len(pairs):
        sys.exit("Duplicate JSON key.")
    return dict(pairs)
try:
    with open(sys.argv[1], encoding="utf-8-sig") as f:
        data = f.read(16385)
    if len(data) > 16384:
        sys.exit("Configuration too large.")
    obj = json.loads(data, object_pairs_hook=unique)
except json.JSONDecodeError as error:
    sys.exit(f"Invalid JSON at line {error.lineno}, column {error.colno}.")
except (OSError, ValueError, RecursionError):
    sys.exit("Cannot read this profile. Choose a readable UTF-8 JSON file.")
if type(obj) != dict or set(obj) != {"profile", "options"} or type(obj["options"]) != list:
    sys.exit("Expected profile and options array.")
if obj["profile"] not in ("default","minimal","developer","gaming","workstation"):
    sys.exit("Unknown profile.")
print(obj["profile"])
for opt in obj["options"]:
    if type(opt) != str or not re.fullmatch(r"--[a-z][a-z0-9-]*|--lan=[0-9./]+", opt):
        sys.exit("Invalid option.")
    print(opt)
PYCFG
}

manage_profiles() {
  local path leaf action target reply index
  local -a files
  while true; do
    files=()
    echo 'Saved profiles'
    for path in "$SETUP_DIR"/*.json; do
      [[ -f $path && ! -L $path ]] || continue
      leaf=${path##*/}
      (config_path "$leaf") >/dev/null 2>&1 || continue
      read_config "$path" >/dev/null 2>&1 || continue
      files+=("$leaf")
      printf '%2d %s\n' "${#files[@]}" "$leaf"
    done
    if (( ! ${#files[@]} )); then echo 'No profiles. Use S in the selection menu to save one.'; return 1; fi
    read -r -p 'Profile number or B back: ' index || exit 0
    [[ $index != [bB] ]] || return 1
    [[ $index =~ ^[1-9][0-9]{0,5}$ ]] && (( index <= ${#files[@]} )) || continue
    leaf=${files[index-1]}
    path=$(config_path "$leaf") || continue
    # Revalidate the entire plan, including flag conflicts, before file operations.
    bash "$SCRIPT_PATH" --preview --config "$leaf" >/dev/null || continue
    read -r -p 'E load and edit, R rename, D delete, B back: ' action || exit 0
    case $action in
      e|E) PROFILE_FILE=$leaf; return 0 ;;
      r|R)
        read -r -p 'New JSON filename: ' reply || exit 0
        target=$(config_path "$reply") || continue
        if [[ -e $target || -L $target ]] || ! mv -nT -- "$path" "$target" || [[ -e $path ]]; then
          echo 'Could not rename. Choose an unused filename.'
        fi ;;
      d|D)
        read -r -p "Type $leaf to delete this profile: " reply || exit 0
        if [[ $reply == "$leaf" ]]; then rm -- "$path" || echo 'Could not delete profile.'; fi ;;
    esac
  done
}

MENU=false
if [[ ${1:-} == --menu ]]; then
  MENU=true
  (( $# == 1 )) || die "Use --menu alone."
  echo "PC setup $SETUP_VERSION"
  overview
  echo '1 Recommended gaming  2 Profile  3 Customize  4 Drivers  5 Apps'
  echo '6 Check  7 Diagnostics  8 Guide  9 Resume saved setup  M Saved profiles  H Health  Q Exit'
  read -r -p 'Choose: ' choice || exit 0
  case $choice in
    1) set -- --profile gaming ;;
    2) read -r -p 'minimal, gaming, developer, workstation or custom: ' choice
       set -- --profile "$choice" ;;
    3) set -- --profile minimal ;;
    4) set -- --drivers-only ;;
    5) set -- --apps-only ;;
    6) exec bash "$SCRIPT_PATH" --check ;;
    7) exec bash "$SCRIPT_PATH" --diagnostics ;;
    8) exec bash "$SCRIPT_PATH" --guide ;;
    9) set -- --profile custom ;;
    m|M) manage_profiles || exec bash "$SCRIPT_PATH" --menu
          set -- --config "$PROFILE_FILE" ;;
    h|H) exec bash "$SCRIPT_PATH" --health ;;
    *) exit 0 ;;
  esac
fi

# Render the same resolved selections used by preview and installation.
# Save only differences from the profile, including explicit opt-outs.
selection_menu() {
  local name mark choice token index file included
  local -a picks=("${app_names[@]}") args numbers
  if $ONLY_DRIVERS; then
    picks=()
  elif ! $ONLY_APPS; then
    picks+=(no-update sunshine lact snapshots x3d)
    apps[no-update]=false
    if ! $UPDATE; then apps[no-update]=true; fi
    apps[sunshine]=$SUNSHINE apps[lact]=$LACT apps[snapshots]=$SNAPSHOTS apps[x3d]=$X3D
  fi
  while true; do
    included=false
    args=(--profile "$PROFILE_NAME")
    printf '\nProfile %s   [x] included   [ ] skipped\n' "$PROFILE_NAME"
    if $ONLY_DRIVERS; then args+=(--drivers-only); echo 'Driver maintenance only.'
    elif $ONLY_APPS; then args+=(--apps-only); echo 'Apps and dependencies only.'
    else
      if ! $ALLOW_LAN; then args+=(--no-tuning); fi
      if [[ -n $LAN ]]; then args+=("--lan=$LAN"); echo "LAN sharing $LAN"; fi
    fi
    for index in "${!picks[@]}"; do
      name=${picks[index]}
      mark=' '
      if ${apps[$name]}; then mark=x; included=true; fi
      printf '%2d [%s] %-16s' "$((index+1))" "$mark" "$name"
      if (( (index+1)%3 == 0 )); then echo; fi
      if [[ ${apps[$name]} != "${defaults[$name]:-false}" ]]; then
        if ${apps[$name]}; then args+=("--$name"); else args+=("--no-$name"); fi
      fi
    done
    echo
    echo 'P Preview   C Check   D Diagnostics   S Save   R Run   B Back   Q Exit'
    read -r -p 'Action or numbers to toggle (e.g. 2 3): ' choice || exit 0
    if $ONLY_APPS && ! $included && [[ $choice == [pPcCdDsSrR] ]]; then
      echo 'Choose at least one app.'
      continue
    fi
    case $choice in
      p|P) bash "$SCRIPT_PATH" --preview "${args[@]}" || echo "Check the selections." ;;
      c|C) bash "$SCRIPT_PATH" --check "${args[@]}" || echo "Review missing or unverified items." ;;
      d|D) bash "$SCRIPT_PATH" --diagnostics "${args[@]}" || echo "Could not collect diagnostics." ;;
      s|S) read -r -p 'New filename (e.g. my-pc.json): ' file || exit 0
           bash "$SCRIPT_PATH" --export-config "$file" "${args[@]}" || echo "Could not save." ;;
      r|R) exec bash "$SCRIPT_PATH" "${args[@]}" ;;
      b|B) exec bash "$SCRIPT_PATH" --menu ;;
      q|Q) exit 0 ;;
      *)
        read -ra numbers <<< "$choice"
        for token in "${numbers[@]}"; do
          if [[ ! $token =~ ^[1-9][0-9]?$ ]] || (( token > ${#picks[@]} )); then
            echo "Choose a listed number or action."
            continue
          fi
          name=${picks[token-1]}
          if ${apps[$name]}; then apps[$name]=false; else apps[$name]=true; fi
          if [[ $name == x3d ]] && ${apps[x3d]}; then apps[gaming-tools]=true; fi
          if [[ $name == gaming-tools ]] && ! ${apps[gaming-tools]}; then apps[x3d]=false; fi
        done ;;
    esac
  done
}

# Read data only. The same allowlist and conflicts apply to files and CLI.
PROFILE_NAME="" CONFIG="" EXPORT_FILE="" MODE=apply
CLI=()
set_mode() {
  [[ $MODE == apply ]] || die "Choose one action."
  MODE=$1
}
while (( $# )); do
  case "$1" in
    --profile|--config|--export-config)
      [[ -n ${2:-} ]] || die "Missing value for $1."
      case "$1" in
        --profile) [[ -z $PROFILE_NAME ]] || die "Choose one profile."; PROFILE_NAME=$2 ;;
        --config) [[ -z $CONFIG ]] || die "Choose one config."; CONFIG="$(config_path "$2")" ;;
        --export-config) set_mode export; EXPORT_FILE="$(config_path "$2")" ;;
      esac
      shift ;;
    --check|--guide|--preview|--health|--diagnostics|--undo-x3d) set_mode "${1#--}" ;;
    *) CLI+=("$1") ;;
  esac
  shift
done
if [[ $MODE == health || $MODE == undo-x3d ]]; then
  [[ -z $CONFIG$PROFILE_NAME && ${#CLI[@]} == 0 ]] || die "Run --$MODE by itself."
fi
if [[ $PROFILE_NAME == custom ]]; then
  if [[ -z $CONFIG ]]; then CONFIG="$(config_path my-pc.json)"; fi
  PROFILE_NAME=""
fi
SAVED=()
if [[ -n $CONFIG ]]; then
  [[ -f $CONFIG ]] || die "Missing configuration."
  raw="$(read_config "$CONFIG"
)"
  mapfile -t lines <<< "$raw"
  PROFILE_NAME="${PROFILE_NAME:-${lines[0]}}"
  SAVED=("${lines[@]:1}")
fi
set -- "${SAVED[@]}" "${CLI[@]}"
MANUAL=false UPDATE=true ALLOW_LAN=true EAC=off X3D=false SNAPSHOTS=false
LAN="" SUNSHINE=false LACT=false ONLY_APPS=false ONLY_DRIVERS=false
NO_DEV=false NO_GAMING=false EXPLICIT_APP=false
dev_names=(dev-core python node rust vscode cursor claude opencode codex containers)
game_names=(steam heroic gaming-tools)
app_names=("${dev_names[@]}" rocm "${game_names[@]}" firefox chromium)
declare -A apps=() defaults=()
for arg in "$@"; do
  case "$arg" in
    --editors) apps[vscode]=true apps[cursor]=true; EXPLICIT_APP=true ;;
    --ai-tools) apps[claude]=true apps[opencode]=true apps[codex]=true; EXPLICIT_APP=true ;;
    --browsers) apps[firefox]=true apps[chromium]=true; EXPLICIT_APP=true ;;
    --dev-core|--python|--node|--rust|--containers|--rocm|--steam|--heroic|--gaming-tools)
      apps[${arg#--}]=true; EXPLICIT_APP=true ;;
    --vscode|--cursor|--claude|--opencode|--codex|--firefox|--chromium)
      apps[${arg#--}]=true; EXPLICIT_APP=true ;;
    --no-dev-core|--no-python|--no-node|--no-rust|--no-containers|--no-rocm)
      apps[${arg#--no-}]=false ;;
    --no-vscode|--no-cursor|--no-claude|--no-opencode|--no-codex|--no-firefox|--no-chromium)
      apps[${arg#--no-}]=false ;;
    --no-steam|--no-heroic|--no-gaming-tools)
      apps[${arg#--no-}]=false ;;
    --drivers-only) ONLY_DRIVERS=true; UPDATE=false ;;
    --apps-only) ONLY_APPS=true; UPDATE=false ;;
    --no-update) UPDATE=false ;;
    --no-dev) NO_DEV=true ;;
    --no-gaming) NO_GAMING=true ;;
    --no-tuning) ALLOW_LAN=false ;;
    --eac) EAC=enable ;;
    --x3d) X3D=true ;;
    --snapshots) SNAPSHOTS=true ;;
    --no-snapshots) SNAPSHOTS=false ;;
    --lan=*) LAN="${arg#*=}"; [[ -n $LAN ]] || die "Missing LAN subnet" ;;
    --sunshine) SUNSHINE=true ;;
    --lact) LACT=true ;;
    *) die "Unknown option: $arg" ;;
  esac
done
if [[ $EAC != off ]]; then
  [[ -z $CONFIG$PROFILE_NAME && $# == 1 && ( $MODE == apply || ( $MODE == check && $EAC == enable ) ) ]] ||
    die "Use EAC mode separately. Only --eac accepts --check."
fi
if $ONLY_DRIVERS && [[ $# != 1 || -n $PROFILE_NAME && $PROFILE_NAME != minimal ]]; then die "Use --drivers-only alone."; fi
if $ONLY_APPS && { $X3D || $SNAPSHOTS || $LACT || $SUNSHINE || [[ -n $LAN ]]; }; then die "Use --apps-only without system settings."; fi
if $EXPLICIT_APP || $ONLY_APPS || $ONLY_DRIVERS; then
  PROFILE_NAME="${PROFILE_NAME:-minimal}"
fi
CHECK_FLAGS=()
if [[ -n $PROFILE_NAME ]]; then CHECK_FLAGS+=(--profile "$PROFILE_NAME"); fi
CHECK_FLAGS+=("$@")
PROFILE_NAME="${PROFILE_NAME:-default}"
case $PROFILE_NAME in
  default|minimal|developer|gaming|workstation) ;;
  *) die "Unknown profile. See --help." ;;
esac
if [[ $PROFILE_NAME == default || $PROFILE_NAME == workstation || $PROFILE_NAME == developer ]]; then
  for name in "${dev_names[@]}"; do defaults[$name]=true; done
fi
if [[ $PROFILE_NAME == default ]]; then defaults[rocm]=true; fi
if [[ $PROFILE_NAME == default || $PROFILE_NAME == workstation || $PROFILE_NAME == gaming ]]; then
  for name in "${game_names[@]}"; do defaults[$name]=true; done
fi
if $NO_DEV; then
  for name in "${dev_names[@]}" rocm; do
    if ${apps[$name]:-false}; then die "Remove conflicting --no-dev."; fi
    apps[$name]=false
  done
fi
if $NO_GAMING; then
  for name in "${game_names[@]}"; do
    if ${apps[$name]:-false}; then die "Remove conflicting --no-gaming."; fi
    apps[$name]=false
  done
fi
selected_apps=()
for name in "${app_names[@]}"; do
  apps[$name]=${apps[$name]:-${defaults[$name]:-false}}
  if ${apps[$name]}; then selected_apps+=("$name"); fi
done
if $MENU; then selection_menu; exit; fi
if $ONLY_APPS && (( ! ${#selected_apps[@]} )); then die "Choose apps for --apps-only."; fi
CORE=${apps[dev-core]} PYTHON=${apps[python]} NODE=${apps[node]} RUST=${apps[rust]}
CONTAINERS=${apps[containers]} ROCM=${apps[rocm]}
STEAM=${apps[steam]} HEROIC=${apps[heroic]} GAMING=${apps[gaming-tools]}
CODECS=false
if ! $ONLY_APPS && [[ $PROFILE_NAME != minimal ]]; then CODECS=true; fi
if ! $GAMING && $X3D; then
  echo "--x3d requires gaming tools. Select --gaming-tools or a gaming profile." >&2
  exit 1
fi
if [[ -n $LAN ]]; then
  if ! $ALLOW_LAN; then echo "Cannot combine --lan and --no-tuning." >&2; exit 1; fi
  # Only accept a single private subnet, never a public or catch-all rule.
  LAN="$(python3 -I - "$LAN" <<'PYLAN'
from ipaddress import IPv4Network
import sys
try:
    net = IPv4Network(sys.argv[1])
    if not any(net.subnet_of(IPv4Network(r)) for r in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")):
        raise ValueError
except ValueError:
    sys.exit("Use a private IPv4 network, for example --lan=192.168.1.0/24")
print(net)
PYLAN
)"
fi

# Installers put their tools here; check them even in a shell that predates them.
export PATH="$HOME/.local/bin:$HOME/.opencode/bin:$HOME/.cargo/bin:$PATH"

if [[ $MODE == export ]]; then
  python3 -I - "$EXPORT_FILE" "$PROFILE_NAME" "$@" <<'PYSAVE'
import json, sys
data = json.dumps(dict(profile=sys.argv[2], options=sys.argv[3:]), indent=2)
if len(data) > 16384:
    sys.exit("Configuration too large to reload. Remove repeated options.")
try:
    with open(sys.argv[1], "x", encoding="utf-8") as f:
        f.write(data)
except FileExistsError:
    sys.exit("Profile already exists. Choose a new filename.")
except OSError:
    sys.exit("Cannot save the profile. Check free space and folder permissions.")
PYSAVE
  echo "Saved $EXPORT_FILE"
  exit
fi
printf -v VERIFY ' %q' "$SCRIPT_PATH" --check "${CHECK_FLAGS[@]}"
printf -v REFRESH ' %q' "$SCRIPT_PATH" --guide "${CHECK_FLAGS[@]}"
# The guide lives next to the script, so the folder stays complete.
GUIDE_FILE="$(dirname "$SCRIPT_PATH")/cachyos-setup-guide.txt"

STAGE=0
step() { STAGE=$((STAGE+1)); printf '\n\033[1;34m==> [%d] %s\033[0m\n' "$STAGE" "$*"; }
SKIPS=0
skip() { SKIPS=$((SKIPS + 1)); printf '    already done: %s\n' "$*"; }
note() { printf '    NOTE: %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

# Package helpers -----------------------------------------------------------
# pacman -T lists the names no installed package satisfies; "provides" count, so
# libva-mesa-driver is satisfied by mesa, which took it over.
pkg_ok()    { pacman -T "$@" >/dev/null 2>&1; }
# In a sync repo: by name (-Si, which never asks anything), else as something a
# repo package provides (-Sp resolves it; --noconfirm so it can't stop to ask).
pkg_avail() { pacman -Si "$1" >/dev/null 2>&1 || pacman -Sp --noconfirm "$1" </dev/null >/dev/null 2>&1; }
# Version of an installed package without epoch and pkgrel: 1:25.2.3-1 -> 25.2.3
pkg_ver()   { pacman -Q "$1" 2>/dev/null | awk '{print $2}' | sed 's/^[0-9]*://; s/-[^-]*$//' || true; }

# Installs only the packages that are missing. A name that no repo has (renamed,
# or dropped from CachyOS) is reported and skipped instead of stopping the run;
# --check then still shows the thing as MISSING.
need_pkgs() {
  local missing=() install=() p
  # pacman -T returns 127 for unsatisfied dependencies. Other errors must
  # not look like an empty list of missing packages.
  local result rc=0
  result="$(pacman -T "$@")" || rc=$?
  if (( rc != 0 && rc != 127 )) || { (( rc == 127 )) && [[ -z $result ]]; }; then
    echo "pacman could not check dependencies (exit $rc)." >&2
    return 1
  fi
  if [[ -n $result ]]; then mapfile -t missing <<< "$result"; fi
  if (( ${#missing[@]} == 0 )); then
    skip "packages ($*)"
    return 0
  fi
  for p in "${missing[@]}"; do
    if pkg_avail "$p"; then
      install+=("$p")
    else
      note "$p isn't in the repos, skipped"
      MANUAL=true
    fi
  done
  if (( ${#install[@]} > 0 )); then
    sudo pacman -S --needed --noconfirm "${install[@]}"
  fi
}

flathub_ready() {
  need_pkgs flatpak
  flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
}

# app_ok FLATPAK_ID PKG...: one of the packages or the Flatpak is installed.
app_ok() {
  local fp="$1" p; shift
  for p in "$@"; do pkg_ok "$p" && return 0; done
  have flatpak && flatpak info "$fp" >/dev/null 2>&1
}
# need_app LABEL FLATPAK_ID PKG...: from the repos if one of the packages is there,
# otherwise the Flatpak from Flathub.
need_app() {
  local label="$1" fp="$2" p; shift 2
  if app_ok "$fp" "$@"; then
    skip "$label"
    return 0
  fi
  for p in "$@"; do
    if pkg_avail "$p"; then
      sudo pacman -S --needed --noconfirm "$p"
      return 0
    fi
  done
  flathub_ready
  flatpak install --user -y flathub "$fp" || note "$label didn't install from Flathub either."
}

# CachyOS ships paru; yay works too. Both build as your user and call sudo themselves.
AUR_HELPER=""
for h in paru yay; do
  if have "$h"; then AUR_HELPER="$h"; break; fi
done
# need_aur LABEL COMMAND REPO_PKG AUR_PKG: from CachyOS's repos when they have it,
# otherwise built from the AUR.
need_aur() {
  local label="$1" cmd="$2" repo_pkg="$3" aur_pkg="$4"
  if have "$cmd"; then
    skip "$label"
  elif pkg_avail "$repo_pkg"; then
    sudo pacman -S --needed --noconfirm "$repo_pkg"
  else
    # Only now is an AUR helper needed; paru is in CachyOS's own repo.
    if [[ -z $AUR_HELPER ]]; then
      need_pkgs paru
      if have paru; then AUR_HELPER=paru; fi
    fi
    case $AUR_HELPER in
      paru|yay) aur_install "$aur_pkg" || note "$label didn't install from the AUR ($aur_pkg)." ;;
      *)        note "$label needs an AUR helper, and paru didn't install." ;;
    esac
  fi
}

# Isolate builds so concurrent paru or yay sessions keep their own files.
aur_install() (
  local cache
  cache="$(mktemp -d "$(dirname "$SCRIPT_PATH")/.aur-XXXXXXXX")" || return 1
  trap 'rm -rf -- "$cache"' EXIT
  export XDG_CACHE_HOME="$cache"
  # Keep the helper interactive so the user can inspect the build recipe.
  "$AUR_HELPER" -S --needed "$1"
)

# Verify the entire vendor bootstrap before executing any of it. A changed
# bootstrap needs a new reviewed hash. Keep the temporary file private.
verified_installer() (
  local url="$1" digest="$2" file
  shift 2
  file="$(mktemp "$(dirname "$SCRIPT_PATH")/.installer-XXXXXXXX")" || exit 1
  trap 'rm -f -- "$file"' EXIT
  curl --connect-timeout 15 --max-time 120 --retry 2 --proto '=https' --proto-redir '=https' -fsSL "$url" -o "$file" || exit 1
  if [[ $(sha256sum < "$file") != "$digest  -" ]]; then
    echo "Installer checksum changed at $url. Skipped. Check for a newer setup release." >&2
    exit 1
  fi
  "$1" "$file" "${@:2}"
)

# Writes stdin to a root-owned file. Returns 0 if the file changed, 1 if it was
# already correct, so callers can reload a service only when needed:
#   if put_file /etc/x.conf <<'EOF'; then reload; fi
#   put_file /etc/y.conf <<'EOF' || true
put_file() {
  local path="$1" mode="${2:-0644}" content
  content="$(cat; printf x)"
  if [[ -f $path && -r $path && ! -L $path && $(stat -c '%u:%g:%a' "$path") == "0:0:${mode#0}" ]] &&
     [[ "$(cat "$path"; printf x)" == "$content" ]]; then
    skip "$path"
    return 1
  fi
  if [[ -e $path || -L $path ]]; then
    echo "Existing file differs. Review $path before retrying." >&2
    exit 1
  fi
  # Callers use this function in conditionals, where Bash ignores errexit.
  if ! printf '%s' "${content%x}" | sudo install -D -m "$mode" -o root -g root /dev/stdin "$path"; then
    echo "Could not install $path" >&2
    exit 1
  fi
  return 0
}

# Facts the checks and the setup steps share ------------------------------
# The card to set up, from the PCI ids of the display devices (class 03xx), as the
# Windows and Fedora scripts do it. NVIDIA wins, so a Ryzen or Intel iGPU next to a
# GeForce card does not count. AMD next to Intel is either a Ryzen iGPU with an
# Arc card or an Intel iGPU with a Radeon: there the card the firmware starts the
# screen on (boot_vga) decides, except for a detected discrete Navi 48.
# Never choose a GPU assigned to a virtual machine as the host driver target.
NVIDIA_PCI=()
NV_LEGACY=""
scan_nvidia() {
  local d address name
  for d in /sys/bus/pci/devices/*; do
    [[ -r $d/class && $(<"$d/class") == 0x03* && $(<"$d/vendor") == 0x10de ]] || continue
    [[ ! -L $d/driver || $(readlink "$d/driver") != */vfio-pci ]] || continue
    address="${d##*/}"
    NVIDIA_PCI+=("$address")
    name="$(LC_ALL=C lspci -s "$address" 2>/dev/null || true)"
    # Do not try a Turing-or-newer stack on a known older architecture.
    if [[ $name =~ (GP|GM|GK|GF|GT|G)[0-9]{2,3}([A-Z]*[[:space:]]|$) ||
          $name =~ GeForce[[:space:]](GTX|GT)[[:space:]](10[0-9]{2}|[0-9]{3})[^0-9] ]]; then
      NV_LEGACY="$address"
    fi
  done
  if (( ${#NVIDIA_PCI[@]} )); then
    if pacman -Qq 2>/dev/null | grep -E '^nvidia-[0-9]+xx(-|$)' >/dev/null; then NV_LEGACY="installed legacy package"; fi
  fi
}
scan_nvidia

detect_gpu() {
  local d v ids="" boot=""
  for d in /sys/bus/pci/devices/*; do
    [[ -r $d/class && $(<"$d/class") == 0x03* ]] || continue
    v="$(<"$d/vendor")"
    ids+=" $v"
    if [[ -r $d/boot_vga && $(<"$d/boot_vga") == 1 ]]; then boot="$v"; fi
    if [[ $v == 0x1002 && $(<"$d/device") == 0x7550 ]]; then
      RADEON_PCI="${d##*/}"
    fi
  done
  if (( ${#NVIDIA_PCI[@]} )); then GPU=nvidia
  elif [[ -n $RADEON_PCI ]]; then GPU=amd
  elif [[ $ids == *0x1002* && $ids == *0x8086* ]]; then
    if [[ $boot == 0x8086 ]]; then GPU=intel; else GPU=amd; fi
  elif [[ $ids == *0x1002* ]]; then GPU=amd
  elif [[ $ids == *0x8086* ]]; then GPU=intel
  else GPU=other; fi
}
RADEON_PCI=""
detect_gpu
# STEAM_GPU: the graphics libraries Steam needs, installed before it so pacman
# never has to pick a Vulkan driver by itself. Without a known card (a VM, a
# server GPU) that's Mesa's software Vulkan, not some other vendor's driver.
case $GPU in
  nvidia) GPU_LABEL="NVIDIA (${NVIDIA_PCI[*]})";  STEAM_GPU=(lib32-nvidia-utils) ;;
  amd)
    GPU_LABEL="AMD"
    if [[ -n $RADEON_PCI ]]; then GPU_LABEL="AMD Navi 48 ($RADEON_PCI)"; fi
    STEAM_GPU=(lib32-mesa lib32-vulkan-radeon)
    ROCM_PACKAGES=(rocm-hip-runtime rocm-opencl-runtime rocminfo)
    ;;
  intel)  GPU_LABEL="Intel";   STEAM_GPU=(lib32-mesa lib32-vulkan-intel) ;;
  *)      GPU_LABEL="no NVIDIA, AMD or Intel graphics found"
          STEAM_GPU=(vulkan-swrast lib32-mesa lib32-vulkan-swrast) ;;
esac

# CachyOS's own dlss-swapper, if this release ships it; the script adds its copy otherwise.
CACHY_DLSS=/usr/bin/dlss-swapper

# Only the two-CCD X3D chips (7900X3D, 7950X3D, 9900X3D, 9950X3D) have the V-Cache
# driver that x3d-mode switches. One-CCD X3D chips need nothing extra.
x3d_cpu()      { [[ "$(grep -m1 '^model name' /proc/cpuinfo)" =~ [79]9[05]0X3D([^0-9A-Z]|$) ]]; }
cpu_name()     { grep -m1 '^model name' /proc/cpuinfo | sed 's/^[^:]*: *//'; }
x3d_active()   { compgen -G '/sys/bus/platform/drivers/amd_x3d_vcache/*/amd_x3d_mode'; }
amd_cpu()      { grep -q '^vendor_id[[:space:]]*:[[:space:]]*AuthenticAMD$' /proc/cpuinfo; }
x3d_gaming()   { $GAMING && $X3D && x3d_cpu; }
# Require the expected keys in the section GameMode actually reads.
x3d_section() {
  awk -v section="[$1]" -v first="$2" -v a="$3" -v second="$4" -v b="$5" '
    { sub(/^[[:space:]]+/, ""); sub(/[[:space:]]+$/, "") }
    /^[#;]/ { next }
    /^\[/ { current=$0; next }
    current == section && /=/ {
      key=$0; sub(/[[:space:]]*=.*/, "", key)
      sub(/^[^=]*=[[:space:]]*/, "")
      if (key == first)  { n++; if ($0 != a) bad=1 }
      if (key == second) { m++; if ($0 != b) bad=1 }
    }
    END { exit (bad || n != 1 || m != 1) }
  ' "$HOME/.config/gamemode.ini"
}
x3d_hooks() {
  x3d_section custom start '/usr/local/bin/x3d-mode game' end '/usr/local/bin/x3d-mode dev'
}
x3d_no_pinning() { x3d_section cpu pin_cores no park_cores no; }
x3d_helper() {
  [[ -f $1 && ! -L $1 && -x $1 && $(stat -c '%u:%g:%a' "$1") == 0:0:755 ]]
}
root_btrfs()   { [[ "$(findmnt -no FSTYPE /)" == btrfs ]]; }
hud_layer()    { local rt; rt="$(flatpak info --show-runtime com.heroicgameslauncher.hgl 2>/dev/null)" || return 0; printf '%s' "${rt##*/}"; }
flatpak_apps() { have flatpak && [[ -n "$(flatpak list --app --columns=application 2>/dev/null)" ]]; }

# Kernels: Arch-style packages replace a kernel in place, so after an update the
# running kernel's modules are gone until a reboot. Each installed kernel leaves a
# pkgbase file in its modules folder.
kernels() {  # prints "pkgbase version" per installed kernel
  local f
  for f in /usr/lib/modules/*/pkgbase; do
    [[ -e $f ]] && printf '%s %s\n' "$(<"$f")" "$(basename "$(dirname "$f")")"
  done
  return 0
}
kernel_names()     { kernels | awk '{print $1}' | paste -sd, - | sed 's/,/, /g'; }
running_kernel_ok() { [[ -e "/usr/lib/modules/$(uname -r)/pkgbase" ]]; }
running_kernel()    { cat "/usr/lib/modules/$(uname -r)/pkgbase" 2>/dev/null || echo "removed by an update"; }

# NVIDIA
nv_ver()        { pkg_ver nvidia-utils; }
nv_mod_for() {
  local required actual
  required="$(nv_ver)" && [[ -n $required ]] || return 1
  actual="$(modinfo -k "$1" -F version nvidia 2>/dev/null)" || return 1
  [[ $actual == "$required" ]]
}
nv_mod_open()   { [[ "$(modinfo -k "$1" -F license nvidia 2>/dev/null)" == *MIT* ]]; }
# The package that ships a kernel's NVIDIA module; nothing for a DKMS build.
nv_mod_owner()  {
  local f
  f="$(modinfo -k "$1" -n nvidia 2>/dev/null || true)"
  if [[ -n $f ]]; then pacman -Qqo "$f" 2>/dev/null || true; fi
}
# The repo package with a prebuilt module of the kind in use ($NV_FL) for a
# kernel: CachyOS names it linux-cachyos-nvidia-open, Arch nvidia-open(-lts).
nv_prebuilt_pkg() {
  local c
  for c in "$1-nvidia$NV_FL" "nvidia$NV_FL${1#linux}"; do
    if pkg_avail "$c"; then echo "$c"; return 0; fi
  done
  return 1
}
nv_mod_all() {
  local base ver seen=false
  while read -r base ver; do
    seen=true
    nv_mod_for "$ver" || return 1
  done < <(kernels)
  "$seen"
}
nv_flavour()    {
  case "$(modinfo -F license nvidia 2>/dev/null)" in
    *MIT*) echo "open kernel module" ;;
    "")    echo "no kernel module yet" ;;
    *)     echo "proprietary kernel module" ;;
  esac
}
gl_flatpak() {
  local v
  v="$(nv_ver)" && [[ $v =~ ^[0-9]+(\.[0-9]+)+$ ]] || return 1
  flatpak info "org.freedesktop.Platform.$1.nvidia-${v//./-}" 1.4
}

# Only an explicitly requested LAN rule needs the live firewall state.
ufw_status() {
  if [[ $MODE == apply ]]; then sudo env LC_ALL=C ufw status
  else LC_ALL=C ufw status; fi
}
ufw_on() {
  have ufw && ufw_status | grep '^Status: active' >/dev/null
}
firewalld_on()  { [[ "$(firewall-cmd --state 2>/dev/null)" == running ]]; }

repo_level() {
  if   grep -q '^\[cachyos-znver4\]' /etc/pacman.conf; then echo "built for Zen 4/5 (cachyos-znver4)"
  elif grep -q '^\[cachyos-v4\]' /etc/pacman.conf;     then echo "built for x86-64-v4 (cachyos-v4)"
  elif grep -q '^\[cachyos-v3\]' /etc/pacman.conf;     then echo "built for x86-64-v3 (cachyos-v3)"
  else echo "generic x86-64 builds"; fi
}
secure_boot_on() {
  local f=/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-e98c0e7ce1d0
  [[ -r $f ]] && [[ "$(od -An -tu1 -j4 -N1 "$f" | tr -d ' ')" == 1 ]]
}
bootloader() {
  if pkg_ok limine; then echo limine
  elif pkg_ok grub; then echo grub
  else echo other; fi
}
zram_info() {
  local f=/sys/block/zram0
  [[ -r $f/comp_algorithm ]] || { echo "not active"; return 0; }
  printf '%s, %s GiB\n' "$(grep -o '\[[^]]*\]' "$f/comp_algorithm" | tr -d '[]')" \
    "$(( $(cat "$f/disksize") / 1073741824 ))"
}
subid_ok()      { grep -q "^$USER:" /etc/subuid 2>/dev/null && grep -q "^$USER:" /etc/subgid 2>/dev/null; }
distrobox_ok()  { have distrobox && have podman && subid_ok; }

sunshine_unit() {
  local unit
  for unit in app-dev.lizardbyte.app.Sunshine.service sunshine.service; do
    if systemctl --user list-unit-files --no-legend "$unit" 2>/dev/null |
       awk -v unit="$unit" '$1 == unit { found=1 } END { exit !found }'; then
      echo "$unit"
      return 0
    fi
  done
  return 1
}
enable_sunshine() {
  local unit
  if unit="$(sunshine_unit)"; then
    systemctl --user enable "$unit"
  else
    note "Sunshine user service not found. Check the package instructions."
    MANUAL=true
  fi
}
check_sunshine() {
  local unit
  if ! unit="$(sunshine_unit)"; then
    absent "Sunshine user service"
  elif [[ $(systemctl --user is-enabled "$unit" 2>/dev/null) != enabled ]]; then
    absent "Sunshine user service disabled or unavailable ($unit)"
  elif systemctl --user -q is-failed "$unit"; then
    absent "Sunshine failed. Check systemctl --user status $unit"
  elif systemctl --user -q is-active "$unit"; then
    pass "Sunshine enabled and running"
  else
    pass "Sunshine enabled for next sign-in"
  fi
}
lan_ports() {
  LAN_PORTS=(5353/udp)
  if have kdeconnectd || pkg_ok kdeconnect; then LAN_PORTS+=(1714:1764/tcp 1714:1764/udp); fi
  if $STEAM; then LAN_PORTS+=(27031:27036/udp 27036:27037/tcp 27040/tcp); fi
  if $SUNSHINE; then LAN_PORTS+=(47984/tcp 47989/tcp 48010/tcp 47998:48000/udp); fi
}
lan_rule() {
  local port="${1%/*}"
  echo "rule family=ipv4 source address=$LAN port port=${port/:/-} protocol=${1#*/} accept"
}
unverified() { row UNVERIFIED "$1"; N_MISSING=$((N_MISSING + 1)); }
check_lan() {
  local p scope rule
  local -a query_flags
  lan_ports
  group "Sharing with $LAN"
  if firewalld_on; then
    for p in "${LAN_PORTS[@]}"; do
      rule="$(lan_rule "$p")"
      for scope in runtime permanent; do
        query_flags=()
        if [[ $scope == permanent ]]; then query_flags+=(--permanent); fi
        if firewall-cmd -q "${query_flags[@]}" --query-rich-rule="$rule" >/dev/null 2>&1; then
          pass "$scope $p from $LAN"
        elif (( $? == 1 )); then
          absent "$scope $p from $LAN"
        else
          unverified "Cannot query $scope firewalld rules. Check firewall-cmd as administrator."
          return
        fi
      done
    done
  elif have ufw; then
    local status
    if ! status="$(ufw_status 2>/dev/null)"; then
      unverified "Check sudo ufw status for $LAN (${LAN_PORTS[*]})"
    elif [[ $status != 'Status: active'* ]]; then
      absent "UFW inactive"
    else
      for p in "${LAN_PORTS[@]}"; do
        item "UFW $p from $LAN" awk -v p="$p" -v src="$LAN" \
          '$1 == p && $2 == "ALLOW" && $3 == src { ok=1 } END { exit !ok }' <<< "$status"
      done
    fi
  else
    absent "Active firewall for $LAN"
  fi
}

# Source-bound exceptions only. --lan has already validated the network.
fw_open() {
  local p rule changed=false
  [[ -n $LAN ]] || return 0
  if firewalld_on; then
    for p in "$@"; do
      rule="$(lan_rule "$p")"
      if ! sudo firewall-cmd -q --permanent --query-rich-rule="$rule"; then
        sudo firewall-cmd -q --permanent --add-rich-rule="$rule"
        changed=true
      fi
      # Reloading firewalld would discard unrelated runtime-only rules.
      if ! sudo firewall-cmd -q --query-rich-rule="$rule"; then
        sudo firewall-cmd -q --add-rich-rule="$rule"
        changed=true
      fi
    done
    if ! $changed; then skip "sharing with $LAN ($*)"; fi
  elif ufw_on; then
    for p in "$@"; do
      sudo ufw allow from "$LAN" to any port "${p%/*}" proto "${p#*/}" comment "PC setup LAN"
    done
  else
    echo "Cannot allow sharing with $LAN without an active firewall." >&2
    exit 1
  fi
}

# Status report -----------------------------------------------------------
NEXT_STEPS=()
N_OK=0 N_MISSING=0 N_REBOOT=0
row() {
  printf '  %-8s %s\n' "$1" "$2"
  case $1 in
    MISSING|UNVERIFIED|REBOOT) NEXT_STEPS+=("$1  $2") ;;
  esac
}
group()  { printf '\n %s\n' "$1"; }
pass()   { row OK "$1"; N_OK=$((N_OK + 1)); }
absent() { row MISSING "$1"; N_MISSING=$((N_MISSING + 1)); }
wait_reboot() { row REBOOT "$1"; N_REBOOT=$((N_REBOOT + 1)); }

# Module presence alone does not prove that the GPU is usable. Check PCI
# binding and the management library independently, including hybrid laptops.
nvidia_runtime() {
  local address binding version installed="" metrics="" row_text modeset
  if [[ -n $NV_LEGACY ]]; then
    unverified "Legacy NVIDIA hardware or driver ($NV_LEGACY). Select the supported branch manually."
  fi
  version="$(cat /sys/module/nvidia/version 2>/dev/null || true)"
  if [[ -n $version ]]; then
    installed="$(nv_ver 2>/dev/null)" || installed=""
    if [[ ! $installed =~ ^[0-9]+([.][0-9]+)+$ ]]; then
      unverified "Cannot determine installed NVIDIA library version."
    elif [[ $version == "$installed" ]]; then pass "Loaded NVIDIA $version matches installed libraries"
    else wait_reboot "Loaded NVIDIA $version differs from installed libraries. Verify after reboot."; fi
    if have nvidia-smi; then
      metrics="$(timeout 8s nvidia-smi --query-gpu=pci.bus_id,name,driver_version,memory.total,temperature.gpu \
        --format=csv,noheader,nounits 2>/dev/null)" || metrics=""
    fi
  else
    absent "NVIDIA module not loaded. Check Secure Boot and kernel modules."
  fi
  for address in "${NVIDIA_PCI[@]}"; do
    binding="$(readlink "/sys/bus/pci/devices/$address/driver" 2>/dev/null || true)"
    binding="${binding##*/}"
    if [[ $binding != nvidia ]]; then
      absent "NVIDIA $address uses ${binding:-no driver} (expected nvidia). Check after reboot."
      continue
    fi
    pass "NVIDIA $address bound to nvidia"
    # nvidia-smi pads the PCI domain to eight hex digits. Match the entire BDF.
    row_text="$(awk -F ', *' -v pci="$address" -v ver="$version" '
      $1 ~ /^0000[[:xdigit:]]{4}:/ { $1=substr($1,5) }
      tolower($1)==tolower(pci) && ("v" $3)==("v" ver) && NF==5 {print $2 ", " $3 ", " $4 " MiB, " $5 " C"}' <<< "$metrics")"
    if [[ -n $row_text ]]; then pass "nvidia-smi $address $row_text"
    elif [[ -n $version && $version == "$installed" ]]; then unverified "nvidia-smi could not verify $address. Check the driver and utilities."
    else row INFO "Recheck nvidia-smi after loading matching modules."; fi
  done
  modeset="$(cat /sys/module/nvidia_drm/parameters/modeset 2>/dev/null || true)"
  case "$modeset" in
    Y|1) pass "NVIDIA DRM modesetting enabled" ;;
    N|0) row INFO "NVIDIA DRM modesetting disabled. Check Wayland support." ;;
    *) row INFO "NVIDIA DRM modesetting unverified" ;;
  esac
}

if [[ $MODE == health ]]; then
  overview
  if command -v mokutil >/dev/null; then mokutil --sb-state || echo "Secure Boot unverified"; fi
  if [[ -r /sys/class/tpm/tpm0/tpm_version_major ]]; then
    echo "TPM version $(cat /sys/class/tpm/tpm0/tpm_version_major)"
  else echo "TPM unverified"; fi
  if command -v kscreen-doctor >/dev/null; then kscreen-doctor -o || echo "Displays unverified"; fi
  if [[ -r /sys/devices/system/cpu/amd_pstate/prefcore ]]; then
    echo "AMD preferred cores $(cat /sys/devices/system/cpu/amd_pstate/prefcore)"
  else echo "AMD preferred core support unverified"; fi
  if [[ -d /sys/class/bluetooth/hci0 ]]; then echo "Bluetooth controller detected"
  else echo "Bluetooth controller unverified"; fi
  for sensor in /sys/class/nvme/nvme*/device/hwmon/hwmon*/temp1_input /sys/class/nvme/nvme*/hwmon*/temp1_input; do
    if [[ -r $sensor ]]; then awk '{printf "NVMe temperature %.1f C\n",$1/1000}' "$sensor"; fi
  done
  echo "Verify memory speed, EXPO and preferred cores in firmware."
  if [[ $GPU == nvidia ]]; then
    nvidia_runtime
    (( N_MISSING == 0 )) || exit 1
  fi
  exit 0
fi

# item LABEL TEST...: the test passes or the thing is missing.
item() {
  local label="$1"; shift
  if "$@" >/dev/null 2>&1; then
    pass "$label"
  elif [[ $MODE == preview ]]; then
    case "$1" in
      rpm|pkg_ok|flatpak|app_ok|have|distrobox_ok|gl_flatpak|rust_components) INSTALL_COUNT=$((INSTALL_COUNT + 1)); absent "$label (install or repair)" ;;
      *) absent "$label (check or configure)" ;;
    esac
  else
    absent "$label"
  fi
}

eac_check() {
  N_OK=0 N_MISSING=0
  group "Easy Anti-Cheat Linux v2 (current boot)"
  item "CachyOS EAC setup tool" have eac-setup
  item "CachyOS EAC status tool" have eac-status
  item "Dedicated EAC kernel installed" pkg_ok linux-cachyos-eac
  item "Booted into CachyOS EAC" grep -qx linux-cachyos-eac "/usr/lib/modules/$(uname -r)/pkgbase"
  item "Secure Boot enabled" secure_boot_on
  item "TPM 2.0" grep -qx 2 /sys/class/tpm/tpm0/tpm_version_major
  item "IOMMU" compgen -G '/sys/class/iommu/*'
  note "Read https://wiki.cachyos.org/configuration/easy_anti_cheat/ first."
  note "Use sudo eac-status in the EAC boot entry for the full check."
  (( N_MISSING == 0 ))
}

# extra LABEL HINT TEST...: optional, so never counted as missing.
extra() {
  local label="$1" hint="$2"; shift 2
  if "$@" >/dev/null 2>&1; then row OK "$label"; else row off "$label ($hint)"; fi
}

# Use the account default, even when setup is launched inside a Rust project.
rust_components() {
  local mode="$1" toolchain installed c
  local -a missing=()
  have rustup || return 1
  if [[ $mode == check && ! -f ${RUSTUP_HOME:-$HOME/.rustup}/settings.toml ]]; then return 1; fi
  if ! toolchain=$(rustup default 2>&1); then
    if [[ $mode != install || $toolchain != *'no default toolchain'* ]]; then
      echo "$toolchain" >&2
      return 1
    fi
    rustup default stable || return 1
    toolchain=$(rustup default) || return 1
  fi
  toolchain=${toolchain% (default)}
  [[ -n $toolchain && $toolchain != -* && $toolchain != *$'\n'* ]] || return 1
  installed=$(RUSTUP_AUTO_INSTALL=0 rustup component list --toolchain "$toolchain" --installed) || return 1
  for c in rustc cargo rust-analyzer clippy rustfmt; do
    if ! grep -Eq "^$c(-|$)" <<< "$installed"; then missing+=("$c"); fi
  done
  if (( ${#missing[@]} )); then
    [[ $mode == install ]] || return 1
    rustup component add --toolchain "$toolchain" "${missing[@]}"
  elif [[ $mode == install ]]; then
    skip "Rust components for $toolchain"
  fi
}

needs_flatpak_gl() {
  [[ $GPU == nvidia ]] && ! $ONLY_DRIVERS || return 1
  if ! $ONLY_APPS; then flatpak_apps; return; fi
  if $HEROIC && flatpak info com.heroicgameslauncher.hgl >/dev/null 2>&1; then return 0; fi
  if $GAMING; then
    local id
    for id in net.davidotek.pupgui2 com.github.Matoking.protontricks com.dec05eba.gpu_screen_recorder; do
      if flatpak info "$id" >/dev/null 2>&1; then return 0; fi
    done
  fi
  return 1
}

report() {
  INSTALL_COUNT=0 NEXT_STEPS=()
  N_OK=0 N_MISSING=0 N_REBOOT=0
  printf ' %s, kernel %s (%s)\n' "$OS_NAME" "$(uname -r)" "$(running_kernel)"
  printf ' CPU: %s\n Graphics set up for: %s\n' "$(cpu_name)" "$GPU_LABEL"

  if ! $ONLY_APPS; then
    group "Base system"
    if amd_cpu; then
      item "AMD CPU microcode package" pkg_ok amd-ucode
      if [[ -r /sys/devices/system/cpu/amd_pstate/status ]]; then
        row INFO "AMD P-State: $(</sys/devices/system/cpu/amd_pstate/status)"
      fi
    fi
    if running_kernel_ok; then pass "Running an installed kernel"
    else wait_reboot "Running an installed kernel (it was updated)"; fi
    row INFO "Packages: $(repo_level)"
    row INFO "Kernels: $(kernel_names), boot loader: $(bootloader)"
    if secure_boot_on; then row INFO "Secure Boot: on"; else row INFO "Secure Boot: off"; fi
    row INFO "AUR helper: ${AUR_HELPER:-none (paru is added when an AUR package is needed)}"

    case $GPU in
      nvidia)
        group "NVIDIA $(nv_ver) ($(nv_flavour))"
        nvidia_runtime
        item "Matching module for every kernel" nv_mod_all
        while read -r base ver; do
          if ! nv_mod_for "$ver"; then
            if [[ $base == linux-cachyos-eac ]]; then row INFO "Check signed EAC modules with eac-setup."
            else row INFO "Missing or mismatched NVIDIA module for $base ($ver). Check headers and DKMS."; fi
          fi
        done < <(kernels)
        item "CUDA and OpenCL" pkg_ok nvidia-utils opencl-nvidia
        item "Vulkan diagnostic tools" pkg_ok vulkan-tools
        item "Video acceleration (VA-API)" pkg_ok libva-nvidia-driver
        ;;
      amd)
        group "AMD graphics (Mesa $(pkg_ver mesa))"
        # The Ryzen iGPU can load amdgpu even when the discrete GPU is unbound.
        if [[ -n $RADEON_PCI ]]; then
          item "Navi 48 bound to amdgpu" test -d "/sys/bus/pci/drivers/amdgpu/$RADEON_PCI"
        else
          item "amdgpu kernel driver loaded" test -d /sys/module/amdgpu
        fi
        item "AMD GPU firmware" pkg_ok linux-firmware-amdgpu
        item "Mesa OpenGL" pkg_ok mesa
        item "Vulkan diagnostic tools" pkg_ok vulkan-tools
        item "Vulkan driver (RADV)" pkg_ok vulkan-radeon
        item "Video acceleration (VA-API)" pkg_ok libva-mesa-driver
        ;;
      intel)
        group "Intel graphics (Mesa $(pkg_ver mesa))"
        item "Vulkan driver (ANV)" pkg_ok vulkan-intel
        item "Video acceleration (VA-API)" pkg_ok intel-media-driver
        ;;
      *)
        group "Graphics"
        row INFO "No NVIDIA, AMD or Intel graphics found: Mesa is used as it is"
        ;;
    esac
  fi
  if needs_flatpak_gl; then
    item "Flatpak GL runtime matches the driver" gl_flatpak GL
    item "Flatpak 32-bit GL runtime matches the driver" gl_flatpak GL32
  fi
  if $ROCM && [[ $GPU != amd && $PROFILE_NAME != default ]]; then
    unverified "ROCm requires a primary AMD GPU"
  fi
  if $ROCM && [[ $GPU == amd ]]; then
    item "ROCm runtime (HIP, OpenCL)" pkg_ok "${ROCM_PACKAGES[@]}"
    if [[ ! -r /dev/kfd || ! -w /dev/kfd ]]; then
      row INFO "ROCm needs access to /dev/kfd. Check rocminfo after reboot."
    fi
  fi

  if $CODECS; then
    group "Codecs"
    item "ffmpeg" pkg_ok ffmpeg
    item "GStreamer plugins" pkg_ok gst-libav gst-plugins-good gst-plugins-bad gst-plugins-ugly
  fi
  if $CORE; then
    item "Compiler toolchain" pkg_ok base-devel clang cmake ninja
    item "GitHub CLI" have gh
  fi
  if $PYTHON; then
    item "Python with uv" have uv
    item "Python + pip" pkg_ok python python-pip
  fi
  if $NODE; then
    item "Node.js and npm" pkg_ok nodejs npm
  fi
  if $RUST; then
    item "Rust (rustup) default toolchain, Cargo, analyzer, Clippy and rustfmt" rust_components check
  fi
  if $CONTAINERS; then
    item "Distrobox with rootless Podman" distrobox_ok
  fi
  if ${apps[vscode]}; then item "VS Code" have code; fi
  if ${apps[cursor]}; then item "Cursor" have cursor; fi
  if ${apps[claude]}; then item "Claude Code" have claude; fi
  if ${apps[opencode]}; then item "OpenCode" have opencode; fi
  if ${apps[codex]}; then item "Codex CLI" have codex; fi
  if ${apps[firefox]}; then item "Firefox" pkg_ok firefox; fi
  if ${apps[chromium]}; then item "Chromium" pkg_ok chromium; fi

  if $STEAM; then
    item "Steam" pkg_ok steam
    item "32-bit graphics libraries for Steam" pkg_ok "${STEAM_GPU[@]}"
  fi
  if $HEROIC; then
    item "Heroic" app_ok com.heroicgameslauncher.hgl heroic-games-launcher heroic-games-launcher-bin
    if [[ -n "$(hud_layer)" ]]; then
      item "MangoHud for Heroic (Flatpak)" flatpak info org.freedesktop.Platform.VulkanLayer.MangoHud "$(hud_layer)"
    fi
  fi
  if $GAMING; then
    group "Gaming"
    item "Proton-CachyOS" pkg_ok proton-cachyos
    item "GameMode 64-bit + 32-bit" pkg_ok gamemode lib32-gamemode
    item "MangoHud 64-bit + 32-bit" pkg_ok mangohud lib32-mangohud
    item "gamescope" pkg_ok gamescope
    item "Lutris" pkg_ok lutris
    item "GOverlay" pkg_ok goverlay
    item "ProtonUp-Qt" app_ok net.davidotek.pupgui2 protonup-qt
    item "Protontricks" app_ok com.github.Matoking.protontricks protontricks
    item "GPU Screen Recorder" app_ok com.dec05eba.gpu_screen_recorder gpu-screen-recorder-ui gpu-screen-recorder-gtk
    if [[ $GPU == nvidia ]]; then item "dlss-swapper" have dlss-swapper; fi
    if [[ -e /dev/ntsync ]]; then row INFO "ntsync device available"; fi
    if x3d_gaming; then
      item "GameMode switches X3D mode on start and exit" x3d_hooks
      item "GameMode leaves all cores available" x3d_no_pinning
    fi
  fi

  if x3d_gaming; then
    group "Ryzen X3D"
    item "x3d-mode helper" x3d_helper /usr/local/bin/x3d-mode
    item "x3d-mode setter" x3d_helper /usr/local/libexec/x3d-mode-set
    row INFO "Check the two passwordless X3D commands separately with sudo -l."
    item "X3D driver active (BIOS CPPC = Driver)" x3d_active
  fi

  group "Storage"
  if systemctl -q is-active fstrim.timer; then row INFO "Periodic SSD TRIM active"
  else row INFO "Check discard mount options or fstrim.timer for SSD TRIM"; fi
  row INFO "zram swap: $(zram_info)"

  if $SNAPSHOTS; then
    group "Snapshots"
    if root_btrfs; then
      item "snapper root config" test -e /etc/snapper/configs/root
      item "Snapshot before and after each pacman run (snap-pac)" pkg_ok snap-pac
      item "Btrfs Assistant" pkg_ok btrfs-assistant
    else
      row INFO "The system isn't on Btrfs, so there are no snapshots"
    fi
  fi

  group "Optional"
  if $SUNSHINE; then item "Sunshine game streaming" have sunshine
  else extra "Sunshine game streaming" "add with --sunshine" have sunshine; fi
  if $SUNSHINE; then check_sunshine; fi
  if [[ -n $LAN ]]; then check_lan; fi
  if $LACT; then
    item "LACT GPU control" have lact
    item "LACT service running" systemctl -q is-active lactd
  else
    extra "LACT GPU control" "add with --lact" have lact
  fi

  printf '\n Summary: %d OK, %d missing or unverified, %d waiting for a reboot\n' "$N_OK" "$N_MISSING" "$N_REBOOT"
  if [[ $MODE == preview ]]; then
    printf 'Plan: %d install or repair, %d other checks to resolve, %d unchanged.\n' \
      "$INSTALL_COUNT" "$((N_MISSING - INSTALL_COUNT))" "$N_OK"
  elif (( ${#NEXT_STEPS[@]} )); then
    echo 'Next steps'
    printf '  %s\n' "${NEXT_STEPS[@]}"
    if (( N_REBOOT )); then echo 'Resolve outstanding driver issues before rebooting, then check again.'; fi
    if (( N_MISSING )); then echo 'Review failed checks, resolve manual steps and rerun the same selection.'; fi
    if [[ ${NEXT_STEPS[*]} == *'Rust (rustup)'* ]]; then
      echo 'Check rustup default and rerun --apps-only --rust for missing components.'
    fi
    if [[ ${NEXT_STEPS[*]} == *'Flatpak'* ]]; then echo 'Update Flatpak runtimes and retry after Flathub publishes matching drivers.'; fi
    if [[ ${NEXT_STEPS[*]} == *'X3D driver'* ]]; then echo 'Check BIOS CPPC Dynamic Preferred Cores is set to Driver.'; fi
  fi
}

# Instructions file --------------------------------------------------------
write_guide() {
  local protontricks="protontricks --gui"
  if ! pkg_ok protontricks && have flatpak && flatpak info com.github.Matoking.protontricks >/dev/null 2>&1; then
    protontricks="flatpak run com.github.Matoking.protontricks --gui"
  fi
  {
    printf 'CACHYOS SETUP GUIDE\n'
    printf 'Written by cachyos-setup.sh on %s\n' "$(date '+%Y-%m-%d %H:%M')"
    printf 'Refresh this file:  bash%s\n' "$REFRESH"
    echo "Setup $SETUP_VERSION, profile $PROFILE_NAME"
    show_plan | fold -s -w 80
    echo "Graphics: $GPU_LABEL"
    if $STEAM; then echo 'Open Steam once to finish its runtime setup.'; fi
    if $HEROIC; then echo 'Check the game runner and MangoHud settings in Heroic.'; fi
    if $ROCM && [[ $GPU == amd ]]; then echo 'Run rocminfo after reboot to check local GPU compute access.'; fi
    if $CONTAINERS; then echo 'Run podman info to check your rootless container setup.'; fi
    if $X3D && x3d_cpu; then echo 'Verify GameMode hooks with gamemoded -t.'; fi
    echo 'The reference sections below also cover optional components.'
    echo 'Use --diagnostics with your selections for a local archive of checks,'
    echo 'kernel graphics messages and hardware details. Review it before sharing.'
    echo 'Delete the diagnostics archive in this folder when finished.'
    cat <<'PROFILE_HELP'
Profiles and maintenance
  Use --version to identify the release. Keep VERSION.txt with setup.
  In --menu, [x] marks included apps. Enter one or more numbers to toggle.
  P previews, C checks, D collects diagnostics, S saves and B goes back.
  Choose M at the main menu to edit, rename or delete local JSON profiles.
  Save edits under a new name. Choose at least one app in the Apps menu.
  Recheck outstanding items after reboot.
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
  --rust checks the default rustup toolchain, including Cargo, Clippy,
  rustfmt and rust-analyzer. Setup selects stable if no default is set.
  --preview prints a plan without sudo or installation. --health displays
  local hardware details. Rerun the same command after an interruption.
  --export-config my-pc.json saves options only. Load with --profile custom
  or --config my-pc.json. Use Python 3 and a new filename in this folder.
  To save X3D switching, add --profile gaming --x3d when exporting.
  Review the saved choices with --preview --profile custom.
  --undo-x3d checks cachyos-x3d-files.txt and removes unchanged files
  created by --x3d. Keep the record. Review edited files manually.
  Reboot after undo. Other settings, apps, drivers and updates stay in place.
PROFILE_HELP
    echo 'Setup checks free space, DNS and package tools before installing.'
    echo 'The final package counts include dependencies and system upgrades.'
    printf 'Check the system:   bash%s\n' "$VERIFY"
    echo 'NVIDIA module versions must match the installed driver before reboot.'
    echo 'Diagnostics omit boot command lines. Review the archive before sharing.'
    printf 'Written for: %s\nGraphics: %s\n' "$(cpu_name)" "$GPU_LABEL"
    local s2="GameMode" s5="Upscaling"
    if x3d_gaming; then s2="GameMode and X3D"; fi
    case $GPU in
      nvidia) s5="DLSS and Smooth Motion" ;;
      amd)    s5="FSR upscaling" ;;
    esac
    printf '\nCONTENTS\n'
    printf '  %-29s%3s %s\n' \
      "1. Steam launch options" 8. "GPU Screen Recorder" \
      "2. $s2"                  9. "LACT (optional)" \
      "3. MangoHud"             10. "Sunshine (optional)" \
      "4. GOverlay"             11. "Snapshots and disk checks" \
      "5. $s5"                  12. "Updates and graphics drivers" \
      "6. Proton, ntsync and HDR" 13. "Anti-cheat" \
      "7. Other game tools"     14. "System settings and how to undo them" \
      ""                        15. "Dev tools, AUR and Distrobox" \
      ""                        16. "Controllers" \
      ""                        17. "Current system state"
    cat <<'EOF'


1. STEAM LAUNCH OPTIONS
-----------------------
Where: right-click a game > Properties > General > Launch Options.
First time only: Steam > Settings > Compatibility > enable Steam Play for all
titles, and pick proton-cachyos as the default tool. CachyOS installs it from
its own repo and updates it with the system.

Order matters: VARIABLES first, then tools, then %command% last.

  Everyday:
    gamemoderun mangohud %command%

EOF
    case $GPU in
      nvidia) cat <<'EOF'
  Games with DLSS:
    gamemoderun mangohud dlss-swapper %command%

  Confirm which DLSS is running (Proton-CachyOS or GE-Proton):
    PROTON_DLSS_INDICATOR=1 gamemoderun mangohud dlss-swapper %command%

EOF
      ;;
      amd)
        if [[ -n $RADEON_PCI ]]; then
          printf '  If a Vulkan game uses the Ryzen iGPU, select the Radeon for that game:\n'
          printf '    DRI_PRIME=pci-%s! gamemoderun mangohud %%command%%\n\n' "${RADEON_PCI//[:.]/_}"
        fi
        cat <<'EOF'
  Games with FSR 3.1, upgraded to FSR 4 (section 5):
    PROTON_FSR4_UPGRADE=1 gamemoderun mangohud %command%

EOF
      ;;
    esac
    cat <<'EOF'
  Native Wayland window (Proton-CachyOS or GE-Proton):
    PROTON_ENABLE_WAYLAND=1 gamemoderun mangohud %command%

  Through gamescope at your monitor's native mode:
    gamemoderun gamescope -W 3840 -H 2160 -r 240 -f --adaptive-sync --mangoapp -- %command%

  Render at 1440p and upscale with gamescope:
    gamemoderun gamescope -W 3840 -H 2160 -w 2560 -h 1440 -r 240 -f -F fsr --mangoapp -- %command%

Put your monitor's resolution and refresh rate in for 3840, 2160 and 240.


EOF
    if x3d_gaming; then cat <<'EOF'
2. GAMEMODE AND X3D
-------------------
"gamemoderun" does the following while a game runs, then undoes it on exit:
  - switches the X3D CPU to cache mode (x3d-mode game)
  - sets the CPU governor to performance

Set CPPC Dynamic Preferred Cores to Driver in the BIOS. If the driver is
inactive, reboot and rerun setup. While a game is running:
  gamemoded -s      should say "gamemode is active"
  x3d-mode          should say "x3d-mode: cache"

Manual control:
  x3d-mode          show the current mode
  x3d-mode game     cache mode, best for most games
  x3d-mode dev      frequency mode, best for compiling and general work

Cache mode is a preference. The CPU favours the V-Cache cores, but a busy game
can still use the others. Core pinning is off, so games get every thread. On
the 9950X3D, Helldivers 2 ran more stably that way: pinned to the 16 V-Cache
threads, GPU usage kept dropping.

Settings file: ~/.config/gamemode.ini
To try pinning, change the line to the V-Cache threads and compare: 16 cores
(7950X3D, 9950X3D) pin_cores=0-7,16-23, 12 cores (7900X3D, 9900X3D)
pin_cores=0-5,12-17. To turn it off again, set pin_cores=no. Don't just delete
the line: GameMode pins by default, so it would fall back to guessing the cores.

CachyOS also ships "game-performance", which only raises the power profile
while a game runs. GameMode does that too and also switches the X3D mode, so
use gamemoderun and leave game-performance out.
EOF
    else cat <<'EOF'
2. GAMEMODE
-----------
"gamemoderun" sets the CPU governor to performance while a game runs, then
undoes it on exit.

Check that it works, while a game is running:
  gamemoded -s      should say "gamemode is active"

Settings file: ~/.config/gamemode.ini (not written by the script; the example
with every option is /usr/share/gamemode/gamemode.ini).

CachyOS also ships "game-performance", which raises the power profile while a
game runs (game-performance %command%). It does the same job, so use one of the
two, not both.
EOF
    fi
    cat <<'EOF'


3. MANGOHUD
-----------
The in-game overlay for FPS, frametimes, temperatures and usage.

Default keys:
  Right Shift + F12    show/hide the overlay
  Right Shift + F10    next preset
  Left Shift + F1      cycle the FPS limit
  Left Shift + F2      start/stop logging performance to a file
  Left Shift + F4      reload the config

Config, highest priority first:
  ~/.config/MangoHud/<application_name>.conf     one game only
  ~/.config/MangoHud/MangoHud.conf               all games
All options with explanations: /usr/share/doc/mangohud/MangoHud.conf.example
GOverlay (next section) edits all of this with a GUI.

Setup leaves your MangoHud layout alone. Use GOverlay to change it.


4. GOVERLAY
-----------
A GUI for MangoHud, vkBasalt (sharpening and other effects) and OptiScaler
(upscaler and frame generation swapping). Start it from the application menu.

  - For one game: select the game. It gets its own config folder, and GOverlay
    shows a launch command ending in %command%.
  - Paste that into Steam's Launch Options, with gamemoderun in front:
      gamemoderun <the command GOverlay shows>
  - OptiScaler copies files into the game folder, so avoid it in online games
    with anti-cheat.


EOF
    case $GPU in
    nvidia)
      cat <<'EOF'
5. DLSS AND SMOOTH MOTION
-------------------------
"dlss-swapper" is a small wrapper you add per game. It selects the latest DLSS
Super Resolution and Ray Reconstruction presets and turns on the frame
generation override. Those work with any Proton.
EOF
      if [[ -x $CACHY_DLSS ]]; then cat <<'EOF'
It comes with CachyOS. Proton-CachyOS and GE-Proton can also download newer
DLSS files: put PROTON_DLSS_UPGRADE=1 in front if the indicator (step 3 below)
shows an old version. Other Proton builds ignore that variable.
EOF
      else cat <<'EOF'
This CachyOS release doesn't ship one, so the script installed its own copy in
/usr/local/bin. It also sets PROTON_DLSS_UPGRADE=1, which makes Proton-CachyOS
and GE-Proton download newer DLSS files. Other Proton builds ignore that.
EOF
      fi
      cat <<'EOF'

How to use it:
  1. Pick Proton-CachyOS or GE-Proton:
     Properties > Compatibility > Force a specific tool.
  2. Launch options:  gamemoderun mangohud dlss-swapper %command%
  3. To confirm, add PROTON_DLSS_INDICATOR=1 in front. A small DLSS text overlay
     shows in-game. Remove the variable afterwards.

Try it on single-player games first. It changes DLSS files, and how anti-cheat
reacts to that varies by game.

NVIDIA Smooth Motion is frame generation built into the driver, for games
without DLSS Frame Generation. It adds one generated frame between each pair of
rendered frames. That looks smoother, but it doesn't make the game respond
faster. It works with Vulkan, which covers most Windows games running through
Proton.

Launch options, per game:
  NVPRESENT_ENABLE_SMOOTH_MOTION=1 gamemoderun mangohud %command%

Overlays can clash with it. If MangoHud misbehaves, add NVPRESENT_QUEUE_FAMILY=1
in front as well, which costs some performance.
EOF
    ;;
    amd) cat <<'EOF'
5. FSR UPSCALING
----------------
AMD's upscaler is FSR. On Linux there is no driver panel that forces it, so it
is set per game in Steam's launch options:

  - Games with FSR 3.1: Proton-CachyOS and GE-Proton can swap it for FSR 4,
    which looks clearly better. FSR 4 needs a Radeon RX 9000 card (RDNA 4).
      PROTON_FSR4_UPGRADE=1 gamemoderun mangohud %command%
    RX 7000 cards (RDNA 3) can try PROTON_FSR4_RDNA3_UPGRADE=1 instead. That
    runs FSR 4 in a slower fallback mode, so compare it with the game's own FSR.
    Proton Experimental ignores both. If one stops working, check the
    Proton-CachyOS release notes: these options are still new and can be
    renamed.
  - Games without FSR: let gamescope upscale with FSR 1 (the last example in
    section 1). It works with every game, but looks softer than FSR 3 or 4.

Pick the Proton build under Properties > Compatibility > Force a specific tool.
Try the upgrade on single-player games first. It changes FSR files, and how
anti-cheat reacts to that varies by game.
EOF
    ;;
    *) cat <<'EOF'
5. UPSCALING
------------
Games without their own upscaler can use gamescope's FSR 1 upscaling, see the
last example in section 1.
EOF
    ;;
    esac
    cat <<'EOF'


6. PROTON, NTSYNC AND HDR
-------------------------
Proton-CachyOS comes from the CachyOS repo and updates with the system. For
GE-Proton as well: open ProtonUp-Qt, press "Add version", pick GE-Proton, then
restart Steam. Choose either under Properties > Compatibility.

ntsync availability depends on the kernel and Proton version. Setup leaves
module loading to the distribution. Check while a game runs with
  lsof /dev/ntsync      should list the game's processes
To turn it off for one game: PROTON_NO_NTSYNC=1 %command%

HDR: turn it on in KDE (System Settings > Display & Monitor), then in the game.
Proton-CachyOS and GE-Proton detect HDR for DX11/DX12 automatically. If a game
does not offer it, try PROTON_ENABLE_WAYLAND=1. Through gamescope, add
--hdr-enabled instead.


7. OTHER GAME TOOLS
-------------------
Protontricks installs Windows components into one game's Proton prefix:
EOF
    printf '  %s\n' "$protontricks"
    cat <<'EOF'

Lutris: to add GameMode and MangoHud, put "gamemoderun mangohud" in a game's
Command prefix setting (Configure > System options).

Heroic (Epic, GOG, Amazon): open a game's settings and turn on the GameMode and
Mangohud options. Confirm GameMode with the checks in section 2.


8. GPU SCREEN RECORDER
----------------------
Records and clips gameplay through the graphics card's video encoder with very
low overhead, similar to ShadowPlay. Start it from the application menu, then
pick the capture target, codec, and hotkeys in the app. Its Replay mode keeps
the last few minutes so you can save a clip after something happens. Encoding
runs on a dedicated chip, so games keep their performance.


9. LACT (optional, install with --lact)
---------------------------------------
GPU control panel: fan curves, power limit and clocks. Start it from the
application menu. Lowering the power limit is the simplest way to cut heat and
noise. Changes need the background service:
  systemctl status lactd
EOF
    case $GPU in
      amd) cat <<'EOF'
On AMD, fan curves and the power limit work right away. Changing clocks and
voltages also needs overclocking unlocked in the kernel driver. LACT can do
that for you ("Enable AMD Overclocking" in its menu); it takes effect after a
reboot.
EOF
      ;;
    esac
    cat <<'EOF'


10. SUNSHINE (optional, install with --sunshine)
------------------------------------------------
Streams your desktop and games to Moonlight on another device.
  1. Open https://localhost:47990 straight away and create the admin login.
  2. In Moonlight, add this PC and enter the PIN into the web page.
Use --lan with your trusted subnet for streaming ports. Keep the admin
page local. For KMS capture, follow Sunshine's instructions if needed.
Setup does not grant system administrator capabilities to Sunshine.


11. SNAPSHOTS AND DISK CHECKS
-----------------------------
With --snapshots on Btrfs, Snapper takes root snapshots before and after
pacman transactions. Remove snap-pac to stop these hooks if you added it here.
If Snapper is installed, setup takes a root snapshot before the upgrade.
Without it, setup asks before an uncovered full upgrade. Answer N to stop.
Snapper and snap-pac are then installed after the full upgrade.
Snapshot setup keeps existing root configs and leaves the boot menu alone.
Use Btrfs Assistant or sudo snapper -c root list to review snapshots.
Keep backups of your data and any separate /home or /boot filesystems.
Only disable snapper-cleanup.timer if no other config uses it.
Setup does not schedule disk checks. To check a Btrfs root manually, run
  sudo btrfs scrub start /
  sudo btrfs scrub status /


12. UPDATES AND GRAPHICS DRIVERS
--------------------------------
Update everything:  sudo pacman -Syu     (or just "paru", which also updates
                                          packages that came from the AUR)
Do it every week or two. Arch-based systems expect the whole system to update
together, so don't install single packages with "pacman -Sy <name>".
After a kernel update, reboot soon: the running kernel's modules are gone, so
a device you plug in before the reboot may not work.

When an update brings a new default for a config file you changed, pacman
saves it next to yours as .pacnew. Compare and merge them with:
  sudo pacdiff     # from pacman-contrib
EOF
    case $GPU in
    nvidia) cat <<'EOF'

NVIDIA: the kernel module is either prebuilt for each CachyOS kernel
(linux-cachyos-nvidia-open and the like) or built by DKMS during the update.
Before rebooting after a kernel or driver update, run the --check command from
the top of this file: "Matching module for every kernel" must say OK.

After reboot, run bash cachyos-setup.sh --health. Check PCI binding, the
loaded driver and nvidia-smi for each card. Check DRM modesetting for
Wayland. Setup leaves kernel options alone. Cards bound to vfio-pci are
ignored. For older cards, check the supported driver branch first.

On a hybrid laptop, try this Steam launch option for one game if it starts
on integrated graphics. Remove the option to undo it.
  __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia %command%

If you boot to a black screen: restart, pick another kernel (or a snapshot) in
the boot menu, run this script again, and it adds the missing module.
EOF
      if flatpak_apps; then cat <<'EOF'

Flatpak apps need a runtime that matches the driver. After a driver update run:
  flatpak update
If --check still shows it as MISSING, Flathub hasn't published it yet.
EOF
      fi
    ;;
    amd) cat <<'EOF'

AMD: update the kernel, firmware, Mesa and RADV together with pacman -Syu.
Reboot after kernel or microcode changes. Verify the Vulkan devices with
vulkaninfo --summary. Use vainfo to check hardware video acceleration.
For local AI, run rocminfo after installing the dev tools. Look for a GPU
agent (gfx1201 on an RX 9070 XT). A CPU agent alone does not confirm GPU use.
EOF
    ;;
    *) cat <<'EOF'

The graphics driver is part of the kernel and of Mesa, so it updates with the
rest of the system and nothing is rebuilt.
EOF
    ;;
    esac
    cat <<'EOF'


13. ANTI-CHEAT
--------------
For games such as Fortnite, check Epic's current Linux v2 instructions.
https://www.easy.ac/support/articles#linux-setup
The Steam Proton runtime alone cannot satisfy these boot requirements.
Back up BitLocker and TPM-bound disk recovery keys before boot changes.
Check UEFI Secure Boot, TPM 2.0 (AMD fTPM) and IOMMU (AMD-Vi) in firmware.
Never clear the TPM for this setup. Local checks cannot prove Epic will
accept the measured boot chain, enrolled keys or loaded modules.

CachyOS provides a dedicated signed kernel and a separate boot entry.
  bash cachyos-setup.sh --check --eac
This basic check changes nothing. Follow the distribution instructions at
https://wiki.cachyos.org/configuration/easy_anti_cheat/
Read the firmware notes for ASUS and Gigabyte. Update CachyOS first.
The distro tool sudo eac-setup can enroll keys and create a boot entry.
Setup never runs it automatically. After booting the CachyOS EAC entry,
run sudo eac-status for a full check. See Epic's Flatpak section if needed.


14. SYSTEM SETTINGS AND HOW TO UNDO THEM
-----------------------------------------
With --x3d, check [custom] and [cpu] in ~/.config/gamemode.ini. Use
sudo -l to verify the two passwordless commands separately.
Repeat --lan and --sunshine with --check to verify rules and the user
service. UNVERIFIED counts as incomplete. Check protected rules as admin.
Only use --lan with a trusted private subnet and an active firewall. To undo
a firewalld exception, copy the exact rule for your subnet from
  sudo firewall-cmd --list-rich-rules
  sudo firewall-cmd --permanent --list-rich-rules
Remove it in both places with
  sudo firewall-cmd --remove-rich-rule='<exact rule>'
  sudo firewall-cmd --permanent --remove-rich-rule='<exact rule>'
For ufw, check sudo ufw status numbered and use sudo ufw delete NUMBER.
Check the numbers again before deleting another rule.

--x3d is optional on supported two-CCD chips. It grants passwordless sudo
for two mode changes. To undo it, remove /etc/sudoers.d/x3d-mode first,
then /usr/local/libexec/x3d-mode-set and /usr/local/bin/x3d-mode. Remove the
matching [custom] hooks and [cpu] entries in ~/.config/gamemode.ini.
To undo a new GameMode group membership, run sudo gpasswd -d "$USER" gamemode
and sign out. Remove /usr/local/bin/dlss-swapper only if setup installed it.
Rootless Podman needs unused ranges for your account in /etc/subuid and
/etc/subgid. Ask the administrator to allocate them if the check fails.
Setup does not change ID ranges or migrate running containers.
If dev commands are missing in a new terminal, check that ~/.local/bin,
~/.opencode/bin and ~/.cargo/bin are on PATH.

Upgrading leaves existing settings alone. Review your previous guide before
removing older overrides. Check /etc/sysctl.d/*-gaming-dev.conf, audio
drop-ins for WirePlumber and PipeWire, controller rules, and shader cache
files in ~/.config/environment.d/. Keep any settings you still need.

15. DEV TOOLS, AUR AND DISTROBOX
--------------------------------
Vendor installer scripts are checked against pinned SHA-256 hashes. If one
changes, use an updated setup release or install that tool independently.
Skip all of this with --no-dev. It covers the compilers, Python with uv, Rust,
Node.js, GitHub CLI, VS Code, Cursor, Claude Code, OpenCode, Codex CLI and
Distrobox.

VS Code and Cursor come from CachyOS's repos when they have them, otherwise
from the AUR (built by paru). AUR packages are written by users, not checked by
Arch or CachyOS. Run paru to update them with the system. The script gives
each AUR install a temporary cache next to the script and removes it on exit.

Python: pip refuses to install into the system Python (Arch protects it). Use
uv instead:
  uv venv && source .venv/bin/activate     a virtual env for a project
  uv tool install <tool>                   a Python command-line tool

Distrobox runs another Linux distro in a container that feels like part of your
desktop. It shares your home folder, GUI, audio and USB devices, so it is useful
when a tool only supports Ubuntu or Fedora. Programs inside the box can edit
shared files, including your home folder.

EOF
    if [[ $GPU == nvidia ]]; then
      echo "  distrobox create --nvidia --image ubuntu:24.04 --name ubuntu"
    else
      echo "  distrobox create --image ubuntu:24.04 --name ubuntu"
    fi
    cat <<'EOF'
  distrobox enter ubuntu       work inside it, with apt and your own files
  distrobox list               show your boxes
  distrobox rm ubuntu          delete the box (your home folder files stay)

EOF
    case $GPU in
      nvidia) echo "--nvidia passes your GPU through, including CUDA, for local AI tools." ;;
      amd)    echo "The box shares /dev with your desktop, so the GPU works inside it. For ROCm"
              echo "(local AI tools), install AMD's ROCm packages inside the box as well." ;;
    esac
    cat <<'EOF'


16. CONTROLLERS
---------------
Xbox Series X and PS5 DualSense both work over USB with drivers already in the
kernel. The DualSense also works over Bluetooth the same way.

Pair in System Settings > Bluetooth:
  DualSense: hold Create + PS until the light bar flashes.
  Xbox: hold the small pair button on top until the Xbox logo flashes fast.
If Bluetooth is off:
  sudo systemctl enable --now bluetooth
  rfkill unblock bluetooth

Steam: check Settings > Controller. It shows connected controllers and has a
test screen. Adaptive triggers and haptics depend on the game.

Setup leaves Bluetooth and desktop touchpad behavior unchanged.


17. CURRENT SYSTEM STATE
------------------------
Setup and check return nonzero for missing or failed steps. Reboot alone
does not count as a failure. Guide mode only reports file creation.
OK = working   MISSING = not set up   REBOOT = takes effect after a reboot
off = optional and not installed   INFO = what CachyOS has, for reference

EOF
    report
  } > "$GUIDE_FILE"
}

# Collect a local archive with the default checks. No privilege elevation.
diagnostics() (
  umask 077
  local dir tmp archive file
  dir="$(dirname "$SCRIPT_PATH")"
  tmp="$(mktemp -d "$dir/.diagnostics-XXXXXXXX")"
  trap 'rm -rf -- "$tmp"' EXIT
  archive="$dir/cachyos-diagnostics-$(date +%Y%m%d-%H%M%S)-$RANDOM.tar.gz"
  {
    date -Is
    echo "Setup version: $SETUP_VERSION"
    echo "Profile: $PROFILE_NAME"
    show_plan
    uname -srmo
    echo "Graphics: $GPU_LABEL"
    if have lspci; then lspci -nnk | grep -Ei -A3 'VGA|3D controller|Display controller' || :; fi
    if have mokutil; then mokutil --sb-state || :; fi
    if have systemctl; then systemctl --failed --no-pager --no-legend --plain || :; fi
    df -Ph / /var "$HOME" | awk 'NR > 1 {print "Available on volume " NR-1 ": " $4}'
  } > "$tmp/system.txt" 2>/dev/null
  report > "$tmp/setup-check.txt"
  if ! have journalctl || ! journalctl --quiet --no-pager -k -b -o short-monotonic \
      --no-hostname -n 5000 2>/dev/null | grep -Ei 'amdgpu|radeon|nvidia|nouveau|i915|drm|pcie.*error|machine check|hardware error|gpu.*(reset|timeout)' |
      sed -E 's#(/home/)[^/ ]+#\1[user]#g; s/([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}/[address]/g' > "$tmp/kernel.txt"; then
    echo 'No matching kernel messages available to this account.' > "$tmp/kernel.txt"
  fi
  # GPU options can cause the entire kernel command line to match.
  for file in "$tmp"/*.txt; do
    LC_ALL=C sed -Ei '/command[ _-]*line|cmdline|boot_image=|(^|[[:space:]])cmd:|password|api[_-]?key|token|secret[=:]|authorization[=:]/Id
      s#https?://[^[:space:]]+#[url]#Ig
      s/([[:xdigit:]]{2}[:-]){5}[[:xdigit:]]{2}/[address]/g
      s#([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}#[subnet]#g
      s/\b(10\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])|192\.168)\.[0-9]{1,3}\.[0-9]{1,3}\b/[address]/g
      s/([[:alnum:]_-]*uuid=)[^[:space:]]+/\1[redacted]/Ig
      s#(/home/)[^/ ]+#\1[user]#g
      s/[[:alnum:]_.+-]+@[[:alnum:].-]+\.[[:alpha:]]{2,}/[email]/g' "$file"
  done
  tar -C "$tmp" -czf "$tmp/report.tar.gz" system.txt setup-check.txt kernel.txt
  mv -n "$tmp/report.tar.gz" "$archive"
  [[ ! -e $tmp/report.tar.gz ]] || exit 1
  echo "Created $archive"
  echo "Review the text for private details before sharing it."
)

# Planning allowances, not download sizes. A rerun may already have the packages.
space_plan() {
  local system=1 home=1 root_info home_info
  if $ROCM && [[ $GPU == amd ]]; then system=$((system + 12)); fi
  if $GAMING; then system=$((system + 4)); home=$((home + 2)); fi
  if $STEAM; then system=$((system + 1)); home=$((home + 2)); fi
  if $HEROIC; then home=$((home + 2)); fi
  if $CORE; then system=$((system + 2)); fi
  if $RUST; then home=$((home + 2)); fi
  echo "Estimated free space for a fresh setup: $system GiB system + $home GiB home."
  if [[ $MODE == apply ]]; then
    root_info=$(df -Pk / | awk 'END {print $1, $4}')
    home_info=$(df -Pk "$HOME" | awk 'END {print $1, $4}')
    if [[ ${root_info% *} == "${home_info% *}" ]]; then system=$((system + home)); fi
    if (( ${root_info##* } < system * 1048576 || ${home_info##* } < home * 1048576 )); then
      note "Below the fresh setup estimate. Check df -h before installing missing packages."
    fi
  fi
}

show_plan() {
  local drivers=true sharing=disabled
  if $ONLY_APPS; then echo 'Scope: apps only'; drivers=false
  elif $ONLY_DRIVERS; then echo 'Scope: drivers only'
  else echo 'Scope: setup'; fi
  if [[ -n $LAN ]]; then sharing=enabled; fi
  echo "Selected apps and groups: ${selected_apps[*]:-none}"
  echo "System upgrade: $UPDATE   Drivers: $drivers   Codecs: $CODECS"
  echo "Snapshots: $SNAPSHOTS   X3D: $X3D   Sunshine: $SUNSHINE   LACT: $LACT"
  echo "LAN sharing: $sharing"
  if [[ $MODE == preview ]]; then
    echo "Skipped app choices: $((${#app_names[@]} - ${#selected_apps[@]}))"
  fi
}

preflight() {
  local path free
  if [[ ! -w $(dirname "$SCRIPT_PATH") || ( -e $GUIDE_FILE && ! -w $GUIDE_FILE ) ]]; then
    echo "Extract setup to a writable folder so it can save the guide." >&2
    return 1
  fi
  for path in / /var "$HOME"; do
    free="$(df -Pk "$path" | awk 'END {print $4}')"
    if [[ ! $free =~ ^[0-9]+$ ]] || (( free < 1048576 )); then
      echo "Need at least 1 GiB free on $path. Check df -h before retrying." >&2
      return 1
    fi
  done
  space_plan
  # Local mirrors can work without public DNS.
  if ! timeout 8 getent ahosts mirror.cachyos.org >/dev/null 2>&1; then
    note "Could not resolve mirror.cachyos.org. Check your connection or local mirror."
  fi
  if [[ -e /var/lib/pacman/db.lck ]]; then
    echo "pacman is locked. Wait for the active package transaction to finish." >&2
    return 1
  fi
}

# Count changes in the native package database, including dependencies.
package_inventory() {
  pacman -Q
}
package_summary() {
  local after
  if [[ -z $PKG_BEFORE ]] || ! after="$(package_inventory)" || [[ -z $after ]]; then
    echo "Package counts unavailable."
    return
  fi
  awk 'FILENAME == ARGV[1] { old[$1]=$2; next }
       !($1 in old) { added++; next }
       old[$1] != $2 { changed++ }
       END { printf "Native packages added %d, versions changed %d\n", added, changed }' \
    <(printf '%s\n' "$PKG_BEFORE") <(printf '%s\n' "$after")
}

# Track only files this run actually created. Never read deletion paths
# from state. Validate every recorded file before removing any of them.
X3D_STATE="$SETUP_DIR/cachyos-x3d-files.txt"
x3d_rule() {
  printf '%s ALL=(root) NOPASSWD: /usr/local/libexec/x3d-mode-set cache, /usr/local/libexec/x3d-mode-set frequency\n' "$(id -un)"
}
x3d_setter() {
  cat <<'EOF'
#!/usr/bin/bash
set -euo pipefail
mode="${1:-}"
case "$mode" in
  cache|frequency) ;;
  *) echo "usage: x3d-mode-set cache|frequency" >&2; exit 2 ;;
esac
shopt -s nullglob
files=(/sys/bus/platform/drivers/amd_x3d_vcache/*/amd_x3d_mode)
if (( ${#files[@]} == 0 )); then
  echo "amd_x3d_vcache driver not active (BIOS CPPC must be 'Driver')." >&2
  exit 1
fi
for f in "${files[@]}"; do echo "$mode" > "$f"; done
EOF
}
x3d_wrapper() {
  cat <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob
files=(/sys/bus/platform/drivers/amd_x3d_vcache/*/amd_x3d_mode)
case "${1:-status}" in
  game|cache)    sudo -n /usr/local/libexec/x3d-mode-set cache 2>/dev/null \
                   || sudo /usr/local/libexec/x3d-mode-set cache ;;
  dev|frequency) sudo -n /usr/local/libexec/x3d-mode-set frequency 2>/dev/null \
                   || sudo /usr/local/libexec/x3d-mode-set frequency ;;
  status) ;;
  *) echo "usage: x3d-mode [game|dev|status]" >&2; exit 2 ;;
esac
if (( ${#files[@]} == 0 )); then
  echo "x3d-mode: driver not active (set BIOS CPPC Dynamic Preferred Cores = Driver)."
  exit 1
fi
echo "x3d-mode: $(cat "${files[0]}")"
EOF
}
x3d_hooks_file() {
  cat <<'EOF'
[custom]
start=/usr/local/bin/x3d-mode game
end=/usr/local/bin/x3d-mode dev
script_timeout=10

[cpu]
park_cores=no
pin_cores=no
EOF
}
record_x3d() {
  printf '%s\n' "$1" >> "$X3D_STATE"
}
undo_x3d() {
  local key path generator phase
  local -a prefix
  [[ -f $X3D_STATE && ! -L $X3D_STATE ]] || die "No X3D rollback record in this folder."
  if grep -Eq '^(setter|wrapper|rule)$' "$X3D_STATE"; then sudo -v; fi
  for phase in verify remove; do
    for key in hooks wrapper rule setter; do
      grep -Fxq "$key" "$X3D_STATE" || continue
      prefix=(sudo)
      case $key in
        hooks) prefix=(); path="$HOME/.config/gamemode.ini"; generator=x3d_hooks_file ;;
        wrapper) path=/usr/local/bin/x3d-mode; generator=x3d_wrapper ;;
        rule) path=/etc/sudoers.d/x3d-mode; generator=x3d_rule ;;
        setter) path=/usr/local/libexec/x3d-mode-set; generator=x3d_setter ;;
      esac
      if "${prefix[@]}" test -L "$path"; then die "Review link at $path. Record kept."; fi
      if ! "${prefix[@]}" test -e "$path"; then continue; fi
      "${prefix[@]}" test -f "$path" && "$generator" | "${prefix[@]}" cmp -s - "$path" ||
        die "Changed X3D file at $path. Review manually. Record kept."
      if [[ $phase == remove ]]; then "${prefix[@]}" rm -- "$path"; fi
    done
  done
  rm -- "$X3D_STATE"
  echo "Removed recorded X3D files. Reboot to restore the firmware default."
}
if [[ $MODE == undo-x3d ]]; then
  undo_x3d
  exit
fi

if [[ $MODE == preview ]]; then
  echo "PC setup $SETUP_VERSION"
  echo "Preview ($PROFILE_NAME). OK stays unchanged. MISSING needs installation or review."
  show_plan
  space_plan
  if $UPDATE; then echo "Will update system packages. Kernel or driver changes may need a reboot."
  else echo "No system upgrade. Driver changes may need a reboot."; fi
  if $ONLY_APPS; then echo "Skipping driver setup. Apps can add dependencies."; fi
  if $ROCM && [[ $GPU != amd ]]; then echo "ROCm skipped without a primary AMD GPU."; fi
  if $SNAPSHOTS; then echo "Will configure snapshots if root is Btrfs."; fi
  if $X3D; then echo "Will check X3D support before adding GameMode hooks."; fi
  if [[ -n $LAN ]]; then echo "Will check firewall rules for $LAN."; fi
  report
  exit 0
fi
if [[ $MODE == diagnostics ]]; then
  diagnostics
  exit
fi
if [[ $EAC != off ]]; then
  eac_check
  exit
fi
if [[ $MODE == check ]]; then
  report
  (( N_MISSING == 0 ))
  exit
fi
if [[ $MODE == guide ]]; then
  write_guide
  echo "Guide written to: $GUIDE_FILE"
  exit
fi

if [[ $GPU == nvidia && -n $NV_LEGACY ]] && { ! $ONLY_APPS || $STEAM || $HEROIC || $GAMING; }; then
  die "Legacy NVIDIA hardware or driver ($NV_LEGACY). Use the distro's legacy driver instructions before setup."
fi

step "Pre-install checks"
preflight
START_SECONDS=$SECONDS
PKG_BEFORE="$(package_inventory)" || PKG_BEFORE=""
echo "Asking for your sudo password once, for the steps that need it."
sudo -v

step "Current state"
report
INITIAL_MISSING=$N_MISSING

configure_snapper() {
  if sudo snapper -c root get-config >/dev/null 2>&1; then
    skip "snapper root config"
  elif sudo snapper -c root create-config /; then
    sudo snapper -c root set-config \
      TIMELINE_CREATE=no NUMBER_CLEANUP=yes NUMBER_LIMIT=20 NUMBER_LIMIT_IMPORTANT=10
  else
    echo "Snapper could not configure /. Check Btrfs Assistant > Snapper > Settings, then rerun setup." >&2
    exit 1
  fi
}

# Never install from partially refreshed Arch repositories to bootstrap Snapper.
if $SNAPSHOTS && $UPDATE && root_btrfs; then
  if have snapper; then
    configure_snapper
    sudo snapper -c root create -c number -d pc-setup-before-upgrade
  else
    note "Snapper is missing. The first full upgrade will have no setup snapshot."
    if ! read -r -p "Continue without a snapshot of this upgrade? [y/N] " answer ||
       [[ $answer != [yY] ]]; then exit 1; fi
  fi
fi

# 1. System update --------------------------------------------------------
if $UPDATE; then
  step "Updating the system"
  sudo pacman -Syu
fi

if $SNAPSHOTS && root_btrfs; then
  step "Setting up system snapshots"
  need_pkgs snapper btrfs-assistant

  configure_snapper
  # After the config exists: snap-pac's hooks need it.
  need_pkgs snap-pac
  systemctl -q is-enabled snapper-cleanup.timer || sudo systemctl enable --now snapper-cleanup.timer
fi

# 2. CPU microcode
if ! $ONLY_APPS; then
  if amd_cpu; then
    if ! pkg_ok amd-ucode; then
      need_pkgs amd-ucode
      if pkg_ok amd-ucode; then note "Reboot to load the AMD CPU microcode."; fi
    else
      skip "AMD CPU microcode"
    fi
  fi

  # 3. Graphics stack for the card found ---------------------------------------
  case $GPU in
  nvidia)
    # CachyOS's hardware detection (chwd) normally set this up during install. The
    # module comes per kernel: a prebuilt package (linux-cachyos-nvidia-open) or DKMS.
    # Every kernel needs one, or booting the second kernel ends at a black screen.
    step "Checking the NVIDIA driver"
    need_pkgs nvidia-utils opencl-nvidia libva-nvidia-driver nvtop vulkan-tools
    # What the existing modules are: the package that ships each (none for DKMS
    # builds), and open or proprietary. A kernel without one gets the same kind, so
    # a card that needs the proprietary module never gets the open one.
    mapfile -t KERNELS < <(kernels)
    (( ${#KERNELS[@]} )) || die "No installed kernel found. Check /usr/lib/modules before rebooting."
    NV_DKMS="$(pacman -Qq 2>/dev/null | grep -E '^nvidia.*-dkms$' | head -n1 || true)"
    NV_PREBUILT=()
    NV_FL=-open
    for k in "${KERNELS[@]}"; do
      [[ ${k% *} != linux-cachyos-eac ]] || continue
      ver="${k#* }"
      # Even a stale module identifies the existing module family and owner.
      modinfo -k "$ver" -F version nvidia >/dev/null 2>&1 || continue
      owner="$(nv_mod_owner "$ver")"
      if [[ -n $owner ]]; then NV_PREBUILT+=("$owner"); fi
      if ! nv_mod_open "$ver"; then NV_FL=""; fi
    done
    if [[ -n $NV_DKMS && $NV_DKMS != *-open-* ]]; then NV_FL=""; fi
    for k in "${KERNELS[@]}"; do
      base="${k% *}" ver="${k#* }"
      if nv_mod_for "$ver"; then
        skip "NVIDIA module for $base"
      elif [[ $base == linux-cachyos-eac ]]; then
        note "Use CachyOS eac-setup for signed EAC modules. Skipping DKMS."
      elif [[ -n $NV_DKMS ]]; then
        # DKMS builds the module when the kernel's headers are installed. If they
        # already are, an earlier build failed (for example during an update): retry.
        if pkg_ok "$base-headers"; then
          sudo dkms autoinstall -k "$ver" || note "DKMS couldn't build the NVIDIA module for $base."
        else
          need_pkgs "$base-headers"
        fi
      elif NV_PKG="$(nv_prebuilt_pkg "$base")"; then
        need_pkgs "$NV_PKG"
        NV_PREBUILT+=("$NV_PKG")
      elif (( ${#NV_PREBUILT[@]} > 0 )); then
        # DKMS next to prebuilt modules conflicts, so leave that choice to you.
        note "$base has no prebuilt NVIDIA module. Either boot only the other kernels, or"
        note "replace the prebuilt modules (${NV_PREBUILT[*]}) with nvidia$NV_FL-dkms and the kernels' headers."
      else
        need_pkgs "nvidia$NV_FL-dkms" "$base-headers"
        NV_DKMS="nvidia$NV_FL-dkms"
      fi
    done
    if nv_mod_all; then
      echo "    NVIDIA module $(nv_ver) present for: $(kernel_names)"
    else
      echo "WARNING: a kernel has a missing or mismatched NVIDIA module. Don't boot it until --check says OK."
      echo "         Cards older than RTX 20 / GTX 16 need the legacy driver: sudo chwd -a"
    fi
    ;;
  amd)
    step "Checking Radeon firmware, Mesa and RADV"
    # Mesa provides libva-mesa-driver on current CachyOS.
    need_pkgs linux-firmware-amdgpu mesa vulkan-radeon vulkan-tools nvtop
    ;;
  intel)
    step "Checking the Intel graphics stack"
    need_pkgs mesa vulkan-intel intel-media-driver nvtop
    ;;
  *)
    step "Graphics driver"
    echo "No NVIDIA, AMD or Intel graphics found, so Mesa stays as it is."
    ;;
  esac
fi
if $CODECS; then
  # 4. Codecs ----------------------------------------------------------------
  # Arch ships full codecs, unlike Fedora; named here so a trimmed install gets them.
  step "Checking codecs and video acceleration tools"
  need_pkgs ffmpeg gst-libav gst-plugins-good gst-plugins-bad gst-plugins-ugly libva-utils
fi

if $ROCM && [[ $GPU == amd ]]; then
  step "Installing ROCm for local AI"
  need_pkgs "${ROCM_PACKAGES[@]}"
elif $ROCM && [[ $PROFILE_NAME != default ]]; then
  note "ROCm skipped. No primary AMD GPU detected."
  MANUAL=true
fi
if ${apps[firefox]}; then need_pkgs firefox; fi
if ${apps[chromium]}; then need_pkgs chromium; fi
if $PYTHON; then need_pkgs python python-pip uv; fi
if $NODE; then need_pkgs nodejs npm; fi
if $CORE; then
  # 5. Dev tools -------------------------------------------------------------
  step "Installing dev tools"
  need_pkgs \
    base-devel git git-lfs clang cmake ninja gdb \
    github-cli \
    jq ripgrep fd htop btop fastfetch curl wget unzip \
    compsize lm_sensors
  # 7-Zip: the older p7zip build counts too; asking for 7zip next to it would conflict.
  if have 7z || have 7za; then skip "7-Zip"; else need_pkgs 7zip; fi
  git lfs install --skip-repo >/dev/null
fi
if $CONTAINERS; then
  need_pkgs distrobox podman
  if ! subid_ok; then
    note "Rootless Podman needs sub-IDs in /etc/subuid and /etc/subgid. See the guide."
  fi
fi
if $RUST; then
  need_pkgs base-devel
  # Rust: Arch's rustup package (same tool as rustup.rs, updated by pacman)
  step "Installing Rust"
  if have rustup; then
    skip "rustup"
  elif pkg_ok rust; then
    note "the rust package is installed and conflicts with rustup. To switch: sudo pacman -S rustup"
  else
    need_pkgs rustup
  fi
  if have rustup; then rust_components install; fi
fi
if ${apps[vscode]} || ${apps[cursor]}; then
  need_pkgs base-devel git
  if ${apps[vscode]}; then need_aur "VS Code" code visual-studio-code-bin visual-studio-code-bin; fi
  if ${apps[cursor]}; then need_aur "Cursor" cursor cursor-bin cursor-bin; fi
fi
if ${apps[claude]} || ${apps[opencode]} || ${apps[codex]}; then need_pkgs curl unzip; fi
if ${apps[claude]}; then
  # 7. AI coding CLIs (official installers, they update themselves) --------------
  if have claude; then
    skip "Claude Code"
  else
    step "Installing Claude Code"
    if pkg_avail claude-code; then need_pkgs claude-code
    else verified_installer https://claude.ai/install.sh \
      2c5506d110560bf618bbe88f678f2c2a0047c86a9c6585fc84976120b1de0b44 bash || MANUAL=true
    fi
  fi
fi
if ${apps[opencode]}; then
  if have opencode; then
    skip "OpenCode"
  else
    step "Installing OpenCode"
    if pkg_avail opencode; then need_pkgs opencode
    else verified_installer https://opencode.ai/install \
      46db1938207f40fa82c49e5c3ea55e774e3fc684eda4f0567a3e8b4ee036397b bash || MANUAL=true
    fi
  fi
fi
if ${apps[codex]}; then
  if have codex; then
    skip "Codex CLI"
  else
    step "Installing Codex CLI"
    verified_installer https://chatgpt.com/codex/install.sh \
      a1b306ce2341477eb7d1394055936020e2e1e2889ef02381b2265b57b37b991d sh || MANUAL=true
  fi
fi

# 8. Gaming (optional) -----------------------------------------------------
if $STEAM; then
  step "Installing Steam and graphics libraries"
  # 32-bit graphics libraries first, so Steam's dependency on them is already met
  # instead of pacman picking a provider on its own.
  need_pkgs "${STEAM_GPU[@]}"
  need_pkgs steam
fi
if $GAMING; then
  step "Installing gaming tools"
  # CachyOS's gaming meta package: Wine, Proton-CachyOS, umu and the 32-bit libraries.
  need_pkgs cachyos-gaming-meta
  need_pkgs proton-cachyos gamemode lib32-gamemode mangohud lib32-mangohud \
    gamescope goverlay lutris lsof
fi
if $HEROIC; then
  # From the repos when CachyOS has them, otherwise from Flathub.
  need_app "Heroic" com.heroicgameslauncher.hgl heroic-games-launcher heroic-games-launcher-bin
  # Heroic's "Enable Mangohud" needs the layer built for Heroic's own runtime (Flatpak only).
  HUD_BRANCH="$(hud_layer)"
  if [[ -n "$HUD_BRANCH" ]] && ! flatpak info org.freedesktop.Platform.VulkanLayer.MangoHud "$HUD_BRANCH" >/dev/null 2>&1; then
    flathub_ready
    flatpak install --user -y flathub "org.freedesktop.Platform.VulkanLayer.MangoHud//$HUD_BRANCH" \
      || echo "NOTE: MangoHud for Heroic isn't on Flathub for $HUD_BRANCH yet."
  fi
fi
if $GAMING; then
  need_app "ProtonUp-Qt" net.davidotek.pupgui2 protonup-qt
  need_app "Protontricks" com.github.Matoking.protontricks protontricks
  need_app "GPU Screen Recorder" com.dec05eba.gpu_screen_recorder gpu-screen-recorder-ui gpu-screen-recorder-gtk
  # Let your user use GameMode (only where the package has the group).
  if getent group gamemode >/dev/null; then
    if id -nG "$USER" | grep -qw gamemode; then
      skip "gamemode group"
    else
      sudo usermod -aG gamemode "$USER"
    fi
  fi

  # Per-game wrapper for the newest DLSS (NVIDIA only). Use it as: dlss-swapper %command%
  # Newer CachyOS releases ship their own; only add ours where it's missing.
  if [[ $GPU == nvidia ]]; then
    if have dlss-swapper; then
      skip "dlss-swapper"
    else
      put_file /usr/local/bin/dlss-swapper 0755 <<'EOF' || true
#!/usr/bin/bash
# Newest DLSS for one game. Steam launch option: dlss-swapper %command%
# Proton-CachyOS and GE-Proton: download newer DLSS DLLs.
export PROTON_DLSS_UPGRADE=1
# Any Proton: use the latest presets (overrides from CachyOS's dlss-swapper, GPLv3).
export DXVK_NVAPI_DRS_NGX_DLSS_RR_OVERRIDE=on
export DXVK_NVAPI_DRS_NGX_DLSS_SR_OVERRIDE=on
export DXVK_NVAPI_DRS_NGX_DLSS_FG_OVERRIDE=on
export DXVK_NVAPI_DRS_NGX_DLSS_RR_OVERRIDE_RENDER_PRESET_SELECTION=render_preset_latest
export DXVK_NVAPI_DRS_NGX_DLSS_SR_OVERRIDE_RENDER_PRESET_SELECTION=render_preset_latest
exec "$@"
EOF
    fi
  fi
fi

# Gaming can install the first Flatpak app on a fresh machine.
if needs_flatpak_gl; then
  flathub_ready
  if NV_VERSION="$(nv_ver)" && [[ $NV_VERSION =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
    NV_DASHED="${NV_VERSION//./-}"
    for gl in GL GL32; do
      if ! gl_flatpak "$gl" >/dev/null 2>&1; then
        flatpak install --user -y flathub "org.freedesktop.Platform.$gl.nvidia-$NV_DASHED//1.4" \
          || echo "NOTE: Flathub doesn't have $gl for this driver yet; retry later with --check."
      fi
    done
  else
    note "Cannot match Flatpak libraries without a valid NVIDIA driver version."
    MANUAL=true
  fi
fi

# 10. Optional extras
if $SUNSHINE; then
  step "Installing Sunshine"
  need_aur "Sunshine" sunshine sunshine sunshine-bin
  if have sunshine; then
    # Sunshine may be a user-controlled command on PATH. Never grant that
    # executable CAP_SYS_ADMIN automatically.
    note "For KMS capture, check Sunshine's setup instructions."
    enable_sunshine
  fi
fi

if $LACT; then
  step "Installing LACT"
  need_aur "LACT" lact lact lact
  if have lact; then
    if systemctl -q is-enabled lactd && systemctl -q is-active lactd; then
      skip "LACT service"
    else
      sudo systemctl enable --now lactd
    fi
  fi
fi

# Only add rules on a trusted subnet when explicitly requested.
if [[ -n $LAN ]]; then
  lan_ports
  fw_open "${LAN_PORTS[@]}"
fi

# 12. x3d-mode helper (two-CCD X3D cache/frequency switch) ----------------
# Needs BIOS: CPPC Dynamic Preferred Cores = Driver. Skipped on every other CPU.
if x3d_gaming && ! x3d_active >/dev/null; then
  note "X3D driver inactive. Set CPPC Dynamic Preferred Cores to Driver in the BIOS, reboot and rerun setup."
elif x3d_gaming; then
  step "Installing x3d-mode helper"
  [[ ! -L $X3D_STATE && ( ! -e $X3D_STATE || -f $X3D_STATE ) ]] || die "Invalid X3D state file."
  touch "$X3D_STATE"

  # Root-only setter: accepts exactly "cache" or "frequency", nothing else.
  if put_file /usr/local/libexec/x3d-mode-set 0755 < <(x3d_setter); then record_x3d setter; fi

  # Allow your user to run only that setter, only with those two values, without a password.
  # A cached sudo password does not prove that GameMode can switch unattended.
  SUDOERS_RULE="$(x3d_rule)"
  if printf '%s\n' "$SUDOERS_RULE" | sudo cmp -s - /etc/sudoers.d/x3d-mode; then
    skip "x3d-mode sudo rule"
  elif sudo test -e /etc/sudoers.d/x3d-mode; then
    echo "Existing X3D sudo rule differs. Review /etc/sudoers.d/x3d-mode." >&2
    exit 1
  else
    if printf '%s\n' "$SUDOERS_RULE" | sudo visudo -cf - >/dev/null; then
      printf '%s\n' "$SUDOERS_RULE" | sudo install -m 0440 -o root -g root /dev/stdin /etc/sudoers.d/x3d-mode
      record_x3d rule
    else
      echo "X3D sudo rule failed validation. GameMode hooks were not installed." >&2
      exit 1
    fi
  fi

  # User-facing command
  if put_file /usr/local/bin/x3d-mode 0755 < <(x3d_wrapper); then record_x3d wrapper; fi

  # GameMode hook: cache mode while a game runs, back to frequency after.
  GM_INI="$HOME/.config/gamemode.ini"
  mkdir -p "$HOME/.config"
  if [[ ! -e $GM_INI && ! -L $GM_INI ]]; then
    (set -C; x3d_hooks_file > "$GM_INI")
    record_x3d hooks
  else
    skip "existing $GM_INI"
    if ! x3d_hooks; then
      note "Check both lines under [custom] in $GM_INI."
      echo "  start=/usr/local/bin/x3d-mode game"
      echo "  end=/usr/local/bin/x3d-mode dev"
    fi
    if ! x3d_no_pinning; then
      note "Check pin_cores=no and park_cores=no under [cpu] in $GM_INI."
    fi
  fi
fi

# Report -------------------------------------------------------------------
step "Final state"
report
write_guide

step "Done"
package_summary
printf 'Checks missing or unverified %d before, %d now. Skipped steps %d. Elapsed %ds.\n' \
  "$INITIAL_MISSING" "$N_MISSING" "$SKIPS" "$((SECONDS - START_SECONDS))"
echo " Verified checks $N_OK. Reboot checks $N_REBOOT. Manual attention $MANUAL."
echo " Instructions: $GUIDE_FILE"
printf ' Check again anytime: bash%s\n' "$VERIFY"
if (( N_REBOOT > 0 )); then
  echo " Next: reboot to finish the items marked REBOOT above."
fi
if (( N_MISSING > 0 )) || $MANUAL; then
  echo " Setup incomplete. Check the report and any manual steps above." >&2
  exit 1
fi
