# S13 brotli 向量（合成）

protover 3（Brotli）的合成向量，M5.F（附录 B-3）补上：录制样本 `S13-protover3` 里的包都是服务端正常压缩的，这里补上分帧的各种组合和坏流，所以没有 `meta.json`。

- `frames.jsonl` 和 `expected.json` 为冻结的离线对照向量（格式同 `S13-vectors`）：每一行是一条收到的消息，`vector` 是它所属的向量名；同一个向量的消息按序喂给同一会话实例。
- Brotli 流用未压缩的元块写成（`_brotliStream`，RFC 7932 第 9.2 节，最简单的合法编码），参考解码器（Python `brotli` 1.2.0）能解开每一个合法的流、拒绝坏流。
- 合法的流由 `packages/live_net` 的 `brotliDecode` 解码；坏流 `brotli-corrupt` 按协议容错判定为抛错并丢弃该条损坏载荷，不阻塞后续消息。
- 对照测试：`packages/live_danmaku/test/sites/bilibili_test.dart`。
