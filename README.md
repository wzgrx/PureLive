# PureLive 6.4 (`purelive-6.4` Clean-Root Foundation)

本分支为 **无历史父提交的纯净空根分支（Orphan Root）**，沉淀了完整的 **PureLive 6.4 执行总蓝图（M0–M8）**、**32,000 票据防偷懒验证引擎**、**Studio 6.4 交互工作台（10,650 画布，已同步 `origin/master v6.1.1+6102`）** 与 **`native/astra_ui` 6.4 单源光学设计底座**，用于从零彻底重构 PureLive 新一代核心与 8 端原生客户端（Android 手机 / 平板与折叠屏 / Android TV / iOS / iPadOS / Windows / macOS / Linux）。

> **重构总入口**：先读 [**PureLive 6.4 执行总蓝图 (`MASTER_BLUEPRINT_64.md`)**](design/blueprint64/MASTER_BLUEPRINT_64.md)，其下索引三大支柱宪法：[**总体架构总纲 (`ARCHITECTURE_64.md`)**](design/blueprint64/ARCHITECTURE_64.md)、[**视觉动效与功能设计总纲 (`FEATURE_DESIGN_64.md`)**](design/blueprint64/FEATURE_DESIGN_64.md)、[**严格验证宪法 (`VERIFICATION_PROTOCOL_64.md`)**](design/blueprint64/VERIFICATION_PROTOCOL_64.md) 与可执行 [**32,000 票据验证引擎 (`design/blueprint64/test_plan/`)**](design/blueprint64/test_plan/matrix_summary.json)。

## 仓库结构

| 目录 | 定位与职责 |
| --- | --- |
| [design/blueprint64/](design/blueprint64/README.md) | [**MASTER_BLUEPRINT_64.md**](design/blueprint64/MASTER_BLUEPRINT_64.md)（M0–M8 剧本）、[**ARCHITECTURE_64.md**](design/blueprint64/ARCHITECTURE_64.md)（16 节点零环 DAG + 选型 + 合规）、[**FEATURE_DESIGN_64.md**](design/blueprint64/FEATURE_DESIGN_64.md)（12+1 支柱 + 14 功能域 + 35 源 + 8 端）、[**VERIFICATION_PROTOCOL_64.md**](design/blueprint64/VERIFICATION_PROTOCOL_64.md)（T0–T5 + 8 条反作弊铁律）、[ZONES.md](design/blueprint64/ZONES.md)、[SURFACES.md](design/blueprint64/SURFACES.md)、[ACCEPTANCE.md](design/blueprint64/ACCEPTANCE.md) 及可执行 [`test_plan/`](design/blueprint64/test_plan/) 引擎 |
| [design/studio64_v2/](design/studio64_v2/README.md) | 完全自包含的 **PureLive Studio 6.4** 交互工作台：`10,139` 规范基线画布（`inventory.sha256` 锁定）+ `511` 项 6.4+ 扩展画布（11 大 Feature Pack / 51 新身份，含 Pack 11 主线 `v6.1.1+6102` 顶固预览/Companion 主机/全形态小窗翻译/租约隔离/313B 实测矩阵）= **`10,650` 画布 / `1,171` 界面身份**（`327/327` 变体阶段 SHA-256 互异、`511/511` 交互路径 `0` 报错），内置 4 屏同步、1:1 原尺寸精看、动效四关键帧时间轴与客户端配置导出、多端与 `#1`–`#365` 全历史台账及 SSIM 自动视觉回归门禁（`diff_audit.py`） |
| [design/assets/](design/assets/) | 共享字体（`NotoSansSC.ttf`，cmap 零缺字）、样本媒体以及全部 35 直播源平台图标（`platforms/*.webp`） |
| [native/astra_ui/](native/astra_ui/) | **PureLive 6.4 Single-Source UI 唯一真源**：`design64/`（`PureLiveTokens64`、`LiquidGlassSurface64` + `liquid_glass_64.frag` 着色器、`NumberFlow64`、`SingleCursorTabBar64`、`AsyncActionButton64`、`FeedbackIslandHost64`）、`layout64/`（`0.55x` 缩放不变拖拽让位引擎）、`room64/`（含原生 `vpn` 槽位与 `scTicker`/`filterBar`/`giftMerge` 六区直播间）、`components/discussion.dart`（竖屏 Zone 4/5/6 讨论区）及全部 10 大扩展包画布 |
| [docs/](docs/UI-GOAL.md) | 6.4 UI 目标与实时翻译架构参考 |
| [governance/](governance/feedback.csv) | 全历史 `#1`–`#360`（358 条）Issue/PR 与 35 平台/存储/渠道台账（`263/358` 历史待验缺口已全量接入 `parity_manifest.json`） |

## 32,000 票据验证与依赖门禁 CLI（`design/blueprint64/test_plan/`）

> 全程使用 `python -B -X utf8`（零 `__pycache__`、UTF-8 确定输出）。当前 `matrix_summary.json` 覆盖 **`32,000`** 唯一 12 维交叉票据（`8,548 / 8,548` 合法二元组 = **`100.0%`**、`62/62` 历史锚点；`M0:309 · M1:396 · M2:796 · M3:462 · M4:735 · M5:5,943 · M6:4,064 · M7:10,587 · M8:8,708`；`T0:309 · T1:2,539 · T2:5,617 · T3:4,566 · T4:10,308 · T5:8,661`；SHA-256 `d47a299f4ecf...`）。

```powershell
# 1. 生成 32,000 条确定性原子票据（输出至 gitignored build/tickets.jsonl）并校验摘要
python -B -X utf8 design/blueprint64/test_plan/generate_matrix.py --out design/blueprint64/test_plan/build/tickets.jsonl
python -B -X utf8 design/blueprint64/test_plan/generate_matrix.py --summary-only

# 2. 领取当前里程碑（如 M0）下一张待执行原子票据
python -B -X utf8 design/blueprint64/test_plan/generate_matrix.py --next --milestone M0 --tickets design/blueprint64/test_plan/build/tickets.jsonl --receipts design/blueprint64/test_plan/build/receipts

# 3. 执行 #190 零环依赖 DAG + 单源 UI 隔离 + 800 行守卫检查
python -B -X utf8 design/blueprint64/test_plan/check_deps.py

# 4. 机审单票凭证或校验里程碑硬锁（强制 SHA-256、T4/T5 零 Mock、仅人类豁免）
python -B -X utf8 design/blueprint64/test_plan/verify_receipts.py --tickets design/blueprint64/test_plan/build/tickets.jsonl --receipts design/blueprint64/test_plan/build/receipts --check-milestone M0 --artifact-root design/blueprint64/test_plan/build/receipts

# 5. 自检验证引擎回归套件（7/7 stdlib unittest）
python -B -X utf8 -m unittest -v design/blueprint64/test_plan/test_verification_engine.py
```

## Studio 6.4 本地快速启动（统一最新工具链：Flutter `3.50.4` / Dart `3.14.4`）

```powershell
# 1. 拉取纯净工作区依赖
flutter pub get

# 2. 准备 Studio 6.4 资产与实时台账（校验 10,139 基线 + 511 扩展 = 10,650）
python -B -X utf8 design/studio64_v2/prepare.py

# 3. 增量渲染 6.4+ 扩展画布与 511/511 交互路径回放
python -B -X utf8 design/studio64_v2/batch.py --extensions-only -j 6 design/studio64_v2/build/ext_render
python -B -X utf8 design/studio64_v2/batch.py --extensions-only --paths-only -j 6 design/studio64_v2/build/ext_paths

# 4. 构建并启动 Studio 6.4（默认 http://127.0.0.1:19640/）
cd design/studio64_v2
flutter build web --no-pub --release --no-wasm-dry-run --base-href /
python -B -X utf8 serve.py --port 19640
```

## 质量门禁

```powershell
# 共享 UI 底座分析与测试
cd native/astra_ui && flutter analyze --no-pub lib test && flutter test --no-pub

# Studio 6.4 分析、测试与 SSIM 自动视觉回归门禁
cd design/studio64_v2 && flutter analyze --no-pub lib test
flutter test --no-pub test/studio64_v2_test.dart test/catalog_extensions_test.dart test/sections_test.dart test/television_test.dart
```

## 从零重构目标架构（`M0 -> M8`，详见 `MASTER_BLUEPRINT_64.md`）

1. **纯 Dart 零环分层核心（`packages/pl_*`）**：`pl_contracts`（Layer 0）-> `pl_net` + `pl_storage`（Layer 1）-> `pl_proxy`（内置 `sing-box v1.14.12` 纯 `127.0.0.1` 环回零 `VpnService` 冲突）+ `pl_providers`（35 直播源 + IPTV）+ `pl_media`（`Media3 1.11.2` / `media_kit 1.2.6` + 录制/回看/150% 增益）+ `pl_translate`（四区翻转 + 全形态小窗翻译 + `Silero VAD v6.3` / `sherpa_onnx 2.0.4` / `purelive_tinyasr` Rust FFI + Apache-2.0 `Hy-MT3` 与桌面内置 Companion 主机）（Layer 2，严禁横向互导）-> `pl_app_core`（纯 Dart `riverpod 3.5.0`，Layer 3）。
2. **单一真源 UI 与薄 8 端宿主（`native/astra_ui` + `apps/client`）**：彻底废除双轨 UI，所有 8 端客户端直接装配 `native/astra_ui`（Standard 与 AI 风味以独立清单隔离，遵循根 `LICENSE` **GNU AGPL-3.0** 与三渠道合规边界），按 `M0 -> M8` 里程碑硬锁与 `CERTIFIED_CI` 双轮独立认证逐端闭环实机验收。
