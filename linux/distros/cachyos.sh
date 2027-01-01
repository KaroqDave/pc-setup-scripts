# shellcheck shell=bash
# CachyOS (Arch-based) backend sourced by linux-setup.sh after lib/common.sh.

distro_title() { echo CACHYOS; }
pkg_ok()    { pacman -T "$@" >/dev/null 2>&1; }
pkg_avail() { pacman -Si "$1" >/dev/null 2>&1 || pacman -Sp --noconfirm "$1" </dev/null >/dev/null 2>&1; }
pkg_ver()   { pacman -Q "$1" 2>/dev/null | awk '{print $2}' | sed 's/^[0-9]*://; s/-[^-]*$//' || true; }

# Installs only the packages that are missing. A name that no repo has (renamed,
# or dropped from CachyOS) is reported and skipped instead of stopping the run;
# --check then still shows the thing as MISSING.
need_pkgs() {
  local missing=() install=() p result rc=0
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
      mark_manual
    fi
  done
  if (( ${#install[@]} > 0 )); then
    sudo pacman -S --needed --noconfirm "${install[@]}"
  fi
}

distro_try_repo_pkg() {
  if pkg_avail "$1"; then
    need_pkgs "$1"
    return 0
  fi
  return 1
}

app_ok() {
  local fp="$1" p; shift
  for p in "$@"; do pkg_ok "$p" && return 0; done
  have flatpak && flatpak info "$fp" >/dev/null 2>&1
}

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

AUR_HELPER=""
for _helper in paru yay; do
  if have "$_helper"; then AUR_HELPER="$_helper"; break; fi
done
unset _helper

aur_install() (
  local cache
  cache="$(mktemp -d "$(dirname "$SCRIPT_PATH")/.aur-XXXXXXXX")" || return 1
  trap 'rm -rf -- "$cache"' EXIT
  export XDG_CACHE_HOME="$cache"
  "$AUR_HELPER" -S --needed "$1"
)

need_aur() {
  local label="$1" cmd="$2" repo_pkg="$3" aur_pkg="$4"
  if have "$cmd"; then
    skip "$label"
  elif pkg_avail "$repo_pkg"; then
    sudo pacman -S --needed --noconfirm "$repo_pkg"
  else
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

distro_has_legacy_nvidia_pkg() {
  pacman -Qq 2>/dev/null | grep -E '^nvidia-[0-9]+xx(-|$)' >/dev/null
}

distro_init_gpu() {
  ROCM_PACKAGES=()
  case $GPU in
    nvidia)
      GPU_LABEL="NVIDIA (${NVIDIA_PCI[*]})"
      STEAM_GPU=(lib32-nvidia-utils)
      ;;
    amd)
      GPU_LABEL="AMD"
      if [[ -n $RADEON_PCI ]]; then GPU_LABEL="AMD Navi 48 ($RADEON_PCI)"; fi
      STEAM_GPU=(lib32-mesa lib32-vulkan-radeon)
      ROCM_PACKAGES=(rocm-hip-runtime rocm-opencl-runtime rocminfo)
      ;;
    intel)
      GPU_LABEL="Intel"
      STEAM_GPU=(lib32-mesa lib32-vulkan-intel)
      ;;
    *)
      GPU_LABEL="no NVIDIA, AMD or Intel graphics found"
      STEAM_GPU=(vulkan-swrast lib32-mesa lib32-vulkan-swrast)
      ;;
  esac
}

# Kernels and NVIDIA modules -----------------------------------------------
kernels() {
  local f
  for f in /usr/lib/modules/*/pkgbase; do
    [[ -e $f ]] && printf '%s %s\n' "$(<"$f")" "$(basename "$(dirname "$f")")"
  done
  return 0
}
kernel_names()      { kernels | awk '{print $1}' | paste -sd, - | sed 's/,/, /g'; }
running_kernel_ok() { [[ -e "/usr/lib/modules/$(uname -r)/pkgbase" ]]; }
running_kernel()    { cat "/usr/lib/modules/$(uname -r)/pkgbase" 2>/dev/null || echo "removed by an update"; }

nv_ver()               { pkg_ver nvidia-utils; }
nv_installed_version() { nv_ver; }

nv_mod_for() {
  local required actual
  required="$(nv_ver)" && [[ -n $required ]] || return 1
  actual="$(modinfo -k "$1" -F version nvidia 2>/dev/null)" || return 1
  [[ $actual == "$required" ]]
}
nv_mod_open() { [[ "$(modinfo -k "$1" -F license nvidia 2>/dev/null)" == *MIT* ]]; }
nv_mod_owner() {
  local f
  f="$(modinfo -k "$1" -n nvidia 2>/dev/null || true)"
  if [[ -n $f ]]; then pacman -Qqo "$f" 2>/dev/null || true; fi
}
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
nv_flavour() {
  case "$(modinfo -F license nvidia 2>/dev/null)" in
    *MIT*) echo "open kernel module" ;;
    "")    echo "no kernel module yet" ;;
    *)     echo "proprietary kernel module" ;;
  esac
}

repo_level() {
  if   grep -q '^\[cachyos-znver4\]' /etc/pacman.conf 2>/dev/null; then echo "built for Zen 4/5 (cachyos-znver4)"
  elif grep -q '^\[cachyos-v4\]' /etc/pacman.conf 2>/dev/null;     then echo "built for x86-64-v4 (cachyos-v4)"
  elif grep -q '^\[cachyos-v3\]' /etc/pacman.conf 2>/dev/null;     then echo "built for x86-64-v3 (cachyos-v3)"
  else echo "generic x86-64 builds"; fi
}
secure_boot_on() { efi_secure_boot_on; }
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

needs_flatpak_gl() {
  [[ $GPU == nvidia ]] && ! $ONLY_DRIVERS || return 1
  if $FLATPAK; then return 0; fi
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

distro_flatpak_desktop_ok() { return 0; }
distro_flatpak_desktop_integration() { :; }
distro_report_flatpak_extra() { :; }

# CachyOS EAC v2 (read-only check) -----------------------------------------
eac_check() {
  reset_counts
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

distro_handle_eac() {
  eac_check
}

# CachyOS report hooks -----------------------------------------------------
distro_report_header() {
  printf ' %s, kernel %s (%s)\n' "$OS_NAME" "$(uname -r)" "$(running_kernel)"
  printf ' CPU: %s\n Graphics set up for: %s\n' "$(cpu_name)" "$GPU_LABEL"
}

distro_report_apps_prereqs() { :; }

distro_report_base_and_gpu() {
  local base ver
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
}

distro_report_rocm() {
  item "ROCm runtime (HIP, OpenCL)" pkg_ok "${ROCM_PACKAGES[@]}"
}

distro_report_codecs() {
  item "ffmpeg" pkg_ok ffmpeg
  item "GStreamer plugins" pkg_ok gst-libav gst-plugins-good gst-plugins-bad gst-plugins-ugly
}

distro_report_dev_and_browsers() {
  if $CORE; then
    item "Compiler toolchain" pkg_ok base-devel clang cmake ninja
    item "GitHub CLI" have gh
  fi
  if $PYTHON; then
    item "Python with uv" have uv
    item "Python + pip" pkg_ok python python-pip
  fi
  if $NODE; then item "Node.js and npm" pkg_ok nodejs npm; fi
  if $RUST; then
    item "Rust (rustup) default toolchain, Cargo, analyzer, Clippy and rustfmt" rust_components check
  fi
  if $CONTAINERS; then item "Distrobox with rootless Podman" distrobox_ok; fi
  if app_selected vscode; then item "VS Code" have code; fi
  if app_selected cursor; then item "Cursor" have cursor; fi
  if app_selected claude; then item "Claude Code" have claude; fi
  if app_selected opencode; then item "OpenCode" have opencode; fi
  if app_selected codex; then item "Codex CLI" have codex; fi
  if app_selected firefox; then item "Firefox" pkg_ok firefox; fi
  if app_selected chromium; then item "Chromium" pkg_ok chromium; fi
}

distro_report_gaming() {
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
}

distro_report_storage_extra() {
  row INFO "zram swap: $(zram_info)"
}

distro_report_snapshots() {
  group "Snapshots"
  if root_btrfs; then
    item "snapper root config" test -e /etc/snapper/configs/root
    item "Snapshot before and after each pacman run (snap-pac)" pkg_ok snap-pac
    item "Btrfs Assistant" pkg_ok btrfs-assistant
  else
    row INFO "The system isn't on Btrfs, so there are no snapshots"
  fi
}

distro_report_optional_apps() {
  if $SUNSHINE; then item "Sunshine game streaming" have sunshine
  else extra "Sunshine game streaming" "add with --sunshine" have sunshine; fi
  if $SUNSHINE; then check_sunshine; fi
  if [[ -n $LAN ]]; then check_lan; fi
  if $LACT; then
    item "LACT GPU control" have lact
    item "LACT service running" systemctl -q is-active lactd 2>/dev/null
  else
    extra "LACT GPU control" "add with --lact" have lact
  fi
}

# CachyOS guide hooks ------------------------------------------------------
distro_protontricks_cmd() {
  if ! pkg_ok protontricks && have flatpak && flatpak info com.github.Matoking.protontricks >/dev/null 2>&1; then
    echo "flatpak run com.github.Matoking.protontricks --gui"
  else
    echo "protontricks --gui"
  fi
}

distro_guide_recorder_note() { :; }

distro_guide_snapshots() {
  cat <<'EOF'
With --snapshots on Btrfs, Snapper takes root snapshots before and after
pacman transactions. Remove snap-pac to stop these hooks if you added it here.
If Snapper is installed, setup takes a root snapshot before the upgrade.
Without it, setup asks before an uncovered full upgrade. Answer N to stop.
Snapper and snap-pac are then installed after the full upgrade.
EOF
}

distro_guide_drivers() {
  cat <<'EOF'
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
    nvidia)
      cat <<'EOF'

NVIDIA: the kernel module is either prebuilt for each CachyOS kernel
(linux-cachyos-nvidia-open and the like) or built by DKMS during the update.
Before rebooting after a kernel or driver update, run the --check command from
the top of this file: "Matching module for every kernel" must say OK.

After reboot, run bash linux-setup.sh --health. Check PCI binding, the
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
For local AI, run rocminfo after installing ROCm. Look for a GPU agent.
EOF
      ;;
    *) cat <<'EOF'

The graphics driver is part of the kernel and of Mesa, so it updates with the
rest of the system and nothing is rebuilt.
EOF
      ;;
  esac
}

distro_guide_eac() {
  cat <<'EOF'
CachyOS provides a dedicated signed kernel and a separate boot entry.
  bash linux-setup.sh --check --eac
This basic check changes nothing. Follow the distribution instructions at
https://wiki.cachyos.org/configuration/easy_anti_cheat/
Read the firmware notes for ASUS and Gigabyte. Update CachyOS first.
The distro tool sudo eac-setup can enroll keys and create a boot entry.
Setup never runs it automatically. After booting the CachyOS EAC entry,
run sudo eac-status for a full check. See Epic's Flatpak section if needed.
EOF
}

distro_guide_undo() {
  cat <<'EOF'
Rootless Podman needs unused ranges for your account in /etc/subuid and
/etc/subgid. Ask the administrator to allocate them if the check fails.
Setup does not change ID ranges or migrate running containers.
EOF
}

distro_guide_dev() {
  cat <<'EOF'
VS Code and Cursor come from CachyOS's repos when they have them, otherwise
from the AUR (built by paru). Run paru to update AUR packages with the system.
The script gives each AUR install a temporary cache next to the script and
removes it on exit.

Python: pip refuses to install into the system Python (Arch protects it). Use
uv instead:
  uv venv && source .venv/bin/activate     a virtual env for a project
  uv tool install <tool>                   a Python command-line tool

EOF
}

# CachyOS preflight, inventory and installation ----------------------------
distro_preflight() {
  if ! timeout 8 getent ahosts mirror.cachyos.org >/dev/null 2>&1; then
    note "Could not resolve mirror.cachyos.org. Check your connection or local mirror."
  fi
  if [[ -e /var/lib/pacman/db.lck ]]; then
    echo "pacman is locked. Wait for the active package transaction to finish." >&2
    return 1
  fi
}

package_inventory() {
  pacman -Q
}

distro_pre_apply() {
  echo "Asking for your sudo password once, for the steps that need it."
  sudo -v
}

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

distro_snapshots_and_update() {
  local answer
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

  if $UPDATE; then
    step "Updating the system"
    sudo pacman -Syu
  fi

  if $SNAPSHOTS && root_btrfs; then
    step "Setting up system snapshots"
    need_pkgs snapper btrfs-assistant
    configure_snapper
    need_pkgs snap-pac
    systemctl -q is-enabled snapper-cleanup.timer || sudo systemctl enable --now snapper-cleanup.timer
  fi
}

install_cachyos_nvidia_driver() {
  local k ver owner base nv_dkms nv_pkg
  local -a kernels_list=() nv_prebuilt=()
  step "Checking the NVIDIA driver"
  need_pkgs nvidia-utils opencl-nvidia libva-nvidia-driver nvtop vulkan-tools
  mapfile -t kernels_list < <(kernels)
  (( ${#kernels_list[@]} )) || die "No installed kernel found. Check /usr/lib/modules before rebooting."
  nv_dkms="$(pacman -Qq 2>/dev/null | grep -E '^nvidia.*-dkms$' | head -n1 || true)"
  NV_FL=-open
  for k in "${kernels_list[@]}"; do
    [[ ${k% *} != linux-cachyos-eac ]] || continue
    ver="${k#* }"
    modinfo -k "$ver" -F version nvidia >/dev/null 2>&1 || continue
    owner="$(nv_mod_owner "$ver")"
    if [[ -n $owner ]]; then nv_prebuilt+=("$owner"); fi
    if ! nv_mod_open "$ver"; then NV_FL=""; fi
  done
  if [[ -n $nv_dkms && $nv_dkms != *-open-* ]]; then NV_FL=""; fi
  for k in "${kernels_list[@]}"; do
    base="${k% *}" ver="${k#* }"
    if nv_mod_for "$ver"; then
      skip "NVIDIA module for $base"
    elif [[ $base == linux-cachyos-eac ]]; then
      note "Use CachyOS eac-setup for signed EAC modules. Skipping DKMS."
    elif [[ -n $nv_dkms ]]; then
      if pkg_ok "$base-headers"; then
        sudo dkms autoinstall -k "$ver" || note "DKMS couldn't build the NVIDIA module for $base."
      else
        need_pkgs "$base-headers"
      fi
    elif nv_pkg="$(nv_prebuilt_pkg "$base")"; then
      need_pkgs "$nv_pkg"
      nv_prebuilt+=("$nv_pkg")
    elif (( ${#nv_prebuilt[@]} > 0 )); then
      note "$base has no prebuilt NVIDIA module. Either boot only the other kernels, or"
      note "replace the prebuilt modules (${nv_prebuilt[*]}) with nvidia$NV_FL-dkms and the kernels' headers."
    else
      need_pkgs "nvidia$NV_FL-dkms" "$base-headers"
      nv_dkms="nvidia$NV_FL-dkms"
    fi
  done
  if nv_mod_all; then
    echo "    NVIDIA module $(nv_ver) present for: $(kernel_names)"
  else
    echo "WARNING: a kernel has a missing or mismatched NVIDIA module. Don't boot it until --check says OK."
    echo "         Cards older than RTX 20 / GTX 16 need the legacy driver: sudo chwd -a"
  fi
}

distro_install_repos_and_gpu() {
  if $ONLY_APPS; then return 0; fi

  if amd_cpu; then
    if ! pkg_ok amd-ucode; then
      need_pkgs amd-ucode
      if pkg_ok amd-ucode; then note "Reboot to load the AMD CPU microcode."; fi
    else
      skip "AMD CPU microcode"
    fi
  fi

  case $GPU in
    nvidia)
      install_cachyos_nvidia_driver
      ;;
    amd)
      step "Checking Radeon firmware, Mesa and RADV"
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
}

distro_install_codecs() {
  step "Checking codecs and video acceleration tools"
  need_pkgs ffmpeg gst-libav gst-plugins-good gst-plugins-bad gst-plugins-ugly libva-utils
}

distro_install_dev_and_browsers() {
  if app_selected firefox; then need_pkgs firefox; fi
  if app_selected chromium; then need_pkgs chromium; fi
  if $PYTHON; then need_pkgs python python-pip uv; fi
  if $NODE; then need_pkgs nodejs npm; fi
  if $CORE; then
    step "Installing dev tools"
    need_pkgs \
      base-devel git git-lfs clang cmake ninja gdb \
      github-cli \
      jq ripgrep fd htop btop fastfetch curl wget unzip \
      compsize lm_sensors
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
  if app_selected vscode || app_selected cursor; then
    need_pkgs base-devel git
    if app_selected vscode; then need_aur "VS Code" code visual-studio-code-bin visual-studio-code-bin; fi
    if app_selected cursor; then need_aur "Cursor" cursor cursor-bin cursor-bin; fi
  fi
}

distro_install_gaming() {
  if $STEAM; then
    step "Installing Steam and graphics libraries"
    need_pkgs "${STEAM_GPU[@]}"
    need_pkgs steam
  fi
  if $GAMING; then
    step "Installing gaming tools"
    need_pkgs cachyos-gaming-meta
    need_pkgs proton-cachyos gamemode lib32-gamemode mangohud lib32-mangohud \
      gamescope goverlay lutris lsof
  fi
  if $HEROIC; then
    need_app "Heroic" com.heroicgameslauncher.hgl heroic-games-launcher heroic-games-launcher-bin
    install_heroic_mangohud_layer
  fi
  if $GAMING; then
    need_app "ProtonUp-Qt" net.davidotek.pupgui2 protonup-qt
    need_app "Protontricks" com.github.Matoking.protontricks protontricks
    need_app "GPU Screen Recorder" com.dec05eba.gpu_screen_recorder gpu-screen-recorder-ui gpu-screen-recorder-gtk
    install_gamemode_group_and_dlss
  fi
}

distro_install_optional_apps() {
  if $SUNSHINE; then
    step "Installing Sunshine"
    need_aur "Sunshine" sunshine sunshine sunshine-bin
    if have sunshine; then
      note "For KMS capture, check Sunshine's setup instructions."
      enable_sunshine
    fi
  fi

  if $LACT; then
    step "Installing LACT"
    need_aur "LACT" lact lact lact
    if have lact; then
      if systemctl -q is-enabled lactd 2>/dev/null && systemctl -q is-active lactd 2>/dev/null; then
        skip "LACT service"
      else
        sudo systemctl enable --now lactd
      fi
    fi
  fi
}
