# E02.19 小红书表情解析：记录

## 现象

小红书弹幕里的官方表情是文本代码，例如 `[微笑R]`、`[笑哭R]`、`[吐舌头H]`。旧版按普通文字显示，聊天气泡里只能看到方括号代码。

## 代码形态

- R 标：`[微笑R]`、`[害羞R]`、`[捂脸R]`、`[吃瓜R]`。
- H 标：`[吐舌头H]`、`[扯脸H]`、`[蹲后续H]`。
- 少数不带 R/H，如 `[doge]`。
- 代码与普通 Unicode emoji 混排；代码内部没有分隔符，必须整段匹配。

## 官方详情

`GET https://edith.xiaohongshu.com/api/im/redmoji/detail` 无需登录，返回：

```json
{"code":0,"success":true,"data":{"emoji":{"tabs":[{"collection":[{"emoji":[{"image_name":"[微笑R]","image":"https://picasso-static.xiaohongshu.com/fe-platform/9366d....png"}]}]}]}}}
```

实际 166 条，165 张 PNG、1 张 WebP，没有 GIF；代码和图片一一对应，没有重名。

## 实现

1. `DanmakuEmoji.fromPlatform` 增加 `xiaohongshu` 分支，与快手相同的表结构：对象键是代码，值有 `url` 和 `local_file`。
2. `EmoteLibrary.platforms` 增加 `SiteIds.xiaohongshu`，现有 `chatSegments` 自动把命中的代码换成 `ChatEmoteSegment`。
3. 表由 `tools/emoji/xhs/build.mjs` 生成，代码取官方 `image_name`，文件名取官方 URL 最后一段；`url` 原样保留官方图片地址，作为本地图缺失时的回落。
4. `pubspec.yaml` 增加 `assets/emo/images/xiaohongshu/`；图片全部本地，不请求网络。

## 下载与压缩

- `lib.mjs` 负责单张图片：先看 sharp 的格式，GIF 单独走动图分支，WebP 原样复制，其余静图走 WebP 编码。
- 静图：`resize({width:128, withoutEnlargement:true})` + `webp({quality:80, effort:5})`，字节写回原名。
- 动图：`sharp(gif,{animated:true})` 缩放后转 `webp({quality:72, effort:5, loop:0})`；再读输出 `pages`，不等于输入 `pages` 抛错。
- GIF 的原始字节先写 `sources/<原名>`。如果帧数不一致，压缩包不写，`images/xiaohongshu/<原名>` 写原始 GIF，表里仍指向同名文件；如果一致，同名文件是动图 WebP，源图也完整保留。
- 当前批次 166/166 成功，0 失败，1.1 MB。因为官方详情没有 GIF，GIF 分支用本地三帧固件跑测试。

## 边界

- 文件扩展名保留原样，但 PNG/JPEG 里实际是 WebP 字节，和仓库里 SOOP 素材的做法一致；Flutter 按字节解码，不依赖扩展名。
- 素材版权归小红书；README 已写明来源和移除渠道。

## 5.8.0 构建5152交付收尾（D-102）

程序源码「137555c765e51bacd13920c973f1b38df936f47d」，源树「f574ff9dde9b38b5b03842767cd8a82cbd58d04f」，源码PR https://github.com/wzgrx/PureLive/pull/305 已普通合并到「68c75ff05cfef7ecbed5c1bde98971a46682fcb3」，合并树与冻结树一致。应用版本5.8.0、构建5152、独立标签「v5.8.0+5152」；版本日历2026-12-03，实际验收时间见凭据。

关注卡片的主播名称独占文字行，时长不再挤压名称；封面布局的时长放封面底部，紧凑布局另起一行。外观设置支持时长显示开关及不滚动/主播名称/已播时长三选一，默认不显示时长且不滚动；仅溢出时滚动，隐藏显示项保留选择，减少动画时保持静态，移动端和桌面端分别保存并支持备份。

本构建正式版本 https://github.com/wzgrx/PureLive/releases/tag/v5.8.0+5152 已由实际public/latest读回确认。本轮完整14成员源码门禁、同源十包与校验文件、匿名完整字节和SHA256、正常客户端、卡片设置与备份、Apple和五平台原生文件/中断录制、Linux音频均要求本轮实际新证据。未变的原功能或游客场景可按逐路径空diff与SHA256相等的独立证明继承，原凭据保留原实跑源码，未伪装成本轮重新运行。具体值和日志哈希保存在新构建的验收凭据中，不沿用旧精确分类数或音频频率。

此前35条issue的评论GET正文/关闭GET状态和8项贡献合并继续作为独立历史证据保留，以实际祖先关系及文件哈希关联本源码；本次不重复评论、关闭或合并。#285仅原补充评论，#96维持拒绝。

旧更新源PR https://github.com/wzgrx/pure_live/pull/49 已实际合并，两个canonical JSON匿名读回哈希与本轮payload一致。全部旧历史条目保持内容及顺序；旧门禁仅按本轮两JSON精确输入的六项历史失败比较记录，限定授权不扩展到其他版本或现代完整14门禁。

原电视/Windows显卡多屏、Apple M5发热、Linux原GPU/驱动/Wayland与真实账号仍保留原场景复验。软件/模拟或诊断证据不写作原设备或真实账号通过；功能任务维持待真机。

本节由公开交付证明生成。现代元数据提交前仍必须生成文档索引、核对仅元数据差异并通过完整14门禁；本计划不创建该未来门禁或合并的成功标记。
