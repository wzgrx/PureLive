part of 'astra_adapters.dart';

/// Only room references and choices cross the version boundary. A former
/// writer's working directory, media URL or active flag is never replayed.
final class RecordingImport {
  const RecordingImport._(this.rows,this.skipped);
  final List<Json> rows;
  final int skipped;
  bool get empty=>rows.isEmpty;
  static const none=RecordingImport._([],0);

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
