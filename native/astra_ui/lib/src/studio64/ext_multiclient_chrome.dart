import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../design64/liquid_glass_surface64.dart';
import '../design64/number_flow64.dart';
import '../design64/single_cursor_bar_64.dart';
import '../design64/tokens_64.dart';
import '../media_icons.dart';
import '../tokens/surface_scale.dart';
import 'framework.dart' show SurfaceSpec64;

/// Phase 4 Layer-2 Extension Pack: Multi-Client Flagship Chrome covering
/// macOS Desktop (`#364`/`#328`), Desktop System Tray & Wayland CSD (`#359`/`#283`/`#347`),
/// Foldable Hinge & iOS Dynamic Island Safe Areas, and Live-Room Level-1 Quick
/// Switcher + 150% Volume Boost + Multi-View Carousel (`#365`/`#349`/`#352`).
Widget? buildExtMultiClientChrome64(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  return switch (spec.id) {
    'client.macos_window' => _MacosWindowChrome64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'client.desktop_tray' => _DesktopTrayChrome64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'client.fold_ios_safe' => _FoldIosSafeChrome64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'client.room_quick_switch' => _RoomQuickSwitch64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    _ => null,
  };
}

// ---------------------------------------------------------------------------
// Shared Chrome Primitives (file-private)
// ---------------------------------------------------------------------------

class _ClientScaffold extends StatelessWidget {
  const _ClientScaffold({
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

class _ClientCard extends StatelessWidget {
  const _ClientCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = SurfaceScale64.card,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final showRim =
        tokens.isDark &&
        !tokens.highContrast &&
        tokens.materiality != MaterialityTier64.solidContrast;
    final shape = SurfaceScale64.squircle(
      radius,
      side: BorderSide(
        color: tokens.cardHairline,
        width: tokens.borderWidth,
      ),
    );
    final body = Padding(padding: padding, child: child);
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
                  body,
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
            : body,
      ),
    );
  }
}

class _ClientPill extends StatelessWidget {
  const _ClientPill({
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
// 1. client.macos_window — Issues #364 & #328
// ---------------------------------------------------------------------------

class _MacosWindowChrome64 extends StatefulWidget {
  const _MacosWindowChrome64({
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
  State<_MacosWindowChrome64> createState() => _MacosWindowChrome64State();
}

class _MacosWindowChrome64State extends State<_MacosWindowChrome64> {
  int _activeNav = 0;
  bool _sidebarOpen = true;
  bool _showSafeGuide = true;
  bool _cmdPaletteOpen = false;
  bool _highlightShortcuts = false;
  int _refreshCount = 1;

  static const _destinations = [
    (key: '⌘1', label: '关注', icon: AstraIcons.heart, count: '18'),
    (key: '⌘2', label: '热门', icon: AstraIcons.hot, count: ''),
    (key: '⌘3', label: '分区', icon: AstraIcons.area, count: ''),
    (key: '⌘4', label: '录制', icon: AstraIcons.record, count: '2'),
    (key: '⌘5', label: '多画面', icon: AstraIcons.grid, count: ''),
  ];

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _MacosWindowChrome64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    _activeNav = 0;
    _sidebarOpen = true;
    _showSafeGuide = true;
    _cmdPaletteOpen = false;
    _highlightShortcuts = false;
    _refreshCount = 1;
    switch (stage) {
      case 'search':
        _cmdPaletteOpen = true;
      case 'shortcuts':
        _highlightShortcuts = true;
        _activeNav = 1;
        _refreshCount = 3;
      case 'sidebar':
        _sidebarOpen = false;
        _activeNav = 2;
    }
  }

  void _triggerShortcut(String combo) {
    setState(() {
      switch (combo) {
        case '⌘K':
          _cmdPaletteOpen = !_cmdPaletteOpen;
        case '⌘R':
          _refreshCount++;
        case '⌘1':
          _activeNav = 0;
        case '⌘2':
          _activeNav = 1;
        case '⌘3':
          _activeNav = 2;
        case '⌘4':
          _activeNav = 3;
      }
    });
    widget.onToast('已触发 macOS 快捷键 $combo');
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final current = _destinations[_activeNav];

    return _ClientScaffold(
      spec: widget.spec,
      title: 'macOS 桌面旗舰窗口框架',
      subtitle: 'Issue #364 / #328 · 78px 交通灯避让 · 一体化拖曳栏 · 磨砂侧栏',
      onBack: widget.onBack,
      trailing: const _ClientPill(
        label: '#364 · #328',
        icon: Icons.laptop_mac_rounded,
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final showSide = _sidebarOpen && box.maxWidth >= 560;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Interactive macOS Window Frame
              _ClientCard(
                padding: EdgeInsets.zero,
                radius: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Unified Draggable Titlebar (height 46)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.surfaceSecondary,
                        border: Border(
                          bottom: BorderSide(
                            color: tokens.hairline,
                            width: tokens.borderWidth,
                          ),
                        ),
                      ),
                      child: SizedBox(
                        height: 46,
                        child: Row(
                          children: [
                            // Exact 78px Traffic-Light Safe Inset
                            Container(
                              key: const ValueKey('macos-traffic-inset'),
                              width: 78,
                              height: 46,
                              padding: const EdgeInsets.only(left: 14),
                              decoration: _showSafeGuide
                                  ? BoxDecoration(
                                      color: tokens.warning.withValues(
                                        alpha: 0.12,
                                      ),
                                      border: Border(
                                        right: BorderSide(
                                          color: tokens.warning.withValues(
                                            alpha: 0.65,
                                          ),
                                          width: 1,
                                        ),
                                      ),
                                    )
                                  : null,
                              child: const Row(
                                children: [
                                  _TrafficLightDot(Color(0xFFFF5F56)),
                                  SizedBox(width: 7),
                                  _TrafficLightDot(Color(0xFFFFBD2E)),
                                  SizedBox(width: 7),
                                  _TrafficLightDot(Color(0xFF27C93F)),
                                ],
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('macos-sidebar-toggle'),
                              tooltip: '切换侧栏',
                              onPressed: () =>
                                  setState(() => _sidebarOpen = !_sidebarOpen),
                              icon: Icon(
                                Icons.view_sidebar_outlined,
                                size: 18,
                                color: tokens.inkMuted,
                              ),
                            ),
                            // Compact Search Capsule + subtle drag affordance
                            Expanded(
                              child: InkWell(
                                key: const ValueKey('macos-search-capsule'),
                                customBorder: SurfaceScale64.squircle(12),
                                onTap: () => _triggerShortcut('⌘K'),
                                child: Container(
                                  height: 30,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  decoration: ShapeDecoration(
                                    color: tokens.surface,
                                    shape: SurfaceScale64.squircle(
                                      12,
                                      side: BorderSide(
                                        color: tokens.cardHairline,
                                        width: tokens.borderWidth,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        AstraIcons.search,
                                        size: 14,
                                        color: tokens.inkSubtle,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          '搜索主播、房间或粘贴链接',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: tokens.inkMuted,
                                          ),
                                        ),
                                      ),
                                      if (box.maxWidth >= 380)
                                        _Keycap('⌘K'),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (box.maxWidth >= 420)
                              Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.drag_handle_rounded,
                                      size: 16,
                                      color: tokens.inkSubtle,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '可拖曳标题区',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: tokens.inkSubtle,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    // Compact horizontal switcher when narrow
                    if (!showSide)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                        child: Row(
                          children: [
                            for (int i = 0; i < _destinations.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  label: Text(_destinations[i].label),
                                  selected: _activeNav == i,
                                  onSelected: (_) =>
                                      setState(() => _activeNav = i),
                                ),
                              ),
                          ],
                        ),
                      ),
                    // Main Window Split: Frosted Sidebar + Stage
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (showSide)
                          SizedBox(
                            width: 192,
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: LiquidGlassSurface64(
                                borderRadius: 16,
                                useSquircle: true,
                                frost: 0.6,
                                tintColor: tokens.surfaceSecondary,
                                borderColor: tokens.cardHairline,
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (int i = 0;
                                          i < _destinations.length;
                                          i++)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 4,
                                          ),
                                          child: Material(
                                            color: _activeNav == i
                                                ? tokens.accentSoft
                                                : Colors.transparent,
                                            shape: SurfaceScale64.squircle(10),
                                            child: InkWell(
                                              key: ValueKey('macos-nav-$i'),
                                              customBorder:
                                                  SurfaceScale64.squircle(10),
                                              onTap: () => setState(
                                                () => _activeNav = i,
                                              ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 8,
                                                ),
                                                child: Row(
                                                  children: [
                                                    Icon(
                                                      _destinations[i].icon,
                                                      size: 16,
                                                      color: _activeNav == i
                                                          ? tokens.accent
                                                          : tokens.inkMuted,
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Text(
                                                        _destinations[i].label,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          fontWeight:
                                                              _activeNav == i
                                                                  ? FontWeight
                                                                      .w700
                                                                  : FontWeight
                                                                      .w500,
                                                          color: _activeNav == i
                                                              ? tokens
                                                                  .onAccentSoft
                                                              : tokens.ink,
                                                        ),
                                                      ),
                                                    ),
                                                    if (_destinations[i]
                                                        .count
                                                        .isNotEmpty)
                                                      Text(
                                                        _destinations[i].count,
                                                        style: TextStyle(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color:
                                                              tokens.inkMuted,
                                                          fontFeatures: const [
                                                            ui.FontFeature
                                                                .tabularFigures(),
                                                          ],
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
                                ),
                              ),
                            ),
                          ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          current.icon,
                                          size: 18,
                                          color: tokens.accent,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          '${current.label} · 桌面主舞台',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: tokens.ink,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '已刷新 ',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: tokens.inkMuted,
                                          ),
                                        ),
                                        NumberFlow64(
                                          key: const ValueKey(
                                            'macos-refresh-count',
                                          ),
                                          text: '$_refreshCount 次',
                                          numericValue:
                                              _refreshCount.toDouble(),
                                          throttle: Duration.zero,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: tokens.accent,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                if (_cmdPaletteOpen) ...[
                                  DecoratedBox(
                                    key: const ValueKey('macos-cmd-palette'),
                                    decoration: ShapeDecoration(
                                      color: tokens.surfaceElevated,
                                      shape: SurfaceScale64.squircle(
                                        12,
                                        side: BorderSide(
                                          color: tokens.accent.withValues(
                                            alpha: 0.45,
                                          ),
                                          width: 1.0,
                                        ),
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.bolt_rounded,
                                            size: 16,
                                            color: tokens.accent,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              '快速命令面板已展开（⌘K）· 输入房间号或直达设置',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: tokens.ink,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            constraints:
                                                const BoxConstraints.tightFor(
                                              width: 30,
                                              height: 30,
                                            ),
                                            padding: EdgeInsets.zero,
                                            onPressed: () => setState(
                                              () => _cmdPaletteOpen = false,
                                            ),
                                            icon: Icon(
                                              Icons.close_rounded,
                                              size: 16,
                                              color: tokens.inkMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                ],
                                Text(
                                  'AppKit 原生全尺寸内容视图（NSWindowStyleMaskFullSizeContentView）在左上角保留精确 78px 交通灯安全区，侧栏与搜索胶囊互不遮挡。',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: tokens.inkMuted,
                                    height: 1.45,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    FilterChip(
                                      key: const ValueKey(
                                        'macos-safe-guide-toggle',
                                      ),
                                      label: const Text('78px 避让标尺'),
                                      selected: _showSafeGuide,
                                      onSelected: (v) =>
                                          setState(() => _showSafeGuide = v),
                                    ),
                                    _ClientPill(
                                      label: _sidebarOpen
                                          ? '侧栏展开中'
                                          : '侧栏已折叠',
                                      icon: Icons.view_sidebar_outlined,
                                    ),
                                    const _ClientPill(
                                      label: 'CI Apple Workflow 覆盖',
                                      icon: Icons.verified_outlined,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // macOS Keyboard Shortcut HUD
              _ClientCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'macOS 全局快捷键 HUD（点按体验）',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.ink,
                            ),
                          ),
                        ),
                        if (_highlightShortcuts) ...[
                          const SizedBox(width: 6),
                          const _ClientPill(
                            label: 'HUD 聚焦态',
                            icon: Icons.keyboard_command_key_rounded,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (combo, desc) in const [
                          ('⌘K', '快速搜索'),
                          ('⌘R', '刷新订阅'),
                          ('⌘1', '关注'),
                          ('⌘2', '热门'),
                          ('⌘3', '分区'),
                          ('⌘4', '录制'),
                        ])
                          ActionChip(
                            key: ValueKey('macos-key-$combo'),
                            backgroundColor: _highlightShortcuts
                                ? tokens.accentSoft
                                : tokens.surfaceSecondary,
                            shape: SurfaceScale64.squircle(
                              10,
                              side: BorderSide(
                                color: _highlightShortcuts
                                    ? tokens.accent
                                    : tokens.cardHairline,
                                width: _highlightShortcuts
                                    ? 1.2
                                    : tokens.borderWidth,
                              ),
                            ),
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _Keycap(combo),
                                const SizedBox(width: 6),
                                Text(
                                  desc,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: tokens.ink,
                                  ),
                                ),
                              ],
                            ),
                            onPressed: () => _triggerShortcut(combo),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TrafficLightDot extends StatelessWidget {
  const _TrafficLightDot(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 11,
    height: 11,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.black26, width: 0.5),
    ),
  );
}

class _Keycap extends StatelessWidget {
  const _Keycap(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tokens.surface,
        shape: SurfaceScale64.squircle(
          5,
          side: BorderSide(color: tokens.cardHairline, width: 0.8),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: tokens.ink,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. client.desktop_tray — Issues #359, #283, #347
// ---------------------------------------------------------------------------

enum _TrayState {
  normal('常规在线'),
  recording('正在录制 2 路'),
  muted('全部静音');

  const _TrayState(this.label);
  final String label;
}

class _DesktopTrayChrome64 extends StatefulWidget {
  const _DesktopTrayChrome64({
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
  State<_DesktopTrayChrome64> createState() => _DesktopTrayChrome64State();
}

class _DesktopTrayChrome64State extends State<_DesktopTrayChrome64> {
  _TrayState _trayState = _TrayState.normal;
  bool _waylandSingleBar = true;
  int _cursorCountdown = 3;
  bool _quitConfirmPending = false;

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _DesktopTrayChrome64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    _trayState = _TrayState.normal;
    _waylandSingleBar = true;
    _cursorCountdown = 3;
    _quitConfirmPending = false;
    switch (stage) {
      case 'recording':
        _trayState = _TrayState.recording;
      case 'muted':
        _trayState = _TrayState.muted;
      case 'autohide':
        _cursorCountdown = 0;
      case 'wayland':
        _waylandSingleBar = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final muted = _trayState == _TrayState.muted;
    final recording = _trayState == _TrayState.recording;

    return _ClientScaffold(
      spec: widget.spec,
      title: '桌面系统托盘与窗口铬件审计',
      subtitle: 'Issue #359 多尺寸托盘 · #283 Wayland 单标题栏 · #347 全屏指针隐藏',
      onBack: widget.onBack,
      trailing: _ClientPill(
        label: _trayState.label,
        icon: recording
            ? Icons.fiber_manual_record_rounded
            : muted
            ? Icons.volume_off_rounded
            : Icons.desktop_windows_rounded,
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 720;

          final trayAuditCard = _ClientCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '托盘图标多尺寸清晰度验证（#359）',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final st in _TrayState.values)
                      ChoiceChip(
                        key: ValueKey('tray-state-${st.name}'),
                        label: Text(st.label),
                        selected: _trayState == st,
                        onSelected: (_) => setState(() => _trayState = st),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                // Multi-resolution preview strip on dark taskbar canvas
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: const Color(0xFF0E121B),
                    shape: SurfaceScale64.squircle(
                      14,
                      side: const BorderSide(
                        color: Color(0xFF282F40),
                        width: 0.8,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      children: [
                        for (final px in const [16.0, 24.0, 48.0, 80.0])
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CustomPaint(
                                size: Size.square(px),
                                painter: _TrayGlyphPainter64(
                                  accent: const Color(0xFF4F8BFF),
                                  recording: recording,
                                  muted: muted,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${px.round()}px',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFAEB8C9),
                                  fontFeatures: [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Interactive Desktop Tray Popup Menu
                Text(
                  '交互式托盘右键菜单',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Material(
                  color: tokens.surfaceSecondary,
                  surfaceTintColor: Colors.transparent,
                  shape: SurfaceScale64.squircle(
                    14,
                    side: BorderSide(
                      color: tokens.cardHairline,
                      width: tokens.borderWidth,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      _TrayMenuTile(
                        key: const ValueKey('tray-menu-open'),
                        icon: Icons.open_in_new_rounded,
                        label: '打开主窗口',
                        onTap: () => widget.onToast('已唤起 PureLive 主窗口'),
                      ),
                      _TrayMenuTile(
                        key: const ValueKey('tray-menu-rec'),
                        icon: Icons.fiber_manual_record_rounded,
                        iconColor: recording ? tokens.liveDot : tokens.inkMuted,
                        label: recording ? '正在录制 2 路（点击暂停）' : '录制已暂停（点击恢复）',
                        onTap: () => setState(
                          () => _trayState = recording
                              ? _TrayState.normal
                              : _TrayState.recording,
                        ),
                      ),
                      _TrayMenuTile(
                        key: const ValueKey('tray-menu-mute'),
                        icon: muted
                            ? Icons.volume_up_rounded
                            : Icons.volume_off_rounded,
                        label: muted ? '取消全部静音' : '静音全部',
                        onTap: () => setState(
                          () => _trayState = muted
                              ? _TrayState.normal
                              : _TrayState.muted,
                        ),
                      ),
                      Divider(
                        height: 1,
                        thickness: tokens.borderWidth,
                        color: tokens.hairline,
                      ),
                      _TrayMenuTile(
                        key: const ValueKey('tray-menu-quit'),
                        icon: Icons.power_settings_new_rounded,
                        iconColor: tokens.danger,
                        label: recording
                            ? '退出 PureLive（有 2 路录制进行中 · 需确认）'
                            : '退出 PureLive（干净释放 FFI）',
                        onTap: () {
                          if (recording) {
                            setState(() => _quitConfirmPending = true);
                            widget.onToast('检测到 2 路录制正在进行，请确认安全封尾后退出');
                          } else {
                            widget.onToast('已触发干净退出流程（ExitCode 0）');
                          }
                        },
                      ),
                      if (_quitConfirmPending && recording)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                          child: DecoratedBox(
                            key: const ValueKey('tray-quit-confirm-bar'),
                            decoration: ShapeDecoration(
                              color: tokens.danger.withValues(alpha: 0.14),
                              shape: SurfaceScale64.squircle(
                                10,
                                side: BorderSide(
                                  color: tokens.danger.withValues(alpha: 0.45),
                                ),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    '仍有 2 路活跃录制，确定停止并原子封尾退出？',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.ink,
                                    ),
                                  ),
                                  OutlinedButton(
                                    onPressed: () => setState(
                                      () => _quitConfirmPending = false,
                                    ),
                                    child: const Text('继续录制'),
                                  ),
                                  FilledButton.tonal(
                                    onPressed: () {
                                      setState(() {
                                        _quitConfirmPending = false;
                                        _trayState = _TrayState.normal;
                                      });
                                      widget.onToast('已完成 .part->.ts 封尾并干净退出（ExitCode 0）');
                                    },
                                    child: const Text('封尾并退出'),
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

          final waylandAndCursorCard = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Wayland CSD Single-Titlebar Anti-Duplication (#283)
              _ClientCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Wayland CSD 单标题栏防重（#283）',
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
                        _ClientPill(
                          label: _waylandSingleBar ? '单栏合并' : '旧版双栏对照',
                          background: (_waylandSingleBar
                                  ? tokens.success
                                  : tokens.danger)
                              .withValues(alpha: 0.16),
                          foreground: ensureContrast64(
                            _waylandSingleBar ? tokens.success : tokens.danger,
                            tokens.surface,
                            minRatio: 4.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    DecoratedBox(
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
                      child: Column(
                        children: [
                          if (!_waylandSingleBar)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.danger.withValues(alpha: 0.14),
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(11),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    size: 14,
                                    color: tokens.danger,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '系统冗余 SSD 标题栏（已消除）',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: tokens.danger,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.window_rounded,
                                  size: 15,
                                  color: tokens.accent,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'PureLive Astra · CSD 统一标题栏',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.ink,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.minimize_rounded,
                                  size: 14,
                                  color: tokens.inkMuted,
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  Icons.crop_square_rounded,
                                  size: 13,
                                  color: tokens.inkMuted,
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  Icons.close_rounded,
                                  size: 14,
                                  color: tokens.inkMuted,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      key: const ValueKey('tray-wayland-csd-switch'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: _waylandSingleBar,
                      onChanged: (v) => setState(() => _waylandSingleBar = v),
                      title: Text(
                        '启用 GTK/Wayland CSD 去重修饰',
                        style: TextStyle(fontSize: 12.5, color: tokens.ink),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Fullscreen Cursor Auto-Hide Countdown Pill (#347)
              _ClientCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '全屏鼠标指针自动隐藏（#347）',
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
                        _ClientPill(
                          label: _cursorCountdown == 0 ? '指针已隐藏' : '静止倒计时',
                          icon: _cursorCountdown == 0
                              ? Icons.visibility_off_outlined
                              : Icons.mouse_outlined,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    DecoratedBox(
                      decoration: ShapeDecoration(
                        color: const Color(0xFF0D111A),
                        shape: SurfaceScale64.squircle(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Icon(
                              _cursorCountdown == 0
                                  ? Icons.tv_rounded
                                  : Icons.near_me_rounded,
                              size: 20,
                              color: _cursorCountdown == 0
                                  ? const Color(0xFF64D69A)
                                  : const Color(0xFF82B3FF),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _cursorCountdown == 0
                                  ? const Text(
                                      '沉浸全屏中 · 鼠标指针与控制条均已自动隐藏',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: Color(0xFFF2F4F8),
                                      ),
                                    )
                                  : Row(
                                      children: [
                                        const Text(
                                          '无操作隐藏倒计时 ',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            color: Color(0xFFAEB8C9),
                                          ),
                                        ),
                                        NumberFlow64(
                                          key: const ValueKey(
                                            'cursor-countdown-flow',
                                          ),
                                          text: '${_cursorCountdown}s',
                                          numericValue:
                                              _cursorCountdown.toDouble(),
                                          throttle: Duration.zero,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF82B3FF),
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonal(
                          key: const ValueKey('cursor-step-down'),
                          onPressed: () => setState(
                            () => _cursorCountdown =
                                math.max(0, _cursorCountdown - 1),
                          ),
                          child: const Text('步进 -1s'),
                        ),
                        OutlinedButton(
                          key: const ValueKey('cursor-wake-reset'),
                          onPressed: () => setState(() => _cursorCountdown = 3),
                          child: const Text('模拟移动鼠标（重置 3s）'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );

          if (!wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                trayAuditCard,
                const SizedBox(height: 12),
                waylandAndCursorCard,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: trayAuditCard),
              const SizedBox(width: 14),
              Expanded(child: waylandAndCursorCard),
            ],
          );
        },
      ),
    );
  }
}

class _TrayMenuTile extends StatelessWidget {
  const _TrayMenuTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 17, color: iconColor ?? tokens.inkMuted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: tokens.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrayGlyphPainter64 extends CustomPainter {
  const _TrayGlyphPainter64({
    required this.accent,
    required this.recording,
    required this.muted,
  });

  final Color accent;
  final bool recording;
  final bool muted;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final rect = Offset.zero & size;
    final bgRRect = RRect.fromRectAndRadius(rect, Radius.circular(s * 0.24));
    canvas.drawRRect(
      bgRRect,
      Paint()..color = muted ? const Color(0xFF3E4659) : accent,
    );

    // Crisp minimal play-aperture triangle
    final play = Path()
      ..moveTo(s * 0.37, s * 0.27)
      ..lineTo(s * 0.72, s * 0.50)
      ..lineTo(s * 0.37, s * 0.73)
      ..close();
    canvas.drawPath(play, Paint()..color = Colors.white);

    if (muted) {
      final slash = Paint()
        ..color = const Color(0xFFFFB74D)
        ..strokeWidth = math.max(1.4, s * 0.09)
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(s * 0.18, s * 0.18),
        Offset(s * 0.82, s * 0.82),
        slash,
      );
    } else if (recording) {
      final r = math.max(2.6, s * 0.18);
      final center = Offset(s - r * 0.85, r * 0.85);
      canvas.drawCircle(center, r * 1.28, Paint()..color = const Color(0xFF0E121B));
      canvas.drawCircle(center, r, Paint()..color = const Color(0xFFFF4D57));
    }
  }

  @override
  bool shouldRepaint(covariant _TrayGlyphPainter64 oldDelegate) =>
      oldDelegate.accent != accent ||
      oldDelegate.recording != recording ||
      oldDelegate.muted != muted;
}

// ---------------------------------------------------------------------------
// 3. client.fold_ios_safe — Foldable Hinge Crease-Avoidance & iOS Safe Area
// ---------------------------------------------------------------------------

class _FoldIosSafeChrome64 extends StatefulWidget {
  const _FoldIosSafeChrome64({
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
  State<_FoldIosSafeChrome64> createState() => _FoldIosSafeChrome64State();
}

class _FoldIosSafeChrome64State extends State<_FoldIosSafeChrome64> {
  late int _modeIndex; // 0 = Fold hinge, 1 = iOS Dynamic Island
  bool _iosLandscape = false;
  bool _foldTabletop = false;
  bool _showGuides = true;

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _FoldIosSafeChrome64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    switch (stage) {
      case 'hinge':
        _modeIndex = 0;
        _foldTabletop = true;
        _iosLandscape = false;
        _showGuides = true;
      case 'island':
        _modeIndex = 1;
        _iosLandscape = true;
        _foldTabletop = false;
        _showGuides = true;
      default:
        _modeIndex = widget.spec.profile == 'ios' ? 1 : 0;
        _foldTabletop = false;
        _iosLandscape = false;
        _showGuides = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final isFold = _modeIndex == 0;

    return _ClientScaffold(
      spec: widget.spec,
      title: '折叠屏铰链避让与 iOS 安全区',
      subtitle: 'Hinge Crease 隔离双栏 · 灵动岛横竖屏避让 · 底部 Home Indicator',
      onBack: widget.onBack,
      trailing: _ClientPill(
        label: isFold ? 'Fold 铰链模式' : 'iOS 灵动岛',
        icon: isFold ? Icons.tablet_android_rounded : Icons.phone_iphone_rounded,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ClientCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleCursorTabBar64(
                    key: const ValueKey('fold-ios-mode-tabs'),
                    style: CursorBarStyle64.capsule,
                    selectedIndex: _modeIndex,
                    items: const [
                      CursorTabItem64(id: 'fold', label: '折叠屏展开态 (铰链避让双栏)'),
                      CursorTabItem64(id: 'ios', label: 'iPhone 灵动岛横竖屏安全区'),
                    ],
                    onSelect: (i) => setState(() => _modeIndex = i),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilterChip(
                      key: const ValueKey('safe-guides-toggle'),
                      label: const Text('显示安全区标尺'),
                      selected: _showGuides,
                      onSelected: (v) => setState(() => _showGuides = v),
                    ),
                    if (isFold)
                      ChoiceChip(
                        key: const ValueKey('fold-posture-toggle'),
                        label: Text(
                          _foldTabletop ? '半折悬停态（上视频/下互动）' : '完全展开态（左右双栏）',
                        ),
                        selected: _foldTabletop,
                        onSelected: (v) => setState(() => _foldTabletop = v),
                      )
                    else
                      ChoiceChip(
                        key: const ValueKey('ios-orientation-toggle'),
                        label: Text(_iosLandscape ? '横屏 Landscape' : '竖屏 Portrait'),
                        selected: _iosLandscape,
                        onSelected: (v) => setState(() => _iosLandscape = v),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _ClientCard(
            child: isFold
                ? _buildFoldMock(context, tokens)
                : _buildIosMock(context, tokens),
          ),
        ],
      ),
    );
  }

  Widget _buildFoldMock(BuildContext context, PureLiveTokens64 tokens) {
    final videoPane = _SafeVideoCanvas(
      title: '山野阿澈 · 日照金山航拍',
      subtitle: '1080P60 · 铰链左侧独立视频区',
      badge: '视频安全区',
    );
    final chatPane = _SafeChatCanvas(
      title: '实时聊天与互动',
      note: '严禁跨越中间 24dp 铰链折痕渲染文字或按钮',
    );
    final hingeBand = Container(
      key: const ValueKey('fold-hinge-band'),
      width: _foldTabletop ? double.infinity : 24,
      height: _foldTabletop ? 24 : 240,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _showGuides
            ? tokens.warning.withValues(alpha: 0.20)
            : tokens.hairline.withValues(alpha: 0.35),
        border: Border.all(
          color: _showGuides
              ? tokens.warning.withValues(alpha: 0.72)
              : tokens.hairline,
          width: 0.9,
        ),
      ),
      child: RotatedBox(
        quarterTurns: _foldTabletop ? 0 : 1,
        child: Text(
          '铰链避让 24dp',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: _showGuides ? tokens.warning : tokens.inkSubtle,
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, box) {
        final stackFold = _foldTabletop || box.maxWidth < 420;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (stackFold) ...[
              SizedBox(height: 150, child: videoPane),
              const SizedBox(height: 6),
              hingeBand,
              const SizedBox(height: 6),
              chatPane,
            ] else
              SizedBox(
                height: 240,
                child: Row(
                  children: [
                    Expanded(child: videoPane),
                    hingeBand,
                    Expanded(child: chatPane),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildIosMock(BuildContext context, PureLiveTokens64 tokens) {
    final islandPill = Container(
      width: _iosLandscape ? 26 : 86,
      height: _iosLandscape ? 86 : 24,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white24, width: 0.6),
      ),
    );

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: _iosLandscape ? 580 : 320,
        ),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: tokens.canvas,
            shape: SurfaceScale64.squircle(
              26,
              side: BorderSide(color: tokens.cardHairline, width: 1.4),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: _iosLandscape
                ? Row(
                    children: [
                      // Left Dynamic Island safe inset band
                      Container(
                        key: const ValueKey('ios-island-band'),
                        width: 48,
                        height: 200,
                        alignment: Alignment.center,
                        decoration: _showGuides
                            ? BoxDecoration(
                                color: tokens.accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: tokens.accent.withValues(alpha: 0.5),
                                ),
                              )
                            : null,
                        child: islandPill,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: SizedBox(
                          height: 200,
                          child: _SafeVideoCanvas(
                            title: '横屏全屏直播 · 已避让左侧灵动岛 54dp',
                            subtitle: '返回键与弹幕均落在安全视口内',
                            badge: 'Landscape SafeArea',
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        key: const ValueKey('ios-island-band'),
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        decoration: _showGuides
                            ? BoxDecoration(
                                color: tokens.accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: tokens.accent.withValues(alpha: 0.5),
                                ),
                              )
                            : null,
                        child: Column(
                          children: [
                            islandPill,
                            if (_showGuides) ...[
                              const SizedBox(height: 3),
                              Text(
                                '灵动岛顶部安全区 59dp',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.accent,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      const SizedBox(
                        height: 132,
                        width: double.infinity,
                        child: _SafeVideoCanvas(
                          title: '竖屏直播舞台',
                          subtitle: '顶部安全区与底部指示条零重叠',
                          badge: 'Portrait SafeArea',
                        ),
                      ),
                      const SizedBox(height: 8),
                      const _SafeChatCanvas(
                        title: '弹幕与聊天安全流',
                        note: '底部胶囊避让 Home Indicator',
                      ),
                      const SizedBox(height: 8),
                      Container(
                        key: const ValueKey('ios-home-indicator-band'),
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        decoration: _showGuides
                            ? BoxDecoration(
                                color: tokens.success.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: tokens.success.withValues(alpha: 0.5),
                                ),
                              )
                            : null,
                        child: Column(
                          children: [
                            if (_showGuides)
                              Text(
                                'Home Indicator 34dp 安全净空',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.success,
                                ),
                              ),
                            const SizedBox(height: 4),
                            Container(
                              width: 96,
                              height: 4,
                              decoration: BoxDecoration(
                                color: tokens.inkMuted,
                                borderRadius: BorderRadius.circular(999),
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
    );
  }
}

class _SafeVideoCanvas extends StatelessWidget {
  const _SafeVideoCanvas({
    required this.title,
    required this.subtitle,
    required this.badge,
  });

  final String title;
  final String subtitle;
  final String badge;

  @override
  Widget build(BuildContext context) {
    return ClipPath(
      clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(14)),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF121A2F), Color(0xFF213A6E), Color(0xFF151C2B)],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xA810141D),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white24, width: 0.5),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  child: Text(
                    badge,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFFCBD5E8),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SafeChatCanvas extends StatelessWidget {
  const _SafeChatCanvas({
    required this.title,
    required this.note,
  });

  final String title;
  final String note;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tokens.surfaceSecondary,
        shape: SurfaceScale64.squircle(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: tokens.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: tokens.inkMuted),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. client.room_quick_switch — Issues #365, #349, #352
// ---------------------------------------------------------------------------

@immutable
class _FollowedLiveHost {
  const _FollowedLiveHost({
    required this.id,
    required this.host,
    required this.title,
    required this.platform,
    required this.viewers,
    required this.color,
  });

  final String id;
  final String host;
  final String title;
  final String platform;
  final String viewers;
  final Color color;
}

class _RoomQuickSwitch64 extends StatefulWidget {
  const _RoomQuickSwitch64({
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
  State<_RoomQuickSwitch64> createState() => _RoomQuickSwitch64State();
}

class _RoomQuickSwitch64State extends State<_RoomQuickSwitch64> {
  static const _hosts = [
    _FollowedLiveHost(
      id: 'h1',
      host: '山野阿澈',
      title: '风起雪山，等日照金山',
      platform: '哔哩哔哩',
      viewers: '18.6万',
      color: Color(0xFF235BC6),
    ),
    _FollowedLiveHost(
      id: 'h2',
      host: '林间的风',
      title: '海滨公路日落骑行',
      platform: '虎牙',
      viewers: '9.4万',
      color: Color(0xFF0E8A78),
    ),
    _FollowedLiveHost(
      id: 'h3',
      host: '深夜食堂',
      title: '炭火烤串与手打拉面',
      platform: '斗鱼',
      viewers: '6.2万',
      color: Color(0xFFC47A16),
    ),
    _FollowedLiveHost(
      id: 'h4',
      host: 'KaelLive',
      title: 'Tokyo Night Walk 4K60',
      platform: 'Twitch',
      viewers: '12.1万',
      color: Color(0xFF7B57C9),
    ),
  ];

  int _activeHost = 0;
  late bool _drawerOpen;
  late double _volume;
  bool _muted = false;
  bool _carouselActive = true;
  int _carouselIntervalSec = 30;

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _RoomQuickSwitch64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  double _lastNonZeroVolume = 100.0;

  void _toggleMute() {
    setState(() {
      if (_muted) {
        _muted = false;
        if (_volume <= 0) {
          _volume = _lastNonZeroVolume > 0 ? _lastNonZeroVolume : 100.0;
        }
      } else {
        if (_volume > 0) _lastNonZeroVolume = _volume;
        _muted = true;
      }
    });
  }

  void _applyStage(String stage) {
    _muted = false;
    _lastNonZeroVolume = 100.0;
    switch (stage) {
      case 'boost150':
        _activeHost = 0;
        _drawerOpen = widget.spec.wide;
        _volume = 150.0;
        _carouselActive = false;
        _carouselIntervalSec = 30;
      case 'carousel':
        _activeHost = 1;
        _drawerOpen = true;
        _volume = 100.0;
        _carouselActive = true;
        _carouselIntervalSec = 15;
      case 'drawer':
        _activeHost = 0;
        _drawerOpen = true;
        _volume = 100.0;
        _carouselActive = false;
        _carouselIntervalSec = 30;
      default:
        _activeHost = 0;
        _drawerOpen = widget.spec.wide;
        _volume = 100.0;
        _carouselActive = false;
        _carouselIntervalSec = 30;
    }
  }

  void _selectHost(int idx) {
    setState(() => _activeHost = idx);
    widget.onToast('已切换直播间：${_hosts[idx].host} (${_hosts[idx].platform})');
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final current = _hosts[_activeHost];
    final effectiveVol = _muted ? 0 : _volume.round();
    final isBoost = !_muted && effectiveVol > 100;

    return _ClientScaffold(
      spec: widget.spec,
      title: '直播间一级快切与音量超额增益',
      subtitle: 'Issue #365 一级菜单切换直播间 · #349 150% 超额增益 · #352 自动轮播',
      onBack: widget.onBack,
      trailing: const _ClientPill(
        label: '#365 · #349 · #352',
        icon: AstraIcons.switchRoom,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Live Room Stage with Primary Level-1 Toolbar & overVideo HUD
          ClipPath(
            clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(18)),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.alphaBlend(
                      current.color.withValues(alpha: 0.45),
                      const Color(0xFF0A0D14),
                    ),
                    const Color(0xFF101522),
                    const Color(0xFF080A10),
                  ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top overVideo HUD: Active Room + Auto-Carousel Pill (#352)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        LiquidGlassSurface64(
                          borderRadius: 14,
                          useSquircle: true,
                          overVideo: true,
                          tintColor: const Color(0xE8121620),
                          borderColor: const Color(0x33FFFFFF),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFFF4D57),
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Color(0x99FF4D57),
                                        blurRadius: 3,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    '${current.host} · ${current.platform} · ${current.viewers}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                      fontFeatures: [
                                        ui.FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Issue #352 Multi-view auto-carousel timer pill
                        InkWell(
                          key: const ValueKey('room-carousel-pill'),
                          customBorder: SurfaceScale64.squircle(14),
                          onTap: () => setState(
                            () => _carouselActive = !_carouselActive,
                          ),
                          child: LiquidGlassSurface64(
                            borderRadius: 14,
                            useSquircle: true,
                            overVideo: true,
                            tintColor: const Color(0xE8121620),
                            borderColor: _carouselActive
                                ? const Color(0x6682B3FF)
                                : const Color(0x33FFFFFF),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _carouselActive
                                        ? Icons.autorenew_rounded
                                        : Icons.pause_circle_outline_rounded,
                                    size: 14,
                                    color: _carouselActive
                                        ? const Color(0xFF82B3FF)
                                        : const Color(0xFFAEB8C9),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    _carouselActive
                                        ? '每 ${_carouselIntervalSec}s 自动轮播'
                                        : '轮播已暂停',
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
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      current.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 14),
                    // Primary Level-1 Toolbar putting "切换直播间" directly at Level 1 (#365)
                    LiquidGlassSurface64(
                      borderRadius: 16,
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
                            if (widget.spec.width >= 600 ||
                                widget.spec.stage == 'drawer')
                              FilledButton.tonalIcon(
                                key: const ValueKey('room-primary-switch-btn'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: _drawerOpen
                                      ? const Color(0xFF1E56C5)
                                      : const Color(0x2E82B3FF),
                                  foregroundColor: Colors.white,
                                  shape: SurfaceScale64.squircle(11),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 8,
                                  ),
                                ),
                                onPressed: () =>
                                    setState(() => _drawerOpen = !_drawerOpen),
                                icon: const Icon(
                                  AstraIcons.switchRoom,
                                  size: 16,
                                ),
                                label: const Text('切换直播间'),
                              )
                            else
                              _HudToolbarButton(
                                key: const ValueKey('room-primary-switch-btn'),
                                icon: AstraIcons.switchRoom,
                                label: '更多·切房',
                                onTap: () =>
                                    setState(() => _drawerOpen = !_drawerOpen),
                              ),
                            _HudToolbarButton(
                              icon: AstraIcons.dan,
                              label: '弹幕',
                              onTap: () => widget.onToast('已切换弹幕显示'),
                            ),
                            _HudToolbarButton(
                              icon: AstraIcons.quality,
                              label: '原画',
                              onTap: () => widget.onToast('当前画质：原画 1080P60'),
                            ),
                            _HudToolbarButton(
                              icon: _muted
                                  ? Icons.volume_off_rounded
                                  : AstraIcons.sound,
                              label: '$effectiveVol%',
                              accent: isBoost,
                              onTap: _toggleMute,
                            ),
                            _HudToolbarButton(
                              icon: Icons.skip_next_rounded,
                              label: '下一路',
                              onTap: () => _selectHost(
                                (_activeHost + 1) % _hosts.length,
                              ),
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
          // Inline Quick-Switch Drawer (#365)
          if (_drawerOpen) ...[
            const SizedBox(height: 12),
            _ClientCard(
              key: const ValueKey('room-quick-switch-drawer'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '快速切换直播间 · 已开播关注 (${_hosts.length})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.ink,
                            fontFeatures: const [
                              ui.FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const _ClientPill(label: '一级入口直达'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, box) {
                      final cols = box.maxWidth >= 600 ? 2 : 1;
                      final gap = 8.0;
                      final w = (box.maxWidth - gap * (cols - 1)) / cols;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (int i = 0; i < _hosts.length; i++)
                            SizedBox(
                              width: w,
                              child: Material(
                                color: _activeHost == i
                                    ? tokens.accentSoft
                                    : tokens.surfaceSecondary,
                                shape: SurfaceScale64.squircle(
                                  12,
                                  side: BorderSide(
                                    color: _activeHost == i
                                        ? tokens.accent
                                        : tokens.cardHairline,
                                    width: _activeHost == i
                                        ? 1.4
                                        : tokens.borderWidth,
                                  ),
                                ),
                                child: InkWell(
                                  key: ValueKey('quick-host-${_hosts[i].id}'),
                                  customBorder: SurfaceScale64.squircle(12),
                                  onTap: () => _selectHost(i),
                                  child: Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Row(
                                      children: [
                                        Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            Container(
                                              width: 34,
                                              height: 34,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: _hosts[i].color,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: tokens.cardHairline,
                                                  width: 0.8,
                                                ),
                                              ),
                                              child: Text(
                                                _hosts[i].host.substring(0, 1),
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                            Positioned(
                                              right: -1,
                                              bottom: -1,
                                              child: Container(
                                                width: 9,
                                                height: 9,
                                                decoration: BoxDecoration(
                                                  color: tokens.liveDot,
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: tokens.surface,
                                                    width: 1.5,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                _hosts[i].host,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: _activeHost == i
                                                      ? tokens.onAccentSoft
                                                      : tokens.ink,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                '${_hosts[i].platform} · ${_hosts[i].viewers}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: tokens.inkMuted,
                                                  fontFeatures: const [
                                                    ui.FontFeature
                                                        .tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (_activeHost == i)
                                          Icon(
                                            Icons.graphic_eq_rounded,
                                            size: 18,
                                            color: tokens.accent,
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
            ),
          ],
          const SizedBox(height: 12),
          // Issue #349 Volume % + 150% Over-Boost HUD + #352 Carousel Interval
          LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 680;
              final volumeCard = _ClientCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '音量与 150% 超额增益 HUD（#349）',
                            maxLines: 1,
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
                          key: const ValueKey('room-volume-number'),
                          text: '$effectiveVol%',
                          numericValue: effectiveVol.toDouble(),
                          throttle: Duration.zero,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: _muted
                                ? tokens.inkSubtle
                                : (isBoost ? tokens.warning : tokens.accent),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Slider(
                      key: const ValueKey('room-volume-slider'),
                      value: _muted ? 0 : _volume,
                      min: 0,
                      max: 150,
                      divisions: 30,
                      onChanged: (v) => setState(() {
                        _volume = v;
                        if (v > 0) _lastNonZeroVolume = v;
                        _muted = v == 0;
                      }),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton(
                          key: const ValueKey('vol-mute-btn'),
                          onPressed: _toggleMute,
                          child: Text(_muted ? '取消静音' : '静音'),
                        ),
                        OutlinedButton(
                          key: const ValueKey('vol-100-btn'),
                          onPressed: () => setState(() {
                            _muted = false;
                            _volume = 100;
                          }),
                          child: const Text('100% 标准'),
                        ),
                        FilledButton.tonal(
                          key: const ValueKey('vol-150-btn'),
                          onPressed: () => setState(() {
                            _muted = false;
                            _volume = 150;
                          }),
                          child: const Text('150% 超额增益'),
                        ),
                        if (isBoost)
                          _ClientPill(
                            label: '超额增益 +${effectiveVol - 100}% · 限幅保护',
                            background: tokens.warning.withValues(alpha: 0.18),
                            foreground: ensureContrast64(
                              tokens.warning,
                              tokens.surface,
                              minRatio: 4.5,
                            ),
                            tabular: true,
                          ),
                      ],
                    ),
                  ],
                ),
              );

              final carouselCard = _ClientCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '多画面自动轮播节奏（#352）',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final sec in const [15, 30, 60])
                          ChoiceChip(
                            key: ValueKey('carousel-sec-$sec'),
                            label: Text('每 ${sec}s'),
                            selected: _carouselIntervalSec == sec,
                            onSelected: (_) => setState(() {
                              _carouselIntervalSec = sec;
                              _carouselActive = true;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonalIcon(
                      key: const ValueKey('carousel-next-now'),
                      onPressed: () =>
                          _selectHost((_activeHost + 1) % _hosts.length),
                      icon: const Icon(Icons.skip_next_rounded, size: 17),
                      label: const Text('立即轮播至下一路'),
                    ),
                  ],
                ),
              );

              if (!wide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    volumeCard,
                    const SizedBox(height: 12),
                    carouselCard,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 6, child: volumeCard),
                  const SizedBox(width: 12),
                  Expanded(flex: 4, child: carouselCard),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _HudToolbarButton extends StatelessWidget {
  const _HudToolbarButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      customBorder: SurfaceScale64.squircle(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: accent ? const Color(0xFFFFB74D) : Colors.white,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: accent ? const Color(0xFFFFB74D) : Colors.white,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
