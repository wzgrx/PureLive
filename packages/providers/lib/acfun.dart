part of 'astra_providers.dart';

class AcFun extends _DirectorySite with _PagedDirectory
    implements PagedHostSearch,PagedRoomSearch,AreaSource {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat,Capability.categories};
  final _pendingChat = <RoomId,_AcAccess>{};
  Future<_AcAccess> forChat(RoomId id) async {
    final cached = _pendingChat.remove(id);
    if (cached != null && DateTime.now().difference(cached.created) < const Duration(minutes:1)) return cached;
    _opening = null;
    _openedAt = null;
    await detail(stub(id.value));
    final access = _pendingChat.remove(id);
    if (access == null) throw const Failure(Problem.unavailable,'当前直播未开放访客弹幕');
    return access;
  }
  AcFun(Transport http):super(http,'acfun','AcFun','live.acfun.cn');

  @override
  RoomQuery openRoomSearch(String keyword)=>_numberedRooms(this,
      (page)=>_searchPage(keyword.trim(),page,hosts:false),limit:10000);

  @override
  RoomQuery openHostSearch(String keyword)=>_numberedRooms(this,
      (page)=>_searchPage(keyword.trim(),page,hosts:true),limit:10000);

  @override
  Future<List<Room>> search(String text,int page) async=>
      (await _searchPage(text.trim(),page,hosts:false)).rooms;

  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async=>[
    for (final room in (await _searchPage(query.trim(),page,hosts:true)).rooms)
      HostMatch(room,followers:room.facts?.followers,description:room.facts?.introduction??''),
  ];

  Future<RoomSearchPage> _searchPage(String query,int page,{required bool hosts}) async {
    if (page<1 || page>10000 || query.isEmpty) return _noHits;
    if (!hosts) {
      final direct=recognize(query)??(valid(query)?stub(query):null);
      if (direct!=null) {
        if (page!=1) return _noHits;
        final profile=await _profile(direct);
        return profile==null?_noHits:(rooms:[profile],more:false);
      }
    }
    if (!_searchWords(query,limit:256)) return _noHits;
    final body=await http.read(Uri.https('www.acfun.cn','/search',{
      'type':'user','keyword':query,'pCursor':page.toString(),
      'quickViewId':'up-list','reqID':'1','ajaxpipe':'1',
    }),headers:{...headers,'Referer':'https://www.acfun.cn/search'},maxBytes:3145728);
    final end=body.indexOf('/*<!-- fetch-stream -->*/');
    final html=_map(jsonDecode(end<0?body:body.substring(0,end)))['html'];
    if (html is! String) throw const Failure(Problem.malformed,'AcFun 未返回搜索页面');
    final fragment=htmlParser.parseFragment(html);
    final counter=fragment.querySelector('.total-num[data-total]');
    final cards=fragment.querySelectorAll('.search-up');
    final empty=fragment.querySelector('.empty-page')!=null;
    final raw=counter?.attributes['data-total']?.trim();
    final total=raw=='' && empty && cards.isEmpty &&
        counter?.text.replaceAll(RegExp(r'\s'), '')=='共0条结果'?0:int.tryParse(raw??'');
    if (total==null || total<0 || cards.length>30 || cards.isEmpty && !empty ||
        cards.length>max(0,total-(page-1)*30)) {
      throw const Failure(Problem.malformed,'AcFun 搜索卡片格式已变化');
    }
    final hits=<String,Room>{};
    for (final card in cards) {
      Json meta;
      try {
        meta=_map(jsonDecode(card.attributes['data-up-exposure-log']??''));
      } on FormatException { continue; }
      final code=_str(meta['up_id']);
      if (!valid(code) || hits.containsKey(code)) continue;
      final author=card.querySelector('.up__main__name a');
      final name=author?.text.trim()??'';
      final link=Uri.tryParse(author?.attributes['href']??'');
      if (name.isEmpty || link==null || link.userInfo.isNotEmpty || link.hasPort ||
          link.hasScheme && !const {'http','https'}.contains(link.scheme) ||
          link.hasAuthority && !const {'acfun.cn','www.acfun.cn'}.contains(link.host) ||
          link.path!='/u/'+code) continue;
      final flag=meta['is_on_live'];
      final state=flag is String?(flag.trim().isEmpty?Broadcast.offline:Broadcast.live):
          flag is bool?_hostState(flag):Broadcast.unknown;
      final picture=_webUrl(card.querySelector('img.up__avatar')?.attributes['src']);
      final count=card.querySelector('.info__danmaku-count')?.text??'';
      final key=RoomId(id,code);
      hits[code]=Room(key,userId:code,link:key.publicPage,name:name,title:name,status:state,
          broadcastId:flag is String && Room.validOccurrence(flag.trim())?flag.trim():'',
          avatar:picture,cover:picture,facts:LiveRoomFacts(channel:code,anchorId:code,
            followers:Room.count(RegExp(r'[\d,.]+[万亿]?').firstMatch(count)?[0]),
            introduction:card.querySelector('.up__main__intro')?.text.trim()??''));
    }
    return (rooms:hits.values.toList(),more:page*30<total);
  }

  Future<_AcGuest>? _opening;
  DateTime? _openedAt;
  @override bool valid(String value)=>RegExp(r'^[1-9]\d{0,19}$').hasMatch(value);
  @override String? pathId(Uri uri){
    if(uri.userInfo.isNotEmpty) return null;
    if(uri.host==home&&uri.pathSegments.firstOrNull=='live')return uri.pathSegments.elementAtOrNull(1);
    if(uri.host=='m.acfun.cn'&&uri.path.startsWith('/live/detail/'))return uri.pathSegments.elementAtOrNull(2);
    return null;
  }
  Map<String,String> _filters=const {};

  void _updateFilters(Json result) {
    final groups=_map(result['channelFilters'])['liveChannelDisplayFilters'];
    if (groups is! List || groups.length>256) return;
    final filters=<String,String>{};
    final pictures=<String,Uri>{};
    for (final section in groups.whereType<Json>()) {
      for (final item in _rows(section['displayFilters']).take(512)) {
        final type=_RegionalSite.natural(item['filterType']);
        final code=_RegionalSite.natural(item['filterId']);
        final name=_str(item['name']);
        if (type==null || code==null || code==0 || name.isEmpty || name.length>100) continue;
        filters['$type,$code']=name;
        _areaPicture(pictures,'$type,$code',item['cover']);
      }
    }
    if (filters.isNotEmpty) _filters=AreaLabels(filters,pictures);
  }

  @override
  Future<Map<String,String>> categories() async {
    final result=await data(home,'/api/channel/list',{'count':'1','pcursor':''});
    if (result['channelFilters'] is! Json) throw const Failure(Problem.malformed,'AcFun 未返回分区筛选项');
    _updateFilters(result);
    return _filters;
  }

  String? _uniqueArea(String code) {
    final choices=_filters.keys.where((key)=>key.endsWith(','+code));
    return choices.singleOrNull;
  }

  @override
  Future<List<Room>> directory(int page)=>_directoryRooms(null,page);

  @override
  Future<List<Room>> area(String area,int page)=>_directoryRooms(area,page);

  @override
  RoomQuery openDirectory({String? area}) {
    // The opaque cursor belongs to this reader and this filter pair only.
    // Its next value cannot be reconstructed from a page number.
    DirectoryArea? filter;
    return _roomCursor<String>(this,(page,after) async {
      if (area!=null && filter==null) {
        final source=DirectoryArea(id,area);
        if (!source.valid) throw const Failure(Problem.malformed,'AcFun 分区编号无效');
        if (source.type.isNotEmpty) {
          filter=source;
        } else {
          if (_filters.isEmpty) await categories();
          final key=_uniqueArea(source.code);
          if (key==null) throw const Failure(Problem.unavailable,'分区编号缺少类型，请从分区列表重新选择');
          filter=DirectoryArea(id,key);
        }
      }
      return _listing(filter,after??'');
    },limit:10000);
  }

  Future<_RoomChunk<String>> _listing(DirectoryArea? filter,String after) async {
    final result=await data(home,'/api/channel/list',{'count':'30','pcursor':after,
      if (filter!=null) 'filters':jsonEncode([{
        'filterType':int.parse(filter.type),'filterId':int.parse(filter.code),
      }]),
    });
    final block=result['channelListData'] is Json?_map(result['channelListData']):result;
    final rows=block['liveList'],cursor=block['pcursor'];
    if (_str(block['result'])!='0' || rows is! List || rows.length>200 ||
        (cursor is! String && cursor is! int) || _str(cursor).length>2048) {
      throw const Failure(Problem.malformed,'AcFun 目录暂未返回直播间');
    }
    if (filter==null && after.isEmpty) _updateFilters(result);
    final rooms=<RoomId,Room>{};
    for (final item in rows.whereType<Json>()) {
      final room=_card(item,_str(item['authorId']),area:filter);
      if (room!=null && room.status==Broadcast.live) rooms.putIfAbsent(room.id,()=>room);
    }
    final next=_str(cursor);
    return (rooms:rooms.values.toList(),next:next.isEmpty || next=='no_more'?null:next);
  }

  Room? _card(Json item,String code,{DirectoryArea? area,Room? previous}) {
    final user=_map(item['user']);
    final name=_str(user['name']);
    if (!valid(code) || code!=_str(user['id']) || code!=_str(item['authorId']) || name.isEmpty) return null;
    final key=RoomId(id,code);
    final show=_str(item['liveId']);
    final live=show.isNotEmpty;
    final type=_map(item['type']);
    final raw=_str(type['categoryId']);
    final group=area!=null && (raw.isEmpty || raw==area.code)?area.route:
        _uniqueArea(raw)??(DirectoryArea(id,raw).valid?raw:previous?.areaId??'');
    return Room(key,userId:code,name:name,link:key.publicPage,
        title:_firstLabel([item['title'],if(previous?.lookupHint==false) previous?.title,name]),
        areaId:group,group:_firstLabel([type['name'],_filters[group],previous?.group]),
        cover:_webUrl(item['coverUrls'])??previous?.cover,avatar:_webUrl(user['headUrl'])??previous?.avatar,
        online:live?Room.count(item['onlineCount']):null,
        facts:LiveRoomFacts(channel:code,anchorId:code,followers:Room.count(user['fanCountValue']),
            introduction:_htmlChatText(user['signature'])),
        started:live?_time(item['createTime']):null,
        status:live?Broadcast.live:Broadcast.offline,
        broadcastId:Room.validOccurrence(show)?show:'',
        listingNotice:live && _str(item['paidShowUuid']).isNotEmpty && item['paidShowUserBuyStatus']!=true?
            ListingNotice.paid:null);
  }

  // Favorites and reminders require only the light public room answer.
  // A missing author and a known offline room are distinct outcomes.
  Future<Room?> _profile(Room room) async {
    final uid=room.id.value;
    if (room.id.source!=id || !valid(uid) || room.userId.isNotEmpty && room.userId!=uid) {
      throw const Failure(Problem.malformed,'AcFun 主播编号无效');
    }
    final root=await data(home,'/api/live/info',{'authorId':uid});
    if (_str(root['result'])!='0') throw const Failure(Problem.unavailable,'AcFun 未返回主播资料');
    final user=_map(root['user']);
    if (user.isEmpty || _str(user['id']).isEmpty || _str(user['id'])=='0' || _str(user['name']).isEmpty) return null;
    final area=DirectoryArea(id,room.areaId);
    return _card(root,uid,previous:room,area:area.valid?area:null)??
        (throw const Failure(Problem.malformed,'AcFun 返回的主播不匹配'));
  }

  @override
  Future<Room> status(Room room) async=>(await _profile(room))??
      (throw const Failure(Problem.unavailable,'未找到 AcFun 主播'));

  Future<_AcGuest> _visitor()async{
    final random=Random.secure();
    const alphabet='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final did='web_'+List.generate(16,(_)=>alphabet[random.nextInt(alphabet.length)]).join();
    final body=await http.read(Uri.https('id.app.acfun.cn','/rest/app/visitor/login'),
      headers:{...headers,'Cookie':'_did='+did+';'},form:{'sid':'acfun.api.visitor'});
    final json=_map(jsonDecode(body));
    final uid=_str(json['userId']),ticket=_str(json['acfun.api.visitor_st']);
    if(_str(json['result'])!='0'||uid.isEmpty||ticket.isEmpty)throw const Failure(Problem.login,'AcFun 访客会话不可用');
    _openedAt=DateTime.now();
    return (did:did,uid:uid,ticket:ticket,security:_str(json['acSecurity']));
  }
  List<Line> _renditions(Json data,DateTime issued) {
    final raw=data['videoPlayRes'];
    final manifest=_map(raw is String?jsonDecode(raw):raw);
    final groups=<String,({String name,int rank,Map<Uri,int> urls})>{};
    final seen=<Uri,String>{};
    const names={'STANDARD':'高清','HIGH':'超清','SUPER':'蓝光','BLUE_RAY':'高码率'};
    for(final row in _rows(manifest['liveAdaptiveManifest']).take(32)) {
      final tracks=_rows(_map(row['adaptationSet'])['representation']);
      for (final t in tracks.take(100)) {
        if (t['hidden']==true || seen.length>=128) continue;
        final url=_webUrl(t['url']);
        if (url==null || url.hasFragment || url.userInfo.isNotEmpty || !ProxyEndpoint.external(url)) continue;
        final type=_str(t['qualityType']),number=int.tryParse(_str(t['id']));
        final key=type.isNotEmpty?type:number==null?'':'id:'+number.toString();
        if (key.isEmpty || key.length>96 || seen.containsKey(url)) continue;
        final level=int.tryParse(_str(t['level'])),rate=_number(t['bitrate']);
        final int rank=level!=null && level>=0?1000000+min<int>(999999,level):rate.clamp(0,999999);
        final group=groups[key];
        final values=group?.urls??<Uri,int>{};
        values[url]=rate;
        seen[url]=key;
        final name=group?.name??_firstLabel([t['name'],names[type],key]);
        groups[key]=(name:name,rank:max(group?.rank??0,rank),urls:values);
      }
    }
    final keys=groups.keys.toList()..sort((a,b) {
      final delta=groups[b]!.rank.compareTo(groups[a]!.rank);
      return delta==0?a.compareTo(b):delta;
    });
    final lines=<Line>[];
    for (final key in keys) {
      final group=groups[key]!;
      for (final item in group.urls.entries) {
        final uri=item.key;
        final format=uri.path.toLowerCase().endsWith('.m3u8')?'hls':'flv';
        lines.add(Line(uri,quality:group.name,qualityId:key,routeId:uri.host,
            formatId:format,label:format,headers:{...headers,'Origin':'https://'+home},
            validity:_MediaDeadlines.of('acfun',uri,format:format,issued:issued),
            declaredBitrate:item.value>0 && item.value<=1000000?item.value*1000:null));
      }
    }
    if (lines.isEmpty) throw const Failure(Problem.unavailable,'AcFun 尚未返回可用直播');
    return lines;
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final current=await status(room);
    if (current.status!=Broadcast.live) {
      _pendingChat.remove(room.id);
      throw const Failure(Problem.offline,'主播未开播');
    }
    if (current.listingNotice==ListingNotice.paid) {
      _pendingChat.remove(room.id);
      throw const Failure(Problem.login,'当前节目需要在 AcFun 确认观看权限');
    }
    if (current.liveOccurrence.isEmpty) throw const Failure(Problem.malformed,'AcFun 场次编号无效');
    if(_openedAt!=null&&DateTime.now().difference(_openedAt!)>const Duration(minutes:5)){
      _openedAt=null;_opening=null;
    }
    final pending=_opening??=_visitor();
    try{
      final visitor=await pending;
      final issued=DateTime.now().toUtc();
      final response=await http.read(Uri.https('api.kuaishouzt.com','/rest/zt/live/web/startPlay',{
        'subBiz':'mainApp','kpn':'ACFUN_APP','kpf':'PC_WEB','userId':visitor.uid,
        'did':visitor.did,'acfun.api.visitor_st':visitor.ticket,
      }),headers:headers,form:{'authorId':room.id.value,'pullStreamType':'FLV'});
      final reply=_map(jsonDecode(response));
      switch(_number(reply['result'])){
        case 129004:throw const Failure(Problem.offline,'主播已结束直播');
        case 380205:throw const Failure(Problem.login,'当前节目需要在 AcFun 确认观看权限');
        case 1:break;
        default:throw const Failure(Problem.unavailable,'AcFun 尚未返回可用直播');
      }
      final data = _map(reply['data']);
      final live = _str(data['liveId']);
      if (live!=current.liveOccurrence) {
        throw const Failure(Problem.cancelled,'直播场次已变化，请刷新房间');
      }
      final lines=_renditions(data,issued);
      final tickets = data['availableTickets'];
      _pendingChat.remove(room.id);
      if (live.isNotEmpty && visitor.security.isNotEmpty && tickets is List) {
        final seats = tickets.whereType<String>().where((v) => v.isNotEmpty && v.length <= 8192).take(12).toList();
        if (seats.isNotEmpty) {
          if (_pendingChat.length >= 16) _pendingChat.remove(_pendingChat.keys.first);
          _pendingChat[room.id] = (guest:visitor,created:DateTime.now(),live:live,
            tickets:seats,attach:_str(data['enterRoomAttach']));
        }
      }
      return StreamInfo(current,lines);
    }catch(e){
      if(identical(pending,_opening)&&!(e is Failure&&e.kind==Problem.offline)){_opening=null;_openedAt=null;}
      rethrow;
    }
  }
}
