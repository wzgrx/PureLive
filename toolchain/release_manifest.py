"""Stage an offline stable update feed. Never signs, uploads or modifies packages.

--previous points to the existing assets directory. --packages contains the
ten final files, optionally accompanied by a complete SHA256SUMS.txt.
The new output contains assets/{version,releases}.json and SHA256SUMS.txt.
For release staging pass --android-build-tools to validate installed identity,
version, original certificate and APK contents. Without it only layout is checked.
"""
import argparse
from datetime import date
import hashlib
import json
from pathlib import Path
import re
import subprocess
import zipfile

BASE = 'https://github.com/wzgrx/PureLive/releases'
ABIS = ['arm64-v8a', 'armeabi-v7a', 'x86_64']
OTHER = ['ios-trollstore.ipa', 'ios-unsigned.ipa', 'linux-x64.tar.gz',
         'macos-universal.dmg', 'macos-universal.zip',
         'windows-x64-portable.zip', 'windows-x64-setup.exe']
SUMS = 'SHA256SUMS.txt'


def stable(version):
    if not isinstance(version, str) or not re.fullmatch(r'(?:0|[1-9]\d{0,5})(?:\.(?:0|[1-9]\d?)){2}', version, re.ASCII):
        raise ValueError(f'Expected stable X.Y.Z, got {version!r}')
    return tuple(map(int, version.split('.')))


def previous_feed(folder, version, build):
    target = stable(version)
    if target < (6, 3, 0) or type(build) is not int or not 16300 < build <= 65535:
        raise ValueError('Must upgrade 6.3.0-dev.1+16300 and fit Windows FILEVERSION')
    major, minor, patch = target
    # Legacy additive field. Never recover the build from its last four digits.
    number = major * 100000000 + minor * 1000000 + patch * 10000 + build
    pointer = json.loads((folder / 'version.json').read_bytes())
    rows = json.loads((folder / 'releases.json').read_bytes())
    if not isinstance(rows, list) or not rows or not isinstance(pointer, dict):
        raise ValueError('Expected a production pointer and non-empty history array')
    first = rows[0]
    if (pointer['download_url'] != first['github'] or
            not first['github'].startswith(f'{BASE}/tag/') or
            pointer['version'] != first['version'] or pointer['build_number'] != first['build_number']):
        raise ValueError('Previous pointer and history disagree')
    for item in [pointer, *pointer.get('platforms', {}).values(), *rows]:
        old = item.get('build_number', 0)
        if (not re.fullmatch(r'0|[1-9][0-9]*', str(old)) or int(old) >= build or
                stable(item['version']) > target or item.get('version_num', 0) >= number or
                item.get('prerelease', False) is not False or item.get('draft', False) is not False):
            raise ValueError(f'Cannot upgrade {item["version"]}+{old}')
    return rows, number


def inspect_apk(stream, abi):
    # A renamed Gradle unsigned APK is still an ordinary ZIP. Android v2/v3
    # store a signing block just before the central directory.
    with zipfile.ZipFile(stream) as apk:
        names = apk.namelist()
        splits = {name.split('/')[1] for name in names if name.startswith('lib/') and name.endswith('.so')}
        if ('AndroidManifest.xml' not in names or f'lib/{abi}/libapp.so' not in names or
                splits != {abi} or apk.start_dir < 24):
            raise ValueError(f'Expected a dedicated Android {abi} release')
        stream.seek(apk.start_dir - 24)
        size = int.from_bytes(stream.read(8), 'little')
        if stream.read(16) != b'APK Sig Block 42' or not 37 <= size <= apk.start_dir - 8:
            raise ValueError(f'Missing APK signing block for {abi}')
        stream.seek(apk.start_dir - size - 8)
        if int.from_bytes(stream.read(8), 'little') != size:
            raise ValueError(f'Invalid APK signing block size for {abi}')
        end = apk.start_dir - 24
        while stream.tell() + 12 <= end:
            length = int.from_bytes(stream.read(8), 'little')
            if length <= 4 or length > end - stream.tell():
                raise ValueError(f'Invalid APK block entry for {abi}')
            if int.from_bytes(stream.read(4), 'little') in (0x7109871A, 0xF05368C0, 0x1B93AD61):
                break
            stream.seek(length - 4, 1)
        else:
            raise ValueError(f'Missing APK v2/v3 block for {abi}')
    stream.seek(0)


def fingerprint(path, abi):
    if path.is_symlink() or not path.is_file():
        raise ValueError(f'Expected a regular file: {path.name}')
    before = path.stat()
    if not 0 < before.st_size <= 2147483648:
        raise ValueError(f'Invalid package size: {path.name}')
    digest = hashlib.sha256()
    with path.open('rb') as source:
        if abi:
            inspect_apk(source, abi)
        for chunk in iter(lambda: source.read(1024 * 1024), b''):
            digest.update(chunk)
        length = source.tell()
    after = path.stat()
    if (length != before.st_size or before.st_ino != after.st_ino or
            before.st_mtime_ns != after.st_mtime_ns or length != after.st_size):
        raise ValueError(f'Package changed during hashing: {path.name}')
    return length, digest.hexdigest()


def packages(folder, version, build, *, build_tools=None):
    prefix = f'PureLive-{version}-{build}-'
    names = {path.name for path in folder.iterdir()} - {SUMS}
    for marker in ('', 'signed-'):
        apks = {f'{prefix}{marker}android-{abi}-release.apk': abi for abi in ABIS}
        expected = {*apks, *(prefix + suffix for suffix in OTHER)}
        if names == expected:
            break
    else:
        raise ValueError('Expected exactly ten stable packages, including three matching Android release APKs')
    files = {name: fingerprint(folder / name, apks.get(name)) for name in sorted(names)}
    if build_tools is not None:
        if __package__:
            from . import android_build
        else:
            import android_build
        for name, abi in apks.items():
            path = folder / name
            android_build.verify_signer(path, build_tools)
            android_build.inspect_apk(path, build_tools, android_build.IDS['upgrade'], version, build, {abi})
            if fingerprint(path, abi) != files[name]:
                raise ValueError(f'Package changed during verification: {name}')
    checks = {name: digest for name, (_, digest) in files.items()}
    sidecar = folder / SUMS
    if sidecar.is_symlink():
        raise ValueError('Unexpected checksum link')
    if sidecar.exists():
        supplied = {}
        for line in sidecar.read_text(encoding='utf-8').splitlines():
            match = re.fullmatch(r'([0-9a-fA-F]{64}) [ *](.+)', line)
            if not match or match[2] in supplied:
                raise ValueError('Invalid or duplicate SHA256SUMS entry')
            supplied[match[2]] = match[1].lower()
        if supplied != checks:
            raise ValueError('SHA256SUMS does not match all ten final files')
    sums = ''.join(f'{digest}  {name}\n' for name, digest in checks.items()).encode('ascii')
    return files, sums


def generate(previous, packages_dir, output, version, build, notes, published, *, build_tools=None):
    if output.exists() or output.is_symlink():
        raise FileExistsError(output)
    if any(output.resolve().is_relative_to(folder.resolve()) for folder in (previous, packages_dir)):
        raise ValueError('Keep the output separate from the inputs')
    if not notes.strip() or date.fromisoformat(published).isoformat() != published:
        raise ValueError('Expected release notes and a YYYY-MM-DD date')
    history, number = previous_feed(previous, version, build)
    files, sums = packages(packages_dir, version, build, build_tools=build_tools)
    tag = f'v{version}+{build}'
    page = f'{BASE}/tag/{tag}'
    common = dict(version=version, build_number=build, version_num=number, version_desc=notes.strip(),
                  prerelease=False, download_url=page)
    platforms = {key: common.copy() for key in ('android', 'windows', 'linux', 'macos', 'ios')}
    platforms['android']['android_abis'] = ABIS
    platforms['windows']['windows_msix_available'] = False
    pointer = dict(common, android_abis=ABIS, platforms=platforms, windows_msix_available=False)

    def resource(name, size):
        return dict(name=name, size=f'{size / 1048576:.2f}mb', downloads=0, url=f'{BASE}/download/{tag}/{name}')

    assets = [resource(SUMS, len(sums))]
    for name, (size, digest) in files.items():
        assets.append(dict(resource(name, size), size_bytes=size, sha256=digest))
    latest = dict(version=version, build_number=build, title=f'Pure Live v{version}（构建 {build}）',
                  date=published, github=page, author=history[0]['author'], changelog=notes.strip(), files=assets)
    ready = {SUMS: sums}
    for name, value, limit in [('releases', [latest, *history], 12 * 1024 * 1024),
                               ('version', pointer, 512 * 1024)]:
        data = (json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + '\n').encode('utf-8')
        if len(data) > limit or len(history) >= 10000:
            raise ValueError('Feed exceeds client limits')
        ready[f'assets/{name}.json'] = data
    output.mkdir(parents=True, exist_ok=False)
    (output / 'assets').mkdir()
    for name, payload in ready.items():
        with (output / name).open('xb') as dest:
            dest.write(payload)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for flag in ('previous', 'packages', 'notes', 'output'):
        parser.add_argument('--' + flag, type=Path, required=True)
    parser.add_argument('--android-build-tools', type=Path,
                        help='Verify signed APKs against the installed Android SDK build-tools directory')
    parser.add_argument('--version', required=True)
    parser.add_argument('--build', type=int, required=True)
    parser.add_argument('--date', required=True)
    args = parser.parse_args()
    try:
        generate(args.previous, args.packages, args.output, args.version, args.build,
                 args.notes.read_text(encoding='utf-8-sig'), args.date, build_tools=args.android_build_tools)
    except (OSError, ValueError, KeyError, TypeError, AttributeError, zipfile.BadZipFile, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    checked = 'Android identity and certificate verified' if args.android_build_tools else 'No signature verification'
    print(f'Staged {args.version}+{args.build} in {args.output}. {checked}. Other platforms require separate checks.')


if __name__ == '__main__':
    main()
