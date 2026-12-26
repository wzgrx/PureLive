# `packages/live_player`

Flutter playback engine binding over vendored `media_kit` (`libmpv 0.42.0` / `FFmpeg 9.1`), session state machine, and video view.

## Responsibility

- Wrap `libmpv` behind `PlayerEngine` / `MpvEngine` and configure platform-appropriate decoder/buffer options (`mpv_options.dart`).
- Drive `PlaybackSession` (open, buffer, play, line/decoder fallback, lease renewal, seek, rewind budget, recovery, stop).
- Render video (`VideoView`), report frame-rate/hardware capabilities, and manage wake-lock hints.

## Dependency Rules

- **Allowed `live_*` deps**: `live_media`, `live_core`, `live_net` (plus Flutter + vendored `media_kit` / `media_kit_video`).
- **Forbidden**: Never depend on `live_ui`, `live_store`, `live_danmaku`, `live_record`, or `apps/pure_live`.

## Core Entrypoints

- `lib/live_player.dart` — public barrel export.
- `lib/src/session.dart` & `lib/src/session_recovery.dart` — `PlaybackSession` state machine and failover/renewal logic.
- `lib/src/engine.dart` & `lib/src/mpv_engine.dart` — player abstraction and `libmpv` implementation.
- `lib/src/mpv_options.dart` & `lib/src/engine_profile.dart` — hardware/software decode and buffer profiles.
- `lib/src/video_view.dart` — Flutter video widget binding (keep flat 2D; no 3D deformation or blur).
- `lib/src/frame_rate.dart` & `lib/src/playback_stats.dart` — refresh-rate hints and runtime metrics.

## Key Invariants

- Switching quality or play line MUST reuse the current player instance and guard stale events via `inputGeneration` + `SourceEventFence`.

## Test & Verification

```bash
(cd packages/live_player && flutter test)
```
