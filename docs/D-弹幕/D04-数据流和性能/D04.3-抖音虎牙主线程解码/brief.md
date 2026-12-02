# D04.3 任务书

范围：packages/live_danmaku的FrameDecode、socket_connection、sites/douyin与huya及针对性测试。保ACK/所有消息顺序、连接重试、同run rejoin epoch、离房取消及原generic小auth/control即时。严格聊天任务不能回UI重跑。不得改默认FPS或用删消息充作性能修复。已有fixture不读expected/meta中的Cookie，实际探针只输出计数。

先真实caller红，后51定向与VM后台契约绿，再运行两平台完整录制协议/连接回归、整仓14和新正常包/受控重放，保留component/模拟器/物理设备边界。
