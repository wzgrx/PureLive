<!-- 本项目由 wzgrx、Google Neon 与 GPT 6.3 Astra 联合维护，欢迎人类开发者及 DeepSeek / Qwen / Gemini / Codex 等任意 AI 辅助提交 PR！提交前请先阅读 CONTRIBUTING.md 与 docs/guides/AI_MAINTENANCE_GUIDE.md。 -->

## 1. 变更说明 / Summary

- **变更类型**：[ ] Bug 修复  [ ] 新功能  [ ] 平台适配  [ ] UI/UX 优化  [ ] 翻译/文档  [ ] 重构/工程
- **关联 Issue**（如有）：`Fixes #` / `Refs #`
- **改了什么、为什么**：

## 2. 影响范围 / Scope

- 涉及包或目录（如 `packages/live_core`、`apps/pure_live/lib/features/settings`、`docs/`）：
- 是否涉及设置默认值、存储结构或备份/WebDAV 兼容变化（无则写“无”）：

## 3. UI 变更前后对比（无界面变化可填“无”）/ UI Before & After

<!-- 有界面改动时，请附改动前后截图，并说明暗色/亮色/OLED 或 2x 大字号下的检查结果 -->

## 4. 门禁与测试结果 / Verification & Gate Output

- [ ] 已运行受影响包的单元测试（粘贴关键输出或通过数量）：
- [ ] 已运行 `bash scripts/gate.sh --all`（或静态改动已通过 `bash scripts/gate.sh --quick` 与 `python3 tools/ci/check_repo_hygiene.py`）
- [ ] 如为 Bug 修复，已补充对应回归测试

## 5. 简洁与规范自检 / Contributor Self-Check

- [ ] 遵守单职责原则（单 PR 仅解决一个聚焦问题），新建业务 Dart 文件 `<= 400` 行（`> 500` 行门禁拦截）；若修改 `> 800` 行存量文件且净增 `> 50` 行，已先拆出独立子模块
- [ ] 不破坏既有功能、界面布局密度、防误触二次确认及 TV 遥控器焦点流转（符合 [MAINTENANCE.md](../MAINTENANCE.md) 评审红线）
- [ ] 遵守包依赖方向（纯 Dart 包不引入 Flutter；`live_ui` 不依赖其他 `live_*`）
- [ ] 如有 UI 变更，遵守 [DESIGN_PILLARS.md](../docs/architecture/DESIGN_PILLARS.md)（无裸色/裸图标/裸字号、视频层无 3D 形变与模糊、全屏无亮色泄漏）
- [ ] 用户可见文字已同步更新 `zh.json` 与 `en.json`（按字母排序、4 空格缩进）
- [ ] 严守隐私与备份安全隔离：无真实 Cookie、令牌、API Key、签名文件或未脱敏 IP 泄漏，且未向 WebDAV/同步流越权暴露凭据或忽略用户勾选分类
- [ ] 未在非发布 PR 中擅自修改应用版本号、`assets/version.json` 或 `assets/releases.json`
