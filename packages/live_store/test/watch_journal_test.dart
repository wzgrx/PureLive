import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support.dart';

final _at = DateTime(2026, 12, 3, 12);
LiveRoom _room(String id) =>
    LiveRoom(platform: 'bilibili', roomId: id, nick: 'PrivateNameMarker', data: 'media-data-marker');

void main() {
  test('URL identities and URL-like labels never enter the local journal plaintext', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    await store.settings.set(Settings.watchJournalEnabled, true);
    final room = LiveRoom(
      platform: SiteIds.iptv,
      roomId: 'https://fixture.invalid/live?token=source-private-marker',
      nick: 'https://fixture.invalid/live?token=name-private-marker',
    );
    await store.watchJournal.record(room: room, at: _at, kind: WatchJournalKind.started, session: 'opaque-session');
    final raw = await store.database.rows('SELECT room_key,label FROM watch_journal');
    expect(raw.single.read<String>('room_key'), WatchJournalStore.keyOf(room));
    expect(raw.single.read<String>('room_key'), matches(RegExp(r'^[a-f0-9]{64}$')));
    expect(raw.single.read<String>('label'), isEmpty);
    expect(await store.watchJournal.list(roomKey: WatchJournalStore.keyOf(room)), hasLength(1));
    expect(await store.watchJournal.latest(WatchJournalStore.keyOf(room)), hasLength(1));
  });

  test('relative URLs and bare host paths are omitted while ordinary names remain', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    await store.settings.set(Settings.watchJournalEnabled, true);
    final labels = [
      '//fixture.invalid/live?sig=private-marker&expires=123',
      'fixture.invalid/live?sig=private-marker',
      'watch fixture.invalid/path#private-marker',
      '192.0.2.10:8080/live?sig=private-marker',
      '[2001:db8::10]:8080/live?sig=private-marker',
      '地址 //fixture.invalid/live?sig=private-marker',
      '192.0.2.10?sig=private-marker',
      '本机主播',
    ];
    for (var i = 0; i < labels.length; i++) {
      await store.watchJournal.record(
        room: LiveRoom(platform: SiteIds.iptv, roomId: 'local-$i', nick: labels[i]),
        at: _at.add(Duration(seconds: i)),
        kind: WatchJournalKind.started,
        session: 'opaque',
      );
    }
    final rows = await store.database.rows('SELECT label FROM watch_journal ORDER BY id');
    expect(rows.map((r) => r.read<String>('label')), ['', '', '', '', '', '', '', '本机主播']);
  });

  test('journal opt-in and categories are independent of authentication and recent rooms', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    final room = _room('943152');
    await store.watchJournal.record(room: room, at: _at, kind: WatchJournalKind.started, session: 'private-session');
    expect(await store.watchJournal.list(), isEmpty);
    await store.settings.set(Settings.watchJournalEnabled, true);
    await store.settings.set(Settings.watchJournalStarts, false);
    await store.watchJournal.record(room: room, at: _at, kind: WatchJournalKind.started, session: 'private-session');
    await store.watchJournal.record(
      room: room,
      at: _at,
      kind: WatchJournalKind.stopped,
      session: 'private-session',
      reason: WatchStopReason.closed,
    );
    expect((await store.watchJournal.list()).single.kind, WatchJournalKind.stopped);
    expect(await store.history.all(), isEmpty);
    expect(store.secrets.cookieSites, isEmpty);
  });

  test('ranges are inclusive/exclusive and room filters preserve separate observations', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    await store.settings.set(Settings.watchJournalEnabled, true);
    final (start, end) = WatchJournalPeriod.today.range(_at);
    for (final at in [
      start!.subtract(const Duration(seconds: 1)),
      start,
      end!.subtract(const Duration(seconds: 1)),
      end,
    ]) {
      await store.watchJournal.record(room: _room('943152'), at: at, kind: WatchJournalKind.started, session: 'one');
    }
    await store.watchJournal.record(room: _room('943153'), at: _at, kind: WatchJournalKind.started, session: 'two');
    final own = await store.watchJournal.list(
      roomKey: WatchJournalStore.keyOf(_room('943152')),
      since: start,
      before: end,
    );
    expect(own.map((r) => r.at), [end.subtract(const Duration(seconds: 1)), start]);
    expect(await store.watchJournal.list(since: start, before: end), hasLength(3));
    expect(WatchJournalPeriod.week.range(DateTime(2026, 12, 6)).$1, DateTime(2026, 11, 30));
    expect(WatchJournalPeriod.month.range(_at), (DateTime(2026, 12), DateTime(2027)));
    expect(WatchJournalPeriod.quarter.range(_at), (DateTime(2026, 10), DateTime(2027)));
  });

  test('queued writes recheck opt-out and a queued clear cannot resurrect earlier events', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    await store.settings.set(Settings.watchJournalEnabled, true);
    final writes = [
      for (var i = 0; i < 20; i++)
        store.watchJournal.record(room: _room('943152'), at: _at, kind: WatchJournalKind.started, session: 's$i'),
    ];
    final clear = store.watchJournal.clear();
    await Future.wait([...writes, clear]);
    expect(await store.watchJournal.list(), isEmpty);
    await store.settings.set(Settings.watchJournalEnabled, false);
    await store.watchJournal.record(
      room: _room('943152'),
      at: _at,
      kind: WatchJournalKind.started,
      session: 'disabled',
    );
    expect(await store.watchJournal.list(), isEmpty);
  });

  test('export is a strict allowlist with per-export aliases, no room metadata or session ids', () {
    final entry = WatchJournalEntry(
      id: 1,
      at: _at,
      kind: WatchJournalKind.started,
      roomKey: 'bilibili:943152',
      platform: 'bilibili',
      label: 'PrivateNameMarker',
      session: 'private-session',
    );
    final exported = WatchJournalStore.sanitizedExport([entry, entry]);
    expect(exported.first.keys.toSet(), {'at', 'platform', 'room', 'kind', 'reason'});
    expect(exported.map((r) => r['room']), [1, 1]);
    final text = jsonEncode(exported);
    for (final omitted in ['943152', 'PrivateNameMarker', 'private-session', 'media-data-marker', 'roomKey', 'label']) {
      expect(text, isNot(contains(omitted)));
    }
  });

  test('journal and device opt-in never sync, and a restore cannot enable collection', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    await store.settings.set(Settings.watchJournalEnabled, true);
    await store.watchJournal.record(
      room: _room('943152'),
      at: _at,
      kind: WatchJournalKind.started,
      session: 'private-session',
    );
    final backup = await BackupService(store).exportAll();
    final text = jsonEncode(backup);
    expect(text, isNot(contains('localWatchJournal')));
    expect(text, isNot(contains('private-session')));
    final other = await memoryStore(now: () => _at);
    addTearDown(other.close);
    await BackupService(other).restoreAll({
      ...backup,
      'history': {...(backup['history']! as Map), 'localWatchJournalEnabled': true},
    });
    expect(other.watchJournal.enabled, isFalse);
    expect(await other.watchJournal.list(), isEmpty);
    await store.settings.resetAll();
    expect(store.watchJournal.enabled, isFalse);
  });

  test('schema3 upgrade preserves existing data and creates only the new journal', () async {
    final dir = await Directory.systemTemp.createTemp('purelive-journal-migration-');
    addTearDown(() => dir.delete(recursive: true));
    var store = await LiveStore.open(dir, cipher: const FakeCipher());
    await store.follows.add(_room('943152'));
    await store.history.record(_room('943152'), now: _at);
    await store.close();
    final path = p.join(dir.path, LiveStore.fileName);
    sqlite3.open(path)
      ..execute('DROP TABLE watch_journal')
      ..execute('PRAGMA user_version = 3')
      ..close();
    final retained = await File(path).copy(p.join(dir.path, 'retained-schema3.db'));
    final before = await retained.readAsBytes();
    store = await LiveStore.open(dir, cipher: const FakeCipher());
    addTearDown(store.close);
    expect(store.database.schemaVersion, 4);
    expect((await store.follows.all()).single.roomId, '943152');
    expect((await store.history.all()).single.lastWatchedAt, _at.millisecondsSinceEpoch);
    expect(await store.watchJournal.list(), isEmpty);
    expect(store.watchJournal.enabled, isFalse);
    expect(await retained.readAsBytes(), before);
  });

  test('time and capacity retention are bounded independently of history limits', () async {
    var now = _at;
    final store = await memoryStore(now: () => now);
    addTearDown(store.close);
    await store.settings.set(Settings.watchJournalEnabled, true);
    await store.database.run(
      'WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<10005) '
      'INSERT INTO watch_journal(at,kind,room_key,platform,label,session,reason) '
      "SELECT ?, 'started', 'bilibili:943152', 'bilibili', 'Fixture', 's'||i, '' FROM n",
      [_at.millisecondsSinceEpoch],
    );
    await store.watchJournal.record(room: _room('943152'), at: _at, kind: WatchJournalKind.started, session: 'newest');
    expect(await store.watchJournal.list(count: 20000), hasLength(10000));
    now = _at.add(const Duration(days: 367));
    await store.watchJournal.record(room: _room('943152'), at: now, kind: WatchJournalKind.started, session: 'future');
    expect((await store.watchJournal.list()).single.session, 'future');
  });
  test('idle opt-out data expires from pure readers and export before an explicit physical prune', () async {
    var now = _at;
    final store = await memoryStore(now: () => now);
    addTearDown(store.close);
    await store.settings.set(Settings.watchJournalEnabled, true);
    final room = _room('943152');
    await store.watchJournal.record(room: room, at: now, kind: WatchJournalKind.started, session: 'retained');
    await store.settings.set(Settings.watchJournalEnabled, false);
    now = now.add(const Duration(days: 367));
    expect(await store.watchJournal.list(), isEmpty);
    expect(await store.watchJournal.latest(WatchJournalStore.keyOf(room)), isEmpty);
    expect(WatchJournalStore.sanitizedExport(await store.watchJournal.list(count: 10000)), isEmpty);
    // Reader methods are intentionally not maintenance writes.
    expect(await store.database.rows('SELECT id FROM watch_journal'), hasLength(1));
    await store.watchJournal.prune();
    expect(await store.database.rows('SELECT id FROM watch_journal'), isEmpty);
  });

  test('one anomalous future observation cannot set the retention clock and erase current history', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    await store.settings.set(Settings.watchJournalEnabled, true);
    final room = _room('943152');
    await store.watchJournal.record(room: room, at: _at, kind: WatchJournalKind.started, session: 'current');
    await store.watchJournal.record(
      room: room,
      at: _at.add(const Duration(days: 5000)),
      kind: WatchJournalKind.started,
      session: 'anomalous',
    );
    expect((await store.watchJournal.list()).map((entry) => entry.session), contains('current'));
  });

  test('no-op prune emits nothing and a real expiry deletion notifies its read-only watcher once', () async {
    var now = _at;
    final store = await memoryStore(now: () => now);
    addTearDown(store.close);
    await store.settings.set(Settings.watchJournalEnabled, true);
    await store.watchJournal.record(
      room: _room('943152'),
      at: now,
      kind: WatchJournalKind.started,
      session: 'retained',
    );
    final first = Completer<void>();
    final expired = Completer<void>();
    var emissions = 0;
    final subscription = store.watchJournal.watch().listen((rows) {
      emissions++;
      if (!first.isCompleted) first.complete();
      if (rows.isEmpty && !expired.isCompleted) expired.complete();
    });
    addTearDown(subscription.cancel);
    await first.future.timeout(const Duration(seconds: 1));
    await store.watchJournal.prune();
    await store.watchJournal.prune();
    await pumpEventQueue();
    expect(emissions, 1);
    now = now.add(const Duration(days: 367));
    await store.watchJournal.prune();
    await expired.future.timeout(const Duration(seconds: 1));
    await store.watchJournal.prune();
    await pumpEventQueue();
    expect(emissions, 2);
  });
}
