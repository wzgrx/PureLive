import 'dart:async';

import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/room_automation_manager.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_room_automation.dart';

import '../qa_capture.dart';
import '../support.dart';

void main() {
  setUpAll(loadStrings);
  for (final (size, scale, tv) in [
    (const Size(393, 852), 1.5, false),
    (const Size(740, 360), 1.5, false),
    (const Size(1280, 800), 2.0, false),
    (const Size(960, 540), 2.0, true),
  ]) {
    testWidgets('actual automation manager is usable at $size scale $scale tv=$tv', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      });
      await tester.runAsync(() async {
        final room = LiveRoom(platform: SiteIds.bilibili, roomId: '123', nick: '赛事直播间');
        await services.store.roomSchedules.put(RoomOpenSchedule.daily(id: 'daily', room: room, minute: 480));
        await services.store.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'live', target: room));
      });
      final look = const LiveTheme().dark;
      await prepareQaFonts(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: look,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: TvTheme(palette: TvPalette.of(look.colorScheme), child: child!),
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => unawaited(
                    tv
                        ? showTvRoomAutomation(context, services.store, live: true)
                        : showRoomAutomationManager(context, live: true),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      if (!tv) {
        expect(find.byKey(const ValueKey('automation-add')).hitTestable(), findsOneWidget);
        await tester.ensureVisible(find.byKey(const ValueKey('automation-filter')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('automation-filter')).hitTestable(), findsOneWidget);
        await tester.enterText(find.byKey(const ValueKey('automation-filter')), '赛事');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('automation-rule-live')), findsOneWidget);
      }
      if (tv) {
        expect(find.byKey(const ValueKey('tv-room-automation-dialog')), findsOneWidget);
        final target = find.byKey(const ValueKey('tv-automation-rule-live'));
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        expect(target.hitTestable(), findsOneWidget);
        tester.widget<Focus>(find.descendant(of: target, matching: find.byType(Focus)).first).focusNode!.requestFocus();
        await tester.pumpAndSettle();
        final viewport = tester.getRect(find.ancestor(of: target, matching: find.byType(ListView)).first);
        final row = tester.getRect(target);
        expect(row.top, greaterThanOrEqualTo(viewport.top - 0.5));
        expect(row.bottom, lessThanOrEqualTo(viewport.bottom + 0.5));
        await captureQaFrame(tester, 'automation-tv-focused-rule');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pumpAndSettle();
        expect((await tester.runAsync(services.store.roomLiveOpen.all))!.single.enabled, isFalse);
      }
      await captureQaFrame(tester, 'automation-${tv ? 'tv' : 'app'}-${size.width.toInt()}-${(scale * 100).round()}');
      expect(tester.takeException(), isNull);
    });
  }
}
