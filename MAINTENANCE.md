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

## 二、开放包容的贡献与 AI 辅助原则

- **人类开发者与任意 AI 辅助 PR 均同等欢迎**：无论你是手写代码，还是借助 **Google Neon、GPT 6.3 Astra、DeepSeek、Qwen、Gemini、Codex 或其他任何 AI 模型** 协助开发，我们都热烈欢迎你的贡献。
- **不设任何 AI 模型门槛**：项目**不要求**特定模型品牌、版本或推理档位。PR 能否合入**只看工程结果**：
  - 问题定位是否准确、改动是否聚焦最小范围；
  - 是否符合架构分层（[ARCHITECTURE.md](docs/architecture/ARCHITECTURE.md)）与设计支柱（[DESIGN_PILLARS.md](docs/architecture/DESIGN_PILLARS.md)）；
  - 是否包含必要的单测/回归测试，并通过 `bash scripts/gate.sh --all` 与 CI 门禁。
- **为弱上下文/中小模型提供专门护栏**：仓库内置了 [AI 维护指南](docs/guides/AI_MAINTENANCE_GUIDE.md)、[模块地图](docs/architecture/MODULE_MAP.md) 与每个包 25–45 行的一页 `README.md`，确保各类 AI 与新手开发者都能低门槛、零踩坑地参与维护。

## 三、隐私与安全红线

- 任何公开 Issue、PR、日志与截图中均**严禁**包含真实 Cookie、令牌、API Key、账号密码或个人敏感信息。
- 安全漏洞请遵循 [SECURITY.md](SECURITY.md) 通过 GitHub Security Advisories 私下报告。

---

### English Summary

- **All contribution types are open**: Feature requests (ideas welcome — no PR required upfront), bug reports, live platform fixes/new platforms, UI/UX & accessibility suggestions, and localization/translation improvements are all openly accepted.
- **Maintainers**: `wzgrx` (Owner), **Google Neon** (Architecture, UI/UX & Real-Device QA), and **GPT 6.3 Astra** (Core Engineering, Concurrent Audit & Final Gate).
- **No AI model gatekeeping**: Contributions written by humans or assisted by **any AI model (including Google Neon, GPT 6.3 Astra, DeepSeek, Qwen, Gemini, Codex, etc.)** are equally welcome. PRs are reviewed strictly on code quality, architectural adherence, tests, and passing `scripts/gate.sh` / CI checks.
- **Privacy & security**: Never post cookies, tokens, API keys, or credentials in issues or PRs. Report security vulnerabilities privately per [SECURITY.md](SECURITY.md).
