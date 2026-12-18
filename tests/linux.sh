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
    source <(sed -n '/^put_file() {/,/^}/p; /^verified_installer() (/,/^)/p; /^fw_open() {/,/^}/p' "$file")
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
[[ ${READY:-} == yes ]] || exit 1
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
[[ $1 == --update-kernel=ALL ]]
case "$2" in
  --args=*) sed -i "/^args=/s|\"$| ${2#*=}\"|" "$HOME/entries" ;;
  --remove-args=*)
    for arg in ${2#*=}; do sed -i "s| $arg||g" "$HOME/entries"; done ;;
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
export HOME="$tmp/home" PATH="$tmp/bin:$PATH"
for os in fedora cachyos; do
  export HOME="$tmp/home/$os" READY=""
  mkdir -p "$HOME"
  echo "ID=$os" > "$tmp/etc/os-release"
  sed "s|/sys/class/|$tmp/class/|g;s|/sys/kernel/security/|$tmp/security/|g;s|/proc/sys/kernel/|$tmp/kernel/|g;s|/proc/cmdline|$tmp/cmdline|g;s|/sys/bus/platform|$tmp/platform|g;s|/sys/bus/pci|$tmp/pci|g;s|/proc/cpuinfo|$tmp/cpuinfo|g;s|/etc/|$tmp/etc/|g" \
    "$os/$os-setup.sh" > "$tmp/run.sh"
  if bash "$tmp/run.sh" --check --no-dev --no-tuning --no-gaming > "$tmp/report"; then
    echo "Missing packages did not affect the exit code" >&2
    exit 1
  fi
  grep -q 'OK .*Navi 48 bound to amdgpu' "$tmp/report"
  if grep -Eq 'snapper root config|ROCm runtime|x3d-mode helper' "$tmp/report"; then exit 1; fi
  [[ ! -e $tmp/$os-setup-guide.txt ]]
  bash "$tmp/run.sh" --guide --lan=192.168.10.0/24
  grep -q 'DRI_PRIME=pci-0000_03_00_0!' "$tmp/$os-setup-guide.txt"
  if bash "$tmp/run.sh" --guide --lan=0.0.0.0/0; then exit 1; fi
  if bash "$tmp/run.sh" --check --eac --no-gaming; then exit 1; fi
  if bash "$tmp/run.sh" --lan=192.168.10.0/24 --no-tuning; then exit 1; fi
  grep -q 'easy.ac/support/articles#linux-setup' "$tmp/$os-setup-guide.txt"
  [[ ! -e $HOME/unexpected-sudo ]]
  export READY=yes
  run_setup() {
    bash "$tmp/run.sh" --no-dev --no-update "$@" </dev/null > "$tmp/report"
  }
  run_setup
  if grep -Eq 'System tuning|snapper root config|x3d-mode helper' "$tmp/report"; then exit 1; fi
  [[ ! -e $HOME/.config && ! -e $HOME/changes ]]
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
  for arg in 'iommu=pt' 'lockdown=confidentiality' 'intel_iommu=off' 'amd_iommu=off' 'lockdown=integrity'; do
    printf 'index=0\nargs="quiet %s"\nindex=1\nargs="quiet"\n' "$arg" > "$HOME/entries"
    if eac --eac <<< y; then exit 1; fi
    [[ ! -e $state && ! -e $HOME/changes ]]
  done
  printf 'index=0\nargs="quiet lockdown=integrity"\nindex=1\nargs="ro lockdown=integrity"\n' > "$HOME/entries"
  cp "$HOME/entries" "$HOME/before"
  if eac --eac <<< n; then exit 1; fi
  [[ ! -e $state && ! -e $HOME/changes ]]
  eac --eac <<< y
  [[ $(wc -l < "$state") == 3 ]]
  if grep -q lockdown "$state"; then exit 1; fi
  eac --eac </dev/null
  [[ $(wc -l < "$HOME/changes") == 1 ]]
  echo "lockdown=integrity $(paste -sd' ' "$state")" > "$tmp/cmdline"
  echo 1 > "$tmp/kernel/kexec_load_disabled"
  eac --check --eac
  cp "$state" "$HOME/original"
  echo 'unrelated=option' >> "$state"
  if eac --undo-eac <<< y; then exit 1; fi
  [[ $(wc -l < "$HOME/changes") == 1 ]]
  cp "$HOME/original" "$state"
  eac --undo-eac <<< y
  cmp "$HOME/before" "$HOME/entries"
  [[ ! -e $state && ! -e $HOME/unexpected-sudo ]]
done
echo 'Linux simulated setup, check, guide and EAC v2 tests passed'
