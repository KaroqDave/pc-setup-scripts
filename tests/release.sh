#!/usr/bin/env bash
# Run on the archives built from this checkout, before publishing them.
set -euo pipefail
version=${1:?Supply the release tag}
[[ $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
dist=$(realpath "${2:-dist}")
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

# Check the exact release assets as well as both digests.
archives=("linux-setup-$version.tar.gz" "windows-setup-$version.zip")
(
  cd "$dist"
  diff -u <(printf '%s\n' SHA256SUMS.txt "${archives[@]}" | LC_ALL=C sort) \
          <(find . -mindepth 1 -maxdepth 1 -printf '%f\n' | LC_ALL=C sort)
  sha256sum "${archives[@]}" | cmp - SHA256SUMS.txt
)
printf '%s\n' "$version" > "$tmp/version"

name="linux-setup-$version"
tar -xzf "$dist/$name.tar.gz" -C "$tmp"
script="$tmp/$name/linux-setup.sh"
cmp "$tmp/version" "$tmp/$name/VERSION.txt"
for file in linux-setup.sh README.txt lib/common.sh distros/fedora.sh distros/bazzite.sh distros/cachyos.sh distros/ubuntu.sh; do
  cmp "linux/$file" "$tmp/$name/$file"
done
[[ -x $script ]]
for sh_file in "$tmp/$name"/*.sh "$tmp/$name"/lib/*.sh "$tmp/$name"/distros/*.sh; do
  bash -n "$sh_file"
done
[[ $("$script" --version) == "$version" ]]
"$script" --help > "$tmp/help"
grep -q -- '--steam' "$tmp/help"
grep -q -- '--flatpak' "$tmp/help"

name="windows-setup-$version"
unzip -q "$dist/$name.zip" -d "$tmp"
cmp "$tmp/version" "$tmp/$name/VERSION.txt"
for file in README.txt windows-setup.cmd windows-setup.ps1 windows-diagnostics.ps1 \
            lib/options.ps1 lib/catalog.ps1 lib/hardware.ps1 lib/updates.ps1 lib/report.ps1 lib/install.ps1; do
  cmp "windows/$file" "$tmp/$name/$file"
done
if command -v pwsh >/dev/null 2>&1 || [[ -n ${GITHUB_ACTIONS:-} ]]; then
  [[ $(pwsh -NoProfile -File "$tmp/$name/windows-setup.ps1" -version) == "$version" ]]
  pwsh -NoProfile -File "$tmp/$name/windows-setup.ps1" -help > "$tmp/help"
  grep -q -- '-profile' "$tmp/help"
fi
echo "Verified $version archives and checksums."
