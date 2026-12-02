# A09.16 切换站点图片加载

## 现象和证据

#304报告5.7.4 Android快速切多个站的热门后，最后一页图片等待很久。发布源码保留记录与当前路径均使用flutter_cache_manager3.5的共享10槽FIFO；旧请求取消订阅后继续下载，FileService.get在整张body读取完才返回，60秒不包含前面的FIFO等待，因此可累积多轮旧慢图。

T0=052e的真实loopback实验：A/B离开后C、过期B队列、独立静态图保护、epoch四场景均在3秒deadline失败；同URL双owner及503后重试两个保护场景通过。原测试和日志保留，未归咎于报告者设备或网络，也不把700ms feed预热称为图片预取。

## 方案

图片Widget/page显式活动lease，按有效cache key引用计数。请求broker接管FCM准入与队列，实际HTTP并发保持不超过10，逻辑任务容量/期限有界。普通离页暂停其独占transport attempt并重排，逻辑Future仍待后续重新激活，避免A→B→A复用错误流。真正退休/超时才终结，并只为退休型错误提供有限重取。

当前Popular tab、路由与TickerMode共同确定活动；TV保留pane显式activity。公共UI只接可选factory，不依赖app；应用cache manager统一回到原canonical磁盘key，managed内存key与无owner请求区分。共享URL只要仍有活动owner就不取消；无owner消费者显式pin，不能为了切站误杀别处可见图。缓存数据库、文件目录与已有可用文件保留，不能用clear cache或盲加并发替代调度。

worker每个活动attempt独占client，正常完成后有限idle池复用；只取消该attempt，包含body读取/连接与deadline，不关闭共享DIRECT active client。R01.3网络仍在worker，内部hint不上网，代理与字节预算保持。

## 上游依据

- [cache_manager #208](https://github.com/Baseflow/flutter_cache_manager/issues/208)：取消下载需求与维护者说明。
- [cached_network_image #666](https://github.com/Baseflow/flutter_cached_network_image/issues/666)：widget dispose不等于请求取消。
- [FileService公开接缝](https://github.com/Baseflow/flutter_cache_manager/blob/0781a725759ce8e885038f31115a209fcab07fbc/flutter_cache_manager/lib/src/web/file_service.dart)。
- [Flutter removeListener](https://api.flutter.dev/flutter/painting/ImageStreamCompleter/removeListener.html)：移除图片listener是独立层，不能据此假定HTTP终止。

这是当前源码和本地模拟慢网络的证据；报告者原机尚未实测。

## 5.8.0 构建5152交付收尾（D-102）

程序源码「137555c765e51bacd13920c973f1b38df936f47d」，源树「f574ff9dde9b38b5b03842767cd8a82cbd58d04f」，源码PR https://github.com/wzgrx/PureLive/pull/305 已普通合并到「68c75ff05cfef7ecbed5c1bde98971a46682fcb3」，合并树与冻结树一致。应用版本5.8.0、构建5152、独立标签「v5.8.0+5152」；版本日历2026-12-03，实际验收时间见凭据。

关注卡片的主播名称独占文字行，时长不再挤压名称；封面布局的时长放封面底部，紧凑布局另起一行。外观设置支持时长显示开关及不滚动/主播名称/已播时长三选一，默认不显示时长且不滚动；仅溢出时滚动，隐藏显示项保留选择，减少动画时保持静态，移动端和桌面端分别保存并支持备份。

本构建正式版本 https://github.com/wzgrx/PureLive/releases/tag/v5.8.0+5152 已由实际public/latest读回确认。本轮完整14成员源码门禁、同源十包与校验文件、匿名完整字节和SHA256、正常客户端、卡片设置与备份、Apple和五平台原生文件/中断录制、Linux音频均要求本轮实际新证据。未变的原功能或游客场景可按逐路径空diff与SHA256相等的独立证明继承，原凭据保留原实跑源码，未伪装成本轮重新运行。具体值和日志哈希保存在新构建的验收凭据中，不沿用旧精确分类数或音频频率。

此前35条issue的评论GET正文/关闭GET状态和8项贡献合并继续作为独立历史证据保留，以实际祖先关系及文件哈希关联本源码；本次不重复评论、关闭或合并。#285仅原补充评论，#96维持拒绝。

旧更新源PR https://github.com/wzgrx/pure_live/pull/49 已实际合并，两个canonical JSON匿名读回哈希与本轮payload一致。全部旧历史条目保持内容及顺序；旧门禁仅按本轮两JSON精确输入的六项历史失败比较记录，限定授权不扩展到其他版本或现代完整14门禁。

原电视/Windows显卡多屏、Apple M5发热、Linux原GPU/驱动/Wayland与真实账号仍保留原场景复验。软件/模拟或诊断证据不写作原设备或真实账号通过；功能任务维持待真机。

本节由公开交付证明生成。现代元数据提交前仍必须生成文档索引、核对仅元数据差异并通过完整14门禁；本计划不创建该未来门禁或合并的成功标记。
