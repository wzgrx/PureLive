import 'dart:async';
import 'dart:math' as math;

import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/live_theme.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/theme/text_styles.dart';
import 'package:live_ui/src/widgets/anchored_menu.dart';
import 'package:material_ui/material_ui.dart';

/// One row of an anchored menu ([AppAnchoredMenu], [showAppMenu],
/// [AppMenuButton]).
@immutable
final class AppMenuEntry<T> {
  /// Creates the row.
  const new({
    required this.value,
    required this.label,
    this.icon,
    this.description,
    this.descriptionMaxLines = 2,
    this.tooltip,
    this.trailing,
    this.sectionTitle,
    this.key,
    this.enabled = true,
    this.danger = false,
    this.divider = false,
    this.reset = false,
    this.switchValue,
    this.switchKey,
  });

  /// What choosing the row returns.
  final T value;

  /// The primary title (14 pt minimum floor).
  final String label;

  /// Optional leading icon (20 px standard).
  final IconData? icon;

  /// Optional secondary line(s) under [label] in secondary ink.
  final String? description;

  /// Maximum lines for [description]; defaults to 2 with automatic row height.
  final int? descriptionMaxLines;

  /// Optional long-press/hover hint without closing the menu.
  final String? tooltip;

  /// Optional trailing metadata widget (e.g. bitrate/resolution label or badge)
  /// placed before any checkmark or switch.
  final Widget? trailing;

  /// Optional non-interactive section heading placed above this entry.
  final String? sectionTitle;

  /// The row's key (tests find rows by it).
  final Key? key;

  /// Whether the row takes taps.
  final bool enabled;

  /// A destructive row (delete/clear): icon and text in the error colour.
  final bool danger;

  /// A hairline divider above the row.
  final bool divider;

  /// Renders this row as a separated reset/restore action (e.g. "恢复自动选择")
  /// with a hairline divider above it and a restore glyph when [icon] is null.
  final bool reset;

  /// A switch at the end showing an on/off setting the row toggles; null for
  /// none. The row takes the tap while the switch reflects state.
  final bool? switchValue;

  /// Key of [switchValue]'s switch (tests).
  final Key? switchKey;
}

/// The height of a menu divider line.
const double appMenuDividerHeight = 16;

/// The smallest width of an anchored menu.
const double appMenuMinWidth = 128;

/// The default maximum width of an anchored menu (flexible 280-340 range).
const double appMenuMaxWidth = 320;

/// The gap between the trigger button and the menu.
const double appMenuGap = anchoredMenuGap;

/// The canonical anchored popover menu (PureLive v6.0 Container 1).
///
/// Surfaces on `L3 Elevated` with 12 px corners (`AppRadii.menu`), 1 px subtle
/// hairline border, soft elevation shadow, 14 px minimum title floor, 20 px
/// checkmarks, optional section headers/dividers/reset rows, and automatic
/// Dark Theater styling when `onVideo` is true.
abstract final class AppAnchoredMenu {
  /// Opens [entries] anchored next to [context].
  static Future<T?> show<T>(
    BuildContext context, {
    required List<AppMenuEntry<T>> entries,
    bool preferAbove = false,
    T? selected,
    String? title,
    Key titleKey = const ValueKey('app-menu-title'),
    bool onVideo = false,
    Widget? footer,
    double? width,
    double maxWidth = appMenuMaxWidth,
    String? semanticLabel,
  }) => showAppMenu<T>(
    context,
    entries: entries,
    preferAbove: preferAbove,
    selected: selected,
    title: title,
    titleKey: titleKey,
    onVideo: onVideo,
    footer: footer,
    width: width,
    maxWidth: maxWidth,
    semanticLabel: semanticLabel,
  );
}

/// Opens the canonical anchored menu ([AppAnchoredMenu]) next to the widget of
/// [context], usually the button that opens it: `L3 Elevated` surface, 12 px
/// corners, 1 px hairline border, 14 px minimum title floor, 20 px icons and
/// checkmarks, auto-height rows for multi-line descriptions, and automatic
/// Dark Theater styling when `onVideo` is true.
///
/// A menu of choices passes the current one as [selected]: its row gets a
/// soft brand-tinted highlight, primary semibold ink, and a 20 px checkmark.
/// A [title] row on top labels the menu without acting as a choice. An
/// optional [footer] sits beneath a hairline divider and does not dismiss the
/// menu on interaction.
Future<T?> showAppMenu<T>(
  BuildContext context, {
  required List<AppMenuEntry<T>> entries,
  bool preferAbove = false,
  T? selected,
  String? title,
  Key titleKey = const ValueKey('app-menu-title'),
  bool onVideo = false,
  Widget? footer,
  double? width,
  double maxWidth = appMenuMaxWidth,
  String? semanticLabel,
}) {
  if (entries.isEmpty) return Future.value();
  final effectiveTheme = onVideo ? LiveTheme.forcedDarkOverlay(context) : Theme.of(context);
  final scheme = effectiveTheme.colorScheme;
  final tokens = effectiveTheme.liveColors;
  final styles = AppTextStyles(effectiveTheme);
  final selectedBg = Color.alphaBlend(tokens.brandSoft, tokens.elevated);
  final selectedInk = _accessibleSelectedInk(scheme.primary, tokens.ink, selectedBg);
  final text = styles.t14.regular.copyWith(color: tokens.ink);
  final current = text.emphasis.copyWith(color: selectedInk);
  final resetStyle = text.copyWith(color: tokens.inkSecondary);
  final small = styles.t12.regular.copyWith(color: tokens.inkSecondary, height: 1.35);
  // A row that takes no taps is greyed (38% disabled ink).
  final off = text.copyWith(color: tokens.ink.withValues(alpha: 0.38));
  final currentRow = GlobalKey();
  final currentIndex = selected == null ? -1 : entries.indexWhere((entry) => entry.value == selected);
  final availableWidth = MediaQuery.sizeOf(context).width - 32;
  final constraints = width == null
      ? BoxConstraints(minWidth: appMenuMinWidth, maxWidth: maxWidth)
      : BoxConstraints.tightFor(width: width);
  return showAnchoredMenu<T>(
    context,
    preferAbove: preferAbove,
    onVideo: onVideo,
    semanticLabel: semanticLabel,
    current: currentIndex < 0 ? null : currentRow,
    constraints: constraints,
    children: [
      if (title != null)
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, 6),
          child: Text(
            title,
            key: titleKey,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: styles.t13SemiBold.copyWith(color: tokens.inkSecondary),
          ),
        ),
      for (final (index, entry) in entries.indexed) ...[
        if (entry.divider || (entry.reset && index > 0) || (entry.sectionTitle != null && index > 0))
          const PopupMenuDivider(),
        if (entry.sectionTitle case final section?)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(AppSpacing.md, AppSpacing.xxs, AppSpacing.md, AppSpacing.xxs),
            child: Text(
              section,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: styles.t12.emphasis.copyWith(color: tokens.inkSecondary),
            ),
          ),
        KeyedSubtree(
          key: index == currentIndex ? currentRow : null,
          child: _withTooltip(
            entry.tooltip,
            availableWidth,
            _buildEntryItem(
              entry: entry,
              isSelected: selected != null && entry.value == selected,
              scheme: scheme,
              tokens: tokens,
              selectedInk: selectedInk,
              text: text,
              current: current,
              resetStyle: resetStyle,
              small: small,
              off: off,
            ),
          ),
        ),
      ],
      if (footer != null) ...[const PopupMenuDivider(), footer],
    ],
  );
}

Widget _withTooltip(String? message, double availableWidth, Widget child) {
  if (message == null || message.isEmpty) return child;
  return Tooltip(
    message: message,
    showDuration: const Duration(seconds: 4),
    constraints: BoxConstraints(maxWidth: availableWidth.clamp(0, appMenuMaxWidth)),
    child: child,
  );
}

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

Color _accessibleSelectedInk(Color primary, Color fallbackInk, Color surface) {
  if (_contrastRatio(primary, surface) >= 4.6) return primary;
  for (final step in const [0.35, 0.55, 0.75, 1.0]) {
    final candidate = Color.lerp(primary, fallbackInk, step)!;
    if (_contrastRatio(candidate, surface) >= 5.0) return candidate;
  }
  return fallbackInk;
}

Widget _buildEntryItem<T>({
  required AppMenuEntry<T> entry,
  required bool isSelected,
  required ColorScheme scheme,
  required LiveColorTokens tokens,
  required Color selectedInk,
  required TextStyle text,
  required TextStyle current,
  required TextStyle resetStyle,
  required TextStyle small,
  required TextStyle off,
}) {
  final effectiveIcon = entry.icon ?? (entry.reset ? AppIcons.restoreDefault : null);
  final iconColor = !entry.enabled
      ? off.color
      : entry.danger
      ? scheme.error
      : isSelected
      ? selectedInk
      : tokens.inkSecondary;
  final labelStyle = !entry.enabled
      ? off
      : entry.danger
      ? text.copyWith(color: scheme.error)
      : isSelected
      ? current
      : entry.reset
      ? resetStyle
      : text;
  final hasDescription = entry.description != null && entry.description!.isNotEmpty;
  return PopupMenuItem<T>(
    key: entry.key,
    value: entry.value,
    enabled: entry.enabled,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: isSelected && entry.enabled ? tokens.brandSoft : null,
        borderRadius: AppRadii.sm,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            10,
            hasDescription ? AppSpacing.xs : 0,
            8,
            hasDescription ? AppSpacing.xs : 0,
          ),
          child: Row(
            children: [
              if (effectiveIcon != null) ...[
                Icon(effectiveIcon, size: AppIconSizes.md, color: iconColor),
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.label, style: labelStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
                    if (hasDescription)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          entry.description!,
                          style: entry.enabled ? small : small.copyWith(color: off.color),
                          maxLines: entry.descriptionMaxLines,
                          overflow: entry.descriptionMaxLines == null ? null : TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
              if (entry.trailing case final trailing?) ...[const SizedBox(width: AppSpacing.sm), trailing],
              if (isSelected) ...[
                const SizedBox(width: AppSpacing.md),
                Icon(AppIcons.selected, size: AppIconSizes.md, color: selectedInk),
              ],
              if (entry.switchValue case final on?) ...[
                const SizedBox(width: AppSpacing.md),
                ExcludeFocus(
                  child: IgnorePointer(
                    child: Switch(key: entry.switchKey, value: on, onChanged: entry.enabled ? (_) {} : null),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// An icon button that opens [entries] in the anchored menu ([showAppMenu]);
/// the chosen value goes to [onSelected]. A long press (phones) or hovering
/// (mouse) shows [tooltip].
class AppMenuButton<T> extends StatefulWidget {
  /// Creates the button.
  const new({
    required this.icon,
    required this.tooltip,
    required this.entries,
    required this.onSelected,
    this.preferAbove = false,
    this.enabled = true,
    this.onVideo = false,
    this.selected,
    this.title,
    this.footer,
    this.maxWidth = appMenuMaxWidth,
    this.buttonKey,
    this.onMenu,
    super.key,
  });

  /// Whether the button takes taps.
  final bool enabled;

  /// Renders the popup in forced Dark Theater styling when triggered over video.
  final bool onVideo;

  /// Currently selected value, if any.
  final T? selected;

  /// Optional non-interactive menu title.
  final String? title;

  /// Optional footer widget shown below a divider.
  final Widget? footer;

  /// Maximum width of the opened menu.
  final double maxWidth;

  /// Key of the icon button (tests).
  final Key? buttonKey;

  /// The button's icon.
  final Widget icon;

  /// What the button is.
  final String tooltip;

  /// The rows, read when the menu opens.
  final List<AppMenuEntry<T>> Function() entries;

  /// Receives the chosen value.
  final ValueChanged<T> onSelected;

  /// Open above the button when the menu fits there.
  final bool preferAbove;

  /// Told when the menu opens (true) and closes (false), before
  /// [onSelected] (a player keeps its controls up meanwhile).
  final ValueChanged<bool>? onMenu;

  @override
  State<AppMenuButton<T>> createState() => AppMenuButtonState<T>();
}

/// The state of an [AppMenuButton]: [show] opens the menu from elsewhere
/// (a long press on the card the button sits on).
class AppMenuButtonState<T> extends State<AppMenuButton<T>> {
  bool _open = false;

  /// Opens the menu at the button.
  Future<void> show() => _show();

  Future<void> _show() async {
    if (_open || !widget.enabled) return;
    _open = true;
    widget.onMenu?.call(true);
    T? chosen;
    try {
      chosen = await showAppMenu<T>(
        context,
        entries: widget.entries(),
        preferAbove: widget.preferAbove,
        selected: widget.selected,
        title: widget.title,
        footer: widget.footer,
        maxWidth: widget.maxWidth,
        onVideo: widget.onVideo,
      );
    } finally {
      _open = false;
      widget.onMenu?.call(false);
    }
    if (chosen != null && mounted) widget.onSelected(chosen);
  }

  @override
  Widget build(BuildContext context) => IconButton(
    key: widget.buttonKey,
    tooltip: widget.tooltip,
    onPressed: widget.enabled ? () => unawaited(_show()) : null,
    icon: widget.icon,
  );
}
