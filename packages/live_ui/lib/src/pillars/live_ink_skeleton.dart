import 'package:live_ui/src/pillars/live_spring_physics.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';

enum _SkeletonKind { cards, roomGrid, inline }

/// Layout-isomorphic structured skeleton placeholders that settle smoothly
/// without hanging `pumpAndSettle`.
class LiveInkSkeleton extends StatelessWidget {
  const new _(this._kind, {this.itemCount = 3, this.height = 56, this.label, super.key});

  /// Stacked card list skeleton.
  const new cards({int count = 3, String? label, Key? key})
    : this._(_SkeletonKind.cards, itemCount: count, label: label, key: key);

  /// Two-column room grid skeleton.
  const new roomGrid({int count = 4, String? label, Key? key})
    : this._(_SkeletonKind.roomGrid, itemCount: count, label: label, key: key);

  /// Compact inline skeleton block inside sheets and diagnostics cards.
  const new inline({double height = 56, String? label, Key? key})
    : this._(_SkeletonKind.inline, height: height, label: label, key: key);

  final _SkeletonKind _kind;

  /// Number of placeholder rows/cards.
  final int itemCount;

  /// Fixed height for the inline variant.
  final double height;

  /// Optional caption rendered above or inside the skeleton.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final motion = LivePillarConfig.motionProfileOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: motion.isInstant ? 1 : 0.45, end: 1),
      duration: motion.isInstant ? Duration.zero : const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (ctx, pulse, child) => Opacity(opacity: (0.72 + 0.28 * pulse).clamp(0, 1), child: child),
      child: switch (_kind) {
        _SkeletonKind.cards => _buildCards(tokens, isDark),
        _SkeletonKind.roomGrid => _buildGrid(tokens, isDark),
        _SkeletonKind.inline => _buildInline(tokens, isDark),
      },
    );
  }

  Widget _bar(LiveColorTokens tokens, {required bool isDark, required double widthFactor, double h = 11}) =>
      FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: widthFactor.clamp(0.15, 1),
        child: Container(
          height: h,
          decoration: BoxDecoration(
            color: tokens.inkMuted.withValues(alpha: isDark ? 0.28 : 0.22),
            borderRadius: BorderRadius.circular(5),
          ),
        ),
      );

  Widget _buildCards(LiveColorTokens tokens, bool isDark) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (label != null && label!.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            label!,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tokens.inkMuted),
          ),
        ),
      for (var i = 0; i < itemCount; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: tokens.surface2,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _bar(tokens, isDark: isDark, widthFactor: i.isEven ? 0.56 : 0.42, h: 12),
              const SizedBox(height: 8),
              _bar(tokens, isDark: isDark, widthFactor: 0.86, h: 10),
            ],
          ),
        ),
    ],
  );

  Widget _buildGrid(LiveColorTokens tokens, bool isDark) => Wrap(
    spacing: 10,
    runSpacing: 10,
    children: [
      for (var i = 0; i < itemCount; i++)
        SizedBox(
          width: 156,
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: tokens.surface2,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.inkMuted.withValues(alpha: isDark ? 0.22 : 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _bar(tokens, isDark: isDark, widthFactor: 0.78),
                const SizedBox(height: 5),
                _bar(tokens, isDark: isDark, widthFactor: 0.48, h: 9.5),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _buildInline(LiveColorTokens tokens, bool isDark) => Container(
    height: height,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: tokens.surface2,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: tokens.borderSubtle),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (label != null && label!.isNotEmpty)
          Text(
            label!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tokens.inkSecondary),
          )
        else ...[
          _bar(tokens, isDark: isDark, widthFactor: 0.48),
          const SizedBox(height: 7),
          _bar(tokens, isDark: isDark, widthFactor: 0.82, h: 9.5),
        ],
      ],
    ),
  );
}
