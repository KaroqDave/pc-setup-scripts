#!/usr/bin/env bash
# CachyOS KDE: dev + local AI + gaming setup, the CachyOS side of fedora-setup.sh
# CachyOS already brings a tuned kernel, zram, its own Proton and most gaming
# packages. This script checks that, then adds what a fresh install leaves out:
#   the graphics stack for the card it finds (NVIDIA: module for every installed
#   kernel, CUDA/OpenCL, VA-API; AMD: Mesa + ROCm), codecs, dev tools, Rust,
#   VS Code, Cursor, Claude Code, OpenCode, Codex CLI, gaming apps, BBR, a firewall,
#   monthly Btrfs checks, and a snapshot before and after every pacman run.
#   On a two-CCD Ryzen X3D it also sets up the x3d-mode cache/frequency switch.
# It checks what is already set up first and only does what is missing, so it is
# safe to re-run at any time.
#
# Run as your normal user (not root):  bash cachyos-setup.sh
#   --check         show what is installed/active and change nothing (no sudo needed)
#   --guide         only write the instructions file (no sudo needed)
#   --no-update     skip the full "pacman -Syu" at the start
#   --no-dev        skip dev tools, Rust, VS Code, Cursor and the AI coding CLIs
#   --no-gaming     skip gaming packages and the GameMode/shader/DLSS setup
#   --no-tuning     skip sysctl, audio, firewall, disk check and pacman settings
#   --no-snapshots  skip snapper and the pre/post pacman snapshots
#   --sunshine      also install Sunshine (stream games to Moonlight clients)
#   --lact          also install LACT (GPU fan curves, power limit, clocks)
set -euo pipefail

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

MODE=apply
UPDATE=true
DEV=true
GAMING=true
TUNING=true
SNAPSHOTS=true
SUNSHINE=false
LACT=false
for arg in "$@"; do
  case "$arg" in
    --check)        MODE=check ;;
    --guide)        MODE=guide ;;
    --no-update)    UPDATE=false ;;
    --no-dev)       DEV=false ;;
    --no-gaming)    GAMING=false ;;
    --no-tuning)    TUNING=false ;;
    --no-snapshots) SNAPSHOTS=false ;;
    --sunshine)     SUNSHINE=true ;;
    --lact)         LACT=true ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

# Installers put their tools here; check them even in a shell that predates them.
export PATH="$HOME/.local/bin:$HOME/.opencode/bin:$HOME/.cargo/bin:$PATH"

SCRIPT_PATH="$(readlink -f "$0")"
# The guide lives next to the script, so the folder stays complete.
GUIDE_FILE="$(dirname "$SCRIPT_PATH")/cachyos-setup-guide.txt"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
skip() { printf '    already done: %s\n' "$*"; }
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
  mapfile -t missing < <(pacman -T "$@")
  if (( ${#missing[@]} == 0 )); then
    skip "packages ($*)"
    return 0
  fi
  for p in "${missing[@]}"; do
    if pkg_avail "$p"; then install+=("$p"); else note "$p isn't in the repos, skipped"; fi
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

# paru and yay keep every package they build (the download and the built
# package) in ~/.cache/paru or ~/.cache/yay. Remove what this run added there,
# dependencies included, so nothing is left outside the script's folder. Build
# folders that were there before are left alone, and the helper downloads again
# when the package updates.
AUR_LEFTOVERS=()
aur_cleanup() {
  local d
  for d in "${AUR_LEFTOVERS[@]}"; do
    if [[ -n $d ]]; then rm -rf -- "$d" 2>/dev/null || true; fi
  done
  AUR_LEFTOVERS=()
}
trap aur_cleanup EXIT   # also when the run is stopped during a build

aur_install() {
  local pkg="$1" cache builds d existed=false rc=0
  local -A had=()
  cache="${XDG_CACHE_HOME:-$HOME/.cache}/$AUR_HELPER"
  builds="$cache"; if [[ $AUR_HELPER == paru ]]; then builds="$cache/clone"; fi
  if [[ -e $cache ]]; then
    existed=true
    for d in "$builds"/*; do had[$d]=1; done
  else
    AUR_LEFTOVERS+=("$cache")
  fi
  case $AUR_HELPER in
    paru) paru -S --needed --noconfirm --skipreview "$pkg" || rc=$? ;;
    yay)  yay -S --needed --noconfirm --answerdiff None --answerclean None "$pkg" || rc=$? ;;
  esac
  if $existed; then
    for d in "$builds"/*; do
      if [[ -e $d && -z ${had[$d]:-} ]]; then AUR_LEFTOVERS+=("$d"); fi
    done
  fi
  aur_cleanup
  return "$rc"
}

# Writes stdin to a root-owned file. Returns 0 if the file changed, 1 if it was
# already correct, so callers can reload a service only when needed:
#   if put_file /etc/x.conf <<'EOF'; then reload; fi
#   put_file /etc/y.conf <<'EOF' || true
put_file() {
  local path="$1" mode="${2:-0644}" content
  content="$(cat; printf x)"
  if [[ -r "$path" ]] && [[ "$(cat "$path"; printf x)" == "$content" ]]; then
    skip "$path"
    return 1
  fi
  sudo install -d -m 0755 "$(dirname "$path")"
  printf '%s' "${content%x}" | sudo tee "$path" >/dev/null
  sudo chmod "$mode" "$path"
  return 0
}

# Facts the checks and the setup steps share ------------------------------
# The card to set up, from the PCI ids of the display devices (class 03xx), as the
# Windows and Fedora scripts do it. NVIDIA wins, so a Ryzen or Intel iGPU next to a
# GeForce card does not count. AMD next to Intel is either a Ryzen iGPU with an
# Arc card or an Intel iGPU with a Radeon: there the card the firmware starts the
# screen on (boot_vga) decides, and AMD if that's unknown.
detect_gpu() {
  local d v ids="" boot=""
  for d in /sys/bus/pci/devices/*; do
    [[ "$(cat "$d/class" 2>/dev/null)" == 0x03* ]] || continue
    v="$(cat "$d/vendor")"
    ids+=" $v"
    if [[ "$(cat "$d/boot_vga" 2>/dev/null)" == 1 ]]; then boot="$v"; fi
  done
  if [[ $ids == *0x10de* ]]; then echo nvidia
  elif [[ $ids == *0x1002* && $ids == *0x8086* ]]; then
    if [[ $boot == 0x8086 ]]; then echo intel; else echo amd; fi
  elif [[ $ids == *0x1002* ]]; then echo amd
  elif [[ $ids == *0x8086* ]]; then echo intel
  else echo other; fi
}
GPU="$(detect_gpu)"
# STEAM_GPU: the graphics libraries Steam needs, installed before it so pacman
# never has to pick a Vulkan driver by itself. Without a known card (a VM, a
# server GPU) that's Mesa's software Vulkan, not some other vendor's driver.
case $GPU in
  nvidia) GPU_LABEL="NVIDIA";  STEAM_GPU=(lib32-nvidia-utils) ;;
  amd)    GPU_LABEL="AMD";     STEAM_GPU=(lib32-mesa lib32-vulkan-radeon) ;;
  intel)  GPU_LABEL="Intel";   STEAM_GPU=(lib32-mesa lib32-vulkan-intel) ;;
  *)      GPU_LABEL="no NVIDIA, AMD or Intel graphics found"
          STEAM_GPU=(vulkan-swrast lib32-mesa lib32-vulkan-swrast) ;;
esac
# Shader cache size: NVIDIA's driver and Mesa (AMD, Intel) read different variables.
if [[ $GPU == nvidia ]]; then
  SHADER_CONF="$HOME/.config/environment.d/90-nvidia-shader-cache.conf"
  SHADER_LINE="__GL_SHADER_DISK_CACHE_SIZE=17179869184"
else
  SHADER_CONF="$HOME/.config/environment.d/90-mesa-shader-cache.conf"
  SHADER_LINE="MESA_SHADER_CACHE_MAX_SIZE=16G"
fi
SYSCTL_CONF=/etc/sysctl.d/99-gaming-dev.conf
# CachyOS's own dlss-swapper, if this release ships it; the script adds its copy otherwise.
CACHY_DLSS=/usr/bin/dlss-swapper

# Only the two-CCD X3D chips (7900X3D, 7950X3D, 9900X3D, 9950X3D) have the V-Cache
# driver that x3d-mode switches. One-CCD X3D chips need nothing extra.
x3d_cpu()      { [[ "$(grep -m1 '^model name' /proc/cpuinfo)" =~ [79]9[05]0X3D([^0-9A-Z]|$) ]]; }
cpu_name()     { grep -m1 '^model name' /proc/cpuinfo | sed 's/^[^:]*: *//'; }
x3d_active()   { compgen -G '/sys/bus/platform/drivers/amd_x3d_vcache/*/amd_x3d_mode'; }
x3d_nopasswd() { sudo -n -l /usr/local/libexec/x3d-mode-set cache; }
in_file()      { grep -q "$1" "$2" 2>/dev/null; }
sysctl_is()    { [[ "$(sysctl -n "$1" 2>/dev/null)" == "$2" ]]; }
sysctl_min()   { local v; v="$(sysctl -n "$1" 2>/dev/null)"; [[ $v =~ ^[0-9]+$ ]] && (( v >= $2 )); }
unit_exists()  { systemctl list-unit-files --no-legend "$1" 2>/dev/null | grep -q .; }
root_btrfs()   { [[ "$(findmnt -no FSTYPE /)" == btrfs ]]; }
hud_layer()    { local rt; rt="$(flatpak info --show-runtime com.heroicgameslauncher.hgl 2>/dev/null)"; printf '%s' "${rt##*/}"; }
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
nv_mod_for()    { modinfo -k "$1" -F version nvidia >/dev/null 2>&1; }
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
nv_mod_all()    { local base ver; while read -r base ver; do nv_mod_for "$ver" || return 1; done < <(kernels); }
kmod_loaded()   { [[ -r /proc/driver/nvidia/version ]]; }
driver_live()   { [[ "$(cat /sys/module/nvidia/version 2>/dev/null)" == "$(nv_ver)" ]]; }
nv_flavour()    {
  case "$(modinfo -F license nvidia 2>/dev/null)" in
    *MIT*) echo "open kernel module" ;;
    "")    echo "no kernel module yet" ;;
    *)     echo "proprietary kernel module" ;;
  esac
}
gl_flatpak()    { local v; v="$(nv_ver)"; flatpak info "org.freedesktop.Platform.$1.nvidia-${v//./-}" 1.4; }

# Firewall: CachyOS uses ufw; firewalld is handled too in case you switched.
# A setup run asks ufw itself (it has sudo anyway); --check reads ufw's files.
# LC_ALL=C: ufw translates "Status: active" and the rest of what is matched here.
ufw_status()    { if [[ $MODE == apply ]] && have ufw; then sudo env LC_ALL=C ufw status verbose 2>/dev/null; fi; }
ufw_on() {
  if [[ $MODE == apply ]]; then ufw_status | grep -q '^Status: active'
  else in_file '^ENABLED=yes' /etc/ufw/ufw.conf && systemctl -q is-enabled ufw 2>/dev/null; fi
}
ufw_blocks() {
  if [[ $MODE == apply ]]; then ufw_status | grep -Eq 'Default: (deny|reject) \(incoming\)'
  else grep -Eq '^DEFAULT_INPUT_POLICY="(DROP|REJECT)"' /etc/default/ufw 2>/dev/null; fi
}
firewalld_on()  { [[ "$(firewall-cmd --state 2>/dev/null)" == running ]]; }
firewall_on()   { firewalld_on || { ufw_on && ufw_blocks; }; }

# One mount point per Btrfs filesystem (the shortest, so / wins over its subvolumes).
btrfs_mounts() {
  findmnt -rn -t btrfs -o UUID,TARGET 2>/dev/null \
    | awk '!($1 in m) || length($2) < length(m[$1]) { m[$1] = $2 } END { for (u in m) print m[u] }' \
    | while read -r t; do printf '%b\n' "$t"; done
}
scrub_unit()    { echo "btrfs-scrub@$(systemd-escape -p "$1").timer"; }
scrub_on()      {
  local m n=0
  while read -r m; do
    systemctl -q is-enabled "$(scrub_unit "$m")" 2>/dev/null || return 1
    n=$((n + 1))
  done < <(btrfs_mounts)
  (( n > 0 ))
}

pacman_parallel() { awk -F= '/^[[:space:]]*ParallelDownloads/ { gsub(/[[:space:]]/, "", $2); print $2 }' /etc/pacman.conf; }
parallel_ok()   { local n; n="$(pacman_parallel)"; [[ $n =~ ^[0-9]+$ ]] && (( n >= 10 )); }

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

# Firewall ports: firewalld or ufw, whichever runs. Under ufw each set of rules
# carries LABEL as its comment and is added only once, so ports you close by hand
# stay closed.  fw_open LABEL PORT/PROTO...   (ranges as 1714:1764/tcp)
fw_open() {
  local label="$1" p changed=false; shift
  if firewalld_on; then
    for p in "$@"; do
      if ! sudo firewall-cmd -q --permanent --query-port="${p/:/-}"; then
        sudo firewall-cmd -q --permanent --add-port="${p/:/-}"
        changed=true
      fi
    done
    if $changed; then sudo firewall-cmd -q --reload; else skip "firewall: $label"; fi
  elif ufw_on; then
    if sudo env LC_ALL=C ufw status | grep -qF "# $label"; then
      skip "firewall: $label"
    else
      for p in "$@"; do sudo ufw allow "$p" comment "$label" >/dev/null; done
    fi
  else
    note "no firewall is running, so nothing to open for $label."
  fi
}

# Status report -----------------------------------------------------------
N_OK=0 N_MISSING=0 N_REBOOT=0
row()    { printf '  %-8s %s\n' "$1" "$2"; }
group()  { printf '\n %s\n' "$1"; }
pass()   { row OK "$1"; N_OK=$((N_OK + 1)); }
absent() { row MISSING "$1"; N_MISSING=$((N_MISSING + 1)); }
wait_reboot() { row REBOOT "$1"; N_REBOOT=$((N_REBOOT + 1)); }

# item LABEL TEST...: the test passes or the thing is missing.
item() {
  local label="$1"; shift
  if "$@" >/dev/null 2>&1; then pass "$label"; else absent "$label"; fi
}
# live LABEL CONFIG_FILE TEST...: set up on disk but not active until a reboot.
live() {
  local label="$1" file="$2"; shift 2
  if "$@" >/dev/null 2>&1; then pass "$label"
  elif [[ -e "$file" ]]; then wait_reboot "$label"
  else absent "$label"; fi
}
# extra LABEL HINT TEST...: optional, so never counted as missing.
extra() {
  local label="$1" hint="$2"; shift 2
  if "$@" >/dev/null 2>&1; then row OK "$label"; else row off "$label ($hint)"; fi
}

report() {
  N_OK=0 N_MISSING=0 N_REBOOT=0
  printf ' %s, kernel %s (%s)\n' "$OS_NAME" "$(uname -r)" "$(running_kernel)"
  printf ' CPU: %s\n Graphics set up for: %s\n' "$(cpu_name)" "$GPU_LABEL"

  group "Base system"
  item "CachyOS system settings (cachyos-settings)" pkg_ok cachyos-settings
  if running_kernel_ok; then pass "Running an installed kernel"
  else wait_reboot "Running an installed kernel (it was updated)"; fi
  row INFO "Packages: $(repo_level)"
  row INFO "Kernels: $(kernel_names), boot loader: $(bootloader)"
  if secure_boot_on; then row INFO "Secure Boot: on"; else row INFO "Secure Boot: off"; fi
  row INFO "AUR helper: ${AUR_HELPER:-none (paru is added when an AUR package is needed)}"

  case $GPU in
    nvidia)
      group "NVIDIA $(nv_ver) ($(nv_flavour))"
      item "Kernel module loaded" kmod_loaded
      item "Module installed for every kernel" nv_mod_all
      if driver_live; then pass "Loaded driver matches the installed packages"
      else wait_reboot "Loaded driver matches the installed packages"; fi
      item "CUDA and OpenCL" pkg_ok nvidia-utils opencl-nvidia
      if $GAMING; then item "32-bit libraries" pkg_ok lib32-nvidia-utils; fi
      item "Video acceleration (VA-API)" pkg_ok libva-nvidia-driver
      if flatpak_apps; then
        item "Flatpak GL runtime matches the driver" gl_flatpak GL
        item "Flatpak 32-bit GL runtime matches the driver" gl_flatpak GL32
      fi
      ;;
    amd)
      group "AMD graphics (Mesa $(pkg_ver mesa))"
      item "amdgpu kernel driver loaded" test -d /sys/module/amdgpu
      item "Vulkan driver (RADV)" pkg_ok vulkan-radeon
      if $GAMING; then item "32-bit Mesa and Vulkan for Steam" pkg_ok "${STEAM_GPU[@]}"; fi
      item "Video acceleration (VA-API)" pkg_ok libva-mesa-driver
      item "ROCm runtime (HIP, OpenCL)" pkg_ok rocm-hip-runtime rocm-opencl-runtime rocminfo rocm-smi-lib
      ;;
    intel)
      group "Intel graphics (Mesa $(pkg_ver mesa))"
      item "Vulkan driver (ANV)" pkg_ok vulkan-intel
      if $GAMING; then item "32-bit Mesa and Vulkan for Steam" pkg_ok "${STEAM_GPU[@]}"; fi
      item "Video acceleration (VA-API)" pkg_ok intel-media-driver
      ;;
    *)
      group "Graphics"
      row INFO "No NVIDIA, AMD or Intel graphics found: Mesa is used as it is"
      if $GAMING; then item "Mesa and software Vulkan for Steam" pkg_ok "${STEAM_GPU[@]}"; fi
      ;;
  esac

  group "Codecs"
  item "ffmpeg" pkg_ok ffmpeg
  item "GStreamer plugins" pkg_ok gst-libav gst-plugins-good gst-plugins-bad gst-plugins-ugly

  if $DEV; then
    group "Dev tools"
    item "Compiler toolchain" pkg_ok base-devel clang cmake ninja
    item "Python with uv" have uv
    item "Rust (rustup)" have rustup
    item "GitHub CLI" have gh
    item "VS Code" have code
    item "Cursor" have cursor
    item "Claude Code" have claude
    item "OpenCode" have opencode
    item "Codex CLI" have codex
    item "Distrobox with rootless Podman" distrobox_ok
  fi

  if $GAMING; then
    group "Gaming"
    item "Steam" pkg_ok steam
    item "Proton-CachyOS" pkg_ok proton-cachyos
    item "GameMode 64-bit + 32-bit" pkg_ok gamemode lib32-gamemode
    item "MangoHud 64-bit + 32-bit" pkg_ok mangohud lib32-mangohud
    item "MangoHud overlay config" test -e "$HOME/.config/MangoHud/MangoHud.conf"
    item "gamescope" pkg_ok gamescope
    item "Lutris" pkg_ok lutris
    item "GOverlay" pkg_ok goverlay
    item "Heroic" app_ok com.heroicgameslauncher.hgl heroic-games-launcher heroic-games-launcher-bin
    if [[ -n "$(hud_layer)" ]]; then
      item "MangoHud for Heroic (Flatpak)" flatpak info org.freedesktop.Platform.VulkanLayer.MangoHud "$(hud_layer)"
    fi
    item "ProtonUp-Qt" app_ok net.davidotek.pupgui2 protonup-qt
    item "Protontricks" app_ok com.github.Matoking.protontricks protontricks
    item "GPU Screen Recorder" app_ok com.dec05eba.gpu_screen_recorder gpu-screen-recorder-ui gpu-screen-recorder-gtk
    if [[ $GPU == nvidia ]]; then item "dlss-swapper" have dlss-swapper; fi
    item "ntsync" test -e /dev/ntsync
    item "DualSense touchpad ignored on the desktop" test -e /etc/udev/rules.d/71-dualsense-touchpad.rules
    item "Bluetooth fast connect" in_file '^FastConnectable = true' /etc/bluetooth/main.conf
    item "16 GB shader cache" in_file "^$SHADER_LINE\$" "$SHADER_CONF"
    if x3d_cpu; then
      item "GameMode switches X3D mode" in_file 'x3d-mode game' "$HOME/.config/gamemode.ini"
      item "GameMode leaves all cores available" in_file '^pin_cores=no' "$HOME/.config/gamemode.ini"
    fi
  fi

  if x3d_cpu; then
    group "Ryzen X3D"
    item "x3d-mode helper" have x3d-mode
    item "x3d-mode runs without a password" x3d_nopasswd
    item "X3D driver active (BIOS CPPC = Driver)" x3d_active
  fi

  if $TUNING; then
    group "System tuning"
    live "BBR congestion control" "$SYSCTL_CONF" sysctl_is net.ipv4.tcp_congestion_control bbr
    live "File-watcher limit" "$SYSCTL_CONF" sysctl_min fs.inotify.max_user_instances 8192
    row INFO "zram swap: $(zram_info) (set by CachyOS)"
    item "Audio devices stay awake" test -e /etc/wireplumber/wireplumber.conf.d/51-disable-suspension.conf
    item "Wine audio crackle fix" test -e /etc/pipewire/pipewire-pulse.conf.d/wine_gaming.conf
    if [[ -n "$(btrfs_mounts)" ]]; then item "Monthly Btrfs check of every drive" scrub_on
    else row INFO "No Btrfs drives, so no monthly Btrfs check"; fi
    item "Firewall blocks incoming connections" firewall_on
    item "10 parallel pacman downloads" parallel_ok
    item "Weekly package cache cleanup" systemctl -q is-enabled paccache.timer
  fi

  if $SNAPSHOTS; then
    group "Snapshots"
    if root_btrfs; then
      item "snapper root config" test -e /etc/snapper/configs/root
      item "Snapshot before and after each pacman run (snap-pac)" pkg_ok snap-pac
      item "Btrfs Assistant" pkg_ok btrfs-assistant
      case "$(bootloader)" in
        limine) item "Snapshots in the Limine boot menu" systemctl -q is-enabled limine-snapper-sync.service ;;
        grub)   item "Snapshots in the GRUB boot menu" systemctl -q is-enabled grub-btrfsd.service ;;
        *)      row INFO "Snapshots can't be listed in this boot menu (only Limine and GRUB)" ;;
      esac
    else
      row INFO "The system isn't on Btrfs, so there are no snapshots"
    fi
  fi

  group "Optional"
  extra "Sunshine game streaming" "add with --sunshine" have sunshine
  extra "LACT GPU control" "add with --lact" have lact

  printf '\n Summary: %d OK, %d missing, %d waiting for a reboot\n' "$N_OK" "$N_MISSING" "$N_REBOOT"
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
    printf 'Refresh this file:  bash %s --guide\n' "$SCRIPT_PATH"
    printf 'Check the system:   bash %s --check\n' "$SCRIPT_PATH"
    printf 'Written for: %s\nGraphics: %s\n' "$(cpu_name)" "$GPU_LABEL"
    local s2="GameMode" s5="Upscaling"
    if x3d_cpu; then s2="GameMode and X3D"; fi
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
      amd) cat <<'EOF'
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
    if x3d_cpu; then cat <<'EOF'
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

The script writes MangoHud.conf once. It shows FPS, average and 1% low FPS, a
frametime graph, CPU and GPU load and temperature, GPU power, VRAM, RAM and
whether GameMode is on. After that the file is yours: re-running the script
keeps your edits. To get the original back, delete it and run the script again.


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

ntsync: Proton-CachyOS and GE-Proton use it automatically, no launch option
needed. To confirm while a game runs:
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
The script opens the streaming ports in the firewall. The admin page stays
available only on this PC.


11. SNAPSHOTS AND DISK CHECKS
-----------------------------
EOF
    if root_btrfs; then
      cat <<'EOF'
snap-pac takes a snapshot of the system (not /home) before and after every
pacman transaction, including the ones paru or yay run. snapper deletes old
ones once a day; how many it keeps is NUMBER_LIMIT in
/etc/snapper/configs/root.

  sudo snapper -c root list                     list snapshots
  sudo snapper -c root status <pre>..<post>     see what an update changed
  sudo snapper -c root undochange <pre>..<post> put those files back

Btrfs Assistant does the same with a GUI. /boot isn't in the snapshots, so
kernels aren't covered. Snapshots do not replace a backup.

EOF
      case "$(bootloader)" in
      limine) cat <<'EOF'
The Limine boot menu lists the snapshots (limine-snapper-sync). If an update
leaves the system unable to start, pick an older snapshot there to get back in,
then restore it for good with Btrfs Assistant and reboot.

EOF
      ;;
      grub) cat <<'EOF'
The GRUB boot menu lists the snapshots (grub-btrfs). If an update leaves the
system unable to start, pick an older snapshot there to get back in, then
restore it for good with Btrfs Assistant and reboot.

EOF
      ;;
      esac
    else
      printf 'The system isn'"'"'t on Btrfs, so the script sets up no snapshots.\n\n'
    fi
    if [[ -n "$(btrfs_mounts)" ]]; then
      cat <<'EOF'
Once a month, every Btrfs drive is read and compared with its checksums (a
"scrub"). This runs on the 1st, or at the next boot if the PC was off. It only
reads data in use, so it usually takes minutes. Your data is stored as one
copy, so a scrub finds corruption but can't repair it: restore that file from a
backup.

Nothing pops up if it finds a problem, so look at the results now and then:
  sudo btrfs scrub status /        "no errors found" is what you want
  systemctl list-timers 'btrfs-scrub@*'    one timer per drive

Run one now:  sudo systemctl start btrfs-scrub@-.service
EOF
    else
      printf 'No drive uses Btrfs, so there is no monthly Btrfs check either.\n'
    fi
    cat <<'EOF'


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
  sudo pacdiff
EOF
    case $GPU in
    nvidia) cat <<'EOF'

NVIDIA: the kernel module is either prebuilt for each CachyOS kernel
(linux-cachyos-nvidia-open and the like) or built by DKMS during the update.
Before rebooting after a kernel or driver update, run the --check command from
the top of this file: "Module installed for every kernel" must say OK.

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
    *) cat <<'EOF'

The graphics driver is part of the kernel and of Mesa, so it updates with the
rest of the system and nothing is rebuilt.
EOF
    ;;
    esac
    cat <<'EOF'


13. ANTI-CHEAT
--------------
Easy Anti-Cheat Linux v2 (for example Fortnite) needs Secure Boot, TPM 2.0,
kernel lockdown and modules signed by a recognised authority. CachyOS starts
without Secure Boot, and even when you set it up with sbctl, the key is your
own, not a recognised authority. Expect EAC v2 games to refuse to run here.


14. SYSTEM SETTINGS AND HOW TO UNDO THEM
----------------------------------------
Each setting is one file. Delete it with sudo rm and reboot to undo it.

EOF
    local f
    for f in "$SYSCTL_CONF:BBR networking, MTU probing, file-watcher limit" \
             "/etc/udev/rules.d/71-dualsense-touchpad.rules:stops the DualSense touchpad moving the mouse" \
             "/etc/wireplumber/wireplumber.conf.d/51-disable-suspension.conf:keeps audio devices awake, against pops when sound starts" \
             "/etc/pipewire/pipewire-pulse.conf.d/wine_gaming.conf:bigger Wine audio buffer, against crackling" \
             "/etc/modules-load.d/ntsync.conf:loads ntsync at boot" \
             "/usr/local/bin/dlss-swapper:the script's DLSS wrapper (section 5)"; do
      [[ -e ${f%%:*} ]] && printf '  %s\n      %s\n' "${f%%:*}" "${f#*:}"
    done
    printf '  %s\n      16 GB shader cache, up from the 1 GB default\n' "${SHADER_CONF/#$HOME/\~}"
    if x3d_cpu; then
      printf '  ~/.config/gamemode.ini\n      X3D switching ([custom]) and core pinning, which is off ([cpu])\n'
    fi
    printf '  ~/.config/MangoHud/MangoHud.conf\n      what the MangoHud overlay shows\n'
    # Listed without checking: /etc/sudoers.d can't be read without sudo.
    if x3d_cpu; then cat <<'EOF'
  /etc/sudoers.d/x3d-mode
      lets x3d-mode switch the X3D mode without asking for your password
  /usr/local/bin/x3d-mode and /usr/local/libexec/x3d-mode-set
      the x3d-mode command and the helper it runs as root
EOF
    fi
    printf '\nThese are undone with a command instead:\n'
    if firewalld_on; then cat <<'EOF'
  Firewall ports the script opened (firewalld):
      sudo firewall-cmd --permanent --list-ports
      sudo firewall-cmd --permanent --remove-port=<port/proto>
      sudo firewall-cmd --reload
EOF
    else cat <<'EOF'
  Firewall rules the script added (each has a comment saying what it's for):
      sudo ufw status numbered
      sudo ufw delete <number>
EOF
    fi
    if [[ -n "$(btrfs_mounts)" ]]; then cat <<'EOF'
  Monthly disk check, per drive:
      sudo systemctl disable --now btrfs-scrub@-.timer
EOF
    fi
    if root_btrfs; then cat <<'EOF'
  Snapshots before and after pacman runs:
      sudo pacman -R snap-pac      stops new ones; delete old ones in
                                   Btrfs Assistant > Snapper
  Snapshots left out of file search: remove .snapshots from PRUNENAMES in
      /etc/updatedb.conf
EOF
    fi
    cat <<'EOF'
  Weekly package cache cleanup (keeps the newest 3 versions of each package):
      sudo systemctl disable --now paccache.timer
  10 parallel downloads: set ParallelDownloads back in /etc/pacman.conf

Firewall: incoming connections are blocked, except KDE Connect, local device
discovery (mDNS), and Steam's local streaming and game transfers. Connections
you start, such as joining an online game, aren't affected, and neither is
anything you open on this PC. To let other devices reach a server on this PC,
for example a dev server or a game you host, open its port:
EOF
    if firewalld_on; then
      printf '  sudo firewall-cmd --permanent --add-port=3000/tcp\n  sudo firewall-cmd --reload\n'
    else
      printf '  sudo ufw allow 3000/tcp\n'
    fi
    cat <<'EOF'

Left as CachyOS sets them (cachyos-settings and its kernel): zram, swappiness,
disk write flushing, I/O schedulers, the CPU scheduler, and vm.max_map_count.


15. DEV TOOLS, AUR AND DISTROBOX
--------------------------------
Skip all of this with --no-dev. It covers the compilers, Python with uv, Rust,
Node.js, GitHub CLI, VS Code, Cursor, Claude Code, OpenCode, Codex CLI and
Distrobox.

VS Code and Cursor come from CachyOS's repos when they have them, otherwise
from the AUR (built by paru). AUR packages are written by users, not checked by
Arch or CachyOS; "paru" updates them together with the system. After each AUR
install the script removes the build files it added to ~/.cache/paru (the
download and the built package); paru downloads again when a package updates.

Python: pip refuses to install into the system Python (Arch protects it). Use
uv instead:
  uv venv && source .venv/bin/activate     a virtual env for a project
  uv tool install <tool>                   a Python command-line tool

Distrobox runs another Linux distro in a container that feels like part of your
desktop. It shares your home folder, GUI, audio and USB devices, so it is useful
when a tool only supports Ubuntu or Fedora. Nothing inside the box touches the
host system.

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
  sudo systemctl enable --now bluetooth; rfkill unblock bluetooth

Steam: check Settings > Controller. It shows connected controllers and has a
test screen. Adaptive triggers and haptics depend on the game.

The DualSense touchpad no longer moves your mouse. Games and Steam still see it.
Bluetooth fast connect applies to the DualSense. The Xbox pad uses Bluetooth Low
Energy, so it doesn't benefit. To undo it, remove FastConnectable from
/etc/bluetooth/main.conf.


17. CURRENT SYSTEM STATE
------------------------
OK = working   MISSING = not set up   REBOOT = takes effect after a reboot
off = optional and not installed   INFO = what CachyOS has, for reference

EOF
    report
  } > "$GUIDE_FILE"
}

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

if [[ -e /var/lib/pacman/db.lck ]]; then
  echo "pacman is busy (another update or package manager is running)." >&2
  echo "Wait for it to finish. If nothing is running: sudo rm /var/lib/pacman/db.lck" >&2
  exit 1
fi

echo "Asking for your sudo password once, for the steps that need it."
sudo -v

step "Current state"
report

# 1. System update --------------------------------------------------------
if $UPDATE; then
  step "Updating the system"
  # The keyrings first, so packages signed with new keys don't fail the update.
  KEYRINGS=(archlinux-keyring)
  if pkg_ok cachyos-keyring; then KEYRINGS+=(cachyos-keyring); fi
  sudo pacman -Sy --needed --noconfirm "${KEYRINGS[@]}"
  sudo pacman -Su --noconfirm
fi

# 2. CachyOS's own tuning (zram, sysctl, udev rules), normally there already ---
step "Checking CachyOS's system settings"
need_pkgs cachyos-settings

# 3. Graphics stack for the card found ---------------------------------------
case $GPU in
nvidia)
  # CachyOS's hardware detection (chwd) normally set this up during install. The
  # module comes per kernel: a prebuilt package (linux-cachyos-nvidia-open) or DKMS.
  # Every kernel needs one, or booting the second kernel ends at a black screen.
  step "Checking the NVIDIA driver"
  need_pkgs nvidia-utils opencl-nvidia libva-nvidia-driver nvtop
  # What the existing modules are: the package that ships each (none for DKMS
  # builds), and open or proprietary. A kernel without one gets the same kind, so
  # a card that needs the proprietary module never gets the open one.
  mapfile -t KERNELS < <(kernels)
  NV_DKMS="$(pacman -Qq 2>/dev/null | grep -E '^nvidia.*-dkms$' | head -n1 || true)"
  NV_PREBUILT=()
  NV_FL=-open
  for k in "${KERNELS[@]}"; do
    ver="${k#* }"
    nv_mod_for "$ver" || continue
    owner="$(nv_mod_owner "$ver")"
    if [[ -n $owner ]]; then NV_PREBUILT+=("$owner"); fi
    if ! nv_mod_open "$ver"; then NV_FL=""; fi
  done
  if [[ -n $NV_DKMS && $NV_DKMS != *-open-* ]]; then NV_FL=""; fi
  for k in "${KERNELS[@]}"; do
    base="${k% *}" ver="${k#* }"
    if nv_mod_for "$ver"; then
      skip "NVIDIA module for $base"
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
    echo "WARNING: a kernel still has no NVIDIA module. Don't boot it until --check says OK."
    echo "         Cards older than RTX 20 / GTX 16 need the legacy driver: sudo chwd -a"
  fi
  # Flatpak apps need a GL runtime that matches the driver exactly (Flathub can lag
  # a new driver by a few days). Mesa (AMD, Intel) comes inside the Flatpak runtime.
  if flatpak_apps; then
    flathub_ready
    NV_DASHED="$(nv_ver)"; NV_DASHED="${NV_DASHED//./-}"
    for gl in GL GL32; do
      if ! gl_flatpak "$gl" >/dev/null 2>&1; then
        flatpak install --user -y flathub "org.freedesktop.Platform.$gl.nvidia-$NV_DASHED//1.4" \
          || echo "NOTE: Flathub doesn't have $gl for this driver yet; retry later with --check."
      fi
    done
  fi
  ;;
amd)
  # ROCm is AMD's CUDA counterpart for local AI tools.
  step "Checking the AMD graphics stack and installing the ROCm runtime"
  need_pkgs mesa vulkan-radeon libva-mesa-driver \
    rocm-hip-runtime rocm-opencl-runtime rocminfo rocm-smi-lib nvtop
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

# 4. Codecs ----------------------------------------------------------------
# Arch ships full codecs, unlike Fedora; named here so a trimmed install gets them.
step "Checking codecs and video acceleration tools"
need_pkgs ffmpeg gst-libav gst-plugins-good gst-plugins-bad gst-plugins-ugly libva-utils

if $DEV; then
  # 5. Dev tools -------------------------------------------------------------
  step "Installing dev tools"
  need_pkgs \
    base-devel git git-lfs clang cmake ninja gdb \
    python python-pip uv nodejs npm github-cli \
    jq ripgrep fd htop btop fastfetch curl wget unzip \
    distrobox podman compsize lm_sensors
  # 7-Zip: the older p7zip build counts too; asking for 7zip next to it would conflict.
  if have 7z || have 7za; then skip "7-Zip"; else need_pkgs 7zip; fi
  git lfs install >/dev/null

  # Rootless Podman (Distrobox) needs a range of sub-ids for your user.
  if subid_ok; then
    skip "sub-ids for rootless Podman"
  else
    SUBID_START="$({ cat /etc/subuid /etc/subgid 2>/dev/null || true; } \
      | awk -F: 'BEGIN { m = 100000 } { e = $2 + $3; if (e > m) m = e } END { print m }')"
    sudo usermod --add-subuids "$SUBID_START-$((SUBID_START + 65535))" \
      --add-subgids "$SUBID_START-$((SUBID_START + 65535))" "$USER"
    podman system migrate >/dev/null 2>&1 || true
  fi

  # Rust: Arch's rustup package (same tool as rustup.rs, updated by pacman)
  step "Installing Rust"
  if have rustup; then
    skip "rustup"
  elif pkg_ok rust; then
    note "the rust package is installed and conflicts with rustup. To switch: sudo pacman -S rustup"
  else
    need_pkgs rustup
  fi
  if have rustup; then
    rustup default >/dev/null 2>&1 || rustup default stable
    RUST_HAVE="$(rustup component list --installed)"
    for c in rust-analyzer clippy rustfmt; do
      [[ "$RUST_HAVE" == *"$c"* ]] || rustup component add "$c"
    done
  fi

  # 6. Editors: from CachyOS's repos if there, otherwise from the AUR ------------
  step "Installing VS Code and Cursor"
  need_aur "VS Code" code visual-studio-code-bin visual-studio-code-bin
  need_aur "Cursor" cursor cursor-bin cursor-bin

  # 7. AI coding CLIs (official installers, they update themselves) --------------
  if have claude; then
    skip "Claude Code"
  else
    step "Installing Claude Code"
    curl -fsSL https://claude.ai/install.sh | bash
  fi
  if have opencode; then
    skip "OpenCode"
  else
    step "Installing OpenCode"
    curl -fsSL https://opencode.ai/install | bash
  fi
  if have codex; then
    skip "Codex CLI"
  else
    step "Installing Codex CLI"
    curl -fsSL https://chatgpt.com/codex/install.sh | sh
  fi
fi

# 8. Gaming (optional) -----------------------------------------------------
if $GAMING; then
  step "Installing gaming tools"
  # 32-bit graphics libraries first, so Steam's dependency on them is already met
  # instead of pacman picking a provider on its own.
  need_pkgs "${STEAM_GPU[@]}"
  # CachyOS's gaming meta package: Wine, Proton-CachyOS, umu and the 32-bit libraries.
  need_pkgs cachyos-gaming-meta
  need_pkgs steam proton-cachyos gamemode lib32-gamemode mangohud lib32-mangohud \
    gamescope goverlay lutris lsof
  # From the repos when CachyOS has them, otherwise from Flathub.
  need_app "Heroic" com.heroicgameslauncher.hgl heroic-games-launcher heroic-games-launcher-bin
  need_app "ProtonUp-Qt" net.davidotek.pupgui2 protonup-qt
  need_app "Protontricks" com.github.Matoking.protontricks protontricks
  need_app "GPU Screen Recorder" com.dec05eba.gpu_screen_recorder gpu-screen-recorder-ui gpu-screen-recorder-gtk

  # Flatpak sandboxes can't see the second Steam library unless told to.
  if [[ -d /data/games ]] && have flatpak && flatpak info com.github.Matoking.protontricks >/dev/null 2>&1; then
    flatpak override --user --filesystem=/data/games com.github.Matoking.protontricks
  fi
  # Heroic's "Enable Mangohud" needs the layer built for Heroic's own runtime (Flatpak only).
  HUD_BRANCH="$(hud_layer)"
  if [[ -n "$HUD_BRANCH" ]] && ! flatpak info org.freedesktop.Platform.VulkanLayer.MangoHud "$HUD_BRANCH" >/dev/null 2>&1; then
    flathub_ready
    flatpak install --user -y flathub "org.freedesktop.Platform.VulkanLayer.MangoHud//$HUD_BRANCH" \
      || echo "NOTE: MangoHud for Heroic isn't on Flathub for $HUD_BRANCH yet."
  fi

  # Let your user use GameMode (only where the package has the group).
  if ! getent group gamemode >/dev/null; then
    :
  elif id -nG "$USER" | grep -qw gamemode; then
    skip "gamemode group"
  else
    sudo usermod -aG gamemode "$USER"
  fi

  # 16 GB shader cache for large libraries, up from the 1 GB default of both the
  # NVIDIA driver and Mesa. Set for the whole session as NVIDIA's README advises:
  # an app that sets it alone can make others wipe it.
  mkdir -p "$HOME/.config/environment.d"
  printf '%s\n' "$SHADER_LINE" > "$SHADER_CONF"

  # MangoHud's defaults leave out 1% lows and temperatures. Written only once,
  # because GOverlay and the user edit this file.
  if [[ -e "$HOME/.config/MangoHud/MangoHud.conf" ]]; then
    skip "MangoHud config"
  else
    mkdir -p "$HOME/.config/MangoHud"
    cat > "$HOME/.config/MangoHud/MangoHud.conf" <<'EOF'
# Written once by cachyos-setup.sh. Edit freely, or use GOverlay.
# All options: /usr/share/doc/mangohud/MangoHud.conf.example
fps
fps_metrics=avg,0.01
frametime
frame_timing
cpu_stats
cpu_temp
gpu_stats
gpu_temp
gpu_power
vram
ram
gamemode
EOF
  fi

  # Stop the DualSense touchpad moving the mouse. Games and Steam read the
  # controller directly, so its touchpad still works for them.
  if put_file /etc/udev/rules.d/71-dualsense-touchpad.rules <<'EOF'; then
ACTION=="add|change", SUBSYSTEM=="input", ATTRS{name}=="*Wireless Controller Touchpad", ENV{LIBINPUT_IGNORE_DEVICE}="1"
EOF
    sudo udevadm control --reload
  fi

  # Valve's Bluetooth setting, also in Bazzite: faster controller reconnects.
  # Takes effect after a reboot.
  if in_file '^#FastConnectable' /etc/bluetooth/main.conf; then
    sudo sed -i 's/^#FastConnectable.*/FastConnectable = true/' /etc/bluetooth/main.conf
  fi

  # ntsync: Wine's fast sync driver. The CachyOS kernel has it; load it if it isn't.
  if [[ -e /dev/ntsync ]]; then
    skip "ntsync"
  else
    put_file /etc/modules-load.d/ntsync.conf <<<'ntsync' || true
    sudo modprobe ntsync || note "this kernel has no ntsync module."
  fi

  # Per-game wrapper for the newest DLSS (NVIDIA only). Use it as: dlss-swapper %command%
  # Newer CachyOS releases ship their own; only add ours where it's missing.
  if [[ $GPU == nvidia ]]; then
    if [[ -x $CACHY_DLSS ]]; then
      skip "dlss-swapper (CachyOS's)"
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

# 9. System tuning (optional) ---------------------------------------------
# cachyos-settings already covers zram, swappiness, disk writes and I/O schedulers.
# This adds only what it leaves out. Each one is a file or a unit, see the guide.
if $TUNING; then
  step "Applying system tuning"

  # BBR and a file-watcher limit for VS Code + Node. Written only if the running
  # system doesn't already have them, so CachyOS's own values aren't duplicated.
  if sysctl_is net.ipv4.tcp_congestion_control bbr && sysctl_min net.ipv4.tcp_mtu_probing 1 \
     && sysctl_min fs.inotify.max_user_instances 8192 && [[ ! -e $SYSCTL_CONF ]]; then
    skip "BBR, MTU probing and file-watcher limit (CachyOS sets them)"
  elif put_file "$SYSCTL_CONF" <<'EOF'; then
# Written by cachyos-setup.sh. "99-g" sorts after CachyOS's 99-cachyos-settings.conf.
# BBR congestion control, and recovery from broken-MTU paths
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_mtu_probing = 1
# File-watcher limit (the kernel's 128 is easy to hit with VS Code + Node)
fs.inotify.max_user_instances = 8192
EOF
    sudo sysctl -q -p "$SYSCTL_CONF"
  fi

  # Bazzite: keep audio devices awake, avoiding pops and clipped sound on start.
  put_file /etc/wireplumber/wireplumber.conf.d/51-disable-suspension.conf <<'EOF' || true
monitor.alsa.rules = [
  {
    matches = [
      { node.name = "~alsa_input.*" },
      { node.name = "~alsa_output.*" }
    ]
    actions = {
      update-props = {
        session.suspend-timeout-seconds = 0
      }
    }
  }
]
EOF

  # Nobara: a bigger audio buffer for Wine, which stops crackling in games.
  put_file /etc/pipewire/pipewire-pulse.conf.d/wine_gaming.conf <<'EOF' || true
pulse.rules = [
    {
        matches = [ { application.process.binary = "wine64-preloader" } ]
        actions = {
            update-props = {
                pulse.min.quantum = 1024/48000
            }
        }
    }
]
EOF

  # Monthly checksum read of every Btrfs drive, with btrfs-progs' own timer.
  # One timer per filesystem, so / and /home (subvolumes of one drive) share a pass.
  mapfile -t BTRFS_MOUNTS < <(btrfs_mounts)
  for m in "${BTRFS_MOUNTS[@]}"; do
    unit="$(scrub_unit "$m")"
    if systemctl -q is-enabled "$unit" 2>/dev/null; then
      skip "$unit"
    else
      sudo systemctl enable --now "$unit"
    fi
  done

  # Firewall: block incoming connections, keep what this PC uses. CachyOS turns
  # ufw on; this sets it up only if no firewall runs or ufw lets everything in.
  if ! firewall_on; then
    need_pkgs ufw
    sudo ufw default deny incoming >/dev/null
    sudo ufw default allow outgoing >/dev/null
    if systemctl -q is-enabled sshd 2>/dev/null; then
      sudo ufw allow 22/tcp comment "SSH" >/dev/null
    fi
    sudo ufw --force enable
    sudo systemctl enable --now ufw
  fi
  if have kdeconnectd || pkg_ok kdeconnect; then
    fw_open "KDE Connect" 1714:1764/tcp 1714:1764/udp
  fi
  fw_open "mDNS device discovery" 5353/udp
  if $GAMING; then
    fw_open "Steam Remote Play" 27031:27036/udp 27036:27037/tcp
    fw_open "Steam LAN game transfers" 27040/tcp
  fi

  # Faster updates: pacman downloads 5 packages at a time by default.
  if parallel_ok; then
    skip "ParallelDownloads = $(pacman_parallel)"
  elif grep -Eq '^#?[[:space:]]*ParallelDownloads' /etc/pacman.conf; then
    sudo sed -i -E 's/^#?[[:space:]]*ParallelDownloads.*/ParallelDownloads = 10/' /etc/pacman.conf
  else
    sudo sed -i '/^\[options\]/a ParallelDownloads = 10' /etc/pacman.conf
  fi

  # pacman keeps every old package version forever; this keeps the newest 3.
  # pacman-contrib also brings pacdiff, for merging .pacnew files (see the guide).
  need_pkgs pacman-contrib
  if systemctl -q is-enabled paccache.timer; then
    skip "paccache.timer"
  else
    sudo systemctl enable --now paccache.timer
  fi
fi

# 10. Optional extras (after tuning, so the firewall is already on) -----------
if $SUNSHINE; then
  step "Installing Sunshine"
  need_aur "Sunshine" sunshine sunshine sunshine-bin
  if have sunshine; then
    # Needed for KMS capture on a Wayland desktop (Sunshine's own docs).
    if [[ "$(getcap "$(readlink -f "$(command -v sunshine)")" 2>/dev/null)" != *cap_sys_admin* ]]; then
      sudo setcap cap_sys_admin+p "$(readlink -f "$(command -v sunshine)")"
    fi
    # The user service was renamed in newer Sunshine releases; enable whichever exists.
    SUNSHINE_UNIT=""
    for u in app-dev.lizardbyte.app.Sunshine.service sunshine.service; do
      if systemctl --user list-unit-files --no-legend "$u" 2>/dev/null | grep -q .; then SUNSHINE_UNIT="$u"; break; fi
    done
    if [[ -n $SUNSHINE_UNIT ]]; then
      systemctl --user enable "$SUNSHINE_UNIT"
    else
      note "enable Sunshine's user service yourself (systemctl --user list-unit-files | grep -i sunshine)."
    fi
    # Moonlight's ports, from Sunshine's docs. The admin page (47990) stays local.
    fw_open "Sunshine" 47984/tcp 47989/tcp 48010/tcp 47998:48000/udp
  fi
fi

if $LACT; then
  step "Installing LACT"
  need_aur "LACT" lact lact lact
  if have lact && ! systemctl -q is-enabled lactd 2>/dev/null; then sudo systemctl enable --now lactd; fi
fi

# 11. Snapshots before and after every pacman run (optional) -----------------
# Root only: /home holds games and models, not system state.
if $SNAPSHOTS && root_btrfs; then
  step "Setting up system snapshots"
  need_pkgs snapper btrfs-assistant

  if sudo snapper -c root get-config >/dev/null 2>&1; then
    skip "snapper root config"
  elif sudo snapper -c root create-config /; then
    sudo snapper -c root set-config \
      TIMELINE_CREATE=no NUMBER_CLEANUP=yes NUMBER_LIMIT=20 NUMBER_LIMIT_IMPORTANT=10
  else
    note "snapper couldn't set up /. Set it up in Btrfs Assistant > Snapper > Settings."
  fi
  # After the config exists: snap-pac's hooks need it.
  need_pkgs snap-pac
  systemctl -q is-enabled snapper-cleanup.timer || sudo systemctl enable --now snapper-cleanup.timer

  # List the snapshots in the boot menu, so a broken update can be booted around.
  case "$(bootloader)" in
    limine)
      need_pkgs limine-snapper-sync
      if unit_exists limine-snapper-sync.service; then
        systemctl -q is-enabled limine-snapper-sync.service || sudo systemctl enable --now limine-snapper-sync.service
      fi
      ;;
    grub)
      GRUB_BTRFS_NEW=false
      pkg_ok grub-btrfs || GRUB_BTRFS_NEW=true
      need_pkgs grub-btrfs inotify-tools
      if unit_exists grub-btrfsd.service; then
        systemctl -q is-enabled grub-btrfsd.service || sudo systemctl enable --now grub-btrfsd.service
      fi
      # The snapshot submenu appears once grub.cfg is regenerated.
      if $GRUB_BTRFS_NEW && pkg_ok grub-btrfs; then sudo grub-mkconfig -o /boot/grub/grub.cfg; fi
      ;;
  esac

  # Keep snapshots out of the file search index.
  if [[ -f /etc/updatedb.conf ]] && ! grep -q '\.snapshots' /etc/updatedb.conf; then
    if grep -q '^PRUNENAMES' /etc/updatedb.conf; then
      sudo sed -i -E 's/^(PRUNENAMES *= *"[^"]*)"/\1 .snapshots"/' /etc/updatedb.conf
    else
      echo 'PRUNENAMES = ".snapshots"' | sudo tee -a /etc/updatedb.conf >/dev/null
    fi
  fi
fi

# 12. x3d-mode helper (two-CCD X3D cache/frequency switch) ----------------
# Needs BIOS: CPPC Dynamic Preferred Cores = Driver. Skipped on every other CPU.
if x3d_cpu; then
  step "Installing x3d-mode helper"

  # Root-only setter: accepts exactly "cache" or "frequency", nothing else.
  put_file /usr/local/libexec/x3d-mode-set 0755 <<'EOF' || true
#!/usr/bin/env bash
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

  # Allow your user to run only that setter, only with those two values, without a password.
  if x3d_nopasswd >/dev/null 2>&1; then
    skip "x3d-mode sudo rule"
  else
    # Checked and written straight from memory: no temp file anywhere.
    SUDOERS_RULE="$USER ALL=(root) NOPASSWD: /usr/local/libexec/x3d-mode-set cache, /usr/local/libexec/x3d-mode-set frequency"
    if printf '%s\n' "$SUDOERS_RULE" | sudo visudo -cf - >/dev/null; then
      printf '%s\n' "$SUDOERS_RULE" | sudo install -m 0440 -o root -g root /dev/stdin /etc/sudoers.d/x3d-mode
    else
      echo "WARNING: sudoers rule failed validation; x3d-mode will ask for your password." >&2
    fi
  fi

  # User-facing command
  put_file /usr/local/bin/x3d-mode 0755 <<'EOF' || true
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

  # GameMode hook: cache mode while a game runs, back to frequency after.
  if $GAMING; then
    GM_INI="$HOME/.config/gamemode.ini"
    mkdir -p "$HOME/.config"
    if [[ ! -f "$GM_INI" ]]; then
      cat > "$GM_INI" <<'EOF'
[custom]
start=/usr/local/bin/x3d-mode game
end=/usr/local/bin/x3d-mode dev
script_timeout=10
EOF
    elif ! grep -q 'x3d-mode game' "$GM_INI"; then
      echo "NOTE: $GM_INI exists; add these lines under [custom] yourself:"
      echo "  start=/usr/local/bin/x3d-mode game"
      echo "  end=/usr/local/bin/x3d-mode dev"
    fi
    # GameMode pins by default and only auto-detects the 7900X3D/7950X3D, so turn it
    # off outright. Limited to the 16 V-Cache threads, Helldivers 2 kept dropping GPU
    # usage. Cache mode still favours those cores. To try it: pin_cores=0-7,16-23
    if ! grep -q '^\[cpu\]' "$GM_INI"; then
      cat >> "$GM_INI" <<'EOF'

[cpu]
park_cores=no
pin_cores=no
EOF
    fi
  fi
fi

# Make sure ~/.local/bin (Claude Code, Codex) is on PATH in fish, CachyOS's
# default shell, and in bash. fish runs with a plain PATH here, because this
# script's own PATH already contains the folder and fish would see it as done.
if $DEV; then
  if have fish; then
    # shellcheck disable=SC2016  # $HOME is expanded by fish
    env PATH=/usr/local/bin:/usr/bin fish -c 'fish_add_path -U $HOME/.local/bin' || true
  fi
  if ! grep -q '.local/bin' "$HOME/.bashrc" 2>/dev/null; then
    # shellcheck disable=SC2016  # written literally, expanded by bash at login
    echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.bashrc"
  fi
fi

# Report -------------------------------------------------------------------
step "Final state"
report
write_guide

step "Done"
echo " Instructions: $GUIDE_FILE"
echo " Check again anytime: bash $SCRIPT_PATH --check"
if (( N_REBOOT > 0 )); then
  echo " Next: reboot to finish the items marked REBOOT above."
fi
