#!/usr/bin/env bash
# Test shared Linux core and Fedora, Bazzite, CachyOS and Ubuntu/Kubuntu
# backends with simulated installers, package tools and hardware state.
set -euo pipefail
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
cd "$(dirname "$0")/.."

# 1. Unit tests on shared helpers and each distro's NVIDIA / installer logic.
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
          ubuntu-drivers() {
            printf '%s\n' \
              'nvidia-driver-570-server, (kernel modules provided by linux-modules-nvidia-570-server-generic)' \
              'nvidia-driver-560, (kernel modules provided by linux-modules-nvidia-560-generic)' \
              'nvidia-driver-570-open, (kernel modules provided by linux-modules-nvidia-570-open-generic)'
          }
          pkg_avail() { return 0; }
          ensure_apt_lists() { :; }
          have() { [[ $1 == dkms ]]; }
          secure_boot_on() { return 1; }
          ubuntu_nvidia_branch() { echo 570; }
          sudo() {
            echo "$*" >> "$tmp/nv-build"
            if [[ $* == *nvidia-driver-570-open* ]]; then touch "$tmp/nv-installed"; fi
          }
          rm -f "$tmp/nv-installed"
          install_ubuntu_nvidia_driver
          grep -q 'nvidia-driver-570-open' "$tmp/nv-build"
          grep -q 'linux-modules-nvidia-570-open-generic' "$tmp/nv-build"
          if grep -q 'server' "$tmp/nv-build"; then exit 1; fi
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

      # Exercise Ubuntu EAC drop-in creation, Canonical pre-signed NVIDIA switch,
      # tampered-file rejection and clean undo.
      (
        EAC_STATE="$SETUP_DIR/ubuntu-eac-args.txt"
        UBUNTU_EAC_CFG="$SETUP_DIR/90-pc-setup-eac.cfg"
        export EAC=enable GPU=nvidia
        have() { [[ $1 == update-grub || $1 == ubuntu-drivers ]]; }
        ensure_apt_lists() { :; }
        pkg_avail() { return 0; }
        pkg_ok() { [[ $1 == "linux-image-$(uname -r)" || $1 == nvidia-driver-570-open ]]; }
        ubuntu_nvidia_branch() { echo 570; }
        ubuntu-drivers() { echo 'nvidia-driver-570-open, (kernel modules provided by linux-modules-nvidia-570-open-generic)'; }
        ubuntu_nvidia_dkms_pkgs() { if [[ ! -e $SETUP_DIR/dkms-removed ]]; then echo nvidia-dkms-570-open; fi; }
        ubuntu_nvidia_signer_canonical() { [[ -e $SETUP_DIR/presigned-installed ]]; }
        ubuntu_local_mok_enrolled() { return 1; }
        eac_secure_boot_ok() { return 0; }
        eac_prereqs() {
          export N_MISSING=0
          ubuntu_find_presigned_nvidia_pkgs
        }
        ubuntu_grub_cmdline() { echo 'quiet splash lockdown=integrity'; }
        put_file() { cat > "$1"; }
        sudo() {
          if [[ $1 == update-grub ]]; then echo updated >> "$SETUP_DIR/grub-updates"; return 0; fi
          if [[ $* == *'apt-get install'*linux-modules-nvidia-570-open-generic* ]]; then
            touch "$SETUP_DIR/presigned-installed"
            echo "$*" >> "$SETUP_DIR/apt-ops"
            return 0
          fi
          if [[ $* == *'apt-get remove'*nvidia-dkms-570-open* ]]; then
            touch "$SETUP_DIR/dkms-removed"
            echo "$*" >> "$SETUP_DIR/apt-ops"
            return 0
          fi
          "$@"
        }
        mkdir -p "$SETUP_DIR/mock"
        echo 'quiet splash' > "$SETUP_DIR/mock/cmdline"
        echo 'landlock,lockdown,yama,integrity,apparmor' > "$SETUP_DIR/mock/lsm"
        touch "$SETUP_DIR/mock/grub"
        UBUNTU_EAC_ENTRY="$SETUP_DIR/42_pc_setup_eac"
        UBUNTU_EAC_SAVED_CFG="$SETUP_DIR/90-pc-setup-eac-saved.cfg"
        UBUNTU_EAC_BOOT_BIN="$SETUP_DIR/pc-setup-eac-boot"
        UBUNTU_EAC_DESKTOP="$SETUP_DIR/pc-setup-eac-boot.desktop"
        eval "$(declare -f eac_change | sed "s|/etc/default/grub|$SETUP_DIR/mock/grub|g;s|/proc/cmdline|$SETUP_DIR/mock/cmdline|g;s|/sys/kernel/security/lsm|$SETUP_DIR/mock/lsm|g")"
        # 1) Global mode (choice 1, then y)
        printf '1\ny\n' | eac_change
        [[ -f $UBUNTU_EAC_CFG && -f $EAC_STATE && -e $SETUP_DIR/presigned-installed && -e $SETUP_DIR/dkms-removed ]]
        grep -q 'linux-modules-nvidia-570-open-generic' "$SETUP_DIR/apt-ops"
        grep -q 'nvidia-dkms-570-open' "$SETUP_DIR/apt-ops"
        if grep -q 'lockdown=integrity' "$UBUNTU_EAC_CFG"; then exit 1; fi
        grep -q 'iommu.passthrough=0' "$UBUNTU_EAC_CFG"
        grep -q 'lsm=landlock,lockdown,yama,integrity,apparmor,bpf' "$UBUNTU_EAC_CFG"
        [[ $(wc -l < "$SETUP_DIR/grub-updates") == 1 ]]
        # Modifying the drop-in must block --undo-eac and preserve state.
        echo '# edited' >> "$UBUNTU_EAC_CFG"
        export EAC=undo
        if (eac_change <<< y) 2>/dev/null; then exit 1; fi
        [[ -f $EAC_STATE && -f $UBUNTU_EAC_CFG ]]
        sed -i '/# edited/d' "$UBUNTU_EAC_CFG"
        eac_change <<< y
        [[ ! -e $UBUNTU_EAC_CFG && ! -e $EAC_STATE ]]
        [[ $(wc -l < "$SETUP_DIR/grub-updates") == 2 ]]

        # 2) Dedicated [EAC v2] GRUB boot entry mode (choice 2, then y) + script execution + --eac-boot + undo
        export EAC=enable
        # shellcheck disable=SC2034  # Read by eac_change in ubuntu.sh
        eac_prereqs() { export N_MISSING=0; UBUNTU_EAC_PRESIGNED_PKGS=(); }
        have() { [[ $1 == update-grub || $1 == grub-reboot || $1 == systemctl || $1 == grub-set-default ]]; }
        sudo() {
          if [[ $1 == update-grub ]]; then echo updated >> "$SETUP_DIR/grub-updates"; return 0; fi
          if [[ $1 == grub-set-default || $1 == grub-reboot || $1 == systemctl ]]; then
            echo "$*" >> "$SETUP_DIR/boot-ops"; return 0
          fi
          "$@"
        }
        printf '2\ny\n' | eac_change
        [[ -f $UBUNTU_EAC_ENTRY && -f $UBUNTU_EAC_SAVED_CFG && -f $UBUNTU_EAC_BOOT_BIN && -f $UBUNTU_EAC_DESKTOP && -f $EAC_STATE ]]
        grep -qx 'mode=entry' "$EAC_STATE"
        grep -q 'GRUB_DEFAULT=saved' "$UBUNTU_EAC_SAVED_CFG"
        grep -qx 'Name=Reboot into EAC v2' "$UBUNTU_EAC_DESKTOP"
        grep -q "Exec=pkexec $UBUNTU_EAC_BOOT_BIN" "$UBUNTU_EAC_DESKTOP"
        grep -q 'grub-reboot "pc-setup-eac"' "$UBUNTU_EAC_BOOT_BIN"
        grep -q 'exec systemctl reboot' "$UBUNTU_EAC_BOOT_BIN"
        grep -qx 'grub-set-default 0' "$SETUP_DIR/boot-ops"
        # Execute generated 42_pc_setup_eac against realistic Ubuntu 10_linux output.
        cat > "$SETUP_DIR/mock-10_linux" <<'MOCK10'
#!/bin/sh
cat <<INNER
menuentry 'Ubuntu' --class ubuntu \$menuentry_id_option 'gnulinux-simple-abc' {
	linux	/boot/vmlinuz-6.14.0-generic root=UUID=abc ro $GRUB_CMDLINE_LINUX_DEFAULT
	initrd	/boot/initrd.img-6.14.0-generic
}
menuentry 'Ubuntu (recovery mode)' --class ubuntu {
	linux	/boot/vmlinuz-6.14.0-generic root=UUID=abc ro recovery
}
INNER
MOCK10
        chmod +x "$SETUP_DIR/mock-10_linux"
        sed "s|/etc/grub.d/10_linux|$SETUP_DIR/mock-10_linux|g" "$UBUNTU_EAC_ENTRY" > "$SETUP_DIR/run-42"
        chmod +x "$SETUP_DIR/run-42"
        GRUB_CMDLINE_LINUX_DEFAULT='quiet splash' "$SETUP_DIR/run-42" > "$SETUP_DIR/grub-entry.out"
        grep -q 'menuentry "Ubuntu (EAC v2)"' "$SETUP_DIR/grub-entry.out"
        grep -q -- '--id pc-setup-eac' "$SETUP_DIR/grub-entry.out"
        grep -q 'iommu.passthrough=0' "$SETUP_DIR/grub-entry.out"
        if grep -q 'recovery mode' "$SETUP_DIR/grub-entry.out"; then exit 1; fi
        # --eac-boot sets one-shot grub-reboot and reboots cleanly.
        eval "$(declare -f eac_boot | sed "s|/boot/grub/grub.cfg|$SETUP_DIR/grub-entry.out|g")"
        eac_boot <<< y
        grep -qx 'grub-reboot pc-setup-eac' "$SETUP_DIR/boot-ops"
        grep -qx 'systemctl reboot' "$SETUP_DIR/boot-ops"
        # Tampering with any dedicated entry or launcher file blocks --undo-eac; untampered removes all 4 cleanly.
        echo '# tampered' >> "$UBUNTU_EAC_DESKTOP"
        export EAC=undo
        if (eac_change <<< y) 2>/dev/null; then exit 1; fi
        [[ -f $EAC_STATE && -f $UBUNTU_EAC_ENTRY && -f $UBUNTU_EAC_SAVED_CFG && -f $UBUNTU_EAC_BOOT_BIN && -f $UBUNTU_EAC_DESKTOP ]]
        sed -i '/# tampered/d' "$UBUNTU_EAC_DESKTOP"
        eac_change <<< y
        [[ ! -e $UBUNTU_EAC_ENTRY && ! -e $UBUNTU_EAC_SAVED_CFG && ! -e $UBUNTU_EAC_BOOT_BIN && ! -e $UBUNTU_EAC_DESKTOP && ! -e $EAC_STATE ]]
      )

      # Verify flathub_ready adds --user flathub even when only system flathub exists.
      (
        FLATPAK=false
        have() { [[ $1 == flatpak ]]; }
        flatpak() {
          case "$*" in
            'remotes --columns=name') echo flathub ;;
            'remotes --user --columns=name') return 0 ;;
            remote-add*) echo "$*" >> "$SETUP_DIR/fp-cmds" ;;
          esac
        }
        flathub_ready
        grep -q -- '--user --if-not-exists flathub' "$SETUP_DIR/fp-cmds"
      )
    fi

    if [[ $os == cachyos ]]; then
      export STEAM=true LUTRIS=false PROTONPLUS=true GAMING_DEPS=true ONLY_DRIVERS=false ONLY_APPS=false FLATPAK=false GPU=nvidia
      distro_init_gpu
      need_pkgs() { :; }
      protonplus_ok() { return 1; }
      need_app() { touch "$SETUP_DIR/app"; }
      flatpak_apps() { [[ -e $SETUP_DIR/app ]]; }
      flathub_ready() { :; }
      nv_installed_version() { echo 600.1; }
      gl_flatpak() { return 1; }
      flatpak() { echo "$*" >> "$SETUP_DIR/gl"; }
      distro_install_gaming
      install_flatpak_nvidia_gl
      grep -q 'GL.nvidia-600-1//1.4' "$SETUP_DIR/gl"
      grep -q 'GL32.nvidia-600-1//1.4' "$SETUP_DIR/gl"
    fi
  )
done
echo 'Linux unit checks passed'

# 2. Exercise full CLI modes across Fedora, Bazzite, CachyOS and Ubuntu/Kubuntu.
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
printf '#!/usr/bin/env bash\nexit 1\n' > "$tmp/bin/stub-false"
chmod +x "$tmp/bin/stub-false"
for tool in systemctl dnf findmnt getent fuser kscreen-doctor ujust rpm-ostree pgrep; do
  ln -s stub-false "$tmp/bin/$tool"
done

cat > "$tmp/bin/package" <<'STUB'
#!/usr/bin/env bash
cmd="${0##*/}"
if [[ $cmd == flatpak ]]; then
  if [[ $* == 'remotes --columns=name' || $* == 'remotes --user --columns=name' ]]; then
    [[ ${READY:-} == yes && ${NO_FLATHUB:-} != yes ]] && echo flathub
    exit 0
  fi
  if [[ $* == 'list --app --columns=application'* ]]; then
    [[ ${READY:-} == yes ]] && echo com.vysp3r.ProtonPlus
    exit 0
  fi
  if [[ ${NO_GL:-} == yes && $* == *Platform.GL*.nvidia* ]]; then exit 1; fi
  if [[ ${SNAP_STUB_TEST:-} == yes && ${HAS_FLATPAK_FIREFOX:-} != yes && $* == *org.mozilla.firefox* ]]; then exit 1; fi
  [[ ${READY:-} == yes ]] || exit 1
  if [[ -n ${MISSING_PKG:-} && " $* " == *" $MISSING_PKG "* ]]; then exit 1; fi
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
if [[ ${NO_GL:-} == yes && $* == *protonplus* ]]; then exit 1; fi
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
if [[ $1 == rpm-ostree && -e $HOME/allow-ostree ]]; then exec "$@"; fi
if [[ ( $1 == update-grub || $1 == install || $1 == sha256sum || $1 == rm ) && -e $HOME/allow-ubuntu-eac ]]; then exec "$@"; fi
if [[ $1 == eac-setup && -e $HOME/allow-cachy-eac ]]; then exec "$@"; fi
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
  for rel in linux-setup.sh lib/common.sh distros/fedora.sh distros/bazzite.sh distros/cachyos.sh distros/ubuntu.sh; do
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

menu_idx() {
  local screen="$1" key="$2"
  awk -v k="$key" '{
    for (i = 1; i <= NF; i++) {
      if ($i == k && i >= 3 && $(i-2) ~ /^[0-9]+$/) { print $(i-2); exit }
      if ($i == k && i >= 4 && $(i-3) ~ /^[0-9]+$/) { print $(i-3); exit }
    }
  }' <<< "$screen"
}

for os in fedora bazzite cachyos ubuntu; do
  export HOME="$tmp/home/$os" READY=""
  mkdir -p "$HOME"
  rm -f "$tmp/setup"/*.json "$tmp/setup"/*-diagnostics-*.tar.gz "$tmp/setup"/*-setup-guide.txt "$tmp/setup"/*-setup.log "$tmp/setup"/*-setup.log.prev
  case $os in
    fedora)  printf 'ID=fedora\nPRETTY_NAME="Fedora Linux 45"\n' > "$tmp/etc/os-release" ;;
    bazzite) printf 'ID=bazzite\nVARIANT_ID=bazzite-kde\nPRETTY_NAME="Bazzite 44 (KDE)"\n' > "$tmp/etc/os-release" ;;
    cachyos) printf 'ID=cachyos\nPRETTY_NAME="CachyOS"\n' > "$tmp/etc/os-release" ;;
    ubuntu)  printf 'ID=ubuntu\nVERSION_ID="26.10"\nPRETTY_NAME="Kubuntu 26.10"\n' > "$tmp/etc/os-release" ;;
  esac

  # Running with no arguments opens the unified interactive menu.
  printf '9\nz\ne\nb\nq\n' | bash "$RUN_SH" > "$tmp/menu"
  grep -q 'Main Menu' "$tmp/menu"
  grep -q '1  Recommended gaming' "$tmp/menu"
  grep -q 'Tools & Checks' "$tmp/menu"
  grep -q 'E  Anti-Cheat (EAC v2)' "$tmp/menu"
  grep -q 'No saved my-pc.json found' "$tmp/menu"
  grep -q 'Choose a listed option.' "$tmp/menu"
  grep -q 'Anti-Cheat (EAC v2)' "$tmp/menu"
  [[ ! -e $HOME/unexpected-sudo ]]

  if [[ $os != bazzite ]]; then
    if bash "$RUN_SH" --check --no-gaming > "$tmp/report"; then
      echo "Missing packages did not affect the exit code on $os" >&2
      exit 1
    fi
  else
    bash "$RUN_SH" --check --no-gaming > "$tmp/report"
    grep -q 'managed by the Bazzite image' "$tmp/report"
  fi
  grep -q 'OK .*Discrete AMD GPU (0000:03:00.0) bound to amdgpu' "$tmp/report"
  if grep -Eq 'snapper root config|ROCm runtime|x3d-mode helper|GameMode|MangoHud|Heroic' "$tmp/report"; then exit 1; fi
  [[ ! -e $tmp/setup/$os-setup-guide.txt ]]
  if bash "$RUN_SH" --diagnostics --check; then exit 1; fi
  if [[ $os == cachyos ]]; then
    bash "$RUN_SH" --undo-eac > "$tmp/report"
    grep -q 'isolates EAC' "$tmp/report"
  else
    if bash "$RUN_SH" --undo-eac > "$tmp/report" 2>&1; then exit 1; fi
    grep -Eq 'No recorded|requires' "$tmp/report"
  fi

  plan() { bash "$RUN_SH" --preview "$@" > "$tmp/plan"; }
  check_steam() {
    local pkg
    READY=yes bash "$RUN_SH" --check --apps-only --steam > "$tmp/report"
    grep -q 'OK .*32-bit.*gaming' "$tmp/report"
    for pkg in "$@"; do
      if READY=yes MISSING_PKG="$pkg" bash "$RUN_SH" --check --apps-only --steam > "$tmp/report"; then
        echo "Steam reported ready without $pkg on $os" >&2
        exit 1
      fi
      grep -q 'MISSING .*gaming\|MISSING .*Steam' "$tmp/report"
      READY=yes MISSING_PKG="$pkg" plan --apps-only --steam
      grep -q 'MISSING .*gaming\|MISSING .*Steam' "$tmp/plan"
    done
  }
  case $os in
    fedora)  check_steam mesa-dri-drivers.i686 mesa-vulkan-drivers.i686 vulkan-loader.i686 steam-devices ;;
    cachyos) check_steam lib32-mesa lib32-vulkan-radeon lib32-vulkan-icd-loader ;;
    ubuntu)
      check_steam libgl1-mesa-dri:i386 mesa-vulkan-drivers:i386 libvulkan1:i386
      if READY=yes NO_I386=yes bash "$RUN_SH" --check --apps-only --steam > "$tmp/report"; then exit 1; fi
      grep -q 'MISSING .*32-bit (i386)' "$tmp/report"
      ;;
    bazzite)
      READY=yes bash "$RUN_SH" --check --profile gaming > "$tmp/report"
      grep -q 'OK .*32-bit graphics libraries included in Bazzite image' "$tmp/report"
      grep -q 'OK .*Steam' "$tmp/report"
      grep -q 'OK .*Lutris' "$tmp/report"
      grep -q 'OK .*ProtonPlus' "$tmp/report"
      ;;
  esac

  # Test --gaming universal option and --flatpak + Ubuntu Snap-stub rejection.
  plan --profile gaming --browsers --discord --obs --vlc --flatpak
  grep -q 'Flatpak: true' "$tmp/plan"
  grep -q 'Will set up Flatpak and Flathub.' "$tmp/plan"
  for term in Steam Lutris ProtonPlus Firefox Chromium Discord 'OBS Studio' VLC; do
    grep -q "$term" "$tmp/plan"
  done
  if grep -Eq 'GameMode|MangoHud|gamescope|GOverlay|Heroic|ProtonUp-Qt|Protontricks|dlss-swapper' "$tmp/plan"; then exit 1; fi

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
  if READY=yes NO_GL=yes bash "$RUN_SH" --check --apps-only --protonplus > "$tmp/report"; then exit 1; fi
  grep -q 'MISSING .*Flatpak GL runtime' "$tmp/report"
  grep -q 'MISSING .*Flatpak 32-bit GL runtime' "$tmp/report"
  grep -q 'Update Flatpak runtimes' "$tmp/report"
  if READY=yes NO_GL=yes bash "$RUN_SH" --check --apps-only --flatpak --firefox > "$tmp/report"; then exit 1; fi
  grep -q 'MISSING .*Flatpak GL runtime' "$tmp/report"
  READY=yes bash "$RUN_SH" --check --apps-only --protonplus > "$tmp/report"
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
  grep -q 'Discrete AMD GPU (0000:03:00.0) bound to amdgpu' "$tmp/plan"
  echo 0x040300 > "$nv/class"
  unset NV_FIXTURE NV_CARD_NAME

  # Generic discrete AMD GPU (RX 7900 XTX / 0x744c) and AMD/Intel --health + RTC check.
  mkdir -p "$tmp/module/amdgpu" "$tmp/pci/devices/0000:03:00.0/hwmon/hwmon0"
  echo 0x744c > "$tmp/pci/devices/0000:03:00.0/device"
  echo 25769803776 > "$tmp/pci/devices/0000:03:00.0/mem_info_vram_total"
  echo 47000 > "$tmp/pci/devices/0000:03:00.0/hwmon/hwmon0/temp1_input"
  cat > "$tmp/bin/timedatectl" <<'STUB'
#!/usr/bin/env bash
if [[ $* == *LocalRTC* ]]; then echo yes; exit 0; fi
exit 0
STUB
  chmod +x "$tmp/bin/timedatectl"
  bash "$RUN_SH" --health > "$tmp/report"
  grep -q 'OK .*amdgpu kernel module loaded' "$tmp/report"
  grep -q 'OK .*AMD 0000:03:00.0 bound to amdgpu' "$tmp/report"
  grep -q '24576 MiB VRAM, 47.0 C' "$tmp/report"
  grep -q 'Hardware clock (RTC) is in local time' "$tmp/report"
  rm -f "$tmp/bin/timedatectl"
  echo 0x7550 > "$tmp/pci/devices/0000:03:00.0/device"
  rm -rf "$tmp/pci/devices/0000:03:00.0/hwmon" "$tmp/pci/devices/0000:03:00.0/mem_info_vram_total"

  # Intel-only GPU detection and --health (xe module).
  mkdir -p "$tmp/pci/devices/0000:00:02.0" "$tmp/module/xe" "$tmp/pci/drivers/xe/0000:00:02.0"
  echo 0x030000 > "$tmp/pci/devices/0000:00:02.0/class"
  echo 0x8086 > "$tmp/pci/devices/0000:00:02.0/vendor"
  echo 0x56a0 > "$tmp/pci/devices/0000:00:02.0/device"
  ln -sfn ../../drivers/vfio-pci "$tmp/pci/devices/0000:03:00.0/driver"
  ln -sfn ../../drivers/vfio-pci "$tmp/pci/devices/igpu/driver"
  bash "$RUN_SH" --health > "$tmp/report"
  grep -q 'OK .*Intel xe kernel module loaded' "$tmp/report"
  grep -q 'OK .*Intel 0000:00:02.0 bound to' "$tmp/report"
  rm -rf "$tmp/pci/devices/0000:00:02.0" "$tmp/module/xe" "$tmp/pci/drivers/xe" "$tmp/pci/devices/0000:03:00.0/driver" "$tmp/pci/devices/igpu/driver"

  cp tests/fixtures/linux-v1.8.0.json "$tmp/setup/upgrade.json"
  plan --config upgrade.json
  cp "$tmp/plan" "$tmp/old-plan"
  plan --profile workstation --no-cursor --no-lutris --no-update
  cmp "$tmp/old-plan" "$tmp/plan"

  # Run on an empty Apps menu must leave the selection open; R -> n cancels cleanly.
  apps_screen="$(printf '5\nq\n' | bash "$RUN_SH" --menu)"
  discord_apps_idx="$(menu_idx "$apps_screen" discord)"
  firefox_apps_idx="$(menu_idx "$apps_screen" firefox)"
  obs_apps_idx="$(menu_idx "$apps_screen" obs)"
  printf '5\nr\n%s\np\nr\nn\nq\n' "$discord_apps_idx" | bash "$RUN_SH" --menu > "$tmp/menu"
  grep -q 'Choose at least one app' "$tmp/menu"
  grep -q 'MISSING .*Discord' "$tmp/menu"
  grep -q 'Ready to run setup:' "$tmp/menu"
  grep -q 'Cancelled. Returning to selection menu.' "$tmp/menu"
  grep -q 'Antigravity App' "$tmp/menu"
  # Verify numbered profile picker (2 -> 3 developer) and range toggle (firefox..obs).
  printf '2\n3\nq\n' | bash "$RUN_SH" --menu > "$tmp/dev-menu"
  grep -q 'Profile: developer' "$tmp/dev-menu"
  printf '5\n%s-%s\np\nq\n' "$firefox_apps_idx" "$obs_apps_idx" | bash "$RUN_SH" --menu > "$tmp/range-menu"
  grep -q 'Selected apps and groups: firefox chromium discord obs' "$tmp/range-menu"
  [[ ! -e $HOME/unexpected-sudo ]]

  # Isolate the profile manager from all other test exports.
  rewrite_setup_tree "$HOME/profiles"
  menu() { bash "$HOME/profiles/linux-setup.sh" --menu > "$tmp/menu"; }
  full_screen="$(printf '3\nq\n' | bash "$HOME/profiles/linux-setup.sh" --menu)"
  cursor_idx="$(menu_idx "$full_screen" cursor)"
  echo '{"profile":"developer","options":["--no-cursor","--firefox"]}' > "$HOME/profiles/old.json"
  echo '{}' > "$HOME/profiles/unrelated.json"
  ln -s old.json "$HOME/profiles/link.json"
  printf 'm\n1\nr\nunrelated.json\n1\nr\nsaved.json\n1\ne\n%s\ns\nedited.json\nq\n' "$cursor_idx" | menu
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
  if grep -Eq 'Steam|Lutris|ProtonPlus|ROCm|ffmpeg|Compiler|RPM Fusion' "$tmp/plan"; then exit 1; fi
  plan --profile gaming
  for term in Steam Lutris ProtonPlus; do grep -q "$term" "$tmp/plan"; done
  if grep -Eq 'Compiler|ROCm' "$tmp/plan"; then exit 1; fi
  plan --profile developer
  grep -q 'Development' "$tmp/plan"
  if grep -Eq 'Steam|Lutris|ProtonPlus|ROCm' "$tmp/plan"; then exit 1; fi
  plan --profile workstation --rocm
  for term in Steam Lutris ProtonPlus Development; do grep -q "$term" "$tmp/plan"; done
  plan --profile workstation --no-dev --no-gaming
  if grep -Eq 'Steam|Lutris|ProtonPlus|Development|ROCm' "$tmp/plan"; then exit 1; fi
  plan --apps-only --node --python --browsers
  for term in Node.js Python Firefox; do grep -q "$term" "$tmp/plan"; done
  if grep -Eq 'Steam|Lutris|ROCm|AMD graphics|Codecs: true|Codecs$' "$tmp/plan"; then exit 1; fi
  plan --gaming --no-lutris
  grep -q 'Steam' "$tmp/plan"
  grep -q 'ProtonPlus' "$tmp/plan"
  if grep -q 'Lutris' "$tmp/plan"; then exit 1; fi
  plan --drivers-only
  grep -q 'AMD Radeon (0000:03:00.0)' "$tmp/plan"

  # Start from workstation in menu, toggle items & flatpak, save and reload.
  echo v2.0.0 > "$tmp/setup/VERSION.txt"
  [[ $(bash "$RUN_SH" --version) == v2.0.0 ]]
  ws_screen="$(printf '2\nworkstation\nq\n' | bash "$RUN_SH" --menu)"
  idx_cursor="$(menu_idx "$ws_screen" cursor)"
  idx_claude="$(menu_idx "$ws_screen" claude)"
  idx_steam="$(menu_idx "$ws_screen" steam)"
  idx_lutris="$(menu_idx "$ws_screen" lutris)"
  idx_firefox="$(menu_idx "$ws_screen" firefox)"
  idx_flatpak="$(menu_idx "$ws_screen" flatpak)"
  printf '2\nworkstation\n%s %s %s %s %s\np\ns\n%s-menu.json\nq\n' \
    "$idx_cursor" "$idx_claude" "$idx_steam" "$idx_lutris" "$idx_firefox" "$os" |
    bash "$RUN_SH" --menu > "$tmp/menu"
  grep -Fq '[x] cursor' "$tmp/menu"
  grep -Fq '[ ] cursor' "$tmp/menu"
  grep -Fq 'Preview (workstation)' "$tmp/menu"
  plan --config "$os-menu.json"
  for term in 'VS Code' OpenCode 'Codex CLI' ProtonPlus Firefox; do grep -q "$term" "$tmp/plan"; done
  if grep -Eq 'Cursor|Claude Code|Chromium|Steam|Lutris' "$tmp/plan"; then exit 1; fi
  cp "$tmp/plan" "$tmp/expected"
  plan --profile workstation --no-cursor --no-claude --no-steam --no-lutris --firefox
  cmp "$tmp/plan" "$tmp/expected"
  cp "$tmp/setup/$os-menu.json" "$tmp/setup/my-pc.json"
  printf '9\n%s %s %s\ns\n%s-edited.json\nq\n' "$idx_cursor" "$idx_steam" "$idx_flatpak" "$os" |
    bash "$RUN_SH" --menu > "$tmp/menu"
  plan --config "$os-edited.json"
  grep -q 'Cursor' "$tmp/plan"
  grep -q 'Steam' "$tmp/plan"
  grep -q 'Flatpak: true' "$tmp/plan"
  if grep -Eq 'Claude Code|Lutris' "$tmp/plan"; then exit 1; fi

  bash "$RUN_SH" --diagnostics --config "$os-menu.json"
  selected_archive=$(find "$tmp/setup" -name "$os-diagnostics-*.tar.gz" -print -quit)
  tar -xOzf "$selected_archive" system.txt > "$tmp/metadata"
  grep -q 'Setup version: v2.0.0' "$tmp/metadata"
  grep -q 'System upgrade: true' "$tmp/metadata"
  grep -q 'Profile: workstation' "$tmp/metadata"
  if grep -Eq 'cursor|steam|lutris|menu.json' "$tmp/metadata"; then exit 1; fi
  tar -xOzf "$selected_archive" setup-check.txt > "$tmp/check"
  grep -q 'OpenCode' "$tmp/check"
  if grep -Eq 'Cursor|Steam|Lutris' "$tmp/check"; then exit 1; fi
  rm -- "$selected_archive"

  for profile in gaming minimal developer workstation default; do
    choices=(--profile "$profile")
    if [[ $profile == gaming ]]; then choices+=(--python --no-update --flatpak); fi
    file="$os-$profile.json"
    bash "$RUN_SH" --export-config "$file" "${choices[@]}"
    plan "${choices[@]}"
    cp "$tmp/plan" "$tmp/first"
    plan --config "$file"
    cmp "$tmp/first" "$tmp/plan"
    if [[ $profile == gaming ]]; then
      grep -q 'Will set up Flatpak and Flathub.' "$tmp/plan"
      plan --config "$file" --no-gaming
      if grep -Eq 'Steam|Lutris|ProtonPlus' "$tmp/plan"; then exit 1; fi
    fi
    cp "$tmp/setup/$file" "$tmp/setup/my-pc.json"
    plan --profile custom
    cmp "$tmp/first" "$tmp/plan"
  done

  if plan --check || plan --no-dev --python || plan --drivers-only --steam ||
     plan --no-gaming --lutris || plan --profile unknown || plan --apps-only ||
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
  for bad in '{"profile":"gaming","options":["--x3d"]}' \
      '{' '{}' '{"profile":"gaming","options":["--undo-eac"]}' \
      '{"profile":"gaming","options":["--check"]}' '{"profile":"minimal","options":["--unknown"]}' \
      '{"profile":"gaming","profile":"default","options":[]}' '{"profile":"minimal","options":["--node;echo bad"]}'; do
    echo "$bad" > "$tmp/setup/bad.json"
    if plan --config bad.json 2>/dev/null; then exit 1; fi
  done

  bash "$RUN_SH" --diagnostics
  archive="$(find "$tmp/setup" -name "$os-diagnostics-*.tar.gz" -print -quit)"
  [[ $(tar -tzf "$archive" | wc -l) == 3 && ! -e $tmp/setup/$os-setup-guide.txt ]]
  [[ $(stat -c '%a' "$archive") == 600 ]]
  tar -xOzf "$archive" kernel.txt > "$tmp/kernel-log"
  grep -q 'amdgpu timeout' "$tmp/kernel-log"
  if grep -Eq 'unrelated-secret|hide-this|192.168.9.33|example.invalid|sample|private-key|command line' "$tmp/kernel-log"; then exit 1; fi
  if compgen -G "$tmp/setup/.diagnostics-*" >/dev/null; then exit 1; fi
  if FREE_SPACE=42 bash "$RUN_SH" --no-gaming > "$tmp/report" 2>&1; then exit 1; fi
  grep -q 'at least 1 GiB' "$tmp/report"

  (
    # shellcheck source=../linux/lib/common.sh
    source linux/lib/common.sh
    package_inventory() { printf 'pkg1 2\npkg2 1\npkg3 1\n'; }
    export PKG_BEFORE=$'pkg1 1\npkg2 1'
    [[ $(package_summary) == 'Native packages added 1, versions changed 1' ]]
  )

  bash "$RUN_SH" --guide --rocm
  grep -q 'Run rocminfo after reboot' "$tmp/setup/$os-setup-guide.txt"
  grep -q 'DRI_PRIME=pci-0000_03_00_0!' "$tmp/setup/$os-setup-guide.txt"
  if bash "$RUN_SH" --check --eac --no-gaming; then exit 1; fi
  grep -q 'easy.ac/support/articles#linux-setup' "$tmp/setup/$os-setup-guide.txt"
  [[ ! -e $HOME/unexpected-sudo ]]
  bash "$RUN_SH" --guide --profile developer
  if grep -Eq 'Run rocminfo after reboot|Open Steam once to finish' "$tmp/setup/$os-setup-guide.txt"; then exit 1; fi
  grep -q 'Antigravity' "$tmp/setup/$os-setup-guide.txt"
  grep -q 'Antigravity CLI' "$tmp/setup/$os-setup-guide.txt"

  plan --apps-only --antigravity --agy
  grep -q 'Selected apps and groups: antigravity agy' "$tmp/plan"
  plan --apps-only --ai-tools --no-antigravity --no-agy
  grep -q 'Selected apps and groups: claude opencode codex' "$tmp/plan"
  if grep -Eq 'antigravity|agy' "$tmp/plan"; then exit 1; fi
  mkdir -p "$HOME/Applications" "$HOME/.local/bin"
  : > "$HOME/Applications/Antigravity-2.43.1.AppImage"
  cat > "$HOME/.local/bin/agy" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
  chmod +x "$HOME/.local/bin/agy"
  bash "$RUN_SH" --check --apps-only --antigravity --agy > "$tmp/agy-check"
  grep -q 'OK .*Antigravity$' "$tmp/agy-check"
  grep -q 'OK .*Antigravity CLI$' "$tmp/agy-check"
  rm -f "$HOME/Applications/Antigravity-2.43.1.AppImage" "$HOME/.local/bin/agy"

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
  bash "$RUN_SH" --apps-only --steam --browsers > "$tmp/report"
  grep -q 'OK .*Firefox' "$tmp/report"
  grep -q 'OK .*Steam' "$tmp/report"
  if grep -Eq 'ROCm|Lutris|Compiler|Checking Radeon|Installing AMD' "$tmp/report"; then exit 1; fi
  [[ ! -e $HOME/unexpected-sudo ]]

  run_setup() {
    bash "$RUN_SH" --no-update "$@" </dev/null > "$tmp/report"
  }
  run_setup --flatpak
  grep -Fq 'linux-setup.sh --check --no-update --flatpak' "$tmp/report"
  grep -Fq 'linux-setup.sh --check --no-update --flatpak' "$tmp/setup/$os-setup-guide.txt"
  grep -q 'Checks missing or unverified' "$tmp/report"
  [[ -f $tmp/setup/$os-setup.log && $(stat -c '%a' "$tmp/setup/$os-setup.log") == 600 ]]
  grep -q "linux-setup.sh ($os)" "$tmp/setup/$os-setup.log"
  grep -q 'Checks missing or unverified' "$tmp/setup/$os-setup.log"
  printf 'password=secret123\npath /home/alice/file\n' >> "$tmp/setup/$os-setup.log"
  rm -f "$tmp/setup/$os"-diagnostics-*.tar.gz
  bash "$RUN_SH" --diagnostics
  log_archive="$(find "$tmp/setup" -name "$os-diagnostics-*.tar.gz" -print -quit)"
  [[ $(tar -tzf "$log_archive" | wc -l) == 4 ]]
  tar -xOzf "$log_archive" setup-log.txt > "$tmp/diag-log"
  grep -q "linux-setup.sh ($os)" "$tmp/diag-log"
  grep -q 'path /home/\[user\]/file' "$tmp/diag-log"
  if grep -q 'secret123' "$tmp/diag-log"; then exit 1; fi
  if [[ $os == bazzite ]]; then
    grep -q 'already done: Graphics drivers and system stack (managed by Bazzite image)' "$tmp/report"
    grep -q 'already done: Media codecs (included in Bazzite image)' "$tmp/report"
  fi
  [[ ! -e $HOME/.config && ! -e $HOME/changes ]]

  mkdir -p "$tmp/class/tpm/tpm0" "$tmp/class/iommu/ivhd0" "$tmp/kernel" "$tmp/security"
  echo 2 > "$tmp/class/tpm/tpm0/tpm_version_major"
  echo 0 > "$tmp/kernel/tainted"
  echo 0 > "$tmp/kernel/kexec_load_disabled"
  echo 'lockdown,selinux,bpf' > "$tmp/security/lsm"
  echo 'none [integrity] confidentiality' > "$tmp/security/lockdown"
  echo quiet > "$tmp/cmdline"
  eac() { bash "$RUN_SH" "$@" > "$tmp/report" 2>&1; }

  if [[ $os == cachyos ]]; then
    bash "$RUN_SH" --check --eac > "$tmp/report" || true
    grep -q 'sudo eac-status' "$tmp/report"
    grep -q 'linux-cachyos-eac' "$tmp/report"
    [[ ! -e $HOME/unexpected-sudo ]]
    continue
  fi
  if [[ $os == bazzite ]]; then
    rm -f "$tmp/bin/ujust" "$tmp/bin/rpm-ostree"
    cat > "$tmp/bin/ujust" <<'STUB'
#!/usr/bin/env bash
if [[ $1 == check-anticheat ]]; then echo 'ujust check-anticheat ok'; exit 0; fi
exit 1
STUB
    cat > "$tmp/bin/rpm-ostree" <<'STUB'
#!/usr/bin/env bash
set -eu
if [[ $1 == kargs && $# -eq 1 ]]; then cat "$HOME/kargs"; exit 0; fi
if [[ $1 == kargs ]]; then
  shift
  for op in "$@"; do
    case "$op" in
      --append-if-missing=*)
        val="${op#*=}"
        grep -qwF "$val" "$HOME/kargs" || printf ' %s' "$val" >> "$HOME/kargs" ;;
      --delete-if-present=*)
        val="${op#*=}"
        sed -i "s| $val||g; s|$val||g" "$HOME/kargs" ;;
    esac
  done
  exit 0
fi
exit 1
STUB
    chmod +x "$tmp/bin/ujust" "$tmp/bin/rpm-ostree"
    printf 'quiet\nsplash\n' > "$HOME/kargs"
    if eac --check --eac; then exit 1; fi
    grep -q 'ujust check-anticheat ok' "$tmp/report"
    grep -q 'MISSING .*lockdown=integrity' "$tmp/report"
    # Verify EAC submenu routes E -> 1 to --check --eac cleanly.
    printf 'e\n1\n' | bash "$RUN_SH" --menu > "$tmp/eac-menu" 2>&1 || true
    grep -q 'ujust check-anticheat ok' "$tmp/eac-menu"
    touch "$HOME/allow-ostree"
    if eac --eac <<< n; then exit 1; fi
    [[ ! -e $tmp/setup/bazzite-eac-args.txt ]]
    eac --eac <<< y
    [[ -f $tmp/setup/bazzite-eac-args.txt ]]
    grep -q 'lockdown=integrity' "$HOME/kargs"
    grep -q 'sysctl.kernel.kexec_load_disabled=1' "$HOME/kargs"
    # Before reboot, --check --eac detects staged kargs as REBOOT instead of MISSING.
    eac --check --eac || true
    grep -q 'REBOOT .*lockdown=integrity (staged in pending deployment' "$tmp/report"
    eac --undo-eac <<< y
    [[ ! -e $tmp/setup/bazzite-eac-args.txt ]]
    if grep -q 'lockdown=integrity' "$HOME/kargs"; then exit 1; fi
    ln -sf stub-false "$tmp/bin/ujust"
    ln -sf stub-false "$tmp/bin/rpm-ostree"
    [[ ! -e $HOME/unexpected-sudo ]]
    continue
  fi
  if [[ $os == ubuntu ]]; then
    mkdir -p "$tmp/etc/default/grub.d"
    echo 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"' > "$tmp/etc/default/grub"
    echo 'landlock,lockdown,yama,integrity,apparmor' > "$tmp/security/lsm"
    cat > "$tmp/bin/update-grub" <<'STUB'
#!/usr/bin/env bash
echo updated >> "$HOME/grub-updates"
STUB
    chmod +x "$tmp/bin/update-grub"
    if eac --check --eac; then exit 1; fi
    grep -q 'MISSING .*BPF LSM active' "$tmp/report"
    grep -q 'MISSING .*lockdown=integrity' "$tmp/report"
    # Re-enable sudo helpers for Ubuntu EAC drop-in test (path rewritten to $tmp/etc).
    touch "$HOME/allow-ubuntu-eac"
    # Override put_file owner/mode check in sandbox via stubbed install? No: put_file checks root:root,
    # so test conflict & cancellation guard rails cleanly, and verify drop-in format in unit subshell!
    if eac --eac <<< n; then exit 1; fi
    grep -q 'lsm=landlock,lockdown,yama,integrity,apparmor,bpf' "$tmp/report"
    [[ ! -e $tmp/setup/ubuntu-eac-args.txt && ! -e $tmp/etc/default/grub.d/90-pc-setup-eac.cfg ]]
    echo 'GRUB_CMDLINE_LINUX_DEFAULT="iommu=pt"' > "$tmp/etc/default/grub"
    if eac --eac <<< y; then exit 1; fi
    grep -q 'Conflicting' "$tmp/report"
    [[ ! -e $tmp/setup/ubuntu-eac-args.txt ]]
    rm -f "$tmp/bin/update-grub" "$tmp/etc/default/grub"
    [[ ! -e $HOME/unexpected-sudo ]]
    continue
  fi

  state="$tmp/setup/fedora-eac-args.txt"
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
  # Simulate a newly installed Fedora kernel entry missing EAC args and top it up with --eac.
  printf 'index=2\nargs="quiet"\nid="entry-c"\n' >> "$HOME/entries"
  eac --eac <<< y
  grep -q 'Entry 2: --args=' "$tmp/report"
  [[ $(wc -l < "$state") == 11 ]]
  # Restore to the 2-entry state for the remaining Fedora checks.
  sed -i '/index=2/,$d' "$HOME/entries"
  head -n 7 "$state" > "$state.tmp" && mv "$state.tmp" "$state"
  sed -i '3,$d' "$HOME/changes"
  args="$(cut -f2 "$state" | sort -u | paste -sd' ')"
  echo "$args" > "$tmp/cmdline"
  echo 1 > "$tmp/kernel/kexec_load_disabled"
  mkdir -p "$tmp/groups/1" "$HOME/.local/share/Steam/steamapps"
  echo DMA-FQ > "$tmp/groups/1/type"
  touch "$HOME/.local/share/Steam/steamapps/appmanifest_1826330.acf"
  eac --check --eac
  grep -q 'OK .*Proton EasyAntiCheat Runtime' "$tmp/report"
  rm -f "$HOME/.local/share/Steam/steamapps/appmanifest_1826330.acf"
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

# 3. Verify additional supported Linux distributions (Arch, EndeavourOS,
# Linux Mint, LMDE rejection, Pop!_OS, Fedora Silverblue and Fedora Kinoite).
unset READY
printf 'ID=arch\nPRETTY_NAME="Arch Linux"\n' > "$tmp/etc/os-release"
bash "$RUN_SH" --preview --profile gaming > "$tmp/report"
grep -q 'Arch Linux repositories' "$tmp/report"
grep -q 'multilib repository enabled' "$tmp/report"
if bash "$RUN_SH" --eac > "$tmp/report" 2>&1; then exit 1; fi
grep -q 'not pre-signed for Secure Boot' "$tmp/report"
# Arch with sbctl shows sbctl status during --check --eac.
cat > "$tmp/bin/sbctl" <<'STUB'
#!/usr/bin/env bash
printf 'Installed:\t✓ sbctl is installed\nSecure Boot:\t✓ Enabled\n'
STUB
chmod +x "$tmp/bin/sbctl"
bash "$RUN_SH" --check --eac > "$tmp/report" 2>&1 || true
grep -q 'sbctl Secure Boot status' "$tmp/report"
rm -f "$tmp/bin/sbctl"
# Arch with CachyOS repo available automatically unlocks CachyOS EAC check & --eac-boot.
cat > "$tmp/bin/eac-setup" <<'STUB'
#!/usr/bin/env bash
echo "eac-setup $*" >> "$HOME/cachy-eac-ops"
STUB
chmod +x "$tmp/bin/eac-setup"
READY=yes bash "$RUN_SH" --check --eac > "$tmp/report" 2>&1 || true
grep -q 'CachyOS EAC setup tool' "$tmp/report"
touch "$HOME/allow-cachy-eac"
READY=yes bash "$RUN_SH" --eac-boot <<< n > "$tmp/report" 2>&1
grep -q 'Cancelled. No reboot scheduled.' "$tmp/report"
[[ ! -e $HOME/cachy-eac-ops ]]
READY=yes bash "$RUN_SH" --eac-boot <<< y > "$tmp/report" 2>&1
grep -qx 'eac-setup boot' "$HOME/cachy-eac-ops"
rm -f "$tmp/bin/eac-setup" "$HOME/allow-cachy-eac" "$HOME/cachy-eac-ops"

printf 'ID=endeavouros\nPRETTY_NAME="EndeavourOS"\n' > "$tmp/etc/os-release"
bash "$RUN_SH" --preview --profile minimal > "$tmp/report"
grep -q 'EndeavourOS + Arch repositories' "$tmp/report"

printf 'ID=linuxmint\nVERSION_ID="22.1"\nUBUNTU_CODENAME=noble\nPRETTY_NAME="Linux Mint 22.1"\n' > "$tmp/etc/os-release"
bash "$RUN_SH" --preview --profile gaming --flatpak > "$tmp/report"
grep -q 'Linux Mint 22.1' "$tmp/report"
if grep -q 'KDE Discover Flatpak backend' "$tmp/report"; then exit 1; fi

# LMDE (Debian-based Linux Mint without UBUNTU_CODENAME) must be rejected cleanly.
printf 'ID=linuxmint\nVERSION_ID="6"\nPRETTY_NAME="LMDE 6 (faye)"\n' > "$tmp/etc/os-release"
if bash "$RUN_SH" --check > "$tmp/report" 2>&1; then exit 1; fi
grep -q 'LMDE' "$tmp/report"

printf 'ID=pop\nVERSION_ID="24.04"\nPRETTY_NAME="Pop!_OS 24.04 LTS"\n' > "$tmp/etc/os-release"
bash "$RUN_SH" --preview --profile gaming > "$tmp/report"
grep -q 'Pop!_OS 24.04' "$tmp/report"
bash "$RUN_SH" --check --eac > "$tmp/report" 2>&1 || true
grep -q 'Bootloader: systemd-boot (kernelstub)' "$tmp/report"
grep -q 'System76 kernel' "$tmp/report"
if bash "$RUN_SH" --eac > "$tmp/report" 2>&1; then exit 1; fi
grep -q 'kernelstub' "$tmp/report"

for variant in silverblue kinoite; do
  printf 'ID=fedora\nVARIANT_ID=%s\nPRETTY_NAME="Fedora Linux 44 (%s)"\n' "$variant" "$variant" > "$tmp/etc/os-release"
  bash "$RUN_SH" --preview --profile gaming > "$tmp/report"
  grep -q 'handled by Flathub (Flatpak)' "$tmp/report"
  bash "$RUN_SH" --guide --profile gaming
  [[ -f $tmp/setup/$variant-setup-guide.txt ]]
  grep -qi "FEDORA ${variant^^}" "$tmp/setup/$variant-setup-guide.txt"
done
[[ ! -e $HOME/unexpected-sudo ]]
echo 'Linux simulated setup, check, guide, menu and EAC v2 tests passed'
