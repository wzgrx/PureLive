import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/saved_queue_add.dart';

import '../support.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadStrings);
  testWidgets('batch append stays additive if another window edits the queue during selection', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    final one = LiveRoom(platform: SiteIds.bilibili, roomId: '1', nick: 'One');
    final two = LiveRoom(platform: SiteIds.douyu, roomId: '2', nick: 'Two');
    var picks = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          home: Scaffold(
            body: SavedQueueAddDialog(
              sourceRooms: [one, two],
              picker: (context, {sourceRooms = const [], excludedKeys = const {}, maxSelected = 100}) async {
                picks++;
                expect(sourceRooms.map((r) => r.roomId), ['1', '2']);
                expect(excludedKeys, isEmpty);
                expect(maxSelected, 100);
                await services.store.savedRoomQueue.add(one);
                return [one, two];
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('queue-add-pick')));
    await tester.tap(find.byKey(const ValueKey('queue-add-pick')));
    await settle(tester);
    expect(picks, 1);
    expect((await tester.runAsync(services.store.savedRoomQueue.all))!.map((r) => r.roomId), ['1', '2']);
    expect(find.textContaining('已添加 1 个；跳过重复 1'), findsOneWidget);
    expect(await tester.runAsync(services.store.follows.all), isEmpty);
    expect(tester.takeException(), isNull);
  });
  testWidgets('link preview confirms before writing and editing cancels a late resolver', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    final held = Completer<LiveRoom?>();
    final one = LiveRoom(platform: SiteIds.bilibili, roomId: '1', nick: 'One');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          home: Scaffold(
            body: SavedQueueAddDialog(resolve: (text, cancel) async => text.contains('late') ? await held.future : one),
          ),
        ),
      ),
    );
    final input = find.byKey(const ValueKey('queue-link-input'));
    await tester.enterText(input, 'https://live.example/late');
    await tester.tap(find.byKey(const ValueKey('queue-link-parse')));
    await tester.pump();
    await tester.enterText(input, 'changed');
    held.complete(one);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('queue-link-confirm')), findsNothing);
    expect(await tester.runAsync(services.store.savedRoomQueue.all), isEmpty);
    await tester.enterText(input, 'https://live.example/1');
    await tester.tap(find.byKey(const ValueKey('queue-link-parse')));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(services.store.savedRoomQueue.all), isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const ValueKey('queue-link-confirm')));
    await settle(tester);
    expect((await tester.runAsync(services.store.savedRoomQueue.all))!.single.roomId, '1');
    expect(tester.takeException(), isNull);
  });
}
