"""Offline regression tests for the scheduled download checks."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
import check_vendors as audit


class VendorChecks(unittest.TestCase):
    def test_inventory(self):
        pins, pages, fallback, ids = audit.inventory()
        self.assertGreaterEqual(len(pins), 6)
        self.assertIn('https://opencode.ai/install', pins)
        self.assertTrue(all(len(pin) == 64 for pin in pins.values()))
        self.assertGreaterEqual(len(pages), 2)
        self.assertTrue(all(url in pins for url, _ in pages.values()))
        self.assertGreaterEqual(len(fallback), 2)
        self.assertGreaterEqual(len(ids), 43)
        self.assertTrue({'Mozilla.Firefox', 'Google.Chrome', 'Microsoft.AppInstaller'} <= ids)

    def test_changed_download_is_rejected(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(audit, 'fetch'):
            dest = Path(folder) / 'fixture'
            dest.write_bytes(b'original')
            expected = hashlib.sha256(dest.read_bytes()).hexdigest()
            audit.pinned('fixture', expected, dest)
            dest.write_bytes(b'changed')
            with self.assertRaisesRegex(ValueError, 'Checksum changed'):
                audit.pinned('fixture', expected, dest)

    @patch.object(audit, 'fetch')
    def test_catalog_versions(self, fetch):
        pattern = r'App-([\d.]+)\.zip'
        current = 'App-2.9.zip'
        with tempfile.TemporaryDirectory() as folder:
            dest = Path(folder) / 'catalog'

            def status(text):
                dest.write_text(text)
                return audit.catalog_status('https://example.com', current, pattern, dest)
            self.assertIn('Latest listed version 2.9', status(current))
            self.assertIn('unavailable', status(''))
            with self.assertRaisesRegex(ValueError, '2.10'):
                status('App-2.10.zip App-2.1.zip')

    def corsair_status(self, *pages):
        site, (_, pattern) = next((p, v) for p, v in audit.inventory()[1].items() if 'corsair' in p)
        pin = 'CorsairPluginForAuraSync-2.9.0.zip'

        def fetch(endpoint, dest, headers):
            self.assertIn('x-pylot-backend: corsair', headers)
            query = parse_qs(urlsplit(endpoint).query)['query'][0]
            self.assertIn('keywordSearch:"Aura"', query)
            self.assertIn(f'currentPage:{request.call_count})', query)
            dest.write_text(json.dumps(pages[request.call_count - 1]))

        with tempfile.TemporaryDirectory() as folder, patch.object(audit, 'fetch', side_effect=fetch) as request:
            return audit.catalog_status(site, pin, pattern, Path(folder) / 'catalog')

    @staticmethod
    def results(items, page=1, total=1):
        info = {'current_page': page, 'total_pages': total}
        return {'data': {'downloads': {'items': items, 'page_info': info}}}

    def test_corsair_plugin_search(self):
        other = {'title': 'Other Aura software', 'url': 'other.zip', 'version': '99.0.0'}
        plugin = {'url': 'https://assets.corsair.com/CorsairPluginForAuraSync-2.9.0.zip?dl=1'}
        self.assertIn('unavailable', self.corsair_status(self.results([other])))
        self.assertIn('2.9.0', self.corsair_status(self.results([other, plugin])))
        newer = {'title': 'CORSAIR RGB Memory Plugin for ASUS AURA SYNC',
                 'url': 'renamed.zip', 'version': '2.10.0'}
        with self.assertRaisesRegex(ValueError, 'New installer version 2.10.0'):
            self.corsair_status(self.results([plugin], 1, 2), self.results([newer], 2, 2))

    def test_corsair_invalid_results(self):
        mismatched = {'url': 'CorsairPluginForAuraSync-2.9.0.zip', 'version': '2.8.0'}
        for result in ({}, self.results([mismatched]), self.results([], 2, 2),
                       dict(self.results([]), errors=[{'message': 'partial results'}])):
            with self.assertRaises(ValueError):
                self.corsair_status(result)

    @patch.object(audit.subprocess, 'check_output')
    def test_manifest(self, request):
        valid = 'PackageIdentifier: Example.C++\nPackageVersion: 1.0\nManifestType: version'
        entries = '[{"type":"dir","name":"1.0"}]'
        request.side_effect = [entries, valid]
        audit.manifest('Example.C++')
        self.assertTrue(request.call_args.args[0][2].endswith('/e/Example/C%2B%2B/1.0/Example.C%2B%2B.yaml'))
        commented = valid.replace('Example.C++', 'Example.C++    # example ID').replace('1.0', '"1.0"  # version')
        request.side_effect = [entries, commented]
        audit.manifest('Example.C++')
        for wrong in ('1.1', '1.0#bad'):
            request.side_effect = [entries, commented.replace('1.0', wrong)]
            with self.assertRaisesRegex(ValueError, 'version'):
                audit.manifest('Example.C++')
        for missing in ('[]', '[{"type":"dir","name":"Preview"}]'):
            request.side_effect = [missing]
            with self.assertRaisesRegex(ValueError, 'No published'):
                audit.manifest('Example.Missing')
        request.side_effect = [entries, valid]
        with self.assertRaisesRegex(ValueError, 'identity'):
            audit.manifest('Wrong.Id')

    def test_partial_executable(self):
        with tempfile.TemporaryDirectory() as folder:
            dest = Path(folder) / 'download'
            dest.write_bytes(b'MZ' + bytes(58) + (64).to_bytes(4, 'little') + bytes(40))
            with self.assertRaisesRegex(ValueError, 'PE signature'):
                audit.check_executable(dest)
            dest.write_bytes(dest.read_bytes()[:64] + b'PE\x00\x00' + bytes(36))
            audit.check_executable(dest)


if __name__ == '__main__':
    unittest.main()
