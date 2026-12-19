part of 'astra_providers.dart';

final class Bilibili implements BatchStatusSource, AreaSource, VariantSource, RecoverySource, PreferredPlayback, HostSearch {
  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async {
    if (page<1 || query.trim().isEmpty) return const [];
    final direct=recognize(query);
    if (direct!=null) {
      if (page!=1) return const [];
      return [HostMatch.fromRoom(await status(direct))];
    }
    if (_shareAddress.hasMatch(query)) return const [];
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
  int _originRank(_BiliLine line) {
    if (line.level!=10000) return 3;
    return switch(line.origin) {
      SourceEncoding.candidate=>0,
      SourceEncoding.converted=>2,
      null=>1,
    };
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

  static final _roomDigits=RegExp(r'^\d{1,18}$');
  static final _leadingZeros=RegExp(r'^0+');
  static String? _roomNumber(String value) {
    if (!_roomDigits.hasMatch(value)) return null;
    final number=value.replaceFirst(_leadingZeros,'');
    return number.isEmpty?null:number;
  }

  Room _roomHint(String code)=>Room(RoomId(id,code),name:'房间 $code',title:title,
      lookupHint:true,link:RoomId(id,code).publicPage);

  @override
  Room? recognize(String input) {
    for (final uri in shareLinks(input)) {
      if (!const {'http','https'}.contains(uri.scheme) || uri.userInfo.isNotEmpty || uri.hasPort ||
          !const {'live.bilibili.com','www.bilibili.com','bilibili.com'}.contains(uri.host)) continue;
      try {
        // A category, profile or recorded video can also have a numeric
        // segment. Only the documented room positions name a live room.
        final parts=uri.pathSegments.where((part)=>part.isNotEmpty).toList();
        if (parts.isEmpty) continue;
        final String value;
        if (uri.host=='live.bilibili.com') {
          final prefix=parts.first=='h5' || parts.first=='blanc';
          if (prefix && parts.length<2) continue;
          value=parts[prefix?1:0];
        } else {
          if (parts.length!=1) continue;
          value=parts.single;
        }
        final code=_roomNumber(value);
        if (code!=null) return _roomHint(code);
      } on FormatException {
        continue;
      }
    }
    return null;
  }

  Future<dynamic> data(
    String path,
    Map<String, String> args, {
    String host = _api,
    RequestDeadline? deadline,
  }) async {
    final client=http;
    final uri=Uri.https(host,path,args);
    if (deadline?.expired==true) throw TimeoutException('Bilibili');
    final pending=deadline!=null && client is DeadlineTransport
        ?client.read(uri,headers:_headers,deadline:deadline)
        :client.read(uri,headers:_headers);
    final body=deadline==null?await pending:await pending.timeout(deadline.remaining);
    if (deadline?.expired==true) throw TimeoutException('Bilibili');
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
      final user = _htmlChatText(row['uname']);
      final live=!const {'0','2'}.contains(text(row['live_status']));
      out[key] = Room(
        key,
        userId:text(row['uid']),popularity:live?Room.count(row['online']):null,
        online:live?Room.count(row['online_count']):null,
        started:live?_liveStart(row['live_start_time']??row['live_time']):null,
        facts:_biliFacts(row,code,live:live),
        listingNotice:text(row['live_status'])=='2' ? ListingNotice.carousel : null,
        name: user.isEmpty ? '房间 $code' : user,
        title: _htmlChatText(row['title']),
        cover:
            picture(row['keyframe']) ??
            picture(row['cover']) ??
            picture(row['user_cover']),
        avatar: picture(row['face']),
        status: switch (text(row['live_status'])) {
          '2'=>Broadcast.replay,'0'=>Broadcast.offline,_=>Broadcast.live,
        },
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
    final target=recognize(keyword);
    if (target!=null) return page==1?[target]:const [];
    if (_shareAddress.hasMatch(keyword)) return const [];
    final query=keyword.trim();
    if (RegExp(r'^\d+$').hasMatch(query)) {
      final code=_roomNumber(query);
      return code!=null && page==1?[_roomHint(code)]:const [];
    }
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
    final pictures=<String,Uri>{};
    final parents = await data('/room/v1/Area/getList', {
      'need_entrance': '1',
      'parent_id': '0',
    });
    for (final parent in rows(parents)) {
      for (final child in rows(parent['list'])) {
        result[text(child['id'])] =
            text(parent['name']) + ' · ' + text(child['name']);
        _areaPicture(pictures,text(child['id']),child['pic']);
      }
    }
    return AreaLabels(result,pictures);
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

  @override
  Future<StreamInfo> resolve(Room room)=>resolveWith(room,'auto');
  @override
  Future<StreamInfo> resolveWith(Room room,String codec) async {
    final viewer=_playViewer;
    final info = await data('/room/v1/Room/get_info', {
      'room_id': room.id.value,
    });
    _sameViewer(viewer);
    if (info is! Json) throw const Failure(Problem.malformed, '直播间不存在');
    _biliAllowed(info);
    final target=_card(room,info);
    if (target.status==Broadcast.offline) throw const Failure(Problem.offline,'主播还未开播');
    final number=text(info['room_id']);
    if (!RegExp(r'^[1-9]\d{0,19}$').hasMatch(number)) {
      throw const Failure(Problem.malformed,'缺少直播间编号');
    }
    return _selectStreams(target,'10000','',codec);
  }

  @override
  Future<StreamInfo> variant(Room room,{required String level,required String route,required String codec})=>
      _selectStreams(room,level,route,codec);

  @override
  Future<StreamInfo> recover(Room room,{required String level,required String route,required String codec})=>
      _selectStreams(room,level,route,codec,recovering:true);

  // Both get_info and the UID snapshot report either Unix seconds or a
  // Shanghai-local wall clock. Reject zero and malformed timestamps per row.
  static DateTime? _liveStart(Object? raw) {
    final value = text(raw);
    if (value.isEmpty || value.startsWith('0000-')) return null;
    final seconds = int.tryParse(value);
    if (seconds != null) {
      if (seconds <= 0 || seconds >= 10000000000) return null;
      return DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    }
    final wall = value.replaceFirst(' ', 'T');
    final zone = RegExp(r'(?:[Zz]|[+-]\d{2}:?\d{2})$').hasMatch(wall);
    return DateTime.tryParse(zone ? wall : wall + '+08:00')?.toLocal();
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
    final code = int.tryParse(text(body['code']));
    if (code == -412 || code == -352)
      throw const Failure(Problem.throttled, '稍后再刷新');
    final rows = body['data'];
    if (code != 0 || rows is! Json || rows.length > 20) return {};
    final result = <RoomId, Room>{};
    for (final before in cards) {
      if (before.id.source != id || !uids.contains(before.userId)) continue;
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
      if (!const {'0','1','2'}.contains(text(row['live_status']))) continue;
      result[before.id] = _card(before, row);
    }
    return result;
  }

  Room _card(Room before, Json row) {
    final state = int.tryParse(text(row['live_status']));
    if (![0, 1, 2].contains(state))
      throw const Failure(Problem.unavailable, '未确定开播状态');
    final code = text(row['uid']);
    if (before.userId.isNotEmpty && code.isNotEmpty && before.userId != code)
      throw const Failure(Problem.unavailable, '主播身份发生变化');
    final actual=text(row['room_id']);
    final channel=RegExp(r'^[1-9]\d{0,19}$').hasMatch(actual)?actual:before.chatRoom.value;
    final short=text(row['short_id']);
    if (short.isNotEmpty && short!='0' && before.id.value!=short && before.id.value!=channel) {
      throw const Failure(Problem.unavailable,'房号与主播信息不匹配，请重新打开');
    }
    final image = picture(row['cover_from_user']) ?? picture(row['user_cover']) ?? picture(row['cover']);
    final time = _liveStart(row['live_start_time']??row['live_time']);
    final sameChannel=before.chatRoom.value==channel ||
        short==before.id.value && code.isNotEmpty && code==before.userId;
    final continued=state==1 && before.status==Broadcast.live && sameChannel &&
        (time==null || before.started==null || before.started==time);
    final heat=Room.count(row['online']);
    // Neon: a live detail can answer 1 after a large directory count. This
    // fallback is for heat only, and never carries over a known restart.
    final placeholder=continued && (before.popularity??0)>=1000 && (heat??0)<=1;
    return Room(
      before.id,
      name: text(row['uname']).isEmpty ? before.name : text(row['uname']),
      userId: code.isEmpty ? before.userId : code,
      popularity:state!=1?null:continued && (heat==null || placeholder)?before.popularity:heat,
      online:state==1?(Room.count(row['online_count'])??(continued?before.online:null)):null,
      facts:_biliFacts(row,channel,live:state==1,previous:continued?before.facts:null),
      link: before.link,
      title: _firstLabel([_htmlChatText(row['title']),before.title]),
      avatar: picture(row['face']) ?? before.avatar,
      cover:
          (state == 1 ? picture(row['keyframe']) : null) ??
          image ??
          before.cover,
      group: _firstLabel([row['area_name'],before.group]),
      areaId: _firstLabel([row['area_id'],before.areaId]),
      started: state == 1 ? (time ?? (continued ? before.started : null)) : null,
      listingNotice:state==2?ListingNotice.carousel:null,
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
