"""Build one unsigned iOS or local macOS release and inspect its actual bundle."""
import argparse
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile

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
        if not (exe / info['CFBundleExecutable']).is_file():
            raise ValueError(f'Missing executable in {root}')
        print(f'{bundle_id} {name}+{number} ({kind})')
        return info

    if platform == 'macos':
        inspect(app / 'Contents', mac, 'APPL')
        return
    info = inspect(app, ios, 'APPL')
    if not any('purelive-share' in t.get('CFBundleURLSchemes', [])
               for t in info.get('CFBundleURLTypes', [])):
        raise ValueError('Missing legacy share URL scheme')
    extension = app / 'PlugIns/RoomShare.appex'
    share = inspect(extension, ios + '.' + suffix, 'XPC!')
    if share['NSExtension']['NSExtensionPointIdentifier'] != 'com.apple.share-services':
        raise ValueError('Incorrect share extension type')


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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('platform', choices=['ios', 'macos'])
    parser.add_argument('--identity', choices=IDS, default='standalone')
    args = parser.parse_args()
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
    env = dict(os.environ, FLUTTER_XCODE_ASTRA_RELEASE_IDENTITY=args.identity)
    subprocess.run(command, cwd=CLIENT, env=env, check=True)
    check_bundle(app, args.platform, args.identity)
    if args.platform == 'ios':
        check_mirror_encoder()


if __name__ == '__main__':
    main()
