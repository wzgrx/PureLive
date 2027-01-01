import io
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'ci'))

import check_pr_governance as gate  # noqa: E402


def _valid_pr_body(raw: str, issue: str = 'Fixes #123', option_label: str = 'Bug 修复', sec1_checks: int = 1) -> str:
    parts = re.split(r'^(?=## [1-6]\.)', raw, flags=re.M)
    if sec1_checks == 1:
        parts[1] = re.sub(rf'(- )\[ \]( [^\n]*{re.escape(option_label)})', r'\1[x]\2', parts[1], count=1)
    else:
        parts[1] = parts[1].replace('- [ ]', '- [x]', sec1_checks)
    parts[1] = parts[1].replace('`Fixes #` / `Refs #`', issue)
    for idx in range(2, len(parts)):
        parts[idx] = parts[idx].replace('- [ ]', '- [x]')
    return ''.join(parts)


class TemplateTests(unittest.TestCase):
    def test_repository_templates(self):
        with redirect_stdout(io.StringIO()):
            self.assertEqual(gate.main(['--check-templates']), 0)

    def test_invalid_config_and_label(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            forms = root / '.github/ISSUE_TEMPLATE'
            shutil.copytree(gate.ROOT / '.github/ISSUE_TEMPLATE', forms)
            pr = '.github/PULL_REQUEST_TEMPLATE.md'
            shutil.copyfile(gate.ROOT / pr, root / pr)
            (forms / 'config.yml').write_text('blank_issues_enabled: true\n', encoding='utf-8')
            bug = forms / '1-bug.yml'
            text = bug.read_text(encoding='utf-8').replace('"bug"', '"triage"')
            bug.write_text(text.replace('id: logs', 'id: other'), encoding='utf-8')
            errors = '\n'.join(gate.check_templates(root))
            for expected in ('blank_issues_enabled', 'triage', 'id: logs'):
                self.assertIn(expected, errors)

    def test_issue_form_triage_labels(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            forms = root / '.github/ISSUE_TEMPLATE'
            shutil.copytree(gate.ROOT / '.github/ISSUE_TEMPLATE', forms)
            pr = '.github/PULL_REQUEST_TEMPLATE.md'
            shutil.copyfile(gate.ROOT / pr, root / pr)
            text = (forms / '2-feature.yml').read_text(encoding='utf-8')
            extra = forms / '6-extra.yml'
            extra.write_text(text.replace(', "待分类"', ''), encoding='utf-8')
            self.assertEqual(gate.check_templates(root), ['6-extra.yml: labels must include 待分类'])
            extra.write_text(text.replace('"enhancement"', '"duplicate"'), encoding='utf-8')
            self.assertIn('forbidden template label', ' '.join(gate.check_templates(root)))

    def test_linked_issue_approval(self):
        raw = (gate.ROOT / '.github/PULL_REQUEST_TEMPLATE.md').read_text(encoding='utf-8')
        refs = '#123, https://github.com/Owner/App/issues/42 #123 other/app#9 https://github.com/other/app/issues/7'
        approved = {'number': 42, 'labels': [{'name': '已计划'}]}
        for option in ('已获批功能实现', 'UI / UX'):
            body = _valid_pr_body(raw, refs, option) + '\n#99'
            self.assertEqual(gate.extract_same_repo_issues(body, 'owner/app'), [123, 42])
            self.assertTrue(gate.check_linked_issues(body, [approved]))
            self.assertEqual(gate.check_linked_issues(body, [approved], 'owner/app'), [])
            for labels in (['待分类'], ['需要补充信息'], ['已计划', 'wontfix'], ['已复现', 'invalid']):
                self.assertTrue(gate.check_linked_issues(body, [{'number': 123, 'labels': labels}]))
            closed = dict(approved, state='closed', state_reason='not_planned')
            self.assertTrue(gate.check_linked_issues(body, [closed], 'owner/app'))
            for extra in ({'pull_request': {}}, {'repository_url': 'https://api.github.com/repos/other/app'}):
                self.assertTrue(gate.check_linked_issues(body, [approved | extra], 'owner/app'))
        self.assertEqual(gate.check_linked_issues(_valid_pr_body(raw), []), [])
        with tempfile.TemporaryDirectory() as temp:
            tmp = Path(temp)
            pr_file = tmp / 'pr.md'
            issues_file = tmp / 'issues.json'
            pr_file.write_text(_valid_pr_body(raw, 'Fixes #42', '已获批功能实现'), encoding='utf-8')
            with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()) as err:
                self.assertEqual(gate.main(['--pr-body-file', str(pr_file)]), 0)
            self.assertIn('--linked-issues-json', err.getvalue())
            issues_file.write_text('[{"number": 42, "labels": ["待分类"]}]', encoding='utf-8')
            with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                self.assertEqual(
                    gate.main(['--pr-body-file', str(pr_file), '--linked-issues-json', str(issues_file)]), 1
                )
            issues_file.write_text('[{"number": 42, "labels": ["已计划"]}]', encoding='utf-8')
            with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                self.assertEqual(
                    gate.main(['--pr-body-file', str(pr_file), '--linked-issues-json', str(issues_file)]), 0
                )
            pr_file.write_text(
                _valid_pr_body(raw, 'https://github.com/other/app/issues/42', 'UI / UX'), encoding='utf-8'
            )
            with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                self.assertEqual(gate.main(['--pr-body-file', str(pr_file)]), 1)

    def test_trivial_diff_limits(self):
        raw = (gate.ROOT / '.github/PULL_REQUEST_TEMPLATE.md').read_text(encoding='utf-8')
        for option in ('多语言本地化 / 文档更新', '聚焦重构 / CI 工具链优化'):
            body = _valid_pr_body(raw, 'Trivial', option)
            self.assertEqual(gate.check_pr_diff_coupling(body, dict(tier='XS')), [])
            for tier in ('M', 'L', 'XL'):
                self.assertTrue(gate.check_pr_diff_coupling(body, dict(tier=tier)))
            self.assertEqual(gate.check_pr_diff_coupling(body, dict(tier='S', prod_add=40, prod_del=39)), [])
            self.assertTrue(gate.check_pr_diff_coupling(body, dict(tier='S', prod_add=40, prod_del=40)))
        self.assertEqual(gate.check_pr_diff_coupling(_valid_pr_body(raw, 'Trivial (#123)'), dict(tier='L')), [])

    def test_pr_body_strict_validation(self):
        raw = (gate.ROOT / '.github/PULL_REQUEST_TEMPLATE.md').read_text(encoding='utf-8')
        self.assertTrue(gate.check_pr_body(raw))
        valid = _valid_pr_body(raw)
        self.assertEqual(gate.check_pr_body(valid), [])
        # Trivial is allowed for docs/i18n, rejected for feature/bugfix PRs.
        self.assertEqual(gate.check_pr_body(_valid_pr_body(raw, issue='Trivial', option_label='多语言本地化 / 文档更新')), [])
        self.assertIn('only allowed', ' '.join(gate.check_pr_body(_valid_pr_body(raw, issue='Trivial', option_label='已获批功能实现'))))
        # Extra summary task mentioning UI / UX below linked issue must NOT confuse change-type selection.
        with_summary_task = valid.replace('## 2.', '- [x] Verified UI / UX on TV\n\n## 2.')
        self.assertEqual(gate.check_pr_body(with_summary_task), [])
        # Unrelated checkbox in section 1 without a recognized change type must fail.
        unrelated = _valid_pr_body(raw, sec1_checks=0).replace('## 2.', '- [x] custom task\n\n## 2.')
        self.assertIn('recognized change type', ' '.join(gate.check_pr_body(unrelated)))
        # Multiple change types, missing colon separator, or deleted linked-issue row must fail.
        self.assertIn('recognized change type', ' '.join(gate.check_pr_body(_valid_pr_body(raw, sec1_checks=2))))
        no_colon = re.sub(r'(关联 Issue[^\n:：]*)[：:].*', r'\1', valid)
        self.assertIn('colon separator', ' '.join(gate.check_pr_body(no_colon)))
        stripped = '\n'.join(line for line in valid.splitlines() if '关联 Issue' not in line)
        self.assertIn('linked issue line', ' '.join(gate.check_pr_body(stripped)))


class DiffTests(unittest.TestCase):
    large = 'packages/live_core/lib/large.dart'
    non_prod = 'tools/helper.dart'
    new = 'apps/pure_live/lib/new.dart'

    def git(self, *args):
        subprocess.run(['git', *args], cwd=self.root, check=True, capture_output=True)

    def write(self, path, content):
        file = self.root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(content, encoding='utf-8')

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.git('init', '-q')
        self.git('config', 'user.name', 'Gate')
        self.git('config', 'user.email', 'gate@example.invalid')
        self.write(self.large, 'line\n' * 850)
        self.write(self.non_prod, 'line\n' * 600)
        self.write('assets/version.json', '{}\n')
        self.write(gate.PUBSPEC, 'version: 1.0.0\n')
        self.git('add', '.')
        self.git('commit', '--no-gpg-sign', '-qm', 'base')

    def test_new_dart_size_and_rename_into_prod(self):
        self.write(self.new, 'line\n' * 510)
        self.git('add', '.')
        errors, _, stats = gate.check_git_diff(self.root, 'HEAD')
        self.assertIn('500', ' '.join(errors))
        self.assertEqual(stats['tier'], 'L')
        self.assertFalse(gate.check_git_diff(self.root, 'HEAD', allow_monolith=True)[0])
        (self.root / self.new).unlink()
        self.git('reset', '-q', 'HEAD')
        moved = 'packages/live_core/lib/moved_big.dart'
        (self.root / moved).parent.mkdir(parents=True, exist_ok=True)
        self.git('mv', self.non_prod, moved)
        self.assertIn('exceeds 500 lines', ' '.join(gate.check_git_diff(self.root, 'HEAD')[0]))

    def test_trivial_with_base_and_body(self):
        raw = (gate.ROOT / '.github/PULL_REQUEST_TEMPLATE.md').read_text(encoding='utf-8')
        self.write('pr.md', _valid_pr_body(raw, 'Trivial', '聚焦重构 / CI 工具链优化'))
        self.write(self.non_prod, 'line\n' * 400)
        with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()) as err:
            self.assertEqual(gate.main(['--base', 'HEAD', '--pr-body-file', str(self.root / 'pr.md')], self.root), 1)
        self.assertIn('limited to XS/S', err.getvalue())

    def test_growth_crossing_monolith_limit(self):
        self.write(self.large, 'line\n' * 770)
        self.git('commit', '--no-gpg-sign', '-qam', 'shrink')
        self.write(self.large, 'line\n' * 835)
        self.assertIn('grew from 770 to 835', ' '.join(gate.check_git_diff(self.root, 'HEAD')[0]))

    def test_existing_file_growth_and_rename_within_prod(self):
        for growth, fails in ((20, False), (50, False), (60, True)):
            with self.subTest(growth=growth):
                self.write(self.large, 'line\n' * (850 + growth))
                self.assertEqual(bool(gate.check_git_diff(self.root, 'HEAD')[0]), fails)
        self.write(self.large, 'line\n' * 850)
        renamed = 'packages/live_core/lib/renamed file.dart'
        self.git('mv', self.large, renamed)
        self.git('commit', '--no-gpg-sign', '-qm', 'rename')
        self.write(renamed, 'line\n' * 910)
        self.assertIn('850', ' '.join(gate.check_git_diff(self.root, 'HEAD~1')[0]))

    def test_release_freeze_and_secret_scan(self):
        self.write('assets/version.json', '{"version": 2}\n')
        self.write(gate.PUBSPEC, 'version: 2.0.0\n')
        self.assertEqual(len(gate.check_git_diff(self.root, 'HEAD')[0]), 2)
        self.assertFalse(gate.check_git_diff(self.root, 'HEAD', allow_release=True)[0])
        secret = 'SESSDATA=abcdef1234567890'
        for path in (self.new, 'fixtures/data', 'packages/x/test/a.dart', 'lib/app_log.dart'):
            self.write(path, secret)
        self.git('add', '.')
        sec_errors, _, _ = gate.check_git_diff(self.root, 'HEAD', allow_release=True)
        self.assertEqual(len(sec_errors), 1)
        self.assertNotIn(secret, sec_errors[0])


if __name__ == '__main__':
    unittest.main()
