#!/usr/bin/env bash
# Run on the archives built from this checkout, before publishing them.
set -euo pipefail
version=${1:?Supply the release tag}
[[ $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
dist=$(realpath "${2:-dist}")
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

# Check the exact release assets as well as all three digests.
archives=("cachyos-setup-$version.tar.gz" "fedora-setup-$version.tar.gz" "windows-setup-$version.zip")
(
  cd "$dist"
  diff -u <(printf '%s\n' SHA256SUMS.txt "${archives[@]}" | LC_ALL=C sort) \
          <(find . -mindepth 1 -maxdepth 1 -printf '%f\n' | LC_ALL=C sort)
  sha256sum "${archives[@]}" | cmp - SHA256SUMS.txt
)
printf '%s\n' "$version" > "$tmp/version"
for os in fedora cachyos; do
  name="$os-setup-$version"
  tar -xzf "$dist/$name.tar.gz" -C "$tmp"
  script="$tmp/$name/$os-setup.sh"
  cmp "$tmp/version" "$tmp/$name/VERSION.txt"
  cmp "$os/$os-setup.sh" "$script"
  cmp "$os/README.txt" "$tmp/$name/README.txt"
  [[ -x $script ]]
  bash -n "$script"
  [[ $("$script" --version) == "$version" ]]
  "$script" --help > "$tmp/help"
  grep -q -- '--steam' "$tmp/help"
done

name="windows-setup-$version"
unzip -q "$dist/$name.zip" -d "$tmp"
cmp "$tmp/version" "$tmp/$name/VERSION.txt"
for file in README.txt windows-setup.cmd windows-setup.ps1 windows-diagnostics.ps1; do
  cmp "windows/$file" "$tmp/$name/$file"
done
[[ $(pwsh -NoProfile -File "$tmp/$name/windows-setup.ps1" -version) == "$version" ]]
pwsh -NoProfile -File "$tmp/$name/windows-setup.ps1" -help > "$tmp/help"
grep -q -- '-profile' "$tmp/help"
echo "Verified $version archives and checksums."
