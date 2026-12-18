#!/usr/bin/env bash
# Fedora 44/45 KDE: dev + local AI + gaming setup
# Installs: the graphics stack for the card it finds (NVIDIA: driver + CUDA from RPM
#           Fusion; AMD: Mesa and Vulkan), full codecs, dev tools including AMD
#           ROCm, Rust, VS Code, Claude Code, OpenCode, Codex CLI, gaming tools,
#           Bazzite/CachyOS/Nobara-style system tuning, and pre-update Btrfs snapshots.
#           Gaming on a two-CCD Ryzen X3D adds the x3d-mode switch.
# It checks what is already set up first and only does what is missing, so it is
# safe to re-run at any time.
#
# Run as your normal user (not root):  bash fedora-setup.sh
#   --check         show what is installed/active and change nothing (no sudo needed)
#   --guide         only write the instructions file (no sudo needed)
#   --no-update     skip the full "dnf upgrade" at the start
#   --no-dev        skip dev tools, AMD ROCm and the AI coding CLIs
#   --no-gaming     skip gaming packages and the GameMode/X3D/shader/DLSS setup
#   --no-tuning     skip sysctl, zram, audio, firewall, disk check and cleanup steps
#   --no-snapshots  skip snapper and the pre-dnf snapshots
#   --lan=CIDR      allow sharing from a private IPv4 subnet (default: none)
#   --sunshine      also install Sunshine (stream games to Moonlight clients)
#   --lact          also install LACT (GPU fan curves, power limit, clocks)
set -euo pipefail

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

MODE=apply
MANUAL=false
UPDATE=true
DEV=true
GAMING=true
TUNING=true
SNAPSHOTS=true
LAN=""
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
    --lan=*)        LAN="${arg#*=}"; [[ -n $LAN ]] || { echo "Missing LAN subnet" >&2; exit 1; } ;;
    --sunshine)     SUNSHINE=true ;;
    --lact)         LACT=true ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

if [[ -n $LAN ]]; then
  if ! $TUNING; then echo "--lan requires firewall tuning" >&2; exit 1; fi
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

SCRIPT_PATH="$(readlink -f "$0")"
# The guide lives next to the script, so the folder stays complete.
GUIDE_FILE="$(dirname "$SCRIPT_PATH")/fedora-setup-guide.txt"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
skip() { printf '    already done: %s\n' "$*"; }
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
  curl --proto '=https' --proto-redir '=https' -fsSL "$url" -o "$file" || exit 1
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
  if [[ -r $path && ! -L $path && $(stat -c '%u:%g:%a' "$path") == "0:0:${mode#0}" ]] &&
     [[ "$(cat "$path"; printf x)" == "$content" ]]; then
    skip "$path"
    return 1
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
detect_gpu() {
  local d ids=""
  for d in /sys/bus/pci/devices/*; do
    [[ "$(cat "$d/class" 2>/dev/null)" == 0x03* ]] && ids+=" $(cat "$d/vendor")"
  done
  case "$ids" in
    *0x10de*) echo nvidia ;;
    *0x1002*) echo amd ;;
    *)        echo other ;;
  esac
}
GPU="$(detect_gpu)"
case $GPU in
  nvidia) GPU_LABEL="NVIDIA" ;;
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
# Shader cache size: NVIDIA's driver and Mesa (AMD, Intel) read different variables.
if [[ $GPU == nvidia ]]; then
  SHADER_CONF="$HOME/.config/environment.d/90-nvidia-shader-cache.conf"
  SHADER_LINE="__GL_SHADER_DISK_CACHE_SIZE=17179869184"
else
  SHADER_CONF="$HOME/.config/environment.d/90-mesa-shader-cache.conf"
  SHADER_LINE="MESA_SHADER_CACHE_MAX_SIZE=16G"
fi
# Login autostarts that fail at every login on Plasma Wayland.
AUTOSTARTS_OFF=(imsettings-start)
if [[ $GPU == nvidia ]]; then AUTOSTARTS_OFF+=(nvidia-settings-user); fi
# Only the two-CCD X3D chips (7900X3D, 7950X3D, 9900X3D, 9950X3D) have the V-Cache
# driver that x3d-mode switches. One-CCD X3D chips need nothing extra.
x3d_cpu()          { [[ "$(grep -m1 '^model name' /proc/cpuinfo)" =~ [79]9[05]0X3D([^0-9A-Z]|$) ]]; }
cpu_name()         { grep -m1 '^model name' /proc/cpuinfo | sed 's/^[^:]*: *//'; }
mesa_version()     { rpm -q --qf '%{VERSION}' mesa-dri-drivers.x86_64 2>/dev/null; }
secure_boot_on()   { [[ "$(mokutil --sb-state 2>/dev/null)" == *enabled* ]]; }
mok_enrolled()     { [[ "$(mokutil --list-enrolled 2>/dev/null)" == *akmods@* ]]; }
mok_queued()       { [[ -n "$(mokutil --list-new 2>/dev/null)" ]]; }
newest_kernel()    { rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort -V | tail -1; }
on_newest_kernel() { [[ "$(uname -r)" == "$(newest_kernel)" ]]; }
driver_rpm()       { rpm -q --qf '%{VERSION}' xorg-x11-drv-nvidia 2>/dev/null; }
driver_live()      { [[ "$(cat /sys/module/nvidia/version 2>/dev/null)" == "$(driver_rpm)" ]]; }
kmod_for_newest()  { [[ -n "$(modinfo -k "$(newest_kernel)" -F version nvidia 2>/dev/null)" ]]; }
kmod_is_open()     { [[ "$(modinfo -F license nvidia 2>/dev/null)" == *MIT* ]]; }
kmod_loaded()      { [[ -r /proc/driver/nvidia/version ]]; }
sb_key_ok()        { ! secure_boot_on || mok_enrolled; }
gl_flatpak()       { local v; v="$(driver_rpm)"; flatpak info "org.freedesktop.Platform.$1.nvidia-${v//./-}" 1.4; }
x3d_active()       { compgen -G '/sys/bus/platform/drivers/amd_x3d_vcache/*/amd_x3d_mode'; }
x3d_gaming()       { $GAMING && x3d_cpu; }
sysctl_is()        { [[ "$(sysctl -n "$1" 2>/dev/null)" == "$2" ]]; }
x3d_hooks() {
  local file="$HOME/.config/gamemode.ini"
  grep -Eq '^start[[:space:]]*=[[:space:]]*/usr/local/bin/x3d-mode game[[:space:]]*$' "$file" &&
    grep -Eq '^end[[:space:]]*=[[:space:]]*/usr/local/bin/x3d-mode dev[[:space:]]*$' "$file"
}
x3d_no_pinning() {
  local file="$HOME/.config/gamemode.ini"
  grep -Eq '^pin_cores[[:space:]]*=[[:space:]]*no[[:space:]]*$' "$file" &&
    grep -Eq '^park_cores[[:space:]]*=[[:space:]]*no[[:space:]]*$' "$file"
}
in_file()          { grep -q "$1" "$2" 2>/dev/null; }
hud_layer()        { local rt; rt="$(flatpak info --show-runtime com.heroicgameslauncher.hgl 2>/dev/null)"; printf '%s' "${rt##*/}"; }
firewall_up()      { [[ "$(firewall-cmd --state 2>/dev/null)" == running ]]; }
firewall_tight()   { firewall_up && ! firewall-cmd -q --query-port=1025-65535/tcp && ! firewall-cmd -q --query-port=1025-65535/udp; }
root_btrfs()       { [[ "$(findmnt -no FSTYPE /)" == btrfs ]]; }
scrub_on()         { systemctl -q is-enabled btrfs-scrub.timer && in_file '^BTRFS_SCRUB_MOUNTPOINTS="auto"' /etc/sysconfig/btrfsmaintenance; }
powerd_off()       { ! systemctl -q is-enabled nvidia-powerd; }
# True when each named login autostart is absent or hidden by a user override.
autostart_off() {
  local n
  for n in "$@"; do
    [[ ! -e "/etc/xdg/autostart/$n.desktop" ]] || in_file '^Hidden=true' "$HOME/.config/autostart/$n.desktop" || return 1
  done
}

# Source-bound exceptions only. --lan has already validated the network.
fw_open() {
  local p port proto rule changed=false
  [[ -n $LAN ]] || return 0
  if firewall_up; then
    for p in "$@"; do
      port="${p%/*}"; proto="${p#*/}"
      rule="rule family=ipv4 source address=$LAN port port=${port/:/-} protocol=$proto accept"
      if ! sudo firewall-cmd -q --permanent --query-rich-rule="$rule"; then
        sudo firewall-cmd -q --permanent --add-rich-rule="$rule"
        changed=true
      fi
    done
    if $changed; then sudo firewall-cmd -q --reload; else skip "sharing with $LAN ($*)"; fi
  else
    echo "Cannot allow sharing with $LAN without an active firewall." >&2
    exit 1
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
  printf ' %s, kernel %s\n' "$(cat /etc/fedora-release)" "$(uname -r)"
  printf ' CPU: %s, graphics set up for: %s\n' "$(cpu_name)" "$GPU_LABEL"

  group "Base system"
  item "RPM Fusion repos" rpm -q rpmfusion-free-release rpmfusion-nonfree-release
  if on_newest_kernel; then pass "Running the newest installed kernel"
  else wait_reboot "Running the newest installed kernel ($(newest_kernel))"; fi
  case $GPU in
    nvidia)
      item "Secure Boot key enrolled (or Secure Boot off)" sb_key_ok

      group "NVIDIA ($(driver_rpm))"
      item "Kernel module loaded" kmod_loaded
      item "Open kernel module in use" kmod_is_open
      item "Module built for the newest kernel" kmod_for_newest
      if driver_live; then pass "Loaded driver matches the installed packages"
      else wait_reboot "Loaded driver matches the installed packages"; fi
      item "CUDA runtime" rpm -q xorg-x11-drv-nvidia-cuda
      if $GAMING; then item "32-bit libraries" rpm -q xorg-x11-drv-nvidia-libs.i686; fi
      item "Video acceleration (VA-API)" rpm -q libva-nvidia-driver.x86_64
      item "Flatpak GL runtime matches the driver" gl_flatpak GL
      item "Flatpak 32-bit GL runtime matches the driver" gl_flatpak GL32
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
      if $GAMING; then item "32-bit Mesa for Steam" rpm -q mesa-dri-drivers.i686 mesa-vulkan-drivers.i686; fi
      item "Video acceleration with full codecs (VA-API)" rpm -q "${VA_PACKAGES[@]}"
      if $DEV; then
        item "ROCm runtime (HIP, OpenCL)" rpm -q "${ROCM_PACKAGES[@]}"
        if [[ ! -r /dev/kfd || ! -w /dev/kfd ]]; then
          row INFO "ROCm needs access to /dev/kfd. Check rocminfo after reboot."
        fi
      fi
      ;;
    *)
      group "Graphics"
      row INFO "No NVIDIA or AMD card found: Fedora's Mesa driver is used as it is"
      if $GAMING; then item "32-bit Mesa for Steam" rpm -q mesa-dri-drivers.i686 mesa-vulkan-drivers.i686; fi
      ;;
  esac

  group "Codecs"
  item "Full ffmpeg" rpm -q ffmpeg
  item "GStreamer plugins" rpm -q gstreamer1-plugin-libav gstreamer1-plugins-bad-freeworld

  if $DEV; then
    group "Dev tools"
    item "Compiler toolchain" rpm -q gcc make cmake clang
    item "Rust (rustup)" have rustup
    item "VS Code" have code
    item "Cursor" have cursor
    item "Claude Code" have claude
    item "OpenCode" have opencode
    item "Codex CLI" have codex
    item "Distrobox" have distrobox
  fi

  if $GAMING; then
    group "Gaming"
    item "Steam" rpm -q steam
    item "GameMode 64-bit" rpm -q gamemode.x86_64
    item "GameMode 32-bit" rpm -q gamemode.i686
    item "MangoHud 64-bit + 32-bit" rpm -q mangohud.x86_64 mangohud.i686
    item "MangoHud overlay config" test -e "$HOME/.config/MangoHud/MangoHud.conf"
    item "gamescope" rpm -q gamescope
    item "Lutris" rpm -q lutris
    item "GOverlay" rpm -q goverlay
    item "Heroic" flatpak info com.heroicgameslauncher.hgl
    item "MangoHud for Heroic" flatpak info org.freedesktop.Platform.VulkanLayer.MangoHud "$(hud_layer)"
    item "ProtonUp-Qt" flatpak info net.davidotek.pupgui2
    item "Protontricks" flatpak info com.github.Matoking.protontricks
    item "GPU Screen Recorder" flatpak info com.dec05eba.gpu_screen_recorder
    if [[ $GPU == nvidia ]]; then item "dlss-swapper" have dlss-swapper; fi
    item "ntsync" test -e /dev/ntsync
    item "DualSense touchpad ignored on the desktop" test -e /etc/udev/rules.d/71-dualsense-touchpad.rules
    item "Bluetooth fast connect" in_file '^FastConnectable = true' /etc/bluetooth/main.conf
    item "16 GB shader cache" in_file "^$SHADER_LINE\$" "$SHADER_CONF"
    if x3d_gaming; then
      item "GameMode switches X3D mode on start and exit" x3d_hooks
      item "GameMode leaves all cores available" x3d_no_pinning
    fi
  fi

  if x3d_gaming; then
    group "Ryzen X3D"
    item "x3d-mode helper" have x3d-mode
    item "x3d-mode setter" test -x /usr/local/libexec/x3d-mode-set
    item "X3D driver active (BIOS CPPC = Driver)" x3d_active
  fi

  if $TUNING; then
    group "System tuning"
    live "BBR congestion control" /etc/sysctl.d/90-gaming-dev.conf sysctl_is net.ipv4.tcp_congestion_control bbr
    live "File-watcher limit" /etc/sysctl.d/90-gaming-dev.conf sysctl_is fs.inotify.max_user_instances 8192
    live "Earlier disk write flushing" /etc/sysctl.d/90-gaming-dev.conf sysctl_is vm.dirty_bytes 268435456
    live "zram uses zstd" /etc/systemd/zram-generator.conf in_file '\[zstd\]' /sys/block/zram0/comp_algorithm
    item "Audio devices stay awake" test -e /etc/wireplumber/wireplumber.conf.d/51-disable-suspension.conf
    item "Wine audio crackle fix" test -e /etc/pipewire/pipewire-pulse.conf.d/wine_gaming.conf
    item "Monthly Btrfs check of every drive" scrub_on
    if systemctl -q is-active fstrim.timer; then row INFO "Periodic SSD TRIM active"
    else row INFO "Check discard mount options or fstrim.timer for SSD TRIM"; fi
    item "Firewall active without the broad desktop port ranges" firewall_tight
    item "10 parallel dnf downloads" test -e /etc/dnf/libdnf5.conf.d/90-parallel-downloads.conf
    if [[ $GPU == nvidia ]]; then item "Laptop-only nvidia-powerd turned off" powerd_off; fi
    item "Failing login autostarts turned off" autostart_off "${AUTOSTARTS_OFF[@]}"
  fi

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
  if $LACT; then
    item "LACT GPU control" rpm -q lact
    item "LACT service running" systemctl -q is-active lactd
  else
    extra "LACT GPU control" "add with --lact" rpm -q lact
  fi

  printf '\n Summary: %d OK, %d missing, %d waiting for a reboot\n' "$N_OK" "$N_MISSING" "$N_REBOOT"
}

# Instructions file --------------------------------------------------------
write_guide() {
  {
    printf 'FEDORA SETUP GUIDE\n'
    printf 'Written by fedora-setup.sh on %s\n' "$(date '+%Y-%m-%d %H:%M')"
    printf 'Refresh this file:  bash %s --guide\n' "$SCRIPT_PATH"
    printf 'Check the system:   bash %s --check\n' "$SCRIPT_PATH"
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

ntsync: GE-Proton uses it automatically, no launch option needed. To confirm
while a game runs:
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
With snapshots enabled on a Btrfs root, snapper takes a system snapshot
before each dnf transaction. It keeps the last 10 and excludes /home.

  sudo snapper -c root list                     list snapshots
  sudo snapper -c root status <pre>..<post>     see what changed
  sudo snapper -c root undochange <pre>..<post> put those files back

Btrfs Assistant does the same with a GUI. These undo file changes, but you can't
boot into a snapshot, and /boot isn't included, so kernels aren't covered. They
do not replace a backup.

Once a month, every Btrfs drive is read and compared with its checksums (a
"scrub"). This runs on the 1st, or at the next boot if the PC was off. It only
reads data in use, so it usually takes minutes. Your data is stored as one copy,
so a scrub finds corruption but can't repair it: restore that file from a backup.

Nothing pops up if it finds a problem, so look at the results now and then:
  sudo btrfs scrub status /
  sudo btrfs scrub status /data        "no errors found" is what you want

Run one now:  sudo systemctl start btrfs-scrub.service


EOF
    case $GPU in
    nvidia) cat <<'EOF'
12. NVIDIA DRIVER UPDATES
-------------------------
After a kernel or driver update, the module is rebuilt in the background, which
takes a few minutes. Before rebooting, confirm it finished by running the
--check command from the top of this file.
"Module built for the newest kernel" must say OK.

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
ROCm comes with the dev tools. Run rocminfo to check GPU access for local AI.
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
Easy Anti-Cheat Linux v2 (for example Fortnite) needs Secure Boot, TPM 2.0,
kernel lockdown and modules signed by a recognised authority.
EOF
    if [[ $GPU == nvidia ]]; then cat <<'EOF'
Your NVIDIA module is signed with your own local key, and Epic says an enrolled
key doesn't satisfy this by itself, so expect EAC v2 games to refuse to run on
this setup.
EOF
    else cat <<'EOF'
The graphics driver is part of Fedora's own signed kernel, so no self-signed
module stands in the way. Whether a game runs still depends on the other checks,
so try the one you care about.
EOF
    fi
    cat <<'EOF'


14. SYSTEM SETTINGS AND HOW TO UNDO THEM
----------------------------------------
Each setting is one file. Delete it with sudo rm and reboot to undo it.

  /etc/sysctl.d/90-gaming-dev.conf
      BBR networking, MTU probing, file-watcher limit, zram swap behaviour,
      earlier disk write flushing
  /etc/systemd/zram-generator.conf
      16 GB zstd zram instead of Fedora's 8 GB lzo-rle
  /etc/udev/rules.d/71-dualsense-touchpad.rules
      stops the DualSense touchpad moving the mouse
  /etc/wireplumber/wireplumber.conf.d/51-disable-suspension.conf
      keeps audio devices awake. Delete this if you never hear pops or
      clipped sound when audio starts.
  /etc/pipewire/pipewire-pulse.conf.d/wine_gaming.conf
      bigger Wine audio buffer, against crackling
  /etc/dnf/libdnf5-plugins/actions.d/snapper.actions
      the snapshot before each dnf transaction
  /etc/dnf/libdnf5.conf.d/90-parallel-downloads.conf
      10 downloads at once, up from dnf's default of 3
EOF
    printf '  %s\n      16 GB shader cache, up from the 1 GB default\n' "${SHADER_CONF/#$HOME/\~}"
    if x3d_gaming; then
      printf '  /etc/sudoers.d/x3d-mode, /usr/local/libexec/x3d-mode-set\n'
      printf '  /usr/local/bin/x3d-mode\n      Remove the sudo rule first, then both helpers and the GameMode hooks.\n'
      printf '  ~/.config/gamemode.ini\n      X3D switching ([custom]) and core pinning, which is off ([cpu])\n'
    fi
    printf '  ~/.config/MangoHud/MangoHud.conf\n      what the MangoHud overlay shows\n'
    printf '  ~/.config/autostart/%s.desktop\n' "${AUTOSTARTS_OFF[@]}"
    printf '      hide autostarts that fail at every login on Plasma Wayland\n'
    cat <<'EOF'

These are undone with a command instead:
  Firewall (firewalld):
      sudo firewall-cmd --permanent --list-rich-rules
      sudo firewall-cmd --permanent --remove-rich-rule='<exact rule>'
      sudo firewall-cmd --reload
      Restore any previous port ranges from your own firewall configuration.
  Monthly disk check:
      sudo systemctl disable --now btrfs-scrub.timer
EOF
    if [[ $GPU == nvidia ]]; then cat <<'EOF'
  nvidia-powerd, a laptop feature that stops at every boot on this PC:
      sudo systemctl enable nvidia-powerd
EOF
    fi
    cat <<'EOF'

Firewall tuning closes the desktop zone's broad 1025-65535 port ranges
when present. Existing individual exceptions stay in place. If older setup
versions opened sharing services, review them with firewall-cmd --list-all.

Left at Fedora's defaults on purpose:
  - NVMe scheduler stays on "none". Bazzite and CachyOS use kyber, Nobara uses
    none, and there is no problem here for it to fix. To try kyber until the
    next reboot:  echo kyber | sudo tee /sys/block/nvme0n1/queue/scheduler
  - vm.max_map_count stays at 1048576. Only Star Citizen is known to want more:
    if you play it, add vm.max_map_count = 16777216 to the sysctl file above.


To allow KDE Connect, local discovery and selected
gaming or Sunshine ports, specify a trusted subnet like --lan=192.168.1.0/24.
Existing exceptions are unchanged. Review those separately on public Wi-Fi.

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

Bluetooth is switched off on this PC. To use it:
  rfkill unblock bluetooth
Then pair in System Settings > Bluetooth:
  DualSense: hold Create + PS until the light bar flashes.
  Xbox: hold the small pair button on top until the Xbox logo flashes fast.

Steam: check Settings > Controller. It shows connected controllers and has a
test screen. Adaptive triggers and haptics depend on the game.

The DualSense touchpad no longer moves your mouse. Games and Steam still see it.
Bluetooth fast connect applies to the DualSense. The Xbox pad uses Bluetooth Low
Energy, so it doesn't benefit. To undo it, remove FastConnectable from
/etc/bluetooth/main.conf.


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

step "Current state"
report

# 1. System update --------------------------------------------------------
if $UPDATE; then
  step "Updating the system"
  sudo dnf upgrade --refresh -y
fi

# 2. RPM Fusion (free + nonfree) -------------------------------------------
step "Enabling RPM Fusion"
if rpm -q rpmfusion-free-release rpmfusion-nonfree-release >/dev/null 2>&1; then
  skip "RPM Fusion repos"
else
  FED="$(rpm -E %fedora)"
  sudo dnf install -y \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FED}.noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FED}.noarch.rpm"
fi

# 3-4. Graphics stack for the card found ------------------------------------
MOK_PENDING=false
case $GPU in
nvidia)
  # 3. Secure Boot key (only if Secure Boot is on). Only the NVIDIA module needs
  # it: it is built on this PC, so the kernel only loads it signed with this key.
  need_pkgs mokutil
  if secure_boot_on; then
    if mok_enrolled; then
      skip "Secure Boot signing key"
    elif mok_queued; then
      echo "A key is already waiting for the blue MOK screen; finish that on the next reboot."
      MOK_PENDING=true
    else
      MOK_KEY=/etc/pki/akmods/certs/public_key.der
      step "Secure Boot is ON: creating a signing key for the NVIDIA module"
      need_pkgs kmodtool akmods openssl
      sudo test -f "$MOK_KEY" || sudo kmodgenca -a
      echo "You'll now set a one-time password. Remember it: you type it once at the blue MOK screen after reboot."
      sudo mokutil --import "$MOK_KEY"
      MOK_PENDING=true
    fi
  fi

  # 4. NVIDIA driver + CUDA runtime
  step "Installing the NVIDIA driver and CUDA runtime"
  need_pkgs kernel-devel akmod-nvidia xorg-x11-drv-nvidia-cuda nvtop
  # Keep dnf autoremove from ever taking the driver out (RPM Fusion's advice).
  sudo dnf mark user akmod-nvidia >/dev/null 2>&1 || true

  if ! kmod_for_newest; then
    step "Building the NVIDIA kernel module (can take a few minutes)"
    sudo akmods --force --kernels "$(newest_kernel)"
  fi
  if kmod_for_newest; then
    echo "NVIDIA module built: version $(modinfo -k "$(newest_kernel)" -F version nvidia)"
  else
    echo "WARNING: module not found yet. It will retry on next boot; check with: modinfo -F version nvidia"
  fi
  ;;
amd)
  step "Installing AMD firmware, Mesa and Vulkan"
  need_pkgs amd-gpu-firmware mesa-dri-drivers.x86_64 mesa-vulkan-drivers.x86_64 \
    vulkan-tools nvtop
  if $DEV; then
    step "Installing ROCm for local AI"
    need_pkgs "${ROCM_PACKAGES[@]}"
  fi
  ;;
*)
  step "Graphics driver"
  echo "No NVIDIA or AMD card found, so Fedora's Mesa driver stays as it is."
  ;;
esac

# 4b. Full codecs + hardware video acceleration ------------------------------
# Bazzite and Nobara ship these out of the box; stock Fedora has the patent-free set.
step "Installing full codecs and video acceleration"
if rpm -q ffmpeg-free >/dev/null 2>&1; then
  sudo dnf swap -y ffmpeg-free ffmpeg --allowerasing
fi
need_pkgs ffmpeg gstreamer1-plugin-libav gstreamer1-plugins-bad-freeworld libva-utils
case $GPU in
nvidia)
  need_pkgs libva-nvidia-driver.x86_64 libva-nvidia-driver.i686 vdpauinfo
  ;;
amd)
  # Fedora's Mesa leaves out H.264 and HEVC; RPM Fusion's build has them. It sits
  # next to Fedora's (dri-freeworld); --allowerasing replaces the separate
  # mesa-va-drivers package that older Fedora releases still have.
  if rpm -q "${VA_PACKAGES[@]}" >/dev/null 2>&1; then
    skip "mesa-va-drivers-freeworld"
  else
    sudo dnf install -y --allowerasing "${VA_PACKAGES[@]}"
  fi
  ;;
esac

if $DEV; then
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
    python3 python3-pip python3-devel nodejs npm \
    jq ripgrep fd-find htop curl wget unzip \
    distrobox btop fastfetch compsize lm_sensors p7zip
  git lfs install >/dev/null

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
  RUST_HAVE="$(rustup component list --installed)"
  for c in rust-analyzer clippy rustfmt; do
    [[ "$RUST_HAVE" == *"$c"* ]] || rustup component add "$c"
  done

  # 6. VS Code (Microsoft repo) ---------------------------------------------
  step "Installing VS Code"
  if rpm -q code >/dev/null 2>&1; then
    skip "VS Code"
  else
    sudo rpm --import https://packages.microsoft.com/keys/microsoft.asc
    sudo tee /etc/yum.repos.d/vscode.repo >/dev/null <<'EOF'
[code]
name=Visual Studio Code
baseurl=https://packages.microsoft.com/yumrepos/vscode
enabled=1
autorefresh=1
type=rpm-md
gpgcheck=1
gpgkey=https://packages.microsoft.com/keys/microsoft.asc
EOF
    sudo dnf install -y code
  fi

  # 6b. Cursor (official repo, same file the Cursor RPM writes) ---------------
  step "Installing Cursor"
  if rpm -q cursor >/dev/null 2>&1; then
    skip "Cursor"
  else
    sudo tee /etc/yum.repos.d/cursor.repo >/dev/null <<'EOF'
[cursor]
name=Cursor
baseurl=https://downloads.cursor.com/yumrepo
enabled=1
gpgcheck=1
gpgkey=https://downloads.cursor.com/keys/anysphere.asc
repo_gpgcheck=1
EOF
    sudo dnf install -y cursor || echo "NOTE: Cursor didn't install; get it from https://cursor.com instead."
  fi

  # 7. Claude Code (native installer, auto-updates) --------------------------
  if have claude; then
    skip "Claude Code"
  else
    step "Installing Claude Code"
    verified_installer https://claude.ai/install.sh \
      2c5506d110560bf618bbe88f678f2c2a0047c86a9c6585fc84976120b1de0b44 bash || MANUAL=true
  fi

  # 8. OpenCode --------------------------------------------------------------
  if have opencode; then
    skip "OpenCode"
  else
    step "Installing OpenCode"
    verified_installer https://opencode.ai/install \
      d29b6c2dd5b05c554f9fdf30641f94f5ecdd595ceaafa91b74fa5b352800004a bash || MANUAL=true
  fi

  # 8b. Codex CLI (OpenAI, terminal) -----------------------------------------
  if have codex; then
    skip "Codex CLI"
  else
    step "Installing Codex CLI"
    verified_installer https://chatgpt.com/codex/install.sh \
      a1b306ce2341477eb7d1394055936020e2e1e2889ef02381b2265b57b37b991d sh || MANUAL=true
  fi
fi

# 9. Gaming (optional) -----------------------------------------------------
if $GAMING; then
  step "Installing gaming tools"
  # 32-bit graphics libraries for Steam and older games.
  if [[ $GPU == nvidia ]]; then GPU32=(xorg-x11-drv-nvidia-libs.i686)
  else GPU32=(mesa-dri-drivers.i686 mesa-vulkan-drivers.i686); fi
  need_pkgs \
    steam steam-devices \
    "${GPU32[@]}" \
    gamemode.x86_64 gamemode.i686 mangohud.x86_64 mangohud.i686 gamescope \
    goverlay ntsync-autoload
  # Same flag Bazzite uses: Lutris fetches its own runners, so skip the weak deps.
  if rpm -q lutris >/dev/null 2>&1; then
    skip "Lutris"
  else
    sudo dnf install -y --setopt=install_weak_deps=False lutris
  fi

  # Flathub apps. Protontricks is the Flatpak on purpose: the RPM drags in 2 GiB
  # of Wine + mingw. GPU Screen Recorder is Nobara's low-overhead recorder (NVENC
  # on NVIDIA, VA-API on AMD).
  need_pkgs flatpak
  flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  need_flatpaks \
    com.heroicgameslauncher.hgl \
    net.davidotek.pupgui2 \
    com.github.Matoking.protontricks \
    com.dec05eba.gpu_screen_recorder
  # Flatpak sandboxes can't see the second Steam library unless told to.
  if [[ -d /data/games ]]; then
    flatpak override --user --filesystem=/data/games com.github.Matoking.protontricks
  fi
  # Heroic's "Enable Mangohud" needs the layer built for Heroic's own runtime.
  HUD_BRANCH="$(hud_layer)"
  if [[ -n "$HUD_BRANCH" ]] && ! flatpak info org.freedesktop.Platform.VulkanLayer.MangoHud "$HUD_BRANCH" >/dev/null 2>&1; then
    flatpak install --user -y flathub "org.freedesktop.Platform.VulkanLayer.MangoHud//$HUD_BRANCH" \
      || echo "NOTE: MangoHud for Heroic isn't on Flathub for $HUD_BRANCH yet."
  fi
  # Flatpak games need a GL runtime that matches the NVIDIA driver exactly (Bazzite
  # runs a service for this). Flathub can lag a new driver by a few days. Mesa
  # (AMD, Intel) comes inside the Flatpak runtime, so it needs nothing here.
  if [[ $GPU == nvidia ]]; then
    NV_DASHED="$(driver_rpm)"; NV_DASHED="${NV_DASHED//./-}"
    for gl in GL GL32; do
      if ! gl_flatpak "$gl" >/dev/null 2>&1; then
        flatpak install --user -y flathub "org.freedesktop.Platform.$gl.nvidia-$NV_DASHED//1.4" \
          || echo "NOTE: Flathub doesn't have $gl for this driver yet; retry later with --check."
      fi
    done
  fi

  # Let your user use GameMode
  if id -nG "$USER" | grep -qw gamemode; then
    skip "gamemode group"
  else
    sudo usermod -aG gamemode "$USER"
  fi

  # 16 GB shader cache for large libraries, up from the 1 GB default of both the
  # NVIDIA driver and Mesa. Set for the whole session as NVIDIA's README advises:
  # an app that sets it alone can make others wipe it.
  mkdir -p "$HOME/.config/environment.d"
  if in_file "^$SHADER_LINE\$" "$SHADER_CONF"; then
    skip "shader cache"
  else
    printf '%s\n' "$SHADER_LINE" > "$SHADER_CONF"
  fi

  # MangoHud's defaults leave out 1% lows and temperatures. Written only once,
  # because GOverlay and the user edit this file.
  if [[ -e "$HOME/.config/MangoHud/MangoHud.conf" ]]; then
    skip "MangoHud config"
  else
    mkdir -p "$HOME/.config/MangoHud"
    cat > "$HOME/.config/MangoHud/MangoHud.conf" <<'EOF'
# Written once by fedora-setup.sh. Edit freely, or use GOverlay.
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

  # Per-game wrapper for the newest DLSS (NVIDIA only). Use it as: dlss-swapper %command%
  if [[ $GPU == nvidia ]]; then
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
  systemctl --user enable app-dev.lizardbyte.app.Sunshine.service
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

# 10. System tuning (optional) ---------------------------------------------
# Only settings that still change something on Fedora 44 / kernel 7.2 and this
# hardware. Each one is a single file, so deleting it undoes it (see the guide).
if $TUNING; then
  step "Applying Bazzite/CachyOS/Nobara system tuning"

  if put_file /etc/sysctl.d/90-gaming-dev.conf <<'EOF'; then
# Bazzite: BBR congestion control. Bazzite + Nobara: recover from broken-MTU paths
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_mtu_probing = 1
# Bazzite: file-watcher limit (Fedora's 128 is easy to hit with VS Code + Node)
fs.inotify.max_user_instances = 8192
# CachyOS: swap is RAM-backed zram here, so use it freely
vm.swappiness = 100
# CachyOS: flush writes early. Percent defaults allow ~12 GB of dirty pages on
# this machine, which can stall everything when it all hits the disk at once.
vm.dirty_bytes = 268435456
vm.dirty_background_bytes = 67108864
EOF
    sudo sysctl -q -p /etc/sysctl.d/90-gaming-dev.conf
  fi

  # Bazzite: zstd zram, up to 16 GB (Fedora: lzo-rle, 8 GB). Applies after reboot.
  put_file /etc/systemd/zram-generator.conf <<'EOF' || true
[zram0]
compression-algorithm = zstd
zram-size = min(ram / 2, 16384)
EOF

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

  # Monthly checksum read of every Btrfs drive. Fedora ships the timer turned off.
  # "auto" finds each drive once, so / and /home share one pass.
  need_pkgs btrfsmaintenance
  if ! in_file '^BTRFS_SCRUB_MOUNTPOINTS="auto"' /etc/sysconfig/btrfsmaintenance; then
    sudo sed -i 's/^BTRFS_SCRUB_MOUNTPOINTS=.*/BTRFS_SCRUB_MOUNTPOINTS="auto"/' /etc/sysconfig/btrfsmaintenance
  fi
  sudo systemctl enable --now btrfs-scrub.timer

  # Close Fedora Workstation's broad ranges without adding public exceptions.
  if firewall_up; then
    changed=false
    for proto in tcp udp; do
      if sudo firewall-cmd -q --permanent --query-port="1025-65535/$proto"; then
        sudo firewall-cmd -q --permanent --remove-port="1025-65535/$proto"
        changed=true
      fi
    done
    if $changed; then sudo firewall-cmd -q --reload; fi
  fi
  if [[ -n $LAN ]]; then
    fw_open 1714:1764/tcp 1714:1764/udp 5353/udp
    if $GAMING; then fw_open 27031:27036/udp 27036:27037/tcp 27040/tcp; fi
    if $SUNSHINE; then fw_open 47984/tcp 47989/tcp 48010/tcp 47998:48000/udp; fi
  fi

  # dnf downloads 3 packages at a time by default.
  put_file /etc/dnf/libdnf5.conf.d/90-parallel-downloads.conf <<'EOF' || true
[main]
max_parallel_downloads=10
EOF

  # Dynamic Boost for laptops. On this desktop it exits with "UnSupported System"
  # at every boot. The driver package only enables it on first install.
  if [[ $GPU == nvidia ]]; then
    if powerd_off; then
      skip "nvidia-powerd"
    else
      sudo systemctl disable nvidia-powerd
    fi
  fi

  # Both fail at every login on Plasma Wayland: IMSettings doesn't support the
  # desktop, and nvidia-settings has no saved settings to load.
  mkdir -p "$HOME/.config/autostart"
  for entry in "${AUTOSTARTS_OFF[@]}"; do
    autostart_off "$entry" || printf '[Desktop Entry]\nHidden=true\n' > "$HOME/.config/autostart/$entry.desktop"
  done
fi

# 11. Snapshots before every dnf transaction (optional) --------------------
# Bazzite gets rollback from its image updates; this is the closest fit for a
# normal Fedora install. Root only: /home holds games and models, not system state.
if $SNAPSHOTS && root_btrfs; then
  step "Setting up system snapshots"
  need_pkgs snapper btrfs-assistant libdnf5-plugin-actions

  if sudo snapper -c root get-config >/dev/null 2>&1; then
    skip "snapper root config"
  else
    sudo snapper -c root create-config /
    sudo snapper -c root set-config \
      TIMELINE_CREATE=no NUMBER_CLEANUP=yes NUMBER_LIMIT=10 NUMBER_LIMIT_IMPORTANT=5
  fi

  put_file /etc/dnf/libdnf5-plugins/actions.d/snapper.actions <<'EOF' || true
# Runs once per transaction. A failed snapshot does not block dnf.
pre_transaction:::enabled=host-only:/usr/bin/snapper -c root create -c number -d dnf-pre-transaction
EOF
  sudo systemctl enable --now snapper-cleanup.timer

  # Keep snapshots out of the plocate index.
  if ! grep -q '^PRUNENAMES' /etc/updatedb.conf; then
    echo 'PRUNENAMES = ".snapshots"' | sudo tee -a /etc/updatedb.conf >/dev/null
  fi
fi

# 12. x3d-mode helper (two-CCD X3D cache/frequency switch) ----------------
# Needs BIOS: CPPC Dynamic Preferred Cores = Driver. Skipped on every other CPU.
if x3d_gaming && ! x3d_active >/dev/null; then
  note "X3D driver inactive. Set CPPC Dynamic Preferred Cores to Driver in the BIOS, reboot and rerun setup."
elif x3d_gaming; then
  step "Installing x3d-mode helper"

  # Root-only setter: accepts exactly "cache" or "frequency", nothing else.
  put_file /usr/local/libexec/x3d-mode-set 0755 <<'EOF' || true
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

  # Allow your user to run only that setter, only with those two values, without a password.
  # A cached sudo password does not prove that GameMode can switch unattended.
  SUDOERS_RULE="$(id -un) ALL=(root) NOPASSWD: /usr/local/libexec/x3d-mode-set cache, /usr/local/libexec/x3d-mode-set frequency"
  if printf '%s\n' "$SUDOERS_RULE" | sudo cmp -s - /etc/sudoers.d/x3d-mode; then
    skip "x3d-mode sudo rule"
  else
    if printf '%s\n' "$SUDOERS_RULE" | sudo visudo -cf - >/dev/null; then
      printf '%s\n' "$SUDOERS_RULE" | sudo install -m 0440 -o root -g root /dev/stdin /etc/sudoers.d/x3d-mode
    else
      echo "X3D sudo rule failed validation. GameMode hooks were not installed." >&2
      exit 1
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
  GM_INI="$HOME/.config/gamemode.ini"
  mkdir -p "$HOME/.config"
  if [[ ! -f "$GM_INI" ]]; then
    cat > "$GM_INI" <<'EOF'
[custom]
start=/usr/local/bin/x3d-mode game
end=/usr/local/bin/x3d-mode dev
script_timeout=10
EOF
  elif ! x3d_hooks; then
    echo "NOTE: $GM_INI exists. Check both lines under [custom]:"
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
  elif ! x3d_no_pinning; then
    note "Check pin_cores=no and park_cores=no under [cpu] in $GM_INI."
  fi
fi

# Make sure ~/.local/bin is on PATH for claude
if $DEV && ! grep -q '.local/bin' "$HOME/.bashrc" 2>/dev/null; then
  echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.bashrc"
fi

# Report -------------------------------------------------------------------
step "Final state"
report
write_guide

step "Done"
echo " Instructions: $GUIDE_FILE"
echo " Check again anytime: bash $SCRIPT_PATH --check"
if $MOK_PENDING; then
  echo " Next: reboot. At the blue MOK screen: Enroll MOK > Continue > Yes > enter your password."
elif (( N_REBOOT > 0 )); then
  echo " Next: reboot to finish the items marked REBOOT above."
fi
if (( N_MISSING > 0 )) || $MANUAL; then
  echo " Setup incomplete. Check the report and any manual steps above." >&2
  exit 1
fi
