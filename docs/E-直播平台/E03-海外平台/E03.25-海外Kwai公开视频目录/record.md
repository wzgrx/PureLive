# 开发记录

2026-12-04：实现海外Kwai四个官网分类、原样字符串photo_id_str、精确所选详情、真实cursor或有限快照、当前临时MP4探测和取消。生产Dart匿名HTTP实际Sports15条→selected同ID详情→1KiB MP4探测通过，不依赖Cookie/账号或国内快手。

正常目录点击专项取得真实业务红：纯视频来源没有LiveSite，被旧直播页入场检查挡住，未打开播放器。已增加仅已注册PublicVideoSource的standalone Archive presenter，不进入Live注册；Live解析方法拒绝，已有Live入口优先，显式room不被当独立视频接纳。实际目录点击新绿，选中同视频MP4只打开一次onDemand引擎。

包级28例、应用相关7例及9路径分析0。最终测试清理改1秒有限轮，原3例实际退出通过；编译失误与清理超时保留，不混作业务红/成功。Root回读9叶和日志；真实Native解码、正常客户端、完整门禁和发布尚未完成。
