# 从 Neon 6.0 到 Astra

行为基线为 [Neon 6.0](https://github.com/wzgrx/PureLive/tree/9e67030e1059b07fceb4c97540c06ff318ae108e)。[设计交付清单](../design/board-code.csv)中的 8,893 项记录对应可编辑设计和组件，不代表正式应用完成度。

## 开发与验收

### 交付目标和当前阶段

在 `astra-6.3-max` 上完成 Neon 6.0 的功能重写，交付 Android 手机、平板和 TV，iPhone、iPad，Windows、macOS 和 Linux 客户端。保留用户数据、升级兼容性和既有操作习惯。按 [35 个来源](sources.csv)、[358 个配置键](settings.csv)、[22 张数据表](storage.csv)、[26 个原生通道](channels.csv) 和 [反馈记录](feedback.csv) 查漏。新反馈、评审和关闭后的回复保留原编号，按根因合并处理。

当前处于集中验收和修复阶段。每批先查最新提交、工作树、原任务日志和已有产物。Linux 发布构建启动、Windows 定向播放、Android 模拟器等结果只覆盖记录中的场景。优先解决启动失败、崩溃、数据丢失、迁移和播放中断，再处理功能差距、交互、性能和视觉。线上来源、原用户设备、Apple 各端和完整视觉核对仍需按项取证。

### 实施顺序

1. 单路开发，按模块批量完成改动。对反复出现的问题，先明确状态归属、资源生命周期和数据流，优先重构共享实现，隔离平台及来源差异，清理失效的补丁。独立问题就地修复。
2. 从搜索、链接、关注进入直播或回放，贯通账号、弹幕与醒目留言、字幕翻译、切换和恢复。分别核对录制、多画面、投屏、系统控制、备份迁移与更新。界面变动同步 Studio，逐项关联 Neon 参考、设计、客户端源码和实渲染。自动检查、目视审核分开记录。
3. 采用经过验证的最新兼容稳定工具链，记录依赖限制。优先本地构建，普通提交和推送不触发 CI。Apple 构建按需手动启动。

### 测试范围和停止条件

| 改动范围 | 需要回答的问题 | 本批何时结束 |
| --- | --- | --- |
| 单个缺陷或界面 | 原操作能否复现，修复后结果是否符合预期 | 原失败项和直接相邻路径通过，未涉及的模块沿用有效证据 |
| 共享逻辑或跨模块流程 | 正常路径、关键边界和失败恢复是否正确，状态会否串到下一次操作 | 用一组样本覆盖同一根因，在受影响入口验证关键流程 |
| 平台或性能差异 | 在对应宿主上，输入、生命周期、权限或资源消耗有何变化 | 按改动选取触控、键鼠、遥控、旋转、前后台或弱网场景，性能用同条件前后对照 |
| 冻结候选版 | 同一提交能否在各端安装、升级并完成关键操作 | 集中执行完整门禁和多端构建，核对签名、数据保留与关键路径，修复后按影响范围更新证据 |

优先复用已有样本。记录提交、环境、输入、预期与实际结果。代码、依赖、环境和输入未发生相关变化时沿用原结论。只有出现新风险、证据冲突或影响面扩大时才追加回归。避免为凑数量重复截图、重启模拟器或试播。日志必须能证明预期行为，脚本退出成功本身不足以验收。

同步开发分支后核对远端提交和工作流。已编码、已构建、模拟器、真机、线上验收和正式交付分别记录。外部条件缺失时列明缺口，继续其他工作。合并前核对分支独有成果，按授权和验收证据分别处理 PR、issue、测试包与正式发布。

## 2026-12-21 工作区集中验收

### 恢复本地互动记录

- 本机有 2,000 条无日期文字，导入一条带时间的弹幕。预览后另一窗口追加一条，预计新增和移除数量仍各为 1，实际将移除的记录已经变化。旧实现直接写入。现在[预览与提交共用排序和去重规则](../packages/adapters/lib/interactions.dart)，[提交前在事务内核对记录](../packages/adapters/lib/legacy.dart)。受影响的记录变化时重新预览。没有可新增内容时禁用该选项。
- [设备传输回归](../apps/client/test/profile_test.dart)及旧库导入共 20 项通过。Windows 临时 SQLite 双连接另验同键改文、写入中断回滚、重试、清空与满容量同时间戳。中断后逐行比较内容和排序均未变化。使用合成样本，尚未覆盖原设备的旧库升级。
- 更新 14 份语言资源后，本地 Flutter 3.50.3 通过 8,893 项组件用例与 96 项行为用例。离线 Studio 修复取消全选时找不到分组函数的问题。Chromium 核对 7 个旧库入口、9 种恢复预览和 2 个接收预览，单独勾选互动、取消与移除提醒符合预期。以上不代表原生客户端真机验收。

### #360 暂停定位到分片首尾

- Windows 26300、mpv 软件解码、40 分钟本地 HLS，每秒 8 帧，每段 6 秒，第 20 分钟无标记重置时间戳。暂停跳到 19 分 59.990 秒，原生读数跃至 94,249.717 秒，12.5 秒内未确认落点。独立核对该段实际可定位上界为 5.875 秒，直接定位到 5.898 秒已越界。下一段第一帧在 23 毫秒，定位到第 1 或 20 毫秒时原先分别等待 4,548 和 4,549 毫秒。
- [分片定位](../packages/media/lib/astra_media.dart)优先使用[完整可定位区间](../packages/media/lib/cache_reader.dart)。目标早于首帧则保留开窗画面。目标略超末帧时仅在解复用器已读至文件末尾或缓冲时钟出现明显断层时取区间末帧，最多回退 250 毫秒。直播回退仍要求目标完全在有效区间内。
- 11 次暂停定位通过。重置前 10 毫秒的目标在 311 毫秒内完成命令，实测画面与 19 分 59.875 秒相同。重置后第 1、20 毫秒与首帧相同，命令分别为 538、279 毫秒。普通连续段尾仍跨段取帧，整片倒数 10 毫秒定位命令从 4,538 降至 538 毫秒。时间不含后续画面确认。定向分析与 33 项回放时钟测试通过。原机长时播放与实际线上片源边界待复验。

### Windows 调试宿主冷启动

- 首次运行完整翻译探针时，在载入分片索引前退出，代码为 `0xC0000005`。该次首次初始化输出 `NativeReferenceHolder: Located`。本机锁定的 media_kit 1.2.6 在 Debug 下只按进程号查找热重启记录，进程号重用会把上次进程的记录当作当前状态。未取得原崩溃堆栈，归因仍属推断。
- [Windows 进程入口](../apps/client/windows/runner/main.cpp)在初始化 Flutter 前仅清除当前进程号对应的调试记录。记录占用时明确报错退出。Dart 热重启不重复进入此处。正常从原生主函数返回时再清理，直接退出进程仍可能留文件，所以下次冷启动独立处理。不影响 Profile 和 Release。
- Windows 26300 上用独立临时目录核对首次启动、残留、进程内保留、文件占用与释放、退出清理及相邻文件保留。重新编译 Debug 原生宿主，在相同 Flutter 调试程序上确认新分配记录，连续定位丢弃旧请求，模拟服务收到音频，暂停后停止识别并退出 0。探针直接退出后保留记录。尚未实测 Flutter 热重启。

### 回放拖动后的翻译取音

- Windows 26300 调试宿主，40 分钟本地 HLS、mpv 软件解码。在 28 分 41 秒定位时，播放器先读完 4 段，画面确认后才重新订阅。修复前确认后 3 秒仍无音频帧，修复后在相同的 8 次媒体请求内得到 10 帧，首帧与画面同为 1,721,625 毫秒。
- [取音](../apps/client/lib/playback_pcm.dart)仅对已经订阅的索引录像暂存目标分片和有上限的连续后续分片。新跳转替换旧请求。[翻译宿主](../apps/client/lib/translation_host.dart)等画面确认后再恢复识别，手动暂停、切房、后台、锁屏、投屏、关闭或等待超过 15 秒会取消暂存。此项不增加上游取流。
- 定向分析及客户端取音、翻译与预算共 18 项测试通过，已启用 FFmpeg 用例。另用完整翻译宿主和本地模拟识别服务核对，静音段未发起识别，加入测试音后收到 128,044 字节 WAV。相隔 80 毫秒发起两次跳转，旧请求返回失败，新位置收到音频，暂停后 1.1 秒内无新请求，识别状态已暂停。未接入真实云端，未验证翻译质量、其他平台和原反馈设备。首次加载完整翻译调试宿主在播放缓冲阶段异常退出，返回 0xC0000005，发生在创建翻译控制器之前，未找到对应转储，同一程序再次启动通过。冷启动处理与证据见上。

### #360 虎牙长录像分片内定位

- Windows 26300 调试宿主，内存库、mpv 软件解码、静音视频。公开录像 `1137734050` 的 350 档时间轴约 10 小时 34 分。倒数 55 秒处的目标位于分片内 2,082 毫秒。原来带起点重开时，暂停读数先到 2,081，再变为 6,312 毫秒。提前一段重开仍显示同一错误帧。相邻四段各 150 帧，每段仅起点一个视频关键帧。缓冲进度已超过目标时直接跳转也复现。
- mpv 先暂停打开目标分片，核对新入口和可定位区间，再执行段内定位。零点直接解首帧。缓存区间与直播回退共用读取逻辑，回退保留原有三秒最小跨度。缓存不足时保留一次限时原生定位，慢网下仍需核对。
- 实际播放到 5 小时 17 分附近后前后跳 10 秒，暂停定位到 8 小时 20 分附近，快进、原画切 350 档均保持暂停。对同一分片的两个目标，原生位置偏差分别为 3、21 毫秒。后者再次取帧一致，播放和退出续播通过。最终一轮共 14 次取帧，8 次定位命令用时 623 至 1,567 毫秒，未计后续出帧。
- 40 分钟合成录像在第 20 分钟无标记重置时间戳。复验跨段、自然过界、倍速连续拖动、暂停换档与续播，25 张取帧中换档前后、两次片头、两次重置起点分别相同。定向分析和 33 项回放时钟测试通过。公开样本非反馈原片，直接跳到远端时间点，不代表连续观看数小时或 Windows 10 原机验证。

### 22 表联合迁移与观看事件容量

- 在 Windows 用 `9e67030e1` 的主库与 IPTV 建表语句创建 22 表、36 行合成样本。先默认合并，再选本地观看事件、互动、WebDAV 地址和电视资料，重复合并并重开。核对关注顺序与时间、历史、分区、屏蔽词与用户、标记、空标签说明与房间标签、备注、关联、设置、礼物与聊天、节目源绑定、频道收藏、回看标识和微秒时间。未知旧值和保护数据仅计数，地址另选，旧登录信息不迁移。原库 SHA-256 前后一致。
- 从新库导出含电视和互动的备份到另一个空库，重导无重复。再从原库补齐节目表，没有新增重复列表。核对本地观看事件不进入普通备份，手动开启、去重与关闭有效。此项是同一台电脑上的独立数据库验证，未覆盖真实设备间传输、全部字段组合或真实网络播放。
- 复现事件满 10,000 条时旧记录写入后立即被裁掉仍报告成功、同时间挤掉原记录。改为预览可保留的新增事件及被移除的本机事件，提交前核对具体记录。定向分析、5 项旧库测试、15 项资料测试通过。离线 Studio 已验证三种桌面布局各两个入口和 iOS 备份入口的数量提示、选择与取消。

### 观看历史与访问日志的主播冲突

- 复现同一房号有两名主播时，本机卡片虽未被覆盖，外来访问日志仍令观看次数从 1 变为 2。预览与写入现在共用按房间核对的结果，冲突时跳过卡片、时间和访问记录，保留其他房间。历史有冲突时禁止该组替换，提交前复核具体冲突集合。
- 定向分析通过。资料恢复 15 项和旧库迁移 4 项通过，含真实导出再导入、仅选择历史、重复合并、冲突数量一致但房间改变。离线 Studio 的 Windows、Linux、macOS 两个入口和 iOS 备份入口均已检查提示和选项。
- 另用 `9e67030e1` 两份建表定义生成 22 表 SQLite 样本。在 Windows 上导入 270 条虚构小红书历史，按时间降序第 1、256、257、270 条主播不符。重开后这 4 条保留本机信息，另外 266 条更新，顺序正确，每间仍只有一次访问，重复合并无变化，源文件 SHA-256 一致。本次仅填充 history，其他表未做数据往返验证。真实跨设备升级仍待验证。

### 桌面旧版资料目录

- 核验 [6.0 预发布](https://github.com/wzgrx/PureLive/releases/tag/v6.0.0%2B6000) Windows 便携 ZIP 和 Linux x64 压缩包的 SHA-256。Windows 可执行文件的公司与产品名为 `com.mystyle`、`纯粹直播 Pure Live`，Linux 的 `pure_live` 含应用标识 `com.mystyle.purelive`。结合旧版目录选择逻辑，补齐只读安装回退、XDG 数据目录和 macOS 应用支持目录。只在所选根内检查固定路径。
- Windows 和 WSL Linux 临时目录各识别 9 份样本，忽略无关同名文件，拦截文件变化和非空 WAL。Linux 另验目录与文件链接。定向分析通过，迁移 4 项、资料恢复 13 项通过，含从 Roaming 样本预览旧库、合并、重复合并和重开。离线 Studio 在三种桌面布局各验两个入口及 iOS 对照。尚未验证原安装环境的系统选择器、真实升级和 macOS 文件访问权限。

### Apple 升级标识、版本和资料预览

- [6.0 预发布](https://github.com/wzgrx/PureLive/releases/tag/v6.0.0%2B6000)没有 Apple 安装包。核验 [5.9.0 发布附件](https://github.com/wzgrx/PureLive/releases/tag/v5.9.0%2B5153)中两份 IPA 和 macOS 通用 ZIP 的 SHA-256 及 Info.plist。三份构建号均为 5153。iOS 主程序为 `com.mystyle.purelive.liu`，扩展后缀为 `.ShareExtension`。macOS 为 `com.mystyle.pureLive`。仅在 [Release 升级构建](../apps/client/README.md#apple-构建和旧版资料)选择对应标识。普通开发包继续隔离。
- Apple 系统版本采用三段数字，构建号取 pubspec。客户端另外保留开发版后缀，避免将开发版误判为同构建号的正式版。本地 Dart 版本比较、诊断及升级入口分析通过。通过配置展开与合成包检查两套标识，故意混入错误主程序标识或不同分享组均被拒绝。
- macOS 增加同一应用支持目录下的旧库预览，仍提供文件和目录选择。旧库导入 3 项回归通过。另用 Windows 上模拟的 macOS 目录和 5.9.0 表结构，核对仅预览、只合并关注、再完整合并、重复合并和重启。已有主播名、关注时间和本地开关保留，旧库字节不变。离线 Studio 在 Mac 的迁移页和备份页、Windows 备份页、Linux 迁移页与 iOS 备份页验证各自入口及取消操作。
- [首次 Apple 作业](https://github.com/wzgrx/PureLive/actions/runs/50754538824/job/156618925322)在 `4c1ed24dc` 上完成 iOS 未签名 Release 编译和成品检查。Runner.app 92.4 MB，主程序与分享扩展版本均为 6.3.0+16300，标识与 5.9.0 匹配。该作业整体失败，原因是 macOS 的 Finder 回调仍使用 Objective-C 方法名。按编译器要求换成 Swift 的 `handleOpen(_:)`。
- [macOS 单端复验](https://github.com/wzgrx/PureLive/actions/runs/50757248336/job/156627733121)在 `f50a73e02` 上通过，Release 产物 PureLive Astra.app 192.8 MB，标识 `com.mystyle.pureLive`，版本 6.3.0+16300。iOS 跳过。保留 [手动作业](../.github/workflows/apple.yml)，按平台选择，普通推送不触发。
- 两次作业只检查构建输出，未上传应用。iOS 尚未复编后续的开发版后缀调整。正式交付前还需同一候选提交构建、签名及 App Group 权限、真机覆盖升级、实际资料保留、分享文档与 Finder 打开文件验证。

### 房间卡片与关注空页面

- [卡片编辑器](../packages/presentation/lib/src/card_style.dart)和关注列表共用尺寸与密度规则。14 份语言资源各补 17 项，在线、热度、人气和已播前缀按界面语言显示。隐藏的字段保留滚动选择。电视仅焦点卡片按所选字段滚动，默认保留 #112 焦点长标题行为，减少动态效果时静止。
- 英文 640×360、150% 字号下，关注空页面原先向右溢出 19 像素。修复后，Flutter 组件环境的 360×760、740×360、820×1080、960×540 和 640×360 五种布局均通过卡片编辑、隐藏提示、取消、保存和手机与大屏配置隔离检查。后两组另用方向键和确认键验证选择时长、返回原行和向上移动。尚未在电视实机复验。
- [共享组件](../native/astra_ui/test/following_test.dart)和[展示层](../packages/presentation/test/translation_presentation_test.dart)静态分析通过，8,893 个设计场景、96 项组件行为和 7 项展示层测试通过。离线 Studio 的 Android 卡片页在 Chromium 中完成三档滚动切换和时长显隐验证。自动场景结果与逐图目视、实机验收分别记录。

### Android 安装标识、同机迁移与版本号

- [#188](https://github.com/wzgrx/PureLive/issues/188) 涉及安装标识。按 GitHub 附件摘要核验 [5.9.0](https://github.com/wzgrx/PureLive/releases/tag/v5.9.0%2B5153) ARM64、[6.0.0](https://github.com/wzgrx/PureLive/releases/tag/v6.0.0%2B6000) ARM64 和 x86_64。三个预发布包均为 `com.mystyle.purelive`，签名证书 SHA-256 相同。实际版本号依次为 7153、8000、10000，旧文件名里的构建号遗漏了 Flutter 分架构偏移。6300 低于三者。新客户端从 16300 起统一构建号，分架构包不再累加偏移。默认开发标识继续独立，只有显式指定[升级构建参数](../apps/client/README.md#android-覆盖升级)的 Release 使用旧包名。
- [移动端迁移](../apps/client/lib/transfer_views.dart)仅在用户选择读取旧库时探测本应用支持目录中的 `pure_live.db`。沿用导入预览、范围选择和确认，不主动导入。旧库存在已提交的 WAL 日志时，在临时副本重建索引。独立目录选择仍只接受已关闭的库。[旧库测试](../packages/adapters/test/legacy_import_test.dart)验证 WAL 独有记录、主库与日志字节不变及回滚日志拒绝，文件内 3 项通过。
- Android 9 x86_64 模拟器使用单独包名和临时证书，先安装无业务代码的 5153 样本并写入合成 v4 SQLite，再覆盖为开发包 6300。取消预览后零导入，确认并重启后保留 1 个关注和 5 项设置，旧库摘要不变。第二次独立模拟核对了英文导入提示及主题设置。以上是过渡构建，正式签名和真机另验。
- **真实预发布包覆盖**。独立 Android 9 x86_64 模拟器安装 GitHub 的 6.0.0+6000 x86_64 APK，SHA-256 `fb17595fb039600d4b52c284072760c01b65b2f4b524bc59e6050c043d47b76a`。在旧版选取[深色和纯黑背景](upgrade/android9/neon-theme.png)，[关闭多画面、打开平板底栏](upgrade/android9/neon-layout.png)。本机环境变量尝试仍输出独立包名，改用显式 `--android-project-arg=pureliveReleaseIdentity=upgrade`，实际产物为 `com.mystyle.purelive`，版本 16300。隔离构建副本仅额外指定与旧预发布包一致的调试签名，APK SHA-256 `bf54bc863c9d1430c588833d1e5a122bd1cb31940bc8fe227e562915e3af4104`。覆盖安装成功，UID 10071 保持不变。[选择本机旧库](upgrade/android9/source.png)后[预览](upgrade/android9/preview.png)显示 7 项设置、2 张表保留在旧库。手动合并并强制停止后重启，[底栏](upgrade/android9/home.png)、[深色与纯黑](upgrade/android9/astra-theme.png)和[多画面关闭](upgrade/android9/astra-layout.png)仍生效。当时发现的英文卡片编辑器中文残留，已在后续的房间卡片回归中处理。
- 以上只验证 x86_64 模拟器上的一条升级路径。未验证正式签名、旧账号、生产资料、其他 ABI 实机或 Apple 升级。仓库未加入签名材料，未上传测试包。
- [Studio 代码定位](../design/studio/client-links.json)同步本机与文件两条路径。离线浏览器复验发现另选文件引用了未定义的菜单函数。改用现有弹窗，平板备份页、手机迁移页均能预览、取消、另选示例文件并查看 SQLite 内容。离线编辑保存与重开通过。14 份语言资源更新后，组件包 8,893 个设计场景和 95 个行为用例通过。Dart 相关 5 个文件和组件包静态分析通过。

### 旧版电视菜单迁移与编辑

- 对照 5.9 的 `385bd41cb` 和 Neon 的 `9e67030e1`，两者都用 v4 SQLite 和分段备份。[隔离样本](../packages/adapters/test/legacy_import_test.dart)覆盖预览、合并、重复导入、关闭重开、导出和跨设备恢复。核对电视模式、菜单顺序、隐藏项、图标、多画面开关和字号。视频模式迁入 `tvPlaybackMode`，保留本机 `uiMode`。
- [组件回归](../packages/presentation/test/translation_presentation_test.dart)修复前在隐藏“热门”后失败，暂时停用的“多画面”从第二位移到可用菜单之后。[菜单编辑器](../packages/presentation/lib/src/tv_menu.dart)现在按修改项保存，移动时只替换当前组可编辑的位置。原用例及方向键移动确认通过。展示层所在测试文件 6 项、旧库导入文件 3 项和三份 Dart 文件静态分析通过。
- Android 旧包为 `com.mystyle.purelive`，当前开发包为 `com.mystyle.purelive.astra`，新库位于 `astra-v1/rooms.db`。本批验证手动导入路径。正式覆盖升级仍需核对发行包名、签名、版本号和原数据目录，在隔离环境验证升级后资料保留。

### 电视设置的焦点边界与返回

- 针对 [#357](https://github.com/wzgrx/PureLive/issues/357) 和 [#358](https://github.com/wzgrx/PureLive/issues/358) 补查方向键，复现独立的焦点问题。备份页只有四项，按到末项再向下，Flutter 空间导航会选中左下方的“系统与诊断”，下一次返回直接退出设置。短屏放大时外观页也能复现。[内容区单独管理方向导航](../packages/presentation/lib/src/television.dart)，保留左键、返回、Tab 和重入逻辑。展示层声明自己的 Material 图标资源。[回归用例](../packages/presentation/test/translation_presentation_test.dart)修复前失败，修复后展示层 5 项通过，相关静态分析通过。
- 中文 Flutter 测试宿主在 960×540 默认字号、640×360 的 150% 字号下，分别遍历六组共 81 个可聚焦选项，记录行边界和返回位置。各组末项向下均留在本组，返回一次均回到原分类。此项仅覆盖测试服务提供的设置行。Studio 的左键原先会从“聚焦时放大”跳到“导航与平台”。[预览](../design/studio/previews/television-preview.js)现在与返回键共用分组定位。浏览器在 tv、tvwide、fire 三种设置预览验证右、下、左、右、返回的实际焦点。
- API 28 AOSP x86_64 电视配置预置识别标志，英文调试包 6.3.0-dev.1+6300。系统按键在[内容末行](tv/android9/settings-edge.png)继续向下，返回一次到[原分组](tv/android9/settings-group.png)，右键恢复到同一项，前后截图哈希一致。960 dp 宽时[侧栏](tv/android9/rail-en.png)完整显示 Recordings。首页单次返回保留退出弹窗，取消后恢复同一侧栏项。APK v2 签名通过，SHA-256 `21e3fc9ca09cfa0dddda127c442557ea6e4ba996bb5454f3ab599a6a86b978a1`。Sony 实体遥控器单次按键是否被重复分发、设备自动识别和 5.x 数据升级仍需实测。

### B 站共用文件的分集续播

- [#161](https://github.com/wzgrx/PureLive/issues/161) 相关复核。不同分 P 共用同一 CID 时，旧记录只有内容编号和可能已变化的页码。详情页会拒绝有歧义的记录，但播放器仍可能跳到另一集的进度。用本地响应经过实际来源解析和会话，复现第二集误跳 30 秒、分段视频误开第二个文件。两个唯一 CID 重排对照正常。
- [同一份目录](../packages/contracts/lib/astra_contracts.dart)为选集、分段定位和播放时钟标明重复 CID。手动选集、连续播放、当前会话拖动和解码器切换仍保留。多页共用的 CID 不显示旧进度，不跨会话读写该时间，也不报告或消费有歧义的云进度。唯一 CID 仍跟随重排。番剧用独立剧集编号区分。
- [播放器回归](../apps/client/test/playback_test.dart)覆盖整段和分段两种文件，确认前进样本后核对保存的页码、整集毫秒数和旧记录。播放与回放时钟 39 项通过，8 个改动 Dart 文件静态分析通过。Windows 调试宿主运行实际播放器页面和 mpv，使用本地 120 秒录像、模拟 B 站响应和前台状态。第 2 集及从选集菜单切到的第 1 集首次核对均为 423 毫秒，原 30 秒记录保留。第 3 集独有记录在菜单显示 48 秒，切换后读到 48,209 毫秒。Studio 离线编辑保存重开通过。尚待线上目录、账号同步和其他平台实测。此场景与 #360 的长时间播放后回跳分开跟踪。

### 分集定位与自动连播

- Windows 调试宿主在本地三段录像的目录中插入重复首集，复现首集结束后停在原处。原脚本只记录了状态，遗漏对切集结果的断言。[分集队列](../packages/application/lib/src/replay_marks.dart)现在按目录顺序合并重复行，分 P 与 CID 共同定位。重排时只跟随唯一匹配的 CID，冲突时保留当前播放并允许重试。选集、连播、电视、配对遥控和系统媒体控制共用当前位置。
- [回归用例](../apps/client/test/replay_clock_test.dart)覆盖重复行、同 CID 多页、文件分段、目录重排、冲突与 SOOP 文件顺序。客户端回放、播放与聊天共 39 项通过，7 个改动文件静态分析通过。Studio 离线编辑、保存和重开通过。
- Windows 调试宿主用实际播放器页面和 mpv 解码本地合成录像，目录、前台状态与输入为模拟。确认顺序连播到末集不循环，目录迟到时草稿保留，手动切集后旧响应失效，读取失败可重试，重复行仅前进一次，共用 CID 时可前后切换并继续播至第三集。尚未核实 B 站在线目录、真实账号、电视焦点和各端实体媒体键。

### 本地弹幕输入与大字号

- [输入栏](../native/astra_ui/lib/src/live_room.dart)使用“仅自己可见”的浮动标签，读屏语义保留完整说明。直播、回放、全屏和 Studio 组件共用标签。保留发送双态、草稿和输入法组词保护。新增[窄屏回归](../native/astra_ui/test/live_room_test.dart)，用 280 dp、两倍字号检查标签与草稿间距、组词期间点按和确认发送。14 份语言表各增加 7 个键，原键值不变。
- [弹幕列表](../packages/presentation/lib/src/room.dart)中，Flutter 的 WidgetSpan 已经缩放子控件，昵称与徽章内部再次缩放导致两倍字号时文字明显偏大。现随外层段落缩放一次，电视共用徽章。将本地来源和历史标记与昵称分开，界面翻译内置标签，保留昵称、平台徽章和消息原文。[空状态](../packages/presentation/lib/src/room_layout.dart)按实际宽度、字体和可用高度排版，避免键盘上方残留半行提示。
- Android 17 AOSP x86_64 独立调试包，主入口运行本地合成录像。320 dp 英文环境下核对空白、输入、组词、发送和清空状态。初次两倍字号复现昵称被截断、空提示只剩半行和播完提示遮挡。改用画面内结束提示后，保持键盘打开，从第 56 帧到末帧 62 都能看到可见范围、原草稿和发送按钮。键盘发送后只出现一条消息，昵称、徽章正常显示。 自动连播在读取选集前后检查未发草稿，避免自动切换清空内容。在线多集切换、厂商中文输入法、实体机和读屏朗读待验。
- [Studio](../design/studio/client-links.json)离线预览已核对本地输入页、直播、回放和虎牙输入框。浏览器填入草稿后浮动标签保留且正文不含标签，编辑保存重开通过。组件包 8,893 个场景、95 个行为用例通过，客户端回放时钟与聊天会话 34 个用例通过，相关静态分析通过。上述证据仅覆盖所列场景。

### 录制任务与本地播放的界面复核

- Android 17 AOSP x86_64 模拟器，使用独立调试包的客户端主入口。复制上一轮模拟器中断后的任务库和录像，保留原库。使用 840 × 1810 像素、420 dpi 的窄屏窗口，关闭自动续录和更新检查。样本来自本机合成流。
- [录制中心](../packages/presentation/lib/src/record.dart)原先在英文环境混入中文按钮和标题，换场也建议检查目录。现在卡片和详情共用状态判断，按文件 ID 和录制房号核对旧片。换场提供进入直播间的入口，文件保存类错误保留目录检查。恢复说明紧随文件名，失败时间单独标注。目视核对英文默认字号、简体中文系统字号 1.4 倍下的任务卡片和弹窗。原因、时间、文件名、恢复提示和关闭按钮均可见。已保存任务与暂停的自动录制任务显示各自的操作。
- [本地播放](../packages/presentation/lib/src/room.dart)复用录制文件身份来识别内置标题，保留用户和平台提供的内容。从换场失败任务点播已恢复的 MP4，英文环境下标题和本地弹幕提示已本地化，画面从合成帧 11 走到末帧 62，进度显示 4 秒。此轮观察到输入框长英文提示省略，后续改为短标签，见上节。未验证线上换场后进入新场次、厂商实体机或其他宿主。
- 14 份语言资源各新增 28 条，原有键值未变。两个客户端源文件与组件包分析通过。共享语言输入变化后重新执行组件包，8,893 个设计场景和 94 个行为用例通过。[Studio 定位](../design/studio/client-links.json)和离线编辑保存回读通过。自动测试不计作逐屏目视核对，其他语言尚未逐一实测。

### Android 录制服务超时与进程中断

- Android 17 AOSP x86_64 模拟器，独立调试包调用实际录制调度、磁盘库、Android 前台服务和通知桥。用本机 HTTP 提供合成 H.264/AAC 直播流。按 [Android 前台服务超时调试说明](https://developer.android.com/develop/background-work/services/fgs/timeout) 临时将数据同步服务时限调为 11 秒。系统触发超时后，后台保存 TS 并结束服务，返回同一进程后转封装为 12.29 秒 MP4，未重新取流。手动暂停的监控保持暂停。已恢复系统原值 21,600,000 毫秒，关闭模拟器。
- [任务恢复](../packages/application/lib/src/recorder.dart)与旧片导出分开判断。原先换场时虽拒绝写入新节目，旧片稍后导出成功却把续录失败改成已保存。现保留续录失败状态及原因，正常下播不发送失败通知。记录换场标志，避免存入来源的原始报错。旧数据只有离线类别时显示通用离线原因。[详情](../packages/presentation/lib/src/record.dart)单列恢复文件提示。中断进程后，同场且开启恢复时新建文件续录，主动停止后复启未再取流。换场或关闭恢复时只找回旧片。再次启动仍可读到换场原因。
- [TS 中断恢复](../packages/adapters/lib/record_transport.dart)实测一个 113,176 字节的本机保存点停在新视频帧的第一个传输包内。原内置转换报媒体包不完整。仅在已核对的保存点恢复副本中，末尾无法确认完整的视频帧留在原片，导出此前完整视频。模拟器保留应用数据升级后自动恢复为 4.223 秒 MP4，63 帧与测试视频开头逐帧一致，196,084 字节原片与输入前缀逐字节相同。无保存记录的相同样本和中途断包样本仍未通过内置转换。
- [回归用例](../apps/client/test/recorder_recovery_test.dart)覆盖旧片晚于换场判定、用户暂停、重启时任务仍指向临时文件及扫描后更新。定向分析和音频尾帧用例通过。最后针对临时文件状态提示的调整由客户端测试验证。客户端详情窗口复核见上节。未覆盖厂商后台策略、实体机或线上账号。

### Android 四路同时播放与停录

- 针对 [#340](https://github.com/wzgrx/PureLive/issues/340) 的 1+3 场景，在 Android 17（API 37.2）AOSP x86_64 模拟器发现另一项故障。副画面停录后进程仍在，MP4 转封装失败。80,276 字节 TS 原片按 188 字节对齐，但最后一个音频 PES 只收到 2,206 / 2,341 字节，最后一帧 AAC 只收到 15 / 150 字节。旧内置转换器拒绝整个包，系统转换也未交付成片。
- [内置转换器](../packages/adapters/lib/record_transport.dart)仅在最后一个媒体负载为长度不足的 AAC 包时读取可核对的完整帧。源文件保留。13 个分包停录位置全部解码通过，逐帧比对原片中的完整 AAC 负载与 MP4 中的音频样本，数量和哈希均一致。包序号、长度、同步字及中途断包异常仍拒绝。[回归用例](../packages/adapters/test/recording_ts_stop_test.dart)使用同一段静音数据区分末尾截断和中途缺口。
- 在 Android 17 竖屏及 Android 9 横屏模拟器运行相同独立调试包，用本机 HTTP 直播 TS 和本地 MP4 组合四路输入。实际 Mixer、WatchSession、Media3、Recorder、DiskArchive 和 Android 录制服务参与。各端主画面停录、副画面停录、停录同时换台均通过。两次副画面原片与失败样本逐字节相同。共 6 份 H.264/AAC 成片完整解码，主画面 3.090 秒、128 帧音频，副画面 3.023 秒、127 帧音频。未出现进程崩溃。
- 两端四路均出画，交换位置保留输出编号。主声道切换后只有目标播放器音量为 64%，其余静音。调用隐藏和恢复逻辑后全部暂停、恢复播放，换台只替换目标窗口。清空重开两路后可读到播放状态，紧接着销毁，截图晚于画面移除，不计重开目视通过。各端 7 次播放器创建和释放相符，最终无剩余会话。
- 这里用独立布局驱动实际会话和停录命令，未覆盖完整客户端按钮、音频听感、线上源和原机硬件。原反馈的概率闪退尚未复现，保留原机复验项。只读播放器观测入口只在隔离验证包内使用。

### Android 启播和视频壁纸预览

- Android 9 AOSP x86_64 独立调试包打开本地 720p 视频，在创建 Media3 1.11.1 播放器时失败。原始栈是 `getBackBufferDurationUs not implemented`。编译产物显示 Kotlin 的接口委托只转发分配器，其他 Java 默认方法没有转给默认缓冲策略。清理未初始化的 Flutter GL 输出又触发空指针，掩盖了首个异常。现显式转发启动、选轨、预加载、回看和停止释放方法，保留每个窗口的限额。先检查参数和创建内核，再初始化输出，清理异常附在原始异常上。
- 同一模拟器复验。无效代理端口返回参数错误，电视直出会话未出画即关闭成功。普通软解出画，暂停同一帧，PixelCopy 预览 840×473，手动截图 1280×720，两张均有不透明有效画面。另一个窗口请求硬解，按四格预算出画后切至六格预算并关闭。这里只验证一个窗口的预算切换，真实硬解、多路并播、实机电视和线上源待验。升级 Media3 后优先复验创建、首帧和关闭，单靠编译发现不了接口默认行为变化。
- Windows 调试宿主播放合成视频。固定 3840×2160 同帧，原 PNG 为 10,327,400 字节，超过封面 8 MiB 限制。先缩放再编码得到 840×473、531,575 字节，本次取帧从 1,600 ms 降到 207 ms。壁纸组件从打开到封面可用 880 ms，让出解码器 35 ms，重新打开及销毁通过。1080×1920 带行填充样本预览为 473×840，638×358 保持原尺寸。三组手动截图与原路径逐像素 RGB 一致。全尺寸重编码试验更慢，手动截图继续沿用原路径。单次数据只适用于本机样本。
- 共享媒体、契约和壁纸代码定向分析通过。回归用例覆盖行填充、第四字节、缩放和原图路径。Studio 更新代码定位，离线页面回读与基线关联通过，未新增逐图目视结论。

### 内置网络电视与节目表

- Windows 使用客户端网络层各下载一次[默认频道表](https://iptv-org.github.io/iptv/countries/cn.m3u)和[默认节目表](https://epg.zsdc.eu.org/t.xml.gz)。频道表导入 164 条线路。独立解析节目表的 39,381 行，去掉 99 行无效时段或缺标题记录，再按频道和起点去掉 68 行重复项，得到 39,214 条，与客户端一致。对照 [IPTV-org 的台号](https://iptv-org.github.io/channels/cn/GoldenEagleCartoon)补齐金鹰卡通。相同输入下有当前节目的线路从 55 增至 56，单台新增 905 条匹配，其余 163 条线路结果未变。其余未匹配项保留手动绑定。
- [自动同步与节目读取](../apps/client/lib/guide.dart)共用同步间隔。18c7d39ab 上复现启用自动同步时，刚刷新却未匹配的台立即再次符合下载条件。保留首次加载及手动刷新。节目名、可回看状态与地址取自相同频道配置，确认前再次读取。Windows 节目表测试 10 项通过，相关静态分析通过。临时测试入口加载[原 Flutter 节目列表](../packages/presentation/lib/src/guide.dart)，340×480 下验证另一连接替换节目、关闭回看、重新启用及父组件更新配置，过期操作均未触发播放。
- Windows Flutter Debug 宿主，独立内存库，公开 HTTPS 直播，静音软件解码。贵州卫视匹配 243 条节目，一次加载，libmpv 返回 3840×2160，两秒内时钟从 480 ms 到 2480 ms，历史身份一致。首轮取帧超过临时探针的 3 秒限制，分开计时后两次 PNG 分别用时 3635、3609 ms，内容不同。未验音轨、硬解、长时稳定性或正式包截图。深圳卫视、云南卫视分别匹配 330、262 条节目，播放失败。同期独立请求分别为 HTTP 403 和 10 秒超时。只代表当时网络，不据此推断服务长期状态。

### 频道刷新与播放期间的写入

[Neon 的频道合并规则](https://github.com/wzgrx/PureLive/blob/9e67030e1059b07fceb4c97540c06ff318ae108e/packages/live_iptv/lib/src/reconcile.dart#L82-L90)保留锁定频道的完整配置。7a1f9e0a6 上复现两个问题，允许更新的频道切回直播仍沿用旧点播类型，另一窗口更新订阅后旧播放回调覆盖了关注和历史中的新地址。[频道快照](../packages/adapters/lib/station_refresh.dart)按列表和频道标识查询，播放保留选中节目，写入保留访问时间和原频道身份。已删除或没有唯一匹配的频道沿用原记录，避免按名称串台。

- [Windows 回归](../apps/client/test/guide_test.dart) 覆盖双连接交错、隐藏和锁定、直播与回看、混合关注顺序及删除。客户端相关 21 项通过，涉及的三个包、入口和节目表测试静态分析通过。Ubuntu 旧库和恢复 3 项通过，覆盖备份替换冲突与重新确认后从 1 台恢复至 2 台。
- Windows Flutter Debug 宿主使用两条 SQLite 连接和本机 HTTP。在打开旧卡片前更新订阅，libmpv 请求新回看地址。返回视频数据前再次更新，首帧后关注与历史均保留第二次更新。回看与点播各一次正常结束。未覆盖真实远端订阅与跨设备同步。
- 同一 Windows 调试环境导入 1 万条合成频道，先读取列表，再连续 6 次查询不同频道并写历史。中间实现按全库写入次数重建索引，后 5 次查询耗时 114.9–130.4 ms。现仅缓存最近一张列表，按本地列表修改和外部连接提交失效。实测首次建索引和查询 24.4 ms，后 5 次 0.018–0.081 ms。此项只计频道查询，不含列表首次读取、网络和解码。

### M3U 点播与节目回看

对照 [Neon 导入规则](https://github.com/wzgrx/PureLive/blob/9e67030e1059b07fceb4c97540c06ff318ae108e/packages/live_iptv/lib/src/playlist/m3u_parser.dart)，在 [频道导入](../packages/providers/lib/station_playlist.dart) 统一解析分组、路径和回看属性。刷新可更新的列表后生效，锁定频道保留原配置。既有库不批量改写。

- [Windows 节目表测试](../apps/client/test/guide_test.dart) 新增的两例在 0b67d406b 上分别复现 4 天有效期丢失和点播、剧集均标为直播。修复后 6 项通过，覆盖空值继承、显式零值、旧式回看参数、刷新后频道身份和跨午夜查询。providers 和该测试静态分析通过。
- Windows Flutter Debug 宿主加载本批代码，使用本机 HTTP、内存库和 4 秒合成视频。XMLTV 23:45 至次日 00:15（UTC+8）加半小时修正，对应 UTC 16:15 至 16:45。服务器核对起止秒、30 分钟、节目标识和重复参数，回看与点播各由 libmpv 解码出帧并正常结束，各创建一次解码器。线上源、旧库真实样本及其他平台待验。

### 网络电视旧库与节目源

[Neon 节目表导入](https://github.com/wzgrx/PureLive/blob/9e67030e1059b07fceb4c97540c06ff318ae108e/packages/live_iptv/lib/src/importer.dart#L519-L543)按名称匹配，允许同一个地址存在多个来源。旧版 Astra 在[合并预览和写入](../packages/adapters/lib/tv_transfer.dart)时按地址取首个来源。复现了导入前选中 B，关库重开却得到 A。现在优先按来源标识匹配，只有本机和导入文件的地址均唯一时才按地址复用。已有手动绑定保留，先前已合并错的记录缺少来源依据，不自动改写。

- [旧库回归](../packages/adapters/test/legacy_import_test.dart)覆盖同址同台号的两份不同节目表、默认来源、锁定频道、跨午夜时间、回看标识、重复合并及重开。[客户端回归](../apps/client/test/guide_test.dart)用本地 XMLTV 响应验证只更新指定来源。
- Ubuntu 另按固定基线的 22 张表和 8 个索引生成合成数据库。便携备份恢复后先保留来源与映射，原库可补齐节目。确认前改动隐藏状态会阻止过期替换，重新预览后可正常替换。未使用个人资料，未验证远端节目表内容、回看解码和真机覆盖升级。

### Android 9 电视返回与设置字号

在 API 28 AOSP x86_64 模拟器使用 1920×1080、320 dpi 电视硬件配置。电视镜像仅提供 32 位 x86，与客户端 ABI 不匹配。在独立开发包预置 `confirmedTelevision`，让系统按键经过旧版电视分发。实际使用 adb 按键、Flutter 视图与系统截图。此项未验证设备自动识别、Sony KD-65X8566E 遥控器和 5.x 覆盖升级。

- [#357](https://github.com/wzgrx/PureLive/issues/357) 单次返回后[确认框](tv/android9/exit.png)保持显示，第二次返回[回到首页](tv/android9/returned.png)。另复现两次独立返回间隔 13 毫秒时调试包意外退出。[回归用例](../packages/presentation/test/translation_presentation_test.dart)在两次返回之间不绘制帧，修复前 Flutter 3.50.3 的 ModalRoute.willPop 触发 scope 断言。现在[首帧完成后再核对原路由](../packages/presentation/lib/astra_presentation.dart)，等待期间切换页面会撤销请求。单按被原机当作两次的原因仍待实测。
- 调试包覆盖安装后，10 组双按均逐条记录两次按下和释放、一次显示与一次取消。关闭调试记录后再测 5 组，按下间隔 9–17 毫秒，仍停在首页。长按释放未触发退出，连续两次 Escape 正常开启并关闭确认框。展示层分析及 4 项测试通过。开发包版本 6.3.0-dev.1+6300，v2 签名通过，SHA-256 `f8f281e8ff1a982937e02cd2db82c993830c99e4bd1027cca0756df94d9f12db`。
- [#358](https://github.com/wzgrx/PureLive/issues/358) 中文设置使用[同一菜单样式](../packages/presentation/lib/src/television.dart)。下表是加载完成后焦点行的可见字形高度，单位为截图像素。字形不同会影响边界。按文字区域逐行统计红色通道大于 155 的像素，至少 4 个像素计为有效行。此组未见个别子菜单明显偏大。

| 焦点行 | 默认缩放 | 150% 缩放 |
| --- | --- | --- |
| 上级 · 背景设置 | [38](tv/android9/parent.png) | [55](tv/android9/parent-150.png) |
| 背景设置 · 纯色与渐变 | [38](tv/android9/background.png) | [55](tv/android9/background-150.png) |
| 平台显示与排序 · 哔哩哔哩 | [36](tv/android9/platforms.png) | [55](tv/android9/platforms-150.png) |
| IPTV 设置 · 从链接导入 | [37](tv/android9/iptv.png) | [55](tv/android9/iptv-150.png) |

### Apple 分享接收与隐私清单

- 在 Linux 的 Swift 6.1.3 隔离环境中，以临时目录代替 App Group，适配 Darwin 文件接口。修复前，12 个文件暂存后仍能插入文字，导致整批提交失败。修复后，其他分享占不到预留位置，原批按顺序发布、读取、确认并释放，源文件保留。[名额回归测试](../apps/client/ios/RunnerTests/RunnerTests.swift)通过。
- 解析两个 Xcode 工程，核对 iOS、RoomShare、macOS 各自打包一份隐私清单，按 [Apple API 用途说明](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons?language=objc) 区分文件元数据、可用空间和播放计时。13 个 Swift 文件通过语法检查。
- [旧提交的构建](https://github.com/wzgrx/PureLive/actions/runs/49018444829)早于本次改动，[后一次作业](https://github.com/wzgrx/PureLive/actions/runs/49029642043)取消。后续 Release 构建记录见[Apple 升级验收](#apple-升级标识版本和资料预览)。签名、App Group 与分享扩展仍待实机验证。

### 公开直播与分享入口

以 `45f2bf0a9` 为基准，Ubuntu 26.04.1、Dart 3.14.3、FFmpeg 9.0.2。验证环境与分支的根锁文件及 providers、application、contracts、adapters 四个包的 lib 目录一致。

| 来源 | 首两页房间数 | 独立实例识别的链接 | 线路数 | 首路短录制与解码 | 仍需验证 |
| --- | --- | --- | --- | --- | --- |
| [克拉克拉](../packages/providers/lib/room_shares.dart) | 10 + 10 | 主播、场次 | 2 | FLV · 320×240 | 纯音频房、跨场重开、旧分享页和弹幕 |
| [LiveMe](../packages/providers/lib/liveme.dart) | 20 + 20 | 主播、场次 | 3 | FLV · 720×1280 | 推荐目录外场次、过期续播与下播 |
| [京东直播](../packages/providers/lib/cn_catalog.dart) | 25 + 5 | 房间 | 2 | HLS · 1080×2280 | 切回放、商家切换及公屏 |

每个来源抽取一个公开直播，核对翻页无重复、进房身份、首路录制、H.264 与 AAC 严格解码、同场同档线路重取。另从公开目录取样，用全新来源实例识别分享文本，核对主播或房间与场次一致。临时媒体已清理。上述结果仅覆盖共享层，客户端播放、实际断网切换和真机仍待验证。

### 回放时长与续播

- [#360](https://github.com/wzgrx/PureLive/issues/360)。[回放时钟](../packages/application/lib/src/replay_progress.dart)统一检查启动、跳转与片尾回调中的短时长。旧版把 947 秒的历史记录写成 0，或把 957 秒的跳转目标当成整场时长，截断下一次快进。仅对启用时钟保护的回放生效。旧记录允许在持续 5 秒的稳定短时长后接受实际较短的录像，未确认的换档或人工定位保留目标交给恢复逻辑。持续位置重置仍能触发连续采样纠正。
- [回归测试](../apps/client/test/replay_clock_test.dart)覆盖冷启动、真实短片结束、连续快进、暂停误报和持续重置。Ubuntu 回放时钟 30 项通过。Windows 代码分析通过，时钟与播放共 32 项通过，两端统计包含相同用例。另核对 4 项翻译时间轴相关测试。
- Windows Flutter 调试宿主沿用实际 WatchSession、mpv 和本地 HTTP 自制 HLS。直连 20 分钟样本在读取层注入两次 5 秒时长及两次定位落点误报，核对 7 张时间码画面。暂停换档保持 12 分 01 秒，拖到 18 分 09 秒后离开再进正常续播。另核对 40 分钟分片样本 25 张画面，跨越漏标的 20 分钟时间戳重置后仍能快进，暂停换档保持 27 分 31 秒。两组换档前后截图分别逐字节一致。分片验证在最后一次持续短时长修正前完成，分片使用索引总长。未获得 Windows 10 原反馈录像，尚未确认线上触发条件。

### 录制与弹幕

- [弹幕画布](../packages/presentation/lib/src/flight.dart)。只开顶部固定弹幕，收到首条后在休眠期间将显示区域从全屏缩至一半。旧版等待 330 毫秒后再发，旧定时器已到期，动画仍处于静音状态，1 条入队、0 条显示。清屏时统一停止旧时钟和唤醒任务。Flutter 复验调整区域、直接清屏后立即或等待 330 毫秒发送，新消息均显示一次。此故障与 #355 现场的重叠现象分开跟进。
- #355、#356。Ubuntu Flutter 测试宿主使用实际画布和壁纸组件、受控消息、模拟帧时钟和 4096×2304 合成图。按应用策略限制长边 2048，模糊半径 12。960×432 与 432×960 切换，4 秒停顿后突发 56 条，中文、表情及礼物混排。无背景 2576 次、有背景 2598 次同轨相邻检查，最小间距分别为 40.39 和 40.46 逻辑像素，未出现过期行。目视核对 4 张画布及进退页各 1 张截图，均无透明像素。尚缺 K90 网络、直播纹理、原始壁纸和帧时实测。

- 网易 CC。Ubuntu 访客目录返回 91–93 个房间。对直播与频道重播分别通过实际线路录制，FFmpeg 以严格模式解码 1080p H.264 和 AAC。同一直播重新解析后排除首条线路，另一 CDN 同档录制 10,449,715 字节，解码通过。两条线路各自保存成片，未在播放器中途热切。仅临时使用公开媒体，已清理样本。
- [共享弹幕连接](../packages/adapters/lib/astra_adapters.dart)。切房时原先会留下 35 秒心跳，取消底层读取还会让及时收到的关闭确认失效。修复后 CC 直播复验收到连接和在线事件，取消 1.2 秒后未见两项计时器。另一次传输错误未定位。Windows、Ubuntu [回环检查](../packages/adapters/test/chat_lifecycle_test.dart)覆盖暂停取消、重复关闭、对端关闭和文本、二进制消息顺序。Ubuntu 另验证连续 16 次连接退出和 4 项客户端弹幕测试。未验证真实文字、礼物和撤回。

- 直播录制。[单清单与分轨共用续接检查](../packages/adapters/lib/record_hls.dart)，首次只取最新连续片段，已写入后按序号、时期、媒体路径、范围、时长和可用的节目时间判断是否可以继续。等待期间或旧清单请求途中收到新地址时，分轨须两条都核验通过才切换。Windows、Ubuntu 的[滑动清单回归](../packages/adapters/test/recording_reload_test.dart)和分轨录制共 4 项均通过。Ubuntu 另通过 17 个本地动态场景和 3 个关联的字幕、去重测试。[恢复检查](../apps/client/tool/record_probe.dart)核对保留任务、重启恢复及转封装，390,664 字节 TS 导出 352,126 字节 MP4，含 H.264、AAC。地址续接仅指同线路上经过核对的清单，未验证真实来源切换、长时间网络中断和原机后台存活。

- 分轨录制。原实现拒绝带起播延迟的 fMP4 初始化段，TS 最后 21 毫秒的 AAC 段误报中断。[剪辑表](../packages/adapters/lib/record_fragment_pair.dart)将空白延迟换算到成片时基，保留媒体起点。两轨共用[收尾检查](../packages/adapters/lib/record_paired_hls.dart)。Windows 与 Ubuntu 的[录制回归](../packages/adapters/test/paired_recording_test.dart)均已启用 FFmpeg。Ubuntu 另用 8 秒闪光与提示音样本核对，每种容器均保留 200 个 H.264 包和 376 个 AAC 包，载荷逐包相同。按四次首亮帧和音频阈值测得 fMP4 相差 0.375 毫秒、TS 约 0.042 毫秒。缺片、提前断轨、超长尾段均报告失败并保留前缀，异常播放速率在写入前拒绝。待验真实直播、长场次、续链和设备差异。

- 上述测试策略在[旧库导入](../packages/adapters/lib/legacy.dart)的应用。文件选择器预览已关闭的 WAL 库曾在原目录留下两个辅助文件。[回归](../packages/adapters/test/legacy_import_test.dart)在 Ubuntu 先复现，修复后 Windows 和 Ubuntu 均通过。未写回主库的已提交记录可通过文件选择器读取，目录入口拒绝活跃日志。关闭后原文件字节一致且未新增辅助文件。
- Ubuntu 另按 Neon 固定基线的 22 张表建空库，填入两个直播间的合成样本，核对保留已有关注、历史顺序、标签、备注、关联、线路偏好、重复合并和重开，secrets 与 legacy_values 保留在源端。此项和 13 项现有档案测试均通过。只覆盖上述数据路径，未使用用户资料或做真机迁移。下列安装包早于本次导入修复。

- 客户端源码 `2ce72066c`，版本 `6.3.0-dev.1+6300`。Windows x64 Release 编译通过。[安装器](../apps/client/windows/packaging/astra.iss) 从 EXE 读取版本，修正与[更新器](../packages/adapters/lib/releases.dart)不匹配的前缀、构建号和后缀。实包保留 dev.1，模拟正式版本资源产生 `PureLive-6.3.0-6300-windows-x64-setup.exe`。隔离运行安装目录判定，10 种输入覆盖新建、空目录、合法更新和修复、旧版、混装、无标识、错误标识、其他数据和同名文件。未运行完整安装、升级或卸载。未签名安装包 SHA-256 `1a7485e8c5ddf1e9f7fd63339e8d13dd836c8abbdbfe20759c9e538064169ce3`。
- 同一客户端源码的 Android Release APK 编译通过。API 24–37，手机与 TV 入口均有声明，三种 ABI 各 12 个原生库。zipalign 16 KB 和 64 位 ELF 对齐检查通过，签名校验明确报缺少 MANIFEST.MF。开发标识 `com.mystyle.purelive.astra` 与 Neon 正式包并存，未做覆盖升级。APK SHA-256 `524a16ddc58d56bf4a90509e644395f894b8798cb417ddd5d4635b26598f4bbb`。以上两包只记录该次构建，后续源码变化须按影响复验。

- #360。把采样、拖动落点保护、片尾时间检查和单次纠正交给 [回放时钟](../packages/application/lib/src/replay_progress.dart) 管理。窗口起点在第 15 分钟时，旧逻辑把窗口内回绕时间当整片时间处理，新增用例复现错误地重开第 15 分钟。重构后重新进入第 948 秒所在分片。Windows 调试宿主用实际 mpv 从头 4 倍速跨越漏标的 20 分钟切点，核对 8 张解码帧。暂停在 25 分 31 秒切换画质仍保持该画面。
- [实时翻译](../apps/client/lib/translation_host.dart) 的配置读取跨越多个异步步骤。Linux 完整测试发现销毁期间数据库先于配置读取关闭。配置队列统一串行执行，保留调用者的异常，持有数据库的调用者可以等待 dispose 完成后再关库。[延迟读取回归](../apps/client/test/translation_client_test.dart) 覆盖重复关闭并核对读操作结束顺序。Ubuntu 26.04 x64 上 15 个客户端测试文件 96 项和 6 个共享包测试文件 118 项均通过，启用本地 FFmpeg，无跳过。独立原生包按各自锁文件解析后工作区分析通过。Studio 更新时钟索引，离线保存重开通过。Linux Release 重新构建，检查三个程序和附带库的动态依赖，Xvfb 下首页启动通过。Android 首轮未签名 Release 通过三种 ABI 打包、ZIP 和 64 位 ELF 对齐检查，未包含本轮时钟及翻译改动。

- #360。Windows 26300 本地调试宿主用实际 mpv、[观看会话](../packages/application/lib/astra_application.dart)、[分片索引](../packages/adapters/lib/archive_window.dart)与[回放时钟](../packages/application/lib/src/replay_progress.dart)播放自制 40 分钟 HLS，400 段，两段独立时间戳。复现暂停回到第 20 分钟时多跳 14 秒、零秒定位丢首个关键帧组、自然跨段后时钟冻结导致快进倒退。索引回放按目标分片重新加载，起点不再额外定位，连续 3 次越界才恢复。仅临近分片边界且有切点、时间戳回绕或重置后重新走时的证据时跳过旧分片。暂停、人工定位和短暂噪声有独立保护。
- 带标记和漏标两组各 25 张解码画面已与时间标记比对。覆盖暂停换档、起点、连续快进、自然跨段、续播和片尾附近。漏标源从片头以 4 倍速连续跨越 20 分钟切点，前两轮触发换源。识别时间重置后，第三轮跨段及后续快进、后退、拖动、暂停切档和续播通过，另核对 8 张带时间码的解码帧。全仓分析、播放相关 26 项测试、Studio 离线保存重开通过。原反馈为 Windows 10，未取得相同录像，模拟源和本机测试未覆盖原机及所有线上来源。
- Ubuntu 26.04 x64。锁文件校验通过。Linux 已使用独立 WebKitGTK 子进程，在构建目录排除多余的 WPE 注册，修复首次配置失败后重试向系统路径安装。调试包主程序、两个网页组件及附带库的动态依赖已核对，Xvfb 下主窗口打开并显示关注空态。未验真实桌面、登录及线上播放。
- #359。Windows 40×40 深色系统指标实测，常规、录制、恢复三个状态均可见。校验 39 份打包图标。模拟任务栏通知，已有图标原位刷新，缺失时重新注册。未重启 Explorer，未核对不同 DPI 的系统桌面截图。

- 已核对 Windows Flutter 3.50.3、Dart 3.14.3、Gradle 9.9.4、AGP 9.5.3、Kotlin 2.5.0 和 Android SDK 37.2、Build Tools 37.0.0、NDK 30.0.16248370 与各自稳定渠道。固定的 flutter_webrtc 仍使用独立 Kotlin 插件，后续 Flutter 兼容性待处理。
- 标准版 Android 首次编译在 [TvEditor](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/TvEditor.kt) 调用带间距的 setView 失败。改在创建对话框后设置，调试包复建通过。包名 com.mystyle.purelive.astra，版本 6.3.0-dev.1+6300，三种 ABI，v2 调试签名、ZIP 对齐与 64 位 ELF 对齐检查通过。仅验证开发包覆盖安装。
- #357。API 36 x86_64 手机模拟器切换电视布局，单次返回后退出提示持续显示，再按一次取消。搜索时先收起键盘，再关闭输入框，再退回首页。旧电视返回处理的独立按键序列检查通过 58 项。尚未在问题设备、旧系统或真实遥控器验证。
- #358。1920×1080 下失焦菜单底板按比例缩小后，首字和开关露在底板外。[菜单](../packages/presentation/lib/src/television.dart)只收缩背景边距。六个分区共 55 个完整可见行复测，单侧内收 3 至 5 个物理像素。模拟方向键能进入右栏，尚待电视真机和大字模式复核。
- 14 份语言资源各补充 47 条文案。模拟器英语环境复核关注空态、导航设置、电视欢迎页、加载样式和播放选项。全仓 Dart 分析通过。组件检查 8,893 个基线键及 94 个行为用例通过。Studio 已同步链接与测试记录，离线保存重开通过。

- 补齐标准版语音接口、局域网发现插件与独立原生包依赖锁。全仓 Dart 分析通过，Windows 标准版调试构建通过，产物含 Bonsoir 插件，未发现独立 ONNX 或 Sherpa 库。未验客户端实际播放。
- 客户端与六个共享包首轮通过 200 项、失败 5 项、跳过 1 项。修复 Windows 混合路径导致的录制归档识别和温控样本读取错误，修正模型与音频样本响应类型。定向复验 40 项通过。启用本地 FFmpeg 后 21 组共 206 项全过，零跳过。Companion 协议样本 3 项通过，未加载真实模型。
- 隔离的 AI 与 Apple AI 工作副本解析依赖、分析客户端通过。Apple AI 的 ORT 构建钩子和 nativeapi 要求的 code_assets 主版本冲突，仅该版覆盖为 2.2.0，钩子已编译为 Dart Kernel。尚待 Apple 本机原生构建、动态库加载和推理。
- Studio 预览宿主隔离桌面悬停后，重新渲染 309 张，覆盖 20 种目标尺寸配置。浏览器验证全部图片可解码并符合画布尺寸，复验翻页、缩放、平台选择与离线保存重开。预览独立于三图对照，未计为全量目视复核、真机或跨端验收。

## 2026-12-20 本地集中验收

- Windows 本机 Flutter 3.50.3、Dart 3.14.3。更新工作区锁文件，离线强制锁定解析通过。WebRTC 仍取固定基线的 third_party/flutter_webrtc。
- 首轮全仓分析有 79 个错误、120 个警告和 31 个提示。修正类型、接口、命名冲突、视图状态刷新和模板路径后全仓分析通过。Studio 临时宿主由 prepare_host.py 从模板生成。
- 客户端首轮 16 项通过 13 项。首次内置频道下载期间移除列表的逻辑已修复，数据库重开后仍保留删除结果。测试改用当前的二进制订阅读取接口，斗鱼样本补齐基线要求的时间与房间标识。针对 chat_test.dart 和 guide_test.dart 复验 5 项均通过。profile_test.dart 新增分批导入和隐私选择用例，首轮通过。测试只涉及本机模拟数据和组件行为，未验真实平台或设备。
- Windows 首次构建缺少 NuGet CLI。已用本机构建目录里的微软签名版本恢复 WebView2 等依赖，保留首次构建失败记录。

## 2026-12-20 增量核对

[来源台账](sources.csv)中 31 个来源待运行验证。下列四项涉及全部客户端，保留原状态。现有分支可以先验证已编码路径，缺样本的行为单独保留。

| 来源 | 已编码路径 | 仍缺的依据及验收动作 |
| --- | --- | --- |
| [克拉克拉](../packages/providers/lib/room_shares.dart) | 识别明确的主播和场次，缺少声明时允许用户选择 | 需要无主体声明的旧分享页和可对照的真实房间，核对跳转及无关推荐卡片 |
| [LiveMe](../packages/providers/lib/liveme_page.dart) | 核对推荐目录及页面明确声明的同主播、同场免费媒体 | 需要目录外公开场次，核对从分享进入、过期续播和下播，未确认的媒体不计为可播 |
| [京东直播](../packages/providers/lib/jd_chat.dart) | 公开页公屏，具备发行配置时使用独立消息连接 | 需要可分发的应用参数和同场消息，核对两种入口、账号切换及转回放后停止收取 |
| [网易 CC](../packages/providers/lib/cc_chat.dart) | 按场次收取文字和礼物，未知价格留空 | 需要带原消息编号的撤回样本及可对照的礼物价格。未确认撤回格式前保留协议缺口，不从连击数推算价格 |

[自动换台](https://github.com/wzgrx/PureLive/issues/285#issuecomment-7856292820)、[分页刷新](https://github.com/wzgrx/PureLive/issues/323#issuecomment-7850109614)、[电视表情与画面](https://github.com/wzgrx/PureLive/issues/332#issuecomment-7859907710) 新增 6 条关闭后回复。当前台账保留 357 条记录、751 条评论，其中 74 条为关闭后外部回复。已核对三张原帖附件，分别显示接口变化提示、18 间已播与 11,396 间未播的关注列表、连发的「赞」和「鼓掌」文字。截图未包含花屏或崩溃堆栈，未对外更改问题状态。

[自动全量刷新](../packages/application/lib/src/follow_work.dart) 与指定范围分开，手机界面可开启遥控器上下键换台。电视工具里的软件解码只作用于当前访问。Studio 以截图的 11,414 间为模拟总数，成功结束后保留进度 1.2 秒。关注卡片按需创建头像和封面，播放器遮住首页时合并重绘。电视房间列表按关注和历史顺序延迟读取，确认时按原键重查。电视弹幕列表可对照连发表情与详情原文。新实现未集中编译，电视花屏、闪退仍需原机对照。

[京东消息](../packages/providers/lib/jd_chat.dart) 默认保留公开页面，独立连接只接受发行方获准公开分发的客户端参数。同编号转回放时关闭旧公屏，换流时丢弃迟到的播放结果。克拉克拉按主播和场次结束旧连接。网易 CC 同档补查剔除明确过期的线路。LiveMe 在确认主播和场次后，对缺少可用原画线路的直播核实网页免费声明和结束时间，实际声明尚缺样本。限制和待验项见[来源台账](sources.csv)。

[#311](https://github.com/wzgrx/PureLive/issues/311) 的[回放定位](../packages/presentation/lib/src/timeline.dart)按图片实际网格取帧，缺格时只显示时间。Studio 直接打开回放播放器首集可对照离线示例，结果不作实机依据。待验短图、跨段快速拖动、换档和电视连按。

[#161](https://github.com/wzgrx/PureLive/issues/161) 的[投稿与开放剧集](../packages/providers/lib/bili_vod_tracks.dart)按同一分集的音视频轨道播放。手机、电视、桌面共用画质限制说明。复制直链、投屏和外部应用仅接收可独立播放的完整视频。对照 [#159](https://github.com/wzgrx/PureLive/issues/159) 和 [#338](https://github.com/wzgrx/PureLive/issues/338)，[分段切换](../packages/application/lib/src/video_segments.dart)延续本集时间和已确认倍速。待验分集重排、暂停在分界处、单轨失效、音画同步和外部接收端。

[电视视频详情](../packages/presentation/lib/src/tv_video.dart)按当前目录校对续播集号。重播从相同分集的零秒开始，原集下架或编号重复时提示重选。[播放标题](../packages/presentation/lib/src/video_captions.dart)优先显示当前分集，空间允许时显示同一份字幕资料返回的在线人数。待核对分集重排、长标题和大字体、账号切换及平台缺少人数字段的情况。

## 反馈基线

2026-12-13 首次取回 [251 个 issue 和 105 个 PR](feedback.csv)，覆盖公开接口可见的全部状态、745 条讨论、11 条评审、4 条行内评论。42 条记录在关闭后还有 68 条外部回复。编号 67、354 查询为 404，内容不明。105 个 PR 中合入 103 个，157 和 346 关闭未合入。原讨论、日志与附件请从表中链接查看。

2026-12-14 追加 [#359](https://github.com/wzgrx/PureLive/issues/359) 的 Windows 托盘反馈。当时台账有 252 个 issue 和 105 个 PR，原始快照保留。

2026-12-20 追加 [#360](https://github.com/wzgrx/PureLive/issues/360)，累计 253 个 issue 和 105 个 PR。附件有 mpv 重新打开媒体的记录，缺少跳转目标和实际落点。[回放时钟](../packages/application/lib/src/replay_progress.dart)隔离异常时间戳，播放中连续三次异常才重新定位；[索引](../packages/adapters/lib/archive_window.dart)覆盖完整的连续 TS 清单。[桌面播放器](../packages/media/lib/astra_media.dart)重开分片按当前暂停状态决定播放。若旧时钟仍在连续前进，按最新目标纠正一次，第二次失败交还线路恢复。本地日志切到调试后可查 replay-seek 阶段，不记录观看位置或地址。待 Windows 10 长时间观看后比对拖动、连续快进、暂停、切画质和续播。

#161、#162、#360。进度条保留用户目标，[字幕和弹幕](../packages/application/lib/src/video_annotations.dart)只在实际媒体位置确认后恢复。换窗、片尾和连续定位期间清除旧字幕。[翻译宿主](../apps/client/lib/translation_host.dart)等待有效时间后再恢复语音。供应方配置完成时保留更新的暂停、时间和倍速。已补充回放时钟与翻译配置交错的回归用例，尚待集中执行。仍需检查桌面与 iOS 预读分片、暂停恢复和实际取音时序。

历史维护与发布记录中，21 项版本同步已按合并提交对照两个 JSON，版本由 5.4.19+5123 至 5.8.0+5152。其余 11 项分别记录公告、迁仓、文档、Apple 工作流等范围。旧版安装包、附件和作业结果没有代替本轮验收。

[验收主题](acceptance.csv)用于划分后续核对任务。表中原仓库的关闭状态与 Astra 复验分开。首次整理包括编号、主题、讨论统计及历史风险，尚未完成所有正文、补丁、附件和实机逐项复核。

## 架构

- `packages/contracts` 保留稳定房间身份、能力、失败类型、存储及播放器接口。平台 ID 统一小写，房间标识只有十个来源折叠大小写。
- `packages/application` 按请求代次管理播放会话，等待旧播放器释放，确认首帧才记入历史。弹幕按呈现时钟、文字宽度及前方速度分配空间。
- `packages/providers` 负责平台数据和媒体选择。网络由外部注入。各来源的实现文件和验收进度见[来源台账](sources.csv)。媒体直链和统一回放入口单独计算。
- `packages/adapters` 管理网络和 SQLite。原版的 [22 张表](storage.csv) 与 [358 个设置键](settings.csv) 分别跟踪。现有预览合并只读旧库，不自动迁移账号、密钥或未覆盖的数据。历史配置的播放比例、语言、编码偏好和每页数量已有兼容转换。
- `packages/media` 封装播放后端。手机与电视的 Media3 由 Android 宿主按纹理 ID 隔离。桌面与 Apple 使用 mpv 接口。原版 [26 个原生通道](channels.csv) 按能力映射，平台实现和运行验证分别登记。
- `packages/presentation` 装配 [Studio 控件](../native/astra_ui/)和业务状态，复用已有组件包作为设计系统。`apps/client` 负责应用入口、平台通道、依赖装配和文件交互。macOS 和 iOS 编译在独立的 Apple 工作流进行，产物不签名、不发布。

## 第一批证据

下列记录对应早期构建。旧构建结果只作为复核线索，新一轮结果见本地集中验收。

| 项目 | 已观察到的结果 | 后续核对 |
| --- | --- | --- |
| 播放与 #49 | Android 16 x86_64 模拟器在哔哩哔哩 1080P 房间使用 Media3，连续切换三次，返回关注。四次创建和释放配对 | 老电视、多平台、解码降级、长时间播放 |
| #355 | 排轨间距、横竖屏文字与表情礼物混排、休眠清屏恢复通过 | K90 网络停顿和实际直播 |
| #356 | 合成大图、弹幕分层和进退页渲染检查通过 | K90 长时间帧率、原始大图和直播转场 |
| #357、#358 | Android 返回交给系统，设置项共用行标题样式 | 电视全部二级菜单、遥控器和 Sony 安卓 9 |
| #266、#300 | Linux 虚拟显示器实测 640×360，48 kHz，PulseAudio 输出，软件解码 | 多音频后端、物理扬声器和显卡硬解 |

后续已增加来源、弹幕、账号、回放、录制、局域网、桌面窗口与版本管理代码。平台差异、数据迁移、原生通道和长时间播放仍需按台账分项处理。

## 暂停定位与录制导出

虎牙暂停定位保留最后确认的时间，手动切集沿用暂停状态。回放列表切账号时丢弃旧目录。录制按实际房间核对原片与成品，转封装失败可重试原片。Studio 同步暂停定位和重试操作。#163、#239 的实机恢复和 #340 崩溃日志仍待复验。

## 播放恢复与卡顿定位

对照 9e67030e1 的 playback_diagnostics_test.dart、danmaku_overlay_test.dart 和 options_test.dart，仅核对源码。

- #33、#49、#332 由[当前播放会话](../packages/application/lib/astra_application.dart)在自动尝试用尽后写一次[失败摘要](../packages/contracts/lib/src/diagnostics.dart)。沿用本机日志开关、级别和保留上限。记录解码请求、故障分类、输出路径和已有视频尺寸。Android 直播窗口过期最多回到直播边缘两次，仍失败时按播放源处理。准备清单时超时也不消耗软件解码重试。Android 音频输出异常先保持解码请求和当前线路重开一次。待验真实停帧、重开、切台和旧日志共存。
- #355、#356 的[轨道](../packages/application/lib/src/lanes.dart)在排版结束后复核期限，帧率上限按整次刷新分配。仅在专用构建打开 PL_FRAME_LOG 时，[帧统计](../packages/presentation/lib/src/frame_diagnostics.dart)输出 frame-jank、frame-stats 和 flight-stats。前两项沿用 120 Hz 参考预算，后者按画布分开记录最大排队时间、排版时间和同轨最小间距。读取目标帧率、真实回调和实际画面三者分别核对。
- [mpv 网络输入](../packages/media/lib/astra_media.dart)默认探测 1 MiB 和 1 秒，允许 MPV_PROBESIZE 与 MPV_ANALYZEDURATION 独立覆盖。本地文件保留内核默认探测。PURE_LIVE_PLAIN_WS_UA 默认关闭，仅在 21 个通用聊天连接应用，不影响播放控制连接、SOOP、YY 与 FC2。各端首次播放、切换和握手待集中验证。

## 弹幕卡顿、竖屏与背景交接

[#355](https://github.com/wzgrx/PureLive/issues/355) 的弹幕投递前限时、[#356](https://github.com/wzgrx/PureLive/issues/356) 的壁纸首帧与缓存调整已接入。竖屏弹幕设置共用同一入口组件。Studio 可模拟卡顿四秒、竖屏连发和视频草稿取消。原反馈的日志未记录弹幕位置，仍需在 K90 对照带背景和无背景时的帧耗时、同轨间隔及转场。

## 电视返回、导航与字体

[#357](https://github.com/wzgrx/PureLive/issues/357) 的旧电视按键与首页转焦、[#358](https://github.com/wzgrx/PureLive/issues/358) 的窄栏分组、长标题和字体选择已接入。[电视导航](../packages/presentation/lib/src/tv_menu.dart) 和 Studio 均可预览调序、确认或撤销。电视日志页提供五种本地事件示例。Sony Android 9 覆盖安装、真实按键轨迹、连续长按和大字显示仍需集中复验。

## 播放窗口与多画面通知

[系统播放](../apps/client/lib/device_playback.dart) 跟踪 iOS 画面就绪和 Android 任务退出。[多画面](../packages/presentation/lib/src/wall_lifecycle.dart) 在同一场直播换线时保留已有通知，停止时取消重连。[桌面窗口](../apps/client/lib/desktop_shell.dart) 按房间归属释放全屏与迷你模式，[副屏](../apps/client/lib/projection.dart) 在移动后复核显示器。Studio 媒体通知可模拟换线与迟到回报。真机小窗、桌面多屏和失焦弹幕待集中验收。

## 跨端恢复与电视弹幕

[旧库读取](../packages/adapters/lib/legacy.dart) 会隔离损坏的 JSON 行，限制受影响分组的替换操作。[逐房设置](../packages/contracts/lib/src/preferences.dart) 合并保留显式静音、零增益和本机方向。新版编码或刷新率键存在时不采用旧开关。

[网络电视](../packages/adapters/lib/tv_archive.dart) 保留本地 XMLTV 名称和匹配关系，缺节目时按名称重新导入文件。[电视弹幕](../packages/contracts/lib/src/danmaku_look.dart) 依次使用独立值、显式共用值和电视默认。Studio 的恢复预览和电视样式模板已同步。跨版本备份、事务回滚、遥控器和实播待集中验收。

## 访客公屏、分享归属与过期线路

[#229](https://github.com/wzgrx/PureLive/issues/229) 对应 [TikTok 目录](../packages/providers/lib/tiktok_catalog.dart) 与 [公开卡片](../apps/client/assets/guest/tiktok_live.js)。分区图可以晚于标题，续期请求独立于过期前的详情。[LiveMe](../packages/providers/lib/liveme.dart) 区分同场不同地址和冲突短号。[克拉克拉](../packages/providers/lib/kila_metadata.dart) 可从网页头部补读明确主体，保留无目标的旧分享缺口。

[京东公屏](../apps/client/assets/guest/room_text.js) 只在核实本场推送后确认连接，网页人数单独更新。[网易 CC](../packages/providers/lib/cc_chat.dart) 过滤其他频道的文字和礼物。Studio 提供对应的本地交互。上述变更仅做源码审阅，真实投递、弱网、跨场次和设备结果另行验收。

## 直链、换台与显示表面

[媒体地址](../packages/contracts/lib/src/station.dart)在搜索、播放列表、频道还原和桌面投影中共用。网页分享、订阅和节目源保留各自边界。Studio 搜索的粘贴菜单可离线查看 RTSP、RTP、SRT、RTMP 与 MMS 的分流说明。

Android 的 [Media3 输出](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/VideoSessions.kt) 变更尺寸后重新确认表面，忽略旧表面和挂载前的首帧。[SRT](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/LiveSrtSource.kt) 通过 [srtdroid 1.10.1](https://github.com/ThibaultBee/srtdroid/releases/tag/1.10.1) 以 Caller 接收实时 TS。[兼容输出](../packages/media/lib/android_stream.dart) 首次收到 RTMP、RTMPS、RTSPS 或 MMS 地址时尝试加载 [media-kit Android v1.1.11](https://github.com/media-kit/libmpv-android-video-build/releases/tag/v1.1.11)，构建时分架构校验。识别地址不保证内核支持，尤其是 MMS。原机黑屏、协议可用性、音频中断、小窗及多画面均留待集中验收。

## 多文件接收与电视来源

2026-12-16 对照 #6、#48、#69、#90、#104、#170 和 #50、#77、#99 的相关补丁。旧版分享与 IPTV 导入用例仅作设计依据。[文件弹窗](../packages/presentation/lib/src/document_inbox.dart)和[导入](../apps/client/lib/main.dart)逐项处理列表及节目单，保留原文件。Studio 搜索粘贴示例包含同名、损坏与正常文件。电视统计独立于列表滚动。

- Android 和电视暂存已授权文档，当前进程退出后需重新分享。iOS 扩展依赖 App Group，缺失时可手动选择文件。macOS 使用 Finder 授予的文件访问，Windows 安装器仅增加可选打开方式。Linux 的 XDG 入口供安装包使用，需要在 PATH 上提供 astra。
- [来源版本](../packages/adapters/lib/tv_sources.dart)和[节目单](../apps/client/lib/guide.dart)按名称和地址匹配。设备文件提供方、云端文件、跨端安装、遥控器和实际 RTP/UDP 组播待验。

## 分享、网络列表与同场线路恢复

2026-12-16 对照 #18、#29、#98、#246、#334 的正文和回复及 6.0 的 text_input_intake、sites_links 用例。[地址识别](../packages/contracts/lib/src/text_address.dart)与[用户选择](../packages/presentation/lib/src/link_actions.dart)分开。Studio 搜索框可演示旧版分享、M3U8、XMLTV 和网页。手机与电视分享需复核后台重入、取消、重名覆盖和外部应用返回。手动输入 Re:Zero 等含冒号的标题时，搜索框、来源和 Studio 统一按关键词处理。路由传入的带协议文本仍等用户提交。

[LiveMe](../packages/providers/lib/liveme.dart) 按主播、场次、画质查找重复推荐中的其他线路。[克拉克拉](../packages/providers/lib/room_shares.dart) 核对同页主播与场次声明。只对照静态资料，目录外无媒体、无数字身份的旧跳转及真实重开仍待单独取证。

## 弹幕阅读、访客分发与可见性

2026-12-16 静态对照 #198、#229、#235、#263、#306、#307、#315、#326、#330、#350 和 #355。手机与桌面[列表](../packages/presentation/lib/src/chat_list.dart)和[电视列表](../packages/presentation/lib/src/tv_room_tools.dart)共用[会话阅读窗口](../packages/application/lib/src/chat_scrollback.dart)。撤回及屏蔽立即移除内容，正常淘汰保留到恢复跟随。Studio 京东和 TikTok 公屏、电视弹幕列表可演示三条新消息及撤回。

[访客分发](../apps/client/lib/public_chat_delivery.dart)按读者限制积压，人数逐字段过期。[飞行弹幕](../packages/presentation/lib/src/flight.dart)区分窗口失焦、隐藏和系统画中画。真实网页、网络停顿后重叠、高峰帧耗、电视遥控和录制待集中验收。

## 插播、定时退出和录制恢复

2026-12-16 复核 #19、#42、#85、#225、#227、#239、#293、#324、#351 的正文和回复。九条讨论的更新时间与台账一致，旧版自签录制及计划测试结果只作背景。当前批次为静态代码及 Studio 修改。

- [观看计划](../packages/application/lib/src/agenda.dart)与[本机下播记录](../packages/application/lib/src/agenda_ends.dart)按上次已打开事件判断无场次号的重开。仅保留本机记录，计划替换时清除。重启本身不构成插播条件。Studio 的插播规则页提供回放、重启、重连、同场与重新开播的预演。
- [定时退出](../packages/presentation/lib/src/exit_countdown.dart)保留前台续时和移动录制保护。[电视录制](../packages/presentation/lib/src/tv_wall.dart)核对当前场次与任务，满载时可调整录制上限。[录制队列](../packages/application/lib/src/recorder.dart)分离开播查询和文件写入。待验收并发检查、暂停、队列恢复、前后台切换和退出。
- [中断恢复](../packages/adapters/lib/record_checkpoint.dart)与[录制文件](../packages/adapters/lib/recordings.dart)核对恢复位置及录制轨道，保留可重试的配对临时成品。Studio 文件任务演示缺少音轨的恢复分支。容器结构与轨道声明只用来排除缺项，实际解码、时长与音画同步仍需集中验证。

## 目录续页与场次变化

2026-12-16 对照 #73、#82、#229、#334、#338 和固定基线的 LiveMe S01、S02 及京东 S04、S05。仅作源码复读和 Studio 同步。

- [分页读取](../packages/providers/lib/search_pages.dart) 按来源账号隔离已加载列表和仍在进行的请求。TikTok 分类临时失败可保留短时有效的首页父频道。百度可从收藏直接请求新频道并核对当前页。
- [LiveMe](../packages/providers/lib/liveme.dart) 区分短号、主播与场次。搜索、热门和多画面共用跨页冲突处理，按开播时间更新原位置。在途的旧页不覆盖新目录。仍需原站核对跨页重开与目录外播放。
- [京东](../packages/providers/lib/cn_catalog.dart) 共享同一场次的并发状态。清单标记结束或点播时只在剩余时限内复查一次，切线时不自动转为回放。只有初始化段或全部标为 GAP 的清单不算可播。复验需覆盖直搜与查播并发、同名旧线路、弱网及回放店铺变化。

## 桌面播放、启动与电视焦点

2026-12-16 对照固定基线与 #10、#18、#32、#46、#141、#266、#300、#327。最近更新的 25 条 issue 与 25 条 PR 相比上批没有新增变化。此批仅作源码审阅与离线设计同步。

- Linux 在 [输出策略](../packages/contracts/lib/src/playback_output.dart) 区分独立窗口、内嵌画面和仅收听。按 [mpv 文档](https://mpv.io/manual/stable/#options-hwdec) 区分请求配置、实际硬解及回拷。运行库编入设备支持不代表本机可用。复验时对照扬声器、图形会话、内核版本、CPU 和具体硬解路径。
- Windows 在 [窗口](../apps/client/windows/runner/flutter_window.cpp) 分阶段确认呈现，在 [视频输出](../apps/client/windows/video/video_output_manager.cc) 按 [Flutter 接口](https://github.com/flutter/flutter/blob/master/engine/src/flutter/shell/platform/windows/public/flutter_windows.h#L273-L283) 接管视图适配器引用。不同显卡、虚拟屏、设备失效、最小化和托盘还需复验。[资料库](../packages/adapters/lib/astra_adapters.dart) 写入前检查现存表，复验应保留旧库原件。
- 电视空关注页保持状态标签与搜索之间的方向键路径。多画面区分四宫格、上下双画面和单列四画面。Studio 展示卡片关注标记、焦点、布局与分享声明示例，设备画面和输入状态仍需实测。

## 访客直播目录、观众读数和频道切换

2026-12-16。复读 #198、#229 的原帖和讨论，核对 #199 中的 CC 改动。最近有更新的 25 个 issue 和 25 个 PR 的编号和更新时间与上批一致。以下仅为源码与离线示例，尚未编译、试播或核对新截图。

- [TikTok 目录](../packages/providers/lib/tiktok_catalog.dart)只把成功取得的完整分类或同一入口下的已确认在播列表留给另一使用方各一次，最多 25 秒。手动刷新、账号变更和跨分区不复用旧列表。[页面](../apps/client/assets/guest/tiktok_live.js)和静态 HTML 对只有直播标记和唯一公开用户名的卡片保留未知状态。无效、冲突或隐藏的用户名不生成直播间。自动换台留出访客目录原定的加载时间。安卓访客目录按 [WebView 初始缩放说明](https://developer.android.com/reference/android/webkit/WebView#setInitialScale(int)) 单独设定首屏比例，尚需在高密度屏幕核对实际可见布局。#229 的地区和真实空页原因没有得到运行证实。
- [京东与 TikTok 公屏](../packages/providers/lib/page_comments.dart)切换列表时分别处理在线和累计读数。页面撤销的数字不回填更早的目录值，明确的 0 有效。Studio 公屏菜单提供先撤回后到达、快照后同文新消息以及读数缺失和零的区别。
- [网易 CC](../packages/providers/lib/cc.dart)的 S05 资料中，公开号、频道、内部房间与主播相互独立。明确换频道或转重播使较早的媒体和聊天响应失效。S06-play-ali 的主备同属 ali，重新取流时先查默认回复以保留同档 hs 选择。Studio 房间菜单可查看同秒换台、旧消息晚到和同档续接。未知礼物价格、真实撤回、切换与关播仍待验。
- [LiveMe](../packages/providers/lib/liveme.dart)分开记录目录变动、媒体地址获取时间和旧场次归属。同短号不同主播即使缺少昵称也有冲突，同一主播旧场次结束不刷新或清除另一场的正在使用的地址。Studio 旧场次和冲突示例对应分享、搜索和播放。仍需确认目录外媒体可用性和真实重开时序。

## 斗鱼房号、弹幕、Twitch 批量刷新与直播续接

2026-12-16。最近有更新的 25 个 issue 和 25 个 PR 的编号和更新时间与上批一致。旧基线的 34 个站点加 IPTV 对应 35 个来源，31 个弹幕接入点，哔哩哔哩、斗鱼、Twitch 和 SOOP 有批量刷新。仅对照声明和样本，功能及客户端体验仍待集中验收。

- [斗鱼房间](../packages/providers/lib/douyu.dart)分开保存地址和实际频道。S05 的 lpl 和 LPL 均重定向至 288016，靓号 123455 指向 5526219 来自旧合成用例。Studio 搜索仅对前一例展示已知指向。[直播续接](../packages/application/lib/src/fresh_line.dart)让共享目录来源避开初次进房的预热缓存，按原场次和画质核对取回的线路。断线后复用现有重试预算，独立输入、轮播和回放各走自己的路径。
- [斗鱼弹幕](../packages/providers/lib/douyu_chat.dart)按订阅保留分包和已见购买编号，核对房号及本场起点。S15 的连击数可跨发送者，按每次投递计数。#210 的真实丢失原因仍未确定。Studio 中可点击斗鱼消息查看同款礼物、重复购买编号和匿名显示。[回放弹幕](../packages/application/lib/src/cursor_comments.dart)从本次播放或定位处算起。Studio 中打开斗鱼回放的视频弹幕菜单，比较 00:34 连播到 00:54 与直接定位到 00:54，两页交界的 53.980 秒留言只在前者出现一次。
- [Twitch](../packages/providers/lib/twitch.dart)和斗鱼通过[共享刷新](../packages/application/lib/src/status_checks.dart)将批量漏项转为单查。Twitch 保留原始下标，区分预映、重播、简介缺失、频道换主与场次变更。实际字段兼容、批量顺序、有效房间加载与网络中断待验。详见 #224、#256、#257、#275。
- [醒目留言](../packages/presentation/lib/src/highlight_summary.dart)遵循昵称偏好，隐藏昵称时同时隐藏头像、关闭按姓名匹配和发送者排行。金额保留原标签，未明确币种或单位的金额不参与换算。尚待真实列表和录制对照。

## 分享网页、LiveMe 播放与克拉克拉场次

2026-12-16。核对最近有更新的 25 个 issue 和 25 个 PR，编号和更新时间与上批一致。按 #18、#246、#326、#334 的相关链路更新源码和 Studio。以下记录均待集中编译、联网及设备验证。

- [分享入口](../packages/presentation/lib/src/live_finder.dart)保留直接解析。遇到仍缺归属的受支持旧分享，经用户选择可查看原网页或手机扫码。在[网页](../apps/client/lib/search_web.dart)点击识别后核对 URL、公开声明、主播和输入代次，期间换页或连续返回会忽略过期操作。普通网页搜索也在真正进入前再读地址。系统分享在暂时失焦时保留队列。网页回退、系统回执和电视焦点待验。
- [LiveMe](../packages/providers/lib/liveme.dart)区分原视频声明和独立打开的主页。没有已知归属的独立主页必须与原场次吻合。比对 S01 与 S05，两份样例的场次、主播、短号和开始时间一致，媒体地址的请求参数有别。仅在同一公开直播缺少地址时考虑同场推荐的完整线路。未配置场次服务且推荐目录不含本场地址时，现有公开资料不足以提供播放。
- [克拉克拉](../packages/providers/lib/room_shares.dart)按完整房间响应判断是否可以播放。S06 只有跳转，S09 共有 29 条分享用例，标为有效的 14 条仍需逐条验证。没有明确目标的旧网页仍缺映射。S10 中单笔 7 件与连击汇总的口径不同，[公屏处理](../packages/providers/lib/session_chats.dart)保留订单号、区分连击并核对开播时间。Studio 在两个来源的更多菜单中提供本地确认场景。

## TikTok 访客目录、旧版编码选择和京东场次切换

2026-12-16。复查最近有更新的 25 个 issue 和 25 个 PR，编号及更新时间与上批一致。复读 [#229](https://github.com/wzgrx/PureLive/issues/229) 的原帖和后续反馈。以下为源码及 Studio 演示进度，尚未进行集中编译、联网或设备验证。

- [公开目录](../apps/client/assets/guest/tiktok_live.js)从请求发出开始等候，慢响应期间保留目录状态。主播链接可以是卡片本身，仍须有对应的直播标志。混有多个主播的容器不能为链接补图。超过 4 秒后，[加载界面](../packages/presentation/lib/src/directory.dart)保留请求和打开当前页面的入口，访客服务器明确要求登录或限制地区时沿用原提示。Studio 选“慢网”可直接进入该状态。没有目标地区的实际网络证据。
- [画质偏好](../packages/application/lib/src/playback_choices.dart)对照 9e67030e1 的 playback_preferences.dart、tiktok_api.dart 和 tiktok_api_test.dart。高清同档提供 H.264 与 H.265 时，旧版选择可以带入原编码和协议，手选可用线路优先。进房确认可省略消息字段。真实播放与弹幕仍待核对。
- [京东](../packages/providers/lib/cn_catalog.dart)的 S04 与 S05 同一场次从直播转为录像，S05 第 7 页有 20 张直播卡、8 张录像卡，第 8 页没有新记录。主播反查受时间和分页进度约束，较新的场次结果可阻止交付过期地址。自动重连不进入回放。Studio 的京东直播页提供同场变化示例。弱网、回放时间线、独立消息通道与真实关播待验。

## 电视遥控、网易 CC 与录制礼物

2026-12-16。复读 #357、#358、#198 和 #199 的相关实现。Studio 提供本地示例，客户端尚未集中构建、试播或操作真机。

- [电视菜单](../packages/presentation/lib/src/television.dart)按可用宽度分配焦点和标题空间。[播放工具](../packages/presentation/lib/src/tv_room_tools.dart)沿用同一字号体系。Studio 在电视弹幕设置中用左右键调整参数，列表暂停后可选最后一条礼物补名称。旧电视调试日志示例区分短按、系统回调和输入窗口重复投递。真实 Sony Android 9 轨迹仍缺失，特别是没有按键身份的独立回调。
- [网易 CC](../packages/providers/lib/cc.dart)对照 9e67030e1 的 S04、S05、S06。无在线数和热度时仅在搜索卡片标明粉丝。补线应与已知房间、频道、主播及清晰度一致，按实际返回的线路展示。已有地址的自动恢复无需等待额外线路。慢网、临时失败和换场待验。
- [礼物记录](../packages/application/lib/src/chat_receipts.dart)与[录制 XML](../packages/adapters/lib/record_messages.dart)共用单次确认的增量。同一投递补批次不续期，数量修正只补差额。集中复验应覆盖累计 1、中间插入 256 组普通礼物或不同连击、原组累计 2 的顺序，预期合计仍为 2。待写行允许撤回，已写入磁盘的历史不回改。CC 原始聊天样本没有单价、撤回及真实连击证据。

## 直播分享、原画候选与实际档位

2026-12-16。检查最近更新的 25 个 issue 和 25 个 PR，未发现相对上批新增的编号或时间变化。复读 #18、#137、#152、#191、#206、#228、#246、#265、#278、#288 的讨论与评审。以下是客户端源码、旧版样本与 Studio 演示记录。

- [直播分享](../packages/contracts/lib/src/room_share.dart)保留 LiveMe 数字场次和地区路径，允许同场的官方跳转。新设备先核对页头明确目标，再对照公开短号映射及主播资料。没有明确目标时沿用推荐查找。S05 是历史分享地址证据，真实落地页和目录外媒体待验。克拉克拉 S06 没有可用的数字目标，S09 不能补出目标。B 站公开入口支持 h5、blanc 与主站纯数字别名。
- [B 站线路](../packages/providers/lib/bili_playback.dart)按实际返回档位归组。9e67030e1 中五组 S06、S07 的主播、房间和开播时间一致。S07-guest-qn10000 有 6 条 AVC 线路，S07-hevc-qn10000 有 12 条 AVC 与 HEVC 线路，两者实际返回 250 档、1280 × 720。附件没有原始码率的可靠实测。额外编码超时、同档选择和来源标记可在 Studio 的哔哩哔哩页模拟。
- [网络读取](../packages/adapters/lib/astra_adapters.dart)为多编码响应预留三秒，关闭逾时请求自己的连接，账号变化及跨场时停止。标准请求有独立时限。未编译、未运行、未联网试播，旧版部分取流能力仍有差异。

## 公屏连接、画面弹幕与桌面关闭

2026-12-16。核对最新 25 个 issue 与 25 个 PR，并回看 #355、#356 和 #359。此批为源码和 Studio 离线交互更新，未在客户端运行。对照 9e67030e1 的 tiktok_connection_test.dart、jdlive_test.dart、danmaku_overlay_test.dart 和 close_dialog.dart。

- #229、#326。[访客页](../apps/client/assets/guest/room_text.js)保留网站自身连接。空载进房确认与统计分开，普通掉线允许页面接手，服务端关停先交付末批再停止弹幕重试。播放器与录制按同一场次判断。原地区投递与旧版独立通道仍有差异。
- #306、#307、#315、#345、#355、#356。[飞行弹幕](../packages/presentation/lib/src/flight.dart)先清理过期轨道，再按可见行高放置消息。静态表情采用空闲唤醒，礼物图标预留位置。K90 原机拥堵、壁纸转场和帧时待验。
- #359。[桌面窗口](../apps/client/lib/desktop_shell.dart)按当前实例处理关闭请求，确认期间复查录制，系统拒绝退出时只撤销本次设置。Windows 补查托盘状态。仍缺实际 DPI、Explorer 重启、Linux 面板与 macOS Dock 验证。
- Studio 在公屏、弹幕设置、关闭窗口和录制退出页提供离线演示。客户端源码映射与设备验收分别记录。

## 访客目录、电视输入与旧库合并

2026-12-16，最近更新的 25 个 issue 和 25 个 PR 未见新增或更新时间差异。复读 #8、#229、#277、#326 和 #357、#358。对照 9e67030e1 的 tiktok_guest_test.dart 和 tiktok_guest_empty_response_test.dart。目录区分在播、公开入口、空结果、受限和超时。Android、WebKitGTK 与其余客户端按同一规则核对路径。浏览器缺失时只读公开 HTML。地区、真实投递与旧版独立消息通道的差异仍待核对。

对照 MainActivity.kt 与 tv_draft_input_lifecycle_test.dart。旧电视在按住期间只配对一次系统返回。原生输入按当前窗口和会话处理，页面改变取消旧编辑。缺少按键边沿或松键后的额外回调须在 Sony Android 9 复验。

对照 backup_service.dart、live_room.dart、legacy_snapshot.dart 与 migration_test.dart。旧库和完整文件可单选 WebDAV 名称及地址，搜索记录和暂停的录制任务独立选择。历史按节目日期合并。Studio 增加目录恢复、电视输入和备份预览的离线交互。真实客户端、重复导入与回滚尚未执行。

## Twitch 聊天身份和旧直播分享

2026-12-16，复核 #18、#256、#261、#326 的回复及 #274、#275 的评审。按 [Twitch 设备授权](https://dev.twitch.tv/docs/authentication/getting-tokens-oauth/#device-code-grant-flow)、[校验要求](https://dev.twitch.tv/docs/authentication/validate-tokens/) 和 [IRC](https://dev.twitch.tv/docs/chat/irc/) 接入聊天读取。与 9e67030e1 的 twitch_test.dart 对照拒绝、匿名重开、同场交接及普通消息。网页播放登录与聊天身份分开。配置见[客户端说明](../apps/client/README.md)。尚未接入实际公开客户端 ID，需验多路读取、刷新、取消、密文存取与拒绝恢复。

LiveMe 对照 S01 至 S05 与 liveme_api_test.dart 的检索和场次，旧视频按本机记录和公开资料核验。未配置场次查询且公开目录无对应数据时仍有限制。克拉克拉对照 S03 至 S06、S09 和 kilakila_site_test.dart。29 条静态向量有 14 条有效、15 条无效。S06 只有正向跳转，缺乏反向数字目标时仍待处理。两端的搜索、旧链接与真实节目切换均未运行。

Studio 可从 Twitch 账号或留言进入本地演示，查看访客、等待授权、过期、移除和恢复。LiveMe 与克拉克拉房间的更多菜单提供旧分享示例。离线演示不会打开授权服务。

## 跨场关注、平台礼物与访客留言

2026-12-16，最近更新的 25 个 issue 和 25 个 PR 与台账编号和更新时间一致。小红书参考 9e67030e1 的 S01、xiaohongshu_api_test.dart 和 xiaohongshu_test.dart。冷启动沿用本地已核实的主播，跳过失效推荐。区分直播缺线路和停播。画质、编码与地址共同去重。礼物按交易记录，金额超出精确范围时只保留件数。旧关注缺少身份及广场外重开仍有局限。

网易 CC 对照 S05、S06 的房号、频道、内部房间、收礼人和标称码率。cc_test.dart 中送礼为构造样本，缺少真实金额与撤回依据。京东对照 S06、S07 的公开消息，TikTok 对照 tiktok_protocol_test.dart。两者读取独立访客页收到的公开文字，并保留可见列表。实名或地区限制、浏览器支持、页面生命周期和原独立消息通道的投递差异仍需集中核对。

Studio 的站点示例可查看同文两笔、实时消息和列表重复、只有人数变化、未知总价和 CC 线路标称。示例均为本地数据。未编译、运行或进行设备验收。

## 账号变化与直播消息续接

2026-12-15，复读 #229、#230、#271、#343 的讨论。账号读取不再把暂时失败统计为未登录。只有有效登录改变才通知对应平台的播放器和弹幕连接。活动播放重新取流，暂停中的房间保持暂停。录制保留原节目的计时和去重记录。设备冷启动、账号恢复、暂停和跨窗口仍待实测。

对照 9e67030e1 的 tiktok_guest_test.dart、tiktok_api_test.dart、youtube_test.dart 和 youtube_api_test.dart。YouTube 仅在聊天接通后发布实时人数，后续依赖成功轮询。TikTok 使用可见公屏，原生独立投递仍有差异。Studio 的账号摘要、YouTube 留言和 TikTok 公屏可切换本地演示。页面位置、图片和实际投递待集中验证。

## 分享选台、主播重开和连接切换

2026-12-15，复读 #18、#29、#246 及关闭后回复，对照 9e67030e1 的 links.dart、sites_links_test.dart、douyin_site.dart。抖音命名房间 aiyiwen. 末尾的点属于房号。搜索、扫码、分享、播放器换台与选格共用候选识别，普通关键词仍用于筛选。桌面本地文件直接打开，启动网址在界面就绪后交给分享队列。Studio 搜索和多画面为离线示例。

#68、#256、#261、#270、#352 及 PR #20、#31、#274、#275 复核身份、换台和连接生命周期。Twitch 对照 S01 至 S05、twitch_api_test.dart 和 twitch_test.dart。LiveMe 对照 S05、liveme_site_test.dart。克拉克拉 S06 与 S09 仍不足以确认每个旧分享的数字身份。Twitch 登录聊天、LiveMe 目录外场次、本地与系统入口交互分别保留缺口，未做运行验收。

## 试线比较与原画质恢复

2026-12-15，对照 9e67030e1 的 frame_rate.dart、frame_rate_test.dart、cc_site_test.dart、kilakila_test.dart、jdlive_site_test.dart、baidulive_site_test.dart 和 baidulive_test.dart。#177、#151、#302 复核小红书缓冲、切房和访客公屏。#339 复核格式帧率与输出监测。区间播放进度、解码输出和丢帧率独立记录，切线由用户触发。Studio 提供普通与电视试线模拟，三台原机上的卡顿原因、首条弹幕时延和系统显示刷新率待集中验证。

#198 区分网易 CC 频道和主播。克拉克拉提问头像按偏好显示，非数字旧链接还缺反向证据。百度和京东重取同档时核对场次与录像，京东独立弹幕和百度公开目录待运行对照。此次仅静态复核，更新映射和本地示例，画面几何及全端交互待验。

## 关注计划、场次与后台提醒

2026-12-15，对照 9e67030e1 的 follow_refresh_test.dart、live_alert_watch_test.dart、twitch_site_test.dart、twitch_test.dart、youtube_site_test.dart、tiktok_guest_contract_test.dart 和 liveme_site_test.dart。#323、#324 的计划与插播按窗口、任务版本和发起时间分别核对。手机、桌面、电视共用分类与刷新菜单。单次任务错过后暂停，重复任务从下一间隔继续。多个计划合并同一房间的查询，分别保留计数。Studio 可编辑、暂停和删除本地示例，示例不发起实际查询。

#68、#229、#230、#256、#261、#274、#275、#352 对照本机场次、节目归属、聊天表情和换台逻辑。Android 后台任务按首个未完成的房间续查。Twitch、TikTok 和 LiveMe 的观察字段只写本机资料库。多进程竞争、前后台切换、实际平台数据、时钟变化、电视输入和多语排版待集中验收。

## 回放选集、定位与录制恢复

2026-12-15，对照 9e67030e1 的 replay_scrub_test.dart、bilibili_replay_test.dart、douyu_api_test.dart、merge_recover_test.dart 和 stop_remux_race_test.dart。#159、#161、#162、#163、#196、#208、#311、#338 关联分集、目录、倍速、遥控及进度。Studio 中再次打开哔哩哔哩第一条回放，检查重排后的高亮与连播。#239 在录制中心的已保存文件里可查看同名冲突解除后的重试和仅恢复已确认片段两个示例。手机、电视、桌面及系统媒体键的选集仍需实际操作，原站播放、真实长片、意外断电、磁盘写满与文件完整性尚待集中验证。示例仅操作本地演示数据。

## 旧版数据库与早期收藏

2026-12-15，按 9e67030e1 的 migration_test.dart、legacy_snapshot.dart、iptv_legacy.dart 与 backup_page_test.dart 对照 #6、#71、#247、#277。手机、桌面和电视沿用本地文件选择与确认。支持用户选中的 app_settings.hive、pure_live_tv.db 及主 SQLite 副本。普通文件选择支持旧 TXT。登录资料留在原设备，不读取相邻文件。Hive 按帧校验，在 512 MiB 文件、32 MiB 单帧或保留数据、50 万帧和解码资源上限内读取，部分恢复仅允许合并。旧电视库仅保留最近两日及以后的节目，订阅暂停。Studio 的旧版数据迁移及电视备份页面提供四个本地示例。尚未以真实文件、电视操作、跨端迁移或损坏副本完成运行验收。

## 遥控器返回与访客目录

2026-12-15，复核 #198、#229、#230、#357 和整合 PR #199、#299、#303。Studio 电视日志管理打开本地日志并选择调试、刷新后可切换示例。实际设备需核对按下、释放或系统回调与退出确认显示的先后顺序。关联仅限可确定的单次按下，多台遥控器和独立迟到回调不作时间猜测。网易 CC 示例区分独立礼物和同一笔补资料。TikTok 目录、YouTube 频道封面和电视返回只完成源码复核，尚未做本版运行验收。

## 场次核对与历史重开

2026-12-15，按 9e67030e1 的京东、百度、LiveMe、克拉克拉与 Twitch 公开接口及测试源码复核 #18、#73、#277、#284 和 #326。观看记录保留回放身份，关注仍可进入当前房间。Studio 的京东公屏演示可切换预告、暂停、缺少公开线路及直播结束。旧偏好只有动态码率编号摘要且码率已变时，保留默认档位。当前仅完成源码与映射核对。待集中复验历史导入、并行播放、线路恢复、页面重挂、语音直播及各端遥控和触摸操作。

## 热门视频与频道重播

2026-12-15，#73、#198、#248、#256、#312 的本轮变更仅做静态复核。按 9e67030e1 的 video_catalog_feed_test.dart、douyu_video_catalog_v2_test.dart 与 youtube_video_catalog_test.dart 追踪刷新失败、回卷、分类和画质选择。Studio 的热门视频可切换十个平台，在 YouTube 比较普通短片与 Shorts。主播搜索支持 Twitch，CC 示例可看重播和独立送礼。待核对实际栏目、文件播放、短片切档、消息和终端焦点。未确认 CC 的真实礼物定价和撤回。

## 电视路径验证

2026-12-15，#284、#338、#357、#358 的本轮变更仅做源码复核。Studio 的电视关注卡片支持长按确定或菜单键，选择“查看回放”进入本地斗鱼示例。客户端在房间资料内按来源能力提供该入口。回放在同一播放器切换全屏与分集，上键从控制条进入进度条，返回优先离开侧栏。频道管理的隐藏和锁定等到应用后才写入。待集中核对遥控器按键、连播、节目单、大字号与 Sony Android 9 独立系统回调。

[Apple CI](https://github.com/wzgrx/PureLive/actions/runs/49018444829)在 e2d45d5a0 完成 macOS 调试和 iOS 无签名调试编译。该记录不覆盖后续提交或 Apple 真机。

Android TV API 36、1280 × 720、160 dpi，使用独立模拟器。安装后全程使用方向键、确认键和系统返回键。进入[设置](tv/tv-b.png)，选择导航与平台，打开 [IPTV 设置](tv/tv-list-b.png)，单按返回后[焦点仍在 IPTV 设置](tv/tv-list-return.png)。上移两次打开[首选平台](tv/tv-preference.png)，返回后[焦点落回首选平台](tv/tv-preference-return.png)。另核对了背景设置和平台选择列表。以上路径未出现连续退两层。未在原反馈机型 Sony KD-65X8566E、Android 9 复核。


## 访客直播验证

#229、#284、#326。TikTok 首页与分类抽屉保留可用响应，京东分离搜索、分区和回放请求。Studio 的访客目录演示区分只加载分类、确认空列表、地区不可用和超时。公屏示例可切换历史、无昵称留言、列表刷新、撤回及换场。真实客户端在 [公开消息字段](../packages/contracts/lib/src/public_comment.dart) 和 [公屏分发](../packages/providers/lib/page_comments.dart) 核对节目与消息，录制时间轴仍以本机单调时钟为准。访客页面只覆盖公开展示的内容，未确认与基线独立通道一致。仍需原地区实播、不同平台 WebView、短屏和多窗口验收。

在 Linux 原生窗口中依次播放虎牙、斗鱼、哔哩哔哩。按 Esc 离开每个房间，历史页核对三条记录。虎牙实际窗口中有弹幕与粉丝牌。单独的联网检查在三站均收到真实消息，验证结果依赖当时平台与房间状态。各端尚未验收账号、全部清晰度、长时间断线恢复、回放和录制。

Android TV 模拟器用方向键选中热门卡片，进房后控制栏自动收起，按确认键恢复，返回焦点停留在原卡片。哔哩哔哩和斗鱼均有直播画面。某个直播间曾触发 Media3 的 BehindLiveWindowException，已加入两次有界重新定位，尚无可控重现后的恢复证据。

离线验证分别位于 [会话和存储](../apps/client/test/workflows_test.dart)、[消息处理](../apps/client/test/chat_test.dart)。后者覆盖压缩消息、游客昵称、混入其他房间的消息、去重、删除和积压上限。联网检查单独放在 [tool](../apps/client/tool/)，日常本地测试不访问平台。

## 网络电视

- [#6](https://github.com/wzgrx/PureLive/issues/6)、[#170](https://github.com/wzgrx/PureLive/issues/170)。[频道导入](../packages/providers/lib/station_playlist.dart)支持 M3U 继承分组和 TXT 多线路。截断不覆盖，损坏条目不向相邻频道传递信息。[刷新](../packages/adapters/lib/station_refresh.dart)仅在明确对应时保留旧编号，歧义保留旧表。锁定频道保留原数据，热门选择独立于管理列表和电视侧栏。
- [#48](https://github.com/wzgrx/PureLive/issues/48)、[#142](https://github.com/wzgrx/PureLive/issues/142)。[节目关联](../packages/adapters/lib/tv_bindings.dart)优先保留手动与锁定绑定，再按选定来源核对台号及别名。[节目单](../packages/presentation/lib/src/guide.dart)按日分组，切源后按新来源刷新。参照 9e67030e1 的 room_controller_playback.dart，未提供规则的普通地址可由用户尝试按本地时间回看。纯组播无可用规则时不发送此请求。
- [#69](https://github.com/wzgrx/PureLive/issues/69)、[#90](https://github.com/wzgrx/PureLive/issues/90)、[#104](https://github.com/wzgrx/PureLive/issues/104)。[设置](../apps/client/lib/channel_management.dart)提供逐频道自动更新、筛选隐藏和锁定项。自动与手动同步共用版本检查，手动同步在统计区显示进度。Studio 只演示本地样例。Windows 首次显示、实体遥控、五万频道性能、真实回看与 UDP、RTP、MMS 解码仍待确认。未接入专用 P2P 播放内核。

在 Android TV 模拟器从设置打开 IPTV，首次下载 164 个频道。当天的默认 XMLTV 去重后有 33,309 条节目，其中 55 个频道自动对应，其余可手动指定或导入自己的节目表。频道目录与节目表来自外部服务，数量和可用性会变化。移除内置列表，覆盖安装后[仍为空](tv/tv-no-default.png)。手动恢复后，按一次确认[启用同步](tv/tv-daily-on.png)，再次按下[关闭](tv/tv-daily-off.png)。

在同一台模拟器搜索本地 RTP 单播地址，向回环接口发送 H.264 和 AAC 合成测试信号，采用 MPEG-TS、RTP 负载类型 33。播放器从[第 86 帧](tv/tv-rtp-frame.png)推进至[第 167 帧](tv/tv-rtp-frame2.png)。Android 的 UDP、RTP 接收器按数据包提取 188 字节的 TS 单元，和普通网络媒体分开。尚未核对家庭组播网络、弱网乱序、Windows 和反馈设备。

[定向回归](../apps/client/test/guide_test.dart)覆盖并发删除、重开、恢复、跨时区和午夜边界、手动匹配优先级、同名频道隔离、失败回退与同步切换。

## 播放与线路

#279、#280 对照 #299 的抖音画质选择和样本。主编码与补充编码的分辨率、码率和有效期独立，菜单按可用音轨与已选线路解析目标。Studio 的两组离线数据演示蓝光排在原画之前及同档多编码。旧帖缺少房号和解码信息，Windows 画面差异仍须同场比较。

[媒体时效](../packages/providers/lib/media_deadlines.dart)按 16 个来源分别处理声明时间、剩余时长和建议刷新时机。[会话预取](../packages/application/lib/src/line_preparation.dart)在播放期间准备同场次备用线路，暂停、退出、切换账号后丢弃旧结果。[切线与录制](../packages/application/lib/src/fresh_line.dart)重新核对来源、档位与线路，复制仅通过独立公开解析器。斗鱼保留原键 douyuForceRenew，默认关闭，无声明时长的 FLV 可开启约五分钟刷新周期，与登录检查独立。#249 原帖无设备或日志，尚未确认实际原因。重播、重连、换房、录制与桌面直链仍需集中验收。

#24、#41、#50、#93、#106。[单房间](../packages/presentation/lib/src/video_input.dart)和[多画面](../native/astra_ui/lib/src/multiview.dart)按按下位置计算移动，共用[方向和系统边缘判定](../native/astra_ui/lib/src/screen_gestures.dart)。按窗口全局坐标排除状态栏和回桌面手势。Android 未上报底部手势区时沿用 32 个逻辑像素。锁定播放器时取消未完成的亮度和音量调节，保留画面缩放。iOS 在已开启本地日志且记录级别为调试时写入固定阶段，不包含位置、数值、房间或设备名。首次写入返回仅代表宿主应答。多格触控、苹果音频路由和手势导航待集中验收。

哔哩哔哩的联网样本显示 12 条候选，包含 AVC 和 HEVC。请求原画 10000，实返超清 250。斗鱼返回四个档位，实测从蓝光 4M 切换至高清。可通过 [variant_probe.dart](../apps/client/tool/variant_probe.dart) 手动复核，结果随直播间和访客权限变化。编码偏好只在已有可选项内匹配，未识别时不猜测。

[会话测试](../apps/client/test/playback_test.dart)验证旧请求失效、一次软解、最多两条不同的备用线路以及失败时不记录历史。播放设置可关闭自动恢复。Android 已加入缓冲超时、会话级音频增益和资源释放，x86_64 调试编译通过。真实扬声器、旧电视连续换房、长时间播放和驱动兼容仍需要目标硬件。

### YouTube 分区与多音轨直播

[#230](https://github.com/wzgrx/PureLive/issues/230) 的[公开目录](../packages/providers/lib/youtube_catalog.dart)补充新版在播卡片、已展示目录内的筛选项和栏目续页。旧版公开分区编号在 [DirectoryArea](../packages/contracts/lib/astra_contracts.dart) 中转为与目录一致的 SHA-256 标识。只使用本次首页返回的分区参数，地区差异与旧收藏恢复待验。

[YouTube 直播](../packages/providers/lib/youtube_playback.dart)保留固定档、自动 HLS、含声直连文件和 DASH。与 Twitch、CHZZK 及 Picarto 共用[音轨识别](../packages/providers/lib/hls_choices.dart)。分离音轨走[临时清单](../packages/adapters/lib/playlist_relay.dart)，由播放器加载相应的视频和音频。独立双轨不复用单轨分片缓存。投屏和复制直链使用可独立访问的主清单，支持分轨的录制器保留已选伴音，见下文双轨录制。音画同步、回退窗口、解码、续播、真实目录及多端投屏均待集中验证。

### 哔哩哔哩轮播与画质

- #137、#152、#153、#191、#206、#265、#278。[播放解析](../packages/providers/lib/bili_playback.dart)只合并同一实返档位下的线路，区分声明档位和实际返回。兼容 AVC、HEVC、AV1 与平台别名。缺档或缺少基础编码时允许一次标准查询。来源标签仅使用原画线路的路径提示，保留普通候选，实测码率与是否原始源待核。#153 反馈者自行恢复，原因未证实。
- 仅在平台明确轮播且未下发直播线路时，读取本段视频的节目、分段序号和已播时间。[分段时钟](../packages/contracts/lib/src/carousel.dart)计入解析与分配播放器的延迟。媒体库和 Android Media3 以该起点播放。[节目切换](../packages/application/lib/src/carousel.dart)限制重复片尾请求。续播时重新查询，复用当前房间历史。自动录制跳过轮播，原有直播偏好保持。待验跨段、平台返回旧片尾、直播切入、后台恢复、电视与多画面。
- [资料解析](../packages/providers/lib/bilibili.dart)保留入房短号，[弹幕](../packages/providers/lib/chat.dart)与录制订阅使用实际频道。[房间资料](../packages/presentation/lib/src/room_details.dart)中公告和简介可展开。人气、当前在线、累计看过分开显示，访客占位心跳不覆盖人气。旧样本仅说明当时接口情况。Studio 示例使用演示数据。以上代码变更未运行验证。

## 多画面

[Studio 画布 233–250](../native/astra_ui/lib/src/multiview.dart)使用受控布局。实际应用的[选台与操作](../packages/presentation/lib/src/wall.dart)按房间身份向[多路会话](../packages/application/lib/src/mixer.dart)提交可见名单。格子交换保留解码器，关闭和缩容先释放。初次打开前设置音量。

Linux 在虚拟显示器从历史选择两路直播，检查 M 静音、F 全屏、操作栏收起、Esc 退出。Android TV 模拟器用热门页中的四个房间同时播放，切单路时 Media3 创建 4、释放 3，返回后创建 4、释放 4。使用模拟器点按选台，尚未核对低内存电视、长时间轮播、混音输出和多路同时重连。

## 录制

本批仅完成源码和 Studio 静态复核。下文早期运行记录对应当时的客户端，当前修改仍待集中验收。

- [任务与文件](../packages/presentation/lib/src/record.dart)按状态互斥筛选，合并时显示已确认的字节比例。[分段保存](../packages/adapters/lib/record_parts.dart)预检偏移，核对重叠部分，最终文件发布后再完成进度。[清理与导出](../packages/adapters/lib/recordings.dart)按场次互斥，先核对原片和衍生 MP4，再重查播放占用与清理许可。失败输出使用独立临时目录，意外退出后仅采用私有记录和抽样匹配且结构有效的结果。
- [音频录制](../packages/adapters/lib/record_aac.dart)按完整 ADTS 帧处理直连和 HLS，识别 ID3。常见 AAC-LC 及音频 FLV 复用本地 MP4 封装。还需验证长文件时钟、系统导出、外置卷断开、后台终止和 #340 原机并发停录。
- [旧版导入](../packages/presentation/lib/src/record_library.dart)分开选择数量、处理数量与成功数量。[录制播放](../packages/presentation/lib/src/record_playback.dart)保留同房选段、首尾边界和本地续播。Studio 录制中心、保存详情和录制播放器使用本地示例，可切换文件、选段与导入预览。

- #19、#85、#227 的手动选场、重启续录和保存期间的监控设置见[录制调度](../packages/application/lib/src/recorder.dart)。[Android 通知](../apps/client/lib/android_recording.dart)以相同任务集合生成版本并执行停止，独立开播监控保留。#340 仍待 Android 17 在 1+3 布局下实际复现。
- #239 的完整文件改名与待转换原片分开登记。同名 MP4 缺少匹配的输入和输出采样时保留两者，Studio 已保存文件页的示例 TS 菜单可演示冲突及重试。仍待实际断电恢复和解码检查。

#42、#239、#263 的收尾与重启恢复已写入 Astra，以下新增实现仍待集中验收。

- [直连媒体](../packages/adapters/lib/record_direct.dart)按 FLV 标签和 TS 包收尾。[HLS](../packages/adapters/lib/record_hls.dart)按清单实际响应地址解析相对路径，使用原请求地址刷新。核对[字节范围](https://www.rfc-editor.org/rfc/rfc8216.html#section-4.3.2.2)和 [Content-Range](https://www.rfc-editor.org/rfc/rfc9110.html#section-14.4)。首次握手和 HLS 暂存前的短暂网络错误可重试一次。超时请求终止，轮询与重试共用可取消的单个计时器，停止后不再发起读取。短分片在内存中暂存，大于 2 MiB 的单片转临时文件，单片最多 512 MiB。初始化段随首片一起提交。加密和独立音视频合并不在当前支持范围。
- [本机登记](../packages/adapters/lib/record_tickets.dart)在分段合并和落盘后、改名之前保存编号、长度和样本摘要。启动或挂载后刷新可恢复匹配的完整原片，不自动发布没有登记的中断文件。旧版待处理编号清单仍兼容。摘要只用于核对文件，不证明整段完整或可播放。
- [转封装队列](../packages/application/lib/src/recorder.dart)默认开启，已关闭的偏好继续有效。一次运行对同一自动任务尝试一次，失败后在[文件卡片](../packages/presentation/lib/src/record.dart)保留手动重试和原片操作。集中验收覆盖收尾时断网、发布前后退出、并发刷新、外置盘变更、错误范围回包、转封装失败、原片与成片解码和原生导出。

- [本地 FLV 转封装](../packages/adapters/lib/record_flv.dart)在独立 isolate 读取常见 AVC、传统或扩展 HEVC、可选的单声道和双声道 AAC-LC。按[标签结构](https://rtmp.veriskope.com/pdf/video_file_format_spec_v10.pdf)读取长度与时间戳，[参数集](../packages/adapters/lib/record_codec.dart)提供画面尺寸和解码配置，[轨道索引](../packages/adapters/lib/record_boxes.dart)分块写入临时文件。使用 64 位媒体偏移，保留音视频相对起点和帧排序。Android、iOS 和默认桌面 FLV 先尝试本地路径，不支持的格式交给系统导出器。编码变化、异常时间戳、缺少关键帧时保留原片。
- [本地录制用例](../apps/client/tool/record_probe.dart)复用一份 H.264 与 AAC 的 TS 样本，覆盖自动转封装、关监控保留任务、完整原片发布前中断、重启和解码。另在 HLS 首片落盘后复制本次临时目录，模拟下一片只写出五字节，核对停止意图、原片、恢复文件与音视频解码。用例已更新，尚未运行。HEVC、B 帧、音画同步、文件尾部拖动、超过 4 GiB 文件、慢速外部卷与 iOS 实机需单列验收。

此前开发包记录保留如下，仅说明当时的实现。

[任务调度](../packages/application/lib/src/recorder.dart)与[录制文件](../packages/adapters/lib/recordings.dart)独立于播放页面。Linux 开发包使用本地 HLS 合成信号，在播放器开始录制，回到录制中心查看并重启后播放。定向验证用同一片段重复构造清单，核对只写 1,842,400 字节，关闭开播自动录后任务仍保留。桌面使用本机 FFmpeg 生成 MP4，ffprobe 检出 640×360 H.264 和 AAC 两条流。

Android TV 测试在开发包私有录制目录预置相同的 TS，通过应用菜单调用 Media3 Transformer 后得到 1,736,744 字节 MP4。ffprobe 检出 H.264 14.083 秒与 AAC 14.037 秒，原始文件保留。系统文档选择器是占位应用，已验证[下载目录导出](tv/tr-export.png)的原片大小和[播放 MP4](tv/tr-play.png)。未做 Android 后台持续录制、Apple 实机、长流中断或完整协议兼容性验收。

### 双轨录制

[两条清单](../packages/adapters/lib/record_paired_hls.dart)分别检查分片顺序、范围、时期与更新时间。依据 [RFC 8216 §4.3.3.2](https://datatracker.ietf.org/doc/html/rfc8216#section-4.3.3.2)，不同列表的序号只在各自列表内使用。音画实际起点相差超过半秒时先跳过提前的完整片段，写入后出现缺口或格式跳变时保留完整部分。两边同时确认已写入区间才能接替临时地址。录制任务和房间面板在首组成功写入后显示音轨名称。

[分片 MP4](../packages/adapters/lib/record_fragment_pair.dart)处理单独初始化的画面和音频，检查[相对寻址及解码时间](https://www.w3.org/TR/mse-byte-stream-format-isobmff/)，重新分配轨道编号和共同起点，保留媒体负载。[TS](../packages/adapters/lib/record_paired_ts.dart)按 188 字节单节目输入检查节目表和 PES，可接收带 [ID3 时间戳的 ADTS](https://datatracker.ietf.org/doc/html/rfc8216#section-3.4)。视频和音频单片上限分别为 24 MiB 和 4 MiB。仅处理可明确验证的未加密格式。混合 TS 与 fMP4、非标准节目表、无法确定时钟等情况保留原提示或完整文件。限额检查在写入整组前完成。中断恢复、音画同步、实际解码及各端转封装仍待集中验收。

### 录制中断与重连

- #19、#42、#239、#263。[调度](../packages/application/lib/src/recorder.dart)分别保存用户暂停、停止收尾和退出时的继续意图。自动检查不会升级为手动录制。恢复按任务编号与房间关联，未找到文件时不宣称原片已保存。
- [中断恢复](../packages/adapters/lib/record_checkpoint.dart)在完整 FLV 标签、TS 包或 HLS 分片写入后轮换两份本机记录，收尾合并前再登记。只对通过来源路径、长度及头尾样本核对的前缀尝试恢复，留存原始文件。样本无法证明整段可解码，末次登记后的数据可能不进 MP4。外部目录、磁盘写满、中断时点、解码与跨端文件选择仍待验。
- [录制线路](../packages/application/lib/src/record_refresh.dart)与播放独立，直连仅在重连时使用新地址。单轨 HLS 复用[播放时间线](../packages/adapters/lib/live_sequence.dart)检查已有分片，重叠不足继续原轮询。多轨、主清单和不匹配的地址由重连重新解析。真实长时直播、换场和账号切换待验。
- [Android 通知](../apps/client/lib/android_recording.dart)覆盖手动准备、写入、短时重连、保存和转封装。开播轮询与长时间等待不申请常驻。Studio 中点通知标题可轮换示例。超时、移除任务、权限变化和后台重新进入待真机验证。

### 录制弹幕与旧录制

- [弹幕订阅](../packages/application/lib/src/record_chat.dart)按任务隔离，收到首块媒体后接收。按本次录制选项控制礼物和醒目留言，沿用用户、关键词、重复和自动消息过滤，跳过公告与进入时的历史留言。连接中断独立重连。#192 的快手礼物原文按文字保留，未推算金额。[哔哩哔哩](../packages/providers/lib/bili_gifts.dart)处理普通、访客和累计消息，酷狗按收礼人区分连击。
- [XML 写入](../packages/adapters/lib/record_transcript.dart)和[消息计数](../packages/adapters/lib/record_messages.dart)对照 Neon 的 live_record/chat.dart。普通消息、礼物和留言分开。连击空闲 5 秒结算，保留 15 秒用于迟到汇总，单组最长等待 30 秒。队列到达限制提前结算。每批落盘带结束标签，未正常结束的文件显示缺失风险。原片与转封装副本共享文件，空间只统计一次，保留上一版 JSONL 的导出入口。#42 和 #239 需复验 iOS 文件选择、Android 外部目录、断流、长录制和写满磁盘。
- [旧录制](../packages/adapters/lib/record_library.dart)在[录制设置和已保存文件](../packages/presentation/lib/src/record_library.dart)主动打开。按旧版默认位置扫描，桌面和有读取权限的 Android 11 以上可另选普通目录。默认不勾选，视频、音频与同名 XML 分场次复制，原文件保留。跳过隐藏项、链接、TS 分段、时钟日志关联的未完成任务及当前库。每次最多列出 2,000 项，重复项按原路径、长度和修改时间的摘要识别。批量操作支持中止，预览后复核目录与自动清理上限。旧 XML 只检查头尾，未证明全部内容完整。文件选择、跨卷复制、中断恢复、容量和播放器互操作留待集中验收。Studio 仅使用内置示例。

2026-12-20 补核 Neon 的 recording_player_page、recording_player_test 和 live_record/segments。独立 TS 导入会在扫描和复制前核对头尾包边界，跳过已知工作分段和播放列表分片目录。包边界检查不等于整段媒体可播。新副本在同一房间内保留日期、时间与文件名顺序。没有顺序字段的旧副本仍按录制时间排序。暂停切段保留暂停意图，手机系统媒体键复查原房间、文件和相邻项。网页遥控器不公开本地文件。已播和剩余时间均至少五秒时允许续播。Studio 可从示例导入进入相应文件列表。真实旧库、播放中改动文件、跨设备复制、系统媒体键和续播边界待集中验证。

- [旧录制进度](../packages/adapters/lib/record_import.dart)仅在用户选择数据库后按 Neon 原路径哈希只读查询。当前预览中同键的候选全部排除。旧键无法唯一证明文件身份，移动文件、跨系统或运行时变化都可能失配。页面显示候选时间，默认关闭带入。只为选中的成功副本写入缺失位置，已有进度包括已看完的零值均保留。转封装产物和原片分别记录。待用旧库核对同名录像、重扫取消、重复导入、尾部时间和复制后的实际起播位置。

## 关注刷新

[刷新调度](../packages/application/lib/src/follows.dart)通过[统一队列](../packages/application/lib/src/status_checks.dart)按来源轮转。批量和单间请求共用本轮并发额度，批量最多两路。哔哩哔哩、斗鱼和 Twitch 每批至多 20 间，SOOP 使用关注快照，其他来源单查。缺项逐间补查，限流后暂停该平台。账号、关注时间或原卡片变化时丢弃迟到的结果。现有[离线用例](../apps/client/test/follows_test.dart)覆盖 23 个关注的分批、错误归属与请求失败，新调度仍待集中验证。

[联网核对](../apps/client/tool/status_probe.dart)中哔哩哔哩 4/4 批量确认。斗鱼 hoverRoomInfo 这次返回 showStatus 但缺少 videoLoop，4 条均按未决处理，单间详情 4/4 补齐。该样本没有节省斗鱼的请求数。虎牙按单间查询。尚待接入其余平台和登录状态。

#164、#323。小范围[关注读取](../packages/adapters/lib/astra_adapters.dart)按最多 400 个编号查找，较大范围沿用一次有序扫描。[卡片](../native/astra_ui/lib/src/following.dart)按来源、状态、顺序和分组复用一次筛选结果。连续翻页在停留 240 毫秒后触发可选的当前页刷新，手动操作仍立即进入队列。网络列表按已加载的项目分页。真实列表规模、遥控和快速切换留待集中验收。

## 目录翻页和小红书重开

- #73、#82、#298 见[分区页](../packages/presentation/lib/src/areas.dart)与[封面索引](../packages/application/lib/src/area_artwork.dart)。13 个来源提供图片，普通 HTTP 封面仅在本次应用会话复用。旧 CC 专题按官方编号导出，IPTV 与热门共用频道页。待验证 393 宽度、电视首列返回、空页补载与备份回写。
- #198、#199 见[礼物收据](../packages/application/lib/src/chat_receipts.dart)与[CC 线路](../packages/providers/lib/cc.dart)。旧版样本指出跳转清单忽略档位参数，当前只保留自动档。Studio 可在 CC 画质菜单模拟主接口恢复。需集中核对重播换场、实送礼物、断流和实际画质。

[读取器](../packages/providers/lib/search_pages.dart)按窗口和查询隔离。小红书、Twitch、快手、CHZZK 和 YouTube 目录按平台的下一页信息处理过滤空页。#151 的[主播检索](../packages/providers/lib/room_shares.dart)每次最多过滤五页公开广场。已关注房间只有在新场次能独立确认同一主播时才更新。旧链接缺少主播标识或新场次未出现在可见目录时仍可能漏报。Studio 的主播搜索与空页示例使用本地数据。账号切换、同一平台并行查找、重复游标、焦点和自动刷新待验。

## 房间工具与资料合并

对应画布 1575、1576、1589 和 1590，采用窄屏底部面板与宽屏对话框。[资料回归](../apps/client/test/profile_test.dart)核对压缩前后身份、原有备注、关联的双向查询、标签、观看次数、替换范围、清空历史和排除媒体地址。另有显式旧库副本读取，支持从 room_notes、room_associations、tags 与 room_tags 提取资料。未识别的表留在原文件。备份中仍存在未映射的历史字段，尚未验收远程存储、账号迁移与所有机型的文件选择器。

## 第二批访客来源

[手动联网检查](../apps/client/tool/guest_probe.dart)按列表、首次进房、再次解析和媒体前缀分别记录。本批抖音、快手、网易 CC、猫耳 FM、SHOWROOM、CHZZK、Picarto 均有可识别的媒体响应。快手目录中的 living 字段可能全部为 false，已按有效直播标识和实际分流处理。独立房间接口仍可能返回限制，此时不将其判为下播。

Linux 原生窗口中从热门依次进入抖音、快手和网易 CC，看到各自的视频。猫耳进入音频状态，仅音频线路使用独立就绪判断，视频仍以首帧为准。其余三站未验客户端实际播放。这一批尚未实现完整弹幕、登录、分类、搜索和回放。新增平台菜单可在热门和搜索页直接选择来源。

## 分享跳转

Android 16 隔离模拟器用系统 SEND 文本冷启动客户端，通过未带协议的网易 CC 地址进房。播放中再分享抖音链接，起初遇到 Media3 错误 2007。两份抖音公开样本相同路径用 HTTPS 均返回有效 FLV，已对指定 CDN 的无端口 HTTP 地址优先使用 HTTPS。重装后两次分享均出画面。1080×2340 下确认画质、弹幕设置区域相互分离，菜单含蓝光、超清、高清、标清，切换后继续播放。退出后 Media3 创建三次、释放三次。

短链仅解析已知短域的重定向。剪贴板识别默认关闭，启用后仅在启动或回前台时检查，打开前要求用户确认。未读取本机个人剪贴板做验证。

## 公开回放与定位

#311、#338 的[画面手势](../packages/presentation/lib/src/video_input.dart)和[回放底栏](../packages/presentation/lib/src/timeline.dart)按输入来源分别提交。上滑或第二指按下撤销横滑，返回后同一滑块操作不再提交。电视确认或下键进入底栏，上键回画面。按实际进入位置恢复选集、倍速焦点。普通视频与有公开分镜的剧集共用字幕时间原点。回退后短时间内继续核对延迟片尾事件。[Studio 交互](../design/studio/previews/archives-preview.js)使用演示数据，遥控器、读屏、分镜和真实片尾仍需集中验收。

[来源](../packages/providers/lib/replay.dart)、[列表](../packages/presentation/lib/src/archives.dart)和[进度控件](../packages/presentation/lib/src/timeline.dart)对照画布 618、1707、2821、2825。手动检查程序 [archive_probe.dart](../apps/client/tool/archive_probe.dart) 观察到斗鱼、虎牙、哔哩哔哩及 CHZZK 的媒体响应，分别为 1080P60、1080P、720P、1080P 样本。不同房间可见档位和权限会变化。尚未完成 SOOP、弹幕时间轴、分段续播、逐帧预览和所有平台验收。

Linux 原生窗口进虎牙直播，打开十条存档，播放第一条后返回直播。另测本地进度条和 1.5 倍速。Android 手机模拟器在斗鱼直播间进入列表，定位到约 1:05:15，重新安装后继续到 1:05:19。初次返回直播，系统 HTTP 数据源读取响应头出现空指针。改为独立 OkHttp 客户端配合 Media3，复测同房间在缓冲后恢复画面和弹幕。另核对 Windows x64 调试构建。

## 画中画与原生窗口

对照 Neon 的 FloatingOverlay.kt，Android [跨应用悬浮窗](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/VideoOverlay.kt)接入双指缩放、单指手柄、贴边收起及展开。与应用内小窗共用位置和横竖尺寸偏好。只有当前播放、视频输出和悬浮窗均匹配时才接受手势回报。纹理与原生显示都考虑像素宽高比，小窗改尺寸不提前确认主画面首帧。

#289、#332 对照 Neon 的 emotes.dart 和 emote_images.dart。[图片池](../packages/presentation/lib/src/chat_pictures.dart)优先读取匹配的内置表情，SOOP 房间签名保留优先权。列表同图共用换帧计时器，飞行层按自己的播放时间推进。Studio 电视聊天保留重复的 [赞] 和 [鼓掌] 以及原始文字。高密度、弱网与减少动画模式待验。

[小窗弹幕](../packages/presentation/lib/src/overlay_comments.dart)复用已过滤的消息和礼物。Android 按排版后可见的编号请求[图片帧](../packages/presentation/lib/src/overlay_art.dart)，[原生画布](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/OverlayArt.kt)保留至多 48 种表情、256 帧和 8 MiB 像素。内存紧张时保留首帧。收起或暂停清屏，回放跳转及撤回按当前窗口处理。弹幕字形来自[已安装字体](../apps/client/lib/appearance_host.dart)，固定字重文件优先，缺失时回退系统字体。透明度、帧序、字体回退及内存压力待验。待核对系统授权撤销、双指转单指、跨屏旋转、旧窗口迟到、连续切房、图像比例和高密度弹幕。#49、#194 和 #332 均需原机或同类场景复验。

#194、#199 本轮只做源码复核。Android [系统小窗](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/PlaybackPicture.kt)按当前播放编号更新动作。仅播放服务关闭 stopWithTask 以接收 onTaskRemoved，按编号停止对应输出、关闭悬浮窗和通知。屏幕关闭时仍处于画中画则等待实际退出。后台播放使用 WAKE_LOCK，前台通知就绪且离开应用后才持有。临时断流最多保留 90 秒，暂停或回到前台时释放。需复验荣耀 Magic8 Pro Android 17、其他厂商系统、任务移除顺序和后台耗电。下方旧模拟器记录独立保留。

[后台重连](../packages/application/lib/src/background_watch.dart)仅用于开启后台的单路直播。临时网络或解码失败按 5、10、20、30、60 秒退避，最长 30 分钟。其他失败最多保留 10 分钟的等待提示。定时关闭、切房或停止撤销等待。iOS 在允许恢复、原播放仍有效且未主动暂停时恢复。拔耳机、换房和定时停止均优先于恢复。Studio 直播通知演示仅修改本地状态。来电、锁屏控制、弱网和音乐换轨尚待实机验收。

iOS / iPadOS 的[系统画中画](../apps/client/ios/Runner/AstraPicture.swift)按设备能力提供，默认关闭。开启后在下次进入单房间视频或换线时生效。[纹理桥](../apps/client/ios/Runner/AstraVideoFrames.m)对接 media_kit_video 2.0.1 的主线程帧通知，使用独立有界缓冲池。升级播放器时需要重新确认线程、缓冲区格式、纹理生命周期和插件注册名。系统窗口共享原有播放进度，只输出视频画面。应用内小窗保留弹幕。自动进入、手动暂停、关闭、全屏还原、软解性能和换房回调隔离待 Apple 实机验收。

Android 16 x86_64 独立手机模拟器从斗鱼进入小窗，系统回报 mode=pinned。两次进入和还原合计创建 1 个解码会话，未发生 Activity 重建。点击关闭后 mHoldScreenWindow 为空，重新打开确认暂停。切换初期系统短暂显示应用图标。后续已用 Studio 49 的电视标识替换宿主模板资源。多路防息屏及 Apple 混音仍待真机检查。

## 竖屏控件、本地互动和电视返回

- [选择器](../native/astra_ui/lib/src/live_room.dart)对照 [#220](https://github.com/wzgrx/PureLive/pull/220) 的默认外置与画面内选项。画面内双按钮下限为 44 + 5 + 44。宽度不足时同一菜单提供画质、线路两个操作。窄全屏显示发送图标，回放空间不足时保留播放设置入口。
- [播放器排版](../packages/presentation/lib/src/room_layout.dart)先量实际底栏，再在剩余空间放上栏，剩余不足 48 时收起上栏。聊天区优先保留输入和重连提示。[本地弹幕](../packages/presentation/lib/src/room.dart)在本机提交成功后清空，失败保留文字，换房时令旧回调失效。遵循 #96 的本机范围。
- [#357](https://github.com/wzgrx/PureLive/issues/357) 的回放工具栏、选集读取和首页侧栏各自拥有返回层级。该逻辑缺口不足以断定 Sony KD-65X8566E 上所有位置的重复返回原因。需在 Android 9 实机记录同次按下、抬起和窗口变化。
- [#358](https://github.com/wzgrx/PureLive/issues/358) 提及的背景设置、平台列表与 IPTV 设置从根主题读取同一菜单字号。Studio 补齐菜单字重、回放工具栏返回、分离选择器与草稿。以上为源码和交互设计记录，尚未运行或截图验收。

## 电视导航、菜单与桌面托盘

- #357、#358。[导航排序](../packages/presentation/lib/src/tv_menu.dart)立即更新返回规则。[翻译菜单](../native/astra_ui/lib/src/translation_tv_recording.dart)沿用设置字号，超高行先翻阅再移焦，Android 实体返回交给系统。Studio 按动作恢复焦点。待验 Sony Android 9 的按下、释放与系统回调顺序，尤其是首页退出框。当前修正未证明该机重复返回的根因。

- #357、#138。[旧电视实体键](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/LegacyTvBack.kt)区分归属和同次投递，保留最近 32 个有时间戳的终结事件。[电视键盘与手柄](../packages/presentation/lib/src/tv_back.dart)让当前界面先处理。设置从操作区回到分类，退出取消后回到原菜单。Sony Android 9 没有原始按键序列，仍需原机复验。
- #358、#22、#39。[设置](../packages/presentation/lib/src/television.dart)按统一字号测量和分栏，底板放大时保持文字和图标尺寸。[平台排序](../packages/presentation/lib/src/platform_list.dart)按平台编号恢复，首选网格保留焦点。短屏、大字、长标题待验。
- #359。[通知区](../apps/client/windows/runner/flutter_window.cpp)提供实际宽高，[桌面外壳](../apps/client/lib/desktop_shell.dart)在相同 PNG 档位内也响应尺寸变化。Studio 图标库独立模拟 16 至 80 像素的常规和录制状态。尚未在 Windows 启动新客户端。

## 后续开发和集中验收

以 Neon 9e67030e1 为行为基线。开发期先完成实现，按来源和客户端记录还缺的能力。全部编码完成后再集中编译、运行与验收，优先本地。Apple 工作流仅保留手动触发。以下批次不继承上面旧提交的运行结果。

第三批增加 13 个访客来源及搜索专属入口。当前 24 个基线来源有部分实现，未对第三批进行编译或网络验证。账号、目录、播放、弹幕、回放与设备兼容性分别验收。

## 场次、音频房和长连接

第四批接入京东直播、酷狗直播、六间房、LOOK 直播、百度直播、FC2 Live 和 Niconico。累计 31 个来源有部分实现。LOOK 使用 cryptography 处理请求，依赖解析和锁文件留在最终整合阶段。百度房间与回放入口不需要推荐列表的配置。早期只在搜索页展示未配置的百度直播，现有访客目录入口。

FC2 和 Niconico 的播放、录制各持有一次连接引用，最后一个使用方退出后回收。Niconico 的 [HLS 转发器](../packages/adapters/lib/playlist_relay.dart)只监听本机回环地址，按资源路径分配临时 Cookie，拒绝外部重定向。Android 仅对该回环地址放行明文 HTTP，macOS 沙盒需允许创建监听端口。连接异常、延迟授权、并发录制、各平台真机兼容等都待集中验收。

## 来源装配进度

- Twitch #256、#275 的[批量与单查](../packages/providers/lib/twitch.dart)按频道核对部分结果。[开播提醒](../apps/client/lib/live_alerts.dart)保留单次请求起点，后台和前台共同遵循[通知顺序](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/LiveNotices.kt)。待验冷启动、批次补查、跨场重播与后台切换。
- Twitch #261、#274 的[文字和公告](../packages/providers/lib/text_chat.dart)在去掉动作前缀后按 Unicode 标量识别表情。Studio 频道页面可演示只隐藏礼物、图片加载失败、撤回与自动档回退。真实订阅、权限、IRC 换线与录制文件仍待验。

[来源注册表](../packages/providers/lib/registry.dart)统一装配 35 个基线来源、媒体直链及跨站回放。各站详情见[来源台账](sources.csv)。有代码入口只代表开发进度。LiveMe 的访客请求配置、各站登录和多数弹幕均需继续补齐。Twitch 增加批量状态与只读 IRC，删除消息时同步移除缓冲中的内容。未做本批编译、联网或设备验收。

## 多站搜索、编号与翻页

#18、#246、#334、#350 对照 9e67030e1 的各站搜索、公开资料和目录实现。[搜索页](../packages/presentation/lib/src/live_finder.dart)在手机、桌面和电视区分当前平台、已选范围与主播查询能力。取消时保留输入并撤销旧结果的写入资格，已发出的网络请求可能继续至结束。[查询进度](../packages/application/lib/src/live_lookup.dart)只依据当前提交接收结果。编号格式提示不计入房间统计。只有主播资料时保留未知状态。

[单次查询与分页](../packages/providers/lib/search_pages.dart)分开处理整批结果、目录内筛选和真实分页。京东和 Steam 的当前页没有匹配项时也可继续。PandaLive 的两路页码分别推进。各站核对位置见 [来源](sources.csv)。Studio 支持多选范围、翻页、当前可见结果统计及 34 个来源的常见直播直达链接示例。IPTV 只使用本机目录。示例不查询站点或解析短链。本批仅有源码和离线设计映射，真实接口、网络失败、取消与重试、遥控焦点和界面渲染待集中验收。

## 礼物、快手搜索与 Studio 源码

对照 #125、#150、#192、#212，新增快手主播检索，区分同名不同等级和 H.265 线路。抖音按场次解析弹幕和礼物推送，快手按场次和游标拉取文字和礼物记录。价格、单位和图标仅按可识别元数据呈现。平台未下发时保留原文，未把空响应当作通过。

画布 1436、1458、1484、1486 关联直播间内的开关，聊天列表和飞行弹幕独立过滤。实际代码入口由 [client-links.json](../design/studio/client-links.json) 中的画布 ID、文件和唯一源码片段定位，Studio 组装时读取到“画布与代码”。旧预览组件的截图和检查记录保持独立。本批尚未重新组装离线网页或运行客户端。

## 分区与封面

[分区页](../packages/presentation/lib/src/areas.dart)对照 Studio 61、97、102、121。已接 B 站、斗鱼、虎牙、抖音、快手、小红书、LOOK 的分区入口，使用平台 ID 与分区 ID 保存关注，并支持搜索和批量取消。抖音可用分区号与类型手动进入。平台显示使用原站标，加载失败时保留字标。小红书游客会话、直播中换场及远端分类数据待验。

[封面下载](../packages/adapters/lib/covers.dart)以挂载卡片计数，等待 45 毫秒后发起，最多 6 路并发，最后一个使用者离开即取消，最多暂存 12 MiB 压缩图片。关注列表批量读取标签和备注，热门滚动时复用关注 ID 集合。覆盖 #304、#318 的代码路径，等待集成后的速度、流畅度和遥控器返回验收。

### 分区直达与跨端选择器

- #26、#63、#73、#177、#298。依据 Neon 的 room_area_resolver.dart，对照各站的实际目录，将[平台类型和分区编号](../packages/contracts/lib/astra_contracts.dart)用于卡片、收藏、恢复及[自动换台](../packages/application/lib/src/automatic.dart)。新增 19 个来源的分区入口。分类改名不影响匹配，AcFun 单独的编号有歧义时需重新选择。旧猫耳分区类型保留含义。小红书确认换场时不沿用上一场标签。
- [SHOWROOM](../packages/providers/lib/showroom.dart)独立查询公开场次和房号，累计观看不作在线人数，礼物积分保留原单位。[Picarto](../packages/providers/lib/picarto.dart)查询画师、公开分区和多人联播的对应画面。[CHZZK](../packages/providers/lib/chzzk.dart)区分直播与 #208 回放，目录按平台游标去重，HLS 和 LL-HLS 同画质分组。[共用取流逻辑](../packages/providers/lib/international.dart)保留自适应清单，分离外置音轨的节目不拆成单独画面。
- Studio 提供 34 个配置齐备时的分区入口样例，含网络电视，电视选择器、手机与桌面分区页使用同一组演示条目。百度直播目录可使用已有配置或尝试独立访客页。预览中的分类名称和画质示例仅供设计讨论。仍需集中验证真实目录、换台、旧收藏、回放分流、电视遥控器、缩放字号和站点观看限制。此前的媒体取样不计入本批运行验收。

## 百度直播访客目录

- [访客页](../apps/client/assets/guest/baidu_live.js)只从站点根页进入，按网页实际展示的频道和返回列表确认内容。S01 的购物和新闻都把推荐标为选中，列表归属以 feed.tab 为准。已渲染的房间链接仅作为明确选中的推荐页补充，状态留待房间详情核实。
- [目录与搜索](../packages/providers/lib/baidu.dart)共用频道加载，各自保留查找和翻页位置。一次最多读取 80 张公开卡片，不跨页面复用分页数据。访客页最多并行两个，10 秒截止。房间号、链接、状态查询和后台提醒不加载目录。
- Android 按独立访客窗口限制加载地址，Linux 需要带 WebKitGTK 的辅助程序，Apple 和 Windows 共用访客页宿主。S01 共四份目录响应，仅证实频道和卡片字段，缺少首页 HTML、公开导航、滚动续页与运行隔离证据。需集中验收后再判断可用性。

## 直播分享、目录与预告

- #229、#18、#246。TikTok 分享按官方短链、直播场次和主播区分，复核公开场次与账号后按主播打开。公开目录只接收当前频道及对应标签的房间。仅返回分类时可以选择分区，列表提示尚未加载。地区差异、真实评论到达率及系统分享待验。
- #177、#151。小红书优先采用直播内的用户编号作候选，换场仍需复核。访客广场保留过滤非直播条目前的尾游标。精确搜索按本场展示在播或下播，未找到时返回空。三款电视的掉帧和慢动作现象仍需原机验证。
- #73、#298。百度新闻预告样本 11586142356 在房间页提供时间和简介。推荐样本 11574803010 可按“新中式玄关挂画”或“家居日用”检索，导航仍按实际频道。预告只回填当前房间，首帧前不写历史。未提供目录配置时可尝试读取公开推荐。
- Studio 新增公开目录、直播分享和预告示例。以上依据固定基线样本和源码核对，尚未执行客户端和设备验收。

## 按主播恢复播放、跳页与回放

- [LiveMe](../packages/providers/lib/liveme.dart) 对照基线 liveme_site_test 第 637 行起的同主播重开样例。明确类型的付费和非公开场次仍受限。推荐页无独立短号的联合直播不终止分享查找，沿用原有页数和时间上限，连续三次空页停止。[播放器](../packages/application/lib/src/fresh_line.dart)在传输失败且候选用尽后，只为明确提供此能力的来源重查短号、主播和场次，保留原画质。同一场不重复使用失败地址，新一场单独登记。录制和聊天不跨场，目录外播放及真实重开待验。
- [克拉克拉](../packages/providers/lib/room_shares.dart) 对照 S01、S04、S05。19 位房间编号保留字符串，数值只接受可精确表达的正整数。冒号昵称可检索，无效纯数字 UID 不提交。直接进入第 2 页保留该页去重，连续滚动另外保留跨页去重。S06 非数字分享仍缺反向对应证据。
- [京东直播](../packages/providers/lib/cn_catalog.dart) 接入 [主播回放](../packages/providers/lib/replay.dart)。两个 S05 公开最近回放样本各 10 条，未见分页依据。直播目录保留模板 1，模板 3 只用于精确场次对应。详情缺少主播时仅在打开回放后按需补读公开目录，最多 8 页、8 秒。支持显式 UID。选中时重新核对该场录像，沿用同场次历史和进度。预告、暂停、已结束、无录像及观看受限分开表达。
- [回放页](../packages/presentation/lib/src/archives.dart) 日期筛选、排序和错误提示使用现有词表。Studio 的京东示例保留平台和列表返回路径，10 项只作展示。仍需核对近期回放实际可用性、不同语言布局、电视焦点和手机小窗。公开评论读取与独立消息通道的差异继续保留。

## 输出恢复、多画面退出与录制中断

- [#237](https://github.com/wzgrx/PureLive/issues/237) 涉及 Windows 11 24H2 多屏播放。[Windows 软件帧](../apps/client/windows/video/video_output_manager.cc) 使用整行字节数作 [mpv SW_STRIDE](https://github.com/mpv-player/mpv/blob/master/include/mpv/render.h#L390-L429)，发布到 [Flutter RGBA 纹理](https://github.com/flutter/flutter/blob/master/engine/src/flutter/shell/platform/windows/external_texture_pixelbuffer.cc#L58-L60)前补齐不透明度。缓冲区忙时跳过一帧，GPU 失效只转软件一次，终止输出交给对应播放会话。旧基线按行计算，Astra 的步长错误不足以解释旧报告。
- [#49](https://github.com/wzgrx/PureLive/issues/49) 和 [#339](https://github.com/wzgrx/PureLive/pull/339) 的 [Android 画面](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/VideoSessions.kt) 随可见窗口和当前输出重新计时。原生画面丢失后尝试纹理。退出仅听、归还悬浮窗和纹理重绑后等待当前帧。持续采样只用于已启用监测的会话，缓存至少 2 秒且连续八次时钟与帧均未前进才判为共同停滞。暂停、拖动、变速、借用小窗及长采样间隔重置判断。低帧率、Sony Android 9 和 MT9655 待真机。
- [#340](https://github.com/wzgrx/PureLive/issues/340) 的 [Android 输出](../packages/media/lib/android_decoder.dart) 持有关闭回执，迟到的纹理也要释放。解绑失败时逐个清理，保留其他格子的释放机会。[录制](../packages/application/lib/src/recorder.dart)区分用户暂停和系统服务中断，保留其他房间的开播计划。系统中断暂停新调度及自动转封装，回前台再续。启动恢复取流计入服务准备。Android 17 模拟器已覆盖主辅 1+3 停录和换台，系统超时与进程中断恢复见本页 Android 17 模拟器记录。原机闪退及 #239 原始样本仍待实测。
- Studio 播放信息可选择纹理重建与时钟停滞示例，录制通知可模拟服务中断及返回前台。以上均为静态代码和示例资料，尚未确认原设备故障根因。

## 网易 CC 房号、画质和礼物计数

- [房间和线路](../packages/providers/lib/cc.dart) 分开校验公开房号、内部房号和子频道。分享和直接搜索区分未开播、主播不存在。播放接口空正文可回落同频道旧线路，明确失效或场次冲突时停止。S05、S06 旧 high 与新 ultra 对齐，旧 medium 对应新 high。标称码率不代表实际播放码率。
- [投递号](../packages/application/lib/src/chat_receipts.dart) 依照 #198、#199 涉及的旧 CC 解码与合并代码，将相同商品的单笔发送在 5 秒内相加，同号仅增加差额。资料补全只修正现有行和待写 XML。其他来源的累计通知沿用 15 秒。旧 PR 的访客文字和在线人数记录不覆盖真实礼物。平台实发连击、撤回与完整目录待补证。
- [列表](../packages/application/lib/src/conversation.dart) 在入队前过滤隐藏礼物。普通新礼物每秒最多 10 行，礼物最多占一半队列且不超过 150 行。列表限流单独显示，飞行与录制各自控制。待呈现队列与当前列表分别索引在场连击，普通新礼物的准入无需遍历弹幕。历史阅读窗口按原槽位更新，撤回、过滤和切房同步清理。仍待高峰帧时、长按停留与多画面实测。
- Studio 并列显示 35 个来源的旧资料与当前进展，代码位置取自实际映射。示例中的重复投递、补齐名称和限流均为本地演示。

## YouTube 分区与分轨录制

- #230 复核至 2026-12-03 的关单后反馈。旧版 S01 六个栏目分别包含 2、0、0、12、12、2 个在播卡片。栏目名、标签和分区入口按公开页面读取。热门、分区和搜索的续页独立，后续栏目按需加载。Studio 第二页为模拟数据。
- [直播间](../packages/providers/lib/youtube_room.dart)将关注的频道和选中的视频分开。[目录](../packages/providers/lib/youtube_catalog.dart)按视频编号跨页去重，保留同频道同时进行的各场直播。旧分区备份带有公开入口时可以直接恢复，只有摘要时等同一分区再次出现。频道主键的本地收藏和历史在 30 分钟内优先恢复原场。视频主键优先确认所选场次，确认结束或失效后再查询频道。普通公开视频链接用于定位频道。真实地区差异、跨设备恢复和同频道多场直播待验。
- [聊天](../packages/providers/lib/youtube_messages.dart)用本场视频核对频道。S10 首屏样本中有 50 条置顶留言和 3 张置顶贴纸，恢复按剩余秒数计算，避开飞行弹幕和录制。Studio 可在分区中选择直播，点醒目留言模拟到期或撤回，房间菜单可预览下一场。实际连接、菜单、贴纸和撤回时序待验。
- 线路按主清单、两个子清单和音轨身份区分失败请求。偏好只存摘要。切画质、多画面自动降档、排队与录制重连按名称和语言保留音轨。S07 的六个清晰度没有独立音轨，不能证明多语选择和重连可用。
- 录制保留相交轨道的相对起点，偏差超过两秒时明确报错。按下一片时长收尾，核对完整组的长度和恢复点。原始分段异常、末尾缺音、重封装和解码同步均待实际文件验证。

## 主播检索、目录更新与录制音轨

- LiveMe S01 两页同一场直播的在线人数从 5 到 9，累计从 18 到 43，热度从 401 到 435。目录按相同来源、主播与场次更新原卡片。S02 的粉丝数进入房间和主播搜索排序。克拉克拉 S03 只给昵称时继续显示状态未知。
- 百度 S01 新闻十条中六条直播、三条预告、一条回放。缺本房录像时标注暂无回放，进房重新判断。S02 明确未找到与接口失败分开处理。参照旧版目录全页重复、详情稀疏和无录像样例。Studio 频道为本地演示，访客推荐待验。
- 克拉克拉 S04 直播卡片有 193 位在线听众，S05 房间详情缺在线人数和开播时间。同场保留卡片信息，其他场次不复用。录制元数据可提示探测音轨，旧录制按来源补充提示。仍要用真实媒体验证音轨、首帧、切线和重播。
- 上述为源码与固定样本对照。未运行新客户端、网络试播或设备测试。

## 访客弹幕、礼物和电视播放统计

- 复核 #177 的 30 条评论、#198 的 1 条评论与 #229 的 6 条评论。京东 S06 的 44 帧中有 2 条文字，S07 的 22 帧未见文字。公开页现在按节目隔离读者，保留本场状态，重订阅不重放历史。京东独立通道、TikTok 访客可见范围、CC 实发和撤回仍有验证缺口。
- 小红书用公开资料补足同场用户与粉丝牌。量级与精确人数分开。CC 与录制队列区分补资料、增量和撤回，已写入的记录不追改。
- Android 播放信息在原刷新周期内显示解码输出、区间丢帧和倍速。切线、换解码器、变速、断点和采样长间隔重置。只供排查，不按短时波动重连。Studio 提供首帧、平稳、低缓冲和丢帧示例。原三款电视的微卡、慢动作和弹幕延迟尚未复验。
- Twitch 收藏与换台按明确的编号和简称恢复，保留先出现的标题。未知编号留存并提示，搜索与关注使用各自范围。仍需验证混合备份、分页失败重试和跨端改名。

## 分区、收藏恢复与主播状态

- [YouTube 目录](../packages/providers/lib/youtube_catalog.dart)的固定 S01 样本包含 28 张直播卡和 27 个视频，同一频道同时开播和同一视频重复展示需要分开处理。搜索扩展目录时一并保留默认目录的下一页。新关注按[确认过的频道](../packages/contracts/lib/src/room_share.dart)归并，已有关注原键优先。频道刷新和按场播放分别核对。Studio 中可试选「沿途放映室」的两场直播。
- [Twitch 分区](../packages/providers/lib/twitch.dart)同页核对游戏编号和英文标识。仅在对应关系明确时补旧收藏与备用来源。Studio 目录可按示例编号 33214 查找 Fortnite。真实分页、同频道多场切换与聊天图片仍待集中验收。

[Twitch](../packages/providers/lib/twitch.dart) S01 标签列表中的 41 项有 1 项缺少译名，英文样本可补。进入时读取首屏和标签，分类、全部游戏和关键词搜索按各自的游标续页。沿用每类至多 50 页的保护上限，空结果和重复标记停止。[分区网格](../packages/presentation/lib/src/areas.dart) 与[备用来源](../packages/presentation/lib/src/fallback.dart) 共用加载、重试与滚动位置。旧版数字编号保留供[导出](../packages/adapters/lib/legacy.dart)，按 shortName 打开。Studio 画布 97 的 Twitch 选项使用本地示例。实际游戏检索、跨端迁移和遥控器焦点待验。

[LiveMe](../packages/providers/lib/liveme.dart) S01 两页均含 20 个公开节目。原页移位后在时间和页数预算内寻找同一节目。S03 映射与 S04 在线字段都不单独判作开播。[百度直播](../packages/providers/lib/baidu.dart) 保留频道与主题，S02 的预告独立于开播和回放。两站的额外服务配置未发现接入。LiveMe 目录外详情仍有缺口，百度已补独立访客路径。未使用账号或联网试播。

## Twitch 与 SOOP

[Twitch](../packages/providers/lib/twitch.dart) 的 S04 搜索结果只在 channels 上给出下一页标记。目录按直播语言隔离，按每个游戏的多个类型过滤并保持同一收藏。首次实现只取三页，已由按标签独立加载取代。[弹幕](../packages/providers/lib/text_chat.dart) 以节目及接收频道为准，实站重连、多格与录制并行待验。

[SOOP](../packages/providers/lib/soop.dart) 的 S03 末页为 20 条，S04 空搜索仍有 30 条推荐，S05 限订阅样本标记为 2。各列表分别计算下一页，站台状态与实际观看资格分开。[本地表情](../packages/providers/lib/chat_art.dart) 357 个词码与每个切片的图片字节逐一对照旧版素材，主播表情优先。站台、旧站、应用与内嵌频道在 [Studio](../design/studio/previews/find-preview.js) 共用示例规则。以上为历史样本及源码核对，真实接口、账号、播放器和前台显示尚待验收。

## Kick、FC2 与 Niconico

[Kick](../packages/providers/lib/global_channels.dart) S06 主清单有 1080p60、720p60、480p、360p 和 160p。#26、PR #31 仍需核对当前 Windows 访问和画质切换。平台明确的 18+ 标记作为频道提示保留。[FC2](../packages/providers/lib/control.dart) 目录和房间使用各自的开播时间字段。画质与传输延迟分开，受限房间保留提示。

[Niconico](../packages/providers/lib/niconico.dart) 在确认原节目发布者后再查当前节目。旧收藏原键保留，官方节目保持单场。[本机清单](../packages/adapters/lib/playlist_relay.dart) 按分辨率与带宽匹配固定档位，并保留引用的媒体组。FC2 与 Niconico 的 Studio 菜单是交互示例。以上为源代码和历史资料核对，尚未验收实际权限提示、音轨、字幕、换场、重连和录制。

## 京东、酷狗与百度

[京东和酷狗](../packages/providers/lib/cn_catalog.dart) 分别依据累计位置和末页标志翻页。京东 S05 的已结束节目仍有直播地址，进入回放只读取当场录像。酷狗 S05 的 rate 为档位编号。#180、PR #216 和 #278 的实际显示、编解码与电视焦点待验。京东公屏仍依赖网页，与基线原生消息连接存在差距。

[百度](../packages/providers/lib/baidu.dart) 主备线路按档位和编码分组。推荐目录优先采用已有配置，独立访客页作为未配置时的入口。房间直达和分享独立。京东、百度回放沿用[时间轴](../packages/presentation/lib/src/timeline.dart)。百度以录像编号区分进度，没有编号时只在当前播放中定位。多档画质与单档底栏、重进房间、换档续播和弹幕断线尚未运行验收。

## 微博、Steam 与六间房

[微博](../packages/providers/lib/web_channels.dart) S02、S03 返回同一地址两次，实际格式为 FLV。#88、PR #92 沿用真实档位。公开回放按场次保存进度，直播录制跳过已结束的录像。[Steam](../packages/providers/lib/more_channels.dart) S05、S09 提供独立音轨，固定画质保持配对，接收端使用完整主清单。[六间房](../packages/providers/lib/cn_catalog.dart) 的 S05 样本声明 AVC、1024 × 768、2652 kbps。数字表示本场视频码率，人气独立显示。

[录制重连](../packages/application/lib/src/recorder.dart) 在进程内保留正在录制的明确场次。断流后新请求与预取线路都需核对。场次变化后结束重试，自动监控可另行调度。无编号来源和进程重启不继承该判断。以上仅核对源码与旧样本，公开回放、跨场断线、投屏、音画同步与原设备仍待集中验收。

## TwitCasting、PandaLive 和 17LIVE

[TwitCasting](../packages/providers/lib/global_channels.dart) 分开查询关注状态、频道资料和节目线路。换场后丢弃上一场的页面信息。[PandaLive](../packages/providers/lib/more_channels.dart) 同步主播与当前场次，S06 主清单列出原画及四档转码。额外读取失败时自动播放仍可用作候选。[17LIVE](../packages/providers/lib/web_channels.dart) 按地区分别去重。房间号保持稳定，场次编号用于聊天断点。Wansu 首线路不提供 H.264 转码选项。#18、#246、#278、#298 和 #326 的代码关联与待验范围见反馈表。

手机、桌面与电视共用[房间公告](../packages/presentation/lib/src/room_details.dart)标题词表。保留主播正文。以上仅核对历史样本和源码，待集中编译、真实画质切换、续接、录制及窄屏验证。

## AcFun、映客与克拉克拉

[AcFun](../packages/providers/lib/acfun.dart) 独立查询开播状态，目录各自保留游标，画质按实返档位选择。[映客和克拉克拉](../packages/providers/lib/room_shares.dart) 分别校验主播与直播场次。#18、#246 的非数字克拉克拉链接依赖官方公开跳转或规范地址，尚未证实旧链接均可恢复。#326 的跨场重连待验。

克拉克拉若只有音轨，[mpv](../packages/media/lib/astra_media.dart) 和 Media3 结合轨道与音频播放进度确认，视频轨存在时继续等待画面。单间显示听播状态，[多画面](../packages/presentation/lib/src/wall.dart) 保留主播和音量信息，副屏排除音频源。以上只核对源码与历史样本，待集中编译并核对真播和跨端表现。

## YY、LOOK 和 LiveMe

LiveMe 恢复播放时单独核对读取推荐页的时序，明确空场次立即结束。克拉克拉按 S04 和 S05 复核同一主播重新开播，播放故障优先采用已核实的同场备用线路。S08、S10、S11 的公屏入场、听众、连击和付费提问在新客户端仍待运行验证。

[YY](../packages/providers/lib/yy_streams.dart) 的桌面请求保留 text/plain。S06 的请求档位 3 对应实返档位 2，备用线路只合并同档数据。旧移动偏好按码率选择。主播、频道、子频道与开播时间用于续接核对。#154、#326 的运行验收仍需覆盖详细线路、换房、重连和多画面。

[LOOK](../packages/providers/lib/look.dart) 的视频、语音列表按各自的 hasMore 结束，房间和聊天核对同一场次。语音间纯音频，HLS 和 FLV 分别选择。需验票、仅客户端可看和受限房间不会被当作公开线路。

[LiveMe](../packages/providers/lib/liveme.dart) 以短号归并用户与场次链接，推荐以 next_page 续页。缺少场次服务配置时优先使用同主播、同场次的公开推荐。目录外须独立确认开播，并核对[公开页面](../packages/providers/lib/liveme_page.dart)的视频作者与免费直播声明，尚缺实播样本。以上仅依据源码及仓库样本，等待集中验收。

## BIGO 公开直播和独立录制

静态对照 Neon 的 S03 公开场次资料和 S04 媒体清单。[BIGO](../packages/providers/lib/bigo.dart)按使用者分别取得清单，保留 HTTPS 端口和相对分片。[媒体格式](../packages/providers/lib/bigo_media.dart)仅对带声明的媒体段生效。普通 HLS 仍走通用路径。每个转发条目保留对应的清单版本。独立读取[分片开头](../packages/adapters/lib/packet_stream.dart)时按实际字节位置处理，后续内容按需写入。

[重连](../packages/application/lib/src/fresh_line.dart)和[录制](../packages/application/lib/src/recorder.dart)按房间、主播、场次和档位核对。Studio 对应单档“直播自动”。BIGO、FC2 Live 和 Niconico 不发起新投屏，已有投屏仍可停止。回归时对照普通与特殊清单、短分片、中途续读、清单刷新、快速换房和关闭播放器后持续录制。未编译或实播。

## 弹幕遮挡和壁纸转场

2026-12-15，复核 #315、#330、#332、#345、#346、#355、#356。按 9e67030e1 的 styled_danmaku_overlay_test.dart 及 danmaku_overlay_test.dart 复核多样式、贵重礼物、低频可见窗口和固定条占位。Studio 弹幕设置可同时查看滚动、上方固定、下方固定及右侧列表。当前只完成源码和关联核对。待 K90 复验虎牙断流后恢复、长按和旋转，并对照斗鱼有无壁纸的转场及帧时。

2026-12-15 对照 12 月 11 日以来更新的 28 个 issue 和 1 个 PR，已有编号与更新时间一致。#355、#356 的 K90 报告仍待原机复验。按 #346 关闭结论保留同条件下空轨优先，其次按间距选轨。

[全屏列表](../packages/presentation/lib/src/room.dart)仅提取可见末尾，实际行数变化才更新飞行层占位。[弹幕](../packages/presentation/lib/src/flight.dart)以相同区域绘制和点按，按住固定弹幕不影响其他条。参数移到设置预览下方，Studio 同步滚动、方向及固定选择。

[背景](../packages/presentation/lib/src/backdrops.dart)在切换草稿前准备图片首帧。[导航](../native/astra_ui/lib/src/home.dart)在转场退出时恢复模糊。待对照无壁纸和静态壁纸下的斗鱼 FLV、虎牙网络恢复、电视侧栏焦点及手势返回取消。

## 海外直播预读与多画面录制

- [#240](https://github.com/wzgrx/PureLive/issues/240)、[#195](https://github.com/wzgrx/PureLive/issues/195)、[#230](https://github.com/wzgrx/PureLive/issues/230)、[#263](https://github.com/wzgrx/PureLive/pull/263)。对照 Neon 9e67030e1 的 live_media/lib/src/input.dart、relay/hls_window.dart 和 live_hls_prefetch_test.dart。[预读](../packages/adapters/lib/live_ahead.dart)等实际读取整片且再次请求对应清单后启动。单播放器同时最多三片，分轨共享名额。每轨最多保留 12 个读取项。全局读取上限为同一 Dart isolate 内 6 个分片和 2 个轮询，预读内容总计 24 MiB，单个海外分片至多 12 MiB。该上限不含解码器、服务器发送缓冲或磁盘回看。
- [清单](../packages/adapters/lib/live_window.dart)仅在序列、时长及身份可核对时保留整片，复杂时间线不拼接，暂停和结束停止预读。回放和录制仍有独立策略。集中验证需对照同一慢分片流、实际 SOOP 1080p60、音视频分轨、换线、上游删除已读片、失效地址交接和关闭。旧版本实测不计本次。
- [#340](https://github.com/wzgrx/PureLive/issues/340)、[#239](https://github.com/wzgrx/PureLive/issues/239)。[播放缓存](../packages/contracts/lib/src/playback_capacity.dart)参考 Neon 的 MpvDemuxerBudget。Android 依据 [Media3 1.11.1](https://github.com/androidx/media/blob/1.11.1/libraries/exoplayer/src/main/java/androidx/media3/exoplayer/DefaultLoadControl.java) 的读取策略为每个播放器单独分配缓存，动态目标保留短时启动余量。mpv 独立调整前后读取量。磁盘回看容量不变。
- [录制服务](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/RecordingService.kt)在启动过程中收到停止时先完成前台登记，通知按任务版本核对，按[系统时限](https://developer.android.com/develop/background-work/services/fgs/timeout)退出。写入阶段才使用录制 Wi-Fi 锁，收尾阶段释放。需 Android 17 原场景、快速停启、前后台、停止后立即换台、低内存和并发转封装验证。未确认原机闪退的具体原因。

## Windows 多画面与网易 CC

- [#237](https://github.com/wzgrx/PureLive/issues/237)、[#119](https://github.com/wzgrx/PureLive/pull/119)、[#263](https://github.com/wzgrx/PureLive/pull/263)。对照 Neon 9e67030e1 的 Windows 渲染器和本地锁定的 media_kit_video 2.0.1。[窗口通道](../apps/client/windows/video/media_kit_video_plugin.cc)按窗口登记，等视图挂载后再取顶层窗口。关闭先使通知失效，渲染工作完成后再确认释放。占位纹理只发布编号，绘制成功才交付画面尺寸。设备不可用时尝试软件输出。缩放时已有两份注册对象等待回收就延后再次分配，注销回调触发重试，关闭后不再调度。
- [每格尺寸](../packages/media/lib/windows_viewport.dart)按物理像素向上取整为 64 的倍数，按填充方式保持视频比例，拖动中合并调整，不更改直播流及录制画质。待集中核对 Windows 11 24H2 双显示器不同缩放率、软硬解、显卡重置、四画面一小时以上播放、频繁换台和关闭。旧版本报告中的 65 分钟不计入本次。
- [#198](https://github.com/wzgrx/PureLive/issues/198)、[#199](https://github.com/wzgrx/PureLive/pull/199)、[#18](https://github.com/wzgrx/PureLive/issues/18)。CC 区分主播公开房号、内部房号和子频道。公开网页分享使用主播 CC 号。[礼物补全](../packages/providers/lib/cc_gifts.dart)限单连接内同组递增的投递，最多保留 256 组。重复与迟到计数不续期。Studio 为离线演示。礼物实际投递、完整目录和撤回仍无本版证据。

## 小红书同主播重开、分享与账号

- [#177](https://github.com/wzgrx/PureLive/issues/177) 电视「工具 → 播放信息」显示 Android 可见视频的近五次有效采样，分开显示设定速度、实测进度与丢帧率。S01 同档 H.264 含一条 HLS 和三条 FLV。[试用线路](../packages/application/lib/src/live_line_trial.dart)仅针对当前单房直播。持续丢帧只调整试用候选顺序，原线路有效时可还原。候选起播失败时对可恢复的错误尝试一次原线路。Studio 演示不代表三款电视盒子的实测结果。
- [#302](https://github.com/wzgrx/PureLive/pull/302) 观众活动开关是新增本地偏好，独立于原 358 个键。进场和点赞默认隐藏。礼物先核对发送者和交易，再处理连击累计回落。Studio 在小红书房间菜单提供两轮送礼及观众活动示例。
- [跨场索引](../packages/contracts/lib/src/room_share.dart)只信任本机已核对的场次。搜索、分区、提醒、关注批量操作和备注沿用原键。备份只保留候选信息，导入后重新核对。多个旧键指向同场时保留原记录，不代选删除对象。

- [#151](https://github.com/wzgrx/PureLive/issues/151) 和 [#236](https://github.com/wzgrx/PureLive/issues/236)。对照 Neon 9e67030e1 的 fixtures/xiaohongshu/S01-room-live 与 S01-room-ended。[本场解析](../packages/providers/lib/red_broadcast.dart)使用当前房号对应的 deeplink 核对主播，忽略下播页的下一间推荐。并行关注刷新逐页复用目录，最多五页，候选仍由直播页核对。不按同名跳转。无可靠主播标识的旧关注，以及当前公开目录没有收录的场次，仍可能错过开播。
- [#18](https://github.com/wzgrx/PureLive/issues/18) 和 [#246](https://github.com/wzgrx/PureLive/issues/246)。[分享](../packages/contracts/lib/src/room_share.dart)只取公开场次号，二维码、网页和分享码使用已确认场次，数据库保留原收藏编号。Studio 搜索只处理本地示例。
- [#301](https://github.com/wzgrx/PureLive/pull/301) 的昵称和登录状态由[账号页](../apps/client/lib/account_pages.dart)主动核对。仅在平台明确返回过期时停用该条，普通网络失败保留上次记录。当前使用普通账号查询请求，服务端是否接受仍待验证。Studio 使用虚构状态，未读取真实账号。消息仍为访客模式。
- [#177](https://github.com/wzgrx/PureLive/issues/177) 的[播放器线路](../packages/providers/lib/room_shares.dart)分画质、编码、格式和主机累计编号，不再每行从头计算。关闭后最后回复确认目录能够显示，三款电视盒子的慢动作、微卡顿和弹幕延迟仍待设备复验。编号修正仅针对线路记忆。

## 小红书游客访问

#177 及 #302 的目录、弹幕和观众提示对应 [访客页面](../apps/client/lib/public_red_pages.dart)、[网站数据](../apps/client/assets/guest/xhs.js) 与 [消息分类](../packages/providers/lib/red_chat.dart)。仅请求公开直播列表、分区或指定场次。没有提供站点登录、外发消息或读取个人资料的脚本接口。

Android 使用独立 WebView 配置并在访问前后清理。缺少多配置、文档启动脚本或独立清理能力时保留公开链接解析，不清理主配置。其他客户端使用插件私密会话。依赖按 Neon 端已有接口选取，系统支持、运行时资源、首条消息延迟和低配电视兼容需集中验证。

## 配置、屏蔽和用户标记

[配置定义](../packages/contracts/lib/src/preference_rules.dart)按旧版键名、类型、范围、步长、默认值与别名记录 358 项。336 项属于原可同步范围，另有 17 项内部值和 5 项本机值。普通备份还排除路径、端点、账号、自动化权限等配置，实际用户界面和运行时消费应另查[配置表](settings.csv)。原版 tvMode 是播放类型，映射为 tvPlaybackMode，与界面模式布尔值隔离。

旧库以只读方式获取分区、屏蔽词、屏蔽昵称和标记用户，合并时保留本地已有内容。画布 492、2007、2019、2033 对应屏蔽入口和查找，2045、2049、2053、2057 对应标记、样式和备注。标记需平台提供稳定的公开 ID。屏蔽词中的简单正则限制数量、长度和复杂度，暂未支持的表达式保留原文并提示。设置有定义不代表已接入，运行时兼容性仍待集中验证。

## 本机观看事件

对应 Studio 432、437、1392 的 [观看记录](../packages/presentation/lib/src/history.dart) 与 [本机事件](../packages/adapters/lib/history_store.dart)。首帧实际呈现后开始一个时段，暂停、退出、换房及最终失败结束该时段，自动恢复与线路选择延续同一时段。只对打开开关的设备记录。旧库中的有效本地事件仅在导入预览明确勾选后合并。导出关注仅包含房间及分区；资料备份继续保留最近访问记录，但不含本机事件、会话标识和日志开关。[本地事件操作](../packages/presentation/lib/src/history_actions.dart) 默认导出时间、事件类型、平台和固定原因。每次导出可选主播名、本机最近保存的标题、房间号与公开抖音号。仅关联本机仍保留的房间，缺失的号码不推断。历史和事件支持分别批量删除，提交复核全部选中记录。#309 的关闭后建议已纳入。多窗口删除与导出文件待验。

[最近观看时段](../packages/application/lib/src/watch_span.dart) 按平台、房间摘要与会话配对。只有开始或停止时保留单端时间。按设备日历划分今天、近七天、本周、本月和本季。[列表统计](../native/astra_ui/lib/src/collection_stats.dart) 区分当前页、筛选结果与已加载总数，本地事件按房间去重另计。#350 的跨端布局与午夜切换待验。

## 播放档位和线路

#279、#280、#299、#303 对应 [抖音档位](../packages/providers/lib/douyin_quality.dart) 和 [公开页面数据](../packages/providers/lib/douyin_page.dart)。按 UTF-8 字节读取分块和行引用，合并不同编码、旧 FLV 与 HLS 表，跳过没有可播地址和纯音频的档位。保留原名与编号，按可比的同编码组内等级、像素数、码率排序。别名用于旧偏好匹配。#18、#29 的抖音分享在提交后解析场次和固定房间，旧场次过期时按房间重新查询一次。待核对原直播间、跨场次和跨端分享。

#152、#245 对应 [共享选档](../packages/application/lib/src/quality_order.dart) 和 [面板](../packages/presentation/lib/src/room_quality.dart)。控制栏、线路菜单、恢复提示和播放信息按同一档位编号。平台声明与解码结果分开显示。自动选择跳过手动专用项，单间和多画面共用编码偏好，录制使用独立画质。投屏、直链与本机的切换状态各自独立。Studio 画质示例使用本地数据，含两个同名高清档位以及切换后可用线路变少的情况。

[房间偏好](../packages/application/lib/src/playback_choices.dart) 在 SQLite 写入时复核已读状态，冲突后重读并合并。同画质下同名线路可用分发主机摘要区分。主机重新分配或匹配失效时采用默认值。匿名或仍然重复的线路单独撤销旧线路记忆，手动选档在出画后生效。清除、导入与重置更新本机代次，过期请求不得回写。#198 的 [CC 礼物](../packages/providers/lib/cc_chat.dart) 保留接收人，列表仅在显示昵称且明确送给其他人时标注。多窗口冲突、恢复、真实投递和切台仍待集中验收。

## 飞行弹幕与壁纸

本机弹幕单独计数，平台滚动与固定消息共享上限。暂停冻结同一轨道内的关联消息，长按松开后扣除冻结时间。列表撤回、过滤和换房使消息菜单失效。Studio 可演示指定消息撤回和 CC 礼物重复投递、补名称、连击和新一组。#198 的真实价格与撤回、#355 的弱网重叠、桌面失焦和小窗动画仍待集中验收。

#193、#199、#211。对照 Neon 的 portrait_chat_overlay.dart，[左下堆叠](../packages/presentation/lib/src/portrait_flights.dart)从同一画面消息流读取，按实际字号、表情及安全区排布最多六条。播放时间和本地时间独立，消息八秒到期。按住及查看操作时冻结。Studio 的两个竖屏预览可在本地模拟暂停、本地消息、撤回和过期。默认仍选择滚动布局。

#306、#307、#345、#355、#356。与 Neon 的 danmaku_overlay_picture_cache.dart 对照，[同一画布的文字缓存](../packages/presentation/lib/src/flight_ink.dart)最多 64 条，绘制记录估算上限 512 KiB。表情保持独立资源，撤回或内存压力时清空复用项。暂停时两级普通排队项清理，优先项保留原期限。启用壁纸的 Android 非电视页面与播放器共用[不透明转场](../packages/presentation/lib/src/appearance.dart)，系统交互手势按平台处理。均为编码记录，待集中验证。

对应 #80、#330、#355、#356。分离接收时钟与呈现时钟，页面隐藏、切回和暂停时不累计停顿时间。恢复时最多计入 50 毫秒的时钟差，轨道间距按实测文本宽度及同轨末条速度限制。离场和队列淘汰立即释放文字对象，长按只命中当前位置。壁纸导入时将首帧最长边限制在 2048 像素，保留原图文件，透明背景只用于首页。以上均为实现说明，尚无本批编译、K90 操作或性能数据。

## 失败换台和定时轮播

[自动换台](../packages/application/lib/src/automatic.dart)在耗尽后等待本机资料库提交的变化。关注新开播和重加轮播成员只释放新增候选，已移除的轮播条目不接收先前的查询结果。热门和分区随机化限制在首批记录内，优先级分桶后仍受候选数量上限约束。单台和多画面复用同一调度逻辑。已静态对照原版用例，尚待集中验证通知时序、后台切换和电视遥控器操作。

#68、#115、#226、#234、#285、#352 对应画布 1265、1271、1658、1965。故障换台默认关闭。播放器恢复耗尽后重查当前房间两次，再按用户顺序逐层核验候选。只切换到确认在播、未占用的房间。临时弹窗、手势和失焦会使检查让出，最多被动等待一分钟。插播期间自动换台保留原房间，手动换台结束插播。独立轮播列表支持从历史、关注、链接和卡片添加。多画面逐格处理。选定换台候选后复查两套优先级。断流、恢复、并发占位与焦点待验。

[#226](https://github.com/wzgrx/PureLive/issues/226) 的[关联组轮播](../packages/presentation/lib/src/related_rooms.dart)从当前房间开始。按列表或随机播放，每间 5 至 86400 秒。播放前重新核对成员，设置仅本次有效。[轮播计时](../packages/application/lib/src/room_rotation.dart)按可见播放累计，切换档位和线路、弹窗、暂停和小窗期间保留进度。切到组外结束本次轮播。失败时等待 3 秒换至下一间，本轮均失败时停止。独立队列、组编辑、多窗口及真实播放待验。

## 观看计划与定时关闭

#225、#293、#324、#351 关联 Studio 2871、1961、1965、1938。前台按本地时间执行，同一房间可有多个时段。每日计划按本地日期去重，倒计时保存绝对到期时间。最多补开两分钟。批量选择仅作用于当前搜索结果，保留筛选外的选项。改时保留暂停状态，冲突时保留原计划。导入新增计划默认暂停。

- [开播插播](../packages/application/lib/src/agenda.dart)共用单间与标签规则。插播按标签、主播或标题关键词、计划顺序分级。收到结果后按新标题和当前成员重新排序。到期计划先按截止时间选择，等音乐与动态背景释放后在跳转前复核。场次编号晚到只补记，同一编号在短暂断线后继续去重。重启后继续遵守插播间隔。录播频道可监控，只有确认在播才会插入。近期最多保留 16 个场次编号，编号缺失时参考可信开播时间和持续下播后的恢复。显示失焦、弹窗、轮播、小窗、暂停和睡眠定时期间避让。提醒和插播的触发记录各自隔离，均不随计划导出。
- [共享状态查询](../packages/application/lib/src/status_checks.dart)供关注刷新、开播插播、故障换台与 Android 提醒使用。每个目录实例只合并正在进行且房间身份相符的请求。按来源分批，SOOP 保留关注快照路径，批量缺项逐间查，未确认的结果不写回。后台通知使用独立实例。实际请求个数、时延、开播率、跨日时区与多窗口冲突待验。
- 定时关闭到期暂停观看，直播释放播放器，点播优先保留进度。倒计时弹窗只在前台、未锁定且房间可见时显示。系统唤醒、遥控器焦点和退出竞态待验。

## 本地互动

Studio 2073、2081、2089、2097、2101、2863、8569、8604 对应 [互动面板](../packages/presentation/lib/src/interaction.dart)、[弹幕样式](../packages/presentation/lib/src/local_style.dart)、[本地经验及礼物](../packages/application/lib/src/interaction.dart)。依照 #96 的决定只做本地展示，应用不向直播平台发消息或付款。保留原礼物标识和点数，最近 2000 条私有记录单独存储和导出。进入房间可显示最近一天的 20 条本地弹幕，手动重放不再次结算。历史文字没有原始日期时显示日期未知。旧数据库及 JSON 导入须显式选择互动记录，手动完整备份仅在本次勾选时包含互动正文，支持本机文件和 HTTPS WebDAV。自动备份和仅关注不包含。旧库已采用标记防止恢复已清空文字。无日期文字仅填剩余容量，分批导入时同样排在有日期记录之后。Studio 的备份内容、上传和恢复预览已关联 Flutter，待运行验收。六种文字样式、连送、午夜结算、前后台与多尺寸实际呈现待集中验收。

## IPTV 资料迁移与节目回看

[来源菜单](../apps/client/lib/source_actions.dart)按播放列表和节目单分别提供操作。[列表统计](../packages/presentation/lib/src/tv_sources.dart)固定在滚动区外。修改热门、刷新、频道管理与当前播放列表互相独立。移除默认节目单后保留选择，显式恢复成功才重新启用。[节目解析](../packages/providers/lib/guide.dart)共用 JSON 与 XMLTV 索引，保留多个频道名称、时区和回看标识，重名不自动匹配。对应 #48、#69、#104、#170、#358 及 PR #77。本批仅完成源码和 Studio 映射，跨日回看、删除途中刷新、遥控器与缩放仍待集中验证。

Studio 1711、1724、1726、1732、1734、1736、1977、2833 分别关联 [频道管理](../apps/client/lib/channel_management.dart)、[旧资料读取](../packages/adapters/lib/tv_transfer.dart)、[节目单](../packages/presentation/lib/src/guide.dart) 和 [频道回看](../packages/contracts/lib/src/station.dart)。手动选择导入旧库时合并有效的网络频道、收藏和隐藏状态、节目源与映射。旧节目时间由微秒转为毫秒，按本地日期展示。默认排除订阅地址，旧文件路径与认证头不迁移，新加入的列表和节目源默认暂停同步。当前导入上限为 1000 个列表、5 万频道、200 个节目源、40 万节目。待核对同名且无稳定标识的频道、组播和供应商模板兼容。尚未以真实旧库和播放器验收本批。

[完整备份](../packages/adapters/lib/tv_archive.dart) 已接 Neon v4 的 iptvLibrary。单次勾选后可随本地 JSON、gzip 或 HTTPS 手动 WebDAV 上传。播放和订阅地址可能含私人参数。普通 JSON 或 gzip 文件未加密，另可明确选择使用口令保护的 .plb。自动备份、仅数据、仅关注和局域网同步排除此分组。节目内容由用户手动刷新或重新导入本地 XMLTV。[频道映射](../packages/adapters/lib/tv_bindings.dart) 保留来源、原始频道标识和锁定状态，等待指定节目源时避免误配同名台。普通导入默认保留本机同标识列表。单独恢复网络电视时，完整分组可以二次确认替换自建列表，写入前事务内复核，保留内置列表、独立节目源、已有收藏和观看历史。旧版仅数据文件也能识别附加分组。旧 JSON 的搜索历史及多画面另行勾选，只补齐本机没有设置过的资料。重复导入保留主动清空状态。对应 #6、#48、PR #277。大文件、切后台、重复导入、失败回滚和遥控器操作待集中验收。

## 本机密钥与 WebDAV

[多画面布局](../packages/contracts/lib/src/wall_layout_backup.dart)只随手动备份单独选择，默认关闭。允许本地 JSON、gzip、口令保护文件和 HTTPS 手动上传，排除自动备份、仅关注和局域网传输。布局仅携带显示样式、分格弹幕、轮播来源、顺序、间隔和使用的标签名。排除原房间、出声位置、设备、地址和播放凭据。普通客户端和电视[分别确认](../apps/client/lib/backup_controls.dart)。本机已保存或主动清空的布局优先。缺失标签跳过，恢复后手动启动轮播。旧版含房间的记录在打开多画面时再次确认播放。跨版本往返、缺失标签与并发恢复待验。

Studio 804、1781、1783、1788、1790、1792、3110、3112、8787 关联 [服务器和目录](../apps/client/lib/cloud.dart)、[定时备份](../packages/adapters/lib/dav_backups.dart) 与 [设备加密](../apps/client/lib/device_cipher.dart)。新库使用分用途密文，读失败保留原数据，默认不迁移登录信息。旧库只读取未识别值和非空密文的数量，保留原库，可选导入 WebDAV 名称与地址。旧版密钥互通待处理。

可在本地或 HTTPS 云盘上选择[加密备份](../packages/adapters/lib/protected_backup.dart)。独立口令用于打开 .plb 文件，平台账号保留原有设备密文，不导出设备密钥与云盘密码。原设备逐平台[选择恢复](../apps/client/lib/backup_phrase.dart)并复核空槽，已有账号不替换。其他设备可预览应用资料，平台账号需重新登录。定时任务单独启用，计划密钥仅由原设备保存并绑定到所选服务器和目录，密钥不可用时停止上传。普通和加密文件按各自的归档历史清理。格式互通、错误口令、原设备权限变更、跨端、远端条件写入和失败回滚均待集中验收。

#50、#51、#71、#247、#277 的备份路径共用导入预览。自动备份默认关闭，仅在前台启动或恢复三秒后及每十五分钟检查，默认每天一次，切换服务器后需重新启用。保留策略默认七份，仅清理有本机上传记录且强 ETag 仍匹配的同目录同类自动备份。服务不返回强 ETag 时会保留更多副本。自动上传排除本地互动正文和播放列表。仅在专门开启保护时包含原设备封装的平台账号。所有端的密钥读写、目录权限、并发和取消、后台恢复、电视遥控器均待集中验证。

## 局域网设备同步

#8 与 Studio 336、1794、1796、1798、1800、1802。只有打开设备同步并显式开启接收后才监听选定的局域网 IPv4 地址，最长十分钟。配对码验证成功即更换，接收方确认后才导入。离开页面或进入后台会关闭服务。传输使用兼容原有客户端的 HTTP，请仅在可信网络使用。账号和 WebDAV 信息排除，互动记录须显式选择。旧电视专用整包单独确认，普通分项同步遇到不支持的接收端会停止。关注日期和观看时间分别随关注、历史传输。全选和取消常规项均保留互动记录的独立选择，默认关闭。主动拉取和被动接收均将本机选择带入最终预览，允许撤销。单次入站请求最多 150 秒（包括上传），发起端等待响应头 180 秒。确认期间收到断连通知或超时仅撤回本次弹窗，允许在剩余接收时间内重新配对。电视端可直接更换频道列表，节目单按列表和来源复核版本，其他窗口写入后重建索引。待集中验证双端超时、遥控器焦点与多窗口同名替换。

[计划迁移](../packages/adapters/lib/room_automation.dart) 读取旧库 meta 和 v4 文件中的轮播队列、每日与倒计时计划、开播插播，导入计划保持暂停。开播插播保留按名称匹配的标签规则，启用后跟随当前成员。每日和倒计时计划保存选择时的房间。替换导入开播规则会清除原规则的本机触发记录，合并保留原计划。同名标签、多设备同步冲突、旧版数量上限、二维码权限、UDP 广播和电视遥控器待验。

## 同房间重新开播

[弹幕会话](../packages/application/lib/src/conversation.dart)与[录制弹幕](../packages/application/lib/src/record_chat.dart)接收本次播放的场次信息。网易 CC、抖音、快手、SOOP、Kick、TwitCasting、SHOWROOM、CHZZK、BIGO 已接入。切换同场线路复用连接，重开清除上一场的画面、统计和消息去重状态，保留本地留言。平台未返回场次标识时只能核对已有字段。

对照 Neon 的 CC 直播、重播与五份播放响应，公开房号、内部房间、子频道、主播分别处理。Studio「直播间详情」第二个状态可对照 CC 直播、重播、未开播。#192、#198 和 PR #199 仍需新客户端核对真实礼物、跨场断线及录制。旧记录和离线示例均不作为实播结论。

## DLNA 投屏

Studio 1950 对应 [接收器和线路面板](../packages/presentation/lib/src/receivers.dart) 与 [设备发现和播放控制](../packages/adapters/lib/renderer.dart)。仅在用户打开投屏时短时发现接收器，控制端点限制为回包地址，投屏前展示设备信息并确认。拒绝本机回环和文件地址，媒体链接可能包含临时参数。接收器直接请求媒体，需请求头或特殊编解码器的线路有兼容风险。已编码播放、暂停、停止和状态查询。高亮只跟随请求对应的房间，切换后仍能管理原接收器。显式停止或查询得到停止、无媒体时取消高亮。[独立投屏选档](../packages/application/lib/src/cast_plan.dart)支持向来源请求画质和线路，不修改本机偏好。发送与替换前核对当前播放、场次和期限，切后台撤销待发送选择。新房未加载时保留原接收器控制。Studio 仅模拟设备交互，真实网络、设备忙、过期换线和实际出画待验。

2026-12-20 对照 Neon 的 controller、discovery、description、renderer、soap 测试源码及小米、乐播、Kodi 描述样例。搜索窗口 20 秒，按接收器标识更新列表，支持带冒号的相对控制路径与内嵌设备的名称回落。更换接收器时先提示并尝试暂停原设备。设置地址、播放与延迟重试分别核对界面和当前场次。地址设置后若播放未成功，保留手动控制。设备报告忙时仍由用户确认替换。未实际搜索、连接或投放。待核对组播发现、播放中切房、旧设备离线、空应答和接收端画面。

## 局域网播放遥控

[本地网络权限](../apps/client/lib/local_access.dart)与 [Android 回调](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/MainActivity.kt)按 #105、#117 复核。应用隐藏后忽略原操作的授权、发现和连接结果。短暂失焦可等待返回，拒绝后由用户选择是否去设置并重新发起。投屏、传送文字和壁纸、设备同步、扫码诊断和导出关注共用权限入口。系统对话框、后台恢复与设备互通待验。

2026-12-14 对照 Neon 的 application_remote、playback_remote_page、replay_remote 和 #105、#117、#126、#139、#243、#338。本批仅有源码与离线设计证据。

- [面板导航](../packages/presentation/lib/src/replay_navigation.dart)按当前路由登记。切换面板后前一页的按键失效。分集、房间、画质、线路、倍速和回放筛选可导航。删除记录、文件、登录、权限及本机采集确认不注册为遥控面板。
- [回放控制](../packages/presentation/lib/src/remote.dart)使用当前播放时钟。上下一集不循环，独立于直播换台。支持前后十秒和拖动定位。电视焦点从回放底栏返回时先回到画面。分集上下移动一个条目，遥控面板左右移动五个条目。
- [共享方向盘](../native/astra_ui/lib/src/remote_pad.dart)同时用于应用遥控和 Studio Flutter 示例。[网页](../apps/client/assets/remote.html)与应用按接收端公布的命令更新按键。进度拖动在本地预览，抬起提交，切换页面后取消。待复核长列表、慢网、拖动中切集、系统输入框返回、双端断线和旧版兼容。

#105、#126、#138、#139 与 Studio 354、1808、1811、1814、1817、2580、2592。[手机遥控](../apps/client/lib/handset.dart)和[浏览器遥控](../apps/client/assets/remote.html)共用[接收端](../packages/adapters/lib/media_remote.dart)。用户手动开启后只控制可见的应用内容，二维码仅含地址，六位码成功配对后轮换。遥控仅在可信局域网使用，HTTP 无传输加密。搜索词只写入当前接收页明确支持且已聚焦的输入框。应用隐藏后撤销连接。电视设置首行按上留在内容栏，左键回到对应分组。[镜像接收](../apps/client/lib/mirror_session.dart)在本机同意后只接收一路视频。浏览器可保存 PNG 和无声录像，最多留两份下载链接。应用使用[镜像文件服务](../apps/client/lib/mirror_files.dart)保存截图或把无声 MP4 写入[录制中心](../packages/adapters/lib/mirror_clip.dart)。断开后仅恢复本次接收暂停的原房间，后台断开会延后到可见时。换房、手动控制和休眠优先。待验浏览器下载、Android 与 iOS 编码、桌面纹理和 FFmpeg、权限撤销、方向变化、文件播放与前后台切换。

## 虎牙房间录像和长回放

2026-12-15 对照 Neon 9e67030e1 的 huya_site.dart、huya_archive_controller.dart 和 fixtures/huya 下的 S06-replay、S15-vod、archive 目录。阅读 [#148](https://github.com/wzgrx/PureLive/issues/148)、[#160](https://github.com/wzgrx/PureLive/issues/160)、[#163](https://github.com/wzgrx/PureLive/issues/163) 的公开回复。本批仅做源码对照和 Studio 离线交付。

- [房间录像](../packages/providers/lib/huya_replay.dart)保留原房间的关注与分享目标。公开录像页和官方房间 REPLAY 共用画质解析。地址中的 yuanhua 优先于外层 4000，同档优先 HLS，独立检查 MP4。只有确认视频编号时才能共用续播进度。无有效播放地址、需要权限或状态未知时不伪造直播。
- [主播入口](../packages/providers/lib/replay_collections.dart)接受房号、主页和显式 UID。状态刷新不会额外读取录像清晰度。录像期间单间和多画面不接收直播聊天，录制不采集回放。
- [进度](../packages/application/lib/src/replay_progress.dart)在现有轮询中区分暂停定位和播放时钟。切换解码器只继承同次观看的最新意图，失败的分片定位不写进度。同一录像切线保留暂停。Android 结合已渲染帧数判断异常，息屏和无输出不累计停滞。
- 集中验收仍需检查房号转 UID、多页列表、直播与录像切换、跨断点连续拖动、暂停后调速和换画质、代理下原线路回退、电视软解、手机画面与小窗。历史回复里的平台和设备结果不计入当前客户端。

## CHZZK 和 SOOP 回放

2026-12-15 复核 [#208](https://github.com/wzgrx/PureLive/issues/208)、[#196](https://github.com/wzgrx/PureLive/issues/196) 关闭回复及 #199、#299、#303 的合并说明，并对照 Neon 9e67030e1 的 live_vod、part_archive_controller.dart 和历史补丁 d9e27f37f、c43b25e84。以下为编码与静态审查记录。

- [CHZZK](../packages/providers/lib/chzzk_replay.dart)只解析已确认公开的回放。先读可用的回看 HLS，已处理录像按高度关联完整 MP4 和[分片时间轴](../packages/providers/lib/naver_timeline.dart)。时间不连续、模板无法核对或分片超出上限时不丢弃独立可用的完整文件。无完整文件的清晰度标明限应用内，禁止将单个分片交给投屏、录制、副屏或外部播放器。
- [共用索引](../packages/adapters/lib/archive_window.dart)只为当前档位创建本机入口，虎牙与 CHZZK 都在后台生成清单。分片时长由累计刻度计算，按目标字节位置返回剩余清单。首次连接失败时至多重新获取一次其他画质。主动换质失败优先恢复原档，暂停准备阶段静音。
- [SOOP](../packages/providers/lib/replay.dart)保留平台分段顺序、各段时长和原画标识。换质重新核对录像、作者和分段。手动选择失效不跳到另一段，只有自动恢复的历史分段失效时才回到第一段。
- 待集中验收包括无整文件的分片、同一高度组合、登录及地域限制、过期地址、长录像跨段定位、前后台切换、静音后音量恢复、电视焦点、Apple 与桌面小窗以及接收设备。旧客户端的运行结果和本次 Studio 映射均不替代实播。

## 斗鱼回放目录与同场选择

[#109](https://github.com/wzgrx/PureLive/issues/109)、[#162](https://github.com/wzgrx/PureLive/issues/162)、[#243](https://github.com/wzgrx/PureLive/issues/243)、[#338](https://github.com/wzgrx/PureLive/issues/338) 与 [#117](https://github.com/wzgrx/PureLive/pull/117)。对照 Neon 9e67030e1 的 douyu/api.dart、douyu_archive_controller.dart、replay_douyu_catalog.dart 与 fixtures/douyu/S05-live/body.json。房主数字号 owner_uid 与视频作者 up_id 属于不同字段。[作者目录](../packages/providers/lib/douyu_directory.dart)使用视频标识，[翻页](../packages/application/lib/src/archive_catalog.dart)复用已确认作者。按日期、关键字与排序方向复用结果，追加页只排序新记录。同一时间的录像保持平台顺序。

[分集与档位](../packages/providers/lib/douyu_recordings.dart)只在当前录像唯一匹配的场次内切集。手机与电视显示平台未开放画质的原因。读取分集时再次点击或返回取消，过期请求不弹窗。[回放弹幕](../packages/application/lib/src/cursor_comments.dart)按时间稳定合并，避免窗口边界截断。安卓房间跳转、电视焦点、密集弹幕、权限切换与长列表滚动仍待集中运行验收。Studio 示例使用本地数据。

## 回放分集与遥控

- [#162](https://github.com/wzgrx/PureLive/issues/162)、[#243](https://github.com/wzgrx/PureLive/issues/243)。[回放目录](../packages/presentation/lib/src/archives.dart)把加载下一页与恢复自动查找分开，筛选、排序不解除暂停。斗鱼搜索与投稿按原始页和总数继续。电视按本地日历分步选日期，手动追加后优先回到新增匹配项。
- [#311](https://github.com/wzgrx/PureLive/issues/311)、[#338](https://github.com/wzgrx/PureLive/issues/338)、[#159](https://github.com/wzgrx/PureLive/issues/159)。[进度栏](../packages/presentation/lib/src/timeline.dart)按十秒提供无障碍操作，跨控件多指取消。遥控器每四次重复按键提升一档，最多每次一分钟。松开或确认提交，返回撤销。Studio 电视播放器使用独立预览时间。
- [#163](https://github.com/wzgrx/PureLive/issues/163)、[#196](https://github.com/wzgrx/PureLive/issues/196)。[进度恢复](../packages/application/lib/src/replay_progress.dart)把本次目标与上次确认位置分开。换线路先核对本集、文件及边界，换画质按整集时钟换算。暂停不消耗播放超时。仍需实测拖动中断、片尾回调、同集换线、连续空页、长列表焦点和电视遥控。

[回放进度](../packages/application/lib/src/replay_marks.dart)按 SOOP 文件序号或哔哩哔哩内容编号关联目录与选集，手选分段优先。[目录](../packages/application/lib/src/archive_catalog.dart)在连续三页没有新记录时保留游标，其他合集继续，手动操作可从原位置接着查找。[本地旧库](../packages/adapters/lib/video_transfer.dart)可单独勾选合并五个平台的回放位置，保留本机进度，默认关闭。Studio 使用示例进度。真实分段、旧库迁移、清空与并发写入、电视选集回焦仍待集中验证。

2026-12-14 按 9e67030e1 的 replay_catalog_page、replay_query 和 live_vod 目录复核 #160、#161、#162、#196、#208、#243、#338。以下改动完成源码接入，运行结果待集中核对。

- [目录状态](../packages/application/lib/src/archive_catalog.dart)分离本地筛选和平台分页。按本地日历包含首尾两天，多词同时匹配标题或主播。首屏过短、接近末尾或筛选不足 30 项时每秒补一页。暂停、失去前台或打开弹窗时停止自动补页。切主播或合集时丢弃迟到结果。
- [B 站合集](../packages/providers/lib/replay_collections.dart)按更新时间排列，已有合集选择仅在当前账号会话记忆。全部合集逐页轮转，单个合集连续三页无新增则暂停该合集，其他合集继续。轮转结束后可手动继续暂停的合集。直接指定合集时单独打开。超过 20 页的合集目录提示改用具体链接。
- [斗鱼](../packages/providers/lib/douyu_directory.dart)区分推荐、主播回放和投稿。平台搜索须主动提交，列表过滤只在本地执行。新增 html 依赖用于读取公开卡片，锁文件在集中阶段更新。[本机记录](../packages/adapters/lib/history_store.dart)纳入只剩进度的条目。清理前在写事务内重新核对记录摘要，不清理独立观看事件、直播历史、收藏或其他平台。
- [Studio](../design/studio/previews/archives-preview.js)按本地示例演示合集、斗鱼来源、筛选和后续页。待核对各站有效数据与末页、窄屏和电视焦点、同一视频跨合集、切账号后恢复、清理并发、分段和续播。

#109、#162、#163、#196、#242、#243、#284、#311、#338。Studio 618、642、1691、1699、2821、2825、2829、2916、8672。[回放解析](../packages/providers/lib/replay.dart) 包含斗鱼同场、B 站分 P 与文件段、SOOP 公开回放文件。回放按本地日期分组，关注资料可直接打开。

[进度](../packages/application/lib/src/replay_progress.dart)由单房间播放器保管。锁定、控制条收起和小窗沿用当前时钟。只保留最近一次待执行的定位请求，跨分集及换线后忽略旧回调。[左右键](../packages/application/lib/src/replay_scrub.dart)每四步依次从 10 秒加到 20、30、60 秒，换方向从 10 秒开始，松开或确认定位，返回取消。画面横滑一屏最多两分钟。B 站有真实时间索引时显示缩略图，其他来源显示目标时间和偏移量。[分集](../packages/presentation/lib/src/episodes.dart)按原顺序打开并定位当前项，上键选集、下键进入控制区。收到片尾事件时复查近期回拖和用户意图，切集前再核对前台、房间、暂停与选集状态。

#163 的[分片索引](../packages/adapters/lib/archive_window.dart)用于含时间戳断点的虎牙已结束 HLS 以及至少三段的完整连续 TS 清单，按整场时长定位，最多向前保留一段同时间轴的分片。应用内存保存原分片地址，播放器仅获取本机入口。清单超时、来源不匹配、子清单、加密、字节范围等情况保留原线路。此轮只完成编码与映射。集中验收须复核暂停状态跨小时定位、代理、倍速、切画质与原线路回退，观察音画解码实际前进，同时复核极米电视焦点、手势撤销、片尾冲突和预览图偏移。

## 弹幕连接、统计与会话内醒目留言

- [#326](https://github.com/wzgrx/PureLive/issues/326) 对照 Neon 9e67030e1 的 shared/danmaku/managed_connection.dart 和 connection_settings.dart。[连接计划](../packages/application/lib/src/chat_connection.dart)合并同一时刻到期的动作，按计划对象和当前会话确认取消。自定义重试在实际派发时计数，倒计时只执行一次，跳过本次周期或每日计划仍保留下一次。受限后暂停，手动恢复成功后再排程。默认保留内建断线恢复。
- [诊断](../packages/presentation/lib/src/connection_controls.dart)按应用实例和连接编号展示。房间内只展示对应连接。最近连接活动指已解码事件，最新消息排除握手、人数、公告、撤回、历史补发和本地消息。计数仅反映本机。全局、单房间、电视和多画面需要集中验证重连、时区变更、系统休眠和操作焦点。
- [#210](https://github.com/wzgrx/PureLive/issues/210) 的[斗鱼分包](../packages/providers/lib/douyu_chat.dart)按订阅保留未完成记录，仍通过 frame_lane.dart 依序派发。历史醒目留言保留卡片和列表，单独排除实时计数与飞行。列表前的队列溢出与上屏前的批次限流分别登记。两者都不证明网络丢包，等待同时间同房间实播对照。
- [#355](https://github.com/wzgrx/PureLive/issues/355) 的[飞行层](../packages/presentation/lib/src/flight.dart)按行计算实际尾部，绘制和触摸使用一致间距。未进行新构建、渲染、性能或设备验收。


#16、#23、#145、#294、#326、#332、#338、#341、#346、#350 关联 Studio 1432、1446、1488、2023、2037、2041、2934、2938。按房间展示[统计与连接面板](../packages/presentation/lib/src/insights.dart)。区分已去重接收、屏蔽和进入列表的消息数量，后者不代表用户实际看到或画面飞行条数。定时统计只覆盖设置后的当前房间。跨午夜段使用本地日历，缓冲队列保留收到时刻以及当时的统计窗口。[留言汇总](../packages/application/lib/src/highlight_report.dart) 与[筛选摘要](../packages/presentation/lib/src/highlight_summary.dart) 对照 #341 支持分类、六档人民币、未读、状态和发送者前五名。按平台提供的独立价格字段汇总，不解析用户正文。未明确币种的符号单列，不换汇。#16 和 #341 的会员卡片使用平台截止时间。没有该字段时根据本地展示规则限时，价格估计只影响时长。无期限的普通留言默认展示一分钟，到期仍可从本次观看历史查看。斗鱼两种留言按平台编号去重，虎牙接收面板记录。缺失面板的补查、长时网络切换、繁忙房间倒计时精度、跨平台固定弹幕和电视焦点仍待复核。

## 海外频道的访客弹幕

[来源注册](../packages/providers/lib/registry.dart) 接入 [Kick、SHOWROOM、TwitCasting、Picarto、CHZZK](../packages/providers/lib/visitor_channels.dart)。收发分离，只使用公开的访客读取路径，连接参数不写进历史或日志。Kicks、Kudos 和奶酪分别汇总，排除在人民币总额之外。仍需复核上下线、撤回、近期消息去重、特殊消息的时间与平台表情。

## 弹幕来源接入进度

[注册入口](../packages/providers/lib/registry.dart) 集中声明各来源的播放器与聊天服务。按基线的 35 个来源统计，31 个具备聊天读取路径。映客、微博、LiveMe 和 IPTV 沿用基线没有聊天工厂的状态。回放及用户自有直链另列。逐来源限制见 [sources.csv](sources.csv)。

京东直播、TikTok 从隔离访客页增量读取页面展示的公屏文字及明确标注的观看数，尚未与原版消息协议等价。分类链接不代表直播列表已就绪。小红书同一场次的连续小消息批次按序合并传递并单独处理人数。识别到聊天区时显示等待，取得有效消息才报连接成功。页面结构、用户昵称与消息分段、平台 WebView 兼容和后台续接待集中核验。各来源的礼物、徽章、热度、人数与特殊消息覆盖程度不同。代码注册数量不代表可用率。

新增解码器及依赖锁定、平台会话、重连、窗口流取消、密集房间性能和真机验收均留待功能实现完毕后统一进行。

## 登录资料与平台账号

设置中的「平台账号」提供哔哩哔哩、斗鱼、虎牙、抖音、快手、Twitch、YY、SOOP 和小红书。哔哩哔哩扫码、切换和移除、斗鱼续期、独立网页登录与手动保存均已写入。哔哩哔哩、抖音和 SOOP 在保存时核对。小红书提供手动核对入口，平台响应仍待确认。其余平台显示本机保存。账号资料通过既有本机密钥分站点封装，登录资料与导入的普通偏好隔离。切换后请重新打开房间，避免打断已有录制。

[账号读写与网络范围](../packages/adapters/lib/accounts.dart) · [页面](../apps/client/lib/account_pages.dart) · [网页登录](../apps/client/lib/official_login.dart)

Android 依赖支持多配置和数据清除的 WebView，Apple 使用独立非持久 WebKit，Windows 需要 WebView2，Linux 构建时如有 webkit2gtk-4.1 和 GLib 2.66 以上则附带独立登录窗口。WebKitGTK 2.40 起另附 [astra-guest](../apps/client/linux/runner/public_pages.cc)，临时访客进程仅处理固定的公开页面类型，关闭输入或长时间无请求时退出，最多同时启动 6 个。缺失组件时提示能力限制，TikTok 可读服务器返回的公开链接。浏览器兼容性、会话验证、续期、并发切换和旧客户端迁移均待集中验收。手动录入始终可用。小红书公开目录和网页弹幕保持独立访客状态。

## 网易 CC 和连击投递

- #73、#198、#235。按 Neon 的 fixtures/cc/S02、S03、S04 共九份响应及请求记录对照热门、分区和搜索分页。[CC 订阅](../packages/providers/lib/cc_chat.dart)按订阅独立处理入房及消息，解压与解析在同一个工作线程内。当前主播收到的礼物可用[连接内资料](../packages/providers/lib/cc_gifts.dart)补充缺失名称及图标。两份独立投递需给出相同结果，资料冲突停止复用。仍缺完整目录、实际送礼和撤回证据。
- #192、#198。[投递去重](../packages/application/lib/src/chat_receipts.dart)按订阅分别维护，累计数增长可沿用投递编号，迟到的小计数不能覆盖新值。连击超出 15 秒后收到新投递重新分组。[录制 XML](../packages/adapters/lib/record_messages.dart)对同组只结算增量。Studio 的礼物横幅和连击详情可演示重复、迟到、新组。尚未执行新版编译、联网和录制验证。

## 弹幕队列与牌面

#346 关闭未合入。按 9e67030e1 的实际策略，[滚动轨道](../packages/application/lib/src/lanes.dart)优先空行，再按剩余空间分配，同等条件由上向下。#355 的固定留言遮住部分滚动行时，这些行保留队尾及移动时钟，仅剩余可见行允许新消息入场。固定留言消失后只显示仍在画面内的消息。相关[画面调度](../packages/presentation/lib/src/flight.dart)保持 40 逻辑像素间距，固定与滚动共用每帧 4 条的入场上限。主播放器礼物优先避开控制栏。大字号和图片离场后按留存消息调整行高。K90 卡顿重连、长按和不同刷新率的画面仍待复验。

[帧解码](../packages/providers/lib/frame_lane.dart) 按连接独立，斗鱼和虎牙大帧、哔哩哔哩压缩帧与抖音消息在独立 isolate 处理。一次只接收一项工作，等待解码时暂停上游订阅。单次输入上限 4 MiB，站点内部可以更严。异常或取消时关闭旧队列，抖音回执由原连接交付。列表每批最多接收 96 条再让出事件循环。关闭后丢弃旧结果，保留应用层的连接代次检查。

[牌面](../packages/presentation/lib/src/room.dart) 区分用户与勋章等级，B 站优先同一块牌的原始起止色和边框，虎牙缺失配色时使用等级色带。#210 的斗鱼对照需要分别核对官网历史补载、实时消息、过滤统计和可见行数，零值消息号不合并。未获得新版本同房实时对照，峰值内存、延迟和切房均待集中验收。

## 多画面和桌面联动

- [#270](https://github.com/wzgrx/PureLive/issues/270) 的关单后回复涉及[选台](../packages/presentation/lib/src/wall_directory.dart)、[两种显示模式的文字](../native/astra_ui/lib/src/wall_plan.dart)和电视焦点。Studio 多画面选台和电视格子提供离线示例。电视首页在上一页退场期间只保留仍处于焦点的一次打开请求，未复现原盒子的持续故障。
- [后台播放](../packages/presentation/lib/src/wall_lifecycle.dart)和[音量](../packages/application/lib/src/mixer.dart)按会话和出声格处理。系统停止、手动暂停、用户停录分别验收。#340 的 Android 17 四画面停录仍缺实际崩溃栈。

对照 Neon 的 multiview_controller_persistence、playback、layout 和 media，补回会话内的 smallCellsLowQuality。该选项独立于 settings.csv 中的 358 个键。[主次分栏](../packages/presentation/lib/src/wall_editor.dart)默认关闭省流。第一个格子显示主画面，其他格子可[临时选择较低的可识别画质](../packages/application/lib/src/wall_quality.dart)。换主画面时恢复正常选档，保留手动选择。音量和焦点独立。[弹幕开关](../packages/presentation/lib/src/wall_restore.dart)按格保留，与弹幕范围和总开关分别存放，电视遥控器切换后也会保存。未识别的档位、付费限制、轮播、回放、直连和网络电视不参与主动降档。不同平台的实际返回、切换首帧和遥控器焦点待验。

#352 的[分格设置](../packages/presentation/lib/src/wall_rotation.dart)支持关注标签、关注、轮播列表、历史记录、指定平台的热门和网络电视。按可用格数分配来源与顺序，故障换台可跟随单间或独立启用并排除指定格子。设置保存在本机，电视规则单独保存，重新进入时需手动启动。[整组分配](../packages/application/lib/src/wall_turn.dart)只在有效轮次提交，优先保留各格的声音和弹幕设置。参与轮播的格子可以交换，隐藏或暂停的格子保留原位。网络电视使用本地频道表，只有目录能力的来源只采用本轮明确在播的结果。Studio 的画面设置提供单次模拟，桌面更多布局包括四角和中央副画面。

#340 需要复现 Android 17 主辅 1+3 在录制过程中按结束的场景。[录制按钮](../packages/presentation/lib/src/record.dart)绑定任务与当次实际操作，[多路解码](../packages/application/lib/src/mixer.dart)在旧输出释放期间保留占用名额，超时不再强行创建新输出。仅完成源码调整，之前的模拟器缩格退出未覆盖录制结束。

[多画面](../packages/presentation/lib/src/wall.dart) 和 [共用面板](../native/astra_ui/lib/src/multiview.dart) 在手机、平板、电视及桌面共用选台状态。搜索区在键盘改变高度时保留编辑节点。电视初始左右双格，可另选上下双格、四宫格、纵向四格、主次分栏及叠加。开启某格弹幕后，订阅跟随可见房间。沉浸模式操作结束后 3 秒收起，普通全屏按四角位置和 5 秒自动隐藏偏好执行。

[桌面联动](../apps/client/lib/projection.dart) 通过同一可执行文件的独立窗口显示当前选中格，声音保留在主窗口。首选扩展屏在握手后记住。单击开关，右键或长按更换。退出多画面时关闭副屏。只传当前媒体和有限播放请求头，附带会话的特殊线路、代理和音频模式存在适用限制。副屏额外占用一路网络和解码资源。跨屏缩放、拔屏、系统窗口策略与 macOS 沙盒均待验。

[Windows 输出](../apps/client/windows/video/video_output_manager.cc) 针对 #237 管理每一代纹理。由 [CMake](../apps/client/windows/video/astra_video.cmake) 在构建目录接入锁定的 media_kit_video 2.0.1 插件，依赖缓存保持只读。使用同一工作线程串行管理 mpv 与 ANGLE，按输出实际尺寸创建独立描述符，等待 Flutter 注销回调释放注册对象。软件缓冲在引擎读取期间保持有效。仍需编译并对硬解、软解、频繁切换分辨率、窗口销毁、双显示器长时间运行分别验收。

## 版本检查、历史与下载

对照 Neon 9e67030e1 的 update_feed.dart 与版本页、#70、#132、#169 及 PR #77、#81、#83、#139、#174 相关改动。2026-12-14 查阅 GitHub master 上两个更新文件，正式版本为 5.8.0，构建号 5152。以下仅为本批源码进度。

- [发布解析](../packages/adapters/lib/releases.dart)核对来源、标签、版本、构建号、架构和文件摘要。离线回退只显示本次运行上次检查的版本。当前更新与历史文件分开，缺少校验资料的归档文件只显示原发布来源。暂停后等前一任务关完文件再续传，整包校验后再移动。
- [历史与下载](../packages/presentation/lib/src/versions.dart)支持搜索、折叠屏分栏、宽屏详情和电视紧凑列表。历史文件仅导出或显示，不作为当前版本安装入口。[版本说明](../packages/presentation/lib/src/release_notes.dart)处理列表、代码、标题与表格。[电视操作](../packages/presentation/lib/src/release_files.dart)把初始焦点交给实际按钮。Windows 启动安装器后核对新增录制和退出结果。
- 尚需集中验证真实 GitHub 下载、过期结果、目录权限、中断重进、跨设备焦点、Windows 关闭与安装、Apple 分享导出。本次验收单独记录。

## Windows 启动和安装

[桌面宿主](../apps/client/windows/runner/flutter_window.cpp) 区分启动帧、实际首页和关注刷新，只对可见的有效窗口安排有限重绘。播放快捷键限定前台播放路由，输入和离开时恢复视图输入上下文。Windows 10 和 11 的首启、托盘还原、中文输入法及键盘快捷键待验。

[安装器](../apps/client/windows/packaging/astra.iss) 用独立的 Astra 标识和目录，更新相同目标的桌面快捷方式时保留原链接。安装与卸载前请客户端正常退出。[退出协调](../apps/client/windows/runner/install_session.cpp) 在当前 Windows 会话内按可执行文件身份匹配，不跨其他安装副本。录制仍由主窗口确认，客户端未退出则 30 秒后中止安装操作。未执行打包、安装或卸载。

## 背景与同网输入

[背景设置](../packages/presentation/lib/src/backdrops.dart) 对照 Studio 的电视背景、图库、预览和显示参数。图库列表、缩略图与原图分别报错，使用本地静帧或静音循环视频。侧栏覆盖安全区，主页保留不透明底色。[本地接收页](../apps/client/lib/local_inbox.dart) 向同一局域网内的浏览器提供限时单次提交，手机交给接收端的文字和图片均须预览确认。应用隐藏、接收完成、切换接口或离开时清理旧端口。接口可达性、Android 电视遥控器和实际多网卡环境待验。

## 桌面音视频

[mpv 输出](../packages/media/lib/astra_media.dart) 区分嵌入式纹理与独立窗口，独立窗口按输出类型、尺寸和播放进度识别首帧。Linux 音频保留默认探测，GTK 负责标题栏。外部 mpv 或 VLC 通过临时进程管道接收播放列表，由用户明确选择。#267、#283、#337 分别需要系统音频、KDE Wayland 及原生窗口的验收。

## 图标与 Studio 客户端映射

主图标 B 使用 [品牌母版](../design/studio/brand.svg)，启动图、平台图标和托盘由 [平台导出脚本](../design/studio/build_icons.mjs) 管理。功能图标 A 的 [88 份 SVG](../design/studio/icons) 包含 42 组双态图标和 4 个空状态。房间菜单、本地互动、截图、投屏、直播回退、仅音频、恢复视频、参数调节、列表视图和屏幕共享十组按顺序追加。上一集、下一集、快进和分集列表追加四组，字幕与视频评论再追加两组，继续追加返回直播、换台轮播、画面识别、方向和多屏联动五组。新增字体编码 U+E155 至 U+E15E，原有 85 个编码和轮廓坐标保持稳定。[透明导出版](../design/studio/cutouts)将 12 个激活态的白色减去区域转换为透明路径。Studio 默认导出透明版，也可以导出可编辑描边母版。共享屏幕使用上箭头，推送播放使用播放三角。普通参数使用双滑杆，弹幕设置延续电视轮廓。弹幕设置、刷新、历史、画质和线路的激活状态可通过形状区分。多画面、录制中心与搜索叠加第二层底色。[生成脚本](../design/studio/media_icons.py) 同步 Flutter 字体、入口常量和 Studio 预览。35 个站标沿用原图，[共享容器](../native/astra_ui/lib/src/visual_elements.dart) 处理边距、圆角和深浅色边线。点击 Studio 左上角标识可查看并导出资源。播放器、回放和小窗设置使用对应激活态。窄屏选择画质或线路时保留图标反馈，文字按钮通过描边显示当前选择。

[代码映射](../design/studio/client-links.json) 覆盖 1,104 个设计标识和 8,893 张设计图。2026-12-20 的静态核对包含 533 份源码文件、6,585 条关联，按标签、文件与行号去重为 6,577 处。此为 Studio 源文件统计，离线单页待阶段交付时刷新。8 组共 16 条跨页面共用同一位置，其中 4 组的定位文本也相同。映射只说明实现位置。当前客户端仍需统一编译和运行验收。重点复验窄屏播放器、桌面托盘 DPI、折叠屏、电视焦点、壁纸暂停恢复、截图叠加和手机快捷方式的冷启动。

## 客户端语言与设置检索

[语言选择](../native/astra_ui/lib/src/words.dart)接受语言名称、旧标识及地区代码。简体中文保留原文，另有 [14 份本地词表](../native/astra_ui/assets/languages/)，每份 3,359 个键。WebDAV 增加替换连接与重新启用说明。备份预览补充保留提醒范围和移除数量。电视视频评论、回复、收藏夹和查看全文使用本地词表，作者和正文保留原文。搜索页补齐多站状态、确认清空、电视操作和扫码提示，真实窄屏与长译文待验。多画面补齐声音归属、翻译选格和静音确认。新增 21 项翻译服务状态和恢复操作。新增 21 项翻译用量、预算限制和录播重试提示，金额输入支持小数点和小数逗号。恢复范围、替换确认、互动、搜索记录和冲突提示补充 41 项。补充多画面恢复、显示模式、断屏处理、同步预览、移动网络和视频输出提示。歌单匹配、缓存与电视导入补充 24 项。分集、画质限制、独立音轨和播放地址新增 38 项。旧录制进度、文件选择和导入结果补齐 20 项。录制分段、文件上限和并发数量补充 6 项。搜索与视频排序、筛选和重试补充 22 项。包含备份恢复、媒体协议、音频焦点、分享文件、取消与过期、链接操作、节目源导入、新消息计数、计时与录制保护、插播目标、播放输出、电视空关注导航、醒目留言筛选、播放异常、分享网页与主播识别、直播间加载、电视弹幕与播放工具、原画候选与转码说明、弹幕服务端关停、电视原生输入、目录加载、地址导入、弹幕授权、直播目录、频道与场次提示、账号读取、人数说明、分享选台、试线比较、刷新计划、旧库迁移和回放选集提示。新增 5 项网易 CC 弹幕连接提示。补充目录、访客、主播、直播状态和线路提示 22 项。新增热门视频、分类重试及频道重播提示 17 项。新增频道筛选、节目源和同步提示 16 项。补齐访客页、Linux 窗口及公屏状态等 22 项。新增从弹幕保存常用语及数量上限提示。补充换台等待条件。新增录制保存、旧文件导入和选段提示 23 项。新增网络电视列表、节目单和频道回看提示 58 项。增加自动查找、起止日期、回放定位和手势提示 5 项。增加观众活动、试用线路与播放采样等 21 项。多画面标题、选台排序与后台提示增加 26 项。增加直播、公开目录和聊天提示 11 项。已补录制冲突与处理中提示 3 项。增加本地弹幕和电视菜单提示 23 项。增加公开目录、场次与分享提示 17 项。增加京东直播、回放筛选与排序 23 项。增加 CC 状态和礼物限流提示 8 项。增加音轨、录制与分区提示 7 项。增加观看条件、访客弹幕与频道状态提示 8 项。增加访客、直播状态、分区与解码输出提示 18 项。增加分区、加载及 LiveMe 提示 12 项。增加频道、分区和语言切换提示 10 项。增加节目范围、画质及观看条件 12 项。增加状态、分档和检索提示 10 项。新增直播范围、检索与回放提示 10 项。房间公告、画质与公开播放提示增加 13 项。新增音频直播和场次提示 7 项。YY、LOOK 和 LiveMe 的线路和场次提示增加 10 项。BIGO 场次、播放能力与画质提示增加 13 项。Windows 视频输出初始化失败提示增加 1 项。小红书账号保存、检查和过期提示增加 9 项。斗鱼画质权限、取消选集和搜索提示增加 3 项。回放档位、恢复状态和分片读取提示增加 4 项。虎牙作者输入提示增加 1 项。恢复预览和写入后刷新提示增加 4 项。版本检查、历史文件与下载新增 26 项。弹幕连接、计划和计数增加 28 项，网络电视来源管理增加 20 项，斗鱼线路刷新增加 3 项。系统文案、录制目录和多画面录制增加 84 项。分集、连播和边界提示新增 8 项。云历史、同步选择和进度显示新增 22 项。剧集资料、续播与关注操作增加 17 项。电视媒体搜索、歌手动态与合集增加 27 项。音乐收藏夹、推荐、专辑与队列新增 39 项。搜索状态、范围和取消操作补充 12 项。字幕、回放弹幕和加载状态补充 20 项。遥控方向、主播及连接操作新增 12 项。回放目录、合集和本机记录新增 35 项。后台断流与等待新增 2 项。播放信息和送礼接收人新增 2 项。多画面备份、恢复、分栏省流与分格弹幕新增 14 项。回放手势、定位、分集和读屏增加 17 项。此前新增 60 个键，设置主列表和电视端已选语言数、历史条数接入动态说明。镜像授权、接收工具、录制计时与退出确认共新增 42 项。直播回退补齐 19 项，覆盖时间、容量、暂停流量、定位过期和恢复。设备名与时长单独插入，长译文在放不下时使用带提示的图标。目录里 298 项的标题和 75 条分组路径均有对应文本。设置结果按当前控件可用性过滤，语言切换不会替用户更改设置。动态参数按名称插入，用户输入、弹幕、直播标题和日志保持原文。

[Studio](../design/STUDIO.md) 预览模式按设备暂存语言选择，设置与检索共用客户端词表。覆盖数字为源码映射，尚有说明文、运行时错误和平台菜单需要逐项对照。长译文换行、窗口缩放、电视焦点和各语种读屏留待集中验收。#185 保留原决定，#262 和 #291 的平台内容语言单独处理。

## 移动系统文案和多画面录制

- [系统文案](../packages/presentation/lib/src/system_labels.dart)在客户端词表生效后分发。最近观看标题、原始路径与主播名不作翻译键。Android 与 iOS 快捷项随文字和最近观看变更。Android 仅为前台尚未启动时的开播提醒缓存三条固定文案。通知服务沿用原始操作、播放时钟与计时，不为刷新文字启动服务。
- [录制目录](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/RecordingFolders.kt)允许卸载说明多行显示。共享目录与应用专属目录保留不同范围和退出选项。系统语言变化后，已关闭的提醒不重发，已打开的目录选择器再次打开时更新。
- [#85](https://github.com/wzgrx/PureLive/issues/85) 和 [#227](https://github.com/wzgrx/PureLive/issues/227) 的录制对象是选中的房间。普通工具栏在 152 逻辑像素起为录制留位，全屏下放在选台之后。电视按格进入确认。[保存选项](../packages/presentation/lib/src/record.dart)核对原任务及其画质和弹幕参数，不重建已删除任务。Studio 通过房间标识模拟切格、换位、长按、右键、取消与下次录制选项。
- 以上为源码与设计关联。Android 冷启动、系统通知权限、应用语言切换、iOS 桌面快捷项、横屏多画面、电视遥控、原生目录选择器、辅助字号与真实录制均待集中验收。Studio 不操作系统录制、剪贴板和存储权限。

## 电视搜索、歌手动态和作者合集

对照 Neon 9e67030e1 的 tv/music/music_panes.dart、tv/video/video_panes.dart 和 live_vod 的 ugc_api.dart、music_api.dart。以下为源码审查与离线设计记录。

- [搜索页](../packages/presentation/lib/src/tv_media.dart)分开保存音乐和视频的最近搜索。热搜通过公开请求获取，输入中的词不自动提交。编辑后取消保留原查询，返回搜索首页恢复选词。网络失败仍可选历史记录。搜索结果优先使用平台总页数，再看总条数，最后才按每页数量推断。
- [歌手动态](../packages/application/lib/src/media_browser.dart)读取本机关注，按最近关注顺序每批八位，每位取最新一页。分两路读取，按发布时间合并。单独重试时保留列表和分页位置。账号动态独立显示。
- [作者作品](../packages/providers/lib/on_demand.dart)和[回放](../packages/providers/lib/replay_collections.dart)共用目录解析。按作者、类型、编号区分系列与合集，只有回放页面过滤标题。
- Studio 57、63、64、66、206、207、219、225 使用离线演示。后续集中验证电视方向键和长按返回、不同字阶、账号切换、末页 20 条、部分歌手请求失败及同编号合集与系列。待编译和运行。

## 电视剧集与作者页

对照 Neon 9e67030e1 的 tv/video/video_pages.dart 和 live_vod 的 parse.dart，更新 Studio 203、204、206、207、212、219。离线演示使用示例资料和本地关注状态。

- [剧集与作者资料](../packages/presentation/lib/src/tv_profiles.dart)区分本机关注歌手与账号关注。视频作者使用独立资料请求，读取失败仍可浏览已返回的投稿。剧集支持评分、简介、切季、追番和取消。关注状态未知时先选操作，确认前后核对账号。
- [电视选集](../packages/presentation/lib/src/tv_shelf.dart)按可用空间和字阶调整列数。[续播定位](../packages/application/lib/src/media_browser.dart)复核作品或季度、集标识和内容编号。原集下架后不借用第一集的资料。重排后按当前序号恢复，长按可从头播放。
- 仅源码审查。作者卡片响应与账号状态、付费标识、节目重排、不同电视字号、焦点与读屏仍待集中验证。

## 移动系统媒体控制

对照 Neon 9e67030e1 的 live_play/logic/background_playback.dart、#110 的混音讨论和 #194 的清理任务复现步骤。以下为源码与 Studio 离线演示记录，尚未编译、运行或在设备上验收。

- system_replay.dart 和 room_listening.dart 复用整集时间轴，系统拖动可以跨文件，切集检查当前播放和分集范围，暂停切集保留暂停意图。Android 通知和 iOS 锁屏按实际进度与倍速显示，直播不显示虚构的总时长。iOS 混音时释放独占命令。
- playback_artwork.dart 通过已有封面池取得公开缩略图，限制尺寸和字节数。原生媒体服务只收缩略图字节，本地文件、直链及 IPTV 保留通用标题。播放、封面或等待目标变更时丢弃过时结果，迟到的封面不重置暂停超时。
- Android 清理任务后撤销原播放的窗口、通知和控制权。相同房间内更换解码器后，旧停止指令不得停止新播放器。按 #194 的返回浮窗、回桌面、划走任务顺序在原设备复验，另需覆盖新会话接管、锁屏切集、耳机中断及 #110 的多播放器混音。
- Studio 的 ui.room.media-notice 演示直播、回放、音乐、通用标题与系统事件。演示状态不向客户端发送指令，平台实际表现与多语言按钮仍待验收。

## 单集多文件与选集

对照 Neon 9e67030e1 的 tv/video/video_source.dart、video_player_page.dart 与 Studio 212、214。视频按真实分集建立目录，片源把一集拆成多个文件时不增加集数。

- [时间分段](../packages/contracts/lib/src/video_segments.dart)和[播放器切换](../packages/application/lib/src/video_segments.dart)按当前内容编号、播放会话与账号区分。文件内部时间用于解码、字幕与弹幕。时长齐全时进度条、拖动、缩略图与手机遥控使用整集时间。资料不完整时只开放当前文件内定位，保留同一集后续文件。
- [选集面板](../packages/presentation/lib/src/episodes.dart)按内容编号显示上次观看位置。电视、横屏与宽屏用右侧面板，手机竖屏用底部面板。连续播放下一集只控制跨集。Studio 使用示例时间与选集状态。
- 本批为源码与离线设计记录。真实切换仍需替换解码器，未确认间隔或音画连续性。实际多文件样本、切分点前后拖动、暂停和后台恢复、不同画质重新分段、地址过期、遥控焦点及最后一集结束待集中验收。

## 视频云历史与音乐云端记录

对照 9e67030e1 的 live_vod/ugc_api.dart、parse.dart、视频播放器与音乐目录。Studio 197、232 的预览只更新本地示例。

- [云端目录](../packages/providers/lib/on_demand.dart)按投稿和季度区分删除标识。音乐只取投稿，视频读取混合目录并跳过不支持的类型。[分页](../packages/application/lib/src/media_browser.dart)单次最多越过三个请求，游标重复时停止。只在打开播放时使用云进度，单纯浏览不产生本机观看记录。
- [从头播放](../packages/application/lib/src/replay_progress.dart)在打开时跳过旧进度，前五秒退出时保留原标记。云端续播复核内容编号，按分段偏移定位。小窗重新选择同一作品也响应明确定位。返回选集时，写入新进度或播完原集都会撤下进入时的云端提示。云历史缺少时长时只核对内容编号，缺少编号时转到选集。重用同一文件的多个分集需按当前页号和编号手动选择。
- [进度清除](../packages/application/lib/src/video_progress.dart)在换画质、跨文件和解码器重建时沿用本次播放的清除标记。旧库仅导入视频进度时也复核标记。待集中验证跨窗口清除、确认导入时清除、云端单集直接播完和小窗返回选集。
- [回传选项](../packages/application/lib/src/cloud_progress.dart)按本机账号和媒体类型分开，默认关闭。视频约每 15 秒记录进度，暂停、结束和退出时补记。音乐在读到有效进度后仅记录一次开始。关闭不删除云记录。删除前等待已发送的回传完成，旧播放器的后续回传失效。
- 本批为源码与离线设计记录。未向平台发送真实进度或删除请求。待集中核对登录态、跨窗口切换账号、播放中关闭同步、重排和下架、多段时间轴、服务端记录更新与电视遥控焦点。

## 音乐播放与旧版歌单

2026-12-14 按 Neon 9e67030e1 的 music_library.dart、music_panes.dart 与 daily.dart 复核。以下为本批已编码功能，尚未编译或联网验收。

- [已同步收藏夹](../packages/application/lib/src/music_folders.dart)用当前已确认的账号区分本机副本。同步单个或全部时先核对所属账号、完整页数、条目数与旧副本。只保存曲目资料。收藏夹最多 200 个，每个最多 1,000 首，合计最多 10,000 首，序列化上限 8 MiB。取消、分页重复、数量发生变化或超限时保留旧副本。云端已删除的收藏夹由用户选择是否移除本机副本。
- [电视音乐页](../packages/presentation/lib/src/music_folders.dart)支持把收藏夹导入独立歌单。移除本机副本不影响原收藏夹或自建歌单。推荐可选平台、最近播放或已同步的收藏夹。收藏夹模式按本地日期缓存，最多用 30 首曲目筛选相关音乐，过滤一分钟以下的内容和最近 2,000 条推荐，支持换一首和换一批。仅选中收藏夹作为来源时使用这套推荐。
- [音乐库](../packages/application/lib/src/music_library.dart)按作品编号收藏专辑，按分集编号管理队列。整张专辑加入歌单前检查分曲完整性和容量。单独移除本机最近播放，云端删除仍需确认。两个窗口同时更新资料时，旧的切歌请求在保存失败后停止。
- Studio 65、66、67、218、224、227、230、232、239、240、242 使用本机示例。待验收场景包括账号切换、失效收藏、整批同步中止、跨日缓存、跨窗口冲突、离线清单、遥控器焦点、长按和大字号。

[音乐播放器](../packages/presentation/lib/src/music_deck.dart)对照 Neon 的 music_player.dart 和 live_vod 队列，沿用单个解码器时钟，按歌曲单独管理续播。默认关闭再次进入时自动播放。主动播放超过 5 秒后按上一首先回曲首，连续按键在 200 毫秒内由 10 秒每次增加 5 秒，最大 60 秒。切到直播或多画面让出声音，返回后由用户继续。#110 的混音设置沿用到音乐，Android 媒体服务和 iOS 非混音锁屏按当前会话派发切歌与定位。切歌、硬件键、后台服务与中断恢复仍需集中验收。

- 音乐的画面模式与纯音频模式共用整曲时间。切换到下一文件保留歌词，分段时长不全时仅允许当前文件内定位。新位置按歌曲和内容编号核对，旧版仅有歌曲编号的导入记录继续兼容。首次入队开始播放，移除当前曲目时保留主动暂停。
- [局域网遥控](../packages/presentation/lib/src/remote.dart)在音乐播放器前台支持整曲定位和队列选曲。切歌或更换解码器后旧请求失效。手机、浏览器和 Studio 已接入。待集中复验跨文件拖动、循环回到首段、跨窗口关闭续播、遥控与本机同时操作以及歌词显示。

- [外部歌单](../packages/application/lib/src/song_import.dart)按分区、歌名、歌手、时长和播放量排序。手动重搜保留原选择，暂停保留进度。酷狗按来源条数核对分页，保存前整批核对容量。[缓存](../packages/adapters/lib/music_files.dart)读取文件头，收到完整音轨后再淘汰旧文件。Studio 235 与播放器设置只用本地示例。待验跨页重复、手选后恢复、容量冲突、写入中断和播放时缩容。

[旧版音乐资料](../packages/adapters/lib/music_transfer.dart)只在手动读取旧库副本时出现，默认关闭。合并歌单、专辑、歌手、同步收藏夹、喜欢、最近和上一次队列，保留本机顺序，旧队列不同时另存歌单。已有上次播放进度不覆盖。手动预览后若本机资料发生变化，撤销本次写入。旧收藏夹作为本地歌单导入，不自动建立账户绑定。收藏专辑单独合并，同时保留旧版分曲歌单，预览列出新增专辑数。普通 JSON、云端备份与局域网传输范围保持原样。Studio 239、240 与旧版迁移入口使用示例数据，歌词和定位不访问外部服务，旧库兼容性、大歌单和真实设备待验。

## 视频字幕、分段弹幕与续播

[斗鱼回放弹幕](../packages/providers/lib/douyu_comments.dart)对照 #117 及 Neon 9e67030e1 的 douyu/api.dart 和 timeline.dart。[时间游标](../packages/application/lib/src/cursor_comments.dart)根据播放进度提前读取二十秒，限制待显示条数，合并重叠页，忽略过期两秒以上的消息。播放暂停时停止读取新页和显示新消息。拖动或切集时旧请求结果失效。拒绝访问或限流时停止读取。#162、#243 和 #338 共用回放入口。弹幕开关和列表使用原有屏蔽规则，保留本地消息，不计入直播统计。Studio 在斗鱼目录选择条目后可按分集和进度查看本地示例。真实平台游标、加载失败、暂停恢复、电视焦点和跨端渲染待验。

[视频资料](../packages/providers/lib/timed_video.dart)对照 Neon 的 video_player_page.dart、video_store.dart 与[分段弹幕字段](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/danmaku/danmaku_proto.md)。哔哩哔哩普通分集和开放剧集按 cid 选择平台字幕、每六分钟一段的视频弹幕。有评论区编号的剧集共享电视评论侧栏。字幕使用平台已有字幕轨，#186 提出的实时语音识别维持原议定范围。

[时间同步](../packages/application/lib/src/video_annotations.dart)使用解码器时间与分段前缀，暂停、跳转、隐藏和切换账号时处理旧内容。视频弹幕沿用屏蔽规则，与直播记录分开。[字幕选项](../packages/presentation/lib/src/video_captions.dart)在手机竖屏显示底部面板，在宽屏和电视显示侧栏。电视侧栏使用与 #358 同一套菜单行，关闭后返回原按钮。Studio 播放页和电视 197、200、212 为本地示例，212 的中英文字幕、视频弹幕和返回动作与 Flutter 演示共享布局数据。

[续播](../packages/application/lib/src/video_progress.dart)用分集编号复核位置，清除进度保留观看历史。[旧库导入](../packages/adapters/lib/video_transfer.dart)按视频进度、搜索词和播放器偏好三项单独勾选，默认关闭，优先保留本机资料。真实字幕可用性、分段切换、旧库兼容、电视焦点、读屏和各端渲染留待集中验收。

## 后续核对顺序

先从 [反馈](feedback.csv) 中继续复核仍待对照的正文、评论和合并补丁。标明代码位置后继续追踪每条记录的缺口。按 [来源](sources.csv)、[设置](settings.csv)、[存储](storage.csv) 和 [原生通道](channels.csv) 交叉核对。历史上明确不采纳的建议保留原决定与当前实现边界。设计关联维护在 [Studio 客户端映射](../design/studio/client-links.json)，与运行截图分开登记。

全部代码实现后，统一处理依赖锁定、静态分析、关键回归、平台构建和运行验收。优先本机执行，共用同一提交的产物。Apple 仅手动调度，普通推送不启动云端编译。对失败项记录环境、原始结果和修复后的复验范围。

## 资料恢复与分区身份

2026-12-15 对照 #247、#231、#277 和 Studio 的恢复预览。以下是本批源码记录，未编译、未运行。

- [合并](../packages/adapters/lib/legacy.dart)以本机现有记录判断缺项。之前导入过相同文件和范围时显示提示，仍可补回删除的项目。重复项保留本机顺序和修改，未新增计划时不重置调度。写入完成后独立刷新节目、录制、观看计划。
- [标签编号](../packages/adapters/lib/import_tags.dart)同时供房间关联、排序和开播规则使用。冲突时不猜测关联，不用默认值覆盖原排序。替换前核对仍被本机使用的标签，在预览和确认时显示保留数量。旧库混合编号、重复导入、切换范围及并发回滚待集中验证。

[恢复范围](../apps/client/lib/transfer_views.dart)按文件中已读到的分组显示。合并保留本机顺序，备注逐间对照，关联组按共同成员归并。交叉组合并需要明确勾选。历史容量不足会提示跳过数量并允许扩大上限。保留最后观看时间，恢复不增加访问次数。

[选中分组替换](../packages/adapters/lib/replace_selection.dart)在预览和提交时分别计算所选资料摘要。正式写入持有一个 SQLite 事务，包含检查、移除旧记录和写入新记录。只替换文件中存在且可迁移的设置项。服务器地址、电视列表、录制任务和本机互动记录单独确认，只合并。登录资料保留在原设备。

[分区身份](../packages/contracts/lib/astra_contracts.dart)区分猫耳的分区、团播和标签以及 TikTok 的不同目录。关注分区、房间直达、自动换台和备份共用规则。旧数据、跨端文件选择、并发恢复、容量边界和实播在最终阶段统一验证。

## 直播回退

复核 [#215](https://github.com/wzgrx/PureLive/issues/215) 的 5 条回复、[PR #299](https://github.com/wzgrx/PureLive/pull/299)、[PR #303](https://github.com/wzgrx/PureLive/pull/303) 与 6.0 固定基线。后两次合并的回退条、会话、预算三份文件对应的 Git 对象相同。6.0 预算文件保持一致，回退条和会话有变化。

- [画面内定位](../packages/presentation/lib/src/rewind.dart)仅在解码器报告当前播放点属于至少三秒的连续区间时出现。手机与桌面可拖动，时间按钮打开详情。电视从播放栏或工具按秒定位。系统中断、切换线路、媒体恢复时的旧操作不得继续播放。
- [画面弹幕](../packages/application/lib/src/rewind_comments.dart)按实际媒体时钟区分暂停后继续原画面和追到直播。实时列表独立。Android 在原播放器恢复就绪后通知客户端，定位请求须带当前窗口编号。
- [单场缓存](../packages/adapters/lib/rewind_segments.dart)按节目时间、序号和范围检查连续性。清单缩短时退役旧片与预读结果。FLV 初始关键帧间隔不再决定后续上限，分片器与本地清单统一使用八秒上限。清理只处理本版持有标记的过期目录，跳过当前进程、已加锁目录、旧版无标记目录和未知文件。
- Studio 使用 100 秒本地示例。静态核对覆盖源文件及位置，未进行设备回看。仍需验证长时播放、磁盘不足、变动关键帧、应用中断、系统追直播和多窗口竞争。可回看长度由实际缓存决定。

[清单接替](../packages/adapters/lib/live_refresh.dart)仅接受同源、同路径与相同请求头。单轨 HLS 对照分片时长、序号和路径后保留重合片段。多音轨和复杂清单保留原连接，失效走正常恢复。[FLV 分片](../packages/adapters/lib/rewind_flv.dart)仅在旧连接已结束且新初始化数据一致时继续本地窗口，重开处写入不连续标识。缓存淘汰、跨断点回看、连续性失败和平台播放器的兼容性待验。本批仅静态复核。

[回退面板](../packages/presentation/lib/src/rewind.dart) 对应 [#215](https://github.com/wzgrx/PureLive/issues/215)。仅在单房间直播启用，默认关闭。每次打开线路时读取开关和本场预算，默认 1024 MiB，可选 256 至 8192 MiB。投屏、录制与多画面沿用各自的媒体来源。

- Android 手机、平板和电视以 Media3 实际报告的动态窗口为准。[线路选择](../packages/adapters/lib/playlist_relay.dart)限于指定的 HTTPS 来源和公开播放请求头。临时目录最多保留 4,096 个完整片段，同时受本场容量限制。达到上限会淘汰旧片段。保留时长取决于码率和线路，离开、换线或重连会清空。
- [HLS 临时片段](../packages/adapters/lib/rewind_segments.dart)只拼接连续的 TS，或具有可识别初始化段的 fMP4。按[请求和响应范围](../packages/adapters/lib/hls_ranges.dart)核对字节数，拒绝将续传残片当作整段。加密、独立音轨、缺段、格式变更和不支持的标签都不跨界拼接。读取历史片段时可补取一个相邻片段，单纯刷新清单不触发补取。
- [FLV 直播窗口](../packages/adapters/lib/rewind_flv.dart)和录制复用标签、编码参数与轨道描述。常规 AVC、HEVC 视频和可选的 AAC-LC 音轨由[独立工作线程](../packages/adapters/lib/record_fragments.dart)封装为可定位的片段。首段最长等待 12 秒，后续连续 14 秒无新片段时停止。格式不匹配、磁盘失败或断流时回到原线路一次。暂停期间该模式仍接收数据，暂停中失效等用户继续后再重连。退出释放连接、工作线程和临时文件。
- 手机拖动和电视秒数输入按打开时的媒体时间定位，提交时原生端再次核对范围。旧片段已被清理时要求重新选择。缺乏稳定媒体时间的线路沿用相对直播边缘的定位。Studio 用 100 秒示例演示滑动和步进，电视支持自定义秒数。
- mpv 使用[连续包缓存](../packages/media/lib/cache_reader.dart)。采样期间可能短时超过目标，接近预算或持续缺少读数时停止写盘。切房、切线、重新连接后释放旧时间轴。
- [画面弹幕](../packages/application/lib/src/rewind_comments.dart) 以入场后的本地时间标记，按实际定位和播放进度估算重放，仅保留最近最多 6,000 条且按估计体积限制。列表、醒目留言与统计仍在直播时间线上。撤回和屏蔽会同步清理缓存。平台原始影音延迟和消息延迟存在差别，缺少稳定时间基准时按动态窗口估算。
- 本轮仅做源码核对。待统一检查 Android 上不同关键帧间隔、时间窗滚动、磁盘回收、音画同步、后台恢复、失效后重连、弹幕时序与各端实际输出。

## 应用计时和播放器暂停

[#351](https://github.com/wzgrx/PureLive/issues/351) 的应用计时在[前台到期](../packages/presentation/lib/src/exit_countdown.dart)时出现 [3 秒确认](../native/astra_ui/lib/src/preferences.dart)，可以按原时长重启。超时只移除自己的对话框，进入原有的退出流程，保留录制与转码保护。iPhone 和 iPad 暂停并返回首页。后台到点不弹窗。与播放器暂停前的 30 秒提醒分开。Studio 在“退出前等待时间”中提供预览，实机休眠、桌面多窗口和电视确认键待验。

## Android 开播通知

[单独提醒](../packages/presentation/lib/src/live_alerts.dart)在关注卡片的房间资料、播放器和电视操作菜单中提供。标签仍可覆盖关闭了个人开关的房间。去掉最后一个条件前提示影响范围，取关移除最后一个单选房间且没有标签条件时暂停提醒。Studio 在 Android 和平板的关注卡片菜单提供离线示例。

[前台调度](../packages/application/lib/src/follow_work.dart)在关闭关注自动刷新时每 15 分钟只检查指定范围。合并手动和自动刷新时按房间区分静默。确认下播和轮播会结束上一场，未知状态不更新。Android [后台作业](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/LiveNoticeJob.kt)只接受当前批次，回到前台或变更范围时释放，收到有效结果后再轮换。已确认的哔哩哔哩公开主播编号可供下次批量检查。授权拒绝、通道关闭、设备休眠、冷启动、跨场重连和任务取消待集中复验。

[目标范围](../packages/application/lib/src/live_alerts.dart) 由关注项、选中的房间和标签决定。总开关默认关闭。首次观察和手动刷新只更新历史。自动刷新和自动录制的已确认状态与 Android 后台任务共用记录。设备侧比对规范化的房间标识，请求保留原大小写，忽略未知状态和已处理的旧场次。点击通知重新核对当前关注和提醒范围。

[后台入口](../apps/client/lib/live_alerts.dart) 使用系统周期调度和独立 Flutter 引擎。仅对选中房间查询公开状态，不在后台加载账号库。间隔下限 15 分钟，每轮最多 20 项，设备休眠与应用限制会影响实际频率。Android 权限拒绝、恢复、任务取消和点击冷启动均留待集中验收。

## 翻译与播放时钟

- Android 手机、平板和电视的主播放器在 [VideoSessions](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/VideoSessions.kt) 复用 Media3 当前输出。只在订阅时从已消费的 16 位或浮点 PCM 取样，按输出与订阅编号隔离。待核对 44.1/48 kHz、声道变更、倍速、分离音轨、部分写入、拖动、退后台和核心复用。硬解和软件解码共用 Media3 路径，直通压缩音频仍待覆盖。
- iPhone 与 iPad 由 [AVFoundation 读取器](../apps/client/ios/Runner/RecordingPcm.swift) 处理本地文件及已到达中继的 AAC、MPEG-TS 音轨和带初始化信息的回退片段。无中继直连、加密片段和分离音轨仍需单独覆盖。待核对 AVAssetReader 接受的真实封装、取消、连续帧和字幕偏移。
- 录制字幕使用独立回读通道。Android 走 [MediaExtractor 和 MediaCodec](../apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/RecordingPcm.kt)，iOS 走独立 AVAssetReader，两端以 [recording_pcm.dart](../apps/client/lib/recording_pcm.dart) 对齐断点和采样率。桌面依赖本机 FFmpeg。待验 16/24 kHz 协商、暂停恢复、音轨缺失、抢占和双语 SRT 时码。
- [回放时钟](../packages/application/lib/src/video_annotations.dart) 将正在显示的文字、选轨和分段偏移交给翻译。Android 监听选中的内嵌文字轨，mpv 区分轨道列表和当前选择。切换房间时解除旧输入，切轨及空白区取消过期翻译。待核对字幕延迟加载与语音切换、投屏恢复、小窗、拖动和暂停期间的单层显示。
- [HLS 中继](../packages/adapters/lib/playlist_relay.dart) 只在播放器消费的完整媒体响应、预读缓存或磁盘回读上取音。跳过加密片段与部分响应。分片 MP4 只拼接同一订阅捕获或缓存中匹配且含音轨的初始化数据。FLV 写缓存时不再推送最新语音。回退时支持时移的取音路径重新绑定，其余依据已采样的播放位置查房间历史，无记录则清空字幕。索引回放按时间轴裁掉预读并跟随倍速。桌面和 iOS 的[回放取音](../apps/client/lib/playback_pcm.dart)对本地文件与已索引的分片按实际位置限速，目标预读量为 600 毫秒乘倍率，另有当前帧与分块取整。等待解码时钟时，仅连续 15 秒没有前进才触发超时。未建立时间索引的直播仍按原节奏送音。待核对中途开启、预读、乱序与跨房间取消。优先原字幕时等待回放选轨加载完成，确认没有可用字幕后再启动语音。
- [离线模型](../apps/client/OFFLINE_MODELS.md) 支持在 AI 构建中固定多文件发布清单。按文件校验和续传，按组切换版本，保留原版目录。设置页独立扫描，区分已安装和使用中，展示内存、架构及硬解缺口。旧版单文件安装接口保留。[端侧语音](../native/speech_ai/lib/astra_speech.dart) 和 [会话桥](../apps/client/lib/offline_speech.dart) 已写入 Silero VAD 与流式 Zipformer、安装前试加载、单会话互斥、时间戳与录播收尾、推理耗时与进程内存增量估计。Standard 依赖独立的无插件入口。[温控](../apps/client/lib/offline_thermal.dart) 已接入 Android 10+、Apple 系统通知和 Linux 内核阈值，严重时停预览和录播转写，临界时停止本机推理。需验证降温恢复、断点续转、播放与录制不中断。[本机翻译](../apps/client/lib/offline_text.dart) 已接入 [Marian](../native/speech_ai/lib/marian.dart) 分词、双图解码、安装试加载、串行换语种与空闲释放。[语种匹配](../packages/contracts/lib/src/translation_preferences.dart) 按真实语对判断，设置与电视菜单支持指定源语言。已有字幕、语音定稿、聊天和录播共用本机语种选择。录播检查语音与文字的共同语种并固定本机术语，混合弹幕按消息保留有效结果。待实测语对安装与删除、切换房间与任务恢复。Windows 及旧 Android 温控来源待补。双变体依赖解析、真实模型与镜像授权、设备推理、资源上限、取消和升级回退待验。
- [字幕记录](../packages/application/lib/src/translation/translation_timeline.dart) 按房间分页保存定稿，单房和多画面共用搜索、复制及清空确认，只有同一时间轴且起止时间可靠时才可导出 SRT。切换声音保留可见房间记录，延时授权按窗格与输入代次绑定。已补分页淘汰和延迟切换回归用例，待集中验证大字号、搜索时滚动、快速切格、退出多画面后单房恢复和长时内存。Studio 示例导出仅使用原稿文字及演示时码。
- [电视翻译](../native/astra_ui/lib/src/translation_tv_recording.dart) 从直播底栏、弹幕设置和多画面操作进入。上下键跳过不可切换项，偏移读最新值，返回恢复焦点。电视字幕按视口留 5% 边界，黑边优先也要避开控件。多画面只让语音归属窗格订阅字幕。待集中验证遥控连按、配对退栈、切格、长字大字体和 720p 至 4K 显示。
- [主机连接](../apps/client/lib/translation_host.dart) 移除本机随机码预填与未验证成功提示。电视扫码复用手机输入，仅传地址，主机配对码在本机输入。候选地址与验证结果分开显示。手动扫描按服务名发现候选，已保存的地址仍需检查。离开或切后台取消发现与连接检查，失败时保留原配置。[独立主机](../apps/companion/README.md) 提供一次性配对码和二维码，扫码先核对地址，再交换设备凭据。标准客户端不携带桌面推理依赖。Windows 与 Linux 手填地址，手机、平板和 macOS 可扫码，电视保留手机输入地址与遥控输入配对码。
- [主机协议](../packages/providers/lib/translation/companion_client.dart) 区分直播分句和录制结束。录播按音频原始时间定位，限制未确认音频，收到主机最终字节确认才视为正常收尾。主机独立运行本地 Whisper 和 Marian 模型，支持分语种与批量术语替换。旧版手动长期凭据需用明确前缀，已有保存项沿用。已补源码与回归用例，尚待集中验证配对失效、扫码返回、证书、断流、模型输出、时钟与长录播。手机 AI 本机离线推理单独跟踪。
- [局域网发现](../apps/client/lib/local_discovery.dart) 设备同步与播放遥控增加 Bonjour 发布和查找，保留 UDP 和手动输入。翻译只查找主动发布 _purelive-tr._tcp 的主机和本机服务。Studio 联动展示候选、填写地址、验证及失败状态。待集中解析 Bonsoir 依赖、核对锁文件，验证多网卡、权限拒绝、后台取消、跨端发现及真实主机连接。
- [聊天译文](../packages/presentation/lib/src/chat_list.dart) 按实际可见行提交普通弹幕，离屏后从队列与在途批次移除对应行，保留同批可见消息和独立醒目留言。译文按房间和消息局部刷新，大字号允许换行。Studio 适配稿支持切换列表与醒目留言。已补同文合批、取消与跨房间隔离用例，待集中验证冻结滚动、后台恢复、切房、字号和请求结算。
- [录播字幕任务](../apps/client/lib/translation_host.dart) 提交时固定引擎、模型、语种和行序。用户暂停或取消时同时撤销语音和译文请求，并在最终文件落盘前复核任务及成片。任务估算用量与直播间分开，仍受共享每日限额约束。重试保留同一任务的额度，跨启动恢复本机当日总额。没有可靠时码时报告原因。[成片时长](../packages/adapters/lib/record_boxes.dart) 跳过媒体负载，按 MP4 的 mvhd 计算进度并交叉核对字幕时间轴。分片初始化头与未知时长只显示已保存位置。日志逐行读取，文件变化、分段顺序异常或语种不匹配退回原声处理。
- [分文件导出](../packages/adapters/lib/recording_subtitles.dart) 完整字幕在写首个文件前保存，部分失败可复用已完成的字幕并跳过内容相同的输出。新旧检查点均从同一份已校对列表恢复。录播页可选择导出成功文件、重试失败项或重新配置。[本地 FLV 转封装](../packages/adapters/lib/record_caption_log.dart) 对完整原片或检查点确认范围内可定时的 onTextData 原文生成日志，使用实际 MP4 起点与时长。独立原文导出不使用识别服务。普通任务可回退至音轨转写。同一录制的字节分片按偏移合并。成片或字幕改名中断后，核对私有记录、成片、时长与字幕摘要，重试补齐时间轴。系统转封装、独立片段拼接及无内嵌字幕的来源尚无录制端日志写入。待集中核对长录制资源占用、跨日用量、退出重开、写入中断与真实服务端计量。
- [Studio 翻译映射](../design/studio/translation/mapping.json) 对应设计原稿与共享预览。浏览器组合检查、播放器输出、外部翻译服务和真机验收分别登记。先前 Windows 构建与 124 项测试仅适用于翻译合并时的代码，本批仅完成源码接入与静态复核。

### 云端翻译用量与上限

- [每日用量](../packages/application/lib/src/translation/translation_session_controller.dart)由直播、聊天与录播共享。[本机资料库](../packages/adapters/lib/astra_adapters.dart)按本地日期保存整数用量，独立于偏好、WebDAV 和局域网同步。多个窗口在提交前以同一事务核对额度。首次写入当天用量时清理七天前的旧记录。
- 请求前按估算预留，完成后按返回的用量或本机估算结算。金额仅作参考，服务端计价可能不同。意外退出后按未结算的预留额保守计入，语音预留还可能含不足 0.1 分的余量。记录失败时暂停新增收费请求。离线和局域网模式不受该上限影响。
- [设置](../packages/presentation/lib/src/translation_bridge.dart)分别配置单次直播会话与每日限额。拒绝超过两位小数和越界值，避免小额输入变为不限。录播保留独立任务限额。Studio 第四张原稿保持原样，客户端适配稿增加相同入口。重开、跨日、存储异常、双窗口、录制与各端交互均待集中验证。

### 字幕回退与定位

[字幕记录](../packages/application/lib/src/translation/translation_timeline.dart)按 32 条缓存时间范围，回退仅匹配同一场次、线路与音轨。切房、切解码器和多画面换声由[客户端](../apps/client/lib/translation_host.dart)核对当前输入。[字幕定位](../native/astra_ui/lib/src/live_caption_overlay.dart)和 [Studio 适配稿](../design/studio/translation/artboards.js)按字幕卡的可移动距离换算位置。恢复默认需要点完成才生效。集中验证需覆盖连续回退后切线、暂停清空、切房同时换引擎、手机大字、键盘和电视焦点。当前仅做静态核对。

### 离线模型管理

[第五张适配稿](../design/studio/translation/artboards.js)与[设置面板](../native/astra_ui/lib/src/translation_settings.dart)补齐排队、取消、断点重试及清理确认。按[模型交付说明](../apps/client/OFFLINE_MODELS.md)集中验证各端真实磁盘余量、低空间拦截、排队撤销、试加载失败后重新进入、清理时正在写入和录制占用。原稿与预览样本不代表已提供可安装权重。

### 翻译服务中断与恢复

[翻译控制](../packages/presentation/lib/src/translation_bridge.dart)按状态提供设置、配对、调整预算、恢复原速、字幕记录和重试。[会话控制器](../packages/application/lib/src/translation/translation_session_controller.dart)按时间轴与声源隔离故障，区分临时限流和服务商额度耗尽。Studio 追加三种状态，原编号保留。已做源码核对，集中验收需覆盖切房后旧按钮、迟到结果、断流、遥控焦点、大字号及多语种换行。

### 目录缓存与 Studio 浏览

[热门](../packages/presentation/lib/src/directory.dart)与[分区](../packages/presentation/lib/src/areas.dart)恢复时核对实际目录语言。Twitch 直播语言单独影响房间列表。#73、#82 待核对标签、换台、快速切换和迟到响应。[Studio 目录](../design/studio/editor/main.js)按窗口高度回收远端条目，需核对连续滚动、反向加载、键盘首尾、抽屉退回及大字号。此批仅作静态核对。

[多画面翻译稿](../design/studio/translation/artboards.js)区分选中格、声音格与字幕。混音和静音提示进入选台栏。短横屏保留左右分栏，手机竖屏按上下排列。原稿保留。需按三种状态和 20 种尺寸核对实际渲染、方向键与选台同步。

### 多画面声音和字幕

[选台](../native/astra_ui/lib/src/multiview.dart)分别显示焦点、声音和字幕来源。[多画面](../packages/presentation/lib/src/wall.dart)在静音、暂停、轮播与换台时重新核对房间和播放状态。[翻译宿主](../apps/client/lib/translation_host.dart)先停旧取音，再检查新解码器。Studio 第三组补齐混音选格及静音确认，6 张原稿不变。#21、#87、#106、#270、#352 待核对连续切换、最小化、中断恢复、窄屏、电视按键和真实取音。新增的客户端与界面用例尚未执行。

短链接保留格位，字幕和历史使用播放器解析后的房间。#270 仅移动选台焦点时更新弹幕、投影和记忆位置，不重配解码器。#352 同频道新节目撤销原有静音和混音选择，清理旧场次记录，改标题保留原会话。需在手机、桌面和电视复验短链、换场、混音及返回原格。新增同解码器换场和遥控器方向键用例，尚未执行。

### 搜索与续页

#334、#336 的[搜索](../packages/application/lib/src/live_lookup.dart)按平台隔离账号和目录语言，失效时释放排队位置，迟到结果丢弃。一次只保留最近的排序快照。按房间编号判断新增项，避免替换行误判为重复页。[Studio](../design/studio/previews/find-preview.js)修改关键词只替换旧结果和工具栏状态，保留输入框。新增两项本地回归用例，尚未执行。待核对手机输入法、电视焦点、跨语言分页、抖音访客和登录对照。

### 暂停回放与换播放器

#163、#360。[回放时钟](../packages/application/lib/src/replay_progress.dart)收到同次观看的明确目标后，先等时长覆盖目标。连续五秒仍只见过短片段，保留目标交给播放器恢复流程。暂停手动定位只尝试一次同档重接。重接后仍停在错误位置时保持暂停并提示重试。小于一秒的调整若持续落回原帧，按实测位置恢复字幕。控制条只在显示值变化时响应时钟刷新。[Studio](../design/studio/previews/archives-preview.js)连续快进从待确认目标累加。新增五项时钟回归用例，待集中执行及 Windows 10、Android 真机长录像核对。#360 附件没有目标、实际落点和清单，尚未确定原机根因。
