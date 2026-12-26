# PureLive Astra 客户端

此目录是开发入口。Android 开发包标识为 `com.mystyle.purelive.astra`，使用独立资料库，不覆盖旧版。已接入版本检查、下载与校验逻辑，生产签名、各端安装和升级仍待验收。

## 开发状态

工作区已更新依赖锁文件，正在进行集中编译和验收。普通推送不执行构建，Apple 工作流保留手动入口。Windows 构建需要 Visual Studio C++ 工具链，以及可从 PATH 启动的 NuGet CLI，供内置浏览器插件获取 WebView2 和 C++ 依赖。

## 本地启动

使用 Flutter 3.50.4 与 Dart 3.14.4，从仓库根目录进入应用目录。工作区锁文件在根目录。Android 使用 Java 21、Android SDK 37.2、NDK 30.0.16248370、Gradle 9.9.4 和 AGP 9.5.3。

~~~sh
cd apps/client
flutter pub get --enforce-lockfile
flutter run -d <设备标识>
~~~

## Android 手机、平板与电视

单台设备调试可指定目标，例如 `flutter build apk --debug --no-pub --target-platform android-x64`。单包模式下，Flutter 引擎、播放器和插件库按同一组架构打包。默认包含 ARMv7、ARM64、x86_64，不包含 32 位 x86。分包模式由 Gradle 按 ABI 拆分，四包任务需要全部三个架构。

完成上述依赖解析，在仓库根目录设置好 `ANDROID_HOME`，运行 `python toolchain/android_build.py`。一次 Release 构建生成 ARMv7、ARM64、x86_64 和通用四个独立 APK，均使用同一个构建号。[打包脚本](../../toolchain/android_build.py)核对实际包名、版本、手机和电视入口、原生库 ELF 架构、ZIP 对齐和 64 位库的 16 KB 加载段对齐。相同源码和环境下已有本次四包产物时，可用 `--pack-only` 重新核验和导出。

默认输出至 `apps/client/build/installers/android/astra/`。仅在准备旧版升级包时显式传 `--identity upgrade`，输出至独立的 `upgrade/`。两者都是未签名中间产物。正式升级需使用原签名，并复验安装、数据迁移和更新清单。

## Windows x64 安装版和便携版

在仓库根目录运行 `python toolchain/windows_build.py --iscc "Inno Setup 的 ISCC.exe 完整路径"`。也可以预设环境变量 `PURELIVE_ISCC`。使用 Python 3.10 以上，安装 Visual Studio C++ 工具链，将 Flutter 和 NuGet 加入 PATH。[打包脚本](../../toolchain/windows_build.py)按 CMake 安装清单提取运行文件并核对启动插件和托盘依赖，补齐主程序、WebView2 加载器和项目许可证。安装器核对 EXE 版本与构建号，两个包输出至 `apps/client/build/installers/`。仅在同一源码已构建 Release 时使用 `--pack-only`。

- 安装版沿用 Astra 用户资料目录，与旧版 PureLive 分开。退出录制和转码任务后再更新。安装器仅维护自己的安装目录。新版安装器会在请求退出前核对程序文件的四段数字版本。允许同版本修复，升级时构建号须递增且主、次、修订版本组成的版本号不得回退。读取版本失败时保留原文件。
- 便携 ZIP 完整解压后保留 `PureLive-Astra-Portable.txt`，本地资料位于程序旁的 `UserData/astra-v1`。请使用可写目录，避免资料不可写时误开另一份档案。两种更新包都存在时，便携版优先选择 ZIP，安装版优先选择安装器。
- 移动或升级便携版前退出全部窗口和托盘，备份 `UserData`。将新版本完整解压至另一目录，再复制原来的 `UserData`。勿转发个人资料。系统凭据和外部文件路径需单独核对。旧版 Neon 数据通过下方的迁移入口导入。

## Linux x64 便携包

在 Linux x86-64 上准备 Flutter 桌面工具链、Python 3.10 以上、binutils、GTK 3、epoxy、PulseAudio 和 WebKitGTK 4.1 开发包。完整包包含账号与访客网页进程，要求 WebKitGTK 2.40 以上。在仓库根目录运行以下命令。

~~~sh
source toolchain/linux-mpv.sh
python3 toolchain/linux_build.py
~~~

[打包工具](../../toolchain/linux_build.py)按锁文件解析依赖，构建 Release，从成品读取版本和构建号，核对 pubspec、插件加载路径和本机动态库依赖。打包时按 CMake 安装清单逐个核验文件，拒绝缺件、链接和残留文件。默认输出至 `apps/client/build/installers/` 并打印 SHA-256。仅在刚刚完成同一份源码的 Linux Release 构建后使用 `--pack-only`，版本一致本身无法证明源码一致。正式分发前仍需核对目标发行版、第三方库及许可证。

解压并进入应用目录后可直接运行 `./astra`。可选的 `python3 desktop.py install` 注册当前用户的菜单入口和“打开方式”，支持带空格的文件路径。移动或换版前先在原目录运行 `python3 desktop.py remove`。如菜单已由其他安装或用户修改，工具会保留现有文件。独立启动还需要系统图形、音频和桌面会话服务。

## Android 覆盖升级

常规构建保留 `com.mystyle.purelive.astra`。需要生成与旧版同包名的 APK 时，在客户端目录显式指定发行标识。此参数仅影响 Release 包。仓库没有配置生产签名。

~~~sh
flutter build apk --release --split-per-abi --android-project-arg=pureliveReleaseIdentity=upgrade
~~~

- 核对每份成品的包名 `com.mystyle.purelive`、实际版本号、ABI 和签名证书。旧版按架构增加偏移，6.0 x86_64 的实际版本号为 10000。新包从 16300 起，通用包和分架构包使用同一个构建号。后续每次发版都要递增，包括相同版本名的重发。
- 同包覆盖后，空关注页检测到旧库时可直接进入“旧版数据迁移”。也可打开“备份与同步”中的“读取旧版数据库或 Hive 文件”，选择“预览本机旧版资料”。如需恢复搜索记录，在预览中单独勾选。确认合并范围前，旧库保持原状，新库保留已有数据。已登录账号和仅限本机的凭据需单独处理。
- 两个包名并存时，先在旧版导出备份，再到 Astra 导入。请保留旧版，直到确认关注、历史和设置已恢复。

## 桌面旧版资料迁移

先退出旧版所有窗口。在“备份与同步”中选择“选择旧版资料目录”，也可以直接选保存数据库的目录。

- Windows 便携版选含 `UserData` 的安装目录。原安装目录不可写时，选 `%APPDATA%`，查看 `com.mystyle/纯粹直播 Pure Live/pure_live.db`。
- Linux 选择 `$XDG_DATA_HOME`（通常为 `~/.local/share`），查看 `com.mystyle.purelive` 或 `pure_live` 目录下的主库。
- macOS 选择旧容器的 `Library/Application Support`，查看 `com.mystyle.pureLive` 下的主库。

只查所选目录内的已知相对路径。出现多份资料时，按路径、修改时间和大小选择一份预览，核实关注和历史后再确认。自定义路径可直接选择单个文件。请保留原数据至核验完成。

旧版异常退出时，最新关注和续播位置可能只保存在同目录的 `pure_live.db-wal` 中。请先退出旧客户端，保留整份目录和原文件名。桌面优先选择资料目录，同包升级优先预览本机资料。预览时会把主库与可见的日志复制到临时目录恢复，原库保持只读，大小限制为两者合计 512 MiB。系统文件选择器有时只交付单个文件，缺失的日志不会随主库自动恢复。如果预览缺少最近记录，请取消导入，核对完整目录或使用旧版导出的备份。

## Apple 构建和旧版资料

先在客户端目录运行 `flutter pub get --enforce-lockfile`，再从仓库根目录运行以下命令。需要装有 Xcode 的 Mac。省略 `--identity upgrade` 时构建独立的 Astra 包。升级选项只用于 Release。

~~~sh
python3 toolchain/apple_build.py ios --identity upgrade
python3 toolchain/apple_build.py macos --identity upgrade
~~~

- [构建脚本](../../toolchain/apple_build.py)从 pubspec 取三段版本和构建号。开发版后缀单独传给客户端，用于版本比较和诊断。它检查成品的可执行文件、版本、主程序和扩展标识、分享组配置及旧链接入口。iOS 构建不签名。成品检查后在 Mac 上运行[镜像录像回归](../../toolchain/apple_mirror_test.m)，使用与 iOS 客户端相同的写入实现，解码检查转向、留黑和断开收尾。手机和 iPad 的实际接收与编码仍需单独验证。默认只编译和检查，普通推送不会启动 [Apple 工作流](../../.github/workflows/apple.yml)。
- 需要测试包时，在对应命令末尾加 `--output out/apple/ios` 或 `--output out/apple/macos`，选择尚未创建的输出目录。每端两个文件都通过回读后才生成该目录。在目录内运行 `shasum -a 256 -c SHA256SUMS.txt` 复核。版本后缀保留在文件名中。
- iOS 生成未签名 IPA 和使用本地临时签名的 `ios-trollstore.ipa`。签名只在副本上进行，按内嵌库、分享扩展、主程序的顺序处理。macOS 生成通用 ZIP 和 DMG。脚本从归档解包、只读挂载磁盘映像，检查实际程序标识、架构及已签名程序的权限。这些文件用于测试，尚需单独验证设备安装、覆盖升级、分发签名及公证。
- 手动作业选中 `packages` 后，先保留已验证的包和校验清单 5 天。选中 `smoke` 时再核对 macOS 发布版窗口，iPhone 和 iPad 共用一次模拟器 Debug 构建，分别记录启动和截图结果。部分产物不代表全部端通过。下载时核对名称中的 `standalone` 或 `upgrade` 和提交号。工作流不创建 Release。
- 标识以 [5.9.0 发布附件](https://github.com/wzgrx/PureLive/releases/tag/v5.9.0%2B5153)为准。iOS 使用 `com.mystyle.purelive.liu`，扩展后缀为 `.ShareExtension`。macOS 使用 `com.mystyle.pureLive`，保留原大小写。开发包继续使用 `com.mystyle.purelive.astra`。
- 覆盖前先导出备份，核对原安装实际标识和签名团队。用户重新签名的安装包可能使用其他标识。iOS 分享还须核对主程序和扩展实际签名中的 App Group 及共享文件读写。仅检查 Info.plist 不足以验证签名和原数据容器。
- 在原容器内可通过“读取旧版数据库或 Hive 文件”预览本机旧库，选择范围后再确认。macOS 仍可选择旧版资料目录。未找到原资料时可另选备份文件。

## 全平台更新清单核验

正式分发前，将同一版的三个分架构签名 APK、两份 Windows 包、Linux 归档、两份 macOS 包和两份 IPA 放在独立目录。用正式版构建号替换示例，保留之前完整的两份更新 JSON。在仓库根目录执行以下命令。

~~~sh
python3 toolchain/release_manifest.py --previous previous/assets --packages artifacts --notes notes.md --date 2026-12-26 --version 6.3.0 --build 16301 --android-build-tools "$ANDROID_HOME/build-tools/37.0.0" --output staged
dart apps/client/tool/release_probe.dart staged/assets previous/assets/releases.json artifacts
~~~

`staged` 需为新目录。工具生成两份清单和 `SHA256SUMS.txt`。提供 SDK 路径时会核对 Android 原签、版本、包名、启动入口和 ABI。省略该参数仅适合离线格式检查。其他平台沿用各自的打包校验。发布完成后核对实际下载文件的哈希，再同步两份更新清单。

在仓库根目录完成依赖解析后，运行 `dart apps/client/tool/release_probe.dart <清单目录> [上一版releases.json [成品目录]]`。清单目录包含 `version.json` 和 `releases.json`，最新版本排在首位。工具只读取本地文件，复用客户端解析器核对各端默认安装包、版本、下载地址和历史文件数量。首条记录须与发布目标一致，新构建号须高于历史记录，避免版本号更高但客户端拒绝安装。平台、架构和发行格式按完整包名核对，额外标记须先纳入选包规则。全端发版时保留 Android 三个分架构包，旧版客户端不会选择通用包。

传入上一版清单可核对旧记录是否按原顺序完整保留。再传入成品目录，工具会逐个比对所选文件的字节数和 SHA-256。仅检查清单时会显示 `metadata only`。正式签名、线上下载和安装升级需另行验证。

## 集中检查

全仓分析前，在 `native/astra_ui` 单独执行 `flutter pub get --enforce-lockfile`，在 `native/ort_shared`、`native/ort_apple`、`native/speech_ai` 分别执行 `dart pub get --enforce-lockfile`。标准版工作区使用 `native/speech_standard`。AI 和 Apple AI 的覆盖文件仅在独立构建副本内复制为 `apps/client/pubspec_overrides.yaml`，各自解析依赖。Apple AI 为兼容 nativeapi 单独固定 code_assets 2.2.0，更新后需检查 ONNX 的构建钩子和 Apple 平台动态库装载。

设置环境变量 `PURELIVE_TEST_FFMPEG=1` 后运行客户端和 adapters 测试，可同时覆盖本地音频解码和[分轨录制](../../packages/adapters/test/paired_recording_test.dart)。需在 PATH 中提供带 libx264、AAC 的 FFmpeg 和 ffprobe。分轨样本在临时目录生成，仅通过本机回环地址读取。

## 客户端入口与证据范围

- 热门页打开哔哩哔哩、斗鱼或虎牙房间，切换线路、关注和返回。可从搜索栏输入房间号、分享链接或媒体直链。
- 使用菜单选择本地视频或 IPTV 播放列表。旧库与备份只做显式导入，确认后合并缺失的关注、历史和部分设置。资料导出可选择仅关注、普通 JSON、gzip 或加密的 .plb。
- 早期构建实播核对过三站访客消息。其余来源的实现进度见[来源台账](../../governance/sources.csv)。输入框发送的弹幕仅本地可见。播放器保留本地弹幕、全屏、锁定、音量、镜像和画面适配。Android 由 Media3 的首帧事件驱动，桌面由 mpv、有效视频平面与时钟共同确认。真实解码能力依赖设备、线路和编码。
- [功能范围和缺口](../../governance/README.md)按实际进展更新。开发版包含尚在接入的入口。

## 集中验收时的定向检查

在本目录运行 `flutter test --no-pub test/workflows_test.dart`，覆盖会话竞争、重复合并、弹幕间距和播放列表切换。只调整某个组件时可从仓库根目录按 [Studio 说明](../../native/astra_ui/README.md) 运行该画布的测试。

Linux 可运行真实离线媒体检查。使用一个新目录存储临时样片。

~~~sh
dir=$(mktemp -d)
ffmpeg -v error -f lavfi -i testsrc2=size=640x360:rate=25 -f lavfi -i sine=frequency=440:sample_rate=48000 -c:v mpeg4 -c:a aac -t 6 "$dir/probe.mp4"
flutter build linux --debug -t tool/playback_check.dart
ASTRA_TEST_MEDIA="$dir/probe.mp4" build/linux/x64/debug/bundle/astra
~~~

该检查要求活动的音频后端。只确认解码、播放时钟、接口输出和离房，物理扬声器及硬件解码需单独验证。重新构建常规客户端时用 `-t lib/main.dart`。

## 网络电视

在设置中打开 IPTV，或在热门选择网络电视。可以从文件或链接导入 M3U、TXT，多列表可直接切换。在 IPTV 设置里选择当前在线列表后，可启用每日自动同步。默认关闭，启用后进入网络电视或设置时检查 24 小时间隔。订阅地址保存在本机资料库中，移除列表会一并清除。若地址含访问参数，请勿公开资料库。

内置频道取自 [iptv-org](https://iptv-org.github.io/iptv/countries/cn.m3u)，共享节目单取自 [XMLTV](https://epg.zsdc.eu.org/t.xml.gz)。支持按播放列表导入 XML 或 gzip 文件。播放器内打开节目单，使用匹配按钮指定电视台。

## 多画面

打开关注页菜单中的多画面，电视端从侧栏进入。先点格子，再从关注、历史、热门或网络电视选台。也可以在选台栏输入直播分享链接并回车。长按或右键点格子可换台、调整弹幕、音量、裁剪和线路。M 静音，F 或 F11 全屏，I 切换沉浸，Esc 退出全屏。扩展屏图标用于开启或结束联动，右键或长按重新选屏。副屏播放单独占用一路资源，声音保留在主屏。自动换台按当前来源轮播，可以分别选择格子和时间间隔。

## 接收屏幕镜像

在可信局域网内配对后，由共享方选择设备和画面，接收方确认。共享只传画面，接收方可以留存截图或录像。共享前请隐藏私人信息。接收结束后，只有本次自动暂停的原房间会在回到前台时恢复，换房、主动暂停和定时休眠会取消恢复。

- 在浏览器接收时，截图保存为 PNG，录像格式随浏览器而定。若未自动下载，可在“本机镜像文件”中点击下载。页面仅保留最近两份链接，断开配对或关页前请先保存。
- 在应用接收时，Android 10 及以上的镜像截图优先存到系统相册的 PureLive 文件夹。打开外部文件选择器可能会让接收端退到后台并停止镜像。无声录像保存到录制中心，单段达到 10 分钟或约 128 MiB 时自动收尾。录像中途转屏时，画面在原画布内等比居中，空余区域留黑。桌面录像依赖纹理读回和本机带 libx264 的 FFmpeg。
- 浏览器中的“在播放设备上保存直播”会向播放设备发出确认请求，与接收端本地保存镜像画面分开。

以上为 Astra 分支的设计和代码行为，设备兼容性待集中验收。

## 录制中心

在直播间按录制按钮，或在多画面长按、右键打开指定格的菜单。开播自动录制在应用运行期间每两分钟检查一次，关闭后保留任务。停止当次录制和取消定时检查是两个独立操作。文件页提供本地播放、导出和另存 MP4。默认在应用私有目录录制，卸载前请导出。Android 也可选择应用专属存储卷。Android 11 起选择共享文件夹时，直接写入受限才会提示所有文件访问权限。可取消并保留原目录。更换录制库后需重新确认是否自动清理。可在录制设置中选择同时保存弹幕、文件容量上限和完成后转封装。

本分支对直连 FLV 和 TS 按完整标签或传输包收尾。未加密的 HLS 支持完整 TS、带初始化段的 fMP4，以及服务器正确响应字节范围的分片。直播清单起录时只取最新连续片段。录制中遇到缺片、节目时间突变或已写分片被替换时保留连续部分。同一线路的地址刷新须核对重叠片段，分轨必须同时通过检查。独立音轨与视频清单按同一场次、分片时间和容器配对。Windows 和 Linux 已验证本地 TS 与 fMP4 双轨合录及编码起播延迟。真实直播的长时间同步、换线和断流恢复仍待验证。系统回收进程后可恢复已完整写入的部分，中间缺失的时段不会自动补录。

完成后默认尝试另存 MP4，保留已关闭此选项的设置。桌面使用本机 FFmpeg，Android 使用 Media3，iOS 使用 AVFoundation。常见的 H.264 或 H.265 FLV 原片也可在应用内直接重新封装，支持无音轨或单声道、双声道 AAC-LC 音轨。iOS 优先使用这条本地路径，其他客户端在原有导出器失败时尝试。已完成写入、仍待转封装的原片，可在应用重启并识别原片后接续处理。文件页会显示等待、处理中或失败原因，失败后可重试并单独导出原片。原生支持的容器、格式和退出行为待跨端验收。

## 房间与备份

长按关注或热门卡片，或者点击直播间标题栏右侧的关联按钮。可查看本机观看次数、写备注、调整标签、从链接或关注和历史列表选择关联直播间。点击已关联的主播可换房。清除观看历史会一并删除本机观看次数。

设置中的备份入口支持预览 JSON、gzip、加密的 .plb 和旧 SQLite 副本。默认合并并保留本机修改。替换仅对所选且可完整读取的分组生效，写入前会再次确认。确认替换前请检查本机独有的项目。只恢复附件时可取消全部常规项。

- 手动导出到本机或 HTTPS 云盘时，可单独加入最近 2,000 条本地互动记录，包括弹幕正文和模拟礼物。恢复只合并记录，不重放或重复结算。自动备份和仅关注备份均排除这些记录。
- 包含设置时还可单次加入多画面布局或自建网络电视频道。普通 JSON 和 gzip 文件未加密，播放与订阅地址可能包含私人参数。完整的自建列表可在“仅恢复网络电视”中单独确认替换。
- .plb 使用独立口令。平台账号保留原有设备密文，设备密钥、云盘密码和媒体文件留在本机。换设备后可能需要重新登录。
- 局域网互传使用 HTTP，请仅在可信网络操作。自建频道、布局和登录资料不参与。互动记录需要两端单独勾选，常规项的批量选择不会更改这个开关。导入预览仍可撤销。开启接收后最长开放十分钟，单次请求自到达起最多保留 150 秒，过期后使用新配对码重试。

## Twitch 弹幕授权

未授权时使用访客模式。要以自己的身份接收聊天，请在「设置 → 平台账号 → Twitch → Twitch 弹幕授权」获取设备码，打开 Twitch 官方激活页并输入。电视可用手机打开，二维码只包含固定的激活页地址。只申请读取聊天的权限。网页播放登录独立管理。

维护者可以在构建时用 `--dart-define=PURELIVE_TWITCH_CLIENT_ID=<公开客户端ID>` 配置已注册的公开应用。未预设时可以在设备上填写自己注册的 Twitch 公开客户端 ID。请勿填入客户端密钥、密码或登录资料。详见 [Twitch 设备授权](https://dev.twitch.tv/docs/authentication/getting-tokens-oauth/#device-code-grant-flow) 与 [授权状态校验](https://dev.twitch.tv/docs/authentication/validate-tokens/)。

授权仅保存在本机加密存储中，不包含在账号备份中。在同一页面可以移除本机授权。平台拒绝登录时恢复游客弹幕。Studio 仅演示页面和状态，不会发起授权。

## 其他访客来源

热门页和搜索页左侧的网格按钮可直接选择站点。各站的目录、搜索、播放和互动能力见[来源台账](../../governance/sources.csv)。部分搜索只在当前推荐中匹配，访客权限、地域及直播状态会影响结果。

## 分享

搜索框可输入完整分享文案和支持的直播间裸域链接，按回车打开。粘贴按钮会直接解析。Android 系统分享面板支持发送纯文本到客户端。设置中的剪贴板识别默认关闭，开启后遇到新链接时才会提示是否进入。

## 直播回放

从首页菜单、电视侧栏或支持平台的直播间标题栏进入。虎牙、斗鱼、哔哩哔哩、CHZZK 可按主播读取公开回放。向下滚动加载，日期和关键词筛选当前已载入的结果。支持倍速、时间条、键盘左右键、前后十秒、横向拖动和继续播放。从房间进入的回放可返回直播。

## 系统窗口和应用图标

Android 手机播放时可用播放器上的画中画按钮。自动进入小窗默认关闭，关闭小窗后默认暂停，设置中可以调整。播放防息屏随会话启停，房间音量单独保存在本机。

五个客户端从 Studio 的 [蓝色电视标识](../../design/studio/brand.svg)生成原生应用图标。安装 Node 26 和 @napi-rs/canvas 0.1.100，在仓库根目录运行 `node design/studio/build_icons.mjs`。生成器会写入 Android、Apple、Windows、Linux 各宿主的图标资源。客户端运行时不需要生成器。

## 按链接和账号打开直播

搜索栏可直接粘贴分享文本，也可以先在平台列表选站。仅支持按账号或分享链接进入的来源只出现在搜索页。直播间有权限要求、没有公开线路或访客接口不可用时，保留关注信息。各站开发及验证范围见[来源台账](../../governance/sources.csv)。

## 电视输入与背景

Android 17 及以上在用户发起局域网功能时申请本地网络访问。拒绝后可从应用权限设置开启，再返回重试。

电视侧栏的「链接播放」、多画面单格菜单和搜索页都可接收手机输入。手机与电视连接同一局域网后扫码，在手机网页提交，接收端核对后再打开或搜索。扫码页只在前台临时开放，可选择网卡。局域网传输使用 HTTP，请在可信网络操作，不要发送密码或登录资料。

「背景设置」支持本地图片、纯色和渐变、HTTPS 原图、图库、手机发图和静音循环视频。选好后先预览，点「应用」保存。背景图按长边 2048 像素以内的静帧存储。进入直播间或隐藏应用后释放背景视频。大图、横竖屏和低性能设备仍待测量。

## 桌面播放器

Windows 与 Linux 可以为新打开的单个直播间启用独立 mpv 窗口。多画面、联动副屏与视频壁纸使用嵌入式输出。在桌面直播间选择「在外部播放器中打开」可将兼容的媒体交给已安装的 mpv 或 VLC，外部进程自行控制播放。Linux 音频默认由播放内核探测，也可在桌面设置手选输出驱动。

Windows [安装脚本](windows/packaging/astra.iss) 使用独立安装标识和目录。已安装实例收到更新或卸载请求后先走正常退出流程。向导可选简体中文或英语。安装向导仅接受新目录、空目录或标识匹配且没有旧版 pure_live.exe 的 Astra 目录，同名桌面快捷方式原样保留。系统托盘使用独立的小尺寸图标，任务栏图标按窗口 DPI 选择。安装包名从客户端版本资源生成，开发版保留预览后缀。正式包遵循更新器的 `PureLive-版本-构建号-windows-x64-setup.exe` 约定。
