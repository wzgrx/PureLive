# `packages/live_net`

Pure-Dart networking foundation: HTTP/1.1, HTTP/2, WebSocket transport, proxy routing, cookie injection, throttling, and test mocks.

## Responsibility

- Define the unified `LiveHttp` / `LiveRequest` / `LiveResponse` / `LiveSocket` interfaces used across all adapters.
- Implement `dart:io` HTTP/1.1 (`io_http.dart`), HTTP/2 (`http2_http.dart`), dynamic `ProxyPolicy`, `CookieVault`, Brotli decoding, and request racing/throttling.
- Provide deterministic fake HTTP/WebSocket helpers in `lib/testing.dart` for offline tests.

## Dependency Rules

- **Allowed `live_*` deps**: NONE (bottom leaf of the workspace dependency DAG).
- **Forbidden**: ANY Flutter SDK dependency and ANY dependency on another `live_*` package.

## Core Entrypoints

- `lib/live_net.dart` — public barrel export.
- `lib/testing.dart` — offline fake HTTP/socket test doubles.
- `lib/src/live_http.dart`, `lib/src/request.dart`, `lib/src/response.dart` — core transport contracts.
- `lib/src/io_http.dart` & `lib/src/http2_http.dart` — concrete HTTP clients.
- `lib/src/proxy.dart` & `lib/src/cookies.dart` — per-request proxy routing and cookie vault contracts.
- `lib/src/socket.dart` — WebSocket transport abstraction.
- `lib/src/codec/brotli.dart` — pure-Dart Brotli decompression.

## Key Invariants

- Proxy and cookie policies are evaluated per request so settings changes take effect immediately without rebuilding clients.

## Test & Verification

```bash
(cd packages/live_net && dart test)
```
