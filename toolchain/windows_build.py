"""Build Windows x64 once and package both editions from the same clean files."""
import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
CLIENT = ROOT / 'apps/client'
BUILD = CLIENT / 'build/windows/x64'
BUNDLE = BUILD / 'runner/Release'
PACKAGING = CLIENT / 'windows/packaging'
MARKER = 'PureLive-Astra-Portable.txt'


def version():
    spec = (CLIENT / 'pubspec.yaml').read_text(encoding='utf-8')
    match = re.search(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+(?:-[a-zA-Z0-9.-]+)?)\+([0-9]+)\s*$', spec, re.M)
    if not match:
        raise ValueError('Expected a version and build number in pubspec.yaml')
    return match.groups()


def stage(bundle, manifest, destination):
    # CMake omits the runner and the WebView loader copied by MSBuild.
    # Never glob the output folder: it may have been launched locally.
    external = {'astra.exe', 'WebView2Loader.dll'}
    files = set(external)
    for line in manifest.read_text(encoding='utf-8-sig').splitlines():
        source = Path(line)
        relative = source.relative_to(bundle).as_posix()
        if not (relative.startswith('data/flutter_assets/') or
                relative in ('data/icudtl.dat', 'data/app.so') or
                '/' not in relative and relative.lower().endswith('.dll')):
            raise ValueError(f'Unexpected installation entry: {relative}')
        files.add(relative)
    required = external | {
        'data/app.so', 'data/icudtl.dat', 'data/flutter_assets/AssetManifest.bin',
        'data/flutter_assets/NOTICES.Z', 'libmpv-2.dll', 'flutter_windows.dll',
        'libwebrtc.dll', 'sqlite3.dll', 'cnativeapi.dll',
        # The runner links these plugins at startup. A truncated install
        # manifest must fail here, even if the DLLs remain in Release/.
        'bonsoir_windows_plugin.dll', 'connectivity_plus_plugin.dll',
        'flutter_inappwebview_windows_plugin.dll', 'flutter_webrtc_plugin.dll',
        'media_kit_libs_windows_video_plugin.dll', 'media_kit_video_plugin.dll',
        'url_launcher_windows_plugin.dll',
    }
    if not required <= files:
        raise ValueError(f'Incomplete Release manifest: {sorted(required - files)}')
    for name in sorted(files):
        src = bundle / name
        if (not src.is_file() or src.resolve() != bundle.resolve() / name or
                '..' in Path(name).parts or (name in required and not src.stat().st_size)):
            raise ValueError(f'Invalid Release file: {name}')
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, target)
    shutil.copyfile(ROOT / 'LICENSE', destination / 'LICENSE')


def package(output, iscc):
    release, build = version()
    stem = f'PureLive-{release}-{build}-windows-x64'
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output) as tmp:
        work = Path(tmp).resolve()
        bundle = work / 'client'
        stage(BUNDLE, BUILD / 'install_manifest.txt', bundle)
        # The Inno preprocessor compares both the numerical PE resource and
        # the full product version with pubspec before either file is handed out.
        subprocess.run([iscc, '/Q', f'/O{work}', f'/DBundle={bundle}',
                        f'/DClientVersion={release}+{build}', str(PACKAGING / 'astra.iss')], check=True)
        setup = work / (stem + '-setup.exe')
        if not setup.is_file() or not setup.stat().st_size:
            raise ValueError('Unexpected installer version or filename')
        portable = work / (stem + '-portable.zip')
        with zipfile.ZipFile(portable, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
            for file in sorted(bundle.rglob('*')):
                if file.is_file():
                    archive.write(file, file.relative_to(bundle))
            archive.write(PACKAGING / MARKER, MARKER)
        for artifact in (setup, portable):
            digest = hashlib.sha256()
            with artifact.open('rb') as stream:
                for block in iter(lambda: stream.read(1024 * 1024), b''):
                    digest.update(block)
            target = output / artifact.name
            artifact.replace(target)
            print(f'{digest.hexdigest()}  {target}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pack-only', action='store_true', help='Reuse the current local release build')
    parser.add_argument('--output', type=Path, default=CLIENT / 'build/installers')
    parser.add_argument('--iscc', default=os.getenv('PURELIVE_ISCC') or shutil.which('ISCC.exe'))
    args = parser.parse_args()
    if os.name != 'nt' or not args.iscc or not Path(args.iscc).is_file():
        parser.error('Run on Windows with Inno Setup. Set PURELIVE_ISCC or pass --iscc.')
    if not args.pack_only:
        flutter = shutil.which('flutter.bat')
        if not flutter or not shutil.which('nuget.exe'):
            parser.error('Add Flutter and NuGet to PATH')
        subprocess.run([flutter, 'pub', 'get', '--enforce-lockfile'], cwd=CLIENT, check=True)
        subprocess.run([flutter, 'build', 'windows', '--release', '--no-pub'], cwd=CLIENT, check=True)
    package(args.output.resolve(), args.iscc)


if __name__ == '__main__':
    main()
