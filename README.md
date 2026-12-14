# PureLive v6 — Live Subtitle & Real-Time Translation (`feat/live-translate`)

> **Independent empty-root orphan branch**: Starts from a true empty root commit (`4b825dc642cb6eb9a060e54bf8d69288fbee4904`) and contains **strictly** the PureLive v6 live subtitle, real-time speech/chat translation, recording bilingual SRT export, Studio UI, and host integration deliverables — zero unrelated repository history or untouched files.

- **Target Baseline**: `origin/astra-6.3-max` @ `3d2ec4f9e`
- **Toolchain Verified**: Flutter `3.50.3` / Dart `3.14.3`
- **Code Review Sign-Off**: Astra 6.3 (`gpt-6.3-astra`) Final Gate — **`NO_DEFECTS_FOUND (0 P0 / 0 P1)`**

---

## Repository Contents (40 Files)

### 1. Specifications (`docs/live-translate/` — 2 files)
- `docs/live-translate/purelive_v6_translation_architecture.md` — End-to-end PureLive v6 translation architecture, contracts, audio/subtitle pipeline, resource arbitration, and safety invariants.
- `docs/live-translate/purelive_studio_translate_ui_spec.md` — Studio live caption overlay, settings workspace, MultiView single-lease UX, TV D-Pad, and recording SRT UI specification.

### 2. Host Wiring Patch (`integration/` — 1 file)
- `integration/astra-6.3-max-host-wiring.patch` — Unified diff generated against `origin/astra-6.3-max @ 3d2ec4f9e` covering all 28 modified baseline files across `packages/{contracts,application,providers,media,adapters,presentation}`, `native/astra_ui`, and `apps/client` (verified 100% clean via `git apply --check` on a fresh `git archive 3d2ec4f9e`).

### 3. New Translation Sources & Unit Tests (36 Dart files)
- **`packages/contracts`** (4 files): `translation_models.dart`, `translation_preferences.dart`, `translation_providers.dart`, `test/translation_contracts_test.dart`
- **`packages/application`** (8 files): `bilingual_srt_exporter.dart`, `media_resource_arbiter.dart`, `message_batcher.dart`, `silence_hallucination_gate.dart`, `subtitle_normalizer.dart`, `translation_session_controller.dart`, `translation_timeline.dart`, `test/translation_engine_test.dart`
- **`packages/providers`** (8 files): `translation_providers.dart`, `translation/{companion_client,deepl_translator,openai_compatible_speech,openai_compatible_translator,translation_http,translation_registry}.dart`, `test/translation_providers_test.dart`
- **`packages/media`** (3 files): `audio_pipeline.dart`, `subtitle_bridge.dart`, `test/media_translation_pipeline_test.dart`
- **`packages/adapters`** (3 files): `recording_subtitles.dart`, `translation_secrets.dart`, `test/adapters_translation_test.dart`
- **`packages/presentation`** (2 files): `src/translation_bridge.dart`, `test/translation_presentation_test.dart`
- **`native/astra_ui`** (6 files): `src/{live_caption_overlay,translation_drawers,translation_settings,translation_tokens,translation_tv_recording}.dart`, `test/translation_ui_test.dart`
- **`apps/client`** (2 files): `lib/translation_host.dart`, `test/translation_client_test.dart`

---

## One-Command Integration & Verification

Apply this orphan branch onto a clean checkout of `origin/astra-6.3-max @ 3d2ec4f9e`:

```bash
# 1. Start from baseline commit 3d2ec4f9e
git checkout -b integrate/live-translate 3d2ec4f9e

# 2. Overlay the 36 new Dart source/test files & docs from origin/feat/live-translate
git fetch origin feat/live-translate
git checkout origin/feat/live-translate -- docs packages native apps

# 3. Apply the verified host-wiring patch
git show origin/feat/live-translate:integration/astra-6.3-max-host-wiring.patch | git apply --check
git show origin/feat/live-translate:integration/astra-6.3-max-host-wiring.patch | git apply

# 4. Run full translation test suites across all 8 packages (Flutter 3.50.3 / Dart 3.14.3)
for pkg in packages/contracts packages/application packages/providers packages/media packages/adapters packages/presentation; do
  (cd "$pkg" && flutter test --no-pub)
done
(cd native/astra_ui && flutter test --no-pub test/translation_ui_test.dart)
(cd apps/client && flutter test --no-pub test/translation_client_test.dart test/workflows_test.dart test/playback_test.dart)
```

---

## Verification Summary

| Package | Format (New Files) | Targeted `dart analyze` | Unit Tests (`flutter test --no-pub`) |
| --- | --- | --- | --- |
| `packages/contracts` | 0 changed | No issues found | **14 / 14 passed** |
| `packages/application` | 0 changed | No issues found | **34 / 34 passed** |
| `packages/providers` | 0 changed | No issues found | **12 / 12 passed** |
| `packages/media` | 0 changed | No issues found | **20 / 20 passed** |
| `packages/adapters` | 0 changed | No issues found | **9 / 9 passed** |
| `packages/presentation` | 0 changed | 0 issues in translation files | **3 / 3 passed** |
| `native/astra_ui` | 0 changed | No issues found | **10 / 10 passed** (`translation_ui_test.dart`) |
| `apps/client` | 0 changed | 0 issues in translation files | **4 / 4 passed** (`translation_client_test.dart`) + 6/6 (`workflows` + `playback`) |
| **Total Translation Suites** | **36 / 36 clean** | **0 defects** | **106 / 106 passed** |

### Astra 6.3 Final Gate Sign-Off
- **Core / Contracts / Engine / Providers / Media / Adapters / Presentation / Studio UI / Client Host**: All P0/P1 findings resolved and verified across multi-round `gpt-6.3-astra` audits.
- **Final Verdict**: `VERDICT: NO_DEFECTS_FOUND (0 P0 / 0 P1)`.
