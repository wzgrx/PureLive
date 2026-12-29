# 为什么手机和 Studio 看起来不同

本文对照 Astra 6.3 开发版 16303、6.0.0+6000 和 Studio 的 Android 组件画面。两版客户端都在同一台全新 Android 16 模拟器上使用同一份访客资料。6.0 的部分画面为浅色，迁移后的 6.3 为纯黑。Studio 用示例人物、多张完整封面和中文，实际样本只有一个关注并使用英文。不能从这些截图推断某台手机的 GPU 或网络有问题。

## 16309 红米实机复验

独立包从 16308 覆盖升级，中文浅色。两次构建的普通直播取自不同主播，之前的房间已经转成回放。进入另一间正在播放的虎牙房间，横屏控制栏显示、自动隐藏、点击重新唤起时，第一行弹幕均与电量和时间错开。竖屏回放仍有进度、倍速和线路。未测试普通键盘、网速分角显示和极大字号真机。

- [平台栏](../native/astra_ui/lib/src/screens/platform_strip.dart)左右滑到完整项，菜单从哔哩哔哩切回虎牙，分区仍保持原选择。已回到原热门页。排序和批量关注仍只有图标。
- [录制中心](../native/astra_ui/lib/src/screens/recording_center.dart)检查任务与已保存文件的空态、切换和返回。无任务时收起零计数栏。未创建、删除、导入和导出文件。
- 剧场和工具页复用生产发送栏，完成组合输入、草稿、重试和发送相关组件检查。仅此轮本地关联测试 1,740 项通过。红米覆盖的范围以 Studio 分页记录为准。
- 普通直播的画外信息栏与多枚弹幕工具占用较多空间，和 Neon 6.0 的布局不同，待重构。

## 16308 后续源码，已在 16309 复验默认横屏

横屏第一行弹幕此前仅让开 56 个逻辑像素高的播放器工具区。信息条位于工具区下方，从 52 个逻辑像素处开始绘制，电池、时钟和内边距超出该范围。在 [共享状态栏布局](../native/astra_ui/lib/src/components/playback_status.dart) 中按实际可用尺寸、边距、字号、分角显示和控制栏状态计算上下占用空间。播放器和 Studio 的直播间预览共用布局。弹幕轨道、固定消息和紧凑列表使用同一边界，保留原有字幕避让。

本次静态分析通过，相关布局与播放器测试 128 项通过。16308 安装包和实机图均早于此修改。本地对照页按组校验输入，该组包含已改文件时整组标记历史。下次重点在同一台红米上复验显隐控制栏、横竖屏切换、下方网速与上方时间同时显示，并用普通输入法核对弹幕输入。

## 16308 复测

独立包从 16307 覆盖升级，保留测试资料。Redmi K90 Pro Max、Android 17、中文浅色，竖屏 1200 × 2608、横屏 2608 × 1200。本次 36 张实机画面覆盖 21 个画布状态，另补 8 张 16307 对照图。Studio 的「客户端版本对照」优先展示最近两组红米实图，可切换左右基准和全部版本。切换设备和主题前注意画面说明。历史和实际版本分开，图像只留在本机。

- [共享弹幕区](../native/astra_ui/lib/src/components/discussion.dart)由 Studio 的 [LiveRoomSurface](../native/astra_ui/lib/src/live_room.dart) 与[客户端](../packages/presentation/lib/src/room.dart)注入各自会话。实测标签切换、草稿保留、本地发送、返回和弹幕样式面板。连接页与统计页未操作重连、规则或付费留言。使用 ADB Keyboard，常规输入法的键盘高度待验。
- 竖屏实播使用画外画质与线路。全屏后分别打开画质、线路和弹幕设置，关闭后恢复竖屏。未核对所有原画名称、组合模式或真实电视遥控器。实测发现横屏顶部第一行弹幕可经过电量与时间的下缘，16308 保留为改前证据。
- 菜单的设置和关闭键已靠右。网游分区图标与容器有留白。英雄联盟列表加载 30 个直播间，卡片不再重复当前分区。平台横条边缘的下一项仍可能只露出一部分。切回进入前的购物分类和关注页。
- 本地相关测试 1,449 项通过，包含控件、画布和交互断言。该数字不计入实机验收。历史 CSV 仅刷新本批涉及的组件引用、过期状态和分页面核对记录。

## 16307 复测

沿用同一台 Redmi K90 Pro Max、中文浅色和独立测试资料。进入首页菜单、设置、搜索、热门、同一虎牙房间、分区、观看记录和录制中心。选项数量、账号状态及内容随数据变化。Studio「逐张核对」可筛选客户端核对记录和本地 K90 画面。按画布查看已测状态、历史版本和对应源码。实图留在本地，仓库只保留范围与结论。

- [菜单](../native/astra_ui/lib/src/components/home_menu.dart)可直接进入设置，免去下滑。设置的 0/9 表示本地有资料的平台数。未核对有效登录。搜索空页有明确操作，切到主播检索后范围从 35 个平台变成 16 个。
- [热门和分区](../packages/presentation/lib/src/directory.dart)的单平台列表不再反复显示默认平台标志。热度使用本地化紧凑数字，排序仍用原值。网游分区进入英雄联盟列表，检查到分区名与页面标题重复。
- [画质和线路](../packages/presentation/lib/src/room_quality.dart)在本次操作中为独立即时选择。8M 切到 4M 后改为线路 2，重新打开核对选中项，再恢复自动选线和蓝光 8M，画面和弹幕继续。没有用此结果代替组合选择器、原生音频或长播验证。
- 关闭键偏离右侧，分区卡片有重复信息。后续修改与本批实测分开记录。大字号与短窗口只做了组件级检查。录制中心只验证进入与返回。资料库、账号、实际录制、其他设备仍按原要求核对。

## Redmi K90 Pro Max 真机对照

Android 17，1200 × 2608，480 dpi，简体中文、浅色，分别启动 6.0 v4dev 6000 和 6.3 独立包 16306。正式包保留。先比较未关注主页，再看设置、热门和同一虎牙直播间。6.3 另测搜索页、蓝光 8M → 4M → 8M，以及本地弹幕输入、显示和清空。搜索页只检查打开、空态及返回。应用内操作没有覆盖真实账号、电视、平板及苹果设备。

已确认手机设置出现分组、摘要和分隔线，房间顶部只有听播、投屏与小窗三个画内快捷键。待改项包括设置入口藏在长菜单底部、平台登录数未显示、同一平台重复徽标、热度数字过长、搜索空页缺引导、画质面板留白过多。以上结果不能代替全端验收。开发版完整范围是 10,139 张画布与 1,120 个入口。

## 页面检查顺序

| 步骤 | Studio 画布 | 应用实际入口 | 差异与核对方法 |
| --- | --- | --- | --- |
| 1. 查看关注 | route.Favorite--android | [关注列表](../packages/presentation/lib/astra_presentation.dart) → [卡片](../native/astra_ui/lib/src/room_card.dart) | 设计稿有 12 个直播间，实际旧库 1 个。查看同样数量、头像开关、封面失败和纯黑边界。检查平台徽标和长主播名 |
| 2. 搜索进房 | route.Search--android | [搜索](../packages/presentation/lib/src/live_finder.dart) | 实际有多平台范围、扫码、筛选和搜索历史。窄屏要核对截断、粘贴和读屏标签 |
| 3. 播放与弹幕 | route.LivePlay--android | [播放页](../packages/presentation/lib/src/room.dart) → [控件](../native/astra_ui/lib/src/live_room.dart) | 示例整页使用 LiveRoomSurface。实际页面自行组织 AppBar、视频操作、信息条和讨论区。部分操作共用 LiveControlBar 与 LocalMessageBar。核对头像、关注状态、画质与线路、输入前提示和发送态 |
| 4. 重开观看历史 | route.History--android | [历史业务](../packages/presentation/lib/src/history.dart) → [历史页面](../native/astra_ui/lib/src/history.dart) | 16303 英文界面出现中文容量、标签和日期。检查内容原名保持、词条翻译、窄屏和大字体，分别记录冷启动与封面就绪状态 |

## 旧版、设计与实际页面的代码差异

基准采用 [5.9.0+5153](https://github.com/wzgrx/PureLive/tree/385bd41cbbf0d8193f15abd7ea070c442b3f9337)、[6.0.0+6000 的 UI 分支](https://github.com/wzgrx/PureLive/tree/9e67030e1059b07fceb4c97540c06ff318ae108e)和 [Astra 16303](https://github.com/wzgrx/PureLive/tree/bd6c10a08ef3af68d978a8f47123e73104a130c3)。5.9 页面图来自该提交的 README 素材，不推定截图当天的构建号。Studio 历史设计用 393 × 852 样例，应用用 1080 × 1920、440 dpi 的模拟器。按层级、操作和阅读顺序对照，避免把设备比例、主题和数据量差异算成缺陷。

| 页面 | 5.9 原实现 | Neon 6.0 | Studio | Astra 路由和调整 |
| --- | --- | --- | --- | --- |
| 设置 | [五组、说明文字、840 宽度切换](https://github.com/wzgrx/PureLive/blob/385bd41cb/apps/pure_live/lib/features/settings/settings_page.dart#L323-L354) | [四组十二入口，手机保留摘要](https://github.com/wzgrx/PureLive/blob/9e67030e1/apps/pure_live/lib/features/settings/settings_page.dart#L509-L570) | [按宽度选择分组或双栏](../native/astra_ui/lib/src/studio64/settings_directory.dart) | [16303](https://github.com/wzgrx/PureLive/blob/bd6c10a08/packages/presentation/lib/src/settings_workspace.dart#L124-L145)将十二个入口平铺。现由[同一组定义](../packages/presentation/lib/src/settings_workspace.dart)驱动导航，恢复搜索框、分组、摘要和分隔线 |
| 热门 | [平台栏在 AppBar 内](https://github.com/wzgrx/PureLive/blob/385bd41cb/apps/pure_live/lib/features/popular/popular_page.dart#L240-L305) | [平台切换和排序分开](https://github.com/wzgrx/PureLive/blob/9e67030e1/apps/pure_live/lib/features/popular/popular_page.dart#L241-L271) | [平台首行，操作次行](../native/astra_ui/lib/src/studio64/channels.dart) | [页面外壳](../packages/presentation/lib/astra_presentation.dart)和[平台列表](../packages/presentation/lib/src/directory.dart)各有标题。手机常用宽度合并一层，保留流量提示和全部操作 |
| 直播间 | [优先给主播身份留出最小宽度](https://github.com/wzgrx/PureLive/blob/385bd41cb/apps/pure_live/lib/features/live_play/layout/room_header.dart#L70-L119) | [测量关注按钮，必要时将录制放入菜单](https://github.com/wzgrx/PureLive/blob/9e67030e1/apps/pure_live/lib/features/live_play/layout/room_header.dart#L85-L155) | [画质入口可按设置内外切换](../native/astra_ui/lib/src/studio64/playback.dart) | [真实 AppBar](../packages/presentation/lib/src/room.dart)恢复头像与关注底色，保留原来的[画质位置偏好](../packages/presentation/lib/src/room_layout.dart)和弹幕隐私语义。视频上方操作仍需缩减拥挤 |
| 关注 | [使用着色器，必要时退回模糊](https://github.com/wzgrx/PureLive/blob/385bd41cb/packages/live_ui/lib/src/widgets/liquid_glass_bar.dart#L876-L943) | [轻量模糊与选中态描边](https://github.com/wzgrx/PureLive/blob/9e67030e1/packages/live_ui/lib/src/widgets/liquid_glass_bar.dart#L207-L255) | [封面、平台徽标、头像和标题](../native/astra_ui/lib/src/studio64/channels.dart) | [导航](../native/astra_ui/lib/src/home.dart)在无壁纸、动态壁纸、小窗或辅助模式下避免实时模糊。静态边缘和选中层要单独可辨。[卡片](../native/astra_ui/lib/src/room_card.dart)把来源从纯文字恢复为带标记的有界标签 |
| 搜索 | [原页面](https://github.com/wzgrx/PureLive/blob/385bd41cb/apps/pure_live/lib/features/search/search_page.dart)的结果页与空页密度不同 | [6.0 原页面](https://github.com/wzgrx/PureLive/blob/9e67030e1/apps/pure_live/lib/features/search/search_page.dart)保留平台和筛选 | [空页和历史操作](../native/astra_ui/lib/src/studio64/search.dart) | [实际路由](../packages/presentation/lib/src/live_finder.dart)另行处理剪贴板、扫码、范围与记录。需用同等内容对照，目前仅核对恢复后的历史态 |

## 一次检查分三层

- 交互工作台与批量预览均已统一迁至 [PureLive Studio 6.4](../design/studio64_v2/)（详见 [Studio 维护说明](../design/STUDIO.md)），内置画布目录、版本对照与源码映射。
- 生产组件位于 `native/astra_ui/lib/src/`，演示宿主通过相同 `PureLiveAppShell64` 与组件直接渲染。真实路由的账号、播放器、权限和异步数据由客户端控制。
- 在安装包中沿实际导航进入同页。固定设备、文字大小、语言、主题、数据量和操作状态，比较信息位置、控件覆盖、加载完成后的画面与操作结果。使用键盘或遥控器时另测焦点，使用读屏时另测名称、顺序和可用状态。截图无法证明这些行为。

## 如何理解数字

历史 16303 核查前的旧版 HTML 编辑器和 `board-code.csv` 已在 6.4 归档清理。现由 [PureLive Studio 6.4](../design/studio64_v2/) 的「代码地图」与「逐一设计巡检」直接追踪各业务模块对应的 `native/astra_ui` 生产文件、`packages/presentation` 接线与回归测试。凡是仅有组件图的条目，保留未实机验收标记；新增页面优先复用共享业务组件，防止同一页面继续分成两套。
