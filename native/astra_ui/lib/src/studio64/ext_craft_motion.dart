import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../design64/async_action64.dart';
import '../design64/interaction_64.dart';
import '../design64/liquid_glass_surface64.dart';
import '../design64/motion_64.dart';
import '../design64/number_flow64.dart';
import '../design64/single_cursor_bar_64.dart';
import '../design64/tokens_64.dart';
import '../media_icons.dart';
import '../tokens/surface_scale.dart';
import 'framework.dart' show SurfaceSpec64;

/// Phase 4 Layer-2 Extension Pack: PureLive 6.4 Optical Craft, Liquid Glass,
/// Motion Physics (`ACCEPTANCE.md §03.6`), ZONES Drag Displacement & WCAG Audit.
Widget? buildExtCraftMotion64(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  return switch (spec.id) {
    'craft64.liquid_glass' => _LiquidGlassShowcase64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'craft64.motion_physics' => _MotionPhysicsAudit64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'craft64.dnd_zones' => _DndZonesPhysics64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'craft64.theme_matrix' => _ThemeMatrixAudit64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    _ => null,
  };
}

// ---------------------------------------------------------------------------
// Shared PureLive 6.4 Optical Craft Primitives (file-private)
// ---------------------------------------------------------------------------

class _CraftScaffold extends StatelessWidget {
  const _CraftScaffold({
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

class _CraftCard extends StatelessWidget {
  const _CraftCard({
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.backgroundColor,
    this.borderColor,
    this.forceTopRim,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Color? borderColor;
  final bool? forceTopRim;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final showRim =
        forceTopRim ??
        (tokens.isDark &&
            !tokens.highContrast &&
            tokens.materiality != MaterialityTier64.solidContrast);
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
        color: backgroundColor ?? tokens.surface,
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

class _CraftBadge extends StatelessWidget {
  const _CraftBadge({
    required this.label,
    this.icon,
    this.background,
    this.foreground,
    this.borderColor,
    this.tabular = false,
  });

  final String label;
  final IconData? icon;
  final Color? background;
  final Color? foreground;
  final Color? borderColor;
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
          side: BorderSide(
            color: borderColor ?? fg.withValues(alpha: 0.24),
            width: 0.75,
          ),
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

class _CraftSectionHeader extends StatelessWidget {
  const _CraftSectionHeader({
    required this.title,
    this.trailing,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: tokens.ink,
                letterSpacing: 0.1,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1. craft64.liquid_glass — Tiered Liquid Glass + overVideo + OLED Specular
// ---------------------------------------------------------------------------

class _LiquidGlassShowcase64 extends StatefulWidget {
  const _LiquidGlassShowcase64({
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
  State<_LiquidGlassShowcase64> createState() => _LiquidGlassShowcase64State();
}

class _LiquidGlassShowcase64State extends State<_LiquidGlassShowcase64> {
  late MaterialityTier64 _tier;
  late bool _overVideo;
  double _frost = 0.56;
  int _navSlot = 0;

  static const _tiers = [
    (
      tier: MaterialityTier64.frostedStatic,
      shortLabel: 'Frosted 磨砂',
      desc: '零实时模糊开销，双段光学底色 + 45° 镜面描边',
    ),
    (
      tier: MaterialityTier64.liquidGlass,
      shortLabel: 'Refractive 液态折射',
      desc: 'Impeller GLSL 边缘折射与微色散（Skia/桌面安全降级）',
    ),
    (
      tier: MaterialityTier64.solidContrast,
      shortLabel: 'Ink 墨韵静态',
      desc: '纯色高对比零透明，适配 OLED / 高对比 / 省电模式',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _LiquidGlassShowcase64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    _overVideo = stage == 'overvideo';
    _tier = switch (stage) {
      'ink' => MaterialityTier64.solidContrast,
      'frosted' => MaterialityTier64.frostedStatic,
      _ => MaterialityTier64.liquidGlass,
    };
  }

  int get _tierIndex => _tiers.indexWhere((e) => e.tier == _tier);

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final baseCfg = InteractionConfig64.of(context);
    final effectiveCfg = baseCfg.copyWith(materiality: _tier);
    final tierTokens = PureLiveTokens64.resolve(
      brightness: tokens.isDark ? Brightness.dark : Brightness.light,
      accent: tokens.accent,
      oled: tokens.isOled,
      materiality: _tier,
      highContrast: tokens.highContrast,
      television: widget.spec.tv,
    );

    final resolved = LiquidGlassSurface64.resolveTier(
      enabled: true,
      materiality: _tier,
      highContrast: tokens.highContrast,
      floatingPlayer: false,
      movingWallpaper: false,
      overVideo: _overVideo,
      reducedMotion: baseCfg.reducedMotion,
      tickerEnabled: true,
      routeResting: true,
      allowLiveBackdrop: true,
      shaderFilterSupported: ui.ImageFilter.isShaderFilterSupported,
      shaderReady: ui.ImageFilter.isShaderFilterSupported,
    );

    final resolvedLabel = switch (resolved) {
      LiquidGlassRenderTier64.shader => 'Impeller GLSL 折射',
      LiquidGlassRenderTier64.blur => 'Blur 降级磨砂',
      LiquidGlassRenderTier64.frostedStatic =>
        _overVideo ? '视频保护 · 静态磨砂' : '静态磨砂（零 Blur）',
      LiquidGlassRenderTier64.solid => '纯色高对比',
    };

    // Approximate effective background blend over bright & dark vivid regions.
    final alpha = switch (resolved) {
      LiquidGlassRenderTier64.solid => 1.0,
      LiquidGlassRenderTier64.frostedStatic => _overVideo ? 0.96 : 0.95,
      _ => (tokens.isDark ? 0.62 : 0.70) + 0.20 * _frost,
    }.clamp(0.0, 1.0);
    final overBrightBg = Color.alphaBlend(
      tierTokens.navCapsuleFill.withValues(alpha: alpha),
      const Color(0xFFFF9A62),
    );
    final overDarkBg = Color.alphaBlend(
      tierTokens.navCapsuleFill.withValues(alpha: alpha),
      const Color(0xFF0E1B3D),
    );
    final ratioBright = contrastRatio64(tierTokens.ink, overBrightBg);
    final ratioDark = contrastRatio64(tierTokens.ink, overDarkBg);
    final minRatio = math.min(ratioBright, ratioDark);
    final passesAa = minRatio >= 4.5;

    final oledTokens = PureLiveTokens64.resolve(
      brightness: Brightness.dark,
      oled: true,
      materiality: MaterialityTier64.liquidGlass,
    );

    return _CraftScaffold(
      spec: widget.spec,
      title: '6.4 液态玻璃与光学材质实验室',
      subtitle: '三档材质阶梯 · overVideo 静态保护 · OLED 1px 镜面高光',
      onBack: widget.onBack,
      trailing: _CraftBadge(
        label: resolvedLabel,
        icon: _overVideo ? Icons.shield_outlined : Icons.blur_on_rounded,
        background: _overVideo
            ? tokens.warning.withValues(alpha: tokens.isDark ? 0.22 : 0.14)
            : tokens.accentSoft,
        foreground: _overVideo
            ? ensureContrast64(tokens.warning, tokens.surface, minRatio: 4.5)
            : tokens.onAccentSoft,
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 740;
          final stageCard = _CraftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CraftSectionHeader(
                  title: '材质档位切换（实机组件渲染）',
                  trailing: _CraftBadge(
                    label: '雾度 ${(_frost * 100).round()}%',
                    tabular: true,
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleCursorTabBar64(
                    key: const ValueKey('craft-glass-tier-tabs'),
                    style: CursorBarStyle64.capsule,
                    compact: box.maxWidth < 400,
                    selectedIndex: _tierIndex,
                    items: [
                      for (final item in _tiers)
                        CursorTabItem64(
                          id: item.tier.key,
                          label: item.shortLabel,
                        ),
                    ],
                    onSelect: (index) {
                      setState(() => _tier = _tiers[index].tier);
                      widget.onToast('已切换材质：${_tiers[index].shortLabel}');
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _tiers[_tierIndex].desc,
                  style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
                ),
                const SizedBox(height: 12),
                // Live vivid artwork backdrop with real LiquidGlassSurface64
                ClipPath(
                  clipper: ShapeBorderClipper(
                    shape: SurfaceScale64.squircle(18),
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF102A63),
                            Color(0xFF3E4EB8),
                            Color(0xFFD45D79),
                            Color(0xFFFFA566),
                          ],
                          stops: [0.0, 0.36, 0.72, 1.0],
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: const Color(0xB80E121B),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: Colors.white24,
                                      width: 0.6,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _overVideo
                                              ? Icons.videocam_rounded
                                              : Icons.wallpaper_rounded,
                                          size: 14,
                                          color: _overVideo
                                              ? const Color(0xFFFF6B74)
                                              : Colors.white,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          _overVideo
                                              ? '实时视频层 · overVideo=true'
                                              : '高饱和静态艺术底图',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: const Color(0xB80E121B),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    child: Text(
                                      '渲染路径: $resolvedLabel',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),
                            InteractionConfig64(
                              data: effectiveCfg,
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 440,
                                  ),
                                  child: LiquidGlassSurface64(
                                    key: const ValueKey(
                                      'craft-live-glass-capsule',
                                    ),
                                    borderRadius: 24,
                                    useSquircle: true,
                                    frost: _frost,
                                    overVideo: _overVideo,
                                    tintColor: tierTokens.navCapsuleFill,
                                    borderColor: tierTokens.glassBorder,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 6,
                                      ),
                                      child: Row(
                                        children: [
                                          for (final (i, label, icon) in const [
                                            (0, '关注', AstraIcons.heart),
                                            (1, '热门', AstraIcons.hot),
                                            (2, '分区', AstraIcons.area),
                                            (3, '录制', AstraIcons.record),
                                          ])
                                            Expanded(
                                              child: InkWell(
                                                customBorder:
                                                    SurfaceScale64.squircle(16),
                                                onTap: () => setState(
                                                  () => _navSlot = i,
                                                ),
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    vertical: 6,
                                                  ),
                                                  decoration: ShapeDecoration(
                                                    color: _navSlot == i
                                                        ? tierTokens.accentSoft
                                                        : Colors.transparent,
                                                    shape:
                                                        SurfaceScale64.squircle(
                                                      16,
                                                    ),
                                                  ),
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        icon,
                                                        size: 18,
                                                        color: _navSlot == i
                                                            ? tierTokens.accent
                                                            : tierTokens.inkMuted,
                                                      ),
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        label,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              _navSlot == i
                                                                  ? FontWeight
                                                                      .w700
                                                                  : FontWeight
                                                                      .w500,
                                                          color: _navSlot == i
                                                              ? tierTokens
                                                                  .onAccentSoft
                                                              : tierTokens.ink,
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
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Controls: overVideo switch + frost slider
                Material(
                  color: tokens.surfaceSecondary,
                  surfaceTintColor: Colors.transparent,
                  shape: SurfaceScale64.squircle(12),
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile(
                    key: const ValueKey('craft-glass-overvideo-switch'),
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 2,
                    ),
                    value: _overVideo,
                    onChanged: (v) {
                      setState(() => _overVideo = v);
                      widget.onToast(
                        v
                            ? 'overVideo 已开启：强制降级为静态磨砂，杜绝视频层模糊抖动'
                            : 'overVideo 已关闭：允许静态背景折射/磨砂',
                      );
                    },
                    title: Text(
                      'overVideo 静态保护门禁',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.ink,
                      ),
                    ),
                    subtitle: Text(
                      '视频与小窗上方严禁实时 BackdropFilter，固定切换静态磨砂',
                      style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      '磨砂雾度',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkMuted,
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: _frost,
                        min: 0.2,
                        max: 1.0,
                        onChanged: _tier == MaterialityTier64.solidContrast
                            ? null
                            : (v) => setState(() => _frost = v),
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${(_frost * 100).round()}%',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.accent,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );

          final meterAndOled = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Contrast Readability Meter
              _CraftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _CraftSectionHeader(
                      title: '高饱和底图对比度可读仪',
                      trailing: _CraftBadge(
                        label: passesAa
                            ? (minRatio >= 7.0 ? 'AAA 通过' : 'AA >= 4.5:1')
                            : '需提升不透明度',
                        background: (passesAa ? tokens.success : tokens.danger)
                            .withValues(alpha: tokens.isDark ? 0.2 : 0.12),
                        foreground: ensureContrast64(
                          passesAa ? tokens.success : tokens.danger,
                          tokens.surface,
                          minRatio: 4.5,
                        ),
                      ),
                    ),
                    _ContrastMeterRow(
                      label: '高光暖色区（日落橙）',
                      ratio: ratioBright,
                      swatch: overBrightBg,
                      ink: tierTokens.ink,
                    ),
                    const SizedBox(height: 8),
                    _ContrastMeterRow(
                      label: '暗部深蓝区（夜空蓝）',
                      ratio: ratioDark,
                      swatch: overDarkBg,
                      ink: tierTokens.ink,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // OLED 1px Top Specular Highlight Comparison
              _CraftCard(
                backgroundColor: const Color(0xFF000000),
                borderColor: const Color(0xFF232938),
                forceTopRim: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'OLED 纯黑画布 · 1px 顶部镜面高光对照',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFF4F6FA),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _CraftBadge(
                          label: '#000000',
                          background: const Color(0xFF171B24),
                          foreground: const Color(0xFFAEB8C9),
                          borderColor: const Color(0xFF282E3D),
                          tabular: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, innerBox) {
                        final sideBySide = innerBox.maxWidth >= 340;
                        Widget oledSample({
                          required String label,
                          required String note,
                          required bool withRim,
                        }) {
                          final shape = SurfaceScale64.squircle(
                            14,
                            side: const BorderSide(
                              color: Color(0xFF232938),
                              width: 0.9,
                            ),
                          );
                          return DecoratedBox(
                            decoration: ShapeDecoration(
                              color: const Color(0xFF10131A),
                              shape: shape,
                            ),
                            child: ClipPath(
                              clipper: ShapeBorderClipper(shape: shape),
                              child: Stack(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          label,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFFF4F6FA),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          note,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: Color(0xFFAEB8C9),
                                            height: 1.35,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (withRim)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      top: 0,
                                      height: 1,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: oledTokens.topSpecularRim,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        }

                        final flat = oledSample(
                          label: '无顶部高光',
                          note: '纯黑底上仅靠描边，层次发闷',
                          withRim: false,
                        );
                        final rim = oledSample(
                          label: '6.4 1px topSpecularRim',
                          note: '顶部 18% 白光收边，立体通透',
                          withRim: true,
                        );
                        if (!sideBySide) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [flat, const SizedBox(height: 8), rim],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: flat),
                            const SizedBox(width: 10),
                            Expanded(child: rim),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          );

          if (!wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [stageCard, const SizedBox(height: 12), meterAndOled],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: stageCard),
              const SizedBox(width: 14),
              Expanded(flex: 5, child: meterAndOled),
            ],
          );
        },
      ),
    );
  }
}

class _ContrastMeterRow extends StatelessWidget {
  const _ContrastMeterRow({
    required this.label,
    required this.ratio,
    required this.swatch,
    required this.ink,
  });

  final String label;
  final double ratio;
  final Color swatch;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final fill = (ratio / 12.0).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: swatch,
                shape: SurfaceScale64.squircle(
                  5,
                  side: BorderSide(color: tokens.cardHairline, width: 0.75),
                ),
              ),
              child: Text(
                'Aa',
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: tokens.ink),
              ),
            ),
            Text(
              '${ratio.toStringAsFixed(2)}:1',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: ratio >= 4.5 ? tokens.success : tokens.danger,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: fill,
            minHeight: 5,
            color: ratio >= 4.5 ? tokens.success : tokens.danger,
            backgroundColor: tokens.surfaceSecondary,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 2. craft64.motion_physics — SingleCursor + NumberFlow + Async + Keyframes
// ---------------------------------------------------------------------------

enum _KeyframeStage {
  start('起始 start', 0.0, 0.0, 't = 0ms · 静止预备'),
  mid('中段 mid 45%', 0.45, 2.35, 't = 118ms · 峰值速度继承'),
  settled('落位 settled', 1.0, 0.0, 't = 290ms · 阻尼稳定收敛'),
  cancel('打断取消 cancel', 0.28, -1.65, 't = 95ms -> 反向回弹不瞬跳');

  const _KeyframeStage(this.label, this.progress, this.velocity, this.note);
  final String label;
  final double progress;
  final double velocity;
  final String note;
}

class _MotionPhysicsAudit64 extends StatefulWidget {
  const _MotionPhysicsAudit64({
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
  State<_MotionPhysicsAudit64> createState() => _MotionPhysicsAudit64State();
}

class _MotionPhysicsAudit64State extends State<_MotionPhysicsAudit64> {
  MotionProfile64 _profile = MotionProfile64.spring;
  int _underlineTab = 0;
  int _capsuleTab = 0;
  int _carryCount = 99;
  int _unitIndex = 0;
  bool _simulateError = false;
  AsyncActionState64 _asyncState = AsyncActionState64.idle;
  late _KeyframeStage _keyframe;

  static const _unitSamples = [
    (label: '9,988', value: 9988.0),
    (label: '1.0万', value: 10000.0),
    (label: '12.4万', value: 124000.0),
  ];

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _MotionPhysicsAudit64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    switch (stage) {
      case 'start':
        _profile = MotionProfile64.spring;
        _keyframe = _KeyframeStage.start;
        _underlineTab = 0;
        _capsuleTab = 0;
        _carryCount = 99;
        _unitIndex = 0;
        _simulateError = false;
      case 'mid':
        _profile = MotionProfile64.spring;
        _keyframe = _KeyframeStage.mid;
        _underlineTab = 1;
        _capsuleTab = 1;
        _carryCount = 100;
        _unitIndex = 0;
        _simulateError = false;
      case 'settled':
        _profile = MotionProfile64.crisp;
        _keyframe = _KeyframeStage.settled;
        _underlineTab = 2;
        _capsuleTab = 2;
        _carryCount = 100;
        _unitIndex = 1;
        _simulateError = false;
      case 'cancel':
        _profile = MotionProfile64.spring;
        _keyframe = _KeyframeStage.cancel;
        _underlineTab = 1;
        _capsuleTab = 0;
        _carryCount = 99;
        _unitIndex = 0;
        _simulateError = true;
      default:
        _profile = MotionProfile64.spring;
        _keyframe = _KeyframeStage.settled;
        _underlineTab = 0;
        _capsuleTab = 0;
        _carryCount = 99;
        _unitIndex = 0;
        _simulateError = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final baseCfg = InteractionConfig64.of(context);
    final localCfg = baseCfg.copyWith(
      motionProfile: _profile,
      reducedMotion: baseCfg.reducedMotion || _profile == MotionProfile64.ink,
    );

    final unit = _unitSamples[_unitIndex];
    final stiffness = switch (_profile) {
      MotionProfile64.spring => 430,
      MotionProfile64.crisp => 590,
      MotionProfile64.ink => 0,
    };
    final damping = switch (_profile) {
      MotionProfile64.spring => 0.88,
      MotionProfile64.crisp => 0.92,
      MotionProfile64.ink => 1.0,
    };

    final stageBadge = switch (widget.spec.stage) {
      'start' => '起始 0%',
      'mid' => '中段 45%',
      'cancel' => '打断取消',
      _ => _profile.label,
    };

    return InteractionConfig64(
      data: localCfg,
      child: _CraftScaffold(
        spec: widget.spec,
        title: '6.4 物理动效与关键帧审计台',
        subtitle: 'ACCEPTANCE.md §03.6 · 单游标弹簧 · NumberFlow 进位 · 4态按钮',
        onBack: widget.onBack,
        trailing: _CraftBadge(
          label: stageBadge,
          icon: Icons.animation_rounded,
          tabular: true,
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Motion Profile selector
            _CraftCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '动效档位',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkMuted,
                    ),
                  ),
                  for (final p in MotionProfile64.values)
                    ChoiceChip(
                      key: ValueKey('motion-profile-${p.key}'),
                      label: Text(p.label),
                      selected: _profile == p,
                      onSelected: (_) => setState(() => _profile = p),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= 740;
                final cursorAndNumber = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. SingleCursorTabBar64 (underline + capsule)
                    _CraftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _CraftSectionHeader(
                            title: 'SingleCursorTabBar64 · 单一物理游标',
                          ),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SingleCursorTabBar64(
                              key: const ValueKey('motion-underline-bar'),
                              style: CursorBarStyle64.underline,
                              selectedIndex: _underlineTab,
                              items: const [
                                CursorTabItem64(
                                  id: 'live',
                                  label: '已开播',
                                  badgeCount: 18,
                                ),
                                CursorTabItem64(
                                  id: 'rerun',
                                  label: '录播',
                                  badgeCount: 4,
                                ),
                                CursorTabItem64(
                                  id: 'off',
                                  label: '未开播',
                                  badgeCount: 32,
                                ),
                              ],
                              onSelect: (i) =>
                                  setState(() => _underlineTab = i),
                            ),
                          ),
                          Divider(
                            height: 18,
                            thickness: tokens.borderWidth,
                            color: tokens.hairline,
                          ),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SingleCursorTabBar64(
                              key: const ValueKey('motion-capsule-bar'),
                              style: CursorBarStyle64.capsule,
                              selectedIndex: _capsuleTab,
                              items: const [
                                CursorTabItem64(id: 'all', label: '全部'),
                                CursorTabItem64(id: 'dan', label: '弹幕'),
                                CursorTabItem64(id: 'sub', label: '双语字幕'),
                              ],
                              onSelect: (i) => setState(() => _capsuleTab = i),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    // 2. NumberFlow64 carry + unit transition
                    _CraftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _CraftSectionHeader(
                            title: 'NumberFlow64 · 进位滚轮与单位跃迁',
                          ),
                          DecoratedBox(
                            decoration: ShapeDecoration(
                              color: tokens.surfaceSecondary,
                              shape: SurfaceScale64.squircle(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '十进位测试 (99 <-> 100)',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: tokens.inkMuted,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      NumberFlow64(
                                        key: const ValueKey(
                                          'motion-number-carry',
                                        ),
                                        text: '$_carryCount 人气',
                                        numericValue: _carryCount.toDouble(),
                                        throttle: Duration.zero,
                                        style: TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w800,
                                          color: tokens.ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      OutlinedButton(
                                        key: const ValueKey('carry-minus'),
                                        onPressed: () => setState(
                                          () => _carryCount =
                                              math.max(0, _carryCount - 1),
                                        ),
                                        child: const Text('-1'),
                                      ),
                                      FilledButton.tonal(
                                        key: const ValueKey('carry-toggle'),
                                        onPressed: () => setState(
                                          () => _carryCount =
                                              _carryCount == 99 ? 100 : 99,
                                        ),
                                        child: const Text('99 <-> 100'),
                                      ),
                                      OutlinedButton(
                                        key: const ValueKey('carry-plus'),
                                        onPressed: () => setState(
                                          () => _carryCount++,
                                        ),
                                        child: const Text('+1'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          DecoratedBox(
                            decoration: ShapeDecoration(
                              color: tokens.surfaceSecondary,
                              shape: SurfaceScale64.squircle(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '单位跃迁瞬切 (9,988 <-> 1.0万)',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: tokens.inkMuted,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      NumberFlow64(
                                        key: const ValueKey(
                                          'motion-number-unit',
                                        ),
                                        text: unit.label,
                                        numericValue: unit.value,
                                        throttle: Duration.zero,
                                        style: TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w800,
                                          color: tokens.accent,
                                        ),
                                      ),
                                    ],
                                  ),
                                  FilledButton.tonal(
                                    key: const ValueKey('unit-cycle'),
                                    onPressed: () => setState(
                                      () => _unitIndex =
                                          (_unitIndex + 1) % _unitSamples.length,
                                    ),
                                    child: const Text('切换 9,988 / 1.0万'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );

                final asyncAndKeyframes = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 3. AsyncActionButton64 4-state cycle
                    _CraftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _CraftSectionHeader(
                            title: 'AsyncActionButton64 · 4态防重入闭环',
                            trailing: _CraftBadge(
                              label: '状态: ${_asyncState.name}',
                            ),
                          ),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              AsyncActionButton64(
                                key: const ValueKey('motion-async-btn'),
                                icon: Icons.sync_rounded,
                                label: '同步订阅',
                                busyLabel: '同步中',
                                doneLabel: '已同步',
                                errorLabel: '连接超时',
                                backgroundColor: tokens.accentSoft,
                                borderColor: tokens.accent.withValues(
                                  alpha: 0.28,
                                ),
                                color: tokens.onAccentSoft,
                                doneResetDuration: const Duration(
                                  milliseconds: 900,
                                ),
                                errorResetDuration: const Duration(
                                  milliseconds: 900,
                                ),
                                onStateChanged: (st) {
                                  if (mounted) setState(() => _asyncState = st);
                                },
                                onAction: () async {
                                  await Future<void>.delayed(
                                    const Duration(milliseconds: 120),
                                  );
                                  return !_simulateError;
                                },
                              ),
                              FilterChip(
                                key: const ValueKey('motion-async-fail-toggle'),
                                label: const Text('模拟失败态'),
                                selected: _simulateError,
                                onSelected: (v) =>
                                    setState(() => _simulateError = v),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    // 4. Keyframe state selector + spring displacement preview
                    _CraftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _CraftSectionHeader(
                            title: '§03.6 关键帧与弹簧位移审计',
                            trailing: _CraftBadge(
                              label: _profile == MotionProfile64.ink
                                  ? '0ms 瞬切'
                                  : 'k=$stiffness · ζ=$damping',
                              tabular: true,
                            ),
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final kf in _KeyframeStage.values)
                                ChoiceChip(
                                  key: ValueKey('kf-${kf.name}'),
                                  label: Text(kf.label),
                                  selected: _keyframe == kf,
                                  onSelected: (_) =>
                                      setState(() => _keyframe = kf),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 120,
                            width: double.infinity,
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                color: tokens.surfaceSecondary,
                                shape: SurfaceScale64.squircle(
                                  14,
                                  side: BorderSide(
                                    color: tokens.cardHairline,
                                    width: tokens.borderWidth,
                                  ),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: CustomPaint(
                                  painter: _SpringCurvePainter64(
                                    profile: _profile,
                                    keyframe: _keyframe,
                                    accent: tokens.accent,
                                    warning: tokens.warning,
                                    gridColor: tokens.hairline,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          // Live displaced pill track
                          LayoutBuilder(
                            builder: (context, trackBox) {
                              final t = _profile == MotionProfile64.ink
                                  ? (_keyframe == _KeyframeStage.start
                                        ? 0.0
                                        : 1.0)
                                  : _keyframe.progress;
                              final pillW = math.min(
                                92.0,
                                trackBox.maxWidth * 0.36,
                              );
                              final travel = math.max(
                                0.0,
                                trackBox.maxWidth - pillW - 8,
                              );
                              return DecoratedBox(
                                decoration: ShapeDecoration(
                                  color: tokens.surfaceSecondary,
                                  shape: SurfaceScale64.squircle(12),
                                ),
                                child: SizedBox(
                                  height: 36,
                                  child: Stack(
                                    children: [
                                      AnimatedPositioned(
                                        duration:
                                            _profile == MotionProfile64.ink
                                            ? Duration.zero
                                            : const Duration(milliseconds: 220),
                                        curve: Curves64.emphasizedDecel,
                                        left: 4 + travel * t,
                                        top: 4,
                                        bottom: 4,
                                        width: pillW,
                                        child: DecoratedBox(
                                          decoration: ShapeDecoration(
                                            color:
                                                _keyframe ==
                                                    _KeyframeStage.cancel
                                                ? tokens.warning
                                                : tokens.accent,
                                            shape: SurfaceScale64.squircle(9),
                                          ),
                                          child: Center(
                                            child: Text(
                                              '${(t * 100).round()}%',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: tokens.onAccent,
                                                fontFeatures: const [
                                                  ui.FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${_keyframe.note} · 速度 v=${_keyframe.velocity.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.inkMuted,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );

                final keyframeFirst = const {
                  'start',
                  'mid',
                  'cancel',
                }.contains(widget.spec.stage);
                if (!wide) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: keyframeFirst
                        ? [
                            asyncAndKeyframes,
                            const SizedBox(height: 12),
                            cursorAndNumber,
                          ]
                        : [
                            cursorAndNumber,
                            const SizedBox(height: 12),
                            asyncAndKeyframes,
                          ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cursorAndNumber),
                    const SizedBox(width: 14),
                    Expanded(child: asyncAndKeyframes),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SpringCurvePainter64 extends CustomPainter {
  const _SpringCurvePainter64({
    required this.profile,
    required this.keyframe,
    required this.accent,
    required this.warning,
    required this.gridColor,
  });

  final MotionProfile64 profile;
  final _KeyframeStage keyframe;
  final Color accent;
  final Color warning;
  final Color gridColor;

  double _sample(double u) {
    if (profile == MotionProfile64.ink) return u > 0 ? 1.0 : 0.0;
    final zeta = profile == MotionProfile64.crisp ? 0.92 : 0.88;
    final omega = profile == MotionProfile64.crisp ? 14.0 : 11.5;
    final decay = math.exp(-zeta * omega * u);
    final wd = omega * math.sqrt(math.max(0.01, 1 - zeta * zeta));
    final v = 1.0 - decay * (math.cos(wd * u) + (zeta * omega / wd) * math.sin(wd * u));
    return v.clamp(0.0, 1.15);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.65)
      ..strokeWidth = 0.8;
    for (final frac in const [0.18, 0.52, 0.86]) {
      final y = size.height * frac;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final curvePath = Path();
    const steps = 48;
    for (int i = 0; i <= steps; i++) {
      final u = i / steps;
      final val = _sample(u);
      final x = u * size.width;
      final y = size.height * 0.86 - val * (size.height * 0.68);
      if (i == 0) {
        curvePath.moveTo(x, y);
      } else {
        curvePath.lineTo(x, y);
      }
    }
    final stroke = Paint()
      ..color = accent
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(curvePath, stroke);

    // If cancel stage, draw reverse retarget arc from t=0.45 back to 0.28.
    final activeU = switch (keyframe) {
      _KeyframeStage.start => 0.0,
      _KeyframeStage.mid => 0.45,
      _KeyframeStage.settled => 1.0,
      _KeyframeStage.cancel => 0.45,
    };
    final activeVal = keyframe == _KeyframeStage.cancel
        ? 0.28
        : _sample(activeU);
    final dotX = activeU * size.width;
    final dotY = size.height * 0.86 - activeVal * (size.height * 0.68);

    if (keyframe == _KeyframeStage.cancel) {
      final midY = size.height * 0.86 - _sample(0.45) * (size.height * 0.68);
      final cancelPaint = Paint()
        ..color = warning
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;
      canvas.drawLine(Offset(dotX, midY), Offset(dotX, dotY), cancelPaint);
    }

    final dotColor = keyframe == _KeyframeStage.cancel ? warning : accent;
    canvas.drawCircle(
      Offset(dotX, dotY),
      7.5,
      Paint()..color = dotColor.withValues(alpha: 0.22),
    );
    canvas.drawCircle(Offset(dotX, dotY), 4.2, Paint()..color = dotColor);
  }

  @override
  bool shouldRepaint(covariant _SpringCurvePainter64 oldDelegate) =>
      oldDelegate.profile != profile ||
      oldDelegate.keyframe != keyframe ||
      oldDelegate.accent != accent;
}

// ---------------------------------------------------------------------------
// 3. craft64.dnd_zones — Interactive ZONES & RoomPlan Sibling-Displacement
// ---------------------------------------------------------------------------

@immutable
class _ZoneToolItem {
  const _ZoneToolItem({
    required this.id,
    required this.label,
    required this.icon,
    this.pinned = false,
    this.requiredSlot = false,
  });

  final String id;
  final String label;
  final IconData icon;
  final bool pinned;
  final bool requiredSlot;

  _ZoneToolItem copyWith({bool? pinned}) => _ZoneToolItem(
    id: id,
    label: label,
    icon: icon,
    pinned: pinned ?? this.pinned,
    requiredSlot: requiredSlot,
  );
}

class _DndZonesPhysics64 extends StatefulWidget {
  const _DndZonesPhysics64({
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
  State<_DndZonesPhysics64> createState() => _DndZonesPhysics64State();
}

class _DndZonesPhysics64State extends State<_DndZonesPhysics64> {
  late List<_ZoneToolItem> _topZone;
  late List<_ZoneToolItem> _mainZone;
  String? _selectedId;
  int? _hoverSlot;
  bool _editMode = false;

  static const _initialTop = [
    _ZoneToolItem(
      id: 'switchRoom',
      label: '切换直播间',
      icon: AstraIcons.switchRoom,
    ),
    _ZoneToolItem(id: 'danmaku', label: '弹幕', icon: AstraIcons.dan),
    _ZoneToolItem(id: 'quality', label: '画质', icon: AstraIcons.quality),
    _ZoneToolItem(
      id: 'lockPin',
      label: '防误触锁',
      icon: AstraIcons.lock,
      pinned: true,
    ),
  ];

  static const _initialMain = [
    _ZoneToolItem(
      id: 'play',
      label: '播放/暂停',
      icon: AstraIcons.play,
      requiredSlot: true,
    ),
    _ZoneToolItem(id: 'route', label: '线路', icon: AstraIcons.line),
    _ZoneToolItem(
      id: 'full',
      label: '全屏',
      icon: AstraIcons.full,
      requiredSlot: true,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _applyStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _DndZonesPhysics64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _applyStage(widget.spec.stage);
    }
  }

  void _applyStage(String stage) {
    _topZone = List.of(_initialTop);
    _mainZone = List.of(_initialMain);
    switch (stage) {
      case 'edit':
        _editMode = true;
        _selectedId = 'danmaku';
        _hoverSlot = 1;
      case 'pinned':
        _editMode = true;
        _selectedId = 'lockPin';
        _hoverSlot = 3;
      default:
        _editMode = false;
        _selectedId = 'switchRoom';
        _hoverSlot = null;
    }
  }

  _ZoneToolItem? _find(String? id) {
    if (id == null) return null;
    for (final item in [..._topZone, ..._mainZone]) {
      if (item.id == id) return item;
    }
    return null;
  }

  bool _isInTop(String id) => _topZone.any((e) => e.id == id);

  /// Re-anchors every pinned item at its exact locked slot index after an
  /// unpinned move so pinned slots are never silently displaced.
  void _reanchorPinned(
    List<_ZoneToolItem> list,
    List<({int index, _ZoneToolItem item})> anchors,
  ) {
    if (anchors.isEmpty) return;
    final ids = {for (final a in anchors) a.item.id};
    list.removeWhere((e) => ids.contains(e.id));
    for (final a in anchors) {
      final slot = a.index.clamp(0, list.length);
      list.insert(slot, a.item);
    }
  }

  List<({int index, _ZoneToolItem item})> _capturePinned(
    List<_ZoneToolItem> list,
  ) => [
    for (int i = 0; i < list.length; i++)
      if (list[i].pinned) (index: i, item: list[i]),
  ];

  void _shiftSelected(int delta) {
    final item = _find(_selectedId);
    if (item == null) return;
    if (item.pinned) {
      widget.onToast('「${item.label}」已锁定 Pin 保护，解锁后方可移动');
      return;
    }
    final list = _isInTop(item.id) ? _topZone : _mainZone;
    final idx = list.indexWhere((e) => e.id == item.id);
    final next = (idx + delta).clamp(0, list.length - 1);
    if (next == idx) return;
    if (list[next].pinned) {
      widget.onToast('相邻槽位「${list[next].label}」已锁定 Pin 保护，禁止交换或挤占');
      return;
    }
    setState(() {
      final removed = list.removeAt(idx);
      list.insert(next, removed);
      _hoverSlot = next;
    });
    widget.onToast('兄弟位让位完成：「${item.label}」已移至第 ${next + 1} 槽位');
  }

  bool _wouldDisplacePinned(List<_ZoneToolItem> source, String movingId) {
    final movingIdx = source.indexWhere((e) => e.id == movingId);
    if (movingIdx < 0) return false;
    final maxPinnedIdx = source.indexed
        .where((e) => e.$2.pinned)
        .fold<int>(-1, (prev, e) => math.max(prev, e.$1));
    // Removing an item before a pinned item that sits at the last slot would
    // shrink the list below its locked slot index and displace the pinned slot.
    return maxPinnedIdx >= source.length - 1 && movingIdx < maxPinnedIdx;
  }

  void _moveAcrossZone() {
    final item = _find(_selectedId);
    if (item == null) return;
    if (item.pinned) {
      widget.onToast('「${item.label}」处于 Pin 锁定保护，拒绝跨区移动');
      return;
    }
    if (item.requiredSlot) {
      widget.onToast('核心必选位 (${item.id}) 须常驻主控条，禁止移出');
      return;
    }
    final source = _isInTop(item.id) ? _topZone : _mainZone;
    if (_wouldDisplacePinned(source, item.id)) {
      widget.onToast('末位槽位处于 Pin 锁定保护，移出「${item.label}」会导致锁定槽位前移，已拦截');
      return;
    }
    setState(() {
      final topAnchors = _capturePinned(_topZone);
      final mainAnchors = _capturePinned(_mainZone);
      if (_isInTop(item.id)) {
        _topZone.removeWhere((e) => e.id == item.id);
        _mainZone.insert(math.min(1, _mainZone.length), item);
      } else {
        _mainZone.removeWhere((e) => e.id == item.id);
        _topZone.insert(0, item);
      }
      _reanchorPinned(_topZone, topAnchors);
      _reanchorPinned(_mainZone, mainAnchors);
      _hoverSlot = null;
    });
    widget.onToast('「${item.label}」已跨区迁移');
  }

  void _togglePin() {
    final item = _find(_selectedId);
    if (item == null) return;
    if (item.requiredSlot) {
      widget.onToast('核心必选位 (${item.id}) 永久受保护，不可移除');
      return;
    }
    setState(() {
      final list = _isInTop(item.id) ? _topZone : _mainZone;
      final idx = list.indexWhere((e) => e.id == item.id);
      list[idx] = item.copyWith(pinned: !item.pinned);
    });
    widget.onToast(
      item.pinned ? '已解除「${item.label}」锁定' : '已锁定「${item.label}」位置',
    );
  }

  void _attemptRemove() {
    final item = _find(_selectedId);
    if (item == null) return;
    if (item.requiredSlot) {
      widget.onToast('核心必选位 (${item.id}) 受保护：禁止移除 play / full');
      return;
    }
    if (item.pinned) {
      widget.onToast('「${item.label}」已锁定 Pin 保护：请先解锁');
      return;
    }
    widget.onToast('演练模式：已校验「${item.label}」允许移入待选库');
  }

  void _reset() {
    setState(() {
      _topZone = List.of(_initialTop);
      _mainZone = List.of(_initialMain);
      _selectedId = 'switchRoom';
      _hoverSlot = null;
      _editMode = false;
    });
    widget.onToast('ZONES 与 RoomPlan 已恢复默认布局');
  }

  void _dropInto(List<_ZoneToolItem> target, int targetIndex, String draggedId) {
    final dragged = _find(draggedId);
    if (dragged == null || dragged.pinned) return;
    if (targetIndex >= 0 &&
        targetIndex < target.length &&
        target[targetIndex].pinned) {
      widget.onToast('「${target[targetIndex].label}」已锁定 Pin 保护，禁止覆盖其槽位');
      return;
    }
    final fromTop = _isInTop(draggedId);
    final toTop = identical(target, _topZone);
    if (dragged.requiredSlot && fromTop != toTop) {
      widget.onToast('核心必选位 (${dragged.id}) 禁止移出主控条');
      return;
    }
    if (fromTop != toTop &&
        _wouldDisplacePinned(fromTop ? _topZone : _mainZone, draggedId)) {
      widget.onToast('源区末位处于 Pin 锁定保护，禁止跨区抽出导致锁定槽位移位');
      return;
    }
    setState(() {
      final topAnchors = _capturePinned(_topZone);
      final mainAnchors = _capturePinned(_mainZone);
      if (fromTop) {
        _topZone.removeWhere((e) => e.id == draggedId);
      } else {
        _mainZone.removeWhere((e) => e.id == draggedId);
      }
      final clamped = targetIndex.clamp(0, target.length);
      target.insert(clamped, dragged);
      _reanchorPinned(_topZone, topAnchors);
      _reanchorPinned(_mainZone, mainAnchors);
      _selectedId = draggedId;
      _hoverSlot = target.indexWhere((e) => e.id == draggedId);
    });
    widget.onToast('已放置「${dragged.label}」，相邻工具已平滑让位');
  }

  Widget _buildZoneStrip(
    BuildContext context, {
    required String code,
    required String title,
    required List<_ZoneToolItem> items,
  }) {
    final tokens = PureLiveTokens64.of(context);
    final cfg = InteractionConfig64.of(context);
    final animDur = cfg.reducedMotion || cfg.motionProfile == MotionProfile64.ink
        ? Duration.zero
        : const Duration(milliseconds: 180);

    return _CraftCard(
      borderColor: _editMode ? tokens.accent.withValues(alpha: 0.45) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CraftSectionHeader(
            title: '$code  $title',
            trailing: _CraftBadge(
              label: _editMode ? '编辑态 · ${items.length} 项' : '${items.length} 项',
              tabular: true,
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (int i = 0; i < items.length; i++)
                DragTarget<String>(
                  onWillAcceptWithDetails: (d) =>
                      d.data != items[i].id && !items[i].pinned,
                  onAcceptWithDetails: (d) => _dropInto(items, i, d.data),
                  builder: (context, candidate, _) {
                    final item = items[i];
                    final selected = _selectedId == item.id;
                    final displaced =
                        candidate.isNotEmpty ||
                        (_editMode &&
                            _hoverSlot == i &&
                            selected &&
                            !item.pinned);
                    final chip = AnimatedContainer(
                      duration: animDur,
                      curve: Curves64.emphasizedDecel,
                      padding: EdgeInsets.only(left: displaced ? 12 : 0),
                      decoration: displaced
                          ? BoxDecoration(
                              border: Border(
                                left: BorderSide(
                                  color: tokens.accent,
                                  width: 2.5,
                                ),
                              ),
                            )
                          : null,
                      child: Material(
                        color: selected
                            ? tokens.accentSoft
                            : tokens.surfaceSecondary,
                        shape: SurfaceScale64.squircle(
                          12,
                          side: BorderSide(
                            color: selected
                                ? tokens.accent
                                : (item.requiredSlot
                                      ? tokens.success.withValues(alpha: 0.45)
                                      : tokens.cardHairline),
                            width: selected ? 1.4 : tokens.borderWidth,
                          ),
                        ),
                        child: InkWell(
                          key: ValueKey('dnd-chip-${item.id}'),
                          customBorder: SurfaceScale64.squircle(12),
                          onTap: () => setState(() => _selectedId = item.id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  item.icon,
                                  size: 16,
                                  color: selected
                                      ? tokens.accent
                                      : tokens.inkMuted,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  item.label,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: selected
                                        ? tokens.onAccentSoft
                                        : tokens.ink,
                                  ),
                                ),
                                if (item.pinned) ...[
                                  const SizedBox(width: 5),
                                  Icon(
                                    Icons.push_pin_rounded,
                                    size: 13,
                                    color: tokens.warning,
                                  ),
                                ],
                                if (item.requiredSlot) ...[
                                  const SizedBox(width: 5),
                                  Icon(
                                    Icons.verified_user_outlined,
                                    size: 13,
                                    color: tokens.success,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    );

                    if (item.pinned) return chip;
                    return Draggable<String>(
                      data: item.id,
                      feedback: Material(
                        color: tokens.surfaceElevated,
                        elevation: 6,
                        shape: SurfaceScale64.squircle(
                          12,
                          side: BorderSide(color: tokens.accent, width: 1.5),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(item.icon, size: 16, color: tokens.accent),
                              const SizedBox(width: 6),
                              Text(
                                item.label,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      childWhenDragging: Opacity(opacity: 0.35, child: chip),
                      child: chip,
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final selected = _find(_selectedId);

    return _CraftScaffold(
      spec: widget.spec,
      title: 'ZONES 与 RoomPlan 兄弟让位物理台',
      subtitle: '实时拖动换位 · Pin 锁定防护 · 核心槽位 (play/full) 不可移除',
      onBack: widget.onBack,
      trailing: _CraftBadge(
        label: _hoverSlot == null ? '可拖动/点按' : '槽位 #${_hoverSlot! + 1}',
        tabular: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildZoneStrip(
            context,
            code: '01',
            title: '顶部快捷工具栏 (可自由编排)',
            items: _topZone,
          ),
          const SizedBox(height: 12),
          _buildZoneStrip(
            context,
            code: '04',
            title: 'RoomPlan 主控条 (含必需核心位)',
            items: _mainZone,
          ),
          const SizedBox(height: 12),
          // Inspector & Tap-to-move action bar
          _CraftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CraftSectionHeader(
                  title: selected == null
                      ? '选择工具芯片以体验兄弟让位'
                      : '当前选中：${selected.label} (${selected.id})',
                  trailing: selected == null
                      ? null
                      : _CraftBadge(
                          label: selected.requiredSlot
                              ? '必选保护位'
                              : selected.pinned
                              ? 'Pin 已锁定'
                              : '可移动',
                          background: selected.requiredSlot
                              ? tokens.success.withValues(alpha: 0.16)
                              : selected.pinned
                              ? tokens.warning.withValues(alpha: 0.16)
                              : tokens.accentSoft,
                          foreground: selected.requiredSlot
                              ? ensureContrast64(
                                  tokens.success,
                                  tokens.surface,
                                  minRatio: 4.5,
                                )
                              : selected.pinned
                              ? ensureContrast64(
                                  tokens.warning,
                                  tokens.surface,
                                  minRatio: 4.5,
                                )
                              : tokens.onAccentSoft,
                        ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      key: const ValueKey('dnd-move-left'),
                      onPressed: () => _shiftSelected(-1),
                      icon: const Icon(Icons.arrow_back_rounded, size: 16),
                      label: const Text('左移让位'),
                    ),
                    FilledButton.tonalIcon(
                      key: const ValueKey('dnd-move-right'),
                      onPressed: () => _shiftSelected(1),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                      label: const Text('右移让位'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('dnd-move-zone'),
                      onPressed: _moveAcrossZone,
                      icon: const Icon(Icons.swap_vert_rounded, size: 16),
                      label: const Text('跨区移动'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('dnd-toggle-pin'),
                      onPressed: _togglePin,
                      icon: Icon(
                        selected?.pinned == true
                            ? Icons.lock_open_rounded
                            : Icons.push_pin_rounded,
                        size: 16,
                      ),
                      label: Text(selected?.pinned == true ? '解锁' : '锁定 Pin'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('dnd-try-remove'),
                      onPressed: _attemptRemove,
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                      label: const Text('校验移除'),
                    ),
                    TextButton(
                      key: const ValueKey('dnd-reset'),
                      onPressed: _reset,
                      child: const Text('重置布局'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    _LegendItem(
                      icon: Icons.drag_indicator_rounded,
                      color: tokens.accent,
                      text: '直接拖动或点按按钮触发兄弟让位',
                    ),
                    _LegendItem(
                      icon: Icons.push_pin_rounded,
                      color: tokens.warning,
                      text: 'Pin 锁定盾牌防止误拖误删',
                    ),
                    _LegendItem(
                      icon: Icons.verified_user_outlined,
                      color: tokens.success,
                      text: 'play / full 必选位受契约保护',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 4. craft64.theme_matrix — 90/8/2 Optical Palette & WCAG AA/AAA Audit Sheet
// ---------------------------------------------------------------------------

class _ThemeMatrixAudit64 extends StatefulWidget {
  const _ThemeMatrixAudit64({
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
  State<_ThemeMatrixAudit64> createState() => _ThemeMatrixAudit64State();
}

class _ThemeMatrixAudit64State extends State<_ThemeMatrixAudit64> {
  int _accentIndex = 0;
  bool _hcDark = true;

  static const _accents = [
    (label: '钴蓝默认', color: Color(0xFF1E56C5)),
    (label: '青碧海盐', color: Color(0xFF0E8A78)),
    (label: '绯红流光', color: Color(0xFFD64E54)),
  ];

  String _hex(Color c) =>
      '#${c.toARGB32().toRadixString(16).substring(2).toUpperCase()}';

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final seed = _accents[_accentIndex].color;

    final lightT = PureLiveTokens64.resolve(
      brightness: Brightness.light,
      accent: seed,
    );
    final darkT = PureLiveTokens64.resolve(
      brightness: Brightness.dark,
      accent: seed,
    );
    final oledT = PureLiveTokens64.resolve(
      brightness: Brightness.dark,
      oled: true,
      accent: seed,
    );
    final hcT = PureLiveTokens64.resolve(
      brightness: _hcDark ? Brightness.dark : Brightness.light,
      oled: _hcDark,
      highContrast: true,
      materiality: MaterialityTier64.solidContrast,
      accent: seed,
    );

    final matrix = [
      (name: 'Light 浅色', spec: lightT),
      (name: 'Dark 深色', spec: darkT),
      (name: 'OLED 纯黑', spec: oledT),
      (name: _hcDark ? 'High Contrast 深' : 'High Contrast 浅', spec: hcT),
    ];

    return _CraftScaffold(
      spec: widget.spec,
      title: '90/8/2 光学色板与 WCAG 审计矩阵',
      subtitle: '零 M3 灰紫泛白 · 实时对比度演算 · 等宽数字与多语排版标尺',
      onBack: widget.onBack,
      trailing: const _CraftBadge(
        label: 'AA >= 4.5:1',
        icon: Icons.verified_rounded,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 90 / 8 / 2 Color Discipline Ratio Bar + Accent Picker
          _CraftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CraftSectionHeader(
                  title: '90 / 8 / 2 光学中性配比纪律',
                  trailing: TextButton(
                    key: const ValueKey('theme-hc-polarity'),
                    onPressed: () => setState(() => _hcDark = !_hcDark),
                    child: Text(_hcDark ? '切高对比浅色' : '切高对比深色'),
                  ),
                ),
                DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: SurfaceScale64.squircle(
                      8,
                      side: BorderSide(
                        color: tokens.cardHairline,
                        width: tokens.borderWidth,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(1),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: SizedBox(
                        height: 16,
                        child: Row(
                          children: [
                            Expanded(
                              flex: 90,
                              child: ColoredBox(color: tokens.surfaceSecondary),
                            ),
                            Expanded(
                              flex: 8,
                              child: ColoredBox(color: tokens.hairline),
                            ),
                            Expanded(
                              flex: 2,
                              child: ColoredBox(color: seed),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '90% 纯净中性画布与卡片 · 8% 分层灰与发丝线 · 2% 品牌强调色',
                      style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                    ),
                    for (int i = 0; i < _accents.length; i++)
                      ChoiceChip(
                        key: ValueKey('theme-accent-$i'),
                        label: Text(_accents[i].label),
                        selected: _accentIndex == i,
                        onSelected: (_) => setState(() => _accentIndex = i),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // 4-Theme Swatch + Live WCAG Matrix
          LayoutBuilder(
            builder: (context, box) {
              final cols = box.maxWidth >= 900
                  ? 4
                  : box.maxWidth >= 560
                  ? 2
                  : 1;
              final gap = 10.0;
              final itemW = (box.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final entry in matrix)
                    SizedBox(
                      width: itemW,
                      child: _ThemeSwatchCard(
                        name: entry.name,
                        tokens: entry.spec,
                        hexOf: _hex,
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          // TabularFigures Ruler + CJK/Latin/Hangul Typography Scale
          LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 680;
              final rulerCard = _CraftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _CraftSectionHeader(
                      title: 'TabularFigures 等宽数字对齐标尺',
                      trailing: _CraftBadge(label: 'tnum', tabular: true),
                    ),
                    _RulerSample(
                      title: '开启 TabularFigures（列严格对齐，零水平抖动）',
                      tabular: true,
                      color: tokens.ink,
                    ),
                    const SizedBox(height: 10),
                    _RulerSample(
                      title: '普通比例数字（1 与 8 宽度漂移对照）',
                      tabular: false,
                      color: tokens.inkMuted,
                    ),
                  ],
                ),
              );
              final typeCard = _CraftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _CraftSectionHeader(
                      title: 'CJK / Kana / Latin 多语字阶标尺',
                    ),
                    for (final (size, label, sample) in const [
                      (21.0, '21sp', '风起雪山 PureLive 6.4'),
                      (16.0, '16sp', 'ライブ同時通訳 · 双语实时字幕 · 18.6万'),
                      (14.0, '14sp', 'Twitch · YouTube · 哔哩哔哩 · CHZZK'),
                      (12.0, '12sp', '01:36:52 · 1080P60 · 38ms · WCAG AA'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            SizedBox(
                              width: 38,
                              child: Text(
                                label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkSubtle,
                                  fontFeatures: const [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                sample,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: size,
                                  fontWeight: size >= 16
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: size >= 14
                                      ? tokens.ink
                                      : tokens.inkMuted,
                                  fontFeatures: const [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
              if (!wide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [rulerCard, const SizedBox(height: 12), typeCard],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: rulerCard),
                  const SizedBox(width: 12),
                  Expanded(child: typeCard),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ThemeSwatchCard extends StatelessWidget {
  const _ThemeSwatchCard({
    required this.name,
    required this.tokens,
    required this.hexOf,
  });

  final String name;
  final PureLiveTokens64 tokens;
  final String Function(Color) hexOf;

  @override
  Widget build(BuildContext context) {
    final inkRatio = contrastRatio64(tokens.ink, tokens.surface);
    final mutedRatio = contrastRatio64(tokens.inkMuted, tokens.surface);
    final accentRatio = contrastRatio64(tokens.onAccent, tokens.accent);
    final softRatio = contrastRatio64(tokens.onAccentSoft, tokens.accentSoft);

    Widget ratioRow(String label, double ratio) {
      final grade = ratio >= 7.0 ? 'AAA' : (ratio >= 4.5 ? 'AA' : 'FAIL');
      return Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: tokens.inkMuted),
              ),
            ),
            Text(
              '${ratio.toStringAsFixed(1)}:1 $grade',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: ratio >= 4.5 ? tokens.success : tokens.danger,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }

    final shape = SurfaceScale64.squircle(
      14,
      side: BorderSide(color: tokens.cardHairline, width: tokens.borderWidth),
    );

    return DecoratedBox(
      decoration: ShapeDecoration(color: tokens.canvas, shape: shape),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                    ),
                  ),
                ),
                Text(
                  hexOf(tokens.canvas),
                  style: TextStyle(
                    fontSize: 10.5,
                    color: tokens.inkSubtle,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: ShapeDecoration(
                color: tokens.surface,
                shape: SurfaceScale64.squircle(
                  10,
                  side: BorderSide(
                    color: tokens.cardHairline,
                    width: tokens.borderWidth,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 14,
                          height: 14,
                          decoration: ShapeDecoration(
                            color: tokens.accent,
                            shape: SurfaceScale64.squircle(4),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Surface ${hexOf(tokens.surface)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: tokens.ink,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    ratioRow('正文 / 卡片', inkRatio),
                    ratioRow('次文 / 卡片', mutedRatio),
                    ratioRow('主按钮对比', accentRatio),
                    ratioRow('浅色胶囊对比', softRatio),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RulerSample extends StatelessWidget {
  const _RulerSample({
    required this.title,
    required this.tabular,
    required this.color,
  });

  final String title;
  final bool tabular;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final style = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: color,
      fontFeatures: tabular ? const [ui.FontFeature.tabularFigures()] : null,
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tokens.surfaceSecondary,
        shape: SurfaceScale64.squircle(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(fontSize: 11, color: tokens.inkMuted),
            ),
            const SizedBox(height: 5),
            Text('11:11:11  |  1,111 人气  |  11ms', style: style),
            Text('88:88:88  |  8,888 人气  |  88ms', style: style),
          ],
        ),
      ),
    );
  }
}
