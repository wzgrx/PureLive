import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';

void main() {
  LiveMessage chat(String text, {String? id}) => LiveMessage(
    type: LiveMessageType.chat,
    userName: 'tester',
    message: text,
    color: LiveMessageColor.white,
    messageId: id ?? '',
  );

  void expectZeroOverlaps(DanmakuOverlayState state, {required String context}) {
    final items = state.debugFlying;
    for (var i = 0; i < items.length; i++) {
      for (var j = i + 1; j < items.length; j++) {
        final a = items[i];
        final b = items[j];
        expect(
          a.$2.overlaps(b.$2),
          isFalse,
          reason: '$context: "${a.$1.message}" (${a.$2}) overlapped "${b.$1.message}" (${b.$2})',
        );
      }
    }
  }

  Future<void> pumpFrames(
    WidgetTester tester,
    DanmakuOverlayState state, {
    required int frames,
    required String label,
    Duration step = const Duration(milliseconds: 16),
  }) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(step);
      expectZeroOverlaps(state, context: '$label frame $i');
    }
  }

  testWidgets('#355: 4s stall/pause resume + topClearance collapse produces zero overlapping rectangles', (
    tester,
  ) async {
    final messages = StreamController<LiveMessage>.broadcast();
    final retractions = StreamController<LiveRetraction>.broadcast();
    addTearDown(() async {
      await messages.close();
      await retractions.close();
    });

    Widget buildOverlay({
      required bool running,
      required double topClearance,
      DanmakuLook look = const DanmakuLook(),
    }) => Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 480,
          height: 200,
          child: DanmakuOverlay(
            messages: messages.stream,
            retractions: retractions.stream,
            look: look,
            running: running,
            topClearance: topClearance,
            refreshRate: 60,
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildOverlay(running: true, topClearance: 40));
    final state = tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay));

    // Fill initial lanes under topClearance = 40.
    for (var i = 0; i < 6; i++) {
      messages.add(chat('顶部留白时的弹幕长度测试_$i'));
    }
    await pumpFrames(tester, state, frames: 25, label: 'initial');
    expect(state.flyingCount, greaterThanOrEqualTo(4));

    // Simulate network stall / buffering pause for 4 seconds.
    await tester.pumpWidget(buildOverlay(running: false, topClearance: 40));
    await pumpFrames(tester, state, frames: 250, label: 'stalled-4s');

    // Resume playback and collapse topClearance from 40 -> 0 while a burst arrives.
    await tester.pumpWidget(buildOverlay(running: true, topClearance: 0));
    for (var i = 0; i < 20; i++) {
      messages.add(chat('恢复后突发长弹幕防重合检测_$i'));
    }
    await pumpFrames(tester, state, frames: 180, label: 'resumed-collapsed');

    // Also test expanding topClearance back to 44 mid-flight with a second burst.
    await tester.pumpWidget(buildOverlay(running: true, topClearance: 44));
    for (var i = 0; i < 16; i++) {
      messages.add(chat('再次展开顶栏弹幕_$i'));
    }
    await pumpFrames(tester, state, frames: 150, label: 'expanded-clearance');
  });

  testWidgets('#355: long-press pinning synchronously pauses same-lane trailing followers without collision', (
    tester,
  ) async {
    final messages = StreamController<LiveMessage>.broadcast();
    final retractions = StreamController<LiveRetraction>.broadcast();
    addTearDown(() async {
      await messages.close();
      await retractions.close();
    });

    const look = DanmakuLook(speed: 120);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 480,
            height: look.lane, // Single lane forces trailing followers onto the exact same lane.
            child: DanmakuOverlay(
              messages: messages.stream,
              retractions: retractions.stream,
              look: look,
              refreshRate: 60,
            ),
          ),
        ),
      ),
    );
    final state = tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay));

    final leader = chat('前车弹幕');
    messages.add(leader);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final leaderWidth = state.rectOf(leader)!.width;
    final waitSec = (leaderWidth + DanmakuOverlayState.laneGap) / look.speed + 0.15;
    await pumpFrames(tester, state, frames: (waitSec * 60).ceil(), label: 'leader-advance');

    final follower = chat('同轨后车');
    messages.add(follower);
    await pumpFrames(tester, state, frames: 20, label: 'follower-enter');
    expect(state.rectOf(leader), isNotNull);
    expect(state.rectOf(follower), isNotNull);

    final leaderBeforePin = state.rectOf(leader)!;
    final followerBeforePin = state.rectOf(follower)!;
    expect(followerBeforePin.left, greaterThan(leaderBeforePin.right));

    // Long-press pin the leader; the same-lane trailing follower must pause too.
    expect(state.pinAt(leaderBeforePin.center), same(leader));
    final queued = chat('长按期间新到达');
    messages.add(queued);
    await pumpFrames(tester, state, frames: 120, label: 'pinned-2s');

    expect(state.rectOf(leader), leaderBeforePin);
    expect(state.rectOf(follower), followerBeforePin, reason: 'trailing follower must pause synchronously');
    expect(state.rectOf(queued), isNull, reason: 'pinned lane stays blocked to newcomers');

    // Release pin: both resume cleanly with preserved gap and zero overlap.
    state.unpin();
    await pumpFrames(tester, state, frames: 120, label: 'unpinned-resume');
    expect(state.rectOf(leader) == null || state.rectOf(leader)!.left < leaderBeforePin.left, isTrue);
  });

  testWidgets('PR #346: fills empty lanes top-down first, then reuses topmost safe occupied lane without rear-ending', (
    tester,
  ) async {
    final messages = StreamController<LiveMessage>.broadcast();
    final retractions = StreamController<LiveRetraction>.broadcast();
    addTearDown(() async {
      await messages.close();
      await retractions.close();
    });

    const look = DanmakuLook(speed: 120);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 500,
            height: look.lane * 3, // Exactly 3 lanes (0, 1, 2).
            child: DanmakuOverlay(
              messages: messages.stream,
              retractions: retractions.stream,
              look: look,
              refreshRate: 60,
            ),
          ),
        ),
      ),
    );
    final state = tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay));

    // Place lane 0 (medium), lane 1 (long), lane 2 (very short so its tail clears earliest).
    final lane0 = chat('轨道零中等文本');
    final lane1 = chat('轨道一非常非常长的一段测试文本');
    final lane2 = chat('短');
    messages
      ..add(lane0)
      ..add(lane1)
      ..add(lane2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final r0 = state.rectOf(lane0)!;
    final r1 = state.rectOf(lane1)!;
    final r2 = state.rectOf(lane2)!;
    expect(r0.top, lessThan(r1.top));
    expect(r1.top, lessThan(r2.top));

    // Advance until BOTH lane 0 and lane 2 are safe (tail <= width - laneGap), while lane 2
    // is further left than lane 0. Top-down policy (PR #346) must reuse lane 0 before lane 2.
    final clearSec = (r0.width + DanmakuOverlayState.laneGap) / look.speed + 0.1;
    await pumpFrames(tester, state, frames: (clearSec * 60).ceil(), label: 'clear-lane0-and-lane2');
    expect(state.rectOf(lane0), isNotNull);
    expect(state.rectOf(lane2), isNotNull);
    expect(state.rectOf(lane2)!.right, lessThan(state.rectOf(lane0)!.right));

    // Raise speed at the same time to also exercise anti-rear-end speed clamping.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 500,
            height: look.lane * 3,
            child: DanmakuOverlay(
              messages: messages.stream,
              retractions: retractions.stream,
              look: const DanmakuLook(speed: 260),
              refreshRate: 60,
            ),
          ),
        ),
      ),
    );
    final next = chat('优先回填顶轨');
    messages.add(next);
    await tester.pump();
    final nextRect = state.rectOf(next);
    expect(nextRect, isNotNull);
    expect(nextRect!.top, closeTo(r0.top, 0.5), reason: 'PR #346 must reuse topmost safe lane 0 before lane 2');

    // Run until all items cross the screen; faster newcomer must never rear-end lane0.
    await pumpFrames(tester, state, frames: 240, label: 'speed-clamp-flight');
  });
}
