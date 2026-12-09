# E03.26 Instagram匿名公开视频

来源：[312](https://github.com/wzgrx/PureLive/issues/312)。新增官网公开Popular/Reels目录，复用普通和TV原视频目录、原播放页及PublicVideoSource进度；仅有访客后端才显示入口，不注册未验证的LiveSite。

各操作使用独立隔离访客，读取当前canonical页面中的官方typed JSON。分类取keyword和官方page_url；列表当前最多12条，展示有限一批及手动刷新说明，不伪造无限页。选中详情严格核短码、完整pk字符串及Relay id同项，仅取当前官方CDN视频并做最多1KiB MP4探测；不会把页面200或封面当可播放媒体。

仅准www.instagram.com固定Explore/Popular/单keyword/Reel路径。Dart、Android与Linux各自门禁对齐；账号、挑战、任意用户路径、非标准端口/查询/编码分隔符/控制/BOM均拒绝。官网已观察的utm_source在元数据入口去掉再校验，不把账号Cookie转给native媒体。刷新发现页不退役正在解析的选定视频。

当前实际11源测试、2注册/2x布局、4共同策略回归及9路径分析0，另17生产JS离线行为已加入现有门禁。Linux真实GLib Entry39、Android生产解码路径函数JVM32通过，后者不冒Android Uri解析或真机结果。

Windows Flutter隔离访客实际取得72类、首分类12条、同短码/pk/Relay详情及native MP4字节正例。该次源为后来BOM拒绝收紧之前的检查点，收据保原叶，不冒最终普通成品或解码播放。当前无Instagram Live、完整搜索/服务端续页或所有地区可用承诺。
