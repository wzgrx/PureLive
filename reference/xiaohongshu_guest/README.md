# Xiaohongshu guest / WebView reference

This is a read-only snapshot of the Xiaohongshu visitor code that commit
`562b12de` ("小红书接口全部移到纯 HTTP API") removed when the platform moved to
`XiaohongshuRoomApi`. It is kept for reference only: nothing here is imported,
registered, compiled into an app, or run by tests.

Snapshot parent: `562b12de^`. Files:

| File | What it did |
| --- | --- |
| `packages/live_core/lib/src/sites/xiaohongshu/xiaohongshu_guest.dart` | Old `XiaohongshuGuest` interface and RWP identity; now represented by `xiaohongshu_identity.dart` and `XiaohongshuRoomApi` |
| `apps/pure_live/lib/platform/xiaohongshu_guest.dart` | Flutter WebView implementation (`WebViewXiaohongshuGuest`, `InAppXiaohongshuGuestBrowser`) |
| `apps/pure_live/android/.../XiaohongshuGuestChannel.kt` | Android isolated-profile WebView channel |
| `apps/pure_live/test/platform/xiaohongshu_guest_test.dart` | Old Flutter tests |
| `packages/live_core/test/sites/xiaohongshu_guest_test.dart` | Old core contract tests |
| `apps/pure_live/test/native/xhs_visibility_smoke.dart` | Old on-device visibility smoke script |

The live app now uses `XiaohongshuRoomApi`: a pure-Dart Catbus signing port over
HTTP, with the RWP socket taking its identity from the same API. These files
depend on classes and injection points that no longer exist on the current
branch, so copying them back requires re-reading the current
`XiaohongshuSite` / `XiaohongshuDanmakuConnection` wiring rather than restoring
the old bootstrap verbatim.

To compare with the current implementation:

- `packages/live_core/lib/src/sites/xiaohongshu/xiaohongshu_identity.dart`
- `packages/live_core/lib/src/sites/xiaohongshu/xiaohongshu_room_api.dart`
- `packages/live_core/lib/src/sites/xiaohongshu/xiaohongshu_site.dart`


维护者整合：本目录保留原贡献的历史快照，不参与编译。生产中的通用隔离浏览器、Android资料区/进程与取消清理仍在apps/pure_live/platform及Android主源码维护，服务小红书普通视频、TikTok、抖音与快手；不能随直播HTTP路径一起删除。直播浏览器接口作为明确的兼容能力保留。
