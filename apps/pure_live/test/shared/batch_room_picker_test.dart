import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';

import '../support.dart';

class _Site extends LiveSite {
  @override
  String get id => SiteIds.bilibili;
  @override
  String get name => 'Offline fixture';
}

void main() {
  setUpAll(loadStrings);
  test('source lists deduplicate identities after applying their text filter', () {
    final old = LiveRoom(platform: SiteIds.bilibili, roomId: '1', nick: 'Old');
    final changed = LiveRoom(platform: SiteIds.bilibili, roomId: '1', nick: 'Match');
    expect(pickerRooms([old, changed, changed], query: 'Match', supported: (_) => true).single.nick, 'Match');
    expect(pickerRooms([old, old, changed], query: '', supported: (_) => true), hasLength(1));
  });
  testWidgets('batch selection survives source/filter changes, respects capacity and never opens a player', (
    tester,
  ) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    LiveRoom room(String id) => LiveRoom(platform: SiteIds.bilibili, roomId: id, nick: 'Room $id');
    await tester.runAsync(() async {
      await services.store.follows.add(room('1'));
      await services.store.history.record(room('2'));
    });
    var opened = 0;
    List<LiveRoom>? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: _Site.new})),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: RoomPicker(
              keyPrefix: 'batch',
              sourceRooms: [room('3')],
              maxSelected: 2,
              onPicked: (_) => opened++,
              onPickedMany: (rooms) => result = rooms,
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
    }

    await settle();
    await tester.tap(find.byKey(const ValueKey('batch-pick-bilibili:1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('batch-picker-history')));
    await settle();
    await tester.tap(find.byKey(const ValueKey('batch-pick-bilibili:2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('batch-picker-source')));
    await settle();
    await tester.tap(find.byKey(const ValueKey('batch-pick-bilibili:3')));
    await tester.pump();
    expect(find.text('最多选择 2 个房间'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('batch-picker-history')));
    await settle();
    await tester.tap(find.byKey(const ValueKey('batch-invert')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('batch-picker-source')));
    await settle();
    await tester.tap(find.byKey(const ValueKey('batch-invert')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('batch-confirm-many')));
    await tester.pump();
    expect(result!.map((r) => r.roomId), ['1', '3']);
    expect(opened, 0);
    expect(tester.takeException(), isNull);
  });
}
