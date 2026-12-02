# A09.16 记录

## 红回归和实现

T0=052e原pipeline真实loopback4失败/2保护通过；worker整图读取和FCM共享10槽FIFO使离页旧请求继续占用，新站未进真正get前可等多轮60秒。原日志/测试hash保留，未以订阅cancel等同网络cancel。

已接active lease、bounded logical broker与每attempt独占client；普通离页pause不失败逻辑Future，ACK后才重用HTTP槽，真实并发仍≤10。上层FCM准入委托broker，不fork第三方；私有hint不上网。canonical磁盘key保留，managed内存key与无owner路径区分、独立消费者pin。Popular切页和TV保留pane均有显式scope；保留已绘制旧帧，邻页不创建unowned替代。

独立审查发现ChatBadge仍直接provider导致离房pin旁路，已迁移同一owner组件，保原height/contain/semantic/gap，memCacheHeight及loaded builder兼容透传；background emote仅2active保原pin，不误杀其它可见工作。

## 实际验证

pure broker8+real HTTP6合计14通过，覆盖cancel ACK、sameURL、late reply、capacity、TTL、dispose；旧TTL测试FakeAsync外层teardown死等已在测试正文close+pump修正，第一次中断的runner即使返回0也不计通过。manager新增6+原cache6共12通过，验证已有磁盘字节复用/0新HTTP、unmanaged pin、epoch、hint剥离。

UI lifecycle5通过：inactive不建网络、已完成frame保留、路由/嵌套/共享owner与有限retired retry；真实ChatBadge3通过。真实Popular A→B→C使用public manager、真实worker和loopback、单槽，A已发header+首字节仍held时C HTTP开始并绘成1x1 RawImage，B不发图/A不重启，暖API仍保留。完整Popular31与chat/badge相关47通过。

集成最初假红的C FileInfo/68B/CRC/独立codec都正确，真实image首次在FakeAsync resolve会永远pending；用当前SDK image_test.dart原有runAsync包络方法修测试，不改生产/不precache/不加ImageStream listener/不放宽绘制断言。另测试驱动FCM现有10s housekeeping后再关memory store，原业务断言保持。完整gates和正常成品仍待重新冻结执行。
