import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/player/video_zoom.dart';

const Key _surface = ValueKey('test-stable-video');
Future<void> _host(
  WidgetTester tester,
  VideoZoomController zoom, {
  VoidCallback? tap,
  GestureDragUpdateCallback? vertical,
  GestureDragUpdateCallback? horizontal,
  bool enabled = true,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 300,
          height: 200,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: tap,
            onVerticalDragUpdate: vertical,
            onHorizontalDragUpdate: horizontal,
            child: VideoZoomGestureLayer(
              controller: zoom,
              enabled: enabled,
              canStart: () => true,
              child: VideoZoomView(
                controller: zoom,
                child: const ColoredBox(key: _surface, color: Colors.blue),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);
void main() {
  testWidgets('two-touch scale/pan is bounded and the native-like child element never remounts', (tester) async {
    final zoom = VideoZoomController();
    try {
      await _host(tester, zoom);
      final original = tester.element(find.byKey(_surface));
      final center = tester.getCenter(find.byKey(_surface));
      final one = await tester.startGesture(center - const Offset(40, 0), pointer: 91);
      final two = await tester.startGesture(center + const Offset(40, 0), pointer: 92);
      try {
        await one.moveBy(const Offset(-300, 0));
        await two.moveBy(const Offset(300, 0));
        await tester.pump();
        expect(zoom.scale, 4);
        await one.moveBy(const Offset(1000, 1000));
        await two.moveBy(const Offset(1000, 1000));
        await tester.pump();
        final matrix = tester.widget<Transform>(find.byKey(const ValueKey('video-zoom-transform'))).transform;
        expect(matrix.entry(0, 3), 450);
        expect(matrix.entry(1, 3), 300);
        expect(tester.element(find.byKey(_surface)), same(original));
      } finally {
        await one.up();
        await two.up();
      }
      zoom.reset();
      await tester.pump();
      expect(zoom.scale, 1);
      expect(tester.element(find.byKey(_surface)), same(original));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      zoom.dispose();
    }
  });
  testWidgets('one-finger tap/vertical/horizontal and mouse input keep their original gesture owners', (tester) async {
    final zoom = VideoZoomController();
    var taps = 0;
    var vertical = 0;
    var horizontal = 0;
    try {
      await _host(tester, zoom, tap: () => taps++, vertical: (_) => vertical++, horizontal: (_) => horizontal++);
      final surface = find.byKey(_surface);
      await tester.tap(surface);
      await tester.pump();
      expect(taps, 1);
      await tester.drag(surface, const Offset(0, -80));
      await tester.pump();
      expect(vertical, greaterThan(0));
      await tester.drag(surface, const Offset(80, 0));
      await tester.pump();
      expect(horizontal, greaterThan(0));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(surface));
      await mouse.down(tester.getCenter(surface));
      await mouse.moveBy(const Offset(0, 50));
      await mouse.up();
      await mouse.removePointer();
      expect(zoom.scale, 1);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      zoom.dispose();
    }
  });
  testWidgets('disabling an active pinch restores the initial transform and balances control holding', (tester) async {
    final zoom = VideoZoomController();
    final held = <bool>[];
    Future<void> host(bool enabled) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 200,
              child: VideoZoomGestureLayer(
                controller: zoom,
                enabled: enabled,
                canStart: () => true,
                onHolding: held.add,
                child: VideoZoomView(
                  controller: zoom,
                  child: const ColoredBox(key: _surface, color: Colors.blue),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    try {
      await host(true);
      final center = tester.getCenter(find.byKey(_surface));
      final one = await tester.startGesture(center - const Offset(40, 0), pointer: 101);
      final two = await tester.startGesture(center + const Offset(40, 0), pointer: 102);
      await one.moveBy(const Offset(-25, 0));
      await two.moveBy(const Offset(25, 0));
      await tester.pump();
      expect(zoom.scale, greaterThan(1));
      expect(held, [true]);
      await host(false);
      await tester.pump();
      expect(zoom.scale, 1);
      expect(held, [true, false]);
      await one.up();
      await two.up();
      expect(zoom.gesturing, isFalse);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      zoom.dispose();
    }
  });
}
