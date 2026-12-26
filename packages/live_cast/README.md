# `packages/live_cast`

Pure-Dart DLNA/UPnP casting library: SSDP renderer discovery, XML device description parsing, and AVTransport SOAP control.

## Responsibility

- Discover local DLNA MediaRenderer devices over multicast SSDP (`ssdp.dart`, `discovery.dart`).
- Parse UPnP device and AVTransport service descriptions (`description.dart`, `renderer.dart`).
- Drive playback (`SetAVTransportURI`, `Play`, `Pause`, `Stop`, `Seek`, volume) via SOAP (`soap.dart`, `controller.dart`).

## Dependency Rules

- **Allowed `live_*` deps**: NONE (pure `dart:io` leaf package).
- **Forbidden**: ANY Flutter SDK dependency and ANY dependency on another `live_*` package.

## Core Entrypoints

- `lib/live_cast.dart` — public barrel export.
- `lib/src/controller.dart` — high-level casting session controller and dialog state logic.
- `lib/src/discovery.dart` & `lib/src/ssdp.dart` — SSDP multicast search and response parsing.
- `lib/src/description.dart` & `lib/src/renderer.dart` — UPnP XML description parser and renderer model.
- `lib/src/soap.dart` & `lib/src/http.dart` — SOAP envelope/XML escaping and injectable HTTP client.
- `lib/src/failure.dart` — structured casting failure taxonomy.

## Key Invariants

- Sockets and HTTP clients MUST remain injectable so all unit tests run offline without touching the LAN.

## Test & Verification

```bash
(cd packages/live_cast && dart test)
```
