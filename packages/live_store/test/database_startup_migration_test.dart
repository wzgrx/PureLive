import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
// Drift 2.35.4 uses this typed wrapper across its locked native-isolate endpoints.
// Limit the wire-protocol experimental allowance to this import; do not match error text alone.
// ignore: experimental_member_use
import 'package:drift/remote.dart' show DriftRemoteException;
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:test/test.dart';

import 'support.dart';

// Frozen raw schema from the published schema3 implementation (0e5e4e53d).
// Deliberately independent of current database.dart and its repair code.
const _base = [
  'CREATE TABLE follows (identity TEXT NOT NULL PRIMARY KEY, position INTEGER NOT NULL, room TEXT NOT NULL)',
  'CREATE TABLE history (identity TEXT NOT NULL PRIMARY KEY, seq INTEGER NOT NULL, room TEXT NOT NULL)',
  'CREATE TABLE follow_areas (identity TEXT NOT NULL PRIMARY KEY, position INTEGER NOT NULL, area TEXT NOT NULL)',
  'CREATE TABLE tags (id TEXT NOT NULL PRIMARY KEY, position INTEGER NOT NULL, name TEXT NOT NULL, description TEXT NOT NULL)',
  'CREATE TABLE room_tags (room TEXT NOT NULL, tag_id TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (room, tag_id))',
  'CREATE TABLE block_rules (kind TEXT NOT NULL, folded TEXT NOT NULL, value TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (kind, folded))',
  'CREATE TABLE settings (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL)',
  'CREATE TABLE secrets (ref TEXT NOT NULL PRIMARY KEY, sealed BLOB NOT NULL)',
  'CREATE TABLE webdav_profiles (name TEXT NOT NULL PRIMARY KEY, position INTEGER NOT NULL, address TEXT NOT NULL, username TEXT NOT NULL)',
  'CREATE TABLE meta (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL)',
  'CREATE TABLE legacy_values (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL)',
];
const String _localTable =
    'CREATE TABLE local_events (id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER NOT NULL, kind TEXT NOT NULL, '
    "platform TEXT NOT NULL DEFAULT '', room_id TEXT NOT NULL DEFAULT '', room_name TEXT NOT NULL DEFAULT '', "
    "text TEXT NOT NULL DEFAULT '', gift_id TEXT NOT NULL DEFAULT '', count INTEGER NOT NULL DEFAULT 0, "
    'coins INTEGER NOT NULL DEFAULT 0, style TEXT)';
const List<String> _local = [_localTable, 'CREATE INDEX local_events_room ON local_events (platform, room_id, at)'];
const _tools = [
  'CREATE TABLE room_notes (identity TEXT NOT NULL PRIMARY KEY, room TEXT NOT NULL, note TEXT NOT NULL, updated INTEGER NOT NULL)',
  'CREATE TABLE room_associations (identity TEXT NOT NULL PRIMARY KEY, group_id TEXT NOT NULL, position INTEGER NOT NULL, room TEXT NOT NULL)',
  'CREATE INDEX room_associations_group ON room_associations (group_id, position)',
  'CREATE TABLE marked_chat_users (platform TEXT NOT NULL, user_id TEXT NOT NULL, name TEXT NOT NULL, style TEXT NOT NULL, PRIMARY KEY (platform, user_id))',
];
final _at = DateTime.utc(2026, 12, 4, 3);
final _room = LiveRoom(platform: 'bilibili', roomId: '327', nick: 'Generated fixture');
final _other = LiveRoom(platform: 'huya', roomId: '328', nick: 'Other fixture');
String _roomJson(LiveRoom room) =>
    jsonEncode({'platform': room.platform, 'roomId': room.roomId, 'nick': room.nick, 'title': ''});

// The old custom callback is intentionally a noop on 3->2, as in v5.7.3.
// Drift, not the test, subsequently writes the schemaVersion back to SQLite.
final class _Released extends GeneratedDatabase {
  new(File file, this.version) : super(NativeDatabase(file));
  final int version;
  @override
  int get schemaVersion => version;
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      for (final statement in [..._base, if (version >= 2) ..._local, if (version >= 3) ..._tools]) {
        await customStatement(statement);
      }
    },
    onUpgrade: (_, from, to) async {
      if (from < 2) {
        for (final statement in _local) {
          await customStatement(statement);
        }
      }
      if (version >= 3 && from < 3) {
        for (final statement in _tools) {
          await customStatement(statement);
        }
      }
    },
  );
}

Future<Directory> _fixture() async {
  final dir = await Directory.systemTemp.createTemp('purelive-issue327-');
  addTearDown(() => dir.delete(recursive: true));
  final old = _Released(File(p.join(dir.path, LiveStore.fileName)), 3);
  await old.customSelect('SELECT 1').get();
  await old.customStatement('INSERT INTO follows VALUES (?,0,?)', [_room.identityKey, _roomJson(_room)]);
  await old.customStatement('INSERT INTO history VALUES (?,1,?)', [_room.identityKey, _roomJson(_room)]);
  await old.customStatement('INSERT INTO room_notes VALUES (?,?,?,?)', [
    _room.identityKey,
    _roomJson(_room),
    'Keep generated note',
    _at.millisecondsSinceEpoch,
  ]);
  for (var i = 0; i < 2; i++) {
    final room = i == 0 ? _room : _other;
    await old.customStatement('INSERT INTO room_associations VALUES (?,?,?,?)', [
      room.identityKey,
      'generated-group',
      i,
      _roomJson(room),
    ]);
  }
  await old.customStatement('INSERT INTO marked_chat_users VALUES (?,?,?,?)', [
    'bilibili',
    '42',
    'Generated mark',
    'accent',
  ]);
  await old.close();
  return dir;
}

void _edit(Directory dir, void Function(sql.Database) edit) {
  final db = sql.sqlite3.open(p.join(dir.path, LiveStore.fileName));
  try {
    edit(db);
  } finally {
    db.close();
  }
}

Future<void> _preserved(Directory dir) async {
  final store = await LiveStore.open(dir, cipher: const FakeCipher(), now: () => _at);
  try {
    expect(store.database.schemaVersion, 4);
    expect((await store.roomTools.noteOf(_room))!.text, 'Keep generated note');
    expect((await store.roomTools.relatedTo(_room)).single.identityKey, _other.identityKey);
    expect((await store.roomTools.markedUsers()).single.name, 'Generated mark');
    expect((await store.follows.all()).single.identityKey, _room.identityKey);
    expect((await store.history.all()).single.identityKey, _room.identityKey);
    expect((await store.database.rows('PRAGMA user_version')).single.read<int>('user_version'), 4);
  } finally {
    await store.close();
  }
}

Future<void> _open(Directory dir) async {
  final db = StoreDatabase.file(File(p.join(dir.path, LiveStore.fileName)), shared: true);
  try {
    await db.rows('SELECT 1');
  } finally {
    await db.close();
  }
}

Map<String, Object?> _state(Directory dir) {
  final db = sql.sqlite3.open(p.join(dir.path, LiveStore.fileName));
  try {
    return {
      'version': db.userVersion,
      'schema': [
        for (final row in db.select(
          "SELECT name,type,sql FROM sqlite_schema WHERE name NOT LIKE 'sqlite_%' ORDER BY name",
        ))
          Map<String, Object?>.from(row),
      ],
      'notes': [for (final row in db.select('SELECT * FROM room_notes')) Map<String, Object?>.from(row)],
    };
  } finally {
    db.close();
  }
}

Matcher _schemaRejection(String message) => predicate<Object>((error) {
  var cause = error;
  for (var i = 0; i < 4 && cause is DriftRemoteException; i++) {
    cause = cause.remoteCause;
  }
  return cause is StateError && cause.message.contains(message);
}, 'typed schema rejection: $message');

void main() {
  test('released schema3 -> old noop schema2 -> current retains all annotation and room rows', () async {
    final dir = await _fixture();
    final old = _Released(File(p.join(dir.path, LiveStore.fileName)), 2);
    await old.customSelect('SELECT 1').get();
    await old.close();
    expect(_state(dir)['version'], 2, reason: 'The actual historical noop callback lets Drift lower only the stamp');
    final retained = await File(p.join(dir.path, LiveStore.fileName)).copy(p.join(dir.path, 'retained-generated.db'));
    final original = await retained.readAsBytes();
    await _open(dir);
    await _preserved(dir);
    await _preserved(dir);
    expect(await retained.readAsBytes(), original);
  });
  test('ordinary schema3 upgrade remains supported without replaying its existing tables', () async {
    final dir = await _fixture();
    await _open(dir);
    await _preserved(dir);
  });
  test('matching partial version0 objects are adopted and missing objects are filled', () async {
    final dir = await _fixture();
    _edit(dir, (db) {
      db
        ..execute('DROP INDEX room_associations_group')
        ..userVersion = 0;
    });
    await _open(dir);
    await _preserved(dir);
    _edit(
      dir,
      (db) => expect(db.select("SELECT name FROM sqlite_schema WHERE name='room_associations_group'"), hasLength(1)),
    );
  });
  test('partial schema2 upgrade retains its existing note while filling missing annotation tables', () async {
    final dir = await _fixture();
    _edit(dir, (db) {
      db
        ..execute('DROP TABLE room_associations')
        ..execute('DROP TABLE marked_chat_users')
        ..userVersion = 2;
    });
    await _open(dir);
    final store = await LiveStore.open(dir, cipher: const FakeCipher(), now: () => _at);
    try {
      expect((await store.roomTools.noteOf(_room))!.text, 'Keep generated note');
      expect(await store.roomTools.associations(), isEmpty);
      expect(await store.roomTools.markedUsers(), isEmpty);
    } finally {
      await store.close();
    }
  });
  test('incompatible columns are rejected before filling any missing object or changing version', () async {
    final dir = await _fixture();
    _edit(dir, (db) {
      db
        ..execute('ALTER TABLE room_notes RENAME TO retained_notes')
        ..execute(
          'CREATE TABLE room_notes (identity TEXT NOT NULL PRIMARY KEY,room TEXT NOT NULL,note TEXT NOT NULL,updated TEXT NOT NULL)',
        )
        ..execute('INSERT INTO room_notes SELECT identity,room,note,CAST(updated AS TEXT) FROM retained_notes')
        ..execute('DROP TABLE room_associations')
        ..userVersion = 2;
    });
    final before = _state(dir);
    await expectLater(_open(dir), throwsA(_schemaRejection('room_notes')));
    expect(_state(dir), before);
  });
  test('an index name with incompatible columns is rejected without replacing user objects', () async {
    final dir = await _fixture();
    _edit(dir, (db) {
      db
        ..execute('DROP INDEX room_associations_group')
        ..execute('CREATE INDEX room_associations_group ON room_associations(identity)')
        ..userVersion = 2;
    });
    final before = _state(dir);
    await expectLater(_open(dir), throwsA(_schemaRejection('room_associations_group')));
    expect(_state(dir), before);
  });
  test('a newer schema is rejected instead of lowering its stamp', () async {
    final dir = await _fixture();
    _edit(dir, (db) => db.userVersion = 5);
    final before = _state(dir);
    await expectLater(_open(dir), throwsA(_schemaRejection('newer than')));
    expect(_state(dir), before);
  });
  test('two independent background stores migrate the same downgraded file without duplicate DDL', () async {
    final dir = await _fixture();
    _edit(dir, (db) => db.userVersion = 2);
    final databases = [
      for (var i = 0; i < 2; i++) StoreDatabase.file(File(p.join(dir.path, LiveStore.fileName)), shared: true),
    ];
    try {
      await Future.wait([for (final db in databases) db.rows('SELECT note FROM room_notes')]);
    } finally {
      for (final db in databases) {
        await db.close();
      }
    }
    await _preserved(dir);
  });
  for (final suffix in [' WITHOUT ROWID', ' STRICT', '']) {
    test('unexpected table constraints are not accepted: ${suffix.isEmpty ? 'CHECK' : suffix.trim()}', () async {
      final dir = await _fixture();
      _edit(dir, (db) {
        db
          ..execute('ALTER TABLE room_notes RENAME TO retained_notes')
          ..execute(
            'CREATE TABLE room_notes (identity TEXT NOT NULL PRIMARY KEY, room TEXT NOT NULL, note TEXT NOT NULL${suffix.isEmpty ? ' CHECK(length(note)>0)' : ''}, updated INTEGER NOT NULL)$suffix',
          )
          ..execute('INSERT INTO room_notes SELECT * FROM retained_notes')
          ..userVersion = 2;
      });
      final before = _state(dir);
      await expectLater(_open(dir), throwsA(_schemaRejection('room_notes')));
      expect(_state(dir), before);
    });
  }
}
