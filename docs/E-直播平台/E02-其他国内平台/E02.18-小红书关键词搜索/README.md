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
