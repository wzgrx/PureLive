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
