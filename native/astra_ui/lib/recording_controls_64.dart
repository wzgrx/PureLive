import 'package:material_ui/material_ui.dart';

/// Visual styling tokens for shared 6.4 recording status filter chips.
///
/// All colors and text styles are supplied explicitly by the caller so the
/// widget renders consistently across Studio and the
/// production host (`package:material_ui`) without relying on ambient theme
/// ancestors.
class RecordingStatusFilterStyle64 {
  const RecordingStatusFilterStyle64({
    required this.backgroundColor,
    required this.selectedColor,
    required this.borderColor,
    required this.selectedBorderColor,
    required this.labelStyle,
    required this.selectedLabelStyle,
    this.focusBorderColor,
    this.interactionColor,
    this.borderRadius = 10.0,
    this.borderWidth = 1.0,
    this.focusBorderWidth = 1.8,
    this.minHeight = 32.0,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
  });

  final Color backgroundColor;
  final Color selectedColor;
  final Color borderColor;
  final Color selectedBorderColor;
  final TextStyle labelStyle;
  final TextStyle selectedLabelStyle;
  final Color? focusBorderColor;
  final Color? interactionColor;
  final double borderRadius;
  final double borderWidth;
  final double focusBorderWidth;
  final double minHeight;
  final EdgeInsetsGeometry padding;
}

/// Data model for a single status filter option rendered by
/// [RecordingStatusFilterBar64].
class RecordingStatusFilterItem64 {
  const RecordingStatusFilterItem64({
    this.key,
    required this.label,
    required this.selected,
    this.onSelected,
    this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
  });

  final Key? key;
  final String label;
  final bool selected;
  final VoidCallback? onSelected;
  final String? semanticLabel;
  final FocusNode? focusNode;
  final bool autofocus;
}

/// Shared status filter chip with self-supplied [Material] surface and
/// keyboard / TV remote focus handling.
///
/// Can be mounted individually (for example inside Studio's `Part64` workbench
/// lanes) or composed in a row/wrap via [RecordingStatusFilterBar64].
class RecordingStatusFilterChip64 extends StatefulWidget {
  const RecordingStatusFilterChip64({
    super.key,
    required this.label,
    required this.selected,
    required this.style,
    this.onSelected,
    this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
  });

  final String label;
  final bool selected;
  final RecordingStatusFilterStyle64 style;
  final VoidCallback? onSelected;
  final String? semanticLabel;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  State<RecordingStatusFilterChip64> createState() =>
      _RecordingStatusFilterChip64State();
}

class _RecordingStatusFilterChip64State
    extends State<RecordingStatusFilterChip64> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final selected = widget.selected;
    final enabled = widget.onSelected != null;
    final accent =
        style.interactionColor ??
        style.focusBorderColor ??
        style.selectedBorderColor;
    final borderColor = _focused
        ? (style.focusBorderColor ?? style.selectedBorderColor)
        : (selected ? style.selectedBorderColor : style.borderColor);
    final borderWidth = _focused ? style.focusBorderWidth : style.borderWidth;
    final resolvedTextStyle = DefaultTextStyle.of(context).style.merge(
      selected ? style.selectedLabelStyle : style.labelStyle,
    );
    final radius = BorderRadius.circular(style.borderRadius);

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: widget.semanticLabel,
      child: Material(
        color: selected ? style.selectedColor : style.backgroundColor,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        textStyle: resolvedTextStyle,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: borderColor, width: borderWidth),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onSelected,
          focusNode: widget.focusNode,
          autofocus: widget.autofocus,
          canRequestFocus: enabled,
          borderRadius: radius,
          hoverColor: accent.withValues(alpha: 0.08),
          focusColor: accent.withValues(alpha: 0.12),
          highlightColor: accent.withValues(alpha: 0.10),
          splashColor: accent.withValues(alpha: 0.14),
          splashFactory: InkRipple.splashFactory,
          onFocusChange: (focused) {
            if (_focused != focused) {
              setState(() => _focused = focused);
            }
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: style.minHeight),
            child: Padding(
              padding: style.padding,
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  widget.label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: resolvedTextStyle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared status filter bar layout backed by [RecordingStatusFilterChip64].
class RecordingStatusFilterBar64 extends StatelessWidget {
  const RecordingStatusFilterBar64({
    super.key,
    required this.items,
    required this.style,
    this.padding = EdgeInsets.zero,
    this.spacing = 6.0,
    this.runSpacing = 6.0,
    this.alignment = WrapAlignment.start,
  });

  final List<RecordingStatusFilterItem64> items;
  final RecordingStatusFilterStyle64 style;
  final EdgeInsetsGeometry padding;
  final double spacing;
  final double runSpacing;
  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Wrap(
        spacing: spacing,
        runSpacing: runSpacing,
        alignment: alignment,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final item in items)
            RecordingStatusFilterChip64(
              key: item.key,
              label: item.label,
              selected: item.selected,
              style: style,
              onSelected: item.onSelected,
              semanticLabel: item.semanticLabel,
              focusNode: item.focusNode,
              autofocus: item.autofocus,
            ),
        ],
      ),
    );
  }
}

/// Visual styling tokens for the shared 6.4 recording empty list region.
class RecordingEmptyStateStyle64 {
  const RecordingEmptyStateStyle64({
    required this.iconColor,
    this.iconBackgroundColor,
    this.iconBorderColor,
    this.iconBadgeRadius = 14.0,
    this.iconBadgeSize = 56.0,
    this.iconSize = 28.0,
    this.titleStyle,
    this.subtitleStyle,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
    this.maxWidth = 380.0,
    this.iconSpacing = 12.0,
    this.subtitleSpacing = 6.0,
    this.actionSpacing = 14.0,
  });

  final Color iconColor;
  final Color? iconBackgroundColor;
  final Color? iconBorderColor;
  final double iconBadgeRadius;
  final double iconBadgeSize;
  final double iconSize;
  final TextStyle? titleStyle;
  final TextStyle? subtitleStyle;
  final EdgeInsetsGeometry padding;
  final double maxWidth;
  final double iconSpacing;
  final double subtitleSpacing;
  final double actionSpacing;
}

/// Shared empty list region for recording tasks, filtered empty results, and
/// saved files.
///
/// Uses caller-provided text, icon, style, and [action] slot so both Studio
/// and production host share the same layout without cross-theme dependencies.
class RecordingEmptyState64 extends StatelessWidget {
  const RecordingEmptyState64({
    super.key,
    this.contentKey,
    this.icon,
    this.showIcon = true,
    required this.title,
    this.subtitle,
    this.action,
    required this.style,
  });

  final Key? contentKey;
  final IconData? icon;
  final bool showIcon;
  final String title;
  final String? subtitle;
  final Widget? action;
  final RecordingEmptyStateStyle64 style;

  @override
  Widget build(BuildContext context) {
    final hasBadgeDecoration =
        style.iconBackgroundColor != null || style.iconBorderColor != null;
    return Padding(
      padding: style.padding,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: style.maxWidth),
          child: Column(
            key: contentKey,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showIcon && icon != null) ...[
                if (hasBadgeDecoration)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: style.iconBackgroundColor,
                      borderRadius: BorderRadius.circular(
                        style.iconBadgeRadius,
                      ),
                      border: style.iconBorderColor == null
                          ? null
                          : Border.all(color: style.iconBorderColor!),
                    ),
                    child: SizedBox.square(
                      dimension: style.iconBadgeSize,
                      child: Center(
                        child: Icon(
                          icon,
                          size: style.iconSize,
                          color: style.iconColor,
                        ),
                      ),
                    ),
                  )
                else
                  Icon(icon, size: style.iconSize, color: style.iconColor),
                SizedBox(height: style.iconSpacing),
              ],
              Text(title, style: style.titleStyle, textAlign: TextAlign.center),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                SizedBox(height: style.subtitleSpacing),
                Text(
                  subtitle!,
                  style: style.subtitleStyle,
                  textAlign: TextAlign.center,
                ),
              ],
              if (action != null) ...[
                SizedBox(height: style.actionSpacing),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
