part of 'astra_providers.dart';

final class _LiveMeMissing implements Exception {
  const _LiveMeMissing();
}

typedef _LiveMeMapping=({String owner,String show});
typedef _LiveMeDelivery=({Room room,List<Line> lines});

// Local to one player recovery. Never store failed deliveries with the
// presenter's public identity or use them to suppress a restarted show.
final class _LiveMeRetry {
  _LiveMeRetry(Room previous,Line selected,Set<Object> attempted)
      : show=previous.liveOccurrence,tier=selected.tierKey,audio=selected.audioOnly,
        failed=Set<Object>.unmodifiable(attempted);
  final String show,tier;
  final bool audio;
  final Set<Object> failed;
  bool matches(Line line)=>line.tierKey==tier && line.audioOnly==audio;
  bool available(String vid,List<Line> options)=>options.any((line)=>
      matches(line) && (vid!=show || !failed.contains(line.deliveryKey)));
}

class LiveMe extends _DirectorySite with _PresenterSearch implements PagedRoomDirectory,ScopedPresenterLookup,PresenterLineRecovery,ListingRevisions {
  LiveMe(Transport web, {this.observed,this.signingSuffix = const String.fromEnvironment('LIVEME_WEB_SUFFIX')})
      : super(web,'liveme','LiveMe','www.liveme.com');
  final String signingSuffix;
  static const _host = 'live.liveme.com';
  static const _client = {'alias':'liveme','os':'web','tongdun_black_box':'1'};
  static final _random = Random.secure();
  static final _long = LiveMeLink.longId;
  static final _short = LiveMeLink.shortId;
  final Iterable<Room> Function()? observed;
  int _sequence = 0;

  @override
  bool valid(String code) => _short.hasMatch(code) || RegExp(r'^[uv]-[1-9]\d{12,23}$').hasMatch(code);

  @override
  Room? recognize(String input) {
    for (final link in shareLinks(input.trim())) {
      final page=LiveMeLink.parse(link);
      if (page==null) continue;
      final key=page.key;
      if (!key.startsWith('v-')) return stub(key);
      // Keep a locale-specific mobile share path for an explicit lookup.
      // The catalogue and ordinary follows continue to use the short ID.
      return Room(RoomId(id,key),name:title+' · '+key,title:title,
          lookupHint:true,link:page.page);
    }
    return null;
  }

  @override
  String? pathId(Uri uri)=>LiveMeLink.parse(uri)?.key;

  Json _result(Json root) {
    final code=_number(root['status']);
    if (code==400 || code==404 || code==500 && _str(root['msg']).toLowerCase().contains('not exist')) {
      throw const _LiveMeMissing();
    }
    if (code==420 || code==429) throw const Failure(Problem.throttled,'LiveMe 请求受限，请稍后重试');
    if (code==401 || code==403) throw const Failure(Problem.login,'LiveMe 暂未开放访客访问');
    if (code!=200 || root['data'] is! Json) {
      throw Failure(code>=500?Problem.transport:Problem.malformed,'LiveMe 未返回公开资料');
    }
    return _map(root['data']);
  }

  Future<Json> _get(String path,Map<String,String> params) async =>
      _result(await data(_host,path,{..._client, '_time':DateTime.now().millisecondsSinceEpoch.toString(),
          'h5':'1','thirdchannel':'6',...params}));

  ListingNotice? _access(Json video) {
    if (_number(video['ispvt'])==1 || video['ispvt']==true ||
        _number(video['is_forbid'])==1 || video['is_forbid']==true) return ListingNotice.restricted;
    if (_number(video['livebptype'])==7) return ListingNotice.paid;
    final raw=video['hot_label_v2'];
    Object? label=raw;
    if (raw is String) {
      if (raw.length>65536) return null;
      try { label=jsonDecode(raw); } on FormatException { return null; }
    }
    if (label is! Json || label['text'] is! String) return null;
    final text=(label['text'] as String).trim().toLowerCase();
    return text=='paid broadcast'?ListingNotice.paid:null;
  }

  static const _localChat='LiveMe 仅支持本地弹幕。热度、正在观看和累计观看分别显示。';
  static final _region=RegExp(r'^[A-Z]{2}$');
  static String _country(Iterable<Object?> values) {
    for (final raw in values) {
      final value=_str(raw).toUpperCase();
      if (_region.hasMatch(value)) return value;
    }
    return '';
  }

  static const _genericTitles={'Click for fun!','¡Haz clic para divertirte!',
      'Clique e divirta-se!','Нажмите и веселитесь!','انقر للمتعة!'};

  static int? _integer(Object? value)=>value is int?value:
      value is String?int.tryParse(value.trim(),radix:10):null;

  static bool _badCount(Object? value)=>
      value!=null && value!='' && (_integer(value)??-1)<0;

  static String? _name(Iterable<Object?> values) {
    for (final value in values) {
      if (value==null) continue;
      if (value is! String || value.length>131072) return null;
      final text=value.trim();
      if (text.isNotEmpty) return text;
    }
    return null;
  }

  // vtime is Unix seconds. A malformed timestamp does not invalidate
  // the broadcast, but must not become a different occurrence or duration.
  static DateTime? _started(Object? raw) {
    if (raw is String && !RegExp(r'^[0-9]{1,10}$').hasMatch(raw.trim())) return null;
    final seconds=_integer(raw);
    if (seconds==null || seconds<=0 || seconds>9999999999) return null;
    return DateTime.fromMillisecondsSinceEpoch(seconds*1000,isUtc:true);
  }

  static bool _differentStarts(Room a,Room b)=>a.started!=null && b.started!=null &&
      !a.started!.isAtSameMomentAs(b.started!);

  Uri? _image(List<Object?> items) {
    for (final raw in items) {
      if (raw is! String || raw.length>8192) continue;
      final uri=_webUrl(raw);
      if (uri!=null && uri.userInfo.isEmpty && !uri.hasFragment &&
          const ['esxscloud.com','liveme.com','linkv.fun'].any((host)=>_atHost(uri.host,host))) {
        return uri.replace(scheme:'https');
      }
    }
    return null;
  }

  static bool _conflicts(String expected,Object? raw) {
    final other=_str(raw);
    return other.isNotEmpty && expected!=other;
  }

  static _LiveMeMapping? _videoIdentity(Json row,{Json user=const {}}) {
    final owner=_str(row['userid']??user['userid']??user['uid']);
    final rawId=row['vid']??row['vdoid'];
    if (rawId!=null && rawId is! String) return null;
    final vid=_str(rawId);
    if (!_long.hasMatch(owner) || vid.isNotEmpty && !_long.hasMatch(vid) || _conflicts(owner,user['userid']) ||
        _conflicts(owner,user['uid']) || _conflicts(vid,row['vdoid'])) return null;
    return (owner:owner,show:vid);
  }

  Room? _card(Json row,_LiveMeMapping ids,{Json user=const {},Room? profile}) {
    final key=_str(row['ushortid']??user['short_id']);
    if (!_short.hasMatch(key) || _conflicts(key,user['short_id'])) return null;
    final owner=ids.owner,vid=ids.show;
    final online=_integer(row['online']),status=_integer(row['status']),roomState=_integer(row['roomstate']);
    final state=online==0 || status!=null && status!=0 || roomState!=null && roomState!=0
        ? Broadcast.offline : online==1 && status==0 && roomState==0?Broadcast.live:Broadcast.unknown;
    final live=state==Broadcast.live;
    final name=_name([row['uname'],user['uname'],user['nickname'],profile?.name]);
    final rawTitle=row['title'];
    if (name==null || rawTitle!=null && (rawTitle is! String || rawTitle.length>131072) ||
        _badCount(row['likenum']) || live && (_badCount(row['playnumber']) ||
          _badCount(row['watchnumber']) || _badCount(row['heat']))) return null;
    final title=_str(rawTitle);
    final identity=RoomId(id,key);
    return Room(identity,link:identity.publicPage,name:name,
        title:title.isEmpty || _genericTitles.contains(title)?name:title,userId:owner,
        broadcastId:live?vid:'',listingNotice:live?_access(row):null,
        group:_country([row['countryCode'],row['country_code'],user['countryCode'],profile?.group]),
        avatar:_image([row['uface'],user['face'],user['icon']])??profile?.avatar,
        cover:_image([row['videocapture'],row['smallcover']])??profile?.cover,
        online:live?Room.count(row['playnumber']):null,popularity:live?Room.count(row['heat']):null,
        facts:LiveRoomFacts(channel:key,anchorId:owner,followers:profile?.facts?.followers,
          notice:_localChat,introduction:_firstLabel([profile?.facts?.introduction,user['usign']]),
          totalViewers:live?Room.count(row['watchnumber']):null),status:state,
        started:live?_started(row['vtime']):null);
  }

  /// Preserve the advertised kind. A secondary host is still a route of
  /// the same quality. Its position, not the transient CDN name, is stable.
  List<Line> _lines(Json video,RoomId room,{MediaValidity? Function(Uri)? validityFor}) {
    if (_access(video)!=null) return const [];
    final page=room.publicPage;
    if (room.source!=id || !_short.hasMatch(room.value) || page==null) return const [];
    final mediaHeaders={...headers,'Origin':'https://'+home,'Referer':page.toString()};
    final lines=<Line>[];
    // The provider describes two selectable tiers. Duplicates within one
    // tier are not extra routes, but one URI can be advertised by both tiers.
    final seen=<(String,Uri)>{};
    final counts=<String,int>{};
    var budget=0;
    void collect(Object? raw,String tier,String format,int depth) {
      if (depth>5 || (counts[tier+format]??0)>=32 || --budget<0) return;
      if (raw is List || raw is Json) {
        final Iterable<Object?> items=raw is List?raw:(raw as Json).values;
        if (items.length>32) return;
        for (final item in items) {
          if (budget<=0) return;
          collect(item,tier,format,depth+1);
        }
      } else if (raw is String && raw.length<=131072) {
        final text=raw.trim();
        if (text.startsWith('[') || text.startsWith('{')) {
          try { collect(jsonDecode(text),tier,format,depth+1); } on FormatException { return; }
          return;
        }
        if (text.length>65536 || RegExp(r'[\x00-\x20\\\x7f]').hasMatch(text)) return;
        final uri=_webUrl(text);
        if (uri==null || uri.hasFragment || uri.userInfo.isNotEmpty || !ProxyEndpoint.external(uri) ||
            !uri.path.toLowerCase().endsWith(format=='flv'?'.flv':'.m3u8')) return;
        final known=const ['linkv.fun','emolm.com','liveme.com'].any((zone)=>_atHost(uri.host,zone));
        final url=known && !uri.hasPort?uri.replace(scheme:'https'):uri;
        if (!seen.add((tier,url))) return;
        final n=counts.update(tier+format,(v)=>v+1,ifAbsent:()=>1);
        lines.add(Line(url,quality:tier=='source'?'原画':'流畅',qualityId:tier,
            qualityAliases:tier=='source'?const ['source-flv','hls']:const ['smooth-flv'],
            routeId:n==1?format:format+'#'+n.toString(),formatId:format,label:format,
            headers:mediaHeaders,validity:validityFor?.call(url)));
      }
    }
    for (final field in const ['videosource','videosourcemore','hlsvideosource','smallsource','smallsourcemore']) {
      // Bound each published field separately. A nested or full *more list
      // must not consume the parser budget of HLS or the other quality.
      budget=512;
      collect(video[field],field.startsWith('small')?'smooth':'source',
          field=='hlsvideosource'?'hls':'flv',0);
    }
    return lines;
  }

  // The media's version stays with the card. A later page can report
  // the end of a previous broadcast without refreshing this delivery.
  final _cards=<String,({Room room,List<Line> lines,DateTime at,int version})>{};
  // LiveLookup gives each page twelve seconds. Bound the actual read too,
  // so retrying cannot keep joining an expired cursor or profile request.
  static const _pageTimeout=Duration(seconds:12);
  final _pendingPages=<int,({int version,Future<RoomSearchPage> read})>{};
  // Ranking can move the same show across several pages. Keep a few
  // positions, not their expired URLs. A retry can ask those pages first
  // even when the original card was beyond the sequential scan limit.
  final _locations=<String,({List<int> pages,String short,String owner})>{};
  final _versions=<String,({int version,String ended,String owner,bool conflict})>{};
  // Keep assignments only while another room read can still overtake them.
  // A profile read and a directory lookup can outlive a presenter restart.
  final _inspections=<int>{};
  final _assignments=<String,({int version,String owner,String show,bool blocked})>{};
  int _order=0;
  int? _catalogueScope;

  // Requests can overlap a profile switch even on a public directory.
  // Keep sequence numbers monotonic so older finally blocks cannot
  // remove pending work registered for the next profile.
  void Function() _catalogueGuard([void Function()? current]) {
    current?.call();
    final scope=_profileVersion;
    if (_catalogueScope!=scope) {
      _catalogueScope=scope;
      _pendingPages.clear();
      _profiles.clear();
      _pendingVideos.clear();
      _assignments.clear();
      _inspections.clear();
      _cards.clear();
      _versions.clear();
      _locations.clear();
    }
    return () {
      current?.call();
      if (_profileVersion!=scope) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    };
  }

  void _endInspection(int version) {
    _inspections.remove(version);
    if (_inspections.isEmpty) {
      _assignments.clear();
    } else {
      final oldest=_inspections.first;
      _assignments.removeWhere((_,value)=>value.version<oldest);
    }
  }

  // A slow page from an older refresh must not revive a withdrawn card.
  bool _advance(String short,int version,{String ended='',String owner='',bool conflict=false}) {
    if ((_versions[short]?.version??0)>version) return false;
    _versions.remove(short);
    if (_versions.length>=512) _versions.remove(_versions.keys.first);
    _versions[short]=(version:version,ended:ended,owner:owner,conflict:conflict);
    final current=_cards[short]?.room;
    // An old video's stop advances the page ordering, not the freshness
    // of another broadcast's delivery for this same presenter.
    if (ended.isEmpty || current==null || current.userId!=owner || current.liveOccurrence==ended) {
      _cards.remove(short);
    }
    return true;
  }

  // An exact S03 mapping or S05 video can identify an old share even if the
  // show was never in the featured feed. Only S01 provides a page number.
  void _rememberShow(String vid,String short,String owner,{int? page}) {
    if (!_long.hasMatch(vid) || !_short.hasMatch(short) || !_long.hasMatch(owner)) return;
    final prior=_locations.remove(vid);
    final disputed=prior!=null && (prior.short!=short || prior.owner!=owner);
    if (_locations.length>=512) _locations.remove(_locations.keys.first);
    final pages=disputed?const <int>[]:<int>{
      if (page!=null) page,...?prior?.pages,
    }.take(3).toList(growable:false);
    _locations[vid]=(pages:pages,short:disputed?'':short,owner:disputed?'':owner);
  }

  void _rememberCard(Room card,Json item,int page,int version) {
    final short=card.id.value;
    final vid=_str(item['vid']??item['vdoid']);
    // A stop has no cached card. Only the exact old show is withdrawn;
    // the presenter may already be live again under a different video.
    final ended=card.status==Broadcast.offline?vid:'';
    if (!_advance(short,version,ended:ended,owner:card.userId)) return;
    _rememberShow(vid,short,card.userId,page:page);
    if (card.liveOccurrence.isEmpty) return;
    if (_cards.length>=180) _cards.remove(_cards.keys.first);
    _cards[short]=(room:card,lines:_lines(item,card.id),at:DateTime.now(),version:version);
  }

  void _expireCards() {
    final now=DateTime.now();
    _cards.removeWhere((_,entry)=>entry.at.isAfter(now) ||
        now.difference(entry.at)>=const Duration(seconds:50));
  }

  ({Room room,List<Line> lines})? _cached(String vid,{String? short,String? owner,int notBefore=0}) {
    if (!_long.hasMatch(vid)) return null;
    if (short==null && _locations[vid]?.owner=='') {
      throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
    }
    _expireCards();
    ({Room room,List<Line> lines})? found;
    for (final entry in _cards.values) {
      final card=entry.room;
      if (card.liveOccurrence!=vid || short!=null && card.id.value!=short ||
          owner!=null && card.userId!=owner) continue;
      // A page started before playback failed can finish while a newer
      // search is in flight. Do not recover from its old media addresses.
      if (card.listingNotice==null && entry.version<notBefore) continue;
      if (found!=null) throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
      found=(room:card,lines:entry.lines);
    }
    return found;
  }

  static String _pageIdentity(List<Room> rooms) {
    final keys=[for (final room in rooms)
      room.id.value+':'+room.userId+':'+room.liveOccurrence]..sort();
    return keys.join(',');
  }

  // A page number is only a hint. Reconfirm the exact show, short ID and
  // presenter after every read. Never use a nearby room as a replacement.
  Future<({Room room,List<Line> lines})?> _findFeatured(String vid,
      {String? short,String? owner,bool media=false,int notBefore=0,int? inspection,
      _LiveMeRetry? retry,Duration budget=const Duration(seconds:6),void Function()? check}) async {
    final located=_locations[vid];
    final hints=located!=null && located.owner.isNotEmpty &&
        (short==null || short==located.short) && (owner==null || owner==located.owner)
        ? located.pages.where((page)=>page>1).toList(growable:false):const <int>[];
    final seekingPresenter=!media && short==null && located==null;
    final fetched=<int,RoomSearchPage>{};
    final seen=<(String,int)>{};
    final watch=Stopwatch()..start();
    // The whole hint phase may spend at most half the lookup window.
    // Keep the ordinary first page reachable even if every old rank stalls.
    for (var step=-hints.length;step<=12;step++) {
      if (step==0) continue;
      check?.call();
      final hinted=step<0;
      final number=hinted?hints[hints.length+step]:step;
      // A stale scan must not start a later page with a fresh request
      // number after another lookup has already confirmed a restart.
      if (inspection!=null && short!=null && owner!=null) {
        _checkAssignment(inspection,short,owner,vid);
        _newerListing(inspection,short,owner,vid);
      }
      final remaining=(hinted?budget~/2:budget)-watch.elapsed;
      if (remaining<=Duration.zero) {
        if (hinted) continue;
        break;
      }
      final RoomSearchPage batch;
      try {
        // A successful hint is already the answer for its page. Carry
        // forward its pagination information without a second request.
        final allowance=hinted?remaining~/(-step):remaining;
        batch=fetched[number]??await _directory(number,notBefore:notBefore).timeout(allowance);
        check?.call();
        if (hinted) fetched[number]=batch;
      } on TimeoutException {
        if (hinted) continue;
        break;
      } on Failure catch (e) {
        if (_terminalLookup(e)) rethrow;
        if (hinted && (e.kind==Problem.unavailable || e.kind==Problem.transport)) continue;
        rethrow;
      }
      final match=_cached(vid,short:short,owner:owner,notBefore:notBefore);
      // S01 p1 and p2 contain the same show with different deliveries.
      // A matching identity alone cannot finish a failed-line lookup.
      if (match!=null && (!media || match.room.listingNotice!=null ||
          match.lines.isNotEmpty && (retry==null || retry.available(vid,match.lines)))) return match;
      // An ended card identifies the presenter but carries no playable
      // line. Leave time for the caller to verify the profile and ask for
      // the current programme instead of scanning more pages for the old one.
      if (seekingPresenter && _locations.containsKey(vid)) break;
      // A miss on the old page is not an end-of-list signal. Audience
      // ranking can move or remove the final page between refreshes.
      if (hinted) continue;
      if (!batch.more) break;
      // A co-host-only page has no stable short IDs. It can precede a
      // valid page, so follow next_page within the same lookup budget.
      if (batch.rooms.isEmpty) continue;
      // Repeated identities can still be distinct responses during a
      // retry. Count only the selected tier and never combine two pages.
      final delivery=retry==null || match==null?0:Object.hashAllUnordered(
          match.lines.where(retry.matches).map((line)=>line.deliveryKey));
      if (!seen.add((_pageIdentity(batch.rooms),delivery))) break;
    }
    return null;
  }

  Future<RoomSearchPage> _directory(int page,{int notBefore=0}) async {
    // A retry must not join a page read begun before the delivery failed.
    // Other callers can still share the newer read for this page.
    final check=_catalogueGuard();
    var pending=_pendingPages[page];
    if (pending==null || pending.version<notBefore) {
      final version=++_order;
      pending=(version:version,read:_loadFeatured(page,version,check));
      _pendingPages[page]=pending;
    }
    try {
      final result=await pending.read;
      check();
      return result;
    } finally {
      if (_pendingPages[page]?.version==pending.version) _pendingPages.remove(page);
    }
  }

  @override
  Room? reviseListing(Room previous,Room incoming,{required bool search}) {
    final key=incoming.id.value;
    if (incoming.id!=previous.id || incoming.id.source!=id || !_short.hasMatch(key) ||
        !_long.hasMatch(incoming.userId) || incoming.userId!=previous.userId) return null;
    if (search) {
      // S02 is a presenter hint. It carries no verified broadcast and must
      // not change the watch history or the live state of a follow.
      final state=previous.status==incoming.status?incoming.status:Broadcast.unknown;
      return Room(incoming.id,name:incoming.name,title:incoming.title,
        userId:incoming.userId,link:incoming.link??previous.link,
        avatar:incoming.avatar??previous.avatar,
        group:incoming.group.isEmpty?previous.group:incoming.group,status:state,
        facts:LiveRoomFacts(channel:key,anchorId:incoming.userId,notice:_localChat,
          followers:incoming.facts?.followers??previous.facts?.followers));
    }
    // Keep the stable slot in S01. A late end of show A must not remove B.
    final old=previous.liveOccurrence,next=incoming.liveOccurrence;
    if (old.isEmpty) return next.isNotEmpty?incoming:previous;
    if (next.isEmpty) {
      final end=_versions[key];
      return incoming.status==Broadcast.offline && end!=null &&
          end.ended==old && end.owner==previous.userId ? incoming:previous;
    }
    if (next==old) {
      if (_differentStarts(previous,incoming)) return null;
      return incoming;
    }
    final before=previous.started,after=incoming.started;
    if (before!=null && after!=null) {
      if (after.isAfter(before)) return incoming;
      if (after.isBefore(before)) return previous;
    }
    // An ID by itself does not tell us which of two shows is newer.
    return null;
  }

  @override
  RoomQuery openDirectory({String? area}) {
    if (area!=null) return (_) async=>_noHits;
    // A pull-to-refresh creates a new reader. Keep coalescing within it,
    // but do not join a page that was already in flight before the refresh.
    final check=_catalogueGuard();
    final opened=_order+1;
    return _roomCursor<String>(this,(page,_) async {
      check();
      final batch=await _directory(page,notBefore:opened);
      check();
      // A page of the same hosts can contain new shows. A union-only page
      // has no public identity to compare. In both cases respect next_page.
      final cursor=batch.rooms.isEmpty?'union-'+page.toString():_pageIdentity(batch.rooms);
      return (rooms:batch.rooms,next:batch.more?cursor:null);
    },limit:1000);
  }

  Future<RoomSearchPage> _loadFeatured(int page,int version,void Function() check) async {
    _inspections.add(version);
    try {
      final body=_result(await data('lvapi.liveme.com','/live/featurelist',{
        'countryCode':'GLOBAL','page_index':page.toString(),'page_size':'20','pid':'3','posid':'3002','h5':'1',
      }).timeout(_pageTimeout));
      check();
      final rows=body['video_info'];
      if (rows is! List || rows.length>100) throw const Failure(Problem.malformed,'LiveMe 推荐数据异常');
      // The previous reader can still display its own page. Once a newer
      // read has taken its place, it must not seed a missing card, erase
      // a delivery on a duplicate, or change the old-video lookup table.
      final publish=_pendingPages[page]?.version==version;
      _expireCards();
      final result=<String,Room>{};
      final accepted=<String,Json>{};
      final identities=<String,_LiveMeMapping>{};
      final conflicts=<String>{};
      void dispute(String key) {
        conflicts.add(key);
        result.remove(key);
        accepted.remove(key);
        if (publish) _advance(key,version,conflict:true);
      }
      var candidates=0;
      for (final item in rows) {
        if (item is! Json) {
          candidates++;
          continue;
        }
        if (item['ushortid']==null) continue;
        candidates++;
        final key=_str(item['ushortid']);
        if (!_short.hasMatch(key) || conflicts.contains(key)) continue;
        final current=_assignments[key];
        // A broken title or count does not erase an otherwise complete
        // short/user/video tuple. Check both row orders before caching S01.
        final ids=_videoIdentity(item);
        if (ids==null) continue;
        if (ids.show.isNotEmpty && (current?.version??0)<=version &&
            (_versions[key]?.version??0)<=version && identities.putIfAbsent(key,()=>ids)!=ids) {
          dispute(key);
          continue;
        }
        final room=_card(item,ids);
        if (room==null) continue;
        // The page can finish after a later lookup has established that the
        // short ID is offline or has changed hands. Protect the visible result
        // as well as the delivery cache, preserving next_page for filtered rows.
        if (current!=null && current.version>version &&
            (current.blocked || current.owner!=room.userId || current.show!=room.liveOccurrence)) {
          candidates--;
          continue;
        }
        if ((_versions[key]?.version??0)>version) {
          final latest=_cards[key]?.room;
          if (latest!=null && latest.userId==room.userId) {
            result[key]=latest;
          } else {
            candidates--;
          }
          continue;
        }
        final previous=result[key];
        if (previous!=null) {
          final before=accepted[key];
          // Offline and unknown cards do not expose a liveOccurrence, but
          // their raw video ids can still disagree on the same page.
          final first=_str(before?['vid']??before?['vdoid']);
          final second=_str(item['vid']??item['vdoid']);
          if (previous.userId!=room.userId || previous.liveOccurrence!=room.liveOccurrence ||
              first.isNotEmpty && second.isNotEmpty && first!=second ||
              previous.listingNotice!=room.listingNotice || previous.status!=room.status ||
              _differentStarts(previous,room)) {
            dispute(key);
          } else if (before!=null && room.liveOccurrence.isNotEmpty && room.listingNotice==null &&
              _lines(before,room.id).isEmpty && _lines(item,room.id).isNotEmpty) {
            // Retain one whole, usable response for an identical programme.
            // Replacing the value preserves the first card's list position.
            result[key]=room;
            accepted[key]=item;
          }
          continue;
        }
        result[key]=room;
        accepted[key]=item;
      }
      if (candidates>0 && result.isEmpty) throw const Failure(Problem.malformed,'LiveMe 推荐数据异常');
      // Never publish a partial page's association before duplicate checks.
      if (publish) {
        for (final entry in accepted.entries) {
          final incoming=result[entry.key]!;
          final known=_cards[entry.key]?.room;
          // Feed rank can put an older show *after* the current one.
          // Keep its page hint, but never seed a later entry with older media.
          if (known!=null && known.userId==incoming.userId &&
              incoming.liveOccurrence.isNotEmpty && known.liveOccurrence!=incoming.liveOccurrence &&
              incoming.started!=null && known.started!=null &&
              incoming.started!.isBefore(known.started!)) {
            _rememberShow(incoming.liveOccurrence,entry.key,incoming.userId,page:page);
            result[entry.key]=known;
            continue;
          }
          _rememberCard(incoming,entry.value,page,version);
        }
      }
      return (rooms:result.values.toList(),more:_number(body['next_page'])==1);
    } on _LiveMeMissing {
      throw const Failure(Problem.unavailable,'LiveMe 未返回公开资料');
    } finally {
      _endInspection(version);
    }
  }

  @override
  Future<List<Room>> directory(int page) async {
    if (page<1 || page>1000) return const [];
    return (await _directory(page)).rooms;
  }

  @override
  RoomQuery openRoomSearch(String keyword,{bool Function()? current})=>_presenterPages(this,current,
      (page,check)=>_search(keyword.trim(),page,check:check),limit:1000);

  @override
  Future<List<Room>> search(String text,int page) async=>(await _search(text.trim(),page)).rooms;

  Future<RoomSearchPage> _search(String text,int page,{void Function()? check}) async {
    if (page<1 || page>1000) return _noHits;
    try {
      final room=recognize(text)??(valid(text)?stub(text):null);
      if (room!=null) {
        if (page!=1) return _noHits;
        final hit=await _inspect(room,media:false,guard:check);
        return (rooms:[hit.room],more:false);
      }
      if (!_searchWords(text,limit:256) || _shareAddress.hasMatch(text)) return _noHits;
      final current=_catalogueGuard(check);
      final response=await _people(text,page);
      current();
      return response;
    } on _LiveMeMissing {
      return _noHits;
    } on Failure catch (failure) {
      if (failure.httpStatus==404) return _noHits;
      rethrow;
    }
  }

  Future<Json> _video(String videoId) async {
    if (signingSuffix.isEmpty) throw const Failure(Problem.unavailable,'当前客户端仅能播放推荐页提供公开线路的场次');
    const app = 'LM6000101139961122666757';
    const symbols = 'ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678';
    String random(int count) => List.generate(count, (_) => symbols[_random.nextInt(symbols.length)]).join();
    String digest(String input) => md5.convert(utf8.encode(input)).toString();
    final now = DateTime.now().millisecondsSinceEpoch.toString();
    final stamp = now + (_sequence++ % 10).toString();
    final form = {
      '_time':now,'thirdchannel':'6','videoid':videoId,'area':'en',
      'vali':random(4) + 'l' + random(4) + 'm' + random(5),
      'lm_s_id':app,'lm_s_ts':stamp,'lm_s_str':digest(stamp),'lm_s_ver':'1','h5':'1',
    };
    final values = {..._client,...form}, keys = values.keys.toList()..sort();
    final sum = digest(keys.map((key) => key + values[key]!).join() + app + stamp + signingSuffix);
    final reply = await http.read(Uri.https(_host,'/live/queryinfosimple',_client),form:form,
        headers:{...headers,'Origin':'https://' + home,'lm-s-sign':sum});
    return _result(_map(jsonDecode(reply)));
  }

  Future<RoomSearchPage> _people(String text,int page,{String? expectedOwner}) async {
    const size=20;
    final result=await _get('/search/searchKeyword',{
      'type':'1','page':page.toString(),'pageSize':size.toString(),'keyword':text,
      'tuid':'','uid':'','token':'','androidid':'',
    });
    final rows=result['data_info'];
    if (rows is! List || rows.length>100) throw const Failure(Problem.malformed,'LiveMe 搜索结果异常');
    final rooms=<String,Room>{};
    final owners=<String,String>{};
    final conflicts=<String>{};
    final hints=<String,Broadcast>{};
    for (final user in _rows(rows)) {
      final key=_str(user['short_id']),owner=_str(user['user_id']);
      if (!_short.hasMatch(key) || !_long.hasMatch(owner) || conflicts.contains(key)) continue;
      // Both IDs remain meaningful when a nickname or count is unusable.
      // Check them before dropping display data, in either row order.
      if (expectedOwner!=null && key==text && owner!=expectedOwner) return _noHits;
      if (owners.putIfAbsent(key,()=>owner)!=owner) {
        rooms.remove(key);
        conflicts.add(key);
        continue;
      }
      // Check identity and presence separately from presentation. A
      // second row with a broken nickname or count may still contradict
      // the first one. Once disputed, a third copy cannot settle the state.
      final hint=switch (_integer(user['is_live'])) {
        1=>Broadcast.live,0=>Broadcast.offline,_=>Broadcast.unknown,
      };
      final state=hints.update(key,(before)=>before==hint?before:Broadcast.unknown,
          ifAbsent:()=>hint);
      final previous=rooms[key];
      if (previous!=null) {
        if (previous.status!=state) {
          rooms[key]=Room(previous.id,name:previous.name,title:previous.title,
              userId:owner,link:previous.link,avatar:previous.avatar,
              group:previous.group,facts:previous.facts,status:Broadcast.unknown);
        }
        continue;
      }
      final name=_name([user['nickname'],user['uname']]);
      final followers=user['fans_num']??user['follower_count'];
      if (name==null || _badCount(followers)) continue;
      // Union projects can have valid presenter rows without a playable
      // featured card. Their explicit status is a search hint like any other.
      final identity=RoomId(id,key);
      rooms[key]=Room(identity,link:identity.publicPage,name:name,title:name,userId:owner,
          avatar:_image([user['face']]),status:state,
          group:_country([user['countryCode']]),
          facts:LiveRoomFacts(channel:key,anchorId:owner,notice:_localChat,
              followers:Room.count(followers)));
    }
    if (expectedOwner!=null && owners.containsKey(text) && !rooms.containsKey(text)) {
      // An exact but unusable result is not a reason to advance to another
      // ranked page and trust a potentially different snapshot.
      return _noHits;
    }
    if (rows.isNotEmpty && rooms.isEmpty) throw const Failure(Problem.malformed,'LiveMe 搜索结果异常');
    return (rooms:rooms.values.toList(),more:rows.length>=size);
  }

  // Profile presence and a room number are insufficient. Accept either
  // explicit search state, but only for this exact presenter and short ID.
  Future<Room> _listedStatus(Room presenter,String vid,{void Function()? guard}) async {
    // S02 pages are ranked, not an exact short-ID lookup. A full first
    // page can precede the matching presenter. Bound the optional second
    // read and stop immediately on an ambiguous or unknown exact hit.
    for (var index=1;index<=2;index++) {
      final RoomSearchPage page;
      try {
        guard?.call();
        final reading=_people(presenter.id.value,index,expectedOwner:presenter.userId);
        page=index==1?await reading:await reading.timeout(const Duration(seconds:2));
      } on TimeoutException {
        if (index==1) rethrow;
        return presenter;
      } on _LiveMeMissing {
        // A missing keyword is not evidence of a deleted presenter.
        return presenter;
      } on Failure catch (e) {
        if (e.httpStatus==404) return presenter;
        rethrow;
      }
      guard?.call();
      for (final person in page.rooms) {
        if (person.id!=presenter.id) continue;
        if (person.userId!=presenter.userId || person.status==Broadcast.unknown) return presenter;
        return Room(presenter.id,name:presenter.name,title:presenter.title,
          userId:presenter.userId,link:presenter.link,avatar:presenter.avatar??person.avatar,
          cover:presenter.cover,group:_country([presenter.group,person.group]),
          facts:LiveRoomFacts(channel:presenter.id.value,anchorId:presenter.userId,notice:_localChat,
              introduction:presenter.facts?.introduction??'',
              followers:presenter.facts?.followers??person.facts?.followers),
          broadcastId:person.status==Broadcast.live?vid:'',status:person.status);
      }
      if (!page.more) break;
    }
    return presenter;
  }

  // Share only an in-flight public profile request. Do not keep a second
  // live-state cache or treat the profile's online flag as a broadcast.
  final _profiles=<String,Future<Room>>{};
  Future<Room> _presenter(String owner) async {
    final request=_profiles.putIfAbsent(owner,()=>_loadPresenter(owner).timeout(_pageTimeout));
    try {
      return await request;
    } finally {
      if (identical(_profiles[owner],request)) _profiles.remove(owner);
    }
  }

  Future<Room> _loadPresenter(String owner) async {
    final data=await _get('/user/getinfo',{'userid':owner});
    final user=_map(data['user']),info=_map(user['user_info']);
    final key=_str(info['short_id']);
    if (_str(info['uid']??info['userid']??info['cm_openid'])!=owner || !_short.hasMatch(key) ||
        _conflicts(owner,info['userid']) || _conflicts(owner,info['cm_openid'])) {
      throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
    }
    final counts=user['count_info'];
    final name=_name([info['nickname'],info['uname']]);
    if (name==null || counts is! Json || _badCount(counts['follower_count'])) {
      throw const Failure(Problem.malformed,'LiveMe 未返回公开资料');
    }
    final identity=RoomId(id,key);
    return Room(identity,link:identity.publicPage,name:name,title:name,userId:owner,
        avatar:_image([info['big_face'],info['face']]),cover:_image([info['big_cover'],info['cover']]),
        group:_country([info['countryCode']]),
        facts:LiveRoomFacts(channel:key,anchorId:owner,notice:_localChat,
            introduction:_firstLabel([info['usign'],user['usign']]),
            followers:Room.count(counts['follower_count'])));
  }

  // Only a local library observation restores a LiveMe occurrence together
  // with a library time. A pasted or imported room alone is not evidence.
  ({String short,String owner})? _observedShow(String vid) {
    final read=observed;
    if (read==null) return null;
    final matches=<({String short,String owner})>{};
    for (final saved in read()) {
      if (saved.id.source!=id || saved.libraryTimeMs==null || saved.lookupHint ||
          saved.finitePlayback || saved.status!=Broadcast.live || saved.liveOccurrence!=vid ||
          !_short.hasMatch(saved.id.value) || !_long.hasMatch(saved.userId)) continue;
      matches.add((short:saved.id.value,owner:saved.userId));
      if (matches.length>1) throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
    }
    return matches.singleOrNull;
  }

  // A video-only link has no independent presenter key. The public feed
  // and a previously observed broadcast must agree, whichever arrived last.
  ({String short,String owner})? _shareOwner(String vid) {
    final saved=_observedShow(vid);
    final prior=_locations[vid];
    if (prior==null) return saved;
    final pair=(short:prior.short,owner:prior.owner);
    if (prior.owner.isEmpty || saved!=null && pair!=saved) {
      throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
    }
    return pair;
  }

  void _confirmShareOwner(String vid,({String short,String owner})? before,Room result) {
    final after=_shareOwner(vid);
    final pair=(short:result.id.value,owner:result.userId);
    if (before!=null && before!=pair || after!=null && after!=pair) {
      throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
    }
  }

  static Uri? declaredPresenter(Uri source,String html)=>
      _LiveMeSubjects.parse(source,html)?.presenter;

  Future<_LiveMeMapping> _mapping(String short,String expected) async {
    final data=await _get('/liveme_ent/v1/user/uid_vid_by_short_id',{'short_id':short});
    final owner=_str(data['uid']),show=_str(data['vid']);
    if (!_long.hasMatch(owner) || expected.isNotEmpty && owner!=expected) {
      throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
    }
    if (data['vid'] is! String || show.isNotEmpty && !_long.hasMatch(show)) {
      throw const Failure(Problem.malformed,'无效的 LiveMe 场次');
    }
    return (owner:owner,show:show);
  }

  static bool _terminalLookup(Failure failure)=>
      const {Problem.cancelled,Problem.login,Problem.throttled,Problem.unsupported}.contains(failure.kind) ||
      const {401,403,412,429,451}.contains(failure.httpStatus);

  // Status, a pasted link and room entry may all be resolving the same
  // programme. Share only the pending read. A player retry needs a query
  // begun after its failed delivery, even when the video ID did not change.
  final _pendingVideos=<(String,int),({int version,Future<Json?> read})>{};
  // The exact Room returned to the caller owns this one-use handoff. It
  // does not follow a stored ID into favorites, history, or another visit.
  final _shareMedia=Expando<({_LiveMeDelivery delivery,int version,int scope,DateTime at})>();
  Future<Json?> _videoIfPresent(String vid,{int notBefore=0}) async {
    final key=(vid,_profileVersion);
    final short=_locations[vid]?.short;
    if (short!=null && short.isNotEmpty) {
      notBefore=max(notBefore,_versions[short]?.version??0);
    }
    var pending=_pendingVideos[key];
    if (pending==null || pending.version<notBefore) {
      pending=(version:++_order,read:_readCurrentVideo(vid).timeout(_pageTimeout));
      _pendingVideos[key]=pending;
    }
    try {
      return await pending.read;
    } finally {
      if (_pendingVideos[key]?.version==pending.version) _pendingVideos.remove(key);
    }
  }

  // A retired video says nothing about whether the presenter still exists.
  // Preserve access errors and distinguish a missing video from a missing user.
  Future<Json?> _readCurrentVideo(String vid) async {
    try {
      return await _video(vid);
    } on _LiveMeMissing {
      return null;
    } on Failure catch (failure) {
      if (_terminalLookup(failure) || !const {404,410}.contains(failure.httpStatus)) rethrow;
      return null;
    }
  }

  /// Confirm a presenter declared on a user-opened official video page.
  /// The browser supplies no live status, media or durable association.
  Future<Room?> confirmPublicShare(Uri source,Uri target,
      {bool declaredByVideo=false,bool Function()? current}) async {
    final origin=LiveMeLink.parse(source,published:true);
    final declared=LiveMeLink.parse(target,published:true);
    if (origin==null || !origin.key.startsWith('v-') ||
        declared==null || declared.key.startsWith('v-')) return null;
    final check=_catalogueGuard(() {
      if (current?.call()==false) throw const Failure(Problem.cancelled,'已取消');
    });
    final vid=origin.key.substring(2);
    final prior=_shareOwner(vid);
    final owner=prior?.owner??'';
    // An explicit author declaration on the original video page is
    // stronger evidence than arriving at a profile while browsing. On a
    // new device a standalone profile has to be showing this exact video.
    final answer=await _publishedPresenter(stub(origin.key),vid,owner,declared:declared.page,prior:prior,
        requireCurrent:!declaredByVideo && owner.isEmpty,guard:check);
    check();
    if (answer==null) return null;
    final presenter=answer.presenter;
    _confirmShareOwner(vid,prior,presenter);
    // Only S03's actual programme, confirmed against the S04 profile, is
    // reusable here. A page visited by the user cannot bind an old video.
    _rememberShow(answer.mapping.show,presenter.id.value,presenter.userId);
    return presenter;
  }

  // A new device need not have seen the broadcast in its own directory.
  // A bare short ID must still map to this video, unless this device has
  // already observed its exact short ID and presenter for the old video.
  Future<({Room presenter,_LiveMeMapping mapping})?> _publishedPresenter(
      Room candidate,String vid,String expected,{Uri? declared,bool requireCurrent=false,
      ({String short,String owner})? prior,void Function()? guard}) async {
    final source=http;
    final client=source is AccountContext?source.anonymous:source;
    if (declared==null && client is! PublicRoomRedirects) return null;
    final original=LiveMeLink.parse(candidate.link);
    final start=original!=null && original.key=='v-'+vid?original.page:
        Uri.https(home,'/v/'+vid);
    final watch=Stopwatch()..start();
    Future<T> remaining<T>(Future<T> Function() request) {
      guard?.call();
      final left=const Duration(seconds:4)-watch.elapsed;
      if (left<=Duration.zero) throw TimeoutException('LiveMe');
      return request().timeout(left);
    }
    try {
      final target=declared??await remaining(()=>(client as PublicRoomRedirects)
          .expandedRoomLink(start,canonicalPage:declaredPresenter));
      final address=LiveMeLink.parse(target,published:true);
      if (address==null || address.key.startsWith('v-')) return null;
      final value=address.key;
      final byOwner=value.startsWith('u-');
      final owner=byOwner?value.substring(2):'';
      if (byOwner && expected.isNotEmpty && expected!=owner) {
        throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
      }
      Room? profile;
      if (byOwner) {
        profile=await remaining(()=>_optionalProfile(owner,allowMissing:true));
        if (profile==null) return null;
      }
      final short=profile?.id.value??value;
      final mapping=await remaining(()=>_mapping(short,byOwner?owner:expected));
      final uid=mapping.owner,now=mapping.show;
      final observedPair=prior!=null && prior.short==short && prior.owner==uid;
      if ((requireCurrent || !byOwner && !observedPair) && now!=vid) return null;
      profile??=await remaining(()=>_optionalProfile(uid,allowMissing:true));
      if (profile==null) return null;
      final recent=_locations[vid];
      if (profile.id.value!=short || profile.userId!=uid ||
          recent!=null && (recent.short!=short || recent.owner!=uid)) {
        throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
      }
      return (presenter:profile,mapping:mapping);
    } on _LiveMeMissing {
      return null;
    } on Failure catch (failure) {
      if (_terminalLookup(failure)) rethrow;
      if (failure.kind==Problem.transport || failure.httpStatus==404 || failure.httpStatus==410) return null;
      rethrow;
    } on Exception {
      // A missing or unreadable landing page leaves the directory usable.
      return null;
    }
  }

  // An old /v/ share may refer to an ended show. Confirm the exact public
  // association again against the profile, then let the normal room lookup
  // decide which broadcast is current. A supplied URL cannot set this map.
  Future<Room?> _pastPresenter(String vid,String expected,({String short,String owner})? known) async {
    final prior=_locations[vid];
    final pair=prior==null?known:(short:prior.short,owner:prior.owner);
    if (pair==null) return null;
    if (pair.owner.isEmpty || known!=null && pair!=known || expected.isNotEmpty && pair.owner!=expected) {
      throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
    }
    final presenter=await _optionalProfile(pair.owner,allowMissing:true);
    if (presenter==null) return null;
    final latest=_locations[vid];
    if (presenter.id.value!=pair.short || presenter.userId!=pair.owner ||
        prior!=null && latest==null ||
        latest!=null && (latest.short!=pair.short || latest.owner!=pair.owner)) {
      throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
    }
    return presenter;
  }

  ({Room room,List<Line> lines}) _readVideo(Json data,String vid,{Room? profile,bool media=false}) {
    final record=_map(data['video_info']),user=_map(data['user_info']);
    // S01 flags are on the card. S05 also reports denial at the top level.
    final row=data['is_forbid']==true || _number(data['is_forbid'])==1
        ?<String,Object?>{...record,'is_forbid':1}:record;
    final ids=_videoIdentity(row,user:user);
    final card=ids==null || ids.show!=vid?null:_card(row,ids,user:user,profile:profile);
    if (card==null ||
        profile!=null && (profile.id!=card.id || profile.userId!=card.userId)) {
      throw const Failure(Problem.malformed,'LiveMe 返回了其他场次');
    }
    return (room:card,lines:media && card.status==Broadcast.live?_lines(row,card.id):const <Line>[]);
  }

  // A public recommendation can describe a programme without a profile.
  // Merge only stable presenter fields. All media, counters, restrictions
  // and the start time come from the exact programme returned by the feed.
  Room _withPresenter(Room live,Room profile) {
    if (live.id!=profile.id || live.userId!=profile.userId || live.userId.isEmpty) {
      throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
    }
    return Room(live.id,name:live.name==live.id.value?profile.name:live.name,
      title:live.title==live.id.value?profile.name:live.title,
      link:live.link,userId:live.userId,status:live.status,
      group:_country([live.group,profile.group]),
      avatar:live.avatar??profile.avatar,
      cover:live.cover??(profile.status==Broadcast.unknown || profile.liveOccurrence==live.liveOccurrence
          ?profile.cover:null),
      started:live.started,broadcastId:live.broadcastId,listingNotice:live.listingNotice,
      online:live.online,popularity:live.popularity,
      facts:LiveRoomFacts(channel:live.id.value,anchorId:live.userId,
        followers:profile.facts?.followers??live.facts?.followers,
        totalViewers:live.facts?.totalViewers,notice:_localChat,
        introduction:_firstLabel([profile.facts?.introduction,live.facts?.introduction])));
  }

  Future<Room?> _optionalProfile(String owner,{required bool allowMissing}) async {
    try {
      return await _presenter(owner).timeout(const Duration(seconds:2));
    } on TimeoutException {
      // A slow bio does not invalidate a confirmed public programme.
    } on _LiveMeMissing {
      if (!allowMissing) rethrow;
    } on Failure catch (failure) {
      if (_terminalLookup(failure)) rethrow;
      final absent=allowMissing && (failure.httpStatus==404 || failure.httpStatus==410);
      if (!absent && failure.kind!=Problem.transport) rethrow;
    }
    return null;
  }

  Future<({_LiveMeDelivery delivery,Room? profile})?> _featuredDetail(
      String vid,String short,String owner,Room? profile,
      {Room? fallback,int notBefore=0,bool playing=false}) async {
    // S01 always supplies facts for the presenter and total views, even
    // when it has neither a bio nor a follower count. On a status refresh
    // only a profile fetched in this lookup can stand in for S04.
    profile??=await _optionalProfile(owner,allowMissing:playing);
    final presenter=profile??fallback;
    // Re-read after the await. A page refresh may have removed the room,
    // changed its current show or replaced its public listing by a paid one.
    final fresh=_cached(vid,short:short,owner:owner,notBefore:notBefore);
    if (fresh==null) return null;
    final delivery=presenter==null || fresh.room.listingNotice!=null?fresh:
        (room:_withPresenter(fresh.room,presenter),lines:fresh.lines);
    return (delivery:delivery,profile:profile);
  }

  // S01 and S05 can describe the same live video with different deliveries.
  // Select a single S01 response when S05 has no media or a player exhausted
  // the chosen tier. Do not append routes from one response to the other.
  Future<List<Line>> _matchingMedia(Room live,int minimum,int inspection,{_LiveMeRetry? retry,void Function()? guard}) async {
    final vid=live.liveOccurrence,short=live.id.value,owner=live.userId;
    if (live.status!=Broadcast.live || live.listingNotice!=null || !_long.hasMatch(vid)) return const [];
    var entry=_cached(vid,short:short,owner:owner,notBefore:minimum);
    if (entry==null || entry.room.listingNotice==null &&
        (entry.lines.isEmpty || retry!=null && !retry.available(vid,entry.lines))) {
      entry=await _findFeatured(vid,short:short,owner:owner,media:true,notBefore:minimum,
          inspection:inspection,retry:retry,budget:const Duration(seconds:2),check:guard);
      guard?.call();
    }
    if (entry==null || entry.room.listingNotice!=null) return const [];
    final seen=_locations[vid];
    if (seen==null || seen.short!=short || seen.owner!=owner ||
        _differentStarts(live,entry.room)) return const [];
    return entry.lines;
  }

  // Directory reads do not write _assignments. An independent, newer
  // listing can arrive while the old profile, video or search is pending.
  // Compare the card's own version: a later report about an ended video
  // can retain an earlier delivery for a different show.
  ({Room room,List<Line> lines})? _newerListing(
      int version,String short,String owner,String vid,{Room? delivered}) {
    final update=_versions[short];
    if (update==null || update.version<=version) return null;
    final stopped=(delivered==null || delivered.status==Broadcast.live) && update.ended.isNotEmpty &&
        update.ended==vid && update.owner==owner;
    if (update.conflict || stopped) {
      throw const Failure(Problem.cancelled,'直播场次已变化，请刷新房间');
    }
    _expireCards();
    final cached=_cards[short];
    if (cached==null || cached.version<=version) return null;
    final latest=cached.room;
    if (latest.userId!=owner || latest.liveOccurrence!=vid ||
        delivered!=null && (latest.listingNotice!=delivered.listingNotice ||
            _differentStarts(latest,delivered))) {
      throw const Failure(Problem.cancelled,'直播场次已变化，请刷新房间');
    }
    return (room:latest,lines:cached.lines);
  }

  void _checkAssignment(int version,String short,String owner,String show) {
    final newer=_assignments[short];
    if (newer!=null && newer.version>version &&
        (newer.blocked || newer.owner!=owner || newer.show!=show)) {
      throw const Failure(Problem.cancelled,'直播场次已变化，请刷新房间');
    }
  }

  Future<({Room room,List<Line> lines})> _inspect(Room room,
      {required bool media,bool refresh=false,bool identityOnly=false,_LiveMeRetry? retry,
      void Function()? guard}) async {
    final currentProfile=_catalogueGuard(guard);
    final version=++_order;
    _inspections.add(version);
    void Function()? confirm;
    void observe(String short,String owner,String show) {
      currentProfile();
      void check()=>_checkAssignment(version,short,owner,show);
      check();
      confirm=check;
      if ((_assignments[short]?.version??0)<=version) {
        _assignments[short]=(version:version,owner:owner,show:show,blocked:false);
      }
    }
    try {
      final hit=await _resolveProgramme(room,version,observe,media:media,refresh:refresh,
          identityOnly:identityOnly,retry:retry,guard:currentProfile);
      currentProfile();
      confirm?.call();
      final key=hit.room.id.value;
      if (!identityOnly && hit.room.listingNotice==null &&
          (hit.room.status==Broadcast.live || hit.room.status==Broadcast.offline)) {
        // A later page may have replaced the selected S01 card while its
        // profile was loading. Apply the same time check to every public
        // delivery of that video, without blocking a genuine new video.
        if (media && room.liveOccurrence.isNotEmpty && room.liveOccurrence==hit.room.liveOccurrence &&
            _differentStarts(room,hit.room)) {
          throw const Failure(Problem.cancelled,'直播场次已变化，请刷新房间');
        }
        _newerListing(version,key,hit.room.userId,hit.room.liveOccurrence,delivered:hit.room);
      }
      // A later check can restrict a still-live show without changing
      // either ID. Earlier in-flight media must not survive that decision.
      final current=_assignments[key];
      if (!identityOnly && current!=null && current.version==version &&
          hit.room.listingNotice!=null) {
        _assignments[key]=(version:version,owner:current.owner,show:current.show,blocked:true);
      }
      return hit;
    } finally {
      _endInspection(version);
    }
  }

  // /u identifies a presenter. /v may be a previous broadcast. Resolve
  // both to the canonical short ID, then ask which show is current.
  Future<({Room room,List<Line> lines})> _resolveProgramme(Room room,int version,
      void Function(String,String,String) observe,
      {required bool media,required bool refresh,required bool identityOnly,_LiveMeRetry? retry,
      void Function()? guard}) async {
    var short=room.id.value;
    if (room.id.source!=id || !valid(short)) throw const _LiveMeMissing();
    Room? known;
    Json? supplied;
    _LiveMeDelivery? offered;
    final scope=_profileVersion;
    _LiveMeMapping? verifiedMapping;
    String? viaVideo;
    var expected=room.userId;
    final facts=room.facts;
    if (facts!=null) {
      if (_short.hasMatch(short) && facts.channel.isNotEmpty && facts.channel!=short ||
          facts.anchorId.isNotEmpty && expected.isNotEmpty && facts.anchorId!=expected) {
        throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
      }
      if (expected.isEmpty) expected=facts.anchorId;
    }
    if (short.startsWith('u-')) {
      final uid=short.substring(2);
      if (expected.isNotEmpty && expected!=uid) throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
      known=await _presenter(uid);
      guard?.call();
      short=known.id.value;
      expected=uid;
      if (identityOnly) return (room:known,lines:const <Line>[]);
    } else if (short.startsWith('v-')) {
      viaVideo=short.substring(2);
      final prior=_shareOwner(viaVideo);
      if (prior!=null) {
        if (expected.isNotEmpty && expected!=prior.owner) {
          throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
        }
        expected=prior.owner;
      }
      Room from;
      if (signingSuffix.isNotEmpty) supplied=await _videoIfPresent(viaVideo);
      guard?.call();
      if (supplied!=null) {
        offered=_readVideo(supplied,viaVideo,media:identityOnly);
        from=offered.room;
      } else {
        final cached=_cached(viaVideo);
        final hadLocation=_locations.containsKey(viaVideo);
        // A related-room lookup has seven seconds in the UI. The public
        // page and the optional directory scan share one six-second window.
        final lookup=Stopwatch()..start();
        Duration left()=>const Duration(seconds:6)-lookup.elapsed;
        if (cached==null) known=await _pastPresenter(viaVideo,expected,prior);
        guard?.call();
        if (cached==null && known==null && !hadLocation) {
          final published=await _publishedPresenter(room,viaVideo,expected,prior:prior,guard:guard);
          known=published?.presenter;
          verifiedMapping=published?.mapping;
        }
        guard?.call();
        var found=cached?.room??known??_cached(viaVideo)?.room??
            (await _findFeatured(viaVideo,budget:left(),check:guard))?.room;
        guard?.call();
        // A non-live S01 row may have supplied the exact association in
        // this scan, even though it deliberately contributed no media.
        final remaining=left();
        if (found==null && !hadLocation && _locations.containsKey(viaVideo) &&
            remaining>Duration.zero) {
          known=await _pastPresenter(viaVideo,expected,prior).timeout(remaining,onTimeout:()=>null);
          found=known;
        }
        if (found==null) throw const Failure(Problem.unavailable,'暂未核实此 LiveMe 场次所属的主播',
            unresolvedShare:true);
        from=found;
      }
      if (expected.isNotEmpty && from.userId!=expected) {
        throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
      }
      guard?.call();
      _confirmShareOwner(viaVideo,prior,from);
      short=from.id.value;
      expected=from.userId;
      if (verifiedMapping!=null) {
        observe(short,expected,verifiedMapping.show);
        if (verifiedMapping.show!=viaVideo) _rememberShow(verifiedMapping.show,short,expected);
      }
      if (supplied!=null || verifiedMapping!=null) _rememberShow(viaVideo,short,expected);
      if (identityOnly) {
        // A shared video can be over. Carry only the stable identity to
        // room entry; the old broadcast cannot decide the current state.
        final target=Room(from.id,name:from.name,title:from.name,userId:expected,
            avatar:from.avatar,group:from.group,link:from.id.publicPage,lookupHint:true);
        final latest=_assignments[short];
        var offeredAt=version;
        if (offered==null && from.liveOccurrence==viaVideo) {
          // The share lookup may itself have fetched a fresh S01 after
          // S05 returned missing. Requiring another scan discards this
          // independent confirmation when the next page is empty.
          final current=_cards[short];
          if (current!=null && current.version>version && identical(current.room,from)) {
            offered=(room:current.room,lines:current.lines);
            offeredAt=current.version;
          }
        }
        if (offered!=null && offered.lines.isNotEmpty && from.liveOccurrence==viaVideo &&
            from.listingNotice==null && scope==_profileVersion &&
            (latest==null || latest.version<=version)) {
          _shareMedia[target]=(delivery:offered,version:offeredAt,scope:scope,at:DateTime.now());
        }
        return (room:target,lines:const <Line>[]);
      }
    }

    // A scan resolving an old /v/ link can itself have loaded the old
    // video after this inspection began. The subsequent mapping is newer
    // evidence than that particular card, not than intervening refreshes.
    final originCard=viaVideo!=null && verifiedMapping==null?_cards[short]:null;
    final mapping=verifiedMapping??await _mapping(short,expected);
    final uid=mapping.owner,vid=mapping.show;
    observe(short,uid,vid);
    final handoff=_shareMedia[room];
    if (handoff!=null) _shareMedia[room]=null;
    if (originCard!=null && originCard.version>version && originCard.room.userId==uid &&
        originCard.room.liveOccurrence==viaVideo && viaVideo!=vid &&
        _cards[short]?.version==originCard.version) {
      _advance(short,originCard.version);
    }
    final advertised=_cards[short]?.room;
    final changed=advertised!=null && (advertised.userId!=uid || advertised.liveOccurrence!=vid);
    if (vid.isEmpty) {
      if (refresh) _newerListing(version,short,uid,vid);
      _advance(short,version);
      if (refresh) throw const Failure(Problem.offline,'主播未开播');
    } else if (changed || refresh && (advertised==null ||
        vid==room.liveOccurrence && advertised.listingNotice==null)) {
      // Keep page hints, retire a stale delivery, and leave an independently
      // refreshed newer card alone. The same cutoff applies to in-flight pages.
      _advance(short,version);
    }
    if (refresh) {
      // Failure recovery already has the verified presenter. Re-query the
      // current programme, without making it depend on another bio request.
      // Never carry a previous broadcast's cover, counters or restrictions.
      known=Room(room.id,name:room.name,title:room.name,userId:uid,
          group:room.group,avatar:room.avatar,link:room.id.publicPage,
          cover:vid==room.liveOccurrence?room.cover:null,
          facts:LiveRoomFacts(channel:short,anchorId:uid,notice:_localChat,
              followers:facts?.followers,introduction:facts?.introduction??''));
    }
    final minimum=refresh || changed?version:0;
    // S05 or the share's own S01 already supplied the public routes while
    // resolving /v/. S03 must independently point to the very same show.
    // A later directory response, stop, or recovery requires a fresh read.
    if (media && !refresh && !changed && handoff!=null && handoff.scope==scope &&
        handoff.delivery.room.id==room.id && handoff.delivery.room.userId==uid &&
        handoff.delivery.room.liveOccurrence==vid && advertised?.listingNotice==null &&
        (advertised==null || !_differentStarts(advertised,handoff.delivery.room))) {
      bool current() {
        final elapsed=DateTime.now().difference(handoff.at);
        return !elapsed.isNegative && elapsed<const Duration(seconds:6) &&
            scope==_profileVersion && (_versions[short]?.version??0)<=handoff.version &&
            !_pendingVideos.containsKey((vid,scope));
      }
      if (current()) {
        known??=await _optionalProfile(uid,allowMissing:true);
        guard?.call();
        _checkAssignment(version,short,uid,vid);
        if (current()) {
          _confirmShareOwner(vid,null,handoff.delivery.room);
          final result=handoff.delivery;
          return known==null?result:(room:_withPresenter(result.room,known),lines:result.lines);
        }
      }
    }
    // The same live show can be confirmed by the catalogue or an exact
    // search result. A listing without playable lines must not suppress
    // the public page check. Never guess a missing quality from that page.
    Future<_LiveMeDelivery> deliver(_LiveMeDelivery hit,Room? profile) async {
      final status=hit.room;
      if (!media || signingSuffix.isNotEmpty || status.status!=Broadcast.live ||
          status.id.value!=short || status.userId!=uid || status.liveOccurrence!=vid ||
          status.listingNotice!=null ||
          room.liveOccurrence==vid && room.listingNotice!=null ||
          advertised?.liveOccurrence==vid && advertised?.listingNotice!=null) return hit;
      bool usable(List<Line> lines)=>lines.isNotEmpty &&
          (retry==null || retry.available(vid,lines));
      if (usable(hit.lines)) return hit;
      if (retry!=null && (retry.audio || retry.tier!='source' ||
          hit.lines.isNotEmpty && !hit.lines.any(retry.matches))) return hit;
      void check() {
        guard?.call();
        if (scope!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
        _checkAssignment(version,short,uid,vid);
      }
      check();
      // A recovery can carry the previous room's name. Only a current
      // profile may independently confirm a web declaration.
      if (refresh) profile=await _optionalProfile(uid,allowMissing:true);
      check();
      if (profile==null) return hit;
      final confirmed=_withPresenter(status,profile);
      _LiveMeDelivery? arrived() {
        final latest=_newerListing(version,short,uid,vid,delivered:confirmed);
        return latest!=null && usable(latest.lines)
            ?(room:_withPresenter(latest.room,confirmed),lines:latest.lines):null;
      }
      final existing=arrived();
      if (existing!=null) return existing;
      final lines=await this._pageMedia(status,version,guard:guard);
      check();
      // Prefer one complete, newer catalogue response. A blank update
      // cannot displace a usable public delivery for the same broadcast.
      return arrived()??(usable(lines)?(room:confirmed,lines:lines):hit);
    }

    if (vid.isNotEmpty && signingSuffix.isEmpty) {
      var listed=_cached(vid,short:short,owner:uid,notBefore:minimum);
      // Only explicit playback may look beyond the current page. Resolve
      // the exact programme before waiting for optional profile metadata.
      if (media && (listed==null || listed.room.listingNotice==null &&
          (listed.lines.isEmpty || retry!=null && !retry.available(vid,listed.lines)))) {
        // A directory outage does not invalidate the independent presenter
        // lookup. Continue only on transport failure, never on access denial
        // or ambiguous identity. Keep a restriction that arrived meanwhile.
        try {
          listed=await _findFeatured(vid,short:short,owner:uid,media:true,notBefore:minimum,
              inspection:version,retry:retry,check:guard);
        } on Failure catch (error) {
          if (_terminalLookup(error) || error.kind!=Problem.transport) rethrow;
          listed=null;
        }
        guard?.call();
        listed??=_cached(vid,short:short,owner:uid,notBefore:minimum);
      }
      if (listed!=null) {
        if (listed.room.listingNotice!=null) return listed;
        final fallback=!media && room.id==listed.room.id && room.userId==uid &&
            room.facts!=null?room:null;
        guard?.call();
        final detail=await _featuredDetail(vid,short,uid,known,
            fallback:fallback,notBefore:minimum,playing:media);
        guard?.call();
        if (detail!=null) {
          if (!media) return (room:detail.delivery.room,lines:const <Line>[]);
          return deliver(detail.delivery,detail.profile);
        }
      }
    }
    if (vid.isNotEmpty && signingSuffix.isNotEmpty) {
      final answers=await Future.wait<Object?>([
        if (known==null) _optionalProfile(uid,allowMissing:media) else Future.value(known),
        // A miss while identifying the share is already the answer for
        // that video. Only a restart warrants a second query.
        if (vid==viaVideo) Future.value(supplied) else
          _videoIfPresent(vid,notBefore:max(minimum,_versions[short]?.version??0)),
      ],eagerError:true);
      guard?.call();
      _checkAssignment(version,short,uid,vid);
      final profile=answers.first as Room?;
      if (profile!=null && (profile.id.value!=short || profile.userId!=uid)) {
        throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
      }
      final video=answers.last as Json?;
      if (video==null) {
        // S05 can have no record for a video still named by S03. Only
        // accept an independent S01 live response from this lookup or
        // later. Neither stale media nor an S02 search hint can settle it.
        var exact=_cached(vid,short:short,owner:uid,notBefore:version);
        if (media && (exact==null || exact.room.listingNotice==null &&
            (exact.lines.isEmpty || retry!=null && !retry.available(vid,exact.lines)))) {
          exact=await _findFeatured(vid,short:short,owner:uid,media:true,
              notBefore:version,inspection:version,retry:retry,
              budget:const Duration(seconds:2),check:guard) ??
              _cached(vid,short:short,owner:uid,notBefore:version);
        }
        guard?.call();
        _checkAssignment(version,short,uid,vid);
        _newerListing(version,short,uid,vid);
        if (exact!=null) {
          final current=exact.room;
          _confirmShareOwner(vid,null,current);
          if (room.liveOccurrence==vid && _differentStarts(room,current)) {
            throw const Failure(Problem.cancelled,'直播场次已变化，请刷新房间');
          }
          return (room:profile==null?current:_withPresenter(current,profile),
              lines:media && current.listingNotice==null?exact.lines:const <Line>[]);
        }
        // No confirmation is not an offline event. It still supersedes
        // older outstanding deliveries for the same short number.
        if (_assignments[short]?.version==version) {
          _assignments[short]=(version:version,owner:uid,show:vid,blocked:true);
        }
        _advance(short,version);
        throw Failure(Problem.unavailable,'无效的 LiveMe 场次',roomDetails:profile);
      }
      final hit=_readVideo(video,vid,profile:profile,media:media);
      // A missing or slow biography does not waive the S03/S05 binding.
      if (hit.room.id.value!=short || hit.room.userId!=uid) {
        throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
      }
      if (hit.room.status==Broadcast.offline) observe(short,uid,'');
      if (hit.room.status!=Broadcast.live || hit.room.listingNotice!=null) _advance(short,version);
      _rememberShow(vid,short,uid);
      // An otherwise playable S05 answer may repeat every failed route of
      // the selected tier. Never infer a missing tier from another response.
      final exhausted=retry!=null && vid==retry.show && hit.lines.any(retry.matches) &&
          !retry.available(vid,hit.lines);
      if (media && (hit.lines.isEmpty || exhausted) &&
          hit.room.status==Broadcast.live && hit.room.listingNotice==null) {
        final listed=await _matchingMedia(hit.room,minimum,version,retry:retry,guard:guard);
        final lines=exhausted?listed.where((line)=>hit.lines.any(line.sameTier)).toList():listed;
        if (lines.isNotEmpty) return (room:hit.room,lines:lines);
      }
      return hit;
    }
    guard?.call();
    final presenter=known??await _presenter(uid);
    guard?.call();
    if (presenter.id.value!=short || presenter.userId!=uid) {
      throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
    }
    if (vid.isEmpty) {
      final offline=Room(presenter.id,name:presenter.name,title:presenter.title,userId:uid,
          link:presenter.link,avatar:presenter.avatar,cover:presenter.cover,group:presenter.group,
          facts:presenter.facts,status:Broadcast.offline);
      return (room:offline,lines:const <Line>[]);
    }
    // During either await the exact S01 card may have appeared, including
    // usable lines. Do not let a delayed S02 hint retire this fresh card.
    ({Room room,List<Line> lines})? currentListing() {
      _checkAssignment(version,short,uid,vid);
      final recent=_newerListing(version,short,uid,vid);
      if (recent==null) return null;
      return (room:_withPresenter(recent.room,presenter),
          lines:media && recent.room.listingNotice==null?recent.lines:const <Line>[]);
    }
    final afterProfile=currentListing();
    if (afterProfile!=null) return deliver(afterProfile,presenter);
    // The mapping names a video and the profile confirms both presenter
    // identifiers. This is a future lookup hint, never a live-state cache.
    _rememberShow(vid,short,uid);
    // A stale video mapping can remain after a stop. Only a matching
    // presenter and short ID with an explicit offline state settle it.
    final checkedAt=++_order;
    final Room status;
    try {
      status=await _listedStatus(presenter,vid,guard:guard);
    } catch (error) {
      guard?.call();
      if (error is! TimeoutException &&
          !(error is Failure && error.kind==Problem.transport && !_terminalLookup(error))) rethrow;
      // An optional keyword lookup can time out after the directory has
      // independently delivered the exact current programme.
      final delivered=currentListing();
      if (delivered!=null) return deliver(delivered,presenter);
      rethrow;
    }
    guard?.call();
    final afterSearch=currentListing();
    if (afterSearch!=null) return deliver(afterSearch,presenter);
    if (status.status==Broadcast.offline) {
      observe(short,uid,'');
      // The media scan may itself have just seen a card without lines.
      // Retire that evidence as well as reads started before the status
      // check, without superseding a page requested afterwards.
      _advance(short,checkedAt);
    } else if (media && status.status==Broadcast.unknown) {
      throw Failure(Problem.unavailable,'平台未确认当前直播状态',roomDetails:status);
    } else if (media) {
      return deliver((room:status,lines:const <Line>[]),presenter);
    }
    return (room:status,lines:const <Line>[]);
  }

  @override
  Future<Room> resolveSharedRoom(Room candidate,{bool Function()? current}) async {
    if (candidate.id.source!=id || !valid(candidate.id.value)) {
      throw const Failure(Problem.malformed,'LiveMe 用户信息不匹配');
    }
    if (_short.hasMatch(candidate.id.value)) return candidate;
    try {
      return (await _inspect(candidate,media:false,identityOnly:true,guard:current==null?null:(){
        if (!current()) throw const Failure(Problem.cancelled,'已取消');
      })).room;
    } on _LiveMeMissing {
      throw const Failure(Problem.unavailable,'未找到 LiveMe 主播');
    }
  }

  @override
  Future<Room> status(Room room) async {
    try {
      return (await _inspect(room,media:false)).room;
    } on _LiveMeMissing {
      throw const Failure(Problem.unavailable,'未找到 LiveMe 主播');
    }
  }

  @override
  Future<StreamInfo> refreshPresenter(Room previous)=>_refreshPresenter(previous);

  @override
  Future<StreamInfo> refreshPresenterLine(Room previous,Line selected,Set<Object> failed)=>
      _refreshPresenter(previous,retry:_LiveMeRetry(previous,selected,failed));

  Future<StreamInfo> _refreshPresenter(Room previous,{_LiveMeRetry? retry}) async {
    if (previous.id.source!=id || !_short.hasMatch(previous.id.value) ||
        !_long.hasMatch(previous.userId) || !_long.hasMatch(previous.liveOccurrence) ||
        previous.lookupHint || previous.finitePlayback || previous.listingNotice!=null) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    return _playback(previous,refresh:true,retry:retry);
  }

  @override
  Future<StreamInfo> detail(Room room)=>_playback(room,refresh:false);

  Future<StreamInfo> _playback(Room room,{required bool refresh,_LiveMeRetry? retry}) async {
    try {
      final hit=await _inspect(room,media:true,refresh:refresh,retry:retry);
      final current=hit.room;
      if (current.status==Broadcast.offline) throw Failure(Problem.offline,'主播未开播',roomDetails:current);
      if (current.status!=Broadcast.live) {
        throw Failure(Problem.unavailable,'平台未确认当前直播状态',roomDetails:current);
      }
      if (current.listingNotice!=null) {
        throw Failure(Problem.unsupported,'此场次未开放访客播放',roomDetails:current);
      }
      if (hit.lines.isEmpty) throw Failure(Problem.unavailable,'暂无可播放线路',roomDetails:current);
      return StreamInfo(current,hit.lines);
    } on _LiveMeMissing {
      throw const Failure(Problem.unavailable,'未找到 LiveMe 主播');
    }
  }
}
