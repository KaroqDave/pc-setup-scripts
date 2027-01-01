#!/usr/bin/env bash
# Test shared Linux core and Fedora, CachyOS and Ubuntu/Kubuntu backends with
# simulated installers, package tools and firewall commands.
set -euo pipefail
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
cd "$(dirname "$0")/.."

# 1. Unit tests on shared helpers and each distro's NVIDIA and snapshot logic.
for os in fedora cachyos ubuntu; do
  (
    OS_ID="$os"
    OS_NAME="$os"
    SETUP_DIR="$tmp/unit-$os"
    SCRIPT_PATH="$SETUP_DIR/linux-setup.sh"
    mkdir -p "$SETUP_DIR"
    export OS_ID OS_NAME SETUP_DIR SCRIPT_PATH
    # shellcheck source=../linux/lib/common.sh
    source linux/lib/common.sh
    # shellcheck disable=SC1090
    source "linux/distros/$os.sh"

    driver_rpm() { echo 560.4; }
    nv_ver() { echo 560.4; }
    nv_installed_version() { echo 560.4; }
    newest_kernel() { echo testkernel; }
    kernels() { printf 'linux first\nlinux-lts testkernel\n'; }
    modinfo() { if [[ $2 == first ]]; then echo 560.4; else echo "$module"; fi; }
    check_module() {
      if [[ $os == cachyos ]]; then nv_mod_all; else kmod_for_newest; fi
    }
    module=555.1
    if check_module; then exit 1; fi
    module=560.4
    check_module

    # Run only the NVIDIA build branch. Record all privileged package work.
    (
      step() { :; }
      skip() { :; }
      note() { echo "$*"; }
      need_pkgs() { echo "$*" >> "$tmp/nv-build"; }
      sudo() { echo "$*" >> "$tmp/nv-build"; }
      : > "$tmp/nv-build"
      case $os in
        fedora)
          module=555.1
          install_fedora_nvidia_driver
          grep -qx 'kernel-devel-testkernel' "$tmp/nv-build"
          grep -qx 'akmods --force --kernels testkernel' "$tmp/nv-build"
          ;;
        cachyos)
          kernels() { printf 'linux testkernel\nlinux-cachyos-eac signed\n'; }
          modinfo() { return 1; }
          pacman() { echo nvidia-open-dkms; }
          pkg_ok() { return 0; }
          install_cachyos_nvidia_driver
          grep -qx 'dkms autoinstall -k testkernel' "$tmp/nv-build"
          if grep -q 'signed' "$tmp/nv-build"; then exit 1; fi
          ;;
        ubuntu)
          module=555.1
          nv_installed_version() { if [[ -e $tmp/nv-installed ]]; then echo 560.4; fi; }
          ubuntu-drivers() { echo nvidia-driver-560; }
          ensure_apt_lists() { :; }
          have() { [[ $1 == dkms ]]; }
          secure_boot_on() { return 1; }
          ubuntu_nvidia_branch() { echo 560; }
          sudo() {
            echo "$*" >> "$tmp/nv-build"
            if [[ $* == *nvidia-driver-560* ]]; then touch "$tmp/nv-installed"; fi
          }
          rm -f "$tmp/nv-installed"
          install_ubuntu_nvidia_driver
          grep -q 'nvidia-driver-560' "$tmp/nv-build"
          grep -qx 'linux-headers-testkernel' "$tmp/nv-build"
          grep -qx 'dkms autoinstall -k testkernel' "$tmp/nv-build"
          ;;
      esac
      grep -q 'vulkan-tools' "$tmp/nv-build"
    ) > "$tmp/nv-notes"

    sudo() { return 1; }
    if (put_file "$tmp/missing" <<< test || true); then
      echo "Failed write returned success on $os" >&2
      exit 1
    fi

    echo custom > "$tmp/existing"
    if (put_file "$tmp/existing" <<< replacement || true); then exit 1; fi
    [[ $(<"$tmp/existing") == custom ]]

    curl() { printf 'echo verified\n' > "${!#}"; }
    digest="$(printf 'echo verified\n' | sha256sum | cut -d' ' -f1)"
    [[ $(verified_installer https://example.invalid "$digest" bash) == verified ]]
    if verified_installer https://example.invalid changed bash; then exit 1; fi
    if compgen -G "$SETUP_DIR/.installer-*" >/dev/null; then exit 1; fi

    if [[ $os == ubuntu ]]; then
      curl() { printf -- '-----BEGIN PGP PUBLIC KEY BLOCK-----\ntest\n-----END PGP PUBLIC KEY BLOCK-----\n' > "${!#}"; }
      sudo() { cp "${@: -2:1}" "${!#}"; }
      install_ubuntu_repo_key https://example.invalid/key.asc "$tmp/test-key.asc"
      $REPO_KEY_CHANGED
      install_ubuntu_repo_key https://example.invalid/key.asc "$tmp/test-key.asc"
      if $REPO_KEY_CHANGED; then exit 1; fi
      curl() { printf 'not a key\n' > "${!#}"; }
      if install_ubuntu_repo_key https://example.invalid/bad.asc "$tmp/bad-key.asc"; then exit 1; fi
      [[ ! -e $tmp/bad-key.asc ]]
      ln -s "$tmp/test-key.asc" "$tmp/key-link.asc"
      if (install_ubuntu_repo_key https://example.invalid/key.asc "$tmp/key-link.asc"); then exit 1; fi
      rm -f "$tmp/test-key.asc" "$tmp/key-link.asc"
      if compgen -G "$SETUP_DIR/.installer-*" >/dev/null; then exit 1; fi
    fi

    firewall_up() { return 0; }
    sudo() {
      echo "$*" >> "$tmp/commands"
      [[ $* != *--query-rich-rule* ]]
    }
    : > "$tmp/commands"
    export LAN=""
    fw_open 5353/udp
    [[ ! -s $tmp/commands ]]
    export LAN=192.168.5.0/24
    fw_open 1714:1764/tcp
    grep -q -- '--add-rich-rule=.*source address=192.168.5.0/24 port port=1714-1764 protocol=tcp' "$tmp/commands"
    grep -q 'firewall-cmd -q --add-rich-rule=' "$tmp/commands"
    if grep -q -- '--reload' "$tmp/commands"; then exit 1; fi
    firewall_up() { return 1; }
    ufw_on() { return 0; }
    fw_open 5353/udp
    grep -q 'ufw allow from 192.168.5.0/24 to any port 5353 proto udp' "$tmp/commands"
  )
done

# 2. Exercise check helpers and snapshot/upgrade ordering with no system writes.
for os in fedora cachyos ubuntu; do
  (
    OS_ID="$os"
    OS_NAME="$os"
    export HOME="$tmp/fixtures-$os"
    SETUP_DIR="$HOME"
    SCRIPT_PATH="$SETUP_DIR/linux-setup.sh"
    mkdir -p "$HOME/.config"
    export OS_ID OS_NAME SETUP_DIR SCRIPT_PATH
    # shellcheck source=../linux/lib/common.sh
    source linux/lib/common.sh
    # shellcheck disable=SC1090
    source "linux/distros/$os.sh"

    ini="$HOME/.config/gamemode.ini"
    printf '%s\n' '[other]' 'start=/usr/local/bin/x3d-mode game' 'end=/usr/local/bin/x3d-mode dev' \
      'park_cores=no' 'pin_cores=no' > "$ini"
    if x3d_hooks || x3d_no_pinning; then exit 1; fi
    sed -i '1s/other/custom/;4i[cpu]' "$ini"
    x3d_hooks && x3d_no_pinning || exit 1
    printf '%s\n' 'pin_cores=yes' '[custom]' 'start=other' >> "$ini"
    if x3d_hooks || x3d_no_pinning; then exit 1; fi

    group() { :; }
    row() { :; }
    pass() { ((++ok)); }
    absent() { ((++missing)); }
    item() { shift; if "$@"; then pass; else absent; fi; }
    have() { return 0; }
    firewall_up() { return 0; }
    systemctl() {
      case "$*" in
        *list-unit-files*' sunshine.service') echo 'sunshine.service enabled' ;;
        *is-enabled*sunshine.service) echo "$enabled" ;;
        *) return 1 ;;
      esac
    }
    ok=0 missing=0 enabled=disabled
    check_sunshine
    enabled=enabled
    check_sunshine
    (( ok == 1 && missing == 1 ))

    export MODE=check LAN=192.168.10.0/24 GAMING=true STEAM=true SUNSHINE=true N_MISSING=0
    STEAM=false
    lan_ports
    [[ " ${LAN_PORTS[*]} " != *27031* ]] || exit 1
    STEAM=true
    firewall-cmd() {
      echo "$*" >> "$HOME/queries"
      [[ $* == *'source address=192.168.10.0/24 '* && $* != *'--permanent'* ]]
    }
    ok=0 missing=0
    check_lan
    (( ok == 10 && missing == 10 ))
    grep -q 'port=47998-48000 protocol=udp' "$HOME/queries"
    if grep -q '47990' "$HOME/queries"; then exit 1; fi

    firewall_up() { return 1; }
    ufw() { printf 'Status: active\n5353/udp ALLOW 192.168.10.0/24\n'; }
    ok=0 missing=0
    check_lan
    (( ok == 1 && missing == 9 ))
    ufw() { return 1; }
    check_lan
    (( N_MISSING == 1 ))

    export SNAPSHOTS=true UPDATE=true
    root_btrfs() { return 0; }
    step() { :; }
    note() { :; }
    skip() { :; }
    need_pkgs() { :; }
    pkg_avail() { return 0; }
    put_file() { cat >/dev/null; }
    sudo() { echo "$*" >> "$HOME/order"; }
    distro_snapshots_and_update
    grep -q 'snapper .* create .*pc-setup-before-upgrade' "$HOME/order"
    awk '/pc-setup-before-upgrade/ { snap=1 } /^dnf upgrade|^pacman -Syu|apt-get full-upgrade/ { ok=snap } END { exit !ok }' "$HOME/order"

    # A failed pre-upgrade snapshot must stop before any system upgrade runs.
    if OS_ID="$os" HOME="$HOME" SNAPSHOTS=true UPDATE=true bash -euo pipefail -c '
      source linux/lib/common.sh
      source "linux/distros/$OS_ID.sh"
      root_btrfs() { return 0; }
      step() { :; }
      note() { :; }
      skip() { :; }
      need_pkgs() { :; }
      pkg_avail() { return 0; }
      put_file() { cat >/dev/null; }
      have() { return 0; }
      sudo() { echo "$*" >> "$HOME/failed"; [[ $* != *pc-setup-before-upgrade* ]]; }
      distro_snapshots_and_update
    '; then
      exit 1
    fi
    grep -q 'pc-setup-before-upgrade' "$HOME/failed"
    if grep -Eq '^dnf upgrade|^pacman -Syu|apt-get full-upgrade' "$HOME/failed"; then exit 1; fi

    if [[ $os == cachyos ]]; then
      : > "$HOME/order"
      if HOME="$HOME" SNAPSHOTS=true UPDATE=true bash -euo pipefail -c '
        source linux/lib/common.sh
        source linux/distros/cachyos.sh
        root_btrfs() { return 0; }
        have() { return 1; }
        note() { :; }
        sudo() { echo "$*" >> "$HOME/order"; }
        distro_snapshots_and_update
      ' <<< n; then exit 1; fi
      [[ ! -s $HOME/order ]]
      export STEAM=true HEROIC=true ONLY_DRIVERS=false ONLY_APPS=false FLATPAK=false GPU=nvidia
      distro_init_gpu
      need_app() { touch "$HOME/app"; }
      flatpak_apps() { [[ -e $HOME/app ]]; }
      flathub_ready() { :; }
      hud_layer() { :; }
      getent() { return 1; }
      nv_ver() { echo 600.1; }
      gl_flatpak() { return 1; }
      flatpak() { echo "$*" >> "$HOME/gl"; }
      distro_install_gaming
      install_flatpak_nvidia_gl
      grep -q 'GL.nvidia-600-1//1.4' "$HOME/gl"
      grep -q 'GL32.nvidia-600-1//1.4' "$HOME/gl"
    fi
  )
done
echo 'Linux behavior checks passed'

# 3. Exercise full CLI modes on a mocked Ryzen iGPU + discrete Radeon / GeForce.
mkdir -p "$tmp/bin" "$tmp/home" "$tmp/etc" "$tmp/pci/devices/"{igpu,0000:03:00.0}
mkdir -p "$tmp/pci/drivers/amdgpu/0000:03:00.0" "$tmp/setup/lib" "$tmp/setup/distros"
echo 'model name : AMD Ryzen 9 9950X3D 16-Core Processor' > "$tmp/cpuinfo"
echo 'vendor_id : AuthenticAMD' >> "$tmp/cpuinfo"
echo 'Fedora' > "$tmp/etc/fedora-release"
echo '[cachyos-znver4]' > "$tmp/etc/pacman.conf"
mkdir -p "$tmp/etc/apt"
echo 'deb http://archive.ubuntu.com/ubuntu noble main restricted universe multiverse' > "$tmp/etc/apt/sources.list"
for device in "$tmp"/pci/devices/*; do
  echo 0x030000 > "$device/class"
  echo 0x1002 > "$device/vendor"
  echo 0x164e > "$device/device"
done
echo 0x7550 > "$tmp/pci/devices/0000:03:00.0/device"
for tool in systemctl dnf findmnt firewall-cmd getent fuser kscreen-doctor; do
  ln -s /usr/bin/false "$tmp/bin/$tool"
done

cat > "$tmp/bin/package" <<'STUB'
#!/usr/bin/env bash
cmd="${0##*/}"
if [[ $cmd == flatpak ]]; then
  if [[ $* == 'remotes --columns=name' ]]; then
    [[ ${READY:-} == yes && ${NO_FLATHUB:-} != yes ]] && echo flathub
    exit 0
  fi
  if [[ $* == 'list --app --columns=application' ]]; then echo com.heroicgameslauncher.hgl; exit; fi
  if [[ ${NO_GL:-} == yes && $* == *Platform.GL*.nvidia* ]]; then exit 1; fi
  if [[ ${SNAP_STUB_TEST:-} == yes && ${HAS_FLATPAK_FIREFOX:-} != yes && $* == *org.mozilla.firefox* ]]; then exit 1; fi
  [[ ${READY:-} == yes ]] || exit 1
  if [[ -n ${MISSING_PKG:-} && " $* " == *" $MISSING_PKG "* ]]; then exit 1; fi
  if [[ $* == *--show-runtime* ]]; then echo org.freedesktop.Platform/x86_64/25.08; fi
  exit 0
fi
if [[ $cmd == dpkg ]]; then
  if [[ $* == '--print-foreign-architectures' ]]; then
    [[ ${NO_I386:-} == yes ]] || echo i386
    exit 0
  fi
fi
if [[ $cmd == apt-cache ]]; then
  if [[ $1 == policy ]]; then
    if [[ $# -eq 1 ]]; then
      echo '500 http://archive.ubuntu.com/ubuntu/ noble/universe amd64 Packages'
      echo '500 http://archive.ubuntu.com/ubuntu/ noble/multiverse amd64 Packages'
      exit 0
    fi
    echo "  Candidate: 1.0"
    exit 0
  fi
  if [[ $1 == show ]]; then
    if [[ ${SNAP_STUB_TEST:-} == yes && ( $2 == firefox || $2 == chromium || $2 == chromium-browser ) ]]; then
      printf 'Depends: snapd\nDescription: Transitional package - %s -> %s snap\n' "$2" "$2"
    else
      printf 'Depends: libc6\nDescription: Native package %s\n' "$2"
    fi
    exit 0
  fi
fi
if [[ $cmd == dpkg-query ]]; then
  if [[ $* == *"libnvidia-gl-*"* ]]; then
    if [[ -n ${NV_FIXTURE:-} ]]; then
      if [[ $* == *'${Package}'* ]]; then echo "installed libnvidia-gl-610"; exit 0; fi
      if [[ $* == *'${Version}'* ]]; then echo "installed 1:${NV_FIXTURE}-0ubuntu1"; exit 0; fi
    fi
    exit 1
  fi
  if [[ $* == *'${binary:Package}'* ]]; then
    [[ ${READY:-} == yes ]] && echo "installed base-files 1.0"
    exit 0
  fi
  if [[ $* == *'${Package} ${db:Status-Status}'* ]]; then exit 0; fi
  if [[ $* == *'${Depends}'* ]]; then
    if [[ ${SNAP_STUB_TEST:-} == yes && ${!#} == firefox ]]; then
      printf 'snapd\nTransitional package - firefox -> firefox snap\n'
    else
      printf 'libc6\nNative package\n'
    fi
    exit 0
  fi
  [[ ${READY:-} == yes ]] || exit 1
  if [[ -n ${MISSING_PKG:-} && " $* " == *" $MISSING_PKG "* ]]; then exit 1; fi
  echo installed
  exit 0
fi
if [[ ${NO_GL:-} == yes && $* == *heroic-games-launcher* ]]; then exit 1; fi
if [[ -n ${NV_FIXTURE:-} ]]; then
  case "$*" in
    '-q --qf %{VERSION} xorg-x11-drv-nvidia') echo "$NV_FIXTURE"; exit ;;
    '-Q nvidia-utils') echo "nvidia-utils $NV_FIXTURE-1"; exit ;;
  esac
fi
[[ ${READY:-} == yes ]] || exit 1
if [[ -n ${MISSING_PKG:-} && " $* " == *" $MISSING_PKG "* ]]; then exit 1; fi
[[ $* != '-q ffmpeg-free' ]] || exit 1
STUB
for tool in rpm pacman flatpak dpkg dpkg-query apt-cache apt-get; do
  ln -s package "$tmp/bin/$tool"
done
chmod +x "$tmp/bin/package"

cat > "$tmp/bin/grubby" <<'STUB'
#!/usr/bin/env bash
set -eu
if [[ $1 == --info=ALL ]]; then cat "$HOME/entries"; exit; fi
echo "$*" >> "$HOME/changes"
[[ $1 =~ ^--update-kernel=[0-9]+$ ]]
if [[ ${INTERRUPT:-} == yes && $(wc -l < "$HOME/changes") == 2 ]]; then exit 1; fi
range="/^index=${1#*=}$/,/^id=/"
case "$2" in
  --args=*) sed -i "$range { /^args=/s|\"$| ${2#*=}\"|; }" "$HOME/entries" ;;
  --remove-args=*)
    for arg in ${2#*=}; do sed -i "$range s| $arg||g" "$HOME/entries"; done ;;
  *) exit 1 ;;
esac
STUB
cat > "$tmp/bin/mokutil" <<'STUB'
#!/usr/bin/env bash
echo "SecureBoot ${SB:-enabled}"
STUB
chmod +x "$tmp/bin/grubby" "$tmp/bin/mokutil"
cat > "$tmp/bin/sudo" <<'STUB'
#!/usr/bin/env bash
if [[ ${READY:-} == yes && $* == -v ]]; then exit 0; fi
if [[ $1 == grubby && -e $HOME/allow-grubby ]]; then exec "$@"; fi
echo "$*" >> "$HOME/unexpected-sudo"
exit 1
STUB
chmod +x "$tmp/bin/sudo"
cat > "$tmp/bin/journalctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' 'amdgpu timeout /home/sample/private' 'amdgpu api_key=hide-this' 'drm 192.168.9.33 https://example.invalid/path' 'unrelated-secret' 'Kernel command line: root=UUID=private-key amdgpu.dc=1' 'drm UUID=private-key'
STUB
cat > "$tmp/bin/df" <<'STUB'
#!/usr/bin/env bash
echo 'Filesystem Size Used Available Use% Mounted'
echo "stub 3000000 1 ${FREE_SPACE:-2999999} 0% /"
STUB
chmod +x "$tmp/bin/journalctl" "$tmp/bin/df"
ln -s /usr/bin/false "$tmp/bin/pgrep"
cat > "$tmp/bin/lspci" <<'STUB'
#!/usr/bin/env bash
echo "${NV_CARD_NAME:-}"
STUB
cat > "$tmp/bin/nvidia-smi" <<'STUB'
#!/usr/bin/env bash
[[ $* == *pci.bus_id,name,driver_version,memory.total,temperature.gpu* ]] || exit 1
echo "${NV_ROW:-00000000:01:00.0, NVIDIA GeForce RTX 5090, 610.20, 32607, 41}"
STUB
chmod +x "$tmp/bin/lspci" "$tmp/bin/nvidia-smi"
export HOME="$tmp/home" PATH="$tmp/bin:$PATH"

# Prepare a sandboxed copy of linux/ rewriting host /sys, /proc and /etc paths.
rewrite_setup_tree() {
  local dest="$1" src rel
  mkdir -p "$dest/lib" "$dest/distros"
  for rel in linux-setup.sh lib/common.sh distros/fedora.sh distros/cachyos.sh distros/ubuntu.sh; do
    src="linux/$rel"
    sed "s|/sys/kernel/iommu_groups/|$tmp/groups/|g;s|/sys/module/|$tmp/module/|g;s|/sys/class/|$tmp/class/|g;s|/sys/kernel/security/|$tmp/security/|g;s|/proc/sys/kernel/|$tmp/kernel/|g;s|/proc/cmdline|$tmp/cmdline|g;s|/sys/bus/platform|$tmp/platform|g;s|/sys/bus/pci|$tmp/pci|g;s|/proc/cpuinfo|$tmp/cpuinfo|g;s|/var/run/reboot-required|$tmp/reboot-required|g;s|/etc/|$tmp/etc/|g" \
      "$src" > "$dest/$rel"
  done
  chmod +x "$dest/linux-setup.sh"
}
rewrite_setup_tree "$tmp/setup"
RUN_SH="$tmp/setup/linux-setup.sh"

# Test unsupported distros, old Ubuntu releases and incomplete archive extraction.
mkdir -p "$tmp/orphan"
cp "$RUN_SH" "$tmp/orphan/linux-setup.sh"
printf 'ID=fedora\nPRETTY_NAME="Fedora Linux 45"\n' > "$tmp/etc/os-release"
if bash "$tmp/orphan/linux-setup.sh" --check > "$tmp/report" 2>&1; then exit 1; fi
grep -q 'Extract the complete linux-setup archive' "$tmp/report"
printf 'ID=gentoo\nPRETTY_NAME="Gentoo"\n' > "$tmp/etc/os-release"
if bash "$RUN_SH" --check > "$tmp/report" 2>&1; then exit 1; fi
grep -q 'Unsupported Linux distribution' "$tmp/report"
printf 'ID=ubuntu\nVERSION_ID="22.04"\nPRETTY_NAME="Ubuntu 22.04 LTS"\n' > "$tmp/etc/os-release"
if bash "$RUN_SH" --check > "$tmp/report" 2>&1; then exit 1; fi
grep -q '24.04 LTS or newer' "$tmp/report"

for os in fedora cachyos ubuntu; do
  export HOME="$tmp/home/$os" READY=""
  mkdir -p "$HOME"
  rm -f "$tmp/setup"/*.json "$tmp/setup"/*-diagnostics-*.tar.gz "$tmp/setup"/*-setup-guide.txt "$tmp/setup"/*-x3d-files.txt
  case $os in
    fedora)  printf 'ID=fedora\nPRETTY_NAME="Fedora Linux 45"\n' > "$tmp/etc/os-release" ;;
    cachyos) printf 'ID=cachyos\nPRETTY_NAME="CachyOS"\n' > "$tmp/etc/os-release" ;;
    ubuntu)  printf 'ID=ubuntu\nVERSION_ID="26.10"\nPRETTY_NAME="Kubuntu 26.10"\n' > "$tmp/etc/os-release" ;;
  esac

  if bash "$RUN_SH" --check --no-dev --no-tuning --no-gaming > "$tmp/report"; then
    echo "Missing packages did not affect the exit code on $os" >&2
    exit 1
  fi
  grep -q 'OK .*Navi 48 bound to amdgpu' "$tmp/report"
  if grep -Eq 'snapper root config|ROCm runtime|x3d-mode helper' "$tmp/report"; then exit 1; fi
  [[ ! -e $tmp/setup/$os-setup-guide.txt ]]
  if bash "$RUN_SH" --diagnostics --check; then exit 1; fi
  if [[ $os != fedora ]]; then
    if bash "$RUN_SH" --undo-eac > "$tmp/report" 2>&1; then exit 1; fi
    grep -q 'only available on Fedora' "$tmp/report"
  fi

  plan() { bash "$RUN_SH" --preview "$@" > "$tmp/plan"; }
  check_steam() {
    local pkg
    READY=yes bash "$RUN_SH" --check --apps-only --steam > "$tmp/report"
    grep -q 'OK .*32-bit.*Steam' "$tmp/report"
    for pkg in "$@"; do
      if READY=yes MISSING_PKG="$pkg" bash "$RUN_SH" --check --apps-only --steam > "$tmp/report"; then
        echo "Steam reported ready without $pkg on $os" >&2
        exit 1
      fi
      grep -q 'MISSING .*Steam' "$tmp/report"
      READY=yes MISSING_PKG="$pkg" plan --apps-only --steam
      grep -q 'MISSING .*Steam' "$tmp/plan"
    done
  }
  case $os in
    fedora)  check_steam mesa-dri-drivers.i686 mesa-vulkan-drivers.i686 steam-devices ;;
    cachyos) check_steam lib32-mesa lib32-vulkan-radeon ;;
    ubuntu)
      check_steam libgl1-mesa-dri:i386 mesa-vulkan-drivers:i386
      if READY=yes NO_I386=yes bash "$RUN_SH" --check --apps-only --steam > "$tmp/report"; then exit 1; fi
      grep -q 'MISSING .*32-bit (i386)' "$tmp/report"
      ;;
  esac

  # Test --flatpak and Ubuntu Snap-stub rejection.
  plan --profile gaming --browsers --flatpak
  grep -q 'Flatpak: true' "$tmp/plan"
  grep -q 'Will set up Flatpak and Flathub.' "$tmp/plan"
  grep -q 'Flatpak package manager' "$tmp/plan"
  grep -q 'Flathub repository' "$tmp/plan"
  if [[ $os == ubuntu ]]; then
    READY=yes plan --profile minimal --flatpak
    grep -q 'KDE Discover Flatpak backend' "$tmp/plan"
    if READY=yes SNAP_STUB_TEST=yes bash "$RUN_SH" --check --apps-only --firefox > "$tmp/report"; then
      echo "Ubuntu Snap transitional firefox stub was mistakenly accepted as native" >&2
      exit 1
    fi
    grep -q 'MISSING .*Firefox' "$tmp/report"
    READY=yes SNAP_STUB_TEST=yes HAS_FLATPAK_FIREFOX=yes \
      bash "$RUN_SH" --check --apps-only --flatpak --firefox > "$tmp/report"
    grep -q 'OK .*Firefox' "$tmp/report"
  fi

  # A mixed system must verify the right GPU, driver and PCI binding.
  nv="$tmp/pci/devices/0000:01:00.0"
  mkdir -p "$nv" "$tmp/module/nvidia" "$tmp/module/nvidia_drm/parameters"
  echo 0x030000 > "$nv/class"
  echo 0x10de > "$nv/vendor"
  echo 0x2b85 > "$nv/device"
  echo 610.20 > "$tmp/module/nvidia/version"
  echo Y > "$tmp/module/nvidia_drm/parameters/modeset"
  ln -sfn ../../drivers/nvidia "$nv/driver"
  export NV_FIXTURE=610.20 NV_CARD_NAME='GB202 [GeForce RTX 5090]'
  case $os in
    fedora)  check_steam xorg-x11-drv-nvidia-libs.i686 ;;
    cachyos) check_steam lib32-nvidia-utils ;;
    ubuntu)  check_steam libnvidia-gl-610:i386 ;;
  esac
  if READY=yes NO_GL=yes bash "$RUN_SH" --check --apps-only --heroic > "$tmp/report"; then exit 1; fi
  grep -q 'MISSING .*Flatpak GL runtime' "$tmp/report"
  grep -q 'MISSING .*Flatpak 32-bit GL runtime' "$tmp/report"
  grep -q 'Update Flatpak runtimes' "$tmp/report"
  if READY=yes NO_GL=yes bash "$RUN_SH" --check --apps-only --flatpak --firefox > "$tmp/report"; then exit 1; fi
  grep -q 'MISSING .*Flatpak GL runtime' "$tmp/report"
  READY=yes NO_GL=yes plan --apps-only --gaming-tools
  grep -q 'MISSING .*Flatpak GL runtime' "$tmp/plan"
  READY=yes NO_GL=yes bash "$RUN_SH" --check --apps-only --firefox > "$tmp/report"
  READY=yes bash "$RUN_SH" --check --apps-only --heroic > "$tmp/report"
  bash "$RUN_SH" --health > "$tmp/report"
  grep -q 'OK .*bound to nvidia' "$tmp/report"
  grep -q 'OK .*RTX 5090, 610.20, 32607 MiB, 41 C' "$tmp/report"
  grep -q 'OK .*DRM modesetting enabled' "$tmp/report"
  plan --drivers-only
  grep -q 'OK .*matches installed libraries' "$tmp/plan"
  for row in '00000000:02:00.0, RTX, 610.20, 100, 40' '00000000:01:00.0, RTX, 610.2, 100, 40'; do
    if NV_ROW=$row bash "$RUN_SH" --health > "$tmp/report"; then exit 1; fi
    grep -q 'UNVERIFIED .*nvidia-smi' "$tmp/report"
  done
  NV_FIXTURE=610.21 bash "$RUN_SH" --health > "$tmp/report"
  grep -q 'REBOOT .*differs' "$tmp/report"
  ln -sfn ../../drivers/nouveau "$nv/driver"
  if bash "$RUN_SH" --health > "$tmp/report"; then exit 1; fi
  grep -q 'MISSING .*uses nouveau' "$tmp/report"
  if NV_CARD_NAME='GP104 [GeForce GTX 1080]' bash "$RUN_SH" --drivers-only > "$tmp/report" 2>&1; then exit 1; fi
  grep -q 'Legacy NVIDIA' "$tmp/report"
  ln -sfn ../../drivers/vfio-pci "$nv/driver"
  plan --drivers-only
  grep -q 'Navi 48 bound to amdgpu' "$tmp/plan"
  echo 0x040300 > "$nv/class"
  unset NV_FIXTURE NV_CARD_NAME

  cp tests/fixtures/linux-v1.8.0.json "$tmp/setup/upgrade.json"
  plan --config upgrade.json
  cp "$tmp/plan" "$tmp/old-plan"
  plan --profile workstation --no-cursor --no-heroic --x3d --no-update
  cmp "$tmp/old-plan" "$tmp/plan"

  # Run on an empty Apps menu must leave the selection open.
  printf '5\nr\n3\np\nq\n' | bash "$RUN_SH" --menu > "$tmp/menu"
  grep -q 'Choose at least one app' "$tmp/menu"
  grep -q 'MISSING .*Node.js' "$tmp/menu"
  [[ ! -e $HOME/unexpected-sudo ]]

  # Isolate the profile manager from all other test exports.
  rewrite_setup_tree "$HOME/profiles"
  menu() { bash "$HOME/profiles/linux-setup.sh" --menu > "$tmp/menu"; }
  echo '{"profile":"developer","options":["--no-cursor","--firefox"]}' > "$HOME/profiles/old.json"
  echo '{}' > "$HOME/profiles/unrelated.json"
  ln -s old.json "$HOME/profiles/link.json"
  printf 'm\n1\nr\nunrelated.json\n1\nr\nsaved.json\n1\ne\n6\ns\nedited.json\nq\n' | menu
  [[ ! -e $HOME/profiles/old.json && -f $HOME/profiles/saved.json ]]
  if grep -Eq 'link.json|unrelated.json' "$tmp/menu"; then exit 1; fi
  grep -q -- '--firefox' "$HOME/profiles/edited.json"
  if grep -q -- '--no-cursor' "$HOME/profiles/edited.json"; then exit 1; fi
  printf 'm\n1\nd\nwrong\n1\nd\nedited.json\nb\nq\n' | menu
  [[ ! -e $HOME/profiles/edited.json && -f $HOME/profiles/saved.json ]]
  grep -qx '{}' "$HOME/profiles/unrelated.json"

  plan --profile minimal --rocm
  grep -q '13 GiB system' "$tmp/plan"
  plan --profile minimal
  grep -q '1 GiB system' "$tmp/plan"
  grep -q 'Plan: .*install or repair' "$tmp/plan"
  if grep -Eq 'Steam|ROCm|GameMode|ffmpeg|Compiler|RPM Fusion' "$tmp/plan"; then exit 1; fi
  plan --profile gaming
  grep -q 'MISSING .*Steam' "$tmp/plan"
  if grep -Eq 'Compiler|ROCm' "$tmp/plan"; then exit 1; fi
  plan --profile developer
  grep -q 'Compiler' "$tmp/plan"
  if grep -Eq 'Steam|ROCm' "$tmp/plan"; then exit 1; fi
  plan --profile workstation --rocm
  for term in Steam Compiler ROCm; do grep -q "$term" "$tmp/plan"; done
  plan --profile workstation --no-dev --no-gaming
  if grep -Eq 'Steam|Compiler|ROCm' "$tmp/plan"; then exit 1; fi
  plan --apps-only --node --python --browsers
  for term in Node.js 'Python + pip' Firefox; do grep -q "$term" "$tmp/plan"; done
  if grep -Eq 'Steam|Compiler|ROCm|AMD graphics|Codecs: true|Codecs$' "$tmp/plan"; then exit 1; fi
  plan --heroic
  grep -q Heroic "$tmp/plan"
  if grep -Eq 'Steam|Compiler|ROCm' "$tmp/plan"; then exit 1; fi
  plan --drivers-only
  grep -q 'Navi 48' "$tmp/plan"
  printf '3\n3\np\nq\n' | bash "$RUN_SH" --menu > "$tmp/menu"
  grep -q 'MISSING .*Node.js' "$tmp/menu"
  [[ ! -e $tmp/setup/$os-setup-guide.txt && ! -e $HOME/unexpected-sudo && ! -e $tmp/setup/$os-x3d-files.txt ]]

  # Start from inherited apps, remove individual choices, toggle flatpak and save.
  echo v2.0.0 > "$tmp/setup/VERSION.txt"
  [[ $(bash "$RUN_SH" --version) == v2.0.0 ]]
  printf '2\nworkstation\n6 7 12 13 15\np\ns\n%s-menu.json\nq\n' "$os" |
    bash "$RUN_SH" --menu > "$tmp/menu"
  grep -Fq '[x] cursor' "$tmp/menu"
  grep -Fq '[ ] cursor' "$tmp/menu"
  grep -Fq 'Preview (workstation)' "$tmp/menu"
  plan --config "$os-menu.json"
  for term in 'VS Code' OpenCode 'Codex CLI' 'ProtonUp-Qt' GameMode Firefox; do grep -q "$term" "$tmp/plan"; done
  if grep -Eq 'Cursor|Claude Code|Chromium|Steam|Heroic' "$tmp/plan"; then exit 1; fi
  cp "$tmp/plan" "$tmp/expected"
  plan --profile workstation --no-cursor --no-claude --no-steam --no-heroic --firefox
  cmp "$tmp/plan" "$tmp/expected"
  cp "$tmp/setup/$os-menu.json" "$tmp/setup/my-pc.json"
  printf '9\n6 12 22\ns\n%s-edited.json\nq\n' "$os" | bash "$RUN_SH" --menu > "$tmp/menu"
  plan --config "$os-edited.json"
  grep -q 'Cursor' "$tmp/plan"
  grep -q 'Steam' "$tmp/plan"
  grep -q 'Flatpak: true' "$tmp/plan"
  if grep -Eq 'Claude Code|Heroic' "$tmp/plan"; then exit 1; fi
  plan --config "$os-menu.json" --cursor --steam
  grep -q 'Cursor' "$tmp/plan"
  grep -q 'Steam' "$tmp/plan"
  plan --apps-only --codex --chromium
  grep -q 'Codex CLI' "$tmp/plan"
  grep -q 'Chromium' "$tmp/plan"
  if grep -Eq 'Firefox|Claude Code|OpenCode|Compiler|AMD graphics' "$tmp/plan"; then exit 1; fi
  if plan --apps-only --steam --no-steam || plan --no-dev --codex; then exit 1; fi
  plan --profile gaming --no-gaming-tools
  grep -q 'Steam' "$tmp/plan"
  if grep -q 'GameMode' "$tmp/plan"; then exit 1; fi

  bash "$RUN_SH" --diagnostics --config "$os-menu.json" --lan=192.168.10.0/24
  selected_archive=$(find "$tmp/setup" -name "$os-diagnostics-*.tar.gz" -print -quit)
  tar -xOzf "$selected_archive" system.txt > "$tmp/metadata"
  grep -q 'Setup version: v2.0.0' "$tmp/metadata"
  grep -q 'LAN sharing: enabled' "$tmp/metadata"
  grep -q 'System upgrade: true' "$tmp/metadata"
  grep -q 'Profile: workstation' "$tmp/metadata"
  if grep -Eq 'cursor|steam|heroic|menu.json' "$tmp/metadata"; then exit 1; fi
  tar -xOzf "$selected_archive" setup-check.txt > "$tmp/check"
  grep -q 'OpenCode' "$tmp/check"
  grep -Fq 'Sharing with [subnet]' "$tmp/check"
  if grep -Fq '192.168.10.0' "$tmp/check"; then exit 1; fi
  if grep -Eq 'Cursor|Steam|Heroic' "$tmp/check"; then exit 1; fi
  rm -- "$selected_archive"

  for profile in gaming minimal developer workstation default; do
    choices=(--profile "$profile")
    if [[ $profile == gaming ]]; then choices+=(--x3d --python --no-update --flatpak); fi
    file="$os-$profile.json"
    bash "$RUN_SH" --export-config "$file" "${choices[@]}"
    plan "${choices[@]}"
    cp "$tmp/plan" "$tmp/first"
    plan --config "$file"
    cmp "$tmp/first" "$tmp/plan"
    if [[ $profile == gaming ]]; then
      grep -q 'Will check X3D support' "$tmp/plan"
      grep -q 'Will set up Flatpak and Flathub.' "$tmp/plan"
      if plan --config "$file" --no-gaming; then exit 1; fi
    fi
    cp "$tmp/setup/$file" "$tmp/setup/my-pc.json"
    plan --profile custom
    cmp "$tmp/first" "$tmp/plan"
  done

  if plan --check || plan --no-dev --python || plan --drivers-only --steam ||
     plan --no-gaming --heroic || plan --profile unknown || plan --apps-only ||
     plan --config ../outside.json || plan --export-config bad.json; then exit 1; fi
  echo '{' > "$tmp/setup/bad.json"
  if plan --config bad.json 2>"$tmp/error"; then exit 1; fi
  grep -q 'Invalid JSON at line' "$tmp/error"
  if bash "$RUN_SH" --export-config bad.json 2>"$tmp/error"; then exit 1; fi
  grep -q 'Profile already exists' "$tmp/error"
  grep -qx '{' "$tmp/setup/bad.json"
  many=()
  for ((i=0; i<1000; i++)); do many+=(--no-cursor); done
  if bash "$RUN_SH" --export-config too-long.json "${many[@]}" 2>"$tmp/error"; then exit 1; fi
  grep -q 'too large to reload' "$tmp/error"
  [[ ! -e $tmp/setup/too-long.json ]]
  for bad in '{"profile":"gaming","options":["--x3d;echo bad"]}' \
      '{' '{}' '{"profile":"gaming","options":["--undo-eac"]}' \
      '{"profile":"gaming","options":["--check"]}' '{"profile":"minimal","options":["--unknown"]}' \
      '{"profile":"gaming","profile":"default","options":[]}' '{"profile":"minimal","options":["--node;echo bad"]}'; do
    echo "$bad" > "$tmp/setup/bad.json"
    if plan --config bad.json 2>/dev/null; then exit 1; fi
  done

  (
    # shellcheck source=../linux/lib/common.sh
    source linux/lib/common.sh
    mkdir -p "$HOME/.config"
    x3d_hooks_file > "$HOME/.config/gamemode.ini"
    echo hooks > "$tmp/setup/$os-x3d-files.txt"
    echo custom >> "$HOME/.config/gamemode.ini"
    if bash "$RUN_SH" --undo-x3d; then exit 1; fi
    [[ -s $HOME/.config/gamemode.ini && -e $tmp/setup/$os-x3d-files.txt ]]
    x3d_hooks_file > "$HOME/.config/gamemode.ini"
    bash "$RUN_SH" --undo-x3d
    [[ ! -e $HOME/.config/gamemode.ini && ! -e $tmp/setup/$os-x3d-files.txt ]]
    rmdir "$HOME/.config"
  )

  bash "$RUN_SH" --diagnostics
  archive="$(find "$tmp/setup" -name "$os-diagnostics-*.tar.gz" -print -quit)"
  [[ $(tar -tzf "$archive" | wc -l) == 3 && ! -e $tmp/setup/$os-setup-guide.txt ]]
  [[ $(stat -c '%a' "$archive") == 600 ]]
  tar -xOzf "$archive" kernel.txt > "$tmp/kernel-log"
  grep -q 'amdgpu timeout' "$tmp/kernel-log"
  if grep -Eq 'unrelated-secret|hide-this|192.168.9.33|example.invalid|sample|private-key|command line' "$tmp/kernel-log"; then exit 1; fi
  if compgen -G "$tmp/setup/.diagnostics-*" >/dev/null; then exit 1; fi
  if FREE_SPACE=42 bash "$RUN_SH" --no-dev > "$tmp/report" 2>&1; then exit 1; fi
  grep -q 'at least 1 GiB' "$tmp/report"

  (
    # shellcheck source=../linux/lib/common.sh
    source linux/lib/common.sh
    package_inventory() { printf 'pkg1 2\npkg2 1\npkg3 1\n'; }
    export PKG_BEFORE=$'pkg1 1\npkg2 1'
    [[ $(package_summary) == 'Native packages added 1, versions changed 1' ]]
  )

  bash "$RUN_SH" --guide --lan=192.168.10.0/24
  grep -q 'Run rocminfo after reboot' "$tmp/setup/$os-setup-guide.txt"
  grep -q 'DRI_PRIME=pci-0000_03_00_0!' "$tmp/setup/$os-setup-guide.txt"
  if bash "$RUN_SH" --guide --lan=0.0.0.0/0; then exit 1; fi
  if bash "$RUN_SH" --check --eac --no-gaming; then exit 1; fi
  if bash "$RUN_SH" --lan=192.168.10.0/24 --no-tuning; then exit 1; fi
  grep -q 'easy.ac/support/articles#linux-setup' "$tmp/setup/$os-setup-guide.txt"
  [[ ! -e $HOME/unexpected-sudo ]]
  bash "$RUN_SH" --guide --profile developer
  if grep -Eq 'Run rocminfo after reboot|Open Steam once to finish' "$tmp/setup/$os-setup-guide.txt"; then exit 1; fi

  export READY=yes
  (
    export RUSTUP_HOME="$HOME/rust-test" RUSTUP_TOOLCHAIN=project-override
    mkdir -p "$HOME/.cargo/bin" "$RUSTUP_HOME"
    cat > "$HOME/.cargo/bin/rustup" <<'STUB'
#!/usr/bin/env bash
set -eu
case "$*" in
  default)
    if [[ -e $RUSTUP_HOME/broken ]]; then echo 'settings unreadable' >&2; exit 1; fi
    if [[ ! -s $RUSTUP_HOME/settings.toml ]]; then echo 'error: no default toolchain is configured' >&2; exit 1; fi
    echo "$(<"$RUSTUP_HOME/settings.toml") (default)" ;;
  'default stable')
    echo stable > "$RUSTUP_HOME/settings.toml"
    echo "$*" >> "$RUSTUP_HOME/changes" ;;
  "component list --toolchain $(cat "$RUSTUP_HOME/settings.toml") --installed")
    [[ $RUSTUP_AUTO_INSTALL == 0 ]]
    printf '%s\n' rustc-x86_64-unknown-linux-gnu cargo-x86_64-unknown-linux-gnu clippy-x86_64 rust-analyzer-x86_64
    if [[ -e $RUSTUP_HOME/fmt ]]; then echo rustfmt-x86_64; fi ;;
  "component add --toolchain $(cat "$RUSTUP_HOME/settings.toml") rustfmt")
    touch "$RUSTUP_HOME/fmt"
    echo "$*" >> "$RUSTUP_HOME/changes" ;;
  *) exit 2 ;;
esac
STUB
    chmod +x "$HOME/.cargo/bin/rustup"
    if bash "$RUN_SH" --check --apps-only --rust > "$tmp/report"; then exit 1; fi
    grep -q 'MISSING .*Rust (rustup)' "$tmp/report"
    [[ ! -e $RUSTUP_HOME/settings.toml && ! -e $RUSTUP_HOME/changes ]]
    touch "$RUSTUP_HOME/settings.toml"
    plan --apps-only --rust
    grep -q 'MISSING .*Rust (rustup)' "$tmp/plan"
    [[ ! -e $RUSTUP_HOME/changes ]]
    bash "$RUN_SH" --apps-only --rust > "$tmp/report"
    grep -q 'OK .*Rust (rustup)' "$tmp/report"
    grep -qx 'default stable' "$RUSTUP_HOME/changes"
    echo nightly > "$RUSTUP_HOME/settings.toml"
    mv "$RUSTUP_HOME/fmt" "$RUSTUP_HOME/previous-fmt"
    if bash "$RUN_SH" --check --apps-only --rust > "$tmp/report"; then exit 1; fi
    bash "$RUN_SH" --apps-only --rust > "$tmp/report"
    grep -qx 'component add --toolchain nightly rustfmt' "$RUSTUP_HOME/changes"
    bash "$RUN_SH" --apps-only --rust > "$tmp/report"
    grep -q 'already done: Rust components for nightly' "$tmp/report"
    touch "$RUSTUP_HOME/broken"
    if bash "$RUN_SH" --apps-only --rust > "$tmp/report" 2>&1; then exit 1; fi
    [[ $(wc -l < "$RUSTUP_HOME/changes") == 3 ]]
  )

  plan --profile gaming
  grep -q 'OK .*Steam' "$tmp/plan"
  bash "$RUN_SH" --apps-only --browsers --no-chromium > "$tmp/report"
  grep -q 'OK .*Firefox' "$tmp/report"
  if grep -q Chromium "$tmp/report"; then exit 1; fi
  bash "$RUN_SH" --apps-only --node --steam --browsers > "$tmp/report"
  grep -q 'OK .*Node.js' "$tmp/report"
  grep -q 'OK .*Firefox' "$tmp/report"
  grep -q 'OK .*Steam' "$tmp/report"
  if grep -Eq 'ROCm|Heroic|Compiler|Checking Radeon|Installing AMD' "$tmp/report"; then exit 1; fi
  [[ ! -e $HOME/unexpected-sudo ]]

  (
    # Simulate unavailable packages without touching the host database.
    # shellcheck source=../linux/lib/common.sh
    source linux/lib/common.sh
    # shellcheck disable=SC1090
    source "linux/distros/$os.sh"
    MANUAL=false
    note() { :; }
    pkg_avail() { return 1; }
    ensure_apt_lists() { :; }
    rpm() { return 1; }
    dpkg-query() { return 1; }
    pacman() { echo unknown-package; return 127; }
    sudo() { return 1; }
    if [[ $os == cachyos || $os == ubuntu ]]; then
      need_pkgs unknown-package
      $MANUAL
      if [[ $os == cachyos ]]; then
        pacman() { return 2; }
        if need_pkgs unknown-package; then exit 1; fi
      fi
    elif need_pkgs unknown-package; then
      exit 1
    fi
  )

  run_setup() {
    bash "$RUN_SH" --no-dev --no-update "$@" </dev/null > "$tmp/report"
  }
  run_setup --flatpak
  grep -Fq 'linux-setup.sh --check --no-dev --no-update --flatpak' "$tmp/report"
  grep -Fq 'linux-setup.sh --check --no-dev --no-update --flatpak' "$tmp/setup/$os-setup-guide.txt"
  grep -q 'Checks missing or unverified' "$tmp/report"
  if grep -Eq 'System tuning|snapper root config|x3d-mode helper' "$tmp/report"; then exit 1; fi
  [[ ! -e $HOME/.config && ! -e $HOME/changes ]]
  if bash "$RUN_SH" --check --no-dev --lan=192.168.10.0/24 --sunshine > "$tmp/report"; then exit 1; fi
  grep -q 'Sharing with 192.168.10.0/24' "$tmp/report"
  grep -q 'MISSING .*Sunshine user service' "$tmp/report"
  if run_setup --x3d; then exit 1; fi
  grep -q 'X3D driver inactive' "$tmp/report"
  grep -q 'MISSING .*X3D driver active' "$tmp/report"

  if [[ $os == cachyos ]]; then
    bash "$RUN_SH" --check --eac > "$tmp/report" || true
    grep -q 'sudo eac-status' "$tmp/report"
    [[ ! -e $HOME/unexpected-sudo ]]
    continue
  fi
  if [[ $os == ubuntu ]]; then
    bash "$RUN_SH" --check --eac > "$tmp/report" || true
    grep -q 'Ubuntu GRUB boot arguments' "$tmp/report"
    [[ ! -e $HOME/unexpected-sudo ]]
    continue
  fi

  mkdir -p "$tmp/class/tpm/tpm0" "$tmp/class/iommu/ivhd0" "$tmp/kernel" "$tmp/security"
  echo 2 > "$tmp/class/tpm/tpm0/tpm_version_major"
  echo 0 > "$tmp/kernel/tainted"
  echo 0 > "$tmp/kernel/kexec_load_disabled"
  echo 'lockdown,selinux,bpf' > "$tmp/security/lsm"
  echo 'none [integrity] confidentiality' > "$tmp/security/lockdown"
  echo quiet > "$tmp/cmdline"
  state="$tmp/setup/fedora-eac-args.txt"
  eac() { bash "$RUN_SH" "$@" > "$tmp/report" 2>&1; }
  if eac --check --eac; then exit 1; fi
  grep -q 'MISSING .*lockdown=integrity' "$tmp/report"
  if SB=disabled eac --eac <<< y; then exit 1; fi
  grep -q 'missing prerequisites' "$tmp/report"
  [[ ! -e $HOME/unexpected-sudo && ! -e $state ]]
  touch "$HOME/allow-grubby"
  entries() {
    printf 'index=0\nargs="quiet %s"\nid="entry-a"\nindex=1\nargs="ro"\nid="entry-b"\n' "$1" > "$HOME/entries"
  }
  for arg in 'iommu=pt' 'lockdown=confidentiality' 'intel_iommu=off' 'amd_iommu=off' 'lockdown=integrity lockdown=integrity'; do
    entries "$arg"
    if eac --eac <<< y; then exit 1; fi
    [[ ! -e $state && ! -e $HOME/changes ]]
  done
  entries lockdown=integrity
  cp "$HOME/entries" "$HOME/before"
  if eac --eac <<< n; then exit 1; fi
  [[ ! -e $state && ! -e $HOME/changes ]]
  if INTERRUPT=yes eac --eac <<< y; then exit 1; fi
  [[ -s $state && $(wc -l < "$HOME/changes") == 2 ]]
  eac --undo-eac <<< y
  cmp "$HOME/before" "$HOME/entries"
  : > "$HOME/changes"
  eac --eac <<< y
  [[ $(wc -l < "$state") == 7 && $(grep -c lockdown "$state") == 1 ]]
  eac --eac </dev/null
  [[ $(wc -l < "$HOME/changes") == 2 ]]
  args="$(cut -f2 "$state" | sort -u | paste -sd' ')"
  echo "$args" > "$tmp/cmdline"
  echo 1 > "$tmp/kernel/kexec_load_disabled"
  mkdir -p "$tmp/groups/1"
  echo DMA-FQ > "$tmp/groups/1/type"
  if eac --check --eac; then exit 1; fi
  grep -q 'MISSING .*Epic standalone helper' "$tmp/report"
  ln -s /usr/bin/true "$tmp/bin/easyanticheat_eos_setup"
  eac --check --eac
  for arg in iommu=pt intel_iommu=off lockdown=integrity; do
    echo "$args $arg" > "$tmp/cmdline"
    if eac --check --eac; then exit 1; fi
  done
  echo "$args" > "$tmp/cmdline"
  echo identity > "$tmp/groups/1/type"
  if eac --check --eac; then exit 1; fi
  echo DMA > "$tmp/groups/1/type"
  mv "$tmp/security/lsm" "$tmp/security/hidden"
  if eac --check --eac; then exit 1; fi
  grep -q 'UNVERIFIED .*BPF' "$tmp/report"
  cp "$state" "$HOME/original"
  echo 'unrelated=option' >> "$state"
  if eac --undo-eac <<< y; then exit 1; fi
  [[ $(wc -l < "$HOME/changes") == 2 ]]
  cp "$HOME/original" "$state"
  cp "$HOME/entries" "$HOME/saved-entries"
  for pattern in 's/entry-a/renamed-a/' 's/entry-/renamed-/'; do
    sed "$pattern" "$HOME/saved-entries" > "$HOME/entries"
    if eac --undo-eac <<< y; then exit 1; fi
    grep -q 'Missing boot entry' "$tmp/report"
    cmp "$HOME/original" "$state"
    [[ $(wc -l < "$HOME/changes") == 2 ]]
  done
  cp "$HOME/saved-entries" "$HOME/entries"
  sed -i 's/index=0/index=3/' "$HOME/entries" "$HOME/before"
  eac --undo-eac <<< y
  cmp "$HOME/before" "$HOME/entries"
  echo intel_iommu=on > "$state"
  sed -i 's/args="ro"/args="ro intel_iommu=on"/' "$HOME/entries"
  eac --undo-eac <<< y
  cmp "$HOME/before" "$HOME/entries"
  [[ ! -e $state && ! -e $HOME/unexpected-sudo ]]
done
echo 'Linux simulated setup, check, guide and EAC v2 tests passed'
