import 'dart:math' as math;

import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';

/// Shares one actual mask with video, danmaku, pointer handling and state frames.
class MultiviewOverlayFrameScope extends InheritedWidget {
  /// The shape is runtime presentation only; the serializable style owns intent.
  const new({required this.style, required this.shape, required super.child, super.key});

  /// Effective per-slot appearance.
  final MultiviewOverlayStyle style;

  /// Exact clip outline for this frame's current bounds.
  final OutlinedBorder shape;

  /// Circular auxiliaries use external menus instead of clipped corner labels.
  bool get circular => style.shape == MultiviewOverlayShape.circle;

  /// Null preserves the original grid renderer unchanged.
  static MultiviewOverlayFrameScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MultiviewOverlayFrameScope>();
  @override
  bool updateShouldNotify(MultiviewOverlayFrameScope oldWidget) => style != oldWidget.style || shape != oldWidget.shape;
}

/// A constant wrapper type keeps the keyed native cell subtree through shape
/// changes. The outer clip also makes transparent circular corners click-through.
class MultiviewOverlayCellFrame extends StatelessWidget {
  /// Wraps one existing stable cell exactly once.
  const new({required this.style, required this.child, super.key});

  /// Effective auxiliary appearance.
  final MultiviewOverlayStyle style;

  /// The original keyed cell, including its gesture and focus targets.
  final Widget child;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final shortest = math.max(0, math.min(constraints.maxWidth, constraints.maxHeight));
      final radius = style.radius.isFinite ? style.radius.clamp(0.0, shortest / 2) : 0.0;
      final shape = switch (style.shape) {
        MultiviewOverlayShape.circle => const CircleBorder(),
        MultiviewOverlayShape.rounded => RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        MultiviewOverlayShape.rectangle => const RoundedRectangleBorder(),
      };
      final width = style.borderWidth.isFinite ? style.borderWidth.clamp(0.0, shortest / 4) : 0.0;
      return ClipPath(
        clipper: ShapeBorderClipper(shape: shape),

        child: MultiviewOverlayFrameScope(
          style: style,
          shape: shape,
          child: Stack(
            fit: StackFit.expand,
            children: [
              child,
              if (style.borderEnabled && width > 0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _Outline(
                        shape,
                        BorderSide(
                          color: style.borderArgb == null ? OnVideoColors.foreground : Color(style.borderArgb!),
                          width: width,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Shape-aware selection/audio/focus feedback, independent of the optional user border.
class MultiviewOverlayOutline extends StatelessWidget {
  /// An informational frame never takes pointer events.
  const new({required this.color, this.width = 2, this.dashed = false, super.key});

  /// Existing on-video or TV role color.
  final Color color;

  /// Logical stroke width.
  final double width;

  /// Dashed appearance distinguishes the pending room-selection target.
  final bool dashed;
  @override
  Widget build(BuildContext context) {
    final shape = MultiviewOverlayFrameScope.maybeOf(context)?.shape ?? const RoundedRectangleBorder();
    return CustomPaint(
      painter: _Outline(
        shape,
        BorderSide(color: color, width: width),
        dashed: dashed,
      ),
    );
  }
}

class _Outline extends CustomPainter {
  const new(this.shape, this.side, {this.dashed = false});
  final OutlinedBorder shape;
  final BorderSide side;
  final bool dashed;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || side.width <= 0) return;
    final rect = (Offset.zero & size).deflate(math.min(side.width / 2, size.shortestSide / 4));
    if (!dashed) {
      shape.copyWith(side: side).paint(canvas, rect);
      return;
    }
    final path = shape.getOuterPath(rect);
    final paint = Paint()
      ..color = side.color
      ..strokeWidth = side.width
      ..style = PaintingStyle.stroke;
    for (final metric in path.computeMetrics()) {
      for (var start = 0.0; start < metric.length; start += 10) {
        canvas.drawPath(metric.extractPath(start, math.min(start + 6, metric.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Outline oldDelegate) =>
      shape != oldDelegate.shape || side != oldDelegate.side || dashed != oldDelegate.dashed;
}

/// Keeps the main identity caption outside top auxiliary bounds without changing
/// the native-cell builder API or the video/danmaku rectangle.
class MultiviewMainCaptionScope extends InheritedWidget {
  /// Only overlay presentation adds this physical right-hand exclusion.
  const new({required this.rightInset, required super.child, super.key});

  /// Space reserved for the top-right auxiliary, in main-frame coordinates.
  final double rightInset;

  /// Zero retains the original grid caption geometry.
  static double rightInsetOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MultiviewMainCaptionScope>()?.rightInset ?? 0;
  @override
  bool updateShouldNotify(MultiviewMainCaptionScope oldWidget) => rightInset != oldWidget.rightInset;
}
