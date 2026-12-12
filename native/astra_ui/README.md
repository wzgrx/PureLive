# PureLive Astra UI

独立 Flutter 包，通过 [purelive_astra_ui.dart](lib/purelive_astra_ui.dart) 导出组件。开发宿主示例见 [runtime/main.dart](../../design/studio/runtime/main.dart)，测试输入在 [test/boards.json](test/boards.json)。业务宿主提供数据、媒体视图、导航和权限处理。

## 快速验证

首次使用在本目录执行 `flutter pub get`。依赖已缓存时可加 `--offline`。回到仓库根目录，按画布键选择测试。支持一次传入多个键，自动合并涉及的测试文件。加 `--list` 只列出范围。

~~~sh
python -X utf8 design/studio/test_ui.py detail.qualityTight--narrow
~~~

这条命令运行所选画布和对应测试文件中的交互用例，跳过无关设备组合。只读已登记的测试索引，未注册的键会提示错误。局部验证不会覆盖交付稿的完整验证记录。

涉及公共布局、依赖升级、批量更新绑定或发布基线时，在本目录运行 `flutter analyze` 和 `flutter test --no-pub`。测试结果、界面观察、运行截图和正式客户端接入单独记录。[Studio 维护说明](../../design/STUDIO.md)中有场景导出与截图步骤。
