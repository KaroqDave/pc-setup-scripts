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
for tool in systemctl rpm dnf pacman flatpak findmnt firewall-cmd; do
  ln -s /usr/bin/false "$tmp/bin/$tool"
done
cat > "$tmp/bin/sudo" <<'STUB'
#!/usr/bin/env bash
touch "$HOME/unexpected-sudo"
exit 1
STUB
chmod +x "$tmp/bin/sudo"
export HOME="$tmp/home" PATH="$tmp/bin:$PATH"
for os in fedora cachyos; do
  echo "ID=$os" > "$tmp/etc/os-release"
  sed "s|/sys/bus/pci|$tmp/pci|g;s|/proc/cpuinfo|$tmp/cpuinfo|g;s|/etc/|$tmp/etc/|g" \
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
  [[ ! -e $HOME/unexpected-sudo ]]
done
echo 'Linux check and guide modes passed'
