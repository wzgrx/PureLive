# `packages/live_record`

Pure-Dart live stream recording engine: task scheduling, `live_media` relay input, FFmpeg segment capture, MP4 join, and optional chat capture.

## Responsibility

- Manage record tasks, auto-record live checks, retry/backoff, lease renewal, and persistent task recovery.
- Capture live streams via `live_media`'s `LoopbackRelay` into clock-v1 segments through an injected `FfmpegRunner` (`FFmpeg 9.1`), then join atomically into finalized MP4 files.
- Provide segment naming, storage checks, metrics, and optional danmaku log capture (`chat.dart`).

## Dependency Rules

- **Allowed `live_*` deps**: `live_media`, `live_core`, `live_net`.
- **Forbidden**: ANY Flutter SDK dependency, direct `FFmpegKit` plugin import (must stay behind `FfmpegRunner`), or dependency on `live_player` / `live_ui`.

## Core Entrypoints

- `lib/live_record.dart` — public barrel export.
- `lib/src/recorder.dart` & `lib/src/scheduler.dart` — task coordinator and auto-record scheduler.
- `lib/src/capture.dart` & `lib/src/ffmpeg.dart` — `FfmpegRunner` abstraction and segment capture loop.
- `lib/src/merge.dart` & `lib/src/segments.dart` — clock-v1 segment tracking and MP4 finalization.
- `lib/src/resolver.dart` & `lib/src/input.dart` — stream quality selection and relay input setup.
- `lib/src/task.dart`, `lib/src/policy.dart`, `lib/src/storage.dart` — task models, retry rules, and file storage checks.

## Key Invariants

- Recording holds priority over auxiliary tasks (Playback > Recording > Translation); subtitle/translation errors must never cause recording failures.

## Test & Verification

```bash
(cd packages/live_record && dart test)
```
