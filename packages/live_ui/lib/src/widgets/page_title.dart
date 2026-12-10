import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/text_styles.dart';
import 'package:material_ui/material_ui.dart';

/// A page's name with an optional short line beneath it for an `AppBar`'s
/// title (`DS-064`): unified onto PureLive v6.0's canonical `18 / w600` page
/// title role (`context.textStyles.title`) and `12 / w400` secondary caption
/// (`context.textStyles.caption`).
class PageTitle extends StatelessWidget {
  /// Creates the title.
  const new({required this.title, this.subtitle, this.centred = false, super.key});

  /// Both lines centred (give the app bar `centerTitle: true`).
  final bool centred;

  /// The page's name.
  final String title;

  /// The line under it; none shows only the name.
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final styles = context.textStyles;
    final line = subtitle;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centred ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Text(
          title,
          key: const ValueKey('page-title'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: styles.title.copyWith(height: 1.3, color: tokens.ink),
        ),
        if (line != null && line.isNotEmpty)
          Text(
            line,
            key: const ValueKey('page-subtitle'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: styles.caption.copyWith(color: tokens.inkSecondary, height: 1.3),
          ),
      ],
    );
  }
}
