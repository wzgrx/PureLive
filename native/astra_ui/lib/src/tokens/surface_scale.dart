import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../design64/tokens_64.dart';

/// Shared by previews and interactive routes. Only corners touching a physical
/// screen edge can be square. Detached windows keep all four corners.
abstract final class SurfaceScale64 {
  static const double control = 12,
      card = 16,
      menu = 16,
      panel = 22,
      large = 24;
  static const double gutter = 16;

  /// Flutter's [ContinuousRectangleBorder] places both cubic handles at the
  /// corner vertex, so doubling nominal circular radii yields matching visual
  /// corner weight with G2-continuous Apple squircle curvature.
  static const double _squircleFactor = 2.0;

  static const title = TextStyle(
    fontSize: 17,
    height: 1.28,
    fontWeight: FontWeight.w700,
  );

  /// G2-continuous Apple squircle shape with safe corner clamping so short
  /// surfaces (compact cards, floating nav capsules) never self-intersect.
  static ContinuousRectangleBorder squircle(
    double radius, {
    BorderSide side = BorderSide.none,
  }) => _SafeSquircleBorder(
    borderRadius: BorderRadius.circular(math.max(0.0, radius) * _squircleFactor),
    side: side,
  );

  /// Per-corner G2-continuous squircle shape preserving square screen edges.
  static ContinuousRectangleBorder squircleCorners(
    BorderRadius borderRadius, {
    BorderSide side = BorderSide.none,
  }) => _SafeSquircleBorder(
    borderRadius: BorderRadius.only(
      topLeft: borderRadius.topLeft * _squircleFactor,
      topRight: borderRadius.topRight * _squircleFactor,
      bottomLeft: borderRadius.bottomLeft * _squircleFactor,
      bottomRight: borderRadius.bottomRight * _squircleFactor,
    ),
    side: side,
  );

  static BorderSide line(ColorScheme c) => BorderSide(
    width: .8,
    color: c.outlineVariant.withValues(
      alpha: c.brightness == Brightness.dark ? .82 : .65,
    ),
  );

  static BorderRadius corners(
    Rect bounds,
    Size available, {
    bool compact = false,
    bool tv = false,
  }) {
    final r = Radius.circular(
      tv
          ? large
          : compact
          ? menu
          : panel,
    );
    final l = bounds.left <= .5,
        t = bounds.top <= .5,
        b = bounds.bottom >= available.height - .5,
        end = bounds.right >= available.width - .5;
    return BorderRadius.only(
      topLeft: l && t ? Radius.zero : r,
      topRight: end && t ? Radius.zero : r,
      bottomLeft: l && b ? Radius.zero : r,
      bottomRight: end && b ? Radius.zero : r,
    );
  }
}

/// Safe [ContinuousRectangleBorder] that applies [RRect.scaleRadii] before
/// emitting corner cubics so adjacent corner radii never cross past midpoint.
class _SafeSquircleBorder extends ContinuousRectangleBorder {
  const _SafeSquircleBorder({super.side, super.borderRadius});

  Path _buildPath(RRect rrect) {
    final scaled = rrect.scaleRadii();
    final left = scaled.left;
    final right = scaled.right;
    final top = scaled.top;
    final bottom = scaled.bottom;

    final tlX = math.max(0.0, scaled.tlRadiusX);
    final tlY = math.max(0.0, scaled.tlRadiusY);
    final trX = math.max(0.0, scaled.trRadiusX);
    final trY = math.max(0.0, scaled.trRadiusY);
    final blX = math.max(0.0, scaled.blRadiusX);
    final blY = math.max(0.0, scaled.blRadiusY);
    final brX = math.max(0.0, scaled.brRadiusX);
    final brY = math.max(0.0, scaled.brRadiusY);

    return Path()
      ..moveTo(left, top + tlY)
      ..cubicTo(left, top, left, top, left + tlX, top)
      ..lineTo(right - trX, top)
      ..cubicTo(right, top, right, top, right, top + trY)
      ..lineTo(right, bottom - brY)
      ..cubicTo(right, bottom, right, bottom, right - brX, bottom)
      ..lineTo(left + blX, bottom)
      ..cubicTo(left, bottom, left, bottom, left, bottom - blY)
      ..close();
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      _buildPath(borderRadius.resolve(textDirection).toRRect(rect));

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _buildPath(
    borderRadius
        .resolve(textDirection)
        .toRRect(rect)
        .scaleRadii()
        .deflate(side.width),
  );

  @override
  ContinuousRectangleBorder copyWith({
    BorderSide? side,
    BorderRadiusGeometry? borderRadius,
  }) => _SafeSquircleBorder(
    side: side ?? this.side,
    borderRadius: borderRadius ?? this.borderRadius,
  );

  @override
  ShapeBorder scale(double t) => _SafeSquircleBorder(
    side: side.scale(t),
    borderRadius: borderRadius * t,
  );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) {
    if (a is ContinuousRectangleBorder) {
      return _SafeSquircleBorder(
        side: BorderSide.lerp(a.side, side, t),
        borderRadius: BorderRadiusGeometry.lerp(a.borderRadius, borderRadius, t)!,
      );
    }
    return super.lerpFrom(a, t);
  }

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) {
    if (b is ContinuousRectangleBorder) {
      return _SafeSquircleBorder(
        side: BorderSide.lerp(side, b.side, t),
        borderRadius: BorderRadiusGeometry.lerp(borderRadius, b.borderRadius, t)!,
      );
    }
    return super.lerpTo(b, t);
  }
}

/// The canvas stays visible between inset groups. Only a floating panel casts a shadow.
class SurfacePanel64 extends StatelessWidget {
  const SurfacePanel64({
    super.key,
    required this.bounds,
    required this.available,
    required this.child,
    this.tv = false,
    this.compact = false,
    this.grouped = false,
    this.elevation,
  });
  final Rect bounds;
  final Size available;
  final Widget child;
  final bool tv, compact, grouped;

  /// A flat scrim can provide separation without a physical shadow.
  final double? elevation;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), c = t.colorScheme;
    final tokens = PureLiveTokens64.of(context);
    final r = SurfaceScale64.corners(
      bounds,
      available,
      compact: compact,
      tv: tv,
    );
    final floating =
        bounds.left > 0 &&
        bounds.top > 0 &&
        bounds.right < available.width &&
        bounds.bottom < available.height;
    final shape = SurfaceScale64.squircleCorners(
      r,
      side: SurfaceScale64.line(c),
    );
    final showTopRim = tokens.isDark &&
        !tokens.highContrast &&
        tokens.materiality != MaterialityTier64.solidContrast;

    final inner = Theme(
      data: t.copyWith(
        iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(
            minimumSize: Size.square(tv ? 56 : 44),
            shape: SurfaceScale64.squircle(SurfaceScale64.control),
          ),
        ),
        dividerColor: c.outlineVariant.withValues(alpha: .58),
        listTileTheme: t.listTileTheme.copyWith(
          shape: SurfaceScale64.squircle(SurfaceScale64.control),
          selectedTileColor: c.primaryContainer,
          selectedColor: c.onPrimaryContainer,
          minTileHeight: tv ? 64 : 48,
          horizontalTitleGap: 12,
          minLeadingWidth: 22,
        ),
      ),
      child: FocusTraversalGroup(child: child),
    );

    return Material(
      color: grouped ? c.surface : c.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shadowColor: const Color(0x59091120),
      elevation: elevation ?? (floating ? 8 : 3),
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: showTopRim
          ? Stack(
              fit: StackFit.passthrough,
              children: [
                inner,
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 1,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(gradient: tokens.topSpecularRim),
                    ),
                  ),
                ),
              ],
            )
          : inner,
    );
  }
}
