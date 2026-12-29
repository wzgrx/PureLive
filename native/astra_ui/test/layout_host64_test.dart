import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/layout64.dart';
import 'package:purelive_astra_ui/layout_host_64.dart';

void main() {
  testWidgets('client toolbar keeps callbacks and saved cross-zone moves', (tester) async {
    final store = MemoryZonePersistenceStore64();
    int taps = 0;
    Finder key(String id) => find.byKey(ValueKey('wb-$id'));
    Widget view() => MaterialApp(
      home: Scaffold(
        body: LayoutStoreScope64(store: store, child: ListView(children: [
          LayoutDock64(
            surface: 'history.fixture',
            zones: const {'filters': '筛选', 'tools': '操作'},
            parts: [
              Part64('site', '平台', 'filters', TextButton(
                onPressed: () => taps++, child: const Text('全部平台'))),
              Part64('order', '排序', 'tools', TextButton(
                onPressed: () => taps++, child: const Text('排序'))),
            ],
            builder: (lane) => Column(mainAxisSize: MainAxisSize.min, children: [
              lane('filters'), const SizedBox(height: 8), lane('tools'),
            ]),
          ),
        ])),
      ),
    );
    Finder inLane(String id) => find.descendant(
        of: key('lane-$id'), matching: find.text('全部平台'));
    await tester.pumpWidget(view());
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部平台'));
    expect(taps, 1);
    final gesture = await tester.startGesture(tester.getCenter(find.text('全部平台')));
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump();
    expect(key('done'), findsOneWidget);
    final target = tester.getRect(key('lane-tools'));
    await gesture.moveTo(target.centerRight - const Offset(14,0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(inLane('tools'), findsOneWidget);
    await tester.tap(key('undo'));
    await tester.pumpAndSettle();
    expect(inLane('filters'), findsOneWidget);
    await tester.tap(key('redo'));
    await tester.pumpAndSettle();
    await tester.tap(key('edit'));
    await tester.pumpAndSettle();
    expect(store.read('history.fixture'), isNotEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(view());
    await tester.pumpAndSettle();
    expect(inLane('tools'), findsOneWidget);
    await tester.tap(find.text('全部平台'));
    expect(taps, 2);
  });
}
