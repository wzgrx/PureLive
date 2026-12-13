part of 'astra_providers.dart';

class Douyu implements StatusSource, AreaSource, VariantSource, PreferredPlayback, HostSearch {
  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async {
    final response=await _get('/japi/search/api/searchUser',{
      'kw':query,'page':page.toString(),'pageSize':'30','filterType':'1',
    });
    if(_number(response['error'])!=0 || response['data'] is! Json) {
      throw const Failure(Problem.unavailable,'斗鱼主播搜索暂不可用');
    }
    final result=<HostMatch>[];
    for(final row in _rows(_map(response['data'])['relateUser'])) {
      final info=_map(row['anchorInfo']),code=_str(info['rid']);
      if(!RegExp(r'^[1-9]\d{0,19}$').hasMatch(code)) continue;
      result.add(HostMatch(Room(RoomId(id,code),name:_hostName(info['nickName'],code),
          title:_str(info['roomName']),avatar:_picture(info['avatar'],avatar:true),
          status:_number(info['roomType'])==0?_hostState(info['isLive']):Broadcast.offline),
          followers:Room.count(info['followCount'])));
    }
    return result;
  }

  Douyu(this.http) : _guest = _newIdentity();
  final Transport http;
  final String _guest;
  static String _newIdentity() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  @override
  String get id => 'douyu';
  @override
  String get title => '斗鱼';
  @override
  Set<Capability> get capabilities => const {
    Capability.directory,
    Capability.categories,
    Capability.playback,
    Capability.search,
    Capability.chat,
  };
  static const _host = 'www.douyu.com';
  Map<String, String> _headers([String room = '']) => {
    'Referer': 'https://www.douyu.com/' + room,
    'Origin': 'https://www.douyu.com',
    'User-Agent': 'Mozilla/5.0',
    'Accept': 'application/json, text/plain, */*',
  };
  @override
  Room? recognize(String input) {
    final content = RegExp(r'^(www\.|m\.)?douyu\.com/').hasMatch(input)
        ? 'https://' + input
        : input;
    for (final url in shareLinks(content)) {
      if (!const {
        'www.douyu.com',
        'm.douyu.com',
        'douyu.com',
      }.contains(url.host))
        continue;
      final code =
          RegExp(r'^/(?:room/share/)?([0-9]{1,16})/?$')
              .firstMatch(url.path)?[1] ??
          url.queryParameters['rid'];
      if (code != null && RegExp(r'^[0-9]{1,16}$').hasMatch(code))
        return Room(RoomId(id, code), name: '房间 $code', title: title);
    }
    return null;
  }

  Future<Json> _get(String path, [Map<String, String>? args]) async {
    final response = jsonDecode(
      await http.read(Uri.https(_host, path, args), headers: _headers()),
    );
    if (response is! Json) throw const Failure(Problem.malformed, '斗鱼数据格式变更');
    return response;
  }

  static Uri? _picture(Object? field,{bool avatar=false}) {
    if (field is! String) return null;
    final text=field.trim();
    final relative=avatar && !text.contains('://') && !text.startsWith('//') &&
        !text.contains('..') && RegExp(r'^/?[a-zA-Z0-9_/-]{2,220}$').hasMatch(text);
    if(relative) {
      return Uri.https('apic.douyucdn.cn','/upload/'+text.replaceFirst(RegExp(r'^/'),'')+'_middle.jpg');
    }
    final uri=_webUrl(text);
    if(uri==null || uri.userInfo.isNotEmpty) return null;
    if(uri.host!='douyucdn.cn' && !uri.host.endsWith('.douyucdn.cn') ||
        uri.hasPort && !{80,443}.contains(uri.port)) return uri;
    // Leave unfamiliar (including signed) transformations exactly as issued.
    if (uri.hasQuery && uri.queryParameters.keys.any((k)=>!const {'v','t','ver','size'}.contains(k))) return uri;
    final path=avatar
        ? uri.path.replaceFirst(RegExp(r'_(big|small)\.(jpe?g|png|webp)$',caseSensitive:false),'_middle.jpg')
        : uri.path.replaceFirst(RegExp(r'/dy[1-9]\d*(?:\.\d+)?$'),'/webpdy2');
    return path==uri.path?uri:uri.replace(path:path);
  }

  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async {
    final search = keyword.isNotEmpty;
    if (search && RegExp(r'^\d+$').hasMatch(keyword))
      return [Room(RoomId(id, keyword), name: '房间 $keyword', title: title)];
    final root = search
        ? await _get('/japi/search/api/searchShow', {
            'kw': keyword,
            'page': '$page',
            'pageSize': '20',
          })
        : await _get('/japi/weblist/apinc/allpage/6/$page');
    return _rooms(root, search);
  }

  @override
  Future<Map<String,String>> categories() async {
    final response = await http.read(Uri.https('m.douyu.com','/api/cate/list'),headers:_headers());
    final body = _map(_map(jsonDecode(response))['data']);
    final groups = {for (final top in _rows(body['cate1Info'])) _str(top['cate1Id']):_str(top['cate1Name'])};
    final result = <String,String>{};
    for (final row in _rows(body['cate2Info'])) {
      final key = _str(row['cate2Id']), title = _str(row['cate2Name']);
      if (!RegExp(r'^\d{1,12}$').hasMatch(key) || title.isEmpty) continue;
      final top = groups[_str(row['cate1Id'])] ?? '其他';
      result[key] = '$top · $title'.replaceAll('&amp;','&');
    }
    return result;
  }

  @override
  Future<List<Room>> area(String area, int page) async {
    if (!RegExp(r'^\d{1,12}$').hasMatch(area)) throw const Failure(Problem.malformed,'斗鱼分区编号无效');
    return _rooms(await _get('/gapi/rkc/directory/mixList/2_$area/$page'),false);
  }

  List<Room> _rooms(Json root,bool search) {
    final data = root['data'];
    if (data is! Json) throw const Failure(Problem.transport, '斗鱼未返回房间列表');
    final items = data[search ? 'relateShow' : 'rl'];
    final result = <RoomId, Room>{};
    if (items is List)
      for (final row in items.whereType<Json>()) {
        final rid = row['rid'].toString();
        if (!RegExp(r'^[1-9]\d*$').hasMatch(rid)) continue;
        final key = RoomId(id, rid);
        result[key] = Room(
          key,
          name: (row['nn'] ?? row['nickName'] ?? rid).toString(),
          popularity:Room.count(row['ol']??row['hot']),
          title: (row['rn'] ?? row['roomName'] ?? '').toString(),
          avatar: _picture(row['av'] ?? row['avatar'],avatar:true),
          cover: _picture(row['rs16'] ?? row['rs1'] ?? row['roomSrc']),
          group: (row['c2name'] ?? row['cateName'] ?? '').toString(),
          areaId:_str(row['cid2'] ?? row['cate2_id']),
          status: row['isLive'] == 0
              ? Broadcast.offline
              : row['roomType'] == 3
              ? Broadcast.replay
              : Broadcast.live,
        );
      }
    return result.values.toList();
  }

  static String _digest(String input) =>
      md5.convert(utf8.encode(input)).toString();
  Future<Json> _stream(
    String rid,
    String level,
    String route,
    String codec,
  ) async {
    final source = http;
    final bound = source is AccountContext ? await source.deviceId() : null;
    final device = bound == null || bound.isEmpty ? _guest : bound;
    final version = source is AccountContext ? source.generation : 0;
    final raw = await _get('/wgapi/livenc/liveweb/websec/getEncryption', {
      'did': device,
    });
    if (source is AccountContext && version != source.generation) {
      throw const Failure(Problem.cancelled,'斗鱼账号已更新，请重新选线');
    }
    final d = raw['data'];
    if (d is! Json ||
        d['key'] is! String ||
        d['rand_str'] is! String ||
        d['enc_data'] is! String) {
      throw const Failure(Problem.unavailable, '斗鱼暂未提供播放授权');
    }
    final now = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final rounds = int.tryParse(d['enc_time'].toString()) ?? 0;
    if (rounds < 1 || rounds > 100)
      throw const Failure(Problem.malformed, '播放参数无效');
    final seed = d['key'] as String;
    var state = d['rand_str'] as String;
    for (var i = 0; i < rounds; i++) {
      state = _digest(state + seed);
    }
    final auth = _digest(
      state + seed + (d['is_special'].toString() == '1' ? '' : rid + now),
    );
    final response = jsonDecode(
      await http.read(
        Uri.https(_host, '/lapi/live/getH5PlayV1/$rid'),
        headers: _headers(rid),
        form: {
          'did': device,
          'tt': now,
          'auth': auth,
          'enc_data': d['enc_data'] as String,
          'rate': level,
          'cdn': route,
          'hevc': codec == 'h265' ? '1' : '0',
          'fa': '0',
          'ive': '0',
          'ver': 'Douyu_new',
          'iar': '0',
        },
      ),
    );
    if (response is! Json ||
        response['data'] is! Json ||
        response['error'].toString() != '0') {
      throw const Failure(Problem.unavailable, '斗鱼暂未返回可用线路，稍后再试');
    }
    return response['data'] as Json;
  }

  @override
  Future<StreamInfo> resolve(Room room)=>resolveWith(room,'auto');

  @override
  Future<StreamInfo> resolveWith(Room room,String codec) async {
    final rid = room.id.value;
    if (!RegExp(r'^\d{1,16}$').hasMatch(rid))
      throw const Failure(Problem.malformed, '请输入斗鱼数字房间号');
    final details = (await _get('/betard/$rid'))['room'];
    if (details is! Json) throw const Failure(Problem.unavailable, '未找到斗鱼房间');
    if (details['show_status'].toString() == '2')
      throw const Failure(Problem.offline, '主播已下播');
    final canonical = details['room_id']?.toString() ?? rid;
    if (!RegExp(r'^[1-9]\d{0,15}$').hasMatch(canonical)) {
      throw const Failure(Problem.malformed,'斗鱼房间编号异常');
    }
    final target = Room(
      RoomId(id, canonical),
      name: details['nickname']?.toString() ?? room.name,
      popularity:Room.count(details['hot'])??room.popularity,
      title: details['room_name']?.toString() ?? room.title,
      cover: _picture(details['room_pic']) ?? room.cover,
      avatar: _picture(details['owner_avatar'],avatar:true) ?? room.avatar,
      group: _firstLabel([details['cate2_name'],room.group]),
      areaId:_str(details['cate2_id'] ?? room.areaId),
      status: Broadcast.live,
    );
    return variant(target, level: '-1', route: '', codec: codec);
  }

  @override
  Future<StreamInfo> variant(
    Room room, {
    required String level,
    required String route,
    required String codec,
  }) async {
    final canonical = room.id.value;
    final tier=level.isEmpty?'-1':level;
    Json stream;
    try {
      stream=await _stream(canonical,tier,route,codec);
    } on Failure catch (e) {
      if (codec!='h265' || e.kind!=Problem.unavailable) rethrow;
      stream=await _stream(canonical,tier,route,'auto');
    }
    Uri? media(String text) {
      final value=Uri.tryParse(text.trim().replaceAll('&amp;','&'));
      if (value==null || !_safe(value) || !const {'http','https'}.contains(value.scheme) ||
          value.path.isEmpty || value.path=='/' || value.hasFragment) return null;
      return value;
    }
    final live=_str(stream['rtmp_live']??stream['flv_live']);
    final other=media(_str(stream['player_1']));
    Uri? primary=media(live);
    if (primary==null && live.isNotEmpty && !live.contains('://')) {
      for(final field in ['rtmp_url','flv_url']) {
        final base=_str(stream[field]).replaceFirst(RegExp(r'/+$'),'');
        if (base.isEmpty) continue;
        primary=media(base+'/'+live.replaceFirst(RegExp(r'^/+'),''));
        if (primary!=null) break;
      }
    }
    primary??=media(_str(stream['stream_url']))??media(_str(stream['url']));
    final fallback=media(_str(stream['flv_url']));
    if(primary==null && fallback!=null && RegExp(r'\.(flv|mp4|m3u8)$',caseSensitive:false).hasMatch(fallback.path)) {
      primary=fallback;
    }
    if (primary==null && other==null) {
      // A successful, empty automatic-quality response on a public broadcast
      // can differ from the public listing. Never retry denials, paid rooms,
      // manual selections, nonzero status results or account changes.
      final source=http;
      if (source is AccountContext && tier=='-1' && route.isEmpty && room.status==Broadcast.live &&
          stream.keys.every(const {'rate','multirates','cdnsWithName','rtmp_live','rtmp_url',
            'flv_live','flv_url','stream_url','url','player_1','rtmp_cdn'}.contains) &&
          live.isEmpty && _str(stream['player_1']).isEmpty &&
          _str(stream['stream_url']).isEmpty && _str(stream['url']).isEmpty) {
        final generation=source.generation;
        final public=source.anonymous;
        if (public is! AccountContext && await source.hasLogin() && generation==source.generation) {
          final result=await Douyu(public).variant(room,level:tier,route:route,codec:codec);
          if(generation!=source.generation) throw const Failure(Problem.cancelled,'账号已切换，请重新打开直播间');
          return result;
        }
      }
      throw const Failure(Problem.unavailable,'斗鱼暂未返回可播放地址，请稍后重试');
    }

    Iterable<Json> rows(dynamic data) =>
        data is List ? data.whereType<Json>() : const [];
    final levels = <String, String>{
      for (final r in rows(stream['multirates']))
        if (r['rate'] != null &&
            r['name'] is String &&
            r['disabled'] != true &&
            r['disabled'].toString() != '1' && _str(r['name']).trim().isNotEmpty)
          r['rate'].toString(): r['name'] as String,
    };
    final routes = <String, String>{
      for (final r in rows(stream['cdnsWithName']))
        if (r['cdn'] is String && (r['cdn'] as String).isNotEmpty)
          r['cdn'] as String: (r['name'] ?? r['cdn']).toString(),
    };
    final selected = stream['rate']?.toString() ?? '';
    final current = (stream['rtmp_cdn'] ?? '').toString();
    final addresses=<Uri>{if(primary!=null)primary,if(other!=null)other};
    Line line(Uri uri) {
      final path=uri.path.toLowerCase();
      final encoding=uri==other || RegExp(r'_\d+h\.(flv|m3u8)$').hasMatch(path)?'hevc':
        RegExp(r'_\d+\.(flv|m3u8)$').hasMatch(path)?'avc':'';
      return Line(uri,quality:levels[selected]??(selected=='0'?'原画':'自动'),codec:encoding,
          label:routes[current]??current,qualityId:selected,routeId:current,
          formatId:path.endsWith('.flv')?'flv':path.endsWith('.m3u8')?'hls':null,
          headers:{..._headers(canonical),'Accept':'*/*'});
    }
    final available=addresses.map(line).toList();
    if (codec=='h265') available.sort((a,b)=>(a.codec=='hevc'?0:1).compareTo(b.codec=='hevc'?0:1));
    return StreamInfo(
      room,available,
      levels: levels,
      currentLevel: selected,
      routes: routes,
      currentRoute: current,
    );
  }

  @override
  Future<Map<RoomId, Room>> statusBatch(List<Room> cards) async {
    final selected = {
      for (final r in cards)
        if (r.id.source == id &&
            RegExp(r'^[1-9][0-9]{0,17}$').hasMatch(r.id.value))
          r.id.value: r,
    };
    if (selected.length < 2 || selected.length > 20) return {};
    final response = await _get('/wgapi/live/webbackends/hoverRoomInfo', {
      'rids': selected.keys.join(','),
    });
    final rows = response['data'];
    if (response['code'] != 0 || rows is! List || rows.length > 20) return {};
    final seen = <RoomId>{};
    final updates = <RoomId, Room>{};
    for (final row in rows.whereType<Json>()) {
      final current = selected[row['roomId']?.toString()];
      if (current == null) continue;
      if (!seen.add(current.id)) {
        updates.remove(current.id);
        continue;
      }
      if ([
        row['is_out_live'],
        row['out_live_type'],
      ].any((n) => n != null && n.toString() != '0'))
        continue;
      final state = row['showStatus'].toString();
      final replay = row['videoLoop']?.toString();
      Broadcast status;
      if (state == '1' && ['0', '1'].contains(replay)) {
        status = replay == '1' ? Broadcast.replay : Broadcast.live;
      } else if (state == '2' &&
          replay != '1' &&
          current.status != Broadcast.replay) {
        status = Broadcast.offline;
      } else {
        continue;
      }
      updates[current.id] = Room(
        current.id,
        name: current.name,
        title: current.title,
        popularity:status==Broadcast.live?Room.count(row['hot']):null,
        userId: current.userId,
        avatar: current.avatar,
        cover: _picture(row['roomCover']) ?? current.cover,
        group: current.group,
        areaId: current.areaId,
        started: status == Broadcast.live ? current.started : null,
        status: status,
      );
    }
    return updates;
  }

  @override
  Future<Room> status(Room room) async {
    if (!RegExp(r'^[0-9]{1,18}$').hasMatch(room.id.value))
      throw const Failure(Problem.malformed, '房间号错误');
    final d = (await _get('/betard/' + room.id.value))['room'];
    if (d is! Json || !['1', '2'].contains(d['show_status']?.toString()))
      throw const Failure(Problem.unavailable, '房间状态未知');
    final loop = d['videoLoop'] ?? d['video_loop'];
    final state =
        loop?.toString() == '1' ||
            (d['room_name']?.toString().startsWith('【回放】') ?? false)
        ? Broadcast.replay
        : d['show_status'].toString() == '1'
        ? Broadcast.live
        : Broadcast.offline;
    return Room(
      room.id,
      name: d['nickname']?.toString() ?? room.name,
      popularity:state==Broadcast.live?Room.count(d['hot']):null,
      title: d['room_name']?.toString() ?? room.title,
      avatar: _picture(d['owner_avatar'],avatar:true) ?? room.avatar,
      cover: _picture(d['room_pic']) ?? room.cover,
      started: state == Broadcast.live
          ? DateTime.tryParse(d['start_time'].toString()) ?? room.started
          : null,
      group: _firstLabel([d['cate2_name'],room.group]),
      areaId:_str(d['cate2_id'] ?? room.areaId),
      status: state,
    );
  }
}
