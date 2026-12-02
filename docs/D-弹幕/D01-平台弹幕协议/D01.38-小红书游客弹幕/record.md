# 开发记录

2026-11-04：游客目录、动态分类、独立游标分页、原生只读弹幕及类型化人数已经实现。针对性回归和API37隔离原生联调通过，真实文本和统计已收到；详见verify.md。补齐资料区隔离与清理回调，避免清理默认Cookie；正常网络重连保留去重，每轮认证拒绝仅更新一次，成功入房后重新开放后续到期更新。最终全仓 all/14 门禁通过，正常入口开发测试包进入构建交付；最终产物身份以外部 normal-dev-build.json 为准。

阶段尚未合并，done保持0；issue #177保留开放，物理设备及其他操作系统新链路不能用此次模拟器结果替代。

5.6.3+5142已正式交付，源码`cab17b098a40e1c999baee8bbf8d6a20ed894c0a`、PR187及分层验证见[Y01.43发布验证](https://github.com/wzgrx/PureLive/blob/master/docs/Y-发布和运营/Y01-版本签名和发布/Y01.43-5.6.3小红书与界面过滤优化发布/verify.md)。物理手机/iPad/Apple原机边界保留，状态待真机。

2026-12-02：按网页版弹幕补齐房间事件。`text` 增加 `fans_group` 粉丝牌；`audience_join_v2` 显示“来了”，`light` 显示“潜水观看直播”，`praise` 显示“为主播点赞了”，`follow_emcee` 且 `is_follow=1` 显示“关注了主播”，`join_fans_group` 显示“加入粉丝团”；`gift_comment` 与 `gift_dock_and_effect` 转成礼物消息（“粉丝团灯牌 ×1”），同一 `transaction_id` 只保留一条。事件行使用服务端昵称，缺失时留空，不构造名字；仍只接受本房间 `roomType=LIVE` 的推送，未知通知不进入聊天。`live_danmaku/test/xiaohongshu_test.dart` 15 项通过。
