part of 'astra_adapters.dart';

/// Room recents and opt-in observations have different retention, clear
/// and export rules. Never put observation tokens into a profile backup.
mixin _HistoryStore implements WatchJournal {
  Database get _db;
  void _write(void Function() run);
  Object? preference(String key);

  @override
  List<RecentVisit> recentVisits() {
    final rows = _db.select("""
      SELECT l.data,coalesce(l.at, max(v.at)) AS seen
      FROM library l LEFT JOIN watch_journal v ON v.identity=l.identity
      WHERE l.kind='history' GROUP BY l.identity ORDER BY l.seq DESC
    """);
    return [
      for (final row in rows) (
        room:Room.read(jsonDecode(row['data'] as String) as Json),
        seen:row['seen'] is int ? DateTime.fromMillisecondsSinceEpoch(row['seen'] as int) : null,
      ),
    ];
  }

  @override
  void removeRecent(RoomId id) {
    _db.execute("DELETE FROM library WHERE kind='history' AND identity=?",[id.key]);
    _db.execute('DELETE FROM watch_journal WHERE identity=?',[id.key]);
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
    final text = name.replaceAll(RegExp(r'[\x00-\x1f\x7f]'),' ').trim();
    if (RegExp(r'[/\\?#]|(?:\bwww\.|cookie|authorization|password|token|secret|sessionid)\s*[:=]|\b(?:\d{1,3}\.){3}\d{1,3}\b',
        caseSensitive:false).hasMatch(text)) return '';
    return String.fromCharCodes(text.runes.take(120));
  }

  @override
  void observe(Room room, DateTime at, String session, {String? reason}) {
    if (preference('localWatchJournalEnabled') != true ||
        preference(reason == null ? 'localWatchJournalStarts' : 'localWatchJournalStops') == false ||
        const {'direct','file'}.contains(room.id.source)) return;
    _insertObservation(WatchObservation(
      at:at, stopped:reason != null, platform:room.id.source,
      roomHash:sha256.convert(utf8.encode(room.id.key)).toString(),
      label:_display(room.name),session:session,
      reason:reason ?? '',
    ));
    _expireObservations();
  }

  void _insertObservation(WatchObservation record) {
    if (!RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(record.platform) ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(record.roomHash) ||
        record.session.isEmpty || record.session.length > 200) return;
    final end = {'paused','changed','failed','closed','interrupted','completed','offline','exitRequested'};
    _db.execute('''INSERT OR IGNORE INTO local_watch(at,ended,platform,room_hash,label,session,reason)
      VALUES (?,?,?,?,?,?,?)''',[
      record.at.millisecondsSinceEpoch,record.stopped ? 1 : 0,record.platform,record.roomHash,
      _display(record.label),record.session,end.contains(record.reason) ? record.reason : '',
    ]);
  }

  void _expireObservations() {
    final then = DateTime.now().subtract(const Duration(days:366)).millisecondsSinceEpoch;
    _db.execute('DELETE FROM local_watch WHERE at < ?',[then]);
    _db.execute('''DELETE FROM local_watch WHERE rowid IN
        (SELECT rowid FROM local_watch ORDER BY at DESC,rowid DESC LIMIT -1 OFFSET 10000)''');
  }

  @override
  List<WatchObservation> observations() {
    _expireObservations();
    return [for (final row in _db.select('SELECT * FROM local_watch ORDER BY at DESC,rowid DESC'))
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
  String exportObservations() => jsonEncode({
    'version':1,
    'events':[for(final event in observations()) {
      'at':event.at.toUtc().toIso8601String(),
      'kind':event.stopped ? 'stopped' : 'started',
      'platform':event.platform,
      if(event.reason.isNotEmpty) 'reason':event.reason,
    }],
  });
}
