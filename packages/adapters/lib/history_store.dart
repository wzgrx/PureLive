part of 'astra_adapters.dart';

typedef _ObservationKey = (String,String,bool);

final class _ObservationMerge {
  const _ObservationMerge(this.accepted,this.displaced);
  final List<WatchObservation> accepted;
  final List<(_ObservationKey,int)> displaced;

  // The preview may remain open while another window is watching. Compare
  // the rows affected by this decision, not just the numbers shown.
  bool matches(_ObservationMerge previous) =>
      TransferReview._same(displaced,previous.displaced) &&
      TransferReview._same(accepted.map(_identity),previous.accepted.map(_identity));

  static (String,String,bool,int) _identity(WatchObservation e) =>
      (e.roomHash,e.session,e.stopped,e.at.millisecondsSinceEpoch);
}

/// Room recents and opt-in observations have different retention, clear
/// and export rules. Never put observation tokens into a profile backup.
mixin _HistoryStore implements WatchJournal, DouyuWatchLog, VideoProgressHistory, RoomJournal, RoomObservationReader, JournalDocuments {
  Database get _db;
  void _write(void Function() run);
  Object? preference(String key);

  // library.at dates the programme metadata. A later journal event only
  // advances the displayed time and rank. Look up the last event using
  // the (identity, at) primary key, including for restored, undated cards.
  static const _seenSql = """
    NULLIF(MAX(COALESCE(l.at,0),COALESCE(
      (SELECT MAX(v.at) FROM watch_journal v WHERE v.identity=l.identity),0)),0)
  """;

  @override
  List<RecentVisit> recentVisits() {
    final rows = _db.select("""
      SELECT l.data,l.at,$_seenSql AS seen
      FROM library l WHERE l.kind='history' ORDER BY l.seq DESC
    """);
    return [
      for (final row in rows) (
        room:RoomStore._localRoom(row['data'] as String,
            libraryTimeMs:row['at'] is int?row['at'] as int:0),
        seen:row['seen'] is int ? DateTime.fromMillisecondsSinceEpoch(row['seen'] as int) : null,
      ),
    ];
  }

  @override
  void removeRecent(RoomId id) => _write(() {
    _db.execute("DELETE FROM library WHERE kind='history' AND identity=?",[id.key]);
    _db.execute('DELETE FROM watch_journal WHERE identity=?',[id.key]);
  });

  static const _positions="name=? OR name GLOB 'resume.replay:bilibili:*' OR name GLOB 'resume.replay:episode:*'";
  @override
  String videoPositionVersion() {
    final data=_db.select('SELECT name,data FROM preferences WHERE '+_positions+' ORDER BY name',[VideoBookmark.key]);
    if (data.isEmpty) return '';
    final bytes=BytesBuilder(copy:false);
    for(final row in data) {
      bytes.add(utf8.encode(jsonEncode([row['name'],row['data']])));
    }
    return sha256.convert(bytes.takeBytes()).toString();
  }

  @override
  bool clearVideoPositions(String expected) {
    var cleared=false;
    _write((){
      if(expected.isEmpty || expected!=videoPositionVersion()) return;
      _db.execute('DELETE FROM preferences WHERE '+_positions,[VideoBookmark.key]);
      _db.execute('INSERT OR REPLACE INTO preferences(name,data) VALUES(?,?)',
          [VideoBookmark.epoch,DateTime.now().microsecondsSinceEpoch.toString()]);
      cleared=true;
    });
    return cleared;
  }

  // Imported cards have their own bounded, local shelf. They never count
  // as new visits and must not displace or get exported with normal history.
  ({List<_DouyuVisit> cards,int overflow}) _pendingDouyu(List<_DouyuVisit> input) {
    if (input.isEmpty) return (cards:const [],overflow:0);
    final known=<String>{};
    var used=0;
    for (final row in _db.select("SELECT kind,identity FROM library "
        "WHERE kind IN ('history','douyuReplay') AND identity GLOB 'replay:douyu:*'")) {
      known.add(row['identity'] as String);
      if (row['kind']=='douyuReplay') used++;
    }
    final missing=input.where((e)=>!known.contains(e.room.id.key));
    final cards=missing.take((200-used).clamp(0,200)).toList();
    return (cards:cards,overflow:missing.length-cards.length);
  }

  void _retireDouyuCard(String key) {
    if (key.startsWith('replay:douyu:')) {
      _db.execute("DELETE FROM library WHERE kind='douyuReplay' AND identity=?",[key]);
    }
  }

  @override
  List<RecentVisit> douyuVisits() {
    // A general history limit can evict the card before its saved position.
    // Show those entries separately, without fabricating a watch timestamp.
    final result=<RoomId,RecentVisit>{};
    for (final row in _db.select("""
      SELECT l.identity,l.data,$_seenSql AS seen FROM library l
      WHERE l.kind IN ('history','douyuReplay') AND l.identity GLOB 'replay:douyu:*'
      ORDER BY seen DESC,l.seq DESC
    """)) {
      try {
        final item=RoomStore._localRoom(row['data'] as String);
        if (item.id.key!=row['identity']) continue;
        final seen=row['seen'];
        result[item.id]=(room:item,seen:seen is int?DateTime.fromMillisecondsSinceEpoch(seen):null);
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      } on ArgumentError {
        continue;
      }
    }
    final code=RegExp(r'^resume[.]replay:douyu:([a-zA-Z0-9]{1,64})$');
    for (final row in _db.select("""
      SELECT name FROM preferences WHERE name GLOB 'resume.replay:douyu:*' AND CAST(data AS INTEGER)>0
      ORDER BY name
    """)) {
      final id=code.firstMatch(row['name'] as String)?[1];
      if (id==null) continue;
      final key=RoomId('replay','douyu:'+id);
      result.putIfAbsent(key,()=>(room:Room(key,name:'斗鱼',title:'斗鱼回放 · '+id,
          status:Broadcast.replay),seen:null));
    }
    return result.values.toList(growable:false);
  }

  @override
  ({ReplayFootprint counts,String fingerprint}) douyuSnapshot() {
    // One SQLite snapshot covers every row that clearing can remove. Counts
    // alone miss a replaced visit, a new timestamp or an updated position.
    final rows=_db.select("""
      SELECT 0 AS kind,identity AS entry,seq AS revision,at AS value
      FROM library WHERE kind IN ('history','douyuReplay') AND identity GLOB 'replay:douyu:*'
      UNION ALL SELECT 3,identity,kind,data FROM library
        WHERE kind IN ('history','douyuReplay') AND identity GLOB 'replay:douyu:*'
      UNION ALL SELECT 1,identity,at,NULL FROM watch_journal WHERE identity GLOB 'replay:douyu:*'
      UNION ALL SELECT 2,name,0,data FROM preferences WHERE name GLOB 'resume.replay:douyu:*'
      ORDER BY 1,2,3
    """);
    final bytes=BytesBuilder(copy:false);
    int visits=0,positions=0;
    for (final row in rows) {
      if (row['kind']==0) visits++;
      if (row['kind']==2 && (int.tryParse(row['value'].toString())??0)>0) positions++;
      bytes.add(utf8.encode(jsonEncode([row['kind'],row['entry'],row['revision'],row['value']])));
    }
    return (counts:(visits:visits,positions:positions),fingerprint:sha256.convert(bytes.takeBytes()).toString());
  }

  @override
  bool clearExpectedDouyu(String fingerprint) {
    bool cleared=false;
    _write((){
      if (fingerprint.isEmpty || douyuSnapshot().fingerprint!=fingerprint) return;
      _removeDouyu();
      cleared=true;
    });
    return cleared;
  }

  @override
  ReplayFootprint douyuFootprint() {
    final counts=_db.select('''
      SELECT (SELECT count(*) FROM library
              WHERE kind IN ('history','douyuReplay') AND identity GLOB 'replay:douyu:*') AS visits,
             (SELECT count(*) FROM preferences
              WHERE name GLOB 'resume.replay:douyu:*' AND CAST(data AS INTEGER)>0) AS positions
    ''').single;
    return (visits:counts['visits'] as int,positions:counts['positions'] as int);
  }

  @override
  void clearDouyuReplays()=>_write(_removeDouyu);

  void _removeDouyu() {
    // A player opened before the clear may still be reporting its position.
    _db.execute('INSERT OR REPLACE INTO preferences(name,data) VALUES(?,?)',
        [ReplayParts.douyuEpoch,DateTime.now().microsecondsSinceEpoch.toString()]);
    _db.execute("DELETE FROM library WHERE kind IN ('history','douyuReplay') AND identity GLOB 'replay:douyu:*'");
    _db.execute("DELETE FROM watch_journal WHERE identity GLOB 'replay:douyu:*'");
    _db.execute("DELETE FROM preferences WHERE name GLOB 'resume.replay:douyu:*'");
  }

  void _trimHistory() {
    final limit = preferenceRules['historyLimit']!.normalize(preference('historyLimit')) as int;
    if (limit <= 0) return;
    _db.execute("""
      DELETE FROM library WHERE kind='history' AND identity IN
      (SELECT identity FROM library WHERE kind='history' ORDER BY seq DESC LIMIT -1 OFFSET ?)
    """,[limit]);
  }

  @override
  void historyCapacity(int limit,{required List<String> expectedRemoved}) {
    if (limit < 0) return;
    _write(() {
      if(limit>0) {
        final rows=_db.select("SELECT identity FROM library WHERE kind='history' ORDER BY seq DESC LIMIT -1 OFFSET ?",[limit]);
        if(rows.length!=expectedRemoved.length || rows.indexed.any((entry)=>
            entry.$2['identity']!=expectedRemoved[entry.$1])) {
          throw const FormatException('观看历史已变化，请重新确认保留数量');
        }
      }
      _db.execute("INSERT OR REPLACE INTO preferences VALUES ('historyLimit',?)",[jsonEncode(limit)]);
      _trimHistory();
    });
  }

  static String _display(String name) {
    final text = name.replaceAll(RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029\u202a-\u202e\u2066-\u2069]'),' ').trim();
    if (RegExp(r'[/\\?#]|(?:\bwww\.|cookie|authorization|password|token|secret|sessionid)\s*[:=]|\b(?:\d{1,3}\.){3}\d{1,3}\b',
        caseSensitive:false).hasMatch(text)) return '';
    return String.fromCharCodes(text.runes.take(120));
  }

  @override
  String observationKey(RoomId room)=>sha256.convert(utf8.encode(room.key)).toString();

  @override
  void observe(Room room, DateTime at, String session, {String? reason}) {
    if (preference('localWatchJournalEnabled') != true ||
        preference(reason == null ? 'localWatchJournalStarts' : 'localWatchJournalStops') == false) return;
    final site=WatchObservation.origin(room.id);
    if (site==null || at.millisecondsSinceEpoch<=0 || session.isEmpty || session.length>128) return;
    if (at.isBefore(DateTime.now().subtract(_retention))) return;
    final event=WatchObservation(
      at:at, stopped:reason != null, platform:site,
      roomHash:observationKey(room.id),
      label:_display(room.name),session:session,
      reason:reason ?? '',
    );
    _write(()=>_writeObservations([event]));
  }

  static const _observationLimit=10000;
  static const _retention=Duration(days:366);
  static final _roomHash=RegExp(r'^[0-9a-f]{64}$');

  _ObservationMerge _reviewObservations(List<WatchObservation> incoming) {
    if (incoming.isEmpty) return const _ObservationMerge([],[]);
    final now=DateTime.now();
    final since=now.subtract(_retention).millisecondsSinceEpoch;
    final rows=_db.select('SELECT room_hash,session,ended,at FROM local_watch '
        'WHERE at>=? ORDER BY at DESC,rowid DESC',[since]);
    final current=<(_ObservationKey,int)>[
      for (final row in rows)
        ((row['room_hash'] as String,row['session'] as String,row['ended']==1),row['at'] as int),
    ];
    final seen={for (final row in current) row.$1};
    final candidates=incoming.where((e)=>e.at.millisecondsSinceEpoch>=since && !e.at.isAfter(now) &&
        WatchObservation.supported(e.platform) && _roomHash.hasMatch(e.roomHash) &&
        e.session.isNotEmpty && e.session.length<=200 &&
        seen.add((e.roomHash,e.session,e.stopped)));
    final accepted=_admitRecent(candidates,(e)=>e.at.millisecondsSinceEpoch,
        [for (final row in current) row.$2],_observationLimit);
    return _ObservationMerge(accepted,current.skip(_observationLimit-accepted.length).toList());
  }

  void _writeObservations(Iterable<WatchObservation> events) {
    // Discard expired keys before deduplication, matching the preview.
    _expireObservationsByDate();
    final insert=_db.prepare('''INSERT OR IGNORE INTO local_watch(at,ended,platform,room_hash,label,session,reason)
      VALUES (?,?,?,?,?,?,?)''');
    try {
      for (final record in events) {
        insert.execute([
          record.at.millisecondsSinceEpoch,record.stopped ? 1 : 0,record.platform,record.roomHash,
          _display(record.label),record.session,_journalReasons.contains(record.reason) ? record.reason : '',
        ]);
      }
    } finally {
      insert.close();
    }
    _trimObservations();
  }

  void _expireObservationsByDate() {
    final then = DateTime.now().subtract(_retention).millisecondsSinceEpoch;
    _db.execute('DELETE FROM local_watch WHERE at < ?',[then]);
  }

  void _trimObservations() {
    _db.execute('''DELETE FROM local_watch WHERE rowid IN
        (SELECT rowid FROM local_watch ORDER BY at DESC,rowid DESC LIMIT -1 OFFSET ?)''',[_observationLimit]);
  }

  @override
  List<RoomVisitEvent> eventsFor(RoomId room) {
    final id=observationKey(room);
    final since=DateTime.now().subtract(_retention).millisecondsSinceEpoch;
    return [for (final row in _db.select('''
      SELECT at,ended FROM local_watch WHERE room_hash=? AND platform IN (?,?) AND at>=?
      ORDER BY at DESC,rowid DESC LIMIT 6
    ''',[id,room.source,WatchObservation.origin(room)??room.source,since]))
      (at:DateTime.fromMillisecondsSinceEpoch(row['at'] as int),stopped:row['ended']==1)];
  }

  @override
  List<WatchObservation> observationsFor(RoomId room) {
    final since=DateTime.now().subtract(_retention).millisecondsSinceEpoch;
    // room_hash is the leftmost field of the existing unique index.
    return _readObservations(_db.select('''
      SELECT * FROM local_watch WHERE room_hash=? AND platform IN (?,?) AND at>=?
      ORDER BY at DESC,rowid DESC LIMIT ?
    ''',[observationKey(room),room.source,WatchObservation.origin(room)??room.source,since,_observationLimit]));
  }

  @override
  List<WatchObservation> observations() {
    _expireObservationsByDate();
    _trimObservations();
    return _readObservations(_db.select('SELECT * FROM local_watch ORDER BY at DESC,rowid DESC'));
  }

  List<WatchObservation> _readObservations(Iterable<Map<String,Object?>> rows) {
    return [for (final row in rows)
      WatchObservation(
        at:DateTime.fromMillisecondsSinceEpoch(row['at'] as int),
        stopped:row['ended'] == 1,platform:row['platform'] as String,
        roomHash:row['room_hash'] as String,label:row['label'] as String,
        session:row['session'] as String, reason:row['reason'] as String,
      )];
  }

  @override
  void clearObservations() => _db.execute('DELETE FROM local_watch');

  @override
  void removeVisits(List<RecentVisit> expected) {
    if (expected.isEmpty) return;
    _write((){
      final current={for (final visit in recentVisits()) visit.room.id:visit};
      for (final item in expected) {
        final found=current.remove(item.room.id);
        if (found==null || found.seen!=item.seen || !found.room.sameChannelSelection(item.room) ||
            jsonEncode(found.room.localObservation)!=jsonEncode(item.room.localObservation) ||
            jsonEncode(found.room.toJson(history:true))!=jsonEncode(item.room.toJson(history:true))) {
          throw const TransferChanged();
        }
      }
      final recents=_db.prepare("DELETE FROM library WHERE kind='history' AND identity=?");
      final visits=_db.prepare('DELETE FROM watch_journal WHERE identity=?');
      try {
        for (final item in expected) {
          recents.execute([item.room.id.key]);
          visits.execute([item.room.id.key]);
        }
      } finally {
        recents.close();
        visits.close();
      }
    });
  }

  @override
  void removeEvents(List<WatchObservation> expected) {
    if (expected.isEmpty) return;
    _write((){
      int changes()=>_db.select('SELECT total_changes() AS n').single['n'] as int;
      final before=changes();
      final statement=_db.prepare('DELETE FROM local_watch WHERE room_hash=? AND session=? '
          'AND ended=? AND at=? AND platform=? AND label=? AND reason=?');
      try {
        for (final event in expected) {
          statement.execute([event.roomHash,event.session,event.stopped?1:0,
            event.at.millisecondsSinceEpoch,event.platform,event.label,event.reason]);
        }
        // An expired row, stale selection or duplicate must roll back the batch.
        if (changes()-before!=expected.length) throw const TransferChanged();
      } finally {
        statement.close();
      }
    });
  }

  @override
  String exportObservations()=>exportEvents(observations(),const {});

  static const _journalReasons={'paused','changed','failed','closed','interrupted','completed','offline','exitRequested'};

  @override
  String exportEvents(List<WatchObservation> events,Map<String,Room> links,
      {bool showNames=false,bool showTitles=false,bool showRoomIds=false,bool showHandles=false}) {
    final data=journalRows(events,links,showNames:showNames,showTitles:showTitles,
        showRoomIds:showRoomIds,showHandles:showHandles);
    return jsonEncode({'version':1,'events':data});
  }

  @override
  List<Json> journalRows(List<WatchObservation> events,Map<String,Room> links,
      {bool aliases=false,bool showNames=false,bool showTitles=false,
      bool showRoomIds=false,bool showHandles=false}) {
    final ordinal=<(String,String),int>{};
    final platform=RegExp(r'^[a-z0-9_.-]{1,48}$');
    final resolved=<String,Room?>{};
    Json encode(WatchObservation event) {
      final result=<String,Object?>{
        'at':event.at.toUtc().toIso8601String(),
        'kind':event.stopped?'stopped':'started',
        'platform':platform.hasMatch(event.platform)?event.platform:'other',
        if (aliases) 'room':ordinal.putIfAbsent((event.platform,event.roomHash),()=>ordinal.length+1),
        if (event.stopped && _journalReasons.contains(event.reason)) 'reason':event.reason,
      };
      if (showNames) {
        final name=_display(event.label);
        if (name.isNotEmpty) result['name']=name;
      }
      if (!showTitles && !showRoomIds && !showHandles) return result;
      final room=resolved.putIfAbsent(event.roomHash,(){
        final linked=links[event.roomHash];
        if (linked==null || const {'file','direct','iptv','replay'}.contains(linked.id.source) ||
            observationKey(linked.id)!=event.roomHash) return null;
        return linked;
      });
      if (room==null || room.id.source!=event.platform) return result;
      final title=showTitles?_display(room.title):'';
      final id=room.id.value;
      final handle=Room.displayHandle(room.publicHandle);
      if (showTitles && title.isNotEmpty) result['title']=title;
      if (showRoomIds && RegExp(r'^[a-zA-Z0-9_.-]{1,96}$').hasMatch(id)) result['roomId']=id;
      if (showHandles && event.platform=='douyin' && handle.isNotEmpty) result['douyinId']=handle;
      return result;
    }
    return [for (final item in events) encode(item)];
  }
}
