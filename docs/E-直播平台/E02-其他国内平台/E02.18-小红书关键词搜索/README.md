# E02.18 小红书关键词搜索

> 2026-12-02。修复搜索页输入普通关键词永远为空的问题；精确房间号和分享链接的行为不变。真实登录 Cookie 已实测官方搜索，接口形状见下。

## 结论

小红书访客的 `/api/sns/web/v1/search/notes` 和 `/api/sns/web/v1/search/usersearch` 都返回 `code -104`（当前账号没有权限）。游客可读的只有直播广场 `squarefeed`，而它没有关键词参数。因此应用分两条路径：**有登录 Cookie 先走官方用户搜索，没有或官方没有在播结果则走广场快照筛选**。游客路径：

- 普通关键词：逐页读取公开广场（每页 27 个房间），按房间标题、主播昵称和房间号做不区分大小写的包含匹配。
- 每个搜索结果页扫描 5 个广场页，最多返回 `pageSize`（上限 100）个房间；下一页继续读后面的广场页。
- 精确房间号、分享页链接、短链仍然先走原来的单房间查找，不额外请求广场。
- 找不到就是空列表；只有真实网络或解析失败才抛错。

## 能力说明

`SearchCapabilities` 从小红书的 `roomLookup`（仅房间号/链接）改为 `liveOnly`（只能搜到正在直播的房间），允许翻页。

## 文件

- `packages/live_core/lib/src/sites/xiaohongshu/xiaohongshu_room_api.dart`：签名 `POST /search/usersearch`，生成 `request_id`，合并登录 Cookie；`-100/-104` 抛 `NeedsLogin`。
- `packages/live_core/lib/src/sites/xiaohongshu/xiaohongshu_site.dart`：关键词先走官方用户搜索，`NeedsLogin` 时回退广场分页。
- `packages/live_core/lib/src/sites/xiaohongshu/xiaohongshu_directory.dart`：`searchUsers` 把在播用户转成房间；`matching` 保留游客快照筛选。
- `apps/pure_live/lib/features/search/search_capability.dart`：小红书能力改为 `liveOnly`，允许翻页。
- 测试：目录纯函数匹配、精确查找请求数、搜索能力接口。

## 边界

- 广场本身是推荐流，不是全站房间索引；冷门关键词可能搜不到，或每次结果不同。
- 已接入应用搜索路径：`XiaohongshuSite.searchRooms` 在没有登录 Cookie 时直接走广场快照；有 Cookie 时先调用 `XiaohongshuRoomApi.searchUsers`，`NeedsLogin` 或官方没有返回在播房间时回退广场快照。
- 官方用户搜索按用户昵称建索引，不按直播间标题建索引；只有昵称命中且 `live_info.status == 2` 才会直接返回，房间标题关键词要靠广场快照补。
- 真实登录 Cookie 已实测官方搜索可用：`POST /api/sns/web/v1/search/usersearch` 的 body 必须把参数放在 `search_user_request` 里，并带 `keyword`、`page`、`page_size`、`search_id`、`biz_type`、`request_id`；返回 `code 1000`，`data.users` 的每一项都带 `live_info`。
- `live_info` 在开播时含 `status`（2 表示直播中）、`start_time`（毫秒）、`room_id`、`room_id_token`、`flvUrl` 和主播信息；未开播时 `status` 为 0、`start_time` 为 0，没有 `room_id`。没有单独按用户 ID 查直播状态的公开 Web 接口：`live-room` 的 `user_status` 用 Web Cookie 仍返回 `code -100`。
- `POST /api/sns/web/v1/search/notes` 也必须带 `search_id`；body 含 `keyword`、`page`、`page_size`、`sort`、`note_type`、`ext_flags`、`image_formats` 时返回 `code 0` 和真实 `items`，缺 `search_id` 会得到空结果。
- 搜索接口仍依赖登录 Cookie；游客请求会退化为广场快照。
- 官方用户搜索只把 `live_info.status == 2` 的用户转成房间；未开播用户跳过。房间标题和主播昵称都用用户昵称，头像同时作封面，`start_time` 写入 `startedAt`，`fans` 写入关注数。

## 5.8.0 构建5152交付收尾（D-102）

程序源码「137555c765e51bacd13920c973f1b38df936f47d」，源树「f574ff9dde9b38b5b03842767cd8a82cbd58d04f」，源码PR https://github.com/wzgrx/PureLive/pull/305 已普通合并到「68c75ff05cfef7ecbed5c1bde98971a46682fcb3」，合并树与冻结树一致。应用版本5.8.0、构建5152、独立标签「v5.8.0+5152」；版本日历2026-12-03，实际验收时间见凭据。

关注卡片的主播名称独占文字行，时长不再挤压名称；封面布局的时长放封面底部，紧凑布局另起一行。外观设置支持时长显示开关及不滚动/主播名称/已播时长三选一，默认不显示时长且不滚动；仅溢出时滚动，隐藏显示项保留选择，减少动画时保持静态，移动端和桌面端分别保存并支持备份。

本构建正式版本 https://github.com/wzgrx/PureLive/releases/tag/v5.8.0+5152 已由实际public/latest读回确认。本轮完整14成员源码门禁、同源十包与校验文件、匿名完整字节和SHA256、正常客户端、卡片设置与备份、Apple和五平台原生文件/中断录制、Linux音频均要求本轮实际新证据。未变的原功能或游客场景可按逐路径空diff与SHA256相等的独立证明继承，原凭据保留原实跑源码，未伪装成本轮重新运行。具体值和日志哈希保存在新构建的验收凭据中，不沿用旧精确分类数或音频频率。

此前35条issue的评论GET正文/关闭GET状态和8项贡献合并继续作为独立历史证据保留，以实际祖先关系及文件哈希关联本源码；本次不重复评论、关闭或合并。#285仅原补充评论，#96维持拒绝。

旧更新源PR https://github.com/wzgrx/pure_live/pull/49 已实际合并，两个canonical JSON匿名读回哈希与本轮payload一致。全部旧历史条目保持内容及顺序；旧门禁仅按本轮两JSON精确输入的六项历史失败比较记录，限定授权不扩展到其他版本或现代完整14门禁。

原电视/Windows显卡多屏、Apple M5发热、Linux原GPU/驱动/Wayland与真实账号仍保留原场景复验。软件/模拟或诊断证据不写作原设备或真实账号通过；功能任务维持待真机。

本节由公开交付证明生成。现代元数据提交前仍必须生成文档索引、核对仅元数据差异并通过完整14门禁；本计划不创建该未来门禁或合并的成功标记。
