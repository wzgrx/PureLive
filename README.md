<p align="center">
  <img src="docs/media/banner.jpg" alt="纯粹直播 Pure Live" width="100%">
</p>

<h1 align="center">纯粹直播 Pure Live</h1>

<p align="center"><b>简体中文</b> · <a href="README.en.md">English</a></p>

<p align="center">
  一个应用看遍 34 个直播平台与网络电视（IPTV）。<br>
  高帧率弹幕、实时字幕与语音翻译、FFmpeg 录制、多画面、小窗与后台播放，支持 Android / TV / Windows / Linux / macOS / iOS。<br>
  开源免费、零广告、无需注册、零统计。
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="最新版本" src="https://img.shields.io/github/v/release/wzgrx/PureLive?include_prereleases&label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC&color=2e6fe0"></a>
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="下载次数" src="https://img.shields.io/github/downloads/wzgrx/PureLive/total?label=%E4%B8%8B%E8%BD%BD&color=2e6fe0"></a>
  <a href="LICENSE"><img alt="许可证" src="https://img.shields.io/github/license/wzgrx/PureLive?label=%E8%AE%B8%E5%8F%AF%E8%AF%81&color=555"></a>
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases"><b>下载最新版本</b></a>
  &nbsp;·&nbsp; <a href="docs/releases/6.1.0.md">v6.1.0 更新日志</a>
  &nbsp;·&nbsp; <a href="#动态演示与视频说明">动态演示</a>
  &nbsp;·&nbsp; <a href="#功能详解">功能详解</a>
  &nbsp;·&nbsp; <a href="#支持的平台">支持的平台</a>
  &nbsp;·&nbsp; <a href="#ai-友好维护与从源码构建">源码与 AI 协作</a>
</p>

---

## 开放协作与维护说明（v6.1 起全面开放）

PureLive 现已**全面重新开放功能请求（Feature Request）与 UI/UX 建议**，欢迎所有人类开发者与各类 AI 助手（**DeepSeek、Qwen、Gemini、Codex、Claude** 等，**不设任何模型档位门槛**）共同参与维护与扩展：

- **提交问题与需求**：前往 [Issues](https://github.com/wzgrx/PureLive/issues/new/choose)，提供 5 类清晰表单（[Bug 反馈](https://github.com/wzgrx/PureLive/issues/new?template=1-bug.yml) / [功能需求](https://github.com/wzgrx/PureLive/issues/new?template=2-feature.yml) / [直播平台失效](https://github.com/wzgrx/PureLive/issues/new?template=3-platform.yml) / [界面与交互建议](https://github.com/wzgrx/PureLive/issues/new?template=4-ui-ux.yml) / [翻译与多语言](https://github.com/wzgrx/PureLive/issues/new?template=5-translation.yml)）。
- **面向弱模型 / 轻量 AI 友好的工程架构**：全仓重组为标准英文架构目录，每个包均配有 30 行内 AI 导航卡（`README.md`），提供 4 套零歧义实战配方（新增平台、新增设置项、新增直播间抽屉、新增翻译服务商）与单命令自动化门禁 `bash scripts/gate.sh --all`。
- 详见 [AGENTS.md](AGENTS.md)、[AI 维护指南](docs/guides/AI_MAINTENANCE_GUIDE.md)、[贡献指南](CONTRIBUTING.md) 与 [维护说明](MAINTENANCE.md)。

---

## v6.1.0 核心新特性

1. **实时字幕与主播语音翻译（`packages/live_translate`）**
   - **标准版零膨胀**：严格保持 0 ONNX / 0 离线大模型体积；支持直连 OpenAI 兼容协议（DeepSeek / Qwen / OpenAI / Gemini / 本地 `llama-server` / Ollama）、DeepL、桌面/局域网 `Companion` 中继以及可选离线 `PureLive AI` 扩展能力。
   - **四时间域精准同步**：统一源流 PTS、mpv 时钟、回放定位与本地单调钟，结合轻量 VAD 与静音幻觉门控，支持直播间双语实时字幕、聊天室与醒目留言只读译文注记，以及录制结束原子导出双语 `.srt` 字幕。
   - **安全备份隔离**：翻译配置与 API 密钥采用系统密钥库加密，WebDAV / 局域网同步按 7 类独立域双向隔离，明文密钥永不外泄。
2. **PureLive 设计支柱与 120Hz 交互升级（`packages/live_ui` Pillars）**
   - **透明不压黑流态抽屉**：直播间房间菜单与弹幕抽屉升级为半透明 `<= 60%` 遮罩的非压黑 `LiveFluidSheet` + 单壳层 `LiveSubTrayShell`，边调设置边清晰看画面。
   - **全局灵动岛与 4 秒乐观撤销**：取消关注、删除屏蔽词等高频操作立即响应并弹出顶部灵动岛，支持 4 秒内一键撤销。
   - **三档浏览密度 + 自定义房间快捷槽 + 120Hz 帧预算诊断**：支持画廊 / 平衡 / 紧凑表格三档列表密度、直播间 4–5 颗快捷槽自由编排，以及高级诊断页实时 `FrameTiming` 120Hz 帧率监控卡片。
3. **社区全部 Bug 闭环修复（`#355`–`#360`、`#285`、`#323`、`#332` 与 PR `#346`）**
   - 解决卡顿恢复后弹幕重叠并落地自上而下紧凑填道、长按定住尾随弹幕不叠撞；修复自定义壁纸导致弹幕卡顿及页面转场镂空；修复 Android TV 单按返回触发两次、TV 设置字号不统一、快手 PK 绿屏临时软解切换与表情回退；重绘 Windows 全幅高清系统托盘图标；修复回放跨 PTS 断点时间跳转漂移；隔离手动刷新与后台全量刷新并同步切房关注状态。
4. **代理订阅导入与直播智能优选节点（`packages/live_proxy`）**
   - 支持导入 v2rayN / v2rayNG / Clash / sing-box / SIP008 订阅链接或节点文本，自动发现本机代理并通过 Clash API 实时优选延迟最低、播流最稳的节点；支持 34 平台分流与直播间内快速切点，无需 Android `VpnService`。
5. **全平台 34 站实网巡检、虎牙弹幕与底层框架加固**
   - 新增 OpenCode Go（`DeepSeek 1214` / `deepseek-v4.1-flash-fast`）非思考流式零延迟翻译预设（实测热 TTFT ~544 ms）；加固虎牙弹幕高速备用节点 `wss://cdnws.api.huya.com` 自动轮换与 `subSid != uid` 双群组订阅；修复斗鱼竖屏画质胶囊溢出；增强 `PlaybackSession.retry(refreshFirst: true)` 刷新签名流地址与 `LiveNodeSelector` 原子切点容灾。
6. **全栈工具链升级到最新稳定版**
   - 统一升级至 **Flutter `3.50.4` / Dart `3.14.4` / Gradle `9.9.4` / AGP `9.5.3` / Kotlin `2.5.0` / JDK `27` / Android SDK `37.2`** 及 58 项工作区依赖，同步清理全部历史废弃目录与残留脚本。

---

## 动态演示与视频说明

> 以下动图与高清 MP4 视频均在 **Android 17 真机（Redmi）** 实装 `v6.1.0+6100` Release APK 现场录制（点击视频链接可查看原帧率 MP4）。

<table>
  <tr>
    <td align="center" width="33%" valign="top">
      <img src="docs/media/demos/demo-browse-pillars.gif" width="230" alt="浏览密度与灵动岛交互演示"><br>
      <b>浏览密度 · 灵动岛 · 120Hz 诊断</b><br>
      <sub>画廊/平衡/紧凑浏览、设置导航与全局交互动效</sub><br>
      <a href="docs/media/demos/demo-browse-pillars.mp4">观看高清 MP4 视频</a>
    </td>
    <td align="center" width="33%" valign="top">
      <img src="docs/media/demos/demo-room-fluid-sheet.gif" width="230" alt="直播间流态抽屉与快捷槽演示"><br>
      <b>不压黑流态抽屉 · 快捷槽</b><br>
      <sub>直播间半透明弹幕/房间抽屉与单胶囊清晰度切换</sub><br>
      <a href="docs/media/demos/demo-room-fluid-sheet.mp4">观看高清 MP4 视频</a>
    </td>
    <td align="center" width="33%" valign="top">
      <img src="docs/media/demos/demo-live-translate.gif" width="230" alt="实时字幕与翻译设置演示"><br>
      <b>实时字幕与多引擎翻译</b><br>
      <sub>3 态双语字幕预览、DeepSeek/OpenAI/离线配置与隔离同步</sub><br>
      <a href="docs/media/demos/demo-live-translate.mp4">观看高清 MP4 视频</a>
    </td>
  </tr>
</table>

---

## 核心亮点

<table>
  <tr>
    <td width="33%" valign="top">
      <b>34 个平台 + IPTV</b><br>
      18 个国内平台、16 个海外平台与自定义 IPTV 源和 EPG 节目单，统一的关注、搜索、回放与直播间体验。
    </td>
    <td width="33%" valign="top">
      <b>实时字幕与语音翻译</b><br>
      零 ONNX 标准包、支持 DeepSeek / OpenAI / DeepL / 本地服务与离线扩展，四时间域对齐与双语 `.srt` 录制导出。
    </td>
    <td width="33%" valign="top">
      <b>Forced-Dark 剧场与设计支柱</b><br>
      全屏 100% 强制暗色、半透明不压黑流态抽屉、灵动岛乐观撤销、自定义快捷槽与 120Hz 帧预算监控。
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>28 平台高帧率弹幕</b><br>
      时间计速适配 60–144Hz 屏幕、自上而下紧凑填道、卡顿恢复零叠撞、表情渲染、醒目留言汇总与 3-Tab 屏蔽体系。
    </td>
    <td valign="top">
      <b>稳定录制与录制中心</b><br>
      一键录与开播自动录，FFmpeg 分段防丢合并 MP4，同步导出 `.xml` 弹幕与双语 `.srt` 字幕，托盘与通知实时控录。
    </td>
    <td valign="top">
      <b>多画面、小窗与后台播放</b><br>
      多网格与抗锯齿圆泡叠加、跨应用悬浮小窗、桌面 1px 置顶迷你窗、系统原生画中画、纯音频与定时助眠。
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>4×12 设置与 100% 全局搜索</b><br>
      4 组 12 个高频入口 + 260+ 项实时搜索直达，内置平台账号、WebDAV 7 域隔离备份、局域网同步与 3×3 遥控器。
    </td>
    <td valign="top">
      <b>Android TV 10 英尺原生套件</b><br>
      直播、B 站视频、音乐与壁纸模式，5% Overscan 安全区、`#F1F3F9` 焦点环、6 大类统一字号 TV 设置与单按精准返回。
    </td>
    <td valign="top">
      <b>AI 友好架构与隐私优先</b><br>
      模块化纯 Dart 内核、逐包 AI 导航卡与自动化门禁，零广告零统计，系统密钥库加密，3.x / 4.x / 5.x / 6.0 无缝覆盖升级。
    </td>
  </tr>
</table>

---

## 界面截图

> 覆盖 Android 手机真机、桌面宽屏、多画面全屏与 Android TV 客厅端。

### 手机端（浏览、直播间、抖音竖屏全屏与 4×12 设置）

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-home.jpg" width="230" alt="首页关注"><br><sub>关注首页：清晰卡片、三档密度与磨砂底栏</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-popular.jpg" width="230" alt="热门"><br><sub>热门发现：双列直播卡片与快捷排序/批量关注</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-search.jpg" width="230" alt="全局搜索"><br><sub>2 层精简搜索：全平台与主播模式直切</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-room.jpg" width="230" alt="竖屏直播间"><br><sub>竖屏直播间：合并画质胶囊、2-Tab 聊天与粉丝牌弹幕</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-douyin-fs.jpg" width="230" alt="抖音竖屏全屏"><br><sub>抖音竖屏全屏：右上小窗快捷 + 右下常显完整/沉浸模式</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-settings.jpg" width="230" alt="4x12 设置"><br><sub>4 分组 × 12 入口设置中心与 100% 全局搜索</sub></td>
  </tr>
</table>

### 桌面宽屏、多画面与 Android TV 客厅端

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/media/screenshots/desktop-room.jpg" width="420" alt="桌面宽屏剧场"><br><sub>桌面宽屏剧场：42px 融合顶栏、满幅暗色舞台与 360px 零露缝侧栏</sub></td>
    <td align="center" width="50%"><img src="docs/media/screenshots/desktop-settings.jpg" width="420" alt="桌面双栏设置"><br><sub>桌面双栏设置：248px 一屏零滚动左栏（4 组 12 项）+ 820px 居中右详栏</sub></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/media/screenshots/multiview-fs.jpg" width="420" alt="多画面全屏"><br><sub>多画面暗色全屏：居中悬浮胶囊、合并画质线路与强制暗色换台抽屉</sub></td>
    <td align="center" width="50%"><img src="docs/media/screenshots/tv-home.jpg" width="420" alt="Android TV 首页"><br><sub>Android TV 1080p：5% Overscan 安全区、`#F1F3F9` 焦点环与不裁切侧轨</sub></td>
  </tr>
  <tr>
    <td align="center" colspan="2"><img src="docs/media/screenshots/tv-settings.jpg" width="560" alt="Android TV 6 大类设置"><br><sub>Android TV 专属 6 大类两栏暗色设置（统一 TV 字阶与遥控器焦点适配）</sub></td>
  </tr>
</table>

---

## 功能详解

### 看直播与回放
- **五形态自适应直播间**：手机竖屏、抖音竖屏全屏、手机横屏分屏、真横屏全屏与桌面/iPad 宽屏共享统一层位契约；全屏状态下 17 类抽屉与弹窗 100% 强制暗色。
- **不压黑流态抽屉与自由快捷槽**：全屏打开房间菜单或弹幕设置时背景不再黑屏遮挡，可在设置中自由定制 4–5 颗直播间高频快捷按钮；画质与线路默认合并为单颗磨砂胶囊（桌面端可选拆双胶囊）。
- **公开回放与缓存回看**：支持虎牙/斗鱼/SOOP/CHZZK 公开回放、0.25–4× 倍速与跨 PTS 断点单调准确拖动，支持不重建播放器的丝滑切流与断流自动恢复。

### 实时字幕与多引擎语音翻译
- **多源音频与字幕管线**：自动优先消费流内原生字幕轨，无原生字幕时支持零拷贝 FLV/HLS 音频分流、轻量本地 VAD 与静音幻觉门控，不阻塞播放渲染。
- **灵活引擎选择**：内置 OpenAI 兼容协议预设（DeepSeek / Qwen / OpenAI / Gemini / 本地 `llama-server` / Ollama）、DeepL、桌面 `Companion` 算力中继以及面向离线推理的 `PureLive AI` 扩展接口。
- **双语渲染与导出**：直播间统一 `SubtitleRenderOwner` 防双重渲染，聊天与醒目留言支持只读译文注记，多画面独占语音租约避免并发混乱，录制任务可原子生成同步双语 `.srt`。

### 弹幕、屏蔽与本地互动
- **28 平台高帧率弹幕 + 11 平台醒目留言**：时间计速适配 60–144Hz 屏幕，自上而下紧凑分配轨道，卡顿恢复与长按定住尾随弹幕全程零重叠；支持表情图片渲染与 Unicode 安全回退。
- **3-Tab 弹幕抽屉**：常用外观（含实时预览与 6 核滑条）、屏蔽与矢量标星（正则/属性/相似度过滤）、高级折叠设置清晰分层。

### 录制、多画面、小窗与 IPTV
- **录制中心**：一键录与开播自动录，FFmpeg 分段合并 MP4，同步写入 `.xml` 弹幕与双语 `.srt`，支持录制态高辨识度桌面托盘图标与空间上限自动清理。
- **多画面工作台**：多网格与抗锯齿圆泡叠加布局，单格独立画质/线路/音量/静音与 2 签实时预览配置。
- **全平台小窗、画中画与 IPTV**：应用内/跨应用悬浮小窗、桌面 1px 细边迷你窗、系统原生画中画，以及多源 IPTV 订阅、分组、EPG 与时移回看。

### 4×12 设置、同步与 Android TV
- **4 分组 × 12 入口设置中心**：覆盖外观与主题、导航与布局、播放与解码、弹幕与屏蔽、实时翻译、录制设置、平台账号、平台与刷新、IPTV 直播源、备份与同步、遥控与投屏、通用与更新，260+ 设置项支持 100% 搜索直达。
- **隐私与 7 域隔离同步**：Cookie 与翻译 API 密钥由系统密钥库加密，支持本地导出、WebDAV 云同步、局域网设备同步与 3×3 局域网遥控器。
- **Android TV 10 英尺套件**：统一 `960×540` 坐标系与 5% 安全区、统一 TV 设置字阶、修复按键双触发返回、支持单房临时软解切换与懒加载分页，同包整合直播、视频、音乐与壁纸模式。

---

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

在中国大陆访问海外平台一般需要代理，可以在「设置 → 通用与网络 → 自定义网络代理」里设置。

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

说明：没有弹幕的平台通常不提供公开聊天接口或需特殊签名；小红书和微博直播仅支持按单场直播关注。平台接口时常变化，遇到失效欢迎通过 [直播平台失效模板](https://github.com/wzgrx/PureLive/issues/new?template=3-platform.yml) 反馈。

---

## 下载与安装

前往 [Releases](https://github.com/wzgrx/PureLive/releases) 下载对应平台安装包（附 `SHA256SUMS.txt` 校验）：

| 平台 | 系统要求 | 安装包 |
|---|---|---|
| **Android 手机 / 平板** | Android 8.0 及以上 | `…-android-arm64-v8a-release.apk`（主流首选）；旧设备 `armeabi-v7a`、模拟器 `x86_64`、全架构 `universal` |
| **Android TV / 电视盒子** | Android 8.0 及以上 | 与手机共用同一 APK，自动进入电视遥控器界面（也可在「设置 → 外观与主题 → 界面模式」切换） |
| **Windows** | Windows 10 / 11（64 位） | `…-windows-x64-setup.exe`（安装版）或 `…-windows-x64-portable.zip`（便携版，数据位于同级 `UserData`） |
| **Linux** | x86_64，GTK 3、OpenGL；glibc >= 2.38 | `…-linux-x64.tar.gz`：解压后运行 `pure_live` |
| **macOS** | macOS 12 及以上（Intel / Apple Silicon） | `…-macos-universal.dmg`（Apple CI 自动构建，首次打开请在「隐私与安全性」点击仍要打开） |
| **iPhone / iPad** | iOS / iPadOS 15 及以上 | `…-ios-unsigned.ipa`（AltStore / SideStore 自签）或 `…-ios-trollstore.ipa` |

> - **原地升级**：从 3.x / 4.x / 5.x / 6.0 直接覆盖安装即可保留全部关注、设置、账号与历史，**请勿先卸载**；升级前建议先在「设置 → 备份与同步」导出一份本地备份。
> - Linux 游客网页能力可选安装 `libwebkit2gtk-4.1-0`，文件选择依赖桌面 D-Bus 与 `xdg-desktop-portal`。

---

## AI 友好维护与从源码构建

### 构建工具链（唯一真源：[`toolchain.env`](toolchain.env)）

| 组件 | 版本 |
|---|---|
| Flutter / Dart | **3.50.4** / **3.14.4** |
| Gradle / AGP / Kotlin | **9.9.4** / **9.5.3** / **2.5.0** |
| JDK / Android SDK / NDK / CMake | **27** (`27.0.1.1+4`) / **37.2** / **30.0.16248370** / **4.1.2** |
| 桌面编译与打包 | Linux Clang 23.1.6 / Windows VS 18.12.1 + Inno Setup 7.1.1 / Apple Xcode 27.2 |
| 媒体核心 | `libmpv 0.42.0` + `FFmpeg 9.1` |

```bash
git clone https://github.com/wzgrx/PureLive.git
cd PureLive

# 1. 准备 toolchain.env 对应版本的 Flutter、JDK 27 与 Android SDK
export FLUTTER_ROOT="$HOME/tools/flutter-sdk/3.50.4"
export JAVA_HOME="$HOME/tools/jdk-27"
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$FLUTTER_ROOT/bin:$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
python3 tools/flutter_sdk/prepare.py --apply --bootstrap-tests --sdk "$FLUTTER_ROOT"

# 2. 获取录制用 FFmpeg 原生包（缓存于 ~/.cache/pure_live/ffmpeg_kit，后续可离线构建）
bash tools/ffmpeg_kit/fetch.sh android

# 3. 安装工作区依赖并运行完整门禁
flutter pub get
bash scripts/gate.sh --all

# 4. 构建 Android ARM64 Release APK
cd apps/pure_live
flutter build apk --release --target-platform android-arm64
```

- **Windows 打包**：`pwsh tools/release/package_windows.ps1`
- **Linux 打包**：`bash tools/release/package_linux.sh`
- **完整开发与发布说明**：见 [DEVELOPMENT.md](docs/guides/DEVELOPMENT.md) 与 [RELEASE_PROCESS.md](docs/guides/RELEASE_PROCESS.md)。

### 仓库结构（为人类与弱模型 AI 零迷路设计）

内核全部为可独立单测的纯 Dart 包，依赖严格自顶向下并由 `tools/gate/check_deps.py` 强制校验；每个子包均配有 30 行内 AI 导航卡（`README.md`）：

```text
apps/pure_live/          Flutter 主应用（页面、路由、Android/Windows/Linux/macOS/iOS 原生外壳、TV 界面）
packages/
  live_ui/               设计系统、令牌、图标、三态主题与 PureLive 设计支柱组件（pillars/）
  live_player/           基于 media_kit（mpv）的播放器绑定与字幕桥接
  live_media/            取流管线、本地中继、播放恢复与零拷贝音频分流钩子
  live_translate/        纯 Dart 实时字幕与语音翻译核心（0 ONNX、OpenCode Go DeepSeek 流式低延迟、4 时间域、VAD、SRT）
  live_proxy/            纯 Dart 代理订阅解析（v2ray/Clash/sing-box）、本机发现与直播流感知自动优选节点
  live_record/           FFmpeg 分段录制、合并、断线续录、弹幕 XML 与双语 SRT 导出
  live_danmaku/          28 平台弹幕连接、解码、排序与过滤
  live_iptv/             网络电视播放列表、EPG 解析与同步
  live_cast/             DLNA 投屏
  live_store/            SQLite（drift）、设置持久化、加密凭证、7 域隔离备份与历史迁移
  live_core/             核心数据模型、统一契约与 34 平台适配器
  live_net/              HTTP、WebSocket、自定义代理与 Brotli 解码
  live_vod/              哔哩哔哩点播与音乐内核（TV 视频/音乐模式）
scripts/gate.sh          一键门禁入口（支持 --quick / --all / --pkg）
tools/                   CI 卫生检查、设计支柱检查、依赖方向检查、构建与发版脚本
docs/
  README.md              文档总目录
  architecture/          系统架构、设计支柱、翻译架构、仓库模块地图
  guides/                AI 维护指南（含 DeepSeek 等 4 套实战配方）、开发指南、发版流程
  media/                 横幅、真机动态演示（GIF/MP4）与多端截图
  releases/              历史版本记录（CHANGELOG.md、v4.x–6.1.0）
```

> **使用 DeepSeek / Qwen / 任意 AI 协助开发时**：只需让 AI 先读取 [`AGENTS.md`](AGENTS.md) → [`docs/guides/AI_MAINTENANCE_GUIDE.md`](docs/guides/AI_MAINTENANCE_GUIDE.md) → 目标子包的 `README.md`，修改后执行 `bash scripts/gate.sh --quick`（提交前执行 `bash scripts/gate.sh --all`），即可安全完成功能新增或缺陷修复。

---

## 历史版本演进

完整版本变更记录已整理归档至 [`docs/releases/CHANGELOG.md`](docs/releases/CHANGELOG.md) 以及逐版说明（[`6.1.0.md`](docs/releases/6.1.0.md)、[`6.0.0.md`](docs/releases/6.0.0.md)、[`5.8.0.md`](docs/releases/5.8.0.md) 等）。

---

## 反馈与参与

- **Bug 反馈与功能请求**：前往 [Issues](https://github.com/wzgrx/PureLive/issues/new/choose) 选择对应模板即可提交，功能需求与 UI 建议全面开放。
- **提交 Pull Request**：不限人类手写或 AI 辅助，不设模型门槛；请遵循 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [PR 模板](.github/PULL_REQUEST_TEMPLATE.md) 并确保 `bash scripts/gate.sh --all` 通过。
- **安全漏洞**：请勿公开提 Issue，通过 [Security Advisory](https://github.com/wzgrx/PureLive/security/advisories/new) 私密报告（见 [SECURITY.md](SECURITY.md)）。

## 开源许可

本项目以 [GNU Affero General Public License v3.0（AGPL-3.0）](LICENSE) 发布。你可以自由地使用、学习、修改和分发；如果分发修改后的版本，或者把修改后的版本作为网络服务提供给别人使用，需要以同样的许可证公开完整的源代码，并保留原有的版权和许可声明。本软件不附带任何担保。

应用用到的第三方组件按各自的许可证使用，可以在应用的「设置 → 关于与更新」中查看。

本项目源自 [liuchuancong/pure_live](https://github.com/liuchuancong/pure_live)（同为 AGPL-3.0），感谢原作者与所有贡献者。5.0.0 起在 [wzgrx/PureLive](https://github.com/wzgrx/PureLive) 独立维护，早期提交历史保留在 [wzgrx/pure_live](https://github.com/wzgrx/pure_live)。

## 免责声明

- 纯粹直播只是一个播放工具，本身不提供任何直播内容，也不在任何服务器上存储或转发直播内容。直播画面、弹幕、封面等内容的版权归各直播平台和主播所有。
- 录制内容与翻译字幕仅保存在你自己的设备上，请仅用于个人观看，尊重主播与平台的合法权益。
- 本项目仅用于学习与技术交流。请遵守当地法律法规与各平台用户协议。
- 各平台的名称与商标归其所有者所有，本项目与这些平台没有任何关联。
