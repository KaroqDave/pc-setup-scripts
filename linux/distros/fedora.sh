# shellcheck shell=bash
# Fedora 44/45+ backend sourced by linux-setup.sh after lib/common.sh.

MOK_KEY=/etc/pki/akmods/certs/public_key.der
distro_title() { echo FEDORA; }

pkg_ok() {
  local p
  for p in "$@"; do
    rpm -q "$p" >/dev/null 2>&1 || rpm -q --whatprovides "$p" >/dev/null 2>&1 || return 1
  done
}

# Installs only the packages that are missing. Name the arch where it matters.
need_pkgs() {
  local missing=() p
  for p in "$@"; do
    pkg_ok "$p" || missing+=("$p")
  done
  if (( ${#missing[@]} == 0 )); then
    skip "packages ($*)"
  else
    sudo dnf install -y "${missing[@]}"
  fi
}

distro_try_repo_pkg() { return 1; }

app_ok() {
  local fp="$1" p; shift
  for p in "$@"; do pkg_ok "$p" && return 0; done
  have flatpak && flatpak info "$fp" >/dev/null 2>&1
}

protonplus_ok() {
  have protonplus || { have flatpak && flatpak info com.vysp3r.ProtonPlus >/dev/null 2>&1; }
}

distro_has_legacy_nvidia_pkg() {
  rpm -qa --qf '%{NAME}\n' 2>/dev/null |
    grep -E '^([ak]+mod-nvidia|xorg-x11-drv-nvidia)-[0-9]+xx' >/dev/null
}

distro_init_gpu() {
  STEAM_GPU=(mesa-dri-drivers.i686 mesa-vulkan-drivers.i686 vulkan-loader.i686)
  VA_PACKAGES=()
  ROCM_PACKAGES=()
  case $GPU in
    nvidia)
      GPU_LABEL="NVIDIA (${NVIDIA_PCI[*]})"
      STEAM_GPU=(xorg-x11-drv-nvidia-libs.i686 vulkan-loader.i686)
      ;;
    amd)
      if [[ -n $RADEON_PCI ]]; then GPU_LABEL="AMD Radeon ($RADEON_PCI)"
      elif (( ${#AMD_PCI[@]} )); then GPU_LABEL="AMD (${AMD_PCI[*]})"
      else GPU_LABEL="AMD"; fi
      VA_PACKAGES=(mesa-va-drivers-freeworld.x86_64)
      if $GAMING_DEPS; then VA_PACKAGES+=(mesa-va-drivers-freeworld.i686); fi
      ROCM_PACKAGES=(rocm-hip rocm-opencl rocminfo)
      ;;
    intel)
      if (( ${#INTEL_PCI[@]} )); then GPU_LABEL="Intel (${INTEL_PCI[*]})"; else GPU_LABEL="Intel"; fi
      VA_PACKAGES=(intel-media-driver)
      ;;
    *)
      GPU_LABEL="no NVIDIA, AMD or Intel card found"
      ;;
  esac
}

mesa_version()     { rpm -q --qf '%{VERSION}' mesa-dri-drivers.x86_64 2>/dev/null; }
secure_boot_on()   { [[ "$(mokutil --sb-state 2>/dev/null)" == *enabled* ]]; }
mok_enrolled()     { [[ -r $MOK_KEY ]] && mokutil --test-key "$MOK_KEY" >/dev/null 2>&1; }
mok_queued() {
  local fingerprint
  fingerprint="$(openssl x509 -in "$MOK_KEY" -inform DER -noout -fingerprint -sha1 2>/dev/null)" || return 1
  [[ $fingerprint == *=?* ]] && mokutil --list-new 2>/dev/null | grep -iF -- "${fingerprint#*=}" >/dev/null
}
newest_kernel()    { rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort -V | tail -1; }
on_newest_kernel() { [[ "$(uname -r)" == "$(newest_kernel)" ]]; }
driver_rpm()       { rpm -q --qf '%{VERSION}' xorg-x11-drv-nvidia 2>/dev/null; }
nv_installed_version() { driver_rpm; }

kmod_for_newest() {
  local required actual kernel
  required="$(driver_rpm)" && [[ -n $required ]] || return 1
  kernel="$(newest_kernel)" && [[ -n $kernel ]] || return 1
  actual="$(modinfo -k "$kernel" -F version nvidia 2>/dev/null)" || return 1
  [[ $actual == "$required" ]]
}
kmod_is_open() { [[ "$(modinfo -F license nvidia 2>/dev/null)" == *MIT* ]]; }
sb_key_ok()    { have mokutil && { ! secure_boot_on || mok_enrolled; }; }

fedora_needs_rpmfusion() {
  $CODECS || $STEAM || { ! $FLATPAK && { app_selected obs || app_selected vlc; }; } ||
    { [[ $GPU == nvidia ]] && { ! $ONLY_APPS || $GAMING_DEPS; }; }
}

needs_flatpak_gl() {
  [[ $GPU == nvidia ]] && ! $ONLY_DRIVERS && { $FLATPAK || $PROTONPLUS || app_selected discord; }
}

distro_flatpak_desktop_ok() { return 0; }
distro_flatpak_desktop_integration() { :; }
distro_report_flatpak_extra() { :; }

# Fedora EAC v2 (grubby per-entry arguments and rollback) ------------------
EAC_STATE="${SETUP_DIR:-.}/fedora-eac-args.txt"

eac_secure() {
  local state
  state="$(LC_ALL=C mokutil --sb-state 2>/dev/null)" || return 1
  [[ $state == *"SecureBoot enabled"* && $state != *disabled* && $state != *"Setup Mode"* ]]
}

eac_prereqs() {
  local nv_signer=""
  item "Secure Boot enabled (requires mokutil)" eac_secure
  item "TPM 2.0 (AMD fTPM or Intel PTT)" grep -qx 2 /sys/class/tpm/tpm0/tpm_version_major
  item "IOMMU (AMD-Vi or VT-d)" compgen -G '/sys/class/iommu/*'
  item "Fedora kernel-core for the running kernel" rpm -q "kernel-core-$(uname -r)"
  eac_audit_taint_and_mok
  if [[ $GPU == nvidia ]]; then
    nv_signer="$(modinfo -k "$(uname -r)" -F signer nvidia 2>/dev/null || true)"
    if [[ $MODE == check ]]; then
      if [[ -z $nv_signer || $nv_signer != *Fedora* ]]; then
        absent "NVIDIA module signer (${nv_signer:-unsigned}) is locally signed or unsigned; Epic EAC v2 rejects local akmods MOK keys"
      else
        pass "NVIDIA module signed by $nv_signer"
      fi
    elif [[ -z $nv_signer || $nv_signer != *Fedora* ]]; then
      row INFO "Locally signed NVIDIA akmod (${nv_signer:-unsigned}) or enrolled MOK keys can prevent Epic EAC approval."
    fi
  elif mok_enrolled; then
    row INFO "Enrolled local MOK keys can prevent EAC approval."
  fi
  if [[ -r /sys/kernel/security/lsm ]]; then
    item "BPF LSM active" grep -qw bpf /sys/kernel/security/lsm
  elif [[ $MODE == check ]]; then
    unverified "BPF LSM. Check sudo cat /sys/kernel/security/lsm"
  else
    row INFO "BPF LSM unavailable to this user. Check sudo cat /sys/kernel/security/lsm"
  fi
  row INFO "Epic verifies measured boot, trusted keys and modules separately."
}

eac_check() {
  reset_counts
  group "Easy Anti-Cheat Linux v2 (current boot)"
  eac_prereqs
  eac_runtime_verify
  if [[ -s $EAC_STATE ]] && (( N_MISSING > 0 )); then
    note "If Fedora installed a newer kernel without EAC args, re-run bash linux-setup.sh --eac to update new boot entries."
  fi
  note "Local checks cannot confirm game eligibility. Reboot after any boot changes."
  note "See https://www.easy.ac/support/articles#linux-setup for current requirements."
  (( N_MISSING == 0 ))
}

eac_boot() {
  echo "Fedora applies EAC arguments directly to GRUB boot entries."
  echo "Simply reboot normally and verify with: bash linux-setup.sh --check --eac"
  return 0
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
    reset_counts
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
      if [[ ! -s $EAC_STATE ]]; then
        echo "Review $EAC_STATE or run --undo-eac before making further changes." >&2
        exit 1
      fi
      # Allow topping up newly installed Fedora kernel entries while validating existing records.
      local existing_line existing_key existing_arg
      while IFS= read -r existing_line; do
        existing_key=${existing_line%%$'\t'*}
        existing_arg=${existing_line#*$'\t'}
        if [[ $existing_line != *$'\t'* || ! $existing_key =~ ^[0-9a-f]{64}$ ||
              -z $existing_arg || $existing_arg == *[[:space:]]* ||
              " ${EAC_ARGS[*]} " != *" $existing_arg "* ]]; then
          echo "Invalid existing EAC record. Review $EAC_STATE or run --undo-eac first." >&2
          exit 1
        fi
      done < "$EAC_STATE"
      note "Existing $EAC_STATE found: will append newly updated Fedora kernel entry record(s)."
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
    if [[ -e $EAC_STATE ]]; then
      printf '%s\n' "${records[@]}" >> "$EAC_STATE"
    else
      (umask 077; set -C; printf '%s\n' "${records[@]}" > "$EAC_STATE")
    fi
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
  fi
}

distro_handle_eac() {
  if [[ $MODE == check ]]; then eac_check
  elif [[ $EAC == boot ]]; then eac_boot
  else eac_change; fi
}

# Fedora report hooks ------------------------------------------------------
distro_report_header() {
  printf ' %s, kernel %s\n' "$(cat /etc/fedora-release 2>/dev/null || echo "$OS_NAME")" "$(uname -r)"
  printf ' CPU: %s, graphics set up for: %s\n' "$(cpu_name)" "$GPU_LABEL"
}

distro_report_apps_prereqs() {
  if $ONLY_APPS && fedora_needs_rpmfusion; then
    item "RPM Fusion repos" rpm -q rpmfusion-free-release rpmfusion-nonfree-release
  fi
}

distro_report_base_and_gpu() {
  group "Base system"
  if fedora_needs_rpmfusion; then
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
        item "Discrete AMD GPU ($RADEON_PCI) bound to amdgpu" test -d "/sys/bus/pci/drivers/amdgpu/$RADEON_PCI"
      else
        item "amdgpu kernel driver loaded" test -d /sys/module/amdgpu
      fi
      item "Mesa OpenGL" rpm -q mesa-dri-drivers.x86_64
      item "Vulkan diagnostic tools" rpm -q vulkan-tools
      item "GPU firmware" rpm -q amd-gpu-firmware
      item "Vulkan driver (RADV)" rpm -q mesa-vulkan-drivers.x86_64
      if $CODECS; then item "Video acceleration with full codecs (VA-API)" rpm -q "${VA_PACKAGES[@]}"; fi
      ;;
    intel)
      group "Intel graphics (Mesa $(mesa_version))"
      item "Mesa OpenGL" rpm -q mesa-dri-drivers.x86_64
      item "Vulkan driver (ANV)" rpm -q mesa-vulkan-drivers.x86_64
      item "Vulkan diagnostic tools" rpm -q vulkan-tools
      if $CODECS; then item "Video acceleration (VA-API)" rpm -q "${VA_PACKAGES[@]}"; fi
      ;;
    *)
      group "Graphics"
      row INFO "No NVIDIA, AMD or Intel card found: Fedora's Mesa driver is used as it is"
      ;;
  esac
}

distro_report_rocm() {
  item "ROCm runtime (HIP, OpenCL)" rpm -q "${ROCM_PACKAGES[@]}"
}

distro_report_codecs() {
  item "Full ffmpeg" rpm -q ffmpeg
  item "GStreamer plugins" rpm -q gstreamer1-plugin-libav gstreamer1-plugins-bad-freeworld
}

distro_report_gaming() {
  if $GAMING_DEPS; then
    group "Gaming"
    item "32-bit graphics libraries for gaming" rpm -q "${STEAM_GPU[@]}"
    if $STEAM; then
      item "Steam" rpm -q steam
      item "Steam device rules" rpm -q steam-devices
    fi
    if $LUTRIS; then item "Lutris" rpm -q lutris; fi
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
    if $CORE; then item "Compiler toolchain" rpm -q gcc make cmake clang; fi
    if $PYTHON; then item "Python + pip" rpm -q python3 python3-pip python3-devel; fi
    if $NODE; then item "Node.js and npm" rpm -q nodejs npm; fi
    if $RUST; then
      item "Rust (rustup) default toolchain, Cargo, analyzer, Clippy and rustfmt" rust_components check
    fi
    if app_selected vscode; then item "VS Code" have code; fi
    if app_selected cursor; then item "Cursor" have cursor; fi
    if app_selected antigravity; then item "Antigravity" antigravity_app_ok; fi
    if app_selected claude; then item "Claude Code" have claude; fi
    if app_selected opencode; then item "OpenCode" have opencode; fi
    if app_selected codex; then item "Codex CLI" have codex; fi
    if app_selected agy; then item "Antigravity CLI" have agy; fi
  fi
}

# Fedora guide hooks -------------------------------------------------------
distro_guide_drivers() {
  case $GPU in
    nvidia) cat <<'EOF'
After a kernel or driver update, the module is rebuilt in the background, which
takes a few minutes. Before rebooting, confirm it finished by running the
--check command from the top of this file.
"Matching module for the newest kernel" must say OK.

After reboot, run bash linux-setup.sh --health. Check PCI binding, the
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
The AMD driver is part of the kernel (amdgpu) and of Mesa, so it updates with
the rest of the system and nothing is rebuilt. Flatpak apps bring their own Mesa
and update with: flatpak update

The full-codec video driver (mesa-va-drivers-freeworld) comes from RPM Fusion
and must match the Mesa version exactly. After a Mesa update RPM Fusion can be a
day or two behind. If the versions conflict, retry after the next repo sync.
Check Vulkan devices with vulkaninfo --summary and video codecs with vainfo.
Use --rocm to add AMD compute support.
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
On standard Fedora with the stock kernel and grubby, run separately
  bash linux-setup.sh --check --eac
  bash linux-setup.sh --eac
Review the proposed boot arguments. Confirm only if you accept the effects.
Reboot, then run the first command again. These commands skip normal setup.

Epic requires lockdown=integrity, iommu.passthrough=0, intel_iommu=on and
sysctl.kernel.kexec_load_disabled=1 on the command line, including on AMD.
Setup changes current entries separately and leaves boot defaults alone.
Check new kernels again. Lockdown can affect hibernation, hardware tools,
PCI passthrough, unsigned modules and kdump. Locally signed NVIDIA drivers
or custom keys can prevent approval. Prefer Fedora's signed AMD driver.

Keep fedora-eac-args.txt here, even after a partial change. To undo, run
  bash linux-setup.sh --undo-eac
Reboot again. This removes recorded additions from tracked entries.
Check later kernels separately. For conflicting entries, review
  sudo grubby --info=ALL
EOF
}

distro_guide_undo() {
  cat <<'EOF'
The dev setup may add vscode.repo and cursor.repo in /etc/yum.repos.d/.
Remove only the files setup added if you stop using those repositories.
EOF
}

distro_guide_dev() { :; }

# Fedora preflight, inventory and installation -----------------------------
distro_preflight() {
  if ! timeout 8 getent ahosts mirrors.fedoraproject.org >/dev/null 2>&1; then
    note "Could not resolve mirrors.fedoraproject.org. Check your connection or local mirror."
  fi
  if have pgrep && pgrep -x 'dnf|dnf5|rpm' >/dev/null; then
    echo "Another package tool is running. Wait for it to finish." >&2
    return 1
  fi
}

package_inventory() {
  rpm -qa --qf '%{NAME}.%{ARCH} %{EPOCHNUM}:%{VERSION}-%{RELEASE}\n' |
    LC_ALL=C sort -V | awk '{latest[$1]=$2} END {for (p in latest) print p,latest[p]}'
}

distro_pre_apply() { :; }

distro_update_system() {
  if $UPDATE; then
    step "Updating the system"
    sudo dnf upgrade --refresh -y
  fi
}

install_fedora_nvidia_driver() {
  local target_kernel
  step "Installing the NVIDIA driver and CUDA runtime"
  need_pkgs akmod-nvidia xorg-x11-drv-nvidia-cuda vulkan-tools
  # Keep dnf autoremove from ever taking the driver out (RPM Fusion's advice).
  sudo dnf mark user akmod-nvidia >/dev/null 2>&1 || true

  if ! kmod_for_newest; then
    target_kernel="$(newest_kernel)"
    [[ -n $target_kernel ]] || die "Cannot identify a kernel for akmods."
    need_pkgs "kernel-devel-$target_kernel"
    step "Building the NVIDIA kernel module (can take a few minutes)"
    sudo akmods --force --kernels "$target_kernel"
  fi
  enable_nvidia_power_services
  if kmod_for_newest; then
    echo "NVIDIA module built: version $(modinfo -k "$(newest_kernel)" -F version nvidia)"
  else
    echo "WARNING: missing or mismatched module. Verify the newest kernel before reboot."
  fi
}

distro_install_repos_and_gpu() {
  local fed
  if fedora_needs_rpmfusion; then
    step "Enabling RPM Fusion"
    if rpm -q rpmfusion-free-release rpmfusion-nonfree-release >/dev/null 2>&1; then
      skip "RPM Fusion repos"
    else
      fed="$(rpm -E %fedora)"
      sudo dnf install -y \
        "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${fed}.noarch.rpm" \
        "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${fed}.noarch.rpm"
    fi
  fi

  if $ONLY_APPS; then return 0; fi

  case $GPU in
    nvidia)
      need_pkgs mokutil
      if secure_boot_on; then
        if mok_enrolled; then
          skip "Secure Boot signing key"
        elif mok_queued; then
          echo "The akmods key is pending. Verify the key before enrolling it at reboot."
          mark_mok_pending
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
          mark_mok_pending
        fi
      fi
      install_fedora_nvidia_driver
      ;;
    amd)
      step "Installing AMD firmware, Mesa and Vulkan"
      need_pkgs amd-gpu-firmware mesa-dri-drivers.x86_64 mesa-vulkan-drivers.x86_64 vulkan-tools
      ;;
    intel)
      step "Installing Intel Mesa and Vulkan"
      need_pkgs mesa-dri-drivers.x86_64 mesa-vulkan-drivers.x86_64 vulkan-tools
      ;;
    *)
      step "Graphics driver"
      echo "No NVIDIA, AMD or Intel card found, so Fedora's Mesa driver stays as it is."
      ;;
  esac
}

distro_install_codecs() {
  step "Installing full codecs and video acceleration"
  if rpm -q ffmpeg-free >/dev/null 2>&1; then
    note "Review package removals before accepting the codec swap."
    sudo dnf swap ffmpeg-free ffmpeg --allowerasing
  fi
  need_pkgs ffmpeg gstreamer1-plugin-libav gstreamer1-plugins-bad-freeworld libva-utils
  case $GPU in
    nvidia)
      need_pkgs libva-nvidia-driver.x86_64 vdpauinfo
      if $GAMING_DEPS; then need_pkgs libva-nvidia-driver.i686; fi
      ;;
    amd)
      if rpm -q "${VA_PACKAGES[@]}" >/dev/null 2>&1; then
        skip "mesa-va-drivers-freeworld"
      else
        note "Review package removals before accepting the Mesa codec transaction."
        sudo dnf install --allowerasing "${VA_PACKAGES[@]}"
      fi
      ;;
    intel)
      need_pkgs "${VA_PACKAGES[@]}"
      ;;
  esac
}

distro_install_gaming() {
  if ! $GAMING_DEPS; then return 0; fi
  step "Installing gaming dependencies and apps"
  need_pkgs "${STEAM_GPU[@]}"
  if $STEAM; then need_pkgs steam steam-devices; fi
  if $LUTRIS; then
    if rpm -q lutris >/dev/null 2>&1; then
      skip "Lutris"
    else
      sudo dnf install -y --setopt=install_weak_deps=False lutris
    fi
  fi
  if $PROTONPLUS; then
    if protonplus_ok; then
      skip "ProtonPlus"
    else
      need_flatpaks com.vysp3r.ProtonPlus
    fi
  fi
}

distro_install_apps_and_dev() {
  if app_selected firefox; then
    if app_ok org.mozilla.firefox firefox; then skip "Firefox"
    elif $FLATPAK; then need_flatpaks org.mozilla.firefox
    else need_pkgs firefox; fi
  fi
  if app_selected chromium; then
    if app_ok org.chromium.Chromium chromium; then skip "Chromium"
    elif $FLATPAK; then need_flatpaks org.chromium.Chromium
    else need_pkgs chromium; fi
  fi
  if app_selected discord; then
    if app_ok com.discordapp.Discord discord; then skip "Discord"
    else need_flatpaks com.discordapp.Discord; fi
  fi
  if app_selected obs; then
    if app_ok com.obsproject.Studio obs-studio; then skip "OBS Studio"
    elif $FLATPAK; then need_flatpaks com.obsproject.Studio
    else need_pkgs obs-studio; fi
  fi
  if app_selected vlc; then
    if app_ok org.videolan.VLC vlc; then skip "VLC"
    elif $FLATPAK; then need_flatpaks org.videolan.VLC
    else need_pkgs vlc; fi
  fi
  if $PYTHON; then need_pkgs python3 python3-pip python3-devel; fi
  if $NODE; then need_pkgs nodejs npm; fi
  if $CORE; then
    step "Installing dev tools"
    if rpm -q make gcc patch >/dev/null 2>&1; then
      skip "development-tools group"
    else
      sudo dnf group install -y development-tools
    fi
    need_pkgs git git-lfs gcc-c++ clang cmake ninja-build jq ripgrep fd-find curl wget unzip
    git lfs install --skip-repo >/dev/null
  fi
  if $RUST; then
    need_pkgs curl gcc
    install_rustup_verified
  fi
  if app_selected vscode; then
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
  if app_selected cursor; then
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
  if app_selected antigravity; then
    step "Installing Antigravity"
    if antigravity_app_ok; then
      skip "Antigravity"
    else
      note "Install Antigravity App from https://antigravity.google/download (auto-updating Linux AppImage)."
      mark_manual
    fi
  fi
}
