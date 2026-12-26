<p align="center">
  <img src="docs/media/banner.jpg" alt="纯粹直播 PureLive" width="100%">
</p>

<h1 align="center">纯粹直播 PureLive</h1>

<p align="center">
  <b>简体中文</b> · <a href="README.en.md">English</a>
</p>

<p align="center">
  全平台开源直播聚合播放器 · 34 个海内外直播平台 + IPTV + 高帧率弹幕 + 本机离线/云端实时翻译 + 代理订阅智能选优<br>
  支持 Android / Android TV / Windows / Linux / macOS / iOS · 零广告 · 零追踪 · AGPL-3.0 开源
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="Release" src="https://img.shields.io/github/v/release/wzgrx/PureLive?include_prereleases&label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC&color=2563eb"></a>
  <a href="https://github.com/wzgrx/PureLive/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/wzgrx/PureLive/total?label=%E6%80%BB%E4%B8%8B%E8%BD%BD&color=2563eb"></a>
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/github/license/wzgrx/PureLive?label=%E8%AE%B8%E5%8F%AF%E8%AF%81&color=475569"></a>
</p>

<p align="center">
  <a href="https://github.com/wzgrx/PureLive/releases"><b>下载安装包</b></a>
  &nbsp;·&nbsp; <a href="#真机实测演示">真机演示</a>
  &nbsp;·&nbsp; <a href="#核心功能">核心功能</a>
  &nbsp;·&nbsp; <a href="#支持平台">34 个平台</a>
  &nbsp;·&nbsp; <a href="#快速从源码构建">源码构建</a>
  &nbsp;·&nbsp; <a href="#开放协作与-ai-维护体系">开放协作</a>
</p>

---

## 为什么选择 PureLive v6.1

PureLive 是基于 Flutter `3.50.4` / Dart `3.14.4` 与 `libmpv` / `FFmpeg 9.1` 构建的模块化跨端直播聚合客户端。内核全部拆分为 14 个可独立测试的纯 Dart / Flutter 工作区包，在同一套代码库上为手机、平板、电视与桌面端提供一致的高帧率观播体验：

- **真正可用的本机离线 + 云端实时翻译（`packages/live_translate`）**：Android 端内置按需下载的本机神经网络离线翻译（~30 MB/语种，断网 15–40 ms 实时出译文，零 API Key），同步支持 OpenCode Go（`DeepSeek 1214` / `deepseek-v4.1-flash-fast` 非思考流式翻译，热连接首字 ~544 ms）、DeepL、OpenAI/Whisper、本机 `llama-server` 与局域网 Companion 主机；支持流内字幕、FLV/HLS 零新增连接音频分流、醒目留言/聊天只读附注与录播双语 `.srt` 原子导出。
- **代理订阅导入与直播感知智能选优（`packages/live_proxy`）**：原生支持导入 `v2rayNG` / `v2rayN`（Base64、明文 URI、`sub://`、Xray JSON）、`Clash` / `Mihomo` YAML、`sing-box` JSON 与 SIP008 订阅链接或剪贴板内容；免 Root、免 `VpnService` 冲突，自动发现本机 `v2rayNG (:10808/:10809)`、`Clash/Mihomo (:7897/:7890 + :9097/:9090)` 与 `sing-box (:2080)`，逐节点实测 TCP/TLS 延迟并支持一键复制最快节点或通过 Clash API 实时切点，34 平台自动国内直连、海外选优。
- **现代克制的 120Hz 原生媒体中心设计（`packages/live_ui` Pillars）**：半屏不压黑 `LiveFluidSheet`、单壳多页 `LiveSubTrayShell`、底部悬浮胶囊导航、顶部灵动浮岛与 4 秒乐观撤回、三档浏览密度、房间自定义快捷槽、OLED 纯黑与影院强制深色保护、120Hz 帧预算监控。
- **全平台 34 站持续维护**：内置虎牙高速备用弹幕端点自动轮换（`wss://cdnws.api.huya.com`）与双群组订阅、斗鱼竖屏画质胶囊自适应防溢出、手动重试与过期租约自动刷新签名流地址、卡顿恢复后零重叠紧凑弹幕填道。

---

## 真机实测演示

> 以下全部动图与高清视频均在 **Android 17 真机（Redmi）** 实装 Release APK 现场录制（界面干净无遮挡，点击 MP4 可查看原帧率完整录制）。

<table>
  <tr>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-browse-pillars.gif" width="260" alt="首页浏览与悬浮导航演示"><br>
      <b>首页浏览 · 悬浮胶囊导航 · 120Hz</b><br>
      <sub>关注、热门、分区无缝切换与骨架屏过渡</sub><br>
      <a href="docs/media/demos/demo-browse-pillars.mp4">观看完整 MP4</a>
    </td>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-room-fluid-sheet.gif" width="260" alt="直播间弹幕与不压黑流态抽屉演示"><br>
      <b>直播间 · 实时弹幕 · 不压黑抽屉</b><br>
      <sub>虎牙实时播放与弹幕、半透明房间/弹幕/翻译抽屉</sub><br>
      <a href="docs/media/demos/demo-room-fluid-sheet.mp4">观看完整 MP4</a>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-proxy-subscriptions.gif" width="260" alt="代理订阅导入与节点测速选优演示"><br>
      <b>VPN / 代理订阅 · 逐节点实测选优</b><br>
      <sub>v2ray/Clash 订阅导入、真实 TCP/TLS 测速、单点操作与分流</sub><br>
      <a href="docs/media/demos/demo-proxy-subscriptions.mp4">观看完整 MP4</a>
    </td>
    <td align="center" width="50%" valign="top">
      <img src="docs/media/demos/demo-live-translate.gif" width="260" alt="实时翻译与本机离线模型管理演示"><br>
      <b>实时字幕 · 本机离线模型 · 真机试译</b><br>
      <sub>3 态双语预览、本机离线语言包下载、现场试译与云端预设</sub><br>
      <a href="docs/media/demos/demo-live-translate.mp4">观看完整 MP4</a>
    </td>
  </tr>
</table>

<details>
<summary><b>展开多端界面实拍截图（手机 / 抖音竖屏 / 桌面 / 多画面 / Android TV）</b></summary>
<br>
<table>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-home.jpg" width="210" alt="手机首页"><br><sub>手机关注首页</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-room.jpg" width="210" alt="手机直播间"><br><sub>手机竖屏直播间</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/phone-douyin-fs.jpg" width="210" alt="抖音竖屏全屏"><br><sub>抖音竖屏全屏影院</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/media/screenshots/desktop-room.jpg" width="260" alt="桌面直播间"><br><sub>桌面端直播间</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/multiview-fs.jpg" width="260" alt="多画面同看"><br><sub>多画面同屏观看</sub></td>
    <td align="center" width="33%"><img src="docs/media/screenshots/tv-home.jpg" width="260" alt="Android TV 首页"><br><sub>Android TV 远场交互</sub></td>
  </tr>
</table>
</details>

---

## 核心功能

| 模块 | 核心能力 |
|---|---|
| **播放内核** | `libmpv` 软硬解自适应、画质/线路单胶囊切换不重建播放器、小窗/系统画中画、纯音频后台播放、单调保护回放进度追踪、签名租约过期自动刷新 |
| **弹幕与互动** | 28 平台实时弹幕、每帧实测矩形尾缘零重叠紧凑填道、长按暂停同轨防追尾、平台粉丝牌与官方表情图、关键词/正则/用户屏蔽、醒目留言 |
| **实时字幕与翻译** | **本机离线神经翻译**（Android 按需下载 ~30 MB 语言包，断网可用）+ **开源 VAD/ASR 模型包下载管理**（含国内镜像与 SHA-256 校验）+ **云端 BYOK**（OpenCode Go DeepSeek 1214 / OpenAI / Whisper / DeepL / 本机 `llama-server`）+ **局域网 Companion** + **设置页真机试译台** |
| **VPN / 代理智能选优** | `v2rayNG` / `v2rayN` / `Clash` / `Mihomo` / `sing-box` / `SIP008` / `sub://` / Xray JSON 导入、直连失败自动回落本机端口、逐节点真实 TCP/TLS 或 Clash API 测速、单点复制分享链与一键切点、34 平台自动分流 |
| **录制与回看** | FFmpeg 9.1 分段无损录制、断线自动续录、定时/开播自动录制、弹幕 XML 与双语 `.srt` 原子导出、磁盘会话时移回看 |
| **多端与同步** | Android 手机/平板/TV、Windows、Linux、macOS、iOS/iPadOS；WebDAV 与局域网同步严格执行 7 类凭据与模型双向隔离 |

---

## 支持平台

- **国内平台（18 个，默认直连）**：哔哩哔哩、斗鱼、虎牙、抖音、快手、网易 CC、AcFun、猫耳 FM、花椒、映客、YY、克拉克拉、小红书、微博、六间房、LOOK 直播、战旗、企鹅电竞（按平台当前公开接口支持状态动态维护）。
- **海外平台（16 个，支持智能代理优选）**：YouTube、Twitch、Kick、CHZZK、SOOP、TikTok、TwitCasting、Niconico、SHOWROOM、17LIVE、FC2 Live、LiveMe、Bigo Live、PandaLive、Picarto、Steam Broadcast。
- **网络电视与点播**：自定义 M3U / TXT IPTV 直播源、EPG 电子节目单自动同步，以及 6 平台公开视频目录与 TV 视频/音乐模式。

---

## 仓库架构

所有核心业务拆分为严格单向依赖的工作区包（由 `tools/gate/check_deps.py` 强制校验），每个包根目录均提供 30 行内 AI 导航卡（`README.md`）：

```text
apps/pure_live/          Flutter 主应用（移动端/桌面/TV 界面、路由、原生通道含 Android ML Kit 离线翻译）
packages/
  live_ui/               设计系统令牌、图标、三态主题与 13 支柱交互组件（pillars/）
  live_player/           libmpv 播放器会话、租约刷新重试与字幕桥接
  live_media/            取流管线、本地中继、FLV/HLS 零额外连接音频分流钩子
  live_translate/        纯 Dart 实时字幕/语音/聊天翻译核心、OpenCode Go 流式预设与离线模型下载管理器
  live_proxy/            纯 Dart 订阅解析（v2ray/Clash/sing-box/Xray）、本机代理发现与实时节点选优
  live_record/           FFmpeg 分段录制、断线续录、弹幕 XML 与双语 SRT 原子导出
  live_danmaku/          28 平台弹幕协议连接（含虎牙双节点轮换）、解码与过滤
  live_iptv/             IPTV 列表与 EPG 节目单同步
  live_cast/             DLNA 投屏发现与控制
  live_store/            Drift SQLite、加密密钥库（SecretStore）与 7 类隔离备份
  live_core/             统一数据契约与 34 平台适配器
  live_net/              HTTP/HTTP2/WebSocket、代理策略与 Brotli 解码
  live_vod/              点播与音乐内核
scripts/gate.sh          一键门禁入口（--quick / --all / --member）
docs/                    极简英文索引（architecture/、guides/、releases/、media/）
```

---

## 快速从源码构建

工具链版本统一声明在 [`toolchain.env`](toolchain.env)（当前：Flutter `3.50.4` · Dart `3.14.4` · Gradle `9.9.4` · AGP `9.5.3` · Kotlin `2.5.0` · JDK `27` · Android SDK `37.2`）。

```bash
# 1. 拉取依赖并获取当前平台的 FFmpegKit 预编译库
flutter pub get --enforce-lockfile
bash tools/ffmpeg_kit/fetch.sh android   # Windows 使用 pwsh tools/ffmpeg_kit/fetch.ps1 windows

# 2. 运行快速静态门禁（卫生 / 依赖 / 隐私 / UI 规范 / 格式化 / 静态分析）
bash scripts/gate.sh --quick

# 3. 构建 Android ARM64 Release APK
cd apps/pure_live
flutter build apk --release --target-platform android-arm64
```

更多桌面端（Windows / Linux / macOS）与 iOS 打包步骤见 [DEVELOPMENT.md](docs/guides/DEVELOPMENT.md) 与 [RELEASE_PROCESS.md](docs/guides/RELEASE_PROCESS.md)。

---

## 开放协作与 AI 维护体系

PureLive 全面开放 Bug 反馈、功能请求（Feature Request）、平台适配、UI/UX 改进与翻译贡献，**欢迎人类开发者与所有 AI 助手（DeepSeek、Qwen、Gemini、Codex、Claude 等），不设任何模型档位门槛**：

1. 提交问题或需求请前往 [Issues](https://github.com/wzgrx/PureLive/issues/new/choose)（提供 5 类结构化模板）。
2. 使用任意 AI 协助开发时，只需先读取 [`AGENTS.md`](AGENTS.md) → [`docs/guides/AI_MAINTENANCE_GUIDE.md`](docs/guides/AI_MAINTENANCE_GUIDE.md) → 目标包的 `README.md`，改动后跑通 `bash scripts/gate.sh --all` 即可提交 PR。
3. 完整版本演进记录见 [CHANGELOG.md](docs/releases/CHANGELOG.md) 与 [v6.1.0 更新说明](docs/releases/6.1.0.md)；安全漏洞请通过 [SECURITY.md](SECURITY.md) 私密上报。

---

## 开源许可与免责声明

本项目以 [GNU Affero General Public License v3.0（AGPL-3.0）](LICENSE) 发布，源自 [liuchuancong/pure_live](https://github.com/liuchuancong/pure_live)（5.0.0 起于 [wzgrx/PureLive](https://github.com/wzgrx/PureLive) 独立维护）。本应用仅作为本地播放与工具聚合客户端，不提供或转发任何直播内容；录制文件、翻译字幕与代理配置均仅保存在用户个人设备，请遵守当地法律法规与各平台用户协议。
