import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/src/video/android_surface_view_overlay.dart';
import 'package:media_kit_video/src/video/android_surface_view_slot.dart';
import 'package:media_kit_video/src/video_controller/platform_video_controller.dart';

class _Player implements Player {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Controller extends PlatformVideoController {
  new() : super(_Player(), const VideoControllerConfiguration());
  final calls = <({int left, int top, int width, int height, bool visible, bool mirrored})>[];
  @override
  Future<void> setSize({int? width, int? height, bool force = false}) async {}
  @override
  Future<void> setSurfaceViewport({
    required int left,
    required int top,
    required int width,
    required int height,
    bool visible = true,
    bool mirrored = false,
    Object? owner,
  }) async {
    if (!ownsSurfaceViewport(owner)) return;
    calls.add((left: left, top: top, width: width, height: height, visible: visible, mirrored: mirrored));
  }
}

Widget _slot(_Controller controller, {Key? key}) => AndroidSurfaceViewSlot(
  key: key,
  controller: controller,
  fit: BoxFit.fill,
  alignment: Alignment.center,
  aspectRatio: null,
  videoRect: const Rect.fromLTWH(0, 0, 200, 100),
);

Widget _frame(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(800, 600), devicePixelRatio: 2),
    child: child,
  ),
);

Future<void> _draw(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(_frame(child));
  await tester.pump();
}

void main() {
  testWidgets('native slot reports transformed global bounds and dynamic horizontal mirror', (tester) async {
    tester.view
      ..physicalSize = const Size(800, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = _Controller();
    addTearDown(controller.dispose);
    final mirrored = ValueNotifier<bool>(true);
    addTearDown(mirrored.dispose);
    final child = SizedBox(width: 200, height: 100, child: _slot(controller));
    await _draw(
      tester,
      Center(
        child: Transform.translate(
          offset: const Offset(40, 30),
          child: Transform.scale(
            scale: 1.5,
            child: ValueListenableBuilder<bool>(
              valueListenable: mirrored,
              builder: (_, mirror, child) => Transform.flip(flipX: mirror, child: child),
              child: child,
            ),
          ),
        ),
      ),
    );
    expect(controller.calls.last, (left: 580, top: 510, width: 600, height: 300, visible: true, mirrored: true));
    final count = controller.calls.length;
    mirrored.value = false;
    await tester.pump();
    expect(controller.calls.length, count + 1, reason: 'An ancestor paint-only transform must update the native View');
    expect(controller.calls.last.mirrored, isFalse);
    expect(controller.calls.last.left, 580);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(controller.calls.last.visible, isFalse);
    expect(AndroidSurfaceViewOverlay.active.value, isFalse);
  });

  testWidgets('covered route hides its handle and restores it without decoder replacement', (tester) async {
    final controller = _Controller();
    addTearDown(controller.dispose);
    final enabled = ValueNotifier<bool>(true);
    addTearDown(enabled.dispose);
    await _draw(
      tester,
      ValueListenableBuilder<bool>(
        valueListenable: enabled,
        builder: (_, visible, child) => TickerMode(enabled: visible, child: child!),
        child: SizedBox(width: 200, height: 100, child: _slot(controller)),
      ),
    );
    expect(controller.calls.last.visible, isTrue);
    expect(AndroidSurfaceViewOverlay.active.value, isTrue);
    enabled.value = false;
    await tester.pump();
    await tester.pump();
    expect(controller.calls.last.visible, isFalse);
    expect(AndroidSurfaceViewOverlay.active.value, isFalse);
    enabled.value = true;
    await tester.pump();
    await tester.pump();
    expect(controller.calls.last.visible, isTrue);
    expect(AndroidSurfaceViewOverlay.active.value, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(controller.calls.last.visible, isFalse);
    expect(AndroidSurfaceViewOverlay.active.value, isFalse);
  });

  testWidgets('retiring old slot cannot hide the replacement slot on the same controller', (tester) async {
    final controller = _Controller();
    addTearDown(controller.dispose);
    final showOld = ValueNotifier<bool>(true);
    final showNew = ValueNotifier<bool>(false);
    addTearDown(showOld.dispose);
    addTearDown(showNew.dispose);
    await _draw(
      tester,
      Column(
        children: [
          Expanded(
            child: ValueListenableBuilder<bool>(
              valueListenable: showOld,
              builder: (_, shown, _) => shown ? _slot(controller, key: const ValueKey('old')) : const SizedBox.shrink(),
            ),
          ),
          Expanded(
            child: ValueListenableBuilder<bool>(
              valueListenable: showNew,
              builder: (_, shown, _) => shown ? _slot(controller, key: const ValueKey('new')) : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
    showNew.value = true;
    await tester.pump();
    await tester.pump();
    final last = controller.calls.last;
    final count = controller.calls.length;
    showOld.value = false;
    await tester.pump();
    await tester.pump();
    expect(controller.calls.length, count, reason: 'Old dispose must not send a hide for the new token');
    expect(controller.calls.last, last);
    expect(last.visible, isTrue);
    expect(AndroidSurfaceViewOverlay.active.value, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(controller.calls.last.visible, isFalse);
    expect(AndroidSurfaceViewOverlay.active.value, isFalse);
  });

  testWidgets('339 a covered retained slot reclaims presentation after replacement closes', (tester) async {
    final controller = _Controller();
    final second = ValueNotifier<bool>(false);
    addTearDown(controller.dispose);
    addTearDown(second.dispose);
    try {
      await _draw(
        tester,
        ValueListenableBuilder<bool>(
          valueListenable: second,
          builder: (_, replacement, _) => Column(
            children: [
              Expanded(
                child: TickerMode(
                  enabled: !replacement,
                  child: _slot(controller, key: const ValueKey('retained')),
                ),
              ),
              if (replacement) Expanded(child: _slot(controller, key: const ValueKey('replacement'))),
            ],
          ),
        ),
      );
      expect(controller.calls.last.visible, isTrue);
      second.value = true;
      await tester.pump();
      await tester.pump();
      expect(controller.calls.last.visible, isTrue);
      second.value = false;
      await tester.pump();
      await tester.pump();
      expect(
        controller.calls.last.visible,
        isTrue,
        reason: 'The returning route must own its existing controller again',
      );
      expect(AndroidSurfaceViewOverlay.active.value, isTrue);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });

  testWidgets('339 caches devicePixelRatio in didChangeDependencies and stops re-arming while hidden', (tester) async {
    final controller = _Controller();
    addTearDown(controller.dispose);
    final dpr = ValueNotifier<double>(2);
    final visible = ValueNotifier<bool>(true);
    final tick = ValueNotifier<int>(0);
    addTearDown(dpr.dispose);
    addTearDown(visible.dispose);
    addTearDown(tick.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder<double>(
          valueListenable: dpr,
          builder: (_, ratio, _) => MediaQuery(
            data: MediaQueryData(size: const Size(800, 600), devicePixelRatio: ratio),
            child: ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (_, enabled, _) => TickerMode(
                enabled: enabled,
                child: ValueListenableBuilder<int>(
                  valueListenable: tick,
                  builder: (_, _, _) => Center(child: SizedBox(width: 200, height: 100, child: _slot(controller))),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(controller.calls.last.width, 400);
    expect(controller.calls.last.height, 200);
    dpr.value = 3;
    await tester.pump();
    await tester.pump();
    expect(controller.calls.last.width, 600);
    expect(controller.calls.last.height, 300);
    visible.value = false;
    await tester.pump();
    await tester.pump();
    final hiddenCount = controller.calls.length;
    expect(controller.calls.last.visible, isFalse);
    // Subsequent unrelated frames while hidden must not re-arm viewport publishing.
    tick.value = 1;
    await tester.pump();
    tick.value = 2;
    await tester.pump();
    expect(controller.calls.length, hiddenCount);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
