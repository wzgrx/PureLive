import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_automation_manager.dart';

import '../support.dart';

class _Site extends LiveSite {
  @override
  String get id => SiteIds.bilibili;
  @override
  String get name => 'Fixture';
}

void main() {
  setUpAll(loadStrings);
  testWidgets('a tag batch starts on its members and commits schedules only after one time confirmation', (
    tester,
  ) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    await tester.runAsync(() async {
      final tag = (await services.store.tags.add('Events'))!;
      for (var i = 1; i <= 3; i++) {
        final room = LiveRoom(platform: SiteIds.bilibili, roomId: '$i', nick: 'Room $i');
        await services.store.follows.add(room);
        if (i < 3) await services.store.tags.setTagsOf(room, [tag.id]);
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: _Site.new})),
        ],
        child: MaterialApp(
          theme: const LiveTheme().light,
          home: const Scaffold(body: RoomAutomationManager()),
        ),
      ),
    );
    Future<void> settle() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
    }

    await settle();
    await tester.tap(find.text(i18n('room_automation_tag')).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Events').hitTestable());
    await settle();
    expect(find.byKey(const ValueKey('schedule-tag-pick-bilibili:1')), findsOneWidget);
    expect(find.byKey(const ValueKey('schedule-tag-pick-bilibili:2')), findsOneWidget);
    expect(find.byKey(const ValueKey('schedule-tag-pick-bilibili:3')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('schedule-tag-select-all')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('schedule-tag-confirm-many')));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(services.store.roomSchedules.all), isEmpty);
    await tester.tap(find.text(i18n('room_schedule_daily')).hitTestable());
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('automation-time-input')), '0900');
    await tester.tap(find.text(i18n('confirm')).hitTestable());
    await settle();
    final tasks = (await tester.runAsync(services.store.roomSchedules.all))!;
    expect(tasks.map((t) => t.room.roomId).toSet(), {'1', '2'});
    expect(tasks.every((t) => t.dailyMinute == 540), isTrue);
    expect(await tester.runAsync(services.store.follows.all), hasLength(3));
    expect(tester.takeException(), isNull);
  });
}
