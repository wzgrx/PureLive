# E02.17 小红书 Catbus 签名对齐

2026-12-01：小红书游客链路从旧的简化签名改为 Catbus 的字节级实现。此前线上表现是 `login/activate` 返回 HTTP 200 + `{"success":false,"code":-1}`，随后直播接口 406；补重试、补 `x-s-common`、只换 Android 原生 TLS 都无效，根因是 `x-s` 的 MNS 载荷和签名用的 query 不对。

本次只替换签名、游客激活、直播 HTTP 请求和 RWP 弹幕；播放地址解析、多码率、FLV 拉流保留 Pure Live 现有实现，不跟随 Catbus。没有引入 QuickJS、WebView 或 Chrome TLS，原因是 Catbus 的完整安全链和浏览器 TLS 经隔离实验并非本次 `code:-1` 的必要条件，实际修复点是算法和签名输入。

## 范围

- 包括：`packages/live_core/lib/src/sites/xiaohongshu/xiaohongshu_sign.dart`、`xiaohongshu_room_api.dart`、`xiaohongshu_identity.dart`；`packages/live_danmaku/lib/src/sites/xiaohongshu.dart`；Android 原生 HTTP 白名单里的 `as.xiaohongshu.com`。
- 不包括：播放地址解析、码率切换、FLV 拉流（保留原实现）；Catbus 的网页导航、安全脚本完整链、`webprofile`/`gid`、登录账号、私信、发言和礼物。

## 对齐结果

| 项 | Catbus | 本次实现 |
|---|---|---|
| `x-s` 三档 | 0101 / 0201 / 0301，MNS keystream、base58、DSF、XXTEA | 逐字节移植，0101 激活和 0301 房间有 golden 向量 |
| `x-s-common` | `s0,s1,x0..x12`，含真实 `b1` | 相同字段顺序；`x8` 在 b1 为空时是 `null` |
| `b1` | RC4 `xhswebmplfbt`、自定义 base64、19 字段快照 | 相同；用 `reference_profile.json` 的 `selectedGlobalNames` |
| 游客激活 | 0101、`envConst=1335`、尾串 `f952…`、空 `b1`、X25519 + SSK | 相同 |
| 直播接口 | `liveGet`：`referer`、`xy-common-params`、`x-t`、`x-s-common`、可选的 `x-ratelimit-meta`、`accept`、`x-s`、UA、编码、语言、Cookie、Origin、priority、`sec-fetch-*` | 相同顺序；分类和广场也走 `liveGet` |
| 房间 query | `room_id`、`request_user_id`、`source=web_live`、`client_type=1` 按插入顺序 | 相同，签名对真实 query string |
| `squarefeed` | `extra_info` 的 `:` `,` 保持可读 | 相同 |
| `backup_urls` | Catbus 只取 `backup_urls[0]` 兜底 | 每一行的 `backup_urls` 全部校验后逐条成为独立线路，主地址在前，无效和重复的丢弃 |
| `celestial/lt` | businessGet，`c_device_id` 插在 `x-xray-traceid` 后 | 相同 |
| RWP | WSS 带 Origin/UA/Cookie；握手、注册 room、加入、30 秒 `{"v":1,"t":0}` | 握手业务号三项相同；心跳改为只发 `t=0` |

## 未照搬

- Catbus 的完整游客安全链（`p/pj`、`redcaptcha`、`sem_sdk`、`ds`、`sbtsource`、`seccallback`、`websectiga`、`webprofile`/`gid`）没有移植。隔离实验里分别跳过安全初始化、`webprofile`、首页导航、换随机 X25519 公钥，激活仍成功，说明这条链不是当前接口的前置条件。
- 没有引入 QuickJS。`seccallback` 下发的 JS 要执行才能得到 `websectiga`，Pure Live 目前不需要这个 cookie。
- RWP 只注册 `room`，不注册 `im`。Pure Live 只读公开弹幕，不接私信；多注册一项会多一条无用的 protobuf 通道。
- 风控码没有完整映射成 Catbus 的错误分类；现有 `406` / `-101` 仍按“游客会话失效，重激活一次”处理。

## 验证

- `xiaohongshu_sign_test.dart`：两组 golden 向量（0101 激活、0301 房间）逐字节一致。
- `xiaohongshu_room_api_test.dart`：13 个测试通过，覆盖激活、重试、房间、分类、广场、`lt`。
- `xiaohongshu_test.dart`：12 个测试通过。
- 云主机真实网络：分类、广场、`lt` 返回 200；房间 `570565926808591739` 连续多次 `live=true`、观看数约 3700。
- Android host 白名单测试通过；未构建 APK，云主机没有 Android SDK，也没有真机。

## 相关

- [E02.16 小红书游客目录和会话](../E02.16-小红书游客目录和会话/README.md)
- [D01.38 小红书游客弹幕](../../../D-弹幕/D01-平台弹幕协议/D01.38-小红书游客弹幕/README.md)
- 参考实现：`https://github.com/cv-cat/catbus`（只用于核对签名和请求顺序，独立实现）

## 5.8.0 构建5152交付收尾（D-102）

程序源码「137555c765e51bacd13920c973f1b38df936f47d」，源树「f574ff9dde9b38b5b03842767cd8a82cbd58d04f」，源码PR https://github.com/wzgrx/PureLive/pull/305 已普通合并到「68c75ff05cfef7ecbed5c1bde98971a46682fcb3」，合并树与冻结树一致。应用版本5.8.0、构建5152、独立标签「v5.8.0+5152」；版本日历2026-12-03，实际验收时间见凭据。

关注卡片的主播名称独占文字行，时长不再挤压名称；封面布局的时长放封面底部，紧凑布局另起一行。外观设置支持时长显示开关及不滚动/主播名称/已播时长三选一，默认不显示时长且不滚动；仅溢出时滚动，隐藏显示项保留选择，减少动画时保持静态，移动端和桌面端分别保存并支持备份。

本构建正式版本 https://github.com/wzgrx/PureLive/releases/tag/v5.8.0+5152 已由实际public/latest读回确认。本轮完整14成员源码门禁、同源十包与校验文件、匿名完整字节和SHA256、正常客户端、卡片设置与备份、Apple和五平台原生文件/中断录制、Linux音频均要求本轮实际新证据。未变的原功能或游客场景可按逐路径空diff与SHA256相等的独立证明继承，原凭据保留原实跑源码，未伪装成本轮重新运行。具体值和日志哈希保存在新构建的验收凭据中，不沿用旧精确分类数或音频频率。

此前35条issue的评论GET正文/关闭GET状态和8项贡献合并继续作为独立历史证据保留，以实际祖先关系及文件哈希关联本源码；本次不重复评论、关闭或合并。#285仅原补充评论，#96维持拒绝。

旧更新源PR https://github.com/wzgrx/pure_live/pull/49 已实际合并，两个canonical JSON匿名读回哈希与本轮payload一致。全部旧历史条目保持内容及顺序；旧门禁仅按本轮两JSON精确输入的六项历史失败比较记录，限定授权不扩展到其他版本或现代完整14门禁。

原电视/Windows显卡多屏、Apple M5发热、Linux原GPU/驱动/Wayland与真实账号仍保留原场景复验。软件/模拟或诊断证据不写作原设备或真实账号通过；功能任务维持待真机。

本节由公开交付证明生成。现代元数据提交前仍必须生成文档索引、核对仅元数据差异并通过完整14门禁；本计划不创建该未来门禁或合并的成功标记。
