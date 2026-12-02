# D04.3 抖音虎牙主线程解码

## 问题与修改前实证

#306为抖音热门大流量飞行卡顿，#307为虎牙10098少量可见弹幕也卡顿。接D04.2，不能把已有Picture缓存和RepaintBoundary说成缺失，也不能把可见弹幕数当网络帧成本。

实际生产connection调用链+已有录制fixture重放：646字节gzip展开126026字节、1000条消息，原先全在incoming callback同步派发，无decoder isolate。Douyin9810字节与Huya9253字节合法大帧均出现2次不可发送参数错误、没有后台isolate却仍收到消息，证实catch-all同步回退。ACK先于chat和关闭后零回调的原保护通过。完整原日志保留，不涉及报告者设备或真实账号。

## 修复

抖音/虎牙采用只含roomId或DateTime的纯任务，严格在每session复用worker执行聊天帧，不以压缩后8KB阈值放回主线程，不允许失败再在UI重解码。共享generic控制路径保兼容，其他协议未冒称完成相同改造。

派发等待异步完成才进入下一帧；固定frame epoch的token在每条及每次让出后校验。每块最多32条或约2ms同步消费者工作，让出事件循环，保留全部消息顺序与ACK先发，不靠降低弹幕数量掩盖负载。保留原16MiB/1024帧背压；严格worker失败可见重连而非空成功。Void旧派发不增加无谓await，原同步控制快路径保护保留。

## 已实际验证

新增12项与原FrameDecode/Socket共51项通过；VM service只计事件的实际caller探针要求background通过：各自然/大帧均1后台isolate、无非法发送，646B批次完整1000条、incoming同步派发0，ACK先于chat，立刻close后0回调。探针URI、token、原始帧/正文/昵称不输出。

低密度Widget重放另测60/90/120/144受控vsync、plain1/3及Huya规范化fixture；这是paint-only/debug工具，不是设备FPS、视频纹理或网络性能实测。既有auto-balanced60整数divisor策略未改，不把90→45或144→48冒称新bug。

## 依据与边界

[Isolate.run官方文档](https://api.dart.dev/dart-isolate/Isolate/run.html)说明闭包可能额外捕获不期望的状态。本次不是只据文档猜测，已有实际caller非法发送红回归与修复后后台正例。原用户Android型号/渲染负载未提供，不能把这些本地证明写成原设备所有场景不卡。
