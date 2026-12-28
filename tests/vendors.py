"""Offline regression tests for the scheduled download checks."""
import hashlib
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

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

    def test_catalog_versions(self):
        pattern = r'App-([\d.]+)\.zip'
        current = 'App-2.9.zip'
        self.assertIn('No newer', audit.version_status(current, current, pattern))
        self.assertIn('unavailable', audit.version_status('', current, pattern))
        with self.assertRaisesRegex(ValueError, '2.10'):
            audit.version_status('App-2.10.zip App-2.1.zip', current, pattern)

    def test_dynamic_catalog(self):
        page = 'https://www.corsair.com/de/de/s/downloads'
        with tempfile.TemporaryDirectory() as folder:
            dom = Path(folder) / 'catalog'
            with patch.dict(audit.os.environ, CORSAIR_DOM=str(dom)):
                self.assertIn('unavailable', audit.catalog_status(page, 'v1.zip', r'v(\d+)', ''))
                dom.write_text('v2.zip')
                with self.assertRaisesRegex(ValueError, 'New installer version'):
                    audit.catalog_status(page, 'v1.zip', r'v(\d+)', '')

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
