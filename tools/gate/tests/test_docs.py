import importlib.util
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
DOCS_PY = ROOT / 'tools' / 'docs' / 'docs.py'
HYGIENE_PY = ROOT / 'tools' / 'ci' / 'check_repo_hygiene.py'


def _load_hygiene():
    spec = importlib.util.spec_from_file_location('check_repo_hygiene', HYGIENE_PY)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class DocsTest(unittest.TestCase):
    """Repository hygiene checker and docs.py compatibility wrapper tests."""

    def setUp(self):
        self.hygiene = _load_hygiene()
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        self.write('pubspec.yaml', 'name: root\nworkspace:\n  - apps/pure_live\n  - packages/live_translate\n')
        for rel in self.hygiene.REQUIRED_FILES:
            self.write(rel, '# placeholder\n')
        for shot in self.hygiene.REQUIRED_SCREENSHOTS:
            self.write(f'docs/media/screenshots/{shot}', 'img')
        self.write('apps/pure_live/README.md', '# Package\n\n## Responsibility\nHandles core package features.\n\n## Dependencies\nNone.\n\n## Entrypoints\n- lib/\n\n## Test\ndart test\n\n## Notes\nMinimal synthetic README for test.\n')
        self.write('packages/live_translate/README.md', '# Package\n\n## Responsibility\nHandles core package features.\n\n## Dependencies\nNone.\n\n## Entrypoints\n- lib/\n\n## Test\ndart test\n\n## Notes\nMinimal synthetic README for test.\n')

    def write(self, rel, text):
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding='utf-8')
        return path

    def test_clean_repo_passes(self):
        self.assertEqual(self.hygiene.main(['--check'], root=self.root), 0)

    def test_missing_required_file_fails(self):
        (self.root / 'docs/architecture/MODULE_MAP.md').unlink()
        errors = self.hygiene.check_required_structure(self.root)
        self.assertTrue(any('docs/architecture/MODULE_MAP.md' in e for e in errors))

    def test_missing_package_readme_fails(self):
        (self.root / 'packages/live_translate/README.md').unlink()
        errors = self.hygiene.check_package_readmes(self.root)
        self.assertTrue(any('packages/live_translate/README.md' in e for e in errors))

    def test_broken_markdown_link_fails(self):
        self.write('docs/README.md', '[broken](does_not_exist.md)\n')
        errors = self.hygiene.check_markdown_links(self.root)
        self.assertTrue(any('does_not_exist.md' in e for e in errors))

    def test_legacy_tasks_toml_and_chinese_dir_rejected(self):
        self.write('docs/tasks.toml', '[[task]]\n')
        (self.root / 'docs/A-legacy').mkdir(parents=True)
        self.write('.claude/settings.json', '{}\n')
        self.write('CLAUDE.md', '# retired\n')
        errors = self.hygiene.check_legacy_cleanup(self.root)
        self.assertTrue(any('docs/tasks.toml' in e for e in errors))
        self.assertTrue(any('docs/A-legacy' in e for e in errors))
        self.assertTrue(any('.claude' in e for e in errors))
        self.assertTrue(any('CLAUDE.md' in e for e in errors))

    def test_orphaned_legacy_ref_and_deprecated_policy_rejected(self):
        self.write('docs/README.md', 'See docs/tasks.toml for details.\n')
        self.write('CONTRIBUTING.md', 'Opus 5.5 required.\n')
        errors = self.hygiene.check_orphaned_refs_and_policy(self.root)
        self.assertTrue(any('docs/tasks.toml' in e for e in errors))
        self.assertTrue(any('Opus 5.5' in e for e in errors))

    def test_docs_wrapper_passes_on_real_repo(self):
        res = subprocess.run(
            [sys.executable, str(DOCS_PY), '--check'],
            cwd=ROOT,
            capture_output=True,
            text=True,
            encoding='utf-8',
            check=False,
        )
        self.assertEqual(res.returncode, 0, res.stderr)


if __name__ == '__main__':
    unittest.main()
