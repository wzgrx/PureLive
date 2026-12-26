#!/usr/bin/env python3
"""Compatibility wrapper delegating legacy `tools/docs/docs.py` calls to `tools/ci/check_repo_hygiene.py`.

The former 25-Chinese-directory documentation registry generator has been retired
in favor of the streamlined ASCII `docs/` structure and `tools/ci/check_repo_hygiene.py`.
"""

from __future__ import annotations

import importlib.util
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HYGIENE = ROOT / 'tools' / 'ci' / 'check_repo_hygiene.py'


def main(argv: list[str] | None = None) -> int:
    spec = importlib.util.spec_from_file_location('check_repo_hygiene', HYGIENE)
    if spec is None or spec.loader is None:
        print(f'docs.py: cannot load {HYGIENE}', file=sys.stderr)
        return 1
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return int(mod.main(argv if argv is not None else sys.argv[1:]))


if __name__ == '__main__':
    sys.exit(main())
