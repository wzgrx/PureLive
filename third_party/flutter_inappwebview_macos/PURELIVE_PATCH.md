# Private visitor cookie scope

Upstream: flutter_inappwebview_macos 1.2.0-beta.3, the already-resolved pub.dev source. LICENSE retained.

Only WebViewChannelDelegate.swift changes: add pureLivePrivateCookies before the upstream method enum. It requires the addressed view's nonpersistent data store and current TikTok page; it returns only domain/path/expiry-applicable cookies for the fixed public transport targets. It never calls MyCookieManager or WKWebsiteDataStore.default. Every existing method remains unchanged.

Upstream native file SHA256: ec51115d37e70ce80fc00dba699441fc176d7c172ad91ab67ac87906b3921c77
Patched native file SHA256: 6f944ed5e9f16d1697288736c12462f6d902c8ea1ccd1a776c8bc3f4f0bb3aa0

The caller disposes the same finite page on success, failure, timeout and cancellation. Values are ephemeral transport capabilities, never persisted or logged.

Foundation URL.path strips a trailing slash. Fixed public transport path validation and Cookie path matching use URLComponents.percentEncodedPath. The native Apple workflow executes tools/release/check_apple_guest_paths.py against the exact production expression and all three transport paths, including a legacy failure control.
