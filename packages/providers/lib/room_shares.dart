part of 'astra_providers.dart';

/// Room IDs here identify a broadcast. A user ID alone must not become a
/// room ID, nor should the last viewed broadcast be replaced silently.
class Xiaohongshu extends _DirectorySite with _PagedDirectory,_PagedSearch implements AreaSource, BroadcastMatch, PagedHostSearch {
  final PublicLivePages? visitor;
  Xiaohongshu(Transport http,{this.visitor}):super(http,'xiaohongshu','小红书','www.xiaohongshu.com');
  final _areaNames=<String,String>{};
  @override
  Set<Capability> get capabilities => {
    ...super.capabilities,Capability.categories,if(visitor != null) Capability.chat,
  };

  Future<Json> _feed({String? category,String cursor = '0'}) async {
    final path = category == null ? 'category' : 'v1/squarefeed';
    final query = <String,String>{
      if (category != null) ...{
        'category':category,'source':'13','pre_source':'','size':'27','cursor_score':cursor,
        'extra_info':'{"image_formats":["jpg","webp","avif"]}',
      },
    };
    try {
      final raw = await data('live-room.xiaohongshu.com','/api/sns/red/live/web/feed/' + path,query);
      final contents = _map(raw['data']);
      if (raw['success'] == true && _str(raw['code']) == '0' &&
          contents[category == null ? 'categories' : 'feeds'] is List) return contents;
    } catch (e) {
      if (e is Failure && e.kind == Problem.throttled) rethrow;
      if (visitor == null) rethrow;
    }
    final host = visitor;
    if (host == null) throw const Failure(Problem.unavailable,'小红书暂未开放游客列表，可粘贴直播间链接');
    return host.directory(category:category,cursor:cursor);
  }
  @override
  Future<Map<String,String>> categories() async {
    final groups = _rows((await _feed())['categories']);
    if (groups.isEmpty) throw const Failure(Problem.login,'小红书未开放访客分区，可使用分享链接');
    final names={for (final row in groups.take(100))
      if (RegExp(r'^\d{1,8}$').hasMatch(_str(row['id'])) && _str(row['desc']).isNotEmpty)
        _str(row['id']):_str(row['desc'])};
    _areaNames..clear()..addAll(names);
    return names;
  }
  @override bool valid(String v)=>RedLiveLink.valid(v);
  @override String? pathId(Uri uri)=>RedLiveLink.webNumber(uri);

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);
  @override Future<List<Room>> area(String area,int page)=>_directoryRooms(area,page);

  @override
  RoomQuery openDirectory({String? area}) {
    final code=area??'0',version=_profileVersion;
    return _roomCursor<String>(this,(_,cursor)=>_square(code,cursor??'0',version));
  }

  Future<_RoomChunk<String>> _square(String area,String cursor,int version) async {
    if (!RegExp(r'^\d{1,8}$').hasMatch(area)) throw const Failure(Problem.malformed,'小红书分区号无效');
    if (version!=_profileVersion) throw const Failure(Problem.cancelled,'小红书账号已切换');
    final res=await _feed(category:area,cursor:cursor);
    if (version!=_profileVersion) throw const Failure(Problem.cancelled,'小红书账号已切换');
    final list = res['feeds'];
    if(list is! List){
      if(res['success']==false)throw const Failure(Problem.login,'小红书暂未开放游客列表，可粘贴直播间链接');
      throw const Failure(Problem.unavailable,'未取得直播列表，请尝试通过直播间链接进入');
    }
    if (list.length>200) throw const Failure(Problem.malformed,'未取得直播列表，请尝试通过直播间链接进入');
    final cards=<Room>[],seen=<String>{};
    String scoreOf(Object? raw) {
      if (raw is! String && raw is! num) return '';
      final value=_str(raw);
      return value.length<=128 && !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)?value:'';
    }
    String next='';
    for(final row in list.whereType<Json>().take(200)){
      final score=scoreOf(row['cursor_score']);
      if(score.isNotEmpty) next=score;
      if(row['type']!='live'||row['model_type']!='live_v2')continue;
      final feed=_map(row['live']),info=_map(feed['t_room_info']),user=_map(feed['t_live_host_info']);
      final value=_str(info['room_id_str']??info['room_id']);
      if(!valid(value) || !seen.add(value))continue;
      final label=_areaNames[area];
      cards.add(Room(RoomId(id,value),name:_str(user['nickname']),userId:_hostId([user['user_id'],user['userId']]),
        areaId:label!=null || area!='0'?area:'',group:label??'',
        online:Room.count(info['member_count']),facts:_sessionTotals(value,info['uv']),
        avatar:_webUrl(user['avatar']),title:_str(info['name']),cover:_webUrl(info['cover']),started:_start(info),status:Broadcast.live));
    }
    if (res.containsKey('tail')) next=scoreOf(res['tail']);
    for(final card in cards) { _observe(card); }
    return (rooms:cards,next:next.isEmpty || next=='0' || next==cursor || res['has_more']==false?null:next);
  }
  static final _anchor=RegExp(r'^[0-9a-f]{24}$',caseSensitive:false);
  static String _hostId(Iterable<Object?> values) =>
      values.map(_str).where(_anchor.hasMatch).firstOrNull?.toLowerCase() ?? '';
  final _seen=<String,(DateTime,Room)>{};
  final _hosts=<RoomId,(String,String)>{};

  int? _observedProfile;
  void _syncObservers() {
    final current=_profileVersion;
    if (_observedProfile==current) return;
    _observedProfile=current;
    _hosts.clear();
    _seen.clear();
    _recentSquare=null;
  }

  void _observe(Room room) {
    _syncObservers();
    final uid=_hostId([room.userId]);
    if(uid.isEmpty || room.status!=Broadcast.live) return;
    _seen.remove(room.id.value);
    _seen[room.id.value]=(DateTime.now(),room);
    if(_seen.length>512) _seen.remove(_seen.keys.first);
  }

  static DateTime? _start(Json info) {
    for (final key in const ['startTime','start_time','liveStartTime','live_start_time']) {
      final value=_time(info[key]);
      if (value!=null && value.year>=2015 && !value.isAfter(DateTime.now())) return value;
    }
    return null;
  }

  Future<RoomSearchPage> _hostSearch(String text,int page) async {
    final source=http;
    if(source is! JsonPoster || page<1 || page>50 || text.length>200) return _noHits;
    final epoch=_profileVersion;
    final raw=await (source as JsonPoster).postJson(
      Uri.https('edith.xiaohongshu.com','/api/sns/web/v1/search/usersearch'),
      {'search_user_request':{
        'keyword':text,'page':page,'page_size':30,'search_id':'',
        'biz_type':'web_search','request_id':_visitorUuid(),
      }},headers:{...headers,'Origin':'https://'+home});
    if(epoch!=_profileVersion) throw const Failure(Problem.cancelled,'小红书账号已切换');
    final root=_map(jsonDecode(raw));
    final list=_map(root['data'])['users'];
    if(root['success']!=true || _number(root['code'])!=1000 || list is! List || list.length>200) {
      throw const Failure(Problem.unavailable,'平台未返回公开主播搜索结果，可用本场直播链接');
    }
    final result=<RoomId,Room>{};
    for(final user in list.whereType<Json>().take(200)) {
      final live=_map(user['live_info']);
      if(_number(live['status'])!=2) continue;
      final code=_str(live['room_id_str']??live['room_id']);
      final uid=_hostId([live['user_id'],user['id']]);
      if(!valid(code) || uid.isEmpty) continue;
      // The outer search hit can be a different profile. The nested
      // presenter is only a candidate until the new room confirms it.
      final name=_firstLabel([user['name'],user['nickname'],code]);
      final avatar=_webUrl(user['image']);
      final item=Room(RoomId(id,code),name:name,title:_firstLabel([live['title'],name]),
          userId:uid,avatar:avatar,cover:_webUrl(live['cover'])??avatar,
          online:Room.count(live['member_count']),
          facts:LiveRoomFacts(channel:code,totalViewers:Room.count(live['uv']),
              followers:Room.count(user['follower_count']??user['fans'])),
        started:_start(live),status:Broadcast.live);
      result[item.id]=item;
      _observe(item);
    }
    return (rooms:result.values.toList(),more:_map(root['data'])['has_more']==true);
  }

  Future<bool> _canSearchHosts() async {
    final client=http;
    if (client is! AccountContext || client is! JsonPoster) return false;
    return client.hasLogin();
  }

  // A visitor can search a bounded snapshot of the public live square.
  // Advance by raw feed cursor, even when no item matches this keyword.
  Future<_RoomChunk<String>> _squareWindow(String start,{required int version}) async {
    final rooms=<RoomId,Room>{};
    final cursors=<String>{};
    String? cursor=start;
    for (int i=0;i<5 && cursor!=null;i++) {
      if (!cursors.add(cursor)) { cursor=null;break; }
      final _RoomChunk<String> batch;
      try {
        batch=await _square('0',cursor,version);
      } on Exception catch (error) {
        if (i==0 || error is Failure &&
            const {Problem.cancelled,Problem.throttled,Problem.login}.contains(error.kind)) rethrow;
        // Retain earlier matches and resume at the failed raw page.
        return (rooms:rooms.values.toList(),next:cursor);
      }
      for (final item in batch.rooms) { rooms.putIfAbsent(item.id,()=>item); }
      cursor=batch.next;
      if (cursors.contains(cursor)) cursor=null;
    }
    return (rooms:rooms.values.toList(),next:cursor);
  }

  @override
  RoomQuery openRoomSearch(String keyword)=>_redQuery(keyword,hosts:false);

  @override
  RoomQuery openHostSearch(String keyword)=>_redQuery(keyword,hosts:true);

  String? _previousHost;
  RoomQuery? _hostReader;
  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async {
    if (_hostReader==null || _previousHost!=query || page==1) {
      _previousHost=query;
      _hostReader=openHostSearch(query);
    }
    final result=await _hostReader!(page);
    return [for (final room in result.rooms) if (!room.lookupHint)
      HostMatch(room,followers:room.facts?.followers)];
  }

  RoomQuery _redQuery(String keyword,{required bool hosts}) {
    final text=keyword.trim();
    final direct=valid(text)?stub(text):recognize(text);
    if (direct!=null) {
      return _roomCursor<int>(this,(_,_) async=>(rooms:await _exactBroadcast(direct),next:null));
    }
    if (!_searchWords(text,limit:200)) return (page) async=>_noHits;
    final version=_profileVersion;
    final needle=text.toLowerCase();
    return _roomCursor<({int hosts,String? square})>(this,(page,after) async {
      var hostPage=after?.hosts??1;
      final first=after==null?'0':after.square;
      if (hostPage>0) {
        try {
          if (await _canSearchHosts()) {
            final batch=await _hostSearch(text,hostPage);
            hostPage=batch.more?hostPage+1:0;
            if (batch.rooms.isNotEmpty) {
              return (rooms:batch.rooms,next:hostPage==0?null:(hosts:hostPage,square:first));
            }
          } else {
            hostPage=0;
          }
        } on Failure catch (error) {
          if (error.kind==Problem.cancelled || error.kind==Problem.throttled) rethrow;
          hostPage=0;
        } on Exception {
          hostPage=0;
        }
      }
      final batch=first==null?null:await _squareWindow(first,version:version);
      final matches=[for (final item in batch?.rooms??const <Room>[])
        if (hosts ? item.name.toLowerCase().contains(needle) || item.userId==needle :
            _containsQuery(item,needle,owner:true)) item];
      final next=batch?.next;
      return (rooms:matches,next:hostPage==0 && next==null?null:(hosts:hostPage,square:next));
    },limit:20);
  }

  // A list card is only a candidate. Recheck the exact room and host
  // together before giving the player an address.
  _RedSquarePages? _recentSquare;
  Future<List<Room>> _nearby(int version,bool Function(Room) accepts) {
    if (version!=_profileVersion) throw const Failure(Problem.cancelled,'小红书账号已切换');
    _syncObservers();
    if (_recentSquare==null || _recentSquare!.expired) {
      _recentSquare=_RedSquarePages((cursor)=>_square('0',cursor,version));
    }
    return _recentSquare!.find(accepts);
  }

  Room? _observedSuccessor(String expected,String original) {
    final now=DateTime.now();
    Room? match;
    for (final (at,item) in _seen.values) {
      if (item.id.value==original || _hostId([item.userId])!=expected) continue;
      final age=now.difference(at);
      if (age.isNegative || age>=const Duration(minutes:2)) continue;
      if (match!=null) return null;
      match=item;
    }
    return match;
  }

  Future<Room?> _successor(Room room,Set<String> tried,String expected,int epoch) async {
    bool available(Room item)=>!tried.contains(item.id.value) && _hostId([item.userId])==expected;
    Room? unique(List<Room> rows) {
      final matches=rows.where(available).take(2).toList();
      return matches.length==1?matches.single:null;
    }
    if (await _canSearchHosts()) {
      if (epoch!=_profileVersion) throw const Failure(Problem.cancelled,'小红书账号已切换');
      final keyword=_firstLabel([_hosts[room.id]?.$2,room.name==room.id.value?'':room.name,expected]);
      try {
        final result=await _hostSearch(keyword,1).timeout(const Duration(seconds:3));
        final found=unique(result.rooms);
        if (found!=null) return found;
      } on Failure catch (e) {
        if (e.kind==Problem.cancelled || e.kind==Problem.throttled) rethrow;
      } on Exception {
        // The public list may still have the current broadcast.
      }
    }
    return unique(await _nearby(epoch,available));
  }

  // Findings from an explicit room response or a trusted local refresh are
  // scoped to the original room. A directory card, name or imported user ID
  // cannot establish that another broadcast belongs to this favorite.
  String _confirmedHost(Room room)=>_hostId([
    if (room.redHostVerified) room.userId,_hosts[room.id]?.$1,
  ]);

  void _rememberHost(RoomId key,_RedBroadcast broadcast) {
    final uid=broadcast.presenter;
    if (uid.isEmpty) return;
    final host=broadcast.host;
    _hosts.remove(key);
    _hosts[key]=(uid,_firstLabel([host['nickName'],host['nickname']]));
    if (_hosts.length>512) _hosts.remove(_hosts.keys.first);
  }

  @override
  Future<Room> status(Room room) async {
    final epoch=_profileVersion;
    final Room result;
    try {
      result=await super.status(room);
    } on Failure catch (error) {
      // A public page can establish a live show before it has a usable
      // playlist. Never search for a different show because of that alone.
      final card=error.roomDetails;
      if (epoch!=_profileVersion || card==null || card.id!=room.id || card.status!=Broadcast.live ||
          error.kind!=Problem.unavailable && error.kind!=Problem.malformed) rethrow;
      return card;
    }
    if (epoch!=_profileVersion) throw const Failure(Problem.cancelled,'小红书账号已切换');
    // S01 ended pages omit the room and host IDs. A fresh process may
    // have a verified local follow even though the in-memory cache is empty.
    final uid=_confirmedHost(room);
    if (result.status!=Broadcast.offline || uid.isEmpty) return result;
    final owner=_hosts[room.id];
    final snapshot={...result.toJson(),'userId':uid,
      if (owner!=null && owner.$1==uid && owner.$2.isNotEmpty) 'nick':owner.$2};
    // The offline adapter copies the input. An imported successor is not
    // confirmed merely because the original room established its presenter.
    if (!room.redHostVerified || _hostId([room.userId])!=uid) snapshot.remove('broadcastId');
    return Room.read(snapshot,redHostVerified:true);
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    _syncObservers();
    final value=room.chatRoom.value;
    final epoch=_profileVersion;
    void current() {
      if (epoch!=_profileVersion) throw const Failure(Problem.cancelled,'小红书账号已切换');
    }
    try {
      return await _openBroadcast(room,value,expected:_confirmedHost(room));
    } on Failure catch (e) {
      if (e.roomDetails?.status==Broadcast.live ||
          e.kind!=Problem.offline && e.kind!=Problem.unavailable) rethrow;
      current();
      final expected=_confirmedHost(room);
      if (expected.isEmpty) rethrow;
      final tried=<String>{value};
      _seen.remove(value);
      // A legacy backup can point to a room outside the visible square.
      // Check its presenter against the original page before any new lookup.
      final restored=RedLiveLink.successor(room);
      if (!room.redHostVerified && restored.isNotEmpty && _hostId([room.userId])==expected &&
          tried.add(restored)) {
        try {
          return await _openBroadcast(room,restored,expected:expected);
        } on Failure catch (stale) {
          current();
          if (stale.roomDetails?.status==Broadcast.live ||
              !const {Problem.offline,Problem.unavailable,Problem.malformed}.contains(stale.kind)) rethrow;
          _seen.remove(restored);
        }
      }
      final recent=_observedSuccessor(expected,value);
      if (recent!=null) {
        tried.add(recent.id.value);
        try {
          return await _openBroadcast(room,recent.id.value,expected:expected,candidate:recent);
        } on Failure catch (stale) {
          current();
          if (stale.roomDetails?.status==Broadcast.live ||
              stale.kind!=Problem.offline && stale.kind!=Problem.unavailable) rethrow;
          _seen.remove(recent.id.value);
          // An obsolete suggestion must not end this refresh. Let the
          // fresh search skip it and advance past it in the public square.
        }
      }
      final next=await _successor(room,tried,expected,epoch);
      current();
      if (next==null) rethrow;
      try {
        return await _openBroadcast(room,next.id.value,expected:expected,candidate:next);
      } on Failure catch (error) {
        current();
        if (error.roomDetails?.status==Broadcast.live ||
            !const {Problem.offline,Problem.malformed,Problem.unavailable}.contains(error.kind)) rethrow;
        if (identical(_seen[next.id.value]?.$2,next)) _seen.remove(next.id.value);
        if (error.kind!=Problem.offline) rethrow;
        // A host search or the first matching square page can still point
        // at an explicitly ended show. Continue once in the same bounded
        // square, skipping every room we already checked.
        tried.add(next.id.value);
        final alternate=(await _nearby(epoch,(item)=>!tried.contains(item.id.value) &&
            _hostId([item.userId])==expected)).singleOrNull;
        current();
        if (alternate==null) rethrow;
        return _openBroadcast(room,alternate.id.value,expected:expected,candidate:alternate);
      }
    }
  }

  @override
  Future<Room> matchBroadcast(Room saved,Room current) async {
    if(saved.id.source!=id || current.id.source!=id || !valid(current.id.value)) {
      throw const Failure(Problem.malformed,'请使用小红书本场直播的分享链接');
    }
    final version=_profileVersion;
    _syncObservers();
    var host=_confirmedHost(saved);
    if(host.isEmpty) {
      try { await _openBroadcast(saved,saved.id.value,expected:''); }
      on Failure catch (e) {
        if(e.kind==Problem.cancelled || e.kind==Problem.throttled) rethrow;
      }
      host=_hosts[saved.id]?.$1 ?? '';
    }
    if (host.isEmpty) throw const Failure(Problem.unavailable,'原场次缺少主播身份，已保留原关注。请单独打开新链接');
    if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已切换，请重新核对');
    final checked=await _openBroadcast(saved,current.id.value,expected:host);
    if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已切换，请重新核对');
    if (checked.room.userId!=host || checked.lines.isEmpty) {
      throw const Failure(Problem.unavailable,'未确认同一主播或本场没有播放线路');
    }
    _fresh.remove(saved.id);
    return checked.room;
  }

  @override
  Future<StreamInfo> resolve(Room room) {
    final cached=_fresh[room.id];
    if (cached!=null && (cached.$2.room.chatRoom!=room.chatRoom ||
        !room.redHostVerified && RedLiveLink.successor(room).isNotEmpty ||
        room.userId.isNotEmpty && cached.$2.room.userId!=room.userId)) _fresh.remove(room.id);
    return super.resolve(room);
  }

  static Uri? _address(Object? raw,String? broadcast) {
    if (raw is! String || raw.length>4096) return null;
    final uri=_webUrl(raw);
    if (uri==null || uri.userInfo.isNotEmpty || uri.hasFragment || uri.hasPort ||
        !RegExp(r'^(?:[a-z0-9-]+\.)+xhscdn\.com$').hasMatch(uri.host)) return null;
    if (broadcast==null) {
      if (uri.path.length>134 || !RegExp(r'^/live/[a-zA-Z0-9_-][a-zA-Z0-9_.-]*\.(?:flv|m3u8)$').hasMatch(uri.path)) return null;
    } else if (uri.path!='/live/$broadcast.flv' && uri.path!='/live/$broadcast.m3u8') {
      return null;
    }
    return uri.replace(scheme:'https');
  }

  LiveRoomFacts? _audienceFacts(String value,Json info,Room? listed,String presenter) {
    final exact=Room.count(info['uv'])??listed?.facts?.totalViewers;
    // Search carries the follower count while the room only supplies its
    // audience. Carry it across this one verified presenter and show.
    final followers=presenter.isNotEmpty && listed?.userId==presenter &&
        listed?.facts?.channel==value?listed?.facts?.followers:null;
    final text=_str(info['displayViewerCount']??info['display_viewer_count']);
    final display=text.length<=32 &&
        RegExp(r'^(?:\d{1,13}|\d{1,3}(?:,\d{3}){1,4})(?:\.\d{1,4})?\s*[万萬亿億kKmM]?[+＋]?$').hasMatch(text)
        ?text:'';
    if (exact==null && display.isEmpty && followers==null) return null;
    return LiveRoomFacts(channel:value,totalViewers:exact,displayedViews:display,followers:followers);
  }

  Future<_RedBroadcast?> _readRoom(String value) async {
    if (!valid(value)) throw const Failure(Problem.malformed,'小红书场次无效');
    final version=_profileVersion;
    final page=await http.read(Uri.https(home,'/livestream/'+value),headers:headers,maxBytes:8388608);
    if (version!=_profileVersion) throw const Failure(Problem.cancelled,'小红书账号已切换');
    return _RedBroadcast.read(page,value);
  }

  static bool _restricted(Json info) {
    final limits=info['joinLimitTypes'];
    Object? values=limits;
    if (limits is String && limits.length<=4096) {
      try { values=jsonDecode(limits); } on FormatException { values=null; }
    }
    return _str(info['monetizeType'])!='0' || values is! List || values.any((v)=>_str(v)!='0');
  }

  // A search is for this broadcast only. Do not query the next show, parse
  // media variants or require a playable address for a room card.
  Future<List<Room>> _exactBroadcast(Room direct) async {
    final value=direct.id.value;
    final _RedBroadcast? broadcast;
    try {
      broadcast=await _readRoom(value);
    } on Failure catch (error) {
      if (error.httpStatus==404) return const [];
      rethrow;
    }
    if (broadcast==null) return const [];
    _syncObservers();
    _rememberHost(direct.id,broadcast);
    final result=_broadcastCard(direct,value,broadcast,expected:'');
    if (broadcast.ended) {
      _syncObservers();
      _seen.remove(value);
    } else {
      _observe(result);
    }
    return [result];
  }

  Room _broadcastCard(Room room,String value,_RedBroadcast broadcast,{required String expected,Room? candidate}) {
    final info=broadcast.info,user=broadcast.host,proof=broadcast.presenter;
    final switched=value!=room.id.value;
    final on=!broadcast.ended;
    final listed=candidate?.id.value==value?candidate:room.chatRoom.value==value?room:null;
    final nickname=_firstLabel([user['nickName'],user['nickname'],listed?.name,room.name]);
    return Room(room.id,name:nickname,
      areaId:listed?.areaId??'',group:listed?.group??'',
      title:_firstLabel([info['roomTitle'],listed?.title,nickname]),
      avatar:_webUrl(user['avatar'])??listed?.avatar??room.avatar,cover:_webUrl(info['roomCover'])??listed?.cover,
      online:on?Room.count(info['memberCount'])??Room.count(info['member_count'])??
          Room.count(info['displayMemberCount'])??listed?.online:null,
      facts:_audienceFacts(value,info,listed,proof),
      userId:proof.isEmpty?expected:proof,broadcastId:switched?value:'',
      redHostVerified:proof.isNotEmpty,
      started:on?_start(info)??listed?.started:null,
      listingNotice:on && _restricted(info)?ListingNotice.restricted:null,
      status:on?Broadcast.live:Broadcast.offline);
  }

  Future<StreamInfo> _openBroadcast(Room room,String value,{required String expected,Room? candidate}) async {
    final broadcast=await _readRoom(value);
    if (broadcast==null) throw const Failure(Problem.unavailable,'该分享链接已过期或房间号发生变化');
    final info=broadcast.info,proof=broadcast.presenter;
    // A previous confirmed successor may itself have ended without any
    // identity fields. Still allow the saved presenter to be looked up.
    if (broadcast.ended && proof.isEmpty) throw const Failure(Problem.offline,'本场直播已结束');
    final switched=value!=room.id.value;
    if (expected.isNotEmpty && proof.isNotEmpty && proof!=expected ||
        switched && (expected.isEmpty || proof!=expected)) {
      throw const Failure(Problem.malformed,'新场次未确认是同一主播，已保留原关注');
    }
    _rememberHost(room.id,broadcast);
    final target=_broadcastCard(room,value,broadcast,expected:expected,candidate:candidate);
    if (broadcast.ended) throw Failure(Problem.offline,'本场直播已结束',roomDetails:target);
    if (target.listingNotice!=null) {
      throw Failure(Problem.login,'请在小红书平台确认该场直播的观看权限',roomDetails:target);
    }
    final raw=info['pullConfig'];
    if (raw is String && raw.length>262144) {
      throw Failure(Problem.malformed,'直播线路数据异常',roomDetails:target);
    }
    final options=_map(raw is String ? _looseJson(raw) : raw);
    final seen=<(String,String,Uri)>{};
    final tiers=<String,List<List<Line>>>{};
    var advertised=false;
    // A provider may split a tier into several rows with the same origin.
    // Number alternatives per tier, codec and transport across all rows.
    final routesPerTier=<(String,String,String,String),int>{};
    for (final kind in const ['h264','h265','streams']) {
      final fixed=kind!='streams';
      final rows=fixed?options[kind]:options['streams']??options['streams_list'];
      if (rows==null) continue;
      if (rows is! List || rows.length>(fixed?32:64)) {
        throw Failure(Problem.malformed,'直播线路数据异常',roomDetails:target);
      }
      if (rows.isNotEmpty) advertised=true;
      for (final r in rows.whereType<Json>()) {
        final codec = fixed ? kind : switch (_str(r['codec']??r['codec_v2']??r['codecV2']).toLowerCase()) {
          'avc' || '264' || 'ef4' || 'h264' => 'h264',
          'hevc' || '265' || 'ef5' || 'h265' => 'h265',
          _ => '',
        };
        if (codec.isEmpty) continue;
        final code=r['quality_type']??r['qualityType'];
        final title=r['quality_type_name']??r['qualityTypeName'];
        if (code is! String || code.length>64 || title is! String || title.length>128) continue;
        final quality=code.trim(),label=title.trim();
        if (quality.isEmpty || label.isEmpty || RegExp(r'[\x00-\x1f\x7f]').hasMatch(quality+label)) continue;
        final primary=_address(r['master_url']??r['masterUrl'],fixed ? value : null);
        if (primary==null) continue;
        final backups=r['backup_urls']??r['backupUrls']??r['backup_url']??r['backupUrl'];
        final extra=backups is List && backups.length<=32?backups:[if (backups is String) backups];
        final routes=<Uri>[primary,
          for(final raw in extra)
            if (_address(raw,fixed ? value : null) case final uri?) uri,
        ];
        // A URL may occur at two qualities or codecs. Only an exact
        // (quality, codec, address) repeat is the same advertised variant.
        final choices=tiers.putIfAbsent(quality,()=>List.generate(4,(_)=><Line>[]));
        final width=_number(r['width']),height=_number(r['height']);
        final sized=width>0 && height>0 && width<=16384 && height<=16384;
        for (final link in routes) {
          if (!seen.add((quality,codec,link))) continue;
          final format=link.path.endsWith('.m3u8')?'hls':'flv';
          final position=(codec=='h264'?0:2)+(format=='flv'?0:1);
          final ordinal=routesPerTier.update((quality,codec,link.host,format),(n)=>n+1,ifAbsent:()=>1);
          // Avoid persisting rotating query parameters as a user's line choice.
          choices[position].add(Line(link,headers:headers,codec:codec,formatId:format,label:format,
            quality:label,qualityId:quality,qualityAliases:['h264:'+quality,'h265:'+quality],
            declaredSize:sized?(width:width,height:height):null,
            routeId:link.host+'#'+ordinal.toString()));
        }
      }
    }
    // Keep the first advertised tier order. Within each tier keep AVC
    // then HEVC, FLV before HLS, and the original order of equivalent CDNs.
    final lines=[for (final tier in tiers.values) for (final group in tier) ...group];
    if (lines.isEmpty) {
      if (advertised) throw Failure(Problem.malformed,'直播线路数据异常',roomDetails:target);
      throw Failure(Problem.unavailable,'暂无可播放线路',roomDetails:target);
    }
    final result=StreamInfo(target,lines);
    _observe(Room(RoomId(id,value),name:target.name,title:target.title,userId:target.userId,
        avatar:target.avatar,cover:target.cover,online:target.online,facts:target.facts,
      areaId:target.areaId,group:target.group,started:target.started,status:target.status));
    return result;
  }
}

class Inke extends _DirectorySite with _PagedDirectory,_PagedSearch implements AreaSource {
  @override Set<Capability> get capabilities=>{...super.capabilities,Capability.categories};
  Inke(Transport web):super(web,'inke','映客','www.inke.cn');
  @override bool valid(String v)=>RegExp(r'^[1-9]\d{0,17}$').hasMatch(v);
  @override
  String? pathId(Uri uri) {
    if (uri.userInfo.isNotEmpty) return null;
    final room=const {'www.inke.cn','inke.cn','www.inke.com','inke.com','m.inke.cn'}.contains(uri.host)
        && uri.path=='/liveroom/index.html';
    final share=RegExp(r'^mlive[0-9]*\.inke\.cn$').hasMatch(uri.host) && uri.path.startsWith('/app/');
    if (!room && !share) return null;
    final ids=uri.queryParametersAll;
    if (ids.containsKey('uid') && ids.containsKey('userid')) return null;
    return (ids['uid']??ids['userid'])?.singleOrNull?.trim();
  }
  @override Map<String,String> get headers=>{...super.headers,'Origin':'https://'+home};
  Future<List<Json>> _shelves(String key) async {
    final reply=await data('webapi.busi.inke.cn','/web/'+key);
    final rows=_map(reply['data'])['list'];
    if (_str(reply['error_code'])!='0' || rows is! List || rows.length>1000) {
      throw const Failure(Problem.malformed,'映客分区数据异常');
    }
    return rows.whereType<Json>().toList();
  }

  static const _top='Live_top_pc';

  @override
  Future<Map<String,String>> categories() async {
    final result={_top:'官网推荐'};
    for (final group in (await _shelves('Live_channel_pc')).take(100)) {
      final code=_str(group['tab_key']),name=_str(group['channel_name']);
      if (group['list'] is List && DirectoryArea(id,code).valid && name.isNotEmpty && name.length<=150) {
        result.putIfAbsent(code,()=>name);
      }
    }
    return result;
  }

  @override
  Future<List<Room>> area(String area,int page) async {
    if (page!=1) return [];
    if (!DirectoryArea(id,area).valid) throw const Failure(Problem.malformed,'映客分类无效');
    var name='官网推荐';
    final rows=await _shelves(area==_top?_top:'Live_channel_pc');
    List<Json> slots=rows;
    if (area!=_top) {
      final found=rows.where((group)=>_str(group['tab_key'])==area).firstOrNull;
      if (found==null) throw const Failure(Problem.unavailable,'映客分类已变更，请刷新');
      name=_str(found['channel_name']);
      slots=_rows(found['list']);
    }
    return _showcase(slots,area,name);
  }

  List<Room> _showcase(List<Json> slots,String area,String name) {
    final rooms=<RoomId,Room>{};
    for (final item in slots.take(1000)) {
      final code=_str(item['uid']),anchor=_str(item['nick']),session=_occurrenceNumber(item['live_id']);
      if (!valid(code) || anchor.isEmpty || !valid(session)) continue;
      final address=RoomId(id,code);
      final cover=_webUrl(item['portrait']);
      rooms[address]=Room(address,name:anchor,title:anchor,userId:code,broadcastId:session,link:_page(code,session),
        areaId:area,group:name,cover:cover,avatar:cover,status:Broadcast.live);
    }
    return rooms.values.toList();
  }

  @override
  RoomQuery openRoomSearch(String keyword) {
    final direct=recognize(keyword)??(valid(keyword)?stub(keyword):null);
    if (direct!=null) return _searchWindow(() async=>[await status(direct)]);
    if (!_searchWords(keyword)) return (_) async=>_noHits;
    return _searchWindow(() async {
      final words=keyword.toLowerCase();
      final rooms=<RoomId,Room>{};
      void merge(Iterable<Room> list) {
        for (final room in list) {
          if (room.name.toLowerCase().contains(words)) rooms.putIfAbsent(room.id,()=>room);
        }
      }
      merge(await area(_top,1));
      for (final section in (await _shelves('Live_channel_pc')).take(100)) {
        final key=_str(section['tab_key']);
        if (!DirectoryArea(id,key).valid || section['list'] is! List) continue;
        merge(_showcase(_rows(section['list']),key,_str(section['channel_name'])));
      }
      try {
        for (final fresh in await _hot.read()) {
          final known=rooms[fresh.id];
          if (known==null) {
            if (fresh.name.toLowerCase().contains(words)) rooms[fresh.id]=fresh;
          } else if (known.broadcastId.isEmpty || fresh.broadcastId==known.broadcastId) {
            rooms[fresh.id]=fresh.inArea(known.areaId,known.group);
          }
        }
      } on Exception {
        // Popularity is optional. Keep the verified showcase matches.
      }
      return rooms.values.toList();
    });
  }

  @override
  RoomQuery openDirectory({String? area}) {
    if (area==null) return _searchWindow(()=>_hot.read(fresh:true));
    return _searchWindow(()=>this.area(area,1));
  }

  @override
  Future<List<Room>> directory(int page)=>_directoryRooms(null,page);

  late final _hot=_PublicSnapshot(this,_hotList);

  String _title(Object? raw,String fallback) {
    final text=_str(raw);
    return text.isEmpty || text=='正在直播中'?fallback:text;
  }

  Uri _page(String uid,String show)=>Uri.https(home,'/liveroom/index.html',
      {'uid':uid,if(show.isNotEmpty) 'id':show});

  Room _broadcast(Room base,Json live) {
    final seconds=_number(live['start_time']);
    return Room(base.id,name:base.name,title:_title(live['name'],base.title),
        link:_page(base.id.value,base.liveOccurrence),userId:base.id.value,
        broadcastId:base.liveOccurrence,areaId:base.areaId,group:base.group,
        online:Room.count(_map(live['numbers'])['real']),popularity:Room.count(live['online_users']),
        avatar:base.avatar,cover:_webUrl(live['cover'])??base.cover??base.avatar,
        started:seconds>=946684800 && seconds<=4102444800?_time(seconds):null,
        status:Broadcast.live);
  }

  Future<List<Room>> _hotList() async {
    final response=await data('service.inke.cn','/api/live/simpleall');
    final rows=response['lives'];
    if (_str(response['dm_error'])!='0' || rows is! List || rows.length>10000) {
      throw const Failure(Problem.unavailable,'映客暂未提供直播目录');
    }
    final output=<String,Room>{};
    for (final live in _rows(rows)) {
      final user=_map(live['creator']);
      final uid=_str(user['id']),show=_str(live['id']);
      if (!valid(uid) || !valid(show) || _str(live['status'])!='1' || output.containsKey(uid)) continue;
      final name=_firstLabel([user['nick'],uid]);
      output[uid]=_broadcast(Room(RoomId(id,uid),name:name,title:name,userId:uid,
          broadcastId:show,avatar:_webUrl(user['portrait']),status:Broadcast.live),live);
    }
    return output.values.toList();
  }

  Future<Room> _shared(Room room) async {
    final uid=room.id.value;
    if (room.id.source!=id || !valid(uid) || room.userId.isNotEmpty && room.userId!=uid) {
      throw const Failure(Problem.malformed,'映客用户身份未匹配');
    }
    final profile=await data('webapi.busi.inke.cn','/web/live_share_pc',{'uid':uid});
    if (_number(profile['error_code'])==1099999920) {
      return Room(room.id,name:room.name,title:room.title,userId:uid,avatar:room.avatar,cover:room.cover,
          link:room.id.publicPage,status:Broadcast.offline,areaId:room.areaId,group:room.group);
    }
    final info=_map(profile['data']),owner=_map(info['media_info']);
    final name=_str(owner['nick']),show=_str(info['liveid']);
    if (_str(profile['error_code'])!='0' || _hostState(info['status'])!=Broadcast.live ||
        _str(info['live_uid'])!=uid || _str(owner['inke_id'])!=uid || name.isEmpty || !valid(show)) {
      throw const Failure(Problem.unavailable,'映客用户身份未匹配');
    }
    return Room(room.id,name:name,title:_title(info['live_name'],name),link:_page(uid,show),
        userId:uid,broadcastId:show,areaId:room.areaId,group:room.group,
        avatar:_webUrl(owner['portrait'])??room.avatar,cover:_webUrl(info['portrait'])??room.cover,
        status:Broadcast.live);
  }

  Future<Json?> _publication(Room room) async {
    final response=await data('service.inke.cn','/api/live/now_publish',{'id':room.id.value});
    if (_str(response['dm_error'])!='0') {
      throw const Failure(Problem.unavailable,'映客暂未返回当前场次');
    }
    if (response['live']==null) return null;
    final live=_map(response['live']);
    if (_str(live['creator'])!=room.userId) {
      throw const Failure(Problem.malformed,'映客用户身份未匹配');
    }
    if (_str(live['status'])!='1') return null;
    if (_str(live['id'])!=room.liveOccurrence) {
      throw const Failure(Problem.cancelled,'直播场次已变化，请刷新房间');
    }
    return live;
  }

  @override
  Future<Room> status(Room room) async {
    final entry=await _shared(room);
    if (entry.status!=Broadcast.live) return entry;
    try {
      final live=await _publication(entry).timeout(const Duration(seconds:4));
      return live==null?entry:_broadcast(entry,live);
    } on Failure catch (e) {
      if (e.kind==Problem.cancelled) rethrow;
    } on TimeoutException {
      // The web room is authoritative for a follow's live status.
    } on FormatException {
      // The optional counter service does not invalidate the room.
    }
    return entry;
  }

  Uri? _pull(Object? raw,String show,{bool original=false}) {
    final uri=_webUrl(raw);
    final host=original?'live-pull-zego.ikstatic.cn':'live-pull-ws.ikstatic.cn';
    final path=original?'/inkemain/'+show+'_0_en.flv':'/live/'+show+'_t.flv';
    if (uri==null || uri.host!=host || uri.path!=path || uri.hasFragment ||
        uri.userInfo.isNotEmpty || uri.hasPort || uri.toString().length>16384) return null;
    return uri.replace(scheme:'https');
  }

  // The mobile detail may have no H.264 line. Showcase entries are an
  // alternative only for the same UID and exact live ID.
  Future<List<Uri>> _alternates(Room room) async {
    for (final shelf in const [_top,'Live_hot_pc','Live_channel_pc']) {
      try {
        final response=await data('webapi.busi.inke.cn','/web/'+shelf)
            .timeout(const Duration(seconds:3));
        if (_str(response['error_code'])!='0') continue;
        final rows=_map(response['data'])['list'];
        final Iterable<Object?> groups=switch(shelf) {
          'Live_hot_pc'=>_map(rows).values,
          'Live_channel_pc'=>_rows(rows).map((group)=>group['list']),
          _=>[rows],
        };
        final found=<Uri>{};
        for (final group in groups.take(100)) {
          if (group is! List || group.length>1000) continue;
          for (final row in group.whereType<Json>()) {
            if (_str(row['uid'])!=room.userId || _str(row['live_id'])!=room.liveOccurrence) continue;
            final url=_pull(row['stream_addr'],room.liveOccurrence);
            if (url!=null) found.add(url);
          }
        }
        if (found.isNotEmpty) return found.toList();
      } on Failure catch (e) {
        if (!_optionalFailure(e)) rethrow;
      } on TimeoutException {
        continue;
      } on FormatException {
        continue;
      }
    }
    return const [];
  }

  bool _optionalFailure(Failure failure)=>
      const {Problem.transport,Problem.unavailable}.contains(failure.kind) &&
      !const {401,403,429,451}.contains(failure.httpStatus);

  @override
  Future<StreamInfo> detail(Room room) async {
    final entry=await _shared(room);
    if (entry.status!=Broadcast.live) throw const Failure(Problem.offline,'主播未开播');
    final show=entry.liveOccurrence;
    final issued=DateTime.now().toUtc();
    Json? live;
    Failure? error;
    try {
      live=await _publication(entry).timeout(const Duration(seconds:5));
      if (live==null) throw const Failure(Problem.offline,'本场直播已结束');
    } on Failure catch (e) {
      if (!_optionalFailure(e)) rethrow;
      error=e;
    } on TimeoutException {
      error=const Failure(Problem.transport,'读取映客直播信息超时');
    }
    final basic=_pull(live?['stream_addr'],show);
    final original=_pull(live?['stream_multi_addr'],show,original:true);
    final standard=basic==null?await _alternates(entry):[basic];
    final lines=<Line>[];
    for (final url in standard) {
      lines.add(Line(url,quality:'FLV',qualityId:'flv',qualityAliases:const ['高清'],
          codec:'avc',routeId:'ws',formatId:'flv',label:'flv',headers:headers,
          validity:_MediaDeadlines.of('inke',url,format:'flv',issued:issued)));
    }
    if (original!=null) {
      final codec=original.queryParametersAll['codecInfo']?.singleOrNull=='8192'?'hevc':'';
      lines.add(Line(original,quality:'原画',qualityId:'origin',qualityAliases:const ['原画'],
          codec:codec,routeId:'zego',formatId:'flv',label:'flv',headers:headers,
          validity:_MediaDeadlines.of('inke',original,format:'flv',issued:issued)));
    }
    if (lines.isEmpty && error!=null) throw error;
    return StreamInfo(live==null?entry:_broadcast(entry,live),lines);
  }
}

final class _KilaMissing implements Exception {
  const _KilaMissing();
}

// A short-lived reader is removed after the profile and room reply.
// A chat subscriber keeps only the identity until the socket is retired.
final class _KilaOpening {
  _KilaOpening(this.ensureSubscribed,{this.retire});
  final void Function()? retire;
  bool listening=false,obsolete=false;
  final void Function()? ensureSubscribed;
  late final String owner;
  late final int order,profile;
  int newest=0;
  String? newerShow;
  DateTime? newerStart;

  void ensureActive()=>ensureSubscribed?.call();

  bool _different(String show,DateTime? start)=>newerShow!=null &&
      (newerShow!=show || newerStart!=null && start!=null && !newerStart!.isAtSameMomentAs(start));

  void observe(int revision,String show,DateTime? start,{required bool restricted}) {
    if (obsolete || revision<=order || revision<newest) return;
    newest=revision;
    // Once a different show, a stop or a restriction has been confirmed,
    // another reuse of the old number cannot revive this reader.
    if (restricted || _different(show,start)) {
      obsolete=true;
      retire?.call();
      return;
    }
    newerShow=show;
    newerStart??=start;
  }

  void check(Room host) {
    ensureActive();
    if (obsolete || _different(host.broadcastId,host.started)) {
      throw Failure(retire==null?Problem.cancelled:Problem.offline,'直播场次已变化，请刷新房间');
    }
  }

  void listenTo(Room host) {
    check(host);
    newerShow=host.liveOccurrence;
    newerStart??=host.started;
    listening=true;
  }
}

class Kilakila extends _DirectorySite with _FixedSections,_PresenterSearch
    implements PagedRoomDirectory,ScopedPresenterLookup,PresenterRecovery {
  @override Set<Capability> get capabilities=>{...super.capabilities,Capability.chat};
  Kilakila(Transport web):super(web,'kilakila','克拉克拉','live.kilakila.cn');
  static const profile='live.hongrenshuo.com.cn';
  static final _numberId=RegExp(r'^[1-9]\d{0,31}$');
  // The web catalogue carries 19-digit show IDs as strings. Numeric
  // versions outside the exact integer range may already be rounded.
  static String _identity(Object? raw) => switch (raw) {
    String value when _numberId.hasMatch(value)=>value,
    int value when value>0 && value<=9007199254740991=>value.toString(),
    _=>'',
  };
  static String _label(Object? raw)=>raw is String?raw.trim():'';
  static int? _count(Object? raw) {
    final value=int.tryParse(_str(raw));
    return value!=null && value>=0?value:null;
  }
  @override
  bool valid(String value)=>_numberId.hasMatch(value) ||
      value.startsWith('show-') && _numberId.hasMatch(value.substring(5));

  @override
  String? pathId(Uri uri)=>KilaLink.parse(uri)?.code;

  static const _responseLimit=1024*1024;
  static bool _oversize(String body)=>body.length>_responseLimit ||
      body.length>_responseLimit~/3 && utf8.encode(body).length>_responseLimit;

  Future<String> _document(Uri url) async {
    final body=await http.read(url,headers:headers,maxBytes:_responseLimit);
    if (_oversize(body)) throw const Failure(Problem.malformed,'访客页面数据量过大');
    if (body.trim().isEmpty) throw const Failure(Problem.unavailable,'平台未返回访客数据');
    return body;
  }

  @override
  Future<Json> data(String host,String path,[Map<String,String> query=const {}]) async {
    final body=await _document(Uri.https(host,path,query.isEmpty?null:query));
    final Object? value;
    try {
      value=jsonDecode(body);
    } on FormatException {
      throw const Failure(Problem.malformed,'未识别平台响应');
    }
    if (value is! Json) throw const Failure(Problem.malformed,'未识别平台响应');
    return value;
  }

  /// Read only explicit page metadata published by the host. Never infer
  /// room identity from a recommendation, script or unrelated hyperlink.
  static Uri? canonicalPage(Uri source,String html)=>declaredPage(source,html)?.page;

  static ({Uri page,String? owner})? declaredPage(Uri source,String html) {
    if (KilaLink.parse(source)?.hosted!=true || _oversize(html)) return null;
    final declared=_KilaDeclarations(source);
    if (!declared.inspect(htmlParser.parse(html))) return null;
    return declared.result();
  }

  // Keep the byline with this one expansion. A global map keyed by the
  // destination could mix two simultaneous shares of the same show.
  Future<Uri?> expandShare(Uri source,{void Function()? check}) async {
    final client=http;
    if (KilaLink.parse(source)?.hosted!=true || client is! PublicRoomRedirects) return null;
    final scope=_profileVersion;
    void checkShare() {
      check?.call();
      if (scope!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    }
    checkShare();
    ({Uri page,String? owner})? published;
    final Uri? target;
    try {
      target=await (client as PublicRoomRedirects).expandedRoomLink(source,
          canonicalPage:(page,html) {
            final value=declaredPage(page,html);
            published=value;
            return value?.page;
          });
    } finally {
      checkShare();
    }
    if (target==null) return null;
    final declared=published;
    if (declared!=null && declared.page!=target) {
      throw const Failure(Problem.malformed,'克拉克拉返回了其他场次');
    }
    final code=KilaLink.parse(target)?.code;
    if (code==null) return null;
    try {
      final owner=await _ownerOf(stub(code),declaredOwner:declared?.owner);
      return RoomId(id,owner).publicPage;
    } on _KilaMissing {
      return null;
    } on Failure catch (failure) {
      if (failure.httpStatus==404) return null;
      rethrow;
    } finally {
      checkShare();
    }
  }

  @override
  Future<Room> resolveSharedRoom(Room candidate,{String? declaredOwner,bool Function()? current}) async {
    final scope=_profileVersion;
    if (current?.call()==false) throw const Failure(Problem.cancelled,'已取消');
    try {
      final owner=await _ownerOf(candidate,declaredOwner:declaredOwner);
      return candidate.id.value==owner?candidate:stub(owner);
    } on _KilaMissing {
      throw const Failure(Problem.unavailable,'未找到克拉克拉主播或场次');
    } finally {
      if (scope!=_profileVersion || current?.call()==false) {
        throw const Failure(Problem.cancelled,'已取消');
      }
    }
  }

  @override
  RoomQuery openRoomSearch(String keyword,{bool Function()? current})=>_presenterPages(this,current,
      (page,check)=>_lookup(keyword.trim(),page,check:check),limit:10000);

  @override
  Future<List<Room>> search(String text,int page) async {
    if (page<1 || page>10000) return const [];
    final scope=_profileVersion;
    void check() {
      if (scope!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    }
    final result=await _lookup(text.trim(),page,check:check);
    check();
    return result.rooms;
  }

  Future<RoomSearchPage> _lookup(String text,int page,{void Function()? check}) async {
    String? code=recognize(text)?.id.value??(_numberId.hasMatch(text)?text:null);
    // Presenter searches can reach the provider without passing through
    // Catalog.locate. Resolve a hosted share once, on page one only.
    if (code==null) {
      final source=shareLinks(text).where((uri)=>KilaLink.parse(uri)?.hosted==true).firstOrNull;
      if (source==null) return _searchPage(text,page);
      if (page!=1) return _noHits;
      final target=await expandShare(source,check:check);
      check?.call();
      if (target==null) return _noHits;
      code=KilaLink.parse(target)?.code;
      if (code==null) return _noHits;
    }
    if (page!=1) return _noHits;
    try {
      // A numeric broadcast is still not a presenter. Resolve its complete
      // room first, then ask that presenter for the current programme.
      final owner=await _anchorOf(code);
      check?.call();
      return (rooms:[await _profileOf(owner,forSearch:true,check:check)],more:false);
    } on _KilaMissing {
      return _noHits;
    } on Failure catch (failure) {
      if (failure.httpStatus==404) return _noHits;
      rethrow;
    }
  }

  Future<RoomSearchPage> _searchPage(String text,int page) async {
    if (text.isEmpty || RegExp(r'[\x00-\x1f\x7f]').hasMatch(text) ||
        RegExp(r'^\d+$').hasMatch(text)) return _noHits;
    // Rejected bare links must not become nickname queries. Use the same
    // address syntax as shareLinks so names such as Re:Zero still work.
    if (SharedText.searchAddress(text) || _shareAddress.hasMatch(text)) return _noHits;
    final word=_searchCut(text,100);
    if (word=='.' || word=='..' || word.isEmpty) return _noHits;
    final url=Uri(scheme:'https',host:home,
        pathSegments:['aboutus','serach','kw',word,if(page>1)...['p',page.toString()]]);
    final doc=htmlParser.parse(await _document(url));
    final list=doc.querySelector('.userList');
    if (list==null || list.children.length>100) {
      throw const Failure(Problem.malformed,'克拉克拉搜索页面格式异常');
    }
    final hits=<RoomId,Room>{};
    var anchors=0;
    for (final row in list.children.where((e)=>e.localName=='a')) {
      anchors++;
      final author=RegExp(r'^/zhubo/([1-9]\d{0,31})$').firstMatch(row.attributes['href']??'')?[1];
      final nickname=row.querySelector('.anchor-name')?.text.trim()??'';
      if (author==null || !valid(author) || nickname.isEmpty) continue;
      final key=RoomId(id,author);
      hits.putIfAbsent(key,()=>Room(key,name:nickname,title:nickname,userId:author,link:key.publicPage,
        avatar:_webUrl(row.querySelector('.anchorHeaderImg img')?.attributes['src'])));
    }
    if (anchors>0 && hits.isEmpty) throw const Failure(Problem.malformed,'未识别克拉克拉主播资料');
    final pageLinks=doc.querySelectorAll('a[href]');
    final next=pageLinks.any((a) {
      final url=Uri.tryParse(a.attributes['href']??'');
      if (url==null || url.hasAuthority && url.host!=home || url.userInfo.isNotEmpty) return false;
      final List<String> path;
      try {
        path=url.pathSegments;
      } on FormatException {
        return false;
      } on ArgumentError {
        return false;
      }
      return path.length==6 && path[0]=='aboutus' && path[1]=='serach' && path[2]=='kw' &&
          path[3]==word && path[4]=='p' && path[5]==(page+1).toString();
    });
    return (rooms:hits.values.toList(),more:anchors>0 && next);
  }

  static const _pageSize=10;
  static const _maximum=100;
  @override
  RoomQuery openDirectory({String? area}) {
    final tab=DirectoryArea(id,area??'0');
    if (!tab.valid || !_labels.containsKey(tab.code)) throw const Failure(Problem.malformed,'克拉克拉分区无效');
    final listed=<RoomId>{};
    var empty=0;
    return _roomCursor<int>(this,(page,_) async {
      final result=await _timeline(tab.code,page);
      final fresh=[for (final room in result.rooms) if (listed.add(room.id)) room];
      empty=fresh.isEmpty?empty+1:0;
      return (rooms:fresh,next:result.more && empty<3?page+1:null);
    },limit:_maximum);
  }

  // Explicit page reads are independent of scrolling. Re-read the page's
  // current programmes, filtering only anchors seen *before* that page.
  final _beforePage=<(String,int),({Set<RoomId> listed,int idle})>{};
  final _pageReads=<(String,int),Future<List<Room>>>{};
  int? _timelineProfile;
  @override
  Future<List<Room>> directory(int page)=>area('0',page);
  @override
  Future<List<Room>> area(String area,int page) async {
    if (page<1 || page>_maximum) return const [];
    final tab=DirectoryArea(id,area);
    if (!tab.valid || !_labels.containsKey(tab.code)) throw const Failure(Problem.malformed,'克拉克拉分区无效');
    final version=_profileVersion;
    if (_timelineProfile!=version) {
      _timelineProfile=version;
      _pageReads.clear();
      _beforePage.clear();
    }
    final key=(tab.code,page);
    final pending=_pageReads[key];
    if (pending!=null) return pending;
    if (page==1) {
      _pageReads.removeWhere((k,_)=>k.$1==tab.code);
    }
    // Direct page calls can overlap. Their HTTP reads are independent,
    // but the next page needs the preceding page's committed presenter set.
    final earlier=page==1?null:_pageReads[(tab.code,page-1)]??_pageReads[(tab.code,1)];
    late final Future<List<Room>> read;
    read=_timeline(tab.code,page).then((batch) async {
      if (earlier!=null) {
        try {await earlier;} catch (_) {
          // A failed refresh leaves the last successful chain usable. A
          // direct jump without that chain still de-duplicates within itself.
        }
      }
      if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
      if (!identical(_pageReads[key],read)) return const <Room>[];
      final prior=_beforePage[key];
      final listed=<RoomId>{...?prior?.listed};
      final rooms=[for (final room in batch.rooms) if (listed.add(room.id)) room];
      final idle=rooms.isEmpty?(prior?.idle??0)+1:0;
      final next=(tab.code,page+1);
      final old=_beforePage.remove(next);
      final more=batch.more && idle<3;
      if (page==1 || !more || old==null || old.idle!=idle ||
          old.listed.length!=listed.length || !old.listed.containsAll(listed)) {
        // Discard downstream snapshots only after a successful read. An
        // unchanged retry of page N preserves the history of later pages.
        _beforePage.removeWhere((k,_)=>k.$1==tab.code && k.$2>page);
      }
      if (more) _beforePage[next]=(listed:listed,idle:idle);
      while (_beforePage.length>64) { _beforePage.remove(_beforePage.keys.first); }
      return List<Room>.unmodifiable(rooms);
    }).whenComplete(() {
      if (identical(_pageReads[key],read)) _pageReads.remove(key);
    });
    _pageReads[key]=read;
    return read;
  }
  @override
  Future<List<Room>> _sectionPage(String code,int page) async=>(await _timeline(code,page)).rooms;

  Future<RoomSearchPage> _timeline(String code,int page) async {
    if (page<1 || page>_maximum || !_labels.containsKey(code)) return _noHits;
    final body=await data(home,'/pcLive/timeline',{
      'tag':'0','type':code,'genderType':'0','pageNo':page.toString(),'pageSize':_pageSize.toString(),
    });
    final envelope=_map(_map(body['data'])['body']);
    final header=_map(envelope['h']),batch=_map(envelope['b']);
    final rows=batch['data'],last=batch['isLastPage'];
    if (_number(body['code'])!=200 || _number(header['code'])!=200 || header['success']!=true ||
        _number(batch['pageNo'])!=page || _number(batch['pageSize'])!=_pageSize ||
        rows is! List || rows.length>1000 || last!=null && last is! bool) {
      throw const Failure(Problem.malformed,'克拉克拉目录暂不可用');
    }
    final shows=<String>{},rooms=<RoomId,Room>{};
    var malformed=false;
    for (final entry in rows) {
      if (entry is! Json) {
        malformed=true;
        continue;
      }
      final kind=_count(entry['dataType']);
      if (kind==null) {
        malformed=true;
        continue;
      }
      if (kind!=8 && !(code=='107' && kind==2)) continue;
      final row=_map(entry['roomResq']);
      final room=_card(row,_map(entry['userResp']),area:code);
      if (room==null) {
        malformed=true;
        continue;
      }
      if (shows.add(_identity(row['roomIdStr']))) rooms.putIfAbsent(room.id,()=>room);
    }
    if (rooms.isEmpty && malformed) throw const Failure(Problem.malformed,'克拉克拉目录暂不可用');
    return (rooms:rooms.values.toList(),more:last!=true && rows.isNotEmpty && page<_maximum);
  }

  Room? _card(Json r,Json owner,{String area='',Room? presenter,bool forEntry=false}) {
    final uid=_identity(r['uid']),show=_identity(r['roomIdStr']);
    final nickname=_label(owner['nickname']),title=_label(r['title']);
    final state=_count(r['status']),price=_count(r['goldPrice']);
    if (!_numberId.hasMatch(uid) || !_numberId.hasMatch(show) || _identity(owner['id'])!=uid ||
        nickname.isEmpty || title.isEmpty || state==null || price==null) return null;
    final live=state==4,stamp=_number(r['actualTime']);
    final key=RoomId(id,uid);
    if (presenter!=null && presenter.id!=key) return null;
    // The profile's live card normally supplies current listeners and actualTime.
    // Room info often supplies a generic backdrop and a cumulative count.
    final card=presenter!=null && presenter.broadcastId==show?presenter:null;
    final retain=live || forEntry;
    final section=area.isNotEmpty?area:(live?card?.areaId??'':'');
    final start=stamp>=1000000000000 && stamp<10000000000000?_time(stamp):null;
    if (live && start!=null && card?.started!=null && !start.isAtSameMomentAs(card!.started!)) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    return Room(key,name:nickname,userId:uid,link:key.publicPage,title:title,
        avatar:_webUrl(owner['headPortraitUrl'])??presenter?.avatar,
        cover:card?.cover??_webUrl(r['backPic'])??_webUrl(r['defaultBackgroundPicUrl']),
        online:retain?card?.online??_count(r['onlineNumber']):null,areaId:section,group:_labels[section]??'',
        facts:LiveRoomFacts(channel:uid,anchorId:uid,
            totalViewers:retain?_count(r['watchNumber'])??card?.facts?.totalViewers:null,
            followers:presenter?.facts?.followers,introduction:presenter?.facts?.introduction??''),
        broadcastId:retain?show:'',listingNotice:live && price>0?ListingNotice.paid:null,
        started:retain?(card?.started??start):null,
        status:live?Broadcast.live:state==10?Broadcast.offline:Broadcast.unknown);
  }

  // An advertised card can be ended or in an unknown state. Keep its ID,
  // start and audience privately for the matching getRoomInfo call only.
  // Search and follow refresh never expose those fields on inactive cards.
  int _profileOrder=0;
  final _openings=<_KilaOpening>{};
  // Keep the request's own order immutable. Its room reply can refine its
  // profile, but may never overrule a later observation of this presenter.
  void _observeShow(String uid,int order,String show,{DateTime? started,bool restricted=false}) {
    // An ended subscription unregisters itself synchronously on retirement.
    for (final pending in _openings.toList(growable:false)) {
      if (pending.owner==uid && pending.profile==_profileVersion) {
        pending.observe(order,show,started,restricted:restricted);
      }
    }
  }

  Future<Room> _profileOf(String uid,{bool forSearch=false,_KilaOpening? opening,void Function()? check}) async {
    if (!_numberId.hasMatch(uid)) throw const _KilaMissing();
    // A slow exact search or follow refresh can also outlive a newer
    // confirmation of a different show, or of this presenter going offline.
    // Track just the overlapping reads; do not cache an on-air decision.
    final scope=_profileVersion;
    final read=opening??_KilaOpening(check);
    read.ensureActive();
    read.owner=uid;
    read.profile=scope;
    read.order=++_profileOrder;
    _openings.add(read);
    try {
      final reply=await _entryData(profile,'/Tg/personalH5',{'uid':uid});
      read.ensureActive();
      if (scope!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
      final current=_profileCard(uid,reply,forSearch:forSearch,forEntry:opening!=null);
      read.check(current);
      // A complete advertised card can be stale. At entry getRoomInfo
      // decides its final state; a profile without a card is already final.
      if (current.liveOccurrence.isNotEmpty) {
        _observeShow(uid,read.order,current.liveOccurrence,started:current.started,
            restricted:current.listingNotice!=null);
      } else if (current.status==Broadcast.offline && current.broadcastId.isEmpty) {
        _observeShow(uid,read.order,'');
      }
      return current;
    } finally {
      // A playback read stays guarded until its room reply arrives.
      if (opening==null) _openings.remove(read);
    }
  }

  Room _profileCard(String uid,Json reply,{required bool forSearch,required bool forEntry}) {
    if (_number(reply['code'])==1013) throw const _KilaMissing();
    final details=_map(reply['data']);
    final user=_map(details['userResp']);
    final label=_label(user['nickname']);
    final card=details['liveCard'];
    if (_number(reply['code'])!=200 || label.isEmpty || card is! Json ||
        user.containsKey('id') && _identity(user['id'])!=uid) {
      throw const Failure(Problem.malformed,'克拉克拉主播不匹配');
    }
    final idKey=RoomId(id,uid);
    final base=Room(idKey,userId:uid,name:label,title:forSearch?label:'',status:Broadcast.offline,
        avatar:_webUrl(user['headPortraitUrl']),link:idKey.publicPage,
        facts:LiveRoomFacts(channel:uid,anchorId:uid,introduction:_label(user['introduction']),
          followers:Room.count(_map(user['statisticInfo'])['followerNumber'])));
    if (card.keys.every(const {'roomSourceType','recommendSource'}.contains)) {
      if (card.values.any((v)=>(int.tryParse(_str(v))??-1)<0)) {
        throw const Failure(Problem.malformed,'克拉克拉直播状态异常');
      }
      return base;
    }
    final current=_card(card,{...user,'id':uid},presenter:base,forEntry:forEntry);
    if (current==null || current.id!=idKey) throw const Failure(Problem.malformed,'克拉克拉主播不匹配');
    return current;
  }

  // An HTTP-level absence has the same meaning as the corresponding
  // missing profile or programme code. Other failures are not offline.
  Future<Json> _entryData(String host,String path,Map<String,String> query) async {
    try {
      return await data(host,path,query);
    } on Failure catch (error) {
      if (error.httpStatus==404) throw const _KilaMissing();
      rethrow;
    }
  }

  // A broadcast link and a playback request both need a complete room
  // card. A pair of IDs alone can also occur in a partial response.
  Future<(Room,Json)> _roomInfo(String show,{Room? presenter}) async {
    if (!_numberId.hasMatch(show)) throw const _KilaMissing();
    final root=await _entryData(home,'/LiveRoom/getRoomInfo',{'roomId':show});
    final header=_map(root['h']),row=_map(root['b']);
    final code=_number(header['code']);
    if (code==5201 || code==5966) throw const _KilaMissing();
    if (code!=200 || header['success']!=true || _identity(row['roomIdStr'])!=show) {
      throw const Failure(Problem.malformed,'克拉克拉返回了其他场次');
    }
    final current=_card(row,_map(row['userInfo']),presenter:presenter,area:presenter?.areaId??'');
    if (current==null) throw const Failure(Problem.malformed,'克拉克拉主播不匹配');
    return (current,row);
  }

  // Resolving a broadcast link only identifies a presenter. A batch
  // import and an active search can point to the same show. Share that
  // pending lookup, never a finished room or a playback address.
  final _resolvingOwners=<(String,int),Future<String>>{};
  Future<String> _anchorOf(String key) async {
    if (_numberId.hasMatch(key)) return key;
    if (!valid(key)) throw const _KilaMissing();
    final slot=(key,_profileVersion);
    final pending=_resolvingOwners.putIfAbsent(slot,() async {
      final (owner,_)=await _roomInfo(key.substring(5));
      return owner.id.value;
    });
    try {
      return await pending;
    } finally {
      if (identical(_resolvingOwners[slot],pending)) _resolvingOwners.remove(slot);
      if (slot.$2!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    }
  }

  Future<String> _ownerOf(Room room,{String? declaredOwner}) async {
    if (room.id.source!=id) throw const Failure(Problem.malformed,'克拉克拉主播不匹配');
    final scope=_profileVersion;
    final owner=await _anchorOf(room.id.value);
    if (scope!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    final facts=room.facts;
    if (declaredOwner!=null && declaredOwner!=owner ||
        room.userId.isNotEmpty && room.userId!=owner ||
        facts!=null && (facts.anchorId.isNotEmpty && facts.anchorId!=owner ||
            facts.channel.isNotEmpty && facts.channel!=owner)) {
      throw const Failure(Problem.malformed,'克拉克拉主播不匹配');
    }
    return owner;
  }

  Future<Room> _checkedProfile(Room room,{_KilaOpening? opening}) async {
    final scope=_profileVersion;
    void check() {
      opening?.ensureActive();
      if (scope!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    }
    try {
      check();
      final owner=await _ownerOf(room);
      check();
      final current=await _profileOf(owner,opening:opening);
      check();
      final before=room.started,after=current.started;
      if (current.status!=Broadcast.live || room.liveOccurrence.isEmpty ||
          room.liveOccurrence!=current.liveOccurrence ||
          before!=null && after!=null && !before.isAtSameMomentAs(after)) return current;
      final label=_labels[room.areaId];
      return label==null?current:current.inArea(room.areaId,label);
    } on _KilaMissing {
      throw const Failure(Problem.unavailable,'未找到克拉克拉主播或场次');
    }
  }

  @override
  Future<Room> status(Room room)=>_checkedProfile(room);

  // Never let a recommendation supply playback identity. A timeline can
  // remain open across several broadcasts by the same host.
  Future<(Room,Json)> publicRoom(Room request,{void Function()? ensureSubscribed})=>
      _confirmedRoom(request,_KilaOpening(ensureSubscribed));

  Future<(Room,Json)> _confirmedRoom(Room request,_KilaOpening opening) async {
    final scope=_profileVersion;
    void verify(Room room) {
      if (scope!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
      opening.check(room);
    }
    try {
      final host=await _checkedProfile(request,opening:opening);
      verify(host);
      final (Room,Json) result;
      try {
        result=await _advertisedRoom(host);
      } on Failure catch (error) {
        verify(host);
        if (error.kind==Problem.offline) _observeShow(opening.owner,opening.order,'');
        if (error.kind==Problem.login && error.roomDetails?.listingNotice!=null) {
          _observeShow(opening.owner,opening.order,host.broadcastId,restricted:true);
        }
        rethrow;
      }
      verify(result.$1);
      _observeShow(opening.owner,opening.order,result.$1.liveOccurrence,started:result.$1.started);
      if (opening.retire!=null) opening.listenTo(result.$1);
      return result;
    } finally {
      if (!opening.listening) _openings.remove(opening);
    }
  }

  Future<(Room,Json)> _advertisedRoom(Room host) async {
    final show=host.broadcastId;
    if (show.isEmpty) throw Failure(Problem.offline,'主播未开播',roomDetails:host);
    if (host.listingNotice==ListingNotice.paid) {
      throw Failure(Problem.login,'请在平台确认付费场次观看权限',roomDetails:host);
    }
    final (Room,Json) broadcast;
    try {
      broadcast=await _roomInfo(show,presenter:host);
    } on _KilaMissing {
      throw const Failure(Problem.offline,'本场直播已结束');
    }
    final room=broadcast.$1;
    if (room.status==Broadcast.offline) throw Failure(Problem.offline,'本场直播已结束',roomDetails:room);
    if (room.status==Broadcast.unknown) {
      throw Failure(Problem.unavailable,'克拉克拉直播状态异常',roomDetails:room);
    }
    if (room.status!=Broadcast.live || room.liveOccurrence!=show) {
      throw Failure(Problem.unavailable,'直播场次已变化，请刷新房间',roomDetails:room);
    }
    if (room.listingNotice!=null) throw Failure(Problem.login,'请在平台确认付费场次观看权限',roomDetails:room);
    return broadcast;
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final (current,row)=await publicRoom(room);
    final lines=<Line>[];
    for (final type in const ['flv','hls']) {
      final media=_webUrl(row[type+'PlayUrl']);
      final suffix=type=='flv'?'.flv':'.m3u8';
      if (media==null || media.scheme!='https' || media.host!='pull.live.hongrenshuo.com.cn' ||
          media.port!=443 || media.hasFragment || media.userInfo.isNotEmpty || media.toString().length>8192 ||
          media.path!='/hrs/'+current.liveOccurrence+suffix) continue;
      lines.add(Line(media,quality:'原画',qualityId:'original',qualityAliases:const ['flv','hls','FLV','HLS','自动'],
          routeId:type,formatId:type,label:type,mayBeVoice:true,headers:{...headers,'Origin':'https://'+home},
          validity:_MediaDeadlines.of('kilakila',media,format:type)));
    }
    if (lines.isEmpty) throw Failure(Problem.unavailable,'暂无可播放线路',roomDetails:current);
    return StreamInfo(current,lines);
  }

  // Only foreground failure recovery can follow a restart. Both profile
  // and room info must resolve back to this presenter before switching.
  @override
  Future<StreamInfo> refreshPresenter(Room previous) async {
    final uid=previous.id.value;
    if (previous.id.source!=id || !_numberId.hasMatch(uid) || previous.userId!=uid ||
        previous.lookupHint || previous.listingNotice!=null || previous.finitePlayback ||
        !_numberId.hasMatch(previous.liveOccurrence)) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    final media=await detail(previous);
    final current=media.room;
    if (current.id!=previous.id || current.userId!=uid || current.facts?.anchorId!=uid ||
        current.facts?.channel!=uid || !_numberId.hasMatch(current.liveOccurrence)) {
      throw const Failure(Problem.malformed,'克拉克拉主播不匹配');
    }
    final before=previous.started,after=current.started;
    if (before!=null && after!=null && (after.isBefore(before) ||
        current.liveOccurrence==previous.liveOccurrence && !after.isAtSameMomentAs(before))) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    return media;
  }
}
