part of 'astra_adapters.dart';

typedef _OldList = ({String label,Uri? feed,int? updated,List<Room> entries});
typedef _Schedule = ({
  String label,Uri? feed,int? updated,
  Map<String,String> data,Map<String,String> aliases,int count,
});

/// Both the six optional SQLite tables and portable v4 attachments use the
/// same review and merge. Importing addresses always requires a separate choice.
final class TvTransfer {
  TvTransfer._();
  static const tables = {
    'iptv_playlists','iptv_channels','iptv_epg_sources',
    'iptv_epg_channels','iptv_epg_programmes','iptv_epg_mappings',
  };
  final _lists = <String,_OldList>{};
  final _schedules = <String,_Schedule>{};
  final _bindings=<String,_GuideRef>{};
  final _canonical=<String,Map<String,String>>{};
  final _choices=<String,String>{};
  final _formats=<String,String>{};
  String? _activeList;
  int get mappings=>_bindings.length;
  int get pending=>_schedules.values.where((g)=>g.data.isEmpty && g.feed!=null).length;
  int get localPending=>_schedules.values.where((g)=>g.data.isEmpty && g.feed==null).length;
  int get favorites=>_favorites.length;
  int existingLists(RoomStore store) =>
      store.playlists.keys.where(_lists.containsKey).length-_emptySubscriptions(store).length;
  String? _preferredList,_preferredGuide;
  String _oldGuide='';
  final _favorites = <String>{};
  bool _completeArchive=false;
  bool get canReplace => _completeArchive && skipped==0 && _lists.isNotEmpty &&
      _lists.values.every((list)=>list.entries.isNotEmpty);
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
    if (stream) return Station.isMediaUri(uri) ? uri : null;
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
    return const {'https','http'}.contains(uri.scheme) ? uri : null;
  }

  // The main database stores microseconds. The separate 3.x television
  // database used Unix seconds (and its reader also accepted ISO dates).
  // Portable JSON already uses milliseconds and never passes through here.
  static int? _time(Object? value,{required bool classic}) {
    if (classic && value is String && value.length<=64) {
      return DateTime.tryParse(value.trim())?.millisecondsSinceEpoch;
    }
    if (value is! int) return null;
    if (classic) return value>=-8640000000000 && value<=8640000000000?value*1000:null;
    return value>=-8640000000000000000 && value<=8640000000000000000?value~/1000:null;
  }

  /// The caller supplies the one read-only database selected for import.
  /// Neither an adjacent playlist file nor a settings database is required.
  static TvTransfer? readClassic(Database db,Set<String> tables,{DateTime? now}) {
    if (!tables.containsAll(const {'providers','channels'})) return null;
    final transfer=TvTransfer._();
    try {
      transfer._load(db,tables,classicSince:(now??DateTime.now()).subtract(const Duration(days:2)));
      return transfer;
    } on SqliteException {
      // A partial optional guide schema must not hide ordinary stations.
      return transfer._keepStations();
    } on FormatException {
      return transfer._keepStations();
    }
  }

  static TvTransfer? read(Database db,Set<String> present,Set<String> handled) {
    final found = present.intersection(tables);
    if (found.isEmpty) return null;
    final transfer = TvTransfer._();
    try {
      transfer._load(db,found,settings:present.contains('settings'));
      if (found.containsAll({'iptv_playlists','iptv_channels'})) {
        handled.addAll({'iptv_playlists','iptv_channels'});
      }
      if (found.contains('iptv_epg_sources')) {
        handled.addAll(found.where((k) => k.startsWith('iptv_epg_')));
      }
    } on SqliteException {
      // A different optional IPTV schema must not block follows and history.
      return transfer._keepStations(handled);
    } on FormatException {
      return transfer._keepStations(handled);
    }
    return transfer;
  }

  bool _channelsLoaded=false;

  TvTransfer? _keepStations([Set<String>? handled]) {
    if (!_channelsLoaded || _lists.isEmpty) return null;
    // Keep only a fully decoded section. A half-read schedule cannot
    // safely determine the default source or which bindings are locked.
    _schedules.clear();
    _canonical.clear();
    _bindings.clear();
    _preferredGuide=null;
    skipped++;
    handled?.addAll(const {'iptv_playlists','iptv_channels'});
    return this;
  }

  void _load(Database db,Set<String> found,{DateTime? classicSince,bool settings=false}) {
    final classic=classicSince!=null;
    int? millis(Object? value)=>_time(value,classic:classic);
    bool flag(Object? value,{bool fallback=false})=>value is num?value!=0:fallback;
    String preference(String key) {
      if (!settings) return '';
      final raw=db.select('SELECT value FROM settings WHERE key=? LIMIT 1',[key]).firstOrNull?['value'];
      if (raw is! String || raw.length>4096) return '';
      try {return _text(jsonDecode(raw));} on FormatException {return '';}
    }
    Set<String> columns(String table)=>db.select('PRAGMA table_info($table)')
        .map((row)=>row['name'] as String).toSet();
    final wanted=preference('iptvPopularPlaylist');
    _oldGuide=preference('selectedSourceId');
    final lists = <String,String>{};
    final roomByOldId = <(String,String),String>{};
    if (classic || found.contains('iptv_playlists') && found.contains('iptv_channels')) {
      const ordinary="lower(trim(type)) IN ('m3u','.m3u','m3u8','.m3u8','txt','.txt')";
      // 3.x walked rowid. The later store writes a new position on every
      // sync, while sort_order can still be the value of the old channel.
      final fields=classic?columns('providers'):const <String>{};
      final source=fields.contains('url')?"CASE WHEN $ordinary THEN COALESCE(url,'') ELSE '' END":"''";
      final stamp=fields.contains('last_refresh')?'last_refresh':'NULL';
      final providers=db.select(classic
          ? "SELECT id,name,type AS format,$source AS source,$stamp AS last_refresh FROM providers "
            "WHERE id NOT IN ('88888','builtin-cn') ORDER BY rowid LIMIT 1001"
          : "SELECT id,name,format,source,last_refresh FROM iptv_playlists "
            "WHERE id NOT IN ('88888','builtin-cn') ORDER BY position LIMIT 1001");
      if (providers.length>1000) throw const FormatException('播放列表过多');
      for (final r in providers) {
        final old = _text(r['id']);
        final format=_text(r['format']).toLowerCase().replaceFirst(RegExp(r'^\.'),'');
        if (old.isEmpty || lists.containsKey(old) ||
            !const {'m3u','m3u8','txt'}.contains(format)) { skipped++; continue; }
        final feed = _url(r['source']);
        final key = 'neon-tv-' + _hash([old,r['source']]);
        lists[old] = key;
        _formats[key]=format=='txt'?'txt':'m3u';
        if (old==wanted) _preferredList=key;
        final name = _text(r['name']);
        _lists[key] = (label:name.isEmpty ? '导入的播放列表' : name,
            feed:feed,updated:millis(r['last_refresh']),entries:<Room>[]);
      }
      // 3.x treated absent per-channel fields as defaults. Project only
      // known column names, including on a database predating catch-up.
      final supplied=classic?columns('channels'):const <String>{};
      final optional=[
        for (final field in const ['tvg_id','tvg_name','tvg_logo','group_title','channel_number',
            'stream_type','catchup_mode','catchup_source','catchup_days','catchup_correction_hours',
            'favorite','hidden']) if (supplied.contains(field)) ',$field',
        if (supplied.contains('is_auto_update')) ',is_auto_update AS auto_update',
        if (supplied.contains('http_headers_json')) ',http_headers_json AS http_headers',
      ].join();
      final rows=db.select(classic
          ? 'SELECT id,provider_id AS playlist_id,name,stream_url$optional FROM channels '
            "WHERE provider_id IN (SELECT id FROM providers WHERE $ordinary AND id NOT IN ('88888','builtin-cn')) "
            'ORDER BY provider_id,rowid LIMIT 50001'
          : 'SELECT * FROM iptv_channels ORDER BY playlist_id,position LIMIT 50001');
      if (rows.length > 50000) throw const FormatException('频道数量过多');
      for (final row in rows) {
        final r=classic?Map<String,Object?>.of(row):row;
        final owner = _text(r['playlist_id']),old = _text(r['id']);
        if (owner=='88888' || owner=='builtin-cn') continue;
        final key = lists[owner],link = _url(r['stream_url'],stream:true);
        final name = _text(r['name']),group = _text(r['group_title']);
        if (key==null || link==null || old.isEmpty || roomByOldId.containsKey((owner,old))) {
          skipped++;
          continue;
        }
        final station = Station.read({
          'type':r['stream_type'],'autoUpdate':flag(r['auto_update'],fallback:true),
          'mode':r['catchup_mode'],'template':_TvArchive._template(r['catchup_source'],mode:r['catchup_mode']),
          'days':r['catchup_days'],
          'adjust':r['catchup_correction_hours'],'headers':r['http_headers'],
          'alias':r['tvg_name'],'number':r['channel_number'],'hidden':flag(r['hidden']),
        });
        final id = RoomId('iptv',_hash([key,old]));
        final channel = Room(id,name:name.isEmpty?link.host:name,title:group,group:group,avatar:_url(r['tvg_logo']),
          playlist:key,link:link,programmeId:_text(r['tvg_id'],max:1024),status:Broadcast.live,station:station);
        _lists[key]!.entries.add(channel);
        roomByOldId[(owner,old)] = id.key;
        if (flag(r['favorite'])) _favorites.add(id.key);
      }
      _lists.removeWhere((_,list) {
        if (list.entries.isNotEmpty || list.feed!=null) return false;
        skipped++;
        return true;
      });
      _channelsLoaded=true;
    }
    final prefix=classic?'':'iptv_';
    if (!found.contains(prefix+'epg_sources')) return;
    final sources=<String,String>{};
    final guideFields=classic?columns('epg_sources'):const <String>{};
    final origin=guideFields.contains('url')?'url':"''";
    final last=guideFields.contains('last_refresh')?'last_refresh':'NULL';
    final titleColumn=classic && !columns('epg_channels').contains('display_name')?'channel_id':'display_name';
    final programmeFields=classic?columns('epg_programmes'):const <String>{};
    final extras=[
      for (final field in const ['subtitle','description','category','episode_num','catchup_id'])
        programmeFields.contains(field)?field:'NULL AS $field',
    ].join(',');
    final feeds=db.select(classic
        ? 'SELECT id,name,$origin AS source,$last AS last_refresh FROM epg_sources ORDER BY rowid LIMIT 201'
        : 'SELECT id,name,source,last_refresh FROM iptv_epg_sources ORDER BY position LIMIT 201');
    if (feeds.length > 200) throw const FormatException('节目源过多');
    int remaining = 400000;
    for (final source in feeds) {
      final old = _text(source['id']);
      if (old.isEmpty || sources.containsKey(old)) { skipped++; continue; }
      final key = 'tv-' + _hash([old,source['source']]);
      if (old==_oldGuide) _preferredGuide=key;
      final suffix = key.substring(3,11);
      final name = _text(source['name']);
      final label = name.isEmpty ? '导入的节目源' : name;
      final names = <String,String>{};
      if (found.contains(prefix+'epg_channels')) {
        final channels=db.select(classic
            ? 'SELECT channel_id,$titleColumn AS display_name FROM epg_channels WHERE source_id=? ORDER BY rowid LIMIT 50001'
            : 'SELECT channel_id,display_name FROM iptv_epg_channels WHERE source_id=? ORDER BY position LIMIT 50001',[old]);
        if (channels.length > 50000) throw const FormatException('节目单频道过多');
        for (final r in channels) {
          final id = _text(r['channel_id'],max:1024);
          if (id.isNotEmpty) names[id] = _text(r['display_name']);
        }
      }
      final schedules = <String,String>{},aliases = <String,String>{};
      int count=0;
      // Before schema 7 the guide reference was the raw channel ID. Both
      // forms can be present in one database after an upgrade.
      final ids=<String,String>{};
      String channel='';
      final episodes=<List<Object>>[];
      var reorder=false;
      void finish() {
        if (episodes.isEmpty) return;
        final prior=ids[channel];
        if (prior!=null) {
          final earlier=(jsonDecode(schedules[prior]!) as List).cast<List>();
          episodes.addAll(earlier.map((row)=>row.cast<Object>()));
          reorder=true;
        }
        if (reorder) episodes.sort((a,b)=>(a.first as int).compareTo(b.first as int));
        final display=names[channel];
        final base=(display==null || display.isEmpty || display==channel?channel:display+' · '+channel)
            +' · '+label+' ['+suffix+']';
        // A composite display label can equal another channel's literal id.
        var title=prior??base;
        for (var n=2;prior==null && schedules.containsKey(title);n++) {
          title=base+' ('+n.toString()+')';
        }
        schedules[title]=jsonEncode(episodes);
        ids[channel]=title;
        for (final alias in {channel,?display}) {
          if (alias.isEmpty) continue;
          aliases[alias]=aliases.containsKey(alias) && aliases[alias]!=title?'':title;
        }
        episodes.clear();
        reorder=false;
      }
      if (found.contains(prefix+'epg_programmes')) {
        final since=classicSince?.millisecondsSinceEpoch;
        final records=since!=null
            ? db.select('SELECT epg_channel_id AS channel_id,start,stop,title,$extras '
                'FROM epg_programmes WHERE source_id=? '
                "AND (typeof(stop)<>'integer' OR stop>=?) ORDER BY epg_channel_id,start LIMIT ?",
                [old,since~/1000,remaining+1])
            : db.select('SELECT channel_id,start,stop,title,subtitle,description,category,episode_num,'
                'catchup_id FROM iptv_epg_programmes WHERE source_id=? ORDER BY channel_id,start LIMIT ?',
                [old,remaining+1]);
        if (records.length>remaining) throw const FormatException('节目数量过多');
        remaining-=records.length;
        for (final row in records) {
          final id=classic?_TvArchive._channelId(old,row['channel_id']):_text(row['channel_id'],max:1024);
          final from=millis(row['start']),to=millis(row['stop']);
          final title=_text(row['title'],max:2048);
          if (id.isEmpty || title.isEmpty || from==null || to==null || to<=from) { skipped++; continue; }
          if (since!=null && to<since) continue;
          final body=<String>[
            for (final field in const ['subtitle','description','category','episode_num'])
              if (_text(row[field],max:8192).isNotEmpty) _text(row[field],max:8192),
          ].join('\n');
          final archive=_text(row['catchup_id'],max:8192);
          if (channel!=id) {
            finish();
            channel=id;
          }
          if (episodes.isNotEmpty && from<(episodes.last.first as int)) reorder=true;
          episodes.add([from,to,title,body,if (archive.isNotEmpty) archive]);
          count++;
        }
        finish();
      }
      aliases.removeWhere((_,v) => v.isEmpty);
      final feed=_url(source['source']);
      // An expired local schedule may still own locked mappings. Keep the
      // same identity as a later v4 import, awaiting a user-selected file.
      final local=_TvArchive._legacyGuideFile(source['source']) ||
          names.isNotEmpty && (source['source']==null || source['source']=='');
      if (schedules.isEmpty && feed==null && !(local && _TvArchive._localGuide(key,label))) {
        skipped++;
        continue;
      }
      sources[old]=key;
      _canonical[key]=ids;
      _schedules[key] = (label:label,feed:feed,updated:feed==null && schedules.isEmpty?null:millis(source['last_refresh']),
        data:schedules,aliases:aliases,count:count);
    }
    if (found.contains(prefix+'epg_mappings')) {
      final available=classic?columns('epg_mappings'):const <String>{};
      final kind=available.contains('source')?"COALESCE(source,'auto')":"'auto'";
      final lock=available.contains('locked')?'locked':'0';
      final rows=db.select(classic
          ? 'SELECT provider_id AS playlist_id,channel_id,epg_source_id,epg_channel_id AS epg_channel_key,'
            '$kind AS origin,$lock AS locked FROM epg_mappings ORDER BY locked DESC,rowid LIMIT 50001'
          : 'SELECT * FROM iptv_epg_mappings ORDER BY locked DESC LIMIT 50001');
      if (rows.length>50000) throw const FormatException('频道数量过多');
      for (final r in rows) {
        final identity = roomByOldId[(_text(r['playlist_id']),_text(r['channel_id']))];
        final owner=_text(r['epg_source_id']);
        if (r['playlist_id']=='88888' || r['playlist_id']=='builtin-cn') continue;
        _bind(identity,sources[owner],owner,r['epg_channel_key'],r['origin'],flag(r['locked']));
      }
    }
  }

  void _bind(String? identity,String? scope,String source,Object? key,Object? origin,bool locked) {
    final id=_TvArchive._channelId(source,key);
    if (identity==null || scope==null || id.isEmpty) { skipped++; return; }
    final kind=switch(origin) {
      'manual'=>'manual','suggested'=>'suggested','auto'=>'auto',_=>'imported',
    };
    final prior=_bindings[identity];
    if (prior!=null) {
      // Either input order lost one row. Report both orders equally so
      // conflicting bindings can never pass a complete-replacement check.
      skipped++;
      if (prior.locked || !locked) return;
    }
    _bindings[identity]=(scope:scope,channel:id,origin:kind,locked:locked);
  }

  Set<String> _emptySubscriptions(RoomStore store) {
    final result=<String>{};
    for (final row in store._db.select("SELECT id FROM playlists WHERE data='[]'")) {
      final key=row['id'] as String;
      final incoming=_lists[key];
      if (incoming!=null && incoming.entries.isNotEmpty && incoming.feed!=null &&
          _url(store.preference('feed.'+key))==incoming.feed) result.add(key);
    }
    return result;
  }

  // A source may be re-imported by either its label or the suggested name
  // of a selected file. Keep separate namespaces for playlists and guides.
  static String _sourceName(String label)=>SharedDocument.suggestedName(label).toLowerCase();
  static String _availableName(String label,Set<String> used) {
    if (used.add(_sourceName(label))) return label;
    final stem=StringBuffer();
    for (final rune in label.runes) {
      if (stem.length+(rune>0xffff?2:1)>108) break;
      stem.writeCharCode(rune);
    }
    for (var n=2;;n++) {
      final candidate='$stem ($n)';
      if (used.add(_sourceName(candidate))) return candidate;
    }
  }

  /// Preview only. Applying a merge calls the same allocator again inside
  /// the write transaction, so a newer local source always keeps its name.
  int renamedSources(RoomStore store)=>_names(store,store.playlists,store.importedGuides).renamed;

  ({Map<String,String> lists,Map<String,String> guides,Map<String,String> scopes,int renamed})
      _names(RoomStore store,Map<String,String> local,Map<String,String> labels) {
    final lists=<String,String>{},guides=<String,String>{},scopes=<String,String>{};
    var renamed=0;
    final usedLists=local.values.map(_sourceName).toSet();
    for (final entry in _lists.entries) {
      if (local.containsKey(entry.key)) continue;
      final requested=entry.value.label;
      final name=_availableName(requested,usedLists);
      if (name!=requested) renamed++;
      lists[entry.key]=name;
    }
    final usedGuides=labels.values.map(_sourceName).toSet();
    // Neon permits more than one named guide for the same URL. Match by
    // address only across a one-to-one pair, never between two incoming
    // guides. Otherwise a locked channel can silently play the wrong replay.
    final feeds=<String,Uri?>{};
    final uniqueLocal=<Uri,String?>{};
    for (final row in store.guideRevisions()) {
      final feed=row.feed;
      feeds[row.id]=feed;
      if (feed!=null) uniqueLocal[feed]=uniqueLocal.containsKey(feed)?null:row.id;
    }
    final seen=<Uri>{};
    for (final guide in _schedules.values) {
      final feed=guide.feed;
      if (feed!=null && !seen.add(feed)) uniqueLocal.remove(feed);
    }
    for (final entry in _schedules.entries) {
      final incoming=entry.key,guide=entry.value;
      final feed=guide.feed;
      final same=feeds.containsKey(incoming) && feeds[incoming]==feed;
      final prior=same?incoming:uniqueLocal[feed];
      var scope=prior??incoming;
      if (prior==null && labels.containsKey(incoming)) {
        // The original ID may now point to a subscription instead of a
        // local file (or vice versa). Preserve its existing bindings.
        scope='tv-'+_hash(['restored-guide',incoming,feed?.toString()]);
        if (_schedules.containsKey(scope) ||
            labels.containsKey(scope) && feeds[scope]!=feed) throw const TransferChanged();
      }
      scopes[incoming]=scope;
      if (feeds.containsKey(scope)) continue;
      feeds[scope]=feed;
      final name=_availableName(guide.label,usedGuides);
      if (name!=guide.label) renamed++;
      guides[scope]=name;
    }
    return (lists:lists,guides:guides,scopes:scopes,renamed:renamed);
  }

  /// Caller owns the transaction. Only an empty subscription may accept
  /// channels after a previous portable import brought across just its URL.
  bool _apply(RoomStore store) {
    final db = store._db;
    var changed = false;
    final local=store.playlists;
    final existing = local.keys.toSet();
    final fill=_emptySubscriptions(store);
    final hadActive=existing.contains(store.preference('playlist'));
    // Native v4 exports preserve channel ids. Do not let a crafted collision
    // redirect an existing channel, including one in the built-in list.
    if (fill.isNotEmpty || _lists.keys.any((key)=>!existing.contains(key))) {
      final taken=<String>{};
      for (final id in existing) {
        for (final room in store.channels(id,includeHidden:true)) taken.add(room.id.key);
      }
      for (final list in _lists.entries) {
        if (existing.contains(list.key) && !fill.contains(list.key)) continue;
        for (final room in list.value.entries) {
          if (!taken.add(room.id.key)) throw const FormatException('频道编号与本机已有频道冲突');
        }
      }
    }
    final labels=store.importedGuides;
    final names=_names(store,local,labels);
    final scopes=names.scopes;
    final selectedGuide=store.preference('selectedSourceId');
    final keepGuide=labels.containsKey(selectedGuide);
    for (final entry in _schedules.entries) {
      final incoming=entry.key,guide=entry.value;
      final scope=scopes[incoming]!;
      final known=labels.containsKey(scope);
      if (known) {
        // Portable exports deliberately carry no XMLTV rows. A later
        // database import can populate the same feed without changing its
        // local selection, binding, label or automatic refresh policy.
        if (guide.data.isEmpty || !scope.startsWith('tv-') || scope.length<11 ||
            db.select('SELECT 1 FROM guide WHERE scope=? LIMIT 1',[scope]).isNotEmpty) continue;
        db.execute('UPDATE imported_guides SET updated=COALESCE(?,updated) WHERE scope=?',
            [guide.updated,scope]);
      } else {
        labels[scope]=names.guides[scope]!;
        db.execute('INSERT INTO imported_guides(scope,name,feed,updated) VALUES(?,?,?,?)',
          [scope,labels[scope],guide.feed?.toString(),guide.updated]);
      }
      final oldTag=' · '+guide.label+' ['+incoming.substring(3,11)+']';
      final tag=' · '+labels[scope]!+' ['+scope.substring(3,11)+']';
      String name(String original) {
        if (tag==oldTag) return original;
        final at=original.lastIndexOf(oldTag);
        return at<0?original:original.replaceRange(at,at+oldTag.length,tag);
      }
      final insert = db.prepare('INSERT INTO guide VALUES(?,?,?)');
      final alias = db.prepare('INSERT OR REPLACE INTO guide_names VALUES(?,?,?)');
      try {
        guide.data.forEach((key,value) => insert.execute([scope,name(key),value]));
        guide.aliases.forEach((key,value) => alias.execute([scope,key,name(value)]));
      } finally {
        insert.close();
        alias.close();
      }
      final ids=_canonical[incoming]??const <String,String>{};
      store._indexGuide(scope,ids.map((id,title)=>MapEntry(id,name(title))));
      store.setPreference('guideCount.' + scope,guide.count);
      store.setPreference('guideTime.' + scope,guide.count==0?null:guide.updated);
      if (!known) store.setPreference('guideSync.' + scope,false);
      changed = true;
    }
    // Empty subscriptions can still have a binding from an earlier sync.
    // Replacement already removed the rows owned by the replaced lists.
    final bound=<String>{
      if (_bindings.isNotEmpty)
        for (final row in db.select('SELECT room FROM guide_bindings UNION ALL SELECT room FROM guide_map'))
          row['room'] as String,
    };
    for (final entry in _lists.entries) {
      final key = entry.key, list = entry.value;
      final fresh=existing.add(key);
      if (!fresh && !fill.contains(key)) continue;
      final data=jsonEncode(list.entries.map((e)=>e.toJson()).toList());
      if (fresh) {
        db.execute('INSERT INTO playlists(id,label,data) VALUES(?,?,?)',[key,names.lists[key]!,data]);
        store.setPreference('feed.' + key,list.feed?.toString());
        store.setPreference('sync.' + key,false);
        store.setPreference('feedFormat.' + key,_formats[key]??'m3u');
        final choice=_choices[key];
        if (choice!=null && (choice.isEmpty || scopes.containsKey(choice))) {
          store.setPreference('selectedGuide.'+key,choice.isEmpty?'':scopes[choice]);
        }
      } else {
        db.execute('UPDATE playlists SET data=? WHERE id=?',[data,key]);
      }
      store._forgetChannels(key);
      if (fresh || list.updated!=null) store.setPreference('feedTime.' + key,list.updated);
      if (!existing.contains(store.preference('playlist'))) store.setPreference('playlist',key);
      for (final room in list.entries.reversed) {
        if (_favorites.contains(room.id.key)) store._save('follow',room,keep:true);
        final mapped=_bindings[room.id.key];
        if (mapped==null || bound.contains(room.id.key)) continue;
        final scope=mapped.scope==key || mapped.scope=='shared'?mapped.scope:scopes[mapped.scope];
        if (scope!=null) store._putGuideRef(room.id.key,(
          scope:scope,channel:mapped.channel,origin:mapped.origin,locked:mapped.locked));

      }
      changed = true;
    }
    if (changed && !hadActive && existing.contains(_activeList)) store.setPreference('playlist',_activeList);
    final list=_preferredList;
    if (changed && list!=null && existing.contains(list) && store.preference('iptvPopularPlaylist')==null) {
      store.setPreference('iptvPopularPlaylist',list);
    }
    final id=scopes[_preferredGuide];
    if (changed && id!=null && !keepGuide &&
        (selectedGuide==null || selectedGuide=='' || selectedGuide==_oldGuide)) {
      final name=store.importedGuides[id];
      if (name!=null) {
        store.setPreference('selectedSourceId',id);
        store.setPreference('selectedSourceName',name);
      }
    }
    return changed;
  }
}
