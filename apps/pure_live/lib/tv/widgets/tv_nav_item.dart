import 'package:material_ui/material_ui.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';

/// An item of the TV side menu or of a list of destinations
/// (docs/A-界面设计/A17-电视界面/A17.1-电视设计系统和通用组件): the icon and the name; the current one is filled with the
/// primary container, the focused one ringed and grown (c2, c3). The menu's
/// own layout (collapsed rail, expanding on focus) is U.15b's.
class TvNavItem extends StatelessWidget {
  /// Creates the item.
  const new({
    required this.label,
    this.icon,
    this.subtitle,
    this.selected = false,
    this.onTap,
    this.onKey,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.compact = false,
    this.dense = false,
    super.key,
  });

  /// The name.
  final String label;

  /// The icon before the name.
  final IconData? icon;

  /// A second line (a playlist's channel count).
  final String? subtitle;

  /// The current destination.
  final bool selected;

  /// OK.
  final VoidCallback? onTap;

  /// Keys before the default handling.
  final TvKeyHandler? onKey;

  /// Notified when this nav item gains or loses focus.
  final ValueChanged<bool>? onFocusChange;

  /// The node.
  final FocusNode? focusNode;

  /// Takes the focus when first built.
  final bool autofocus;

  /// Only the icon, centred: the collapsed side menu (A17.2 c2).
  final bool compact;

  /// Compact vertical rhythm (`36dp` height, `20dp` icon) so all 9 Live rail
  /// destinations plus Mode & Settings fit cleanly on 720p and 1080p without slicing.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final foreground = selected ? palette.onSelected : palette.textSecondary;
    final minHeight = scale.pxTextCapped(dense ? 36 : 42, maxScale: 1.15);
    final iconSize = scale.pxTextCapped(dense ? 20 : 22, maxScale: 1.15);
    final indicatorHeight = scale.px(dense ? 16 : 18);
    return TvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      onTap: onTap,
      onKey: onKey,
      onFocusChange: onFocusChange,
      builder: (context, focused) => Container(
        constraints: BoxConstraints(minHeight: minHeight),
        padding: EdgeInsets.symmetric(horizontal: scale.px(compact ? 8 : 12), vertical: scale.px(dense ? 4 : 6)),
        decoration: BoxDecoration(
          color: selected ? palette.selected : null,
          borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
        ),
        child: compact && icon != null
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (selected) ...[
                    Container(
                      width: scale.px(3),
                      height: indicatorHeight,
                      decoration: BoxDecoration(
                        color: palette.accent,
                        borderRadius: BorderRadius.circular(scale.px(2)),
                      ),
                    ),
                    SizedBox(width: scale.px(6)),
                  ],
                  Icon(icon, color: foreground, size: iconSize),
                ],
              )
            : Row(
                children: [
                  if (selected) ...[
                    Container(
                      width: scale.px(3),
                      height: indicatorHeight,
                      decoration: BoxDecoration(
                        color: palette.accent,
                        borderRadius: BorderRadius.circular(scale.px(2)),
                      ),
                    ),
                    SizedBox(width: scale.px(8)),
                  ],
                  if (icon != null) ...[Icon(icon, color: foreground, size: iconSize), SizedBox(width: scale.px(12))],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          maxLines: subtitle == null ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: scale.font(
                            TvTextSize.body,
                            weight: selected ? FontWeight.w600 : FontWeight.w400,
                            color: selected ? palette.onSelected : palette.text,
                          ),
                        ),
                        if (subtitle case final subtitle?)
                          Text(subtitle, style: scale.font(TvTextSize.small, color: foreground)),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
