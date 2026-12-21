part of 'astra_adapters.dart';

// Both device journals retain the newest events. The caller supplies
// unique candidates, ordered by source preference for ties. Never count
// an insertion which would be pruned again in the same transaction.
List<T> _admitRecent<T>(Iterable<T> incoming, int Function(T) timestamp,
    List<int> existing, int limit) {
  final rows=incoming.indexed.toList();
  rows.sort((a,b) {
    final order=timestamp(b.$2).compareTo(timestamp(a.$2));
    return order==0?a.$1.compareTo(b.$1):order;
  });
  final accepted=<T>[];
  var retained=0;
  for (final (_,event) in rows) {
    final at=timestamp(event);
    while (retained<existing.length && existing[retained]>=at) {
      retained++;
    }
    if (retained+accepted.length>=limit) break;
    accepted.add(event);
  }
  return accepted;
}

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

  void _insertInteractions(Iterable<InteractionRecord> events,{bool update = false,
      Map<String,int> legacyRanks=const {}}) {
    final stmt = _db.prepare(
      'INSERT INTO local_activity(identity,at,room,data) VALUES(?,?,?,?) ON CONFLICT(identity) ' +
      (update ? 'DO UPDATE SET data=excluded.data' : 'DO NOTHING'));
    try {
      for (final entry in events) {
        final room = entry.platform.isEmpty || entry.roomId.isEmpty ? '' :
          RoomId(entry.platform,entry.roomId).key;
        stmt.execute([entry.key,legacyRanks[entry.key]??entry.at.millisecondsSinceEpoch,room,jsonEncode(entry.data)]);
      }
    } finally {
      stmt.close();
    }
    _db.execute('DELETE FROM local_activity WHERE rowid IN (SELECT rowid FROM local_activity '
        'ORDER BY at DESC,rowid DESC LIMIT -1 OFFSET 2000)');
  }

  // Merge within the caller's transaction. A full journal must not report
  // a successful import for rows that would be trimmed immediately. For
  // equal timestamps give existing rows priority, then use backup order.
  bool _restoreInteractions(List<InteractionRecord> incoming) {
    const limit=2000;
    // A prior import may have placed undated lines above older, genuine
    // events arriving now. Rank them last before allocating the 2,000 slots.
    final current=_db.select(
        "SELECT identity,at,json_extract(data,'\$.kind')='legacy' AS undated "
        "FROM local_activity ORDER BY undated,at DESC,rowid DESC");
    final firstLegacy=current.indexWhere((row)=>row['undated']==1);
    final timedCount=firstLegacy<0?current.length:firstLegacy;
    final seen={for (final row in current) row['identity'] as String};
    final dated=<InteractionRecord>[],legacy=<InteractionRecord>[];
    for (final event in incoming) {
      if (!seen.add(event.key)) continue;
      (event.type==InteractionType.legacy?legacy:dated).add(event);
    }
    final accepted=_admitRecent(dated,(event)=>event.at.millisecondsSinceEpoch,
        [for (final row in current.take(timedCount)) row['at'] as int],limit);
    // Neon adopted old text in newest-first order *below* every timed row.
    // Legacy records have no real date. Their synthetic preview timestamps
    // are not grounds for evicting an entry already on this device.
    if (accepted.isEmpty && (legacy.isEmpty || current.length>=limit)) return false;
    var floor=DateTime.now().millisecondsSinceEpoch;
    if (timedCount>0 && (current[timedCount-1]['at'] as int)<floor) {
      floor=current[timedCount-1]['at'] as int;
    }
    if (accepted.isNotEmpty && accepted.last.at.millisecondsSinceEpoch<floor) {
      floor=accepted.last.at.millisecondsSinceEpoch;
    }
    // Rebase only synthetic dates. The indexed column controls pruning and
    // the JSON timestamp travels with backups. Keep both in the same write.
    if (timedCount<current.length) {
      final shift=_db.prepare(
          "UPDATE local_activity SET at=?,data=json_set(data,'\$.at',?) WHERE identity=?");
      try {
        for (final row in current.skip(timedCount)) {
          final old=row['at'] as int;
          if (old<floor) {
            floor=old;
          } else {
            floor--;
            // Even if a dated event is exactly at the epoch boundary, the
            // portable format requires a positive placeholder for old text.
            shift.execute([floor,floor>0?floor:1,row['identity']]);
          }
        }
      } finally {
        shift.close();
      }
    }
    final legacyRanks=<String,int>{};
    for (final line in legacy) {
      if (current.length+accepted.length>=limit) break;
      floor--;
      if (floor<=0) legacyRanks[line.key]=floor;
      accepted.add(InteractionRecord(line.key,DateTime.fromMillisecondsSinceEpoch(floor>0?floor:1),
          InteractionType.legacy,text:line.text));
    }
    _insertInteractions(accepted.reversed,legacyRanks:legacyRanks);
    return true;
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
