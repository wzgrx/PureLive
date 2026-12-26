# `packages/live_proxy`

Pure-Dart VPN/proxy subscription parser, local proxy client discovery/bridge, live-stream-aware node scorer, and site-level smart routing policy.

## Responsibility

- Parse v2rayN/v2rayNG Base64/URI (`vless` Reality/XTLS, `vmess`, `trojan`, `ss` SIP002 & legacy, `hysteria2`/`hy2`, `tuic`, `wg`, `http`, `socks5`), Clash/Mihomo YAML, sing-box JSON, and SIP008 subscriptions plus `Subscription-Userinfo`.
- Auto-discover local proxy clients (`v2rayNG :10809`, `Clash/Mihomo :7897/:7890 + :9097/:9090`, `sing-box :2080`), bridge live node switching via Clash External Controller REST API, and emit zero-TUN sing-box loopback configs.
- Route 34 live platforms + IPTV + opt-in translation endpoints (`direct` / `auto_best` / `pinned`) with sticky hysteresis, 3-stage media-probe scoring, and atomic failover with loop protection.

## Dependency Rules

- **Allowed `live_*` deps**: `live_core`, `live_net` (`tools/gate/check_deps.py`).
- **Forbidden**: Any Flutter SDK dependency (`packages/live_proxy` MUST remain pure Dart; never requires Android `VpnService` or TUN).

## Core Entrypoints

- `lib/live_proxy.dart` — public barrel export.
- `lib/src/parsers/subscription_parser.dart` & `subscription_fetcher.dart` — unified multi-format subscription import.
- `lib/src/drivers/proxy_core_driver.dart` — `LocalClientDiscovery`, `LocalRelayDriver`, `ClashApiBridgeDriver`.
- `lib/src/engine/live_node_selector.dart` & `site_routing_defaults.dart` — `LiveNodeSelector`, `SmartProxyPolicy`, 34-platform routing defaults.

## Architecture

- Blueprint: [`docs/architecture/PROXY_SUBSCRIPTION_ARCHITECTURE.md`](../../docs/architecture/PROXY_SUBSCRIPTION_ARCHITECTURE.md)
