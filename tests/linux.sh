#!/usr/bin/env bash
# Test helpers with simulated installers, package tools and firewall commands.
set -euo pipefail
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
cd "$(dirname "$0")/.."
for os in fedora cachyos; do
  (
    file="$os/$os-setup.sh"
    # shellcheck disable=SC1090 # Extract helpers without invoking the setup.
    source <(sed -n '/^put_file() {/,/^}/p; /^verified_installer() (/,/^)/p; /^fw_open() {/,/^}/p; /^lan_rule() {/,/^}/p' "$file")
    # shellcheck disable=SC1090 # Test the on-disk module independently of the running kernel.
    source <(sed -n '/^kmod_for_newest() {/,/^}/p; /^nv_mod_for() {/,/^}/p; /^nv_mod_all() {/,/^}/p' "$file")
    driver_rpm() { echo 560.4; }
    nv_ver() { echo 560.4; }
    newest_kernel() { echo testkernel; }
    kernels() { printf 'linux first\nlinux-lts testkernel\n'; }
    modinfo() { if [[ $2 == first ]]; then echo 560.4; else echo "$module"; fi; }
    check_module() { if [[ $os == fedora ]]; then kmod_for_newest; else nv_mod_all; fi; }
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
      if [[ $os == fedora ]]; then
        module=555.1
        # shellcheck disable=SC1090 # Test the akmods step with mismatched modules.
        source <(sed -n '/^    # 4\. NVIDIA driver/,/^    ;;/ { /^    ;;/!p; }' "$file")
        grep -qx 'kernel-devel-testkernel' "$tmp/nv-build"
        grep -qx 'akmods --force --kernels testkernel' "$tmp/nv-build"
      else
        kernels() { printf 'linux testkernel\nlinux-cachyos-eac signed\n'; }
        modinfo() { return 1; }
        pacman() { echo nvidia-open-dkms; }
        pkg_ok() { return 0; }
        # shellcheck disable=SC1090 # Only the normal kernel should trigger DKMS.
        source <(sed -n '/^    step "Checking the NVIDIA driver"/,/^    ;;/ { /^    ;;/!p; }' "$file")
        grep -qx 'dkms autoinstall -k testkernel' "$tmp/nv-build"
        if grep -q 'signed' "$tmp/nv-build"; then exit 1; fi
      fi
      grep -q 'vulkan-tools' "$tmp/nv-build"
    ) > "$tmp/nv-notes"
    export SCRIPT_PATH="$tmp/setup.sh"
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
    if compgen -G "$tmp/.installer-*" >/dev/null; then exit 1; fi

    firewall_up() { return 0; }
    firewalld_on() { return 0; }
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
    if [[ $os == cachyos ]]; then
      firewalld_on() { return 1; }
      ufw_on() { return 0; }
      fw_open 5353/udp
      grep -q 'ufw allow from 192.168.5.0/24 to any port 5353 proto udp' "$tmp/commands"
    fi
  )
done
# Exercise the real check helpers and ordering with no system writes.
for os in fedora cachyos; do
  (
    file="$os/$os-setup.sh"
    export HOME="$tmp/fixtures-$os"
    mkdir -p "$HOME/.config"
    # shellcheck disable=SC1090 # Only load functions from the script.
    source <(sed -n '/^x3d_section() {/,/^x3d_no_pinning()/p; /^ufw_status() {/,/^}/p; /^sunshine_unit() {/,/^# Source-bound/p' "$file")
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
    firewalld_on() { return 0; }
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
    if [[ $os == cachyos ]]; then
      firewalld_on() { return 1; }
      ufw() { printf 'Status: active\n5353/udp ALLOW 192.168.10.0/24\n'; }
      ok=0 missing=0
      check_lan
      (( ok == 1 && missing == 9 ))
      ufw() { return 1; }
      check_lan
      (( N_MISSING == 1 ))
    fi

    export SNAPSHOTS=true UPDATE=true
    root_btrfs() { return 0; }
    step() { :; }
    note() { :; }
    skip() { :; }
    need_pkgs() { :; }
    put_file() { cat >/dev/null; }
    sudo() { echo "$*" >> "$HOME/order"; }
    # shellcheck disable=SC1090 # Execute only the snapshot and upgrade blocks.
    source <(sed -n '/^# Set up rollback\|^configure_snapper() {/,/^# 2\./p' "$file")
    grep -q 'snapper .* create .*pc-setup-before-upgrade' "$HOME/order"
    awk '/pc-setup-before-upgrade/ { snap=1 } /^dnf upgrade|^pacman -Syu/ { ok=snap } END { exit !ok }' "$HOME/order"
    # A failed pre-upgrade snapshot must stop the script before any upgrade.
    sed -n '/^# Set up rollback\|^configure_snapper() {/,/^# 2\./p' "$file" > "$HOME/pre"
    sudo() { echo "$*" >> "$HOME/failed"; [[ $* != *pc-setup-before-upgrade* ]]; }
    export -f root_btrfs step skip need_pkgs put_file sudo have
    if bash -eu "$HOME/pre"; then exit 1; fi
    export -n -f root_btrfs step skip need_pkgs put_file sudo have
    grep -q 'pc-setup-before-upgrade' "$HOME/failed"
    if grep -Eq '^dnf upgrade|^pacman -Syu' "$HOME/failed"; then exit 1; fi
    if [[ $os == cachyos ]]; then
      # Declining an uncovered first upgrade must not run pacman.
      : > "$HOME/order"
      have() { return 1; }
      # shellcheck disable=SC1090 # Only the pre-upgrade guard and full upgrade.
      if (source <(sed -n '/^# Never install from partially/,/^# 2\./p' "$file") <<< n); then exit 1; fi
      [[ ! -s $HOME/order && ! -s $HOME/unexpected ]]
      have() { return 0; }
      export STEAM=true HEROIC=true ONLY_DRIVERS=false ONLY_APPS=false GPU=nvidia STEAM_GPU=lib32-nvidia-utils
      need_app() { touch "$HOME/app"; }
      flatpak_apps() { [[ -e $HOME/app ]]; }
      flathub_ready() { :; }
      hud_layer() { :; }
      getent() { return 1; }
      nv_ver() { echo 600.1; }
      gl_flatpak() { return 1; }
      flatpak() { echo "$*" >> "$HOME/gl"; }
      # shellcheck disable=SC1090 # Simulate the first gaming Flatpak.
      source <(sed -n '/^needs_flatpak_gl() {/,/^}/p; /^# 8\. Gaming/,/^# 10\. Optional/p' "$file")
      grep -q 'GL.nvidia-600-1//1.4' "$HOME/gl"
      grep -q 'GL32.nvidia-600-1//1.4' "$HOME/gl"
    fi
  )
done
echo 'Linux behavior checks passed'

# Exercise the read-only modes on a Ryzen iGPU plus a discrete Radeon.
mkdir -p "$tmp/bin" "$tmp/home" "$tmp/etc" "$tmp/pci/devices/"{igpu,0000:03:00.0}
mkdir -p "$tmp/pci/drivers/amdgpu/0000:03:00.0"
echo 'model name : AMD Ryzen 9 9950X3D 16-Core Processor' > "$tmp/cpuinfo"
echo 'vendor_id : AuthenticAMD' >> "$tmp/cpuinfo"
echo 'Fedora' > "$tmp/etc/fedora-release"
echo '[cachyos-znver4]' > "$tmp/etc/pacman.conf"
for device in "$tmp"/pci/devices/*; do
  echo 0x030000 > "$device/class"
  echo 0x1002 > "$device/vendor"
  echo 0x164e > "$device/device"
done
echo 0x7550 > "$tmp/pci/devices/0000:03:00.0/device"
for tool in systemctl dnf findmnt firewall-cmd getent; do
  ln -s /usr/bin/false "$tmp/bin/$tool"
done
# Simulate a fully provisioned system only for the apply tests.
cat > "$tmp/bin/package" <<'STUB'
#!/usr/bin/env bash
if [[ $* == 'list --app --columns=application' ]]; then echo com.heroicgameslauncher.hgl; exit; fi
if [[ ${NO_GL:-} == yes && ( $* == *Platform.GL*.nvidia* || $* == *heroic-games-launcher* ) ]]; then exit 1; fi
if [[ -n ${NV_FIXTURE:-} ]]; then
  case "$*" in
    '-q --qf %{VERSION} xorg-x11-drv-nvidia') echo "$NV_FIXTURE"; exit ;;
    '-Q nvidia-utils') echo "nvidia-utils $NV_FIXTURE-1"; exit ;;
  esac
fi
[[ ${READY:-} == yes ]] || exit 1
if [[ -n ${MISSING_PKG:-} && " $* " == *" $MISSING_PKG "* ]]; then exit 1; fi
[[ $* != '-q ffmpeg-free' ]] || exit 1
if [[ $* == *--show-runtime* ]]; then echo org.freedesktop.Platform/x86_64/25.08; fi
STUB
for tool in rpm pacman flatpak; do ln -s package "$tmp/bin/$tool"; done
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
for os in fedora cachyos; do
  export HOME="$tmp/home/$os" READY=""
  mkdir -p "$HOME"
  echo "ID=$os" > "$tmp/etc/os-release"
  sed "s|/sys/kernel/iommu_groups/|$tmp/groups/|g;s|/sys/module/|$tmp/module/|g;s|/sys/class/|$tmp/class/|g;s|/sys/kernel/security/|$tmp/security/|g;s|/proc/sys/kernel/|$tmp/kernel/|g;s|/proc/cmdline|$tmp/cmdline|g;s|/sys/bus/platform|$tmp/platform|g;s|/sys/bus/pci|$tmp/pci|g;s|/proc/cpuinfo|$tmp/cpuinfo|g;s|/etc/|$tmp/etc/|g" \
    "$os/$os-setup.sh" > "$tmp/run.sh"
  if bash "$tmp/run.sh" --check --no-dev --no-tuning --no-gaming > "$tmp/report"; then
    echo "Missing packages did not affect the exit code" >&2
    exit 1
  fi
  grep -q 'OK .*Navi 48 bound to amdgpu' "$tmp/report"
  if grep -Eq 'snapper root config|ROCm runtime|x3d-mode helper' "$tmp/report"; then exit 1; fi
  [[ ! -e $tmp/$os-setup-guide.txt ]]
  if bash "$tmp/run.sh" --diagnostics --check; then exit 1; fi
  plan() { bash "$tmp/run.sh" --preview "$@" > "$tmp/plan"; }
  check_steam() {
    local pkg
    READY=yes bash "$tmp/run.sh" --check --apps-only --steam > "$tmp/report"
    grep -q 'OK .*32-bit.*Steam' "$tmp/report"
    for pkg in "$@"; do
      if READY=yes MISSING_PKG="$pkg" bash "$tmp/run.sh" --check --apps-only --steam > "$tmp/report"; then
        echo "Steam reported ready without $pkg" >&2
        exit 1
      fi
      grep -q 'MISSING .*Steam' "$tmp/report"
      READY=yes MISSING_PKG="$pkg" plan --apps-only --steam
      grep -q 'MISSING .*Steam' "$tmp/plan"
    done
  }
  if [[ $os == fedora ]]; then check_steam mesa-dri-drivers.i686 mesa-vulkan-drivers.i686 steam-devices
  else check_steam lib32-mesa lib32-vulkan-radeon; fi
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
  if [[ $os == fedora ]]; then check_steam xorg-x11-drv-nvidia-libs.i686
  else check_steam lib32-nvidia-utils; fi
  if READY=yes NO_GL=yes bash "$tmp/run.sh" --check --apps-only --heroic > "$tmp/report"; then exit 1; fi
  grep -q 'MISSING .*Flatpak GL runtime' "$tmp/report"
  grep -q 'MISSING .*Flatpak 32-bit GL runtime' "$tmp/report"
  grep -q 'Update Flatpak runtimes' "$tmp/report"
  READY=yes NO_GL=yes plan --apps-only --gaming-tools
  grep -q 'MISSING .*Flatpak GL runtime' "$tmp/plan"
  READY=yes NO_GL=yes bash "$tmp/run.sh" --check --apps-only --firefox > "$tmp/report"
  READY=yes bash "$tmp/run.sh" --check --apps-only --heroic > "$tmp/report"
  bash "$tmp/run.sh" --health > "$tmp/report"
  grep -q 'OK .*bound to nvidia' "$tmp/report"
  grep -q 'OK .*RTX 5090, 610.20, 32607 MiB, 41 C' "$tmp/report"
  grep -q 'OK .*DRM modesetting enabled' "$tmp/report"
  plan --drivers-only
  grep -q 'OK .*matches installed libraries' "$tmp/plan"
  for row in '00000000:02:00.0, RTX, 610.20, 100, 40' '00000000:01:00.0, RTX, 610.2, 100, 40'; do
    if NV_ROW=$row bash "$tmp/run.sh" --health > "$tmp/report"; then exit 1; fi
    grep -q 'UNVERIFIED .*nvidia-smi' "$tmp/report"
  done
  NV_FIXTURE=610.21 bash "$tmp/run.sh" --health > "$tmp/report"
  grep -q 'REBOOT .*differs' "$tmp/report"
  ln -sfn ../../drivers/nouveau "$nv/driver"
  if bash "$tmp/run.sh" --health > "$tmp/report"; then exit 1; fi
  grep -q 'MISSING .*uses nouveau' "$tmp/report"
  if NV_CARD_NAME='GP104 [GeForce GTX 1080]' bash "$tmp/run.sh" --drivers-only > "$tmp/report" 2>&1; then exit 1; fi
  grep -q 'Legacy NVIDIA' "$tmp/report"
  ln -sfn ../../drivers/vfio-pci "$nv/driver"
  plan --drivers-only
  grep -q 'Navi 48 bound to amdgpu' "$tmp/plan"
  echo 0x040300 > "$nv/class"
  unset NV_FIXTURE NV_CARD_NAME
  cp tests/fixtures/linux-v1.8.0.json "$tmp/upgrade.json"
  plan --config upgrade.json
  cp "$tmp/plan" "$tmp/old-plan"
  plan --profile workstation --no-cursor --no-heroic --x3d --no-update
  cmp "$tmp/old-plan" "$tmp/plan"
  # Run on an empty Apps menu must leave the selection open.
  printf '5\nr\n3\np\nq\n' | bash "$tmp/run.sh" --menu > "$tmp/menu"
  grep -q 'Choose at least one app' "$tmp/menu"
  grep -q 'MISSING .*Node.js' "$tmp/menu"
  [[ ! -e $HOME/unexpected-sudo ]]
  # Isolate the profile manager from all other test exports.
  mkdir "$HOME/profiles"
  cp "$tmp/run.sh" "$HOME/profiles/setup.sh"
  menu() { bash "$HOME/profiles/setup.sh" --menu > "$tmp/menu"; }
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
  printf '3\n3\np\nq\n' | bash "$tmp/run.sh" --menu > "$tmp/menu"
  grep -q 'MISSING .*Node.js' "$tmp/menu"
  [[ ! -e $tmp/$os-setup-guide.txt && ! -e $HOME/unexpected-sudo && ! -e $tmp/$os-x3d-files.txt ]]
  # Start from inherited apps, remove individual choices and save the exact plan.
  echo v1.8.0 > "$tmp/VERSION.txt"
  [[ $(bash "$tmp/run.sh" --version) == v1.8.0 ]]
  printf '2\nworkstation\n6 7 12 13 15\np\ns\n%s-menu.json\nq\n' "$os" |
    bash "$tmp/run.sh" --menu > "$tmp/menu"
  grep -Fq '[x] cursor' "$tmp/menu"
  grep -Fq '[ ] cursor' "$tmp/menu"
  grep -Fq 'Preview (workstation)' "$tmp/menu"
  plan --config "$os-menu.json"
  for term in 'VS Code' OpenCode 'Codex CLI' 'ProtonUp-Qt' GameMode Firefox; do grep -q "$term" "$tmp/plan"; done
  if grep -Eq 'Cursor|Claude Code|Chromium|Steam|Heroic' "$tmp/plan"; then exit 1; fi
  cp "$tmp/plan" "$tmp/expected"
  plan --profile workstation --no-cursor --no-claude --no-steam --no-heroic --firefox
  cmp "$tmp/plan" "$tmp/expected"
  cp "$tmp/$os-menu.json" "$tmp/my-pc.json"
  printf '9\n6 12\ns\n%s-edited.json\nq\n' "$os" | bash "$tmp/run.sh" --menu > "$tmp/menu"
  plan --config "$os-edited.json"
  grep -q 'Cursor' "$tmp/plan"
  grep -q 'Steam' "$tmp/plan"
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
  bash "$tmp/run.sh" --diagnostics --config "$os-menu.json" --lan=192.168.10.0/24
  selected_archive=$(find "$tmp" -name "$os-diagnostics-*.tar.gz" -print -quit)
  tar -xOzf "$selected_archive" system.txt > "$tmp/metadata"
  grep -q 'Setup version: v1.8.0' "$tmp/metadata"
  grep -q 'LAN sharing: enabled' "$tmp/metadata"
  grep -q 'System upgrade: true' "$tmp/metadata"
  grep -q 'Profile: workstation' "$tmp/metadata"
  if grep -Eq 'cursor|steam|heroic|menu.json' "$tmp/metadata"; then exit 1; fi
  tar -xOzf "$selected_archive" setup-check.txt > "$tmp/check"
  grep -q 'OpenCode' "$tmp/check"
  grep -Fq 'Sharing with [subnet]' "$tmp/check"
  if grep -Fq '192.168.10.0' "$tmp/check"; then exit 1; fi
  if grep -Eq 'Cursor|Steam|Heroic' "$tmp/check"; then exit 1; fi
  mv "$selected_archive" "$tmp/selected.tar.gz"
  for profile in gaming minimal developer workstation default; do
    choices=(--profile "$profile")
    if [[ $profile == gaming ]]; then choices+=(--x3d --python --no-update); fi
    file="$os-$profile.json"
    bash "$tmp/run.sh" --export-config "$file" "${choices[@]}"
    plan "${choices[@]}"
    cp "$tmp/plan" "$tmp/first"
    plan --config "$file"
    cmp "$tmp/first" "$tmp/plan"
    if [[ $profile == gaming ]]; then
      grep -q 'Will check X3D support' "$tmp/plan"
      if plan --config "$file" --no-gaming; then exit 1; fi
    fi
    cp "$tmp/$file" "$tmp/my-pc.json"
    plan --profile custom
    cmp "$tmp/first" "$tmp/plan"
  done
  if plan --check || plan --no-dev --python || plan --drivers-only --steam ||
     plan --no-gaming --heroic || plan --profile unknown || plan --apps-only ||
     plan --config ../outside.json || plan --export-config bad.json; then exit 1; fi
  echo '{' > "$tmp/bad.json"
  if plan --config bad.json 2>"$tmp/error"; then exit 1; fi
  grep -q 'Invalid JSON at line' "$tmp/error"
  if bash "$tmp/run.sh" --export-config bad.json 2>"$tmp/error"; then exit 1; fi
  grep -q 'Profile already exists' "$tmp/error"
  grep -qx '{' "$tmp/bad.json"
  # Export must not create something larger than the reader accepts.
  many=()
  for ((i=0; i<1000; i++)); do many+=(--no-cursor); done
  if bash "$tmp/run.sh" --export-config too-long.json "${many[@]}" 2>"$tmp/error"; then exit 1; fi
  grep -q 'too large to reload' "$tmp/error"
  [[ ! -e $tmp/too-long.json ]]
  for bad in '{"profile":"gaming","options":["--x3d;echo bad"]}' \
      '{' '{}' '{"profile":"gaming","options":["--undo-eac"]}' \
      '{"profile":"gaming","options":["--check"]}' '{"profile":"minimal","options":["--unknown"]}' \
      '{"profile":"gaming","profile":"default","options":[]}' '{"profile":"minimal","options":["--node;echo bad"]}'; do
    echo "$bad" > "$tmp/bad.json"
    if plan --config bad.json 2>/dev/null; then exit 1; fi
  done
  (
    # shellcheck disable=SC1090 # Only the user GameMode file in a temporary HOME.
    source <(sed -n '/^x3d_hooks_file() {/,/^}/p' "$tmp/run.sh")
    mkdir -p "$HOME/.config"
    x3d_hooks_file > "$HOME/.config/gamemode.ini"
    echo hooks > "$tmp/$os-x3d-files.txt"
    echo custom >> "$HOME/.config/gamemode.ini"
    if bash "$tmp/run.sh" --undo-x3d; then exit 1; fi
    [[ -s $HOME/.config/gamemode.ini && -e $tmp/$os-x3d-files.txt ]]
    x3d_hooks_file > "$HOME/.config/gamemode.ini"
    bash "$tmp/run.sh" --undo-x3d
    [[ ! -e $HOME/.config/gamemode.ini && ! -e $tmp/$os-x3d-files.txt ]]
    rmdir "$HOME/.config"
  )
  bash "$tmp/run.sh" --diagnostics
  archive="$(find "$tmp" -name "$os-diagnostics-*.tar.gz" -print -quit)"
  [[ $(tar -tzf "$archive" | wc -l) == 3 && ! -e $tmp/$os-setup-guide.txt ]]
  [[ $(stat -c '%a' "$archive") == 600 ]]
  tar -xOzf "$archive" kernel.txt > "$tmp/kernel-log"
  grep -q 'amdgpu timeout' "$tmp/kernel-log"
  if grep -Eq 'unrelated-secret|hide-this|192.168.9.33|example.invalid|sample|private-key|command line' "$tmp/kernel-log"; then exit 1; fi
  if compgen -G "$tmp/.diagnostics-*" >/dev/null; then exit 1; fi
  if FREE_SPACE=42 bash "$tmp/run.sh" --no-dev > "$tmp/report" 2>&1; then exit 1; fi
  grep -q 'at least 1 GiB' "$tmp/report"
  (
    # shellcheck disable=SC1090 # Test the package diff with a fake database.
    source <(sed -n '/^package_summary() {/,/^}/p' "$tmp/run.sh")
    package_inventory() { printf 'pkg1 2\npkg2 1\npkg3 1\n'; }
    export PKG_BEFORE=$'pkg1 1\npkg2 1'
    [[ $(package_summary) == 'Native packages added 1, versions changed 1' ]]
  )
  bash "$tmp/run.sh" --guide --lan=192.168.10.0/24
  grep -q 'Run rocminfo after reboot' "$tmp/$os-setup-guide.txt"
  grep -q 'DRI_PRIME=pci-0000_03_00_0!' "$tmp/$os-setup-guide.txt"
  if bash "$tmp/run.sh" --guide --lan=0.0.0.0/0; then exit 1; fi
  if bash "$tmp/run.sh" --check --eac --no-gaming; then exit 1; fi
  if bash "$tmp/run.sh" --lan=192.168.10.0/24 --no-tuning; then exit 1; fi
  grep -q 'easy.ac/support/articles#linux-setup' "$tmp/$os-setup-guide.txt"
  [[ ! -e $HOME/unexpected-sudo ]]
  bash "$tmp/run.sh" --guide --profile developer
  if grep -Eq 'Run rocminfo after reboot|Open Steam once to finish' "$tmp/$os-setup-guide.txt"; then exit 1; fi
  export READY=yes
  # The rustup executable alone does not mean a compiler is ready.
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
    if bash "$tmp/run.sh" --check --apps-only --rust > "$tmp/report"; then exit 1; fi
    grep -q 'MISSING .*Rust (rustup)' "$tmp/report"
    [[ ! -e $RUSTUP_HOME/settings.toml && ! -e $RUSTUP_HOME/changes ]]
    touch "$RUSTUP_HOME/settings.toml"
    plan --apps-only --rust
    grep -q 'MISSING .*Rust (rustup)' "$tmp/plan"
    [[ ! -e $RUSTUP_HOME/changes ]]
    bash "$tmp/run.sh" --apps-only --rust > "$tmp/report"
    grep -q 'OK .*Rust (rustup)' "$tmp/report"
    grep -qx 'default stable' "$RUSTUP_HOME/changes"
    echo nightly > "$RUSTUP_HOME/settings.toml"
    mv "$RUSTUP_HOME/fmt" "$RUSTUP_HOME/previous-fmt"
    if bash "$tmp/run.sh" --check --apps-only --rust > "$tmp/report"; then exit 1; fi
    bash "$tmp/run.sh" --apps-only --rust > "$tmp/report"
    grep -qx 'component add --toolchain nightly rustfmt' "$RUSTUP_HOME/changes"
    bash "$tmp/run.sh" --apps-only --rust > "$tmp/report"
    grep -q 'already done: Rust components for nightly' "$tmp/report"
    touch "$RUSTUP_HOME/broken"
    if bash "$tmp/run.sh" --apps-only --rust > "$tmp/report" 2>&1; then exit 1; fi
    [[ $(wc -l < "$RUSTUP_HOME/changes") == 3 ]]
  )
  plan --profile gaming
  grep -q 'OK .*Steam' "$tmp/plan"
  bash "$tmp/run.sh" --apps-only --browsers --no-chromium > "$tmp/report"
  grep -q 'OK .*Firefox' "$tmp/report"
  if grep -q Chromium "$tmp/report"; then exit 1; fi
  bash "$tmp/run.sh" --apps-only --node --steam --browsers > "$tmp/report"
  grep -q 'OK .*Node.js' "$tmp/report"
  grep -q 'OK .*Firefox' "$tmp/report"
  grep -q 'OK .*Steam' "$tmp/report"
  if grep -Eq 'ROCm|Heroic|Compiler|Checking Radeon|Installing AMD' "$tmp/report"; then exit 1; fi
  [[ ! -e $HOME/unexpected-sudo ]]
  (
    # Simulate unavailable packages without ever touching the host database.
    # shellcheck disable=SC1090
    source <(sed -n '/^need_pkgs() {/,/^}/p' "$tmp/run.sh")
    MANUAL=false
    note() { :; }
    pkg_avail() { return 1; }
    rpm() { return 1; }
    pacman() { echo unknown-package; return 127; }
    sudo() { return 1; }
    if [[ $os == cachyos ]]; then
      need_pkgs unknown-package
      $MANUAL
      pacman() { return 2; }
      if need_pkgs unknown-package; then exit 1; fi
    elif need_pkgs unknown-package; then exit 1; fi
  )
  run_setup() {
    bash "$tmp/run.sh" --no-dev --no-update "$@" </dev/null > "$tmp/report"
  }
  run_setup
  grep -Fq 'run.sh --check --no-dev --no-update' "$tmp/report"
  grep -Fq 'run.sh --check --no-dev --no-update' "$tmp/$os-setup-guide.txt"
  grep -q 'Checks missing or unverified' "$tmp/report"
  if grep -Eq 'System tuning|snapper root config|x3d-mode helper' "$tmp/report"; then exit 1; fi
  [[ ! -e $HOME/.config && ! -e $HOME/changes ]]
  if bash "$tmp/run.sh" --check --no-dev --lan=192.168.10.0/24 --sunshine > "$tmp/report"; then exit 1; fi
  grep -q 'Sharing with 192.168.10.0/24' "$tmp/report"
  grep -q 'MISSING .*Sunshine user service' "$tmp/report"
  if run_setup --x3d; then exit 1; fi
  grep -q 'X3D driver inactive' "$tmp/report"
  grep -q 'MISSING .*X3D driver active' "$tmp/report"
  if [[ $os == cachyos ]]; then
    bash "$tmp/run.sh" --check --eac > "$tmp/report" || true
    grep -q 'sudo eac-status' "$tmp/report"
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
  state="$tmp/fedora-eac-args.txt"
  eac() { bash "$tmp/run.sh" "$@" > "$tmp/report" 2>&1; }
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
