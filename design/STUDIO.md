# PureLive Studio 6.4

先读 [功能分区与自定义规则](blueprint64/ZONES.md)。关注、热门和分区从“区域布局”进入，先选区域再调控件。每个区域只接收与自身任务兼容的操作。

当前唯一规范入口为 [PureLive Studio 6.4 独立工作台](studio64_v2/README.md)（`design/studio64_v2/`）。工作台完全自包含 20 个业务模块、1,120 个界面标识、10,139 张画布与 10,139 条逐图审阅档案；首次运行 `python -B -X utf8 prepare.py` 与 `flutter build web --release --no-web-resources-cdn` 构建网页后，可直接通过 `Start.cmd` 或 `python -B -X utf8 serve.py` 在 `http://127.0.0.1:19640/` 启动。

- [交互研究与十三支柱](blueprint64/RESEARCH.md)
- [跨端实施方案](blueprint64/BLUEPRINT.md)
- [逐页验收条件](blueprint64/ACCEPTANCE.md)
- [浮层呈现规范](blueprint64/SURFACES.md)
- [工作台目录与画布清单](studio64_v2/assets/catalog.json)
- [共享竖屏直播间](../native/astra_ui/lib/src/room64/surface.dart)
- [全量场景共享框架](../native/astra_ui/lib/src/studio64/framework.dart)
