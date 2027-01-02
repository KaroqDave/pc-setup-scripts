# shellcheck shell=bash
# Bazzite and Fedora Atomic (Silverblue / Kinoite) backend sourced after lib/common.sh.
# Immutable Fedora Atomic images keep base OS packages separate from user apps.
# Bazzite ships GPU drivers, codecs, Flatpak + Flathub, Steam, Lutris and Homebrew
# pre-installed; stock Silverblue/Kinoite install desktop apps from Flathub and
# CLI dev tools via Homebrew (brew) without rpm-ostree layering.

# Homebrew lives under /home/linuxbrew/.linuxbrew/bin; add it if present so
# non-login shells still detect brew and installed CLI dev tools.
if [[ -d /home/linuxbrew/.linuxbrew/bin && ":$PATH:" != *":/home/linuxbrew/.linuxbrew/bin:"* ]]; then
  export PATH="/home/linuxbrew/.linuxbrew/bin:$PATH"
fi

is_bazzite() { [[ $OS_ID == bazzite ]]; }

distro_title() {
  case "$OS_ID" in
    bazzite)    echo BAZZITE ;;
    silverblue) echo "FEDORA SILVERBLUE" ;;
    kinoite)    echo "FEDORA KINOITE" ;;
    *)          echo "FEDORA ATOMIC" ;;
  esac
}

pkg_ok() {
  local p
  for p in "$@"; do
    rpm -q "$p" >/dev/null 2>&1 || return 1
  done
}

# Bazzite is immutable: never run dnf or layer packages unnecessarily.
need_pkgs() {
  local missing=() p
  for p in "$@"; do
    have "$p" || pkg_ok "$p" || missing+=("$p")
  done
  if (( ${#missing[@]} == 0 )); then
    skip "image tools ($*)"
  else
    note "Bazzite manages base packages in its OS image (missing: ${missing[*]})."
  fi
}

distro_try_repo_pkg() { return 1; }

distro_has_legacy_nvidia_pkg() {
  rpm -qa --qf '%{NAME}\n' 2>/dev/null |
    grep -E '^([ak]+mod-nvidia|xorg-x11-drv-nvidia)-[0-9]+xx' >/dev/null
}

nv_installed_version() {
  rpm -q --qf '%{VERSION}' xorg-x11-drv-nvidia 2>/dev/null ||
    cat /sys/module/nvidia/version 2>/dev/null || true
}

distro_init_gpu() {
  case $GPU in
    nvidia)
      GPU_LABEL="NVIDIA (${NVIDIA_PCI[*]})"
      ;;
    amd)
      if [[ -n $RADEON_PCI ]]; then GPU_LABEL="AMD Radeon ($RADEON_PCI)"
      elif (( ${#AMD_PCI[@]} )); then GPU_LABEL="AMD (${AMD_PCI[*]})"
      else GPU_LABEL="AMD"; fi
      ;;
    intel)
      if (( ${#INTEL_PCI[@]} )); then GPU_LABEL="Intel (${INTEL_PCI[*]})"; else GPU_LABEL="Intel"; fi
      ;;
    *)
      GPU_LABEL="no NVIDIA, AMD or Intel card found"
      ;;
  esac
}

secure_boot_on() {
  if have mokutil; then
    [[ "$(LC_ALL=C mokutil --sb-state 2>/dev/null)" == *"SecureBoot enabled"* ]]
  else
    efi_secure_boot_on
  fi
}

bazzite_app_ok() {
  local cmd="$1" fp="$2"
  have "$cmd" || { have flatpak && flatpak info "$fp" >/dev/null 2>&1; }
}

steam_ok()      { bazzite_app_ok steam com.valvesoftware.Steam; }
lutris_ok()     { bazzite_app_ok lutris net.lutris.Lutris; }
protonplus_ok() { bazzite_app_ok protonplus com.vysp3r.ProtonPlus; }

bazzite_need_flatpak_app() {
  local label="$1" cmd="$2" fp="$3"
  if bazzite_app_ok "$cmd" "$fp"; then
    skip "$label"
  else
    need_flatpaks "$fp"
  fi
}

bazzite_brew_ok() {
  local c
  for c in "$@"; do have "$c" || return 1; done
}

bazzite_brew_install() {
  local pkg missing=()
  if ! have brew; then
    note "Homebrew (brew) not found. Enable Homebrew on Bazzite to install: $*"
    mark_manual
    return 0
  fi
  for pkg in "$@"; do
    brew list --formula "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
  done
  if (( ${#missing[@]} == 0 )); then
    skip "Homebrew packages ($*)"
  else
    brew install "${missing[@]}"
  fi
}

needs_flatpak_gl() {
  [[ $GPU == nvidia ]] && ! $ONLY_DRIVERS && { $FLATPAK || $PROTONPLUS || app_selected discord || flatpak_apps; }
}

distro_flatpak_desktop_ok() { return 0; }
distro_flatpak_desktop_integration() { :; }
distro_report_flatpak_extra() { :; }

# Immutable Fedora Atomic EAC v2 (rpm-ostree kargs; + ujust on Bazzite) ----
EAC_STATE="${SETUP_DIR:-.}/${OS_ID:-bazzite}-eac-args.txt"

eac_prereqs() {
  local nv_signer=""
  item "Secure Boot enabled" eac_secure_boot_ok
  item "TPM 2.0 (AMD fTPM or Intel PTT)" grep -qx 2 /sys/class/tpm/tpm0/tpm_version_major
  item "IOMMU (AMD-Vi or VT-d)" compgen -G '/sys/class/iommu/*'
  eac_audit_taint_and_mok
  if ! is_bazzite && [[ $GPU == nvidia && $MODE == check ]]; then
    nv_signer="$(modinfo -k "$(uname -r)" -F signer nvidia 2>/dev/null || true)"
    if [[ -z $nv_signer || $nv_signer != *Fedora* ]]; then
      row INFO "NVIDIA module signer (${nv_signer:-unsigned}): local akmods MOK keys can be rejected by Epic EAC v2."
    fi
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
  local staged=""
  reset_counts
  group "Easy Anti-Cheat Linux v2 ($(distro_title) current boot)"
  eac_prereqs
  if have rpm-ostree; then
    staged="$(rpm-ostree kargs 2>/dev/null || true)"
  fi
  eac_runtime_verify "$staged"
  if (( N_REBOOT > 0 )); then
    note "EAC kargs are staged in the pending rpm-ostree deployment. Reboot, then re-run --check --eac."
  fi
  if is_bazzite && have ujust; then
    group "Bazzite ujust check-anticheat"
    ujust check-anticheat || true
  fi
  if is_bazzite; then
    note "Use ujust enroll-secure-boot-key if Bazzite Secure Boot keys are not enrolled."
    note "Official Bazzite docs advise against Secure Boot / lockdown on Steam Deck."
  fi
  note "Follow https://www.easy.ac/support/articles#linux-setup for current requirements."
  (( N_MISSING == 0 ))
}

eac_boot() {
  echo "$(distro_title) applies EAC kargs to the immutable rpm-ostree deployment."
  echo "Simply reboot normally and verify with: bash linux-setup.sh --check --eac"
  return 0
}

eac_change() {
  local current arg answer
  local -a records=() cmd=()
  if ! have rpm-ostree; then
    echo "Bazzite EAC configuration requires rpm-ostree." >&2
    exit 1
  fi
  if [[ -L $EAC_STATE || ( -e $EAC_STATE && ! -f $EAC_STATE ) ]]; then
    echo "Unsafe state path: $EAC_STATE" >&2
    exit 1
  fi
  if [[ $EAC == undo ]]; then
    if [[ ! -s $EAC_STATE ]]; then
      echo "No recorded Bazzite EAC changes in this folder." >&2
      exit 1
    fi
    mapfile -t records < "$EAC_STATE"
    for arg in "${records[@]}"; do
      if [[ -z $arg || $arg == *[[:space:]]* || " ${EAC_ARGS[*]} " != *" $arg "* ]]; then
        echo "Invalid EAC record. Review $EAC_STATE." >&2
        exit 1
      fi
    done
    current="$(rpm-ostree kargs)" || die "Cannot read current rpm-ostree kargs."
    eac_options "$current" || die "Conflicting kargs found. Review rpm-ostree kargs manually."
    for arg in "${records[@]}"; do
      if [[ " ${EAC_MISSING[*]} " != *" $arg "* ]]; then
        cmd+=("--delete-if-present=$arg")
      fi
    done
    if (( ! ${#cmd[@]} )); then
      rm -- "$EAC_STATE"
      skip "Recorded EAC kargs already absent"
      return
    fi
    printf 'Will remove Bazzite kargs: %s\n' "${records[*]}"
    note "Have disk recovery keys and a working backup before changing boot settings."
    if ! read -r -p "Continue? [y/N] " answer || [[ $answer != [yY] ]]; then
      echo "Cancelled. No changes made."
      exit 1
    fi
    sudo rpm-ostree kargs "${cmd[@]}" || die "rpm-ostree kargs failed. Keep $EAC_STATE."
    current="$(rpm-ostree kargs)" || die "Cannot verify rpm-ostree kargs. Keep $EAC_STATE."
    eac_options "$current" || die "Cannot verify kargs after removal. Keep $EAC_STATE."
    for arg in "${records[@]}"; do
      if [[ " ${EAC_MISSING[*]} " != *" $arg "* ]]; then
        die "Rollback incomplete for $arg. Keep $EAC_STATE."
      fi
    done
    rm -- "$EAC_STATE"
    note "Reboot to finish undoing the recorded Bazzite EAC kargs."
    return
  fi

  reset_counts
  eac_prereqs
  if (( N_MISSING )); then
    echo "Resolve the missing prerequisites first. Boot settings left alone." >&2
    exit 1
  fi
  if [[ -e $EAC_STATE ]]; then
    echo "Review $EAC_STATE or run --undo-eac before making further changes." >&2
    exit 1
  fi
  current="$(rpm-ostree kargs)" || die "Cannot read current rpm-ostree kargs."
  eac_options "$current" || die "Conflicting kargs found. Review rpm-ostree kargs before retrying."
  if (( ! ${#EAC_MISSING[@]} )); then
    skip "Bazzite EAC kargs. Reboot and run --check --eac"
    return
  fi
  for arg in "${EAC_MISSING[@]}"; do
    cmd+=("--append-if-missing=$arg")
  done
  printf 'Will append %s kargs: %s\n' "$(distro_title)" "${EAC_MISSING[*]}"
  note "Lockdown can block unsigned drivers, hibernation and some tuning tools."
  if is_bazzite; then
    note "Official Bazzite guidance advises against Secure Boot / lockdown on Steam Deck."
  fi
  note "Have disk recovery keys and a working backup before changing boot settings."
  if ! read -r -p "Continue? [y/N] " answer || [[ $answer != [yY] ]]; then
    echo "Cancelled. No changes made."
    exit 1
  fi
  (umask 077; set -C; printf '%s\n' "${EAC_MISSING[@]}" > "$EAC_STATE")
  sudo rpm-ostree kargs "${cmd[@]}" || die "rpm-ostree kargs failed. Keep $EAC_STATE."
  current="$(rpm-ostree kargs)" || die "Cannot verify rpm-ostree kargs. Keep $EAC_STATE."
  eac_options "$current" || die "Cannot verify kargs after update. Keep $EAC_STATE."
  if (( ${#EAC_MISSING[@]} )); then
    die "Could not verify all kargs (${EAC_MISSING[*]}). Keep $EAC_STATE."
  fi
  note "Keep $EAC_STATE for --undo-eac. Reboot, then run ujust check-anticheat or --check --eac."
}

distro_handle_eac() {
  if [[ $MODE == check ]]; then eac_check
  elif [[ $EAC == boot ]]; then eac_boot
  else eac_change; fi
}

# Bazzite report hooks -----------------------------------------------------
distro_report_header() {
  printf ' %s, kernel %s\n' "$OS_NAME" "$(uname -r)"
  printf ' CPU: %s, graphics set up for: %s\n' "$(cpu_name)" "$GPU_LABEL"
}

distro_report_apps_prereqs() { :; }

distro_report_base_and_gpu() {
  if is_bazzite; then
    group "Base system (Bazzite image)"
    row INFO "Drivers, 32-bit gaming libraries and codecs are managed by the Bazzite image"
  else
    group "Base system ($OS_NAME immutable image)"
    row INFO "Base OS managed by rpm-ostree; desktop apps use Flathub and CLI tools use Homebrew"
  fi
  if secure_boot_on; then row INFO "Secure Boot: on"; else row INFO "Secure Boot: off"; fi
  case $GPU in
    nvidia)
      group "NVIDIA ($(nv_installed_version))"
      nvidia_runtime
      if ! is_bazzite && [[ -z $(nv_installed_version) ]]; then
        row INFO "Layer NVIDIA via RPM Fusion on Fedora Atomic: rpm-ostree install akmod-nvidia xorg-x11-drv-nvidia-cuda"
      fi
      ;;
    amd)
      group "AMD graphics ($(distro_title) image)"
      if [[ -n $RADEON_PCI ]]; then
        item "Discrete AMD GPU ($RADEON_PCI) bound to amdgpu" test -d "/sys/bus/pci/drivers/amdgpu/$RADEON_PCI"
      else
        item "amdgpu kernel driver loaded" test -d /sys/module/amdgpu
      fi
      ;;
    intel)
      group "Intel graphics ($(distro_title) image)"
      if [[ -d /sys/module/xe || -d /sys/module/i915 ]]; then
        pass "Intel kernel driver loaded (xe/i915)"
      else
        row INFO "Intel Mesa and Vulkan included in $(distro_title) image"
      fi
      ;;
    *)
      group "Graphics"
      row INFO "Managed by $(distro_title) image"
      ;;
  esac
}

distro_report_rocm() {
  row INFO "Use a Distrobox/Toolbox container for ROCm on immutable images."
}

distro_report_codecs() {
  if is_bazzite; then
    pass "Media codecs included in Bazzite image"
  else
    row INFO "Flatpak apps bundle codecs; layer RPM Fusion codecs only if needed for native apps"
  fi
}

distro_report_gaming() {
  if $GAMING_DEPS; then
    group "Gaming"
    if is_bazzite; then
      pass "32-bit graphics libraries included in Bazzite image"
    else
      pass "32-bit graphics runtime handled by Flathub (Flatpak)"
    fi
    if $STEAM; then item "Steam" steam_ok; fi
    if $LUTRIS; then item "Lutris" lutris_ok; fi
    if $PROTONPLUS; then item "ProtonPlus" protonplus_ok; fi
  fi
}

distro_report_apps_and_dev() {
  if app_selected firefox || app_selected chromium || app_selected discord || app_selected obs || app_selected vlc; then
    group "Browsers & Apps"
    if app_selected firefox; then item "Firefox" bazzite_app_ok firefox org.mozilla.firefox; fi
    if app_selected chromium; then item "Chromium" bazzite_app_ok chromium org.chromium.Chromium; fi
    if app_selected discord; then item "Discord" bazzite_app_ok discord com.discordapp.Discord; fi
    if app_selected obs; then item "OBS Studio" bazzite_app_ok obs com.obsproject.Studio; fi
    if app_selected vlc; then item "VLC" bazzite_app_ok vlc org.videolan.VLC; fi
  fi
  if $CORE || $PYTHON || $NODE || $RUST || app_selected vscode || app_selected cursor || app_selected antigravity || app_selected claude || app_selected opencode || app_selected codex || app_selected agy; then
    group "Development"
    if $CORE; then item "CLI dev tools (git, gh, cmake, ninja, rg, fd, jq)" bazzite_brew_ok git gh cmake ninja rg fd jq; fi
    if $PYTHON; then item "Python" have python3; fi
    if $NODE; then item "Node.js and npm" bazzite_brew_ok node npm; fi
    if $RUST; then
      item "Rust (rustup) default toolchain, Cargo, analyzer, Clippy and rustfmt" rust_components check
    fi
    if app_selected vscode; then item "VS Code" bazzite_app_ok code com.visualstudio.code; fi
    if app_selected cursor; then item "Cursor" have cursor; fi
    if app_selected antigravity; then item "Antigravity" antigravity_app_ok; fi
    if app_selected claude; then item "Claude Code" have claude; fi
    if app_selected opencode; then item "OpenCode" have opencode; fi
    if app_selected codex; then item "Codex CLI" have codex; fi
    if app_selected agy; then item "Antigravity CLI" have agy; fi
  fi
}

# Bazzite guide hooks ------------------------------------------------------
distro_guide_drivers() {
  if is_bazzite; then
    cat <<'EOF'
Bazzite ships graphics drivers (NVIDIA, AMD or Intel), Vulkan, 32-bit gaming
libraries and codecs directly in the OS image. Keep everything updated with:
  ujust update
Reboot after image updates to activate the new deployment. Use rpm-ostree
rollback if you ever need the previous deployment.
EOF
  else
    cat <<'EOF'
Fedora Atomic (Silverblue / Kinoite) manages the base OS image with rpm-ostree
and includes AMD and Intel Mesa/Vulkan drivers in the image. Update with:
  rpm-ostree upgrade && flatpak update
On NVIDIA GPUs, layer RPM Fusion drivers if needed and reboot. Use rpm-ostree
rollback if you ever need the previous deployment.
EOF
  fi
}

distro_guide_eac() {
  if is_bazzite; then
    cat <<'EOF'
Bazzite includes ujust check-anticheat and rpm-ostree kargs management:
  bash linux-setup.sh --check --eac   (checks runtime state + ujust check-anticheat)
  bash linux-setup.sh --eac           (appends missing EAC kargs via rpm-ostree)
  bash linux-setup.sh --undo-eac      (removes recorded kargs in bazzite-eac-args.txt)
Enroll Bazzite's Secure Boot key if needed with: ujust enroll-secure-boot-key
Avoid enabling Secure Boot or kernel lockdown on Steam Deck handhelds.
EOF
  else
    cat <<EOF
$(distro_title) manages kernel arguments through rpm-ostree kargs:
  bash linux-setup.sh --check --eac   (checks Secure Boot, TPM 2.0, IOMMU and kargs)
  bash linux-setup.sh --eac           (appends missing EAC kargs via rpm-ostree)
  bash linux-setup.sh --undo-eac      (removes recorded kargs in ${OS_ID}-eac-args.txt)
EOF
  fi
}

distro_guide_dev() {
  cat <<EOF
On $(distro_title), setup installs CLI dev tools through Homebrew (brew) and
desktop apps through Flathub (Flatpak) so the immutable base image stays clean
without rpm-ostree package layering.
EOF
}

distro_guide_undo() {
  cat <<EOF
Remove Flatpak apps with flatpak uninstall <id> and Homebrew packages with
brew uninstall <formula>. The base $(distro_title) OS image is untouched.
EOF
}

# Bazzite preflight, inventory and installation ----------------------------
distro_preflight() {
  if ! timeout 8 getent ahosts dl.flathub.org >/dev/null 2>&1; then
    note "Could not resolve dl.flathub.org. Check your connection."
  fi
}

package_inventory() {
  if have flatpak; then
    flatpak list --app --columns=application,version 2>/dev/null | awk 'NF { print $1, ($2 ? $2 : "installed") }'
  fi
}

distro_pre_apply() { :; }

distro_update_system() {
  if $UPDATE; then
    step "Updating $(distro_title) and Flatpaks"
    if is_bazzite && have ujust; then
      ujust update
    else
      if have rpm-ostree; then rpm-ostree upgrade; fi
      if have flatpak; then flatpak update -y; fi
    fi
  fi
}

distro_install_repos_and_gpu() {
  if $ONLY_APPS; then return 0; fi
  if is_bazzite; then
    skip "Graphics drivers and system stack (managed by Bazzite image)"
  elif [[ $GPU == nvidia && -z $(nv_installed_version) ]]; then
    note "On $OS_NAME, layer NVIDIA drivers via RPM Fusion with rpm-ostree install akmod-nvidia xorg-x11-drv-nvidia-cuda and reboot."
    mark_manual
  else
    skip "Graphics drivers and base image (managed by rpm-ostree)"
  fi
}

distro_install_codecs() {
  if is_bazzite; then
    skip "Media codecs (included in Bazzite image)"
  else
    skip "Media codecs (handled via Flatpak runtimes on Fedora Atomic)"
  fi
}

distro_install_gaming() {
  if ! $GAMING_DEPS; then return 0; fi
  if is_bazzite; then
    step "Checking gaming apps (skipping pre-installed Bazzite apps)"
    skip "32-bit gaming graphics libraries (included in Bazzite image)"
  else
    step "Installing gaming apps from Flathub"
    skip "32-bit gaming graphics runtime (bundled by Flathub)"
  fi
  if $STEAM; then bazzite_need_flatpak_app "Steam" steam com.valvesoftware.Steam; fi
  if $LUTRIS; then bazzite_need_flatpak_app "Lutris" lutris net.lutris.Lutris; fi
  if $PROTONPLUS; then bazzite_need_flatpak_app "ProtonPlus" protonplus com.vysp3r.ProtonPlus; fi
}

distro_install_apps_and_dev() {
  if app_selected firefox; then bazzite_need_flatpak_app "Firefox" firefox org.mozilla.firefox; fi
  if app_selected chromium; then bazzite_need_flatpak_app "Chromium" chromium org.chromium.Chromium; fi
  if app_selected discord; then bazzite_need_flatpak_app "Discord" discord com.discordapp.Discord; fi
  if app_selected obs; then bazzite_need_flatpak_app "OBS Studio" obs com.obsproject.Studio; fi
  if app_selected vlc; then bazzite_need_flatpak_app "VLC" vlc org.videolan.VLC; fi
  if $CORE; then
    step "Installing CLI dev tools via Homebrew"
    bazzite_brew_install git gh cmake ninja ripgrep fd jq
  fi
  if $PYTHON; then
    if have python3; then skip "Python"
    else bazzite_brew_install python; fi
  fi
  if $NODE; then
    if bazzite_brew_ok node npm; then skip "Node.js"
    else bazzite_brew_install node; fi
  fi
  if $RUST; then install_rustup_verified; fi
  if app_selected vscode; then bazzite_need_flatpak_app "VS Code" code com.visualstudio.code; fi
  if app_selected cursor; then
    if have cursor; then skip "Cursor"
    else
      note "Install Cursor from https://cursor.com (AppImage/user install on Bazzite)."
      mark_manual
    fi
  fi
  if app_selected antigravity; then
    if antigravity_app_ok; then skip "Antigravity"
    else
      note "Install Antigravity App from https://antigravity.google/download (auto-updating Linux AppImage)."
      mark_manual
    fi
  fi
}
