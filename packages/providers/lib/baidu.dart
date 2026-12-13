part of 'astra_providers.dart';

class BaiduLive extends _DirectorySite {
  BaiduLive(Transport web, {this.feedSuffix = const String.fromEnvironment('BAIDU_LIVE_FEED_SUFFIX')})
      : super(web, 'baidulive', '百度直播', 'live.baidu.com');

  // The room endpoint and share links operate independently of feed configuration.
  final String feedSuffix;
  final _device = 'pc-' + DateTime.now().microsecondsSinceEpoch.toRadixString(36) + 'purelive';
  final _pages = <int,(String,int)>{};
  int _generation = 0;

  @override
  Set<Capability> get capabilities => {
    Capability.search, Capability.playback, Capability.chat, if (feedSuffix.isNotEmpty) Capability.directory,
  };

  @override
  bool valid(String value) => RegExp(r'^[1-9]\d{5,19}$').hasMatch(value);
  @override
  String? pathId(Uri uri) {
    if (uri.host != home) return null;
    final direct = RegExp(r'^/m/room/(\d+)/?$').firstMatch(uri.path)?[1];
    if (direct != null) return direct;
    if (uri.path == '/m/media/pclive/pchome/live.html' ||
        uri.path.startsWith('/m/media/multipage/liveshow/index/')) {
      return uri.queryParameters['room_id'];
    }
    return null;
  }

  @override
  Future<List<Room>> search(String text, int page) async {
    final room = recognize(text) ?? (valid(text) ? stub(text) : null);
    if (room != null) return page == 1 ? [room] : [];
    if (feedSuffix.isEmpty) throw const Failure(Problem.unsupported, '请粘贴百度直播链接或输入房间号');
    return super.search(text,page);
  }

  @override
  Future<List<Room>> directory(int page) async {
    if (feedSuffix.isEmpty) throw const Failure(Problem.unsupported, '请通过搜索打开百度直播房间');
    if (page == 1) {
      _generation++;
      _pages..clear()..[1] = ('',1);
    }
    final cursor = _pages[page], generation = _generation;
    if (cursor == null) return [];
    final fields = {
      'appname':'pclive','sid':'','ua':'320_480_pc_1.0_0','uid':_device,
      'timestamp':(DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
      'source':'pclive','resource':page == 1 ? 'banner,tab,feed' : 'feed',
      'scene':'pc_channel','session_id':cursor.$1,'refresh_type':page == 1 ? '0' : '1',
      'refresh_index':cursor.$2.toString(),'tab':'rec','channel_id':'570',
    };
    final names = fields.keys.toList()..sort();
    final canonical = [...names.map((k) => k + '=' + fields[k]!), feedSuffix].join('&');
    fields['sign'] = md5.convert(utf8.encode(canonical)).toString();
    final response = await http.read(Uri.https('tiebac.baidu.com','/livefeed/feed'),
        headers:{...headers,'Origin':'https://' + home},form:fields);
    final root = _map(jsonDecode(response));
    final feed = _map(_map(root['data'])['feed']);
    if (_str(root['errno']) != '0' || _str(feed['inner_errno']) != '0') {
      throw const Failure(Problem.unavailable, '百度直播推荐暂不可用');
    }
    final session = _str(feed['session_id']), index = _number(feed['refresh_index']);
    final rows = _rows(feed['items']);
    if (generation == _generation && session.isNotEmpty &&
        (page == 1 || index >= cursor.$2) && rows.length >= 10) {
      _pages[page + 1] = (session,index + 1);
    }
    final rooms = <Room>[];
    for (final item in rows) {
      final key = _str(item['room_id']), user = _map(item['host']);
      if (!valid(key)) continue;
      rooms.add(Room(RoomId(id,key), name:_firstLabel([user['name'],key]),
        title:_str(item['title']), avatar:_webUrl(user['avatar']), cover:_webUrl(item['cover']),
        userId:_str(user['uk']), group:_str(item['live_tag']),
        status:switch (_str(item['live_status'])) {
          '1' => Broadcast.live, '3' => Broadcast.replay,
          '0' || '2' => Broadcast.offline, _ => Broadcast.unknown,
        }));
    }
    return rooms;
  }

  Future<(Room,Json)> _inspect(Room room) async {
    final code = room.id.value;
    final body = await data('mbd.baidu.com','/searchbox',{
      'cmd':'371','action':'star','service':'bdbox','osname':'pc',
      'data':jsonEncode({
        'data':{'room_id':code,'device_id':_device,'source_type':0},'replay_slice':0,'nid':'',
        'schemeParams':{
          'src_pre':'pc','src_suf':'other','shareTaskInfo':jsonEncode({'room_id':code}),
          for (final key in ['bd_vid','share_uid','share_cuk','share_ecid','zb_tag','share_from','ext_params','nid']) key:'',
        },
      }),
      'uid':_device,'ua':'360_740_ANDROID_0','bd_vid':'',
      '_':DateTime.now().millisecondsSinceEpoch.toString(),
    });
    final cmd = _map(_map(body['data'])['371']);
    final uid = _str(cmd['room_id']), shared = recognize(_str(cmd['share_url']));
    if (_str(body['errno']) != '0' || cmd.isEmpty ||
        (_str(cmd['error_code']) != '0' && cmd['template'] != 'preview')) {
      throw const Failure(Problem.unavailable,'百度直播间暂不可用');
    }
    if ((uid.isNotEmpty && uid != code) || (shared != null && shared.id != room.id)) {
      throw const Failure(Problem.malformed,'百度直播场次不匹配');
    }
    final user = _map(cmd['host']), video = _map(cmd['video']), cover = _map(video['cover']);
    final state = switch (_str(cmd['status'])) {
      '0' => Broadcast.live, '3' => Broadcast.replay,
      '-1' || '1' || '2' || '20' => Broadcast.offline, _ => Broadcast.unknown,
    };
    return (Room(room.id, name:_firstLabel([user['nick_name'],user['name'],cmd['source'],room.name]),
      title:_firstLabel([video['title'],cmd['title'],room.title]),
      userId:_str(user['uk'] ?? cmd['uk']), status:state, group:_str(cmd['category']),
      avatar:_webUrl(_map(user['image'])['image_33'] ?? cmd['avatar']) ?? room.avatar,
      cover:_webUrl(cover['cover_100'] ?? cover['vertical_cover'] ?? cmd['cover']) ?? room.cover,
      started:state == Broadcast.live ? _time(cmd['create_time']) : null), cmd);
  }

  @override
  Future<Room> status(Room room) async => (await _inspect(room)).$1;

  @override
  Future<StreamInfo> detail(Room room) async {
    final (info,cmd) = await _inspect(room);
    if (info.status == Broadcast.offline) throw const Failure(Problem.offline,'当前场次未开播');
    if (info.status == Broadcast.unknown ||
        ['has_pay_service','is_forbidden_url','ban_status'].any((k) => _number(cmd[k]) > 0)) {
      throw const Failure(Problem.unsupported,'该场次未开放访客播放');
    }
    final lines = <Line>[], key = room.id.value;
    if (info.status == Broadcast.replay) {
      void replay(Object? link, String name, [String codec = 'avc']) {
        final uri = _webUrl(link);
        if (uri == null || !uri.host.endsWith('.bdstatic.com') || uri.hasPort || uri.hasFragment ||
            !uri.path.endsWith('.m3u8') || !uri.path.contains('_$key/')) return;
        add(lines,uri.replace(scheme:'https'),label:'hls',name:name,codec:codec);
      }
      for (final episode in _rows(cmd['replay_list'])) {
        final ext = _map(_map(episode['videoInfo'])['ext']);
        for (final level in _rows(ext['clarityUrl'])) {
          replay(level['url'],_firstLabel([level['title'],level['key'],'回放']));
        }
        if (lines.isEmpty) replay(episode['video'],'回放');
        final hevc = episode['video_hevc'];
        final extra = _map(hevc is String ? _jsonAt(hevc,0) : hevc);
        for (final e in extra.entries) {
          replay(e.value,e.key + ' HEVC','hevc');
        }
        if (lines.isNotEmpty) break;
      }
      return StreamInfo(info,lines);
    }

    final video = _map(cmd['video']);
    final belongs = RegExp(r'(?:^|[_/])' + key + r'(?:[-_./]|$)');
    void collect(Json urls, String quality) {
      for (final field in ['avc_flv','hls','flv','hevc_flv','live_hls_url','live_flv_url',
          'avc_url','avc_hls_url','hevc_url','play_url']) {
        final uri = _webUrl(urls[field]);
        if (uri == null || uri.hasPort || uri.hasFragment ||
            !uri.path.startsWith('/live/') || !belongs.hasMatch(uri.path)) continue;
        if (!['hls-live.bdstatic.com','flv-live.bdstatic.com'].contains(uri.host) &&
            !uri.host.endsWith('.liveshow.bdstatic.com') &&
            !uri.host.endsWith('.liveshow.lss-user.baidubce.com')) continue;
        if (!uri.path.endsWith('.flv') && !uri.path.endsWith('.m3u8')) continue;
        add(lines,uri, name:quality, label:uri.path.endsWith('.flv') ? 'flv' : 'hls',
            codec:field.contains('hevc') ? 'hevc' : 'avc');
      }
    }
    final levels = [..._rows(video['url_clarity_list']),..._rows(video['url_list'])]
      ..sort((a,b) => _number(b['resolution']).compareTo(_number(a['resolution'])));
    for (final level in levels) {
      final urls = level['urls'], height = _number(level['resolution']);
      for (final group in urls is List ? _rows(urls) : [_map(urls)]) {
        collect(group, height > 0 ? '$height P' : '自动');
      }
    }
    collect(video,'自动');
    return StreamInfo(info,lines);
  }
}
