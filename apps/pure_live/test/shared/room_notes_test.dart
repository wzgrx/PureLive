import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/room_menu.dart';
import 'package:pure_live/shared/rooms/room_notes.dart';

import '../support.dart';

final room = LiveRoom(platform: 'bilibili', roomId: '6', nick: '主播');

void main() {
  setUpAll(loadStrings);
  testWidgets('a card menu edits a note without following, and clearing stays cancelable', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showRoomMenu(context, store: services.store, room: room),
                child: const Text('菜单'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room-menu-more-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room-menu-note')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-note-text')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('room-note-text')), '关注原因\n比赛复盘');
    await tester.tap(find.byKey(const ValueKey('room-note-save')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect((await tester.runAsync(() => services.store.roomTools.noteOf(room)))!.text, '关注原因\n比赛复盘');
    expect(await tester.runAsync(() => services.store.follows.contains(room)), isFalse);
    await tester.tap(find.text('菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room-menu-more-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room-menu-note')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('app-input-clear')));
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(const ValueKey('room-note-text'))).controller!.text, isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect((await tester.runAsync(() => services.store.roomTools.noteOf(room)))!.text, '关注原因\n比赛复盘');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });

  testWidgets('the details summary updates on an independent write and persists an explicit empty save', (
    tester,
  ) async {
    final services = (await tester.runAsync(testServices))!;
    await tester.runAsync(() => services.store.roomTools.setNote(room, 'Old'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RoomNoteSummary(store: services.store, room: room),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect(find.text('Old'), findsOneWidget);
    await tester.runAsync(() => services.store.roomTools.setNote(room, 'Fresh'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect(find.text('Fresh'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('room-note-edit')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byKey(const ValueKey('room-note-text')));
    expect(
      field.controller!.selection.isCollapsed,
      isTrue,
      reason: 'typing should append rather than overwrite the whole note',
    );
    expect(field.controller!.selection.extentOffset, 'Fresh'.length);
    await tester.tap(find.byKey(const ValueKey('app-input-clear')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('room-note-save')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => services.store.roomTools.noteOf(room)), isNull);
    expect(find.text('还没有备注'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
}
