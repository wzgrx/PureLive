part of 'astra_providers.dart';

class WeiboLive extends _DirectorySite with _SingleFeed,_PagedDirectory,_PagedSearch implements SharedRoomSource {
  WeiboLive(Transport http):super(http,'weibo','微博直播','weibo.com');
  @override bool valid(String value)=>WeiboLink.valid(value);
  @override String? pathId(Uri uri)=>WeiboLink.parse(uri);
  @override Map<String,String> get headers=>{...super.headers,'Referer':'https://weibo.com/l/wblive/'};
  static const _scope='关注仅对应这场微博直播。下次开播需导入新链接。';

  @override
  Room? recognize(String input) {
    final raw=input.trim();
    return valid(raw)?stub(raw):super.recognize(input);
  }

  @override Future<Room> resolveSharedRoom(Room candidate)=>status(candidate);

  Future<Json> _request(String kind,Map<String,String> args) async {
    final body=await data(home,'/l/!/2/wblive/'+kind+'.json',args);
    if (kind=='room/show_pc_live' && _str(body['error_code'])=='27401') {
      throw const Failure(Problem.unavailable,'未找到当前直播间');
    }
    if (_str(body['code'])!='100000' || _str(body['error_code'])!='0' || body['data'] is! Json) {
      throw const Failure(Problem.unavailable,'微博直播暂未返回可用数据');
    }
    return _map(body['data']);
  }

  late final _recommendations=_PublicSnapshot(this,_list);
  Future<List<Room>> _list() async {
    final result=await _request('pc_recommend/list',{'count':'100','uid':''});
    final raw=result['data'];
    if (raw is! List || raw.length>500) throw const Failure(Problem.malformed,'微博推荐列表格式异常');
    final seen=<String>{};
    final cards=<Room>[];
    for (final item in _rows(raw)) {
      final code=_str(item['liveid']);
      if (!valid(code) || !seen.add(code)) continue;
      final owner=_htmlChatText(_str(item['nickname']));
      cards.add(_linked(Room(RoomId(id,code),name:owner,title:owner,userId:_occurrenceNumber(item['uid']),
          status:Broadcast.live,cover:_webUrl(item['cover']),facts:LiveRoomFacts(channel:code,notice:_scope))));
    }
    if (raw.isNotEmpty && cards.isEmpty) throw const Failure(Problem.malformed,'微博推荐列表格式异常');
    return cards;
  }

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);

  @override RoomQuery openDirectory({String? area}) {
    if (area!=null && area!=_section.code) throw const Failure(Problem.unavailable,'分区已变更，请刷新');
    return _searchWindow(()=>_recommendations.read(fresh:true));
  }

  @override
  RoomQuery openRoomSearch(String text)=>_searchWindow(() async {
    final direct=recognize(text);
    if (direct!=null) return [await status(direct)];
    if (!_searchWords(text,limit:200)) return const [];
    final lower=text.toLowerCase();
    return (await _recommendations.read()).where((r)=>r.name.toLowerCase().contains(lower)).toList();
  });

  Future<(Room,Json)> _inspect(Room room) async {
    if (room.id.source!=id || !valid(room.id.value)) throw const Failure(Problem.malformed,'房间标识无效');
    final item=await _request('room/show_pc_live',{'live_id':room.id.value});
    final owner=_map(item['user']);
    final uid=_occurrenceNumber(owner['uid']);
    if (item['liveId']!=room.id.value || uid.isEmpty || room.userId.isNotEmpty && uid!=room.userId) {
      throw const Failure(Problem.malformed,'主播或场次不一致');
    }
    final state=switch (_str(item['status'])) {
      '1'=>Broadcast.live,'3'=>Broadcast.replay,'5'=>Broadcast.offline,_=>Broadcast.unknown,
    };
    final enabled=const {'1','true'}.contains(_str(item['play_switch']));
    final limit=_str(item['watch_limit']);
    final active=state==Broadcast.live || state==Broadcast.replay;
    final restricted=active && (!enabled || limit!='0');
    final name=_htmlChatText(_str(owner['screenName']));
    final title=_htmlChatText(_str(item['title']));
    final label=restricted
        ? (enabled && limit=='12'?ListingNotice.paid:ListingNotice.restricted)
        :null;
    final note=!restricted?_scope:!enabled?'本场微博直播已关闭播放。':switch(limit) {
      '8'=>'请在微博客户端观看本场直播。',
      '10'=>'本场微博直播仅限好友观看。',
      '11'=>'本场微博直播仅限主播本人观看。',
      _=>'请通过微博确认观看权限',
    };
    return (_linked(Room(room.id,userId:uid,name:name,title:title.isEmpty?name:title,
        avatar:_webUrl(owner['avatar'])??_webUrl(owner['profileImageUrl']),
        cover:_webUrl(item['cover'])??room.cover,started:state==Broadcast.live?_time(item['startTime']):null,
        facts:LiveRoomFacts(channel:room.id.value,anchorId:uid,notice:note),
        status:state,listingNotice:label)),item);
  }

  @override Future<Room> status(Room room) async=>(await _inspect(room)).$1;

  static Uri? _media(Object? value,{bool replay=false}) {
    if (value is! String || value.length>65536 || RegExp(r'[\s\\\x00-\x1f]').hasMatch(value)) return null;
    final uri=Uri.tryParse(value);
    if (uri==null || uri.host.isEmpty || uri.hasFragment || uri.userInfo.isNotEmpty ||
        !const {'https','http'}.contains(uri.scheme)) return null;
    return replay && uri.scheme=='http'?uri.replace(scheme:'https'):uri;
  }

  /// The two origin fields have historically pointed at the very same
  /// FLV. Inspect the actual filename before considering a manifest read.
  static Line _line(Uri uri,String name,String key,{String hint='',Json? metadata}) {
    final parts=uri.pathSegments.where((s)=>s.isNotEmpty).toList();
    final file=parts.lastOrNull?.toLowerCase()??'';
    final format=file.endsWith('.flv')?'flv':file.endsWith('.m3u8')?'hls':file.endsWith('.mp4')?'mp4':hint;
    final codec=file.contains('hevc') || file.contains('h265')?'hevc':
        file.contains('avc') || file.contains('h264')?'avc':'';
    final route=parts.length>1 && RegExp(r'^[a-zA-Z0-9_-]{1,32}$').hasMatch(parts.first)?parts.first:uri.host;
    final w=_number(metadata?['width']),h=_number(metadata?['height']);
    return Line(uri,quality:name,qualityId:key,qualityAliases:[name,if (key=='original') '原始流'],
        declaredSize:w>0 && h>0 && w<=16384 && h<=16384?(width:w,height:h):null,
        label:format,formatId:format.isEmpty?null:format,codec:codec,routeId:route);
  }

  @override Future<StreamInfo> detail(Room room) async {
    final (target,item)=await _inspect(room);
    if (target.status==Broadcast.offline) throw const Failure(Problem.offline,'这场直播已结束');
    if (target.listingNotice!=null) {
      throw Failure(Problem.login,target.facts?.notice??'请通过微博确认观看权限');
    }
    if (target.weiboReplay) {
      final recording=_media(item['replay_origin_url'],replay:true);
      if (recording==null) throw const Failure(Problem.unavailable,'本场直播暂无公开回放');
      return StreamInfo(target,[_line(recording,'原画','replay',metadata:item)]);
    }
    if (target.status!=Broadcast.live) throw const Failure(Problem.unavailable,'当前场次没有直播流');
    final seen=<Uri>{};
    final lines=<Line>[];
    void append(Object? raw,String name,String key,String format,Json? metadata) {
      final uri=_media(raw);
      if (uri!=null && seen.add(uri)) lines.add(_line(uri,name,key,hint:format,metadata:metadata));
    }
    const tiers={'origin':'原画','uhd':'超高清','fhd':'全高清','hd':'高清','sd':'标清','ld':'流畅'};
    for (final tier in tiers.entries) {
      final original=tier.key=='origin';
      for (final format in const ['flv','hls']) {
        append(item['live_'+tier.key+'_'+format+'_url'],tier.value,
            original?'original':tier.key,format,original?item:null);
      }
    }
    for (final entry in _rows(item['stream_list']??item['live_stream_list']).take(32)) {
      final identity=_str(entry['live_id']??entry['liveId']);
      if (identity.isNotEmpty && identity!=room.id.value) continue;
      final title=_firstLabel([entry['quality_name'],entry['definition_name'],entry['name']]);
      if (title.isEmpty || title.length>40) continue;
      final tier=tiers.entries.where((e)=>e.value==title).firstOrNull?.key;
      final key=tier=='origin'?'original':tier??'label.'+title;
      for (final format in const ['flv','hls']) {
        append(entry[format+'_url'],title,key,format,entry);
      }
    }
    final master=lines.where((v)=>v.isLivePlaylist && v.uri.path.toLowerCase().endsWith('.m3u8')).firstOrNull;
    if (master!=null && lines.map((e)=>e.tierKey).toSet().length==1) {
      final variants=await _readRenditions(http,master,allowed:(uri)=>uri.origin==master.uri.origin);
      for (final entry in variants) {
        if (entry.audio || entry.pair!=null || lines.length>=24 || !seen.add(entry.uri)) continue;
        lines.add(entry.line(master,site:id,name:entry.height>0?entry.resolution:entry.label,
            key:entry.original?master.tierKey:entry.tier,route:'weibo.hls',
            aliases:[if (entry.original) entry.tier]));
      }
    }
    if (lines.isEmpty) throw const Failure(Problem.unavailable,'未取得公开线路');
    return StreamInfo(target,lines);
  }
}

class SeventeenLive extends _DirectorySite with _FixedSections,_PagedDirectory,_PagedSearch {
  SeventeenLive(Transport web):super(web,'17live','17LIVE','17.live');
  @override Set<Capability> get capabilities=>{...super.capabilities,Capability.chat};
  static const backend='api-dsa.17app.co';
  static final _id=RegExp(r'^[1-9][0-9]{0,11}$');
  static final _locale=RegExp(r'^[a-z]{2}(?:-[a-z]{2,4})?$',caseSensitive:false);
  @override bool valid(String value)=>_id.hasMatch(value);

  @override
  String? pathId(Uri uri) {
    if (![home,'www.17.live'].contains(uri.host) || uri.userInfo.isNotEmpty) return null;
    final p=uri.pathSegments.where((x)=>x.isNotEmpty).map((x)=>x.toLowerCase()).toList();
    if (p.isNotEmpty && _locale.hasMatch(p.first)) p.removeAt(0);
    return switch (p) {
      ['live',final key] || ['profile','r',final key] when valid(key)=>key,
      _=>null,
    };
  }

  @override
  Map<String,String> get headers=>{...super.headers,'Origin':'https://17.live'};
  Map<String,String> _forRoom(String key)=>{...headers,'Referer':'https://17.live/en/live/'+key};
  Future<Object?> _catalog(String path,Map<String,String> params) async {
    final text=await http.read(Uri.https(backend,'/api/v1/'+path,params),
        headers:{...headers,'Accept':'application/json, text/plain, */*',
            'Accept-Language':'ja-JP,ja;q=0.9,en;q=0.8'},maxBytes:4194304);
    return jsonDecode(text);
  }

  Uri? picture(Object? raw) {
    final value=_str(raw);
    if (value.isEmpty || value.length>4096) return null;
    if (value.startsWith('https://')) return _webUrl(raw);
    if (value.contains('..') || value.contains(':') || value.startsWith('//')) return null;
    return Uri.https('cdn.17app.co',value);
  }

  ListingNotice? _restriction(Object? value) {
    if (value==null) return null;
    final plan=_map(value);
    if (_map(plan['paymentInfo'])['paid']==true) return null;
    return switch (_str(plan['premiumType'])) {
      '0'=>null,'1'=>ListingNotice.paid,'2'=>ListingNotice.subscribers,
      _=>ListingNotice.restricted,
    };
  }

  // liveStreamID is the room. streamID changes when that presenter restarts.
  // The first is used for follows and sharing, the second for reconnects.
  Room? _card(Json row,{bool ownerRequired=false,bool listing=true}) {
    final key=_str(row['liveStreamID']);
    final owner=_map(row['userInfo']);
    if (!valid(key) || owner.isEmpty ||
        (ownerRequired || owner['roomID']!=null) && _str(owner['roomID'])!=key) return null;
    final uid=_str(row['userID']);
    if (uid.isEmpty || uid!=_str(owner['userID'])) return null;
    final state=switch(_str(row['status'])) {
      '2'=>Broadcast.live,'0'=>Broadcast.offline,_=>Broadcast.unknown,
    };
    final live=state==Broadcast.live;
    final name=_firstLabel([owner['displayName'],owner['openID']]);
    if (listing && (!live || name.isEmpty)) return null;
    final author=name.isEmpty?key:name;
    final region=_str(row['region']).toUpperCase();
    final label=_labels[region];
    final seconds=Room.count(row['beginTime']);
    final started=live && seconds!=null && seconds>=946684800 && seconds<=4102444800
        ?DateTime.fromMillisecondsSinceEpoch(seconds*1000,isUtc:true):null;
    final show=_occurrenceNumber(row['streamID']);
    final occurrence=show.isNotEmpty?show:
        started!=null?'start-'+started.millisecondsSinceEpoch.toString():'';
    return Room(RoomId(id,key),name:author,title:_firstLabel([row['caption'],author]),
        userId:uid,broadcastId:live?occurrence:'',status:state,started:started,
        areaId:label==null?'':region,group:label??(_number(row['audioOnly'])==1?'音频直播':''),
        online:live?Room.count(row['liveViewerCount']):null,
        facts:LiveRoomFacts(channel:key,anchorId:uid,followers:Room.count(owner['followerCount']),
            totalViewers:live?Room.count(row['viewerCount']):null,introduction:_str(owner['bio']),
            notice:'17LIVE 要求观看者年满 18 周岁。'),
        avatar:picture(owner['picture']),cover:picture(row['coverPhoto'])??picture(row['thumbnail']),
        listingNotice:live?_restriction(row['premiumContent']):null);
  }

  Future<(Room,Json)> _checked(Room request) async {
    final key=request.id.value;
    if (request.id.source!=id || !valid(key)) throw const Failure(Problem.malformed,'房间标识无效');
    final text=await http.read(Uri.https(backend,'/api/v1/lives/'+key),
        headers:{..._forRoom(key),'Accept':'application/json, text/plain, */*','Accept-Language':'en-US,en;q=0.9'},
        maxBytes:4194304);
    final info=_map(jsonDecode(text));
    if (_str(info['errorMessage']).toLowerCase()=='stream not found') {
      throw const Failure(Problem.unavailable,'未找到当前直播间');
    }
    final room=_card(info,ownerRequired:true,listing:false);
    if (room==null || room.id!=request.id || request.userId.isNotEmpty && request.userId!=room.userId) {
      throw const Failure(Problem.malformed,'17LIVE 主播或房间不一致');
    }
    final label=_labels[request.areaId];
    return (room.areaId.isEmpty && label!=null?room.inArea(request.areaId,label):room,info);
  }

  @override
  Future<Room> status(Room room) async=>(await _checked(room)).$1;

  Future<(Room,Json)> liveInfo(Room request) async {
    final (room,info)=await _checked(request);
    if (room.status==Broadcast.offline) throw const Failure(Problem.offline,'主播已下播');
    if (room.status!=Broadcast.live) throw const Failure(Problem.unavailable,'未找到当前直播间');
    if (room.listingNotice!=null) throw const Failure(Problem.login,'该房间需要在 17LIVE 确认观看资格');
    return (room,info);
  }

  @override
  RoomQuery openRoomSearch(String text)=>_searchWindow(() async {
    final direct=recognize(text)??(valid(text)?stub(text):null);
    if (direct!=null) return [await status(direct)];
    if (!_searchWords(text,limit:200)) return const [];
    final term=_searchCut(text,100);
    if (term.isEmpty) return const [];
    final raw=await _catalog('liveStreams/search',{'query':term});
    if (raw is! List) throw const Failure(Problem.malformed,'17LIVE 搜索结果格式异常');
    final results=<RoomId,Room>{};
    for (final item in _rows(raw).take(500)) {
      final room=_card(item,ownerRequired:true);
      if (room!=null) results.putIfAbsent(room.id,()=>room);
    }
    return results.values.toList();
  });

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);
  @override Future<List<Room>> _sectionPage(String code,int page)=>_directoryRooms(code,page);

  @override
  RoomQuery openDirectory({String? area}) {
    final tab=DirectoryArea(id,area??'JP');
    if (!tab.valid) throw const Failure(Problem.unavailable,'分区已变更，请刷新');
    final seen=<RoomId>{};
    return _roomCursor<String>(this,(page,cursor) async {
      final reply=_map(await _catalog('sections',{
        'count':'20','typeTab':'2','region':tab.code,'cursor':cursor??'',
      }));
      final raw=reply['cursor'];
      if (reply['sections'] is! List || raw!=null && (raw is! String || raw.length>512 ||
          RegExp(r'[\x00-\x1f\x7f]').hasMatch(raw))) {
        throw const Failure(Problem.malformed,'17LIVE 目录格式异常');
      }
      final unique=<RoomId,Room>{};
      for (final shelf in _rows(reply['sections'])) {
        if (const {'TopBanner','ArchiveVideo','Vod'}.contains(shelf['id'])) continue;
        for (final slot in _rows(shelf['grids'])) {
          final room=_card(_map(slot['stream']));
          if (room==null || seen.contains(room.id)) continue;
          unique.putIfAbsent(room.id,()=>room.areaId.isEmpty?room.inArea(tab.code,_labels[tab.code]!):room);
        }
      }
      seen.addAll(unique.keys);
      return (rooms:unique.values.toList(),next:raw is String && raw.isNotEmpty?raw:null);
    },limit:20);
  }

  static const Map<String,(String,List<String>)> _qualities={
    'source':('原画',['urlLowQuality','webUrlLowQuality','urlHighQuality']),
    'enhanced':('增强高清',['urlQualityEnhancedHD']),
    'hd':('高清',['urlLowBitrateHD','webUrl','url']),
    'h264':('H.264',['url264']),
  };

  // Wansu advertises the field even when the presenter has no transcode.
  // The serving provider (the first valid one) determines availability.
  List<Line> _streams(Room room,Json info) {
    final providers=_map(info['pullURLsInfo'])['rtmpURLs']??info['rtmpUrls'];
    final audio=_number(info['audioOnly'])==1;
    final variants=<String,Map<Uri,Line>>{};
    String? serving;
    for (final entry in _rows(providers).take(16)) {
      for (final level in _qualities.entries) {
        for (final field in level.value.$2) {
          final uri=_webUrl(entry[field]);
          if (uri==null || !uri.host.endsWith('.17app.co') || !uri.host.contains('pull-rtmp') ||
              !uri.path.toLowerCase().endsWith('.flv') || uri.hasFragment || uri.userInfo.isNotEmpty) continue;
          final cdn=uri.host.split('-').first;
          serving??=cdn;
          final avc=level.key=='h264';
          if (avc && (cdn=='wansu' || serving=='wansu')) continue;
          final media=uri.scheme=='http' && uri.port==80?uri.replace(scheme:'https',port:443):uri;
          final routes=variants.putIfAbsent(level.key,()=>{});
          routes.putIfAbsent(media,()=>Line(media,quality:level.value.$1,qualityId:level.key,
              qualityAliases:[level.value.$1,if (level.key=='source') 'standard'],
              label:'flv',formatId:'flv',codec:avc?'avc':'',routeId:cdn,
              audioOnly:audio,headers:_forRoom(room.id.value)));
        }
      }
    }
    return [for (final key in _qualities.keys) ...?variants[key]?.values];
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final (current,info)=await liveInfo(room);
    return StreamInfo(current,_streams(current,info));
  }
}

final class _MissingTikTokRoom implements Exception {
  const _MissingTikTokRoom();
}

class TikTokLive extends _DirectorySite with _PagedDirectory,_PresenterSearch implements AreaSource,SharedRoomSource,PresenterRecovery {
  TikTokLive(Transport web,{this.visitor}):super(web,'tiktok','TikTok LIVE','www.tiktok.com');
  final TikTokDirectory? visitor;
  Map<String,String> _knownTabs=const {};
  AreaLabels? _homeChannels;
  Stopwatch _homeAge=Stopwatch();
  int? _catalogProfile;
  final _opening = <String,_TikVisit>{};
  final _handoff = <String,_TikVisit>{};
  @override Set<Capability> get capabilities=>{...super.capabilities,Capability.categories,Capability.chat};
  @override String? pathId(Uri uri)=>TikTokLiveLink.parse(uri);
  @override bool valid(String v)=>TikTokLiveLink.username(v) || TikTokLiveLink.broadcast(v);
  @override
  RoomQuery openDirectory({String? area}) {
    final category=area==null?'':DirectoryArea(id,area).route;
    if (area!=null && !_TikCatalog._category(area)) {
      throw const Failure(Problem.malformed,'无效的 TikTok 直播分区');
    }
    // Each tab owns its own reader. A page originally opened for its
    // category drawer can also have an unused set of public room links.
    return _searchWindow(() async {
      final snapshot=await _view(category);
      if (snapshot.malformedRooms) throw const Failure(Problem.malformed,'TikTok 直播目录格式已变化');
      if (snapshot.rooms.isEmpty && !snapshot.noLive) {
        throw Failure(Problem.unavailable,snapshot.tabs.isEmpty
            ?'TikTok 页面未返回该分区的直播间，请刷新或使用直播链接'
            :'TikTok 只返回了分类，未加载直播间。可重试或搜索 @用户名');
      }
      return snapshot.rooms;
    },timeout:const Duration(seconds:32));
  }
  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);
  @override Future<List<Room>> area(String area,int page)=>_directoryRooms(area,page);
  @override Future<Map<String,String>> categories() async {
    // A single category link on the home page does not mean the public
    // drawer was loaded. Reuse it only when that response was observed.
    final profile=_profileVersion;
    void checkProfile() {
      if (profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    }
    final loading=_canJoinDrawer('')?_view('',forDrawer:true):null;
    _TikSnapshot? homePage;
    Failure? homeFailure;
    if (loading!=null) {
      try {
        homePage=await loading;
      } on Failure catch (error) {
        // The public home feed and the category drawer are independent.
        // Never turn an access decision into a second directory request.
        if (!_TikCatalog._transientDirectoryError(error)) rethrow;
        homeFailure=error;
      } on TimeoutException {
        homeFailure=const Failure(Problem.transport,'TikTok 页面未返回该分区的直播间，请刷新或使用直播链接');
      }
    }
    checkProfile();
    if (homePage?.drawerFailure case final failure?) throw failure;
    if (homePage!=null && homePage.drawer) return homePage.tabs;
    final joinedHome=_homeAge;
    // A completed home read and a concurrent home read expose the same
    // links once. Recheck their age after the drawer request, including timeouts.
    AreaLabels? availableHome() {
      checkProfile();
      if (_catalogProfile!=profile || !_homeAge.isRunning ||
          _homeAge.elapsed>=_TikVisit.lifetime) return null;
      final joined=homePage?.tabs;
      if (identical(joinedHome,_homeAge) && joined!=null && joined.isNotEmpty) return joined;
      return _homeChannels;
    }
    final _TikSnapshot drawer;
    try {
      drawer=await _view('gaming',forDrawer:true);
    } on Failure catch (error) {
      if (!_TikCatalog._transientDirectoryError(error)) rethrow;
      final home=availableHome();
      if (home==null) rethrow;
      return home;
    } on TimeoutException {
      final home=availableHome();
      if (home==null) rethrow;
      return home;
    }
    checkProfile();
    if (drawer.drawerFailure case final failure?) throw failure;
    final homeTabs=availableHome();
    if (drawer.tabs.isNotEmpty) {
      if (homeTabs==null) return drawer.tabs;
      return _TikCatalog._joinTabs(homeTabs,drawer.tabs);
    }
    if (homeTabs!=null) return homeTabs;
    if (homeFailure!=null) throw homeFailure;
    if (homePage!=null) throw const Failure(Problem.unavailable,'TikTok 暂未展示分类，请查看热门或使用直播链接');
    final index=await _view('',forDrawer:true);
    checkProfile();
    if (index.drawerFailure case final failure?) throw failure;
    if (index.tabs.isEmpty) throw const Failure(Problem.unavailable,'TikTok 暂未展示分类，请查看热门或使用直播链接');
    return index.tabs;
  }
  @override
  Future<Room> resolveSharedRoom(Room candidate)=>status(candidate);

  @override
  RoomQuery openRoomSearch(String keyword)=>_searchWindow(()=>search(keyword,1));

  @override
  Future<List<Room>> search(String text,int page) async {
    if (page!=1) return const [];
    final term=text.trim();
    var link=recognize(term);
    if (link==null) {
      final short=shareLinks(term).where(TikTokLiveLink.short).firstOrNull;
      if (short!=null) {
        final client=http;
        if (client is! PublicRoomRedirects) return const [];
        final version=_profileVersion;
        final target=await (client as PublicRoomRedirects).expandedRoomLink(short);
        if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
        if (target==null || TikTokLiveLink.parse(target)==null) return const [];
        link=recognize(target.toString());
        if (link==null) return const [];
      }
    }
    final name=term.replaceFirst(RegExp(r'^@'),'').toLowerCase();
    if (link==null && !TikTokLiveLink.username(name)) return const [];
    try {
      return [(await _readProgramme(link??stub(name))).room];
    } on _MissingTikTokRoom {
      return const [];
    } on Failure catch (failure) {
      if (failure.httpStatus==404) return const [];
      rethrow;
    }
  }

  // Use the canonical public page, never a supplied share or tracking URL.
  Map<String,String> _pageHeaders(String? slug) {
    final page=slug==null?Uri.https(home,'/live'):RoomId(id,slug).publicPage;
    if (page==null) throw const Failure(Problem.malformed,'房间标识无效');
    return {...headers,'Origin':page.origin,'Referer':page.toString()};
  }

  Future<Json> _programmeData(Uri uri,{String? slug}) async {
    // Both 4 MiB media containers may appear as strings in the same reply.
    const limit=12*1024*1024;
    final body=await http.read(uri,headers:{
      ..._pageHeaders(slug),'Accept':'application/json, text/plain, */*',
      'Accept-Language':'en-US,en;q=0.9',
    },maxBytes:limit);
    if (body.isEmpty) throw const Failure(Problem.unavailable,'平台未返回访客数据');
    if (body.length>limit || body.length>limit~/3 && utf8.encode(body).length>limit) {
      throw const Failure(Problem.malformed,'访客页面数据量过大');
    }
    try {
      final parsed=jsonDecode(body);
      if (parsed is Json) return parsed;
    } on FormatException {
      throw const Failure(Problem.malformed,'未识别平台响应');
    }
    throw const Failure(Problem.malformed,'未识别平台响应');
  }

  // Only a temporary share key takes this path. A bare numeric username
  // always takes the normal user lookup, even when it has 19 digits.
  Future<Room> _presenterOf(Room candidate) async {
    final code=candidate.id.value;
    if (!TikTokLiveLink.broadcast(code)) return candidate;
    final show=code.substring(5);
    final result=await _programmeData(Uri.https('webcast.tiktok.com','/webcast/room/info/',{
      'aid':'1988','room_id':show,
    }));
    final status=_status(result['status_code']);
    if (status==null && result.containsKey('status_code')) {
      throw const Failure(Problem.malformed,'未能确认 TikTok 账号');
    }
    if (status!=0) throw const _MissingTikTokRoom();
    final row=_map(result['data']),owner=_map(row['owner']);
    final ids={TikTokLiveLink.number(row['id']),TikTokLiveLink.number(row['id_str'])}..remove('');
    final users={TikTokLiveLink.number(owner['id']),TikTokLiveLink.number(owner['id_str']),
      TikTokLiveLink.number(row['owner_user_id']),..._confirmedOwners(candidate)}..remove('');
    final slug=_text(owner['display_id']).toLowerCase();
    if (ids.length!=1 || !ids.contains(show) || users.length>1 || !TikTokLiveLink.username(slug)) {
      throw const Failure(Problem.malformed,'未能确认 TikTok 账号');
    }
    // A shared show can have ended since it was copied. Ask the confirmed
    // presenter for their current status without inheriting the old stream.
    return Room(RoomId(id,slug),name:slug,title:title,userId:users.firstOrNull??'',lookupHint:true);
  }

  // Never downgrade an explicit anchor to a directory hint, even if a
  // caller supplied an incomplete or inconsistent owner value.
  static Set<String> _confirmedOwners(Room room)=>{
    TikTokLiveLink.number(room.userId),room.facts?.anchorId??'',
  }..remove('');

  static bool _matchesPresenter(Room room,String owner,String programme) {
    if (_confirmedOwners(room).any((expected)=>owner!=expected)) return false;
    final hint=TikTokLiveLink.owner(room.userId);
    if (hint.isEmpty || TikTokLiveLink.number(hint).isNotEmpty) return true;
    // The public feed can have a short owner label. It may be upgraded
    // only against the same live broadcast, never across a username change.
    return (room.facts?.anchorId??'').isEmpty && owner.isNotEmpty &&
        programme.isNotEmpty && TikTokLiveLink.number(room.liveOccurrence)==programme;
  }

  static String _text(Object? value)=>value is String && value.length<=8192?value.trim():'';

  static int? _status(Object? value) {
    if (value is int) return value;
    // The public API can encode integer state and time fields as JSON
    // numbers with a decimal point. Never round a fraction or an ID.
    if (value is double && value.isFinite && value.abs()<=9007199254740991 &&
        value==value.truncateToDouble()) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static bool _restricted(Object? value)=>value==true || value==1 || value=='1';

  static ListingNotice? _notice(Json user,Json live) {
    if (_restricted(live['ageRestricted']) || _restricted(live['isAgeRestricted']) ||
        _restricted(live['age_restricted']) || _restricted(live['regionRestricted'])) {
      return ListingNotice.restricted;
    }
    final private=user['secret'],paid=live['paidEvent'];
    if (private!=null && private is! bool ||
        paid!=null && paid is! Json && !(paid is List && paid.isEmpty)) {
      throw const Failure(Problem.malformed,'当前直播状态未知');
    }
    if (private==true) return ListingNotice.restricted;
    final members=live['liveSubOnly'],price=_map(paid)['paid_type'];
    if (members!=null && _status(members)==null || price!=null && _status(price)==null) {
      throw const Failure(Problem.malformed,'当前直播状态未知');
    }
    if (_status(members)==1) return ListingNotice.subscribers;
    if ((_status(price)??0)>0) return ListingNotice.paid;
    return null;
  }

  // Resolve the public programme separately from the media list. Refreshing
  // follows or reconnecting chat must not acquire or replace playback lines.
  final _reading=<(String,int),_TikProgrammeRead>{};
  Future<({Room room,Json live})> _inspect(Room room,{bool recovery=false}) async {
    try {
      return await _readProgramme(room,recovery:recovery);
    } on _MissingTikTokRoom {
      throw const Failure(Problem.unavailable,'未找到当前直播间');
    }
  }

  Future<({Room room,Json live})> _readProgramme(Room candidate,{bool recovery=false}) async {
    if (candidate.id.source!=id || !valid(candidate.id.value)) {
      throw const Failure(Problem.malformed,'房间标识无效');
    }
    final version=_profileVersion;
    final room=await _presenterOf(candidate);
    if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    final slug=room.id.value.toLowerCase();
    final key=(slug,version);
    final prior=_reading[key];
    final _TikProgrammeRead pending;
    if (prior!=null && (!recovery || prior.recovery)) {
      pending=prior;
    } else {
      pending=_TikProgrammeRead(_programmeData(Uri.https(home,'/api-live/user/room/',{
        'aid':'1988','sourceType':'54','staleTime':'600000','uniqueId':slug,
      }),slug:slug),recovery:recovery);
      _reading[key]=pending;
      prior?.supersede(pending);
    }
    final Json result;
    try {
      result=await pending.result;
    } finally {
      if (identical(_reading[key],pending)) _reading.remove(key);
    }
    if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    final payload=_map(result['data']);
    final user=_map(payload['user']),live=_map(payload['liveRoom']);
    if (_restricted(result['regionRestricted']) || _restricted(payload['regionRestricted']) ||
        _restricted(live['regionRestricted']) || _restricted(user['regionRestricted'])) {
      throw const Failure(Problem.unavailable,'TikTok 在当前地区未开放此直播');
    }
    final code=_status(result['statusCode']);
    if (code!=0) {
      final message=_text(result['message']).toLowerCase();
      if (code==19881007 || message.contains('not exist') || message.contains('not_found')) {
        throw const _MissingTikTokRoom();
      }
      throw const Failure(Problem.unavailable,'未能确认 TikTok 账号');
    }
    // user.status is a fallback for a missing status field inside a
    // liveRoom object, never evidence that a missing room object is live.
    if (payload['user'] is! Json || payload['liveRoom'] is! Json) {
      throw const Failure(Problem.malformed,'未能确认 TikTok 账号');
    }
    final owner=TikTokLiveLink.number(user['id']);
    final status=switch(_status(live['status']??user['status'])) {
      2=>Broadcast.live,4=>Broadcast.offline,_=>Broadcast.unknown,
    };
    final on=status==Broadcast.live;
    final programme=on?TikTokLiveLink.number(user['roomId']):'';
    if (_text(user['uniqueId']).toLowerCase()!=slug || !_matchesPresenter(room,owner,programme)) {
      throw const Failure(Problem.unavailable,'未能确认 TikTok 账号');
    }
    // Offline responses can still include the previous stream's viewer
    // restrictions and media. Validate eligibility only when on air.
    // The drawer can be more explicit than the public user response.
    // Retain a viewing restriction for this programme only. A later
    // verified broadcast is independent of the earlier one.
    final held=room.listingNotice==ListingNotice.restricted &&
        room.liveOccurrence.isNotEmpty && (programme.isEmpty || room.liveOccurrence==programme);
    final notice=on?_notice(user,live)??(held?ListingNotice.restricted:null):null;
    final stats=_map(live['liveRoomStats']);
    final name=_firstLabel([_text(user['nickname']),if (!room.lookupHint) room.name,slug]);
    final epoch=on?_status(live['startTime']):null;
    final start=epoch!=null && epoch>=946684800 && epoch<=4102444800?_time(epoch):null;
    // The last show's title and cover can still be on an offline page.
    // Do not copy its category or artwork into the next live programme,
    // even when an intervening offline refresh cleared the room number.
    final started=start!=null && !start.isAfter(DateTime.now())?start:null;
    final previousStart=room.started;
    final changedShow=status==Broadcast.offline || room.status==Broadcast.offline ||
        room.broadcastId.isNotEmpty && programme.isNotEmpty && room.broadcastId!=programme ||
        started!=null && previousStart!=null && !started.isAtSameMomentAs(previousStart);
    final keepCover=on && !changedShow && (room.broadcastId.isEmpty || room.broadcastId==programme);
    final account=RoomId(id,slug);
    final card=Room(account,userId:owner,name:name,title:_firstLabel([_text(live['title']),name]),
      listingNotice:notice,
      link:account.publicPage,
      avatar:_TikCatalog._art(user['avatarLarger'])??_TikCatalog._art(user['avatarMedium'])??
          _TikCatalog._art(user['avatarThumb'])??_TikCatalog._art(room.avatar?.toString()),
      cover:_TikCatalog._art(live['coverUrl'])??_TikCatalog._art(live['squareCoverImg'])??
          _TikCatalog._art(live['cover'])??(keepCover?_TikCatalog._art(room.cover?.toString()):null),
      started:started,
      online:on?Room.count(stats['userCount']):null,
      facts:LiveRoomFacts(channel:slug,anchorId:owner,
        notice:'在线人数是正在看的人数，累计是进过直播间的人数。',
        introduction:_searchCut(_text(user['signature']),2048),
        followers:Room.count(_map(payload['stats'])['followerCount']),
        totalViewers:on?Room.count(stats['enterCount']):null),
      broadcastId:programme,
      areaId:changedShow?'':room.areaId,group:changedShow?'':room.group,status:status);
    return (room:card,live:on && notice==null?live:const <String,Object?>{});
  }

  @override Future<Room> status(Room room) async => (await _inspect(room)).room;

  static final _dimensions=RegExp(r'^([1-9]\d{1,4})x([1-9]\d{1,4})$');
  static final _height=RegExp(r'^[1-9]\d{2,4}p$');
  static final _tierName=RegExp(r'^[a-z0-9_]{1,24}$');
  static const _tiers={
    'origin':'原画','uhd_60':'超清 60 帧','hd_60':'高清 60 帧','uhd':'超清',
    'hd':'高清','sd':'标清','ld':'流畅','auto':'自动',
  };

  // Variants in hevcStreamData can still carry AVC (notably origin).
  // One menu entry per tier; leave transport and codec to the line picker.
  List<Line> _variants(Room presenter,Json live) {
    var malformed=false;
    final transports=<Uri,(String,String)>{};
    final groups=<(String,String),({String label,String resolution,
        ({int width,int height})? size,int? bitrate,Map<String,List<Uri>> urls})>{};
    for (final key in const ['streamData','hevcStreamData']) {
      final container=live[key];
      if (container==null) continue;
      final pull=_map(container)['pull_data'];
      if (pull is! Json) {
        malformed=true;
        continue;
      }
      final raw=pull['stream_data'];
      if (raw==null || raw is String && raw.trim().isEmpty) continue;
      if (raw is! String || raw.length>4194304) {
        malformed=true;
        continue;
      }
      final Object? tiers;
      try {
        tiers=_map(jsonDecode(raw))['data'];
      } on FormatException {
        malformed=true;
        continue;
      }
      if (tiers is! Json || tiers.length>32) {
        malformed=true;
        continue;
      }
      final labels=<String,String>{};
      for (final row in _rows(_map(pull['options'])['qualities']).take(80)) {
        final title=_text(row['name']),tier=_text(row['sdk_key']).toLowerCase();
        if (_tierName.hasMatch(tier) && title.isNotEmpty && title.length<=32) labels[tier]=title;
      }
      for (final entry in tiers.entries) {
        final tier=entry.key.trim().toLowerCase();
        if (tier=='ao') continue;
        final track=_map(entry.value)['main'];
        if (!_tierName.hasMatch(tier) || track is! Json) {
          malformed=true;
          continue;
        }
        final rawMeta=track['sdk_params'];
        if (rawMeta is String && rawMeta.length>65536) {
          malformed=true;
          continue;
        }
        final meta=rawMeta is String?rawMeta.trim():rawMeta;
        final decoded=_looseJson(meta);
        if (meta!=null && meta!='' && decoded is! Json) {
          malformed=true;
          continue;
        }
        final sdk=_map(decoded);
        final codec=switch(_str(sdk['VCodec']??sdk['v_codec']).toLowerCase()) {
          'avc' || 'h264'=>'h264',
          'hevc' || 'h265' || 'bytevc1'=>'h265',
          ''=>key=='streamData'?'h264':'h265',
          _=>'',
        };
        if (codec.isEmpty) {
          malformed=true;
          continue;
        }
        final resolution=_text(sdk['resolution']).toLowerCase();
        final res=_dimensions.firstMatch(resolution);
        final w=_number(res?[1]),h=_number(res?[2]);
        final size=w>0 && h>0 && w<=16384 && h<=16384?(width:w,height:h):null;
        final bps=Room.count(sdk['vbitrate']);
        final previous=groups[(tier,codec)];
        final urls=previous?.urls??<String,List<Uri>>{};
        var offered=false;
        for (final proto in const ['flv','hls']) {
          final offeredUrl=track[proto];
          final rawUrl=offeredUrl is String?offeredUrl.trim():offeredUrl;
          if (rawUrl==null || rawUrl=='') continue;
          if (rawUrl is! String || rawUrl.length>65536 || !rawUrl.startsWith('https://') ||
              RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(rawUrl)) {
            malformed=true;
            continue;
          }
          final url=_webUrl(rawUrl);
          if (url==null || url.userInfo.isNotEmpty || url.hasFragment || url.hasPort ||
              !const ['tiktokcdn.com','tiktokv.com','byteoversea.com','tiktokcdn-us.com','tiktokcdn-eu.com']
                  .any((domain)=>_atHost(url.host,domain))) {
            malformed=true;
            continue;
          }
          // Deduplicate within the declared tier. A shared transport on
          // another tier must not erase its selection on the next refresh.
          // Do not relabel the same bytes with a conflicting codec or format.
          if (transports.putIfAbsent(url,()=>(codec,proto))!=(codec,proto)) continue;
          final offers=urls.putIfAbsent(proto,()=> <Uri>[]);
          if (!offers.contains(url)) offers.add(url);
          offered=true;
        }
        if (!offered) continue;
        // One container may supply the bitrate or label missing from the
        // other. Do not borrow metadata from another codec of the same tier.
        groups[(tier,codec)]=(
          label:previous!=null && previous.label.isNotEmpty?previous.label:labels[tier]??'',
          resolution:previous!=null && previous.resolution.isNotEmpty?previous.resolution:
              size!=null?min(w,h).toString()+'p':_height.hasMatch(resolution)?resolution:'',
          size:previous?.size??size,bitrate:previous?.bitrate??(bps!=null && bps>0?bps:null),urls:urls,
        );
      }
    }
    // A broken container or transport must not hide a working sibling.
    // Distinguish a broken offer from a live page with no media yet.
    if (groups.isEmpty && malformed) {
      throw Failure(Problem.malformed,'直播线路数据异常',roomDetails:presenter);
    }
    final mediaHeaders=_pageHeaders(presenter.id.value);
    // QualityOrder uses provider order for nearest-tier selection. Keep
    // the quality ID independent of codec and restore the FLV/HLS ordering.
    final rank={for (final (i,tier) in _tiers.keys.indexed) tier:i};
    final order=groups.keys.toList()..sort((a,b) {
      final diff=(rank[a.$1]??rank.length).compareTo(rank[b.$1]??rank.length);
      if (diff!=0) return diff;
      return a.$1==b.$1?a.$2.compareTo(b.$2):a.$1.compareTo(b.$1);
    });
    final lines=<Line>[];
    for (final key in order) {
      final (tier,codec)=key;
      final group=groups[key]!;
      final name=tier=='origin'?'原画':group.label.isNotEmpty?group.label:
          group.resolution.isNotEmpty?group.resolution+(tier.endsWith('_60')?'60':''):
          _tiers[tier]??tier.toUpperCase();
      for (final proto in const ['flv','hls']) {
        final urls=group.urls[proto];
        if (urls==null) continue;
        for (final (i,url) in urls.indexed) {
          lines.add(Line(url,headers:mediaHeaders,quality:name,qualityId:tier,codec:codec,
            qualityAliases:{'$codec:$tier','$codec:$tier:flv','$codec:$tier:hls',
              if (group.label.isNotEmpty) group.label,if (codec=='h265') '$name · H.265'},
            routeId:i==0?proto:'$proto#${i+1}',formatId:proto,label:proto,
            declaredSize:group.size,declaredBitrate:group.bitrate,
            validity:_MediaDeadlines.of(id,url,format:proto)));
        }
      }
    }
    return lines;
  }

  // Only foreground recovery may move to a new show. A fresh user lookup
  // also validates the account behind a potentially reassigned username.
  @override
  Future<StreamInfo> refreshPresenter(Room previous) async {
    final owner=TikTokLiveLink.number(previous.userId);
    final show=TikTokLiveLink.number(previous.liveOccurrence);
    if (previous.id.source!=id || !TikTokLiveLink.username(previous.id.value) ||
        owner.isEmpty || show.isEmpty || previous.lookupHint || previous.finitePlayback ||
        previous.listingNotice!=null || _confirmedOwners(previous).length!=1) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    final media=await _playback(previous,recovery:true);
    final current=media.room;
    final next=TikTokLiveLink.number(current.liveOccurrence);
    final before=previous.started,after=current.started;
    if (current.id!=previous.id || current.userId!=owner || next.isEmpty ||
        before!=null && after!=null && (after.isBefore(before) ||
            next==show && !after.isAtSameMomentAs(before))) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    return media;
  }

  @override
  Future<StreamInfo> detail(Room room)=>_playback(room,recovery:false);

  // A pending ordinary detail may already contain the expiring address.
  // Share only the new lookup with other renewals. FreshLine.fetch still
  // requires the original show, unlike foreground presenter recovery.
  @override
  Future<StreamInfo> resolveFresh(Room room,String codec)=>_playback(room,recovery:true);

  Future<StreamInfo> _playback(Room room,{required bool recovery}) async {
    final current=await _inspect(room,recovery:recovery);
    if (current.room.status==Broadcast.unknown) {
      throw Failure(Problem.unavailable,'当前直播状态未知',roomDetails:current.room);
    }
    if (current.room.status!=Broadcast.live) throw Failure(Problem.offline,'该主播未开播',roomDetails:current.room);
    if (current.room.listingNotice!=null) {
      throw Failure(Problem.login,'TikTok 要求在官网确认观看资格',roomDetails:current.room);
    }
    final lines=_variants(current.room,current.live);
    if (lines.isEmpty) throw Failure(Problem.unavailable,'未取得公开线路',roomDetails:current.room);
    return StreamInfo(current.room,lines);
  }
}
