# shellcheck shell=bash
# Ubuntu and Kubuntu (24.04 LTS, 26.04 LTS, 26.10+) backend sourced after lib/common.sh.

APT_REFRESHED=false
distro_title() { echo UBUNTU; }

pkg_ok() {
  local p
  for p in "$@"; do
    [[ "$(dpkg-query -W -f='${db:Status-Status}' "$p" 2>/dev/null || true)" == installed ]] || return 1
  done
}

pkg_avail() {
  local candidate
  candidate="$(LC_ALL=C apt-cache policy "$1" 2>/dev/null | awk '/Candidate:/ {print $2; exit}')"
  [[ -n $candidate && $candidate != '(none)' ]]
}

pkg_ver() {
  dpkg-query -W -f='${db:Status-Status} ${Version}\n' "$1" 2>/dev/null |
    awk '$1 == "installed" { sub(/^[0-9]+:/, "", $2); sub(/-.*/, "", $2); print $2; exit }'
}

# Detect Canonical's transitional Snap stub .deb packages (such as firefox and
# chromium-browser in Ubuntu main/universe) so setup does not silently install
# or accept a Snap wrapper as a native package.
is_snap_stub() {
  LC_ALL=C apt-cache show "$1" 2>/dev/null |
    grep -qiE '^Depends:.*snapd|transitional.*snap|installs the .* snap'
}

installed_is_snap_stub() {
  pkg_ok "$1" || return 1
  LC_ALL=C dpkg-query -W -f='${Depends}\n${Description}\n' "$1" 2>/dev/null |
    grep -qiE '(^|[ ,])snapd([ ,(]|$)|transitional.*snap|installs the .* snap'
}

ensure_apt_lists() {
  if $APT_REFRESHED; then return 0; fi
  if ! compgen -G '/var/lib/apt/lists/*Release*' >/dev/null; then
    sudo apt-get update
  fi
  APT_REFRESHED=true
}

need_pkgs() {
  local missing=() install=() p
  for p in "$@"; do
    pkg_ok "$p" || missing+=("$p")
  done
  if (( ${#missing[@]} == 0 )); then
    skip "packages ($*)"
    return 0
  fi
  ensure_apt_lists
  for p in "${missing[@]}"; do
    if pkg_avail "$p"; then
      install+=("$p")
    else
      note "$p isn't in the configured Ubuntu repos, skipped"
      mark_manual
    fi
  done
  if (( ${#install[@]} > 0 )); then
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${install[@]}"
  fi
}

distro_try_repo_pkg() { return 1; }

app_ok() {
  local fp="$1" p; shift
  for p in "$@"; do
    if pkg_ok "$p" && ! installed_is_snap_stub "$p"; then return 0; fi
  done
  have flatpak && flatpak info "$fp" >/dev/null 2>&1
}

need_app() {
  local label="$1" fp="$2" p; shift 2
  if app_ok "$fp" "$@"; then
    skip "$label"
    return 0
  fi
  if ! $FLATPAK; then
    ensure_apt_lists
    for p in "$@"; do
      if pkg_avail "$p" && ! is_snap_stub "$p"; then
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$p"
        return 0
      fi
    done
  fi
  flathub_ready
  flatpak install --user -y flathub "$fp" || note "$label didn't install from Flathub either."
}

browser_ok() {
  local native="$1" fp="$2"
  if $FLATPAK; then
    if have flatpak && flatpak info "$fp" >/dev/null 2>&1; then return 0; fi
    pkg_ok "$native" && ! installed_is_snap_stub "$native"
  else
    if pkg_ok "$native" && ! installed_is_snap_stub "$native"; then return 0; fi
    have flatpak && flatpak info "$fp" >/dev/null 2>&1
  fi
}

steam_ok() {
  pkg_ok steam-installer || pkg_ok steam-launcher || pkg_ok steam
}

lutris_ok() {
  app_ok net.lutris.Lutris lutris
}

protonplus_ok() {
  have protonplus || { have flatpak && flatpak info com.vysp3r.ProtonPlus >/dev/null 2>&1; }
}

ubuntu_i386_enabled() {
  dpkg --print-foreign-architectures 2>/dev/null | grep -qx i386
}

ubuntu_component_enabled() {
  LC_ALL=C apt-cache policy 2>/dev/null |
    grep -Eq "/$1[[:space:]]|c=$1([,[:space:]]|$)" ||
    grep -RqsE "^(deb(-src)?[[:space:]].*[[:space:]]$1([[:space:]]|$)|Components:[[:space:]].*\\b$1\\b)" \
      /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null
}

distro_has_legacy_nvidia_pkg() {
  dpkg-query -W -f='${Package} ${db:Status-Status}\n' 2>/dev/null |
    grep -E '^nvidia-(driver|headless|dkms)-(390|470)(-|[[:space:]])' |
    grep -q ' installed$'
}

ubuntu_nvidia_branch() {
  dpkg-query -W -f='${db:Status-Status} ${Package}\n' 'libnvidia-gl-*' 2>/dev/null |
    awk '$1 == "installed" && $2 ~ /^libnvidia-gl-[0-9]+/ {
      sub(/^libnvidia-gl-/, "", $2); sub(/:.*/, "", $2); print $2; exit
    }'
}

nv_installed_version() {
  dpkg-query -W -f='${db:Status-Status} ${Version}\n' 'libnvidia-gl-*' 'nvidia-utils-*' 2>/dev/null |
    awk '$1 == "installed" { sub(/^[0-9]+:/, "", $2); sub(/-.*/, "", $2); print $2; exit }'
}

distro_init_gpu() {
  local branch
  ROCM_PACKAGES=()
  case $GPU in
    nvidia)
      GPU_LABEL="NVIDIA (${NVIDIA_PCI[*]})"
      branch="$(ubuntu_nvidia_branch)"
      if [[ -n $branch ]]; then
        STEAM_GPU=("libnvidia-gl-${branch}:i386")
      else
        STEAM_GPU=("libnvidia-gl-i386-unconfigured")
      fi
      ;;
    amd)
      GPU_LABEL="AMD"
      if [[ -n $RADEON_PCI ]]; then GPU_LABEL="AMD Navi 48 ($RADEON_PCI)"; fi
      STEAM_GPU=(libgl1-mesa-dri:i386 mesa-vulkan-drivers:i386)
      ROCM_PACKAGES=(rocminfo libamdhip64-dev)
      ;;
    intel)
      GPU_LABEL="Intel"
      STEAM_GPU=(libgl1-mesa-dri:i386 mesa-vulkan-drivers:i386)
      ;;
    *)
      GPU_LABEL="no NVIDIA, AMD or Intel graphics found"
      STEAM_GPU=(libgl1-mesa-dri:i386 mesa-vulkan-drivers:i386)
      ;;
  esac
}

mesa_version() { pkg_ver libgl1-mesa-dri; }

secure_boot_on() {
  if have mokutil; then
    [[ "$(LC_ALL=C mokutil --sb-state 2>/dev/null)" == *"SecureBoot enabled"* ]]
  else
    efi_secure_boot_on
  fi
}

ubuntu_nvidia_compute_ok() {
  local branch
  branch="$(ubuntu_nvidia_branch)"
  [[ -n $branch ]] && pkg_ok "libnvidia-compute-$branch"
}

newest_kernel() {
  local k ver list="" boot_list=""
  for k in /usr/lib/modules/*/kernel /lib/modules/*/kernel; do
    [[ -d $k ]] || continue
    ver="${k%/kernel}"
    ver="${ver##*/}"
    list+="$ver"$'\n'
    if [[ -e /boot/vmlinuz-$ver ]]; then boot_list+="$ver"$'\n'; fi
  done
  if [[ -n $boot_list ]]; then
    printf '%s' "$boot_list" | sort -Vu | tail -1
  elif [[ -n $list ]]; then
    printf '%s' "$list" | sort -Vu | tail -1
  else
    uname -r
  fi
}

on_newest_kernel() {
  [[ "$(uname -r)" == "$(newest_kernel)" && ! -f /var/run/reboot-required ]]
}

kmod_for_newest() {
  local required actual kernel
  required="$(nv_installed_version)" && [[ -n $required ]] || return 1
  kernel="$(newest_kernel)" && [[ -n $kernel ]] || return 1
  actual="$(modinfo -k "$kernel" -F version nvidia 2>/dev/null)" || return 1
  [[ $actual == "$required" ]]
}

kmod_is_open() { [[ "$(modinfo -F license nvidia 2>/dev/null)" == *MIT* ]]; }

needs_flatpak_gl() {
  [[ $GPU == nvidia ]] && ! $ONLY_DRIVERS && { $FLATPAK || $PROTONPLUS || app_selected discord; }
}

# Software center integration for --flatpak on Ubuntu and Kubuntu ----------
ubuntu_flatpak_gui_pkgs() {
  if pkg_ok plasma-discover && pkg_avail plasma-discover-backend-flatpak; then
    echo plasma-discover-backend-flatpak
  fi
  if pkg_ok gnome-software && pkg_avail gnome-software-plugin-flatpak; then
    echo gnome-software-plugin-flatpak
  fi
}

distro_flatpak_desktop_ok() {
  local p
  while IFS= read -r p; do
    [[ -n $p ]] || continue
    pkg_ok "$p" || return 1
  done < <(ubuntu_flatpak_gui_pkgs)
}

distro_flatpak_desktop_integration() {
  local -a pkgs=()
  if { pkg_ok plasma-discover && ! pkg_ok plasma-discover-backend-flatpak; } ||
     { pkg_ok gnome-software && ! pkg_ok gnome-software-plugin-flatpak; }; then
    ensure_apt_lists
    mapfile -t pkgs < <(ubuntu_flatpak_gui_pkgs)
    if (( ${#pkgs[@]} )); then need_pkgs "${pkgs[@]}"; fi
  fi
}

distro_report_flatpak_extra() {
  if pkg_ok plasma-discover && pkg_avail plasma-discover-backend-flatpak; then
    item "KDE Discover Flatpak backend" pkg_ok plasma-discover-backend-flatpak
  fi
  if pkg_ok gnome-software && pkg_avail gnome-software-plugin-flatpak; then
    item "GNOME Software Flatpak plugin" pkg_ok gnome-software-plugin-flatpak
  fi
}

# Ubuntu EAC v2 (read-only prerequisite check) -----------------------------
eac_check() {
  local taint
  reset_counts
  group "Easy Anti-Cheat Linux v2 (current boot)"
  item "Secure Boot enabled" secure_boot_on
  item "TPM 2.0 (AMD fTPM or Intel PTT)" grep -qx 2 /sys/class/tpm/tpm0/tpm_version_major
  item "IOMMU (AMD-Vi or VT-d)" compgen -G '/sys/class/iommu/*'
  taint="$(cat /proc/sys/kernel/tainted 2>/dev/null || true)"
  if [[ $taint =~ ^[0-9]+$ ]] && (( (taint & 8192) == 0 )); then
    pass "No unsigned module taint"
  else
    absent "Cannot rule out unsigned modules. Check drivers before lockdown."
  fi
  if [[ -r /sys/kernel/security/lsm ]]; then
    item "BPF LSM active" grep -qw bpf /sys/kernel/security/lsm
  else
    row INFO "BPF LSM unavailable to this user. Check sudo cat /sys/kernel/security/lsm"
  fi
  note "Setup does not edit Ubuntu GRUB boot arguments automatically."
  note "Follow https://www.easy.ac/support/articles#linux-setup for current requirements."
  (( N_MISSING == 0 ))
}

distro_handle_eac() {
  eac_check
}

# Ubuntu report hooks ------------------------------------------------------
distro_report_header() {
  printf ' %s, kernel %s\n' "$OS_NAME" "$(uname -r)"
  printf ' CPU: %s, graphics set up for: %s\n' "$(cpu_name)" "$GPU_LABEL"
}

distro_report_apps_prereqs() {
  if $ONLY_APPS && $GAMING_DEPS; then
    item "32-bit (i386) architecture for gaming" ubuntu_i386_enabled
  fi
}

distro_report_base_and_gpu() {
  group "Base system"
  if amd_cpu; then
    item "AMD CPU microcode package" pkg_ok amd64-microcode
  fi
  if $GAMING_DEPS; then
    item "32-bit (i386) architecture enabled" ubuntu_i386_enabled
  fi
  if on_newest_kernel; then pass "Running the newest installed kernel"
  else wait_reboot "Reboot required for kernel or system updates ($(newest_kernel))"; fi
  if secure_boot_on; then row INFO "Secure Boot: on"; else row INFO "Secure Boot: off"; fi

  case $GPU in
    nvidia)
      group "NVIDIA ($(nv_installed_version))"
      nvidia_runtime
      if kmod_is_open; then row INFO "Open NVIDIA kernel module on disk"
      else row INFO "NVIDIA module proprietary or unavailable"; fi
      item "Matching module for the newest kernel" kmod_for_newest
      item "CUDA and OpenCL runtime" ubuntu_nvidia_compute_ok
      item "Vulkan diagnostic tools" pkg_ok vulkan-tools
      if $CODECS; then item "Video acceleration (VA-API)" pkg_ok nvidia-vaapi-driver; fi
      ;;
    amd)
      group "AMD graphics (Mesa $(mesa_version))"
      if [[ -n $RADEON_PCI ]]; then
        item "Navi 48 bound to amdgpu" test -d "/sys/bus/pci/drivers/amdgpu/$RADEON_PCI"
      else
        item "amdgpu kernel driver loaded" test -d /sys/module/amdgpu
      fi
      item "System firmware" pkg_ok linux-firmware
      item "Mesa OpenGL" pkg_ok libgl1-mesa-dri
      item "Vulkan diagnostic tools" pkg_ok vulkan-tools
      item "Vulkan driver (RADV)" pkg_ok mesa-vulkan-drivers
      if $CODECS; then item "Video acceleration (VA-API)" pkg_ok mesa-va-drivers; fi
      ;;
    intel)
      group "Intel graphics (Mesa $(mesa_version))"
      item "Vulkan driver (ANV)" pkg_ok mesa-vulkan-drivers
      item "Vulkan diagnostic tools" pkg_ok vulkan-tools
      ;;
    *)
      group "Graphics"
      row INFO "No NVIDIA, AMD or Intel card found: Ubuntu's Mesa driver is used as it is"
      ;;
  esac
}

distro_report_rocm() {
  item "ROCm runtime (HIP, rocminfo)" pkg_ok "${ROCM_PACKAGES[@]}"
}

distro_report_codecs() {
  item "ffmpeg" pkg_ok ffmpeg
  item "GStreamer plugins" pkg_ok gstreamer1.0-libav gstreamer1.0-plugins-good \
    gstreamer1.0-plugins-bad gstreamer1.0-plugins-ugly
}

distro_report_gaming() {
  if $GAMING_DEPS; then
    group "Gaming"
    item "32-bit graphics libraries for gaming" pkg_ok "${STEAM_GPU[@]}"
    if $STEAM; then item "Steam" steam_ok; fi
    if $LUTRIS; then item "Lutris" lutris_ok; fi
    if $PROTONPLUS; then item "ProtonPlus" protonplus_ok; fi
  fi
}

distro_report_apps_and_dev() {
  if app_selected firefox || app_selected chromium || app_selected discord || app_selected obs || app_selected vlc; then
    group "Browsers & Apps"
    if app_selected firefox; then item "Firefox" browser_ok firefox org.mozilla.firefox; fi
    if app_selected chromium; then item "Chromium" browser_ok chromium org.chromium.Chromium; fi
    if app_selected discord; then item "Discord" app_ok com.discordapp.Discord discord; fi
    if app_selected obs; then item "OBS Studio" app_ok com.obsproject.Studio obs-studio; fi
    if app_selected vlc; then item "VLC" app_ok org.videolan.VLC vlc; fi
  fi
  if $CORE || $PYTHON || $NODE || $RUST || app_selected vscode || app_selected cursor || app_selected claude || app_selected opencode || app_selected codex; then
    group "Development"
    if $CORE; then item "Compiler toolchain" pkg_ok build-essential clang cmake ninja-build; fi
    if $PYTHON; then item "Python + pip" pkg_ok python3 python3-pip python3-venv python3-dev; fi
    if $NODE; then item "Node.js and npm" pkg_ok nodejs npm; fi
    if $RUST; then
      item "Rust (rustup) default toolchain, Cargo, analyzer, Clippy and rustfmt" rust_components check
    fi
    if app_selected vscode; then item "VS Code" have code; fi
    if app_selected cursor; then item "Cursor" have cursor; fi
    if app_selected claude; then item "Claude Code" have claude; fi
    if app_selected opencode; then item "OpenCode" have opencode; fi
    if app_selected codex; then item "Codex CLI" have codex; fi
  fi
}

# Ubuntu guide hooks -------------------------------------------------------
distro_guide_drivers() {
  cat <<'EOF'
Update packages regularly with:
  sudo apt update && sudo apt full-upgrade
Reboot when /var/run/reboot-required exists or after a kernel or driver update.
EOF
  case $GPU in
    nvidia) cat <<'EOF'

NVIDIA: Ubuntu installs signed kernel modules (or DKMS modules) matching the
selected nvidia-driver branch. Before rebooting after a kernel or driver
update, run the --check command at the top of this file and verify that
"Matching module for the newest kernel" says OK.

After reboot, run bash linux-setup.sh --health to verify PCI binding,
nvidia-smi and DRM modesetting. On a hybrid laptop, use this Steam launch
option for a game that picks integrated graphics:
  __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia %command%

Flatpak apps need a runtime matching the NVIDIA driver. After driver updates:
  flatpak update
EOF
      ;;
    amd) cat <<'EOF'

AMD: amdgpu is in the Ubuntu kernel and RADV is part of Mesa
(mesa-vulkan-drivers). Both update with apt full-upgrade. Check Vulkan with
vulkaninfo --summary and hardware video decode/encode with vainfo.
Use --rocm to install Ubuntu's ROCm HIP runtime and rocminfo.
EOF
      ;;
    *) cat <<'EOF'

The graphics driver is part of the kernel and of Mesa, so it updates with the
rest of the system.
EOF
      ;;
  esac
}

distro_guide_eac() {
  cat <<'EOF'
Run a read-only prerequisite check on Ubuntu/Kubuntu with:
  bash linux-setup.sh --check --eac
Setup does not edit Ubuntu GRUB defaults automatically. Check Secure Boot,
TPM 2.0 and IOMMU in firmware first, and follow Epic's Linux setup article for
current kernel lockdown requirements.
EOF
}

distro_guide_undo() {
  cat <<'EOF'
On Ubuntu/Kubuntu, setup avoids Canonical's Snap browser stubs:
  - With --flatpak, setup installs Flatpak, adds Flathub, installs the KDE
    Discover or GNOME Software Flatpak plugin when applicable, and installs
    selected apps/browsers from Flathub.
  - Without --flatpak, --firefox uses Mozilla's official APT repository:
      /etc/apt/keyrings/packages.mozilla.org.asc
      /etc/apt/sources.list.d/mozilla.sources
      /etc/apt/preferences.d/mozilla-firefox
    Remove those three files to stop using Mozilla's repository.
  - VS Code and Cursor add their official APT repositories when selected:
      /etc/apt/keyrings/microsoft.asc and /etc/apt/sources.list.d/vscode.sources
      /etc/apt/keyrings/anysphere.asc and /etc/apt/sources.list.d/cursor.sources
    Remove the matching pair if you stop using that repository.
  - Gaming enables 32-bit multiarch (i386) for Steam and Wine/Proton.
EOF
}

distro_guide_dev() {
  cat <<'EOF'
Ubuntu/Kubuntu ships Snap by default and leaves Flatpak unconfigured. Adding
--flatpak installs Flatpak, registers Flathub, enables desktop software store
integration (KDE Discover on Kubuntu or GNOME Software on Ubuntu) and prefers
Flathub for browsers so setup does not pull in Snap wrappers.

Python: Ubuntu 24.04+ marks the system Python externally managed (PEP 668).
Create virtual environments with python3 -m venv .venv for project packages.

EOF
}

# Ubuntu preflight, inventory and installation -----------------------------
distro_preflight() {
  if ! timeout 8 getent ahosts archive.ubuntu.com >/dev/null 2>&1; then
    note "Could not resolve archive.ubuntu.com. Check your connection or local mirror."
  fi
  if { have fuser && fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; } ||
     { have pgrep && pgrep -x 'apt|apt-get|dpkg|unattended-upgr' >/dev/null; }; then
    echo "Another package tool is running. Wait for it to finish." >&2
    return 1
  fi
}

package_inventory() {
  dpkg-query -W -f='${db:Status-Status} ${binary:Package} ${Version}\n' |
    awk '$1 == "installed" { print $2, $3 }'
}

distro_pre_apply() { :; }

distro_update_system() {
  if $UPDATE; then
    step "Updating the system"
    sudo apt-get update
    APT_REFRESHED=true
    sudo DEBIAN_FRONTEND=noninteractive apt-get full-upgrade -y
  fi
}

# Install an ASCII-armored PGP repository key over HTTPS into /etc/apt/keyrings.
REPO_KEY_CHANGED=false
install_ubuntu_repo_key() {
  local url="$1" dest="$2" tmp_key
  REPO_KEY_CHANGED=false
  if [[ -f $dest && ! -L $dest ]]; then
    skip "$dest"
    return 0
  fi
  if [[ -e $dest || -L $dest ]]; then
    echo "Unsafe key path: $dest" >&2
    exit 1
  fi
  tmp_key="$(mktemp "$(dirname "$SCRIPT_PATH")/.installer-XXXXXXXX")" || return 1
  if ! curl --connect-timeout 15 --max-time 60 --retry 2 --proto '=https' --proto-redir '=https' \
       -fsSL "$url" -o "$tmp_key"; then
    rm -f -- "$tmp_key"
    return 1
  fi
  if ! grep -q '^-----BEGIN PGP PUBLIC KEY BLOCK-----' "$tmp_key"; then
    rm -f -- "$tmp_key"
    echo "Downloaded key from $url is not an ASCII-armored PGP public key." >&2
    return 1
  fi
  if ! sudo install -D -m 0644 -o root -g root "$tmp_key" "$dest"; then
    rm -f -- "$tmp_key"
    echo "Could not install $dest" >&2
    exit 1
  fi
  rm -f -- "$tmp_key"
  REPO_KEY_CHANGED=true
  return 0
}

install_ubuntu_nvidia_driver() {
  local rec target_kernel branch
  step "Checking the NVIDIA driver"
  if [[ -z "$(nv_installed_version)" ]]; then
    need_pkgs ubuntu-drivers-common
    rec="$(ubuntu-drivers list --gpgpu 2>/dev/null | grep -E '^nvidia-driver-[0-9]+' | sort -V | tail -1 || true)"
    if [[ -z $rec ]]; then
      rec="$(ubuntu-drivers list 2>/dev/null | grep -E '^nvidia-driver-[0-9]+' | sort -V | tail -1 || true)"
    fi
    ensure_apt_lists
    if [[ -n $rec ]]; then
      sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$rec"
    else
      sudo DEBIAN_FRONTEND=noninteractive ubuntu-drivers install || mark_manual
    fi
  else
    skip "NVIDIA driver ($(nv_installed_version))"
  fi
  need_pkgs vulkan-tools

  if ! kmod_for_newest; then
    target_kernel="$(newest_kernel)"
    if [[ -n $target_kernel ]]; then
      need_pkgs "linux-headers-$target_kernel"
      if have dkms; then
        step "Building the NVIDIA kernel module for $target_kernel"
        sudo dkms autoinstall -k "$target_kernel" || note "DKMS could not build the NVIDIA module for $target_kernel."
      fi
    fi
  fi
  if secure_boot_on && [[ -f /var/lib/shim-signed/mok/MOK.der ]] && have mokutil; then
    if ! mokutil --test-key /var/lib/shim-signed/mok/MOK.der >/dev/null 2>&1; then
      note "Secure Boot is ON: if Ubuntu queued a MOK key for DKMS, enroll it at the blue MOK screen on reboot."
    fi
  fi
  branch="$(ubuntu_nvidia_branch)"
  if [[ -n $branch ]]; then
    need_pkgs "libnvidia-compute-$branch"
    STEAM_GPU=("libnvidia-gl-${branch}:i386")
  fi
  if kmod_for_newest; then
    echo "NVIDIA module ready: version $(modinfo -k "$(newest_kernel)" -F version nvidia)"
  else
    echo "WARNING: missing or mismatched NVIDIA module. Verify the newest kernel before reboot."
  fi
}

distro_install_repos_and_gpu() {
  local refreshed_needed=false
  if ! ubuntu_component_enabled universe || ! ubuntu_component_enabled multiverse; then
    step "Enabling Ubuntu universe and multiverse repositories"
    need_pkgs software-properties-common
    if ! ubuntu_component_enabled universe; then
      sudo add-apt-repository -y --no-update universe
      refreshed_needed=true
    fi
    if ! ubuntu_component_enabled multiverse; then
      sudo add-apt-repository -y --no-update multiverse
      refreshed_needed=true
    fi
  else
    skip "Ubuntu universe and multiverse repositories"
  fi

  if $GAMING_DEPS; then
    if ubuntu_i386_enabled; then
      skip "32-bit (i386) architecture"
    else
      step "Enabling 32-bit (i386) architecture for gaming"
      sudo dpkg --add-architecture i386
      refreshed_needed=true
    fi
  fi

  if $refreshed_needed; then
    sudo apt-get update
    APT_REFRESHED=true
  fi

  if $ONLY_APPS; then return 0; fi

  if amd_cpu; then
    if pkg_ok amd64-microcode; then
      skip "AMD CPU microcode"
    else
      need_pkgs amd64-microcode
    fi
  fi

  case $GPU in
    nvidia)
      install_ubuntu_nvidia_driver
      ;;
    amd)
      step "Installing AMD firmware, Mesa and Vulkan"
      need_pkgs linux-firmware libgl1-mesa-dri mesa-vulkan-drivers vulkan-tools
      ;;
    intel)
      step "Installing Intel Mesa and Vulkan"
      need_pkgs libgl1-mesa-dri mesa-vulkan-drivers vulkan-tools
      ;;
    *)
      step "Graphics driver"
      echo "No NVIDIA, AMD or Intel card found, so Ubuntu's Mesa driver stays as it is."
      ;;
  esac
}

distro_install_codecs() {
  step "Installing codecs and video acceleration"
  need_pkgs ffmpeg gstreamer1.0-libav gstreamer1.0-plugins-good \
    gstreamer1.0-plugins-bad gstreamer1.0-plugins-ugly vainfo
  case $GPU in
    nvidia)
      need_pkgs nvidia-vaapi-driver
      ;;
    amd)
      need_pkgs mesa-va-drivers
      if $GAMING_DEPS && ubuntu_i386_enabled && pkg_avail mesa-va-drivers:i386; then
        need_pkgs mesa-va-drivers:i386
      fi
      ;;
    intel)
      if pkg_avail intel-media-va-driver-non-free; then
        need_pkgs intel-media-va-driver-non-free
      else
        need_pkgs intel-media-va-driver
      fi
      ;;
  esac
}

install_ubuntu_firefox_native() {
  local changed=false
  step "Installing Firefox (Mozilla APT repository)"
  need_pkgs curl ca-certificates
  install_ubuntu_repo_key https://packages.mozilla.org/apt/repo-signing-key.gpg \
    /etc/apt/keyrings/packages.mozilla.org.asc
  if $REPO_KEY_CHANGED; then changed=true; fi
  if [[ -e /etc/apt/sources.list.d/mozilla.list ]]; then
    skip "existing Mozilla APT repository file"
  elif put_file /etc/apt/sources.list.d/mozilla.sources <<'EOF'; then
Types: deb
URIs: https://packages.mozilla.org/apt
Suites: mozilla
Components: main
Signed-By: /etc/apt/keyrings/packages.mozilla.org.asc
EOF
    changed=true
  fi
  if put_file /etc/apt/preferences.d/mozilla-firefox <<'EOF'; then changed=true; fi
Package: *
Pin: origin packages.mozilla.org
Pin-Priority: 1000
EOF
  if $changed || ! LC_ALL=C apt-cache policy firefox 2>/dev/null | grep -Fq 'packages.mozilla.org'; then
    sudo apt-get update
    APT_REFRESHED=true
  fi
  ensure_apt_lists
  # --allow-downgrades replaces Ubuntu's 1:1snap1 transitional stub with Mozilla's .deb.
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --allow-downgrades firefox
}

distro_install_gaming() {
  if ! $GAMING_DEPS; then return 0; fi
  step "Installing gaming dependencies and apps"
  if [[ ${STEAM_GPU[0]} == libnvidia-gl-i386-unconfigured ]]; then
    note "Install the NVIDIA driver first so setup can match the 32-bit OpenGL package."
    mark_manual
  else
    need_pkgs "${STEAM_GPU[@]}"
  fi
  if $STEAM; then
    if steam_ok; then skip "Steam"
    else need_pkgs steam-installer; fi
  fi
  if $LUTRIS; then
    need_app "Lutris" net.lutris.Lutris lutris
  fi
  if $PROTONPLUS; then
    if protonplus_ok; then skip "ProtonPlus"
    else need_flatpaks com.vysp3r.ProtonPlus; fi
  fi
}

distro_install_apps_and_dev() {
  local changed
  if app_selected firefox; then
    if browser_ok firefox org.mozilla.firefox; then
      skip "Firefox"
    elif $FLATPAK; then
      step "Installing Firefox (Flathub)"
      need_flatpaks org.mozilla.firefox
    else
      install_ubuntu_firefox_native
    fi
  fi
  if app_selected chromium; then
    if browser_ok chromium org.chromium.Chromium; then
      skip "Chromium"
    elif ! $FLATPAK && pkg_avail chromium && ! is_snap_stub chromium; then
      need_pkgs chromium
    else
      step "Installing Chromium (Flathub)"
      need_flatpaks org.chromium.Chromium
    fi
  fi
  if app_selected discord; then
    if app_ok com.discordapp.Discord discord; then skip "Discord"
    else need_flatpaks com.discordapp.Discord; fi
  fi
  if app_selected obs; then need_app "OBS Studio" com.obsproject.Studio obs-studio; fi
  if app_selected vlc; then need_app "VLC" org.videolan.VLC vlc; fi
  if $PYTHON; then need_pkgs python3 python3-pip python3-venv python3-dev; fi
  if $NODE; then need_pkgs nodejs npm; fi
  if $CORE; then
    step "Installing dev tools"
    need_pkgs build-essential git git-lfs clang cmake ninja-build gh jq ripgrep fd-find curl wget unzip
    git lfs install --skip-repo >/dev/null
  fi
  if $RUST; then
    need_pkgs curl build-essential
    install_rustup_verified
  fi
  if app_selected vscode; then
    step "Installing VS Code"
    if have code || pkg_ok code; then
      skip "VS Code"
    else
      need_pkgs curl ca-certificates
      install_ubuntu_repo_key https://packages.microsoft.com/keys/microsoft.asc \
        /etc/apt/keyrings/microsoft.asc
      changed=$REPO_KEY_CHANGED
      if [[ -e /etc/apt/sources.list.d/vscode.list ]]; then
        skip "existing VS Code repository file"
      elif put_file /etc/apt/sources.list.d/vscode.sources <<'EOF'; then
Types: deb
URIs: https://packages.microsoft.com/repos/code
Suites: stable
Components: main
Architectures: amd64 arm64
Signed-By: /etc/apt/keyrings/microsoft.asc
EOF
        changed=true
      fi
      if $changed || ! pkg_avail code; then sudo apt-get update; APT_REFRESHED=true; fi
      need_pkgs code
    fi
  fi
  if app_selected cursor; then
    step "Installing Cursor"
    if have cursor || pkg_ok cursor; then
      skip "Cursor"
    else
      need_pkgs curl ca-certificates
      if install_ubuntu_repo_key https://downloads.cursor.com/keys/anysphere.asc \
           /etc/apt/keyrings/anysphere.asc; then
        changed=$REPO_KEY_CHANGED
        if [[ -e /etc/apt/sources.list.d/cursor.list ]]; then
          skip "existing Cursor repository file"
        elif put_file /etc/apt/sources.list.d/cursor.sources <<'EOF'; then
Types: deb
URIs: https://downloads.cursor.com/aptrepo
Suites: stable
Components: main
Architectures: amd64 arm64
Signed-By: /etc/apt/keyrings/anysphere.asc
EOF
          changed=true
        fi
        if $changed || ! pkg_avail cursor; then sudo apt-get update; APT_REFRESHED=true; fi
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y cursor \
          || echo "NOTE: Cursor didn't install; get it from https://cursor.com instead."
      else
        echo "NOTE: Cursor repository key unavailable; get Cursor from https://cursor.com instead."
      fi
    fi
  fi
}
