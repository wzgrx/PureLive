part of 'astra_providers.dart';

class Bigo extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  Bigo(Transport web) : super(web,'bigo','BIGO LIVE','www.bigo.tv');
  static const _api = 'ta.bigo.tv';
  static final _random = Random.secure();
  static final _cbc = AesCbc.with256bits(macAlgorithm:MacAlgorithm.empty);
  List<Room> _snapshot = [];
  DateTime? _loaded;
  @override
  bool valid(String value) => RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}$').hasMatch(value) &&
      !const {'about','download','index','live','login','search','signup'}.contains(value.toLowerCase());
  @override
  String? pathId(Uri uri) {
    if (!_atHost(uri.host,'bigo.tv')) return null;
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
    if (_loaded != null && DateTime.now().difference(_loaded!) < const Duration(minutes:1)) return _snapshot;
    final reply = await _call('OInterfaceWeb/vedioList/72',
      {'tabType':'00','fetchNum':'10','lang':'en','countryCode':'US'});
    if (_str(reply['resCode']) != '0' || reply['data'] is! List) {
      throw const Failure(Problem.unavailable,'未取得 BIGO 公开推荐');
    }
    final rooms = <RoomId,Room>{};
    for (final raw in _rows(reply['data']).take(500)) {
      final code = _str(raw['bigo_id']);
      if (!valid(code)) continue;
      final locked=raw['is_locked']==true || _str(raw['is_locked'])=='1';
      final key = RoomId(id,code);
      rooms[key] = Room(key, name:_firstLabel([raw['nick_name'],code]),
        listingNotice:locked?ListingNotice.password:null,
        title:_str(raw['room_topic']),userId:_str(raw['owner']),cover:_webUrl(raw['cover_m']),
        status:Broadcast.live,started:_time(raw['time_stamp']));
    }
    _loaded = DateTime.now();
    return _snapshot = rooms.values.toList();
  }

  @override
  Future<List<Room>> directory(int page) async => (await _list()).skip(20*(page-1)).take(20).toList();

  @override
  Future<List<Room>> search(String text,int page) async {
    final direct = recognize(text);
    if (direct != null) return page == 1 ? [direct] : [];
    final lower = text.toLowerCase();
    final results = (await _list()).where((r) =>
        [r.name,r.title,r.id.value].any((s) => s.toLowerCase().contains(lower))).toList();
    if (valid(text) && !results.any((r) => r.id.value.toLowerCase() == lower)) results.insert(0,stub(text));
    return results.skip(20*(page-1)).take(20).toList();
  }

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
      throw const Failure(Problem.login,'BIGO 未开放访客会话');
    }
    return value;
  }

  Future<(Room,Json)> _inspect(Room room) async {
    final raw = await _call('studio/getInternalStudioInfo',{
      'siteId':room.id.value,'verify':'','token':await _guest(),
    },post:true);
    if ([true,'1',1].contains(raw['needLogin'])) throw const Failure(Problem.login,'BIGO 要求登录');
    final code = _str(raw['clientBigoId']), account = _str(raw['uid']);
    if (!valid(code) || (code.toLowerCase() != room.id.value.toLowerCase() && room.id.value != account)) {
      throw const Failure(Problem.malformed,'BIGO 主播信息不匹配');
    }
    final live = _str(raw['alive']);
    final locked = [true,'1',1].contains(raw['passRoom']) || _str(raw['isPaidShow']) == '1';
    final state = live == '1' ? Broadcast.live : live == '0' && !locked ? Broadcast.offline : Broadcast.unknown;
    return (Room(room.id,name:_firstLabel([raw['nick_name'],room.name]),
        title:_firstLabel([raw['roomTopic'],room.title]),userId:account,group:_str(raw['gameTitle']),
        avatar:_webUrl(raw['avatar']),cover:_webUrl(raw['snapshot']) ?? room.cover,status:state),raw);
  }

  @override
  Future<Room> status(Room room) async => (await _inspect(room)).$1;
  Future<(Room,Json)> publicShow(Room room) async {
    final (current,raw) = await _inspect(room);
    if (current.status == Broadcast.offline) throw const Failure(Problem.offline,'主播未开播');
    if (current.status != Broadcast.live || ![false,'0',0].contains(raw['passRoom']) ||
        !['0',''].contains(_str(raw['isPaidShow']))) {
      throw const Failure(Problem.unsupported,'此场次需要密码、门票或额外观看资格');
    }
    return (current,raw);
  }
  @override
  Future<StreamInfo> detail(Room room) async {
    final (current,raw) = await publicShow(room);
    final uri = _webUrl(raw['hls_src']);
    if (uri == null || uri.scheme != 'https' || !uri.path.endsWith('.m3u8')) {
      throw const Failure(Problem.unavailable,'BIGO 暂未提供公开播放线路');
    }
    return StreamInfo(current,[Line(uri,quality:'自动',label:'hls',headers:headers)]);
  }
}
