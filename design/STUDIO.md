# 使用与维护 PureLive Studio

## 安装固定版本

先按[完整离线版](../README.md#完整离线版)下载项目，或者将所有分卷放在一个目录，使用下方命令离线安装。

~~~sh
python -X utf8 design/studio/install.py ../PureLive-Studio-8893 --from-dir ../downloads
~~~

核对清单与安装脚本同目录保存。安装器会跳过已验证并解压的分卷，不会更新个人项目。若手动移除了部分截图，请在新目录重新安装。主包与运行图应保持同一版。需要更新工作区代码时，只将此目录用作 `--evidence` 来源。

## 保留个人修改

在“界面”中搜索标题、功能或 ID。切换设备后可用“复制当前画布”试排，在“我的画布”中保留副本。单击选层，双击改文字，方向键微调。局部属性只作用于当前画布，共享组件与主题会影响其他画布。点击“预览”后用 Esc 退出。

浏览器自动保存与浏览器配置、项目和路径有关。移动文件或更新版本前，先用 Ctrl S 保存项目 JSON。新版中点击“导入”，或将修改合到另一个文件。命令中的路径请替换为本机路径，输出文件名应为新名称。

~~~sh
python -X utf8 design/studio/build.py --project "my-design.json" --output design/My-Studio.html
~~~

JSON 包含本地修改和个人导入的图片。分享前检查内容，保存在工作树之外。网页编辑本身不会修改 Dart 代码。

## 加载完整对照

将本机交付目录（含 `design/studio/reference-library.json` 和 `design/audit/runtime/index.json`）保存在工作树外。以下示例假设将其解压到仓库旁边的 `astra-6.3-max` 目录。

~~~sh
python -X utf8 design/studio/build.py --evidence "../astra-6.3-max/design" --output design/Compare.html
~~~

打开 `design/Compare.html`，在“双图对比”查看 Neon 与 Astra。点击“Flutter 实图”核对设计、Linux 输出和适用的 Android 或 Windows 截图。“代码 → 逐图进度”可筛选运行环境。HTML 内嵌 Neon 对照和源码，运行截图按本机路径加载。换电脑时携带完整交付目录，在新位置重新构建。请勿提交这些 HTML、截图或个人工程。

原始交付的[进度](audit/review-progress.json)与[对应清单](board-code.csv)是历史快照。源码工作区显示归档记录，加载证据后按哈希匹配审核图、原图、代码输入和运行图。设计、组件或证据发生变化时，保留历史并重新采集受影响场景。每条记录分别保留旧图来源、观察、调整理由、修改后截图、Flutter 类与测试键。自动构建和测试通过不产生目视结论。

## 维护一个入口

1. 在 [画布清单](board-code.csv) 查稳定键。例如 `detail.qualityTight--narrow` 对应窄屏画质和弹幕控制。用“代码 → 画布与代码”查看共享组件影响的其他画布。
2. 区分视觉、交互和宿主业务。浏览器图层在 [renderer](studio/renderer/)，交互在 `*-preview.js`，原生组件在 [lib/src](../native/astra_ui/lib/src/)。媒体、登录和文件操作由宿主通过回调处理。
3. 若改动涉及直播间或回放的共享场景，修改 [theater-model.json](studio/theater-model.json) 或 [theater-catalog.json](studio/theater-catalog.json)，运行 `python -X utf8 design/studio/export_scenes.py theater`。该命令同时更新浏览器和 Dart 索引，其他两组可用 `shelves`、`tools`。纯样式调整无需重建数据。
4. 新增入口先在编辑器试排，明确空态、错误、返回路径、可见范围和键盘或遥控焦点。纳入正式目录时，分别更新基础目录或扩展、画布计划、来源及审阅数据、组件绑定和 [设备矩阵](../native/astra_ui/test/boards.json)。缺少同场景原图时记录参照范围，保留未验收状态。
5. 运行[针对性验证](../native/astra_ui/README.md)，重建 Studio。对照同一设备、字号和状态，逐一检查受影响页面。新增的审核结论和图像哈希需在目视复核后更新，未变化的记录可保留。

## 截图与离线交互

在已有 Flutter 环境中，用新的空目录创建一次性桌面预览宿主。先前验证使用 Flutter 3.50.3、Dart 3.14.3。复现原图时需本机交付目录中的保留标识。宿主只使用本地样例。

~~~sh
python -X utf8 design/studio/runtime/prepare_host.py ../studio-run --platform linux --evidence ../astra-6.3-max/design
cd ../studio-run/preview_host
flutter pub get
STUDIO_OUTPUT="$PWD/captures" STUDIO_KEYS="detail.qualityTight--narrow" flutter run -d linux --release
~~~

Windows 可选 `--platform windows`，用 PowerShell 设置 `$env:STUDIO_OUTPUT` 和 `$env:STUDIO_KEYS`，运行 `flutter run -d windows --release`。键名以英文逗号分隔，留空会导出全部画布。Android 使用独立的系统截图流程，桌面渲染不会标为手机或电视系统截图。

只在改动编辑器或证据加载逻辑时运行下列离线检查。从仓库根目录调用，需已有 Playwright 和 Chromium，可用 `PW_MODULE`、`PW_EXE` 指向现有安装。首条检查创建画布、保存与撤销重做，第二条检查本机对照与窄屏触控。

~~~sh
node design/studio/smoke.cjs
node design/studio/smoke.cjs design/Compare.html
~~~
