# E02.20 小红书平台账号

> 2026-12-02。账号页加入小红书；保存的 Cookie 随纯 HTTP API 的签名请求发送。

## 账号入口

- 平台账号的国内分组在快手之后、YY 之前加入小红书，点击进入通用 Cookie 编辑页。
- 可粘贴、保存、退出 Cookie；退出走与其他平台相同的确认弹窗。
- 保存只写本机加密存储，不上传。账号页会调用 `user/selfinfo` 核验，状态分四种：没有 Cookie 是“未设置”；有 Cookie 但平台说未登录（游客 Cookie）是“未登录·游客”；核验成功是“已登录·用户名”；记住过名字的 Cookie 过期是“登录过期·用户名”。
- 用户名只在核验成功后记住，并与 Cookie 的 SHA-256 绑定；换了 Cookie 不会沿用旧名字。Cookie 过期时用记住的名字继续显示“登录过期·用户名”；从未核验成功过的 Cookie 不冒充过期账号，显示“未登录·游客”。

## Cookie 注入

- `XiaohongshuRoomApi` 接收 `CookieVault`，每次签名请求读取当前存储值，不在 API 内缓存。
- 激活（`login/activate`）仍是匿名流程；激活后，存储的 Cookie 覆盖访客的 `web_session`、`a1` 等字段，访客独有字段保留，`x-s` 按合并后的 Cookie 重新计算。
- 分类、广场、房间信息这些签名 GET 都会带上登录 Cookie。
- `celestial/lt` 和弹幕 WebSocket 例外：始终用访客会话。真实登录 Cookie 实测，带登录 Cookie 取到的 token 会在握手时返回 `c:3000001 login token invalid`，因为握手仍用访客 uid；改用访客 token 后同一房间握手 `c:0` 成功。
- 登录 Cookie 过期（接口返回 `code:-100`）时，同一请求立即改用访客 Cookie 重发一次；该值在本 API 实例内不再发送，Cookie 更新后恢复。不会因此清掉访客会话或反复重试。
- 分享页本身仍是匿名请求，不随账号变化。

## 登录核验

- 核验请求是 `GET https://edith.xiaohongshu.com/api/sns/web/v1/user/selfinfo`，带候选 Cookie 和同一套签名头；昵称取 `data.basic_info.nickname`（真实响应还有 `basic_info.red_id`）；没有这一层就按接口结构变化报错。
- 核验只检查候选 Cookie，不把它写进存储；保存流程先核验。哔哩哔哩、抖音拒绝的 Cookie 不保存；小红书拒绝的游客 Cookie 仍会保存，用于房间信息和广场快照，状态显示“未登录·游客”。官方网页登录手动带回的游客 Cookie 也按这条保存。
- 过期登录不会自动退出，保留 Cookie 和记住的名字，方便用户看到“登录过期·用户名”后自行更换。

## 边界

- 关键词搜索：有登录 Cookie 时走签名 `POST /api/sns/web/v1/search/usersearch`，只把 `live_info.status == 2` 的在播用户转成房间；游客 Cookie 或过期 Cookie 回退公开广场快照。
- 通过用户 ID 查直播间、直播状态等 App 接口尚未接入；它们的请求头与网页签名不同。
