# 使用与维护 PureLive Studio

## 安装固定版本

先按[完整离线版](../README.md#完整离线版)下载项目，或者将所有分卷放在一个目录，使用下方命令离线安装。

~~~sh
python -X utf8 design/studio/install.py ../PureLive-Studio-8893 --from-dir ../downloads
~~~

核对清单与安装脚本同目录保存。安装器会跳过已验证并解压的分卷，不会更新个人项目。若手动移除了部分截图，请在新目录重新安装。主包与运行图应保持同一版。需要更新工作区代码时，只将此目录用作 `--evidence` 来源。

## 仅在本机查看播放实图

本机重建时给 `build.py` 追加 `--local-playback .local/studio-playback`，可在对应画布的审核页查看额外实图。每组按 `design/studio/runtime` 的结构存放，使用 `windows-*` 或 `android-*` 目录、`index.json` 和带哈希的 PNG。注明真实来源、模拟输入、对应画布与当时的源码哈希。关联源码变动后截图会标为历史记录。

额外图片会嵌入生成的 HTML。含有第三方内容或个人资料的版本只保存在本地。分享或发布前用默认选项重新生成独立文件。未指定该参数时构建过程只读取项目内置的播放记录。

## 当前开发版目录

开发版有 1,120 个入口，10,139 张内置画布。上面的固定版仍是 8,893 张，安装包和历史清单保留原编号。打开开发版后在「界面」输入 #156 或完整键 route.LivePlay--androidDark，按回车直达。左栏初次显示当前入口附近至多 48 项，上下滚动时继续加载。也可以用键盘选中列表边缘的加载按钮。搜索、编号直达和上一页、下一页按完整筛选结果定位。窄分栏的双图对比中，「编辑」「预览」「实图」分别对应单图编辑、交互预览和 Flutter 实图。手机小屏可从「文件」进入代码与覆盖、项目修改记录或复制当前画布。在窄屏或低高度窗口中，用「代码与覆盖」顶部的下拉菜单切换栏目。

- [编辑器](studio/editor/)负责页面框架、目录、画布、图层、存储、导入导出、对照审核和源码查看。
- [交互预览](studio/previews/)负责本地交互和键盘操作。[渲染器](studio/renderer/)负责各页的绘制和布局。
- [翻译](studio/translation/)保留可编辑原稿、设备适配、设计参照和独立的源码定位。[运行资料](studio/runtime/)负责实图对照。[历史记录](studio/observations/)保留旧版本的审阅依据。
- [素材](assets/)、[图标](studio/icons/)和[图标镂空层](studio/cutouts/)保留原资源名和授权文件。离线页通过别名复用相同图片。开发版将大图、字体和压缩源码分成 512 KiB 的数据块，单独保存在同一个 HTML 中。打开目录时读取索引。较大的客户端和 Companion 源文件逐个压缩，选中文件后再解压。源码查看需要支持 DecompressionStream 的浏览器。编辑器和绘图规则保留可直接查询的文本。另存可编辑 HTML 会保留所有数据块，包括尚未打开的图片。原有项目 JSON 仍使用 purelive-studio/1 格式。
- [构建入口](studio/build.py)、安装器、导出工具及其输入数据仍在原目录，保持脚本路径和历史清单稳定。应用源码通过 [client-links.json](studio/client-links.json) 按入口复用，文件存在时必须有唯一锚点。

「代码 → 项目索引」可以按 Astra 应用源码、Studio 实现或 Neon 基线分类。搜索文件名、关联入口或已标注的方法，在详情中用「相关画布」跳回设计。项目索引、提示与弹层、设计规范和视觉资源每页最多 65 项。输入页码按回车跳转，修改搜索或分类后回到第一页。这里只有离线包已收录的源码和历史文件路径，未收录的文件需回到工作区查看。

在「双图对比」点击画布编号可打开「逐张核对」，点击「换图」可选参照。两处按当前选中项定位，筛选后若选中项不在结果内，则显示第一页。每页最多 48 张画布或 24 张参照图。用 Page Up 和 Page Down 翻页，搜索到唯一结果时按回车选中。翻页本身不会变更配对。参照图库支持用空格组合页面和设备关键词。

「代码 → 逐图进度」分列历史交付、当前版本有效记录和本机复核。只有手动选为「已复核」才计入本机进度。调整对应画布或替换参照会撤回该标记。修改全局配色或共享组件后，之前已复核的画布统一显示「样式已变，待复核」，保留批注和参照。共享样式可能影响多种主题和客户端，故采用全局复核范围。撤销样式修改后按原版本恢复计数。「导出 → 画布与源码索引」提供当前目录，catalog 中每张画布的 code 使用从零开始的下标指向 links。索引不含个人图片或批注，也不代表真机验收。

## 实时字幕与翻译

局域网主机的适配稿按客户端提供扫码确认、手机代填地址和手动配对。点击扫码仅预览操作与地址核对，使用示例主机。源代码索引包括[桌面主机](../apps/companion/README.md)、Flutter 设置页、客户端配对及录播协议。

录制中心的待生成示例区分「从本地日志导出原文」与普通字幕任务。前者只用已有日志，后者可转写成片音轨。当前可为带有明确字幕时间的完整 FLV 本地转封装成片生成原文日志。Studio 演示使用示例数据。

在「素材」中可按名称搜索全部图片和图标，图片每页 40 项，图标每页 120 项，输入页码回车跳转。

在「界面 → 全部功能 → 实时字幕与翻译」中，选择「翻译原稿 · 六张全图」可在主画布切换、放大和编辑六份 HTML 原图。用「双图对比」将编辑稿与已归档的 2× PNG 并排查看。另有 15 个功能入口包含 62 个状态，复用 20 种客户端配置。原有 8,893 个画布的序号保持不变，新增的 6 份原稿和 1,240 个设备与状态组合单独登记，均不继承旧版逐图或真机验收记录。

[直接打开原稿](http://127.0.0.1:18663/PureLive-Studio.html?edit=1#translation.original--sheet01) 或 [打开控制抽屉](http://127.0.0.1:18663/PureLive-Studio.html?edit=1#translation.controls--androidDark)。离线打开 HTML 时也可在地址末尾添加同样的 # 画布标识。「跟随原稿」保留原稿配色，设备适配稿还可选择浅色、深色、OLED。预览只操作本地示例。画布和图层修改随项目 JSON 保存，单个画布的修改不会自动改写其他尺寸、Flutter 源码或原始 PNG。

[原稿与生成脚本](studio/translation/originals/)保留 HTML、内联 SVG 和样式。两个 gen_sheets 脚本以 studio_core.py 为基础重新写出 HTML。默认不覆盖 PNG。维护原稿时请先保存自定义修改，若要重绘归档图片，需显式设置 STUDIO_CHROMIUM 指向浏览器可执行文件。设备布局与预览行为在 [artboards.js](studio/translation/artboards.js) 和 [artboards.css](studio/translation/artboards.css)，目录与状态映射在 [boards.js](studio/translation/boards.js) 和 [clients.js](studio/translation/clients.js)。[mapping.json](studio/translation/mapping.json) 记录客户端文件和唯一源码锚点。打包时嵌入客户端源码快照与[设计规格](../docs/live-translate/purelive_studio_translate_ui_spec.md)。本图源码展示的是该次快照，不代表客户端已经运行。

开发期间仍可用下列命令在[本机查看六张参照](http://127.0.0.1:18664/)。旧链接的多端状态选择器指向本机 18663 端口上的 Studio，完整离线版无需此服务。

~~~sh
python -X utf8 design/studio/translation_preview.py
~~~

## 保留个人修改

在“界面”中搜索标题、功能或 ID。切换设备后可用“复制当前画布”试排，在“我的画布”中保留副本。单击选层，双击改文字，方向键微调。局部属性只作用于当前画布，共享组件与主题会影响其他画布。点击“预览”后用 Esc 退出。

同一浏览器配置的同源标签可能共享本机项目。多标签冲突时，旧页面暂停写入，先另存 JSON，再刷新核对，避免覆盖其他标签的改动。移动文件或更新版本前，先用 Ctrl S 保存项目 JSON。新版中点击“导入”，或将修改合到另一个文件。命令中的路径请替换为本机路径，输出文件名应为新名称。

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

## 复核默认画布布局

对共享布局、播放器控件或素材做成批修改后，可用本机 Playwright 和 Chromium 复核基础画布。把输出放在本机临时目录，测量目录每次使用新名称。可用环境变量 `PW_MODULE` 指定 Playwright 模块，`PW_EXE` 指定浏览器。以下命令在仓库根目录执行。

~~~sh
python -B design/studio/build.py --evidence "../astra-6.3-max/design" --probe .local/probe.json --output .local/Compare.html
node design/studio/measure.cjs .local/probe.json .local/layout-run
python -B design/studio/checks.py .local/layout-run --layout
python -B design/studio/build.py --evidence "../astra-6.3-max/design" --output design/Compare.html
~~~

脚本离线检查裁切、操作区重叠、部分触控尺寸、纯色文字对比和电视焦点。先查看 `issues.json`，有异常时回到对应画布核实。全量通过后，`--layout` 只刷新 `layout-proof.json` 与 `drawn.json` 中的测量结果和绘图路径。打包时校验实际输入、测量规则与路径摘要。源码版和带对照资料的版本可能使用不同字体及图片，只有输入一致时才显示结果。

需要更新全部默认画布的 JPEG 时才给测量命令加 `--shots`，再去掉检查命令的 `--layout`。只有逐张校验了 JPEG 的尺寸和内容摘要，才会更新 `render-proof.json`。两种操作均保留人工批注，不会增加人工审核数、Flutter 实图数或真机验证数。翻译附加画布、个人编辑和交互后的状态需单独检查。

## 刷新组件验证记录

在 `native/astra_ui` 完成离线依赖解析后，用同一次检出的源码生成报告。多人协作或并行用例用 JSON，按测试编号匹配结果。普通的展开日志会重复显示同一用例名，仅适用于串行执行。报告写入本机已有的临时目录。

~~~sh
flutter --version --machine > "$OUT/sdk.json"
flutter analyze --no-pub > "$OUT/analysis.log"
flutter test --no-pub --reporter json > "$OUT/suite.jsonl"
python -B ../../design/studio/record_components.py "$OUT/sdk.json" "$OUT/analysis.log" "$OUT/suite.jsonl"
~~~

测试或分析失败时保留日志，修复后再登记。组件记录覆盖基础画布矩阵，另含交互用例。部分用例检查场景数据与焦点几何。翻译适配画布、运行截图和目视复核分别记录。修改 Flutter 包的源码、素材、依赖锁或测试输入都会使旧记录过期。

放大画布后，触屏滑动用于平移，轻点选中图层，拖动选中框上方的「移动」标签调整位置。缩放按钮以视口中心为基准，Ctrl 或 Command 加滚轮围绕指针缩放。点击百分比恢复自适应。

## 截图与离线交互

在 Windows 多画面的默认、全屏、左右和叠加画布进入对照模式，点击「Windows 播放实图」。可切换场景、放大截图并定位相关画布。[播放实图清单](studio/runtime/windows-wall/index.json)单独保存本地样片的说明和哈希。更新时用相同输入重采 Flutter 合成画面，核对帧号、格序和遮挡，再同步清单中的图片及源文件摘要。图片不匹配时构建会报错，源文件变化时保留历史标记。这些图片不计入逐图验收进度。

在已有 Flutter 环境中，用新的空目录创建一次性桌面预览宿主。先前验证使用 Flutter 3.50.3、Dart 3.14.3。完整仓库默认使用客户端的 35 枚平台徽标和 Astra 的品牌图、字体及语言包。需要对照旧徽标时，在准备命令末尾加 `--evidence ../astra-6.3-max/design`，指向保留旧图的本机设计目录。

~~~sh
python -X utf8 design/studio/runtime/prepare_host.py ../studio-run --platform linux
cd ../studio-run/preview_host
flutter pub get
STUDIO_OUTPUT="$PWD/captures" STUDIO_KEYS="detail.qualityTight--narrow" flutter run -d linux --release
~~~

如需浏览尚未核对的桌面组件图，生成离线页时附加 `--previews <截图目录>`。同一目录放置一次采集的 `run.jsonl` 和对应 PNG，生成器逐项核对画布编号、重复记录、系统类型及图片尺寸。运行图通过相对路径按需读取，移动页面时保留目录相对位置。画布下的「预览」支持翻页、原尺寸查看和定位画布。预览只代表采集当时的画面，修改代码后需重新采集。它不增加当前复核、三图对照或平台验收计数。

网页导出和 Flutter 预览宿主从本地表情包读取斗鱼的「点赞」「调皮」和快手的「赞」「鼓掌」。在悬浮窗和电视聊天画布中可对照文案、图片与连续表情。预览只使用本地样例，缺少表情包时保留文字。

Windows 可选 `--platform windows`，用 PowerShell 设置 `$env:STUDIO_OUTPUT` 和 `$env:STUDIO_KEYS`，运行 `flutter run -d windows --release`。键名以英文逗号分隔，留空会导出全部画布。Android 使用独立的系统截图流程，桌面渲染不会标为手机或电视系统截图。

只在改动编辑器或证据加载逻辑时运行下列离线检查。从仓库根目录调用，需已有 Playwright 和 Chromium，可用 `PW_MODULE`、`PW_EXE` 指向现有安装。第一条单独检查可编辑 HTML 的保存和重新打开，核对项目副本、批注、译稿解码和有图时的参照摘要。后两条要求 8,893 张历史基线对应的当前组件记录齐全，分别用于源码版和加载完整证据的对照版。翻译画布另查入口与源码映射。请将路径换成本机实际文件名。

~~~sh
node design/studio/smoke.cjs --roundtrip
node design/studio/smoke.cjs design/Source.html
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
