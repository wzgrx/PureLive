<p align="center">
  <img src="docs/media/banner.jpg" alt="纯粹直播 Pure Live" width="100%">
</p>

<h1 align="center">纯粹直播 Pure Live</h1>

<p align="center"><b>简体中文</b> · <a href="README.en.md">English</a></p>

<p align="center">
  一个应用看遍 34 个海内外直播平台和网络电视。<br>
  弹幕、本机离线实时翻译、内置代理订阅选优、录制、多画面、小窗和后台播放，不用注册，没有广告，开源免费。
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="最新版本" src="https://img.shields.io/github/v/release/wzgrx/PureLive?include_prereleases&label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC&color=2e6fe0"></a>
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="下载次数" src="https://img.shields.io/github/downloads/wzgrx/PureLive/total?label=%E4%B8%8B%E8%BD%BD&color=2e6fe0"></a>
  <a href="LICENSE"><img alt="许可证" src="https://img.shields.io/github/license/wzgrx/PureLive?label=%E8%AE%B8%E5%8F%AF%E8%AF%81&color=555"></a>
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases/latest"><b>下载 6.1.8 正式版</b></a>
  &nbsp;·&nbsp; <a href="docs/releases/6.1.8.md">更新说明</a>
  &nbsp;·&nbsp; <a href="#亮点">亮点</a>
  &nbsp;·&nbsp; <a href="#截图与真机演示">截图与演示</a>
  &nbsp;·&nbsp; <a href="#功能详解">功能详解</a>
  &nbsp;·&nbsp; <a href="#支持的平台">支持的平台</a>
  &nbsp;·&nbsp; <a href="#下载和安装">安装</a>
  &nbsp;·&nbsp; <a href="#从源码构建">从源码构建</a>
  &nbsp;·&nbsp; <a href="#路线图">路线图</a>
</p>

---

## 当前维护方向

- **维护者**：`wzgrx`（项目负责人） · **Google Neon**（架构设计、跨端 UI/UX 与真机实测验收） · **GPT 6.3 Astra**（底层核心实现、并发代码审计与收口终审）

欢迎提交 Bug 反馈、功能需求和改进建议，不要求先提供 PR；同样欢迎人类开发者和各类 AI 助手按仓库规范参与协作，不设任何模型档位门槛。稳定性、画质与播放恢复、跨端体验和实机长稳验收始终优先，详见 [维护方针](MAINTENANCE.md) 和 [贡献规范](CONTRIBUTING.md)。

纯粹直播是一个第三方全平台直播聚合应用：把哔哩哔哩、斗鱼、虎牙、抖音、快手、小红书等国内平台，和 Twitch、YouTube、CHZZK、SOOP、Kick 等海外平台的直播放进同一个应用里看，再加上你自己导入的网络电视（IPTV）频道。关注、弹幕、实时语音/弹幕翻译、代理分流、录制、多画面和回放都在一处完成，不需要为每个平台各装一个 App。

- **4.0 – 5.x 架构重塑**：从 4.0 起，网络层、34 平台适配器、弹幕、播放（统一为 `libmpv`）、录制（FFmpeg）、存储（SQLite）和全部界面彻底重写，推出 Android 手机/平板、Android 电视、Windows、Linux、macOS 与 iOS/iPadOS 全端客户端，补齐 8 平台官方登录、15 种界面语言、无级缩放小窗、多画面、公开回放、WebDAV 与局域网同步。
- **6.0 现代原生媒体中心重塑**：全端完成 Wave 0–3 界面重构，引入 120Hz 帧预算、不压黑半屏透视抽屉、底部悬浮胶囊导航、OLED 纯黑与影院强制深色保护、合并清晰度/线路单胶囊，以及 4 分组 × 12 入口的清爽设置目录。
- **6.1.3 – 6.1.8 TV 遥控器全链路焦点闭环、Windows 一键安装更新、实时更新源防陈旧缓存、专精 MT 协议、系统代理与全端 Kick 支持**：完善 Android TV「发现新版本 / 下载待安装」全弹窗白色焦点框与分层左右直达（#398）、「局域网遥控」输入框两阶段无阻断浏览（#399）、竖屏电视直播间侧边抽屉封闭焦点边界（#400），统一「实时字幕与翻译」焦点环与两阶段滑块（#393）及「版本更新」线性焦点链（#396），Windows Release 双发 Inno Setup `setup.exe` 与 `portable.zip`（#394），在线更新并发接入官方 `/releases/latest` 实时源与自动 CDN 刷新（#395），弹幕字形 GPU 位图烘焙缓存大幅降低光栅化开销（PR #397）；连同云端专精 MT 纯净协议（#391）、「跟随系统代理」（#389）、局域网增量合并同步（#390）、Apple/Linux 全端开放 Kick（#392）及四层语音字幕优先抢占调度（#388）（91 项依赖全部最新）。详见 [更新历史](docs/releases/CHANGELOG.md) 与 [6.1.8 更新说明](docs/releases/6.1.8.md)。

> 从 5.0.0 起项目在独立仓库 [wzgrx/PureLive](https://github.com/wzgrx/PureLive) 持续维护；Android 正式版与测试版沿用与 5.8 / 5.9 / 6.0 完全一致的发布签名证书，支持老版本直接无损覆盖安装，所有关注、设置、历史和本地录像均完整保留。

## 亮点

<table>
  <tr>
    <td width="33%" valign="top">
      <b>34 个平台加网络电视</b><br>
      18 个国内平台、16 个海外平台，另有自己导入的 IPTV 频道和节目单；统一的关注、搜索、分区、回放和直播间。
    </td>
    <td width="33%" valign="top">
      <b>本机离线实时翻译</b><br>
      支持主播语音实时转写、原生 CC 字幕与弹幕/醒目留言翻译；本机离线、云端 API（DeepSeek / OpenAI / DeepL）与局域网主机三模式切换，四分区独立控制。
    </td>
    <td width="33%" valign="top">
      <b>内置独立代理与订阅选优</b><br>
      直接导入 v2ray / Clash / sing-box 订阅链接或剪贴板，Android ARM64、Windows x64 和 Linux x64 内置 sing-box 核心不依赖外部 VPN 即可看海外直播，按地区分流自动选最快节点。
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>现代克制的 120Hz 直播间</b><br>
      竖屏、横屏全屏、9:16 竖屏影院和平板分栏各自排版；半屏不压黑抽屉、合并画质/线路胶囊、顶栏直观显示延迟并支持房内一键调节。
    </td>
    <td valign="top">
      <b>29+ 平台高帧率弹幕</b><br>
      每帧实测矩形尾缘防碰撞、自顶向下紧凑填道；60 到 144 赫兹屏幕同等顺滑，支持表情图、粉丝牌、长按暂停、正则屏蔽与多语黑话词库。
    </td>
    <td valign="top">
      <b>录制、回放与双语字幕导出</b><br>
      FFmpeg 9.1 分段无损录制、断线续录、开播自动录，同步导出弹幕 `.xml` 与对齐录制起点（`00:00:00`）的双语 `.srt` 字幕；支持 5 平台公开回放与倍速拖动。
    </td>
  </tr>
  <tr>
    <td valign="top">
      <b>多画面、小窗翻译与后台播放</b><br>
      1×1 / 1×2 / 2×2 / 1+3 多画面同看与独立选声；应用内悬浮窗、系统浮窗、系统画中画与桌面小窗全支持实时翻译弹幕与迷你字幕，兼顾纯音频后台播放与定时关闭。
    </td>
    <td valign="top">
      <b>数据在你手里，7 类凭据隔离</b><br>
      无需注册，无广告无统计；账号 Cookie、API Key、代理订阅与离线模型均仅存本机加密库，默认彻底排除出 WebDAV 与局域网配置同步。
    </td>
    <td valign="top">
      <b>统一签名无损覆盖升级</b><br>
      Android 沿用 5.8 / 5.9 / 6.0 统一签名直接覆盖安装；3.x / 4.x 升级首次启动自动迁移关注、历史、分组、屏蔽词、录制任务与 IPTV 列表。
    </td>
  </tr>
</table>

## 截图与真机演示

> 以下动图与截图展示 **Redmi 真机与桌面/TV 界面**，各端实测范围见[路线图](#路线图)；直播封面、主播语音、字幕与弹幕来自录制当时的真实在播直播间。

### 真机交互动图演示

<table>
  <tr>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-browse-pillars.gif" width="240" alt="首页浏览与悬浮导航演示"><br>
      <b>首页浏览 · 悬浮胶囊导航 · 120Hz</b><br>
      <sub>关注、热门、分区无缝切换与阻尼过渡 · <a href="docs/media/demos/demo-browse-pillars.mp4">完整 MP4</a></sub>
    </td>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-room-fluid-sheet.gif" width="240" alt="直播间弹幕与半屏抽屉演示"><br>
      <b>直播间 · 实时弹幕 · 不压黑半屏抽屉</b><br>
      <sub>虎牙实时播放与弹幕，半屏托盘不遮挡上半屏画面 · <a href="docs/media/demos/demo-room-fluid-sheet.mp4">完整 MP4</a></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-proxy-subscriptions.gif" width="240" alt="代理订阅导入与节点测速选优演示"><br>
      <b>VPN / 代理订阅 · 逐节点实测选优</b><br>
      <sub>v2ray / Clash 订阅导入、真实延迟测速与分地区路由 · <a href="docs/media/demos/demo-proxy-subscriptions.mp4">完整 MP4</a></sub>
    </td>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-live-translate.gif" width="240" alt="实时翻译与本机离线模型管理演示"><br>
      <b>实时字幕 · 分级离线模型 · 真机试译</b><br>
      <sub>固定实时预览、本机离线模型管理、云端与局域网主机 · <a href="docs/media/demos/demo-live-translate.mp4">完整 MP4</a></sub>
    </td>
  </tr>
</table>

### 实时翻译、直播间与录制中心（v6.1.1 实机）

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-translate-live.jpg" width="240" alt="YouTube 实时双语字幕与聊天翻译"><br><sub>竖屏实时翻译：主播双语语音字幕 + 100% 聊天双语 + 顶栏 VPN/翻译直调</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-douyin-fs.jpg" width="240" alt="抖音竖屏全屏"><br><sub>竖屏全屏影院：沉浸背景 / 完整画面与右上角快捷入口</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-recorder-srt.jpg" width="240" alt="录制中心与双语字幕导出"><br><sub>录制中心：已保存录像卡片与一键独立生成双语 `.srt`</sub></td>
  </tr>
  <tr>
    <td align="center" colspan="3"><img src="docs/media/screenshots/land-chzzk-translate.jpg" width="760" alt="横屏 CHZZK 韩语实况与右侧实时译文"><br><sub>横屏分栏与跨房隔离：CHZZK 韩语直播实时韩译中，直播间切房零串味</sub></td>
  </tr>
</table>

### 首页、搜索、设置、桌面端、多画面与电视界面

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-home.jpg" width="220" alt="关注首页"><br><sub>关注：已开播、录播、未开播分组与按平台筛选</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-popular.jpg" width="220" alt="热门"><br><sub>热门：按平台浏览推荐，支持三档浏览密度</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-search.jpg" width="220" alt="搜索"><br><sub>搜索：聚合搜索所有平台与本机 IPTV 频道</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-room.jpg" width="220" alt="竖屏直播间"><br><sub>竖屏直播间：清晰度/线路单胶囊与弹幕面板</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-settings.jpg" width="220" alt="设置"><br><sub>设置：4 分组 × 12 入口，含字幕翻译与代理订阅直达</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/desktop-settings.jpg" width="240" alt="桌面设置"><br><sub>宽屏/桌面端分栏设置</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/desktop-room.jpg" width="240" alt="桌面直播间"><br><sub>桌面端直播间</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/multiview-fs.jpg" width="240" alt="多画面同看"><br><sub>多画面：四格同播与独立切声</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/tv-home.jpg" width="240" alt="电视界面"><br><sub>Android TV：遥控器 D-Pad 远场界面</sub></td>
  </tr>
</table>

## 功能详解

### 看直播

- **三个入口**：关注、热门（按平台浏览推荐）、分区；平台的显示、顺序、三档浏览密度和首选平台都能自己调。
- **清晰度和线路**：WLAN 和移动数据分别设置默认清晰度；画质与线路默认合并为一颗清爽胶囊（桌面设置可拆为双胶囊），切换时旧画面继续播，新画面接上再切换，不重建播放器。
- **自动恢复**：断流后自动重连，必要时先刷新过期签名播放地址、换线路或切换软解；状态写清未开播、封禁、轮播、需要登录、地区限制与下一步操作。未开播房间每 60 秒轮询一次，开播后自动起播。
- **手势与竖屏全屏**：单击显示控制层，双击全屏；左半屏调亮度，右半屏调音量；抖音/小红书等竖屏流支持竖屏全屏影院模式（完整画面 / 沉浸背景 / 小窗快捷），方向选择按直播间记住。
- **更多**：纯音频、自动助眠、定时关闭、按直播间记住音量与音量增强、画面比例、DLNA 投屏、获取直链、分享直播间、房间快捷槽自定义排序，以及外接键盘快捷键。

### 实时字幕与语音翻译

- **[Cat 1–4 实时翻译](docs/architecture/TRANSLATION_ARCHITECTURE.md)** 支持本机离线、局域网主机和云端 API。
  - **语音检测与识别**　内置 `Silero VAD v6.3`（MIT）检测语音。`X-ASR 480ms` 支持中英流式识别，普通话可回退至 `Paraformer`。轻量英语模型 `Peel Listen 1`（44/68 MB）支持热词。
  - **自动选语种**　`TinyLID v10`（3.7 MB）可识别 78 种语言并自动选择识别器。`TinyASR v10`（Apache-2.0）通过 `purelive_tinyasr` Rust FFI 加载 11 个语言包，每个 30–38 MB。
  - **其他识别模型**　可选 `SenseVoice Small`、`Parakeet TDT 110M / 0.6B v3`、`Nemotron 0.6B EN` 或 `Dolphin Small CTC`，可用 `CT-Transformer` 补标点。
  - **本机翻译**　Android ARM64、Windows x64 和 Linux x64 内置 `purelive_llama`，可运行 `Tencent Hy-MT3 1.8B Q4_K_M`（Apache-2.0，102 种语言），国内可从 ModelScope 直连下载权重。Android 可用 `ML Kit` 快速预览，iOS、iPadOS 和 macOS 可用 Apple 原生翻译。
  - **桌面与云端**　桌面端可通过内置 Desktop Companion 主机、本地 `llama-server` 或 Ollama 运行 `Hy-MT3 7B / 30B-A3B`。云端自备密钥（BYOK）支持 OpenCode Go（`DeepSeek 1214`）、OpenAI / Whisper 和 DeepL。
  - **局域网连接**　手机通过 HTTPS、TLS SHA-256 指纹校验和配对密钥连接主机。云端 API 支持测速及单场和每日预算限制。
- **四分区完全独立控制**：竖屏主播语音区、竖屏聊天与醒目留言区、横屏飘屏弹幕区、横屏主播语音区，4 个区域各自独立支持 **仅原文 / 仅译文 / 双语（译在上或原在上）**，横竖屏切换与跨房切台互不串扰。
- **舒适断句、样式定制与黑话词库**：提供 `极速 / 均衡 / 精准` 三档推理、`-3.0s ~ +3.0s` 时间偏移、原生 CC 字幕优先、歌回纯音乐抗幻觉过滤；设置页顶部常驻**固定实时预览画布**，可实时调节字体、字号、颜色、底衬透明度、描边与发光特效；内置中/日/韩/英直播黑话词库与分房间术语表（支持表情过滤与 JSON 导入导出）。

### 内置代理与 VPN 订阅选优

- **三种直观代理模式**：**内置订阅独立代理**（Android ARM64、Windows x64 和 Linux x64 内置 `sing-box` 核心，导入订阅后关闭外部 VPN 也能直接看海外直播）、**跟随系统已开 VPN / 本机代理接管**（自动发现 v2rayNG `:10808/:10809`、Clash/Mihomo `:7897/:7890`、sing-box `:2080`）、**直连**。
- **高容错订阅解析**：支持 `v2rayNG` / `v2rayN`（Base64 / 明文 URI / `sub://` / Xray JSON）、`Clash` / `Mihomo` YAML、`sing-box` JSON 与 SIP008，从订阅链接或剪贴板直接导入。
- **智能分流与房内直调**：内置国内直连、全球、日本、韩国、台港澳东南亚分流桶，自动按实测延迟与吞吐选出最佳节点；在直播间弹幕顶栏直接显示代理延迟徽章，点开半屏即可切节点、测速或切换模式，失败界面不再空白无入口。

### 弹幕与本地互动

- **29+ 平台实时弹幕**：含虎牙高速备用节点自动轮换与双群组订阅、斗鱼/B站/YouTube/Twitch/CHZZK/小红书/网易CC 原生游客弹幕；11 平台醒目留言单独分页展示。
- **零重叠高帧率排版**：每帧按实测矩形尾缘分配轨道、自顶向下紧凑填道；按时间计速，60–144 Hz 屏幕表现一致；支持官方表情图、粉丝牌、长按单条暂停防追尾、关键词/正则/用户屏蔽、相似弹幕合并，以及仅存本机的本地互动弹幕。

### 录制、回放与双语字幕

- **无损录制与续录**：FFmpeg 9.1 分段录制并自动合成 MP4，断线退避重连不丢已录片段，应用重启后自动恢复任务；支持一键立即录与开播自动录。
- **同步字幕导出**：录制同时可保存同名弹幕 `.xml`，并可在录制中心一键独立生成双语 `.bilingual.srt` / `.<语言标签>.srt` / `.original.srt`，时间戳自动归零对齐录制起点（`00:00:00`）。
- **直播回放与公开视频**：支持 B站、斗鱼、虎牙、CHZZK、SOOP 公开回放及 6 平台公开视频目录，沿用原直播间横竖屏与小窗，支持 `0.25× – 4×` 倍速、单调进度保护拖动与断点续看。

### 关注、搜索、分区与多画面

- **关注与开播提醒**：按已开播、录播、未开播分组，支持按平台与自建标签筛选；开启开播提醒后按主播单独通知，支持关注列表自动换台。
- **全站聚合搜索**：一次搜遍所有平台与本机 IPTV，支持粘贴链接/分享口令直达、应用内网页搜索识别直播间、分区浏览与关注分区。
- **多画面同看**：`1×1`、`1×2`、`2×2`、`1+3` 四种布局，每格独立选清晰度、线路、音量与弹幕，支持跨地区代理桶同时混播与单路焦点语音翻译租约控制。

### 网络电视（IPTV）、电视界面、小窗与后台

- **IPTV**：导入网络或本地 M3U / TXT 列表（自动清洗 `Undefined` 等占位分组名）与 XML / GZ / JSON 节目单，定时自动同步，支持自定义请求头与频道回看。
- **Android TV**：与手机共用同一个 APK，在电视上自动切入遥控器 D-Pad 远场界面，含直播、视频（B站点播）、音乐三模式、自定义壁纸与手机扫码输入。
- **小窗、画中画与后台**：应用内外一体无级缩放小窗、贴边收起、系统画中画、锁屏媒体控制、纯音频后台播放，以及后台 45 秒自动断路器释放语音翻译热负载。

### 备份恢复、账号登录、外观与隐私

- **账号与多端同步**：支持 B站、斗鱼（自动续期）、虎牙、抖音、快手、YY、网易CC、Twitch、SOOP 官方登录或 Cookie；支持本地完整备份、WebDAV 备份与局域网扫码设备同步（兼容恢复 3.x 备份）。
- **外观与语言**：浅色 / 深色 / OLED 纯黑、动态取色、液态玻璃底栏、阻尼回弹与弹簧转场、15 种界面语言，设置按 4 分组 × 12 入口清晰排布并支持关键词搜索。
- **零收集与凭据隔离**：无需注册账号、无广告无统计、无自建服务器；账号 Cookie、WebDAV 密码、翻译 API Key、代理订阅和离线模型均加密保存在本机（Android Keystore / Windows DPAPI），默认严格排除出 WebDAV 与局域网同步，日志导出自动脱敏。

## 设计和性能

- **统一交互骨架**：半屏不压黑透视抽屉（`LiveFluidSheet`）、单壳多页子托盘（`LiveSubTrayShell`）、顶部灵动浮岛与 4 秒乐观撤回、全状态清晰说明与宽度自适应布局。
- **播放与渲染**：基于自维护 `media_kit`（`libmpv 0.42.0` + `FFmpeg 9.1`），切清晰度与线路不重建播放器；飞行弹幕按显示尺寸缓存图片、仅描边不模糊；状态变更局部刷新；`Drift SQLite` 事务按行落盘。
- **端侧推理与代理**：`sing-box`、`purelive_llama`、`purelive_tinyasr` 与 `sherpa-onnx` 均运行在独立后台 Isolate / 原生线程，不阻塞 120Hz UI 主线程，退后台自动触发断路器降温降耗。

## 支持的平台

一共 **34 个直播平台**，另加 **网络电视（IPTV）**。

### 国内平台（18 个，默认直连）

| 平台 | 播放 | 弹幕 | 搜索 | 分区 | 登录 |
|---|:---:|:---:|---|:---:|---|
| 哔哩哔哩 | 支持 | 支持 | 含未开播、主播 | 支持 | 扫码、网页、Cookie |
| 斗鱼 | 支持 | 支持 | 含未开播、主播 | 支持 | 官方登录、Cookie（自动续期） |
| 虎牙 | 支持 | 支持 | 直播中、主播 | 支持 | 官方登录、Cookie |
| 抖音 | 支持 | 支持 | 直播中 | 支持 | 官方登录、Cookie |
| 快手 | 支持 | 支持 | 含未开播、主播 | 支持 | 官方登录、Cookie |
| YY | 支持 | 支持 | 直播中、主播 | 支持 | 官方登录、Cookie |
| 网易CC | 支持 | 支持 | 含未开播、主播 | 支持 | 官方登录、Cookie |
| AcFun 直播 | 支持 | 支持 | 含未开播、主播 | 支持 | — |
| 猫耳 FM | 支持 | 支持 | 含未开播 | 支持 | — |
| 映客 | 支持 | — | 推荐内筛选 | 支持 | — |
| 克拉克拉 | 支持 | 支持 | 含未开播 | 支持 | — |
| 小红书 | 支持 | 支持 | 游客分类、房间号、分享链 | 支持 | — |
| 微博直播 | 支持 | — | 按房间号 | 支持 | — |
| 京东直播 | 支持 | 支持 | 含未开播 | 支持 | — |
| 酷狗直播 | 支持 | 支持 | 含未开播 | 支持 | — |
| 百度直播 | 支持 | 支持 | 按房间号 | 支持 | — |
| 六间房直播 | 支持 | 支持 | 含未开播 | 支持 | — |
| LOOK 直播 | 支持 | 支持 | 按房间号 | 支持 | — |

### 海外平台（16 个，支持内置代理智能选优）

在中国大陆访问海外平台一般需要代理，可在「设置 → 代理订阅」导入订阅（Android ARM64、Windows x64 和 Linux x64 可直接由应用内置 `sing-box` 接管，无需常开外部 VPN）。

| 平台 | 播放 | 弹幕 | 搜索 | 分区 | 登录 |
|---|:---:|:---:|---|:---:|---|
| Twitch | 支持 | 支持 | 含未开播 | 支持 | 官方登录、Cookie |
| SOOP | 支持 | 支持 | 直播中 | 支持 | 官方登录、Cookie |
| YouTube Live | 支持 | 支持 | 直播中 | — | — |
| TikTok LIVE | 支持 | — | 按频道（受上游签名风控影响） | — | — |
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

说明：个别海外平台存在上游账号登录、地区锁或签名风控，界面会如实提示且不崩溃；小红书与微博直播仅保留单场直播关注。遇到平台接口变更欢迎前往 [Issues](https://github.com/wzgrx/PureLive/issues) 反馈。

## 下载和安装

前往 [Releases](https://github.com/wzgrx/PureLive/releases) 下载对应平台安装包：

| 平台 | 系统要求 | 安装包 |
|---|---|---|
| **Android 手机和平板** | Android 8.0 及以上 | 推荐 `…-android-arm64-v8a-release.apk`（含 `sing-box`、TinyASR 与 Hy-MT3 推理引擎），旧款 32 位设备选 `armeabi-v7a` |
| **Android 电视、电视盒子** | Android 8.0 及以上 | 与手机同一份 APK，电视上自动切换遥控器界面（亦可在 设置 → 外观 → 界面模式 手动切换） |
| **Windows** | Windows 10 / 11（64 位） | `…-windows-x64-portable.zip`（便携版解压即用，数据保存在程序旁 `UserData`） |
| **Linux** | x86_64，GTK 3 / OpenGL；glibc ≥ 2.38 | `…-linux-x64.tar.gz`（解压运行 `./pure_live`，内附桌面快捷方式说明） |
| **macOS** | macOS 12 及以上（Intel / Apple Silicon） | `…-macos-universal.dmg`（未苹果公证，首次打开请在 系统设置 → 隐私与安全性 点「仍要打开」） |
| **iPhone、iPad** | iOS / iPadOS 15 及以上 | `…-ios-unsigned.ipa`（AltStore / SideStore 自签）或 `…-ios-trollstore.ipa`（TrollStore） |

### 无损覆盖升级说明

- **直接覆盖安装，不要先卸载**：Android 6.1.3 沿用与 5.8 / 5.9 / 6.0 相同的正式签名证书，直接覆盖安装即可完整保留关注、历史、账号、录像与离线模型。
- 从 3.x / 4.x 升级时，首次启动会自动导入原有关注、设置、历史、分组、屏蔽词、Cookie、录制任务与 IPTV 列表，只读不删原数据。

## 从源码构建

工具链版本统一锁定在 [`toolchain.env`](toolchain.env)（当前：Flutter `3.50.4` · Dart `3.14.4` · Gradle `9.9.4` · AGP `9.5.3` · Kotlin `2.5.0` · JDK `27` · Android SDK `37.2`）。

```bash
git clone https://github.com/wzgrx/PureLive.git
cd PureLive

# 1. 拉取工作区依赖与对应平台的 FFmpegKit 预编译录制包
flutter pub get --enforce-lockfile
bash tools/ffmpeg_kit/fetch.sh android   # Windows: pwsh tools/ffmpeg_kit/fetch.ps1 windows

# 2. 运行门禁检查（--quick 为快速静态门禁，--all 含全部单测与 Widget 测试）
bash scripts/gate.sh --all

# 3. 按架构构建 Android Release APK
cd apps/pure_live
flutter build apk --release --split-per-abi --target-platform android-arm64
```

更多桌面端（Windows / Linux / macOS）与 iOS 构建说明见 [DEVELOPMENT.md](docs/guides/DEVELOPMENT.md) 与 [RELEASE_PROCESS.md](docs/guides/RELEASE_PROCESS.md)。

## 项目结构

核心能力全部拆分为严格单向依赖的工作区包（由 `tools/gate/check_deps.py` 强制校验），每个包根目录均附精简 AI 导航卡（`README.md`）：

```text
apps/pure_live/         Flutter 主应用（手机/平板/桌面/TV 界面、路由与各端原生通道）
packages/
  live_ui/              设计系统令牌、图标、三态主题与 13 支柱交互组件
  live_player/          基于 media_kit（libmpv）的播放器会话、租约刷新与字幕桥接
  live_media/           取流管线、本地中继与 FLV/HLS 零额外连接音频分流钩子
  live_translate/       实时语音/字幕/弹幕翻译内核、词库、OpenCode Go 预设与离线模型管理
  live_proxy/           多协议代理订阅解析、本机端口探测与智能节点选优引擎
  live_record/          FFmpeg 分段录制、断线续录、弹幕 XML 与双语 SRT 原子导出
  live_danmaku/         29+ 平台弹幕连接、解码与零重叠过滤
  live_iptv/            网络电视播放列表与 EPG 节目单解析同步
  live_cast/            DLNA 投屏发现与控制
  live_store/           Drift SQLite、加密密钥库与 7 类隔离备份
  live_core/            统一数据契约与 34 平台适配器
  live_net/             HTTP/WebSocket、代理策略与 Brotli 解码
  live_vod/             公开回放、点播与 TV 音乐内核
native/                 sing-box（Go）、purelive_llama（C++）与 purelive_tinyasr（Rust）原生桥接源码
third_party/            自维护 media_kit 分支与桌面端兼容层
scripts/gate.sh         全仓一键门禁入口（--quick / --all / --member）
docs/                   架构、维护指南、版本说明与实机媒体资产
```

架构说明见 [ARCHITECTURE.md](docs/architecture/ARCHITECTURE.md)，AI 协作入口见 [AGENTS.md](AGENTS.md) 与 [AI_MAINTENANCE_GUIDE.md](docs/guides/AI_MAINTENANCE_GUIDE.md)。

## 路线图

| 客户端 | 6.1.5 正式版构建与功能 | 验证范围 |
|---|---|---|
| **Android 手机** | `arm64-v8a` 与 `armeabi-v7a` 沿用 5.8 / 5.9 / 6.0 正式签名（#361），均内置 16 KB ELF 对齐的 `libpurelive_tinyasr.so`。ARM64 另含 `libpurelive_singbox.so`、`libpurelive_llama.so`；完整包含 #368 离线翻译分级准入与 Hy-MT3 独立驱动、#366 弹幕不跳动与 #367 居中音量 HUD | Redmi ARM64 实测覆盖升级与 `pm clear` 彻底冷装（仅装 SenseVoice + Hy-MT3、零 ML Kit 包）：日译中 1534 ms（首次加载 0.6 s），进房直显 `运行中` 与语音 75 ms（0 误报 `待配置`、0 致命 logcat）；#366 与 #367 实机验收通过 |
| **Android 平板 / 折叠屏** | 与手机共用 APK | 宽屏 Widget 测试通过，长时间真机测试待完成 |
| **Android TV** | 共用 APK，修复 D-Pad 焦点、布局和更新镜像选择（#362） | 自动化回归通过，实体电视 [未实测] |
| **Windows x64** | 内置 `purelive_singbox.dll`、`purelive_llama.dll`、`purelive_tinyasr.dll` 和 FFmpeg AAC 解码；同步修复 #366、#367 居中音量 HUD 与 PR #370 全屏隐藏光标 | Windows 宿主机 Release 实跑（`3200x1800` 实机直播间 + 滚轮 `85%` 居中音量 HUD 截图验收），退出码 `0` |
| **Linux x64** | 内置 `libpurelive_singbox.so`、`libpurelive_llama.so`、`libpurelive_tinyasr.so` 和 FFmpeg AAC 解码；同步包含 #366 / #367 / #370 与 `sqlite3 3.9.5` | WSLg Release 实跑（Impeller OpenGLES，首帧 507 ms），干净退出 |
| **macOS / iOS / iPadOS** | GitHub Actions `macos-26`（#364）构建 iOS/iPadOS IPA 和 macOS 通用包，按发布配置包含 ad-hoc 签名的 `libpurelive_tinyasr.dylib` 与 `libpurelive_singbox.dylib` | `macos-26` CI 产物构建与签名校验通过，本地 Apple 真机 [未实测] |

## 反馈和参与

- 遇到 Bug、平台失效、翻译优化或新功能想法，欢迎前往 [Issues](https://github.com/wzgrx/PureLive/issues/new/choose) 选择对应模板提交（问题反馈 / 功能需求 / 直播平台 / UI 与交互 / 翻译与字幕）。播放、闪退或平台问题建议附上「设置 → 日志管理」导出的日志以便快速定位。
- 欢迎提交 Pull Request（人类与任意 AI 助手均欢迎），改动前请阅读 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [AGENTS.md](AGENTS.md)，提交前跑通 `bash scripts/gate.sh --all` 即可。
- 安全问题（如可能泄露账号 Cookie 或凭据的漏洞）请勿公开提 Issue，请按 [SECURITY.md](SECURITY.md) 通过 GitHub Security Advisory 私密上报。

## 开源许可

本项目以 [GNU Affero General Public License v3.0（AGPL-3.0）](LICENSE) 发布。你可以自由地使用、学习、修改和分发；如果分发修改后的版本，或者把修改后的版本作为网络服务提供给别人使用，需要以同样的许可证公开完整的源代码，并保留原有的版权和许可声明。本软件不附带任何担保。

应用用到的第三方组件按各自的许可证使用，可以在应用的「关于」页查看。

本项目源自 [liuchuancong/pure_live](https://github.com/liuchuancong/pure_live)（同为 AGPL-3.0），感谢原作者和所有贡献者。5.0.0 起在 [wzgrx/PureLive](https://github.com/wzgrx/PureLive) 独立持续开发。

## 免责声明

- 纯粹直播只是一个本地播放与工具聚合客户端，本身不提供任何直播内容，也不在任何服务器上存储或转发直播内容。直播画面、弹幕、封面等内容的版权归各直播平台和主播所有。
- 录制下来的视频、字幕文件与代理配置只保存在你自己的设备上，请仅用于个人观看，尊重主播和平台的版权。
- 本项目仅用于学习和技术交流。请遵守你所在地区的法律法规和各平台的用户协议，不要用于侵犯他人权益的用途。
- 各平台的名称和商标归其所有者所有，本项目与这些平台没有任何关联。
