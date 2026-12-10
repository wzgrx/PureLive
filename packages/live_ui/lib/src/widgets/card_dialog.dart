import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/theme/text_styles.dart';
import 'package:live_ui/src/widgets/app_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// A button of a [CardDialog] (12 px outlined action button with icon + label).
@immutable
final class CardDialogAction {
  /// Creates the button.
  const new({required this.label, required this.icon, required this.onPressed, this.key, this.danger = false});

  /// The button's key (tests find it by this).
  final Key? key;

  /// Its words.
  final String label;

  /// Its icon.
  final IconData icon;

  /// What it does.
  final VoidCallback onPressed;

  /// Drawn in the error colour (removing something).
  final bool danger;
}

/// Thin [AppModalDialog] ([AppDialog]) preset opened on long press or right
/// click of room and area cards, keeping full backward compatibility while
/// enforcing the v6.0 16 px dialog frame, 12 px action buttons, and 14 px
/// minimum popup text floor.
class CardDialog extends StatelessWidget {
  /// Creates the dialog.
  const new({
    required this.leading,
    required this.title,
    required this.closeLabel,
    this.subtitle,
    this.detail,
    this.body,
    this.actions = const [],
    this.trailing,
    super.key,
  });

  /// The picture before the title (a platform logo).
  final Widget leading;

  /// The streamer or the area.
  final String title;

  /// "platform · room id" or "platform · category"; selectable.
  final String? subtitle;

  /// A further line under the subtitle (the history's watch time).
  final String? detail;

  /// The whole title of a room.
  final String? body;

  /// Rows of buttons.
  final List<List<CardDialogAction>> actions;

  /// The words of the close button.
  final String closeLabel;

  /// The button after "关闭".
  final Widget? trailing;

  /// The widest the dialog gets.
  static const double maxWidth = appDialogMaxWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final styles = AppTextStyles(theme);
    final muted = styles.t14.regular.copyWith(color: tokens.inkSecondary, height: 1.4).tabular;

    Widget button(CardDialogAction action) => OutlinedButton.icon(
      key: action.key,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        backgroundColor: tokens.surface2,
        foregroundColor: action.danger ? scheme.error : scheme.primary,
        side: BorderSide(color: action.danger ? scheme.error.withValues(alpha: 0.35) : tokens.borderSubtle),
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
        textStyle: styles.t14.emphasis,
      ),
      onPressed: action.onPressed,
      icon: Icon(action.icon, size: 18),
      label: Text(action.label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );

    final body = this.body;
    return AppDialog(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: AppSpacing.sm,
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tokens.surface2,
                  shape: BoxShape.circle,
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: ClipRRect(borderRadius: AppRadii.xs, child: leading),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      key: const ValueKey('card-dialog-title'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: styles.t16.emphasis.copyWith(color: tokens.ink),
                    ),
                    if (subtitle case final text? when text.isNotEmpty)
                      SelectableText(text, key: const ValueKey('card-dialog-subtitle'), maxLines: 1, style: muted),
                    if (detail case final text? when text.isNotEmpty)
                      Text(text, key: const ValueKey('card-dialog-detail'), style: muted),
                  ],
                ),
              ),
            ],
          ),
          if (body != null)
            Container(
              key: const ValueKey('card-dialog-body'),
              margin: const EdgeInsets.only(top: AppSpacing.md),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              decoration: BoxDecoration(
                color: tokens.surface2,
                borderRadius: AppRadii.md,
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Text(body, style: styles.t14.regular.copyWith(color: tokens.ink, height: 1.45)),
            ),
          for (final (index, row) in actions.indexed)
            Padding(
              padding: EdgeInsets.only(top: index == 0 ? AppSpacing.md : AppSpacing.xs),
              child: Row(
                spacing: AppSpacing.xs,
                children: [for (final action in row) Expanded(child: button(action))],
              ),
            ),
        ],
      ),
      actions: [
        DialogCancelButton(
          key: const ValueKey('card-dialog-close'),
          label: closeLabel,
          onPressed: () => Navigator.pop(context),
        ),
        ?trailing,
      ],
    );
  }
}
