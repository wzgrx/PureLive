# `packages/live_danmaku`

Pure-Dart live chat (danmaku) connection runtime, platform protocol decoders, and message filtering pipeline.

## Responsibility

- Provide `DanmakuConnection`, shared WebSocket/TCP lifecycle, heartbeat management, and `DanmakuRegistry`.
- Decode platform chat frames (JSON, Protobuf, MessagePack, custom binary) into `live_core` `LiveMessage` events.
- Filter spam, duplicates, regex/keyword block lists, similarity floods, and notice bursts off the UI thread.

## Dependency Rules

- **Allowed `live_*` deps**: `live_core`, `live_net`.
- **Forbidden**: ANY Flutter SDK dependency or import; never depend on `live_ui`, `live_player`, or `live_store`.

## Core Entrypoints

- `lib/live_danmaku.dart` — public barrel export.
- `lib/src/registry.dart` — `DanmakuRegistry` & `EmptyDanmakuConnection` (single source of platform chat support).
- `lib/src/connection.dart` & `lib/src/connection_base.dart` — connection interface, statuses, and lifecycle base.
- `lib/src/socket_connection.dart` & `lib/src/exact_websocket.dart` — shared WebSocket/socket transport loop.
- `lib/src/filters/message_filter.dart` & `lib/src/filters/block_list.dart` — filtering pipeline and block rules.
- `lib/src/codec/protobuf.dart` & `lib/src/codec/messagepack.dart` — lightweight binary decoders.
- `lib/src/sites/<platform>/` — per-platform chat protocol implementations.

## Key Invariants

- Never crash or leak sockets on malformed frames; emit clean error/reconnect events and honor `close()`.

## Test & Verification

```bash
(cd packages/live_danmaku && dart test)
```
