import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../design64/number_flow64.dart';
import '../design64/single_cursor_bar_64.dart';
import '../design64/tokens_64.dart';
import '../tokens/surface_scale.dart';
import 'framework.dart' show SurfaceSpec64;

/// Phase 5 Layer-2 Extension Pack 7: All 35 PureLive Platforms Ecosystem —
/// Badges/Ranks/Medals, Multi-Platform Gifts & Combo Merging, Rich Formats &
/// BiDi/Overflow Stress Lab, and the Full 35-Source Capability Directory.
Widget? buildExtPlatformEcosystem64(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  return switch (spec.id) {
    'platforms.badges_ranks' => _PlatformBadgesRanks64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'platforms.gifts_combos' => _PlatformGiftsCombos64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'platforms.rich_formats' => _PlatformRichFormats64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'platforms.all35_matrix' => _PlatformAll35Matrix64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    _ => null,
  };
}

// ---------------------------------------------------------------------------
// Shared PureLive 6.4 Optical Primitives (file-private)
// ---------------------------------------------------------------------------

class _EcoScaffold extends StatelessWidget {
  const _EcoScaffold({
    required this.spec,
    required this.title,
    required this.subtitle,
    required this.onBack,
    required this.body,
    this.trailing,
  });

  final SurfaceSpec64 spec;
  final String title;
  final String subtitle;
  final VoidCallback onBack;
  final Widget? trailing;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return Material(
      color: tokens.canvas,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final narrow = box.maxWidth < 380;
            final padH = spec.tv ? 24.0 : (narrow ? 12.0 : 18.0);
            return Column(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: tokens.canvas,
                    border: Border(
                      bottom: BorderSide(
                        color: tokens.hairline,
                        width: tokens.borderWidth,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      narrow ? 4 : 8,
                      8,
                      padH,
                      8,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: '返回',
                          onPressed: onBack,
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            size: spec.tv ? 24 : 20,
                            color: tokens.ink,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: spec.tv ? 20 : 16,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.ink,
                                  height: 1.2,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: spec.tv ? 13 : 11.5,
                                  color: tokens.inkMuted,
                                  height: 1.25,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (trailing != null) ...[
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: box.maxWidth * (narrow ? 0.36 : 0.44),
                            ),
                            child: trailing!,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(padH, 14, padH, 24),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: body,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EcoCard extends StatelessWidget {
  const _EcoCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final showRim =
        tokens.isDark &&
        !tokens.highContrast &&
        tokens.materiality != MaterialityTier64.solidContrast;
    final shape = SurfaceScale64.squircle(
      SurfaceScale64.card,
      side: BorderSide(
        color: borderColor ?? tokens.cardHairline,
        width: tokens.borderWidth,
      ),
    );
    final content = Padding(padding: padding, child: child);
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: tokens.isDark ? const [] : tokens.softShadows,
      ),
      child: Material(
        color: tokens.surface,
        surfaceTintColor: Colors.transparent,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: showRim
            ? Stack(
                fit: StackFit.passthrough,
                children: [
                  content,
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 1,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: tokens.topSpecularRim,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : content,
      ),
    );
  }
}

class _EcoPill extends StatelessWidget {
  const _EcoPill({
    required this.label,
    this.icon,
    this.background,
    this.foreground,
    this.tabular = false,
  });

  final String label;
  final IconData? icon;
  final Color? background;
  final Color? foreground;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final bg = background ?? tokens.accentSoft;
    final fg = foreground ?? tokens.onAccentSoft;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: bg,
        shape: SurfaceScale64.squircle(
          8,
          side: BorderSide(color: fg.withValues(alpha: 0.24), width: 0.75),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12.5, color: fg),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: fg,
                  height: 1.2,
                  fontFeatures: tabular
                      ? const [ui.FontFeature.tabularFigures()]
                      : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1. platforms.badges_ranks — Multi-Region Badges, Medals, Ranks & Emotes
// ---------------------------------------------------------------------------

class _PlatformBadgesRanks64 extends StatefulWidget {
  const _PlatformBadgesRanks64({
    required this.spec,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_PlatformBadgesRanks64> createState() => _PlatformBadgesRanks64State();
}

class _PlatformBadgesRanks64State extends State<_PlatformBadgesRanks64> {
  int _region = 0; // 0 domestic, 1 western, 2 krjp
  bool _showUserLevel = true; // PR #331
  bool _unifiedMedal = false; // PR #302

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _PlatformBadgesRanks64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    _showUserLevel = true;
    _unifiedMedal = false;
    _region = switch (stage) {
      'western' => 1,
      'krjp' => 2,
      _ => 0,
    };
  }

  Widget _medalChip(
    PureLiveTokens64 tokens,
    String text,
    String level,
    Color start,
    Color end,
  ) {
    if (_unifiedMedal) {
      return _EcoPill(
        label: '$text $level',
        background: tokens.surfaceElevated,
        foreground: tokens.ink,
        tabular: true,
      );
    }
    return DecoratedBox(
      decoration: ShapeDecoration(
        gradient: LinearGradient(colors: [start, end]),
        shape: SurfaceScale64.squircle(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              level,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: Color(0xE6FFFFFF),
                fontFeatures: [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _platformRow(
    PureLiveTokens64 tokens, {
    required String platform,
    required String user,
    required String userLevel,
    required List<Widget> badges,
    required String sample,
    String? issueRef,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: tokens.surfaceSecondary,
          shape: SurfaceScale64.squircle(
            12,
            side: BorderSide(
              color: tokens.cardHairline,
              width: tokens.borderWidth,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _EcoPill(label: platform),
                  ...badges,
                  if (_showUserLevel)
                    _EcoPill(
                      label: userLevel,
                      background: tokens.surfaceElevated,
                      foreground: tokens.inkMuted,
                      tabular: true,
                    ),
                  Text(
                    user,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                    ),
                  ),
                  if (issueRef != null)
                    Text(
                      issueRef,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: tokens.inkSubtle,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                sample,
                style: TextStyle(
                  fontSize: 12.5,
                  color: tokens.ink,
                  height: 1.38,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final regionTitles = const ['国内大站', '欧美游戏', '韩日全球'];

    return _EcoScaffold(
      spec: widget.spec,
      title: '全平台粉丝牌、贵族等级与表情基线',
      subtitle: 'PR #331 全平台等级 · PR #302 统一粉牌 · 7TV/BTTV 宽幅表情对齐',
      onBack: widget.onBack,
      trailing: _EcoPill(
        label: regionTitles[_region],
        icon: Icons.workspace_premium_outlined,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _EcoCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleCursorTabBar64(
                    key: const ValueKey('badges-region-tabs'),
                    style: CursorBarStyle64.capsule,
                    selectedIndex: _region,
                    items: const [
                      CursorTabItem64(id: 'cn', label: '国内大站'),
                      CursorTabItem64(id: 'west', label: '欧美游戏'),
                      CursorTabItem64(id: 'krjp', label: '韩日全球'),
                    ],
                    onSelect: (i) => setState(() => _region = i),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilterChip(
                      key: const ValueKey('badges-level-toggle'),
                      label: const Text('PR #331 全平台显示用户等级'),
                      selected: _showUserLevel,
                      onSelected: (v) => setState(() => _showUserLevel = v),
                    ),
                    FilterChip(
                      key: const ValueKey('badges-unified-toggle'),
                      label: const Text('PR #302 统一粉丝牌样式'),
                      selected: _unifiedMedal,
                      onSelected: (v) => setState(() => _unifiedMedal = v),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _EcoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_region == 0) ...[
                  _platformRow(
                    tokens,
                    platform: '哔哩哔哩',
                    user: '云海行者',
                    userLevel: 'UL.48',
                    issueRef: '#147',
                    badges: [
                      _medalChip(
                        tokens,
                        '总督',
                        '3',
                        const Color(0xFFB72136),
                        const Color(0xFFE06D3B),
                      ),
                      _medalChip(
                        tokens,
                        '阿澈粉',
                        '20',
                        const Color(0xFF4F5BD5),
                        const Color(0xFF962FBF),
                      ),
                    ],
                    sample: '总督 / 提督 / 舰长 + 20 档双色渐变粉丝牌全链路渲染',
                  ),
                  _platformRow(
                    tokens,
                    platform: '斗鱼',
                    user: '山风客',
                    userLevel: 'Lv.62',
                    issueRef: '#28/#79',
                    badges: [
                      _medalChip(
                        tokens,
                        '超皇',
                        '1',
                        const Color(0xFFC47A16),
                        const Color(0xFF9C4D0E),
                      ),
                      _medalChip(
                        tokens,
                        '钻粉',
                        '18',
                        const Color(0xFF0D8EA0),
                        const Color(0xFF235BC6),
                      ),
                    ],
                    sample: '超皇 / 钻粉 / 贵宾徽章与高对比字体护栏',
                  ),
                  _platformRow(
                    tokens,
                    platform: '虎牙',
                    user: '星野晴',
                    userLevel: 'Lv.39',
                    issueRef: '#146/#156',
                    badges: [
                      _medalChip(
                        tokens,
                        '帝皇',
                        '7',
                        const Color(0xFF7B3EC9),
                        const Color(0xFFC7387B),
                      ),
                      _medalChip(
                        tokens,
                        '虎粉',
                        '16',
                        const Color(0xFF178A5B),
                        const Color(0xFF0D8EA0),
                      ),
                    ],
                    sample: '虎牙贵族等级 + 双色渐变粉丝徽章准确保真',
                  ),
                  _platformRow(
                    tokens,
                    platform: '抖音 · 小红书',
                    user: '青柠笔记',
                    userLevel: 'Lv.24',
                    issueRef: '#192 / PR #301',
                    badges: [
                      _medalChip(
                        tokens,
                        '灯牌',
                        '18',
                        const Color(0xFFE0485A),
                        const Color(0xFF9C27B0),
                      ),
                      _EcoPill(
                        label: '红moji 活动卡',
                        icon: Icons.auto_awesome_rounded,
                      ),
                    ],
                    sample: '抖音粉丝灯牌与小红书系统活动胶囊统一对齐',
                  ),
                ] else if (_region == 1) ...[
                  _platformRow(
                    tokens,
                    platform: 'Twitch',
                    user: 'KaelMod',
                    userLevel: 'Sub 24m',
                    issueRef: '#274/#289',
                    badges: [
                      _EcoPill(
                        label: 'Mod',
                        icon: Icons.shield_rounded,
                        background: const Color(0xFF168A52),
                        foreground: Colors.white,
                      ),
                      _EcoPill(
                        label: 'VIP',
                        background: const Color(0xFFC7387B),
                        foreground: Colors.white,
                      ),
                      _EcoPill(
                        label: 'Founder',
                        background: const Color(0xFF6B46C1),
                        foreground: Colors.white,
                      ),
                    ],
                    sample: '7TV / BTTV / FFZ 宽幅表情基线对齐验证：',
                  ),
                  // Wide-aspect 7TV/BTTV/FFZ inline emote baseline ruler
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: DecoratedBox(
                      key: const ValueKey('badges-7tv-baseline'),
                      decoration: ShapeDecoration(
                        color: tokens.surfaceSecondary,
                        shape: SurfaceScale64.squircle(
                          12,
                          side: BorderSide(
                            color: tokens.accent.withValues(alpha: 0.4),
                            width: 1.0,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(11),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '7TV 宽幅基线:',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: tokens.ink,
                              ),
                            ),
                            _EmoteBox(label: '1:1 Pog', width: 28),
                            Text(
                              'Let\'s go',
                              style: TextStyle(fontSize: 13, color: tokens.ink),
                            ),
                            _EmoteBox(label: '2.5:1 WIDEPEEPO', width: 78),
                            _EmoteBox(label: 'FFZ 2:1', width: 52),
                            Text(
                              '零行高错位 (#274/#289)',
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _platformRow(
                    tokens,
                    platform: 'Kick',
                    user: 'NovaKick',
                    userLevel: 'OG',
                    badges: [
                      _EcoPill(
                        label: 'Verified',
                        icon: Icons.verified_rounded,
                        background: const Color(0xFF178A5B),
                        foreground: Colors.white,
                      ),
                      _EcoPill(label: 'Sub 12m'),
                    ],
                    sample: 'Kick Verified / OG 徽章清晰识别，深浅主题高对比',
                  ),
                ] else ...[
                  _platformRow(
                    tokens,
                    platform: 'SOOP',
                    user: 'SeoulRunner',
                    userLevel: '热血粉',
                    badges: [
                      _EcoPill(
                        label: 'Manager',
                        icon: Icons.manage_accounts_rounded,
                        background: const Color(0xFF1E56C5),
                        foreground: Colors.white,
                      ),
                      _EcoPill(
                        label: '星气球 VIP',
                        background: const Color(0xFFD96B16),
                        foreground: Colors.white,
                      ),
                    ],
                    sample: 'SOOP 房管 / 热血粉 / 星气球徽章与韩语同传并行显示',
                  ),
                  _platformRow(
                    tokens,
                    platform: 'CHZZK',
                    user: 'NaverFan',
                    userLevel: '芝士 Lv.12',
                    badges: [
                      _EcoPill(
                        label: 'Naver 认证',
                        background: const Color(0xFF168A52),
                        foreground: Colors.white,
                      ),
                      _EcoPill(label: '芝士会员'),
                    ],
                    sample: 'CHZZK Naver 徽章 + 芝士投喂高亮条',
                  ),
                  _platformRow(
                    tokens,
                    platform: 'YouTube · Niconico',
                    user: 'AkiraLive',
                    userLevel: 'Member 2yr',
                    badges: [
                      _EcoPill(
                        label: 'YT Member',
                        background: const Color(0xFFD0313D),
                        foreground: Colors.white,
                      ),
                      _EcoPill(label: 'Nico 会员'),
                    ],
                    sample: 'ナイスプレイ！YouTube 会员与 Niconico プレミアム 徽章对齐',
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmoteBox extends StatelessWidget {
  const _EmoteBox({required this.label, required this.width});

  final String label;
  final double width;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return Container(
      width: width,
      height: 22,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: tokens.accentSoft,
        shape: SurfaceScale64.squircle(
          6,
          side: BorderSide(
            color: tokens.accent.withValues(alpha: 0.45),
            width: 0.8,
          ),
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          color: tokens.onAccentSoft,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. platforms.gifts_combos — Multi-Platform GiftTier & Combo Merging
// ---------------------------------------------------------------------------

@immutable
class _PlatformGiftEntry {
  const _PlatformGiftEntry({
    required this.platform,
    required this.gift,
    required this.sender,
    required this.tier,
    required this.valueLabel,
    required this.color,
  });

  final String platform;
  final String gift;
  final String sender;
  final String tier; // regular | valuable | premium
  final String valueLabel;
  final Color color;
}

class _PlatformGiftsCombos64 extends StatefulWidget {
  const _PlatformGiftsCombos64({
    required this.spec,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_PlatformGiftsCombos64> createState() => _PlatformGiftsCombos64State();
}

class _PlatformGiftsCombos64State extends State<_PlatformGiftsCombos64> {
  static const _gifts = [
    _PlatformGiftEntry(
      platform: '哔哩哔哩',
      gift: '舰长续费 + 电池礼盒',
      sender: '云海行者',
      tier: 'premium',
      valueLabel: '¥198',
      color: Color(0xFFD0313D),
    ),
    _PlatformGiftEntry(
      platform: '斗鱼 · 抖音',
      gift: '超级火箭 / 抖音嘉年华',
      sender: '星野晴',
      tier: 'premium',
      valueLabel: '¥2,000',
      color: Color(0xFFD96B16),
    ),
    _PlatformGiftEntry(
      platform: 'Twitch',
      gift: 'Cheer 5,000 Bits · Raid 120',
      sender: 'KaelLive',
      tier: 'valuable',
      valueLabel: '\$50 USD',
      color: Color(0xFF7B57C9),
    ),
    _PlatformGiftEntry(
      platform: 'YouTube',
      gift: '7-Tier SuperChat & Sticker',
      sender: 'Sakura',
      tier: 'valuable',
      valueLabel: '¥3,000 JPY',
      color: Color(0xFFC7387B),
    ),
    _PlatformGiftEntry(
      platform: 'SOOP · CHZZK',
      gift: 'SOOP 星气球 ×100 · CHZZK 芝士',
      sender: 'Minho',
      tier: 'valuable',
      valueLabel: '₩50,000',
      color: Color(0xFF168A52),
    ),
    _PlatformGiftEntry(
      platform: 'TikTok · Niconico',
      gift: '玫瑰宝箱 · Nico-Ad 推广点',
      sender: 'Haru',
      tier: 'regular',
      valueLabel: '1,200 pt',
      color: Color(0xFF235BC6),
    ),
  ];

  int _comboCount = 66;
  bool _merged = true;
  String _tierFilter = 'all';

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _PlatformGiftsCombos64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    _tierFilter = 'all';
    switch (stage) {
      case 'burst':
        _comboCount = 520;
        _merged = true;
      case 'unmerged':
        _comboCount = 1;
        _merged = false;
      default:
        _comboCount = 66;
        _merged = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final isBurst = _merged && _comboCount >= 520;
    final visible = _tierFilter == 'all'
        ? _gifts
        : _gifts.where((g) => g.tier == _tierFilter).toList();

    return _EcoScaffold(
      spec: widget.spec,
      title: '多平台礼物分级与连击合并台',
      subtitle: 'GiftTier 三档视觉 · NumberFlow 连击滚轮 · 合并与原始流对照',
      onBack: widget.onBack,
      trailing: _EcoPill(
        label: !_merged
            ? '未合并流'
            : (isBurst ? '爆发 ×$_comboCount' : '连击 ×$_comboCount'),
        icon: isBurst
            ? Icons.local_fire_department_rounded
            : Icons.card_giftcard_rounded,
        background: isBurst
            ? const Color(0xFFD0313D)
            : (!_merged ? tokens.warning.withValues(alpha: 0.2) : null),
        foreground: isBurst
            ? Colors.white
            : (!_merged
                  ? ensureContrast64(tokens.warning, tokens.canvas, minRatio: 4.5)
                  : null),
        tabular: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Spotlight Card: Combo Counter or Unmerged Warning
          _EcoCard(
            borderColor: isBurst
                ? const Color(0xFFD0313D)
                : (!_merged ? tokens.warning : null),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isBurst
                          ? Icons.local_fire_department_rounded
                          : (_merged
                                ? Icons.merge_type_rounded
                                : Icons.format_list_bulleted_rounded),
                      size: 20,
                      color: isBurst ? const Color(0xFFD0313D) : tokens.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        !_merged
                            ? '连击合并已关闭 · 原始逐条刷屏流'
                            : (isBurst
                                  ? '尊享档连击爆发态（防刷屏聚合）'
                                  : '礼物连击合并中 (giftMerge)'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    NumberFlow64(
                      key: const ValueKey('gifts-combo-flow'),
                      text: _merged ? '×$_comboCount' : '6 条未合并',
                      numericValue: (_merged ? _comboCount : 6).toDouble(),
                      throttle: Duration.zero,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: isBurst
                            ? const Color(0xFFD0313D)
                            : tokens.accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final c in const [1, 66, 520])
                      ChoiceChip(
                        key: ValueKey('combo-preset-$c'),
                        label: Text('×$c'),
                        selected: _merged && _comboCount == c,
                        onSelected: (_) => setState(() {
                          _merged = true;
                          _comboCount = c;
                        }),
                      ),
                    FilledButton.tonal(
                      key: const ValueKey('combo-plus-one'),
                      onPressed: () => setState(() {
                        _merged = true;
                        _comboCount++;
                      }),
                      child: const Text('+1 连击'),
                    ),
                    FilterChip(
                      key: const ValueKey('combo-merge-toggle'),
                      label: const Text('合并连击'),
                      selected: _merged,
                      onSelected: (v) => setState(() => _merged = v),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Tier Filter + Multi-Platform Gift Feed
          _EcoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (id, label) in const [
                      ('all', '全部等级'),
                      ('regular', '常规 regular'),
                      ('valuable', '高价值 valuable'),
                      ('premium', '尊享 premium'),
                    ])
                      ChoiceChip(
                        key: ValueKey('gift-tier-$id'),
                        label: Text(label),
                        selected: _tierFilter == id,
                        onSelected: (_) => setState(() => _tierFilter = id),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (!_merged)
                  for (int i = 0; i < 4; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: tokens.surfaceSecondary,
                          shape: SurfaceScale64.squircle(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          child: Row(
                            children: [
                              _EcoPill(
                                label: '原始 #${i + 1}',
                                tabular: true,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '云海行者 送出 电池 ×1（未合并独立行）',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: tokens.ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                for (final g in visible)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: tokens.surfaceSecondary,
                        shape: SurfaceScale64.squircle(
                          12,
                          side: BorderSide(
                            color: g.tier == 'premium'
                                ? g.color.withValues(alpha: 0.55)
                                : tokens.cardHairline,
                            width: g.tier == 'premium'
                                ? 1.2
                                : tokens.borderWidth,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      _EcoPill(
                                        label: g.platform,
                                        background: g.color.withValues(
                                          alpha: tokens.isDark ? 0.25 : 0.14,
                                        ),
                                        foreground: ensureContrast64(
                                          g.color,
                                          tokens.surfaceSecondary,
                                          minRatio: 4.5,
                                        ),
                                      ),
                                      _EcoPill(label: g.tier),
                                      Text(
                                        g.sender,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    g.gift,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            _EcoPill(
                              label: _merged
                                  ? '${g.valueLabel} · ×$_comboCount'
                                  : '${g.valueLabel} · ×1',
                              tabular: true,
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
    );
  }
}

// ---------------------------------------------------------------------------
// 3. platforms.rich_formats — Code, Timestamps, Deletion, BiDi & Overflow Lab
// ---------------------------------------------------------------------------

class _PlatformRichFormats64 extends StatefulWidget {
  const _PlatformRichFormats64({
    required this.spec,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_PlatformRichFormats64> createState() => _PlatformRichFormats64State();
}

class _PlatformRichFormats64State extends State<_PlatformRichFormats64> {
  int _mode = 0; // 0 rich, 1 bidi, 2 overflow
  bool _revealDeleted = false;

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _PlatformRichFormats64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    _revealDeleted = false;
    _mode = switch (stage) {
      'bidi' => 1,
      'overflow' => 2,
      _ => 0,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final modeBadge = switch (_mode) {
      1 => 'BiDi 双向隔离',
      2 => '超长溢出压测',
      _ => '指令与富文本',
    };

    final richCard = _EcoCard(
      key: const ValueKey('rich-main-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '指令代码、时间戳、Niconico 弹幕指令与撤回态',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: 10),
          // Monospace bot commands & clickable timestamps
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final cmd in const [
                '!sr',
                '!uptime',
                '/timeout 600',
                'Room#88421',
                '[ue/big/#FF4444]',
              ])
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tokens.surfaceSecondary,
                    shape: SurfaceScale64.squircle(
                      8,
                      side: BorderSide(
                        color: tokens.cardHairline,
                        width: tokens.borderWidth,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(
                      cmd,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.25,
                        color: tokens.accent,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ActionChip(
                key: const ValueKey('rich-ts-vod'),
                avatar: Icon(
                  Icons.schedule_rounded,
                  size: 15,
                  color: tokens.accent,
                ),
                label: const Text('01:24:35 跳回放'),
                onPressed: () => widget.onToast('已跳转回放时间锚点 01:24:35'),
              ),
              ActionChip(
                key: const ValueKey('rich-ts-rewind'),
                avatar: Icon(
                  Icons.replay_30_rounded,
                  size: 15,
                  color: tokens.accent,
                ),
                label: const Text('-00:30 时移'),
                onPressed: () => widget.onToast('已回看 -00:30 片段'),
              ),
              const _EcoPill(label: '[历史回放] replayed: true'),
            ],
          ),
          const SizedBox(height: 10),
          // ChatKind.deletion tombstone row
          DecoratedBox(
            decoration: ShapeDecoration(
              color: tokens.surfaceSecondary,
              shape: SurfaceScale64.squircle(11),
            ),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Icon(
                    Icons.delete_sweep_outlined,
                    size: 16,
                    color: tokens.inkSubtle,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _revealDeleted
                          ? '已展开撤回原文：spam_bot_99 发送了违规外链（仅房管可见）'
                          : '该条消息已被房管撤回 (ChatKind.deletion)',
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.inkMuted,
                        decoration: _revealDeleted
                            ? TextDecoration.none
                            : TextDecoration.lineThrough,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('rich-deletion-toggle'),
                    onPressed: () =>
                        setState(() => _revealDeleted = !_revealDeleted),
                    child: Text(_revealDeleted ? '收起' : '审计'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    final bidiCard = _EcoCard(
      key: const ValueKey('rich-bidi-card'),
      borderColor: _mode == 1 ? tokens.accent.withValues(alpha: 0.5) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.format_textdirection_r_to_l_rounded,
                size: 18,
                color: tokens.accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'BiDi 双向隔离与多语混排（RTL / CJK / 日文 / Latin）',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Real Flutter Directionality(RTL) isolated block
          Directionality(
            textDirection: TextDirection.rtl,
            child: DecoratedBox(
              key: const ValueKey('rich-bidi-rtl-box'),
              decoration: ShapeDecoration(
                color: tokens.surfaceSecondary,
                shape: SurfaceScale64.squircle(
                  12,
                  side: BorderSide(
                    color: tokens.accent.withValues(alpha: 0.35),
                    width: 1.0,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(11),
                child: Row(
                  children: [
                    _EcoPill(
                      label: 'RTL AR-SA',
                      icon: Icons.format_textdirection_r_to_l_rounded,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'BDI 隔离验证：RTL 右对齐消息流 + 21:09:42 时间戳与 Room#88421 编号零倒序错乱',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: tokens.ink,
                          height: 1.4,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Directionality(
            textDirection: TextDirection.ltr,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: tokens.surfaceSecondary,
                shape: SurfaceScale64.squircle(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(11),
                child: Row(
                  children: [
                    _EcoPill(
                      label: 'LTR CJK/JA',
                      icon: Icons.format_textdirection_l_to_r_rounded,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '同传混排：ライブ配信 1080P60 · 实时译文 PureLive 6.4 · 01:24:35',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: tokens.ink,
                          height: 1.4,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final overflowCard = _EcoCard(
      key: const ValueKey('rich-overflow-card'),
      borderColor: _mode == 2 ? tokens.warning.withValues(alpha: 0.55) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '极端无空格超长串、长 URL 与密集表情墙零溢出压测',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: 10),
          DecoratedBox(
            decoration: ShapeDecoration(
              color: tokens.surfaceSecondary,
              shape: SurfaceScale64.squircle(11),
            ),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww',
                    softWrap: true,
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.ink,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'https://live.example.com/room/88421?utm_source=purelive_64_overflow_stress&token=0123456789abcdef9876543210',
                    softWrap: true,
                    style: TextStyle(
                      fontSize: 11,
                      letterSpacing: 0.2,
                      color: tokens.accent,
                      height: 1.35,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (int i = 0; i < 10; i++)
                        _EmoteBox(label: 'E${i + 1}', width: 32),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    final orderedCards = switch (_mode) {
      1 => [bidiCard, richCard, overflowCard],
      2 => [overflowCard, richCard, bidiCard],
      _ => [richCard, bidiCard, overflowCard],
    };

    return _EcoScaffold(
      spec: widget.spec,
      title: '富文本指令、BiDi 隔离与极端溢出压测',
      subtitle: 'Bot 指令 · 回放时间戳 · 撤回态 · RTL BiDi · 320dp 无空格软换行',
      onBack: widget.onBack,
      trailing: _EcoPill(label: modeBadge, icon: Icons.code_rounded),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _EcoCard(
            padding: const EdgeInsets.all(10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SingleCursorTabBar64(
                key: const ValueKey('rich-mode-tabs'),
                style: CursorBarStyle64.capsule,
                selectedIndex: _mode,
                items: const [
                  CursorTabItem64(id: 'main', label: '指令与富文本'),
                  CursorTabItem64(id: 'bidi', label: 'BiDi 双向隔离'),
                  CursorTabItem64(id: 'overflow', label: '极端溢出压测'),
                ],
                onSelect: (i) => setState(() => _mode = i),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (int i = 0; i < orderedCards.length; i++) ...[
            orderedCards[i],
            if (i < orderedCards.length - 1) const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. platforms.all35_matrix — All 35 Live Sources (18 Domestic + 16 Overseas + IPTV)
// ---------------------------------------------------------------------------

@immutable
class _LiveSourceSpec {
  const _LiveSourceSpec({
    required this.id,
    required this.name,
    required this.group, // domestic | overseas | local
    required this.caps,
  });

  final String id;
  final String name;
  final String group;
  final List<String> caps;
}

class _PlatformAll35Matrix64 extends StatefulWidget {
  const _PlatformAll35Matrix64({
    required this.spec,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_PlatformAll35Matrix64> createState() => _PlatformAll35Matrix64State();
}

class _PlatformAll35Matrix64State extends State<_PlatformAll35Matrix64> {
  static const _all35 = <_LiveSourceSpec>[
    // 18 Domestic direct sources
    _LiveSourceSpec(
      id: 'bilibili',
      name: '哔哩哔哩',
      group: 'domestic',
      caps: ['弹幕', '表情', '礼物/SC', '粉丝牌', '回放', 'HEVC/Raw'],
    ),
    _LiveSourceSpec(
      id: 'douyu',
      name: '斗鱼',
      group: 'domestic',
      caps: ['弹幕', '表情', '礼物/SC', '粉丝牌', '回放', 'HEVC/Raw'],
    ),
    _LiveSourceSpec(
      id: 'huya',
      name: '虎牙',
      group: 'domestic',
      caps: ['弹幕', '表情', '礼物/SC', '粉丝牌', '回放', 'HEVC/Raw'],
    ),
    _LiveSourceSpec(
      id: 'douyin',
      name: '抖音',
      group: 'domestic',
      caps: ['弹幕', '礼物/SC', '粉丝牌', 'HEVC/Raw'],
    ),
    _LiveSourceSpec(
      id: 'kuaishou',
      name: '快手',
      group: 'domestic',
      caps: ['弹幕', '礼物/SC', '粉丝牌'],
    ),
    _LiveSourceSpec(
      id: 'xiaohongshu',
      name: '小红书',
      group: 'domestic',
      caps: ['弹幕', '表情', '礼物/SC'],
    ),
    _LiveSourceSpec(
      id: 'acfun',
      name: 'AcFun',
      group: 'domestic',
      caps: ['弹幕', '表情', '粉丝牌', '回放'],
    ),
    _LiveSourceSpec(
      id: 'cc',
      name: '网易 CC',
      group: 'domestic',
      caps: ['弹幕', '礼物/SC', '回放'],
    ),
    _LiveSourceSpec(
      id: 'weibo',
      name: '微博',
      group: 'domestic',
      caps: ['弹幕', '回放'],
    ),
    _LiveSourceSpec(
      id: 'yy',
      name: 'YY',
      group: 'domestic',
      caps: ['弹幕', '礼物/SC', '粉丝牌'],
    ),
    _LiveSourceSpec(
      id: 'baidulive',
      name: '百度直播',
      group: 'domestic',
      caps: ['弹幕', '回放'],
    ),
    _LiveSourceSpec(
      id: 'inke',
      name: '映客',
      group: 'domestic',
      caps: ['弹幕', '礼物/SC'],
    ),
    _LiveSourceSpec(
      id: 'jdlive',
      name: '京东直播',
      group: 'domestic',
      caps: ['弹幕', '回放'],
    ),
    _LiveSourceSpec(
      id: 'kilakila',
      name: '克拉克拉',
      group: 'domestic',
      caps: ['弹幕', '礼物/SC'],
    ),
    _LiveSourceSpec(
      id: 'kugoulive',
      name: '酷狗直播',
      group: 'domestic',
      caps: ['弹幕', '礼物/SC', '粉丝牌'],
    ),
    _LiveSourceSpec(
      id: 'looklive',
      name: 'LOOK 直播',
      group: 'domestic',
      caps: ['弹幕', '礼物/SC'],
    ),
    _LiveSourceSpec(
      id: 'missevan',
      name: '猫耳 FM',
      group: 'domestic',
      caps: ['弹幕', '礼物/SC', '粉丝牌'],
    ),
    _LiveSourceSpec(
      id: 'sixroom',
      name: '六间房',
      group: 'domestic',
      caps: ['弹幕', '礼物/SC'],
    ),
    // 16 Overseas proxied sources
    _LiveSourceSpec(
      id: 'twitch',
      name: 'Twitch',
      group: 'overseas',
      caps: ['弹幕', '表情', '礼物/SC', '粉丝牌', '回放', 'HEVC/Raw'],
    ),
    _LiveSourceSpec(
      id: 'youtube',
      name: 'YouTube',
      group: 'overseas',
      caps: ['弹幕', '表情', '礼物/SC', '粉丝牌', '回放', 'HEVC/Raw'],
    ),
    _LiveSourceSpec(
      id: 'kick',
      name: 'Kick',
      group: 'overseas',
      caps: ['弹幕', '表情', '粉丝牌', '回放'],
    ),
    _LiveSourceSpec(
      id: 'soop',
      name: 'SOOP',
      group: 'overseas',
      caps: ['弹幕', '表情', '礼物/SC', '粉丝牌', '回放'],
    ),
    _LiveSourceSpec(
      id: 'chzzk',
      name: 'CHZZK',
      group: 'overseas',
      caps: ['弹幕', '表情', '礼物/SC', '粉丝牌', '回放', 'HEVC/Raw'],
    ),
    _LiveSourceSpec(
      id: 'niconico',
      name: 'Niconico',
      group: 'overseas',
      caps: ['弹幕', '礼物/SC', '粉丝牌', '回放'],
    ),
    _LiveSourceSpec(
      id: 'tiktok',
      name: 'TikTok',
      group: 'overseas',
      caps: ['弹幕', '礼物/SC', '粉丝牌'],
    ),
    _LiveSourceSpec(
      id: 'bigo',
      name: 'BIGO LIVE',
      group: 'overseas',
      caps: ['弹幕', '礼物/SC'],
    ),
    _LiveSourceSpec(
      id: '17live',
      name: '17LIVE',
      group: 'overseas',
      caps: ['弹幕', '礼物/SC', '粉丝牌'],
    ),
    _LiveSourceSpec(
      id: 'fc2live',
      name: 'FC2 Live',
      group: 'overseas',
      caps: ['弹幕', '回放'],
    ),
    _LiveSourceSpec(
      id: 'liveme',
      name: 'LiveMe',
      group: 'overseas',
      caps: ['弹幕', '礼物/SC'],
    ),
    _LiveSourceSpec(
      id: 'pandalive',
      name: 'PandaLive',
      group: 'overseas',
      caps: ['弹幕', '礼物/SC'],
    ),
    _LiveSourceSpec(
      id: 'picarto',
      name: 'Picarto',
      group: 'overseas',
      caps: ['弹幕', '回放'],
    ),
    _LiveSourceSpec(
      id: 'showroom',
      name: 'SHOWROOM',
      group: 'overseas',
      caps: ['弹幕', '礼物/SC'],
    ),
    _LiveSourceSpec(
      id: 'steambroadcast',
      name: 'Steam 直播',
      group: 'overseas',
      caps: ['弹幕', 'HEVC/Raw'],
    ),
    _LiveSourceSpec(
      id: 'twitcasting',
      name: 'TwitCasting',
      group: 'overseas',
      caps: ['弹幕', '礼物/SC', '回放'],
    ),
    // 1 IPTV local source
    _LiveSourceSpec(
      id: 'iptv',
      name: 'IPTV',
      group: 'local',
      caps: ['回放', 'HEVC/Raw'],
    ),
  ];

  int _scope = 0; // 0 = all 35, 1 = overseas 16, 2 = domestic 18 + IPTV
  String _capFilter = '全部能力';

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _PlatformAll35Matrix64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    _capFilter = '全部能力';
    _scope = switch (stage) {
      'overseas' => 1,
      'domestic' => 2,
      _ => 0,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final items = _all35.where((s) {
      if (_scope == 1 && s.group != 'overseas') return false;
      if (_scope == 2 && s.group == 'overseas') return false;
      if (_capFilter != '全部能力' && !s.caps.contains(_capFilter)) return false;
      return true;
    }).toList();

    final scopeBadge = switch (_scope) {
      1 => '16 海外代理',
      2 => '18 国内 + IPTV',
      _ => '全部 35 源',
    };

    return _EcoScaffold(
      spec: widget.spec,
      title: '全量 35 直播平台能力矩阵',
      subtitle: '18 国内直连 + 16 海外代理 + IPTV · 点按直达 site.<id>',
      onBack: widget.onBack,
      trailing: _EcoPill(
        label: scopeBadge,
        icon: Icons.public_rounded,
        tabular: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _EcoCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SingleCursorTabBar64(
                        key: const ValueKey('all35-scope-tabs'),
                        style: CursorBarStyle64.capsule,
                        selectedIndex: _scope,
                        items: const [
                          CursorTabItem64(id: 'all', label: '全部 35'),
                          CursorTabItem64(id: 'overseas', label: '海外代理 16'),
                          CursorTabItem64(id: 'domestic', label: '国内+IPTV 19'),
                        ],
                        onSelect: (i) => setState(() => _scope = i),
                      ),
                    ),
                    NumberFlow64(
                      key: const ValueKey('all35-count-flow'),
                      text: '${items.length} 个直播源',
                      numericValue: items.length.toDouble(),
                      throttle: Duration.zero,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: tokens.accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final cap in const [
                      '全部能力',
                      '粉丝牌',
                      '礼物/SC',
                      'HEVC/Raw',
                      '回放',
                    ])
                      ChoiceChip(
                        key: ValueKey('all35-cap-$cap'),
                        label: Text(cap),
                        selected: _capFilter == cap,
                        onSelected: (_) => setState(() => _capFilter = cap),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              final cols = box.maxWidth >= 900
                  ? 3
                  : box.maxWidth >= 560
                  ? 2
                  : 1;
              final gap = 10.0;
              final w = (box.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final site in items)
                    SizedBox(
                      width: w,
                      child: _EcoCard(
                        padding: EdgeInsets.zero,
                        child: InkWell(
                          key: ValueKey('all35-site-${site.id}'),
                          onTap: () {
                            widget.onNavigate('site.${site.id}');
                            widget.onToast('直达平台：${site.name} (site.${site.id})');
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(11),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        site.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.ink,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    _EcoPill(
                                      label: site.group == 'overseas'
                                          ? '代理'
                                          : (site.group == 'local'
                                                ? '本地'
                                                : '直连'),
                                      background: (site.group == 'overseas'
                                              ? tokens.accent
                                              : tokens.success)
                                          .withValues(
                                            alpha: tokens.isDark ? 0.22 : 0.13,
                                          ),
                                      foreground: ensureContrast64(
                                        site.group == 'overseas'
                                            ? tokens.accent
                                            : tokens.success,
                                        tokens.surface,
                                        minRatio: 4.5,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: [
                                    for (final c in site.caps)
                                      DecoratedBox(
                                        decoration: ShapeDecoration(
                                          color: tokens.surfaceSecondary,
                                          shape: SurfaceScale64.squircle(6),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          child: Text(
                                            c,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: tokens.inkMuted,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
