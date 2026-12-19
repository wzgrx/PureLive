part of 'astra_providers.dart';

/// Numeric broadcast IDs may be wider than a JavaScript integer. Never
/// accept floating point, placeholders, URLs or provider transport tokens.
final _eventDigits=RegExp(r'^[1-9][0-9]{0,31}$');
String _occurrenceNumber(Object? value) {
  if(value is! int && value is! String) return '';
  final text=value.toString().trim();
  return _eventDigits.hasMatch(text)?text:'';
}

String _str(Object? v) => v?.toString().trim() ?? '';
Json _map(Object? v) => v is Json ? v : const {};
List<Json> _rows(Object? v) => v is List ? v.whereType<Json>().toList() : [];
int _number(Object? v) => int.tryParse(_str(v)) ?? 0;
void _areaPicture(Map<String,Uri> images,String key,Object? candidate) {
  if (images.containsKey(key) || key.isEmpty) return;
  final url=_webUrl(candidate);
  if (url!=null && url.userInfo.isEmpty && url.host.isNotEmpty && url.toString().length<=4096) {
    images[key]=url.removeFragment();
  }
}

Uri? _webUrl(Object? raw) {
  if (raw is Json) raw = raw['url_list'];
  if (raw is List) raw = raw.firstOrNull;
  final s = _str(raw);
  final uri = Uri.tryParse(s.startsWith('//') ? 'https:' + s : s);
  if (!_safe(uri) || !{'http', 'https'}.contains(uri!.scheme)) return null;
  return uri;
}

DateTime? _time(Object? raw) {
  final epoch = _number(raw);
  if (epoch > 900000000 && epoch < 10000000000000)
    return DateTime.fromMillisecondsSinceEpoch(
      epoch < 10000000000 ? epoch * 1000 : epoch,
    );
  return DateTime.tryParse(_str(raw))?.toLocal();
}

/// Decode a single embedded JSON value. Ignore page scripts and never evaluate them.
Object? _jsonAt(String page, int start) {
  if (start < 0 || start >= page.length) return null;
  var depth = 0;
  bool quoted = false, escaped = false;
  final fragments = StringBuffer();
  var segment = start;
  for (int i = start; i < page.length; i++) {
    final c = page.codeUnitAt(i);
    if (escaped) {
      escaped = false;
      continue;
    }
    if (quoted && c == 92) {
      escaped = true;
      continue;
    }
    if (c == 34) {
      quoted = !quoted;
      if (quoted || depth > 0) continue;
    } else if (quoted)
      continue;
    else if (c == 91 || c == 123) {
      depth++;
      if (depth > 180) return null;
    } else if (c == 93 || c == 125) {
      depth--;
    } else if (depth == 0 && c <= 32) {
      continue;
    }
    // Some embedded JS assignments use a bare undefined for absent fields.
    // Keep user text intact and accept only literal data.
    if (!quoted && depth > 0 && c == 117 && page.startsWith('undefined', i)) {
      fragments.write(page.substring(segment, i));
      fragments.write('null');
      segment = i + 9;
      i += 8;
      continue;
    }
    if (depth <= 0) {
      try {
        fragments.write(page.substring(segment, i + 1));
        return jsonDecode(fragments.toString());
      } on FormatException {
        return null;
      }
    }
  }
  return null;
}

String _hostName(Object? value,String fallback) {
  final label=_str(value).replaceAll(RegExp(r'<[^>]*>'),'')
      .replaceAll('&lt;','<').replaceAll('&gt;','>').replaceAll('&quot;','"')
      .replaceAll('&#39;',"'").replaceAll('&amp;','&').trim();
  return label.isEmpty?fallback:label;
}
Broadcast _hostState(Object? value) {
  if(const [true,1,'1','true'].contains(value)) return Broadcast.live;
  if(const [false,0,'0','false'].contains(value)) return Broadcast.offline;
  return Broadcast.unknown;
}

mixin _FixedSections on _DirectorySite implements AreaSource {
  @override
  Set<Capability> get capabilities=>{...super.capabilities,Capability.categories};
  Map<String,String> get _labels=>DirectoryArea.sections[id]!.labels;

  @override
  Future<Map<String,String>> categories() async=>_labels;

  @override
  Future<List<Room>> area(String area,int page) async {
    final tab=DirectoryArea(id,area);
    if (!tab.valid) throw const Failure(Problem.unavailable,'分区已变更，请刷新');
    if (page<1) return [];
    final list=await _sectionPage(tab.code,page);
    final distinct=<RoomId,Room>{};
    for (final room in list) {
      if (room.id.source!=id || !valid(room.id.value)) continue;
      distinct.putIfAbsent(room.id,()=>room.areaId.isNotEmpty?room:room.inArea(tab.code,_labels[tab.code]!));
    }
    return distinct.values.toList();
  }

  Future<List<Room>> _sectionPage(String code,int page);
}

mixin _SingleFeed on _DirectorySite implements AreaSource {
  @override
  Set<Capability> get capabilities=>{...super.capabilities,Capability.categories};
  ({String code,String type,String label}) get _section=>DirectoryArea.single[id]!;

  @override
  Future<Map<String,String>> categories() async=>{_section.code:_section.label};

  @override
  Future<List<Room>> area(String area,int page) {
    if (area!=_section.code || page<1) throw const Failure(Problem.unavailable,'分区已变更，请刷新');
    return directory(page);
  }

  Room _linked(Room room)=>room.inArea(_section.code,_section.label);
}

mixin _HostDirectory on _DirectorySite implements HostSearch {
  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async => [
    for(final room in await search(query,page)) HostMatch.fromRoom(room),
  ];
}

// Session counters never become part of the persisted room identity.
LiveRoomFacts? _sessionTotals(String channel,Object? raw) {
  final total=Room.count(raw);
  return total==null?null:LiveRoomFacts(channel:channel,totalViewers:total);
}

abstract class _DirectorySite implements FreshPlaybackSource, StatusSource {
  _DirectorySite(this.http, this.id, this.title, this.home);
  final Transport http;
  final String home;
  @override
  final String id, title;
  @override
  Set<Capability> get capabilities => const {
    Capability.directory,
    Capability.playback,
    Capability.search,
  };
  Map<String, String> get headers => {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36',
    'Referer': 'https://' + home + '/',
  };
  final _fresh = <RoomId, (DateTime, StreamInfo)>{};
  int _generationAtRead = -1;
  int get _profileVersion {
    final source = http;
    return source is AccountContext ? source.generation : 0;
  }
  void _refreshProfile() {
    final current = _profileVersion;
    if (current == _generationAtRead) return;
    _fresh.clear();
    _pending.clear();
    _generationAtRead = current;
  }
  // The saved room can remain constant while its live channel changes.
  // Joining a read for an older presenter or occurrence would hand the
  // caller the wrong playback, even if the list rejects the stale result.
  final _pending=<(RoomId,RoomId,String,String,(Broadcast,DateTime?,String)?),Future<StreamInfo>>{};
  Future<Json> data(
    String host,
    String path, [
    Map<String, String> query = const {},
  ]) async {
    final body = await http.read(
      Uri.https(host, path, query.isEmpty ? null : query),
      headers: headers,
      maxBytes: 8388608,
    );
    if (body.trim().isEmpty)
      throw const Failure(Problem.unavailable, '平台未返回访客数据');
    final result = jsonDecode(body);
    if (result is! Json) throw const Failure(Problem.malformed, '未识别平台响应');
    return result;
  }

  String? pathId(Uri uri);
  bool valid(String value) =>
      RegExp(r'^[a-zA-Z0-9._@+-]{1,128}$').hasMatch(value) &&
      !['.', '..', 'null', 'undefined'].contains(value);
  @override
  Room? recognize(String input) {
    final text = input.trim();
    for (final uri in shareLinks(text)) {
      if (uri.scheme != 'https' && uri.scheme != 'http') continue;
      if (uri.hasPort || uri.hasFragment && id != 'jdlive' && uri.path.isEmpty) continue;
      try {
        final v = pathId(uri);
        if (v != null && valid(v)) return stub(v);
      } on FormatException {
        // A malformed escape in one link must not swallow the next link.
        continue;
      } on ArgumentError {
        continue;
      }
    }
    return null;
  }

  Room stub(String value) =>
      Room(RoomId(id, value), name: title + ' · ' + value, title: title,lookupHint:true);
  Future<List<Room>> directory(int page);
  Future<List<Room>> search(String text, int page) async {
    final direct = recognize(text);
    if (direct != null) return page == 1 ? [direct] : [];
    final items = await directory(page);
    final q = text.toLowerCase();
    final choices = items
        .where(
          (r) =>
              [r.name, r.title, r.id.value].join(' ').toLowerCase().contains(q),
        )
        .toList();
    if (choices.isEmpty && page == 1 && valid(text)) choices.add(stub(text));
    return choices;
  }

  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async {
    final list = keyword.trim().isEmpty
        ? await directory(page)
        : await search(keyword.trim(), page);
    return {
      for (final r in list)
        if (valid(r.id.value)) r.id: r,
    }.values.toList();
  }

  void remember(Room room, List<Line> lines) {
    if (lines.isEmpty) return;
    _refreshProfile();
    _fresh.remove(room.id);
    if (_fresh.length >= 180) _fresh.remove(_fresh.keys.first);
    _fresh[room.id] = (DateTime.now(), StreamInfo(room, lines));
  }

  void add(
    List<Line> list,
    Object? raw, {
    String label = '',
    String name = '自动',
    String? qualityId,
    String? routeId,
    String codec = '',
    bool audio = false,
  }) {
    final parsed = _webUrl(raw);
    final link =
        parsed != null &&
            parsed.scheme == 'http' &&
            parsed.host.endsWith('.douyincdn.com') &&
            !parsed.hasPort
        ? parsed.replace(scheme: 'https')
        : parsed;
    if (link == null || list.any((l) => l.uri == link)) return;
    list.add(
      Line(
        link,
        validity:_MediaDeadlines.of(id,link,format:label),
        headers: headers,
        codec: codec,
        label: label,
        quality: name.isEmpty ? '自动' : name,
        qualityId:qualityId,
        routeId:routeId,
        formatId:const {'flv','hls'}.contains(label)?label:null,
        audioOnly: audio,
      ),
    );
  }

  Future<StreamInfo> detail(Room room);

  // A short ID can outlive the presenter assignment. Never reuse a
  // one-shot listing for a different stated owner, channel or showing.
  static bool _sameLiveMeCard(Room request,Room saved) {
    final anchor=request.facts?.anchorId??'';
    final channel=request.facts?.channel??'';
    return (anchor.isEmpty || anchor==saved.userId && anchor==saved.facts?.anchorId) &&
        (channel.isEmpty || channel==saved.facts?.channel && channel==saved.id.value) &&
        request.status==saved.status && request.started==saved.started;
  }

  @override
  Future<StreamInfo> resolveFresh(Room room,String codec) {
    // Never hand the caller another catalogue copy of the failed URL.
    // The ordinary resolver still joins a concurrent detail request and
    // runs the provider's own profile, occurrence and codec checks.
    _fresh.remove(room.id);
    final source=this;
    return source is PreferredPlayback
        ? (source as PreferredPlayback).resolveWith(room,codec)
        : resolve(room);
  }

  @override
  Future<StreamInfo> resolve(Room room) async {
    if (room.id.source != id || !valid(room.id.value))
      throw const Failure(Problem.malformed, '房间标识无效');
    _refreshProfile();
    final recent = _fresh.remove(room.id);
    if (recent != null &&
        (id!='liveme' || _sameLiveMeCard(room,recent.$2.room)) &&
        (room.userId.isEmpty || room.userId==recent.$2.room.userId) &&
        (room.streamOccurrence.isEmpty || room.streamOccurrence==recent.$2.room.streamOccurrence) &&
        (room.started==null || room.started==recent.$2.room.started) &&
        room.listingNotice==recent.$2.room.listingNotice &&
        !room.finitePlayback && !recent.$2.room.finitePlayback &&
        DateTime.now().difference(recent.$1) < const Duration(seconds: 50) &&
        !recent.$2.lines.any((line)=>line.validity?.due(DateTime.now())==true))
      return recent.$2;
    final requestFor = _profileVersion;
    // CC reruns have no live occurrence id. A refresh may already know
    // the next rerun while the previous resolver is waiting for its CDN.
    // A JD live page, a scheduled listing and a replay can all refer to
    // the same public ID. The archive may only accept the recorded show.
    // Two TikTok cards can share a handle while disagreeing on the
    // presenter, current show or access notice. Reuse the public read,
    // but require each such card to pass its own identity checks.
    final showing=id=='cc'||id=='twitch'||id=='jdlive'||id=='tiktok'||id=='liveme'
        ?(room.status,room.started,room.facts?.anchorId??''):null;
    // An explicit watch link may still be upcoming, with no liveOccurrence.
    final occurrence=id=='youtube'
        ?YouTubeAddress.selected(room)+(room.libraryTimeMs==null?'':'@library/'+room.libraryTimeMs.toString())
        :id=='xiaohongshu'
          ?jsonEncode([room.streamOccurrence,room.redHostVerified,RedLiveLink.successor(room)])
          :id=='jdlive'?jsonEncode([room.streamOccurrence,room.broadcastId,room.fromArchive,
              room.facts?.channel??''])
          :id=='tiktok'?jsonEncode([room.streamOccurrence,room.broadcastId,room.listingNotice?.name])
          :id=='liveme'?jsonEncode([room.streamOccurrence,room.facts?.channel??'',
              room.broadcastId,room.listingNotice?.name])
          // Same public author, but a different show, category or declared
          // presenter still needs its own detail identity check.
          :id=='kilakila'?jsonEncode([room.streamOccurrence,room.facts?.channel??'',
              room.facts?.anchorId??'',room.started?.microsecondsSinceEpoch,room.areaId])
          // A history entry and an unbound live request can overlap in
          // different panes. Never share one video's result with the other.
          :room.hasBaiduRecording?'recording:'+room.broadcastId:room.streamOccurrence;
    final target=(room.id,room.chatRoom,room.userId,occurrence,showing);
    return _pending[target] ??= detail(room).then((value) {
      if (_profileVersion != requestFor) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
      return value;
    }).whenComplete(() {
      if (_generationAtRead == requestFor) _pending.remove(target);
    });
  }

  @override
  Future<Room> status(Room room) async {
    // Never use the recommendation card as proof that a fallback is live.
    _fresh.remove(room.id);
    try {
      final resolved = await resolve(room);
      if (resolved.lines.every((line) => line.lease == null) && resolved.levels.isEmpty) {
        remember(resolved.room,resolved.lines);
      }
      return resolved.room;
    } on Failure catch (e) {
      if (e.kind != Problem.offline) rethrow;
      return Room.read(
        {...room.toJson(), 'broadcast':'offline','status':false,'isRecord':false}
          ..remove('startedAt')..remove('onlineViewers')..remove('popularity')..remove('listingNotice'),
      );
    }
  }
}

class Douyin extends _DirectorySite implements RoomPartitionSource, PreferredPlayback, SharedRoomSource {
  final _mediaNames=<RoomId,(String,int)>{};

  Json _streamObject(Object? value) {
    if (value is Json) return value;
    if (value is! String || value.length>2097152) return {};
    try { return _map(jsonDecode(value)); } on FormatException {return {};}
  }
  Json _description(Json stream) {
    final pull=_map(_map(stream['live_core_sdk_data'])['pull_data']);
    return _streamObject(pull['stream_data']);
  }
  String _broadcast(Json stream)=>_str(_map(_description(stream)['common'])['stream']);

  @override
  Future<StreamInfo> resolveWith(Room room,String codec) async {
    final generation=_profileVersion;
    final answer=await super.resolve(room);
    if(generation!=_profileVersion) throw const Failure(Problem.cancelled,'账号正在切换');
    if(codec!='h265' || answer.lines.any((line)=>line.codec=='hevc')) return answer;
    final identity=_mediaNames[room.id];
    if (identity==null || identity.$2!=generation || identity.$1.isEmpty) return answer;
    final extra=<Line>[];
    try {
      final page=await http.read(Uri.https(home,'/'+room.id.value),headers:headers,maxBytes:8388608)
          .timeout(const Duration(seconds:4));
      if (generation!=_profileVersion || identity!=_mediaNames[room.id]) {
        throw const Failure(Problem.cancelled,'当前场次已更换，请重新打开房间');
      }
      for (final candidate in _roomPayloads(page)) {
        final web=_streamObject(candidate['web_stream_url']);
        final linked=_broadcast(web);
        final original=_broadcast(_streamObject(candidate['stream_url']));
        if ((linked.isEmpty?original:linked)!=identity.$1 ||
            original.isNotEmpty && original!=identity.$1) continue;
        final qualities=_map(_description(web)['data']);
        for (final entry in qualities.entries.take(16)) {
          final media=_map(_map(entry.value)['main']);
          final description=_DouyinQuality.hints(this,media['sdk_params']);
          final actual=_str(description['VCodec']??description['v_codec']).toLowerCase();
          final tier=entry.key.trim().toLowerCase();
          if (!_DouyinQuality._id.hasMatch(tier) || _DouyinQuality._audio.hasMatch(tier)) continue;
          final offered=answer.lines.where((line)=>line.qualityId==tier ||
              line.qualityAliases.contains(tier)).firstOrNull;
          final name=offered?.quality??_DouyinQuality.label(tier,'');
          for (final kind in ['flv','hls']) {
            final url=_webUrl(media[kind]);
            if (url==null || url.userInfo.isNotEmpty ||
                const {'1','true'}.contains(url.queryParameters['only_audio']?.toLowerCase()) ||
                _DouyinQuality.codec(actual)!='hevc' &&
                !(actual.isEmpty && url.path.toLowerCase().contains('_hiq'))) continue;
            if (url.hasPort || !const ['douyincdn.com','douyin.com','bytecdn.cn','bytedance.com',
                'bytefcdn.com','bytelivecdn.com','douyinpic.com','volces.com','douyinliving.com']
                .any((domain)=>url.host==domain || url.host.endsWith('.'+domain))) continue;
            if (answer.lines.any((item)=>item.uri==url ||
                offered!=null && item.sameTier(offered) && _DouyinQuality.sameResource(item.uri,url))) continue;
            if(extra.any((item)=>item.uri==url || item.qualityId==(offered?.qualityId??tier) &&
                _DouyinQuality.sameResource(item.uri,url))) continue;
            final rate=_DouyinQuality._valid(description['vbitrate'],1000000000);
            extra.add(Line(url,quality:name,qualityId:offered?.qualityId??tier,
          validity:_MediaDeadlines.of('douyin',url,format:kind),
                qualityAliases:offered?.qualityAliases??const [],codec:'hevc',
                formatId:kind,routeId:kind,label:kind,headers:headers,
                declaredSize:_DouyinQuality._size([media,description]),
                declaredBitrate:rate>0?rate:null));
          }
        }
        if (extra.isNotEmpty) break;
      }
    } on Failure catch (e) {
      if (e.kind==Problem.cancelled) rethrow;
    } catch (_) {
      // This metadata is optional. Keep all successfully resolved lines.
    }
    if (generation!=_profileVersion) throw const Failure(Problem.cancelled,'账号已切换');
    if(extra.isEmpty) return answer;
    if (identity!=_mediaNames[room.id]) throw const Failure(Problem.cancelled,'当前场次已更换，请重新打开房间');
    // An optional codec can add transports, not reorder the original tiers.
    final ids={for(final line in answer.lines) line.tierKey,for(final line in extra) line.tierKey};
    return StreamInfo(answer.room,[
      for(final key in ids) ...[
        ...extra.where((line)=>line.tierKey==key),
        ...answer.lines.where((line)=>line.tierKey==key),
      ],
    ]);
  }

  Douyin(Transport web) : super(web, 'douyin', '抖音', 'live.douyin.com');
  static final _digits=RegExp(r'^[0-9]{1,22}$');
  static final _eventId=RegExp(r'^[0-9]{17,22}$');
  static final _userRoom=RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}$');
  static const _pages={
    'webcast','search','category','categorynew','categories','directory','directories',
    'game','games','live','video','videos','user','users','index','topic','topics',
    'downloads','settings','login','signup','null','undefined',
  };
  static bool _isPublic(String key)=>_userRoom.hasMatch(key) &&
      !_pages.contains(key.toLowerCase()) &&
      (!RegExp(r'^\d+$').hasMatch(key) || key.length<=16);

  @override
  bool valid(String value) => _isPublic(value) || _eventId.hasMatch(value);

  @override
  String? pathId(Uri uri) {
    if (uri.userInfo.isNotEmpty || uri.hasPort) return null;
    final parts=uri.pathSegments.where((v)=>v.isNotEmpty).toList();
    if (uri.host==home) return parts.firstOrNull;
    if (uri.host=='www.douyin.com' || uri.host=='douyin.com') {
      if (parts.length==1 && _digits.hasMatch(parts.first)) return parts.first;
      if (parts.length==2 && parts.first=='live') return parts.last;
    }
    if (uri.host=='webcast.amemv.com') {
      final position=parts.indexOf('reflow');
      final event=position<0?null:parts.elementAtOrNull(position+1);
      if (event!=null && _eventId.hasMatch(event)) return event;
    }
    return null;
  }

  @override
  Future<Room> resolveSharedRoom(Room candidate) async {
    final key=candidate.id.value;
    if(candidate.id.source!=id || !_eventId.hasMatch(key)) return candidate;
    final generation=_profileVersion;
    final event=await _roomData(candidate);
    if(generation!=_profileVersion) throw const Failure(Problem.cancelled,'来源已更新，请重新解析');
    final publicId=_firstLabel([_map(event['owner'])['web_rid'],event['web_rid']]);
    if(!_isPublic(publicId)) throw const Failure(Problem.unavailable,'未取得主播的固定房间号');
    final stable=stub(publicId);
    if(_number(event['status'])==4) {
      // This link can outlive a broadcast. Let the room open request fetch
      // the current show, without ever making the old event a follow key.
      if(_shows.recent(stable.id)==key) _shows.clear(stable.id);
      return stable;
    }
    final target=card(event,publicId);
    remember(target,qualities(event));
    return target;
  }

  @override
  Set<Capability> get capabilities => {...super.capabilities,Capability.chat,Capability.categories};

  @override
  Future<Map<String,String>> categories() async {
    final page = await http.read(Uri.https(home,'/',{'from_nav':'1'}),headers:headers,maxBytes:8388608);
    final fragments = StringBuffer();
    for (final start in RegExp(r'__pace_f\.push\(\s*\[').allMatches(page)) {
      final fragment = _jsonAt(page,start.end - 1);
      if (fragment is List && fragment.length > 1 && fragment[1] is String) fragments.write(fragment[1]);
    }
    final source = fragments.isEmpty ? page : fragments.toString();
    final result = <String,String>{};
    void collect(Json node,String parent,int depth) {
      final entry = _map(node['partition']);
      final key = _str(entry['id_str']) + ',' + _str(entry['type']);
      final name = _str(entry['title']);
      final section = parent.isEmpty ? name : parent;
      if (name.isNotEmpty && RegExp(r'^\d{1,24},\d{1,5}$').hasMatch(key)) {
        result[key] = section + ' · ' + (parent.isEmpty ? '全部' + name : name);
      }
      if (depth == 2) return;
      for (final item in _rows(node['sub_partition'])) { collect(item,section,depth + 1); }
    }
    for (final start in RegExp(r'"categoryData"\s*:\s*\[').allMatches(source).take(6)) {
      for (final item in _rows(_jsonAt(source,start.end-1))) { collect(item,'',0); }
      if (result.isNotEmpty) break;
    }
    if (result.isEmpty) throw const Failure(Problem.unavailable,'未取得抖音分区，可手动添加分区');
    return result;
  }

  @override
  Future<List<Room>> area(String area,int page) async {
    if (!RegExp(r'^\d{1,24},\d{1,5}$').hasMatch(area)) throw const Failure(Problem.malformed,'请填写分区号和类型');
    final parts = area.split(',');
    final response = await data('webcast.amemv.com','/webcast/web/partition/detail/room/v2/',{
      'aid':'6383','app_name':'douyin_web','live_id':'1','device_platform':'web',
      'language':'zh-CN','browser_language':'zh-CN','browser_platform':'Win32',
      'browser_name':'Chrome','browser_version':'120.0.0.0','cookie_enabled':'true',
      'screen_width':'1920','screen_height':'1080','partition':parts.first,
      'partition_type':parts.last,'count':'15','offset':((page-1)*15).toString(),
    });
    return _roomCards(response['data']);
  }

  final _shows = _Broadcasts();
  String? _visitor;

  Future<String> broadcast(RoomId room) async {
    if (room.source != id || !valid(room.value)) throw const Failure(Problem.malformed,'抖音房号无效');
    if (_shows.recent(room) == null) await resolve(stub(room.value));
    return _shows.recent(room) ?? (throw const Failure(Problem.unavailable,'未取得抖音场次'));
  }
  /// Live search uses one JSON result. The general endpoint may frame
  /// multiple documents by the number of UTF-8 bytes, not code units.
  Iterable<Json> _documents(String source) sync* {
    final text=source.trimLeft();
    if(text.startsWith('{')) {
      final value=jsonDecode(text);
      if (value is! Json) throw const FormatException();
      yield value;
      return;
    }
    final bytes=utf8.encode(text);
    int pos=0;
    for(int i=0;i<128 && pos<bytes.length;i++) {
      final lf=bytes.indexOf(10,pos);
      if(lf<pos || lf-pos>64) throw const FormatException();
      final n=int.tryParse(ascii.decode(bytes.sublist(pos,lf)).trim().split(';').first,radix:16);
      pos=lf+1;
      if(n==null || n<0 || n>bytes.length-pos) throw const FormatException();
      if(n==0) break;
      final item=jsonDecode(utf8.decode(bytes.sublist(pos,pos+n)));
      pos+=n;
      if(pos<bytes.length && bytes[pos]==13) pos++;
      if(pos<bytes.length && bytes[pos]==10) pos++;
      if(item is Json) yield item;
    }
  }

  // The displayed number on Douyin changes meaning by room. In online
  // mode the cumulative field can be zero or a lower bound such as 10万+.
  (int?,int?) _audienceCounts(Json data) {
    final view=_map(data['room_view_stats']),stats=_map(data['stats']);
    final mode=int.tryParse(_str(view['display_type']));
    int? first(Iterable<Object?> raw,{bool positive=false}) {
      for (final value in raw) {
        final count=Room.count(value);
        if (count!=null && (!positive || count>0)) return count;
      }
      return null;
    }
    final online=first([
      data['user_count'],data['user_count_str'],data['online_user_count'],data['online_user_for_anchor'],
      if (mode==1) view['display_value'],
      for (final fields in [view,stats]) ...[
        fields['user_count'],fields['online_user_count'],fields['online_user_for_anchor'],
      ],
    ]);
    final total=mode==1?null:first([
      if (mode==null || mode==3) view['display_value'],
      for (final fields in [view,stats,data]) ...[fields['total_user_str'],fields['total_user']],
    ],positive:true);
    return (online,total);
  }

  Room? _result(Json item) {
    final author=_map(item['aweme_info']);
    final keys=[item['lives'],item['live'],item['live_info'],author['live_info'],item['data'],item];
    for(final key in keys) {
      final envelope=_streamObject(key);
      final raw=_streamObject(envelope['rawdata']??envelope['raw_data']??envelope);
      final inner=_streamObject(raw['room']);
      final owner={..._map(inner['owner']),..._map(raw['owner'])};
      final broadcast=[raw['id_str'],raw['room_id_str'],inner['id_str'],inner['id'],
          raw['room_id'],raw['roomId']].map(_str).where(_digits.hasMatch).firstOrNull;
      if(broadcast==null || raw['status']==null && inner['status']==null) continue;
      final number=[owner['web_rid'],raw['web_rid'],inner['web_rid']]
          .map(_str).where(valid).firstOrNull??broadcast;
      final name=_firstLabel([owner['nickname'],raw['nickname'],item['nickname']]);
      final (area,group)=_partition(inner.isNotEmpty?inner:raw);
      final live=_number(raw['status']??inner['status'])==2;
      final counts=_audienceCounts({...raw,...inner});
      return Room(RoomId(id,number),name:name.isEmpty?number:name,
          online:live?counts.$1:null,
          facts:live?_sessionTotals(number,counts.$2):null,
          userId:_str(owner['id_str']??owner['id']),
          publicHandle:Room.displayHandle(owner['display_id']),
          title:_firstLabel([raw['title'],inner['title'],item['title'],item['desc'],name]),
          cover:_picture([owner['avatar_large'],raw['cover'],inner['cover'],raw['cover_url']]),
          avatar:_picture([owner['avatar_thumb'],owner['avatar_large']]),
          status:live?Broadcast.live:Broadcast.offline,areaId:area,group:group);
    }
    return null;
  }

  @override
  Future<List<Room>> search(String text,int page) async {
    final q=text.trim();
    if (q.isEmpty || page<1) return [];
    final direct=recognize(q);
    if(direct!=null || _digits.hasMatch(q)) {
      if (page!=1) return [];
      return [await resolveSharedRoom(direct??stub(q))];
    }
    final generation=_profileVersion;
    void current() {
      if(generation!=_profileVersion) throw const Failure(Problem.cancelled,'账号已切换，请重新搜索');
    }
    const login=Failure(Problem.login,'抖音要求登录后直搜。可粘贴直播分享链接或输入房间号');
    Failure? reason;
    bool answered=false;
    for(final path in ['/aweme/v1/web/live/search/','/aweme/v1/web/general/search/stream/']) {
      try {
        final body=await http.read(Uri.https('www.douyin.com',path,{
          'aid':'6383','device_platform':'webapp','channel':'channel_pc_web',
          'search_channel':'aweme_live','keyword':q,'offset':((page-1)*30).toString(),
          'count':'30','os_version':'10',
          if (path.contains('/live/')) ...{
            'list_type':'single','search_source':'switch_tab',
            'need_filter_settings':'1','query_correct_type':'1',
          },
        }),headers:{...headers,'Referer':'https://www.douyin.com/search/'+
            Uri.encodeComponent(q)+'?source=switch_tab&type=live'},maxBytes:4194304);
        current();
        final result=<RoomId,Room>{};
        bool hasList=false;
        for(final doc in _documents(body)) {
          final code=_number(doc['status_code']);
          if(code==2483 || code==20003) throw login;
          if(code!=0) throw const Failure(Problem.unavailable,'抖音搜索暂时不可用，请粘贴房间链接');
          if(doc['data'] is! List) continue;
          hasList=true;
          for (final row in _rows(doc['data']).take(100)) {
            final room=_result(row);
            if(room!=null) result[room.id]=room;
          }
        }
        if(result.isNotEmpty) return result.values.toList();
        if(hasList) {answered=true;} else {reason??=const Failure(Problem.malformed,'抖音未返回有效的搜索列表');}
      } on Failure catch(e) {
        current();
        if(e.kind==Problem.login) {reason=e;break;}
        reason??=e;
      } catch (_) {
        current();
        reason??=const Failure(Problem.transport,'抖音搜索连接或响应异常，可粘贴房间链接');
      }
    }
    // A public category matches a topic, not necessarily a user name.
    final alternate=<RoomId,Room>{};
    try {
      final categories=await searchAreas(q);
      current();
      for(final entry in categories.entries.where((e)=>e.value.toLowerCase().contains(q.toLowerCase())).take(3)) {
        try {
          final batch=await area(entry.key,page);
          current();
          for(final room in batch) {alternate[room.id]=room;}
        } catch (_) {
          current();
          reason??=const Failure(Problem.unavailable,'抖音分区暂时不可用');
        }
      }
    } catch (_) {
      current();
      reason??=const Failure(Problem.unavailable,'抖音分区搜索未响应');
    }
    if (alternate.isNotEmpty) return alternate.values.toList();
    if (!answered && reason!=null) throw reason;
    return [];
  }

  @override
  Future<Map<String,String>> searchAreas(String keyword) async {
    final body = await data(home,'/webcast/web/partition/search/',{'keyword':keyword,'aid':'6383'});
    final items=_map(body['data'])['SearchResult'];
    if (items is! List) throw const Failure(Problem.malformed,'抖音分区搜索暂不可用');
    final rows=_rows(items);
    final result = <String,String>{};
    for (final row in rows) {
      final area = _map(row['partition']);
      final key = _str(area['id_str']??area['id']) + ',' + _str(area['type']);
      final name = _hostName(area['title'],'');
      if (RegExp(r'^\d{1,24},\d{1,5}$').hasMatch(key) && name.isNotEmpty) result[key] = name;
    }
    return result;
  }

  AreaReference? _road(Json room) {
    final raw=room['partition_road_map']??room['partitionRoadMap'];
    AreaReference? best,first;
    var deepest=-1,visited=0;
    void visit(Object? value,int depth) {
      if (depth>6 || ++visited>96) return;
      if (value is List) {
        for(final child in value.take(16)) { visit(child,depth); }
        return;
      }
      final node=_map(value);
      if (node.isEmpty) return;
      final item=_map(node['partition']??node);
      final code=_str(item['id_str']??item['id'])+','+_str(item['type']);
      final ref=DouyinPartition.parse(code,name:_hostName(item['title'],''));
      if (ref!=null && depth>=deepest) {
        first??=ref;
        best=ref;
        deepest=depth;
      }
      visit(node['sub_partition']??node['child_partition']??
          item['sub_partition']??item['child_partition'],depth+1);
    }
    if (raw is List) {
      for (final (index,part) in raw.take(16).indexed) { visit(part,index==0?0:1); }
    } else {
      final root=_map(raw);
      visit(root['parent_partition'],0);
      visit(root,0);
    }
    final game=_map(_map(room['game_data'])['game_tag_info']);
    final tag=_firstLabel([game['game_tag_id'],room['game_tag_id']]);
    final result=best??DouyinPartition.parse(tag+',1');
    if (result==null) return null;
    final name=_firstLabel([if (result.name!=result.code) result.name,
        room['tag_name'],game['game_tag_name'],result.code]);
    return (code:result.code,name:name,
        parent:first!=null && first?.code!=result.code?first!.code:'');
  }

  (String,String) _partition(Json room) {
    final item=_road(room);
    return (item?.code??'',item?.name??_str(room['tag_name']));
  }

  @override
  Future<AreaReference?> partitionForRoom(Room room) async {
    if (room.id.source!=id || !valid(room.id.value)) {
      throw const Failure(Problem.malformed,'请使用抖音直播间编号或链接');
    }
    final generation=_profileVersion;
    final data=await _roomData(room);
    if (generation!=_profileVersion) throw const Failure(Problem.cancelled,'来源已更新，请重新解析');
    return _road(data);
  }

  Uri? _picture(List<Object?> fields) {
    for (final field in fields) {
      final urls=field is Json?field['url_list']??field['url']:field;
      final Iterable<Object?> values=urls is List?urls.take(8):[urls];
      for (final value in values) {
        if (value is! String || value.length>4096 || value.trim().isEmpty) continue;
        final uri=_webUrl(value);
        if (uri!=null && !uri.hasPort && !uri.hasFragment) return uri;
      }
    }
    return null;
  }

  List<Room> _roomCards(Object? data) {
    final rows=data is Json?data['data']:data;
    if (rows is! List) throw const Failure(Problem.unavailable,'抖音未返回房间列表');
    final rooms=<Room>[],seen=<String>{};
    for (final cardData in _rows(rows).take(200)) {
      final raw=[_map(cardData['data']),_map(cardData['room']),cardData].where((item)=>
          item['owner'] is Json || item['title']!=null || item['id_str']!=null ||
          item['stream_url'] is Json).firstOrNull;
      if (raw==null) continue;
      final user=_map(raw['owner']??cardData['owner']);
      final code=[cardData['web_rid'],user['web_rid'],raw['web_rid'],raw['id_str'],raw['id']]
          .map(_str).where(valid).firstOrNull;
      if (code==null || !seen.add(code)) continue;
      final room=card(raw,code,envelope:cardData);
      remember(room,qualities(raw));
      rooms.add(room);
    }
    return rooms;
  }

  Room card(Json data,String number,{Json envelope=const {}}) {
    final (area,group)=_partition({
      if (envelope['partition_road_map']!=null) 'partition_road_map':envelope['partition_road_map'],
      ...data,
    });
    final user = _map(data['owner']??envelope['owner']);
    final full = _str(data['id_str'] ?? data['id']);
    final key=RoomId(id,number);
    if (_digits.hasMatch(full)) _shows.update(key,full);
    _mediaNames.remove(key);
    final streamName=_broadcast(_streamObject(data['stream_url']));
    if (streamName.isNotEmpty && streamName.length<=512) {
      _mediaNames[key]=(streamName,_profileVersion);
      if (_mediaNames.length>300) _mediaNames.remove(_mediaNames.keys.first);
    }
    final counts=_audienceCounts(data);
    final name = _firstLabel([user['nickname'],envelope['nickname']]);
    return Room(
      RoomId(id, number),
      name: name.isEmpty ? number : name,
      userId: _str(user['id_str']),
      publicHandle:Room.displayHandle(user['display_id']),
      broadcastId:_occurrenceNumber(full),
      areaId:area,group:group,
      online:counts.$1,facts:_sessionTotals(number,counts.$2),
      title:_firstLabel([data['title'],envelope['title'],name]),
      cover:_picture([data['cover'],envelope['cover'],data['cover_url'],envelope['cover_url']]),
      avatar:_picture([user['avatar_thumb'],user['avatar_large'],envelope['avatar_thumb']]),
      started: _time(data['start_time']) ?? _time(data['create_time']),
      status: Broadcast.live,
    );
  }

  List<Line> qualities(Json room) =>
      _DouyinQuality.read(this,_streamObject(room['stream_url']));

  @override
  Future<List<Room>> directory(int page) async {
    final response = await data(home, '/webcast/feed/', {
      'aid': '6383',
      'app_name': 'douyin_web',
      'need_map': '1',
      'is_draw': '1',
      'inner_from_drawer': '0',
      'enter_source': 'web_homepage_hot_web_live_card',
      'source_key': 'web_homepage_hot_web_live_card',
    });
    return _roomCards(response['data']);
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final info=await _roomData(room);
    if (_number(info['status'])==4) throw const Failure(Problem.offline,'主播已下播');
    return StreamInfo(card(info,room.id.value),qualities(info));
  }

  Future<Json> _roomData(Room room,{bool refresh=false}) async {
    final number=room.id.value;
    final direct=_eventId.hasMatch(number);
    final cached=direct || refresh?null:_shows.recent(room.id);
    final generation=_profileVersion;
    String? long=direct?number:cached;
    Json info = {};
    if (long == null) {
      final html = await http.read(
        Uri.https(home, '/' + number),
        headers: headers,
        maxBytes: 8388608,
      );
      final page=_DouyinPage(html);
      final text=page.text;
      _visitor = RegExp(r'"user_unique_id"\s*:\s*"?(\d{19})"?').firstMatch(text)?[1] ?? _visitor;
      for (final state in page.rooms) {
        final actual = _map(state['room']);
        if (actual.isEmpty) continue;
        final publicId=_str(_map(actual['owner'])['web_rid']);
        if (!direct && _isPublic(publicId) && publicId!=number) continue;
        info = {...actual,
          if (state['partition_road_map']!=null && actual['partition_road_map']==null)
            'partition_road_map':state['partition_road_map']};
        final candidate = _str(
          actual['id_str'] ?? actual['id'] ?? state['roomId'],
        );
        if (_digits.hasMatch(candidate)) {
          long = candidate;
          break;
        }
      }
    }
    if (long != null) {
      try {
        final reply = await data(
          'webcast.amemv.com',
          '/webcast/room/reflow/info/',
          {
            'type_id': '0',
            'live_id': '1',
            'room_id': long,
            'sec_user_id': '',
            'version_code': '99.99.99',
            'app_id': '6383',
          },
        );
        final envelope=_map(reply['data']);
        final item=_map(envelope['room']);
        if (item.isNotEmpty) {
          final identity=_firstLabel([item['id_str'],item['id']]);
          if (identity.isNotEmpty && identity!=long) {
            throw const Failure(Problem.malformed,'平台返回的场次与请求不一致');
          }
          final road=item['partition_road_map']??item['partitionRoadMap']??
              envelope['partition_road_map']??info['partition_road_map']??info['partitionRoadMap'];
          info={...item,if (road!=null) 'partition_road_map':road};
        }
      } catch (error) {
        if (error is Failure && error.kind==Problem.cancelled) rethrow;
        if (info.isEmpty && (cached==null || error is! Failure ||
            !const {404,410}.contains(error.httpStatus))) rethrow;
      }
    }
    if(generation!=_profileVersion) throw const Failure(Problem.cancelled,'来源已更新，请重新解析');
    final returned=_firstLabel([_map(info['owner'])['web_rid'],info['web_rid']]);
    if(!direct && _isPublic(returned) && returned!=number) {
      throw const Failure(Problem.unavailable,'平台返回的主播与请求不一致');
    }
    if (cached!=null && (info.isEmpty || _number(info['status'])==4)) {
      if (_shows.recent(room.id)==cached) _shows.clear(room.id);
      return _roomData(room,refresh:true);
    }
    if (info.isEmpty) throw const Failure(Problem.unavailable, '抖音暂未返回直播详情');
    if (_number(info['status'])==4 && _shows.recent(room.id)==long) _shows.clear(room.id);
    if (long != null && _str(info['id_str']).isEmpty) info = {...info,'id_str':long};
    return info;
  }
}
