part of 'astra_providers.dart';

class Bigo extends _DirectorySite with _SingleFeed {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  Bigo(Transport web,[this._relay]) : super(web,'bigo','BIGO LIVE','www.bigo.tv');
  final PlaylistRelay? _relay;
  static const _api = 'ta.bigo.tv';
  static final _random = Random.secure();
  static final _cbc = AesCbc.with256bits(macAlgorithm:MacAlgorithm.empty);
  late final _snapshot=_PublicSnapshot(this,_list);
  @override
  bool valid(String value)=>BigoAddress.valid(value);
  @override
  String? pathId(Uri uri) {
    if (uri.userInfo.isNotEmpty || !_atHost(uri.host,'bigo.tv')) return null;
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.length == 1 || parts.length == 2 && RegExp(r'^[A-Za-z]{2}$').hasMatch(parts.first)) {
      return parts.last;
    }
    return null;
  }

  Map<String,String> get _siteHeaders => {
    ...headers,'Origin':'https://' + home,'Accept-Language':'zh-CN,zh;q=0.9,en;q=0.8',
    'Accept':'application/json, text/javascript, */*; q=0.01','X-Requested-With':'XMLHttpRequest',
  };

  Future<Json> _call(String route,Map<String,String> query,{bool post = false}) async {
    final response = await http.read(Uri.https(_api,'/official_website/' + route,query),
        headers:_siteHeaders,form:post ? const <String,String>{} : null,maxBytes:2097152);
    final root = _map(jsonDecode(response));
    if (_str(root['code']) != '0' || root['data'] is! Json) {
      throw const Failure(Problem.unavailable,'BIGO 暂未返回公开数据');
    }
    return _map(root['data']);
  }

  Future<List<Room>> _list() async {
    final reply=await _call('OInterfaceWeb/vedioList/72',
      {'tabType':'00','fetchNum':'10','lang':'en','countryCode':'US'});
    final list=reply['data'];
    if (_str(reply['resCode'])!='0' || list is! List || list.length>500) {
      throw const Failure(Problem.unavailable,'未取得 BIGO 公开推荐');
    }
    final rooms=<Room>[];
    final names=<String>{},owners=<String>{};
    for (final raw in _rows(list)) {
      final code=_str(raw['bigo_id']),owner=_str(raw['owner']);
      if (!valid(code) || !BigoAddress.owner(owner)) continue;
      final normalized=code.toLowerCase();
      if (names.contains(normalized) || owners.contains(owner)) continue;
      final lock=_str(raw['is_locked']);
      if (!const {'true','false','1','0'}.contains(lock)) continue;
      names.add(normalized);
      owners.add(owner);
      final cover=_picture(raw['cover_m']);
      final name=_firstLabel([raw['nick_name'],code]);
      final epoch=_number(raw['time_stamp']);
      final key=RoomId(id,code);
      rooms.add(Room(key,name:name,link:key.publicPage,areaId:_section.code,group:_section.label,
        online:Room.count(raw['user_count']),avatar:cover,cover:cover,
        listingNotice:lock=='true' || lock=='1'?ListingNotice.password:null,
        title:_firstLabel([raw['room_topic'],name]),userId:owner,
        status:Broadcast.live,started:epoch>=946684800 && epoch<=4102444800?_time(epoch):null));
    }
    if (list.isNotEmpty && rooms.isEmpty) throw const Failure(Problem.malformed,'BIGO 推荐列表格式异常');
    return rooms;
  }

  @override
  Future<List<Room>> directory(int page) async {
    if (page<1 || page>25) return const [];
    final cards=await _snapshot.read(fresh:page==1);
    return cards.skip(20*(page-1)).take(20).toList();
  }

  Future<List<Room>> _exact(Room candidate) async {
    final result=await _studio(candidate,canonical:true);
    return result==null?const []:[result.$1];
  }

  @override
  Future<List<Room>> search(String text,int page) async {
    if (page!=1) return const [];
    final term=text.trim();
    final direct=recognize(term);
    if (direct==null && !_searchWords(term)) return const [];
    final candidate=direct??(valid(term)?stub(term):null);
    final profile=_profileVersion;

    // A public hit needs no viewing session. It only identifies the room:
    // playback, chat and recording still resolve a fresh show and owner.
    final List<Room> cards;
    try {
      cards=await _snapshot.read();
    } on Exception catch (error) {
      if (profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
      // A directory outage must not strand a direct link or room number.
      if (candidate==null || !_isDirectoryMiss(error)) rethrow;
      return _exact(candidate);
    }
    if (profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    if (candidate!=null) {
      final known=cards.where((r)=>r.id==candidate.id).firstOrNull;
      if (known!=null) return [known];
    }
    // Never reinterpret an address as a nickname or a title.
    if (direct!=null) return _exact(direct);
    final lower=term.toLowerCase();
    final matches=cards.where((r)=>
        r.name.toLowerCase().contains(lower) || r.title.toLowerCase().contains(lower)).toList();
    if (candidate==null) return matches;
    final numbered=RegExp(r'[0-9_.-]').hasMatch(term);
    if (matches.isNotEmpty && (!numbered || matches.any((r)=>
        r.name.toLowerCase()==lower || r.title.toLowerCase()==lower))) return matches;
    try {
      final exact=await _exact(candidate);
      return exact.isEmpty?matches:exact;
    } on Failure catch (error) {
      // A rejected guest handshake cannot invalidate public keyword hits.
      if (matches.isEmpty || !identical(error,_guestDenied)) rethrow;
      return matches;
    }
  }

  static bool _isDirectoryMiss(Exception e) => e is TimeoutException || e is FormatException ||
      e is Failure && (e.kind==Problem.transport || e.kind==Problem.unavailable || e.kind==Problem.malformed);

  static const _guestDenied=Failure(Problem.login,'BIGO 暂未开放访客观看，请在网页查看');

  Future<Json> _publicSession(String path, [String? request]) async {
    final callback = 'jsonpcallback_' + DateTime.now().microsecondsSinceEpoch.toString();
    final body = (await http.read(Uri.https('sec.bigo.sg','/v1/webjs/$path',
        {'callback':callback,if (request != null) 'data':request}),
        headers:_siteHeaders,maxBytes:65536)).trim();
    if (!body.startsWith(callback + '(')) throw const Failure(Problem.malformed,'BIGO 访客会话响应异常');
    return _map(_jsonAt(body,callback.length + 1));
  }

  Future<String> _guest() async {
    final clock = await _publicSession('t');
    final stamp = _str(clock['time']);
    if (clock['code'] is! int || !RegExp(r'^\d{1,20}$').hasMatch(stamp)) {
      throw const Failure(Problem.unavailable,'BIGO 访客服务暂不可用');
    }
    final nonce = List.generate(32,(_) => _random.nextInt(16).toRadixString(16)).join();
    final salt = List.generate(8,(_) => _random.nextInt(256));
    final material = <int>[];
    List<int> digest = [];
    // The public web form uses the OpenSSL salted CBC envelope.
    while (material.length < 48) {
      digest = md5.convert([...digest,...ascii.encode('undefinedval0x01'),...salt]).bytes;
      material.addAll(digest);
    }
    final payload = jsonEncode({'dr':nonce,'business':'bigolive-video','scene':'','at_time':stamp,'ver':'2.0'});
    final box = await _cbc.encrypt(utf8.encode(payload),secretKey:SecretKey(material.sublist(0,32)),
        nonce:material.sublist(32));
    final envelope = base64Encode([...ascii.encode('Salted__'),...salt,...box.cipherText]);
    final value = _str((await _publicSession('status',envelope))['token']);
    if (value.isEmpty || value.length > 4096 || RegExp(r'\s').hasMatch(value)) {
      throw _guestDenied;
    }
    return value;
  }

  Future<(Room,Json)> _inspect(Room room) async =>
      (await _studio(room))??(throw const Failure(Problem.unavailable,'未找到 BIGO 主播'));

  Uri? _picture(Object? raw) {
    final uri = raw is String ? _webUrl(raw) : null;
    return uri != null && !uri.hasFragment ? uri : null;
  }

  // The studio lookup is scoped to one requested site ID. The numbered
  // card, canonical public handle, numeric owner and per-show ID are four
  // different identifiers. Only an explicitly confirmed owner may carry
  // an existing follow across a handle change.
  Future<(Room,Json)?> _studio(Room room,{bool canonical=false}) async {
    if (room.id.source != id || !valid(room.id.value)) {
      throw const Failure(Problem.malformed,'BIGO 房间号无效');
    }
    final profile=_profileVersion;
    void checkProfile() {
      if (_profileVersion!=profile) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    }
    late final Json raw;
    try {
      final guest=await _guest();
      checkProfile();
      raw=await _call('studio/getInternalStudioInfo',{
        'siteId':room.id.value,'verify':'','token':guest,
      },post:true);
    } finally {
      checkProfile();
    }
    final login = _flag(raw['needLogin']);
    if (raw['clientBigoId']==null && raw['uid']==null) {
      if (login==true) throw const Failure(Problem.login,'BIGO 要求登录');
      return null;
    }
    final code = _str(raw['clientBigoId']), account = _str(raw['uid']);
    final known = room.userId.isNotEmpty;
    final alias = BigoAddress.owner(room.id.value);
    if (!valid(code) || !BigoAddress.owner(account) ||
        (known && room.userId!=account) ||
        (!known && !alias && code.toLowerCase()!=room.id.value.toLowerCase())) {
      throw const Failure(Problem.malformed,'BIGO 主播信息不匹配');
    }
    final siteId = RoomId(id,code);
    final requiresLogin = login==true;
    final password = raw['passRoom']==null ? false : _flag(raw['passRoom']);
    final paid = raw['isPaidShow']=='' ? false : _flag(raw['isPaidShow']);
    final alive = _hostState(raw['alive']);
    if (login==null || !requiresLogin &&
        (paid==null || password==null || alive==Broadcast.unknown)) {
      throw const Failure(Problem.malformed,'BIGO 直播状态不明确');
    }
    final access = requiresLogin ? ListingNotice.restricted :
        paid==true ? ListingNotice.paid : password==true ? ListingNotice.password : null;
    final state = requiresLogin || access!=null && alive!=Broadcast.live
        ? Broadcast.unknown : alive;
    final occurrence = _occurrenceNumber(raw['roomId']);
    if (access==null && alive==Broadcast.live && occurrence.isEmpty &&
        !const {'','0'}.contains(_str(raw['roomId']))) {
      throw const Failure(Problem.malformed,'BIGO 场次编号无效');
    }
    final name = _firstLabel([raw['nick_name'],if (!room.lookupHint) room.name,code]);
    final avatar = _picture(raw['avatar']) ?? room.avatar;
    final note = switch (access) {
      ListingNotice.restricted => '本场需要在 BIGO 登录后观看',
      ListingNotice.password => '本场设置了观看口令',
      ListingNotice.paid => '本场为付费直播',
      _ => '直播间的在线人数随弹幕更新',
    };
    final current = Room(canonical ? siteId : room.id,name:name,link:siteId.publicPage,
        title:_firstLabel([raw['roomTopic'],if (!room.lookupHint) room.title,name]),
        userId:account,areaId:_section.code,group:_firstLabel([raw['gameTitle'],_section.label]),
        listingNotice:access,status:state,avatar:avatar,
        cover:_picture(raw['snapshot']) ?? avatar ?? room.cover,
        facts:LiveRoomFacts(channel:code,notice:note),
        broadcastId:state==Broadcast.live && access==null ? occurrence : '');
    // Unavailable studios are still useful for status and search, but no
    // media or chat payload can leave this branch.
    return (current,access==null && state==Broadcast.live ? raw : const <String,Object?>{});
  }

  static bool? _flag(Object? raw) => switch (raw) {
    false || 0 || '0' => false,
    true || 1 || '1' => true,
    _ => null,
  };

  @override
  Future<Room> status(Room room) async => (await _inspect(room)).$1;
  Future<(Room,Json)> publicShow(Room room) async {
    final (current,raw) = await _inspect(room);
    if (current.listingNotice==ListingNotice.restricted) {
      throw Failure(Problem.login,'BIGO 要求登录',roomDetails:current);
    }
    if (current.listingNotice!=null) {
      throw Failure(Problem.unsupported,'此场次需要密码、门票或额外观看资格',roomDetails:current);
    }
    if (current.status!=Broadcast.live || raw.isEmpty) {
      throw Failure(Problem.offline,'主播未开播',roomDetails:current);
    }
    return (current,raw);
  }
  // A playback and a recording started together must not coalesce into
  // the same pending request or receive the same scoped playlist.
  @override
  Future<StreamInfo> resolve(Room room)=>detail(room);

  @override
  Future<StreamInfo> detail(Room room) async {
    final (current,raw)=await publicShow(room);
    final value = raw['hls_src'];
    final uri=value is String && value.length<=16384?Uri.tryParse(value.trim()):null;
    if (uri==null || uri.scheme!='https' || uri.userInfo.isNotEmpty || uri.hasFragment ||
        !ProxyEndpoint.external(uri) || !uri.path.toLowerCase().endsWith('.m3u8')) {
      throw Failure(Problem.unavailable,'BIGO 暂未提供公开播放线路',roomDetails:current);
    }
    final relay=_relay;
    if (relay==null) throw const Failure(Problem.unsupported,'当前环境未接入 BIGO 媒体服务');
    // The public CDN can use a non-default HTTPS port. Keep the exact
    // origin supplied by the studio, including that port, for relative TS.
    final origin=uri.origin;
    bool accepts(Uri target)=>target.scheme=='https' && target.userInfo.isEmpty &&
        target.host.isNotEmpty && !target.hasFragment && target.origin==origin &&
        target.toString().length<=16384;
    final mediaHeaders=<String,String>{...headers,'Origin':'https://'+home};
    final playlist=await relay.open(uri,accepts:accepts,headers:(_)=>mediaHeaders,
        packets:const _BigoPackets());
    return StreamInfo(current,[Line(playlist.entry,quality:'直播自动',qualityId:'live',
        routeId:uri.host,formatId:'hls',label:'hls',lease:_BigoDelivery(playlist))]);
  }
}
