part of 'astra_adapters.dart';

/// This section carries private network locations. Only explicit, full
/// exports may include it. Media, XMLTV programmes and file paths stay local.
abstract final class _TvArchive {
  static String _text(Object? value,{int max=512})=>TvTransfer._text(value,max:max);
  static int? _millis(Object? value)=>
      value is int && value>=-8640000000000000 && value<=8640000000000000?value:null;
  static String _channelId(String source,Object? value) {
    final key=_text(value,max:4096);
    if (!key.startsWith('epg:')) return _text(key,max:1024);
    try {
      final pair=jsonDecode(key.substring(4));
      if (pair is List && pair.length==2 && pair.first==source) return _text(pair[1],max:1024);
    } on FormatException {
      return '';
    }
    return '';
  }

  static final _appendQuery=RegExp(r'^[?&]*[A-Za-z0-9_.~%+-]+=');
  static String _template(Object? value,{required Object? mode}) {
    final template=_text(value,max:8192);
    if (template.isEmpty || RegExp(r'[\x00-\x1f\x7f\\]').hasMatch(template)) return '';
    // A colon in an append option such as &offset={offset:60} belongs to
    // the query. Parsing it as a stand-alone address loses the template.
    final query=_text(mode).toLowerCase()=='append' && _appendQuery.hasMatch(template);
    final link=Uri.tryParse(query?'?'+template:template);
    if (link==null || link.userInfo.isNotEmpty ||
        link.hasScheme && !Station.mediaSchemes.contains(link.scheme) ||
        link.hasAuthority && !link.hasScheme) return '';
    return template;
  }

  static final _listId=RegExp(r'^(?:neon-tv-)?[0-9a-f]{64}$');
  static final _guideId=RegExp(r'^tv-[0-9a-f]{64}$');
  static final _id=RegExp(r'^[0-9a-f]{64}$');
  // A local source must be addressable by the name field on re-import.
  // Never use a file path as a portable identifier or display label.
  static bool _localGuide(String id,String name)=>_guideId.hasMatch(id) &&
      name.isNotEmpty && name.length<=120 &&
      !RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(name) &&
      !RegExp(r'^(?:[a-z]:[\\/]|[/\\]|file:)',caseSensitive:false).hasMatch(name);

  // The old EpgSource.source was either an HTTP subscription or a local
  // file. Recognise the latter as metadata only. No path is opened, copied
  // into the new source, or used as a suggested display name.
  static bool _legacyGuideFile(Object? raw) {
    final text=_text(raw,max:16384);
    if (!RegExp(r'\.(?:xml|xmltv|gz|json)$',caseSensitive:false).hasMatch(text) ||
        RegExp(r'[\x00-\x1f\x7f?#]').hasMatch(text) || text.startsWith('//') ||
        text.startsWith('\\\\')) return false;
    if (RegExp(r'^(?:[a-zA-Z]:[\\/]|/)').hasMatch(text)) return true;
    final uri=Uri.tryParse(text);
    if (uri==null || uri.hasAuthority && uri.authority.isNotEmpty) return false;
    if (uri.scheme=='file') return uri.path.startsWith('/');
    return !uri.hasScheme && !text.contains(':') && SharedDocument.validName(text);
  }

  static TvTransfer? decode(Object? raw,Json preferences) {
    if (raw==null) return null;
    final data=TvTransfer._();
    if (raw is! Json) return data..skipped=1;
    final native=raw['astraVersion']==1;
    // A display-name-only guide reference can outlive its old programme
    // table. A partial export may still be merged, never used to erase the
    // device's independently saved channel choices.
    if (native && raw.containsKey('astraOmitted')) {
      final omitted=raw['astraOmitted'];
      data.skipped=omitted is int && omitted>0 && omitted<=1000000?omitted:1;
    }
    final guides=<String,String>{};
    final lists=<String,String>{};
    final taken=<String>{};
    int channelsLeft=50000,mapsLeft=50000;
    List<Json> rows(Object? value,int max,{bool ordered=false}) {
      if (value==null) return const [];
      if (value is! List) { data.skipped++; return const []; }
      if (value.length>max) throw const FormatException('网络电视记录超出上限');
      final items=value.whereType<Json>().toList();
      data.skipped+=value.length-items.length;
      if (!ordered) return items;
      int order(Json item)=>item['sortOrder'] is int?item['sortOrder'] as int:0;
      final sorted=items.indexed.toList()..sort((a,b) {
        final result=order(a.$2).compareTo(order(b.$2));
        return result==0?a.$1.compareTo(b.$1):result;
      });
      return [for (final pair in sorted) pair.$2];
    }

    try {
      for (final item in rows(raw['guides'],200)) {
        final old=_text(item['id']),name=_text(item['name']);
        final feed=TvTransfer._url(item['source']);
        final local=native && item['astraLocal']==true;
        final legacy=raw['astraVersion']==null && feed==null && _legacyGuideFile(item['source']);
        if (old.isEmpty || name.isEmpty || guides.containsKey(old) ||
            (local?item['source']!='' || !_localGuide(old,name):feed==null && !legacy)) {
          data.skipped++;
          continue;
        }
        final key=native && _guideId.hasMatch(old)?old:'tv-'+TvTransfer._hash([old,item['source']]);
        if (legacy && !_localGuide(key,name) || data._schedules.containsKey(key)) {
          data.skipped++;
          continue;
        }
        guides[old]=key;
        data._schedules[key]=(label:name,feed:feed,updated:local || legacy?null:_millis(item['lastRefresh']),
            data:const <String,String>{},aliases:const <String,String>{},count:0);
      }
      // Neon exported the actual file order in the arrays, independently
      // of sortOrder. Astra emits a fresh ordinal for every array element.
      for (final playlist in rows(raw['playlists'],1000,ordered:native)) {
        final old=_text(playlist['id']),name=_text(playlist['name']);
        if (old=='88888' || old=='builtin-cn') continue;
        final format=_text(playlist['format']).toLowerCase().replaceFirst(RegExp(r'^\.'),'');
        if (old.isEmpty || name.isEmpty || lists.containsKey(old) ||
            !const {'txt','m3u','m3u8'}.contains(format)) {
          data.skipped++;
          continue;
        }
        final source=_text(playlist['source'],max:16384);
        final key=native && _listId.hasMatch(old)?old:'neon-tv-'+TvTransfer._hash([old,source]);
        if (data._lists.containsKey(key)) { data.skipped++; continue; }
        final entries=<Room>[];
        final ids=<String,String>{};
        final channels=rows(playlist['channels'],channelsLeft,ordered:native);
        channelsLeft-=channels.length;
        for (final item in channels) {
          final channel=_text(item['id']),label=_text(item['name']);
          final link=TvTransfer._url(item['url'],stream:true);
          if (channel.isEmpty || ids.containsKey(channel) || link==null) {
            data.skipped++;
            continue;
          }
          final value=native && _id.hasMatch(channel)?channel:TvTransfer._hash([key,channel]);
          if (!taken.add(value)) { data.skipped++; continue; }
          final id=RoomId('iptv',value);
          final group=_text(item['group']);
          final station=Station.read({
            'mode':_text(item['catchupMode']),'template':_template(item['catchupSource'],mode:item['catchupMode']),
            'days':item['catchupDays'],'adjust':item['catchupCorrectionHours'],
            'headers':item['headers'],'type':item['type'],'autoUpdate':item['autoUpdate'],
            'alias':_text(item['tvgName']),'number':item['number'],'hidden':item['hidden'],
          });
          entries.add(Room(id,name:label.isEmpty?link.host:label,title:group,group:group,
              avatar:TvTransfer._url(item['tvgLogo']),playlist:key,link:link,
              programmeId:_text(item['tvgId'],max:1024),status:Broadcast.live,station:station));
          ids[channel]=id.key;
          if (item['favorite']==true) data._favorites.add(id.key);
        }
        final subscription=TvTransfer._url(source);
        if (entries.isEmpty && subscription==null) { data.skipped++; continue; }
        lists[old]=key;
        data._lists[key]=(label:name,entries:entries,feed:subscription,updated:_millis(playlist['lastRefresh']));
        data._formats[key]=format=='txt'?'txt':'m3u';
        final choice=playlist['astraGuide'];
        if (native && choice is String && (choice.isEmpty || guides.containsKey(choice))) {
          data._choices[key]=choice.isEmpty?'':guides[choice]!;
        } else if (native && choice!=null) {
          data.skipped++;
        }
        final mappings=rows(playlist['mappings'],mapsLeft);
        mapsLeft-=mappings.length;
        for (final row in mappings) {
          final owner=_text(row['sourceId']);
          final scope=native && owner==old?key:native && owner=='shared'?'shared':guides[owner];
          data._bind(ids[_text(row['channelId'])],scope,owner,row['channelKey'],row['origin'],row['locked']==true);
        }
      }
      // Both v4 writers include a mappings array even when empty. A
      // partial attachment can be merged, but must not erase local locks.
      final exported=raw['playlists'];
      data._completeArchive=exported is List && raw['guides'] is List &&
          exported.every((item)=>item is Json && item['channels'] is List && item['mappings'] is List) &&
          (raw['astraVersion']==null || native);
      data._oldGuide=_text(raw['astraDefaultGuide']??preferences['selectedSourceId']);
      data._preferredGuide=guides[data._oldGuide];
      data._preferredList=lists[_text(raw['astraPopular']??preferences['iptvPopularPlaylist'])];
      if (native) data._activeList=lists[_text(raw['astraCurrent'])];
      return data.empty && data.skipped==0?null:data;
    } on FormatException {
      // Reject the entire over-budget attachment without blocking unrelated sections.
      return TvTransfer._()..skipped=1;
    }
  }

  static Json encode(RoomStore store) {
    // Use the same SQLite snapshot as the platform follows in this export.
    store._observeFollowWrites();
    var omitted=0;
    final refs=<String,_GuideRef>{
      for (final r in store._db.select('SELECT * FROM guide_bindings'))
        r['room'] as String:_StationMapping._refFrom(r),
    };
    final legacy=<String,String>{
      for (final r in store._db.select('SELECT room,name FROM guide_map'))
        r['room'] as String:r['name'] as String,
    };
    final sources=<String,Json>{};
    for (final r in store._db.select('SELECT * FROM imported_guides ORDER BY rowid')) {
      final uri=TvTransfer._url(r['feed']);
      final id=r['scope'] as String;
      if (uri==null) {
        final label=_text(r['name']);
        if ((r['feed']==null || r['feed']=='') && _localGuide(id,label)) {
          sources[id]={'id':id,'name':label,'astraLocal':true,'source':'','autoUpdate':false};
        } else {
          omitted++;
        }
        continue;
      }
      sources[id]={'id':id,'name':r['name'],'source':uri.toString(),
        'lastRefresh':r['updated'],'autoUpdate':false};
    }
    final lists=<Json>[];
    var count=0;
    for (final entry in store.playlists.entries) {
      final key=entry.key;
      if (key=='builtin-cn' || key=='88888') continue;
      final feed=TvTransfer._url(store.preference('feed.'+key));
      final choice=store.preference('selectedGuide.'+key);
      final channels=<Json>[],mappings=<Json>[];
      for (final room in store.channels(key,includeHidden:true)) {
        final link=TvTransfer._url(room.link?.toString(),stream:true);
        if (link==null) {
          omitted++;
          continue;
        }
        if (++count>50000) throw const FormatException('备份最多支持 50000 个频道');
        final station=room.station;
        final logo=TvTransfer._url(room.avatar?.toString());
        channels.add({
          'id':room.id.value,'name':room.name,'url':link.toString(),
          'tvgId':room.programmeId,'tvgName':station.alias,if (logo!=null) 'tvgLogo':logo.toString(),
          'group':room.group,'number':station.number,'type':station.type,
          'catchupMode':station.mode,'catchupSource':_template(station.template,mode:station.mode),
          'catchupDays':station.days,'catchupCorrectionHours':station.correction,
          'headers':Station.cleanHeaders(station.headers),'favorite':store.follows(room.id),
          'hidden':station.hidden,'sortOrder':channels.length,'autoUpdate':station.autoUpdate,
        });
        final old=legacy[room.id.key];
        final ref=refs[room.id.key]??(old==null?null:store._resolveName(key,old));
        if (ref==null) {
          if (old!=null && old.isNotEmpty) omitted++;
          continue;
        }
        if (!sources.containsKey(ref.scope) && ref.scope!='shared' && ref.scope!=key) {
          omitted++;
          continue;
        }
        mappings.add({'channelId':room.id.value,'sourceId':ref.scope,
          'channelKey':'epg:'+jsonEncode([ref.scope,ref.channel]),'origin':ref.origin,'locked':ref.locked});
      }
      if (channels.isEmpty && feed==null) {
        omitted++;
        continue;
      }
      if (choice!=null && choice!='' && !sources.containsKey(choice)) omitted++;
      final format=store.preference('feedFormat.'+key);
      lists.add({'id':key,'name':entry.value,'source':feed?.toString()??'',
        'format':format=='txt' || format!='m3u' && feed?.path.toLowerCase().endsWith('.txt')==true?'txt':'m3u',
        'sortOrder':lists.length,'lastRefresh':store.preference('feedTime.'+key),'autoUpdate':false,
        if (choice=='' || sources.containsKey(choice)) 'astraGuide':choice,
        'channels':channels,'mappings':mappings});
    }
    if (lists.length>1000 || sources.length>200) throw const FormatException('播放列表或节目源数量超出备份上限');
    return {
      'astraVersion':1,'playlists':lists,'guides':sources.values.toList(),
      if (omitted>0) 'astraOmitted':omitted,
      'astraDefaultGuide':store.defaultGuide,'astraCurrent':store.preference('playlist'),
      'astraPopular':store.preference('iptvPopularPlaylist'),
    };
  }
}

extension TelevisionBackups on RoomStore {
  bool get hasTvBackup => _db.select(
      "SELECT 1 FROM playlists WHERE id NOT IN ('builtin-cn','88888') LIMIT 1").isNotEmpty ||
      _db.select('SELECT 1 FROM imported_guides LIMIT 1').isNotEmpty;

  String? boundGuide(RoomId id)=>_db.select(
      "SELECT scope FROM guide_bindings WHERE room=? AND (locked=1 OR origin<>'auto')",[id.key]).firstOrNull?['scope'] as String?;
}

/// The preview describes exactly one decoded attachment and one local
/// playlist state. A background sync during the confirmation invalidates it.
final class TvReplacement {
  TvReplacement._(this._input,this._snapshot,this.playlists,this.channels,this.localGuides);
  final TvTransfer _input;
  final String _snapshot;
  final int channels,localGuides;
  final Set<String> playlists;
}

extension TvPlaylistRestore on RoomStore {
  TvReplacement? reviewTvReplacement(TvTransfer input) {
    if (!input.canReplace) return null;
    final keys=<String>{};
    final state=<Object?>[];
    var count=0,guides=0;
    for (final item in _db.select("SELECT id,label,data FROM playlists "
        "WHERE id NOT IN ('builtin-cn','88888') ORDER BY rowid")) {
      final id=item['id'] as String,raw=item['data'] as String;
      keys.add(id);
      count+=(jsonDecode(raw) as List).length;
      if (_db.select('SELECT 1 FROM guide WHERE scope=? LIMIT 1',[id]).isNotEmpty) guides++;
      state.add([id,item['label'],sha256.convert(utf8.encode(raw)).toString(),
        for (final k in ['feed.','feedTime.','feedFormat.','sync.','selectedGuide.','guideTime.','guideCount.'])
          preference(k+id)]);
    }
    if (keys.isEmpty) return null;
    for (final query in const [
      'SELECT * FROM guide_bindings ORDER BY room',
      'SELECT * FROM guide_map ORDER BY room',
      'SELECT scope,feed,name FROM imported_guides ORDER BY scope',
    ]) {
      for (final row in _db.select(query)) state.add(row.values.toList());
    }
    state.add([preference('playlist'),preference('iptvPopularPlaylist'),preference('selectedSourceId')]);
    return TvReplacement._(input,TvTransfer._hash(state),Set.unmodifiable(keys),count,guides);
  }

  /// Invoked from the television-only preview after a second confirmation.
  /// Library follows and viewing history keep their independent lifetimes.
  void replaceTvPlaylists(TvTransfer input,TvReplacement preview) {
    _write((){
      if (!identical(input,preview._input) || reviewTvReplacement(input)?._snapshot!=preview._snapshot) {
        throw const TransferChanged();
      }
      final current=preference('playlist'),popular=preference('iptvPopularPlaylist');
      for (final id in preview.playlists) {
        _removePlaylist(id);
      }
      if (!input._apply(this)) throw const TransferChanged();
      final all=playlists;
      if (current is String && all.containsKey(current)) {
        setPreference('playlist',current);
      } else if (input._activeList!=null && all.containsKey(input._activeList)) {
        setPreference('playlist',input._activeList);
      }
      if (popular is String && all.containsKey(popular)) {
        setPreference('iptvPopularPlaylist',popular);
      } else if (preview.playlists.contains(popular) && all.containsKey(input._preferredList)) {
        setPreference('iptvPopularPlaylist',input._preferredList);
      }
      if (input._lists.keys.any((key)=>!all.containsKey(key))) throw const TransferChanged();
    });
  }
}
