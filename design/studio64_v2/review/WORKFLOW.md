# Studio 6.4 逐图审核与批量交接

[打开本机任务队列](http://127.0.0.1:19640/native/queue.html)　[原尺寸对照](http://127.0.0.1:19640/?view=original#route.SettingsAccount--android)　[功能分区规定](../../blueprint64/ZONES.md)

## 版本依据

重构前使用 5.8.0+5152，Neon 使用 6.0.0+6000，Astra 取 6.3.0+16309，当前目标取 6.4。5.9 已合入 Neon，仅保留在历史附录。旧 Neon 采集缺提交号时，用 `python review/neon_sources.py <采集目录> <PN600 源码目录>` 核对生产源码、采集脚本、原始元数据和完全相同的 PNG。归档核对会单独注明，仍需逐图查看。存在明确提交冲突时拒绝导入。独立采集可以同时运行，写入索引必须走同一个 studio_writer 锁。

## 一张图，一个编号

以冻结的 10,139 个画布键为准。每个编号都保留独立的设备尺寸、状态、主题、操作路径和意见。相同画面保留各自编号。1,120 个标识按功能分组，各路由的不同尺寸尽量在同一包内，单包最多 48 项。初版清单为 B001 至 B249。序号和包名按首次导出的索引校验。更换目录或版本前先迁移索引，不重排旧记录。

## 一条主线，两路独立审核

1. 主线程用批次表分派互不重叠的编号。先按页面与共同源码归类。每批检查清楚哪些控件可独立移动，哪些属于固定输入、确认、返回和焦点区域。对照第四版蓝图、十三项原则以及 5.8.0、Neon 6.0 和 Astra 6.3 的同一操作。
2. 两路分别打开自己任务包的每一张原图。查看图标、层级、间距、换行、遮挡、动效和实际操作。发现共同根因就一次报告给主线程。新图逐张看，旧图不足转入取图队列，继续下一个编号。记录旧图的真实设备、模拟器、离线样例及不匹配原因。
3. 主线程集中修改共享 Flutter 页面。按受影响键采集原图、缩略图、点按后状态。一次 Flutter 最多合并 160 项，内部最多两个执行单元。一个工程只允许一次资源写入。未覆盖的交互路径先补脚本，未通过的保留日志和重试键。
4. 子线程回看所有变化的原图和操作，重点复查原有问题。相同哈希只复用前次已打开的同一画面。新旧任一图变化后，先前的对照退出有效计数。主线程只合并带编号、摘要和意见的交接单。
5. 一个操作路径至少记录真实命中的控件和结果画面。每个入口列明正常、取消、返回、重试和错误状态中适用的分支。要验证拖动后功能身份、锁定、恢复、受保护输入和弹窗前后焦点。缺少分支时补入同一模块的路径。操作图数量只证明已执行的步骤。
6. 每批完成后更新 Studio 和下一批清单。三项交集只表示看过原图、同状态四版核对、有操作记录。交互穷举、真机、待修问题、发布分别判断。发布保持暂停。

## 本地执行

在 design/studio64_v2 下使用 Python 3。$out 指向已交付 Studio 根目录。运行由主线程统一调度，审核者只写独立 JSONL。每次运行产生新的 UTC 时间目录，保留历史。无须调用 GitHub Actions。

~~~powershell
python -B -X utf8 review/flow.py "$out"
python -B -X utf8 review/flow.py "$out" --run --batch B112 B113
python -B -X utf8 review/flow.py "$out" --run --span 137 170 --handover
python -B -X utf8 review/flow.py "$out" --collect "$run"
python -B -X utf8 review/flow.py "$out" --notes "$reviewA" "$reviewB"
~~~

- 第一步生成 review-batches/批次.csv 和六个分工清单。visual 为原图，actions 为操作，capture58、capture60 和 capture63 为旧图，compare 为三份旧图齐备待判断。清单允许交集。
- 第二步可按 --routes 精确选择路由。默认跳过有有效同图操作的画布。修改了交互而首页无变化时使用 --force。直接执行 Flutter 的批处理会在不支持的页面上报缺路径，保留待办。
- 每轮输出目录 $run 内，.keys 是输入，.log 是日志，failures.json 记录未交接的批次，子目录中的 handoff.json 记录主图与动作图摘要。失败后读取 retry.keys，批量修正共因，重跑受影响项。即使后面的批次成功，失败记录仍保留。
- 默认收集只绑定与工作台原图相同的操作。主动重绘时用 --collect "$run" --replace-render 复查任务编号、原图、缩略图与动作，再替换工作台的图和操作。图变动时旧视觉签收失效，保留原记录，重新逐图复看。
- --span 包含首尾两批。--handover 将各站分批连续执行，active.json 显示当前任务，每批独立写入 .receipt.json，成功后再启动下一批，失败保留现场和重试键。纠正问题后用原命令继续，已绑定有效操作的画布默认跳过。每次仅一个主线程负责更新工作台。此模式只交接图和动作，逐图意见与同态对比仍按原始分辨率独立提交。
- 第四步只接收逐图审核记录。每行含 index、key、sha、note、paired，已做同页对照的再附 sha580、sha600 和 sha630。主线程核验唯一性、画布身份、四个摘要和附加视口。旧版本缺少同等功能时标为待对照。拒绝用同页其他状态填充。
- 核验命令为 python -B -m unittest discover -s review -p test_flow.py。对外拷贝前再核对原图、缩略图、区域索引和浏览器预览。

## 吞吐量如何判断

同一批八个入口共 148 张，分五次运行共 103.8 秒，记录 499 步。合并执行后为 52.5 秒，含新增的 148 条取消路径，共 647 步。两轮为同机不同时间运行，仅比较 Flutter 耗时。每批另外记录首次审核、修复复测、旧图补录和交接耗时，按最近三个有代表性的批次估算下一轮。

任务依赖和并发上限参考 [GitHub Jobs](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-jobs) 与 [矩阵并发控制](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/run-job-variations)。测试分片参考 [Dart test](https://github.com/dart-lang/test/blob/master/pkgs/test/README.md)，交互和平台差异参考 [Flutter 集成测试](https://docs.flutter.dev/testing/integration-tests) 与 [Alchemist](https://github.com/Betterment/alchemist)。未引入新的测试依赖。
