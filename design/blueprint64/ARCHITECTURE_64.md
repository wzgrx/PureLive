# PureLive 6.4 · 总体架构设计总纲 (`ARCHITECTURE_64.md`)

> **当前分支基线**：干净孤儿分支 `purelive-6.4`（`406006abc`，2026-12-29，当前根 `pubspec.yaml` 仅含 `native/astra_ui` 与 `design/studio64_v2` 两个工作区成员，`packages/pl_*` 与 `apps/client` 尚未创建）。
> **历史参照快照**：旧主线 `origin/master`（`v6.1.1`，构建 `6102`，`413f5467c`，2026-12-30）、净室重写线 `origin/astra-6.3-max`（`0a53689ce`）与 Phase 1–5 存档线 `feat/purelive-6.4-craft`（`7fb8f6ec4`）。历史分支的构建与实跑记录仅作基线参考，**绝不继承为 `purelive-6.4` 实施后的验收凭证**。
> **文档边界**：本文档为 PureLive 6.4 空根重构的架构宪法，与 [功能与视觉设计蓝图](FEATURE_DESIGN_64.md)、[反敷衍验证协议](VERIFICATION_PROTOCOL_64.md) 及静态门禁 [`test_plan/check_deps.py`](test_plan/check_deps.py) 强绑定。本文已经过 Astra 6.3 `high` 只读红队架构审稿（`thread_id=01a2c280-d466-7861-8842-c07c3745c24d`，30 项 P0/P1/P2 全部逐条闭环）。

---

## 0. 重构第一性原理（六条不可违背的架构铁律）

1. **零环依赖与单一机器策略真源（`#190` DAG 铁律）**：全部 15 个 Dart/Flutter 工作区包 + `native/singbox_loopback` 非 Pub 原生制品节点严格按 `Layer 0 -> Layer 4` 单向依赖。禁止横向互导、禁止纯 Dart 核心包引入 Flutter/UI/未授权外部传输，且禁止 `T0` 对空工作区或缺失里程碑模块默认放行。架构图、导入矩阵与 `check_deps.py` 必须由同一份机器可读策略文件（`deps_policy.json`）生成与校验。
2. **设计图 = 生产渲染图（Single-Source UI）**：`native/astra_ui` 是 Studio 6.4（10,420 画布）与 `apps/client`（8 端生产包）的**唯一 UI 源码真源**；其内部仅消费纯不可变数据与回调，绝不依赖 `packages/pl_*`、`sqlite3`、`http`、`riverpod` 或 `apps/client`。彻底终结 `astra-6.3-max` 中 `packages/presentation/lib` 125 文件仅有 2 个（1.6%）导入 `astra_ui` 的双轨漂移。
3. **无 `VpnService` 环回代理 + 四时域确定性翻译 + 运行时无环引导**：继承 `origin/master` 的纯 `127.0.0.1` 环回混合代理（与用户主 VPN 零冲突）与四套编译期隔离微秒时域（`SourceTimeUs`/`MediaTimeUs`/`MonotonicTimeUs`/`RecordTimeUs`）。运行期以 `BootstrapDirectHttpClient` 与不可变 `ProxyRoutingSnapshot` 隔断代理初始化死锁。
4. **原生资源所有权与诚实退出协议**：严格区分「交互式优雅关闭（`ExitCode=0`）」与「OS 强制终止（Windows `WM_ENDSESSION(TRUE)` / Android `SIGKILL`）」。所有原生句柄（`libmpv` GPU 纹理、`Media3` `SurfaceView`、`NativeCallable` 回调、ONNX/Sherpa 推理线程、Go `c-shared`/`c-archive` 运行时、SQLite WAL、Win32 JobObject / Unix 托管进程组）均须遵守明确的 `stopRequested -> quiesced -> disposed` 所有权与退场顺序，并持续落盘崩溃可恢复状态。
5. **合规与分发渠道硬隔离（AGPL-3.0 + 权重许可 + 商店边界）**：基于仓库根 [`LICENSE`](../../LICENSE) 的 **GNU AGPL-3.0** 协议统一制定 AGPL/GPLv3（§13 兼容）与媒体编解码器 SBOM/源码交付义务；逐包审核权重许可，严格隔离  `Google Play` / `Apple App Store` / `Sideload` 三条分发轨道。
6. **反巨石与实证验收护栏**：新建手写 Dart 文件目标 `<= 600` 行、`> 800` 行阻断；既有 60 个遗留大文件纳入带精确行数上限的数值棘轮；单次实施任务 `<= 5` 文件、测试 `<= 1.0x` 生产代码；所有验证结论必须绑定 `git_sha`、工作区清单与产物 SHA-256，未在真实设备/运行态实测的项强制标 `[未实测]`。

---

## 1. 三代代码库深度复盘（`origin/master` vs `astra-6.3-max` vs `purelive-6.4` 空根）

### 1.1 四分支真实代码与体积对账（`git ls-tree` / `git log` 实测）

| 维度 | `origin/master` (体积统计保留发布前快照 `538c1d224`) | `origin/astra-6.3-max` (`0a53689c`) | `feat/purelive-6.4-craft` (`7fb8f6ec`, Phase 1–5 存档) | `purelive-6.4` 空根 (`406006ab`, 当前基线) |
| --- | --- | --- | --- | --- |
| 演进跨度 / 提交数 | 长期迭代主线（含 v6.1.1 新特性） | **14 天（2026-12-12 至 12-26），377 commits** | Phase 1–5 改造存档（含 Studio 6.4 10,420 图） | 干净孤儿起跑线（当前根 `pubspec.yaml` 仅 2 成员） |
| 仓库总文件 / Dart 文件 | `7,581` 文件 / `2,225` Dart | `1,439` 文件 / `608` Dart | `1,359` 文件 / `794` Dart | **`457` 文件 / `261` Dart** |
| 生产 Dart vs 测试 Dart | 生产 `1,441`（`18.6 MB`）/ 测试 `784`（`12.3 MB`） | 生产 `547`（`10.1 MB`）/ 测试 `61`（`930 KB`） | 生产 `676`（`13.2 MB`）/ 测试 `118`（`1.4 MB`） | 生产 `181`（`5.36 MB`）/ 测试 `80`（`686 KB`） |
| 包结构划分 | 13 个 `packages/live_*` + `native/{singbox_loopback,purelive_llama}` + `third_party/`（`1,139` 文件）+ `fixtures/`（`2,064` 文件 / `54.9 MB`） | 6 个 `packages/*` + `native/{astra_ui,ort_*,speech_*}` + 已废弃 JS `design/studio`（`356` 文件 / `45 MB`） | 6 个 `packages/*` + `design/studio64_v2`（`95` 文件 / `10,420` 图）+ `native/astra_ui` | 仅保留 `design/blueprint64`、`design/studio64_v2`、`native/astra_ui`、`docs`、`governance`、`design/assets` |
| 典型巨石文件（实测行数） | `slang_glossary_catalog.dart` (`3,405`)、`translation_host.dart` (`2,347`)、`youtube_test.dart` (`3,103`)、`seventeenlive_test.dart` (`3,011`)、`tv_test.dart` (`2,964`) | `room.dart` (**`4,553`**)、`translation_host.dart` (**`4,331`**)、`translation_session_controller.dart` (**`3,894`**)、`translation_engine_test.dart` (**`3,552`**)、`theater.dart` (`3,336`)、`astra_contracts.dart` (`3,286`)、`tools.dart` (`3,115`)、`translation_bridge.dart` (`2,970`)、`audio_pipeline.dart` (`2,950`) | 同左，`room.dart` 增至 **`4,639`**；Phase 4–5 新增 `ext_blindspots_64.dart` (`3,177`)、`ext_craft_motion.dart` (`2,873`)、`ext_multiclient_chrome.dart` (`2,817`)、`ext_tv_issues.dart` (`2,792`) | 仅存 `astra_ui` 与 `studio64_v2` 60 个遗留 `>800` 行基线文件，业务层零历史包袱 |
| UI 复用真实度 | `live_ui` 与 `apps/pure_live` 紧耦合 | `packages/presentation/lib` **125 文件中仅 2 文件导入 `astra_ui`（1.6%）** | 仅 `room64` 单源共享，其余页面仍双轨 | `apps/client` 尚未创建，从 M1 起强制单源装配 |

### 1.2 经验证值得继承的核心资产

1. **`live_proxy` + `native/singbox_loopback`（零 `VpnService` 环回代理设计）**：
   - `origin/master:native/singbox_loopback/main.go`（125 行 Go）在 `validate()` 中强制校验：仅允许 `127.0.0.1` loopback `mixed` inbound、`SetSystemProxy == false`、`len(Endpoints) == 0`、禁止 `Debug`/`V2RayAPI`、ClashAPI 仅绑定环回，彻底避免抢占 Android 唯一 `VpnService` 槽位。
   - `packages/live_proxy`（22 个纯 Dart 文件）提供三模式驱动（内置环回核心 / Clash API 桥接 / 本地端口中继）、三阶段直播感知测速（连通初筛 -> 平台解锁与 TTFB -> 吞吐评分与防抖滞后）及 35 源直连/代理智能分流。
2. **`live_translate` 确定性实时翻译编排内核**：
   - `translation_time.dart` 利用 Dart 3 `extension type` 零开销隔离 `SourceTimeUs`、`MediaTimeUs`、`MonotonicTimeUs`、`RecordTimeUs` 四套整数微秒时域。
   - `MediaResourceArbiter` + `MultiviewLeaseResolver` 仲裁多画面唯一转写声源租约；`SilenceHallucinationGate` + `ZeroBloatLocalVad` + `HypothesisStabilizer` 四层防护静音幻觉；`flv_audio_tag_tap` / `fmp4_audio_demuxer` / `mpeg_ts_audio_demuxer` 直接从容器流抽取音频；`TranslationSyncIsolation` 隔离 7 类敏感凭据不进入同步配置。
   - **Rust FFI**。主线 `native/purelive_tinyasr`（v0.1.0，edition 2024，Apache-2.0）由宿主加载。C ABI v1 共 10 个符号，`pl_tinyasr_*` 7 个负责版本、模型生命周期、语言枚举和分段解码，`pl_tinylid_*` 3 个负责加载、预测和释放。TinyLID v10（3.7 MB）识别 78 种语言，TinyASR v10 提供 11 个语言包（每包 30–38 MB）。
   - Android arm64-v8a / armeabi-v7a 随包交付 16 KB ELF 对齐的 `libpurelive_tinyasr.so`，Linux x64 使用同名库，Windows x64 使用 `purelive_tinyasr.dll`。`macos-26` 构建 Universal `libpurelive_tinyasr.dylib` 和 `libpurelive_singbox.dylib`，两者均作 ad-hoc 签名。
   - **内置桌面伴侣主机（Built-in Desktop Companion Host）**。默认仅监听 `127.0.0.1:18765`。局域网可传 `SecurityContext` 启用 HTTPS/WSS，客户端固定 TLS 证书 SHA-256 指纹（64 位十六进制）。明文 HTTP/WS 会暴露令牌、文本和音频，须展示警告并显式开启 `allowInsecureLan`，不改变代理核心的环回限制。
   - `POST /v1/pair` 用 5 分钟有效的 6 位一次性码换取 Bearer 令牌。错码返回 401，滚动 1 分钟内累计 5 次失败后返回 429。鉴权后通过 `POST /v1/translate` 翻译文本，或以 `GET /v1/speech` 升级 WebSocket 传输 16 kHz `pcmS16le` 音频。
3. **`native/astra_ui` 共享六区与 6.4 光学动效内核**：
   - `room64/{plan,lane,surface,editor}.dart`（原生 `vpn` 槽位与 `scTicker`/`filterBar`/`giftMerge`）、`layout64/{drop_geometry64,drag_session64}.dart`（`0.55x` 缩放不变几何与 `8px` 预览迟滞）、`design64/{number_parts64,motion_policy64,liquid_glass_surface_64}.dart` + `liquid_glass_64.frag`。
4. **`design/studio64_v2` 工程化视觉验收基座**：
   - `10,139` 锁定基准（`inventory.sha256`）+ `281` 扩展画布（8 Packs / 32 扩展身份）= `10,420` 画布、`153/153` 变体状态 SHA-256 互异、纯标准库 `diff_audit.py`（8×8 BT.601 SSIM 门禁）与实时源码扫描器 `parity_scan.py`。
5. **Android 双包名隔离与 Windows 桌面宿主基础机制**：
   - `pureliveReleaseIdentity`（默认 `astra` -> `com.mystyle.purelive.astra` 沙箱并存，仅显式 `upgrade` -> `com.mystyle.purelive` + `versionCode > 10000`）；Windows `ImmAssociateContext` 播放态 IME 快捷键隔离（`#238`）与 Explorer 重启托盘刷新。

### 1.3 历史失误与拖慢根因（诚实复盘）

| 历史痛点 | 量化证据 | 根因诊断 | PureLive 6.4 根治手段 |
| --- | --- | --- | --- |
| **`astra-6.3-max` 耗时 14 天仍未收口** | 377 commits 后仍有 `263 / 358`（`73.5%`）`governance/feedback.csv` 条目滞留 `待验/待真机` | 缺少按里程碑强制验收的加密凭证与无 Mock `T4` 门禁，大量问题仅过单测即宣称完成 | `VERIFICATION_PROTOCOL_64.md` + `verify_receipts.py` 强制 `T0..T5` 凭证，未实测一律标 `[未实测]` |
| **Studio 与客户端双轨漂移** | `packages/presentation/lib` 125 文件中仅 **2 文件（1.6%）** 导入 `astra_ui` | 除 `room64` 外，多数页面在 `presentation` 另起炉灶重写 UI | 取消 `packages/presentation` 中间 UI 层：`pl_app_core` 纯 Dart 投影 ViewModel，`apps/client` 直接装配 `native/astra_ui` |
| **巨石文件导致牵一发动全身** | `room.dart` 4,639 行、`translation_host.dart` 4,331 行、`translation_session_controller.dart` 3,894 行、`ext_blindspots_64.dart` 3,177 行 | 修 Bug 时持续往单文件叠加分支与状态，且缺少带数值基线的行数棘轮 | `check_deps.py v2` 强制新文件 `<= 600` 告警 / `> 800` 阻断，并为既有 60 文件绑定精确数值基线棘轮 |
| **防御性测试膨胀与整仓 vendoring 债** | `translation_engine_test.dart` 3,552 行、`youtube_test.dart` 3,103 行；`origin/master` 含 `1,139` 个 `third_party/` 文件与 `54.9 MB` fixtures | 缺乏本地真实流媒体基础设施导致用巨型 mock 测试充数；上游插件整仓复制导致升级锁死 | 严守测试 `<= 1.0x` 生产代码；禁止无审查整仓 vendoring；建设本地 FLV/HLS/RTSP/sing-box/WAV 真实 `T4` 环境 |
| **分支割裂导致特性丢失** | `origin/master` 落地 `live_proxy` 与 `live_translate v2`，但 `astra-6.3-max` 未合流 | 包名体系割裂（`live_*` vs `astra_*`） | 空根统一 `pl_*` 清晰分层，M1–M4 一次性合流 35 源、环回代理与四区翻译 |

---

## 2. 开源生态深度调研、合规边界与三选一《选型结论》

> 以下 GitHub 指标（Stars、`pushed_at`、License、Latest Tag）及 `pub.dev` 稳定版均于 **2026-12-29** 实时抓取，并实际核查了各项目根目录、README、`pubspec.yaml` 与 `LICENSE` 原文。

### 2.1 全域候选开源项目实测对账表

| 领域 | 候选仓库 | Stars | 最近活跃 | License（以实际源码/许可文件为准） | 最新版本（2026-12） | 核心架构与源码核查要点 |
| --- | --- | ---: | --- | --- | --- | --- |
| **A. 直播聚合** | `xiaoyaocz/dart_simple_live` | 16,307 | 2026-12-24 | `GPL-3.0` | `v1.8.6` | 分 `simple_live_core/app/tv_app/console`；**README 已声明暂停维护**，作者已转向 `xiaoyaocz/simple_live_app`（213★, Rust+原生） |
| **A. 直播聚合** | `bggRGjQaUbCoE/PiliPlus` | 22,911 | 2026-12-29 | `GPL-3.0` | `2.2.2-pre2` | Flutter 6 端 B 站客户端，单站深度高，可参考其弹幕渲染与桌面快捷键 |
| **A. 直播聚合** | `Predidit/Kazumi` | 47,246 | 2026-12-28 | `GPL-3.0` | `2.5.2` | Flutter 全端番剧播放器，基于 `media_kit` + 规则引擎 + Anime4K GLSL 实时超分 |
| **A. 直播聚合** | `streamlink/streamlink` | 12,080 | 2026-12-27 | `BSD-2-Clause` | `8.7.0` | Python 插件化流解析器，海外 16 源反风控与鉴权协议更新最快的一等参考源 |
| **B. 视频播放** | `media-kit/media-kit` | 1,869 | 2026-11-23 | Dart 封装 `MIT`；底层 `mpv`（`38,864★`, `v0.42.0`）与 `FFmpeg`（`71,052★`, `9.1.git`）按**实际编译配置**为 `LGPLv2.1+` 或 `GPLv2+/GPLv3` | `media_kit 1.2.6` / `media_kit_video 2.0.1` | 跨桌面/iOS/Android FFI 播放引擎，支持 `http-proxy`、硬解与着色器；底层二进制许可证由构建 flags 与链接库决定 |
| **B. 视频播放** | `wang-bin/fvp` | 373 | 2026-12-23 | 封装 `BSD-3-Clause`；底层 `libmdk` 闭源 | `0.41.0` | 支持 D3D11/Metal/Vulkan/DV P5&P7 与 FFmpeg 4.0~9.1，体积轻量，但核心闭源无法深入定制直播抽流与缓冲 |
| **B. 视频播放** | `androidx/media` (Media3) | 3,153 | 2026-12-29 | `Apache-2.0` | `1.11.2`（`1.12.0-rc02`） | Android 官方 ExoPlayer/Transformer/OkHttp DataSource；配合 `PR #339` TV 原生 `SurfaceView` underlay |
| **C. 代理核心** | `SagerNet/sing-box` | 41,425 | 2026-12-28 | `GPL-3.0-or-later`（含禁止冒用名义附加条款） | `v1.14.12` | Go 全协议代理平台（VLESS Reality/Vision、VMess、Trojan、SS-2022、Hysteria2、TUIC、WireGuard） |
| **C. 代理核心** | `concord-net/FlClash`（原 `chen08209/FlClash`） | 74,289 | 2026-12-23 | `GPL-3.0` | `v0.9.7` | 独立多端系统 VPN 客户端（以系统 TUN/`VpnService` 为中心） |
| **C. 代理核心** | `hiddify/hiddify-app` | 35,550 | 2026-12-29 | `GPL-3.0` | `v5.9.15` | 独立多端 `sing-box` 客户端（以系统 TUN 接管为核心） |
| **D. 端侧 ASR/MT** | `k2-fsa/sherpa-onnx` | 16,985 | 2026-12-29 | `Apache-2.0` | `sherpa_onnx 2.0.4`（ONNX RT `1.32.0`） | 跨全端离线流式 ASR/VAD，提供 Flutter 插件包（含平台原生库，需注意 ORT 归属去重） |
| **D. 端侧 ASR/MT** | Tencent Hy-MT3 | — | — | `Apache-2.0`（全球，无 EU/UK/KR 地域限制） | `1.8B Q4_K_M`（1.35 GB）、`7B`（5.15 GB）、`30B-A3B`（19.5 GB） | 国内可直连 ModelScope 下载，移动端优先 1.8B，桌面可选大模型 |
| **D. 端侧 ASR/MT** | `moonshine-ai/moonshine`（原 `usefulsensors/moonshine`） | 11,796 | 2026-11-10 | 流式全语种与英文模型 `MIT`；旧非流式非英模型为非商用 Community License | `v0.1.6` | 超低延迟流式语音识别（最低 1MB 微模型），缺官方 Dart 绑定，预留 `SpeechRecognizerPort` 槽位 |
| **D. 端侧 ASR/MT** | Android ML Kit (`flutter-ml/google_ml_kit_flutter`) | 1,300 | 2026-11-30 | 插件 `MIT`（底层受 Google ML Kit 条款约束，强依赖 Flutter SDK） | `google_mlkit_translation 1.0.3` | Android/iOS 移动端低配离线翻译兜底；必须隔离在 `apps/client` 宿主层，不得污染纯 Dart `pl_translate` |
| **E. 网络传输** | `rhttp`（GitHub `Tienisto/rhttp` 230★ 已于 `2026-01-31` 归档，**活跃主仓位于 Codeberg `codeberg.org/Tienisto/rhttp`**） | 230（归档镜像） | 2026-12-25（pub.dev） | `MIT` | `0.19.0` | Dart FFI 封装 Rust `reqwest`（HTTP/2+3、精细代理、自定义 TLS），引入 Rust 工具链构建成本 |
| **E. 网络传输** | `dart-lang/http`（+ `cronet_http` / `cupertino_http`） | 1,113 | 2026-12-17 | `BSD-3-Clause` | `http 1.7.0` / `cronet_http 1.10.3` / `cupertino_http 3.3.0` | 纯 Dart 零原生构建成本 HTTP 客户端，移动宿主可按需挂载 Cronet/NSURLSession |
| **E. 网络传输** | `cfug/dio` | 12,835 | 2026-12-28 | `MIT` | `5.12.0` | 拦截器生态成熟，但底层默认仍走 `dart:io` `HttpClient` 且抽象偏重 |
| **E. 本地存储** | `simolus3/sqlite3.dart` | 304 | 2026-12-28 | `MIT` | `3.9.4` | 纯 Dart `dart:ffi` 直连 SQLite；**注意：Dart 包版本不等于底层原生 `libsqlite3` 版本**，必须核验运行时 `sqlite_version()` |
| **E. 本地存储** | `simolus3/drift` | 3,314 | 2026-12-28 | `MIT` | `2.36.0` | 类型安全 ORM，强依赖 `drift_dev` + `build_runner` 代码生成 |
| **E. 状态管理** | `rrousselGit/riverpod` | 7,451 | 2026-12-29 | `MIT` | `riverpod / flutter_riverpod 3.5.0` | Riverpod 3 手写 `Notifier`/`AsyncNotifier`/`.family` 免代码生成、依赖可测覆写 |
| **E. 自动化测试** | `leancodepl/patrol` | 1,475 | 2026-12-29 | `Apache-2.0` | `4.12.0`（`5.0.0-dev.3`） | 穿透 Android/iOS 原生权限弹窗、PiP、系统返回与 WebView 的 Flutter 集成测试 |
| **E. 自动化测试** | `mobile-dev-inc/Maestro` | 16,895 | 2026-12-28 | `Apache-2.0` | `cli-2.14.0` | 声明式 YAML 黑盒自动化（Android/iOS/Web），免重编适合 TV/移动端快速回归 |

### 2.2 五大领域三选一《选型结论》与许可证合规总政策

#### 仓库总许可证与分发合规红线（基于根 `LICENSE`: **GNU AGPL-3.0**）
- **AGPL-3.0 + GPL-3.0 组合合规**：本仓库根 `LICENSE` 为 **GNU Affero General Public License v3.0 (AGPL-3.0)**。依据 **AGPL-3.0 §13 与 GPL-3.0 §13**，AGPL-3.0 代码允许与 `GPL-3.0-or-later` 代码（如 `SagerNet/sing-box`、GPL 配置的 `mpv`/`FFmpeg`）组合分发，前提是整体分发严格履行各自义务（提供完整的 Corresponding Source、保留版权与许可文本、遵守 `sing-box` 禁止冒用商标/背书条款，以及对任何提供网络交互服务的组件履行 AGPL §13 源码获取义务）。**明确废止“仅拆独立子进程即可规避 GPL/AGPL 义务”的错误假设。**
- **媒体二进制 SBOM 与配置硬门禁**：`media_kit` 的 `MIT` 仅覆盖 Dart 胶水层。每个分发的 `libmpv` / `FFmpeg` 二进制产物必须随发布附带 **Artifact SBOM**：记录精确编译 `./configure` 参数、上游源码 commit/tarball 哈希、动态链接清单与有效许可证（**明令禁止任何 `--enable-nonfree` 不可再分发构建**；LGPL 构建须保证重链接义务，GPL 构建随 AGPL-3.0/GPLv3 源码一并交付）。
- **模型权重准入与迁移**。Tencent Hy-MT3 按 Apache-2.0 全球分发，基础包外按需下载，逐包核验许可和摘要，保留许可、适用的 NOTICE 与量化修改声明。旧 HY-MT 1.5 的 `hy-mt1.5-1.8b-q4km`、`hy-mt1.5-7b-q4km` 已退役，移出下载与推理选项，已安装副本支持一键清理。严格阻断所有 `CC-BY-NC` 权重（含 `NLLB-200-distilled`），Opus-MT / Marian 等候选也须逐包审核。

#### 五大领域最终选型结论
1. **直播聚合（`packages/pl_providers`）— 【② 深度优化移植】**：以既有 35 源解析器与 `streamlink 8.7.0`（BSD-2-Clause）为协议参照，净室拆薄落入纯 Dart `pl_providers`（单站点按 `catalog`/`playback`/`chat`/`replay` 拆文件，`<= 600` 行/文件）；不复用已停维且仅 4 站的 `dart_simple_live`。
2. **视频播放（`packages/pl_media` + 宿主引擎）— 【① 直接复用双引擎组合】**：Android/TV 主力 **`Media3 1.11.2`**（Apache-2.0，含 `PR #339` 可选 `SurfaceView` underlay），桌面与 iOS 主力 **`media_kit 1.2.6` + `media_kit_video 2.0.1`**（`libmpv 0.42.0` + `FFmpeg 9.1`），Android 侧按需经 `VerifiedStreamArchive` 校验加载 `libmpv` ABI jar 兜底特殊直播流。不选闭源 `fvp/libmdk` 作主引擎（无法定制 FLV/HLS 实时抽流与代理路由）。
3. **嵌入式代理（`packages/pl_proxy` + `native/singbox_loopback`）— 【① 直接复用 `sing-box v1.14.12` 内核 + ② 深度优化移植 `live_proxy`】**：拒绝接管系统 TUN 的 `FlClash`/`hiddify-app`；以 125 行纯环回封装承载全协议并净室移植三模式驱动与三阶段直播测速。
4. **端侧 ASR 与翻译（`packages/pl_translate` + `native/speech_ai`）— 【① 直接复用多引擎分层 + ② 深度优化移植四时域编排器】**：流式 ASR 主力 `sherpa_onnx 2.0.4`（预留 `moonshine v0.1.6` 端口）；翻译支持外置按需 `Hy-MT3`（Apache-2.0）/ 开源 ONNX 兜底 / 宿主层 `google_mlkit_translation 1.0.3` / 云端 OpenAI-compatible；净室拆薄原 `3,894` 行巨石控制器为 4 个 `<= 500` 行子模块。
5. **网络 / 存储 / 状态 / 测试 — 【① 组合直接复用，零 `build_runner`】**：
   - `pl_net` 仅依赖纯 Dart `http 1.7.0` 端口；`apps/client` 宿主层按构建开关注入 `rhttp 0.19.0`（Codeberg 主仓，Rust `reqwest` HTTP/2+3+代理）并保留 `http`/`cronet_http`/`cupertino_http` 回退，拒绝 `dio`。
   - `pl_storage` 直接复用 `sqlite3 3.9.4` 直连 FFI + WAL 写串行器 + 显式 SQL 迁移，拒绝 `drift` 代码生成负担。
   - `pl_app_core` 直接复用 `riverpod 3.5.0` 纯 Dart 手写 `Notifier`/`AsyncNotifier`/`.family`（零 `riverpod_generator`）；`native/astra_ui` 严守零 Riverpod 依赖。
   - E2E 采用 `patrol 4.12.0`（原生权限/PiP/系统返回/深度断言）+ `Maestro cli-2.14.0`（跨端黑盒冒烟）+ 桌面原生宿主退出/进程驱动。

---

## 3. 目标零环依赖分层架构（`#190` 铁律）与完整目录树蓝图

### 3.1 Clean-Root 全工作区目录树（15 Dart/Flutter 包 + 1 Go 原生桥 + 门禁工具）

```text
PureLive-6.4/                               # Dart 3.14 Pub Workspace 根（当前仅含 2 成员，M0–M5 按里程碑增量注册）
├── pubspec.yaml                            # workspace 声明 + 统一 sdk: ^3.14.4
├── packages/                               # 【纯 Dart 核心与领域层 — 全部严禁 package:flutter/*】
│   ├── pl_contracts/                       # Layer 0：纯 DTO（含 RoomLayoutDto）、四时域 extension type、Http/Proxy/Audio 端口
│   ├── pl_net/                             # Layer 1：PlHttpClient、BootstrapDirectHttpClient、PolicyRoutedHttpClient、WS、Brotli
│   ├── pl_storage/                         # Layer 1：sqlite3 WAL、版本化 SQL 迁移、RoomLayoutDto 持久化、WebDAV（经 HttpTransportPort）
│   ├── pl_proxy/                           # Layer 2：订阅解析、三阶段测速、不可变 ProxyRoutingSnapshot、35 源路由策略、Loopback/Clash/Relay
│   ├── pl_providers/                       # Layer 2：35 直播源 + IPTV + VOD + 弹幕/礼物/勋章解析 + 链接识别
│   ├── pl_media/                           # Layer 2：播放/录制状态机、FLV/HLS/fMP4/TS 音频抽流、直播回看缓冲、引擎端口
│   ├── pl_translate/                       # Layer 2：四区显示、MediaResourceArbiter、MultiviewLease、SilenceHallucinationGate、ASR/MT 编排
│   └── pl_app_core/                        # Layer 3：Riverpod 3 Notifier/AsyncNotifier、ViewModel 投影、AppShutdownCoordinator
├── native/                                 # 【共享纯 UI 与原生 FFI/ABI 层 — 全部纳入 DAG 静态管控】
│   ├── astra_ui/                           # Layer 1 (纯 UI 真源)：PureLiveTokens64、design64、layout64、room64、全页组件、shader
│   ├── ort_shared/                         # Layer 1 (AI 共享契约)：唯一 ONNX Runtime 1.32.0 跨端加载契约（单平台单 ORT 所有者）
│   ├── ort_apple/                          # Layer 2 (Apple ORT 绑定)：仅依赖 ort_shared
│   ├── speech_standard/                    # Layer 2 (Standard 风味空桩)：零 AI 原生依赖，仅依赖 pl_contracts
│   ├── speech_ai/                          # Layer 2 (AI 风味原生桥)：仅依赖 pl_contracts + ort_shared（承载 sherpa_onnx / sentencepiece）
│   └── singbox_loopback/                   # 非 Dart Go c-shared/c-archive 纯环回核心（Android 16KiB .so / iOS XCFramework / 桌面二进制）
├── apps/
│   ├── client/                             # Layer 4 (薄 8 端共享宿主代码)：装配 pl_app_core -> astra_ui，注册 Media3/mpv/rhttp/MLKit/桌面通道
│   │   ├── lib/                            # 薄入口、platform_adapters（rhttp/mpv/Media3/tray/hotkey）、路由壳
│   │   └── android/ | ios/ | macos/ | windows/ | linux/
│   └── flavors/                            # 独立风味清单（Standard vs AI 各自生成完整有效 pubspec.yaml + dart pub deps --json 校验，不依赖 pubspec_overrides 删减依赖）
├── design/
│   ├── blueprint64/                        # ARCHITECTURE_64 / FEATURE_DESIGN_64 / VERIFICATION_PROTOCOL_64 + test_plan/*
│   ├── assets/                             # 共享字体（NotoSansSC）与样本源
│   └── studio64_v2/                        # Layer 4 (设计工作台)：10,420+ 画布、parity_scan、diff_audit
└── tools/gate/                             # CI/发布门禁编排（ELF 16KiB 检查、Artifact SBOM、deps_policy.json 校验）
```

### 3.2 完整 15 包 + 原生桥零环依赖图（DAG）

```mermaid
flowchart TD
    L0["Layer 0 · pl_contracts (Pure Dart, Zero IO/FFI/UI)"]

    L1Net["Layer 1 · pl_net (Pure Dart)"]
    L1Store["Layer 1 · pl_storage (Pure Dart + sqlite3)"]
    L1UI["Layer 1 · native/astra_ui (Pure Flutter UI Truth)"]
    L1Ort["Layer 1 · native/ort_shared (Pure Dart ORT Port)"]

    L2Proxy["Layer 2 · pl_proxy (Pure Dart)"]
    L2Prov["Layer 2 · pl_providers (Pure Dart)"]
    L2Media["Layer 2 · pl_media (Pure Dart)"]
    L2Trans["Layer 2 · pl_translate (Pure Dart)"]
    L2OrtApple["Layer 2 · native/ort_apple"]
    L2SpStd["Layer 2 · native/speech_standard"]
    L2SpAI["Layer 2 · native/speech_ai"]
    L2Singbox["Native Artifact · native/singbox_loopback (Go c-shared / XCFramework)"]

    L3Core["Layer 3 · pl_app_core (Pure Dart + riverpod)"]

    L4Client["Layer 4 · apps/client (Thin 8-Platform Host)"]
    L4Studio["Layer 4 · design/studio64_v2 (Workbench)"]

    L1Net --> L0
    L1Store --> L0

    L2Proxy --> L0
    L2Proxy --> L1Net
    L2Prov --> L0
    L2Prov --> L1Net
    L2Media --> L0
    L2Media --> L1Net
    L2Trans --> L0
    L2Trans --> L1Net
    L2OrtApple --> L1Ort
    L2SpStd --> L0
    L2SpAI --> L0
    L2SpAI --> L1Ort

    L3Core --> L0
    L3Core --> L1Net
    L3Core --> L1Store
    L3Core --> L2Proxy
    L3Core --> L2Prov
    L3Core --> L2Media
    L3Core --> L2Trans

    L4Client --> L3Core
    L4Client --> L1UI
    L4Client --> L0
    L4Client --> L1Net
    L4Client --> L1Store
    L4Client --> L2Proxy
    L4Client --> L2Prov
    L4Client --> L2Media
    L4Client --> L2Trans
    L4Client -. "Standard Build Manifest" .-> L2SpStd
    L4Client -. "AI Build Manifest" .-> L2SpAI
    L4Client -. "Apple AI Build Manifest" .-> L2OrtApple
    L4Client -. "Build/Link Artifact (ABI + SHA-256)" .-> L2Singbox

    L4Studio --> L1UI
```

**三项关键隐性依赖与运行时闭环解耦**：
1. **`RoomPlan` 与 WebDAV 存储解耦**：当前 `RoomPlan` 实际位于 `native/astra_ui/lib/src/room64/plan.dart:4`。`pl_storage` **绝不导入 `astra_ui`**——`pl_contracts` 定义版本化中立 DTO（`RoomLayoutDto`、`ZoneConfigDto`）及 `HttpTransportPort` 抽象；`pl_storage` 仅序列化 `RoomLayoutDto` 并通过注入的 `HttpTransportPort` 执行 WebDAV 同步；`apps/client` 在边界层完成 `RoomLayoutDto <-> RoomPlan` 显式映射。
2. **代理引导运行时防死锁**：虽然编译期 `pl_proxy -> pl_net` 无环，但若 `pl_net` 注入的 `ProxyPolicy` 反向回调 `pl_proxy` 触发同步探测或初始化，将在运行时死锁。硬规则：`pl_net` 严格分离 **`BootstrapDirectHttpClient`**（专供 `pl_proxy` 订阅拉取、本地 `127.0.0.1` Clash API 控制面与基线探活，绝不调用 `ProxyPolicy`）与 **`PolicyRoutedHttpClient`**（仅无锁读取 `pl_proxy` 原子发布的不可变 **`ProxyRoutingSnapshot`**，绝不阻塞触发探测）。
3. **Standard 与 AI 构建依赖图彻底隔离**：`sherpa_onnx` 携带平台 Flutter 插件，ML Kit 强依赖 Flutter SDK。禁止仅靠运行期开关或 `pubspec_overrides.yaml`（Pub 仅识别单一 `pubspec_overrides.yaml` 且不能移除已声明的常规依赖）伪装隔离。硬规则：① Standard 与 AI 通过独立风味入口包（或构建前生成的完整独立有效 `pubspec.yaml`）解析各自独立的生产依赖图，并逐风味执行 `dart pub deps --json` 校验；② 单平台严格只允许**唯一一个 `libonnxruntime` 所有者**（禁止同时打包双份 `libonnxruntime`）；③ `google_mlkit_translation` 仅挂载于 `apps/client` 移动端 AI 适配层；④ `T0` 产物门禁校验 Standard APK/EXE 中零 `.onnx`/AI `.so` 残留。

### 3.3 目标导入白名单 / 黑名单矩阵与 `check_deps.py` 演进对齐

> **同步现状 vs M0 升级项**：当前 [`design/blueprint64/test_plan/check_deps.py`](test_plan/check_deps.py) 已完成 **16 节点 / 35 边零环 DAG 同步**——已移除全部 4 条 Layer 2 横向边、注册全部 15 个 Dart/Flutter 包 + `native/singbox_loopback` 非 Pub 节点，并落地每模块 `FORBIDDEN_EXACT` / `FORBIDDEN_PREFIXES` 规则（`pl_contracts` 禁 IO/FFI/UI/JS、纯 Dart 层禁 `flutter`/`material_ui`/`dart:ui`、`pl_net` 禁 `rhttp`、`pl_translate` 禁 `google_mlkit_*`、`astra_ui/lib` 禁 `dart:io`/`riverpod`/`sqlite3`/`http`/`rhttp`、`speech_standard` 禁 AI 依赖）。
> **M0 必完升级（`check_deps.py v2`，补齐剩余 3 项缺口）**：① 抽离单一机器真源 `design/blueprint64/test_plan/deps_policy.json` 统一生成文档矩阵、Mermaid 图与检查器；② 新增 `--milestone M(k)` 必选模块清单与非零扫描数门禁（禁止空目录或缺失里程碑模块通过）；③ 接入逐风味 **`dart pub deps --json`** 传递依赖可达性校验（区分生产与 `dev_dependencies`），并将当前 60 文件 `LEGACY_SIZE_ALLOWLIST` 升级为带精确基线行数的 `LEGACY_LINE_CEILINGS` 数值棘轮与 Dart analyzer 级依赖提取。

| 工作区包（与 `check_deps.py` / `MASTER_BLUEPRINT_64.md` 1:1 对齐） | 允许的内部依赖（Allowlist） | 禁止的外部包 / SDK / 命名空间（每模块强制策略） | 必选生效里程碑 |
| --- | --- | --- | --- |
| `native/astra_ui` | `∅` | 全部 `packages/pl_*`、`ort_*`、`speech_*`、`apps/client`、`studio64_v2`、`riverpod`、`sqlite3`、`http`、`rhttp`、`lib/` 内 `dart:io` | `M0` |
| `design/studio64_v2` | `purelive_astra_ui` | 全部 `packages/pl_*`、`apps/client`、`ort_*`、`speech_*`、`singbox_loopback` | `M0` |
| `packages/pl_contracts` | `∅` | 全部 `pl_*`、`purelive_*`、`ort_*`、`speech_*`、`flutter`、`material_ui`、`dart:io`、`dart:ffi`、`dart:ui`、`dart:html`、`dart:js_interop` | `M0` |
| `packages/pl_net` | `pl_contracts` | 其他内部包、`flutter`、`material_ui`、`dart:ui`、`rhttp`（必须由 `apps/client` 宿主注入，防纯 Dart 单测耦合 Rust） | `M1` |
| `packages/pl_storage` | `pl_contracts` | 其他内部包、`flutter`、`material_ui`、`dart:ui`、`purelive_astra_ui`（禁存具体 `RoomPlan`） | `M1` |
| `packages/pl_app_core` | Layer 0–2 全部 7 个 `pl_*` | `purelive_astra_ui`、`apps/client`、`purelive_studio64_v2`、`flutter`、`material_ui`、`dart:ui`（仅允许纯 Dart `riverpod`） | `M1` |
| `packages/pl_providers` | `pl_contracts`, `pl_net` | `pl_proxy`、`pl_media`、`pl_translate`、`pl_storage`、`pl_app_core`、`flutter`、`material_ui`、`dart:ui` | `M2` |
| `packages/pl_media` | `pl_contracts`, `pl_net` | `pl_proxy`、`pl_providers`、`pl_translate`、`pl_storage`、`pl_app_core`、`flutter`、`material_ui`、`dart:ui` | `M3` |
| `apps/client` (`purelive_client`) | 全部 `pl_*` + `purelive_astra_ui` + `singbox_loopback`（宿主链接）+（独立风味清单二选一：`speech_standard` 或 `speech_ai`/`ort_apple`） | **`purelive_studio64_v2`**；Standard 风味经 `dart pub deps --json` 强校验零传递 AI 原生插件 | `M3` |
| `packages/pl_proxy` | `pl_contracts`, `pl_net` | `pl_providers`、`pl_media`、`pl_translate`、`pl_storage`、`pl_app_core`、`flutter`、`material_ui`、`dart:ui` | `M4` |
| `native/singbox_loopback` *(非 Pub Go 制品节点)* | `∅`（仅依赖锁定 `go.mod`/`go.sum` 中 `sing-box`） | 仅允许由 `apps/client` 构建脚本链接/打包（附 ABI、16KiB ELF 与 SHA-256 溯源校验），严禁任何 `packages/pl_*` 或 `studio64_v2` 静态依赖 | `M4` |
| `packages/pl_translate` | `pl_contracts`, `pl_net` | `pl_proxy`、`pl_providers`、`pl_media`、`pl_storage`、`pl_app_core`、`flutter`、`material_ui`、`dart:ui`、`google_mlkit_*` | `M5` |
| `native/ort_shared` | `∅` | 全部 `pl_*`、`purelive_*`、`flutter` | `M5`（AI） |
| `native/ort_apple` | `ort_shared` | 全部 `pl_*`、`purelive_*`、`speech_*` | `M5`（Apple AI） |
| `native/speech_standard` | `pl_contracts` | 全部 `ort_*`、`sherpa_onnx`、`onnxruntime_*`、`flutter` | `M5`（Std） |
| `native/speech_ai` | `pl_contracts`, `ort_shared` | 全部其他 `pl_*`、`purelive_astra_ui`、`purelive_studio64_v2` | `M5`（AI） |

### 3.4 原生资源所有权、并发隔离与诚实退出协议

#### 3.4.1 Isolate / 线程与原生 FFI 生命周期红线
1. **UI Isolate 预算**：仅执行布局、动画与轻量 ViewModel 消费（`120Hz <= 8.3ms` / `60Hz <= 16.6ms`），严禁同步 SQLite 写盘、大订阅解析或 ONNX 推理。
2. **原生回调与 `NativeCallable` 内存安全（防队列残留 UAF）**：
   - `epochId` 仅能过滤 Dart 侧过期 UI 回调；而且即使原生侧在途引用计数归零，`NativeCallable.listener` 的异步消息仍可能滞留在 Dart 事件队列中尚未被消费，此时提前释放原生缓冲区同样导致 UAF。
   - 所有跨 FFI 异步回调必须严格执行：① 原生侧撤销回调注册并置原子停止标志，等待原生侧回调派发计数归零；② **缓冲区所有权显式移交或消费确认**：送入 `NativeCallable.listener` 的负载必须在跨边界前**按值拷贝/显式移交所有权为 Dart 托管字节**（首选），或严格等待 Dart 侧回传**显式消费确认（ACK）**后才允许原生侧回收缓冲区（`NativeFinalizer` 单独无法保证事件队列中滞留指针的生命期，仅作为异常兜底清理）；③ 仅在原生零派发且 Dart 完成队列排空（收到哨兵事件）后，**最后**调用 `NativeCallable.close()`。
3. **`libmpv` GPU 纹理与渲染上下文销毁顺序（按图形后端分流执行器）**：
   - 严禁未解绑纹理直接调用 `mpv_terminate_destroy()`，且**严禁在 `mpv` 渲染更新回调内部重入销毁（防死锁）**。
   - 按图形后端使用专属销毁执行器严格串行化：`(1) 停止提交新帧并注销 mpv_render_context_set_update_callback -> (2) 排空在途渲染任务 -> (3) 等待 Flutter TextureRegistrar.UnregisterTexture(id) 完成回调 -> (4) 调度至后端专属执行器释放 mpv_render_context_free()`——其中 **OpenGL 后端必须切回创建该 `mpv_render_context` 时的同一个 GL 上下文且将其置为当前上下文**（D3D11/Metal 在各自对应的设备/命令队列执行器上释放）-> `(5) 在无活动渲染上下文后调用 mpv_terminate_destroy() -> (6) 销毁底层 GPU 上下文/表面。`
4. **Android `Media3` `SurfaceView` 所有权与线程序列化（`PR #339`）**：
   - `ExoPlayer` 全部方法严格序列化至其单一应用 `Looper`。
   - `SurfaceHolder.Callback.surfaceDestroyed()` 必须在返回前**同步**解绑对应表面（`player.clearVideoSurface(holder.surface)`），并以独立于 `playbackEpoch` 的单调 `surfaceGeneration` 拦截旋转/PiP/TV 焦点切换期间的过期表面回调。
5. **Go `c-shared` / `c-archive` 运行时生命周期与信号共存**：
   - Go 运行时在库加载/构造函数阶段接管部分信号处理器且**不支持 `dlclose` 安全卸载**（golang/go#11100）。
   - 硬约束：每进程最多存在**唯一一个进程级生命周期的 Go 运行时**，绝不卸载 `libpurelive_singbox.so`；启停仅通过可取消 `context.Context` + `sync.WaitGroup` 显式 join 全部服务 goroutine 完成；须在 `T4` 专项测试与 Dart VM / 崩溃捕获器共存时的信号链行为。
6. **FFI 推理超时禁止强行释放（`stopRequested -> quiesced -> disposed`）**：
   - 任何超时时间都无法打断正在执行中的同步 C++/ONNX 推理调用；若超过等待上限强行 `free` 会直接触发 UAF 崩溃。
   - 硬约束：原生模块统一遵循 `stopRequested -> quiesced -> disposed` 三态确认。若同步推理在退出窗口内未返回 `quiesced`，**严禁释放其原生句柄**——在 App 退出场景下将其标记为 **Quarantined（隔离至进程退出由 OS 回收）**；对需要可随时强杀的重量级任务（如桌面录制 `ffmpeg`、桌面独立代理核），统一放进受 OS 托管的独立子进程中隔离。
7. **SQLite WAL 并发、所有者线程关闭与原生版本校验**：
   - `Future.timeout` 无法取消正在阻塞的同步 FFI SQLite 调用，且超时后并发 `close()` 会引发非法连接访问；此外关闭最后一个连接时 SQLite 可能隐式再触发一次阻塞 checkpoint。
   - 硬规则：全部读写与关闭严格在 `DbWriteIsolate` 所有者线程内串行完成：`停止新请求 -> 排空活跃读事务与 finalize 预编译语句 -> 设置有限 sqlite3_busy_timeout（如 250ms）并执行 PASSIVE/TRUNCATE 检查，核对 (busy, log, checkpointed) 三元组 -> 关闭连接时显式控制末连接 checkpoint 策略（防意外二次阻塞）`；若因 OS 强退未能排空，则保留所有者线程不强行跨线程关闭，由下次启动走 SQLite 崩溃安全 WAL 恢复。
   - **原生 `libsqlite3` 版本门禁**：鉴于 SQLite 官方披露多连接 WAL-reset 损坏缺陷影响至 `3.51.2`（需 `>= 3.51.3` 或明确合入修复补丁），`T0/T4` 启动自检必须打印并校验运行时 `SELECT sqlite_version()` 与原生构建来源，并附带并发 WAL checkpoint 回归测试。

#### 3.4.2 诚实分层的退出与子进程回收协议（交互关闭 vs OS 强杀）

| 退出路径 | 平台与触发信号 | 架构保证（诚实边界） | 具体实现机制 |
| --- | --- | --- | --- |
| **路径 A · 交互式优雅关闭** | Windows `WM_CLOSE` / macOS `applicationShouldTerminate` / Linux GTK `delete-event` | 确定性 **`ExitCode = 0`**、`0` 孤儿进程（`T4` 100 次循环门禁） | 走 `AppShutdownCoordinator` 五阶段（`0–100ms` 冻结入口 -> 录制优雅封尾 -> AI/FFI `quiesced` 或 Quarantine -> 纹理注销与后端同上下文释放 `mpv` + 停代理 -> SQLite 所有者线程收尾 + 毁托盘 + `finishClose`） |
| **路径 B · Windows 系统关机/注销** | `WM_QUERYENDSESSION` + `WM_ENDSESSION` | **不依赖返回后的异步定时器**（Windows 可在 `WM_ENDSESSION(TRUE)` 返回后立即杀进程）；保障崩溃可恢复（有界尾损）+ 子进程清零 | 持续增量落盘状态（WAL + 原子分段提交）；`WM_QUERYENDSESSION` 设 `ending_=true` 返回 `TRUE`；`WM_ENDSESSION(FALSE)` 准确回滚；`WM_ENDSESSION(TRUE)` 在消息处理**同步有界窗口内**立即执行原生应急收尾（关闭 JobObject 触发子进程回收、flush 当前录制分段、关环回监听） |
| **路径 C · Android OS 回收与配置变更** | 后台 `SIGKILL` / 旋转 `Activity.onDestroy()` | **承认任意 `SIGKILL` 无法做到零字节无损**；定义明确持久性边界：**最大可接受录制尾损 `<= 1 GOP / <= 2s`（上次原子 flush 分段点）**；配置变更不中断录制与音频 | `Activity` 仅管视觉 `SurfaceView`；`PlaybackSessionService` / `RecordingForegroundService` / `ProcessScope` 拥有播放器、录制与代理；分段写入采用原子提交（`.part -> .ts`）并在 `T4` 跑 `SIGKILL` 崩溃恢复 remux 回归测试 |
| **路径 D · 桌面父进程异常崩溃防孤儿** | Windows 崩溃 / Linux・macOS `SIGKILL` | Windows 通过内核 JobObject 实现强回收；Unix 通过独立存活监督器实现高可靠回收（明确记录外部同时 `SIGKILL` 监督器时的 OS 边界） | **Windows**：JobObject 显式启用 **`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`**，通过 `UpdateProcThreadAttribute` + **`PROC_THREAD_ATTRIBUTE_JOB_LIST`** + `EXTENDED_STARTUPINFO_PRESENT` 在 `CreateProcessW` **创建瞬间原子绑定 Job**（消灭 `CREATE_SUSPENDED` 到赋值间的孤儿窗口），且禁止向子进程继承 `hJob` 句柄；**Linux**：独立存活原生监督器启用 **`prctl(PR_SET_CHILD_SUBREAPER, 1)`** 接管收养孙进程，仅父进程持有带 `O_CLOEXEC` 的生命管道写端，父死 EOF 触发向子进程组（`setpgid`）发 `SIGTERM` -> 宽限 -> `SIGKILL` 并经 `waitpid` 回收全部直系与被收养孙进程；**macOS**：独立存活监督器执行直系子进程 `waitpid` 监管 + `kill(-pgid, SIGTERM/SIGKILL)` 进程组终止升级，脱离孙进程交由 OS（`launchd`）回收；`T4` 专项测试模拟父进程被 `SIGKILL` 强杀含孙进程场景 |

---

## 4. 全量最新依赖与工具链锁表（区分当前基线与历史实测）

> **诚实口径声明**：
> - **当前 `purelive-6.4` 孤儿根（`406006abc`）**：根 `pubspec.yaml` 仅包含 `native/astra_ui` 与 `design/studio64_v2` 两个成员。
> - **历史实测参考（`feat/purelive-6.4-craft @ 7fb8f6ec4`）**：下列 14 包 `pub outdated`、Android arm64 APK v3 构建与 Windows Release `astra.exe` 实跑记录均取自归档分支 `feat/purelive-6.4-craft`；**待 M1–M8 在 `purelive-6.4` 重建 `pl_*` 与 `apps/client` 后，必须按新 commit SHA 与产物摘要重新出具凭证**。

> **主线发布基线**。v6.1.1（6102）使用 Flutter 3.50.4、Dart 3.14.4、Gradle 9.9.4、AGP 9.5.3、Kotlin 2.5.0、JDK 27（JVM 目标 21）与 Android SDK 37.2，依赖含 `hive_ce 2.28.1`、`url_launcher_android 6.3.36`。#361–#365 已全部关闭，依次覆盖 Android 升级签名、TV 设置、多画面字幕、macos-26 通用库和桌面一级切房。Windows 通过 `WS_CLIPCHILDREN` 与带代次标记的启动帧修复冷启动白窗。

### 4.1 完整构建工具链锁表（含 Dart/Android/Rust/Go/Apple/CMake）

| 工具链层级 | 组件 | 锁定版本 / 约束 | 锁定文件与本机实测备注 |
| --- | --- | --- | --- |
| **Flutter / Dart** | Flutter / Dart SDK | **`3.50.4`**（rev `fd84ba6db8`） / **`3.14.4`**（`sdk: ^3.14.4`） | 本机已安装 `C:\Users\123\flutter\bin\flutter.bat` |
| **JVM / Gradle / Kotlin** | JDK / JVM Target / Gradle / AGP / Kotlin | JDK **`27`** / JVM Target **`21`** / Gradle **`9.9.4`** / AGP **`9.5.3`** / Kotlin **`2.5.0`** | JDK `25.0.5.1+2` 与其 Windows 缓存配置仅属归档环境 |
| **Android SDK / NDK / CMake** | Compile/Target/Min SDK · Build-Tools · NDK · CMake | SDK **`37.2`**（`target=37`, `min=26`）· Build-Tools **`37.0.0`** · NDK **`30.0.16248370`** · CMake **`4.4.5`**（唯一版本） | `android/build.gradle.kts` `finalizeDsl` 强锁 `cmake.version="4.4.5"` |
| **Desktop CMake & MSVC** | System CMake / Visual Studio / NuGet | CMake **`4.5.2`**（`CMakeLists.txt`: `3.20`, `cmake_policy(VERSION 3.20...4.0)`） | Windows 构建需 `nuget.exe` 在 `PATH` 且不传 `-v`（避 MSBuild `MSB8066` 误判） |
| **Go 原生代理链** | Go Toolchain + `go.mod` / `go.sum` | **`go 1.24+`**（锁定精确小版本于 `native/singbox_loopback/go.mod`） | Android 编 `c-shared` 16KiB 对齐 `.so`；iOS 编 `XCFramework`（device `arm64` + simulator `arm64`） |
| **Rust 网络链（宿主可选 `rhttp`）** | `rustc` / `cargo` / `Cargo.lock` | 经 `rust-toolchain.toml` 锁定最新 stable + 完整 `Cargo.lock` | 仅 `apps/client` 启用 `rhttp` 传输适配时触发；`pl_net` 纯 Dart 单测零 Rust 依赖 |
| **Apple 构建链** | Xcode / iOS SDK / macOS SDK / CocoaPods・SwiftPM | 在 `.github/workflows/apple.yml` 固定 `macos-26` Runner 与 Xcode 版本 | 无本机 Mac，Apple 实机运行项均标 `[未实测]` |

### 4.2 原生与 Dart 依赖精确锁表（完整 Maven 坐标 + 2026-12-29 `pub.dev` 核验）

| 类别 | 精确坐标 / 包名 | 锁定版本 | 许可证 / 归属备注 |
| --- | --- | --- | --- |
| **Android Media3（精确 Maven 坐标）** | `androidx.media3:media3-exoplayer`、`androidx.media3:media3-exoplayer-hls`、`androidx.media3:media3-exoplayer-dash`、`androidx.media3:media3-exoplayer-rtsp`、`androidx.media3:media3-datasource-okhttp`、`androidx.media3:media3-transformer` | **`1.11.2`** | `Apache-2.0`（`media3-transformer` 同时承担移动端进程内无 `ffmpeg` 子进程 MP4 remux） |
| **Android WebRTC / WebKit / SRT** | `io.github.webrtc-sdk:android`（`compileOnly`）、`androidx.webkit:webkit`、`io.github.thibaultbee.srtdroid:srtdroid-core` | **`150.7871.10`** / **`1.18.0`** / **`1.10.1`** | `BSD-3-Clause` / `Apache-2.0`（配套 `flutter_webrtc 1.7.0`） |
| **跨端播放底层** | `media_kit` / `media_kit_video` -> `libmpv` / `FFmpeg` | **`1.2.6`** / **`2.0.1`** -> **`0.42.0`** / **`9.1`** | 封装 `MIT`；原生二进制附 SBOM + configure flags + 源码来源，禁 `--enable-nonfree` |
| **嵌入式代理核** | `github.com/sagernet/sing-box`（`native/singbox_loopback`） | **`v1.14.12`** | `GPL-3.0-or-later`（遵循 AGPL-3.0 §13 组合条款与商标条款） |
| **端侧 AI（仅 AI Flavor）** | `sherpa_onnx` / `onnxruntime_core` / `onnxruntime_binaries` / `dart_sentencepiece_tokenizer` / `google_mlkit_translation`（仅移动宿主） | **`2.0.4`** / **`0.1.2+onnxruntime-1.32.0`** / **`1.32.0`** / **`1.4.4`** / **`1.0.3`** | 单平台单 ORT 所有者；`Hy-MT3` 权重按需外置下载，配经逐包许可核验的宽松开源模型（Opus-MT/Marian，禁 `CC-BY-NC`）兜底 |
| **网络传输** | `http`（`pl_net` 纯 Dart）+ `rhttp`（宿主可选，Codeberg `Tienisto/rhttp`）+ `cronet_http` / `cupertino_http` | **`1.7.0`** / **`0.19.0`** / **`1.10.3`** / **`3.3.0`** | `BSD-3-Clause` / `MIT` |
| **存储与状态** | `sqlite3`（+ 运行时校验 `libsqlite3 >= 3.51.3` 或补丁来源）/ `riverpod` / `flutter_riverpod` | **`3.9.4`** / **`3.5.0`** / **`3.5.0`** | `MIT`（零 `build_runner`） |
| **桌面宿主与基础库** | `nativeapi 0.6.4`、`window_manager 0.7.2`、`tray_manager 0.9.2`、`wakelock_plus 1.8.2`、`material_ui 1.14.0`、`intl 0.20.3`、`xml 7.4.0`、`crypto 3.0.8`、`cryptography 2.9.0`、`brotli 1.1.0`、`archive 4.8.3`、`image 4.15.1`、`mobile_scanner 7.5.1`、`bonsoir 7.1.6` | 见左侧 | 均经 2026-12-29 `pub.dev` 实时核验为最新稳定版 |
| **E2E 测试** | `patrol` / `Maestro CLI` | **`4.12.0`** / **`2.14.0`** | `Apache-2.0` |

---

## 5. 八客户端宿主架构规范、分发合规与 CI 门禁矩阵

### 5.1 Android 16 KiB 页对齐、W^X 打包策略与全 ELF 审计

1. **全量 `.so` 16 KiB 页对齐门禁（不仅限 `sing-box`）**：
   - `T0/T4` 构建后必须对 APK / AAB split 中**每一个打包的 `.so`**（`libflutter.so`、`libmpv.so`、`libav*.so`、`libpurelive_singbox.so`、`libonnxruntime.so`、`libsherpa-onnx-c-api.so`、`librhttp.so`、`libjingle_peerconnection_so.so`、`libsqlite3.so` 及所有传递 JNI 库）运行 `llvm-readobj` / `readelf -l`，强制验证所有 `PT_LOAD` 段满足 `p_align >= 16384`（`0x4000`），并运行 `zipalign -c -P 16 4` 校验 APK ZIP 对齐，最终于 `T5` 在真实 16 KiB 页设备/模拟器冷启验证。
2. **显式区分 W^X 与 `jniLibs.useLegacyPackaging`**：
   - 现代 Android 打包统一设置 `packaging.jniLibs.useLegacyPackaging = false`（未压缩 16KiB 对齐直接从 APK 内存映射 `dlopen`，避免解压占双倍存储）。
   - Android 10–17 W^X 严禁从可写应用数据目录 `execve` 可执行文件。因此**Android / iOS 移动端录制绝不解压执行外部 `ffmpeg` 二进制**——移动端写入统一由纯 Dart 进程内分段流写入器（`.part -> .ts`/`.flv` 原子提交，最大崩溃尾损 `<= 1 GOP / <= 2s`）承载，MP4 重封装按平台分立实现：**Android 走进程内 `Media3 Transformer 1.11.2`**，**iOS / iPadOS 走原生 `AVAssetWriter` / `AVAssetExportSession`**；仅 Windows / macOS / Linux 桌面端使用受 OS 监督的 `ffmpeg` 子进程。

### 5.2 八端宿主架构约束与分发渠道能力矩阵

| 客户端 | 播放主/备引擎 | 代理交付与 ABI 契约 | 窗口、输入与系统集成红线 | 历史 Issue 闭环 |
| --- | --- | --- | --- | --- |
| **1. Android Phone** | 主：`Media3 1.11.2`<br>备：校验版 `libmpv` | 16KiB 对齐 `jniLibs/<abi>/libpurelive_singbox.so`（零 `VpnService`，进程级单 Go 运行时） | 异形屏安全区单次扣除；PiP 与音频焦点；蓝牙断连暂停；`RecordingForegroundService` 与 `Activity` 解耦 | `#110` `#228` `#325` `#361` `#365` |
| **2. Android Tablet / Fold** | 同上 | 同上 | Jetpack `WindowManager` 铰链/折痕 `DisplayFeature` 流避让；大屏玻璃底栏 | `#4` `#363` |
| **3. Android TV / Fire TV** | 主：`Media3 1.11.2` + `PR #339` `SurfaceView` underlay（同步 `surfaceDestroyed` 解绑 + `surfaceGeneration`） | 同上（方向键选点） | Leanback；`TvTwoStepFocusModel` OK 锁定编辑；`PopScope` + `goBack` 单步返回；统一 10-foot 字号（24/19/15）；冷启不双初始化 `libmpv` | `#357` `#358` `#362` `PR #339` |
| **4. iOS (iPhone)** | 主：`media_kit` (`libmpv 0.42` + Metal) | 版本化 **`PureLiveSingbox.xcframework`**（分立 `ios-arm64` 真机与 `ios-arm64-simulator` 切片、`-force_load` 与符号保留表防 Release 裁剪、单 Go 运行时） | 灵动岛与手势安全区；`AVAudioSession` 后台听播；侧滑返回与拖拽仲裁 | `#5` `#24` `#41` `#42` |
| **5. iPadOS** | 同上 | 同上 | Stage Manager / Split View 连续重算；外接键鼠；多画面唯一转写声源租约 | `#4` `#363` |
| **6. Windows (x64)** | 主：`media_kit` (`libmpv 0.42` + D3D11/ANGLE，严守先注销纹理再于专属执行器释 `mpv_render_context`) | 宿主托管纯环回核心（`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE` + `PROC_THREAD_ATTRIBUTE_JOB_LIST` 原子创建绑定，无句柄继承） | CMake `3.20...4.0`；`ImmAssociateContext` 播放态 IME 隔离；Explorer 重建与 16–80px DPI 托盘；3s 光标隐藏；双 GPU 策略；`WM_CLOSE` 100x `ExitCode=0` + `WM_ENDSESSION` 同步应急收尾 | `#102` `#214` `#238` `#327` `#347` `#359` |
| **7. macOS (arm64)** | 主：`media_kit` (`libmpv 0.42` + Metal) | 宿主托管纯环回核心（独立存活原生监督器 + 生命管道 + 进程组收割） | 顶部左侧固定 `78px` 交通灯避让与拖动标题栏；`NSWindowOcclusionState` 遮挡不误停；菜单栏与 `Cmd` 快捷键 | `#58` `#296` `#328` `#364` |
| **8. Linux (x64/arm64)** | 主：`media_kit` (`libmpv 0.42` + VAAPI/Vulkan) | 宿主托管纯环回核心（独立存活原生监督器 + 排他父写端生命管道 + `setpgid` 升级强杀与收割） | CMake `3.20...4.0`；Wayland 原生 CSD 装饰与拖动；PipeWire/PulseAudio；VAAPI 硬解回退；MPRIS D-Bus | `#266` `#283` `#300` |

#### 分发渠道能力隔离矩阵（Sideload vs Google Play vs Apple App Store）

| 能力项 | **Sideload / GitHub Releases（Android・桌面）** | **Google Play Flavor（Android）** | **Apple App Store Flavor（iOS/iPadOS/macOS）** |
| --- | --- | --- | --- |
| 应用内自更新 / APK 安装 | **开启**（多镜像 + 独立 Ed25519 签名清单 + API 26–37 签名预检） | **编译期完全移除**（禁用 `REQUEST_INSTALL_PACKAGES`，仅走 Play App Updates） | **编译期完全移除**（遵守 Apple §2.5.2，仅走 App Store 更新） |
| 外部可执行代码 / 运行时下发 `.so`/`.jar` | 构建期校验随包封装，运行期禁下发未签名代码 | **禁止运行期下载任何可执行代码**；全部原生 `.so` 仅通过基础 AAB 或受支持的 Play Feature Delivery 动态功能模块交付（**Play Asset Delivery 明确禁止包含可执行代码，仅用于非可执行模型权重与字体等数据资产**） | **严禁下载可执行代码**（§2.5.2）；全部二进制静态随审 |
| 直播录制 / 代理核心 / 后台运行 | 全功能开放（遵循 AGPL-3.0 源码义务） | 遵循 Google Play 版权与网络政策按需配置 | **独立提交审核能力清单**（§2.5.4 仅声明后台音频、§5.2.3 第三方录屏/下载合规裁剪、§5.4 代理功能按需剥离或申报，不以“环回”自称豁免） |
| 端侧翻译模型权重 | 按需下载 Hy-MT3 非可执行权重，逐包核验许可 | 仅数据权重，同左 | 仅数据权重，同左 |

### 5.3 Android 签名隔离、API 26–37 签名预检与可信更新（`#361` & `#362(4)`）

1. **双包名构建隔离**：
   - 默认构建（Debug / Profile / 未声明身份的本地 Release）：`applicationId = "com.mystyle.purelive.astra"`，与正式版并存安装，零数据覆写风险。
   - 正式升级构建：必须显式传 `-PpureliveReleaseIdentity=upgrade`，Gradle 强校验 `versionCode > 10000` 与正式 Release Keystore 存在。
2. **兼容 API 26–37 与密钥轮换/多签名者的签名预检（`#361`）**：
   - **API 28+**（Android 9–17）：调用 `PackageManager.GET_SIGNING_CERTIFICATES` 读取 `SigningInfo`，**显式按签名者数量分支**：
     - 若 `signingInfo.hasMultipleSigners() == true`（此时 `signingCertificateHistory` 恒为 `null`）：执行候选包与已安装包的 `apkContentsSigners` 完整集合精确相等比对；
     - 若 `signingInfo.hasMultipleSigners() == false`：利用 `signingCertificateHistory` 校验前向密钥轮换谱系（已安装签名证书须位于候选包合法签名历史链中），避免官方轮换密钥时误杀升级。
   - **API 26–27**（`minSdk=26` 覆盖范围）：优雅降级调用 `PackageManager.GET_SIGNATURES` 核对完整签名集合。
   - 同步核验 `packageName` 一致性、版本号单调不降级（API 28+ 用 `longVersionCode`，API 26–27 经 `PackageInfoCompat.getLongVersionCode()` 兼容读取），以及安装包 SHA-256 摘要。
3. **独立密码学认证的发布清单与多镜像回退（`#362(4)`）**：
   - 客户端内置固定的发布公钥（Ed25519）；所有镜像源（`GitHub Release API` -> `jsDelivr CDN` -> 镜像源，单源超时 `<= 8s`）返回的更新清单必须先通过离线 Ed25519 签名验证，再核对安装包 SHA-256，防止被劫持的第三方镜像下发篡改包。

### 5.4 八端 CI 与实证门禁矩阵（凭证与 commit 强绑定）

| 验证域 | 当前 `purelive-6.4`（`406006ab`）真实状态 | M0–M8 演进门禁要求（须带 commit + 产物 SHA-256 凭证） |
| --- | --- | --- |
| **静态 DAG 与字体门禁（`T0`）** | `check_deps.py` 已同步 16 节点 / 35 边与每模块 SDK 策略，扫描当前 2 模块（183 文件）0 违规；**M0 须升级至 v2 补齐 3 项缺口**（`deps_policy.json` / `--milestone` / 数值棘轮与传递校验） | 每里程碑传 `--milestone M(k)`，强制检查必选模块清单、16KiB 全 ELF `PT_LOAD`、Standard 零 AI 产物、零 `__pycache__`、零豆腐 cmap |
| **Pure Dart 核心与状态机（`T1`）** | 尚无 `packages/pl_*`（`[待 M0–M5 实施]`） | `dart analyze` 0 告警 + 35 源解析/四时域/代理引导无环/SQLite WAL 并发单测，新增测试 `<= 1.0x` |
| **共享 UI 与 Studio 6.4（`T2`/`T3`）** | `native/astra_ui` + `design/studio64_v2`（10,420 画布）已在当前分支落地 | 12 视口零溢出矩阵 + `diff_audit.py` SSIM `>= 0.995` + `281/281` 扩展路径回放 |
| **Windows x64 宿主（`T4`）** | 当前 `purelive-6.4` 尚未建 `apps/client`（`feat/purelive-6.4-craft` 历史曾验证 `astra.exe ExitCode=0`，**不可直接抵扣新分支**） | M3+ 在 `purelive-6.4` 重建后重跑真实 Release 启动 + 100x `WM_CLOSE` 退出码 `0` + 父进程 `SIGKILL` 孙进程零孤儿门禁 |
| **Android Phone / Tablet / TV（`T4`/`T5`）** | 当前 `purelive-6.4` 尚未建 `apps/client`（`feat/purelive-6.4-craft` 历史曾编出 arm64 APK v3，真机 `[未实测]`） | M3+ CI/本机编出 `sideload` 与 `play` 双风味 + 16KiB ELF 审计；真机（OnePlus Phone + Sony TV 物理遥控器）执行 `T5` 前一律标 `[未实测]` |
| **iOS / iPadOS / macOS / Linux（`T4`/`T5`）** | Apple/Linux 真机在本机均为 **`[未实测]`** | `macos-latest` CI 验证 `XCFramework` Release 符号保留与编译；`ubuntu-latest` CI 验证 CMake `4.x` + Wayland/Xvfb 退出码 `0`；无真机实测结果绝不冒充已验证 |
