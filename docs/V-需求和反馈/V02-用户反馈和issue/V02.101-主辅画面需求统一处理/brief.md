# V02.101 任务书

先读AGENTS.md、docs/PROCESS.md、ENGINEERING/UI规范及既有multiview controller/session/geometry/Wall/page/TVCanvas/memento。Root委托自主设计，不再向用户重复问决定。

目标：完成README五锚主辅投影与样式、资源停车/恢复、全局/逐格弹幕、兼容序列化，旧普通布局默认不变。A独占独立model/projection/controller/parking/serialize/AppPage/参数UI；C独占geometry/Wall/mask/TVCanvas与相应tests；先直接对齐字段，不能交叉覆写。Root维护翻译、登记与发布。

修原TV index→stable ID与zoom可见性要收真实业务改前失败，样式/换主验证engine.open/quality/volume的次数不凭空增加。覆盖用户pause在停车前后变化、session更换/删除、后台/前台、source切换与迟到回调；圆形mask、背景/弹幕/状态/命中须一致且操作可达。

自动测试只生成数据不访问平台，不碰原安装、账号或物理手机。专项、完整14、正常包与原设备分别留证；不推master，不提前改更新JSON/标签/公开发布。旧21项R6完整门禁只有TV数值弹窗1失败，Root已专属修复，不能把R6改称通过；新增325后最终全量要重跑。
