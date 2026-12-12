# PureLive Astra 客户端

此目录是开发入口。Android 开发包标识为 `com.mystyle.purelive.astra`，使用独立资料库，不覆盖旧版。没有配置生产签名或自动更新。

## 本地启动

使用 Flutter 3.50.3 与 Dart 3.14.3，从仓库根目录进入应用目录。工作区锁文件在根目录。Android 使用 Java 21、Android SDK 37.2、NDK 30.0.16248370、Gradle 9.9.4 和 AGP 9.5.3。

~~~sh
cd apps/client
flutter pub get --enforce-lockfile
flutter run -d <设备标识>
~~~

Linux 需要 GTK 3、epoxy、mpv 开发包和标准 Flutter 桌面构建工具。x86-64 开发机可先从仓库根目录执行 `source toolchain/linux-mpv.sh`，将已校验的 mpv 0.42.0 引入当前 shell，重新配置 CMake 后随开发包复制 libmpv。独立启动仍需系统音频服务。打包发行前另行核对第三方库和许可证。

## 当前可走通的路径

- 热门页打开哔哩哔哩、斗鱼或虎牙房间，切换线路、关注和返回。可从搜索栏输入房间号、分享链接或媒体直链。
- 使用菜单选择本地视频或 IPTV 播放列表。旧库与备份只做显式导入，确认后合并缺失的关注、历史和部分设置。资料导出可选择仅关注、普通 JSON 或 gzip。
- 三站可查看访客弹幕，发言仅本地可见。播放器保留本地弹幕、全屏、锁定、音量、镜像和画面适配。Android 由 Media3 的首帧事件驱动，桌面由 mpv、有效视频平面与时钟共同确认。真实解码能力依赖设备、线路和编码。
- [功能范围和缺口](../../governance/README.md)按实际进展更新。开发版包含尚在接入的入口。

## 快速验证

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

打开关注页菜单中的多画面，电视端从侧栏进入。先点格子，再从关注、历史、热门或网络电视选台。也可以在选台栏输入直播分享链接并回车。长按或右键点格子可换台、调音量、切线路。M 静音，F 全屏，Esc 退出全屏。自动换台按当前来源轮播，可以分别选择格子和时间间隔。

## 录制中心

在直播间按录制按钮，或在多画面长按、右键打开指定格的菜单。开播自动录制在应用运行期间每两分钟检查一次，关闭后保留任务。停止当次录制和取消定时检查是两个独立操作。文件页提供本地播放、导出和另存 MP4。录制目录在应用私有资料下，卸载前请导出。可在录制设置中选择同时保存弹幕、文件容量上限和完成后转封装。

目前支持常见 HTTP 直流和无加密的 TS、fMP4 HLS。尚未覆盖字节范围分段、多音轨组、加密流和系统回收进程后的连续录制。桌面转封装依赖本机 FFmpeg，Android 使用 Media3。中断时尽量保留已写入的原片，文件是否能播放取决于容器完整性。

## 房间与备份

长按关注或热门卡片，或者点击直播间标题栏右侧的关联按钮。可查看本机观看次数、写备注、调整标签、从链接或关注和历史列表选择关联直播间。点击已关联的主播可换房。清除观看历史会一并删除本机观看次数。

在设置的备份入口可预览 JSON、gzip 或旧 SQLite 副本。默认合并，冲突时保留本机资料。只有明确选择并再次确认替换关注时才替换平台关注。导出内容包含用户自行填写的文字和观看信息，请妥善保管。账号凭据、订阅地址、壁纸和媒体文件不随资料包导出。
