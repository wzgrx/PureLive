# A17.31 电视原帧截图入口

TV直播和独立VOD在原控件中提供“截取视频帧”，截图源为内核原始video帧PNG，复用既有VideoFrameExportAction；不抓系统或Flutter界面。页级命令跨controls隐藏/重开保持单飞，loading/内核不支持显示不可用，捕获/保存时有忙状态。

直播校验当前controller/session/index/room/broadcast/input，VOD校验openRevision/item/input，换源的晚帧不弹保存；晚保存不向新源报成功，已由用户保存的文件不回滚。保留完整URI与取消，原焦点/按钮相对顺序保持，横滚次级控件裁剪和焦点留白避免叠固定播放组。

[独立VOD 2x](verify/vod-focus.png) · [直播2x](verify/live-focus.png)。

暂停时捕获超时后仍占原生槽，真实完成仅在当前canCapture允许时通知现状态，使原按钮自动恢复；不发terminal重复事件、不增加journal start/stop，不加poll。

图片均为生成数据真实Flutter组件，视频底为FakeEngine；当前源码专项接受，未作为普通D3、原生帧或实际设备验收。
