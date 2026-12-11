<p align="center">
  <img src="docs/Y-发布和运营/Y03-发布说明和README/readme/banner.jpg" alt="纯粹直播 Pure Live" width="100%">
</p>

<h1 align="center">纯粹直播 Pure Live</h1>

<p align="center"><b>简体中文</b> · <a href="README.en.md">English</a></p>

<p align="center">
  一个应用看遍 34 个直播平台和网络电视（IPTV）。<br>
  弹幕、录制、多画面、小窗与后台播放，支持 Android / TV / Windows / Linux / macOS / iOS，开源免费、无广告、无需注册。
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="最新版本" src="https://img.shields.io/github/v/release/wzgrx/PureLive?include_prereleases&label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC&color=2e6fe0"></a>
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="下载次数" src="https://img.shields.io/github/downloads/wzgrx/PureLive/total?label=%E4%B8%8B%E8%BD%BD&color=2e6fe0"></a>
  <a href="LICENSE"><img alt="许可证" src="https://img.shields.io/github/license/wzgrx/PureLive?label=%E8%AE%B8%E5%8F%AF%E8%AF%81&color=555"></a>
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases/tag/v6.0.0%2B6000"><b>下载 v6.0.0（构建 6000 · 测试版）</b></a>
  &nbsp;·&nbsp; <a href="https://github.com/wzgrx/PureLive/releases">全部版本</a>
  &nbsp;·&nbsp; <a href="https://github.com/wzgrx/PureLive/issues/353">维护公告</a>
  &nbsp;·&nbsp; <a href="#功能详解">功能</a>
  &nbsp;·&nbsp; <a href="#支持的平台">支持的平台</a>
  &nbsp;·&nbsp; <a href="#从源码构建">从源码构建</a>
</p>

---

## 当前维护公告（2026-12-11 · v6.0 起生效）

> **提交任何 Issue 或 PR 前请务必阅读（同步置顶见 [Issue #353](https://github.com/wzgrx/PureLive/issues/353)）**：
> 1. **仅受理 6.0 最新版本 Bug 反馈（必填版本号 + 日志）**：现阶段主要维护**稳定性与 Bug 修复**。仅处理基于 [6.0 最新版本](https://github.com/wzgrx/PureLive/releases) 的 Bug 反馈，**必须写明完整版本号（`设置 → 关于与更新`）并附上运行日志（`设置 → 通用与网络 → 高级诊断 → 日志管理`）；缺少版本号或日志将不予处理，直接关闭**。旧版本历史 Issue 已统一清理关闭。
> 2. **功能需求与 UI 改动收口说明**：此前版本因个人需求过多且相互冲突导致项目难以持续维护，功能与 UI 类更新一般**一个月以上**才会视情况考虑更新；**不再接受纯想法功能需求 Issue**。
> 3. **新功能请自行使用 AI 完成后提交可审查 PR**：
>    - 需要新功能，请自行完成 UI 设计和代码实现后提交可审查的 PR，再由维护者后续审核。
>    - UI 设计与代码实现均须使用 **Opus 5.5 high 或更高规格 AI 模型**，并声明实际使用的模型、版本、推理档位和用途。
>    - 有界面变化须附设计说明、实现前后截图，以及受影响布局和状态的验证；无界面变化请说明。
>    - 提供完整代码、适当回归测试、完整门禁结果和实际平台验证材料，并说明设置默认值、升级兼容及维护成本。
>    - 不接受仅有想法、设计稿或半成品的功能开发请求。模型声明本身不等于质量验收，提交 PR 不保证排期或合并。
>    - 上述模型要求针对新功能 PR。维护范围内的 bug 修复、稳定性修复和文档贡献，继续按贡献规范审查。
>
> 完整规范详见 [维护方针（MAINTENANCE.md）](MAINTENANCE.md) 和 [反馈与参与（CONTRIBUTING.md）](CONTRIBUTING.md)。

---

## 关于纯粹直播与 v6.0 全端重构

纯粹直播是一款开源跨平台第三方直播聚合播放器，将哔哩哔哩、斗鱼、虎牙、抖音、快手等国内平台，以及 Twitch、YouTube、SOOP 等海外平台与自定义 IPTV 直播源整合在同一个客户端内，统一提供关注、弹幕、录制、多画面、小窗与后台播放。

**v6.0.0（测试版）** 在保留 5.x 全部稳定核心能力与数据无缝升级的基础上，完成了覆盖 **手机、平板、桌面端与 Android TV** 的四波渐进式全量 UI 重构：

- **统一视觉与三态表面色阶**：建立浅色纸白、深色剧场、OLED 纯黑三套表面色阶与单套 Remix 线性图标，统一弹窗、锚定菜单与抽屉三大容器基元，彻底告别杂乱厚黑边框与风格割裂。
- **全屏 100% 强制暗色与直播间 5 形态瘦身**：无论浅色或深色主题，全屏黑底上全部 17 类抽屉与弹窗一律强制暗色零反白；桌面端合并为 42px 融合顶栏、废除 48px 空白底条、360px 侧栏零露缝；画质与线路默认合并为单颗磨砂胶囊（桌面端可在设置中切换拆分为双胶囊）；抖音竖屏全屏保留右上角小窗快捷与右下角常显「完整画面/沉浸背景」切换。
- **2-Tab 纯净聊天 + 3-Tab 弹幕与矢量标星屏蔽**：将 84 项弹幕与屏蔽控件重组为「外观（首屏 6 核心滑条+实时预览）/ 屏蔽与标星 / 高级折叠」三签抽屉；重构全平台悬浮小窗与桌面 1px 细边迷你窗；多画面圆泡外绘抗锯齿单环并压扁 4 层弹窗迷宫为 2 签直调。
- **4 分组 × 12 项设置中心 + 100% 全局搜索**：在原 5.x 分组心智上收敛为 4 组 12 个高频直达入口（手机 4 张清晰卡片，桌面 248px 左栏一屏零滚动 + 820px 居中右详栏），260+ 设置项全部可搜索直达；重组 3×3 局域网遥控盘与 WebDAV 抽屉。
- **Android TV 10 英尺原生重构**：统一 `960×540` 单坐标系与四边 5% Overscan 安全区、`#F1F3F9` 3px 焦点环、380dp 强制暗色遥控抽屉与 6 大类原生 TV 设置，彻底消除 720p 双重缩放裁切与手机浅色卡片泄漏。

<details>
<summary>查看历史版本演进摘要（5.0 – 5.9）</summary>

**5.0 是第一个全平台版本。** 从 4.0 起，网络层、平台适配、弹幕、播放、录制、存储和每一个界面都重新写过（功能以 3.x 为基础，播放内核统一为 mpv）；5.0 同时发布 **Android 手机和平板、Android 电视、Windows、Linux**，四个平台用同一套代码和界面设计。可以直接覆盖安装 3.x 和 4.x，原来的关注、设置和历史都会保留。

5.1 给电视界面加上了视频（哔哩哔哩点播）、音乐、壁纸和电视样式的设置，开播提醒可以按主播单独开关。

5.2 专门打磨流畅度：首次翻平台和进直播间不再卡顿，所有列表和翻页到头有阻尼回弹，页面用弹簧推入，首页底栏换成液态玻璃。

5.3 给斗鱼、虎牙、抖音、快手、YY、网易CC、Twitch、SOOP 加上了官方登录：在应用里打开平台自己的登录页，登录后自动保存。

5.4 加上繁体中文和 12 种外语界面（日、韩、西、法、德、葡、俄、意、越、泰、印尼、土），并新增“音量增强”。

5.4.1 修好了 Linux 版打不开的问题，并第一次提供 macOS、iOS 和 iPadOS 安装包（在 GitHub 的苹果构建机上构建，没有苹果签名）。

5.4.2 重做了小窗：应用里和离开应用后是同一个小窗，可以拖到任意位置、收到边上、无级缩放；macOS 版有了 Mac 自己的标题栏、菜单栏和菜单栏图标。

5.4.3 让 iPhone、iPad 能从别的应用分享直播间进来，后台和锁屏继续播放、锁屏显示正在播放，iPad 按住 ⌘ 能看到快捷键列表。

5.4.4 修好了开播提醒在后台检查时可能漏提醒的问题。

5.4.5 重做了玻璃底栏的手感：静止时是灰色药丸，按下、滑动时变成玻璃透镜，动作全部是弹簧动画；平板也可以用底栏。

5.4.6 让热门 → 网络可以在内置列表和自己导入的网络电视列表之间切换。

5.4.7 让电视遥控器能选中对话框里的按钮，玻璃底栏贴近 iPhone 的手势条并可以选紧凑底栏，浏览列表里已关注的直播间带小红心。

5.4.8 增加当前直播间的醒目留言历史，修复电视关注焦点、无协议网址和自动录制开关。

5.4.9 补上多画面静音、电视首选平台和全屏醒目留言入口，修复 iPad 音量亮度手势与防息屏恢复；反馈者真机验收仍待完成，详见更新说明。

5.4.10 修复小屏横屏侧栏、电视设置焦点框和抖音自定义房间链接，开放 Windows KICK，补齐斗鱼聊天等级、粉丝牌与通知，并修正身份缓存和诊断。斗鱼受影响账号的登录取流故障继续跟踪。

5.4.11 增加 1×4 竖排多画面，保留播放会话、音频选择和布局记忆，并补充安全的播放器失败分类日志。华为智慧屏音视频故障和斗鱼登录故障仍在跟踪。

5.4.12 修正电视关注页返回层级：卡片先回筛选，再回侧栏；保留平台、状态和标签选择，兼容离线行与空列表。华为智慧屏播放和受影响斗鱼登录账号的问题继续跟踪。

5.4.13 修正电视升级弹窗的遥控导航与设置焦点框边距，补齐 Apple 录制能力判断和原生回读期间的拖动，并临时缓解 Mac 渲染失败；壁纸重试立即显示加载。Wallhaven 原电视连接故障、华为智慧屏播放、原 iPhone 手势、自签录制与受影响斗鱼账号继续跟踪。

5.4.14 在多画面沉浸／全屏的音量下方直接显示搜索、关注与历史选台；右键当前格即可替换，保留其他画面和显示模式，并改善短窗口大字布局。Windows 两路真实直播已验证，其他待复测报告继续跟踪。

5.4.15 增加默认关闭的 WebDAV 前台自动备份，修复电视菜单首末项焦点框裁切、代理页禁用输入失焦、IPTV 节目单首次刷新与 RTP MPEG-TS 播放，保留放大、导航和全屏操作习惯。iPhone 手势增加固定阶段日志，尚缺原设备复测的反馈继续跟踪。

5.4.16 将电视日志导出接入扫码查看完整日志，统一宽屏设置的五个独立页面，并加入桌面网格自动铺满和六档卡片大小；保留手动分页和手机默认布局。

5.4.17 修正桌面遮挡误暂停，增加默认关闭的最小化暂停选项，以及直播画面右键窗口内全屏和鼠标后退键返回。弹幕、控件和弹窗保留优先级，首页后退不退出。

5.4.18修复醒目留言事件去重和未读提示、录制存储错误误重连、设置导航及电视焦点；增加平台图标、导航显示开关和Windows中键窗口内全屏，升级稳定工具链。原设备尚未证实修复的报告继续开放。

5.4.19新增默认关闭的关注列表自动换台、多画面录制入口；修复IPTV初始化与电视统计栏、平台焦点、备份菜单、分区入口和iOS返回；弹幕字号上限提高到60，斗鱼贵宾人数通知可单独关闭，Windows中键改为系统全屏。安装包更新增加精确大小和SHA-256校验。

5.4.20增加默认关闭的多画面多路声音与独立音量，微博直播按实际源探测可用清晰度；移除节目单常驻边框，放大电视直播间列表及主播文字。部分旧Android设备跨平台切换黑屏增加诊断，原设备问题继续跟进。

5.4.21为电视链接放映增加手机扫码输入，修复横向手势误调亮度/音量和主页箭头与玻璃底栏重叠；斗鱼贵宾数在直播间独立显示，关播清理，不参与真实在线人数及排行。

5.4.24统一加入匿名直播动态与预告、多屏联动、局域网遥控、横屏手势、房间增益、斗鱼回看、Android音频共播、电视长标题和两次刷新确认，并修正原生播放器队列及投屏切房/全屏生命周期。九项需求同版交付；原设备偶发问题继续跟进。

5.4.25修复初始化超时后反复复用挂起播放器、停止挂起后的换房隔离和Windows启动恢复竞态，补充不含播放地址的原生阶段日志。原Huawei/Sony/Honor与GTX760反馈仍保留原机复验。

5.4.26整合旧草稿中的有效设计：修复桌面最小化恢复状态与侧栏滚动条，补齐收藏分区图标和电视设置页，重做视频壁纸与前台播放的资源交接。原47文件草稿保留；原设备反馈当时保持开放，现按用户决定暂缓关闭。

5.5.0加入可定制时间/流速信息层、应用遥控、经本机授权的屏幕查看与镜像、浏览器截图和录屏；修复关注分区入口、电视焦点、六页桌面设置对齐及窗口启动策略，改进Windows卸载与斗鱼公开取流恢复，并新增默认关闭的B站Raw候选开关。#131、#135仍待原场景复验，原设备三条继续暂缓。

5.6.1加入紧凑的横屏全屏播放信息，竖屏隐藏；线路详情可选且默认关闭。整合自定义背景、虎牙回放和粉丝牌、电视导航、快手短链与浏览器屏幕连接修正。十包同源验证，原设备与账号未确认问题继续跟踪。

5.6.2恢复功能需求和公开回放维护，回放沿用原直播间横竖屏与小窗，支持场次、续看及0.25～4×倍速。修复虎牙跨时间戳断点拖动、Windows安装升级退出、IPTV多列表边框和粉丝牌分色，新增本地字体导入及旧安卓播放器加载兼容修复。

5.6.3新增小红书游客分类、目录分页和原生弹幕，优化宽屏聊天边界及视频底栏，增加彩色/等级弹幕过滤、完整屏蔽计数和移动数据提醒持久开关。画面方向与竖屏全屏模式使用紧凑菜单，长说明改为长按或悬停查看。

5.6.4增加竖屏上滚弹幕选项、回放自动续页/关键词/日期、SOOP公开回放与多CDN、CC原生游客弹幕，修复小窗任务退出及小红书首连等待；真实礼物目录和原TV等边界继续跟进。

5.6.5 批量刷新已知 B 站关注，Windows 更新保留同目标桌面快捷方式。宽屏底栏可关闭，多屏联动记住所选显示器，全屏醒目留言入口随控制栏显示。

5.7.0 升级 Flutter/Dart、构建工具链和播放/录制内核，适配新版界面组件与窗口管理，并修复 Android 静态 JNI 初始化和 Windows 冷启动内容刷新。整合房间列表与轮播、可选的画面长按切房、TV 双画面、前台预约、CHZZK 公开回放和直播缓存回看。新增选项保持默认关闭；缓存回看仅限当前连续内存范围，预约需应用运行并处于前台。原设备和账号未确认的问题继续跟踪。

5.7.1 完成剩余六项依赖升级，为文件选择和分享插件移植 cross_file 0.4 兼容代码；保留文件和目录操作、备份格式及现有数据。受限文件分享改为流式复制，修正失败后的临时文件清理，并同步 AGP 9.5.3 和 flutter_svg 2.5.1。额外修复 Android 受限 URI 可读性误判及原生流未关闭造成的句柄泄漏。

5.7.2优先修复多画面崩溃与输入焦点、中文输入法快捷键、电视回放遥控、录制尾段恢复、斗鱼批量刷新与HEVC识别、抖音链接和弹幕高峰积压，并增强海外HLS分段预取与小红书独立游客初始化。新增需求本轮暂缓，缺少原账号、原设备或同房样本的问题保留复验。

> 从 5.0.0 起项目搬到这个独立仓库 [wzgrx/PureLive](https://github.com/wzgrx/PureLive)。原来的 [wzgrx/pure_live](https://github.com/wzgrx/pure_live)（[liuchuancong/pure_live](https://github.com/liuchuancong/pure_live) 的分支）保留不删，装着 3.x、4.x 的设备会照常收到更新提示并下载到这里的新版本。

5.7.3修复Linux音频输出回归与专家auto配置，恢复系统音频服务自动探测，并加入实际440Hz音频回路验证。

5.7.4升级四组依赖，修复RTP、Cookie读取恢复与自动换台，改善卡片时间和电视回放，并纳入八项已复核的贡献，增强备份、编码偏好及SOOP表情。详情见[发布说明](docs/Y-发布和运营/Y03-发布说明和README/releases/5.7.4.md)。

5.8.0（构建5152）保留房间工具、批量预设、会话回看、六平台普通视频目录和TV四画面；修复切换平台后图片排队和抖音/虎牙弹幕处理阻塞；修复关注卡片长主播名被时长挤压，增加已播时长开关及“不滚动／主播名称／已播时长”三选一，默认不显示时长、文字不滚动；仅溢出时滚动，移动端与桌面端分别保存。详情见[发布说明](docs/Y-发布和运营/Y03-发布说明和README/releases/5.8.0.md)。

</details>

## 亮点

<table>
  <tr>
    <td width="33%" valign="top">
      <b>34 个平台 + IPTV</b><br>
      18 个国内平台、16 个海外平台与自定义 IPTV 源和 EPG 节目单，统一的关注、搜索、回放与直播间体验。
    </td>
    <td width="33%" valign="top">
      <b>v6.0 全屏暗色剧场</b><br>
      手机竖屏、抖音竖屏全屏、横屏全屏、平板分栏与桌面宽屏各自精排；全屏浮层 100% 强制暗色零反白，画质与线路单胶囊直选（桌面支持拆双胶囊）。
    </td>
    <td width="33%" valign="top">
      <b>28 平台高帧率弹幕</b><br>
      时间计速适配 60–144Hz 屏幕、表情图片渲染、醒目留言汇总、3-Tab 弹幕与正则/相似度/矢量标星屏蔽体系。
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>稳定录制与录制中心</b><br>
      一键录与开播自动录，FFmpeg 分段防丢并合成 MP4、同步保存 `.xml` 弹幕；录制中心、桌面托盘与系统通知随时掌控进度。
    </td>
    <td valign="top">
      <b>多画面与主辅圆泡</b><br>
      多布局同看多路直播，单格独立清晰度/线路/音量，支持 A07.51 抗锯齿外环圆泡叠加与 2 签实时预览配置。
    </td>
    <td valign="top">
      <b>全平台小窗、画中画与后台</b><br>
      应用内/跨应用悬浮小窗、桌面 1px 细边置顶迷你窗与系统原生画中画，支持纯音频、定时助眠与媒体控制。
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>4×12 设置与 100% 搜索</b><br>
      4 组 12 个高频直达一级入口 + 260+ 项全局实时搜索，内嵌平台账号、WebDAV、局域网同步与 3×3 遥控投屏。
    </td>
    <td valign="top">
      <b>Android TV 10 英尺套件</b><br>
      直播、视频、音乐与壁纸多模式，5% Overscan 安全区、`#F1F3F9` 高对比焦点环与专属 6 大类遥控设置。
    </td>
    <td valign="top">
      <b>隐私优先与无缝升级</b><br>
      无需注册、零广告、零统计；Cookie 走系统密钥库加密，支持从 3.x / 4.x / 5.x 直接覆盖升级保留全部数据。
    </td>
  </tr>
</table>

## 界面截图（v6.0.0+6000）

> 手机端截图为 **v6.0.0+6000** 在 Android 17 真机（Redmi）上实拍；桌面端、多画面与 Android TV 为同版本全量回归实帧渲染。

### 手机端真机实拍（浏览、直播间、抖音竖屏全屏与 4×12 设置）

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/phone-home.jpg" width="230" alt="首页关注"><br><sub>关注首页：2 层顶栏、清晰卡片与磨砂底栏</sub></td>
    <td align="center" width="33%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/phone-popular.jpg" width="230" alt="热门"><br><sub>热门发现：双列直播卡片与快捷排序/批量关注</sub></td>
    <td align="center" width="33%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/phone-search.jpg" width="230" alt="全局搜索"><br><sub>2 层精简搜索：全平台与主播模式直切</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/phone-room.jpg" width="230" alt="竖屏直播间"><br><sub>竖屏直播间：合并画质胶囊、2-Tab 聊天与粉丝牌弹幕</sub></td>
    <td align="center" width="33%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/phone-douyin-fs.jpg" width="230" alt="抖音竖屏全屏"><br><sub>抖音竖屏全屏：右上小窗快捷 + 右下常显完整/沉浸模式</sub></td>
    <td align="center" width="33%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/phone-settings.jpg" width="230" alt="4x12 设置"><br><sub>4 分组 × 12 入口设置中心与 100% 全局搜索</sub></td>
  </tr>
</table>

### 桌面宽屏、多画面与 Android TV 客厅端

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/desktop-room.jpg" width="420" alt="桌面宽屏剧场"><br><sub>桌面宽屏剧场：42px 融合顶栏、满幅暗色舞台与 360px 零露缝侧栏</sub></td>
    <td align="center" width="50%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/desktop-settings.jpg" width="420" alt="桌面双栏设置"><br><sub>桌面双栏设置：248px 一屏零滚动左栏（4 组 12 项）+ 820px 居中右详栏</sub></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/multiview-fs.jpg" width="420" alt="多画面全屏"><br><sub>多画面暗色全屏：居中悬浮胶囊、合并画质线路与强制暗色换台抽屉</sub></td>
    <td align="center" width="50%"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/tv-home.jpg" width="420" alt="Android TV 首页"><br><sub>Android TV 1080p：5% Overscan 安全区、`#F1F3F9` 焦点环与不裁切侧轨</sub></td>
  </tr>
  <tr>
    <td align="center" colspan="2"><img src="docs/Y-发布和运营/Y03-发布说明和README/readme/v6/tv-settings.jpg" width="560" alt="Android TV 6 大类设置"><br><sub>Android TV 专属 6 大类两栏暗色设置（剔除手机冗余项，全遥控器焦点适配）</sub></td>
  </tr>
</table>

## 功能详解

### 看直播
- **多端自适应直播间**：手机竖屏、抖音竖屏全屏、手机横屏分屏、真横屏全屏与桌面/iPad 宽屏 5 种形态统一层位契约；全屏状态下 17 类抽屉与子弹窗一律强制暗色。
- **清晰度与线路**：全端默认合并为单颗磨砂胶囊（一次点开同选画质与 CDN 线路，全屏支持连续试线）；桌面端可在「设置 → 播放与解码」开启拆分为双胶囊。切流时旧画面无缝保持直至新画面接上，断流自动重连与降级恢复。
- **抖音竖屏全屏优化**：单行顶栏保留右上角小窗快捷，零滚动单排底栏将「完整画面 / 沉浸背景 / 居中画面」与退出全屏共同钉死右端，支持长按弹幕钮直达弹幕设置。
- **手势与扩展**：单击显控、双击全屏、左右侧上下滑调亮度与音量、全屏锁定、纯音频、定时助眠、按房间记忆音量与音量增益、DLNA 投屏、直链复制、外部播放器拉起与外接键盘快捷键。

### 弹幕与本地互动
- **28 平台弹幕 + 11 平台醒目留言**：支持表情图片、礼物价值聚合、时间计速（60–144Hz 匀速）、顶部防遮挡安全边距与点击/长按单条弹幕交互。
- **3-Tab 弹幕与屏蔽抽屉**：Tab 1「常用外观」内置实时预览条、单行预设与 6 个核心滑条；Tab 2「屏蔽与标星」统一矢量标星用户、关键词正则屏蔽、属性/内容/相似弹幕过滤；Tab 3「高级折叠」收纳显示模式、边距、帧率、重连策略与小窗弹幕子页（多画面下自动隐藏无关项）。
- **本地互动**：仅本机保存的本地弹幕、本地礼物与等级记录，不向直播平台发送任何请求。

### 录制、多画面、小窗与 IPTV
- **录制中心**：支持一键录制与开播自动录制、FFmpeg 分段合成 MP4 并同步保存 `.xml` 弹幕；支持目录选择、空间上限自动清理与桌面托盘状态联动。
- **多画面工作台**：支持多种网格与主辅圆泡叠加布局，单格独立选清晰度/线路/音量，2 签实时预览配置浮层替代多层套娃弹窗。
- **全平台小窗与画中画**：应用内/跨应用悬浮小窗（3 档自适应尺寸与角钮防挤撞）、桌面 1px 细边置顶迷你窗（滚轮调音量）及 Android/iOS 系统原生画中画。
- **网络电视（IPTV）**：支持多订阅源、自定义列表、分组浏览、EPG 节目单与时移回看。

### 设置、账号、同步与 Android TV
- **4 分组 × 12 项设置与 100% 搜索**：覆盖外观与主题、导航与布局、播放与解码、弹幕与屏蔽、录制设置、平台账号、平台与刷新、IPTV 直播源、备份与同步、遥控与投屏、通用与网络、关于与更新，260+ 设置项全部支持关键词搜索与所属分组面包屑直达。
- **多平台登录与同步**：支持 B 站扫码与多账号、斗鱼/虎牙/抖音/快手等官方登录或 Cookie 导入（系统密钥库加密）；支持本地备份、WebDAV 云同步、局域网设备同步与 3×3 局域网遥控器。
- **Android TV 客厅模式**：同包内置直播、视频（B 站公开点播）、音乐与高清壁纸库，统一 `960×540` 坐标系与 5% 安全区，支持 6 大类专属暗色 TV 设置与手机扫码传图/输入。

## 设计和性能

- **设计系统（`packages/live_ui` v6.0）**：统一浅色纸白（`#F4F6FA/#FFFFFF`）、深色剧场（`#0F1116/#161922`）与 OLED 纯黑（`#000000/#0E0E10` + `#2C2C30` 描边）三态色阶；6 级 `w400/w600` CJK 字阶、5 级圆角、单套 Remix 线性图标与 `AppAnchoredMenu` / `AppDrawerPanel` / `AppModalDialog` 三大容器，所有动画尊重系统减弱动态效果。
- **播放与渲染性能**：全端统一基于 `libmpv 0.42.0`（自维护 `media_kit` 分支）与 FFmpeg 9.1；切画质/线路不重建播放器；弹幕采用 Picture 缓存按帧率整除步进；列表懒加载与按显示尺寸解码图片；SQLite（drift）后台事务写入。

## 支持的平台

一共 **34 个直播平台**，另加 **网络电视（IPTV）**。“搜索”一列写的是这个平台能搜到什么：

- **含未开播**：能搜到正在直播和没在直播的直播间；**直播中**：只能搜到正在直播的；
- **主播**：还可以按主播搜；**按房间号**、**按频道**：平台没有关键词搜索，只能输入房间号或频道名查找；**推荐内筛选**：在平台推荐的直播里按关键词筛选。

### 国内平台（18 个）

| 平台 | 播放 | 弹幕 | 搜索 | 分区 | 登录 |
|---|:---:|:---:|---|:---:|---|
| 哔哩哔哩 | 支持 | 支持 | 含未开播、主播 | 支持 | 扫码、网页、Cookie |
| 斗鱼 | 支持 | 支持 | 含未开播、主播 | 支持 | 官方登录、Cookie（自动续期） |
| 虎牙 | 支持 | 支持 | 直播中、主播 | 支持 | 官方登录、Cookie |
| 抖音 | 支持 | 支持 | 直播中；直搜可能需登录，访客分区兜底有限 | 支持 | 官方登录、Cookie |
| 快手 | 支持 | 支持 | 含未开播、主播 | 支持 | 官方登录、Cookie |
| YY | 支持 | 支持 | 直播中、主播 | 支持 | 官方登录、Cookie |
| 网易CC | 支持 | — | 含未开播、主播 | 支持 | 官方登录、Cookie |
| AcFun 直播 | 支持 | 支持 | 含未开播、主播 | 支持 | — |
| 猫耳 FM | 支持 | 支持 | 含未开播 | 支持 | — |
| 映客 | 支持 | — | 推荐内筛选 | 支持 | — |
| 克拉克拉 | 支持 | 支持 | 含未开播 | 支持 | — |
| 小红书 | 支持 | — | 按房间号 | — | — |
| 微博直播 | 支持 | — | 按房间号 | 支持 | — |
| 京东直播 | 支持 | 支持 | 含未开播 | 支持 | — |
| 酷狗直播 | 支持 | 支持 | 含未开播 | 支持 | — |
| 百度直播 | 支持 | 支持 | 按房间号 | 支持 | — |
| 六间房直播 | 支持 | 支持 | 含未开播 | 支持 | — |
| LOOK 直播 | 支持 | 支持 | 按房间号 | 支持 | — |

### 海外平台（16 个）

在中国大陆访问海外平台一般需要代理，可以在“设置 → 自定义网络代理”里设置。

| 平台 | 播放 | 弹幕 | 搜索 | 分区 | 登录 |
|---|:---:|:---:|---|:---:|---|
| Twitch | 支持 | 支持 | 含未开播 | 支持 | 官方登录、Cookie |
| SOOP | 支持 | 支持 | 直播中 | 支持 | 官方登录、Cookie |
| YouTube Live | 支持 | 支持 | 直播中 | — | — |
| TikTok LIVE | 支持 | — | 按频道 | — | — |
| Kick | 支持 | 支持 | 含未开播 | 支持 | — |
| niconico | 支持 | 支持 | 直播中 | 支持 | — |
| SHOWROOM | 支持 | 支持 | 直播中 | 支持 | — |
| TwitCasting | 支持 | 支持 | 直播中 | 支持 | — |
| CHZZK | 支持 | 支持 | 含未开播 | 支持 | — |
| PandaTV | 支持 | 支持 | 含未开播 | 支持 | — |
| Picarto | 支持 | 支持 | 含未开播 | 支持 | — |
| Bigo Live | 支持 | 支持 | 推荐内筛选 | 支持 | — |
| LiveMe | 支持 | — | 含未开播 | — | — |
| FC2 Live | 支持 | 支持 | 含未开播 | 支持 | — |
| Steam Broadcasts | 支持 | 支持 | 含未开播 | 支持 | — |
| 17LIVE | 支持 | 支持 | 直播中 | 支持 | — |

### 网络电视

| 来源 | 播放 | 弹幕 | 搜索 | 分区 | 登录 |
|---|:---:|:---:|---|:---:|---|
| 网络电视（IPTV） | 支持 | — | 本机频道 | 按播放列表分组 | — |

说明：没有弹幕的几个平台，是平台不提供公开的聊天接口，或者需要登录、签名才能接入；小红书和微博直播只能关注某一场直播，不能按主播关注。平台接口时常变化，遇到打不开的请到 [Issues](https://github.com/wzgrx/PureLive/issues) 反馈。

## 下载和安装

前往 [Releases](https://github.com/wzgrx/PureLive/releases) 下载对应平台安装包（当前最新测试版为 **[v6.0.0+6000](https://github.com/wzgrx/PureLive/releases/tag/v6.0.0%2B6000)**，均附 `SHA256SUMS.txt` 校验）：

| 平台 | 系统要求 | 安装包 |
|---|---|---|
| **Android 手机 / 平板** | Android 8.0 及以上 | `…-android-arm64-v8a-release.apk`（主流设备首选）；32 位旧设备选 `armeabi-v7a`，模拟器选 `x86_64`，全架构包为 `universal` |
| **Android TV / 电视盒子** | Android 8.0 及以上 | 与手机共用同一 APK，电视端自动进入遥控器界面（也可在「设置 → 外观与主题 → 界面模式」手动切换） |
| **Windows** | Windows 10 / 11（64 位） | `…-windows-x64-setup.exe`（安装版）或 `…-windows-x64-portable.zip`（便携版，数据存放在同级 `UserData`） |
| **Linux** | x86_64，GTK 3、OpenGL；glibc ≥ 2.38 | `…-linux-x64.tar.gz`：解压后运行 `pure_live` |
| **macOS** | macOS 12 及以上（Intel / Apple Silicon） | `…-macos-universal.dmg`（由 Apple CI 构建，未签公证证书，首次打开请在「系统设置 → 隐私与安全性」点击仍要打开） |
| **iPhone / iPad** | iOS / iPadOS 15 及以上 | `…-ios-unsigned.ipa`（AltStore / SideStore 自签）或 `…-ios-trollstore.ipa` |

> - Linux 游客网页能力可选安装 `libwebkit2gtk-4.1-0`；文件选择依赖桌面会话 D-Bus 与 `xdg-desktop-portal`。
> - Linux 暂无应用内网页登录，可填写 Cookie 或通过手机/Windows 端「备份与同步 → 局域网同步」同步账号。

### 从 3.x / 4.x / 5.x 升级

- **直接覆盖安装，不要先卸载**（卸载会清除本地数据）；首次启动自动保留并迁移关注、分组、历史、屏蔽词、账号 Cookie、WebDAV、录制任务与 IPTV 列表。
- 升级测试版前建议先在「设置 → 备份与同步」导出一份本地备份。

## 从源码构建

### 构建工具链（2026-11-25）

本轮升级固定Flutter 3.50.1 / Dart 3.14、Gradle 9.9.3 / AGP 9.5.3和JDK 27.0.1.1+4；Linux使用Clang 23.1.6，Windows使用Visual Studio 18.12.1，Apple固定Xcode 27.2。准确版本以`toolchain.env`为准。SDK语义补丁须在独立副本显式准备，不能直接使用未准备的共享SDK。

本地文件选择与分享兼容补丁的上游版本、归档哈希、许可证和精确差异记录在 `third_party/cross_file_consumers.json` 及各包的 `PURELIVE_PATCH.md`/`PURELIVE_PATCH.diff`。最新版 cross_file 0.4 与六项依赖已统一解算；这些消费者沿用上游稳定版本号，并明确标注本地适配。

工作区直接依赖已更新到当前官方版本；六项间接依赖受 Flutter SDK 或上游范围约束，保留最新可解算版本，未强行覆盖跨主版本约束。具体锁定结果见 `pubspec.lock`。

需要 Linux 或 Windows 上的 Flutter 环境。工具链的版本统一写在 [`toolchain.env`](toolchain.env)（Flutter 3.50.1、Dart 3.14.0、Gradle 9.9.3、AGP 9.5.3、Kotlin 2.4.21、JDK 27、Android SDK 37.2、build-tools 37.0.0、platform-tools 37.0.3、cmdline-tools 23.0、NDK 30.0.16248370、CMake 4.1.2），升级时只改这一处（Android 构建直接读取其中的 compileSdk、build-tools、NDK、CMake；Gradle、AGP 另见 Z01）。

```bash
git clone https://github.com/wzgrx/PureLive.git
cd PureLive

# 1. 环境：按 toolchain.env 装好工具链，写一个环境脚本，每次构建前 source 一下
#    （下面是示例路径，换成你自己的）
export FLUTTER_ROOT="$HOME/tools/flutter-sdk/3.50.1-purelive"
export JAVA_HOME="$HOME/tools/jdk-27"
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$FLUTTER_ROOT/bin:$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
python3 tools/flutter_sdk/prepare.py --apply --bootstrap-tests --sdk "$FLUTTER_ROOT"

# 2. 录制用的 FFmpeg 原生包：下载一次后缓存在 ~/.cache/pure_live/ffmpeg_kit，之后离线也能构建
bash tools/ffmpeg_kit/fetch.sh android

# 3. 依赖：仓库是 pub workspace，所有包共用根目录的 pubspec.lock
flutter pub get

# 4. 按 CPU 架构分别打包
cd apps/pure_live
flutter build apk --release --split-per-abi
```

- 产物在 `apps/pure_live/build/app/outputs/flutter-apk/`，每个架构一个 APK。播放用的 libmpv 原生包由构建自动下载。
- **Windows**：在 Windows 上装好 Flutter、Visual Studio（C++ 桌面开发）和 NuGet 8.0.0，运行 `pwsh tools/release/package_windows.ps1`，得到便携 ZIP 和 Inno Setup 7.1.1 安装包。
- **Linux**：装好 `clang cmake ninja-build pkg-config libgtk-3-dev`，运行 `bash tools/release/package_linux.sh`，得到 `linux-x64.tar.gz`。
- 签名密钥不在仓库里：没有 `apps/pure_live/android/key.properties` 时，release 包用调试密钥签名。
- debug 和 profile 包的包名带 `.v4dev`、应用名是“纯粹直播 v4dev”，和正式版互不影响，适合开发调试。
- 提交前跑门禁：`bash tools/gate/gate.sh --all`，依次检查格式、包之间的依赖方向、`dart analyze` 和全部测试，输出 `gate: passed` 才算通过。开发中改了哪个包，只跑 `bash tools/gate/gate.sh` 即可。

## 项目结构

内核是纯 Dart 包，可以单独测试；Flutter 只出现在播放绑定、界面组件和应用里。依赖只能从上往下，由门禁检查。

```text
apps/pure_live          Flutter 应用：页面、路由，Android、Windows、Linux 的原生部分和电视界面
packages/live_ui        主题、图标和通用组件
packages/live_player    基于 media_kit（mpv）的播放器绑定
packages/live_media     取流管线、本地中继、播放恢复
packages/live_record    录制：FFmpeg 分段、合并、断线续录、弹幕 XML
packages/live_danmaku   各平台的弹幕连接、解码和过滤
packages/live_iptv      网络电视：播放列表、节目单的解析和同步
packages/live_cast      DLNA 投屏
packages/live_store     存储（drift + SQLite）、设置、备份、3.x 数据迁移
packages/live_core      数据模型、平台接口和 34 个平台的适配器
packages/live_net       HTTP、WebSocket、代理和 Brotli 解码
packages/live_vod       哔哩哔哩点播和音乐的核心（电视的视频、音乐模式用）
third_party/            自己维护的 media_kit 分支、flutter_inappwebview 的 Linux 替身
tools/                  门禁、工具链检查、FFmpeg 原生包、效果图工具
docs/                   开发计划、模块记录、界面设计和功能清点
```

开发计划和进度见 [docs/PLAN.md](docs/PLAN.md)，界面设计见 [docs/specs/UI.md](docs/specs/UI.md)，功能清点见 [docs/inventory/FEATURES.md](docs/inventory/FEATURES.md)。

## 各平台当前状态（v6.0.0+6000 测试版）

> 维护重点已收缩为**稳定性与 Bug 修复**，功能与 UI 改动一般一个月以上才评估；详见 [MAINTENANCE.md](MAINTENANCE.md)。

| 客户端 | v6.0.0+6000 状态 | 当前说明 |
|---|---|---|
| **Android 手机 / 平板** | 测试版（Android 17 真机实测通过） | 全量 v6.0 UI、4×12 设置、抖音竖屏全屏与小窗已真机验证，3.x/5.x 原地升级无数据丢失 |
| **Android TV** | 测试版（720p / 1080p 回归通过） | 5% 安全区、380dp 暗色遥控抽屉、6 大类原生 TV 设置、视频/音乐/壁纸模式 |
| **Windows x64** | 测试版（打包与启动冒烟通过） | 42px 融合顶栏、托盘录制态、1px 迷你窗、便携 ZIP 与 Setup 安装包 |
| **Linux x64** | 测试版（打包与启动冒烟通过） | 与 Windows 同源桌面外壳，中性圆键顶栏与 `tar.gz` 发行包 |
| **macOS / iOS / iPadOS** | 测试版（GitHub Apple CI 自动构建） | 随 `apple.yml` 工作流构建发布，缺少苹果真机全面实测，欢迎带版本号与日志反馈 Bug |

## 反馈和参与

- **Bug 反馈（仅受理 6.0 最新版，必填版本号与日志）**：前往 [Issues](https://github.com/wzgrx/PureLive/issues/new/choose) 选择 [问题反馈](https://github.com/wzgrx/PureLive/issues/new?template=1-bug.yml)、[直播平台失效](https://github.com/wzgrx/PureLive/issues/new?template=2-platform.yml) 或 [翻译和文字](https://github.com/wzgrx/PureLive/issues/new?template=4-translation.yml)。导出日志路径：`设置 → 通用与网络 → 高级诊断 → 日志管理`。**未填写版本号或未提供日志将不予处理，直接关闭。**
- **新功能与 UI 改动 PR**：不接受纯想法、设计稿或半成品 Issue；请先完整阅读 [MAINTENANCE.md](MAINTENANCE.md) 与 [CONTRIBUTING.md](CONTRIBUTING.md)，使用 **Opus 5.5 high 或更高规格 AI 模型**自行完成 UI 设计与代码实现，附模型声明、前后截图、回归测试、完整门禁（`bash tools/gate/gate.sh --all`）与实测证据后提交可审查 PR。
- **安全漏洞**：请勿公开提 Issue，通过 [Security Advisory](https://github.com/wzgrx/PureLive/security/advisories/new) 私密报告（见 [SECURITY.md](SECURITY.md)）。

## 开源许可

本项目以 [GNU Affero General Public License v3.0（AGPL-3.0）](LICENSE) 发布。你可以自由地使用、学习、修改和分发；如果分发修改后的版本，或者把修改后的版本作为网络服务提供给别人使用，需要以同样的许可证公开完整的源代码，并保留原有的版权和许可声明。本软件不附带任何担保。

应用用到的第三方组件按各自的许可证使用，可以在应用的“关于”页查看。

本项目源自 [liuchuancong/pure_live](https://github.com/liuchuancong/pure_live)（同为 AGPL-3.0），感谢原作者和所有贡献者。5.0.0 起在这个独立仓库继续开发，代码历史从这一版开始；之前的历史保留在 [wzgrx/pure_live](https://github.com/wzgrx/pure_live)。

## 免责声明

- 纯粹直播只是一个播放工具，本身不提供任何直播内容，也不在任何服务器上存储或转发直播内容。直播画面、弹幕、封面等内容的版权归各直播平台和主播所有。
- 录制下来的内容只保存在你自己的设备上，请仅用于个人观看，尊重主播和平台的版权。
- 本项目只用于学习和技术交流。请遵守你所在地区的法律法规和各平台的用户协议，不要用于侵犯他人权益的用途。
- 各平台的名称和商标归其所有者所有，本项目与这些平台没有任何关联。
