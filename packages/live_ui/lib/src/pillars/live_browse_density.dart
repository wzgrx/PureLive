import 'dart:math' as math;

import 'package:live_ui/src/pillars/live_motion_bar.dart';
import 'package:live_ui/src/pillars/live_viewport_safe.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Three-tier browsing density for PureLive room lists, scaling from immersive
/// large covers to ultra-fast 10,000+ followed-room table scanning.
enum LiveBrowseDensity {
  /// Large immersive cover showcase (`沉浸大图`).
  gallery('gallery', '沉浸大图', 'Gallery'),

  /// Balanced standard room grid (`均衡网格`, default).
  balanced('balanced', '均衡网格', 'Balanced'),

  /// High-density single-row geek table without cover decode (`极客密表`).
  compactTable('compactTable', '极客密表', 'Compact');

  new(this.id, this.labelZh, this.labelEn);

  /// Persisted storage identifier.
  final String id;

  /// Simplified Chinese display name.
  final String labelZh;

  /// English display name.
  final String labelEn;

  /// Localized display label.
  String label({required bool chinese}) => chinese ? labelZh : labelEn;

  /// Parses [raw] into a [LiveBrowseDensity], defaulting to [balanced].
  static LiveBrowseDensity fromId(String? raw) =>
      values.firstWhere((d) => d.id == raw, orElse: () => LiveBrowseDensity.balanced);
}

/// Deterministic layout metrics computed for a [LiveBrowseDensity] and viewport.
@immutable
final class LiveBrowseDensityMetrics {
  /// Creates computed layout metrics.
  const new({
    required this.density,
    required this.columns,
    required this.itemWidth,
    required this.rowHeight,
    required this.spacing,
    required this.showCover,
  });

  /// Computes responsive columns, tile width, and row height scaled cleanly for [textScale].
  factory compute({
    required LiveBrowseDensity density,
    required double viewportWidth,
    double textScale = 1,
    double horizontalPadding = 12,
  }) {
    final safeW = math.max<double>(260, viewportWidth);
    final safeScale = textScale.clamp(0.85, 2.0);
    final spacing = switch (density) {
      LiveBrowseDensity.gallery => safeW >= 600 ? 16.0 : 12.0,
      LiveBrowseDensity.balanced => safeW >= 600 ? 14.0 : 10.0,
      LiveBrowseDensity.compactTable => 6.0,
    };
    final columns = switch (density) {
      LiveBrowseDensity.gallery => safeW < 640 ? 1 : (safeW < 1080 ? 2 : 3),
      LiveBrowseDensity.balanced => safeW < 600 ? 2 : (safeW < 960 ? 3 : (safeW < 1360 ? 4 : 5)),
      LiveBrowseDensity.compactTable => safeW < 760 ? 1 : (safeW < 1260 ? 2 : 3),
    };
    final usableW = math.max<double>(120, safeW - horizontalPadding * 2 - spacing * (columns - 1));
    final itemWidth = usableW / columns;
    final rowHeight = switch (density) {
      LiveBrowseDensity.gallery => itemWidth * 9 / 16 + 68 * safeScale,
      LiveBrowseDensity.balanced => itemWidth * 9 / 16 + 56 * safeScale,
      LiveBrowseDensity.compactTable => math.max<double>(50, 40 + 16 * safeScale),
    };
    return LiveBrowseDensityMetrics(
      density: density,
      columns: columns,
      itemWidth: itemWidth,
      rowHeight: rowHeight,
      spacing: spacing,
      showCover: density != LiveBrowseDensity.compactTable,
    );
  }

  /// Active density tier.
  final LiveBrowseDensity density;

  /// Number of columns for the current viewport.
  final int columns;

  /// Width of one card or table row.
  final double itemWidth;

  /// Main-axis extent (height) of one card or single-line compact row.
  final double rowHeight;

  /// Inter-item spacing in logical pixels.
  final double spacing;

  /// False in [LiveBrowseDensity.compactTable] to skip cover image decoding.
  final bool showCover;

  /// Builds a matching [SliverGridDelegateWithFixedCrossAxisCount].
  SliverGridDelegateWithFixedCrossAxisCount toGridDelegate() => SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    crossAxisSpacing: spacing,
    mainAxisSpacing: spacing,
    mainAxisExtent: rowHeight,
  );
}

/// High-speed single-row room table tile for [LiveBrowseDensity.compactTable].
class LiveCompactRoomTableRow extends StatelessWidget {
  /// Creates a compact table row for one live room.
  const new({
    required this.title,
    required this.anchorName,
    required this.platformName,
    required this.isLive,
    this.audienceText,
    this.durationText,
    this.alertLabel,
    this.onTap,
    this.onLongPress,
    super.key,
  });

  /// Broadcast room title.
  final String title;

  /// Streamer nickname.
  final String anchorName;

  /// Platform display label.
  final String platformName;

  /// Live broadcast status indicator.
  final bool isLive;

  /// Optional formatted audience count.
  final String? audienceText;

  /// Optional live duration caption.
  final String? durationText;

  /// Optional single anomaly badge (color budget `<= 1`).
  final String? alertLabel;

  /// Opens the room.
  final VoidCallback? onTap;

  /// Opens room actions menu.
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: tokens.borderSubtle, width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: isLive ? tokens.live : tokens.inkMuted.withValues(alpha: 0.45),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.2, fontWeight: FontWeight.w600, color: tokens.ink, height: 1.2),
                    ),
                    const SizedBox(height: 2),
                    LiveEditorialMetaLine(
                      fontSize: 11.2,
                      segments: [
                        anchorName,
                        platformName,
                        if (audienceText != null && audienceText!.isNotEmpty) audienceText!,
                        if (durationText != null && durationText!.isNotEmpty) durationText!,
                      ],
                      alertLabel: alertLabel,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ready-to-use 3-tier density switcher powered by [LiveSlidingSegmentBar].
class LiveBrowseDensityPicker extends StatelessWidget {
  /// Displays a single-thumb sliding selector for [LiveBrowseDensity].
  const new({required this.selected, required this.onChanged, this.chinese = true, this.compact = false, super.key});

  /// Currently selected browsing density.
  final LiveBrowseDensity selected;

  /// Invoked when the user picks another density tier.
  final ValueChanged<LiveBrowseDensity> onChanged;

  /// Uses Chinese labels when true, English labels when false.
  final bool chinese;

  /// Compact bar padding.
  final bool compact;

  @override
  Widget build(BuildContext context) => LiveSlidingSegmentBar<LiveBrowseDensity>(
    selected: selected,
    onChanged: onChanged,
    compact: compact,
    options: [
      for (final density in LiveBrowseDensity.values)
        LiveSegmentOption<LiveBrowseDensity>(
          key: ValueKey('live_browse_density_${density.id}'),
          value: density,
          label: density.label(chinese: chinese),
        ),
    ],
  );
}
