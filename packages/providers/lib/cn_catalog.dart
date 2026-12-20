part of 'astra_providers.dart';

String _firstLabel(Iterable<Object?> options) =>
    options.map(_str).where((s) => s.isNotEmpty).firstOrNull ?? '';

bool _atHost(String host, String base) => host == base || host.endsWith('.' + base);

/// JD identifies a broadcast, not a shop. Keep a distinct list snapshot
/// and cursor for each refresh so delayed pages cannot advance a newer feed.
class JdLive extends _DirectorySite with _SingleFeed,_PagedDirectory implements SharedRoomSource,PagedRoomSearch,RecoverySource,LiveCheckSource {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  JdLive(Transport web) : super(web, 'jdlive', '京东直播', 'lives.jd.com');
  int _stamp=0;
  // The player endpoint normally has only the broadcast ID and media.
  // Reuse the corresponding public card for the shop and presentation,
  // never for playability, current state, restrictions or stream URLs.
  int _observation=0;
  final _broadcastCards=<String,({Room card,int order,DateTime? recordingStart})>{};
  final _checkingMedia=<(int,String),({int readers,int order,int boundary,Room? latest,String? stream})>{};
  // Only active subscriptions register here. A direct programme answer can
  // end the old chat even when neither guest surface is currently emitting.
  final _chatObservers=<String,Set<void Function(int,Room)>>{};
  final _keywordPages=<String,RoomQuery>{};
  int? _catalogueProfile;

  int _selectCatalogue() {
    final scope=_profileVersion;
    if (_catalogueProfile!=scope) {
      _catalogueProfile=scope;
      _broadcastCards.clear();
      _keywordPages.clear();
      // In-flight _inspect calls release their own reader counts in
      // finally. They must never release or seed the next profile's slot.
    }
    return scope;
  }
  static final _shop=RegExp(r'^[1-9]\d{0,18}$');

  // Dart VM decodes an 18-digit integer losslessly. A floating-point
  // value, even when integral, is never an acceptable broadcast ID.
  static String _identifier(Object? raw)=>_occurrenceNumber(raw);

  // Page offsets and status codes are integers, not abbreviated audience
  // labels. In particular a missing code must not turn into a preview.
  static int? _whole(Object? raw) {
    if (raw is int) return raw;
    if (raw is String) return int.tryParse(raw.trim());
    if (raw is double && raw.isFinite && raw.abs()<=9007199254740991 &&
        raw.truncateToDouble()==raw) return raw.toInt();
    return null;
  }

  static String _caption(Object? raw)=>raw is String && raw.length<=65536
      ?raw.trim().replaceAll(RegExp(r'\s+'),' '):'';

  static Uri? _picture(Object? raw) {
    final text=_caption(raw);
    if (text.isEmpty || text.length>8192 || RegExp(r'[\s\\\x00-\x1f]').hasMatch(text)) return null;
    final uri=Uri.tryParse(text.startsWith('//')?'https:'+text:text);
    return uri!=null && uri.scheme=='https' && _atHost(uri.host,'360buyimg.com') &&
        uri.port==443 && uri.userInfo.isEmpty && !uri.hasFragment?uri:null;
  }

  LiveRoomFacts _facts(String key,Object? status,Object? total,String author) {
    final code=_whole(status);
    return LiveRoomFacts(channel:key,anchorId:author,totalViewers:Room.count(_whole(total)),
        upcoming:code==0,paused:code==10 || code==11);
  }

  Room? _catalogueCard(String key,Json card) {
    for (final field in const ['userName','title','userPic','indexImage']) {
      final value=card[field];
      if (value!=null && (value is! String || value.length>65536)) return null;
    }
    final state=_state(card['status']);
    final author=_identifier(card['authorId']);
    if (card['authorId']!=null && !_shop.hasMatch(author)) return null;
    final saved=_broadcastCards[key];
    final known=saved?.card;
    if (known!=null && known.userId.isNotEmpty && author.isNotEmpty && known.userId!=author) return null;
    final owner=_shop.hasMatch(author)?author:known?.userId??'';
    final identity=RoomId(id,key);
    final name=_firstLabel([_caption(card['userName']),known?.name,key]);
    return Room(identity,link:identity.publicPage,areaId:_section.code,group:_section.label,
        name:name,title:_firstLabel([_caption(card['title']),known?.title,name]),
        avatar:_picture(card['userPic'])??known?.avatar,cover:_picture(card['indexImage'])??known?.cover,
        started:state==Broadcast.replay?saved?.recordingStart??known?.started:null,
        facts:_facts(key,card['status'],card['pv'],owner),
        broadcastId:state==Broadcast.live?key:'',status:state,userId:owner);
  }

  // A replay teaser can be the only listing that supplies the shop. Fill
  // just the missing presenter, keeping the primary card's programme state.
  Room _withShop(Room card,Room hint) {
    if (card.id!=hint.id || card.userId.isNotEmpty || hint.userId.isEmpty) return card;
    final key=card.id.value;
    final name=card.name==key?hint.name:card.name;
    return Room(card.id,link:card.link,name:name,userId:hint.userId,
        title:card.title==key?name:card.title,avatar:card.avatar??hint.avatar,cover:card.cover,
        areaId:card.areaId,group:card.group,status:card.status,fromArchive:card.fromArchive,
        broadcastId:card.broadcastId,listingNotice:card.listingNotice,started:card.started,
        facts:LiveRoomFacts(channel:key,anchorId:hint.userId,totalViewers:card.facts?.totalViewers,
            upcoming:card.facts?.upcoming==true,paused:card.facts?.paused==true));
  }

  void _rememberBroadcast(Room card,int order) {
    final key=card.id.value;
    final saved=_broadcastCards[key];
    if (saved!=null && saved.card.userId.isNotEmpty && card.userId!=saved.card.userId) return;
    // S04's live card and S05's recording share an ID. An older listing
    // must not roll back a newer observation. A missing shop or the
    // archive's beginTime can still be filled by a delayed listing.
    final start=card.fromArchive && card.jdRecording?card.started:null;
    if (saved!=null && saved.order>order) {
      final enriched=_withShop(saved.card,card);
      if (!identical(enriched,saved.card) || saved.recordingStart==null && start!=null) {
        _broadcastCards[key]=(card:enriched,order:saved.order,recordingStart:saved.recordingStart??start);
      }
      return;
    }
    _broadcastCards.remove(key);
    if (_broadcastCards.length>=2000) _broadcastCards.remove(_broadcastCards.keys.first);
    _broadcastCards[key]=(card:card,order:order,recordingStart:start??saved?.recordingStart);
  }

  Room? _archiveAddress(String text) {
    final match=RegExp(r'^uid(?:\s+|\s*[:：=]\s*)([1-9]\d{0,18})$',
        caseSensitive:false).firstMatch(text.trim());
    if (match==null) return null;
    final uid=match[1]!;
    // An explicit shop reference never doubles as a playable broadcast.
    return Room(RoomId(id,'author-'+uid),userId:uid,name:'UID '+uid,title:title,lookupHint:true);
  }

  Future<ReplayShelf> _replayOwner(Room room,bool Function()? current) async {
    final scope=_selectCatalogue();
    void checkVisit() {
      if (scope!=_profileVersion || current?.call()==false) {
        throw const Failure(Problem.cancelled,'回放目录已关闭');
      }
    }
    checkVisit();
    ReplayShelf shelf(Room host,String uid)=>ReplayShelf(host,uid,revision:scope);
    if (room.id.source!=id) throw const Failure(Problem.malformed,'未取得主播的回放标识');
    final key=room.id.value;
    if (room.lookupHint && key=='author-'+room.userId && _shop.hasMatch(room.userId)) {
      return shelf(room,room.userId);
    }
    if (!valid(key)) throw const Failure(Problem.malformed,'房间标识无效');
    _checkProgramme(room);
    ReplayShelf? resolveCard() {
      final card=_broadcastCards[key]?.card;
      final owner=card?.userId??'';
      final expected=room.userId.isNotEmpty?room.userId:room.facts?.anchorId??'';
      if (owner.isNotEmpty && expected.isNotEmpty && owner!=expected) {
        throw const Failure(Problem.malformed,'返回的京东场次不一致');
      }
      if (_shop.hasMatch(owner)) return shelf(card!,owner);
      if (_shop.hasMatch(expected)) {
        final host=room.userId==expected?room:_withShop(room,
            Room(room.id,name:room.name,title:room.title,userId:expected));
        return shelf(host,expected);
      }
      return null;
    }
    final known=resolveCard();
    if (known!=null) return known;
    // A pasted broadcast link may not include the shop. Walk only the
    // finite public directory on an explicit archive request. Never guess
    // an author by shop name, by list position, or by the broadcast ID.
    final deadline=RequestDeadline(const Duration(seconds:8));
    // A deep link or an old history entry may no longer occur in the
    // directory. Ask for its exact programme first. Missing or slow data
    // leaves the bulk of the original deadline for the listing fallback.
    if (room.status==Broadcast.unknown || room.lookupHint) {
      try {
        final exact=await _inspect<Room?>(room,(show,_)=>show,
            missing:()=>null,deadline:RequestDeadline(const Duration(seconds:2)),current:current);
        checkVisit();
        if (exact!=null && _shop.hasMatch(exact.userId)) return shelf(exact,exact.userId);
      } on Failure catch (failure) {
        checkVisit();
        if (failure.kind!=Problem.transport && failure.kind!=Problem.unavailable) rethrow;
      }
      final concurrent=resolveCard();
      if (concurrent!=null) return concurrent;
    }
    final query=_reader('',current:current,deadline:deadline);
    // S05 reached an empty eighth page. That sample is not a fixed limit.
    for (int page=1;page<=10000;page++) {
      checkVisit();
      if (deadline.expired) throw const Failure(Problem.transport,'京东直播暂未返回场次');
      final result=await query(page);
      checkVisit();
      final resolved=resolveCard();
      if (resolved!=null) return resolved;
      if (!result.more) break;
    }
    throw const Failure(Problem.unavailable,'未取得主播的回放标识');
  }

  Future<ReplayBatch> _recordings(ReplayShelf shelf,int page,{bool Function()? current}) async {
    if (page!=1) return (items:<Room>[],more:false);
    _selectCatalogue();
    final owner=shelf.uid,creator=shelf.creator;
    final explicit=creator.lookupHint && creator.id.value=='author-'+owner;
    if (creator.id.source!=id || !_shop.hasMatch(owner) || creator.userId!=owner ||
        !explicit && !valid(creator.id.value)) {
      throw const Failure(Problem.malformed,'未取得主播的回放标识');
    }
    _checkProgramme(creator);
    void verifyOwner() {
      if (shelf.revision!=_profileVersion || current?.call()==false) {
        throw const Failure(Problem.cancelled,'回放目录已关闭');
      }
      if (explicit) return;
      final observed=_broadcastCards[creator.id.value]?.card.userId??'';
      if (observed.isNotEmpty && observed!=owner) {
        throw const Failure(Problem.malformed,'返回的京东场次不一致');
      }
    }
    // S05 returns a list scoped by authorId, with no author in each row.
    // Check the originating card again before attaching those recordings.
    verifyOwner();
    // Both S05 samples return one recent list, with no page or total.
    final order=++_observation;
    final rows=await _response('livePlayBackToM',{'authorId':owner});
    verifyOwner();
    if (rows is! List || rows.length>1000) throw const Failure(Problem.malformed,'京东直播列表格式异常');
    final items=<RoomId,Room>{};
    var malformed=0;
    for (final row in rows) {
      final data=_map(row);
      final key=_identifier(data['liveId']);
      final saved=_broadcastCards[key];
      final known=saved?.card;
      if (!valid(key) || data['authorId']!=null && _identifier(data['authorId'])!=owner ||
          known!=null && known.userId.isNotEmpty && known.userId!=owner) {
        malformed++;
        continue;
      }
      final identity=RoomId(id,key);
      final started=_whole(data['beginTime']);
      items.putIfAbsent(identity,()=>Room(identity,link:identity.publicPage,
        name:_firstLabel([if (known?.name!=key && known?.name!='UID '+owner) known?.name,creator.name,key]),userId:owner,
        title:_firstLabel([_caption(data['title']),known?.title,'直播回放']),avatar:known?.avatar??creator.avatar,
        cover:_picture(data['indexImage'])??known?.cover,fromArchive:true,status:Broadcast.replay,
        facts:LiveRoomFacts(channel:key,anchorId:owner,totalViewers:known?.facts?.totalViewers),
        started:started!=null && started>=1000000000000 && started<10000000000000
            ?_time(started):saved?.recordingStart??known?.started));
    }
    if (items.isEmpty && malformed>0) throw const Failure(Problem.malformed,'京东直播列表格式异常');
    // The playback list carries the programme start but no shop name. Its
    // liveId may later be re-opened from a link without the shelf context.
    for (final item in items.values) {
      _rememberBroadcast(item,order);
    }
    return (items:items.values.toList(),more:false);
  }

  @override bool valid(String value)=>RegExp(r'^[1-9]\d{4,17}$').hasMatch(value);
  @override
  String? pathId(Uri uri) {
    if (uri.host!=home || uri.userInfo.isNotEmpty || uri.hasPort) return null;
    return RegExp(r'^/?([1-9]\d{4,17})(?:/(?:live|notice|closed|replay))?(?:\?.*)?$')
        .firstMatch(uri.fragment)?[1];
  }
  @override Future<Room> resolveSharedRoom(Room candidate)=>status(candidate);

  @override Map<String,String> get headers=>{...super.headers,'Origin':'https://'+home};
  Map<String,String> _mediaHeaders(RoomId room)=>{...headers,'Referer':room.publicPage!.toString()};

  Broadcast _state(Object? value) => switch (_whole(value)) {
    1 => Broadcast.live,
    3 => Broadcast.replay,
    0 || 2 => Broadcast.offline,
    _ => Broadcast.unknown,
  };

  Future<Json> _api(String action,Json body,{RequestDeadline? deadline}) async {
    final result=await _response(action,body,deadline:deadline);
    if (result is! Json) throw const Failure(Problem.malformed,'未识别平台响应');
    return result;
  }

  Future<String> _readJd(Transport client,Uri uri,Map<String,String> fields,
      int limit,RequestDeadline deadline) async {
    const timedOut=Failure(Problem.transport,'京东直播暂未返回场次');
    if (deadline.expired) throw timedOut;
    try {
      final request=client is DeadlineTransport
          ?client.read(uri,headers:fields,maxBytes:limit,deadline:deadline)
          :client.read(uri,headers:fields,maxBytes:limit);
      final text=await request.timeout(deadline.remaining);
      if (deadline.expired) throw timedOut;
      return text;
    } on TimeoutException {
      throw timedOut;
    } on Failure catch (failure) {
      if (failure.kind!=Problem.transport) rethrow;
      final kind=switch(failure.httpStatus) {
        400 || 422=>Problem.malformed,
        401 || 403 || 429=>Problem.throttled,
        404=>Problem.unavailable,
        _=>null,
      };
      if (kind==null) rethrow;
      throw Failure(kind,failure.description,httpStatus:failure.httpStatus);
    }
  }

  // Only an explicit missing broadcast may become an empty direct search.
  // Empty bodies, changed API codes and broken JSON must remain retryable.
  Future<Object?> _response(String action,Json body,{bool lookup=false,RequestDeadline? deadline}) async {
    final now=DateTime.now().millisecondsSinceEpoch.toString();
    final uri=Uri.https('api.m.jd.com','/api',{
      'appid':'h5-live','functionId':action,
      if (body.containsKey('page')) 'v':now else 't':now,
      'body':jsonEncode(body),
    });
    const limit=4*1024*1024;
    final text=await _readJd(http,uri,headers,limit,deadline??RequestDeadline(const Duration(seconds:20)));
    if (text.length>limit || text.length*3>limit && utf8.encode(text).length>limit) {
      throw const Failure(Problem.malformed,'未识别平台响应');
    }
    final Object? response;
    try {
      response=jsonDecode(text);
    } on FormatException {
      throw const Failure(Problem.malformed,'未识别平台响应');
    }
    if (response is! Json || _whole(response['code'])!=0) {
      throw const Failure(Problem.malformed,'未识别平台响应');
    }
    final sub=_whole(response['subCode']);
    if (sub==null) throw const Failure(Problem.malformed,'未识别平台响应');
    if (sub!=0) {
      if (lookup) return null;
      throw const Failure(Problem.unavailable,'京东直播暂未返回场次');
    }
    return response['data']??(throw const Failure(Problem.malformed,'未识别平台响应'));
  }

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);

  @override
  Future<List<Room>> area(String area,int page) {
    if (area!=_section.code || page<1) throw const Failure(Problem.unavailable,'分区已变更，请刷新');
    return _directoryRooms(area,page);
  }

  @override
  RoomQuery openDirectory({String? area}) {
    if (area!=null && area!=_section.code) throw const Failure(Problem.unavailable,'分区已变更，请刷新');
    return _reader('');
  }

  // The numbered Source API can interleave searches. The interactive
  // reader returned by openRoomSearch owns its cursor separately.
  // This is a local substring filter. A colon in a title (e.g. "JD:…")
  // does not make it a link; a foreign room or share must not open a feed.
  bool _keyword(String term)=>_searchWords(term,limit:200) && !_shareAddress.hasMatch(term);

  @override
  Future<List<Room>> search(String text,int page) async {
    if (page<1 || page>10000) return const [];
    final term=text.trim();
    if (valid(term) || recognize(term)!=null) {
      return page==1?(await openRoomSearch(term)(1)).rooms:const [];
    }
    if (!_keyword(term)) return const [];
    final profile=_selectCatalogue();
    final lower=term.toLowerCase();
    if (page==1) {
      _keywordPages.remove(lower);
      if (_keywordPages.length>=32) _keywordPages.remove(_keywordPages.keys.first);
      _keywordPages[lower]=_reader(lower);
    }
    final read=_keywordPages[lower];
    if (read==null) return const [];
    final result=await read(page);
    if (profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    return identical(read,_keywordPages[lower])?result.rooms:const [];
  }

  @override
  RoomQuery openRoomSearch(String keyword) {
    final term=keyword.trim();
    final direct=recognize(term)??(valid(term)?stub(term):null);
    if (direct!=null) {
      final lookup=_searchWindow(()=>_inspect<List<Room>>(direct,(show,_)=>[show],missing:()=>const [],
          deadline:RequestDeadline(const Duration(seconds:10))));
      return (page)=>page==1?lookup(page):Future.value(_noHits);
    }
    if (!_keyword(term)) return (_) async=>_noHits;
    return _reader(term.toLowerCase());
  }

  // A count belongs to the exact catalogue request that issued it. Keep
  // the start timestamp stable even across retrying a failed page.
  RoomQuery _reader(String lower,{bool Function()? current,RequestDeadline? deadline}) {
    final shown=<RoomId>{};
    final matched=<RoomId>{};
    final teasers=<RoomId>{};
    final order=++_observation;
    final profile=_selectCatalogue();
    final stamp=_stamp=max(_stamp+1,DateTime.now().millisecondsSinceEpoch);
    return _roomCursor<int>(this,(page,previous) async {
      final seen=previous??0;
      final reply=await _api('liveListWithTabToM',{
        'tabId':1,'currentCount':seen.toString(),'page':page,'timestamp':stamp,
      },deadline:deadline);
      // A late response after closing the shelf must not replace cards.
      if (profile!=_profileVersion || current?.call()==false) {
        throw const Failure(Problem.cancelled,'回放目录已关闭');
      }
      final after=_whole(reply['currentCount']);
      final list=reply['list'];
      if (after==null || after<0 || list is! List || list.length>1000) {
        throw const Failure(Problem.malformed,'京东直播列表格式异常');
      }
      final unique=<RoomId,Room>{};
      final archiveHints=<RoomId,Room>{};
      var malformed=0;
      for (final entry in list) {
        if (entry is! Json) { malformed++; continue; }
        final kind=_whole(entry['templateType']);
        if (kind!=1 && kind!=3) continue;
        final card=entry['data'];
        if (card is! Json) {
          if (kind==1) malformed++;
          continue;
        }
        // Missing, short or mismatched programme IDs are skipped by the
        // directory. A tail made of these rows is not a broken response.
        final key=_identifier(card['id']);
        if (!valid(key) || key!=_identifier(card['liveId']??key)) continue;
        final room=_catalogueCard(key,card);
        if (room==null) {
          if (kind==1) malformed++;
          continue;
        }
        // Template 3 is an archive card. It can identify the shop for an
        // explicit replay lookup but does not belong in the live feed.
        if (kind==3) {
          if (room.status==Broadcast.replay) {
            archiveHints.update(room.id,(first)=>_withShop(first,room),ifAbsent:()=>room);
          }
        } else {
          unique.update(room.id,(first)=>_withShop(first,room),ifAbsent:()=>room);
        }
      }
      if (malformed>0 && unique.isEmpty && archiveHints.isEmpty) {
        throw const Failure(Problem.malformed,'京东直播列表格式异常');
      }
      // Commit the same first usable row that was selected for display.
      // A duplicate or a type-3 teaser must not replace it behind the scenes.
      for (final hint in archiveHints.values) {
        final primary=unique[hint.id];
        if (primary!=null) {
          unique[hint.id]=_withShop(primary,hint);
          continue;
        }
        final previous=_broadcastCards[hint.id.value]?.card;
        if (previous==null) {
          _rememberBroadcast(hint,order);
        } else if (previous.userId.isEmpty && hint.userId.isNotEmpty) {
          _rememberBroadcast(_withShop(previous,hint),order);
        }
      }
      final results=<Room>[];
      final before=shown.length;
      for (final room in unique.values) {
        _rememberBroadcast(room,order);
        final fresh=shown.add(room.id);
        if (lower.isEmpty) {
          if (fresh) results.add(room);
        } else if (_containsQuery(room,lower,owner:true) && matched.add(room.id)) {
          // A previous page can lack the shop name or title. A later card
          // may be this search's first match without advancing the feed.
          results.add(room);
        }
      }
      // A page of replay teasers can sit between two pages of live cards.
      // It advances only once and never suppresses a subsequent live card.
      final priorTeasers=teasers.length;
      teasers.addAll(archiveHints.keys);
      final advanced=shown.length>before || teasers.length>priorTeasers;
      return (rooms:results,next:advanced && after>seen?after:null);
    },limit:10000);
  }

  // A shop can have multiple programmes. Never use its latest room to
  // resolve a stale live card, a saved preview or an archived selection.
  void _checkProgramme(Room room) {
    final key=room.id.value;
    final facts=room.facts;
    if (room.broadcastId.isNotEmpty && room.broadcastId!=key ||
        room.userId.isNotEmpty && !_shop.hasMatch(room.userId) ||
        facts!=null && (facts.channel.isNotEmpty && facts.channel!=key ||
            facts.anchorId.isNotEmpty && room.userId.isNotEmpty && facts.anchorId!=room.userId)) {
      throw const Failure(Problem.malformed,'返回的京东场次不一致');
    }
  }

  static bool _sameAnswer(Room a,Room b)=>
      a.status==b.status && a.listingNotice==b.listingNotice &&
      a.facts?.upcoming==b.facts?.upcoming && a.facts?.paused==b.facts?.paused &&
      (a.userId.isEmpty || b.userId.isEmpty || a.userId==b.userId);

  // S04 and S05 show the same liveId moving from live to recorded. Hold the
  // newest player answer until every overlapping direct search, live check,
  // chat check and playlist read has returned. A directory is not a probe.
  Future<T> _inspect<T>(Room room,FutureOr<T> Function(Room,Json) use,
      {RequestDeadline? deadline,T Function()? missing,bool Function()? current}) async {
    if (room.id.source!=id || !valid(room.id.value)) throw const Failure(Problem.malformed,'房间标识无效');
    _checkProgramme(room);
    final key=room.id.value;
    final order=++_observation;
    final scope=_selectCatalogue();
    final slot=(scope,key);
    void ensureActive() {
      if (scope!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
      if (current!=null && !current()) throw const Failure(Problem.cancelled,'回放目录已关闭');
    }
    ensureActive();
    final active=_checkingMedia[slot];
    _checkingMedia[slot]=(readers:(active?.readers??0)+1,order:active?.order??0,
        boundary:active?.boundary??0,latest:active?.latest,stream:active?.stream);
    try {
      Object? raw;
      try {
        raw=await _response('getImmediatePlayToM',{'liveId':key},
            lookup:missing!=null,deadline:deadline);
      } on Failure catch (failure) {
        ensureActive();
        if (missing==null || failure.httpStatus!=404 || failure.kind==Problem.cancelled) rethrow;
      } on Exception {
        ensureActive();
        rethrow;
      }
      ensureActive();
      if (raw==null && missing!=null) {
        final newer=_checkingMedia[slot]!;
        if (newer.order>order) {
          throw Failure(Problem.unavailable,'直播场次已变化，请刷新房间',roomDetails:newer.latest);
        }
        return missing();
      }
      if (raw is! Json) throw const Failure(Problem.malformed,'未识别平台响应');
      final show=_fromAnswer(room,raw);
      // A programme may switch upstream while still reported live. Compare
      // the same stream key used to pair HLS and FLV, never a rotating CDN,
      // query string or a full media URL. Discard it with the final reader.
      final live=show.status==Broadcast.live && show.listingNotice==null?_liveAddresses(raw):null;
      final route=live?.hls??live?.flv;
      final stream=route==null?null:_name(route);
      bool switched(String? other)=>stream!=null && other!=null && stream!=other;
      final observed=_checkingMedia[slot]!;
      if (order>observed.order) {
        final prior=observed.latest;
        final changed=prior!=null && (!_sameAnswer(prior,show) || switched(observed.stream));
        _checkingMedia[slot]=(readers:observed.readers,order:order,
            boundary:changed?order:observed.boundary,latest:show,stream:stream);
        final watchers=_chatObservers[key];
        if (watchers!=null) {
          for (final observe in watchers.toList(growable:false)) { observe(order,show); }
        }
      }
      void verify() {
        ensureActive();
        final item=_checkingMedia[slot]!;
        final latest=item.latest;
        if (latest!=null && (order<item.boundary || !_sameAnswer(latest,show) || switched(item.stream))) {
          throw Failure(Problem.unavailable,'直播场次已变化，请刷新房间',roomDetails:latest);
        }
      }
      verify();
      if (_broadcastCards[key]?.card.userId==show.userId || raw['authorId']!=null) {
        _rememberBroadcast(show,order);
      }
      final T value;
      try {
        value=await use(show,raw);
      } on Exception catch (error) {
        // A failed old playlist must not report its old live card after a
        // newer answer already confirmed the end or published the replay.
        if (error is Failure && error.kind==Problem.cancelled) rethrow;
        verify();
        rethrow;
      }
      verify();
      if (deadline?.expired==true) throw const Failure(Problem.transport,'京东直播暂未返回场次');
      return value;
    } finally {
      final item=_checkingMedia[slot]!;
      if (item.readers==1) {
        _checkingMedia.remove(slot);
      } else {
        _checkingMedia[slot]=(readers:item.readers-1,order:item.order,
            boundary:item.boundary,latest:item.latest,stream:item.stream);
      }
    }
  }

  Room _fromAnswer(Room room,Json raw) {
    final key=room.id.value;
    final saved=_broadcastCards[key];
    final known=saved?.card;
    final authors={_identifier(raw['authorId']),room.userId,known?.userId??'',room.facts?.anchorId??''}..remove('');
    if (_identifier(raw['liveId'])!=key || authors.length>1 || authors.any((value)=>!_shop.hasMatch(value)) ||
        raw['authorId']!=null && !_shop.hasMatch(_identifier(raw['authorId']))) {
      throw const Failure(Problem.malformed,'返回的京东场次不一致');
    }
    final owner=authors.firstOrNull??'';
    final state=_state(raw['status']);
    bool meaningful(String value)=>value.isNotEmpty && value!=key && value!='UID '+owner &&
        value!=title && value!=title+' · '+key;
    final name=_firstLabel([_caption(raw['userName']),
        if (known!=null && meaningful(known.name)) known.name,
        if (!room.lookupHint && meaningful(room.name)) room.name,
        if (owner.isNotEmpty) 'UID '+owner,key]);
    final notice=_notice(raw,state);
    // blurredImg is the player's backdrop, not a replacement for a shop's
    // saved card. Do not borrow playback state or addresses from the card.
    final current=Room(room.id,link:room.id.publicPage,name:name,
        title:_firstLabel([_caption(raw['title']),
          if (known!=null && meaningful(known.title) && known.title!=known.name) known.title,
          if (!room.lookupHint && meaningful(room.title)) room.title,name]),
        userId:owner,avatar:_picture(raw['userPic'])??known?.avatar??room.avatar,
        cover:_picture(raw['indexImage'])??known?.cover??room.cover,
        started:state==Broadcast.replay?saved?.recordingStart??known?.started??room.started:
            state==Broadcast.live && !room.jdRecording?room.started:null,
        fromArchive:room.fromArchive && state==Broadcast.replay,
        group:_section.label,areaId:_section.code,status:state,
        broadcastId:state==Broadcast.live?key:'',listingNotice:notice,
        facts:_facts(key,raw['status'],_whole(raw['pv'])??known?.facts?.totalViewers??room.facts?.totalViewers,owner));
    return current;
  }

  static ({Uri? hls,Uri? flv}) _liveAddresses(Json raw) {
    final hls=_address(raw['h5VideoUrl'],extension:'.m3u8');
    for (final field in const ['videoUrl','pcVideoUrl']) {
      final video=_address(raw[field],extension:'.flv');
      if (video!=null && (hls==null || _name(hls)==_name(video))) {
        return (hls:hls,flv:video);
      }
    }
    return (hls:hls,flv:null);
  }

  static ListingNotice? _notice(Json raw,Broadcast state) {
    if (_whole(raw['secret'])==1) return ListingNotice.restricted;
    if (state==Broadcast.live) {
      final lines=_liveAddresses(raw);
      if (lines.hls==null && lines.flv==null) return ListingNotice.noStream;
    } else if (state==Broadcast.replay && _recording(raw)==null) {
      return ListingNotice.noRecording;
    }
    return null;
  }

  static Uri? _recording(Json raw) {
    for (final field in const ['h5VideoUrl','videoUrl','pcVideoUrl']) {
      final uri=_address(raw[field],extension:'.m3u8',replay:true);
      if (uri!=null) return uri;
    }
    return null;
  }

  @override Future<Room> status(Room room)=>_inspect<Room>(room,(show,_)=>show);

  // A paused or unrecognised answer can be displayed on a card, but is
  // not an off-air sample for a live alert or a recording monitor.
  void _requireKnownState(Room show) {
    if (show.facts?.paused==true) throw Failure(Problem.unavailable,'主播已暂停直播',roomDetails:show);
    if (show.status==Broadcast.unknown) throw Failure(Problem.malformed,'场次状态未知',roomDetails:show);
  }

  @override
  Future<Room> checkLive(Room room)=>_inspect<Room>(room,(show,_) {
    _requireKnownState(show);
    return show;
  },deadline:RequestDeadline(const Duration(seconds:9)));

  static Uri? _address(Object? value,{required String extension,bool replay=false}) {
    if (value is! String) return null;
    final text=value.trim();
    if (text.length>8192 || RegExp(r'[\s\\\x00-\x1f]').hasMatch(text)) return null;
    final address=Uri.tryParse(text);
    if (address==null || address.scheme!='https' || address.userInfo.isNotEmpty ||
        address.port!=443 || address.hasFragment || !address.path.toLowerCase().endsWith(extension)) return null;
    if (address.pathSegments.isEmpty || _name(address).isEmpty) return null;
    if (replay) return _atHost(address.host,'300hu.com')?address:null;
    return _atHost(address.host,'jdcloud.com') && address.path.startsWith('/live/')?address:null;
  }

  static String _name(Uri url)=>url.pathSegments.last.replaceFirst(RegExp(r'\.(flv|m3u8)$',caseSensitive:false),'');

  // A finite playlist can survive a live-to-replay transition on the CDN.
  // Return null to re-check the programme once, without trying the old FLV.
  static bool _finitePlaylist(String line) {
    if (line.trim()=='#EXT-X-ENDLIST') return true;
    const tag='#EXT-X-PLAYLIST-TYPE:';
    final field=line.trimLeft();
    return field.startsWith(tag) && field.substring(tag.length).trim()=='VOD';
  }

  Future<bool?> _livePlaylist(Uri parent,Map<String,String> mediaHeaders,RequestDeadline deadline) async {
    final client=http is AccountContext?(http as AccountContext).anonymous:http;
    final text=await _readJd(client,parent,mediaHeaders,1048576,deadline);
    if (text.length>1048576 || text.length*3>1048576 && utf8.encode(text).length>1048576) return false;
    final lines=const LineSplitter().convert(text.trimLeft());
    if (lines.isEmpty || lines.first.trim()!='#EXTM3U') return false;
    // Even an incomplete last object must not turn a known ending into
    // a fallback to the same live programme via a different transport.
    if (lines.any(_finitePlaylist)) return null;
    final stem=_name(parent);
    if (stem.isEmpty) return false;
    int references=0,segments=0;
    bool matches(String value) {
      if (value.isEmpty || value.length>8192 || RegExp(r'[\s\\\x00-\x1f]').hasMatch(value)) return false;
      final next=parent.resolve(value);
      if (next.scheme!='https' || next.origin!=parent.origin || next.hasFragment ||
          next.userInfo.isNotEmpty || !next.path.startsWith('/live/') ||
          next.pathSegments.isEmpty || next==parent) return false;
      final file=next.pathSegments.last;
      // S04 uses <stream>-ss-… and the baseline also accepts <stream>-init.mp4.
      // A different stream whose name merely starts with this key is not a child.
      return file.startsWith(stem) && file.length>stem.length &&
          const {'-','_','.'}.contains(file[stem.length]);
    }
    final uriAttribute=RegExp(r'(?:[:,])\s*(?:[a-z0-9-]+-)?URI\s*=',caseSensitive:false);
    var gap=false;
    for (final raw in lines.skip(1)) {
      final line=raw.trim();
      if (line.isEmpty) continue;
      if (line=='#EXTM3U') return false;
      if (line=='#EXT-X-GAP') {gap=true;continue;}
      if (line.startsWith('#')) {
        // Parse attributes as a list. A comma inside a quoted name is
        // not a separator, and free-form EXTINF titles are not attributes.
        if (!line.startsWith('#EXT-X-') || !uriAttribute.hasMatch(line)) continue;
        final fields=_hlsFields(line);
        if (fields.isEmpty) return false;
        for (final field in fields.entries) {
          if (field.key!='URI' && !field.key.endsWith('-URI')) continue;
          if (++references>1000 || !matches(field.value)) return false;
        }
        continue;
      }
      if (++references>1000 || !matches(line)) return false;
      if (!gap) segments++;
      gap=false;
    }
    // Initialization objects and unavailable segments cannot start playback.
    return segments>0;
  }

  @override
  Future<StreamInfo> recover(Room room,{required String level,required String route,required String codec}) async {
    // The room key names one broadcast. A newly published recording of
    // that broadcast is a distinct player timeline, never a live retry.
    if (room.jdRecording ? level!='replay' :
        room.status!=Broadcast.live || !const {'hls','flv'}.contains(level)) {
      throw const Failure(Problem.unavailable,'所选画质已变化，请重新选择画质');
    }
    return _playback(room,requiredLevel:level);
  }

  @override
  Future<StreamInfo> detail(Room room)=>_playback(room);

  Future<StreamInfo> _playback(Room room,{String? requiredLevel}) async {
    final deadline=RequestDeadline(Duration(seconds:requiredLevel==null?20:12));
    // Both requests belong to the same play action. A second lookup must
    // never take ownership under a profile selected during the first await.
    final profile=_selectCatalogue();
    void checkPlayback() {
      if (profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
      if (deadline.expired) throw const Failure(Problem.transport,'京东直播暂未返回场次');
    }
    Uri? ended;
    Room? firstShow;
    Future<StreamInfo?> select(Room show,Json raw) async {
      checkPlayback();
      final previous=firstShow;
      if (previous!=null && previous.userId.isNotEmpty && show.userId.isNotEmpty &&
          previous.userId!=show.userId) {
        throw const Failure(Problem.malformed,'返回的京东场次不一致');
      }
      final media=await _playLines(room,show,raw,requiredLevel,deadline,ended);
      checkPlayback();
      if (media==null) {
        firstShow=show;
        ended=_liveAddresses(raw).hls;
      }
      return media;
    }
    final initial=await _inspect<StreamInfo?>(room,select,deadline:deadline);
    checkPlayback();
    if (initial!=null) return initial;
    // S05-play-ended still publishes the old FLV. Discard the whole first
    // answer, ask once under the original deadline, and never retry a switch
    // to another timeline as though it were a live quality change.
    final checked=await _inspect<StreamInfo?>(room,select,deadline:deadline);
    checkPlayback();
    return checked??(throw const Failure(Problem.unavailable,'未取得公开线路'));
  }

  Future<StreamInfo?> _playLines(Room room,Room show,Json raw,String? requiredLevel,
      RequestDeadline deadline,Uri? ended) async {
    if (show.listingNotice==ListingNotice.restricted) {
      throw Failure(Problem.unsupported,'此场次仅限京东客户端观看',roomDetails:show);
    }
    _requireKnownState(show);
    if (requiredLevel!=null && show.status!=room.status && show.status!=Broadcast.offline) {
      // Report the newly verified state before inspecting another timeline.
      // A live retry must never start the recording that superseded it.
      throw Failure(Problem.offline,'直播场次已变化，请刷新房间',roomDetails:show);
    }
    if ((room.fromArchive || room.status==Broadcast.replay) && show.status!=Broadcast.replay) {
      throw Failure(Problem.unavailable,'本场直播暂无公开回放',roomDetails:show);
    }
    if (show.status==Broadcast.offline) {
      if (show.facts?.upcoming==true) throw Failure(Problem.offline,'当前场次未开播',roomDetails:show);
      throw Failure(Problem.offline,'本场直播已结束',roomDetails:show);
    }
    final mediaHeaders=_mediaHeaders(show.id);
    if (show.status==Broadcast.replay) {
      final uri=_recording(raw);
      if (uri==null) throw Failure(Problem.unavailable,'本场直播暂无公开回放',roomDetails:show);
      return StreamInfo(show,[Line(uri,quality:'原画',qualityId:'replay',qualityAliases:const ['回放'],
          label:'hls',formatId:'hls',routeId:uri.host,headers:mediaHeaders)]);
    }
    final lines=<Line>[];
    final (hls:playlist,flv:fallback)=_liveAddresses(raw);
    if (requiredLevel=='hls' && playlist==null || requiredLevel=='flv' && fallback==null) {
      throw Failure(Problem.unavailable,'所选画质已变化，请重新选择画质',roomDetails:show);
    }
    if (playlist!=null) {
      final requiredHls=requiredLevel=='hls' || fallback==null;
      const ceiling=Duration(seconds:4);
      final probe=!requiredHls && deadline.remaining>ceiling?RequestDeadline(ceiling):deadline;
      try {
        final ready=playlist==ended?null:await _livePlaylist(playlist,mediaHeaders,probe);
        // A second finite playlist is terminal too. Do not turn it into
        // an optional HLS error and then play the ended broadcast as FLV.
        if (ready==null) return null;
        if (!ready) throw const Failure(Problem.malformed,'未取得公开线路');
        lines.add(Line(playlist,quality:'HLS',qualityId:'hls',qualityAliases:const ['HLS（推荐）','原画'],
            formatId:'hls',label:'hls',routeId:playlist.host,headers:mediaHeaders));
      } on Failure catch (e) {
        if (e.kind==Problem.cancelled) rethrow;
        if (requiredHls || e.kind==Problem.throttled || e.kind==Problem.login) {
          throw Failure(e.kind,e.description,httpStatus:e.httpStatus,roomDetails:show);
        }
      } on FormatException {
        if (requiredHls) throw Failure(Problem.malformed,'未取得公开线路',roomDetails:show);
      } on Exception {
        // Try the independently supplied FLV of this same programme.
        if (requiredHls) rethrow;
      }
    }
    final retired=ended!=null && fallback!=null && _name(fallback)==_name(ended);
    if (fallback!=null && (!retired || lines.isNotEmpty)) {
      lines.add(Line(fallback,quality:'FLV',qualityId:'flv',qualityAliases:const ['FLV 原始线路'],
          formatId:'flv',label:'flv',routeId:fallback.host,headers:mediaHeaders));
    }
    if (lines.isEmpty || requiredLevel=='flv' && !lines.any((line)=>line.qualityId=='flv')) {
      throw Failure(Problem.unavailable,'未取得公开线路',roomDetails:show);
    }
    return StreamInfo(show,lines);
  }
}

class KugouLive extends _DirectorySite with _PagedDirectory,_PagedSearch implements AreaSource,SharedRoomSource {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat,Capability.categories};
  KugouLive(Transport web) : super(web, 'kugoulive', '酷狗直播', 'fanxing.kugou.com');
  static const _api = 'fx1.service.kugou.com';

  @override
  bool valid(String value) => RegExp(r'^[1-9]\d{2,10}$').hasMatch(value);
  @override
  String? pathId(Uri uri) {
    if (uri.hasFragment || uri.hasPort || uri.userInfo.isNotEmpty ||
        ![home,'mfanxing.kugou.com'].contains(uri.host)) return null;
    final path=uri.pathSegments.where((s)=>s.isNotEmpty).toList();
    final ids=uri.queryParametersAll['roomId'];
    if (ids!=null && (ids.length!=1 || !valid(ids.single))) return null;
    if (path.length==1 && valid(path.first)) {
      return ids==null || ids.single==path.first?path.first:null;
    }
    return ids?.single;
  }

  @override Future<Room> resolveSharedRoom(Room candidate)=>status(candidate);

  Json _content(Json root) {
    if (_str(root['code']) != '0' || root['data'] is! Json) {
      throw const Failure(Problem.unavailable, '酷狗直播未返回有效数据');
    }
    return _map(root['data']);
  }

  static const _personal={'3001','3009','3014','3015'};
  static const _defaults={'8000':'推荐','100001':'一起玩','100002':'音乐','31050':'高清',
    '7024':'舞蹈','1009':'颜值','1001':'新秀','3007':'酷次元','7041':'搞笑','31':'国风',
    '6201':'游戏女神','6007':'王者荣耀','6004':'和平精英','6003':'网游竞技'};
  static final _areaLink=RegExp(
    r'''href\s*=\s*["'](?:https://fanxing\.kugou\.com)?/pcindex/category/(\d{1,8})[^"']*["'][^>]{0,2048}\btitle\s*=\s*["']([^"']{1,120})["']''',
    caseSensitive:false);
  bool _official(String key)=>RegExp(r'^\d{1,8}$').hasMatch(key) && !_personal.contains(key);

  @override
  Future<Map<String,String>> categories() async {
    final html=await http.read(Uri.https(home,'/'),headers:headers,maxBytes:4194304);
    final result=<String,String>{};
    for (final hit in _areaLink.allMatches(html).take(512)) {
      final code=hit[1]!,label=_htmlChatText(hit[2]);
      if (_official(code) && label.isNotEmpty) result.putIfAbsent(code,()=>label);
    }
    return result.isEmpty?_defaults:{'8000':'推荐',...result};
  }

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);
  @override Future<List<Room>> area(String area,int page)=>_directoryRooms(area,page);
  @override
  RoomQuery openDirectory({String? area}) {
    final section=area??'8000';
    if (!_official(section)) throw const Failure(Problem.unavailable,'请选择酷狗直播公开分区');
    return _numberedRooms(this,(page)=>_areaPage(section,page),limit:10000);
  }

  Future<RoomSearchPage> _areaPage(String area,int page) async {
    final popular=area=='8000';
    final endpoint='/mfanxing-home/h5/cdn/room/index/'+(popular?'list':'list_v4');
    final root=await data(_api, endpoint, {
      if (!popular) 'cid':area,
      'page': page.toString(), 'appid': '1010', 'device': 'PureLive-Web',
      'version': '99999', 'platform': '7', 'doubleLiveFirst': '1',
      for (final field in ['pid','kugouId','sysVersion','channel','longitude',
          'latitude','liveTypeFilter','isNew','entranceType','uiMode']) field: '0',
    });
    final feed=_content(root);
    final at=_answerTime(root);
    final list=feed['list'];
    if (list is! List) throw const Failure(Problem.malformed,'酷狗直播分区格式异常');
    final results=<RoomId,Room>{};
    for (final row in _rows(list)) {
      final card=_card(row['uiType']=='star'?_map(row['data']):row,at,area:area);
      if (card!=null) results.putIfAbsent(card.id,()=>card);
    }
    final next=feed['hasNextPage'];
    return (rooms:results.values.toList(),more:list.isNotEmpty && (next==true || _number(next)==1));
  }

  DateTime? _answerTime(Json root) {
    final raw=_number(root['times']??root['time']);
    if (raw<946684800 || raw>=4102444800000) return null;
    final stamp=_time(raw);
    return stamp!=null && stamp.year>=2000 && stamp.year<2100?stamp:null;
  }

  Room? _card(Json card,DateTime? at,{String area='',bool search=false}) {
    final code=_str(card['roomId']);
    if (!valid(code)) return null;
    final state=int.tryParse(_str(card['liveStatus']??card['status']??card['liveType']));
    final live=state!=null && state>0;
    final viewer=Room.count(card['viewerNum']??card['getViewerNum']);
    final first=_rows(card['category']).take(100).where((row)=>_official(_str(row['cid']))).firstOrNull;
    final category=first==null?area:_str(first['cid']);
    final name=_firstLabel([card['nickName'],code]);
    DateTime? started;
    if (live && search) {
      final stamp=_number(card['lastLiveTime']);
      if (stamp>=946684800 && stamp<4102444800) {
        final candidate=DateTime.fromMillisecondsSinceEpoch(stamp*1000);
        if (!candidate.isAfter((at??DateTime.now()).add(const Duration(minutes:5)))) started=candidate;
      }
    } else if (live && at!=null) {
      final seconds=int.tryParse(_str(card['livetime']));
      if (seconds!=null && seconds>=0 && seconds<=at.millisecondsSinceEpoch~/1000-946684800) {
        started=at.subtract(Duration(seconds:seconds));
      }
    }
    return Room(RoomId(id,code),areaId:category,
      group:_firstLabel([first?['name'],_defaults[category]]),
      online:live && (!search || (viewer??0)>0)?viewer:null,
      popularity:live?Room.count(card['hot']):null,name:name,
      title:_firstLabel([card['label'],card['topicContent'],card['performContent'],name]),
      avatar:_webUrl(card['userLogo']??card['logo']),cover:_webUrl(card['imgPath']??card['imagePath']),
      userId:_firstLabel([_occurrenceNumber(card['userId']),_occurrenceNumber(card['kugouId'])]),started:started,
      facts:LiveRoomFacts(channel:code,anchorId:_occurrenceNumber(card['kugouId']),followers:Room.count(card['fansCount'])),
      status:live?Broadcast.live:[0,-1].contains(state)?Broadcast.offline:Broadcast.unknown);
  }

  Future<List<Room>> _anchors(String text) async {
    final callback='purelive_'+DateTime.now().microsecondsSinceEpoch.toString();
    final uri=Uri.https(_api,'/pt_search/pcsearch/v1/type_all.jsonp',{
      'keywords':text,'nums':'200,0,0,0','callback':callback,
    });
    final body=(await http.read(uri,headers:headers,maxBytes:4194304)).trim();
    final start=body.indexOf('('),end=body.lastIndexOf(')');
    if (start<0 || end<=start || body.substring(0,start).trim()!=callback ||
        !const {'',';'}.contains(body.substring(end+1).trim())) {
      throw const Failure(Problem.malformed,'酷狗直播搜索响应格式异常');
    }
    final root=jsonDecode(body.substring(start+1,end));
    if (root is! Json) throw const Failure(Problem.malformed,'酷狗直播搜索格式异常');
    final code=_str(root['status']??root['code']);
    if (code.isNotEmpty && code!='0' && code!='1') {
      throw const Failure(Problem.unavailable,'酷狗直播搜索暂不可用');
    }
    final at=_answerTime(root);
    final rows=_map(_map(root['data'])['anchor'])['list'];
    if (rows!=null && rows is! List) throw const Failure(Problem.malformed,'酷狗主播列表格式异常');
    final unique=<RoomId,Room>{};
    for (final row in _rows(rows).take(200)) {
      final card=_card(row,at,search:true);
      if (card!=null) unique.putIfAbsent(card.id,()=>card);
    }
    return unique.values.toList();
  }

  @override
  RoomQuery openRoomSearch(String keyword) {
    final direct=recognize(keyword)??(valid(keyword)?stub(keyword):null);
    if (direct!=null) return _searchWindow(() async=>[await status(direct)]);
    if (!_searchWords(keyword)) return (_) async=>_noHits;
    return _searchWindow(()=>_anchors(keyword));
  }

  @override
  Future<Room> status(Room room) async {
    if (room.id.source!=id || !valid(room.id.value)) throw const Failure(Problem.malformed,'房间标识无效');
    final root=await data('service2.fanxing.kugou.com',
        '/roomcen/room/web/cdn/getEnterRoomInfo',{'roomId':room.id.value});
    final raw=_content(root),user=_map(raw['normalRoomInfo']);
    final singer=_occurrenceNumber(user['kugouId']);
    final account=_occurrenceNumber(user['userId']);
    final nickname=_htmlChatText(_str(user['nickName']));
    if (user.isEmpty || nickname.isEmpty && singer.isEmpty) throw const Failure(Problem.unavailable,'未找到当前直播间');
    if (user['roomId']!=null && _str(user['roomId'])!=room.id.value ||
        room.userId.isNotEmpty && account.isNotEmpty && room.userId!=account && room.userId!=singer) {
      throw const Failure(Problem.malformed,'酷狗房间信息不一致');
    }
    final session=_str(raw['liveSessionId']);
    final state=_number(raw['liveType'])==-1?Broadcast.offline:
        session.isEmpty?Broadcast.unknown:Broadcast.live;
    final on=state==Broadcast.live;
    DateTime? started;
    final clock=RegExp(r'^([0-9a-fA-F]{8})h([0-9a-fA-F]{1,16})$').firstMatch(session);
    if (on && clock!=null && (singer.isEmpty || int.tryParse(clock[2]!,radix:16)==int.tryParse(singer))) {
      final seconds=int.parse(clock[1]!,radix:16);
      final at=_answerTime(root)??DateTime.now();
      if (seconds>=946684800 && seconds<4102444800) {
        final time=DateTime.fromMillisecondsSinceEpoch(seconds*1000);
        if (!time.isAfter(at.add(const Duration(minutes:5)))) started=time;
      }
    }
    final nick=_firstLabel([nickname,room.name]);
    final poster=_webUrl(user['imgPath'])??room.cover;
    final note=_RegionalSite.bio(user['publicMesg']);
    final same=on && room.status==Broadcast.live && started!=null && room.started!=null &&
        started.difference(room.started!).abs()<const Duration(minutes:1);
    return Room(room.id,name:nick,title:_firstLabel([if (same) room.title,nick]),
        userId:account.isNotEmpty?account:singer,status:state,areaId:room.areaId,group:room.group,
        broadcastId:started==null?'':'start-'+started.millisecondsSinceEpoch.toString(),started:started,
        online:on?Room.count(user['viewerNum']??user['getViewerNum'])??(same?room.online:null):null,
        popularity:on?Room.count(user['hot'])??(same?room.popularity:null):null,
        avatar:_webUrl(user['userLogo'])??room.avatar??poster,cover:poster,
        facts:LiveRoomFacts(channel:room.id.value,anchorId:singer,followers:Room.count(user['fansCount']),notice:note));
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final profile = await status(room);
    if (profile.status == Broadcast.offline) throw const Failure(Problem.offline, '主播未开播');
    if (profile.status!=Broadcast.live) throw const Failure(Problem.unavailable,'场次状态未知');
    final response = await data(_api, '/video/pc/live/pull/mutiline/streamaddr', {
      'std_rid': room.id.value, 'std_plat':'7', 'std_kid':'0', 'streamType':'1-2-4-5-8',
      'ua':'fx-flash', 'targetLiveTypes':'1-5-6', 'version':'1000',
      'supportEncryptMode':'1', 'appid':'1010',
      '_': DateTime.now().millisecondsSinceEpoch.toString(),
    });
    if (_str(response['code']) == '-1') throw const Failure(Problem.login, '请登录酷狗后重试');
    final raw = _content(response);
    if (_str(raw['roomId']) != room.id.value) throw const Failure(Problem.malformed, '酷狗线路与房间不符');
    if (_number(raw['status']) != 1) throw const Failure(Problem.unavailable, '直播线路暂不可用');
    final singer=_occurrenceNumber(raw['kugouId']);
    final expected=profile.facts?.anchorId??'';
    if (singer.isNotEmpty && expected.isNotEmpty && singer!=expected) {
      throw const Failure(Problem.malformed,'酷狗线路与房间不符');
    }
    final name=room.id.publicPage;
    final mediaHeaders={...headers,'Origin':'https://'+home,if (name!=null) 'Referer':name.toString()};
    final size=(_number(raw['width']),_number(raw['height']));
    final preferred=_number(raw['defLine']);
    final cdns=_rows(raw['lines']).take(32).toList();
    final singleSize={for (final cdn in cdns) for (final item in _rows(cdn['streamProfiles']).take(64))
        (_number(item['rate']),_number(item['layout']))}.length==1;
    final lines=<Line>[];
    final groups=<String,({int rate,int index,List<Line> lines})>{};
    final seen=<(String,Uri)>{};
    final issued=DateTime.now();
    // "rate" is a tier number, not kbps. Equal numbers can describe
    // different protocols, layouts and codecs on the same broadcaster.
    for (final cdn in cdns) {
      final sid=_occurrenceNumber(cdn['sid']);
      for (final item in _rows(cdn['streamProfiles']).take(64)) {
        final rate=_number(item['rate']),layout=_number(item['layout']),codec=_number(item['codec']);
        if (rate<0 || layout<0 || codec<0) continue;
        for (final (field,format,ext) in const [('httpsFlv','flv','.flv'),('httpsHls','hls','.m3u8')]) {
          final choices=item[field];
          if (choices is! List) continue;
          final tier='$format:$rate:$codec:$layout';
          for (final target in choices.take(16)) {
            final uri=_webUrl(target);
            if (uri==null || uri.scheme!='https' || uri.hasFragment || uri.port!=443 ||
                !_atHost(uri.host,'liveplay.live.kugou.com') || !uri.path.startsWith('/live/') ||
                !uri.path.toLowerCase().endsWith(ext) || !seen.add((tier,uri))) continue;
            final group=groups.putIfAbsent(tier,()=>(rate:rate,index:groups.length,lines:<Line>[]));
            final label=format.toUpperCase();
            final line=Line(uri,quality:rate>0?'$label · $rate 档':label,qualityId:tier,
                qualityAliases:['$label 码率档 $rate',if (rate>0) '$rate kbps'],
                formatId:format,label:format,routeId:sid.isEmpty?uri.host:'sid'+sid,
                declaredSize:size.$1>0 && size.$2>0 && size.$1<=16384 && size.$2<=16384 &&
                    singleSize?(width:size.$1,height:size.$2):null,
                codec:switch(codec) {1=>'avc',2=>'hevc',_=>''},headers:mediaHeaders,
                validity:_MediaDeadlines.of(id,uri,format:format,issued:issued));
            if (preferred>0 && sid==preferred.toString() && group.lines.firstOrNull?.routeId!=line.routeId) {
              group.lines.insert(0,line);
            } else {
              group.lines.add(line);
            }
          }
        }
      }
    }
    final ordered=groups.values.toList()..sort((a,b)=>a.rate==b.rate?a.index.compareTo(b.index):b.rate.compareTo(a.rate));
    for (final entry in ordered) { lines.addAll(entry.lines); }
    if (lines.isEmpty) throw const Failure(Problem.unavailable,'未取得公开线路');
    return StreamInfo(profile,lines);
  }
}

class SixRooms extends _DirectorySite with _FixedSections,_PagedDirectory,_PagedSearch {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  SixRooms(Transport web) : super(web, 'sixroom', '六间房', 'v.6.cn');
  static const _mobile = '/coop/mobile/index.php';
  static const _common = {'av':'3.1', 'encpass':'', 'logiuid':''};
  static final _uid = RegExp(r'^[1-9]\d{1,12}$');

  @override
  bool valid(String value) => RegExp(r'^[1-9]\d{1,11}$').hasMatch(value);
  @override
  String? pathId(Uri uri) {
    if (uri.userInfo.isNotEmpty || uri.hasPort || uri.hasFragment || ![home, 'm.6.cn'].contains(uri.host)) return null;
    return switch (uri.pathSegments.where((s) => s.isNotEmpty).toList()) {
      [final id] => id,
      [final kind,final id] when kind.toLowerCase()=='profile'=>id,
      _ => null,
    };
  }

  Json _checked(Json root) {
    if (root['flag'] != '001') throw const Failure(Problem.unavailable, '六间房暂未开放该内容');
    return _map(root['content']);
  }

  static const _tabs={'song':'u0','dance':'u1','talk':'u2','party':'u8'};
  String _tab(Object? raw) {
    final name=_str(raw);
    return _labels.entries.where((entry)=>entry.value==name).firstOrNull?.key??'';
  }
  List<Room> _cards(Iterable<Json> rows,{String fallback=''}) {
    final result=<RoomId,Room>{};
    for (final item in rows) {
      final code=_str(item['rid']),uid=_str(item['uid']);
      if (!valid(code) || !_uid.hasMatch(uid)) continue;
      final key=RoomId(id,code);
      final name=_firstLabel([item['username'],item['alias'],code]);
      final category=_firstLabel([_tab(item['anchor_area']),fallback]);
      result.putIfAbsent(key,()=>Room(key,userId:uid,name:name,
        title:_firstLabel([item['livetitle'],item['userMood'],name]),
        avatar:_webUrl(item['picuser']),areaId:category,
        group:_firstLabel([_labels[category],item['anchor_area']]),
        cover:_webUrl(item['pospic'])??_webUrl(item['pic'])??_webUrl(item['pospic_sp']),
        popularity:Room.count(item['count']),broadcastId:_occurrenceNumber(item['liveid']??item['lid']),
        started:_time(item['realstarttime']),status:Broadcast.live));
    }
    return result.values.toList();
  }

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);
  @override Future<List<Room>> _sectionPage(String code,int page)=>_directoryRooms(code,page);

  @override
  RoomQuery openDirectory({String? area}) {
    if (area==null) return _mobileList('special');
    final tab=DirectoryArea(id,area);
    if (!tab.valid) throw const Failure(Problem.unavailable,'分区已变更，请刷新');
    final kind=_tabs[tab.code];
    if (kind!=null) return _mobileList(kind,fallback:tab.code);
    return _searchWindow(()=>_fixedList(tab.code));
  }

  RoomQuery _mobileList(String type,{String fallback=''})=>_numberedRooms(this,(page) async {
    const size=30;
    final response=await data(home,_mobile,{
      ..._common,'padapi':'coop-mobile-getlivelistnew.php','isnew':'1',
      'size':size.toString(),'p':page.toString(),'type':type,
    });
    final content=response['content'];
    if (response['flag']=='001' && content is List && content.isEmpty) return _noHits;
    final payload=_checked(response);
    final rows=payload[type];
    if (rows is! List) throw const Failure(Problem.malformed,'六间房分区数据异常');
    final cards=_cards(rows.whereType<Json>(),fallback:fallback);
    if (rows.isNotEmpty && cards.isEmpty) throw const Failure(Problem.malformed,'六间房分区数据异常');
    final total=Room.count(_map(payload['roomListCount'])[type]);
    return (rooms:cards,more:rows.isNotEmpty && (total==null?rows.length>=size:page*size<total));
  },limit:1000);

  @override RoomQuery openRoomSearch(String keyword)=>_searchWindow(()=>_matches(keyword));
  Future<List<Room>> _matches(String text) async {
    final direct=recognize(text)??(valid(text)?stub(text):null);
    if (direct!=null) return [await status(direct)];
    if (!_searchWords(text,limit:80)) return const [];
    final url=Uri.https(home,'/search.php',{'type':'use','key':text});
    final doc=htmlParser.parse(await http.read(url,headers:headers,maxBytes:4194304));
    final users=doc.querySelector('.page-search-user');
    if (users==null) {
      final message=doc.querySelector('.remind .rcontent')?.text;
      if (message!=null) {
        if (message.contains('过长')) return const [];
        throw const Failure(Problem.throttled,'六间房暂未提供搜索结果');
      }
      throw const Failure(Problem.malformed,'六间房搜索页面格式异常');
    }
    final result=<RoomId,Room>{};
    for (final item in users.querySelectorAll('ul.search-user > li[data-uid]').take(250)) {
      final uid=item.attributes['data-uid']?.trim()??'';
      final href=item.querySelector('a.user-box')?.attributes['href'];
      if (!_uid.hasMatch(uid) || href==null) continue;
      try {
        final link=url.resolve(href);
        if (!const {'https','http'}.contains(link.scheme) || link.userInfo.isNotEmpty || link.hasPort) continue;
        final code=pathId(link);
        if (code==null || !valid(code)) continue;
        final key=RoomId(id,code);
        final avatar=item.querySelector('.pic img');
        final name=_firstLabel([item.querySelector('.alias')?.text,code]);
        final state=item.querySelector('i.live')!=null?Broadcast.live:
            link.pathSegments.firstOrNull=='profile'?Broadcast.offline:Broadcast.unknown;
        result.putIfAbsent(key,()=>Room(key,name:name,title:name,userId:uid,status:state,
            avatar:_webUrl(avatar?.attributes['data-src'])??_webUrl(avatar?.attributes['src'])));
      } on FormatException { continue; }
    }
    return result.values.toList();
  }

  Future<List<Room>> _fixedList(String code) async {
    final List<Json> rows;
    if (code=='face') {
      final result=_checked(await data(home,'/subareaIndex/getSubareaIndexNew.php',{'subarea':'10'}));
      final featured=_map(result['bigLiveList'])['list'];
      final others=result['liveList'];
      if (featured is! List && others is! List && others is! Json) {
        throw const Failure(Problem.malformed,'六间房星颜列表异常');
      }
      rows=[..._rows(featured),if (others is Json) ...others.values.whereType<Json>() else ..._rows(others)];
    } else {
      final page=await http.read(Uri.https(home,'/'),headers:headers,maxBytes:4194304);
      final marker=RegExp(r'window\.__SMARTY_ALL_VARIABLES__\s*=\s*').firstMatch(page);
      final root=marker==null?const <String,Object?>{}:_map(_jsonAt(page,marker.end));
      final raw=root['typeList'];
      final list=raw is String?_looseJson(raw):raw;
      if (list is! List) throw const Failure(Problem.malformed,'六间房首页列表异常');
      rows=list.whereType<Json>().toList();
    }
    final cards=_cards(rows,fallback:code);
    if (cards.isEmpty && rows.isNotEmpty) throw const Failure(Problem.malformed,'六间房分区数据异常');
    return cards;
  }

  Future<String> _account(Room room) async {
    if (room.id.source!=id || !valid(room.id.value)) throw const Failure(Problem.malformed,'房间标识无效');
    if (_uid.hasMatch(room.userId)) return room.userId;
    final html=await http.read(Uri.https(home,'/'+room.id.value),headers:headers,maxBytes:4194304);
    final doc=htmlParser.parse(html);
    final canonical=doc.querySelector('link[rel="canonical"]')?.attributes['href'];
    final link=canonical==null?null:Uri.tryParse(canonical);
    if (link==null || !const {'http','https'}.contains(link.scheme) || pathId(link)!=room.id.value) {
      throw const Failure(Problem.unavailable,'未找到六间房主播');
    }
    final pattern=RegExp(r'''\brid\s*:\s*["']([1-9]\d{1,12})["']\s*,\s*roomid\s*:\s*["']?([1-9]\d{1,11})(?!\d)''');
    final matches={for (final tag in pattern.allMatches(html)) if (tag[2]==room.id.value) tag[1]!};
    if (matches.length!=1) throw const Failure(Problem.malformed,'主播与直播间不一致');
    return matches.single;
  }

  // The public room number, presenter uid and current programme id have
  // distinct meanings. Status refresh does not allocate a playback line.
  Future<(Room,Json)> _inspect(Room room) async {
    final uid=await _account(room);
    final response=await http.read(
        Uri.https(home,_mobile,{'padapi':'coop-mobile-inroom.php'}),headers:headers,
        form:{..._common,'ruid':uid,'rid':'','project':'v6iphone','rate':'1'},maxBytes:4194304);
    final root=_map(jsonDecode(response));
    if (root['flag']=='402') throw const Failure(Problem.unavailable,'未找到六间房主播');
    final content=_checked(root);
    final owner=_map(content['roominfo']),live=_map(content['liveinfo']);
    final params=_map(content['roomParamInfo']);
    if (room.id.value!=_str(owner['rid']) || uid!=_str(owner['id']??params['uid']) ||
        content['liveinfo'] is! Json || content['roomParamInfo'] is! Json) {
      throw const Failure(Problem.malformed,'主播与直播间不一致');
    }
    final limited=const {true,1,'1','true'}.contains(content['isPriveRoom']) ||
        _str(_map(content['blackScreenInfo'])['msg']).isNotEmpty;
    final show=_occurrenceNumber(live['id']);
    final hasStream=_str(live['flvtitle']).isNotEmpty;
    final on=show.isNotEmpty && (hasStream || limited);
    if (on && _str(live['rid']).isNotEmpty && _str(live['rid'])!=uid) {
      throw const Failure(Problem.malformed,'主播与直播间不一致');
    }
    final same=on && room.liveOccurrence==show;
    final nick=_firstLabel([owner['alias'],if (!room.lookupHint) room.name,room.id.value]);
    final group=_firstLabel([owner['anchor_area'],owner['rtypename']]);
    final category=_firstLabel([_tab(group),if (same) room.areaId]);
    final description=_firstLabel([owner['userMood'],_map(params['operation'])['userMood']]);
    return (Room(room.id,userId:uid,name:nick,
        title:_firstLabel([if (on) live['title'],description,nick]),
        avatar:_webUrl(owner['headPicUrl'])??_webUrl(owner['picuser'])??
            _webUrl(_map(owner['uoption'])['picuser'])??room.avatar,
        cover:limited || !on?null:_webUrl(live['spredPic'])??_webUrl(live['pospic'])??
            _webUrl(live['largepic'])??_webUrl(live['pic'])??(same?room.cover:null),
        areaId:category,group:_firstLabel([group,_labels[category]]),
        facts:LiveRoomFacts(channel:room.id.value,anchorId:uid,followers:Room.count(params['fans_num']),
            introduction:_RegionalSite.bio(description),notice:'六间房显示的是人气值，不代表在线人数。'),
        popularity:same?room.popularity:null,broadcastId:on?show:'',
        listingNotice:limited?ListingNotice.restricted:null,
        started:on?_time(live['starttime']):null,status:on?Broadcast.live:Broadcast.offline),live);
  }

  @override Future<Room> status(Room room) async=>(await _inspect(room)).$1;

  @override
  Future<StreamInfo> detail(Room room) async {
    final (current,live)=await _inspect(room);
    if (current.listingNotice!=null) throw const Failure(Problem.unsupported,'当前场次未开放观看');
    if (current.status!=Broadcast.live) throw const Failure(Problem.offline,'主播未开播');
    final show=current.liveOccurrence,uid=current.userId,key=_str(live['flvtitle']);
    if (!_uid.hasMatch(show) || !['v$uid-$show','v$uid-$show-many'].contains(key)) {
      throw const Failure(Problem.malformed,'六间房直播线路不匹配');
    }
    Json declared=const {};
    for (final lane in _map(live['content']).values) {
      final match=_map(_map(_map(lane)['streamInfo'])[key]);
      if (match.isNotEmpty) { declared=match;break; }
    }
    final size=RegExp(r'^([1-9]\d{1,4})[xX×]([1-9]\d{1,4})$').firstMatch(_str(declared['resolution']));
    final w=_number(size?[1]),h=_number(size?[2]);
    final kbps=_number(declared['videoBitrate']??declared['bitrate']);
    final codec=switch(_str(declared['videoCodec']).toLowerCase()) {
      'avc' || 'h264'=>'avc','hevc' || 'h265'=>'hevc',_=>'',
    };
    final target=Uri.https('wlive.6rooms.com','/httpflv/$key.flv');
    return StreamInfo(current,[Line(target,quality:'原画',qualityId:'flv:source',
        qualityAliases:const ['原始','FLV 原始线路'],label:'flv',formatId:'flv',routeId:'wlive',codec:codec,
        declaredSize:w>0 && h>0 && w<=16384 && h<=16384?(width:w,height:h):null,
        declaredBitrate:kbps>0 && kbps<=1000000?kbps*1000:null,
        headers:{...headers,'Referer':'https://'+home+'/'+room.id.value})]);
  }
}
