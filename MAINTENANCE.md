# 维护方针 / Maintenance Policy

纯粹直播（PureLive）致力于保持开放、务实、可持续的开源社区协作模式。提交 Issue 或 Pull Request 前，请先了解以下方针。

## 项目维护者

- **项目负责人**：`wzgrx`
- **AI 核心维护者**：**Google Neon**（架构设计、跨端交互体验与真机实测验收）、**GPT 6.3 Astra**（底层核心实现、并发代码审计与收口终审）

## 一、全面开放的需求与反馈受理

我们**全面欢迎并开放**以下所有类型的社区参与：

1. **功能需求（Feature Request）**：欢迎分享真实使用场景、交互痛点与功能构想——**不需要先写好代码或自备 PR**，清晰描述场景即可发起讨论。
2. **Bug 反馈与稳定性问题**：欢迎反馈任何版本（推荐最新稳定/测试版）上的闪退、播放、弹幕、录制、多端适配或数据迁移问题；日志与截图能大幅加速定位，但即使一时难以导出也欢迎先提交核心复现步骤。
3. **直播平台支持与适配修复**：欢迎反馈现有平台接口失效、清晰度/弹幕异常，也欢迎提出新直播平台支持请求或贡献适配器。
4. **UI / UX 与无障碍优化**：欢迎针对手机、平板、桌面端、Android TV 及大字号/焦点导航提出界面布局与交互改进建议。
5. **多语言国际化与实时翻译**：欢迎修正 15 种界面语言的翻译问题，或反馈字幕与实时翻译体验。

## 二、实事求是的严格评审与证据门禁机制（绝不盲目迎合、绝不盲猜改码）

“全面开放受理”代表任何想法与反馈都可以自由提出（已关闭空白 Issue，统一走结构化表单）；**“严格工程裁决”则代表我们绝不无脑迎合不切实际的要求、绝不照单全收功能堆砌、绝不在证据不足时靠猜测盲改代码，也绝不为迁就单一诉求而破坏既有功能稳定性、UI 布局密度与跨端操作逻辑。** 完整执行细则、标签流转与标准回复模板详见 [Issue 与 PR 评审执行手册](docs/guides/ISSUE_PR_TRIAGE_PLAYBOOK.md)。

所有 Issue 与 Pull Request 均先经源码与状态机反向取证，再按客观事实进入以下五类明确结论之一，并附具体技术依据公开回复：

1. **`ACCEPTED`（确认采纳 / 准予合入）**：Bug 根因经源码或日志唯一确凿锁定，或新特性具备高频真实收益，且不破坏现有布局、焦点链、性能预算与数据隔离。
2. **`SCOPED_ACCEPT`（收敛边界采纳）**：核心痛点成立，但原方案存在界面拥挤、误触风险或过度设计——仅采纳并实现最克制、安全的最小闭环（例如放入二级菜单并加二次确认），明确拒绝会污染全局界面的冗余入口。
3. **`NEEDS_INFO`（证据不足待补证 · 标签 `需要补充信息`）**：
   - **先取证后定性，无法唯一定位时实话实说、严禁盲猜改码**：收到 Bug 反馈后，维护者必先根据界面提示原文、重连次数与端型反查代码状态机。若仅凭简要文字描述仍存在多条可能分支（例如特定系统兼容容器网络栈、路由器 IPv6/DNS 黑洞、应用接口代理与播放器内核代理分流、平台风控或账号态差异），**必须实话实说告知当前无法仅凭描述锁定单一代码 Bug**，**严禁靠猜测做“撞大运式”盲改（防止误伤原本正常的蜂窝网络、其他客户端或既有状态机）**。
   - **标准四件套补证要求**：维护者会在回复中公开已排查到的代码线索与待排除分支，并请反馈者补充：① **完整脱敏运行日志**（`设置 -> 通用与网络 -> 高级诊断 -> 日志管理`，将等级调至 `调试 (Debug)` 复现一次后导出/复制，重点核查 `[HTTP Error]`、`playback-timing`、`playback-failure`、`playback-engine-failure`；应用已内置 `redactSecrets` 自动脱敏 Cookie/Token）；② **精确逐步操作流程与复现样本**（具体页面、平台名称、公开房间号、热门/分区等其他页是否正常）；③ **现场截图或简短录屏**（列表状态角标、重连计数与最终报错画面）；④ **网络与代理环境对照**（Wi-Fi 与蜂窝对比、应用内代理/订阅及系统级 VPN/软路由/IPv6 状态）。挂 `需要补充信息` 标签跟进，超 14 天未补齐关键证据可先行归档关闭，补充后随时重开。
4. **`DEFERRED`（暂缓观察）**：受制于上游引擎/系统底层能力尚未就绪或缺乏真机持续验证条件，在客观前置条件成熟前不作排期与空头承诺。
5. **`DECLINED` / `REQUEST_CHANGES`（客观拒绝关闭 / 退回修改）**：凡触碰以下任一**工程与体验红线**的提议或 PR，维护者将实事求是地说明技术原因并直接拒绝或要求拆分重写：
   - **硬件解码与系统沙箱硬边界**：如突破同屏 4 画面硬件视频解码上限（5+ 画面视频墙）、要求突破操作系统录屏/窗口安全限制，或要求适配上游 Flutter 引擎及 6 套 C++/Rust/Go FFI 原生核心（`libmpv`、`sing-box`、`llama.cpp`、`tinyasr`、`sherpa_onnx`、`ffmpeg_kit`）严重断代且无测试硬件的系统平台。
   - **直播平台风控与封禁风险**：如多路高频并发轮询开播状态、自动连续重试拉流换台等极易触发各直播平台风控限流或 IP 封禁的机制。
   - **破坏既有 UI 布局、信息架构与防误触设计**：如打破 `4 组 × 12 项` 设置架构、违反 [DESIGN_PILLARS.md](docs/architecture/DESIGN_PILLARS.md)、在浏览页/窄屏底栏/视频浮层堆砌常驻按钮导致文字挤压遮挡、高危批量操作缺少二次确认，或破坏 Android TV 遥控器焦点流转。
   - **违反安全隔离与巨石文件红线（针对 PR）**：任何越权导出/回写 Cookie、账号口令、代理订阅或密钥的逻辑；单 PR 捆绑多项无关改动；新建业务 Dart 文件突破 `<= 400` 行目标（`> 500` 行门禁硬拦截），或在 `> 800` 行存量文件上继续堆砌 `> 50` 行而不拆分子模块；以及存在竞态缺陷或未通过离线单测与 `bash scripts/gate.sh --all` 的提交。

## 三、开放包容的贡献与 AI 辅助原则

- **人类开发者与任意 AI 辅助 PR 均同等欢迎**：无论你是手写代码，还是借助 **Google Neon、GPT 6.3 Astra、DeepSeek、Qwen、Gemini、Codex 或其他任何 AI 模型** 协助开发，我们都热烈欢迎你的贡献。
- **不设任何 AI 模型门槛，但严守“理解代码 + 零低质堆砌（No Unvetted AI Slop）”门禁**：项目**不要求**特定模型品牌、版本或推理档位，但提交者**必须逐行审阅并完全理解所提交代码的上下文、异步生命周期与边界效应**，如实披露实际完成的测试范围。除纯 Bug 修复、单平台接口修复、文档与多语言润色外，**新增功能、界面结构改造或存储/同步协议调整必须先在 Issue 取得 `ACCEPTED` / `SCOPED_ACCEPT` 共识后再提 PR**。PR 能否合入**只看工程结果**（由 `tools/ci/check_pr_governance.py` 与全量 CI 自动校验）：
  - 问题定位是否准确、改动是否聚焦单一职责且遵守文件体量红线；
  - 是否符合架构分层（[ARCHITECTURE.md](docs/architecture/ARCHITECTURE.md)）与设计支柱（[DESIGN_PILLARS.md](docs/architecture/DESIGN_PILLARS.md)）；
  - 是否包含确定性离线单测/回归测试，并通过 `bash scripts/gate.sh --all` 与 CI 门禁。
- **为弱上下文/中小模型提供专门护栏**：仓库内置了 [AI 维护指南](docs/guides/AI_MAINTENANCE_GUIDE.md)、[模块地图](docs/architecture/MODULE_MAP.md) 与每个包 25–45 行的一页 `README.md`，确保各类 AI 与新手开发者都能低门槛、零踩坑地参与维护。

## 四、隐私与安全红线

- 任何公开 Issue、PR、日志与截图中均**严禁**包含真实 Cookie、令牌、API Key、账号密码或个人敏感信息。
- 安全漏洞请遵循 [SECURITY.md](SECURITY.md) 通过 GitHub Security Advisories 私下报告。

---

### English Summary

- **Open intake, strict fact-based & evidence-gated triage**: Anyone may submit feature ideas, bug reports, platform fixes, UI/UX feedback, localization improvements, or PRs. However, maintainers **never blindly appease feature creep, never make speculative blind bugfixes without sufficient diagnostic evidence, and never merge changes that degrade existing UI density, interaction logic, hardware limits, API rate-limit safety, or data isolation**. Every issue and PR undergoes codebase forensics first and receives an objective decision: `ACCEPTED`, `SCOPED_ACCEPT`, `NEEDS_INFO` (label `需要补充信息`, honestly requesting redacted `Debug` logs, step-by-step reproduction, screenshots/video, and network/proxy matrix when description alone cannot isolate a single root cause), `DEFERRED`, or `DECLINED` / `REQUEST_CHANGES`.
- **Maintainers**: `wzgrx` (Owner), **Google Neon** (Architecture, UI/UX & Real-Device QA), and **GPT 6.3 Astra** (Core Engineering, Concurrent Audit & Final Gate).
- **No AI model gatekeeping, strict engineering bar**: Contributions written by humans or assisted by **any AI model (including Google Neon, GPT 6.3 Astra, DeepSeek, Qwen, Gemini, Codex, etc.)** are equally welcome and judged strictly on single-responsibility scope, file-size limits (`<= 400` lines target / `<= 500` strict gate; extract sub-modules before growing `> 800`-line files by `> 50` lines), architectural & UI pillar adherence, secret isolation, deterministic offline tests, and passing `scripts/gate.sh --all` / CI checks.
- **Privacy & security**: Never post cookies, tokens, API keys, or credentials in issues or PRs. Report security vulnerabilities privately per [SECURITY.md](SECURITY.md).
