"""Prepares the pinned, header-only APIs for optional Linux media drivers."""
from pathlib import Path
import re
import subprocess

root = Path('/workspace')
prefix = root / 'prefix'
source = root / 'sources/pipewire-0.3.57'
header = (source / 'src/pipewire/version.h.in').read_text()
values = {'PIPEWIRE_VERSION_MAJOR': '0', 'PIPEWIRE_VERSION_MINOR': '3',
          'PIPEWIRE_VERSION_MICRO': '57', 'PIPEWIRE_API_VERSION': '"0.3"'}
for key, value in values.items():
    header = header.replace('@' + key + '@', value)
if re.search(r'@[A-Z_]+@', header):
    raise ValueError('Unknown PipeWire header template')
(source / 'src/pipewire/version.h').write_text(header)
directory = prefix / 'lib/pkgconfig'
directory.mkdir(parents=True, exist_ok=True)
(directory / 'libpipewire-0.3.pc').write_text(
    'Name: PipeWire optional runtime API headers\n'
    'Description: Headers only; the audio output resolves the host runtime\n'
    'Version: 0.3.57\n'
    'Cflags: -I/workspace/sources/pipewire-0.3.57/src '
    '-I/workspace/sources/pipewire-0.3.57/spa/include\n'
    'Libs:\n')
subprocess.run(['make', 'PREFIX=' + str(prefix), 'install'],
               cwd=root / 'sources/nv-codec-headers', check=True)
