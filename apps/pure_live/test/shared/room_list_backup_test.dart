import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/backup/backup_data.dart';
import 'package:pure_live/shared/backup/restore_merge.dart';
import 'package:pure_live/shared/backup/sync_parts.dart';

import '../support.dart';

LiveRoom _room(String id) => LiveRoom(platform: SiteIds.bilibili, roomId: id, nick: 'Generated $id');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('list metadata is split between selected settings and follow-date ownership', () {
    final file = <String, Object?>{
      'backupVersion': 4,
      RoomListPreferencesStore.backupSection: {
        'version': 1,
        'preferences': const RoomListPreferencesSnapshot().toJson(),
        'followAddedAt': {'bilibili:a': 1},
      },
    };
    final follows = pickSyncParts(file, {SyncPart.follows});
    expect(follows[RoomListPreferencesStore.backupSection], {
      'version': 1,
      'followAddedAt': {'bilibili:a': 1},
    });
    final settings = pickSyncParts(file, {SyncPart.settings});
    expect(settings[RoomListPreferencesStore.backupSection], {
      'version': 1,
      'preferences': const RoomListPreferencesSnapshot().toJson(),
    });
    expect(syncPartsIn(file), containsAll([SyncPart.settings, SyncPart.follows]));
  });

  test('the normal merge path imports preferences and dates without erasing existing provenance', () async {
    final sourceAt = DateTime(2026, 12, 3);
    final localAt = DateTime(2026, 12, 4);
    final source = await LiveStore.memory(cipher: FakeCipher(), now: () => sourceAt);
    final target = await LiveStore.memory(cipher: FakeCipher(), now: () => localAt);
    addTearDown(source.close);
    addTearDown(target.close);
    await source.follows.add(_room('a'));
    await target.follows.add(_room('b'));
    await source.roomListPreferences.setOrder(RoomListSurface.favorites, RoomListOrder.nameAscending);
    final file = await BackupService(source).exportAll();
    await mergeBackup(BackupService(target), target, file, BackupScope.all);
    expect((await target.follows.all()).map((room) => room.roomId), ['b', 'a']);
    expect((await target.roomListPreferences.read()).orderFor(RoomListSurface.favorites), RoomListOrder.nameAscending);
    expect(await target.roomListPreferences.followedAt(), {
      _room('a').identityKey: sourceAt.millisecondsSinceEpoch,
      _room('b').identityKey: localAt.millisecondsSinceEpoch,
    });
  });

  test('overwrite settings resets new preferences but data-only restore preserves them and dates', () async {
    final at = DateTime(2026, 12, 4);
    final store = await LiveStore.memory(cipher: FakeCipher(), now: () => at);
    addTearDown(store.close);
    await store.follows.add(_room('a'));
    await store.roomListPreferences.setOrder(RoomListSurface.history, RoomListOrder.nameDescending);
    await clearRestoredParts(store, parts: {SyncPart.settings}, json: {'backupVersion': 3, 'settingsIncluded': false});
    expect((await store.roomListPreferences.read()).orderFor(RoomListSurface.history), RoomListOrder.nameDescending);
    await clearRestoredParts(store, parts: {SyncPart.settings}, json: {'backupVersion': 3, 'settingsIncluded': true});
    expect((await store.roomListPreferences.read()).orderFor(RoomListSurface.history), RoomListOrder.legacy);
    expect(await store.roomListPreferences.followedAt(), {_room('a').identityKey: at.millisecondsSinceEpoch});
  });

  test('normal merge refuses malformed list metadata before adding any follow', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    addTearDown(store.close);
    await store.follows.add(_room('b'));
    final bad = <String, Object?>{
      'backupVersion': 4,
      'favorite': {
        'favoriteRooms': [_room('a').toJson()],
      },
      RoomListPreferencesStore.backupSection: {
        'version': 1,
        'followAddedAt': {'bilibili:a': 'invented'},
      },
    };
    await expectLater(mergeBackup(BackupService(store), store, bad, BackupScope.all), throwsFormatException);
    expect((await store.follows.all()).map((room) => room.roomId), ['b']);
  });
}
