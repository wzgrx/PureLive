import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_geometry.dart';

void _expect16by9(Iterable<Rect> rects) {
  for (final rect in rects) {
    expect(rect.width / rect.height, moreOrLessEquals(16 / 9, epsilon: 0.01), reason: '$rect');
  }
}

void main() {
  test('issue270 explicitly filling frames reaches every wall edge while untouched layouts remain 16:9', () {
    for (final layout in MultiviewLayout.values) {
      for (final size in [const Size(740, 360), const Size(800, 1280)]) {
        final fitted = WallGeometry.of(layout, width: size.width, height: size.height);
        _expect16by9(fitted.cells);
        final filled = WallGeometry.of(layout, width: size.width, height: size.height, fillAvailable: true);
        final rects = [...filled.cells, if (filled.rail != null) filled.rail!];
        final bounds = rects.reduce((a, b) => a.expandToInclude(b));
        expect(bounds.left, closeTo(3, 0.001));
        expect(bounds.top, closeTo(3, 0.001));
        expect(bounds.right, closeTo(size.width - 3, 0.001));
        expect(bounds.bottom, closeTo(size.height - 3, 0.001));
        for (final rect in rects) {
          expect(rect.width, greaterThan(0));
          expect(rect.height, greaterThan(0));
        }
      }
    }
  });

  test('issue #32: four ordered 16:9 pictures in one column at every window size', () {
    final vertical =
        MultiviewLayout.values.where((value) => value.name == 'vertical').firstOrNull ?? MultiviewLayout.quad;
    for (final size in [const Size(1080, 1920), const Size(1280, 800), const Size(393, 852), const Size(740, 360)]) {
      final wall = WallGeometry.of(vertical, width: size.width, height: size.height);
      expect(wall.cells, hasLength(4));
      _expect16by9(wall.cells);
      for (var index = 0; index < 4; index++) {
        final cell = wall.cells[index];
        expect(cell.left, wall.cells.first.left);
        expect(cell.right, lessThanOrEqualTo(size.width));
        expect(cell.bottom, lessThanOrEqualTo(size.height));
        if (index > 0) expect(cell.top, greaterThan(wall.cells[index - 1].bottom));
      }
    }
  });

  test('the most cells follow the device (UI_PLAN §9.3)', () {
    expect(multiviewMaxCells(mobile: true, processors: 16), 4);
    expect(multiviewMaxCells(mobile: false, processors: 8), MultiviewController.desktopMaxCells);
    expect(multiviewMaxCells(mobile: false, processors: 6), 6);
    expect(multiviewMaxCells(mobile: false, processors: 4), 4);
  });

  test('low and moderate device memory cap multiviewMaxCells and clamp layouts', () {
    const gib = 1024 * 1024 * 1024;
    expect(multiviewMaxCells(mobile: true, processors: 8, totalMemoryBytes: 2 * gib), 2);
    expect(multiviewMaxCells(mobile: false, processors: 16, totalMemoryBytes: (1.5 * gib).round()), 2);
    expect(multiviewMaxCells(mobile: true, processors: 8, totalMemoryBytes: 4 * gib), 4);
    expect(multiviewMaxCells(mobile: false, processors: 16, totalMemoryBytes: 4 * gib), 4);
    expect(multiviewMaxCells(mobile: true, processors: 8, totalMemoryBytes: 8 * gib), 4);
    expect(multiviewMaxCells(mobile: false, processors: 8, totalMemoryBytes: 8 * gib), 9);
    expect(multiviewMaxCells(mobile: false, processors: 8, totalMemoryBytes: 0), 9);

    expect(MultiviewLayout.quad.clampedTo(2), MultiviewLayout.dual);
    expect(MultiviewLayout.focus.clampedTo(2), MultiviewLayout.dual);
    expect(MultiviewLayout.vertical.clampedTo(2), MultiviewLayout.dual);
    expect(MultiviewLayout.stacked.clampedTo(2), MultiviewLayout.stacked);
    expect(MultiviewLayout.dual.clampedTo(1), MultiviewLayout.single);
    expect(MultiviewLayout.focus.clampedTo(4), MultiviewLayout.focus);
  });

  test('rail items in sight (3.x focus_rail_visibility)', () {
    expect(visibleRailRange(count: 5, offset: 0, viewport: 300, extent: 100), (0, 3));
    expect(visibleRailRange(count: 5, offset: 150, viewport: 300, extent: 100), (1, 5));
    expect(visibleRailRange(count: 5, offset: 0, viewport: 0, extent: 100), (0, 0));
    expect(visibleRailRange(count: 0, offset: 0, viewport: 300, extent: 100), (0, 0));
  });

  test('portrait: 16:9 cells; explicitly stacked two-view and focus geometry', () {
    final quad = WallGeometry.of(MultiviewLayout.quad, width: 393);
    expect(quad.cells, hasLength(4));
    _expect16by9(quad.cells);
    expect(quad.cells[0].width, moreOrLessEquals((393 - 9) / 2));
    expect(quad.size.height, moreOrLessEquals(quad.cells[0].height * 2 + 9));
    expect(quad.cells[1].left, greaterThan(quad.cells[0].right));
    expect(quad.cells[2].top, greaterThan(quad.cells[0].bottom));

    final dual = WallGeometry.of(MultiviewLayout.stacked, width: 393, height: 364);
    _expect16by9(dual.cells);
    expect(dual.cells[1].top, greaterThan(dual.cells[0].bottom), reason: 'above each other');
    expect(dual.cells[0].left, dual.cells[1].left);

    final focus = WallGeometry.of(MultiviewLayout.focus, width: 393);
    _expect16by9(focus.cells);
    expect(focus.cells.single.width, moreOrLessEquals(393 - 6));
    expect(focus.railVertical, isFalse);
    expect(focus.rail!.top, greaterThan(focus.cells.single.bottom));
    // Three small cells fill the rail.
    expect(focus.rail!.width, moreOrLessEquals(focus.railExtent * 3 - 3));
  });

  test('landscape: side by side; the 1+3 rail beside the large cell; centred in the area', () {
    final dual = WallGeometry.of(MultiviewLayout.dual, width: 612, height: 313);
    _expect16by9(dual.cells);
    expect(dual.cells[1].left, greaterThan(dual.cells[0].right));

    final quad = WallGeometry.of(MultiviewLayout.quad, width: 852, height: 393);
    _expect16by9(quad.cells);
    // The height decides; the sides stay black and even.
    final left = quad.cells[0].left;
    final right = 852 - quad.cells[1].right;
    expect(left, moreOrLessEquals(right));
    expect(left, greaterThan(40));

    final focus = WallGeometry.of(MultiviewLayout.focus, width: 852, height: 393);
    expect(focus.railVertical, isTrue);
    expect(focus.rail!.left, greaterThan(focus.cells.single.right));
    expect(focus.rail!.height, moreOrLessEquals(focus.cells.single.height));
    expect(focus.rail!.width / (focus.railExtent - 3), moreOrLessEquals(16 / 9, epsilon: 0.01));
  });
  test('explicit horizontal and vertical two-view never silently exchange directions', () {
    for (final size in [const Size(393, 852), const Size(1280, 800), const Size(740, 360)]) {
      final horizontal = WallGeometry.of(MultiviewLayout.dual, width: size.width, height: size.height);
      final vertical = WallGeometry.of(MultiviewLayout.stacked, width: size.width, height: size.height);
      _expect16by9([...horizontal.cells, ...vertical.cells]);
      expect(horizontal.cells[1].left, greaterThan(horizontal.cells[0].right));
      expect(horizontal.cells[1].top, horizontal.cells[0].top);
      expect(vertical.cells[1].top, greaterThan(vertical.cells[0].bottom));
      expect(vertical.cells[1].left, vertical.cells[0].left);
    }
  });
}
