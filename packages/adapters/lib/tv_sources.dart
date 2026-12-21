part of 'astra_adapters.dart';

/// Metadata for the source manager. Keep network addresses out of row
/// labels, keys, diagnostics and backups of UI state.
typedef TvSourceRow=({
  String scope,String label,bool guide,bool builtin,bool remote,
  int channels,int programmes,int updated,bool automatic,
});

typedef PlaylistRevision=({String id,String label,int row,int updated,bool remote,bool automatic});
typedef GuideRevision=({String id,String label,int row,int updated,Uri? feed});
typedef StationOptions=({bool hidden,bool automatic});

extension TvSources on RoomStore {
  // Compare the source itself, not just its display name. A refresh or
  // a restore can leave the visible title unchanged during a long import.
  List<GuideRevision> guideRevisions({String? only})=>[
    for (final row in _db.select('SELECT rowid AS seq,scope,name,feed,updated FROM imported_guides'+
        (only==null?'':' WHERE scope=?'),[if (only!=null) only]))
      (id:row['scope'] as String,label:row['name'] as String,row:row['seq'] as int,
        updated:row['updated'] as int? ?? 0,feed:TvTransfer._url(row['feed'])),
  ];
  GuideRevision? guideRevision(String scope)=>guideRevisions(only:scope).firstOrNull;

  // Captured before opening a file chooser or starting a network request.
  // Include an explicit removal even if the guide previously had no rows.
  ({Object? time,Object? count,bool removed}) guideCacheRevision(String scope)=>(
    time:preference('guideTime.'+scope),count:preference('guideCount.'+scope),
    removed:scope=='shared' && sharedGuideRemoved,
  );

  // Recheck the same visible source when confirming a destructive action.
  // Apply inside the write lock too, so an intervening refresh cannot swap
  // in another list or programme source with the same name.
  bool Function() sourceGuard(String scope,{required bool guide}) {
    final original=guide?guideRevision(scope):null;
    final playlist=guide && (original!=null || scope=='shared')?null:playlistRevision(scope);
    final cache=guideCacheRevision(scope);
    final automatic=preference('guideSync.'+scope);
    final linked=preference('selectedGuide.'+scope);
    return ()=>guideCacheRevision(scope)==cache && preference('guideSync.'+scope)==automatic &&
        preference('selectedGuide.'+scope)==linked &&
        (!guide || guideRevision(scope)==original) &&
        (playlist==null?guide:playlistRevision(scope)==playlist);
  }

  /// A read-only guard which can also run inside savePlaylist's transaction.
  PlaylistRevision? playlistRevision(String id)=>playlistRevisions(only:id).firstOrNull;

  List<PlaylistRevision> playlistRevisions({String? only}) {
    final rows=_db.select("SELECT p.id,p.label,p.rowid AS seq,f.data AS feed,"
        "t.data AS stamp,s.data AS automatic FROM playlists p "
        "LEFT JOIN preferences f ON f.name='feed.'||p.id "
        "LEFT JOIN preferences t ON t.name='feedTime.'||p.id "
        "LEFT JOIN preferences s ON s.name='sync.'||p.id "+
        (only==null?"ORDER BY p.rowid":"WHERE p.id=?"),[if (only!=null) only]);
    Object? value(Object? raw) {
      if (raw is! String) return null;
      try { return jsonDecode(raw); } on FormatException { return null; }
    }
    return rows.map((row) {
      final id=row['id'] as String;
      final updated=value(row['stamp']);
      return (id:id,label:row['label'] as String,row:row['seq'] as int,
          updated:updated is int?updated:0,automatic:value(row['automatic'])==true,
          remote:id=='builtin-cn' || TvTransfer._url(value(row['feed']))!=null);
    }).toList(growable:false);
  }

  /// Recheck only the edited channels. A second window can apply changes
  /// elsewhere in the same playlist without having its changes overwritten.
  bool saveStationOptions(PlaylistRevision expected,
      Map<String,({StationOptions before,StationOptions after})> edits,
      {required bool Function() current}) {
    if (edits.isEmpty) return true;
    var saved=false;
    _write(() {
      final id=expected.id;
      if (!current() || playlistRevision(id)!=expected) return;
      final row=_db.select('SELECT data FROM playlists WHERE id=?',[id]).single;
      final list=jsonDecode(row['data'] as String) as List;
      final seen=<String>{};
      for (final data in list.cast<Json>()) {
        // Avoid constructing playback metadata for every untouched station.
        final code=data['roomId'];
        if (code is String && !edits.containsKey('iptv:'+code.trim())) continue;
        final room=Room.read(data);
        final change=edits[room.id.key];
        if (change==null) continue;
        if (!seen.add(room.id.key) || room.station.hidden!=change.before.hidden ||
            room.station.autoUpdate!=change.before.automatic) return;
        final raw=data['station'];
        final station=<String,Object?>{if (raw is Json) ...raw};
        if (change.after.hidden) { station['hidden']=true; } else { station.remove('hidden'); }
        if (change.after.automatic) { station.remove('autoUpdate'); } else { station['autoUpdate']=false; }
        if (station.isEmpty) { data.remove('station'); } else { data['station']=station; }
      }
      if (seen.length!=edits.length) return;
      _db.execute('UPDATE playlists SET data=? WHERE id=?',[jsonEncode(list),id]);
      _forgetChannels(id);
      saved=true;
    });
    return saved;
  }

  // The popular page falls back to the first network list, then local
  // lists, in display order. Changing the TV selection must not move it.
  static int _compareList(bool remoteA,String a,bool remoteB,String b) {
    if (remoteA!=remoteB) return remoteA?-1:1;
    final order=a.toLowerCase().compareTo(b.toLowerCase());
    return order!=0?order:a.compareTo(b);
  }

  String firstImportedPlaylist(Map<String,String> known) {
    final entries=known.entries.where((e)=>e.key!='builtin-cn').toList();
    if (entries.length<2) return entries.firstOrNull?.key??'';
    final remote={for (final e in playlistRevisions()) if (e.remote) e.id};
    entries.sort((a,b)=>_compareList(remote.contains(a.key),a.value,remote.contains(b.key),b.value));
    return entries.first.key;
  }

  Map<String,int> _playlistSizes() {
    // Do not materialise every Room and header map just to render the count.
    try {
      return {
        for(final row in _db.select('SELECT id,CASE WHEN json_valid(data) THEN '
            'json_array_length(data) ELSE 0 END AS n FROM playlists'))
          row['id'] as String:(row['n'] as int?)??0,
      };
    } on SqliteException {
      // Hosts using an older SQLite build can lack the JSON functions.
      final sizes=<String,int>{};
      for(final row in _db.select('SELECT id,data FROM playlists')) {
        try {
          final value=jsonDecode(row['data'] as String);
          sizes[row['id'] as String]=value is List?value.length:0;
        } on FormatException { sizes[row['id'] as String]=0; }
      }
      return sizes;
    }
  }

  bool get sharedGuideRemoved=>preference('guideRemoved.shared')==true;

  List<TvSourceRow> televisionSources() {
    final lists=playlists;
    final external={
      for(final row in _db.select('SELECT scope,name,feed FROM imported_guides'))
        row['scope'] as String:(label:row['name'] as String,
            remote:TvTransfer._url(row['feed'])!=null),
    };
    final counts=_playlistSizes();
    // Read each batch once. In particular never decode entire channel
    // arrays again for every list displayed on the settings page.
    final options=<String,Object?>{};
    for(final row in _db.select("SELECT name,data FROM preferences WHERE "
        "name GLOB 'feed.*' OR name GLOB 'feedTime.*' OR name GLOB 'sync.*' OR "
        "name GLOB 'guideCount.*' OR name GLOB 'guideTime.*' OR name GLOB 'guideSync.*'")) {
      try {options[row['name'] as String]=jsonDecode(row['data'] as String);}
      on FormatException {continue;}
    }
    final stationCounts={
      for(final r in _db.select('SELECT scope,COUNT(*) AS n FROM guide GROUP BY scope'))
        r['scope'] as String:r['n'] as int,
    };
    int number(String name) {
      final n=options[name];
      return n is int && n>0?n:0;
    }
    final result=<TvSourceRow>[];
    for(final e in lists.entries) {
      final id=e.key,base=id=='builtin-cn';
      final url=TvTransfer._url(options['feed.'+id]);
      result.add((scope:id,label:e.value,guide:false,builtin:base,
        remote:base||url!=null,channels:counts[id]??0,programmes:0,
        updated:number('feedTime.'+id),automatic:(base || url!=null) && options['sync.'+id]==true));
    }
    result.sort((a,b)=>a.builtin!=b.builtin?(a.builtin?-1:1):
        _compareList(a.remote,a.label,b.remote,b.label));
    void addGuide(String id,String name,{bool builtin=false}) {
      final online=builtin || external[id]?.remote==true;
      result.add((scope:id,label:name,guide:true,builtin:builtin,remote:online,
        channels:stationCounts[id]??0,programmes:number('guideCount.'+id),
        updated:number('guideTime.'+id),automatic:online && options['guideSync.'+id]==true));
    }
    if(stationCounts.containsKey('shared') && !sharedGuideRemoved) {
      addGuide('shared','默认节目单',builtin:true);
    }
    for(final e in external.entries) {addGuide(e.key,e.value.label);}
    for(final e in lists.entries) {
      if(stationCounts.containsKey(e.key) && !external.containsKey(e.key))addGuide(e.key,e.value);
    }
    return result;
  }

  /// A local XMLTV file belongs to a list but removing the file must not
  /// change that list's rooms, other XMLTV sources or corresponding bindings.
  void removeCachedGuide(String scope,{bool Function()? current}) {
    _write((){
      if (current!=null && !current()) throw const Failure(Problem.cancelled,'同步设置已更改，请重新打开');
      if(scope!='shared' && !playlists.containsKey(scope))return;
      if(importedGuides.containsKey(scope))return;
      _dropGuideRefs(scope);
      _db.execute('DELETE FROM guide WHERE scope=?',[scope]);
      _db.execute('DELETE FROM guide_names WHERE scope=?',[scope]);
      _db.execute('DELETE FROM preferences WHERE name IN (?,?,?)',
        ['guideCount.'+scope,'guideTime.'+scope,'guideSync.'+scope]);
      if(scope=='shared') {
        setPreference('guideRemoved.shared',true);
      } else if(preference('selectedGuide.'+scope)=='') {
        setPreference('selectedGuide.'+scope,null);
      }
    });
  }
}
