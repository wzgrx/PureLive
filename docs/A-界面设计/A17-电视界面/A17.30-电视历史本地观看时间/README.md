# A17.30 电视历史和房间本地时间

电视历史卡片和实际卡片菜单的房间信息框，复用普通页面同一indexed本地开始/停止记录。默认总开关关闭时不构造Summary、不订阅clock也不增加卡片高度；开启后独立两行，短MM-dd HH:mm及完整日期/秒语义，不挤标题/主播行。

TV使用现有small次级文字角色和真实TextPainter度量，窄屏/大字时按需要减列；Store事件只更新对应房间。新增本地记录按钮放在原actions末尾，不改变旧焦点/次序，只在新日志分支等本dialog真正退场后打开共用room过滤页。

[默认](verify/history-default-off.png) · [开启](verify/history-enabled.png) · [窄屏大字](verify/history-large.png) · [房间信息](verify/room-large.png)。

图片均为生成数据真实Flutter组件，视频底为FakeEngine；当前源码专项接受，未作为普通D3、原生帧或实际设备验收。
