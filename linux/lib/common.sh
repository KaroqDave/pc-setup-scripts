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

# Render the same resolved selections used by preview and installation.
# Save only differences from the profile, including explicit opt-outs.
selection_menu() {
  local name mark choice token index file included
  local -a picks=("${app_names[@]}") args numbers
  if $ONLY_DRIVERS; then
    picks=()
  elif ! $ONLY_APPS; then
    picks+=(no-update sunshine lact snapshots x3d flatpak)
    apps[no-update]=false
    if ! $UPDATE; then apps[no-update]=true; fi
    apps[sunshine]=$SUNSHINE apps[lact]=$LACT apps[snapshots]=$SNAPSHOTS
    apps[x3d]=$X3D apps[flatpak]=$FLATPAK
  fi
  while true; do
    included=false
    args=(--profile "$PROFILE_NAME")
    printf '\nProfile %s   [x] included   [ ] skipped\n' "$PROFILE_NAME"
    if $ONLY_DRIVERS; then args+=(--drivers-only); echo 'Driver maintenance only.'
    elif $ONLY_APPS; then
      args+=(--apps-only)
      if $FLATPAK; then args+=(--flatpak); fi
      echo 'Apps and dependencies only.'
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

flathub_ready() {
  need_pkgs flatpak
  flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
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

hud_layer() {
  local rt
  rt="$(flatpak info --show-runtime com.heroicgameslauncher.hgl 2>/dev/null)" || return 0
  printf '%s' "${rt##*/}"
}

install_heroic_mangohud_layer() {
  local branch
  branch="$(hud_layer)"
  if [[ -n $branch ]] && ! flatpak info org.freedesktop.Platform.VulkanLayer.MangoHud "$branch" >/dev/null 2>&1; then
    flathub_ready
    flatpak install --user -y flathub "org.freedesktop.Platform.VulkanLayer.MangoHud//$branch" \
      || echo "NOTE: MangoHud for Heroic isn't on Flathub for $branch yet."
  fi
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
# AMD or Intel iGPUs; discrete Navi 48 wins over an iGPU; AMD + Intel picks
# boot_vga. Never choose a GPU assigned to vfio-pci as the host driver target.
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
          $name =~ GeForce[[:space:]](GTX|GT)[[:space:]](10[0-9]{2}|[0-9]{3})[^0-9] ]]; then
      NV_LEGACY="$address"
    fi
  done
  if (( ${#NVIDIA_PCI[@]} )) && distro_has_legacy_nvidia_pkg; then
    NV_LEGACY="installed legacy package"
  fi
}

detect_gpu() {
  local d v ids="" boot=""
  RADEON_PCI=""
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

# Only the two-CCD X3D chips (7900X3D, 7950X3D, 9900X3D, 9950X3D) have the V-Cache
# driver that x3d-mode switches. One-CCD X3D chips need nothing extra.
x3d_cpu()      { [[ "$(grep -m1 '^model name' /proc/cpuinfo)" =~ [79]9[05]0X3D([^0-9A-Z]|$) ]]; }
cpu_name()     { grep -m1 '^model name' /proc/cpuinfo | sed 's/^[^:]*: *//'; }
x3d_active()   { compgen -G '/sys/bus/platform/drivers/amd_x3d_vcache/*/amd_x3d_mode'; }
amd_cpu()      { grep -q '^vendor_id[[:space:]]*:[[:space:]]*AuthenticAMD$' /proc/cpuinfo; }
x3d_gaming()   { $GAMING && $X3D && x3d_cpu; }
root_btrfs()   { [[ "$(findmnt -no FSTYPE /)" == btrfs ]]; }
subid_ok()     { grep -q "^$USER:" /etc/subuid 2>/dev/null && grep -q "^$USER:" /etc/subgid 2>/dev/null; }
distrobox_ok() { have distrobox && have podman && subid_ok; }

efi_secure_boot_on() {
  local f=/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-e98c0e7ce1d0
  [[ -r $f ]] && [[ "$(od -An -tu1 -j4 -N1 "$f" | tr -d ' ')" == 1 ]]
}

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

# Sunshine and LAN firewall helpers (firewalld + ufw) ----------------------
ufw_status() {
  if [[ ${MODE:-check} == apply ]]; then sudo env LC_ALL=C ufw status
  else LC_ALL=C ufw status; fi
}
ufw_on() {
  have ufw && ufw_status | grep '^Status: active' >/dev/null
}
firewall_up()  { [[ "$(firewall-cmd --state 2>/dev/null)" == running ]]; }
firewalld_on() { firewall_up; }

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
  if [[ ${OS_ID:-} == fedora ]] || have kdeconnectd || pkg_ok kdeconnect; then
    LAN_PORTS+=(1714:1764/tcp 1714:1764/udp)
  fi
  if $STEAM; then LAN_PORTS+=(27031:27036/udp 27036:27037/tcp 27040/tcp); fi
  if $SUNSHINE; then LAN_PORTS+=(47984/tcp 47989/tcp 48010/tcp 47998:48000/udp); fi
}
lan_rule() {
  local port="${1%/*}"
  echo "rule family=ipv4 source address=$LAN port port=${port/:/-} protocol=${1#*/} accept"
}
check_lan() {
  local p scope rule status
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
      rpm|pkg_ok|flatpak|app_ok|browser_ok|steam_ok|have|distrobox_ok|gl_flatpak|rust_components|flatpak_has_flathub)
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

run_health() {
  local sensor
  overview
  if command -v mokutil >/dev/null; then mokutil --sb-state || echo "Secure Boot unverified"
  elif efi_secure_boot_on; then echo "SecureBoot enabled"
  else echo "Secure Boot unverified"; fi
  if [[ -r /sys/class/tpm/tpm0/tpm_version_major ]]; then
    echo "TPM version $(cat /sys/class/tpm/tpm0/tpm_version_major)"
  else echo "TPM unverified"; fi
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
  if [[ $GPU == nvidia ]]; then
    nvidia_runtime
    (( N_MISSING == 0 )) || exit 1
  fi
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

install_ai_tools() {
  if ${apps[claude]} || ${apps[opencode]} || ${apps[codex]}; then need_pkgs curl unzip; fi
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
}

install_gamemode_group_and_dlss() {
  if getent group gamemode >/dev/null; then
    if id -nG "$USER" | grep -qw gamemode; then
      skip "gamemode group"
    else
      sudo usermod -aG gamemode "$USER"
    fi
  fi
  if [[ $GPU == nvidia ]]; then
    if have dlss-swapper; then
      skip "dlss-swapper"
    else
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
  if $ROCM && [[ $GPU != amd && $PROFILE_NAME != default ]]; then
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
  distro_report_dev_and_browsers
  distro_report_gaming

  if x3d_gaming; then
    group "Ryzen X3D"
    item "x3d-mode helper" x3d_helper /usr/local/bin/x3d-mode
    item "x3d-mode setter" x3d_helper /usr/local/libexec/x3d-mode-set
    row INFO "Check the two passwordless X3D commands separately with sudo -l."
    item "X3D driver active (BIOS CPPC = Driver)" x3d_active
  fi

  group "Storage"
  if systemctl -q is-active fstrim.timer 2>/dev/null; then row INFO "Periodic SSD TRIM active"
  else row INFO "Check discard mount options or fstrim.timer for SSD TRIM"; fi
  distro_report_storage_extra

  if $SNAPSHOTS; then
    distro_report_snapshots
  fi

  group "Optional"
  if $FLATPAK; then
    item "Flatpak package manager" have flatpak
    item "Flathub repository" flatpak_has_flathub
    distro_report_flatpak_extra
  else
    extra "Flatpak and Flathub" "add with --flatpak" flatpak_has_flathub
  fi
  distro_report_optional_apps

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

write_guide() {
  local protontricks
  protontricks="$(distro_protontricks_cmd)"
  {
    printf '%s SETUP GUIDE\n' "$(distro_title)"
    printf 'Written by linux-setup.sh (%s) on %s\n' "$OS_ID" "$(date '+%Y-%m-%d %H:%M')"
    printf 'Refresh this file:  bash%s\n' "$REFRESH"
    echo "Setup $SETUP_VERSION, profile $PROFILE_NAME"
    show_plan | fold -s -w 80
    echo "Graphics: $GPU_LABEL"
    if $STEAM; then echo 'Open Steam once to finish its runtime setup.'; fi
    if $HEROIC; then echo 'Check the game runner and MangoHud settings in Heroic.'; fi
    if $FLATPAK; then echo 'Sign out and back in if new Flatpak apps do not appear in the menu yet.'; fi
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
  Add --flatpak to set up Flatpak + Flathub (and avoid Snap browsers on
  Ubuntu/Kubuntu).
  Without a profile, individual selectors start from minimal. Choose
  --dev-core --python --node --rust --editors --ai-tools --containers
  --steam --heroic --gaming-tools or --browsers (Firefox and Chromium).
  Pick --vscode --cursor --claude --opencode --codex --firefox --chromium
  separately. Use --no- before an individual name to skip it. Examples:
    --preview --profile developer --no-cursor --no-claude
    --preview --profile gaming --no-heroic --firefox --flatpak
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
PROFILE_HELP
    printf '  --undo-x3d checks %s-x3d-files.txt and removes unchanged files\n' "$OS_ID"
    echo '  created by --x3d. Keep the record. Review edited files manually.'
    echo '  Reboot after undo. Other settings, apps, drivers and updates stay in place.'
    echo 'Setup checks free space, DNS and package tools before installing.'
    echo 'The final package counts include dependencies and system upgrades.'
    printf 'Check the system:   bash%s\n' "$VERIFY"
    echo 'NVIDIA module versions must match the installed driver before reboot.'
    if [[ $OS_ID == fedora ]]; then
      echo 'EAC undo keeps its record if any recorded boot entry is missing.'
    fi
    echo 'Diagnostics omit boot command lines. Review the archive before sharing.'
    printf 'Written for: %s, graphics: %s\n' "$(cpu_name)" "$GPU_LABEL"
    local s2="GameMode" s5="Upscaling" s12="Updates and graphics drivers"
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
      "5. $s5"                  12. "$s12" \
      "6. Proton, ntsync and HDR" 13. "Anti-cheat" \
      "7. Other game tools"     14. "System settings and how to undo them" \
      ""                        15. "Dev tools, Flatpak and Distrobox" \
      ""                        16. "Controllers" \
      ""                        17. "Current system state"
    cat <<'EOF'


1. STEAM LAUNCH OPTIONS
-----------------------
Where: right-click a game > Properties > General > Launch Options.
First time only: Steam > Settings > Compatibility > enable Steam Play for all
titles.
EOF
    if [[ $OS_ID == cachyos ]]; then
      echo 'On CachyOS you can pick proton-cachyos as the default compatibility tool.'
    fi
    cat <<'EOF'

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
  Games with FSR 3.1, upgraded to FSR 4 (GE-Proton or Proton-CachyOS):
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

Set CPPC Dynamic Preferred Cores to Driver in the BIOS. While a game runs:
  gamemoded -s      should say "gamemode is active"
  x3d-mode          should say "x3d-mode: cache"

Manual control:
  x3d-mode          show the current mode
  x3d-mode game     cache mode, best for most games
  x3d-mode dev      frequency mode, best for compiling and general work

Cache mode is a preference. The CPU favours the V-Cache cores, but a busy game
can still use the others. Core pinning is off, so games get every thread.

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
    if [[ $OS_ID == cachyos ]]; then
      echo
      echo 'CachyOS also ships "game-performance". Use gamemoderun or game-performance,'
      echo 'not both together.'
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
"dlss-swapper" is a small wrapper you add per game. It selects the latest DLSS
Super Resolution and Ray Reconstruction presets and turns on the frame
generation override. With PROTON_DLSS_UPGRADE=1, GE-Proton and Proton-CachyOS
also download newer DLSS files. Other Proton builds ignore that variable.

How to use it:
  1. Pick GE-Proton or Proton-CachyOS:
     Properties > Compatibility > Force a specific tool.
  2. Launch options:  gamemoderun mangohud dlss-swapper %command%
  3. To confirm, add PROTON_DLSS_INDICATOR=1 in front. A small DLSS text overlay
     shows in-game. Remove the variable afterwards.

Try it on single-player games first. It changes DLSS files, and how anti-cheat
reacts to that varies by game.

NVIDIA Smooth Motion is frame generation built into the driver, for games
without DLSS Frame Generation. It adds one generated frame between each pair of
rendered frames. It works with Vulkan, covering most Proton games.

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
    Proton Experimental ignores both.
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
Install new Proton builds: open ProtonUp-Qt, press "Add version", pick
GE-Proton, then restart Steam. Choose it under Properties > Compatibility.

ntsync availability depends on the kernel and Proton version. Setup leaves
module loading to the distribution. Check while a game runs with
  lsof /dev/ntsync      should list the game's processes
To turn it off for one game: PROTON_NO_NTSYNC=1 %command%

HDR: turn it on in your desktop display settings, then in the game. GE-Proton
and Proton-CachyOS detect HDR for DX11/DX12 automatically. If a game does not
offer it, try PROTON_ENABLE_WAYLAND=1. Through gamescope, add --hdr-enabled.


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
the last few minutes so you can save a clip after something happens.
EOF
    distro_guide_recorder_note
    cat <<'EOF'


9. LACT (optional, install with --lact)
---------------------------------------
GPU control panel: fan curves, power limit and clocks. Start it from the
application menu. Lowering the power limit is the simplest way to cut heat and
noise. Changes need the background service:
  systemctl status lactd
EOF
    if [[ $GPU == amd ]]; then cat <<'EOF'
On AMD, fan curves and the power limit work right away. Changing clocks and
voltages also needs overclocking unlocked in the kernel driver. LACT can do
that for you ("Enable AMD Overclocking" in its menu); reboot afterwards.
EOF
    fi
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
EOF
    distro_guide_snapshots
    cat <<'EOF'
Snapshot setup keeps existing root configs and leaves the boot menu alone.
Use Btrfs Assistant or sudo snapper -c root list to review snapshots.
Keep backups of your data and any separate /home or /boot filesystems.
Only disable snapper-cleanup.timer if no other config uses it.
Setup does not schedule disk checks. To check a Btrfs root manually, run
  sudo btrfs scrub start /
  sudo btrfs scrub status /


12. UPDATES AND GRAPHICS DRIVERS
--------------------------------
EOF
    distro_guide_drivers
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

EOF
    distro_guide_eac
    cat <<'EOF'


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
for two mode changes. Use --undo-x3d to remove unchanged recorded files, or
remove /etc/sudoers.d/x3d-mode first, then /usr/local/libexec/x3d-mode-set,
/usr/local/bin/x3d-mode and the hooks in ~/.config/gamemode.ini.
To undo a new GameMode group membership, run sudo gpasswd -d "$USER" gamemode
and sign out. Remove /usr/local/bin/dlss-swapper only if setup installed it.
EOF
    distro_guide_undo
    cat <<'EOF'
If dev commands are missing in a new terminal, check that ~/.local/bin,
~/.opencode/bin and ~/.cargo/bin are on PATH.

Upgrading leaves existing settings alone. Review your previous guide before
removing older overrides. Check /etc/sysctl.d/*-gaming-dev.conf, audio
drop-ins for WirePlumber and PipeWire, controller rules, and shader cache
files in ~/.config/environment.d/. Keep any settings you still need.


15. DEV TOOLS, FLATPAK AND DISTROBOX
------------------------------------
Vendor installer scripts are checked against pinned SHA-256 hashes. If one
changes, use an updated setup release or install that tool independently.
Skip dev setup with --no-dev. It covers compilers, Python, Node.js, Rust,
VS Code, Cursor, Claude Code, OpenCode, Codex CLI and Distrobox.
Add --flatpak to configure Flatpak and the user Flathub remote.

EOF
    distro_guide_dev
    cat <<'EOF'
Distrobox runs another Linux distro in a container that feels like part of your
desktop. It shares your home folder, GUI, audio and USB devices, so it is
useful when a tool needs libraries from another distribution.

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

If Bluetooth is blocked in software, unblock it first:
  rfkill unblock bluetooth
Pair in your desktop Bluetooth settings:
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
off = optional and not installed   INFO = system details for reference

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
  local drivers=true sharing=disabled
  if $ONLY_APPS; then echo 'Scope: apps only'; drivers=false
  elif $ONLY_DRIVERS; then echo 'Scope: drivers only'
  else echo 'Scope: setup'; fi
  if [[ -n $LAN ]]; then sharing=enabled; fi
  echo "Selected apps and groups: ${selected_apps[*]:-none}"
  echo "System upgrade: $UPDATE   Drivers: $drivers   Codecs: $CODECS"
  echo "Snapshots: $SNAPSHOTS   X3D: $X3D   Flatpak: $FLATPAK   Sunshine: $SUNSHINE   LACT: $LACT"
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

# X3D helper and rollback --------------------------------------------------
# Track only files this run actually created. Never read deletion paths
# from state. Validate every recorded file before removing any of them.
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

install_x3d_helper() {
  local sudoers_rule gm_ini
  if x3d_gaming && ! x3d_active >/dev/null; then
    note "X3D driver inactive. Set CPPC Dynamic Preferred Cores to Driver in the BIOS, reboot and rerun setup."
    return 0
  elif ! x3d_gaming; then
    return 0
  fi
  step "Installing x3d-mode helper"
  [[ ! -L $X3D_STATE && ( ! -e $X3D_STATE || -f $X3D_STATE ) ]] || die "Invalid X3D state file."
  touch "$X3D_STATE"

  if put_file /usr/local/libexec/x3d-mode-set 0755 < <(x3d_setter); then record_x3d setter; fi

  sudoers_rule="$(x3d_rule)"
  if printf '%s\n' "$sudoers_rule" | sudo cmp -s - /etc/sudoers.d/x3d-mode; then
    skip "x3d-mode sudo rule"
  elif sudo test -e /etc/sudoers.d/x3d-mode; then
    echo "Existing X3D sudo rule differs. Review /etc/sudoers.d/x3d-mode." >&2
    exit 1
  else
    if printf '%s\n' "$sudoers_rule" | sudo visudo -cf - >/dev/null; then
      printf '%s\n' "$sudoers_rule" | sudo install -m 0440 -o root -g root /dev/stdin /etc/sudoers.d/x3d-mode
      record_x3d rule
    else
      echo "X3D sudo rule failed validation. GameMode hooks were not installed." >&2
      exit 1
    fi
  fi

  if put_file /usr/local/bin/x3d-mode 0755 < <(x3d_wrapper); then record_x3d wrapper; fi

  gm_ini="$HOME/.config/gamemode.ini"
  mkdir -p "$HOME/.config"
  if [[ ! -e $gm_ini && ! -L $gm_ini ]]; then
    (set -C; x3d_hooks_file > "$gm_ini")
    record_x3d hooks
  else
    skip "existing $gm_ini"
    if ! x3d_hooks; then
      note "Check both lines under [custom] in $gm_ini."
      echo "  start=/usr/local/bin/x3d-mode game"
      echo "  end=/usr/local/bin/x3d-mode dev"
    fi
    if ! x3d_no_pinning; then
      note "Check pin_cores=no and park_cores=no under [cpu] in $gm_ini."
    fi
  fi
}

# Argument parsing and main pipeline ---------------------------------------
set_mode() {
  [[ $MODE == apply ]] || die "Choose one action."
  MODE=$1
}

run_linux_setup() {
  local choice raw arg name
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
  FLATPAK=false LAN="" SUNSHINE=false LACT=false ONLY_APPS=false ONLY_DRIVERS=false
  NO_DEV=false NO_GAMING=false EXPLICIT_APP=false MOK_PENDING=false
  dev_names=(dev-core python node rust vscode cursor claude opencode codex containers)
  game_names=(steam heroic gaming-tools)
  app_names=("${dev_names[@]}" rocm "${game_names[@]}" firefox chromium)
  declare -gA apps=() defaults=()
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
      --flatpak) FLATPAK=true ;;
      --no-flatpak) FLATPAK=false ;;
      --lan=*) LAN="${arg#*=}"; [[ -n $LAN ]] || die "Missing LAN subnet" ;;
      --sunshine) SUNSHINE=true ;;
      --lact) LACT=true ;;
      *) die "Unknown option: $arg" ;;
    esac
  done
  if [[ $EAC != off ]]; then
    [[ -z $CONFIG$PROFILE_NAME && $# == 1 && ( $MODE == apply || ( $MODE == check && $EAC == enable ) ) ]] ||
      die "Use EAC mode separately. Only --eac accepts --check."
    if [[ $EAC == undo && $OS_ID != fedora ]]; then
      die "--undo-eac is only available on Fedora (grubby boot entries)."
    fi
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
  export CORE=${apps[dev-core]} PYTHON=${apps[python]} NODE=${apps[node]} RUST=${apps[rust]}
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
  GUIDE_FILE="$SETUP_DIR/$OS_ID-setup-guide.txt"
  X3D_STATE="$SETUP_DIR/$OS_ID-x3d-files.txt"

  scan_nvidia
  detect_gpu
  distro_init_gpu

  if [[ $MODE == health ]]; then run_health; fi
  if [[ $MODE == undo-x3d ]]; then undo_x3d; exit; fi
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
    if $SNAPSHOTS; then echo "Will configure snapshots if root is Btrfs."; fi
    if $X3D; then echo "Will check X3D support before adding GameMode hooks."; fi
    if [[ -n $LAN ]]; then echo "Will check firewall rules for $LAN."; fi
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

  if [[ $GPU == nvidia && -n $NV_LEGACY ]] && { ! $ONLY_APPS || $STEAM || $HEROIC || $GAMING || $FLATPAK; }; then
    die "Legacy NVIDIA hardware or driver ($NV_LEGACY). Use the distro's legacy driver instructions before setup."
  fi

  step "Pre-install checks"
  preflight
  START_SECONDS=$SECONDS
  PKG_BEFORE="$(package_inventory)" || PKG_BEFORE=""
  distro_pre_apply

  step "Current state"
  report
  INITIAL_MISSING=$N_MISSING

  distro_snapshots_and_update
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
    step "Installing ROCm for local AI"
    need_pkgs "${ROCM_PACKAGES[@]}"
  elif $ROCM && [[ $PROFILE_NAME != default ]]; then
    note "ROCm skipped. No primary AMD GPU detected."
    MANUAL=true
  fi
  distro_install_dev_and_browsers
  install_ai_tools
  distro_install_gaming
  install_flatpak_nvidia_gl
  distro_install_optional_apps
  if [[ -n $LAN ]]; then
    lan_ports
    fw_open "${LAN_PORTS[@]}"
  fi
  install_x3d_helper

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
}
