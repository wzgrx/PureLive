# `packages/live_media`

Pure-Dart playback core: stream planning, local HTTP loopback relays (`FLV` splicing & `HLS` proxying), fallback ordering, and error classification.

## Responsibility

- Convert `live_core` `PlayLine` / `InputRecipe` objects into engine-ready `EngineInput` plans.
- Run local `127.0.0.1` `LoopbackRelay` for FLV splicing/HEVC header rewriting (`FlvSplicer`) and cookie-aware HLS relaying/descrambling (`HlsRelay`, `HlsWindow`).
- Classify playback errors, order decoder/line fallbacks, and fence stale events (`SourceEventFence`).

## Dependency Rules

- **Allowed `live_*` deps**: `live_core`, `live_net`.
- **Forbidden**: ANY Flutter SDK or `media_kit` dependency; must remain engine-agnostic pure Dart so both `live_player` and `live_record` share it.

## Core Entrypoints

- `lib/live_media.dart` — public barrel export.
- `lib/src/source.dart` & `lib/src/input.dart` — stream source transaction and `EngineInput` definitions.
- `lib/src/inputs/recipes.dart` — transforms platform `InputRecipe` into direct or relayed playback inputs.
- `lib/src/relay/loopback_relay.dart` — local HTTP server routing FLV/HLS streams.
- `lib/src/relay/flv_splicer.dart` & `lib/src/relay/flv.dart` — continuous FLV tag splicer and timestamp normalizer.
- `lib/src/relay/hls_relay.dart` & `lib/src/relay/hls_window.dart` — HLS playlist/segment relay and sliding window.
- `lib/src/fallback.dart`, `lib/src/errors.dart`, `lib/src/fence.dart` — fallback policy, error taxonomy, and generation fencing.

## Key Invariants

- Future audio taps (for `live_translate`) MUST attach *after* `FlvSplicer` or subscribe non-destructively to `HlsWindow` — never open a second upstream connection.

## Test & Verification

```bash
(cd packages/live_media && dart test)
```
