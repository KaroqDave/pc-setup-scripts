"""Read-only download audit. Never execute remote files or update pins."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from urllib.parse import quote

ROOT = Path(__file__).resolve().parents[1]


def inventory():
    win = (ROOT / 'windows/windows-setup.ps1').read_text()
    urls = dict(re.findall(r"^\$(\w+) = '(https://[^']+)'", win, re.M))
    pins = {}
    for system in ('fedora', 'cachyos'):
        script = (ROOT / system / f'{system}-setup.sh').read_text()
        entries = re.findall(r'verified_installer (https://\S+)\s*\\\s+([a-f0-9]{64})\b', script)
        if not entries or len(entries) != script.count('verified_installer https:'):
            raise ValueError(f'Check the installer declarations in {system}')
        for url, digest in entries:
            if pins.setdefault(url, digest) != digest:
                raise ValueError(f'Conflicting hashes for {url}')
    aura = win.split('$CorsairAura = @{', 1)[1].split('}', 1)[0]
    plugin = re.search(r"Url = '([^']+)'", aura)[1]
    pins[plugin] = re.search(r"Sha256 = '([A-F0-9]{64})'", aura)[1].lower()
    pins[urls['MagicianUrl']] = re.search(r"\$MagicianSha256 = '([A-F0-9]{64})'", win)[1].lower()
    pages = {
        urls['MagicianPage']: (urls['MagicianUrl'], r'Samsung_Magician_Installer_Official_([\d.]+)\.exe'),
        re.search(r"Page = '([^']+)'", aura)[1]: (plugin, r'CorsairPluginForAuraSync-([\d.]+)\.zip'),
    }
    fallback = re.findall(r"Fallback = @\{ Url = '(https://[^']+)'", win)
    packages = set(re.findall(r"\bId = '([a-zA-Z0-9+_.-]+)'", win))
    packages.update(re.findall(r'winget upgrade --id ([a-zA-Z0-9+_.-]+)', win))
    if not packages or not fallback:
        raise ValueError('Check the Windows package declarations')
    return pins, pages, fallback, packages


def fetch(url, dest):
    # curl enforces HTTPS across all redirects. Nothing is piped into a shell.
    subprocess.run(['curl', '-q', '--proto', '=https', '--proto-redir', '=https',
                    '--fail', '--silent', '--show-error', '--location',
                    '--retry', '2', '--connect-timeout', '12', '--max-time', '180',
                    '--max-filesize', '536870912', '--output', str(dest), '--', url], check=True)
    if not dest.stat().st_size:
        raise ValueError('Empty download')


def pinned(url, expected, dest):
    fetch(url, dest)
    digest = hashlib.sha256()
    with dest.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(chunk)
    if digest.hexdigest() != expected:
        raise ValueError(f'Checksum changed. Review the vendor release. Observed SHA-256 {digest.hexdigest()}')


def version_status(page, url, pattern):
    versions = re.findall(pattern, page, re.I)
    if not versions:
        return 'Version unavailable in static page. Check the interactive catalog manually.'
    def number(v):
        return tuple(map(int, v.split('.')))
    latest = max(versions, key=number)
    if number(latest) > number(re.search(pattern, url, re.I)[1]):
        raise ValueError(f'New installer version {latest} available')
    return 'No newer version listed'


def manifest(package):
    # Check the official community manifest tree, without running any installer.
    parts = [package[0].lower(), *package.split('.')]
    path = '/'.join(quote(part, safe='') for part in parts)
    request = ['gh', 'api', 'repos/microsoft/winget-pkgs/contents/manifests/' + path]
    entries = json.loads(subprocess.check_output(request, text=True, timeout=45))
    if not any(item['type'] == 'dir' for item in entries):
        raise ValueError('No published WinGet versions')


def main():
    pins, pages, fallback, packages = inventory()
    problems = []
    def check(label, action):
        try:
            result = action()
            print(label, result or 'OK', flush=True)
            if result and result.startswith('Version unavailable'):
                print(f'::warning::{label} {result}')
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            problems.append(label)
            print(f'::error::{label} {error}', flush=True)

    with tempfile.TemporaryDirectory() as folder:
        dest = Path(folder) / 'download'
        for url, digest in pins.items():
            check(url, lambda: pinned(url, digest, dest))
        for page, (url, pattern) in pages.items():
            def catalog():
                fetch(page, dest)
                return version_status(dest.read_text(errors='replace'), url, pattern)
            check(page, catalog)
        for url in fallback:
            def installer():
                fetch(url, dest)
                with dest.open('rb') as data:
                    if data.read(2) != b'MZ':
                        raise ValueError('Expected a Windows executable')
            check(url, installer)
    for package in sorted(packages):
        check(package, lambda: manifest(package))
    summary = (f'Checked {len(pins)} pinned downloads, {len(pages)} vendor catalogs, '
               f'{len(fallback)} fallback links and {len(packages)} WinGet IDs. '
               f'{len(problems)} need review. See annotations for catalog warnings.')
    print(summary)
    if os.getenv('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as stream:
            print(summary, *[f'- {item}' for item in problems], sep='\n', file=stream)
    return int(bool(problems))


if __name__ == '__main__':
    sys.exit(main())
