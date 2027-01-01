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

# Installs only the packages that are missing. Name the arch where it matters:
# "gamemode" alone counts as present when only gamemode.i686 is installed.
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

distro_has_legacy_nvidia_pkg() {
  rpm -qa --qf '%{NAME}\n' 2>/dev/null |
    grep -E '^([ak]+mod-nvidia|xorg-x11-drv-nvidia)-[0-9]+xx' >/dev/null
}

distro_init_gpu() {
  STEAM_GPU=(mesa-dri-drivers.i686 mesa-vulkan-drivers.i686)
  VA_PACKAGES=()
  ROCM_PACKAGES=()
  case $GPU in
    nvidia)
      GPU_LABEL="NVIDIA (${NVIDIA_PCI[*]})"
      STEAM_GPU=(xorg-x11-drv-nvidia-libs.i686)
      ;;
    amd)
      GPU_LABEL="AMD"
      if [[ -n $RADEON_PCI ]]; then GPU_LABEL="AMD Navi 48 ($RADEON_PCI)"; fi
      VA_PACKAGES=(mesa-va-drivers-freeworld.x86_64)
      if $GAMING; then VA_PACKAGES+=(mesa-va-drivers-freeworld.i686); fi
      ROCM_PACKAGES=(rocm-hip rocm-opencl rocminfo)
      ;;
    *)
      GPU_LABEL="no NVIDIA or AMD card found"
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

needs_flatpak_gl() {
  [[ $GPU == nvidia ]] && ! $ONLY_DRIVERS && { $FLATPAK || $HEROIC || $GAMING; }
}

distro_flatpak_desktop_ok() { return 0; }
distro_flatpak_desktop_integration() { :; }
distro_report_flatpak_extra() { :; }

# Fedora EAC v2 (grubby per-entry arguments and rollback) ------------------
# Epic's Fedora recipe includes intel_iommu=on on AMD as well.
# https://www.easy.ac/support/articles#linux-setup
EAC_ARGS=(lockdown=integrity iommu.passthrough=0 intel_iommu=on sysctl.kernel.kexec_load_disabled=1)
EAC_STATE="${SETUP_DIR:-.}/fedora-eac-args.txt"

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
  reset_counts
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

distro_handle_eac() {
  if [[ $MODE == check ]]; then eac_check; else eac_change; fi
}

# Fedora report hooks ------------------------------------------------------
distro_report_header() {
  printf ' %s, kernel %s\n' "$(cat /etc/fedora-release 2>/dev/null || echo "$OS_NAME")" "$(uname -r)"
  printf ' CPU: %s, graphics set up for: %s\n' "$(cpu_name)" "$GPU_LABEL"
}

distro_report_apps_prereqs() {
  if $ONLY_APPS && $STEAM; then
    item "RPM Fusion repos for Steam" rpm -q rpmfusion-free-release rpmfusion-nonfree-release
  fi
}

distro_report_base_and_gpu() {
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
}

distro_report_rocm() {
  item "ROCm runtime (HIP, OpenCL)" rpm -q "${ROCM_PACKAGES[@]}"
}

distro_report_codecs() {
  item "Full ffmpeg" rpm -q ffmpeg
  item "GStreamer plugins" rpm -q gstreamer1-plugin-libav gstreamer1-plugins-bad-freeworld
}

distro_report_dev_and_browsers() {
  if $CORE; then item "Compiler toolchain" rpm -q gcc make cmake clang; fi
  if $PYTHON; then item "Python + pip" rpm -q python3 python3-pip python3-devel; fi
  if $NODE; then item "Node.js and npm" rpm -q nodejs npm; fi
  if $RUST; then
    item "Rust (rustup) default toolchain, Cargo, analyzer, Clippy and rustfmt" rust_components check
  fi
  if $CONTAINERS; then item "Distrobox and Podman" rpm -q distrobox podman; fi
  if app_selected vscode; then item "VS Code" have code; fi
  if app_selected cursor; then item "Cursor" have cursor; fi
  if app_selected claude; then item "Claude Code" have claude; fi
  if app_selected opencode; then item "OpenCode" have opencode; fi
  if app_selected codex; then item "Codex CLI" have codex; fi
  if app_selected firefox; then item "Firefox" rpm -q firefox; fi
  if app_selected chromium; then item "Chromium" rpm -q chromium; fi
}

distro_report_gaming() {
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
}

distro_report_storage_extra() { :; }

distro_report_snapshots() {
  if root_btrfs; then
    group "Snapshots"
    item "snapper root config" test -e /etc/snapper/configs/root
    item "Snapshot before each dnf transaction" test -e /etc/dnf/libdnf5-plugins/actions.d/snapper.actions
    item "Btrfs Assistant" rpm -q btrfs-assistant
  else
    row INFO "Root is not Btrfs. Snapshot setup is skipped."
  fi
}

distro_report_optional_apps() {
  if $SUNSHINE; then item "Sunshine game streaming" rpm -q Sunshine
  else extra "Sunshine game streaming" "add with --sunshine" rpm -q Sunshine; fi
  if $SUNSHINE; then check_sunshine; fi
  if [[ -n $LAN ]]; then check_lan; fi
  if $LACT; then
    item "LACT GPU control" rpm -q lact
    item "LACT service running" systemctl -q is-active lactd 2>/dev/null
  else
    extra "LACT GPU control" "add with --lact" rpm -q lact
  fi
}

# Fedora guide hooks -------------------------------------------------------
distro_protontricks_cmd() {
  echo "flatpak run com.github.Matoking.protontricks --gui"
}

distro_guide_recorder_note() {
  if [[ $GPU == amd ]]; then
    cat <<'EOF'
On AMD it encodes through VA-API. H.264 and HEVC need the full-codec driver the
script installs (mesa-va-drivers-freeworld); stock Fedora Mesa omits them.
EOF
  fi
}

distro_guide_snapshots() {
  cat <<'EOF'
With --snapshots on Btrfs, Snapper takes root snapshots before dnf
transactions. To stop the hook, remove the script's file
/etc/dnf/libdnf5-plugins/actions.d/snapper.actions.
Setup installs Snapper first if needed. It takes a root snapshot before
the main upgrade. Installing Snapper itself is outside this protection.
EOF
}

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
Use --rocm to add AMD compute support to a named profile.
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
Sandboxed launchers such as Heroic Flatpak also need Epic's standalone EAC
helper from Epic's Flatpak section above.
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

distro_snapshots_and_update() {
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

  if $UPDATE; then
    step "Updating the system"
    sudo dnf upgrade --refresh -y
  fi
}

install_fedora_nvidia_driver() {
  local target_kernel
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
}

distro_install_repos_and_gpu() {
  local fed
  if $CODECS || $STEAM || { ! $ONLY_APPS && [[ $GPU == nvidia ]]; }; then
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
      need_pkgs amd-gpu-firmware mesa-dri-drivers.x86_64 mesa-vulkan-drivers.x86_64 \
        vulkan-tools nvtop
      ;;
    *)
      step "Graphics driver"
      echo "No NVIDIA or AMD card found, so Fedora's Mesa driver stays as it is."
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
      if $GAMING; then need_pkgs libva-nvidia-driver.i686; fi
      ;;
    amd)
      if rpm -q "${VA_PACKAGES[@]}" >/dev/null 2>&1; then
        skip "mesa-va-drivers-freeworld"
      else
        note "Review package removals before accepting the Mesa codec transaction."
        sudo dnf install --allowerasing "${VA_PACKAGES[@]}"
      fi
      ;;
  esac
}

distro_install_dev_and_browsers() {
  if app_selected firefox; then need_pkgs firefox; fi
  if app_selected chromium; then need_pkgs chromium; fi
  if $PYTHON; then need_pkgs python3 python3-pip python3-devel; fi
  if $NODE; then need_pkgs nodejs npm; fi
  if $CORE; then
    step "Installing dev tools"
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
}

distro_install_gaming() {
  if $STEAM; then
    step "Installing Steam and graphics libraries"
    need_pkgs steam steam-devices "${STEAM_GPU[@]}"
  fi
  if $GAMING; then
    step "Installing gaming tools"
    need_pkgs \
      gamemode.x86_64 gamemode.i686 mangohud.x86_64 mangohud.i686 gamescope \
      goverlay lsof
    if rpm -q lutris >/dev/null 2>&1; then
      skip "Lutris"
    else
      sudo dnf install -y --setopt=install_weak_deps=False lutris
    fi
  fi
  if $HEROIC || $GAMING; then
    flathub_ready
    if $HEROIC; then
      need_flatpaks com.heroicgameslauncher.hgl
      install_heroic_mangohud_layer
    fi
    if $GAMING; then
      need_flatpaks net.davidotek.pupgui2 \
        com.github.Matoking.protontricks \
        com.dec05eba.gpu_screen_recorder
    fi
  fi
  if $GAMING; then
    install_gamemode_group_and_dlss
  fi
}

distro_install_optional_apps() {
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
    if systemctl -q is-active lactd 2>/dev/null; then
      skip "LACT service"
    else
      sudo systemctl enable --now lactd
    fi
  fi
}
