import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../design64/liquid_glass_surface64.dart';
import '../design64/number_flow64.dart';
import '../design64/single_cursor_bar_64.dart';
import '../design64/tokens_64.dart';
import '../media_icons.dart';
import '../room64/panel.dart';
import '../tokens/surface_scale.dart';
import 'framework.dart' show SurfaceSpec64;

/// Phase 5 Layer-2 Extension Pack 6: Portrait Zone 4/5/6 Discussion, Active
/// SuperChat Expiry Ticker Rail, Collapsible Filters/Marks/Blocks & Live-Room
/// Native `vpn` Tool Slot alongside `cap` & `flip`.
Widget? buildExtPortraitDiscussion64(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  return switch (spec.id) {
    'room.zone4_tabs' => _RoomZone4Tabs64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'room.sc_ticker_rail' => _RoomScTickerRail64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'room.discussion_filters' => _RoomDiscussionFilters64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'room.vpn_live_slot' => _RoomVpnLiveSlot64(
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

class _PdScaffold extends StatelessWidget {
  const _PdScaffold({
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
                        constraints: const BoxConstraints(maxWidth: 1080),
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

class _PdCard extends StatelessWidget {
  const _PdCard({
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

class _PdPill extends StatelessWidget {
  const _PdPill({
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
          9,
          side: BorderSide(color: fg.withValues(alpha: 0.24), width: 0.75),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: fg),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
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
// 1. room.zone4_tabs — Portrait Zone 4/5/6 Tabs, Unread SC & Jump-to-Latest
// ---------------------------------------------------------------------------

class _RoomZone4Tabs64 extends StatefulWidget {
  const _RoomZone4Tabs64({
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
  State<_RoomZone4Tabs64> createState() => _RoomZone4Tabs64State();
}

class _RoomZone4Tabs64State extends State<_RoomZone4Tabs64> {
  int _tab = 0;
  int _unreadSc = 3;
  int _unreadMessages = 28;
  bool _compactMode = false;
  bool _leftThumbArc = false;

  static const _tabLabels = ['弹幕列表', '醒目留言', '礼物连击', '同传译文', '本场统计'];

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _RoomZone4Tabs64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    switch (stage) {
      case 'highlights':
        _tab = 1;
        _unreadSc = 5;
        _unreadMessages = 14;
        _compactMode = false;
        _leftThumbArc = false;
      case 'compact':
        _tab = 0;
        _unreadSc = 3;
        _unreadMessages = 28;
        _compactMode = true;
        _leftThumbArc = true;
      default:
        _tab = 0;
        _unreadSc = 3;
        _unreadMessages = 28;
        _compactMode = false;
        _leftThumbArc = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final stagePill = switch (widget.spec.stage) {
      'highlights' => '醒目精选',
      'compact' => '紧凑 320dp',
      _ => 'Zone 4/5/6',
    };

    final messages = switch (_tab) {
      1 => const [
        (
          user: '云端行者',
          badge: '¥500 橙',
          body: '今天雪山光影太绝了，请主播多停留五分钟给远景特写！',
          color: Color(0xFFD96B16),
          time: '04:18',
        ),
        (
          user: '星野千夏',
          badge: '¥100 绿',
          body: '双语字幕翻得很稳，延迟不到两百毫秒',
          color: Color(0xFF178A5B),
          time: '02:05',
        ),
        (
          user: '深蓝咖啡',
          badge: '¥30 蓝',
          body: '打卡打卡，高画质不卡顿',
          color: Color(0xFF235BC6),
          time: '00:52',
        ),
      ],
      2 => const [
        (
          user: '山风入怀',
          badge: '火箭 ×66',
          body: '连击合并中 · 仅占 1 行不刷屏',
          color: Color(0xFFC47A16),
          time: '刚刚',
        ),
        (
          user: '海盐汽水',
          badge: '电池 ×120',
          body: '高价值礼物高亮提醒',
          color: Color(0xFF235BC6),
          time: '12s 前',
        ),
      ],
      3 => const [
        (
          user: '同传 · Kael',
          badge: 'JA -> ZH',
          body: '主播：接下来我们去山顶观景台拍日落。',
          color: Color(0xFF0E8A78),
          time: '165ms',
        ),
        (
          user: '同传 · Kael',
          badge: 'JA -> ZH',
          body: '主播：风有点大，已经切到防风麦了。',
          color: Color(0xFF0E8A78),
          time: '158ms',
        ),
      ],
      4 => const [
        (
          user: '本场互动总览',
          badge: '18.6万 人气',
          body: '实时弹幕 48 条/秒 · 醒目留言 7 条 · 同传命中率 98.4%',
          color: Color(0xFF1E56C5),
          time: '01:36:52',
        ),
      ],
      _ => const [
        (
          user: '山野来信',
          badge: '舰长',
          body: '日照金山出来了，这一帧可以直接当壁纸！',
          color: Color(0xFF235BC6),
          time: '21:08',
        ),
        (
          user: '青柠汽水',
          badge: '粉丝 18',
          body: '6.4 的竖屏讨论区一眼能看到醒目留言和翻译',
          color: Color(0xFF0E8A78),
          time: '21:08',
        ),
        (
          user: '夜航船',
          badge: 'VIP',
          body: '右下角回到底部胶囊很顺手，左手模式也能贴边',
          color: Color(0xFF7B57C9),
          time: '21:09',
        ),
      ],
    };

    return _PdScaffold(
      spec: widget.spec,
      title: '竖屏 Zone 4/5/6 多栏讨论区',
      subtitle: '单游标 5 栏切换 · 未读 SC 滚轮 · 回到最新悬浮胶囊 · 拇指弧线',
      onBack: widget.onBack,
      trailing: _PdPill(
        label: stagePill,
        icon: Icons.forum_outlined,
        tabular: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Zone 4 Header Card
          _PdCard(
            padding: EdgeInsets.all(_compactMode ? 10 : 14),
            borderColor: _tab == 1
                ? tokens.warning.withValues(alpha: 0.45)
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _compactMode ? 'Zone 4 紧凑栏' : 'Zone 4 讨论标签栏',
                      style: TextStyle(
                        fontSize: _compactMode ? 12.5 : 13.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.ink,
                      ),
                    ),
                    DecoratedBox(
                      key: const ValueKey('zone4-unread-sc-badge'),
                      decoration: ShapeDecoration(
                        color: tokens.warning.withValues(
                          alpha: tokens.isDark ? 0.22 : 0.14,
                        ),
                        shape: SurfaceScale64.squircle(9),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.star_rounded,
                              size: 13,
                              color: tokens.warning,
                            ),
                            const SizedBox(width: 3),
                            NumberFlow64(
                              key: const ValueKey('zone4-sc-flow'),
                              text: '$_unreadSc 条未读 SC',
                              numericValue: _unreadSc.toDouble(),
                              throttle: Duration.zero,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: ensureContrast64(
                                  tokens.warning,
                                  tokens.surface,
                                  minRatio: 4.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_tab == 1)
                      _PdPill(
                        label: '醒目留言精选置顶',
                        icon: Icons.auto_awesome_rounded,
                        background: tokens.warning.withValues(alpha: 0.18),
                        foreground: ensureContrast64(
                          tokens.warning,
                          tokens.surface,
                          minRatio: 4.5,
                        ),
                      ),
                  ],
                ),
                SizedBox(height: _compactMode ? 6 : 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleCursorTabBar64(
                    key: const ValueKey('zone4-tab-bar'),
                    style: _compactMode
                        ? CursorBarStyle64.capsule
                        : CursorBarStyle64.underline,
                    compact: _compactMode,
                    height: _compactMode ? 36 : 44,
                    selectedIndex: _tab,
                    items: [
                      CursorTabItem64(id: 'chat', label: _tabLabels[0]),
                      CursorTabItem64(
                        id: 'sc',
                        label: _tabLabels[1],
                        badgeCount: _unreadSc,
                      ),
                      CursorTabItem64(id: 'gift', label: _tabLabels[2]),
                      CursorTabItem64(id: 'tl', label: _tabLabels[3]),
                      CursorTabItem64(id: 'stat', label: _tabLabels[4]),
                    ],
                    onSelect: (index) {
                      setState(() => _tab = index);
                      widget.onToast('已切换至：${_tabLabels[index]}');
                    },
                  ),
                ),
                Divider(
                  height: _compactMode ? 12 : 16,
                  thickness: tokens.borderWidth,
                  color: tokens.hairline,
                ),
                // Live Messages Band + Floating Jump-to-Latest Pill
                Stack(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 44),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final msg in messages)
                            Padding(
                              padding: EdgeInsets.only(
                                bottom: _compactMode ? 6 : 9,
                              ),
                              child: DecoratedBox(
                                decoration: ShapeDecoration(
                                  color: tokens.surfaceSecondary,
                                  shape: SurfaceScale64.squircle(
                                    11,
                                    side: BorderSide(
                                      color: _tab == 1
                                          ? msg.color.withValues(alpha: 0.45)
                                          : tokens.cardHairline,
                                      width: _tab == 1
                                          ? 1.1
                                          : tokens.borderWidth,
                                    ),
                                  ),
                                ),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: _compactMode ? 9 : 11,
                                    vertical: _compactMode ? 6 : 9,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          _PdPill(
                                            label: msg.badge,
                                            background: msg.color.withValues(
                                              alpha: tokens.isDark ? 0.28 : 0.14,
                                            ),
                                            foreground: ensureContrast64(
                                              msg.color,
                                              tokens.surfaceSecondary,
                                              minRatio: 4.5,
                                            ),
                                            tabular: true,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              msg.user,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: tokens.ink,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            msg.time,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: tokens.inkSubtle,
                                              fontFeatures: const [
                                                ui.FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        msg.body,
                                        style: TextStyle(
                                          fontSize: _compactMode ? 12 : 13,
                                          color: tokens.ink,
                                          height: 1.38,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    // Floating Frosted Jump-to-Latest Pill (thumb-arc aligned)
                    if (_unreadMessages > 0)
                      Positioned(
                        left: _leftThumbArc ? 4 : null,
                        right: _leftThumbArc ? null : 4,
                        bottom: 2,
                        child: InkWell(
                          key: const ValueKey('zone4-jump-latest'),
                          customBorder: SurfaceScale64.squircle(18),
                          onTap: () {
                            setState(() => _unreadMessages = 0);
                            widget.onToast('已回到底部最新弹幕');
                          },
                          child: LiquidGlassSurface64(
                            borderRadius: 18,
                            useSquircle: true,
                            frost: 0.65,
                            tintColor: tokens.accentSoft,
                            borderColor: tokens.accent.withValues(alpha: 0.4),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.arrow_downward_rounded,
                                    size: 14,
                                    color: tokens.accent,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '回到最新 ',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.onAccentSoft,
                                    ),
                                  ),
                                  NumberFlow64(
                                    key: const ValueKey('zone4-unread-flow'),
                                    text: '$_unreadMessages 条',
                                    numericValue: _unreadMessages.toDouble(),
                                    throttle: Duration.zero,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.accent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Controls Card
          _PdCard(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  key: const ValueKey('zone4-compact-toggle'),
                  label: const Text('紧凑 320dp 密度'),
                  selected: _compactMode,
                  onSelected: (v) => setState(() => _compactMode = v),
                ),
                FilterChip(
                  key: const ValueKey('zone4-thumb-arc-toggle'),
                  label: Text(_leftThumbArc ? '左手拇指弧线' : '右手拇指弧线'),
                  selected: _leftThumbArc,
                  onSelected: (v) => setState(() => _leftThumbArc = v),
                ),
                FilledButton.tonalIcon(
                  key: const ValueKey('zone4-add-sc'),
                  onPressed: () => setState(() {
                    _unreadSc++;
                    _unreadMessages += 4;
                  }),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('模拟新 SC +1'),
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
// 2. room.sc_ticker_rail — Pinned 7-Tier SuperChat Expiry Ticker Rail
// ---------------------------------------------------------------------------

@immutable
class _ScTickerItem {
  const _ScTickerItem({
    required this.id,
    required this.author,
    required this.cnyAmount,
    required this.cnyValue,
    required this.globalAmount,
    required this.tierLabel,
    required this.color,
    required this.remainingFrac,
    required this.remainingClock,
    required this.body,
  });

  final String id;
  final String author;
  final String cnyAmount;
  final int cnyValue;
  final String globalAmount;
  final String tierLabel;
  final Color color;
  final double remainingFrac;
  final String remainingClock;
  final String body;
}

class _RoomScTickerRail64 extends StatefulWidget {
  const _RoomScTickerRail64({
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
  State<_RoomScTickerRail64> createState() => _RoomScTickerRail64State();
}

class _RoomScTickerRail64State extends State<_RoomScTickerRail64> {
  static const _tiers = [
    _ScTickerItem(
      id: 't7',
      author: '雪山摄影师',
      cnyAmount: '¥2,000',
      cnyValue: 2000,
      globalAmount: '\$100 USD',
      tierLabel: '红档 60m',
      color: Color(0xFFD0313D),
      remainingFrac: 0.88,
      remainingClock: '52:40',
      body: '航拍镜头稳得像电影，麻烦置顶一下今晚的路线坐标，感谢！',
    ),
    _ScTickerItem(
      id: 't6',
      author: '星海漫游',
      cnyAmount: '¥1,000',
      cnyValue: 1000,
      globalAmount: '¥15,000 JPY',
      tierLabel: '粉档 30m',
      color: Color(0xFFC7387B),
      remainingFrac: 0.72,
      remainingClock: '21:36',
      body: '请问这套机位参数和滤镜配置会发在动态里吗？',
    ),
    _ScTickerItem(
      id: 't5',
      author: '北境清风',
      cnyAmount: '¥500',
      cnyValue: 500,
      globalAmount: '₩50,000 KRW',
      tierLabel: '橙档 15m',
      color: Color(0xFFD96B16),
      remainingFrac: 0.64,
      remainingClock: '09:32',
      body: '双语同传很顺畅，海外画质也很稳定',
    ),
    _ScTickerItem(
      id: 't4',
      author: '晚风轻拂',
      cnyAmount: '¥200',
      cnyValue: 200,
      globalAmount: '\$20 USD',
      tierLabel: '黄档 10m',
      color: Color(0xFFC48A0E),
      remainingFrac: 0.51,
      remainingClock: '05:06',
      body: '今晚播到十一点吗？先点个预约',
    ),
    _ScTickerItem(
      id: 't3',
      author: '森系可乐',
      cnyAmount: '¥100',
      cnyValue: 100,
      globalAmount: 'NT\$600 TWD',
      tierLabel: '绿档 5m',
      color: Color(0xFF178A5B),
      remainingFrac: 0.42,
      remainingClock: '02:08',
      body: '新倒计时进度条很克制，不挡视频也不晃眼',
    ),
    _ScTickerItem(
      id: 't2',
      author: '青川一叶',
      cnyAmount: '¥50',
      cnyValue: 50,
      globalAmount: '¥3,000 JPY',
      tierLabel: '青档 2m',
      color: Color(0xFF0D8EA0),
      remainingFrac: 0.35,
      remainingClock: '00:42',
      body: '支持支持！',
    ),
    _ScTickerItem(
      id: 't1',
      author: '初见微光',
      cnyAmount: '¥30',
      cnyValue: 30,
      globalAmount: '₩10,000 KRW',
      tierLabel: '蓝档 1m',
      color: Color(0xFF235BC6),
      remainingFrac: 0.25,
      remainingClock: '00:15',
      body: '前排围观 6.4 新界面',
    ),
  ];

  List<_ScTickerItem> _liveTiers = List<_ScTickerItem>.of(_tiers);
  int? _expandedIndex;
  bool _multiCurrency = false;
  int _extraCount = 0;
  int _extraTotal = 0;

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _RoomScTickerRail64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    _liveTiers = List<_ScTickerItem>.of(_tiers);
    _extraCount = 0;
    _extraTotal = 0;
    switch (stage) {
      case 'expanded':
        _expandedIndex = 0;
        _multiCurrency = false;
      case 'multicurrency':
        _expandedIndex = 2;
        _multiCurrency = true;
      default:
        _expandedIndex = null;
        _multiCurrency = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final totalCount = _liveTiers.length;
    final totalCny = 3880 + _extraTotal;
    final expanded =
        (_expandedIndex != null && _expandedIndex! < _liveTiers.length)
            ? _liveTiers[_expandedIndex!]
            : null;

    final stageLabel = switch (widget.spec.stage) {
      'expanded' => '已展开 ¥2,000',
      'multicurrency' => '全球多币种',
      _ => '7 档倒计时条',
    };

    return _PdScaffold(
      spec: widget.spec,
      title: '置顶醒目留言倒计时轨',
      subtitle: 'Issue #16 / #23 / #207 / #341 · 7 档色彩 · expiresAt 细进度条',
      onBack: widget.onBack,
      trailing: _PdPill(
        label: stageLabel,
        icon: Icons.timer_outlined,
        tabular: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Session Summary + Currency Toggle
          _PdCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NumberFlow64(
                          key: const ValueKey('sc-rail-count'),
                          text: '$totalCount 条生效中',
                          numericValue: totalCount.toDouble(),
                          throttle: Duration.zero,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: tokens.ink,
                          ),
                        ),
                        const SizedBox(width: 10),
                        NumberFlow64(
                          key: const ValueKey('sc-rail-amount'),
                          text: _multiCurrency
                              ? '折合 ¥${totalCny + 1526}'
                              : '¥$totalCny',
                          numericValue: (_multiCurrency
                                  ? totalCny + 1526
                                  : totalCny)
                              .toDouble(),
                          throttle: Duration.zero,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: tokens.accent,
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        FilterChip(
                          key: const ValueKey('sc-multicurrency-toggle'),
                          label: const Text('全球多币种 USD/JPY/KRW/TWD'),
                          selected: _multiCurrency,
                          onSelected: (v) =>
                              setState(() => _multiCurrency = v),
                        ),
                        FilledButton.tonal(
                          key: const ValueKey('sc-simulate-add'),
                          onPressed: () => setState(() {
                            _extraCount++;
                            _extraTotal += 100;
                            _liveTiers.insert(
                              0,
                              _ScTickerItem(
                                id: 'sim_$_extraCount',
                                author: '现场观众 #$_extraCount',
                                cnyAmount: '¥100',
                                cnyValue: 100,
                                globalAmount: '\$15 USD',
                                tierLabel: '绿档 5m',
                                color: const Color(0xFF178A5B),
                                remainingFrac: 1.0,
                                remainingClock: '05:00',
                                body: '实时模拟投喂醒目留言 #$_extraCount，已加入倒计时轨！',
                              ),
                            );
                            _expandedIndex = 0;
                          }),
                          child: const Text('+ ¥100 模拟投喂'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Horizontal Pinned Active SuperChat Expiry Rail
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (int i = 0; i < _liveTiers.length; i++) ...[
                        _ScRailChip(
                          key: ValueKey('sc-chip-${_liveTiers[i].id}'),
                          item: _liveTiers[i],
                          multiCurrency: _multiCurrency,
                          selected: _expandedIndex == i,
                          onTap: () => setState(
                            () => _expandedIndex =
                                _expandedIndex == i ? null : i,
                          ),
                        ),
                        if (i < _liveTiers.length - 1) const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Expanded SuperChat Detail Card (immediately visible on expanded / multicurrency)
          if (expanded != null)
            _PdCard(
              key: const ValueKey('sc-expanded-detail'),
              borderColor: expanded.color.withValues(alpha: 0.65),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: expanded.color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: tokens.cardHairline,
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          expanded.author.substring(0, 1),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              expanded.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: tokens.ink,
                              ),
                            ),
                            Text(
                              '${expanded.tierLabel} · 剩余 ${expanded.remainingClock}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.inkMuted,
                                fontFeatures: const [
                                  ui.FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      _PdPill(
                        label: _multiCurrency
                            ? expanded.globalAmount
                            : expanded.cnyAmount,
                        background: expanded.color,
                        foreground: Colors.white,
                        tabular: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    expanded.body,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: tokens.ink,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: expanded.remainingFrac,
                      minHeight: 3.5,
                      color: expanded.color,
                      backgroundColor: tokens.surfaceSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () =>
                            widget.onToast('已复制 ${expanded.author} 醒目留言'),
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: const Text('复制'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () =>
                            widget.onToast('已标记 ${expanded.author} 为重要观众'),
                        icon: const Icon(Icons.bookmark_add_outlined, size: 15),
                        label: const Text('标记用户'),
                      ),
                      TextButton(
                        onPressed: () => setState(() => _expandedIndex = null),
                        child: const Text('收起'),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else
            _PdCard(
              child: Row(
                children: [
                  Icon(
                    Icons.touch_app_outlined,
                    size: 20,
                    color: tokens.accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '点按上方任意 7 档倒计时胶囊可原地展开完整醒目留言，不中断下方普通弹幕滚动。',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: tokens.inkMuted,
                        height: 1.4,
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

class _ScRailChip extends StatelessWidget {
  const _ScRailChip({
    super.key,
    required this.item,
    required this.multiCurrency,
    required this.selected,
    required this.onTap,
  });

  final _ScTickerItem item;
  final bool multiCurrency;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = SurfaceScale64.squircle(
      12,
      side: BorderSide(
        color: selected ? Colors.white : item.color.withValues(alpha: 0.7),
        width: selected ? 1.8 : 0.9,
      ),
    );
    return Material(
      color: item.color,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 124,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(9, 7, 9, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      multiCurrency ? item.globalAmount : item.cnyAmount,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        fontFeatures: [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: Color(0xE6FFFFFF),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          item.remainingClock,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Color(0xCCFFFFFF),
                            fontFeatures: [ui.FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // Thin live expiry hairline
              SizedBox(
                height: 2.5,
                child: Stack(
                  children: [
                    const ColoredBox(color: Color(0x38000000)),
                    FractionallySizedBox(
                      widthFactor: item.remainingFrac,
                      child: const ColoredBox(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. room.discussion_filters — Filter Pills, Marked Users, Blocks & Room Note
// ---------------------------------------------------------------------------

@immutable
class _FilterMsg {
  const _FilterMsg({
    required this.user,
    required this.category,
    required this.role,
    required this.body,
    required this.marked,
    required this.accent,
  });

  final String user;
  final String category;
  final String role;
  final String body;
  final bool marked;
  final Color accent;
}

class _RoomDiscussionFilters64 extends StatefulWidget {
  const _RoomDiscussionFilters64({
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
  State<_RoomDiscussionFilters64> createState() =>
      _RoomDiscussionFilters64State();
}

class _RoomDiscussionFilters64State extends State<_RoomDiscussionFilters64> {
  static const _filterKinds = ['全部', '醒目留言', '标记大哥', '礼物', '译文', '彩色'];
  static const _allMessages = [
    _FilterMsg(
      user: '林间房管',
      category: '标记大哥',
      role: '已标记 · 房管',
      body: '欢迎新来的朋友，今晚 21:00 准时抽外设！',
      marked: true,
      accent: Color(0xFF1E56C5),
    ),
    _FilterMsg(
      user: '榜一星辰',
      category: '醒目留言',
      role: '已标记 · 榜一',
      body: 'SC ¥200 · 音频增益调到 110% 刚好最舒服',
      marked: true,
      accent: Color(0xFFD96B16),
    ),
    _FilterMsg(
      user: '同传组 · 岚',
      category: '译文',
      role: '已标记 · 同传',
      body: '【译】主播说下一把切日服单排',
      marked: true,
      accent: Color(0xFF0E8A78),
    ),
    _FilterMsg(
      user: '晚风微甜',
      category: '礼物',
      role: '火箭 ×12',
      body: '送出 超级火箭 ×12',
      marked: false,
      accent: Color(0xFFC7387B),
    ),
    _FilterMsg(
      user: '霓虹弹幕',
      category: '彩色',
      role: '彩色弹幕',
      body: '这波操作直接拉满，太秀了！',
      marked: false,
      accent: Color(0xFF7B57C9),
    ),
    _FilterMsg(
      user: 'ad_push_04',
      category: '全部',
      role: '推广消息',
      body: '点击广告外链领福利抽奖链接',
      marked: false,
      accent: Color(0xFF94A3B8),
    ),
  ];

  String _activeFilter = '全部';
  bool _blocksExpanded = false;
  bool _notePinned = true;
  late List<String> _blockKeywords;
  late List<String> _blockUsers;

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _RoomDiscussionFilters64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    _blockKeywords = ['刷屏', '代练', '抽奖链接'];
    _blockUsers = ['spam_bot_99', 'ad_push_04'];
    _notePinned = true;
    switch (stage) {
      case 'marked':
        _activeFilter = '标记大哥';
        _blocksExpanded = false;
      case 'blocks':
        _activeFilter = '全部';
        _blocksExpanded = true;
      default:
        _activeFilter = '全部';
        _blocksExpanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final filtered = _allMessages.where((m) {
      if (_blockUsers.contains(m.user)) return false;
      for (final kw in _blockKeywords) {
        if (kw.isNotEmpty && m.body.contains(kw)) return false;
      }
      if (_activeFilter == '全部') return true;
      if (_activeFilter == '标记大哥') return m.marked;
      return m.category == _activeFilter;
    }).toList();

    final stageBadge = switch (widget.spec.stage) {
      'marked' => '标记高优',
      'blocks' => '屏蔽抽屉展开',
      _ => '筛选与场记',
    };

    return _PdScaffold(
      spec: widget.spec,
      title: '弹幕筛选、标记用户与屏蔽管理',
      subtitle: 'Issue #244 标记大哥 · #320 屏蔽规则抽屉 · #232 置顶场记',
      onBack: widget.onBack,
      trailing: _PdPill(
        label: stageBadge,
        icon: Icons.filter_alt_outlined,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Pinned Room Note (#232)
          _PdCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(
                  Icons.sticky_note_2_outlined,
                  size: 18,
                  color: tokens.accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _notePinned
                        ? '房间场记 (#232)：今晚 21:00 抽外设，推荐画质 1080P60 线路 2'
                        : '房间场记已收起（点击右侧重新置顶）',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.ink,
                    ),
                  ),
                ),
                TextButton(
                  key: const ValueKey('filters-note-toggle'),
                  onPressed: () => setState(() => _notePinned = !_notePinned),
                  child: Text(_notePinned ? '收起' : '置顶'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // 1-Tap Filter Strip + Block Drawer Toggle
          _PdCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '快捷筛选 · ',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: tokens.ink,
                          ),
                        ),
                        NumberFlow64(
                          key: const ValueKey('filters-count-flow'),
                          text: '${filtered.length} 条命中',
                          numericValue: filtered.length.toDouble(),
                          throttle: Duration.zero,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: tokens.accent,
                          ),
                        ),
                      ],
                    ),
                    FilterChip(
                      key: const ValueKey('filters-blocks-toggle'),
                      label: Text(
                        '屏蔽规则 (${_blockKeywords.length + _blockUsers.length})',
                      ),
                      selected: _blocksExpanded,
                      onSelected: (v) => setState(() => _blocksExpanded = v),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final kind in _filterKinds)
                      ChoiceChip(
                        key: ValueKey('filter-pill-$kind'),
                        label: Text(kind),
                        selected: _activeFilter == kind,
                        onSelected: (_) => setState(() => _activeFilter = kind),
                      ),
                  ],
                ),
                // Marked-User Accent Banner (#244)
                if (_activeFilter == '标记大哥') ...[
                  const SizedBox(height: 10),
                  DecoratedBox(
                    key: const ValueKey('filters-marked-banner'),
                    decoration: ShapeDecoration(
                      color: tokens.accentSoft,
                      shape: SurfaceScale64.squircle(
                        11,
                        side: BorderSide(
                          color: tokens.accent.withValues(alpha: 0.45),
                          width: 1.0,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.verified_user_rounded,
                            size: 16,
                            color: tokens.accent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '已标记 3 位关键用户（房管 / 榜一 / 同传）· 自动高亮显示 (#244)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: tokens.onAccentSoft,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                // Collapsible Block Keywords & Users Tray (#320)
                if (_blocksExpanded) ...[
                  const SizedBox(height: 10),
                  DecoratedBox(
                    key: const ValueKey('filters-blocks-tray'),
                    decoration: ShapeDecoration(
                      color: tokens.surfaceSecondary,
                      shape: SurfaceScale64.squircle(
                        12,
                        side: BorderSide(
                          color: tokens.danger.withValues(alpha: 0.35),
                          width: tokens.borderWidth,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.block_rounded,
                                size: 15,
                                color: tokens.danger,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '屏蔽关键词与用户规则抽屉 (#320)',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.ink,
                                  ),
                                ),
                              ),
                              TextButton(
                                key: const ValueKey('filters-add-block'),
                                onPressed: () {
                                  if (!_blockKeywords.contains('广告外链')) {
                                    setState(
                                      () => _blockKeywords.add('广告外链'),
                                    );
                                    widget.onToast('已新增屏蔽词：广告外链');
                                  }
                                },
                                child: const Text('+ 添加规则'),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final kw in _blockKeywords)
                                InputChip(
                                  label: Text('词: $kw'),
                                  onDeleted: () => setState(
                                    () => _blockKeywords.remove(kw),
                                  ),
                                ),
                              for (final u in _blockUsers)
                                InputChip(
                                  label: Text('用户: $u'),
                                  onDeleted: () =>
                                      setState(() => _blockUsers.remove(u)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Filtered Messages Stream
          _PdCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final msg in filtered)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: tokens.surfaceSecondary,
                        shape: SurfaceScale64.squircle(
                          11,
                          side: BorderSide(
                            color: msg.marked
                                ? msg.accent.withValues(alpha: 0.45)
                                : tokens.cardHairline,
                            width: msg.marked ? 1.1 : tokens.borderWidth,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 3,
                              height: 34,
                              decoration: BoxDecoration(
                                color: msg.marked
                                    ? msg.accent
                                    : tokens.hairline,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            const SizedBox(width: 9),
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
                                      Text(
                                        msg.user,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.ink,
                                        ),
                                      ),
                                      _PdPill(
                                        label: msg.role,
                                        background: msg.accent.withValues(
                                          alpha: tokens.isDark ? 0.24 : 0.13,
                                        ),
                                        foreground: ensureContrast64(
                                          msg.accent,
                                          tokens.surfaceSecondary,
                                          minRatio: 4.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    msg.body,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: tokens.ink,
                                    ),
                                  ),
                                ],
                              ),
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
// 4. room.vpn_live_slot — Native `vpn` Tool Slot alongside `cap` & `flip`
// ---------------------------------------------------------------------------

@immutable
class _VpnLiveNode {
  const _VpnLiveNode({
    required this.id,
    required this.name,
    required this.protocol,
    required this.latencyMs,
    required this.throughputMbps,
  });

  final String id;
  final String name;
  final String protocol;
  final int latencyMs;
  final int throughputMbps;
}

class _RoomVpnLiveSlot64 extends StatefulWidget {
  const _RoomVpnLiveSlot64({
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
  State<_RoomVpnLiveSlot64> createState() => _RoomVpnLiveSlot64State();
}

class _RoomVpnLiveSlot64State extends State<_RoomVpnLiveSlot64> {
  static const _nodes = [
    _VpnLiveNode(
      id: 'jp',
      name: 'JP-Tokyo-02',
      protocol: 'VLESS-Reality',
      latencyMs: 38,
      throughputMbps: 168,
    ),
    _VpnLiveNode(
      id: 'sg',
      name: 'SG-Edge-01',
      protocol: 'Hysteria2',
      latencyMs: 44,
      throughputMbps: 142,
    ),
    _VpnLiveNode(
      id: 'hk',
      name: 'HK-BGP-04',
      protocol: 'TUIC v5',
      latencyMs: 29,
      throughputMbps: 185,
    ),
  ];

  int _nodeIdx = 0;
  bool _trayOpen = false;
  bool _domesticDirect = false;

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _RoomVpnLiveSlot64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    switch (stage) {
      case 'tray':
        _nodeIdx = 0;
        _trayOpen = true;
        _domesticDirect = false;
      case 'direct':
        _nodeIdx = 0;
        _trayOpen = false;
        _domesticDirect = true;
      default:
        _nodeIdx = 0;
        _trayOpen = false;
        _domesticDirect = false;
    }
  }

  Widget _vpnChoiceTile(
    BuildContext context, {
    required String title,
    required IconData icon,
    required VoidCallback onTap,
    Key? key,
    String? subtitle,
    bool active = false,
    bool next = false,
  }) {
    final tokens = PureLiveTokens64.of(context);
    final shape = SurfaceScale64.squircle(
      14,
      side: BorderSide(
        color: active
            ? tokens.accent.withValues(alpha: tokens.isDark ? 0.38 : 0.30)
            : tokens.cardHairline.withValues(alpha: 0.72),
        width: tokens.borderWidth,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Material(
        color: active ? tokens.accentSoft : tokens.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: key,
          minTileHeight: 52,
          shape: shape,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          minLeadingWidth: 23,
          horizontalTitleGap: 10,
          leading: Icon(
            icon,
            size: 20,
            color: active ? tokens.accent : tokens.inkMuted,
          ),
          title: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? tokens.onAccentSoft : tokens.ink,
              height: 1.35,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
          subtitle: subtitle == null
              ? null
              : Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.inkMuted,
                    height: 1.3,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
          trailing: next
              ? Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: tokens.inkSubtle,
                )
              : active
              ? Icon(Icons.check_rounded, size: 19, color: tokens.accent)
              : null,
          onTap: onTap,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final node = _nodes[_nodeIdx];

    return _PdScaffold(
      spec: widget.spec,
      title: '直播间原生 vpn 槽位与智能分流',
      subtitle: 'RoomPlan Zones 1/2/3 · vpn 与 cap/flip 同级并排 · 秒级切换',
      onBack: widget.onBack,
      trailing: _PdPill(
        label: _domesticDirect ? '国内直连' : 'VPN ${node.latencyMs}ms',
        icon: _domesticDirect
            ? Icons.bolt_rounded
            : Icons.vpn_lock_rounded,
        background: (_domesticDirect ? tokens.success : tokens.accent)
            .withValues(alpha: tokens.isDark ? 0.24 : 0.14),
        foreground: ensureContrast64(
          _domesticDirect ? tokens.success : tokens.accent,
          tokens.canvas,
          minRatio: 4.5,
        ),
        tabular: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Video Stage with overVideo: true Zone 1/2/3 native slots
          ClipPath(
            clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(18)),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: _domesticDirect
                      ? const [
                          Color(0xFF0C2A24),
                          Color(0xFF13383A),
                          Color(0xFF0B1218),
                        ]
                      : const [
                          Color(0xFF16183A),
                          Color(0xFF282661),
                          Color(0xFF0D101B),
                        ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Zone 1 Header Bar (overVideo: true)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: Color(0xFFFF4D57),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Text(
                              'Twitch · KaelLive',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                        LiquidGlassSurface64(
                          borderRadius: 12,
                          useSquircle: true,
                          overVideo: true,
                          tintColor: const Color(0xE6101521),
                          borderColor: _domesticDirect
                              ? const Color(0x664CD98B)
                              : const Color(0x6682B3FF),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _domesticDirect
                                      ? Icons.bolt_rounded
                                      : Icons.vpn_lock_rounded,
                                  size: 13,
                                  color: _domesticDirect
                                      ? const Color(0xFF64D69A)
                                      : const Color(0xFF82B3FF),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _domesticDirect
                                      ? '国内直连 · 0 代理开销'
                                      : '${node.name} · ${node.latencyMs}ms',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                    fontFeatures: [
                                      ui.FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _domesticDirect
                          ? 'Tokyo Night Walk 4K60（已切直连 · 仅换传输线路不切房）'
                          : 'Tokyo Night Walk 4K60（16 海外平台 sing-box 环回）',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 14),
                    // Zone 2/3 Native RoomPlan Tool Lane (vpn + cap + flip)
                    LiquidGlassSurface64(
                      borderRadius: 15,
                      useSquircle: true,
                      overVideo: true,
                      tintColor: const Color(0xEB131823),
                      borderColor: const Color(0x33FFFFFF),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            FilledButton.tonalIcon(
                              key: const ValueKey('vpn-slot-chip'),
                              style: FilledButton.styleFrom(
                                backgroundColor: _domesticDirect
                                    ? const Color(0x384CD98B)
                                    : (_trayOpen
                                          ? const Color(0xFF1E56C5)
                                          : const Color(0x3382B3FF)),
                                foregroundColor: Colors.white,
                                shape: SurfaceScale64.squircle(11),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 7,
                                ),
                              ),
                              onPressed: () =>
                                  setState(() => _trayOpen = !_trayOpen),
                              icon: Icon(
                                _domesticDirect
                                    ? Icons.bolt_rounded
                                    : Icons.vpn_lock_rounded,
                                size: 15,
                              ),
                              label: Text(
                                _domesticDirect
                                    ? '直连 0ms'
                                    : 'VPN ${node.latencyMs}ms',
                              ),
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white24),
                                shape: SurfaceScale64.squircle(11),
                              ),
                              onPressed: () =>
                                  widget.onNavigate('translation.hud_dual'),
                              icon: const Icon(AstraIcons.captions, size: 15),
                              label: const Text('字幕翻译'),
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white24),
                                shape: SurfaceScale64.squircle(11),
                              ),
                              onPressed: () =>
                                  widget.onNavigate('client.room_quick_switch'),
                              icon: const Icon(AstraIcons.switchRoom, size: 15),
                              label: const Text('切换直播间'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Unified Live-Room `代理节点` Popup Tray (1:1 with Room64 `vpn` panel)
          if (_trayOpen) ...[
            _PdCard(
              key: const ValueKey('vpn-slot-tray'),
              padding: EdgeInsets.zero,
              borderColor: tokens.accent.withValues(alpha: 0.42),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PanelTitle64(
                    '代理节点',
                    close: () => setState(() => _trayOpen = false),
                  ),
                  Divider(
                    height: 1,
                    thickness: tokens.borderWidth,
                    color: tokens.hairline,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _vpnChoiceTile(
                          context,
                          key: const ValueKey('vpn-slot-failover-btn'),
                          title: '断流秒切最优节点',
                          subtitle: _domesticDirect
                              ? '当前 直连'
                              : '当前 ${node.name} · ${node.latencyMs}ms',
                          icon: Icons.flash_on_rounded,
                          onTap: () {
                            setState(() {
                              _domesticDirect = false;
                              _nodeIdx = 2;
                            });
                            widget.onToast('已秒切最优节点：HK-BGP-04 (29ms)');
                          },
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 8, 6, 6),
                          child: Text(
                            '快捷节点',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: tokens.accent,
                            ),
                          ),
                        ),
                        for (int i = 0; i < _nodes.length; i++)
                          _vpnChoiceTile(
                            context,
                            key: ValueKey('vpn-node-${_nodes[i].id}'),
                            title: '${_nodes[i].name} · ${_nodes[i].latencyMs}ms',
                            subtitle:
                                '${_nodes[i].protocol} · ${_nodes[i].throughputMbps} Mbps',
                            icon: Icons.vpn_lock_rounded,
                            active: !_domesticDirect && _nodeIdx == i,
                            onTap: () {
                              setState(() {
                                _domesticDirect = false;
                                _nodeIdx = i;
                              });
                              widget.onToast('已切换节点：${_nodes[i].name}');
                            },
                          ),
                        _vpnChoiceTile(
                          context,
                          key: const ValueKey('vpn-node-direct'),
                          title: '直连',
                          subtitle: '国内平台零代理开销',
                          icon: Icons.bolt_rounded,
                          active: _domesticDirect,
                          onTap: () {
                            setState(() => _domesticDirect = true);
                            widget.onToast('已切换至国内直连');
                          },
                        ),
                        _vpnChoiceTile(
                          context,
                          key: const ValueKey('vpn-slot-open-hub'),
                          title: '完整代理中心与分流规则',
                          icon: Icons.tune_rounded,
                          next: true,
                          onTap: () => widget.onNavigate('proxy.hub'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          // Direct vs Proxy Room Routing Mode Toggle
          _PdCard(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  key: const ValueKey('vpn-mode-overseas'),
                  label: const Text('海外 Twitch（走代理槽位）'),
                  selected: !_domesticDirect,
                  onSelected: (_) => setState(() => _domesticDirect = false),
                ),
                ChoiceChip(
                  key: const ValueKey('vpn-mode-direct'),
                  label: const Text('国内 B站（0 代理直连）'),
                  selected: _domesticDirect,
                  onSelected: (_) => setState(() {
                    _domesticDirect = true;
                    _trayOpen = false;
                  }),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
