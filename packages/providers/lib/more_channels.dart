part of 'astra_providers.dart';

class YouTubeLive extends _DirectorySite with _PagedDirectory,_PagedSearch implements PagedAreas,VariantSource,SharedRoomSource,RecoverySource {
  int _catalogGeneration=0;
  _YouTubeDirectory? _directory;
  ({int profile,Future<_YouTubeDirectory> request})? _loading;
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat,Capability.categories};
  YouTubeLive(Transport http):super(http,'youtube','YouTube Live','www.youtube.com');
  static final _video=YouTubeAddress.video;
  @override bool valid(String v)=>YouTubeAddress.valid(v);
  @override String? pathId(Uri uri)=>YouTubeAddress.parse(uri);

  String _text(Object? value){
    if (value is String) return value;
    final data=_map(value);
    if(data['simpleText']!=null)return _str(data['simpleText']);
    if(data['content'] is String) return _str(data['content']);
    return _rows(data['runs']).map((entry)=>_str(entry['text'])).join();
  }
  Uri? _thumb(Object? data)=>_poster(_map(data)['thumbnails']);
  Uri? _poster(Object? sources) {
    if (sources is! List || sources.length>64) return null;
    for (final source in sources.reversed) {
      final image=_webUrl(_map(source)['url']);
      if (image!=null && image.scheme=='https' && image.port==443 && image.userInfo.isEmpty &&
          (_atHost(image.host,'ytimg.com') || _atHost(image.host,'ggpht.com'))) return image;
    }
    return null;
  }
  @override
  Future<Map<String,String>> categories() async {
    final view=await _ensureShelves();
    if (view.shelves.isEmpty && view.next==null) {
      throw const Failure(Problem.unavailable,'YouTube 目前未列出带直播的分区');
    }
    return _areaIndex(view).categories;
  }

  @override
  Future<AreaIndex> groupedCategories() async=>_areaIndex(await _ensureShelves());
  @override
  Future<AreaCatalog> openAreas()=>_areaCatalog();

  @override
  Future<List<Room>> area(String area,int page)=>_directoryRooms(area,page);

  @override
  Future<List<Room>> directory(int page)=>_directoryRooms(null,page);

  @override
  RoomQuery openDirectory({String? area})=>_youtubeFeed(area:area??'');

  @override
  RoomQuery openRoomSearch(String keyword) {
    final text=keyword.trim();
    if (text.isEmpty || text.length>512) return (page) async=>_noHits;
    final linked=recognize(text);
    final direct=linked??(valid(text)?stub(text):null);
    // Eleven ASCII characters may be an ordinary search term.
    final ambiguous=linked==null && _video.hasMatch(text);
    return _youtubeFeed(keyword:text,direct:direct,ambiguous:ambiguous);
  }

  @override
  Future<Room> status(Room room)=>_refreshProgramme(room);

  @override
  Future<Room> resolveSharedRoom(Room candidate)=>_refreshProgramme(candidate,canonical:true);

  @override
  Future<StreamInfo> detail(Room room)=>_youtubeStreams(room,'','');

  @override
  Future<StreamInfo> variant(Room room,{required String level,required String route,
      required String codec})=>_youtubeStreams(room,level,route,keepLevel:true);

  @override
  Future<StreamInfo> recover(Room room,{required String level,required String route,
      required String codec})=>_youtubeStreams(room,level,route,keepLevel:true);
}

class SteamBroadcast extends _DirectorySite with _SingleFeed,_PagedDirectory,_PagedSearch
    implements SharedRoomSource,VariantSource {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  SteamBroadcast(Transport web):super(web,'steambroadcast','Steam 直播','steamcommunity.com');
  static final _profileName=RegExp(r'^[a-zA-Z0-9_-]{1,64}$');
  static final _accountBase=BigInt.parse('76561197960265728');
  static final _steamId=RegExp(r'^7656119\d{10}$');
  static final _profileEntry=RegExp(r'^vanity\.([a-zA-Z0-9_-]{1,64})$');
  @override bool valid(String name)=>_steamId.hasMatch(name) || _profileEntry.hasMatch(name);

  @override
  String? pathId(Uri uri) {
    if (uri.host!=home || uri.userInfo.isNotEmpty || uri.hasPort || uri.hasFragment) return null;
    final parts=uri.pathSegments.where((s)=>s.isNotEmpty).toList();
    return switch(parts) {
      ['broadcast','watch',final key] || ['profiles',final key] when _steamId.hasMatch(key)=>key,
      ['id',final name] when _profileName.hasMatch(name)=>'vanity.'+name,
      _=>null,
    };
  }

  @override
  Room? recognize(String input)=>_steamId.hasMatch(input.trim())?stub(input.trim()):super.recognize(input);

  // Never persist the vanity name as a channel. An exact profile lookup
  // resolves to a single numeric community ID before follows or playback.
  Future<Room> _canonical(Room request) async {
    if (request.id.source!=id) throw const Failure(Problem.malformed,'房间标识无效');
    final key=request.id.value;
    if (_steamId.hasMatch(key)) return request;
    final name=_profileEntry.firstMatch(key)?[1];
    if (name==null) throw const Failure(Problem.malformed,'房间标识无效');
    final xml=await http.read(Uri.https(home,'/id/'+name+'/',{'xml':'1'}),
        headers:{...headers,'Accept':'text/xml, application/xml, */*; q=0.8'},maxBytes:1048576);
    final actual=RegExp(r'<steamID64>\s*(7656119\d{10})\s*</steamID64>').allMatches(xml).singleOrNull?[1];
    if (actual==null) throw const Failure(Problem.unavailable,'未找到当前直播间');
    return stub(actual);
  }

  @override Future<Room> resolveSharedRoom(Room candidate)=>status(candidate);

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);
  @override
  RoomQuery openDirectory({String? area}) {
    if (area!=null && area!=_section.code) throw const Failure(Problem.unavailable,'分区已变更，请刷新');
    return _numberedRooms(this,_cards,limit:10000);
  }

  @override
  RoomQuery openRoomSearch(String keyword) {
    final exact=recognize(keyword);
    if (exact!=null) return _searchWindow(() async=>[await status(exact)]);
    if (!_searchWords(keyword,limit:200)) return (_) async=>_noHits;
    final lower=keyword.toLowerCase();
    final reader=openDirectory();
    return (page) async {
      final feed=await reader(page);
      return (rooms:feed.rooms.where((r)=>_containsQuery(r,lower,group:true)).toList(),more:feed.more);
    };
  }

  Future<RoomSearchPage> _cards(int page) async {
    if (page<1 || page>10000) return _noHits;
    final endpoint=Uri.https(home,'/apps/allcontenthome',{
      'l':'english','browsefilter':'trend','appHubSubSection':'13','forceanon':'1','p':page.toString(),
      'broadcastsoffset':((page-1)*10).toString(),'numperpage':'10'});
    final doc=htmlParser.parse(await http.read(endpoint,headers:headers,maxBytes:4194304));
    final output=<RoomId,Room>{};
    for (final block in doc.querySelectorAll('.Broadcast_Card').take(50)) {
      final href=block.querySelector('a[href*="/broadcast/watch/"]')?.attributes['href'];
      if (href==null) continue;
      String? code;
      try {
        final link=endpoint.resolve(href);
        if (!const {'https','http'}.contains(link.scheme) || link.userInfo.isNotEmpty ||
            link.hasPort || link.pathSegments.length!=3) continue;
        code=pathId(link);
      } on FormatException { continue; }
      if (code==null || !_steamId.hasMatch(code)) continue;
      final key=RoomId(id,code);
      String words(String selector)=>block.querySelector(selector)?.text.trim().replaceAll(RegExp(r'\s+'),' ')??'';
      final author=_firstLabel([words('.apphub_CardContentAuthorName a'),words('.apphub_CardContentAuthorName'),code]);
      final game=words('.apphub_CardContentTitle');
      final type=words('.apphub_CardContentType').replaceFirst(RegExp(r'\s*Broadcast$',caseSensitive:false),'').trim();
      final label=words('.apphub_CardContentViewers');
      final value=RegExp(r'^([\d,._ ]+)\s+viewers?$',caseSensitive:false).firstMatch(label)?[1]
          ?.replaceAll(RegExp(r'\D'),'');
      output.putIfAbsent(key,()=>Room(key,name:author,userId:key.value,title:_firstLabel([type,game,author]),
        online:value!=null && value.length<=12?Room.count(value):null,
        cover:_webUrl(block.querySelector('.apphub_CardContentPreviewImage')?.attributes['src']),
        avatar:_webUrl(block.querySelector('.appHubIconHolder img')?.attributes['src']),
        areaId:_section.code,group:game.isEmpty?_section.label:game,status:Broadcast.live));
    }
    int param(String name)=>_number(doc.querySelector('input[name="'+name+'"]')?.attributes['value']);
    final more=page<10000 && output.isNotEmpty && param('p')==page+1 && param('broadcastsoffset')==page*10;
    return (rooms:output.values.toList(),more:more);
  }
  static bool _yes(Object? value)=>const {true,1,'1','true'}.contains(value);
  Map<String,String> _roomHeaders(String key)=>{
    ...headers,'Accept-Language':'en-US,en;q=0.9','Referer':'https://'+home+'/broadcast/watch/'+key,
  };

  Future<({String name,Uri? avatar})> _profile(Room room) async {
    final key=room.id.value;
    final account=BigInt.parse(key)-_accountBase;
    final fallback=(name:room.lookupHint?key:room.name,avatar:room.avatar);
    if (account.isNegative || account==BigInt.zero) return fallback;
    try {
      final response=await data(home,'/miniprofile/'+account.toString()+'/json')
          .timeout(const Duration(seconds:3));
      final name=_htmlChatText(_str(response['persona_name'])).trim();
      final avatar=_webUrl(response['avatar_url']);
      return (name:name.isEmpty || name==key?fallback.name:name,
          avatar:avatar?.scheme=='https'?avatar:fallback.avatar);
    } on Failure catch (e) {
      if (e.kind==Problem.cancelled) rethrow;
    } on Exception {
      // A missing community profile does not prove an offline broadcast.
    }
    return fallback;
  }

  @override Future<Room> status(Room request) async {
    final room=await _canonical(request);
    final key=room.id.value;
    final info=await data(home,'/broadcast/getbroadcastinfo/',{'steamid':key,'broadcastid':'0','location':'5'});
    final result=_number(info['success']);
    if (result!=1 && result!=42) throw const Failure(Problem.unavailable,'Steam 直播信息不可用');
    final state=info['is_online'];
    // The offline response is just {"success":42}, with no is_online.
    if (result==1 && !_yes(state) && !const {false,0,'0','false'}.contains(state)) {
      throw const Failure(Problem.unavailable,'Steam 未提供确定的直播状态');
    }
    final on=result==1 && _yes(state);
    final replay=on && _yes(info['is_replay']);
    final profile=await _profile(room);
    final game=on?_htmlChatText(_str(info['app_title'])):'';
    return Room(room.id,userId:key,name:profile.name,avatar:profile.avatar,
        title:_firstLabel([if (on) _htmlChatText(_str(info['title'])),game,profile.name]),
        cover:on?_webUrl(info['thumbnail_url'])??room.cover:null,areaId:_section.code,
        group:game.isEmpty?_section.label:game,status:replay?Broadcast.replay:on?Broadcast.live:Broadcast.offline,
        online:on && !replay?Room.count(info['viewer_count']):null,
        broadcastId:on && !replay?_occurrenceNumber(info['broadcastid']):'');
  }

  Future<Json> broadcast(String key)async{
    if (!_steamId.hasMatch(key)) throw const Failure(Problem.malformed,'房间标识无效');
    final manifest=await data(home,'/broadcast/getbroadcastmpd/',{'broadcastid':'0','steamid':key,'viewertoken':'0','sessionid':''});
    final state=_str(manifest['success']).toLowerCase();
    if(['offline','unavailable','no_broadcast','not_live'].contains(state))throw const Failure(Problem.offline,'直播已结束');
    if(['missing_subscription','user_restricted'].contains(state))throw const Failure(Problem.login,'请在 Steam 确认直播访问资格');
    if(state!='ready')throw const Failure(Problem.unavailable,'Steam 直播尚未准备好');
    return manifest;
  }
  static bool _origin(Uri uri) {
    if (uri.scheme!='https' || uri.userInfo.isNotEmpty || uri.hasFragment || uri.port!=443 ||
        !_atHost(uri.host,'steamcontent.com')) return false;
    final origin=uri.queryParametersAll['broadcast_origin']?.singleOrNull?.toLowerCase();
    return origin!=null && origin.length<=255 && RegExp(r'^[a-z0-9.-]+$').hasMatch(origin) &&
        _atHost(origin,'steamserver.net');
  }

  static bool _masterFor(Uri uri,String key) {
    if (!_origin(uri)) return false;
    final parts=uri.pathSegments;
    return parts.length==7 && parts[0]=='broadcast' && parts[1]==key &&
        RegExp(r'^[1-9]\d{0,19}$').hasMatch(parts[2]) && parts[3]=='hls_manifest' &&
        parts[4]=='0' && parts[5].toLowerCase()==uri.host && parts[6]=='master.m3u8';
  }

  @override Future<StreamInfo> detail(Room room)=>_select(room,'');
  @override
  Future<StreamInfo> variant(Room room,{required String level,required String route,
      required String codec})=>_select(room,level);

  Future<StreamInfo> _select(Room request,String level) async {
    final room=await _canonical(request);
    final key=room.id.value;
    final manifest=await broadcast(key);
    final show=_occurrenceNumber(manifest['broadcastid']);
    final replay=_yes(manifest['is_replay']);
    if (level.isNotEmpty && (room.liveOccurrence.isNotEmpty && show!=room.liveOccurrence ||
        replay!=(room.status==Broadcast.replay))) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    final hls=_webUrl(manifest['hls_url']);
    if (hls==null || !_masterFor(hls,key)) {
      throw const Failure(Problem.unavailable,'Steam 尚未发布播放列表');
    }
    final extra=_str(manifest['cdn_auth_url_parameters']).replaceFirst(RegExp(r'^[?&]'),'');
    if(extra.length>8192||extra.contains('#'))throw const Failure(Problem.malformed,'媒体参数无效');
    final stream=extra.isEmpty?hls:hls.replace(query:[if(hls.query.isNotEmpty)hls.query,extra].join('&'));
    final master=Line(stream,quality:'自动',qualityId:'auto',qualityAliases:const ['自动','自适应 HLS'],
        headers:{..._roomHeaders(key),'Origin':'https://'+home},label:'hls',formatId:'hls',routeId:'steamcontent');
    // The path component after steamId belongs to this media tree, not
    // necessarily to broadcastid. Keep both audio and video under that root.
    final parent=stream.path.substring(0,stream.path.lastIndexOf('/')+1);
    final tracks=await _readRenditions(http,master,allowed:(child)=>
        child.host==stream.host && child.path.startsWith(parent) &&
        child.path.endsWith('.m3u8') && _origin(child));
    final profile=await _profile(room);
    final current=Room(room.id,name:profile.name,userId:key,avatar:profile.avatar,
        title:_firstLabel([_htmlChatText(_str(manifest['title'])),if (!room.lookupHint) room.title,profile.name]),
        cover:room.cover,areaId:_section.code,group:room.group.isEmpty?_section.label:room.group,
        online:replay?null:Room.count(manifest['num_viewers']),
        broadcastId:replay?'':show,status:replay?Broadcast.replay:Broadcast.live);
    final byTier=<String,_HlsChoice>{};
    for (final track in tracks) {
      if (track.audio || track.height==0 || track.width==0) continue;
      final tier=track.height.toString()+'p'+(track.fps>30?track.fps.toString():'');
      final prior=byTier[tier];
      if (prior==null || prior.bps<track.bps) byTier[tier]=track;
    }
    final levels=byTier.entries.toList()..sort((a,b) {
      final x=a.value,y=b.value;
      return x.height==y.height?y.fps.compareTo(x.fps):y.height.compareTo(x.height);
    });
    final groups=<String,List<Line>>{
      for (final entry in levels)
        entry.key:[entry.value.line(master,site:id,name:entry.key,key:entry.key)],
      'auto':[master],
    };
    if (level.isNotEmpty && !groups.containsKey(level)) {
      throw const Failure(Problem.unavailable,'所选画质已失效，请重新选择');
    }
    return StreamInfo.renditions(current,groups,level.isEmpty?'auto':level);
  }
}

class PandaLive extends _DirectorySite with _FixedSections,_PagedDirectory,_PagedSearch {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  PandaLive(Transport http):super(http,'pandalive','PandaLive','www.pandalive.co.kr');
  @override bool valid(String code)=>RegExp(r'^[A-Za-z0-9_]{1,64}(?:@[A-Za-z0-9_]{2,16})?$').hasMatch(code) ||
      RegExp(r'^[a-zA-Z0-9_-][a-zA-Z0-9_.-]{0,63}$').hasMatch(code);
  @override String? pathId(Uri uri) {
    if (uri.userInfo.isNotEmpty || ![home,'pandalive.co.kr'].contains(uri.host)) return null;
    return switch (uri.pathSegments.where((s)=>s.isNotEmpty).toList()) {
      ['play',final code] || ['live','play',final code]=>code,
      _=>null,
    };
  }
  bool flag(Object? v)=>['Y','1','TRUE'].contains(_str(v).toUpperCase());
  bool available(Json raw)=>raw['type']=='free'&&!flag(raw['isPw'])&&!flag(raw['isAdult']);
  Future<Json> form(String path,Map<String,String> fields,{String? referer})async{
    final raw=await http.read(Uri.https('api.pandalive.co.kr','/v1/'+path),headers:{
      ...headers,'Origin':'https://'+home,
      'Referer':referer??'https://'+home+(fields['userId']==null?'/live':'/play/'+fields['userId']!),
    },form:fields,maxBytes:4194304);
    final root=_map(jsonDecode(raw));
    if ((root['result']??root['success'])!=true || root['success']==false) {
      final reason=_str(_map(root['errorData'])['code']).toLowerCase();
      if (_str(root['message']).contains('유저 정보가 없습니다')) {
        throw const Failure(Problem.unavailable,'未找到主播');
      }
      if (reason=='castend' || reason=='castended') throw const Failure(Problem.offline,'本场直播已结束');
      if (const {'needlogin','needadult','needpassword','password'}.contains(reason)) {
        throw const Failure(Problem.login,'该直播不是公开访客场次');
      }
      if (root['result']==false || root['success']==false) {
        throw const Failure(Problem.unavailable,'平台未开放该场直播');
      }
      throw const Failure(Problem.malformed,'PandaLive 目录格式异常');
    }
    return root['data'] is Json?_map(root['data']):root;
  }
  String _tab(Json data) {
    final category=_str(data['category']);
    if (_labels.containsKey(category)) return category;
    return switch(_str(data['newBjYN']).toUpperCase()) {
      'Y' || '1' || 'TRUE'=>'newbj',
      'N' || '0' || 'FALSE'=>'public',
      _=>'',
    };
  }

  String _showId(Json data) {
    final show=_str(data['code']);
    if (Room.validOccurrence(show)) return show;
    final time=_RegionalSite.civilTime(data['startTime'],utcHours:9);
    return time==null?'':'start-'+time.millisecondsSinceEpoch.toString();
  }

  Room? card(Json data,{bool listing=false,Room? profile}){
    final who=_str(data['userId']);
    if (!valid(who) || flag(data['blockService']) || !listing && !available(data)) return null;
    final tab=_tab(data);
    final replay=data['onAirType']=='rec' || data['liveType']=='rec';
    final limits=_limits(data);
    final nick=_firstLabel([data['userNick'],profile?.name,who]);
    final uid=_occurrenceNumber(data['userIdx']);
    return Room(RoomId(id,who),userId:uid,name:nick,broadcastId:_showId(data),
      title:_firstLabel([data['title'],profile?.title,nick]),listingNotice:limits,
      online:Room.count(data['user']),facts:LiveRoomFacts(channel:who,anchorId:uid,
        totalViewers:Room.count(data['playCnt']),
        followers:Room.count(data['fanCnt'])??profile?.facts?.followers,
        introduction:profile?.facts?.introduction??''),
      areaId:tab,group:_labels[tab]??'',avatar:_webUrl(data['userImg'])??profile?.avatar,
      cover:limits==null?_webUrl(data['thumbUrl']??data['ivsThumbnail'])??profile?.cover:null,
      started:_RegionalSite.civilTime(data['startTime'],utcHours:9),
      status:replay?Broadcast.replay:Broadcast.live);
  }

  ListingNotice? _limits(Json data) {
    if (available(data)) return null;
    if (flag(data['isAdult'])) return ListingNotice.restricted;
    if (flag(data['isPw'])) return ListingNotice.password;
    return switch(_str(data['type'])) {
      'pay'=>ListingNotice.paid,'fan'=>ListingNotice.subscribers,_=>ListingNotice.restricted,
    };
  }

  Room? _broadcaster(Json row) {
    final code=_str(row['userId']),index=_occurrenceNumber(row['userIdx']);
    if (!valid(code) || index.isEmpty || flag(row['blockService'])) return null;
    final nick=_firstLabel([row['userNick'],code]);
    final media=row['media'];
    if (media!=null && (media is! Json || _str(media['userId']).toLowerCase()!=code.toLowerCase() ||
        _occurrenceNumber(media['userIdx'])!=index)) return null;
    final state=_map(media);
    final offline=media==null || const {'N','FALSE','0'}.contains(_str(state['isLive']).toUpperCase());
    final profile=Room(RoomId(id,code),name:nick,title:_firstLabel([row['channelTitle'],nick]),userId:index,
        avatar:_webUrl(row['thumbUrl']),cover:_webUrl(row['channelBannerUrl']),
        facts:LiveRoomFacts(channel:code,anchorId:index,followers:Room.count(row['fanCnt']),
            introduction:_RegionalSite.bio(row['channelDesc'])),
        status:offline?Broadcast.offline:Broadcast.unknown);
    return flag(state['isLive'])?card(state,listing:true,profile:profile):profile;
  }

  Future<RoomSearchPage> _matches(String keyword,int page,{required bool anchors}) async {
    const size=15;
    final offset=(page-1)*size;
    final src=anchors?'bj':'live';
    final result=await form(anchors?'live/bj_list':'live/index',{
      'offset':offset.toString(),'limit':size.toString(),'searchVal':keyword,
      if (!anchors) 'orderBy':'user',
    },referer:Uri.https(home,'/search/'+src,{'text':keyword}).toString());
    final (rows,more)=_page(result,page,size);
    final entries=<RoomId,Room>{};
    for (final row in rows) {
      if (flag(row['blockService'])) continue;
      final room=anchors?_broadcaster(row):flag(row['isLive'])?card(row,listing:true):null;
      if (room!=null) entries.putIfAbsent(room.id,()=>room);
    }
    return (rooms:entries.values.toList(),more:more);
  }

  @override
  RoomQuery openRoomSearch(String keyword) {
    final direct=recognize(keyword);
    if (direct!=null) return _searchWindow(() async=>[await status(direct)]);
    if (keyword.length<2 || !_searchWords(keyword)) return (_) async=>_noHits;
    // Each endpoint advances only after its own valid page. A partial
    // failure leaves the other endpoint's items usable and is retried next.
    final pending=<bool,int>{false:1,true:1};
    var revision=0;
    return (page) async {
      if (page<1 || page>10000) return _noHits;
      final ticket=++revision;
      final parts=<bool,RoomSearchPage>{};
      Object? problem;
      Future<void> read(bool anchors,int number) async {
        try {
          parts[anchors]=await _matches(keyword,number,anchors:anchors).timeout(const Duration(seconds:7));
        } on Exception catch (error) { problem=error; }
      }
      await Future.wait([for (final pair in pending.entries) read(pair.key,pair.value)]);
      if (ticket!=revision) throw const Failure(Problem.cancelled,'搜索已更新');
      final result=<RoomId,Room>{};
      for (final key in [false,true]) {
        final batch=parts[key];
        if (batch==null) continue;
        for (final row in batch.rooms) { result.putIfAbsent(row.id,()=>row); }
      }
      Room? first;
      if (page==1 && valid(keyword)) {
        final address=RoomId(id,keyword);
        first=result.remove(address);
        if (first==null) {
          try {
            first=await _member(stub(keyword)).timeout(const Duration(seconds:4));
          } on Failure catch (error) {
            if (error.kind!=Problem.unavailable) problem??=error;
          } on Exception catch (error) { problem??=error; }
        }
      }
      if (ticket!=revision) throw const Failure(Problem.cancelled,'搜索已更新');
      if (first==null && result.isEmpty && problem!=null) throw problem!;
      for (final pair in parts.entries) {
        if (pair.value.more) {
          pending[pair.key]=pending[pair.key]!+1;
        } else {
          pending.remove(pair.key);
        }
      }
      return (rooms:[if(first!=null) first,...result.values],more:pending.isNotEmpty && page<10000);
    };
  }

  Future<Room> _member(Room room) async {
    if (room.id.source!=id || !valid(room.id.value)) throw const Failure(Problem.malformed,'房间标识无效');
    final v=await form('member/bj',{'userId':room.id.value,'info':'media'});
    final user=_map(v['bjInfo']);
    if (user.isEmpty) throw const Failure(Problem.unavailable,'未找到主播');
    if (_str(user['id']).toLowerCase()!=room.id.value.toLowerCase()) {
      throw const Failure(Problem.malformed,'PandaLive 主播资料不匹配');
    }
    final entry=_broadcaster({
      ...user,'userId':room.id.value,'userIdx':user['idx'],'media':v['media'],
      'blockService':user['blockService'],'userNick':_firstLabel([user['nick'],user['userNick'],room.name]),
      'thumbUrl':_firstLabel([user['thumbUrl'],user['userImg'],room.avatar]),
    });
    if (entry==null || room.userId.isNotEmpty && entry.userId!=room.userId) {
      throw const Failure(Problem.malformed,'PandaLive 场次资料不匹配');
    }
    return entry;
  }

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);
  @override Future<List<Room>> _sectionPage(String code,int page)=>_directoryRooms(code,page);

  @override
  RoomQuery openDirectory({String? area}) {
    final section=DirectoryArea(id,area??'public');
    if (!section.valid) throw const Failure(Problem.unavailable,'分区已变更，请刷新');
    return _numberedRooms(this,(page) async {
      const size=30;
      final reply=await form('live/index',{'offset':((page-1)*size).toString(),
          'limit':'$size','orderBy':'hot',if (section.code=='newbj') 'onlyNewBj':'Y'});
      final (list,more)=_page(reply,page,size);
      final entries=<RoomId,Room>{};
      for (final row in list) {
        if (!flag(row['isLive'])) continue;
        final room=card(row,listing:true);
        if (room==null || section.code=='newbj' && room.areaId=='public') continue;
        entries.putIfAbsent(room.id,()=>room.areaId.isEmpty?
            room.inArea(section.code,_labels[section.code]!):room);
      }
      return (rooms:entries.values.toList(),more:more);
    },limit:1000);
  }

  // The upstream offset refers to raw rows, not usable/unique room cards.
  (List<Json>,bool) _page(Json result,int page,int size) {
    final meta=_map(result['page']);
    final rows=result['list'];
    final offset=(page-1)*size;
    final total=Room.count(meta['total']);
    if (rows is! List || rows.length>64 || total==null ||
        int.tryParse(_str(meta['offset']))!=offset || _number(meta['limit'])!=size ||
        _number(meta['page'])!=page) {
      throw const Failure(Problem.malformed,'PandaLive 目录格式异常');
    }
    return (_rows(rows),rows.isNotEmpty && offset+rows.length<total);
  }

  @override Future<Room> status(Room room)=>_member(room);

  Future<(Room,Json)> _publicShow(Room request) async {
    final profile=await _member(request);
    if (profile.status==Broadcast.offline) throw const Failure(Problem.offline,'主播未开播');
    if (profile.status==Broadcast.unknown) throw const Failure(Problem.unavailable,'场次状态未知');
    if (profile.listingNotice!=null) throw const Failure(Problem.login,'该直播不是公开访客场次');
    final response=await form('live/play',{'action':'watch','userId':profile.id.value,'password':'','shareLinkType':''});
    final media=_map(response['media']);
    if (_str(media['userId']).toLowerCase()!=profile.id.value.toLowerCase() ||
        _occurrenceNumber(media['userIdx'])!=profile.userId || flag(media['blockService'])) {
      throw const Failure(Problem.malformed,'PandaLive 场次资料不匹配');
    }
    if (!flag(media['isLive'])) throw const Failure(Problem.offline,'本场直播已结束');
    if (!available(media)) throw const Failure(Problem.login,'该直播不是公开访客场次');
    final current=card(media,profile:profile);
    if (current==null || profile.status!=current.status ||
        profile.liveOccurrence.isNotEmpty && current.liveOccurrence!=profile.liveOccurrence ||
        profile.started!=null && current.started!=null && profile.started!=current.started) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    final label=_labels[profile.areaId];
    return (current.areaId.isEmpty && label!=null?current.inArea(profile.areaId,label):current,response);
  }

  static bool _ivs(Uri uri)=>uri.scheme=='https' && uri.userInfo.isEmpty && !uri.hasFragment &&
      uri.host.endsWith('.live-video.net') && uri.path.toLowerCase().endsWith('.m3u8');

  // hls3, hls2 and hls are alternative entry points to the master. A
  // numbered provider field is not evidence for a separate quality.
  Iterable<Uri> _masters(Json options) sync* {
    final seen=<Uri>{};
    for (final field in const ['hls3','hls2','hls']) {
      final raw=options[field];
      if (raw is! List || raw.length>16) continue;
      for (final target in _rows(raw)) {
        final uri=_webUrl(target['url']);
        if (uri!=null && _ivs(uri) && seen.add(uri)) yield uri;
      }
    }
  }

  Future<List<Line>> _renditions(Room room,Json options) async {
    final referer=Uri.https(home,'/play/'+room.id.value);
    final mediaHeaders={...headers,'Origin':'https://'+home,'Referer':referer.toString()};
    final issued=DateTime.now();
    Line? fallback;
    for (final uri in _masters(options).take(3)) {
      final master=Line(uri,headers:mediaHeaders,label:'hls',formatId:'hls',routeId:'ivs',
          quality:'自动',qualityId:'auto',validity:_MediaDeadlines.of(id,uri,format:'hls',issued:issued));
      fallback??=master;
      final renditions=await _readRenditions(http,master,allowed:_ivs);
      final groups=<String>{};
      final ordered=<(_HlsChoice,String,String)>[];
      for (final option in renditions) {
        if (option.audio || option.height<10 || option.width<10 || option.fps>240) continue;
        final base=option.height.toString()+'p'+(option.fps>=50?'60':'');
        final suffix=groups.add(base)?'':'_'+(ordered.length+1).toString();
        ordered.add((option,base+suffix,suffix));
      }
      if (ordered.isEmpty) continue;
      ordered.sort((a,b) {
        final x=a.$1,y=b.$1;
        if (x.original!=y.original) return x.original?-1:1;
        if (x.height!=y.height) return y.height.compareTo(x.height);
        if (x.fps!=y.fps) return y.fps.compareTo(x.fps);
        return y.bps.compareTo(x.bps);
      });
      return [
        for (final (entry,key,suffix) in ordered)
          entry.line(master,site:id,name:entry.original?'原画':key,key:key,aliases:[
            if (entry.fps<50) entry.height.toString()+'p30'+suffix,
            if (entry.original) '原画',
          ]),
      ];
    }
    // If the auxiliary read fails, the native player can still open the
    // original adaptive playlist. Don't advertise it as a fixed rendition.
    if (fallback!=null) return [fallback];
    throw const Failure(Problem.unavailable,'未取得公开线路');
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final (current,response)=await _publicShow(room);
    return StreamInfo(current,await _renditions(current,_map(response['PlayList'])));
  }
}
