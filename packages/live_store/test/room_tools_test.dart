import 'dart:io';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support.dart';

LiveRoom _room(String id, {String platform = 'bilibili'}) => LiveRoom(platform: platform, roomId: id, nick: 'Name $id');
final _now = DateTime.utc(2026, 12);

void main() {
  test('notes are independent of follows, refreshes and history and never serialize session data', () async {
    final store = await memoryStore(now: () => _now);
    addTearDown(store.close);
    final room = LiveRoom(
      platform: 'bilibili',
      roomId: '6',
      nick: 'Name',
      data: 'fixture-play-session',
      danmakuData: 'fixture-chat-session',
    );
    expect(await store.roomTools.setNote(room, 'Remember this performance\n备注'), isTrue);
    expect(await store.follows.contains(room), isFalse);
    await store.follows.add(room);
    await store.follows.update([LiveRoom(platform: 'bilibili', roomId: '6', nick: 'Changed', title: 'Fresh')]);
    await store.follows.remove(room);
    await store.history.record(room);
    await store.history.clear(await store.history.all());
    final note = (await store.roomTools.noteOf(room))!;
    expect(note.text, 'Remember this performance\n备注');
    expect(note.toJson().toString(), isNot(contains('fixture-play-session')));
    expect(note.toJson().toString(), isNot(contains('fixture-chat-session')));
    expect(await store.roomTools.setNote(room, 'x' * (RoomToolsStore.maxNoteLength + 1)), isFalse);
    expect((await store.roomTools.noteOf(room))!.text, note.text);
    expect(await store.roomTools.setNote(room, '  '), isTrue);
    expect(await store.roomTools.noteOf(room), isNull);
  });

  test('associated groups are symmetric, merge by identities and detach without removing other user data', () async {
    final store = await memoryStore(now: () => _now);
    addTearDown(store.close);
    final a = _room('a');
    final b = _room('b', platform: 'huya');
    final c = _room('c', platform: 'douyu');
    final d = _room('d', platform: 'soop');
    expect(await store.roomTools.associate(a, b), isTrue);
    expect(await store.roomTools.associate(c, d), isTrue);
    expect(await store.roomTools.associate(a, c), isTrue);
    expect(
      (await store.roomTools.relatedTo(b)).map((r) => r.identityKey),
      unorderedEquals([a.identityKey, c.identityKey, d.identityKey]),
    );
    expect(await store.roomTools.associate(a, b), isFalse);
    expect(await store.roomTools.associate(a, a), isFalse);
    await store.follows.add(b);
    await store.roomTools.setNote(b, 'Keep me');
    expect(await store.roomTools.dissociate(a, b), isTrue);
    expect(await store.roomTools.relatedTo(b), isEmpty);
    expect(await store.roomTools.relatedTo(a), hasLength(2));
    expect(await store.follows.contains(b), isTrue);
    expect((await store.roomTools.noteOf(b))!.text, 'Keep me');
    expect(await store.roomTools.associate(a, _room('https://cdn.example.test/private')), isFalse);
  });

  test('association merge rolls back earlier members when the final union exceeds its limit', () async {
    final store = await memoryStore(now: () => _now);
    addTearDown(store.close);
    final rooms = List.generate(31, (i) => _room('r$i'));
    await store.roomTools.replaceAssociations([RoomAssociationGroup(id: 'original', rooms: rooms)]);
    final incoming = RoomAssociationGroup(id: 'imported', rooms: [rooms.first, _room('extra1'), _room('extra2')]);
    await expectLater(store.roomTools.mergeAssociations([incoming]), throwsA(isA<FormatException>()));
    expect(await store.roomTools.relatedTo(rooms.first), hasLength(30));
    expect(await store.roomTools.relatedTo(_room('extra1')), isEmpty);
    expect((await store.roomTools.associations()).single.id, 'original');
  });

  test('marked senders match platform and stable id, preserving blocks and opaque case', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    await store.blockLists.add(BlockKind.user, 'Blocked');
    expect(
      await store.roomTools.setUserMark(
        const MarkedChatUser(platform: 'twitch', userId: 'User', name: 'Same nickname'),
      ),
      isTrue,
    );
    expect(
      await store.roomTools.setUserMark(
        const MarkedChatUser(platform: 'twitch', userId: 'user', style: UserMarkStyle.warm),
      ),
      isTrue,
    );
    await store.roomTools.setUserMark(const MarkedChatUser(platform: 'youtube', userId: 'User', name: 'Same nickname'));
    await store.roomTools.setUserMark(const MarkedChatUser(platform: 'youtube', userId: 'user', name: 'Same nickname'));
    expect(await store.roomTools.markedUsers(), hasLength(3));
    expect(await store.roomTools.setUserMark(const MarkedChatUser(platform: 'bilibili', userId: '0')), isFalse);
    expect(await store.roomTools.setUserMark(const MarkedChatUser(platform: 'unknown', userId: '123')), isFalse);
    await store.roomTools.removeUserMark('twitch', 'USER');
    expect(await store.roomTools.markedUsers(), hasLength(2));
    expect(await store.blockLists.list(BlockKind.user), ['Blocked']);
  });

  test('malformed replacements and backups never clear existing local text or groups', () async {
    final store = await memoryStore(now: () => _now);
    addTearDown(store.close);
    await store.roomTools.setNote(_room('6'), 'Local');
    final old = (await store.roomTools.notes()).single;
    expect(
      () => store.roomTools.replaceNotes([RoomNote(room: old.room, text: '', updatedAt: _now)]),
      throwsFormatException,
    );
    expect((await store.roomTools.notes()).single.text, 'Local');
    expect(RoomToolsStore.notesInBackup({'backupVersion': 4}), isNull);
    expect(
      () => RoomToolsStore.notesInBackup({
        RoomToolsStore.notesSection: {'version': 2, 'items': <Object?>[]},
      }),
      throwsFormatException,
    );
  });

  test('bulk tags preserve other assignments, ignore ghosts and roll back atomically', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final rooms = [_room('1'), _room('2'), _room('3')];
    for (final room in rooms) {
      await store.follows.add(room);
    }
    final a = (await store.tags.add('A'))!;
    final b = (await store.tags.add('B'))!;
    await store.tags.setTagsOf(rooms[0], [a.id]);
    await store.tags.setTagsOf(rooms[2], [a.id]);
    expect(await store.tags.changeTagsFor([rooms[0], rooms[1], rooms[1], _room('ghost')], [b.id, 'missing']), 2);
    expect(await store.tags.tagsOf(rooms[0]), [a.id, b.id]);
    expect(await store.tags.tagsOf(rooms[2]), [a.id]);
    expect(await store.tags.tagsOf(_room('ghost')), isEmpty);
    await expectLater(
      store.database.transaction(() async {
        await store.tags.changeTagsFor(rooms, [a.id], remove: true);
        throw StateError('rollback');
      }),
      throwsStateError,
    );
    expect(await store.tags.tagsOf(rooms[0]), [a.id, b.id]);
    expect(await store.tags.changeTagsFor(rooms.take(2), [b.id], remove: true), 2);
    expect(await store.tags.tagsOf(rooms[0]), [a.id]);
    expect(await store.tags.tagsOf(rooms[1]), isEmpty);
  });

  test('additive backup round-trip and failed restore preserve annotations atomically', () async {
    final source = await memoryStore(now: () => _now);
    final target = await memoryStore(now: () => _now);
    addTearDown(source.close);
    addTearDown(target.close);
    final a = _room('a');
    final b = _room('b', platform: 'huya');
    await source.roomTools.setNote(a, 'Remote');
    await source.roomTools.associate(a, b);
    await source.roomTools.setUserMark(
      const MarkedChatUser(platform: 'bilibili', userId: '123', name: 'Marked', style: UserMarkStyle.cool),
    );
    final data = await BackupService(source).exportAll();
    final backup = BackupService(target);
    await backup.restoreAll(data);
    expect((await target.roomTools.notes()).single.text, 'Remote');
    expect((await target.roomTools.relatedTo(b)).single.identityKey, a.identityKey);
    expect((await target.roomTools.markedUsers()).single.style, UserMarkStyle.cool);
    await target.roomTools.setNote(a, 'Local');
    await expectLater(backup.restoreAll(data, after: () async => throw StateError('late failure')), throwsStateError);
    expect((await target.roomTools.notes()).single.text, 'Local');
    var cleared = false;
    await expectLater(
      backup.restoreAll({
        ...data,
        RoomToolsStore.notesSection: {'version': 2, 'items': <Object?>[]},
      }, clear: () async => cleared = true),
      throwsFormatException,
    );
    expect(cleared, isFalse, reason: 'new sections validate before any clear callback');
    expect((await target.roomTools.notes()).single.text, 'Local');
    await backup.restoreAll({
      'backupVersion': 3,
      'favorite': {'favoriteRooms': <Object?>[]},
    });
    expect(
      (await target.roomTools.notes()).single.text,
      'Local',
      reason: 'an older backup cannot erase annotations it never carried',
    );
  });

  test('schema 2 upgrades on a real file without modifying the retained original or previous data', () async {
    final directory = await Directory.systemTemp.createTemp('purelive-room-tools-');
    addTearDown(() => directory.delete(recursive: true));
    final path = p.join(directory.path, LiveStore.fileName);
    var store = await LiveStore.open(directory, cipher: const FakeCipher());
    await store.follows.add(_room('6'));
    final tag = (await store.tags.add('Saved'))!;
    await store.tags.setTagsOf(_room('6'), [tag.id]);
    await store.secrets.writeAll({'fixture': 'fixture-encrypted-value'});
    await store.localEvents.add(
      LocalEvent(at: _now, kind: LocalEventKind.chat, platform: 'bilibili', roomId: '6', text: 'Keep'),
    );
    await store.close();
    sqlite3.open(path)
      ..execute('DROP TABLE room_notes')
      ..execute('DROP TABLE room_associations')
      ..execute('DROP TABLE marked_chat_users')
      ..execute('DROP TABLE watch_journal')
      ..execute('PRAGMA user_version = 2')
      ..close();
    final original = await File(path).copy(p.join(directory.path, 'retained-v2.db'));
    final originalBytes = await original.readAsBytes();
    store = await LiveStore.open(directory, cipher: const FakeCipher());
    expect(store.database.schemaVersion, 4);
    expect((await store.follows.all()).single.roomId, '6');
    expect(await store.tags.tagsOf(_room('6')), [tag.id]);
    expect(store.secrets.read('fixture'), 'fixture-encrypted-value');
    expect((await store.localEvents.all()).single.text, 'Keep');
    expect(await store.roomTools.notes(), isEmpty);
    await store.roomTools.setNote(_room('6'), 'New');
    await store.close();
    store = await LiveStore.open(directory, cipher: const FakeCipher());
    expect((await store.roomTools.noteOf(_room('6')))!.text, 'New');
    expect(await original.readAsBytes(), originalBytes);
    await store.close();
  });
}
