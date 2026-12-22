part of 'astra_providers.dart';

class Kuaishou extends _DirectorySite with _PresenterSearch,_PagedDirectory implements AreaSource {
  Kuaishou(Transport web) : super(web, 'kuaishou', '快手', 'live.kuaishou.com');
  @override
  Set<Capability> get capabilities => {...super.capabilities,Capability.chat,Capability.categories};
  static const _parents = ['热门','网游','单机','手游','棋牌','娱乐','综合','文化'];

  @override
  Future<Map<String,String>> categories() async {
    final version=_profileVersion;
    Future<Map<String,String>> load(int index) async {
      final areas = <String,String>{};
      final images=<String,Uri>{};
      for (int page = 1; page <= 24; page++) {
        final raw = await data(home,'/live_api/category/data',{
          'type':(index+1).toString(),'page':page.toString(),'size':'30',
        });
        _requireProfile(version);
        final body = _payload(raw);
        final count = areas.length;
        for (final item in _rows(body['list'])) {
          final code = _str(item['id']), label = _str(item['name']);
          if (!valid(code) || label.isEmpty) continue;
          areas[code] = _parents[index] + ' · ' + label;
          _areaPicture(images,code,item['poster']);
          _areaPicture(images,code,item['iconUrl']);
        }
        if (count == areas.length || ![true,1,'1','true'].contains(body['hasMore'])) break;
      }
      return AreaLabels(areas,images);
    }
    final result = <String,String>{};
    final pictures=<String,Uri>{};
    for (int start = 0; start < _parents.length; start += 2) {
      final groups = await Future.wait([load(start),load(start+1)]);
      for (final group in groups) {
        for (final item in group.entries) {
          result.putIfAbsent(item.key,() => item.value);
          if (group is AreaLabels && group.artwork[item.key]!=null) {
            pictures.putIfAbsent(item.key,()=>group.artwork[item.key]!);
          }
        }
      }
    }
    return AreaLabels(result,pictures);
  }

  @override
  Future<List<Room>> area(String area,int page)=>_directoryRooms(area,page);

  @override
  RoomQuery openDirectory({String? area}) {
    if (area==null) {
      return (page) async=>page==1?(rooms:await directory(1),more:false):_noHits;
    }
    if (!valid(area)) throw const Failure(Problem.malformed,'快手分区编号无效');
    final game=area.length<7;
    final version=_profileVersion;
    return _roomCursor<String>(this,(page,cursor)=>
        _areaChunk(area,page,cursor??'',game,version),repeated:game);
  }

  Future<_RoomChunk<String>> _areaChunk(String area,int page,String cursor,bool game,int version) async {
    _requireProfile(version);
    final ticket=++_ticket;
    final board=game?'gameboard':'non-gameboard';
    final raw = await data(home,'/live_api/$board/list',{
      'filterType':'0','pageSize':'20','gameId':area,'page':page.toString(),
      if (cursor.isNotEmpty) 'cursor':cursor,
    });
    _requireProfile(version);
    final body = _payload(raw);
    final result = <Room>[];
    for (final item in _rows(body['list'])) {
      final author = _map(item['author']), key = _str(author['id']);
      if (!valid(key)) continue;
      final room = _card(item,author,item,key);
      if(room.liveOccurrence.isNotEmpty && _accept(room.id,ticket,room.liveOccurrence)) {
        remember(room,qualities(item['playUrls']));
      }
      result.add(room);
    }
    final next = _str(body['cursor']);
    // Game feeds advance by page even without a cursor. Other boards
    // require an actual new cursor, including pages filtered to zero cards.
    final more=const [1,'1',true,'true'].contains(body['hasMore']) && next.length<4096 &&
        (game || next.isNotEmpty && next!=cursor);
    return (rooms:result,next:more?next:null);
  }

  int _ticket=0;
  int? _showProfile;
  var _activeShows=_Broadcasts();
  final _seenAt=<RoomId,int>{};

  _Broadcasts get _shows {
    final current=_profileVersion;
    if(_showProfile!=current) {
      _showProfile=current;
      _activeShows=_Broadcasts();
      _seenAt.clear();
    }
    return _activeShows;
  }

  void _requireProfile(int version) {
    if(version!=_profileVersion) throw const Failure(Problem.cancelled,'快手账号已切换');
  }

  // The same author can appear in a pending directory, an automatic status
  // probe and an explicit user refresh. Only advance the cached programme.
  bool _accept(RoomId room,int ticket,String occurrence) {
    final shows=_shows;
    if((_seenAt[room]??0)>ticket) return false;
    _seenAt.remove(room);
    if(_seenAt.length>=512) _seenAt.remove(_seenAt.keys.first);
    _seenAt[room]=ticket;
    if(shows.recent(room)!=occurrence) {
      shows.clear(room);
      _fresh.remove(room);
    }
    if(occurrence.isNotEmpty) shows.update(room,occurrence);
    return true;
  }

  Json _payload(Json raw,{bool allowEmpty=false}) {
    final body=_map(raw['data']);
    final result=int.tryParse(_str(body['result']));
    if(result==2) throw const Failure(Problem.throttled,'快手请求过于频繁，请稍后再试');
    if(result==10) throw const Failure(Problem.unavailable,'快手要求在官方页面完成验证');
    if(result!=null && result!=1) throw const Failure(Problem.unavailable,'快手未返回可用数据');
    if(body['list'] is! List && !(allowEmpty && result==1 && body['list']==null)) {
      throw const Failure(Problem.malformed,'快手列表格式异常');
    }
    return body;
  }

  bool _linksToRoom(Json item, String slug) {
    final stream = _map(item['liveStream']);
    if (_Broadcasts.occurrence(stream['id']).isEmpty) return false;
    final link = Uri.tryParse(_str(stream['url']));
    return link != null && link.scheme == 'https' && link.host == 'm.gifshow.com' &&
        link.userInfo.isEmpty && !link.hasPort && link.path == '/fw/live/$slug';
  }

  Future<String> broadcast(RoomId id) async {
    if (id.source != this.id || !valid(id.value)) throw const Failure(Problem.malformed,'快手房号无效');
    if (_shows.recent(id) == null) await resolve(stub(id.value));
    return _shows.recent(id) ?? (throw const Failure(Problem.unavailable,'未取得当前直播场次'));
  }

  @override
  RoomQuery openRoomSearch(String keyword)=>_numberedRooms(
      this,(page)=>_authorPage(keyword.trim(),page),limit:100);

  @override
  Future<List<Room>> search(String text,int page) async =>
      (await _authorPage(text.trim(),page)).rooms;

  Future<RoomSearchPage> _authorPage(String text,int page) async {
    if(page<1 || page>100 || text.isEmpty) return _noHits;
    final direct=recognize(text);
    if(direct!=null) return page==1?(rooms:[direct],more:false):_noHits;
    final version=_profileVersion;
    final query = Uri.encodeQueryComponent(text.trim());
    final response = await http.read(
      Uri.parse('https://$home/live_api/search/author?keyword=$query&page=$page&lssid='),
      headers:{...headers,'Referer':'https://$home/search?keyword=$query'});
    _requireProfile(version);
    final body=_payload(_map(_looseJson(response)),allowEmpty:true);
    final results = <Room>[];
    for (final item in _rows(body['list'])) {
      final code = _str(item['id']);
      if (!valid(code) || _map(item['bannedStatus'])['banned'] == true) continue;
      final name = _firstLabel([item['name'],code]), avatar = _webUrl(item['avatar']);
      results.add(Room(RoomId(id,code),name:name,title:name,userId:code,avatar:avatar,cover:avatar,
        facts:LiveRoomFacts(channel:code,followers:Room.count(_map(item['counts'])['fan']),
            introduction:_str(item['description'])),
        status:switch (item['living']) {
          true || 1 || '1' || 'true' => Broadcast.live,
          false || 0 || '0' || 'false' => Broadcast.offline,
          _ => Broadcast.unknown,
        }));
    }
    final more=body['hasMore']==null?results.isNotEmpty:
        const [true,1,'1','true'].contains(body['hasMore']);
    // A typed ID is only a suggestion. Never turn a name, a withheld
    // result or a banned author into a synthetic live search hit.
    if(page==1 && !more && _rows(body['list']).isEmpty && valid(text) &&
        RegExp(r'^[A-Za-z0-9_-]*[0-9][A-Za-z0-9_-]*$').hasMatch(text)) {
      results.add(stub(text));
    }
    return (rooms:results,more:more);
  }
  @override
  String? pathId(Uri uri) {
    if (![home, 'live.kuaishou.cn'].contains(uri.host) ||
        uri.pathSegments.firstOrNull != 'u')
      return null;
    return uri.pathSegments.elementAtOrNull(1);
  }

  List<Line> qualities(Object? raw) {
    final ranked=<(int,String,String,Uri)>[];
    final tiers=<String,Set<int>>{};
    final seen=<Uri>{};
    Iterable<Json> packets(Object? data) sync* {
      final group=_map(data);
      final nested=group['adaptationSet'];
      if(nested is Json) {
        yield* _rows(nested['representation']);
      } else {
        for(final item in _rows(nested)) {
          yield* _rows(item['representation']);
        }
      }
      yield* _rows(group['representation']);
    }
    for(final descriptor in raw is Json ? [raw] : _rows(raw)) {
      // Prefer explicit codec metadata when the flat feed duplicates a URL.
      for(final key in const ['h264','avc','hevc','h265','']) {
        for(final item in packets(key.isEmpty?descriptor:descriptor[key])) {
          if(const [true,1,'1','true'].contains(item['hidden']) ||
              const [true,1,'1','true'].contains(item['disabled'])) continue;
          final uri=_webUrl(item['url']);
          if(uri==null || uri.userInfo.isNotEmpty || !seen.add(uri)) continue;
          final tier=int.tryParse(_str(item['level']))??_number(item['bitrate']);
          final title=_firstLabel([item['name'],item['shortName'],item['qualityType'],'档位 $tier']);
          final path=uri.path.toLowerCase();
          final codec=switch(key) {
            'hevc'||'h265'=>'hevc',
            'avc'||'h264'=>'avc',
            _=>path.contains('hevc') || path.contains('h265')?'hevc':
                path.contains('avc') || path.contains('h264')?'avc':'',
          };
          final label=codec=='hevc'?title+' · H.265':title;
          (tiers[label]??=<int>{}).add(tier);
          ranked.add((tier,title,codec,uri));
        }
      }
    }
    final ordered=ranked.indexed.toList()..sort((a,b) {
      final byTier=b.$2.$1.compareTo(a.$2.$1);
      return byTier==0?a.$1.compareTo(b.$1):byTier;
    });
    final lines=<Line>[];
    for(final (_,(tier,title,codec,uri)) in ordered) {
      final suffix=codec=='hevc'?' · H.265':'';
      final split=tiers[title+suffix]!.length>1;
      add(lines,uri,name:title+(split?' · $tier':'')+suffix,codec:codec,
          label:uri.path.toLowerCase().endsWith('.m3u8')?'hls':'flv');
    }
    return lines;
  }

  Uri? _poster(Object? raw) {
    final uri=_webUrl(raw);
    if(uri==null || uri.hasQuery || uri.hasFragment || uri.path.isEmpty ||
        uri.path.endsWith('/') || uri.pathSegments.last.contains('.')) return uri;
    return uri.replace(path:uri.path+'.jpg');
  }

  Room _card(Json info,Json user,Json stream,String code) {
    final bio=_str(user['description']);
    final counts=_map(user['counts']);
    return Room(
      RoomId(id,code),userId:code,
      name:_firstLabel([user['name'],code]),
      title:_firstLabel([stream['caption'],bio.replaceAll(RegExp(r'\s+'),' ')]),
      avatar:_webUrl(user['avatar']),cover:_poster(stream['poster']),
      online:Room.count(info['watchingCount']??stream['watchingCount']),
      group:_str(_map(info['gameInfo'])['name']),
      areaId:_str(_map(info['gameInfo'])['id']),
      facts:LiveRoomFacts(channel:code,followers:Room.count(counts['fan']),introduction:bio),
      broadcastId: _Broadcasts.occurrence(stream['id']),
      started:_time(stream['startTime'])??_time(stream['statrtTime']),
      status:Broadcast.live,
    );
  }
  @override
  Future<List<Room>> directory(int page) async {
    if (page > 1) return [];
    final version=_profileVersion,ticket=++_ticket;
    final response = await data(home, '/live_api/home/list');
    _requireProfile(version);
    final result = <Room>[];
    for (final block in _rows(_payload(response)['list'])) {
      for (final category in _rows(block['gameLiveInfo'])) {
        for (final item in _rows(category['liveInfo'])) {
          final user = _map(item['author']);
          final code = _str(user['id']);
          if (!valid(code)) continue;
          // A home card may omit playback URLs. Keep the author searchable,
          // and let the room page decide whether playback is available.
          final room = _card(item, user, item, code);
          if(room.liveOccurrence.isNotEmpty && _accept(room.id,ticket,room.liveOccurrence)) {
            remember(room,qualities(item['playUrls']));
          }
          result.add(room);
        }
      }
    }
    return result;
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final version=_profileVersion,ticket=++_ticket;
    final page = await http.read(
      Uri.https(home, '/u/' + room.id.value),
      headers: headers,
      maxBytes: 8388608,
    );
    _requireProfile(version);
    final tag = RegExp(r'window\.__INITIAL_STATE__\s*=\s*\{').firstMatch(page);
    if (tag == null) throw const Failure(Problem.unavailable, '快手未提供直播数据');
    final state = _map(_jsonAt(page, tag.end - 1));
    final list = _rows(_map(state['liveroom'])['playList']);
    if (list.isEmpty) throw const Failure(Problem.unavailable, '快手未提供直播详情');
    bool matches(Json item) => _str(_map(item['author'])['id']).toLowerCase()==room.id.value.toLowerCase();
    final first=list.first;
    final error=first['errorType'];
    if(error!=null) {
      final type=_number(error is Json ? error['type']:error);
      if(type==22) throw const Failure(Problem.unavailable,'快手房间不存在');
      throw const Failure(Problem.unavailable,'该房间暂不支持访客观看');
    }
    // A directory URL can use a public room slug while the detail page
    // identifies the same presenter by a different account handle.
    final r=list.where(matches).firstOrNull ??
        list.where((item)=>_linksToRoom(item,room.id.value)).singleOrNull ??
        (list.length==1 && _map(first['author'])['id']==null &&
            _str(_map(first['liveStream'])['url']).isEmpty ? first:null);
    if(r==null) throw const Failure(Problem.unavailable,'快手返回的房间不一致');
    if(r['errorType']!=null) throw const Failure(Problem.unavailable,'该房间暂不支持访客观看');
    if ([false,0,'0','false'].contains(r['isLiving'])) {
      if(!_accept(room.id,ticket,'')) throw const Failure(Problem.cancelled,'快手场次已经更新');
      throw const Failure(Problem.offline, '主播已下播');
    }
    if (![true,1,'1','true'].contains(r['isLiving'])) throw const Failure(Problem.unavailable,'快手场次状态未知');
    final user = _map(r['author']), streams = _map(r['liveStream']);
    final media=StreamInfo(
      _card(r, user, {...streams,'caption':_firstLabel([streams['caption'],room.title])}, room.id.value),
      qualities(streams['playUrls']),
    );
    final occurrence=media.room.liveOccurrence;
    if(!_accept(room.id,ticket,occurrence) &&
        (occurrence.isEmpty || _shows.recent(room.id)!=occurrence)) {
      throw const Failure(Problem.cancelled,'快手场次已经更新');
    }
    return media;
  }
}

class MissEvan extends _DirectorySite implements AreaSource {
  MissEvan(Transport http) : super(http,'missevan','猫耳 FM','fm.missevan.com');

  @override
  Set<Capability> get capabilities=>{...super.capabilities,Capability.chat,Capability.categories};

  @override
  String? pathId(Uri uri) => uri.host==home && uri.pathSegments.firstOrNull=='live'
      ? uri.pathSegments.elementAtOrNull(1) : null;
  @override
  bool valid(String value)=>RegExp(r'^[1-9][0-9]{0,17}$').hasMatch(value);

  Future<Json> _info(String path,{Map<String,String> query=const {},bool optional=false}) async {
    final response=await data(home,'/api/v2/'+path,query);
    final code=_str(response['code']);
    if (optional && code=='500030004') return const {};
    if (code=='500030004') throw const Failure(Problem.unavailable,'没有找到这个猫耳直播间');
    if (code!='0' || response['info'] is! Json) {
      throw const Failure(Problem.malformed,'猫耳 FM 返回的房间资料不完整');
    }
    return _map(response['info']);
  }

  static const _kinds={
    'catalog':('分区','catalog_id','catalog_id'),
    'list':('团播','list_type','type'),
    'tag':('标签','tag_id','tag_id'),
  };

  @override
  Future<Map<String,String>> categories() async {
    final tabs=(await _info('meta/data'))['tabs'];
    if (tabs is! List || tabs.length>100) throw const Failure(Problem.malformed,'未取得猫耳分区');
    final result=<String,String>{};
    final pictures=<String,Uri>{};
    for (final tab in tabs.whereType<Json>()) {
      final type=_str(tab['type']).toLowerCase(), name=_str(tab['name']);
      final spec=_kinds[type];
      if (spec==null || name.isEmpty || name.length>120) continue;
      final address=DirectoryArea(id,_str(tab[spec.$2]),type);
      if (address.valid) result.putIfAbsent(address.route,()=>spec.$1+' · '+name);
      if (address.valid) _areaPicture(pictures,address.route,tab['icon_url']);
    }
    if (result.isEmpty) throw const Failure(Problem.malformed,'暂时没有可用的猫耳分区');
    return AreaLabels(result,pictures);
  }

  Room? _card(Json row,{Json author=const {}}) {
    final code=_str(row['room_id']), owner=_str(row['creator_id']);
    final state=_map(row['status']), stats=_map(row['statistics']);
    final flag=_str(state['open']);
    if (!valid(code) || !valid(owner) || !const {'0','1'}.contains(flag)) return null;
    if (author.isNotEmpty && _str(author['user_id'])!=owner) return null;
    final active=flag=='1', area=_str(row['activity_catalog_id']);
    final nick=_firstLabel([row['creator_username'],author['username'],row['name'],code]);
    return Room(RoomId(id,code),name:nick,title:_str(row['name']),userId:owner,
        cover:_webUrl(row['cover_url']),avatar:_webUrl(author['iconurl'])??_webUrl(row['creator_iconurl']),
        group:_str(row['catalog_name']),areaId:valid(area)?'catalog.'+area:'',
        started:active?_time(state['open_time']):null,
        popularity:active?Room.count(stats['score']):null,
        online:active?Room.count(stats['online']):null,
        status:active?Broadcast.live:Broadcast.offline);
  }

  Future<List<Room>> _page(int page,{DirectoryArea? category,String? keyword}) async {
    if (page<1 || page>10000) return const [];
    final search=keyword!=null;
    final info=await _info(search?'chatroom/search':'chatroom/open/list',query:{
      'p':'$page',
      if (keyword!=null) ...{'s':keyword,'page_size':'30'},
      if (category!=null) _kinds[category.type]!.$3:category.code,
    });
    final paging=_map(info['pagination']), rows=info[search?'data':'Datas'];
    final maxPage=int.tryParse(_str(paging['maxpage']));
    if (rows is! List || rows.length>100 || maxPage==null || maxPage<0 ||
        _number(paging['p'])!=page || (page>maxPage && rows.isNotEmpty)) {
      throw const Failure(Problem.malformed,'猫耳 FM 分页结果与请求不符');
    }
    final result=<RoomId,Room>{};
    var recognized=0;
    for (final row in rows.whereType<Json>()) {
      final room=_card(row);
      if (room==null) continue;
      recognized++;
      if (search || room.status==Broadcast.live) result.putIfAbsent(room.id,()=>room);
    }
    if (recognized==0 && rows.isNotEmpty) throw const Failure(Problem.malformed,'猫耳直播列表结构已变化');
    return result.values.toList();
  }

  @override
  Future<List<Room>> directory(int page)=>_page(page);

  @override
  Future<List<Room>> area(String area,int page) {
    final address=DirectoryArea(id,area);
    if (!address.valid) throw const Failure(Problem.malformed,'猫耳分区编号无效');
    return _page(page,category:address);
  }

  @override
  Future<List<Room>> search(String text,int page) async {
    final query=text.trim();
    if (query.isEmpty || page<1 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(query)) return const [];
    final exact=valid(query)?stub(query):recognize(query);
    if (exact!=null) {
      if (page!=1) return const [];
      final info=await _info('live/'+exact.id.value,optional:true);
      return info.isEmpty ? const [] : [_checkedRoom(exact.id.value,info)];
    }
    final link=Uri.tryParse(query);
    if (link!=null && link.hasScheme && link.hasAuthority) return const [];
    return _page(page,keyword:String.fromCharCodes(query.runes.take(100)).trimRight());
  }

  Future<(Room,Json)> _inspect(String code) async {
    if (!valid(code)) throw const Failure(Problem.malformed,'猫耳房间编号无效');
    final info=await _info('live/'+code);
    return (_checkedRoom(code,info),info);
  }

  Room _checkedRoom(String code,Json info) {
    final room=_card(_map(info['room']),author:_map(info['creator']));
    if (room==null || room.id.value!=code) {
      throw const Failure(Problem.malformed,'猫耳房间与主播信息不匹配');
    }
    return room;
  }

  @override
  Future<Room> status(Room room) async {
    if (room.id.source!=id) throw const Failure(Problem.malformed,'猫耳房间来源不匹配');
    return (await _inspect(room.id.value)).$1;
  }

  Future<(Room,Json)> _live(String code) async {
    final result=await _inspect(code);
    if (result.$1.status!=Broadcast.live) throw const Failure(Problem.offline,'主播未开播');
    return result;
  }

  Future<Json> liveInfo(String code) async => (await _live(code)).$2;

  @override
  Future<StreamInfo> detail(Room room) async {
    final (studio,info)=await _live(room.id.value);
    final channels=_map(_map(info['room'])['channel']);
    final lines=<Line>[];
    for (final ext in const ['hls','flv']) {
      add(lines,channels[ext+'_pull_url'],label:ext,audio:true,name:'音频');
    }
    if (lines.isEmpty) throw const Failure(Problem.unavailable,'猫耳 FM 暂时没有可播放的音频线路');
    return StreamInfo(studio,lines);
  }
}
