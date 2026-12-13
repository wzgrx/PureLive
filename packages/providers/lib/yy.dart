part of 'astra_providers.dart';

class YyLive extends _DirectorySite implements HostSearch {
  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async {
    final result=await data(home,'/apiSearch/doSearch.json',{
      'q':query,'t':'1','n':page.toString(),
    });
    final groups=_map(_map(_map(result['data'])['searchResult'])['response']);
    if(groups.isEmpty || result['success']==false || _number(result['status'])!=0) {
      throw const Failure(Problem.unavailable,'YY 主播搜索结果不可用');
    }
    final matches=<HostMatch>[];
    for(final row in _rows(_map(groups['1'])['docs'])) {
      final code=valid(_str(row['sid']))?_str(row['sid']):_str(row['ssid']);
      if(!valid(code)) continue;
      final state=_hostState(row['liveOn']);
      final record=_room({...row,'name':_hostName(row['name']??row['stageName'],code)},
          code,live:state==Broadcast.live);
      matches.add(HostMatch(state==Broadcast.unknown?
          Room(record.id,name:record.name,title:record.title,avatar:record.avatar,userId:record.userId):record));
    }
    return matches;
  }

  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  YyLive(Transport web) : super(web, 'yy', 'YY 直播', 'www.yy.com');
  final _channel = <String,(String,String)>{};

  @override
  bool valid(String value) => RegExp(r'^[1-9]\d{0,15}$').hasMatch(value);
  @override
  String? pathId(Uri uri) {
    if (!_atHost(uri.host,'yy.com')) return null;
    return uri.pathSegments.elementAtOrNull(uri.pathSegments.firstOrNull == 'mobileweb' ? 1 : 0);
  }

  Room _room(Json item, String asked, {bool live = true}) {
    final sid = valid(_str(item['sid'])) ? _str(item['sid']) : asked;
    final sub = _str(item['ssid']);
    _channel.remove(asked);
    if (_channel.length >= 512) _channel.remove(_channel.keys.first);
    _channel[asked] = (sid, valid(sub) ? sub : sid);
    final name = _firstLabel([item['name'],item['nick'],asked]);
    final caption = _firstLabel([item['desc'],item['channelName'],name]);
    return Room(RoomId(id,asked),name:name,userId:_str(item['uid']),
      title:caption.replaceFirst(RegExp(r'\s*正在直播$'),''),
      avatar:_webUrl(item['avatar'] ?? item['headurl']),
      cover:_webUrl(item['thumb2']) ?? _webUrl(item['thumb'] ?? item['posterurl']),
      status:live ? Broadcast.live : Broadcast.offline,
      group:_str(item['category']),started:live ? _time(item['startTime']) : null);
  }

  @override
  Future<List<Room>> directory(int page) async {
    final reply = await data(home,'/more/page.action',{
      'page':page.toString(), 'pageSize':'30', 'biz':'other', 'subBiz':'idx', 'moduleId':'-1',
    });
    if (_str(reply['resultCode']) != '0') throw const Failure(Problem.unavailable,'YY 直播推荐暂不可用');
    return [
      for (final item in _rows(_map(reply['data'])['data']))
        if (valid(_str(item['sid']))) _room(item,_str(item['sid'])),
    ];
  }

  @override
  Future<List<Room>> search(String text, int page) async {
    final direct = recognize(text) ?? (valid(text) ? stub(text) : null);
    if (direct != null) return page == 1 ? [direct] : [];
    final reply = await data(home,'/apiSearch/doSearch.json',{'q':text,'t':'120','n':page.toString()});
    final matches = _map(_map(_map(reply['data'])['searchResult'])['response']);
    if (reply['success'] == false || _number(reply['status']) != 0 || matches.isEmpty) {
      throw const Failure(Problem.unavailable,'YY 搜索结果不可用');
    }
    return [
      for (final item in _rows(_map(matches['120'])['docs']))
        if (valid(_str(item['sid']))) _room(item,_str(item['sid']),
          live:[true,1,'1','true'].contains(item['liveOn'])),
    ];
  }

  @override
  Future<Room> status(Room room) async {
    final key = room.id.value;
    Future<Room?> profile(String channel) async {
      final root = await data(home,'/api/liveInfoDetail/$channel/$channel/0');
      if (_str(root['resultCode']) != '0' || !root.containsKey('data')) {
        throw const Failure(Problem.unavailable,'YY 房间状态暂不可用');
      }
      if (root['data'] == null) return null;
      final raw = _map(root['data']);
      if (raw.isEmpty) throw const Failure(Problem.malformed,'YY 频道信息有误');
      return _room({...raw,'sid':raw['sid'] ?? channel},key);
    }
    final first = _channel[key]?.$1 ?? key;
    final found = await profile(first);
    if (found != null) return found;
    final page = await http.read(Uri.https(home,'/$key'),headers:headers);
    final block = RegExp(r'pageInfo\s*=\s*\{.*?\};',dotAll:true).firstMatch(page)?[0] ?? '';
    final fields = <String,String>{};
    for (final field in RegExp(r'''\b(sid|ssid|uid|nick|avatar)\s*:\s*(?:decodeURIComponent\()?["']([^"']*)["']''').allMatches(block)) {
      var value = field[2]!;
      if (field[0]!.contains('decodeURIComponent')) {
        try { value = Uri.decodeComponent(value); } on FormatException { continue; }
      }
      fields[field[1]!] = value;
    }
    final sid = fields['sid'];
    if (sid == null || !valid(sid)) throw const Failure(Problem.unavailable,'未找到 YY 频道');
    if (sid != first) {
      final live = await profile(sid);
      if (live != null) return live;
    }
    return _room({'nick':room.name,...fields},key,live:false);
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final current = await status(room);
    if (current.status != Broadcast.live) throw const Failure(Problem.offline,'主播未开播');
    final pair = _channel[room.id.value];
    if (pair == null) throw const Failure(Problem.unavailable,'请刷新 YY 频道');
    final (sid,sub) = pair;
    final lines = <Line>[];
    for (final rate in ['4000','1200']) {
      try {
        final body = await http.read(Uri.parse('https://interface.yy.com/hls/new/get/$sid/$sub/$rate?source=wapyy&callback='),
          headers:{'User-Agent':'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/144.0 Mobile Safari/537.36',
            'Referer':'https://wap.yy.com/mobileweb/$sid/$sub','Origin':'https://wap.yy.com'});
        final raw = _map(_jsonAt(body,body.indexOf('{')));
        if (_str(raw['code']) != '0') continue;
        final edge = min(_number(raw['width']),_number(raw['height']));
        add(lines,raw['hls'],label:'hls',name:edge > 0 ? '$edge P' : rate == '4000' ? '原画' : '流畅');
      } catch (e) {
        if (e is Failure && e.kind == Problem.throttled) {
          if (lines.isEmpty) rethrow;
          break;
        }
      }
    }
    return StreamInfo(current,lines);
  }
}
