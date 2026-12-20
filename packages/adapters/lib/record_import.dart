part of 'astra_adapters.dart';

/// Only room references and choices cross the version boundary. A former
/// writer's working directory, media URL or active flag is never replayed.
final class RecordingImport {
  const RecordingImport._(this.rows,this.skipped);
  final List<Json> rows;
  final int skipped;
  bool get empty=>rows.isEmpty;
  static const none=RecordingImport._([],0);

  /// Only called after the user chooses a database on the recordings page.
  /// No room, account, server or task data is read into this preview.
  static Future<Map<int,int>> matchPositions(File source,Map<String,int> keys) async {
    if (keys.isEmpty) return const {};
    final keyFormat=RegExp(r'^recording\.position\.[0-9]{1,10}$');
    if (keys.length>2000 || keys.keys.any((k)=>!keyFormat.hasMatch(k)) ||
        keys.values.any((i)=>i<0 || i>=2000) || keys.values.toSet().length!=keys.length) {
      throw const FormatException('录制进度索引无效');
    }
    final wanted=Map<String,int>.of(keys);
    final path=source.absolute.path;
    if (await source.length()>512*1024*1024) throw const FormatException('录制进度文件过大');
    return Isolate.run(()=>_readPositions(path,wanted));
  }

  static Map<int,int> _readPositions(String path,Map<String,int> keys) {
    final input=File(path).openSync(mode:FileMode.read);
    try {
      if (latin1.decode(input.readSync(16))!='SQLite format 3\u0000') {
        throw const FormatException('请选择旧版数据库');
      }
    } finally {input.closeSync();}
    final db=sqlite3.open(path,mode:OpenMode.readOnly);
    try {
      db.execute('PRAGMA query_only=ON; PRAGMA trusted_schema=OFF; BEGIN');
      final tables=db.select("SELECT name FROM sqlite_master WHERE type='table' AND "
          "name IN ('meta','settings','history','follows')").map((r)=>r['name']).toSet();
      if (db.userVersion<1 || db.userVersion>4 || tables.length!=4 ||
          db.select('PRAGMA quick_check(1)').first.values.first!='ok') {
        throw const FormatException('请选择旧版数据库');
      }
      final positions=<int,int>{};
      final all=keys.keys.toList(growable:false);
      for (var offset=0;offset<all.length;offset+=300) {
        final batch=all.skip(offset).take(300).toList();
        final placeholders=List.filled(batch.length,'?').join(',');
        final rows=db.select('SELECT key,min(CASE WHEN length(CAST(value AS BLOB)) '
            'BETWEEN 1 AND 12 THEN value END) AS at_ms FROM meta WHERE key IN ('+
            placeholders+') GROUP BY key HAVING count(*)=1',batch);
        for (final row in rows) {
          final index=keys[row['key']],value=row['at_ms'];
          if (index==null || value is! String && value is! int) continue;
          final raw=value.toString();
          if (!RegExp(r'^[0-9]{1,12}$').hasMatch(raw)) continue;
          final ms=ReplayParts.milliseconds(int.tryParse(raw));
          if (ms!=null && ms>=5000) positions[index]=ms;
        }
      }
      return Map<int,int>.unmodifiable(positions);
    } finally {db.close();}
  }

  static RecordingImport read(Database db,Set<String> tables) {
    Iterable<Object?> inputs() sync* {
      var primary=false;
      if(tables.contains('meta')) {
        final keys=db.select("SELECT key FROM meta WHERE "
            "(key='recorder.tasks' OR key GLOB 'recorder.tasks.*') AND length(key)<=256 "
            "ORDER BY key LIMIT 64");
        for(final row in keys) {
          if(row['key']=='recorder.tasks') primary=true;
          final item=db.select('SELECT value FROM meta WHERE key=? '
              'AND length(CAST(value AS BLOB))<=8388608 LIMIT 1',[row['key']]).firstOrNull;
          yield item?['value'];
        }
      }
      if(!primary && tables.contains('legacy_values')) {
        final item=db.select("SELECT value FROM legacy_values WHERE key='recorder_tasks' "
            "AND length(CAST(value AS BLOB))<=8388608 LIMIT 1").firstOrNull;
        if(item!=null) yield item['value'];
      }
    }
    return _readTasks(inputs());
  }

  // The 3.x settings box and its parked SQLite value contain the same job
  // list. Only carry public room fields and the next recording preferences.
  static RecordingImport _readTasks(Iterable<Object?> inputs) {
    final tasks=<RoomId,Json>{};
    var skipped=0;
    String label(Object? raw) {
      if(raw is! String || raw.contains('://')) return '';
      return String.fromCharCodes(raw.replaceAll(RegExp(r'[\x00-\x1f]'),' ').trim().runes.take(160));
    }
    for(var payload in inputs) {
      if(tasks.length>=10000) break;
      try {
        for(var n=0;n<2 && payload is String;n++) {
          payload=jsonDecode(payload);
        }
      } on FormatException {skipped++;continue;}
      if(payload is! List) {skipped++;continue;}
      for(final row in payload.take(10000)) {
        if(tasks.length>=10000) break;
        if(row is! Json) {skipped++;continue;}
        final site=row['platform'];
        final number=row['roomId'];
        if(site is! String || site.length>64 || number is! String && number is! int) {
          skipped++;
          continue;
        }
        final code=number.toString().trim();
        if(code.length>256 || RegExp(r'[:/?#&\\\x00-\x1f]').hasMatch(code)) {
          skipped++;
          continue;
        }
        try {
          final id=RoomId(site,code);
          if(const {'direct','iptv','file','replay'}.contains(id.source)) {skipped++;continue;}
          final nick=label(row['nick']);
          final room=Room(id,name:nick.isEmpty?code:nick,title:label(row['title']));
          final preferred=preferenceRules['default_quality']!.read(row['qualityOverride']);
          final messages=row['recordDanmakuOverride'];
          tasks.putIfAbsent(id,()=>{
            'room':room.toJson(),'auto':row['autoRecord']==true,
            'paused':true,'open':false,
            if(preferred is String) 'quality':preferred,
            if(messages is bool) 'recordChat':messages,
          });
        } on FormatException {skipped++;}
      }
    }
    return RecordingImport._(List<Json>.unmodifiable(tasks.values),skipped);
  }

  bool merge(RoomStore store,Set<String> sources) {
    final saved=store.preference('recordJobs');
    if(saved!=null && saved is! List) throw const FormatException('本机录制任务格式异常，已停止合并');
    final items=[if(saved is List) ...saved];
    final seen=<RoomId>{};
    for(final item in items.whereType<Json>()) {
      if(item['room'] case final Json snapshot) {
        try {seen.add(Room.read(snapshot).id);} on FormatException {continue;}
      }
    }
    final count=items.length;
    for(final row in rows) {
      final room=Room.read(row['room'] as Json);
      if(sources.contains(room.id.source) && seen.add(room.id)) items.add(row);
    }
    if(count==items.length) return false;
    store.setPreference('recordJobs',items);
    return true;
  }
}
