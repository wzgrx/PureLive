import 'dart:convert';
import 'package:brotli/brotli.dart' show BrotliDecoder;
import 'dart:async';
import 'dart:math' show Random;
import 'package:xml/xml.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'routes.dart';
import 'package:sqlite3/sqlite3.dart';
part 'legacy.dart';
part 'music_files.dart';
part 'record_import.dart';
part 'diagnostics.dart';
part 'public_streams.dart';
part 'room_automation.dart';
part 'dav_remote.dart';
part 'device_store.dart';
part 'accounts.dart';
part 'dav_backups.dart';
part 'tv_transfer.dart';
part 'history_store.dart';
part 'interactions.dart';

class WebTransport with _PublicStreams implements Transport, JsonPoster {
  WebTransport({this.settings,this.directoryRetry});
  final Future<(int,Uint8List?)?> Function(Uri url,int limit)? directoryRetry;
  @override
  final Library? settings;
  @override
  Future<String> postJson(
    Uri uri,
    Json body, {
    required Map<String, String> headers,
  }) async {
    final data = await bytes(uri, headers: headers, payload: body);
    return utf8.decode(unpack(data, limit: 4194304));
  }

  /// Follow only the original link service. Return the destination as data,
  /// never request arbitrary locations or forward credentials to it.
  Future<Uri?> expandedRoomLink(Uri source) async {
    if (!isShortRoomLink(source)) return null;
    final web = IOClient(routed(settings));
    try {
      var current = source.replace(scheme: 'https');
      for (int hop = 0; hop < 3; hop++) {
        final request = http.Request('GET', current)..followRedirects = false;
        final result = await web
            .send(request)
            .timeout(const Duration(seconds: 6));
        final target = result.headers['location'];
        if (target == null ||
            ![301, 302, 303, 307, 308].contains(result.statusCode))
          return null;
        current = current.resolve(target);
        if (!['https', 'http'].contains(current.scheme) ||
            current.userInfo.isNotEmpty ||
            current.hasPort)
          return null;
        if (!shortRoomHosts.contains(current.host)) return current;
        if (!isShortRoomLink(current)) return null;
        current = current.replace(scheme: 'https');
      }
      return null;
    } finally {
      web.close();
    }
  }

  Future<Uint8List> bytes(
    Uri url, {
    Json? payload,
    bool followRedirects = true,
    Map<String, String> headers = const {},
    Map<String, String>? form,
    int maxBytes = 4194304,
  }) async {
    final client = IOClient(routed(settings));
    int? status;
    try {
      if (!{'https', 'http'}.contains(url.scheme) ||
          url.host.isEmpty ||
          url.userInfo.isNotEmpty)
        throw const FormatException('请使用 HTTP 或 HTTPS 地址');
      final request = http.Request(
        form == null && payload == null ? 'GET' : 'POST',
        url,
      )..headers.addAll(headers)
       ..followRedirects = followRedirects;
      if (form != null) request.bodyFields = form;
      if (payload != null) {
        request.headers['Content-Type'] = 'application/json; charset=utf-8';
        request.bodyBytes = utf8.encode(jsonEncode(payload));
      }
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 10));
      status=response.statusCode;
      if (response.statusCode == 451)
        throw const Failure(Problem.unavailable, '平台未在当前地区提供此内容');
      if (response.statusCode == 429)
        throw const Failure(Problem.throttled, '请求频繁，请稍后再试');
      if (response.statusCode != 200)
        throw Failure(
          Problem.transport,
          '服务器返回 HTTP ' + response.statusCode.toString(),
        );
      final sink = _LimitedBytes(maxBytes);
      await for (final part in response.stream.timeout(
        const Duration(seconds: 10),
      )) {
        sink.add(part);
      }
      settings?.recordEvent(SystemEvent.request,status:status);
      return sink.buffer.takeBytes();
    } on TlsException {
      settings?.recordEvent(SystemEvent.tls);
      final configured = settings?.preference('enableAppProxy')==true;
      final retry = directoryRetry;
      if (!configured && status==null && form==null && payload==null && retry!=null) {
        final result = await retry(url,maxBytes);
        if (result!=null) {
          final (code,body) = result;
          settings?.recordEvent(SystemEvent.systemDirectory,status:code>0?code:null);
          if (code==200 && body!=null && body.length<=maxBytes) return body;
          if (code==429) throw const Failure(Problem.throttled,'目录请求频繁，请稍后再试');
          if (code==451) throw const Failure(Problem.unavailable,'平台未在当前地区提供此内容');
          if (code>=300 && code<=599) {
            throw Failure(Problem.transport,'系统网络组件读取目录时返回 HTTP '+code.toString());
          }
          throw const Failure(Problem.transport,'HTTPS 握手失败，系统网络组件也未取得目录。请检查系统日期和网络连接');
        }
      }
      throw Failure(Problem.transport,configured
          ? 'HTTPS 握手失败，请检查应用代理和系统日期'
          : 'HTTPS 握手失败，请检查系统日期和网络连接');
    } on TimeoutException {
      settings?.recordEvent(SystemEvent.network,status:status);
      throw const Failure(Problem.transport,'连接超时，请检查网络后重试');
    } catch (_) {
      settings?.recordEvent(SystemEvent.network,status:status);
      rethrow;
    } finally {
      client.close();
    }
  }

  static Uint8List unpack(Uint8List data, {int limit = 48 * 1024 * 1024}) {
    if (data.length < 2 || data[0] != 31 || data[1] != 139) return data;
    final sink = _LimitedBytes(limit);
    gzip.decoder.startChunkedConversion(sink)
      ..add(data)
      ..close();
    return sink.buffer.takeBytes();
  }

  @override
  Future<String> read(
    Uri url, {
    Map<String, String> headers = const {},
    Map<String, String>? form,
    int maxBytes = 4194304,
  }) async {
    final data = await bytes(
      url,
      headers: headers,
      form: form,
      maxBytes: maxBytes,
    );
    return utf8.decode(unpack(data, limit: maxBytes), allowMalformed: true);
  }
}

final class RoomStore with _HistoryStore, _InteractionStore, _SystemJournal implements Library, QueueWriter, FollowNotes, FollowWriter, PreferenceBatch, OrderMetadata, FollowArrangement, TagLibrary {
  @override
  void arrange(List<String> expected,List<String> ordered) {
    final keys = ordered.toSet();
    if (keys.length!=ordered.length || !expected.toSet().containsAll(keys)) {
      throw StateError('关注顺序已失效');
    }
    _write(() {
      final rows = _db.select("SELECT identity,seq FROM library WHERE kind='follow' ORDER BY seq DESC");
      if (rows.length!=expected.length) throw StateError('关注列表已变化');
      var pos = 0;
      for (var i=0; i<expected.length; i++) {
        if (rows[i]['identity'] != expected[i]) throw StateError('关注列表已变化');
        if (!keys.contains(expected[i])) continue;
        final key = ordered[pos++];
        if (key != expected[i]) {
          _db.execute("UPDATE library SET seq=? WHERE kind='follow' AND identity=?",[rows[i]['seq'],key]);
        }
      }
      RoomOrdering.read(this).setOrder(this,'favorites',RoomOrder.manual);
    });
    selectionChanged?.call();
  }

  void _orderLabels(Iterable<List<String>> groups) {
    final ordered=TagDirectory.read(preference(TagDirectory.key));
    if(ordered.isEmpty) return;
    final rank={for(final entry in ordered.keys.indexed) entry.$2:entry.$1};
    for(final group in groups) {
      if(group.length<2) continue;
      group.sort((a,b) {
        final result=(rank[a]??rank.length).compareTo(rank[b]??rank.length);
        return result==0?a.compareTo(b):result;
      });
    }
  }

  @override
  Map<String,List<String>> roomLabels() {
    final result = <String,List<String>>{};
    for (final row in _db.select('SELECT identity,tag FROM room_labels ORDER BY tag')) {
      (result[row['identity'] as String]??=[]).add(row['tag'] as String);
    }
    _orderLabels(result.values);
    return result;
  }

  @override
  Map<String,int> followDates() => {
    for (final row in _db.select("SELECT identity,at FROM library WHERE kind='follow' AND at>0"))
      row['identity'] as String:row['at'] as int,
  };

  @override
  Map<String,int> watchedLengths() {
    final totals = <String,int>{};
    // Starts and stops must belong to both the same media and session.
    for (final pair in _db.select("""
      SELECT a.room_hash AS room, SUM(z.at-a.at) AS length
      FROM local_watch a JOIN local_watch z
        ON a.room_hash=z.room_hash AND a.session=z.session AND a.platform=z.platform
      WHERE a.ended=0 AND z.ended=1 AND z.at>a.at AND z.at-a.at<=31622400000
      GROUP BY a.room_hash
    """)) {
      totals[pair['room'] as String] = pair['length'] as int;
    }
    if (totals.isEmpty) return {};
    final result = <String,int>{};
    for (final row in _db.select('SELECT DISTINCT identity FROM library')) {
      final key = row['identity'] as String;
      final length = totals[sha256.convert(utf8.encode(key)).toString()];
      if (length!=null) result[key]=length;
    }
    return result;
  }

  @override
  RoomNotes loadFollowNotes() {
    final notes = <String,String>{};
    final labels = <String,List<String>>{};
    for (final row in _db.select(
      "SELECT n.identity, n.note FROM room_notes n INNER JOIN library f ON f.identity=n.identity WHERE f.kind='follow'")) {
      notes[row['identity'] as String] = row['note'] as String;
    }
    for (final row in _db.select(
      "SELECT t.identity, t.tag FROM room_labels t INNER JOIN library f ON f.identity=t.identity WHERE f.kind='follow' ORDER BY t.tag")) {
      (labels[row['identity'] as String] ??= []).add(row['tag'] as String);
    }
    _orderLabels(labels.values);
    return (notes:notes,labels:labels);
  }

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
CREATE TABLE IF NOT EXISTS runtime_log(at INTEGER NOT NULL, event TEXT NOT NULL,status INTEGER);
CREATE TABLE IF NOT EXISTS preferences (name TEXT PRIMARY KEY, data TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS room_notes(identity TEXT PRIMARY KEY,room TEXT NOT NULL,note TEXT NOT NULL, updated INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS room_groups(identity TEXT PRIMARY KEY,grp TEXT NOT NULL,room TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS by_group ON room_groups(grp);
CREATE TABLE IF NOT EXISTS watch_journal(identity TEXT NOT NULL,at INTEGER NOT NULL,PRIMARY KEY(identity,at));
CREATE TABLE IF NOT EXISTS local_watch(
  at INTEGER NOT NULL, ended INTEGER NOT NULL, platform TEXT NOT NULL, room_hash TEXT NOT NULL,
  label TEXT NOT NULL, session TEXT NOT NULL, reason TEXT NOT NULL,
  UNIQUE(room_hash,session,ended));
CREATE INDEX IF NOT EXISTS local_watch_time ON local_watch(at);
CREATE TABLE IF NOT EXISTS room_labels (identity TEXT NOT NULL, tag TEXT NOT NULL, PRIMARY KEY(identity,tag));
CREATE TABLE IF NOT EXISTS local_activity (
  identity TEXT PRIMARY KEY, at INTEGER NOT NULL, room TEXT NOT NULL, data TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS activity_recent ON local_activity(at);
CREATE INDEX IF NOT EXISTS activity_room ON local_activity(room,at);
CREATE TABLE IF NOT EXISTS device_secrets(purpose TEXT PRIMARY KEY,envelope BLOB NOT NULL);
CREATE TABLE IF NOT EXISTS dav_endpoints(id TEXT PRIMARY KEY,label TEXT NOT NULL,base TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS previous_versions(signature TEXT PRIMARY KEY,schema_version INTEGER NOT NULL,
    guide_version INTEGER,unclaimed INTEGER NOT NULL,protected_count INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS imports (hash TEXT PRIMARY KEY, imported INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS guide (scope TEXT NOT NULL, name TEXT NOT NULL, data TEXT NOT NULL,PRIMARY KEY(scope,name));
CREATE TABLE IF NOT EXISTS guide_names (scope TEXT NOT NULL, alias TEXT NOT NULL, name TEXT NOT NULL,PRIMARY KEY(scope,alias));
CREATE TABLE IF NOT EXISTS imported_guides (scope TEXT NOT NULL PRIMARY KEY,name TEXT NOT NULL,feed TEXT,updated INTEGER);
CREATE TABLE IF NOT EXISTS guide_map (room TEXT PRIMARY KEY, name TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS playlists (id TEXT PRIMARY KEY, label TEXT NOT NULL, data TEXT NOT NULL);
''');
        db.select('SELECT kind,identity,data,seq,at FROM library LIMIT 0');
        db.execute('DELETE FROM runtime_log WHERE at<?',
            [DateTime.now().subtract(const Duration(days:7)).millisecondsSinceEpoch]);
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
    if (kind == 'follow') _followKeys = null;
    _db.execute(
      'INSERT INTO library(kind,identity,data,seq,at) VALUES (?,?,?,(SELECT coalesce(max(seq),0)+1 FROM library WHERE kind=?),?) ON CONFLICT(kind,identity) DO ' +
          (keep
              ? 'NOTHING'
              : 'UPDATE SET data=excluded.data,seq=excluded.seq,at=excluded.at'),
      [kind, room.id.key, jsonEncode(room.toJson()), kind, at],
    );
  }

  void Function()? selectionChanged;
  Set<String>? _followKeys;
  @override
  bool follows(RoomId id) => (_followKeys ??= _db
      .select("SELECT identity FROM library WHERE kind='follow'")
      .map((row) => row['identity'] as String)
      .toSet()).contains(id.key);
  @override
  void favorite(Room room, bool value) {
    _followKeys = null;
    if (value) {
      _save('follow', room, keep:true, at:DateTime.now().millisecondsSinceEpoch);
    } else {
      _db.execute("DELETE FROM library WHERE kind='follow' AND identity=?", [
        room.id.key,
      ]);
    }
    selectionChanged?.call();
  }

  @override
  int writeFollowing(Iterable<Room> rooms,{required bool remove}) {
    final wanted={for(final room in rooms) room.id.key:room};
    int count=0;
    try {
      _write((){
        final existing=_db.select("SELECT identity FROM library WHERE kind='follow'")
          .map((r)=>r['identity'] as String).toSet();
        for(final pair in wanted.entries.toList().reversed) {
          if (existing.contains(pair.key)!=remove) continue;
          if(remove) {
            _db.execute("DELETE FROM library WHERE kind='follow' AND identity=?",[pair.key]);
          } else {
            _save('follow',pair.value,keep:true,at:DateTime.now().millisecondsSinceEpoch);
          }
          count++;
        }
      });
      if(count>0) selectionChanged?.call();
      return count;
    } finally {
      _followKeys=null;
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
      _trimHistory();
      _db.execute('INSERT OR IGNORE INTO watch_journal VALUES (?,?)', [
        room.id.key,
        at.millisecondsSinceEpoch,
      ]);
      _db.execute('UPDATE room_groups SET room=? WHERE identity=?', [
        jsonEncode(RelatedChange.record(room)),
        room.id.key,
      ]);
      _db.execute(
        "UPDATE library SET data=? WHERE kind='follow' AND identity=?",
        [jsonEncode(room.toJson()), room.id.key],
      );
    });
  }

  @override
  void clearHistory() => _write(() {
    _db.execute("DELETE FROM library WHERE kind='history'");
    _db.execute('DELETE FROM watch_journal');
  });
  @override
  Object? preference(String key) {
    final r = _db.select('SELECT data FROM preferences WHERE name=?', [key]);
    return r.isEmpty ? null : jsonDecode(r.first['data'] as String);
  }

  @override
  void saveQueue(List<Json> rooms,{required Object? expected}) {
    _write(() {
      const key='savedRoomQueue';
      if(jsonEncode(preference(key))!=jsonEncode(expected)) {
        throw const FormatException('轮播列表已更新，请重新选择');
      }
      setPreference(key,rooms);
    });
  }

  @override
  void setPreference(String key, Object? value) => _db.execute(
    'INSERT OR REPLACE INTO preferences VALUES(?,?)',
    [key, jsonEncode(value)],
  );
  @override
  void setPreferences(Map<String,Object?> values) => _write(() {
    for (final entry in values.entries) {
      setPreference(entry.key,entry.value);
    }
  });

  @override
  void assignTags(Set<String> ids,{required Set<String> add,required Set<String> remove,
      required Map<String,String> created,Iterable<Room> follow=const []}) {
    if(ids.isEmpty || add.intersection(remove).isNotEmpty) throw const FormatException('标签选择无效');
    final existing=TagDirectory.read(preference(TagDirectory.key));
    for(final entry in created.entries) { existing.putIfAbsent(entry.key,()=>entry.value); }
    if(existing.length>10000) throw const FormatException('标签数量超过上限');
    _write(() {
      final timestamp=DateTime.now().millisecondsSinceEpoch;
      for(final room in follow.toList().reversed) {
        if(ids.contains(room.id.key)) _save('follow',room,keep:true,at:timestamp);
      }
      if(created.isNotEmpty) setPreference(TagDirectory.key,TagDirectory.encode(existing));
      for(final tag in {...add,...remove}) {
        if(tag.trim().isEmpty || tag.length>80 || tag.contains('\u0000')) throw const FormatException('标签名无效');
        for(final id in ids) {
          _db.execute(remove.contains(tag)?'DELETE FROM room_labels WHERE identity=? AND tag=?':
              'INSERT OR IGNORE INTO room_labels(identity,tag) VALUES(?,?)',[id,tag]);
        }
      }
    });
    selectionChanged?.call();
  }

  @override
  void commitTag({required String? previous,required String? next,
      required Json settings,Set<String> add=const {},Set<String> remove=const {}}) {
    if(next!=null && (next.trim().isEmpty || next.length>80 || next.contains('\u0000'))) {
      throw const FormatException('标签名称无效');
    }
    _write(() {
      if(previous!=null && previous!=next) {
        if(next==null) {
          _db.execute('DELETE FROM room_labels WHERE tag=?',[previous]);
        } else {
          _db.execute('UPDATE room_labels SET tag=? WHERE tag=?',[next,previous]);
        }
      }
      if(next!=null) {
        for(final key in remove) {
          _db.execute('DELETE FROM room_labels WHERE identity=? AND tag=?',[key,next]);
        }
        for(final key in add) {
          _db.execute("INSERT OR IGNORE INTO room_labels(identity,tag) SELECT identity,? FROM library WHERE kind='follow' AND identity=?",
              [next,key]);
        }
      }
      for(final e in settings.entries) { setPreference(e.key,e.value); }
    });
    selectionChanged?.call();
  }

  @override
  List<String> tagsFor(RoomId id) {
    final tags=_db.select('SELECT tag FROM room_labels WHERE identity=? ORDER BY tag',[id.key])
        .map((r)=>r['tag'] as String).toList();
    if(tags.length>1) _orderLabels([tags]);
    return tags;
  }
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
    selectionChanged?.call();
  }

  @override
  String note(RoomId id) =>
      _db.select('SELECT note FROM room_notes WHERE identity=?', [
            id.key,
          ]).firstOrNull?['note']
          as String? ??
      '';
  @override
  void annotate(Room room,String text,{required String expected}) {
    _write(() {
      if(note(room.id)!=expected) throw const FormatException('备注已在其他窗口更新，请重新打开后编辑');
      _annotate(room,text);
    });
  }

  void _annotate(Room room,String text) {
    final note = text.trim();
    if (note.runes.length > 2048) throw const FormatException('备注过长');
    if (note.isEmpty) {
      _db.execute('DELETE FROM room_notes WHERE identity=?', [room.id.key]);
      return;
    }
    _db.execute('INSERT OR REPLACE INTO room_notes VALUES(?,?,?,?)', [
      room.id.key,
      jsonEncode(RelatedChange.record(room)),
      note,
      DateTime.now().millisecondsSinceEpoch,
    ]);
  }

  @override
  List<Room> related(RoomId id) {
    return _db
        .select(
          "SELECT g.room, f.data AS followed, h.data AS recent FROM room_groups g "
          "LEFT JOIN library f ON f.kind='follow' AND f.identity=g.identity "
          "LEFT JOIN library h ON h.kind='history' AND h.identity=g.identity "
          "WHERE g.grp=(SELECT grp FROM room_groups WHERE identity=?) AND g.identity<>? ORDER BY g.rowid",
          [id.key, id.key],
        )
        .map((row) {
          final stored=Room.read(jsonDecode(row['room'] as String) as Json);
          final data=RelatedChange.record(stored);
          for(final key in ['recent','followed']) {
            final raw=row[key];
            if(raw is! String) continue;
            try {
              final fresh=Room.read(jsonDecode(raw) as Json);
              if(fresh.id!=stored.id) continue;
              data.addAll(fresh.toJson()..remove('link'));
            } on FormatException { continue; }
          }
          return Room.read(data);
        }).toList();
  }

  @override
  void connectRooms(RelatedChange change) {
    _write(() {
      final now=RelatedChange.preview(this,change.anchor,change.other);
      if(!RelatedChange.same(now.left,change.left) || !RelatedChange.same(now.right,change.right)) {
        throw const FormatException('关联组成员已变化，请重新确认');
      }
      _connectRooms(change.anchor,change.other);
    });
  }

  void _connectRooms(Room source, Room other) {
    String? group(Room r) =>
        _db.select('SELECT grp FROM room_groups WHERE identity=?', [
              r.id.key,
            ]).firstOrNull?['grp']
            as String?;
    final left = group(source), right = group(other);
    final target =
        left ??
        right ??
        sha256
            .convert(
              utf8.encode(
                source.id.key +
                    DateTime.now().microsecondsSinceEpoch.toString(),
              ),
            )
            .toString();
    if (right != null && right != target)
      _db.execute('UPDATE room_groups SET grp=? WHERE grp=?', [target, right]);
    for (final r in [source, other]) {
      _db.execute('INSERT OR REPLACE INTO room_groups VALUES(?,?,?)', [
        r.id.key,
        target,
        jsonEncode(RelatedChange.record(r)),
      ]);
    }
  }

  @override
  void disconnect(RoomId id,{required Set<RoomId> expected}) {
    _write(() {
      if(!RelatedChange.same(RelatedChange.members(this,id),expected)) {
        throw const FormatException('关联组成员已变化，请重新确认');
      }
      final grp = _db.select('SELECT grp FROM room_groups WHERE identity=?', [
        id.key,
      ]).firstOrNull?['grp'];
      if (grp == null) return;
      _db.execute('DELETE FROM room_groups WHERE identity=?', [id.key]);
      _db.execute(
        'DELETE FROM room_groups WHERE grp=? AND (SELECT count(*) FROM room_groups WHERE grp=?)<2',
        [grp, grp],
      );
    });
  }

  @override
  ({int visits, DateTime? last}) visits(RoomId id) {
    final row = _db.select(
      'SELECT COUNT(*) AS visits, MAX(at) AS last FROM watch_journal WHERE identity=?',
      [id.key],
    ).first;
    final at = row['last'] as int?;
    return (
      visits: row['visits'] as int,
      last: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
    );
  }

  Map<String, String> get playlists => {
    for (final row in _db.select(
      'SELECT id,label FROM playlists ORDER BY rowid',
    ))
      row['id'] as String: row['label'] as String,
  };
  List<Room> channels(String id,{bool includeHidden = false}) {
    final result = _db.select('SELECT data FROM playlists WHERE id=?', [id]);
    if (result.isEmpty) return [];
    return (jsonDecode(result.first['data'] as String) as List)
        .cast<Json>()
        .map(Room.read)
        .where((room) => includeHidden || !room.station.hidden)
        .toList();
  }

  void editStations(String id,Map<String,bool> hidden) {
    _write(() {
      final values = channels(id,includeHidden:true);
      if (values.isEmpty) return;
      final data = [for(final r in values) {
        ...r.toJson(),
        if (hidden.containsKey(r.id.key)) 'station':{...r.station.data,'hidden':hidden[r.id.key]},
      }];
      _db.execute('UPDATE playlists SET data=? WHERE id=?',[jsonEncode(data),id]);
    });
  }

  // Exact address and station identity first, then an unambiguous guide/name
  // pair for refreshed signed URLs. Never merge ambiguous names.
  List<Room> _retainStations(String id,List<Room> fresh) {
    final previous = channels(id,includeHidden:true);
    if (previous.isEmpty) return fresh;
    String key(Room r) => jsonEncode([r.programmeId,r.name,r.group]);
    final exact = <(String,Uri?),Room?>{};
    final unique = <String,Room?>{};
    final counts = <String,int>{};
    for (final old in previous) {
      final fingerprint = (key(old),old.link);
      exact[fingerprint] = exact.containsKey(fingerprint) ? null : old;
      unique[key(old)] = unique.containsKey(key(old)) ? null : old;
    }
    for (final r in fresh) {
      counts.update(key(r),(n) => n+1,ifAbsent:() => 1);
    }
    final known = _db.select("SELECT identity FROM library WHERE identity LIKE 'iptv:%'")
        .map((r) => r['identity'] as String).toSet();
    final seen = <RoomId>{};
    return fresh.map((r) {
      final old = exact[(key(r),r.link)] ?? (counts[key(r)] == 1 ? unique[key(r)] : null);
      if (old == null || !seen.add(old.id)) return r;
      final next = Room.read({...r.toJson(),'roomId':old.id.value,
        'station':{...r.station.data,'hidden':old.station.hidden}});
      if (known.contains(old.id.key)) {
        _db.execute('UPDATE library SET data=? WHERE identity=?',[jsonEncode(next.toJson()),old.id.key]);
      }
      return next;
    }).toList();
  }

  void savePlaylist(
    String id,
    String label,
    List<Room> rooms, {
    bool activate = true,
    Uri? subscription,
  }) {
    if (rooms.isEmpty) throw const FormatException('未解析到有效频道');
    _write(() {
      _db.execute(
        'INSERT INTO playlists VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET label=excluded.label,data=excluded.data',
        [id, label, jsonEncode(_retainStations(id,rooms).map((r) => r.toJson()).toList())],
      );
      setPreference('feed.' + id, subscription?.toString());
      setPreference('feedTime.' + id, DateTime.now().millisecondsSinceEpoch);
      if (activate || !playlists.containsKey(preference('playlist')))
        setPreference('playlist', id);
    });
  }

  void deletePlaylist(String id) {
    _write(() {
      final drop = _db.prepare('DELETE FROM guide_map WHERE room=?');
      try {
        for (final room in channels(id,includeHidden:true)) {
          drop.execute([room.id.key]);
        }
      } finally {
        drop.close();
      }
      for (final key in [
        'guideCount.',
        'guideTime.',
        'feed.',
        'feedTime.',
        'sync.',
        'selectedGuide.',
      ]) {
        _db.execute('DELETE FROM preferences WHERE name=?', [key + id]);
      }
      if (id == 'builtin-cn') setPreference('builtinRemoved', true);
      if (preference('iptvPopularPlaylist')==id) setPreference('iptvPopularPlaylist','');
      _db.execute('DELETE FROM playlists WHERE id=?', [id]);
      _db.execute('DELETE FROM guide WHERE scope=?', [id]);
      _db.execute('DELETE FROM guide_names WHERE scope=?', [id]);
      if (preference('playlist') == id)
        setPreference('playlist', playlists.keys.firstOrNull);
    });
  }
}

extension ProgrammeStore on RoomStore {
  Map<String,String> get importedGuides => {
    for (final r in _db.select('SELECT scope,name FROM imported_guides ORDER BY rowid'))
      r['scope'] as String:r['name'] as String,
  };

  String? _defaultSource(Map<String,String> known) {
    final id=preference('selectedSourceId');
    if (id is String && known.containsKey(id)) return id;
    final label=preference('selectedSourceName');
    final named=known.keys.where((key)=>known[key]==label);
    return named.length==1?named.first:known.keys.firstOrNull;
  }

  void _setSource(String? id,Map<String,String> sources) {
    setPreference('selectedSourceId',id??'');
    setPreference('selectedSourceName',sources[id]??'');
  }

  void preferGuide(String scope) {
    _write((){
      final sources=importedGuides;
      if (!sources.containsKey(scope)) throw const FormatException('节目源已移除');
      _setSource(scope,sources);
    });
  }

  void syncGuideChoice() {
    final all=importedGuides;
    final selected=_defaultSource(all);
    if (selected==null || preference('selectedSourceId')==selected &&
        preference('selectedSourceName')==all[selected]) return;
    preferGuide(selected);
  }

  String? get defaultGuide=>_defaultSource(importedGuides);

  String? _effective(String playlist,Map<String,String> sources) {
    final choice=preference('selectedGuide.'+playlist);
    if (choice=='') return null;
    if (choice is String && sources.containsKey(choice)) return choice;
    return _defaultSource(sources);
  }
  String? selectedGuide(String playlist)=>_effective(playlist,importedGuides);

  List<String> scopes(String playlist) {
    final sources=importedGuides;
    final chosen=_effective(playlist,sources);
    return [if (chosen!=null) chosen,playlist,...sources.keys.where((key)=>key!=chosen),'shared'];
  }

  void removeGuide(String scope) {
    if (!importedGuides.containsKey(scope)) return;
    _write(() {
      _db.execute('DELETE FROM guide_map WHERE name IN (SELECT name FROM guide WHERE scope=?)',[scope]);
      _db.execute('DELETE FROM guide WHERE scope=?',[scope]);
      _db.execute('DELETE FROM guide_names WHERE scope=?',[scope]);
      _db.execute('DELETE FROM imported_guides WHERE scope=?',[scope]);
      _db.execute('DELETE FROM preferences WHERE name IN (?,?,?)',['guideCount.' + scope,'guideTime.' + scope,'guideSync.' + scope]);
      for (final key in playlists.keys) {
        if (preference('selectedGuide.' + key) == scope) setPreference('selectedGuide.' + key,null);
      }
      final remaining=importedGuides;
      _setSource(_defaultSource(remaining),remaining);
    });
  }

  Uri? guideFeed(String scope) {
    final row = _db.select('SELECT feed FROM imported_guides WHERE scope=?',[scope]).firstOrNull;
    return TvTransfer._url(row?['feed']);
  }

  void updateExternalGuide(String scope,Map<String,String> schedules,Map<String,String> names,int count,
      {String? newLabel,Uri? feed}) {
    final label = newLabel??importedGuides[scope];
    if (label == null || !scope.startsWith('tv-') || scope.length < 11) return;
    final tag = ' · ' + label + ' [' + scope.substring(3,11) + ']';
    final existing = <String,String>{};
    for (final r in _db.select('SELECT alias,name FROM guide_names WHERE scope=?',[scope])) {
      existing[r['alias'] as String] = r['name'] as String;
    }
    final ids = <String,String>{};
    final used = <String>{};
    for (final key in schedules.keys) {
      final known = existing[key];
      final preferred = known != null && (known == key + tag || known.endsWith(' · ' + key + tag))
          ? known : key + tag;
      ids[key] = used.add(preferred) ? preferred : key + tag + ' (' + ids.length.toString() + ')';
    }
    replaceGuide(scope,{for (final e in schedules.entries) ids[e.key]!:e.value},
        {for(final n in names.entries) if (ids.containsKey(n.value)) n.key:ids[n.value]!,...ids},count,
        external:(){
          for (final entry in ids.entries) {
            final old=existing[entry.key];
            if (old!=null && old!=entry.value) {
              _db.execute('UPDATE guide_map SET name=? WHERE name=?',[entry.value,old]);
            }
          }
          _db.execute('INSERT INTO imported_guides(scope,name,feed,updated) VALUES(?,?,?,?) '
              'ON CONFLICT(scope) DO UPDATE SET name=excluded.name,updated=excluded.updated,'
              'feed=COALESCE(excluded.feed,imported_guides.feed)',
              [scope,label,feed?.toString(),DateTime.now().millisecondsSinceEpoch]);
          final all=importedGuides;
          _setSource(_defaultSource(all),all);
        });
  }

  void replaceGuide(
    String scope,
    Map<String, String> schedules,
    Map<String, String> names,
    int count,{void Function()? external}
  ) {
    if (count < 1 || schedules.isEmpty) throw const FormatException('节目单为空');
    _write(() {
      external?.call();
      _db.execute('DELETE FROM guide WHERE scope=?', [scope]);
      _db.execute('DELETE FROM guide_names WHERE scope=?', [scope]);
      final insert = _db.prepare('INSERT INTO guide VALUES (?,?,?)');
      final alias = _db.prepare('INSERT INTO guide_names VALUES (?,?,?)');
      try {
        schedules.forEach((key, value) => insert.execute([scope, key, value]));
        names.forEach((key, value) => alias.execute([scope, key, value]));
      } finally {
        insert.close();
        alias.close();
      }
      setPreference('guideCount.' + scope, count);
      setPreference(
        'guideTime.' + scope,
        DateTime.now().millisecondsSinceEpoch,
      );
    });
  }

  List<String> guideIds(String scope) => _db
      .select('SELECT name FROM guide WHERE scope=? ORDER BY name', [scope])
      .map((v) => v['name'] as String)
      .toList();
  void setMapping(RoomId id, String? name) {
    if (name == null) {
      _db.execute('DELETE FROM guide_map WHERE room=?', [id.key]);
    } else {
      _db.execute('INSERT OR REPLACE INTO guide_map VALUES(?,?)', [
        id.key,
        name,
      ]);
    }
  }

  List<Programme> guideRows(String scope, Room channel, List<String> aliases) {
    final mapped = _db.select('SELECT name FROM guide_map WHERE room=?', [
      channel.id.key,
    ]).firstOrNull?['name'];
    // An explicit choice in either guide wins over an inferred station.
    final buckets = scopes(scope);
    final candidates = [
      if (mapped is String)
        for (final bucket in buckets) (bucket, mapped),
      for (final bucket in buckets)
        for (final name in {channel.programmeId, channel.name, ...aliases})
          (bucket, name),
    ];
    for (final (bucket, name) in candidates) {
      if (name == '') continue;
      final data =
          _db.select('SELECT data FROM guide WHERE scope=? AND name=?', [
            bucket,
            name,
          ]).firstOrNull?['data'] ??
          _db.select(
            'SELECT data FROM guide WHERE scope=? AND name=(SELECT name FROM guide_names WHERE scope=? AND alias=?)',
            [bucket, bucket, name],
          ).firstOrNull?['data'];
      if (data is String)
        return (jsonDecode(data) as List)
            .cast<List>()
            .map(Programme.decode)
            .toList();
    }
    return const [];
  }
}

final class WebSockets with _GuestMessaging implements Sockets, ProtocolSockets {
  WebSockets({this.settings});
  @override
  final Library? settings;
  @override
  Future<Duplex> dial(Uri url, {Map<String, String> headers = const {}}) =>
      negotiated(url, protocols: const [],headers:headers);
  @override
  Future<Duplex> negotiated(Uri url, {required List<String> protocols, Map<String,String> headers = const {}}) async {
    if (url.scheme != 'wss' || url.userInfo.isNotEmpty || url.host.isEmpty)
      throw const Failure(Problem.malformed, '弹幕服务地址不合法');
    final client=routed(settings);
    try {
      final socket = await WebSocket.connect(
        url.toString(),customClient:client,
        protocols:protocols.isEmpty ? null : protocols,
        headers:headers,
      ).timeout(const Duration(seconds:10));
      socket.pingInterval=const Duration(seconds:35);
      settings?.recordEvent(SystemEvent.chat);
      return _Connection(socket);
    } catch (_) {
      settings?.recordEvent(SystemEvent.chatError);
      rethrow;
    } finally {
      // A successful WebSocket handshake detaches the underlying socket.
      client.close(force:true);
    }
  }

  @override
  List<int> inflate(List<int> compressed, {required int maxBytes}) {
    return detachedCodec.zlibFrame(compressed,maxBytes);
  }
}

class _LimitedBytes extends ByteConversionSink {
  _LimitedBytes(this.max);
  final int max;
  final buffer = BytesBuilder();
  @override
  void add(List<int> chunk) {
    if (chunk.length + buffer.length > max)
      throw const FormatException('读取数据超过上限');
    buffer.add(chunk);
  }

  @override
  void close() {}
}

class _Connection implements TextDuplex {
  @override
  void sendText(String text) => _socket.add(text);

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
