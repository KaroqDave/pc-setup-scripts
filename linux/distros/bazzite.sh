# shellcheck shell=bash
# Bazzite (Fedora Atomic / Universal Blue) backend sourced after lib/common.sh.
# Bazzite ships graphics drivers, codecs, Flatpak + Flathub, Steam, Lutris and
# Homebrew pre-installed in its immutable image. Setup skips image-managed
# packages and only installs missing user-space apps (Flatpak, Homebrew, rustup).

distro_title() { echo BAZZITE; }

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
      GPU_LABEL="AMD"
      if [[ -n $RADEON_PCI ]]; then GPU_LABEL="AMD Navi 48 ($RADEON_PCI)"; fi
      ;;
    intel)
      GPU_LABEL="Intel"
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
  for pkg in "$@"; do
    brew list --formula "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
  done
  if (( ${#missing[@]} == 0 )); then
    skip "Homebrew packages ($*)"
  elif have brew; then
    brew install "${missing[@]}"
  else
    note "Homebrew (brew) not found. Enable Homebrew on Bazzite to install: ${missing[*]}"
    mark_manual
  fi
}

needs_flatpak_gl() {
  [[ $GPU == nvidia ]] && ! $ONLY_DRIVERS && { $FLATPAK || $PROTONPLUS || app_selected discord || flatpak_apps; }
}

distro_flatpak_desktop_ok() { return 0; }
distro_flatpak_desktop_integration() { :; }
distro_report_flatpak_extra() { :; }

# Bazzite EAC v2 (read-only prerequisite check) ----------------------------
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
  note "Bazzite is an immutable image. Setup does not edit kernel boot arguments."
  note "Follow https://www.easy.ac/support/articles#linux-setup for current requirements."
  (( N_MISSING == 0 ))
}

distro_handle_eac() {
  eac_check
}

# Bazzite report hooks -----------------------------------------------------
distro_report_header() {
  printf ' %s, kernel %s\n' "$OS_NAME" "$(uname -r)"
  printf ' CPU: %s, graphics set up for: %s\n' "$(cpu_name)" "$GPU_LABEL"
}

distro_report_apps_prereqs() { :; }

distro_report_base_and_gpu() {
  group "Base system (Bazzite image)"
  row INFO "Drivers, 32-bit gaming libraries and codecs are managed by the Bazzite image"
  if secure_boot_on; then row INFO "Secure Boot: on"; else row INFO "Secure Boot: off"; fi
  case $GPU in
    nvidia)
      group "NVIDIA ($(nv_installed_version))"
      nvidia_runtime
      ;;
    amd)
      group "AMD graphics (Bazzite image)"
      if [[ -n $RADEON_PCI ]]; then
        item "Navi 48 bound to amdgpu" test -d "/sys/bus/pci/drivers/amdgpu/$RADEON_PCI"
      else
        item "amdgpu kernel driver loaded" test -d /sys/module/amdgpu
      fi
      ;;
    intel)
      group "Intel graphics (Bazzite image)"
      pass "Intel Mesa and Vulkan included in Bazzite image"
      ;;
    *)
      group "Graphics"
      row INFO "Managed by Bazzite image"
      ;;
  esac
}

distro_report_rocm() {
  row INFO "Use a Bazzite/Distrobox container or ujust for ROCm on immutable images."
}

distro_report_codecs() {
  pass "Media codecs included in Bazzite image"
}

distro_report_gaming() {
  if $GAMING_DEPS; then
    group "Gaming"
    pass "32-bit graphics libraries included in Bazzite image"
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
  if $CORE || $PYTHON || $NODE || $RUST || app_selected vscode || app_selected cursor || app_selected claude || app_selected opencode || app_selected codex; then
    group "Development"
    if $CORE; then item "CLI dev tools (git, gh, cmake, ninja, rg, fd, jq)" bazzite_brew_ok git gh cmake ninja rg fd jq; fi
    if $PYTHON; then item "Python" have python3; fi
    if $NODE; then item "Node.js and npm" bazzite_brew_ok node npm; fi
    if $RUST; then
      item "Rust (rustup) default toolchain, Cargo, analyzer, Clippy and rustfmt" rust_components check
    fi
    if app_selected vscode; then item "VS Code" bazzite_app_ok code com.visualstudio.code; fi
    if app_selected cursor; then item "Cursor" have cursor; fi
    if app_selected claude; then item "Claude Code" have claude; fi
    if app_selected opencode; then item "OpenCode" have opencode; fi
    if app_selected codex; then item "Codex CLI" have codex; fi
  fi
}

# Bazzite guide hooks ------------------------------------------------------
distro_guide_drivers() {
  cat <<'EOF'
Bazzite ships graphics drivers (NVIDIA, AMD or Intel), Vulkan, 32-bit gaming
libraries and codecs directly in the OS image. Keep everything updated with:
  ujust update
Reboot after image updates to activate the new deployment. Use rpm-ostree
rollback if you ever need the previous deployment.
EOF
}

distro_guide_eac() {
  cat <<'EOF'
Run a read-only prerequisite check on Bazzite with:
  bash linux-setup.sh --check --eac
Bazzite is an immutable image, so setup does not edit kernel boot arguments.
EOF
}

distro_guide_dev() {
  cat <<'EOF'
On Bazzite, setup installs CLI dev tools through Homebrew (brew) and desktop
apps through Flathub (Flatpak) so the immutable base image stays clean without
rpm-ostree package layering.
EOF
}

distro_guide_undo() {
  cat <<'EOF'
Remove Flatpak apps with flatpak uninstall <id> and Homebrew packages with
brew uninstall <formula>. The base Bazzite OS image is untouched.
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
    step "Updating Bazzite and Flatpaks"
    if have ujust; then
      ujust update
    else
      if have rpm-ostree; then rpm-ostree upgrade; fi
      if have flatpak; then flatpak update -y; fi
    fi
  fi
}

distro_install_repos_and_gpu() {
  if $ONLY_APPS; then return 0; fi
  skip "Graphics drivers and system stack (managed by Bazzite image)"
}

distro_install_codecs() {
  skip "Media codecs (included in Bazzite image)"
}

distro_install_gaming() {
  if ! $GAMING_DEPS; then return 0; fi
  step "Checking gaming apps (skipping pre-installed Bazzite apps)"
  skip "32-bit gaming graphics libraries (included in Bazzite image)"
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
}
