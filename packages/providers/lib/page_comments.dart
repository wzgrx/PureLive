part of 'astra_providers.dart';

/// Receive one public feed and its visible-list fallback. A presenter URL
/// may outlive the stream, so verify it before opening each subscription.
class PageComments extends _ProgrammeChat {
  PageComments(this.site,this.reader);
  final _DirectorySite site;
  final PublicLivePages reader;

  // Viewing, recording and rewinding can observe one document at once.
  // Share only an in-flight read. Each subscriber checks its own binding
  // and a later subscriber must always see the current broadcast state.
  // A presenter may restart while an older player is still verifying
  // its list. Never let that old request reject the new broadcast.
  final _pendingStatus=<(RoomId,ChatBroadcast?,int,int),Future<Room>>{};
  Future<Room> _status(RoomId id,ChatBroadcast? expected,int profile,int view) async {
    // JD's room number denotes a single broadcast. A recording may
    // know its shop while a direct player has only the numeric ID.
    // Share this read, but check every reader's own owner and time below.
    void verifyProfile() {
      if (profile!=site._profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    }
    verifyProfile();
    final key=(id,site is JdLive?null:expected,profile,view);
    final request=_pendingStatus.putIfAbsent(key,()=>site.status(site.stub(id.value))
        .timeout(const Duration(seconds:12)));
    try {
      final room=await request;
      verifyProfile();
      return room;
    } on Exception {
      // Do not surface a different profile's late offline or login result.
      verifyProfile();
      rethrow;
    } finally {
      if (identical(_pendingStatus[key],request)) _pendingStatus.remove(key);
    }
  }

  Future<Room> _current(RoomId id,ChatBroadcast? expected,int profile,int view) async {
    if (id.source!=site.id || !site.valid(id.value)) throw const Failure(Problem.malformed,'直播链接无效');
    if (expected?.replay==true) throw const Failure(Problem.unsupported,'回放和专属直播没有公开聊天');
    final room=await _status(id,expected,profile,view);
    if (site is TikTokLive && room.id==id) {
      // An incomplete status response is not evidence of an ended show.
      // Pause delivery until the next connection can establish identity.
      if (room.status==Broadcast.unknown || room.status==Broadcast.live && expected!=null && (
          expected.occurrence.isNotEmpty && room.liveOccurrence.isEmpty ||
          expected.started!=null && room.started==null ||
          expected.anchor.isNotEmpty && room.userId.isEmpty)) {
        throw const Failure(Problem.transport,'场次状态未知');
      }
    }
    if (site is JdLive && room.id==id) {
      if (room.facts?.paused==true) throw Failure(Problem.unavailable,'主播已暂停直播',roomDetails:room);
      if (room.status==Broadcast.unknown) throw const Failure(Problem.unavailable,'场次状态未知');
      if (room.listingNotice==ListingNotice.noStream) throw const Failure(Problem.unavailable,'未取得公开线路');
    }
    if (room.id!=id || room.status!=Broadcast.live) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    if (room.listingNotice!=null) throw const Failure(Problem.unsupported,'回放和专属直播没有公开聊天');
    // JD's public player response includes liveId but may omit the
    // catalogue's authorId. The liveId already identifies one broadcast.
    // An explicit conflicting author is never accepted.
    final owner=site is JdLive && room.userId.isEmpty?null:room.userId;
    _matchShow(expected,room.liveOccurrence,owner:owner);
    // JD's play response can omit the directory's start time. Only the
    // same explicit broadcast number can stand in for a missing timestamp.
    final sameJd=site is JdLive && room.started==null && room.liveOccurrence==id.value &&
        expected?.occurrence==id.value;
    if (!sameJd && expected?.started!=null && room.started!=expected!.started) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    return room;
  }

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) async* {
    final guest=reader;
    if (guest is! LiveTextPages) throw const Failure(Problem.unsupported,'本机缺少独立访客环境');
    final profile=site._profileVersion;
    final initial=await _current(id,expected,profile,0);
    // Make the first yield a cancellation boundary. An abandoned status
    // lookup must not create a new visitor view just to wait for a row.
    yield* _receive(guest,id,expected,profile,initial);
  }

  ChatBroadcast _binding(Room initial,ChatBroadcast? expected) {
    final observed=address(initial);
    // A catalogue item can omit the presenter or occurrence. Once known,
    // bind both to the subscription, including subsequent list remounts.
    return expected==null?observed:(
      room:observed.room,channel:observed.channel,
      anchor:expected.anchor.isEmpty?observed.anchor:expected.anchor,
      occurrence:expected.occurrence.isEmpty?observed.occurrence:expected.occurrence,
      started:expected.started??observed.started,replay:false,
    );
  }

  Stream<ChatEvent> _receive(LiveTextPages guest,RoomId id,ChatBroadcast? expected,
      int profile,Room initial) async* {
    void checkReader() {
      if (profile!=site._profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    }
    checkReader();
    final programme=_binding(initial,expected);
    final pages=guest is ProgrammeTextPages?guest.commentsFor(programme):guest.comments(id);
    bool ready=false,waiting=false;
    final previous=<String,int>{};
    final recent=<(String,String,String,int?),int>{};
    var snapshot=0;
    final tikBound=site is TikTokLive && (programme.occurrence.isNotEmpty || programme.started!=null);
    final verified=Stopwatch()..start();
    final sinceRows=Stopwatch()..start();
    Future<void> confirm(int view) async {
      await _current(id,programme,profile,view);
      checkReader();
      verified.reset();
    }
    // Project synchronously so counters, withdrawals, connection markers
    // and messages all pass through the same asynchronous delivery gate.
    Iterable<ChatEvent> project(Json page,bool newView,bool replacing) sync* {
      final kind=page['kind'];
      final counts=_map(page['counts']);
      for (final (key,label) in const [('online','在线观众'),('total','累计看过')]) {
        final count=Room.count(counts[key]);
        // A sparse update from this view leaves other metrics alone. A
        // replacement document cannot inherit its predecessor's counters.
        if (count==null) {
          if (newView && previous.containsKey(key) ||
              counts.containsKey(key) && counts[key]==null) {
            previous.remove(key);
            yield ChatEvent(ChatKind.audience,label,clearAudience:true);
          }
          continue;
        }
        if (!newView && previous[key]==count) continue;
        previous[key]=count;
        yield ChatEvent(ChatKind.audience,label,amount:count);
      }
      if (kind=='ready' && !ready) {
        ready=true;
        yield const ChatEvent(ChatKind.connected,'已连接');
      }
      if (!waiting && !ready && (kind!='audience' || replacing)) {
        waiting=true;
        yield const ChatEvent(ChatKind.waiting,'公开聊天区已加载，等待第一条弹幕');
      }
      if (kind!='chat') return;
      for (final item in _rows(page['events']).take(64)) {
        final event=PublicComment.read(programme,item);
        if (event==null) continue;
        if (event.kind==ChatKind.deletion) {
          yield event;
          continue;
        }
        final history=event.replayed;
        if (event.id.isEmpty) {
          final fingerprint=(event.senderId,event.author,event.text,event.sentAt?.millisecondsSinceEpoch);
          final prior=recent[fingerprint];
          if (prior!=null && prior!=snapshot && (history || item['initial']==true)) continue;
          recent.remove(fingerprint);
          recent[fingerprint]=snapshot;
          if (recent.length>256) recent.remove(recent.keys.first);
        }
        if (!history && !ready) {
          ready=true;
          yield const ChatEvent(ChatKind.connected,'已连接');
        }
        yield event;
      }
    }
    final bound=site is JdLive || tikBound;
    final delivery=Stopwatch()..start();
    var resumedAfterGap=false;
    await for (final page in pages) {
      checkReader();
      if (page['site']!=id.source || page['room']!=id.value) continue;
      final kind=page['kind'];
      final verify=kind=='verifyProgramme' && (site is JdLive || tikBound);
      if (!verify && !const {'waiting','chat','audience','ready'}.contains(kind)) continue;
      final view=page['view'];
      if (view is int && view<snapshot) continue;
      // Direct confirmations carry the programme number. A late listener
      // can also receive the shared page's already verified current state.
      final entry=kind=='ready' && page.containsKey('entered');
      if (entry && !PublicComment.confirmsDelivery(id.source,id.value,programme.occurrence,page)) continue;
      final show=page['broadcast'];
      if (show!=null && show!='' && programme.occurrence.isNotEmpty && show!=programme.occurrence) {
        throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
      }
      if (verify) {
        // This signal is never a row, heartbeat, audience change or proof
        // of connection. Ignore its stale view just like a late DOM event.
        if (view==snapshot) await confirm(snapshot);
        continue;
      }
      final newView=view is int && view>snapshot;
      final replacing=newView && snapshot!=0;
      if (entry && view is int && !replacing && (show==null || show=='') &&
          (snapshot==0 || !ready || verified.elapsed.inSeconds>=45)) {
        await confirm(view);
      }
      if (view is int && view>0) {
        if (replacing) {
          // The website replaced its chat list without closing the view.
          // A new programme must not write into the old file or overlay.
          await confirm(view);
          ready=false;
          waiting=false;
        }
        snapshot=view;
      }
      if (kind=='chat') {
        // TikTok can reuse a list and a presenter URL across broadcasts.
        // A quiet period can also cover a suspended background timer. Hold
        // the first unmarked batch until the programme has been checked.
        if (tikBound && (show==null || show=='') && verified.elapsed.inSeconds>=45 &&
            (sinceRows.elapsed.inSeconds>=45 || verified.elapsed.inMinutes>=3)) {
          await confirm(snapshot);
        }
        sinceRows.reset();
      }
      checkReader();
      for (final event in project(page,newView,replacing)) {
        // The reader may have paused inside a previous batch. Recheck
        // before releasing the next event, never simply because a public
        // chat was quiet. Each subscriber has its own suspension clock.
        if (resumedAfterGap) {
          resumedAfterGap=false;
          if (verified.elapsed.inSeconds>=45) await confirm(snapshot);
          checkReader();
        }
        if (bound) delivery.reset();
        yield event;
        checkReader();
        resumedAfterGap=bound && delivery.elapsedMilliseconds>=45000;
      }
    }
  }
}
