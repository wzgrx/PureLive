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
