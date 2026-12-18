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

    @patch.object(audit.subprocess, 'check_output')
    def test_manifest(self, request):
        request.return_value = '[{"type":"dir","name":"1.0"}]'
        audit.manifest('Example.C++')
        self.assertTrue(request.call_args.args[0][-1].endswith('/e/Example/C%2B%2B'))
        request.return_value = '[]'
        with self.assertRaisesRegex(ValueError, 'No published'):
            audit.manifest('Example.Missing')


if __name__ == '__main__':
    unittest.main()
