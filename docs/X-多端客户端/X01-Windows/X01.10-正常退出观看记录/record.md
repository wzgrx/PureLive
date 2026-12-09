# X01.10 记录

2026-12-04：由正常候选实际验收登记后续。DesktopShell退出仅保存几何和停止录制，观看recorder靠页面dispose才结束；Store的drained恢复链不代表原始写成功。

停在哪：内部缺口修复与复验尚未完成；S3和各阶段失败材料保留。

## 本轮进展

S3生成profile末快照quick_check=ok/schema4、原四关注行仍在、合计六关注、secrets=0。正常页面返回或自然结束的已知平台会话平衡；四个正常AltF4直接关闭会话缺停止。退出链仅关录制器，不等观看recorder原始写入；现有drained恢复链不能当写成功凭据。IG/Kwai被Live平台集合拒绝，拟仅扩本地观看记录的明确video-only校验。

## 2026-12-04 正常 S4 包复验与原生根因

S4 源码 e4995a3b83eabd94e874a073b8aed4f00f69f1b4 已通过完整 14 成员门禁，并实际构建独立正常 Windows 包。该正常包的抖音回放自动全屏未新增 SchedulerBinding 错误，封面与实际视频已出现；但正常 AltF4 后只有 start、缺 stop，随后本地 HLS 对照再次重现。原失败收据分别保留于独立验收输出的 normal-exit-failed-r1.json 与 hls-normal-exit-red-r1.json，不能把单元通过或进程消失当记录写入通过。

实际 cnativeapi DLL 与真实隐藏 HWND 对照显示：应用所用的全局监听未收到该窗口关闭事件，旧 raw WM_CLOSE 会直接销毁窗口；额外注册窗口监听虽会收到 required/nonCancelable 通知，仍无法用 request.cancel 阻止销毁。SDK 和 pub cache 未修改。

新增应用 runner 自有 NormalCloseBarrier：Dart shell 完成全部关闭处理器初始化后才握手启用；raw WM_CLOSE/SC_CLOSE 先保留当前 HWND，单次 generation/ticket 交给已有关闭决策。只有清理与持久化完成后的同一 token 批准能排队实际 DestroyWindow。取消/隐藏释放 pending；过期、重复、其他窗口和未就绪状态分开处理；Restart Manager 与卸载桥沿用原通道及策略。

原生 owned HWND 矩阵、无屏障/完整屏障真实 DLL 差分已实际执行（预期红 exit10，绿 exit0）；runner 两个修改对象以 VS18.12.1 C++17 Release /W4 /WX 实际编译通过。原生测试与对象编译不是正常客户端验收，尚需独立审查、Dart 桥接测试、更新源码的完整门禁及重新构建的正常客户端。

停在哪：正在整合正常关闭桥及 #329、PR #330；保持开发中，未正式发布。完整证据在独立研究输出 native-close-barrier-root-r1/，不将测试资料或客户端地址写入源码。

## 2026-12-04 独立正常关闭快照实际正证

为避免最终整批构建后才发现原生桥失效，创建以 e499 为基底、只覆盖明确审查的 13 个关闭相关源码/测试文件的私有快照 b023ce83713d11a54e73eea1d8cc4cbd3b8fe3bf（树 48836487411a47b54830a245f82e487650ec9f99）。使用独立临时 Git index；主任务 HEAD、PR330 合并 index 和其他并行源码均未改变。该快照没有新的完整14门禁，也未推送或发布，不能替代最终 #329/#331/#332 整批验收。

相关 94 项 Dart 测试与 5 个 owned 文件 fatal-info 检查实际通过，原生8文件已独立审查。随后真实 Windows main 包编译 163.7 秒、安装包编译 139.266 秒完成。使用独立生成资料，仅明确启用本地观看记录；两轮本地 HLS 都实际观察到视频帧变化，再经正常 AltF4 退出，两个 owned 进程实际结束。数据库保留两个不同会话，每个各 1 条 started 和 1 条 stopped，reason=exitRequested；schema4、quick_check=ok、原4关注逐行指纹保持不变，secrets=0。两轮日志没有 SchedulerBinding 错误。独立媒体的两个 PID 按 UID/出生标记/可执行文件 SHA/参数/cwd 核对后已精确停止，没有碰其他进程或设备。

成功销毁时 approve 方法故意不经已销毁 messenger 回应，两个 stderr 各出现一条 Flutter“Failed to respond to a message”终止阶段告警，未冒称日志洁净，也没有把这条诊断当作运行期内存测量。排队批准依然不等于窗口已关闭，失败路径仍能保留并回传原错误。

证据位于独立 native-close-normal-r1/normal/normal-close-round1.json、normal-close-round2.json；原 S3/S4 正常退出失败材料保留。下一步仍须最终整批源码、完整门禁和同源全部客户端，并在最终 Windows 包再次核验。
