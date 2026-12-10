import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/widgets/focus_ring.dart';
import 'package:live_ui/src/widgets/scrollable_tab_bar.dart';
import 'package:material_ui/material_ui.dart';

/// A tab's content (`DS-063`): an optional platform logo, a one-line label,
/// an optional tabular count or pill badge, weight-snapping during page turns,
/// and an 8 px (`AppRadii.sm`) keyboard [FocusRingPainter] matching the tab's
/// splash radius and gated on `FocusManager.highlightMode`.
class TabLabel extends StatelessWidget {
  /// Creates the tab.
  const new({required this.label, this.count, this.badge, this.countKey, this.leading, super.key});

  /// The tab's name.
  final String label;

  /// A number after the label (null: none).
  final int? count;

  /// A badge after the label ("2", "99+"); null or empty: none.
  final String? badge;

  /// Key of the number (tests).
  final Key? countKey;

  /// A decorative platform logo before the label; the words name the tab.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final count = this.count;
    final badge = this.badge;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leading != null) ...[ExcludeSemantics(child: leading), const SizedBox(width: 6)],
        Text(label, maxLines: 1, softWrap: false),
        if (count != null) ...[
          const SizedBox(width: AppSpacing.xxs),
          Text(
            '$count',
            key: countKey,
            maxLines: 1,
            style: TextStyle(fontSize: theme.textTheme.bodyMedium?.fontSize, fontWeight: FontWeight.w400).tabular,
          ),
        ],
        if (badge != null && badge.isNotEmpty) ...[
          const SizedBox(width: AppSpacing.xxs),
          Container(
            constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
            padding: const EdgeInsets.symmetric(horizontal: 5),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: scheme.primary, borderRadius: AppRadii.pill),
            child: Text(
              badge,
              style: TextStyle(
                fontSize: theme.textTheme.bodySmall?.fontSize,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: scheme.onPrimary,
              ).tabular,
            ),
          ),
        ],
      ],
    );
    // R01.3: TabBar blends the selected and unselected styles every frame
    // of a page turn; snap the weight at half way to avoid relayout churn.
    final weight = snapTabWeight(DefaultTextStyle.of(context).style.fontWeight, TabBarTheme.of(context));
    final styled = DefaultTextStyle.merge(
      style: TextStyle(fontWeight: weight),
      child: content,
    );
    return Tab(
      child: _TabFocusFrame(
        child: FittedBox(fit: BoxFit.scaleDown, child: styled),
      ),
    );
  }
}

/// Paints an 8 px (`AppRadii.sm`) keyboard focus ring around a [TabLabel]
/// synchronized with `FocusManager.highlightMode` changes.
class _TabFocusFrame extends StatefulWidget {
  const new({required this.child});

  final Widget child;

  @override
  State<_TabFocusFrame> createState() => _TabFocusFrameState();
}

class _TabFocusFrameState extends State<_TabFocusFrame> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_modeChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_modeChanged);
    super.dispose();
  }

  void _modeChanged(FocusHighlightMode mode) {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final node = Focus.maybeOf(context);
    final framed = node != null && node.hasPrimaryFocus && focusFramesShown;
    return CustomPaint(
      foregroundPainter: framed
          ? FocusRingPainter(color: LiveColorTokens.of(context).focus, borderRadius: AppRadii.sm, gap: 4)
          : null,
      child: widget.child,
    );
  }
}

/// Secondary tab row delegating directly to
/// `ScrollableTabBar(variant: AppTabBarVariant.secondary)` (`DS-063`).
class SecondaryTabBar extends StatelessWidget {
  /// Creates the row.
  const new({required this.tabs, this.controller, this.physics, super.key});

  /// The tabs ([TabLabel]s).
  final List<Widget> tabs;

  /// The selection.
  final TabController? controller;

  /// The strip's physics.
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) => ScrollableTabBar(
    variant: AppTabBarVariant.secondary,
    controller: controller,
    isScrollable: true,
    physics: physics,
    tabs: tabs,
  );
}

/// The weight a tab's label is laid out with while [TabBar] blends between
/// the theme's selected and unselected label styles: whichever of the two
/// [weight] is nearer (R01.3). Other weights stay.
FontWeight? snapTabWeight(FontWeight? weight, TabBarThemeData theme) {
  final selected = theme.labelStyle?.fontWeight;
  final unselected = theme.unselectedLabelStyle?.fontWeight;
  if (weight == null || selected == null || unselected == null || selected == unselected) return weight;
  final low = selected.value < unselected.value ? selected : unselected;
  final high = low == selected ? unselected : selected;
  if (weight.value <= low.value || weight.value >= high.value) return weight;
  return weight.value * 2 < low.value + high.value ? low : high;
}
