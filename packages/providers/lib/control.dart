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

class Fc2Live extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  Fc2Live(Transport web, this.sockets) : super(web,'fc2live','FC2 Live','live.fc2.com');
  final Sockets sockets;
  List<Room> _feed = [];
  DateTime? _fetched;

  @override
  bool valid(String value) => RegExp(r'^[1-9]\d{0,11}$').hasMatch(value);
  @override
  String? pathId(Uri uri) {
    if (uri.host != home) return null;
    final parts = uri.pathSegments.where((v) => v.isNotEmpty).toList();
    if (parts.length == 1 || (parts.length == 2 &&
        RegExp(r'^[A-Za-z]{2}(?:-[A-Za-z]{2})?$').hasMatch(parts.first))) return parts.last;
    return null;
  }

  Future<Json> _api(String name, Map<String,String> fields) async {
    final raw = await http.read(Uri.https(home,name),
      headers:{...headers,'Origin':'https://' + home},form:fields,maxBytes:8388608);
    return _map(jsonDecode(raw));
  }

  Future<List<Room>> _list() async {
    if (_fetched != null && DateTime.now().difference(_fetched!) < const Duration(seconds:40)) return _feed;
    final response = await _api('/contents/allchannellist.php',{});
    if (response['channel'] is! List) throw const Failure(Problem.unavailable,'FC2 目录未开放');
    final list = <Room>[];
    for (final row in _rows(response['channel']).take(1000)) {
      final key = _str(row['id']);
      if (!valid(key) || _number(row['type']) != 1 || _number(row['adult']) != 0) continue;
      list.add(Room(RoomId(id,key), name:_firstLabel([row['name'],key]),
        title:_str(row['title']), cover:_webUrl(row['image']),
        status:Broadcast.live, started:_time(row['start'])));
    }
    _fetched = DateTime.now();
    return _feed = list;
  }
  @override
  Future<List<Room>> directory(int page) async =>
      (await _list()).skip((page - 1) * 40).take(40).toList();

  @override
  Future<List<Room>> search(String text, int page) async {
    final room = recognize(text) ?? (valid(text) ? stub(text) : null);
    if (room != null) return page == 1 ? [room] : [];
    final word = text.toLowerCase();
    return (await _list()).where((room) => (room.title + ' ' + room.name)
        .toLowerCase().contains(word)).skip((page-1)*40).take(40).toList();
  }

  Future<(Room, Json)> _inspect(Room room) async {
    final raw = await _api('/api/memberApi.php',
      {'channel':'1','profile':'1','user':'1','streamid':room.id.value});
    final data = _map(raw['data']), info = _map(data['channel_data']), user = _map(data['profile_data']);
    if (_number(raw['status']) != 1 || _str(info['channelid']) != room.id.value) {
      throw const Failure(Problem.unavailable,'未找到 FC2 频道');
    }
    final live = _str(info['is_publish']);
    return (Room(room.id, name:_firstLabel([user['name'],info['tname'],room.name]),
      title:_str(info['title']), userId:_str(user['userid']),
      avatar:_webUrl(user['icon'] ?? user['image']),cover:_webUrl(info['image']),
      status:live == '1' ? Broadcast.live : live == '0' ? Broadcast.offline : Broadcast.unknown,
      started:live == '1' ? _time(info['start']) : null),info);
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
      final lines = <Line>[];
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
              lines.any((l) => l.uri == uri)) continue;
          final quality = switch (mode ~/ 10) {
            0 => '自动', 1 => '流畅', 2 => '高清', 3 => '超清', 9 => '仅音频', _ => '档位 $mode',
          };
          lines.add(Line(uri, label:'hls', quality:quality, audioOnly:mode ~/ 10 == 9,
            headers:{...headers,'Referer':'https://' + home + '/' + room.id.value + '/'},lease:control));
        }
      }
      return StreamInfo(profile,lines);
    } catch (_) {
      control.close();
      rethrow;
    }
  }
}
