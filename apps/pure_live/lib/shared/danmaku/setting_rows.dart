import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';

// The rows of the danmaku settings (docs/A-界面设计/A07-直播间界面/A07.6-直播间弹窗) shared by the
// room's danmaku settings, its block list (U.2e c16: "行样式和弹幕设置组件统
// 一") and the settings page's block list (U.12d, choice E4).

/// A group title inside a panel: 13 points in the primary colour (U.2f),
/// with an optional note on the right ("改动立即生效", U.2e c8).
class PanelGroupTitle extends StatelessWidget {
  /// Creates the title.
  const new(this.text, {this.trailing, this.first = false, super.key});

  /// The words.
  final String text;

  /// A note on the right of the title.
  final String? trailing;

  /// Reduces top spacing when placed at the top of a panel or tab.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final title = Text(
      text,
      style: theme.textTheme.labelLarge?.emphasis.copyWith(
        fontSize: theme.textTheme.bodyMedium?.fontSize,
        color: theme.colorScheme.primary,
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.md, first ? AppSpacing.sm : AppSpacing.md, AppSpacing.md, 6),
      child: trailing == null
          ? title
          : Row(
              children: [
                Expanded(child: title),
                // At most half the line: large text wraps the note instead
                // of pushing it off the panel (A04.1).
                Flexible(
                  child: Text(
                    trailing!,
                    key: const ValueKey('panel-group-note'),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
                  ),
                ),
              ],
            ),
    );
  }
}

/// A rounded group of rows inside a panel with subtle hairline dividers
/// between sibling rows and an outer 1 px hairline border.
class PanelCard extends StatelessWidget {
  /// Creates the card.
  const new({
    required this.children,
    this.divided = true,
    this.dividerIndent = AppSpacing.md,
    this.margin = const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
    super.key,
  });

  /// The rows.
  final List<Widget> children;

  /// Inserts subtle 1 px hairline dividers between non-spacer rows.
  final bool divided;

  /// Leading inset of internal dividers.
  final double dividerIndent;

  /// Outer padding around the card.
  final EdgeInsetsGeometry margin;

  static bool _isSpacer(Widget child) => child is SizedBox && child.child == null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final rows = <Widget>[];
    if (divided && children.length > 1) {
      var hasVisibleAbove = false;
      for (final child in children) {
        final spacer = _isSpacer(child);
        if (!spacer && hasVisibleAbove) {
          rows.add(
            Padding(
              padding: EdgeInsetsDirectional.only(start: dividerIndent),
              child: Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
            ),
          );
        }
        rows.add(child);
        if (!spacer) hasVisibleAbove = true;
      }
    } else {
      rows.addAll(children);
    }
    return Padding(
      padding: margin,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: AppRadii.card,
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: Material(
          color: isDark ? tokens.surface2 : tokens.surface,
          borderRadius: AppRadii.card,
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
        ),
      ),
    );
  }
}

TextStyle? _titleStyle(ThemeData theme, {required bool enabled}) {
  final tokens = LiveColorTokens.fromTheme(theme);
  return theme.textTheme.bodyLarge?.regular.copyWith(color: enabled ? tokens.ink : tokens.ink.withValues(alpha: 0.38));
}

ValueKey<String> _rowKey(String keyPrefix, String settingKey) =>
    keyPrefix == 'danmaku' ? ValueKey('danmaku-setting-$settingKey') : ValueKey('$keyPrefix-$settingKey');

/// A row with a title (and a line under it) and a control on the right.
class SettingRow extends StatelessWidget {
  /// Creates the row; [settingKey] names its keys (`danmaku-setting-…`).
  const new({
    required this.settingKey,
    required this.title,
    required this.trailing,
    this.subtitle,
    this.leading,
    this.enabled = true,
    this.keyPrefix = 'danmaku',
    super.key,
  });

  /// The setting's name in the keys.
  final String settingKey;

  /// The title.
  final String title;

  /// The line under the title.
  final String? subtitle;

  /// Optional leading icon or badge.
  final Widget? leading;

  /// The control.
  final Widget trailing;

  /// Greyed out when false.
  final bool enabled;

  /// Prefix for widget keys (`danmaku` by default).
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    return Padding(
      key: _rowKey(keyPrefix, settingKey),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 10),
      child: Row(
        children: [
          if (leading case final icon?) ...[icon, const SizedBox(width: AppSpacing.sm)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _titleStyle(theme, enabled: enabled)),
                if (subtitle case final text?) ...[
                  const SizedBox(height: 2),
                  Text(
                    text,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: enabled ? tokens.inkSecondary : tokens.ink.withValues(alpha: 0.38),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          trailing,
        ],
      ),
    );
  }
}

/// A switch row; the whole row switches (3.x's `SwitchListTile`); a null
/// [onChanged] greys it out.
class SettingSwitchRow extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.settingKey,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.leading,
    this.keyPrefix = 'danmaku',
    super.key,
  });

  /// The setting's name in the keys.
  final String settingKey;

  /// The title.
  final String title;

  /// The line under the title.
  final String? subtitle;

  /// Optional leading icon or badge.
  final Widget? leading;

  /// On or off.
  final bool value;

  /// Switches; null greys it out.
  final ValueChanged<bool>? onChanged;

  /// Prefix for widget keys (`danmaku` by default).
  final String keyPrefix;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: FocusRing(
      borderRadius: AppRadii.sm,
      gap: -2,
      child: InkWell(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: SettingRow(
          settingKey: settingKey,
          keyPrefix: keyPrefix,
          title: title,
          subtitle: subtitle,
          leading: leading,
          enabled: onChanged != null,
          trailing: Switch(key: ValueKey('$keyPrefix-switch-$settingKey'), value: value, onChanged: onChanged),
        ),
      ),
    ),
  );
}

/// A title with its right-aligned tabular value pill and a slider under it
/// (3.x `_slider`); a null [onChanged] greys it out.
class SettingSliderRow extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.settingKey,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.display,
    required this.onChanged,
    this.divisions,
    this.subtitle,
    this.keyPrefix = 'danmaku',
    super.key,
  });

  /// The setting's name in the keys.
  final String settingKey;

  /// The title.
  final String title;

  /// Optional secondary caption under [title].
  final String? subtitle;

  /// The value.
  final double value;

  /// The lowest value.
  final double min;

  /// The highest value.
  final double max;

  /// Steps, or null for any value.
  final int? divisions;

  /// The value as shown ("16.0 px").
  final String display;

  /// Changes the value; null greys it out.
  final ValueChanged<double>? onChanged;

  /// Prefix for widget keys (`danmaku` by default).
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final enabled = onChanged != null;
    return Padding(
      key: _rowKey(keyPrefix, settingKey),
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 10, AppSpacing.md, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Greyed out, a screen reader says it is unavailable too (A05.1).
          Semantics(
            container: true,
            enabled: enabled,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: _titleStyle(theme, enabled: enabled)),
                      if (subtitle case final text?) ...[
                        const SizedBox(height: 2),
                        Text(
                          text,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: enabled ? tokens.inkSecondary : tokens.ink.withValues(alpha: 0.38),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: enabled ? tokens.brandSoft : tokens.ink.withValues(alpha: 0.06),
                    borderRadius: AppRadii.pill,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    child: Text(
                      display,
                      key: ValueKey('$keyPrefix-value-$settingKey'),
                      style: theme.textTheme.labelMedium?.emphasis.tabular.copyWith(
                        color: enabled ? scheme.primary : tokens.ink.withValues(alpha: 0.38),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Slider(
            key: ValueKey('$keyPrefix-slider-$settingKey'),
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            semanticFormatterCallback: (_) => '$title, $display',
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Canonical alias for [SettingCounterRow].
typedef SettingStepperRow = SettingCounterRow;

/// A title with a − value + stepper (3.x `_counter`, `CountButton`); a null
/// [onChanged] greys it out.
class SettingCounterRow extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.settingKey,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.subtitle,
    this.keyPrefix = 'danmaku',
    super.key,
  });

  /// The setting's name in the keys.
  final String settingKey;

  /// The title.
  final String title;

  /// Optional secondary caption under [title].
  final String? subtitle;

  /// The value.
  final int value;

  /// The lowest value.
  final int min;

  /// The highest value.
  final int max;

  /// Changes the value; null greys it out.
  final ValueChanged<int>? onChanged;

  /// Prefix for widget keys (`danmaku` by default).
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    // The outlined counter (U.1c c10): greyed out, not hidden, when off.
    return SettingRow(
      settingKey: settingKey,
      keyPrefix: keyPrefix,
      title: title,
      subtitle: subtitle,
      enabled: enabled,
      trailing: IgnorePointer(
        ignoring: !enabled,
        child: FocusRing(
          borderRadius: AppRadii.sm,
          child: CountButton(
            key: ValueKey('$keyPrefix-counter-$settingKey'),
            minValue: min,
            maxValue: max,
            selectedValue: value,
            enabled: enabled,
            semanticLabel: title,
            decrementSemanticLabel: i18n('decrease_value', args: {'label': title}),
            incrementSemanticLabel: i18n('increase_value', args: {'label': title}),
            onChanged: (next) => onChanged?.call(next),
          ),
        ),
      ),
    );
  }
}
