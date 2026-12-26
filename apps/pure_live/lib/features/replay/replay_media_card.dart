import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/rooms/archive/archive_time.dart';

/// Responsive column count for VOD and replay thumbnail card grids (`BR-099`–`BR-105`):
/// 2 columns on phones, 3 on landscape/small tablets, 4 on desktop, 5 on wide desktop.
int mediaGridColumns(double width) {
  if (width >= 1200) return 5;
  if (width >= 840) return 4;
  if (width >= 600) return 3;
  return 2;
}

/// Computes a bounded card height for a 16:9 [ReplayMediaCard] at [tileWidth]
/// and the active text scale so cards never clip or overflow at 1.5x–2.0x text.
double mediaCardExtent(BuildContext context, {required double tileWidth, bool hasTrailingAction = false}) {
  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
  final coverHeight = tileWidth * 9 / 16;
  final textHeight = (36.0 + 18.0) * scale;
  final extra = hasTrailingAction ? 6.0 : 0.0;
  return coverHeight + textHeight + 24.0 + extra;
}

/// Unified 16:9 L1 thumbnail card for public video catalogs, replay catalogs,
/// Douyu VOD and Huya archives (`12 px` radius, `1 px` hairline, hides unknown
/// `0:00` duration badges).
class ReplayMediaCard extends StatelessWidget {
  /// Creates the media card.
  const new({
    required this.title,
    required this.cover,
    required this.subtitle,
    required this.onTap,
    this.duration,
    this.resumeLabel,
    this.trailingTooltip,
    this.trailingIcon,
    this.onTrailingTap,
    super.key,
  });

  /// Video or replay title (up to 2 lines).
  final String title;

  /// Cover image URL; empty shows a neutral placeholder.
  final String cover;

  /// Single-line author / date / metadata caption.
  final String subtitle;

  /// Card tap handler.
  final VoidCallback? onTap;

  /// Recording duration; badges are hidden when null or `<= Duration.zero` (`BR-099`).
  final Duration? duration;

  /// Optional resume progress badge shown over the cover bottom-left.
  final String? resumeLabel;

  /// Optional compact trailing icon action in the caption bar (e.g. author catalog).
  final String? trailingTooltip;

  /// Icon for [onTrailingTap].
  final IconData? trailingIcon;

  /// Callback for the compact trailing icon button.
  final VoidCallback? onTrailingTap;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final styles = context.textStyles;
    final url = normalizeImageUrl(cover);
    final showDuration = duration != null && duration! > Duration.zero;
    final showResume = resumeLabel != null && resumeLabel!.trim().isNotEmpty;

    Widget placeholder(BuildContext _) => ColoredBox(
      color: tokens.surface2,
      child: Center(child: Icon(AppIcons.play, size: 28, color: tokens.inkMuted)),
    );

    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.md,
        side: BorderSide(color: tokens.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: AppRadii.md,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (url.isEmpty)
                    placeholder(context)
                  else
                    LiveNetworkImage(url: url, placeholder: placeholder, error: placeholder, memCacheWidth: 480),
                  if (showResume)
                    Positioned(
                      left: AppSpacing.xs,
                      bottom: AppSpacing.xs,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: scheme.primary, borderRadius: AppRadii.xs),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Text(
                            resumeLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: styles.t11.emphasis.tabular.copyWith(color: scheme.onPrimary),
                          ),
                        ),
                      ),
                    ),
                  if (showDuration)
                    Positioned(
                      right: AppSpacing.xs,
                      bottom: AppSpacing.xs,
                      child: DecoratedBox(
                        decoration: const BoxDecoration(color: OnVideoColors.scrimStrong, borderRadius: AppRadii.xs),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Text(
                            vodTime(duration!),
                            maxLines: 1,
                            style: styles.t11.tabular.copyWith(color: InkOnColor.light),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: styles.t13.emphasis.copyWith(color: tokens.ink, height: 1.3),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: styles.t11Muted.tabular,
                          ),
                        ),
                        if (onTrailingTap != null && trailingIcon != null)
                          IconButton(
                            tooltip: trailingTooltip,
                            onPressed: onTrailingTap,
                            icon: Icon(trailingIcon, size: 16, color: tokens.inkSecondary),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
