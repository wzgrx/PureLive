part of 'astra_providers.dart';

class Kuaishou extends _DirectorySite with _HostDirectory implements AreaSource {
  Kuaishou(Transport web) : super(web, 'kuaishou', '快手', 'live.kuaishou.com');
  @override
  Set<Capability> get capabilities => {...super.capabilities,Capability.chat,Capability.categories};
  static const _parents = ['热门','网游','单机','手游','棋牌','娱乐','综合','文化'];
  final _pages = <String,Map<int,String>>{};

  @override
  Future<Map<String,String>> categories() async {
    Future<Map<String,String>> load(int index) async {
      final areas = <String,String>{};
      for (int page = 1; page <= 24; page++) {
        final raw = await data(home,'/live_api/category/data',{
          'type':(index+1).toString(),'page':page.toString(),'size':'30',
        });
        final body = _map(raw['data']);
        final count = areas.length;
        for (final item in _rows(body['list'])) {
          final code = _str(item['id']), label = _str(item['name']);
          if (!valid(code) || label.isEmpty) continue;
          areas[code] = _parents[index] + ' · ' + label;
        }
        if (count == areas.length || ![true,1,'1'].contains(body['hasMore'])) break;
      }
      return areas;
    }
    final result = <String,String>{};
    for (int start = 0; start < _parents.length; start += 2) {
      final groups = await Future.wait([load(start),load(start+1)]);
      for (final group in groups) {
        for (final item in group.entries) {
          result.putIfAbsent(item.key,() => item.value);
        }
      }
    }
    return result;
  }

  @override
  Future<List<Room>> area(String area, int page) async {
    if (!valid(area)) throw const Failure(Problem.malformed,'快手分区编号无效');
    if (page == 1) {
      _pages.remove(area);
      if (_pages.length >= 64) _pages.remove(_pages.keys.first);
      _pages[area] = {1:''};
    }
    final pages = _pages[area];
    if (pages == null || !pages.containsKey(page)) return [];
    final cursor = pages[page]!, board = area.length < 7 ? 'gameboard' : 'non-gameboard';
    final raw = await data(home,'/live_api/$board/list',{
      'filterType':'0','pageSize':'20','gameId':area,'page':page.toString(),
      if (cursor.isNotEmpty) 'cursor':cursor,
    });
    final body = _map(raw['data']);
    final result = <Room>[];
    for (final item in _rows(body['list'])) {
      final author = _map(item['author']), key = _str(author['id']);
      if (!valid(key)) continue;
      final room = _card(item,author,item,key);
      _shows.update(room.id,_str(item['id']));
      remember(room,qualities(item['playUrls']));
      result.add(room);
    }
    final next = _str(body['cursor']);
    if (result.isNotEmpty && [1,'1',true].contains(body['hasMore']) && next.length < 4096 &&
        (board == 'gameboard' || next.isNotEmpty && next != cursor)) {
      pages[page+1] = next;
    }
    return result;
  }

  final _shows = _Broadcasts();

  Future<String> broadcast(RoomId id) async {
    if (id.source != this.id || !valid(id.value)) throw const Failure(Problem.malformed,'快手房号无效');
    if (_shows.recent(id) == null) await resolve(stub(id.value));
    return _shows.recent(id) ?? (throw const Failure(Problem.unavailable,'未取得当前直播场次'));
  }

  @override
  Future<List<Room>> search(String text,int page) async {
    final direct = recognize(text);
    if (direct != null) return page == 1 ? [direct] : [];
    final query = Uri.encodeQueryComponent(text);
    final response = await http.read(
      Uri.parse('https://$home/live_api/search/author?keyword=$query&page=$page&lssid='),
      headers:{...headers,'Referer':'https://$home/search?keyword=$query'});
    final root = _map(jsonDecode(response));
    final body = _map(root['data']);
    if (body['list'] is! List && _str(body['result']) != '1') {
      throw const Failure(Problem.unavailable,'快手未返回主播搜索结果');
    }
    final results = <Room>[];
    for (final item in _rows(body['list'])) {
      final code = _str(item['id']);
      if (!valid(code) || _map(item['bannedStatus'])['banned'] == true) continue;
      final name = _firstLabel([item['name'],code]), avatar = _webUrl(item['avatar']);
      results.add(Room(RoomId(id,code),name:name,title:name,userId:code,avatar:avatar,cover:avatar,
        status:switch (item['living']) { true || 1 => Broadcast.live, false || 0 => Broadcast.offline, _ => Broadcast.unknown }));
    }
    return results;
  }
  @override
  String? pathId(Uri uri) {
    if (![home, 'live.kuaishou.cn'].contains(uri.host) ||
        uri.pathSegments.firstOrNull != 'u')
      return null;
    return uri.pathSegments.elementAtOrNull(1);
  }

  List<Line> qualities(Object? raw) {
    final lines = <Line>[];
    final values = raw is Json ? [raw] : _rows(raw);
    final ranked = <(int, String, Json)>[];
    for (final v in values) {
      for (final key in ['', 'h264', 'avc', 'hevc', 'h265']) {
        final group = key.isEmpty ? v : _map(v[key]);
        final packets = group['adaptationSet'];
        for (final set in packets is Json ? [packets] : _rows(packets)) {
          for (final line in _rows(set['representation'])) {
            if (line['hidden'] == true || line['disabled'] == true) continue;
            ranked.add((_number(line['level'] ?? line['bitrate']), key, line));
          }
        }
      }
    }
    ranked.sort((a,b) => b.$1.compareTo(a.$1));
    final names = <String,Set<int>>{};
    String label(int tier, Json v) => _firstLabel([v['name'],v['shortName'],v['qualityType'],'档位 $tier']);
    for (final (tier,_,row) in ranked) {
      if (_webUrl(row['url']) != null) (names[label(tier,row)] ??= <int>{}).add(tier);
    }
    for (final (tier, codec, value) in ranked) {
      final source = _webUrl(value['url']);
      if (source == null) continue;
      final hevc = codec == 'hevc' || codec == 'h265' ||
          codec.isEmpty && RegExp(r'(hevc|h265)',caseSensitive:false).hasMatch(source.path);
      var name = label(tier,value);
      if ((names[name]?.length ?? 0) > 1) name += ' · $tier';
      if (hevc) name += ' · H.265';
      add(lines, source, name:name, codec:hevc ? 'hevc' : codec,
        label:source.path.endsWith('.m3u8') ? 'hls' : 'flv');
    }
    return lines;
  }

  Room _card(Json info, Json user, Json stream, String code) => Room(
    RoomId(id, code),
    name: _str(user['name']).isEmpty ? code : _str(user['name']),
    title: _str(stream['caption']),
    avatar: _webUrl(user['avatar']),
    cover: _webUrl(stream['poster']),online:Room.count(info['watchingCount']??stream['watchingCount']),
    group: _str(_map(info['gameInfo'])['name']),
    areaId: _str(_map(info['gameInfo'])['id']),
    started: _time(stream['startTime'] ?? stream['statrtTime']),
    status: Broadcast.live,
  );
  @override
  Future<List<Room>> directory(int page) async {
    if (page > 1) return [];
    final response = await data(home, '/live_api/home/list');
    final result = <Room>[];
    for (final block in _rows(_map(response['data'])['list'])) {
      for (final category in _rows(block['gameLiveInfo'])) {
        for (final item in _rows(category['liveInfo'])) {
          final user = _map(item['author']);
          final code = _str(user['id']);
          if (!valid(code)) continue;
          // Recommendations can report living=false even for live items.
          // Require an actual stream identifier and a playable representation.
          final lines = qualities(item['playUrls']);
          if (lines.isEmpty || _str(item['id']).isEmpty) continue;
          final room = _card(item, user, item, code);
          _shows.update(room.id,_str(item['id']));
          remember(room, lines);
          result.add(room);
        }
      }
    }
    return result;
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final page = await http.read(
      Uri.https(home, '/u/' + room.id.value),
      headers: headers,
      maxBytes: 8388608,
    );
    final tag = RegExp(r'window\.__INITIAL_STATE__\s*=\s*\{').firstMatch(page);
    if (tag == null) throw const Failure(Problem.unavailable, '快手未提供直播数据');
    final state = _map(_jsonAt(page, tag.end - 1));
    final list = _rows(_map(state['liveroom'])['playList']);
    if (list.isEmpty) throw const Failure(Problem.unavailable, '快手未提供直播详情');
    final r = list.first;
    if (r['errorType'] != null)
      throw const Failure(Problem.unavailable, '该房间暂不支持访客观看');
    if ([false,0,'0','false'].contains(r['isLiving'])) {
      _shows.clear(room.id);
      throw const Failure(Problem.offline, '主播已下播');
    }
    if (![true,1,'1','true'].contains(r['isLiving'])) throw const Failure(Problem.unavailable,'快手场次状态未知');
    final user = _map(r['author']), streams = _map(r['liveStream']);
    if (user['id'] != null &&
        _str(user['id']).toLowerCase() != room.id.value.toLowerCase())
      throw const Failure(Problem.unavailable, '快手返回的房间不一致');
    _shows.update(room.id,_str(streams['id']));
    return StreamInfo(
      _card(r, user, {...streams,'caption':_firstLabel([streams['caption'],room.title])}, room.id.value),
      qualities(streams['playUrls']),
    );
  }
}

class NeteaseCC extends _DirectorySite implements VariantSource, HostSearch {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  NeteaseCC(Transport web) : super(web, 'cc', '网易 CC', 'cc.163.com');
  @override
  bool valid(String value) => RegExp(r'^[1-9][0-9]{0,17}$').hasMatch(value);
  @override
  String? pathId(Uri uri) {
    if (uri.host == 'ds.163.com' && uri.path.startsWith('/glive'))
      return uri.queryParameters['ccid'];
    if (uri.host == 'h5.cc.163.com' && uri.pathSegments.firstOrNull == 'cc')
      return uri.pathSegments.elementAtOrNull(1);
    return uri.host == home ? uri.pathSegments.firstOrNull : null;
  }

  List<Room> cards(Object? raw) {
    final result = <Room>[];
    for (final row in _rows(raw)) {
      final value = _str(row['ccid'] ?? row['cc_id']);
      if (!valid(value)) continue;
      result.add(
        Room(
          RoomId(id, value),
          name: _str(row['nickname'] ?? row['name'] ?? value),
          online:Room.count(row['vision_visitor']??row['online_num']),
          popularity:Room.count(row['webcc_visitor']??row['hot_score']??row['visitor']??row['total_visitor']),
          title: _str(row['title'] ?? row['live_title']),
          avatar: _webUrl(row['purl'] ?? row['avatar']),
          cover: _webUrl(row['static_cover169'] ?? row['cover']),
          group: _str(row['gamename']),
          status: row['is_live'] == false ? Broadcast.offline : Broadcast.live,
        ),
      );
    }
    return result;
  }

  @override
  Future<List<Room>> directory(int page) async => cards(
    (await data(home, '/api/category/live/', {
      'format': 'json',
      'start': ((page - 1) * 30).toString(),
      'size': '30',
    }))['lives'],
  );
  @override
  Future<List<Room>> search(String text,int page) async =>
      [for(final match in await findHosts(text,page:page)) match.room];

  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async {
    final response=await data(home,'/search/anchor/',{
      'query':query,'page':page.toString(),'size':'30',
    });
    final section=_map(response['webcc_anchor']);
    if(section.isEmpty) throw const Failure(Problem.malformed,'网易 CC 未返回主播列表');
    final hits=<HostMatch>[];
    for(final row in _rows(section['result'])) {
      final key=_str(row['cuteid']);
      if(!valid(key)) continue;
      final portrait=_webUrl(row['portrait'])??_webUrl(row['portraiturl']);
      final live=_str(row['status'])=='1';
      hits.add(HostMatch(Room(RoomId(id,key),
        name:_hostName(row['nickname'],key),title:_hostName(row['title'],''),
        status:live?Broadcast.live:Broadcast.offline,avatar:portrait,
        cover:live?(_webUrl(row['cover'])??_webUrl(row['poster'])??portrait):portrait,
        popularity:live?Room.count(row['hot_score']):null,group:_str(row['gamename'])),
        followers:Room.count(row['follower_num'])));
    }
    return hits;
  }

  @override
  Future<StreamInfo> detail(Room room) =>
      variant(room, level: '', route: '', codec: 'auto');
  @override
  Future<StreamInfo> variant(
    Room room, {
    required String level,
    required String route,
    required String codec,
  }) async {
    final info = await data(
      'vapi.cc.163.com',
      '/video_play_url/' + room.id.value,
      {
        'src': 'webcc_h5',
        'vbrmode': '1',
        'use_new_vbrmap': '1',
        'secure': '1',
        if (level.isNotEmpty) 'vbrname': level,
        if (route.isNotEmpty) 'cdn': route,
      },
    );
    const descriptions = {
      'original': '原画',
      'ultra': '蓝光',
      'high': '超清',
      'standard': '高清',
      'medium': '高清',
      'low': '标清',
    };
    final label = _str(info['vbrname_sel']);
    final lines = <Line>[];
    for (final key in ['videourl', 'bakvideourl']) {
      add(
        lines,
        info[key],
        name: descriptions[label] ?? label,
        label: _str(info[key == 'videourl' ? 'cdn_sel' : 'bakcdn_sel']),
      );
    }
    final levels = info['vbrname_list'], cdns = info['cdn_list'];
    return StreamInfo(
      room,
      lines,
      levels: {
        if (levels is List)
          for (final v in levels.whereType<String>()) v: descriptions[v] ?? v,
      },
      routes: {
        if (cdns is List && cdns.length > 1)
          for (final v in cdns.whereType<String>()) v: v,
      },
      currentLevel: label,
      currentRoute: _str(info['cdn_sel']),
    );
  }
}

class MissEvan extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  MissEvan(Transport http)
    : super(http, 'missevan', '猫耳 FM', 'fm.missevan.com');
  @override
  String? pathId(Uri uri) =>
      uri.host == home && uri.pathSegments.firstOrNull == 'live'
      ? uri.pathSegments.elementAtOrNull(1)
      : null;
  @override
  bool valid(String value) => RegExp(r'^[1-9][0-9]{0,17}$').hasMatch(value);
  Room _card(Json row, {Json author = const {}}) => Room(
    RoomId(id, _str(row['room_id'])),
    name: _str(row['creator_username'] ?? author['username']),
    title: _str(row['name']),
    userId: _str(row['creator_id']),
    cover: _webUrl(row['cover_url']),
    avatar: _webUrl(row['creator_iconurl'] ?? author['iconurl']),
    group: _str(row['catalog_name']),
    started: _time(_map(row['status'])['open_time']),
    status: Broadcast.live,
  );
  @override
  Future<List<Room>> directory(int page) async {
    final raw = await data(home, '/api/v2/chatroom/open/list', {
      'p': page.toString(),
    });
    return [
      for (final row in _rows(_map(raw['info'])['Datas']))
        if (valid(_str(row['room_id']))) _card(row),
    ];
  }

  Future<Json> liveInfo(String code) async {
    final response = await data(home, '/api/v2/live/' + code);
    final info = _map(response['info']), row = _map(info['room']);
    if (_str(row['room_id']) != code)
      throw const Failure(Problem.unavailable, '未找到该声音直播间');
    if (_str(_map(row['status'])['open']) == '0')
      throw const Failure(Problem.offline, '主播未开播');
    return info;
  }
  @override
  Future<StreamInfo> detail(Room room) async {
    final info = await liveInfo(room.id.value);
    final row = _map(info['room']),channels = _map(row['channel']);
    final lines = <Line>[];
    for (final ext in ['hls', 'flv'])
      add(
        lines,
        channels[ext + '_pull_url'],
        label: ext,
        audio: true,
        name: '音频',
      );
    return StreamInfo(_card(row, author: _map(info['creator'])), lines);
  }
}
