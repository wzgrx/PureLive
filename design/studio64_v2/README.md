# PureLive Studio 6.4

PureLive Studio 6.4 是唯一规范的独立 Flutter 工作台，完整覆盖 20 个业务模块、1,120 个界面标识、10,139 张画布与 10,139 条逐图审阅档案。

## 快速启动

Windows 直接双击 `Start.cmd`，或在 `design/studio64_v2` 目录运行：

```sh
python -B -X utf8 prepare.py
flutter pub get
flutter build web --release --no-web-resources-cdn
python -B -X utf8 serve.py
```

默认只监听本机回环 `http://127.0.0.1:19640/`，提供 `/api/frames-status` 与 `/frames/<key>.png` 按需图墙接口。

## 核心视图与快捷键

- **Live · 实时交互**：直接渲染真实 `SurfaceFrame64`，支持画布内真实跳转、返回栈、35 个浮层入口、ZONES 区域布局与直播间 6 区拖拽编辑。
- **Matrix · 4 屏同步**：同时联动预览 `Phone 393 Light`、`Phone 393 OLED`、`Narrow 320 @ 1.35x`、`Tablet Wide`。
- **Gallery · 10,139 图墙**：按 20 模块、20 端型、审阅状态虚拟化浏览全部 10,139 张画布。
- **Compare · 实机与四版对照**：并排 / 卷帘对比实时 6.4 渲染、一加 13 实机图与 5.8.0 / 6.0 / 6.3 / 6.4 逐图审阅档案。
- **Lab & Map · 6.4 实验室**：实时验证 `NumberFlow64`、`LiquidGlassSurface64`、`SingleCursorTabBar64`、`AsyncActionButton64`、`FeedbackIslandHost64`、WCAG AA 对比度与 20 模块巡检进度。
- **1:1 原尺寸精看**：在 `Live`、`Compare`、`Gallery` 中打开全屏 `InteractiveViewer`（0.5x–5x 缩放，`←`/`→` 切图，`1` 还原 1:1，`F` 适应窗口，`Esc` 关闭）。
- **全局快捷键**（未聚焦输入框时生效）：`Alt+Left` 返回上一页、`[` / `]` 上/下一张画布、`1`–`5` 切换五大视图。

## 批量渲染与交付

```sh
python -B -X utf8 batch.py build/review -j 2 --scale 0.35
python -B -X utf8 deliver.py build/desk build/review
flutter test --no-pub test/studio64_v2_test.dart test/sections_test.dart
```

相关设计规范见 [ZONES.md](../blueprint64/ZONES.md)、[SURFACES.md](../blueprint64/SURFACES.md) 与 [review/WORKFLOW.md](review/WORKFLOW.md)。
