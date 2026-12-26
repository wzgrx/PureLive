# `packages/live_vod`

Pure-Dart VOD, public replay, and TV music domain: Bilibili UGC/PGC APIs, multi-platform public video catalogs, replays, VOD danmaku/subtitles, and music queues.

## Responsibility

- Fetch and parse Bilibili UGC/PGC videos, public live replays (Bilibili, Douyu, Huya, CHZZK, SOOP), and multi-platform public video catalogs (`lib/src/catalog/`).
- Parse VOD danmaku, subtitle tracks/cues (`VodSubtitleTrack` / `VodSubtitleCue`), and storyboards.
- Manage TV music mode: playlist import, track matching, lyrics, play queue, and audio cache policies (`lib/src/music/`).

## Dependency Rules

- **Allowed `live_*` deps**: `live_core`, `live_net`.
- **Forbidden**: ANY Flutter SDK dependency or UI code; never depend on `live_ui`, `live_player`, or `live_store`.

## Core Entrypoints

- `lib/live_vod.dart` — public barrel export.
- `lib/src/ugc_api.dart`, `lib/src/pgc_api.dart`, `lib/src/client.dart` — Bilibili VOD APIs and stream resolution.
- `lib/src/catalog/public_video.dart` & `lib/src/catalog/*.dart` — public video catalog adapters.
- `lib/src/bilibili_replay.dart`, `lib/src/douyu/`, `lib/src/huya/`, `lib/src/chzzk/`, `lib/src/soop/` — platform replay modules.
- `lib/src/models.dart`, `lib/src/danmaku.dart`, `lib/src/streams.dart` — VOD models, subtitle cues, and danmaku parsers.
- `lib/src/music/music_api.dart`, `queue.dart`, `lyrics.dart`, `audio_cache.dart` — TV music domain.

## Key Invariants

- Preserve `VodSubtitleCue` structures cleanly; `live_translate` reuses them directly for VOD/replay subtitle translation.

## Test & Verification

```bash
(cd packages/live_vod && dart test)
```
