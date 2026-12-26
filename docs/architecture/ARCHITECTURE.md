# PureLive Architecture

PureLive is a cross-platform live stream aggregator targeting Android (Phone, Tablet/Foldable, TV), Windows, Linux, macOS, and iOS/iPadOS. It is organized as a single Dart/Flutter `pub` workspace sharing one root `pubspec.lock` and a strict dependency DAG enforced by `tools/gate/check_deps.py`.

## 1. Layering & Package Dependency Graph

The workspace separates **pure-Dart domain/protocol packages** (testable via `dart test`, usable by `tools/live_cli`) from **Flutter-bound packages** (`live_ui`, `live_player`, `apps/pure_live`).

```mermaid
flowchart BT
    net["packages/live_net<br/>(Pure Dart: HTTP/WS/Proxy/Cookies)"]
    core["packages/live_core<br/>(Pure Dart: Models & 34 Live Platforms)"]
    ui["packages/live_ui<br/>(Flutter: Design Tokens, AppIcons, Widgets)"]
    cast["packages/live_cast<br/>(Pure Dart: DLNA SSDP/SOAP)"]

    danmaku["packages/live_danmaku<br/>(Pure Dart: Chat Protocols & Filters)"]
    media["packages/live_media<br/>(Pure Dart: LoopbackRelay, FlvSplicer, HlsRelay)"]
    iptv["packages/live_iptv<br/>(Pure Dart: M3U/TXT, EPG, Catch-up)"]
    vod["packages/live_vod<br/>(Pure Dart: VOD, Replays & TV Music)"]
    store["packages/live_store<br/>(Pure Dart: Settings, Secrets, SQLite, WebDAV)"]
    translate["packages/live_translate (Reserved)<br/>(Pure Dart: Subtitle/Speech/MT Core)"]

    player["packages/live_player<br/>(Flutter + libmpv: PlaybackSession & VideoView)"]
    record["packages/live_record<br/>(Pure Dart + FFmpegRunner: Capture & MP4 Join)"]

    app["apps/pure_live<br/>(Flutter App Shell: Mobile / Tablet / Desktop / TV)"]
    cli["tools/live_cli<br/>(Pure Dart CLI: Platform Probe & Patrol)"]

    core --> net
    danmaku --> core
    danmaku --> net
    media --> core
    media --> net
    iptv --> core
    iptv --> net
    vod --> core
    vod --> net
    store --> core
    translate -.-> core
    translate -.-> net

    player --> media
    player --> core
    player --> net
    record --> media
    record --> core
    record --> net

    app --> ui
    app --> player
    app --> record
    app --> danmaku
    app --> iptv
    app --> vod
    app --> store
    app --> cast
    app --> media
    app --> core
    app --> net
    cli --> core
    cli --> net
    cli --> danmaku
```

### Hard Dependency Rules (Enforced by `tools/gate/check_deps.py`)

1. **Pure-Dart boundary**: `live_net`, `live_core`, `live_danmaku`, `live_iptv`, `live_media`, `live_record`, `live_cast`, `live_store`, `live_vod`, `tools/live_cli`, `tools/check_latest` MUST NEVER depend on or import `flutter` or `flutter_test`.
2. **Design-system isolation**: `packages/live_ui` depends on Flutter ONLY and MUST NOT depend on any other `live_*` package. `apps/pure_live` maps domain models into small UI input structs.
3. **Feature isolation**: Inside `apps/pure_live/lib/features/<a>/`, a feature may only import another feature's top-level entry page (`<b>/<b>_page.dart`). Cross-feature code belongs in `apps/pure_live/lib/shared/` or `packages/live_ui`. Logic under `features/*/logic/` must not import `package:flutter/material.dart`.
4. **Workspace lockfile**: Dependency overrides may only live in root `pubspec.yaml`.

## 2. Core Data Flows

### 2.1 Live Playback & Danmaku Flow

1. **Discovery & Room Resolution**: `apps/pure_live` invokes a `LiveSite` adapter in `packages/live_core` (via `SiteRegistry` wired in `apps/pure_live/lib/app/platforms.dart`), using `live_net` (`SettingsProxyPolicy` + `StoreCookieVault`).
2. **Media Relay & Fallback**: `packages/live_media` turns `PlayLine` / `InputRecipe` into `EngineInput`. When stream splicing, HEVC tag rewriting, cookie injection, or HLS descrambling is required, `LoopbackRelay` (`FlvSplicer` / `HlsRelay`) serves `127.0.0.1` locally without breaking player sessions.
3. **Playback Engine**: `packages/live_player` wraps our self-maintained `third_party/media_kit` + `libmpv` (`0.42.0` / FFmpeg `9.1`) behind `PlaybackSession` with `inputGeneration` + `SourceEventFence` to eliminate cross-room stale events on room switches or quality changes.
4. **Chat & Filtering**: `packages/live_danmaku` opens a WebSocket/TCP session via `DanmakuRegistry`, decodes binary/protobuf/MessagePack frames off the UI path, passes through `MessageFilter` / `BlockList` / `NoticeThrottle`, and renders into `ChatList` and flying danmaku layers inside `features/live_play/danmaku/`.

### 2.2 Recording Flow

1. `packages/live_record` schedules tasks (`Recorder` / `RecordScheduler`), resolves stream lines through `live_media`'s `LoopbackRelay`, and runs FFmpeg capture through an injected `FfmpegRunner` backed by our self-built `FFmpegKit` (`FFmpeg 9.1`, cached in `.ffmpeg_kit/`).
2. Streams write clock-v1 segments and join atomically into finalized MP4 files. Playback, recording, and future real-time translation share a strict priority order: **Playback > Recording > Translation**.

### 2.3 Persistence, Secrets & Backup/Sync

- `packages/live_store` manages SQLite-backed follows, history, tags, block lists, and strongly-typed `Settings` (`packages/live_store/lib/src/settings/settings.dart`), plus encrypted `SecretStore` (platform cookies, WebDAV passwords).
- WebDAV / LAN sync / local backups run through `BackupService` (`packages/live_store/lib/src/backup/backup_service.dart`) with strict isolation of secrets, caches, and device-local artifacts.

### 2.4 Real-Time Translation Bypass (Phase 1+ Roadmap)

- Real-time subtitle & voice translation lives in pure-Dart `packages/live_translate` as a strictly non-blocking read-only bypass over subtitles (`media_kit` / `VodSubtitleCue`), chat streams (`LiveMessage`), and audio taps (`FlvSplicer` `AudioTagTap` / non-destructive HLS / `libmpv` native PCM tap). See [TRANSLATION_ARCHITECTURE.md](TRANSLATION_ARCHITECTURE.md).

## 3. Multi-Client Shell & Adaptive Layouts

`apps/pure_live/lib/app/app.dart` binds theme tokens, `LiveUiScope`, locale (`15` translation files under `apps/pure_live/assets/translations/`), and routes by `uiMode`:

| Client Form Factor | Entry Shell | Navigation & Chrome |
|---|---|---|
| Phone (Portrait / Landscape) | `routes/app_router.dart` | Compact top bar + bottom nav bar (optional liquid glass), half-sheet trays |
| Tablet / Foldable | `routes/app_router.dart` + `window_layout.dart` | Adaptive navigation rail + split cinema live room |
| Desktop (Windows / Linux / macOS) | `app/desktop/` + `routes/app_router.dart` | Custom desktop title bar / macOS menu bar, compact rail, dual-pane settings (`248px` + `820px`), multi-window & pin-on-top mini window |
| Android TV (720p / 1080p) | `tv/tv_app.dart` + `routes/tv_router.dart` | Forced-Dark cinema palette, 5% overscan safe margin, `#F1F3F9` focus rings, 6-category TV settings |

## 4. Core Entrypoint Table

| Concern | Primary Entrypoint |
|---|---|
| App bootstrap & DI container | `apps/pure_live/lib/main.dart`, `apps/pure_live/lib/app/bootstrap.dart`, `apps/pure_live/lib/app/services.dart` |
| Platform & proxy wiring | `apps/pure_live/lib/app/platforms.dart` |
| Routing (Mobile/Desktop & TV) | `apps/pure_live/lib/routes/app_router.dart`, `apps/pure_live/lib/routes/tv_router.dart` |
| Live room page & controller | `apps/pure_live/lib/features/live_play/live_play_page.dart`, `apps/pure_live/lib/features/live_play/logic/room_controller.dart` |
| Settings catalog (4 groups x 12 entries) | `apps/pure_live/lib/features/settings/settings_page.dart`, `apps/pure_live/lib/features/settings/settings_catalog.dart` |
| Design tokens, icons & shared widgets | `packages/live_ui/lib/live_ui.dart`, `packages/live_ui/lib/src/theme/live_theme.dart`, `packages/live_ui/lib/src/icons/app_icons.dart` |
| Platform models & adapters | `packages/live_core/lib/live_core.dart`, `packages/live_core/lib/src/sites.dart` |
| Playback engine & session | `packages/live_player/lib/src/session.dart`, `packages/live_player/lib/src/mpv_engine.dart` |
| Relay & FLV/HLS splicing | `packages/live_media/lib/src/relay/loopback_relay.dart`, `packages/live_media/lib/src/relay/flv_splicer.dart` |
| Typed settings & backup | `packages/live_store/lib/src/settings/settings.dart`, `packages/live_store/lib/src/backup/backup_service.dart` |
