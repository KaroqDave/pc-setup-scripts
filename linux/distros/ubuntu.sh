# shellcheck shell=bash
# Ubuntu, Kubuntu (24.04+), Linux Mint (22+) and Pop!_OS (24.04+) backend.

APT_REFRESHED=false
distro_title() {
  case "$OS_ID" in
    linuxmint) echo "LINUX MINT" ;;
    pop)       echo "POP!_OS" ;;
    *)         echo UBUNTU ;;
  esac
}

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

antigravity_ubuntu_ok() {
  antigravity_app_ok || pkg_ok antigravity-app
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
        STEAM_GPU=("libnvidia-gl-${branch}:i386" libvulkan1:i386)
      else
        STEAM_GPU=("libnvidia-gl-i386-unconfigured")
      fi
      ;;
    amd)
      if [[ -n $RADEON_PCI ]]; then GPU_LABEL="AMD Radeon ($RADEON_PCI)"
      elif (( ${#AMD_PCI[@]} )); then GPU_LABEL="AMD (${AMD_PCI[*]})"
      else GPU_LABEL="AMD"; fi
      STEAM_GPU=(libgl1-mesa-dri:i386 mesa-vulkan-drivers:i386 libvulkan1:i386)
      ROCM_PACKAGES=(rocminfo libamdhip64-dev)
      ;;
    intel)
      if (( ${#INTEL_PCI[@]} )); then GPU_LABEL="Intel (${INTEL_PCI[*]})"; else GPU_LABEL="Intel"; fi
      STEAM_GPU=(libgl1-mesa-dri:i386 mesa-vulkan-drivers:i386 libvulkan1:i386)
      ;;
    *)
      GPU_LABEL="no NVIDIA, AMD or Intel graphics found"
      STEAM_GPU=(libgl1-mesa-dri:i386 mesa-vulkan-drivers:i386 libvulkan1:i386)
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
  [[ $GPU == nvidia ]] && ! $ONLY_DRIVERS || return 1
  if $FLATPAK || $PROTONPLUS || app_selected discord; then return 0; fi
  if app_selected chromium && have flatpak && flatpak info org.chromium.Chromium >/dev/null 2>&1; then return 0; fi
  if ! $ONLY_APPS && flatpak_apps; then return 0; fi
  return 1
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
  if [[ $OS_ID == linuxmint || $OS_ID == pop ]]; then return 0; fi
  while IFS= read -r p; do
    [[ -n $p ]] || continue
    pkg_ok "$p" || return 1
  done < <(ubuntu_flatpak_gui_pkgs)
}

distro_flatpak_desktop_integration() {
  local -a pkgs=()
  if [[ $OS_ID == linuxmint || $OS_ID == pop ]]; then return 0; fi
  if { pkg_ok plasma-discover && ! pkg_ok plasma-discover-backend-flatpak; } ||
     { pkg_ok gnome-software && ! pkg_ok gnome-software-plugin-flatpak; }; then
    ensure_apt_lists
    mapfile -t pkgs < <(ubuntu_flatpak_gui_pkgs)
    if (( ${#pkgs[@]} )); then need_pkgs "${pkgs[@]}"; fi
  fi
}

distro_report_flatpak_extra() {
  if [[ $OS_ID == linuxmint || $OS_ID == pop ]]; then return 0; fi
  if pkg_ok plasma-discover && pkg_avail plasma-discover-backend-flatpak; then
    item "KDE Discover Flatpak backend" pkg_ok plasma-discover-backend-flatpak
  fi
  if pkg_ok gnome-software && pkg_avail gnome-software-plugin-flatpak; then
    item "GNOME Software Flatpak plugin" pkg_ok gnome-software-plugin-flatpak
  fi
}

# Ubuntu / Linux Mint EAC v2 (Global or Dedicated GRUB entry + Canonical NVIDIA)
EAC_STATE="${SETUP_DIR:-.}/${OS_ID:-ubuntu}-eac-args.txt"
UBUNTU_EAC_CFG=/etc/default/grub.d/90-pc-setup-eac.cfg
UBUNTU_EAC_ENTRY=/etc/grub.d/42_pc_setup_eac
UBUNTU_EAC_SAVED_CFG=/etc/default/grub.d/90-pc-setup-eac-saved.cfg
UBUNTU_EAC_BOOT_BIN=/usr/local/sbin/pc-setup-eac-boot
UBUNTU_EAC_DESKTOP=/usr/local/share/applications/pc-setup-eac-boot.desktop
UBUNTU_EAC_ENTRY_ID=pc-setup-eac

ubuntu_bpf_lsm_supported() {
  local cfg
  cfg="/boot/config-$(uname -r)"
  [[ -r $cfg ]] || return 0
  grep -qx 'CONFIG_BPF_LSM=y' "$cfg"
}

ubuntu_intel_va_ok() {
  pkg_ok intel-media-va-driver-non-free || pkg_ok intel-media-va-driver
}

ubuntu_kernel_official_ok() {
  pkg_ok "linux-image-$(uname -r)"
}

ubuntu_nvidia_signer_canonical() {
  local kver="${1:-$(uname -r)}" signer
  signer="$(modinfo -k "$kver" -F signer nvidia 2>/dev/null || true)"
  [[ $signer == *"Canonical Ltd."* ]]
}

ubuntu_nvidia_dkms_pkgs() {
  dpkg-query -W -f='${db:Status-Status} ${Package}\n' 'nvidia-dkms-*' 2>/dev/null |
    awk '$1 == "installed" { print $2 }'
}

ubuntu_nvidia_no_dkms() {
  [[ -z "$(ubuntu_nvidia_dkms_pkgs)" ]]
}

ubuntu_local_mok_enrolled() {
  have mokutil && [[ -r /var/lib/shim-signed/mok/MOK.der ]] &&
    mokutil --test-key /var/lib/shim-signed/mok/MOK.der >/dev/null 2>&1
}

ubuntu_kernel_flavor() {
  local rel="${1:-$(uname -r)}" hwe
  hwe="$(dpkg-query -W -f='${db:Status-Status} ${Package}\n' 'linux-generic-hwe-*' 'linux-lowlatency-hwe-*' 2>/dev/null |
    awk '$1 == "installed" && $2 ~ /^linux-(generic|lowlatency)-hwe-[0-9]+\.[0-9]+$/ { sub(/^linux-/, "", $2); print $2 }' |
    sort -V | tail -1 || true)"
  if [[ -n $hwe ]]; then
    echo "$hwe"
  elif [[ -n ${OS_VERSION_ID:-} && $OS_ID == ubuntu ]] && pkg_ok "linux-generic-hwe-$OS_VERSION_ID"; then
    echo "generic-hwe-$OS_VERSION_ID"
  elif [[ -n ${OS_VERSION_ID:-} && $OS_ID == ubuntu ]] && pkg_ok "linux-lowlatency-hwe-$OS_VERSION_ID"; then
    echo "lowlatency-hwe-$OS_VERSION_ID"
  elif [[ $rel == *-lowlatency ]]; then
    echo lowlatency
  else
    echo generic
  fi
}

# Parse ubuntu-drivers list for the newest desktop driver and its Canonical
# pre-signed linux-modules-nvidia-* package (avoiding -server and DKMS).
ubuntu_select_nvidia_packages() {
  local list line mod
  UBUNTU_NV_DRIVER_PKG=""
  UBUNTU_NV_MOD_PKG=""
  list="$(ubuntu-drivers list 2>/dev/null || true)"
  line="$(awk -F'[, ]' '$1 ~ /^nvidia-driver-[0-9]+-open$/ { print $0 }' <<< "$list" | sort -V | tail -1 || true)"
  if [[ -z $line ]]; then
    line="$(awk -F'[, ]' '$1 ~ /^nvidia-driver-[0-9]+$/ { print $0 }' <<< "$list" | sort -V | tail -1 || true)"
  fi
  [[ -n $line ]] || return 1
  UBUNTU_NV_DRIVER_PKG="$(awk -F'[, ]' '{ print $1 }' <<< "$line")"
  if [[ $line =~ kernel\ modules\ provided\ by\ ([a-zA-Z0-9._+-]+) ]]; then
    mod="${BASH_REMATCH[1]}"
    if [[ $mod == linux-modules-nvidia-* ]]; then
      UBUNTU_NV_MOD_PKG="$mod"
    fi
  fi
  return 0
}

# Find Canonical pre-signed linux-modules-nvidia-* package(s) matching the
# installed NVIDIA branch and running Ubuntu kernel.
ubuntu_find_presigned_nvidia_pkgs() {
  local branch variant flavor kver line mod meta
  UBUNTU_EAC_PRESIGNED_PKGS=()
  branch="$(ubuntu_nvidia_branch)"
  [[ -n $branch ]] || return 1
  variant=""
  if kmod_is_open || pkg_ok "nvidia-driver-${branch}-open" || pkg_ok "nvidia-dkms-${branch}-open"; then
    variant="-open"
  fi
  kver="$(uname -r)"
  flavor="$(ubuntu_kernel_flavor "$kver")"
  if have ubuntu-drivers; then
    line="$(ubuntu-drivers list 2>/dev/null |
      awk -F'[, ]' -v d="nvidia-driver-${branch}${variant}" '$1 == d { print $0; exit }' || true)"
    if [[ $line =~ kernel\ modules\ provided\ by\ ([a-zA-Z0-9._+-]+) ]]; then
      mod="${BASH_REMATCH[1]}"
      if [[ $mod == linux-modules-nvidia-* ]] && pkg_avail "$mod"; then
        UBUNTU_EAC_PRESIGNED_PKGS+=("$mod")
      fi
    fi
  fi
  meta="linux-modules-nvidia-${branch}${variant}-${flavor}"
  if (( ! ${#UBUNTU_EAC_PRESIGNED_PKGS[@]} )) && pkg_avail "$meta"; then
    UBUNTU_EAC_PRESIGNED_PKGS+=("$meta")
  fi
  mod="linux-modules-nvidia-${branch}${variant}-${kver}"
  if pkg_avail "$mod" && [[ " ${UBUNTU_EAC_PRESIGNED_PKGS[*]} " != *" $mod "* ]]; then
    UBUNTU_EAC_PRESIGNED_PKGS+=("$mod")
  fi
  (( ${#UBUNTU_EAC_PRESIGNED_PKGS[@]} > 0 ))
}

eac_prereqs() {
  local ks_line
  UBUNTU_EAC_PRESIGNED_PKGS=()
  item "Secure Boot enabled" eac_secure_boot_ok
  item "TPM 2.0 (AMD fTPM or Intel PTT)" grep -qx 2 /sys/class/tpm/tpm0/tpm_version_major
  item "IOMMU (AMD-Vi or VT-d)" compgen -G '/sys/class/iommu/*'
  if [[ $OS_ID == pop ]]; then
    row INFO "Bootloader: systemd-boot (kernelstub)"
    if have kernelstub; then
      while IFS= read -r ks_line; do
        [[ -n $ks_line ]] && row INFO "kernelstub: $ks_line"
      done < <(kernelstub -p 2>/dev/null | grep -iE 'Kernel Boot Options|EFI' | head -n 4 || true)
    fi
    absent "Pop!_OS ships a System76 kernel (not Canonical Secure Boot signed)"
    eac_audit_taint_and_mok
  else
    item "Official signed Ubuntu kernel (linux-image-$(uname -r))" ubuntu_kernel_official_ok
    eac_audit_taint_and_mok
    if [[ $GPU == nvidia ]]; then
      if [[ $MODE == check ]]; then
        item "Canonical-signed NVIDIA kernel module (not local DKMS)" ubuntu_nvidia_signer_canonical
        item "No local NVIDIA DKMS package installed" ubuntu_nvidia_no_dkms
      elif ubuntu_nvidia_signer_canonical && ubuntu_nvidia_no_dkms; then
        pass "Canonical-signed NVIDIA kernel module (not local DKMS)"
      elif ubuntu_find_presigned_nvidia_pkgs; then
        row INFO "Will switch NVIDIA module from DKMS to Canonical pre-signed: ${UBUNTU_EAC_PRESIGNED_PKGS[*]}"
      else
        absent "No Canonical pre-signed NVIDIA module found for kernel $(uname -r). Boot a standard Ubuntu kernel first."
      fi
      if ubuntu_local_mok_enrolled; then
        row INFO "Local DKMS MOK (/var/lib/shim-signed/mok/MOK.der) is enrolled. Remove it after switching to Canonical pre-signed modules: sudo mokutil --delete /var/lib/shim-signed/mok/MOK.der"
      fi
    fi
  fi
  if [[ -r /sys/kernel/security/lsm ]]; then
    if grep -qw bpf /sys/kernel/security/lsm; then
      pass "BPF LSM active"
    elif [[ $MODE == check ]]; then
      absent "BPF LSM active"
      if ! ubuntu_bpf_lsm_supported; then
        row INFO "Running kernel config lacks CONFIG_BPF_LSM=y; boot an official kernel."
      fi
    else
      if ! ubuntu_bpf_lsm_supported; then
        absent "Running kernel was built without CONFIG_BPF_LSM=y"
      else
        row INFO "BPF LSM not yet active; --eac will append bpf to the active LSM list"
      fi
    fi
  elif [[ $MODE == check ]]; then
    unverified "BPF LSM. Check sudo cat /sys/kernel/security/lsm"
  else
    row INFO "BPF LSM unavailable to this user. Check sudo cat /sys/kernel/security/lsm"
  fi
  row INFO "Epic verifies measured boot, trusted keys and modules separately."
}

eac_check() {
  reset_counts
  group "Easy Anti-Cheat Linux v2 ($(distro_title) current boot)"
  eac_prereqs
  eac_runtime_verify
  if [[ $OS_ID == pop ]]; then
    note "Pop!_OS uses systemd-boot (kernelstub) and a System76 kernel rather than GRUB."
  elif [[ -f $UBUNTU_EAC_ENTRY ]]; then
    if [[ -f $UBUNTU_EAC_DESKTOP && -x $UBUNTU_EAC_BOOT_BIN ]]; then
      pass "Start Menu EAC reboot launcher ($UBUNTU_EAC_DESKTOP)"
    else
      row INFO "Start Menu EAC reboot launcher not found ($UBUNTU_EAC_DESKTOP)"
    fi
    note "Dedicated EAC GRUB entry installed ($UBUNTU_EAC_ENTRY). Click 'Reboot into EAC v2' in your Start Menu or run --eac-boot."
  fi
  note "Local checks cannot confirm game eligibility. Reboot after any boot changes."
  note "Follow https://www.easy.ac/support/articles#linux-setup for current requirements."
  (( N_MISSING == 0 ))
}

eac_boot() {
  local answer
  if [[ $OS_ID == pop ]]; then
    die "Pop!_OS uses systemd-boot (kernelstub) without a dedicated EAC boot entry."
  fi
  if [[ -f $UBUNTU_EAC_ENTRY ]]; then
    have grub-reboot || die "grub-reboot not found. Ensure grub2-common is installed."
    have systemctl || die "systemctl not found."
    if [[ -r /boot/grub/grub.cfg ]] && ! grep -q "$UBUNTU_EAC_ENTRY_ID" /boot/grub/grub.cfg; then
      die "EAC boot entry $UBUNTU_EAC_ENTRY_ID not found in /boot/grub/grub.cfg. Run sudo update-grub first."
    fi
    echo "This will set a one-shot GRUB reboot into the dedicated $(distro_title) (EAC v2) entry"
    echo "($UBUNTU_EAC_ENTRY_ID) and reboot now."
    note "Uses a full cold UEFI reboot so Secure Boot and TPM 2.0 measured boot run cleanly."
    note "Your next normal reboot after that returns automatically to your standard kernel."
    if ! read -r -p "Reboot into the EAC v2 entry now? [y/N] " answer || [[ $answer != [yY] ]]; then
      echo "Cancelled. No reboot scheduled."
      return 0
    fi
    sudo grub-reboot "$UBUNTU_EAC_ENTRY_ID" || die "sudo grub-reboot $UBUNTU_EAC_ENTRY_ID failed."
    sudo systemctl reboot || die "sudo systemctl reboot failed."
    return 0
  fi
  if [[ -f $UBUNTU_EAC_CFG ]]; then
    echo "Global EAC mode is active ($UBUNTU_EAC_CFG). Simply reboot normally and run --check --eac."
    return 0
  fi
  die "No EAC v2 configuration found. Run bash linux-setup.sh --eac first."
}

ubuntu_grub_cmdline() {
  local f
  for f in /etc/default/grub /etc/default/grub.d/*.cfg; do
    [[ -f $f && -r $f && $f != "$UBUNTU_EAC_CFG" && $f != "$UBUNTU_EAC_SAVED_CFG" ]] || continue
    grep -E '^[[:space:]]*GRUB_CMDLINE_LINUX' "$f" 2>/dev/null |
      sed -E 's/^[^=]*=//; s/["'"'"']//g; s/\$GRUB_CMDLINE_LINUX(_DEFAULT)?//g' || true
  done
}

eac_change() {
  local cmdline grub_args lsm_cur lsm_arg="" mode_choice answer expected_hash actual_hash
  local first_line rec_line rec_path rec_hash entry_mode=false entry_title
  local -a add_args=() undo_paths=()
  if [[ $OS_ID == pop ]]; then
    echo "Automatic GRUB EAC setup is not used on Pop!_OS (Pop!_OS uses kernelstub/systemd-boot" >&2
    echo "and a System76 kernel). Run --check --eac and review Epic's Linux v2 guide." >&2
    exit 1
  fi
  if ! have update-grub || [[ ! -f /etc/default/grub ]]; then
    echo "Ubuntu EAC configuration requires a standard GRUB installation with update-grub." >&2
    exit 1
  fi
  if [[ -L $EAC_STATE || ( -e $EAC_STATE && ! -f $EAC_STATE ) ]]; then
    echo "Unsafe state path: $EAC_STATE" >&2
    exit 1
  fi

  if [[ $EAC == undo ]]; then
    if [[ ! -s $EAC_STATE ]]; then
      echo "No recorded $(distro_title) EAC changes in this folder." >&2
      exit 1
    fi
    first_line="$(head -n 1 "$EAC_STATE")"
    if [[ $first_line == "mode=entry" ]]; then
      while IFS= read -r rec_line; do
        [[ $rec_line == file=* ]] || continue
        rec_path="${rec_line#file=}"
        rec_hash="${rec_path##*:}"
        rec_path="${rec_path%:*}"
        if [[ ( $rec_path != "$UBUNTU_EAC_ENTRY" && $rec_path != "$UBUNTU_EAC_SAVED_CFG" &&
                $rec_path != "$UBUNTU_EAC_BOOT_BIN" && $rec_path != "$UBUNTU_EAC_DESKTOP" ) ||
              ! $rec_hash =~ ^[0-9a-f]{64}$ ]]; then
          echo "Invalid EAC record. Review $EAC_STATE." >&2
          exit 1
        fi
        if [[ -L $rec_path ]]; then
          die "Unsafe symlink at $rec_path. Record kept."
        fi
        if [[ -e $rec_path ]]; then
          actual_hash="$(sudo sha256sum "$rec_path" | awk '{print $1}')"
          if [[ $actual_hash != "$rec_hash" ]]; then
            die "Modified EAC file at $rec_path. Review manually. Record kept."
          fi
          undo_paths+=("$rec_path")
        fi
      done < "$EAC_STATE"
      if (( ! ${#undo_paths[@]} )); then
        rm -- "$EAC_STATE"
        skip "Recorded EAC entry files already absent"
        return
      fi
      printf 'Will remove dedicated EAC entry file(s): %s\n' "${undo_paths[*]}"
      echo "and run sudo update-grub."
      note "Have disk recovery keys and a working backup before changing boot settings."
      if ! read -r -p "Continue? [y/N] " answer || [[ $answer != [yY] ]]; then
        echo "Cancelled. No changes made."
        exit 1
      fi
      for rec_path in "${undo_paths[@]}"; do
        sudo rm -- "$rec_path" || die "Could not remove $rec_path. Record kept."
      done
      sudo update-grub || die "update-grub failed. Review GRUB configuration before reboot."
      if have update-desktop-database && [[ -d /usr/local/share/applications ]]; then
        sudo update-desktop-database /usr/local/share/applications 2>/dev/null || true
      fi
      rm -- "$EAC_STATE"
      note "Reboot to finish undoing the recorded $(distro_title) EAC changes."
      return
    fi

    expected_hash="$first_line"
    if [[ ! $expected_hash =~ ^[0-9a-f]{64}$ ]]; then
      echo "Invalid EAC record. Review $EAC_STATE." >&2
      exit 1
    fi
    if [[ -L $UBUNTU_EAC_CFG ]]; then
      die "Unsafe symlink at $UBUNTU_EAC_CFG. Record kept."
    fi
    if [[ -e $UBUNTU_EAC_CFG ]]; then
      actual_hash="$(sudo sha256sum "$UBUNTU_EAC_CFG" | awk '{print $1}')"
      if [[ $actual_hash != "$expected_hash" ]]; then
        die "Modified EAC drop-in at $UBUNTU_EAC_CFG. Review manually. Record kept."
      fi
    fi
    echo "Will remove $UBUNTU_EAC_CFG and run sudo update-grub."
    note "Have disk recovery keys and a working backup before changing boot settings."
    if ! read -r -p "Continue? [y/N] " answer || [[ $answer != [yY] ]]; then
      echo "Cancelled. No changes made."
      exit 1
    fi
    if [[ -e $UBUNTU_EAC_CFG ]]; then
      sudo rm -- "$UBUNTU_EAC_CFG" || die "Could not remove $UBUNTU_EAC_CFG. Record kept."
    fi
    sudo update-grub || die "update-grub failed. Review GRUB configuration before reboot."
    rm -- "$EAC_STATE"
    note "Reboot to finish undoing the recorded $(distro_title) EAC changes."
    return
  fi

  reset_counts
  eac_prereqs
  if (( N_MISSING )); then
    echo "Resolve the missing prerequisites first. Boot settings left alone." >&2
    exit 1
  fi
  if [[ -e $EAC_STATE || -e $UBUNTU_EAC_CFG || -e $UBUNTU_EAC_ENTRY ||
        -e $UBUNTU_EAC_SAVED_CFG || -e $UBUNTU_EAC_BOOT_BIN || -e $UBUNTU_EAC_DESKTOP ]]; then
    echo "Review $EAC_STATE or run --undo-eac before making further changes." >&2
    exit 1
  fi

  cmdline="$(cat /proc/cmdline 2>/dev/null || true)"
  grub_args="$(ubuntu_grub_cmdline | tr '\n' ' ')"
  eac_options "$cmdline" || die "Conflicting options in /proc/cmdline. Boot settings left alone."
  eac_options "$grub_args" || die "Conflicting options in /etc/default/grub. Boot settings left alone."
  # Only add arguments that are not already present in GRUB config (prevents
  # duplicates when GRUB was edited before rebooting).
  add_args=("${EAC_MISSING[@]}")

  if [[ -r /sys/kernel/security/lsm ]] && ! grep -qw bpf /sys/kernel/security/lsm; then
    lsm_cur="$(tr -d '[:space:]' < /sys/kernel/security/lsm)"
    if [[ ! $lsm_cur =~ ^[a-z0-9_,]+$ ]]; then
      die "Cannot parse active LSM list from /sys/kernel/security/lsm."
    fi
    if [[ " $cmdline $grub_args " == *" lsm="* ]]; then
      die "Existing lsm= boot parameter found. Add bpf to it manually so nothing is overridden."
    fi
    lsm_arg="lsm=${lsm_cur},bpf"
    add_args+=("$lsm_arg")
  fi

  if (( ! ${#add_args[@]} && ! ${#UBUNTU_EAC_PRESIGNED_PKGS[@]} )); then
    skip "$(distro_title) EAC boot arguments. Reboot and run --check --eac"
    return
  fi

  if (( ${#UBUNTU_EAC_PRESIGNED_PKGS[@]} )); then
    printf 'Will switch NVIDIA driver to Canonical pre-signed module(s): %s\n' "${UBUNTU_EAC_PRESIGNED_PKGS[*]}"
  fi
  if (( ${#add_args[@]} )); then
    printf 'Planned EAC boot arguments: %s\n' "${add_args[*]}"
    echo
    echo "Choose $(distro_title) EAC boot mode:"
    echo "  1 Global (default)      Apply to standard GRUB boot (no extra boot entry)"
    echo "  2 Dedicated EAC entry   Keep normal boot untouched; add [EAC v2] GRUB entry"
    echo "                          + 'Reboot into EAC v2' Start Menu shortcut"
    if ! read -r -p "Select mode [1=global, 2=dedicated entry, N=cancel] (default 1): " mode_choice; then
      echo "Cancelled. No changes made."
      exit 1
    fi
    case "$mode_choice" in
      ""|1) entry_mode=false ;;
      2)    entry_mode=true ;;
      n|N|q|Q)
        echo "Cancelled. No changes made."
        exit 1 ;;
      *)
        echo "Invalid mode choice ($mode_choice). Cancelled. No changes made."
        exit 1 ;;
    esac
    if $entry_mode; then
      printf 'Will create dedicated GRUB entry %s (+ %s),\n' \
        "$UBUNTU_EAC_ENTRY" "$UBUNTU_EAC_SAVED_CFG"
      printf 'Start Menu launcher %s (+ %s)\n' \
        "$UBUNTU_EAC_DESKTOP" "$UBUNTU_EAC_BOOT_BIN"
      printf 'with kernel arguments: %s\n' "${add_args[*]}"
    else
      printf 'Will write %s with: %s\n' "$UBUNTU_EAC_CFG" "${add_args[*]}"
    fi
  fi
  note "Lockdown can block unsigned drivers (including unsigned DKMS modules), hibernation and some tuning tools."
  note "Have disk recovery keys and a working backup before changing boot settings."
  if ! read -r -p "Continue? [y/N] " answer || [[ $answer != [yY] ]]; then
    echo "Cancelled. No changes made."
    exit 1
  fi

  if (( ${#UBUNTU_EAC_PRESIGNED_PKGS[@]} )); then
    local -a dkms_pkgs=()
    mapfile -t dkms_pkgs < <(ubuntu_nvidia_dkms_pkgs)
    ensure_apt_lists
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${UBUNTU_EAC_PRESIGNED_PKGS[@]}" \
      || die "Failed to install Canonical pre-signed NVIDIA module(s). Boot settings left alone."
    if (( ${#dkms_pkgs[@]} )); then
      sudo DEBIAN_FRONTEND=noninteractive apt-get remove -y "${dkms_pkgs[@]}" \
        || note "Could not remove old DKMS package(s): ${dkms_pkgs[*]}"
    fi
    if ! ubuntu_nvidia_signer_canonical; then
      die "NVIDIA module for $(uname -r) is still not Canonical-signed. Boot settings left alone."
    fi
  fi

  if (( ${#add_args[@]} )); then
    if $entry_mode; then
      if [[ $OS_ID == linuxmint ]]; then entry_title="Linux Mint (EAC v2)"
      else entry_title="Ubuntu (EAC v2)"; fi
      put_file "$UBUNTU_EAC_ENTRY" 0755 <<EOF
#!/bin/sh
# Added by linux-setup.sh --eac (remove with --undo-eac)
set -e
[ -x /etc/grub.d/10_linux ] || exit 0
EAC_EXTRA_ARGS="${add_args[*]}"
GRUB_CMDLINE_LINUX_DEFAULT="\${GRUB_CMDLINE_LINUX_DEFAULT:-} \$EAC_EXTRA_ARGS"
export GRUB_CMDLINE_LINUX_DEFAULT
GRUB_DISABLE_SUBMENU=y
export GRUB_DISABLE_SUBMENU
/etc/grub.d/10_linux 2>/dev/null | awk -v title="$entry_title" -v entry_id="$UBUNTU_EAC_ENTRY_ID" '
  /^menuentry / {
    if (found) exit
    found = 1
    sub(/^menuentry [^'\''"]*['\''"][^'\''"]*['\''"]/, "menuentry \"" title "\"")
    if (\$0 ~ /--id[[:space:]]+[^[:space:]{]+/) {
      sub(/--id[[:space:]]+[^[:space:]{]+/, "--id " entry_id)
    } else if (\$0 ~ /\\\$menuentry_id_option[[:space:]]+[^[:space:]{]+/) {
      sub(/\\\$menuentry_id_option[[:space:]]+[^[:space:]{]+/, "--id " entry_id)
    } else {
      sub(/\{[[:space:]]*\$/, "--id " entry_id " {")
    }
    print
    depth = 1
    next
  }
  found {
    print
    tmp = \$0
    n1 = gsub(/\{/, "{", tmp)
    n2 = gsub(/\}/, "}", tmp)
    depth += n1 - n2
    if (depth <= 0) exit
  }
'
EOF
      sh -n "$UBUNTU_EAC_ENTRY" || die "Generated GRUB entry script failed syntax check."
      put_file "$UBUNTU_EAC_SAVED_CFG" 0644 <<'EOF'
# Added by linux-setup.sh --eac (remove with --undo-eac)
GRUB_DEFAULT=saved
GRUB_SAVEDEFAULT=false
EOF
      put_file "$UBUNTU_EAC_BOOT_BIN" 0755 <<EOF
#!/bin/sh
# Added by linux-setup.sh --eac (remove with --undo-eac)
set -eu
grub-reboot "$UBUNTU_EAC_ENTRY_ID"
exec systemctl reboot
EOF
      sh -n "$UBUNTU_EAC_BOOT_BIN" || die "Generated EAC reboot helper failed syntax check."
      put_file "$UBUNTU_EAC_DESKTOP" 0644 <<EOF
[Desktop Entry]
Type=Application
Name=Reboot into EAC v2
GenericName=Easy Anti-Cheat Boot
Comment=One-shot cold reboot into the dedicated EAC v2 GRUB boot entry
Exec=pkexec $UBUNTU_EAC_BOOT_BIN
Icon=system-reboot
Terminal=false
Categories=Game;System;
Keywords=EAC;Easy Anti-Cheat;Fortnite;Reboot;Gaming;
EOF
      local entry_hash saved_hash boot_hash desktop_hash
      entry_hash="$(sudo sha256sum "$UBUNTU_EAC_ENTRY" | awk '{print $1}')"
      saved_hash="$(sudo sha256sum "$UBUNTU_EAC_SAVED_CFG" | awk '{print $1}')"
      boot_hash="$(sudo sha256sum "$UBUNTU_EAC_BOOT_BIN" | awk '{print $1}')"
      desktop_hash="$(sudo sha256sum "$UBUNTU_EAC_DESKTOP" | awk '{print $1}')"
      [[ $entry_hash =~ ^[0-9a-f]{64}$ && $saved_hash =~ ^[0-9a-f]{64}$ &&
         $boot_hash =~ ^[0-9a-f]{64}$ && $desktop_hash =~ ^[0-9a-f]{64}$ ]] \
        || die "Could not hash dedicated EAC entry files."
      (umask 077; set -C; printf 'mode=entry\nfile=%s:%s\nfile=%s:%s\nfile=%s:%s\nfile=%s:%s\nargs=%s\n' \
        "$UBUNTU_EAC_ENTRY" "$entry_hash" \
        "$UBUNTU_EAC_SAVED_CFG" "$saved_hash" \
        "$UBUNTU_EAC_BOOT_BIN" "$boot_hash" \
        "$UBUNTU_EAC_DESKTOP" "$desktop_hash" \
        "${add_args[*]}" > "$EAC_STATE")
      if ! sudo update-grub; then
        die "update-grub failed. Keep $EAC_STATE and run --undo-eac or review GRUB before reboot."
      fi
      if [[ -e /boot/grub/grub.cfg ]] && ! sudo grep -q "$UBUNTU_EAC_ENTRY_ID" /boot/grub/grub.cfg; then
        note "WARNING: $UBUNTU_EAC_ENTRY_ID was not found in /boot/grub/grub.cfg. Review GRUB before rebooting."
      fi
      if have grub-set-default && ! { have grub-editenv && grub-editenv list 2>/dev/null | grep -q '^saved_entry='; }; then
        sudo grub-set-default 0 || note "Could not initialize grub-set-default 0."
      fi
      if have update-desktop-database && [[ -d /usr/local/share/applications ]]; then
        sudo update-desktop-database /usr/local/share/applications 2>/dev/null || true
      fi
      if ! have pkexec; then
        note "pkexec not found: install polkit for the Start Menu shortcut, or use bash linux-setup.sh --eac-boot."
      fi
      note "Keep $EAC_STATE for --undo-eac."
      note "Click 'Reboot into EAC v2' in your Start Menu (or run: bash linux-setup.sh --eac-boot)."
      note "Always use the shortcut or --eac-boot so UEFI/TPM measured boot checks run cleanly."
    else
      put_file "$UBUNTU_EAC_CFG" 0644 <<EOF
# Added by linux-setup.sh --eac (remove with --undo-eac)
GRUB_CMDLINE_LINUX_DEFAULT="\$GRUB_CMDLINE_LINUX_DEFAULT ${add_args[*]}"
EOF
      actual_hash="$(sudo sha256sum "$UBUNTU_EAC_CFG" | awk '{print $1}')"
      [[ $actual_hash =~ ^[0-9a-f]{64}$ ]] || die "Could not hash $UBUNTU_EAC_CFG."
      (umask 077; set -C; printf '%s\n%s\n' "$actual_hash" "${add_args[*]}" > "$EAC_STATE")
      if ! sudo update-grub; then
        die "update-grub failed. Keep $EAC_STATE and run --undo-eac or review GRUB before reboot."
      fi
      note "Keep $EAC_STATE for --undo-eac. Reboot and run --check --eac."
    fi
  else
    note "Reboot and run --check --eac to verify the Canonical-signed NVIDIA module."
  fi
  if ubuntu_local_mok_enrolled; then
    note "After confirming boot works with Canonical's pre-signed NVIDIA module, remove your old DKMS MOK:"
    note "  sudo mokutil --delete /var/lib/shim-signed/mok/MOK.der"
  fi
}

distro_handle_eac() {
  if [[ $MODE == check ]]; then eac_check
  elif [[ $EAC == boot ]]; then eac_boot
  else eac_change; fi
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
  elif intel_cpu; then
    item "Intel CPU microcode package" pkg_ok intel-microcode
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
      if ubuntu_nvidia_signer_canonical "$(newest_kernel)"; then
        row INFO "Canonical-signed prebuilt NVIDIA kernel module (no MOK required)"
      else
        row INFO "NVIDIA kernel module is locally built (DKMS) or unsigned"
      fi
      item "Matching module for the newest kernel" kmod_for_newest
      item "CUDA and OpenCL runtime" ubuntu_nvidia_compute_ok
      item "Vulkan loader and tools" pkg_ok libvulkan1 vulkan-tools
      if $CODECS; then item "Video acceleration (VA-API)" pkg_ok nvidia-vaapi-driver; fi
      ;;
    amd)
      group "AMD graphics (Mesa $(mesa_version))"
      if [[ -n $RADEON_PCI ]]; then
        item "Discrete AMD GPU ($RADEON_PCI) bound to amdgpu" test -d "/sys/bus/pci/drivers/amdgpu/$RADEON_PCI"
      else
        item "amdgpu kernel driver loaded" test -d /sys/module/amdgpu
      fi
      item "System firmware" pkg_ok linux-firmware
      item "Mesa OpenGL" pkg_ok libgl1-mesa-dri
      item "Vulkan loader and tools" pkg_ok libvulkan1 vulkan-tools
      item "Vulkan driver (RADV)" pkg_ok mesa-vulkan-drivers
      if $CODECS; then item "Video acceleration (VA-API)" pkg_ok mesa-va-drivers; fi
      ;;
    intel)
      group "Intel graphics (Mesa $(mesa_version))"
      item "System firmware" pkg_ok linux-firmware
      item "Mesa OpenGL" pkg_ok libgl1-mesa-dri
      item "Vulkan driver (ANV)" pkg_ok mesa-vulkan-drivers
      item "Vulkan loader and tools" pkg_ok libvulkan1 vulkan-tools
      if $CODECS; then item "Video acceleration (VA-API)" ubuntu_intel_va_ok; fi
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
  if $CORE || $PYTHON || $NODE || $RUST || app_selected vscode || app_selected cursor || app_selected antigravity || app_selected claude || app_selected opencode || app_selected codex || app_selected agy; then
    group "Development"
    if $CORE; then item "Compiler toolchain" pkg_ok build-essential clang cmake ninja-build; fi
    if $PYTHON; then item "Python + pip" pkg_ok python3 python3-pip python3-venv python3-dev; fi
    if $NODE; then item "Node.js and npm" pkg_ok nodejs npm; fi
    if $RUST; then
      item "Rust (rustup) default toolchain, Cargo, analyzer, Clippy and rustfmt" rust_components check
    fi
    if app_selected vscode; then item "VS Code" have code; fi
    if app_selected cursor; then item "Cursor" have cursor; fi
    if app_selected antigravity; then item "Antigravity" antigravity_ubuntu_ok; fi
    if app_selected claude; then item "Claude Code" have claude; fi
    if app_selected opencode; then item "OpenCode" have opencode; fi
    if app_selected codex; then item "Codex CLI" have codex; fi
    if app_selected agy; then item "Antigravity CLI" have agy; fi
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
  if [[ $OS_ID == pop ]]; then
    cat <<'EOF'
Pop!_OS uses systemd-boot (kernelstub) and a System76 kernel rather than GRUB
and Canonical-signed Ubuntu kernels. Run bash linux-setup.sh --check --eac to
inspect hardware prerequisites, and review Epic's Linux v2 guide before making
manual boot changes.
EOF
  else
    cat <<EOF
On $(distro_title) with GRUB, run separately (or use Menu > E):
  bash linux-setup.sh --check --eac   (verify Secure Boot, TPM 2.0, IOMMU, LSM, Canonical NVIDIA signing, kargs)
  bash linux-setup.sh --eac           (choose Global [default] or Dedicated [EAC v2] GRUB entry + Start Menu launcher)
  bash linux-setup.sh --eac-boot      (one-shot cold reboot into Dedicated [EAC v2] GRUB entry; also via Start Menu)
  bash linux-setup.sh --undo-eac      (verify SHA-256 hash(es), remove EAC file(s) + update-grub)
On NVIDIA systems, setup prefers Canonical's pre-signed linux-modules-nvidia-*
packages over local DKMS builds so Secure Boot and kernel lockdown work without
a custom MOK key. If an old local DKMS MOK is still enrolled, remove it after
rebooting with: sudo mokutil --delete /var/lib/shim-signed/mok/MOK.der
EOF
  fi
}

distro_guide_undo() {
  cat <<EOF
On $(distro_title), setup avoids transitional Snap browser stubs:
  - With --flatpak, setup installs Flatpak, adds Flathub, enables desktop
    software store integration on Ubuntu/Kubuntu (Mint and Pop!_OS already
    include native Flatpak store support), and prefers Flathub for browsers.
  - Without --flatpak, --firefox uses Mozilla's official APT repository when
    Ubuntu only provides a Snap stub:
      /etc/apt/keyrings/packages.mozilla.org.asc
      /etc/apt/sources.list.d/mozilla.sources
      /etc/apt/preferences.d/mozilla-firefox
    Remove those three files to stop using Mozilla's repository.
  - VS Code, Cursor and Antigravity add their official APT repositories when
    selected:
      /etc/apt/keyrings/microsoft.asc and /etc/apt/sources.list.d/vscode.sources
      /etc/apt/keyrings/anysphere.asc and /etc/apt/sources.list.d/cursor.sources
      /etc/apt/keyrings/antigravity.asc and /etc/apt/sources.list.d/antigravity-app.sources
    Remove the matching pair if you stop using that repository.
  - Gaming enables 32-bit multiarch (i386) for Steam and Wine/Proton.
EOF
}

distro_guide_dev() {
  if [[ $OS_ID == ubuntu ]]; then
    cat <<'EOF'
Ubuntu/Kubuntu ships Snap by default and leaves Flatpak unconfigured. Adding
--flatpak installs Flatpak, registers Flathub, enables desktop software store
integration (KDE Discover on Kubuntu or GNOME Software on Ubuntu) and prefers
Flathub for browsers so setup does not pull in Snap wrappers.
EOF
  else
    cat <<EOF
$(distro_title) already includes native Flatpak store support. Adding --flatpak
verifies Flatpak and the user Flathub remote and prefers Flathub for browsers.
EOF
  fi
  cat <<'EOF'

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
  local target_kernel branch
  local -a install_pkgs=()
  step "Checking the NVIDIA driver"
  if [[ -z "$(nv_installed_version)" ]]; then
    ensure_apt_lists
    if [[ $OS_ID == pop ]] && pkg_avail system76-driver-nvidia; then
      sudo DEBIAN_FRONTEND=noninteractive apt-get install -y system76-driver-nvidia
    else
      need_pkgs ubuntu-drivers-common
      if ubuntu_select_nvidia_packages; then
        install_pkgs=("$UBUNTU_NV_DRIVER_PKG")
        if [[ -n $UBUNTU_NV_MOD_PKG ]] && pkg_avail "$UBUNTU_NV_MOD_PKG"; then
          # Explicitly include Canonical's pre-signed linux-modules-nvidia-* package
          # so APT does not fall back to locally compiled DKMS + MOK signing.
          install_pkgs+=("$UBUNTU_NV_MOD_PKG")
        fi
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${install_pkgs[@]}"
      else
        sudo DEBIAN_FRONTEND=noninteractive ubuntu-drivers install || mark_manual
      fi
    fi
  else
    skip "NVIDIA driver ($(nv_installed_version))"
  fi
  need_pkgs libvulkan1 vulkan-tools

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
  if secure_boot_on && ! ubuntu_nvidia_signer_canonical "$(newest_kernel)" &&
     [[ -f /var/lib/shim-signed/mok/MOK.der ]] && have mokutil; then
    if ! mokutil --test-key /var/lib/shim-signed/mok/MOK.der >/dev/null 2>&1; then
      note "Secure Boot is ON: if Ubuntu queued a MOK key for DKMS, enroll it at the blue MOK screen on reboot."
    fi
  fi
  branch="$(ubuntu_nvidia_branch)"
  if [[ -n $branch ]]; then
    need_pkgs "libnvidia-compute-$branch"
    STEAM_GPU=("libnvidia-gl-${branch}:i386" libvulkan1:i386)
  fi
  enable_nvidia_power_services
  if kmod_for_newest; then
    echo "NVIDIA module ready: version $(modinfo -k "$(newest_kernel)" -F version nvidia)"
  else
    echo "WARNING: missing or mismatched NVIDIA module. Verify the newest kernel before reboot."
  fi
}

distro_install_repos_and_gpu() {
  local refreshed_needed=false
  if [[ $OS_ID == ubuntu ]] && { ! ubuntu_component_enabled universe || ! ubuntu_component_enabled multiverse; }; then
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
    skip "APT repositories ($(distro_title))"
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
  elif intel_cpu; then
    if pkg_ok intel-microcode; then
      skip "Intel CPU microcode"
    else
      need_pkgs intel-microcode
    fi
  fi

  case $GPU in
    nvidia)
      install_ubuntu_nvidia_driver
      ;;
    amd)
      step "Installing AMD firmware, Mesa and Vulkan"
      need_pkgs linux-firmware libgl1-mesa-dri mesa-vulkan-drivers libvulkan1 vulkan-tools
      ;;
    intel)
      step "Installing Intel firmware, Mesa and Vulkan"
      need_pkgs linux-firmware libgl1-mesa-dri mesa-vulkan-drivers libvulkan1 vulkan-tools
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
  if app_selected antigravity; then
    step "Installing Antigravity"
    if antigravity_ubuntu_ok; then
      skip "Antigravity"
    else
      need_pkgs curl ca-certificates
      if install_ubuntu_repo_key https://us-central1-apt.pkg.dev/doc/repo-signing-key.gpg \
           /etc/apt/keyrings/antigravity.asc; then
        changed=$REPO_KEY_CHANGED
        if [[ -e /etc/apt/sources.list.d/antigravity-app.list ]]; then
          skip "existing Antigravity repository file"
        elif put_file /etc/apt/sources.list.d/antigravity-app.sources <<'EOF'; then
Types: deb
URIs: https://us-central1-apt.pkg.dev/projects/antigravity-auto-updater-dev/
Suites: antigravity-app-debian
Components: main
Architectures: amd64 arm64
Signed-By: /etc/apt/keyrings/antigravity.asc
EOF
          changed=true
        fi
        if $changed || ! pkg_avail antigravity-app; then sudo apt-get update; APT_REFRESHED=true; fi
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y antigravity-app \
          || echo "NOTE: Antigravity didn't install; get it from https://antigravity.google/download instead."
      else
        echo "NOTE: Antigravity repository key unavailable; get Antigravity from https://antigravity.google/download instead."
      fi
    fi
  fi
}
