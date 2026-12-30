# PureLive 6.4 · 从零重构执行总蓝图（`MASTER_BLUEPRINT_64`）

> **权威基线**：干净孤儿分支 `purelive-6.4`（当前根 `pubspec.yaml` 仅含 `native/astra_ui` 与 `design/studio64_v2` 两个成员，`packages/pl_*` 与 `apps/client` 按本文 `M0 -> M8` 顺序从零洁净实施）。
> **定位**：本文是面向架构师（Neon）、执行工程师（Astra 6.3 `high`/`xhigh`）与任意后续协作模型的**单一总导航与里程碑执行剧本**。每一条依赖边界、视觉参数、合规条款与验证数字均与下表 4 大支柱文档及可执行 `test_plan/` 引擎严格对齐，零口径漂移。

---

## 1. 权威文档总导航与可执行资产地图

### 1.1 八大核心规范文档

| 文档 | 核心职责 | 生效范围 / 绑定约束 |
| --- | --- | --- |
| [**MASTER_BLUEPRINT_64.md**](MASTER_BLUEPRINT_64.md) *(本文)* | 执行总纲、架构/设计/验证三合一摘要、M0–M8 分步实施剧本、弱模型日常速查卡与风险台账 | 全局里程碑顺序与分工总控 |
| [**ARCHITECTURE_64.md**](ARCHITECTURE_64.md) | 三代代码库复盘、22 开源仓库/21 包实测选型、16 节点零环依赖 DAG、原生 FFI/退出协议、AGPL-3.0/HY-MT/商店合规、最新工具链锁表与 8 端宿主规范 | 架构宪法，与 `test_plan/check_deps.py` 强绑定 |
| [**FEATURE_DESIGN_64.md**](FEATURE_DESIGN_64.md) | Single-Source UI 收敛协议、12+1 视觉支柱、90/8/2 色板、Impeller GLSL 液态玻璃、8 大动效原语、14 大功能域（含 35 源生态、`live_proxy`、`live_translate v2`）与 8 客户端交互规范 | 产品与视觉宪法，驱动 `native/astra_ui` 与 Studio 6.4 |
| [**VERIFICATION_PROTOCOL_64.md**](VERIFICATION_PROTOCOL_64.md) | 双信任域（`DEV_LOCAL` / `CERTIFIED_CI`）与 `POLICY_LOCK`、12 维 32,000+ 组合矩阵、T0–T5 六层无 Mock 金字塔、19 项严格指标词典、8 条反作弊铁律与 3 轮止损升级剧本 | 认证与防偷懒宪法（`policy_version: pl64-verify-v2`） |
| [**BLUEPRINT.md**](BLUEPRINT.md) | 六区直播间、48 工作区跨端映射、同源渲染原则与历史批量巡检口径 | 与 `FEATURE_DESIGN_64.md` 协同作为交互细则参照 |
| [**ZONES.md**](ZONES.md) | 功能分区划分、拖放换位、锁定（`pins`/`frozen`/`cardFreeze`）与跨区权限规则 | 新页面与直播间自定义布局的强制起点 |
| [**SURFACES.md**](SURFACES.md) | 浮层/面板/短菜单/对话框载体选型、圆角阶梯、触控热区与 13 项检查清单 | 与 `PanelHost64` / `SurfaceScale64` 强对齐 |
| [**ACCEPTANCE.md**](ACCEPTANCE.md) | `U / V / D / M / E / R` 集合闭环定义、视觉基线审批规则与双轮独立认证契约 | 与 `VERIFICATION_PROTOCOL_64.md` 共同构成发版签收锁 |

> 辅助参考与静态资产：[RESEARCH.md](RESEARCH.md)（历史依据与取舍）、[workspaces.csv](workspaces.csv)、[actions.csv](actions.csv)、[room-cases.csv](room-cases.csv)、[`design/studio64_v2/`](../studio64_v2/README.md)（`10,139` 锁定基准 + `511` 6.4+ 扩展 = **`10,650` 画布 / `1,171` 身份 / `11` Feature Packs / `327/327` 变体阶段 SHA-256 互异 / `511/511` 交互路径 `0` 报错**，已同步 `origin/master v6.1.1+6102` `413f5467c`）。

### 1.2 可执行验证与门禁工具链（`design/blueprint64/test_plan/`）

| 文件 | 角色 | 当前实测基线（`purelive-6.4`） |
| --- | --- | --- |
| [`test_plan/matrix_spec.json`](test_plan/matrix_spec.json) | 12 维正交规格（`8/10/8/36/9/12/6/10/20/7/8/7`）、域约束、6 级 Tier、9 个 Milestone 与 62 个 `#4..#365` 历史锚点 | `schema: purelive-6.4-matrix-v1`，`seed: 20260604` |
| [`test_plan/generate_matrix.py`](test_plan/generate_matrix.py) | 确定性生成 **`32,000`** 条唯一原子票据 JSONL（gitignored 于 `test_plan/build/tickets.jsonl`）及 `--next` 单票派发器 | `8,548 / 8,548` 合法二元组 = **`100.0%`**、`62/62` 锚点，SHA-256 `d47a299f4ecf...` |
| [`test_plan/matrix_summary.json`](test_plan/matrix_summary.json) | 已提交的精简统计摘要（`10,820 B`）：按 Tier/Milestone/Client/Platform/Priority/Hotspot 精确分布与 6 级样票 | `T0:309 · T1:2,539 · T2:5,617 · T3:4,566 · T4:10,308 · T5:8,661` |
| [`test_plan/verify_receipts.py`](test_plan/verify_receipts.py) | 反偷懒加密证据门禁：校验 Schema、`git_sha`、产物 SHA-256、T4/T5 零 Mock（`INVALID_SHORTCUT`）、阈值、仅人类豁免（`UNAUTHORIZED_AI_WAIVER`）与里程碑锁 | 全程 `python -B -X utf8`，零 `__pycache__` |
| [`test_plan/check_deps.py`](test_plan/check_deps.py) | `#190` 16 节点 / 35 边零环依赖 DAG 守卫 + 每模块 SDK/包禁令 + `native/astra_ui` 单源隔离 + 新文件 `<= 800` 行阻断（M0 接入 `deps_policy.json`、`--milestone` 与数值棘轮） | 当前 2 成员基线 `183` 文件 `0` 违规（15 Dart 包 + `singbox_loopback`） |
| [`test_plan/test_verification_engine.py`](test_plan/test_verification_engine.py) | 验证引擎自身标准库 `unittest` 回归套件（防门禁退化） | `7/7 OK`（`0` 第三方依赖） |

---

## 2. 核心架构、设计与合规决策一屏速览

### 2.1 16 节点零环依赖分层架构（`#190` 铁律）

- **Layer 0（零依赖纯契约，1 包）**：`packages/pl_contracts`（纯 DTO 含 `RoomLayoutDto`、四套微秒 `extension type` 时域、`HttpTransportPort` / `ProxyPolicy` / `AudioTapPort`；严禁 Flutter、IO、FFI）。
- **Layer 1（纯底座与单一 UI 真源，4 包）**：
  - `packages/pl_net`（`http 1.7.0`、`BootstrapDirectHttpClient` 与读取不可变 `ProxyRoutingSnapshot` 的 `PolicyRoutedHttpClient`，隔断代理初始化死锁；禁直接依赖 `rhttp`/Flutter）；
  - `packages/pl_storage`（`sqlite3 3.9.4` WAL 单线程串行写入器 + 运行时校验 `sqlite_version() >= 3.51.3` + WebDAV 7 类凭据隔离；禁依赖 `astra_ui`）；
  - **`native/astra_ui`（Single-Source UI 唯一真源）**：Studio 6.4 与 `apps/client` 100% 共用同一棵 Flutter Widget 树、字体（`NotoSansSC.ttf`/`StudioHangul`/`PureLiveMedia.ttf`）与着色器（`liquid_glass_64.frag`），彻底消灭历史上 `packages/presentation/lib` 125 文件仅 2 个（`1.6%`）导入 `astra_ui` 的双轨漂移；
  - `native/ort_shared`（单平台单 `libonnxruntime 1.32.0` 所有者契约）。
- **Layer 2（领域内核与原生桥，7 Dart 包 + 1 非 Pub Go 制品）**：
  - `packages/pl_proxy`、`packages/pl_providers`、`packages/pl_media`、`packages/pl_translate`：**全部纯 Dart，且仅允许依赖 `pl_contracts` 与 `pl_net`**，严禁 Layer 2 横向互导（跨领域编排归 `pl_app_core`）；
  - `native/ort_apple`（`-> ort_shared`）、`native/speech_standard`（`-> pl_contracts`，零 AI 原生依赖）、`native/speech_ai`（`-> pl_contracts, ort_shared`）；
  - `native/singbox_loopback`（非 Pub Go `c-shared`/`XCFramework` 环回核心，仅由 `apps/client` 链接打包）。
- **Layer 3（应用状态与编排，1 包）**：`packages/pl_app_core`（纯 Dart + 手写 `riverpod 3.5.0` `Notifier`/`AsyncNotifier`/`.family`，零 `build_runner`、零 Flutter/UI；汇总 7 个 `pl_*` 投影不可变 ViewModel 并驱动 `AppShutdownCoordinator`）。
- **Layer 4（宿主与工作台，2 包）**：
  - `apps/client`（薄 8 端宿主：装配 `pl_app_core -> astra_ui`，宿主层按需注入 `rhttp 0.19.0` / `Media3 1.11.2` / `media_kit 1.2.6` / `google_mlkit_translation 1.0.3`；Standard 与 AI 风味使用独立完整 `pubspec.yaml` 隔离并经 `dart pub deps --json` 校验，严禁导入 `studio64_v2`）；
  - `design/studio64_v2`（仅依赖 `native/astra_ui` + `material_ui`）。

### 2.2 开源三选一《选型结论》与合规红线

| 领域 | 选型决策 | 选定方案与关键约束（2026-12-29 实测核验） |
| --- | --- | --- |
| **直播聚合（35 源）** | **② 深度优化移植** | 净室拆薄落入 `pl_providers`（按站点 `catalog`/`playback`/`chat`/`replay` 拆薄 `<= 600` 行），以 `streamlink 8.7.0` 为海外反风控参照；不复用已停维且仅 4 站的 `dart_simple_live` |
| **视频播放** | **① 直接复用双引擎** | Android/TV 主用 **`Media3 1.11.2`**（含 `PR #339` `SurfaceView` underlay 与进程内 `Media3 Transformer` 重封装）；桌面/iOS 主用 **`media_kit 1.2.6` + `media_kit_video 2.0.1`**（`libmpv 0.42.0` + `FFmpeg 9.1`）；拒绝闭源 `fvp/libmdk` 作主引擎 |
| **嵌入式代理** | **① 复用内核 + ② 移植编排** | **`SagerNet/sing-box v1.14.12`** 纯 `127.0.0.1` 环回封装（零 Android `VpnService` 冲突）+ 移植三模式与三阶段直播测速；拒绝接管系统 TUN 的 `FlClash`/`hiddify-app` |
| **端侧 ASR / MT** | **① 复用分层 + ② 移植编排** | 与主线 `v6.1.1+6102` Cat 1–4 对齐：ASR 组合 **`Silero VAD v6.3` + `sherpa_onnx 2.0.4`（X-ASR 480ms / Paraformer / SenseVoice / Parakeet / Nemotron / Dolphin / CT-Transformer）+ `Peel Listen 1` + `purelive_tinyasr` Rust FFI（`TinyLID v10` 3.7MB 78语 + `TinyASR v10` 11包）**；MT 全面升级至全球无地域限制 **Apache-2.0 `Tencent Hy-MT3`（1.8B 内置 / 7B & 30B-A3B 经内置 Desktop Companion `18765` / Ollama / `llama-server` 卸载，淘汰旧 `HY-MT 1.5`）** + `ML Kit` / Apple 原生 / Opus-MT + BYOK 云端（9 语音预设）；同步四区字幕、全形态小窗翻译与四层静音门控 |
| **网络 / 存储 / 状态 / E2E** | **① 组合复用（零代码生成）** | `http 1.7.0`（`pl_net`）+ 宿主可选 `rhttp 0.19.0`（Codeberg 主仓）；`sqlite3 3.9.4` 直连 FFI（拒 `drift`）；手写 `riverpod 3.5.0`；`patrol 4.12.0` + `Maestro cli-2.14.0` |
| **许可与渠道合规** | **强硬门禁** | 根协议 **GNU AGPL-3.0**（§13 兼容 `GPL-3.0-or-later`，履行 Corresponding Source 与商标条款）；`mpv`/`FFmpeg` 每产物附 **Artifact SBOM** 且禁 `--enable-nonfree`；`Hy-MT3`（1.8B/7B/30B-A3B）与 `purelive_tinyasr` 均为 **Apache-2.0** 全球无地域限制，硬阻断退役旧 `HY-MT 1.5` 与 `CC-BY-NC-4.0` 权重；严格分立 `Sideload` / `Google Play`（禁下发可执行代码，Play Asset Delivery 仅限非可执行权重）/ `Apple App Store` 三风味 |

### 2.3 统一最新本机工具链锁表

- **Flutter / Dart**：`3.50.4` / `3.14.4`（`sdk: ^3.14.4`）
- **Android 链**：JDK `25.0.5.1+2` / JVM Target `21` / Gradle `9.9.4` / AGP `9.5.3` / Kotlin `2.5.0` / SDK `37.2`（`min=26, target=37`） / Build-Tools `37.0.0` / NDK `30.0.16248370` / Android CMake **`4.4.5`**（唯一锁定版） / `Media3 1.11.2` / `webrtc-sdk 150.7871.10` / `webkit 1.18.0` / `srtdroid 1.10.1`（Windows 本机必设 `GRADLE_USER_HOME=F:\Caches\gradle` 与 `kotlin.incremental=false`）
- **桌面与原生链**：System CMake **`4.5.2`**（`cmake_policy(VERSION 3.20...4.0)`）、Go `1.24+`（`sing-box v1.14.12`）、Rust stable（`rhttp 0.19.0`）、`nativeapi 0.6.4`、`window_manager 0.7.2`、`tray_manager 0.9.2`、`onnxruntime 1.32.0`、`sherpa_onnx 2.0.4`

---

## 3. 端到端 `M0 -> M8` 分步重构实施剧本（总计 `32,000` 原子票据）

> **铁律**：每里程碑票据数直接锁定自 [`test_plan/matrix_summary.json`](test_plan/matrix_summary.json)（总计 `32,000` 唯一 12 维场景，`8,548 / 8,548` 二元组 `100.0%` 覆盖、`62 / 62` 历史锚点全覆盖：`T0:309 · T1:2,539 · T2:5,617 · T3:4,566 · T4:10,308 · T5:8,661`）。
> **硬解封规则**：**`M(k)` 中全部 P0/P1 票据经 `verify_receipts.py --check-milestone M(k)` 清零（正式签收须完成 `CERTIFIED_CI` 双轮独立认证且 `keys(R) ∪ keys(W) == keys(E)`）前，严禁启动 `M(k+1)`！**
> **分工红线**：Neon（极高）负责架构定稿、全部 UI 视觉/交互/看图验收与真机实跑；Astra 6.3 `high` 负责 `<= 5` 文件高危纯非 UI 编码（并发状态机、FFI/子进程清理、安全校验、二进制/流媒体解析）+ 定向单测（`test_ratio <= 1.0x`）；Astra 6.3 `xhigh` 仅用于里程碑收口只读终审（3 轮止损）。

| 里程碑 | 票据数 | 主攻层与包 | 核心交付物与 Neon / Astra 分工 | 必过退出门禁与硬解封条件 |
| --- | ---: | --- | --- | --- |
| **`M0`**<br>洁净治理与契约起跑 | **`309`**<br>(`T0:309`) | `tools/gate/`<br>`test_plan/`<br>`packages/pl_contracts` | **范围**：在 `check_deps.py`（已同步 16 节点 / 35 边零环 DAG 与每模块 SDK 禁令）基础上升级至 v2（抽离单一机器策略 `deps_policy.json`、加入 `--milestone M(k)` 非空必选模块门禁、逐风味 `dart pub deps --json` 与 `LEGACY_LINE_CEILINGS` 数值棘轮）；搭建外部 `POLICY_LOCK` 与 CI 骨架；初始化纯 Dart `packages/pl_contracts`（DTO 含 `RoomLayoutDto`、四时域 `extension type`、全部端口接口）。<br>**分工**：Neon 定契约与 CI 结构；Astra `high` 编写 `check_deps.py v2`、`pl_contracts` 模型及边界单测。 | `python -B -X utf8 design/blueprint64/test_plan/check_deps.py`<br>`dart analyze packages/pl_contracts && dart test packages/pl_contracts`<br>`verify_receipts.py --check-milestone M0` 返回 `0`（T0 `100%`，`0` 豁免）。 |
| **`M1`**<br>网络、存储与核心会话 | **`396`**<br>(`T1:197/T2:199`) | `packages/pl_net`<br>`packages/pl_storage`<br>`packages/pl_app_core` | **范围**：`pl_net`（`BootstrapDirectHttpClient` 与读取原子 `ProxyRoutingSnapshot` 的 `PolicyRoutedHttpClient`、WS 指数退避 `#326`、Brotli）；`pl_storage`（`sqlite3 3.9.4` 单所有者线程 WAL 串行器、`sqlite_version() >= 3.51.3` 门禁、显式 SQL 迁移、`SecretStore`、WebDAV 7 类凭据隔离、多镜像 Ed25519 更新清单验签 `#362(4)`）；`pl_app_core`（手写 Riverpod `3.5.0` 会话状态机与 `AppShutdownCoordinator`）。<br>**分工**：Astra `high` 按 `<= 5` 文件小单并发交付 `pl_net` / `pl_storage` / 退出协调器；Neon 审接口与并发安全。 | `check_deps.py`（零 Flutter/IO 越界）；`pl_net`/`pl_storage`/`pl_app_core` 单测 + WAL 并发压测 + 7 类凭据剔除负向控制 `100%` 通过；`verify_receipts.py --check-milestone M1` 返回 `0`。 |
| **`M2`**<br>35 直播源与 IPTV 生态 | **`796`**<br>(`T1:379/T2:417`) | `packages/pl_providers` | **范围**：净室拆薄落地全部 **35 直播源**（18 国内直连 + 16 海外代理）+ **IPTV/EPG/RTP**（`#6/#48`）+ 统一链接解析器（`#18/#29/#246`）+ 35 源弹幕/礼物 `GiftTier`/7 档多币种 SC/粉丝牌/7TV 表情/撤回态/回放解析；每站点拆 `catalog`/`playback`/`chat`/`replay`（单文件 `<= 600` 行）并配脱敏真实载荷夹具。<br>**分工**：Astra `high` 分批并发移植并补脱敏夹具单测（`test_ratio <= 1.0x`）；Neon 统领站点契约、能力矩阵与 `platforms.all35_matrix` 对账。 | `check_deps.py` 确认 `pl_providers` 仅依赖 `pl_contracts`+`pl_net`；35 源脱敏夹具解析 `100%` + P0 解析状态机 `mutation_kill_pct >= 85%`；`verify_receipts.py --check-milestone M2` 返回 `0`。 |
| **`M3`**<br>双引擎媒体与单源直播间 | **`462`**<br>(`T1–T4`) | `packages/pl_media`<br>`apps/client`（媒体适配）<br>`native/astra_ui/room64` | **范围**：`pl_media`（播控状态机、FLV/HLS/fMP4/TS 容器抽流、直播回看 `#215`、VOD `Anchor-Locked ±10s` `#360`、150% 超额增益 `#349`、进程内原子分段录制 `.part->.ts` 与低盘护栏 `#239`）；宿主层接入 Android `Media3 1.11.2`（`PR #339` `SurfaceView` + `Media3 Transformer` 重封装）与桌面/iOS `media_kit 1.2.6`（`libmpv 0.42` + `FFmpeg 9.1` 严格纹理注销同上下文销毁序列）；首次在 `apps/client` 单源直挂 `PortraitRoom64`。<br>**分工**：Astra `high` 负责容器抽流、缓冲/回看状态机与 FFI 销毁顺序；Neon 负责 `room64` 单源联调、SBOM 核验与本地合成流 T4 实跑。 | 本地合成 FLV/HLS/DASH/RTP 真实播放 T4（零 Mock、`run_nonce` 水印核验、`p99 <= 16.6ms`、`exit_loop_runs >= 10`、`orphan_procs == 0`、`SIGKILL` 录制恢复）；`verify_receipts.py --check-milestone M3` 返回 `0`。 |
| **`M4`**<br>零冲突 `sing-box` 环回代理 | **`735`**<br>(`T1–T4`) | `packages/pl_proxy`<br>`native/singbox_loopback`<br>`apps/client`（代理宿主） | **范围**：`native/singbox_loopback`（Go `1.24+` + `sing-box v1.14.12` 纯 `127.0.0.1` 环回校验、Android 16KiB `PT_LOAD` `.so` + iOS `XCFramework` + 桌面受管进程/JobObject/Subreaper）；`pl_proxy`（订阅解析、三模式、三阶段直播测速、35 源直连/代理分流、断流自动秒切、不可变 `ProxyRoutingSnapshot`）；与 `RoomPlan` 原生 `vpn` 槽位端到端接线。<br>**分工**：Astra `high` 负责 Go 环回桥、桌面进程防孤儿监督与测速状态机；Neon 负责直播间快切面板、ELF 16KiB 审计与真实 `sing-box` T4 压测。 | 全 `.so` `llvm-readobj` 16KiB `PT_LOAD` + `zipalign -c -P 16 4` 全绿；T4 真实 `sing-box` 环回转发 `run_nonce` 响应头核验、`failover_ms <= 1500ms`、父进程 `SIGKILL` 零孤儿、零 `VpnService` 冲突；`verify_receipts.py --check-milestone M4` 返回 `0`。 |
| **`M5`**<br>四区实时翻译与端侧 AI | **`5,943`**<br>(`T4:1,373`) | `packages/pl_translate`<br>`native/{ort_shared,ort_apple,speech_standard,speech_ai,purelive_tinyasr}` | **范围**：将原 `3,894` 行巨石拆薄为四时域同步、四区显示与双语翻转、全形态小窗翻译与防遮挡迷你字幕、Owner-Scoped 租约与 `roomKey+sourceText` 跨房隔离、`MultiviewLease`（`#363`）及四层静音防幻觉门控；落地 `Silero VAD v6.3` + `sherpa_onnx 2.0.4`（X-ASR 480ms / Paraformer / SenseVoice / Parakeet / Nemotron / Dolphin / CT-Transformer）+ `Peel Listen 1` + `purelive_tinyasr` Rust FFI（`TinyLID v10` 3.7MB/78语 + `TinyASR v10` 11包）+ **Apache-2.0 `Hy-MT3`（1.8B 内置 / 7B & 30B-A3B 经桌面内置 Companion `18765` 卸载，逐包许可与 SHA-256 核验，并提供旧版受限 `HY-MT 1.5` 一键退役清理）** + `ML Kit`/Apple 原生/Opus-MT + BYOK 云端（9 语音预设）；落地 Standard vs AI 独立风味构建清单。<br>**分工**：Astra `high` 负责四时域、VAD/静音门控、`purelive_tinyasr`/Companion 协议、Owner 租约与 ORT 单所有者桥接；Neon 负责顶固预览设置页、四区/小窗字幕 UI 与真实 WAV 端到端 T4 实测。 | Standard 风味 `dart pub deps --json` 与产物零 `.onnx`/AI `.so`；T4 真实 `sherpa-onnx`/`purelive_tinyasr`+`Hy-MT3` 管道核验 `run_nonce` 语音转录 + 60s 静音 **`silence_hallucinations == 0`** + 跨房零串味；`verify_receipts.py --check-milestone M5` 返回 `0`。 |
| **`M6`**<br>全页单源 UI 收敛与视觉门禁 | **`4,064`**<br>(`T2:2,076/T3:1,988`) | `native/astra_ui`<br>`apps/client`（全页装配）<br>`design/studio64_v2` | **范围**：将 Home/Following/Popular/Areas/Search、Portrait Zone 4/5/6（5 标签游标、7 档多币种 SC 倒计时轨、筛选/标记 `#244`/屏蔽 `#320`/场记 `#232`、回底胶囊）、35 平台视觉基因/礼物连击/富文本 BiDi、Multi-View（`#32/#352/#363`）/PiP（`#325`）、录制/回放/IPTV/定时睡眠、设置/备份/多镜像更新、老板键隐私与 14 语言 2.5x 膨胀全部经 `native/astra_ui` 单源装配进 `apps/client`（达成 **100% UI 同源率**，淘汰旧双轨代码）。<br>**分工**：**100% UI 视觉、排版、动效与看图验收归 Neon**；Astra `high` 仅辅写纯 ViewModel 投影与无 UI 回归测试。 | `NotoSansSC.ttf` 全仓 `tofu_glyphs == 0`；T2 10 视口+断点 × `2.0x` × DE/RU `2.5x` × RTL × `0.55x` 缩放拖拽 `render_overflow == 0`；T3 Studio `10,650+` 帧 `diff_audit.py` 签名金图 `ssim >= 0.995`、`unresolved_diffs == 0`、`511/511` 路径 `0` 报错；`verify_receipts.py --check-milestone M6` 返回 `0`。 |
| **`M7`**<br>8 端原生宿主与 Beta 压测 | **`10,587`**<br>(`T4:4,315/T5:4,273`) | `apps/client/{android,ios,macos,windows,linux}`<br>`tools/gate/` | **范围**：逐端闭环全部 8 客户端原生宿主能力——Android Phone/Fold（铰链 `24dp`）/TV（`#362` 两段式确定键、`#357` 单次 Back、`#358` 10-foot 字号、`PR #339`）、iOS/iPadOS（灵动岛、Stage Manager、`XCFramework` Release 符号保留）、Windows（`16–80px` 托盘 `#359`、IME 隔离 `#238`、3s 隐藏光标 `#347`、双 GPU `#327`、多屏连动 `#102/#214`、`WM_CLOSE`+`WM_ENDSESSION`）、macOS（`78px` 交通灯 `#364/#328`、遮挡不暂停 `#58`）、Linux（Wayland CSD `#283`、PipeWire `#266`、VAAPI `#300`、MPRIS）；接入 `Patrol 4.12.0` + `Maestro 2.14.0` + 桌面退出循环驱动。<br>**分工**：Neon 负责跨端 UI/体验与真机/桌面实跑；Astra `high` 负责原生平台通道、JobObject/Subreaper 与退出/进程树测试。 | T4 全端零 Mock：`exit_loop_runs >= 100`（`100% ExitCode=0, orphan_procs == 0, wer_crashes == 0`）、500 条/秒弹幕风暴 60Hz `p99 <= 16.6ms` / 120Hz `p99 <= 8.3ms`、`mem_drift_mb_30m <= 5.0MB`、T1 `mutation_kill_pct >= 90%`、`T0–T4 100%`；`verify_receipts.py --check-milestone M7` 返回 `0`。 |
| **`M8`**<br>真机签收、双轮认证与正式发版 | **`8,708`**<br>(`T4:4,320/T5:4,388`) | 全仓冻结发布 + Sideload / Play / App Store 三轨道 | **范围**：冻结候选构建并按三渠道（Sideload / Google Play / Apple App Store）产包；执行物理真机 T5（OnePlus 手机、Sony Android TV 实体遥控器、iPhone/iPad、Windows/macOS/Linux 实机）、2h 连续 Soak（`soak_mem_growth_mb <= 10.0MB`、`crash_rate_pct == 0.0%`）、35 平台实播抽烟、Android API 26–37 签名预检与升级测试（`#361`）、AGPL-3.0 源码包与 mpv/FFmpeg Artifact SBOM 终审、Astra 6.3 `xhigh` 全局终审与 **`CERTIFIED_CI` Round 1 + Round 2 双轮独立认证**。<br>**分工**：Neon 统领真机验收、SBOM 核对与发版；Astra 6.3 `xhigh` 执行全局只读终审（`NO_BLOCKING_DEFECTS`）。 | `T0–T4 100%`（`0` 豁免）；目标端 `T5 P0/P1 100%` 实测闭合（缺硬件项保留在分母 `E` 标 `[未实测]`，仅允许人类私钥签批 `<= 1%` 未过期豁免）；`Round 1` 与 `Round 2` 独立闭合且每条视觉凭证含 `reviewer_id`；`apksigner verify` + `inspect_apk()` 全绿后正式发版。 |

---

## 4. 弱模型日常执行速查卡（5 条机械指令循环）

> 任何执行代理（含轻量模型）均严禁跳步骤、严禁自改 `test_plan/` 或手填 `[x]`，只需在仓库根目录循环执行以下 **5 条命令**（全程必带 `python -B -X utf8`，严禁生成 `__pycache__`）：

```powershell
$M = "M0"                                                      # 仅可推进当前未锁定的里程碑 M0..M8
$T = "design/blueprint64/test_plan/build/tickets.jsonl"
$R = "design/blueprint64/test_plan/build/receipts"

# 1. 生成冻结票据集（32,000 条，100.0% 二元组覆盖）
python -B -X utf8 design/blueprint64/test_plan/generate_matrix.py --out $T

# 2. 仅领取当前里程碑「下一张」原子票据（禁止挑软柿子跳选）
python -B -X utf8 design/blueprint64/test_plan/generate_matrix.py --next --milestone $M --tickets $T --receipts $R

# 3. 最小修改（<= 5 正式文件，<= 800 行/文件，test_ratio <= 1.0x）后立跑 T0 零环依赖门禁
python -B -X utf8 design/blueprint64/test_plan/check_deps.py

# 4. 执行该票据真实验证（T4/T5 绝对禁 Mock）并由运行器/监督脚本写入真实凭证后，单票即时机审
python -B -X utf8 design/blueprint64/test_plan/verify_receipts.py --tickets $T --receipt $R/<ticket_id>.receipt.json --artifact-root $R

# 5. 检查当前里程碑是否具备提交 CERTIFIED_CI 双轮认证条件（返回 0 前绝不进入下一里程碑）
python -B -X utf8 design/blueprint64/test_plan/verify_receipts.py --tickets $T --receipts $R --check-milestone $M --artifact-root $R
```

- **止损红线**：同一 `(requirement_id, module_id, failure_signature)` 连续失败满 **3 次**，立即停手并按 [`VERIFICATION_PROTOCOL_64.md §6.4`](VERIFICATION_PROTOCOL_64.md#64-持久化-3-轮止损与标准升级模板blocked_escalation) 提交 `BLOCKED_ESCALATION` 交架构师简化模型，绝不删断言、绝不放宽阈值、绝不自签豁免。
- **双轨声明**：上述本地 CLI 属于 **`DEV_LOCAL`** 开发内循环；里程碑正式签收与发版必须经 **`CERTIFIED_CI`**（只读干净构建 + 外部 `POLICY_LOCK` + 隔离私钥签名 + Round 1 / Round 2 独立重测）。

---

## 5. 诚实风险登记簿与明确非目标（Non-Goals）

### 5.1 已知高风险与对策

| 风险项 | 诚实现状 | 架构/流程缓解措施 |
| --- | --- | --- |
| **物理真机覆盖缺口** | 本机仅具备 Windows 实体宿主机与可连接测试手机；Apple（iPhone/iPad/Mac）、Linux 实体机与 Sony Android TV 实机目前均为 **`[未实测]`** | 绝不以 CI 编译或 Studio 截图冒充真机通过；缺设备票据永久保留在分母 `E` 标 `[未实测]`，正式发版前通过真机窗口逐一补齐或由人类维护者显式签批有限期豁免 |
| **AGPL-3.0 / 模型许可 / 商店审核边界** | `sing-box`（GPLv3）、`mpv`/`FFmpeg` 构建参数、端侧模型逐包许可审计（`Hy-MT3` / `purelive_tinyasr` 为 Apache-2.0；严禁 `CC-BY-NC-4.0` 与已退役 `HY-MT 1.5`）与 Google Play/App Store 政策均具强法律/审核刚性 | 强制 Sideload / Google Play / Apple App Store 三轨独立构建清单；每版随附 `mpv`/`FFmpeg` Artifact SBOM 禁 `--enable-nonfree`；模型目录逐包强制 SHA-256 与许可证准入，内置旧 `HY-MT 1.5` 一键退役清理 |
| **`rhttp` Rust 构建与多端 ORT 重复链接** | `rhttp 0.19.0` 引入 Rust 工具链；`sherpa_onnx` 与 `onnxruntime` 混用易造成双份 `libonnxruntime` 符号冲突 | `pl_net` 保持纯 Dart `http 1.7.0` 零 Rust 依赖，`rhttp` 仅在宿主层可选注入；`ort_shared` 强制单平台唯一 ORT 所有者，Standard 风味经 `dart pub deps --json` 校验零 AI 残留 |
| **原生 FFI 崩溃与 `WM_ENDSESSION` 强杀** | 同步 FFI 推理不可靠 `Future.timeout` 强杀，`WM_ENDSESSION(TRUE)` 与 Android `SIGKILL` 无法保证零字节无损 | 推行 `stopRequested -> quiesced -> disposed` + 超时 Quarantine；Windows 原子 `PROC_THREAD_ATTRIBUTE_JOB_LIST` + 同步应急收尾；录制采用 `.part -> .ts` 原子提交将尾损封顶在 `<= 1 GOP / <= 2s` |
| **遗留 `>800` 行基线文件债** | 当前 `native/astra_ui` 与 `design/studio64_v2` 尚存 60 个 `>800` 行基线文件（如 `ext_blindspots_64.dart` 3,177 行） | M0 起以 `LEGACY_LINE_CEILINGS` 数值棘轮锁定只减不增；M6 单源收敛期间按模块逐步拆薄并淘汰旧双轨 `studio64/*.dart` |

### 5.2 明确非目标（Non-Goals）

1. **不做系统级 TUN / `VpnService` 通用 VPN 客户端**：`pl_proxy` 严格限定为 `127.0.0.1` 环回应用内代理，避免与用户主 VPN（Clash / v2rayNG 等）冲突，也不承担操作系统全局接管职责。
2. **不引入 `build_runner` 代码生成重型框架**：拒绝 `drift`、`riverpod_generator`、`freezed` 等生成链，保持 `pl_*` 毫秒级增量分析与零生成物漂移。
3. **不保留历史 `packages/presentation` 双轨 UI 层**：不再维护“Studio 一套、客户端再写一套”的冗余界面代码；一切生产 UI 唯一收敛于 `native/astra_ui`。
4. **不在主仓整仓 vendoring 上游插件或塞入数十 MB 大夹具**：禁止复现旧 `master` 的 `1,139` 个 `third_party/` 文件与 `54.9 MB` 未裁剪夹具；脱敏载荷夹具按站点精简维护。
5. **不以任何静态检查、Mock 单测或 AI 自我声明替代 T4/T5 实证**：未真跑即 `[未实测]`，未过 `CERTIFIED_CI` 双轮即未签收。
