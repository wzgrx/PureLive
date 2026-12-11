<p align="center">
  <img src="docs/Y-发布和运营/Y03-发布说明和README/readme/banner-en.jpg" alt="Pure Live" width="100%">
</p>

<h1 align="center">Pure Live</h1>

<p align="center"><a href="README.md">简体中文</a> · <b>English</b></p>

<p align="center">
  34 live-streaming platforms and IPTV in one cross-platform player.<br>
  Danmaku, recording, multiview, floating windows and background play for Android, Android TV, Windows, Linux, macOS and iOS. Free, open source, no sign-up, no ads.
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="Latest release" src="https://img.shields.io/github/v/release/wzgrx/PureLive?include_prereleases&label=release&color=2e6fe0"></a>
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/wzgrx/PureLive/total?label=downloads&color=2e6fe0"></a>
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/github/license/wzgrx/PureLive?label=license&color=555"></a>
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases/tag/v6.0.0%2B6000"><b>Download v6.0.0 (Build 6000 · Pre-release)</b></a>
  &nbsp;·&nbsp; <a href="https://github.com/wzgrx/PureLive/releases">All Releases</a>
  &nbsp;·&nbsp; <a href="https://github.com/wzgrx/PureLive/issues/353">Notice</a>
  &nbsp;·&nbsp; <a href="#features">Features</a>
  &nbsp;·&nbsp; <a href="#supported-platforms">Platforms</a>
  &nbsp;·&nbsp; <a href="#building-from-source">Build</a>
</p>

---

## Maintenance notice (2026-12-11 · Effective from v6.0)

> **Please read before opening an issue or PR (pinned at [Issue #353](https://github.com/wzgrx/PureLive/issues/353)):**
> 1. **Bug reports (latest v6.0+ only, version + logs required)**: Maintenance is now focused primarily on **stability and bug fixes**. Only bug reports reproduced on the [latest v6.0+ release](https://github.com/wzgrx/PureLive/releases) are accepted, and **both the exact app version (`Settings → About & Updates`) and logs (`Settings → General & Network → Advanced Diagnostics → Logs`) are mandatory** — reports without version or logs will be closed without processing. Legacy pre-6.0 issues have been cleared.
> 2. **Feature requests & UI changes**: Because excessive conflicting feature requests previously made maintenance unsustainable, feature/UI updates are considered on a **1+ month** cadence at earliest, and idea-only feature issues are no longer accepted.
> 3. **New features require a complete, reviewable AI-authored PR**:
>    - Complete both UI design and full code implementation yourself and submit a reviewable PR for maintainer review.
>    - Both UI design and code implementation must use **Opus 5.5 high or higher**, declaring the exact model, version, reasoning effort, and usage.
>    - Include UI design notes, before/after screenshots, and layout/state verification for any UI change (or state no UI change).
>    - Provide full code, regression tests, full gate results (`bash tools/gate/gate.sh --all`), real-platform verification, default settings, upgrade compatibility, and maintenance cost notes.
>    - Idea-only requests, mockups, or partial work are not accepted; model declarations do not substitute for quality acceptance and do not guarantee scheduling or merge.
>    - The model requirement applies to new-feature PRs; bug fixes, stability fixes, and docs follow standard [CONTRIBUTING.md](CONTRIBUTING.md) rules.
>
> See [MAINTENANCE.md](MAINTENANCE.md) and [CONTRIBUTING.md](CONTRIBUTING.md).

---

## About Pure Live & the v6.0 Progressive UI Overhaul

Pure Live aggregates 34 domestic and international live-streaming platforms plus custom IPTV playlists into one native client powered by `mpv` and SQLite.

**v6.0.0 (Pre-release)** preserves 100% of 5.x playback, danmaku, recording, backup and upgrade compatibility while delivering a 4-wave progressive UI redesign across **Phone, Tablet, Desktop, and Android TV**:

- **Unified Design System**: Light Paper, Dark Theater, and OLED Pure Black surface tiers, single Remix linear icon family, and 3 canonical containers (`AppAnchoredMenu`, `AppDrawerPanel`, `AppModalDialog`).
- **100% Forced-Dark Fullscreen & 5 Room Layouts**: Every fullscreen drawer, picker, and dialog stays Forced-Dark over video even in Light mode; integrated 42px desktop titlebar & zero-sliver 360px wide theater; merged single Quality/Line pill by default (with an optional Desktop split toggle in Settings); Douyin Portrait-FS restores top-right PiP and pins Display Mode (`完整画面 / 沉浸背景`) beside Exit Fullscreen with zero horizontal scroll.
- **2-Tab Chat + 3-Tab Danmaku & Shield + Mini/MultiView Polish**: 84 danmaku & filter controls organized into 3 clean tabs with live Noto CJK preview; refined 3-tier mobile floating window & 1px-rimmed desktop mini window; outer anti-aliased MultiView circular overlay ring & 2-tab live-preview overlay sheet.
- **4-Group × 12-Entry Settings + 100% Universal Search**: 4 structured groups covering 12 direct entries (248px zero-scroll desktop rail + 820px centered detail track), 260+ searchable settings with breadcrumbs, rebuilt 3×3 LAN playback remote, and WebDAV drawer.
- **Android TV 10-Foot Suite**: Unified `960×540` scale, global 5% overscan safe area, `#F1F3F9` 3px focus ring, 380dp Forced-Dark remote drawers, and 6 curated native TV settings categories.

<details>
<summary>Version history archive (5.0 – 5.9)</summary>

**5.0 was the first release for every platform.** Since 4.0 the network layer, platform adapters, danmaku, playback, recording, storage and every screen have been rewritten (features are based on 3.x, playback is mpv only). 5.0 ships **Android phones and tablets, Android TV, Windows and Linux** from one codebase and one design. You can install over 3.x and 4.x and keep your follows, settings and history.

5.1 added video (Bilibili VOD), music, wallpapers and TV-style settings to the TV interface, and per-streamer live alerts.

5.2 was about smoothness: no more stutter the first time you open a platform or a room, damped overscroll on every list and pager, spring page transitions, and a liquid-glass bottom bar on the home screen.

5.3 adds official sign-in for Douyu, Huya, Douyin, Kuaishou, YY, NetEase CC, Twitch and SOOP: the platform's own sign-in page opens in the app and the login is saved automatically.

5.4 adds Traditional Chinese and twelve more interface languages (Japanese, Korean, Spanish, French, German, Portuguese, Russian, Italian, Vietnamese, Thai, Indonesian and Turkish) and a volume boost.

5.4.1 fixes the Linux build not starting and is the first 5.x release for macOS, iOS and iPadOS (built on GitHub's macOS runners, not signed by Apple).

5.4.2 rebuilds the mini window: the same window inside the app and over other apps, movable anywhere, tucked into a side, resized steplessly; the Mac gets its own title bar, menu bar and menu bar icon.

5.4.3 lets iPhones and iPads share rooms in from other apps, keeps playing in the background and on the lock screen with Now Playing, and lists the iPad's ⌘ shortcuts when you hold ⌘.

5.4.4 fixes live alerts that could be missed when the background check ran.

5.4.5 reworks the feel of the glass bottom bar: a pill at rest that turns into a glass lens when pressed or dragged, with spring motion throughout; tablets can keep the bottom bar too.

5.4.6 lets Popular → Network switch between the built-in list and your own imported IPTV playlists.

5.4.7 lets a TV remote reach the buttons of every dialog, brings the glass bottom bar down to the iPhone's home indicator with an optional compact bar, and marks followed rooms with a small heart in browse lists.

5.4.8 adds current-room Super Chat history and fixes TV focus, links without a scheme and automatic-recording toggles.

5.4.9 adds multiview mute, TV preferred-platform selection and a fullscreen Super Chat entry, with iPad volume/brightness gestures and screen-wake recovery fixes. Verification on the reported physical devices remains pending; see the release notes.

5.4.10 fixes the landscape sidebar, TV settings focus frames and custom Douyin room links, enables KICK on Windows, and adds Douyu chat levels, fan medals and notices with identity-cache and diagnostic corrections. Playback failures on affected signed-in Douyu accounts remain under investigation.

5.4.11 adds a vertical four-view layout with playback-session, audio-selection and layout persistence, plus safe terminal playback diagnostics. Huawei Smart Screen playback and affected Douyu signed-in accounts remain under investigation.

5.4.12 restores the TV favorites Back levels: cards return to the last filter before the sidebar, preserving platform, state and tag selections, including offline rows and empty lists. Huawei Smart Screen playback and affected Douyu signed-in accounts remain under investigation.

5.4.13 repairs remote navigation in the TV update dialog and aligns settings focus frames. It also preserves gestures pending native reads and temporarily mitigates observed Mac rendering failures. Wallpaper retries now display loading immediately. Wallhaven connectivity on the reported TV, Huawei Smart Screen playback and affected Douyu accounts remain under investigation.

5.4.14 puts room search, follows and history directly below the volume controls in immersive and fullscreen multi-view. Switching targets the selected cell and preserves the other streams and display mode. Short windows with large text can scroll. Two live streams were verified on Windows; reports awaiting affected-device checks remain open.

5.4.15 adds optional foreground WebDAV backup and fixes clipped TV menu focus borders, directional focus on inactive proxy fields, first-load IPTV guide refresh and RTP MPEG-TS playback. Existing focus zoom, navigation and fullscreen behaviour are preserved. Fixed-stage iPhone gesture diagnostics help the reports that still need affected-device checks.

5.4.16 routes TV log export through the existing phone QR view, keeps five standalone settings pages in the wide content pane, and adds automatic desktop grid capacity and six card sizes. Manual pagination and the phone default layout are preserved.

5.4.17 keeps desktop playback running when obscured, adds an opt-in pause-on-minimize setting, and supports right-click in-window fullscreen and mouse Back navigation. Danmaku, controls, and dialogs keep their priority; Back on the home page does not exit.

5.4.18 fixes Super Chat event deduplication and unread badges, storage errors incorrectly triggering recording retries, settings navigation and TV focus. It adds platform icons, navigation display options and Windows middle-click fullscreen, and updates the stable toolchains. Reports still needing affected-device verification remain open.

5.4.19 adds opt-in automatic switching among followed live rooms and recording controls in multiview. It fixes IPTV initialization, TV statistics/focus/backup menus, category browsing and iOS back navigation. Danmaku size now reaches 60; Douyu VIP-count notifications have a separate switch. Windows middle-click toggles system fullscreen. Update packages include exact sizes and SHA-256 checks.

5.4.20 adds opt-in simultaneous multiview audio with independent volumes and probes available Weibo stream qualities. It removes the persistent EPG selection outline and enlarges TV room-list and anchor text. Additional diagnostics support investigation of cross-platform playback stalls on older Android devices; affected-device reports remain open.

5.4.21 adds phone QR input to TV link playback, prevents horizontal swipes from changing brightness or volume, and keeps home jump buttons clear of the glass navigation bar. Douyu VIP counts remain separate from real viewer counts and rankings and are cleared when the broadcast ends.

5.4.24 delivers all nine requests together: anonymous live updates and schedules, linked displays, paired LAN controls, landscape gestures, room gain, Douyu VOD, Android audio coexistence, TV titles and two-refresh recovery. It also fixes native player queue isolation and projection room/fullscreen lifecycles. Original-device intermittent reports remain open.

5.4.25 isolates timed-out player creation and unfinished stops, fixes the Windows startup restoration race, and adds fixed-phase native diagnostics without media addresses. Original Huawei/Sony/Honor and GTX760 reports remain open for device confirmation.

5.4.26 integrates reviewed draft designs: desktop minimize/restore state, rail scrolling, favorite-area logos, TV settings, and wallpaper resource handoff. The 47 original draft files are preserved; original-device reports were open then and are now deferred and closed under the user decision.

5.5.0 adds a configurable playback HUD, app navigation and focused text input over LAN, consent-based screen viewing/mirroring, and browser PNG/video export. It fixes the followed-area entry, TV focus, six desktop settings layouts and startup window policy; improves cooperative Windows uninstall and room-scoped public Douyu recovery; and adds an opt-in Bilibili Raw candidate mode. #131 and #135 await original-scenario confirmation; the three deferred device reports remain deferred.

5.6.1 adds compact landscape-fullscreen playback status and an opt-in line-details setting, disabled by default. It integrates custom backgrounds, Huya archives and medals, TV navigation, Kuaishou links and browser screen-connection fixes. Ten same-source installers are verified; unresolved original-device and account reports remain tracked.

5.6.2 restores feature requests and public replay maintenance in the existing room and mini-player UI, with sessions, resume and 0.25–4× speed. It fixes Huya seeks across HLS timestamp resets, Windows upgrade shutdown, IPTV selection borders and medal level colors, and adds local font import and legacy Android loader compatibility.

5.6.3 adds Xiaohongshu guest categories, directory pagination and native chat; improves wide-screen chat boundaries and the video footer; adds color/level chat filters, unified blocked-message counts and a persistent mobile-data warning switch. Compact orientation and portrait-fullscreen menus reveal explanations on long press or hover.

5.6.4 adds optional upward portrait chat, continuous replay browsing with scoped search and calendar ranges, public SOOP recordings and multiple CDNs, and native CC guest chat. It fixes mini-window task cleanup and overlaps initial Xiaohongshu chat/video startup; remaining gift catalog and original-device gaps stay documented.

5.6.5 batches known Bilibili follows and preserves Windows shortcuts that already point to the installed app. The widescreen footer is optional, multiview remembers the projection display, and the fullscreen Super Chat entry follows the playback controls.

> The app's interface comes in 15 languages: Simplified and Traditional Chinese, English, Japanese, Korean, Spanish, French, German, Portuguese, Russian, Italian, Vietnamese, Thai, Indonesian and Turkish (switch in Settings → Appearance; until you pick one it follows the system). The foreign languages were machine-assisted and not yet reviewed by native speakers; corrections are welcome. Release notes and in-depth docs are written in Chinese.

5.7.0 upgrades Flutter/Dart, build tools and playback/recording kernels, adapts the split UI packages and window APIs, and fixes Android static-JNI initialization and Windows cold-start content refresh. It integrates saved room queues and rotation, optional long-press room switching, TV dual view, foreground appointments, public CHZZK VOD and live cache rewind. New optional controls remain off by default. Rewind covers the continuous range still held in memory; appointments require the app running in the foreground. Unverified original-device and account reports remain tracked.

> Since 5.0.0 the project lives in this standalone repository, [wzgrx/PureLive](https://github.com/wzgrx/PureLive). The old [wzgrx/pure_live](https://github.com/wzgrx/pure_live) (a fork of [liuchuancong/pure_live](https://github.com/liuchuancong/pure_live)) is kept; devices running 3.x or 4.x still get update prompts and download new versions from here.

5.7.2 prioritizes crash, input-focus, Windows IME, TV replay controls, interrupted recording recovery, Douyu batch/HEVC, Douyin URL and chat-backlog fixes. It reuses bounded HLS prefetch for overseas live playback and improves isolated visitor initialization. Feature requests are deferred for this release; original-device and account gaps remain explicit.

5.7.3 fixes Linux silent playback and expert audio auto selection, restores native audio probing and adds an actual generated-tone PCM acceptance check.

5.7.4 updates four dependency groups, fixes RTP input, transient credential recovery and automatic room switching, improves card timing and TV replay, and integrates eight reviewed contributions, including backup, codec preference and SOOP emote improvements. See the [release notes](docs/Y-发布和运营/Y03-发布说明和README/releases/5.7.4.md).

5.8.0 adds room tools, batch presets, disk-backed session rewind, five public video catalogs and four TV views, and improves pasted links and six contributions. See [release notes and verification limits](docs/Y-发布和运营/Y03-发布说明和README/releases/5.8.0.md).

</details>

## Highlights

<table>
  <tr>
    <td width="33%" valign="top">
      <b>34 Platforms + IPTV</b><br>
      18 Chinese platforms, 16 international platforms, plus custom IPTV playlists and EPG schedules in one unified app.
    </td>
    <td width="33%" valign="top">
      <b>v6.0 Forced-Dark Theater</b><br>
      5 tailored room layouts (Portrait, Portrait-FS, Landscape Split, True Landscape-FS, Desktop Wide), 100% Forced-Dark overlays, and merged Quality/Line pill.
    </td>
    <td width="33%" valign="top">
      <b>Danmaku on 28 Platforms</b><br>
      Time-based velocity across 60–144Hz displays, emote pictures, SuperChat history, and a 3-tab appearance/regex-filter/starred-user drawer.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>Reliable Recording</b><br>
      One-tap or auto-record on live start, segmented FFmpeg capture merged to MP4 with `.xml` danmaku, plus storage cap and tray/notification controls.
    </td>
    <td valign="top">
      <b>Multiview &amp; Circular Overlay</b><br>
      Multi-grid and picture-in-picture circular overlay layouts with per-cell quality/line/volume and a 2-tab live-preview configuration sheet.
    </td>
    <td valign="top">
      <b>Floating, Mini &amp; PiP Windows</b><br>
      In-app &amp; cross-app floating windows, 1px-rimmed always-on-top desktop mini window, native Android/iOS PiP, audio-only and sleep timer.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>4×12 Settings &amp; 100% Search</b><br>
      12 direct top-level entries across 4 groups, 260+ searchable items, built-in platform accounts, WebDAV, LAN sync, and 3×3 playback remote.
    </td>
    <td valign="top">
      <b>Android TV 10-Foot Experience</b><br>
      Live, Video, Music, and Wallpaper modes with 5% overscan protection, `#F1F3F9` focus rings, and 6 native TV settings categories.
    </td>
    <td valign="top">
      <b>Private &amp; Seamless Upgrade</b><br>
      No account required, no ads, no analytics; OS keystore encryption for cookies; direct in-place upgrade from 3.x / 4.x / 5.x.
    </td>
  </tr>
</table>

## Screenshots (v6.0.0+6000)

> Mobile captures taken on real Android 17 hardware (Redmi); Desktop, Multiview, and Android TV captures rendered from the same v6.0.0+6000 build.

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/phone-home.jpg" width="230" alt="Home"><br><sub>Home Favorites &amp; frosted nav</sub></td>
    <td align="center" width="33%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/phone-room.jpg" width="230" alt="Portrait Room"><br><sub>Portrait Room: merged quality pill &amp; 2-tab chat</sub></td>
    <td align="center" width="33%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/phone-douyin-fs.jpg" width="230" alt="Douyin Portrait-FS"><br><sub>Portrait-FS: top-right PiP &amp; pinned display mode</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/phone-settings.jpg" width="230" alt="4x12 Settings"><br><sub>4-Group × 12-Entry Settings + Search</sub></td>
    <td align="center" width="33%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/phone-popular.jpg" width="230" alt="Popular"><br><sub>Popular 2-col grid</sub></td>
    <td align="center" width="33%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/phone-search.jpg" width="230" alt="Search"><br><sub>2-Layer Global Search</sub></td>
  </tr>
</table>

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/desktop-room.jpg" width="420" alt="Desktop Room"><br><sub>Desktop Wide Theater (42px bar &amp; 360px chat)</sub></td>
    <td align="center" width="50%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/desktop-settings.jpg" width="420" alt="Desktop Settings"><br><sub>Desktop Settings (248px 4×12 rail + 820px track)</sub></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/multiview-fs.jpg" width="420" alt="Multiview"><br><sub>Forced-Dark Multiview Fullscreen</sub></td>
    <td align="center" width="50%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/tv-home.jpg" width="420" alt="Android TV"><br><sub>Android TV 1080p (5% overscan &amp; #F1F3F9 ring)</sub></td>
  </tr>
</table>

## Features

- **Watching & Room Controls**: 5 responsive layouts (Portrait, Portrait-FS, Landscape Split, True Landscape-FS, Desktop/iPad Wide), 100% Forced-Dark fullscreen panels, merged Quality/Line pill (optional Desktop split toggle), automatic reconnection, audio-only, sleep timer, per-room volume gain, DLNA casting, external player launch, and keyboard shortcuts.
- **Danmaku & Local Interaction**: 28 danmaku platforms, 11 SuperChat platforms, emote pictures, 3-tab Appearance / Filter & Starred / Advanced drawer, safe top-bar clearance, and local-only interaction effects.
- **Recording, Multiview, Mini Windows & IPTV**: Segmented FFmpeg MP4 + `.xml` danmaku recording, grid & circular-overlay multiview, 3-tier mobile floating windows, 1px-rimmed desktop mini window, native system PiP, and multi-playlist IPTV with EPG & catchup.
- **Settings, Accounts, Sync & TV**: 4-Group × 12-Entry Settings with 100% search coverage, official platform sign-in / Cookie storage, local backup + WebDAV + LAN sync + 3×3 LAN playback remote, and full 10-foot Android TV suite.

## Design and performance

Built on unified `packages/live_ui` v6.0 tokens (Light Paper / Dark Theater / OLED Pure Black + Forced-Dark Fullscreen), `libmpv 0.42.0` + FFmpeg 9.1 (switching quality/line without recreating the player), Picture-cached danmaku painting, lazy image decoding, and background-threaded SQLite (`drift`).

## Supported platforms

**34 live-streaming platforms** plus **IPTV**. The “Search” column says what search can find:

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

Accessing international platforms from mainland China usually needs a proxy, which can be set in Settings → Custom network proxy.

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

Platforms without danmaku either have no public chat API or require sign-in or signatures; Xiaohongshu and Weibo Live can only follow a single broadcast, not a streamer. Platform APIs change often; if something stops working, please report it in [Issues](https://github.com/wzgrx/PureLive/issues).

## Download and install

Download packages from [Releases](https://github.com/wzgrx/PureLive/releases) (latest pre-release: **[v6.0.0+6000](https://github.com/wzgrx/PureLive/releases/tag/v6.0.0%2B6000)** with `SHA256SUMS.txt`):

| Platform | Requirement | Package |
|---|---|---|
| **Android Phone / Tablet** | Android 8.0+ | `…-android-arm64-v8a-release.apk` (most devices), `armeabi-v7a`, `x86_64`, or `universal` |
| **Android TV / Box** | Android 8.0+ | Same APK (auto-enters TV UI; also switchable in Settings → Appearance → UI Mode) |
| **Windows** | Windows 10 / 11 (64-bit) | `…-windows-x64-setup.exe` or `…-windows-x64-portable.zip` |
| **Linux** | x86_64, GTK 3, OpenGL, glibc ≥ 2.38 | `…-linux-x64.tar.gz` (extract and run `pure_live`) |
| **macOS** | macOS 12+ (Intel & Apple Silicon) | `…-macos-universal.dmg` (unsigned Apple CI build) |
| **iPhone / iPad** | iOS / iPadOS 15+ | `…-ios-unsigned.ipa` or `…-ios-trollstore.ipa` |

### Upgrading from 3.x / 4.x / 5.x

Install directly over your existing version without uninstalling to preserve all follows, settings, cookies, recording tasks, and IPTV sources. Creating a local backup under `Settings → Backup & Sync` before testing pre-releases is recommended.

## Building from source

### Build toolchain (2026-11-25)

This upgrade pins Flutter 3.50.1 / Dart 3.14, Gradle 9.9.3 / AGP 9.5.3, and JDK 27.0.1.1+4. Linux uses Clang 23.1.6; Windows uses Visual Studio 18.12.1; Apple uses Xcode 27.2. `toolchain.env` is authoritative. Explicitly prepare the semantics patch in an isolated Flutter SDK before building.

Direct workspace dependencies use current official versions. Six transitive packages remain at the latest versions allowed by the Flutter SDK and upstream constraints; incompatible major-version overrides are not forced. Exact resolutions are in `pubspec.lock`.

You need Flutter on Linux or Windows. Toolchain versions are pinned in [`toolchain.env`](toolchain.env) (Flutter 3.50.1, Dart 3.14.0, Gradle 9.9.3, AGP 9.5.3, Kotlin 2.4.21, JDK 27, Android SDK 37.2, build-tools 37.0.0, platform-tools 37.0.3, cmdline-tools 23.0, NDK 30.0.16248370, CMake 4.1.2); upgrade them there only (the Android build reads compileSdk, build-tools, NDK and CMake from it).

```bash
git clone https://github.com/wzgrx/PureLive.git
cd PureLive

# 1. Environment: install the toolchain from toolchain.env and source an env script before each build
#    (example paths, use your own)
export FLUTTER_ROOT="$HOME/tools/flutter-sdk/3.50.1-purelive"
export JAVA_HOME="$HOME/tools/jdk-27"
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$FLUTTER_ROOT/bin:$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
python3 tools/flutter_sdk/prepare.py --apply --bootstrap-tests --sdk "$FLUTTER_ROOT"

# 2. FFmpeg native packages for recording: downloaded once into ~/.cache/pure_live/ffmpeg_kit, offline afterwards
bash tools/ffmpeg_kit/fetch.sh android

# 3. Dependencies: the repository is a pub workspace sharing the root pubspec.lock
flutter pub get

# 4. One APK per CPU architecture
cd apps/pure_live
flutter build apk --release --split-per-abi
```

- Output goes to `apps/pure_live/build/app/outputs/flutter-apk/`, one APK per architecture. The libmpv native packages are downloaded by the build.
- **Windows**: with Flutter, Visual Studio (Desktop development with C++) and NuGet 8.0.0 on Windows, run `pwsh tools/release/package_windows.ps1` for the portable ZIP and the Inno Setup 7.1.1 installer.
- **Linux**: install `clang cmake ninja-build pkg-config libgtk-3-dev` and run `bash tools/release/package_linux.sh` for `linux-x64.tar.gz`.
- Signing keys are not in the repository: without `apps/pure_live/android/key.properties`, release builds are signed with the debug key.
- Debug and profile builds use the package name suffix `.v4dev` and the name “纯粹直播 v4dev”, so they install alongside the release.
- Run the gate before committing: `bash tools/gate/gate.sh --all` checks formatting, package dependency direction, `dart analyze` and all tests, and must print `gate: passed`. While working on one package, `bash tools/gate/gate.sh` is enough.

## Project structure

The core is pure Dart packages that can be tested on their own; Flutter only appears in the player binding, UI components and the app. Dependencies only point downwards, enforced by the gate.

```text
apps/pure_live          Flutter app: pages, routing, Android/Windows/Linux native code and the TV interface
packages/live_ui        Theme, icons and shared widgets
packages/live_player    Player binding on media_kit (mpv)
packages/live_media     Stream pipeline, local relay, playback recovery
packages/live_record    Recording: FFmpeg segments, merging, resume after disconnects, danmaku XML
packages/live_danmaku   Danmaku connections, decoding and filtering per platform
packages/live_iptv      IPTV: playlist and EPG parsing and sync
packages/live_cast      DLNA casting
packages/live_store     Storage (drift + SQLite), settings, backup, 3.x data migration
packages/live_core      Models, platform interfaces and the 34 platform adapters
packages/live_net       HTTP, WebSocket, proxy and Brotli decoding
packages/live_vod       Bilibili VOD and music core (for the TV video and music modes)
third_party/            Our media_kit fork and a Linux stand-in for flutter_inappwebview
tools/                  Gate, toolchain checks, FFmpeg native packages, mockup tools
docs/                   Plans, module records, UI design and feature inventory (in Chinese)
```

Plans and progress: [docs/PLAN.md](docs/PLAN.md); UI design: [docs/specs/UI.md](docs/specs/UI.md); feature inventory: [docs/inventory/FEATURES.md](docs/inventory/FEATURES.md) (all in Chinese).

## Platform status (v6.0.0+6000 Pre-release)

| Client | v6.0.0+6000 Status | Notes |
|---|---|---|
| **Android Phone / Tablet** | Pre-release (verified on Android 17 hardware) | Full v6.0 UI, 4×12 settings, Douyin Portrait-FS & in-place upgrade verified |
| **Android TV** | Pre-release (720p / 1080p regression verified) | 5% overscan, 380dp dark remote drawers, 6 native TV settings categories |
| **Windows x64** | Pre-release (packaged & launch-smoked) | 42px integrated titlebar, tray recording dot, 1px mini window, portable + installer |
| **Linux x64** | Pre-release (packaged & launch-smoked) | Shared desktop chrome & `tar.gz` bundle |
| **macOS / iOS / iPadOS** | Pre-release (GitHub Apple CI) | Built via `apple.yml`; real Apple hardware bug reports (with version + logs) welcome |

## Feedback and contributing

- **Bug reports (v6.0+ latest only, version & logs mandatory)**: Use [Bug report](https://github.com/wzgrx/PureLive/issues/new?template=1-bug.yml), [Platform broken](https://github.com/wzgrx/PureLive/issues/new?template=2-platform.yml), or [Translation](https://github.com/wzgrx/PureLive/issues/new?template=4-translation.yml). Reports without exact version or logs are closed without processing.
- **New feature / UI PRs**: Idea-only requests are not accepted. Read [MAINTENANCE.md](MAINTENANCE.md) and [CONTRIBUTING.md](CONTRIBUTING.md), complete UI design & code using **Opus 5.5 high or higher** with full declarations, before/after screenshots, regression tests, `bash tools/gate/gate.sh --all`, and real-platform verification.
- **Security**: Report privately via [Security Advisory](https://github.com/wzgrx/PureLive/security/advisories/new) (see [SECURITY.md](SECURITY.md)).

## License

Released under the [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE). You may use, study, modify and distribute it; if you distribute a modified version, or offer one to others as a network service, you must publish the complete source under the same license and keep the original copyright and license notices. The software comes with no warranty.

Third-party components are used under their own licenses, listed on the app's About page.

This project derives from [liuchuancong/pure_live](https://github.com/liuchuancong/pure_live) (also AGPL-3.0); thanks to the original author and all contributors. Since 5.0.0 development continues in this standalone repository, with history starting at that version; earlier history is kept in [wzgrx/pure_live](https://github.com/wzgrx/pure_live).

## Disclaimer

- Pure Live is only a player. It provides no live content and stores or relays none on any server. Video, danmaku, covers and other content belong to the platforms and streamers.
- Recordings stay on your own device; please use them for personal viewing only and respect the rights of streamers and platforms.
- This project is for learning and technical exchange. Follow the laws where you live and each platform's terms of service, and don't use it to infringe on others' rights.
- Platform names and trademarks belong to their owners; this project is not affiliated with any of them.
