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
