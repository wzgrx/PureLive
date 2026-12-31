# AI Maintenance Guide (Optimized for DeepSeek & Compact-Context Models)

Maintained by `wzgrx`, **Google Neon**, and **GPT 6.3 Astra**. This manual is specifically engineered so **any AI model** — including fast or smaller-context models like DeepSeek, Qwen, Flash, or human newcomers — can safely modify PureLive with zero guesswork and zero accidental regressions.

---

## 1. Five Golden Rules (Read Before Every Edit)

1. **One Responsibility Per Task**: Change only one bug, one platform adapter, one setting, or one tray per PR. Do not opportunistically refactor unrelated files.
2. **File Size & Anti-Monolith Discipline**: Keep every newly created Dart file **<= 400 lines** (`> 500` lines fails `check_repo_hygiene.py --strict-size`). If an existing file is already **> 800 lines** and your change would add **> 50 net lines**, extract a focused sub-widget or helper file first — never pile more responsibilities into a 1,000+ line file.
3. **Fact-Based & Evidence-Gated Triage (Never Blindly Appease or Blindly Patch)**: Before implementing an Issue or approving a PR, trace the exact code state machine and evaluate it against [`MAINTENANCE.md`](../../MAINTENANCE.md) (`ACCEPTED` / `SCOPED_ACCEPT` / `NEEDS_INFO` / `DEFERRED` / `DECLINED` / `REQUEST_CHANGES`). If a bug report's text cannot uniquely isolate one root cause (e.g., multiple plausible network, container, IPv6, proxy, or platform branches), **never write speculative code fixes** — reply honestly under `NEEDS_INFO` (`需要补充信息`) requesting redacted `Debug` AppLog (`设置 -> 通用与网络 -> 高级诊断 -> 日志管理`), exact step-by-step reproduction + room ID, screenshots/video, and network/proxy matrix. Never accept changes that break existing UI layout density, bypass destructive-action confirmation, exceed the 4-pane hardware decoder budget, risk upstream platform IP bans, leak secrets/cookies into WebDAV sync, or break `4 x 12` Settings IA / TV D-Pad focus.
4. **Read Local README First**: Before editing any file under `packages/<pkg>/` or `apps/pure_live/`, read its `README.md` (25-45 lines) to check allowed dependencies, entrypoints, and single-package test command.
5. **Never Invent Tokens or Strings**:
   - UI colors -> `Theme.of(context)` / `LiveColors` (`packages/live_ui`).
   - UI icons -> `AppIcons` (`packages/live_ui`).
   - UI text styles -> `live_ui` 5 typography roles + `w400` / `w600` only.
   - User-visible text -> add keys to `apps/pure_live/assets/translations/zh.json` and `en.json` (alphabetically sorted, 4-space indent).
6. **Verify Immediately with Narrow-to-Wide Tests**: Run the single package's unit test first, then run `bash scripts/gate.sh --quick` or `bash scripts/gate.sh --all`.

---

## 2. Red-Black List (Do vs. Never Do)

| NEVER DO (Red Line) | ALWAYS DO (Safe Pattern) |
|---|---|
| Import `package:flutter/...` inside pure-Dart `packages/live_*` | Keep domain, HTTP, parsing, danmaku, relay, record, store, translate in pure Dart |
| Import `features/a/internal.dart` from `features/b/` | Put shared code in `apps/pure_live/lib/shared/` or `packages/live_ui/`; only import `features/a/a_page.dart` |
| Write `Color(0xFF...)`, `Colors.blue`, `Icons.close`, `fontSize: 14`, `FontWeight.bold` in features | Use `LiveColors` / `Theme.of(context).colorScheme`, `AppIcons.*`, and `live_ui` text roles (`w400`/`w600`) |
| Put `BackdropFilter`, `ClipRRect`, or 3D `Matrix4` perspective on video surfaces | Keep video surfaces flat 2D compositor layers; use dark linear gradients for control contrast |
| Stack a modal `AlertDialog` over an open bottom/side sheet | Switch sub-views inside one `AdaptivePanel` / `RoomMenuPanel` shell |
| Open a second upstream HTTP/FLV stream for translation or thumbnails | Tap `FlvSplicer` output or subscribe non-destructively to `HlsWindow` |
| Add ONNX / sherpa-onnx to `PureLive Standard` or sync API keys/cookies over WebDAV | Keep Standard 0-ONNX; store keys in `SecretStore` and obey WebDAV 7-category isolation |
| Let tests hit real live-streaming servers or use `< 1s` flaky timers | Use mocked `LiveHttp` + redacted files in `fixtures/`; keep test timers deterministic |
| Modify `assets/version.json`, `assets/releases.json`, or app version outside a release | Leave version manifests untouched in feature/bugfix PRs |
| Guess or ship speculative bugfixes when an Issue lacks logs/repro and has multiple plausible causes | Trace the state machine honestly, label `需要补充信息` (`NEEDS_INFO`), and ask for `Debug` AppLog + steps + screenshot/video |

---

## 3. Four Foolproof Standard Recipes

### Recipe 1: `ADD_NEW_PLATFORM`

Goal: Add a new live platform `<id>` (lowercase ASCII, e.g. `examplelive`) with optional danmaku.

1. **Declare platform ID** in `packages/live_core/lib/src/sites.dart`:
   - Add `static const String <camelId> = '<id>';` to `SiteIds`.
   - Append `<camelId>` to `SiteIds.supported` (and `SiteIds.voiceLive` if audio-only).
2. **Implement adapter** under `packages/live_core/lib/src/sites/<id>/`:
   - Create `<id>_site.dart` implementing `LiveSite` (split signing/parsing helpers if > 300 lines).
   - Export it in `packages/live_core/lib/live_core.dart` and register link parsing in `packages/live_core/lib/src/links.dart`.
3. **Add fixtures & pure-Dart tests** in `packages/live_core/test/sites/<id>_test.dart`:
   - Mock HTTP via `package:live_net/testing.dart`; never call live URLs.
   - Verify with: `(cd packages/live_core && dart test test/sites/<id>_test.dart)`.
4. **Add danmaku (if platform has live chat)**:
   - Implement `DanmakuConnection` under `packages/live_danmaku/lib/src/sites/<id>/`.
   - Register the factory in `packages/live_danmaku/lib/src/registry.dart`.
   - Add unit tests in `packages/live_danmaku/test/` and run `(cd packages/live_danmaku && dart test)`.
5. **Wire into app shell**:
   - Register factory in `apps/pure_live/lib/app/platforms.dart`.
   - Add platform logo asset/mapping in `packages/live_ui/lib/src/icons/platform_logo.dart`.
   - Add localized platform name in `apps/pure_live/assets/translations/zh.json` & `en.json` (sorted keys, 4-space indent).
6. **Run gate**: `bash scripts/gate.sh --quick` + `python3 tools/gate/check_fixtures.py` + `python3 tools/gate/check_deps.py`.

---

### Recipe 2: `ADD_NEW_SETTING`

Goal: Add a strongly-typed preference without breaking the 4-group x 12-entry settings IA or legacy backups.

1. **Pick the right domain part file** under `packages/live_store/lib/src/settings/`:
   - `settings_app.dart` / `settings_appearance.dart` / `settings_danmaku.dart` / `settings_player.dart` / `settings_recorder.dart` / `settings_sources_window.dart` / `settings_local_interaction.dart`.
   - Define `static const BoolSetting / IntSetting / DoubleSetting / StringSetting` with a safe default that preserves existing behavior on upgrade.
   - Re-expose it on `Settings` in `packages/live_store/lib/src/settings/settings.dart` and include it in `Settings.all`.
2. **Check WebDAV / Backup classification**:
   - If the value is a secret, API key, local cache path, or device-only toggle, store it in `SecretStore` or exclude it in `packages/live_store/lib/src/backup/backup_service.dart` (see WebDAV 7-category isolation in [TRANSLATION_ARCHITECTURE.md](../architecture/TRANSLATION_ARCHITECTURE.md)).
3. **Expose in UI (never add a 13th top-level entry)**:
   - Add the tile under the matching sub-page in `apps/pure_live/lib/features/settings/settings_catalog_*.dart` and register its search metadata in `settings_catalog_search.dart`.
   - Use `SettingsRow` / `SettingsTile` from `packages/live_ui`; never hardcode colors, icons, or font sizes.
4. **Add i18n strings**:
   - Add title & subtitle keys to `apps/pure_live/assets/translations/zh.json` and `en.json` (sorted, 4 spaces).
5. **Test & verify**:
   - `(cd packages/live_store && dart test)`
   - `(cd apps/pure_live && flutter test test/features/settings/)`
   - `python3 tools/gate/check_ui_structure.py`

---

### Recipe 3: `ADD_NEW_UI_TRAY`

Goal: Add a new sub-tray or tool panel (e.g., inside the live room or discovery page) adhering to all 8 Design Pillars.

1. **Check Design Pillars first** ([DESIGN_PILLARS.md](../architecture/DESIGN_PILLARS.md)):
   - Must open inside the single-shell `AdaptivePanel` / `RoomPanelKind` container — never stack modal dialogs over an existing tray.
   - Fullscreen / MultiView / TV trays MUST enforce Forced-Dark cinema theme (`#000000` / dark surface, zero light flash).
   - Keep single-card color budget `<= 1`, zero `BackdropFilter` over video, zero 3D transforms on video.
2. **Choose the correct home**:
   - Pure stateless reusable widget -> `packages/live_ui/lib/src/widgets/` (must not import any other `live_*` package).
   - Feature-specific tray -> `apps/pure_live/lib/features/<feature>/` (e.g., `features/live_play/buttons/` or `features/live_play/dialogs/`).
   - Cross-feature panel shell -> `apps/pure_live/lib/shared/panels/room_panel.dart` (`RoomPanelKind`).
3. **Wire navigation & back chain**:
   - Ensure pressing Back / Esc closes the tray first before exiting fullscreen or leaving the room.
   - If the tray lives in a live room, add an entry inside `RoomMenuPanel` (`features/live_play/buttons/room_menu_panel.dart`) so it stays 100% reachable even when not pinned to a quick slot.
4. **Verify typography, 2x scaling & narrow width**:
   - Use only `live_ui` text roles and `AppIcons`.
   - Write a widget test checking both normal scale (`1.0x`) and large text (`2.0x` at `360dp` width) plus dark/light theme parity.
5. **Run gate**:
   - `python3 tools/gate/check_ui_structure.py`
   - `(cd apps/pure_live && flutter test <your_widget_test.dart>)`

---

### Recipe 4: `ADD_NEW_TRANSLATION_PROVIDER`

Goal: Add a new speech-to-text, direct speech translation, or text translation backend cleanly inside `packages/live_translate`.

1. **Implement only one minimal interface** in `packages/live_translate/lib/src/providers/<name>/`:
   - `TextTranslator` for MT / LLM / Companion text translation (support optional 3-5 sentence context window + room glossary).
   - `SpeechProvider` for `streamingAsr`, `chunkedAsr`, or `directTranslation` (declare accurate `SpeechCapabilities`, including `supportsNativeFinal` and accepted sample rates).
2. **Enforce real-time safety invariants**:
   - Accept and propagate `TranslationEpoch`; drop stale responses immediately on epoch mismatch.
   - Respect `BoundedAudioQueue` drop semantics (`AudioGap`); never block or throw into playback/recording callers.
   - Route errors cleanly to `BudgetGuard` / fallback state so translation failure NEVER interrupts playback or recording.
3. **Protect Standard build & secrets**:
   - Never add ONNX or native model binaries to `PureLive Standard` dependencies.
   - Store provider API keys strictly in `SecretStore` (excluded from WebDAV/backups).
4. **Test offline with pure Dart**:
   - Mock HTTP/WS transport via `package:live_net/testing.dart`.
   - Cover: epoch cancellation, silence/hallucination suppression, error recovery, and `draft -> stabilized -> committed` (<= 2 preview revisions).
   - Verify with `(cd packages/live_translate && dart test)` and `python3 tools/gate/check_deps.py`.
