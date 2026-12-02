# 开发记录

2026-11-04：游客目录、动态分类、独立游标分页、原生只读弹幕及类型化人数已经实现。针对性回归和API37隔离原生联调通过，真实文本和统计已收到；详见verify.md。补齐资料区隔离与清理回调，避免清理默认Cookie；正常网络重连保留去重，每轮认证拒绝仅更新一次，成功入房后重新开放后续到期更新。最终全仓 all/14 门禁通过，正常入口开发测试包进入构建交付；最终产物身份以外部 normal-dev-build.json 为准。

阶段尚未合并，done保持0；issue #177保留开放，物理设备及其他操作系统新链路不能用此次模拟器结果替代。

5.6.3+5142已正式交付，源码`cab17b098a40e1c999baee8bbf8d6a20ed894c0a`、PR187及分层验证见[Y01.43发布验证](https://github.com/wzgrx/PureLive/blob/master/docs/Y-发布和运营/Y01-版本签名和发布/Y01.43-5.6.3小红书与界面过滤优化发布/verify.md)。物理手机/iPad/Apple原机边界保留，状态待真机。

2026-12-02：按网页版弹幕补齐房间事件。`text` 增加 `fans_group` 粉丝牌；`audience_join_v2` 显示“来了”，`light` 显示“潜水观看直播”，`praise` 显示“为主播点赞了”，`follow_emcee` 且 `is_follow=1` 显示“关注了主播”，`join_fans_group` 显示“加入粉丝团”；`gift_comment` 与 `gift_dock_and_effect` 转成礼物消息（“粉丝团灯牌 ×1”），同一 `transaction_id` 只保留一条。事件行使用服务端昵称，缺失时留空，不构造名字；仍只接受本房间 `roomType=LIVE` 的推送，未知通知不进入聊天。`live_danmaku/test/xiaohongshu_test.dart` 15 项通过。

2026-12-02（同日）：按用户反馈把进场类改成通知。`audience_join_v2`、`light`、`praise`、`follow_emcee`、`join_fans_group` 现在发出 `LiveMessageType.notice`，`data` 为新增的 `LiveNoticeKind.presence`；聊天列表用通知样式显示“昵称 来了 / 昵称 潜水观看直播 / 昵称 为主播点赞了 / 昵称 关注了主播 / 昵称 加入粉丝团”，不经过聊天过滤、不进视频飞行弹幕，6 秒后由 `RoomController` 自己移除。`praise` 的 `profile` 只有 `user_id`，新增按连接维护的有界昵称缓存，文本、进场、点亮、关注、礼物都会补全；同一批里后出现的昵称也能补上，仍为空时不编造名字。礼物补上薯币到元的折价（1 薯币 = 0.1 元，按 10 薯币 = 1 元），`unit` 用分、`unitPrice`/`totalValue` 参与礼物价值与等级，并读取 `comb_key`/`comb_count` 参与连击；`LiveNoticeKind` 增加 `presence`，模型测试同步。

2026-12-02（同日，样式）：小红书 `fans_group` 只有 `fans_level` 和 `intimate_name`，没有原生粉丝牌 RGB，原先落到主题主色小块。用户要求粉丝牌用哔哩哔哩样式，`ChatLineView._fans` 因此在小红书且无原生色时改用哔哩哔哩式紫色渐变（`#5A2CB8` → `#7A5BD6`）、白字和 `#C2AFFF` 描边；有原生 `fansColors` 时仍以原生颜色为准。粉丝牌形状仍是 A08.10 G5 的 `ChatChip`。`chat_line_roles_test.dart` 增加小红书两种样式的断言；`dart analyze` 无问题，云主机仍因缺 GTK3/X11 无法运行 widget 测试。

2026-12-02（同日，暂停通知）：按要求暂停发送“来了 / 潜水观看直播 / 为主播点赞了 / 关注了主播 / 加入粉丝团”。`XiaohongshuDanmakuProtocol.messages` 新增 `presence` 参数，默认 `false`，五类事件的解析和 `_presence` 构造保留，传 `presence: true` 可恢复；连接层不传，保持关闭。聊天、礼物、在线人数不受影响。`xiaohongshu_test.dart` 改为默认断言无通知、显式开启后仍输出原五种通知，16 项通过；`dart analyze` 无问题。

2026-12-02（同日，粉丝牌颜色）：粉丝牌保留哔哩哔哩式渐变胶囊，但颜色不再固定紫色，改为按 `fans_level` 取 `douyuFanBadgeColor`（斗鱼粉丝牌等级色）；渐变第二色取同色相暗 8%，描边取同色相亮 28%，字色按两个渐变端的对比度取黑或白。等级缺失时才用原紫色。`chat_line_roles_test.dart` 对浅色/深色主题、4 个等级断言底色、渐变、描边和 4.5:1 对比度；`dart analyze` 无问题，云主机仍无法运行 widget 测试。

2026-12-02（同日，粉丝牌色修正）：为同时满足等级色和 4.5:1 对比度，小红书粉丝牌固定使用 `douyuFanBadgeColor(level, dark: true)` 的亮色盘，不随明暗主题压暗；字色由渐变两端的最差对比度决定，浅色等级用黑字、深色等级用白字。测试相应改为两套主题都取亮色盘。

2026-12-02（同日，专属等级色）：参考斗鱼的五级一档和虎牙的多色相，给小红书设计专用九档色，不再直接套斗鱼盘。色相随等级从深青 → 湖蓝 → 靛蓝 → 紫罗兰 → 品红 → 玫红 → 朱红 → 琥珀 → 金单向推进，每五级一档，41+ 金色；1–40 级深色底配白字，41+ 金底配黑字，全部过 4.5:1。新增 `packages/live_ui/lib/src/theme/xiaohongshu_colors.dart` 的 `xiaohongshuFanBadgeColor`，`ChatLineView._fans` 改为调用它；渐变仍取同色相暗 8%，描边亮 28%。`chat_line_roles_test.dart` 覆盖八档的代表等级和两套主题。

2026-12-02（同日，B站渐变样式）：按用户给的真实 B站粉丝牌截图，渐变改为左深右浅（左端主色暗 12%、右端主色），描边取主色亮 28%；深色模式主色整体再压暗 8%，色相和等级含义不变。`xiaohongshuFanBadgeColor` 增加 `dark` 参数，`ChatLineView._fans` 传入当前主题；白/黑字仍按渐变两端最差对比度选择。测试同步断言深色模式压暗、渐变方向和 4.5:1。

2026-12-02（同日，通用与深色）：粉丝牌绘制从 `ChatLineView._fans` 抽到独立文件 `apps/pure_live/lib/features/live_play/danmaku/fan_badge.dart` 的 `FanBadgeView`。站点只传 `nativeColors` / `levelColor`：原生色优先，等级色只决定色相；不再分 `tinted` / `gradient`，所有站点统一走哔哩哔哩式左深右浅渐变、浅色细描边和 4.5:1 自动黑/白字。没有等级色和原生色时用默认 B 站蓝 `#0A164B → #4A6BCE`。深色模式等级色 HSL 明度压暗 8%；41+ 金底仍用黑字。若亮色等级色（如斗鱼橙）选黑字后左端不足 4.5:1，左端自动提亮到刚好达标。`chat_line_roles_test.dart` 已改为断言渐变、描边和两端对比度，`dart analyze` 无问题。
2026-12-02（同日，通用只收名字和等级）：把九档色从 `xiaohongshu_colors.dart` 提到 `packages/live_ui/lib/src/theme/fan_badge_colors.dart` 的 `fanBadgeLevelColor`，小红书函数保留为兼容包装。`FanBadgeView` 的 `levelColor` 改为可选的 `color`：不传 `color` 时按 `level` 取共享九档，`level` 和 `color` 都没有才落默认 B 站蓝；传 `color` 时用该色做浅端并派生深端、描边和字色。`ChatLineView._fans` 不再给小红书单独算色，只传名字和等级；斗鱼/虎牙继续传自己的 `color`。`dart analyze` 无问题。

2026-12-02（同日，自有优先、通用无描边）：粉丝牌取色改为明确优先级：原生 RGB > 站点自己的等级色或显式 `color` > 通用九档兜底 > 默认 B 站蓝。`FanBadgeView` 的通用路径去掉浅色描边，只有原生粉丝牌自带 `border` 时保留；斗鱼/虎牙仍传自己的等级色，小红书仍只传名字和等级。`chat_line_roles_test.dart` 的非原生断言由 `border != null` 改为 `border == null`，原生 border 断言不变。`dart analyze` 无问题。

2026-12-02（同日，自有样式优先）：B 站、斗鱼、虎牙等有自己粉丝牌样式和颜色的平台不再套通用方案。`FanBadgeView` 恢复 `FanBadgeLook`：`gradient` 只给没有自有样式的站点（含小红书）兜底，`tinted` 给斗鱼/虎牙的等级色淡色块；原生 `fansColors` 仍然最优先，B 站原生渐变和描边保留。通用无描边，斗鱼/虎牙 tinted 也无描边；斗鱼 `Lv.N` 不变。`chat_line_roles_test.dart` 的斗鱼断言恢复为 16% 透明底、按实际 surface 取可读字色；小红书/通用渐变断言不变。


## PR302 后续整合，候选未发布

此前记录中“1薯币=.1元”的推算没有独立一手合同支持，本轮已撤回；不把合成算术测试当作汇率证据。官方 served 的 index.9a3f89e9.js SHA256为5adb9ed4e999c4b24f0eb1203da027a915c06ca24c9f6409adab506ee39948f0，保留coins和totalCoins。当前保留平台原币，unit=other，名称、数量、图标和连击仍正常解析。

补修礼物id与profile.user_id缓存归属、先规范零数量、过大金额与比例中间乘法溢出；共享旧实现的红测试实际得到负数及错误比例值，修正后两项回归通过。通知过期旧快照也已有实际失败回归，修正直接写入原对象removed标记并保留离房取消。粉丝牌最终保留原生RGB/描边及斗鱼/虎牙tinted，只在没有原生样式时使用共享等级色；旧记录中的全部站点强制统一说法不代表当前实现。

原7贡献及299已经合并，其旧源码797ea3b0与十个私有候选的全量证据已归档，未公开草稿已撤下。PR302原始head作为新整合父提交保留，本轮只发布一个5.8.0；新源码的完整门禁、渲染和十包验收另行记录，不重绑旧运行结果。
