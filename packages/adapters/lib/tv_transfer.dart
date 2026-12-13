part of 'astra_adapters.dart';

typedef _OldList = ({String label,Uri? feed,int? updated,List<Room> entries});
typedef _Schedule = ({
  String label,Uri? feed,int? updated,
  Map<String,String> data,Map<String,String> aliases,int count,
});

/// A bounded snapshot of the six optional Neon television tables. Its URLs
/// are offered only in a separate local import, never in a portable profile.
final class TvTransfer {
  TvTransfer._();
  static const tables = {
    'iptv_playlists','iptv_channels','iptv_epg_sources',
    'iptv_epg_channels','iptv_epg_programmes','iptv_epg_mappings',
  };
  final _lists = <String,_OldList>{};
  final _schedules = <String,_Schedule>{};
  final _pinned = <String,String>{};
  String? _preferredList,_preferredGuide;
  String _oldGuide='';
  final _favorites = <String>{};
  int skipped = 0;
  int get programmes => _schedules.values.fold<int>(0,(n,s) => n + s.count);
  int get channels => _lists.values.fold<int>(0,(n,s) => n + s.entries.length);
  int get playlists => _lists.length;
  int get sources => _schedules.length;
  bool get empty => _lists.isEmpty && _schedules.isEmpty;

  static String _hash(List<Object?> parts) => sha256.convert(utf8.encode(jsonEncode(parts))).toString();
  static String _text(Object? raw,{int max = 512}) =>
      raw is String && raw.length <= max && !raw.contains('\u0000') ? raw.trim() : '';
  static Uri? _url(Object? raw,{bool stream = false}) {
    final text = _text(raw,max:16384);
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
    if (const {'https','http'}.contains(uri.scheme)) return uri;
    if (stream && const {'udp','rtp','rtmp','rtmps','rtsp'}.contains(uri.scheme)) return uri;
    return null;
  }

  int? _time(Object? value) => value is int && value > 0 && value < 8640000000000000000
      ? value ~/ 1000 : null;

  static TvTransfer? read(Database db,Set<String> present,Set<String> handled) {
    final found = present.intersection(tables);
    if (found.isEmpty) return null;
    final transfer = TvTransfer._();
    try {
      transfer._load(db,found);
      if (found.containsAll({'iptv_playlists','iptv_channels'})) {
        handled.addAll({'iptv_playlists','iptv_channels'});
      }
      if (found.containsAll({'iptv_epg_sources','iptv_epg_programmes'})) {
        handled.addAll(found.where((k) => k.startsWith('iptv_epg_')));
      }
    } on SqliteException {
      // A different optional IPTV schema must not block follows and history.
      return null;
    } on FormatException {
      return null;
    }
    return transfer;
  }

  void _load(Database db,Set<String> found) {
    String preference(String key) {
      final raw=db.select('SELECT value FROM settings WHERE key=? LIMIT 1',[key]).firstOrNull?['value'];
      if (raw is! String || raw.length>4096) return '';
      try {return _text(jsonDecode(raw));} on FormatException {return '';}
    }
    final wanted=preference('iptvPopularPlaylist');
    _oldGuide=preference('selectedSourceId');
    final lists = <String,String>{};
    final roomByOldId = <(String,String),String>{};
    if (found.contains('iptv_playlists') && found.contains('iptv_channels')) {
      for (final r in db.select('SELECT * FROM iptv_playlists ORDER BY sort_order,position LIMIT 1001')) {
        if (_lists.length >= 1000) throw const FormatException('播放列表过多');
        final old = _text(r['id']);
        if (old.isEmpty) { skipped++; continue; }
        final feed = _url(r['source']);
        final key = 'neon-tv-' + _hash([old,r['source']]);
        lists[old] = key;
        if (old==wanted) _preferredList=key;
        final name = _text(r['name']);
        _lists[key] = (label:name.isEmpty ? '导入的播放列表' : name,
            feed:feed,updated:_time(r['last_refresh']),entries:<Room>[]);
      }
      final rows = db.select('SELECT * FROM iptv_channels ORDER BY playlist_id,sort_order,position LIMIT 50001');
      if (rows.length > 50000) throw const FormatException('频道数量过多');
      for (final r in rows) {
        final owner = _text(r['playlist_id']),old = _text(r['id']);
        final key = lists[owner],link = _url(r['stream_url'],stream:true);
        final name = _text(r['name']),group = _text(r['group_title']);
        if (key == null || link == null || name.isEmpty || old.isEmpty) { skipped++; continue; }
        final station = Station.read({
          'mode':r['catchup_mode'],'template':r['catchup_source'],'days':r['catchup_days'],
          'adjust':r['catchup_correction_hours'],'headers':r['http_headers'],
          'alias':r['tvg_name'],'number':r['channel_number'],'hidden':r['hidden'] == 1,
        });
        final id = RoomId('iptv',_hash([key,old]));
        final channel = Room(id,name:name,title:group,group:group,avatar:_url(r['tvg_logo']),
          playlist:key,link:link,programmeId:_text(r['tvg_id']),status:Broadcast.live,station:station);
        _lists[key]!.entries.add(channel);
        roomByOldId[(owner,old)] = id.key;
        if (r['favorite'] == 1) _favorites.add(id.key);
      }
      _lists.removeWhere((_,list) => list.entries.isEmpty);
    }
    if (!found.contains('iptv_epg_sources') || !found.contains('iptv_epg_programmes')) return;
    final bindings = <(String,String),String>{};
    final feeds = db.select('SELECT * FROM iptv_epg_sources ORDER BY position LIMIT 201');
    if (feeds.length > 200) throw const FormatException('节目源过多');
    int remaining = 400000;
    for (final source in feeds) {
      final old = _text(source['id']);
      if (old.isEmpty) { skipped++; continue; }
      final key = 'tv-' + _hash([old,source['source']]);
      if (old==_oldGuide) _preferredGuide=key;
      final suffix = key.substring(3,11);
      final name = _text(source['name']);
      final label = name.isEmpty ? '导入的节目源' : name;
      final names = <String,String>{};
      if (found.contains('iptv_epg_channels')) {
        final channels = db.select('SELECT channel_id,display_name FROM iptv_epg_channels '
          'WHERE source_id=? ORDER BY position LIMIT 50001',[old]);
        if (channels.length > 50000) throw const FormatException('节目单频道过多');
        for (final r in channels) {
          final id = _text(r['channel_id']);
          if (id.isNotEmpty) names[id] = _text(r['display_name']);
        }
      }
      final schedules = <String,String>{},aliases = <String,String>{};
      int count = 0;
      String lastId = '',lastKey = '';
      final episodes = <List<Object>>[];
      void finish() {
        if (episodes.isEmpty) return;
        final display = names[lastId];
        final title = (display == null || display.isEmpty || display == lastId ? lastId :
            display + ' · ' + lastId) + ' · ' + label + ' [' + suffix + ']';
        schedules[title] = jsonEncode(episodes);
        if (lastKey.isNotEmpty) bindings[(old,lastKey)] = title;
        for (final alias in {lastId,?display}) {
          if (alias.isEmpty) continue;
          aliases[alias] = aliases.containsKey(alias) && aliases[alias] != title ? '' : title;
        }
        episodes.clear();
      }
      final records = db.select('SELECT * FROM iptv_epg_programmes WHERE source_id=? '
          'ORDER BY channel_id,start LIMIT ?',[old,remaining + 1]);
      if (records.length > remaining) throw const FormatException('节目数量过多');
      remaining -= records.length;
      for (final row in records) {
        final id = _text(row['channel_id']);
        final from = _time(row['start']),to = _time(row['stop']);
        final title = _text(row['title'],max:2048);
        if (id.isEmpty || title.isEmpty || from == null || to == null || to <= from) { skipped++; continue; }
        if (id != lastId) {
          finish();
          lastId = id;
          lastKey = _text(row['channel_key'],max:2048);
        }
        final body = <String>[
          for (final field in const ['subtitle','description','category','episode_num'])
            if (_text(row[field],max:8192).isNotEmpty) _text(row[field],max:8192),
        ].join('\n');
        final archive = _text(row['catchup_id'],max:8192);
        episodes.add([from,to,title,body,if (archive.isNotEmpty) archive]);
        count++;
      }
      finish();
      aliases.removeWhere((_,v) => v.isEmpty);
      if (schedules.isEmpty) {
        skipped++;
        continue;
      }
      _schedules[key] = (label:label,feed:_url(source['source']),updated:_time(source['last_refresh']),
        data:schedules,aliases:aliases,count:count);
    }
    if (found.contains('iptv_epg_mappings')) {
      for (final r in db.select('SELECT * FROM iptv_epg_mappings ORDER BY locked DESC LIMIT 50000')) {
        final identity = roomByOldId[(_text(r['playlist_id']),_text(r['channel_id']))];
        final target = bindings[(_text(r['epg_source_id']),_text(r['epg_channel_key'],max:2048))];
        if (identity == null || target == null) { skipped++; continue; }
        _pinned[identity] = target;
      }
    }
  }

  /// Caller owns the transaction. Re-import never replaces edited playlists.
  bool _apply(RoomStore store) {
    final db = store._db;
    var changed = false;
    final existing = store.playlists.keys.toSet();
    for (final entry in _schedules.entries) {
      final scope = entry.key,guide = entry.value;
      if (db.select('SELECT 1 FROM imported_guides WHERE scope=?',[scope]).isNotEmpty) continue;
      db.execute('INSERT INTO imported_guides(scope,name,feed,updated) VALUES(?,?,?,?)',
        [scope,guide.label,guide.feed?.toString(),guide.updated]);
      final insert = db.prepare('INSERT INTO guide VALUES(?,?,?)');
      final alias = db.prepare('INSERT INTO guide_names VALUES(?,?,?)');
      try {
        guide.data.forEach((key,value) => insert.execute([scope,key,value]));
        guide.aliases.forEach((key,value) => alias.execute([scope,key,value]));
      } finally {
        insert.close();
        alias.close();
      }
      store.setPreference('guideCount.' + scope,guide.count);
      store.setPreference('guideTime.' + scope,guide.updated);
      store.setPreference('guideSync.' + scope,false);
      changed = true;
    }
    for (final entry in _lists.entries) {
      final key = entry.key, list = entry.value;
      if (!existing.add(key)) continue;
      db.execute('INSERT INTO playlists(id,label,data) VALUES(?,?,?)',
        [key,list.label,jsonEncode(list.entries.map((e) => e.toJson()).toList())]);
      store.setPreference('feed.' + key,list.feed?.toString());
      store.setPreference('feedTime.' + key,list.updated);
      store.setPreference('sync.' + key,false);
      if (!existing.contains(store.preference('playlist'))) store.setPreference('playlist',key);
      for (final room in list.entries.reversed) {
        if (_favorites.contains(room.id.key)) store._save('follow',room,keep:true);
        final mapped = _pinned[room.id.key];
        if (mapped != null) {
          db.execute('INSERT OR IGNORE INTO guide_map(room,name) VALUES(?,?)',[room.id.key,mapped]);
        }
      }
      changed = true;
    }
    final list=_preferredList;
    if (changed && list!=null && existing.contains(list) && store.preference('iptvPopularPlaylist')==null) {
      store.setPreference('iptvPopularPlaylist',list);
    }
    final id=_preferredGuide;
    final prior=store.preference('selectedSourceId');
    if (changed && id!=null && (prior==null || prior==_oldGuide)) {
      final name=store.importedGuides[id];
      if (name!=null) {
        store.setPreference('selectedSourceId',id);
        store.setPreference('selectedSourceName',name);
      }
    }
    return changed;
  }
}
