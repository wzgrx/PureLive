# Release Process

This guide covers end-to-end version preparation, multi-platform building, real-device validation, and GitHub Release publishing.

## 1. Pre-Release Checklist

1. **Full Gate Pass**: Run `bash scripts/gate.sh --all` and confirm `gate: passed` with zero analyzer infos/warnings and 100% passing unit/widget tests.
2. **Version Bump** (release commit only):
   - Update `version: <X.Y.Z>+<BUILD>` in `apps/pure_live/pubspec.yaml`.
   - Finalize release notes in `docs/releases/<X.Y.Z>.md` and add an entry to `docs/releases/CHANGELOG.md`.
   - Update `assets/version.json` and `assets/releases.json` (used by in-app update checks; never delete these files).
   - Validate version consistency: `python3 tools/release/check_version.py`.
3. **Optional Time-Shift Check**: Run `tools/timeshift/run.sh` (`+30d`, `+1y`, `+5y`) if date/expiration logic changed.

## 2. Multi-Platform Builds

### Android (WSL / Linux / GitHub Actions `release.yml`)

```bash
bash tools/ffmpeg_kit/fetch.sh android
cd apps/pure_live
flutter build apk --release --split-per-abi
# Optional universal APK:
flutter build apk --release
```

Output artifacts:
- `PureLive-<ver>-<build>-android-arm64-v8a-release.apk` (recommended for modern phones)
- `PureLive-<ver>-<build>-android-armeabi-v7a-release.apk`
- `PureLive-<ver>-<build>-android-universal-release.apk` *(optional)*

Never commit signing keystores or signing passwords to git.

### Windows (Windows Host / GitHub Actions `release.yml`)

```powershell
pwsh -NoProfile -File tools\release\package_windows.ps1 build\release
```

Output artifacts:
- `PureLive-<ver>-<build>-windows-x64-portable.zip` (stores data in `UserData/` beside `pure_live.exe`)
- `PureLive-<ver>-<build>-windows-x64-setup.exe` (Inno Setup `7.1.1`)

### Linux (WSL / Ubuntu / GitHub Actions `release.yml`)

```bash
bash tools/release/package_linux.sh build/release
```

Output artifact:
- `PureLive-<ver>-<build>-linux-x64.tar.gz`

### macOS & iOS (GitHub Actions `apple.yml`)

Triggered automatically on `v*` tag push or manually via **Actions -> Apple -> Run workflow**:
- `PureLive-<ver>-<build>-macos-universal.zip` & `.dmg` (ad-hoc signed)
- `PureLive-<ver>-<build>-ios-unsigned.ipa` (for AltStore / SideStore)
- `PureLive-<ver>-<build>-ios-trollstore.ipa` (ad-hoc signed for TrollStore)

## 3. Real-Device Smoke Verification

Before promoting a pre-release to Latest:

- **Android Phone**: Install release APK, verify cold start, Follow/Popular/Search, Live Room playback (portrait + landscape + Douyin portrait fullscreen), 4x12 Settings, Dark/Light/OLED themes, and `logcat` clean of Flutter exceptions or `RenderFlex` overflows.
- **Android TV**: Verify 720p/1080p D-pad focus rings, 5% overscan safe margin, TV Settings, and Forced-Dark cinema overlay.
- **Desktop (Windows / Linux / macOS)**: Verify cold launch, custom title bar / menu bar, dual-pane settings, single room + MultiView playback, and clean shutdown.

## 4. Tagging & Publishing

1. Push the release commit and tag `v<X.Y.Z>` (or `v<X.Y.Z>+<BUILD>`):
   ```bash
   git tag v6.1.0
   git push origin v6.1.0
   ```
2. `.github/workflows/release.yml` builds Android (`arm64-v8a` / `armeabi-v7a`), Windows (`x64`), and Linux (`x64`), computes unified `SHA256SUMS.txt`, and publishes them to the GitHub Release using `docs/releases/<X.Y.Z>.md`.
3. `.github/workflows/apple.yml` builds macOS & iOS packages and attaches or uploads verified artifacts.
