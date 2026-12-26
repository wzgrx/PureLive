#!/usr/bin/env python3
"""Package-level ownership helper and gate compatibility shim.

Replaces the retired legacy ownership registry table
with direct workspace-package ownership (documented in each package's `README.md` and
`docs/architecture/MODULE_MAP.md`).
"""

from __future__ import annotations

import argparse
import importlib.util
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HYGIENE = ROOT / 'tools' / 'ci' / 'check_repo_hygiene.py'


def owner_of(path_str: str) -> str:
    norm = path_str.replace('\\', '/')
    while norm.startswith('./'):
        norm = norm[2:]
    norm = norm.lstrip('/')
    parts = norm.split('/')
    if len(parts) >= 2 and parts[0] in ('packages', 'apps', 'tools'):
        return f'{parts[0]}/{parts[1]}'
    if parts and parts[0] in ('docs', '.github', 'scripts', 'fixtures', 'assets', 'third_party'):
        return parts[0]
    return 'root'


def run_hygiene_check() -> int:
    spec = importlib.util.spec_from_file_location('check_repo_hygiene', HYGIENE)
    if spec is None or spec.loader is None:
        print(f'owners.py: cannot load {HYGIENE}', file=sys.stderr)
        return 1
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return int(mod.main(['--check']))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description='Package ownership lookup and hygiene check wrapper.')
    ap.add_argument('--check', action='store_true', help='Verify package README ownership via check_repo_hygiene.py')
    ap.add_argument('--who', metavar='PATH', help='Print owning package/directory for PATH')
    ap.add_argument('--files', nargs='?', const='', metavar='PKG', help='List workspace packages')
    args = ap.parse_args(argv)

    if args.who:
        print(owner_of(args.who))
        return 0
    if args.files is not None:
        for base in ('apps', 'packages'):
            d = ROOT / base
            if d.is_dir():
                for child in sorted(d.iterdir()):
                    rel = f'{base}/{child.name}'
                    if (child / 'README.md').is_file() and (not args.files or args.files == rel):
                        print(rel)
        return 0
    return run_hygiene_check()


if __name__ == '__main__':
    sys.exit(main())
