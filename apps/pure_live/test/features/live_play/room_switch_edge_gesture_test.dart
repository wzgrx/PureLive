import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/player/room_switch_edge_gesture.dart';

void main() {
  for (final action in ['edge', 'middle', 'short', 'vertical', 'rightward', 'cancel', 'disabled']) {
    testWidgets('right edge switch: $action', (tester) async {
      var opens = 0;
      var vertical = 0;
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: GestureDetector(
                onVerticalDragStart: (_) => vertical++,
                child: RoomSwitchEdgeGesture(
                  enabled: action != 'disabled',
                  onOpen: () => opens++,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps++,
                    child: const ColoredBox(color: Colors.black),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final start = Offset(action == 'middle' ? 200 : 380, 120);
      final delta = switch (action) {
        'short' => const Offset(-25, 0),
        'vertical' => const Offset(0, 100),
        'rightward' => const Offset(100, 0),
        _ => const Offset(-100, 0),
      };
      final gesture = await tester.startGesture(start);
      await gesture.moveBy(delta);
      if (action == 'cancel') {
        await gesture.cancel();
      } else {
        await gesture.up();
      }
      await tester.pumpAndSettle();
      expect(opens, action == 'edge' ? 1 : 0);
      if (action == 'vertical') expect(vertical, greaterThan(0));
      await tester.tapAt(const Offset(150, 150));
      await tester.pump();
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
