import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:sqlite3/sqlite3.dart';
part 'legacy.dart';

final class WebTransport implements Transport {
  @override
  Future<String> read(
    Uri url, {
    Map<String, String> headers = const {},
    Map<String, String>? form,
    int maxBytes = 4194304,
  }) async {
    if (!{'https', 'http'}.contains(url.scheme) ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty) {
      throw const Failure(Problem.malformed, '请使用有效的 HTTP 地址');
    }
    final client = http.Client();
    try {
      final request = http.Request(form == null ? 'GET' : 'POST', url)
        ..headers.addAll(headers);
      if (form != null) request.bodyFields = form;
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 429)
        throw const Failure(Problem.throttled, '请求频繁，请稍后再试');
      if (response.statusCode != 200)
        throw Failure(
          Problem.transport,
          '服务器返回 HTTP ' + response.statusCode.toString(),
        );
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 10),
      )) {
        if (bytes.length + chunk.length > maxBytes)
          throw const Failure(Problem.malformed, '文件过大');
        bytes.add(chunk);
      }
      return utf8.decode(bytes.takeBytes(), allowMalformed: true);
    } finally {
      client.close();
    }
  }
}

final class RoomStore implements Library {
  RoomStore._(this._db);
  factory RoomStore.open(String path) {
    final db = path == ':memory:' ? sqlite3.openInMemory() : sqlite3.open(path);
    try {
      final store = RoomStore._(db);
      db.execute('PRAGMA busy_timeout=4000');
      store._write(() {
        final v = db.userVersion;
        if (v > 1) throw const FormatException('该资料库由更新版本创建');
        if (v == 0 &&
            db
                .select(
                  "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
                )
                .isNotEmpty) {
          throw const FormatException('请选择独立的 Astra 资料目录');
        }
        db.execute('''
CREATE TABLE IF NOT EXISTS library (kind TEXT NOT NULL, identity TEXT NOT NULL, data TEXT NOT NULL, seq INTEGER NOT NULL, at INTEGER, PRIMARY KEY(kind,identity));
CREATE INDEX IF NOT EXISTS library_order ON library(kind,seq);
CREATE TABLE IF NOT EXISTS preferences (name TEXT PRIMARY KEY, data TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS room_labels (identity TEXT NOT NULL, tag TEXT NOT NULL, PRIMARY KEY(identity,tag));
CREATE TABLE IF NOT EXISTS imports (hash TEXT PRIMARY KEY, imported INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS playlists (id TEXT PRIMARY KEY, label TEXT NOT NULL, data TEXT NOT NULL);
''');
        db.select('SELECT kind,identity,data,seq,at FROM library LIMIT 0');
        db.userVersion = 1;
      });
      return store;
    } catch (_) {
      db.close();
      rethrow;
    }
  }
  final Database _db;
  void close() => _db.close();
  void _write(void Function() run) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      run();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<Room> _list(String kind) => _db
      .select('SELECT data FROM library WHERE kind=? ORDER BY seq DESC', [kind])
      .map((r) => Room.read(jsonDecode(r['data'] as String) as Json))
      .toList(growable: false);
  @override
  List<Room> get favorites => _list('follow');
  @override
  List<Room> get history => _list('history');
  void _save(String kind, Room room, {bool keep = false, int? at}) {
    _db.execute(
      'INSERT INTO library(kind,identity,data,seq,at) VALUES (?,?,?,(SELECT coalesce(max(seq),0)+1 FROM library WHERE kind=?),?) ON CONFLICT(kind,identity) DO ' +
          (keep
              ? 'NOTHING'
              : 'UPDATE SET data=excluded.data,seq=excluded.seq,at=excluded.at'),
      [kind, room.id.key, jsonEncode(room.toJson()), kind, at],
    );
  }

  @override
  bool follows(RoomId id) => _db.select(
    "SELECT 1 FROM library WHERE kind='follow' AND identity=?",
    [id.key],
  ).isNotEmpty;
  @override
  void favorite(Room room, bool value) {
    if (value) {
      _save('follow', room, keep: true);
    } else {
      _db.execute("DELETE FROM library WHERE kind='follow' AND identity=?", [
        room.id.key,
      ]);
    }
  }

  @override
  void refreshRoom(Room room) => _db.execute(
    "UPDATE library SET data=? WHERE kind='follow' AND identity=?",
    [jsonEncode(room.toJson()), room.id.key],
  );
  @override
  void watched(Room room, DateTime at) {
    _write(() {
      _save('history', room, at: at.millisecondsSinceEpoch);
      _db.execute(
        "UPDATE library SET data=? WHERE kind='follow' AND identity=?",
        [jsonEncode(room.toJson()), room.id.key],
      );
    });
  }

  @override
  void clearHistory() =>
      _db.execute("DELETE FROM library WHERE kind='history'");
  @override
  Object? preference(String key) {
    final r = _db.select('SELECT data FROM preferences WHERE name=?', [key]);
    return r.isEmpty ? null : jsonDecode(r.first['data'] as String);
  }

  @override
  void setPreference(String key, Object? value) => _db.execute(
    'INSERT OR REPLACE INTO preferences VALUES(?,?)',
    [key, jsonEncode(value)],
  );
  @override
  List<String> tagsFor(RoomId id) => _db
      .select('SELECT tag FROM room_labels WHERE identity=? ORDER BY tag', [
        id.key,
      ])
      .map((r) => r['tag'] as String)
      .toList();
  @override
  void setTags(
    Iterable<String> identities,
    String tag, {
    required bool remove,
  }) {
    final label = tag.trim();
    if (label.isEmpty || label.length > 80)
      throw const FormatException('标签长度应为 1 到 80');
    _write(() {
      for (final key in identities.toSet()) {
        _db.execute(
          remove
              ? 'DELETE FROM room_labels WHERE identity=? AND tag=?'
              : 'INSERT OR IGNORE INTO room_labels VALUES(?,?)',
          [key, label],
        );
      }
    });
  }

  Map<String, String> get playlists => {
    for (final row in _db.select(
      'SELECT id,label FROM playlists ORDER BY rowid',
    ))
      row['id'] as String: row['label'] as String,
  };
  List<Room> channels(String id) {
    final result = _db.select('SELECT data FROM playlists WHERE id=?', [id]);
    if (result.isEmpty) return [];
    return (jsonDecode(result.first['data'] as String) as List)
        .cast<Json>()
        .map(Room.read)
        .toList();
  }

  void savePlaylist(String id, String label, List<Room> rooms) {
    if (rooms.isEmpty) throw const FormatException('未解析到有效频道');
    _write(() {
      _db.execute(
        'INSERT INTO playlists VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET label=excluded.label,data=excluded.data',
        [id, label, jsonEncode(rooms.map((r) => r.toJson()).toList())],
      );
      setPreference('playlist', id);
    });
  }

  void deletePlaylist(String id) {
    _write(() {
      _db.execute('DELETE FROM playlists WHERE id=?', [id]);
      if (preference('playlist') == id)
        setPreference('playlist', playlists.keys.firstOrNull);
    });
  }
}

final class WebSockets implements Sockets {
  @override
  Future<Duplex> dial(Uri url, {Map<String, String> headers = const {}}) async {
    if (url.scheme != 'wss' || url.userInfo.isNotEmpty || url.host.isEmpty)
      throw const Failure(Problem.malformed, '弹幕服务地址不合法');
    final socket = await WebSocket.connect(
      url.toString(),
      headers: headers,
    ).timeout(const Duration(seconds: 10));
    socket.pingInterval = const Duration(seconds: 35);
    return _Connection(socket);
  }

  @override
  List<int> inflate(List<int> compressed, {required int maxBytes}) {
    final limit = _LimitedBytes(maxBytes);
    final bytes = ZLibDecoder().startChunkedConversion(limit);
    bytes.add(compressed);
    bytes.close();
    return limit.buffer.takeBytes();
  }
}

class _LimitedBytes extends ByteConversionSink {
  _LimitedBytes(this.max);
  final int max;
  final buffer = BytesBuilder();
  @override
  void add(List<int> chunk) {
    if (chunk.length + buffer.length > max)
      throw const FormatException('弹幕包过大');
    buffer.add(chunk);
  }

  @override
  void close() {}
}

class _Connection implements Duplex {
  _Connection(this._socket);
  final WebSocket _socket;
  @override
  Stream<List<int>> get frames =>
      _socket.map((d) => d is String ? utf8.encode(d) : d as List<int>);
  @override
  void write(List<int> data) =>
      _socket.add(data is Uint8List ? data : Uint8List.fromList(data));
  @override
  Future<void> close() async {
    await _socket.close();
  }
}
