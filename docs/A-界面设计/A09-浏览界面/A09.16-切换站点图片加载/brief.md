# A09.16 任务书

修改范围：app/image_downloads.dart、新image_request_broker.dart、image_cache.dart/app.dart桥接；live_ui可选image request factory/handle/activity scope与LiveNetworkImage；Popular当前tab及TV retained pane活动接线；必要回归。保留A09.15显示时长默认false、文字none、原点击布局、磁盘cache key/数据库/目录、代理与byte limit；不fork第三方、不盲提HTTP并发。

验收：真实loopback4红变绿和2保护维持、owner A-B-A/同URL/独立可见图、headers前/body中取消与late reply、epoch和HTTP503重试、逻辑队列容量/TTL/HTTP≤10、内部hint不外发；Widget真实切页活动、静态/TV retained pane以及有限retry。先定向、再完整14，最后新source成品。不操作物理/shared设备。
