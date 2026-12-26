<p align="center">
  <img src="docs/media/banner-en.jpg" alt="Pure Live" width="100%">
</p>

<h1 align="center">Pure Live</h1>

<p align="center"><a href="README.md">简体中文</a> · <b>English</b></p>

<p align="center">
  34 live-streaming platforms and IPTV in one cross-platform native player.<br>
  High-refresh danmaku, real-time subtitle &amp; speech translation, FFmpeg recording, multiview, floating windows, and background playback for Android, Android TV, Windows, Linux, macOS, and iOS.<br>
  Free, open source, zero ads, no account required, zero telemetry.
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="Latest release" src="https://img.shields.io/github/v/release/wzgrx/PureLive?include_prereleases&label=release&color=2e6fe0"></a>
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/wzgrx/PureLive/total?label=downloads&color=2e6fe0"></a>
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/github/license/wzgrx/PureLive?label=license&color=555"></a>
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases"><b>Download Latest Release</b></a>
  &nbsp;·&nbsp; <a href="docs/releases/6.1.0.md">v6.1.0 Release Notes</a>
  &nbsp;·&nbsp; <a href="#live-demos-and-video-walkthroughs">Live Demos</a>
  &nbsp;·&nbsp; <a href="#features">Features</a>
  &nbsp;·&nbsp; <a href="#supported-platforms">Platforms</a>
  &nbsp;·&nbsp; <a href="#ai-friendly-maintenance-and-building-from-source">Build &amp; AI Guide</a>
</p>

---

## Open Contribution Policy (Fully Reopened in v6.1)

PureLive has **reopened Feature Requests and UI/UX proposals** and welcomes both human contributors and AI coding assistants of every tier (**DeepSeek, Qwen, Gemini, Codex, Claude, and more — no model-tier restriction**):

- **Issues & Feature Requests**: Visit [Issues](https://github.com/wzgrx/PureLive/issues/new/choose) and choose from 5 structured forms ([Bug Report](https://github.com/wzgrx/PureLive/issues/new?template=1-bug.yml), [Feature Request](https://github.com/wzgrx/PureLive/issues/new?template=2-feature.yml), [Platform Broken](https://github.com/wzgrx/PureLive/issues/new?template=3-platform.yml), [UI/UX Proposal](https://github.com/wzgrx/PureLive/issues/new?template=4-ui-ux.yml), [Translation & Localization](https://github.com/wzgrx/PureLive/issues/new?template=5-translation.yml)).
- **Built for Fast Onboarding & Lightweight AI Maintenance**: Clean ASCII documentation hierarchy under `docs/`, concise per-package AI navigation cards (`README.md`), 4 copy-paste implementation recipes (add platform, add setting, add room tray, add translation provider), and a single-command automated verification gate (`bash scripts/gate.sh --all`).
- See [AGENTS.md](AGENTS.md), [AI Maintenance Guide](docs/guides/AI_MAINTENANCE_GUIDE.md), [CONTRIBUTING.md](CONTRIBUTING.md), and [MAINTENANCE.md](MAINTENANCE.md).

---

## What's New in v6.1.0

1. **Real-Time Subtitle & Speech Translation (`packages/live_translate`)**
   - **Zero-Bloat Standard Build**: Strictly 0 ONNX / 0 bundled offline models; supports OpenAI-compatible endpoints (DeepSeek, Qwen, OpenAI, Gemini, local `llama-server`, Ollama), DeepL, LAN/desktop `Companion` relay, and an optional offline `PureLive AI` extension boundary.
   - **Four-Domain Timeline Alignment**: Synchronizes source stream PTS, mpv playback clock, replay position, and local monotonic clock with lightweight VAD and silence hallucination gating; renders bilingual room captions, read-only chat/SuperChat annotations, and atomic bilingual `.srt` exports alongside recordings.
   - **Encrypted & Isolated Backups**: Translation secrets stay in OS secure storage with 7-category WebDAV/LAN bidirectional isolation.
2. **PureLive Design Pillars & 120Hz Polish (`packages/live_ui` Pillars)**
   - **Non-Dimming Translucent Fluid Sheets**: Room menu and danmaku settings adopt translucent `<= 60%` scrim `LiveFluidSheet` + single-shell `LiveSubTrayShell` so the live video remains clearly visible while adjusting controls.
   - **Floating Island & 4s Optimistic Undo**: High-frequency mutations (unfollow, remove filter rule) apply immediately with a top floating island offering one-tap Undo for 4 seconds.
   - **3-Level Browse Density + Customizable Room Quick Slots + 120Hz Frame Telemetry**: Switch between Gallery / Balanced / Compact Table grids, configure 4–5 room quick slots, and inspect live 120Hz `FrameTiming` budgets inside Advanced Diagnostics.
3. **All Reported Issues Resolved (`#355`–`#360`, `#285`, `#323`, `#332` & PR `#346`)**
   - Eliminated post-stall danmaku overlap, landed top-down compact lane filling, and added follower-pinning during long-press; isolated custom wallpaper repaints and removed page-transition cutouts; fixed double Back triggers on Android TV, unified TV settings typography, added per-visit Kuaishou PK software-decode toggle and emote Unicode fallback; replaced Windows tray icon with high-fill crisp assets; stabilized replay seeking across PTS resets; decoupled background auto-refresh from manual refresh and reactive room-switch follow sync.
4. **VPN/Proxy Subscription Import & Auto-Best-Node Routing (`packages/live_proxy`)**
   - Parses v2rayN/v2rayNG, Clash/Mihomo YAML, sing-box JSON, and SIP008 subscriptions; auto-discovers local proxy clients and switches nodes via Clash API with 34-platform split routing, sticky hysteresis, atomic failover, and an in-room node switcher — zero Android `VpnService` required.
5. **34-Platform Patrol, Huya Danmaku & Core Framework Hardening**
   - Added OpenCode Go (`DeepSeek 1214` / `deepseek-v4.1-flash-fast`) non-thinking streaming preset (~544 ms warm TTFT); hardened Huya danmaku with fast `wss://cdnws.api.huya.com` rotation & dual-group registration; fixed Douyu portrait quality pill overflow; hardened `PlaybackSession.retry(refreshFirst: true)` and atomic `LiveNodeSelector` failover.
6. **Full Latest Toolchain Upgrade**
   - Upgraded to **Flutter `3.50.4` / Dart `3.14.4` / Gradle `9.9.4` / AGP `9.5.3` / Kotlin `2.5.0` / JDK `27` / Android SDK `37.2`** and 58 workspace dependencies while removing legacy directories and obsolete scripts.

---

## Live Demos and Video Walkthroughs

> Recorded directly on real **Android 17 hardware (Redmi)** running the `v6.1.0+6100` Release APK. Follow each MP4 link for full-framerate playback.

<table>
  <tr>
    <td align="center" width="33%" valign="top">
      <img src="docs/media/demos/demo-browse-pillars.gif" width="230" alt="Browse density and floating island demo"><br>
      <b>Browse Density · Island · 120Hz</b><br>
      <sub>Gallery/Balanced/Compact grids, navigation, and motion pillars</sub><br>
      <a href="docs/media/demos/demo-browse-pillars.mp4">Watch full MP4 video</a>
    </td>
    <td align="center" width="33%" valign="top">
      <img src="docs/media/demos/demo-room-fluid-sheet.gif" width="230" alt="Live room fluid sheet and quick slots demo"><br>
      <b>Non-Dimming Fluid Sheet · Quick Slots</b><br>
      <sub>Translucent room/danmaku trays and merged quality/line pill</sub><br>
      <a href="docs/media/demos/demo-room-fluid-sheet.mp4">Watch full MP4 video</a>
    </td>
    <td align="center" width="33%" valign="top">
      <img src="docs/media/demos/demo-live-translate.gif" width="230" alt="Live translation studio and caption demo"><br>
      <b>Real-Time Captions &amp; Translation</b><br>
      <sub>3-state bilingual preview, DeepSeek/OpenAI/Companion config &amp; isolation</sub><br>
      <a href="docs/media/demos/demo-live-translate.mp4">Watch full MP4 video</a>
    </td>
  </tr>
</table>

---

## Highlights

<table>
  <tr>
    <td width="33%" valign="top">
      <b>34 Platforms + IPTV</b><br>
      18 Chinese platforms, 16 international platforms, plus custom IPTV playlists and EPG schedules in one unified app.
    </td>
    <td width="33%" valign="top">
      <b>Real-Time Live Translation</b><br>
      Zero-ONNX core supporting DeepSeek, OpenAI, DeepL, local LLMs, Companion relay, and atomic bilingual `.srt` export.
    </td>
    <td width="33%" valign="top">
      <b>Forced-Dark Theater &amp; Pillars</b><br>
      100% Forced-Dark fullscreen overlays, translucent non-dimming fluid sheets, floating-island Undo, and 120Hz telemetry.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>Danmaku on 28 Platforms</b><br>
      Time-based velocity across 60–144Hz displays, top-down compact lanes, stall-safe anti-overlap, emotes, SuperChat history, and 3-tab filters.
    </td>
    <td valign="top">
      <b>Reliable Recording</b><br>
      One-tap or auto-record on live start, segmented FFmpeg capture merged to MP4 with `.xml` danmaku and bilingual `.srt` subtitles.
    </td>
    <td valign="top">
      <b>Multiview, Mini &amp; PiP Windows</b><br>
      Grid &amp; anti-aliased circular overlay multiview, cross-app floating windows, 1px-rimmed desktop mini window, native PiP, and audio-only mode.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>4×12 Settings &amp; 100% Search</b><br>
      12 direct top-level entries across 4 groups, 260+ searchable settings, built-in platform accounts, 7-category WebDAV sync, and 3×3 LAN remote.
    </td>
    <td valign="top">
      <b>Android TV 10-Foot Experience</b><br>
      Live, Video, Music, and Wallpaper modes with 5% overscan protection, `#F1F3F9` focus rings, unified TV typography, and crisp Back navigation.
    </td>
    <td valign="top">
      <b>AI-Ready &amp; Privacy-First</b><br>
      Pure Dart core packages, per-package AI navigation cards, OS keystore secrets, zero telemetry, and seamless upgrades from 3.x / 4.x / 5.x / 6.0.
    </td>
  </tr>
</table>

---

## Screenshots

> Captures across real Android hardware, Desktop Wide Theater, Forced-Dark Multiview, and 10-foot Android TV.

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-home.jpg" width="230" alt="Home"><br><sub>Home Favorites &amp; frosted nav</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-room.jpg" width="230" alt="Portrait Room"><br><sub>Portrait Room: merged quality pill &amp; 2-tab chat</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-douyin-fs.jpg" width="230" alt="Douyin Portrait-FS"><br><sub>Portrait-FS: top-right PiP &amp; pinned display mode</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-settings.jpg" width="230" alt="4x12 Settings"><br><sub>4-Group × 12-Entry Settings + Search</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-popular.jpg" width="230" alt="Popular"><br><sub>Popular 2-col grid</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-search.jpg" width="230" alt="Search"><br><sub>2-Layer Global Search</sub></td>
  </tr>
</table>

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/media/screenshots/desktop-room.jpg" width="420" alt="Desktop Room"><br><sub>Desktop Wide Theater (42px bar &amp; 360px chat)</sub></td>
    <td align="center" width="50%"><img src="docs/media/screenshots/desktop-settings.jpg" width="420" alt="Desktop Settings"><br><sub>Desktop Settings (248px 4×12 rail + 820px track)</sub></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/media/screenshots/multiview-fs.jpg" width="420" alt="Multiview"><br><sub>Forced-Dark Multiview Fullscreen</sub></td>
    <td align="center" width="50%"><img src="docs/media/screenshots/tv-home.jpg" width="420" alt="Android TV"><br><sub>Android TV 1080p (5% overscan &amp; #F1F3F9 ring)</sub></td>
  </tr>
  <tr>
    <td align="center" colspan="2"><img src="docs/media/screenshots/tv-settings.jpg" width="560" alt="Android TV Settings"><br><sub>Android TV 6-category Forced-Dark settings with unified 10-foot typography</sub></td>
  </tr>
</table>

---

## Features

- **Watching, Room Controls & Replays**: 5 responsive layouts (Portrait, Portrait-FS, Landscape Split, True Landscape-FS, Desktop/iPad Wide), 100% Forced-Dark translucent fluid sheets, customizable 4–5 quick slots, merged Quality/Line pill (optional Desktop split toggle), monotonic replay seek across PTS resets, automatic reconnection, audio-only, sleep timer, per-room gain, DLNA casting, and keyboard shortcuts.
- **Real-Time Subtitle & Speech Translation**: Native stream subtitle tap plus zero-copy FLV/HLS audio tap, lightweight VAD + silence hallucination guard, OpenAI-compatible (DeepSeek / Qwen / OpenAI / Gemini / `llama-server` / Ollama), DeepL, Companion relay, `PureLive AI` offline boundary, chat/SuperChat read-only annotations, and atomic bilingual `.srt` recording exports.
- **Danmaku & Local Interaction**: 28 danmaku platforms, 11 SuperChat platforms, top-down compact lanes, stall-safe anti-overlap, long-press follower pause, emote rendering with Unicode fallback, and 3-tab Appearance / Filter & Starred / Advanced drawer.
- **Recording, Multiview, Mini Windows & IPTV**: Segmented FFmpeg MP4 + `.xml` + `.srt` recording, grid & circular-overlay multiview, 3-tier mobile floating windows, 1px-rimmed desktop mini window, crisp full-bleed Windows tray icons, native PiP, and multi-playlist IPTV with EPG & catchup.
- **Settings, Accounts, Sync & TV**: 4-Group × 12-Entry Settings with 100% search coverage, 3-level browse density, official platform sign-in / encrypted Cookie storage, 7-category isolated WebDAV/LAN sync, 3×3 LAN playback remote, and full 10-foot Android TV suite.

---

## Supported platforms

**34 live-streaming platforms** plus **IPTV**. The "Search" column says what search can find:

- **Incl. offline**: live and offline rooms; **Live only**: only rooms that are live;
- **Streamers**: can also search by streamer; **By room ID**, **By channel**: no keyword search, only a room ID or channel name; **Filter recommendations**: keyword filter over the platform's recommendations.

### Chinese platforms (18)

| Platform | Play | Danmaku | Search | Categories | Sign-in |
|---|:---:|:---:|---|:---:|---|
| Bilibili 哔哩哔哩 | ✓ | ✓ | Incl. offline, streamers | ✓ | QR code, web, cookie |
| Douyu 斗鱼 | ✓ | ✓ | Incl. offline, streamers | ✓ | Official, cookie (auto-renewed) |
| Huya 虎牙 | ✓ | ✓ | Live only, streamers | ✓ | Official, cookie |
| Douyin 抖音 | ✓ | ✓ | Live only | ✓ | Official, cookie |
| Kuaishou 快手 | ✓ | ✓ | Incl. offline, streamers | ✓ | Official, cookie |
| YY | ✓ | ✓ | Live only, streamers | ✓ | Official, cookie |
| NetEase CC 网易CC | ✓ | — | Incl. offline, streamers | ✓ | Official, cookie |
| AcFun Live | ✓ | ✓ | Incl. offline, streamers | ✓ | — |
| Missevan 猫耳 FM | ✓ | ✓ | Incl. offline | ✓ | — |
| Inke 映客 | ✓ | — | Filter recommendations | ✓ | — |
| KilaKila 克拉克拉 | ✓ | ✓ | Incl. offline | ✓ | — |
| Xiaohongshu 小红书 | ✓ | — | By room ID | — | — |
| Weibo Live 微博直播 | ✓ | — | By room ID | ✓ | — |
| JD Live 京东直播 | ✓ | ✓ | Incl. offline | ✓ | — |
| Kugou Live 酷狗直播 | ✓ | ✓ | Incl. offline | ✓ | — |
| Baidu Live 百度直播 | ✓ | ✓ | By room ID | ✓ | — |
| 6.cn 六间房直播 | ✓ | ✓ | Incl. offline | ✓ | — |
| LOOK Live LOOK 直播 | ✓ | ✓ | By room ID | ✓ | — |

### International platforms (16)

Accessing international platforms from mainland China usually needs a proxy, which can be set in Settings → General & Network → Custom network proxy.

| Platform | Play | Danmaku | Search | Categories | Sign-in |
|---|:---:|:---:|---|:---:|---|
| Twitch | ✓ | ✓ | Incl. offline | ✓ | Official, cookie |
| SOOP | ✓ | ✓ | Live only | ✓ | Official, cookie |
| YouTube Live | ✓ | ✓ | Live only | — | — |
| TikTok LIVE | ✓ | — | By channel | — | — |
| Kick | ✓ | ✓ | Incl. offline | ✓ | — |
| niconico | ✓ | ✓ | Live only | ✓ | — |
| SHOWROOM | ✓ | ✓ | Live only | ✓ | — |
| TwitCasting | ✓ | ✓ | Live only | ✓ | — |
| CHZZK | ✓ | ✓ | Incl. offline | ✓ | — |
| PandaTV | ✓ | ✓ | Incl. offline | ✓ | — |
| Picarto | ✓ | ✓ | Incl. offline | ✓ | — |
| Bigo Live | ✓ | ✓ | Filter recommendations | ✓ | — |
| LiveMe | ✓ | — | Incl. offline | — | — |
| FC2 Live | ✓ | ✓ | Incl. offline | ✓ | — |
| Steam Broadcasts | ✓ | ✓ | Incl. offline | ✓ | — |
| 17LIVE | ✓ | ✓ | Live only | ✓ | — |

### IPTV

| Source | Play | Danmaku | Search | Categories | Sign-in |
|---|:---:|:---:|---|:---:|---|
| IPTV | ✓ | — | Local channels | Playlist groups | — |

Platforms without danmaku either have no public chat API or require sign-in or signatures; Xiaohongshu and Weibo Live can only follow a single broadcast, not a streamer. Platform APIs change often; if something stops working, please report it via the [Platform Broken template](https://github.com/wzgrx/PureLive/issues/new?template=3-platform.yml).

---

## Download and install

Download packages from [Releases](https://github.com/wzgrx/PureLive/releases) (all releases include `SHA256SUMS.txt`):

| Platform | Requirement | Package |
|---|---|---|
| **Android Phone / Tablet** | Android 8.0+ | `…-android-arm64-v8a-release.apk` (recommended), `armeabi-v7a`, `x86_64`, or `universal` |
| **Android TV / Box** | Android 8.0+ | Same APK (auto-enters TV UI; also switchable in Settings → Appearance → UI Mode) |
| **Windows** | Windows 10 / 11 (64-bit) | `…-windows-x64-setup.exe` or `…-windows-x64-portable.zip` |
| **Linux** | x86_64, GTK 3, OpenGL, glibc >= 2.38 | `…-linux-x64.tar.gz` (extract and run `pure_live`) |
| **macOS** | macOS 12+ (Intel & Apple Silicon) | `…-macos-universal.dmg` (unsigned Apple CI build) |
| **iPhone / iPad** | iOS / iPadOS 15+ | `…-ios-unsigned.ipa` or `…-ios-trollstore.ipa` |

> **In-place upgrade**: Install directly over 3.x / 4.x / 5.x / 6.0 without uninstalling to preserve all follows, settings, cookies, recording tasks, and IPTV sources. Creating a local backup under `Settings → Backup & Sync` beforehand is recommended.

---

## AI-Friendly Maintenance and Building from Source

### Toolchain (Single Source of Truth: [`toolchain.env`](toolchain.env))

| Component | Version |
|---|---|
| Flutter / Dart | **3.50.4** / **3.14.4** |
| Gradle / AGP / Kotlin | **9.9.4** / **9.5.3** / **2.5.0** |
| JDK / Android SDK / NDK / CMake | **27** (`27.0.1.1+4`) / **37.2** / **30.0.16248370** / **4.1.2** |
| Desktop Toolchains | Linux Clang 23.1.6 / Windows VS 18.12.1 + Inno Setup 7.1.1 / Apple Xcode 27.2 |
| Media Stack | `libmpv 0.42.0` + `FFmpeg 9.1` |

```bash
git clone https://github.com/wzgrx/PureLive.git
cd PureLive

# 1. Prepare Flutter 3.50.4, JDK 27, and Android SDK matching toolchain.env
export FLUTTER_ROOT="$HOME/tools/flutter-sdk/3.50.4"
export JAVA_HOME="$HOME/tools/jdk-27"
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$FLUTTER_ROOT/bin:$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
python3 tools/flutter_sdk/prepare.py --apply --bootstrap-tests --sdk "$FLUTTER_ROOT"

# 2. Fetch FFmpeg native recording bundles (cached under ~/.cache/pure_live/ffmpeg_kit)
bash tools/ffmpeg_kit/fetch.sh android

# 3. Resolve workspace dependencies and run the full verification gate
flutter pub get
bash scripts/gate.sh --all

# 4. Build Android ARM64 release APK
cd apps/pure_live
flutter build apk --release --target-platform android-arm64
```

- **Windows packaging**: `pwsh tools/release/package_windows.ps1`
- **Linux packaging**: `bash tools/release/package_linux.sh`
- **Guides**: See [DEVELOPMENT.md](docs/guides/DEVELOPMENT.md) and [RELEASE_PROCESS.md](docs/guides/RELEASE_PROCESS.md).

### Project Structure

Core packages are pure Dart with strict downward dependency direction enforced by `tools/gate/check_deps.py`. Every workspace package contains a concise AI navigation card (`README.md`):

```text
apps/pure_live/          Flutter app shell: pages, routes, Android/Windows/Linux/macOS/iOS native code, TV UI
packages/
  live_ui/               Design system tokens, icons, themes, and PureLive Design Pillars (`pillars/`)
  live_player/           Player binding on media_kit (mpv) and subtitle bridge
  live_media/            Stream pipeline, local relay, playback recovery, and zero-copy audio taps
  live_translate/        Pure-Dart real-time subtitle & speech translation core (0 ONNX, OpenCode Go DeepSeek streaming, 4 time domains, VAD, SRT)
  live_proxy/            Pure-Dart VPN/proxy subscription parser (v2ray/Clash/sing-box), local discovery & live auto-best-node routing
  live_record/           FFmpeg segmented recording, merge, reconnect resume, danmaku XML & bilingual SRT export
  live_danmaku/          28-platform danmaku connectors, decoders, lane layout, and filters
  live_iptv/             IPTV playlists, EPG parser, and sync
  live_cast/             DLNA casting
  live_store/            SQLite (drift), settings, encrypted secrets, 7-category isolated backup, legacy migration
  live_core/             Data models, contracts, and 34 platform adapters
  live_net/              HTTP, WebSocket, custom proxy, and Brotli decoder
  live_vod/              Bilibili VOD and music core (TV video/music modes)
scripts/gate.sh          Single-command gate entrypoint (`--quick` / `--all` / `--pkg`)
tools/                   CI hygiene, UI pillar gate, dependency direction gate, build & release scripts
docs/
  README.md              Documentation index
  architecture/          System architecture, design pillars, translation architecture, module map
  guides/                AI Maintenance Guide (4 copy-paste recipes for DeepSeek/Qwen/etc.), dev & release guides
  media/                 Banners, real-device animated demos (GIF/MP4), and multi-client screenshots
  releases/              Full release history (`CHANGELOG.md`, `v4.x`–`6.1.0`)
```

> **Working with DeepSeek, Qwen, or any AI assistant**: Have the assistant read [`AGENTS.md`](AGENTS.md) → [`docs/guides/AI_MAINTENANCE_GUIDE.md`](docs/guides/AI_MAINTENANCE_GUIDE.md) → the target package's `README.md`, then verify edits with `bash scripts/gate.sh --quick` (and `bash scripts/gate.sh --all` before opening a PR).

---

## Release History

Full changelogs live in [`docs/releases/CHANGELOG.md`](docs/releases/CHANGELOG.md) and per-version release notes ([`6.1.0.md`](docs/releases/6.1.0.md), [`6.0.0.md`](docs/releases/6.0.0.md), [`5.8.0.md`](docs/releases/5.8.0.md), and earlier).

---

## Feedback and Contributing

- **Bug Reports & Feature Requests**: Open an issue via [Issues](https://github.com/wzgrx/PureLive/issues/new/choose) using the matching form. Feature requests and UI proposals are warmly welcomed.
- **Pull Requests**: Human and AI-assisted PRs of any model tier are welcome. Follow [CONTRIBUTING.md](CONTRIBUTING.md), complete [`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md), and confirm `bash scripts/gate.sh --all` passes.
- **Security**: Report vulnerabilities privately via [Security Advisory](https://github.com/wzgrx/PureLive/security/advisories/new) (see [SECURITY.md](SECURITY.md)).

## License

Released under the [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE). You may use, study, modify, and distribute it; if you distribute a modified version or offer it as a network service, you must publish the complete source under the same license and keep the original copyright and license notices. The software comes with no warranty.

Third-party component licenses are listed in `Settings → About & Updates`.

Derived from [liuchuancong/pure_live](https://github.com/liuchuancong/pure_live) (AGPL-3.0). Thanks to the original author and all contributors. Since 5.0.0 development continues in [wzgrx/PureLive](https://github.com/wzgrx/PureLive), while earlier history remains in [wzgrx/pure_live](https://github.com/wzgrx/pure_live).

## Disclaimer

- Pure Live is a player only. It provides no live content and stores or relays none on any server. Video, danmaku, covers, and other content belong to the respective platforms and streamers.
- Recordings and translated subtitles stay strictly on your own device; use them for personal viewing only and respect platform and streamer rights.
- Intended for learning and technical exchange. Comply with local laws and each platform's terms of service.
- Platform names and trademarks belong to their respective owners; this project has no affiliation with them.
