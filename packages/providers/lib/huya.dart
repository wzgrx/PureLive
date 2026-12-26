part of 'astra_providers.dart';

final class Huya implements StatusSource, AreaSource, VariantSource, PreferredPlayback, HostSearch {
  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async {
    final raw=await _get('search.cdn.huya.com','/',{
      'm':'Search','do':'getSearchContent','q':query,'uid':'0','v':'1','typ':'-5',
      'livestate':'0','rows':'30','start':((page-1)*30).toString(),
    });
    final response=_map(raw['response']);
    if(response.isEmpty) throw const Failure(Problem.malformed,'虎牙未返回主播列表');
    final result=<HostMatch>[];
    for(final entry in _rows(_map(response['1'])['docs'])) {
      final code=_str(entry['room_id']);
      if(!RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(code)) continue;
      result.add(HostMatch(Room(RoomId(id,code),name:_hostName(entry['game_nick'],code),
        title:_hostName(entry['game_roomName'],''),avatar:_webUrl(entry['game_avatarUrl180']),
        status:_hostState(entry['gameLiveOn'])),followers:Room.count(entry['game_fans'])));
    }
    return result;
  }

  Huya(this.net);
  final _playback = _HuyaPlayback();

  static String _presenterId(Json owner,Json live) {
    for (final raw in [owner['uid'],live['uid']]) {
      final id=_str(raw);
      if (RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(id)) return id;
    }
    return '';
  }
  final Transport net;
  final _presenters = <String, ({int uid, int channel})>{};
  static const headers = {
    'User-Agent': 'Mozilla/5.0',
    'Referer': 'https://www.huya.com/',
    'Origin': 'https://www.huya.com',
  };
  @override
  String get id => 'huya';
  @override
  String get title => '虎牙';
  @override
  Set<Capability> get capabilities => const {
    Capability.directory,
    Capability.categories,
    Capability.playback,
    Capability.search,
    Capability.chat,
  };
  @override
  Room? recognize(String input) {
    final value = RegExp(r'^(?:www\.|m\.)?huya\.com/').hasMatch(input)
        ? 'https://' + input
        : input;
    for (final uri in shareLinks(value,webOnly:true)) {
      if (!const {'huya.com', 'www.huya.com', 'm.huya.com'}.contains(uri.host))
        continue;
      final code = uri.pathSegments.firstOrNull;
      if (code != null && RegExp(r'^\d+$').hasMatch(code))
        return Room(RoomId(id, code), name: '房间 $code', title: title);
    }
    return null;
  }

  Future<dynamic> _get(
    String host,
    String path,
    Map<String, String> args,
  ) async =>
      jsonDecode(await net.read(Uri.https(host, path, args), headers: headers));
  static Uri? _img(Object? text) {
    if (text is! String || text.isEmpty) return null;
    final uri = Uri.tryParse(text.startsWith('//') ? 'https:' + text : text);
    return uri != null && ['http', 'https'].contains(uri.scheme) ? uri : null;
  }

  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async {
    if (RegExp(r'^\d+$').hasMatch(keyword))
      return [Room(RoomId(id, keyword), name: '房间 $keyword', title: title)];
    List<Json> rows;
    if (keyword.trim().isEmpty) {
      final root = await _get('www.huya.com', '/cache.php', {
        'm': 'LiveList',
        'do': 'getLiveListByPage',
        'tagAll': '0',
        'page': '$page',
      });
      rows = (root['data']['datas'] as List).whereType<Json>().toList();
    } else {
      final start = (page - 1) * 30;
      final root = await _get('search.cdn.huya.com', '/', {
        'm': 'Search',
        'do': 'getSearchContent',
        'q': keyword,
        'uid': '0',
        'v': '4',
        'typ': '-5',
        'livestate': '0',
        'rows': '30',
        'start': '$start',
      });
      final found = root['response']?['3']?['docs'];
      if (found is! List) return [];
      rows = found
          .skip(found.length > 30 ? start : 0)
          .take(30)
          .whereType<Json>()
          .toList();
    }
    return _rooms(rows);
  }

  @override
  Future<Map<String,String>> categories() async {
    const groups = {'1':'网游','2':'单机','8':'娱乐','3':'手游'};
    final batches = await Future.wait(groups.entries.map((group) async {
      final result = <String,String>{};
      try {
        final data = _map(await _get('live.cdn.huya.com','/liveconfig/game/bussLive',{'bussType':group.key}));
        for (final item in _rows(data['data'])) {
          final id = _str(item['gid']), name = _str(item['gameFullName']);
          if (_number(id) > 0 && name.isNotEmpty) result[id] = group.value + ' · ' + name;
        }
      } on Failure catch (e) {
        if (e.kind == Problem.throttled) rethrow;
      }
      return result;
    }));
    final labels={for (final group in batches) ...group};
    return AreaLabels(labels,{for (final id in labels.keys)
      if (RegExp(r'^[1-9][0-9]{0,11}$').hasMatch(id))
        id:Uri.https('huyaimg.msstatic.com','/cdnimage/game/'+id+'-MS.jpg')});
  }

  @override
  Future<List<Room>> area(String area, int page) async {
    if (!RegExp(r'^\d{1,12}$').hasMatch(area)) throw const Failure(Problem.malformed,'虎牙分区编号无效');
    final raw = _map(await _get('www.huya.com','/cache.php',{
      'm':'LiveList','do':'getLiveListByPage','tagAll':'0','gameId':area,'page':page.toString(),
    }));
    return _rooms(_rows(_map(raw['data'])['datas']));
  }

  List<Room> _rooms(List<Json> rows) {
    final result = <String, Room>{};
    for (final row in rows) {
      final number = (row['profileRoom'] ?? row['room_id']).toString();
      if (!RegExp(r'^[1-9]\d*$').hasMatch(number)) continue;
      result[number] = Room(
        RoomId(id, number),
        name: (row['nick'] ?? row['game_nick'] ?? number).toString(),
        popularity:Room.count(row['totalCount']??row['game_total_count']??row['userCount']),
        title:
            (row['introduction'] ??
                    row['roomName'] ??
                    row['game_introduction'] ??
                    row['game_roomName'] ??
                    title)
                .toString(),
        cover: _img(row['screenshot'] ?? row['game_screenshot']),
        avatar: _img(row['avatar180'] ?? row['game_imgUrl']),
        status: Broadcast.live,
        group: (row['gameName'] ?? row['gameFullName'] ?? '').toString(),
        areaId:_str(row['gid'] ?? row['gameId']),
      );
    }
    return result.values.toList();
  }

  @override
  Future<StreamInfo> resolve(Room room)=>resolveWith(room,'auto');
  @override
  Future<StreamInfo> resolveWith(Room room,String codec)=>
      variant(room,level:'',route:'',codec:codec);

  Map<String,String> _tiers(Json live,Json stream) {
    Object? raw=live['bitRateInfo'];
    if(raw is String && raw.length<262144) {
      try {raw=jsonDecode(raw);} on FormatException {raw=null;}
    }
    final tiers=<String,String>{};
    for (final item in _rows(raw is List?raw:_map(stream['flv'])['rateArray']).take(64)) {
      final rate=int.tryParse(_str(item['iBitRate']));
      final name=_str(item['sDisplayName']).trim();
      if (rate==null || rate<0 || rate>1000000 || name.isEmpty || item['disabled']==true) continue;
      tiers.putIfAbsent(rate.toString(),()=>name);
    }
    return tiers;
  }

  Uri _requestFormat(Uri base,String? rate,String? encoding) {
    // Preserve ordering, escaping, repeated keys and all opaque CDN fields.
    final parts=base.query.split('&').where((pair) {
      final key=pair.split('=').first.toLowerCase();
      return pair.isNotEmpty && !(key=='ratio' && rate!=null) && !(key=='codec' && encoding!=null);
    }).toList();
    if(rate!=null && rate!='0') parts.add('ratio='+rate);
    if(encoding!=null) parts.add('codec='+encoding);
    return base.replace(query:parts.join('&'));
  }

  @override
  Future<StreamInfo> variant(Room room,{required String level,required String route,required String codec}) =>
      _profile(room,level,codec,statusOnly:false);

  Future<StreamInfo> _profile(Room room,String level,String codec,{required bool statusOnly}) async {
    final account = net is AccountContext ? net as AccountContext : null;
    final generation = account?.generation;
    final root = await _get('mp.huya.com', '/cache.php', {
      'm': 'Live',
      'do': 'profileRoom',
      'roomid': room.id.value,
      '_': DateTime.now().millisecondsSinceEpoch.toString(),
    });
    void checkAccount() {
      if (generation != account?.generation) {
        throw const Failure(Problem.cancelled, '虎牙账号已更新，请重新选线');
      }
    }
    checkAccount();
    final result=_map(root);
    final data=result['data'];
    if (data is! Json || result['status']!=null && _str(result['status'])!='200') {
      throw const Failure(Problem.unavailable,'未找到虎牙房间');
    }
    final live=_map(data['liveData']),owner=_map(data['profileInfo']);
    for (final m in [data, live]) {
      if ([
        'isSecret',
        'isRoomPay',
        'isPayRoom',
      ].any((k) => m[k] == true || m[k].toString() == '1'))
        throw const Failure(Problem.login, '此房间需要在虎牙确认观看权限');
    }
    final state=_str(data['liveStatus']).trim().toUpperCase();
    // A frozen room still has a valid owner profile but no playable session.
    // Report it as inactive without guessing the reason or deleting the follow.
    // Keep unknown and conflicting responses out of this transition.
    final real=_str(data['realLiveStatus']).trim().toUpperCase();
    if (const {'OFF','OFFLINE','CLOSED'}.contains(state) ||
        state=='FREEZE' && (real.isEmpty || real=='FREEZE')) {
      throw const Failure(Problem.offline,'主播未开播');
    }
    if (state=='REPLAY') return _roomRecording(room,live,owner,level,statusOnly:statusOnly);
    if (state!='ON') throw const Failure(Problem.malformed,'未找到虎牙房间');
    if (level.isNotEmpty && room.huyaRecording) {
      throw const Failure(Problem.unavailable,'视频标识已变更');
    }
    final stream = data['stream'];
    if (stream is! Json)
      throw const Failure(Problem.unavailable, '平台未提供访客直播线路');
    final tiers=_tiers(live,stream);
    final feeds=<(Uri,String,String)>[];
    for(final kind in ['flv','hls']) {
      for(final row in _rows(_map(stream[kind])['multiLine']).take(24)) {
        final url=_img(row['url']);
        if(url==null || url.userInfo.isNotEmpty || url.host.isEmpty || url.hasFragment ||
            url.pathSegments.isEmpty || url.pathSegments.last.isEmpty) continue;
        final link=url.scheme=='http'?url.replace(scheme:'https'):url;
        feeds.add((link,kind,_str(row['cdnType'])));
      }
    }
    // Prefer a separately listed original. Otherwise request a fresh
    // guest address only when the user selects the manual source tier.
    String stem(Uri uri)=>uri.pathSegments.last.split('.').first;
    final names=feeds.map((r)=>stem(r.$1)).toSet();
    final originals={for(final name in names) if(names.contains(name+'-imgplus')) name};
    final advertised = statusOnly ? const <Uri,String>{} : _HuyaPlayback.advertisedStreams(
        net, stream, [for (final (base,format,_) in feeds) if (format=='flv') base]);
    final manual = <Uri,String>{
      if (originals.isEmpty)
        for (final entry in advertised.entries)
          if (_HuyaPlayback.originalName(entry.value) case final name?) entry.key:name,
    };
    final hasOriginal = originals.isNotEmpty || manual.isNotEmpty;
    if (hasOriginal) tiers['source']='真原画';
    if (level=='source' && !hasOriginal) {
      throw const Failure(Problem.unavailable,'本次响应中没有独立的真原画线路');
    }
    final chosen=level.isNotEmpty && tiers.containsKey(level)?level:
        tiers.containsKey('0')?'0':tiers.keys.where((key)=>key!='source').firstOrNull??'';
    final separate = chosen=='source' && manual.isNotEmpty;
    final selected = feeds.where((entry) => separate
        ? manual.containsKey(entry.$1)
        : (chosen=='source')==originals.contains(stem(entry.$1))).toList();
    final requestedNames = separate ? manual : <Uri,String>{
      for (final (uri,_,_) in selected)
        if (advertised[uri] case final name?) uri:name,
    };
    final grants = requestedNames.isEmpty ? const <Uri,_HuyaGrant>{}
        : await _playback.prepare(net,requestedNames);
    checkAccount();
    final liveHeaders = _HuyaPlayback.mediaHeaders(room.id.value);
    final lines=<Uri,Line>{};
    for(final (base,format,cdn) in selected) {
      final grant = grants[base];
      if (separate && grant == null) continue;
      final playback = separate
          ? base.replace(pathSegments:[...base.pathSegments.take(base.pathSegments.length-1),
              '${manual[base]}.flv'], query:grant!.query)
          : grant == null ? base : base.replace(query:grant.query);
      final rate=chosen=='source'?'0':chosen.isEmpty?null:chosen;
      // Both FLV variants share one provider response. Keep AVC first
      // for auto, and never advertise an HEVC sibling of an HLS URL.
      final codes=switch ((format,codec)) {
        ('flv','h265') => const ['265','264'],
        ('flv','auto') => const ['264','265'],
        ('hls',_) || (_,'h264') => const ['264'],
        _ => const [null],
      };
      for(final requested in codes) {
        final uri=_requestFormat(playback,rate,requested);
        final named=uri.queryParameters['codec'];
        lines.putIfAbsent(uri,()=>Line(uri,validity:grant?.validity(uri) ?? _MediaDeadlines.of('huya',uri,format:format),
          headers:grant==null?headers:liveHeaders,quality:tiers[chosen]??'自动',label:format+' · '+cdn,
          qualityId:chosen,formatId:format,
          routeId:cdn.isEmpty?null:[cdn,format,'web',
            named=='265'?'hevc':named=='264'?'avc':'unknown'].join('|'),
          codec:format=='hls' || named=='264'?'avc':'',
          requestedCodec:named=='265'?'h265':named=='264'?'h264':''));
      }
    }
    if (lines.isEmpty && separate) {
      throw const Failure(Problem.unavailable,'真原画暂不可用，请重试或手动切换画质');
    }
    if(lines.isEmpty) throw const Failure(Problem.unavailable,'虎牙暂未提供所选画质的播放地址');
    final presenter=_presenterId(owner,live);
    final uid=int.tryParse(presenter);
    if (uid != null && uid > 0) {
      final channel = _rows(stream['baseSteamInfoList'])
          .map((entry) => int.tryParse(_str(entry['lChannelId'])))
          .whereType<int>().where((id) => id > 0).firstOrNull ??
          int.tryParse(_str(data['chTopId'])) ?? 0;
      _presenters.remove(room.id.value);
      _presenters[room.id.value] = (uid:uid, channel:channel);
      if (_presenters.length > 256) _presenters.remove(_presenters.keys.first);
    }
    final start = int.tryParse(live['startTime'].toString());
    final target = Room(
      room.id,
      userId:presenter,
      name: (owner['nick'] ?? room.name).toString(),
      popularity:Room.count(live['totalCount']??live['userCount'])??room.popularity,
      title: (live['introduction'] ?? room.title).toString(),
      cover: _img(live['screenshot']) ?? room.cover,
      avatar: _img(owner['avatar180']) ?? room.avatar,
      status: Broadcast.live,
      group: (live['gameFullName'] ?? room.group).toString(),
      areaId:_str(live['gid'] ?? live['gameId'] ?? room.areaId),
      started: start == null || start <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(start * 1000),
    );
    return StreamInfo(target,lines.values,levels:tiers,currentLevel:chosen,
        // Neon used a numeric -1 for a separately available original feed.
        levelAliases:hasOriginal?const {'source':{'-1'}}:const {},
        manualLevels:const {'source'});
  }

  @override
  Future<Room> status(Room room) async {
    try {
      return (await _profile(room,'','auto',statusOnly:true)).room;
    } on Failure catch (e) {
      if (e.kind != Problem.offline) rethrow;
      return Room.read(
        {...room.toJson(), 'broadcast': 'offline'}
          ..remove('startedAt')
          ..remove('onlineViewers')
          ..remove('popularity'),
      );
    }
  }
}
