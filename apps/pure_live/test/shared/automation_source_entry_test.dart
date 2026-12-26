import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/room_automation_manager.dart';
import 'package:pure_live/shared/rooms/room_grid.dart';
import 'package:pure_live/shared/rooms/saved_queue_add.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_room_grid.dart';

import '../support.dart';

void main() {
  setUpAll(loadStrings);
  for (final tv in [false, true]) {
    testWidgets('browsing card presets retain the current list snapshot tv=$tv', (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      });
      final rooms = [
        LiveRoom(platform: SiteIds.bilibili, roomId: '123', nick: 'First'),
        LiveRoom(platform: SiteIds.huya, roomId: '456', nick: 'Second'),
      ];
      final theme = const LiveTheme().dark;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: theme,
            home: TvTheme(
              palette: TvPalette.of(theme.colorScheme),
              child: Scaffold(
                body: tv
                    ? TvRoomGrid(rooms: rooms)
                    : RoomGridCard(key: const ValueKey('source-card'), room: rooms.first, sourceRooms: rooms),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.byKey(ValueKey(tv ? 'tv-room-bilibili:123' : 'source-card')));
      await tester.pumpAndSettle();
      rooms.removeLast();
      if (!tv) {
        await tester.tap(find.byKey(const ValueKey('room-menu-more-toggle')));
        await tester.pumpAndSettle();
      }
      final action = find.byKey(ValueKey(tv ? 'tv-room-card-live-open' : 'room-menu-automation'));
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      if (tv) {
        await tester.tap(find.byKey(const ValueKey('tv-automation-add')));
        await tester.pumpAndSettle();
        final picker = tester.widget<SavedQueueAddDialog>(find.byType(SavedQueueAddDialog));
        expect(picker.sourceRooms.map((r) => r.roomId), ['123', '456']);
      } else {
        final manager = tester.widget<RoomAutomationManager>(find.byType(RoomAutomationManager));
        expect(manager.sourceRooms.map((r) => r.roomId), ['123', '456']);
        await tester.tap(find.byKey(const ValueKey('automation-add')));
        await tester.pumpAndSettle();
        expect(tester.widget<SavedQueueAddDialog>(find.byType(SavedQueueAddDialog)).sourceRooms, hasLength(2));
      }
      expect(tester.takeException(), isNull);
    });
  }
}
