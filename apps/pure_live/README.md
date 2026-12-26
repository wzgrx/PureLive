# `apps/pure_live`

Flutter application shell for Android (Phone/Tablet/TV), Windows, Linux, macOS, and iOS/iPadOS.

## Responsibility

- Wire all `packages/live_*` services, routes, themes, localization (`15` languages), and native platform channels.
- Implement user-facing features under `lib/features/`, cross-feature helpers under `lib/shared/`, desktop chrome under `lib/app/desktop/`, and Android TV UI under `lib/tv/`.

## Dependency Rules

- **Allowed `live_*` deps**: all workspace `packages/live_*` packages.
- **Forbidden**:
  - Cross-feature internal imports: `lib/features/<a>/` may import `lib/features/<b>/` ONLY via `<b>/<b>_page.dart`.
  - Raw `Color(0x...)`, `Colors.*`, `Icons.*`, `fontSize: <num>`, or `FontWeight.bold` in UI pages/shared code (use `live_ui`).
  - Importing `package:flutter/material.dart` inside any `features/*/logic/` file.

## Core Entrypoints

- `lib/main.dart` — process entry and bootstrap invocation.
- `lib/app/app.dart` — `MaterialApp`, theme, `LiveUiScope`, locale, and Phone/TV mode switch.
- `lib/app/services.dart` & `lib/app/bootstrap.dart` — service container and startup sequence.
- `lib/app/platforms.dart` — platform adapters, proxy policies, and cookie vault wiring.
- `lib/routes/app_router.dart` & `lib/routes/tv_router.dart` — routing and deep links.
- `lib/features/live_play/live_play_page.dart` & `logic/room_controller.dart` — live room shell and state controller.
- `lib/features/settings/settings_page.dart` & `settings_catalog.dart` — 4-group x 12-entry settings IA.

## Test & Verification

```bash
bash tools/ffmpeg_kit/fetch.sh linux
(cd apps/pure_live && flutter test)
python3 tools/gate/check_ui_structure.py
```
