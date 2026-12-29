# PureLive Astra UI

独立 Flutter 包，通过 [purelive_astra_ui.dart](lib/purelive_astra_ui.dart) 导出组件。交互工作台在 [PureLive Studio 6.4](../../design/studio64_v2/lib/main.dart)，测试输入在 [test/boards.json](test/boards.json)。业务宿主提供数据、媒体视图、导航和权限处理。

## 快速验证

首次使用在本目录执行 `flutter pub get`。依赖已缓存时可加 `--offline`。在本目录运行定向或全量测试：

~~~sh
flutter analyze --no-pub lib
flutter test --no-pub test/theater_test.dart
~~~

涉及公共布局、依赖升级、批量更新绑定或发布基线时，在本目录运行 `flutter analyze --no-pub lib` 和 `flutter test --no-pub`。测试结果、界面观察、运行截图和正式客户端接入单独记录。[Studio 维护说明](../../design/STUDIO.md)中有工作台与批量渲染步骤。
