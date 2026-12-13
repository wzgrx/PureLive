part of 'astra_providers.dart';

final class Bilibili implements StatusSource, AreaSource, VariantSource, PreferredPlayback, HostSearch {
  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async {
    final raw=await data('/x/web-interface/search/type',{
      'search_type':'live_user','keyword':query,'page':page.toString(),
    },host:'api.bilibili.com');
    final result=<HostMatch>[];
    for(final entry in rows(_map(raw)['result'])) {
      final code=text(entry['roomid']);
      if(!RegExp(r'^[1-9]\d{0,19}$').hasMatch(code)) continue;
      result.add(HostMatch(Room(RoomId(id,code),
        name:_hostName(entry['uname'],code),title:text(entry['roomname']),
        avatar:picture(entry['uface']),userId:text(entry['uid']),status:_hostState(entry['is_live'])),
        followers:Room.count(entry['fans'])));
    }
    return result;
  }

  Bilibili(this.http,{this.preferRaw});
  final bool Function()? preferRaw;

  // Favor original-format candidates only among alternatives advertised by the
  // service. No fabricated addresses, substituted CDNs or upgraded quality IDs.
  int _originRank(Line line) {
    if (line.qualityId!='10000') return 3;
    final path=line.uri.path.toLowerCase();
    if (RegExp(r'_(?:bluray|prohevc|4k|\d{2,6})(?=/index\.m3u8$|\.(?:flv|m3u8)$)').hasMatch(path)) return 2;
    return path.endsWith('/index.m3u8')?0:1;
  }
  final Transport http;
  @override
  String get id => 'bilibili';
  @override
  String get title => '哔哩哔哩';
  @override
  Set<Capability> get capabilities => const {
    Capability.playback,
    Capability.directory,
    Capability.chat,
    Capability.search,
    Capability.categories,
  };
  static const _headers = {
    'User-Agent': 'Mozilla/5.0',
    'Referer': 'https://live.bilibili.com/',
  };
  static const _api = 'api.live.bilibili.com';
  static String text(Object? v) => v?.toString().trim() ?? '';
  static Uri? picture(Object? v) {
    var raw = text(v);
    if (raw.startsWith('//')) raw = 'https:$raw';
    final uri = Uri.tryParse(raw);
    return uri != null && ['http', 'https'].contains(uri.scheme) ? uri : null;
  }

  @override
  Room? recognize(String input) {
    for (final uri in shareLinks(input)) {
      if (uri.host != 'live.bilibili.com') continue;
      final code = uri.pathSegments
          .where((x) => RegExp(r'^\d+$').hasMatch(x))
          .firstOrNull;
      if (code != null)
        return Room(RoomId(id, code), name: '房间 $code', title: title);
    }
    return null;
  }

  Future<dynamic> data(
    String path,
    Map<String, String> args, {
    String host = _api,
  }) async {
    final body = await http.read(
      Uri.https(host, path, args),
      headers: _headers,
    );
    final root = jsonDecode(body);
    if (root is! Json) throw const Failure(Problem.malformed, '直播数据格式异常');
    if (root['code'] != 0) {
      throw switch (root['code']) {
        -101 => const Failure(Problem.login, '该操作需要登录'),
        -412 || -352 => const Failure(Problem.throttled, '当前请求受到限制，请稍后重试'),
        _ => const Failure(Problem.unavailable, '平台暂时未返回直播数据'),
      };
    }
    return root['data'];
  }

  static List<Json> rows(Object? input) =>
      input is List ? input.whereType<Json>().toList() : [];
  List<Room> rooms(Object? input) {
    final out = <RoomId, Room>{};
    for (final row in rows(input)) {
      final code = text(row['roomid'] ?? row['room_id']);
      if (!RegExp(r'^[1-9]\d*$').hasMatch(code) || row['is_ad'] == 1) continue;
      final key = RoomId(id, code);
      final user = text(row['uname']).replaceAll(RegExp('<[^>]*>'), '');
      out[key] = Room(
        key,
        userId: text(row['uid']),popularity:Room.count(row['online']),
        listingNotice:text(row['live_status'])=='2' ? ListingNotice.carousel : null,
        name: user.isEmpty ? '房间 $code' : user,
        title: text(row['title']).replaceAll(RegExp('<[^>]*>'), ''),
        cover:
            picture(row['keyframe']) ??
            picture(row['cover']) ??
            picture(row['user_cover']),
        avatar: picture(row['face']),
        status: Broadcast.live,
        group: text(row['area_v2_name'] ?? row['area_name']),
        areaId: text(row['area_v2_id'] ?? row['area_id']),
      );
    }
    return out.values.toList();
  }

  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async {
    if (keyword.trim().isEmpty) {
      final v = await data('/xlive/web-interface/v1/webMain/getMoreRecList', {
        'platform': 'web',
        'page': '$page',
      });
      return rooms(v?['recommend_room_list']);
    }
    final target = recognize(keyword);
    if (target != null) return [target];
    if (RegExp(r'^\d+$').hasMatch(keyword))
      return [Room(RoomId(id, keyword), name: '房间 $keyword', title: title)];
    final v = await data('/x/web-interface/search/type', {
      'search_type': 'live_room',
      'keyword': keyword,
      'page': '$page',
    }, host: 'api.bilibili.com');
    return rooms(v?['result']);
  }

  @override
  Future<Map<String, String>> categories() async {
    final result = <String, String>{};
    final parents = await data('/room/v1/Area/getList', {
      'need_entrance': '1',
      'parent_id': '0',
    });
    for (final parent in rows(parents)) {
      for (final child in rows(parent['list'])) {
        result[text(child['id'])] =
            text(parent['name']) + ' · ' + text(child['name']);
      }
    }
    return result;
  }

  @override
  Future<List<Room>> area(String area, int page) async {
    final body = await data('/room/v1/area/getRoomList', {
      'area_id': area,
      'page': '$page',
      'page_size': '30',
      'sort_type': 'online',
    });
    return rooms(body is List ? body : body?['list']);
  }

  Future<List<Line>> _lines(
    String room,
    String codecs,
    String level,
    Map<String, String> levels,
  ) async {
    final info = await data('/xlive/web-room/v2/index/getRoomPlayInfo', {
      'room_id': room,
      'protocol': '0,1',
      'format': '0,1,2',
      'codec': codecs,
      'qn': level,
      'platform': 'web',
      'ptype': '8',
    });
    final envelope = _map(info);
    if (envelope['is_locked']==true || envelope['is_hidden']==true ||
        envelope['pwd_verified']==false && envelope['encrypted']==true) {
      throw const Failure(Problem.login,'请先在哔哩哔哩确认观看资格');
    }
    final play = _map(_map(envelope['playurl_info'])['playurl']);
    final names = {
      for (final q in rows(play['g_qn_desc'])) text(q['qn']): text(q['desc']),
    };
    final out = <Uri, Line>{};
    for (final stream in rows(play['stream'])) {
      for (final format in rows(stream['format'])) {
        for (final codec in rows(format['codec'])) {
          final accepted = codec['accept_qn'];
          if (accepted is List)
            for (final code in accepted) {
              final k = text(code);
              if (names[k]?.isNotEmpty == true) levels[k] = names[k]!;
            }
          final path = text(codec['base_url']);
          if (!path.startsWith('/') || path.startsWith('//')) continue;
          final served = text(codec['current_qn']);
          if (served.isNotEmpty && names[served]?.isNotEmpty==true) levels[served]=names[served]!;
          for (final cdn in rows(codec['url_info'])) {
            final uri = Uri.tryParse(
              text(cdn['host']) + path + text(cdn['extra']),
            );
            if (uri == null ||
                !['http', 'https'].contains(uri.scheme) ||
                uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasFragment)
              continue;
            out[uri] = Line(
              uri,
              quality: names[served]?.isNotEmpty==true ? names[served]! : '自动',
              codec: text(codec['codec_name']),
              label: text(format['format_name']),
              qualityId:served.isEmpty ? null : served,
              routeId:[uri.host,text(stream['protocol_name']),text(format['format_name']),
                  text(codec['codec_name'])].join('|'),
              formatId:text(format['format_name'])=='flv'?'flv':'hls',
              headers: _headers,
            );
          }
        }
      }
    }
    return out.values.toList();
  }

  @override
  Future<StreamInfo> resolve(Room room)=>resolveWith(room,'auto');
  @override
  Future<StreamInfo> resolveWith(Room room,String codec) async {
    final info = await data('/room/v1/Room/get_info', {
      'room_id': room.id.value,
    });
    if (info is! Json) throw const Failure(Problem.malformed, '直播间不存在');
    if (info['live_status'] == 0)
      throw const Failure(Problem.offline, '主播还未开播');
    final number = text(info['room_id']);
    if (number.isEmpty) throw const Failure(Problem.malformed, '缺少直播间编号');
    final target = Room(
      RoomId(id, number),
      userId: text(info['uid']),popularity:Room.count(info['online']),
      title: text(info['title']),
      name: room.name,
      group: text(info['area_name']),
      areaId: text(info['area_id'] ?? room.areaId),
      avatar: room.avatar,
      cover:
          picture(info['keyframe']) ??
          room.cover ??
          picture(info['user_cover']),
      started: DateTime.tryParse(text(info['live_time'])),
      status: info['live_status'] == 2 ? Broadcast.replay : Broadcast.live,
    );
    return variant(target, level: '10000', route: '', codec: codec);
  }

  @override
  Future<StreamInfo> variant(
    Room room, {
    required String level,
    required String route,
    required String codec,
  }) async {
    final number = room.id.value;
    final levels = <String, String>{};
    List<Line> options;
    try {
      options = await _lines(number, '0,1,2', level, levels);
    } on Failure catch (e) {
      if (e.kind == Problem.login || e.kind == Problem.throttled) rethrow;
      options = [];
    } on FormatException {
      options = [];
    }
    if (options.isEmpty) options = await _lines(number, '0', level, levels);
    final preference=switch(codec) {'h265'=>'hevc','av1'=>'av1','auto'=>'',_=>'avc'};
    int rank(Line item) {
      if (preference.isEmpty) return 0;
      final key=item.codec.toLowerCase();
      if (key==preference || preference=='hevc' && key=='h265') return 0;
      return key=='avc' || key=='h264'?1:2;
    }
    options=[for (int tier=0;tier<3;tier++) for(final option in options) if (rank(option)==tier) option];
    if (level=='10000' && preferRaw?.call()==true && options.any((v)=>v.qualityId==level)) {
      final indexed=options.indexed.toList();
      indexed.sort((a,b) {
        final byFormat=_originRank(a.$2).compareTo(_originRank(b.$2));
        if (byFormat!=0) return byFormat;
        return a.$1.compareTo(b.$1);
      });
      options=indexed.map((e)=>e.$2).toList();
    }
    final actual=options.firstOrNull?.qualityId;
    if (actual!=null && !levels.containsKey(actual) && options.isNotEmpty) {
      levels[actual]=options.first.quality;
    }
    return StreamInfo(
      room,
      options,
      levels: levels,
      currentLevel: actual ?? '',
    );
  }

  @override
  Future<Map<RoomId, Room>> statusBatch(List<Room> cards) async {
    final uids = cards
        .where(
          (r) =>
              r.id.source == id &&
              RegExp(r'^[1-9][0-9]{0,17}$').hasMatch(r.userId),
        )
        .map((v) => v.userId)
        .toSet();
    final client = http;
    if (uids.length < 2 || uids.length > 20 || client is! JsonPoster) return {};
    final raw = await (client as JsonPoster).postJson(
      Uri.https(_api, '/room/v1/Room/get_status_info_by_uids'),
      {'uids': uids.toList()},
      headers: _headers,
    );
    final body = jsonDecode(raw);
    if (body is! Json) return {};
    if ([-412, -352].contains(body['code']))
      throw const Failure(Problem.throttled, '稍后再刷新');
    final rows = body['data'];
    if (body['code'] != 0 || rows is! Json) return {};
    final result = <RoomId, Room>{};
    for (final before in cards) {
      final row = rows[before.userId];
      if (row is! Json ||
          text(row['uid']) != before.userId ||
          before.userId.isEmpty)
        continue;
      if (![
        text(row['room_id']),
        text(row['short_id']),
      ].contains(before.id.value))
        continue;
      if ([
        row['lock_till'],
        row['hidden_till'],
      ].any((v) => v != '0000-00-00 00:00:00'))
        continue;
      if (![0, 1].contains(row['live_status'])) continue;
      result[before.id] = _card(before, row);
    }
    return result;
  }

  Room _card(Room before, Json row) {
    final state = row['live_status'];
    if (![0, 1, 2].contains(state))
      throw const Failure(Problem.unavailable, '未确定开播状态');
    final code = text(row['uid']);
    if (before.userId.isNotEmpty && code.isNotEmpty && before.userId != code)
      throw const Failure(Problem.unavailable, '主播身份发生变化');
    final image = picture(row['cover_from_user']) ?? picture(row['user_cover']);
    final seconds = int.tryParse(text(row['live_time']));
    final time = seconds != null && seconds > 0
        ? DateTime.fromMillisecondsSinceEpoch(seconds * 1000)
        : DateTime.tryParse(
            text(row['live_time']).replaceFirst(' ', 'T') + '+08:00',
          )?.toLocal();
    return Room(
      before.id,
      name: text(row['uname']).isEmpty ? before.name : text(row['uname']),
      userId: code.isEmpty ? before.userId : code,
      popularity:state==1?Room.count(row['online']):null,
      title: text(row['title']).isEmpty ? before.title : text(row['title']),
      avatar: picture(row['face']) ?? before.avatar,
      cover:
          (state == 1 ? picture(row['keyframe']) : null) ??
          image ??
          before.cover,
      group: before.group,
      areaId: text(row['area_id'] ?? before.areaId),
      started: state == 1 ? time : null,
      status: state == 1
          ? Broadcast.live
          : state == 2
          ? Broadcast.replay
          : Broadcast.offline,
    );
  }

  @override
  Future<Room> status(Room room) async {
    final info = await data('/room/v1/Room/get_info', {
      'room_id': room.id.value,
    });
    if (info is! Json) throw const Failure(Problem.unavailable, '直播间无数据');
    return _card(room, info);
  }
}
