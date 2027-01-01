import 'package:live_ui/src/pillars/live_island_host.dart';
import 'package:live_ui/src/pillars/live_spring_physics.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/tv_colors.dart';
import 'package:live_ui/src/widgets/focus_ring.dart';
import 'package:live_ui/src/widgets/settings_row.dart';
import 'package:material_ui/material_ui.dart';

part 'live_motion_bar_variable.dart';

/// Zero-ripple tactile press wrapper powered by [LiveSpringKind.snappy].
class LiveTactilePressable extends StatefulWidget {
  /// Wraps [child] with crisp spring scale compression on pointer press.
  const new({
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.962,
    this.enableHaptic = false,
    this.behavior = HitTestBehavior.opaque,
    super.key,
  });

  /// Interactive visual content.
  final Widget child;

  /// Primary tap callback.
  final VoidCallback? onTap;

  /// Optional long-press callback.
  final VoidCallback? onLongPress;

  /// Scale applied while pressed.
  final double pressedScale;

  /// Emits [LiveHaptics.tick] on tap when enabled.
  final bool enableHaptic;

  /// Hit-test behavior of the underlying gesture detector.
  final HitTestBehavior behavior;

  @override
  State<LiveTactilePressable> createState() => _LiveTactilePressableState();
}

class _LiveTactilePressableState extends State<LiveTactilePressable> {
  bool _pressed = false;

  void _setPressed({required bool next}) {
    if (_pressed != next && mounted) setState(() => _pressed = next);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null && widget.onLongPress == null) return widget.child;
    final motion = LivePillarConfig.motionProfileOf(context);
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: (_) => _setPressed(next: true),
      onTapUp: (_) => _setPressed(next: false),
      onTapCancel: () => _setPressed(next: false),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.enableHaptic) LiveHaptics.tick(context);
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _setPressed(next: false);
              LiveHaptics.unlock(context);
              widget.onLongPress!();
            },
      child: motion.isInstant
          ? widget.child
          : LiveSpringValueBuilder(
              target: _pressed ? widget.pressedScale : 1,
              kind: LiveSpringKind.snappy,
              child: widget.child,
              builder: (ctx, scale, _, child) => Transform.scale(scale: scale.clamp(0.88, 1.04), child: child),
            ),
    );
  }
}

/// One segment descriptor for [LiveSlidingSegmentBar].
@immutable
final class LiveSegmentOption<T> {
  /// Creates a segment option carrying [value], display [label], and optional [icon] / [key].
  const new({required this.value, required this.label, this.icon, this.key});

  /// Logical value represented by this segment.
  final T value;

  /// Visible segment label.
  final String label;

  /// Optional compact icon displayed ahead of [label].
  final IconData? icon;

  /// Optional widget key attached to the tappable segment cell.
  final Key? key;
}

/// Single-thumb opaque sliding segment bar with zero ripple trail and live
/// `MediaQuery.textScaler` re-measurement.
class LiveSlidingSegmentBar<T> extends StatelessWidget {
  /// Creates a sliding segment bar for [options] highlighting [selected].
  const new({
    required this.options,
    required this.selected,
    required this.onChanged,
    this.compact = false,
    this.accentFillThumb = false,
    this.variableWidth = false,
    this.trackRadius = 10,
    this.thumbRadius = 7.5,
    this.trackPadding = 3,
    super.key,
  });

  /// Ordered options rendered along the track.
  final List<LiveSegmentOption<T>> options;

  /// Currently selected option value.
  final T selected;

  /// Invoked when the user selects another option.
  final ValueChanged<T> onChanged;

  /// Compact density for inline rows inside live-room drawers.
  final bool compact;

  /// Fills the single thumb with the primary brand accent instead of surface.
  final bool accentFillThumb;

  /// Measures each option's intrinsic width instead of equal-width columns.
  final bool variableWidth;

  /// Corner radius of the outer track.
  final double trackRadius;

  /// Corner radius of the moving thumb.
  final double thumbRadius;

  /// Inner padding separating the thumb from the track border.
  final double trackPadding;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    final tokens = LiveColorTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rawIdx = options.indexWhere((o) => o.value == selected);
    final activeIdx = rawIdx < 0 ? 0 : rawIdx;
    final thumbBg = accentFillThumb ? tokens.brand : tokens.surface;
    final activeFg = accentFillThumb ? Colors.white : tokens.ink;
    final vPad = compact ? 5.0 : 7.0;
    final hPad = compact ? 8.0 : 11.0;
    final fontSize = compact ? 12.0 : 13.0;

    return Container(
      padding: EdgeInsets.all(trackPadding),
      decoration: BoxDecoration(
        color: tokens.surface2,
        borderRadius: BorderRadius.circular(trackRadius),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: LayoutBuilder(
        builder: (ctx, constraints) {
          MediaQuery.textScalerOf(ctx);
          if (variableWidth || !constraints.hasBoundedWidth) {
            return _VariableSlidingSegment<T>(
              options: options,
              activeIdx: activeIdx,
              onChanged: onChanged,
              thumbBg: thumbBg,
              activeFg: activeFg,
              inactiveFg: tokens.inkSecondary,
              thumbRadius: thumbRadius,
              vPad: vPad,
              hPad: hPad,
              fontSize: fontSize,
              isDark: isDark,
              borderColor: tokens.borderSubtle,
            );
          }
          final slotW = constraints.maxWidth / options.length;
          return LiveSpringValueBuilder(
            target: activeIdx.toDouble(),
            builder: (ctx, pos, _, _) {
              final left = (pos * slotW).clamp(0.0, (constraints.maxWidth - slotW).clamp(0.0, 99999.0));
              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Positioned(
                    left: left,
                    top: 0,
                    bottom: 0,
                    width: slotW,
                    child: IgnorePointer(
                      child: RepaintBoundary(
                        child: _ThumbBox(color: thumbBg, radius: thumbRadius, isDark: isDark),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < options.length; i++)
                        Expanded(
                          child: _FocusableSegmentCell(
                            key: options[i].key,
                            label: options[i].label,
                            selected: options[i].value == selected,
                            borderRadius: BorderRadius.circular(thumbRadius),
                            onActivate: () {
                              if (options[i].value != selected) {
                                LiveHaptics.tick(ctx);
                                onChanged(options[i].value);
                              }
                            },
                            child: Padding(
                              padding: EdgeInsets.symmetric(vertical: vPad, horizontal: 4),
                              child: _SegmentLabel(
                                option: options[i],
                                color: Color.lerp(tokens.inkSecondary, activeFg, (1 - (pos - i).abs()).clamp(0, 1))!,
                                bold: (1 - (pos - i).abs()) > 0.55,
                                fontSize: fontSize,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _FocusableSegmentCell extends StatefulWidget {
  const new({
    required this.label,
    required this.selected,
    required this.borderRadius,
    required this.onActivate,
    required this.child,
    super.key,
  });

  final String label;
  final bool selected;
  final BorderRadius borderRadius;
  final VoidCallback onActivate;
  final Widget child;

  @override
  State<_FocusableSegmentCell> createState() => _FocusableSegmentCellState();
}

class _FocusableSegmentCellState extends State<_FocusableSegmentCell> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tv = SettingsRowStyle.tvOf(context);
    final showRing = _focused && (tv || focusFramesShown);
    final ringColor = tv ? TvColors.focusRing : LiveColorTokens.of(context).focus;
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: FocusableActionDetector(
        onShowFocusHighlight: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
        },
        onFocusChange: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onActivate()),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(onInvoke: (_) => widget.onActivate()),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onActivate,
          child: CustomPaint(
            foregroundPainter: showRing
                ? FocusRingPainter(color: ringColor, borderRadius: widget.borderRadius, gap: -1, width: tv ? 2.5 : 2)
                : null,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _ThumbBox extends StatelessWidget {
  const new({required this.color, required this.radius, required this.isDark, this.borderColor});

  final Color color;
  final double radius;
  final bool isDark;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const ValueKey('live_motion_single_thumb'),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: borderColor == null ? null : Border.all(color: borderColor!, width: 0.75),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.08),
          blurRadius: 3.5,
          offset: const Offset(0, 1),
        ),
      ],
    ),
  );
}

class _SegmentLabel<T> extends StatelessWidget {
  const new({required this.option, required this.color, required this.bold, required this.fontSize});

  final LiveSegmentOption<T> option;
  final Color color;
  final bool bold;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      if (option.icon != null) ...[Icon(option.icon, size: fontSize + 1.5, color: color), const SizedBox(width: 4)],
      Flexible(
        child: Text(
          option.label,
          textAlign: TextAlign.center,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: fontSize, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: color),
        ),
      ),
    ],
  );
}

/// Single-active-child stage transition avoiding `AnimatedSwitcher` ghost stacks.
class LiveStageSwitcher extends StatelessWidget {
  /// Displays [child] keyed by [stageKey] with subtle slide + fade choreography.
  const new({required this.stageKey, required this.child, this.slideOffsetX = 10, this.slideOffsetY = 0, super.key});

  /// Identifier of the active stage.
  final String stageKey;

  /// Active stage widget.
  final Widget child;

  /// Horizontal entry travel in logical pixels.
  final double slideOffsetX;

  /// Vertical entry travel in logical pixels.
  final double slideOffsetY;

  @override
  Widget build(BuildContext context) {
    final motion = LivePillarConfig.motionProfileOf(context);
    if (motion.isInstant) return KeyedSubtree(key: ValueKey(stageKey), child: child);
    return TweenAnimationBuilder<double>(
      key: ValueKey(stageKey),
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: motion == LiveMotionProfile.crisp ? 85 : 135),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (ctx, t, inner) => Transform.translate(
        offset: Offset((1 - t) * slideOffsetX, (1 - t) * slideOffsetY),
        child: Opacity(opacity: t.clamp(0, 1), child: inner),
      ),
    );
  }
}
