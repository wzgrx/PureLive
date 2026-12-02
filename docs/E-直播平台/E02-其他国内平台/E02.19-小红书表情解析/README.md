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

## 5.8.0 构建5152交付收尾（D-102）

程序源码「137555c765e51bacd13920c973f1b38df936f47d」，源树「f574ff9dde9b38b5b03842767cd8a82cbd58d04f」，源码PR https://github.com/wzgrx/PureLive/pull/305 已普通合并到「68c75ff05cfef7ecbed5c1bde98971a46682fcb3」，合并树与冻结树一致。应用版本5.8.0、构建5152、独立标签「v5.8.0+5152」；版本日历2026-12-03，实际验收时间见凭据。

关注卡片的主播名称独占文字行，时长不再挤压名称；封面布局的时长放封面底部，紧凑布局另起一行。外观设置支持时长显示开关及不滚动/主播名称/已播时长三选一，默认不显示时长且不滚动；仅溢出时滚动，隐藏显示项保留选择，减少动画时保持静态，移动端和桌面端分别保存并支持备份。

本构建正式版本 https://github.com/wzgrx/PureLive/releases/tag/v5.8.0+5152 已由实际public/latest读回确认。本轮完整14成员源码门禁、同源十包与校验文件、匿名完整字节和SHA256、正常客户端、卡片设置与备份、Apple和五平台原生文件/中断录制、Linux音频均要求本轮实际新证据。未变的原功能或游客场景可按逐路径空diff与SHA256相等的独立证明继承，原凭据保留原实跑源码，未伪装成本轮重新运行。具体值和日志哈希保存在新构建的验收凭据中，不沿用旧精确分类数或音频频率。

此前35条issue的评论GET正文/关闭GET状态和8项贡献合并继续作为独立历史证据保留，以实际祖先关系及文件哈希关联本源码；本次不重复评论、关闭或合并。#285仅原补充评论，#96维持拒绝。

旧更新源PR https://github.com/wzgrx/pure_live/pull/49 已实际合并，两个canonical JSON匿名读回哈希与本轮payload一致。全部旧历史条目保持内容及顺序；旧门禁仅按本轮两JSON精确输入的六项历史失败比较记录，限定授权不扩展到其他版本或现代完整14门禁。

原电视/Windows显卡多屏、Apple M5发热、Linux原GPU/驱动/Wayland与真实账号仍保留原场景复验。软件/模拟或诊断证据不写作原设备或真实账号通过；功能任务维持待真机。

本节由公开交付证明生成。现代元数据提交前仍必须生成文档索引、核对仅元数据差异并通过完整14门禁；本计划不创建该未来门禁或合并的成功标记。
