part of 'astra_providers.dart';

/// NetEase's form uses two CBC layers and the web application's public
/// RSA modulus. Generate a fresh content key per POST. No user credentials.
class LookLive extends _DirectorySite implements AreaSource {
  @override
  Set<Capability> get capabilities => {...super.capabilities,Capability.categories,Capability.chat};
  @override
  Future<Map<String,String>> categories() async => const {'video':'视频','audio':'语音'};
  @override
  Future<List<Room>> area(String area,int page) => _list(page,audio:area == 'audio');

  LookLive(Transport web) : super(web, 'looklive', 'LOOK 直播', 'look.163.com');
  static final _publicKey = BigInt.parse(
    'e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b72515'
    '2b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280104e0312ec'
    'bda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932575cce10b424d8'
    '13cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7',
    radix:16);
  static final _cipher = AesCbc.with128bits(macAlgorithm: MacAlgorithm.empty);
  static final _random = Random.secure();

  @override
  bool valid(String value) => RegExp(r'^[1-9]\d{1,17}$').hasMatch(value);

  @override
  String? pathId(Uri uri) {
    if (uri.host != home || !RegExp(r'^/live/?$', caseSensitive:false).hasMatch(uri.path)) return null;
    return uri.queryParametersAll['id']?.singleOrNull;
  }

  Future<String> _encode(String body, List<int> key) async {
    final box = await _cipher.encrypt(utf8.encode(body),
        secretKey: SecretKey(key), nonce: ascii.encode('0102030405060708'));
    return base64Encode(box.cipherText);
  }

  Future<Json> _post(String route, Json payload) async {
    const symbols = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final key = List<int>.generate(16, (_) => symbols.codeUnitAt(_random.nextInt(symbols.length)));
    var word = BigInt.zero;
    for (final byte in key.reversed) {
      word = (word << 8) | BigInt.from(byte);
    }
    final stage = await _encode(jsonEncode(payload), ascii.encode('0CoJUm6Qyw8W8jud'));
    final body = await http.read(Uri.https(home, '/weapi/livestream/' + route),
      headers: {...headers,'Origin':'https://' + home},
      form: {
        'params': await _encode(stage, key),
        'encSecKey': word.modPow(BigInt.from(65537), _publicKey).toRadixString(16).padLeft(256,'0'),
      });
    final root = _map(jsonDecode(body));
    if (_number(root['code']) == 424) throw const Failure(Problem.unsupported, '本场仅限 LOOK 客户端观看');
    if (_number(root['code']) != 200 || root['data'] is! Json) {
      throw const Failure(Problem.unavailable, 'LOOK 暂未返回房间信息');
    }
    return _map(root['data']);
  }

  Future<List<Room>> _list(int page, {required bool audio}) async {
    final list = await _post(audio ? 'listen/homepage/recommend/list' : 'homepage/recommend',
        {'offset': 20 * (page - 1), 'limit': 20});
    final result = <Room>[];
    for (final item in _rows(list['itemList'])) {
      final live = _map(item['liveData']), user = _map(live['userInfo']);
      final key = _str(user['liveRoomNo']);
      if (_number(item['type']) != 1 || !valid(key) || _number(live['liveType']) != (audio ? 2 : 1)) continue;
      result.add(Room(RoomId(id, key), name: _firstLabel([user['nickname'],key]),
        title: _str(live['liveTitle']), userId: _str(user['userId']),
        cover: _webUrl(live['liveCoverUrl']), avatar: _webUrl(user['avatarUrl']),
        group: audio ? '语音' : '视频', status: Broadcast.live));
    }
    return result;
  }

  @override
  Future<List<Room>> directory(int page) async {
    final results = <Room>[];
    Object? problem;
    for (final voice in [false,true]) {
      try {
        results.addAll(await _list(page, audio: voice));
      } catch (error) {
        problem = error;
      }
    }
    if (results.isEmpty && problem != null) throw problem;
    return results;
  }

  Future<(Room, Json)> _inspect(Room room) async {
    final raw = await _post('room/get/v3', {'liveRoomNo': room.id.value});
    final user = _map(raw['anchor']), info = _map(raw['roomInfo']);
    if (_str(user['liveRoomNo']) != room.id.value || info.isEmpty) {
      throw const Failure(Problem.malformed, 'LOOK 返回的房间不匹配');
    }
    final state = switch (_str(raw['liveStatus'])) {
      '1' => Broadcast.live,
      '-1' || '-2' || '0' => Broadcast.offline,
      _ => Broadcast.unknown,
    };
    final result = Room(room.id, name: _firstLabel([user['nickName'],room.name]),
      userId: _str(user['userId']), title: _str(info['title']),
      avatar: _webUrl(user['avatarUrl']), cover: _webUrl(info['liveCoverUrl']),
      group: _number(info['liveType']) == 2 ? '语音' : '视频', status: state,
      started: state == Broadcast.live ? _time(info['startTime']) : null);
    return (result, raw);
  }

  @override
  Future<Room> status(Room room) async => (await _inspect(room)).$1;

  Future<(Room,Json)> publicShow(Room room) async {
    final (profile, raw) = await _inspect(room);
    if (profile.status == Broadcast.offline) throw const Failure(Problem.offline, '主播未开播');
    if (profile.status != Broadcast.live) throw const Failure(Problem.unavailable, '当前场次未开放');
    final fee = _map(raw['feeInfo'])['fee'];
    if (fee == true || _number(fee) > 0) throw const Failure(Problem.login, '请在 LOOK 核对门票');
    return (profile,raw);
  }
  @override
  Future<StreamInfo> detail(Room room) async {
    final (profile,raw) = await publicShow(room);
    final info = _map(raw['roomInfo']), urls = _map(info['liveUrl']);
    final lines = <Line>[];
    for (final key in ['hlsPullUrl','httpPullUrl']) {
      final media = _webUrl(urls[key]);
      if (media == null || !RegExp(r'^[a-z\d-]+\.live\.126\.net$').hasMatch(media.host) ||
          !RegExp(r'^/live/[a-f\d]{32}(?:/playlist\.m3u8|\.flv)$').hasMatch(media.path) || media.hasPort) continue;
      lines.add(Line(media.replace(scheme:'https'), quality:'原始',
        label:media.path.endsWith('.flv') ? 'flv' : 'hls', audioOnly:profile.group == '语音',
        headers:{...headers, 'Origin':'https://' + home,
          'Referer':Uri.https(home,'/live',{'id':room.id.value}).toString()}));
    }
    if (lines.isEmpty && _number(info['liveStreamType']) == 50) {
      throw const Failure(Problem.unsupported, '本场仅限 LOOK 客户端观看');
    }
    return StreamInfo(profile,lines);
  }
}
