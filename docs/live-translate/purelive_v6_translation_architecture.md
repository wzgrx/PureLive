# PureLive v6.0 实时翻译系统优化版架构设计方案

> [!NOTE]
> 本文档综合了 **GitHub 开源生态调研** 与 **Astra 6.3 (`gpt-6.3-astra`) 基于 PureLive `v6.0.0+6000` 真实源码的深度架构评审**。
> 本文保留 6.0 架构评审与计划中的性能指标。Astra 的[客户端接入](../../apps/client/lib/translation_host.dart)、[会话逻辑](../../packages/application/lib/src/translation/)和[界面规格](purelive_studio_translate_ui_spec.md)可分别查看。验收进度见[项目记录](../../governance/README.md)。

---

## 一、GitHub 开源生态调研结论

在敲定架构前，系统调研了以下代表性开源项目并吸收其已被验证的工程模式：

| 开源项目 | 核心亮点 | 吸收到 PureLive 的设计 |
| :--- | :--- | :--- |
| [k2-fsa/sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) + [baijunjie/realtime-translator](https://github.com/baijunjie/realtime-translator) | 跨 5 端 Dart/Flutter FFI 离线推理，覆盖 Silero VAD + Zipformer / SenseVoice / Whisper | 区分真流式模型（Streaming Zipformer）与分段离线模型（SenseVoice / Whisper）；**运行时与模型同步解耦出标准主包** |
| [QuentinFuxa/WhisperLiveKit](https://github.com/QuentinFuxa/WhisperLiveKit) + [ufal/SimulStreaming](https://github.com/ufal/SimulStreaming) | `LocalAgreement-n` / `AlignAtt` 流式稳定策略，解决半句跳动与静音幻觉 | 将 **Provider 原生 `final`** 与 **本地稳定前缀策略** 分层，建立四层静音幻觉门控 |
| [sorz/mpv-llm-subtrans](https://github.com/sorz/mpv-llm-subtrans) + [EnergoStalin/subtitle-translate-mpv](https://github.com/EnergoStalin/subtitle-translate-mpv) + [magnumpv/dualsubtitles](https://github.com/magnumpv/dualsubtitles) | LLM 滑动上下文窗口 + 视频元数据、自动偏移校准、双轨字幕渲染 | 上下文滑窗（3–5 句）+ 术语表（Glossary）；统一原字幕渲染权避免重影 |
| [TheDeathDragon/LiveTranslate](https://github.com/TheDeathDragon/LiveTranslate) + [febilly/realtime-subtitle](https://github.com/febilly/realtime-subtitle) + [KoljaB/RealtimeSTT](https://github.com/KoljaB/RealtimeSTT) | 面向海外直播/VTuber 的半句自修订双语浮层、快预览 + 准修订双阶段 | `draft → stabilized → committed` 状态机与最多 2 次预览修订预算 |
| [SakiRinn/LiveCaptions-Translator](https://github.com/SakiRinn/LiveCaptions-Translator) | Windows 11 系统级免费实时字幕桥接翻译 | 仅作为 Windows 实验性文本来源（存在混音、无 PTS、多窗格归属弱等局限，不用于录播导出） |

---

## 二、Astra 6.3 源码实证与 9 项 P0/P1 隐患修正

Astra 核验了 PureLive `v6.0.0+6000` 真实源码（含 vendored `third_party/media_kit`、`live_vod`、`LoopbackRelay`、`FlvSplicer`、`live_record` 及自构建 `ffmpeg_kit_extended_flutter 1.0.2 / FFmpeg 9.1`），发现了 3 项可直接复用的现有资产和 **9 项必须前置修正的架构隐患**：

### 可直接复用的现有资产
1. **字幕能力远超初版预期**：vendored `media_kit` 已内置 `setSubtitleTrack()`、`stream.tracks.subtitle`、`stream.subtitle`、`sub-text`、`secondary-sub-text`、`observeProperty()`；`packages/live_vod` 已内置 `VodSubtitleTrack` / `VodSubtitleCue`；`media_kit_video` 已存在 `SubtitleView`（须统一渲染权，防止原字幕双绘）。
2. **代次隔离可直接复用**：`PlaybackSession.inputGeneration` + `SourceEventFence` 已有换房/换源隔离，翻译层只需叠加 `seekEpoch / audioTrackEpoch / providerEpoch`。
3. **锁定自构建 FFmpegKit**：项目固定自建 `FFmpegKit 0.11.2 / FFmpeg 9.1`，绝不引入第二套 FFmpeg 动态库。

### 9 项关键架构修正

> [!WARNING]
> 以下 5 项 **P0** 与 4 项 **P1** 若不在设计期修正，会在实现期引发上游抢占、字幕错位、录制阻塞或主包体积失控。

| 级别 | 初版方案隐患 | 真实后果 | 修订方案 |
| :---: | :--- | :--- | :--- |
| **P0** | FLV 翻译再向 `LoopbackRelay` 发起一次请求 | `_FlvRoute.serve()` 会新开第二个 `FlvSplicer` 与上游连接，导致单连接平台踢线、签名失效、音画漂移 | 在 **`FlvSplicer` 输出端后**挂载非阻塞有界 `AudioTagTap`，零新增上游连接 |
| **P0** | 假设 `LoopbackRelay` 固定领先播放器 2–3 秒 | 在时移（`liveRewindEnabled`）、暂停、倍速、低延迟直播下字幕彻底错位 | 建立 **4 个独立时间域** + 动态计算有效领先量 `L / r` |
| **P0** | 裸 PCM 走 `tcp://127.0.0.1` 回传 Dart | 丢失原始媒体 PTS 与断流间断（discontinuity）信息 | 强制打包为带时间戳与代次的 `TimedAudioFrame`（采样计数 + `TimelineAnchor`） |
| **P0** | 翻译直接并发复用 `FfmpegKitRunner` | 录制启动可能被翻译清理阻塞、并发 session 争抢全局回调与 CPU/内存 | 引入全局**媒体资源仲裁器**（播放 > 录制 > 语音翻译，录制启动优先抢占） |
| **P0** | 默认 `libmpv` 可直接拿 PCM 回调 | 实施期才发现公开 API 缺失，导致 DASH/IPTV/时移路线卡死 | 将 **libmpv 原生解码后 PCM tap** 单独立项做 Spike 验证，作为长期统一方向 |
| **P1** | 把 `HlsWindow` 当成普通多读者缓存 | 翻译快消费者可能提前消费或干扰播放切片生命周期 | 改为**非破坏性数据订阅 + 独立游标** |
| **P1** | 对所有语音模型统一套 `LocalAgreement` | 对已有原生 `final` 的流式 Provider 造成重复确认与额外延迟 | 分离 **Provider 原生 `final`** 与 **本地 `LocalAgreement-n` 稳定器** |
| **P1** | 以为“离线模型按需下载”就能守住 APK 体积 | `sherpa_onnx` Flutter 插件自身会把多 ABI 原生 ONNX 运行时打进主包 | **运行时与模型同时解耦**：优先桌面/局域网 **Companion**，其次独立 AI 发行变体 |
| **P1** | 用实时播放 `position` 联动导出录播 `.srt` | 录播分段/续期/用户拉回看后，字幕时间轴与成片彻底错位 | 录制字幕与观看会话解耦，先做**成片后处理**，再基于录制 `SegmentClock` 做实时日志 |

---

## 三、修订后整体架构蓝图

```mermaid
flowchart TD
    subgraph Sources["输入源层（能力驱动、零侵入现有播放）"]
        S1["VodSubtitleCue / 外挂 SRT·VTT·ASS"]
        S2["libmpv stream.subtitle / sub-text"]
        S3["AudioSourceResolver<br/>(PlayerPcm / FlvAudioTagTap / HlsSub / LocalMedia)"]
        S4["LiveMessage 流<br/>(只读旁路，严禁修改原对象)"]
    end

    subgraph Core["packages/application/lib/src/translation（纯 Dart 核心）"]
        T1["SubtitleNormalizer<br/>(YouTube Roll-up 去重 / 稳定分句)"]
        T2["BoundedAudioQueue + VAD + 四层静音幻觉门控"]
        T3["SpeechProvider<br/>(StreamingASR / ChunkedASR / DirectTranslation)"]
        T4["TextTranslator + 上下文滑窗 + Glossary"]
        T5["MessageBatcher<br/>(SC 优先 / 可见聊天微批 / LRU)"]
        T6["TimelineMapper & CaptionScheduler<br/>(SourceTime / MediaTime / MonotonicTime / RecordTime)"]
        T7["ResourceArbiter & BudgetGuard<br/>(播放 > 录制 > 翻译 / 退后台与超额熔断)"]
    end

    subgraph UI["PureLive v6.0 表现层与扩展"]
        U1["LiveCaptionOverlay<br/>(独立双语浮层，统一接管原字幕渲染权)"]
        U2["RoomMenuPanel 入口 + 实时字幕记录抽屉"]
        U3["ChatList / SuperChat 译文附注行"]
        U4["PureLive Translate Companion<br/>(可选本地/局域网离线推理服务)"]
        U5["live_record 独立字幕导出<br/>(成片后处理 / SegmentClock)"]
    end

    S1 --> T1
    S2 --> T1
    T1 --> T4
    S3 --> T2 --> T3
    T3 -->|"ASR 文本"| T4
    T3 -->|"端到端直译"| T6
    T4 --> T6
    S4 --> T5 --> T4
    T4 --> U3
    T6 --> U1
    T6 --> U2
    T7 -.->|"生命周期 & 并发仲裁"| T2
    T7 -.->|"资源让渡"| U5
    T3 <-.->|"WS /v1/speech"| U4
    T4 <-.->|"POST /v1/translate"| U4
```

### 核心设计要点速览

1. **三接口契约（不过度工程化）**：
   - `AudioSource`：输出 `TimedAudioFrame`（携带 `TranslationEpoch`、整数微秒 `mediaStart`、`AudioFormat` 与 `discontinuity` 标记），生产者仅调用非阻塞 `tryOffer()`，队列上限 ≤ 3 秒（16kHz mono 仅 ~94 KiB），满则丢旧帧发 `AudioGap` 绝不反压播放。
   - `SpeechProvider`：统一覆盖 `streamingAsr`、`chunkedAsr`、`directTranslation` 三种模式，按 `SpeechCapabilities` 声明支持的采样率/编码（不强迫所有端到端接口硬转 16kHz）及是否自带原生 `final`。
   - `TextTranslator`：统一覆盖普通 MT、LLM 翻译（带 3–5 句滑窗 + 房间术语表）和本地服务。
2. **四时间域同步**：
   - 严格区分 `SourceTime`（原始 PTS）、`MediaTime`（归一化播放时间轴）、`MonotonicTime`（网络/超时调度）和 `RecordTime`（录制 `SegmentClock`）。
   - 内部全整数微秒 + `TimelineAnchor` 锚点映射；回拖/Seek/换源递增 `epoch` 立即丢弃过期异步译文，确保 0 串房污染。
3. **流式防闪烁 + 四层静音幻觉治理**：
   - 字幕状态严格走 `draft → stabilized → committed`（每句预览译文修订 ≤ 2 次）。
   - 静音幻觉（如 Whisper 反复输出“感谢观看/字幕由xxx提供”）通过 **能量门控 → Silero/WebRTC VAD → 模型置信度/无语音概率判定 → 高频幻觉黑名单与重复检测** 四层过滤。
4. **离线推理与主包零膨胀（经手机全离线专项复核修订）**：
   - **路线 A（标准版轻量 + 桌面/局域网 Companion）**：`PureLive Standard` 保持 0 ONNX / 0 模型增量，内置轻量能量/原生 VAD、云端引擎、iOS 18+ Apple Translation，并支持连接 `PureLive Translate Companion`（最小协议 `GET /v1/capabilities|models|health`、`WS /v1/speech`、`POST /v1/translate`），方便低配手机与 Android TV 借用局域网主机算力。
   - **路线 B（正式并行轨：手机端 `PureLive AI` 全离线增强版）**：经联网/GitHub 实测数据与 Astra 6.3 交叉复核，手机本地运行 **`Silero VAD` (10–20 MB) + `Streaming Zipformer INT8` (50–150 MB, RTF 0.10–0.25) + `MarianMT / Bergamot INT8` (80–200 MB)** 在 1080p60 硬解+弹幕工况下整机总内存预算仅 **470–950 MB**（同时录制 **520–1070 MB**），在 **Android ARM64 6GB+（推荐 8GB+）** 设备上完全具备工程可行性；优先验证日中/英中/韩中直译语对，限制 2 线程、AI 增量内存 ≤ 400 MB（超 500 MB 降级）、RTF > 0.7 持续 30s 停止预览修订，并通过 2 小时播+弹幕+录播联测准入。
   - **明确规避手机默认采用**：`SenseVoice INT8`（230 MB 权重运行态膨胀至 570–730 MB + 分段延迟，仅限高配可选）、`NLLB-200 600M`（800–1200 MB RAM + CC-BY-NC 非商业权重许可限制）、`1.5B–3B 端侧 LLM`（2 GB+ RAM 发热杀后台）、以及 `Google ML Kit`（大陆无 GMS / AGPL-3.0 闭源合规风险）。
5. **多端与 v6.0 边界**：
   - **MultiView（多窗格）**：全局默认仅允许 **1 个活跃语音翻译会话**，绑定当前焦点/发声窗格，切换焦点自动释放旧会话。
   - **v6.0 UI 克制原则**：不新增设置一级入口（保持 4 组 × 12 入口，挂入二级页）；手机直播间控制收敛进 `RoomMenuPanel`，抖音竖屏全屏严格避让底部固定按钮区；WebDAV 备份默认**完全隔离** API Key、离线模型与字幕缓存，确保旧版备份 100% 回归兼容。

---

## 四、分期交付路线与硬性验收门禁

| 阶段 | 核心交付范围 | 关键硬性验收目标 |
| :--- | :--- | :--- |
| **Phase 1<br/>字幕与文本底座** | [字幕与会话核心](../../packages/application/lib/src/translation/)、`live_player` 字幕轨封装、复用 `VodSubtitleCue`、`SubtitleNormalizer`（含 Roll-up 去重）、首个 `TextTranslator`、SC/可见聊天微批翻译、`LiveCaptionOverlay`、WebDAV 密钥隔离 | • 关闭功能时新增连接/FFmpeg = **0**<br/>• 已有字幕本地处理 P95 **< 30ms**<br/>• 单核等效新增 CPU **≤ 3%**、RSS **≤ 20 MiB**<br/>• Android 单 ABI 增量 **≤ 1 MiB**、串房污染 **0** |
| **Phase 2A<br/>4 项技术 Spike** | 独立验证：① FLV 音频 Tag 订阅（0 额外连接）② FFmpegKit PCM 带时间戳回传 ③ 录制与翻译并发仲裁 ④ `libmpv` 原生 PCM tap 原型 | Spike A/B/C 通过即可交付 2B；Spike D 决定 Phase 3 长期统一取音路线 |
| **Phase 2B<br/>受控云端语音上线** | `AudioSourceResolver`、FLV AAC & HLS TS 旁路、`TimedAudioFrame`、VAD + 四层幻觉过滤、流式 ASR + 端到端语音直译 Provider、MultiView 单会话归属、预算熔断与字幕历史抽屉 | • 首个草稿 P50 **≤ 800ms**，句末稳定译文 P50 **≤ 1.8s**<br/>• 30 分钟纯静音误定稿 **0**<br/>• 连续播录 8 小时无崩溃、切房 100 次无泄漏<br/>• 播放丢帧率增量 **≤ 0.5%**、主包累计增量 **≤ 2 MiB** |
| **Phase 3<br/>统一取音·离线·录播** | `libmpv` 原生 PCM tap（覆盖 DASH / IPTV / 时移 / VOD）、`PureLive Translate Companion` 离线推理协议与模型管理、录制最终 MP4 后处理双语 `.srt` 与 `SegmentClock` 实时字幕日志、TV 低性能模式 | • 标准主包累计增量 **≤ 3 MiB**（0 ONNX / 0 模型）<br/>• 原生 tap 新增 CPU **≤ 5%**、RSS **≤ 10 MiB**<br/>• 离线推理 RTF **≤ 0.7**<br/>• 双语 SRT 对齐误差 P95 **≤ 300ms**、翻译异常致录制失败 **0** |

---

## 五、关键架构决策记录（ADR-01 ~ ADR-18）

| 编号 | 决策内容 | 状态 |
| :--- | :--- | :--- |
| ADR-01 / 02 / 03 | 新建纯 Dart `live_translate`；复用 vendored `media_kit` 字幕能力；优先已有字幕再走语音识别 | 推荐采纳 |
| ADR-04 / 05 / 06 | FLV 走 `FlvSplicer` 输出端音频订阅；HLS 走非破坏性订阅；淘汰 FLV 二次 Relay 请求 | 推荐采纳 |
| ADR-07 / 08 / 09 | FFmpegKit PCM 绑定时间映射；原生 `libmpv` PCM tap 立项原型验证；4 时间域独立管理 | 采纳 / 原型 |
| ADR-10 / 11 / 12 | `LocalAgreement` 与 Provider `final` 分层；统一 `SpeechProvider`；全局媒体资源仲裁器 | 推荐采纳 |
| ADR-13 / 14 / 15 | 默认单语音翻译会话；离线优先走 `Companion`；标准主包严禁引入 ONNX 运行时 | 推荐采纳 |
| ADR-16 / 17 / 18 | 录播字幕先交付成片后处理；Key/模型/缓存与 WebDAV 隔离；不破坏 v6.0 4×12 设置与直播间克制入口 | 推荐采纳 |
