<p align="center">
  <img src="docs/media/banner-en.jpg" alt="Pure Live" width="100%">
</p>

<h1 align="center">Pure Live</h1>

<p align="center"><a href="README.md">简体中文</a> · <b>English</b></p>

<p align="center">
  34 global &amp; Chinese live-streaming platforms and IPTV in one open-source app.<br>
  High-FPS danmaku, on-device offline live translation, built-in proxy subscription routing, recording, multiview, mini window, and background play. No sign-up, no ads, AGPL-3.0.
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="Latest release" src="https://img.shields.io/github/v/release/wzgrx/PureLive?include_prereleases&label=release&color=2e6fe0"></a>
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/wzgrx/PureLive/total?label=downloads&color=2e6fe0"></a>
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/github/license/wzgrx/PureLive?label=license&color=555"></a>
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases/latest"><b>Download 6.1.4</b></a>
  &nbsp;·&nbsp; <a href="docs/releases/6.1.4.md">Release Notes</a>
  &nbsp;·&nbsp; <a href="#highlights">Highlights</a>
  &nbsp;·&nbsp; <a href="#screenshots--real-device-demos">Screenshots &amp; Demos</a>
  &nbsp;·&nbsp; <a href="#features">Features</a>
  &nbsp;·&nbsp; <a href="#supported-platforms">Platforms</a>
  &nbsp;·&nbsp; <a href="#download--install">Install</a>
  &nbsp;·&nbsp; <a href="#building-from-source">Build</a>
  &nbsp;·&nbsp; <a href="#roadmap">Roadmap</a>
</p>

---

## Maintenance Direction

- **Maintainers**: `wzgrx` (Repository Owner) · **Google Neon** (Architecture, Cross-Platform UI/UX & Real-Device QA) · **GPT 6.3 Astra** (Core Engineering, Concurrent Audit & Release Gate)

Bug reports, feature requests, and pull requests are welcome from both human contributors and any AI assistant with zero model-tier barriers. Playback reliability, multi-platform parity, and real-device soak testing remain top priorities; see [MAINTENANCE.md](MAINTENANCE.md) and [CONTRIBUTING.md](CONTRIBUTING.md).

Pure Live is a third-party cross-platform live-stream aggregator that brings Chinese platforms (Bilibili, Douyu, Huya, Douyin, Kuaishou, Xiaohongshu) together with international platforms (Twitch, YouTube, CHZZK, SOOP, Kick) and custom IPTV playlists in a single client.

- **4.0 – 5.x Ground-Up Rewrite**: Modular pure-Dart workspace packages, unified `libmpv` playback, FFmpeg recording, Drift SQLite storage, official sign-in for 8 platforms, 15 UI languages, stepless floating window, multiview, public replays, WebDAV, and LAN sync.
- **6.0 Native Media Center Redesign**: Full Wave 0–3 cross-platform UI redesign with 120Hz frame budgets, translucent non-dimming fluid sheets, floating capsule navigation, OLED pure-black + Forced-Dark cinema protection, merged quality/line switcher, and a streamlined 4-group × 12-entry Settings IA.
- **6.1.3 – 6.1.4 Translation Refinement, Saved Queue Management & Issue-First CI Governance** — Fixes MultiView translated flying danmaku resets (#374) and virtualized Android container false-offline checks (#377); adds atomic batch-remove & secondary-confirmed clear to Saved Room Rotation Lists across Phone/Tablet/Desktop/TV plus 1080p@2x TV batch picker & D-Pad focus fixes (#379); strips dynamic platform emotes (e.g. SOOP `/꿀잼/`) and UTS #51 Emoji clusters before MT so pure-emote chat skips translation with zero wasted requests (#380); translates substantive room notices and fullscreen/TV SuperChats via shared `sc-<messageId>` caching (#381); adds viewport-aware pure-source transcription mode that sleeps text MT engines (`Hy-MT3 1.8B` / cloud MT) plus an inline One-Click Pure Source preset (#382); enforces automated Issue-First PR governance in CI (`tools/ci/check_pr_governance.py`) and upgrades embedded `sing-box` to `v1.14.13` (91/91 tracked dependencies at latest). See the [changelog](docs/releases/CHANGELOG.md) and [6.1.4 release notes](docs/releases/6.1.4.md).

## Highlights

<table>
  <tr>
    <td width="33%" valign="top">
      <b>34 Platforms + IPTV</b><br>
      18 Chinese platforms, 16 international platforms, plus custom M3U/TXT IPTV playlists and EPG sync under one unified interface.
    </td>
    <td width="33%" valign="top">
      <b>On-Device Live Translation</b><br>
      Real-time streamer speech captions, native CC, and chat/SuperChat translation across On-Device Offline, Cloud BYOK, and LAN Companion modes with 4 independent display zones.
    </td>
    <td width="33%" valign="top">
      <b>Built-In Proxy &amp; Auto Routing</b><br>
      Import v2ray, Clash, or sing-box subscriptions via URL or clipboard; Android ARM64, Windows x64 and Linux x64 run an embedded sing-box core with per-region automatic best-node selection.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>120Hz Native Media Center</b><br>
      Tailored portrait, landscape fullscreen, 9:16 portrait cinema, and tablet split layouts with non-dimming translucent sheets and live in-room latency HUDs.
    </td>
    <td valign="top">
      <b>29+ Platforms High-FPS Danmaku</b><br>
      Per-frame collision-free compact lanes tuned for 60–144 Hz screens, with native emotes, fan badges, long-press pause, regex filters, and streaming slang glossaries.
    </td>
    <td valign="top">
      <b>Recording, Replays &amp; Bilingual SRT</b><br>
      FFmpeg 9.1 segmented lossless recording with reconnect resume, `.xml` danmaku capture, `00:00:00`-aligned `.bilingual.srt` export, and 5-platform public replays.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>MultiView, Mini Window &amp; Background</b><br>
      Up to 4 simultaneous streams (1×1 / 1×2 / 2×2 / 1+3) with per-cell quality/audio control, stepless floating window, system PiP, and background audio.
    </td>
    <td valign="top">
      <b>Local-First Privacy &amp; Isolation</b><br>
      No account required, zero ads or analytics; cookies, API keys, subscriptions, and offline weights stay encrypted locally and excluded from sync backups.
    </td>
    <td valign="top">
      <b>Seamless In-Place Upgrade</b><br>
      Android retains the canonical 5.8 / 5.9 / 6.0 signing certificate for direct in-place upgrades without uninstalling or losing follows, history, or recordings.
    </td>
  </tr>
</table>

## Screenshots & Real-Device Demos

<table>
  <tr>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-browse-pillars.gif" width="240" alt="Browse and floating capsule navigation"><br>
      <b>Browse · Floating Capsule · 120Hz</b><br>
      <sub>Follows, Popular, and Categories · <a href="docs/media/demos/demo-browse-pillars.mp4">Full MP4</a></sub>
    </td>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-room-fluid-sheet.gif" width="240" alt="Live room danmaku and fluid sheets"><br>
      <b>Live Room · Danmaku · Fluid Sheets</b><br>
      <sub>Non-dimming translucent control sheets · <a href="docs/media/demos/demo-room-fluid-sheet.mp4">Full MP4</a></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-proxy-subscriptions.gif" width="240" alt="Proxy subscription import and probing"><br>
      <b>VPN / Proxy Subscriptions · Live Probing</b><br>
      <sub>Import, latency probing, and split routing · <a href="docs/media/demos/demo-proxy-subscriptions.mp4">Full MP4</a></sub>
    </td>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-live-translate.gif" width="240" alt="Live translation studio and offline models"><br>
      <b>Live Translation · Offline Models · Playground</b><br>
      <sub>Pinned live preview, tiered models, and instant test · <a href="docs/media/demos/demo-live-translate.mp4">Full MP4</a></sub>
    </td>
  </tr>
</table>

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-translate-live.jpg" width="240" alt="Live bilingual captions and chat"><br><sub>Portrait Live Translation: Speech captions + bilingual chat + HUD</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-douyin-fs.jpg" width="240" alt="Douyin portrait fullscreen"><br><sub>9:16 Portrait Fullscreen Cinema</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-recorder-srt.jpg" width="240" alt="Recorder center with bilingual SRT"><br><sub>Recorder Center &amp; Bilingual `.srt` Export</sub></td>
  </tr>
  <tr>
    <td align="center" colspan="3"><img src="docs/media/screenshots/land-chzzk-translate.jpg" width="760" alt="Landscape CHZZK Korean to Chinese live translation"><br><sub>Landscape Split View &amp; Cross-Room Isolation: CHZZK KO → ZH Live Translation</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/desktop-room.jpg" width="240" alt="Desktop Room"><br><sub>Desktop Live Room</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/multiview-fs.jpg" width="240" alt="MultiView"><br><sub>4-Cell MultiView</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/tv-home.jpg" width="240" alt="Android TV"><br><sub>Android TV D-Pad Interface</sub></td>
  </tr>
</table>

## Features

- **Playback & Recovery**: `libmpv` HW/SW decoding, merged quality/line switching without recreating the player, signed-URL refresh on retry/lease expiry, portrait 9:16 cinema mode, audio-only, sleep timer, volume boost, and DLNA casting.
- **[Live Speech & Chat Translation (Cat 1–4)](docs/architecture/TRANSLATION_ARCHITECTURE.md)** supports separate source, translated or bilingual layouts for portrait speech, portrait chat/SuperChat, landscape danmaku and landscape speech. Customize captions with a pinned style preview and room glossaries.
  - **Speech detection and recognition** use bundled `Silero VAD v6.3` (MIT) and streaming `X-ASR 480ms` for Mandarin and English. `Paraformer` provides Mandarin fallback. `Peel Listen 1` (44/68 MB) supports English hotwords.
  - **Language routing** uses `TinyLID v10` (3.7 MB) to identify 78 languages and select a recognizer. `TinyASR v10` (Apache-2.0) offers 11 language packs of 30–38 MB each through the `purelive_tinyasr` Rust FFI bridge.
  - **Other recognizers** include `SenseVoice Small`, `Parakeet TDT 110M / 0.6B v3`, `Nemotron 0.6B EN` and `Dolphin Small CTC`. Optional `CT-Transformer` restores punctuation.
  - **On-device translation** runs `Tencent Hy-MT3 1.8B Q4_K_M` (Apache-2.0, 102 languages) through built-in `purelive_llama` on Android ARM64, Windows x64 and Linux x64. ModelScope offers direct downloads in China. Android supports fast previews with `ML Kit`. iOS, iPadOS and macOS support native Apple Translation.
  - **Desktop and cloud options** include `Hy-MT3 7B / 30B-A3B` via the built-in Desktop Companion host, local `llama-server` or Ollama. Cloud BYOK providers include OpenCode Go (`DeepSeek 1214`), OpenAI/Whisper and DeepL.
  - **LAN Companion** connects to a paired host over HTTPS with TLS fingerprint pinning.
- **Built-In Proxy & Smart Node Selection**: Standalone embedded `sing-box` mode on Android ARM64, Windows x64 and Linux x64 alongside system VPN / local relay discovery (`v2rayNG`, `Clash`/`Mihomo`, `sing-box`), tolerant multi-format subscription import, per-region routing buckets, and an in-room latency HUD sheet.
- **Danmaku, Recording & Replays**: 29+ platforms with collision-free high-FPS rendering, native emotes, fan badges, and regex filters; FFmpeg 9.1 segmented recording with reconnect recovery, `.xml` danmaku, and `00:00:00`-aligned `.bilingual.srt` export; 5-platform public replays with `0.25×–4×` speed and monotonic seek tracking.
- **MultiView, Mini Window, IPTV & TV**: Up to 4 simultaneous cells with single speech-lease arbitration, stepless floating window / Android overlay / system PiP / desktop mini with single-line translated danmaku & anti-collision live captions, M3U/TXT IPTV + EPG sync, unified Android TV APK with D-Pad navigation, and encrypted local/WebDAV/LAN sync with 7-category secret isolation.

## Supported Platforms

34 live-streaming platforms plus custom IPTV:

- **Chinese Platforms (18, Direct by Default)**: Bilibili, Douyu, Huya, Douyin, Kuaishou, YY, NetEase CC, AcFun, MissEvan, Inke, Kilakila, Xiaohongshu, Weibo Live, JD Live, Kugou Live, Baidu Live, SixRoom, LOOK Live.
- **International Platforms (16, Proxy-Routable)**: Twitch, SOOP, YouTube Live, TikTok LIVE, Kick, niconico, SHOWROOM, TwitCasting, CHZZK, PandaTV, Picarto, Bigo Live, LiveMe, FC2 Live, Steam Broadcasts, 17LIVE.
- **IPTV**: Custom M3U / TXT playlists with placeholder group cleanup and XML / GZ / JSON EPG sync.

## Download & Install

Download packages from [Releases](https://github.com/wzgrx/PureLive/releases):

| Platform | Requirements | Package |
|---|---|---|
| **Android Phone / Tablet / TV** | Android 8.0+ | `…-android-arm64-v8a-release.apk` (recommended, includes `sing-box`, TinyASR and the Hy-MT3 inference engine) or `armeabi-v7a` for older 32-bit devices |
| **Windows** | Windows 10 / 11 (x64) | `…-windows-x64-portable.zip` |
| **Linux** | x86_64, GTK 3, OpenGL, glibc ≥ 2.38 | `…-linux-x64.tar.gz` |
| **macOS** | macOS 12+ (Universal) | `…-macos-universal.dmg` (ad-hoc signed) |
| **iOS / iPadOS** | iOS / iPadOS 15+ | `…-ios-unsigned.ipa` (AltStore / SideStore) or `…-ios-trollstore.ipa` |

## Building From Source

Pinned versions live in [`toolchain.env`](toolchain.env) (Flutter `3.50.4`, Dart `3.14.4`, Gradle `9.9.4`, AGP `9.5.3`, Kotlin `2.5.0`, JDK `27`, Android SDK `37.2`).

```bash
git clone https://github.com/wzgrx/PureLive.git
cd PureLive
flutter pub get --enforce-lockfile
bash tools/ffmpeg_kit/fetch.sh android   # Windows: pwsh tools/ffmpeg_kit/fetch.ps1 windows
bash scripts/gate.sh --all
cd apps/pure_live && flutter build apk --release --split-per-abi --target-platform android-arm64
```

See [DEVELOPMENT.md](docs/guides/DEVELOPMENT.md), [RELEASE_PROCESS.md](docs/guides/RELEASE_PROCESS.md), [ARCHITECTURE.md](docs/architecture/ARCHITECTURE.md), and [AI_MAINTENANCE_GUIDE.md](docs/guides/AI_MAINTENANCE_GUIDE.md).

## Roadmap

| Client | 6.1.4 build and features | Verification |
|---|---|---|
| **Android phones** | Both `arm64-v8a` and `armeabi-v7a` retain the canonical 5.8 / 5.9 / 6.0 release signature (#361) and bundle 16 KB ELF-aligned `libpurelive_tinyasr.so`; ARM64 adds `libpurelive_singbox.so` and `libpurelive_llama.so`. Includes full #368 offline translation overhaul, #366 danmaku invariance, and #367 centered volume HUD. | Redmi ARM64 passed in-place upgrade and `pm clear` cold install with SenseVoice + Hy-MT3 only (zero ML Kit packs): JP->ZH 1534 ms (+0.6 s cold load), live room directly enters `Running` with 75 ms speech captions, 0 bogus unconfigured badges, and 0 fatal logcat errors. |
| **Android tablets and foldables** | Shared Android APK | Wide-screen widget tests passed. Extended device testing is pending. |
| **Android TV** | Unified APK with D-Pad focus, layout and update mirror fixes (#362) | Automated regression tests passed. Physical TV testing is pending [未实测]. |
| **Windows x64** | Built-in `purelive_singbox.dll`, `purelive_llama.dll`, `purelive_tinyasr.dll`, and FFmpeg AAC decoding; fixes #366 danmaku anchor, #367 centered numeric volume HUD, and PR #370 fullscreen cursor hide. | Windows host Release build verified (`3200x1800` live room + centered `85%` volume HUD screenshot) with clean exit code `0`. |
| **Linux x64** | Built-in `libpurelive_singbox.so`, `libpurelive_llama.so`, `libpurelive_tinyasr.so`, and FFmpeg AAC decoding; includes #366 / #367 / #370 and `sqlite3 3.9.5`. | WSLg Release run verified (Impeller OpenGLES, `firstFrame=507ms`, clean exit). |
| **macOS / iOS / iPadOS** | GitHub Actions `macos-26` (#364) builds iOS/iPadOS IPAs and a universal macOS app with ad-hoc signed `libpurelive_tinyasr.dylib` and `libpurelive_singbox.dylib`. | `macos-26` CI build & strict codesign verification passed; local Apple hardware runs remain [未实测]. |

## License & Disclaimer

Licensed under [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE). Originated from [liuchuancong/pure_live](https://github.com/liuchuancong/pure_live) and independently maintained at [wzgrx/PureLive](https://github.com/wzgrx/PureLive) since v5.0.0. Pure Live is a local player client only; it does not host or relay streams, and all recordings, captions, and proxy configs remain on your device.
