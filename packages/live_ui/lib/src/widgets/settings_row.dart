import 'package:flutter/services.dart';
import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/live_theme.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/theme/text_wrapping.dart';
import 'package:live_ui/src/theme/tv_colors.dart';
import 'package:live_ui/src/widgets/app_chip.dart';
import 'package:live_ui/src/widgets/count_button.dart';
import 'package:live_ui/src/widgets/focus_ring.dart';
import 'package:live_ui/src/widgets/highlighted_text.dart';
import 'package:material_ui/material_ui.dart';

export 'highlighted_text.dart';

// The unified settings row suite of PureLive v6.0: grouped L1 surface cards
// with 1 px hairline border, auto-computed divider indent (56 px with icon,
// 16 px without), uniform primary/destructive icon tint, RTL-safe slider rows
// with end-aligned tabular value pills, FocusRing-gated keyboard focus, and
// strictly w400/w600 typography weights.

/// The width under which, or the text scale above which, a row's value
/// moves under its title.
const double settingsRowNarrowWidth = 360;

/// Text scale from which a row's value moves under its title.
const double settingsRowLargeText = 1.5;

/// The size of a row's value and a counter's number: the emphasised body
/// size (14 by default), one step larger on the television (16).
double settingsValueFontSize(BuildContext context, {required bool tv}) {
  final style = SettingsRowStyle.maybeOf(context);
  if (style?.valueFontSize case final size?) return size;
  final sizes = LiveFontSizes.of(Theme.of(context).textTheme);
  return tv ? sizes.titleMedium : sizes.bodyLarge;
}

/// How settings rows look in a subtree: the phone and desktop style, or the
/// television style (focus draws a near-white `#F1F3F9` frame inside the row,
/// text unified with the TV scale ladder).
class SettingsRowStyle extends InheritedWidget {
  /// Applies [tv] and optional unified TV typography/metrics to [child].
  const new({
    required this.tv,
    required super.child,
    this.titleFontSize,
    this.subtitleFontSize,
    this.groupTitleFontSize,
    this.valueFontSize,
    this.noteFontSize,
    this.minRowHeight,
    this.rowPadding,
    this.iconSize,
    super.key,
  });

  /// The television style.
  final bool tv;

  /// Optional explicit row title font size (used on TV to match `TvSettingsRow`).
  final double? titleFontSize;

  /// Optional explicit row subtitle font size.
  final double? subtitleFontSize;

  /// Optional explicit group title font size.
  final double? groupTitleFontSize;

  /// Optional explicit trailing value / slider pill font size.
  final double? valueFontSize;

  /// Optional explicit group note / footer font size.
  final double? noteFontSize;

  /// Optional minimum row height (e.g. scaled 64dp on TV).
  final double? minRowHeight;

  /// Optional explicit row padding.
  final EdgeInsetsGeometry? rowPadding;

  /// Optional explicit leading icon size.
  final double? iconSize;

  /// Returns the enclosing [SettingsRowStyle], if any.
  static SettingsRowStyle? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsRowStyle>();

  /// Whether rows under [context] use the television style.
  static bool tvOf(BuildContext context) => maybeOf(context)?.tv ?? false;

  @override
  bool updateShouldNotify(SettingsRowStyle oldWidget) =>
      oldWidget.tv != tv ||
      oldWidget.titleFontSize != titleFontSize ||
      oldWidget.subtitleFontSize != subtitleFontSize ||
      oldWidget.groupTitleFontSize != groupTitleFontSize ||
      oldWidget.valueFontSize != valueFontSize ||
      oldWidget.noteFontSize != noteFontSize ||
      oldWidget.minRowHeight != minRowHeight ||
      oldWidget.rowPadding != rowPadding ||
      oldWidget.iconSize != iconSize;
}

/// A titled group of rows on one `L1 Surface` rounded card (16 px corners +
/// 1 px hairline border) with auto-computed divider indent: 56 px when rows
/// have leading icons, 16 px when rows have no leading icons.
class SettingsGroup extends StatelessWidget {
  /// Creates the group.
  const new({
    required this.children,
    this.title,
    this.note,
    this.footer,
    this.footerWidget,
    this.first = false,
    this.card = true,
    this.dividerIndent,
    super.key,
  });

  /// Something under the card other than a line of text (a note with a link).
  final Widget? footerWidget;

  /// Whether the children sit on the card; false lays them out as they are
  /// (chips, a preview) under the title.
  final bool card;

  /// The group title; none draws only the card.
  final String? title;

  /// A line between the title and the card (how to use the group).
  final String? note;

  /// A line under the card.
  final String? footer;

  /// The first group of a page (less space above the title).
  final bool first;

  /// Optional explicit divider start indent; when null, automatically uses
  /// 56 px if rows have leading icons/widgets and 16 px otherwise.
  final double? dividerIndent;

  /// The rows.
  final List<Widget> children;

  static bool? _rowHasLeading(Widget widget) {
    final unwrapped = switch (widget) {
      KeyedSubtree(:final child) => child,
      Semantics(:final child?) => child,
      Tooltip(:final child?) => child,
      Padding(:final child?) => child,
      _ => widget,
    };
    if (!identical(unwrapped, widget)) return _rowHasLeading(unwrapped);
    return switch (widget) {
      SettingsRow(:final icon, :final leading) => icon != null || leading != null,
      SettingsLinkRow(:final icon, :final leading) => icon != null || leading != null,
      SettingsSwitchRow(:final icon, :final leading) => icon != null || leading != null,
      SettingsSliderRow(:final icon, :final leading) => icon != null || leading != null,
      SettingsCounterRow(:final icon, :final leading) => icon != null || leading != null,
      SettingsChipsRow(:final icon) => icon != null,
      ListTile(:final leading) => leading != null,
      _ => null,
    };
  }

  double _indentBetween(Widget above, Widget below) {
    if (dividerIndent case final explicit?) return explicit;
    final a = _rowHasLeading(above);
    final b = _rowHasLeading(below);
    if (a == true || b == true) return 56;
    return AppSpacing.md;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final tv = SettingsRowStyle.tvOf(context);
    final rows = <Widget>[];
    for (final (index, child) in children.indexed) {
      if (index > 0) {
        rows.add(
          Padding(
            padding: EdgeInsetsDirectional.only(start: _indentBetween(children[index - 1], child)),
            child: Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
          ),
        );
      }
      rows.add(child);
    }
    final radius = tv ? AppRadii.listRow : AppRadii.card;
    Widget cardWidget = Material(
      color: tokens.surface,
      borderRadius: radius,
      clipBehavior: tv ? Clip.none : Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
    );
    if (!tv) {
      cardWidget = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: cardWidget,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?) SettingsGroupTitle(title, first: first),
        if (note case final note?) SettingsNote(note, padding: const EdgeInsets.fromLTRB(8, 0, 8, 12)),
        if (!card) ...children else cardWidget,
        if (footer case final footer?) SettingsNote(footer),
        ?footerWidget,
      ],
    );
  }
}

/// A group's title: 13 px semi-bold in the primary colour without transparency.
class SettingsGroupTitle extends StatelessWidget {
  /// Creates the title.
  const new(this.text, {this.first = false, this.padding, super.key});

  /// The words.
  final String text;

  /// The first group of a page (less space above).
  final bool first;

  /// Space around the words; null is the group's.
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sizes = LiveFontSizes.of(theme.textTheme);
    final rowStyle = SettingsRowStyle.maybeOf(context);
    final tv = rowStyle?.tv ?? false;
    return Padding(
      padding:
          padding ??
          EdgeInsetsDirectional.fromSTEB(AppSpacing.md, first ? AppSpacing.xs : 18, AppSpacing.md, AppSpacing.xs),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
            fontSize: rowStyle?.groupTitleFontSize ?? (tv ? sizes.titleMedium : null),
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

/// A line of explanation under or above a group (12 px, secondary colour).
class SettingsNote extends StatelessWidget {
  /// Creates the line.
  const new(this.text, {this.padding = const EdgeInsets.fromLTRB(8, 12, 8, 0), super.key});

  /// The text.
  final String text;

  /// Space around it.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sizes = LiveFontSizes.of(theme.textTheme);
    final tokens = LiveColorTokens.of(context);
    final rowStyle = SettingsRowStyle.maybeOf(context);
    final tv = rowStyle?.tv ?? false;
    return Padding(
      padding: padding,
      child: Text(
        withoutOrphan(text),
        style: (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
          fontSize: rowStyle?.noteFontSize ?? (tv ? sizes.bodyLarge : null),
          fontWeight: FontWeight.w400,
          height: 1.5,
          color: tokens.inkSecondary,
        ),
      ),
    );
  }
}

/// The unified settings row frame: leading icon, title, explanation, trailing
/// control, and optional [below] content, with uniform icon tint, consistent
/// destructive red tint, strict `w400`/`w600` weights, and [FocusRing]-gated
/// keyboard focus.
class SettingsRow extends StatefulWidget {
  /// Creates a row; most pages use the named kinds ([SettingsLinkRow],
  /// [SettingsSwitchRow], [SettingsSliderRow], [SettingsCounterRow],
  /// [SettingsChipsRow]).
  const new({
    required this.title,
    this.icon,
    this.leading,
    this.subtitle,
    this.subtitleColor,
    this.titleColor,
    this.destructive = false,
    this.trailing,
    this.stackTrailing = true,
    this.below,
    this.onTap,
    this.enabled = true,
    this.disabledReason,
    this.busy = false,
    this.busyColor,
    this.selected = false,
    this.tooltip,
    this.subtitleMaxLines = 3,
    this.keepTrailingWhileBusy = false,
    this.retainFocusWhileBusy = false,
    super.key,
  });

  /// The title.
  final String title;

  /// While [busy], shows the spinner before [trailing] instead of replacing it.
  final bool keepTrailingWhileBusy;

  /// Keeps the row's keyboard focus while its value is being saved.
  final bool retainFocusWhileBusy;

  /// The spinner's colour while [busy].
  final Color? busyColor;

  /// Lines of the explanation before an ellipsis; null shows it whole.
  final int? subtitleMaxLines;

  /// The icon at the start (20 px standard, 24 px TV, uniform primary or error
  /// tint).
  final IconData? icon;

  /// A widget instead of [icon] (a live preview, a picture).
  final Widget? leading;

  /// The explanation (at most three lines by default).
  final String? subtitle;

  /// The explanation's colour when it reports a problem (error red).
  final Color? subtitleColor;

  /// Explicit title colour override (e.g. error red).
  final Color? titleColor;

  /// Marks this row as destructive (clear/reset/delete), tinting title, icon,
  /// and busy spinner consistently in `colorScheme.error`.
  final bool destructive;

  /// Shown at the end (value, switch, swatch, counter).
  final Widget? trailing;

  /// Whether [trailing] moves under the text on narrow rows or large text
  /// (values and counters do; a switch or slider pill stays at the end).
  final bool stackTrailing;

  /// Shown under the title row, aligned with the text (slider, chips).
  final Widget? below;

  /// The row's action; null makes the row not tappable.
  final VoidCallback? onTap;

  /// False greys the row out and ignores taps; [disabledReason] replaces
  /// the explanation.
  final bool enabled;

  /// Why the row cannot be used now.
  final String? disabledReason;

  /// Working: a spinner at the end, taps ignored.
  final bool busy;

  /// The current item of a list (e.g. the left pane of wide settings).
  final bool selected;

  /// A hint on hover (desktop).
  final String? tooltip;

  @override
  State<SettingsRow> createState() => _SettingsRowState();
}

class _SettingsRowState extends State<SettingsRow> {
  bool _focused = false;
  final FocusNode _tapFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_highlightModeChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_highlightModeChanged);
    _tapFocus.dispose();
    super.dispose();
  }

  void _highlightModeChanged(FocusHighlightMode mode) {
    if (_focused && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final rowStyle = SettingsRowStyle.maybeOf(context);
    final tv = rowStyle?.tv ?? false;
    final usable = widget.enabled && !widget.busy;
    final focusable = widget.enabled && (!widget.busy || widget.retainFocusWhileBusy);
    // InkWell ignores canRequestFocus in directional navigation. Keep a
    // display-only row out of traversal so its slider/counter receives keys.
    _tapFocus.skipTraversal = !focusable || widget.onTap == null;
    final body = theme.textTheme.bodyMedium ?? const TextStyle();
    final sizes = LiveFontSizes.of(theme.textTheme);
    final accentTitleColor = widget.titleColor ?? (widget.destructive ? colors.error : null);
    final titleStyle = body.copyWith(
      fontSize: rowStyle?.titleFontSize ?? (tv ? sizes.titleLarge : sizes.bodyLarge),
      fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w400,
      height: tv ? 1.35 : 1.4,
      color: accentTitleColor ?? (widget.selected ? colors.onSecondaryContainer : tokens.ink),
    );
    final subtitleStyle = body.copyWith(
      fontSize: rowStyle?.subtitleFontSize ?? (tv ? sizes.bodyLarge : sizes.bodySmall),
      fontWeight: FontWeight.w400,
      height: tv ? 1.4 : 1.45,
      color: widget.subtitleColor ?? tokens.inkSecondary,
    );
    final subtitle = !widget.enabled && widget.disabledReason != null ? widget.disabledReason : widget.subtitle;
    final iconColor = accentTitleColor ?? colors.primary;
    final leading =
        widget.leading ??
        (widget.icon == null
            ? null
            : Icon(
                widget.icon,
                size: rowStyle?.iconSize ?? (tv ? AppIconSizes.lg : AppIconSizes.md),
                color: iconColor,
              ));
    final spinnerColor = widget.busyColor ?? (widget.destructive ? colors.error : colors.primary);
    final spinner = SizedBox.square(
      key: const ValueKey('settings-row-busy'),
      dimension: AppIconSizes.lg,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: CircularProgressIndicator(strokeWidth: 2.5, color: spinnerColor),
      ),
    );
    final trailing = !widget.busy
        ? widget.trailing
        : widget.keepTrailingWhileBusy && widget.trailing != null
        ? Row(mainAxisSize: MainAxisSize.min, spacing: AppSpacing.xxs, children: [spinner, widget.trailing!])
        : spinner;

    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HighlightedText(widget.title, style: titleStyle),
        if (subtitle != null && subtitle.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: HighlightedText(
              subtitle,
              style: subtitleStyle,
              maxLines: widget.subtitleMaxLines,
              explanation: true,
            ),
          ),
      ],
    );

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
        final stack =
            widget.stackTrailing &&
            trailing != null &&
            (constraints.maxWidth < settingsRowNarrowWidth || scale >= settingsRowLargeText);
        final start = leading == null
            ? null
            : SizedBox(
                width: tv ? 28 : AppIconSizes.lg,
                child: Center(child: leading),
              );
        final basePadding =
            rowStyle?.rowPadding ??
            EdgeInsetsDirectional.fromSTEB(AppSpacing.md, 10, AppSpacing.sm, widget.below == null ? 10 : AppSpacing.sm);
        final resolvedPadding = basePadding.resolve(Directionality.of(context));
        final innerMinHeight = rowStyle?.minRowHeight != null
            ? (rowStyle!.minRowHeight! - resolvedPadding.vertical).clamp(0.0, double.infinity)
            : (subtitle == null || subtitle.isEmpty ? 36.0 : 44.0);
        return Padding(
          padding: basePadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: innerMinHeight),
                child: Row(
                  children: [
                    if (start != null) ...[start, const SizedBox(width: AppSpacing.md)],
                    Expanded(
                      child: stack
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [text, const SizedBox(height: 6), trailing],
                            )
                          : text,
                    ),
                    if (!stack && trailing != null) ...[const SizedBox(width: AppSpacing.sm), trailing],
                  ],
                ),
              ),
              if (widget.below case final below?)
                Padding(
                  padding: EdgeInsetsDirectional.only(start: start == null ? 0 : (tv ? 44 : 40)),
                  child: below,
                ),
            ],
          ),
        );
      },
    );

    final overlay = tokens.ink;
    Widget row = Material(
      color: widget.selected ? colors.secondaryContainer : Colors.transparent,
      borderRadius: AppRadii.listRow,
      child: InkWell(
        focusNode: _tapFocus,
        onTap: usable
            ? widget.onTap
            : focusable && widget.onTap != null
            ? () {}
            : null,
        canRequestFocus: focusable && widget.onTap != null,
        excludeFromSemantics: !usable,
        borderRadius: AppRadii.listRow,
        hoverColor: overlay.withValues(alpha: 0.06),
        highlightColor: overlay.withValues(alpha: 0.10),
        focusColor: overlay.withValues(alpha: 0.04),
        splashFactory: NoSplash.splashFactory,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: content,
      ),
    );

    if (tv) {
      // TV keeps its full 3 px #F1F3F9 focus frame strictly bounded inside the
      // row layout so adjacent rail/list cards never clip it.
      row = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: AppRadii.listRow,
          border: _focused ? Border.all(color: TvColors.focusRing, width: 3) : null,
        ),
        child: row,
      );
    } else {
      // Strictly FocusManager.highlightMode-gated FocusRing inset smoothly
      // along the 12 px row boundary so SettingsGroup never clips the halo.
      row = FocusRing(gap: -2, color: tokens.focus, child: row);
    }
    if (widget.tooltip case final tooltip?) row = Tooltip(message: tooltip, child: row);
    if (!widget.enabled) {
      row = Opacity(
        opacity: 0.38,
        child: IgnorePointer(child: ExcludeFocus(child: row)),
      );
    }
    return Semantics(enabled: usable, selected: widget.selected, child: row);
  }
}

/// A row that opens something: a page, a dialog of choices, a colour. The
/// current value (14 px, secondary colour) or [valueWidget] (a swatch) sits
/// before the mark at the end: › for a page, ⌄ for a dialog of choices
/// ([choice]).
class SettingsLinkRow extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.title,
    required this.onTap,
    this.icon,
    this.leading,
    this.subtitle,
    this.subtitleColor,
    this.titleColor,
    this.destructive = false,
    this.value,
    this.valueWidget,
    this.valueBelow = false,
    this.chevron = true,
    this.choice = false,
    this.enabled = true,
    this.disabledReason,
    this.busy = false,
    this.busyColor,
    this.selected = false,
    this.tooltip,
    this.subtitleMaxLines = 3,
    super.key,
  });

  /// The title.
  final String title;

  /// See `SettingsRow.subtitleMaxLines`.
  final int? subtitleMaxLines;

  /// The action.
  final VoidCallback? onTap;

  /// Shows [value] under the explanation in the primary colour instead of
  /// at the end (long values such as "跟随直播源（推荐）").
  final bool valueBelow;

  /// The icon.
  final IconData? icon;

  /// A widget instead of [icon].
  final Widget? leading;

  /// The explanation.
  final String? subtitle;

  /// The explanation's colour when it reports a problem.
  final Color? subtitleColor;

  /// Optional explicit title colour override.
  final Color? titleColor;

  /// Marks this row as destructive (clear/reset/delete) with error tint.
  final bool destructive;

  /// The current value.
  final String? value;

  /// A widget instead of [value] (a colour swatch).
  final Widget? valueWidget;

  /// Whether the mark at the end (› or ⌄) shows.
  final bool chevron;

  /// The row picks one of a few values in a dialog: ⌄ instead of ›.
  final bool choice;

  /// See `SettingsRow.enabled`.
  final bool enabled;

  /// See `SettingsRow.disabledReason`.
  final String? disabledReason;

  /// See `SettingsRow.busy`.
  final bool busy;

  /// See `SettingsRow.busyColor`.
  final Color? busyColor;

  /// See `SettingsRow.selected`.
  final bool selected;

  /// See `SettingsRow.tooltip`.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final tv = SettingsRowStyle.tvOf(context);
    final value = this.value;
    final below = valueBelow && value != null && value.isNotEmpty;
    final trailing = <Widget>[
      if (valueWidget != null) Flexible(child: valueWidget!),
      if (!below && value != null && value.isNotEmpty)
        Flexible(
          child: Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(
              fontSize: settingsValueFontSize(context, tv: tv),
              fontWeight: FontWeight.w400,
              color: tokens.inkSecondary,
            ),
          ),
        ),
      if (chevron)
        Icon(
          choice ? AppIcons.choiceRow : AppIcons.navigate,
          size: choice ? AppIconSizes.md : AppIconSizes.lg,
          color: tokens.inkSecondary,
        ),
    ];
    return SettingsRow(
      title: title,
      icon: icon,
      leading: leading,
      subtitle: subtitle,
      subtitleColor: subtitleColor,
      titleColor: titleColor,
      destructive: destructive,
      enabled: enabled,
      disabledReason: disabledReason,
      busy: busy,
      busyColor: busyColor,
      selected: selected,
      tooltip: tooltip,
      subtitleMaxLines: subtitleMaxLines,
      onTap: onTap,
      // Only a value moves under the title when narrow; a lone chevron stays
      // at the end.
      stackTrailing: valueWidget != null || (!below && value != null && value.isNotEmpty),
      below: below
          ? Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                value,
                style: (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(
                  fontSize: settingsValueFontSize(context, tv: tv),
                  fontWeight: FontWeight.w600,
                  color: colors.primary,
                ),
              ),
            )
          : null,
      trailing: trailing.isEmpty
          ? null
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Row(mainAxisSize: MainAxisSize.min, spacing: AppSpacing.xxs, children: trailing),
            ),
    );
  }
}

/// A switch row: a tap anywhere on the row switches it.
class SettingsSwitchRow extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.title,
    required this.value,
    required this.onChanged,
    this.icon,
    this.leading,
    this.subtitle,
    this.subtitleColor,
    this.enabled = true,
    this.disabledReason,
    this.busy = false,
    this.subtitleMaxLines = 3,
    super.key,
  });

  /// The title.
  final String title;

  /// See `SettingsRow.subtitleMaxLines`.
  final int? subtitleMaxLines;

  /// On or off.
  final bool value;

  /// Receives the new value; null disables the row.
  final ValueChanged<bool>? onChanged;

  /// The icon.
  final IconData? icon;

  /// A widget instead of [icon].
  final Widget? leading;

  /// The explanation.
  final String? subtitle;

  /// The explanation's colour when it reports a problem.
  final Color? subtitleColor;

  /// See `SettingsRow.enabled`.
  final bool enabled;

  /// See `SettingsRow.disabledReason`.
  final String? disabledReason;

  /// See `SettingsRow.busy`.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final usable = enabled && onChanged != null && !busy;
    final row = SettingsRow(
      title: title,
      icon: icon,
      leading: leading,
      subtitle: subtitle,
      subtitleColor: subtitleColor,
      enabled: enabled && onChanged != null,
      disabledReason: disabledReason,
      busy: busy,
      keepTrailingWhileBusy: true,
      subtitleMaxLines: subtitleMaxLines,
      stackTrailing: false,
      onTap: usable ? () => onChanged!(!value) : null,
      // The row takes the taps and the focus; the switch only shows state.
      trailing: ExcludeFocus(
        child: IgnorePointer(
          child: Switch(value: value, onChanged: usable ? (_) {} : null),
        ),
      ),
    );
    if (!SettingsRowStyle.tvOf(context)) return row;
    // The remote: ← off, → on; either is taken so focus stays in the column.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
        final on = switch (event.logicalKey) {
          LogicalKeyboardKey.arrowLeft => false,
          LogicalKeyboardKey.arrowRight => true,
          _ => null,
        };
        if (on == null) return KeyEventResult.ignored;
        if (usable && on != value) onChanged!(on);
        return KeyEventResult.handled;
      },
      child: row,
    );
  }
}

/// An RTL-safe slider row with a right-aligned (end-aligned) tabular value
/// pill that never overlaps the subtitle, and directional track stop markers.
class SettingsSliderRow extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.label,
    required this.onChanged,
    this.onChangeEnd,
    this.divisions,
    this.marks = const [],
    this.icon,
    this.leading,
    this.subtitle,
    this.below,
    this.enabled = true,
    this.disabledReason,
    super.key,
  });

  /// The title.
  final String title;

  /// The value shown.
  final double value;

  /// The range.
  final double min;

  /// The range.
  final double max;

  /// The pill's text ("100%", "12px", "-6.0 dB").
  final String label;

  /// Every move.
  final ValueChanged<double>? onChanged;

  /// The end of a drag.
  final ValueChanged<double>? onChangeEnd;

  /// Steps of the slider.
  final int? divisions;

  /// Values marked on the track (the usual stops).
  final List<double> marks;

  /// The icon.
  final IconData? icon;

  /// A widget instead of [icon].
  final Widget? leading;

  /// The explanation.
  final String? subtitle;

  /// Shown under the slider (an example text).
  final Widget? below;

  /// See `SettingsRow.enabled`.
  final bool enabled;

  /// See `SettingsRow.disabledReason`.
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final sizes = LiveFontSizes.of(theme.textTheme);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final pill = DecoratedBox(
      key: const ValueKey('settings-slider-pill'),
      decoration: BoxDecoration(color: tokens.brandSoft, borderRadius: AppRadii.sm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            textAlign: TextAlign.end,
            style: (theme.textTheme.bodyMedium ?? const TextStyle()).tabular.copyWith(
              fontSize:
                  SettingsRowStyle.maybeOf(context)?.valueFontSize ??
                  (SettingsRowStyle.tvOf(context) ? sizes.titleMedium : sizes.bodyMedium),
              fontWeight: FontWeight.w600,
              color: colors.primary,
            ),
          ),
        ),
      ),
    );
    final span = max - min;
    final slider = SliderTheme(
      data: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: colors.primary,
        inactiveTrackColor: colors.primary.withValues(alpha: 0.18),
        thumbColor: colors.primary,
        overlayColor: colors.primary.withValues(alpha: 0.12),
        thumbShape: const RoundSliderThumbShape(elevation: 0, pressedElevation: 0),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        showValueIndicator: ShowValueIndicator.never,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (marks.isNotEmpty && span > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: Padding(
                  // Material's slider keeps the overlay radius (24) free at
                  // both ends.
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                  child: LayoutBuilder(
                    builder: (context, constraints) => Stack(
                      children: [
                        for (final mark in marks)
                          PositionedDirectional(
                            start: constraints.maxWidth * ((mark - min) / span).clamp(0, 1) - 3,
                            top: constraints.maxHeight / 2 - 3,
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: colors.primary.withValues(alpha: 0.45),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          // Settings form a vertical list on every device. Keep Up/Down
          // for navigation; Left/Right still adjust this horizontal value.
          MediaQuery(
            data: MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: enabled ? onChanged : null,
              onChangeEnd: enabled ? onChangeEnd : null,
            ),
          ),
        ],
      ),
    );
    return SettingsRow(
      title: title,
      icon: icon,
      leading: leading,
      subtitle: subtitle,
      enabled: enabled,
      disabledReason: disabledReason,
      stackTrailing: false,
      trailing: pill,
      below: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Transform.translate(offset: Offset(rtl ? 14 : -14, 0), child: slider),
          ?below,
        ],
      ),
    );
  }
}

/// A counter row: the outlined [CounterControl] at the end; − and + change
/// the value by one step (held, they repeat), the number opens a field to
/// type it ([onValueTap]).
class SettingsCounterRow extends StatefulWidget {
  /// Creates the row.
  const new({
    required this.title,
    required this.value,
    required this.onDecrease,
    required this.onIncrease,
    required this.decreaseTooltip,
    required this.increaseTooltip,
    this.onValueTap,
    this.icon,
    this.leading,
    this.subtitle,
    this.enabled = true,
    this.disabledReason,
    this.valueKey,
    this.decreaseKey,
    this.increaseKey,
    this.subtitleMaxLines = 3,
    super.key,
  });

  /// The title.
  final String title;

  /// See `SettingsRow.subtitleMaxLines`.
  final int? subtitleMaxLines;

  /// The value as shown ("6 px").
  final String value;

  /// One step down; null at the minimum.
  final VoidCallback? onDecrease;

  /// One step up; null at the maximum.
  final VoidCallback? onIncrease;

  /// The − button's name.
  final String decreaseTooltip;

  /// The + button's name.
  final String increaseTooltip;

  /// A tap on the number.
  final VoidCallback? onValueTap;

  /// The icon.
  final IconData? icon;

  /// A widget instead of [icon].
  final Widget? leading;

  /// The explanation.
  final String? subtitle;

  /// See `SettingsRow.enabled`.
  final bool enabled;

  /// See `SettingsRow.disabledReason`.
  final String? disabledReason;

  /// Keys of the number and the buttons (tests).
  final Key? valueKey;

  /// Key of the − button.
  final Key? decreaseKey;

  /// Key of the + button.
  final Key? increaseKey;

  @override
  State<SettingsCounterRow> createState() => _SettingsCounterRowState();
}

class _SettingsCounterRowState extends State<SettingsCounterRow> {
  @override
  Widget build(BuildContext context) {
    final widget = this.widget;
    return SettingsRow(
      title: widget.title,
      icon: widget.icon,
      leading: widget.leading,
      subtitle: widget.subtitle,
      enabled: widget.enabled,
      disabledReason: widget.disabledReason,
      subtitleMaxLines: widget.subtitleMaxLines,
      trailing: CounterControl(
        value: widget.value,
        semanticLabel: widget.title,
        decreaseTooltip: widget.decreaseTooltip,
        increaseTooltip: widget.increaseTooltip,
        onDecrease: widget.onDecrease,
        onIncrease: widget.onIncrease,
        onValueTap: widget.onValueTap,
        enabled: widget.enabled,
        valueKey: widget.valueKey,
        decreaseKey: widget.decreaseKey,
        increaseKey: widget.increaseKey,
      ),
    );
  }
}

/// One short option of a [SettingsChipsRow].
typedef SettingsChip<T> = ({T value, String label, Key? key});

/// Two or three short options laid out on the row; the chosen one is filled
/// and ticked.
class SettingsChipsRow<T> extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.title,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.icon,
    this.subtitle,
    this.enabled = true,
    super.key,
  });

  /// The title.
  final String title;

  /// The options.
  final List<SettingsChip<T>> options;

  /// The current option.
  final T? selected;

  /// Receives the picked option.
  final ValueChanged<T>? onSelected;

  /// The icon.
  final IconData? icon;

  /// The explanation.
  final String? subtitle;

  /// See `SettingsRow.enabled`.
  final bool enabled;

  @override
  Widget build(BuildContext context) => SettingsRow(
    title: title,
    icon: icon,
    subtitle: subtitle,
    enabled: enabled,
    below: Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: SettingsChoiceChips<T>(options: options, selected: selected, onSelected: onSelected),
    ),
  );
}

/// The chips of [SettingsChipsRow], also used alone (presets).
class SettingsChoiceChips<T> extends StatelessWidget {
  /// Creates the chips.
  const new({required this.options, required this.selected, required this.onSelected, super.key});

  /// The options.
  final List<SettingsChip<T>> options;

  /// The current option.
  final T? selected;

  /// Receives the picked option.
  final ValueChanged<T>? onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.xs,
    runSpacing: AppSpacing.xs,
    children: [
      for (final option in options)
        AppChip(
          key: option.key,
          label: option.label,
          selected: option.value == selected,
          onSelected: onSelected == null ? null : () => onSelected!(option.value),
        ),
    ],
  );
}

/// A round colour swatch at the end of a colour row (28 px).
class SettingsSwatch extends StatelessWidget {
  /// Creates the swatch.
  const new(this.color, {this.size = 28, super.key});

  /// The colour.
  final Color color;

  /// Its diameter.
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: LiveColorTokens.of(context).borderStrong),
    ),
  );
}

/// The settings search field (pill shape, `minHeight: 44`, never clips at 2×
/// text scale): search icon, text, built-in `✕` clear.
class SettingsSearchField extends StatelessWidget {
  /// Creates the field.
  const new({
    required this.controller,
    required this.hint,
    required this.clearTooltip,
    this.focusNode,
    this.fieldKey,
    this.clearKey,
    super.key,
  });

  /// The text.
  final TextEditingController controller;

  /// The empty field's hint ("搜索设置").
  final String hint;

  /// The clear button's name.
  final String clearTooltip;

  /// The focus (Ctrl+F moves it here).
  final FocusNode? focusNode;

  /// Key of the text field.
  final Key? fieldKey;

  /// Key of the clear button.
  final Key? clearKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final size = SettingsRowStyle.maybeOf(context)?.valueFontSize ?? theme.textTheme.bodyLarge?.fontSize;
    final idleBorder = OutlineInputBorder(
      borderRadius: AppRadii.pill,
      borderSide: BorderSide(color: tokens.borderSubtle),
    );
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, _) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: TextField(
          key: fieldKey,
          controller: controller,
          focusNode: focusNode,
          textInputAction: TextInputAction.search,
          style: TextStyle(fontSize: size, fontWeight: FontWeight.w400, color: tokens.ink),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: TextStyle(fontSize: size, fontWeight: FontWeight.w400, color: tokens.inkMuted),
            filled: true,
            fillColor: tokens.surface2,
            contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            prefixIcon: Icon(AppIcons.searchField, size: AppIconSizes.md, color: tokens.inkSecondary),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    key: clearKey,
                    tooltip: clearTooltip,
                    icon: Icon(AppIcons.clearQuery, size: AppIconSizes.md, color: tokens.inkSecondary),
                    onPressed: controller.clear,
                  ),
            border: idleBorder,
            enabledBorder: idleBorder,
            focusedBorder: OutlineInputBorder(
              borderRadius: AppRadii.pill,
              borderSide: BorderSide(color: colors.primary, width: 1.5),
            ),
          ),
        ),
      ),
    );
  }
}
