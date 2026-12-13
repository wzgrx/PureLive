part of 'astra_providers.dart';

class Niconico extends _DirectorySite {
  final _seats = <RoomId,List<_NicoSeat>>{};
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  Niconico(Transport web, this.sockets, this.relay, this.readDate)
      : super(web, 'niconico', 'Niconico', 'live.nicovideo.jp');
  final Sockets sockets;
  final PlaylistRelay relay;
  final DateTime Function(String) readDate;

  @override
  bool valid(String value) => RegExp(r'^(?:lv|ch|user/)[1-9]\d{0,18}$').hasMatch(value);

  @override
  String? pathId(Uri uri) {
    if (uri.host == 'nico.ms') return uri.pathSegments.firstOrNull;
    if ([home,'sp.' + home].contains(uri.host) && uri.path.startsWith('/watch/')) {
      return uri.path.substring(7);
    }
    if (['nicovideo.jp','www.nicovideo.jp','sp.nicovideo.jp'].contains(uri.host)) {
      return RegExp(r'^/(user/\d+)(?:/|$)').firstMatch(uri.path)?[1];
    }
    if (uri.host == 'ch.nicovideo.jp') {
      return RegExp(r'^/(?:channel/)?(ch\d+)(?:/|$)').firstMatch(uri.path)?[1];
    }
    return null;
  }

  Uri? _image(Object? raw) {
    final uri = _webUrl(raw);
    if (uri == null || uri.scheme != 'https' || uri.hasPort ||
        !['.nimg.jp','.nicovideo.jp'].any(uri.host.endsWith)) return null;
    return uri;
  }

  Future<List<Room>> _feed(int page, [String? word]) async {
    final root = word == null
      ? await data(home,'/front/api/pages/recent/v1/programs',
          {'tab':'common','offset':(page-1).toString(),'sortOrder':'recentDesc'})
      : await data(home,'/front/api/pages/search/v1/programs',
          {'keyword':word,'column':'main','status':'onair','page':page.toString(),'disableGrouping':'true'});
    final meta = _map(root['meta']);
    if (_number(meta['statusCode']) != 200 || meta['errorCode'] != 'OK') {
      throw const Failure(Problem.unavailable,'Niconico 目录暂不可用');
    }
    final cards = word == null ? root['data'] : _map(root['data'])['programs'];
    final result = <Room>[];
    for (final row in _rows(cards)) {
      final code = _str(row['nicoliveProgramId'] ?? row['id']);
      if (!valid(code) || !code.startsWith('lv') || (row['liveCycle'] ?? row['status']) != 'ON_AIR') continue;
      final owner = _map(row['programProvider'] ?? row['supplier']);
      final channel = _map(row['socialGroup']);
      final user = _str(owner['programProviderId'] ?? owner['id']);
      final identity = switch (row['providerType']) {
        'channel' => _str(channel['id']),
        'user' || 'community' => 'user/' + user,
        _ => code,
      };
      result.add(Room(RoomId(id,valid(identity) ? identity : code),
        title:_str(row['title']),name:_firstLabel([owner['name'],channel['name'],code]),
        cover:_image(row['flippedListingThumbnail']) ?? _image(row['listingThumbnail']),
        avatar:_image(owner['icon']) ?? _image(_map(owner['icons'])['uri150x150']) ?? _image(channel['thumbnailUrl']),
        userId:user,status:Broadcast.live,started:_time(row['beginAt'] ?? row['beginTime'])));
    }
    return result;
  }

  @override
  Future<List<Room>> directory(int page) => _feed(page);
  @override
  Future<List<Room>> search(String text, int page) async {
    final one = recognize(text) ?? (valid(text) ? stub(text) : null);
    if (one != null) return page == 1 ? [one] : [];
    return _feed(page,text);
  }

  Future<(Room, Json)> _watch(Room room) async {
    final page = await http.read(Uri.https(home, '/watch/' + room.id.value),
        headers:headers,maxBytes:8388608);
    final marker = RegExp(r'''<script\b[^>]*\bid=["']embedded-data["'][^>]*>''',
        caseSensitive:false).firstMatch(page)?[0];
    final raw = RegExp(r'''\bdata-props=(["'])(.*?)\1''',dotAll:true).firstMatch(marker ?? '')?[2];
    if (raw == null) throw const Failure(Problem.unavailable, '没有找到节目资料');
    final payload = raw.replaceAll('&quot;','"').replaceAll('&#34;','"')
        .replaceAll('&#39;',"'").replaceAll('&apos;',"'").replaceAll('&lt;','<')
        .replaceAll('&gt;','>').replaceAll('&amp;','&');
    final root = _map(jsonDecode(payload)), show = _map(root['program']);
    final user = _map(show['supplier']), group = _map(root['socialGroup']);
    final owner = _str(user['programProviderId']), program = _str(show['nicoliveProgramId']);
    final asked = room.id.value;
    final actual = asked.startsWith('ch') ? _str(group['id'])
        : asked.startsWith('user/') ? 'user/' + owner : program;
    if (actual != asked || !valid(program) || !program.startsWith('lv')) {
      throw const Failure(Problem.malformed,'节目与主播信息不一致');
    }
    final screenshot = _map(_map(show['screenshot'])['urlSet']), thumb = _map(show['thumbnail']);
    final state = switch (show['status']) {
      'ON_AIR' => Broadcast.live,
      'RELEASED' || 'ENDED' => Broadcast.offline,
      _ => Broadcast.unknown,
    };
    return (Room(room.id, name:_firstLabel([user['name'],group['name'],room.name]),
      title:_str(show['title']), userId:owner,status:state,
      started:state == Broadcast.live ? _time(show['beginTime']) : null,
      cover:_image(screenshot['middle']) ?? _image(thumb['large']) ?? room.cover,
      avatar:_image(_map(user['icons'])['uri150x150']) ?? _image(group['thumbnailImageUrl']) ?? room.avatar),root);
  }
  @override
  Future<Room> status(Room room) async => (await _watch(room)).$1;

  bool _accepted(Uri uri) => uri.scheme == 'https' && uri.host == 'livedelivery.dlive.nicovideo.jp' &&
      !uri.hasPort && !uri.hasFragment && uri.userInfo.isEmpty &&
      RegExp(r'^/hls/(?:playlists|segments|keys)/').hasMatch(uri.path) &&
      !RegExp(r'%(?:2e|2f|5c)', caseSensitive:false).hasMatch(uri.path);

  List<(String,String,DateTime?)> _jar(Json grant) {
    final entries = _rows(grant['cookies']);
    final jar = <(String,String,DateTime?)>[];
    var total = 0;
    for (final item in entries) {
      final name = _str(item['name']), value = _str(item['value']), path = _str(item['path']);
      total += name.length + value.length + path.length;
      if (total > 16384 || entries.length > 64 || name.length + value.length > 4096 ||
          item['secure'] != true || !['nicovideo.jp','.nicovideo.jp'].contains(item['domain']) ||
          !RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(name) || name.startsWith('__Host-') ||
          !RegExp(r'^/hls/[\w/-]+$').hasMatch(path) ||
          !RegExp(r'^[\x21-\x7e]*$').hasMatch(value) || RegExp(r'[;"\\]').hasMatch(value)) {
        throw const Failure(Problem.malformed,'播放授权格式异常');
      }
      final expires = item['expires'] == null ? null : readDate(_str(item['expires']));
      jar.add((path,'$name=$value',expires));
    }
    return jar..sort((a,b) => b.$1.length.compareTo(a.$1.length));
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final (profile, root) = await _watch(room);
    if (profile.status == Broadcast.offline) throw const Failure(Problem.offline,'节目暂未开播或已经结束');
    final access = _map(root['userProgramWatch']);
    final terms = _map(_map(root['programWatch'])['condition']);
    if (access['isCountryRestrictionTarget'] == true) throw const Failure(Problem.unsupported,'节目在当前地区不可用');
    if (terms['needLogin'] == true || access['canWatch'] != true || profile.status != Broadcast.live) {
      throw const Failure(Problem.login,'该节目需要观看资格');
    }
    final site = _map(root['site']);
    final endpoint = Uri.tryParse(_str(_map(site['relive'])['webSocketUrl']));
    final frontend = _number(site['frontendId']);
    if (endpoint == null || endpoint.scheme != 'wss' || endpoint.host != 'a.live2.nicovideo.jp' ||
        endpoint.userInfo.isNotEmpty || endpoint.hasPort || endpoint.hasFragment ||
        !RegExp(r'^/(?:unama/)?wsapi/v2/watch/[1-9]\d*$').hasMatch(endpoint.path) ||
        frontend < 1 || frontend > 9999) throw const Failure(Problem.malformed,'节目控制地址无效');
    final lease = await _ControlLease.connect(sockets,
        endpoint.replace(queryParameters:{...endpoint.queryParameters,'frontend_id':frontend.toString()}),
        {'Origin':'https://' + home});
    final comments = _NicoSeat();
    lease.onEnd = () {
      final seats = _seats[room.id];
      seats?.remove(comments);
      if (seats != null && seats.isEmpty) _seats.remove(room.id);
      comments.retire();
    };
    try {
      var cookies = <(String,String,DateTime?)>[];
      final first = await lease.receive((event) {
        final payload = _map(event['data']);
        switch (event['type']) {
          case 'ping':
            lease.send({'type':'pong'});
            lease.send({'type':'keepSeat'});
          case 'messageServer':
            comments.expose(_str(payload['viewUri']));
          case 'seat':
            lease.repeat(_number(payload['keepIntervalSec']), {'type':'keepSeat'});
          case 'error' || 'disconnect':
            throw const Failure(Problem.unavailable,'节目连接已结束');
          case 'stream':
            if (payload['protocol'] != 'hls') throw const Failure(Problem.malformed,'缺少 HLS');
            cookies = _jar(payload);
            return payload;
        }
        return null;
      }, initial:[
        {'type':'startWatching','data':{
          'stream':{'quality':'abr','protocol':'hls','latency':'high','chasePlay':false},
          'room':{'protocol':'webSocket','commentable':false},'reconnect':false,
        }},
        {'type':'getAkashic','data':{'chasePlay':false}},
      ]);
      final media = _webUrl(first['uri']);
      if (media == null || !_accepted(media) || !media.path.startsWith('/hls/playlists/') ||
          !media.path.endsWith('.m3u8')) throw const Failure(Problem.malformed,'节目清单无效');
      final playlist = await relay.open(media, accepts:_accepted, headers:(uri) {
        final now = DateTime.now();
        final pairs = <String>[];
        for (final (path,pair,expires) in cookies) {
          if (expires != null && !expires.isAfter(now)) continue;
          if (uri.path == path || uri.path.startsWith(path.endsWith('/') ? path : path + '/')) pairs.add(pair);
        }
        return {...headers,if (pairs.isNotEmpty) 'Cookie':pairs.join('; ')};
      });
      lease.bind(playlist);
      (_seats[room.id] ??= []).add(comments);
      return StreamInfo(profile,[Line(playlist.entry,label:'hls',quality:'自动',lease:lease)]);
    } catch (_) {
      lease.close();
      rethrow;
    }
  }
}
