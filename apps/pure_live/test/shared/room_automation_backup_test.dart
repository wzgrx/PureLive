import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/backup/backup_data.dart';
import 'package:pure_live/shared/backup/sync_parts.dart';

import '../support.dart';

void main() {
  test('automation preview and selected restore leave follows and active local tasks alone', () async {
    final source = await testServices();
    final target = await testServices();
    addTearDown(source.close);
    addTearDown(target.close);
    final one = LiveRoom(platform: SiteIds.bilibili, roomId: '1', nick: 'One');
    final two = LiveRoom(platform: SiteIds.douyu, roomId: '2', nick: 'Two');
    await source.store.savedRoomQueue.addMany([one, two]);
    await source.store.roomSchedules.put(RoomOpenSchedule.daily(id: 'remote', room: one, minute: 480));
    await target.store.savedRoomQueue.add(two);
    await target.store.follows.add(two);
    await target.store.roomSchedules.put(RoomOpenSchedule.daily(id: 'local', room: two, minute: 600));
    final data = await BackupService(source.store).exportAll(includeSettings: false);
    final preview = await previewRestore(target.store, data, BackupScope.all);
    expect(preview.parts.any((p) => p.kind == RestorePartKind.savedQueue && p.incoming == 2), isTrue);
    expect(preview.parts.any((p) => p.kind == RestorePartKind.roomSchedules && p.incoming == 1), isTrue);
    final picked = {SyncPart.savedQueue, SyncPart.roomSchedules};
    expect(syncPartsIn(pickSyncParts(data, picked)).toSet(), picked);
    await restoreBackup(BackupService(target.store), target.store, data, BackupScope.all, parts: picked);
    expect((await target.store.savedRoomQueue.all()).map((r) => r.roomId), ['2', '1']);
    final tasks = await target.store.roomSchedules.all();
    expect(tasks.singleWhere((s) => s.id == 'local').enabled, isTrue);
    expect(tasks.singleWhere((s) => s.id == 'remote').enabled, isFalse);
    expect((await target.store.follows.all()).single.roomId, '2');
    await restoreBackup(
      BackupService(target.store),
      target.store,
      data,
      BackupScope.all,
      parts: {SyncPart.roomSchedules},
      mode: RestoreMode.replace,
    );
    expect((await target.store.roomSchedules.all()).single.id, 'remote');
    expect((await target.store.roomSchedules.all()).single.enabled, isFalse);
    expect((await target.store.savedRoomQueue.all()).map((r) => r.roomId), ['2', '1']);
  });
}
