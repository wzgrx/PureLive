import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// Table names, used for change notifications.
abstract final class StoreTables {
  /// Followed rooms.
  static const follows = 'follows';

  /// Watch history.
  static const history = 'history';

  /// Opt-in local watching observations.
  static const watchJournal = 'watch_journal';

  /// Followed areas.
  static const followAreas = 'follow_areas';

  /// Follow groups.
  static const tags = 'tags';

  /// Room to group assignments.
  static const roomTags = 'room_tags';

  /// Danmaku keyword and user blocks.
  static const blockRules = 'block_rules';

  /// Settings values.
  static const settings = 'settings';

  /// Sealed secrets.
  static const secrets = 'secrets';

  /// WebDAV servers (passwords are secrets).
  static const webdav = 'webdav_profiles';

  /// Internal records: migration ledger, current WebDAV server.
  static const meta = 'meta';

  /// 3.x values another module owns (recorder settings and tasks, local
  /// interaction), kept verbatim until that module reads them.
  static const legacyValues = 'legacy_values';

  /// The local interaction's history (D08.1): local danmaku, gifts, coins
  /// added, one row each. Schema 2.
  static const localEvents = 'local_events';

  /// Independent user room notes.
  static const roomNotes = 'room_notes';

  /// Explicit symmetric room associations.
  static const roomAssociations = 'room_associations';

  /// Platform-scoped marked chat senders.
  static const markedChatUsers = 'marked_chat_users';
}

const List<String> _schema = [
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
  ..._localEventsSchema,
  ..._roomToolsSchema,
  ..._watchJournalSchema,
];

/// Schema 2 (D08.1): the local interaction's history. `id` never comes back
/// after a delete (AUTOINCREMENT), so an undone clear puts the rows back
/// under their own ids.
const String _localEventsTable =
    'CREATE TABLE local_events (id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER NOT NULL, kind TEXT NOT NULL, '
    "platform TEXT NOT NULL DEFAULT '', room_id TEXT NOT NULL DEFAULT '', room_name TEXT NOT NULL DEFAULT '', "
    "text TEXT NOT NULL DEFAULT '', gift_id TEXT NOT NULL DEFAULT '', count INTEGER NOT NULL DEFAULT 0, "
    'coins INTEGER NOT NULL DEFAULT 0, style TEXT)';

const List<String> _localEventsSchema = [
  _localEventsTable,
  'CREATE INDEX local_events_room ON local_events (platform, room_id, at)',
];

const List<String> _roomToolsSchema = [
  'CREATE TABLE room_notes (identity TEXT NOT NULL PRIMARY KEY, room TEXT NOT NULL, note TEXT NOT NULL, updated INTEGER NOT NULL)',
  'CREATE TABLE room_associations (identity TEXT NOT NULL PRIMARY KEY, group_id TEXT NOT NULL, position INTEGER NOT NULL, room TEXT NOT NULL)',
  'CREATE INDEX room_associations_group ON room_associations (group_id, position)',
  'CREATE TABLE marked_chat_users (platform TEXT NOT NULL, user_id TEXT NOT NULL, name TEXT NOT NULL, style TEXT NOT NULL, PRIMARY KEY (platform, user_id))',
];

const List<String> _watchJournalSchema = [
  'CREATE TABLE watch_journal (id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER NOT NULL, kind TEXT NOT NULL, room_key TEXT NOT NULL, platform TEXT NOT NULL, label TEXT NOT NULL, session TEXT NOT NULL, reason TEXT NOT NULL)',
  'CREATE INDEX watch_journal_time ON watch_journal(at,id)',
  'CREATE INDEX watch_journal_room_time ON watch_journal(room_key,at,id)',
];

/// The SQLite database behind `LiveStore`, written with drift's raw SQL API
/// (no code generation): a handful of small tables, queries kept next to
/// the store that owns them.
final class StoreDatabase extends GeneratedDatabase {
  /// Opens [executor].
  new(super.executor);

  /// The database file at [file], opened on a background isolate.
  ///
  /// [shared]: other processes open the same file (another desktop window,
  /// docs/A-界面设计/A16-桌面界面/A16.1-桌面窗口 c14), so a write waits up to [busyTimeout] for
  /// theirs instead of failing at once.
  factory file(File file, {bool shared = false}) => StoreDatabase(
    NativeDatabase.createInBackground(
      file,
      setup: shared ? (db) => db.execute('PRAGMA busy_timeout = ${busyTimeout.inMilliseconds}') : null,
    ),
  );

  /// A database in memory, for tests and previews.
  factory memory() => StoreDatabase(NativeDatabase.memory());

  /// How long a write to a database opened `shared` waits for another
  /// process's.
  static const Duration busyTimeout = Duration(seconds: 5);

  /// 1: 4.0.0; 2: local events; 3: room annotations; 4: opt-in watch journal.
  @override
  int get schemaVersion => 4;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) => _migrateSchema(schemaVersion),
    onUpgrade: (_, from, to) => _migrateSchema(to),
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );

  // Only opening callbacks use a raw IMMEDIATE transaction: Drift has not
  // admitted ordinary queries yet. Re-read the stamp after acquiring the
  // cross-connection writer lock; the callback's `from` may already be stale.
  Future<void> _migrateSchema(int target) async {
    final reference = await (_reference ??= _referenceSchema());
    final timeout = (await rows('PRAGMA busy_timeout')).single.data.values.single! as int;
    final temporaryWait = timeout < busyTimeout.inMilliseconds;
    if (temporaryWait) await customStatement('PRAGMA busy_timeout = ${busyTimeout.inMilliseconds}');
    var began = false;
    try {
      await customStatement('BEGIN IMMEDIATE');
      began = true;
      final version = (await rows('PRAGMA user_version')).single.read<int>('user_version');
      if (version < 0 || version > target || target > schemaVersion) {
        throw StateError('Database schema is newer than or incompatible with this application');
      }
      final expected = reference.where((object) => object.version <= target).toList();
      final existing = <String, Map<String, Object?>>{
        for (final row in await rows("SELECT name,type,tbl_name,sql FROM sqlite_schema WHERE name NOT LIKE 'sqlite_%'"))
          row.read<String>('name').toLowerCase(): row.data,
      };
      // Inspect every existing target object before creating even one missing
      // table/index. A matching name alone does not establish compatibility.
      for (final object in expected) {
        final row = existing[object.name];
        if (row == null) {
          if (version != 0 && object.kind == 'table' && object.version <= version) {
            throw StateError('Persisted database is missing required table ${object.name}');
          }
          continue;
        }
        if (row['type'] != object.kind ||
            await _schemaShape((query) async => [for (final r in await rows(query)) r.data], row) != object.shape) {
          throw StateError('Incompatible persisted schema for ${object.name}');
        }
      }
      for (final object in expected) {
        if (!existing.containsKey(object.name)) await customStatement(object.statement);
      }
      // Drift also writes this after its callback. Writing it here closes the
      // DDL/stamp gap for this same-target migration. Drift still repeats its
      // version write outside this callback; this does not serialize arbitrary
      // mixed-version binaries. Matching old downgrade footprints are adopted.
      await customStatement('PRAGMA user_version = $target');
      await customStatement('COMMIT');
      began = false;
    } on Object {
      if (began) await customStatement('ROLLBACK');
      rethrow;
    } finally {
      if (temporaryWait) await customStatement('PRAGMA busy_timeout = $timeout');
    }
  }

  static Future<List<_SchemaObject>>? _reference;

  /// Rows of [sql].
  Future<List<QueryRow>> rows(String sql, [List<Object?> args = const []]) =>
      customSelect(sql, variables: [for (final arg in args) Variable(arg)]).get();

  /// Runs [sql].
  Future<void> run(String sql, [List<Object?> args = const []]) => customStatement(sql, args);

  /// Runs [action] in one transaction and then tells the watchers of
  /// [tables]; nothing is written when [action] throws.
  Future<T> write<T>(Set<String> tables, Future<T> Function() action) async {
    final result = await transaction(action);
    if (tables.isNotEmpty) notifyUpdates({for (final table in tables) TableUpdate(table)});
    return result;
  }

  /// SQLite's `data_version`: it changes when another connection (another
  /// process sharing the file) committed since the last read, never for
  /// this connection's own writes.
  Future<int> dataVersion() async => (await rows('PRAGMA data_version')).single.read<int>('data_version');

  /// Tells the watchers of every table that their rows may have changed
  /// (another process wrote to the file).
  Future<void> notifyAllTables() async {
    final names = [
      for (final row in await rows("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"))
        row.read<String>('name'),
    ];
    if (names.isNotEmpty) notifyUpdates({for (final name in names) TableUpdate(name)});
  }

  /// [load] now and again after every write to [tables].
  Stream<T> watch<T>(Set<String> tables, Future<T> Function() load) => Stream.multi((controller) {
    var closed = false;
    var running = false;
    var again = false;
    Future<void> emit() async {
      if (running) {
        again = true;
        return;
      }
      running = true;
      try {
        do {
          again = false;
          final value = await load();
          if (!closed) controller.add(value);
        } while (again && !closed);
      } on Object catch (error, stack) {
        if (!closed) controller.addError(error, stack);
      } finally {
        running = false;
      }
    }

    final updates = tableUpdates(
      TableUpdateQuery.allOf([for (final table in tables) TableUpdateQuery.onTableName(table)]),
    ).listen((_) => unawaited(emit()));
    unawaited(emit());
    controller.onCancel = () {
      closed = true;
      return updates.cancel();
    };
  });
}

// The existing DDL is the single source of truth. An isolated empty in-memory
// SQLite builds its structural signatures once per isolate, without inspecting
// user rows or maintaining a second handwritten column definition.
final class _SchemaObject {
  const new(this.name, this.kind, this.version, this.statement, this.shape);
  final String name;
  final String kind;
  final int version;
  final String statement;
  final String shape;
}

typedef _SchemaReader = Future<List<Map<String, Object?>>> Function(String sql);
String _literal(String name) => "'${name.replaceAll("'", "''")}'";
Future<List<_SchemaObject>> _referenceSchema() async {
  final database = sqlite.sqlite3.openInMemory();
  try {
    _schema.forEach(database.execute);
    Future<List<Map<String, Object?>>> read(String query) async => [
      for (final row in database.select(query)) Map<String, Object?>.from(row),
    ];
    final objects = <_SchemaObject>[];
    for (final statement in _schema) {
      final match = RegExp('^CREATE (TABLE|INDEX) ([a-z_]+)').firstMatch(statement)!;
      final name = match[2]!;
      final row = (await read('SELECT name,type,tbl_name,sql FROM sqlite_schema WHERE name=${_literal(name)}')).single;
      final version = _watchJournalSchema.contains(statement)
          ? 4
          : _roomToolsSchema.contains(statement)
          ? 3
          : _localEventsSchema.contains(statement)
          ? 2
          : 1;
      objects.add(_SchemaObject(name, match[1]!.toLowerCase(), version, statement, await _schemaShape(read, row)));
    }
    return List.unmodifiable(objects);
  } finally {
    database.close();
  }
}

Future<String> _schemaShape(_SchemaReader read, Map<String, Object?> object) async {
  final name = object['name']! as String;
  final table = object['tbl_name']! as String;
  Future<List<Object?>> indexColumns(String index) async => [
    for (final row in await read('PRAGMA main.index_xinfo(${_literal(index)})'))
      if (row['key'] == 1) [row['name'], row['desc'], row['coll']],
  ];
  if (object['type'] == 'index') {
    final info = (await read('PRAGMA main.index_list(${_literal(table)})')).singleWhere((row) => row['name'] == name);
    return jsonEncode([table.toLowerCase(), info['unique'], info['partial'], await indexColumns(name)]);
  }
  final tableInfo = (await read('PRAGMA main.table_list')).singleWhere((row) => row['name'] == name);
  final columns = [
    for (final row in await read('PRAGMA main.table_xinfo(${_literal(name)})'))
      <Object?>[
        row['name'],
        (row['type']! as String).toUpperCase(),
        row['notnull'],
        row['dflt_value'],
        row['pk'],
        row['hidden'],
      ],
  ]..sort((a, b) => (a.first! as String).compareTo(b.first! as String));
  final unique = <String>[];
  for (final row in await read('PRAGMA main.index_list(${_literal(name)})')) {
    if (row['unique'] == 1) {
      unique.add(jsonEncode([row['origin'], row['partial'], await indexColumns(row['name']! as String)]));
    }
  }
  unique.sort();
  final sql = (object['sql']! as String).toUpperCase();
  return jsonEncode([
    columns,
    tableInfo['wr'],
    tableInfo['strict'],
    unique,
    await read('PRAGMA main.foreign_key_list(${_literal(name)})'),
    RegExp(r'\bAUTOINCREMENT\b').hasMatch(sql),
    RegExp(r'\bCHECK\s*\(').hasMatch(sql),
  ]);
}
