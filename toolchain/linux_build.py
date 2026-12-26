"""Build and package the standard x86-64 Linux client on Linux."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CLIENT = ROOT / 'apps/client'
BUNDLE = CLIENT / 'build/linux/x64/release/bundle'
PACKAGING = CLIENT / 'linux/packaging'


def inspect_bundle(bundle):
    meta = json.loads((bundle / 'data/flutter_assets/version.json').read_bytes())
    version, build = meta['version'], meta['build_number']
    label = f'{version}+{build}'
    spec = (CLIENT / 'pubspec.yaml').read_text(encoding='utf-8')
    if (meta['package_name'] != 'astra' or
            not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+(?:-[a-zA-Z0-9.-]+)?\+[0-9]+', label) or
            re.findall(r'^version:\s*(\S+)', spec, re.M) != [label]):
        raise ValueError(f'Unexpected or stale Linux client version {label}')

    programs = ['astra', 'astra-guest', 'astra-account']
    for name in programs + ['lib/libapp.so', 'lib/libmpv.so.2', 'lib/libmedia_kit_video_plugin.so',
                            'lib/libflutter_linux_gtk.so',
                            'data/icudtl.dat', 'data/flutter_assets/NOTICES.Z', 'data/purelive.png',
                            'share/applications/com.mystyle.purelive.astra.desktop']:
        file = bundle / name
        if not file.is_file() or not file.stat().st_size:
            raise ValueError(f'Missing Linux release component {name}')
        if name in programs and not os.access(file, os.X_OK):
            raise ValueError(f'Not executable: {name}')

    # Check with no SDK, pub-cache or mpv library paths injected by the build.
    env = dict(os.environ, LC_ALL='C')
    env.pop('LD_LIBRARY_PATH', None)
    libraries = bundle / 'lib'
    for binary in [*(bundle / name for name in programs), *sorted(libraries.glob('*.so*'))]:
        dynamic = subprocess.check_output(['readelf', '-d', binary], text=True, env=env)
        # Dart reopens the video plugin's SONAME to share its mpv instance.
        if (binary.name == 'libmedia_kit_video_plugin.so' and
                not re.search(r'\(NEEDED\).*?\[libmpv\.so\.2\]', dynamic)):
            raise ValueError('Linux video plugin must link libmpv.so.2')
        for paths in re.findall(r'\((?:RUNPATH|RPATH)\).*?\[(.*?)\]', dynamic):
            if any(not path.startswith(('$ORIGIN', '/usr/lib/')) for path in paths.split(':')):
                raise ValueError(f'Build-specific search path in {binary.name}: {paths}')
        links = subprocess.check_output(['ldd', binary], text=True, env=env, stderr=subprocess.STDOUT)
        if 'not found' in links:
            raise ValueError(f'Unresolved dependencies in {binary.name}\n{links}')
        for name, path in re.findall(r'^\s*(\S+) => (.+?) \(0x', links, re.M):
            local = libraries / name
            if local.exists() and local.resolve() != Path(path).resolve():
                raise ValueError(f'{binary.name} loads {name} from {path}')
    return f'PureLive-{version}-{build}-linux-x64'


def installed_files(bundle):
    # A reused bundle can contain logs, user files or plugins from another
    # build. Only distribute CMake's actual installation, once per path.
    manifest = bundle.parent / 'install_manifest.txt'
    files = set()
    for line in manifest.read_text(encoding='utf-8-sig').splitlines():
        path = Path(line)
        relative = path.relative_to(bundle)
        if ('..' in relative.parts or not path.is_file() or
                path.resolve() != bundle.resolve() / relative):
            raise ValueError(f'Invalid installed Linux file: {relative}')
        files.add(relative)
    for path in bundle.rglob('*'):
        if path.is_symlink() or not path.is_dir() and path.relative_to(bundle) not in files:
            raise ValueError(f'Unexpected Linux bundle entry: {path.relative_to(bundle)}')
    return sorted(files)


def package(bundle, output):
    files = installed_files(bundle)
    name = inspect_bundle(bundle)
    if output.resolve().is_relative_to(bundle.resolve()):
        raise ValueError('Choose an output directory outside the application bundle')
    output.mkdir(parents=True, exist_ok=True)
    target = output / (name + '.tar.gz')

    def portable(info):
        if not (info.isfile() or info.isdir()):
            raise ValueError(f'Unexpected link or special file: {info.name}')
        info.uid = info.gid = 0
        info.uname = info.gname = ''
        return info

    with tempfile.TemporaryDirectory(dir=output) as folder:
        staged = Path(folder) / target.name
        with tarfile.open(staged, 'w:gz', compresslevel=6) as archive:
            archive.add(bundle, arcname=name, recursive=False, filter=portable)
            for relative in files:
                archive.add(bundle / relative, arcname=f'{name}/{relative.as_posix()}',
                            recursive=False, filter=portable)
            for extra in [ROOT / 'LICENSE', PACKAGING / 'README.txt', PACKAGING / 'desktop.py']:
                archive.add(extra, arcname=f'{name}/{extra.name}', filter=portable)
        digest = hashlib.sha256()
        with staged.open('rb') as source:
            for block in iter(lambda: source.read(1024 * 1024), b''):
                digest.update(block)
        staged.chmod(0o644)
        staged.replace(target)
    print(f'{digest.hexdigest()}  {target}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pack-only', action='store_true', help='Reuse the current local release build')
    parser.add_argument('--output', type=Path, default=CLIENT / 'build/installers')
    args = parser.parse_args()
    if platform.system() != 'Linux' or platform.machine() != 'x86_64':
        parser.error('Run on x86-64 Linux')
    if not args.pack_only:
        if not os.getenv('ASTRA_MPV_ROOT'):
            parser.error('Run source toolchain/linux-mpv.sh first')
        subprocess.run(['flutter', 'pub', 'get', '--enforce-lockfile'], cwd=CLIENT, check=True)
        subprocess.run(['flutter', 'build', 'linux', '--release', '--no-pub'], cwd=CLIENT, check=True)
    package(BUNDLE, args.output)


if __name__ == '__main__':
    main()
