import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The status chips and the message lanes consume the same geometry. Each
/// occupied edge reserves the tallest chip on that edge, not a sum of widths.
/// Heights are fixed before battery / bitrate samples arrive.
@immutable
class PlaybackStatusLayout {
  const PlaybackStatusLayout._(this.padding, this.heights, this.clearance);
  static const hidden = PlaybackStatusLayout._(
    EdgeInsets.zero,
    {},
    EdgeInsets.zero,
  );
  final EdgeInsets padding;
  final Map<Alignment, double> heights;
  final EdgeInsets clearance;
  bool get visible => heights.isNotEmpty;
  static const lineHeight = 1.3;
  static const vertical = 3.0;

  static PlaybackStatusLayout resolve({
    required Size viewport,
    required EdgeInsets safe,
    required TextScaler scaler,
    required bool controls,
    required bool seekable,
    required Map<Alignment, double> fontSizes,
  }) {
    if (fontSizes.isEmpty || viewport.width - safe.horizontal < 54)
      return hidden;
    final padding = EdgeInsets.fromLTRB(
      safe.left + 12,
      safe.top + (controls ? 52 : 8),
      safe.right + 12,
      safe.bottom + (controls ? (seekable ? 112 : 64) : 8),
    );
    final available = viewport.height - padding.vertical;
    if (available < 24) return hidden;
    double top = 0, bottom = 0;
    final heights = <Alignment, double>{};
    for (final entry in fontSizes.entries) {
      final size = entry.value;
      final line = math.max(size + 3, scaler.scale(size) * lineHeight);
      final height = math.min(
        available * .48,
        line.ceilToDouble() + vertical * 2,
      );
      heights[entry.key] = height;
      if (entry.key.y < 0) {
        top = math.max(top, padding.top + height + 4);
      } else {
        bottom = math.max(bottom, padding.bottom + height + 4);
      }
    }
    return PlaybackStatusLayout._(
      padding,
      Map.unmodifiable(heights),
      EdgeInsets.only(top: top, bottom: bottom),
    );
  }
}

/// The caller supplies the actual time, speed and battery or Studio fixtures.
/// Scaling the entire chip keeps long metrics within its allocated corner.
class PlaybackStatusLayer extends StatelessWidget {
  const PlaybackStatusLayer({
    super.key,
    required this.layout,
    required this.content,
  });
  final PlaybackStatusLayout layout;
  final Map<Alignment, Widget> content;
  @override
  Widget build(BuildContext context) {
    if (!layout.visible) return const SizedBox.shrink();
    final contrast = MediaQuery.highContrastOf(context);
    return IgnorePointer(
      child: Padding(
        padding: layout.padding,
        child: LayoutBuilder(
          builder: (context, c) => Stack(
            fit: StackFit.expand,
            children: [
              for (final entry in content.entries)
                Align(
                  alignment: entry.key,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: c.maxWidth * (content.length == 1 ? 1 : .48),
                      maxHeight: layout.heights[entry.key]!,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: contrast ? Colors.black87 : Colors.black45,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: PlaybackStatusLayout.vertical,
                          ),
                          child: entry.value,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
