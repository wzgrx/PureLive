"""Purely synthetic release metadata, archive layout and checksum tests."""
import hashlib
import json
from pathlib import Path
import struct
from tempfile import TemporaryDirectory
import unittest
import zipfile

if __package__:
    from . import release_manifest as feed
else:
    import release_manifest as feed


def apk_layout(path, abi, block=True):
    # A placeholder entry exercises the ZIP layout only, never signature validity.
    with zipfile.ZipFile(path, 'w') as archive:
        archive.writestr('AndroidManifest.xml', b'fixture')
        archive.writestr(f'lib/{abi}/libapp.so', b'fixture')
    if block:
        data = path.read_bytes()
        pos = data.index(b'PK\x01\x02')
        entry = struct.pack('<QQIBQ', 37, 5, 0x7109871A, 0, 37) + b'APK Sig Block 42'
        path.write_bytes(data[:pos] + entry + data[pos:-6] + struct.pack('<I', pos + len(entry)) + data[-2:])


class ManifestTest(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.old, self.files, self.out = root / 'assets', root / 'files', root / 'new'
        self.old.mkdir()
        self.files.mkdir()
        page = feed.BASE + '/tag/v5.8.0+5152'
        self.history = [dict(version='5.8.0', build_number=5152, github=page, author={'name': 'test'},
                             files=[{'name': 'old.apk'}]), dict(version='1.1.3', files=[])]
        self.pointer = dict(version='5.8.0', build_number=5152, version_num=508005152, download_url=page)
        self.write_old()
        self.prefix = 'PureLive-6.3.0-16301-'
        for suffix in ('ios-unsigned.ipa', 'ios-trollstore.ipa', 'macos-universal.dmg',
                       'macos-universal.zip', 'linux-x64.tar.gz', 'windows-x64-setup.exe',
                       'windows-x64-portable.zip'):
            (self.files / (self.prefix + suffix)).write_bytes(suffix.encode())
        for abi in ('arm64-v8a', 'armeabi-v7a', 'x86_64'):
            apk_layout(self.files / f'{self.prefix}android-{abi}-release.apk', abi)
        self.apk = self.files / f'{self.prefix}android-arm64-v8a-release.apk'

    def write_old(self):
        for name, data in [('version', self.pointer), ('releases', self.history)]:
            (self.old / f'{name}.json').write_text(json.dumps(data), encoding='utf-8')

    def run_feed(self, version='6.3.0', build=16301):
        feed.generate(self.old, self.files, self.out, version, build, '版本说明', '2026-12-22')

    def test_full_feed_and_existing_output(self):
        self.run_feed()
        pointer = json.loads((self.out / 'assets/version.json').read_bytes())
        rows = json.loads((self.out / 'assets/releases.json').read_bytes())
        self.assertEqual(rows[1:], self.history)
        self.assertEqual(pointer['version_num'], 603016301)
        self.assertEqual(set(pointer['platforms']), {'android', 'windows', 'linux', 'macos', 'ios'})
        for platform in pointer['platforms'].values():
            self.assertEqual(platform['download_url'], rows[0]['github'])
            self.assertEqual(platform['build_number'], 16301)
        self.assertEqual(rows[0]['files'][0]['name'], feed.SUMS)
        self.assertEqual(len(rows[0]['files']), 11)
        checks = []
        for item in rows[0]['files'][1:]:
            data = (self.files / item['name']).read_bytes()
            digest = hashlib.sha256(data).hexdigest()
            self.assertEqual((item['size_bytes'], item['sha256']), (len(data), digest))
            self.assertEqual(item['url'], feed.BASE + '/download/v6.3.0+16301/' + item['name'])
            checks.append(f"{digest}  {item['name']}\n")
        self.assertEqual((self.out / feed.SUMS).read_bytes(), ''.join(checks).encode())
        with self.assertRaises(FileExistsError):
            self.run_feed()

    def test_checksums_reject_changed_file_and_duplicate(self):
        self.run_feed()
        sums = (self.out / feed.SUMS).read_bytes()
        self.out = self.out.parent / 'next'
        sidecar = self.files / feed.SUMS
        for wrong in [sums + sums, sums.split(b'\n', 1)[1]]:
            sidecar.write_bytes(wrong)
            with self.assertRaisesRegex(ValueError, 'SHA256SUMS'):
                self.run_feed()
        sidecar.write_bytes(sums)
        package = next(self.files.glob('*.exe'))
        original = package.read_bytes()
        package.write_bytes(b'x' * len(original))
        with self.assertRaisesRegex(ValueError, 'SHA256SUMS'):
            self.run_feed()
        self.assertFalse(self.out.exists())
        package.write_bytes(original)
        self.run_feed()

    def test_stable_upgrade_required(self):
        for version, build in [('6.3.0-dev.1', 16301), ('6.3.0', 16300), ('6.2.9', 16305),
                               ('6.4.0', 16300), ('6.4.0', 65536)]:
            with self.assertRaises(ValueError):
                feed.previous_feed(self.old, version, build)
        self.pointer['platforms'] = {'windows': dict(version='6.3.0', build_number=16301)}
        self.write_old()
        with self.assertRaises(ValueError):
            feed.previous_feed(self.old, '6.3.0', 16301)
        feed.previous_feed(self.old, '6.3.0', 16302)

    def test_wrong_or_extra_packages(self):
        for suffix in ('android-arm64-v8a-unsigned.apk', 'debug-signed-android-arm64-v8a-release.apk',
                       'android-universal-release.apk', 'signed-android-arm64-v8a-release.apk'):
            other = self.apk.rename(self.files / (self.prefix + suffix))
            with self.assertRaisesRegex(ValueError, 'ten stable'):
                self.run_feed()
            other.rename(self.apk)
        (self.files / 'extra').touch()
        with self.assertRaises(ValueError):
            self.run_feed()
        self.assertFalse(self.out.exists())

    def test_renamed_unsigned_and_wrong_abi(self):
        apk_layout(self.apk, 'arm64-v8a', block=False)
        with self.assertRaisesRegex(ValueError, 'signing block'):
            self.run_feed()
        apk_layout(self.apk, 'x86_64')
        with self.assertRaisesRegex(ValueError, 'dedicated'):
            self.run_feed()

    def test_signed_name_set_and_empty_file(self):
        for apk in list(self.files.glob('*.apk')):
            apk.rename(self.files / apk.name.replace('-android-', '-signed-android-'))
        self.run_feed()
        self.out = self.out.parent / 'empty'
        next(self.files.glob('*.ipa')).write_bytes(b'')
        with self.assertRaisesRegex(ValueError, 'size'):
            self.run_feed()


if __name__ == '__main__':
    unittest.main()
