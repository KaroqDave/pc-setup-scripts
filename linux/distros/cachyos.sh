# shellcheck shell=bash
# CachyOS, Arch Linux and EndeavourOS backend sourced by linux-setup.sh after lib/common.sh.

is_cachyos() { [[ $OS_ID == cachyos ]]; }

distro_title() {
  case "$OS_ID" in
    cachyos)     echo CACHYOS ;;
    endeavouros) echo ENDEAVOUROS ;;
    *)           echo ARCH ;;
  esac
}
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

protonplus_ok() {
  have protonplus || pkg_ok protonplus ||
    { have flatpak && flatpak info com.vysp3r.ProtonPlus >/dev/null 2>&1; }
}

antigravity_arch_ok() {
  antigravity_app_ok || pkg_ok antigravity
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
  local label="$1" cmd="$2" repo_pkg="$3" aur_pkg="$4" fp_fallback="${5:-}"
  if have "$cmd"; then
    skip "$label"
  elif pkg_avail "$repo_pkg"; then
    sudo pacman -S --needed --noconfirm "$repo_pkg"
  else
    if [[ -z $AUR_HELPER ]] && pkg_avail paru; then
      need_pkgs paru
      if have paru; then AUR_HELPER=paru; fi
    fi
    case $AUR_HELPER in
      paru|yay) aur_install "$aur_pkg" || note "$label didn't install from the AUR ($aur_pkg)." ;;
      *)
        if [[ -n $fp_fallback ]]; then
          flathub_ready
          flatpak install --user -y flathub "$fp_fallback" || note "$label didn't install from Flathub."
        else
          note "$label needs an AUR helper (install paru or yay on $(distro_title))."
          mark_manual
        fi ;;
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
      STEAM_GPU=(lib32-nvidia-utils lib32-vulkan-icd-loader)
      ;;
    amd)
      if [[ -n $RADEON_PCI ]]; then GPU_LABEL="AMD Radeon ($RADEON_PCI)"
      elif (( ${#AMD_PCI[@]} )); then GPU_LABEL="AMD (${AMD_PCI[*]})"
      else GPU_LABEL="AMD"; fi
      STEAM_GPU=(lib32-mesa lib32-vulkan-radeon lib32-vulkan-icd-loader)
      ROCM_PACKAGES=(rocm-hip-runtime rocm-opencl-runtime rocminfo)
      ;;
    intel)
      if (( ${#INTEL_PCI[@]} )); then GPU_LABEL="Intel (${INTEL_PCI[*]})"; else GPU_LABEL="Intel"; fi
      STEAM_GPU=(lib32-mesa lib32-vulkan-intel lib32-vulkan-icd-loader)
      ;;
    *)
      GPU_LABEL="no NVIDIA, AMD or Intel graphics found"
      STEAM_GPU=(vulkan-swrast lib32-mesa lib32-vulkan-swrast lib32-vulkan-icd-loader)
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
  if ! is_cachyos; then
    if [[ $OS_ID == endeavouros ]]; then echo "EndeavourOS + Arch repositories"
    else echo "Arch Linux repositories"; fi
    return 0
  fi
  if   grep -q '^\[cachyos-znver4\]' /etc/pacman.conf 2>/dev/null; then echo "built for Zen 4/5 (cachyos-znver4)"
  elif grep -q '^\[cachyos-v4\]' /etc/pacman.conf 2>/dev/null;     then echo "built for x86-64-v4 (cachyos-v4)"
  elif grep -q '^\[cachyos-v3\]' /etc/pacman.conf 2>/dev/null;     then echo "built for x86-64-v3 (cachyos-v3)"
  else echo "generic x86-64 builds"; fi
}
arch_multilib_ok() {
  grep -Eq '^[[:space:]]*\[multilib\][[:space:]]*$' /etc/pacman.conf 2>/dev/null || pkg_avail lib32-mesa
}
secure_boot_on() { efi_secure_boot_on; }
bootloader() {
  if pkg_ok limine; then echo limine
  elif pkg_ok grub; then echo grub
  elif [[ -d /boot/loader/entries || -d /efi/loader/entries ]]; then echo systemd-boot
  else echo other; fi
}

needs_flatpak_gl() {
  [[ $GPU == nvidia ]] && ! $ONLY_DRIVERS || return 1
  if $FLATPAK; then return 0; fi
  if ! $ONLY_APPS; then flatpak_apps; return; fi
  if $PROTONPLUS && have flatpak && flatpak info com.vysp3r.ProtonPlus >/dev/null 2>&1; then return 0; fi
  return 1
}

distro_flatpak_desktop_ok() { return 0; }
distro_flatpak_desktop_integration() { :; }
distro_report_flatpak_extra() { :; }

# CachyOS / Arch+CachyOS-repo EAC v2 (linux-cachyos-eac + eac-setup) -------
has_cachyos_eac_repo() {
  is_cachyos || pkg_ok linux-cachyos-eac || pkg_avail linux-cachyos-eac
}

cachyos_eac_nvidia_ok() {
  pkg_ok linux-cachyos-eac-nvidia-open || pkg_ok linux-cachyos-eac-nvidia
}

eac_check() {
  local sb_line
  if [[ -e /var/lib/pacman/db.lck ]]; then
    echo "pacman is locked. Wait for the active package transaction to finish." >&2
    exit 1
  fi
  reset_counts
  if has_cachyos_eac_repo; then
    group "Easy Anti-Cheat Linux v2 ($(distro_title) / CachyOS EAC)"
    item "UEFI boot mode" test -d /sys/firmware/efi
    item "Secure Boot enabled" eac_secure_boot_ok
    item "TPM 2.0" grep -qx 2 /sys/class/tpm/tpm0/tpm_version_major
    item "IOMMU" compgen -G '/sys/class/iommu/*'
    item "CachyOS EAC setup tool (eac-setup)" have eac-setup
    item "CachyOS EAC status tool (eac-status)" have eac-status
    item "Dedicated EAC kernel installed (linux-cachyos-eac)" pkg_ok linux-cachyos-eac
    if [[ $GPU == nvidia ]]; then
      item "Prebuilt NVIDIA module for EAC kernel" cachyos_eac_nvidia_ok
    fi
    item "Booted into CachyOS EAC" grep -qx linux-cachyos-eac "/usr/lib/modules/$(uname -r)/pkgbase"
    eac_audit_taint_and_mok
    eac_check_tpm_log
    eac_check_steam_runtime
    note "Read https://wiki.cachyos.org/configuration/easy_anti_cheat/ first."
    note "Reboot into the EAC entry via --eac-boot (sudo eac-setup boot) and check with sudo eac-status."
  else
    group "Easy Anti-Cheat Linux v2 ($(distro_title))"
    item "UEFI boot mode" test -d /sys/firmware/efi
    item "Secure Boot enabled" eac_secure_boot_ok
    item "TPM 2.0" grep -qx 2 /sys/class/tpm/tpm0/tpm_version_major
    item "IOMMU" compgen -G '/sys/class/iommu/*'
    eac_audit_taint_and_mok
    if [[ -r /sys/kernel/security/lsm ]]; then
      item "BPF LSM active" grep -qw bpf /sys/kernel/security/lsm
    else
      unverified "BPF LSM. Check sudo cat /sys/kernel/security/lsm"
    fi
    eac_runtime_verify
    if have sbctl; then
      group "sbctl Secure Boot status"
      while IFS= read -r sb_line; do
        [[ -n $sb_line ]] && row INFO "$sb_line"
      done < <(sbctl status 2>/dev/null | grep -iE 'Installed|Setup Mode|Secure Boot|Vendor Keys' || true)
    fi
    note "Stock Arch/EndeavourOS kernels do not ship pre-signed Secure Boot UKIs."
    note "If you add the CachyOS repositories, --eac will detect linux-cachyos-eac automatically."
    note "Follow https://www.easy.ac/support/articles#linux-setup and Arch Secure Boot docs."
  fi
  (( N_MISSING == 0 ))
}

eac_boot() {
  local answer
  if ! has_cachyos_eac_repo; then
    die "No dedicated EAC boot entry configured on $(distro_title). Add CachyOS repos or run --check --eac."
  fi
  if ! have eac-setup || ! pkg_ok linux-cachyos-eac; then
    die "CachyOS EAC kernel/tooling not installed yet. Run: bash linux-setup.sh --eac"
  fi
  echo "This will run sudo eac-setup boot to perform a one-shot UEFI reboot into the CachyOS EAC entry."
  note "Uses EFI BootNext for a clean cold reboot so Secure Boot and TPM measured boot checks run intact."
  if ! read -r -p "Reboot into the CachyOS EAC entry now? [y/N] " answer || [[ $answer != [yY] ]]; then
    echo "Cancelled. No reboot scheduled."
    return 0
  fi
  sudo eac-setup boot || die "sudo eac-setup boot failed."
}

eac_change() {
  local answer nv_eac=""
  if ! has_cachyos_eac_repo; then
    echo "Automatic EAC boot setup is not applied on $(distro_title) because stock Arch kernels" >&2
    echo "are not pre-signed for Secure Boot. Run --check --eac and follow Epic's Linux v2 guide." >&2
    exit 1
  fi
  if [[ $EAC == undo ]]; then
    echo "CachyOS isolates EAC in its own kernel and boot entry without changing your default kernel."
    echo "To remove the EAC kernel packages, run:  sudo pacman -Rns linux-cachyos-eac"
    echo "See https://wiki.cachyos.org/configuration/easy_anti_cheat/ for EFI boot entry cleanup."
    return 0
  fi
  if [[ -e /var/lib/pacman/db.lck ]]; then
    echo "pacman is locked. Wait for the active package transaction to finish." >&2
    exit 1
  fi
  reset_counts
  group "Easy Anti-Cheat Linux v2 prerequisites (CachyOS)"
  item "UEFI boot mode" test -d /sys/firmware/efi
  item "TPM 2.0" grep -qx 2 /sys/class/tpm/tpm0/tpm_version_major
  item "IOMMU" compgen -G '/sys/class/iommu/*'
  if (( N_MISSING )); then
    echo "Enable UEFI, TPM 2.0 and IOMMU in firmware first. No changes made." >&2
    exit 1
  fi
  if [[ $GPU == nvidia ]]; then
    if pkg_avail linux-cachyos-eac-nvidia-open; then nv_eac=linux-cachyos-eac-nvidia-open
    elif pkg_avail linux-cachyos-eac-nvidia; then nv_eac=linux-cachyos-eac-nvidia; fi
  fi
  echo "This will install CachyOS's dedicated EAC kernel (linux-cachyos-eac${nv_eac:+ and $nv_eac})"
  echo "and run CachyOS's official sudo eac-setup tool to configure the separate EAC boot entry."
  note "Read https://wiki.cachyos.org/configuration/easy_anti_cheat/ (including motherboard Secure Boot notes)."
  note "Have disk recovery keys and a backup ready before modifying Secure Boot or boot entries."
  if ! read -r -p "Continue? [y/N] " answer || [[ $answer != [yY] ]]; then
    echo "Cancelled. No changes made."
    exit 1
  fi
  need_pkgs linux-cachyos-eac
  if [[ -n $nv_eac ]]; then need_pkgs "$nv_eac"; fi
  if ! have eac-setup; then need_pkgs cachyos-settings; fi
  if ! have eac-setup; then
    die "eac-setup not found. Update CachyOS and check https://wiki.cachyos.org/configuration/easy_anti_cheat/"
  fi
  sudo eac-setup
  note "Boot into the EAC entry with: sudo eac-setup boot"
  note "Then verify with: sudo eac-status  and  bash linux-setup.sh --check --eac"
}

distro_handle_eac() {
  if [[ $MODE == check ]]; then eac_check
  elif [[ $EAC == boot ]]; then eac_boot
  else eac_change; fi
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
  elif intel_cpu; then
    item "Intel CPU microcode package" pkg_ok intel-ucode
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
      item "Vulkan loader and tools" pkg_ok vulkan-icd-loader vulkan-tools
      item "Video acceleration (VA-API)" pkg_ok libva-nvidia-driver
      ;;
    amd)
      group "AMD graphics (Mesa $(pkg_ver mesa))"
      if [[ -n $RADEON_PCI ]]; then
        item "Discrete AMD GPU ($RADEON_PCI) bound to amdgpu" test -d "/sys/bus/pci/drivers/amdgpu/$RADEON_PCI"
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
      item "Mesa OpenGL" pkg_ok mesa
      item "Vulkan driver (ANV)" pkg_ok vulkan-intel
      item "Vulkan diagnostic tools" pkg_ok vulkan-tools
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

distro_report_gaming() {
  if $GAMING_DEPS; then
    group "Gaming"
    if ! is_cachyos; then
      item "multilib repository enabled (for 32-bit gaming libs)" arch_multilib_ok
    fi
    item "32-bit graphics libraries for gaming" pkg_ok "${STEAM_GPU[@]}"
    if $STEAM; then item "Steam" pkg_ok steam; fi
    if $LUTRIS; then item "Lutris" pkg_ok lutris; fi
    if $PROTONPLUS; then item "ProtonPlus" protonplus_ok; fi
  fi
}

distro_report_apps_and_dev() {
  if app_selected firefox || app_selected chromium || app_selected discord || app_selected obs || app_selected vlc; then
    group "Browsers & Apps"
    if app_selected firefox; then item "Firefox" app_ok org.mozilla.firefox firefox; fi
    if app_selected chromium; then item "Chromium" app_ok org.chromium.Chromium chromium; fi
    if app_selected discord; then item "Discord" app_ok com.discordapp.Discord discord; fi
    if app_selected obs; then item "OBS Studio" app_ok com.obsproject.Studio obs-studio; fi
    if app_selected vlc; then item "VLC" app_ok org.videolan.VLC vlc; fi
  fi
  if $CORE || $PYTHON || $NODE || $RUST || app_selected vscode || app_selected cursor || app_selected antigravity || app_selected claude || app_selected opencode || app_selected codex || app_selected agy; then
    group "Development"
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
    if app_selected vscode; then item "VS Code" have code; fi
    if app_selected cursor; then item "Cursor" have cursor; fi
    if app_selected antigravity; then item "Antigravity" antigravity_arch_ok; fi
    if app_selected claude; then item "Claude Code" have claude; fi
    if app_selected opencode; then item "OpenCode" have opencode; fi
    if app_selected codex; then item "Codex CLI" have codex; fi
    if app_selected agy; then item "Antigravity CLI" have agy; fi
  fi
}

# CachyOS guide hooks ------------------------------------------------------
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
  if has_cachyos_eac_repo; then
    cat <<'EOF'
CachyOS provides a dedicated signed kernel and official tooling (eac-setup and
eac-status) that keeps your normal kernel untouched:
  bash linux-setup.sh --check --eac   (check prerequisites, kernel and tools)
  bash linux-setup.sh --eac           (install linux-cachyos-eac and run eac-setup)
  bash linux-setup.sh --eac-boot      (one-shot UEFI reboot via sudo eac-setup boot)
Read https://wiki.cachyos.org/configuration/easy_anti_cheat/ first (including
motherboard Secure Boot instructions). After setup, reboot into the EAC entry
with --eac-boot (or Menu > E > 3) and verify with sudo eac-status.
EOF
  else
    cat <<EOF
On $(distro_title), run bash linux-setup.sh --check --eac to inspect UEFI,
Secure Boot, TPM 2.0, IOMMU, BPF LSM and kernel lockdown. Stock Arch kernels
are not pre-signed for Secure Boot, so setup does not modify boot entries
automatically; follow Arch Secure Boot docs and Epic's Linux v2 guide.
EOF
  fi
}

distro_guide_undo() {
  cat <<EOF
$(distro_title) packages and settings remain standard. Uninstall any added
package with sudo pacman -Rns <package> or flatpak uninstall <id>.
EOF
}

distro_guide_dev() {
  if is_cachyos; then
    cat <<'EOF'
VS Code and Cursor come from CachyOS's repos when they have them, otherwise
from the AUR (built by paru). Run paru to update AUR packages with the system.
The script gives each AUR install a temporary cache next to the script and
removes it on exit.
EOF
  else
    cat <<EOF
On $(distro_title), VS Code and Cursor use paru or yay from the AUR when
installed (VS Code falls back to Flathub if no AUR helper is present).
Each AUR build uses a temporary cache next to the script and removes it on exit.
EOF
  fi
  cat <<'EOF'

Python: pip refuses to install into the system Python (Arch protects it). Use
uv instead:
  uv venv && source .venv/bin/activate     a virtual env for a project
  uv tool install <tool>                   a Python command-line tool

EOF
}

# CachyOS preflight, inventory and installation ----------------------------
distro_preflight() {
  local mirror=mirror.cachyos.org
  if ! is_cachyos; then mirror=archlinux.org; fi
  if ! timeout 8 getent ahosts "$mirror" >/dev/null 2>&1; then
    note "Could not resolve $mirror. Check your connection or local mirror."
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

distro_update_system() {
  if $UPDATE; then
    step "Updating the system"
    sudo pacman -Syu
  fi
}

install_cachyos_nvidia_driver() {
  local k ver owner base nv_dkms nv_pkg
  local -a kernels_list=() nv_prebuilt=()
  step "Checking the NVIDIA driver"
  need_pkgs nvidia-utils opencl-nvidia libva-nvidia-driver vulkan-icd-loader vulkan-tools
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
    if is_cachyos; then
      echo "         Cards older than RTX 20 / GTX 16 need the legacy driver: sudo chwd -a"
    else
      echo "         Cards older than RTX 20 / GTX 16 need a legacy NVIDIA branch from the Arch Wiki."
    fi
  fi
  enable_nvidia_power_services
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
  elif intel_cpu; then
    if ! pkg_ok intel-ucode; then
      need_pkgs intel-ucode
      if pkg_ok intel-ucode; then note "Reboot to load the Intel CPU microcode."; fi
    else
      skip "Intel CPU microcode"
    fi
  fi

  case $GPU in
    nvidia)
      install_cachyos_nvidia_driver
      ;;
    amd)
      step "Checking Radeon firmware, Mesa and RADV"
      need_pkgs linux-firmware-amdgpu mesa vulkan-radeon vulkan-icd-loader vulkan-tools
      ;;
    intel)
      step "Checking the Intel graphics stack"
      need_pkgs mesa vulkan-intel vulkan-icd-loader intel-media-driver vulkan-tools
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

distro_install_gaming() {
  if ! $GAMING_DEPS; then return 0; fi
  step "Checking gaming dependencies and apps"
  if ! is_cachyos && ! arch_multilib_ok; then
    note "Enable [multilib] in /etc/pacman.conf and run sudo pacman -Sy for 32-bit gaming libraries and Steam."
    mark_manual
  fi
  need_pkgs "${STEAM_GPU[@]}"
  if $STEAM; then need_pkgs steam; fi
  if $LUTRIS; then need_pkgs lutris; fi
  if $PROTONPLUS; then
    if protonplus_ok; then
      skip "ProtonPlus"
    else
      need_app "ProtonPlus" com.vysp3r.ProtonPlus protonplus
    fi
  fi
}

distro_install_apps_and_dev() {
  if app_selected firefox; then need_app "Firefox" org.mozilla.firefox firefox; fi
  if app_selected chromium; then need_app "Chromium" org.chromium.Chromium chromium; fi
  if app_selected discord; then need_app "Discord" com.discordapp.Discord discord; fi
  if app_selected obs; then need_app "OBS Studio" com.obsproject.Studio obs-studio; fi
  if app_selected vlc; then need_app "VLC" org.videolan.VLC vlc; fi
  if $PYTHON; then need_pkgs python python-pip uv; fi
  if $NODE; then need_pkgs nodejs npm; fi
  if $CORE; then
    step "Installing dev tools"
    need_pkgs base-devel git git-lfs clang cmake ninja github-cli jq ripgrep fd curl wget unzip
    git lfs install --skip-repo >/dev/null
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
  if app_selected vscode || app_selected cursor || app_selected antigravity; then
    need_pkgs base-devel git
    if app_selected vscode; then need_aur "VS Code" code visual-studio-code-bin visual-studio-code-bin com.visualstudio.code; fi
    if app_selected cursor; then need_aur "Cursor" cursor cursor-bin cursor-bin; fi
    if app_selected antigravity; then
      if antigravity_arch_ok; then skip "Antigravity"
      else need_aur "Antigravity" antigravity antigravity antigravity; fi
    fi
  fi
}
