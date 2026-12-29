# PureLive 6.4 · 架构、视觉与验证蓝图索引 (`design/blueprint64/`)

> 本目录是干净孤儿分支 **`purelive-6.4`** 的唯一权威蓝图中心，统合**总体架构宪法**、**单源产品视觉与动效设计**、**32,000+ 组合测试与反偷懒验证协议**、**M0–M8 执行总剧本**以及可执行的 **`test_plan/` 门禁引擎**。历史基线（`5.8.0+5152`、`origin/master v6.1.1-beta.1`、`origin/astra-6.3-max`、`feat/purelive-6.4-craft`）仅作客观复盘参考，绝不抵扣新分支实证。

## 1. 核心总纲（6.4 空根重构必读）

| 文档 | 定位与职责 |
| --- | --- |
| [**MASTER_BLUEPRINT_64.md**](MASTER_BLUEPRINT_64.md) | **执行总蓝图（推荐入口）**：全文档导航、16 节点零环 DAG 速览、M0–M8 分步实施剧本（32,000 票据）、弱模型 5 步日常速查卡与诚实风险台账 |
| [**ARCHITECTURE_64.md**](ARCHITECTURE_64.md) | **总体架构总纲**：三代代码库实测复盘、22 个开源项目/21 个包实时调研与三选一选型、16 节点零环依赖 DAG、FFI/退出与子进程防孤儿协议、AGPL-3.0/HY-MT/渠道合规、最新工具链锁表与 8 客户端宿主规范 |
| [**FEATURE_DESIGN_64.md**](FEATURE_DESIGN_64.md) | **产品视觉与交互设计总纲**：Single-Source UI 收敛铁律、12+1 支柱、90/8/2 色板与 Impeller GLSL 液态玻璃、8 大动效原语、14 大核心功能域（35 直播源生态、`live_proxy`、`live_translate v2`、竖屏 Zone 4/5/6）与 8 端交互规范 |
| [**VERIFICATION_PROTOCOL_64.md**](VERIFICATION_PROTOCOL_64.md) | **严格验证宪法（`pl64-verify-v2`）**：双信任域（`DEV_LOCAL` / `CERTIFIED_CI`）与外部 `POLICY_LOCK`、12 维 32,000+ 组合矩阵、T0–T5 六层无 Mock 金字塔、19 项指标词典、8 条反作弊铁律与 3 轮止损升级模板 |

## 2. 专题交互与验收细则

- [**ZONES.md**](ZONES.md)：功能分区、自由拖放换位、锁定守卫（`pins`/`frozen`/`cardFreeze`）与新页面强制起点。
- [**SURFACES.md**](SURFACES.md)：按任务选载体（浮层/面板/短菜单/弹窗）、圆角阶梯、触控热区与 13 项检查清单。
- [**BLUEPRINT.md**](BLUEPRINT.md)：六区直播间、48 工作区跨端映射、同源渲染与批量巡检细则。
- [**ACCEPTANCE.md**](ACCEPTANCE.md)：`U / V / D / M / E / R` 集合闭环契约、视觉基线审批与双轮独立认证阻断条件。
- [**RESEARCH.md**](RESEARCH.md)：历史实测依据、十三支柱来源、可编辑边界与关键取舍。
- 结构化数据表：[workspaces.csv](workspaces.csv) · [actions.csv](actions.csv) · [room-cases.csv](room-cases.csv)。

## 3. 可执行 32,000 票据验证与依赖门禁引擎（[`test_plan/`](test_plan/)）

| 文件 | 用途与实测基线 |
| --- | --- |
| [`test_plan/matrix_spec.json`](test_plan/matrix_spec.json) | 12 维正交测试规格、域约束、`T0..T5`、`M0..M8` 与 62 个 `#4..#365` 历史回归锚点 |
| [`test_plan/generate_matrix.py`](test_plan/generate_matrix.py) | 确定性生成 **`32,000`** 唯一原子票据（`7,096 / 7,096` 合法二元组 = **`100.0%`** 覆盖率）并支持 `--next --milestone M(k)` 单票派发 |
| [`test_plan/matrix_summary.json`](test_plan/matrix_summary.json) | 已提交的 32,000 票据精确分布与 6 级样票（`M0:225 · M1:604 · M2:1,164 · M3:841 · M4:1,011 · M5:5,885 · M6:3,968 · M7:10,540 · M8:7,762`；`T0:225 · T1:2,967 · T2:5,956 · T3:4,692 · T4:9,965 · T5:8,195`；SHA-256 `f04819f3a048...`） |
| [`test_plan/verify_receipts.py`](test_plan/verify_receipts.py) | 8 条反作弊铁律机审器（Schema、`git_sha`、SHA-256、T4/T5 零 Mock、阈值、人类独占豁免、`--check-milestone` 硬锁） |
| [`test_plan/check_deps.py`](test_plan/check_deps.py) | `#190` 零环依赖 DAG 守卫 + `native/astra_ui` 单源隔离 + 新文件 `<= 800` 行阻断 |
| [`test_plan/test_verification_engine.py`](test_plan/test_verification_engine.py) | 门禁引擎自身标准库回归套件（`7/7 OK`） |

```powershell
# 常用门禁快检（全程使用 python -B -X utf8，零 __pycache__）
python -B -X utf8 design/blueprint64/test_plan/generate_matrix.py --summary-only
python -B -X utf8 design/blueprint64/test_plan/check_deps.py
python -B -X utf8 -m unittest -v design/blueprint64/test_plan/test_verification_engine.py
```

## 维护纪律

1. 任何新增页面或模块先在蓝图与 `deps_policy` 登记边界、失败样本与端侧验收路径；单源 UI 必须落入 `native/astra_ui`，禁止另起双轨实现。
2. 需求存在但实机或运行证据缺失时永久保留缺口并标注 `[未实测]`，严禁通过删断言、降阈值、手改清单或覆写金图绕过门禁。
