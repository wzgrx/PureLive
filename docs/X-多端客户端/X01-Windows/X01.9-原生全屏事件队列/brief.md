# X01.9 原生全屏事件队列：任务书

## 背景
普通Windows候选的TV回放自动全屏使SchedulerBinding.handleDrawFrame解引用空帧时间戳；同页手动全屏未新增异常。
来源为维护者统一修复再发布要求及本轮正常客户端验收。接V02.104；328见https://github.com/wzgrx/PureLive/issues/328。

## 目标和验收
Windows所有原生全屏请求FIFO并跨真实事件轮；旧窗口退休、错误传播、快速进退和重入保留；非Windows时序不改。
没有完成的实际场景保持未验证；日志、数据、界面和包来源分别核对。

## 现状
AppWindowApi.setFullScreen同步FFI可在LivePlayPage的post-frame回调中执行；外部真实旧API反例记录postFrameCallbacks和microtaskSawNative=true。

## 3.x 基线
保持已有关闭确认、最小化/隐藏、全屏快捷键、原数据和设置键语义；新日志是默认关闭的附加能力，不能阻断原播放或污染旧数据。

## 先读
AGENTS.md、docs/PROCESS.md第5/8/14节、docs/specs/ENGINEERING.md、本任务README，以及范围中源码和既有回归。涉及界面时再读docs/specs/UI.md。

## 范围
可改：apps/pure_live/lib/app/desktop/app_window_api.dart及其desktop专项测试。
不能改：用户真实数据、旧Claude工作区、D盘既有客户端、物理设备、驱动/安全/隐私设置、签名、SDK或发布更新JSON；不把video-only伪注册为Live。

## 方案和阶段
1. 保留正常包和针对性失败反例，确认源码边界。
2. 最小共享实现与独立审查，运行专项红绿及必要既有回归。
3. 新完整14成员门禁和新冻结源成品验证后再合并发布；done在合并前保持0。

## 测试
修复前必须有实际失败，编译/工具失败不计业务反例；网络研究与确定性离线测试分开。测试定时推进至少1秒；不放宽原断言，不吞写入或原生错误。

## 成品验证
仅独立生成profile及自有测试环境；验证同源正常入口、包字节与原始数据保留。Windows全屏观察真实窗口和无新增帧异常；正常关闭核开始/停止成对及错误恢复。Mac拖动未真实复现时不称修好328。

## 风险和注意
同步原生调用可能重入；退出写入有owner与错误链；共享数据库存在其他进程。只处理本次拥有的操作，保原始失败材料和外部未确认边界。

## 环境、提交与报告
复用当前ai/V02.97-feedback-309-313；每次推送前实际完整--all通过，不推master、不强推。SDK仅执行者独占，完整门禁时不并行构建。中文报告根因、改动、原始红/最终绿、成品结果和未覆盖项。
