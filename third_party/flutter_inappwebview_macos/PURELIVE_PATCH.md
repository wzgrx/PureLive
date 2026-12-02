# Private visitor cookie scope

Upstream: flutter_inappwebview_macos 1.2.0-beta.3, the already-resolved pub.dev source. LICENSE retained.

Only WebViewChannelDelegate.swift changes: add pureLivePrivateCookies before the upstream method enum. It requires the addressed view's nonpersistent data store and current TikTok page; it returns only domain/path/expiry-applicable cookies for the fixed public transport targets. It never calls MyCookieManager or WKWebsiteDataStore.default. Every existing method remains unchanged.

Upstream native file SHA256: ec51115d37e70ce80fc00dba699441fc176d7c172ad91ab67ac87906b3921c77
Patched native file SHA256: 8c6812c12897e79265c43f989bd170c1dc33a56c8c5fabba7d280d09920ffe28

The caller disposes the same finite page on success, failure, timeout and cancellation. Values are ephemeral transport capabilities, never persisted or logged.
