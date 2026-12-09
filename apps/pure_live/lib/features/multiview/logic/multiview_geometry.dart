import 'dart:math' as math;
import 'dart:ui';

import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';

/// Memory threshold at or below which multi-view is capped to two cells.
const int multiviewLowMemoryBytes = 2 * 1024 * 1024 * 1024;

/// Memory threshold at or below which multi-view is capped to four cells.
const int multiviewModerateMemoryBytes = 4 * 1024 * 1024 * 1024;

/// The most cells this device decodes at once (UI_PLAN §9.3: the multi-view's
/// cells follow what the device can do). Devices with at most 2 GiB RAM cap at
/// two cells and devices with at most 4 GiB RAM cap at four cells; phones keep
/// four, the size of every layout (3.x); desktops get 3.x's nine with eight
/// processors or more, six with six or seven, and four below that.
int multiviewMaxCells({required bool mobile, required int processors, int? totalMemoryBytes}) {
  if (totalMemoryBytes != null && totalMemoryBytes > 0) {
    if (totalMemoryBytes <= multiviewLowMemoryBytes) return MultiviewLayout.dual.capacity;
    if (totalMemoryBytes <= multiviewModerateMemoryBytes) return MultiviewLayout.focus.capacity;
  }
  if (mobile) return MultiviewLayout.focus.capacity;
  if (processors >= 8) return MultiviewController.desktopMaxCells;
  if (processors >= 6) return 6;
  return MultiviewLayout.focus.capacity;
}

/// The items of a scrolling rail with some part in sight (3.x
/// `visibleFocusRailCells`): [count] items of [extent] each, scrolled by
/// [offset] in a viewport [viewport] long. Returns the first and the end
/// (exclusive) index.
(int, int) visibleRailRange({
  required int count,
  required double offset,
  required double viewport,
  required double extent,
}) {
  if (count <= 0 || !offset.isFinite || !viewport.isFinite || !extent.isFinite || viewport <= 0 || extent <= 0) {
    return (0, 0);
  }
  final start = math.max<double>(0, offset);
  final first = (start / extent).floor().clamp(0, count);
  final end = ((start + viewport) / extent).ceil().clamp(first, count);
  return (first, end);
}

/// Cells are 16:9 (docs/A-界面设计/A13-网络电视和多画面界面/A13.2-多画面 c2).
const double cellAspect = 16 / 9;

/// Where the cells of a layout go (docs/A-界面设计/A13-网络电视和多画面界面/A13.2-多画面): 16:9 cells as large
/// as the area lets them be, centred; 1×2 one above the other or side by
/// side, and 1+3 with its small cells below or beside the large one,
/// whichever shows larger pictures.
final class WallGeometry {
  /// Creates the geometry.
  const new({required this.size, required this.cells, this.rail, this.railVertical = false, this.railExtent = 0});

  /// The cells of [layout] in `width` × `height` (an infinite height: as
  /// tall as the width wants); `gap` between cells and `padding` around them.
  factory of(
    MultiviewLayout layout, {
    required double width,
    double height = double.infinity,
    double gap = 3,
    double padding = 3,
    bool fillAvailable = false,
  }) {
    if (layout == MultiviewLayout.focus) {
      final fitted = WallGeometry.focus(width: width, height: height, gap: gap, padding: padding);
      if (!fillAvailable || !height.isFinite) return fitted;
      final innerWidth = math.max<double>(0, width - padding * 2);
      final innerHeight = math.max<double>(0, height - padding * 2);
      if (fitted.railVertical) {
        final mainWidth = math.max<double>(0, innerWidth - gap) * 3 / 4;
        final railWidth = math.max<double>(0, innerWidth - gap - mainWidth);
        return WallGeometry(
          size: Size(width, height),
          cells: [Rect.fromLTWH(padding, padding, mainWidth, innerHeight)],
          rail: Rect.fromLTWH(padding + mainWidth + gap, padding, railWidth, innerHeight),
          railVertical: true,
          railExtent: (innerHeight + gap) / 3,
        );
      }
      final mainHeight = math.max<double>(0, innerHeight - gap) * 3 / 4;
      final railHeight = math.max<double>(0, innerHeight - gap - mainHeight);
      return WallGeometry(
        size: Size(width, height),
        cells: [Rect.fromLTWH(padding, padding, innerWidth, mainHeight)],
        rail: Rect.fromLTWH(padding, padding + mainHeight + gap, innerWidth, railHeight),
        railExtent: (innerWidth + gap) / 3,
      );
    }
    final shapes = switch (layout) {
      MultiviewLayout.single => const [(1, 1)],
      MultiviewLayout.dual => const [(2, 1)],
      MultiviewLayout.stacked => const [(1, 2)],
      MultiviewLayout.vertical => const [(1, 4)],
      _ => const [(2, 2)],
    };
    if (fillAvailable && height.isFinite) {
      final (columns, rows) = shapes.first;
      final cellWidth = math.max<double>(0, (width - padding * 2 - gap * (columns - 1)) / columns);
      final cellHeight = math.max<double>(0, (height - padding * 2 - gap * (rows - 1)) / rows);
      return WallGeometry(
        size: Size(width, height),
        cells: [
          for (var row = 0; row < rows; row++)
            for (var column = 0; column < columns; column++)
              Rect.fromLTWH(
                padding + column * (cellWidth + gap),
                padding + row * (cellHeight + gap),
                cellWidth,
                cellHeight,
              ),
        ],
      );
    }
    (double, int, int)? best;
    for (final (columns, rows) in shapes) {
      final byWidth = (width - padding * 2 - gap * (columns - 1)) / columns;
      final byHeight = (height - padding * 2 - gap * (rows - 1)) / rows * cellAspect;
      final cellWidth = math.max<double>(0, math.min(byWidth, byHeight));
      if (best == null || cellWidth > best.$1 + 0.5) best = (cellWidth, columns, rows);
    }
    final (cellWidth, columns, rows) = best!;
    final cellHeight = cellWidth / cellAspect;
    final content = Size(
      cellWidth * columns + gap * (columns - 1) + padding * 2,
      cellHeight * rows + gap * (rows - 1) + padding * 2,
    );
    final size = Size(width, height.isFinite ? height : content.height);
    final origin = Offset((size.width - content.width) / 2 + padding, (size.height - content.height) / 2 + padding);
    return WallGeometry(
      size: size,
      cells: [
        for (var row = 0; row < rows; row++)
          for (var column = 0; column < columns; column++)
            Rect.fromLTWH(
              origin.dx + column * (cellWidth + gap),
              origin.dy + row * (cellHeight + gap),
              cellWidth,
              cellHeight,
            ),
      ],
    );
  }

  /// The focus layout: the large cell and a rail of three small cells in
  /// sight (more scroll), below it or beside it.
  factory focus({required double width, double height = double.infinity, double gap = 3, double padding = 3}) {
    // Small cells below: w is a small cell's width.
    final belowByWidth = (width - padding * 2 - gap * 2) / 3;
    final belowByHeight = ((height - padding * 2 - gap) * cellAspect - gap * 2) / 4;
    final below = math.max<double>(0, math.min(belowByWidth, belowByHeight));
    final belowLarge = below * 3 + gap * 2;
    // Small cells beside: s is a small cell's height.
    final besideByWidth = ((width - padding * 2 - gap) / cellAspect - gap * 2) / 4;
    final besideByHeight = (height - padding * 2 - gap * 2) / 3;
    final beside = math.max<double>(0, math.min(besideByWidth, besideByHeight));
    final besideLarge = (beside * 3 + gap * 2) * cellAspect;
    if (belowLarge >= besideLarge) {
      final largeHeight = belowLarge / cellAspect;
      final smallHeight = below / cellAspect;
      final content = Size(belowLarge + padding * 2, largeHeight + gap + smallHeight + padding * 2);
      final size = Size(width, height.isFinite ? height : content.height);
      final origin = Offset((size.width - content.width) / 2 + padding, (size.height - content.height) / 2 + padding);
      return WallGeometry(
        size: size,
        cells: [Rect.fromLTWH(origin.dx, origin.dy, belowLarge, largeHeight)],
        rail: Rect.fromLTWH(origin.dx, origin.dy + largeHeight + gap, belowLarge, smallHeight),
        railExtent: below + gap,
      );
    }
    final largeHeight = beside * 3 + gap * 2;
    final smallWidth = beside * cellAspect;
    final content = Size(besideLarge + gap + smallWidth + padding * 2, largeHeight + padding * 2);
    final size = Size(width, height.isFinite ? height : content.height);
    final origin = Offset((size.width - content.width) / 2 + padding, (size.height - content.height) / 2 + padding);
    return WallGeometry(
      size: size,
      cells: [Rect.fromLTWH(origin.dx, origin.dy, besideLarge, largeHeight)],
      rail: Rect.fromLTWH(origin.dx + besideLarge + gap, origin.dy, smallWidth, largeHeight),
      railVertical: true,
      railExtent: beside + gap,
    );
  }

  /// The wall's size: the area, or the content's height when the area had
  /// none.
  final Size size;

  /// The plain layouts' cells in order; the focus layout's large cell.
  final List<Rect> cells;

  /// The focus layout's rail of small cells (its viewport), else null.
  final Rect? rail;

  /// The rail runs down (small cells beside the large one).
  final bool railVertical;

  /// One rail item along the rail: a small cell and the gap after it.
  final double railExtent;

  /// The width the cells take (the wall without its empty sides).
  double get contentWidth {
    var left = double.infinity;
    var right = 0.0;
    for (final rect in [...cells, ?rail]) {
      left = math.min(left, rect.left);
      right = math.max(right, rect.right);
    }
    return left.isFinite ? right - left : 0;
  }
}

/// One visible auxiliary, with a fixed-aspect bounded logical frame.
final class MultiviewOverlayFrameGeometry {
  /// Retains stable owner metadata separately from its display rectangle.
  const new({required this.placement, required this.rect});

  /// Original stable owner and effective configuration.
  final MultiviewOverlayPlacement placement;

  /// Contains a 16:9 rectangle, or a true 1:1 circle, inside the main frame.
  final Rect rect;
}

/// Geometry only; no source, session, quality or audio mutation.
final class MultiviewOverlayGeometry {
  /// Creates a bounded overlay result.
  const new({required this.main, required this.auxiliaries});

  /// Size is a maximum two-axis box; actual frames always retain their shape
  /// aspect. This does not stretch a portrait canvas into a portrait auxiliary.
  factory of({required Rect mainRect, required MultiviewOverlayProjection projection}) {
    if (!mainRect.isFinite || mainRect.isEmpty) {
      return const MultiviewOverlayGeometry(main: Rect.zero, auxiliaries: []);
    }
    final result = <MultiviewOverlayFrameGeometry>[];
    final owners = <int>{projection.mainCellId};
    final anchors = <MultiviewOverlayAnchor>{};
    for (final placement in projection.auxiliaries.take(5)) {
      if (!owners.add(placement.cellId) || !anchors.add(placement.anchor)) continue;
      final style = placement.style;
      final scale = style.scale.isFinite ? style.scale.clamp(.10, .45) : .28;
      final aspect = style.shape == MultiviewOverlayShape.circle ? 1.0 : cellAspect;
      final boxWidth = mainRect.width * scale;
      final boxHeight = mainRect.height * scale;
      final width = math.min(boxWidth, boxHeight * aspect);
      final height = width / aspect;
      final requested = style.inset && style.margin.isFinite ? math.max(0, style.margin) : 0.0;
      final margin = math.min(requested, math.min(mainRect.width, mainRect.height) * .06);
      final left = switch (placement.anchor) {
        MultiviewOverlayAnchor.topLeft || MultiviewOverlayAnchor.bottomLeft => mainRect.left + margin,
        MultiviewOverlayAnchor.topRight || MultiviewOverlayAnchor.bottomRight => mainRect.right - margin - width,
        MultiviewOverlayAnchor.center => mainRect.center.dx - width / 2,
      };
      final top = switch (placement.anchor) {
        MultiviewOverlayAnchor.topLeft || MultiviewOverlayAnchor.topRight => mainRect.top + margin,
        MultiviewOverlayAnchor.bottomLeft || MultiviewOverlayAnchor.bottomRight => mainRect.bottom - margin - height,
        MultiviewOverlayAnchor.center => mainRect.center.dy - height / 2,
      };
      result.add(MultiviewOverlayFrameGeometry(placement: placement, rect: Rect.fromLTWH(left, top, width, height)));
    }
    result.sort((a, b) {
      final aCenter = a.placement.anchor == MultiviewOverlayAnchor.center;
      final bCenter = b.placement.anchor == MultiviewOverlayAnchor.center;
      return aCenter == bCenter
          ? a.placement.slotIndex.compareTo(b.placement.slotIndex)
          : aCenter
          ? 1
          : -1;
    });
    return MultiviewOverlayGeometry(main: mainRect, auxiliaries: List.unmodifiable(result));
  }

  /// The same existing single-view frame, including its current fill policy.
  final Rect main;

  /// Paint order: distinct corners first, center last so it cannot be hidden.
  final List<MultiviewOverlayFrameGeometry> auxiliaries;
}
