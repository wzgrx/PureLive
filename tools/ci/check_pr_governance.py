#!/usr/bin/env python3
"""Check PureLive issue forms, PR descriptions and changes using only Git and the standard library."""

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FORMS = {'1-bug.yml', '2-feature.yml', '3-platform.yml', '4-ui-ux.yml', '5-translation.yml'}
CANONICAL_LABELS = {
    'bug', 'enhancement', 'documentation', 'accessibility', '待分类', '需要补充信息', '已复现',
    '已计划', '已修复待发布', '平台失效', '翻译', '界面体验', '待原场景复验',
}
BUG_IDS = {
    'preflight', 'version', 'client', 'environment', 'device', 'area', 'network_proxy',
    'control_check', 'steps', 'actual', 'expected', 'logs', 'privacy',
}
CHANGE_TYPE_OPTIONS = (
    ('bugfix', 'Bug 修复'),
    ('feature', '已获批功能实现'),
    ('platform', '直播平台适配器'),
    ('ui', 'UI / UX'),
    ('docs_i18n', '多语言本地化 / 文档更新'),
    ('tooling', '聚焦重构 / CI 工具链优化'),
)
TRIVIAL_ALLOWED_TYPES = {'docs_i18n', 'tooling'}
MANIFESTS = {'assets/version.json', 'assets/releases.json'}
PUBSPEC = 'apps/pure_live/pubspec.yaml'
SECRET = re.compile(
    r'SESSDATA=[A-Za-z0-9%_-]{12,}|bili_jct=[0-9a-fA-F]{16,}|ghp_[A-Za-z0-9]{20,}|'
    r'github_pat_[A-Za-z0-9_]{20,}|-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----'
)
ISSUE_REF_RX = re.compile(
    r'(?:^|[\s(])(?:(?:Fixes|Closes|Resolves|Refs)\s+)?#\d+\b|'
    r'https?://github\.com/[^\s)]+/(?:issues|discussions)/\d+\b',
    re.I,
)
TRIVIAL_RX = re.compile(r'^\s*`?Trivial`?(?:\s*\(.*\))?\s*$', re.I)


def check_templates(root: Path) -> list[str]:
    errors = []
    forms = root / '.github/ISSUE_TEMPLATE'
    config = forms / 'config.yml'
    if not config.is_file() or not re.search(
        r'^blank_issues_enabled:[ \t]+false[ \t]*(?:#.*)?$', config.read_text(encoding='utf-8'), re.M
    ):
        errors.append('config.yml must set blank_issues_enabled: false')

    for name in sorted(FORMS | {p.name for p in forms.glob('[1-9]-*.yml')}):
        path = forms / name
        if not path.is_file():
            errors.append(f'Missing issue template: {name}')
            continue
        text = path.read_text(encoding='utf-8')
        content = re.sub(r'^[ \t]*#.*\n?|[ \t]+#.*$', '', text, flags=re.M)
        fields = dict(re.findall(r'^(\w+):([^\n]*(?:\n+[ \t]+[^\n]*)*)', content, re.M))
        for key in ('name', 'description', 'title', 'labels', 'body'):
            if fields.get(key, '').strip().strip("'\"").strip() in ('', '[]', '{}', 'null', '~'):
                errors.append(f'{name}: missing or empty {key}')
        labels = re.fullmatch(r'\[(.*)\]', fields.get('labels', '').strip())
        if not labels:
            errors.append(f'{name}: expected labels: [...]')
        else:
            for item in labels[1].split(','):
                label = item.strip().strip("'\"")
                if label not in CANONICAL_LABELS:
                    errors.append(f'{name}: unknown label {label!r}')
        if name == '1-bug.yml':
            ids = re.findall(r"""^[ \t]+id:[ \t]*['"]?(\w+)['"]?[ \t]*$""", fields.get('body', ''), re.M)
            for field in sorted(BUG_IDS.difference(ids)):
                errors.append(f'{name}: missing id: {field}')
            for term in ('日志管理', 'Debug'):
                if term not in content:
                    errors.append(f'{name}: missing {term}')

    template = root / '.github/PULL_REQUEST_TEMPLATE.md'
    markdown = template.read_text(encoding='utf-8') if template.is_file() else ''
    for number in range(1, 7):
        if not re.search(rf'^## {number}\.', markdown, re.M):
            errors.append(f'{template.name}: missing heading ## {number}.')
    return errors


def check_pr_body(body_text: str) -> list[str]:
    errors = []
    body = re.sub(r'<!--.*?-->', '', body_text, flags=re.S)
    section_map: dict[int, str] = {}
    for chunk in re.split(r'^##[ \t]+', body, flags=re.M)[1:]:
        match = re.match(r'^([1-6])\.', chunk)
        if match:
            section_map[int(match.group(1))] = chunk
    for number in range(1, 7):
        if number not in section_map:
            errors.append(f'Missing PR template section ## {number}.')

    checked = re.compile(r'^[ \t]*- \[[xX]\](?=\s|$)', re.M)
    sec1 = section_map.get(1, '')
    type_block = re.split(r'^\s*-\s*\*\*(?:关联\s*Issue|Linked\s*Issue)', sec1, maxsplit=1, flags=re.I | re.M)[0]
    selected_types = [
        kind
        for line in type_block.splitlines()
        for kind, label in CHANGE_TYPE_OPTIONS
        if re.match(rf'^[ \t]*- \[[xX]\]\s+{re.escape(label)}', line)
    ]
    if len(selected_types) != 1:
        errors.append(f'Select exactly 1 recognized change type in section 1 (found {len(selected_types)}).')
    selected_kind = selected_types[0] if len(selected_types) == 1 else ''

    issue_lines = [
        line for line in sec1.splitlines()
        if re.search(r'^\s*-\s*\*\*(?:关联\s*Issue|Linked\s*Issue)', line, re.I)
    ]
    if not issue_lines:
        errors.append('Keep the linked issue line in section 1.')
    else:
        sep_match = re.match(r'^\s*-\s*\*\*(?:关联\s*Issue|Linked\s*Issue)[^:：]*[：:](.*)$', issue_lines[0], re.I)
        if not sep_match:
            errors.append('Keep the colon separator on the linked issue line in section 1.')
        else:
            cleaned = re.sub(r'`Fixes #`\s*/\s*`Refs #`', '', sep_match.group(1)).strip()
            has_issue = bool(ISSUE_REF_RX.search(cleaned))
            is_trivial = bool(TRIVIAL_RX.match(cleaned))
            if not has_issue and not is_trivial:
                errors.append('Provide a valid linked issue (#123, issue/discussion URL, or Trivial) in section 1.')
            elif is_trivial and not has_issue and selected_kind not in TRIVIAL_ALLOWED_TYPES:
                errors.append('Trivial without a linked issue is only allowed for i18n/docs or minor tooling PRs.')

    if len(checked.findall(section_map.get(3, ''))) < 1:
        errors.append('Confirm code understanding in section 3.')
    if len(checked.findall(section_map.get(5, ''))) < 1:
        errors.append('Confirm test/gate verification in section 5.')
    if len(checked.findall(section_map.get(6, ''))) < 5:
        errors.append('Confirm mandatory redline self-checks in section 6.')
    return errors


def is_prod_dart(rel_path: str) -> bool:
    return (
        rel_path.startswith('apps/pure_live/lib/') or (rel_path.startswith('packages/') and '/lib/' in rel_path)
    ) and rel_path.endswith('.dart') and not rel_path.endswith(('.g.dart', '.freezed.dart'))


def git(root: Path, *args: str) -> str:
    return subprocess.check_output(
        ['git', *args], cwd=root, encoding='utf-8', errors='surrogateescape', stderr=subprocess.PIPE
    )


def check_patch(patch: str, freeze: bool) -> list[str]:
    errors = []
    old = path = ''
    in_hunk = scan = False
    for line in patch.split('\n'):
        if line.startswith('diff --git '):
            old = path = ''
            in_hunk = scan = False
        elif line.startswith('@@ '):
            in_hunk = True
        elif not in_hunk:
            if line.startswith('--- '):
                old = line[4:].rstrip('\t')
            elif line.startswith('+++ '):
                path = line[4:].rstrip('\t').strip('"')
                scan = not (
                    '/test/' in f'/{path}' or path.startswith(('fixtures/', 'tools/gate/tests/'))
                    or path.split('/')[-1] == 'app_log.dart'
                )
        elif freeze and PUBSPEC in (old, path) and re.match(r'^[-+]version:\s*', line):
            errors.append(f'{PUBSPEC}: version changes are reserved for releases.')
            freeze = False
        elif scan and line.startswith('+') and not line.startswith('+++') and SECRET.search(line):
            errors.append(f'{path}: possible secret in added lines.')
            scan = False
    return errors


def check_git_diff(
    root: Path,
    base: str,
    allow_release: bool = False,
    allow_monolith: bool = False,
) -> tuple[list[str], list[str], dict]:
    errors, warnings = [], []
    freeze = not allow_release
    try:
        merge_base = git(root, 'merge-base', '--', base, 'HEAD').strip()
    except subprocess.CalledProcessError:
        merge_base = base

    def diff(*options: str) -> str:
        return git(root, 'diff', '--find-renames', '--find-copies', '--no-color', *options, '--end-of-options', merge_base, '--')

    names = iter(diff('--name-status', '-z').split('\0'))
    stats = diff('--numstat').splitlines()
    added = deleted = prod_add = prod_del = test_add = test_del = 0
    for row in stats:
        status, old = next(names), next(names)
        path = next(names) if status.startswith(('R', 'C')) else old
        plus, minus, _ = row.split('\t', 2)
        a, d = (0, 0) if plus == '-' else (int(plus), int(minus))
        added += a
        deleted += d
        if freeze and MANIFESTS.intersection((old, path)):
            errors.append(f'{old if old in MANIFESTS else path}: manifest changes are reserved for releases.')
        if path.endswith('.dart') and ('/test/' in f'/{path}' or path.endswith('_test.dart')):
            test_add += a
            test_del += d
        if not is_prod_dart(path):
            continue
        prod_add += a
        prod_del += d
        file = root / path
        if file.is_symlink() or not file.is_file():
            continue
        current = len(file.read_bytes().splitlines())
        entered_prod = status == 'A' or status.startswith('C') or (status.startswith('R') and not is_prod_dart(old))
        if entered_prod:
            if current > 500 and not allow_monolith:
                errors.append(f'{path}: new production Dart file exceeds 500 lines ({current}).')
            elif 400 < current <= 500:
                warnings.append(f'{path}: new production Dart file exceeds the 400-line target ({current}).')
        elif status.startswith(('M', 'R')) and not allow_monolith:
            previous = len(git(root, 'show', f'{merge_base}:{old}').splitlines())
            if previous > 800 and current - previous > 50:
                errors.append(
                    f'{path}: grew from {previous} to {current} lines. Extract a dedicated sub-widget or helper module first.'
                )

    errors.extend(check_patch(diff('-U0', '--no-prefix'), freeze))
    tier = ('XS', 'S', 'M', 'L', 'XL')[sum(added + deleted >= n for n in (50, 200, 500, 800))]
    if tier == 'XL':
        warnings.append('XL change: split into atomic PRs.')
    return errors, warnings, dict(
        tier=tier, files=len(stats), added=added, deleted=deleted,
        prod_add=prod_add, prod_del=prod_del, test_add=test_add, test_del=test_del,
    )


def main(argv: list[str] | None = None, root: Path = ROOT) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=root)
    parser.add_argument('--check-templates', action='store_true')
    parser.add_argument('--base')
    parser.add_argument('--pr-body-file', type=Path)
    parser.add_argument('--allow-release-manifests', action='store_true')
    parser.add_argument('--allow-monolith-exempt', action='store_true')
    parser.add_argument('--summary-out', type=Path)
    args = parser.parse_args(argv)
    errors, warnings, stats = [], [], {}
    try:
        if args.check_templates or not (args.base or args.pr_body_file):
            errors.extend(check_templates(args.root))
        if args.pr_body_file:
            errors.extend(check_pr_body(args.pr_body_file.read_text(encoding='utf-8')))
        if args.base:
            problems, warnings, stats = check_git_diff(
                args.root, args.base, args.allow_release_manifests, args.allow_monolith_exempt
            )
            errors.extend(problems)
    except subprocess.CalledProcessError as exc:
        errors.append(f'Git failed: {exc.stderr.strip()}')
    except OSError as exc:
        errors.append(str(exc))

    for warning in warnings:
        print(f'pr_governance: WARN  {warning}', file=sys.stderr)
    for error in errors:
        print(f'pr_governance: ERROR {error}', file=sys.stderr)
    if args.summary_out:
        delta = '+{prod_add}/-{prod_del} vs +{test_add}/-{test_del}'.format(**stats) if stats else '—'
        args.summary_out.write_text(
            '| PR Size Tier | Changed Files | Prod/Test Line Delta (Dart) | Errors | Warnings |\n'
            '| --- | ---: | --- | ---: | ---: |\n'
            f"| {stats.get('tier', '—')} | {stats.get('files', '—')} | {delta} | {len(errors)} | {len(warnings)} |\n",
            encoding='utf-8',
        )
    print(f'pr_governance: {len(errors)} errors, {len(warnings)} warnings')
    return int(bool(errors))


if __name__ == '__main__':
    sys.exit(main())
