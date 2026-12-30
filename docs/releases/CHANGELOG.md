# PureLive Release History

Detailed release notes for every version live in `docs/releases/`.

## 6.x Series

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
