# PureLive Proxy Subscription & Live-Aware Auto-Node Routing Architecture

> Status: Architecture & Implementation Design Specification (Target: `v6.2.0` / `packages/live_proxy`)
> Compatibility: Extends `packages/live_net` (`ProxyPolicy` / `ProxyRoute`), `packages/live_player` (`mpv http-proxy`), `packages/live_record` (`ffmpeg -http_proxy`), `packages/live_store` (`SecretStore`), and `apps/pure_live` (`SettingsProxyPolicy` / `PlaybackProxyPolicy`).

---

## 1. Design Goals & Hard Engineering Constraints

PureLive supports **34 live platforms + IPTV**. Sixteen overseas platforms (`twitch`, `youtube`, `kick`, `tiktok`, `soop`, `chzzk`, `niconico`, `twitcasting`, `showroom`, `fc2live`, `pandalive`, `picarto`, `liveme`, `bigo`, `steambroadcast`, `17live`) require proxy routing in restricted networks, while eighteen domestic platforms (`bilibili`, `douyu`, `huya`, `douyin`, `kuaishou`, ...) must remain **Direct** so local CDN speed is never degraded.

### Four Hard Constraints Solved by This Architecture

1. **Zero Android `VpnService` Conflict (Coexists with v2rayNG / Clash / Nekobox / Corporate VPN)**
   - Android permits only **one** active `VpnService` (TUN) at a time. Starting a TUN inside PureLive would forcefully disconnect the user's installed `v2rayNG` / `Clash Meta` / `FlClash`.
   - PureLive **never uses `VpnService` or TUN**. Every egress path in PureLive (`IoLiveHttp`, `Http2LiveHttp`, `LiveSocket` danmaku, `mpv_engine`, `ffmpeg` recorder, `WebView` guest auth, `appImageCacheConfig`, `live_alert_worker`) already routes through `ProxyPolicy.routeFor(String site, Uri url) -> HttpProxyRoute(host, port)`.
   - Therefore, an **in-app loopback-only proxy core** listening strictly on `127.0.0.1:<ephemeral_port>` (HTTP/HTTPS CONNECT + SOCKS5 mixed inbound) proxies **only PureLive's designated overseas rooms** with zero system VPN popup and zero interference with external VPN apps.

2. **Full Modern Protocol Coverage Without Pure-Dart Crypto Fragility**
   - Modern subscriptions rely on `VLESS (XTLS-Reality / Vision)`, `VMess`, `Trojan`, `Shadowsocks-2022`, `Hysteria2 (QUIC)`, `TUIC v5`, `WireGuard`, `HTTP/SOCKS5`.
   - Pure Dart handles **subscription fetching, parsing, normalization, node ranking, per-site policy, and failover** (`packages/live_proxy`).
   - Protocol transport is delegated to a **pluggable `ProxyCoreDriver`** supporting three modes:
     - **Mode A — Built-in Loopback Core (`sing-box` / `libbox`)**: Full subscription import & per-platform multi-node routing inside PureLive with zero external app required.
     - **Mode B — Local Client Controller Bridge (0 MB overhead)**: Connects directly to an already-running `Clash / Mihomo / FlClash / sing-box` Clash API (`http://127.0.0.1:9090` / `9097`) to fetch nodes, run platform URL-tests, and switch selectors.
     - **Mode C — Local Client Port Relay (v2rayNG / v2rayN / Shadowrocket / Manual)**: Auto-discovers `127.0.0.1:10809` (v2rayNG HTTP) / `10808` (SOCKS5) / `7897` (Clash) / `2080` (sing-box) and routes only overseas platforms through it (keeping domestic platforms direct).

3. **Live-Stream-Aware Node Selection (Not Naive ICMP / Google 204 Ping)**
   - A 35 ms node that passes Google `generate_204` frequently fails live streaming because of **platform IP bans** (Twitch / Kick Cloudflare / TikTok HK block / YouTube bot check / Niconico or SOOP geo-lock) or **throttled sustained bandwidth** (< 8 Mbps causes endless 1080p60 buffering).
   - PureLive implements a **3-stage pipeline**: Fast parallel reachability sweep -> Platform-specific unlock & TTFB probe -> Throughput + Geo-Affinity + Playback-Stall feedback scoring with hysteresis (anti-flapping) and seamless auto-failover.

4. **Zero-Bloat Standard APK Discipline & Android 10–17 W^X Compliance**
   - Standard PureLive core packages remain pure Dart.
   - On Android 10+ (including Android 17), executing binaries from app data (`/data/data/...`) is blocked by SELinux W^X (`EACCES`). The optional loopback core on Android MUST be delivered via `libbox.aar` (JNI / `gomobile` in-process library) or an ABI-split native library packaged under `nativeLibraryDir` (`jniLibs/arm64-v8a/libpurelive_box.so`), never unpacked to writable storage for `execve`. Desktop (`Windows / macOS / Linux`) may run bundled or SHA-256-verified on-demand `sing-box` child processes bound strictly to `127.0.0.1`.

---

## 2. End-to-End Architecture Diagram

```text
+-----------------------------------------------------------------------------------+
|                            apps/pure_live (UI & App Wiring)                       |
|  Settings -> Proxy Hub (/proxy_subscriptions)   |   Room Menu -> LiveSubTrayShell |
|  [Off | Subscription Auto-Route | Local Bridge] |   [Node Chip + Fast Failover]   |
+----------------------------------------+------------------------------------------+
                                         |
                                         v
+-----------------------------------------------------------------------------------+
|                        packages/live_proxy (Pure Dart Package)                    |
|                                                                                   |
|  1. SubscriptionImporter       2. LiveNodeSelector         3. SmartProxyPolicy    |
|     - Clash / Mihomo YAML         - Stage 1: Sweep (204)      implements          |
|     - v2rayN / v2rayNG Base64     - Stage 2: Site Unlock      ProxyPolicy         |
|       (vless/vmess/trojan/ss/     - Stage 3: Score +          routeFor(site, url) |
|        hy2/tuic/wg/socks/http)      Geo-Affinity +            -> DirectRoute OR   |
|     - sing-box JSON / SIP008        Rebuffer Feedback         -> HttpProxyRoute   |
|     - Subscription-Userinfo       - Sticky Hysteresis            (127.0.0.1:port) |
|     - Noise pseudo-node filter    - Auto-Failover                                 |
+-------------------+---------------------------------------------+-----------------+
                    |                                             |
                    v                                             v
+------------------------------------------+   +------------------------------------+
|       ProxyCoreDriver (Pluggable)        |   |     All Existing PureLive Egress   |
|                                          |   |                                    |
|  [A] SingBoxLoopbackDriver               |   |  - IoLiveHttp / Http2LiveHttp      |
|      - Per-site loopback HTTP ports:     |   |  - LiveSocket (Danmaku WS)         |
|        127.0.0.1:p_twitch -> Node_SG     |   |  - mpv_engine (http-proxy)         |
|        127.0.0.1:p_jp     -> Node_JP     |   |  - ffmpeg recorder (-http_proxy)   |
|        127.0.0.1:p_kr     -> Node_KR     |   |  - WebView guest auth (proxyRule)  |
|        127.0.0.1:p_probe  -> Probe Pool  |   |  - ImageCache & LiveAlertWorker    |
|      - Zero TUN / Zero VpnService        |   |  - Live Translation (opt-in flag)  |
|  [B] ClashApiBridgeDriver (:9090/:9097)  |   +------------------------------------+
|  [C] LocalRelayDriver (v2rayNG :10809)   |
+------------------------------------------+
```

---

## 3. Package & Module Map (`packages/live_proxy`)

Dependencies strictly follow PureLive's layered dependency gate (`check_deps.py`):
- `packages/live_proxy` depends ONLY on `live_core`, `live_net`, `meta`, `yaml`, `crypto`.
- Zero `flutter` dependency so 100% of parsers, scorers, routing policies, and failover state machines run under fast `dart test`.

```text
packages/live_proxy/
  pubspec.yaml
  README.md
  lib/
    live_proxy.dart
    src/
      models/
        proxy_node.dart                # Canonical immutable ProxyNode + Transport/TLS/Reality config
        proxy_subscription.dart        # Subscription source, Subscription-Userinfo quota/expiry, ETag
        node_probe_result.dart         # Latency, unlock status, throughput Mbps, failure streak
        site_proxy_rule.dart           # Per-site routing policy & geo-affinity profile
      parsers/
        subscription_parser.dart       # Auto-detect format (YAML / JSON / Base64 / URI list)
        uri_node_parser.dart           # vless:// vmess:// trojan:// ss:// hy2:// tuic:// wg://
        clash_yaml_parser.dart         # Clash / Mihomo YAML proxies: extractor
        singbox_json_parser.dart       # sing-box outbounds: extractor + SIP008 JSON
        node_region_classifier.dart    # ISO region inference (JP/KR/TW/HK/SG/US/EU) + noise filter
      drivers/
        proxy_core_driver.dart         # Abstract driver interface (start/reload/delay/portForSite)
        singbox_config_builder.dart    # Deterministic sing-box loopback JSON generator (NO TUN)
        clash_api_bridge_driver.dart   # External Clash/Mihomo/sing-box REST controller driver
        local_relay_driver.dart        # v2rayNG (:10809) / Clash (:7897) / SOCKS5->HTTP relay
      engine/
        node_prober.dart               # Bounded-concurrency sweep + site-specific unlock probe
        node_scorer.dart               # Composite live-streaming score & geo-affinity weights
        live_node_selector.dart        # Sticky session manager, hysteresis, failover & pre-warm
        smart_proxy_policy.dart        # Implements live_net ProxyPolicy (site-aware routing)
```

---

## 4. Universal Subscription & Protocol Support Matrix

### 4.1 Import Sources (Android v2rayNG / Clash Workflow)

| Import Path | User Flow | Auto-Refresh | Notes |
| --- | --- | --- | --- |
| **Subscription URL** | Paste `https://...` URL (supports Clash / v2ray Base64 / sing-box / SIP008) | Yes (12h/24h, Wi-Fi option) | Parses `Subscription-Userinfo: upload=...; download=...; total=...; expire=...` and `Profile-Title` |
| **Clipboard Smart Paste** | Copy subscription link or exported nodes in v2rayNG ("导出全部配置到剪贴板"), open PureLive Proxy Hub | Optional (URL only) | Recognizes single/multi-line URIs, Base64 blobs, or URLs; never reads clipboard silently without user action |
| **QR Code Scan / Image** | Scan subscription or node QR from camera or gallery | URL: Yes | Supports `vmess://`, `vless://`, `trojan://`, `ss://`, `hy2://`, `https://` |
| **Local File Import** | Pick `.yaml`, `.yml`, `.json`, `.txt` exported from Clash / v2rayNG / sing-box | No | Streaming size-capped read (max 4 MB, max 2,000 nodes) |
| **Local Software Auto-Detect** | One-tap detect running `v2rayNG (10809/10808)`, `Clash/Mihomo (7897/7890 + 9090)`, `sing-box/Nekobox (2080)` | Live status | Zero-binary mode; uses `127.0.0.1` loopback directly |

### 4.2 Supported Proxy Protocols

| Protocol | URI / Config Schemes | Transport & TLS Coverage | Built-in Loopback Core (`sing-box`) | Local Bridge (`Clash API` / `v2rayNG`) |
| --- | --- | --- | --- | --- |
| **VLESS** | `vless://`, Clash `vless`, sing-box `vless` | XTLS-Vision, REALITY (`pbk`/`sid`/`fp`), WS, gRPC, HTTPUpgrade | Full | Full |
| **VMess** | `vmess://` (Base64 JSON + URI), Clash/sing-box | AEAD (`alterId: 0`), WS, gRPC, HTTP, TLS | Full | Full |
| **Trojan** | `trojan://`, Clash/sing-box | TLS, REALITY, WS, gRPC | Full | Full |
| **Shadowsocks** | `ss://` (SIP002 & legacy), SIP008, Clash/sing-box | `aes-128/256-gcm`, `chacha20-ietf-poly1305`, `2022-blake3-*` | Full | Full |
| **Hysteria2** | `hysteria2://`, `hy2://`, Clash/sing-box | QUIC, salamander obfs, `up_mbps`/`down_mbps`, port hopping | Full | Full |
| **TUIC v5** | `tuic://`, Clash/sing-box | QUIC congestion control (`bbr`/`cubic`), zero-RTT | Full | Full |
| **WireGuard** | `wireguard://`, `wg://`, Clash/sing-box | Userspace gVisor/netstack outbound (no root/TUN needed) | Full | Full |
| **HTTP / SOCKS5** | `http://`, `https://`, `socks5://`, `socks://` | Optional basic auth, TLS | Full | Full |

### 4.3 Pseudo-Node Filtering & Deterministic Node Identity

- Airport subscriptions frequently embed informational fake nodes (`剩余流量：120GB`, `到期时间：2027-01-01`, `官网：...`, `127.0.0.1`, `0.0.0.0`, port `0`).
- `NodeRegionClassifier` separates these into `subscription.announcements` so they **never** enter the probe pool or appear as selectable live nodes.
- Each valid `ProxyNode.id` is a deterministic hash `sha256(protocol|server|port|sni|path|credentialDigest).substring(0, 16)` so subscription refreshes preserve pinned nodes, latency EMA history, and block penalties.

---

## 5. Site-Aware Split Routing & Geo-Affinity Matrix

All 34 PureLive platforms (`SiteIds.supported`) receive a smart default policy (overridable per platform by the user to `Auto`, `Direct`, `Proxy (Auto Best)`, `Proxy (Region)`, or `Proxy (Pinned Node)`):

| Routing Group | Default Policy | Platform IDs (`SiteIds`) | Preferred Regions | Platform Unlock Probe Endpoint |
| --- | --- | --- | --- | --- |
| **Domestic Direct** | `DirectRoute` | `bilibili`, `douyu`, `huya`, `douyin`, `kuaishou`, `cc`, `yy`, `acfun`, `missevan`, `inke`, `kilakila`, `xiaohongshu`, `weibo`, `jdlive`, `kugoulive`, `baidulive`, `sixroom`, `looklive`, `iptv` | Direct | None |
| **Overseas Global** | `AutoProxy` | `twitch`, `youtube`, `kick`, `tiktok`, `picarto`, `liveme`, `bigo`, `steambroadcast` | `SG`, `JP`, `TW`, `US` (penalize `HK` on `tiktok`/`youtube`/`twitch` if blocked) | Lightweight `HEAD`/`GET` (e.g., `usher.ttvnw.net`, `youtube.com/generate_204`, `kick.com/api/v2/categories`) |
| **Overseas JP-Affinity** | `AutoProxy (JP)` | `niconico`, `twitcasting`, `showroom`, `fc2live` | `JP` > `SG` > `TW` | Site lightweight API / live status check |
| **Overseas KR-Affinity** | `AutoProxy (KR)` | `soop`, `chzzk`, `pandalive` | `KR` > `JP` > `SG` | Site lightweight API / manifest check |
| **Overseas TW/SEA** | `AutoProxy (TW/SG)` | `17live` | `TW` > `SG` > `JP` | Site lightweight API check |
| **Live Translation AI** | `Direct` (opt-in `AutoProxy`) | `live_translate` (`OpenCode Go`, `OpenAI`, `Gemini`, `DeepL`) | Independent toggle | `/models` or provider health probe |

### Multi-View Concurrency via Per-Group Loopback Ports

Because `sing-box` supports multiple lightweight loopback HTTP/mixed inbounds bound to `127.0.0.1` inside a single process, PureLive maps each active routing bucket to its own ephemeral loopback port:

- `127.0.0.1:<port_global>` -> Best `Global` selector outbound (Twitch / YouTube / Kick)
- `127.0.0.1:<port_jp>` -> Best `JP` selector outbound (Niconico / TwitCasting / FC2 / Showroom)
- `127.0.0.1:<port_kr>` -> Best `KR` selector outbound (SOOP / CHZZK / PandaTV)
- `127.0.0.1:<port_tw>` -> Best `TW/SEA` selector outbound (17LIVE)
- `127.0.0.1:<port_custom_N>` -> Any room with a user-pinned node

This guarantees that watching **4 simultaneous rooms in Multi-View** (e.g., Bilibili Direct + Twitch US/SG + SOOP KR + Niconico JP) routes every `mpv` instance, `LiveSocket` danmaku stream, and `ffmpeg` recorder cleanly with **zero global node-switching conflict**.

---

## 6. Three-Stage Live-Stream-Aware Auto-Best-Node Algorithm

### Stage 1: Fast Parallel Sweep (Prune Dead Nodes in < 2 s)
- Bounded worker pool (`concurrency = 8`, `timeout = 2500 ms`) probes all enabled subscription nodes via loopback core Clash API (`GET /proxies/{tag}/delay?url=https://www.gstatic.com/generate_204&timeout=2500`).
- Retains up to **top 6–8 nodes per region bucket** (`JP`, `KR`, `SG`, `TW`, `HK`, `US`, `Other`) ordered by HTTP-204 TTFB.
- Results cached with a **10-minute TTL**, invalidated immediately when OS connectivity changes (Wi-Fi <-> Cellular).

### Stage 2: Site-Specific Unlock & Stream-Readiness Race (Lazy On-Enter / Pre-Warm)
- When entering an overseas room (or pre-warming when the user opens a followed overseas tab), PureLive races the **top 5 region-matched candidates** in parallel against that platform's lightweight probe URL (`timeout = 3000 ms`):
  - Verifies HTTP 200/204/301 (immediately disqualifies HTTP 403 Cloudflare block, 451 geo-block, 429 datacenter IP ban, TLS reset).
  - Records real **Site TTFB (`ttfbMs`)**.
- Optional **Micro-Bandwidth Test** (triggered on manual "测速选优" or when user enables "高码率测速"): downloads a 256 KB chunk over the top 3 unlocked candidates (time-capped at 1.5 s) to compute sustained `throughputMbps`.

### Stage 3: Composite Scoring, Sticky Hysteresis & Real-Time Failover

For each unlocked candidate node `n` on platform `s`:

```text
Score(n, s) = 0.40 * LatencyScore(n)
            + 0.35 * BandwidthScore(n)
            + 0.15 * GeoAffinity(s, n)
            + 0.10 * Stability(n)
            - Penalty(n, s)
```

Where:
- `LatencyScore(n) = clamp(1 - (ttfbMs - 40) / 960, 0, 1)`
- `BandwidthScore(n) = clamp(throughputMbps / 16.0, 0, 1)` (defaults to `0.65` before bandwidth probe, then updated continuously from `mpv` real playback throughput)
- `GeoAffinity(s, n) in {1.0 (primary region), 0.7 (secondary), 0.4 (other)}`
- `Stability(n) = EMA(alpha=0.3, 24h successRate)`
- `Penalty(n, s)`: `+0.35` per recent connect failure or playback stall on `(n, s)` with exponential cooldown (`60s -> 180s -> 600s`).

### Anti-Flapping Hysteresis & Seamless Auto-Failover Rules

1. **Sticky Active Playback**: Once a room is playing smoothly on node `A`, PureLive **never interrupts playback** to switch to node `B` even if `B` tests 15 ms faster in the background.
2. **Automatic Failover Triggers**:
   - Room detail / play-URL fetch fails with network error, timeout (> 4 s), or HTTP 403/451; OR
   - `mpv` reports **>= 2 rebuffer events inside 30 seconds** or a continuous stall **> 6 seconds**.
3. **Failover Execution**:
   - Applies penalty to node `A` for site `s`, promotes highest-scoring healthy standby node `B` (already warm in candidate list -> < 150 ms switch latency).
   - Updates `SmartProxyPolicy` route & switches outbound tag via local loopback Clash API (`PUT /proxies/site-{s}`) without restarting the core process.
   - Triggers clean `LiveRoomController` stream reload + Danmaku `LiveSocket` reconnect.
   - Displays a subtle `LiveIsland` capsule ("节点已自动切换：Tokyo-02 (46 ms)" with "还原" / "锁定" quick action).
4. **Loop Guard**: At most **3 automatic failovers per room per 2 minutes**; if all candidates fail, surfaces an actionable inline status card ("订阅节点均不可达该平台 — 重新测速 / 临时直连 / 切换订阅").

---

## 7. Core Dart Interfaces (Level-4 Contract)

```dart
/// Integration point with existing packages/live_net/lib/src/proxy.dart
final class SmartProxyPolicy implements ProxyPolicy {
  SmartProxyPolicy({
    required this.selector,
    required this.fallbackAppProxy,
    required this.siteRules,
  });

  final LiveNodeSelector selector;
  final ProxyPolicy fallbackAppProxy;
  final SiteProxyRuleStore siteRules;

  @override
  ProxyRoute routeFor(String site, Uri url) {
    // Loopback addresses and local LAN servers always bypass proxy.
    if (isLoopbackHost(url.host)) return const DirectRoute();

    final rule = siteRules.ruleFor(site);
    return switch (rule.mode) {
      SiteRouteMode.direct => const DirectRoute(),
      SiteRouteMode.manualFallback => fallbackAppProxy.routeFor(site, url),
      SiteRouteMode.autoBest || SiteRouteMode.pinnedRegion || SiteRouteMode.pinnedNode =>
        selector.activeLoopbackRouteFor(site) ?? fallbackAppProxy.routeFor(site, url),
    };
  }
}

/// Pluggable execution backend (Built-in sing-box, Clash API Bridge, or Local Relay).
abstract interface class ProxyCoreDriver {
  ProxyDriverKind get kind;
  bool get isRunning;

  Future<void> start({required List<ProxyNode> nodes, required Map<String, String> initialSiteSelections});
  Future<void> reloadNodes(List<ProxyNode> nodes);
  Future<int?> probeNodeDelay(String nodeId, {required Uri probeUrl, Duration timeout});
  Future<void> selectNodeForSite(String siteBucket, String nodeId);
  HttpProxyRoute? loopbackRouteForSite(String siteBucket);
  Future<void> stop();
}
```

### Dual-Policy Consistency (`SettingsProxyPolicy` + `PlaybackProxyPolicy`)

Existing `apps/pure_live/lib/app/platforms.dart` separates `SettingsProxyPolicy` (API/Danmaku/Images/WebView) and `PlaybackProxyPolicy` (mpv video + FFmpeg recording). Under **Subscription Auto-Route Mode**:
- Both policies delegate to the **same `SmartProxyPolicy`** so API authentication tokens, playback URLs (often IP-bound by Twitch/YouTube/Kick/SOOP), Danmaku WebSockets, and FFmpeg recordings all exit from the **exact same winning node IP**, preventing IP-mismatch 403 errors on signed HLS/FLV playlists.
- Legacy manual settings (`Settings.enableAppProxy`, `Settings.enableProxy`, `Settings.proxyHost`, `Settings.proxyPort`) remain 100% intact when the user chooses `Manual Proxy Mode`.

---

## 8. UI/UX Design (PureLive v6.1 Pillars Compliant)

1. **Settings -> 网络与连接 -> 代理与节点订阅 (`/proxy_subscriptions`)**:
   - Top `LiveSlidingSegmentBar`: `[关闭直连 | 订阅智能分流 | 本地软件/手动]`
   - **Subscription Cards**: Subscription name, protocol count badge (`VLESS 18 · HY2 12 · Trojan 6`), traffic bar (`已用 42.3 GB / 200 GB · 剩 19 天`), one-tap refresh & edit actions.
   - **Quick Import Bar**: `[导入订阅链接]`, `[从剪贴板识别 (v2ray/Clash)]`, `[扫码/文件导入]`, `[探测本机 v2ray/Clash]`.
   - **Platform Split-Routing List**: Grouped into `海外平台 (默认自动最优)` and `国内平台 (默认直连)`, each row displaying live active node + latency badge (`Twitch · SG-02 · 48ms`) and tapping into a `LiveSubTrayShell` rule editor (`自动最优` / `限定地区` / `固定节点` / `直连`).
2. **In-Room Quick Switch (Zero Nested Dialogs)**:
   - Shown only when the active room is routed through a proxy (or fails with network timeout):
   - Compact row inside `RoomMenuPanel` (`节点线路 · JP Tokyo-02 · 42ms`), pushing a single-shell `LiveSubTrayShell` sub-page with:
     - One-tap "重新选最快节点"
     - Top-N nodes sorted by score for the current platform (showing region flag, protocol tag, TTFB ms, unlock checkmark)
     - Per-room action: "仅本平台锁定此节点" / "恢复自动选优" / "本平台改直连"
   - Auto-failover feedback uses `LiveIsland` capsule without covering video controls.

---

## 9. Security, Privacy & Backup Boundaries

- **Zero Plaintext Credential Leaks**: Subscription URLs (frequently embedding secret tokens), node UUIDs, passwords, Reality keys, and Clash API secrets are stored exclusively inside `LiveStore.secrets` (`SecretStore`), stripped from `LogService`, crash reports, and diagnostics exports.
- **Loopback-Only Binding**: All local inbounds and Clash control API sockets bind strictly to `127.0.0.1` with a per-launch random 32-byte Bearer secret on the control API.
- **Safe Remote Fetch**: Subscription HTTP downloads reject non-`http(s)` schemes, cap response size at 4 MB, enforce 10 s timeout, and reject redirects to private/link-local IPs unless explicitly configured by the user.
- **Backup Policy**: Plaintext WebDAV/local backups export site split-routing preferences only; subscription URLs & node secrets require explicit encrypted backup opt-in (matching existing cookie secret rules).

---

## 10. Phased Implementation Roadmap

| Phase | Deliverable | Package / Layer | Verification Gate |
| --- | --- | --- | --- |
| **Phase 1** | `packages/live_proxy` parsers (v2ray Base64/URI, Clash YAML, sing-box JSON, SIP008), region/noise classifier, `SmartProxyPolicy`, `NodeScorer`, `LiveNodeSelector` | Pure Dart (`packages/live_proxy`) | 100% pure Dart unit tests + fixture corpus |
| **Phase 2** | `LocalRelayDriver` (auto-detect v2rayNG `:10809`, Clash `:7897`, sing-box `:2080`) + `ClashApiBridgeDriver` (`:9090` full auto-probe & switching) + Settings & Room UI | `packages/live_proxy` + `apps/pure_live` | 0 MB APK bloat; widget + mock Clash API server integration tests |
| **Phase 3** | Built-in `SingBoxLoopbackDriver` (desktop child process + Android JNI `libbox.aar` / optional ABI-split core) for standalone zero-external-app subscription execution + per-platform multi-port routing | `apps/pure_live` native bridge (`android/`, `windows/`, `macos/`, `linux/`) | Real-device Android 17 (Redmi) test alongside active v2rayNG (`VpnService` coexistence) + Multi-View 4-platform split routing |
| **Phase 4** | Live `mpv` rebuffer telemetry feedback into `LiveNodeSelector` + automatic mid-stream failover with `LiveIsland` notification | `packages/live_player` + `apps/pure_live` | Simulated stall / 403 failover integration tests |
