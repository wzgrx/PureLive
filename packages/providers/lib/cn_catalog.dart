part of 'astra_providers.dart';

String _firstLabel(Iterable<Object?> options) =>
    options.map(_str).where((s) => s.isNotEmpty).firstOrNull ?? '';

bool _atHost(String host, String base) => host == base || host.endsWith('.' + base);

/// JD identifies a broadcast, not a shop. Keep a distinct list snapshot
/// and cursor for each refresh so delayed pages cannot advance a newer feed.
class JdLive extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  JdLive(Transport web) : super(web, 'jdlive', '京东直播', 'lives.jd.com');
  final _pages = <int, int>{};
  int _stamp = 0;

  @override
  bool valid(String value) => RegExp(r'^[1-9]\d{4,17}$').hasMatch(value);

  @override
  String? pathId(Uri uri) => uri.host == home
      ? RegExp(r'^/?(\d+)(?:/(?:live|notice|closed|replay))?(?:\?.*)?$')
          .firstMatch(uri.fragment)?[1]
      : null;

  Broadcast _state(Object? value) => switch (_str(value)) {
    '1' => Broadcast.live,
    '3' => Broadcast.replay,
    '0' || '2' => Broadcast.offline,
    _ => Broadcast.unknown,
  };

  Future<Json> _api(String action, Json body) async {
    final now = DateTime.now().millisecondsSinceEpoch.toString();
    final json = await data('api.m.jd.com', '/api', {
      'appid': 'h5-live', 'functionId': action,
      if (body.containsKey('page')) 'v': now else 't': now,
      'body': jsonEncode(body),
    });
    if (_str(json['code']) != '0' || _str(json['subCode']) != '0') {
      throw const Failure(Problem.unavailable, '京东直播暂未返回场次');
    }
    return _map(json['data']);
  }

  @override
  Future<List<Room>> directory(int page) async {
    if (page == 1) {
      _pages..clear()..[1] = 0;
      _stamp = max(_stamp + 1, DateTime.now().millisecondsSinceEpoch);
    }
    final seen = _pages[page];
    if (seen == null) return [];
    final stamp = _stamp;
    final reply = await _api('liveListWithTabToM', {
      'tabId': 1, 'currentCount': seen.toString(), 'page': page, 'timestamp': stamp,
    });
    final after = _number(reply['currentCount']);
    if (_stamp == stamp && after > seen) _pages[page + 1] = after;
    final list = <Room>[];
    for (final row in _rows(reply['list'])) {
      if (_number(row['templateType']) != 1) continue;
      final card = _map(row['data']);
      final key = _str(card['id']);
      if (!valid(key) || key != _str(card['liveId'] ?? key)) continue;
      list.add(Room(RoomId(id, key),
        name: _firstLabel([card['userName'], key]), title: _str(card['title']),
        avatar: _webUrl(card['userPic']), cover: _webUrl(card['indexImage']),
        status: _state(card['status']), userId: _str(card['authorId'])));
    }
    return list;
  }

  Future<(Room, Json)> _inspect(Room room) async {
    final raw = await _api('getImmediatePlayToM', {'liveId': room.id.value});
    if (_str(raw['liveId']) != room.id.value) {
      throw const Failure(Problem.malformed, '返回的京东场次不一致');
    }
    return (Room.read({
      ...room.toJson(), 'broadcast': _state(raw['status']).name,
      if (room.cover == null) 'cover': _webUrl(raw['blurredImg'])?.toString(),
    }), raw);
  }

  @override
  Future<Room> status(Room room) async => (await _inspect(room)).$1;

  @override
  Future<StreamInfo> detail(Room room) async {
    final (show, raw) = await _inspect(room);
    if (_number(raw['secret']) == 1) {
      throw const Failure(Problem.unsupported, '此场次仅限京东客户端观看');
    }
    if (show.status == Broadcast.offline) throw const Failure(Problem.offline, '当前场次未开播');
    if (show.status == Broadcast.unknown) throw const Failure(Problem.unavailable, '场次暂停或状态未知');
    final lines = <Line>[];
    String? key;
    for (final field in ['h5VideoUrl', 'videoUrl', 'pcVideoUrl']) {
      final link = _webUrl(raw[field]);
      if (link == null || link.scheme != 'https' || link.hasFragment) continue;
      if (show.status == Broadcast.replay) {
        if (_atHost(link.host, '300hu.com') && link.path.endsWith('.m3u8')) {
          add(lines, link, label: 'hls', name: '回放');
        }
        continue;
      }
      if (!_atHost(link.host, 'jdcloud.com') || !link.path.startsWith('/live/')) continue;
      final basename = RegExp(r'^(.+)\.(flv|m3u8)$').firstMatch(link.pathSegments.last);
      if (basename == null || (key != null && key != basename[1])) continue;
      key = basename[1];
      add(lines, link, label: basename[2] == 'flv' ? 'flv' : 'hls');
    }
    return StreamInfo(show, lines);
  }
}

class KugouLive extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  KugouLive(Transport web) : super(web, 'kugoulive', '酷狗直播', 'fanxing.kugou.com');
  static const _api = 'fx1.service.kugou.com';

  @override
  bool valid(String value) => RegExp(r'^[1-9]\d{2,10}$').hasMatch(value);
  @override
  String? pathId(Uri uri) {
    if (![home, 'mfanxing.kugou.com'].contains(uri.host)) return null;
    final path = uri.pathSegments.where((s) => s.isNotEmpty);
    return path.length == 1 && valid(path.first) ? path.first : uri.queryParameters['roomId'];
  }

  Json _content(Json root) {
    if (_str(root['code']) != '0' || root['data'] is! Json) {
      throw const Failure(Problem.unavailable, '酷狗直播未返回有效数据');
    }
    return _map(root['data']);
  }

  @override
  Future<List<Room>> directory(int page) async {
    final feed = _content(await data(_api, '/mfanxing-home/h5/cdn/room/index/list', {
      'page': page.toString(), 'appid': '1010', 'device': 'PureLive-Web',
      'version': '99999', 'platform': '7', 'doubleLiveFirst': '1',
      for (final field in ['pid','kugouId','sysVersion','channel','longitude',
          'latitude','liveTypeFilter','isNew','entranceType','uiMode']) field: '0',
    }));
    final results = <Room>[];
    for (final row in _rows(feed['list'])) {
      final card = row['uiType'] == 'star' ? _map(row['data']) : row;
      final num = _str(card['roomId']);
      if (!valid(num)) continue;
      final state = int.tryParse(_str(card['liveStatus'] ?? card['status'] ?? card['liveType']));
      final live = state != null && state > 0;
      final elapsed = _number(card['livetime']);
      results.add(Room(RoomId(id, num),
        name: _firstLabel([card['nickName'], num]),
        title: _firstLabel([card['label'], card['topicContent'], card['performContent']]),
        avatar: _webUrl(card['userLogo'] ?? card['logo']),
        cover: _webUrl(card['imgPath'] ?? card['imagePath']),
        userId: _str(card['userId']),
        status: live ? Broadcast.live : [0,-1].contains(state) ? Broadcast.offline : Broadcast.unknown,
        started: live && elapsed > 0 && elapsed < 864000
            ? DateTime.now().subtract(Duration(seconds: elapsed)) : null));
    }
    return results;
  }

  @override
  Future<Room> status(Room room) async {
    final raw = _content(await data('service2.fanxing.kugou.com',
        '/roomcen/room/web/cdn/getEnterRoomInfo', {'roomId': room.id.value}));
    final user = _map(raw['normalRoomInfo']);
    if (user.isEmpty || (_str(user['nickName']).isEmpty && _number(user['kugouId']) <= 0) ||
        (user['roomId'] != null && _str(user['roomId']) != room.id.value)) {
      throw const Failure(Problem.malformed, '酷狗房间信息不一致');
    }
    final session = _str(raw['liveSessionId']);
    final key = RegExp(r'^([\da-fA-F]{8})h([\da-fA-F]+)$').firstMatch(session);
    final state = _number(raw['liveType']) == -1 ? Broadcast.offline
        : session.isEmpty ? Broadcast.unknown : Broadcast.live;
    DateTime? started;
    if (state == Broadcast.live && key != null &&
        int.tryParse(key[2]!, radix:16) == _number(user['kugouId'])) {
      started = _time(int.tryParse(key[1]!, radix:16));
      if (started != null && started.isAfter(DateTime.now())) started = null;
    }
    return Room(room.id, name: _firstLabel([user['nickName'], room.name]),
      title: room.title, userId: _str(user['userId']), status: state,
      avatar: _webUrl(user['userLogo']), cover: _webUrl(user['imgPath']), started: started);
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final profile = await status(room);
    if (profile.status == Broadcast.offline) throw const Failure(Problem.offline, '主播未开播');
    final response = await data(_api, '/video/pc/live/pull/mutiline/streamaddr', {
      'std_rid': room.id.value, 'std_plat':'7', 'std_kid':'0', 'streamType':'1-2-4-5-8',
      'ua':'fx-flash', 'targetLiveTypes':'1-5-6', 'version':'1000',
      'supportEncryptMode':'1', 'appid':'1010',
      '_': DateTime.now().millisecondsSinceEpoch.toString(),
    });
    if (_str(response['code']) == '-1') throw const Failure(Problem.login, '请登录酷狗后重试');
    final raw = _content(response);
    if (_str(raw['roomId']) != room.id.value) throw const Failure(Problem.malformed, '酷狗线路与房间不符');
    if (_number(raw['status']) != 1) throw const Failure(Problem.unavailable, '直播线路暂不可用');
    final profiles = [
      for (final row in _rows(raw['lines'])) ..._rows(row['streamProfiles'])
    ]..sort((a,b) => _number(b['rate']).compareTo(_number(a['rate'])));
    final lines = <Line>[];
    for (final profile in profiles) {
      final rate = _number(profile['rate']);
      for (final field in ['httpsHls', 'httpsFlv']) {
        final items = profile[field];
        if (items is! List) continue;
        for (final target in items.take(16)) {
          final uri = _webUrl(target);
          if (uri == null || uri.scheme != 'https' || !_atHost(uri.host, 'liveplay.live.kugou.com') ||
              !uri.path.startsWith('/live/') || !uri.path.endsWith(field == 'httpsHls' ? '.m3u8' : '.flv')) continue;
          add(lines, uri, name: rate > 0 ? '$rate kbps' : '自动',
            label: field == 'httpsHls' ? 'hls' : 'flv',
            codec: switch (_number(profile['codec'])) { 1 => 'avc', 2 => 'hevc', _ => '' });
        }
      }
    }
    return StreamInfo(profile, lines);
  }
}

class SixRooms extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  SixRooms(Transport web) : super(web, 'sixroom', '六间房', 'v.6.cn');
  static const _mobile = '/coop/mobile/index.php';
  static const _common = {'av':'3.1', 'encpass':'', 'logiuid':''};
  static final _uid = RegExp(r'^[1-9]\d{1,12}$');

  @override
  bool valid(String value) => RegExp(r'^[1-9]\d{1,11}$').hasMatch(value);
  @override
  String? pathId(Uri uri) {
    if (![home, 'm.6.cn'].contains(uri.host)) return null;
    return switch (uri.pathSegments.where((s) => s.isNotEmpty).toList()) {
      [final id] || ['profile', final id] => id,
      _ => null,
    };
  }

  Json _checked(Json root) {
    if (root['flag'] != '001') throw const Failure(Problem.unavailable, '六间房暂未开放该内容');
    return _map(root['content']);
  }

  @override
  Future<List<Room>> directory(int page) async {
    final result = _checked(await data(home, _mobile, {
      ..._common, 'padapi':'coop-mobile-getlivelistnew.php',
      'isnew':'1', 'size':'30', 'p':page.toString(), 'type':'special',
    }));
    final rooms = <Room>[];
    for (final card in _rows(result['special'])) {
      final rid = _str(card['rid']), uid = _str(card['uid']);
      if (!valid(rid) || !_uid.hasMatch(uid)) continue;
      rooms.add(Room(RoomId(id, rid), userId: uid,
        name: _firstLabel([card['username'], card['alias'], rid]),
        title: _firstLabel([card['livetitle'], card['userMood']]),
        avatar: _webUrl(card['picuser']), group: _str(card['anchor_area']),
        cover: _webUrl(card['pospic'] ?? card['pic'] ?? card['pospic_sp']),
        started: _time(card['realstarttime']), status: Broadcast.live));
    }
    return rooms;
  }

  Future<String> _account(Room room) async {
    if (_uid.hasMatch(room.userId)) return room.userId;
    final html = await http.read(Uri.https(home, '/' + room.id.value), headers: headers);
    final pattern = RegExp(r'''\brid\s*:\s*["'](\d+)["']\s*,\s*roomid\s*:\s*["']?(\d+)''');
    for (final tag in pattern.allMatches(html)) {
      if (tag[2] == room.id.value && _uid.hasMatch(tag[1]!)) return tag[1]!;
    }
    throw const Failure(Problem.unavailable, '未找到六间房主播');
  }

  Future<(Room, String)> _inspect(Room room) async {
    final uid = await _account(room);
    final response = await http.read(
      Uri.https(home, _mobile, {'padapi':'coop-mobile-inroom.php'}),
      headers: headers, form: {..._common, 'ruid':uid, 'rid':'', 'project':'v6iphone', 'rate':'1'});
    final content = _checked(_map(jsonDecode(response)));
    final owner = _map(content['roominfo']), live = _map(content['liveinfo']);
    final params = _map(content['roomParamInfo']);
    if (room.id.value != _str(owner['rid']) || uid != _str(owner['id'] ?? params['uid']) ||
        content['liveinfo'] is! Json) {
      throw const Failure(Problem.malformed, '主播与直播间不一致');
    }
    if ([true,1,'1','true'].contains(content['isPriveRoom']) ||
        _str(_map(content['blackScreenInfo'])['msg']).isNotEmpty) {
      throw const Failure(Problem.unsupported, '当前场次未开放观看');
    }
    final show = _str(live['id']), key = _str(live['flvtitle']);
    final on = show.isNotEmpty && key.isNotEmpty;
    if (on && (!_uid.hasMatch(show) || !['v$uid-$show','v$uid-$show-many'].contains(key))) {
      throw const Failure(Problem.malformed, '六间房直播线路不匹配');
    }
    return (Room(room.id, userId: uid,
      name: _firstLabel([owner['alias'], room.name]),
      title: _firstLabel([live['title'], owner['userMood'], room.title]),
      avatar: _webUrl(owner['headPicUrl'] ?? owner['picuser']) ?? room.avatar,
      cover: _webUrl(live['spredPic'] ?? live['pospic'] ?? live['pic']) ?? room.cover,
      group: _str(owner['anchor_area'] ?? owner['rtypename']),
      started: on ? _time(live['starttime']) : null,
      status: on ? Broadcast.live : Broadcast.offline), on ? key : '');
  }

  @override
  Future<Room> status(Room room) async => (await _inspect(room)).$1;
  @override
  Future<StreamInfo> detail(Room room) async {
    final (info, key) = await _inspect(room);
    if (key.isEmpty) throw const Failure(Problem.offline, '主播未开播');
    final target = Uri.https('wlive.6rooms.com', '/httpflv/$key.flv');
    return StreamInfo(info, [Line(target, quality: '原始', label:'flv',
      headers: {...headers, 'Referer':'https://' + home + '/' + room.id.value})]);
  }
}
