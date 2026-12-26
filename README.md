# PureLive · Astra 6.3 Max

这个分支从[空根提交](https://github.com/wzgrx/PureLive/commit/a7dd8f47384b543c7156558401f1054df7a06209)开始，包含 **PureLive Studio 编辑器**、[独立 Flutter 界面组件包](native/astra_ui/)和[开发中的客户端](apps/client/)。设计参考固定在 [Neon 6.0](https://github.com/wzgrx/PureLive/commit/9e67030e1059b07fceb4c97540c06ff318ae108e)。

## 客户端开发

当前为 6.3.0 开发分支。请到 [PureLive 发行列表](https://github.com/wzgrx/PureLive/releases) 查找以 `v` 加版本号命名的客户端。日常使用请选择未标注 Pre-release 的版本，跳过 `native-*` 依赖包和 `studio-*` 设计工具。请查看 [启动和验证](apps/client/README.md)、[功能与历史反馈核对](governance/README.md)。下方的设计审核数字属于 Studio 固定版本，客户端功能单独统计。

[局域网翻译主机](apps/companion/README.md) 可选配本地识别与翻译模型，主机依赖与客户端分开安装。当前处于开发阶段。

## 完整离线版

[下载编辑器和全部运行图](https://github.com/wzgrx/PureLive/releases/tag/studio-6.3-max-8893) · [只下载可编辑主包](https://github.com/wzgrx/PureLive/releases/download/studio-6.3-max-8893/PureLive-Studio.zip)

在仓库根目录使用 Python 3.10 或更高版本，一条命令下载、核对 SHA-256 并解压至仓库外的新目录。请预留约 8 GB 可用空间。中断后重复相同命令即可继续。只需编辑器、Neon 对照及代码时，可加 `--editor-only`，以后去掉此项即可补全运行图。

~~~sh
python -X utf8 design/studio/install.py ../PureLive-Studio-8893
~~~

用 Edge 或 Chrome 打开 `../PureLive-Studio-8893/design/PureLive-Studio.html`。下载完成后可以离线使用。此版本的组件图与源码固定在 [da75c5d5b](https://github.com/wzgrx/PureLive/commit/da75c5d5b7fd3b76d1894b7bae908e879873150c)。设备图与平台预览范围见下表。

## 使用工作区源码构建

在仓库根目录使用 Python 3.10 或更高版本运行以下命令。生成过程仅使用标准库，无需启动服务器。

~~~sh
python -X utf8 design/studio/build.py
~~~

用 Edge 或 Chrome 打开 `design/PureLive-Studio.html`。在“界面”搜索“画质”或 `detail.qualityTight`，选择窄屏，点击“预览”试用按钮。“代码”可定位绘图函数、Flutter 类、关联画布和测试。修改后点击“保存项目”导出 JSON。

源码版包含全部可编辑画布、脱敏示例、Flutter 代码和**交付记录**。Neon 对照、品牌图和运行截图由完整离线版提供。源码版以文字标识替代品牌图，实时图像核验与交付记录分别显示。有本地完整版时，使用[维护说明](design/STUDIO.md)中的命令恢复对比。

## 审核范围

[按图查代码与结论](design/board-code.csv) · [按平台与入口查进度](design/audit/review-progress.json) · [逐图观察和改动](design/studio/visual-notes.json)

| 交付内容 | 本轮记录 |
| --- | --- |
| 入口与预设 | 1,104 个入口，35 个来源，20 种设备预设 |
| 设计审核 | 8,893 / 8,893 张，待审 0 张。8,801 种不同的渲染结果，92 张与其他画布同画面，可分别编辑 |
| Neon 对照 | 1,587 张不同参照，含原组件、布局和关联场景。来源范围随图标明 |
| Flutter 输出 | 全部 8,893 张都有 Linux 宿主组件图。其中 3,373 张另有 Android 模拟器系统截图，1,078 张另有 Windows 组件图 |
| 目标平台 | 5,410 张有对应平台预览，含 Linux 目标 959 张。其余 3,483 张仅在 Linux 上按目标尺寸渲染 |
| 自动验证 | 增量累计 8,893 条画布用例和 79 条行为用例。逐图审阅记录独立维护 |

上表仅统计已交付的 Studio 离线版。当前分支另有[客户端入口](apps/client/lib/main.dart)、[播放器与平台接入](packages/media/)、[来源适配](packages/providers/)和各端原生工程。可从 [Studio 代码映射](design/studio/client-links.json) 查找实现。当前源码尚待集中编译和各端验收，未发布 6.3 客户端。

## 日常开发

- [维护、对照与截图](design/STUDIO.md)
- [组件使用与针对性测试](native/astra_ui/README.md)
- [编辑器源码](design/studio/) · [模拟场景宿主](design/studio/runtime/)
- 字体、图标和样例图片的许可与来源随 [design/assets](design/assets/) 保留。编辑器和设计证据只供开发使用。
