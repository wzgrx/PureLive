# 从 Neon 6.0 到 Astra

行为基线为 [Neon 6.0](https://github.com/wzgrx/PureLive/tree/9e67030e1059b07fceb4c97540c06ff318ae108e)。[设计交付清单](../design/board-code.csv)中的 8,893 项记录对应可编辑设计和组件，不代表正式应用完成度。

## 反馈基线

2026-12-13 首次取回 [251 个 issue 和 105 个 PR](feedback.csv)，覆盖公开接口可见的全部状态、745 条讨论、11 条评审、4 条行内评论。42 条记录在关闭后还有 68 条外部回复。编号 67、354 查询为 404，内容不明。105 个 PR 中合入 103 个，157 和 346 关闭未合入。原讨论、日志与附件请从表中链接查看。

[验收主题](acceptance.csv)用于划分后续核对任务。表中原仓库的关闭状态与 Astra 复验分开。首次整理包括编号、主题、讨论统计及历史风险，尚未完成所有正文、补丁、附件和实机逐项复核。

## 架构

- `packages/contracts` 保留稳定房间身份、能力、失败类型、存储及播放器接口。平台 ID 统一小写，房间标识只有十个来源折叠大小写。
- `packages/application` 按请求代次管理播放会话，等待旧播放器释放，确认首帧才记入历史。弹幕按呈现时钟、文字宽度及前方速度分配空间。
- `packages/providers` 负责平台数据和媒体选择。网络由外部注入。已接入哔哩哔哩、斗鱼、虎牙的部分访客能力，以及直链和 IPTV。[35 个来源](sources.csv)描述原版工厂，未接入项仍需实现。
- `packages/adapters` 管理网络和 SQLite。原版的 [22 张表](storage.csv) 与 [358 个设置键](settings.csv) 分别跟踪。现有预览合并只读旧库，不自动迁移账号、密钥或未覆盖的数据。历史配置的播放比例、语言、编码偏好和每页数量已有兼容转换。
- `packages/media` 封装播放后端。手机与电视的 Media3 由 Android 宿主按纹理 ID 隔离。桌面与 Apple 使用 mpv 接口。原版 [26 个原生通道](channels.csv) 尚需逐项重做。
- `packages/presentation` 装配 [Studio 控件](../native/astra_ui/)和业务状态，复用已有组件包作为设计系统。`apps/client` 负责应用入口、平台通道、依赖装配和文件交互。macOS 和 iOS 编译在独立的 Apple 工作流进行，产物不签名、不发布。

## 第一批证据

| 项目 | 已观察到的结果 | 后续核对 |
| --- | --- | --- |
| 播放与 #49 | Android 16 x86_64 模拟器在哔哩哔哩 1080P 房间使用 Media3，连续切换三次，返回关注。四次创建和释放配对 | 老电视、多平台、解码降级、长时间播放 |
| #355 | 突发、重复时间戳、变速、停顿的排轨间距回归通过 | 网络弹幕、表情和礼物混排、K90 |
| #356 | 背景与弹幕分层，过渡有常驻底色 | 长时间帧率、真实背景大图、切页测试 |
| #357、#358 | Android 返回交给系统，设置项共用行标题样式 | 电视全部二级菜单、遥控器和 Sony 安卓 9 |
| #266、#300 | Linux 虚拟显示器实测 640×360，48 kHz，PulseAudio 输出，软件解码 | 多音频后端、物理扬声器和显卡硬解 |

尚待接入的大项包括其余平台、完整聊天与账号、回放、录制和多画面的剩余能力、局域网与投屏、完整数据迁移、自动更新和各端生命周期。跨端功能验收完成前不以阶段构建替代正式客户端。
## 电视路径验证

[Apple CI](https://github.com/wzgrx/PureLive/actions/runs/49018444829)在 e2d45d5a0 完成 macOS 调试和 iOS 无签名调试编译。该记录不覆盖后续提交或 Apple 真机。

Android TV API 36、1280 × 720、160 dpi，使用独立模拟器。安装后全程使用方向键、确认键和系统返回键。进入[设置](tv/tv-b.png)，选择导航与平台，打开 [IPTV 设置](tv/tv-list-b.png)，单按返回后[焦点仍在 IPTV 设置](tv/tv-list-return.png)。上移两次打开[首选平台](tv/tv-preference.png)，返回后[焦点落回首选平台](tv/tv-preference-return.png)。另核对了背景设置和平台选择列表。以上路径未出现连续退两层。未在原反馈机型 Sony KD-65X8566E、Android 9 复核。


## 访客直播验证

在 Linux 原生窗口中依次播放虎牙、斗鱼、哔哩哔哩。按 Esc 离开每个房间，历史页核对三条记录。虎牙实际窗口中有弹幕与粉丝牌。单独的联网检查在三站均收到真实消息，验证结果依赖当时平台与房间状态。各端尚未验收账号、全部清晰度、长时间断线恢复、回放和录制。

Android TV 模拟器用方向键选中热门卡片，进房后控制栏自动收起，按确认键恢复，返回焦点停留在原卡片。哔哩哔哩和斗鱼均有直播画面。某个直播间曾触发 Media3 的 BehindLiveWindowException，已加入两次有界重新定位，尚无可控重现后的恢复证据。

离线验证分别位于 [会话和存储](../apps/client/test/workflows_test.dart)、[消息处理](../apps/client/test/chat_test.dart)。后者覆盖压缩消息、游客昵称、混入其他房间的消息、去重、删除和积压上限。联网检查单独放在 [tool](../apps/client/tool/)，日常本地测试不访问平台。

## 网络电视

在 Android TV 模拟器从设置打开 IPTV，首次下载 164 个频道。当天的默认 XMLTV 去重后有 33,309 条节目，其中 55 个频道自动对应，其余可手动指定或导入自己的节目表。频道目录与节目表来自外部服务，数量和可用性会变化。移除内置列表，覆盖安装后[仍为空](tv/tv-no-default.png)。手动恢复后，按一次确认[启用同步](tv/tv-daily-on.png)，再次按下[关闭](tv/tv-daily-off.png)。

在同一台模拟器搜索本地 RTP 单播地址，向回环接口发送 H.264 和 AAC 合成测试信号，采用 MPEG-TS、RTP 负载类型 33。播放器从[第 86 帧](tv/tv-rtp-frame.png)推进至[第 167 帧](tv/tv-rtp-frame2.png)。Android 的 UDP、RTP 接收器按数据包提取 188 字节的 TS 单元，和普通网络媒体分开。尚未核对家庭组播网络、弱网乱序、Windows 和反馈设备。

[定向回归](../apps/client/test/guide_test.dart)覆盖并发删除、重开、恢复、跨时区和午夜边界、手动匹配优先级、同名频道隔离、失败回退与同步切换。

## 播放与线路

哔哩哔哩的联网样本显示 12 条候选，包含 AVC 和 HEVC。请求原画 10000，实返超清 250。斗鱼返回四个档位，实测从蓝光 4M 切换至高清。可通过 [variant_probe.dart](../apps/client/tool/variant_probe.dart) 手动复核，结果随直播间和访客权限变化。编码偏好只在已有可选项内匹配，未识别时不猜测。

[会话测试](../apps/client/test/playback_test.dart)验证旧请求失效、一次软解、最多两条不同的备用线路以及失败时不记录历史。播放设置可关闭自动恢复。Android 已加入缓冲超时、会话级音频增益和资源释放，x86_64 调试编译通过。真实扬声器、旧电视连续换房、长时间播放和驱动兼容仍需要目标硬件。

## 多画面

[Studio 画布 233–250](../native/astra_ui/lib/src/multiview.dart)使用受控布局。实际应用的[选台与操作](../packages/presentation/lib/src/wall.dart)按房间身份向[多路会话](../packages/application/lib/src/mixer.dart)提交可见名单。格子交换保留解码器，关闭和缩容先释放。初次打开前设置音量。

Linux 在虚拟显示器从历史选择两路直播，检查 M 静音、F 全屏、操作栏收起、Esc 退出。Android TV 模拟器用热门页中的四个房间同时播放，切单路时 Media3 创建 4、释放 3，返回后创建 4、释放 4。使用模拟器点按选台，尚未核对低内存电视、长时间轮播、混音输出和多路同时重连。

## 录制

[任务调度](../packages/application/lib/src/recorder.dart)与[录制文件](../packages/adapters/lib/recordings.dart)独立于播放页面。Linux 开发包使用本地 HLS 合成信号，在播放器开始录制，回到录制中心查看并重启后播放。定向验证用同一片段重复构造清单，核对只写 1,842,400 字节，关闭开播自动录后任务仍保留。桌面使用本机 FFmpeg 生成 MP4，ffprobe 检出 640×360 H.264 和 AAC 两条流。

Android TV 测试在开发包私有录制目录预置相同的 TS，通过应用菜单调用 Media3 Transformer 后得到 1,736,744 字节 MP4。ffprobe 检出 H.264 14.083 秒与 AAC 14.037 秒，原始文件保留。系统文档选择器是占位应用，已验证[下载目录导出](tv/tr-export.png)的原片大小和[播放 MP4](tv/tr-play.png)。未做 Android 后台持续录制、Apple 实机、长流中断或完整协议兼容性验收。

## 关注刷新

[刷新调度](../packages/application/lib/src/follows.dart)按平台分组，每批 20 个，最多同时两个批次。缺项或身份不匹配时，最多三个单间请求。限流后停止为该平台派发本轮补查。刷新仅更新库中仍关注的记录，保留未确认状态。哔哩哔哩旧关注通过详情补 UID 并保存，下一轮可参与批量刷新。[离线回归](../apps/client/test/follows_test.dart)覆盖 23 个关注的分批、错误归属与请求失败。

[联网核对](../apps/client/tool/status_probe.dart)中哔哩哔哩 4/4 批量确认。斗鱼 hoverRoomInfo 这次返回 showStatus 但缺少 videoLoop，4 条均按未决处理，单间详情 4/4 补齐。该样本没有节省斗鱼的请求数。虎牙按单间查询。尚待接入其余平台和登录状态。

## 房间工具与资料合并

对应画布 1575、1576、1589 和 1590，采用窄屏底部面板与宽屏对话框。[资料回归](../apps/client/test/profile_test.dart)核对压缩前后身份、原有备注、关联的双向查询、标签、观看次数、替换范围、清空历史和排除媒体地址。另有显式旧库副本读取，支持从 room_notes、room_associations、tags 与 room_tags 提取资料。未识别的表留在原文件。备份中仍存在未映射的历史字段，尚未验收远程存储、账号迁移与所有机型的文件选择器。
