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
