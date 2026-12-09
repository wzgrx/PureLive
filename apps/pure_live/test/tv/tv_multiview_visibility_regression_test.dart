import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/tv/home/tv_multiview_canvas.dart';

import '../features/live_play/live_play_support.dart';
import '../support.dart';

Future<void> _canvas(WidgetTester tester, MultiviewController controller, AppServices services, {int? zoomedId}) async {
  final nodes = <int, FocusNode>{};
  final keys = <int, GlobalKey>{};
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    for (final node in nodes.values) {
      node.dispose();
    }
  });
  await tester.runAsync(loadStrings);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appServicesProvider.overrideWithValue(services)],
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 960,
            height: 540,
            child: TvMultiviewCanvas(
              controller: controller,
              cellKeys: keys,
              focusNodes: nodes,
              zoomedId: zoomedId,
              onOpen: (_, _) {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Future<(MultiviewController, AppServices)> _controller(WidgetTester tester) async {
  final services = (await tester.runAsync(testServices))!;
  final controller = MultiviewController(
    store: services.store,
    persistSession: false,
    maxCells: 6,
    siteOf: (_) => throw StateError('Visibility tests never resolve a room'),
    newSession: ({config}) => fakeSession(FakeEngine()),
    danmakuFor: (_) => FakeDanmaku(),
    danmakuSupports: (_) => false,
  );
  addTearDown(() async {
    controller.dispose();
    await tester.runAsync(services.close);
  });
  return (controller, services);
}

void main() {
  testWidgets('issue325 TV initial zoom reports omitted cells even when rail offscreen set is empty', (tester) async {
    tester.view
      ..physicalSize = const Size(960, 540)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (controller, services) = await _controller(tester);
    final shown = controller.cells[1].id;
    await _canvas(tester, controller, services, zoomedId: shown);
    expect(controller.cells.where((c) => c.id != shown).every((c) => c.offscreen), isTrue);
    expect(controller.cells.singleWhere((c) => c.id == shown).offscreen, isFalse);
  });
  testWidgets('issue325 TV rail visibility maps positions to stable IDs after layout regrowth', (tester) async {
    tester.view
      ..physicalSize = const Size(960, 540)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (controller, services) = await _controller(tester);
    await controller.setLayout(MultiviewLayout.single);
    await controller.setLayout(MultiviewLayout.focus);
    controller
      ..addCell()
      ..addCell();
    expect(controller.cells.map((c) => c.id), [0, 4, 5, 6, 7, 8]);
    await _canvas(tester, controller, services);
    expect(controller.cells.take(4).every((c) => !c.offscreen), isTrue);
    expect(controller.cells.skip(4).every((c) => c.offscreen), isTrue);
  });
}
