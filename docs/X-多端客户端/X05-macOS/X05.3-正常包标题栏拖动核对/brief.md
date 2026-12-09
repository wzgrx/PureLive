# X05.3 正常包标题栏拖动核对：任务书

## 背景和现状
反馈328报告5.8.0在MacBook Pro M5上偶发不能拖动，缺macOS完整版本及有效录屏。锁定nativeapi已含旧late-event与mouseUp保护，不能重复旧修或认定设备原因。正常Mac成品首启/重开不验证真实拖动，独立debug遮挡probe也不能代替正常入口。
来源：https://github.com/wzgrx/PureLive/issues/328；维护者要求全部反馈与候选缺口统一处理。

## 目标和验收
检查对象必须为同producer run/head/checksum的正常lib/main.dart包，codesign、runner/AOT前后hash不变。精确LaunchServices返回PID/launchDate或真实Darwin birth token，不能按名字猜窗；逐事件绑定唯一目标窗口/CG和AX frame、焦点/遮挡/命中、可见输入点，有界运行。实际鼠标事件产生的frame位移才是拖动证据，不用位置或大小setter制造通过。

## 3.x 基线
不改变原Mac标题栏、快捷键、窗口菜单或Native拖动实现；本任务只增正常成品观察工具，原用户数据和旧客户端不动。

## 先读和范围
AGENTS.md、PROCESS第5/8/14节、ENGINEERING；当前MacTitleBar、AppWindowApi与nativeapi锁定源码；tools/release/verify_macos_startup.sh及.github/workflows/apple.yml。仅可以改正常Mac验证工具、其CI接线和本任务文档；不能改SDK/驱动/TCC/权限/用户设备/签名/版本/更新JSON，不能操作账号登录和系统安全提示。

## 阶段和测试
1. 原机报告和旧native保护分层，保无复现边界。
2. 最小baseline正反两次CGEvents工具、LaunchServices生命周期及结果/cleanup守卫；本地静态检查不冒Mac编译。原三转场矩阵未执行则明确未测。
3. 下一同源owned Mac CI实际编译/执行：passed须真实事件与位移；已分类权限/环境不足记blocked；工具编译、可操作后错误或观察失败仍失败。原3项producer/成品守卫不弱化；正常startup与drag结果分开。测试timer至少1秒，caller watchdog有界。

## 成品验证与风险
仅owned GitHub Mac环境，禁止当前本机/原机和远端重派。权限仅AX/CG preflight，不request、不改TCC。输出失败必须非零；部分观察和source/hash保留，不采窗口标题或全屏桌面。成功仅是该runner有限合成输入，不是人手、M5原机或长期偶发修复；328仍需实际触发证据。

## 提交和报告
沿ai/V02.97-feedback-309-313；每次推送前完整--all实际通过，不推master、不强推。状态开发中/done0直到合并。报告根因是否已知、源/产物/窗口归属、真实结果和未覆盖项，不因blocked伪造通过。
