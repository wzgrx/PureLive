part of '../astra_presentation.dart';

/// The mode owns one transport across all five music pages. A page merely
/// observes it, so switching artists or opening a playlist never starts a copy.
class _MusicDeck extends ChangeNotifier {
  _MusicDeck(this.s):book=PlaylistBook(s.library) {
    _life=AppLifecycleListener(onHide:() {
      _saveTime();
      if (s.library.preference('enableBackgroundPlay')!=true) {
        if (playing) unawaited(session.toggle());
        if (busy || (started && session.stage==Stage.failed)) unawaited(stop());
      }
    });
  }
  final Services s;
  final PlaylistBook book;
  late final source=s.catalog.lookup('replay',Capability.replay) as OnDemandSource;
  SongCache? get cache=>source.audioCache;
  late final AppLifecycleListener _life;
  late final session=WatchSession(s.catalog,s.library,s.player,_changed,
    software:s.software,singleRoom:true,recordHistory:false,retireDecoder:_handoff(s).retire);
  bool get audio=>s.library.preference('musicAudioOnly')!=false;
  bool get playing=>session.stage==Stage.playing;
  bool get busy=>session.stage==Stage.resolving || session.stage==Stage.buffering;
  bool get showProgress=>s.library.preference('musicProgressLine')!=false;
  int _turn=0,_skipped=0;
  bool _dead=false,_pending=false;
  int _opened=-1;
  String? error;
  Decoder? _listening;
  StreamSubscription<void>? _end;
  Timer? _advance;
  Future<void>? _holding;
  bool get started=>_holding!=null;

  final clock=ValueNotifier((position:Duration.zero,length:Duration.zero));
  Timer? _timer;
  int _read=0,_savedSecond=-1;
  Duration _resume=Duration.zero,restartPosition=Duration.zero;
  RoomId? _item;
  bool _tried=false;
  static const _last='media.lastSong.v1';

  void resumeOnEntry() {
    if (_dead || _tried) return;
    _tried=true;
    if (started || book.current==null) return;
    if (s.library.preference('musicResumeOnOpen')!=true) return;
    final raw=s.library.preference(_last);
    final time=raw is Map && raw['song']==book.current?.id.value?raw['time']:null;
    unawaited(play(from:time is int && time>0 && time<604800000?
        Duration(milliseconds:time):Duration.zero));
  }

  void _saveTime() {
    if (_item==null || _item!=book.current?.id || s.library.preference('musicResumeOnOpen')!=true) return;
    final now=clock.value.position;
    if (now.inSeconds==_savedSecond || clock.value.length<=Duration.zero) return;
    try {
      s.library.setPreference(_last,{'song':_item!.value,'time':now.inMilliseconds});
      _savedSecond=now.inSeconds;
    } catch (_) { error='播放位置保存失败'; }
  }

  void _stopClock() {
    _timer?.cancel();
    _timer=null;
    _read++;
  }
  void _poll() {
    final player=session.active;
    if (_dead || !playing || player is! Timeline || _timer!=null) return;
    final ticket=++_read;
    final timeline=player as Timeline;
    bool valid()=>!_dead && _read==ticket && playing && identical(session.active,player);
    Future<void> tick() async {
      try {
        final stamp=await timeline.readPosition().timeout(const Duration(seconds:3));
        if (!valid()) return;
        if (stamp.length>Duration.zero && _resume>Duration.zero) {
          final start=_resume;
          _resume=Duration.zero;
          if (start+const Duration(seconds:3)<stamp.length) {
            await seek(start);
            return;
          }
        }
        clock.value=stamp;
        if ((stamp.position.inSeconds-_savedSecond).abs()>=10) _saveTime();
      } catch (_) {
        // A timeline may become available only after playback starts.
      } finally {
        if (valid()) _timer=Timer(const Duration(milliseconds:650),tick);
      }
    }
    _timer=Timer(Duration.zero,tick);
  }

  Future<void> seek(Duration stamp) async {
    final player=session.active,limit=clock.value.length;
    if (player is! Timeline || _dead) return;
    final target=stamp.isNegative?Duration.zero:limit>Duration.zero && stamp>limit?limit:stamp;
    _stopClock();
    _resume=Duration.zero;
    final ticket=_read;
    try {
      await (player as Timeline).seek(target).timeout(const Duration(seconds:4));
      if (_dead || ticket!=_read || !identical(player,session.active)) return;
      clock.value=(position:target,length:limit);
      _saveTime();
    } catch (_) {
      if (!_dead && ticket==_read) { error='进度调整失败'; changed(); }
    } finally {
      if (!_dead && ticket==_read) _poll();
    }
  }

  Future<void> play({bool skipFailure=false,Duration from=Duration.zero}) async {
    final chosen=book.current;
    if (_dead || chosen==null) return;
    final turn=++_turn;
    cache?.cancel();
    _stopClock();
    _savedSecond=-1;
    _resume=from;
    restartPosition=Duration.zero;
    _item=chosen.id;
    clock.value=(position:Duration.zero,length:Duration.zero);
    if (!skipFailure) _skipped=0;
    error=null;
    _advance?.cancel();
    _advance=null;
    _unlisten();
    final item=TrackId.convert(chosen,audio:audio);
    if (item==null) return;
    await (_holding??=_handoff(s).hold());
    if (_dead || turn!=_turn) return;
    await session.enter(item);
  }

  void _unlisten() {
    _listening=null;
    _end?.cancel().ignore();
    _end=null;
  }

  void _changed() {
    if (_dead) return;
    if (!_pending) {
      _pending=true;
      scheduleMicrotask(() {
        _pending=false;
        if (!_dead) _reconcile();
      });
    }
  }

  void _reconcile() {
    final decoder=session.active;
    final revision=_turn;
    if (!identical(decoder,_listening)) {
      _unlisten();
      _stopClock();
    }
    if (!playing) {
      _stopClock();
      if (session.stage==Stage.paused) _saveTime();
    }
    s.window.active(this,on:playing,auto:false,awake:!audio && s.library.preference('keepOn')!=false);
    if (playing && decoder!=null) {
      _poll();
      _skipped=0;
      error=null;
      if (_opened!=revision && book.current!=null) {
        _opened=revision;
        final data=session.info;
        final index=session.selected;
        if (data!=null && index>=0 && index<data.lines.length) {
          data.cacheAudio?.call(data.lines[index],()=>!_dead && _turn==revision &&
              session.active==decoder && (playing || session.stage==Stage.paused));
        }
        try { book.opened(book.current!); } catch (_) { error='最近播放保存失败'; }
      }
      if (_listening==null && decoder is MediaCompletion) {
        _listening=decoder;
        _end=(decoder as MediaCompletion).completed.listen((_) {
          if (!_dead && playing && _turn==revision && _listening==decoder) step(auto:true);
        },onError:(Object _) {
          if (!_dead && _turn==revision && _listening==decoder) {
            error='播放结束状态异常，请重试';
            changed();
          }
        });
      }
    } else if (session.stage==Stage.failed && _advance==null) {
      final issue=session.problem;
      error=issue?.description??'音轨暂时不可用';
      _skipped++;
      if (_skipped<math.min(5,book.queue.length) && issue?.kind!=Problem.login &&
          issue?.kind!=Problem.throttled) {
        _advance=Timer(const Duration(seconds:2),(){
          if (_dead || revision!=_turn || session.stage!=Stage.failed) return;
          step(failed:true);
        });
      }
    }
    notifyListeners();
  }

  void step({bool auto=false,bool previous=false,bool failed=false}) {
    if (!_dead && book.advance(automatic:auto,previous:previous)!=null) {
      unawaited(play(skipFailure:failed));
    }
  }
  void toggle() {
    if (_dead || busy) return;
    if (session.stage==Stage.paused || playing) {
      unawaited(session.toggle());
    } else {
      unawaited(play(from:restartPosition));
    }
  }
  Future<void> changeOutput() async {
    if (_dead) return;
    if (playing || busy) {
      unawaited(play(from:clock.value.position));
    } else if (started) {
      final from=clock.value.position;
      await stop();
      if (!_dead && !started) restartPosition=from;
    }
    changed();
  }
  void changed() { if (!_dead) notifyListeners(); }

  Future<void> stop() async {
    if (_dead) return;
    _saveTime();
    _stopClock();
    _item=null;
    restartPosition=Duration.zero;
    _turn++;
    cache?.cancel();
    _advance?.cancel();
    _advance=null;
    _unlisten();
    final held=_holding;
    _holding=null;
    s.window.active(this,on:false,auto:false,awake:false);
    try {
      await session.leave();
    } finally {
      if (held!=null) _handoff(s).resume();
    }
  }

  @override
  void dispose() {
    if (_dead) return;
    _saveTime();
    _dead=true;
    _stopClock();
    clock.dispose();
    _turn++;
    _life.dispose();
    cache?.cancel();
    _advance?.cancel();
    _unlisten();
    s.window.active(this,on:false,auto:false,awake:false);
    final held=_holding;
    _holding=null;
    unawaited(session.dispose().whenComplete((){
      if (held!=null) _handoff(s).resume();
    }));
    super.dispose();
  }
}
