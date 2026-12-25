part of 'astra_providers.dart';

class Douyu implements SharedRoomSource, BatchStatusSource, AreaSource, VariantSource,
    RecoverySource, PreferredPlayback, HostSearch {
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
      if (!DouyuAddress.number(code)) continue;
      result.add(HostMatch(Room(RoomId(id,code),name:_hostName(info['nickName'],code),
          title:_str(info['roomName']),avatar:_picture(info['avatar'],avatar:true),
          status:_number(info['roomType'])==0?_hostState(info['isLive']):Broadcast.offline),
          followers:Room.count(info['followCount'])));
    }
    return result;
  }

  Douyu(this.http,{this.refreshLines}) : _guest = _newIdentity();
  final bool Function()? refreshLines;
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
  final _numbers=<RoomId,({String channel,Duration at})>{};
  final _inflight=<(RoomId,int),Future<Json>>{};
  final _gifts=<String,({Duration at,Json values})>{};
  final _clock=Stopwatch()..start();
  int get _profile=>http is AccountContext?(http as AccountContext).generation:0;

  /// The live-room response already includes public gift metadata. Keep
  /// only the five display fields used by chat, never the full response.
  void _rememberGifts(String number,Object? payload) {
    final rows=_map(_map(payload)['gift']);
    final data=<String,Object?>{};
    for (final e in rows.entries.take(512)) {
      final record=_map(e.value);
      if (record.isEmpty || e.key.length>32) continue;
      final gift=<String,Object?>{};
      for (final key in const ['id','name','unit','price','pc_icon']) {
        final field=record[key];
        if (field is int || field is String && field.length<=(key=='pc_icon'?2048:160)) gift[key]=field;
      }
      if (gift.containsKey('id') && gift.containsKey('name')) data[e.key]=Map<String,Object?>.unmodifiable(gift);
    }
    _gifts.remove(number);
    if (data.isEmpty) return;
    if (_gifts.length>=16) _gifts.remove(_gifts.keys.first);
    _gifts[number]=(at:_clock.elapsed,values:Map<String,Object?>.unmodifiable({
      'gift':Map<String,Object?>.unmodifiable(data),
    }));
  }

  Json roomGifts(String number) {
    final entry=_gifts.remove(number);
    if (entry==null || _clock.elapsed-entry.at>=const Duration(minutes:30)) return const {};
    _gifts[number]=entry;
    return entry.values;
  }

  String? _known(RoomId room) {
    final saved=_numbers.remove(room);
    // A vanity link can be reassigned while the client stays open.
    // Reads must not extend the lifetime of the original declaration.
    if (saved==null || _clock.elapsed-saved.at>=const Duration(minutes:5)) return null;
    _numbers[room]=saved;
    return saved.channel;
  }

  void _saveNumber(RoomId room,String resolved) {
    _numbers.remove(room);
    if (resolved==room.value) return;
    if (_numbers.length>=512) _numbers.remove(_numbers.keys.first);
    _numbers[room]=(channel:resolved,at:_clock.elapsed);
  }

  Future<String?> _pageNumber(String address,{bool redirectOnly=false}) async {
    final client=http is AccountContext?(http as AccountContext).anonymous:http;
    if (client is! DouyuRoomPages) return null;
    final number=await (client as DouyuRoomPages).douyuRoomNumber(address,redirectOnly:redirectOnly);
    return number!=null && DouyuAddress.number(number)?number:null;
  }

  @override
  Room? recognize(String input) {
    for (final uri in shareLinks(input)) {
      final address=DouyuAddress.parse(uri);
      if (address==null) continue;
      final key=RoomId(id,address);
      return Room(key,name:'房间 '+address,title:title,link:key.publicPage,
          lookupHint:DouyuAddress.alias(address));
    }
    return null;
  }

  @override
  Future<Room> resolveSharedRoom(Room candidate) async {
    final key=candidate.id;
    if (key.source!=id || !DouyuAddress.valid(key.value)) {
      throw const Failure(Problem.malformed,'房间号无效');
    }
    // Existing saved rooms retain the original address. Only a freshly
    // pasted public alias resolves to the redirect's numeric destination.
    if (!candidate.lookupHint || DouyuAddress.number(key.value)) return candidate;
    final number=await _pageNumber(key.value,redirectOnly:true);
    if (number==null) throw const Failure(Problem.unavailable,'未找到斗鱼房间');
    _saveNumber(key,number);
    final target=RoomId(id,number);
    return Room(target,name:'房间 '+number,title:title,link:target.publicPage);
  }

  // Share an unfinished detail read across status, playback and archive
  // requests. The returned public metadata belongs only to this room.
  Future<Json> _roomDetails(RoomId requested) async {
    if (requested.source!=id || !DouyuAddress.valid(requested.value)) {
      throw const Failure(Problem.malformed,'房间号无效');
    }
    final key=(requested,_profile);
    final task=_inflight.putIfAbsent(key,()=>_readDetails(requested,key.$2));
    try { return await task; }
    finally {
      if (identical(_inflight[key],task)) _inflight.remove(key);
    }
  }

  Future<Json> _readDetails(RoomId requested,int revision) async {
    final name=requested.value;
    final cached=_known(requested);
    final budget=RequestDeadline(const Duration(seconds:9));
    String? rid=cached??(DouyuAddress.number(name)?name:await _pageNumber(name));
    if (rid==null) throw const Failure(Problem.unavailable,'未找到斗鱼房间');
    void check() {
      if (revision!=_profile) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
      if (budget.expired) throw const Failure(Problem.transport,'访客页面连接已中断');
    }
    Future<Json?> read(String number) async {
      check();
      final uri=Uri.https(_host,'/betard/'+number);
      final client=http;
      final String text;
      try {
        final task=client is DeadlineTransport?
            client.read(uri,headers:_headers(number),maxBytes:4194304,deadline:budget):
            client.read(uri,headers:_headers(number),maxBytes:4194304);
        text=await task.timeout(budget.remaining);
      } on Failure catch (error) {
        if (error.httpStatus==404 || error.httpStatus==410) return null;
        rethrow;
      } on TimeoutException {
        throw const Failure(Problem.transport,'访客页面连接已中断');
      }
      check();
      if (text.trimLeft().startsWith('<')) return null;
      try {
        Object? root=jsonDecode(text);
        if (root is String) root=jsonDecode(root);
        if (root is Json && root['room'] is Json) return root;
      } on FormatException {
        throw const Failure(Problem.malformed,'斗鱼数据格式变更');
      }
      throw const Failure(Problem.malformed,'斗鱼数据格式变更');
    }
    var response=await read(rid);
    if (response==null) {
      check();
      // An unknown numeric address may be a vanity number. An alias
      // recovered from a stale mapping must be resolved by name again.
      if (cached==null && rid!=name) throw const Failure(Problem.unavailable,'未找到斗鱼房间');
      final next=await _pageNumber(name).timeout(budget.remaining,onTimeout:()=>null);
      check();
      if (next==null || next==rid) throw const Failure(Problem.unavailable,'未找到斗鱼房间');
      rid=next;
      response=await read(next);
    }
    if (response==null) throw const Failure(Problem.unavailable,'未找到斗鱼房间');
    final details=_map(response['room']);
    final canonical=_str(details['room_id']);
    if (!DouyuAddress.number(canonical) || canonical!=rid) {
      throw const Failure(Problem.malformed,'斗鱼房间编号异常');
    }
    check();
    if (cached!=canonical) _saveNumber(requested,canonical);
    _rememberGifts(canonical,response['room_gift']);
    return details;
  }

  static Broadcast _broadcast(Json row) {
    final state=_str(row['show_status']);
    if (state!='1' && state!='2') throw const Failure(Problem.unavailable,'房间状态未知');
    final loop=_str(row['videoLoop']??row['video_loop']);
    if (!const {'','0','1'}.contains(loop)) {
      throw const Failure(Problem.unavailable,'尚未确认直播或轮播状态');
    }
    if (loop=='1' || _str(row['room_name']).startsWith('【回放】')) return Broadcast.replay;
    return state=='1'?Broadcast.live:Broadcast.offline;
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
    if (search) {
      final direct=recognize(keyword);
      if (direct!=null) return page==1?[await resolveSharedRoom(direct)]:const [];
      if (DouyuAddress.number(keyword)) {
        return page==1?[Room(RoomId(id,keyword),name:'房间 '+keyword,title:title)]:const [];
      }
      if (_shareAddress.hasMatch(keyword) || keyword.contains('://')) return const [];
    }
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
    final pictures=<String,Uri>{};
    for (final row in _rows(body['cate2Info'])) {
      final key = _str(row['cate2Id']), title = _str(row['cate2Name']);
      if (!RegExp(r'^\d{1,12}$').hasMatch(key) || title.isEmpty) continue;
      final top = groups[_str(row['cate1Id'])] ?? '其他';
      result[key] = '$top · $title'.replaceAll('&amp;','&');
      for (final field in const ['icon','smallIcon','pic']) { _areaPicture(pictures,key,row[field]); }
    }
    return AreaLabels(result,pictures);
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
        if (!DouyuAddress.number(rid)) continue;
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
    String route, {
    required bool includeHevc,
  }) async {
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
          'hevc': includeHevc ? '1' : '0',
          'fa': '0',
          'ive': '0',
          'ver': 'Douyu_new',
          'iar': '0',
        },
      ),
    );
    if (source is AccountContext && version != source.generation) {
      throw const Failure(Problem.cancelled,'斗鱼账号已更新，请重新选线');
    }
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
    final details=await _roomDetails(room.id);
    final state=_broadcast(details);
    final target=_statusCard(room,state,details,batch:false);
    if (state==Broadcast.offline) throw Failure(Problem.offline,'主播已下播',roomDetails:target);
    return variant(target, level: '-1', route: '', codec: codec);
  }

  @override
  Future<StreamInfo> recover(Room room,{required String level,required String route,
      required String codec}) async {
    final fresh=await status(room);
    if (fresh.status==Broadcast.offline) {
      throw Failure(Problem.offline,'主播已下播',roomDetails:fresh);
    }
    // A link can be reassigned. A retry or a recording must not move to
    // another presenter, a new show or a rerun under the same spelling.
    if (fresh.chatRoom!=room.chatRoom || fresh.status!=room.status ||
        room.userId.isNotEmpty && room.userId!=fresh.userId ||
        room.started!=null && fresh.started!=room.started) {
      throw Failure(Problem.unavailable,'直播场次已变化，请刷新房间',roomDetails:fresh);
    }
    return variant(fresh,level:level,route:route,codec:codec);
  }

  @override
  Future<StreamInfo> variant(
    Room room, {
    required String level,
    required String route,
    required String codec,
  }) async {
    final canonical=room.chatRoom.value;
    if (room.id.source!=id || !DouyuAddress.number(canonical)) {
      throw const Failure(Problem.malformed,'斗鱼房间编号异常');
    }
    final tier=level.isEmpty?'-1':level;
    // The extended response can contain both encodings. Auto keeps the
    // primary first, but must expose a remembered HEVC line for selection.
    final extended=codec=='h265' || codec=='auto';
    Json stream;
    try {
      stream=await _stream(canonical,tier,route,includeHevc:extended);
    } on Failure catch (e) {
      if (!extended || e.kind!=Problem.unavailable) rethrow;
      stream=await _stream(canonical,tier,route,includeHevc:false);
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
          final result=await Douyu(public,refreshLines:refreshLines).variant(room,level:tier,route:route,codec:codec);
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
    final timed = refreshLines?.call() == true;
    Line line(Uri uri) {
      final path=uri.path.toLowerCase();
      final encoding=uri==other || RegExp(r'_\d+h\.(flv|m3u8)$').hasMatch(path)?'hevc':
        RegExp(r'_\d+\.(flv|m3u8)$').hasMatch(path)?'avc':'';
      return Line(uri,validity:_MediaDeadlines.of('douyu',uri,periodic:timed),quality:levels[selected]??(selected=='0'?'原画':'自动'),codec:encoding,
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

  // A batch is a partial status snapshot, not a replacement for profile data.
  // Refreshing the saved row also feeds recording and live alerts.
  static String _field(Object? value, String previous) {
    if (value is! String && value is! int) return previous;
    final next = value.toString().trim();
    return next.isEmpty || next == 'null' ? previous : next;
  }

  static DateTime? _started(Json row) {
    final seconds = int.tryParse(_str(row['show_time']));
    if (seconds != null && seconds > 0 && seconds < 10000000000) {
      return DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    }
    final value = _str(row['start_time']);
    if (value.startsWith('0000-')) return null;
    return DateTime.tryParse(value);
  }

  static Room _statusCard(Room room, Broadcast state, Json row, {required bool batch}) {
    final live = state == Broadcast.live;
    final canonical=batch?room.id.value:_str(row['room_id']);
    final owner=batch?room.userId:_field(row['owner_uid'],room.userId);
    final start=_started(row);
    final continued=live && room.status==Broadcast.live &&
        (room.facts==null || room.chatRoom.value==canonical) &&
        (room.userId.isEmpty || room.userId==owner) &&
        (start==null || room.started==null || start.isAtSameMomentAs(room.started!));
    final hot = Room.count(_map(row['room_biz_all'])['hot']) ?? Room.count(row['hot']);
    final newName = batch ? room.name :
        _field(row['owner_name'], _field(row['nickname'], room.name));
    final newTitle = batch ? room.title : _field(row['room_name'],room.title);
    final group = batch ? room.group :
        _field(row['second_lvl_name'], _field(row['cate2_name'],room.group));
    final area = batch ? room.areaId :
        _field(row['cate2_id'], _field(row['cate_id'],room.areaId));
    return Room(
      room.id,
      name: newName,
      title: newTitle,
      group: group,
      areaId: area,
      userId:owner,link:room.id.publicPage,
      facts:LiveRoomFacts(channel:canonical,anchorId:owner),
      avatar: batch ? room.avatar : _picture(row['owner_avatar'],avatar:true) ?? room.avatar,
      cover: _picture(row[batch ? 'roomCover' : 'room_pic']) ?? room.cover,
      listingNotice: room.listingNotice == ListingNotice.carousel && state != Broadcast.replay
          ? null : room.listingNotice,
      popularity: live ? (hot ?? (continued ? room.popularity : null)) : null,
      online: continued ? room.online : null,
      started:live?start??(continued?room.started:null):null,
      status: state,
    );
  }

  @override
  Future<Map<RoomId, Room>> statusBatch(List<Room> cards) async {
    final selected = {
      for (final r in cards)
        if (r.id.source==id && DouyuAddress.number(r.id.value) &&
            r.id==r.chatRoom && !_numbers.containsKey(r.id)) r.id.value:r,
    };
    if (selected.length < 2 || selected.length > 20) return {};
    final transport = http;
    final public = transport is AccountContext ? transport.anonymous : transport;
    final response = jsonDecode(await public.read(
      Uri.https(_host,'/wgapi/live/webbackends/hoverRoomInfo',{'rids':selected.keys.join(',')}),
      headers: _headers(), maxBytes: 1024*1024,
    ));
    if (response is! Json || _str(response['code']) != '0') return {};
    final rows = response['data'];
    if (rows is! List || rows.length > 20) return {};
    final seen = <RoomId>{};
    final updates = <RoomId, Room>{};
    for (final row in rows.whereType<Json>()) {
      final current = selected[_str(row['roomId'])];
      if (current == null) continue;
      if (!seen.add(current.id)) {
        updates.remove(current.id);
        continue;
      }
      if ([row['is_out_live'],row['out_live_type']].any((n) => n != null && _str(n) != '0')) {
        continue;
      }
      final state = _str(row['showStatus']);
      final loop = _str(row['videoLoop']);
      Broadcast status;
      if (state == '1' && (loop == '1' || loop == '0')) {
        status = loop == '1' ? Broadcast.replay : Broadcast.live;
      } else if (state == '2' && (row['videoLoop'] == null || loop == '0') &&
          current.status != Broadcast.replay && current.listingNotice != ListingNotice.carousel) {
        status = Broadcast.offline;
      } else {
        continue;
      }
      updates[current.id] = _statusCard(current,status,row,batch:true);
    }
    return updates;
  }

  @override
  Future<Room> status(Room room) async {
    final d=await _roomDetails(room.id);
    return _statusCard(room,_broadcast(d),d,batch:false);
  }
}
