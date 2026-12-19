part of 'astra_providers.dart';

/// One control socket per media grant. A timed-out resolution can finish
/// after its caller has left, so unclaimed grants also expire locally.
final class _ControlLease implements MediaLease {
  _ControlLease(this.channel) {
    // A synchronous send failure can precede subscription to the grant.
    _ready.future.ignore();
    _abandoned = Timer(const Duration(seconds:30), close);
  }

  static Future<_ControlLease> connect(Sockets sockets, Uri url, Map<String,String> headers) async {
    final duplex = await sockets.dial(url, headers:headers);
    if (duplex is! TextDuplex) {
      await duplex.close();
      throw const Failure(Problem.unsupported, '客户端缺少文本控制通道');
    }
    return _ControlLease(duplex);
  }

  final TextDuplex channel;
  void Function()? onEnd;
  final _ready = Completer<Json>();
  late final Timer _abandoned;
  Timer? _heartbeat;
  StreamSubscription<List<int>>? _input;
  LocalPlaylist? _playlist;
  int _holders = 0;
  bool _closed = false;

  void bind(LocalPlaylist playlist) {
    if (_closed) {
      unawaited(playlist.close());
      throw const Failure(Problem.transport, '直播连接已断开');
    }
    _playlist = playlist;
  }

  void send(Json packet) {
    if (!_closed) channel.sendText(jsonEncode(packet));
  }

  void repeat(int seconds, Json packet) {
    if (seconds < 1 || seconds > 300) throw const FormatException('心跳时间异常');
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(Duration(seconds:seconds), (_) {
      try { send(packet); } catch (_) { close(); }
    });
  }

  Future<Json> receive(Json? Function(Json) parse, {List<Json> initial = const []}) async {
    try {
      _input = channel.frames.timeout(const Duration(seconds:90)).listen((bytes) {
        if (_closed) return;
        try {
          if (bytes.length > 2097152) throw const FormatException();
          final item = parse(_map(jsonDecode(utf8.decode(bytes))));
          if (item != null && !_ready.isCompleted) _ready.complete(item);
        } catch (error) {
          if (!_ready.isCompleted) _ready.completeError(error);
          close();
        }
      },onDone:close,onError:(Object _) => close(), cancelOnError:true);
      for (final item in initial) { send(item); }
      return await _ready.future.timeout(const Duration(seconds:12));
    } catch (_) {
      close();
      rethrow;
    }
  }

  @override
  void Function() acquire() {
    if (_closed) throw const Failure(Problem.transport,'直播连接已结束，请刷新');
    _abandoned.cancel();
    _holders++;
    var released = false;
    return () {
      if (released) return;
      released = true;
      if (--_holders == 0) close();
    };
  }

  void close() {
    if (_closed) return;
    _closed = true;
    final callback = onEnd;
    onEnd = null;
    callback?.call();
    _abandoned.cancel();
    _heartbeat?.cancel();
    if (!_ready.isCompleted) {
      _ready.completeError(const Failure(Problem.transport,'直播控制连接已断开'));
    }
    unawaited(_shutdown());
  }

  Future<void> _shutdown() async {
    try { await _playlist?.close(); } catch (_) {}
    try { await _input?.cancel(); } catch (_) {}
    try { await channel.close(); } catch (_) {}
  }
}

class Fc2Live extends _DirectorySite with _FixedSections,_PagedDirectory,_PagedSearch implements SharedRoomSource {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  Fc2Live(Transport web, this.sockets) : super(web,'fc2live','FC2 Live','live.fc2.com');
  final Sockets sockets;
  static const _locales={'en','es','de','fr','id','ja','ko','pt','ru','th','tw','vi','zh'};
  static const _english={'1':'Idle Chat','2':'Game / Work','4':'Video','9':'Audio','5':'Other'};
  late final _snapshot=_PublicSnapshot(this,_list,lifetime:const Duration(seconds:40));

  @override
  bool valid(String value)=>RegExp(r'^[1-9]\d{0,11}$').hasMatch(value);
  @override
  String? pathId(Uri uri) {
    if (uri.host!=home || uri.hasPort || uri.userInfo.isNotEmpty || uri.hasFragment) return null;
    final parts=uri.pathSegments.where((part)=>part.isNotEmpty).toList();
    if (parts.length==1 || parts.length==2 && _locales.contains(parts.first.toLowerCase())) return parts.last;
    return null;
  }
  @override Future<Room> resolveSharedRoom(Room candidate)=>status(candidate);

  static DateTime? _started(Object? raw) {
    final ms=_number(raw);
    return ms>=946684800000 && ms<=4102444800000?DateTime.fromMillisecondsSinceEpoch(ms,isUtc:true):null;
  }

  static String _show(DateTime? start)=>start==null?'':'start-'+start.millisecondsSinceEpoch.toString();

  static ListingNotice? _limit(Json row,{required bool member}) {
    if (member && _str(row['is_limited'])!='0') return ListingNotice.restricted;
    final fields=member?const ['fee','ticketid','ticket_only']:const ['pay','tid'];
    if (fields.any((field)=>_number(row[field])>0)) return ListingNotice.paid;
    if (fields.any((field)=>_str(row[field])!='0') || _str(row[member?'login_only':'login'])!='0') {
      return ListingNotice.restricted;
    }
    return null;
  }

  Future<Json> _api(String name, Map<String,String> fields) async {
    final raw = await http.read(Uri.https(home,name),
      headers:{...headers,'Origin':'https://' + home},form:fields,maxBytes:8388608);
    return _map(jsonDecode(raw));
  }

  String _category(Json row) {
    final code=DirectoryArea(id,_str(row['category']));
    return code.valid && code.code!='all'?code.code:'';
  }

  Future<List<Room>> _list() async {
    final response=await _api('/contents/allchannellist.php',{});
    final rows=response['channel'];
    if (rows is! List || rows.length>1000 || _number(response['time'])<1) {
      throw const Failure(Problem.malformed,'FC2 目录未开放');
    }
    final list=<RoomId,Room>{};
    for (final row in _rows(rows)) {
      final key=_str(row['id']);
      if (!valid(key) || _number(row['type'])!=1 || _number(row['adult'])!=0) continue;
      final category=_category(row);
      final name=_firstLabel([_htmlChatText(_str(row['name'])),key]);
      final start=_started(row['start_time']);
      final notice=_limit(row,member:false);
      final ref=RoomId(id,key);
      list.putIfAbsent(ref,()=>Room(ref,name:name,title:_firstLabel([_htmlChatText(_str(row['title'])),name]),
          areaId:category,group:_labels[category]??'',
          online:Room.count(row['count']),facts:_sessionTotals(key,row['total']),
          cover:notice==null?_webUrl(row['image']):null,listingNotice:notice,
          status:Broadcast.live,started:start,broadcastId:_show(start)));
    }
    return list.values.toList();
  }

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);
  @override Future<List<Room>> _sectionPage(String code,int page)=>_directoryRooms(code,page);

  @override
  RoomQuery openDirectory({String? area}) {
    final tab=DirectoryArea(id,area??'all');
    if (!tab.valid) throw const Failure(Problem.unavailable,'分区已变更，请刷新');
    return _searchWindow(() async {
      final list=await _snapshot.read();
      return tab.code=='all'?list:list.where((r)=>r.areaId==tab.code).toList();
    },size:40);
  }

  @override
  RoomQuery openRoomSearch(String text)=>_searchWindow(() async {
    final room=recognize(text)??(valid(text)?stub(text):null);
    if (room!=null) return [await status(room)];
    if (!_searchWords(text,limit:200)) return const [];
    final term=text.toLowerCase();
    final list=await _snapshot.read();
    return list.where((r)=>_containsQuery(r,term,group:true) ||
        (_english[r.areaId]??'').toLowerCase().contains(term)).toList();
  },size:40);

  Future<(Room,Json)> _inspect(Room room) async {
    if (room.id.source!=id || !valid(room.id.value)) throw const Failure(Problem.malformed,'房间标识无效');
    final raw=await _api('/api/memberApi.php',
        {'channel':'1','profile':'1','user':'1','streamid':room.id.value});
    final data=_map(raw['data']),info=_map(data['channel_data']),user=_map(data['profile_data']);
    final owner=_str(user['userid']);
    if (_number(raw['status'])!=1 || _str(info['channelid'])!=room.id.value ||
        data['profile_data']!=null && (owner.isEmpty || owner=='0')) {
      throw const Failure(Problem.unavailable,'未找到 FC2 频道');
    }
    if (room.userId.isNotEmpty && owner.isNotEmpty && room.userId!=owner) {
      throw const Failure(Problem.unavailable,'直播场次已变化，请刷新房间');
    }
    final category=_category(info);
    final state=switch (_str(info['is_publish'])) {
      '1'=>Broadcast.live,'0'=>Broadcast.offline,_=>Broadcast.unknown,
    };
    final live=state==Broadcast.live;
    final start=live?_started(info['start']):null;
    final notice=live?(_str(info['adult'])!='0'?ListingNotice.restricted:_limit(info,member:true)):null;
    final name=_firstLabel([_htmlChatText(_str(user['name'])),_htmlChatText(_str(info['tname'])),
        if (!room.lookupHint) room.name,room.id.value]);
    return (Room(room.id,name:name,userId:owner,areaId:category,group:_labels[category]??'',
        title:_firstLabel([_htmlChatText(_str(info['title'])),name]),
        avatar:_webUrl(user['icon'])??_webUrl(user['image'])??room.avatar,
        cover:notice==null?_webUrl(info['image']):null,listingNotice:notice,
        online:live?Room.count(info['count']):null,started:start,status:state,broadcastId:_show(start),
        facts:LiveRoomFacts(channel:room.id.value,anchorId:owner,
            introduction:_RegionalSite.bio(info['info']),totalViewers:live?Room.count(info['total']):null)),info);
  }

  @override
  Future<Room> status(Room room) async => (await _inspect(room)).$1;

  Future<(Uri,Map<String,String>)> grant(Room room, Json info) async {
    final key = room.id.value, version = _str(info['version']);
    if (version.isEmpty || version.length > 256 ||
        ['is_limited','fee','ticketid','ticket_only','login_only','adult'].any((k) => _str(info[k]) != '0')) {
      throw const Failure(Problem.unsupported,'仅支持公开免费场次');
    }
    final raw = await _api('/api/getControlServer.php',{
      'channel_id':key,'mode':'play','orz':'','channel_version':version,
      'client_version':'2.1.0\n [1]', 'client_type':'pc', 'client_app':'browser_hls', 'ipv6':'',
    });
    final endpoint = Uri.tryParse(_str(raw['url']));
    final session = _str(raw['orz_raw']), token = _str(raw['control_token']);
    if (_str(raw['status']) != '0' || endpoint == null || endpoint.scheme != 'wss' ||
        !_atHost(endpoint.host,home) || endpoint.userInfo.isNotEmpty || endpoint.hasFragment ||
        endpoint.path != '/control/channels/$key' || endpoint.hasQuery ||
        !RegExp(r'^[a-zA-Z0-9._~-]{1,256}$').hasMatch(session) ||
        token.isEmpty || token.length > 4096) {
      throw const Failure(Problem.unavailable,'FC2 未分配频道连接');
    }
    return (endpoint.replace(queryParameters:{'control_token':token}),
        {...headers, 'Origin':'https://' + home,'Cookie':'l_ortkn=$session'});
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final (profile,info) = await _inspect(room);
    if (profile.status == Broadcast.offline) throw const Failure(Problem.offline,'频道未开播');
    if (profile.status != Broadcast.live) throw const Failure(Problem.unavailable,'频道状态未知');
    if (profile.listingNotice!=null) throw const Failure(Problem.unsupported,'仅支持公开免费场次');
    final (endpoint,request) = await grant(profile,info);
    final control = await _ControlLease.connect(sockets,endpoint,request);
    try {
      var requested = false;
      final response = await control.receive((event) {
        if (event['name'] == 'connect_complete' && !requested) {
          requested = true;
          control.send({'name':'get_hls_information','arguments':<String,Object?>{},'id':1});
        }
        if (event['name'] == 'control_disconnection') {
          throw const Failure(Problem.transport,'FC2 已断开频道');
        }
        if (requested && event['name'] == '_response_' && event['id'] == 1) {
          return _map(event['arguments']);
        }
        return null;
      });
      if (_str(response['status']) != '0') throw const Failure(Problem.unavailable,'未取得 FC2 清单');
      final available=<int,Uri>{};
      for (final family in ['playlists','playlists_middle_latency','playlists_high_latency']) {
        final choices = _rows(response[family]).take(32).toList()
            ..sort((a,b) => _number(a['mode']).compareTo(_number(b['mode'])));
        for (final item in choices) {
          final uri = _webUrl(item['url']), mode = int.tryParse(_str(item['mode']));
          if (mode == null || mode < 0 || mode > 999 || _str(item['status']) != '0' ||
              uri == null || uri.scheme != 'https' || !_atHost(uri.host,home) || uri.hasFragment) continue;
          final file = mode < 10 ? 'master_playlist' : 'playlist';
          if (uri.path != '/a/stream/' + room.id.value + '/$mode/$file' ||
              ['c','d'].any((k) => (uri.queryParameters[k]?.length ?? 0) < 1 ||
                  uri.queryParameters[k]!.length > 1024) ||
              (mode < 10 && !RegExp(r'^\d{1,3}(?:,\d{1,3}){0,15}$').hasMatch(uri.queryParameters['targets'] ?? '')) ||
              uri.port!=443 || available.containsValue(uri)) continue;
          available.putIfAbsent(mode,()=>uri);
        }
      }
      // The tens digit names a quality. The units digit selects the
      // delivery delay. Don't conflate a higher delay with a better picture.
      const tiers=<int,String>{50:'超清 3M（β）',40:'超清 2M',30:'高清',20:'标清',10:'流畅',0:'自动',90:'仅音频'};
      final lines=<Line>[];
      final mediaHeaders={...headers,'Origin':'https://'+home,'Referer':'https://'+home+'/'+room.id.value+'/'};
      for (final tier in tiers.entries) {
        final automatic=tier.key==0;
        final offsets=automatic?const [0,1,2]:const [1,0,2];
        for (final offset in offsets) {
          final mode=tier.key+offset;
          final url=available[mode];
          if (url==null) continue;
          lines.add(Line(url,label:'hls',formatId:'hls',quality:tier.value,
              qualityId:automatic?'auto':tier.key.toString(),routeId:'mode.'+mode.toString(),
              qualityAliases:[if (automatic) '自适应 HLS'],audioOnly:tier.key==90,
              headers:mediaHeaders,lease:control));
        }
      }
      return StreamInfo(profile,lines);
    } catch (_) {
      control.close();
      rethrow;
    }
  }
}
