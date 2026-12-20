part of 'astra_providers.dart';

// No channel on the first lookup and a known channel that has just ended
// are different. Only the former needs an account existence check.
typedef _CcStation = ({int channel,Json? row,String roomId,String recipient});
typedef _CcIdentity = ({String roomId,String recipient});
typedef _CcReply = ({Json data,DateTime issued});
typedef _CcProgramme=({Broadcast state,int channel,String room,String owner,DateTime? started});

// Only overlapping reads and a connected chat retain this evidence. Two
// different CC numbers can share an internal room, even at the same time.
final class _CcTimeline {
  int users=0,issued=0,latest=0,boundary=0;
  _CcProgramme? current;
  final channels=<void Function()>{};
}

final class _CcWatch {
  _CcWatch(this.timeline,this.currentProfile,this.release);
  final bool Function() currentProfile;
  final _CcTimeline timeline;
  final void Function() release;
  int? _boundary;
  bool _closed=false;

  void confirm(int order,_CcProgramme next,{bool chat=false}) {
    final before=timeline.current;
    final changed=before!=null && (before.state!=next.state || before.channel!=next.channel ||
        before.room.isNotEmpty && next.room.isNotEmpty && before.room!=next.room ||
        before.owner.isNotEmpty && next.owner.isNotEmpty && before.owner!=next.owner ||
        before.started!=null && next.started!=null && before.started!=next.started);
    if (order<timeline.boundary || changed && order<timeline.latest) {
      throw Failure(chat?Problem.offline:Problem.cancelled,'网易 CC 直播场次已变更，请刷新房间');
    }
    if (order>=timeline.latest) {
      timeline.latest=order;
      timeline.current=changed || before==null?next:(
        state:next.state,channel:next.channel,
        room:next.room.isEmpty?before.room:next.room,
        owner:next.owner.isEmpty?before.owner:next.owner,
        started:next.started??before.started,
      );
    }
    if (changed) {
      timeline.boundary=order;
      final old=timeline.channels.toList();
      timeline.channels.clear();
      for (final retire in old) { retire(); }
    }
    _boundary=timeline.boundary;
  }

  bool get stale=>!currentProfile() || _boundary!=null && _boundary!=timeline.boundary;

  void check({bool chat=false}) {
    if (!currentProfile()) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    if (!stale) return;
    throw Failure(chat?Problem.offline:Problem.cancelled,'网易 CC 直播场次已变更，请刷新房间');
  }

  void verifyRoute(_CcIdentity identity) {
    check();
    final latest=timeline.current;
    if (latest==null) return;
    if (identity.roomId.isNotEmpty && latest.room.isNotEmpty && latest.room!=identity.roomId ||
        identity.recipient.isNotEmpty && latest.owner.isNotEmpty && latest.owner!=identity.recipient) {
      throw const Failure(Problem.unavailable,'网易 CC 直播场次已变更，请刷新房间');
    }
  }

  void close() {
    if (_closed) return;
    _closed=true;
    release();
  }
}

/// The public room number, the live channel and a CDN address have different
/// lifetimes. Never use the CDN or an internal user id as a follow key.
class NeteaseCC extends _DirectorySite implements VariantSource, RecoverySource, PagedHostSearch,
    PagedRoomSearch, PagedRoomDirectory, RoomAreaSource, SharedRoomSource, LiveCheckSource,
    ListingRevisions {
  NeteaseCC(Transport web) : super(web,'cc','网易 CC','cc.163.com');

  @override
  Set<Capability> get capabilities => {...super.capabilities,Capability.chat,Capability.categories};
  static final _publicRoomNumber=RegExp(r'^[1-9]\d{0,15}$');
  static final _game=RegExp(r'^(?:0|[1-9]\d{0,15})$');

  @override
  bool valid(String value) => _publicRoomNumber.hasMatch(value);

  String? _numberOf(Object? raw) {
    if (raw is int && raw>9007199254740991) return null;
    final digits=_str(raw);
    if (!RegExp(r'^\d{1,16}$').hasMatch(digits)) return null;
    final n=int.tryParse(digits);
    return n!=null && n>0 ? n.toString() : null;
  }

  // Public CC numbers in API responses are exact IDs, not URL segments.
  // A directory card needs its own cuteid. The channel may also supply
  // ccid, but the two may not name different presenters.
  static String? _publicId(Json row,{bool card=false}) {
    final cute=row['cuteid']==''?null:row['cuteid'];
    final cc=row['ccid']==''?null:row['ccid'];
    if (card && cute==null) return null;
    String? read(Object? raw) {
      if (raw is int && (raw<=0 || raw>9007199254740991)) return null;
      if (raw is! String && raw is! int) return null;
      final key=raw.toString();
      return _publicRoomNumber.hasMatch(key)?key:null;
    }
    final key=read(cute??cc);
    if (key==null || cc!=null && read(cc)!=key) return null;
    return key;
  }

  @override
  String? pathId(Uri uri) {
    if (uri.userInfo.isNotEmpty) return null;
    final parts=uri.pathSegments.where((s)=>s.isNotEmpty);
    if (uri.host==home) return _numberOf(parts.firstOrNull);
    if (uri.host=='ds.163.com' && parts.firstOrNull=='glive') {
      final ids=uri.queryParametersAll['ccid'];
      return ids!=null && ids.length==1?_numberOf(ids.single):null;
    }
    if (uri.host=='h5.cc.163.com' && parts.firstOrNull=='cc') {
      return _numberOf(parts.elementAtOrNull(1));
    }
    return null;
  }

  @override
  Future<Room> resolveSharedRoom(Room candidate)=>status(candidate);

  String _key(Room room) {
    if (room.id.source!=id || !valid(room.id.value)) {
      throw const Failure(Problem.malformed,'网易 CC 房间号无效');
    }
    return room.id.value;
  }

  DateTime? _start(Object? raw) {
    final s=_str(raw);
    if (!RegExp(r'^20\d\d-\d\d-\d\d \d\d:\d\d:\d\d$').hasMatch(s)) return null;
    final at=DateTime.tryParse(s.replaceFirst(' ','T')+'+08:00')?.toUtc();
    if (at==null) return null;
    // DateTime accepts overflowing fields by rolling them into the next
    // month. Such a value must not create a fictitious broadcast identity.
    final local=at.add(const Duration(hours:8)).toIso8601String().substring(0,19);
    return local==s.replaceFirst(' ','T')?at:null;
  }

  bool _rerun(String title)=>title.trimLeft().startsWith('【重播】');

  Room _card(String key, Json row, Broadcast state,{Room? prior,bool searchResult=false,bool category=false,int? verifiedChannel}) {
    final currentTitle=_hostName(_firstLabel([row['title'],row['live_title']]),'');
    final looping=state==Broadcast.live && _rerun(currentTitle);
    final live=state==Broadcast.live || state==Broadcast.replay;
    final started=live?_start(row['startat']):null;
    // S02–S05 carry the channel and the presenter separately. Retain the
    // latter on the original card so a recording can check both on entry.
    final channelId=verifiedChannel??_channelId(row);
    final anchor=_publicId(row)!=key?'':_occurrenceNumber(row['uid']);
    final oldAnchor=prior?.facts?.anchorId??'';
    final presenter=anchor.isNotEmpty && oldAnchor.isNotEmpty && anchor!=oldAnchor?null:prior;
    final name=_hostName(_firstLabel([row['nickname'],row['name']]),presenter?.name??key);
    final channel=channelId?.toString()??presenter?.userId??'';
    // A presenter may change stream, switch to a rerun, or move channels.
    // Never borrow the previous programme's title, artwork or area on a switch.
    final changed=live && presenter!=null && (
        presenter.userId.isNotEmpty && presenter.userId!=channel ||
        presenter.started!=null && started!=null && !presenter.started!.isAtSameMomentAs(started) ||
        presenter.status==Broadcast.replay && !looping ||
        presenter.status==Broadcast.live && looping);
    final previous=changed?null:presenter;
    final oldTitle=previous?.title??'';
    final title=currentTitle.isNotEmpty || live && oldTitle.startsWith('【重播】')?currentTitle:oldTitle;
    final area=category || searchResult
        ?_firstLabel([row['game_name'],row['gamename']])
        :_firstLabel([row['gamename'],row['game_name']]);
    final about=_RegionalSite.bio(row['personal_label']??row['announcement']);
    final heat=Room.count(row['hot_score']);
    final followers=Room.count(row['follower_num']);
    final portrait=_webUrl(row['portrait'])??_webUrl(row['portraiturl'])??
        _webUrl(row['purl'])??_webUrl(row['avatar'])??presenter?.avatar;
    final image=_webUrl(row['static_cover169'])??_webUrl(row['cover'])??_webUrl(row['poster']);
    return Room(RoomId(id,key),name:name,title:title,
      link:Uri.https(home,'/'+key+'/'),avatar:portrait,
      cover:searchResult && !live?portrait:image??previous?.cover??portrait,
      group:_hostName(area,previous?.group??''),
      areaId:_firstLabel([row['gametype'],previous?.areaId]),
      userId:channel,
      facts:about.isEmpty && followers==null && anchor.isEmpty?null:
          LiveRoomFacts(channel:channel,anchorId:anchor,followers:followers,introduction:about,notice:about),
      // CC's official rebroadcast is a playable channel with its own
      // audience and tiers. A carousel notice would hide it in discovery.
      status:looping?Broadcast.replay:state,
      started:started,
      broadcastId:started==null || looping?'':started.millisecondsSinceEpoch.toString(),
      online:live && !searchResult ? Room.count(row['vision_visitor'])??Room.count(row['online_num']) : null,
      popularity:!live?null:searchResult?(heat==0?null:heat):
        Room.count(row['webcc_visitor'])??heat??
        Room.count(row['visitor'])??Room.count(row['total_visitor']));
  }

  // S02 and S03 repeat the same rerun with different viewer counts.
  // Reruns have a start time but deliberately no liveOccurrence. Compare
  // the presenter and channel first, then replace a whole card in its slot.
  @override
  Room? reviseListing(Room previous,Room incoming,{required bool search}) {
    if (previous.id!=incoming.id || incoming.id.source!=id) return null;
    final owner=previous.facts?.anchorId??'',nextOwner=incoming.facts?.anchorId??'';
    if (owner.isNotEmpty && nextOwner.isNotEmpty && owner!=nextOwner) return null;
    final channel=previous.userId,nextChannel=incoming.userId;
    if (owner.isNotEmpty && nextOwner.isEmpty || channel.isNotEmpty && nextChannel.isEmpty ||
        incoming.status==Broadcast.unknown && previous.status!=Broadcast.unknown) return previous;
    final sameOwner=owner.isNotEmpty && owner==nextOwner;
    if (!sameOwner && (channel.isEmpty || channel!=nextChannel)) return previous;
    // An offline S04 hit can still name a previous channel. It has no
    // current start time with which to retire a different active channel.
    if (search && previous.hasCurrentAudience && incoming.status==Broadcast.offline &&
        channel.isNotEmpty && channel!=nextChannel) return previous;
    if (previous.hasCurrentAudience && incoming.hasCurrentAudience) {
      final before=previous.started,after=incoming.started;
      if (before!=null && (after==null || after.isBefore(before))) return previous;
      if (before!=null && after!=null && after.isAfter(before)) return incoming;
      // Conflicting simultaneous shows have no trustworthy rank order.
      if (previous.status!=incoming.status ||
          channel.isNotEmpty && channel!=nextChannel) return null;
    }
    return incoming;
  }

  void _mergeCard(Map<String,Room?> entries,Room incoming,{bool search=false}) {
    // A third copy on this page cannot reintroduce an ambiguous number.
    entries.update(incoming.id.value,
        (prior)=>prior==null?null:reviseListing(prior,incoming,search:search),
        ifAbsent:()=>incoming);
  }

  List<Room> cards(Object? raw,{bool category=false}) {
    if (raw is! List || raw.length>1000) {
      throw const Failure(Problem.malformed,'网易 CC 房间列表格式异常');
    }
    final result=<String,Room?>{};
    for (final row in raw.whereType<Json>()) {
      // Directory rows identify the public room by cuteid. Other IDs may
      // refer to the channel or the account that owns it.
      final key=_publicId(row,card:true);
      if (key==null) continue;
      final state=_hostState(row['status']??row['is_live']);
      _mergeCard(result,_card(key,row,
          state==Broadcast.unknown && !category?Broadcast.live:state,category:category));
    }
    if (raw.isNotEmpty && result.isEmpty) {
      throw const Failure(Problem.malformed,'网易 CC 列表缺少房间号');
    }
    return result.values.whereType<Room>().toList();
  }

  // CC uses a larger fixed window for popular rooms than for a game area.
  // The offset and end test must use the same window as the request.
  static const _popularSize=100;
  static const _directorySize=30;
  static const _searchSize=20;

  // Continue from the raw response, not the number of new cards after
  // filtering or coalescing. Reject a repeated page even if its order changed.
  RoomQuery _reader(Future<RoomSearchPage> Function(int page) read) {
    return _roomCursor<String>(this,(page,_) async {
      final value=await read(page);
      final keys=[for (final room in value.rooms)
        [room.id.value,room.facts?.anchorId??'',room.userId,room.status.name,room.streamOccurrence].join(':')]
          ..sort();
      // Two pages of unreadable search hits have no identity to compare.
      // Keep the server's count/offset until an actual page repeats.
      final marker=keys.isEmpty?'empty-'+page.toString():keys.join(',');
      // The directory preserves rank while updating an existing card of
      // the same show, so keep the newer values in the returned page.
      return (rooms:value.rooms,next:value.more?marker:null);
    },limit:100000);
  }

  @override
  RoomQuery openDirectory({String? area}) {
    final topic=area==null?null:roomForArea(area);
    if (topic!=null) return _reader((_) async => (rooms:[await status(topic)],more:false));
    return _reader((page)=>_directoryPage(area??'live',page));
  }

  void _checkDirectory(int profile) {
    if (profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
  }

  Future<RoomSearchPage> _directoryPage(String game,int page) async {
    if (page<1 || page>100000 || (game!='live' && !_game.hasMatch(game))) {
      throw const Failure(Problem.malformed,'网易 CC 分区或页码无效');
    }
    final profile=_profileVersion;
    final size=game=='live'?_popularSize:_directorySize;
    final body=await data(home,'/api/category/'+game+'/',{
      'format':'json',if (game!='live') 'tag_id':'0',
      'start':((page-1)*size).toString(),'size':size.toString(),
    });
    _checkDirectory(profile);
    if (game!='live' && _str(body['gametype'])!=game) {
      throw const Failure(Problem.malformed,'网易 CC 返回了其他分区');
    }
    final raw=body['lives'];
    if (raw is! List || raw.length>size) {
      throw const Failure(Problem.malformed,'网易 CC 分区返回的房间数超过分页大小');
    }
    return (rooms:cards(raw,category:game!='live'),more:raw.length==size);
  }

  @override
  Future<List<Room>> directory(int page) async => (await _directoryPage('live',page)).rooms;

  @override
  RoomQuery openRoomSearch(String keyword)=>_reader((page)=>_hostPage(keyword,page));

  @override
  RoomQuery openHostSearch(String keyword)=>openRoomSearch(keyword);

  @override
  Future<List<Room>> search(String text,int page) async =>
      [for (final hit in await findHosts(text,page:page)) hit.room];

  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async => [
    for (final room in (await _hostPage(query,page)).rooms)
      HostMatch(room,followers:room.facts?.followers,description:room.facts?.introduction??''),
  ];

  Future<RoomSearchPage> _hostPage(String query,int page) async {
    if (query.trim().isEmpty || page<1 || page>100000) return _noHits;
    final direct=recognize(query);
    if (direct!=null) {
      if (page!=1) return _noHits;
      return (rooms:[await resolveSharedRoom(direct)],more:false);
    }
    // A rejected share (including a malformed escape or an unrelated
    // scheme) must not be sent to the anchor search endpoint as prose.
    if (_shareAddress.hasMatch(query) || query.contains('://') ||
        query.trimLeft().startsWith('//') ||
        const {'cc.163.com','h5.cc.163.com','ds.163.com'}.contains(query.trim().toLowerCase())) {
      return _noHits;
    }
    final profile=_profileVersion;
    final response=await data(home,'/search/anchor/',{
      'query':query.trim(),'page':page.toString(),'size':_searchSize.toString(),
    });
    _checkDirectory(profile);
    final section=_map(response['webcc_anchor']);
    final rows=section['result'];
    if (rows is! List || rows.length>1000) throw const Failure(Problem.malformed,'网易 CC 未返回有效的主播列表');
    final hits=<String,Room?>{};
    for (final row in rows.whereType<Json>()) {
      final key=_publicId(row,card:true);
      if (key==null) continue;
      final state=_str(row['status'])=='1'?Broadcast.live:Broadcast.offline;
      _mergeCard(hits,_card(key,row,state,searchResult:true),search:true);
    }
    // A beyond-end result carries count=0. Some answers omit the total;
    // fall back to a whole raw page, with the repeated-page guard above.
    final total=int.tryParse(_str(section['count']));
    final more=rows.isNotEmpty && (total!=null && total>0
        ? page*_searchSize<total : hits.isNotEmpty && rows.length>=_searchSize);
    return (rooms:hits.values.whereType<Room>().toList(),more:more);
  }

  Future<Json> _category(String type) async {
    final body=await data('api.cc.163.com','/v1/wapcc/gamecategory',{'catetype':type});
    final section=_map(body['data'])['category_info'];
    // CC can return a valid empty category_info for a group with no games.
    // A missing envelope or a malformed list is a failed catalog refresh.
    if (_str(body['code'])!='0' || section is! Json ||
        type=='0' && section['cate_list'] is! List ||
        type!='0' && section['game_list']!=null && section['game_list'] is! List) {
      throw const Failure(Problem.malformed,'网易 CC 分区格式异常');
    }
    return section;
  }

  @override
  Future<Map<String,String>> categories() async {
    final profile=_profileVersion;
    final root=await _category('0');
    _checkDirectory(profile);
    final groups=<String,String>{};
    for (final row in _rows(root['cate_list'])) {
      final key=_numberOf(row['cate_type']);
      final label=_hostName(row['name'],'');
      if (key!=null && label.isNotEmpty) groups.putIfAbsent(key,()=>label);
    }
    final official=_official();
    final result=<String,String>{};
    final pictures=<String,Uri>{},parents=<String,String>{};
    Future<Map<String,String>> section(MapEntry<String,String> group) async {
      final entries=<String,String>{};
      final images=<String,Uri>{};
      // A failed mobile category is not an empty one. Let the caller retry
      // instead of publishing a partial catalog as a successful refresh.
      final answer=await _category(group.key).timeout(const Duration(seconds:6),
          onTimeout:()=>throw const Failure(Problem.transport,'网易 CC 分区读取失败，请稍后重试'));
      for (final row in _rows(answer['game_list'])) {
        final code=_str(row['gametype']);
        final label=_hostName(row['name'],'');
        if (!_game.hasMatch(code) || label.isEmpty || entries.containsKey(code)) continue;
        entries[code]=group.value+' · '+label;
        _areaPicture(images,code,row['cover']);
      }
      return AreaLabels(entries,images,parents:{for (final id in entries.keys) id:group.key});
    }
    final list=groups.entries.take(40).toList();
    for (var start=0;start<list.length;start+=4) {
      final batch=await Future.wait(list.skip(start).take(4).map(section));
      // A cancelled refresh must not issue the rest of the old catalogue
      // requests with the new profile or publish a mixed set of section IDs.
      _checkDirectory(profile);
      for (final group in batch) {
        for (final item in group.entries) {
          if (result.containsKey(item.key)) continue;
          result[item.key]=item.value;
          if (group is AreaLabels) {
            if (group.artwork[item.key] case final image?) pictures[item.key]=image;
            if (group.types[item.key] case final parent?) parents[item.key]=parent;
          }
        }
      }
    }
    final specials=await official;
    _checkDirectory(profile);
    result.addAll(specials);
    if (specials is AreaLabels) pictures.addAll(specials.artwork);
    return AreaLabels(result,pictures,parents:parents);
  }

  // Official game entries link to a single room. They are not game IDs.
  @override
  Room? roomForArea(String code) {
    final address=DirectoryArea(id,code);
    if (address.officialPage==null) return null;
    return stub(address.code.substring('official-'.length));
  }

  @override
  Future<List<Room>> area(String area,int page) async {
    final target=roomForArea(area);
    if (target!=null) return page==1?[await status(target)]:const [];
    return (await _directoryPage(area,page)).rooms;
  }

  Future<Map<String,String>> _official() async {
    final client=http;
    if (client is! JsonPoster) return const {};
    const configId='67b32cdd1801fc391a6c2657';
    final fields={'User-Agent':headers['User-Agent']!,'Origin':'https://ds.163.com',
        'Referer':'https://ds.163.com/glive/'};
    bool shown(Json item)=>item['hidden']==null || item['hidden']==false;
    try {
      final replies=await Future.wait([
        http.read(Uri.https('inf.ds.163.com','/v1/web/game-center/basic/base-info-list/by-type',
            {'gameType':'NETEASE'}),headers:fields,maxBytes:2097152),
        (client as JsonPoster).postJson(Uri.https('inf-act.ds.163.com','/v1/act-web/pageConf/commonAppConfig'),
            const {'id':configId},headers:fields),
      ]).timeout(const Duration(seconds:4));
      final games=_map(jsonDecode(replies.first)),config=_map(jsonDecode(replies.last));
      final root=_map(config['result']);
      if (games['code']!=200 || config['code']!=200 || root['id']!=configId || !shown(root)) return const {};
      final names=<String,String>{};
      final icons=<String,Uri>{};
      for (final row in _rows(games['result'])) {
        final code=_str(row['appKey']),name=_hostName(row['name'],'');
        if (code.isNotEmpty && code.length<=64 && name.isNotEmpty && name.length<=128) {
          names.putIfAbsent(code,()=>name);
          _areaPicture(icons,code,row['icon']);
        }
      }
      final sections=_rows(root['itemList']).where((r)=>r['name']=='直播入口列表').toList();
      if (sections.length!=1 || !shown(sections.single)) return const {};
      final result=<String,String>{};
      final images=<String,Uri>{};
      for (final row in _rows(sections.single['itemList'])) {
        final name=names[_str(row['name'])],raw=_str(row['content']);
        if (!shown(row) || name==null || raw.length>2048) continue;
        final url=Uri.tryParse(raw);
        if (url==null || url.scheme!='https' || url.host!=home || url.userInfo.isNotEmpty ||
            url.hasPort || url.hasFragment) continue;
        final room=RegExp(r'^/([1-9]\d{0,15})/$').firstMatch(url.path)?.group(1);
        if (room==null) continue;
        final code='official-'+room;
        result.putIfAbsent(code,()=>'官方房间/专题 · '+name);
        final image=icons[_str(row['name'])];
        if (image!=null) images.putIfAbsent(code,()=>image);
      }
      return AreaLabels(result,images);
    } on Exception {
      return const {};
    }
  }

  // Give the transport the same monotonic budget as the waiting caller.
  // Plain transports still get a bounded wait, including static fixtures.
  Future<String> _readWithin(Uri uri,RequestDeadline deadline,{int maxBytes=8388608}) async {
    if (deadline.expired) throw TimeoutException('CC');
    final client=http;
    final pending=client is DeadlineTransport
        ?client.read(uri,headers:headers,maxBytes:maxBytes,deadline:deadline)
        :client.read(uri,headers:headers,maxBytes:maxBytes);
    final text=await pending.timeout(deadline.remaining);
    if (deadline.expired) throw TimeoutException('CC');
    return text;
  }

  Future<Json> _dataWithin(Uri uri,RequestDeadline deadline) async {
    final text=await _readWithin(uri,deadline);
    if (text.trim().isEmpty) throw const Failure(Problem.unavailable,'平台未返回访客数据');
    final value=jsonDecode(text);
    if (value is! Json) throw const Failure(Problem.malformed,'未识别平台响应');
    return value;
  }

  // A second card can already identify a new show while the first S05
  // lookup is pending. Only coalesce reads with the same observation.
  final _pendingStations=<(String,int,String,String,DateTime?,Broadcast),
      ({int order,Future<_CcStation?> answer})>{};
  final _timelines=<(String,int),_CcTimeline>{};

  _CcWatch _watch(String key) {
    final slot=(key,_profileVersion);
    final timeline=_timelines.putIfAbsent(slot,_CcTimeline.new);
    timeline.users++;
    return _CcWatch(timeline,()=>_profileVersion==slot.$2,() {
      if (--timeline.users==0) _timelines.remove(slot);
    });
  }

  Future<T> _checked<T>(Room room,Future<T> Function(_CcWatch) operation) async {
    final watch=_watch(_key(room));
    try {
      final value=await operation(watch);
      watch.check();
      return value;
    } on Exception {
      watch.check();
      rethrow;
    } finally {
      watch.close();
    }
  }

  Future<_CcStation?> _station(String key,_CcWatch watch,{Room? observed,ChatBroadcast? expected,
      void Function()? ensureSubscribed}) async {
    if (!valid(key)) throw const Failure(Problem.malformed,'网易 CC 房间号无效');
    final identity=(key,_profileVersion,observed?.userId??expected?.channel??'',
        observed?.facts?.anchorId??expected?.anchor??'',observed?.started??expected?.started,
        observed?.status??(expected==null?Broadcast.unknown:expected.replay?Broadcast.replay:Broadcast.live));
    var pending=_pendingStations[identity];
    if (pending==null || pending.order<watch.timeline.latest) {
      final order=++watch.timeline.issued;
      final answer=_readStation(key,RequestDeadline(const Duration(seconds:6))).whenComplete(() {
        if (_pendingStations[identity]?.order==order) _pendingStations.remove(identity);
      });
      pending=(order:order,answer:answer);
      _pendingStations[identity]=pending;
    }
    final station=await pending.answer;
    // A retired viewer cannot advance the shared programme boundary.
    // An independent recording awaiting this same read checks it itself.
    ensureSubscribed?.call();
    if (_profileVersion!=identity.$2) throw const Failure(Problem.cancelled,'账号已更改');
    final row=station?.row;
    if (station==null || row==null || _hostState(row['status'])!=Broadcast.live) {
      watch.confirm(pending.order,(state:Broadcast.offline,channel:0,room:'',owner:'',started:null),
          chat:expected!=null);
    } else {
      final title=_hostName(_firstLabel([row['title'],row['live_title']]),'');
      watch.confirm(pending.order,(
        state:_rerun(title)?Broadcast.replay:Broadcast.live,channel:station.channel,
        room:station.roomId,owner:station.recipient,started:_start(row['startat']),
      ),chat:expected!=null);
    }
    return station;
  }

  // Service replies can carry snake-case and legacy aliases together.
  // A non-empty disagreement is not a usable room or channel reference.
  static int? _identifier(Map row,List<String> names) {
    int? selected;
    for (final key in names) {
      final raw=row[key];
      if (raw==null || raw=='') continue;
      final text=_str(raw);
      if (!RegExp(r'^[1-9]\d{0,18}$').hasMatch(text)) return null;
      final id=int.tryParse(text);
      if (id==null || (selected!=null && id!=selected)) return null;
      selected=id;
    }
    return selected;
  }

  static int? _channelId(Map row)=>_identifier(row,const ['channel_id','channelid','cid']);
  static int? _internalRoomId(Map row)=>_identifier(row,const ['room_id','roomid','roomId']);

  Future<_CcStation?> _readStation(String key,RequestDeadline deadline) async {
    final Json live;
    try {
      live=await _dataWithin(Uri.https('api.cc.163.com','/v1/activitylives/anchor/lives',
          {'anchor_ccid':key}),deadline);
    } on Failure catch (error) {
      if (error.httpStatus==400 && error.kind!=Problem.cancelled) {
        throw const Failure(Problem.unavailable,'未找到网易 CC 主播',httpStatus:400);
      }
      rethrow;
    }
    final anchor=_map(live['data'])[key];
    if (live['code']!='OK' || anchor is! Json) {
      throw const Failure(Problem.malformed,'网易 CC 未返回该主播的开播状态');
    }
    final publicId=_publicId(anchor);
    if (const ['ccid','cuteid'].any((field)=>_str(anchor[field]).isNotEmpty) && publicId!=key) {
      throw const Failure(Problem.malformed,'网易 CC 频道不属于当前房间');
    }
    // The offline anchor may be empty. A populated alternate channel
    // field must be checked before retiring an active chat as offline.
    if (const ['channel_id','channelid','cid'].every((field) {
      final value=_str(anchor[field]);
      return value.isEmpty || value=='0';
    })) return null;
    final channel=_channelId(anchor);
    if (channel==null) throw const Failure(Problem.malformed,'网易 CC 频道号异常');
    // The first response can be the only S05 source of a room or owner.
    // Keep those checks separate from the public card and chat payload.
    _CcStation station(Json? row) {
      final internal=row==null?null:_internalRoomId(row);
      final uid=_occurrenceNumber(row?['uid']);
      final verified=row!=null && publicId==key && _channelId(row)==channel;
      return (channel:channel,row:row,
          roomId:(internal??(verified?_internalRoomId(anchor):null))?.toString()??'',
          recipient:uid.isNotEmpty || !verified?uid:_occurrenceNumber(anchor['uid']));
    }
    final result=await _dataWithin(Uri.https(home,'/live/channel/',{'channelids':channel.toString()}),deadline);
    final rows=result['data'];
    if (rows is! List) throw const Failure(Problem.malformed,'网易 CC 频道状态缺失');
    if (rows.isEmpty) return station(null);
    if (rows.length>1000) throw const Failure(Problem.malformed,'网易 CC 频道格式异常');
    // A batched reply can include an unrelated row first. Prefer a unique,
    // explicit match and never substitute a neighbour for the requested host.
    final matches=rows.whereType<Json>().where((row) =>
        _publicId(row)==key &&
        _channelId(row)==channel).take(2).toList();
    final first=matches.length==1?matches.single:rows.length==1?rows.single:null;
    if (first is! Json) throw const Failure(Problem.malformed,'网易 CC 频道格式异常');
    final owner=_publicId(first);
    final hasOwner=const ['ccid','cuteid'].any((field)=>_str(first[field]).isNotEmpty);
    final hasChannel=const ['channel_id','channelid','cid'].any((field)=>_str(first[field]).isNotEmpty);
    final hasRoom=const ['room_id','roomid','roomId'].any((field)=>_str(first[field]).isNotEmpty);
    if (hasOwner && owner!=key || hasChannel && _channelId(first)!=channel ||
        hasRoom && _internalRoomId(first)==null && _hostState(first['status'])==Broadcast.live) {
      throw const Failure(Problem.malformed,'网易 CC 频道不属于当前房间');
    }
    if (_str(first['nolive'])=='1') return station(null);
    if (owner==null) throw const Failure(Problem.malformed,'网易 CC 频道缺少主播资料');
    final state=_hostState(first['status']);
    if (state==Broadcast.unknown) {
      throw const Failure(Problem.malformed,'网易 CC 直播状态不明确');
    }
    if (state==Broadcast.live) {
      // S05 exposes both the internal room and the gift recipient on each
      // lookup. A reused channel number alone does not identify either one.
      final publishedRoom=_internalRoomId(anchor),room=_internalRoomId(first);
      final recipient=_occurrenceNumber(anchor['uid']);
      final hasRecipient=_str(first['uid']).isNotEmpty;
      if (publishedRoom!=null && room!=null && publishedRoom!=room ||
          recipient.isNotEmpty && hasRecipient && recipient!=_occurrenceNumber(first['uid'])) {
        throw const Failure(Problem.unavailable,'网易 CC 直播场次已变更，请刷新房间');
      }
      // A sparse channel row may use the first lookup's explicit recipient
      // only after both replies agree on public room, channel and room ID.
      if (!hasRecipient && recipient.isNotEmpty && publicId==key &&
          _channelId(first)==channel && room!=null && room==publishedRoom) {
        return station(<String,Object?>{...first,'uid':recipient});
      }
    }
    return station(first);
  }

  // Opening an off-air share link has no previous card. The public page
  // can supply the portrait and display name, never a substitute live status.
  Future<Room> _offlineProfile(Room room) async {
    final key=_key(room);
    final page=await _readWithin(Uri.https(home,'/'+key+'/',{
      'open':'blizzardtv','from':'8382','platform':'ds',
    }),RequestDeadline(const Duration(seconds:3)),maxBytes:2097152);
    final script=RegExp(r'''<script\b[^>]*\bid=["']__NEXT_DATA__["'][^>]*>''',
        caseSensitive:false).firstMatch(page);
    if (script==null) throw const Failure(Problem.malformed,'网易 CC 频道格式异常');
    final root=_map(_jsonAt(page,script.end));
    final props=_map(_map(root['props'])['pageProps']);
    final info=_map(props['roomInfoInitData']);
    if (_str(info['code'])=='404') throw const Failure(Problem.unavailable,'未找到网易 CC 主播');
    final owner=_map(info['micfirst']),live=_map(info['live']);
    // S05-page-offline identifies the presenter even when activitylives
    // has no channel. A last channel is never a substitute for this UID.
    final cards=[owner,info,live];
    final publicIds={for (final card in cards)
      if (_str(card['ccid']).isNotEmpty || _str(card['cuteid']).isNotEmpty) _publicId(card)};
    final presenters={for (final card in cards)
      if (_str(card['uid']).isNotEmpty) _occurrenceNumber(card['uid'])};
    if (publicIds.length!=1 || publicIds.single!=key ||
        presenters.length>1 || presenters.contains('')) {
      throw const Failure(Problem.malformed,'网易 CC 频道不属于当前房间');
    }
    final name=_firstLabel([owner['nickname'],info['nickname']]);
    if (name.isEmpty) throw const Failure(Problem.malformed,'网易 CC 频道缺少主播资料');
    return _card(key,{
      'ccid':key,if (presenters.isNotEmpty) 'uid':presenters.single,
      'nickname':name,'purl':_webUrl(owner['purl'])??_webUrl(owner['portraiturl'])??_webUrl(info['purl']),
      'announcement':info['announcement'],
      'follower_num':Room.count(info['follower_num'])??Room.count(live['follower_num']),
      'title':_firstLabel([info['live_title'],live['title']]),
      'gamename':_firstLabel([info['gamename'],live['gamename']]),
      'gametype':_firstLabel([info['gametype'],live['gametype']]),
      'channel_id':info['channel_id']??live['channel_id'],
    },Broadcast.offline,prior:room);
  }

  @override
  Future<Room> status(Room room)=>_checked(room,(watch)=>_status(room,watch,monitor:false));

  // A background live check needs only the current broadcast state.
  // Follow refreshes can additionally distinguish an unknown CC number.
  @override
  Future<Room> checkLive(Room room)=>_checked(room,(watch)=>_status(room,watch,monitor:true));

  Future<Room> _status(Room room,_CcWatch watch,{required bool monitor}) async {
    final key=_key(room);
    final station=await _station(key,watch,observed:room);
    final row=station?.row;
    if (row!=null) {
      return _card(key,row,_hostState(row['status']),prior:room,verifiedChannel:station?.channel);
    }
    if (monitor) return _card(key,const {},Broadcast.offline,prior:room);
    if (room.lookupHint) return _offlineProfile(room);
    if (station!=null) return _card(key,const {},Broadcast.offline,prior:room);
    // An ended show is different from a nonexistent account. Preserve the
    // saved row on an explicit missing account, even if the user edits it later.
    Json? existence;
    try {
      existence=await _dataWithin(Uri.https('api.cc.163.com','/v1/wapcc/recommendbyccid',{'ccid':key}),
          RequestDeadline(const Duration(milliseconds:1450)));
    } on Failure catch (e) {
      if (e.kind==Problem.cancelled) rethrow;
    } on Exception {
      // The optional account check must not undo an explicit off-air answer.
    }
    if (_str(existence?['code'])=='4') {
      throw const Failure(Problem.unavailable,'未找到网易 CC 主播，已保留关注');
    }
    return _card(key,const {},Broadcast.offline,prior:room);
  }

  static final _providerCode=RegExp(r'^[a-zA-Z0-9_.-]{1,64}$');
  static const _labels={
    'original':'原画','ultra':'超清','high':'高清','standard':'标清',
    'blueray':'原画','medium':'标准','low':'低清','blueray_5M_avc':'蓝光5M',
    'blueray_3M_avc_lowfps':'蓝光3M',
  };
  String _code(Object? raw) {
    if (raw is! String && raw is! int) return '';
    final value=_str(raw);
    return _providerCode.hasMatch(value)?value:'';
  }
  Iterable<String> _values(Object? raw) sync* {
    if (raw is! List) return;
    for (final item in raw.take(32)) {
      final code=_code(item);
      if (code.isNotEmpty) yield code;
    }
  }

  Future<_CcReply> _play(String key,String quality,String cdn,RequestDeadline deadline) async {
    final issued=DateTime.now().toUtc();
    final response=await _readWithin(Uri.https('vapi.cc.163.com','/video_play_url/'+key,{
      'src':'webcc_h5','vbrmode':'1','use_new_vbrmap':'1','secure':'1',
      if (quality.isNotEmpty) 'vbrname':quality,
      if (cdn.isNotEmpty) 'cdn':cdn,
    }),deadline);
    // An empty success body is a parse failure. Preserve explicit HTTP,
    // offline and programme mismatches as terminal decisions.
    if (response.trim().isEmpty) throw const FormatException('网易 CC 未返回播放线路');
    final value=jsonDecode(response);
    if (value is! Json) throw const FormatException('网易 CC 未返回播放线路');
    if (value['code']=='Gone') {
      throw const Failure(Problem.unavailable,'网易 CC 当前场次没有可用的播放地址');
    }
    return (data:value,issued:issued);
  }

  Map<String,String> _levels(Json source) {
    final mapping=_map(source['vbrname_mapping']);
    final selected=_code(source['vbrname_sel']);
    final items=<String>{..._values(source['vbrname_list']),if (selected.isNotEmpty) selected};
    return {for (final choice in items)
      choice:choice=='original'?'原画':_hostName(mapping[choice],_labels[choice]??choice)};
  }

  Line _line(String key,Uri url,String cdn,String level,String label,{int advertisedKbps=0,DateTime? issued}) {
    final path=url.path.toLowerCase();
    final type=path.endsWith('.flv')?'flv':path.endsWith('.m3u8')?'hls':null;
    return Line(url,quality:label,qualityId:level.isEmpty?null:level,
        declaredBitrate:advertisedKbps>0 && advertisedKbps<=1000000?advertisedKbps*1000:null,
        routeId:cdn,formatId:type,label:cdn,validity:_MediaDeadlines.of('cc',url,format:type,issued:issued),
        headers:{...headers,'Origin':'https://'+home,'Referer':'https://'+home+'/'+key+'/'});
  }

  // The public CC number is not the internal roomId. Captured live and
  // rerun answers identify the room, sub-channel and presenter separately.
  // Legacy responses can omit these fields. A contradiction in a present
  // field must never attach another channel's lines to the current card.
  _CcIdentity? _matchesChannel(_CcStation station,Json answer,{_CcIdentity? previous}) {
    final row=station.row;
    if (row==null || answer['anchor_uid']!=null && row['uid']!=null &&
        _occurrenceNumber(row['uid']).isEmpty) return null;
    String? agree(Object? raw,String expected) {
      if (raw==null) return expected;
      final actual=_occurrenceNumber(raw);
      if (actual.isEmpty || expected.isNotEmpty && expected!=actual) return null;
      return actual;
    }
    final room=agree(answer['roomId'],previous?.roomId??station.roomId);
    final anchor=agree(answer['anchor_uid'],previous?.recipient??station.recipient);
    if (room==null || anchor==null || agree(answer['subId'],station.channel.toString())==null) return null;
    return (roomId:room,recipient:anchor);
  }

  bool _mayUseEmbedded(Exception error) {
    if (error is! Failure) return error is TimeoutException || error is FormatException;
    final status=error.httpStatus;
    return (status==null || status>=500) &&
        (error.kind==Problem.transport || error.kind==Problem.malformed);
  }

  Future<StreamInfo> _resolveRoutes(Room card,_CcStation station,_CcReply reply,String requested,_CcWatch watch,
      {required bool recovering,required RequestDeadline window}) async {
    const changed=Failure(Problem.unavailable,'网易 CC 直播场次已变更，请刷新房间');
    final body=reply.data;
    final primary=_matchesChannel(station,body);
    if (primary==null) throw changed;
    _CcIdentity identity=primary;
    watch.verifyRoute(identity);
    final key=card.id.value;
    final level=_code(body['vbrname_sel']);
    final levels=_levels(body);
    final label=levels[level]??'自动';
    final routes=<String,Line>{};
    final urls=<Uri>{};
    void removeExpired() {
      final now=DateTime.now();
      routes.removeWhere((_,line){
        if (line.validity?.expired(now)!=true) return false;
        urls.remove(line.uri);
        return true;
      });
    }
    void collect(_CcReply page) {
      final answer=page.data;
      final now=DateTime.now();
      // S06 reports the selected rendition in kbps. Use each answer's
      // own value, never the encoder rate or a different CDN's estimate.
      final advertisedKbps=_number(answer['vbr_sel']);
      for (final pair in const [('videourl','cdn_sel'),('bakvideourl','bakcdn_sel')]) {
        final url=_webUrl(answer[pair.$1]);
        if (url==null) continue;
        final code=_code(answer[pair.$2]);
        final tag=code.isEmpty?url.host:code;
        if (routes.containsKey(tag) || urls.contains(url)) continue;
        final line=_line(key,url,tag,level,label,advertisedKbps:advertisedKbps,issued:page.issued);
        // A stale primary must not reserve a CDN slot against a usable
        // backup in the same answer or suppress that CDN's own lookup.
        if (line.validity?.expired(now)==true) continue;
        urls.add(url);
        routes[tag]=line;
      }
    }
    collect(reply);
    final missing=_values(body['cdn_list']).toSet()..removeAll(routes.keys);
    if (!recovering) missing.remove(requested);
    // A play answer can contain two working CDNs and still omit the
    // previously selected one. Try it first within the bounded supplement.
    final remaining=[
      if (missing.remove(requested)) requested,
      ...missing,
    ];
    // Keep the longer rescue window only when no playable URL was supplied.
    final limit=Duration(milliseconds:routes.isEmpty?2300:400);
    final budget=window.remaining<limit?window:RequestDeadline(limit);
    Future<({_CcReply? answer,Exception? error})> supplement(String cdn) async {
      try {
        return (answer:await _play(key,level,cdn,budget),error:null);
      } on Exception catch (error) {
        if (error is Failure && error.kind==Problem.cancelled) rethrow;
        return (answer:null,error:error);
      }
    }
    // Keep provider order stable regardless of which secondary CDN is fastest.
    if (level.isNotEmpty && remaining.isNotEmpty && !budget.expired) {
      final answers=await Future.wait(remaining.take(8).map(supplement),eagerError:true);
      watch.verifyRoute(identity);
      removeExpired();
      Exception? failed;
      for (final extra in answers) {
        final more=extra.answer;
        if (more==null) {
          final error=extra.error;
          if (error!=null && (failed==null || _mayUseEmbedded(failed) && !_mayUseEmbedded(error))) {
            failed=error;
          }
          continue;
        }
        if (_code(more.data['vbrname_sel'])!=level) continue;
        final match=_matchesChannel(station,more.data,previous:identity);
        if (match==null) {
          if (failed==null || _mayUseEmbedded(failed)) failed=changed;
          continue;
        }
        final before=routes.length;
        collect(more);
        // A duplicate or unusable answer must not establish a missing ID.
        if (routes.length>before) identity=match;
      }
      if (routes.isEmpty && failed!=null) throw failed;
    }
    // A newer, fuller S05 can have identified a previously missing owner
    // or internal room while a secondary CDN was still being read.
    watch.verifyRoute(identity);
    removeExpired();
    if (routes.isEmpty) throw const Failure(Problem.malformed,'网易 CC 未返回播放线路');
    // Fully resolved alternatives are local lines. An advertised but failed
    // CDN must not appear as a working menu option or be persisted as selected.
    final pick=routes[requested];
    final ordered=[if (pick!=null) pick,for (final item in routes.values) if (item!=pick) item];
    return StreamInfo(card,ordered,levels:levels,currentLevel:level,unratedFallback:level.isEmpty,
        currentRoute:ordered.first.routeId??'');
  }

  // Older channels publish the actual links under resolution.cdn or a
  // channel-level playlist and per-tier CDN_FMT parameters.
  StreamInfo? _embedded(Room card,Json station,String requested,String route) {
    final base=_webUrl(station['m3u8']);
    for (final field in const ['quickplay','stream_list']) {
      final source=_map(station[field]);
      if (source.isEmpty) continue;
      final result=_legacyTiers(card,source,base,requested,route);
      if (result!=null) return result;
    }
    return null;
  }

  StreamInfo? _legacyTiers(Room card,Json source,Uri? base,String requested,String route) {
    final split=source['resolution'] is Json;
    final tiers=split?_map(source['resolution']):source;
    // S05 uses old keys to address each CDN. S06 exposes those same
    // transcodes under different public ids. In particular its "high" is
    // the old "medium", never the 2 Mbps stream called "high" in S05.
    const legacyIds={'high':'ultra','medium':'high','low':'standard',
        'blueray_20M':'blueray_5M_avc'};
    const order={
      'blueray':0,'original':0,'origin':0,'source':0,
      'blueray5mavc':1,'blueray3mavclowfps':2,'ultra':3,
      'high':4,'hd':4,'medium':5,'standard':5,'sd':5,'low':6,'ld':6,
    };
    final modern=tiers.containsKey('ultra') && tiers.containsKey('standard') &&
        !tiers.containsKey('medium') && !tiers.containsKey('low');
    const favored={'hs','ks','ali','fws','wy'};
    final available=<({String key,int rank,int rate,List<Line> lines})>[];
    final redirects=<String,Line>{};
    final redirectUrls=<Uri>{};
    for (final item in tiers.entries.take(32)) {
      final rawKey=_code(item.key),tier=_map(item.value);
      if (rawKey.isEmpty) continue;
      final key=modern?rawKey:legacyIds[rawKey]??rawKey;
      final code=key.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'),'');
      final name=_labels[key]??_labels[code]??key;
      final rate=_number(tier['vbr']);
      final first=<Line>[],rest=<Line>[];
      final seen=<Uri>{};
      for (final entry in _map(tier[split?'cdn':'CDN_FMT']).entries.take(32)) {
        final cdn=_code(entry.key);
        if (cdn.isEmpty || entry.value is! String) continue;
        final raw=_str(entry.value);
        var url=_webUrl(raw);
        final indirect=url==null;
        if (indirect && !split && base!=null && !base.hasFragment && Uri.tryParse(raw)?.hasScheme==false &&
            !raw.startsWith('//') && !raw.contains('#')) {
          final params=raw.replaceFirst(RegExp(r'^[?&]+'),'');
          if (params.isEmpty) {
            url=base;
          } else if (params.contains('=')) {
            url=_webUrl(base.toString()+(base.hasQuery?'&':'?')+params);
          }
        }
        if (url==null || !seen.add(url)) continue;
        // The S05 redirect ignores tier signatures (REG-CC-004). Keep a
        // single usable link per CDN without claiming a transcode or rate.
        if (indirect || url==base) {
          if (!redirects.containsKey(cdn) && !redirectUrls.contains(url)) {
            final redirect=_line(card.id.value,url,cdn,'','自动');
            if (redirect.validity?.expired(DateTime.now())==true) continue;
            redirectUrls.add(url);
            redirects[cdn]=redirect;
          }
          continue;
        }
        final line=_line(card.id.value,url,cdn,key,name,advertisedKbps:rate);
        if (line.validity?.expired(DateTime.now())==true) continue;
        if (route==cdn) {
          first.insert(0,line);
        } else {
          (favored.contains(cdn.toLowerCase())?first:rest).add(line);
        }
      }
      if (first.isEmpty && rest.isEmpty) continue;
      available.add((key:key,rank:order[code]??7,rate:rate,lines:[...first,...rest]));
    }
    if (available.isEmpty) {
      if (redirects.isEmpty) return null;
      final ordered=<Line>[
        if (redirects[route] case final preferred?) preferred,
        for (final primary in [true,false])
          for (final entry in redirects.entries)
            if (entry.key!=route && favored.contains(entry.key.toLowerCase())==primary) entry.value,
      ];
      return StreamInfo(card,ordered,currentRoute:ordered.first.routeId??'',unratedFallback:true);
    }
    available.sort((a,b) {
      final byName=a.rank.compareTo(b.rank);
      return byName!=0?byName:b.rate.compareTo(a.rate);
    });
    final byQuality=<String,List<Line>>{};
    for (final option in available) {
      // Mixed-generation replies can repeat a canonical id. Do not
      // silently replace a chosen tier with an unrelated bitrate.
      byQuality.putIfAbsent(option.key,()=>option.lines);
    }
    final generation=_profileVersion;
    return StreamInfo.renditions(card,byQuality,
        byQuality.containsKey(requested)?requested:byQuality.keys.first,
        current:()=>generation==_profileVersion);
  }

  @override
  Future<StreamInfo> detail(Room room)=>variant(room,level:'',route:'',codec:'auto');

  @override
  Future<StreamInfo> variant(Room room,{
    required String level,required String route,required String codec,
  })=>_checked(room,(watch)=>_ccPlayback(room,watch,level,route,recovering:false));

  @override
  Future<StreamInfo> recover(Room room,{
    required String level,required String route,required String codec,
  })=>_checked(room,(watch)=>_ccPlayback(room,watch,level,route,recovering:true));

  Future<StreamInfo> _ccPlayback(Room room,_CcWatch watch,String level,String route,{required bool recovering}) async {
    final key=_key(room);
    final version=_profileVersion;
    // FreshLine bounds a complete renewal, not each lookup separately.
    final window=RequestDeadline(const Duration(seconds:12));
    if (level.isNotEmpty && _code(level).isEmpty) {
      throw const Failure(Problem.malformed,'网易 CC 画质标识无效');
    }
    final station=await _station(key,watch,observed:room);
    final row=station?.row;
    if (station==null || row==null || _hostState(row['status'])!=Broadcast.live) {
      // S05: an offline room can still have an official display name,
      // portrait and follower count. A switch on a running player only
      // needs the stop signal; entry owns the optional room-page read.
      final Room? profile;
      if (row!=null) {
        profile=_card(key,row,Broadcast.offline,prior:room,verifiedChannel:station?.channel);
      } else if (!recovering && level.isEmpty && route.isEmpty) {
        profile=await _offlineProfile(room);
      } else {
        profile=null;
      }
      if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改');
      throw Failure(Problem.offline,'网易 CC 主播尚未开播',roomDetails:profile);
    }
    final card=_card(key,row,Broadcast.live,prior:room,verifiedChannel:station.channel);
    final priorOwner=room.facts?.anchorId??'';
    if ((recovering || level.isNotEmpty || route.isNotEmpty) &&
        room.hasCurrentAudience && (room.status!=card.status ||
        room.userId.isNotEmpty && room.userId!=card.userId ||
        priorOwner.isNotEmpty && priorOwner!=card.facts?.anchorId ||
        room.started!=null && room.started!=card.started ||
        room.streamOccurrence.isNotEmpty && room.streamOccurrence!=card.streamOccurrence)) {
      throw const Failure(Problem.offline,'网易 CC 直播场次已变更，请刷新房间');
    }
    final cdn=_code(route);
    StreamInfo result;
    try {
      // S06-play-ali returns ali twice. On a failed delivery ask for the
      // tier first, then prefer the old route among the actual answers.
      const primaryLimit=Duration(seconds:5);
      final body=await _play(key,level,recovering?'':cdn,
          window.remaining<primaryLimit?window:RequestDeadline(primaryLimit));
      watch.check();
      if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改');
      result=await _resolveRoutes(card,station,body,cdn,watch,recovering:recovering,window:window);
    } on Exception catch (error) {
      watch.check();
      if (error is Failure) {
        if (error.kind==Problem.cancelled) rethrow;
        final status=error.httpStatus;
        if (status==404 || status==410) {
          throw Failure(Problem.unavailable,'网易 CC 当前场次没有可用的播放地址',httpStatus:status);
        }
      }
      if (!_mayUseEmbedded(error)) rethrow;
      final local=_embedded(card,row,level,cdn);
      if (local==null) rethrow;
      result=local;
    }
    if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改');
    return result;
  }
}
