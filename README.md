# PureLive 6.4 (`purelive-6.4` Clean-Root Foundation)

本分支为 **无历史父提交的纯净空根分支（Orphan Root）**，用于在全新的 **PureLive 6.4 设计蓝图**、**Studio 6.4 交互工作台** 与 **`native/astra_ui` 6.4 光学设计底座** 之上，从零彻底重构 PureLive 新一代核心与多客户端应用（Android 手机 / 平板与折叠屏 / Android TV / iOS / iPadOS / Windows / macOS / Linux）。

## 仓库结构

| 目录 | 定位与职责 |
|---|---|
| [design/blueprint64/](design/blueprint64/BLUEPRINT.md) | PureLive 6.4 完整设计蓝图、13 项约束、[功能分区与自定义规则](design/blueprint64/ZONES.md)、[浮层与子页规范](design/blueprint64/SURFACES.md) 与 [验收标准](design/blueprint64/ACCEPTANCE.md) |
| [design/studio64_v2/](design/studio64_v2/README.md) | 完全自包含的 **PureLive Studio 6.4** 交互工作台：`10,139` 规范基线画布（`inventory.sha256` 锁定）+ `281` 项 6.4+ 扩展画布（8 大 Feature Pack / 32 新身份）= **`10,420` 画布 / `1,152` 界面身份**，内置 4 屏同步、1:1 原尺寸精看、动效四关键帧时间轴与客户端配置导出、多端与 `#1`–`#365` 全历史台账及 SSIM 自动视觉回归门禁（`diff_audit.py`） |
| [design/assets/](design/assets/) | 字体（`NotoSansSC.ttf`）、样本媒体以及 35 直播源平台图标（`platforms/*.webp`） |
| [native/astra_ui/](native/astra_ui/) | **PureLive 6.4 Optical Design OS** 共享 Flutter 底座：`design64/`（`PureLiveTokens64`、`LiquidGlassSurface64` + `liquid_glass_64.frag` 着色器、`NumberFlow64`、`SingleCursorTabBar64`、`AsyncActionButton64`、`FeedbackIslandHost64`）、`layout64/`（拖拽让位物理引擎）、`room64/`（含原生 `vpn` 槽位与缩放无关拖拽的六区直播间底座）、`components/discussion.dart`（含 `scTicker`/`filterStrip`/`jumpToLatest` 的竖屏讨论区底座）及完整 `studio64/` 扩展画布 |
| [docs/](docs/UI-GOAL.md) | 6.4 UI 目标与实时翻译架构规格 |
| [governance/](governance/feedback.csv) | 全历史 `#1`–`#360`（358 条）Issue/PR 与 35 平台/存储/渠道台账，确保从零重构不遗漏历史痛点 |

## 本地快速启动（统一最新工具链：Flutter `3.50.4` / Dart `3.14.4`）

```powershell
# 1. 拉取纯净工作区依赖
flutter pub get

# 2. 准备 Studio 6.4 资产与实时台账（校验 10,139 基线 + 281 扩展 = 10,420）
python -B -X utf8 design/studio64_v2/prepare.py

# 3. 增量渲染 6.4+ 扩展画布（或全量渲染 10,420 画布）
python -B -X utf8 design/studio64_v2/batch.py --extensions-only -j 4 design/studio64_v2/build/ext_render

# 4. 构建并启动 Studio 6.4（默认 http://127.0.0.1:19640/）
cd design/studio64_v2
flutter build web --no-pub --release --base-href /
python -B -X utf8 serve.py --port 19640
```

## 质量门禁

```powershell
# 底座分析与测试
cd native/astra_ui && flutter analyze --no-pub lib test && flutter test --no-pub

# Studio 6.4 分析、测试与自动化视觉 diff/SSIM 审计
cd design/studio64_v2 && flutter analyze --no-pub lib test
flutter test --no-pub test/studio64_v2_test.dart test/catalog_extensions_test.dart test/sections_test.dart test/television_test.dart
```

## 后续从零重构分层规划

1. **契约与状态内核（`packages/core_contracts`、`packages/core_engine`）**：严格遵循 `#190` 解耦原则，统一 35 平台模型、`ChatEvent` / `GiftDetail` / `SuperChat`、内置 `sing-box` 环回代理（`live_proxy`，零 Android `VpnService` 冲突）与四区/双语翻转端侧翻译（`HY-MT` / `ML Kit` / `Sherpa` / DeepSeek）。
2. **多端生产客户端（`apps/client`）**：直接复用 `native/astra_ui` 单一视觉与布局源（消除 Studio 与客户端双轨漂移），按 `parity_manifest.json` 台账逐端闭环 Android 手机/平板/折叠屏/TV、iOS/iPadOS、Windows、macOS 与 Linux 真机验收。
