# PureLive 6.4 · 产品视觉、动效材质与全端交互设计总纲（FEATURE_DESIGN_64）

> 本文档为 PureLive 6.4 空根重构（分支 `purelive-6.4`）的权威产品设计、视觉系统、动效物理、35 平台生态与 8 端交互规范。综合 [BLUEPRINT.md](BLUEPRINT.md)、[SURFACES.md](SURFACES.md)、[ZONES.md](ZONES.md)、[RESEARCH.md](RESEARCH.md)、[ACCEPTANCE.md](ACCEPTANCE.md)、8 大开源动效/质感库源码调研，以及 `wzgrx/PureLive` 全历史 `#1`–`#365`（258 条 Issue + 105 条 PR + 358 行 `governance/feedback.csv`）与主线 `origin/master`（`v6.1.1`，构建 `6102`，`413f5467c`，2026-12-30）两大核心新功能定稿。
>
> 与配套文档的边界：分层依赖与选型见 `ARCHITECTURE_64.md`；30,000+ 组合测试矩阵与防偷懒凭证协议见 `VERIFICATION_PROTOCOL_64.md`。

---

## 1. 设计图 = 真实渲染图（Single-Source UI Convergence Protocol）

### 1.1 历史漂移根因与 6.4 铁律

在 6.0–6.3 迭代中，只有直播间外壳（`room64/surface.dart`）真正做到了 Studio 预览与生产客户端 1:1 共用，其余浏览、设置、多画面、录制与翻译页长期存在三处分叉：Studio `studio64/*.dart` 独立预览件、`packages/presentation` 额外拼接的 `Scaffold`/`AppBar`/边距，以及不同入口各自硬编码的强调色（`#235BC6` / `#215BC5` / `#235FD0`）。结果导致 Studio 中验证通过的交互在真实安装包上再次出现按钮遮挡、安全区叠加或字体回退漂移。

**PureLive 6.4 单源收敛铁律**：

1. **`native/astra_ui` 是唯一的 UI 绘制源码（Single Source of Truth）**：所有生产页面、六区布局引擎、主题解析、动效原语、液态玻璃着色器与媒体图标全部位于 `native/astra_ui`。`native/astra_ui` 严禁依赖任何业务包（`packages/pl_*`）、网络、数据库或账号状态，只接受不可变视图数据模型（ViewModel）与纯回调（Callbacks）。
2. **数据与服务替换只发生在页面入口之前**：
   - `apps/client`（经 `packages/pl_app_core`）注入真实直播流纹理、实时弹幕流、真实偏好存储与系统窗口能力。
   - `design/studio64_v2` 注入确定性合成样本、冻结时钟与事件记录器，调用**同一棵 Flutter Widget 树**。
   - 严禁在 Widget 内部写 `if (isStudio)` 分支改写排版、隐藏错误态或替换字号。
3. **同一套共享外壳与二进制资产**：
   - 根壳强制统一挂载 `PureLiveAppShell64`（`native/astra_ui/lib/src/design64/app_shell_64.dart`），统一注入 `AstraTheme.build(...)`、`PureLiveTokens64`、`InteractionConfig64`、`FeedbackIslandHost64` 及跨明暗零灰帧 `themeAnimationDuration = Duration.zero`。
   - 字体、图标与着色器全端同源锁定：`NotoSansSC.ttf`、`StudioHangul`、`PureLiveMedia.ttf`（`AstraIcons`）、`native/astra_ui/shaders/liquid_glass_64.frag`。
4. **旧 `studio64/*.dart` 退场收敛策略**：
   - 所有新增功能（如 6.4+ 8 大 Feature Pack 覆盖的 `live_proxy`、`live_translate v2`、竖屏 Zone 4/5/6、35 平台生态、多端铬件、TV `#362` 状态机）必须直接设计为可复用的纯 UI 视图组件，禁止再造“仅供 Studio 展示、客户端重写一遍”的双轨假页。
   - 存量 `studio64/*.dart` 按模块逐步切换为调用生产共享页面（顺序：`LiveRoomSurface` / `PortraitRoom64` -> `LiveDiscussionPanel` -> `FollowingView` / `BrowsePanel` / `AstraSearchPanel` / `AstraHomeMenu` -> `RecordingCenter` / `Multiview` / `Settings` / `Television`）。
5. **机审对账门禁**：
   - `U / V / D / M / E / R` 闭环由 `design/studio64_v2/parity_scan.py` 自动扫描真实仓库生成 `parity_manifest.json`（当前基线：`10,139` 冻结基线 + `281` Layer-2 扩展 = `10,420` 画布 / `1,152` 身份 / `8` Feature Pack / `153/153` 变体阶段 SHA-256 互异）。
   - 任何新字符入库必过 `NotoSansSC.ttf` cmap 零缺字检查（`tofu_glyphs == 0`），所有方向/状态图标一律用 `Icons.*` 或 `AstraIcons.*`，禁止写入缺失字形的生僻 Unicode 符号（如 `U+21A9 ↩`、`U+2715 ✕`）。
   - 视觉回归必过 `diff_audit.py`（纯 stdlib PNG 解码 + BT.601 8x8 分块 SSIM `>= 0.995`），杜绝人工盲翻万张未变截图。

---

## 2. 12+1 视觉设计支柱 + 8 大动效与质感体系

### 2.1 十三项设计支柱与代码落点总表

| 编号 | 支柱 | 设计目标 | 6.4 代码落点（`native/astra_ui/lib/src/`） | 硬量化门禁 |
|---|---|---|---|---|
| 01 | `NF-Slot` | 区域优先，位置与权限分离，单项自由跨区 | `room64/plan.dart`, `layout64/{drop_geometry64,drag_session64}.dart` | 核心位 `play`/`full` 不可移除；240ms 长按不误触业务点击；拖动中业务事件为 0 |
| 02 | `NF-Density` | 三档密度（`gallery`/`balanced`/`hunter`）保锚点不缩热区 | `design64/tokens_64.dart`, `room_card.dart`, `browse.dart` | 触控热区 `>= 44dp`（主控 `48dp`，TV `56dp`）；切换密度列表首项锚点不跳 |
| 03 | `NF-ThumbArc` | 单手拇指弧线作为建议，不篡改阅读方向与锁定位 | `design64/interaction_64.dart`, `components/home_menu.dart` | 物理左/右与 LTR/RTL 逻辑起止分离；连续切手两次未锁项精确复原 |
| 04 | `NF-Sheet` | 按任务选载体，一次只呈现一个面板 | `room64/panel.dart`, `room64/sheet.dart`, `tokens/surface_scale.dart` | 短选择 `2–7` 项就近锚定防越界翻转；窄屏与桌面自适应抽屉/侧栏 |
| 05 | `NF-Motion` | 可中断物理节奏，统一动效总闸 | `design64/motion_64.dart`, `design64/motion_policy64.dart` | 短菜单 `145ms`（`crisp 95ms`），面板 `215ms`（`crisp 145ms`），`ink` `0ms` |
| 06 | `NF-SubTray` | 深层设置同壳切入，关闭只结束当前任务 | `room64/panel.dart`, `studio64/panels.dart` | 返回恢复父页滚动与焦点，不打断直播解码与音轨 |
| 07 | `NF-Spring` | 二阶阻尼速度继承 + 兄弟实时让位 | `design64/single_cursor_bar_64.dart`, `room64/lane.dart` | 仅 1 枚物理游标；取消/越界 100% 无损回滚；预览与提交共用 `DropGeometry64` |
| 08 | `NF-Morph` | 封面到首帧连续交接，横竖屏保草稿与焦点 | `design64/app_shell_64.dart`, `room64/surface.dart` | 严禁包裹视频 `Texture` 做全局树缩放 FLIP；切屏保留输入法组合与滚动位 |
| 09 | `NF-SystemSync` | 主题、字体、返回栈、IME 与遥控器深度对齐 | `themes/astra_theme.dart`, `studio64/ext_tv_issues.dart` | 跨明暗零灰帧瞬切；统一单层返回栈；IME 组合态绝不触发单键快捷键 |
| 10 | `NF-Feedback` | 顶部云反馈岛 + 4 态异步按钮 + 颜色外双重编码 | `design64/feedback_island_64.dart`, `design64/async_action64.dart` | 顶部避让 `padding.top + 58dp`；4s 可逆撤销（悬停/读屏延长）；非仅靠色相区分状态 |
| 11 | `NF-FrameBudget` | 音画与输入优先，玻璃/动效服从帧预算降级 | `design64/liquid_glass_surface64.dart`, `design64/number_flow64.dart` | 60Hz `p99 <= 16.67ms`；120Hz `p99 <= 8.33ms`；`overVideo` 强制零实时模糊 |
| 12 | `NF-EditorialCraft` | 90/8/2 光学中性层级 + 4 阶排版 + 等宽数字 | `design64/tokens_64.dart`, `room_card.dart`, `studio64/ext_craft_motion.dart` | 零 M3 灰紫泛白；WCAG AA `>= 4.5:1`（高对比 `>= 7.0:1`）；所有动态数字强制 `tnum` |
| 13 | `NF-ViewportSafe` | 全层共享同一安全矩形，杜绝叠加扣边与遮挡 | `room64/surface.dart`, `studio64/ext_multiclient_chrome.dart` | 320dp @ 1.35x、320x540 @ 2.0x、14 语 2.5x 膨胀、铰链/灵动岛全零溢出 |

---

### 2.2 光学中性色板与 90/8/2 色彩纪律（`tokens_64.dart`）

彻底消除 Material 3 默认的灰紫/淡蓝泛白（Surface Tint），严格执行 **90% 纯净中性画布与表面 / 8% 阶梯灰与发丝线深度 / 2% 克制品牌强调色**：

| 主题模式 | `canvas` 底色 | `surface` 卡片面 | `surfaceSecondary` | `surfaceElevated` | `ink` 主文 | `inkMuted` 次文 | `hairline` / `cardHairline` | 默认 `accent` |
|---|---|---|---|---|---|---|---|---|
| **Light 浅色** | `#F5F6F8` | `#FFFFFF` | `#EDF0F4` | `#E5E9F0` | `#0D1117` | `#5A6577` | `#DDE2EA` / `#E2E6EE` | `#1E56C5` |
| **Dark 深色** | `#0C0E13` | `#151922` | `#1C212D` | `#232938` | `#F2F4F8` | `#ABB5C6` | `#2B3242` / `#262D3B` | `#82B3FF` |
| **OLED 纯黑** | `#000000` | `#10131A` | `#171B24` | `#1E2430` | `#F4F6FA` | `#AEB8C9` | `#282E3D` / `#232938` | `#82B3FF` |
| **High Contrast** | 同上（极值化） | 同上 | 同上 | 同上 | `#000000` / `#F4F6FA` | `#1A202B` / `#E2E8F4` | `#687387` / `#75829C` | 自动调亮至 `>= 7.0:1` |

- **对比度强制守卫**：所有 `accent`、`onAccent`、`onAccentSoft` 与聊天作者名色必须经 `ensureContrast64(fg, bg, minRatio: highContrast ? 7.0 : 4.6)` 与 `contrastRatio64` 实时演算（标准态 `>= 4.5:1` AA，高对比 `>= 7.0:1` AAA）。
- **跨明暗无灰帧切换**：`PureLiveAppShell64` 在检测到明暗极性切换时将 `themeAnimationDuration` 设为 `Duration.zero`，并在 `PureLiveTokens64.lerp` 中对跨极性插值执行中点瞬切，彻底杜绝 Light <-> Dark 过渡出现脏灰中间帧。
- **OLED/Dark 1px 顶部镜面高光与描边**：
  - `borderWidth`：标准 `0.75px`、OLED `0.9px`、高对比 `1.5px`。
  - `topSpecularRim`：在 Dark（13% 柔白渐变）与 OLED（18% 柔白渐变）的非高对比、非纯色材质卡片顶部内缘叠加 `1px` 线性高光（`stops: [0.04, 0.22, 0.78, 0.96]`），取代无效的纯黑投影；Light 态采用双层校准光学阴影 `softShadows`（`#0D0D1117` 16px 环境影 + 贴边关键影）。
- **Apple G2 连续超椭圆曲率（`SurfaceScale64.squircle`）**：
  - 采用自研 `_SafeSquircleBorder extends ContinuousRectangleBorder`，在生成三次贝塞尔路径前强制执行 `rrect.scaleRadii()`，根治 Flutter 原生 `ContinuousRectangleBorder` 在短胶囊/紧凑卡片上圆角越过中点自交（tie-fighter 畸变）的引擎缺陷；曲率乘数 `_squircleFactor = 2.0`。
  - 统一圆角阶梯：控件/按钮 `12`、卡片/短菜单 `16`、面板/对话框 `22`、电视大面板 `24`、底部悬浮胶囊 `28`。仅真正贴合屏幕物理边缘的角收直，浮起面板四角均保持完整超椭圆。

---

### 2.3 真分层液态玻璃与 Impeller GLSL 着色器（`liquid_glass_64.frag` + `liquid_glass_surface64.dart`）

借鉴 `liquid-glass-react` 边缘折射位移与色散光学原理，以 100% 净室 GLSL + Flutter `ui.ImageFilter.shader` 落地并严格受限于性能与 6 端安全降级链：

1. **GLSL 数值与跨后端硬规范（`native/astra_ui/shaders/liquid_glass_64.frag`）**：
   - Uniform 接口：`uniform vec2 u_size; uniform float u_radius; uniform float u_strength; uniform float u_aberration; uniform sampler2D u_texture_input;`。
   - **单出口结构**：整份着色器仅在末尾执行一次 `frag_color = result;`（消除 Flutter 3.50 `impellerc` 对含 `sampler2D` 多早退的编译告警 `flutter/issues/190809`）。
   - **中心平直、仅边缘弯折**：通过 `roundedRectSDF` 与双 `smoothstep`（`edgeBand = max(minHalf * 0.44, 1.0)`）保证文字与图标区域零畸变，仅边缘弯月带发生折射（`u_strength` 钳位 `[0.0, 0.25]`，`u_radius` 钳位 `[0.0, minHalf]`）。
   - **预乘 Alpha 与半纹素安全采样**：R/G/B 色散偏移（`0.10 * aberration * refractUv`）与 4-tap 轻柔磨砂经 `clamp(coord, halfTexel, 1.0 - halfTexel)` 钳位并显式保持 `0 <= rgb <= a <= 1` 预乘不变量防黑边；GLES 坐标翻转仅执行一次（`#ifdef IMPELLER_TARGET_OPENGLES uv.y = 1.0 - uv.y; #endif`）。
   - **生命周期缓存**：`FragmentProgram` 全进程仅 `prewarm()` 异步加载一次，按 `(dpr, radiusPx, strength, aberration)` 缓存 `ui.ImageFilter.shader(shader, filterQuality: FilterQuality.medium)`，严禁每帧重建。
2. **四级确定性渲染阶梯（`LiquidGlassSurface64.resolveTier`）**：
   - **Tier 1 · `shader`（Impeller GLSL 折射）**：仅当 `isShaderFilterSupported && shaderReady && materiality == liquidGlass && !highContrast && !floatingPlayer && !movingWallpaper && !overVideo && !reducedMotion && tickerEnabled && routeResting && allowLiveBackdrop`。
   - **Tier 2 · `blur`（缓存 Gaussian Blur）**：Windows/Linux/Web/Skia/旧 Android 且允许实时背景采样时降级为缓存 `ui.ImageFilter.blur`。
   - **Tier 3 · `frostedStatic`（零模糊静态磨砂）**：**当 `overVideo || floatingPlayer` 时强制锁定此档，严禁在实时视频或悬浮小窗上方触发任何实时 `BackdropFilter` 模糊或着色器**；同样适用于 `frostedStatic`、`movingWallpaper`、`reducedMotion`、后台或转场中。通过双段光学底色渐变 + `_SpecularRimPainter`（双层 45° 斜向镜面高光 + 顶部 0.65px 内 sheen，零额外 `saveLayer`）维持通透玻璃质感。
   - **Tier 4 · `solid`（纯色高对比）**：`solidContrast`、`highContrast` 或 `!enabled` 时采用完全不透明表面与高对比描边。
   - **挂载白名单**：仅限底部悬浮导航胶囊、顶部云反馈岛、短选择菜单与直播间静态磨砂 HUD；严禁挂载到高频滚动列表卡片。

---

### 2.4 8 大动效与交互原语精确参数

基于 8 大开源库净室转化与 Astra 6.3 审计门禁，所有动效原语统一受控于 `MotionPolicy64`：

1. **统一动效总闸（`motion_policy64.dart`）**：任何弹簧、滚轮或变形动画启动前必须调用 `MotionPolicy64.shouldAnimate`；命中 `MotionProfile64.ink || reducedMotion || !tickerEnabled || !appActive` 时**直接瞬切至最新终值**，恢复前台绝不补播积压动画。
2. **二阶胡克弹簧与命名曲线（`motion_64.dart`）**：
   - `spatial`：`mass=1.0, stiffness=430, ratio=0.88`（单游标、抽屉、兄弟让位）。
   - `snappy`：`mass=1.0, stiffness=590, ratio=0.92`（开关、短选择菜单、轻快档）。
   - `effects`：`mass=1.0, stiffness=540, ratio=1.00`（临界阻尼有界透明/高度）。
   - `morph`：`mass=1.0, stiffness=395, ratio=0.90`（异步图标变形、面板分栏）。
   - 非弹簧渐隐直接复用 Flutter 原生 `Cubic`：`appleStandard (0.25,0.1,0.25,1.0)`、`emphasizedDecel (0.05,0.7,0.1,1.0)`、`scrimFade (0.2,0,0,1.0)`。
   - 关键帧验收（`ACCEPTANCE.md §03.6`）：所有核心过渡必须通过 `start (0%)` / `mid (45%)` / `settled (100%)` / `cancel (反向打断)` 四态审计（对应 Studio `craft64.motion_physics` 与 `MotionWorkbenchView`）。
3. **滚轮数字（`NumberParts64` + `NumberFlow64`）**：
   - 数字切分为 `pre` / RTL 位权编号 `integer`（`int:0, int:1...` 保证 `99 <-> 100` 原地进位）/ `decimal` / LTR `fraction` / 固定 `post`（`%`/`万`/`ms`/`Mbps` 绝不左右抖动）。
   - 强制注入 `FontFeature.tabularFigures()`；单 `AnimationController` + 单 `CustomPainter` 单次 `clipRect`（零逐列 `ShaderMask` 离屏开销）；默认 `300ms` 尾值必达节流（且动态切换 `throttle -> Duration.zero` 立即冲刷待发值）；单位跃迁（如 `9,988 -> 1.0万`）瞬切不乱滚；单一 `Semantics(label: fullText)`。
4. **单一物理游标（`SingleCursorTabBar64`）**：支持 `underline` 与 `capsule` 两种形态，严格仅存在 1 枚不透明物理游标，在连续快速点击中断时将当前 `_leftCtrl.velocity` / `_widthCtrl.velocity` 100% 传递给下一次 `SpringSimulation`。
5. **拖拽几何与兄弟让位（`DropGeometry64` + `DragSession64`）**：
   - 借鉴 `dnd-kit` 对拖拽起手时**未变换原始槽位矩形快照**求 `closestCenter`，防止兄弟预位移反向改变碰撞结果引发抽搐。
   - 完整兼容变宽画质胶囊（`StreamPill64`）、`5px` `safeGap`、`+` 溢出槽排除、`align==4` 三锚分组、`dest==null` 空栏语义，以及 Studio 缩放预览下的 **`0.55x` 坐标缩放不变换算**。
   - 保留 `240ms` 原地长按进入编辑，不叠加 8px 起拖门阻断静止长按；提交前经 `DragSession64` 复核会话代际 `revision` 与 `pins` 锁；严禁将未锁定项拖入或挤占已锁定 `pinned` 槽位索引。
6. **4 态异步防重入按钮（`AsyncActionButton64` / `CopyActionButton64`）**：`idle -> busy -> done/error -> idle` 全闭环，`>= 48dp` 触控热区，图标居中弹簧变身，支持 TV 焦点与自动触发顶部反馈岛。
7. **顶部云反馈岛与静态骨架（`FeedbackIslandHost64` + `InkSkeleton64`）**：顶部净空 `padding.top + 58dp`，不遮挡返回键、搜索栏与字幕；`InkSkeleton64` 采用零动画低噪等形占位（不产生无限 Ticker，不拖慢低配机）。
8. **触觉与按压反馈（`TactilePressable64` + `Haptics64`）**：按压仅缩放视觉层至 `0.95`（逻辑命中框恒定），零水波纹脏污；四级语义微触觉（`tick` / `confirm` / `settle` / `warn`）统一受系统与偏好总闸控制。

---

## 3. 14 大核心功能域完整交互蓝图（吸收 `#1`–`#365` 与主线双新功能）

### 域 01 · 首页、关注、热门、分区、搜索与 35 平台链接解析

- **对应历史 Issue/PR**：`#10` 平台角标、`#18/#29/#246` 分享链接解析、`#282/#333/#334/#335` 已关注标/快筛/卡片缩放、`#329` 排序优先级、`#350` 全局统计。
- **核心视觉与交互规范**：
  - **影院级房间卡片（`room_card.dart`）**：16:9 封面配 `36%` 底部三段光学渐变遮罩（`0x00 -> 0x24 -> 0x5C`）；微磨砂平台与人数胶囊带 `0.5px` 18% 白光描边；`#FF4D57` 直播红点配 `3px` 柔光晕；人气与时长强制 `tabularFigures()`；主播头像 `0.8px` 发丝环；默认关闭已播时长与跑马灯以保证主播名优先可读（`RESEARCH.md A04`）。
  - **紧凑两行关注顶栏（`following.dart`）**：`已开播 / 录播 / 未开播` 轨道沿安全视口中心严格对称（393dp 居中，320dp @ 1.35x 零溢出）；平台筛选与工具簇紧凑排布不挤占卡片首屏。
  - **智能抽屉呼出方向（`home_menu.dart` + `astra_presentation.dart`）**：关注页左上角汉堡固定从左侧呼出（`fromLeft: true`），热门/分区/录制右上角菜单默认右侧呼出（开启左手模式 `leftHandArc` 自动切左侧）；`320x540 @ 2.0x` 大字下顶部「设置」与「关闭」永久钉顶免滚动。
  - **分区网格与平台条（`browse.dart` + `platform_strip.dart`）**：`AreaTile` 保持精确 `8dp` 内边距与 `56x56dp` 图标几何；`AstraPlatformStrip` 严格按整项分页对齐，平台切换不跳动分页边界；加载态使用 `InkSkeleton64` 严禁实例化真房卡。
  - **统一搜索与链接直达（`search.dart`）**：单框兼容关键词搜索与 35 平台房间链接解析（显式粘贴确认、不把原始链接写入搜索历史、延迟粘贴不覆盖已编辑文字）。

### 域 02 · 直播间六区自由编排引擎（`RoomPlan` + `PortraitRoom64`）

- **对应历史 Issue/PR**：`#14/#202/#207/#365` 工具不遮挡与一级切房、`#108/#349` 单房增益记忆与 150% 超额增益、`#152/#265/#278` 编码与 Raw 标注、`#215` 直播回退、`#295/#316/#317` 镜像/双指缩放/截图。
- **宽屏桌面一级切房（#365）**。直播间顶栏固定顺序为 `RoomTitle -> Follow -> Record -> SwitchRoom -> More`。切换直播间直接可见，复用 `flip` 动作，手机竖屏保留原布局。
- **22 项注册动作与六区权限（`room64/plan.dart`）**：
  - Zone 1（主播与房间，上限 3）：`follow`、`listen`、`pip`、`cast`、`vpn`、`record`、`flip`、`stats`。
  - Zone 2（画面上沿，上限 14）与 Zone 3（画面下沿，上限 14）：全量双向互通，包含必选不可移除核心位 **`play` / `full`**，以及原生 **`vpn`（代理节点）**、**`cap`（字幕翻译）**、**`flip`（切换直播间，直接响应 `#365` 进入一级主控条）**、`listen`、`pip`、`cast`、`record`、`snap`、`reload`、`dan`、`tune`、`quality`、`line`。
  - Zone 4（聊天标签，上限 3）：`cap`、`dan`、`tune`、`recent`、`filter`、`stats`、`translation`；另开放 `scTicker`（默认开）、`filterBar`（默认关）配置开关。
  - Zone 5（消息区域）：模板级配置（头像、徽章、时间、换行、密度、`giftMerge` 连击合并默认开），事件严格按时间序流动。
  - Zone 6（本地输入，上限 3）：`recent`、`filter`、`style`、`phrases`、`translation`，支持发送键左右切换与本地提示常驻。
- **播放器核心交互细节**：
  - **音量与超额增益 HUD（`#349` + `#108`）**：支持 `0%–100%` 常规音量 + **`101%–150%` 超额增益**（超过 100% 自动亮起琥珀限幅保护提示，防破音），配备一键静音与分房间记忆（dB 偏移可一键归零）。
  - **画质与线路短菜单（`#14/#152/#265/#278`）**：画质按实测宽逐级降级（`原画 1080P60` -> `原画 60帧` -> 图标），绝不压盖相邻弹幕设置；菜单内明确标注编码（`HEVC`/`AV1`/`H264`）与 `Raw` 原流标识。
  - **手势与画面控制（`#215/#295/#316/#317`）**：视频内支持双指无级缩放、水平镜像翻转、本地截图保存与直播时移回退；缩放/拖动编辑期间与边缘亮度/音量手势互斥仲裁。

### 域 03 · 竖屏 Zone 4/5/6 旗舰讨论区与醒目留言（`discussion.dart` + `ext_portrait_discussion.dart`）

- **对应历史 Issue/PR**：`#16/#23/#207/#341` SC 历史与统计、`#158/#181/#244` 彩色弹幕与标记用户、`#232` 房间备注、`#320` 可折叠屏蔽、`#193/#211` 竖屏弹幕。
- **对应 Studio 画布**：`room.zone4_tabs`（`main`/`highlights`/`compact`）、`room.sc_ticker_rail`（`main`/`expanded`/`multicurrency`）、`room.discussion_filters`（`main`/`marked`/`blocks`）、`room.vpn_live_slot`（`main`/`tray`/`direct`）。
- **核心设计规范**：
  1. **5 栏单游标顶栏**：`弹幕列表 | 醒目留言 | 礼物连击 | 同传译文 | 本场统计` 默认左起，驱动 `SingleCursorTabBar64` + `NumberFlow64` 未读 SC 徽章；320dp 紧凑态自动切换 36dp 单行胶囊栏。
  2. **置顶 7 档多币种 SC 倒计时轨（`scTicker`）**：固定于标签栏正下方，完整覆盖 `¥30 蓝` 至 `¥2,000 红` 7 档色阶及全球多币种（`USD`/`JPY`/`KRW`/`TWD`/`EUR`）；每枚胶囊底部配 `2.5px` 细倒计时进度条（`expiresAt`），点按原地展开详情卡（复制/翻译/标记）不中断下方普通弹幕滚动。
  3. **可折叠筛选、标记用户、屏蔽抽屉与场记（`filterBar`）**：一键筛选胶囊（`全部 / 醒目留言 / 标记大哥 / 礼物 / 译文 / 彩色`）带 `NumberFlow64` 实时命中计数；标记用户（`#244` 房管/榜一/同传）配左侧彩色竖条与高亮身份徽章；屏蔽关键词与用户规则折叠收纳（`#320`），支持增删；顶部可置顶/收起房间场记备注（`#232`）。
  4. **防打断阅读锚点与回底胶囊（`jumpToLatest`）**：用户向上翻阅历史时锁死当前阅读位置绝不强制跳底（借鉴 Chatterino），在消息区底角按拇指弧线侧浮现磨砂胶囊 `回到最新 + N 条`（使用 `Icons.arrow_downward_rounded`），点按一键回底清零。

### 域 04 · 35 平台视觉基因、礼物分级、代码格式与多语 BiDi 排版（`ext_platform_ecosystem.dart`）

- **对应历史 Issue/PR**：`#28/#79/#146/#147/#156/#192/#274/#289`、`PR #272–#302`、`PR #331`。
- **对应 Studio 画布**：`platforms.badges_ranks`（`main`/`western`/`krjp`）、`platforms.gifts_combos`（`main`/`burst`/`unmerged`）、`platforms.rich_formats`（`main`/`bidi`/`overflow`）、`platforms.all35_matrix`（`main`/`overseas`/`domestic`）。
- **全量 35 直播源分类与路由矩阵**：
  - **18 个国内直连源**：哔哩哔哩（`bilibili`）、斗鱼（`douyu`）、虎牙（`huya`）、抖音（`douyin`）、快手（`kuaishou`）、小红书（`xiaohongshu`）、AcFun（`acfun`）、网易 CC（`cc`）、微博（`weibo`）、YY（`yy`）、百度直播（`baidulive`）、映客（`inke`）、京东直播（`jdlive`）、克拉克拉（`kilakila`）、酷狗直播（`kugoulive`）、LOOK 直播（`looklive`）、猫耳 FM（`missevan`）、六间房（`sixroom`）。
  - **16 个海外代理源**：Twitch（`twitch`）、YouTube（`youtube`）、Kick（`kick`）、SOOP（`soop`）、CHZZK（`chzzk`）、Niconico（`niconico`）、TikTok（`tiktok`）、BIGO LIVE（`bigo`）、17LIVE（`17live`）、FC2 Live（`fc2live`）、LiveMe（`liveme`）、PandaLive（`pandalive`）、Picarto（`picarto`）、SHOWROOM（`showroom`）、Steam 直播（`steambroadcast`）、TwitCasting（`twitcasting`）。
  - **1 个本地/自定义源**：IPTV（`iptv`）。
- **徽章、粉丝牌与等级规范**：
  - 国内大站保留高辨识度特征（B站总督/提督/舰长 + 20 档双色渐变粉牌 `#147`、斗鱼超皇/钻粉/贵宾 `#28/#79`、虎牙帝皇/渐变粉牌 `#146/#156`、抖音灯牌 `#192`、小红书红moji 与活动卡 `PR #301`）；欧美保留 Twitch `Mod/VIP/Founder/Sub` 及 Kick `Verified/OG`；韩日保留 SOOP `Manager/热血粉/星气球`、CHZZK `Naver/芝士`、YouTube `Member` 与 Niconico `Premium`。
  - 全局开放两项统一外观开关：**`PR #331` 全平台显示用户等级** 与 **`PR #302` 统一粉丝牌样式**（将各站五花八门的渐变牌一键收敛为 6.4 光学发丝超椭圆胶囊）。
  - **7TV / BTTV / FFZ 宽幅表情基线对齐（`#274/#289`）**：对 `1:1`、`2:1`、`2.5:1` 宽幅内联表情强制锁定行盒居中基线，严禁撑破行高或截断尾端。
- **三档礼物视觉与连击合并（`GiftTier` + `giftMerge`）**：
  - 统一抽象为 `regular`（常规低噪行）、`valuable`（柔色描边高亮）、`premium`（高对比尊享边框 + `NumberFlow64` 连击滚轮 `×1 -> ×66 -> ×520`）。
  - 覆盖 B站舰长/电池、斗鱼火箭、抖音嘉年华、Twitch Cheer Bits & Raid、YouTube 7 档 SC/Sticker、SOOP 星气球、CHZZK 芝士、TikTok 玫瑰宝箱、Niconico Nico-Ad；支持关闭合并以审计原始逐条送礼流。
- **富文本、代码指令、BiDi 与极端溢出防护**：
  - Bot 命令（`!sr`、`!uptime`、`/timeout`、`Room#88421`）与 Niconico 弹幕指令（`[ue/big/#FF4444]`）使用等宽圆角徽标；VOD/时移时间戳（`01:24:35`、`-00:30`）为可点击锚点胶囊；撤回消息（`ChatKind.deletion`）显示删除线占位与房管审计展开；历史重放带 `[历史回放]` 前缀。
  - **BiDi 双向隔离**：阿拉伯语/希伯来语等 RTL 消息块外层显式包裹 `Directionality(textDirection: TextDirection.rtl)` + Unicode BiDi 隔离边界，保证 LTR 用户名、时间戳与房间编号零倒序错乱。
  - **极端无空格溢出防护**：对超长连续字符（64+ 连续 `w`）、超长带参 URL 与密集 10+ 表情墙强制 `softWrap: true` 与 `Wrap` 流式换行，320dp 零 RenderFlex 溢出。

### 域 05 · 主线新功能 #1：`live_proxy` 内置 `sing-box` 环回代理与测速

- **对应 Studio 画布**：`proxy.hub`（`main`/`singbox`/`bridge`）、`proxy.nodes`（`main`/`probing`）、`proxy.room_sheet`（`main`/`overvideo`/`failover`）、`proxy.tv`（`main`/`nodes`/`routing`）、`room.vpn_live_slot`。
- **核心设计规范**：
  1. **三模式总控**：`内置 sing-box 环回 127.0.0.1`（默认首选，**明确展示「零 Android VpnService 冲突，可与 v2rayNG / Clash 共存」状态徽章**）、`Clash API 桥接`、`本地端口转发`。
  2. **智能分流规则**：默认 `16 海外平台走代理` + `18 国内平台与 IPTV 自动直连（0 代理开销）`，支持按站独立覆写。
  3. **三阶段直播测速流水线**：`1. 连通初筛 -> 2. 平台解锁探测（Twitch/YouTube/SOOP/CHZZK）-> 3. 流媒体吞吐评分`，每个节点展示协议（`VLESS-Reality` / `Hysteria2` / `TUIC v5` / `Trojan`）、`NumberFlow64` 延迟（`ms`）与吞吐（`Mbps`）。
  4. **直播间快切与断流秒切**：通过 `RoomPlan` 原生 `vpn` 槽位在视频内直达节点快切面板，支持 `overVideo: true` 静态磨砂 VPN 延迟 HUD 与一键「断流秒切最优节点」（`AsyncActionButton64`）。

### 域 06 · 主线新功能 #2：`live_translate v2` 四区实时字幕与端侧离线翻译

- **对应历史 Issue**：`#185/#186/#363`。
- **对应 Studio 画布**：`translation.zones4`（`main`/`flip`）、`translation.engines_v2`（`main`/`offline`）、`translation.hud_dual`（`main`/`flip`/`overvideo`）、`translation.multiview_cc`（`main`/`solo`）。
- **核心设计规范**：
  1. **四区独立显示与双语翻转**：`1. 竖屏·主播语音字幕`、`2. 竖屏·底部聊天与 SC`、`3. 横屏·顶部飞行弹幕`、`4. 横屏·底部语音字幕` 四区完全独立配置显示模式（`仅原文` / `仅译文` / `双语`）与**双语上下翻转（`译在上·原在下` <-> `原在上·译在下`）**，并同步驱动双方向缩略预览。
  2. **引擎与资源仲裁**。按下表展示能力、四层静音防幻觉、内存与温控仲裁提示及 WebDAV 七类密钥排除徽标。用 `NumberFlow64` 显示下载进度和推理耗时。
  3. **直播间双延迟 HUD 与安全避让**：右上角静态磨砂胶囊同屏展示等宽双延迟（`VPN 38ms | 翻译 165ms`）；竖屏字幕自动避让底部 `>= 152dp` 交互与输入法区域；草稿/稳定/定稿三态分明，TV 端隐藏抖动草稿只出定稿。
  4. **多画面实时翻译字幕（`#363`）**：支持「独听跟随字幕（仅出声格显示字幕）」与「全画面同步字幕」切换；混音未指定或全部静音时自动撤下字幕避免误导。

#### Cat 1–4 与固定预览

主线模型目录共 **26 份 manifest**，系统服务、云端预设和伴侣连接单独列出。已有字幕和聊天文本直接进入翻译，跳过语音检测与识别。

| 类别 | 选择与回退 |
| --- | --- |
| Cat 1 语音检测 | 内置 Silero VAD v6.3（MIT），按语音段唤醒识别器，保留起始音频。 |
| Cat 2 语种与识别 | TinyLID v10（3.7 MB，78 种语言）自动选路。TinyASR v10 的 11 包（每包 30–38 MB）为 `ja`、`ko`、`yue`、`en-es-it-pt`、`fr-de`、`en-ru-uk`、`th-lo`、`vi`、`ar`、`id-ms`、`hi-mr-ur`。 |
| Cat 2 识别与标点 | 中英流式 X-ASR 480ms，普通话回退 Paraformer。可选 SenseVoice Small、Dolphin Small CTC、Parakeet TDT 110M / 0.6B v3、Nemotron 0.6B EN、支持英语热词的 Peel Listen 1（44/68 MB），按需用 CT-Transformer 补标点。 |
| Cat 3 文本翻译 | Tencent Hy-MT3（Apache-2.0，102 种语言）提供 1.8B Q4_K_M 本机档和 7B / 30B-A3B 桌面档。Android 用 ML Kit 快速预览，iOS、iPadOS、macOS 支持 Apple Native。 |
| Cat 4 云端与伴侣接入 | BYOK Cloud 提供 9 个语音预设和 OpenCode Go（DeepSeek 1214）、OpenAI、DeepL 等文本服务。内置 Desktop Companion Host 可承接语音与翻译，桌面也可接本地 `llama-server` 或 Ollama。 |

**实时字幕与翻译设置**。可用宽度 `<760px` 时顶部固定可折叠预览，`>=760px` 时左侧固定 348px 预览，右侧设置独立滚动。切区、翻转双语、调整字号、颜色、底衬透明度、描边或发光时原位更新预览。

#### 全形态小窗、Overlay 与 PiP

- 应用内悬浮窗、Android 系统浮窗（Overlay）、系统画中画（PiP）和桌面小窗共用单行双语弹幕 `译 · 原`。队列最多 36 条，TTL 3s，默认每 350ms 放行一条，过期丢弃。
- 底部迷你语音字幕在宽度 `<240dp` 时收为单行译文。底部净空用 160ms 动画切换，默认 6dp，底栏显示时为按钮尺寸 + 14dp，桌面音量条展开时优先用 44dp。加载、重连和失败期间隐藏字幕。
- `enablePipDanmaku`、`enablePipCaptions`、`enablePipDanmakuTranslate` 分别控制弹幕、字幕、弹幕翻译。全局翻译开启后显示 `mini-translate-toggle` 胶囊，后两项任一开启即亮起 `#5B93F5`，点击同步关闭两项或从全关同步开启，保留弹幕总开关。
- 用 `Map<TranslationRoomBinding, Set<Object>>` 按房间登记持有者。进入小窗时按 owner 幂等申请，转入 Overlay/PiP 或回到大屏时先接管再释放旧 owner。退出或切房立即移除对应 owner，集合清空才释放该房间租约。

#### v6.1.1 真机 16 项修复的回归要求

- 切房时按 `roomKey` + `sourceText` 双重匹配译文。YouTube 短 ID 归一到规范房间键，重复提交从 11,206 降至 0。同语种 `skipped` 不重投，重连清除残留草稿，Hy-MT3 不回显上下文旧句。
- Companion 自签 HTTPS 指纹校验可完成握手，释放时避免并发回调。录制中心冷启动即监听 `TranslationHost` 显示生成字幕入口，导出 `.bilingual.srt` 时以录制起点归零 PTS（`00:00:00`）。云端测速完成立即刷新设置页。
- 同步回归 ML Kit 跨语种误判与乱码、小红书游客误提示、IPTV M3U 的 `Undefined` 占位组、六间房 `s` 前缀流名及播放器回收竞态。

### 域 07 · 多画面（Multiview）与画中画（PiP）

- **对应历史 Issue/PR**：`#21/#32/#43/#85/#87/#102/#106/#214/#223/#227/#255/#270/#313/#325/#340/#352/#363`。
- **交互规范**：支持 `2x2`、`1+3`、竖屏上下排（`#32`）；蓝框表达选中焦点、扬声器图标独立表达独听出声源（二者解耦）；右键/长按单格支持换台、单格录制、单格静音与单格音量；提供「每 15s/30s/60s 自动轮播」（`#352`）与**多屏连动（`#102/#214` 副屏多画面一键推送至主屏全屏）**；沉浸全屏下底栏自动收起；小窗 PiP（`#325`）贴边吸附且始终使用 `overVideo: true` 静态磨砂控制条。

### 域 08 · 直播回放与 VOD 播放器

- **对应历史 Issue/PR**：`#109/#148/#159/#161/#163/#208/#243/#311/#338/#360`。
- **交互规范**：支持多平台回放目录（关键词 + 跨月起止日期 + 已看进度条）；播放器提供 `0.5x–4.0x` 倍速与章节面板；手势拖动进度条显示缩略预览帧（与真实回读解耦）；**硬性实现 `Anchor-Locked` `±10s` 跳转守卫（`#360`）**，严格以当前媒体 PTS 为锚点计算目标位置，彻底根绝点按 `+10s` 倒退回 `00:00` 的 Bug。

### 域 09 · 录制中心与存储护栏

- **对应历史 Issue/PR**：`#19/#42/#239`。
- **交互规范**：录制任务与已保存文件共用同一套 `01–04` ZONES 框架（`sections_test.dart` 保障窄横屏下「异常」与「存储位置」免滚动可见）；移除录制快捷入口绝不停止后台录制；危险操作严格区分「停止录制」「删除任务」「清空文件」并附带二次确认；低磁盘空间（如 `< 5GB`）触发橙色护栏暂停新录制并保留 `.ts/.flv` 异常断流转封装 MP4 恢复队列（`#239`）。

### 域 10 · IPTV、EPG 节目单与 RTP 组播

- **对应历史 Issue/PR**：`#6/#48/#69/#72/#90/#104/#170`。
- **交互规范**：频道源列表与同步动作分离，支持多播放列表切换与 RTP 组播源标注；EPG 节目表正确处理跨午夜时段衔接，缺节目时明确提示不填假时刻；网络失败保留上次成功缓存列表与原位重试。

### 域 11 · 定时开播、插播仲裁与睡眠倒计时

- **对应历史 Issue/PR**：`#225/#293/#324/#351`。
- **交互规范**：支持定时预约打开直播间；当多位已关注主播同时开播触发自动插播时，按用户优先级队列进行仲裁并弹出非破坏性顶部云反馈岛（带「立即切换 / 稍后」操作，不粗暴打断正在观看的房间）；睡眠定时提供弹窗与实时 `NumberFlow64` 倒计时（`15/30/60 分钟` 或 `播完本场后关闭`）。

### 域 12 · 备份同步、WebDAV、局域网互传、多源更新与签名自检

- **对应历史 Issue/PR**：`#8/#51/#59/#70/#71/#132/#247/#277/#361/#362(4)`。
- **对应 Studio 画布**：`system.issue361_362_update`（`main`/`mirror`/`signature`/`replay`）。
- **交互规范**：
  - 备份导出支持本地压缩包、局域网扫码/六位码互传与定时 WebDAV；恢复前必先展示按项差异预览，默认「合并导入」而非直接覆盖，覆盖需第二步显式确认；**严格隔离 7 类敏感密钥（Cookies、代理订阅链接、AI API Key、WebDAV 密码等），绝不混入纯布局导出 JSON**。
  - **多镜像更新检测（`#362(4)`）**：主源 `raw.githubusercontent.com` 超过超时门槛（如 `10s`）自动降级切换 `GitHub Release API` -> `jsDelivr CDN` -> `国内镜像源` -> `内置代理通道`，全过程可重试可手选镜像。
  - **Android 签名兼容性预检（`#361`）**：更新前对比已装包 SHA-256 指纹与目标安装包指纹，并清晰区分原版包名与 `com.mystyle.purelive.astra` 隔离包并存规则，消除覆盖安装失败困惑。

### 域 13 · 弱网韧性、120Hz 高载帧预算与硬件连续性

- **对应历史 Issue/PR**：`#15/#110/#228/#249/#306/#307/#315/#318/#326/#343/#344/#345/#355/#356`。
- **对应 Studio 画布**：`system.resilience_matrix`（`main`/`agegate`/`audioonly`）、`system.perf_frame_budget`（`main`/`storm`/`unfocused`）、`system.hardware_schedule`（`main`/`storage`/`schedule`）。
- **交互规范**：
  - 弱网自动降码率 + CDN 线路倒计时切线 + 弹幕 WebSocket 指数退避重连（`#326`）；遇到平台风控/年龄校验/免登原画限流（`#228/#343`）给出「官网验证 / 降级标清 / 切换节点」非破坏性引导；极端网络一键降级 `128kbps AAC` 仅听省流模式（省流 94%，保留弹幕与字幕）。
  - **500 条/秒弹幕风暴自动保护（`#355/#356`）**：检测到高密度弹幕或自定义背景图叠加时，自动将玻璃降级为 `frostedStatic`、启用弹幕轨道去重防重合（`#355`）并暂停屏外动态表情，维持 `>= 60fps`（目标 120Hz）；自定义背景图采用图层缓存杜绝切页镂空（`#345/#356`）；蓝牙耳机断开自动暂停播放（`#110`），桌面同步系统媒体控制（SMTC/MPRIS）。

### 域 14 · 无障碍、色盲双编码、防社死隐私遮罩与 14 语膨胀防护

- **对应 Studio 画布**：`system.a11y_privacy_i18n`（`main`/`privacy`/`i18n_de`）。
- **交互规范**：
  - **色盲双编码**：所有直播态、VPN 健康度、SC 档位、错误与成功态均采用「形状 + 图标 + 明确文字」三元表达，绝不仅用红/绿区分。
  - **大字与读屏**：完整适配 `1.0x–2.0x` 线性及 Android 14+ 非线性字号缩放；读屏合并复合数字与状态卡片为语义整句，装饰图与拖动虚影从语义树排除。
  - **防社死 / 老板键隐私遮罩**：一键切换隐私模式，对代理订阅 URL、平台 Cookie、AI Key、观看历史与关注列表施加磨砂脱敏遮罩（`••••••`），安全用于录屏与投屏演示。
  - **14 语言 2.5x 长文本膨胀压测**：所有导航标签、按钮、设置项与提示栏均按德语/俄语 2.5x 字符长度设计（优先 `Expanded`/`Flexible` + `Wrap` + 可滚横条），禁止写死像素宽裁切文案。

---

## 4. 8 客户端专属形态与输入规范

PureLive 6.4 覆盖全部 8 类客户端形态，严禁以单一手机 Web 布局强塞所有终端。每一端在复用 `native/astra_ui` 核心画布的基础上，强制遵守以下端型专属规范：

| 客户端形态 | 典型视口与安全区 | 专属外观与铬件规范 | 专属输入与生命周期硬约束 | 代表性历史 Issue / Studio 画布 |
|---|---|---|---|---|
| **1. Android 手机** | `320x640`、`360x800`、`393x852`、`1.0x–2.0x` 缩放 | 底部悬浮液态玻璃胶囊（`overVideo` 进房即切静态）；竖屏六区 `PortraitRoom64`；2 行紧凑关注顶栏 | 240ms 长按进编辑；边缘手势与系统侧滑返回仲裁；亮度/音量左右边缘滑杆与锁定键互斥；44–48dp 最小触控热区 | `#14`, `#108`, `#349`, `#365`, `room.zone4_tabs`, `client.room_quick_switch` |
| **2. Android 平板 / 折叠屏** | `712x840` 折叠、`1024x768`、`1280x800` | 展开态强制尊重 **`24dp` 铰链折痕隔离带**（视频与聊天分居两侧绝不跨折痕排字）；半折悬停态自动切「上视频 / 下互动」；平板悬浮玻璃底栏保持 120Hz 零掉帧 | 聊天面板支持左右换侧与拖拽分隔线；兼容触控 + 外接键鼠；折叠/分屏尺寸跳变保留播放会话与输入草稿 | `#4`, `#9`, `#11`, `#325`, `client.fold_ios_safe` |
| **3. Android TV / Fire TV** | `1280x720`（Fire TV 强制 `1.25x` 大字）、`1920x1080`、四边各留 `5%` 过扫描安全区 | 深色影院左侧导航轨；TV 设置页在安全区内居中对齐（内容列最大宽 720px）与统一远场字阶（**标题 24 / 项 19 / 辅 15**）；`2px` 亮白焦点框 + 外晕光环（零 `Transform.scale` 破坏列表边界） | **两段式确定键焦点状态机（`TvTwoStepFocusModel`）**：导航态左右切栏绝不误改滑块/胶囊，按 OK 进入琥珀编辑锁态后左右调值，**单次 Back 经 `PopScope` + `goBack` 退出编辑态（绝不双退）**；设置列表焦点严格单调递增（`index ± 1`）；播放层走 `SurfaceView` 硬件直通 | `#357`, `#358`, `#362(1)-(4)`, `PR #339`, `tv.issue362_align`, `tv.issue362_dpad_guard`, `tv.issue362_caption_focus` |
| **4. iPhone (iOS)** | `393x852` / `852x393`、竖屏顶 `59dp` 灵动岛、横屏侧 `54dp` 灵动岛、底 `34dp` Home Indicator | 所有顶部提示、全屏控制栏与底栏避让灵动岛与底部指示条，同源安全区只扣一次；支持左手弧线预设与苹果超椭圆曲率 | 音量/亮度边缘手势适配；播放防息屏；系统侧滑返回中断预览无损回退；画中画往返主界面保持同一播放会话 | `#5`, `#24`, `#41`, `#42`, `client.fold_ios_safe` |
| **5. iPad (iPadOS)** | `834x1194`、`1024x768`、Split View / Stage Manager 任意窄窗 | 宽窗自动呈现主从双栏与右侧聊天列；缩窄至 Compact 时无缝退化为手机单栏与抽屉 | 浮动键盘弹出不遮挡底部发送按钮；支持触控板悬停态与外接键盘快捷键；多画面搜索不因 IME 焦点切换闪退 | `#4`, `#25`, `#325`, `client.fold_ios_safe` |
| **6. Windows** | `100%–200%` DPI、`1280x800` 及多显示器混合缩放 | 桌面左侧导航轨 + 多屏连动（副屏多画面 -> 主屏全屏）；系统托盘矢量图标在 **`16/24/48/80px`** 四档保持锐利（含在线/录制红点/静音三态） | **中文输入法组合态严禁拦截 `F`/`M`/`Space` 单键快捷键**；全屏无操作 `3s` 自动隐藏鼠标指针；双 GPU 兼容；`WM_CLOSE` 关闭确认与 `WM_ENDSESSION` 干净释放 FFI/子进程，确保 **`ExitCode=0` 与 0 残留进程** | `#47`, `#102`, `#134`, `#214`, `#238`, `#327`, `#347`, `#359`, `client.desktop_tray` |
| **7. macOS** | Retina `1280x800`+、左上角精确 **`78px` 交通灯安全净空** | `NSWindowStyleMaskFullSizeContentView` 一体化可拖曳标题栏 + 居中搜索胶囊 + 磨砂侧栏；快捷键 HUD（`⌘K` 搜索、`⌘R` 刷新、`⌘1–4` 导航） | 窗口被遮挡时不错误暂停音频/播放；支持 Retina 硬解温控降载；全屏退出后焦点精确回到触发按钮 | `#58`, `#296`, `#297`, `#328`, `#364`, `client.macos_window` |
| **8. Linux** | X11 / Wayland、分数缩放、`1280x800`+ | **Wayland CSD 单标题栏防重**（严禁同时出现系统 SSD 标题栏与 Flutter 自绘标题栏）；尊重系统字体回退链 | 窗口失焦时保持弹幕节奏平稳不掉帧；音频路由兼容 PipeWire / PulseAudio；视频硬解适配 VAAPI；集成 MPRIS 桌面媒体控制 | `#266`, `#283`, `#300`, `#315`, `client.desktop_tray` |

---

## 5. Studio 6.4 资产映射与后续演进规则

1. **双层可扩展画布体系**：
   - **Layer 1（冻结回归基线）**：`design/studio64_v2/assets/catalog.json`（`10,139` 画布 / `1,120` 身份，受 `inventory.sha256` 锁定），保障历史功能与跨版本对照永不回退。
   - **Layer 2（模块化 6.4+ Feature Packs）**：`design/studio64_v2/assets/catalog_extensions.json`（当前 8 个 Feature Pack / 32 个扩展身份 / 281 张多端变体画布，由 `batch.py --extensions-only` 秒级增量出图）。未来 6.5 / 7.0 新功能一律以新 Pack 增量注册，严禁破坏 Layer 1 锁。
2. **新页面准入四件套**：任何新 UI 页面进入 `purelive-6.4` 空根客户端前，必须同时满足：
   - 纯展示组件落入 `native/astra_ui`（零业务依赖、遵守 `check_deps.py`）；
   - 接入 `PureLiveTokens64` / `SurfaceScale64.squircle` / `MotionPolicy64` / `LiquidGlassSurface64(overVideo: ...)`；
   - 通过 6+ 视口矩阵（含 `320x640` 极窄、`393x852@1.25x` 大字、`1280x720@1.25x` TV）零溢出与 `NotoSansSC.ttf` 零缺字验证；
   - 在 `VERIFICATION_PROTOCOL_64.md` 对应的 `T0–T5` 任务单中提交机审凭证（严禁以单测或 Studio 预览冒充实机 `T4/T5` 通过）。
