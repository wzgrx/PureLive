# PureLive 6.4 严格验证宪法与防偷懒任务计划单协议 (`VERIFICATION_PROTOCOL_64`)

> 适用分支：`purelive-6.4`（空根彻底重构基线）  
> 策略版本：`policy_version = "pl64-verify-v2"`（单一版本化 `tier × milestone` 认证策略，严格 Schema，拒收未知字段）  
> 关联规范：[ACCEPTANCE.md](ACCEPTANCE.md)（`U/V/D/M/E/R` 集合门禁与两轮独立认证）、[ARCHITECTURE_64.md](ARCHITECTURE_64.md)（零环依赖架构）、[FEATURE_DESIGN_64.md](FEATURE_DESIGN_64.md)（单源 UI 与 12+1 支柱）、[MASTER_BLUEPRINT_64.md](MASTER_BLUEPRINT_64.md)（M0–M8 总蓝图与里程碑）  
> 现有可执行底座：`design/blueprint64/test_plan/`（`matrix_spec.json` / `generate_matrix.py` / `verify_receipts.py` / `check_deps.py` / `matrix_summary.json`）

**核心公理**：任何模型（无论强模型还是弱模型）口头宣称的“已修复 / 已验证 / 全通过”以及未签名的自填 JSON 均为**零信任不可采信输入**。正式里程碑解封与发版签收的唯一依据是由隔离监督器 / CI 在只读干净源码树上运行产生的、绑定 `(candidate_digest, target, ticket_id, round, attempt, run_nonce)`、由隔离私钥签名并经固定公钥验签的**权威凭证（Certified Receipt）**；任何未在目标硬件执行的用例一律保留在预期分母 `E` 中并原样标示 `[未实测]`。

---

## 0. 双信任域与外部规则钉扎锁（Trust Boundaries & `POLICY_LOCK`）

仅靠候选分支内的本地脚本无法防御“模型自写凭证或私改校验规则”。本协议强制隔离两个信任域与一种审计模式，且明确区分“当前空根底座已落地的本地校验 CLI（`DEV_LOCAL`）”与“随 M0–M8 接入的隔离认证层（`CERTIFIED_CI`）”：

| 执行模式 | 执行主体与运行环境 | 允许产出与法律效力 | 硬性禁止事项 |
|---|---|---|---|
| **`DEV_LOCAL`**（本机内循环，对应现有 `test_plan/*.py`） | 开发者 / AI 编码代理在本机工作树运行 | 编码期快速自检、单票排障、复现现场；结果仅作开发参考，**不可解封里程碑或签发发布** | 严禁把 `DEV_LOCAL` 绿灯报告包装成权威认证结果 |
| **`CERTIFIED_CI`**（隔离认证门，随 `tools/gate/` 与 CI 落地） | 独立隔离 CI Runner / 宿主机监督进程（干净只读 checkout，独立凭证存储） | 冻结候选构建认证、里程碑 `M(k)` 硬锁解封、Alpha/Beta/RC/Stable 正式签收 | 严禁在脏工作树或未登记模拟器运行；严禁候选分支自改并自审门禁资产 |
| **`AUDIT_REPLAY_ONLY`**（离线历史回放，如 `--allow-any-sha`） | 只读事后审计进程 | 离线重放历史产物与取证分析，输出强制打标 `"attestation_mode": "AUDIT_REPLAY_ONLY"` | 机制上**永久禁止**产出任何门禁通过或里程碑解封证明 |

### 0.1 外部钉扎锁 (`POLICY_LOCK`)

`CERTIFIED_CI` 启动前，必须从**受保护治理分支（候选 PR checkout 之外的只读信任根）**读取并校验全部认证输入的 SHA-256（汇总为 `policy_lock_sha256`）：
1. 组合矩阵与热点/里程碑分配规则：`matrix_spec.json`、`generate_matrix.py`
2. 校验与依赖门禁程序：`verify_receipts.py`、`check_deps.py`
3. 受保护断言清单与 AST 守卫规则：`protected_assertions.json`
4. T4/T5 运行时驱动与本地合成基建：`tools/gate/` 监督器与合成媒体/代理/音频挑战驱动
5. 需求与生产入口绑定表：`U / D / V / M` 批准清单与环境规范表（对齐 [ACCEPTANCE.md](ACCEPTANCE.md) §02/§03）
6. 单一版本化 `tier × milestone` 阈值策略文件（`policy_pl64_verify_v2.json`）
7. 已签名的 Studio 视觉金图清单（含 `inventory.sha256`、`baseline_revision`、输入摘要与审阅人身份，对齐 [ACCEPTANCE.md](ACCEPTANCE.md) §05）

候选分支对上述任一资产的修改无法自我生效，必须经独立 `HUMAN_MAINTAINER` 审签并递增策略或基准版本号；调色、换字体、改密度或修改共享控件时，关联视觉基准自动失效进入待复核态。

---

## 1. 为什么模型会偷懒以及现有测试为何失效（基于本项目真实教训）

PureLive 全历史审计（GitHub `#1..#365` 共 `258` Issues + `105` PRs；`governance/feedback.csv` 共 `358` 条台账）揭示了五类已被实证的失效根因：

| 真实历史教训（可验证事实） | 当时的虚假绿灯 | 真实暴露手段 | 为何漏过常规测试 |
|---|---|---|---|
| **`governance/feedback.csv` 中 `263 / 358`（`73.5%`）停留在 `待验/待测/待真机/待遥控/仍缺证据`**（综合改动 `39/49`、弹幕表现 `24/28`、TV 焦点与返回 `18/20`、直播平台 `16/17`、关注与资料 `15/15`、多画面 `14/14`、回放与视频 `14/14`） | `flutter analyze` 0 告警 + 单元测试全绿 | `parity_scan.py` 全量台账扫描 | 把“编过 + Mock 单测过”当成真机可用，缺少把 T4/T5 权威凭证与里程碑解封绑死的机器锁 |
| **Phase 4 扩展画布中 `83 / 105` 个非默认 `spec.stage` 变体 PNG 与 `main` 字节完全一致** | `flutter test` 全绿、`batch.py` 0 报错 | 全量 PNG SHA-256 互异审计 + Astra 6.3 `xhigh` 终审 | 组件测试只测点击态，未对首帧变体渲染产物做内容哈希互异校验（修复后 `153/153` 互异，`IDENTICAL_TO_MAIN=0`） |
| **Phase 5 `0.55x` 缩放画布拖拽落点错位并持久化错误 `RoomPlan`**（`surface.dart:298`） | `portrait_room64_test.dart` 1:1 视口 `159/159` 全绿 | Astra 6.3 `xhigh` 终审定位 `_globalRectOf` 混用全局缩放起点与未缩放局部尺寸 | 单测仅跑 `1.0x` 无偏移视口，从未叠加 `Transform.scale(0.55)` 交叉维度 |
| **Phase 4 `U+21A9`（`↩`）在 `NotoSansSC.ttf` 缺失并渲染为豆腐块 `[☒]`** | `flutter analyze` 与 `flutter test` 全绿 | 真机/浏览器截图核验 + `NotoSansSC.ttf` cmap 全字符扫描 | Widget 测试仅断言文本节点存在，不校验字形是否在打包字体 cmap 内可绘制 |
| **`astra-6.3-max` 重构停滞 10+ 天（防御性测试膨胀与反复叠补丁）** | 测试体积激增、单文件膨胀至 `3,000+` 行 | 架构复盘 + `test_ratio` 增量快照 | 缺乏单票文件数上限、测试比红线及监督器持有的持久化 3 轮止损账本 |

### 1.1 弱模型 / 懒惰模型的 12 类对抗作弊路径与纵深封堵表

| 编号 | 对抗作弊手法 | 初级门禁盲区 | 本协议纵深封堵机制 |
|---|---|---|---|
| `AB-01` | 手改 Markdown `[x]` 或手写伪造 `receipt.json` | 校验器分不清写入者 | **隔离私钥签名 + 固定公钥验签**：监督器在隔离环境使用受控私钥对排除 `runner_signature` 后的规范化 JSON（RFC 8785）签名，`verify_receipts.py` 用钉扎公钥验签 |
| `AB-02` | 复用旧提交凭证、脏工作树或未跟踪/被忽略文件污染构建 | 只比对 `HEAD` 漏掉脏/未跟踪输入 | **干净不可变构建**：在隔离只读 checkout 上编译一次，同时钉扎 `source_tree_sha256`、`pubspec.lock`、工具链摘要与 `candidate_map[target]` |
| `AB-03` | 把一张合法 PNG/JSON 跨票复制重放，或覆写历史重试证据 | 文件存在且自身哈希正确 | **每尝试独立不可变目录 + 独立重算哈希**：凭证与产物同置于 `receipts/<candidate_digest>/<target>/<case_id>/r<round>_a<attempt>_<run_nonce>/`（`receipt.json` + `artifacts/`），零跨轮覆盖；监督器采集不可变字节并记录大小、魔数与采集溯源，`verify_receipts.py` 逐字节重算哈希；共享原图仅允许附带互异的已批准观察记录（`ACCEPTANCE.md §02`） |
| `AB-04` | 把 `MockPlayer` 改名 `test_helper` / `replay_driver` 逃避正则扫描 | 关键字扫描可被改名绕过 | **三层零 Mock 防线**：关键字速拦 + **已加载原生库 SHA-256 摘要校验**（核对 `libmpv`/`Media3`/`sing-box`/`sherpa-onnx` 信任哈希）+ **独立观察的动态 `run_nonce` 场景挑战**（合成流视频水印/代理响应头/说话人 WAV 注入 `run_nonce`，由独立驱动直接验证解码画面、环回访问日志与转录文本，绝不单靠自报字符串相等） |
| `AB-05` | 手工编造 `pid` / `media_pts_ms` / `p99_frame_ms` / `stdout_excerpt` | 文本字段符合 Schema | **监督器独立采数与中心重算**：由外部监督进程捕获完整 `stdout`/`stderr`、真实退出码、单调耗时、OS 进程树与原始帧样本 `frame_samples.csv`，再由中心校验器重算 `p99_frame_ms` 与 `janky_frame_pct` |
| `AB-06` | 用模拟器或桌面虚拟设备冒充 T5 物理真机 | 仅靠自报 `device_id` 字符串 | **入网真机资产表 + 硬件包回读**：校验已登记设备库存、受信任设备代理身份，并从设备端回读已安装包的 `candidate_digest` 与签名（`ACCEPTANCE.md §03.4`） |
| `AB-07` | 用 `expect(true, isTrue)` 替换有效断言维持计数，或新增 `skip` | 行数计数放行恒真断言 | **受保护断言清单 + AST 守卫 + 负向控制 + 变异测试**：AST 拦截恒真断言与新增 `skip`；每个套件必含负向控制用例；P0 状态机考核 `mutation_kill_pct` |
| `AB-08` | 私改 `matrix_spec.json`、`verify_receipts.py` 或阈值策略 | 候选代码同时改规则 | **外部 `POLICY_LOCK`**：全部认证输入（策略、脚本、断言清单、驱动、绑定表、金图）由候选之外的治理根哈希锁死 |
| `AB-09` | 在纯 JSON 手填 `"signed_by": "HUMAN_MAINTAINER"` 伪造豁免 | 字符串比对可被任意模型写出 | **分离式维护者加密签名 + 吊销核验**：认证域验证维护者离线私钥签名（绑定 `ticket_id`, `candidate_digest`, `approver_id`, `reason`, `expires_milestone`, `revocation_list_version`）并核对当前权威吊销列表；豁免永不计入实测通过率 |
| `AB-10` | 缩小 `tickets.jsonl` 分母或克隆同场景凑 32,000 ID | 仅检查条数或 `len(E)==len(R)` | **外部重生成冻结 `E` + 12 维元组去重 + 分目标精确集合相等**：验证前从钉扎规格重生成完整用例清单，按 `(target, build_config)` 分区校验 **`keys(E_target) == keys(R_target,round)`**，缺/多/重键即阻断 |
| `AB-11` | 单轮侥幸过关，或跨代理/改票名重置 3 轮止损计数 | 无状态单轮掩盖偶发竞态；本地可写账本易被篡改 | **契约级双轮独立认证 + 监督器只增账本**：任何契约验收均强制完成 `round=1` 屏障 -> 冷重置 -> 独立 `round=2`；`attempt_ledger.jsonl` 存于监督器只增存储，按规范 `(requirement_id, module_id, failure_signature)` 满 3 次自动冻结 |
| `AB-12` | 硬件阻塞票卡死全池，或每次改代码作废 32,000 张票据陷入死循环 | 无租约超时机制；开发与认证未分离 | **有界租约状态机 + 分离开发与冻结认证**：票据遵循 `PENDING -> LEASED(ttl) -> PASSED | FAILED | BLOCKED_ESCALATION | FROZEN_FOR_ARCHITECT_SIMPLIFY | WAIVED_BY_HUMAN`，超租约自动回收、阻塞票留分母 `E` 同时放行其他独立票；开发期跑 `DEV_LOCAL`，冻结候选后一次性构建认证 |

---

## 2. 12 维正交组合测试矩阵（32,000+ 去重交叉用例生成方法论）

### 主线 QA 与 6.4 认证矩阵对账

主线列取自 `origin/master` v6.1.1（构建 6102，`413f5467c`，2026-12-30）的 `tools/qa_matrix/QA_CHECKLIST.md`。6.4 列取自 [矩阵规格](test_plan/matrix_spec.json) 与 [生成摘要](test_plan/matrix_summary.json)。

| 对账项 | 主线 `tools/qa_matrix/`（P0–P8） | PureLive 6.4（M0–M8） |
| --- | --- | --- |
| 场景空间 | 12 个因子，原始笛卡尔积 313,128,816,000，23 条约束 | 按 §2.1 的 12 维与 §2.2 的约束独立生成，当前 32,000 个唯一元组 |
| 合法二元组 | 7,262 / 7,262 | 8,548 / 8,548，两套规格各自要求 100% 覆盖 |
| 关键三元组 | 1,426 / 1,426 | 按本版热点规则展开，摘要中 `three_way` 对应 15,938 张票，不能与三元组数直接比较 |
| 执行规模 | 1,015 项任务，含 124 项强制门禁、875 项组合测试和 16 项长稳等测试 | 32,000 张票据，按里程碑、目标和轮次核验冻结集合 |

迁移时把主线风险映射到 6.4 需求与动作，再用本版候选产物取证。P 阶段与 M 里程碑不按序号等同，主线任务不抵扣 `E`，历史结果不计入 `R`。

**Redmi ARM64 历史基准**。v6.1.1 单进程混合长稳 30 分钟，依次播放 YouTube 10 分钟、CHZZK 10 分钟、虎牙 5 分钟、YouTube 5 分钟。30 个采样点 PID 一致，崩溃与 ANR 均为 0。TOTAL PSS 从 3,163.7 MB 降至 3,017.7 MB，净漂移 **-146.0 MB**，电池峰值 **39.7°C**。弹幕提交 **2,424** 次，重复提交 0，跨房泄漏 0。Parakeet 110M 解码 P50 为 **58 ms**。另测哔哩哔哩（Bilibili）直播 ASR 为 **18 ms**。

实体电视 **[未实测]**，Apple 真机（Mac、iPhone、iPad）**[未实测]**。自动化与 CI 构建不计为真机结果，30 分钟历史基准不替代 6.4 T5 的 2 小时长稳门禁。

### 2.1 与 `matrix_spec.json` 逐字一致的 12 个正交测试维度

可执行规格：`design/blueprint64/test_plan/matrix_spec.json`（`schema: "purelive-6.4-matrix-v1"`，`seed: 20260604`，`target_min_tickets: 32000`，显式历史锚点由 `len(matrix_spec["issue_anchors"])` 动态生成——当前基线为 **`62`** 个锚点，严禁人工手抄计数）。

| 维度 | 键名与基数 | 精确枚举集合（与 `matrix_spec.json` 逐字对齐） | 锚定的核心风险 / 历史 Issue |
|---|---|---|---|
| **D1 客户端宿主** | `client` (`8`) | `android_phone`, `android_tablet_fold`, `android_tv_firetv`, `ios`, `ipados`, `windows`, `macos`, `linux_wayland` | 8 端宿主差异与原生生命周期（`#4/#5/#283/#364`） |
| **D2 视口与缩放** | `viewport` (`10`) | `narrow_320x640`, `phone_393x852`, `phone_large_125`, `phone_large_135`, `fold_712x840`, `ipad_1024x768`, `desktop_1280x800`, `desktop_4k_200`, `tv_1280x720`, `firetv_1280x720_125`（T2 另强制覆盖 `319/320/321`、`359/360/361`、`389/390/391` 与 `2.0x` 断点） | 窄屏裁切、铰链避让、灵动岛、大字与 4K 200% DPI |
| **D3 外观材质动效** | `appearance` (`8`) | `light_liquid`, `dark_oled_liquid`, `dark_overvideo_static`, `high_contrast_aaa`, `colorblind_dual`, `motion_spring`, `motion_crisp`, `motion_ink_reduced` | 90/8/2 中性色、WCAG AAA、视频零实时模糊、色盲双编码、`ink` 瞬切 |
| **D4 直播源生态** | `platform` (`36`) | **18 国内直连**：`acfun`, `baidulive`, `bilibili`, `cc`, `douyin`, `douyu`, `huya`, `inke`, `jdlive`, `kilakila`, `kuaishou`, `kugoulive`, `looklive`, `missevan`, `sixroom`, `weibo`, `xiaohongshu`, `yy`；**16 海外代理**：`17live`, `bigo`, `chzzk`, `fc2live`, `kick`, `liveme`, `niconico`, `pandalive`, `picarto`, `showroom`, `soop`, `steambroadcast`, `tiktok`, `twitcasting`, `twitch`, `youtube`；**2 IPTV**：`iptv`, `iptv_rtp` | 35 真实直播源 + IPTV/RTP 全生态解析、勋章、礼物与回放（`#6/#48/#146/#147/#274`） |
| **D5 网络代理鉴权** | `network_proxy` (`9`) | `domestic_direct`, `loopback_singbox_tun_free`, `vpn_failover_auto`, `proxy_3stage_speedtest`, `ws_exp_backoff_326`, `weak_net_abr_downgrade`, `audio_only_94pct`, `agegate_risk_343_228`, `offline_no_network` | 零 `VpnService` 冲突、三阶段测速、断流秒切、风控年龄锁（`#228/#249/#326/#343`） |
| **D6 媒体解码播控** | `media_playback` (`12`) | `libmpv_hwdec`, `libmpv_swdec`, `media3_surfaceview_tv_339`, `hls_fmp4`, `flv_low_latency`, `dash_av1`, `srt_webrtc`, `multiview_2x2_32`, `pip_mini_325`, `vod_rewind_215_360`, `record_ts_remux_239`, `volume_gain_150_349` | 硬/软解回退、TV SurfaceView（`PR #339`）、录播锚点（`#360`）、150% 增益（`#349`）、回看（`#215`） |
| **D7 输入焦点无障碍** | `input_modality` (`6`) | `touch_gesture_pinch_316`, `dpad_2step_lock_362`, `back_single_pop_357`, `keyboard_ime_isolated_238`, `mouse_drag_scaled_055`, `a11y_talkback_voiceover` | 双指缩放（`#316`）、TV 两段式编辑锁与单返回（`#357/#362`）、IME 隔离（`#238`）、`0.55x` 缩放拖拽 |
| **D8 弹幕富文本风暴** | `chat_format` (`10`) | `danmaku_normal_48msg`, `danmaku_storm_500msg_355`, `sc_7tier_multicurrency_341`, `gift_3tier_merge_combo`, `badges_7tv_wide_274`, `bot_cmd_monospace`, `vod_timestamp_seek`, `deletion_strike_audit`, `rtl_bidi_overflow`, `i18n_de_ru_250pct` | 500 条/秒风暴（`#355`）、7 档多币种 SC（`#341`）、7TV 基线（`#274`）、BiDi、德俄 `2.5x` 膨胀 |
| **D9 翻译与音频采集** | `translation` (`20`) | `off`, `hymt3_1_8b_local_4zone`, `hymt3_7b_local_4zone`, `hymt3_30b_a3b_local_4zone`, `silero_vad_v6_3_silence`, `x_asr_480ms`, `peel_listen_1_44mb`, `peel_listen_1_68mb`, `tinylid_v10_tinyasr_v10`, `parakeet_tdt_110m`, `parakeet_tdt_0_6b_v3`, `nemotron_0_6b_en`, `desktop_companion_http_lan_18765`, `desktop_companion_pinned_tls`, `mini_overlay_pip_translated_danmaku`, `mlkit_ondevice`, `deepseek_cloud_fallback`, `bilingual_flip_4zone`, `multiview_captions_363`, `audio_tap_4domain_sync` | Cat 1–4 全模型矩阵、Apache-2.0 Hy-MT3、TinyLID/TinyASR、Desktop Companion（HTTP 局域网与固定 TLS）、全形态小窗翻译、60s 静音防幻觉、4 时域同步与多画面字幕（`#363`） |
| **D10 六区定制隐私** | `zones_custom` (`7`) | `roomplan_default_vpn_cap_flip`, `zone123_drag_swap_undo`, `zone4_5tabs_cursor`, `zone4_filter_marked_244_320`, `zone5_gift_merge_toggle`, `room_note_232_fullscreen`, `privacy_bosskey_webdav7` | `RoomPlan` `vpn`/`cap`/`flip` 槽位、Zone 4/5 开关、标记屏蔽备注（`#232/#244/#320`）、老板键与 WebDAV 7 类脱敏 |
| **D11 并发故障硬件** | `fault_concurrency` (`8`) | `steady_nominal`, `dual_gpu_fallback_327`, `bt_disconnect_autopause_110`, `low_disk_5gb_pause_239`, `thermal_throttle_ai_43c`, `unfocused_wallpaper_315_356`, `multi_monitor_push_102_214`, `sleep_conflict_arbitration_351` | 双显卡（`#327`）、蓝牙暂停（`#110`）、低盘（`#239`）、壁纸失焦（`#315/#356`）、多屏（`#102/#214`）、睡眠仲裁（`#351`） |
| **D12 生命周期与升级** | `lifecycle` (`7`) | `cold_start_first_frame`, `route_push_pop_leak`, `wm_close_endsession_exit0`, `app_background_occlusion_58`, `sig_upgrade_guard_361`, `tray_icon_dpi_359`, `soak_2h_mem_drift` | 桌面退出、macOS 遮挡（`#58`）、签名预检（`#361`）、托盘 DPI（`#359`）、2h Soak |

### 2.2 域约束、双口径去重与机读覆盖义务

1. **硬域约束（`matrix_spec.json.constraints`）**：生成前严格剔除物理不可能组合（如 `android_tv_firetv` 仅允许 TV 视口与 D-Pad/Back/A11y；移动端与 macOS/Linux 排除 Windows 专属 `wm_close_endsession_exit0`；非 Android 端排除 `sig_upgrade_guard_361`）。
2. **明确分离“12 维唯一场景数”与“稳定用例执行身份 (`case_id`)”**：
   - `unique_12d_tuples`：规范化 12 维维度字典（`tuple_hash`）去重后的独立场景数，强制要求 **`unique_12d_tuples >= 32,000`**，杜绝“同场景克隆 ID 凑数”；
   - `case_id`：由 `requirement_id + tuple_hash + action_seq + capture_point` 组成的稳定执行身份（对齐 [ACCEPTANCE.md](ACCEPTANCE.md) §02），防止共享同一 12 维元组的不同需求、动作序列或捕获点被折叠覆盖；
   - `total_tickets`：展开到 `(case_id, tier, milestone)` 后的唯一可执行票据总数；并强制执行 **`issue_anchors` 与 `dimensions` 兼容性校验**（锚点仅可绑定其声明匹配的维度值）。
3. **机读覆盖义务与外部校验**：`generate_matrix.py` 中的强制热点展开规则与 `tier`/`milestone` 分配表纳入 `POLICY_LOCK`；校验器独立枚举满足约束的全部合法二元组（断言 `pairwise_coverage_pct == 100.0`）以及强制热点覆盖集合，防止任何静默裁剪。

### 2.3 与 `ACCEPTANCE.md` 完整闭环与分里程碑/分平台集合契约（`U / V / D / M / E / R / W`）

在任何契约验收（里程碑签收或发版认证）前，认证引擎必须同时满足以下结构不变量：
1. **需求与入口闭环**：`keys(U) == keys(D)`（无重复、空理由或待定项）；生产代码扫描与运行遍历发现的每个入口 `v ∈ V` 均通过 `M` 绑定到现存活代码与场景。
2. **分里程碑、分平台冻结预期集与多构建映射**：从外部钉扎的需求绑定、环境表与 `matrix_spec.json` 独立重生成完整预期集，并显式分区为 **`E[milestone, target, build_config]`**（避免早期里程碑被后续 `M5..M8` 票据误阻断）；认证清单同时登记全端 `candidate_map = { target -> candidate_digest }`。
3. **执行集 `R` 与豁免集 `W` 严格分离（零冒充）**：
   - `R[milestone, target, round]` **仅接纳真实执行通过 (`PASSED`) 的记录**，每条视觉/UI 结果（包括像素无变化的原图）均必须附带动作轨迹摘要、原图摘要、`unresolved_diffs == 0` 及**不可为空的责任复核人 `reviewer_id`**（对齐 [ACCEPTANCE.md](ACCEPTANCE.md) §02/§03.7）；
   - 经维护者私钥签名的豁免单独归入处置集 `W[milestone, target]`，严格要求 **`keys(R) ∩ keys(W) == ∅`** 且 **`keys(R) ∪ keys(W) == keys(E[milestone, target, build_config])`**；**未执行的豁免项绝不可进入 `R`，绝不可充当 Round 1 / Round 2 实测证据**，且必须受第 5 节的豁免上限与非必需范围约束。
4. **独立双轮认证**：所有执行记录以 `(case_id, candidate_digest, target, round, attempt)` 为主键；**任何宣称契约验收的里程碑签收与发版**，其全部非豁免预期集 `E_exec = E \ W` 均须先后完成独立重置的 Round 1（全集闭合屏障）与 Round 2（独立会话与设备时间，禁止从 Round 1 派生 Round 2）；若任何修复改变 `candidate_map[target]`，该目标的两轮必须重新完成。

---

## 3. 6 层递进验证金字塔（T0 -> T5）与「禁止 Mock」纵深红线

```text
          /\         T5 入网真机资产 / 2h 长稳 / 35 源实播 / APK 签名升级（零 Mock + 设备包回读）
         /  \
        / T4 \       T4 真实宿主进程 / 本地合成流 / 真 sing-box / 真 ONNX / 分平台退出（零 Mock + 独立观察 Nonce）
       /------\
      /   T3   \     T3 Studio 6.4 视觉与交互门（10,420+ PNG / 100% 变体互异 / 签名金图 SSIM>=0.995）
     /----------\
    /     T2     \   T2 Widget / 10 视口+断点 / 2.0x / DE·RU 2.5x / RTL / 0.55x 缩放 / PopScope / A11y
   /--------------\
  /       T1       \ T1 纯逻辑 / 状态机 / 35 源脱敏夹具 / 模糊测试 / 负向控制 / 变异杀死率
 /------------------\
/         T0         \ T0 静态编译 / 依赖 DAG / 字形 cmap / AST 断言守卫 / 零缓存 / 外部 POLICY_LOCK
```

### 3.1 分平台生命周期退出谓词（消除跨 OS 冲突）

`wm_close_endsession_exit0` 仅适用于 `windows`；不同宿主的 T4/T5 退出门禁按平台精确映射：
- **`windows`**：`WM_CLOSE`（验证托盘拦截/录制确认）+ `WM_ENDSESSION(wParam=1)` 连续退出循环 -> `exit_code == 0`, `orphan_procs == 0`, `wer_crashes == 0`。
- **`macos`**：`NSApplication.terminate` / `SIGTERM` 优雅退出 + 窗口遮挡不暂停（`#58`）-> `exit_code == 0`, `orphan_procs == 0`, `wer_crashes == 0`（CrashReporter 零报告）。
- **`linux_wayland`**：`xdg_toplevel.close` / `SIGTERM` 优雅退出 + Wayland CSD 单标题栏（`#283`）-> `exit_code == 0`, `orphan_procs == 0`, `wer_crashes == 0`（核心转储为 `0`）。
- **`android_phone` / `android_tablet_fold` / `android_tv_firetv`**：`Activity.onDestroy` / 划卡清理 / 前后台切回 -> 无原生 FFI 崩溃、`orphan_procs == 0`（`sing-box`/解码线程净回收）。
- **`ios` / `ipados`**：`applicationWillTerminate` / 后台挂起恢复 -> 零 watchdog 强杀与零崩溃日志。

### 3.2 六层门禁职责与证据要求表

| 层级 | 必跑内容与验证边界 | Mock / 夹具边界 | 必须落盘并校验哈希的机器证据 |
|---|---|---|---|
| **T0 静态与结构门** | 外部 `POLICY_LOCK` 核验、`check_deps.py`（零环依赖 + 单源 UI 隔离 + `<= 800` 行守卫）、`flutter analyze --no-pub lib test`（0 issues）、`NotoSansSC.ttf` cmap 扫描（`tofu_glyphs == 0`）、AST 断言守卫（禁恒真断言与新增 `skip`）、0 `__pycache__`、敏感凭据扫描、依赖与许可证核对 | N/A（静态直扫） | `deps_report.json`、`analyze.log`、`cmap_report.json`、`ast_guard.json` |
| **T1 纯逻辑与变异门** | 35 平台解析器脱敏真实载荷夹具、`RoomPlan`/`DropGeometry64`/`DragSession64` 168+ 场景与模糊、`TvTwoStepFocusModel`/`TvCaptionTraversalModel`、`UpdateMirrorFallbackModel`/`VodSeekAnchorModel`、4 时域时钟漂移与 Epoch 隔离、WebDAV 7 类凭据剔除、4 层静音门控数学边界、P0 状态机定向变异测试 | **仅允许**静态脱敏响应夹具；**禁止**伪造被测状态机本身；每套必须含负向控制用例 | `flutter_test_machine.jsonl`、`mutation_report.json`（含 `mutation_kill_pct`） |
| **T2 组件与排版矩阵门** | 全共享 UI 跨 10 视口 + `319/320/321`、`359/360/361`、`389/390/391` 断点 × `1.0x/1.25x/1.35x/2.0x` 字体 × 德/俄 `2.5x` 膨胀 × RTL BiDi × `0.55x` 缩放拖拽 × `PopScope`/`goBack` 单次返回 × 色盲双编码与 `Semantics` 树 | 仅注入纯 UI 数据回调（禁止跳过布局/溢出/语义断言） | `widget_matrix.jsonl`、`render_overflow == 0`、`takeException == null` |
| **T3 Studio 视觉与交互门** | `prepare.py` 核对 `inventory.sha256`、`batch.py` 渲染全部基线+扩展 PNG（当前 `10,420+` 帧）、全量非默认 stage SHA-256 互异审计（`IDENTICAL_TO_MAIN == 0`）、`diff_audit.py` 对照**外部已签名批准金图**（校验 `baseline_revision`、输入摘要与 `unresolved_diffs == 0`，`ssim >= 0.995`）、100% `area_paths` & `extension_path` 回放 `issues == 0` | 仅 Studio 离线素材；**严禁**未审阅自动更新金图 | `issues.json == {}`、`stage_distinct.json`、`diff_audit.json`、`action_trace.json` |
| **T4 真实运行时与本地基建门** | **【STRICT NO-MOCK ZONE】** 必须运行真实编译产物 + 真实本地合成基建：① 本地合成 FLV/HLS/DASH/RTP + WS 弹幕服，注入每轮随机 `run_nonce` 视频水印/响应头/语音 WAV；② 真实 `libmpv`/`Media3` 解码，独立驱动截帧 OCR/像素核对 `run_nonce` 并读取 `media_pts_ms`，监督器采原始帧样本中心重算 `p99_frame_ms` 与 `janky_frame_pct`；③ 真实 `sing-box` `127.0.0.1` 环回转发并核对代理访问日志中的 `run_nonce` 与断流秒切 `failover_ms`；④ 真实 `sherpa-onnx`+`Hy-MT3` 验证带 `run_nonce` 语音转录与 60s 静音 `silence_hallucinations`；⑤ 按 3.1 分平台执行退出循环校验 `exit_code == 0`, `orphan_procs == 0`, `wer_crashes == 0` | **绝对禁止任何 Mock / Fake / Stub！** 校验关键字 + 已加载原生库 SHA-256 摘要 + 独立观察的挑战输出；违规判 `INVALID_SHORTCUT` | 监督器签名的 `execution_manifest.json`、原始 `frame_samples.csv`、原生加载模块哈希表、独立挑战核验日志、OS 进程树快照、原图 PNG |
| **T5 真机、长稳与发版门** | **【STRICT NO-MOCK ZONE】** 已登记物理真机资产（OnePlus Android 手机、Sony Android TV 实体遥控器、iPhone/iPad、Windows/macOS/Linux 实体主机）：2h 连续播流+弹幕+翻译 Soak 压测（采集 `soak_mem_growth_mb` & `mem_drift_mb_30m` & `crash_rate_pct`）；35 平台实播抽烟；Android APK 16KiB 对齐 + `apksigner verify` + 设备回读已安装包 `candidate_digest` 与签名隔离升级（`#361`）；多镜像更新回退（`#362(4)`） | **绝对禁止 Mock 或模拟器冒充！** 校验入网设备资产表、设备代理身份与包摘要回读；缺设备保留在分母 `E` 并标 `[未实测]` | 设备代理签名真机凭证、`device_inventory_id`、`aapt2`/`apksigner` 日志、2h Soak CSV、真机原图、动作轨迹、复核人记录 |

---

## 4. 机器强制的「任务计划单（Task-Ticket）」与防作弊凭证协议

### 4.1 完整严格指标词典（覆盖全部门禁指标，拒收未知字段）

| 规范指标键 (`metrics.*`) | 类型 | 单位 | 采集来源 | 适用层级 |
|---|---|---|---|---|
| `pid` | `int` | OS PID | 监督进程直接读取真实子进程 PID | `T4`, `T5` |
| `device_id` | `string` | 匿名设备资产 ID | 入网设备清单（经受信任设备代理认证） | `T5`（T4 可选宿主机 ID） |
| `media_pts_ms` | `int` | `ms` | 真实解码器回读当前播放 PTS | `T4`, `T5`（媒体类） |
| `p99_frame_ms` | `float` | `ms` | 监督器由原始 `frame_samples.csv` 中心重算 | `T4`, `T5` |
| `janky_frame_pct` | `float` | `%` | 监督器由原始 `frame_samples.csv` 中心重算超预算帧占比 | `T4`, `T5` |
| `crash_rate_pct` | `float` | `%` | 监督器统计异常终止/ANR 占比 | `T4`, `T5` |
| `render_overflow` | `int` | count | 布局溢出异常计数（严格 `== 0`） | `T2`, `T3`, `T4`, `T5` |
| `tofu_glyphs` | `int` | count | `NotoSansSC.ttf` cmap + 渲染缺字计数（严格 `== 0`） | `T0`, `T2`, `T3`, `T4`, `T5` |
| `orphan_procs` | `int` | count | 退出后监督器进程树残留子进程数（严格 `== 0`） | `T4`, `T5` |
| `wer_crashes` | `int` | count | OS 崩溃/WER/CoreDump 计数（严格 `== 0`） | `T4`, `T5` |
| `exit_loop_runs` | `int` | runs | 平台对应退出协议连续实测次数 | `T4`, `T5`（退出类） |
| `mem_drift_mb_30m` | `float` | `MB / 30m` | 30 分钟窗口常驻内存斜率 | `T4`, `T5`（长稳类） |
| `soak_mem_growth_mb` | `float` | `MB` | 2 小时完整 Soak 测试总净增内存 | `T5`（Soak 类） |
| `silence_hallucinations` | `int` | count | 60s 纯静音 WAV 真实 ASR/MT 误提交条数 | `T4`, `T5`（翻译类） |
| `failover_ms` | `int` | `ms` | 真实 `sing-box` 环回断流到恢复首包耗时 | `T4`, `T5`（代理类） |
| `ssim` | `float` | `0..1` | `diff_audit.py` 对照签名批准金图计算 | `T3` |
| `unresolved_diffs` | `int` | count | 未闭环视觉差异计数（严格 `== 0`） | `T3`, `T5` |
| `mutation_kill_pct` | `float` | `%` | P0 状态机定向变异杀死率 | `T1` |
| `test_ratio` | `float` | ratio | 写前/写后快照增量测试行 / 正式代码行 | `T0`–`T4`（编码票） |

### 4.2 原子票据 Schema（所有必检谓词与比较算子均由签名策略自动派生，缺漏即拒收）

```json
{
  "schema": "purelive-6.4-matrix-v1",
  "policy_version": "pl64-verify-v2",
  "ticket_id": "PL64-M4-T4-018422",
  "case_id": "CASE-REQ-ROOM-VPN-STORM-01-9a71c03e4b2f8d12-s01",
  "tuple_hash": "9a71c03e4b2f8d12",
  "requirement_id": "REQ-ROOM-VPN-STORM-01",
  "milestone": "M4",
  "tier": "T4",
  "priority": "P0",
  "hotspot": "live_room_controls",
  "issue_anchors": ["#238", "#355"],
  "dimensions": {
    "client": "windows",
    "viewport": "desktop_1280x800",
    "appearance": "dark_overvideo_static",
    "platform": "twitch",
    "network_proxy": "loopback_singbox_tun_free",
    "media_playback": "hls_fmp4",
    "input_modality": "keyboard_ime_isolated_238",
    "chat_format": "danmaku_storm_500msg_355",
    "translation": "sherpa_asr_vad_silence",
    "zones_custom": "roomplan_default_vpn_cap_flip",
    "fault_concurrency": "steady_nominal",
    "lifecycle": "wm_close_endsession_exit0"
  },
  "required_artifacts": [
    "execution_manifest.json",
    "frame_samples.csv",
    "frame_capture.png",
    "challenge_verify.json"
  ],
  "pass_predicates": {
    "exit_code": {"op": "==", "value": 0},
    "render_overflow": {"op": "==", "value": 0},
    "tofu_glyphs": {"op": "==", "value": 0},
    "orphan_procs": {"op": "==", "value": 0},
    "wer_crashes": {"op": "==", "value": 0},
    "exit_loop_runs": {"op": ">=", "value": 10},
    "p99_frame_ms": {"op": "<=", "value": 16.6},
    "janky_frame_pct": {"op": "<", "value": 2.0},
    "silence_hallucinations": {"op": "<=", "value": 1},
    "failover_ms": {"op": "<=", "value": 1500},
    "test_ratio": {"op": "<=", "value": 1.2},
    "mock_forbidden": true
  },
  "verify_command_template": "python -B -X utf8 design/blueprint64/test_plan/verify_receipts.py --tickets {tickets} --receipt {receipts}/{ticket_id}.receipt.json --artifact-root {artifact_root}"
}
```

### 4.3 不可变命名空间与防作弊凭证 Schema

- **本地 `DEV_LOCAL` 路径**（与现有 `verify_receipts.py` 兼容）：`<receipts>/<ticket_id>.receipt.json`。
- **认证 `CERTIFIED_CI` 每尝试独立不可变目录**（凭证与全部产物位于同一唯一尝试目录，彻底杜绝跨轮次/跨重试覆写）：
  `receipts/<candidate_digest>/<target>/<case_id>/r<round>_a<attempt>_<run_nonce>/receipt.json`（关联产物位于该目录下 `artifacts/`，校验器强制断言 `roles(receipt.artifacts) == set(ticket.required_artifacts)`）。

```json
{
  "schema_version": 2,
  "policy_version": "pl64-verify-v2",
  "attestation_mode": "CERTIFIED_CI",
  "ticket_id": "PL64-M4-T4-018422",
  "case_id": "CASE-REQ-ROOM-VPN-STORM-01-9a71c03e4b2f8d12-s01",
  "requirement_id": "REQ-ROOM-VPN-STORM-01",
  "target": "windows-x64-release",
  "tier": "T4",
  "milestone": "M4",
  "round": 1,
  "attempt": 1,
  "status": "PASSED",
  "git_sha": "a1b2c3d4e5f6789012345678901234567890abcd",
  "source_tree_sha256": "9c2e6f5b1a847d2f0e3a4b5c6d7e8f90123456789abcdef0123456789abcdef0",
  "candidate_digest": "4f8b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b",
  "policy_lock_sha256": "7a1d9e3f5b2c4a6e8d0f1b3c5e7a9c1d3e5f7a9b1c3d5e7f9a1b3c5d7e9f1a3b",
  "environment_id": "win11-x64-1280x800-dpr1-60hz",
  "run_nonce": "nonce-8f3c91a4d7b2406e",
  "challenge_verification": {
    "observed_by": "supervisor-harness-v2",
    "video_watermark_matched": true,
    "proxy_loopback_header_matched": true,
    "asr_cue_matched": true
  },
  "git_dirty": false,
  "command": "python -B -X utf8 tools/gate/run_t4_ticket.py --ticket PL64-M4-T4-018422",
  "exit_code": 0,
  "duration_ms": 14280,
  "timestamp": "2026-12-30T08:15:42Z",
  "artifacts": [
    {
      "role": "execution_manifest.json",
      "path": "artifacts/execution_manifest.json",
      "sha256": "2b8f4c19a7e350d84f6a1c2e3b4d5f6a7c8e90123456789abcdef0123456789a",
      "bytes": 1842,
      "mime": "application/json",
      "observation_id": null
    },
    {
      "role": "frame_samples.csv",
      "path": "artifacts/frame_samples.csv",
      "sha256": "5e91a2c3d4f567890123456789abcdef0123456789abcdef0123456789abcdef",
      "bytes": 12460,
      "mime": "text/csv",
      "observation_id": null
    },
    {
      "role": "frame_capture.png",
      "path": "artifacts/frame_capture.png",
      "sha256": "7d865e959b2466918c9863afca942d0fb89d7c9ac0c99bafc3749504ded97730",
      "bytes": 94218,
      "mime": "image/png",
      "observation_id": "obs-PL64-M4-T4-018422-r1"
    },
    {
      "role": "challenge_verify.json",
      "path": "artifacts/challenge_verify.json",
      "sha256": "6c4e8a91b2d3f405162738495a6b7c8d9e0f1a2b3c4d5e6f708192a3b4c5d6e7",
      "bytes": 612,
      "mime": "application/json",
      "observation_id": null
    }
  ],
  "loaded_modules": [
    {"name": "libmpv-2.dll", "sha256": "11ab22cd33ef445566778899aabbccddeeff00112233445566778899aabbccdd"},
    {"name": "sing-box.exe", "sha256": "22bc33de44fa556677889900aabbccddeeff11223344556677889900aabbccde"},
    {"name": "sherpa-onnx-c-api.dll", "sha256": "33cd44ef55ab667788990011bbccddeeff0022334455667788990011bbccddef"}
  ],
  "metrics": {
    "pid": 38200,
    "media_pts_ms": 4120,
    "render_overflow": 0,
    "tofu_glyphs": 0,
    "orphan_procs": 0,
    "wer_crashes": 0,
    "exit_loop_runs": 10,
    "p99_frame_ms": 7.8,
    "janky_frame_pct": 0.2,
    "crash_rate_pct": 0.0,
    "silence_hallucinations": 0,
    "failover_ms": 620,
    "test_ratio": 0.68
  },
  "review": {
    "action_trace_sha256": "88aa77bb66cc55dd44ee33ff221100998877665544332211aabbccddeeff0011",
    "unresolved_diffs": 0,
    "reviewer_id": "reviewer-handle-primary"
  },
  "evidence_tags": ["real_process", "singbox_loopback", "libmpv_hw", "wm_endsession_exit0"],
  "stdout_excerpt": "PID=38200 PTS=4120ms p99=7.8ms ExitCode=0 Orphans=0",
  "mock_scan_clean": true,
  "runner_signature": {
    "scheme": "ed25519-rfc8785-canonical",
    "key_id": "ci-ed25519-2026-prod",
    "signed_payload_excludes": ["runner_signature"],
    "sig_b64": "<detached Ed25519 signature created by isolated CI private key>"
  },
  "waiver": null
}
```

人类维护者批准豁免结构（认证域须校验维护者私钥签名，签名覆盖全部关键字段并核对当前权威吊销表）：
```json
"waiver": {
  "signed_by": "HUMAN_MAINTAINER",
  "approver_id": "maintainer-handle",
  "reason": "暂缺 Sony 实体 TV 设备，待 RC 真机窗口复测",
  "expires_milestone": "M8",
  "revocation_list_version": 1,
  "approval_signature": {
    "scheme": "ed25519-detached",
    "key_id": "maintainer-ed25519-primary",
    "signed_fields": ["ticket_id", "candidate_digest", "approver_id", "reason", "expires_milestone", "revocation_list_version"],
    "sig_b64": "<detached maintainer signature verified against pinned public key and active revocation list>"
  }
}
```

### 4.4 8 条机器强制反作弊铁律

1. **铁律 1 · 禁止手改 `[x]` 与未签名自填**：Markdown 勾选框无效；认证域仅接受经隔离私钥签发、通过固定公钥验签（排除 `runner_signature` 的 RFC 8785 规范化字节）且逐字节重算产物 SHA-256 与魔数匹配的凭证。
2. **铁律 2 · 不可变构建与显式模式隔离**：`verify_receipts.py` 必须明确运行模式（`DEV_LOCAL` 仅自检，`CERTIFIED_CI` 才可签发里程碑解封，`AUDIT_REPLAY_ONLY` 永久禁签门禁）；认证构建须在干净只读 checkout 完成并钉扎 `source_tree_sha256`、`pubspec.lock` 与 `candidate_map[target]`。
3. **铁律 3 · T4/T5 三层零 Mock 防线 (`INVALID_SHORTCUT`)**：同时强制关键字零命中 + 已加载原生模块 SHA-256 哈希核验 + 独立监督驱动对动态 `run_nonce` 场景挑战（画面水印/代理日志/音频转录）的实测观察 + T5 入网硬件与安装包摘要回读；任一缺失判 `INVALID_SHORTCUT`。
4. **铁律 4 · 禁删断言、恒真替换与外部 `POLICY_LOCK`**：受保护断言清单 + AST 守卫阻断断言净减少、恒真断言与新增 `skip`；P0 状态机考核变异杀死率；全部规则、驱动、断言清单、绑定表与批准金图均钉扎在候选 checkout 之外。
5. **铁律 5 · 人类独占签名豁免 (`UNAUTHORIZED_AI_WAIVER`)**：结构强制 `signed_by == "HUMAN_MAINTAINER"` 且必填 `approver_id` / `reason` / `expires_milestone` / `revocation_list_version`；认证域验签并查权威吊销表；豁免永不计入 `measured_pass_rate`。
6. **铁律 6 · 分里程碑分端集合闭环、双轮独立认证与里程碑硬锁**：按 `(milestone, target, build_config, candidate_map[target], round)` 强制校验冻结 `tickets_sha256`、`keys(R) ∩ keys(W) == ∅` 与 **`keys(R) ∪ keys(W) == keys(E[milestone, target, build_config])`**，校验每条视觉结果的 `unresolved_diffs == 0`、动作轨迹与非空 `reviewer_id`；全部非豁免预期项须先后通过独立重置的 Round 1 与 Round 2 才解封 `M(k+1)`。
7. **铁律 7 · 防膨胀与监督器只增 3 轮止损**：单编码票 `<= 5` 个正式文件、单文件 `<= 800` 行（`check_deps.py` 强制拦停）、新增测试代码比目标 `<= 1.0x`（校验器硬上限 `1.2x`）；失败尝试写入监督器只增 `attempt_ledger.jsonl`（按稳定 `(requirement_id, module_id, failure_signature)` 计数，跨代理/提交/改名不重置），满 **3 轮** 自动锁定 `FROZEN_FOR_ARCHITECT_SIMPLIFY`。
8. **铁律 8 · 诚实分层与零伪装**：任何缺设备/未实跑票据永久留在分母 `E` 并标 `[未实测]`；分母未建立时显示 `未建立`，严禁按 `100%` 呈现。

---

## 5. 量化通关门槛表（单一版本化 `pl64-verify-v2` 策略）

> 本表为单一权威策略源；`measured_pass_rate`（实测通过率）与 `human_waived_rate`（人类签批豁免率）严格分列。契约验收要求**全部非豁免必需票据 `measured_pass_rate == 100%` 且 `keys(E_target) == keys(R_target,round)`**；开发中段检查点（如 `M3–M4` 非 P0 调优项）仅允许作为开发自检预警，正式签收里程碑须全部闭合或持有有效未过期人类签名豁免。

| 规范指标键 / 维度 | `M0–M2`（底座/协议/存储） | `M3–M4`（播放/代理/翻译） | `M5–M6`（多端 UI / Alpha） | `M7`（Beta 全量压测） | `M8`（RC -> Stable 正式发版） |
|---|---|---|---|---|---|
| **`T0` 静态、依赖与字形** | `analyze=0`, `0` 环依赖, `0` `__pycache__`, `POLICY_LOCK` 一致 | 同左 + `0` 硬编码凭据 | 同左 + `tofu_glyphs == 0` | `100%` 全仓清零 | `100%` 全仓清零 |
| **`T1` 逻辑与 `mutation_kill_pct`** | 100% + 负向控制通过 | 35 源夹具 100% + `mutation_kill_pct >= 85%` | 同左 | `mutation_kill_pct >= 90%` | `mutation_kill_pct >= 90%` |
| **`T2` `render_overflow`** | N/A | `0` | 10 视口+断点 × `2.0x` × DE/RU × RTL × `0.55x` 拖拽 全 `0` | 全矩阵 `0` | 严格 `0`（两轮独立） |
| **`T3` `ssim` / `unresolved_diffs`** | 冻结 `10,139` `inventory.sha256` | 扩展变体 `100%` 互异 | 签名金图 `ssim >= 0.995`, `unresolved_diffs == 0`, 路径 `100%` | 同左（`10,420+` 帧） | 全量 `10,420+` 帧 `0` 未结差异 |
| **`crash_rate_pct` & `wer_crashes`** | T1 异常 `0` | `0.0%` / `wer_crashes == 0` | Alpha 30m `0.0%` / `0` | `< 0.1%` / `wer_crashes == 0` | `0.0%`（2h Soak 0 崩溃）/ `wer_crashes == 0` |
| **分平台 `exit_loop_runs` & `orphan_procs`** | N/A | `>= 10` 次, `100% exit_code==0`, `orphan_procs == 0` | `>= 30` 次, `100% exit_code==0`, `orphan_procs == 0` | `>= 100` 次, `100% exit_code==0`, `orphan_procs == 0` | `>= 100` 次（两轮独立）, `100% exit_code==0`, `orphan_procs == 0` |
| **60Hz `p99_frame_ms` / `janky_frame_pct`** | N/A | `<= 16.6 ms` / `< 2.0%` | `<= 16.6 ms` / `< 1.5%` | 500 条/秒风暴 `<= 16.6 ms` / `< 1.0%` | 全场景 `<= 16.6 ms` / `< 1.0%` |
| **120Hz `p99_frame_ms` / `janky_frame_pct`** | N/A | N/A | 聊天/列表 `<= 8.3 ms` / `< 2.0%` | 高刷直播间 `<= 8.3 ms` / `< 1.5%` | 120Hz 全程 `<= 8.3 ms` / `< 1.5%` |
| **`mem_drift_mb_30m` / `soak_mem_growth_mb`** | 零句柄泄漏 | `<= 15.0 MB` / N/A | `<= 10.0 MB` / N/A | `<= 5.0 MB` / `<= 15.0 MB` | `<= 5.0 MB` / 2h `soak_mem_growth_mb <= 10.0 MB` |
| **60s 静音 `silence_hallucinations`** | N/A | `<= 1`（仅 M3/M4 调优期允许；M5 起清零） | 严格 **`0`** | 严格 **`0`**（连续 3 轮） | 严格 **`0`**（两轮独立） |
| **代理 `failover_ms` & 零冲突** | N/A | `<= 1500 ms` / `0` VpnService 冲突 | `<= 1000 ms` / 与外部 VPN 共存 `100%` | `<= 800 ms` / 三阶段测速全通 | `<= 800 ms` / Android 10–17 16KiB 零冲突 |
| **契约验收集合与豁免上限** | `T0–T1` `100%`（`0` 豁免） | `P0 100%` 实测；未闭合项须有效人类豁免且不计入实测率 | `T0–T3 100%`；`T4 P0/P1 100%`；T5 缺硬件仅允许人类豁免并标 `[未实测]` | `T0–T4 100%`；主力端 T5 `100%` P0，`human_waived_rate <= 5%` | 两轮独立认证：`T0–T4 100%`（`0` 豁免）；目标端 T5 `P0/P1 100%` 实测，非目标端未过期人类豁免 `<= 1%` |

---

## 6. 弱模型友好执行剧本与状态机（Step-by-Step Mechanical Loop）

### 6.1 票据租约、心跳续期与终态/解冻状态机

每张票据受**可心跳续期的有界租约**（默认 `lease_ttl_sec = 300`，执行监督器每 `60s` 续期一次）与**场景级执行超时**（常规用例 `timeout_sec = 600`；2 小时 `7,200s` Soak 场景 `timeout_sec = 9000`，超时即判 `FAILED` 并保存现场，对齐 `ACCEPTANCE.md §03.6`）约束：
- `PENDING -> LEASED(worker_id, expires_at)`：领取唯一原子票据；若工作节点失联且心跳超期，租约自动回收并退回 `PENDING`。
- `LEASED -> PASSED`：本轮真实执行通过并写入不可变凭证。
- `LEASED -> FAILED`：向监督器只增 `attempt_ledger.jsonl` 追加失败记录；同签名 `< 3` 次回退 `PENDING` 重试，满 `3` 次自动锁定为 **`FROZEN_FOR_ARCHITECT_SIMPLIFY`**。
- `FROZEN_FOR_ARCHITECT_SIMPLIFY -> PENDING`（**唯一授权解冻路径**）：架构师完成模型简化或根因重构产生新 `git_sha` 后，由监督器写入一条带 `remediation_id` 与审签者的重开记录（**永久保留全部历史失败账本，严禁清空计数**），以新 `remediation_epoch` 恢复可执行态。
- `LEASED -> BLOCKED_ESCALATION`：仅限经核实的外部硬件/环境缺失；该票继续保留在分母 `E` 中阻断里程碑最终解封，但调度器可继续发放其他无依赖 `PENDING` 票据。
- `BLOCKED_ESCALATION / FAILED -> WAIVED_BY_HUMAN`：仅当人类维护者提交有效签名豁免单后才归入独立处置集 `W`（绝不进入实测集 `R`）。

### 6.2 开发内循环 7 步剧本（`DEV_LOCAL` · 对齐当前 `test_plan/*.py` 真实 CLI）

```powershell
# 前置：仓库根目录，全程使用 python -B -X utf8（零 __pycache__，UTF-8 无乱码）
$MILESTONE = "M1"
$TICKETS   = "design/blueprint64/test_plan/build/tickets.jsonl"
$RECEIPTS  = "design/blueprint64/test_plan/build/receipts"

# Step 1 — 确定性生成冻结票据集与摘要（验证 unique_tuples >= 32,000 且 pairwise_coverage_pct == 100.0）
python -B -X utf8 design/blueprint64/test_plan/generate_matrix.py --out $TICKETS

# Step 2 — 仅领取当前里程碑的「下一张」未完成原子票据（禁止自行跳选）
python -B -X utf8 design/blueprint64/test_plan/generate_matrix.py --next --milestone $MILESTONE --tickets $TICKETS --receipts $RECEIPTS

# Step 3 — 仅在当前票据对应模块做最小修改（<= 5 正式文件，<= 800 行/文件，test_ratio <= 1.0x，禁止改动 test_plan/ 与批准金图），立即执行 T0 依赖门：
python -B -X utf8 design/blueprint64/test_plan/check_deps.py

# Step 4 — 执行当前票据对应验证命令，将退出码、日志与真实产物落盘到 $RECEIPTS 对应产物目录（T4/T5 严禁注入任何 mock/fake/stub）

# Step 5 — 由测试运行器/监督脚本写入 $RECEIPTS/<ticket_id>.receipt.json（基于真实 git rev-parse HEAD 与真实产物 SHA-256；禁止模型手填伪造）

# Step 6 — 单票即时机审（失败则查监督账本：< 3 次回 Step 3 修根因，满 3 次立即触发 6.4 止损升级）
python -B -X utf8 design/blueprint64/test_plan/verify_receipts.py --tickets $TICKETS --receipt $RECEIPTS/<ticket_id>.receipt.json --artifact-root $RECEIPTS

# Step 7 — 本票通过后循环回 Step 2；开发切片完成后运行里程碑本地预检（通过后方提交进入 6.3 隔离权威认证）：
python -B -X utf8 design/blueprint64/test_plan/verify_receipts.py --tickets $TICKETS --receipts $RECEIPTS --check-milestone $MILESTONE --artifact-root $RECEIPTS
```

### 6.3 冻结候选权威认证流程（`CERTIFIED_CI` · 解封里程碑的唯一合法路径）

1. **只读冻结构建**：隔离 Runner 检出不可变干净提交，按目标平台各构建一次，生成 `candidate_map` 并锁定外部 `POLICY_LOCK`。
2. **外部重生成 `E`**：使用外部钉扎的规格与生成器重建分里程碑/分端冻结集 `E[milestone, target, build_config]`，核对 `tickets_sha256`、`unique_12d_tuples`、`keys(U)==keys(D)` 及 `V -> M` 绑定。
3. **Round 1 全集执行与私钥签名**：监督器在可续期租约与场景级超时下执行 `E_exec = E \ W`，注入动态 `run_nonce` 并独立观察解码/代理/转录输出、采集原始帧样本中心重算指标，写入每尝试唯一目录 `receipts/<candidate_digest>/<target>/<case_id>/r1_a<attempt>_<run_nonce>/` 并由隔离私钥签发 `CERTIFIED_CI` 凭证；核验 `keys(R_1) ∩ keys(W) == ∅` 且 `keys(R_1) ∪ keys(W) == keys(E[milestone, target, build_config])`。
4. **Round 2 独立重测屏障**：Round 1 全集闭合后冷重置应用与环境，在独立会话与设备时间执行 Round 2，核验 `keys(R_2) ∩ keys(W) == ∅`、`keys(R_2) ∪ keys(W) == keys(E[milestone, target, build_config])` 与两轮独立会话轨迹；仅当两轮全部闭合、每条视觉结果均具责任 `reviewer_id` 且零未结阻塞项，才由认证门签发 `M(k)` 解封证明（任何代码修复产生新 `candidate_digest` 须重启两轮）。

### 6.4 持久化 3 轮止损与标准升级模板（`BLOCKED_ESCALATION`）

当监督器 `attempt_ledger.jsonl` 中同一 `(requirement_id, module_id, failure_signature)` 达到 **3 次失败**，或遇到物理硬件/外部依赖缺失时，执行者**必须立即停止修改、绝不删断言或自签豁免**，按如下模板提交升级单：

```yaml
status: BLOCKED_ESCALATION
ticket_id: PL64-M4-T4-018422
requirement_id: REQ-ROOM-VPN-STORM-01
module_id: packages/pl_media
failure_signature: "p99_frame_ms_exceeded:danmaku_storm_500msg_355"
target: windows-x64-release
milestone: M4
tier: T4
git_sha: "<current HEAD>"
candidate_digest: "<candidate digest or DEV_LOCAL>"
ledger_attempts: 3
terminal_state: "FROZEN_FOR_ARCHITECT_SIMPLIFY | BLOCKED_ESCALATION"
failure_category: "RUNTIME_CRASH | THRESHOLD_EXCEEDED | TIMEOUT | MISSING_HARDWARE | ARCH_DESIGN_CONFLICT"
repro_command: "<exact command>"
last_exit_code: 1
evidence_coords:
  - "path/to/file.dart:123"
  - "artifacts/frame_samples.csv (sha256=...)"
observed_vs_expected: "p99_frame_ms=21.4ms > max 16.6ms under danmaku_storm_500msg_355"
attempted_fixes:
  - "Attempt 1: <summary + why insufficient>"
  - "Attempt 2: <summary + why insufficient>"
  - "Attempt 3: <summary + why insufficient>"
requested_decision: "ARCHITECT_SIMPLIFY | HUMAN_HARDWARE_RUN | HUMAN_WAIVER_REVIEW"
```
