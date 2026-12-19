part of 'astra_providers.dart';

class Niconico extends _DirectorySite with _FixedSections,_PagedDirectory,_PagedSearch
    implements SharedRoomSource {
  final _seats = <RoomId,List<_NicoSeat>>{};
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  Niconico(Transport web, this.sockets, this.relay, this.readDate)
      : super(web, 'niconico', 'Niconico', 'live.nicovideo.jp');
  final Sockets sockets;
  final PlaylistRelay relay;
  final DateTime Function(String) readDate;

  static final _program=RegExp(r'^lv[1-9]\d{0,17}$');
  static final _broadcaster=RegExp(r'^(?:ch|user/)[1-9]\d{0,18}$');
  static final _user=RegExp(r'^[1-9]\d{0,18}$');

  @override bool valid(String value)=>_program.hasMatch(value) || _broadcaster.hasMatch(value);

  @override
  String? pathId(Uri uri) {
    if (uri.userInfo.isNotEmpty || uri.hasPort || uri.toString().length>2048) return null;
    final path=uri.path.replaceFirst(RegExp(r'/$'),'');
    if (uri.host=='nico.ms') {
      final code=uri.pathSegments.firstOrNull;
      return code!=null && path=='/'+code && _program.hasMatch(code)?code:null;
    }
    if ([home,'sp.'+home].contains(uri.host) && path.startsWith('/watch/')) {
      final code=path.substring(7);
      return valid(code)?code:null;
    }
    if (const {'nicovideo.jp','www.nicovideo.jp','sp.nicovideo.jp'}.contains(uri.host)) {
      return RegExp(r'^/(user/[1-9]\d{0,18})(?:/[a-z_]+)?$').firstMatch(path)?[1];
    }
    if (uri.host=='ch.nicovideo.jp') {
      return RegExp(r'^/(?:channel/)?(ch[1-9]\d{0,18})(?:/[a-z_]+)?$').firstMatch(path)?[1];
    }
    return null;
  }

  Uri? _image(Object? raw) {
    final uri=_webUrl(raw);
    if (uri==null || uri.scheme!='https' || uri.hasPort || uri.hasFragment ||
        !['.nimg.jp','.nicovideo.jp'].any(uri.host.endsWith)) return null;
    return uri;
  }

  static String _identity(String program,Object? kind,String user,String channel) {
    if ((kind=='community' || kind=='user') && _user.hasMatch(user)) return 'user/'+user;
    if (kind=='channel' && channel.startsWith('ch') && _broadcaster.hasMatch(channel)) return channel;
    return program;
  }

  static DateTime? _start(Object? raw,{bool milliseconds=false}) {
    final tick=_number(raw);
    final ms=milliseconds?tick:tick*1000;
    return ms>=1000000000000 && ms<10000000000000?DateTime.fromMillisecondsSinceEpoch(ms,isUtc:true):null;
  }

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);
  @override Future<List<Room>> _sectionPage(String code,int page)=>_directoryRooms(code,page);
  @override
  RoomQuery openDirectory({String? area}) {
    final tab=DirectoryArea(id,area??'common');
    if (!tab.valid) throw const Failure(Problem.unavailable,'分区已变更，请刷新');
    return _numberedRooms(this,(page)=>_feed(page,tab:tab.code),limit:10000);
  }

  @override
  RoomQuery openRoomSearch(String text) {
    final direct=recognize(text)??(valid(text)?stub(text):null);
    if (direct!=null) return _searchWindow(() async=>[await resolveSharedRoom(direct)]);
    if (!_searchWords(text,limit:200)) return (_) async=>_noHits;
    return _numberedRooms(this,(page)=>_feed(page,word:text),limit:10000);
  }

  Future<RoomSearchPage> _feed(int page,{String? word,String? tab}) async {
    final searching=word!=null;
    final root=word==null
        ?await data(home,'/front/api/pages/recent/v1/programs',
            {'tab':tab??'common','offset':(page-1).toString(),'sortOrder':'recentDesc'})
        :await data(home,'/front/api/pages/search/v1/programs',
            {'keyword':word,'column':'main','status':'onair','page':page.toString(),'disableGrouping':'true'});
    final meta=_map(root['meta']);
    if (_number(meta['statusCode'])!=200 || meta['errorCode']!='OK') {
      throw const Failure(Problem.unavailable,'Niconico 目录暂不可用');
    }
    final payload=searching?_map(root['data']):meta;
    final cards=searching?payload['programs']:root['data'];
    final size=searching?40:70;
    final count=Room.count(payload['totalCount']);
    if (cards is! List || cards.length>size || count==null || count<cards.length) {
      throw const Failure(Problem.malformed,'Niconico 目录格式异常');
    }
    final result=<RoomId,Room>{};
    for (final row in _rows(cards)) {
      final code=_str(row[searching?'nicoliveProgramId':'id']);
      final link=_str(row['watchPageUrl']);
      if (!_program.hasMatch(code) || row[searching?'status':'liveCycle']!='ON_AIR' ||
          !_matchesLink(link,code)) continue;
      final owner=_map(row[searching?'supplier':'programProvider']);
      final channel=_map(row['socialGroup']);
      final user=_str(owner[searching?'programProviderId':'id']);
      final ref=RoomId(id,_identity(code,row['providerType'],user,_str(channel['id'])));
      final name=_firstLabel([owner['name'],channel['name'],code]);
      final payment=row[searching?'payment':'isPayProgram'];
      final notice=payment==true || payment is Json?ListingNotice.paid:
          row['isFollowerOnly']==true?ListingNotice.subscribers:null;
      result.putIfAbsent(ref,()=>Room(ref,title:_firstLabel([row['title'],name]),name:name,
          areaId:tab??'',group:_labels[tab]??'',
          cover:_image(row['flippedListingThumbnail'])??_image(row['listingThumbnail']),
          avatar:_image(owner['icon'])??_image(_map(owner['icons'])['uri150x150'])??_image(channel['thumbnailUrl']),
          facts:_sessionTotals(ref.value,_map(row['statistics'])['watchCount']),
          status:Broadcast.live,broadcastId:code,listingNotice:notice,
          userId:ref.value.startsWith('user/')?user:ref.value,
          started:_start(row[searching?'beginTime':'beginAt'],milliseconds:!searching)));
    }
    if (cards.isNotEmpty && result.isEmpty) throw const Failure(Problem.malformed,'Niconico 目录格式异常');
    return (rooms:result.values.toList(),more:count>page*size);
  }

  bool _matchesLink(String link,String expected) {
    if (link==expected) return true;
    final uri=Uri.tryParse(link);
    if (uri==null || !const {'https','http'}.contains(uri.scheme)) return false;
    try { return pathId(uri)==expected; } on FormatException { return false; }
  }

  Future<(Room,Json)> _watchPage(Room room) async {
    final asked=room.id.value;
    if (room.id.source!=id || !valid(asked)) throw const Failure(Problem.malformed,'房间标识无效');
    final page=await http.read(Uri.https(home,'/watch/'+asked),headers:headers,maxBytes:8388608);
    final script=htmlParser.parse(page).querySelectorAll('script#embedded-data[data-props]').singleOrNull;
    final payload=script?.attributes['data-props'];
    if (payload==null || payload.length>2097152) throw const Failure(Problem.unavailable,'没有找到节目资料');
    final root=_map(jsonDecode(payload)),show=_map(root['program']);
    final user=_map(show['supplier']),group=_map(root['socialGroup']);
    final program=_str(show['nicoliveProgramId']);
    final uid=user['supplierType']=='user'?_str(user['programProviderId']):'';
    final channel=group['type']=='channel'?_str(group['id']):'';
    if (!_program.hasMatch(program) || _program.hasMatch(asked) && asked!=program ||
        asked.startsWith('user/') && asked!='user/'+uid ||
        asked.startsWith('ch') && asked!=channel) {
      throw const Failure(Problem.malformed,'节目与主播信息不一致');
    }
    final key=_program.hasMatch(asked)?_identity(program,show['providerType'],uid,channel):asked;
    final on=show['status']=='ON_AIR';
    final state=switch (show['status']) {
      'ON_AIR'=>Broadcast.live,'RELEASED' || 'ENDED'=>Broadcast.offline,_=>Broadcast.unknown,
    };
    final access=_map(root['userProgramWatch']),terms=_map(_map(root['programWatch'])['condition']);
    final denied=access['isCountryRestrictionTarget']==true || terms['needLogin']==true || access['canWatch']!=true;
    final paid=_str(terms['payment']).isNotEmpty || show['payment'] is Json;
    final notice=!on || !denied?null:paid?ListingNotice.paid:
        show['isFollowerOnly']==true?ListingNotice.subscribers:ListingNotice.restricted;
    final screenshot=_map(_map(show['screenshot'])['urlSet']),thumb=_map(show['thumbnail']);
    final name=_firstLabel([user['name'],group['name'],key]);
    final account=key.startsWith('user/')?uid:key;
    final details=LiveRoomFacts(channel:key,anchorId:account,
        totalViewers:Room.count(_map(show['statistics'])['watchCount']),
        introduction:_RegionalSite.bio(show['description']),
        notice:_program.hasMatch(key)?'关注仅对应当前节目。':'');
    return (Room(RoomId(id,key),name:name,title:_firstLabel([show['title'],name]),
        userId:account,status:state,listingNotice:notice,facts:details,
        areaId:room.areaId,group:room.group,broadcastId:program,
        started:on?_start(show['beginTime']):null,
        cover:_image(screenshot['middle'])??_image(screenshot['large'])??_image(thumb['large'])??
            _image(thumb['small'])??(program==room.liveOccurrence?room.cover:null),
        avatar:_image(_map(user['icons'])['uri150x150'])??_image(group['thumbnailImageUrl'])??room.avatar),root);
  }

  Future<(Room,Json)> _watch(Room room) async {
    final result=await _watchPage(room);
    final profile=result.$1;
    // Old follows may contain one ended lv number. Only a verified owner
    // on that exact page can lead to an ongoing broadcast for this host.
    if (profile.id!=room.id && profile.status==Broadcast.offline && _broadcaster.hasMatch(profile.id.value)) {
      return _watchPage(profile);
    }
    return result;
  }

  @override Future<Room> resolveSharedRoom(Room candidate) async=>(await _watch(candidate)).$1;

  @override
  Future<Room> status(Room room) async {
    final profile=await resolveSharedRoom(room);
    if (profile.id==room.id) return profile;
    // A passive refresh must keep the existing storage key. Explicit
    // opening and new follows can use the verified broadcaster identity.
    return Room(room.id,name:profile.name,title:profile.title,avatar:profile.avatar,cover:profile.cover,
        started:profile.started,userId:profile.userId,broadcastId:profile.broadcastId,status:profile.status,
        group:profile.group,areaId:profile.areaId,facts:profile.facts,listingNotice:profile.listingNotice);
  }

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
    final comments=_NicoSeat(profile.liveOccurrence,profile.userId);
    lease.onEnd = () {
      final seats = _seats[profile.id];
      seats?.remove(comments);
      if (seats != null && seats.isEmpty) _seats.remove(profile.id);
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
      final lines=<Line>[];
      if (playlist is SelectablePlaylist) {
        try {
          final options=await playlist.renditions().timeout(const Duration(seconds:4));
          for (final tier in options) {
            lines.add(Line(tier.entry,quality:tier.height.toString()+'p',qualityId:tier.id,
                qualityAliases:[tier.width.toString()+'×'+tier.height.toString()+' · '+tier.bandwidth.toString()+' bps'],
                declaredSize:(width:tier.width,height:tier.height),declaredBitrate:tier.bandwidth,
                label:'hls',formatId:'hls',codec:tier.codec,lease:lease));
          }
        } on Failure catch (error) {
          if (error.kind==Problem.cancelled) rethrow;
        } on Exception {
          // The automatic entry does not depend on optional tier discovery.
        }
      }
      if (comments.ended) throw const Failure(Problem.transport,'节目连接已断开');
      lines.add(Line(playlist.entry,label:'hls',formatId:'hls',quality:'自动',qualityId:'auto',lease:lease));
      (_seats[profile.id]??=[]).add(comments);
      return StreamInfo(profile,lines);
    } catch (_) {
      lease.close();
      rethrow;
    }
  }
}
