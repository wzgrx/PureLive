import 'dart:convert';
import 'package:brotli/brotli.dart' show BrotliDecoder;
import 'dart:async';
import 'dart:isolate';
import 'dart:math' show Random;
import 'package:xml/xml.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as crypt;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'routes.dart';
import 'local_exchange.dart' show DataPart, DeviceData, RedTransferOwners;
import 'package:sqlite3/sqlite3.dart';
export 'recording_subtitles.dart';
part 'native_requests.dart';


part 'legacy.dart';
part 'classic_settings.dart';
part 'import_tags.dart';
part 'restore_review.dart';
part 'replace_selection.dart';
part 'music_files.dart';
part 'record_import.dart';
part 'music_transfer.dart';
part 'video_transfer.dart';
part 'diagnostics.dart';
part 'public_streams.dart';
part 'douyu_catalog.dart';
part 'room_automation.dart';
part 'dav_remote.dart';
part 'device_store.dart';
part 'accounts.dart';
part 'twitch_access.dart';
part 'dav_backups.dart';
part 'protected_backup.dart';
part 'tv_transfer.dart';
part 'tv_bindings.dart';
part 'tv_sources.dart';
part 'station_refresh.dart';
part 'tv_archive.dart';
part 'history_store.dart';
part 'interactions.dart';
part 'translation_secrets.dart';

class WebTransport with _PublicStreams, _DouyuCatalogueTransport implements DeadlineTransport, JsonPoster, PublicBinaryPoster, PublicBytes, PublicRoomRedirects {
  WebTransport({this.settings,this.directoryRetry,this.siteRequest});
  final SiteRequest? siteRequest;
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

  @override
  Future<Uint8List> readPublicBytes(Uri url,{required Map<String,String> headers,required int maxBytes}) async {
    if (url.scheme!='https' || url.host.isEmpty || url.hasPort || url.userInfo.isNotEmpty ||
        url.hasFragment || maxBytes<=0 || maxBytes>8388608) {
      throw const Failure(Problem.malformed,'节目附加资料请求格式有误');
    }
    final raw=await bytes(url,headers:headers,maxBytes:maxBytes,followRedirects:false);
    return unpack(raw,limit:maxBytes);
  }

  @override
  Future<Uint8List> postBinary(Uri uri, Uint8List body, {
    required Map<String,String> headers,
    required int maxBytes,
    required Duration timeout,
  }) async {
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
        maxBytes <= 0 || maxBytes > 2097152) {
      throw const Failure(Problem.malformed,'公开接口参数异常');
    }
    final client = IOClient(routed(settings));
    Future<Uint8List> exchange() async {
      final request = http.Request('POST',uri)
        ..followRedirects = false
        ..headers.addAll(headers)
        ..bodyBytes = body;
      final reply = await client.send(request);
      if (reply.statusCode != 200 || (reply.contentLength ?? 0) > maxBytes) {
        throw const Failure(Problem.transport,'公开接口暂时不可用');
      }
      final sink = _LimitedBytes(maxBytes);
      await for (final part in reply.stream) {
        sink.add(part);
      }
      return sink.buffer.takeBytes();
    }
    try {
      return await exchange().timeout(timeout);
    } finally {
      client.close();
    }
  }

  /// Follow only the original link service. Return the destination as data,
  /// never request arbitrary locations or forward credentials to it.
  @override
  Future<Uri?> expandedRoomLink(Uri source,{Uri? Function(Uri,String)? canonicalPage}) async {
    final liveMe=LiveMeLink.parse(source,published:true);
    final video=liveMe!=null && liveMe.key.startsWith('v-') && canonicalPage!=null?liveMe:null;
    if (video==null && !isShortRoomLink(source)) return null;
    final shortWeibo=WeiboLink.short(source);
    final tik=TikTokLiveLink.short(source);
    final hosted=KilaLink.parse(source)?.hosted==true;
    final web = IOClient(routed(settings));
    // All hops share one deadline, including a partial response body.
    // Fragments do not change the HTTP request or break a redirect cycle.
    final deadline=Timer(Duration(seconds:video!=null?3:hosted?6:10),web.close);
    try {
      var current = video?.page??shortWeibo??source.replace(scheme: 'https');
      final seen=<Uri>{};
      for (int hop = 0; hop < 3; hop++) {
        if (!deadline.isActive || !seen.add(current.removeFragment())) return null;
        final request = http.Request('GET', current)..followRedirects = false;
        final result = await web
            .send(request)
            .timeout(const Duration(seconds: 6));
        if (hosted && const {401,403,429,451}.contains(result.statusCode)) {
          final status=result.statusCode;
          if (status==429) throw Failure(Problem.throttled,'请求频繁，请稍后再试',httpStatus:status);
          if (status==451) throw Failure(Problem.unavailable,'平台未在当前地区提供此内容',httpStatus:status);
          throw Failure(Problem.unavailable,'当前网页没有可用的公开内容',httpStatus:status);
        }
        if ((hosted || video!=null) && result.statusCode==200 && canonicalPage!=null) {
          if (result.headers['content-type']?.toLowerCase().startsWith('text/html')!=true ||
              (result.contentLength??0)>1048576) return null;
          final buffer=_LimitedBytes(1048576);
          await for (final data in result.stream.timeout(const Duration(seconds:4))) {
            buffer.add(data);
          }
          if (!deadline.isActive) return null;
          final target=canonicalPage(current,utf8.decode(buffer.buffer.takeBytes(),allowMalformed:true));
          if (video!=null) {
            final page=LiveMeLink.parse(target,published:true);
            return page==null || page.key.startsWith('v-')?null:page.page;
          }
          return target!=null && KilaLink.parse(target)?.code!=null?target:null;
        }
        final target = result.headers['location'];
        await result.stream.listen(null,onError:(Object _) {}).cancel();
        if (target == null ||
            ![301, 302, 303, 307, 308].contains(result.statusCode))
          return null;
        if (video!=null) {
          // Only follow a locale/desktop/mobile redirect for this very
          // same video. A room or presenter destination is data, not a GET.
          final next=LiveMeLink.target(current,target);
          if (next==null) return null;
          if (!next.key.startsWith('v-')) return next.page;
          if (next.key!=video.key) return null;
          current=next.page;
          continue;
        }
        current = current.resolve(target);
        if (!['https', 'http'].contains(current.scheme) ||
            current.userInfo.isNotEmpty ||
            current.hasPort)
          return null;
        if (tik) {
          // A chain of public share services is allowed. Never follow a
          // destination on another site or turn a recorded video into LIVE.
          if (TikTokLiveLink.parse(current)!=null) return current;
          if (!TikTokLiveLink.short(current)) return null;
          current=current.replace(scheme:'https');
          continue;
        }
        if (shortWeibo!=null) return WeiboLink.parse(current)!=null?current:null;
        if (hosted) {
          if (!KilaLink.validRouteSpelling(current,target)) return null;
          final parsed=KilaLink.parse(current);
          if (parsed==null) return null;
          if (!parsed.hosted) return current;
        } else if (!shortRoomHosts.contains(current.host)) {
          return current;
        }
        if (!isShortRoomLink(current)) return null;
        current = current.replace(scheme: 'https');
      }
      return null;
    } on TimeoutException {
      if (hosted) return null;
      rethrow;
    } on http.ClientException {
      if (hosted && !deadline.isActive) return null;
      rethrow;
    } on SocketException {
      if (hosted && !deadline.isActive) return null;
      rethrow;
    } finally {
      deadline.cancel();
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
    RequestDeadline? deadline,
  }) async {
    const timedOut=Failure(Problem.transport,'连接超时，请检查网络后重试');
    if (deadline?.expired==true) throw timedOut;
    final client = IOClient(routed(settings));
    // One client per exchange. Close only this request's socket, including
    // a stalled response body. A timeout on the caller's Future alone would
    // leave it reading alongside the standard playback request.
    final deadlineTimer=deadline==null?null:Timer(deadline.remaining,client.close);
    int? status;
    http.Request? outgoing;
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
        // Some browser APIs accept JSON bytes only as a UTF-8 text body.
        // A provider may explicitly select the wire type for its own POST.
        request.headers.putIfAbsent('Content-Type',()=>'application/json; charset=utf-8');
        request.bodyBytes = utf8.encode(jsonEncode(payload));
      }
      if (deadline==null && form==null && payload==null && siteRequest!=null) {
        final bytes=await _hostExchange(request,maxBytes);
        if (bytes!=null) return bytes;
      }
      if (deadline?.expired==true) throw timedOut;
      outgoing=request;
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
          '服务器返回 HTTP ' + response.statusCode.toString(),httpStatus:response.statusCode,
        );
      final sink = _LimitedBytes(maxBytes);
      await for (final part in response.stream.timeout(
        const Duration(seconds: 10),
      )) {
        sink.add(part);
      }
      if (deadline?.expired==true) throw timedOut;
      settings?.recordEvent(SystemEvent.request,status:status);
      return sink.buffer.takeBytes();
    } on TlsException {
      settings?.recordEvent(SystemEvent.tls);
      final gql=outgoing;
      if (status==null && payload!=null && gql!=null && url.host=='gql.twitch.tv') {
        final bytes=await _hostExchange(gql,maxBytes);
        if (bytes!=null) return bytes;
      }
      final configured = settings?.preference('enableAppProxy')==true;
      final retry = directoryRetry;
      if (deadline==null && !configured && status==null && form==null && payload==null && retry!=null) {
        final result = await retry(url,maxBytes);
        if (result!=null) {
          final (code,body) = result;
          settings?.recordEvent(SystemEvent.systemDirectory,status:code>0?code:null);
          if (code==200 && body!=null && body.length<=maxBytes) return body;
          if (code==429) throw const Failure(Problem.throttled,'目录请求频繁，请稍后再试');
          if (code==451) throw const Failure(Problem.unavailable,'平台未在当前地区提供此内容');
          if (code>=300 && code<=599) {
            throw Failure(Problem.transport,'系统网络组件读取目录时返回 HTTP '+code.toString(),httpStatus:code);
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
    } catch (error) {
      settings?.recordEvent(SystemEvent.network,status:status);
      if (error is Failure) rethrow;
      if (deadline?.expired==true) throw timedOut;
      if (deadline!=null && (error is http.ClientException || error is SocketException)) {
        throw const Failure(Problem.transport,'网络连接失败，请稍后重试');
      }
      rethrow;
    } finally {
      deadlineTimer?.cancel();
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
    RequestDeadline? deadline,
  }) async {
    final data = await bytes(
      url,
      deadline: deadline,
      headers: headers,
      form: form,
      maxBytes: maxBytes,
    );
    return utf8.decode(unpack(data, limit: maxBytes), allowMalformed: true);
  }
}

final class RoomStore with _HistoryStore, _InteractionStore, _SystemJournal implements Library, TranslationDailyLedger, SwitchDeltas, QueueWriter, ConditionalPreferences, PreferenceGroupReader, FollowNotes, FollowListRevision, FollowWriter, FollowReader, FollowSubset, JournalFollows, FollowCommit, LibraryIndex, FollowCursor, RedFollowSource, RoomSettingReader, PreferenceBatch, OrderMetadata, FollowArrangement, TagLibrary {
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
    _selectionUpdated();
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

  // Verify the existing file before any DDL or log pruning. A version
  // stamp can be lowered independently of the tables, and some writes
  // (including room_notes) address columns by position.
  static const _schemaSql='''
CREATE TABLE IF NOT EXISTS library (kind TEXT NOT NULL, identity TEXT NOT NULL, data TEXT NOT NULL, seq INTEGER NOT NULL, at INTEGER, PRIMARY KEY(kind,identity));
CREATE INDEX IF NOT EXISTS library_order ON library(kind,seq);
CREATE TABLE IF NOT EXISTS runtime_log(at INTEGER NOT NULL, event TEXT NOT NULL,status INTEGER);
CREATE TABLE IF NOT EXISTS preferences (name TEXT PRIMARY KEY, data TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS translation_daily (day INTEGER PRIMARY KEY, units INTEGER NOT NULL CHECK(units>=0));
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
CREATE TABLE IF NOT EXISTS guide_bindings (room TEXT PRIMARY KEY,scope TEXT NOT NULL,channel TEXT NOT NULL,origin TEXT NOT NULL,locked INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS guide_bindings_scope ON guide_bindings(scope);
CREATE TABLE IF NOT EXISTS guide_channel_ids (scope TEXT NOT NULL,channel TEXT NOT NULL,name TEXT NOT NULL,PRIMARY KEY(scope,channel),UNIQUE(scope,name));
CREATE TABLE IF NOT EXISTS guide_map (room TEXT PRIMARY KEY, name TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS playlists (id TEXT PRIMARY KEY, label TEXT NOT NULL, data TEXT NOT NULL);
''';

  static Map<String,String> _describe(Database db,{Set<String>? allowed}) {
    final tables=<String,String>{};
    for (final r in db.select(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")) {
      final name=r['name'] as String;
      if (allowed!=null && !allowed.contains(name)) continue;
      final columns=[
        for (final row in db.select('SELECT * FROM pragma_table_xinfo(?) ORDER BY cid',[name]))
          [row['name'],(row['type'] as String).toUpperCase(),row['pk'],row['pk']==0?row['notnull']:1,
           row['dflt_value'],row['hidden']],
      ];
      // The journal has a separate UNIQUE constraint. An ordinary index
      // is insufficient to prevent a repeated observation from being added.
      final unique=<String>[];
      for (final index in db.select('SELECT * FROM pragma_index_list(?)',[name])) {
        if (index['unique']!=1 || index['origin']=='pk') continue;
        final fields=db.select('SELECT name FROM pragma_index_info(?) ORDER BY seqno',[index['name']]);
        unique.add(jsonEncode([index['partial'],for (final f in fields) f['name']]));
      }
      tables[name]=jsonEncode([columns,unique..sort()]);
    }
    return tables;
  }

  static final _ownedTables=_expectedSchema.keys.toSet();
  static final _expectedSchema=_referenceSchema();
  static Map<String,String> _referenceSchema() {
    final reference=sqlite3.openInMemory();
    try {
      reference.execute(_schemaSql);
      return _describe(reference);
    } finally {
      reference.close();
    }
  }

  static void _ensureSchema(Database db,int version) {
    if (version>1) throw const FormatException('该资料库由更新版本创建');
    final objects=db.select(
        "SELECT type,name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'");
    if (objects.isNotEmpty || version!=0) {
      final names={for (final row in objects) if (row['type']=='table') row['name'] as String};
      // An old PureLive database uses follows/history/settings. In
      // particular, a room_notes table alone never identifies this store.
      if (!names.containsAll(const {'library','preferences'}) ||
          names.intersection(const {'follows','history','settings'}).isNotEmpty ||
          version==0 && !_ownedTables.containsAll(names)) {
        throw const FormatException('请选择独立的 Astra 资料目录');
      }
      final actual=_describe(db,allowed:_ownedTables);
      if (version<0 || objects.any((row)=>row['type']!='table' && _ownedTables.contains(row['name'])) ||
          actual.entries.any((e)=>_expectedSchema[e.key]!=e.value)) {
        throw const FormatException('资料库表结构不兼容，原有数据已保留');
      }
    }
    db.execute(_schemaSql);
  }

  // One synchronous list build or status pass may query thousands of rooms.
  // Share one SQLite version check across those lookups. A second RoomStore
  // can commit in the same Dart turn, so its writes expire the check early.
  // The token only requests a recheck. SQLite decides which store changed.
  static int _followWrites = 0;
  int? _checkedWrites;

  void _checkFollowIndex() {
    if (_checkedWrites == _followWrites) return;
    _observeFollowWrites();
    if (_checkedWrites == null) {
      scheduleMicrotask(() => _checkedWrites = null);
    }
    _checkedWrites = _followWrites;
  }

  // data_version advances only for other connections. total_changes()
  // also observes local updates to a title, cover, note or watch time that
  // do not change membership. Never publish a partially applied import.
  int? _lastFollowVersion;
  int _observeFollowWrites() {
    final version=_db.select('PRAGMA data_version').single['data_version'] as int;
    if (version!=_lastFollowVersion) {
      _followKeys=null; // Also drop cross-window presenter aliases.
      _lastFollowVersion=version;
    }
    return version;
  }

  @override
  Object? get followListRevision {
    if (_switchBatch!=null) return null;
    final external=_observeFollowWrites();
    final local=_db.select('SELECT total_changes() AS n').single['n'] as int;
    return (external,local);
  }

  RoomStore._(this._db);
  factory RoomStore.open(String path) {
    final db = path == ':memory:' ? sqlite3.openInMemory() : sqlite3.open(path);
    try {
      final store = RoomStore._(db);
      db.execute('PRAGMA busy_timeout=4000');
      store._write(() {
        final v = db.userVersion;
        _ensureSchema(db,v);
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
  final _switchSignals=StreamController<SwitchUpdate>.broadcast(sync:true);
  Map<SwitchInput,Set<RoomId>?>? _switchBatch;
  @override Stream<SwitchInput> get switchInputs=>switchUpdates.map((event)=>event.input);
  @override Stream<SwitchUpdate> get switchUpdates=>_switchSignals.stream;
  @override int get externalFollowVersion=>_observeFollowWrites();

  void _markInput(SwitchInput input,{RoomId? room}) {
    if (!_switchSignals.hasListener || _switchSignals.isClosed) return;
    final batch=_switchBatch;
    if (batch==null) {
      _switchSignals.add((input:input,rooms:room==null?null:Set<RoomId>.unmodifiable([room])));
    } else if (room==null) {
      batch[input]=null;
    } else {
      // A full invalidation takes precedence over all individual changes.
      batch.putIfAbsent(input,()=><RoomId>{})?.add(room);
    }
  }

  // Not a preference. Backup, profile imports and LAN handoff must never
  // clear the local budget or transfer usage to a different installation.
  @override
  ({int total, bool applied}) adjustTranslationUsage(
    int day, int delta, {int exclusiveLimit = 0}
  ) {
    final date = DateTime.utc(day ~/ 10000, day ~/ 100 % 100, day % 100);
    int stamp(DateTime d) => d.year * 10000 + d.month * 100 + d.day;
    if (stamp(date) != day || exclusiveLimit < 0) {
      throw const FormatException('翻译用量参数无效');
    }
    const maxUnits = 9007199254740991;
    int readTotal() {
      final row = _db.select('SELECT units FROM translation_daily WHERE day=?', [day]).firstOrNull;
      if (row == null) return 0;
      final value = row['units'];
      if (value is! int || value < 0 || value > maxUnits) {
        throw const FormatException('翻译用量记录无效');
      }
      return value;
    }
    if (delta == 0) return (total: readTotal(), applied: true);
    late ({int total, bool applied}) result;
    _write(() {
      final old = readTotal();
      if (delta < -old || delta > maxUnits - old) {
        throw const FormatException('翻译用量变更超出范围');
      }
      final total = old + delta;
      if (delta > 0 && exclusiveLimit > 0 && total >= exclusiveLimit) {
        result = (total: old, applied: false);
        return;
      }
      _db.execute('INSERT OR REPLACE INTO translation_daily(day,units) VALUES(?,?)',
          [day, total]);
      if (old == 0) {
        _db.execute('DELETE FROM translation_daily WHERE day<?',
            [stamp(date.subtract(const Duration(days: 7)))]);
      }
      result = (total: total, applied: true);
    });
    return result;
  }

  void _selectionUpdated() {
    _followWrites++;
    _markInput(SwitchInput.follows);
    selectionChanged?.call();
  }

  void close() {
    _channelIndex=null;
    unawaited(_switchSignals.close());
    _db.close();
  }

  void _write(void Function() run) {
    _db.execute('BEGIN IMMEDIATE');
    final changes=<SwitchInput,Set<RoomId>?>{};
    _switchBatch=changes;
    try {
      run();
      _db.execute('COMMIT');
    } catch (_) {
      _followKeys=null;
      _channelIndex=null;
      _db.execute('ROLLBACK');
      rethrow;
    } finally {
      _switchBatch=null;
    }
    // Dispatch only committed state. Consumers may read the queue immediately
    // to distinguish a remove followed by a re-add in the same event loop.
    for (final entry in changes.entries) {
      final rooms=entry.value;
      _switchSignals.add((input:entry.key,rooms:rooms==null?null:Set<RoomId>.unmodifiable(rooms)));
    }
  }

  // Only local library rows carry these fields. Room.toJson, portable
  // exports and Room.read on externally supplied data never transfer it.
  static String _localRoomData(Room room,{Room? previous,bool history=false}) {
    final data=room.toJson(history:history)..addAll(room.localObservation);
    // A viewing choice belongs only to this local history card. Keep
    // favourites, channel refreshes and exported room references independent.
    final show=room.timeshift;
    if (history && room.id.source=='iptv' && show!=null) {
      data['_iptvSlot']=show.slotUs;
      data['_iptvTitle']=String.fromCharCodes(show.name.runes.take(256));
    }
    if (room.id.source=='xiaohongshu' && RedLiveLink.valid(room.id.value) &&
        RedLiveLink.presenter(room.userId).isNotEmpty &&
        (room.broadcastId.isEmpty || RedLiveLink.successor(room).isNotEmpty) &&
        (room.redHostVerified || previous!=null && previous.redHostVerified &&
          previous.id==room.id && previous.userId==RedLiveLink.presenter(room.userId) &&
          previous.broadcastId==room.broadcastId)) {
      data['_checkedRedHost']=true;
    }
    return jsonEncode(data);
  }

  static Room _localRoom(String raw,{int? libraryTimeMs}) {
    final data=jsonDecode(raw) as Json;
    final room=Room.read(data,libraryTimeMs:libraryTimeMs,localSnapshot:true,
        redHostVerified:data['_checkedRedHost']==true);
    final slot=room.id.source=='iptv'?_historySlot(data):null;
    return slot==null?room:room.atProgramme(slot);
  }

  static Programme? _historySlot(Json data) {
    final name=data['_iptvTitle'];
    return Programme.readSlot(data['_iptvSlot'],name:name is String?name:'');
  }

  static bool _acceptRedUpdate(Room previous,Room fresh) =>
      previous.id.source!='xiaohongshu' || !previous.redHostVerified ||
      previous.userId==RedLiveLink.presenter(fresh.userId) &&
          (fresh.redHostVerified || fresh.broadcastId==previous.broadcastId);

  List<Room> _list(String kind) => _db
      .select('SELECT data,at FROM library WHERE kind=? ORDER BY seq DESC', [kind])
      .map((r) => _localRoom(r['data'] as String,
          libraryTimeMs:r['at'] is int?r['at'] as int:0))
      .toList(growable: false);
  @override
  List<Room> get favorites => _list('follow');
  @override
  int countFor(StoredShelf shelf) => _db.select(
      'SELECT count(*) AS total FROM library WHERE kind=?',[shelf.name]).single['total'] as int;

  @override
  Iterable<String> orderedKeys(StoredShelf shelf) => _db.select(
      'SELECT identity FROM library WHERE kind=? ORDER BY seq DESC',[shelf.name])
      .map((row)=>row['identity'] as String);

  @override
  Room? roomByKey(StoredShelf shelf,String key) {
    final row=_db.select(
        'SELECT data,at FROM library WHERE kind=? AND identity=?',[shelf.name,key]).firstOrNull;
    return row==null?null:_indexedRoom(key,row['data'],row['at']);
  }

  // Reject malformed or mismatched records without making adjacent valid
  // stations unusable. These reads never rewrite the original library.
  static Room? _indexedRoom(String key,Object? raw,Object? at) {
    if (raw is! String) return null;
    try {
      final room=_localRoom(raw,libraryTimeMs:at is int?at:0);
      return room.id.key==key?room:null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  // The stored broadcast is a hint for narrowing the query, never evidence
  // to start playback. Room.read remains authoritative for legacy records.
  bool _canReadBroadcast=true;
  static const _liveHint=r'''CASE WHEN json_valid(data) THEN
    coalesce(json_extract(data,'$.broadcast'),'') NOT IN ('offline','replay','unknown')
  ELSE 0 END''';

  T _broadcastQuery<T>(T Function(String hint) query) {
    if (_canReadBroadcast) {
      try {
        return query(_liveHint);
      } on SqliteException catch (error) {
        if (!error.message.toLowerCase().contains('no such function')) rethrow;
        _canReadBroadcast=false;
      }
    }
    return query('1');
  }

  @override
  List<Room> liveRows({RoomId? anchor}) => _broadcastQuery((hint)=>_db.select(
      "SELECT identity,data,at FROM library WHERE kind='follow' AND (identity=? OR $hint) ORDER BY seq DESC",
      [anchor?.key])
      .map((row)=>_indexedRoom(row['identity'] as String,row['data'],row['at']))
      .whereType<Room>()
      .where((room)=>room.id==anchor || room.status==Broadcast.live)
      .toList(growable:false));

  @override
  Room? findAdjacentFollow(RoomId anchor,{required bool forward,required bool liveOnly,
      required bool Function(Room) accept}) {
    final row=_db.select("SELECT seq,rowid,data,at FROM library WHERE kind='follow' AND identity=?",
        [anchor.key]).firstOrNull;
    final saved=row==null?null:_indexedRoom(anchor.key,row['data'],row['at']);
    final direction=forward?'DESC':'ASC';
    // Match the library_order index, including the implicit rowid tie-break.
    // Seek once on either side of the anchor; never materialize all live rows.
    Room? scan(String range,List<Object?> args,String hint) {
      final query=_db.prepare("SELECT identity,data,at FROM library WHERE kind='follow' "
          "$range AND $hint ORDER BY seq $direction,rowid $direction");
      try {
        final rows=query.selectCursor(args);
        while (rows.moveNext()) {
          final item=rows.current;
          final room=_indexedRoom(item['identity'] as String,item['data'],item['at']);
          if (room!=null && (!liveOnly || room.status==Broadcast.live) && accept(room)) return room;
        }
        return null;
      } finally {
        query.close();
      }
    }
    Room? search(String hint) {
      if (row==null || saved==null || !liveOnly && !accept(saved)) return scan('',const [],hint);
      final pivot=[row['seq'],row['rowid']];
      return scan("AND (seq,rowid) ${forward?'<':'>'} (?,?)",pivot,hint) ??
          scan("AND (seq,rowid) ${forward?'>':'<'} (?,?)",pivot,hint);
    }
    return liveOnly?_broadcastQuery(search):search('1');
  }

  @override
  List<Room> get history => _list('history');
  // Resolve an old LiveMe /v/ link against local observations only. Do
  // not load unrelated platforms, reuse imported video hints or select
  // the first matching creator. The provider checks the complete set.
  Iterable<Room> liveMeObservations() sync* {
    final rows=_db.select("SELECT identity,data,at FROM library "
        "WHERE kind IN ('follow','history') AND identity GLOB 'liveme:*'");
    for (final row in rows) {
      final raw=row['data'];
      if (raw is! String || !raw.contains('"_observedStream"')) continue;
      final Room room;
      try {
        room=_localRoom(raw,libraryTimeMs:row['at'] is int?row['at'] as int:0);
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
      if (room.id.source=='liveme' && room.id.key==row['identity'] &&
          room.libraryTimeMs!=null && room.liveOccurrence.isNotEmpty) yield room;
    }
  }

  void _save(String kind, Room room, {bool keep = false, int? at}) {
    if (kind=='follow' && room.id.source=='xiaohongshu' && !RedLiveLink.valid(room.id.value)) {
      throw const FormatException('房间标识格式无效');
    }
    if (kind == 'follow') _followKeys = null;
    _db.execute(
      'INSERT INTO library(kind,identity,data,seq,at) VALUES (?,?,?,(SELECT coalesce(max(seq),0)+1 FROM library WHERE kind=?),?) ON CONFLICT(kind,identity) DO ' +
          (keep
              ? 'NOTHING'
              : 'UPDATE SET data=excluded.data,seq=excluded.seq,at=excluded.at'),
      [kind, room.id.key, _localRoomData(room,history:kind=='history'), kind, at],
    );
  }

  void Function()? selectionChanged;

  // Apply the same rule as removing the final alert tag. Removing one
  // subscription must never silently turn on alerts for all subscriptions.
  static ({List<String> rooms,int removed,bool empty}) _remainingAlerts(
      List raw,Object? tags,bool Function(String) keeps) {
    final rooms=raw.whereType<String>().where(keeps).toList();
    return (rooms:rooms,removed:raw.length-rooms.length,
        empty:rooms.isEmpty && (tags is! List || tags.isEmpty));
  }

  void _trimAlertSelection({Set<String>? removed}) {
    final raw=preference('liveAlertRoomKeys');
    if (raw is! List || raw.isEmpty) return;
    final remaining=removed==null?
        _db.select("SELECT identity FROM library WHERE kind='follow'")
          .map((row)=>row['identity'] as String).toSet():null;
    final next=_remainingAlerts(raw,preference('liveAlertTagIds'),
        (id)=>remaining!=null?remaining.contains(id):!removed!.contains(id));
    if (next.removed==0) return;
    setPreference('liveAlertRoomKeys',next.rooms);
    if (next.empty) {
      setPreference('liveAlertEnabled',false);
    }
  }

  RedFollowIndex? _redIndex;
  RedFollowIndex _readRedFollows() {
    final rows=_db.select("SELECT identity,data FROM library WHERE kind='follow' AND identity GLOB 'xiaohongshu:*'");
    final result=RedFollowIndex(const []);
    for (final row in rows) {
      final room=_localRoom(row['data'] as String);
      if (room.id.key==row['identity']) result.add(room);
    }
    return result;
  }
  @override
  Room? redFollow(Room room) {
    _checkFollowIndex();
    return (_redIndex ??= _readRedFollows()).match(room);
  }

  Set<String>? _cachedFollowKeys;
  Set<String>? get _followKeys=>_cachedFollowKeys;
  set _followKeys(Set<String>? value) {
    _cachedFollowKeys=value;
    if (value==null) _redIndex=null;
  }
  @override
  bool follows(RoomId id) {
    _checkFollowIndex();
    return (_followKeys ??= _db
        .select("SELECT identity FROM library WHERE kind='follow'")
        .map((row) => row['identity'] as String)
        .toSet()).contains(id.key);
  }
  @override
  void favorite(Room room, bool value) {
    _followKeys = null;
    if (value) {
      void insert()=>_save('follow',currentChannel(room),keep:true,at:DateTime.now().millisecondsSinceEpoch);
      if (room.id.source=='xiaohongshu') {
        _write(() {
          if (!_readRedFollows().contains(room)) insert();
        });
      } else if (room.id.source=='iptv') {
        _write(insert);
      } else {
        insert();
      }
    } else {
      _write(() {
        _db.execute("DELETE FROM library WHERE kind='follow' AND identity=?",[room.id.key]);
        _trimAlertSelection(removed:{room.id.key});
      });
    }
    _selectionUpdated();
  }

  // Called under the write lock. Resolve additions in user order before
  // reversing the list for insertion, including follow-and-tag requests.
  List<Room> _newFollows(Iterable<Room> rooms,{Map<String,String>? aliases}) {
    final selected=<Room>[];
    final positions=<String,List<int>>{};
    RedFollowIndex? red;
    for (final room in rooms) {
      if (room.id.source=='xiaohongshu') {
        final index=red??=_readRedFollows();
        if (index.contains(room)) {
          if (aliases!=null) {
            final saved=index.match(room);
            if (saved==null) throw const FormatException('记录已变化，请重新确认');
            aliases[room.id.key]=saved.id.key;
          }
          continue;
        }
        index.add(room);
      }
      if (room.id.source=='iptv' && room.playlist.isNotEmpty) {
        (positions[room.playlist]??=<int>[]).add(selected.length);
      }
      selected.add(room);
    }
    // A mixed selection can alternate between lists. Read each list once
    // under the write lock, retaining the user's original order.
    for (final entry in positions.entries) {
      final stations=_stations(entry.key);
      for (final i in entry.value) {
        selected[i]=stations.resolve(selected[i]);
      }
    }
    return selected;
  }

  @override
  int writeFollowing(Iterable<Room> rooms,{required bool remove,bool requireAll=false}) {
    final wanted={for(final room in rooms) room.id.key:room};
    int count=0;
    try {
      _write((){
        final existing=_db.select("SELECT identity FROM library WHERE kind='follow'")
          .map((r)=>r['identity'] as String).toSet();
        // Removal always names an exact key selected by the caller.
        final selected=wanted.values.where((r)=>existing.contains(r.id.key)==remove);
        final changes=remove?selected.toList():_newFollows(selected);
        if (requireAll && changes.length!=wanted.length) throw const FollowSelectionChanged();
        final timestamp=DateTime.now().millisecondsSinceEpoch;
        for(final room in changes.reversed) {
          if(remove) {
            _db.execute("DELETE FROM library WHERE kind='follow' AND identity=?",[room.id.key]);
          } else {
            _save('follow',room,keep:true,at:timestamp);
          }
          count++;
        }
        if (remove && count>0) _trimAlertSelection(removed:wanted.keys.toSet());
      });
      _followKeys=null;
      if (count>0) {
        // A failing UI listener must not turn an already committed batch
        // into "rolled back" in the confirmation page.
        try { _selectionUpdated(); } catch (_) { /* Reload on next read. */ }
      }
      return count;
    } finally {
      _followKeys=null;
    }
  }

  @override
  void commitRefresh(void Function() apply)=>_write(apply);

  Iterable<({Room room,String data,Object? added})> _followSnapshot(Set<String>? keys) sync* {
    if (keys!=null && keys.isEmpty) return;
    const select="SELECT identity,data,at FROM library WHERE kind='follow'";
    const order=' ORDER BY seq DESC';
    // Keep a single ordered snapshot even for a page above SQLite's bind
    // limit. Only a full request needs every serialized room on the Dart heap.
    final ResultSet rows;
    if (keys==null) {
      rows=_db.select(select+order);
    } else if (keys.length<=400) {
      rows=_db.select(select+' AND identity IN ('+List.filled(keys.length,'?').join(',')+')'+order,keys.toList());
    } else {
      rows=_largeSelection(select,order,keys);
    }
    for (final row in rows) {
      final identity=row['identity'],data=row['data'],added=row['at'];
      if (identity is! String || data is! String || keys!=null && !keys.contains(identity)) continue;
      final room=_indexedRoom(identity,data,added);
      if (room!=null) yield (room:room,data:data,added:added);
    }
  }

  bool _jsonRows=true;
  ResultSet _largeSelection(String select,String order,Set<String> keys) {
    if (_jsonRows) {
      try {
        return _db.select(select+' AND identity IN (SELECT value FROM json_each(?))'+order,
            [jsonEncode(keys.toList(growable:false))]);
      } on SqliteException catch (error) {
        final cause=error.message.toLowerCase();
        if (!cause.contains('no such table: json_each') && !cause.contains('no such function: json_each')) rethrow;
        _jsonRows=false;
      }
    }
    // Compatibility for SQLite builds without JSON1. The iterator still
    // checks membership before reading a single room's metadata.
    return _db.select(select+order);
  }

  @override
  Iterable<Room> selectedFollows(Set<String> keys)=>_followSnapshot(keys).map((entry)=>entry.room);

  @override
  Iterable<Room> followsForEvents(Set<String> hashes) sync* {
    if (hashes.isEmpty) return;
    final keys=<String>{};
    for (final id in orderedKeys(StoredShelf.follow)) {
      if (hashes.contains(sha256.convert(utf8.encode(id)).toString())) keys.add(id);
      if (keys.length==hashes.length) break;
    }
    yield* selectedFollows(keys);
  }

  @override
  Iterable<FollowRead> readForRefresh(Set<RoomId>? only) sync* {
    // A new scan may run without a mounted follow tab. Refresh membership
    // once for the pass, not once for each scheduling predicate.
    _observeFollowWrites();
    final keys=only?.map((id)=>id.key).toSet();
    for (final entry in _followSnapshot(keys)) {
      final room=entry.room,identity=room.id.key,data=entry.data,added=entry.added;
      bool apply(Room fresh) {
        if (fresh.id!=room.id || fresh.lookupHint || fresh.status==Broadcast.unknown) return false;
        if (!_acceptRedUpdate(room,fresh)) return false;
        // A now-unfollowed room, new subscription or newer observation wins.
        // Do not compare seq: dragging a card shouldn't lose its update.
        final replacement=_localRoomData(fresh,previous:room);
        if (replacement==data) {
          // An unchanged observation is useful for schedules and alerts.
          // Verify its origin without invalidating all list projections.
          return _db.select("SELECT 1 FROM library WHERE kind='follow' AND identity=? AND at IS ? AND data=?",
              [identity,added,data]).isNotEmpty;
        }
        _db.execute("UPDATE library SET data=? WHERE kind='follow' AND identity=? AND at IS ? AND data=?",
            [replacement,identity,added,data]);
        final applied=_db.select('SELECT changes() AS changed').single['changed']==1;
        if (applied && room.id.source=='xiaohongshu') {
          _redIndex=null;
          _followWrites++;
        }
        if (applied && (room.status!=fresh.status || room.liveOccurrence!=fresh.liveOccurrence ||
            room.listingNotice!=fresh.listingNotice)) _markInput(SwitchInput.follows,room:room.id);
        return applied;
      }
      yield (room:room,apply:apply);
    }
  }

  @override
  void refreshRoom(Room room) {
    if (room.id.source=='iptv') {
      _write(()=>_refreshSnapshot(currentChannel(room)));
    } else {
      _refreshSnapshot(room);
    }
  }

  void _refreshSnapshot(Room room) {
    Room? previous;
    if (room.id.source=='xiaohongshu') {
      final row=_db.select("SELECT data FROM library WHERE kind='follow' AND identity=?",
          [room.id.key]).firstOrNull;
      if (row==null) return;
      previous=_localRoom(row['data'] as String);
      if (!_acceptRedUpdate(previous,room)) return;
      _redIndex=null;
      _followWrites++;
    }
    _db.execute("UPDATE library SET data=? WHERE kind='follow' AND identity=?",
        [_localRoomData(room,previous:previous),room.id.key]);
    if (_switchSignals.hasListener && follows(room.id)) _markInput(SwitchInput.follows,room:room.id);
  }
  @override
  void watched(Room visited, DateTime at) {
    _write(() {
      final room=currentChannel(visited);
      _retireDouyuCard(room.id.key);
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
      _refreshSnapshot(room);
    });
  }

  @override
  void clearHistory() => _write(() {
    _db.execute("DELETE FROM library WHERE kind IN ('history','douyuReplay')");
    _db.execute('DELETE FROM watch_journal');
  });
  @override
  Object? preference(String key) {
    final r = _db.select('SELECT data FROM preferences WHERE name=?', [key]);
    return r.isEmpty ? null : jsonDecode(r.first['data'] as String);
  }

  @override
  Json readPreferences(Set<String> keys) {
    if(keys.isEmpty) return {};
    final marks=List.filled(keys.length,'?').join(',');
    final rows=_db.select('SELECT name,data FROM preferences WHERE name IN ($marks)',keys.toList());
    return {
      for(final key in keys) key:null,
      for(final row in rows) row['name'] as String:jsonDecode(row['data'] as String),
    };
  }

  late bool _jsonProjection=sqlite3.version.versionNumber>=3038000;
  static final _simpleMember=RegExp(r'^[a-zA-Z0-9:_.@/-]+$');

  @override
  RoomSetting? roomSetting(String field,String key) {
    // Use a bound, quoted member path, including for IDs with dots. Keep
    // unusual keys and older SQLite builds on the original Dart reader.
    if (_jsonProjection && _simpleMember.hasMatch(key)) {
      // Strings require the legacy decoder. Only orientation overrides need
      // the original full-map size check on reads of native JSON objects.
      final sizeGuard=field=='portraitRoomOverrides'
          ? "WHEN EXISTS(SELECT 1 FROM json_each(data) LIMIT 1 OFFSET 16384) THEN 2 "
          : '';
      final guard="CASE WHEN json_type(data)='text' THEN 1 ${sizeGuard}ELSE 0 END";
      try {
        final row=_db.select('SELECT data -> ? AS entry,$guard AS legacy FROM preferences WHERE name=?',
            [r'$."'+key+'"',field]).firstOrNull;
        if (row==null || row['legacy']==2) return null;
        if (row['legacy']==0) {
          final raw=row['entry'];
          return raw is String?(value:jsonDecode(raw),):null;
        }
      } on SqliteException catch (error) {
        final message=error.message.toLowerCase();
        if (!message.contains('no such function') && !message.contains('no such table: json_each')) rethrow;
        _jsonProjection=false;
      }
    }
    return roomSettingFromMap(preference(field),field,key);
  }

  @override
  bool replacePreferences(Json expected,Json updates) {
    var committed=false;
    _write(() {
      for (final row in expected.entries) {
        if (jsonEncode(preference(row.key))!=jsonEncode(row.value)) return;
      }
      updates.forEach(setPreference);
      committed=true;
    });
    return committed;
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
  void setPreference(String key, Object? value) {
    _db.execute('INSERT OR REPLACE INTO preferences VALUES(?,?)',[key,jsonEncode(value)]);
    if(key=='enableLocalLog') _resetDiagnosticWindow(value==true);
    if (key=='savedRoomQueue') {
      _markInput(SwitchInput.queue);
    } else if (const {'autoSwitchFallback','autoSwitchLiveFollows','autoSwitchCandidateLimit',
        'autoSwitchProbeAllFollows',RoomOrdering.key,'savedAreas'}.contains(key)) {
      _markInput(SwitchInput.preferences);
    }
  }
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
    _write(() {
      final existing=TagDirectory.read(preference(TagDirectory.key));
      for(final entry in created.entries) { existing.putIfAbsent(entry.key,()=>entry.value); }
      if(existing.length>10000) throw const FormatException('标签数量超过上限');
      final timestamp=DateTime.now().millisecondsSinceEpoch;
      final aliases=<String,String>{};
      final selected=follow.where((r)=>ids.contains(r.id.key));
      for(final room in _newFollows(selected,aliases:aliases).reversed) {
        _save('follow',room,keep:true,at:timestamp);
      }
      final targets=aliases.isEmpty?ids:{for(final id in ids) aliases[id]??id};
      if(created.isNotEmpty) setPreference(TagDirectory.key,TagDirectory.encode(existing));
      for(final tag in {...add,...remove}) {
        if(tag.trim().isEmpty || tag.length>80 || tag.contains('\u0000')) throw const FormatException('标签名无效');
        for(final id in targets) {
          _db.execute(remove.contains(tag)?'DELETE FROM room_labels WHERE identity=? AND tag=?':
              'INSERT OR IGNORE INTO room_labels(identity,tag) VALUES(?,?)',[id,tag]);
        }
      }
    });
    try { _selectionUpdated(); } catch (_) { /* Tags have committed. */ }
  }

  @override
  void commitTag({required String? previous,required String? next,
      required Json settings,Set<String> add=const {},Set<String> remove=const {}}) {
    if(next!=null && (next.trim().isEmpty || next.length>80 || next.contains('\u0000'))) {
      throw const FormatException('标签名称无效');
    }
    _write(() {
      if(previous!=null && previous!=next) {
        // A schedule may have fired (or a second window may have changed
        // its targets) while the tag editor prepared the related settings.
        final revision=preference('follow.refresh.generation');
        if (settings['follow.refresh.generation']!=(revision is int && revision>=0?revision+1:1)) {
          throw const Failure(Problem.cancelled,'刷新计划已更新，请重新打开');
        }
        final generation=preference('watchAgendaGeneration');
        final proposed=settings['watchAgendaGeneration'];
        if(proposed!=null ? proposed!=(generation is int && generation>=0?generation+1:1) :
            preference('watchAgenda') is List) {
          throw const Failure(Problem.cancelled,'观看计划已更新，请重新打开标签后保存');
        }
        for (final key in const [WallRule.mobileKey,WallRule.tvKey]) {
          final mapped=WallRule.remapTag(preference(key),previous,next);
          if (mapped!=null) setPreference(key,mapped);
        }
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
    _selectionUpdated();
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
    _selectionUpdated();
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
          var checked=false;
          for(final key in ['recent','followed']) {
            final raw=row[key];
            if(raw is! String) continue;
            try {
              final fresh=_localRoom(raw);
              if(fresh.id!=stored.id) continue;
              if (fresh.id.source=='xiaohongshu') {
                data..remove('userId')..remove('broadcastId');
                checked=fresh.redHostVerified;
              }
              data.addAll(fresh.toJson()..remove('link'));
            } on FormatException { continue; }
          }
          return Room.read(data,redHostVerified:checked);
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
    if (left!=null && left==right) return;
    List<Room> side(Room selected,String? id) {
      if (id==null) return [selected];
      return [
        for (final row in _db.select('SELECT identity,room FROM room_groups WHERE grp=? ORDER BY rowid',[id]))
          row['identity']==selected.id.key ? selected : Room.read(jsonDecode(row['room'] as String) as Json),
      ];
    }
    _writeAssociation([...side(source,left),...side(other,right)],[?left,?right]);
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
      "SELECT COUNT(*) AS visits,MAX(at) AS last,"
      "(SELECT at FROM library WHERE kind='history' AND identity=?) AS seen "
      "FROM watch_journal WHERE identity=?",
      [id.key,id.key],
    ).first;
    final saved=row['seen'] as int?, event=row['last'] as int?;
    final at=saved!=null && (event==null || saved>event) ? saved : event;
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
  _StationSnapshot? _channelIndex;
  void _forgetChannels(String id) {
    if (_channelIndex?.playlist==id) _channelIndex=null;
  }

  _StationSnapshot _stations(String id) {
    // Other connections can restore a list without changing its feed time.
    // Local edits invalidate just this list before leaving the transaction.
    final version=_db.select('PRAGMA data_version').single['data_version'] as int;
    final cached=_channelIndex;
    if (cached!=null && cached.playlist==id && cached.version==version) return cached;
    final row=_db.select('SELECT data FROM playlists WHERE id=?',[id]).firstOrNull;
    final rows=row==null ? const <Room>[] : (jsonDecode(row['data'] as String) as List)
        .cast<Json>().map(Room.read).toList(growable:false);
    return _channelIndex=_StationSnapshot(id,version,rows);
  }

  List<Room> channels(String id,{bool includeHidden = false}) =>
      _stations(id).rows.where((room)=>includeHidden || !room.station.hidden).toList();

  // A player, queue or history entry can outlive the subscription snapshot.
  // Resolve by both identifiers in the owning list, including hidden stations.
  // The selected programme belongs to the visit, never to the saved channel.
  Room currentChannel(Room room) {
    if (room.id.source!='iptv' || room.playlist.isEmpty) return room;
    return _stations(room.playlist).resolve(room);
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
      _forgetChannels(id);
    });
  }

  List<Room> _retainStations(String id,List<Room> fresh) {
    final previous=channels(id,includeHidden:true);
    if (previous.isEmpty) return fresh;
    final matches=_StationRefresh.match(previous,fresh);
    final reserved=previous.map((r)=>r.id.value).toSet();
    final known=<String>{};
    final visits=<String,Programme>{};
    for (final entry in _db.select(
        "SELECT identity, CASE WHEN kind='history' THEN data END AS visit "
        "FROM library WHERE identity GLOB 'iptv:*'")) {
      final key=entry['identity'] as String;
      known.add(key);
      final raw=entry['visit'];
      if (raw is! String || !raw.contains('"_iptvSlot"')) continue;
      try {
        final data=jsonDecode(raw);
        if (data is Json) {
          final slot=_historySlot(data);
          if (slot!=null) visits[key]=slot;
        }
      } on FormatException {continue;}
    }
    final retained=<Room>[];
    final used=<RoomId>{};
    for (final (index,row) in fresh.indexed) {
      final old=matches[index];
      if (old==null) {
        // The first of two variants may previously have owned an address
        // key which now belongs to the other group. Never reuse that id.
        var key=row.id.value;
        int suffix=0;
        while (!reserved.add(key)) {
          key=TvTransfer._hash([id,row.id.value,row.group,++suffix]);
        }
        retained.add(key==row.id.value?row:_StationRefresh.assign(row,key));
        continue;
      }
      used.add(old.id);
      if (!old.station.autoUpdate) {
        retained.add(old);
        continue;
      }
      final next=_StationRefresh.assign(row,old.id.value,saved:old.station);
      retained.add(next);
      if (known.contains(old.id.key)) {
        final updated=jsonEncode(next.toJson());
        final slot=visits[old.id.key];
        final visit=slot==null?updated:_localRoomData(next.atProgramme(slot),history:true);
        _db.execute("UPDATE library SET data=CASE WHEN kind='history' THEN ? ELSE ? END "
            "WHERE identity=? AND data IS NOT CASE WHEN kind='history' THEN ? ELSE ? END",
            [visit,updated,old.id.key,visit,updated]);
      }
    }
    for (final old in previous) {
      if (!old.station.autoUpdate && !used.contains(old.id)) retained.add(old);
    }
    return retained;
  }

  // Two updates in one millisecond still need distinct revisions. Avoid
  // propagating an arbitrary future timestamp from an old imported archive.
  static int _nextSourceTime(Object? previous,int now)=>
      previous is int && previous>=now && previous-now<60000 ? previous+1 : now;

  bool savePlaylist(
    String id,
    String label,
    List<Room> rooms, {
    bool activate = true,
    Uri? subscription,
    String? inputFormat,
    bool? automatic,
    bool Function()? current,
  }) {
    if (rooms.isEmpty) throw const FormatException('未解析到有效频道');
    var changed=false;
    _write(() {
      if (current!=null && !current()) throw const FormatException('同步设置已更改，请重新打开');
      final wasRemote=preference('feed.'+id) is String;
      final selected=preference('playlist');
      final before=preference('feedTime.'+id);
      final items=_retainStations(id,rooms);
      if (items.length>50000) throw const FormatException('频道数量过多');
      _db.execute(
        'INSERT INTO playlists VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET label=excluded.label,data=excluded.data '
        'WHERE playlists.label IS NOT excluded.label OR playlists.data IS NOT excluded.data',
        [id,label,jsonEncode(items.map((r)=>r.toJson()).toList())],
      );
      changed=_db.select('SELECT changes() AS n').single['n']!=0 ||
          wasRemote!=(subscription!=null);
      if (changed) _forgetChannels(id);
      setPreference('feed.' + id, subscription?.toString());
      if (inputFormat!=null) setPreference('feedFormat.'+id,inputFormat);
      final stamp=DateTime.now().millisecondsSinceEpoch;
      setPreference('feedTime.'+id,_nextSourceTime(before,stamp));
      if (automatic!=null) setPreference('sync.'+id,automatic);
      if (id=='builtin-cn') setPreference('builtinRemoved',false);
      if (selected!=id && (activate || !playlists.containsKey(selected))) {
        setPreference('playlist',id);
        changed=true;
      }
    });
    return changed;
  }

  void deletePlaylist(String id,{bool Function()? current})=>_write((){
    if (current!=null && !current()) throw const Failure(Problem.cancelled,'同步设置已更改，请重新打开');
    _removePlaylist(id);
  });

  void _removePlaylist(String id) {
    _dropGuideRefs(id);
    final unbind = _db.prepare('DELETE FROM guide_bindings WHERE room=?');
    final drop = _db.prepare('DELETE FROM guide_map WHERE room=?');
    try {
      for (final room in channels(id,includeHidden:true)) {
        drop.execute([room.id.key]);
        unbind.execute([room.id.key]);
      }
    } finally {
      drop.close();
      unbind.close();
    }
    for (final key in [
      'guideCount.',
      'guideTime.',
      'feed.',
      'feedTime.',
      'feedFormat.',
      'sync.',
      'selectedGuide.',
    ]) {
      _db.execute('DELETE FROM preferences WHERE name=?', [key + id]);
    }
    if (id == 'builtin-cn') setPreference('builtinRemoved', true);
    if (preference('iptvPopularPlaylist')==id) setPreference('iptvPopularPlaylist','');
    _db.execute('DELETE FROM playlists WHERE id=?', [id]);
    _forgetChannels(id);
    _db.execute('DELETE FROM guide WHERE scope=?', [id]);
    _db.execute('DELETE FROM guide_names WHERE scope=?', [id]);
    if (preference('playlist') == id)
      setPreference('playlist', playlists.keys.firstOrNull);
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

  void removeGuide(String scope,{bool Function()? current}) {
    _write(() {
      if (current!=null && !current()) throw const Failure(Problem.cancelled,'同步设置已更改，请重新打开');
      if (!importedGuides.containsKey(scope)) return;
      _db.execute('DELETE FROM guide_map WHERE name IN (SELECT name FROM guide WHERE scope=?)',[scope]);
      _db.execute('DELETE FROM guide WHERE scope=?',[scope]);
      _db.execute('DELETE FROM guide_names WHERE scope=?',[scope]);
      _dropGuideRefs(scope);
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
      {String? newLabel,Uri? feed,bool local=false,bool Function()? current}) {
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
        canonical:ids,current:current,external:(){
          for (final entry in ids.entries) {
            final old=existing[entry.key];
            if (old!=null && old!=entry.value) {
              _db.execute('UPDATE guide_map SET name=? WHERE name=?',[entry.value,old]);
            }
          }
          final updated=RoomStore._nextSourceTime(guideRevision(scope)?.updated,DateTime.now().millisecondsSinceEpoch);
          _db.execute('INSERT INTO imported_guides(scope,name,feed,updated) VALUES(?,?,?,?) '
              'ON CONFLICT(scope) DO UPDATE SET name=excluded.name,updated=excluded.updated,'
              'feed=CASE WHEN ?=1 THEN NULL ELSE COALESCE(excluded.feed,imported_guides.feed) END',
              [scope,label,feed?.toString(),updated,local?1:0]);
          if (local) setPreference('guideSync.'+scope,false);
          final all=importedGuides;
          _setSource(_defaultSource(all),all);
        });
  }

  void replaceGuide(
    String scope,
    Map<String, String> schedules,
    Map<String, String> names,
    int count,{Map<String,String> canonical=const {},void Function()? external,bool Function()? current}
  ) {
    if (count < 1 || schedules.isEmpty) throw const FormatException('节目单为空');
    _write(() {
      if (current!=null && !current()) throw const Failure(Problem.cancelled,'同步设置已更改，请重新打开');
      final previous=preference('guideTime.'+scope);
      external?.call();
      _indexGuide(scope,canonical);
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
      if(scope=='shared')setPreference('guideRemoved.shared',false);
      setPreference('guideCount.' + scope, count);
      setPreference(
        'guideTime.' + scope,
        RoomStore._nextSourceTime(previous,DateTime.now().millisecondsSinceEpoch),
      );
    });
  }

  List<String> guideIds(String scope) => _db
      .select('SELECT name FROM guide WHERE scope=? ORDER BY name', [scope])
      .map((v) => v['name'] as String)
      .toList();
  void setMapping(RoomId id, String? name,{String playlist='shared'}) {
    _write(() {
      _db.execute('DELETE FROM guide_bindings WHERE room=?',[id.key]);
      _db.execute('DELETE FROM guide_map WHERE room=?',[id.key]);
      if (name==null || name.isEmpty) return;
      final ref=_resolveName(playlist,name);
      if (ref!=null) {
        _putGuideRef(id.key,ref);
      } else {
        _db.execute('INSERT INTO guide_map VALUES(?,?)',[id.key,name]);
      }
    });
  }

  List<Programme> guideRows(String scope, Room channel, List<String> aliases) =>
      this._stationProgrammes(scope,channel,aliases);
}

final class WebSockets with _GuestMessaging implements Sockets, ProtocolSockets {
  WebSockets({this.settings,this.plainUserAgent=false});
  final bool plainUserAgent;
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
    // A dedicated dart:io client can prepend its own UA to the site's
    // supplied value. The optional chat profile changes only this client.
    if (plainUserAgent) client.userAgent=null;
    WebSocket? acquired;
    try {
      final dial=WebSocket.connect(
        url.toString(),customClient:client,
        protocols:protocols.isEmpty ? null : protocols,
        headers:headers,
      );
      final socket=await dial.timeout(const Duration(seconds:10),onTimeout:() {
        // The upgrade may detach just as the HTTP client is closed.
        dial.then<void>((lateSocket) async { await lateSocket.close(); }).ignore();
        throw TimeoutException('弹幕连接超时');
      });
      acquired=socket;
      settings?.recordEvent(SystemEvent.chat);
      return _Connection(socket,url==Uri.parse('wss://irc-ws.chat.twitch.tv/'));
    } catch (_) {
      if (acquired!=null) acquired.close().ignore();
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

class _Connection implements MessageDuplex {
  @override
  void sendText(String text) => _socket.add(text);

  _Connection(this._socket,this.twitchIrc) {
    _socket.pingInterval=const Duration(seconds:35);
  }
  Future<void>? _closing;
  final bool twitchIrc;
  final WebSocket _socket;
  // Keep the transport reader attached until the peer acknowledges close
  // (or dart:io times out). Cancelling the room subscription directly on
  // the socket would also cancel the reader for that control frame.
  @override
  late final Stream<Object> messages = _incoming();

  Stream<Object> _incoming() {
    late final StreamController<Object> output;
    late final StreamSubscription<Object> input;
    output = StreamController<Object>(
      sync: true,
      onListen: () {
        input = _socket.cast<Object>().listen(
          (event) {
            if (output.hasListener) output.add(event);
          },
          onError: (Object error, StackTrace stack) {
            if (output.hasListener) output.addError(error, stack);
          },
          onDone: output.close,
        );
      },
      onPause: () => input.pause(),
      onResume: () => input.resume(),
      onCancel: () async {
        if (output.isClosed) return;
        if (input.isPaused) input.resume();
        await close();
      },
    );
    return output.stream;
  }

  @override
  Stream<List<int>> get frames =>
      messages.map((d) => d is String ? utf8.encode(d) : d as List<int>);
  @override
  void write(List<int> data) =>
      _socket.add(data is Uint8List ? data : Uint8List.fromList(data));
  @override
  Future<void> close() => _closing ??= _shutdown();

  Future<void> _shutdown() async {
    // Cancelling input can detach the listener before the peer sends its
    // close frame. Stop both ping and pong timers before closing the sink.
    _socket.pingInterval=null;
    await _socket.close();
  }
}
