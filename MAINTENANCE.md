# 当前维护方针与公告（v6.0 起生效）

生效日期：2026-12-11

为保证项目长期可维护、稳定运行，自 **v6.0** 起执行以下维护与反馈规范，请提交任何 Issue 或 PR 前务必阅读。

## 一、Bug 反馈受理规则（仅限 6.0 最新版，缺版本或日志不予处理）

- **当前重心**：项目现阶段主要维护**稳定性与 Bug 修复**。
- **仅受理 6.0 最新版本**：只处理基于 **6.0 最新版本**（如 [v6.0.0+6000](https://github.com/wzgrx/PureLive/releases/tag/v6.0.0%2B6000) 及后续 6.0+ 最新版本）的 Bug 反馈。旧版本（5.x / 4.x / 3.x）的历史 Issue 已统一关闭；如问题在 6.0 最新版仍存在，请按表单重新提交。
- **必填版本号与日志**：提交 Bug 反馈**必须写明完整应用版本号，并附上完整运行日志**（导出路径：`设置 → 通用与网络 → 高级诊断 → 日志管理`，打开调试级别复现后导出）。**未填写版本号或未提供日志的反馈将不予处理，直接关闭。**

## 二、功能需求与 UI 相关改动说明

此前版本因个人化需求过多（不同用户需求各异且相互冲突），导致项目代码急剧膨胀、难以持续维护。因此：

- **更新节奏**：功能需求与 UI 相关改动，一般**一个月以上**才会视情况考虑评估或统一更新，日常不再受理零散功能许愿。
- **新功能请自行使用 AI 完整实现后提交可审查 PR**：

> 需要新功能，请自行完成 UI 设计和代码实现 后提交可审查的 PR，再由维护者后续审核。
>
> - **UI 设计与代码实现均须使用 Opus 5.5 high 或更高规格 AI 模型**，并声明实际使用的模型、版本、推理档位和用途。
> - **有界面变化须附设计说明、实现前后截图，以及受影响布局和状态的验证**；无界面变化请说明。
> - **提供完整代码、适当回归测试、完整门禁结果和实际平台验证材料**，并说明设置默认值、升级兼容及维护成本。
> - **不接受仅有想法、设计稿或半成品的功能开发请求**。模型声明本身不等于质量验收，提交 PR 不保证排期或合并。
> - **上述模型要求针对新功能 PR**。维护范围内的 bug 修复、稳定性修复和文档贡献，继续按贡献规范审查。

## 三、安全问题与隐私

安全漏洞请按 [SECURITY.md](SECURITY.md) 私下反馈；任何 Issue、日志与截图中均严禁包含 Cookie、令牌、账号密码或真实 IP。

---

### English Summary (Effective 2026-12-11)

- **Bug reports (v6.0+ latest only)**: Maintenance is currently focused on stability and bug fixes. Only bug reports reproduced on the **latest v6.0+ release** are accepted, and **both the exact app version and logs are strictly required** (reports missing version or logs will be closed without processing).
- **Feature requests & UI changes**: To prevent unbounded maintenance sprawl, feature/UI updates are reviewed on a 1+ month cadence at earliest. Idea-only requests, mockups, or partial work are not accepted. Contributors requesting new features must complete both UI design and full code implementation using **Opus 5.5 high or higher** (declaring model, version, reasoning effort, and usage), attach before/after UI screenshots and layout/state verification, full regression tests, full gate results, real-platform evidence, defaults, upgrade compatibility, and maintenance cost analysis, and submit a reviewable PR. Bug fixes, stability fixes, and documentation PRs follow standard [CONTRIBUTING.md](CONTRIBUTING.md) rules.
