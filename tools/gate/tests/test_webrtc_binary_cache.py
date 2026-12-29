"""Offline native SDK cache migration and archive-integrity regressions."""
import hashlib
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[3]
RESOLVER = ROOT / 'third_party/flutter_webrtc/third_party/CMakeLists.txt'


@unittest.skipUnless(shutil.which('cmake'), 'CMake is required for the native cache regression')
class WebRtcBinaryCacheTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='purelive-webrtc-cache-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.vendor = self.root / 'vendor'
        self.vendor.mkdir()
        shutil.copyfile(RESOLVER, self.vendor / 'CMakeLists.txt')
        self.server = self.root / 'archives'
        self.server.mkdir()
        self.project = self.root / 'project'
        self.project.mkdir()
        self.build = self.root / 'build'
        (self.project / 'CMakeLists.txt').write_text(
            'cmake_minimum_required(VERSION 3.18)\nproject(cache NONE)\n'
            'set(CMAKE_SYSTEM_NAME Linux)\nset(CMAKE_SYSTEM_PROCESSOR x86_64)\n'
            'set(FLUTTER_TARGET_PLATFORM linux-x64)\n'
            f'include("{(self.vendor / "CMakeLists.txt").as_posix()}")\n'
            'if(NOT DEFINED LIBWEBRTC_ROOT_DIR)\n'
            f'  set(LIBWEBRTC_ROOT_DIR "{(self.vendor / "libwebrtc").as_posix()}")\nendif()\n'
            'file(READ "${LIBWEBRTC_ROOT_DIR}/include/fixture.txt" payload)\n'
            'file(WRITE "${CMAKE_BINARY_DIR}/payload.txt" "${payload}")\n'
        )

    def version(self, version, payload):
        folder = self.server / version
        folder.mkdir()
        archive = folder / 'libwebrtc-linux-x64-release.zip'
        with zipfile.ZipFile(archive, 'w') as z:
            z.writestr('libwebrtc/include/fixture.txt', payload)
            z.writestr('libwebrtc/lib/libwebrtc.so', payload)
        digest = hashlib.sha256(archive.read_bytes()).hexdigest()
        (self.vendor / 'libwebrtc_version.ini').write_text(
            '[libwebrtc]\n'
            f'binary_version = {version}\ndownload_url = {self.server.as_uri()}\n'
            f'sha256_linux_x64 = {digest}\n'
        )
        return archive

    def configure(self, success=True):
        result = subprocess.run(['cmake', '-S', str(self.project), '-B', str(self.build)],
                                capture_output=True, text=True, timeout=30)
        if success:
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            return (self.build / 'payload.txt').read_text()
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def test_new_version_does_not_reuse_unversioned_archive_or_extraction(self):
        legacy = self.vendor / 'libwebrtc/include'
        legacy.mkdir(parents=True)
        (legacy / 'fixture.txt').write_text('old-sdk')
        downloads = self.vendor / 'downloads'
        downloads.mkdir()
        old = downloads / 'libwebrtc-linux-x64-release.zip'
        old.write_bytes(b'legacy archive retained for rollback')
        self.version('m150.7871.10', 'new-sdk')
        self.assertEqual(self.configure(), 'new-sdk')
        self.assertEqual(old.read_bytes(), b'legacy archive retained for rollback')
        self.assertEqual((legacy / 'fixture.txt').read_text(), 'old-sdk')

    def test_second_version_has_its_own_extracted_library(self):
        self.version('m150.7871.10', 'first-sdk')
        self.assertEqual(self.configure(), 'first-sdk')
        self.version('m151.8000.01', 'second-sdk')
        self.assertEqual(self.configure(), 'second-sdk')
        first = self.vendor / 'prebuilt/m150.7871.10/linux-x64/libwebrtc/include/fixture.txt'
        self.assertEqual(first.read_text(), 'first-sdk')

    def test_a_damaged_cached_archive_is_rejected(self):
        self.version('m150.7871.10', 'verified-sdk')
        self.configure()
        archive = self.vendor / 'downloads/m150.7871.10/libwebrtc-linux-x64-release.zip'
        archive.write_bytes(b'damaged-cache')
        self.assertIn('SHA-256 mismatch', self.configure(success=False))

    def test_missing_checksum_fails_before_downloading(self):
        self.version('m150.7871.10', 'verified-sdk')
        manifest = self.vendor / 'libwebrtc_version.ini'
        manifest.write_text('\n'.join(x for x in manifest.read_text().splitlines() if not x.startswith('sha256_')))
        self.assertIn('SHA-256', self.configure(success=False))


    def test_env_override_uses_external_libwebrtc_dir(self):
        self.version('m150.7871.10', 'cached-sdk')
        external = self.root / 'external_libwebrtc'
        (external / 'include').mkdir(parents=True)
        (external / 'include/fixture.txt').write_text('external-sdk')
        env = dict(**__import__('os').environ, FLUTTER_WEBRTC_LIBWEBRTC_DIR=str(external))
        result = subprocess.run(['cmake', '-S', str(self.project), '-B', str(self.build)],
                                capture_output=True, text=True, timeout=30, env=env)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual((self.build / 'payload.txt').read_text(), 'external-sdk')


if __name__ == '__main__':
    unittest.main()
