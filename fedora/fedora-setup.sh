#!/usr/bin/env bash
# Fedora 44/45 KDE: dev + local AI + gaming setup
# Installs: the graphics stack for the card it finds (NVIDIA: driver + CUDA from RPM
#           Fusion; AMD: Mesa and Vulkan), full codecs, dev tools including AMD
#           ROCm, Rust, VS Code, Claude Code, OpenCode, Codex CLI and gaming tools.
#           Optional X3D switching and Btrfs snapshots. Separate EAC v2 mode.
#           Checks GameMode sections, LAN rules and the Sunshine user service.
# It checks what is already set up first and only does what is missing, so it is
# safe to re-run at any time.
#
# Run as your normal user (not root):  bash fedora-setup.sh
# Checks NVIDIA kernel modules, PCI binding, nvidia-smi and DRM modesetting.
# Skips VFIO-bound NVIDIA cards and stops for recognized legacy branches.
#   --diagnostics   save local setup, kernel and graphics details without sudo
#   Setup checks disk and network readiness and summarizes package changes.
#   --check         show what is installed/active and change nothing (no sudo needed)
#   --guide         only write the instructions file (no sudo needed)
#   --no-update     skip the full "dnf upgrade" at the start
#   --no-dev        skip dev tools, AMD ROCm and the AI coding CLIs
#   --no-gaming     skip gaming tools and 32-bit graphics packages
#   --eac           only configure Epic's Fedora EAC v2 boot arguments (prompts)
#   --undo-eac      only remove boot arguments recorded by --eac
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

# shellcheck source=/dev/null
OS_ID="$(. /etc/os-release && printf '%s' "${ID:-}")"
if [[ $OS_ID != fedora ]] || ! command -v dnf >/dev/null 2>&1 || ! command -v rpm >/dev/null 2>&1; then
  echo "This script requires Fedora with dnf and rpm." >&2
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
    --undo-eac) EAC=undo ;;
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
GUIDE_FILE="$(dirname "$SCRIPT_PATH")/fedora-setup-guide.txt"

STAGE=0
step() { STAGE=$((STAGE+1)); printf '\n\033[1;34m==> [%d] %s\033[0m\n' "$STAGE" "$*"; }
SKIPS=0
skip() { SKIPS=$((SKIPS + 1)); printf '    already done: %s\n' "$*"; }
note() { printf '    NOTE: %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

# Installs only the packages that are missing. Name the arch where it matters:
# "gamemode" alone counts as present when only gamemode.i686 is installed.
need_pkgs() {
  local missing=() p
  for p in "$@"; do
    rpm -q "$p" >/dev/null 2>&1 || rpm -q --whatprovides "$p" >/dev/null 2>&1 || missing+=("$p")
  done
  if (( ${#missing[@]} == 0 )); then
    skip "packages ($*)"
  else
    sudo dnf install -y "${missing[@]}"
  fi
}

# Same for Flatpak apps.
need_flatpaks() {
  local missing=() app
  for app in "$@"; do
    flatpak info "$app" >/dev/null 2>&1 || missing+=("$app")
  done
  if (( ${#missing[@]} == 0 )); then
    skip "Flatpaks ($*)"
  else
    flatpak install --user -y flathub "${missing[@]}"
  fi
}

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
# Windows script does it. NVIDIA wins over AMD so the iGPU of a Ryzen CPU next to a
# GeForce card does not count. Anything else (Intel, a VM) gets Fedora's Mesa as is.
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
    if rpm -qa --qf '%{NAME}\n' 2>/dev/null | grep -E '^([ak]+mod-nvidia|xorg-x11-drv-nvidia)-[0-9]+xx' >/dev/null; then NV_LEGACY="installed legacy package"; fi
  fi
}
scan_nvidia

detect_gpu() {
  local d ids=""
  for d in /sys/bus/pci/devices/*; do
    [[ "$(cat "$d/class" 2>/dev/null)" == 0x03* ]] && ids+=" $(cat "$d/vendor")"
  done
  if (( ${#NVIDIA_PCI[@]} )); then echo nvidia; return; fi
  case "$ids" in
    *0x1002*) echo amd ;;
    *)        echo other ;;
  esac
}
GPU="$(detect_gpu)"
STEAM_GPU=(mesa-dri-drivers.i686 mesa-vulkan-drivers.i686)
if [[ $GPU == nvidia ]]; then STEAM_GPU=(xorg-x11-drv-nvidia-libs.i686); fi
case $GPU in
  nvidia) GPU_LABEL="NVIDIA (${NVIDIA_PCI[*]})" ;;
  amd)
    GPU_LABEL="AMD"
    # Navi 48 (RX 9070 series) can share the amdgpu module with a Ryzen iGPU.
    # Check its own driver binding and give games a stable PCI selector.
    RADEON_PCI=""
    for d in /sys/bus/pci/devices/*; do
      if [[ $(<"$d/vendor") == 0x1002 && $(<"$d/device") == 0x7550 ]]; then
        RADEON_PCI="${d##*/}"
        GPU_LABEL="AMD Navi 48 ($RADEON_PCI)"
        break
      fi
    done
    VA_PACKAGES=(mesa-va-drivers-freeworld.x86_64)
    if $GAMING; then VA_PACKAGES+=(mesa-va-drivers-freeworld.i686); fi
    ROCM_PACKAGES=(rocm-hip rocm-opencl rocminfo)
    ;;
  *)      GPU_LABEL="no NVIDIA or AMD card found" ;;
esac

# Only the two-CCD X3D chips (7900X3D, 7950X3D, 9900X3D, 9950X3D) have the V-Cache
# driver that x3d-mode switches. One-CCD X3D chips need nothing extra.
x3d_cpu()          { [[ "$(grep -m1 '^model name' /proc/cpuinfo)" =~ [79]9[05]0X3D([^0-9A-Z]|$) ]]; }
cpu_name()         { grep -m1 '^model name' /proc/cpuinfo | sed 's/^[^:]*: *//'; }
mesa_version()     { rpm -q --qf '%{VERSION}' mesa-dri-drivers.x86_64 2>/dev/null; }
secure_boot_on()   { [[ "$(mokutil --sb-state 2>/dev/null)" == *enabled* ]]; }
MOK_KEY=/etc/pki/akmods/certs/public_key.der
mok_enrolled()     { [[ -r $MOK_KEY ]] && mokutil --test-key "$MOK_KEY" >/dev/null 2>&1; }
mok_queued() {
  local fingerprint
  fingerprint="$(openssl x509 -in "$MOK_KEY" -inform DER -noout -fingerprint -sha1 2>/dev/null)" || return 1
  [[ $fingerprint == *=?* ]] && mokutil --list-new 2>/dev/null | grep -iF -- "${fingerprint#*=}" >/dev/null
}
newest_kernel()    { rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort -V | tail -1; }
on_newest_kernel() { [[ "$(uname -r)" == "$(newest_kernel)" ]]; }
driver_rpm()       { rpm -q --qf '%{VERSION}' xorg-x11-drv-nvidia 2>/dev/null; }
kmod_for_newest() {
  local required actual kernel
  required="$(driver_rpm)" && [[ -n $required ]] || return 1
  kernel="$(newest_kernel)" && [[ -n $kernel ]] || return 1
  actual="$(modinfo -k "$kernel" -F version nvidia 2>/dev/null)" || return 1
  [[ $actual == "$required" ]]
}
kmod_is_open()     { [[ "$(modinfo -F license nvidia 2>/dev/null)" == *MIT* ]]; }
sb_key_ok()        { have mokutil && { ! secure_boot_on || mok_enrolled; }; }
gl_flatpak() {
  local v
  v="$(driver_rpm)" && [[ $v =~ ^[0-9]+(\.[0-9]+)+$ ]] || return 1
  flatpak info "org.freedesktop.Platform.$1.nvidia-${v//./-}" 1.4
}
x3d_active()       { compgen -G '/sys/bus/platform/drivers/amd_x3d_vcache/*/amd_x3d_mode'; }
x3d_gaming()       { $GAMING && $X3D && x3d_cpu; }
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
hud_layer()        { local rt; rt="$(flatpak info --show-runtime com.heroicgameslauncher.hgl 2>/dev/null)" || return 0; printf '%s' "${rt##*/}"; }
firewall_up()      { [[ "$(firewall-cmd --state 2>/dev/null)" == running ]]; }
root_btrfs()       { [[ "$(findmnt -no FSTYPE /)" == btrfs ]]; }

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
  LAN_PORTS+=(1714:1764/tcp 1714:1764/udp)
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
  if firewall_up; then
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
  else
    absent "Active firewall for $LAN"
  fi
}

# Source-bound exceptions only. --lan has already validated the network.
fw_open() {
  local p rule changed=false
  [[ -n $LAN ]] || return 0
  if firewall_up; then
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
    installed="$(driver_rpm 2>/dev/null)" || installed=""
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

# Epic's Fedora recipe includes intel_iommu=on on AMD as well.
# https://www.easy.ac/support/articles#linux-setup
EAC_ARGS=(lockdown=integrity iommu.passthrough=0 intel_iommu=on sysctl.kernel.kexec_load_disabled=1)
EAC_STATE="$(dirname "$SCRIPT_PATH")/fedora-eac-args.txt"

eac_secure() {
  local state
  state="$(LC_ALL=C mokutil --sb-state 2>/dev/null)" || return 1
  [[ $state == *"SecureBoot enabled"* && $state != *disabled* && $state != *"Setup Mode"* ]]
}

eac_prereqs() {
  local taint
  item "Secure Boot enabled (requires mokutil)" eac_secure
  item "TPM 2.0 (AMD fTPM or Intel PTT)" grep -qx 2 /sys/class/tpm/tpm0/tpm_version_major
  item "IOMMU (AMD-Vi or VT-d)" compgen -G '/sys/class/iommu/*'
  item "Fedora kernel-core for the running kernel" rpm -q "kernel-core-$(uname -r)"
  taint="$(cat /proc/sys/kernel/tainted 2>/dev/null || true)"
  if [[ $taint =~ ^[0-9]+$ ]] && (( (taint & 8192) == 0 )); then
    pass "No unsigned module taint"
  else
    absent "Cannot rule out unsigned modules. Check drivers before lockdown."
  fi
  if [[ -r /sys/kernel/security/lsm ]]; then
    item "BPF LSM active" grep -qw bpf /sys/kernel/security/lsm
  elif [[ $MODE == check ]]; then
    unverified "BPF LSM. Check sudo cat /sys/kernel/security/lsm"
  else
    row INFO "BPF LSM unavailable to this user. Check sudo cat /sys/kernel/security/lsm"
  fi
  row INFO "Epic verifies measured boot, trusted keys and modules separately."
  if [[ $GPU == nvidia ]] || mok_enrolled; then
    row INFO "Locally signed drivers or enrolled owner keys can prevent EAC approval."
  fi
}

# Parse the running command line and boot entries with the same rules.
# grubby removes by key, so ambiguous keys must never be passed for removal.
eac_options() {
  local line=$1 arg word count
  local -a words=()
  EAC_MISSING=()
  read -r -a words <<< "$line"
  for arg in "${EAC_ARGS[@]}"; do
    count=0
    for word in "${words[@]}"; do
      case "$word" in
        "$arg") ((++count)); if (( count == 1 )); then continue; fi ;;
        "${arg%%=*}"|"${arg%%=*}"=*|iommu=*|amd_iommu=*|kexec_load_disabled=*|--) ;;
        *) continue ;;
      esac
      echo "Conflicting or duplicate boot option $word." >&2
      return 1
    done
    if (( count == 0 )); then EAC_MISSING+=("$arg"); fi
  done
}

eac_check() {
  local arg cmdline lockdown=/sys/kernel/security/lockdown
  local sig=/sys/module/module/parameters/sig_enforce
  local -a types=(/sys/kernel/iommu_groups/*/type)
  N_OK=0 N_MISSING=0
  group "Easy Anti-Cheat Linux v2 (current boot)"
  eac_prereqs
  if ! cmdline="$(cat /proc/cmdline)" || ! eac_options "$cmdline"; then
    absent "Review conflicting options in /proc/cmdline"
  else
    for arg in "${EAC_ARGS[@]}"; do
      if [[ " ${EAC_MISSING[*]} " == *" $arg "* ]]; then absent "$arg"; else pass "$arg"; fi
    done
  fi
  item "kexec disabled" grep -qx 1 /proc/sys/kernel/kexec_load_disabled
  if [[ -r $lockdown ]]; then
    item "Lockdown in integrity mode" grep -F '[integrity]' "$lockdown"
  else
    unverified "Lockdown. Check sudo cat $lockdown"
  fi
  # Lockdown itself enforces signed modules even when sig_enforce is N.
  if grep -Fq '[integrity]' "$lockdown" 2>/dev/null || grep -qx Y "$sig" 2>/dev/null; then
    pass "Module signature enforcement"
  else
    unverified "Check module signature enforcement and lockdown"
  fi
  if [[ -r ${types[0]} ]]; then
    item "IOMMU has a translated DMA group" grep -qxE 'DMA(-FQ)?' "${types[@]}"
  else
    unverified "Cannot read IOMMU group types"
  fi
  if have flatpak && flatpak info com.heroicgameslauncher.hgl >/dev/null 2>&1; then
    item "Epic standalone helper for Heroic Flatpak" have easyanticheat_eos_setup
  fi
  note "Local checks cannot confirm game eligibility. Reboot after any boot changes."
  note "For Heroic Flatpak, follow https://www.easy.ac/support/articles#linux-setup"
  (( N_MISSING == 0 ))
}

# Indexes can change across kernel updates. Store a digest of the boot entry
# ID and the exact additions, never a machine ID or the full kernel options.
eac_entries() {
  local data line index="" options="" key
  local -A seen=()
  EAC_INDEX=()
  EAC_OPTIONS=()
  data="$(sudo grubby --info=ALL)" || return 1
  while IFS= read -r line; do
    case "$line" in
      index=*)
        [[ -z $index && $line =~ ^index=([0-9]+)$ ]] || return 1
        index="${BASH_REMATCH[1]}"
        [[ ! ${seen[$index]+yes} ]] || return 1
        seen[$index]=1 ;;
      args=*)
        [[ -n $index && -z $options && $line == args=\"*\" ]] || return 1
        options=$line ;;
      id=*)
        [[ -n $index && -n $options && $line == id=\"?*\" ]] || return 1
        key="$(printf '%s' "$line" | sha256sum)" || return 1
        key=${key%% *}
        [[ ! ${EAC_INDEX[$key]+yes} ]] || return 1
        EAC_INDEX[$key]=$index
        options=${options#args=\"}
        EAC_OPTIONS[$key]=${options%\"}
        index="" options="" ;;
    esac
  done <<< "$data"
  [[ -z $index && ${#EAC_INDEX[@]} -gt 0 ]]
}

# Do not guess by index or discard the record on a partial rollback.
eac_record_present() {
  local id
  if [[ $EAC != undo ]] || $legacy; then return 0; fi
  for id in "${!recorded[@]}"; do
    if [[ ! ${EAC_INDEX[$id]+yes} ]]; then
      echo "Missing boot entry $id. Keep $EAC_STATE and review grubby --info=ALL." >&2
      return 1
    fi
  done
}

eac_change() {
  local key arg line answer action=--args legacy=false
  local -a records=() changes=()
  local -A EAC_INDEX=() EAC_OPTIONS=() before=() planned=() recorded=()
  if [[ -e /run/ostree-booted ]] || ! have grubby; then
    echo "This option requires a conventional Fedora install with grubby." >&2
    exit 1
  fi
  if [[ -L $EAC_STATE || ( -e $EAC_STATE && ! -f $EAC_STATE ) ]]; then
    echo "Unsafe state path: $EAC_STATE" >&2
    exit 1
  fi
  if [[ $EAC == undo ]]; then
    action=--remove-args
    if [[ ! -s $EAC_STATE ]]; then
      echo "No recorded EAC changes in this folder." >&2
      exit 1
    fi
    mapfile -t records < "$EAC_STATE"
    if [[ ${records[0]} != *$'\t'* ]]; then legacy=true; fi
    for line in "${records[@]}"; do
      if $legacy; then key=legacy; arg=$line
      else key=${line%%$'\t'*}; arg=${line#*$'\t'}; fi
      if { ! $legacy && [[ ! $key =~ ^[0-9a-f]{64}$ ]]; } ||
         [[ -z $arg || $arg == *[[:space:]]* || " ${EAC_ARGS[*]} " != *" $arg "* ]]; then
        echo "Invalid EAC record. Review $EAC_STATE." >&2
        exit 1
      fi
      recorded[$key]+=" $arg "
    done
  else
    N_OK=0 N_MISSING=0
    eac_prereqs
    if (( N_MISSING )); then
      echo "Resolve the missing prerequisites first. Boot settings left alone." >&2
      exit 1
    fi
  fi
  eac_entries || { echo "Cannot verify every grubby entry." >&2; exit 1; }
  eac_record_present
  for key in "${!EAC_INDEX[@]}"; do
    if [[ $EAC == undo && -z ${recorded[$key]:-} ]] && ! $legacy; then continue; fi
    before[$key]=${EAC_OPTIONS[$key]}
    eac_options "${before[$key]}"
    changes=()
    if [[ $EAC == enable ]]; then
      for arg in "${EAC_MISSING[@]}"; do
        changes+=("$arg")
        records+=("$key"$'\t'"$arg")
      done
    else
      for arg in "${EAC_ARGS[@]}"; do
        if [[ "${recorded[$key]:-}${recorded[legacy]:-}" == *" $arg "* &&
              " ${EAC_MISSING[*]} " != *" $arg "* ]]; then changes+=("$arg"); fi
      done
    fi
    if (( ${#changes[@]} )); then
      planned[$key]=${changes[*]}
      printf 'Entry %s: %s="%s"\n' "${EAC_INDEX[$key]}" "$action" "${changes[*]}"
    fi
  done
  if [[ $EAC == enable ]]; then
    if (( ! ${#planned[@]} )); then skip "EAC boot arguments. Reboot and run --check --eac"; return; fi
    if [[ -e $EAC_STATE ]]; then
      echo "Review $EAC_STATE or run --undo-eac before making further changes." >&2
      exit 1
    fi
    note "Lockdown can block unsigned drivers, hibernation and some tuning tools."
    note "Disabling kexec affects crash dumps. IOMMU changes may affect passthrough."
  elif $legacy; then
    note "Legacy record. Check /etc/kernel/cmdline, GRUB defaults and kernelopts manually."
  fi
  note "Have disk recovery keys and a working backup before changing boot settings."
  if ! read -r -p "Continue? [y/N] " answer || [[ $answer != [yY] ]]; then
    echo "Cancelled. No changes made."
    exit 1
  fi
  if [[ $EAC == enable ]]; then
    (umask 077; set -C; printf '%s\n' "${records[@]}" > "$EAC_STATE")
  fi
  for key in "${!planned[@]}"; do
    # Avoid ALL, which also rewrites persistent kernel and GRUB defaults.
    if ! eac_entries || [[ ! ${EAC_INDEX[$key]+yes} || ${EAC_OPTIONS[$key]:-} != "${before[$key]}" ]] ||
       ! sudo grubby --update-kernel="${EAC_INDEX[$key]}" "$action=${planned[$key]}" ||
       ! eac_entries || [[ ! ${EAC_INDEX[$key]+yes} ]]; then
      echo "Boot entries changed or grubby failed. Keep $EAC_STATE and review before reboot." >&2
      exit 1
    fi
    eac_options "${EAC_OPTIONS[$key]}"
    for arg in ${planned[$key]}; do
      if [[ $EAC == enable && " ${EAC_MISSING[*]} " == *" $arg "* ]] ||
         [[ $EAC == undo && " ${EAC_MISSING[*]} " != *" $arg "* ]]; then
        echo "Could not verify $arg. Review grubby --info=ALL and $EAC_STATE." >&2
        exit 1
      fi
    done
  done
  if [[ $EAC == undo ]]; then
    eac_entries || { echo "Cannot confirm rollback. Keep $EAC_STATE." >&2; exit 1; }
    eac_record_present
    for key in "${!EAC_INDEX[@]}"; do
      if [[ -z ${recorded[$key]:-} ]] && ! $legacy; then continue; fi
      eac_options "${EAC_OPTIONS[$key]}"
      for arg in "${EAC_ARGS[@]}"; do
        if [[ "${recorded[$key]:-}${recorded[legacy]:-}" == *" $arg "* &&
              " ${EAC_MISSING[*]} " != *" $arg "* ]]; then
          echo "Rollback incomplete for $arg. Keep $EAC_STATE." >&2
          exit 1
        fi
      done
    done
    rm -- "$EAC_STATE"
    note "Reboot to finish undoing the recorded changes. Check newer kernel entries separately."
  else
    note "Keep $EAC_STATE for --undo-eac. Reboot and run --check --eac."
    note "Using Flatpak? See https://www.easy.ac/support/articles#linux-setup for the helper."
  fi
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
  [[ $GPU == nvidia ]] && { $HEROIC || $GAMING; }
}

report() {
  INSTALL_COUNT=0 NEXT_STEPS=()
  N_OK=0 N_MISSING=0 N_REBOOT=0
  printf ' %s, kernel %s\n' "$(cat /etc/fedora-release)" "$(uname -r)"
  printf ' CPU: %s, graphics set up for: %s\n' "$(cpu_name)" "$GPU_LABEL"

  if $ONLY_APPS && $STEAM; then
    item "RPM Fusion repos for Steam" rpm -q rpmfusion-free-release rpmfusion-nonfree-release
  fi
  if ! $ONLY_APPS; then
    group "Base system"
    if $CODECS || $STEAM || [[ $GPU == nvidia ]]; then
      item "RPM Fusion repos" rpm -q rpmfusion-free-release rpmfusion-nonfree-release
    fi
    if on_newest_kernel; then pass "Running the newest installed kernel"
    else wait_reboot "Running the newest installed kernel ($(newest_kernel))"; fi
    case $GPU in
      nvidia)
        item "Secure Boot key enrolled (or Secure Boot off)" sb_key_ok

        group "NVIDIA ($(driver_rpm))"
        nvidia_runtime
        if kmod_is_open; then row INFO "Open NVIDIA kernel module on disk"
        else row INFO "NVIDIA module proprietary or unavailable"; fi
        item "Matching module for the newest kernel" kmod_for_newest
        item "CUDA runtime" rpm -q xorg-x11-drv-nvidia-cuda
        item "Vulkan diagnostic tools" rpm -q vulkan-tools
        if $CODECS; then item "Video acceleration (VA-API)" rpm -q libva-nvidia-driver.x86_64; fi
        ;;
      amd)
        group "AMD graphics (Mesa $(mesa_version))"
        if [[ -n $RADEON_PCI ]]; then
          item "Navi 48 bound to amdgpu" test -d "/sys/bus/pci/drivers/amdgpu/$RADEON_PCI"
        else
          item "amdgpu kernel driver loaded" test -d /sys/module/amdgpu
        fi
        item "Mesa OpenGL" rpm -q mesa-dri-drivers.x86_64
        item "Vulkan diagnostic tools" rpm -q vulkan-tools
        item "GPU firmware" rpm -q amd-gpu-firmware
        item "Vulkan driver (RADV)" rpm -q mesa-vulkan-drivers.x86_64
        if $CODECS; then item "Video acceleration with full codecs (VA-API)" rpm -q "${VA_PACKAGES[@]}"; fi
        ;;
      *)
        group "Graphics"
        row INFO "No NVIDIA or AMD card found: Fedora's Mesa driver is used as it is"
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
    item "ROCm runtime (HIP, OpenCL)" rpm -q "${ROCM_PACKAGES[@]}"
    if [[ ! -r /dev/kfd || ! -w /dev/kfd ]]; then
      row INFO "ROCm needs access to /dev/kfd. Check rocminfo after reboot."
    fi
  fi

  if $CODECS; then
    group "Codecs"
    item "Full ffmpeg" rpm -q ffmpeg
    item "GStreamer plugins" rpm -q gstreamer1-plugin-libav gstreamer1-plugins-bad-freeworld
  fi
  if $CORE; then
    item "Compiler toolchain" rpm -q gcc make cmake clang
  fi
  if $PYTHON; then
    item "Python + pip" rpm -q python3 python3-pip python3-devel
  fi
  if $NODE; then
    item "Node.js and npm" rpm -q nodejs npm
  fi
  if $RUST; then
    item "Rust (rustup) default toolchain, Cargo, analyzer, Clippy and rustfmt" rust_components check
  fi
  if $CONTAINERS; then
    item "Distrobox and Podman" rpm -q distrobox podman
  fi
  if ${apps[vscode]}; then item "VS Code" have code; fi
  if ${apps[cursor]}; then item "Cursor" have cursor; fi
  if ${apps[claude]}; then item "Claude Code" have claude; fi
  if ${apps[opencode]}; then item "OpenCode" have opencode; fi
  if ${apps[codex]}; then item "Codex CLI" have codex; fi
  if ${apps[firefox]}; then item "Firefox" rpm -q firefox; fi
  if ${apps[chromium]}; then item "Chromium" rpm -q chromium; fi

  if $STEAM; then
    item "Steam" rpm -q steam
    item "Steam device rules" rpm -q steam-devices
    item "32-bit graphics libraries for Steam" rpm -q "${STEAM_GPU[@]}"
  fi
  if $HEROIC; then
    item "Heroic" flatpak info com.heroicgameslauncher.hgl
    item "MangoHud for Heroic" flatpak info org.freedesktop.Platform.VulkanLayer.MangoHud "$(hud_layer)"
  fi
  if $GAMING; then
    group "Gaming"
    item "GameMode 64-bit" rpm -q gamemode.x86_64
    item "GameMode 32-bit" rpm -q gamemode.i686
    item "MangoHud 64-bit + 32-bit" rpm -q mangohud.x86_64 mangohud.i686
    item "gamescope" rpm -q gamescope
    item "Lutris" rpm -q lutris
    item "GOverlay" rpm -q goverlay
    item "ProtonUp-Qt" flatpak info net.davidotek.pupgui2
    item "Protontricks" flatpak info com.github.Matoking.protontricks
    item "GPU Screen Recorder" flatpak info com.dec05eba.gpu_screen_recorder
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

  if $SNAPSHOTS && root_btrfs; then
    group "Snapshots"
    item "snapper root config" test -e /etc/snapper/configs/root
    item "Snapshot before each dnf transaction" test -e /etc/dnf/libdnf5-plugins/actions.d/snapper.actions
    item "Btrfs Assistant" rpm -q btrfs-assistant
  elif $SNAPSHOTS; then
    row INFO "Root is not Btrfs. Snapshot setup is skipped."
  fi

  group "Optional"
  if $SUNSHINE; then item "Sunshine game streaming" rpm -q Sunshine
  else extra "Sunshine game streaming" "add with --sunshine" rpm -q Sunshine; fi
  if $SUNSHINE; then check_sunshine; fi
  if [[ -n $LAN ]]; then check_lan; fi
  if $LACT; then
    item "LACT GPU control" rpm -q lact
    item "LACT service running" systemctl -q is-active lactd
  else
    extra "LACT GPU control" "add with --lact" rpm -q lact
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
  {
    printf 'FEDORA SETUP GUIDE\n'
    printf 'Written by fedora-setup.sh on %s\n' "$(date '+%Y-%m-%d %H:%M')"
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
  --undo-x3d checks fedora-x3d-files.txt and removes unchanged files
  created by --x3d. Keep the record. Review edited files manually.
  Reboot after undo. Other settings, apps, drivers and updates stay in place.
PROFILE_HELP
    echo 'Setup checks free space, DNS and package tools before installing.'
    echo 'The final package counts include dependencies and system upgrades.'
    printf 'Check the system:   bash%s\n' "$VERIFY"
    echo 'NVIDIA module versions must match the installed driver before reboot.'
    echo 'EAC undo keeps its record if any recorded boot entry is missing.'
    echo 'Diagnostics omit boot command lines. Review the archive before sharing.'
    printf 'Written for: %s, graphics: %s\n' "$(cpu_name)" "$GPU_LABEL"
    local s2="GameMode" s5="Upscaling" s12="Graphics driver updates"
    if x3d_gaming; then s2="GameMode and X3D"; fi
    case $GPU in
      nvidia) s5="DLSS and Smooth Motion"; s12="NVIDIA driver updates" ;;
      amd)    s5="FSR upscaling" ;;
    esac
    printf '\nCONTENTS\n'
    printf '  %-29s%3s %s\n' \
      "1. Steam launch options" 8. "GPU Screen Recorder" \
      "2. $s2"                  9. "LACT (optional)" \
      "3. MangoHud"             10. "Sunshine (optional)" \
      "4. GOverlay"             11. "Snapshots and disk checks" \
      "5. $s5"                  12. "$s12" \
      "6. Proton, ntsync and HDR" 13. "Anti-cheat" \
      "7. Other game tools"     14. "System settings and how to undo them" \
      ""                        15. "Dev tools and Distrobox" \
      ""                        16. "Controllers" \
      ""                        17. "Current system state"
    cat <<'EOF'


1. STEAM LAUNCH OPTIONS
-----------------------
Where: right-click a game > Properties > General > Launch Options.
First time only: Steam > Settings > Compatibility > enable Steam Play for all titles.

Order matters: VARIABLES first, then tools, then %command% last.

  Everyday:
    gamemoderun mangohud %command%

EOF
    case $GPU in
      nvidia) cat <<'EOF'
  Games with DLSS:
    gamemoderun mangohud dlss-swapper %command%

  Confirm which DLSS is running (GE-Proton or Proton-CachyOS):
    PROTON_DLSS_INDICATOR=1 gamemoderun mangohud dlss-swapper %command%

EOF
      ;;
      amd)
        if [[ -n $RADEON_PCI ]]; then
          printf '  If a Vulkan game uses the Ryzen iGPU, select the Radeon for that game:\n'
          printf '    DRI_PRIME=pci-%s! gamemoderun mangohud %%command%%\n\n' "${RADEON_PCI//[:.]/_}"
        fi
        cat <<'EOF'
  Games with FSR 3.1, upgraded to FSR 4 (GE-Proton or Proton-CachyOS, section 5):
    PROTON_FSR4_UPGRADE=1 gamemoderun mangohud %command%

EOF
      ;;
    esac
    cat <<'EOF'
  Native Wayland window (GE-Proton or Proton-CachyOS):
    PROTON_ENABLE_WAYLAND=1 gamemoderun mangohud %command%

  Through gamescope at your monitor's native mode:
    gamemoderun gamescope -W 3840 -H 2160 -r 240 -f --adaptive-sync --mangoapp -- %command%

  Render at 1440p and upscale with gamescope:
    gamemoderun gamescope -W 3840 -H 2160 -w 2560 -h 1440 -r 240 -f -F fsr --mangoapp -- %command%


EOF
    if x3d_gaming; then cat <<'EOF'
2. GAMEMODE AND X3D
-------------------
"gamemoderun" does the following while a game runs, then undoes it on exit:
  - switches the X3D CPU to cache mode (x3d-mode game)
  - sets the CPU governor to performance

Check that it works, while a game is running:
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
    nvidia) cat <<'EOF'
5. DLSS AND SMOOTH MOTION
-------------------------
"dlss-swapper" is a small wrapper you add per game. It does two things:
  - PROTON_DLSS_UPGRADE=1 makes GE-Proton and Proton-CachyOS download newer DLSS
    files. Other Proton builds, including Proton Experimental, ignore this.
  - It selects the latest DLSS Super Resolution and Ray Reconstruction presets
    and turns on the frame generation override. Those work with any Proton.

How to use it:
  1. Pick GE-Proton or Proton-CachyOS: Properties > Compatibility > Force a specific tool.
  2. Launch options:  gamemoderun mangohud dlss-swapper %command%
  3. To confirm, add PROTON_DLSS_INDICATOR=1 in front. A small DLSS text overlay
     shows in-game. Remove the variable afterwards.

Try it on single-player games first. It changes DLSS files, and how anti-cheat
reacts to that varies by game.

NVIDIA Smooth Motion is frame generation built into the driver, for games without
DLSS Frame Generation. It adds one generated frame between each pair of rendered
frames. That looks smoother, but it doesn't make the game respond faster. It
works with Vulkan, which covers most Windows games running through Proton.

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

  - Games with FSR 3.1: GE-Proton and Proton-CachyOS can swap it for FSR 4,
    which looks clearly better. FSR 4 needs a Radeon RX 9000 card (RDNA 4).
      PROTON_FSR4_UPGRADE=1 gamemoderun mangohud %command%
    RX 7000 cards (RDNA 3) can try PROTON_FSR4_RDNA3_UPGRADE=1 instead. That
    runs FSR 4 in a slower fallback mode, so compare it with the game's own FSR.
    Proton Experimental ignores both. If one stops working, check the GE-Proton
    release notes: these options are still new and can be renamed.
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
Install new Proton builds: open ProtonUp-Qt, press "Add version", pick GE-Proton,
then restart Steam. Choose it under Properties > Compatibility.

ntsync availability depends on the kernel and Proton version. Setup leaves
module loading to the distribution. Check while a game runs with
  lsof /dev/ntsync      should list the game's processes
To turn it off for one game on GE-Proton: PROTON_NO_NTSYNC=1 %command%

HDR: turn it on in KDE (System Settings > Display & Monitor), then in the game.
GE-Proton detects HDR for DX11/DX12 automatically. If a game does not offer it,
try PROTON_ENABLE_WAYLAND=1. Through gamescope, add --hdr-enabled instead.


7. OTHER GAME TOOLS
-------------------
Protontricks installs Windows components into one game's Proton prefix:
  flatpak run com.github.Matoking.protontricks --gui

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
EOF
    if [[ $GPU == amd ]]; then cat <<'EOF'
On AMD it encodes through VA-API. H.264 and HEVC need the full-codec driver the
script installs (mesa-va-drivers-freeworld); Fedora's own Mesa leaves them out.
EOF
    fi
    cat <<'EOF'


9. LACT (optional, install with --lact)
---------------------------------------
GPU control panel: fan curves, power limit and clocks. Start it from the
application menu. Lowering the power limit is the simplest way to cut heat and
noise. Changes need the background service:
  systemctl status lactd
EOF
    case $GPU in
      nvidia) cat <<'EOF'
Your RTX 5090 allows a 400-600 W power limit.
EOF
      ;;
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
Use --lan with your trusted subnet for streaming ports. Keep the admin page
local. Setup leaves Linux capabilities unchanged. Follow Sunshine's guide
for KMS capture if needed.


11. SNAPSHOTS AND DISK CHECKS
-----------------------------
With --snapshots on Btrfs, Snapper takes root snapshots before dnf
transactions. To stop the hook, remove the script's file
/etc/dnf/libdnf5-plugins/actions.d/snapper.actions.
Setup installs Snapper first if needed. It takes a root snapshot before
the main upgrade. Installing Snapper itself is outside this protection.
Snapshot setup keeps existing root configs and leaves the boot menu alone.
Use Btrfs Assistant or sudo snapper -c root list to review snapshots.
Keep backups of your data and any separate /home or /boot filesystems.
Only disable snapper-cleanup.timer if no other config uses it.
Setup does not schedule disk checks. To check a Btrfs root manually, run
  sudo btrfs scrub start /
  sudo btrfs scrub status /


EOF
    case $GPU in
    nvidia) cat <<'EOF'
12. NVIDIA DRIVER UPDATES
-------------------------
After a kernel or driver update, the module is rebuilt in the background, which
takes a few minutes. Before rebooting, confirm it finished by running the
--check command from the top of this file.
"Matching module for the newest kernel" must say OK.

After reboot, run bash fedora-setup.sh --health. Check PCI binding, the
loaded driver and nvidia-smi for each card. Check DRM modesetting for
Wayland. Setup leaves kernel options alone. Cards bound to vfio-pci are
ignored. For older cards, check the supported driver branch first.

On a hybrid laptop, try this Steam launch option for one game if it starts
on integrated graphics. Remove the option to undo it.
  __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia %command%

If you boot to a black screen: restart, pick the previous kernel in the GRUB
menu, then run:
  sudo akmods --force --kernels <new kernel version>

Flatpak apps need a runtime that matches the driver. After a driver update run:
  flatpak update
If --check still shows it as MISSING, Flathub hasn't published it yet.
EOF
    ;;
    amd) cat <<'EOF'
12. GRAPHICS DRIVER UPDATES
---------------------------
The AMD driver is part of the kernel (amdgpu) and of Mesa, so it updates with
the rest of the system and nothing is rebuilt. Flatpak apps bring their own Mesa
and update with: flatpak update

The full-codec video driver (mesa-va-drivers-freeworld) comes from RPM Fusion
and must match the Mesa version exactly. After a Mesa update RPM Fusion can be a
day or two behind. If the versions conflict, retry after the next repo sync.
Check Vulkan devices with vulkaninfo --summary and video codecs with vainfo.
Use --rocm to add AMD compute support to a named profile.
EOF
    ;;
    *) cat <<'EOF'
12. GRAPHICS DRIVER UPDATES
---------------------------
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

On standard Fedora with the stock kernel and grubby, run separately
  bash fedora-setup.sh --check --eac
  bash fedora-setup.sh --eac
Review the proposed boot arguments. Confirm only if you accept the effects.
Reboot, then run the first command again. These commands skip normal setup.

Epic requires lockdown=integrity, iommu.passthrough=0, intel_iommu=on and
sysctl.kernel.kexec_load_disabled=1 on the command line, including on AMD.
Setup changes current entries separately and leaves boot defaults alone.
Check new kernels again. Lockdown can affect hibernation, hardware tools,
PCI passthrough, unsigned modules and kdump. Locally signed NVIDIA drivers
or custom keys can prevent approval. Prefer Fedora's signed AMD driver.

The check looks for conflicts, BPF, lockdown, kexec, translated DMA and
the Heroic Flatpak helper when needed. UNVERIFIED means a check could
not be completed. Check unreadable settings as administrator.
Keep fedora-eac-args.txt here, even after a partial change. To undo, run
  bash fedora-setup.sh --undo-eac
Reboot again. This removes recorded additions from tracked entries.
Check later kernels separately. After undoing v1.6.2 changes, also review
/etc/kernel/cmdline, /etc/default/grub and GRUB kernelopts for old flags.
If boot fails, edit the GRUB entry once, remove those flags from the kernel
line, boot and undo. For conflicting entries, review
  sudo grubby --info=ALL
EAC mode leaves firmware keys alone. Sandboxed launchers such as Heroic
Flatpak also need Epic's standalone EAC helper. Use the link in Epic's
Flatpak section above. Verify the source before granting root access.
From the download folder, run
  chmod +x easyanticheat_eos_setup
  sudo ./easyanticheat_eos_setup install standalone
To remove that helper, run
  sudo easyanticheat_eos_setup uninstall standalone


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

--x3d is optional on supported two-CCD chips. It grants passwordless sudo
for two mode changes. To undo it, remove /etc/sudoers.d/x3d-mode first,
then /usr/local/libexec/x3d-mode-set and /usr/local/bin/x3d-mode. Remove the
matching [custom] hooks and [cpu] entries in ~/.config/gamemode.ini.
To undo a new GameMode group membership, run sudo gpasswd -d "$USER" gamemode
and sign out. Remove /usr/local/bin/dlss-swapper only if setup installed it.
The dev setup may add vscode.repo and cursor.repo in /etc/yum.repos.d/.
Remove only the files setup added if you stop using those repositories.
If dev commands are missing in a new terminal, check that ~/.local/bin,
~/.opencode/bin and ~/.cargo/bin are on PATH.

Upgrading leaves existing settings alone. Review your previous guide before
removing older overrides. Check /etc/sysctl.d/*-gaming-dev.conf, audio
drop-ins for WirePlumber and PipeWire, controller rules, and shader cache
files in ~/.config/environment.d/. Keep any settings you still need.

15. DEV TOOLS AND DISTROBOX
---------------------------
Vendor installer scripts are checked against pinned SHA-256 hashes. If one
changes, use an updated setup release or install that tool independently.
Skip all of this with --no-dev. It covers the compilers, Rust, VS Code, Cursor,
Claude Code, OpenCode, Codex CLI and Distrobox.

Distrobox runs another Linux distro in a container that feels like part of your
desktop. It shares your home folder, GUI, audio and USB devices, so it is useful
when a tool only supports Ubuntu or Arch, or needs libraries that you don't want
on Fedora. Nothing inside the box touches the host system.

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

If Bluetooth is blocked in software, unblock it first.
  rfkill unblock bluetooth
Then pair in System Settings > Bluetooth:
  DualSense: hold Create + PS until the light bar flashes.
  Xbox: hold the small pair button on top until the Xbox logo flashes fast.

Steam: check Settings > Controller. It shows connected controllers and has a
test screen. Adaptive triggers and haptics depend on the game.

Setup leaves Bluetooth and desktop touchpad behavior unchanged.


17. CURRENT SYSTEM STATE
------------------------
Setup and check return nonzero for missing or failed steps. Reboot alone
does not count as a failure. Guide mode only reports file creation.
OK = working   MISSING = not set up   REBOOT = takes effect after a reboot
off = optional and not installed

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
  archive="$dir/fedora-diagnostics-$(date +%Y%m%d-%H%M%S)-$RANDOM.tar.gz"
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
  if ! timeout 8 getent ahosts mirrors.fedoraproject.org >/dev/null 2>&1; then
    note "Could not resolve mirrors.fedoraproject.org. Check your connection or local mirror."
  fi
  if have pgrep && pgrep -x 'dnf|dnf5|rpm' >/dev/null; then
    echo "Another package tool is running. Wait for it to finish." >&2
    return 1
  fi
}

# Count changes in the native package database, including dependencies.
package_inventory() {
  rpm -qa --qf '%{NAME}.%{ARCH} %{EPOCHNUM}:%{VERSION}-%{RELEASE}\n' | LC_ALL=C sort -V | awk '{latest[$1]=$2} END {for (p in latest) print p,latest[p]}'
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
X3D_STATE="$SETUP_DIR/fedora-x3d-files.txt"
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
  if [[ $MODE == check ]]; then eac_check; else eac_change; fi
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
step "Current state"
report
INITIAL_MISSING=$N_MISSING

# Set up rollback before the main upgrade, including on the first run.
if $SNAPSHOTS && root_btrfs; then
  step "Setting up system snapshots"
  need_pkgs snapper

  if sudo snapper -c root get-config >/dev/null 2>&1; then
    skip "snapper root config"
  else
    sudo snapper -c root create-config /
    sudo snapper -c root set-config \
      TIMELINE_CREATE=no NUMBER_CLEANUP=yes NUMBER_LIMIT=10 NUMBER_LIMIT_IMPORTANT=5
  fi

  if $UPDATE; then
    sudo snapper -c root create -c number -d pc-setup-before-upgrade
  fi
  need_pkgs btrfs-assistant libdnf5-plugin-actions
  put_file /etc/dnf/libdnf5-plugins/actions.d/snapper.actions <<'EOF' || true
# Runs once per transaction. A failed snapshot does not block dnf.
pre_transaction:::enabled=host-only:/usr/bin/snapper -c root create -c number -d dnf-pre-transaction
EOF
  sudo systemctl enable --now snapper-cleanup.timer
fi

# 1. System update --------------------------------------------------------
if $UPDATE; then
  step "Updating the system"
  sudo dnf upgrade --refresh -y
fi

# 2. RPM Fusion (free + nonfree) -------------------------------------------
if $CODECS || $STEAM || { ! $ONLY_APPS && [[ $GPU == nvidia ]]; }; then
  step "Enabling RPM Fusion"
  if rpm -q rpmfusion-free-release rpmfusion-nonfree-release >/dev/null 2>&1; then
    skip "RPM Fusion repos"
  else
    FED="$(rpm -E %fedora)"
    sudo dnf install -y \
      "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FED}.noarch.rpm" \
      "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FED}.noarch.rpm"
  fi
fi

# 3-4. Graphics stack for the card found ------------------------------------
MOK_PENDING=false
if ! $ONLY_APPS; then
  case $GPU in
  nvidia)
    # 3. Secure Boot key (only if Secure Boot is on). Only the NVIDIA module needs
    # it: it is built on this PC, so the kernel only loads it signed with this key.
    need_pkgs mokutil
    if secure_boot_on; then
      if mok_enrolled; then
        skip "Secure Boot signing key"
      elif mok_queued; then
        echo "The akmods key is pending. Verify the key before enrolling it at reboot."
        MOK_PENDING=true
      else
        step "Secure Boot is ON: creating a signing key for the NVIDIA module"
        need_pkgs kmodtool akmods openssl
        sudo test -f "$MOK_KEY" || sudo kmodgenca -a
        echo "You'll now set a one-time password. Remember it: you type it once at the blue MOK screen after reboot."
        if [[ -n "$(mokutil --list-new)" ]]; then
          echo "Another key is pending. Review mokutil --list-new before retrying." >&2
          exit 1
        fi
        sudo mokutil --import "$MOK_KEY"
        MOK_PENDING=true
      fi
    fi

    # 4. NVIDIA driver + CUDA runtime
    step "Installing the NVIDIA driver and CUDA runtime"
    need_pkgs akmod-nvidia xorg-x11-drv-nvidia-cuda nvtop vulkan-tools
    # Keep dnf autoremove from ever taking the driver out (RPM Fusion's advice).
    sudo dnf mark user akmod-nvidia >/dev/null 2>&1 || true

    if ! kmod_for_newest; then
      target_kernel="$(newest_kernel)"
      [[ -n $target_kernel ]] || die "Cannot identify a kernel for akmods."
      need_pkgs "kernel-devel-$target_kernel"
      step "Building the NVIDIA kernel module (can take a few minutes)"
      sudo akmods --force --kernels "$target_kernel"
    fi
    if kmod_for_newest; then
      echo "NVIDIA module built: version $(modinfo -k "$(newest_kernel)" -F version nvidia)"
    else
      echo "WARNING: missing or mismatched module. Verify the newest kernel before reboot."
    fi
    ;;
  amd)
    step "Installing AMD firmware, Mesa and Vulkan"
    need_pkgs amd-gpu-firmware mesa-dri-drivers.x86_64 mesa-vulkan-drivers.x86_64 \
      vulkan-tools nvtop
    ;;
  *)
    step "Graphics driver"
    echo "No NVIDIA or AMD card found, so Fedora's Mesa driver stays as it is."
    ;;
  esac
fi
if $CODECS; then
  # 4b. Full codecs + hardware video acceleration ------------------------------
  # Bazzite and Nobara ship these out of the box; stock Fedora has the patent-free set.
  step "Installing full codecs and video acceleration"
  if rpm -q ffmpeg-free >/dev/null 2>&1; then
    note "Review package removals before accepting the codec swap."
    sudo dnf swap ffmpeg-free ffmpeg --allowerasing
  fi
  need_pkgs ffmpeg gstreamer1-plugin-libav gstreamer1-plugins-bad-freeworld libva-utils
  case $GPU in
  nvidia)
    need_pkgs libva-nvidia-driver.x86_64 vdpauinfo
    if $GAMING; then need_pkgs libva-nvidia-driver.i686; fi
    ;;
  amd)
    # Fedora's Mesa leaves out H.264 and HEVC; RPM Fusion's build has them. It sits
    # next to Fedora's (dri-freeworld); --allowerasing replaces the separate
    # mesa-va-drivers package that older Fedora releases still have.
    if rpm -q "${VA_PACKAGES[@]}" >/dev/null 2>&1; then
      skip "mesa-va-drivers-freeworld"
    else
      note "Review package removals before accepting the Mesa codec transaction."
      sudo dnf install --allowerasing "${VA_PACKAGES[@]}"
    fi
    ;;
  esac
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
if $PYTHON; then need_pkgs python3 python3-pip python3-devel; fi
if $NODE; then need_pkgs nodejs npm; fi
if $CORE; then
  # 5. Dev tools -------------------------------------------------------------
  step "Installing dev tools"
  # rpm, not "dnf group list": dnf can stop to ask a question, which would be
  # invisible here and freeze the script.
  if rpm -q make gcc patch >/dev/null 2>&1; then
    skip "development-tools group"
  else
    sudo dnf group install -y development-tools
  fi
  need_pkgs \
    git git-lfs gcc-c++ clang clang-tools-extra cmake ninja-build gdb \
    jq ripgrep fd-find htop curl wget unzip \
    btop fastfetch compsize lm_sensors p7zip
  git lfs install --skip-repo >/dev/null
fi
if $CONTAINERS; then need_pkgs distrobox podman; fi
if $RUST; then
  need_pkgs curl gcc
  # Rust (official rustup: stable toolchain + editor/lint tools)
  step "Installing Rust"
  if have rustup; then
    skip "rustup"
  else
    verified_installer https://sh.rustup.rs \
      ebecdaf415e016c8f33721c5f8fddcd6bfb50e35a571113ff581baa9de4283a1 sh -y --default-toolchain stable
  fi
  # shellcheck disable=SC1091
  if [[ -f $HOME/.cargo/env ]]; then source "$HOME/.cargo/env"; fi
  rust_components install
fi
if ${apps[vscode]}; then
  # 6. VS Code (Microsoft repo) ---------------------------------------------
  step "Installing VS Code"
  if rpm -q code >/dev/null 2>&1; then
    skip "VS Code"
  else
    if [[ -e /etc/yum.repos.d/vscode.repo ]]; then
      skip "existing VS Code repository file"
    else
      put_file /etc/yum.repos.d/vscode.repo <<'EOF' || true
[code]
name=Visual Studio Code
baseurl=https://packages.microsoft.com/yumrepos/vscode
enabled=1
autorefresh=1
type=rpm-md
gpgcheck=1
gpgkey=https://packages.microsoft.com/keys/microsoft.asc
EOF
    fi
    sudo dnf install -y code
  fi
fi
if ${apps[cursor]}; then
  # 6b. Cursor (official repo, same file the Cursor RPM writes) ---------------
  step "Installing Cursor"
  if rpm -q cursor >/dev/null 2>&1; then
    skip "Cursor"
  else
    if [[ -e /etc/yum.repos.d/cursor.repo ]]; then
      skip "existing Cursor repository file"
    else
      put_file /etc/yum.repos.d/cursor.repo <<'EOF' || true
[cursor]
name=Cursor
baseurl=https://downloads.cursor.com/yumrepo
enabled=1
gpgcheck=1
gpgkey=https://downloads.cursor.com/keys/anysphere.asc
repo_gpgcheck=1
EOF
    fi
    sudo dnf install -y cursor || echo "NOTE: Cursor didn't install; get it from https://cursor.com instead."
  fi
fi
if ${apps[claude]} || ${apps[opencode]} || ${apps[codex]}; then need_pkgs curl unzip; fi
if ${apps[claude]}; then
  # 7. Claude Code (native installer, auto-updates) --------------------------
  if have claude; then
    skip "Claude Code"
  else
    step "Installing Claude Code"
    verified_installer https://claude.ai/install.sh \
      2c5506d110560bf618bbe88f678f2c2a0047c86a9c6585fc84976120b1de0b44 bash || MANUAL=true
  fi
fi
if ${apps[opencode]}; then
  if have opencode; then
    skip "OpenCode"
  else
    step "Installing OpenCode"
    verified_installer https://opencode.ai/install \
      46db1938207f40fa82c49e5c3ea55e774e3fc684eda4f0567a3e8b4ee036397b bash || MANUAL=true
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

# 9. Gaming (optional) -----------------------------------------------------
if $STEAM; then
  step "Installing Steam and graphics libraries"
  need_pkgs steam steam-devices "${STEAM_GPU[@]}"
fi
if $GAMING; then
  step "Installing gaming tools"
  need_pkgs \
    gamemode.x86_64 gamemode.i686 mangohud.x86_64 mangohud.i686 gamescope \
    goverlay lsof
  # Same flag Bazzite uses: Lutris fetches its own runners, so skip the weak deps.
  if rpm -q lutris >/dev/null 2>&1; then
    skip "Lutris"
  else
    sudo dnf install -y --setopt=install_weak_deps=False lutris
  fi
fi
if $HEROIC || $GAMING; then
  # Flathub apps. Protontricks is the Flatpak on purpose: the RPM drags in 2 GiB
  # of Wine + mingw. GPU Screen Recorder is Nobara's low-overhead recorder (NVENC
  # on NVIDIA, VA-API on AMD).
  need_pkgs flatpak
  flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  if $HEROIC; then need_flatpaks com.heroicgameslauncher.hgl; fi
  if $GAMING; then
    need_flatpaks net.davidotek.pupgui2 \
      com.github.Matoking.protontricks \
      com.dec05eba.gpu_screen_recorder
  fi
  # Heroic's "Enable Mangohud" needs the layer built for Heroic's own runtime.
  HUD_BRANCH=""
  if $HEROIC; then HUD_BRANCH="$(hud_layer)"; fi
  if [[ -n "$HUD_BRANCH" ]] && ! flatpak info org.freedesktop.Platform.VulkanLayer.MangoHud "$HUD_BRANCH" >/dev/null 2>&1; then
    flatpak install --user -y flathub "org.freedesktop.Platform.VulkanLayer.MangoHud//$HUD_BRANCH" \
      || echo "NOTE: MangoHud for Heroic isn't on Flathub for $HUD_BRANCH yet."
  fi
  # Flatpak games need a GL runtime that matches the NVIDIA driver exactly (Bazzite
  # runs a service for this). Flathub can lag a new driver by a few days. Mesa
  # (AMD, Intel) comes inside the Flatpak runtime, so it needs nothing here.
  if needs_flatpak_gl; then
    if NV_VERSION="$(driver_rpm)" && [[ $NV_VERSION =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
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
fi
if $GAMING; then
  # The group only exists on some builds of GameMode.
  if getent group gamemode >/dev/null; then
    if id -nG "$USER" | grep -qw gamemode; then
      skip "gamemode group"
    else
      sudo usermod -aG gamemode "$USER"
    fi
  fi

  # Per-game wrapper for the newest DLSS (NVIDIA only). Use it as: dlss-swapper %command%
  if [[ $GPU == nvidia ]] && ! have dlss-swapper; then
    put_file /usr/local/bin/dlss-swapper 0755 <<'EOF' || true
#!/usr/bin/bash
# Newest DLSS for one game. Steam launch option: dlss-swapper %command%
# GE-Proton and Proton-CachyOS: download newer DLSS DLLs.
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

# 9b. Optional extras ------------------------------------------------------
if $SUNSHINE; then
  step "Installing Sunshine"
  if rpm -q Sunshine >/dev/null 2>&1; then
    skip "Sunshine"
  else
    sudo dnf copr enable -y lizardbyte/stable
    sudo dnf install -y Sunshine
  fi
  echo "For KMS capture, check Sunshine's instructions. Setup leaves capabilities unchanged."
  enable_sunshine
fi

if $LACT; then
  step "Installing LACT"
  if rpm -q lact >/dev/null 2>&1; then
    skip "LACT"
  else
    sudo dnf copr enable -y ilyaz/LACT
    sudo dnf install -y lact
  fi
  sudo systemctl enable --now lactd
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
if $MOK_PENDING; then
  echo " Next: reboot. At the blue MOK screen: Enroll MOK > Continue > Yes > enter your password."
elif (( N_REBOOT > 0 )); then
  echo " Next: reboot to finish the items marked REBOOT above."
fi
if (( N_MISSING > 0 )) || $MANUAL; then
  echo " Setup incomplete. Check the report and any manual steps above." >&2
  exit 1
fi
