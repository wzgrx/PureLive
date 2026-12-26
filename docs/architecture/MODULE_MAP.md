# PureLive Module & Entrypoint Map

Use this map to jump directly from a task or bug to the exact package and files in one step.

## 1. Repository Root

| Path | Role |
|---|---|
| `pubspec.yaml` / `pubspec.lock` | Workspace member list, shared lockfile, and sole location for `dependency_overrides` |
| `toolchain.env` | Single source of truth for Flutter, Dart, Gradle, AGP, Kotlin, JDK, Android SDK, mpv, and FFmpeg versions |
| `scripts/gate.sh` | Unified local quality gate (auto-locates Flutter `3.50.4` / Dart `3.14.4`) |
| `assets/version.json`, `assets/releases.json` | Update manifests read by installed apps — **modify only during release** |
| `fixtures/` | Redacted offline platform API & danmaku fixtures for deterministic tests |
| `third_party/` | Vendored forks (`media_kit`, `media_kit_video`, `flutter_webrtc`, `file_picker`, `share_plus`, `flutter_inappwebview_*`) |

## 2. Workspace Packages (`packages/`)

| Package | Runtime | Allowed `live_*` Deps | Key Entrypoints |
|---|---|---|---|
| `packages/live_net` | Pure Dart | *(none)* | `lib/live_net.dart`, `lib/src/live_http.dart`, `lib/src/io_http.dart`, `lib/src/http2_http.dart`, `lib/src/proxy.dart`, `lib/src/cookies.dart`, `lib/src/socket.dart`, `lib/testing.dart` |
| `packages/live_core` | Pure Dart | `live_net` | `lib/live_core.dart`, `lib/src/sites.dart` (`SiteIds`, `SiteRegistry`), `lib/src/live_site.dart`, `lib/src/live_room.dart`, `lib/src/live_message.dart`, `lib/src/play_line.dart`, `lib/src/sites/<platform>/` (34 platforms) |
| `packages/live_danmaku` | Pure Dart | `live_core`, `live_net` | `lib/live_danmaku.dart`, `lib/src/registry.dart`, `lib/src/connection.dart`, `lib/src/socket_connection.dart`, `lib/src/filters/message_filter.dart`, `lib/src/sites/<platform>/` |
| `packages/live_media` | Pure Dart | `live_core`, `live_net` | `lib/live_media.dart`, `lib/src/source.dart`, `lib/src/fallback.dart`, `lib/src/fence.dart`, `lib/src/relay/loopback_relay.dart`, `lib/src/relay/flv_splicer.dart`, `lib/src/relay/hls_relay.dart` |
| `packages/live_player` | Flutter | `live_media`, `live_core`, `live_net` | `lib/live_player.dart`, `lib/src/session.dart`, `lib/src/session_recovery.dart`, `lib/src/mpv_engine.dart`, `lib/src/mpv_options.dart`, `lib/src/video_view.dart`, `lib/src/frame_rate.dart` |
| `packages/live_record` | Pure Dart | `live_media`, `live_core`, `live_net` | `lib/live_record.dart`, `lib/src/recorder.dart`, `lib/src/scheduler.dart`, `lib/src/capture.dart`, `lib/src/ffmpeg.dart`, `lib/src/merge.dart`, `lib/src/segments.dart` |
| `packages/live_store` | Pure Dart | `live_core` | `lib/live_store.dart`, `lib/src/database.dart`, `lib/src/settings/settings.dart`, `lib/src/settings/settings_*.dart`, `lib/src/secrets.dart`, `lib/src/backup/backup_service.dart`, `lib/src/webdav.dart` |
| `packages/live_ui` | Flutter | *(none)* | `lib/live_ui.dart`, `lib/src/theme/live_theme.dart`, `lib/src/theme/live_colors.dart`, `lib/src/theme/text_styles.dart`, `lib/src/icons/app_icons.dart`, `lib/src/widgets/adaptive_panel.dart`, `lib/src/widgets/app_toast.dart`, `lib/src/widgets/live_room_card.dart` |
| `packages/live_iptv` | Pure Dart | `live_core`, `live_net` | `lib/live_iptv.dart`, `lib/src/iptv_site.dart`, `lib/src/library.dart`, `lib/src/importer.dart`, `lib/src/playlist/playlist_parser.dart`, `lib/src/guide/guide_parser.dart`, `lib/src/catchup.dart` |
| `packages/live_vod` | Pure Dart | `live_core`, `live_net` | `lib/live_vod.dart`, `lib/src/ugc_api.dart`, `lib/src/pgc_api.dart`, `lib/src/catalog/public_video.dart`, `lib/src/danmaku.dart`, `lib/src/music/music_api.dart`, `lib/src/music/queue.dart` |
| `packages/live_cast` | Pure Dart | *(none)* | `lib/live_cast.dart`, `lib/src/controller.dart`, `lib/src/discovery.dart`, `lib/src/ssdp.dart`, `lib/src/soap.dart`, `lib/src/renderer.dart` |
| `packages/live_translate` | Pure Dart | `live_core`, `live_net` | `lib/live_translate.dart`, `lib/src/contracts.dart`, `lib/src/subtitle_normalizer.dart`, `lib/src/timeline_mapper.dart`, `lib/src/providers/openai_translator.dart` (OpenCode Go DeepSeek 1214, streaming, LRU cache) |
| `packages/live_proxy` | Pure Dart | `live_core`, `live_net` | `lib/live_proxy.dart`, `lib/src/parsers/subscription_parser.dart`, `lib/src/drivers/proxy_core_driver.dart`, `lib/src/engine/live_node_selector.dart` (v2ray/Clash/sing-box subscription import & live auto-best-node routing) |

## 3. Application Shell (`apps/pure_live/lib/`)

| Directory | Responsibility | Primary Entry Files |
|---|---|---|
| `lib/app/` | Startup, DI (`AppServices`), platform wiring, network, recording, alerts, audio/VOD/music services | `app.dart`, `bootstrap.dart`, `services.dart`, `platforms.dart`, `network.dart`, `recording.dart`, `ui_mode.dart`, `page_toasts.dart` |
| `lib/app/desktop/` | Windows/Linux/macOS title bar, tray, close confirmation, mini window, macOS menu bar | `desktop_window.dart`, `title_bar.dart`, `tray.dart`, `mini_window.dart`, `mac_menu_bar.dart` |
| `lib/routes/` | App & TV route tables, route arguments, settings deep-link mapping | `app_router.dart`, `route_path.dart`, `settings_route_pages.dart`, `tv_router.dart` |
| `lib/platform/` | Native platform channels (Android/Windows/iOS/macOS/Linux): PiP, orientation, display mode, secrets, share, guest webviews | `platform_services.dart`, `device_controls.dart`, `overlay_window.dart`, `display_mode.dart`, `native_http.dart`, `secret_cipher.dart` |
| `lib/shared/` | Cross-feature widgets & helpers allowed to be imported by any feature | `app_prompts.dart`, `panels/room_panel.dart`, `panels/side_panel.dart`, `rooms/room_grid.dart`, `danmaku/`, `record/`, `backup/`, `settings/` |
| `lib/features/live_play/` | Single live room cinema, controls, gestures, danmaku, SuperChat, local interaction, mini window, replay, room switcher | `live_play_page.dart`, `logic/room_controller.dart`, `player/player_controls.dart`, `player/player_gestures.dart`, `buttons/room_menu_panel.dart`, `buttons/stream_menu.dart`, `danmaku/chat_panel.dart` |
| `lib/features/settings/` | 4-group x 12-entry settings IA, desktop dual-pane view, global search, editors | `settings_page.dart`, `settings_catalog.dart`, `settings_catalog_*.dart`, `settings_section_view.dart`, `settings_editors.dart` |
| `lib/features/home/` & discovery | Home shell, follows (`favorite/`), popular (`popular/`), areas (`areas/`, `area_rooms/`, `hot_areas/`), `search/`, `history/`, `tags/`, `toolbox/` | `<feature>/<feature>_page.dart` |
| `lib/features/multiview/` | Multi-pane live grid (`1+3`, `2x2`, focus/audio routing, fullscreen drawer) | `multiview_page.dart` |
| `lib/features/recorder/` & `record_settings/` | Recording center UI and recording preferences | `recorder_page.dart`, `record_settings_page.dart` |
| `lib/features/account/`, `auth/`, `backup/`, `web_dav/`, `iptv/`, `replay/`, `video_catalog/` | Platform accounts, in-app login, backup/sync, WebDAV, IPTV browser, public replays & video catalog | `<feature>/<feature>_page.dart` |
| `lib/tv/` | Dedicated Android TV shell, focus theme, 6-category TV settings, TV live room, VOD & music | `tv_app.dart`, `tv_theme.dart`, `tv_navigation.dart`, `tv/home/`, `tv/room/`, `tv/settings/` |
| `lib/i18n/` & `assets/translations/` | Localization loader and 15 locale JSON files (alphabetically sorted, 4-space indent) | `lib/i18n/i18n.dart`, `assets/translations/zh.json`, `assets/translations/en.json` |

## 4. Tooling & CI (`tools/` & `scripts/`)

| Path | Responsibility |
|---|---|
| `scripts/gate.sh` | Root one-command quality gate (auto-detects Flutter `3.50.4` / Dart `3.14.4`) |
| `tools/ci/check_repo_hygiene.py` | Docs link checker, package README enforcement, legacy doc/policy guard, new large-file warning |
| `tools/gate/check_deps.py` | Enforces `ALLOWED` dependency graph and `PURE_DART` boundary |
| `tools/gate/check_fixtures.py` | Prevents leaking real cookies, tokens, accounts, or private IPs in fixtures |
| `tools/gate/check_ui_structure.py` | Enforces feature isolation, `live_ui` tokens/icons, `logic/` material ban, and 5-role / `w400|w600` text rules |
| `tools/flutter_sdk/prepare.py` | Isolated Flutter SDK preparation & official semantics patch verification |
| `tools/ffmpeg_kit/fetch.sh` / `fetch.ps1` | Fetches cached self-built `FFmpegKit / FFmpeg 9.1` bundles into `.ffmpeg_kit/` |
| `tools/live_cli/` | Manual CLI probe/patrol tool against live platforms (never called by automated tests) |
| `tools/check_latest/` | Compares `toolchain.env` and dependencies against official stable releases |
| `tools/release/` | Linux/Windows packagers (`package_linux.sh`, `package_windows.ps1`), version & startup verifiers |
