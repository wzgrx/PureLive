# Claude & AI Assistant Quickstart

Read [`AGENTS.md`](AGENTS.md) first, then [`docs/guides/AI_MAINTENANCE_GUIDE.md`](docs/guides/AI_MAINTENANCE_GUIDE.md) and [`docs/architecture/MODULE_MAP.md`](docs/architecture/MODULE_MAP.md).

## Environment & Commands

- **Toolchain source of truth**: [`toolchain.env`](toolchain.env) (Flutter `3.50.4`, Dart `3.14.4`, Gradle `9.9.4`, Kotlin `2.5.0`, JDK `27`, Android SDK `37.2`).
- **WSL environment**: `scripts/gate.sh` auto-detects `$HOME/tools/flutter-sdk/3.50.4/bin` and `~/tools/purelive-env.sh`.
- **Repository**: `wzgrx/PureLive` (use `--repo wzgrx/PureLive` with `gh`).
- **Quick check**: `bash scripts/gate.sh --quick` or `python3 tools/ci/check_repo_hygiene.py`.
- **Full gate**: `bash scripts/gate.sh --all`.

## Key Conventions

- Read the target package's `README.md` before modifying code inside `packages/<pkg>/` or `apps/pure_live/`.
- User-facing UI text defaults to Simplified Chinese (`apps/pure_live/assets/translations/zh.json`) with matching English (`en.json`); code and commit messages use concise English.
- Keep PRs single-purpose and newly created Dart files `<= 400` lines.
