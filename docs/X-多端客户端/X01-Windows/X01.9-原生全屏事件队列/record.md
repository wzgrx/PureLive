# X01.9 记录

2026-12-04：由正常候选实际验收登记后续。AppWindowApi.setFullScreen同步FFI可在LivePlayPage的post-frame回调中执行；外部真实旧API反例记录postFrameCallbacks和microtaskSawNative=true。

停在哪：内部缺口修复与复验尚未完成；S3和各阶段失败材料保留。

## 本轮进展

旧S3正常TV回放自动全屏计数由6增到8；同页面手动全屏无增量。专项外部r1未请求帧，仅是fixture错误，保留且不算业务红；r2显式scheduleFrame后记录native=[postFrameCallbacks]、microtaskSawNative=true并按预期失败。生产源码现进入修复，新的专项结果与正常成品仍待核对。
