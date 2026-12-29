# PureLive 6.4 维护与重构指南（`purelive-6.4` 空根分支）

当前分支为从空根起步的 PureLive 6.4 彻底重构基线，设计目标见 [UI-GOAL.md](docs/UI-GOAL.md) 与 [BLUEPRINT.md](design/blueprint64/BLUEPRINT.md)。

## 1. 6.4 UI 与功能分区铁律

修改 Studio 6.4、共享 `native/astra_ui` 或新建客户端页面前，必须遵循 [ZONES.md](design/blueprint64/ZONES.md) 与 [SURFACES.md](design/blueprint64/SURFACES.md)：

- 先按真实任务定义功能区，再分配控件身份、可移动目标、锁定项与窄屏回退；禁止先堆工具池或恢复旧版四周方向停靠。
- 直播间固定六区（01 主播与房间 / 02 画面上沿 / 03 画面下沿 / 04 聊天标签 / 05 消息区 / 06 输入区），`RoomPlan` 原生支持 `vpn`（代理节点）、`cap`（字幕翻译）、`flip`（切换直播间）等槽位在兼容区间拖拽与锁定。
- 所有视觉材质遵守 90/8/2 中性色体系、`SurfaceScale64.squircle`、`LiquidGlassSurface64`（视频上强制 `overVideo: true` 静态保护）、`NumberFlow64` 等宽数字滚动与 WCAG AA 对比度。
- 新增界面严禁引入本地字体 `NotoSansSC.ttf` 缺失的字符，方向与动作图标统一使用 `Icons.*` / `AstraIcons.*`。

## 2. 双层扩展与单源收敛规则

- [catalog.json](design/studio64_v2/assets/catalog.json)（`10,139` 基线画布）与 [inventory.sha256](design/studio64_v2/inventory.sha256) 保持冻结只读，用于回归对照。
- 所有 6.4+ 新增功能模块一律通过 [catalog_extensions.json](design/studio64_v2/assets/catalog_extensions.json)（Feature Pack）+ `native/astra_ui/lib/src/studio64/ext_*.dart` 增量注册，并使用 `batch.py --extensions-only` 秒级渲染、`diff_audit.py` 自动视觉回归筛选。
- 后续从零构建 `packages/*` 与 `apps/*` 时，必须直接复用 `native/astra_ui` 中的共享控件与 `room64` / `discussion` 底座，并在 [parity_scan.py](design/studio64_v2/parity_scan.py) 自动更新接入台账。

## 3. 最小验证门禁

1. 根工作区：`flutter pub get`（确认 100% `up-to-date`）。
2. Studio 资产与台账：`python -B -X utf8 design/studio64_v2/prepare.py`（零 `__pycache__`）。
3. 静态分析与测试：`native/astra_ui` 与 `design/studio64_v2` 均须 `flutter analyze --no-pub lib test` 0 issues 且相关单测全绿。
4. 实测边界诚实标注：未在真机/目标宿主机运行的端型一律标明 `[未实测]`。
