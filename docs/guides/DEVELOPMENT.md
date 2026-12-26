# Local Development Guide

All toolchain versions are pinned in [`toolchain.env`](../../toolchain.env) (the single source of truth).

## 1. Pinned Toolchain Baseline

| Component | Version (`toolchain.env`) |
|---|---|
| Flutter | `3.50.4` (rev `fd84ba6db8`, with official semantics patch via `tools/flutter_sdk/prepare.py`) |
| Dart | `3.14.4` |
| JDK | Temurin `27` (`27.0.1.1+4`) |
| Gradle / AGP / Kotlin | Gradle `9.9.4` · AGP `9.5.3` · Kotlin `2.5.0` |
| Android SDK / NDK | `compileSdk 37.2` · `build-tools 37.0.0` · `NDK 30.0.16248370` · `platform-tools 37.0.3` |
| Native Desktop / Media | Clang `23.1.6` · CMake `4.5.1` · Ninja `1.13.2` · libmpv `0.42.0` · FFmpeg `9.1` |
| Apple Cloud Build | Xcode `27.2` · CocoaPods `1.17.0` |
| Python (tooling & CI) | `3.15.2` (CI scripts use stdlib only and work on Python 3.10+) |

Check upstream updates with:

```bash
GITHUB_TOKEN=$(gh auth token) dart run tools/check_latest/bin/check_latest.dart
```

## 2. First-Time Workspace Bootstrap

### WSL / Linux

```bash
# Load local toolchain (or ensure Flutter 3.50.4 & JDK 27 are on PATH)
source ~/tools/purelive-env.sh 2>/dev/null || true
export PATH="$HOME/tools/flutter-sdk/3.50.4/bin:$PATH"

# Verify SDK + fetch shared workspace packages
flutter --version
flutter pub get --enforce-lockfile

# Fetch cached FFmpegKit 9.1 bundle required by apps/pure_live Linux tests & builds
bash tools/ffmpeg_kit/fetch.sh linux
# For Android builds, also fetch Android bundle:
bash tools/ffmpeg_kit/fetch.sh android
```

### Windows

```powershell
# Fetch Windows FFmpegKit bundle
pwsh -NoProfile -File tools\ffmpeg_kit\fetch.ps1 windows
flutter pub get --enforce-lockfile
```

### Isolated Flutter SDK Semantics Patch

Never mutate a globally shared Flutter SDK unexpectedly; prepare or verify the isolated SDK copy using:

```bash
python3 tools/flutter_sdk/prepare.py --test
```

## 3. Running Tests & Quality Gates

### Fast Single-Package Iteration

Pure-Dart packages run directly under `dart test` (seconds):

```bash
(cd packages/live_core && dart test)
(cd packages/live_danmaku && dart test)
(cd packages/live_media && dart test)
(cd packages/live_store && dart test)
(cd packages/live_record && dart test)
```

Flutter packages run under `flutter test`:

```bash
(cd packages/live_ui && flutter test)
(cd packages/live_player && flutter test)
(cd apps/pure_live && flutter test test/features/settings/)
```

### Unified Quality Gate (`scripts/gate.sh`)

```bash
# Fast static & hygiene checks (format, repo hygiene, deps, fixtures, UI structure, analyze)
bash scripts/gate.sh --quick

# Check only changed workspace members + repo checks
bash scripts/gate.sh

# Full workspace gate (required before pushing / opening a PR)
bash scripts/gate.sh --all
```

Individual Python checks can also be run standalone:

```bash
python3 tools/ci/check_repo_hygiene.py
python3 tools/gate/check_deps.py
python3 tools/gate/check_fixtures.py
python3 tools/gate/check_ui_structure.py
```

## 4. Test App Isolation & Conventions

- **Android Dev Package**: `debug` and `profile` builds use `com.mystyle.purelive.v4dev`, coexisting safely beside a user's production `com.mystyle.purelive` install.
- **Localization**: Every user-visible string goes into `apps/pure_live/assets/translations/zh.json` and `en.json` (sorted keys, 4-space indentation).
- **Formatting**: `dart format` with `120`-character line width (`very_good_analysis` + `--fatal-infos`).
- **Offline Tests**: Automated tests must never access real streaming platforms; use `package:live_net/testing.dart` and redacted files in `fixtures/`.
