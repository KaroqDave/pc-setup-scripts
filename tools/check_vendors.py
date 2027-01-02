"""Read-only download audit. Never execute remote files or update pins."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from urllib.parse import quote, urlencode, urlsplit

ROOT = Path(__file__).resolve().parents[1]


def inventory():
    win_files = [ROOT / 'windows/windows-setup.ps1', *sorted((ROOT / 'windows/lib').glob('*.ps1'))]
    win = '\n'.join(p.read_text() for p in win_files)
    urls = dict(re.findall(r"^\$(\w+) = '(https://[^']+)'", win, re.M))
    pins = {}
    linux_pins = 0
    for path in sorted((ROOT / 'linux').rglob('*.sh')):
        script = path.read_text()
        count = script.count('verified_installer https:')
        if not count:
            continue
        entries = re.findall(r'verified_installer (https://\S+)\s*\\\s+([a-f0-9]{64})\b', script)
        if len(entries) != count:
            raise ValueError(f'Check the installer declarations in {path.relative_to(ROOT)}')
        for url, digest in entries:
            linux_pins += 1
            if pins.setdefault(url, digest) != digest:
                raise ValueError(f'Conflicting hashes for {url}')
    if linux_pins < 4:
        raise ValueError('Check the Linux installer declarations')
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


def fetch(url, dest, headers=()):
    # curl enforces HTTPS across all redirects. Nothing is piped into a shell.
    header_args = [arg for header in headers for arg in ('--header', header)]
    subprocess.run(['curl', '-q', '--proto', '=https', '--proto-redir', '=https',
                    '--fail', '--silent', '--show-error', '--location',
                    '--retry', '2', '--connect-timeout', '12', '--max-time', '180',
                    '--max-filesize', '536870912', '--output', str(dest), *header_args, '--', url], check=True)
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


def corsair_plugin_version(item, pattern):
    filename = urlsplit(item.get('url') or '').path.rsplit('/', 1)[-1]
    match = re.fullmatch(pattern, filename, re.I)
    if not match and (item.get('title') or '').casefold() != 'corsair rgb memory plugin for asus aura sync':
        return None
    version = (item.get('version') or '').strip().lstrip('vV')
    if match:
        if version and version != match[1]:
            raise ValueError('Corsair plugin version disagrees with its ZIP filename')
        version = match[1]
    if not re.fullmatch(r'[0-9]+(?:\.[0-9]+)+', version):
        raise ValueError('Invalid Corsair Aura Sync plugin version')
    return version


def corsair_versions(dest, pattern):
    # The public downloads page shows only the first six items before a search.
    # Use its read-only search and storefront headers, without a browser session.
    headers = ('x-pylot-backend: corsair', 'Store: default', 'x-pylot-query: downloads',
               'locale: en', 'region: US')
    versions = []
    for page in range(1, 11):
        query = ('query downloads{downloads(keywordSearch:"Aura",page:"download",'
                 f'pageSize:25,currentPage:{page})'
                 '{items{title url version} page_info{current_page total_pages}}}')
        endpoint = 'https://www.corsair.com/graphql?' + urlencode({
            'query': query, 'operationName': 'downloads', 'locale': 'en-US',
        })
        fetch(endpoint, dest, headers)
        response = json.loads(dest.read_bytes())
        try:
            catalog = response['data']['downloads']
            info = catalog['page_info']
            items = catalog['items']
            if (response.get('errors') or info['current_page'] != page
                    or not isinstance(info['total_pages'], int) or not isinstance(items, list)):
                raise ValueError('Incomplete Corsair download results')
            for item in items:
                version = corsair_plugin_version(item, pattern)
                if version:
                    versions.append(version)
            if page >= info['total_pages']:
                return versions
        except (KeyError, TypeError, AttributeError) as error:
            raise ValueError('Invalid Corsair downloads response') from error
    raise ValueError('Too many pages in Corsair Aura search')


def catalog_status(page, url, pattern, dest):
    if urlsplit(page).hostname == 'www.corsair.com':
        versions = corsair_versions(dest, pattern)
    else:
        fetch(page, dest)
        versions = re.findall(pattern, dest.read_text(errors='replace'), re.I)
    if not versions:
        return 'Version unavailable in the catalog. Check the interactive catalog manually.'

    def number(v):
        return tuple(map(int, v.split('.')))
    latest = max(versions, key=number)
    if number(latest) > number(re.search(pattern, url, re.I)[1]):
        raise ValueError(f'New installer version {latest} available')
    return f'Latest listed version {latest}'


def manifest(package):
    # Check the official community manifest tree, without running any installer.
    parts = [package[0].lower(), *package.split('.')]
    path = '/'.join(quote(part, safe='') for part in parts)
    request = ['gh', 'api', 'repos/microsoft/winget-pkgs/contents/manifests/' + path]
    entries = json.loads(subprocess.check_output(request, text=True, timeout=45))
    # A subpackage such as Preview can outlive its parent. Require the exact
    # package manifest inside a version folder, including its declared ID.
    versions = [item['name'] for item in entries if item['type'] == 'dir'
                and re.match(r'^v?\d', item['name'], re.I)]
    if not versions:
        raise ValueError('No published WinGet versions')
    version = max(versions, key=lambda v: tuple(map(int, re.findall(r'\d+', v))))
    file = request[-1] + '/' + quote(version, safe='') + '/' + quote(package, safe='') + '.yaml'
    raw = subprocess.check_output(['gh', 'api', file, '-H', 'Accept: application/vnd.github.raw+json'],
                                  encoding='utf-8-sig', timeout=45)
    fields = dict(re.findall(r'(?m)^(PackageIdentifier|ManifestType|PackageVersion):[ \t]*(.+)$', raw))
    def field(name):
        # These three fields are single tokens. YAML permits trailing comments.
        value = re.split(r'[ \t]+#', fields.get(name, '').strip(), maxsplit=1)[0]
        if len(value) >= 2 and value[0] in ('"', "'") and value[-1] == value[0]:
            return value[1:-1]
        return value
    if (field('PackageIdentifier') != package or field('PackageVersion') != version
            or field('ManifestType') not in ('version', 'singleton')):
        raise ValueError('Unexpected WinGet manifest identity, version or type')


def check_executable(path):
    with path.open('rb') as data:
        header = data.read(64)
        offset = int.from_bytes(header[60:64], 'little')
        if len(header) != 64 or header[:2] != b'MZ' or not 64 <= offset <= path.stat().st_size - 24:
            raise ValueError('Invalid Windows executable header')
        data.seek(offset)
        if data.read(4) != b'PE\x00\x00':
            raise ValueError('Missing PE signature')


def main():
    pins, pages, fallback, packages = inventory()
    problems = []
    warnings = []
    catalogs = []

    def check(label, action):
        try:
            result = action()
            print(label, result or 'OK', flush=True)
            if result and result.startswith('Latest listed version'):
                catalogs.append(f'{urlsplit(label).hostname} — {result}')
            if result and result.startswith('Version unavailable'):
                warnings.append(label + ' ' + result)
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
                return catalog_status(page, url, pattern, dest)
            check(page, catalog)
        for url in fallback:
            def installer():
                fetch(url, dest)
                check_executable(dest)
            check(url, installer)
    for package in sorted(packages):
        check(package, lambda: manifest(package))
    summary = (f'Checked {len(pins)} pinned downloads, {len(pages)} vendor catalogs, '
               f'{len(fallback)} fallback links and {len(packages)} WinGet IDs. '
               f'{len(problems)} failed. Manual version checks needed for {len(warnings)} catalogs.')
    print(summary)
    if os.getenv('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as stream:
            print(summary, *[f'- {item}' for item in problems + warnings + catalogs], sep='\n', file=stream)
    return int(bool(problems))


if __name__ == '__main__':
    sys.exit(main())
