# E02.19 小红书表情解析

> 2026-12-02。小红书把官方表情写成 `[微笑R]`、`[吐舌头H]` 这样的文本代码；这次把所有官方表情下载成离线 WebP，并在聊天气泡里按代码渲染。

## 解析

- 小红书 `customData.desc` 原样保留代码，弹幕层不做替换；应用使用现有的 `EmoteTable` / `chatSegments` 机制解析。
- 官方详情接口 `https://edith.xiaohongshu.com/api/im/redmoji/detail` 返回 `image_name` 和 `image`。`image_name` 就是聊天里的代码，`image` 是 CDN 原图。
- `assets/emo/json/xiaohongshu.json` 以代码为键：`url` 填官方 CDN 原链，`local_file` 保留 CDN 文件名（含原扩展名）。聊天优先用本地文件，缺图时才回落到该 URL。
- `EmoteLibrary.platforms` 加入小红书；命中的代码变成 `ChatEmoteSegment`，未收录的代码保持文本。

## 素材与压缩

下载器在 `tools/emoji/xhs`：

```sh
cd tools/emoji/xhs
npm install
npm run build
```

- 每次构建先请求官方详情接口，取全部 `tabs[].collection[].emoji[]`，再逐张下载。
- **不改名**：本地文件直接使用 CDN 路径的文件名，扩展名也不改。PNG/JPEG 经 sharp 转成 WebP 字节后仍写回 `.png`/`.jpg` 文件名；已经是 WebP 的原样保留。
- PNG/JPEG 缩到宽 128（不放大），WebP 质量 80。
- GIF 先保存原始源图到 `tools/emoji/xhs/sources/`（文件名不变）；压缩成动图 WebP 后写回同名 `.gif`，质量 72、循环播放。输出帧数必须与源 GIF 完全一致，不一致则放弃 WebP，同名文件改回原始 GIF 字节，聊天里仍能正常播放。
- 官方当前返回 166 条表情，165 张 PNG + 1 张 WebP，没有 GIF；166 个代码对应 166 张图，0 失败，素材共 1.1 MB。
- GIF 分支用 `tools/emoji/xhs/test.mjs` 的三帧 GIF 固件验证；真实帧数比较写在 `sameFrameCount`，不一致分支会保留原图。

## 验证

- `live_danmaku` 全量 1751 个测试通过；emoji 专项 9 个。
- `EmoteLibrary` 测试断言小红书 166 个代码、`[微笑R]` 指向官方 CDN 文件名，并检查每个代码的本地文件存在。
- 页面测试受本机缺少 Linux C 编译器/媒体原生依赖阻塞，未在云主机运行；相关文件通过 `dart analyze --fatal-infos`。
