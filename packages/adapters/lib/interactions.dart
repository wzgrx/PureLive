part of 'astra_adapters.dart';

mixin _InteractionStore implements InteractionJournal {
  Database get _db;
  void _write(void Function() run);
  static List<InteractionRecord> _read(Iterable<Json> values) {
    final list = <InteractionRecord>[];
    for (final row in values.take(2000)) {
      final identity = jsonEncode([
        row['id'], row['at'], row['platform'], row['roomId'], row['kind'], row['giftId'], row['text'],
      ]);
      final item = InteractionRecord.parse(row,'import-' + sha256.convert(utf8.encode(identity)).toString());
      if (item != null) list.add(item);
    }
    return list;
  }

  @override
  List<InteractionRecord> records({RoomId? room,int limit = 2000}) {
    final rows = _db.select(
      'SELECT data FROM local_activity ' + (room == null ? '' : 'WHERE room=? ') +
      'ORDER BY at DESC,rowid DESC LIMIT ?',[if (room != null) room.key,limit.clamp(0,2000)]);
    return _read(rows.map((row) => jsonDecode(row['data'] as String) as Json));
  }

  void _insertInteractions(Iterable<InteractionRecord> events,{bool update = false}) {
    final stmt = _db.prepare(
      'INSERT INTO local_activity(identity,at,room,data) VALUES(?,?,?,?) ON CONFLICT(identity) ' +
      (update ? 'DO UPDATE SET data=excluded.data' : 'DO NOTHING'));
    try {
      for (final entry in events) {
        final room = entry.platform.isEmpty || entry.roomId.isEmpty ? '' :
          RoomId(entry.platform,entry.roomId).key;
        stmt.execute([entry.key,entry.at.millisecondsSinceEpoch,room,jsonEncode(entry.data)]);
      }
    } finally {
      stmt.close();
    }
    _db.execute('DELETE FROM local_activity WHERE rowid IN (SELECT rowid FROM local_activity '
        'ORDER BY at DESC,rowid DESC LIMIT -1 OFFSET 2000)');
  }

  @override
  void commitInteraction(Json preferences,Iterable<InteractionRecord> records) => _write(() {
    for (final item in preferences.entries) {
      final key = 'localInteraction.' + item.key;
      final value = preferenceRules[key]?.read(item.value);
      if (value == null) throw const FormatException('无效的本地互动资料');
      _db.execute('INSERT OR REPLACE INTO preferences VALUES(?,?)',[key,jsonEncode(value)]);
    }
    if (records.isNotEmpty) _insertInteractions(records,update:true);
  });

  @override
  void clearInteractions() => _db.execute('DELETE FROM local_activity');
}
