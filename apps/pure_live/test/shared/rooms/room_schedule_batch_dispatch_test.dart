import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/rooms/foreground_room_open.dart';
import 'package:pure_live/shared/rooms/foreground_room_scheduler.dart';
import 'package:pure_live/shared/rooms/room_schedule_dialog.dart';

import '../../support.dart';

void main() {
  test(
    'a task paused while native retirement waits can retry once after resume; the old claim never navigates',
    () async {
      final services = await testServices();
      final schedules = services.store.roomSchedules;
      final now = DateTime.utc(2026, 12, 4, 8);
      final room = LiveRoom(platform: SiteIds.bilibili, roomId: '324');
      await schedules.put(RoomOpenSchedule.once(id: 'pending', room: room, at: now));
      final entered = Completer<void>();
      final release = Completer<void>();
      var attempts = 0;
      final opened = <String>[];
      final scheduler =
          ForegroundRoomScheduler(
              schedules: schedules.watch(),
              claim: schedules.claimDue,
              releaseClaim: schedules.releaseClaim,
              failClaim: schedules.failClaim,
              completeClaim: schedules.completeClaim,
              canOpen: () => true,
              openRoom: (_) async => fail('must use the claimed route barrier'),
              openClaimed: (task, at) async {
                attempts++;
                if (attempts == 1) {
                  entered.complete();
                  await release.future;
                }
                if (!await schedules.isCurrentClaim(task, at, now)) throw const RoomOpenDeferred();
                opened.add(task.room.roomId);
              },
              now: () => now,
            )
            ..setForeground(value: true)
            ..start();
      try {
        await entered.future.timeout(const Duration(seconds: 4));
        await schedules.setEnabled('pending', false);
        await schedules.setEnabled('pending', true);
        expect(roomScheduleStateKey((await schedules.all()).single, now), 'room_automation_enabled');
        release.complete();
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(opened, ['324']);
        expect(attempts, 2);
        expect(roomScheduleStateKey((await schedules.all()).single, now), 'room_automation_completed');
        await schedules.setEnabled('pending', false);
        await schedules.setEnabled('pending', true);
        await Future<void>.delayed(const Duration(seconds: 1));
        expect(opened, ['324']);
        expect(attempts, 2);
      } finally {
        scheduler.dispose();
        if (!release.isCompleted) release.complete();
        await services.close();
      }
    },
  );
}
