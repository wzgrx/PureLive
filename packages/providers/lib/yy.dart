part of 'astra_providers.dart';

class YyLive extends _DirectorySite with _YyDirectory implements PagedRoomSearch,PagedHostSearch,VariantSource {
  @override
  RoomQuery openHostSearch(String keyword)=>_numberedRooms(this,
      (page)=>_find(keyword.trim(),page,hosts:true),limit:50);

  @override
  RoomQuery openRoomSearch(String keyword)=>_numberedRooms(this,
      (page)=>_find(keyword.trim(),page,hosts:false),limit:50);

  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async=>[
    for (final room in (await _find(query.trim(),page,hosts:true)).rooms) HostMatch(room),
  ];

  @override
  Future<List<Room>> search(String text,int page) async=>
      (await _find(text.trim(),page,hosts:false)).rooms;

  Future<RoomSearchPage> _find(String text,int page,{required bool hosts}) async {
    if (text.isEmpty || page<1 || page>50) return _noHits;
    if (!hosts) {
      final direct=recognize(text)??(valid(text)?stub(text):null);
      if (direct!=null) {
        if (page!=1) return _noHits;
        return (rooms:[await status(direct)],more:false);
      }
    }
    if (!_searchWords(text,limit:256)) return _noHits;
    final tab=hosts?'1':'120';
    final response=await data(home,'/apiSearch/doSearch.json',{'q':text,'t':tab,'n':page.toString()});
    final body=_map(response['data']);
    final block=_map(_map(_map(body['searchResult'])['response'])[tab]);
    final rows=block['docs'];
    if (response['success']==false || _str(response['status'])!='0' || rows is! List || rows.length>100) {
      throw const Failure(Problem.unavailable,'YY 搜索结果不可用');
    }
    final results=<RoomId,Room>{};
    for (final row in _rows(rows)) {
      final sid=_str(row['sid']);
      final code=valid(sid)?sid:hosts?_str(row['ssid']):'';
      if (!valid(code)) continue;
      final state=_str(row['liveOn']).toLowerCase()=='live'?Broadcast.live:_hostState(row['liveOn']);
      // A guild's performer may be offline even when another presenter
      // is using the channel. Preserve the anchor tab's own status.
      final record=_room({...row,'name':_firstLabel([row['name'],row['stageName'],code])},
          code,live:state==Broadcast.live);
      results.putIfAbsent(record.id,()=>state==Broadcast.unknown?
          Room(record.id,name:record.name,title:record.title,link:record.link,avatar:record.avatar,
              cover:record.cover,userId:record.userId,group:record.group,areaId:record.areaId):record);
    }
    final total=Room.count(block['numFound']),start=Room.count(block['start']);
    final pages=Room.count(body['totalPage']);
    final more=rows.isNotEmpty && page<50 && (pages==null || page<pages) &&
        (total==null || start==null || start+rows.length<total);
    return (rooms:results.values.toList(),more:more);
  }

  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat,Capability.categories};
  YyLive(Transport web) : super(web, 'yy', 'YY 直播', 'www.yy.com');
  // Browsing a list never changes an active subchannel. Only the public
  // detail lookup may confirm that a short room number now maps elsewhere.
  final _channel=<String,({(String,String) pair,String owner,String occurrence,int profile})>{};
  final _statusRequests=<(String,int),Future<Room>>{};

  Room _remember(Room room,String sid,String sub) {
    final key=room.id.value;
    _channel.remove(key);
    if (_channel.length>=4096) _channel.remove(_channel.keys.first);
    _channel[key]=(pair:(sid,valid(sub)?sub:sid),owner:room.userId,
        occurrence:room.liveOccurrence,profile:_profileVersion);
    return room;
  }

  (String,String)? _forBroadcast(Room room) {
    final active=_channel[room.id.value];
    if (active==null || active.profile!=_profileVersion || active.owner!=room.userId ||
        active.occurrence!=room.liveOccurrence ||
        room.facts?.channel!=active.pair.$1+'/'+active.pair.$2) return null;
    return active.pair;
  }

  @override
  bool valid(String value) => RegExp(r'^[1-9]\d{0,15}$').hasMatch(value);
  @override
  String? pathId(Uri uri) {
    if (uri.userInfo.isNotEmpty || !_atHost(uri.host,'yy.com')) return null;
    return uri.pathSegments.elementAtOrNull(uri.pathSegments.firstOrNull == 'mobileweb' ? 1 : 0);
  }

  @override
  Room _room(Json item, String asked, {bool live = true}) {
    final name=_hostName(_firstLabel([item['name'],item['nick']]),asked);
    final caption=_hostName(_firstLabel([item['desc'],item['channelName'],item['roomName']]),name);
    final biz=_firstLabel([item['biz'],item['stringBiz']]);
    final area=_firstLabel([item['astraArea'],_areaForBiz[biz]]);
    final avatar=_webUrl(item['avatar'])??_webUrl(item['headurl'])??_webUrl(item['logo']);
    final started=live?_time(item['startTime']):null;
    final sid=_str(item['sid']),sub=_str(item['ssid']);
    final channel=valid(sid)?sid+'/'+(valid(sub)?sub:sid):'';
    final owner=_str(item['uid']);
    final stamp=started==null || channel.isEmpty?'':
        channel.replaceFirst('/','_')+'_'+(started.millisecondsSinceEpoch~/1000).toString();
    return Room(RoomId(id,asked),name:name,userId:owner,
      broadcastId:stamp,facts:channel.isEmpty?null:LiveRoomFacts(channel:channel,anchorId:owner,
          totalViewers:live?Room.count(item['totalViewer']):null),
      title:caption.replaceFirst(RegExp(r'\s*正在直播$'),'').trim(),
      avatar:avatar!=null && avatar.host.endsWith('yystatic.com') && avatar.path.contains('portrait')?null:avatar,
      cover:_webUrl(item['thumb2'])??_webUrl(item['thumb'])??_webUrl(item['posterurl']),
      status:live?Broadcast.live:Broadcast.offline,link:Uri.https(home,'/'+asked),
      popularity:live?Room.count(item['users']):null,areaId:area,
      group:_firstLabel([_areas[area]?.title,item['category'],_labelFor(biz)]),
      started:started);
  }

  @override
  Future<Room> status(Room room) async {
    final key = room.id.value;
    if (room.id.source!=id || !valid(key)) throw const Failure(Problem.malformed,'YY 频道号无效');
    final entry=(key,_profileVersion);
    return _statusRequests.putIfAbsent(entry,() {
      var active=true;
      return _profile(room,()=>active && entry.$2==_profileVersion)
          .timeout(const Duration(seconds:8)).whenComplete(() {
            active=false;
            _statusRequests.remove(entry);
          });
    });
  }

  Future<Room> _profile(Room room,bool Function() current) async {
    final key=room.id.value;
    void requireCurrent() {
      if (!current()) throw const Failure(Problem.cancelled,'YY 频道请求已失效');
    }
    Future<Room?> profile(String channel) async {
      final root = await data(home,'/api/liveInfoDetail/$channel/$channel/0');
      requireCurrent();
      if (_str(root['resultCode']) != '0' || !root.containsKey('data')) {
        throw const Failure(Problem.unavailable,'YY 房间状态暂不可用');
      }
      if (root['data'] == null) return null;
      final raw = _map(root['data']);
      if (raw.isEmpty) throw const Failure(Problem.malformed,'YY 频道信息有误');
      final sid=_str(raw['sid']);
      if (sid.isNotEmpty && !valid(sid)) throw const Failure(Problem.malformed,'YY 频道号异常');
      final resolved=sid.isEmpty?channel:sid;
      final result=_room({...raw,'sid':resolved},key);
      return _remember(result,resolved,_str(raw['ssid']));
    }
    final known=_channel[key];
    final first=known!=null && known.profile==_profileVersion?known.pair.$1:key;
    final found = await profile(first);
    if (found != null) return found;
    final page = await http.read(Uri.https(home,'/$key'),headers:headers);
    requireCurrent();
    final fields=_pageFields(page);
    final sid = fields['sid'];
    if (sid == null || !valid(sid)) throw const Failure(Problem.unavailable,'未找到 YY 频道');
    if (sid != first) {
      final live = await profile(sid);
      if (live != null) return live;
    }
    final offline=_room({...fields,'nick':_firstLabel([if(fields['nick']!='YY用户') fields['nick'],room.name]),
        'roomName':_firstLabel([fields['roomName'],room.title])},key,live:false);
    return _remember(offline,sid,fields['ssid']??'');
  }

  @override
  Future<StreamInfo> detail(Room room)=>variant(room,level:'',route:'',codec:'auto');

  @override
  Future<StreamInfo> variant(Room room,{required String level,required String route,
      required String codec}) async {
    if (level.isNotEmpty && !RegExp(r'^(?:[0-9]{1,8}|mobile-hls:(?:1200|4000))$').hasMatch(level) ||
        route.isNotEmpty && !RegExp(r'^[0-9]{1,8}$').hasMatch(route)) {
      throw const Failure(Problem.malformed,'YY 画质或线路标识无效');
    }
    final before=_profileVersion;
    final current=await status(room);
    if (current.status!=Broadcast.live) throw const Failure(Problem.offline,'主播未开播');
    final pair=_forBroadcast(current);
    if (pair==null) throw const Failure(Problem.unavailable,'请刷新 YY 频道');
    final result=await _address(current,pair,level,route);
    if (before!=_profileVersion || pair!=_forBroadcast(current)) {
      throw const Failure(Problem.cancelled,'YY 频道已切换，请刷新房间');
    }
    return result;
  }
}
