# 使用与维护 PureLive Studio

## 安装固定版本

先按[完整离线版](../README.md#完整离线版)下载项目，或者将所有分卷放在一个目录，使用下方命令离线安装。

~~~sh
python -X utf8 design/studio/install.py ../PureLive-Studio-8893 --from-dir ../downloads
~~~

核对清单与安装脚本同目录保存。安装器会跳过已验证并解压的分卷，不会更新个人项目。若手动移除了部分截图，请在新目录重新安装。主包与运行图应保持同一版。需要更新工作区代码时，只将此目录用作 `--evidence` 来源。

## 实时字幕与翻译

使用当前分支生成的离线版。可在浏览器地址末尾加上 `?translation=lab` 直达多端状态。桌面点工具栏的「翻译设计」，窄屏从「项目文件」打开。单页精览和六图总览保留原稿，批注随项目 JSON 保存。切换「多端状态」后，选择客户端和场景，再切换浅色、深色或 OLED。可以切回原尺寸、对照原稿，或展开「对应客户端代码」。设计预览使用本地示例，不会请求云端服务。

维护时在 [translation](studio/translation/) 修改 clients.js 和 clients.css，在 mapping.json 维护六张图的源码定位。重新运行 build.py 会检查文件和符号，并将[设计规格](../docs/live-translate/purelive_studio_translate_ui_spec.md)一起打包。客户端配置来自 Studio 的 catalog.json。20 种配置和 59 个状态是共享布局的预览组合，设备支持及平台功能以实际客户端验证为准。

开发期间可在仓库根目录启动只读预览，在浏览器打开[本机多端状态](http://127.0.0.1:18664/)。刷新即可加载最新源码映射、六张原稿和布局，无需重新打包。复制地址可保留设备、场景和主题。批注仍在完整版 Studio 中保存。按 Ctrl C 停止预览。

~~~sh
python -X utf8 design/studio/translation_preview.py
~~~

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

在已有 Flutter 环境中，用新的空目录创建一次性桌面预览宿主。先前验证使用 Flutter 3.50.3、Dart 3.14.3。完整仓库默认使用客户端的 35 枚平台徽标和 Astra 的品牌图、字体及语言包。需要对照旧徽标时，在准备命令末尾加 `--evidence ../astra-6.3-max/design`，指向保留旧图的本机设计目录。

~~~sh
python -X utf8 design/studio/runtime/prepare_host.py ../studio-run --platform linux
cd ../studio-run/preview_host
flutter pub get
STUDIO_OUTPUT="$PWD/captures" STUDIO_KEYS="detail.qualityTight--narrow" flutter run -d linux --release
~~~

网页导出和 Flutter 预览宿主从本地表情包读取斗鱼的「点赞」「调皮」和快手的「赞」「鼓掌」。在悬浮窗和电视聊天画布中可对照文案、图片与连续表情。预览只使用本地样例，缺少表情包时保留文字。

Windows 可选 `--platform windows`，用 PowerShell 设置 `$env:STUDIO_OUTPUT` 和 `$env:STUDIO_KEYS`，运行 `flutter run -d windows --release`。键名以英文逗号分隔，留空会导出全部画布。Android 使用独立的系统截图流程，桌面渲染不会标为手机或电视系统截图。

只在改动编辑器或证据加载逻辑时运行下列离线检查。从仓库根目录调用，需已有 Playwright 和 Chromium，可用 `PW_MODULE`、`PW_EXE` 指向现有安装。首条检查创建画布、保存与撤销重做，第二条检查本机对照与窄屏触控。

~~~sh
node design/studio/smoke.cjs
node design/studio/smoke.cjs design/Compare.html
~~~

## 弹幕帧率与播放失败示例

打开“弹幕设置”的高级设置，关闭自动帧率后拖动上限。Studio 用 90 Hz、144 Hz 两个屏幕示例展示整次刷新后的目标帧率。实际设备的系统调度和绘制速度需要运行客户端测量。

在“日志管理”筛选错误并选择一条播放失败记录，可查看画面停滞或音频缓冲超时示例。电视网页预览需先开启示例日志并刷新，调试级别仍用于遥控器返回示例。预览不会读写设备日志。

## 预览观看计划

在“观看预设”中添加每日时段或倒计时，进入已有任务可改时、暂停和取消。电视模式的每日时间接受 24 小时制，倒计时为 1 至 525600 分钟。本次预览的数据只用于操作演示。开播检查、触发间隔、真实播放和系统通知在客户端中验收。可在“画布与代码”中查看对应的调度、状态查询及原生通知实现。

## 预览设置语言

在 Studio 搜索 `setting.language`，选择设备后进入演示模式，打开「切换语言」。选择跟随系统或 15 种语言之一。每个设备单独保留本次演示的选择。设置类别、控件标题和检索路径随选择切换，搜索既可用中文，也可用当前语言。退出演示后继续使用原始设计文案，已编辑的文本和截图仍保持原样。

[客户端词表](../native/astra_ui/assets/languages/)由 `build.py` 从本地打包，单个 HTML 可离线读取。语言菜单和控件选项保存在 [preferences-model.json](studio/preferences-model.json)，内容变更后使用 `python -X utf8 design/studio/export_preferences.py` 同步两个预览端。新词条使用原标签或「设置标识/原标签」，保持各语言的命名参数一致。渲染说明和动态状态仍有部分中文。

## 主图标 B 与功能图标 A

点击左上角 PureLive 标志打开图标库，切换浅色、深色、OLED 和四种尺寸。修改矢量源后重新生成 Flutter 和 Studio 资源，保留已有文件名、图标常量和码点。

- “功能与空状态”可切换 26 组图标的双态，包括房间菜单、本地互动、截图、投屏和直播回退，另含 4 个空状态。点击图形导出单个 SVG。
- “应用与托盘”可导出客户端的 PNG、ICO 和 Android 自适应图层 XML，切换背景可查看常规与录制中的两套托盘配色。
- “Windows 托盘”提供单独绘制的 [小尺寸母版](studio/brand-tray.svg) 和 16 到 64 像素的深浅色录制态。选择背景可对照系统模板效果。单独生成任务栏通知区资源可运行 `node design/studio/tray_marks.mjs`。
- “平台徽标”按客户端留白、描边和圆角预览。点击导出原始 WebP。独立源码包若缺少客户端图片，会显示实际可用数量。

- 主图标与单色模板位于 `design/studio/brand.svg`、`brand-template.svg`。使用 Node 和 `@napi-rs/canvas` 执行 `node design/studio/build_icons.mjs`。TV 横幅需要微软雅黑或 Noto Sans CJK SC。
- 功能图标来自 `design/studio/icons/`，以 24 单位画布、1.75 线宽和圆端圆角绘制。使用带 fonttools、skia-pathops 的 Python 执行 `python design/studio/media_icons.py`。新增语义应追加到码点表，保持旧码点稳定。
- `AstraSiteMark` 统一平台容器和深色轮廓。图形沿用 `apps/client/assets/platforms/`，原始对照截图保持归档。
- 按上文重新导出 Studio。历史渲染只作旧版参考，实际应用效果以新客户端验收为准。
