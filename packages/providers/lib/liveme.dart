part of 'astra_providers.dart';

class LiveMe extends _DirectorySite {
  LiveMe(Transport web, {this.signingSuffix = const String.fromEnvironment('LIVEME_WEB_SUFFIX')})
      : super(web,'liveme','LiveMe','www.liveme.com');
  final String signingSuffix;
  static const _host = 'live.liveme.com';
  static const _client = {'alias':'liveme','os':'web','tongdun_black_box':'1'};
  static final _random = Random.secure();
  static final _long = RegExp(r'^[1-9]\d{12,23}$');
  static final _short = RegExp(r'^[1-9]\d{4,11}$');
  int _sequence = 0;

  @override
  bool valid(String code) => _short.hasMatch(code) || RegExp(r'^[uv]-[1-9]\d{12,23}$').hasMatch(code);
  @override
  String? pathId(Uri uri) {
    if (!_atHost(uri.host,'liveme.com')) return null;
    final path = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (path.isNotEmpty && RegExp(r'^[A-Za-z]{2}([-_][A-Za-z]{2})?$').hasMatch(path.first)) path.removeAt(0);
    return switch (path) {
      ['livehot','streaming',final code] => code,
      ['u',final uid] => 'u-$uid',
      ['v',final vid] || ['m','v',final vid,'index.html'] => 'v-$vid',
      _ => null,
    };
  }

  Json _result(Json root) {
    if (_str(root['status']) != '200' || root['data'] is! Json) {
      throw const Failure(Problem.unavailable,'LiveMe 未返回公开资料');
    }
    return _map(root['data']);
  }

  Future<Json> _get(String path,Map<String,String> params) async =>
      _result(await data(_host,path,{..._client, '_time':DateTime.now().millisecondsSinceEpoch.toString(),
          'h5':'1','thirdchannel':'6',...params}));

  bool _restricted(Json video) => _number(video['ispvt']) == 1 ||
      _number(video['livebptype']) == 7 || _str(video['hot_label_v2']).toLowerCase().contains('paid broadcast');

  Room? _card(Json row, [Json user = const {}]) {
    final short = _str(row['ushortid'] ?? user['short_id']);
    if (!_short.hasMatch(short)) return null;
    final state = _str(row['online']) == '0' || _number(row['status']) != 0 || _number(row['roomstate']) != 0
        ? Broadcast.offline : _str(row['online']) == '1' && _str(row['status']) == '0' &&
        _str(row['roomstate']) == '0' ? Broadcast.live : Broadcast.unknown;
    return Room(RoomId(id,short),name:_firstLabel([row['uname'],user['uname'],user['nickname'],short]),
      title:_str(row['title']),userId:_str(row['userid'] ?? user['userid'] ?? user['uid']),
      avatar:_webUrl(row['uface'] ?? user['face'] ?? user['icon']),
      cover:_webUrl(row['videocapture'] ?? row['smallcover']),status:state,
      started:state == Broadcast.live ? _time(row['vtime']) : null);
  }

  List<Line> _lines(Json video) {
    final lines = <Line>[];
    if (_restricted(video)) return lines;
    void collect(Object? raw, String label, int depth) {
      if (depth > 4 || lines.length >= 24) return;
      if (raw is List || raw is Json) {
        final Iterable<Object?> items = raw is List ? raw : (raw as Json).values;
        for (final value in items.take(32)) {
          collect(value,label,depth + 1);
        }
      } else if (raw is String && raw.length <= 65536) {
        if (raw.startsWith('[') || raw.startsWith('{')) {
          collect(_jsonAt(raw,0),label,depth + 1);
          return;
        }
        final url = _webUrl(raw);
        if (url == null || url.hasFragment || !RegExp(r'\.(m3u8|flv)$').hasMatch(url.path)) return;
        final known = ['linkv.fun','emolm.com','liveme.com'].any((d) => _atHost(url.host,d));
        add(lines,known && !url.hasPort ? url.replace(scheme:'https') : url,
            name:label,label:url.path.endsWith('.flv') ? 'flv' : 'hls');
      }
    }
    for (final key in ['hlsvideosource','videosource','videosourcemore','smallsource','smallsourcemore']) {
      collect(video[key],key.startsWith('small') ? '流畅' : '原画',0);
    }
    return lines;
  }

  @override
  Future<List<Room>> directory(int page) async {
    final body = _result(await data('lvapi.liveme.com','/live/featurelist',{
      'countryCode':'GLOBAL','page_index':page.toString(),'page_size':'30','pid':'3','posid':'3002','h5':'1',
    }));
    final result = <Room>[];
    for (final item in _rows(body['video_info'])) {
      final room = _card(item);
      if (room == null) continue;
      result.add(room);
      if (room.status == Broadcast.live) remember(room,_lines(item));
    }
    return result;
  }

  @override
  Future<List<Room>> search(String text,int page) async {
    final room = recognize(text) ?? (valid(text) ? stub(text) : null);
    if (room != null) return page == 1 ? [room] : [];
    final result = await _get('/search/searchKeyword',{
      'type':'1','page':page.toString(),'pageSize':'30','keyword':text,'tuid':'','uid':'','token':'','androidid':'',
    });
    final rooms = <Room>[];
    for (final user in _rows(result['data_info'])) {
      final key = _str(user['short_id']);
      if (!_short.hasMatch(key)) continue;
      final name = _firstLabel([user['nickname'],user['uname'],key]);
      rooms.add(Room(RoomId(id,key),name:name,title:name,userId:_str(user['user_id']),
        avatar:_webUrl(user['face']),status:switch (_str(user['is_live'])) {
          '1' => Broadcast.live, '0' => Broadcast.offline, _ => Broadcast.unknown,
        }));
    }
    return rooms;
  }

  Future<Json> _video(String videoId) async {
    if (signingSuffix.isEmpty) throw const Failure(Problem.unavailable,'当前客户端仅能播放推荐页提供公开线路的场次');
    const app = 'LM6000101139961122666757';
    const symbols = 'ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678';
    String random(int count) => List.generate(count, (_) => symbols[_random.nextInt(symbols.length)]).join();
    String digest(String input) => md5.convert(utf8.encode(input)).toString();
    final now = DateTime.now().millisecondsSinceEpoch.toString();
    final stamp = now + (_sequence++ % 10).toString();
    final form = {
      '_time':now,'thirdchannel':'6','videoid':videoId,'area':'en',
      'vali':random(4) + 'l' + random(4) + 'm' + random(5),
      'lm_s_id':app,'lm_s_ts':stamp,'lm_s_str':digest(stamp),'lm_s_ver':'1','h5':'1',
    };
    final values = {..._client,...form}, keys = values.keys.toList()..sort();
    final sum = digest(keys.map((key) => key + values[key]!).join() + app + stamp + signingSuffix);
    final reply = await http.read(Uri.https(_host,'/live/queryinfosimple',_client),form:form,
        headers:{...headers,'Origin':'https://' + home,'lm-s-sign':sum});
    return _result(_map(jsonDecode(reply)));
  }

  Future<(Room,Json)> _inspect(Room room) async {
    var code = room.id.value;
    if (code.startsWith('u-')) {
      final uid = code.substring(2);
      final info = _map(_map((await _get('/user/getinfo',{'userid':uid}))['user'])['user_info']);
      if (_str(info['uid'] ?? info['userid'] ?? info['cm_openid']) != uid || !_short.hasMatch(_str(info['short_id']))) {
        throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
      }
      code = _str(info['short_id']);
    }
    String? account;
    var vid = '';
    if (code.startsWith('v-')) {
      vid = code.substring(2);
    } else {
      final mapping = await _get('/liveme_ent/v1/user/uid_vid_by_short_id',{'short_id':code});
      account = _str(mapping['uid']);
      vid = _str(mapping['vid']);
      if (!_long.hasMatch(account)) throw const Failure(Problem.unavailable,'未找到 LiveMe 主播');
      if (vid.isEmpty) return (Room.read({...room.toJson(),'roomId':code,'userId':account,
          'broadcast':'offline'}..remove('startedAt')),<String,Object?>{});
    }
    if (!_long.hasMatch(vid)) throw const Failure(Problem.malformed,'无效的 LiveMe 场次');
    final response = await _video(vid);
    final video = _map(response['video_info']), user = _map(response['user_info']);
    final current = _card(video,user);
    if (current == null || _str(video['vid'] ?? video['vdoid']) != vid ||
        (account != null && (current.id.value != code || current.userId != account))) {
      throw const Failure(Problem.malformed,'LiveMe 返回了其他场次');
    }
    return (current,video);
  }
  @override
  Future<Room> status(Room room) async => (await _inspect(room)).$1;
  @override
  Future<StreamInfo> detail(Room room) async {
    final (current,video) = await _inspect(room);
    if (current.status == Broadcast.offline) throw const Failure(Problem.offline,'主播未开播');
    if (current.status != Broadcast.live || _restricted(video)) {
      throw const Failure(Problem.unsupported,'此场次未开放访客播放');
    }
    return StreamInfo(current,_lines(video));
  }
}
