part of 'astra_providers.dart';

class Showroom extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  Showroom(Transport web)
    : super(web, 'showroom', 'SHOWROOM', 'www.showroom-live.com');
  @override
  String? pathId(Uri uri) {
    if (![home, 'showroom-live.com'].contains(uri.host)) return null;
    if (uri.path.startsWith('/r/')) return uri.pathSegments.elementAtOrNull(1);
    return uri.queryParameters['room_id'] ??
        (uri.pathSegments.length == 1 ? uri.pathSegments.first : null);
  }

  @override
  Future<List<Room>> directory(int page) async {
    if (page > 1) return [];
    final results = <Room>[];
    final reply = await data(home, '/api/live/onlives');
    for (final category in _rows(reply['onlives'])) {
      for (final v in _rows(category['lives'])) {
        if (_number(v['room_id']) < 1 || _number(v['premium_room_type']) > 0)
          continue;
        results.add(
          Room(
            RoomId(id, _str(v['room_id'])),
            name: _str(v['main_name']),
            title: _str(v['liver_theme_title'] ?? v['telop'] ?? v['main_name']),
            avatar: _webUrl(v['image_square']),
            cover: _webUrl(v['image']),
            group: _str(v['genre_name']),
            started: _time(v['started_at']),
            status: Broadcast.live,
          ),
        );
      }
    }
    return results;
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    var number = room.id.value;
    if (_number(number) <= 0) {
      final r = await data(home, '/api/room/status', {'room_url_key': number});
      number = _str(r['room_id']);
      if (_number(number) <= 0)
        throw const Failure(Problem.unavailable, '房间地址已失效');
    }
    final response = await data(home, '/api/live/streaming_url', {
      'room_id': number,
      'abr_available': '1',
    });
    final lines = <Line>[];
    for (final v in _rows(response['streaming_url_list'])) {
      if (!['hls', 'hls_all'].contains(v['type'])) continue;
      add(lines, v['url'], label: 'hls', name: _str(v['label']));
    }
    if (response['streaming_url_list'] is List &&
        (response['streaming_url_list'] as List).isEmpty)
      throw const Failure(Problem.offline, '主播未开播');
    return StreamInfo(room, lines);
  }
}

class Chzzk extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  Chzzk(Transport web) : super(web, 'chzzk', 'CHZZK', 'chzzk.naver.com');
  static const api = 'api.chzzk.naver.com';
  @override
  bool valid(String value) => RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(value);
  @override
  String? pathId(Uri uri) => uri.host == home
      ? (uri.pathSegments.firstOrNull == 'live'
            ? uri.pathSegments.elementAtOrNull(1)
            : uri.pathSegments.firstOrNull)
      : null;
  Room card(Json row) {
    final channel = _map(row['channel']);
    return Room(
      RoomId(id, _str(channel['channelId'])),
      name: _str(channel['channelName']),
      title: _str(row['liveTitle']),
      group: _str(row['liveCategoryValue']),
      cover:
          _webUrl(_str(row['liveImageUrl']).replaceAll('{type}', '480')) ??
          _webUrl(row['defaultThumbnailImageUrl']),
      avatar: _webUrl(channel['channelImageUrl']),
      status: Broadcast.live,
      started: _time(_str(row['openDate']).replaceFirst(' ', 'T') + '+09:00'),
    );
  }

  final _pages = <int, Map<String, String>>{1: {}};
  @override
  Future<List<Room>> directory(int page) async {
    if (!_pages.containsKey(page)) return [];
    final raw = await data(api, '/service/v1/lives', {
      'size': '30',
      ..._pages[page]!,
    });
    final body = _map(raw['content']);
    final next = _map(_map(body['page'])['next']);
    if (next.isNotEmpty)
      _pages[page + 1] = {for (final v in next.entries) v.key: _str(v.value)};
    return [
      for (final r in _rows(body['data']))
        if (r['adult'] != true && valid(_str(_map(r['channel'])['channelId'])))
          card(r),
    ];
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final result = await data(
      api,
      '/service/v3.1/channels/' + room.id.value + '/live-detail',
    );
    final info = _map(result['content']);
    if (info['status'] == 'CLOSE')
      throw const Failure(Problem.offline, '主播已下播');
    if (info['adult'] == true || info['livePlaybackJson'] is! String)
      throw const Failure(Problem.login, '请先在平台确认观看权限');
    final media = _map(jsonDecode(info['livePlaybackJson'] as String));
    final lines = <Line>[];
    for (final v in _rows(media['media'])) {
      if (v['protocol'] == 'HLS')
        add(lines, v['path'], label: 'hls', name: _str(v['mediaId']));
    }
    final resultCard = card(info);
    if (resultCard.id != room.id)
      throw const Failure(Problem.unavailable, '频道不匹配');
    return StreamInfo(resultCard, lines);
  }
}

class Picarto extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  Picarto(Transport web) : super(web, 'picarto', 'Picarto', 'picarto.tv');
  @override
  String? pathId(Uri uri) => [home, 'www.picarto.tv'].contains(uri.host)
      ? uri.pathSegments.firstOrNull
      : null;
  @override
  bool valid(String value) => RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(value);
  @override
  Future<List<Room>> directory(int page) async {
    if (page > 1) return [];
    final response = await http.read(
      Uri.https('api.picarto.tv', '/api/v1/online', {
        'adult': 'false',
        'gaming': 'true',
      }),
      headers: headers,
    );
    return [
      for (final r in _rows(jsonDecode(response)))
        if (r['adult'] != true && valid(_str(r['name'])))
          Room(
            RoomId(id, _str(r['name'])),
            name: _str(r['name']),
            title: _str(r['title']),
            avatar: _webUrl(r['avatar']),
            cover: _webUrl(_map(r['thumbnails'])['web']),online:Room.count(r['viewers']),
            status: Broadcast.live,
          ),
    ];
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final dataJson = await data(
      'ptvintern.picarto.tv',
      '/api/channel/detail/' + room.id.value,
    );
    final info = _map(dataJson['channel']);
    if (info['online'] == false) throw const Failure(Problem.offline, '主播已下播');
    if (info['private'] != false || info['adult'] == true)
      throw const Failure(Problem.login, '请在平台确认观看条件');
    if (_str(info['name']).toLowerCase() != room.id.value.toLowerCase())
      throw const Failure(Problem.malformed, '频道未匹配');
    final edge = _str(_map(dataJson['getLoadBalancerUrl'])['origin']);
    final streams = _rows(_map(dataJson['getMultiStreams'])['streams']);
    final own = streams.where((v) => v['channelId'] == info['id']).toList();
    final key = _str(own.singleOrNull?['stream_name']);
    if (!RegExp(r'^[a-z0-9-]{1,63}$').hasMatch(edge) ||
        !RegExp(r'^[A-Za-z0-9_+-]{1,150}$').hasMatch(key))
      throw const Failure(Problem.unavailable, '未获取到公开分流地址');
    return StreamInfo(room, [
      Line(
        Uri.https(edge + '.picarto.tv', '/stream/hls/' + key + '/index.m3u8'),
        headers: headers,
        label: 'hls',
        quality: '自动',
      ),
    ]);
  }
}
