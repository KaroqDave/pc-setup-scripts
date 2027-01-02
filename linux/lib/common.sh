# shellcheck shell=bash
# Shared Linux setup logic sourced by linux-setup.sh before the distro backend.

die() { echo "$*" >&2; exit 1; }

STAGE=0
step() { STAGE=$((STAGE+1)); printf '\n\033[1;34m==> [%d] %s\033[0m\n' "$STAGE" "$*"; }
SKIPS=0
skip() { SKIPS=$((SKIPS + 1)); printf '    already done: %s\n' "$*"; }
note() { printf '    NOTE: %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

overview() {
  printf 'OS    %s\n' "$OS_NAME"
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
    if type(opt) != str or not re.fullmatch(r"--[a-z][a-z0-9-]*", opt):
        sys.exit("Invalid option.")
    print(opt)
PYCFG
}

# Terminal styling used only on interactive terminals (plain when piped).
C_RST='' C_BOLD='' C_DIM='' C_CYAN='' C_GREEN='' C_YELLOW=''
menu_colors_init() {
  if [[ -t 1 ]]; then
    C_RST=$'\033[0m'
    C_BOLD=$'\033[1m'
    C_DIM=$'\033[2m'
    C_CYAN=$'\033[1;36m'
    C_GREEN=$'\033[1;32m'
    C_YELLOW=$'\033[1;33m'
  else
    C_RST='' C_BOLD='' C_DIM='' C_CYAN='' C_GREEN='' C_YELLOW=''
  fi
}

menu_rule() {
  printf '%s------------------------------------------------------------------------%s\n' "$C_DIM" "$C_RST"
}

menu_pause() {
  if [[ -t 0 && -t 1 ]]; then
    echo
    read -r -p 'Press Enter to return to selection...' _ || true
  fi
}

menu_item_label() {
  case "$1" in
    no-update)   printf 'Skip OS upgrade' ;;
    flatpak)     printf 'Flatpak + Flathub' ;;
    rocm)        printf 'AMD ROCm compute' ;;
    gaming)      printf '* All gaming' ;;
    steam)       printf 'Steam' ;;
    lutris)      printf 'Lutris' ;;
    protonplus)  printf 'ProtonPlus' ;;
    firefox)     printf 'Mozilla Firefox' ;;
    chromium)    printf 'Chromium' ;;
    discord)     printf 'Discord' ;;
    obs)         printf 'OBS Studio' ;;
    vlc)         printf 'VLC player' ;;
    dev)         printf '* All dev tools' ;;
    dev-core)    printf 'Git, compilers' ;;
    python)      printf 'Python + pip' ;;
    node)        printf 'Node.js + npm' ;;
    rust)        printf 'Rust (rustup)' ;;
    vscode)      printf 'VS Code' ;;
    cursor)      printf 'Cursor editor' ;;
    antigravity) printf 'Antigravity App' ;;
    claude)      printf 'Claude Code CLI' ;;
    opencode)    printf 'OpenCode CLI' ;;
    codex)       printf 'Codex CLI' ;;
    agy)         printf 'Antigravity CLI' ;;
    *)           printf '' ;;
  esac
}

manage_profiles() {
  local path leaf action target reply index
  local -a files
  menu_colors_init
  while true; do
    files=()
    echo
    menu_rule
    printf '%sSaved profiles%s\n' "$C_CYAN" "$C_RST"
    for path in "$SETUP_DIR"/*.json; do
      [[ -f $path && ! -L $path ]] || continue
      leaf=${path##*/}
      (config_path "$leaf") >/dev/null 2>&1 || continue
      read_config "$path" >/dev/null 2>&1 || continue
      files+=("$leaf")
      printf '  %2d  %s\n' "${#files[@]}" "$leaf"
    done
    if (( ! ${#files[@]} )); then
      echo '  No saved profiles found yet.'
      echo '  Tip: Pick a setup option and press S in the selection screen to save one.'
      return 1
    fi
    echo
    read -r -p 'Profile number (or B to go back): ' index || exit 0
    [[ $index != [bB] ]] || return 1
    [[ $index =~ ^[1-9][0-9]{0,5}$ ]] && (( index <= ${#files[@]} )) || continue
    leaf=${files[index-1]}
    path=$(config_path "$leaf") || continue
    # Revalidate the entire plan, including flag conflicts, before file operations.
    bash "$SCRIPT_PATH" --preview --config "$leaf" >/dev/null || continue
    printf '\nSelected profile: %s%s%s\n' "$C_BOLD" "$leaf" "$C_RST"
    echo '  [E] Load & edit   [R] Rename   [D] Delete   [B] Back'
    read -r -p 'Action: ' action || exit 0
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

group_all_on() {
  local member
  for member in "$@"; do
    ${apps[$member]:-false} || return 1
  done
}

# Render categorized selections shared across preview, check and installation.
# Save only differences from the profile, including explicit opt-outs.
selection_menu() {
  local name mark choice token index file included col section items_str item
  local label color sel_count start end n mode_label upd_label fp_label
  local -a picks=() args numbers section_names section_items
  menu_colors_init
  if $ONLY_DRIVERS; then
    section_names=()
    section_items=()
  elif $ONLY_APPS; then
    section_names=("Options" "Gaming" "Browsers & Apps" "Development")
    section_items=(
      "flatpak"
      "gaming steam lutris protonplus"
      "firefox chromium discord obs vlc"
      "dev dev-core python node rust vscode cursor antigravity claude opencode codex agy"
    )
    apps[flatpak]=$FLATPAK
  else
    section_names=("System & Extras" "Gaming" "Browsers & Apps" "Development")
    section_items=(
      "no-update flatpak rocm"
      "gaming steam lutris protonplus"
      "firefox chromium discord obs vlc"
      "dev dev-core python node rust vscode cursor antigravity claude opencode codex agy"
    )
    apps[no-update]=false
    if ! $UPDATE; then apps[no-update]=true; fi
    apps[flatpak]=$FLATPAK
  fi
  for items_str in "${section_items[@]}"; do
    for item in $items_str; do
      picks+=("$item")
    done
  done

  while true; do
    included=false
    sel_count=0
    args=(--profile "$PROFILE_NAME")
    if $ONLY_DRIVERS; then
      args+=(--drivers-only)
      mode_label='Driver maintenance only'
    elif $ONLY_APPS; then
      args+=(--apps-only)
      mode_label='Apps and dependencies only (no full OS upgrade)'
    else
      mode_label='Full setup (updates, drivers, codecs + selected apps)'
    fi
    for name in "${app_names[@]}"; do
      if ${apps[$name]:-false}; then
        included=true
        sel_count=$((sel_count + 1))
      fi
      if [[ ${apps[$name]:-false} != "${defaults[$name]:-false}" ]]; then
        if ${apps[$name]}; then args+=("--$name"); else args+=("--no-$name"); fi
      fi
    done
    if ! $ONLY_DRIVERS; then
      if ! $ONLY_APPS && ${apps[no-update]:-false}; then args+=(--no-update); fi
      if ${apps[flatpak]:-false}; then args+=(--flatpak); fi
    fi

    echo
    menu_rule
    printf '%sProfile: %s%s   Selected: %d   [x] included   [ ] skipped   (*) group\n' \
      "$C_BOLD" "$PROFILE_NAME" "$C_RST" "$sel_count"
    printf '%sScope: %s%s\n' "$C_DIM" "$mode_label" "$C_RST"
    if $ONLY_APPS && ! $included; then
      printf '%sTip: Enter numbers below to pick apps (e.g. 2 5 or 10-14), then P or R.%s\n' \
        "$C_YELLOW" "$C_RST"
    fi

    index=0
    for section in "${!section_names[@]}"; do
      printf '\n %s%s%s\n' "$C_CYAN" "${section_names[section]}" "$C_RST"
      col=0
      for name in ${section_items[section]}; do
        index=$((index + 1))
        mark=' '
        if [[ $name == gaming ]]; then
          if group_all_on "${game_names[@]}"; then mark=x; fi
        elif [[ $name == dev ]]; then
          if group_all_on "${dev_names[@]}"; then mark=x; fi
        elif ${apps[$name]:-false}; then
          mark=x
        fi
        label="$(menu_item_label "$name")"
        if [[ $mark == x ]]; then color=$C_GREEN
        elif [[ $label == \** ]]; then color=$C_YELLOW
        else color=$C_DIM; fi
        printf '%s %2d [%s] %-12s %-18s%s' "$color" "$index" "$mark" "$name" "$label" "$C_RST"
        col=$((col + 1))
        if (( col % 2 == 0 )); then echo; fi
      done
      if (( col % 2 != 0 )); then echo; fi
    done

    echo
    menu_rule
    printf ' %sActions:%s\n' "$C_BOLD" "$C_RST"
    printf '   %s[R]%s Run setup     %s[P]%s Preview plan   %s[C]%s Check system   %s[S]%s Save profile\n' \
      "$C_GREEN" "$C_RST" "$C_CYAN" "$C_RST" "$C_CYAN" "$C_RST" "$C_CYAN" "$C_RST"
    printf '   %s[D]%s Diagnostics   %s[B]%s Back to menu   %s[Q]%s Exit\n' \
      "$C_CYAN" "$C_RST" "$C_YELLOW" "$C_RST" "$C_DIM" "$C_RST"
    read -r -p 'Toggle numbers (e.g. 2 5 or 14-18) or action: ' choice || exit 0
    if $ONLY_APPS && ! $included && [[ $choice == [pPcCdDsSrR] ]]; then
      echo 'Choose at least one app.'
      continue
    fi
    case $choice in
      p|P) bash "$SCRIPT_PATH" --preview "${args[@]}" || echo "Check the selections."
           menu_pause ;;
      c|C) bash "$SCRIPT_PATH" --check "${args[@]}" || echo "Review missing or unverified items."
           menu_pause ;;
      d|D) bash "$SCRIPT_PATH" --diagnostics "${args[@]}" || echo "Could not collect diagnostics."
           menu_pause ;;
      s|S) read -r -p 'New filename (e.g. my-pc.json): ' file || exit 0
           bash "$SCRIPT_PATH" --export-config "$file" "${args[@]}" || echo "Could not save."
           menu_pause ;;
      r|R)
        upd_label=yes
        if $ONLY_APPS || $ONLY_DRIVERS || ${apps[no-update]:-false}; then upd_label=no; fi
        fp_label=no
        if ${apps[flatpak]:-false}; then fp_label=yes; fi
        echo
        menu_rule
        echo "Ready to run setup: ${args[*]}"
        printf '  Profile: %s   Selected apps: %d   OS upgrade: %s   Flatpak: %s\n' \
          "$PROFILE_NAME" "$sel_count" "$upd_label" "$fp_label"
        if ! read -r -p 'Proceed with setup? [y/N] ' choice || [[ $choice != [yY] ]]; then
          echo 'Cancelled. Returning to selection menu.'
          continue
        fi
        exec bash "$SCRIPT_PATH" "${args[@]}" ;;
      b|B) exec bash "$SCRIPT_PATH" --menu ;;
      q|Q) exit 0 ;;
      *)
        choice="${choice//,/ }"
        read -ra numbers <<< "$choice"
        for token in "${numbers[@]}"; do
          if [[ $token =~ ^([1-9][0-9]?)-([1-9][0-9]?)$ ]]; then
            start=${BASH_REMATCH[1]}
            end=${BASH_REMATCH[2]}
            if (( start > end || end > ${#picks[@]} )); then
              echo "Choose a listed number, range (e.g. 5-7), or action."
              continue
            fi
          elif [[ $token =~ ^[1-9][0-9]?$ ]] && (( token <= ${#picks[@]} )); then
            start=$token
            end=$token
          else
            echo "Choose a listed number, range (e.g. 5-7), or action."
            continue
          fi
          for (( n = start; n <= end; n++ )); do
            name=${picks[n-1]}
            if [[ $name == gaming ]]; then
              if group_all_on "${game_names[@]}"; then
                for item in "${game_names[@]}"; do apps[$item]=false; done
              else
                for item in "${game_names[@]}"; do apps[$item]=true; done
              fi
            elif [[ $name == dev ]]; then
              if group_all_on "${dev_names[@]}"; then
                for item in "${dev_names[@]}"; do apps[$item]=false; done
              else
                for item in "${dev_names[@]}"; do apps[$item]=true; done
              fi
            elif ${apps[$name]:-false}; then
              apps[$name]=false
            else
              apps[$name]=true
            fi
          done
        done ;;
    esac
  done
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

# Shared Flatpak helpers ---------------------------------------------------
flatpak_has_flathub() {
  have flatpak && flatpak remotes --columns=name 2>/dev/null | grep -qx flathub
}

flatpak_has_user_flathub() {
  have flatpak && flatpak remotes --user --columns=name 2>/dev/null | grep -qx flathub
}

flathub_ready() {
  if ! have flatpak; then need_pkgs flatpak; fi
  if ! flatpak_has_user_flathub; then
    flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  fi
  if $FLATPAK; then distro_flatpak_desktop_integration; fi
}

need_flatpaks() {
  local missing=() app
  for app in "$@"; do
    flatpak info "$app" >/dev/null 2>&1 || missing+=("$app")
  done
  if (( ${#missing[@]} == 0 )); then
    skip "Flatpaks ($*)"
  else
    flathub_ready
    flatpak install --user -y flathub "${missing[@]}"
  fi
}

flatpak_apps() {
  have flatpak && [[ -n "$(flatpak list --app --columns=application 2>/dev/null)" ]]
}

gl_flatpak() {
  local v
  v="$(nv_installed_version)" && [[ $v =~ ^[0-9]+(\.[0-9]+)+$ ]] || return 1
  flatpak info "org.freedesktop.Platform.$1.nvidia-${v//./-}" 1.4
}

install_flatpak_nvidia_gl() {
  local nv_version nv_dashed gl
  if ! needs_flatpak_gl; then return 0; fi
  flathub_ready
  if nv_version="$(nv_installed_version)" && [[ $nv_version =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
    nv_dashed="${nv_version//./-}"
    for gl in GL GL32; do
      if ! gl_flatpak "$gl" >/dev/null 2>&1; then
        flatpak install --user -y flathub "org.freedesktop.Platform.$gl.nvidia-$nv_dashed//1.4" \
          || echo "NOTE: Flathub doesn't have $gl for this driver yet; retry later with --check."
      fi
    done
  else
    note "Cannot match Flatpak libraries without a valid NVIDIA driver version."
    MANUAL=true
  fi
}

# Hardware detection -------------------------------------------------------
# The card to set up, from PCI display devices (class 03xx). NVIDIA wins over
# AMD or Intel iGPUs; a discrete AMD Radeon card wins over an iGPU; AMD + Intel
# iGPUs pick boot_vga. Never choose a GPU assigned to vfio-pci.
scan_nvidia() {
  local d address name
  NVIDIA_PCI=()
  NV_LEGACY=""
  for d in /sys/bus/pci/devices/*; do
    [[ -r $d/class && $(<"$d/class") == 0x03* && $(<"$d/vendor") == 0x10de ]] || continue
    [[ ! -L $d/driver || $(readlink "$d/driver") != */vfio-pci ]] || continue
    address="${d##*/}"
    NVIDIA_PCI+=("$address")
    name="$(LC_ALL=C lspci -s "$address" 2>/dev/null || true)"
    # Do not try a Turing-or-newer stack on a known older architecture.
    if [[ $name =~ (GP|GM|GK|GF|GT|G)[0-9]{2,3}([A-Z]*[[:space:]]|$) ||
          $name =~ GeForce[[:space:]](GTX|GT)[[:space:]](10[0-9]{2}|[0-9]{3})([^0-9]|$) ]]; then
      NV_LEGACY="$address"
    fi
  done
  if (( ${#NVIDIA_PCI[@]} )) && distro_has_legacy_nvidia_pkg; then
    NV_LEGACY="installed legacy package"
  fi
}

is_known_amd_igpu_id() {
  case "${1,,}" in
    0x13c0|0x1506|0x150e|0x1586|0x15bf|0x15c8|0x1636|0x1638|0x164c|0x164e|0x1681) return 0 ;;
    *) return 1 ;;
  esac
}

is_discrete_amd_pci() {
  local dir="$1" addr="$2" dev="" name="" vram=""
  [[ -r $dir/device ]] && dev="$(<"$dir/device")"
  if [[ ${dev,,} == 0x7550 ]]; then return 0; fi
  if is_known_amd_igpu_id "$dev"; then return 1; fi
  if have lspci; then
    name="$(LC_ALL=C lspci -s "$addr" 2>/dev/null || true)"
    if [[ $name =~ (Radeon[[:space:]]+(RX|PRO|VII|R9|R7)|Navi[[:space:]]+[0-9]|RDNA) ]] &&
       [[ ! $name =~ (Raphael|Granite[[:space:]]Ridge|Phoenix|Hawk[[:space:]]Point|Strix|Rembrandt|Cezanne|Renoir|Picasso|Raven|Integrated) ]]; then
      return 0
    fi
  fi
  if [[ -r $dir/mem_info_vram_total ]]; then
    vram="$(<"$dir/mem_info_vram_total")"
    if [[ $vram =~ ^[0-9]+$ ]] && (( vram >= 4294967296 )); then return 0; fi
  fi
  return 1
}

detect_gpu() {
  local d v addr boot="" max_vram=0 vram=""
  AMD_PCI=()
  INTEL_PCI=()
  RADEON_PCI=""
  for d in /sys/bus/pci/devices/*; do
    [[ -r $d/class && $(<"$d/class") == 0x03* ]] || continue
    [[ ! -L $d/driver || $(readlink "$d/driver") != */vfio-pci ]] || continue
    v="$(<"$d/vendor")"
    addr="${d##*/}"
    if [[ -r $d/boot_vga && $(<"$d/boot_vga") == 1 ]]; then boot="$v"; fi
    case "$v" in
      0x1002)
        AMD_PCI+=("$addr")
        if [[ -z $RADEON_PCI ]] && is_discrete_amd_pci "$d" "$addr"; then
          RADEON_PCI="$addr"
        fi ;;
      0x8086)
        INTEL_PCI+=("$addr") ;;
    esac
  done
  if [[ -z $RADEON_PCI ]] && (( ${#AMD_PCI[@]} > 1 )); then
    for addr in "${AMD_PCI[@]}"; do
      d="/sys/bus/pci/devices/$addr"
      [[ -r $d/device ]] && is_known_amd_igpu_id "$(<"$d/device")" && continue
      if [[ -r $d/mem_info_vram_total ]]; then
        vram="$(<"$d/mem_info_vram_total")"
        if [[ $vram =~ ^[0-9]+$ ]] && (( vram > max_vram )); then
          max_vram=$vram
          RADEON_PCI="$addr"
        fi
      elif [[ -z $RADEON_PCI ]]; then
        RADEON_PCI="$addr"
      fi
    done
  fi
  if (( ${#NVIDIA_PCI[@]} )); then GPU=nvidia
  elif [[ -n $RADEON_PCI ]]; then GPU=amd
  elif (( ${#AMD_PCI[@]} && ${#INTEL_PCI[@]} )); then
    if [[ $boot == 0x8086 ]]; then GPU=intel; else GPU=amd; fi
  elif (( ${#AMD_PCI[@]} )); then GPU=amd
  elif (( ${#INTEL_PCI[@]} )); then GPU=intel
  else GPU=other; fi
}

cpu_name()  { grep -m1 '^model name' /proc/cpuinfo | sed 's/^[^:]*: *//'; }
amd_cpu()   { grep -q '^vendor_id[[:space:]]*:[[:space:]]*AuthenticAMD$' /proc/cpuinfo; }
intel_cpu() { grep -q '^vendor_id[[:space:]]*:[[:space:]]*GenuineIntel$' /proc/cpuinfo; }

efi_secure_boot_on() {
  local f=/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-e98c0e7ce1d0
  [[ -r $f ]] && [[ "$(od -An -tu1 -j4 -N1 "$f" | tr -d ' ')" == 1 ]]
}

# Shared EAC Linux v2 helpers ----------------------------------------------
# Epic's documented Linux v2 kernel parameters (intel_iommu=on is also included
# on AMD per Epic's guide; iommu.passthrough=0 disables DMA passthrough).
EAC_ARGS=(lockdown=integrity iommu.passthrough=0 intel_iommu=on sysctl.kernel.kexec_load_disabled=1)

eac_secure_boot_ok() {
  local state
  if have mokutil; then
    state="$(LC_ALL=C mokutil --sb-state 2>/dev/null)" || return 1
    [[ $state == *"SecureBoot enabled"* && $state != *disabled* && $state != *"Setup Mode"* ]]
  else
    efi_secure_boot_on
  fi
}

# Parse a kernel command line with strict conflict detection so setup never
# produces duplicate or contradictory security options.
eac_options() {
  local line="${1//$'\n'/ }" arg word count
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

eac_audit_taint_and_mok() {
  local taint mod_dir mod_taint moks=""
  local -a oot_mods=()
  taint="$(cat /proc/sys/kernel/tainted 2>/dev/null || true)"
  if [[ $taint =~ ^[0-9]+$ ]] && (( (taint & 8192) == 0 )); then
    pass "No unsigned module taint"
  else
    absent "Cannot rule out unsigned modules. Check drivers before lockdown."
  fi
  if [[ $taint =~ ^[0-9]+$ ]] && (( (taint & 4096) != 0 )); then
    for mod_dir in /sys/module/*; do
      [[ -r $mod_dir/taint ]] || continue
      mod_taint="$(<"$mod_dir/taint")"
      if [[ $mod_taint == *O* ]]; then oot_mods+=("${mod_dir##*/}"); fi
    done
    row INFO "Out-of-tree kernel module(s) loaded (${oot_mods[*]:-unknown}). Epic requires trusted distribution signatures."
  fi
  if have mokutil; then
    moks="$(LC_ALL=C mokutil --list-enrolled 2>/dev/null || true)"
    if grep -qiE 'akmods|dkms|module secure boot' <<< "$moks"; then
      row INFO "Local MOK key enrolled (akmods/DKMS). Epic may reject locally signed modules."
    fi
  fi
}

eac_check_tpm_log() {
  local tpm_log=/sys/kernel/security/tpm0/binary_bios_measurements
  if [[ -r $tpm_log && -s $tpm_log ]]; then
    pass "TPM 2.0 measured boot event log present"
  elif [[ -r $tpm_log ]]; then
    absent "TPM 2.0 measured boot event log is empty"
  else
    row INFO "TPM 2.0 measured boot log unreadable without root (verify: sudo test -s $tpm_log)"
  fi
}

eac_check_steam_runtime() {
  local p
  for p in \
    "$HOME/.local/share/Steam/steamapps/appmanifest_1826330.acf" \
    "$HOME/.steam/steam/steamapps/appmanifest_1826330.acf" \
    "$HOME/.var/app/com.valvesoftware.Steam/data/Steam/steamapps/appmanifest_1826330.acf" \
    "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/appmanifest_1826330.acf"; do
    if [[ -f $p ]]; then
      pass "Proton EasyAntiCheat Runtime (Steam AppID 1826330) installed"
      return 0
    fi
  done
  row INFO "Proton EasyAntiCheat Runtime (Steam AppID 1826330) not found in default Steam library"
}

eac_runtime_verify() {
  local staged_kargs="${1:-}" arg cmdline lockdown=/sys/kernel/security/lockdown
  local sig=/sys/module/module/parameters/sig_enforce
  local -a types=(/sys/kernel/iommu_groups/*/type) staged_missing=()
  if [[ -n $staged_kargs ]] && eac_options "$staged_kargs" 2>/dev/null; then
    staged_missing=("${EAC_MISSING[@]}")
  else
    staged_kargs=""
  fi
  if ! cmdline="$(cat /proc/cmdline)" || ! eac_options "$cmdline"; then
    absent "Review conflicting options in /proc/cmdline"
  else
    for arg in "${EAC_ARGS[@]}"; do
      if [[ " ${EAC_MISSING[*]} " == *" $arg "* ]]; then
        if [[ -n $staged_kargs && " ${staged_missing[*]} " != *" $arg "* ]]; then
          wait_reboot "$arg (staged in pending deployment; reboot to activate)"
        else
          absent "$arg"
        fi
      else
        pass "$arg"
      fi
    done
  fi
  item "kexec disabled" grep -qx 1 /proc/sys/kernel/kexec_load_disabled
  if [[ -r $lockdown ]]; then
    item "Lockdown in integrity mode" grep -F '[integrity]' "$lockdown"
  else
    unverified "Lockdown. Check sudo cat $lockdown"
  fi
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
  eac_check_tpm_log
  eac_check_steam_runtime
}

enable_nvidia_power_services() {
  local unit
  for unit in nvidia-suspend.service nvidia-hibernate.service nvidia-resume.service; do
    if systemctl list-unit-files --no-legend "$unit" 2>/dev/null |
       awk -v u="$unit" '$1 == u { found=1 } END { exit !found }'; then
      if systemctl -q is-enabled "$unit" 2>/dev/null; then
        skip "$unit"
      else
        sudo systemctl enable "$unit" || note "Could not enable $unit."
      fi
    fi
  done
}

# Status report helpers ----------------------------------------------------
NEXT_STEPS=()
N_OK=0 N_MISSING=0 N_REBOOT=0 INSTALL_COUNT=0
reset_counts()     { N_OK=0; N_MISSING=0; N_REBOOT=0; }
mark_manual()      { MANUAL=true; }
mark_mok_pending() { MOK_PENDING=true; }
app_selected()     { ${apps[$1]:-false}; }
row() {
  printf '  %-8s %s\n' "$1" "$2"
  case $1 in
    MISSING|UNVERIFIED|REBOOT) NEXT_STEPS+=("$1  $2") ;;
  esac
}
group()       { printf '\n %s\n' "$1"; }
pass()        { row OK "$1"; N_OK=$((N_OK + 1)); }
absent()      { row MISSING "$1"; N_MISSING=$((N_MISSING + 1)); }
unverified()  { row UNVERIFIED "$1"; N_MISSING=$((N_MISSING + 1)); }
wait_reboot() { row REBOOT "$1"; N_REBOOT=$((N_REBOOT + 1)); }

# item LABEL TEST...: the test passes or the thing is missing.
item() {
  local label="$1"; shift
  if "$@" >/dev/null 2>&1; then
    pass "$label"
  elif [[ $MODE == preview ]]; then
    case "$1" in
      rpm|pkg_ok|flatpak|app_ok|browser_ok|steam_ok|lutris_ok|protonplus_ok|have|gl_flatpak|rust_components|flatpak_has_flathub)
        INSTALL_COUNT=$((INSTALL_COUNT + 1))
        absent "$label (install or repair)" ;;
      *) absent "$label (check or configure)" ;;
    esac
  else
    absent "$label"
  fi
}

# extra LABEL HINT TEST...: optional, so never counted as missing.
extra() {
  local label="$1" hint="$2"; shift 2
  if "$@" >/dev/null 2>&1; then row OK "$label"; else row off "$label ($hint)"; fi
}

# Module presence alone does not prove that the GPU is usable. Check PCI
# binding and the management library independently, including hybrid laptops.
nvidia_runtime() {
  local address binding version installed="" metrics="" row_text modeset
  if [[ -n $NV_LEGACY ]]; then
    unverified "Legacy NVIDIA hardware or driver ($NV_LEGACY). Select the supported branch manually."
  fi
  version="$(cat /sys/module/nvidia/version 2>/dev/null || true)"
  if [[ -n $version ]]; then
    installed="$(nv_installed_version 2>/dev/null)" || installed=""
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

amd_runtime() {
  local address binding vram="" temp_file temp="" info=""
  local -a targets=()
  if [[ -d /sys/module/amdgpu ]]; then
    pass "amdgpu kernel module loaded"
  elif [[ -d /sys/module/radeon ]]; then
    row INFO "Legacy radeon kernel module loaded"
  else
    absent "amdgpu kernel module not loaded"
  fi
  if [[ -n $RADEON_PCI ]]; then
    targets=("$RADEON_PCI")
  else
    targets=("${AMD_PCI[@]}")
  fi
  for address in "${targets[@]}"; do
    binding="$(readlink "/sys/bus/pci/devices/$address/driver" 2>/dev/null || true)"
    binding="${binding##*/}"
    if [[ $binding == amdgpu || -d /sys/bus/pci/drivers/amdgpu/$address ]]; then
      pass "AMD $address bound to amdgpu"
    elif [[ $binding == radeon ]]; then
      row INFO "AMD $address uses legacy radeon driver"
    else
      absent "AMD $address uses ${binding:-no driver} (expected amdgpu)"
      continue
    fi
    info=""
    if [[ -r /sys/bus/pci/devices/$address/mem_info_vram_total ]]; then
      vram="$(<"/sys/bus/pci/devices/$address/mem_info_vram_total")"
      if [[ $vram =~ ^[0-9]+$ ]] && (( vram > 0 )); then
        info="$((vram / 1048576)) MiB VRAM"
      fi
    fi
    for temp_file in /sys/bus/pci/devices/"$address"/hwmon/hwmon*/temp1_input; do
      if [[ -r $temp_file ]]; then
        temp="$(awk '{printf "%.1f C", $1/1000}' "$temp_file" 2>/dev/null || true)"
        if [[ -n $temp ]]; then info="${info:+$info, }$temp"; fi
        break
      fi
    done
    if [[ -n $info ]]; then row INFO "AMD $address telemetry: $info"; fi
  done
  if compgen -G '/usr/share/vulkan/icd.d/radeon_icd*.json' >/dev/null; then
    pass "RADV Vulkan ICD present"
  else
    row INFO "RADV Vulkan ICD not found in /usr/share/vulkan/icd.d"
  fi
}

intel_runtime() {
  local address binding temp_file temp=""
  if [[ -d /sys/module/xe ]]; then
    pass "Intel xe kernel module loaded"
  elif [[ -d /sys/module/i915 ]]; then
    pass "Intel i915 kernel module loaded"
  else
    absent "Intel graphics kernel module (xe/i915) not loaded"
  fi
  for address in "${INTEL_PCI[@]}"; do
    binding="$(readlink "/sys/bus/pci/devices/$address/driver" 2>/dev/null || true)"
    binding="${binding##*/}"
    if [[ $binding == xe || $binding == i915 ||
          -d /sys/bus/pci/drivers/xe/$address || -d /sys/bus/pci/drivers/i915/$address ]]; then
      pass "Intel $address bound to ${binding:-xe/i915}"
    else
      absent "Intel $address uses ${binding:-no driver} (expected xe or i915)"
      continue
    fi
    for temp_file in /sys/bus/pci/devices/"$address"/hwmon/hwmon*/temp1_input; do
      if [[ -r $temp_file ]]; then
        temp="$(awk '{printf "%.1f C", $1/1000}' "$temp_file" 2>/dev/null || true)"
        if [[ -n $temp ]]; then row INFO "Intel $address temperature: $temp"; fi
        break
      fi
    done
  done
  if compgen -G '/usr/share/vulkan/icd.d/intel*icd*.json' >/dev/null; then
    pass "Intel Vulkan ICD present"
  else
    row INFO "Intel Vulkan ICD not found in /usr/share/vulkan/icd.d"
  fi
}

run_health() {
  local sensor rtc_local=""
  overview
  if command -v mokutil >/dev/null; then mokutil --sb-state || echo "Secure Boot unverified"
  elif efi_secure_boot_on; then echo "SecureBoot enabled"
  else echo "Secure Boot unverified"; fi
  if [[ -r /sys/class/tpm/tpm0/tpm_version_major ]]; then
    echo "TPM version $(cat /sys/class/tpm/tpm0/tpm_version_major)"
  else echo "TPM unverified"; fi
  if have timedatectl; then
    rtc_local="$(timedatectl show -p LocalRTC --value 2>/dev/null || true)"
    if [[ $rtc_local == yes ]]; then
      row INFO "Hardware clock (RTC) is in local time. For Windows dual-boot, prefer UTC (windows-setup.cmd -utc and sudo timedatectl set-local-rtc 0)."
    elif [[ $rtc_local == no ]]; then
      echo "Hardware clock (RTC): UTC"
    fi
  fi
  if [[ -n ${WAYLAND_DISPLAY:-}${DISPLAY:-} ]] && command -v kscreen-doctor >/dev/null; then
    kscreen-doctor -o || echo "Displays unverified"
  else
    echo "Displays unverified"
  fi
  if [[ -r /sys/devices/system/cpu/amd_pstate/prefcore ]]; then
    echo "AMD preferred cores $(cat /sys/devices/system/cpu/amd_pstate/prefcore)"
  else echo "AMD preferred core support unverified"; fi
  if [[ -d /sys/class/bluetooth/hci0 ]]; then echo "Bluetooth controller detected"
  else echo "Bluetooth controller unverified"; fi
  for sensor in /sys/class/nvme/nvme*/device/hwmon/hwmon*/temp1_input /sys/class/nvme/nvme*/hwmon*/temp1_input; do
    if [[ -r $sensor ]]; then awk '{printf "NVMe temperature %.1f C\n",$1/1000}' "$sensor"; fi
  done
  echo "Verify memory speed, EXPO and preferred cores in firmware."
  case $GPU in
    nvidia)
      nvidia_runtime
      (( N_MISSING == 0 )) || exit 1 ;;
    amd)
      amd_runtime
      (( N_MISSING == 0 )) || exit 1 ;;
    intel)
      intel_runtime
      (( N_MISSING == 0 )) || exit 1 ;;
  esac
  exit 0
}

# Rust and AI coding CLIs (pinned vendor installers) -----------------------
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

install_rustup_verified() {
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
}

antigravity_app_ok() {
  have antigravity-app || have antigravity ||
    compgen -G "$HOME/Applications/Antigravity*.AppImage" >/dev/null ||
    compgen -G "$HOME/.local/bin/Antigravity*.AppImage" >/dev/null
}

install_ai_tools() {
  if ${apps[claude]} || ${apps[opencode]} || ${apps[codex]} || ${apps[agy]}; then
    if ! have curl || ! have unzip; then need_pkgs curl unzip; fi
  fi
  if ${apps[claude]}; then
    if have claude; then
      skip "Claude Code"
    else
      step "Installing Claude Code"
      if ! distro_try_repo_pkg claude-code; then
        verified_installer https://claude.ai/install.sh \
          2c5506d110560bf618bbe88f678f2c2a0047c86a9c6585fc84976120b1de0b44 bash || MANUAL=true
      fi
    fi
  fi
  if ${apps[opencode]}; then
    if have opencode; then
      skip "OpenCode"
    else
      step "Installing OpenCode"
      if ! distro_try_repo_pkg opencode; then
        verified_installer https://opencode.ai/install \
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
  if ${apps[agy]}; then
    if have agy; then
      skip "Antigravity CLI"
    else
      step "Installing Antigravity CLI"
      verified_installer https://antigravity.google/cli/install.sh \
        588bcc376fb7c3ba60f3720bccb3c431644e1e19aebffb32db2be857dcbd15d5 bash || MANUAL=true
    fi
  fi
}

# Report and guide ---------------------------------------------------------
report() {
  INSTALL_COUNT=0 NEXT_STEPS=()
  N_OK=0 N_MISSING=0 N_REBOOT=0
  distro_report_header
  distro_report_apps_prereqs
  if ! $ONLY_APPS; then
    distro_report_base_and_gpu
  fi
  if needs_flatpak_gl; then
    item "Flatpak GL runtime matches the driver" gl_flatpak GL
    item "Flatpak 32-bit GL runtime matches the driver" gl_flatpak GL32
  fi
  if $ROCM && [[ $GPU != amd ]]; then
    unverified "ROCm requires a primary AMD GPU"
  fi
  if $ROCM && [[ $GPU == amd ]]; then
    distro_report_rocm
    if [[ ! -r /dev/kfd || ! -w /dev/kfd ]]; then
      row INFO "ROCm needs access to /dev/kfd. Check rocminfo after reboot."
    fi
  fi

  if $CODECS; then
    group "Codecs"
    distro_report_codecs
  fi
  distro_report_gaming
  distro_report_apps_and_dev

  group "Optional"
  if $FLATPAK; then
    item "Flatpak package manager" have flatpak
    item "Flathub repository" flatpak_has_flathub
    distro_report_flatpak_extra
  else
    extra "Flatpak and Flathub" "add with --flatpak" flatpak_has_flathub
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
  fi
}

write_guide() {
  {
    printf '%s SETUP GUIDE\n' "$(distro_title)"
    printf 'Written by linux-setup.sh (%s) on %s\n' "$OS_ID" "$(date '+%Y-%m-%d %H:%M')"
    printf 'Refresh this file:  bash%s\n' "$REFRESH"
    echo "Setup $SETUP_VERSION, profile $PROFILE_NAME"
    show_plan | fold -s -w 80
    echo "Graphics: $GPU_LABEL"
    if $STEAM; then echo 'Open Steam once to finish its runtime setup.'; fi
    if $PROTONPLUS; then echo 'Use ProtonPlus to install GE-Proton or other compatibility tools.'; fi
    if $FLATPAK; then echo 'Sign out and back in if new Flatpak apps do not appear in the menu yet.'; fi
    if $ROCM && [[ $GPU == amd ]]; then echo 'Run rocminfo after reboot to check local GPU compute access.'; fi
    echo 'Use --diagnostics with your selections for a local archive of checks,'
    echo 'kernel graphics messages and hardware details. Review it before sharing.'
    echo 'Delete the diagnostics archive in this folder when finished.'
    cat <<'PROFILE_HELP'

Profiles and maintenance
  Run bash linux-setup.sh with no arguments to open the interactive menu.
  In the menu, [x] marks included items. Enter space-separated numbers to
  toggle items or groups. P previews, C checks, D collects diagnostics,
  S saves a profile, R runs setup and B goes back.
  Choose M on the main menu to edit, rename or delete saved JSON profiles,
  or E for Easy Anti-Cheat (EAC v2) checks, setup and rollback.
  Setup runs append a local log to <distro>-setup.log in this folder.
  --profile minimal selects updates and drivers.
  --profile gaming adds codecs, GPU gaming dependencies, Steam, Lutris and
  ProtonPlus (skipping what the distribution already pre-installs).
  --profile developer adds codecs and development tools.
  --profile workstation combines gaming and developer.
  Add --flatpak to configure Flatpak + Flathub (and avoid Ubuntu Snaps).
  Add --rocm on AMD GPUs for local ROCm compute packages.
  Without a profile, individual flags start from minimal:
    --gaming --steam --lutris --protonplus
    --browsers --firefox --chromium --discord --obs --vlc
    --dev --dev-core --python --node --rust --editors --ai-tools
    --vscode --cursor --antigravity --claude --opencode --codex --agy
  Use --no- before a name to exclude it from a profile or group. Examples:
    bash linux-setup.sh --preview --profile developer --no-cursor
    bash linux-setup.sh --preview --profile gaming --firefox --flatpak
  --drivers-only skips upgrades and apps. --apps-only installs only selected
  apps and their dependencies (including 32-bit gaming libs when needed).
  --rust checks the default rustup toolchain, including Cargo, Clippy,
  rustfmt and rust-analyzer. Setup selects stable if no default is set.
  --export-config my-pc.json saves options only. Load with --profile custom
  or --config my-pc.json.
PROFILE_HELP
    printf 'Check the system:   bash%s\n' "$VERIFY"
    echo 'NVIDIA module versions must match the installed driver before reboot.'
    if [[ $OS_ID == fedora || $OS_ID == bazzite || $OS_ID == silverblue || $OS_ID == kinoite || $OS_ID == fedora-atomic || $OS_ID == ubuntu || $OS_ID == linuxmint ]]; then
      echo 'EAC undo keeps its record if verification fails.'
    fi
    echo 'Diagnostics omit boot command lines. Review the archive before sharing.'
    printf 'Written for: %s, graphics: %s\n' "$(cpu_name)" "$GPU_LABEL"
    printf '\nCONTENTS\n'
    printf '  1. Gaming (Steam, Lutris, ProtonPlus)\n'
    printf '  2. Updates and graphics drivers\n'
    printf '  3. Anti-cheat (EAC v2)\n'
    printf '  4. Dev tools and Flatpak\n'
    printf '  5. Repositories and how to undo them\n'
    printf '  6. Current system state\n'
    cat <<'EOF'


1. GAMING (STEAM, LUTRIS, PROTONPLUS)
-------------------------------------
Steam: open Steam > Settings > Compatibility and enable Steam Play for all
titles.
ProtonPlus: open ProtonPlus to install GE-Proton or other Proton builds for
Steam and Lutris, then restart Steam.
Lutris: manages non-Steam games and Wine/Proton runners.
EOF
    if [[ $GPU == amd && -n $RADEON_PCI ]]; then
      printf '\nIf a Vulkan game uses an integrated GPU instead of the Radeon, add to launch options:\n'
      printf '  DRI_PRIME=pci-%s! %%command%%\n' "${RADEON_PCI//[:.]/_}"
    fi
    cat <<'EOF'


2. UPDATES AND GRAPHICS DRIVERS
-------------------------------
EOF
    distro_guide_drivers
    cat <<'EOF'


3. ANTI-CHEAT (EAC v2)
----------------------
For games such as Fortnite, check Epic's current Linux v2 instructions:
https://www.easy.ac/support/articles#linux-setup
The Steam Proton runtime alone cannot satisfy these boot requirements.
Back up BitLocker and TPM-bound disk recovery keys before boot changes.
Check UEFI Secure Boot, TPM 2.0 (AMD fTPM) and IOMMU (AMD-Vi) in firmware.
Never clear the TPM for this setup. Local checks cannot prove Epic will
accept the measured boot chain, enrolled keys or loaded modules.

EOF
    distro_guide_eac
    cat <<'EOF'


4. DEV TOOLS AND FLATPAK
------------------------
Vendor installer scripts (Rustup, Claude Code, OpenCode, Codex CLI,
Antigravity CLI) are checked against pinned SHA-256 hashes. If one changes,
use an updated setup release or install that tool independently.
If dev commands are missing in a new terminal, check that ~/.local/bin,
~/.opencode/bin and ~/.cargo/bin are on PATH.
Add --flatpak to configure Flatpak and the user Flathub remote.

EOF
    distro_guide_dev
    cat <<'EOF'


5. REPOSITORIES AND HOW TO UNDO THEM
------------------------------------
Setup leaves the distribution's network, firewall, memory, audio, snapshot,
controller and kernel tuning defaults alone.
EOF
    distro_guide_undo
    cat <<'EOF'


6. CURRENT SYSTEM STATE
-----------------------
Setup and check return nonzero for missing or failed steps. Reboot alone
does not count as a failure. Guide mode only reports file creation.
OK = working   MISSING = not set up   REBOOT = takes effect after a reboot
off = optional and not installed   INFO = system details for reference

EOF
    report
  } > "$GUIDE_FILE"
}

# Collect a local archive with the current checks. No privilege elevation.
diagnostics() (
  umask 077
  local dir tmp archive file log_src
  local -a entries=(system.txt setup-check.txt kernel.txt)
  dir="$(dirname "$SCRIPT_PATH")"
  tmp="$(mktemp -d "$dir/.diagnostics-XXXXXXXX")"
  trap 'rm -rf -- "$tmp"' EXIT
  archive="$dir/$OS_ID-diagnostics-$(date +%Y%m%d-%H%M%S)-$RANDOM.tar.gz"
  {
    date -Is
    echo "Setup version: $SETUP_VERSION"
    echo "Distribution: $OS_NAME ($OS_ID)"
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
      --no-hostname -n 5000 2>/dev/null | grep -Ei 'amdgpu|radeon|nvidia|nouveau|i915|xe|drm|pcie.*error|machine check|hardware error|gpu.*(reset|timeout)' |
      sed -E 's#(/home/)[^/ ]+#\1[user]#g; s/([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}/[address]/g' > "$tmp/kernel.txt"; then
    echo 'No matching kernel messages available to this account.' > "$tmp/kernel.txt"
  fi
  log_src="$dir/$OS_ID-setup.log"
  if [[ -f $log_src && -r $log_src && ! -L $log_src ]]; then
    tail -n 500 "$log_src" | sed -E $'s/\x1b\\[[0-9;]*[A-Za-z]//g' > "$tmp/setup-log.txt" 2>/dev/null || :
    if [[ -s $tmp/setup-log.txt ]]; then entries+=(setup-log.txt); fi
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
  tar -C "$tmp" -czf "$tmp/report.tar.gz" "${entries[@]}"
  mv -n "$tmp/report.tar.gz" "$archive"
  [[ ! -e $tmp/report.tar.gz ]] || exit 1
  echo "Created $archive"
  echo "Review the text for private details before sharing it."
)

LOG_FILE=""
LOG_TEE_PID=""
LOG_FIFO=""
stop_setup_log() {
  if [[ -n ${LOG_TEE_PID:-} ]]; then
    exec 1>&3 2>&4 3>&- 4>&-
    wait "$LOG_TEE_PID" 2>/dev/null || true
    LOG_TEE_PID=""
  fi
  if [[ -n ${LOG_FIFO:-} ]]; then
    rm -f -- "$LOG_FIFO"
    LOG_FIFO=""
  fi
}

start_setup_log() {
  local size=0
  LOG_FILE="$SETUP_DIR/$OS_ID-setup.log"
  if [[ -L $LOG_FILE ]]; then
    note "Skipping setup log ($LOG_FILE is a symlink)."
    LOG_FILE=""
    return 0
  fi
  if [[ -f $LOG_FILE ]]; then
    size="$(stat -c '%s' "$LOG_FILE" 2>/dev/null || echo 0)"
    if [[ $size =~ ^[0-9]+$ ]] && (( size > 5242880 )); then
      mv -f -- "$LOG_FILE" "$LOG_FILE.prev" 2>/dev/null || true
    fi
  fi
  if ! (umask 077 && touch -- "$LOG_FILE" && chmod 600 -- "$LOG_FILE") 2>/dev/null; then
    note "Could not open setup log $LOG_FILE."
    LOG_FILE=""
    return 0
  fi
  LOG_FIFO="$(mktemp -u "$SETUP_DIR/.log-fifo-XXXXXXXX")"
  if ! (umask 077 && mkfifo "$LOG_FIFO") 2>/dev/null; then
    LOG_FIFO=""
    return 0
  fi
  printf '\n=== linux-setup.sh (%s) %s started %s ===\n' \
    "$OS_ID" "$SETUP_VERSION" "$(date '+%Y-%m-%d %H:%M:%S')" >> "$LOG_FILE"
  exec 3>&1 4>&2
  tee -a "$LOG_FILE" < "$LOG_FIFO" >&3 &
  LOG_TEE_PID=$!
  exec 1>"$LOG_FIFO" 2>&1
  trap stop_setup_log EXIT
  trap 'stop_setup_log; exit 130' INT
  trap 'stop_setup_log; exit 143' TERM
}

# Planning allowances, not download sizes. A rerun may already have the packages.
space_plan() {
  local system=1 home=1 root_info home_info
  if $ROCM && [[ $GPU == amd ]]; then system=$((system + 12)); fi
  if $STEAM; then system=$((system + 1)); home=$((home + 2)); fi
  if $LUTRIS; then system=$((system + 1)); fi
  if $PROTONPLUS; then home=$((home + 1)); fi
  if $FLATPAK; then home=$((home + 1)); fi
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
  local drivers=true
  if $ONLY_APPS; then echo 'Scope: apps only'; drivers=false
  elif $ONLY_DRIVERS; then echo 'Scope: drivers only'
  else echo 'Scope: setup'; fi
  echo "Selected apps and groups: ${selected_apps[*]:-none}"
  echo "System upgrade: $UPDATE   Drivers: $drivers   Codecs: $CODECS   Flatpak: $FLATPAK"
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
  distro_preflight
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

# Argument parsing and main pipeline ---------------------------------------
set_mode() {
  [[ $MODE == apply ]] || die "Choose one action."
  MODE=$1
}

eac_menu() {
  local eac_choice eac_mode
  menu_colors_init
  case "$OS_ID" in
    cachyos|arch|endeavouros) eac_mode="CachyOS linux-cachyos-eac + eac-setup" ;;
    ubuntu|linuxmint) eac_mode="Canonical pre-signed kernel/NVIDIA + GRUB (Global or Dedicated + Start Menu)" ;;
    fedora) eac_mode="Fedora grubby per-entry kargs (verified rollback)" ;;
    bazzite|silverblue|kinoite|fedora-atomic) eac_mode="rpm-ostree kargs (verified rollback)" ;;
    pop) eac_mode="Read-only readiness check (systemd-boot / System76 kernel)" ;;
    *) eac_mode="$OS_NAME" ;;
  esac
  while true; do
    echo
    menu_rule
    printf '%sAnti-Cheat (EAC v2)%s\n' "$C_CYAN" "$C_RST"
    printf '%s  System: %s%s\n' "$C_DIM" "$eac_mode" "$C_RST"
    cat <<'EACMENU'

  1  Check readiness     Verify UEFI, Secure Boot, TPM 2.0, IOMMU and boot args
  2  Enable EAC v2       Configure EAC v2 for this distribution
  3  Reboot into EAC     One-shot cold reboot into dedicated EAC boot entry
  4  Undo EAC v2         Remove recorded EAC v2 boot changes
  B  Back
EACMENU
    read -r -p 'Choose: ' eac_choice || exit 0
    case $eac_choice in
      1) exec bash "$SCRIPT_PATH" --check --eac ;;
      2) exec bash "$SCRIPT_PATH" --eac ;;
      3) exec bash "$SCRIPT_PATH" --eac-boot ;;
      4) exec bash "$SCRIPT_PATH" --undo-eac ;;
      b|B) return 0 ;;
      *) echo "Choose a listed option." ;;
    esac
  done
}

run_linux_setup() {
  local choice raw arg name
  MENU=false
  if (( $# == 0 )) || [[ ${1:-} == --menu ]]; then
    MENU=true
    (( $# <= 1 )) || die "Use --menu alone."
    menu_colors_init
    printf '%s========================================================================%s\n' "$C_CYAN" "$C_RST"
    printf '  %sPC setup %s%s  —  %s\n' "$C_BOLD" "$SETUP_VERSION" "$C_RST" "$OS_NAME"
    printf '%s========================================================================%s\n' "$C_CYAN" "$C_RST"
    overview
    while true; do
      echo
      printf '%s  New here? Start with [1] Recommended gaming or [2] Choose profile.%s\n' "$C_YELLOW" "$C_RST"
      printf '%s  Nothing changes until you review your selection and confirm with R.%s\n' "$C_DIM" "$C_RST"
      printf '\n%sMain Menu%s\n' "$C_BOLD" "$C_RST"
      printf '\n %sSetup%s\n' "$C_CYAN" "$C_RST"
      cat <<'MAINMENU_SETUP'
  1  Recommended gaming    Updates, drivers, and gaming stack
  2  Choose profile        Pick minimal, gaming, developer, workstation, or saved
  3  Customize             Start minimal and pick everything yourself
  4  Drivers only          Install or update graphics/system drivers only
  5  Apps only             Install selected apps without a full OS upgrade
MAINMENU_SETUP
      printf '\n %sTools & Checks%s\n' "$C_CYAN" "$C_RST"
      cat <<'MAINMENU_TOOLS'
  6  Check system          Inspect what is installed (read-only, no changes)
  7  Diagnostics           Collect local troubleshooting archive
  8  Write guide           Generate the offline setup guide file
  H  Hardware health       Inspect GPU, drivers, and RTC status
  E  Anti-Cheat (EAC v2)   Check readiness, enable, reboot into, or undo EAC v2
MAINMENU_TOOLS
      printf '\n %sProfiles & Recovery%s\n' "$C_CYAN" "$C_RST"
      cat <<'MAINMENU_PROFILES'
  9  Resume                Load saved profile (my-pc.json)
  M  Saved profiles        Load, rename, or delete saved JSON profiles
  Q  Exit
MAINMENU_PROFILES
      echo
      read -r -p 'Choose: ' choice || exit 0
      case $choice in
        1) set -- --profile gaming; break ;;
        2)
          echo
          printf '%sChoose a starting profile (you can customize every item next):%s\n' "$C_CYAN" "$C_RST"
          cat <<'PROFILES'
  1  minimal       Updates and drivers only
  2  gaming        Updates, drivers, codecs, and gaming stack
  3  developer     Updates, drivers, codecs, and dev tools (editors, AI tools)
  4  workstation   Gaming and developer combined
  5  custom        Load saved my-pc.json from this folder
  B  Back
PROFILES
          read -r -p 'Profile (1-5 or name, B back): ' choice || exit 0
          case "$choice" in
            1) choice=minimal ;;
            2) choice=gaming ;;
            3) choice=developer ;;
            4) choice=workstation ;;
            5) choice=custom ;;
            b|B|'') continue ;;
          esac
          case $choice in
            minimal|gaming|developer|workstation) set -- --profile "$choice"; break ;;
            custom)
              if [[ ! -f $SETUP_DIR/my-pc.json ]]; then
                echo "No saved my-pc.json found. Use M to pick a profile or S in the selection menu to save one."
                continue
              fi
              set -- --profile custom; break ;;
            *) echo "Unknown profile. Choose minimal, gaming, developer, workstation or custom." ;;
          esac ;;
        3) set -- --profile minimal; break ;;
        4) set -- --drivers-only; break ;;
        5) set -- --apps-only; break ;;
        6) exec bash "$SCRIPT_PATH" --check ;;
        7) exec bash "$SCRIPT_PATH" --diagnostics ;;
        8) exec bash "$SCRIPT_PATH" --guide ;;
        9)
          if [[ ! -f $SETUP_DIR/my-pc.json ]]; then
            echo "No saved my-pc.json found in $SETUP_DIR. Use M to pick a saved profile or S in the selection menu to save one."
            continue
          fi
          set -- --profile custom; break ;;
        e|E) eac_menu ;;
        m|M)
          if manage_profiles; then
            set -- --config "$PROFILE_FILE"; break
          fi ;;
        h|H) exec bash "$SCRIPT_PATH" --health ;;
        q|Q) exit 0 ;;
        *) echo "Choose a listed option." ;;
      esac
    done
  fi

  # Read data only. The same allowlist and conflicts apply to files and CLI.
  PROFILE_NAME="" CONFIG="" EXPORT_FILE="" MODE=apply
  CLI=()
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
      --check|--guide|--preview|--health|--diagnostics) set_mode "${1#--}" ;;
      *) CLI+=("$1") ;;
    esac
    shift
  done
  if [[ $MODE == health ]]; then
    [[ -z $CONFIG$PROFILE_NAME && ${#CLI[@]} == 0 ]] || die "Run --$MODE by itself."
  fi
  if [[ $PROFILE_NAME == custom ]]; then
    if [[ -z $CONFIG ]]; then CONFIG="$(config_path my-pc.json)"; fi
    PROFILE_NAME=""
  fi
  SAVED=()
  if [[ -n $CONFIG ]]; then
    [[ -f $CONFIG ]] || die "Missing configuration."
    raw="$(read_config "$CONFIG")"
    mapfile -t lines <<< "$raw"
    PROFILE_NAME="${PROFILE_NAME:-${lines[0]}}"
    SAVED=("${lines[@]:1}")
  fi
  set -- "${SAVED[@]}" "${CLI[@]}"
  MANUAL=false UPDATE=true EAC=off FLATPAK=false
  ONLY_APPS=false ONLY_DRIVERS=false
  NO_DEV=false NO_GAMING=false EXPLICIT_APP=false MOK_PENDING=false
  game_names=(steam lutris protonplus)
  extra_app_names=(firefox chromium discord obs vlc)
  dev_names=(dev-core python node rust vscode cursor antigravity claude opencode codex agy)
  app_names=("${game_names[@]}" "${extra_app_names[@]}" "${dev_names[@]}" rocm)
  declare -gA apps=() defaults=()
  for arg in "$@"; do
    case "$arg" in
      --gaming)
        for name in "${game_names[@]}"; do apps[$name]=true; done
        EXPLICIT_APP=true ;;
      --dev)
        for name in "${dev_names[@]}"; do apps[$name]=true; done
        EXPLICIT_APP=true ;;
      --editors) apps[vscode]=true apps[cursor]=true; EXPLICIT_APP=true ;;
      --ai-tools)
        apps[antigravity]=true apps[claude]=true apps[opencode]=true apps[codex]=true apps[agy]=true
        EXPLICIT_APP=true ;;
      --browsers) apps[firefox]=true apps[chromium]=true; EXPLICIT_APP=true ;;
      --steam|--lutris|--protonplus)
        apps[${arg#--}]=true; EXPLICIT_APP=true ;;
      --firefox|--chromium|--discord|--obs|--vlc)
        apps[${arg#--}]=true; EXPLICIT_APP=true ;;
      --dev-core|--python|--node|--rust|--rocm)
        apps[${arg#--}]=true; EXPLICIT_APP=true ;;
      --vscode|--cursor|--antigravity|--claude|--opencode|--codex|--agy)
        apps[${arg#--}]=true; EXPLICIT_APP=true ;;
      --no-steam|--no-lutris|--no-protonplus)
        apps[${arg#--no-}]=false ;;
      --no-firefox|--no-chromium|--no-discord|--no-obs|--no-vlc)
        apps[${arg#--no-}]=false ;;
      --no-dev-core|--no-python|--no-node|--no-rust|--no-rocm)
        apps[${arg#--no-}]=false ;;
      --no-vscode|--no-cursor|--no-antigravity|--no-claude|--no-opencode|--no-codex|--no-agy)
        apps[${arg#--no-}]=false ;;
      --drivers-only) ONLY_DRIVERS=true; UPDATE=false ;;
      --apps-only) ONLY_APPS=true; UPDATE=false ;;
      --no-update) UPDATE=false ;;
      --no-dev) NO_DEV=true ;;
      --no-gaming) NO_GAMING=true ;;
      --eac) EAC=enable ;;
      --eac-boot) EAC=boot ;;
      --undo-eac) EAC=undo ;;
      --flatpak) FLATPAK=true ;;
      --no-flatpak) FLATPAK=false ;;
      *) die "Unknown option: $arg" ;;
    esac
  done
  if [[ $EAC != off ]]; then
    [[ -z $CONFIG$PROFILE_NAME && $# == 1 && ( $MODE == apply || ( $MODE == check && $EAC == enable ) ) ]] ||
      die "Use EAC mode separately. Only --eac accepts --check."
  fi
  if $ONLY_DRIVERS && [[ $# != 1 || -n $PROFILE_NAME && $PROFILE_NAME != minimal ]]; then die "Use --drivers-only alone."; fi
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
  if [[ $PROFILE_NAME == workstation || $PROFILE_NAME == developer ]]; then
    for name in "${dev_names[@]}"; do defaults[$name]=true; done
  fi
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
  export CORE=${apps[dev-core]} PYTHON=${apps[python]} NODE=${apps[node]} RUST=${apps[rust]}
  ROCM=${apps[rocm]}
  STEAM=${apps[steam]} LUTRIS=${apps[lutris]} PROTONPLUS=${apps[protonplus]}
  GAMING_DEPS=false
  if $STEAM || $LUTRIS || $PROTONPLUS; then GAMING_DEPS=true; fi
  CODECS=false
  if ! $ONLY_APPS && [[ $PROFILE_NAME != minimal ]]; then CODECS=true; fi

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
  GUIDE_FILE="$SETUP_DIR/$OS_ID-setup-guide.txt"

  scan_nvidia
  detect_gpu
  distro_init_gpu

  if [[ $MODE == health ]]; then run_health; fi
  if [[ $MODE == preview ]]; then
    echo "PC setup $SETUP_VERSION"
    echo "Preview ($PROFILE_NAME). OK stays unchanged. MISSING needs installation or review."
    show_plan
    space_plan
    if $UPDATE; then echo "Will update system packages. Kernel or driver changes may need a reboot."
    else echo "No system upgrade. Driver changes may need a reboot."; fi
    if $ONLY_APPS; then echo "Skipping driver setup. Apps can add dependencies."; fi
    if $ROCM && [[ $GPU != amd ]]; then echo "ROCm skipped without a primary AMD GPU."; fi
    if $FLATPAK; then echo "Will set up Flatpak and Flathub."; fi
    report
    exit 0
  fi
  if [[ $MODE == diagnostics ]]; then diagnostics; exit; fi
  if [[ $EAC != off ]]; then distro_handle_eac; exit; fi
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

  if [[ $GPU == nvidia && -n $NV_LEGACY ]] && { ! $ONLY_APPS || $GAMING_DEPS || $FLATPAK; }; then
    die "Legacy NVIDIA hardware or driver ($NV_LEGACY). Use the distro's legacy driver instructions before setup."
  fi

  step "Pre-install checks"
  preflight
  start_setup_log
  START_SECONDS=$SECONDS
  PKG_BEFORE="$(package_inventory)" || PKG_BEFORE=""
  distro_pre_apply

  step "Current state"
  report
  INITIAL_MISSING=$N_MISSING

  distro_update_system
  distro_install_repos_and_gpu
  if $CODECS; then distro_install_codecs; fi
  if $FLATPAK; then
    step "Setting up Flatpak and Flathub"
    if flatpak_has_flathub && distro_flatpak_desktop_ok; then
      skip "Flatpak and Flathub"
    else
      flathub_ready
    fi
  fi
  if $ROCM && [[ $GPU == amd ]]; then
    if (( ${#ROCM_PACKAGES[@]:-0} )); then
      step "Installing ROCm for local AI"
      need_pkgs "${ROCM_PACKAGES[@]}"
    else
      note "ROCm is not installed directly on $OS_ID. Use a container or distro tool."
    fi
  elif $ROCM; then
    note "ROCm skipped. No primary AMD GPU detected."
    MANUAL=true
  fi
  distro_install_gaming
  distro_install_apps_and_dev
  install_ai_tools
  install_flatpak_nvidia_gl

  step "Final state"
  report
  write_guide

  step "Done"
  package_summary
  printf 'Checks missing or unverified %d before, %d now. Skipped steps %d. Elapsed %ds.\n' \
    "$INITIAL_MISSING" "$N_MISSING" "$SKIPS" "$((SECONDS - START_SECONDS))"
  echo " Verified checks $N_OK. Reboot checks $N_REBOOT. Manual attention $MANUAL."
  echo " Instructions: $GUIDE_FILE"
  if [[ -n ${LOG_FILE:-} ]]; then echo " Log: $LOG_FILE"; fi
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
}
