# `packages/live_iptv`

Pure-Dart IPTV engine: M3U/TXT playlist parsing, XMLTV/EPG guide parsing and matching, catch-up URL templating, and `LiveSite` integration.

## Responsibility

- Parse M3U and TXT channel playlists (`lib/src/playlist/`) and programme guides (`lib/src/guide/`).
- Synchronize and reconcile playlists/guides behind a storage interface (`library.dart`, `importer.dart`, `reconcile.dart`).
- Build catch-up/timeshift playback URLs (`catchup.dart`) and expose IPTV channels as a standard `LiveSite` (`iptv_site.dart`).

## Dependency Rules

- **Allowed `live_*` deps**: `live_core`, `live_net`.
- **Forbidden**: ANY Flutter SDK dependency or direct SQLite/UI dependency (`live_store`, `live_ui`, `live_player`).

## Core Entrypoints

- `lib/live_iptv.dart` — public barrel export.
- `lib/src/iptv_site.dart` — `LiveSite` adapter exposing IPTV channels to the app.
- `lib/src/library.dart` & `lib/src/importer.dart` — playlist/EPG sync orchestration.
- `lib/src/playlist/playlist_parser.dart`, `m3u_parser.dart`, `txt_parser.dart` — playlist parsers.
- `lib/src/guide/guide_parser.dart` & `matcher.dart` — EPG parser and channel-to-guide matcher.
- `lib/src/catchup.dart` & `lib/src/model.dart` — catch-up URL builder and IPTV data models.

## Key Invariants

- Treat untrusted user playlists/EPGs defensively; malformed lines or oversized files must fail cleanly without crashing.

## Test & Verification

```bash
(cd packages/live_iptv && dart test)
```
