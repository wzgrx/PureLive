import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/widgets/cell_view.dart';

import '../live_play/live_play_support.dart';
import 'multiview_support.dart';

final class _OverflowPaint extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Rect.fromLTWH(-40, -40, size.width + 80, size.height + 80),
    Paint()..color = const Color(0xffff0000),
  );
  @override
  bool shouldRepaint(_OverflowPaint oldDelegate) => false;
}

void main() {
  testWidgets('issue270 flying paint stays inside its own cell', (tester) async {
    final store = (await tester.runAsync(memoryStore))!;
    final controller = MultiviewController(
      siteOf: (_) => RoomsSite(),
      newSession: () => fakeSession(FakeEngine()),
      danmakuFor: (_) => FakeDanmaku(),
      danmakuSupports: (_) => true,
      store: store,
      maxCells: 4,
    );
    await tester.runAsync(() async {
      await controller.start();
      await controller.assign(0, pickRoom('1'));
    });
    const boundaryKey = ValueKey('paint-boundary');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: boundaryKey,
              child: ColoredBox(
                color: Colors.white,
                child: SizedBox(
                  width: 240,
                  height: 160,
                  child: Center(
                    child: SizedBox(
                      width: 120,
                      height: 80,
                      child: MultiviewCellView(
                        cell: controller.cells.first,
                        position: 1,
                        audible: false,
                        pickTarget: false,
                        onTap: () {},
                        onLongPress: null,
                        onRetry: () {},
                        showCornerMarks: false,
                        danmaku: CustomPaint(painter: _OverflowPaint()),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(boundaryKey));
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final bytes = (await image.toByteData())!;
        List<int> pixel(int x, int y) => List.generate(4, (i) => bytes.getUint8((y * image.width + x) * 4 + i));
        expect(pixel(80, 60), [255, 0, 0, 255], reason: 'the synthetic flying layer painted');
        expect(pixel(40, 60), [255, 255, 255, 255], reason: 'paint left of the cell must stay untouched');
      } finally {
        image.dispose();
      }
    });
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await tester.runAsync(() async {
      await controller.retirement;
      await store.close();
    });
  });
}
