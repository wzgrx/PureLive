part of 'astra_adapters.dart';

/// Keep only the most recently read list. Individual subscriptions may have
/// 50,000 entries. A history write should never rebuild their metadata.
final class _StationSnapshot {
  _StationSnapshot(this.playlist,this.version,this.rows);

  final String playlist;
  final int version;
  final List<Room> rows;
  late final _byId=_index();

  Room resolve(Room room) {
    final channel=_byId[room.id.value];
    if (channel==null) return room;
    return room.timeshift==null?channel:channel.atProgramme(room.timeshift);
  }

  Map<String,Room?> _index() {
    final entries=<String,Room?>{};
    for (final row in rows) {
      if (row.playlist!=playlist || row.id.source!='iptv') continue;
      // Never choose between duplicate keys by position in a damaged list.
      entries.update(row.id.value,(_)=>null,ifAbsent:()=>row);
    }
    return entries;
  }
}

/// Match one playlist as a whole before writing any follows. Names, group
/// labels and stream addresses may all change independently of the XMLTV id.
final class _StationKey {
  _StationKey(Room row)
      : guide=row.programmeId.trim().toLowerCase(),
        title=row.name.trim().toLowerCase(),group=row.group.trim().toLowerCase(),
        url=row.link?.toString()??'',number=row.station.number,source=row;
  final String guide,title,group,url;
  final int? number;
  final Room source;

  bool compatible(_StationKey other)=>guide.isEmpty || other.guide.isEmpty || guide==other.guide;

  Object? match(int pass)=>switch(pass) {
    0=>(guide,title,group,url,number,source.avatar,source.station.alias,source.station.template,
        source.station.mode,source.station.days,source.station.correction,
        source.station.headers['User-Agent'],source.station.headers['Origin'],source.station.headers['Referer']),
    1=>guide.isEmpty?null:(guide,url,group),
    2=>title.isEmpty?null:(title,url,group),
    3=>guide.isEmpty?null:(guide,url),
    4=>title.isEmpty?null:(title,url),
    5=>guide.isEmpty?null:guide,
    6=>title.isEmpty?null:(title,group),
    7=>title.isEmpty?null:title,
    _=>url.isEmpty?null:url,
  };
}

abstract final class _StationRefresh {
  static List<Room?> match(List<Room> old,List<Room> next) {
    final prior=old.map(_StationKey.new).toList(growable:false);
    final fresh=next.map(_StationKey.new).toList(growable:false);
    final unused={for(int i=0;i<prior.length;i++) i};
    final incoming={for(int i=0;i<fresh.length;i++) i};
    final saved=List<Room?>.filled(next.length,null);
    if (old.map((v)=>v.id).toSet().length!=old.length) _ambiguous();

    // -1 marks a duplicate in this pass. Never let file order decide a
    // match. Weaker passes see only channels left after stronger matches.
    Map<Object,int> index(List<_StationKey> rows,Set<int> free,int pass) {
      final result=<Object,int>{};
      for (final i in free) {
        final key=rows[i].match(pass);
        if (key!=null) result.update(key,(_)=>-1,ifAbsent:()=>i);
      }
      return result;
    }
    for (int pass=0;pass<9 && unused.isNotEmpty && incoming.isNotEmpty;pass++) {
      final from=index(prior,unused,pass),to=index(fresh,incoming,pass);
      for (final entry in to.entries) {
        final i=from[entry.key],j=entry.value;
        if (i==null || i<0 || j<0 || !prior[i].compatible(fresh[j])) continue;
        saved[j]=old[i];
        unused.remove(i);
        incoming.remove(j);
      }
    }
    if (incoming.isEmpty || unused.isEmpty) return saved;
    final ids=<String>{};
    final byName=<String,Set<String>>{},byUrl=<String,Set<String>>{};
    for (final id in unused) {
      final row=prior[id];
      if (row.guide.isNotEmpty) ids.add(row.guide);
      if (row.title.isNotEmpty) (byName[row.title]??=<String>{}).add(row.guide);
      if (row.url.isNotEmpty) (byUrl[row.url]??=<String>{}).add(row.guide);
    }
    for (final id in incoming) {
      final row=fresh[id];
      bool conflict(Set<String>? keys)=>keys!=null &&
          (row.guide.isEmpty || keys.contains('') || keys.contains(row.guide));
      if (ids.contains(row.guide) || conflict(byName[row.title]) || conflict(byUrl[row.url])) {
        _ambiguous();
      }
    }
    return saved;
  }

  static Never _ambiguous()=>throw const FormatException('多个频道无法唯一对应，已保留原列表');

  static Room assign(Room row,String id,{Station? saved})=>Room.read({
    ...row.toJson(),'roomId':id,
    // For an unlocked station the feed owns the type in both directions.
    // 'live' is omitted from Station.data because it is the default.
    if (saved!=null) 'station':{...row.station.data,'hidden':saved.hidden},
  });
}
