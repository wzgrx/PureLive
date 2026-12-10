import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/image_cache.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/danmaku_settings.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';

// U.2h (docs/D-弹幕/D03-飞行弹幕引擎/D03.1-飞行弹幕渲染) c1-c10 and F.2a on the flying layer.

/// Two frames, red then blue, 100 ms each: the animated emoticon played by
/// the flying layer.
final List<int> _animatedGif = base64Decode(
  'R0lGODlhCAAIAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQICgAAACwAAAAACAAIAAAIDwABCBxIsKDB'
  'gwgTKkwYEAAh+QQICgAAACwAAAAACAAIAIEAAP8AAAAAAAAAAAAIDwABCBxIsKDBgwgTKkwYEAA7',
);

/// Two frames with different delays: red for 50 ms, then blue for 250 ms.
final List<int> _variableGif = base64Decode(
  'R0lGODlhCAAIAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQABQAAACwAAAAACAAIAAAIDwABCBxIsKDB'
  'gwgTKkwYEAAh+QQAGQAAACwAAAAACAAIAIEAAP8AAAAAAAAAAAAIDwABCBxIsKDBgwgTKkwYEAA7',
);

/// The colour at [offset] in the layer's last painted frame.
Future<int> _colourAt(WidgetTester tester, Key key, Offset offset) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  final image = (await tester.runAsync(boundary.toImage))!;
  final data = (await tester.runAsync(image.toByteData))!;
  final x = offset.dx.round().clamp(0, image.width - 1);
  final y = offset.dy.round().clamp(0, image.height - 1);
  final index = (y * image.width + x) * 4;
  final colour = data.getUint8(index) << 16 | data.getUint8(index + 1) << 8 | data.getUint8(index + 2);
  image.dispose();
  return colour;
}

LiveMessage _chat(String text, {String id = ''}) =>
    LiveMessage(type: LiveMessageType.chat, userName: 'u', message: text, color: LiveMessageColor.white, messageId: id);

const LiveMessage _local = LiveMessage(
  type: LiveMessageType.chat,
  userName: 'Pure Live',
  message: '本地',
  color: LiveMessageColor.white,
  isLocal: true,
  style: LiveMessageStyle(fontSize: 16, baseSpeed: 100, fontWeight: 500, showStroke: true, strokeWidth: 1),
);

/// Answers every image request with [bytes] and keeps the addresses.
final class _ImageService extends FileService {
  new(this.bytes);

  final List<int> bytes;
  final List<String> urls = [];

  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) async {
    urls.add(url);
    return _ImageResponse(bytes);
  }
}

final class _BlockedImageService extends FileService {
  new(this.bytes);
  final List<int> bytes;
  final Completer<void> released = Completer();
  int requests = 0;
  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) async {
    requests++;
    await released.future;
    return _ImageResponse(bytes);
  }
}

final class _ImageResponse implements FileServiceResponse {
  new(this.bytes);

  final List<int> bytes;

  @override
  Stream<List<int>> get content => Stream.value(bytes);

  @override
  int get contentLength => bytes.length;

  @override
  String? get eTag => null;

  @override
  String get fileExtension => '.png';

  @override
  int get statusCode => 200;

  @override
  DateTime get validTill => DateTime.now().add(const Duration(days: 1));
}

final class _Layer {
  new(this.tester);

  final WidgetTester tester;
  final StreamController<LiveMessage> messages = StreamController.broadcast(sync: true);
  final StreamController<LiveRetraction> retractions = StreamController.broadcast(sync: true);

  Future<void> pump({
    DanmakuLook look = const DanmakuLook(),
    double width = 400,
    double height = 300,
    int? fps,
    double refreshRate = 60,
    bool visible = true,
    bool running = true,
    bool held = false,
    bool tickerEnabled = true,
    int? maxVisible = 48,
    EmoteTable emotes = EmoteTable.empty,
    EdgeInsets giftClearance = EdgeInsets.zero,
    Color? color,
    Color? Function(LiveMessage message)? markedUserColor,
    Key? boundaryKey,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: TickerMode(
        enabled: tickerEnabled,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: height,
            child: RepaintBoundary(
              key: boundaryKey,
              child: DanmakuOverlay(
                messages: messages.stream,
                retractions: retractions.stream,
                look: look,
                visible: visible,
                fps: fps,
                refreshRate: refreshRate,
                running: running,
                held: held,
                maxVisible: maxVisible,
                emotes: emotes,
                giftClearance: giftClearance,
                color: color,
                markedUserColor: markedUserColor,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  DanmakuOverlayState get state => tester.state(find.byType(DanmakuOverlay));

  Rect rect(LiveMessage message) => state.rectOf(message)!;

  /// Frames of a display at [hz] for [seconds].
  Future<void> run(double hz, double seconds) async {
    final frame = Duration(microseconds: (Duration.microsecondsPerSecond / hz).round());
    final frames = (seconds * hz).round();
    for (var i = 0; i < frames; i++) {
      await tester.pump(frame);
    }
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await messages.close();
    await retractions.close();
  }
}

void main() {
  testWidgets('D04.3: zero-size waiting messages expire and the ticker resumes with a new visible message', (
    tester,
  ) async {
    final layer = _Layer(tester);
    try {
      await layer.pump(height: 0);
      layer.messages.add(_chat('zero-size waiting'));
      await tester.pump();
      expect(layer.state.pendingCount, 1);
      await layer.run(60, 6);
      expect(
        layer.state.pendingCount,
        0,
        reason: 'the documented five-second waiting limit also applies without lanes',
      );
      expect(
        tester.binding.transientCallbackCount,
        0,
        reason: 'an expired invisible message must not keep a repaint ticker alive',
      );
      await layer.pump(height: 120);
      final current = _chat('visible after restore');
      layer.messages.add(current);
      await tester.pump();
      expect(layer.state.rectOf(current), isNotNull);
      expect(layer.state.flyingCount, 1);
      expect(tester.takeException(), isNull);
    } finally {
      await layer.close();
    }
  });

  testWidgets('D04.4: a waiting emoticon paints no idle frames until it loads, then enters at once', (tester) async {
    final previous = AppImageCache.manager;
    addTearDown(() => AppImageCache.manager = previous);
    final service = _BlockedImageService(_animatedGif);
    AppImageCache.manager = CacheManager(
      Config('waiting-emote', repo: NonStoringObjectProvider(), fileSystem: MemoryCacheSystem(), fileService: service),
    );
    const url = 'https://emotes.example/waiting.gif';
    final layer = _Layer(tester);
    try {
      await layer.pump(emotes: EmoteTable.of(const {'[wait]': (asset: '', url: url)}));
      final message = _chat('好[wait]');
      layer.messages.add(message);
      await tester.pump();
      expect(layer.state.pendingCount, 1);
      expect(
        tester.binding.transientCallbackCount,
        0,
        reason: 'an emoticon still downloading must not keep the layer painting at 60 Hz',
      );
      expect(layer.state.rectOf(message), isNull);
      final paints = layer.state.paintCount;
      await layer.run(60, 1);
      expect(
        layer.state.pendingCount,
        1,
        reason: 'the message waits for its picture, it does not expire inside a second',
      );
      expect(tester.binding.transientCallbackCount, 0, reason: 'no picture, no frames');
      expect(layer.state.paintCount, paints, reason: 'expiry wakes do not repaint an unready message');
      service.released.complete();
      for (var i = 0; i < 3 && layer.state.rectOf(message) == null; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pump();
      }
      expect(layer.state.rectOf(message), isNotNull, reason: 'the picture arrived and the danmaku flies at once');
      expect(layer.state.pendingCount, 0);
      expect(service.requests, 1);
      expect(tester.takeException(), isNull);
    } finally {
      await layer.close();
      await tester.pump(const Duration(seconds: 11));
    }
  });

  testWidgets('D03.1: a lane that has room again takes the next one, the top lane first', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.pump();
      final first = _chat('第一条');
      layer.messages.add(first);
      await tester.pump();
      final firstRect = layer.rect(first);
      // A lane takes another one once its last is its own width plus
      // `laneGap` in, and that takes `room / speed` seconds.
      final room = (firstRect.width + DanmakuOverlayState.laneGap) / const DanmakuLook().speed;
      await layer.run(60, room + 0.2);
      final second = _chat('第二条');
      layer.messages.add(second);
      await tester.pump();
      // The top lane is used again instead of moving down to an untouched
      // one: the flow packs the top of the picture and reads as rows, not as
      // one message per lane.
      expect(layer.rect(second).top, closeTo(firstRect.top, 0.5));
      expect(layer.rect(second).left, greaterThan(layer.rect(first).left), reason: 'and behind it, not over it');
      expect(layer.state.flyingCount, 2);
      await layer.close();
    } finally {
      await layer.close();
    }
  });

  testWidgets('3.x lanes: the only lane takes the next one only after its last is its width plus laneGap in', (
    tester,
  ) async {
    final layer = _Layer(tester);
    try {
      await layer.pump(height: const DanmakuLook().lane);
      final first = _chat('第一条');
      layer.messages.add(first);
      await tester.pump();
      final firstRect = layer.rect(first);
      final second = _chat('第二条');
      layer.messages.add(second);
      await tester.pump();
      expect(layer.state.rectOf(second), isNull, reason: 'the only lane is still taken');
      final room = (firstRect.width + DanmakuOverlayState.laneGap) / const DanmakuLook().speed;
      await layer.run(60, room + 0.1);
      expect(layer.rect(second).top, closeTo(firstRect.top, 0.5), reason: 'now the only lane has room again');
      expect(layer.rect(second).left, greaterThan(layer.rect(first).left), reason: 'the safe gap remains');
      await layer.close();
    } finally {
      await layer.close();
    }
  });

  testWidgets('D04.5: a standing danmaku paints once, then only when it expires', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.pump();
      final gift = _flyingGift('丁 送出 火箭 ×1', tier: LiveGiftTier.precious);
      layer.messages.add(gift);
      await tester.pump();
      final rect = layer.rect(gift);
      final paints = layer.state.paintCount;
      await layer.run(60, 3.5);
      expect(
        layer.state.paintCount,
        paints,
        reason: 'a standing danmaku paints the same picture; 60 times a second it must not',
      );
      expect(layer.rect(gift), rect, reason: 'it stands still, so its frame is the same');
      await layer.run(60, 1);
      expect(layer.state.rectOf(gift), isNull, reason: 'gone after 4 s');
      expect(layer.state.paintCount, paints + 1, reason: 'one frame clears it');
      expect(layer.state.flyingCount, 0);
      expect(tester.binding.transientCallbackCount, 0, reason: 'nothing is left, so no ticker runs');
      expect(tester.takeException(), isNull);
    } finally {
      await layer.close();
    }
  });

  testWidgets('c1: 3.x lanes of 26 for 16 px, the text in the middle of its lane', (tester) async {
    expect(const DanmakuLook().lane, 26);
    expect(const DanmakuLook(fontSize: 30).lane, 46.5);
    expect(const DanmakuLook(fontSize: 60).lane, 93);
    expect(const DanmakuLook(laneHeight: 20, fontSize: 10).lane, 20, reason: "the mini windows' own lanes (U.2j)");
    final layer = _Layer(tester);
    await layer.pump();
    final first = _chat('一');
    final second = _chat('二');
    layer.messages
      ..add(first)
      ..add(second);
    await tester.pump();
    final a = layer.rect(first);
    final b = layer.rect(second);
    expect(a.left, 400, reason: 'it enters at the right edge');
    expect(a.center.dy, closeTo(13, 0.01));
    expect(b.center.dy, closeTo(26 + 13, 0.01));
    await layer.close();
  });

  testWidgets('the speed is by time: 120 px/s at 60, 90, 120 and 144 Hz', (tester) async {
    final layer = _Layer(tester);
    for (final hz in [60.0, 90.0, 120.0, 144.0]) {
      await layer.pump(refreshRate: hz);
      final message = _chat('同样快 $hz');
      layer.messages.add(message);
      await tester.pump();
      final start = layer.rect(message).left;
      await layer.run(hz, 1);
      expect(start - layer.rect(message).left, closeTo(120, 1), reason: '$hz Hz');
      layer.retractions.add(const LiveRetraction.all());
      await tester.pump();
    }
    await layer.close();
  });

  test('c3: the cap as a whole fraction of the refresh rate', () {
    expect(danmakuFrameDivisor(refreshRate: 60, cap: 60), 1);
    expect(danmakuFrameDivisor(refreshRate: 120, cap: 60), 2);
    expect(danmakuFrameDivisor(refreshRate: 90, cap: 60), 2, reason: '45 a second, even steps');
    expect(danmakuFrameDivisor(refreshRate: 144, cap: 60), 3, reason: '48 a second');
    expect(danmakuFrameDivisor(refreshRate: 120.3, cap: 60), 2);
    expect(danmakuFrameDivisor(refreshRate: 60, cap: 30), 2);
    expect(danmakuFrameDivisor(refreshRate: 144, cap: 144), 1);
    expect(danmakuFrameDivisor(refreshRate: 144), 1, reason: 'no cap: every refresh');
  });

  testWidgets("B08 c4 (R5): a frame with the last one's time moves nothing; the next moves one step, not two", (
    tester,
  ) async {
    final layer = _Layer(tester);
    await layer.pump(refreshRate: 120);
    final message = _chat('同一时刻');
    layer.messages.add(message);
    await tester.pump();
    const frame = Duration(microseconds: 8333);
    await layer.run(120, 0.1);
    var x = layer.rect(message).left;
    final steps = <double>[];
    final paints = <int>[];
    Future<void> next(Duration after) async {
      final painted = layer.state.paintCount;
      await tester.pump(after);
      final now = layer.rect(message).left;
      steps.add(x - now);
      paints.add(layer.state.paintCount - painted);
      x = now;
    }

    // Variable refresh rate: the engine clamps a time that went back, so a
    // frame repeats the last time and the next vsync is two periods on
    // (Flutter #190372).
    await next(frame);
    await next(Duration.zero);
    await next(frame * 2);
    await next(frame);
    await next(Duration.zero);
    await next(frame * 2);
    await next(frame);
    const step = 120 * 8333 / Duration.microsecondsPerSecond;
    expect(steps, [
      closeTo(step, 0.001),
      0,
      closeTo(step, 0.001),
      closeTo(step, 0.001),
      0,
      closeTo(step, 0.001),
      closeTo(step, 0.001),
    ]);
    expect(paints, [1, 0, 1, 1, 0, 1, 1], reason: 'the repeated frame paints nothing');
    await layer.close();
  });

  testWidgets('c3, F.2a: a manual 30 paints about 30 times a second at 60 Hz; 60 at 120 Hz every other refresh', (
    tester,
  ) async {
    final layer = _Layer(tester);
    await layer.pump(fps: 30);
    layer.messages.add(_chat('三十帧'));
    await tester.pump();
    var before = layer.state.paintCount;
    await layer.run(60, 1);
    expect(layer.state.paintCount - before, inInclusiveRange(29, 31));

    await layer.pump(fps: 60, refreshRate: 120);
    before = layer.state.paintCount;
    await layer.run(120, 1);
    expect(layer.state.paintCount - before, inInclusiveRange(59, 61));
    await layer.close();
  });

  testWidgets('c2: a new look applies to the next ones; the ones on screen fly on at their speed', (tester) async {
    final layer = _Layer(tester);
    await layer.pump();
    final old = _chat('旧的');
    layer.messages.add(old);
    await tester.pump();
    // Short enough that the top lane is still taken: the next one takes the
    // lane below it, so its own speed is not held back by the one ahead.
    await layer.run(60, 0.2);
    final x = layer.rect(old).left;
    await layer.pump(look: const DanmakuLook(speed: 240, fontSize: 20));
    final fresh = _chat('新的');
    layer.messages.add(fresh);
    await tester.pump();
    final y = layer.rect(fresh).left;
    await layer.run(60, 0.5);
    expect(layer.state.flyingCount, 2, reason: 'nothing was cleared');
    expect(x - layer.rect(old).left, closeTo(60, 1));
    expect(y - layer.rect(fresh).left, closeTo(120, 1));
    expect(layer.state.lastTextStyle?.fontSize, 20);
    await layer.close();
  });

  testWidgets('c5, c6: the opacity is in the colours, no layer; one layout per content and look', (tester) async {
    final layer = _Layer(tester);
    await layer.pump(look: const DanmakuLook(opacity: 0.25));
    expect(find.byType(Opacity), findsNothing);
    layer.messages
      ..add(_chat('666'))
      ..add(_chat('666'))
      ..add(_chat('666'));
    await tester.pump();
    expect(layer.state.flyingCount, 3);
    expect(layer.state.recordCount, 1);
    expect(layer.state.lastTextStyle?.color?.a, closeTo(0.25, 0.01));
    await layer.close();
  });

  testWidgets('c7: no free lane, they wait (at most four enter a frame); stale ones go after 5 s', (tester) async {
    final layer = _Layer(tester);
    // Two lanes of 26.
    await layer.pump(height: 60);
    for (var i = 0; i < 6; i++) {
      layer.messages.add(_chat('排队的第 $i 条弹幕'));
    }
    await tester.pump();
    expect(layer.state.flyingCount, 2);
    expect(layer.state.pendingCount, 4);
    await layer.run(60, 2);
    expect(layer.state.flyingCount, greaterThan(2), reason: 'the lanes took the next ones');
    expect(layer.state.flyingCount + layer.state.pendingCount, 6);

    // Long ones free a lane only after 3.8 s: the third pair is stale at 5 s.
    layer.retractions.add(const LiveRetraction.all());
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      layer.messages.add(_chat('${'长' * 25}$i'));
    }
    await layer.run(60, 6);
    expect(layer.state.pendingCount, 0);
    expect(layer.state.flyingCount, 4);

    layer.retractions.add(const LiveRetraction.all());
    await layer.pump(height: 600);
    for (var i = 0; i < 10; i++) {
      layer.messages.add(_chat('一下来十条 $i'));
    }
    final before = layer.state.flyingCount;
    await tester.pump(const Duration(milliseconds: 16));
    expect(layer.state.flyingCount - before, 4);
    await layer.close();
  });

  testWidgets('c8, F.2a: the font and text-only mode; the emoticons fly as pictures', (tester) async {
    final layer = _Layer(tester);
    final emotes = EmoteTable.of(const {'[dog]': (asset: 'assets/emo/images/bilibili/dog.png', url: '')});
    await layer.pump(
      look: const DanmakuLook(fontFamily: 'LXGW', textOnly: true),
      emotes: emotes,
    );
    layer.messages.add(_chat('[dog]'));
    await tester.pump();
    expect(layer.state.flyingCount + layer.state.pendingCount, 0, reason: 'nothing is left in text-only mode');
    final text = _chat('好[dog]');
    layer.messages.add(text);
    await tester.pump();
    expect(layer.state.lastTextStyle?.fontFamily, 'LXGW');
    final textOnly = layer.rect(text).width;

    await layer.pump(emotes: emotes);
    final picture = _chat('好[dog]');
    layer.messages.add(picture);
    for (var i = 0; i < 20 && layer.state.rectOf(picture) == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(layer.rect(picture).width, greaterThan(textOnly + 16), reason: 'the picture, 1.3 × the font size');
    await layer.close();
  });

  testWidgets('D03.3 c4: at most 48 remote danmaku on screen by default (3.x); local ones do not count', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 4000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final layer = _Layer(tester);
    // Lanes for far more than 48 short ones.
    await layer.pump(height: 4000);
    for (var i = 0; i < 60; i++) {
      layer.messages.add(_chat('$i'));
    }
    await layer.run(60, 1);
    expect(layer.state.flyingCount, 48);
    expect(layer.state.pendingCount, 12);
    layer.messages
      ..add(_local)
      ..add(_local);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(layer.state.flyingCount, 50, reason: 'the local ones still get a place');
    await layer.close();
  });

  testWidgets('D05.2: "同屏最大弹幕条数": a lower limit lets the next ones wait; a higher one lets them in', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 4000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final layer = _Layer(tester);
    await layer.pump(height: 4000, maxVisible: 10);
    for (var i = 0; i < 30; i++) {
      layer.messages.add(_chat('$i'));
    }
    await layer.run(60, 1);
    expect(layer.state.flyingCount, 10);
    expect(layer.state.pendingCount, 20);

    // Raised while they wait: the waiting ones enter at once (four a frame).
    await layer.pump(height: 4000, maxVisible: 24);
    await layer.run(60, 0.5);
    expect(layer.state.flyingCount, 24);
    expect(layer.state.pendingCount, 6);

    // Lowered: the ones on screen fly on, nothing new enters until fewer
    // than the limit are left.
    await layer.pump(height: 4000, maxVisible: 12);
    layer.messages.add(_chat('等着'));
    await layer.run(60, 0.5);
    expect(layer.state.flyingCount, 24, reason: 'none is taken off the screen');
    expect(layer.state.pendingCount, 7);
    await layer.close();
  });

  testWidgets("Q02.1: a network emoticon loads through the app's image cache (the app proxy)", (tester) async {
    final previous = AppImageCache.manager;
    addTearDown(() => AppImageCache.manager = previous);
    final png = File('assets/emo/images/bilibili/dog.png').readAsBytesSync();
    final service = _ImageService(png);
    AppImageCache.manager = CacheManager(
      Config('test', repo: NonStoringObjectProvider(), fileSystem: MemoryCacheSystem(), fileService: service),
    );
    const url = 'https://emotes.example/dog.png';
    final layer = _Layer(tester);
    await layer.pump(emotes: EmoteTable.of(const {'[dog]': (asset: '', url: url)}));
    final picture = _chat('好[dog]');
    layer.messages.add(picture);
    for (var i = 0; i < 20 && layer.state.rectOf(picture) == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(service.urls, [url]);
    expect(layer.state.rectOf(picture), isNotNull, reason: 'the picture arrived and the danmaku flies');
    await layer.close();
    // flutter_cache_manager's clean-up after a lookup, 10 s later.
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('review: a missing bundled emoticon still falls back to its network URL', (tester) async {
    final previous = AppImageCache.manager;
    addTearDown(() => AppImageCache.manager = previous);
    final service = _ImageService(File('assets/emo/images/bilibili/dog.png').readAsBytesSync());
    AppImageCache.manager = CacheManager(
      Config(
        'review-asset-fallback',
        repo: NonStoringObjectProvider(),
        fileSystem: MemoryCacheSystem(),
        fileService: service,
      ),
    );
    const url = 'https://emotes.example/review-fallback.png';
    final layer = _Layer(tester);
    try {
      await layer.pump(
        emotes: EmoteTable.of(const {'[fallback]': (asset: 'assets/emo/images/review-missing.png', url: url)}),
      );
      final message = _chat('[fallback]');
      layer.messages.add(message);
      for (var i = 0; i < 5 && service.urls.isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pump();
      }
      expect(service.urls, contains(url), reason: 'a failed bundled image must retain the existing network fallback');
    } finally {
      await layer.close();
      await tester.pump(const Duration(seconds: 11));
    }
  });

  testWidgets('c8: an animated emoticon plays its frames on the flying layer, from one download', (tester) async {
    final previous = AppImageCache.manager;
    addTearDown(() => AppImageCache.manager = previous);
    final service = _ImageService(_animatedGif);
    AppImageCache.manager = CacheManager(
      Config('test-animated', repo: NonStoringObjectProvider(), fileSystem: MemoryCacheSystem(), fileService: service),
    );
    const url = 'https://emotes.example/anim.gif';
    const boundary = Key('layer');
    final layer = _Layer(tester);
    await layer.pump(emotes: EmoteTable.of(const {'[动]': (asset: '', url: url)}), boundaryKey: boundary);
    final picture = _chat('[动]');
    layer.messages.add(picture);
    for (var i = 0; i < 20 && layer.state.rectOf(picture) == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(service.urls, [url], reason: 'one download: its bytes carry every frame');
    expect(layer.state.rectOf(picture), isNotNull);

    final first = await _colourAt(tester, boundary, layer.rect(picture).center);
    await tester.pump(const Duration(milliseconds: 150));
    final second = await _colourAt(tester, boundary, layer.rect(picture).center);
    expect(first, isNot(second), reason: 'its second frame (100 ms each) plays');
    await layer.close();
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('V02.96: a long animation degrades to one still instead of looping a truncated sequence', (tester) async {
    final previous = AppImageCache.manager;
    addTearDown(() => AppImageCache.manager = previous);
    final start = _animatedGif.indexOf(0x21, 25 + 19);
    // Repeat both complete GIF image blocks, retaining one header/trailer.
    final longGif = [
      ..._animatedGif.take(start),
      for (var i = 0; i < 65; i++) ..._animatedGif.sublist(start, _animatedGif.length - 1),
      0x3b,
    ];
    final service = _ImageService(longGif);
    AppImageCache.manager = CacheManager(
      Config('long-animation', repo: NonStoringObjectProvider(), fileSystem: MemoryCacheSystem(), fileService: service),
    );
    final layer = _Layer(tester);
    const boundary = Key('long-animation');
    await layer.pump(
      emotes: EmoteTable.of(const {'[long]': (asset: '', url: 'https://emotes.example/long.gif')}),
      boundaryKey: boundary,
    );
    final message = _chat('[long]');
    layer.messages.add(message);
    for (var i = 0; i < 5 && layer.state.rectOf(message) == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pump();
    }
    expect(layer.state.rectOf(message), isNotNull);
    expect(layer.state.emoteResources['frames'], 1);
    await tester.pump(const Duration(milliseconds: 150));
    final before = await _colourAt(tester, boundary, layer.rect(message).center);
    await tester.pump(const Duration(milliseconds: 150));
    expect(await _colourAt(tester, boundary, layer.rect(message).center), before);
    await layer.close();
    await tester.pump(const Duration(seconds: 11));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  });

  testWidgets('V02.96: a finite animation ends on its last frame and releases all reservations', (tester) async {
    final previous = AppImageCache.manager;
    addTearDown(() => AppImageCache.manager = previous);
    final start = _animatedGif.indexOf(0x21, 25 + 19);
    final once = [..._animatedGif.take(25), ..._animatedGif.skip(start)];
    final service = _ImageService(once);
    AppImageCache.manager = CacheManager(
      Config(
        'finite-animation',
        repo: NonStoringObjectProvider(),
        fileSystem: MemoryCacheSystem(),
        fileService: service,
      ),
    );
    final layer = _Layer(tester);
    const boundary = Key('finite-animation');
    await layer.pump(
      emotes: EmoteTable.of(const {'[once]': (asset: '', url: 'https://emotes.example/once.gif')}),
      boundaryKey: boundary,
    );
    final message = _chat('[once]');
    layer.messages.add(message);
    for (var i = 0; i < 5 && layer.state.rectOf(message) == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pump();
    }
    expect(layer.state.rectOf(message), isNotNull);
    // One second of display frames, not one frame a second later: a gap
    // that size is a stall now, and the clocks pause through it (D04.6).
    await layer.run(60, 1);
    expect(await _colourAt(tester, boundary, layer.rect(message).center), 0x0000ff);
    expect(layer.state.emoteResources['frames'], 2);
    await layer.close();
    await tester.pump(const Duration(seconds: 11));
    // A new overlay exposes the same aggregate ledger after the first is gone.
    await layer.pump();
    expect(layer.state.emoteResources, {'active': 0, 'queued': 0, 'bytes': 0, 'frames': 0});
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('c8: each frame keeps its own duration (a GIF can mix fast and slow frames)', (tester) async {
    final previous = AppImageCache.manager;
    addTearDown(() => AppImageCache.manager = previous);
    final service = _ImageService(_variableGif);
    AppImageCache.manager = CacheManager(
      Config('test-variable', repo: NonStoringObjectProvider(), fileSystem: MemoryCacheSystem(), fileService: service),
    );
    const url = 'https://emotes.example/variable.gif';
    const boundary = Key('layer');
    final layer = _Layer(tester);
    await layer.pump(emotes: EmoteTable.of(const {'[动]': (asset: '', url: url)}), boundaryKey: boundary);
    final picture = _chat('[动]');
    layer.messages.add(picture);
    for (var i = 0; i < 20 && layer.state.rectOf(picture) == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(layer.state.rectOf(picture), isNotNull);

    await tester.pump(const Duration(milliseconds: 60));
    expect(await _colourAt(tester, boundary, layer.rect(picture).center), 0x0000FF, reason: 'red lasts 50 ms');
    await tester.pump(const Duration(milliseconds: 250));
    expect(await _colourAt(tester, boundary, layer.rect(picture).center), 0xFF0000, reason: 'blue lasts 250 ms');
    await tester.pump(const Duration(milliseconds: 50));
    expect(await _colourAt(tester, boundary, layer.rect(picture).center), 0x0000FF, reason: 'the loop wraps');
    await layer.close();
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('c8: its frames outliving the emoticon cache keep drawing (no freed image handed to the canvas)', (
    tester,
  ) async {
    final previous = AppImageCache.manager;
    addTearDown(() => AppImageCache.manager = previous);
    final service = _ImageService(_animatedGif);
    AppImageCache.manager = CacheManager(
      Config('test-churn', repo: NonStoringObjectProvider(), fileSystem: MemoryCacheSystem(), fileService: service),
    );
    const url = 'https://emotes.example/first.gif';
    const boundary = Key('layer');
    final layer = _Layer(tester);
    // More pictures than the cache keeps (64), so the first one is dropped.
    final emotes = {
      for (var i = 0; i < 80; i++) '[k$i]': (asset: '', url: 'https://emotes.example/$i.gif'),
      '[动]': (asset: '', url: url),
    };
    await layer.pump(emotes: EmoteTable.of(emotes), boundaryKey: boundary, height: 400);
    final picture = _chat('[动]');
    layer.messages.add(picture);
    for (var i = 0; i < 20 && layer.state.rectOf(picture) == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 200));
    for (var i = 0; i < 80; i++) {
      layer.messages.add(_chat('[k$i]'));
    }
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(layer.state.rectOf(picture), isNotNull, reason: 'it flies on');
    final colour = await _colourAt(tester, boundary, layer.rect(picture).center);
    expect(colour & 0xFFFFFF, isNot(0), reason: 'its frame still draws, not a freed image');
    expect(tester.takeException(), isNull);
    expect(layer.state.emoteResources['active'], lessThanOrEqualTo(2));
    expect(layer.state.emoteResources['queued'], lessThanOrEqualTo(64));
    expect(layer.state.emoteResources['frames'], lessThanOrEqualTo(320));
    expect(layer.state.emoteResources['bytes'], lessThanOrEqualTo(32 * 1024 * 1024));
    await layer.close();
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('V02.96: disposal cancels queued images while native work retains its shared slots', (tester) async {
    final previous = AppImageCache.manager;
    addTearDown(() => AppImageCache.manager = previous);
    final service = _BlockedImageService(_animatedGif);
    AppImageCache.manager = CacheManager(
      Config('blocked-images', repo: NonStoringObjectProvider(), fileSystem: MemoryCacheSystem(), fileService: service),
    );
    final layer = _Layer(tester);
    final emotes = {
      for (var i = 0; i < 100; i++) '[blocked$i]': (asset: '', url: 'https://emotes.example/blocked$i.gif'),
    };
    await layer.pump(emotes: EmoteTable.of(emotes));
    for (var i = 0; i < 100; i++) {
      layer.messages.add(_chat('[blocked$i]'));
    }
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump();
    expect(service.requests, 2);
    expect(layer.state.emoteResources['active'], 2);
    expect(layer.state.emoteResources['queued'], inInclusiveRange(1, 64));
    await layer.close();
    await layer.pump();
    expect(layer.state.emoteResources['active'], 2, reason: 'an uninterruptible shared download still owns its slot');
    expect(layer.state.emoteResources['queued'], 0);
    service.released.complete();
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump();
    expect(layer.state.emoteResources, {'active': 0, 'queued': 0, 'bytes': 0, 'frames': 0});
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('c9: the danmaku at a point; held, everything stands and nothing new enters', (tester) async {
    final layer = _Layer(tester);
    await layer.pump();
    final message = _chat('点我');
    layer.messages.add(message);
    await tester.pump();
    await layer.run(60, 1);
    final rect = layer.rect(message);
    expect(layer.state.messageAt(rect.center), same(message));
    expect(layer.state.messageAt(rect.center.translate(0, 100)), isNull);

    await layer.pump(held: true);
    layer.messages.add(_chat('不进来'));
    await layer.run(60, 1);
    expect(layer.rect(message), rect);
    expect(layer.state.flyingCount, 1);
    await layer.pump();
    await layer.run(60, 0.5);
    expect(layer.rect(message).left, closeTo(rect.left - 60, 1));
    await layer.close();
  });

  testWidgets('D03.4 (V01.3): a pinned danmaku stands, the others fly on; let go, it flies on from there', (
    tester,
  ) async {
    final layer = _Layer(tester);
    // Two lanes of 26.
    await layer.pump(height: 60);
    final pinned = _chat('按住我');
    final other = _chat('照飞');
    layer.messages
      ..add(pinned)
      ..add(other);
    await tester.pump();
    await layer.run(60, 1);
    final at = layer.rect(pinned);
    final before = layer.rect(other);
    expect(layer.state.pinAt(at.center.translate(0, 100)), isNull, reason: 'nothing there');
    expect(layer.state.pinAt(at.center), same(pinned));
    expect(layer.state.pinnedMessage, same(pinned));

    await layer.run(60, 2);
    expect(layer.rect(pinned), at, reason: 'it stands');
    expect(layer.rect(other).left, closeTo(before.left - 240, 2), reason: 'the other flies on, 120 px/s');
    expect(layer.state.messageAt(at.center), same(pinned), reason: 'a long press there finds it');

    layer.state.unpin();
    expect(layer.state.pinnedMessage, isNull);
    await layer.run(60, 0.5);
    expect(layer.rect(pinned).left, closeTo(at.left - 60, 2), reason: 'on from where it stood, at its speed');

    // Everything held (the actions open) while it is pinned: let go after,
    // it does not jump.
    final again = layer.rect(pinned);
    layer.state.pinAt(again.center);
    await layer.pump(height: 60, held: true);
    await layer.run(60, 1);
    layer.state.unpin();
    await layer.pump(height: 60);
    expect(layer.rect(pinned), again);

    // A pinned one taken back is gone, and nothing stays pinned.
    layer.state.pinAt(layer.rect(pinned).center);
    layer.retractions.add(const LiveRetraction.all());
    await tester.pump();
    expect(layer.state.pinnedMessage, isNull);
    expect(layer.state.flyingCount, 0);
    await layer.close();
  });

  testWidgets("D03.4: no new danmaku enters a pinned one's lane; let go, the lane takes them again", (tester) async {
    final layer = _Layer(tester);
    // One lane.
    await layer.pump(height: 30);
    final pinned = _chat('按住我');
    layer.messages.add(pinned);
    await tester.pump();
    await layer.run(60, 1);
    layer.state.pinAt(layer.rect(pinned).center);
    final next = _chat('后来的');
    layer.messages.add(next);
    await layer.run(60, 2);
    expect(layer.state.rectOf(next), isNull, reason: 'well in, but it stands: the lane waits');
    expect(layer.state.pendingCount, 1);
    layer.state.unpin();
    await layer.run(60, 0.1);
    expect(layer.state.rectOf(next), isNotNull);
    expect(layer.state.pendingCount, 0);
    await layer.close();
  });

  test('B02 c3: danmakuRunning: playing; paused only with "继续飘过"; never while it opens, buffers or failed', () {
    for (final behavior in [DanmakuPausedBehavior.pause, DanmakuPausedBehavior.fly]) {
      expect(danmakuRunning(PlaybackStatus.playing, behavior), isTrue, reason: behavior);
      for (final status in [PlaybackStatus.opening, PlaybackStatus.buffering, PlaybackStatus.error]) {
        expect(danmakuRunning(status, behavior), isFalse, reason: '$status $behavior');
      }
    }
    expect(danmakuRunning(PlaybackStatus.paused, DanmakuPausedBehavior.pause), isFalse);
    expect(danmakuRunning(PlaybackStatus.paused, DanmakuPausedBehavior.fly), isTrue);
    expect(danmakuRunning(PlaybackStatus.paused, 'anything else'), isFalse, reason: 'the default');
  });

  testWidgets("c10: a paused video stops the platform's danmaku; a local one still enters and flies", (tester) async {
    final layer = _Layer(tester);
    await layer.pump();
    final message = _chat('暂停');
    layer.messages.add(message);
    await tester.pump();
    await layer.run(60, 0.5);
    await layer.pump(running: false);
    final rect = layer.rect(message);
    layer.messages
      ..add(_chat('暂停时来的'))
      ..add(_local);
    await layer.run(60, 1);
    expect(layer.rect(message), rect);
    expect(layer.state.flyingCount, 2);
    expect(layer.rect(_local).left, closeTo(400 - 100 + 100 / 60, 2), reason: 'its own speed, 100 px/s');
    await layer.close();
  });

  testWidgets('a retraction takes it off the screen', (tester) async {
    final layer = _Layer(tester);
    await layer.pump();
    layer.messages
      ..add(_chat('撤回', id: 'x'))
      ..add(_chat('留下', id: 'y'));
    await tester.pump();
    layer.retractions.add(const LiveRetraction.message('x'));
    await tester.pump();
    expect(layer.state.flyingCount, 1);
    await layer.close();
  });

  group('A08.12: gifts over the picture', () {
    testWidgets('a gift flies in the gift look, recorded once; frames only move it; the one colour does not touch it', (
      tester,
    ) async {
      final layer = _Layer(tester);
      await layer.pump(color: const Color(0xFF00FF00));
      final gift = _flyingGift('甲 送出 告白气球 ×1');
      layer.messages.add(gift);
      await tester.pump();
      expect(layer.state.recordCount, 1);
      final style = layer.state.lastTextStyle!;
      expect(style.color, LivePalettes.danmakuGift, reason: 'gold, whatever the one colour is');
      expect(style.fontWeight!.value, greaterThanOrEqualTo(600));
      // The frame and the icon around the words: wider than the words alone.
      final chat = _chat('甲 送出 告白气球 ×1');
      layer.messages.add(chat);
      await tester.pump();
      expect(layer.rect(gift).width, greaterThan(layer.rect(chat).width + 16));
      expect(layer.rect(gift).height, lessThanOrEqualTo(const DanmakuLook().lane));
      expect(layer.state.lastTextStyle!.color, const Color(0xFF00FF00));
      final records = layer.state.recordCount;
      final painted = layer.state.paintCount;
      layer.messages.add(_flyingGift('甲 送出 告白气球 ×1'));
      await layer.run(60, 1);
      expect(layer.state.recordCount, records, reason: 'the same gift again: from the cache');
      expect(layer.state.paintCount - painted, inInclusiveRange(59, 61), reason: 'one painting a frame, as for chat');
      expect(layer.rect(gift).left, closeTo(400 - 120 * 61 / 60, 3), reason: 'it scrolls at the look speed');
      await layer.close();
    });

    testWidgets('the danmaku outline and opacity apply to it (readable on the video)', (tester) async {
      final layer = _Layer(tester);
      await layer.pump(look: const DanmakuLook(opacity: 0.5, strokeWidth: 2));
      layer.messages.add(_flyingGift('乙 送出 飞机 ×1'));
      await tester.pump();
      final style = layer.state.lastTextStyle!;
      expect(style.color!.a, closeTo(0.5, 0.01));
      expect(style.color!.withValues(alpha: 1), LivePalettes.danmakuGift);
      await layer.pump(look: const DanmakuLook(stroke: false));
      layer.messages.add(_flyingGift('丙 送出 飞机 ×1'));
      await tester.pump();
      expect(layer.state.recordCount, 2, reason: 'another look, another recording');
      await layer.close();
    });

    testWidgets('a precious one stands at the top, centred, for 4 s, over the chat flying past', (tester) async {
      final layer = _Layer(tester);
      await layer.pump();
      final gift = _flyingGift('丁 送出 火箭 ×1', tier: LiveGiftTier.precious);
      layer.messages.add(gift);
      await tester.pump();
      final rect = layer.rect(gift);
      expect(rect.center.dx, closeTo(200, 0.5));
      expect(rect.top, lessThan(const DanmakuLook().lane));
      final second = _flyingGift('戊 送出 火箭 ×1', tier: LiveGiftTier.precious);
      layer.messages.add(second);
      await tester.pump();
      expect(layer.rect(second).top, closeTo(rect.top + const DanmakuLook().lane, 0.5), reason: 'the next place');
      await layer.run(60, 3.5);
      expect(layer.rect(gift), rect, reason: 'it stands');
      await layer.run(60, 1);
      expect(layer.state.rectOf(gift), isNull, reason: 'gone after 4 s');
      expect(DanmakuOverlayState.giftHold, const Duration(seconds: 4));
      await layer.close();
    });

    testWidgets('fullscreen bars: gifts keep clear of them; the chat does not change', (tester) async {
      final layer = _Layer(tester);
      const clear = EdgeInsets.only(top: 60, bottom: 60);
      await layer.pump(giftClearance: clear);
      final held = _flyingGift('甲 送出 火箭 ×1', tier: LiveGiftTier.precious);
      final gifts = [for (var i = 0; i < 6; i++) _flyingGift('观众$i 送出 告白气球 ×1')];
      final chat = _chat('聊天');
      layer.messages
        ..add(chat)
        ..add(held);
      gifts.forEach(layer.messages.add);
      // Four enter a frame.
      await tester.pump();
      await layer.run(60, 0.1);
      expect(layer.rect(chat).top, lessThan(26), reason: 'the chat takes the first lane as before');
      expect(layer.rect(held).top, greaterThanOrEqualTo(60));
      for (final gift in gifts) {
        final rect = layer.rect(gift);
        expect(rect.top, greaterThanOrEqualTo(60), reason: '${gift.message}: below the top bar');
        expect(rect.bottom, lessThanOrEqualTo(300 - 60), reason: '${gift.message}: above the bottom bar');
      }
      await layer.close();
    });

    testWidgets('the display range and the bars leave no lane: a gift takes the lanes there are', (tester) async {
      final layer = _Layer(tester);
      await layer.pump(look: const DanmakuLook(area: 0.2), giftClearance: const EdgeInsets.only(top: 120));
      final gift = _flyingGift('甲 送出 告白气球 ×1');
      layer.messages.add(gift);
      await tester.pump();
      expect(layer.rect(gift).bottom, lessThanOrEqualTo(300 * 0.2), reason: 'inside the display range');
      await layer.close();
    });

    testWidgets('"同屏最大弹幕条数" counts gifts with the chat; a gift over it waits in the same line', (tester) async {
      final layer = _Layer(tester);
      await layer.pump(maxVisible: 2);
      final gift = _flyingGift('甲 送出 告白气球 ×1');
      layer.messages
        ..add(_chat('一'))
        ..add(_chat('二'))
        ..add(gift);
      await tester.pump();
      expect(layer.state.flyingCount, 2);
      expect(layer.state.rectOf(gift), isNull);
      expect(layer.state.pendingCount, 1);
      await layer.pump(maxVisible: 3);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(layer.state.rectOf(gift), isNotNull);
      await layer.close();
    });

    testWidgets('its picture: the icon until it has loaded, not recorded again; the next one has it', (tester) async {
      final previous = AppImageCache.manager;
      addTearDown(() => AppImageCache.manager = previous);
      final png = File('assets/emo/images/bilibili/dog.png').readAsBytesSync();
      final service = _ImageService(png);
      AppImageCache.manager = CacheManager(
        Config('gift', repo: NonStoringObjectProvider(), fileSystem: MemoryCacheSystem(), fileService: service),
      );
      const url = 'https://gifts.example/rocket.png';
      final layer = _Layer(tester);
      await layer.pump();
      final first = _flyingGift('甲 送出 火箭 ×1', icon: url);
      layer.messages.add(first);
      await tester.pump();
      expect(layer.state.rectOf(first), isNotNull, reason: 'it does not wait for its picture');
      final width = layer.rect(first).width;
      for (var i = 0; i < 20 && service.urls.isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
      expect(service.urls, [url]);
      expect(layer.state.recordCount, 1, reason: 'the one on screen is not recorded again');
      expect(layer.rect(first).width, width);
      layer.messages.add(_flyingGift('甲 送出 火箭 ×1', icon: url));
      await tester.pump();
      expect(layer.state.recordCount, 2, reason: 'the next one is recorded with the picture');
      await layer.close();
      await tester.pump(const Duration(seconds: 11));
    });

    test('the frame: thicker for a precious gift, so the tiers differ without their colour', () {
      expect(giftFrameWidth(LiveGiftTier.precious), greaterThan(giftFrameWidth(LiveGiftTier.valuable)));
    });
  });

  testWidgets('a new look lays the lanes out again: no lane index carried over', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.pump(height: 260);
      layer.messages.add(_chat('原来的字号'));
      await tester.pump();
      final builds = layer.state.laneBuilds;
      expect(builds, 1);
      // 260 / 25 and 260 / 26 are both ten lanes: the count alone would not
      // take the index again, the look has to.
      await layer.pump(height: 260, look: const DanmakuLook(laneHeight: 25));
      final next = _chat('新的字号');
      layer.messages.add(next);
      await tester.pump();
      expect(layer.state.laneBuilds, builds + 1, reason: 'the lanes are worked out for the look in force');
      expect(layer.state.rectOf(next), isNotNull);
      final tall = const DanmakuLook(laneHeight: 25).lane;
      expect(layer.rect(next).top % tall, lessThan(tall), reason: 'laid out on the new lanes');
    } finally {
      await layer.close();
    }
  });

  group('A08.14: the counters that decide whether anything enters', () {
    testWidgets('a retraction that empties the waiting queue does not stop the next ones entering', (tester) async {
      final previous = AppImageCache.manager;
      addTearDown(() => AppImageCache.manager = previous);
      final service = _BlockedImageService(_animatedGif);
      AppImageCache.manager = CacheManager(
        Config(
          'unready-retract',
          repo: NonStoringObjectProvider(),
          fileSystem: MemoryCacheSystem(),
          fileService: service,
        ),
      );
      const url = 'https://emotes.example/blocked.gif';
      final layer = _Layer(tester);
      try {
        await layer.pump(emotes: EmoteTable.of(const {'[wait]': (asset: '', url: url)}));
        final blocked = _chat('好[wait]', id: 'b1');
        layer.messages.add(blocked);
        await tester.pump();
        expect(layer.state.pendingCount, 1);
        expect(layer.state.rectOf(blocked), isNull);
        layer.retractions.add(const LiveRetraction.message('b1'));
        await tester.pump();
        expect(layer.state.pendingCount, 0);
        final next = _chat('撤回之后来的');
        layer.messages.add(next);
        await tester.pump();
        await layer.run(60, 0.1);
        expect(layer.state.rectOf(next), isNotNull, reason: 'one unready left counted blocks every entry for good');
        service.released.complete();
      } finally {
        await layer.close();
        await tester.pump(const Duration(seconds: 11));
      }
    });

    testWidgets('pausing empties the waiting queue; playing again still lets the next one in', (tester) async {
      final previous = AppImageCache.manager;
      addTearDown(() => AppImageCache.manager = previous);
      final service = _BlockedImageService(_animatedGif);
      AppImageCache.manager = CacheManager(
        Config(
          'unready-pause',
          repo: NonStoringObjectProvider(),
          fileSystem: MemoryCacheSystem(),
          fileService: service,
        ),
      );
      const url = 'https://emotes.example/blocked.gif';
      final layer = _Layer(tester);
      try {
        await layer.pump(emotes: EmoteTable.of(const {'[wait]': (asset: '', url: url)}));
        layer.messages.add(_chat('好[wait]'));
        await tester.pump();
        expect(layer.state.pendingCount, 1);
        await layer.pump(running: false);
        expect(layer.state.pendingCount, 0);
        await layer.pump();
        final next = _chat('继续播放之后来的');
        layer.messages.add(next);
        await tester.pump();
        await layer.run(60, 0.1);
        expect(layer.state.rectOf(next), isNotNull, reason: 'the pause dropped its unready count too');
        service.released.complete();
      } finally {
        await layer.close();
        await tester.pump(const Duration(seconds: 11));
      }
    });

    testWidgets('the marked user is looked up once per message, not once per use', (tester) async {
      var calls = 0;
      final layer = _Layer(tester);
      try {
        await layer.pump(
          markedUserColor: (message) {
            calls++;
            return const Color(0xFF00FF00);
          },
        );
        layer.messages.add(_chat('标记的用户'));
        await tester.pump();
        expect(calls, 1, reason: 'the star and the ink share the one lookup');
        expect(layer.state.lastTextStyle!.color, const Color(0xFF00FF00));
      } finally {
        await layer.close();
      }
    });
  });

  group('A08.13: the recorded pictures: two generations, sized by the setting', () {
    /// Feeds [count] never-seen messages, a busy chat, then the hot one again.
    Future<void> burst(WidgetTester tester, _Layer layer, int count) async {
      for (var i = 0; i < count; i++) {
        layer.messages.add(_chat('一句话$i'));
        await tester.pump();
        await layer.run(60, 0.12);
      }
    }

    testWidgets('"同屏最大弹幕条数" 96 keeps twice as many (192): 150 never-seen words do not drop the hot one', (
      tester,
    ) async {
      final layer = _Layer(tester);
      try {
        await layer.pump(maxVisible: 96);
        layer.messages.add(_chat('666'));
        await tester.pump();
        expect(layer.state.recordCount, 1);
        await burst(tester, layer, 150);
        final records = layer.state.recordCount;
        expect(records, greaterThanOrEqualTo(151), reason: 'each never-seen one is recorded once');
        layer.messages.add(_chat('666'));
        await tester.pump();
        expect(layer.state.recordCount, records, reason: '192 kept = 2 × 96 on screen: still there');
      } finally {
        await layer.close();
      }
    });

    testWidgets('a small setting keeps at least 96: 70 never-seen words do not drop the hot one', (tester) async {
      final layer = _Layer(tester);
      try {
        await layer.pump(maxVisible: 20);
        layer.messages.add(_chat('666'));
        await tester.pump();
        await burst(tester, layer, 70);
        final records = layer.state.recordCount;
        layer.messages.add(_chat('666'));
        await tester.pump();
        expect(layer.state.recordCount, records, reason: '2 × 20 is under the 96 floor');
      } finally {
        await layer.close();
      }
    });

    testWidgets('turning the setting down drops pictures, never one the screen still draws', (tester) async {
      final layer = _Layer(tester);
      try {
        await layer.pump(maxVisible: 120);
        for (var i = 0; i < 80; i++) {
          layer.messages.add(_chat('条目$i'));
          await tester.pump();
          await layer.run(60, 0.06);
        }
        expect(layer.state.flyingCount, greaterThan(20));
        await layer.pump(maxVisible: 10);
        await layer.run(60, 0.3);
        await layer.pump(maxVisible: 120);
        await layer.run(60, 0.1);
        expect(tester.takeException(), isNull, reason: 'a freed picture must not reach the canvas');
        expect(layer.state.flyingCount, greaterThan(20));
      } finally {
        await layer.close();
      }
    });
  });

  group('D04.6: a window that loses focus', () {
    testWidgets('a visible slow delivered frame advances the clocks', (tester) async {
      final layer = _Layer(tester);
      try {
        await layer.pump();
        final message = _chat('窗口失焦');
        layer.messages.add(message);
        await tester.pump();
        await layer.run(60, 0.1);
        final before = layer.rect(message);
        final paints = layer.state.paintCount;
        // A visible unfocused window still advances at120px/s, even when the
        // engine delivers a frame after a two-second interval.
        await tester.pump(const Duration(seconds: 2));
        final after = layer.rect(message);
        expect(after, isNotNull, reason: 'the two seconds did not expire it');
        expect(before.left - after.left, closeTo(240, 1), reason: 'visible time is not a pause');
        expect(layer.state.paintCount, greaterThan(paints), reason: 'the delivered frame paints');
      } finally {
        await layer.close();
      }
    });

    testWidgets('a window that comes back is painted again, whatever the gate says', (tester) async {
      final layer = _Layer(tester);
      try {
        await layer.pump();
        layer.messages.add(_flyingGift('礼物 x1', tier: LiveGiftTier.precious));
        await tester.pump();
        await layer.run(60, 0.2);
        final paints = layer.state.paintCount;
        // Only a standing gift is left: nothing moves, nothing enters, so the
        // gate alone would keep the last raster — the trail a focus loss leaves.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        expect(layer.state.paintCount, paints + 1, reason: 'coming back paints once');
      } finally {
        await layer.close();
      }
    });
  });

  // PR330 preserves the current visible-clock, expiry and ticker-owner contracts.
  testWidgets('PR330 review: a visible inactive view still advances on repeated coarse delivered frames', (
    tester,
  ) async {
    final layer = _Layer(tester);
    try {
      await layer.pump(look: const DanmakuLook(speed: 40));
      final message = _chat('visible coarse cadence');
      layer.messages.add(message);
      await tester.pump();
      await layer.run(60, .1);
      final before = layer.rect(message);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(
        before.left - layer.rect(message).left,
        greaterThanOrEqualTo(80),
        reason: 'visible/unfocused is not hidden; a recurring 1Hz delivery must not freeze the media clock',
      );
    } finally {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await layer.close();
    }
  });

  testWidgets('PR330 review: a blocked image cannot suspend the five-second pending expiry', (tester) async {
    final previous = AppImageCache.manager;
    final service = _BlockedImageService(_animatedGif);
    AppImageCache.manager = CacheManager(
      Config(
        'review-unready-ttl',
        repo: NonStoringObjectProvider(),
        fileSystem: MemoryCacheSystem(),
        fileService: service,
      ),
    );
    final layer = _Layer(tester);
    try {
      await layer.pump(emotes: EmoteTable.of(const {'[wait]': (asset: '', url: 'https://emotes.example/review.gif')}));
      final message = _chat('old [wait]');
      layer.messages.add(message);
      await tester.pump();
      expect(layer.state.pendingCount, 1);
      await layer.run(60, 6);
      expect(layer.state.pendingCount, 0, reason: 'emote loading may take10s but the message itself may only wait5s');
      service.released.complete();
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pump();
      expect(layer.state.rectOf(message), isNull, reason: 'late image must not resurrect expired waiting work');
    } finally {
      if (!service.released.isCompleted) service.released.complete();
      await layer.close();
      await tester.pump(const Duration(seconds: 11));
      AppImageCache.manager = previous;
    }
  });

  testWidgets('PR330 review: standing-gift idle timer respects an ancestor disabled TickerMode', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.pump();
      layer.messages.add(_flyingGift('fixture precious', tier: LiveGiftTier.precious));
      await tester.pump();
      await layer.run(60, .1); // less than250ms, so idle timer is still pending.
      await layer.pump(tickerEnabled: false);
      final paints = layer.state.paintCount;
      await tester.pump(const Duration(seconds: 1));
      expect(
        layer.state.paintCount,
        paints,
        reason: 'the idle timer must not unmute a ticker that the ancestor disabled',
      );
      final hidden = _chat('message while ticker mode is disabled');
      layer.messages.add(hidden);
      await tester.pump(const Duration(seconds: 1));
      expect(layer.state.paintCount, paints, reason: 'a message wake also respects the ancestor');
      await layer.pump();
      await layer.run(60, .1);
      expect(layer.state.rectOf(hidden), isNotNull, reason: 'reenabling the ancestor resumes pending work');
    } finally {
      await layer.close();
    }
  });

  testWidgets('PR330 review: reported144Hz with actual60Hz delivery retains the local315 cap fix', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.pump(fps: 60, refreshRate: 144, look: const DanmakuLook(speed: 40));
      layer.messages.add(_chat('delivery versus display'));
      await tester.pump();
      await layer.run(60, .1);
      final paints = layer.state.paintCount;
      await layer.run(60, 1);
      expect(
        layer.state.paintCount - paints,
        greaterThanOrEqualTo(57),
        reason: 'ticks already at the cap must not be halved to30 by the physical display divisor',
      );
    } finally {
      await layer.close();
    }
  });

  testWidgets('PR330 + #332: bottom-fixed remote chat does not block top precious gift lane 0', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.pump(
        height: 240,
        look: const DanmakuLook(scrollEnabled: false, bottomEnabled: true),
        giftClearance: const EdgeInsets.only(top: 24, bottom: 24),
      );
      final bottom = _chat('底部固定不占顶部车道');
      layer.messages.add(bottom);
      await tester.pump();
      expect(layer.state.rectOf(bottom), isNotNull);
      final gift = _flyingGift('甲 送出 嘉年华 ×1', tier: LiveGiftTier.precious);
      layer.messages.add(gift);
      await tester.pump();
      final giftRect = layer.rect(gift);
      final bottomRect = layer.rect(bottom);
      expect(giftRect.top, lessThan(24 + const DanmakuLook().lane), reason: 'precious gift takes top lane 0');
      expect(giftRect.overlaps(bottomRect), isFalse);
    } finally {
      await layer.close();
    }
  });

  testWidgets('PR330 + #332: top-fixed remote chat reserves top lane 0 so precious gift takes lane 1', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.pump(
        height: 240,
        look: const DanmakuLook(scrollEnabled: false, topEnabled: true),
        giftClearance: const EdgeInsets.only(top: 24, bottom: 24),
      );
      final topFixed = _chat('顶部固定占第0车道');
      layer.messages.add(topFixed);
      await tester.pump();
      final topRect = layer.rect(topFixed);
      final gift = _flyingGift('乙 送出 嘉年华 ×1', tier: LiveGiftTier.precious);
      layer.messages.add(gift);
      await tester.pump();
      final giftRect = layer.rect(gift);
      expect(giftRect.overlaps(topRect), isFalse, reason: 'precious gift must not cover top-fixed danmaku');
      expect(giftRect.top, greaterThanOrEqualTo(topRect.bottom));
    } finally {
      await layer.close();
    }
  });

  testWidgets('PR330: scrolling exits clear lane index in O(1) without full rebuilds', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.pump(width: 240, height: 120, look: const DanmakuLook(speed: 240));
      final first = _chat('第一条先离开');
      layer.messages.add(first);
      await tester.pump();
      final buildsAfterFirst = layer.state.laneBuilds;
      expect(buildsAfterFirst, 1);
      // Wait long enough for lane 0 to accept a second message behind `first`,
      // then let `first` exit as a non-tail item and `second` exit as the tail.
      await layer.run(60, 0.8);
      final second = _chat('第二条紧跟其后');
      layer.messages.add(second);
      await tester.pump();
      await layer.run(60, 1);
      expect(layer.state.rectOf(first), isNull);
      final third = _chat('第三条继续进入');
      layer.messages.add(third);
      await tester.pump();
      await layer.run(60, 2.5);
      expect(layer.state.flyingCount, 0);
      final fourth = _chat('全部离开后的新消息');
      layer.messages.add(fourth);
      await tester.pump();
      expect(layer.state.rectOf(fourth), isNotNull);
      expect(
        layer.state.laneBuilds,
        buildsAfterFirst,
        reason: 'exits must update _laneLast in O(1) instead of forcing full lane index rebuilds',
      );
    } finally {
      await layer.close();
    }
  });

  testWidgets('PR330: resumed lifecycle skips repaint when overlay is empty or invisible', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.pump();
      final emptyPaints = layer.state.paintCount;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(layer.state.paintCount, emptyPaints, reason: 'empty overlay need not repaint on resume');
      await layer.pump(visible: false);
      final hiddenPaints = layer.state.paintCount;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(layer.state.paintCount, hiddenPaints, reason: 'invisible overlay need not repaint on resume');
    } finally {
      await layer.close();
    }
  });
}

/// A gift as the room's gate hands it to the flying layer: its words, a
/// value of the [tier].
LiveMessage _flyingGift(String words, {LiveGiftTier tier = LiveGiftTier.valuable, String? icon}) {
  final gift = LiveGift(
    name: '礼物',
    totalValue: tier == LiveGiftTier.precious ? 500000 : 52000,
    unit: LiveGiftUnit.goldSeed,
    iconUrl: icon == null ? null : Uri.parse(icon),
  );
  return LiveMessage(
    type: LiveMessageType.gift,
    userName: words.split(' ').first,
    message: words,
    color: LiveMessageColor.white,
    data: gift,
  );
}
