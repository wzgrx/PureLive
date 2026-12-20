part of 'astra_adapters.dart';

typedef _GuideRef = ({String scope,String channel,String origin,bool locked});

// One index per loaded source, containing channel names only. The programme
// JSON for a whole week can be large, so fetch only the winning row.
final _guideLookups=Expando<Map<String,_StationIndex>>();
final _guideConnectionVersion=Expando<int>();

final class _StationIndex {
  final _ids=<String,String>{};
  final _names=<String,String>{};
  final _short=<String,String>{};
  final _matches=<String,String?>{};

  static final _punctuation=RegExp(r'[^\p{L}\p{N}+]',unicode:true);
  static final _route=RegExp(r'\s*[(（]线路\s*\d+[)）]\s*$');
  static final _suffix=RegExp(r'(?:综合|超高清|高清|超清|电视台|频道|hd)+$');
  static final _numbers=RegExp(r'[0-9]+(?:k|plus)?|\+');

  // Legacy TXT imports appended a route number without keeping tvg-name.
  static String _key(String text)=>text.replaceFirst(_route,'').toLowerCase()
      .replaceAll('＋','+').replaceAll(_punctuation,'');
  static String _shortName(String key)=>key.replaceFirst(_suffix,'');
  static String _number(String key)=>_numbers.allMatches(key).map((m)=>m[0]).join('|');
  static bool hasName(String text)=>_shortName(_key(text)).isNotEmpty;

  // Multiple display names of one channel count once. An ambiguous alias
  // stays ambiguous regardless of row order or a third matching spelling.
  static void _add(Map<String,String> index,String key,String row) {
    if (key.isEmpty || key=='+') return;
    final current=index[key];
    index[key]=current==null || current==row?row:'';
  }

  void id(String raw,String row) {
    _add(_ids,raw.trim().toLowerCase(),row);
    alias(raw,row);
  }

  void alias(String raw,String row) {
    final key=_key(raw);
    _add(_names,key,row);
    _add(_short,_shortName(key),row);
  }

  String? byId(String id)=>_ids[id.trim().toLowerCase()];

  String? byName(Iterable<String> names) {
    final keys=names.map(_key).where((s)=>_shortName(s).isNotEmpty).toSet();
    for (final key in keys) {
      final exact=_names[key];
      if (exact!=null) return exact;
    }
    for (final key in keys) {
      final compact=_short[_shortName(key)];
      if (compact!=null) return compact;
    }
    return null;
  }

  // Only try containment after exact matches in every source. Never match
  // CCTV-1 with CCTV-11 or CCTV-5 with CCTV-5+ via a shared prefix.
  String? contained(String text) {
    final key=_shortName(_key(text));
    if (key.length<2) return null;
    if (_matches.containsKey(key)) return _matches[key];
    final digits=_number(key);
    String? match;
    for (final entry in _short.entries) {
      final name=entry.key;
      if (name.length<2 || !(name.contains(key) || key.contains(name)) ||
          _number(name)!=digits) continue;
      if (entry.value.isEmpty || match!=null && match!=entry.value) {
        match=null;
        break;
      }
      match=entry.value;
    }
    if (_matches.length>=2048) _matches.clear();
    return _matches[key]=match;
  }
}

/// Keep the XMLTV channel id separate from its translated display name. A
/// restored source can have no programme rows until its first manual sync.
extension _StationMapping on RoomStore {
  void _indexGuide(String scope,Map<String,String> ids) {
    _guideLookups[this]?.remove(scope);
    _db.execute('DELETE FROM guide_channel_ids WHERE scope=?',[scope]);
    if (ids.isEmpty) return;
    final statement=_db.prepare('INSERT INTO guide_channel_ids(scope,channel,name) VALUES(?,?,?)');
    try {
      ids.forEach((raw,title)=>statement.execute([scope,raw,title]));
    } finally {
      statement.close();
    }
  }

  void _dropGuideRefs(String scope) {
    _guideLookups[this]?.remove(scope);
    _db.execute('DELETE FROM guide_channel_ids WHERE scope=?',[scope]);
    _db.execute('DELETE FROM guide_bindings WHERE scope=?',[scope]);
  }

  void _putGuideRef(String room,_GuideRef ref) {
    _db.execute('INSERT OR REPLACE INTO guide_bindings(room,scope,channel,origin,locked) VALUES(?,?,?,?,?)',
        [room,ref.scope,ref.channel,ref.origin,ref.locked?1:0]);
  }

  static _GuideRef _refFrom(Map<String,dynamic> row) => (
    scope:row['scope'] as String,channel:row['channel'] as String,
    origin:row['origin'] as String,locked:row['locked']==1,
  );

  _StationIndex _stationIndex(String scope) {
    final loaded=_guideLookups[this]??=<String,_StationIndex>{};
    return loaded.putIfAbsent(scope,(){
      final index=_StationIndex();
      // Imported names have a human-readable source suffix. Do not include
      // that suffix when comparing ids or station names.
      final external=scope.startsWith('tv-');
      for (final row in _db.select(external?
          'SELECT channel,name FROM guide_channel_ids WHERE scope=?':
          'SELECT name AS channel,name FROM guide WHERE scope=?',[scope])) {
        index.id(row['channel'] as String,row['name'] as String);
      }
      for (final row in _db.select('SELECT alias,name FROM guide_names WHERE scope=?',[scope])) {
        index.alias(row['alias'] as String,row['name'] as String);
      }
      return index;
    });
  }

  List<Programme> _stationProgrammes(String playlist,Room channel,List<String> aliases) {
    List<Programme> decode(String data)=>
        (jsonDecode(data) as List).cast<List>().map(Programme.decode).toList();
    String? schedule(String scope,String name)=>_db.select(
        'SELECT data FROM guide WHERE scope=? AND name=?',[scope,name]).firstOrNull?['data'] as String?;

    final row=_db.select('SELECT * FROM guide_bindings WHERE room=?',[channel.id.key]).firstOrNull;
    final ref=row==null?null:_StationMapping._refFrom(row);
    if (ref!=null && (ref.locked || ref.origin!='auto')) {
      final bound=_boundData(ref);
      if (bound!=null) return decode(bound);
      if (ref.locked || ref.origin=='manual') return const [];
    }
    // Local writes evict exactly one scope. SQLite's data_version changes
    // only for commits on a different connection, including another window
    // replacing a guide with a backup that retained the original timestamp.
    final version=_db.select('PRAGMA data_version').single['data_version'] as int;
    if (_guideConnectionVersion[this]!=version) {
      _guideLookups[this]?.clear();
      _guideConnectionVersion[this]=version;
    }
    final buckets=scopes(playlist).toSet();
    final mapped=_db.select('SELECT name FROM guide_map WHERE room=?',
        [channel.id.key]).firstOrNull?['name'];
    if (mapped is String && mapped.isNotEmpty) {
      for (final scope in buckets) {
        final data=schedule(scope,mapped)??_db.select(
            'SELECT g.data FROM guide_names n JOIN guide g ON g.scope=n.scope AND g.name=n.name '
            'WHERE n.scope=? AND n.alias=?',[scope,mapped]).firstOrNull?['data'];
        if (data is String) return decode(data);
      }
    }
    final names={channel.name,channel.station.alias};
    // An unmatched tvg-id is not a display name for an unnamed station.
    if (names.any(_StationIndex.hasName)) names.addAll(aliases);
    final candidates=<_StationIndex,String>{};
    for (final scope in buckets) {
      final index=_stationIndex(scope);
      final byId=index.byId(channel.programmeId)??index.byId(channel.id.value);
      if (byId!=null) {
        if (byId.isEmpty) continue;
        final data=schedule(scope,byId);
        if (data!=null) return decode(data);
      }
      final match=index.byName(names);
      if (match!=null && match.isNotEmpty) {
        final data=schedule(scope,match);
        if (data!=null) return decode(data);
      }
      // An automatic mapping belongs only to its own source. A playlist
      // refresh may have supplied a more specific id or a new station name.
      if (ref!=null && ref.origin=='auto' && ref.scope==scope) {
        final data=_boundData(ref);
        if (data!=null) return decode(data);
      }
      if (match==null) candidates[index]=scope;
    }
    for (final entry in candidates.entries) {
      final index=entry.key;
      final match=index.contained(channel.name)??index.contained(channel.station.alias);
      if (match==null) continue;
      final data=schedule(entry.value,match);
      if (data!=null) return decode(data);
    }
    return const [];
  }

  // Older Astra stores only indexed aliases. Recover an id solely when the
  // original source suffix and the entire alias boundary can be verified.
  _GuideRef? _resolveName(String playlist,String name) {
    for (final scope in scopes(playlist)) {
      final match=_db.select('SELECT name FROM guide WHERE scope=? AND name=?',[scope,name]);
      if (match.isEmpty) continue;
      var id=name;
      if (scope.startsWith('tv-')) {
        final row=_db.select('SELECT channel FROM guide_channel_ids WHERE scope=? AND name=?',
            [scope,name]).firstOrNull;
        if (row!=null) {
          id=row['channel'] as String;
        } else {
          final label=importedGuides[scope];
          if (label==null || scope.length<11) return null;
          final suffix=' · ' + label + ' [' + scope.substring(3,11) + ']';
          final candidates=_db.select('SELECT alias FROM guide_names WHERE scope=? AND name=?',[scope,name])
              .map((r)=>r['alias'] as String).where((a)=>a.isNotEmpty &&
                  (name==a+suffix || name.endsWith(' · '+a+suffix))).toList();
          if (candidates.length!=1) return null;
          id=candidates.single;
        }
      }
      return (scope:scope,channel:id,origin:'manual',locked:true);
    }
    return null;
  }

  String? _boundData(_GuideRef ref) {
    if (!ref.scope.startsWith('tv-')) {
      return _db.select('SELECT data FROM guide WHERE scope=? AND name=?',
          [ref.scope,ref.channel]).firstOrNull?['data'] as String?;
    }
    final row=_db.select('SELECT g.data FROM guide_channel_ids c JOIN guide g '
        'ON g.scope=c.scope AND g.name=c.name WHERE c.scope=? AND c.channel=?',
        [ref.scope,ref.channel]).firstOrNull;
    if (row!=null) return row['data'] as String;
    if (_db.select('SELECT 1 FROM guide_channel_ids WHERE scope=? LIMIT 1',[ref.scope]).isNotEmpty) {
      return null;
    }
    final old=_db.select('SELECT name FROM guide_names WHERE scope=? AND alias=?',
        [ref.scope,ref.channel]).firstOrNull?['name'];
    if (old is! String) return null;
    final prior=_resolveName('shared',old);
    if (prior?.scope!=ref.scope || prior?.channel!=ref.channel) return null;
    return _db.select('SELECT data FROM guide WHERE scope=? AND name=?',
        [ref.scope,old]).firstOrNull?['data'] as String?;
  }
}
