#!/usr/bin/env python3
"""Repository hygiene & documentation integrity gate for PureLive.

Standard library only (Python 3.10+). Checks:
1. Required governance docs, architecture/guide docs, media screenshots, release
   skeletons, GitHub issue/PR templates, and workflow files exist.
2. Every workspace package under `packages/` and `apps/` (plus reserved
   `packages/live_translate`) has a concise AI navigation `README.md`.
3. Zero broken relative Markdown links across `docs/`, root governance docs,
   package `README.md` files, and `.github/PULL_REQUEST_TEMPLATE.md`.
4. Zero leftover legacy Chinese `docs/[A-Z]-*` directories or `docs/tasks.toml`,
   and zero orphaned references to them inside governed docs, governance files,
   `.github/`, `scripts/`, `tools/ci/`, and `tools/docs/`.
5. Zero regressions to deprecated high-barrier maintenance gatekeeping strings.
6. Advisory report on oversized newly added Dart files (> 400 lines; fails under
   `--strict-size` for newly added Dart files > 500 lines).

Usage:
  python3 tools/ci/check_repo_hygiene.py
  python3 tools/ci/check_repo_hygiene.py --strict-size
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

REQUIRED_FILES = [
    'AGENTS.md',
    'CONTRIBUTING.md',
    'MAINTENANCE.md',
    'SECURITY.md',
    'scripts/gate.sh',
    'tools/ci/check_pr_governance.py',
    'docs/README.md',
    'docs/architecture/ARCHITECTURE.md',
    'docs/architecture/DESIGN_PILLARS.md',
    'docs/architecture/TRANSLATION_ARCHITECTURE.md',
    'docs/architecture/MODULE_MAP.md',
    'docs/guides/AI_MAINTENANCE_GUIDE.md',
    'docs/guides/DEVELOPMENT.md',
    'docs/guides/ISSUE_PR_TRIAGE_PLAYBOOK.md',
    'docs/guides/RELEASE_PROCESS.md',
    'docs/releases/CHANGELOG.md',
    'docs/releases/6.0.0.md',
    'docs/releases/6.1.0.md',
    '.github/ISSUE_TEMPLATE/config.yml',
    '.github/ISSUE_TEMPLATE/1-bug.yml',
    '.github/ISSUE_TEMPLATE/2-feature.yml',
    '.github/ISSUE_TEMPLATE/3-platform.yml',
    '.github/ISSUE_TEMPLATE/4-ui-ux.yml',
    '.github/ISSUE_TEMPLATE/5-translation.yml',
    '.github/PULL_REQUEST_TEMPLATE.md',
    '.github/workflows/ci.yml',
    '.github/workflows/issue-pr-governance.yml',
    '.github/workflows/release.yml',
    '.github/workflows/apple.yml',
]

REQUIRED_SCREENSHOTS = [
    'desktop-room.jpg',
    'desktop-settings.jpg',
    'multiview-fs.jpg',
    'phone-douyin-fs.jpg',
    'phone-home.jpg',
    'phone-popular.jpg',
    'phone-room.jpg',
    'phone-search.jpg',
    'phone-settings.jpg',
    'tv-home.jpg',
    'tv-settings.jpg',
]

LEGACY_DOCS_PATHS = [
    '.claude',
    'CLAUDE.md',
    'tools/gate/hooks',
    'tools/ui',
    'tools/docs/settings_audit.py',
    'tools/docs/settings_audit_notes.py',
    'docs/tasks.toml',
    'docs/TASKS.md',
    'docs/STATUS.md',
    'docs/MAPPING.md',
    'docs/PLAN.md',
    'docs/PROCESS.md',
    'docs/DECISIONS.md',
    'docs/GLOSSARY.md',
    'docs/inventory',
    'docs/specs',
    'docs/templates',
]

LEGACY_DIR_RX = re.compile(r'^[A-Z]-')
LEGACY_REF_RX = re.compile(
    r'docs/(?:[A-Z]-[\w\u4e00-\u9fff]+|tasks\.toml|TASKS\.md|STATUS\.md|MAPPING\.md|PROCESS\.md|PLAN\.md|DECISIONS\.md|GLOSSARY\.md|inventory/|specs/|templates/)'
)
DEPRECATED_POLICY_TERMS = [
    'Opus 5.5',
    '缺版本或日志不予处理',
    '不接受纯想法',
    '仅限 6.0 最新版',
]

LINK_RX = re.compile(r'\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)')
FENCE_RX = re.compile(r'^```|^~~~')


def workspace_members(root: Path) -> list[str]:
    members: list[str] = []
    pubspec = root / 'pubspec.yaml'
    if not pubspec.is_file():
        return members
    inside = False
    for line in pubspec.read_text(encoding='utf-8').splitlines():
        if line.startswith('workspace:'):
            inside = True
            continue
        if inside:
            m = re.match(r'^\s+-\s+(\S+)', line)
            if m:
                members.append(m.group(1).rstrip('/'))
            elif line.strip() and not line.startswith(' '):
                break
    return members


def strip_fenced_code(text: str) -> str:
    out: list[str] = []
    in_fence = False
    for line in text.splitlines():
        if FENCE_RX.match(line.strip()):
            in_fence = not in_fence
            out.append('')
            continue
        out.append('' if in_fence else line)
    return '\n'.join(out)


def check_required_structure(root: Path) -> list[str]:
    errors: list[str] = []
    for rel in REQUIRED_FILES:
        if not (root / rel).is_file():
            errors.append(f'missing required file: {rel}')
    shots_dir = root / 'docs/media/screenshots'
    for name in REQUIRED_SCREENSHOTS:
        if not (shots_dir / name).is_file():
            errors.append(f'missing migrated screenshot: docs/media/screenshots/{name}')
    return errors


def check_package_readmes(root: Path) -> list[str]:
    errors: list[str] = []
    targets = [m for m in workspace_members(root) if m.startswith(('packages/', 'apps/'))]
    if 'packages/live_translate' not in targets:
        targets.append('packages/live_translate')
    for pkg in sorted(set(targets)):
        readme = root / pkg / 'README.md'
        if not readme.is_file():
            errors.append(f'missing package AI navigation card: {pkg}/README.md')
            continue
        lines = readme.read_text(encoding='utf-8').splitlines()
        if len(lines) < 15:
            errors.append(f'{pkg}/README.md is too short ({len(lines)} lines); include responsibility, deps, entrypoints, and test command')
        elif len(lines) > 80:
            errors.append(f'{pkg}/README.md is too long ({len(lines)} lines; keep concise <= 80 lines for compact-context AI)')
    return errors


def check_legacy_cleanup(root: Path) -> list[str]:
    errors: list[str] = []
    docs_dir = root / 'docs'
    if docs_dir.is_dir():
        for child in sorted(docs_dir.iterdir()):
            if child.is_dir() and LEGACY_DIR_RX.match(child.name):
                errors.append(f'legacy Chinese docs directory still exists: docs/{child.name}')
    for rel in LEGACY_DOCS_PATHS:
        if (root / rel).exists():
            errors.append(f'legacy docs artifact still exists: {rel}')
    fixtures_dir = root / 'fixtures'
    if fixtures_dir.is_dir():
        for dead in sorted(fixtures_dir.rglob('legacy_expected*')):
            if dead.is_file():
                errors.append(f'obsolete 3.x fixture generator script still exists: {dead.relative_to(root).as_posix()}')
    return errors


def governed_markdown_files(root: Path) -> list[Path]:
    files: list[Path] = []
    for rel in ['AGENTS.md', 'CONTRIBUTING.md', 'MAINTENANCE.md', 'SECURITY.md', '.github/PULL_REQUEST_TEMPLATE.md']:
        p = root / rel
        if p.is_file():
            files.append(p)
    docs_dir = root / 'docs'
    if docs_dir.is_dir():
        files.extend(sorted(docs_dir.rglob('*.md')))
    fixtures_dir = root / 'fixtures'
    if fixtures_dir.is_dir():
        files.extend(sorted(fixtures_dir.rglob('*.md')))
    for patch_doc in sorted(root.glob('third_party/*/PURELIVE_PATCH.md')):
        if patch_doc.is_file():
            files.append(patch_doc)
    for pkg_readme in sorted(root.glob('packages/*/README.md')) + sorted(root.glob('apps/*/README.md')):
        if pkg_readme.is_file():
            files.append(pkg_readme)
    return files


def check_markdown_links(root: Path) -> list[str]:
    errors: list[str] = []
    for md in governed_markdown_files(root):
        rel_md = md.relative_to(root).as_posix()
        # Historical archived release notes may carry older informational refs; check links on active docs & governance.
        if rel_md.startswith('docs/releases/') and md.name not in ('CHANGELOG.md', '6.1.0.md', '6.0.0.md'):
            continue
        text = strip_fenced_code(md.read_text(encoding='utf-8'))
        for raw_target in LINK_RX.findall(text):
            target = raw_target.strip('<>')
            if not target or target.startswith('#') or re.match(r'^[a-zA-Z][a-zA-Z0-9+.-]*:', target):
                continue
            path_part = target.split('#', 1)[0].split('?', 1)[0]
            if not path_part or '<' in path_part or '>' in path_part:
                continue
            resolved = (md.parent / path_part).resolve()
            if not resolved.exists():
                errors.append(f'broken link in {rel_md}: {target}')
    return errors


def check_orphaned_refs_and_policy(root: Path) -> list[str]:
    errors: list[str] = []
    self_path = Path(__file__).resolve()
    scan_files: list[Path] = list(governed_markdown_files(root))
    for pattern in [
        '.github/ISSUE_TEMPLATE/*.yml',
        '.github/workflows/*.yml',
        'scripts/*.sh',
        'tools/ci/*.py',
        'tools/docs/docs.py',
        'tools/docs/owners.py',
    ]:
        scan_files.extend(sorted(root.glob(pattern)))

    for p in sorted(set(scan_files)):
        if not p.is_file() or p.resolve() == self_path:
            continue
        rel = p.relative_to(root).as_posix()
        if rel.startswith('docs/releases/') and p.name not in ('CHANGELOG.md', '6.1.0.md'):
            continue
        text = p.read_text(encoding='utf-8', errors='replace')
        for m in LEGACY_REF_RX.finditer(text):
            errors.append(f'orphaned legacy docs reference in {rel}: {m.group(0)}')
        if rel in {'AGENTS.md', 'CONTRIBUTING.md', 'MAINTENANCE.md'} or rel.startswith('.github/'):
            for term in DEPRECATED_POLICY_TERMS:
                if term in text:
                    errors.append(f'deprecated gatekeeping phrase "{term}" found in {rel}')
    return errors


def check_new_large_dart_files(root: Path, strict: bool) -> tuple[list[str], list[str]]:
    errors: list[str] = []
    warnings: list[str] = []
    try:
        out = subprocess.check_output(
            ['git', 'status', '--porcelain'],
            cwd=root,
            text=True,
            stderr=subprocess.DEVNULL,
        )
    except (OSError, subprocess.CalledProcessError):
        return errors, warnings

    for line in out.splitlines():
        if len(line) < 4:
            continue
        status, rel = line[:2], line[3:].strip().split(' -> ')[-1]
        if not rel.endswith('.dart'):
            continue
        if not (rel.startswith('apps/pure_live/lib/') or (rel.startswith('packages/') and '/lib/' in rel)):
            continue
        if 'A' not in status and '?' not in status:
            continue
        p = root / rel
        if not p.is_file():
            continue
        lines = len(p.read_text(encoding='utf-8', errors='replace').splitlines())
        if lines > 500 and strict:
            errors.append(f'newly added Dart file exceeds 500-line hard limit ({lines} lines): {rel}')
        elif lines > 400:
            warnings.append(f'advisory: newly added Dart file exceeds 400-line AI-maintainability target ({lines} lines): {rel}')
    return errors, warnings


def main(argv: list[str] | None = None, root: Path = ROOT) -> int:
    ap = argparse.ArgumentParser(description='PureLive repository hygiene and docs checker.')
    ap.add_argument('--strict-size', action='store_true', help='Fail if any newly added Dart file exceeds 500 lines.')
    ap.add_argument('--check', action='store_true', help='Compatibility flag (always read-only).')
    args = ap.parse_args(argv)

    errors: list[str] = []
    errors.extend(check_required_structure(root))
    errors.extend(check_package_readmes(root))
    errors.extend(check_legacy_cleanup(root))
    errors.extend(check_markdown_links(root))
    errors.extend(check_orphaned_refs_and_policy(root))
    size_errors, size_warnings = check_new_large_dart_files(root, strict=args.strict_size)
    errors.extend(size_errors)

    for w in size_warnings:
        print(f'repo_hygiene: WARN  {w}', file=sys.stderr)
    for e in errors:
        print(f'repo_hygiene: ERROR {e}', file=sys.stderr)

    checked_docs = len(governed_markdown_files(root))
    print(f'repo_hygiene: {checked_docs} governed markdown files checked, {len(errors)} errors, {len(size_warnings)} warnings')
    return 1 if errors else 0


if __name__ == '__main__':
    sys.exit(main())
