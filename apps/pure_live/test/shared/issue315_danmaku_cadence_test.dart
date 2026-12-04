import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';

void main() {
  testWidgets('issue315: visible inactive 144Hz view does not halve an available 60Hz ticker at cap60', (tester) async {
    final messages = StreamController<LiveMessage>.broadcast(sync: true);
    final retractions = StreamController<LiveRetraction>.broadcast(sync: true);
    addTearDown(() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox.shrink());
      await messages.close();
      await retractions.close();
    });
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 600,
            height: 150,
            child: RepaintBoundary(
              child: DanmakuOverlay(
                messages: messages.stream,
                retractions: retractions.stream,
                look: const DanmakuLook(speed: 120),
                fps: 60,
                refreshRate: 144,
              ),
            ),
          ),
        ),
      ),
    );
    const message = LiveMessage(
      type: LiveMessageType.chat,
      userName: 'Fixture',
      message: 'Local cadence fixture',
      color: LiveMessageColor.white,
    );
    messages.add(message);
    await tester.pump();
    await tester.pump(const Duration(microseconds: 16667));
    final state = tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay));
    expect(state.flyingCount, 1);
    final before = state.paintCount;
    final left = state.rectOf(message)!.left;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
    expect(
      state.rectOf(message)!.left,
      closeTo(left - 120, 0.1),
      reason: 'Motion clock must still follow elapsed time',
    );
    expect(
      state.paintCount - before,
      inInclusiveRange(59, 61),
      reason: 'Available ticker is already at the user cap: do not compound its lower cadence with the physical display divisor',
    );
  });
}
