# A09.16 记录

## 红回归和实现

T0=052e原pipeline真实loopback4失败/2保护通过；worker整图读取和FCM共享10槽FIFO使离页旧请求继续占用，新站未进真正get前可等多轮60秒。原日志/测试hash保留，未以订阅cancel等同网络cancel。

已接active lease、bounded logical broker与每attempt独占client；普通离页pause不失败逻辑Future，ACK后才重用HTTP槽，真实并发仍≤10。上层FCM准入委托broker，不fork第三方；私有hint不上网。canonical磁盘key保留，managed内存key与无owner路径区分、独立消费者pin。Popular切页和TV保留pane均有显式scope；保留已绘制旧帧，邻页不创建unowned替代。

独立审查发现ChatBadge仍直接provider导致离房pin旁路，已迁移同一owner组件，保原height/contain/semantic/gap，memCacheHeight及loaded builder兼容透传；background emote仅2active保原pin，不误杀其它可见工作。

## 实际验证

pure broker8+real HTTP6合计14通过，覆盖cancel ACK、sameURL、late reply、capacity、TTL、dispose；旧TTL测试FakeAsync外层teardown死等已在测试正文close+pump修正，第一次中断的runner即使返回0也不计通过。manager新增6+原cache6共12通过，验证已有磁盘字节复用/0新HTTP、unmanaged pin、epoch、hint剥离。

UI lifecycle5通过：inactive不建网络、已完成frame保留、路由/嵌套/共享owner与有限retired retry；真实ChatBadge3通过。真实Popular A→B→C使用public manager、真实worker和loopback、单槽，A已发header+首字节仍held时C HTTP开始并绘成1x1 RawImage，B不发图/A不重启，暖API仍保留。完整Popular31与chat/badge相关47通过。

集成最初假红的C FileInfo/68B/CRC/独立codec都正确，真实image首次在FakeAsync resolve会永远pending；用当前SDK image_test.dart原有runAsync包络方法修测试，不改生产/不precache/不加ImageStream listener/不放宽绘制断言。另测试驱动FCM现有10s housekeeping后再关memory store，原业务断言保持。完整gates和正常成品仍待重新冻结执行。

## 5.8.0 构建5152交付收尾（D-102）

程序源码「137555c765e51bacd13920c973f1b38df936f47d」，源树「f574ff9dde9b38b5b03842767cd8a82cbd58d04f」，源码PR https://github.com/wzgrx/PureLive/pull/305 已普通合并到「68c75ff05cfef7ecbed5c1bde98971a46682fcb3」，合并树与冻结树一致。应用版本5.8.0、构建5152、独立标签「v5.8.0+5152」；版本日历2026-12-03，实际验收时间见凭据。

关注卡片的主播名称独占文字行，时长不再挤压名称；封面布局的时长放封面底部，紧凑布局另起一行。外观设置支持时长显示开关及不滚动/主播名称/已播时长三选一，默认不显示时长且不滚动；仅溢出时滚动，隐藏显示项保留选择，减少动画时保持静态，移动端和桌面端分别保存并支持备份。

本构建正式版本 https://github.com/wzgrx/PureLive/releases/tag/v5.8.0+5152 已由实际public/latest读回确认。本轮完整14成员源码门禁、同源十包与校验文件、匿名完整字节和SHA256、正常客户端、卡片设置与备份、Apple和五平台原生文件/中断录制、Linux音频均要求本轮实际新证据。未变的原功能或游客场景可按逐路径空diff与SHA256相等的独立证明继承，原凭据保留原实跑源码，未伪装成本轮重新运行。具体值和日志哈希保存在新构建的验收凭据中，不沿用旧精确分类数或音频频率。

此前35条issue的评论GET正文/关闭GET状态和8项贡献合并继续作为独立历史证据保留，以实际祖先关系及文件哈希关联本源码；本次不重复评论、关闭或合并。#285仅原补充评论，#96维持拒绝。

旧更新源PR https://github.com/wzgrx/pure_live/pull/49 已实际合并，两个canonical JSON匿名读回哈希与本轮payload一致。全部旧历史条目保持内容及顺序；旧门禁仅按本轮两JSON精确输入的六项历史失败比较记录，限定授权不扩展到其他版本或现代完整14门禁。

原电视/Windows显卡多屏、Apple M5发热、Linux原GPU/驱动/Wayland与真实账号仍保留原场景复验。软件/模拟或诊断证据不写作原设备或真实账号通过；功能任务维持待真机。

本节由公开交付证明生成。现代元数据提交前仍必须生成文档索引、核对仅元数据差异并通过完整14门禁；本计划不创建该未来门禁或合并的成功标记。
