# PureLive Release History

Detailed release notes for every version live in `docs/releases/`.

## 6.x Series

- **[6.1.3](6.1.3.md)** — Fix MultiView & single-room translated/bilingual flying danmaku vanishing mid-flight or clearing when opening the MultiView toolbar (#374: cached referentially-identical `Stream` getters, unified `TranslatedDanmakuRelay` + `!=` comparison, and `HardwareDecodeStatusSource` fast probe in `MultiviewCellTranslationBinding`); fix false-offline `ConnectivityResult.none` blocking LAN IPTV & live feeds inside virtualized Android containers such as HarmonyOS NEXT `卓易通` (#377: zero-traffic local unicast `NetworkInterface.list` fallback); add scoped, confirmed atomic batch-unfollow in Favorites multi-select overflow & Filter/Organize across Phone/Tablet/Desktop/TV with 15-locale parity (#375 `SCOPED_ACCEPT`); codify strict anti-sycophancy Issue/PR triage redlines in governance docs; upgrade `hive_ce` to `2.28.2` (91/91 tracked items at latest) and purge 34 obsolete 3.x `legacy_expected.*` scripts (-40,711 dead lines).
  - Verified across full 16-package `scripts/gate.sh --all`, Rust `purelive_tinyasr` (`36 + 2`), Python gate/QA matrix (`128 + 19`), Astra 6.3 `xhigh` `ALL_SHARDS_NO_BLOCKING_DEFECTS`, and Redmi ARM64 real-device in-place upgrade + `pm clear` cold start (canonical 5.8/5.9/6.0 cert). Physical Android TV & local Apple hardware remain [未实测].
- **[6.1.2](6.1.2.md)** — Complete local offline translation cold-start & runtime overhaul (#368: 5 GiB 6 GB-RAM threshold, lightweight `hwdec-current` probe, unified epoch & 1.5s/3s/6s fast recheck, capability-graded admission preserving CC & text translation, Android Hy-MT3 solo fallback without ML Kit packs including `auto -> en`, isolated playground cold-load vs inference timing, and distinct status strip states); anchor flying danmaku when toggling playback controls (#366); centered Forced-Dark numeric volume HUD on desktop wheel/keys/mute/boundaries without waking control bars (#367); hide desktop fullscreen mouse pointer with controls (PR #370, co-authored with `@yuddyxu`); upgrade `sqlite3` to `3.9.5` and purge legacy v3/v4 audit tools.
  - Verified on Redmi ARM64 (in-place upgrade with canonical 5.8/5.9/6.0 cert + `pm clear` cold install with SenseVoice + Hy-MT3 only, zero ML Kit packs), Windows x64 (`3200x1800` live room + centered Volume HUD, exit `0`), Linux x64 WSLg (Impeller launch & clean exit), full 16-package gate (`3,767` app tests + Rust + Python), and Astra 6.3 `xhigh` `ALL_SHARDS_NO_BLOCKING_DEFECTS`. Physical Android TV & Apple hardware remain [未实测].
- **[6.1.1](6.1.1.md)** — [Cat 1–4 translation](../architecture/TRANSLATION_ARCHITECTURE.md) adds Silero VAD v6.3, TinyLID v10, TinyASR v10 and Tencent Hy-MT3 1.8B Q4_K_M. Four independent caption zones, full mini-window translated danmaku + anti-collision live captions (in-app floating, Android overlay, system PiP, desktop mini), recording-relative bilingual `.srt` export and 16 device fixes.
  - Android retains the 5.8 / 5.9 / 6.0 release signature (#361). Redmi ARM64 passed 35-source checks, MultiView (#363) and a 30-minute soak. Android TV regressions passed (#362), with physical TV testing pending [未实测].
  - Windows and Linux x64 bundle sing-box, llama, TinyASR and FFmpeg AAC decoding. Windows host and WSLg runs both exited with code `0`. Windows also fixes the cold-start white window and adds a Level-1 room switcher (#365).
  - Apple builds pass GitHub Actions `macos-26` CI (#364) with universal `libpurelive_tinyasr.dylib` + `libpurelive_singbox.dylib` and strict codesign verification; local macOS, iOS and iPadOS hardware runs remain [未实测].
- **[6.1.0](6.1.0.md)** — Full live translation (`packages/live_translate` + OpenCode Go `DeepSeek 1214`), VPN/proxy subscription import & auto-best-node routing (`packages/live_proxy`), PureLive Design Pillars & 120Hz telemetry, 34-platform patrol & Huya/Douyu/framework hardening, all open GitHub issues (`#355`–`#360`, `#285`, `#323`, `#332`, PR `#346`) resolved, toolchain upgraded (Flutter `3.50.4` / Dart `3.14.4` / Gradle `9.9.4` / Kotlin `2.5.0` / JDK `27` / Android SDK `37.2`), streamlined AI-friendly docs & open contribution policy.
- **[6.0.0](6.0.0.md)** — Full cross-platform UI redesign (Wave 0-3), OLED pure-black & Forced-Dark cinema consistency, merged Quality/Line selector, 4-group x 12-entry Settings IA, Douyin portrait-FS fixes, and Android TV 720p/1080p suite.

## 5.x Series

- **[5.9.0](5.9.0.md)** — Core fixes, upstream PR integration, and platform/playback hardening.
- **[5.8.0](5.8.0.md)** — Room tools, batch presets, session replay, 6-platform public video catalog, and TV 4-pane MultiView.
- **[5.7.0](5.7.0.md)** – **[5.7.4](5.7.4.md)** — Dependency upgrades, RTP/Cookie recovery, auto channel switch, and backup/codec enhancements.
- **[5.5.0](5.5.0.md)** – **[5.6.6](5.6.6.md)** — Incremental platform, recording, IPTV, and multi-client releases.
- **[v5.0.0](v5.0.0.md)** – **[5.4.27](5.4.27.md)** — PureLive 5.x milestones (Windows/Linux/macOS/iOS expansion, multi-audio MultiView, recording kernel).

## 4.x Series

- **[v4.0.0](v4.0.0.md)** – **[v4.2.0](v4.2.0.md)** — Ground-up modular workspace rewrite from 3.x (`v3.2.11` baseline) onto pure-Dart packages and `libmpv`.
