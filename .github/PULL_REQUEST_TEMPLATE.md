<!-- 本项目由 wzgrx、Google Neon 与 GPT 6.3 Astra 联合维护，同等欢迎人类开发者及 Google Neon / GPT 6.3 Astra / DeepSeek / Qwen / Gemini / Codex 等任意 AI 辅助提交 PR！
提交前请先阅读 CONTRIBUTING.md、docs/guides/AI_MAINTENANCE_GUIDE.md 与 docs/guides/ISSUE_PR_TRIAGE_PLAYBOOK.md。
注意：除纯 Bug 修复、单平台接口修复、文档与多语言润色外，新增功能、界面结构变更或存储/同步协议改造请务必先在 Issue 取得 ACCEPTED / SCOPED_ACCEPT 共识后再提 PR。 -->

## 1. 变更摘要与关联议题 / Summary & Linked Issue

- **变更类型（必选一项）**：
  - [ ] Bug 修复（Bugfix，须含离线回归单测）
  - [ ] 已获批功能实现（Approved Feature，须关联 `ACCEPTED` / `SCOPED_ACCEPT` Issue）
  - [ ] 直播平台适配器修复 / 更新（Platform Adapter）
  - [ ] UI / UX / 无障碍与焦点优化（须附前后截图）
  - [ ] 多语言本地化 / 文档更新（i18n / Docs）
  - [ ] 聚焦重构 / CI 工具链优化（Focused Refactor / Tooling）
- **关联 Issue / 讨论**（仅限 `< 200` 行总变更且 `< 80` 行生产 Dart 改动的文案/小工具可填 `Trivial`；中大型重构/性能优化必须关联 Issue）：`Fixes #` / `Refs #`
- **根因分析与方案简述（改了什么、为什么这样改、排除了什么副作用）**：

## 2. 影响范围与数据兼容 / Scope & Compatibility

- **涉及包或目录**（如 `packages/live_core`、`apps/pure_live/lib/features/favorite`）：
- **设置项、数据库表结构或 WebDAV/局域网备份兼容性影响**（无则填“无”）：
- **文件体量核对**（新建 `.dart` 文件最大行数，及所改存量或改后 `> 800` 行文件的净增减行数）：

## 3. 代码理解与 AI 协作声明 / Code Ownership & AI Assistance

- **开发方式**：[ ] 纯手工编写  [ ] AI 辅助编写（工具/模型名称：________）
- [ ] **代码理解承诺**：我已逐行审阅并完全理解本次提交的全部代码逻辑、异步生命周期与边界效应，已剔除无关改动与冗余样板代码（No unvetted AI slop）。

## 4. UI 变更前后对比与多形态检查（无界面改动填“无”）/ UI Matrix & Screenshots

<!-- 凡涉及界面改动，必须提供改动前后截图或录屏，并说明以下受影响维度的实测结果：
1. 360dp 窄屏 + 2.0x 大字号是否零溢出（0 RenderFlex overflow）；
2. 浅色 / 深色 / OLED 纯黑 / 全屏与多画面强制深色（Forced-Dark）是否零泛白；
3. 若涉及 TV 或桌面端，遥控器 D-Pad 焦点可达性 / 键盘快捷键是否正常。 -->
- **Before / After 截图或录屏**：

## 5. 离线测试与全量门禁实证 / Verification & Gate Output

- [ ] 已补充或更新确定性离线单元/组件回归测试（严禁访问真实直播服务器，无固定脆弱真实时钟 sleep）
- [ ] 已在本地运行受影响包测试与门禁（请在下方粘贴实跑命令与通过数量）：
  ```text
  # 粘贴 dart test / flutter test / bash scripts/gate.sh --all / check_pr_governance.py 关键通过输出
  ```
- **真机 / 桌面端实际运行验证情况**（如已实测请写明设备/系统；未实测特定端请如实注明，切勿虚报）：

## 6. 八项工程硬红线自检 / Mandatory Redline Self-Check

- [ ] **单职责与反巨石红线**：单 PR 仅聚焦解决一个独立问题；新建业务 Dart 文件 `<= 400` 行（`> 500` 行 CI 硬拦截）；存量或修改后 `> 800` 行的业务文件若净增 `> 50` 行，已先拆出独立职责子文件
- [ ] **不破坏既有体验与预览诚实性**：未在浏览页/窄屏工具栏/视频浮层堆砌常驻按钮，未打破 `4 组 × 12 项` 设置架构；覆盖/恢复/清理类操作绝不静默清空预览中提示“保持不变”的分类；渲染/性能重构已附真实基准与边界回收证明
- [ ] **并发与生命周期安全**：异步流订阅首帧就绪前无盲目状态翻转，`dispose()` 已完整取消所有 `Timer` / `StreamSubscription` / 擦除回调，数据库多表写入置于同一事务中
- [ ] **架构分层与 UI 令牌纪律**：纯 Dart 包（`packages/live_*`，除 `live_ui`/`live_player`）零 Flutter 导入；无跨 feature 内部私有文件导入；无裸 `Color(0x...)`/`Colors.*`/`Icons.*`/`fontSize`/`FontWeight.bold`；视频表面零 `BackdropFilter` 与零 3D 形变
- [ ] **多语言同步**：新增或修改的用户可见文案已同步更新 `zh.json` 与 `en.json`（键名按字母排序、4 空格缩进）
- [ ] **凭据零信任与隐私隔离**：无任何真实 Cookie、Token、API Key、签名文件或私网凭据入库；备份/WebDAV/局域网同步绝不因远端元数据自动导出本机 `SecretStore` 凭据，且严格遵守用户勾选分类
- [ ] **发布清单冻结**：未在非发版 PR 中修改 `apps/pure_live/pubspec.yaml` 版本号、`assets/version.json` 或 `assets/releases.json`
