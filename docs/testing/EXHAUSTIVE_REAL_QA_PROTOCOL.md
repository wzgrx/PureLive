# PureLive 全量组合真机验收协议与防敷衍铁律任务计划单 (`EXHAUSTIVE_REAL_QA_PROTOCOL.md`)

> **文档性质**：PureLive（`master` 分支）全端、全源、全链路发版前强制实测与防作弊验收 SOP（弱模型可直接逐条按命令机械执行，强模型可自动化流水线执行；任何跳过、伪造、降级或篡改均由 `tools/qa_matrix/qa_gate_verifier.py` 机器硬拦截，返回退出码 `1` / `GATE_BLOCKED`）。
>
> **唯一真值来源**：
> - 因子与硬门禁机器规范：[`tools/qa_matrix/factors.json`](../../tools/qa_matrix/factors.json)
> - IPOG-C 覆盖阵生成器：[`tools/qa_matrix/matrix_generator.py`](../../tools/qa_matrix/matrix_generator.py)
> - 防篡改链式验收门禁：[`tools/qa_matrix/qa_gate_verifier.py`](../../tools/qa_matrix/qa_gate_verifier.py)
> - 机器生成的任务总账与逐项清单：`tools/qa_matrix/qa_task_ledger.json` & `tools/qa_matrix/QA_CHECKLIST.md`
>
> **权威签名与环境锚点**：
> - Android 正式包名：`com.mystyle.purelive`（`minSdk 26`, `targetSdk 37`）
> - Android 正式签名证书 SHA-256（v5.8–v6.2 永久一致）：`1e832295a696cf8210bca063e458bad0be12dfa64939d3362ff11b8f237ff7b9`
> - 内置零 TUN 回环核心：`sing-box v1.14.12`（`libpurelive_singbox.so` / `purelive_singbox.dll`）
> - 基准工具链（`toolchain.env`）：Flutter `3.50.4` / Dart `3.14.4` / Gradle `9.9.4` / Kotlin `2.5.0` / JDK `27` / Android SDK `37.2`

---

## 0. 致所有执行者（含弱模型）的 8 条绝对红线

1. **禁止修改规范与账本结构**：严禁编辑 `factors.json`、`tier_catalog.py` 或手工删改 `qa_task_ledger.json` 中的 `step_id`、`required`、`execution_lane`、`env_tag`、`required_artifacts`、`required_metrics`、`hard_gates`、`plan_digest`。`qa_gate_verifier.py` 每次运行都会从 `factors.json` 重新生成权威计划并比对 `plan_digest` 与逐项不可变字段，任何篡改立即触发 `PLAN_TAMPERED` (`exit 1`)。
2. **严禁跳阶段执行**：必须严格按 `P0_PREFLIGHT -> P1_BUILD_SIGN_ABI -> P2_CORE_PLATFORMS -> P3_AI_VAD_ASR_MT -> P4_PROXY_SINGBOX -> P5_UI_ZONES_MULTIVIEW -> P6_INTERACTIVE_FAULTS -> P7_COMBINATORIAL_MATRIX -> P8_ENDURANCE_CHAOS` 九阶段顺序推进。进入阶段 `P(N+1)` 前必须先执行 `--unlock-phase P(N+1)` 并得到 `GATE_PASSED` (`exit 0`)。
3. **严禁复写或复用同一份证据文件**：不同 `step_id` 禁止复用相同的截图、录音、日志或追踪文件。验证器同时校验文件级 `sha256` 与 PNG 解码像素级 `pixel_sha256`（即使篡改 PNG `tEXt` 元数据块改变文件哈希也会触发 `DUPLICATE_SCREENSHOT_PIXELS`）。
4. **严禁伪造空图、黑屏图、静音 WAV 或假日志**：
   - PNG 截图必须通过完整的 8 字节魔数、`IHDR`/`IDAT`/`IEND` 分块 IEEE CRC-32、零 `IEND` 尾部垃圾字节、分辨率 `>= 320x240`、体积 `>= 4096 B`、亮度标准差 `luma_stddev >= 4.0` 且 4-bit 量化色桶数 `>= 8`（自动拦截纯黑/纯白/单色假图）。
   - 语音测试 `audio_wav` 必须通过 RIFF/WAVE 头校验、时长 `>= 2.0s`、有效能量 `rms_dbfs >= -55.0 dBFS`（拦截全零静音假文件）。
   - Android `logcat_txt` 必须 `>= 512 B` 且 `>= 10` 行、含 Android logcat 格式或 `com.mystyle.purelive` 标记，且 100% 扫描零致命日志命中（`FATAL EXCEPTION`、`ANR in com.mystyle.purelive`、`UnsatisfiedLinkError`、`Fatal signal` / `SIGSEGV|SIGABRT|SIGILL|SIGBUS`、`E/flutter`、`RenderFlex overflowed`、`GetFfiCallbackMetadata`、`A/libc`、`OutOfMemoryError`）。
5. **严禁无批准跳过、占位或用 mock 冒充真机**：除 `env_tag == "macos-runner-required"` 的 Apple 专属用例在 `--host-profile non-apple` 下可诚实标记 `"blocked_env"`（且必须在 `notes` 说明原因）外，任何 `"skipped"`、`"pending"`、`"mocked"`、`"waived"`、`"failed"` 或文本中出现 `MOCK_PASS` / `FAKE_RESULT` / `PLACEHOLDER_EVIDENCE` / `DRY_RUN_ONLY` / `SKIPPED_BY_AI` / `TODO_FILL_LATER` 均直接判定 `GATE_BLOCKED`。
6. **严禁在指标字段中填布尔值、负数、NaN/Inf 或字符串范围**：所有数值指标均须为真实有限浮点数/整数，且落在物理上下界内（例如 `asr_cer_zh_pct` 必须在 `[0.0, 8.0]`，`mt_mqm_score` 必须在 `[88.0, 100.0]`，`battery_peak_temp_c` 必须在 `[10.0, 43.0]`，禁止写 `false` 冒充 `0` 或写 `"<50ms"`）。
7. **严禁路径穿越与符号链接逃逸**：回执中所有 `artifacts[].path` 必须为相对 `--evidence-dir` 的普通文件路径，禁止绝对路径、`..` 与任何符号链接。
8. **严禁将静态编译/单测通过包装为全端实测通过**：必须如实区分 6 条执行车道（`real-android`、`real-windows`、`real-linux`、`flutter-widget-golden`、`dart-integration`、`native-ffi`）及 `apple_deferred` 数量。

---

## 1. PureLive 12 维全量测试因子空间与数学覆盖证明

### 1.1 12 维真实工程因子定义（对应 `factors.json`）

| 维度 ID | 维度名称 | 离散取值数 | 真实覆盖范围（直接对应 PureLive 源码） |
|---|---|---|---|
| `F01_client_form_factor` | 客户端形态与操作系统 | **8** | `android_phone`, `android_tablet`, `android_tv`, `windows_x64`, `linux_x64`, `macos_universal`*, `ios_phone`*, `ipados_tablet`* (*Apple 端标注 `[macos-runner-required]`) |
| `F02_live_platform` | 全量直播源 (`SiteIds.supported`) | **35** | **国内直连 19 源**：`bilibili`, `douyu`, `huya`, `douyin`, `kuaishou`, `cc`, `yy`, `acfun`, `missevan`(语音), `inke`, `kilakila`(语音), `xiaohongshu`, `weibo`, `jdlive`, `kugoulive`, `baidulive`, `sixroom`, `looklive`, `iptv`；**海外全球 8 源**：`twitch`, `youtube`, `kick`, `tiktok`, `picarto`, `liveme`, `bigo`, `steambroadcast`；**海外日本 4 源**：`niconico`, `twitcasting`, `showroom`, `fc2live`；**海外韩国 3 源**：`soop`, `chzzk`, `pandalive`；**海外台港澳/东南亚 1 源**：`17live` |
| `F03_cat1_vad_mode` | 一类：VAD 与静音幻觉门控 | **6** | `silero_vad_v6_3` (Silero v6.3 ONNX), `silero_shadow_vad_gate` (`x-asr-480ms-zh-en-punct-int8` 与 `nemotron-streaming-en-0.6b-int8` 静音暂停+640ms 预卷), `zero_bloat_vad_standard` (纯 Dart 0 ONNX), `zero_bloat_vad_strict` (严格抗 BGM), `vad_bypass_existing_cc` (复用内置/VOD 字幕零 ASR), `vad_off_master_disabled` (总开关关闭零开销) |
| `F04_cat2_asr_model` | 二类：ASR 语音识别模型与模式 | **13** | **离线 Sherpa-ONNX 7 款**：`x-asr-480ms-zh-en-punct-int8` (**中文流式默认** `zipformer2`+自带标点+零 5.5s 强制截断), `paraformer-zh-2024-03-09` (+`punct-ct-transformer-zh-en-int8` 回退), `sensevoice-small-int8-2025` (中英日韩粤 5 语), `parakeet-tdt-110m-en-int8`, `nemotron-streaming-en-0.6b-int8` (真流式), `parakeet-tdt-0.6b-v3-int8` (桌面 25 欧美语), `dolphin-small-ctc-int8-2025` (东南亚/方言 40 语)；**云端/伴侣 5 款**：`cloud_groq_whisper_turbo`, `cloud_dashscope_qwen3_asr`, `cloud_openai_gpt4o_mini_transcribe`, `cloud_siliconflow_sensevoice`, `companion_lan_gpu_asr`；**无 ASR**：`asr_none_cc_or_off` |
| `F05_cat3_mt_engine` | 三类：文本翻译 (MT) 引擎与模型 | **13** | **端侧内置 GGUF (`pl_llama_generate_stream_ex`)**：`hy-mt3-1.8b-q4km` (**默认**, `1.26 GiB`, `bae6e591...`), `hy-mt1.5-1.8b-q4km` (一键回滚), `hy-mt3-7b-q4km` (桌面 `4.79 GiB`, `<\|startoftext\|>...<\|extra_0\|>`), `hy-mt3-30b-a3b-q4km` (工作站 MoE `18.16 GiB`, `no_think`)；**系统原生轻量**：`android_mlkit_two_tier_hymt` (ML Kit 15ms 四路流式预览+混元精译), `android_mlkit_only` (低配纯 ML Kit), `apple_native_text_translator` (`AppleNativeTextTranslator` + `AppleTranslationChannel.swift` iOS/iPadOS 18+ & macOS 15+)；**云端 BYOK 5 款**：`cloud_opencode_go_deepseek`, `cloud_deepseek_chat`, `cloud_qwen_mt_dashscope`, `cloud_gemini_2_5_flash`, `cloud_deepl_pro`；**关闭**：`mt_off_source_only` |
| `F06_vpn_singbox_protocol` | VPN / sing-box v1.14.12 协议 | **11** | `direct_bypass`, `singbox_vless_reality_vision`, `singbox_vless_ws_tls`, `singbox_vmess_aead_ws`, `singbox_trojan_tls_grpc`, `singbox_shadowsocks_2022`, `singbox_hysteria2_quic`, `singbox_tuic_v5_quic`, `singbox_wireguard_endpoint` (v1.14 `endpoints[]` 零 TUN), `singbox_anytls`, `local_bridge_or_http_socks5` (Clash API :9090 / v2rayNG :10809 / 手动代理) |
| `F07_subtitle_display_mode` | 字幕显示模式与四分区叠排 | **6** | `source_only` (仅原文), `target_only` (仅译文), `bilingual_target_on_top` (双语·译在上), `bilingual_source_on_top` (双语·原在上), `four_zone_mixed_split` (竖屏字幕/竖屏聊天/横屏飘屏/横屏字幕四区差异化独立配置), `subtitle_off` |
| `F08_layout_viewport` | 布局视口与多画面模式 | **7** | `portrait_inline`, `portrait_fullscreen_9_16` (抖音/TikTok 9:16 竖屏全屏), `landscape_fullscreen_letterbox` (横屏全屏+黑边区字幕), `pip_or_mini_window` (系统 PiP / 桌面小窗), `multiview_dual`, `multiview_quad_focus` (4 画面单一语音租约), `tv_1080p_dpad_overscan` (TV 5% 过扫描安全边) |
| `F09_subtitle_style_profile` | 字幕视觉预设与自定义样式 | **5** | `preset_standard`, `preset_clean`, `preset_cinema`, `preset_high_contrast`, `custom_stroke_glow_drag_anchor` (描边/发光/底衬透明度/字重/拖拽锚点持久化) |
| `F10_latency_and_glossary_profile` | 延迟档位、偏移、术语表与抗注入 | **5** | `ultra_low_with_slang_packs`, `balanced_with_room_glossary`, `accurate_with_regex_keep_original`, `offset_tuned_neg500_pos500ms`, `injection_adversarial_hy_tokens` (`<｜hy_User｜>` 控制符注入对抗) |
| `F11_interactive_flow` | 核心交互流与持久化闭环 | **8** | `cold_start_browse_enter_room`, `direct_room_switch_epoch_fence` (直接切房 0 串味), `quality_line_audio_only_switch`, `live_rewind_seek_speed_1_5x`, `record_atomic_bilingual_srt` (录制+零点对齐原子 `.srt`), `danmaku_sc_high_burst_priority` (弹幕洪峰+SC 优先通道), `webdav_7cat_backup_restore` (7 类秘密双向隔离), `clean_exit_and_warm_resume` |
| `F12_network_fault_lifecycle` | 网络、音频、温控与异常生命周期 | **7** | `nominal_wifi_clean`, `wifi_to_cellular_roam`, `midstream_vpn_node_failover` (播中无感切节点), `upstream_403_geo_or_stall_6s`, `bgm_singing_silence_hallucination`, `thermal_or_low_ram_degrade`, `forced_cancel_and_shutdown_race` |

### 1.2 物理与架构约束（仅排除 23 条真实物理不可能组合）

约束求解器（`tools/qa_matrix/constraints.py`，域传播 + MRV 回溯）仅排除物理或架构上不可能运行的组合（例如：`C01` ML Kit 仅限 Android、`C02` 电视盒 2–4GB 禁止双层 1.8B、`C03` Apple Translation 仅限 Apple 端、`C04/C06` 7B/30B/Parakeet-v3 仅限桌面端、`C05` 内置 `libpurelive_llama` 1.8B 仅限 Android 手机/平板/Windows/Linux、`C07` Nemotron 0.6B 避开 iPhone Jetsam 与低配 TV、`C08` 内置 `libpurelive_singbox` 仅限 Android/Windows/Linux、`C09-C12` TV/桌面/语音直播间几何约束、`C13-C19` 翻译总开关关闭与 CC 旁路逻辑一致性、`C20` 直连下无 VPN 故障切换、`C21` 蜂窝漫游仅限移动/平板端、`C22-C23` 双语 SRT 录制与防注入对抗需启用有效 MT 引擎）。

### 1.3 IPOG-C 数学覆盖证明（实跑可复现）

由 `python3 tools/qa_matrix/matrix_generator.py` 确定性生成并由 `audit_covering_array()` 独立穷举验证：

- **原始 12 维笛卡尔积空间**：`8 × 35 × 6 × 13 × 13 × 11 × 6 × 7 × 5 × 5 × 8 × 7` = **`183,639,456,000`**（约 **1,836 亿** 种组合，远超 50,000 组合下限）
- **全部原始 2-wise 因子对**：`6,672` 对；经 MRV 完备可满足性求解过滤物理不可能组合后，**有效 2-wise 对 = `6,486` 对**
- **2-wise 成对覆盖率**：**`6,486 / 6,486 = 100.00%`**（基础 2-wise 仅用 `553` 行，违规行 = `0`，未覆盖值 = `0`）
- **4 组高危关键 3-wise 切片全覆盖**：
  1. `SLICE_3W_CLIENT_VAD_FAULT`（客户端 × VAD × 故障）：`312 / 312` (**100.00%**)
  2. `SLICE_3W_CLIENT_SUBTITLE_LAYOUT`（客户端 × 字幕显示 × 布局）：`240 / 240` (**100.00%**)
  3. `SLICE_3W_MT_GLOSSARY_FAULT`（MT 引擎 × 术语/防注入 × 故障）：`438 / 438` (**100.00%**)
  4. `SLICE_3W_CLIENT_VPN_FAULT`（客户端 × VPN/sing-box 协议 × 故障）：`384 / 384` (**100.00%**)
  - 关键 3-wise 切片合计：**`1,374 / 1,374 = 100.00%`**（增量补齐 `191` 行 -> **Tier-1 共 `744` 行**）
- **三层总任务账本规模**：**`884` 步**
  - **Tier-0 强制真机与核心门禁**：`124` 步（`T0-001`..`T0-124`，其中 `120` 步本地/真机必跑，`4` 步 Apple 专属诚实标注 `[macos-runner-required]`）
  - **Tier-1 组合覆盖阵**：`744` 步（`T1-0001`..`T1-0744`，每行命令含完整 12 维参数且 100% 互异，覆盖全部 6 条执行车道：`real-android` / `real-windows` / `real-linux` / `flutter-widget-golden` / `dart-integration` / `native-ffi`）
  - **Tier-2 长稳、混沌与蜕变压力测试**：`16` 步（`T2-001`..`T2-016`）

---

## 2. 硬量化通过/否决门禁总表（机器强制校核）

下表与 `factors.json` 的 `hard_gates` 字段 **100% 逐键一致**；任何超阈或越下界数值将由 `qa_gate_verifier.py` 直接拒绝（`exit 1`）：

| 类别 | 指标键 (`metrics.<key>`) | 合法区间 / 硬条件 | 单位 | 行业/工程依据 |
|---|---|---|---|---|
| 音画唇音同步 | `av_sync_delta_ms` | `[-125.0, +45.0]`（正=声早于画，负=声晚于画） | `ms` | ITU-R BT.1359-1 可察觉阈 / EBU R37 |
| 字幕 PTS 同步精度 | `caption_pts_sync_p95_ms` | `[0.0, 300.0]` | `ms` | `LiveCaptionSyncScheduler` + `mpv.demuxer-start-time` 锁相门禁（消除 `-6s..-8.5s` 抢跑剧透） |
| 长稳同步漂移 | `av_sync_drift_ms_per_hour` | `[0.0, 25.0]` | `ms/h` | 1h–4h 播放无累计 PTS 漂移 |
| 中文 ASR 字错率 | `asr_cer_zh_pct` | `[0.0, 8.0]` | `%` | Paraformer / SenseVoice 实播中文基准 |
| 英文 ASR 词错率 | `asr_wer_en_pct` | `[0.0, 12.0]` | `%` | Parakeet 110M / Nemotron 0.6B / v3 实播基准 |
| 日文 ASR 字错率 | `asr_cer_ja_pct` | `[0.0, 12.0]` | `%` | SenseVoice / 云端日播基准 |
| 韩文 ASR 字错率 | `asr_cer_ko_pct` | `[0.0, 12.0]` | `%` | SenseVoice / 云端韩播基准 |
| 离线 ASR 实时率 | `asr_rtf` | `[0.001, 0.70]` | `ratio` | `OfflineGuardrailSpec.maxSustainedRtf = 0.7` |
| 静音幻觉误提交 | `silence_false_commits` | `== 0` | `count` | 4 层静音幻觉门控 30m 零误提交 |
| 歌回/BGM 误触发率 | `bgm_false_positive_rate_pct` | `[0.0, 2.0]` | `%` | Silero v6.3 + `SilenceGateLevel.strict` |
| 翻译质量 MQM | `mt_mqm_score` | `[88.0, 100.0]` | `0–100` | MQM 多维质量评估底线 |
| 翻译致命错误 | `mt_critical_errors` | `== 0` | `count` | 0 语义反转 / 0 空译回显 / 0 `<｜hy_` 泄漏 |
| 术语表命中率 | `mt_glossary_hit_rate_pct` | `[95.0, 100.0]` | `%` | `room > streamer > global` + 5 匹配模式 + 黑话包 |
| 云端/伴侣首字延迟 | `mt_ttft_ms` | `[1.0, 900.0]` | `ms` | 流式 SSE 首 Token 响应上限 |
| 端侧离线首字延迟 | `mt_offline_ttft_ms` | `[1.0, 450.0]` | `ms` | Hy-MT3-1.8B / ML Kit 端侧首字上限 |
| 翻译生成吞吐 | `mt_tokens_per_sec` | `[18.0, 5000.0]` | `tok/s` | 移动端 1.8B >= 18 tok/s，桌面 >= 35 tok/s |
| 端到端首草稿延迟 | `e2e_first_draft_p50_ms` | `[1.0, 800.0]` | `ms` | `TRANSLATION_ARCHITECTURE.md` Phase 2B 门禁 |
| 端到端定稿延迟 | `e2e_final_caption_p50_ms` | `[1.0, 1800.0]` | `ms` | 语音结束到双语定稿上屏 P50 |
| UI 布局溢出 | `ui_renderflex_overflows` | `== 0` | `count` | 全屏幕/全旋转/四分区零 `RenderFlex overflowed` |
| 运行时致命日志 | `fatal_log_hits` | `== 0` | `count` | 0 `FATAL`/`ANR`/`SIGILL`/`SIGSEGV`/`E/flutter` |
| 跨房串味泄漏 | `cross_room_pollution_count` | `== 0` | `count` | `roomKey` + `TranslationEpoch` 强隔离 |
| 重复弹幕提交 | `duplicate_danmaku_commits` | `== 0` | `count` | 规范 `roomKey` 去重回归保护 |
| 进程干净退出码 | `exit_code` | `== 0` | `code` | CLI / 桌面窗口 / 原生测试退出码必为 `0` |
| 孤儿 FFmpeg 进程 | `orphan_ffmpeg_count` | `== 0` | `count` | 退出后系统进程表零残留 `ffmpeg` / `sing-box` |
| 强杀 Worker 计数 | `forced_worker_kill_count` | `== 0` | `count` | `SherpaOnnxOfflineSpeechProvider.forcedWorkerKillCount == 0` |
| 长稳内存增长斜率 | `memory_growth_mb_per_hour` | `[-500.0, 15.0]` | `MB/h` | 30m–4h 线性 RSS/PSS 泄漏红线 |
| 真机电池峰值温度 | `battery_peak_temp_c` | `[10.0, 43.0]` | `°C` | Android 真机长稳温控安全上限 |
| 播放掉帧增量 | `dropped_frame_delta_pct` | `[-5.0, 0.5]` | `%` | 开启翻译/代理后相对基线掉帧增量 <= 0.5% |
| VPN 播中切换耗时 | `vpn_failover_ms` | `[1.0, 1500.0]` | `ms` | 断流自动切热备节点恢复上限 |
| 录制 SRT 对齐误差 | `srt_alignment_p95_ms` | `[0.0, 300.0]` | `ms` | `SegmentClock` 原子 `.partial -> .srt` 对齐精度 |
| 录制 SRT 零点偏移 | `srt_first_cue_origin_drift_ms` | `[0.0, 500.0]` | `ms` | 长播房开录首条字幕必须归零 `00:00:00` |
| 原生 10k 压测失败 | `native_stress_failures` | `== 0` | `count` | `pl_llama_generate_stream_ex` 万次取消/关机零失败 |
| 原生 10k 压测次数 | `native_stress_iterations` | `>= 10000` | `iters` | 强制跑满 >= 10,000 次迭代 |
| Android 正式签名 | `apk_cert_sha256` | `== 1e832295a696cf8210bca063e458bad0be12dfa64939d3362ff11b8f237ff7b9` | `sha256` | 同步交叉校验 `apksigner_txt` 原文 |

---

## 3. 弱模型零歧义逐阶段执行手册（9 阶段顺序解锁）

### 3.1 初始化工作目录（仅做一次）

```bash
export QA_RUN_DIR="/tmp/purelive_qa_run_$(date -u +%Y%m%dT%H%M%SZ)"
export EVIDENCE_DIR="$QA_RUN_DIR/evidence"
mkdir -p "$EVIDENCE_DIR"

python3 tools/qa_matrix/matrix_generator.py \
  --factors tools/qa_matrix/factors.json \
  --ledger-out "$QA_RUN_DIR/qa_task_ledger.json" \
  --checklist-out "$QA_RUN_DIR/QA_CHECKLIST.md"
```

记录输出中的 `factors_sha256` 与 `plan_digest`。后续所有验证均锁定同一 `factors_sha256`。

### 3.2 单步原子执行 5 步循环（每个 `step_id` 必须严格照做）

对于当前阶段内的每一个 `step_id`：

1. **查看该步要求**：从 `qa_task_ledger.json` 读取该步的 `execution_lane`、`env_tag`、`command_template`、`required_artifacts`、`required_metrics`、`pass_criteria`。
2. **Apple 专属诚实判定**：若当前宿主机无 macOS/Xcode/Apple 真机，且该步 `env_tag == "macos-runner-required"`，**严禁伪造通过**；直接写入 `status="blocked_env"`、`notes="Deferred on non-apple host: macOS/Xcode runner required for <step_id>"`，使用 `seal_task_execution()` 封链后跳至下一步。对于 `env_tag == "local-runnable"` 的任何步骤，**绝对禁止**标为 `blocked_env`。
3. **执行真实命令并落盘证据**至 `$EVIDENCE_DIR/<step_id>/`（每步独立子目录，文件名按角色命名如 `screenshot_png.png`、`logcat_txt.log`、`audio_wav.wav`、`qa_trace_jsonl.jsonl`、`command_log.log`）。
4. **采集并核算真实指标**：从真实工具输出计算 `required_metrics` 中的每一个数值；若任一指标不满足第 2 节硬门禁，**立刻停止推进、修复代码或环境、重新完整执行该步**，禁止带着失败指标继续写账本。
5. **计算文件 SHA-256 并封入哈希链回执**：使用 `qa_gate_verifier.seal_task_execution()` 写入 `execution` 并同步更新顶层 `receipt_chain_head`。

```python
# 标准单步封链示例（Python 3.10+ stdlib，防弱模型手算哈希出错）
import datetime as dt, json
from pathlib import Path
from tools.qa_matrix.evidence_checks import sha256_file
from tools.qa_matrix.qa_gate_verifier import seal_task_execution

ledger_path = Path("qa_task_ledger.json")
evidence_dir = Path("evidence")
ledger = json.loads(ledger_path.read_text(encoding="utf-8"))

step_id = "T0-010"
task = next(t for t in ledger["tasks"] if t["step_id"] == step_id)
prev_hash = ledger["receipt_chain_head"]
next_seq = 1 + sum(1 for t in ledger["tasks"] if t["execution"]["status"] != "pending")

artifacts = []
for role, rel in [("logcat_txt", f"{step_id}/logcat_txt.log"), ("screenshot_png", f"{step_id}/screenshot_png.png")]:
    digest, size = sha256_file(evidence_dir / rel)
    artifacts.append({"role": role, "path": rel, "sha256": digest, "size_bytes": size})

task["execution"] = seal_task_execution(
    step_id,
    plan_digest=ledger["plan_digest"],
    status="passed",
    exec_seq=next_seq,
    executed_at_utc=dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    prev_receipt_hash=prev_hash,
    command_run="adb logcat -c && adb shell am start -W -n com.mystyle.purelive/.MainActivity",
    artifacts=artifacts,
    metrics={"exit_code": 0, "fatal_log_hits": 0, "ui_renderflex_overflows": 0},
    notes="Verified clean cold start on real Android arm64-v8a device.",
)
ledger["receipt_chain_head"] = task["execution"]["receipt_hash"]
ledger_path.write_text(json.dumps(ledger, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
```

### 3.3 标准真机与跨端取证命令模板

#### Android 真机取证（`real-android`）
```bash
STEP_DIR="$EVIDENCE_DIR/$STEP_ID"
mkdir -p "$STEP_DIR"

# 1. 清空旧日志并启用 opt-in QA JSONL 追踪（涉语音/字幕/长稳用例必开）
adb logcat -c
adb shell "mkdir -p /storage/emulated/0/Android/data/com.mystyle.purelive/files && touch /storage/emulated/0/Android/data/com.mystyle.purelive/files/qa_trace.flag"

# 2. 执行步骤操作并稳定播放/交互 >= 30s 后抓真实无损 PNG 截图（原分辨率）
adb exec-out screencap -p > "$STEP_DIR/screenshot_png.png"

# 3. 导出完整 logcat、内存与孤儿进程检查
adb logcat -d -v threadtime > "$STEP_DIR/logcat_txt.log"
adb shell dumpsys meminfo com.mystyle.purelive > "$STEP_DIR/meminfo.txt"
adb shell "ps -A | grep -E 'ffmpeg|singbox' || true" > "$STEP_DIR/procs.txt"

# 4. 拉取 opt-in QA trace（若该步需要 qa_trace_jsonl）
adb pull /storage/emulated/0/Android/data/com.mystyle.purelive/files/qa_trace.jsonl "$STEP_DIR/qa_trace_jsonl.jsonl"

# 5. APK 签名证书硬校验（T0-003 专用）
apksigner verify --verbose --print-certs apps/pure_live/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk \
  > "$STEP_DIR/apksigner_txt.txt" 2>&1
```

#### Windows x64 真机取证（`real-windows`）
```powershell
$StepDir = "$env:EVIDENCE_DIR\$StepId"
New-Item -ItemType Directory -Force -Path $StepDir | Out-Null
$env:PURELIVE_QA_TRACE_DIR = $StepDir
New-Item -ItemType File -Force -Path "$StepDir\qa_trace.flag" | Out-Null

# 启动真实发布二进制，操作验证、截屏并关闭窗口，核验退出码 == 0 且无残留 ffmpeg/singbox
$p = Start-Process -FilePath ".\build\release\pure_live\pure_live.exe" -PassThru -RedirectStandardOutput "$StepDir\runtime_log.log"
# ...执行界面操作与截屏保存到 $StepDir\screenshot_png.png...
$p.WaitForExit()
"exit_code=$($p.ExitCode)" | Out-File -Append "$StepDir\runtime_log.log"
$orphans = (Get-Process -Name ffmpeg,sing-box -ErrorAction SilentlyContinue | Measure-Object).Count
"orphan_ffmpeg_count=$orphans" | Out-File -Append "$StepDir\runtime_log.log"
```

#### Linux x64 真机取证（`real-linux`）
```bash
STEP_DIR="$EVIDENCE_DIR/$STEP_ID"
mkdir -p "$STEP_DIR"
export PURELIVE_QA_TRACE_DIR="$STEP_DIR"
touch "$STEP_DIR/qa_trace.flag"

./apps/pure_live/build/linux/x64/release/bundle/pure_live > "$STEP_DIR/runtime_log.log" 2>&1 &
APP_PID=$!
sleep 8
# 截取窗口到 "$STEP_DIR/screenshot_png.png" (grim/scrot/import)
kill -TERM "$APP_PID"
wait "$APP_PID"; APP_RC=$?
ORPHANS=$(pgrep -fc 'ffmpeg|sing-box' || true)
echo "exit_code=$APP_RC orphan_ffmpeg_count=$ORPHANS" >> "$STEP_DIR/runtime_log.log"
```

#### 原生 C++ / FFI 万次压测（`native-ffi`）
```bash
STEP_DIR="$EVIDENCE_DIR/$STEP_ID"
mkdir -p "$STEP_DIR"
g++ -O2 -std=c++17 -fsanitize=address,undefined /tmp/test_pl_llama_stress.cpp -o /tmp/test_pl_llama_stress
/tmp/test_pl_llama_stress --iters 10000 > "$STEP_DIR/stress_report.txt" 2>&1
```

### 3.4 九阶段顺序解锁门禁（强制按序放行）

| 阶段序号 | 阶段名称 | 涵盖任务范围 | 任务数 | 解锁下一阶段必须通过的门禁命令 |
|---|---|---|---|---|
| 0 | `P0_PREFLIGHT` | `T0-001`..`T0-008`（全仓门禁、Widget/Golden、APK 签名 SHA-256、ABI `I8MM=0 DOTPROD=0` armv8-a 基线与 `pl_llama_generate_stream_ex`、Win/Linux/Apple 打包） | 8 | `qa_gate_verifier.py --ledger $L --evidence-dir $E --unlock-phase P1_BUILD_SIGN_ABI` |
| 1 | `P1_BUILD_SIGN_ABI` | `T0-009`..`T0-020`（老版本无损覆盖安装、冷热启动、关闭翻译零开销、平板/TV、C++ 10k 压测、缓存指纹、离线原子下载回滚、WebDAV 7 类隔离、11 退役平台） | 12 | `qa_gate_verifier.py --ledger $L --evidence-dir $E --unlock-phase P2_CORE_PLATFORMS` |
| 2 | `P2_CORE_PLATFORMS` | `T0-021`..`T0-055`（**全部 35 个支持直播源逐一真机实播**：19 国内直连 + 8 全球 + 4 日本 + 3 韩国 + 1 台港澳东南亚） | 35 | `qa_gate_verifier.py --ledger $L --evidence-dir $E --unlock-phase P3_AI_VAD_ASR_MT` |
| 3 | `P3_AI_VAD_ASR_MT` | `T0-056`..`T0-085`（5 项 Cat1 VAD + 10 项 Cat2 `x-asr-480ms-zh-en-punct-int8`/Paraformer/SenseVoice/Parakeet/Nemotron/云端/伴侣 ASR + 15 项 Cat3 `hy-mt3-1.8b-q4km`/`hy-mt1.5-1.8b-q4km`/`hy-mt3-7b-q4km`/`hy-mt3-30b-a3b-q4km`/`|||` 微批/ML Kit/云端 BYOK/术语/防注入/`AppleNativeTextTranslator`） | 30 | `qa_gate_verifier.py --ledger $L --evidence-dir $E --unlock-phase P4_PROXY_SINGBOX` |
| 4 | `P4_PROXY_SINGBOX` | `T0-086`..`T0-098`（零 VpnService/TUN 共存、5 种订阅格式与伪节点过滤、**全部 sing-box v1.14.12 协议** VLESS-REALITY/WS/VMess/Trojan/SS2022/HY2/TUIC/WireGuard-endpoint/AnyTLS/HTTP-SOCKS5、本地桥接、多桶并发与播中自动切换） | 13 | `qa_gate_verifier.py --ledger $L --evidence-dir $E --unlock-phase P5_UI_ZONES_MULTIVIEW` |
| 5 | `P5_UI_ZONES_MULTIVIEW` | `T0-099`..`T0-110`（四分区独立字幕矩阵、9:16 竖屏全屏、横屏黑边防重绘、PiP/小窗、4 画面单一租约、预设与拖拽锚点、固定实时预览、双偏移微调、明暗/OLED 主题、三语 i18n、单壳快捷抽屉） | 12 | `qa_gate_verifier.py --ledger $L --evidence-dir $E --unlock-phase P6_INTERACTIVE_FAULTS` |
| 6 | `P6_INTERACTIVE_FAULTS` | `T0-111`..`T0-124`（20 连切房零串味、FLV/HLS/mpv 硬件唇音同步、画质线路音频切换、回看倍速对齐、录制零点 `.bilingual.srt`、200/s 弹幕洪峰 SC 优先、断网/Wi-Fi↔5G 切换、预算熔断、温控/低内存降级、音频焦点中断、Android/Win/Linux 干净退出、QA Trace 开关边界） | 14 | `qa_gate_verifier.py --ledger $L --evidence-dir $E --unlock-phase P7_COMBINATORIAL_MATRIX` |
| 7 | `P7_COMBINATORIAL_MATRIX` | `T1-0001`..`T1-0744`（IPOG-C 100% 2-wise + 4 组关键 3-wise 切片覆盖 1,836 亿组合空间，按 6 条车道分片执行） | 744 | `qa_gate_verifier.py --ledger $L --evidence-dir $E --unlock-phase P8_ENDURANCE_CHAOS` |
| 8 | `P8_ENDURANCE_CHAOS` | `T2-001`..`T2-016`（30m Android 混合长稳、4h 桌面长稳、2h 多画面 VPN 长稳、30m 静音/歌回幻觉压测、10k 原生取消/关机竞争、100 连切房、VPN 10 轮断流混沌、温控压测、1h 唇音漂移、防注入/术语/旋转蜕变不变量、1h 录制中断混沌、Companion HTTPS 混沌、离线下载断网篡改混沌、时间偏移混沌） | 16 | **终局全量验收**：`qa_gate_verifier.py --ledger $L --evidence-dir $E --tier all --expected-factors-sha256 <PINNED_SHA256>` |

---

## 4. 回执模式规范与防作弊机制总览

### 4.1 单步执行回执 Schema（`tasks[i].execution`）

```json
{
  "status": "passed",
  "exec_seq": 10,
  "executed_at_utc": "2026-12-29T12:00:50Z",
  "prev_receipt_hash": "<sha256 of exec_seq 9, or 'GENESIS' for exec_seq 1>",
  "receipt_hash": "<sha256(canonical_json(step_id + execution without receipt_hash))>",
  "command_run": "adb logcat -c && adb shell am start -W -n com.mystyle.purelive/.MainActivity",
  "artifacts": [
    {
      "role": "logcat_txt",
      "path": "T0-010/logcat_txt.log",
      "sha256": "<64-char lowercase hex>",
      "size_bytes": 18432
    },
    {
      "role": "screenshot_png",
      "path": "T0-010/screenshot_png.png",
      "sha256": "<64-char lowercase hex>",
      "size_bytes": 245912
    }
  ],
  "metrics": {
    "exit_code": 0,
    "fatal_log_hits": 0,
    "ui_renderflex_overflows": 0
  },
  "notes": "Verified on OnePlus 13 (Android 16 arm64-v8a), cold start 1.1s, 0 fatal logs."
}
```

### 4.2 验证器拦截矩阵（Anti-Cheat Defense-in-Depth）

| 常见偷懒/作弊手法 | 机器拦截机制（`qa_gate_verifier.py` + `evidence_checks.py`） | 失败码 |
|---|---|---|
| 修改 `qa_task_ledger.json` 删难例或放宽阈值 | 忽略账本自带规则，实时从 `factors.json` 重算 `plan_digest` 并逐字段核对 10 项不可变属性 | `PLAN_TAMPERED` |
| 同步篡改 `factors.json` | CI/总控传入 `--expected-factors-sha256 <PINNED>` 硬比对 | `FACTORS_SHA256_MISMATCH` |
| 跳阶段或乱序伪造执行顺序 | 校验 `exec_seq` 严格连续 `1..K`、阶段索引单调不减、前置阶段零 `pending`、UTC 时间戳不倒退 > 5s | `PHASE_ORDER_VIOLATION` / `PHASE_SKIP_VIOLATION` / `TIMESTAMP_BACKWARD_JUMP` |
| 事后改写历史某步回执 | 全链重算 `prev_receipt_hash -> receipt_hash` 与 `receipt_chain_head` | `HASH_CHAIN_BROKEN` / `RECEIPT_HASH_MISMATCH` |
| 同一张截图/日志/音频复制给多个步骤 | 全局 `seen_file_hashes` + 解码像素级 `seen_pixel_hashes`（防改 PNG `tEXt` 换哈希） | `DUPLICATE_EVIDENCE_HASH` / `DUPLICATE_SCREENSHOT_PIXELS` |
| 伪造黑屏/白屏/1x1/尾部拼字节 PNG | 完整解析 PNG 魔数 + 全块 CRC-32 + 零 IEND 尾字节 + 解压过滤还原像素算 `luma_stddev >= 4.0` 与色桶 `>= 8` | `PNG_BLANK_OR_FLAT_IMAGE` / `PNG_DIMENSIONS_TOO_SMALL` / `PNG_TRAILING_DATA_AFTER_IEND` |
| 伪造全零静音或超短假 WAV | 解析 RIFF/WAVE PCM 流校验时长 `>= 2.0s` 与有效响度 `rms_dbfs >= -55.0` | `WAV_SILENT_DUMMY` / `WAV_TOO_SHORT` |
| 隐瞒崩溃并在 `metrics` 谎报 `fatal_log_hits=0` | 独立逐行正则扫描真实日志文件（含 Android 格式标记、最小体积行数、9 类致命崩溃签名） | `LOG_FATAL_PATTERNS_FOUND` / `LOG_TOO_SMALL` |
| 用 `false` 冒充 `0`、填负数 CER 或 `NaN` | 显式拒绝 `bool`、非有限浮点与物理越界值 | `METRIC_BAD_TYPE` / `METRIC_GATE_FAIL` |
| 擅自标 `"skipped"` / `"mocked"` 或滥用 `blocked_env` | 仅允许 `env_tag=="macos-runner-required"` 在 `--host-profile non-apple` 标 `blocked_env` | `FORBIDDEN_STATUS` / `UNAPPROVED_BLOCKED_ENV` |
| 伪造 APK 签名指标但证书不符 | 同时校验 `metrics.apk_cert_sha256` 与 `apksigner_txt` 文件原文含 `1e832295...7ff7b9` | `ARTIFACT_MISSING_REQUIRED_TOKEN` |
| 路径穿越或软链指向仓库文件 | 逐级拒绝对软链及 `..` / 绝对路径，强校验 `resolved.is_relative_to(evidence_dir)` | `PATH_TRAVERSAL_OR_SYMLINK` |

---

## 5. Apple 平台（macOS / iOS / iPadOS）诚实标注规则

- 在 Windows/Linux + Android 环境下执行验收时，使用 `--host-profile non-apple`：
  - 4 项 Tier-0 Apple 专属步骤（`T0-007`、`T0-008`、`T0-085`、`T0-110`）及 129 项 Tier-1 Apple 原生组合步骤可标记为 `status="blocked_env"`，验证器会在最终输出中透明披露 `apple_deferred=133`，绝不将其混入 `passed` 数量。
  - 在 GitHub Actions `apple.yml`（macOS runner）或真实 Mac/iPhone/iPad 验收阶段，必须使用 `--host-profile full-with-apple` 补跑并关闭全部 `133` 项 `[macos-runner-required]` 用例后，方可宣称全 8 端实测通过。

---

## 6. 最终签发判定命令

```bash
# 1. 运行本工具链自身全量单元测试（证明 100% 2-wise/3-wise 覆盖与防作弊拦截有效）
python3 -m unittest discover -s tools/qa_matrix -v

# 2. 在非 Apple 宿主机执行 Tier-0 强制真机门禁验签
python3 tools/qa_matrix/qa_gate_verifier.py \
  --ledger "$QA_RUN_DIR/qa_task_ledger.json" \
  --evidence-dir "$EVIDENCE_DIR" \
  --factors tools/qa_matrix/factors.json \
  --tier tier0 \
  --host-profile non-apple \
  --json-report "$QA_RUN_DIR/verdict_tier0.json"

# 3. 终局全量 884 步验签（Tier-0 + Tier-1 + Tier-2）
python3 tools/qa_matrix/qa_gate_verifier.py \
  --ledger "$QA_RUN_DIR/qa_task_ledger.json" \
  --evidence-dir "$EVIDENCE_DIR" \
  --factors tools/qa_matrix/factors.json \
  --tier all \
  --host-profile non-apple \
  --json-report "$QA_RUN_DIR/verdict_final.json"
```

仅当最终命令返回 **退出码 `0`** 且首行打印 **`GATE_PASSED`**（`failed_steps=0 global_errors=0`）时，允许向发布总控提交验收通过结论。
