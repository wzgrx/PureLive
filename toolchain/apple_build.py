"""Build one unsigned iOS or local macOS release and inspect its actual bundle."""
import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import re
import stat
import subprocess
import tempfile
import zipfile

CLIENT = Path(__file__).resolve().parents[1] / 'apps/client'
# Independent expectations taken from the public 5.9.0+5153 archives.
IDS = {
    'standalone': ('com.mystyle.purelive.astra', 'RoomShare', 'com.mystyle.purelive.astra'),
    'upgrade': ('com.mystyle.purelive.liu', 'ShareExtension', 'com.mystyle.pureLive'),
}


def version():
    spec = (CLIENT / 'pubspec.yaml').read_text(encoding='utf-8')
    match = re.search(r'^version:\s*(\d+\.\d+\.\d+)(-[\w.-]+)?\+(\d+)\s*$', spec, re.M)
    if not match:
        raise ValueError('Expected a three-part version and build number in pubspec.yaml')
    return match.groups()


def check_bundle(app, platform, identity):
    ios, suffix, mac = IDS[identity]
    name, _, number = version()
    executables = set()

    def inspect(root, bundle_id, kind):
        with (root / 'Info.plist').open('rb') as source:
            info = plistlib.load(source)
        expected = dict(CFBundleIdentifier=bundle_id, CFBundleVersion=number,
                        CFBundleShortVersionString=name, CFBundlePackageType=kind)
        if platform == 'ios':
            expected['AstraShareGroup'] = 'group.' + ios
        for field, value in expected.items():
            if info.get(field) != value:
                raise ValueError(f'{root}: expected {field}={value}, got {info.get(field)!r}')
        exe = root / 'MacOS' if platform == 'macos' else root
        path = exe / info['CFBundleExecutable']
        if not path.is_file():
            raise ValueError(f'Missing executable in {root}')
        executables.add(path)
        print(f'{bundle_id} {name}+{number} ({kind})')
        return info

    if platform == 'macos':
        inspect(app / 'Contents', mac, 'APPL')
        return executables
    info = inspect(app, ios, 'APPL')
    if not any('purelive-share' in t.get('CFBundleURLSchemes', [])
               for t in info.get('CFBundleURLTypes', [])):
        raise ValueError('Missing legacy share URL scheme')
    extension = app / 'PlugIns/RoomShare.appex'
    share = inspect(extension, ios + '.' + suffix, 'XPC!')
    if share['NSExtension']['NSExtensionPointIdentifier'] != 'com.apple.share-services':
        raise ValueError('Incorrect share extension type')
    return executables


def check_mirror_encoder():
    """Use the Apple host to exercise the same AVFoundation writer built into Runner."""
    runner = CLIENT / 'ios/Runner'
    with tempfile.TemporaryDirectory(prefix='purelive-mirror-') as work:
        binary = Path(work) / 'mirror'
        subprocess.run([
            'xcrun', '--sdk', 'macosx', 'clang', '-fobjc-arc', '-fmodules', '-Wno-deprecated-declarations',
            '-I', runner, runner / 'AstraMirrorWriter.m', Path(__file__).with_name('apple_mirror_test.m'),
            '-framework', 'Foundation', '-framework', 'CoreGraphics', '-framework', 'CoreImage',
            '-framework', 'CoreMedia', '-framework', 'CoreVideo', '-framework', 'AVFoundation',
            '-o', binary,
        ], check=True)
        subprocess.run([binary, Path(work) / '1.mp4.part'], timeout=45, check=True)


def run(*args, **options):
    subprocess.run(args, check=True, **options)


def check_native(app, platform, identity, signed):
    """Validate the payload as actually delivered, including bundled native libraries."""
    executables = check_bundle(app, platform, identity)
    archs = ['arm64', 'x86_64'] if platform == 'macos' else ['arm64']
    # Check every Mach-O, including plugins without a .dylib suffix. Skip resource files.
    magic = {bytes.fromhex(h) for h in ('cffaedfe', 'feedfacf', 'cafebabe', 'cafebabf')}
    for file in app.rglob('*'):
        if file.is_symlink() or not file.is_file():
            continue
        with file.open('rb') as stream:
            if file in executables or stream.read(4) in magic:
                # Xcode 27's lipo can parse a second -verify_arch argument
                # as an input file. Read the slices for this binary explicitly.
                found = set(subprocess.check_output(['lipo', '-archs', file], text=True).split())
                missing = set(archs) - found
                if missing:
                    raise ValueError(f'{file}: missing {sorted(missing)}, found {sorted(found)}')
    share = app / 'PlugIns/RoomShare.appex'
    targets = [app, share] if platform == 'ios' else [app]
    if not signed:
        if any((p / '_CodeSignature').exists() or (p / 'embedded.mobileprovision').exists()
               for p in targets):
            raise ValueError('Expected an unsigned iOS build without profiles')
        return
    run('codesign', '--verify', '--deep', '--strict', '--all-architectures', app)
    if platform == 'ios':
        required = {'com.apple.security.application-groups': ['group.' + IDS[identity][0]]}
    else:
        required = plistlib.loads((CLIENT / 'macos/Runner/Release.entitlements').read_bytes())
    for target in targets:
        for arch in archs:
            # New codesign versions can print a human-readable description
            # unless XML is requested. Verify each signed slice independently.
            raw = subprocess.check_output([
                'codesign', '-d', '-a', arch, '--entitlements', '-', '--xml', target,
            ])
            try:
                actual = plistlib.loads(raw.strip(), fmt=plistlib.FMT_XML)
            except Exception as error:
                raise ValueError(f'{target} ({arch}): expected signed XML entitlements, got {len(raw)} bytes') from error
            if not isinstance(actual, dict):
                raise ValueError(f'Expected an entitlement dictionary for {target} ({arch})')
            debug = [key for key in ('get-task-allow', 'com.apple.security.get-task-allow')
                     if actual.get(key)]
            mismatch = [key for key, value in required.items() if actual.get(key) != value]
            if debug or mismatch:
                raise ValueError(f'Unexpected release entitlements for {target} ({arch}): '
                                 f'debug={debug}, missing or changed={mismatch}')


def check_zip(path, platform, app_name):
    """Check the ZIP container and executable modes before checking its extracted code."""
    with zipfile.ZipFile(path) as archive:
        root = 'Payload/' + app_name if platform == 'ios' else app_name + '/Contents'
        members = set(archive.namelist())
        if len(members) != len(archive.infolist()) or archive.testzip() is not None:
            raise ValueError(f'Duplicate or damaged entries in {path}')
        bundles = [root]
        if platform == 'ios':
            bundles += [f.rsplit('/', 1)[0] for f in members
                        if f.startswith(root + '/PlugIns/') and f.endswith('.appex/Info.plist')]
            if len(bundles) != 2:
                raise ValueError('Expected one share extension')
        for bundle in bundles:
            info = plistlib.loads(archive.read(bundle + '/Info.plist'))
            folder = bundle + '/MacOS' if platform == 'macos' else bundle
            entry = archive.getinfo(folder + '/' + info['CFBundleExecutable'])
            mode = entry.external_attr >> 16
            if not stat.S_ISREG(mode) or not mode & 0o111 or not entry.file_size:
                raise ValueError(f'Invalid executable {entry.filename}')


def verify_archive(path, platform, app_name, identity, signed):
    check_zip(path, platform, app_name)
    with tempfile.TemporaryDirectory(dir=path.parent) as work:
        run('ditto', '-x', '-k', path, work)
        check_native(Path(work) / ('Payload' if platform == 'ios' else '') / app_name,
                     platform, identity, signed)


def package_ios(app, identity, stem, work):
    payload = work / 'Payload'
    payload.mkdir()
    copy = payload / app.name
    run('ditto', app, copy)

    def pack(label, signed):
        path = Path(f'{stem}-ios-{label}.ipa')
        run('zip', '-qry', path, 'Payload', cwd=work)
        verify_archive(path, 'ios', app.name, identity, signed)

    pack('unsigned', False)
    # Ad-hoc signing applies only to the work copy. Preserve the unsigned build.
    group = 'group.' + IDS[identity][0]
    template = (CLIENT / 'ios/Share/RoomShare.entitlements').read_text(encoding='utf-8')
    entitlements = work / 'share.plist'
    entitlements.write_text(template.replace('$(ASTRA_SHARE_GROUP)', group), encoding='utf-8')
    embedded = (p for p in copy.rglob('*') if p.suffix in ('.framework', '.dylib')
                and not p.is_symlink())
    for child in sorted(embedded, key=lambda p: len(p.parts), reverse=True):
        run('codesign', '--force', '--sign', '-', child)
    for target in (copy / 'PlugIns/RoomShare.appex', copy):
        run('codesign', '--force', '--sign', '-', '--entitlements', entitlements, target)
    pack('trollstore', True)


def package_macos(app, identity, stem, work):
    archive = Path(f'{stem}-macos-universal.zip')
    run('ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', app, archive)
    verify_archive(archive, 'macos', app.name, identity, True)
    image = Path(f'{stem}-macos-universal.dmg')
    folder = work / 'image'
    folder.mkdir()
    run('ditto', app, folder / app.name)
    (folder / 'Applications').symlink_to('/Applications')
    run('hdiutil', 'create', '-volname', 'PureLive Astra', '-srcfolder', folder, '-format', 'UDZO', image)
    run('hdiutil', 'verify', image)
    mount = work / 'mount'
    mount.mkdir()
    run('hdiutil', 'attach', '-readonly', '-nobrowse', '-mountpoint', mount, image)
    try:
        check_native(mount / app.name, 'macos', identity, True)
    finally:
        run('hdiutil', 'detach', mount)


def package(app, platform, identity, output):
    name, suffix, number = version()
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        work = Path(temp)
        ready = work / 'verified'
        ready.mkdir()
        build = package_ios if platform == 'ios' else package_macos
        build(app, identity, ready / f'PureLive-{name}{suffix or ""}-{number}', work)
        checksums = []
        files = sorted(ready.iterdir())
        if len(files) != 2 or any(not f.is_file() or not f.stat().st_size for f in files):
            raise ValueError('Expected two nonempty packages')
        for file in files:
            digest = hashlib.sha256()
            with file.open('rb') as stream:
                for block in iter(lambda: stream.read(1024 * 1024), b''):
                    digest.update(block)
            checksums.append(f'{digest.hexdigest()}  {file.name}\n')
        (ready / 'SHA256SUMS.txt').write_text(''.join(checksums), encoding='utf-8')
        if output.exists() or output.is_symlink():
            raise FileExistsError(output)
        ready.rename(output)
        print(f'Verified {identity} packages in {output}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('platform', choices=['ios', 'macos'])
    parser.add_argument('--identity', choices=IDS, default='standalone')
    parser.add_argument('--output', type=Path, help='New directory for verified packages and SHA256SUMS.txt')
    args = parser.parse_args()
    if args.output:
        args.output = args.output.absolute()
        if args.output.exists() or args.output.is_symlink():
            parser.error(f'Output already exists: {args.output}')
    name, suffix, number = version()
    command = ['flutter', 'build', args.platform, '--release', '--no-pub',
               '--build-name=' + name, '--build-number=' + number]
    # The OS receives a numeric bundle version. Keep the preview label for
    # the app's About screen, diagnostics and update comparison.
    if suffix:
        command.append('--dart-define=PURELIVE_PRERELEASE=' + suffix)
    if args.platform == 'ios':
        command.append('--no-codesign')
        app = CLIENT / 'build/ios/iphoneos/Runner.app'
    else:
        app = CLIENT / 'build/macos/Build/Products/Release/PureLive Astra.app'
    if args.output and app.resolve() in args.output.resolve().parents:
        parser.error('Package directory must be outside the application bundle')
    env = dict(os.environ, FLUTTER_XCODE_ASTRA_RELEASE_IDENTITY=args.identity)
    if args.platform == 'macos':
        env['FLUTTER_MACOS_ARM64_ONLY'] = 'false'
    subprocess.run(command, cwd=CLIENT, env=env, check=True)
    check_bundle(app, args.platform, args.identity)
    if args.platform == 'ios':
        check_mirror_encoder()
    if args.output:
        package(app, args.platform, args.identity, args.output)


if __name__ == '__main__':
    main()
