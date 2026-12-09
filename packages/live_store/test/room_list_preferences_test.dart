import 'dart:io';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

import 'support.dart';

LiveRoom _room(String id, {String nick = '', String platform = 'bilibili'}) =>
    LiveRoom(platform: platform, roomId: id, nick: nick);

void main() {
  test('legacy defaults neither create tags nor enable recording or automatic switching', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final before = await store.database.rows('SELECT * FROM meta');
    final prefs = await store.roomListPreferences.read();
    expect(prefs.orderFor(RoomListSurface.favorites), RoomListOrder.legacy);
    expect(prefs.orderFor(RoomListSurface.search), RoomListOrder.legacy);
    expect(prefs.hideEmptyFavoritePlatforms, isFalse);
    expect(prefs.primary.isEmpty, isTrue);
    expect(prefs.secondary.isEmpty, isTrue);
    expect(prefs.specialTagId, isNull);
    expect(await store.tags.all(), isEmpty);
    expect((await store.database.rows('SELECT * FROM meta')).length, before.length);
    expect(store.settings.get(Settings.watchJournalEnabled), isFalse);
    expect(store.settings.get(Settings.autoSwitchLiveFollows), isFalse);
  });

  test(
    'issue333 hiding and search order survive SQLite reopen and portable backup without changing defaults',
    () async {
      final folder = await Directory.systemTemp.createTemp('purelive-list-preferences-');
      addTearDown(() => folder.delete(recursive: true));
      var store = await LiveStore.open(folder, cipher: const FakeCipher());
      try {
        await store.follows.add(_room('kept'));
        final configuration = store.settings.get(Settings.hotAreasList);
        await store.roomListPreferences.setHideEmptyFavoritePlatforms(true);
        await store.roomListPreferences.setOrder(RoomListSurface.search, RoomListOrder.nameAscending);
        await store.close();
        store = await LiveStore.open(folder, cipher: const FakeCipher());
        final preferences = await store.roomListPreferences.read();
        expect(preferences.hideEmptyFavoritePlatforms, isTrue);
        expect(preferences.orderFor(RoomListSurface.search), RoomListOrder.nameAscending);
        expect(preferences.orderFor(RoomListSurface.favorites), RoomListOrder.legacy);
        expect(store.settings.get(Settings.hotAreasList), configuration);
        expect((await store.follows.all()).single.roomId, 'kept');
        final restored = await memoryStore();
        try {
          await BackupService(restored).restoreAll(await BackupService(store).exportAll());
          expect((await restored.roomListPreferences.read()).hideEmptyFavoritePlatforms, isTrue);
          expect(
            (await restored.roomListPreferences.read()).orderFor(RoomListSurface.search),
            RoomListOrder.nameAscending,
          );
        } finally {
          await restored.close();
        }
        await store.roomListPreferences.setHideEmptyFavoritePlatforms(false);
        expect((await store.roomListPreferences.read()).hideEmptyFavoritePlatforms, isFalse);
        expect((await store.roomListPreferences.read()).orderFor(RoomListSurface.search), RoomListOrder.nameAscending);
      } finally {
        await store.close();
      }
    },
  );

  test('issue333 legacy metadata defaults to visible tabs and strict malformed hiding is rejected', () {
    final legacy = RoomListPreferencesSnapshot.fromJson({
      'orders': {'favorites': 'legacy'},
    }, strict: true);
    expect(legacy.hideEmptyFavoritePlatforms, isFalse);
    expect(legacy.orderFor(RoomListSurface.search), RoomListOrder.legacy);
    for (final invalid in [null, 0, 'true', <Object>[]]) {
      expect(
        () => RoomListPreferencesSnapshot.fromJson({'hideEmptyFavoritePlatforms': invalid}, strict: true),
        throwsFormatException,
      );
    }
  });

  test('only actual new follows acquire dates; refresh, subset order and old import do not invent them', () async {
    var now = DateTime(2026, 12, 4, 10);
    final store = await memoryStore(now: () => now);
    addTearDown(store.close);
    final a = _room('a');
    final old = _room('old');
    await store.follows.replaceAll([old]);
    expect(await store.roomListPreferences.followedAt(), isEmpty);
    await store.follows.add(a);
    final first = now.millisecondsSinceEpoch;
    now = now.add(const Duration(hours: 1));
    await store.follows.update([a.copyWith(nick: 'refreshed')]);
    await store.follows.reorderSubset([a.identityKey, old.identityKey]);
    expect(await store.roomListPreferences.followedAt(), {a.identityKey: first});
    final b = _room('b');
    await store.follows.mutate((rooms) => [...rooms, b]);
    expect((await store.roomListPreferences.followedAt())[b.identityKey], now.millisecondsSinceEpoch);
    await store.follows.remove(a);
    now = now.add(const Duration(hours: 1));
    await store.follows.add(a);
    expect((await store.roomListPreferences.followedAt())[a.identityKey], now.millisecondsSinceEpoch);
  });

  test('stable sorting leaves unknown names/dates/durations last in either direction', () {
    final z = _room('z', nick: 'Zed');
    final a = _room('a', nick: 'Amy');
    final tied = _room('tied', nick: 'amy');
    final unknown = _room('unknown');
    final rooms = [unknown, z, a, tied];
    expect(sortRoomList(rooms, RoomListOrder.legacy), rooms);
    expect(sortRoomList(rooms, RoomListOrder.nameAscending), [a, tied, z, unknown]);
    expect(sortRoomList(rooms, RoomListOrder.nameDescending), [z, a, tied, unknown]);
    expect(sortRoomList(rooms, RoomListOrder.followedAt, followedAt: {a.identityKey: 10, z.identityKey: 20}), [
      z,
      a,
      unknown,
      tied,
    ]);
    expect(sortRoomList(rooms, RoomListOrder.watchedTime, watched: {a.identityKey: Duration.zero}), [
      a,
      unknown,
      z,
      tied,
    ]);
  });

  test('closed local observation spans union per room; open/disabled data stays unknown', () async {
    final at = DateTime(2026, 12, 4, 10);
    final store = await memoryStore(now: () => at.add(const Duration(hours: 1)));
    addTearDown(store.close);
    final room = _room('a');
    final open = _room('open');
    expect(await store.watchJournal.closedObservationDurations([room]), isEmpty);
    await store.settings.set(Settings.watchJournalEnabled, true);
    Future<void> record(String token, int second, WatchJournalKind kind, [LiveRoom? target]) =>
        store.watchJournal.record(
          room: target ?? room,
          at: at.add(Duration(seconds: second)),
          kind: kind,
          session: token,
        );
    await record('one', 0, WatchJournalKind.started);
    await record('one', 10, WatchJournalKind.stopped);
    await record('overlap', 5, WatchJournalKind.started);
    await record('overlap', 15, WatchJournalKind.stopped);
    await record('later', 20, WatchJournalKind.started);
    await record('later', 25, WatchJournalKind.stopped);
    await record('open', 30, WatchJournalKind.started, open);
    await store.settings.set(Settings.watchJournalEnabled, false);
    expect(await store.watchJournal.closedObservationDurations([room, open]), {
      room.identityKey: const Duration(seconds: 20),
    });
    expect(store.settings.get(Settings.watchJournalEnabled), isFalse);
  });

  test('selected-slot reorder preserves unselected and newly added members, and rejects missing selections', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final rooms = [
      for (final id in ['a', 'b', 'c', 'new']) _room(id),
    ];
    for (final room in rooms) {
      await store.follows.add(room);
    }
    await store.roomListPreferences.saveManualOrder([rooms[2].identityKey, rooms[0].identityKey]);
    expect((await store.follows.all()).map((r) => r.roomId), ['c', 'b', 'a', 'new']);
    expect((await store.roomListPreferences.read()).orderFor(RoomListSurface.favorites), RoomListOrder.manual);
    await store.follows.remove(rooms[0]);
    await expectLater(
      store.follows.reorderSubset([rooms[0].identityKey, rooms[2].identityKey]),
      throwsA(isA<StateError>()),
    );
    expect((await store.follows.all()).map((r) => r.roomId), ['c', 'b', 'new']);
  });

  test('special-follow role survives rename but never rebinds a deleted tag by name', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final tag = await store.roomListPreferences.createSpecialTag('Special');
    await store.tags.update(tag.id, name: 'Renamed');
    expect((await store.roomListPreferences.read()).specialTagId, tag.id);
    await store.tags.delete(tag.id);
    final replacement = (await store.tags.add('Renamed'))!;
    expect(replacement.id, isNot(tag.id));
    expect((await store.roomListPreferences.read()).specialTagId, tag.id);
    final a = _room('a');
    final b = _room('b');
    final ranked = rankRoomCandidates(
      [a, b],
      const RoomSwitchPreference(specialFirst: true),
      specialTagId: tag.id,
      knownTags: {replacement.id},
      assignments: {
        b.identityKey: [replacement.id],
      },
    );
    expect(ranked, [a, b]);
  });

  test('history tagging requires explicit follow consent and stale history does not resurrect a target', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final room = _room('history');
    await store.history.record(room, now: DateTime(2026, 12, 4));
    final shown = (await store.history.all()).single;
    final tag = (await store.tags.add('Group'))!;
    await expectLater(
      store.roomListPreferences.tagSelection([shown], [tag.id], history: true),
      throwsA(isA<StateError>()),
    );
    expect(await store.follows.all(), isEmpty);
    expect(await store.tags.tagsOf(room), isEmpty);
    expect(await store.roomListPreferences.tagSelection([shown], [tag.id], history: true, followMissing: true), 1);
    expect(await store.follows.contains(room), isTrue);
    expect(await store.tags.tagsOf(room), [tag.id]);
    await store.follows.remove(room);
    expect(await store.roomListPreferences.tagSelection([shown], [tag.id], history: true, remove: true), 1);
    expect(await store.follows.all(), isEmpty, reason: 'removing a historical tag never follows a room');
    expect(await store.tags.tagsOf(room), isEmpty);
    await store.history.record(room, now: DateTime(2026, 12, 5));
    await expectLater(
      store.roomListPreferences.tagSelection([shown], [tag.id], history: true, followMissing: true),
      throwsA(isA<StateError>()),
    );
    expect(await store.follows.all(), isEmpty);
  });

  test('independent preference levels persist and a stale two-level editor cannot overwrite a new sort', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    await store.roomListPreferences.saveSwitchPreferences(
      expectedRevision: 0,
      primary: const RoomSwitchPreference(keywords: ['sport']),
      secondary: const RoomSwitchPreference(keywords: ['music']),
    );
    final draft = await store.roomListPreferences.read();
    await store.roomListPreferences.setOrder(RoomListSurface.history, RoomListOrder.nameDescending);
    await expectLater(
      store.roomListPreferences.saveSwitchPreferences(
        expectedRevision: draft.revision,
        primary: const RoomSwitchPreference(),
        secondary: const RoomSwitchPreference(),
      ),
      throwsA(isA<StateError>()),
    );
    final saved = await store.roomListPreferences.read();
    expect(saved.primary.keywords, ['sport']);
    expect(saved.secondary.keywords, ['music']);
    expect(saved.orderFor(RoomListSurface.history), RoomListOrder.nameDescending);
  });

  test('portable metadata roundtrip keeps real dates; invalid enum fails before clear', () async {
    final at = DateTime(2026, 12, 4);
    final store = await memoryStore(now: () => at);
    final restored = await memoryStore();
    addTearDown(store.close);
    addTearDown(restored.close);
    final room = _room('a');
    await store.follows.add(room);
    await store.roomListPreferences.setOrder(RoomListSurface.favorites, RoomListOrder.followedAt);
    final backup = await BackupService(store).exportAll();
    await BackupService(restored).restoreAll(backup);
    expect(await restored.roomListPreferences.followedAt(), {room.identityKey: at.millisecondsSinceEpoch});
    expect((await restored.roomListPreferences.read()).orderFor(RoomListSurface.favorites), RoomListOrder.followedAt);
    var clearCalled = false;
    final bad = {
      ...backup,
      RoomListPreferencesStore.backupSection: {
        'version': 1,
        'followAddedAt': <String, int>{},
        'preferences': {
          'orders': {'history': 'invented'},
        },
      },
    };
    await expectLater(
      BackupService(restored).restoreAll(
        bad,
        clear: () async {
          clearCalled = true;
        },
      ),
      throwsFormatException,
    );
    expect(clearCalled, isFalse);
    expect(await restored.follows.contains(room), isTrue);
    expect(restored.settings.get(Settings.autoSwitchLiveFollows), isFalse);
    expect(restored.settings.get(Settings.watchJournalEnabled), isFalse);
  });
}
