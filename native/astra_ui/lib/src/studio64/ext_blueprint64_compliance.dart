import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../design64/number_flow64.dart';
import '../design64/single_cursor_bar_64.dart';
import '../design64/tokens_64.dart';
import '../tokens/surface_scale.dart';
import 'framework.dart' show SurfaceSpec64;

const bpTabular64 = <ui.FontFeature>[ui.FontFeature.tabularFigures()];

enum BpTone64 { accent, success, warning, danger }

Color bpToneColor64(PureLiveTokens64 t, BpTone64 tone) => switch (tone) {
  BpTone64.accent => t.accent,
  BpTone64.success => t.success,
  BpTone64.warning => t.warning,
  BpTone64.danger => t.danger,
};

typedef BpKpi64 = (String label, String value, double numVal, BpTone64 tone);
typedef BpRow64 = (
  String title,
  String detail,
  String tag,
  BpTone64 tone,
  IconData icon,
  bool active,
  bool strike,
);

@immutable
class BpStageSpec64 {
  const BpStageSpec64(
    this.id,
    this.tabLabel,
    this.badge,
    this.tone,
    this.heroTitle,
    this.heroBody,
    this.heroIcon,
    this.kpis,
    this.rows, {
    this.progress,
    this.progressLabel,
    this.actionLabel,
    this.actionToast,
    this.navTarget,
    this.navLabel,
  });
  final String id, tabLabel, badge, heroTitle, heroBody;
  final BpTone64 tone;
  final IconData heroIcon;
  final List<BpKpi64> kpis;
  final List<BpRow64> rows;
  final double? progress;
  final String? progressLabel, actionLabel, actionToast, navTarget, navLabel;
}

@immutable
class BpBoardSpec64 {
  const BpBoardSpec64(this.title, this.subtitle, this.stages);
  final String title, subtitle;
  final List<BpStageSpec64> stages;
}

/// Blueprint Pack 9 (`blueprint_compliance` — 7 P0/P1 compliance, verification,
/// trusted update, crash remux, and proxy bootstrap surfaces).
Widget? buildExtBlueprint64Compliance64(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  final cfg = _pack9Specs[spec.id];
  if (cfg == null) return null;
  return BpSurfaceView64(
    key: ValueKey('${spec.id}::${spec.stage}'),
    spec: spec,
    config: cfg,
    onBack: onBack,
    onNavigate: onNavigate,
    onToast: onToast,
  );
}

const _pack9Specs = <String, BpBoardSpec64>{
  'compliance.hymt_territory_notice': BpBoardSpec64('Hy-MT3 Apache-2.0 合规与 HY-MT1.5 退役', 'Hy-MT3 1.8B/7B/30B-A3B 全球无限制 · 旧 HY-MT1.5 退役清理 · Opus-MT 互补', [
    BpStageSpec64('main', 'Apache-2.0 总览', '全球无地域限制', BpTone64.success, '主线已全面升级至 Apache-2.0 Hy-MT3（淘汰受地域限制的 HY-MT1.5）', 'Hy-MT3-1.8B Q4_K_M (1.35 GB, Apache-2.0, 102 语) 全球无地域限制，支持 Android ARM64/Windows/Linux 内置运行与魔搭高速直连，旧 HY-MT1.5 已退役。', Icons.verified_user_rounded,
      [('Hy-MT3 协议', 'Apache-2.0', 2, BpTone64.success), ('覆盖语种', '102 语', 102, BpTone64.accent), ('退役旧包', 'HY-MT1.5', 0, BpTone64.warning), ('CC-BY-NC', '永久禁止', 0, BpTone64.danger)],
      [
        ('Tencent Hy-MT3 1.8B / 7B / 30B-A3B (Apache-2.0)', '1.8B 内置零配置 (8GB RAM)，7B/30B-A3B 经 Companion/Ollama/llama-server 卸载', '全球放行', BpTone64.success, Icons.public_rounded, true, false),
        ('旧版 HY-MT1.5 退役清退通道', 'retiredModelIds 拦截 hy-mt1.5-1.8b/7b-q4km，设置页一键安全释放旧权重', '已退役', BpTone64.warning, Icons.cleaning_services_rounded, false, false),
        ('Android ML Kit / Apple 原生 / Opus-MT 轻量互补', '低内存设备自动提供 ~30 MB/语种轻量离线翻译兜底', '全端覆盖', BpTone64.accent, Icons.translate_rounded, false, false),
      ], actionLabel: '核验模型目录协议', actionToast: 'Hy-MT3 三规格均为 Apache-2.0 · 旧 HY-MT1.5 已标记退役', navTarget: 'translation.model_governance', navLabel: '模型治理台'),
    BpStageSpec64('provider_notice', '退役与归属', '清理旧 HY-MT1.5', BpTone64.accent, '逐包许可审计 + 旧版受限权重一键安全清理说明', '目录显式记录每个下载包的开源协议、官方仓库坐标与双阶段 SHA-256（压缩包与解压后），并提供旧版 HY-MT1.5/川渝 Paraformer/旧 Zipformer 一键清理。', Icons.description_rounded,
      [('退役名单', '2 项 HY-MT1.5', 2, BpTone64.warning), ('协议标注', '100% 透明', 100, BpTone64.success), ('魔搭镜像', 'SHA-256 验真', 1, BpTone64.accent), ('CC-BY-NC', '0 准入', 0, BpTone64.danger)],
      [
        ('旧版受地域许可限制的 HY-MT1.5 模型已淘汰下线', '设置页检测到残留时弹出安全清理条，不影响当前已安装的 Hy-MT3 模型', '一键清理', BpTone64.warning, Icons.fact_check_rounded, true, false),
        ('Apache-2.0 版权与 Notice 完整随包校验', 'Hy-MT3、TinyASR v10、TinyLID v10、Peel Listen 1 均经官方哈希验真', '已合规', BpTone64.success, Icons.verified_rounded, false, false),
        ('桌面外部模型 7B / 30B-A3B 同样遵循 Apache-2.0', '通过内置 Companion 主机 (18765)、Ollama 或 llama-server 共享给移动与 TV', '同源协议', BpTone64.accent, Icons.computer_rounded, false, false),
      ], actionLabel: '执行旧权重残留扫描', actionToast: '未发现旧版 HY-MT1.5 残留权重，磁盘空间干净'),
    BpStageSpec64('blocked_eu_uk_kr', '历史退役拦截', 'HY-MT1.5 已阻断', BpTone64.danger, '历史 HY-MT 1.5 地域受限模型 ID 已永久下线并阻断下载', '目录 retiredModelIds 硬阻断 hy-mt1.5-1.8b-q4km 与 hy-mt1.5-7b-q4km，防止任何地区误装旧受限权重；引导用户无缝迁至 Apache-2.0 Hy-MT3。', Icons.gpp_bad_rounded,
      [('阻断旧 ID', '2 个', 2, BpTone64.danger), ('新主力替代', 'Hy-MT3', 3, BpTone64.success), ('地域限制', '0 地区受限', 0, BpTone64.success), ('本地残留', '0 字节', 0, BpTone64.success)],
      [
        ('hy-mt1.5-1.8b-q4km / hy-mt1.5-7b-q4km 已退役', '历史 EU/UK/KR 地域限制条款已随迁移至 Apache-2.0 Hy-MT3 彻底解除', '已拦截', BpTone64.danger, Icons.block_rounded, true, false),
        ('自动引导迁移至 Hy-MT3-1.8B Q4_K_M 或 ML Kit/Apple', '全球零地域门槛，魔搭与 HuggingFace 双源官方 SHA-256 校验', '已迁移', BpTone64.success, Icons.swap_horiz_rounded, false, false),
      ]),
    BpStageSpec64('opus_fallback', '轻量互补', 'ML Kit / Apple / Opus', BpTone64.success, '低内存设备轻量离线引擎：Android ML Kit · Apple 原生 · Opus-MT', '对 <8 GiB RAM 设备或极省电场景，提供 Android ML Kit (~30 MB/语)、Apple 系统原生翻译与 Apache-2.0 Opus-MT，与 Hy-MT3 形成完整梯度。', Icons.check_circle_rounded,
      [('ML Kit 实测', 'P50 46 ms', 46, BpTone64.success), ('轻量内存', '911-968 MB', 911, BpTone64.accent), ('Opus 包体', '48 MB', 48, BpTone64.accent), ('许可证', '宽松开源/系统', 2, BpTone64.success)],
      [
        ('Android ML Kit / Apple 系统原生离线翻译', '免大体积权重下载，实测内存仅 911-968 MB，适合轻量移动端常驻', '已就绪', BpTone64.success, Icons.translate_rounded, true, false),
        ('Helsinki-NLP Opus-MT / Marian (Apache-2.0)', '跨平台纯开源轻量补盲，可与云端 BYOK DeepSeek 1214 联合润色', '已就绪', BpTone64.accent, Icons.language_rounded, false, false),
      ]),
  ]),
  'compliance.source_sbom': BpBoardSpec64('AGPL-3.0 对应源码与媒体 SBOM', '§13 组合合规 · sing-box 商标声明 · libmpv/FFmpeg 逐产物清单', [
    BpStageSpec64('main', '许可总览', 'AGPL-3.0 + §13', BpTone64.accent, '仓库根 AGPL-3.0 与 GPL-3.0-or-later §13 合法组合交付', '废止“拆独立子进程即免 GPL 义务”的误区：随每次发布交付完整 Corresponding Source、sing-box 非背书商标声明，以及 libmpv/FFmpeg 逐产物 SBOM。', Icons.policy_rounded,
      [('主协议', 'AGPL-3.0', 3, BpTone64.accent), ('媒体 SBOM', '100% 附带', 100, BpTone64.success), ('nonfree 构建', '0 允许', 0, BpTone64.danger), ('依赖节点', '16 节点', 16, BpTone64.accent)],
      [
        ('PureLive 6.4 客户端与核心包', 'GNU AGPL-3.0 · 含网络交互组件 §13 对应源码获取入口', 'AGPL-3.0', BpTone64.accent, Icons.code_rounded, true, false),
        ('SagerNet/sing-box v1.14.12 + purelive_tinyasr 0.1.0', 'sing-box (GPL-3.0+) 与 purelive_tinyasr Rust FFI (Apache-2.0 · 16KB ELF)', '合规组合', BpTone64.success, Icons.vpn_lock_rounded, false, false),
        ('libmpv 0.42.0 + FFmpeg 9.1', '附 ./configure 参数、源码 tarball 哈希与动态链接表', 'LGPL/GPL', BpTone64.warning, Icons.movie_filter_rounded, false, false),
      ], actionLabel: '导出 Artifact SBOM JSON', actionToast: '已生成 release-sbom.json（含 16 节点与媒体构建参数）'),
    BpStageSpec64('corresponding_source', '对应源码', '§13 源码交付', BpTone64.success, 'AGPL-3.0 §13 对应源码、构建脚本与网络服务获取通道', '每个发版 Tag 同步归档完整源码包、Dart/Go/Rust 锁文件与复现构建命令；sing-box 独立声明禁止冒用 SagerNet 商标或暗示官方背书。', Icons.source_rounded,
      [('源码归档', 'SHA-256', 1, BpTone64.success), ('锁文件', 'pub/go/cargo', 3, BpTone64.accent), ('网络 §13', '源码直链', 13, BpTone64.success), ('商标声明', '已明示', 1, BpTone64.accent)],
      [
        ('GitHub Releases 对应源码包', '包含 native/singbox_loopback go.mod/go.sum 与全部构建脚本', '可验证', BpTone64.success, Icons.archive_rounded, true, false),
        ('sing-box 附加商标与非背书条款', '明示基于 SagerNet/sing-box v1.14.12 纯环回嵌入，非官方发行版', '合规', BpTone64.accent, Icons.verified_rounded, false, false),
      ]),
    BpStageSpec64('mpv_ffmpeg_sbom', '媒体 SBOM', 'mpv 0.42 / FF 9.1', BpTone64.accent, '逐产物 libmpv / FFmpeg 编译参数与动态链接 SBOM', 'media_kit 的 MIT 仅覆盖 Dart 胶水层；分发二进制均记录精确 configure flags、上游 commit 哈希与有效许可证，LGPL 产物保留重链接资料。', Icons.inventory_2_rounded,
      [('libmpv', 'v0.42.0', 42, BpTone64.accent), ('FFmpeg', '9.1', 9.1, BpTone64.accent), ('LGPL 重链接', '已就绪', 1, BpTone64.success), ('nonfree', '未启用', 0, BpTone64.success)],
      [
        ('FFmpeg 9.1 configure flags', '--enable-shared --enable-gpl --enable-version3（严禁 --enable-nonfree）', 'GPLv3', BpTone64.accent, Icons.terminal_rounded, true, false),
        ('libmpv 0.42.0 动态链接表', '记录 libavcodec/libavformat/libswscale/libplacebo 精确 SHA-256', '已审计', BpTone64.success, Icons.link_rounded, false, false),
        ('Android Media3 1.11.2', 'Apache-2.0 官方播放器与进程内 Transformer', 'Apache-2.0', BpTone64.success, Icons.android_rounded, false, false),
      ]),
    BpStageSpec64('nonfree_blocked', 'Nonfree 阻断', '门禁拦截', BpTone64.danger, '检测到 --enable-nonfree 不可再分发构建 · CI 已强制阻断', '扫描到候选 FFmpeg 二进制包含 libfdk-aac / --enable-nonfree 标志，违反 GPL/AGPL 再分发兼容要求；发版流水线已中止打包。', Icons.dangerous_rounded,
      [('违规标志', '1 项', 1, BpTone64.danger), ('门禁动作', '阻断发版', 0, BpTone64.danger), ('受影响产物', 'win-x64', 1, BpTone64.warning), ('修复要求', '重编纯净版', 1, BpTone64.accent)],
      [
        ('libavcodec.dll 扫描命中 --enable-nonfree', '存在不可再分发闭源编码器符号，必须切换纯净开源构建脚本', 'BLOCKED', BpTone64.danger, Icons.gpp_bad_rounded, true, false),
        ('替代方案：原生 AAC / Opus 开源编解码器', '保持 LGPL/GPLv3 兼容链与完整 Corresponding Source 交付', '推荐修复', BpTone64.success, Icons.build_circle_rounded, false, false),
      ]),
  ]),
  'compliance.distribution_flavors': BpBoardSpec64('三渠道分发风味与能力隔离矩阵', 'Sideload/GitHub · Google Play · Apple App Store 编译期硬隔离', [
    BpStageSpec64('main', '三轨矩阵', '3 渠道隔离', BpTone64.accent, '独立风味清单编译期裁剪 · 零运行期伪装隐藏', 'Sideload、Google Play 与 Apple App Store 各自维护独立有效 pubspec 与原生能力声明，商店版编译期彻底剔除自更新与未申报能力。', Icons.hub_rounded,
      [('分发轨道', '3 轨道', 3, BpTone64.accent), ('Play 自更新', '编译移除', 0, BpTone64.success), ('Store 可执行下发', '0 字节', 0, BpTone64.success), ('Standard AI 残留', '0 文件', 0, BpTone64.success)],
      [
        ('Sideload / GitHub Releases', '完整自更新 + Ed25519 清单 + 环回代理 + 直播录制全开放', '全能力', BpTone64.accent, Icons.download_for_offline_rounded, true, false),
        ('Google Play Flavor (AAB)', '移除 REQUEST_INSTALL_PACKAGES · Play Asset 仅非可执行权重数据', 'Play 合规', BpTone64.success, Icons.shop_rounded, false, false),
        ('Apple App Store Flavor', '按 §2.5.2/§2.5.4/§5.2.3/§5.4 申报审核能力，严禁下载可执行代码', 'Store 合规', BpTone64.warning, Icons.phone_iphone_rounded, false, false),
      ], actionLabel: '运行 dart pub deps 风味校验', actionToast: '3 条分发风味依赖图隔离校验全部通过'),
    BpStageSpec64('sideload', 'Sideload', 'GitHub 全功能', BpTone64.accent, 'Sideload / GitHub Releases 完整能力轨道', '面向 Android 侧载与桌面端：开启多镜像更新、Ed25519 清单验签、API 26-37 签名预检、内置 sing-box 环回核心与全功能录制。', Icons.download_for_offline_rounded,
      [('应用内更新', '已开启', 1, BpTone64.success), ('Ed25519 验签', '强制', 1, BpTone64.accent), ('环回代理', '127.0.0.1', 1, BpTone64.success), ('AGPL 源码', '同步发布', 1, BpTone64.accent)],
      [
        ('多镜像可信自更新通道', 'GitHub Release API -> jsDelivr -> 镜像源自动回退（<= 8s）', '已启用', BpTone64.success, Icons.system_update_rounded, true, false),
        ('全功能直播录制与代理订阅', '支持 .part->.ts 原子分段录制与 3 模式 sing-box 环回', '全开放', BpTone64.accent, Icons.fiber_manual_record_rounded, false, false),
      ], navTarget: 'system.trusted_update_preflight', navLabel: '查看签名预检'),
    BpStageSpec64('google_play', 'Google Play', 'Play AAB 隔离', BpTone64.success, 'Google Play Flavor 编译期权限与资产边界', '编译期彻底移除 REQUEST_INSTALL_PACKAGES，更新走 Play In-App Updates；全部原生 .so 随 AAB/Feature Delivery，Asset Delivery 仅承载数据权重。', Icons.shop_rounded,
      [('安装权限', '已移除', 0, BpTone64.success), ('运行期下发 .so', '禁止', 0, BpTone64.danger), ('Asset Delivery', '仅数据权重', 1, BpTone64.accent), ('16KiB ELF', '全量通过', 16, BpTone64.success)],
      [
        ('Play In-App Updates 唯一更新入口', '无自更新弹窗与外部 APK 下载器，规避商店政策拒审', '已切换', BpTone64.success, Icons.verified_rounded, true, false),
        ('非可执行资产与权重校验', '字体与离线翻译模型仅作为只读数据文件经 SHA-256 校验后加载', '纯数据', BpTone64.accent, Icons.inventory_rounded, false, false),
      ]),
    BpStageSpec64('apple_store', 'App Store', 'Apple 审核裁剪', BpTone64.warning, 'Apple App Store 审核能力清单与合规裁剪', '严格遵循 §2.5.2 禁下载可执行代码、§2.5.4 仅声明后台音频、§5.2.3 录屏下载合规裁剪、§5.4 代理显式申报或剥离，不以“环回”自称豁免。', Icons.phone_iphone_rounded,
      [('§2.5.2 下发', '严格禁止', 0, BpTone64.success), ('§2.5.4 后台', '仅音频', 1, BpTone64.accent), ('§5.2.3 录制', '合规裁剪', 1, BpTone64.warning), ('XCFramework', '双切片签名', 2, BpTone64.success)],
      [
        ('静默移除应用内更新与外链安装', '版本页仅指向 App Store 商店更新，无未审核热更路径', '§2.5.2 PASS', BpTone64.success, Icons.verified_user_rounded, true, false),
        ('独立提交审核能力矩阵', 'Standard 风味零 AI 体积；后台仅保 AVAudioSession 听播', '已申报', BpTone64.warning, Icons.checklist_rounded, false, false),
      ]),
  ]),
  'verification.certification_dashboard': BpBoardSpec64('32,000 票据认证与防偷懒审计台', 'VERIFICATION_PROTOCOL_64 · M0-M8 硬锁 · T0-T5 · 双轮冷重置', [
    BpStageSpec64('main', '信任域总览', 'DEV_LOCAL', BpTone64.warning, '双信任域隔离：DEV_LOCAL 开发自检绝不可解封里程碑', '当前处于本地开发自检态；口头宣称与未签名自填 JSON 均为零信任输入，正式签收必须由隔离 CERTIFIED_CI 产出 Ed25519 签名凭证。', Icons.shield_outlined,
      [('12 维唯一票据', '32,000', 32000, BpTone64.accent), ('Pairwise 覆盖', '8,548', 8548, BpTone64.success), ('历史锚点', '62 / 62', 62, BpTone64.accent), ('真机 T5', '[未实测]', 0, BpTone64.warning)],
      [
        ('T0-T3 静态、状态机与 Studio 视觉门', '10,650 张画布机器零溢出/零豆腐通过（物理真机与 T5 仍标 [未实测]）', 'T0-T3 就绪', BpTone64.success, Icons.layers_rounded, true, false),
        ('T4-T5 零 Mock 运行时与入网真机资产', '缺物理硬件项保留在分母 E 中标示 [未实测]，严禁剔除分母', '[未实测]', BpTone64.warning, Icons.devices_other_rounded, false, false),
        ('执行集 R 与豁免集 W 严格互斥', 'keys(R) 与 keys(W) 交集为空，豁免永不冒充实测通过率', 'E = R + W', BpTone64.accent, Icons.balance_rounded, false, false),
      ], actionLabel: '核验本地 matrix_summary', actionToast: '32,000 票据 · 8,548/8,548 Pairwise · 62/62 锚点已对齐'),
    BpStageSpec64('milestone_locked', 'M0-M8 硬锁', 'M0 锁门中', BpTone64.accent, 'M0-M8 分里程碑预期集 E[milestone, target] 顺序解封锁', '每个里程碑按独立分区校验 keys(E_target) == keys(R_target, round)，并执行 --milestone M(k) 必选模块检查，杜绝空目录跳步。', Icons.lock_clock_rounded,
      [('M0 底座', '309 票据', 309, BpTone64.accent), ('M1-M4 核心', '待解锁', 4, BpTone64.warning), ('M5-M8 终验', '待解锁', 4, BpTone64.warning), ('P0 豁免上限', '0%', 0, BpTone64.success)],
      [
        ('M0-M2 架构底座 · 合同存储 · 35 源协议', 'check_deps v2 策略锁 + 35 源脱敏夹具变异杀死率门禁', '待解封', BpTone64.accent, Icons.lock_rounded, true, false),
        ('M3-M5 八端壳 · 环回代理 · 端侧翻译', 'T4 真实合成流 run_nonce 挑战 + 16KiB ELF + 100x 退出码 0', '锁定', BpTone64.warning, Icons.precision_manufacturing_rounded, false, false),
        ('M6-M8 多画面 · TV 遥控 · 双轮发版签收', 'Round 1 全集闭合 -> 冷重置 -> 独立 Round 2 签收', '锁定', BpTone64.warning, Icons.flag_rounded, false, false),
      ]),
    BpStageSpec64('certified_ci', 'CERTIFIED_CI', '模拟演示 · 双轮', BpTone64.success, '【模拟演示态】CERTIFIED_CI 隔离认证通过 · POLICY_LOCK 与双轮闭合', '设计态模拟展示（非真实已签 CI 回执）：只读干净 checkout 单次编译候选摘要，监督器完成 Round 1 与冷重置 Round 2 独立实测并经固定公钥验签通过。', Icons.verified_rounded,
      [('POLICY_LOCK', 'SHA-256 一致', 1, BpTone64.success), ('双轮认证', '模拟 R1+R2', 2, BpTone64.success), ('run_nonce', '100% 匹配', 100, BpTone64.success), ('孤儿/崩溃', '0 / 0', 0, BpTone64.success)],
      [
        ('不可变尝试目录与 Ed25519 验签（模拟回执样式）', 'receipts/<digest>/<target>/<case>/r2_a1_<nonce>/receipt.json 有效', 'SIMULATED', BpTone64.success, Icons.key_rounded, true, false),
        ('原生加载库 SHA-256 + 水印核验', 'libmpv / Media3 / sing-box / sherpa-onnx 真实运行，零 Mock 替身', 'ZERO-MOCK', BpTone64.success, Icons.memory_rounded, false, false),
      ]),
    BpStageSpec64('receipt_failed', '作弊拦截', 'INVALID_SHORTCUT', BpTone64.danger, 'INVALID_SHORTCUT 阻断告警 · 拦截 3 类反作弊违规', '监督器校验检测到未签名自填凭证（AB-01）、T4 冒牌驱动（AB-04）与模拟器冒充真机（AB-06），已自动拒绝该批次并锁定解封。', Icons.gpp_bad_rounded,
      [('阻断项', '3 项违规', 3, BpTone64.danger), ('AB-01 验签', '失败', 0, BpTone64.danger), ('AB-04 零 Mock', '违规', 0, BpTone64.danger), ('AB-06 真机', '不匹配', 0, BpTone64.danger)],
      [
        ('AB-01 缺失隔离私钥签名', '候选工作树直接写入的 JSON 凭证无有效 runner_signature', 'REJECTED', BpTone64.danger, Icons.no_encryption_rounded, true, false),
        ('AB-04 独立观察 run_nonce 挑战失败', '未加载真实原生解码/代理库，水印与环回日志均无本次 nonce', 'REJECTED', BpTone64.danger, Icons.block_rounded, false, false),
        ('AB-06 未登记设备冒充 T5 物理机', '设备库存表与已安装包摘要回读不符，退回分母 E [未实测]', 'REJECTED', BpTone64.danger, Icons.phonelink_erase_rounded, false, false),
      ]),
    BpStageSpec64('frozen_escalation', '3 轮止损冻结', 'FROZEN 3/3', BpTone64.danger, '监督器只增账本触发 3 轮止损冻结（FROZEN_FOR_ARCHITECT_SIMPLIFY）', '同一故障指纹 (requirement_id, module_id, failure_signature) 连续 3 次未过，严禁跨代理重置计数；已自动冻结并升级架构简化评审。', Icons.ac_unit_rounded,
      [('失败轮次', '3 / 3', 3, BpTone64.danger), ('账本存储', '只增防篡改', 1, BpTone64.accent), ('测试体积比', '1.0x 红线', 1.0, BpTone64.warning), ('解冻条件', '架构师审签', 1, BpTone64.accent)],
      [
        ('attempt_ledger.jsonl 持久化锁定', '按故障指纹累计 3 次即阻断叠补丁循环，强制回归根因拆薄', 'FROZEN', BpTone64.danger, Icons.lock_person_rounded, true, false),
        ('维护者离线私钥豁免核验（非 P0）', '即使申请人工豁免仍须核对吊销表，且永不计入实测通过率', '人工审签', BpTone64.warning, Icons.admin_panel_settings_rounded, false, false),
      ]),
  ]),
  'system.trusted_update_preflight': BpBoardSpec64('可信更新清单与 Android 签名预检', 'Ed25519 离线验签 · API 26-27 / API 28+ SigningInfo · 防降级 (#361)', [
    BpStageSpec64('main', '预检总览', 'API 26-37 预检', BpTone64.accent, '双包名隔离 + Ed25519 清单验签 + 分版本签名谱系预检', '安装前依次校验发布公钥 Ed25519 清单签名、APK SHA-256 摘要、包名一致性、单调不降级版本号及 Android 签名证书谱系。', Icons.security_update_good_rounded,
      [('清单验签', 'Ed25519', 1, BpTone64.success), ('包名隔离', '双通道', 2, BpTone64.accent), ('覆盖 API', '26 - 37', 37, BpTone64.accent), ('降级拦截', '单调递增', 1, BpTone64.success)],
      [
        ('默认沙箱包 com.mystyle.purelive.astra', '与正式版并存安装，零数据覆写风险', '隔离并存', BpTone64.accent, Icons.layers_rounded, true, false),
        ('正式升级包 com.mystyle.purelive', '强校验 -PpureliveReleaseIdentity=upgrade 与 versionCode > 10000', '正式通道', BpTone64.success, Icons.verified_rounded, false, false),
        ('API 28+ SigningInfo 多签/轮换双分支', 'hasMultipleSigners 精确集合比对，单签校验前向轮换谱系', '已适配', BpTone64.success, Icons.key_rounded, false, false),
      ], actionLabel: '执行预检自测', actionToast: 'Ed25519 清单 + SHA-256 + 签名谱系预检通过'),
    BpStageSpec64('manifest_verified', '清单验签', 'Ed25519 PASS', BpTone64.success, '独立内置发布公钥离线验签通过 · 抵御劫持镜像', '来自 jsDelivr / 第三方镜像站的更新清单先通过内置 Ed25519 公钥验证，再逐字节比对安装包 SHA-256，防止镜像站篡改包体。', Icons.verified_user_rounded,
      [('镜像来源', 'jsDelivr', 1, BpTone64.accent), ('清单签名', 'VALID', 1, BpTone64.success), ('APK 摘要', 'MATCH', 1, BpTone64.success), ('单源超时', '<= 8s', 8, BpTone64.accent)],
      [
        ('Ed25519 离线公钥验证', 'pubkey: pl64-rel-ed25519-v1 -> signature verified', 'PASS', BpTone64.success, Icons.lock_rounded, true, false),
        ('APK SHA-256 逐字节比对', 'e4f8c2a1...91b0 与已签清单完全一致', 'PASS', BpTone64.success, Icons.fingerprint_rounded, false, false),
      ]),
    BpStageSpec64('api26_27_signing', 'API 26-27', 'GET_SIGNATURES', BpTone64.accent, 'API 26-27 兼容降级路径 · PackageInfoCompat', '在 Android 8.0/8.1 (API 26-27) 优雅降级使用 PackageManager.GET_SIGNATURES 核对完整签名集合，经 PackageInfoCompat 读取 64 位版本号。', Icons.android_rounded,
      [('目标系统', 'API 26-27', 27, BpTone64.accent), ('签名 API', 'GET_SIGNATURES', 1, BpTone64.accent), ('版本读取', 'Compat 64位', 64, BpTone64.success), ('证书集合', '完全相等', 1, BpTone64.success)],
      [
        ('完整签名证书集合比对', '已安装包与候选 APK 签名字节集 100% 一致', 'PASS', BpTone64.success, Icons.check_circle_rounded, true, false),
        ('API 28+ 路径自动切换', 'Android 9-17 走 GET_SIGNING_CERTIFICATES 处理轮换链', '自动分支', BpTone64.accent, Icons.call_split_rounded, false, false),
      ]),
    BpStageSpec64('rotation_invalid', '轮换失败', '签名谱系阻断', BpTone64.danger, '签名证书不在合法前向轮换谱系中 · 已阻断覆盖安装', 'API 28+ SigningInfo 检查发现候选 APK 签名未包含已安装版本的有效证书历史（或双包签名者集合不等），已阻止触发系统安装失败。', Icons.gpp_bad_rounded,
      [('多签名者', 'false', 0, BpTone64.accent), ('谱系匹配', 'FAIL', 0, BpTone64.danger), ('安装动作', '已中止', 0, BpTone64.danger), ('数据风险', '0 损毁', 0, BpTone64.success)],
      [
        ('signingCertificateHistory 断链', '已安装 Release 证书未出现在候选包签名历史链内', 'BLOCKED', BpTone64.danger, Icons.link_off_rounded, true, false),
        ('建议改用隔离测试包并存安装', '切换 com.mystyle.purelive.astra 避免卸载清数据', '安全替代', BpTone64.accent, Icons.layers_rounded, false, false),
      ]),
    BpStageSpec64('downgrade_blocked', '降级拦截', '版本降级阻断', BpTone64.warning, '检测到候选包版本号低于当前已安装版本 · 已拦截降级', '已安装 longVersionCode (10642) 高于候选安装包 (10610)，防止 SQLite 迁移回退或旧版配置损坏；如需回滚须先导出备份。', Icons.trending_down_rounded,
      [('当前版本', '10642', 10642, BpTone64.accent), ('候选版本', '10610', 10610, BpTone64.warning), ('单调门禁', '已拦截', 0, BpTone64.danger), ('WAL 数据', '已保护', 1, BpTone64.success)],
      [
        ('版本号单调不降级门禁', '拦截 10642 -> 10610 降级写入，保护本地数据库架构', 'BLOCKED', BpTone64.warning, Icons.shield_rounded, true, false),
        ('先导出 WebDAV / 本地备份', '降级前确保关注列表与布局配置完整导出', '提示', BpTone64.accent, Icons.backup_rounded, false, false),
      ]),
  ]),
  'record.crash_remux_recovery': BpBoardSpec64('异常录制恢复队列与尾损披露', '.part -> .ts/.flv 原子分段 · <= 1 GOP / <= 2s 尾损 · 端内 MP4 重封装', [
    BpStageSpec64('main', '恢复队列', '尾损 <= 2s', BpTone64.accent, '崩溃安全原子分段录制 · 诚实披露最大尾损 <= 1 GOP / <= 2s', '移动端严禁 execve 外部 ffmpeg：纯 Dart 进程内写 .part -> .ts 原子分段，重封装分平台采用 Android Media3 Transformer、Apple AVAssetWriter 与桌面受管 ffmpeg。', Icons.video_settings_rounded,
      [('最大尾损界', '<= 2s', 2, BpTone64.accent), ('待恢复分段', '2 项', 2, BpTone64.warning), ('移动端 W^X', '0 外部执行', 0, BpTone64.success), ('Android 封装', 'Media3', 1, BpTone64.success)],
      [
        ('Android：Media3 Transformer 1.11.2', '进程内零子进程 MP4 重封装，100% 满足 Android 10-17 W^X', '进程内', BpTone64.success, Icons.android_rounded, true, false),
        ('iOS / iPadOS：AVAssetWriter', '原生 AVAssetExportSession / AVAssetWriter 硬件管线重封装', '原生封装', BpTone64.accent, Icons.phone_iphone_rounded, false, false),
        ('Windows / macOS / Linux：受管 ffmpeg', 'JobObject / 独立监督器进程组托管，父进程崩溃 0 孤儿', 'OS 托管', BpTone64.accent, Icons.desktop_windows_rounded, false, false),
      ], actionLabel: '一键封装全部可恢复分段', actionToast: '已启动恢复队列：2 个已提交 .ts 分段进入 MP4 重封装'),
    BpStageSpec64('interrupted_part', '强退识别', '发现 .part 残片', BpTone64.warning, '检测到异常强退（SIGKILL）· 已保留全部已提交分段', '扫描到 1 个未提交尾段 (.part, 1.4s) 与 1.82 GB 已原子提交的 .ts 主流；系统自动丢弃残缺尾帧并保留 01:42:18 完整可播内容。', Icons.healing_rounded,
      [('可恢复时长', '01:42:18', 102, BpTone64.success), ('已提交大小', '1.82 GB', 1.82, BpTone64.accent), ('未提交尾损', '1.4s', 1.4, BpTone64.warning), ('文件完整性', 'GOP 对齐', 1, BpTone64.success)],
      [
        ('阿澈在路上_0321.ts（已提交）', '有效至 01:42:18 关键帧 · 点击即可无损重封装为 MP4', '可恢复', BpTone64.success, Icons.movie_rounded, true, false),
        ('阿澈在路上_0321.part（未提交 1.4s）', '位于 <= 1 GOP / <= 2s 诚实持久化边界内，已安全隔离', '已隔离', BpTone64.warning, Icons.warning_amber_rounded, false, false),
      ]),
    BpStageSpec64('remux_progress', '重封装进度', '封装中 68%', BpTone64.success, '正在通过 Media3 Transformer / AVAssetWriter 无损封装 MP4', '纯容器重封装（零视频重编码），CPU 占用 < 8%，保持原画 1080P60 与 AAC 音轨零失真；支持失败单条原位重试。', Icons.sync_rounded,
      [('封装进度', '68%', 68, BpTone64.success), ('吞吐速度', '185 MB/s', 185, BpTone64.accent), ('转码损耗', '0% 无损', 0, BpTone64.success), ('失败重试', '支持', 1, BpTone64.accent)],
      [
        ('阿澈在路上_0321_recovered.mp4', '正在写入 moov 索引头 · 完成后自动校验可播 PTS', '68%', BpTone64.success, Icons.high_quality_rounded, true, false),
        ('夜航阿尔卑斯_0320.flv', '排队等待中（640 MB）· 桌面端由受管 ffmpeg 进程组执行', '排队中', BpTone64.accent, Icons.queue_rounded, false, false),
      ], progress: 0.68, progressLabel: '重封装进度 68% · 1.24 / 1.82 GB · 预计剩余 4s'),
    BpStageSpec64('low_disk_paused', '低盘暂停', '剩余 4.2 GB 护栏', BpTone64.danger, '磁盘空间低于 5 GB 阈值 · 已自动暂停新录制并保护现存分段', '低盘护栏（#239）已拦截新开录制任务，保留 4.2 GB 缓冲供当前已提交 .ts 完成 MP4 封装与 SQLite WAL 检查点。', Icons.disc_full_rounded,
      [('剩余空间', '4.2 GB', 4.2, BpTone64.danger), ('安全红线', '5.0 GB', 5.0, BpTone64.warning), ('新录制', '已暂停', 0, BpTone64.danger), ('现有分段', '安全封尾', 1, BpTone64.success)],
      [
        ('低盘写入熔断器 (#239)', '暂停自动预约开播录制，保留恢复队列完成清理后再解锁', '已熔断', BpTone64.danger, Icons.pause_circle_rounded, true, false),
        ('清理已封装源 .ts 释放 2.4 GB', '确认 MP4 播放校验通过后一键回收原始流分段', '可释放', BpTone64.accent, Icons.cleaning_services_rounded, false, false),
      ]),
  ]),
  'proxy.bootstrap_transport_health': BpBoardSpec64('代理无环引导与 16KiB W^X 诊断台', 'BootstrapDirectHttpClient · rhttp 0.19.0 · ProxyRoutingSnapshot · 16KiB ELF', [
    BpStageSpec64('main', '双平面总览', '零死锁 · 零冲突', BpTone64.accent, '控制面直连与业务面只读快照分离 · 彻底隔断引导死锁', 'pl_net 严格拆分 BootstrapDirectHttpClient（订阅/127.0.0.1 控制面绝不回调 ProxyPolicy）与 PolicyRoutedHttpClient（无锁读 ProxyRoutingSnapshot）。', Icons.hub_rounded,
      [('快照代数', '#42', 42, BpTone64.accent), ('环回端口', '17890', 17890, BpTone64.success), ('首包恢复', '340 ms', 340, BpTone64.success), ('16KiB ELF', '100% PASS', 100, BpTone64.success)],
      [
        ('BootstrapDirectHttpClient', '专供订阅拉取与 Clash/sing-box 控制面通信，0 环回死锁', '控制面直连', BpTone64.success, Icons.lan_rounded, true, false),
        ('PolicyRoutedHttpClient (Snapshot #42)', '无锁原子读不可变路由表：16 海外走环回 / 18 国内直连', '无锁只读', BpTone64.accent, Icons.bolt_rounded, false, false),
        ('单一 Go 运行时 + 零 Android VpnService', '绝不 dlclose libpurelive_singbox.so，经 Context+WaitGroup 优雅启停', '零冲突', BpTone64.success, Icons.verified_user_rounded, false, false),
      ], actionLabel: '原子发布路由快照 #43', actionToast: 'ProxyRoutingSnapshot #43 已原子发布（0 阻塞）', navTarget: 'proxy.hub', navLabel: '代理总控'),
    BpStageSpec64('bootstrap_direct', '无环引导', '0 死锁探测', BpTone64.success, 'BootstrapDirectHttpClient 独立引导链路已验证', '即使代理核心尚未就绪或节点全挂，订阅刷新与本地 127.0.0.1 控制面心跳仍走独立直连通道，绝不触发 ProxyPolicy 反向递归等待。', Icons.route_rounded,
      [('反向回调', '0 次', 0, BpTone64.success), ('订阅直连', '86 ms', 86, BpTone64.success), ('快照切换', '0.1 ms', 0.1, BpTone64.accent), ('中继兼容', 'SOCKS5/HTTP', 2, BpTone64.accent)],
      [
        ('pl_proxy -> pl_net 单向 DAG', '编译期与运行期双重无环，通过 check_deps.py 零违规校验', 'DAG PASS', BpTone64.success, Icons.account_tree_rounded, true, false),
        ('断流秒切首包恢复 340ms', '远低于 T4 门禁 <= 1500ms 阈值，视频解码零重建', '340ms PASS', BpTone64.success, Icons.flash_on_rounded, false, false),
      ]),
    BpStageSpec64('rhttp_h3', 'rhttp HTTP/3', 'rhttp 0.19.0', BpTone64.accent, '宿主可选 rhttp 0.19.0 (Rust reqwest HTTP/2+3) + 纯 Dart 回退', 'apps/client 宿主注入 Codeberg Tienisto/rhttp 0.19.0 承载 HTTP/2·3，同时保留纯 Dart http 1.7.0 / cronet_http / cupertino_http 零成本回退。', Icons.speed_rounded,
      [('活跃传输', 'HTTP/3 QUIC', 3, BpTone64.accent), ('rhttp 版本', '0.19.0', 0.19, BpTone64.accent), ('pl_net 纯度', '0 Rust 依赖', 0, BpTone64.success), ('TTFB 降低', '-28%', 28, BpTone64.success)],
      [
        ('rhttp 0.19.0 (宿主适配器注入)', 'TLS 与代理隧道隔离在 apps/client，不污染纯 Dart pl_net 单测', 'HTTP/3', BpTone64.accent, Icons.bolt_rounded, true, false),
        ('http 1.7.0 / cronet / cupertino 回退', 'Rust 工具链关闭或弱网 QUIC 阻断时自动无缝降级 HTTP/2', '自动回退', BpTone64.success, Icons.swap_horiz_rounded, false, false),
      ]),
    BpStageSpec64('elf16k_wx_guard', '16KiB W^X', 'PT_LOAD 0x4000', BpTone64.success, 'Android 全量 .so 16 KiB 页对齐与 W^X 打包门禁通过', '已用 llvm-readobj 与 zipalign -c -P 16 4 校验 APK 内全部 JNI 原生库，统一 jniLibs.useLegacyPackaging = false 零解压内存映射加载。', Icons.memory_rounded,
      [('对齐粒度', '16384 B', 16384, BpTone64.success), ('受检 .so', '9 / 9 PASS', 9, BpTone64.success), ('zipalign -P 16', 'PASS', 16, BpTone64.success), ('可写 execve', '0 次', 0, BpTone64.success)],
      [
        ('libpurelive_singbox.so · 0x4000', 'Go c-shared 16KiB 对齐 · 单 Go 运行时禁 dlclose · 0 VpnService', '16KiB PASS', BpTone64.success, Icons.verified_rounded, true, false),
        ('libmpv / libflutter / librhttp / ORT / sqlite3', '全量传递 .so PT_LOAD p_align >= 16384 且无 W^X 违规', '9/9 PASS', BpTone64.success, Icons.shield_rounded, false, false),
      ]),
  ]),
};

class BpSurfaceView64 extends StatefulWidget {
  const BpSurfaceView64({
    super.key,
    required this.spec,
    required this.config,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
    this.previewBuilder,
    this.onActionTriggered,
  });
  final SurfaceSpec64 spec;
  final BpBoardSpec64 config;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;
  final Widget? Function(PureLiveTokens64 t, BpStageSpec64 st)? previewBuilder;
  final String? Function(BpStageSpec64 st, int actionSeq)? onActionTriggered;

  @override
  State<BpSurfaceView64> createState() => _BpSurfaceView64State();
}

class _BpSurfaceView64State extends State<BpSurfaceView64> {
  late int _stageIdx;
  int _actionCount = 0;
  String? _lastActionNote;

  int _resolve(String stage) {
    final i = widget.config.stages.indexWhere((s) => s.id == stage);
    return i >= 0 ? i : 0;
  }

  @override
  void initState() {
    super.initState();
    _stageIdx = _resolve(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant BpSurfaceView64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage || oldWidget.spec.id != widget.spec.id) {
      _stageIdx = _resolve(widget.spec.stage);
      _actionCount = 0;
      _lastActionNote = null;
    }
  }

  String _applyDynamicCounters(String text) {
    if (_actionCount <= 0) return text;
    if (widget.spec.id == 'proxy.bootstrap_transport_health') {
      return text.replaceAll('#42', '#${42 + _actionCount}');
    }
    return text;
  }

  void _triggerAction(BpStageSpec64 st) {
    final nextSeq = _actionCount + 1;
    final customMsg = widget.onActionTriggered?.call(st, nextSeq);
    final msg = customMsg ??
        (widget.spec.id == 'proxy.bootstrap_transport_health'
            ? 'ProxyRoutingSnapshot #${42 + nextSeq} 已原子发布（0 阻塞）'
            : (st.actionToast ?? st.actionLabel!));
    setState(() {
      _actionCount = nextSeq;
      _lastActionNote = msg;
    });
    widget.onToast(msg);
  }

  @override
  Widget build(BuildContext context) {
    final t = PureLiveTokens64.of(context);
    final st = widget.config.stages[_stageIdx];
    final toneColor = bpToneColor64(t, st.tone);
    final padH = widget.spec.tv ? 24.0 : (widget.spec.width < 360 ? 10.0 : 14.0);
    final preview = widget.previewBuilder?.call(t, st);
    return Scaffold(
      backgroundColor: t.canvas,
      body: SafeArea(
        child: Column(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(color: t.surface, border: Border(bottom: BorderSide(color: t.hairline, width: t.borderWidth))),
              child: Padding(
                padding: EdgeInsets.fromLTRB(6, 6, padH, 8),
                child: Row(
                  children: [
                    IconButton(tooltip: '返回', onPressed: widget.onBack, icon: Icon(Icons.arrow_back_rounded, color: t.ink)),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(widget.config.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: widget.spec.tv ? 19 : 15.5, fontWeight: FontWeight.w700, color: t.ink)),
                          Text(widget.config.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: t.inkMuted)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    ConstrainedBox(constraints: BoxConstraints(maxWidth: widget.spec.width * (widget.spec.width < 360 ? 0.34 : 0.40)), child: bpPill64(t, st.badge, toneColor)),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(padH, 12, padH, 20),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1080),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SingleCursorTabBar64(
                              key: ValueKey('bp-tabs-${widget.spec.id}'),
                              style: CursorBarStyle64.capsule,
                              compact: true,
                              height: 36,
                              selectedIndex: _stageIdx,
                              onSelect: (i) => setState(() {
                                _stageIdx = i;
                                _actionCount = 0;
                                _lastActionNote = null;
                              }),
                              items: [for (final s in widget.config.stages) CursorTabItem64(id: s.id, label: s.tabLabel)],
                            ),
                          ),
                          const SizedBox(height: 10),
                          bpCard64(
                            t,
                            key: ValueKey('bp-hero-${widget.spec.id}-${st.id}'),
                            borderColor: toneColor.withValues(alpha: 0.48),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(st.heroIcon, size: 19, color: toneColor),
                                    const SizedBox(width: 8),
                                    Expanded(child: Text(st.heroTitle, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: t.ink, fontFeatures: bpTabular64))),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(st.heroBody, style: TextStyle(fontSize: 12.2, color: t.inkMuted, height: 1.4, fontFeatures: bpTabular64)),
                                if (st.progress != null) ...[
                                  const SizedBox(height: 10),
                                  ClipRRect(borderRadius: BorderRadius.circular(999), child: LinearProgressIndicator(value: st.progress, minHeight: 6, color: toneColor, backgroundColor: t.surfaceSecondary)),
                                  if (st.progressLabel != null) Padding(padding: const EdgeInsets.only(top: 5), child: Text(st.progressLabel!, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: toneColor, fontFeatures: bpTabular64))),
                                ],
                                if (st.actionLabel != null || st.navTarget != null) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      if (st.actionLabel != null)
                                        FilledButton.tonal(
                                          key: ValueKey('bp-act-${widget.spec.id}'),
                                          onPressed: () => _triggerAction(st),
                                          child: Text(
                                            _actionCount > 0 &&
                                                    widget.spec.id ==
                                                        'proxy.bootstrap_transport_health'
                                                ? '原子发布路由快照 #${43 + _actionCount}'
                                                : st.actionLabel!,
                                          ),
                                        ),
                                      if (st.navTarget != null) OutlinedButton(onPressed: () => widget.onNavigate(st.navTarget!), child: Text(st.navLabel ?? '跳转详情')),
                                    ],
                                  ),
                                ],
                                if (_lastActionNote != null) ...[
                                  const SizedBox(height: 8),
                                  DecoratedBox(
                                    key: ValueKey('bp-act-status-${widget.spec.id}'),
                                    decoration: ShapeDecoration(
                                      color: t.accentSoft,
                                      shape: SurfaceScale64.squircle(
                                        9,
                                        side: BorderSide(
                                          color: t.accent.withValues(alpha: 0.4),
                                          width: t.borderWidth,
                                        ),
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      child: Text(
                                        '演示回执 #$_actionCount · $_lastActionNote',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: t.onAccentSoft,
                                          fontFeatures: bpTabular64,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (preview != null) ...[const SizedBox(height: 10), preview],
                          const SizedBox(height: 10),
                          LayoutBuilder(
                            builder: (_, box) {
                              final cols = box.maxWidth >= 600 ? 4 : 2;
                              final w = (box.maxWidth - 8.0 * (cols - 1)) / cols;
                              return Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final k in st.kpis)
                                    SizedBox(
                                      width: w,
                                      child: DecoratedBox(
                                        decoration: ShapeDecoration(color: t.surface, shape: SurfaceScale64.squircle(12, side: BorderSide(color: t.cardHairline, width: t.borderWidth))),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(k.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: t.inkMuted)),
                                              const SizedBox(height: 3),
                                              FittedBox(
                                                fit: BoxFit.scaleDown,
                                                alignment: Alignment.centerLeft,
                                                child: NumberFlow64(
                                                  text: _applyDynamicCounters(k.$2),
                                                  numericValue: k.$2 == '#42'
                                                      ? (42 + _actionCount).toDouble()
                                                      : k.$3,
                                                  throttle: Duration.zero,
                                                  style: TextStyle(
                                                    fontSize: 14.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: ensureContrast64(
                                                      bpToneColor64(t, k.$4),
                                                      t.surface,
                                                      minRatio: t.highContrast ? 7.0 : 4.6,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 10),
                          bpCard64(
                            t,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final (i, it) in st.rows.indexed)
                                  Padding(
                                    padding: EdgeInsets.only(bottom: i == st.rows.length - 1 ? 0 : 7),
                                    child: DecoratedBox(
                                      decoration: ShapeDecoration(
                                        color: it.$6 ? t.accentSoft : t.surfaceSecondary,
                                        shape: SurfaceScale64.squircle(12, side: BorderSide(color: it.$6 ? bpToneColor64(t, it.$4).withValues(alpha: 0.5) : t.cardHairline, width: t.borderWidth)),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Icon(it.$5, size: 17, color: bpToneColor64(t, it.$4)),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(_applyDynamicCounters(it.$1), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t.ink, decoration: it.$7 ? TextDecoration.lineThrough : null, fontFeatures: bpTabular64)),
                                                  const SizedBox(height: 2),
                                                  Text(_applyDynamicCounters(it.$2), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: t.inkMuted, height: 1.32, fontFeatures: bpTabular64)),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            ConstrainedBox(
                                              constraints: const BoxConstraints(maxWidth: 112),
                                              child: bpPill64(t, it.$3, bpToneColor64(t, it.$4)),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget bpCard64(PureLiveTokens64 t, {required Widget child, Color? borderColor, Key? key}) {
  final showRim = t.isDark && !t.highContrast && t.materiality != MaterialityTier64.solidContrast;
  final shape = SurfaceScale64.squircle(SurfaceScale64.card, side: BorderSide(color: borderColor ?? t.cardHairline, width: borderColor == null ? t.borderWidth : 1.15));
  final inner = Padding(padding: const EdgeInsets.all(13), child: child);
  return DecoratedBox(
    key: key,
    decoration: ShapeDecoration(shape: shape, shadows: t.isDark ? const [] : t.softShadows),
    child: Material(
      color: t.surface,
      surfaceTintColor: Colors.transparent,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: showRim ? Stack(fit: StackFit.passthrough, children: [inner, Positioned(left: 0, right: 0, top: 0, height: 1, child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: t.topSpecularRim))))]) : inner,
    ),
  );
}

Widget bpPill64(PureLiveTokens64 t, String text, Color tone) {
  final bg = Color.alphaBlend(tone.withValues(alpha: t.isDark ? 0.22 : 0.11), t.surfaceSecondary);
  final fg = ensureContrast64(tone, bg, minRatio: t.highContrast ? 7.0 : 4.6);
  return DecoratedBox(
    decoration: ShapeDecoration(color: bg, shape: SurfaceScale64.squircle(9, side: BorderSide(color: tone.withValues(alpha: 0.34), width: 0.75))),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg, fontFeatures: bpTabular64)),
    ),
  );
}
