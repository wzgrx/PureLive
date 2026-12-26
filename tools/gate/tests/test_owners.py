import io
import subprocess
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'tools' / 'docs'))

import owners  # noqa: E402


class OwnersTest(unittest.TestCase):
    """Package-level ownership helper and hygiene check wrapper tests."""

    def test_owner_of_workspace_packages_and_top_dirs(self):
        self.assertEqual(owners.owner_of('packages/live_translate/lib/live_translate.dart'), 'packages/live_translate')
        self.assertEqual(owners.owner_of('apps/pure_live/lib/shared/translate/translation_host.dart'), 'apps/pure_live')
        self.assertEqual(owners.owner_of('tools/ci/check_repo_hygiene.py'), 'tools/ci')
        self.assertEqual(owners.owner_of('docs/architecture/ARCHITECTURE.md'), 'docs')
        self.assertEqual(owners.owner_of('.github/workflows/ci.yml'), '.github')
        self.assertEqual(owners.owner_of('scripts/gate.sh'), 'scripts')
        self.assertEqual(owners.owner_of('fixtures/sample/README.md'), 'fixtures')
        self.assertEqual(owners.owner_of('pubspec.yaml'), 'root')

    def test_owner_of_normalizes_backslashes_and_leading_dot(self):
        self.assertEqual(owners.owner_of('./packages\\live_ui\\lib\\live_ui.dart'), 'packages/live_ui')

    def test_cli_who(self):
        out = io.StringIO()
        with redirect_stdout(out):
            code = owners.main(['--who', 'packages/live_ui/lib/live_ui.dart'])
        self.assertEqual(code, 0)
        self.assertEqual(out.getvalue().strip(), 'packages/live_ui')

    def test_cli_files(self):
        out = io.StringIO()
        with redirect_stdout(out):
            code = owners.main(['--files'])
        self.assertEqual(code, 0)
        listed = out.getvalue().splitlines()
        self.assertIn('apps/pure_live', listed)
        self.assertIn('packages/live_ui', listed)
        self.assertIn('packages/live_translate', listed)

    def test_cli_files_filtered(self):
        out = io.StringIO()
        with redirect_stdout(out):
            code = owners.main(['--files', 'packages/live_translate'])
        self.assertEqual(code, 0)
        self.assertEqual(out.getvalue().splitlines(), ['packages/live_translate'])

    def test_cli_check_passes_on_real_repo(self):
        res = subprocess.run(
            [sys.executable, str(ROOT / 'tools' / 'docs' / 'owners.py'), '--check'],
            cwd=ROOT,
            capture_output=True,
            text=True,
            encoding='utf-8',
            check=False,
        )
        self.assertEqual(res.returncode, 0, res.stderr)


if __name__ == '__main__':
    unittest.main()
