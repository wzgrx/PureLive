# 参与贡献 / Contributing to PureLive

欢迎参与纯粹直播（PureLive）的共建！本项目由 `wzgrx`、**Google Neon** 与 **GPT 6.3 Astra** 联合维护；无论是提建议、报 Bug、修平台接口、改界面、补翻译，还是借助 DeepSeek / Qwen / Gemini / Codex 等任意 AI 协助提交代码，这里都为你准备了清晰的路径。

先浏览 [维护方针](MAINTENANCE.md)、[Issue 与 PR 评审执行手册](docs/guides/ISSUE_PR_TRIAGE_PLAYBOOK.md) 与 [文档总索引](docs/README.md)。

## 1. 提交 Issue 选对模板

| 你想反馈或提议的内容 | 推荐入口 |
|---|---|
| 闪退、播放异常、弹幕/录制/备份故障 | [Bug 反馈](.github/ISSUE_TEMPLATE/1-bug.yml) |
| 新功能构想、体验增强建议 | [功能需求](.github/ISSUE_TEMPLATE/2-feature.yml) |
| 平台打不开、接口变更、请求新增平台 | [直播平台支持/修复](.github/ISSUE_TEMPLATE/3-platform.yml) |
| 界面布局、交互体验、主题与无障碍优化 | [UI/UX 优化建议](.github/ISSUE_TEMPLATE/4-ui-ux.yml) |
| 界面多语言纠错、实时翻译/字幕反馈 | [多语言与翻译反馈](.github/ISSUE_TEMPLATE/5-translation.yml) |
| 安全漏洞（账号/Cookie/更新通道等） | [私下安全报告](SECURITY.md)（勿公开提交） |

> 提示：提交 Bug 或平台问题时，尽量提供**应用版本号**、**逐步复现流程（含平台与公开房间号）**、**截图/录屏**，以及复现后导出的**脱敏运行日志**（`设置 → 通用与网络 → 高级诊断 → 日志管理`，建议先切到 `调试 (Debug)` 等级再复现导出）。若仅凭简要描述无法唯一锁定代码根因，维护者会实话实说标记为 `NEEDS_INFO`（`需要补充信息`）并引导补充上述四项证据，绝不靠猜测盲改代码。贴出前请确认不含 Cookie、令牌与 API Key。

## 2. 提交 Pull Request 流程

1. **一页速读定位代码**：
   - 先查 [模块地图](docs/architecture/MODULE_MAP.md) 找到目标包；
   - 改动前必读目标包的 `README.md`（例如 `packages/live_core/README.md`）；
   - 使用 AI（含 DeepSeek 等）协助开发时，直接让 AI 遵循 [AI 维护指南](docs/guides/AI_MAINTENANCE_GUIDE.md) 中的 4 套标准菜谱与红黑榜。
2. **保持改动精简聚焦（严禁巨石堆砌）**：
   - 单个 PR 只解决**一个**清晰问题或一个独立功能点，切勿在同一 PR 中捆绑多项无关改动；
   - 新建业务 Dart 文件目标控制在 `<= 400` 行以内（`> 500` 行将被 `check_pr_governance.py` / `check_repo_hygiene.py --strict-size` 硬拦截）；修改已超过 `800` 行的存量文件且净增 `> 50` 行时，**CI 将直接拦截，必须先拆出独立子组件或逻辑文件**，严禁继续往大文件堆码；
   - **非微小特性先立 Issue 定边界（Issue-First）**：凡新增功能、重大界面结构调整或改动存储/备份/同步协议，**必须先开 Issue 取得 `ACCEPTED` / `SCOPED_ACCEPT` 设计确认后再写 PR**；借助 AI 辅助开发时，提交者必须完全理解所交代码并清除冗余样板（No AI slop）；
   - 遵守 [架构文档](docs/architecture/ARCHITECTURE.md) 依赖方向与 [设计支柱](docs/architecture/DESIGN_PILLARS.md)（8 项 UI 规则）。
3. **本地开发与测试**：
   - 环境配置详见 [本地开发指南](docs/guides/DEVELOPMENT.md)（统一工具链见 `toolchain.env`）；
   - 先跑受影响包的单测，推送前跑 PR 治理校验与全量门禁：
     ```bash
     python3 tools/ci/check_pr_governance.py --base origin/master
     bash scripts/gate.sh --all
     ```
4. **多语言与规范**：
   - 用户可见界面文字请同步更新 `apps/pure_live/assets/translations/zh.json` 与 `en.json`（按键名排序、4 空格缩进）；
   - 代码注释与提交信息请使用简洁英文；
   - 自动化测试严禁访问真实直播平台，统一使用 `live_net/testing.dart` 与脱敏 `fixtures/`；
   - 请勿在功能/修复 PR 中修改版本号、`assets/version.json` 或 `assets/releases.json`。
5. **发起 PR**：
   - 按 [PR 模板](.github/PULL_REQUEST_TEMPLATE.md) 填写改动说明、影响范围与门禁结果；
   - 有 UI 变化时请附前后对比截图（有条件时补充 2x 大字号或暗色/亮色检查）。

## 3. 评审标准与实事求是的分流结论

我们**不限制开发方式或 AI 模型**，但**绝不照单全收会破坏既有体验、稳定性或安全边界的需求与 PR，也绝不在证据不足时盲猜改码**。所有 Issue 与 PR 统一按 [维护方针](MAINTENANCE.md) 给出明确结论（`ACCEPTED` / `SCOPED_ACCEPT` / `NEEDS_INFO` / `DEFERRED` / `DECLINED` / `REQUEST_CHANGES`）：
- **聚焦与克制**：根因或需求边界清晰，无无关改动，不向浏览页、窄屏工具栏或视频浮层堆砌破坏布局密度的冗余开关；
- **硬性红线零妥协**：遵守 4 画面硬解上限、`4 组 × 12 项` 设置架构、破坏性操作二次确认、TV 遥控器焦点可达性、直播平台风控安全边界以及文件体量上限；
- **数据安全与门禁全绿**：严守 Cookie / 账号口令 / API Key / 代理订阅隔离，无破坏旧版数据/备份兼容性，包含确定性离线单测且 `bash scripts/gate.sh --all` 与 CI 全部通过。
