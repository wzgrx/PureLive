import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';

LiveMessage _chat(String text) =>
    LiveMessage(type: LiveMessageType.chat, userName: 'u', message: text, color: LiveMessageColor.white);

(int, int) _bakeSize(Rect rect, double ratio) =>
    (2 * (2 * ratio).ceil() + (rect.width * ratio).ceil(), 2 * (2 * ratio).ceil() + (rect.height * ratio).ceil());

/// A precious gift: it stands at the top, so it does not scroll.
LiveMessage _gift(String words) => LiveMessage(
  type: LiveMessageType.gift,
  userName: words.split(' ').first,
  message: words,
  color: LiveMessageColor.white,
  data: const LiveGift(name: '礼物', totalValue: 500000, unit: LiveGiftUnit.goldSeed),
);

/// Small real images the fake bake hands out, one per bake.
Future<List<ui.Image>> _images(WidgetTester tester, int count) async {
  final images = <ui.Image>[];
  await tester.runAsync(() async {
    for (var i = 0; i < count; i++) {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 2, 2), Paint()..color = const Color(0xFFFFFFFF));
      images.add(await recorder.endRecording().toImage(2, 2));
    }
  });
  return images;
}

/// Stands in for `Picture.toImage`: answers at once with a prepared image and
/// remembers the pixel size each bake asked for.
final class _BakeFake {
  new(this._images);

  final List<ui.Image> _images;
  final List<(int, int)> sizes = [];
  int calls = 0;

  Future<ui.Image> call(ui.Picture picture, int width, int height) {
    calls++;
    sizes.add((width, height));
    return Future.syncValue(_images.removeLast());
  }

  void disposeRemaining() {
    for (final image in _images) {
      image.dispose();
    }
    _images.clear();
  }
}

/// Stands in for `Picture.toImage` while the test decides when the bitmap
/// lands: proves the frames drawn meanwhile replay the vector recording.
final class _PendingBake {
  final List<(int, int)> sizes = [];
  final List<Completer<ui.Image>> _waiting = [];

  Future<ui.Image> call(ui.Picture picture, int width, int height) {
    sizes.add((width, height));
    final completer = Completer<ui.Image>();
    _waiting.add(completer);
    return completer.future;
  }

  /// Lets the oldest bake land with [image].
  void land(ui.Image image) => _waiting.removeAt(0).complete(image);

  /// Fails every bake still waiting, so no reservation outlives the test.
  void failWaiting() {
    for (final completer in _waiting) {
      completer.completeError(StateError('test ended'));
    }
    _waiting.clear();
  }
}

final class _Layer {
  new(this.tester);

  final WidgetTester tester;
  final StreamController<LiveMessage> messages = StreamController<LiveMessage>.broadcast(sync: true);
  final StreamController<LiveRetraction> retractions = StreamController<LiveRetraction>.broadcast(sync: true);

  Future<void> pump({
    DanmakuLook look = const DanmakuLook(),
    double width = 400,
    double height = 300,
    int? fps,
    double refreshRate = 60,
    int? maxVisible = 48,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          height: height,
          child: RepaintBoundary(
            child: DanmakuOverlay(
              messages: messages.stream,
              retractions: retractions.stream,
              look: look,
              fps: fps,
              refreshRate: refreshRate,
              maxVisible: maxVisible,
            ),
          ),
        ),
      ),
    ),
  );

  DanmakuOverlayState get state => tester.state(find.byType(DanmakuOverlay));

  Rect rect(LiveMessage message) => state.rectOf(message)!;

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await messages.close();
    await retractions.close();
  }
}

void main() {
  testWidgets('bake: a message bakes once, is shared by the same content, and draws its bitmap after', (tester) async {
    final layer = _Layer(tester);
    final images = await _images(tester, 2);
    final pending = _PendingBake();
    addTearDown(() {
      pending.failWaiting();
      for (final image in images) {
        image.dispose();
      }
    });
    try {
      await layer.pump();
      layer.state.debugBake = pending.call;
      final fallback = layer.state.vectorFallbackCount;
      final first = _chat('666');
      layer.messages.add(first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(layer.state.flyingCount, 1);
      expect(layer.state.bakeCount, 0, reason: 'the bake is still in flight');
      expect(layer.state.reservedBakeBytes, greaterThan(0));
      expect(layer.state.imageOf(first), isNull);
      expect(
        layer.state.vectorFallbackCount,
        greaterThan(fallback),
        reason: 'the frames drawn while the bake runs replay the vector recording',
      );
      pending.land(images.removeLast());
      await tester.pump();
      expect(layer.state.bakeCount, 1);
      expect(layer.state.bakedCount, 1);
      expect(layer.state.bakedBytes, greaterThan(0));
      expect(layer.state.reservedBakeBytes, 0);
      final image = layer.state.imageOf(first);
      expect(image, isNotNull);
      final drawnBefore = layer.state.imageDrawCount;
      await tester.pump(const Duration(milliseconds: 50));
      expect(layer.state.imageDrawCount, greaterThan(drawnBefore), reason: 'once baked, a frame draws the bitmap');
      final second = _chat('666');
      layer.messages.add(second);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(layer.state.recordCount, 1, reason: 'the same content shares one recording');
      expect(layer.state.bakeCount, 1, reason: 'and one bitmap');
      expect(layer.state.imageOf(second), same(image));
    } finally {
      await layer.close();
    }
  });

  testWidgets('bake: a message wider than the limit keeps its vector recording', (tester) async {
    final layer = _Layer(tester);
    final fake = _BakeFake(await _images(tester, 1));
    addTearDown(fake.disposeRemaining);
    try {
      await layer.pump();
      layer.state.debugBake = fake.call;
      final message = _chat('超' * 200);
      layer.messages.add(message);
      await tester.pump();
      await tester.pump(const Duration(microseconds: 16667));
      expect(layer.state.flyingCount, 1);
      expect(layer.state.bakeCount, 0);
      expect(layer.state.bakedCount, 0);
      expect(layer.state.bakeQueueLength, 0);
      expect(layer.state.imageDrawCount, 0);
      expect(layer.state.vectorFallbackCount, greaterThan(0));
      expect(layer.state.imageOf(message), isNull);
      expect(fake.calls, 0);
    } finally {
      await layer.close();
    }
  });

  testWidgets('bake: at most four bitmaps are baked a frame', (tester) async {
    final layer = _Layer(tester);
    final fake = _BakeFake(await _images(tester, 8));
    addTearDown(fake.disposeRemaining);
    try {
      await layer.pump();
      layer.state.debugBake = fake.call;
      for (var i = 0; i < 8; i++) {
        layer.messages.add(_chat('预算 $i'));
      }
      await tester.pump();
      expect(layer.state.flyingCount, 4, reason: 'at most four messages enter a frame');
      expect(layer.state.bakeCount, 4);
      await tester.pump(const Duration(microseconds: 16667));
      await tester.pump();
      expect(layer.state.flyingCount, 8);
      expect(layer.state.bakeCount, 8);
    } finally {
      await layer.close();
    }
  });

  testWidgets('bake: a failed bake keeps the vector recording and gives the budget back', (tester) async {
    final layer = _Layer(tester);
    final fake = _BakeFake(await _images(tester, 1));
    addTearDown(fake.disposeRemaining);
    try {
      await layer.pump();
      layer.state.debugBake = (picture, width, height) async => throw StateError('raster failed');
      final failed = _chat('失败');
      layer.messages.add(failed);
      await tester.pump();
      await tester.pump(const Duration(microseconds: 16667));
      expect(layer.state.bakeFailureCount, 1);
      expect(layer.state.bakedCount, 0);
      expect(layer.state.bakedBytes, 0);
      expect(layer.state.reservedBakeBytes, 0, reason: 'the reservation is given back');
      expect(layer.state.bakeQueueLength, 0);
      expect(layer.state.flyingCount, 1);
      expect(layer.state.imageOf(failed), isNull);
      expect(layer.state.vectorFallbackCount, greaterThan(0));
      layer.state.debugBake = fake.call;
      final next = _chat('下一个');
      layer.messages.add(next);
      await tester.pump();
      await tester.pump(const Duration(microseconds: 16667));
      expect(layer.state.bakeCount, 1);
      expect(layer.state.imageOf(next), isNotNull);
      expect(layer.state.bakeFailureCount, 1, reason: 'a failed message is not retried');
    } finally {
      await layer.close();
    }
  });

  testWidgets('bake: a full budget keeps on-screen bitmaps counted and queues the rest', (tester) async {
    final layer = _Layer(tester);
    final fake = _BakeFake(await _images(tester, 4));
    addTearDown(fake.disposeRemaining);
    try {
      await layer.pump(width: 300, look: const DanmakuLook(speed: 800));
      layer.state.debugBake = fake.call;
      final first = _chat('甲甲');
      layer.messages.add(first);
      await tester.pump();
      await tester.pump(const Duration(microseconds: 16667));
      final one = layer.state.bakedBytes;
      expect(one, greaterThan(0));
      layer.state.debugSetMaxBakeBytes(one); // the budget holds exactly one bitmap
      addTearDown(layer.state.debugResetBakeBudget);
      final second = _chat('乙乙');
      layer.messages.add(second);
      await tester.pump();
      await tester.pump(const Duration(microseconds: 16667));
      expect(layer.state.bakedCount, 1);
      expect(layer.state.bakedBytes, one, reason: 'the on-screen bitmap is never dropped to make room');
      expect(layer.state.bakeQueueLength, 1, reason: 'the second waits on its vector recording');
      expect(layer.state.reservedBakeBytes, 0);
      expect(layer.state.imageOf(second), isNull);
      for (var i = 0; i < 60 && layer.state.imageOf(second) == null; i++) {
        await tester.pump(const Duration(microseconds: 16667));
      }
      expect(layer.state.imageOf(second), isNotNull, reason: 'the waiting message bakes once the budget frees');
      expect(layer.state.bakedBytes, one);
      expect(layer.state.bakedCount, 1);
      expect(layer.state.bakeQueueLength, 0);
    } finally {
      await layer.close();
    }
  });

  testWidgets('cadence: scrolling entries do not push a capped layer past its cap', (tester) async {
    final layer = _Layer(tester);
    final fake = _BakeFake(await _images(tester, 6));
    addTearDown(fake.disposeRemaining);
    try {
      await layer.pump(fps: 30);
      layer.state.debugBake = fake.call;
      final before = layer.state.paintCount;
      for (var i = 0; i < 6; i++) {
        layer.messages.add(_chat('限帧 $i'));
        await tester.pump(const Duration(microseconds: 16667));
      }
      final paints = layer.state.paintCount - before;
      expect(paints, inInclusiveRange(3, 4), reason: 'a 30 fps cap paints about every other 60 Hz tick');
      expect(paints, lessThan(6), reason: 'entering scrolling messages no longer forces a frame each tick');
    } finally {
      await layer.close();
    }
  });

  testWidgets('cadence: a reported 60 Hz display on a 120 Hz delivery paints every other tick evenly', (tester) async {
    final layer = _Layer(tester);
    final fake = _BakeFake(await _images(tester, 1));
    addTearDown(fake.disposeRemaining);
    try {
      await layer.pump(fps: 60);
      layer.state.debugBake = fake.call;
      layer.messages.add(_chat('节奏'));
      await tester.pump();
      await tester.pump(const Duration(microseconds: 8333));
      var last = layer.state.paintCount;
      final painted = <int>[];
      for (var tick = 1; tick <= 40; tick++) {
        await tester.pump(const Duration(microseconds: 8333));
        painted.add(layer.state.paintCount - last);
        last = layer.state.paintCount;
      }
      expect(painted.where((p) => p > 0).length, inInclusiveRange(19, 21), reason: 'about 60 paintings a second');
      for (var i = 1; i < painted.length; i++) {
        expect(
          painted[i] + painted[i - 1],
          lessThanOrEqualTo(1),
          reason: 'no two paints on neighbouring ticks (8.3/16.7 ms alternation)',
        );
      }
    } finally {
      await layer.close();
    }
  });

  for (final (micros, cap, divisor) in [(24000, 30, 2), (6944, 60, 3)]) {
    testWidgets('cadence: reported 60 Hz with ${micros}us ticks respects cap $cap', (tester) async {
      final layer = _Layer(tester);
      final fake = _BakeFake(await _images(tester, 1));
      addTearDown(fake.disposeRemaining);
      try {
        await layer.pump(fps: cap);
        layer.state.debugBake = fake.call;
        layer.messages.add(_chat('节奏'));
        await tester.pump();
        final tick = Duration(microseconds: micros);
        for (var i = 0; i < 4; i++) {
          await tester.pump(tick);
        }
        final before = layer.state.paintCount;
        for (var i = 0; i < 24; i++) {
          await tester.pump(tick);
        }
        expect(layer.state.paintCount - before, 24 ~/ divisor);
      } finally {
        await layer.close();
      }
    });
  }

  testWidgets('bake: Picture.toImage preserves whole-pixel padding at fractional scale', (tester) async {
    const ratio = 1.25;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    final layer = _Layer(tester);
    try {
      await layer.pump();
      final message = _chat('真实位图');
      layer.messages.add(message);
      await tester.pump();
      for (var i = 0; i < 100 && layer.state.reservedBakeBytes > 0; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      final image = layer.state.imageOf(message)!;
      expect((image.width, image.height), _bakeSize(layer.rect(message), ratio));
      await tester.pump(const Duration(milliseconds: 50));
      expect(layer.state.imageDrawCount, greaterThan(0));
    } finally {
      await layer.close();
    }
  });

  testWidgets('bake: a device pixel ratio change rebakes new messages and keeps the ones on screen', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final layer = _Layer(tester);
    final fake = _BakeFake(await _images(tester, 2));
    addTearDown(fake.disposeRemaining);
    try {
      await layer.pump();
      layer.state.debugBake = fake.call;
      final first = _chat('同屏');
      layer.messages.add(first);
      await tester.pump();
      await tester.pump(const Duration(microseconds: 16667));
      final firstRect = layer.rect(first);
      expect(fake.sizes.first, _bakeSize(firstRect, 1), reason: 'baked at 1x with the stroke padding on both sides');
      final firstImage = layer.state.imageOf(first);
      expect(firstImage, isNotNull);
      tester.view.devicePixelRatio = 2;
      await layer.pump();
      final second = _chat('同屏');
      layer.messages.add(second);
      await tester.pump();
      await tester.pump(const Duration(microseconds: 16667));
      expect(fake.sizes.length, 2, reason: 'another ratio, another bake');
      final secondRect = layer.rect(second);
      expect(fake.sizes[1], _bakeSize(secondRect, 2), reason: 'baked at 2x with the stroke padding on both sides');
      expect(layer.state.imageOf(first), same(firstImage), reason: 'the one on screen keeps its bitmap');
      expect(layer.state.imageOf(second), isNotNull);
      expect(layer.state.recordCount, 2);
    } finally {
      await layer.close();
    }
  });

  testWidgets('cadence: a standing message entering still paints at once beside scrolling ones', (tester) async {
    final layer = _Layer(tester);
    final fake = _BakeFake(await _images(tester, 2));
    addTearDown(fake.disposeRemaining);
    try {
      await layer.pump(fps: 30);
      layer.state.debugBake = fake.call;
      layer.messages.add(_chat('滚动'));
      await tester.pump(const Duration(microseconds: 16667));
      expect(layer.state.flyingCount, 1);
      final paints = layer.state.paintCount;
      layer.messages.add(_gift('甲 送出 火箭 ×1'));
      await tester.pump(const Duration(microseconds: 16667));
      expect(layer.state.flyingCount, 2);
      expect(layer.state.paintCount, paints + 1, reason: 'a standing gift does not wait for the scrolling cadence');
    } finally {
      await layer.close();
    }
  });

  testWidgets('bake: a message over the whole budget never blocks the smaller ones behind it', (tester) async {
    final layer = _Layer(tester);
    final fake = _BakeFake(await _images(tester, 2));
    addTearDown(fake.disposeRemaining);
    try {
      await layer.pump();
      layer.state
        ..debugBake = fake.call
        ..debugSetMaxBakeBytes(64 * 1024);
      addTearDown(layer.state.debugResetBakeBudget);
      final big = _chat('长' * 40);
      final small = _chat('短');
      layer.messages
        ..add(big)
        ..add(small);
      await tester.pump();
      await tester.pump(const Duration(microseconds: 16667));
      expect(layer.state.flyingCount, 2);
      expect(layer.state.bakeQueueLength, 0);
      expect(layer.state.imageOf(big), isNull, reason: 'the big one keeps its vector recording for good');
      expect(layer.state.imageOf(small), isNotNull, reason: 'the small one bakes behind it');
      expect(layer.state.bakeCount, 1);
    } finally {
      await layer.close();
    }
  });

  testWidgets('cadence: the frame that removes the last scrolling message repaints to clear it', (tester) async {
    final layer = _Layer(tester);
    final fake = _BakeFake(await _images(tester, 1));
    addTearDown(fake.disposeRemaining);
    try {
      await layer.pump(width: 300, look: const DanmakuLook(speed: 2000));
      layer.state.debugBake = fake.call;
      layer.messages.add(_chat('离场'));
      await tester.pump();
      var last = layer.state.paintCount;
      var paintedOnLeave = false;
      for (var i = 0; i < 60 && layer.state.flyingCount > 0; i++) {
        await tester.pump(const Duration(microseconds: 16667));
        final paints = layer.state.paintCount - last;
        last = layer.state.paintCount;
        if (layer.state.flyingCount == 0) paintedOnLeave = paints > 0;
      }
      expect(layer.state.flyingCount, 0);
      expect(
        paintedOnLeave,
        isTrue,
        reason: 'the last scrolling message leaving stops the ticker: its frame must repaint at once',
      );
    } finally {
      await layer.close();
    }
  });

  testWidgets('bake: overlays share one budget and reclaim only idle bitmaps across mounted layers', (tester) async {
    final first = StreamController<LiveMessage>.broadcast(sync: true);
    final second = StreamController<LiveMessage>.broadcast(sync: true);
    final retractions = StreamController<LiveRetraction>.broadcast(sync: true);
    final fake = _BakeFake(await _images(tester, 3));
    addTearDown(fake.disposeRemaining);
    Widget overlay(Stream<LiveMessage> messages, double speed) => SizedBox(
      width: 300,
      height: 200,
      child: DanmakuOverlay(
        messages: messages,
        retractions: retractions.stream,
        look: DanmakuLook(speed: speed),
        fps: 60,
        refreshRate: 60,
      ),
    );
    try {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: Column(children: [overlay(first.stream, 800), overlay(second.stream, 120)]),
          ),
        ),
      );
      final states = tester.stateList<DanmakuOverlayState>(find.byType(DanmakuOverlay)).toList();
      states[0].debugBake = fake.call;
      states[1].debugBake = fake.call;
      addTearDown(states[0].debugResetBakeBudget);
      first.add(_chat('甲甲'));
      await tester.pump();
      await tester.pump(const Duration(microseconds: 16667));
      final one = states[0].bakedBytes;
      expect(one, greaterThan(0));
      states[0].debugSetMaxBakeBytes(one);
      final waiting = _chat('乙乙');
      second.add(waiting);
      await tester.pump();
      await tester.pump(const Duration(microseconds: 16667));
      expect(states[1].imageOf(waiting), isNull, reason: 'the cap is shared: the other overlay cannot bake past it');
      expect(states[0].bakedCount, 1, reason: 'one bitmap alive in the whole process');
      expect(states[1].bakedCount, 1, reason: 'the counter is process-wide, like the budget');
      expect(states[0].bakedBytes, one);
      expect(states[1].bakeQueueLength, 1);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(microseconds: 16667));
      expect(states[0].mounted, isTrue);
      expect(states[0].flyingCount, 0);
      expect(states[1].imageOf(waiting), isNotNull);
      expect(states[1].bakedBytes, one);
      await tester.pump(const Duration(seconds: 5));
      first.add(_chat('甲甲'));
      await tester.pump();
      expect(states[0].recordCount, 1, reason: 'reclaiming the bitmap keeps its recording');
      expect(states[0].bakeCount, 2);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await first.close();
      await second.close();
      await retractions.close();
    }
  });
}
