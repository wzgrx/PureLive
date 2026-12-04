import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_geometry.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';

MultiviewOverlayProjection _projection({
  MultiviewOverlayShape shape = MultiviewOverlayShape.rounded,
  bool inset = true,
  double scale = .28,
}) => MultiviewOverlayProjection(
  mainCellId: 10,
  mainIndex: 0,
  auxiliaries: [
    for (final (i, anchor) in MultiviewOverlayAnchor.values.indexed)
      MultiviewOverlayPlacement(
        slotIndex: i,
        cellId: 20 + i,
        cellIndex: i + 1,
        anchor: anchor,
        style: MultiviewOverlayStyle(shape: shape, inset: inset, margin: 96, scale: scale),
      ),
  ],
  parkedCellIds: const {},
  revision: 1,
);

void main() {
  for (final size in [const Size(393, 852), const Size(852, 393), const Size(1920, 1080), const Size(340, 90)]) {
    for (final shape in MultiviewOverlayShape.values) {
      test('issue325 fixed-aspect $shape frames remain bounded at $size', () {
        final main = Rect.fromLTWH(13, 17, size.width, size.height);
        final geometry = MultiviewOverlayGeometry.of(
          mainRect: main,
          projection: _projection(shape: shape),
        );
        expect(geometry.auxiliaries, hasLength(5));
        for (final frame in geometry.auxiliaries) {
          expect(frame.rect.isFinite, isTrue);
          expect(frame.rect.width, greaterThan(0));
          expect(frame.rect.height, greaterThan(0));
          expect(frame.rect.left, greaterThanOrEqualTo(main.left));
          expect(frame.rect.top, greaterThanOrEqualTo(main.top));
          expect(frame.rect.right, lessThanOrEqualTo(main.right + 1e-8));
          expect(frame.rect.bottom, lessThanOrEqualTo(main.bottom + 1e-8));
          expect(
            frame.rect.width / frame.rect.height,
            closeTo(shape == MultiviewOverlayShape.circle ? 1 : 16 / 9, 1e-8),
          );
        }
        expect(geometry.auxiliaries.last.placement.anchor, MultiviewOverlayAnchor.center);
      });
    }
  }
  test('issue325 edge mode touches all requested frame edges and center remains centered', () {
    const main = Rect.fromLTWH(0, 0, 960, 540);
    final geometry = MultiviewOverlayGeometry.of(mainRect: main, projection: _projection(inset: false));
    final byAnchor = {for (final frame in geometry.auxiliaries) frame.placement.anchor: frame.rect};
    expect(byAnchor[MultiviewOverlayAnchor.topLeft]!.topLeft, main.topLeft);
    expect(byAnchor[MultiviewOverlayAnchor.topRight]!.topRight, main.topRight);
    expect(byAnchor[MultiviewOverlayAnchor.bottomLeft]!.bottomLeft, main.bottomLeft);
    expect(byAnchor[MultiviewOverlayAnchor.bottomRight]!.bottomRight, main.bottomRight);
    expect(byAnchor[MultiviewOverlayAnchor.center]!.center.dx, closeTo(main.center.dx, 1e-8));
    expect(byAnchor[MultiviewOverlayAnchor.center]!.center.dy, closeTo(main.center.dy, 1e-8));
  });
  test('issue325 invalid or empty viewport does not produce negative or unbounded rectangles', () {
    for (final rect in [Rect.zero, const Rect.fromLTWH(0, 0, -1, 10), const Rect.fromLTWH(0, 0, double.infinity, 10)]) {
      final result = MultiviewOverlayGeometry.of(mainRect: rect, projection: _projection());
      expect(result.main, Rect.zero);
      expect(result.auxiliaries, isEmpty);
    }
  });
  test('issue325 old quad geometry stays unchanged by optional overlay support', () {
    final grid = WallGeometry.of(MultiviewLayout.quad, width: 960, height: 540);
    expect(grid.cells, hasLength(4));
    for (final rect in grid.cells) {
      expect(rect.width / rect.height, closeTo(16 / 9, 1e-8));
    }
    expect(grid.rail, isNull);
  });
}
