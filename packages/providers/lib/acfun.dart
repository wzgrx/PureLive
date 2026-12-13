part of 'astra_providers.dart';

class AcFun extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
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

  final _cursors=<int,String>{1:''};
  Future<_AcGuest>? _opening;
  DateTime? _openedAt;
  @override bool valid(String value)=>RegExp(r'^[1-9]\d{0,18}$').hasMatch(value);
  @override String? pathId(Uri uri){
    if(uri.host==home&&uri.pathSegments.firstOrNull=='live')return uri.pathSegments.elementAtOrNull(1);
    if(uri.host=='m.acfun.cn'&&uri.path.startsWith('/live/detail/'))return uri.pathSegments.elementAtOrNull(2);
    return null;
  }
  @override Future<List<Room>> directory(int page)async{
    if(!_cursors.containsKey(page))return [];
    final result=await data(home,'/api/channel/list',{'count':'30','pcursor':_cursors[page]!});
    final block=_map(result['channelListData']);
    final next=_str(block['pcursor']);
    if(page==1)_cursors.removeWhere((key,_)=>key!=1);
    if(next.isNotEmpty&&next!='no_more'&&next!=_cursors[page])_cursors[page+1]=next;
    final rooms=<Room>[];
    for(final row in _rows(block['liveList']??result['liveList'])){
      final user=_map(row['user']);
      final code=_str(row['authorId']??user['id']);
      if(!valid(code))continue;
      rooms.add(Room(RoomId(id,code),name:_str(user['name']??code),title:_str(row['title']),
        online:Room.count(row['onlineCount']),cover:_webUrl(row['coverUrls']),avatar:_webUrl(user['headUrl']),
        listingNotice:_str(row['paidShowUuid']).isNotEmpty && row['paidShowUserBuyStatus']!=true ?
          ListingNotice.paid : null,
        started:_time(row['createTime']),status:Broadcast.live));
    }
    return rooms;
  }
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
  @override Future<StreamInfo> detail(Room room)async{
    if(_openedAt!=null&&DateTime.now().difference(_openedAt!)>const Duration(minutes:5)){
      _openedAt=null;_opening=null;
    }
    final pending=_opening??=_visitor();
    try{
      final visitor=await pending;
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
      final raw=data['videoPlayRes'];
      final manifest=_map(raw is String?jsonDecode(raw):raw);
      final tracks=<Json>[
        for(final row in _rows(manifest['liveAdaptiveManifest']))
          ..._rows(_map(row['adaptationSet'])['representation']).where((item)=>item['hidden']!=true)
      ]..sort((a,b)=>_number(b['level']??b['bitrate']).compareTo(_number(a['level']??a['bitrate'])));
      final lines=<Line>[];
      for(final track in tracks){
        add(lines,track['url'],name:_str(track['name']??track['qualityType']),label:'flv');
      }
      return StreamInfo(Room.read({...room.toJson(),'broadcast':'live'}),lines);
    }catch(e){
      if(identical(pending,_opening)&&!(e is Failure&&e.kind==Problem.offline)){_opening=null;_openedAt=null;}
      rethrow;
    }
  }
}
