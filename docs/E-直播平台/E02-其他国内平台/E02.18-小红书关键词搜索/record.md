# E02.18 小红书关键词搜索：记录

## 现象

搜索页输入主播昵称或品类词没有结果；只有纯房间号、分享链接能查到。旧适配器把“精确查找”当成全部搜索能力，普通关键词直接返回空列表且不发请求。

## 调查

- 直接调用游客签名后的 `/api/sns/web/v1/search/usersearch`：`{"code":-104,"success":false,"msg":"您当前登录的账号没有权限访问"}`。
- 尝试 `so.xiaohongshu.com` 的 `/api/sns/web/v2/search/notes`：同样 `-104`。
- 直播域下 `/feed/v1/search`、`/feed/search`、`/feed/v1/searchfeed`、`/v1/search`、`/search` 全部 404。
- 浏览器直播列表页只加载 `category` 和 `feed/v1/squarefeed`，没有直播搜索接口。
- `squarefeed` 带的 `keyword` 参数被忽略，返回仍是随机推荐。

## 实现

1. `XiaohongshuSite.searchRooms`：
   - 先保留精确房间号、分享页、短链的单房间查找；这些输入在第 2 页直接返回空，不发额外请求。
   - 其他关键词走 `_searchShowcase`：从广场第 1 页开始顺序读，每个结果页跨 5 个广场页，按标题、昵称、房间号过滤。
2. `XiaohongshuDirectory.matching`：纯函数，大小写不敏感、按房间号去重、支持上限。
3. `XiaohongshuSite` 实现 `LiveSearchPaginationPolicy`：关键词可翻页，房间号和短链不可。
4. `SearchCapabilities` 小红书从 `roomLookup` 改为 `showcaseSnapshot`、`paged: true`。
5. 测试：`directory matching` 覆盖标题、昵称、房间号、大小写、重复和上限；既有精确查找与请求数测试保持通过。

## 验证

- `dart analyze --fatal-infos lib/src/sites/xiaohongshu test/sites/xiaohongshu_site_test.dart`：无问题。
- 小红书 api/site/room/sign 四组共 266 个测试全过。
- 云主机真实网络：`游戏` 返回正在直播的匹配房间；`直播` 返回多个标题含“直播”的房间；`美妆` 在当前随机广场快照中为 0。

## 后续

若要让任意关键词都稳定有结果，需要登录态：小红书搜索接口对游客统一 `-104`。可另开任务加入 Cookie 导入和登录态签名复用，再把搜索切回官方关键词接口。

## 5.8.0 构建5152交付收尾（D-102）

程序源码「137555c765e51bacd13920c973f1b38df936f47d」，源树「f574ff9dde9b38b5b03842767cd8a82cbd58d04f」，源码PR https://github.com/wzgrx/PureLive/pull/305 已普通合并到「68c75ff05cfef7ecbed5c1bde98971a46682fcb3」，合并树与冻结树一致。应用版本5.8.0、构建5152、独立标签「v5.8.0+5152」；版本日历2026-12-03，实际验收时间见凭据。

关注卡片的主播名称独占文字行，时长不再挤压名称；封面布局的时长放封面底部，紧凑布局另起一行。外观设置支持时长显示开关及不滚动/主播名称/已播时长三选一，默认不显示时长且不滚动；仅溢出时滚动，隐藏显示项保留选择，减少动画时保持静态，移动端和桌面端分别保存并支持备份。

本构建正式版本 https://github.com/wzgrx/PureLive/releases/tag/v5.8.0+5152 已由实际public/latest读回确认。本轮完整14成员源码门禁、同源十包与校验文件、匿名完整字节和SHA256、正常客户端、卡片设置与备份、Apple和五平台原生文件/中断录制、Linux音频均要求本轮实际新证据。未变的原功能或游客场景可按逐路径空diff与SHA256相等的独立证明继承，原凭据保留原实跑源码，未伪装成本轮重新运行。具体值和日志哈希保存在新构建的验收凭据中，不沿用旧精确分类数或音频频率。

此前35条issue的评论GET正文/关闭GET状态和8项贡献合并继续作为独立历史证据保留，以实际祖先关系及文件哈希关联本源码；本次不重复评论、关闭或合并。#285仅原补充评论，#96维持拒绝。

旧更新源PR https://github.com/wzgrx/pure_live/pull/49 已实际合并，两个canonical JSON匿名读回哈希与本轮payload一致。全部旧历史条目保持内容及顺序；旧门禁仅按本轮两JSON精确输入的六项历史失败比较记录，限定授权不扩展到其他版本或现代完整14门禁。

原电视/Windows显卡多屏、Apple M5发热、Linux原GPU/驱动/Wayland与真实账号仍保留原场景复验。软件/模拟或诊断证据不写作原设备或真实账号通过；功能任务维持待真机。

本节由公开交付证明生成。现代元数据提交前仍必须生成文档索引、核对仅元数据差异并通过完整14门禁；本计划不创建该未来门禁或合并的成功标记。
