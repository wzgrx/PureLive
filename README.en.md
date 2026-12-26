<p align="center">
  <img src="docs/media/banner-en.jpg" alt="PureLive" width="100%">
</p>

<h1 align="center">PureLive</h1>

<p align="center">
  <a href="README.md">简体中文</a> · <b>English</b>
</p>

<p align="center">
  Open-source cross-platform live stream aggregator · 34 global &amp; Chinese platforms + IPTV + high-FPS danmaku + on-device offline &amp; cloud live translation + VPN/proxy subscription auto-routing<br>
  Android · Android TV · Windows · Linux · macOS · iOS · Ad-free · Zero telemetry · AGPL-3.0
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="Release" src="https://img.shields.io/github/v/release/wzgrx/PureLive?include_prereleases&label=Release&color=2563eb"></a>
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/wzgrx/PureLive/total?label=Downloads&color=2563eb"></a>
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/github/license/wzgrx/PureLive?label=License&color=475569"></a>
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases"><b>Downloads</b></a>
  &nbsp;·&nbsp; <a href="#real-device-demos">Demos</a>
  &nbsp;·&nbsp; <a href="#core-capabilities">Features</a>
  &nbsp;·&nbsp; <a href="#supported-platforms">34 Platforms</a>
  &nbsp;·&nbsp; <a href="#build-from-source">Build</a>
  &nbsp;·&nbsp; <a href="#open-collaboration--ai-friendly-maintenance">Contributing</a>
</p>

---

## Why PureLive v6.1

Built on Flutter `3.50.4`, Dart `3.14.4`, `libmpv`, and `FFmpeg 9.1`, PureLive separates its entire core into 14 independently tested workspace packages serving phones, tablets, desktops, and Android TV from a single clean architecture:

- **Real On-Device Offline + Cloud Live Translation (`packages/live_translate`)**: Download ~30 MB on-device neural language packs on Android (15–40 ms 100% offline inference, zero API key) plus open-source VAD/ASR model packs with SHA-256 verification and mirror support; pair with OpenCode Go (`DeepSeek 1214` / `deepseek-v4.1-flash-fast` non-thinking streaming, ~544 ms warm TTFT), OpenAI/Whisper (native AAC ADTS + PCM upload), DeepL, local `llama-server`, or LAN Companion. Includes an interactive in-app translation playground, read-only chat/SuperChat annotations, and atomic bilingual `.srt` exports.
- **VPN / Proxy Subscription Import & Auto-Best-Node Routing (`packages/live_proxy`)**: Parses `v2rayNG`/`v2rayN` (Base64, raw URIs, `sub://`, Xray JSON), `Clash`/`Mihomo` YAML, `sing-box` JSON, and SIP008 from URL or clipboard with tolerant handling of real-world airport links and automatic local-proxy fallback. Requires zero root and zero Android `VpnService` conflicts; auto-discovers `v2rayNG (:10808/:10809)`, `Clash/Mihomo (:7897/:7890 + :9097/:9090)`, and `sing-box (:2080)`, runs real per-node TCP/TLS or Clash API latency probing, supports one-tap node pinning/URI export, and applies 34-platform split routing.
- **120Hz Native Media Center Design (`packages/live_ui` Pillars)**: Non-dimming translucent `LiveFluidSheet`, single-shell `LiveSubTrayShell`, floating capsule navigation, top floating island with 4-second optimistic Undo, 3-level browse density, customizable room quick slots, OLED pure-black + Forced-Dark cinema guardrails, and live 120Hz frame-budget telemetry.
- **34-Platform Reliability Hardening**: Huya fast fallback danmaku rotation (`wss://cdnws.api.huya.com`) & dual-group registration, Douyu portrait quality pill overflow prevention, fresh signed URL refresh on manual retry / lease expiry, and overlap-free compact flying danmaku lanes.

---

## Real-Device Demos

> Captured directly on **Android 17 hardware (Redmi)** running the Release APK with zero overlay obstructions. Follow each MP4 link for full-framerate playback.

<table>
  <tr>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-browse-pillars.gif" width="260" alt="Browse and floating capsule navigation demo"><br>
      <b>Browse · Floating Capsule · 120Hz</b><br>
      <sub>Smooth Follows, Popular, and Categories transitions</sub><br>
      <a href="docs/media/demos/demo-browse-pillars.mp4">Watch full MP4</a>
    </td>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-room-fluid-sheet.gif" width="260" alt="Live room danmaku and translucent fluid sheet demo"><br>
      <b>Live Room · Danmaku · Translucent Trays</b><br>
      <sub>Huya live stream &amp; danmaku with non-dimming control sheets</sub><br>
      <a href="docs/media/demos/demo-room-fluid-sheet.mp4">Watch full MP4</a>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-proxy-subscriptions.gif" width="260" alt="VPN proxy subscription import and per-node probing demo"><br>
      <b>VPN / Proxy Subscriptions · Live Probing</b><br>
      <sub>v2ray/Clash import, per-node TCP/TLS latency, and split routing</sub><br>
      <a href="docs/media/demos/demo-proxy-subscriptions.mp4">Watch full MP4</a>
    </td>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-live-translate.gif" width="260" alt="Live translation studio and offline model manager demo"><br>
      <b>Live Translation · Offline Models · Playground</b><br>
      <sub>3-state bilingual preview, real offline packs, and instant test translation</sub><br>
      <a href="docs/media/demos/demo-live-translate.mp4">Watch full MP4</a>
    </td>
  </tr>
</table>

<details>
<summary><b>View Multi-Platform Screenshots (Phone / Douyin Portrait / Desktop / MultiView / Android TV)</b></summary>
<br>
<table>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-home.jpg" width="210" alt="Phone Home"><br><sub>Phone Follows</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-room.jpg" width="210" alt="Phone Room"><br><sub>Phone Live Room</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-douyin-fs.jpg" width="210" alt="Douyin Portrait Fullscreen"><br><sub>Douyin Portrait Cinema</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/desktop-room.jpg" width="260" alt="Desktop Room"><br><sub>Desktop Live Room</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/multiview-fs.jpg" width="260" alt="MultiView"><br><sub>MultiView Grid</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/tv-home.jpg" width="260" alt="Android TV Home"><br><sub>Android TV Interface</sub></td>
  </tr>
</table>
</details>

---

## Core Capabilities

| Area | Capabilities |
|---|---|
| **Playback Engine** | Adaptive `libmpv` HW/SW decoding, merged quality/line switcher without recreating player, PiP & background audio, monotonic replay seeking across PTS resets, automatic lease-expiry URL refresh |
| **Danmaku & Chat** | 28-platform live danmaku, per-frame collision-free top-down compact lanes, follower-pinning during long-press, native fan badges & emotes, regex/keyword/user filtering, SuperChats |
| **Live Translation** | **On-device offline neural translation** (~30 MB Android language packs, works offline) + **open-source VAD/ASR pack manager** (mirror + SHA-256 verification) + **Cloud BYOK** (OpenCode Go DeepSeek 1214 / OpenAI / Whisper AAC+PCM / DeepL / local `llama-server`) + **LAN Companion** + **in-app live test playground** |
| **VPN / Proxy Routing** | `v2rayNG`/`v2rayN`/`Clash`/`Mihomo`/`sing-box`/`SIP008`/`sub://`/Xray JSON import, automatic local-proxy fallback, real per-node TCP/TLS & Clash API probing, one-tap node URI copy & switching, 34-platform split routing |
| **Recording & Timeshift** | FFmpeg 9.1 segmented lossless recording, reconnect resume, scheduled/live-start recording, danmaku XML & atomic bilingual `.srt` export, disk session replay |
| **Cross-Device Sync** | Android Phone/Tablet/TV, Windows, Linux, macOS, iOS/iPadOS; WebDAV & LAN sync with strict 7-category bidirectional secret & model isolation |

---

## Supported Platforms

- **Chinese Platforms (18, Direct by Default)**: Bilibili, Douyu, Huya, Douyin, Kuaishou, NetEase CC, AcFun, MissEvan, Huajiao, Inke, YY, Kilakila, Xiaohongshu, Weibo, SixRoom, LOOK Live, Zhanqi, eGame.
- **International Platforms (16, Auto-Best Proxy Ready)**: YouTube, Twitch, Kick, CHZZK, SOOP, TikTok, TwitCasting, Niconico, SHOWROOM, 17LIVE, FC2 Live, LiveMe, Bigo Live, PandaLive, Picarto, Steam Broadcast.
- **IPTV & VOD**: Custom M3U/TXT playlists, automated EPG sync, 6-platform public video catalog, and Android TV Video/Music modes.

---

## Workspace Architecture

All core logic lives in pure-Dart / Flutter packages with strictly enforced top-down dependencies (`tools/gate/check_deps.py`) and a concise 30-line `README.md` navigation card per package:

```text
apps/pure_live/          Flutter app shell (mobile/desktop/TV UI, routes, native channels incl. Android ML Kit offline translate)
packages/
  live_ui/               Design system tokens, icons, 3-state themes, and 13 Design Pillars (`pillars/`)
  live_player/           libmpv playback session, signed-URL refresh retry, and subtitle bridge
  live_media/            Stream pipeline, local relay, and zero-extra-connection FLV/HLS audio taps
  live_translate/        Pure-Dart real-time caption/speech/chat core, OpenCode Go streaming, and offline pack manager
  live_proxy/            Pure-Dart subscription parsers (v2ray/Clash/sing-box/Xray), local discovery, and live node selector
  live_record/           FFmpeg segmented recording, reconnect resume, danmaku XML & atomic bilingual SRT export
  live_danmaku/          28-platform danmaku connectors (incl. Huya dual-endpoint rotation), decoders & filters
  live_iptv/             IPTV playlists & EPG sync
  live_cast/             DLNA discovery & control
  live_store/            Drift SQLite, encrypted SecretStore, and 7-category isolated backup
  live_core/             Unified contracts and 34 platform adapters
  live_net/              HTTP/HTTP2/WebSocket, proxy policies, and Brotli decoding
  live_vod/              Public VOD & TV music kernel
scripts/gate.sh          One-command quality gate (`--quick` / `--all` / `--member`)
docs/                    Streamlined English index (`architecture/`, `guides/`, `releases/`, `media/`)
```

---

## Build From Source

Pinned toolchain versions live in [`toolchain.env`](toolchain.env) (Flutter `3.50.4` · Dart `3.14.4` · Gradle `9.9.4` · AGP `9.5.3` · Kotlin `2.5.0` · JDK `27` · Android SDK `37.2`).

```bash
# 1. Fetch dependencies and prebuilt FFmpegKit bundle for your target OS
flutter pub get --enforce-lockfile
bash tools/ffmpeg_kit/fetch.sh android   # Windows: pwsh tools/ffmpeg_kit/fetch.ps1 windows

# 2. Run fast static quality gate
bash scripts/gate.sh --quick

# 3. Build Android ARM64 Release APK
cd apps/pure_live
flutter build apk --release --target-platform android-arm64
```

See [DEVELOPMENT.md](docs/guides/DEVELOPMENT.md) and [RELEASE_PROCESS.md](docs/guides/RELEASE_PROCESS.md) for Windows, Linux, macOS, and iOS packaging.

---

## Open Collaboration & AI-Friendly Maintenance

Feature requests, bug reports, platform adapters, UI/UX improvements, and translations are fully open to **all human developers and every AI assistant (DeepSeek, Qwen, Gemini, Codex, Claude, etc.) with zero model-tier gates**:

1. Submit reports or ideas via [Issues](https://github.com/wzgrx/PureLive/issues/new/choose) (5 structured templates).
2. Before editing with any AI assistant, read [`AGENTS.md`](AGENTS.md) → [`docs/guides/AI_MAINTENANCE_GUIDE.md`](docs/guides/AI_MAINTENANCE_GUIDE.md) → the target package's `README.md`, and verify with `bash scripts/gate.sh --all`.
3. Release notes live in [CHANGELOG.md](docs/releases/CHANGELOG.md) and [v6.1.0](docs/releases/6.1.0.md); report security issues privately via [SECURITY.md](SECURITY.md).

---

## License & Disclaimer

Licensed under [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE). Originated from [liuchuancong/pure_live](https://github.com/liuchuancong/pure_live) and independently maintained at [wzgrx/PureLive](https://github.com/wzgrx/PureLive) since v5.0.0. PureLive is strictly a local player/client that neither hosts nor relays streams; recordings, subtitles, and proxy configs remain on your own device.
