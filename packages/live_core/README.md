# `packages/live_core`

Pure-Dart domain models, platform contracts, link resolvers, and 34 live-streaming platform adapters.

## Responsibility

- Define core models (`LiveRoom`, `LiveArea`, `LiveMessage`, `LiveGift`, `PlayLine`, `InputRecipe`, `SiteError`) and `LiveSite`.
- Maintain platform IDs (`SiteIds`), lazy adapter registry (`SiteRegistry`), URL/share-link parser, and per-site API adapters under `lib/src/sites/`.

## Dependency Rules

- **Allowed `live_*` deps**: `live_net` only.
- **Forbidden**: ANY Flutter SDK dependency or import (`flutter`, `flutter_test`), and any dependency on `live_danmaku`, `live_media`, `live_player`, `live_store`, or `live_ui`.

## Core Entrypoints

- `lib/live_core.dart` — public barrel export.
- `lib/src/sites.dart` — `SiteIds` (supported, voice-only, retired platforms) and `SiteRegistry`.
- `lib/src/live_site.dart` — `LiveSite` interface and capability flags.
- `lib/src/live_room.dart` & `lib/src/play_line.dart` — room identity, qualities, and stream line models.
- `lib/src/live_message.dart` & `lib/src/live_gift.dart` — normalized chat, SuperChat, and gift models.
- `lib/src/links.dart` — platform room URL and share-text parser.
- `lib/src/sites/<platform>/` — individual platform adapter implementations.

## Key Invariants

- All adapter tests MUST use mocked `LiveHttp` + redacted fixtures (`fixtures/`); never call real servers in tests.
- Keep `SiteIds.retired` readable so historical follows/links show graceful retired status.

## Test & Verification

```bash
(cd packages/live_core && dart test)
```
