import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';

LiveMessage _message(String text) =>
    LiveMessage(type: LiveMessageType.chat, userName: 'reader', message: text, color: LiveMessageColor.white);

final class _Layer {
  new(this.tester);
  final WidgetTester tester;
  final messages = StreamController<LiveMessage>.broadcast(sync: true);
  final retractions = StreamController<LiveRetraction>.broadcast(sync: true);
  final key = GlobalKey<DanmakuOverlayState>();
  DanmakuOverlayState get state => key.currentState!;

  Future<void> show({
    DanmakuLook look = const DanmakuLook(),
    bool running = true,
    bool held = false,
    int maxVisible = 48,
    Stream<LiveMessage>? stream,
    double height = 300,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: height,
          child: DanmakuOverlay(
            key: key,
            messages: stream ?? messages.stream,
            retractions: retractions.stream,
            look: look,
            running: running,
            held: held,
            maxVisible: maxVisible,
            giftClearance: const EdgeInsets.only(top: 40, bottom: 50),
          ),
        ),
      ),
    ),
  );

  Future<void> advance(int seconds) async {
    for (var frame = 0; frame < seconds * 60; frame++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    await messages.close();
    await retractions.close();
  }
}

void main() {
  testWidgets('332 default keeps one scrolling copy; all remote styles can be disabled', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.show();
      layer.messages.add(_message('legacy'));
      await tester.pump();
      expect(layer.state.flyingCount, 1);
      expect(layer.state.debugFlying.single.$2.left, 400);
      await layer.show(look: const DanmakuLook(scrollEnabled: false));
      expect(layer.state.flyingCount, 0);
      layer.messages.add(_message('off'));
      await tester.pump();
      expect(layer.state.flyingCount, 0);
      expect(layer.state.pendingCount, 0);
    } finally {
      await layer.close();
    }
  });

  testWidgets('332 top and bottom copies stay centered clear of bars, and retract together', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.show(look: const DanmakuLook(scrollEnabled: false, topEnabled: true, bottomEnabled: true));
      final message = _message('readable');
      layer.messages.add(message);
      await tester.pump();
      expect(layer.state.flyingCount, 2);
      final boxes = layer.state.debugFlying.map((item) => item.$2).toList();
      for (final box in boxes) {
        expect(box.center.dx, closeTo(200, .01));
        expect(box.top, greaterThanOrEqualTo(40));
        expect(box.bottom, lessThanOrEqualTo(250));
      }
      expect(boxes.first.overlaps(boxes.last), isFalse);
      final before = List<Rect>.of(boxes);
      await layer.advance(1);
      expect(layer.state.debugFlying.map((item) => item.$2).toList(), before);
      expect(layer.state.messageAt(boxes.first.center), same(message));
      layer.retractions.add(const LiveRetraction.all());
      await tester.pump();
      expect(layer.state.flyingCount, 0);
      expect(layer.state.pendingCount, 0);
    } finally {
      await layer.close();
    }
  });

  testWidgets('332 reverse moves right at the configured speed without changing text geometry', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.show(look: const DanmakuLook(reverse: true));
      final message = _message('left to right');
      layer.messages.add(message);
      await tester.pump();
      final first = layer.state.rectOf(message)!;
      expect(first.right, closeTo(0, .01));
      await layer.advance(1);
      final next = layer.state.rectOf(message)!;
      expect(next.left - first.left, closeTo(120, 1));
      expect(next.size, first.size);
      expect(layer.state.messageAt(next.center), same(message));
      await layer.advance(5);
      expect(layer.state.flyingCount, 0);
    } finally {
      await layer.close();
    }
  });

  testWidgets('332 fixed style lifetime freezes while paused and resumes without collecting remote chat', (
    tester,
  ) async {
    final layer = _Layer(tester);
    const look = DanmakuLook(scrollEnabled: false, topEnabled: true, fixedSeconds: 3);
    try {
      await layer.show(look: look);
      layer.messages.add(_message('pause'));
      await tester.pump();
      await layer.advance(1);
      await layer.show(look: look, running: false);
      await layer.advance(5);
      layer.messages.add(_message('not admitted'));
      await tester.pump();
      expect(layer.state.flyingCount, 1);
      await layer.show(look: look);
      await layer.advance(4);
      expect(layer.state.flyingCount, 0);
      expect(tester.binding.transientCallbackCount, 0);
    } finally {
      await layer.close();
    }
  });

  testWidgets('332 combined styles share the cap and turning off a style removes only its copies', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.show(look: const DanmakuLook(topEnabled: true, bottomEnabled: true), maxVisible: 3);
      layer.messages.add(_message('three styles'));
      await tester.pump();
      expect(layer.state.flyingCount, 3);
      layer.messages.add(_message('must wait'));
      await tester.pump();
      expect(layer.state.flyingCount, 3);
      expect(layer.state.pendingCount, greaterThan(0));
      await layer.show(maxVisible: 3);
      expect(layer.state.debugFlying.where((item) => item.$2.center.dx == 200), isEmpty);
      expect(layer.state.flyingCount, lessThanOrEqualTo(2));
      expect(layer.state.pendingCount, lessThanOrEqualTo(1));
    } finally {
      await layer.close();
    }
  });

  testWidgets('332 changing room stream clears previous room copies before the next message', (tester) async {
    final layer = _Layer(tester);
    final other = StreamController<LiveMessage>.broadcast(sync: true);
    try {
      const look = DanmakuLook(scrollEnabled: false, topEnabled: true, bottomEnabled: true);
      await layer.show(look: look);
      final old = _message('old room');
      layer.messages.add(old);
      await tester.pump();
      expect(layer.state.flyingCount, 2);
      await layer.show(look: look, stream: other.stream);
      expect(layer.state.flyingCount, 0, reason: 'no old room messages in a reused player');
      other.add(_message('new room'));
      await tester.pump();
      expect(layer.state.flyingCount, 2);
      expect(layer.state.debugFlying.any((item) => identical(item.$1, old)), isFalse);
    } finally {
      await layer.close();
      await other.close();
    }
  });

  testWidgets('332 local compositions retain their own style when remote styles are off', (tester) async {
    final layer = _Layer(tester);
    try {
      await layer.show(look: const DanmakuLook(scrollEnabled: false), running: false);
      layer.messages.add(
        const LiveMessage(
          type: LiveMessageType.chat,
          userName: 'local',
          message: 'my own style',
          color: LiveMessageColor.white,
          isLocal: true,
          style: LiveMessageStyle(
            fontSize: 16,
            baseSpeed: 100,
            fontWeight: 500,
            showStroke: true,
            strokeWidth: 1,
            placement: LiveMessagePlacement.bottom,
          ),
        ),
      );
      await tester.pump();
      expect(layer.state.flyingCount, 1);
      expect(layer.state.debugFlying.single.$2.center.dx, closeTo(200, .01));
    } finally {
      await layer.close();
    }
  });
}
