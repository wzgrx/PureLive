"""Build and verify unsigned standalone Android APKs from one Gradle run."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import zipfile

CLIENT = Path(__file__).resolve().parents[1] / 'apps/client'
RELEASE = CLIENT / 'build/app/outputs/apk/release'
# ELF class and e_machine. A ZIP directory alone cannot identify the binary.
ELF_ABIS = {'armeabi-v7a': (1, 40), 'arm64-v8a': (2, 183), 'x86_64': (2, 62)}
ABIS = set(ELF_ABIS)
IDS = {'astra': 'com.mystyle.purelive.astra', 'upgrade': 'com.mystyle.purelive'}
REQUIRED = {'libapp.so', 'libflutter.so', 'libmpv.so', 'libsqlite3.so',
            'libsrtdroid.so', 'libjingle_peerconnection_so.so'}


def check_library(name, abi, data):
    if (abi not in ELF_ABIS or len(data) < 20 or not data.startswith(b'\x7fELF') or
            data[5] != 1 or (data[4], struct.unpack_from('<H', data, 18)[0]) != ELF_ABIS[abi]):
        raise ValueError(f'{name}: expected a little-endian {abi} ELF')
    if data[4] == 1:
        return
    # zipalign only checks the APK container, not the loadable ELF segments.
    offset, = struct.unpack_from('<Q', data, 32)
    stride, count = struct.unpack_from('<HH', data, 54)
    loads = [struct.unpack_from('<Q', data, pos + 48)[0]
             for pos in range(offset, offset + count * stride, stride)
             if struct.unpack_from('<I', data, pos)[0] == 1]
    if not loads or min(loads) < 16384:
        raise ValueError(f'{name}: not 16 KiB aligned')


def inspect_apk(path, sdk, app_id, version, build, expected):
    subprocess.run([sdk / 'zipalign', '-c', '-P', '16', '4', path], check=True)
    info = subprocess.check_output([sdk / 'aapt2', 'dump', 'badging', path],
                                   encoding='utf-8').splitlines()
    entry = IDS['astra'] + '.MainActivity'
    checks = [f"package: name='{app_id}' versionCode='{build}' versionName='{version}'",
              "minSdkVersion:'24'", "targetSdkVersion:'37'",
              f"launchable-activity: name='{entry}'",
              f"leanback-launchable-activity: name='{entry}'"]
    for field in checks:
        if not any(line.startswith(field) for line in info):
            raise ValueError(f'{path.name}: missing {field}')
    libs = {}
    with zipfile.ZipFile(path) as apk:
        for item in apk.infolist():
            if not item.filename.startswith('lib/') or not item.filename.endswith('.so'):
                continue
            _, abi, name = item.filename.split('/')
            data = apk.read(item)
            check_library(item.filename, abi, data)
            files = libs.setdefault(abi, {})
            if name in files:
                raise ValueError(f'{path.name}: duplicate {item.filename}')
            files[name] = hashlib.sha256(data).digest()
    if libs.keys() != expected:
        raise ValueError(f'{path.name}: unexpected ABI set {sorted(libs)}')
    for abi, files in libs.items():
        missing = REQUIRED - files.keys()
        if missing:
            raise ValueError(f'{path.name} {abi}: missing {sorted(missing)}')
    return libs


# Public signing certificate used by the shipped Android application.
UPGRADE_CERT = '1e832295a696cf8210bca063e458bad0be12dfa64939d3362ff11b8f237ff7b9'


def verify_signer(path, sdk):
    # Use the SDK command directly, including on Windows. Do not rely on the
    # ZIP marker, filename, a signer label, or the presence of a local key.
    signer = sdk / 'lib/apksigner.jar'
    result = subprocess.run(['java', '-jar', signer, 'verify', '--print-certs', path],
                            capture_output=True, check=True, encoding='utf-8', errors='replace')
    digests = re.findall(r'^.*? certificate SHA-256 digest:\s*([a-fA-F0-9]{64})\s*$',
                         result.stdout, re.MULTILINE)
    if [digest.lower() for digest in digests] != [UPGRADE_CERT]:
        raise ValueError(f'{path.name}: expected the original PureLive signing certificate')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--identity', choices=IDS, default='astra')
    parser.add_argument('--pack-only', action='store_true', help='reuse existing Gradle outputs')
    parser.add_argument('--output', type=Path, default=CLIENT / 'build/installers/android')
    args = parser.parse_args()
    gradle = (CLIENT / 'android/app/build.gradle.kts').read_text(encoding='utf-8')
    tools, = re.findall(r'buildToolsVersion\s*=\s*"([^"]+)"', gradle)
    home = os.environ.get('ANDROID_HOME') or os.environ.get('ANDROID_SDK_ROOT')
    if not home:
        parser.error('Set ANDROID_HOME to the Android SDK directory')
    sdk = Path(home) / 'build-tools' / tools
    spec = (CLIENT / 'pubspec.yaml').read_text(encoding='utf-8')
    (version, build), = re.findall(r'^version:\s*([\w.-]+)\+(\d+)\s*$', spec, re.M)
    app_id = IDS[args.identity]
    if not args.pack_only:
        subprocess.run(['flutter.bat' if os.name == 'nt' else 'flutter', '--no-version-check',
                        'build', 'apk', '--release', '--no-pub', '--split-per-abi',
                        '--target-platform', 'android-arm,android-arm64,android-x64',
                        '--android-project-arg=pureliveAllApks=true',
                        '--android-project-arg=pureliveReleaseIdentity=' + args.identity],
                       cwd=CLIENT, check=True)

    meta = json.loads((RELEASE / 'output-metadata.json').read_bytes())
    if meta['applicationId'] != app_id or meta['variantName'] != 'release':
        raise ValueError('Wrong release identity or variant')
    apks = {}
    for item in meta['elements']:
        filters = item['filters']
        abi = filters[0]['value'] if filters else 'universal'
        path = RELEASE / item['outputFile']
        if (filters and (len(filters) != 1 or filters[0]['filterType'] != 'ABI') or
                abi in apks or path.parent != RELEASE or not path.name.endswith('-unsigned.apk') or
                (item['versionName'], item['versionCode']) != (version, int(build))):
            raise ValueError(f'Unexpected or stale output {path.name}')
        apks[abi] = path
    if apks.keys() != ABIS | {'universal'}:
        raise ValueError(f'Expected three standalone ABIs and universal, got {sorted(apks)}')
    combined = inspect_apk(apks['universal'], sdk, app_id, version, build, ABIS)
    for abi in sorted(ABIS):
        single = inspect_apk(apks[abi], sdk, app_id, version, build, {abi})
        if single[abi] != combined[abi]:
            raise ValueError(f'Native libraries differ between standalone and universal for {abi}')
    output = args.output / args.identity
    output.mkdir(parents=True, exist_ok=True)
    for abi, source in sorted(apks.items()):
        dest = output / f'PureLive-{version}-{build}-android-{abi}-unsigned.apk'
        shutil.copyfile(source, dest)
        with dest.open('rb') as file:
            digest = hashlib.sha256()
            for chunk in iter(lambda: file.read(1024 * 1024), b''):
                digest.update(chunk)
            print(digest.hexdigest(), dest.name)


if __name__ == '__main__':
    main()
