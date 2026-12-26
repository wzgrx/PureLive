import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/theme/motion.dart';
import 'package:live_ui/src/theme/text_styles.dart';
import 'package:live_ui/src/widgets/focus_ring.dart';
import 'package:live_ui/src/widgets/glass.dart';
import 'package:material_ui/material_ui.dart';

/// Compatibility stub retained after PureLive v6.0 retired the fragile GLSL
/// refraction shader in favour of lightweight [FrostedSurface] (`DS-069`).
abstract final class LiquidGlassShader {
  /// Always `null`: v6.0 uses `BackdropFilter(sigma: 14)` without custom GLSL.
  static ui.FragmentProgram? get program => null;

  /// No-op loader returning `null`.
  static Future<ui.FragmentProgram?> load() async => null;
}

/// A destination of [LiquidGlassBar].
@immutable
class LiquidGlassBarItem {
  /// Creates the destination.
  const new({required this.icon, required this.selectedIcon, required this.label, this.key});

  /// The icon while unselected.
  final IconData icon;

  /// The icon while selected.
  final IconData selectedIcon;

  /// The destination name (also exposed semantically when labels are hidden).
  final String label;

  /// Optional test key for this destination.
  final Key? key;
}

/// Canonical v6.0 alias for [LiquidGlassBar].
typedef FloatingNavBar = LiquidGlassBar;

/// Smudge-free floating frosted navigation capsule (`DS-068`, `DS-069`):
/// built on [FrostedSurface] (`BackdropFilter(sigma: 14)` + 1 px hairline +
/// soft drop shadow), one snappy selection spring (`MediaQuery.disableAnimationsOf`
/// safe), RTL-aware drag & indicator math, and full keyboard [FocusRing]
/// navigation.
class LiquidGlassBar extends StatefulWidget {
  /// Creates the floating navigation bar.
  const new({
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.blur = true,
    this.refraction = true,
    this.height = GlassMetrics.barHeight,
    this.frost = 0.5,
    this.showLabels = true,
    super.key,
  });

  /// The destinations.
  final List<LiquidGlassBarItem> items;

  /// The active destination index.
  final int selectedIndex;

  /// Called when a destination is tapped, activated via keyboard, or dragged to.
  final ValueChanged<int> onSelected;

  /// Whether what lies behind the capsule is blurred (`BackdropFilter`).
  final bool blur;

  /// Retained for constructor compatibility; v6.0 always renders clean
  /// [FrostedSurface] glass without fragile GLSL refraction shaders.
  final bool refraction;

  /// The capsule's height (`GlassMetrics.barHeight` or compact `56`).
  final double height;

  /// Frost density (`0` lighter frost to `1` heavier frost).
  final double frost;

  /// Draws visible destination labels; semantic labels always remain present.
  final bool showLabels;

  @override
  State<LiquidGlassBar> createState() => _LiquidGlassBarState();
}

class _LiquidGlassBarState extends State<LiquidGlassBar> with SingleTickerProviderStateMixin {
  static const double _horizontalInset = AppSpacing.xxs;
  static const double _verticalInset = AppSpacing.xxs;
  // `_indicator` runs in normalized slot-index units (`0..items.length - 1`),
  // never logical pixels; keep tolerance in slot units (default distance 1e-3,
  // velocity 1e-2) so the pill settles dead-center regardless of DPR.
  static const Tolerance _slotTolerance = Tolerance(velocity: 1e-2);

  late final AnimationController _indicator = AnimationController.unbounded(
    vsync: this,
    value: _clampedSelected.toDouble(),
  );

  int? _dragIndex;
  double _barWidth = 0;

  int get _clampedSelected => widget.items.isEmpty ? 0 : widget.selectedIndex.clamp(0, widget.items.length - 1);

  bool get _reducedMotion => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void didUpdateWidget(LiquidGlassBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _clampedSelected.toDouble();
    if (_dragIndex != null) return;
    if (oldWidget.selectedIndex != widget.selectedIndex || oldWidget.items.length != widget.items.length) {
      _animateTo(target);
    }
  }

  @override
  void dispose() {
    _indicator.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    if (_reducedMotion) {
      _indicator
        ..stop()
        ..value = target;
      return;
    }
    _indicator.animateWith(
      SpringSimulation(
        AppMotion.snappy,
        _indicator.value,
        target,
        _indicator.velocity,
        tolerance: _slotTolerance,
        snapToEnd: true,
      ),
    );
  }

  double _slotPositionForDx(double dx, {required bool rtl}) {
    final count = widget.items.length;
    if (count <= 1 || _barWidth <= _horizontalInset * 2) return 0;
    final inner = _barWidth - _horizontalInset * 2;
    final slotWidth = inner / count;
    final visualIndex = (dx - _horizontalInset) / slotWidth - 0.5;
    final logical = rtl ? (count - 1) - visualIndex : visualIndex;
    final maxIndex = (count - 1).toDouble();
    if (logical < 0) {
      return _reducedMotion ? 0 : AppMotion.rubberBand(logical, 0.35);
    }
    if (logical > maxIndex) {
      return _reducedMotion ? maxIndex : maxIndex + AppMotion.rubberBand(logical - maxIndex, 0.35);
    }
    return logical;
  }

  int _indexForPosition(double position) => position.round().clamp(0, widget.items.length - 1);

  void _onDragStart(DragStartDetails details, {required bool rtl}) {
    if (widget.items.isEmpty) return;
    _indicator.stop();
    final pos = _slotPositionForDx(details.localPosition.dx, rtl: rtl);
    _dragIndex = _indexForPosition(pos);
    _indicator.value = pos;
  }

  void _onDragUpdate(DragUpdateDetails details, {required bool rtl}) {
    if (widget.items.isEmpty) return;
    final pos = _slotPositionForDx(details.localPosition.dx, rtl: rtl);
    final next = _indexForPosition(pos);
    if (next != _dragIndex) {
      _dragIndex = next;
      unawaited(HapticFeedback.selectionClick());
    }
    _indicator.value = pos;
  }

  void _onDragEnd({required bool cancelled}) {
    final dragged = _dragIndex;
    _dragIndex = null;
    if (widget.items.isEmpty) return;
    if (cancelled || dragged == null) {
      _animateTo(_clampedSelected.toDouble());
      return;
    }
    _animateTo(dragged.toDouble());
    if (dragged != _clampedSelected) {
      widget.onSelected(dragged);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final dark = theme.brightness == Brightness.dark;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final activeIndex = _clampedSelected;
    final pillColor = tokens.brandSoft;
    final pillBorder = tokens.brand.withValues(alpha: dark ? 0.24 : 0.14);
    final activeColor = dark ? scheme.onPrimaryContainer : tokens.brand;

    return SizedBox(
      height: widget.height,
      child: FrostedSurface(
        key: const ValueKey('liquid-glass-surface'),
        radius: widget.height / 2,
        blur: widget.blur,
        frost: widget.frost,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (details) => _onDragStart(details, rtl: rtl),
          onHorizontalDragUpdate: (details) => _onDragUpdate(details, rtl: rtl),
          onHorizontalDragEnd: (_) => _onDragEnd(cancelled: false),
          onHorizontalDragCancel: () => _onDragEnd(cancelled: true),
          child: LayoutBuilder(
            builder: (context, constraints) {
              _barWidth = constraints.maxWidth;
              final innerWidth = (constraints.maxWidth - _horizontalInset * 2).clamp(0.0, double.infinity);
              final slotWidth = innerWidth / items.length;
              final indicatorHeight = (widget.height - _verticalInset * 2).clamp(0.0, double.infinity);
              return Stack(
                children: [
                  AnimatedBuilder(
                    animation: _indicator,
                    builder: (context, _) {
                      final visual = rtl ? (items.length - 1) - _indicator.value : _indicator.value;
                      final left = _horizontalInset + visual * slotWidth;
                      return Positioned(
                        key: const ValueKey('liquid-glass-indicator'),
                        left: left,
                        top: _verticalInset,
                        width: slotWidth,
                        height: indicatorHeight,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: pillColor,
                              borderRadius: AppRadii.pill,
                              border: Border.all(color: pillBorder),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _horizontalInset, vertical: _verticalInset),
                    child: FocusTraversalGroup(
                      policy: OrderedTraversalPolicy(),
                      child: Row(
                        children: [
                          for (var i = 0; i < items.length; i++)
                            Expanded(
                              child: _NavDestination(
                                item: items[i],
                                selected: i == activeIndex,
                                showLabel: widget.showLabels,
                                activeColor: activeColor,
                                inactiveColor: tokens.inkSecondary,
                                onTap: () => widget.onSelected(i),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _NavDestination extends StatelessWidget {
  const new({
    required this.item,
    required this.selected,
    required this.showLabel,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
  });

  final LiquidGlassBarItem item;
  final bool selected;
  final bool showLabel;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? activeColor : inactiveColor;
    final labelStyle = context.textStyles.caption.copyWith(
      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
      color: fg,
      height: 1.2,
    );
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: FocusRing(
        borderRadius: AppRadii.pill,
        gap: 1,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: item.key,
            borderRadius: AppRadii.pill,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      selected ? item.selectedIcon : item.icon,
                      size: showLabel ? AppIconSizes.md : AppIconSizes.lg,
                      color: fg,
                    ),
                    if (showLabel) ...[
                      const SizedBox(height: 2),
                      MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.3,
                        child: Text(
                          item.label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: labelStyle,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
