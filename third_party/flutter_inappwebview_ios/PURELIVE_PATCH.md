# Private visitor cookie scope

Upstream: flutter_inappwebview_ios 1.2.0-beta.3, the already-resolved pub.dev source. LICENSE retained.

Only WebViewChannelDelegate.swift changes: add pureLivePrivateCookies before the upstream method enum. It requires the addressed view's nonpersistent data store and current TikTok page; it returns only domain/path/expiry-applicable cookies for the fixed public transport targets. It never calls MyCookieManager or WKWebsiteDataStore.default. Every existing method remains unchanged.

Upstream native file SHA256: 07fcba7c30cb293d869ac2078a307b5951f7473faf545ced1e47656253054bba
Patched native file SHA256: ae7e772486d9759837f84fa550ed45d0c149f25dd8040597951c60c0f56f02a6

The caller disposes the same finite page on success, failure, timeout and cancellation. Values are ephemeral transport capabilities, never persisted or logged.

Foundation URL.path strips a trailing slash. Fixed public transport path validation and Cookie path matching use URLComponents.percentEncodedPath. The native Apple workflow executes tools/release/check_apple_guest_paths.py against the exact production expression and all three transport paths, including a legacy failure control.
