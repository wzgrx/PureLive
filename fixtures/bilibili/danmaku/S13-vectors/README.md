# S13 弹幕向量（合成）

录制样本 `S13-live` 里没有醒目留言、`p_is_ack`、登录后的完整昵称，也没有畸形帧，这里用合成的 WebSocket 消息补上，所以没有 `meta.json`。

- `frames.jsonl` 和 `expected.json` 为冻结的离线对照向量：每一行是一条收到的消息，`vector` 是它所属的向量名；同一个向量的消息按序喂给同一会话实例。
- 消息的形状照 `S13-live` 的 `DANMU_MSG`；醒目留言照 `fixtures/bilibili/S06-live` 里 `super_chat_info.message_list[0]` 的字段，用户、头像、`token` 是合成的。
- brotli（protover 3）合成向量独立存放在 `../S13-brotli-vectors`，本目录仅覆盖未压缩与 zlib 向量。
- 对照测试：`packages/live_danmaku/test/sites/bilibili_test.dart`。
