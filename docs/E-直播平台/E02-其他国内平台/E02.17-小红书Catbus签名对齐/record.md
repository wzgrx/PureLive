# 开发记录

2026-12-01：修复小红书游客激活 `code:-1`。旧实现只有简化 `x-s`，而且房间签名把 query Map 当 JSON body 参与签名；新实现按 Catbus 的 `mns.js` / `sign.js` / `xs_common.js` 做纯 Dart 字节级移植。

过程：

1. 从 Catbus `sign.js` 生成固定输入 golden 向量，逐字节对比 Dart 输出。
2. `mns0101` 的 `x3` 前缀正确但后段不同，定位为 `_keystream` 只复制了 base64 前缀；换成完整 2732 字符后一致。
3. `mns0301` 仍不同，定位为 GET 的 `api` 必须包含 query，`md5Url` 也哈希含 query 的路径；修正后一致。
4. `b1` 的 `x82` 误用旧常量，换成 `reference_profile.json` 的 `selectedGlobalNames` 后与 Node 输出逐字节一致。
5. 激活改为 Catbus 的 activate profile：`envConst=1335`、尾串 `f952…`、空 `b1`；新增 `ds` 请求、X25519 协商、AES-GCM 解 `ssk`。
6. 分类和广场从 businessGet 改为 liveGet，`referer` 用首页，`xy-common-params` 插在 referer 后；房间保留 `x-ratelimit-meta`。
7. `pullConfig` 每行的 `backup_urls` 全部加入播放线路：逐个按 CDN/`/live/` 规则校验，主地址在前，重复地址按 codec、质量和 URL 去重。Catbus 只取第一条兜底，Pure Live 保留全部。
8. RWP 心跳去掉 `state sync` 和 `viewerHeart`，只保留 30 秒 `{"v":1,"t":0}`，与 Catbus `connectPush` 一致。

保留：播放地址解析、多码率、FLV 拉流。

未做：完整安全脚本链、`websectiga`、`webprofile`/`gid`、QuickJS、Chrome TLS。隔离实验证明激活与直播接口不依赖这些；本次没有引入重依赖。

验证：golden 2/2、room API 13/13、danmaku 12/12、Android host 1/1；真实网络分类、广场、`lt`、房间均 200。`dart analyze` 对改动的小红书文件无问题。

## 5.8.0 构建5152交付收尾（D-102）

程序源码「137555c765e51bacd13920c973f1b38df936f47d」，源树「f574ff9dde9b38b5b03842767cd8a82cbd58d04f」，源码PR https://github.com/wzgrx/PureLive/pull/305 已普通合并到「68c75ff05cfef7ecbed5c1bde98971a46682fcb3」，合并树与冻结树一致。应用版本5.8.0、构建5152、独立标签「v5.8.0+5152」；版本日历2026-12-03，实际验收时间见凭据。

关注卡片的主播名称独占文字行，时长不再挤压名称；封面布局的时长放封面底部，紧凑布局另起一行。外观设置支持时长显示开关及不滚动/主播名称/已播时长三选一，默认不显示时长且不滚动；仅溢出时滚动，隐藏显示项保留选择，减少动画时保持静态，移动端和桌面端分别保存并支持备份。

本构建正式版本 https://github.com/wzgrx/PureLive/releases/tag/v5.8.0+5152 已由实际public/latest读回确认。本轮完整14成员源码门禁、同源十包与校验文件、匿名完整字节和SHA256、正常客户端、卡片设置与备份、Apple和五平台原生文件/中断录制、Linux音频均要求本轮实际新证据。未变的原功能或游客场景可按逐路径空diff与SHA256相等的独立证明继承，原凭据保留原实跑源码，未伪装成本轮重新运行。具体值和日志哈希保存在新构建的验收凭据中，不沿用旧精确分类数或音频频率。

此前35条issue的评论GET正文/关闭GET状态和8项贡献合并继续作为独立历史证据保留，以实际祖先关系及文件哈希关联本源码；本次不重复评论、关闭或合并。#285仅原补充评论，#96维持拒绝。

旧更新源PR https://github.com/wzgrx/pure_live/pull/49 已实际合并，两个canonical JSON匿名读回哈希与本轮payload一致。全部旧历史条目保持内容及顺序；旧门禁仅按本轮两JSON精确输入的六项历史失败比较记录，限定授权不扩展到其他版本或现代完整14门禁。

原电视/Windows显卡多屏、Apple M5发热、Linux原GPU/驱动/Wayland与真实账号仍保留原场景复验。软件/模拟或诊断证据不写作原设备或真实账号通过；功能任务维持待真机。

本节由公开交付证明生成。现代元数据提交前仍必须生成文档索引、核对仅元数据差异并通过完整14门禁；本计划不创建该未来门禁或合并的成功标记。
