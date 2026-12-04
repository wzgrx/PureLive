# 任务书

先读原issue与普通/TV真实代码、AGENTS、PROCESS、UI/ENGINEERING规范。

TV历史复用普通History同一日志数据、开关和WatchJournalSummary，默认关闭时不订阅/显示新行，旧card几何保持。每房独立两行显示本地开始/停止，短时间与完整语义并存，不占主播/标题；使用TV可读角色与实际字体度量，窄TV/2x需要时减列，Dpad焦点和滚动保持。只给共享Summary增加可选字体/metrics钩子，普通默认不变。

A独占tv_history_pane、tv_room_grid、tv_room_card和新tv_history_journal_test；必要shared/watch_history/watch_journal_page.dart可选style/metrics。记录器/存储/导出不改。

先真实入口缺失/行为改前失败，再修复，保必要回归、同尺寸CJK图及完整分析。默认/旧数据兼容，保用户设置，不以FakeEngine黑帧图称原生视频验收。物理手机/账号/原安装不在范围，版本和feeds仅Root处理。
