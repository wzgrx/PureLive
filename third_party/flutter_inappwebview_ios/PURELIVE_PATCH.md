# Private visitor cookie scope

Upstream: flutter_inappwebview_ios 1.2.0-beta.3, the already-resolved pub.dev source. LICENSE retained.

Only WebViewChannelDelegate.swift changes: add pureLivePrivateCookies before the upstream method enum. It requires the addressed view's nonpersistent data store and current TikTok page; it returns only domain/path/expiry-applicable cookies for the fixed public transport targets. It never calls MyCookieManager or WKWebsiteDataStore.default. Every existing method remains unchanged.

Upstream native file SHA256: 07fcba7c30cb293d869ac2078a307b5951f7473faf545ced1e47656253054bba
Patched native file SHA256: b132d08d74e978095f211fcf89f47d7441e38b3f3f48921f77298a1fa2ec4b4d

The caller disposes the same finite page on success, failure, timeout and cancellation. Values are ephemeral transport capabilities, never persisted or logged.
