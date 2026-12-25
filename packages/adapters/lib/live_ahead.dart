part of 'playlist_relay.dart';

typedef _PlaybackDemand=({Uri uri,_PlaybackTrack? track,int? version,int? number});

/// Wait for the chosen variant to refresh after probing a master. A fixed
/// media playlist can begin on its first real segment request, before
/// short windows roll past the decoder. Never prefetch on a manifest alone.
final class _LiveAhead {
  _LiveAhead(this.owner);
  final _LocalHls owner;
  static const parallelism=3;
  final _tracks=<Uri,_PlaybackTrack>{};
  final _demand=<Uri,int>{};
  bool suspended=false;
  bool get stopped=>suspended || owner._closed;
  int get running=>_tracks.values.fold<int>(0,(n,track)=>n+track.inFlight);

  String serve(Uri key,Uri source,String raw,String rewritten) {
    if (owner._closed) return rewritten;
    final page=_AheadPage.parse(raw,source,owner._accepts);
    if (page==null) {
      _tracks.remove(key)?.clear();
      return rewritten;
    }
    var track=_tracks.remove(key);
    if (track==null) {
      if (_tracks.length>=12) {
        final oldest=_tracks.keys.where((k)=>!_tracks[k]!.selected).firstOrNull;
        if (oldest==null) return rewritten;
        _tracks.remove(oldest)?.clear();
      }
      track=_PlaybackTrack(this);
    }
    _tracks[key]=track;
    return track.serve(source,page,rewritten);
  }

  _PlaybackTrack? _only(Uri part) {
    _PlaybackTrack? match;
    for (final track in _tracks.values) {
      if (!track.contains(part)) continue;
      if (match!=null) return null;
      match=track;
    }
    return match;
  }

  _PlaybackDemand request(Uri uri) {
    _demand.update(uri,(n)=>n+1,ifAbsent:()=>1);
    final track=stopped?null:_only(uri);
    return (uri:uri,track:track,version:track?._epoch,number:track?._numbers[uri]);
  }

  void release(_PlaybackDemand demand,{required bool delivered}) {
    final uri=demand.uri,track=demand.track;
    final count=_demand[uri]??0;
    if (count<=1) {
      _demand.remove(uri);
    } else {
      _demand[uri]=count-1;
    }
    if (!stopped && track!=null && track._epoch==demand.version &&
        track._numbers[uri]==demand.number && identical(_only(uri),track)) {
      track.release(uri,delivered:delivered);
    }
  }

  void fill() {
    if (stopped) return;
    // Prefer tracks with fewer outstanding reads. Whichever
    // manifest happened to arrive first must not permanently starve audio.
    final eligible=_tracks.values.where((t)=>t.selected && !t._idle).toList();
    if (eligible.isEmpty) return;
    while (running<parallelism && _AheadRead.available) {
      eligible.sort((a,b) {
        final busy=a.inFlight.compareTo(b.inFlight);
        return busy!=0?busy:a._reads.length.compareTo(b._reads.length);
      });
      if (!eligible.any((track)=>track._startOne())) return;
    }
  }

  void pause(bool value) {
    if (value==suspended) return;
    suspended=value;
    if (value) {
      for (final track in _tracks.values) { track.stop(); }
    }
  }

  void close() {
    for (final track in _tracks.values) { track.clear(); }
    _tracks.clear();
    _demand.clear();
  }
}

final class _PlaybackTrack {
  _PlaybackTrack(this.session);
  final _LiveAhead session;
  static const _window=12;
  final _pieces=<int,_AheadItem>{};
  final _numbers=<Uri,int>{};
  final _reads=<int,_AheadRead>{};
  final _failed=<int>{};
  _AheadPage? _latest;
  Uri? _source;
  int? _next;
  Timer? _timer;
  _AheadRead? _poll;
  int _playerLast=-1;
  int _foregroundRefreshes=0;
  ({String text,Stopwatch age})? _ready;
  final _quiet=Stopwatch();
  int _missed=0,_epoch=0;
  bool _active=false;

  int get inFlight=>_reads.values.where((entry)=>entry.running).length;
  bool get selected=>_active && !session.stopped;
  bool contains(Uri uri)=>_numbers.containsKey(uri);
  bool get _serving=>session._demand.keys.any(contains);
  bool get _idle=>_quiet.isRunning &&
      _quiet.elapsedMilliseconds>max(6000,(_latest?.duration??2)*3000);

  void stop() {
    _epoch++;
    _active=false;
    _ready=null;
    _quiet..stop()..reset();
    _timer?.cancel();
    _timer=null;
    _poll?.cancel();
    _poll=null;
    _next=null;
    _missed=0;
    for (final task in _reads.values) { task.cancel(); }
    _reads.clear();
    _failed.clear();
  }

  void clear() {
    stop();
    _pieces.clear();
    _numbers.clear();
    _source=null;
    _latest=null;
  }

  void _forget(int seq) {
    final removed=_pieces.remove(seq);
    if (removed!=null && _numbers[removed.uri]==seq) _numbers.remove(removed.uri);
    _reads.remove(seq)?.cancel();
    _failed.remove(seq);
  }

  void _merge(_AheadPage page) {
    final prior=_latest;
    if (prior!=null && !page.joins(prior)) clear();
    final floor=page.first-_window;
    for (final n in _pieces.keys.toList()) {
      // A poll may roll past a segment while the player is reading it.
      // Retain its sequence until delivery and let pending reads finish.
      final serving=session._demand.containsKey(_pieces[n]!.uri);
      if (serving) continue;
      if (n<floor || n<page.first && (!page.plain || prior?.plain!=true ||
          _reads[n]?.running!=true && _reads[n]?.cached==null)) _forget(n);
    }
    for (final (index,part) in page.items.indexed) {
      final seq=page.first+index;
      final old=_numbers[part.uri];
      if (old!=null && old!=seq) _forget(old);
      if (_pieces[seq]?.uri!=part.uri) _forget(seq);
      _pieces[seq]=part;
      _numbers[part.uri]=seq;
    }
    _latest=page;
  }

  String serve(Uri source,_AheadPage page,String text) {
    // A player refresh takes priority over a background poll that
    // lost the race, including when playback renews its upstream address.
    _poll?.cancel();
    _poll=null;
    _timer?.cancel();
    _ready=null;
    if (_idle && !_serving) stop();
    _merge(page);
    _source=source;
    _playerLast=page.last;
    if (session.stopped || _next==null) return text;
    _activate();
    if (session.owner.store!=null || !page.plain) return text;
    return _extend(page,text);
  }

  void _activate() {
    _active=true;
    _missed=0;
    _schedule();
    session.fill();
  }

  String _extend(_AheadPage page,String text) {
    final floor=max(_retainFrom(_next!),page.first-_window);
    var at=page.first;
    while (at>floor && _pieces.containsKey(at-1) && _reads[at-1]?.cached!=null) {
      at--;
    }
    if (at==page.first) return text;
    final seq=RegExp(r'^#EXT-X-MEDIA-SEQUENCE:\s*\d+\s*$',multiLine:true).firstMatch(text);
    final first=RegExp(r'^#(?:EXTINF|EXT-X-PROGRAM-DATE-TIME):',multiLine:true).firstMatch(text);
    if (seq==null || first==null || seq.end>=first.start) return text;
    final extra=StringBuffer();
    for (var n=at;n<page.first;n++) {
      final part=_pieces[n]!;
      if (part.date.isNotEmpty) extra.writeln('#EXT-X-PROGRAM-DATE-TIME:'+part.date);
      extra.writeln('#EXTINF:'+(part.ms/1000).toStringAsFixed(3)+',');
      extra.writeln(session.owner._alias(part.uri, reuseMedia: true,
          fallback:session.owner._segmentSuffix(page.init!=null)));
    }
    return text.replaceRange(first.start,first.start,extra.toString())
        .replaceRange(seq.start,seq.end,'#EXT-X-MEDIA-SEQUENCE:'+at.toString());
  }

  Future<_Piece?> take(Uri uri,_ProgressiveRead forward) async {
    final seq=_numbers[uri];
    final next=_next;
    if (selected && _sequential && seq!=null && next!=null && seq>next) {
      // A forward jump may leave a speculative download between two real
      // player requests. Stop it before opening the new upstream connection.
      for (var n=next;n<seq;n++) {
        if (!_requested(n)) {
          _next=seq;
          _retireUnused(seq);
          break;
        }
      }
    }
    final download=_reads[seq];
    if (seq==null || download==null) return null;
    // A player joining a prefetched read never opens another upstream
    // request. Advance lookahead now, before waiting for the whole body.
    if (selected && _sequential) {
      download.join(forward);
      _consumeFixed(seq);
    }
    // A fixed rendition is already the player's choice. Reuse its original
    // deadline even before headers arrive. A second connection would repeat
    // the slow handshake. Only a multi-rendition probe may be speculative.
    final result=_sequential || session.owner.guest!=null ? await download.result :
        await download.result.timeout(const Duration(milliseconds:1200),onTimeout:(){
          // Keep the original eight-second deadline once bytes are flowing.
          // Restarting a slow transfer here competes with the next segments.
          return download.hasPayload ? download.result : null;
        });
    if (session.stopped || !identical(_reads[seq],download)) return null;
    if (result==null) {
      _failed.add(seq);
      _reads.remove(seq)?.cancel();
    }
    return result;
  }

  void beginFixedRead(_PlaybackDemand demand) {
    // A top-level media playlist has no other rendition to probe. The
    // request may have outlived a pause, refresh or a change of programme.
    final seq=demand.number;
    if (session.stopped || _epoch!=demand.version || seq==null ||
        _numbers[demand.uri]!=seq || _source!=session.owner._master) return;
    _consumeFixed(seq);
  }

  bool get _sequential=>_source==session.owner._master && session.owner.guest==null;

  void _consumeFixed(int seq) {
    _quiet..reset()..start();
    _missed=0;
    if (_active) {
      if (_sequential) session.fill();
      return;
    }
    // _demand already owns this segment. Fill only its successors.
    _next=seq;
    _activate();
  }

  // A decoder can have several pending requests across a reload. Keep
  // one batch of completed reads, still inside the shared memory limit.
  int _retainFrom(int next) => session.owner.guest==null?next:next-_LiveAhead.parallelism;

  bool _requested(int n)=>session._demand.containsKey(_pieces[n]?.uri);

  void _retireUnused(int next) {
    final floor=_retainFrom(next);
    for (final n in _reads.keys.where((n)=>n<floor && !_requested(n)).toList()) {
      _reads.remove(n)?.cancel();
    }
  }

  void release(Uri uri,{required bool delivered}) {
    final seq=_numbers[uri];
    if (seq==null || session.stopped) return;
    if (delivered && (_next==null || seq>=_next!)) {
      _next=seq+1;
      _missed=0;
      _quiet..reset()..start();
    }
    // Completion order differs from request order. Keep every body with
    // a live consumer, then reclaim it when the last consumer disconnects.
    final next=_next;
    if (next!=null) _retireUnused(next);
    if (_active && (delivered || next!=null && seq<next)) session.fill();
  }

  bool _startOne() {
    final next=_next;
    if (!selected || next==null || _idle || _reads.length>=_window) return false;
    // A decoder can request N+1 before it drains N's loopback response.
    // Completed bodies still being served do not use an upstream slot.
    // Skip those for scheduling only. Delivery still advances _next.
    var first=next;
    var end=next+_window;
    if (_sequential) {
      // Two outstanding player reads already occupy the fixed stream's
      // upstream budget. Do not add another one just because of a jump.
      var busy=0;
      for (final uri in session._demand.keys) {
        final n=_numbers[uri];
        if (n!=null && _reads[n]?.cached==null && ++busy>=2) return false;
      }
      while (first<end && _requested(first) && _reads[first]?.cached!=null) {
        first++;
      }
      // At most one speculative successor beyond the current download.
      end=min(end,first+(_requested(first)?2:1));
    }
    for (int n=first;n<end;n++) {
      final part=_pieces[n];
      if (part==null) break;
      if (_failed.contains(n) || _reads.containsKey(n) || session._demand.containsKey(part.uri)) continue;
      late final _AheadRead job;
      final index=n;
      job=_AheadRead(part.uri,false,(){
        if (!identical(_reads[index],job)) return;
        if (job.cached==null) {
          _reads.remove(index);
          _failed.add(index);
          return;
        }
        session.fill();
      });
      _reads[n]=job;
      job.start(session.owner);
      return true;
    }
    return false;
  }

  void _schedule() {
    _timer?.cancel();
    if (!selected || _latest==null) return;
    _timer=Timer(Duration(milliseconds:(_latest!.duration*500).clamp(900,6000).toInt()),
        ()=>unawaited(_pollNow()));
  }

  // A fixed, unbound root has no refresh cursor, paired audio or rewind
  // index to update. Its overlapping poll can satisfy one player reload.
  bool get canShareRefresh=>session.owner.guest!=null || _sequential &&
      session.owner.refresh==null && session.owner.store==null;

  // Only share a successful, overlapping poll for the same fixed playlist.
  // A miss falls through to an authoritative request with its own status.
  Future<String?> takeRefresh() async {
    if (!selected || _idle) return null;
    final pending=_poll;
    if (_ready==null && pending!=null) await pending.result;
    final ready=_ready;
    _ready=null;
    if (!selected || _idle || ready==null || ready.age.elapsedMilliseconds>=1000) return null;
    return ready.text;
  }

  Future<void> _pollNow() async {
    final source=_source;
    if (!selected || source==null) return;
    if (_foregroundRefreshes>0) {
      _schedule();
      return;
    }
    if (_idle || ++_missed>3) {
      // The player may still be waiting for an in-flight segment. Suspend
      // polling without cancelling that read or resetting its own deadline.
      if (_serving) {
        _schedule();
      } else {
        stop();
      }
      return;
    }
    if (!_AheadRead.mayPoll) { _schedule();return; }
    final task=_poll=_AheadRead(source,true,(){});
    task.start(session.owner);
    try {
      final result=await task.result;
      if (!identical(_poll,task) || !selected || result==null) return;
      final text=utf8.decode(result.bytes);
      final page=_AheadPage.parse(text,source,session.owner._accepts);
      final latest=_latest;
      // A background request can extend the known tail, never switch to
      // another programme or invalidate an outstanding player request.
      if (page==null || latest==null || !page.joins(latest)) return;
      _merge(page);
      // Do not spend a reload on a stale live edge. TwitCasting also
      // retains its short-window behaviour for unchanged playlists.
      if (canShareRefresh && (session.owner.guest!=null || page.last>_playerLast)) {
        _ready=(text:text,age:Stopwatch()..start());
      }
      session.fill();
    } on FormatException {
      // Leave recovery to the player's authoritative manifest request.
    } finally {
      task.cancel();
      if (identical(_poll,task)) {
        _poll=null;
        _schedule();
      }
    }
  }
}
