import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_automation_manager.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_room_automation.dart';

import '../qa_capture.dart';
import '../support.dart';

LiveRoom _room(String id, String nick) => LiveRoom(platform: SiteIds.bilibili, roomId: id, nick: nick);

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder.hitTestable());
  await tester.pumpAndSettle();
}

Future<AppServices> _mount(WidgetTester tester, {bool live = false, bool tv = false, double scale = 1}) async {
  final services = (await tester.runAsync(testServices))!;
  await tester.runAsync(() async {
    final room = _room('1', '赛事共同直播间');
    await services.store.roomSchedules.putMany([
      RoomOpenSchedule.daily(id: 'a', room: room, minute: 480),
      RoomOpenSchedule.daily(id: 'b', room: room, minute: 490, enabled: false),
      RoomOpenSchedule.daily(id: 'c', room: _room('3', '其它直播间'), minute: 500),
    ]);
    await services.store.roomLiveOpen.putMany([
      RoomLiveOpenRule.room(id: 'a', target: room, enabled: false),
      RoomLiveOpenRule.room(id: 'b', target: _room('2', '赛事第二直播间')),
      RoomLiveOpenRule.room(id: 'c', target: _room('3', '其它直播间')),
    ]);
    await services.store.follows.add(_room('4', '新目标直播间'));
  });
  addTearDown(() async {
    await tester.runAsync(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await services.close();
    });
    await tester.pump(const Duration(seconds: 1));
  });
  await prepareQaFonts(tester);
  final theme = const LiveTheme().dark;
  await tester.runAsync(() async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: TvTheme(palette: TvPalette.of(theme.colorScheme), child: child!),
          ),
          home: Scaffold(
            body: tv
                ? Builder(
                    builder: (context) => TextButton(
                      onPressed: () => unawaited(showTvRoomAutomation(context, services.store, live: live)),
                      child: const Text('Open'),
                    ),
                  )
                : RoomAutomationManager(live: live),
          ),
        ),
      ),
    );
    await tester.pump();
  });
  if (tv) {
    await _tap(tester, find.text('Open'));
    await _tap(tester, find.text(i18n('room_automation_batch')));
  }
  await _settle(tester);
  if (!tv) await _tap(tester, find.byKey(const ValueKey('automation-batch')));
  return services;
}

void main() {
  setUpAll(loadStrings);

  testWidgets('filtered selection keeps hidden count; invert, pause and confirmed cancellation affect exact rule IDs', (
    tester,
  ) async {
    final services = await _mount(tester);
    final filter = find.byKey(const ValueKey('automation-filter'));
    await tester.enterText(filter, '赛事');
    await _tap(tester, find.byKey(const ValueKey('automation-select-all')));
    expect(find.text(i18n('room_picker_selected_short', args: {'count': '2'})), findsOneWidget);
    await tester.enterText(filter, '其它');
    await _tap(tester, find.byKey(const ValueKey('automation-select-all')));
    expect(find.text(i18n('room_picker_selected_short', args: {'count': '3'})), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('automation-invert')));
    expect(find.text(i18n('room_picker_selected_short', args: {'count': '2'})), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('automation-batch-pause')));
    await _settle(tester);
    final rows = (await tester.runAsync(services.store.roomSchedules.all))!;
    expect(rows.map((row) => row.enabled), [false, false, true]);
    await tester.enterText(filter, '赛事');
    await _tap(tester, find.byKey(const ValueKey('automation-select-all')));
    await _tap(tester, find.byKey(const ValueKey('automation-batch-remove')));
    expect(find.text(i18n('room_automation_batch_cancel_confirm', args: {'count': '2'})), findsOneWidget);
    await _tap(tester, find.text(i18n('cancel')).last);
    expect(await tester.runAsync(services.store.roomSchedules.all), hasLength(3));
    await _tap(tester, find.byKey(const ValueKey('automation-batch-remove')));
    await _tap(tester, find.text(i18n('delete')).last);
    await _settle(tester);
    expect((await tester.runAsync(services.store.roomSchedules.all))!.single.id, 'c');
    expect(tester.takeException(), isNull);
  });

  testWidgets('batch edit changes a shared time without merging same-room schedules or enabling paused items', (
    tester,
  ) async {
    final services = await _mount(tester);
    await _tap(tester, find.byKey(const ValueKey('automation-select-all')));
    await _tap(tester, find.byKey(const ValueKey('automation-batch-edit')));
    await _tap(tester, find.text(i18n('room_schedule_daily')).last);
    await tester.enterText(find.byKey(const ValueKey('automation-time-input')), '1200');
    await _tap(tester, find.text(i18n('confirm')).last);
    await _settle(tester);
    final rows = (await tester.runAsync(services.store.roomSchedules.all))!;
    expect(rows.map((row) => row.id), ['a', 'b', 'c']);
    expect(rows.map((row) => row.dailyMinute), [720, 720, 720]);
    expect(rows.map((row) => row.enabled), [true, false, true]);
    await _tap(tester, find.byKey(const ValueKey('automation-select-all')));
    await _tap(tester, find.byKey(const ValueKey('automation-live')));
    expect(find.text(i18n('room_picker_selected_short', args: {'count': '0'})), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live target editor starts checked, removes unchecked selected targets, and preserves other presets', (
    tester,
  ) async {
    final services = await _mount(tester, live: true);
    final tag = (await tester.runAsync(() => services.store.tags.add('赛事标签')))!;
    await tester.runAsync(() => services.store.roomLiveOpen.put(RoomLiveOpenRule.tag(id: 'tag-rule', tag: tag.id)));
    await _settle(tester);
    final filter = find.byKey(const ValueKey('automation-filter'));
    await tester.enterText(filter, '赛事');
    await _tap(tester, find.byKey(const ValueKey('automation-select-all')));
    await _tap(tester, find.byKey(const ValueKey('automation-batch-edit')));
    final keep = find.byKey(const ValueKey('automation-target-room:bilibili:1'));
    final remove = find.byKey(const ValueKey('automation-target-room:bilibili:2'));
    expect(tester.widget<CheckboxListTile>(keep).value, isTrue);
    expect(tester.widget<CheckboxListTile>(remove).value, isTrue);
    expect(find.byKey(const ValueKey('automation-target-room:bilibili:3')), findsNothing);
    final tagTarget = find.byKey(ValueKey('automation-target-tag:${tag.id}'));
    expect(tester.widget<CheckboxListTile>(tagTarget).value, isTrue);
    await _tap(tester, tagTarget);
    await _tap(tester, remove);
    await _tap(tester, find.byKey(const ValueKey('automation-target-room:bilibili:4')));
    await _tap(tester, find.byKey(const ValueKey('automation-target-confirm')));
    await _settle(tester);
    final rows = (await tester.runAsync(services.store.roomLiveOpen.all))!;
    expect(rows.map((row) => row.room!.roomId), ['1', '3', '4']);
    expect(rows.map((row) => row.enabled), [false, true, true]);
    expect(rows.first.id, 'a');
    expect(rows[1].id, 'c');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a concurrent rule edit rejects the whole batch time submission without recreating anything', (
    tester,
  ) async {
    final services = await _mount(tester);
    await _tap(tester, find.byKey(const ValueKey('automation-select-all')));
    await _tap(tester, find.byKey(const ValueKey('automation-batch-edit')));
    await _tap(tester, find.text(i18n('room_schedule_daily')).last);
    await tester.runAsync(() => services.store.roomSchedules.remove('b'));
    await tester.enterText(find.byKey(const ValueKey('automation-time-input')), '1200');
    await _tap(tester, find.text(i18n('confirm')).last);
    await _settle(tester);
    final rows = (await tester.runAsync(services.store.roomSchedules.all))!;
    expect(rows.map((row) => row.id), ['a', 'c']);
    expect(rows.map((row) => row.dailyMinute), [480, 500]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TV remote selection and native search reach the same atomic pause action', (tester) async {
    final services = await _mount(tester, tv: true, live: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text(i18n('room_picker_selected_short', args: {'count': '1'})), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('tv-automation-filter')));
    await tester.enterText(find.byKey(const ValueKey('tv-text-input')), '赛事');
    await _tap(tester, find.byKey(const ValueKey('tv-input-confirm')));
    await _tap(tester, find.byKey(const ValueKey('tv-automation-select-all')));
    expect(find.text(i18n('room_picker_selected_short', args: {'count': '2'})), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('tv-automation-batch-pause')));
    await _settle(tester);
    final rows = (await tester.runAsync(services.store.roomLiveOpen.all))!;
    expect(rows.map((row) => row.enabled), [false, false, true]);
    expect(tester.takeException(), isNull);
  });

  for (final (size, scale, tv) in [
    (const Size(393, 852), 1.5, false),
    (const Size(740, 360), 1.5, false),
    (const Size(1280, 800), 2.0, false),
    (const Size(960, 540), 2.0, true),
  ]) {
    testWidgets('bulk controls and target editor remain reachable at $size scale $scale tv=$tv', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _mount(tester, live: true, tv: tv, scale: scale);
      await _tap(tester, find.byKey(ValueKey(tv ? 'tv-automation-select-all' : 'automation-select-all')));
      await captureQaFrame(tester, 'issue324-batch-${tv ? 'tv' : 'app'}-${size.width.toInt()}');
      await _tap(tester, find.byKey(ValueKey(tv ? 'tv-automation-batch-edit' : 'automation-batch-edit')));
      await _settle(tester);
      await captureQaFrame(tester, 'issue324-targets-${tv ? 'tv' : 'app'}-${size.width.toInt()}');
      await _tap(tester, find.byKey(ValueKey(tv ? 'tv-automation-target-confirm' : 'automation-target-confirm')));
      await _settle(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
