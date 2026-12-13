part of 'astra_providers.dart';

class Twitch extends _DirectorySite {
  Twitch(Transport web) : super(web, 'twitch', 'Twitch', 'www.twitch.tv');
  static final _random = Random.secure();
  static String _session() => List.generate(16, (_) =>
      _random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  final _device = _session();
  final _pages = <(String,int),String>{};
  int _feed = 0, _query = 0;

  @override
  Set<Capability> get capabilities => {...super.capabilities,Capability.chat};

  @override
  bool valid(String value) => RegExp(r'^[\w]{1,25}$').hasMatch(value) &&
      !const {'directory','downloads','settings','subscriptions','turbo','inventory','videos',
        'search','login','signup','jobs','p','store','wallet','friends','drops','prime'}
        .contains(value.toLowerCase());
  @override
  String? pathId(Uri uri) {
    if (![home,'twitch.tv','m.twitch.tv','player.twitch.tv'].contains(uri.host)) return null;
    final name = uri.host == 'player.twitch.tv' ? uri.queryParameters['channel'] : uri.pathSegments.firstOrNull;
    return name?.toLowerCase();
  }

  Future<Json> _gql(Json operation) async {
    final transport = http;
    if (transport is! JsonPoster) throw const Failure(Problem.unsupported,'缺少 GraphQL 请求支持');
    final response = await (transport as JsonPoster).postJson(
        Uri.https('gql.twitch.tv','/gql'), operation, headers:{
          ...headers, 'Origin':'https://' + home, 'Device-ID':_device,
          'Client-ID':const String.fromEnvironment('TWITCH_CLIENT_ID',
              defaultValue:'kimne78kx3ncx6brgo4mv6wki5h1ko'),
        });
    final body = _map(jsonDecode(response));
    if (body['data'] is! Json || body['errors'] is List && (body['errors'] as List).isNotEmpty) {
      if (_rows(body['errors']).any((e) => _str(e['message']).toLowerCase().contains('integrity'))) {
        throw const Failure(Problem.login,'Twitch 要求验证浏览器会话');
      }
      throw const Failure(Problem.unavailable,'Twitch 未返回频道信息');
    }
    return _map(body['data']);
  }

  Json _operation(String name, String digest, Json variables) => {
    'operationName':name,'variables':variables,
    'extensions':{'persistedQuery':{'version':1,'sha256Hash':digest}},
  };

  Room? _channel(Json user) {
    final login = _str(user['login']).toLowerCase();
    if (!valid(login)) return null;
    final stream = _map(user['stream']), last = _map(user['lastBroadcast']);
    final game = _map(stream['game']);
    final cover = _str(stream['previewImageURL']).replaceAll('{width}','640').replaceAll('{height}','360');
    final title = _firstLabel([stream['title'], _map(user['broadcastSettings'])['title'], last['title']]);
    final status = switch (_str(stream['type']).toLowerCase()) {
      'rerun' => Broadcast.replay,
      'live' => Broadcast.live,
      _ => stream.isEmpty ? Broadcast.offline : Broadcast.unknown,
    };
    return Room(RoomId(id,login), name:_firstLabel([user['displayName'],login]), title:title,
      userId:login, avatar:_webUrl(user['profileImageURL']),cover:_webUrl(cover),
      group:_firstLabel([game['displayName'],game['name']]),status:status,
      started:_time(stream['createdAt'] ?? (stream.isNotEmpty && stream['id'] == last['id'] ? last['startedAt'] : null)));
  }

  Future<List<Room>> _directory(int page, String text) async {
    final browse = text.isEmpty;
    if (page == 1) {
      if (browse) { _feed++; } else { _query++; }
      _pages.removeWhere((key,_) => key.$1.isEmpty == browse);
    }
    final generation = browse ? _feed : _query;
    final cursor = _pages[(text,page)];
    if (page != 1 && cursor == null) return [];
    final result = browse ? await _gql({
      'query':r'''query TopLive($after:Cursor) {
        streams(first:30,after:$after) {
          edges { cursor node { id title type createdAt previewImageURL(width:640,height:360)
            broadcaster { login displayName profileImageURL(width:150) }
            game { name displayName } } }
          pageInfo { hasNextPage }
        }
      }''',
      'variables':{'after':cursor},
    }) : await _gql(_operation('SearchResultsPage_SearchResults',
        '7f3580f6ac6cd8aa1424cff7c974a07143827d6fa36bba1b54318fe7f0b68dc5',{
      'query':text,'platform':'web','includeIsDJ':true,'requestID':_session(),
      'options':{'shouldSkipDiscoveryControl':false,
        'targets':cursor == null ? null : [{'index':'CHANNEL','cursor':cursor}]},
    }));
    final feed = browse ? _map(result['streams']) : _map(_map(result['searchFor'])['channels']);
    final rows = _rows(feed['edges']);
    final next = _str(rows.lastOrNull?['cursor']);
    if (next.isNotEmpty && next != cursor && generation == (browse ? _feed : _query) &&
        _map(feed['pageInfo'])['hasNextPage'] != false && page < 150) {
      _pages[(text,page + 1)] = next;
    }
    final rooms = <Room>[];
    for (final edge in rows) {
      final stream = _map(edge['node']);
      final room = _channel(browse ? {..._map(stream['broadcaster']),'stream':stream} : _map(edge['item']));
      if (room != null) rooms.add(room);
    }
    return rooms;
  }

  @override
  Future<List<Room>> directory(int page) => _directory(page,'');
  @override
  Future<List<Room>> search(String text, int page) async {
    final room = recognize(text);
    if (room != null) return page == 1 ? [room] : [];
    return _directory(page,text);
  }

  Future<List<Json>> _users(List<String> logins) async {
    final result = await _gql({
      'query':r'''query Lookup($logins:[String!]!) {
        users(logins:$logins) {
          login displayName profileImageURL(width:150) lastBroadcast {title}
          stream { id type title createdAt restriction {type} previewImageURL(width:640,height:360)
            game {name displayName} }
        }
      }''',
      'variables':{'logins':logins},
    });
    return _rows(result['users']);
  }

  @override
  Future<Map<RoomId,Room>> statusBatch(List<Room> rooms) async {
    final ids = {for (final room in rooms) if (room.id.source == id && valid(room.id.value)) room.id};
    if (ids.isEmpty) return {};
    final users = await _users(ids.take(20).map((k) => k.value.toLowerCase()).toList());
    final result = <RoomId,Room>{};
    final duplicate=<RoomId>{};
    for (final user in users) {
      if (!user.containsKey('stream') || user['stream']!=null && user['stream'] is! Map) continue;
      final value = _channel(user);
      if (value==null || !ids.contains(value.id) || duplicate.contains(value.id) ||
          value.status==Broadcast.unknown || user['stream']!=null && value.status==Broadcast.offline) continue;
      if (result.containsKey(value.id)) {
        duplicate.add(value.id);
        result.remove(value.id);
        continue;
      }
      final old=rooms.firstWhere((r)=>r.id==value.id);
      result[value.id]=Room(old.id,name:value.name,title:value.title.isEmpty?old.title:value.title,
        userId:value.userId,avatar:value.avatar??old.avatar,cover:value.cover??old.cover,
        group:value.group.isEmpty?old.group:value.group,link:old.link,status:value.status,
        started:value.status==Broadcast.offline?null:value.started);
    }
    return result;
  }
  @override
  Future<Room> status(Room room) async => (await statusBatch([room]))[room.id] ??
      (throw const Failure(Problem.unavailable,'未找到 Twitch 频道'));

  @override
  Future<StreamInfo> detail(Room room) async {
    final login = room.id.value.toLowerCase();
    final user = (await _users([login])).firstOrNull;
    final current = user == null ? null : _channel(user);
    if (user == null || current == null || current.id != room.id) throw const Failure(Problem.unavailable,'频道不存在');
    if (current.status == Broadcast.offline) throw const Failure(Problem.offline,'频道未开播');
    if (_map(user['stream'])['restriction'] != null) throw const Failure(Problem.login,'当前场次需要观看资格');
    final raw = await _gql(_operation('PlaybackAccessToken',
        'ed230aa1e33e07eebb8928504583da78a5173989fadfb1ac94be06a04f3cdbe9',{
      'login': login, 'isLive':true, 'playerType':'site', 'platform':'site',
      'isVod':false, 'vodID':'', 'isClip':false, 'clipID':'',
    }));
    final grant = _map(raw['streamPlaybackAccessToken']);
    final token = _str(grant['value']), signature = _str(grant['signature']);
    final claims = _map(_jsonAt(token,0));
    if (token.isEmpty || signature.isEmpty || (claims['channel'] != null && claims['channel'] != login) ||
        _map(claims['authorization'])['forbidden'] == true) {
      throw const Failure(Problem.login,'未取得 Twitch 观看资格');
    }
    final uri = Uri.https('usher.ttvnw.net','/api/channel/hls/$login.m3u8',{
      'allow_source':'true','playlist_include_framerate':'true','player_backend':'mediaplayer',
      'platform':'web','play_session_id':_session(),'supported_codecs':'h264',
      'p':_random.nextInt(10000000).toString(),'token':token,'sig':signature,
    });
    return StreamInfo(current,[Line(uri,quality:'自动',label:'hls',
        headers:{...headers,'Origin':'https://' + home,'Referer':'https://$home/$login'})]);
  }
}
