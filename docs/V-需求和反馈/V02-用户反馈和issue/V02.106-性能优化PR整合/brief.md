# V02.106 性能优化PR整合：任务书

## 背景和现状
PR330来自You236929/PureLive的feat/opt-danmu，精确head5ae66d91c5c28a5ba4b7024b838415614bb3d73f、base7b5e1e5426b5f00cfce59d3f6c24e54b3743daed，26个Dart叶。正常候选内部修复已另作e4995a3b检查点，需在保留该基线与现有功能的前提下完善性能贡献。
来源：https://github.com/wzgrx/PureLive/pull/330；维护者要求所有PR补充完善后统一合并发布。
静态审查发现待实际反例确认的四处接缝：unready图片独占队列时TTL不前进；持续可见低频帧被每次当stall而停钟；idle Timer覆盖祖先TickerMode；新消息按钮移出Listener后缺onTouched已读通知。作者测试/性能描述不能当本轮结果。

## 目标和验收
保增量轨道索引、有限图片缓存和可见聊天预算等合理优化；保持目前可见失焦继续动画、144报告/60实际交付、控件隐藏与点击、图片过期、礼物/撤回/保留消息和SC/session归属。实际红后最窄修正，不弱化旧断言。小窗省电30fps与既有空轨优先视觉策略保持，不把无证性能假设改变为默认行为。

## 3.x 基线
保原操作、标题空间、暂停/恢复/失焦及隐藏区分、聊天已读与回到底部、解码buffer offset/ownership和原去重语义；不把缓存或RepaintBoundary直接当实际GPU/原设备性能验收。

## 先读与范围
AGENTS.md、PROCESS第5/8/14节、ENGINEERING和相关UI规范；精确PRdiff与当前同路径、ManagedDanmaku/SC去重和录制桥。本任务可改PR的26叶和必要定向回归；不改本轮数据迁移/退出日志语义、SDK/Native驱动/签名/版本/更新JSON、原用户数据或设备。

## 阶段和测试
1. 固定head/base与26file，独立协议/chat和render review，区分确定问题/待证兼容边界。
2. 在当前分支保作者提交来源，实际收四反例、补窄修和必要offset/ownership正控，保现有省电和lane行为。测试不请求真实平台；新真实Timer至少1秒，旧20ms等待用有界状态/队列同步替代。
3. 全包相关与新完整14成员门禁，再正常客户端视口/按键/截图/多画面/可见失焦检查。原318设备性能及328偶发并不因这些通过自动关闭。

## 风险、环境与报告
Root集成；A拥有overlay/render/mini/player与3tests，C拥有包codec/filter/gift、chat三叶与3tests，SDK串行协调；未知冲突停下给Root。参考用户指定frontend-design/art-direction原则保持现UI，拒截图冒称新包或原机。中文报告精确源、真实红绿、默认行为、source/hash与未验边界。分支ai/V02.97-feedback-309-313；不推master、不强推，每次push前实际完整--all通过。
