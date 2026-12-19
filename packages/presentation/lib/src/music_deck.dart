part of '../astra_presentation.dart';

/// One queue and one decoder clock across every music page. Queue state is
/// independent of the same video's ordinary replay bookmark and playback rate.
class _MusicDeck extends ChangeNotifier {
  _MusicDeck(this.s):book=PlaylistBook(s.library) {
    final phase=WidgetsBinding.instance.lifecycleState;
    _hidden=phase==AppLifecycleState.hidden || phase==AppLifecycleState.paused;
    _life=AppLifecycleListener(onHide:(){
      _hidden=true;
      _saveTime();
      _checkBackground();
    },onShow:()=>_hidden=false);
    HardwareKeyboard.instance.addHandler(_mediaKey);
    book.onConflict=(){
      error='音乐资料已更新，请重新选择';
      scheduleMicrotask((){
        if (_dead) return;
        if (started && _item!=book.current?.id) unawaited(stop());
        changed();
      });
    };
  }
  final Services s;
  final PlaylistBook book;
  late final source=s.catalog.lookup('replay',Capability.replay) as OnDemandSource;
  SongCache? get cache=>source.audioCache;
  late final AppLifecycleListener _life;
  late final session=WatchSession(s.catalog,s.library,s.player,_changed,
    software:s.software,singleRoom:true,recordHistory:false,retireDecoder:_handoff(s).retire,
    musicStart:()=>_anchor,replayFinished:_finished);
  bool get audio=>s.library.preference('musicAudioOnly')!=false;
  bool get playing=>session.stage==Stage.playing && session.replay?.ended!=true;
  bool get busy=>session.stage==Stage.resolving || session.stage==Stage.buffering;
  bool get showProgress=>s.library.preference('musicProgressLine')!=false;
  bool get _background=>s.library.preference('enableBackgroundPlay')==true && !_unavailable;
  bool _hidden=false,_unavailable=false;
  int _handoffs=0;
  bool get _yielded=>_handoffs!=0;
  int _turn=0,_skipped=0;
  bool _dead=false,_pending=false;
  int _opened=-1,_attachedTurn=-1;
  String? error;
  Timer? _advance;
  Future<void>? _holding;
  bool get started=>_holding!=null;
  final clock=ValueNotifier((position:Duration.zero,length:Duration.zero));
  ReplayProgress? _bound;
  StreamSubscription<void>? _updates;
  int _savedSecond=-1;
  Duration _anchor=Duration.zero,restartPosition=Duration.zero;
  RoomId? _item;
  bool _tried=false;
  static const _last='media.lastSong.v1';

  void resumeOnEntry() {
    if (_dead || _tried || _yielded || _hidden) return;
    _tried=true;
    if (started || book.current==null || s.library.preference('musicResumeOnOpen')!=true) return;
    final raw=s.library.preference(_last);
    final time=raw is Map && raw['song']==book.current?.id.value?raw['time']:null;
    unawaited(play(from:time is int && time>0 && time<604800000?
        Duration(milliseconds:time):Duration.zero));
  }

  void _saveTime({bool complete=false}) {
    if (_item==null || _item!=book.current?.id || s.library.preference('musicResumeOnOpen')!=true) return;
    final now=complete?Duration.zero:_anchor;
    if (!complete && (now.inSeconds==_savedSecond || clock.value.length<=Duration.zero)) return;
    try {
      s.library.setPreference(_last,{'song':_item!.value,'time':now.inMilliseconds});
      _savedSecond=now.inSeconds;
    } catch (_) { error='播放位置保存失败'; }
  }

  void _detachClock() {
    _bound=null;
    _updates?.cancel().ignore();
    _updates=null;
    _nudge.clear();
    _reported=null;
  }
  void _observe() {
    final progress=session.replay;
    if (identical(progress,_bound)) return;
    _detachClock();
    if (progress==null || !started) return;
    final revision=_turn;
    _bound=progress;
    void sample() {
      if (_dead || revision!=_turn || !identical(progress,_bound) ||
          !identical(session.replay,progress) || progress.closed || _item!=book.current?.id) return;
      if (progress.length<=0 || progress.ended) return;
      final length=Duration(milliseconds:progress.length);
      clock.value=(position:Duration(milliseconds:progress.target),length:length);
      if (!progress.sampled) return;
      _anchor=Duration(milliseconds:progress.position);
      if (_savedSecond<0 || (_anchor.inSeconds-_savedSecond).abs()>=10) _saveTime();
      _syncPlayer();
    }
    _updates=progress.changes.listen((_)=>sample());
    sample();
  }

  Future<bool> seek(Duration stamp) async {
    final progress=session.replay;
    if (_dead || !started || _attachedTurn!=_turn || progress==null || progress.length<=0 || _item!=book.current?.id) return false;
    final turn=_turn;
    final moved=progress.seek(stamp.inMilliseconds);
    final request=progress.intent;
    final ok=await moved;
    if (_dead || turn!=_turn || !identical(progress,session.replay) ||
        request!=progress.intent || progress.closed) return false;
    if (!ok) {
      error='进度调整失败';
      changed();
      return false;
    }
    _anchor=Duration(milliseconds:progress.position);
    clock.value=(position:_anchor,length:Duration(milliseconds:progress.length));
    if (error=='进度调整失败') { error=null;changed(); }
    _saveTime();
    _syncPlayer(force:true);
    return true;
  }

  final _nudge=MusicSeekSteps();
  void nudge(int direction) {
    final progress=session.replay;
    if (_dead || progress==null || progress.length<=0 || _yielded) return;
    final ms=progress.target+_nudge.by(direction)*1000;
    unawaited(seek(Duration(milliseconds:ms)));
  }

  Future<void> play({bool skipFailure=false,Duration from=Duration.zero}) async {
    final chosen=book.current;
    if (_dead || _yielded || chosen==null || _hidden && !_background) return;
    final item=TrackId.convert(chosen,audio:audio);
    if (item==null) return;
    final turn=++_turn;
    if (!_hidden && !skipFailure) _unavailable=false;
    cache?.cancel();
    _detachClock();
    _savedSecond=-1;
    _anchor=from;
    restartPosition=Duration.zero;
    _item=chosen.id;
    clock.value=(position:from,length:Duration.zero);
    if (!skipFailure) _skipped=0;
    error=null;
    _advance?.cancel();
    _advance=null;
    await (_holding??=_handoff(s).hold());
    if (_dead || turn!=_turn || _yielded) return;
    if (_hidden && !_background) {
      await stop(remember:true);
      return;
    }
    _attachedTurn=turn;
    await session.enter(item);
  }

  void _changed() {
    if (_dead || _pending) return;
    _pending=true;
    scheduleMicrotask(() {
      _pending=false;
      if (!_dead) _reconcile();
    });
  }

  void _reconcile() {
    if (started && _attachedTurn!=_turn) return;
    final decoder=session.active;
    final revision=_turn;
    _observe();
    if (session.stage==Stage.paused) _saveTime();
    s.window.active(this,on:playing,auto:false,awake:!audio && s.library.preference('keepOn')!=false);
    if (playing && decoder!=null && started) {
      _skipped=0;
      error=null;
      if (_opened!=revision && book.current!=null && book.current!.id==_item) {
        _opened=revision;
        final data=session.info;
        final index=session.selected;
        if (data!=null && index>=0 && index<data.lines.length) {
          data.cacheAudio?.call(data.lines[index],()=>!_dead && _turn==revision &&
              session.active==decoder && (playing || session.stage==Stage.paused));
        }
        try { book.opened(book.current!); } catch (_) { error='最近播放保存失败'; }
      }
    } else if (started && session.stage==Stage.failed && _advance==null) {
      final issue=session.problem;
      error=issue?.description??'音轨暂时不可用';
      _skipped++;
      if (_skipped<math.min(5,book.queue.length) && issue?.kind!=Problem.login &&
          issue?.kind!=Problem.throttled) {
        _advance=Timer(const Duration(seconds:2),(){
          if (_dead || revision!=_turn || session.stage!=Stage.failed || _hidden && !_background) return;
          step(failed:true);
        });
      }
    }
    _syncPlayer(force:true);
    if (_hidden && !_background && playing) _checkBackground();
    notifyListeners();
  }

  void _finished(Decoder owner) {
    if (_dead || !started || _attachedTurn!=_turn || _item!=book.current?.id || !identical(session.active,owner)) return;
    _anchor=Duration.zero;
    _saveTime(complete:true);
    final progress=session.replay;
    if (progress!=null && progress.length>0) {
      final duration=Duration(milliseconds:progress.length);
      clock.value=(position:duration,length:duration);
    }
    if (!session.canAutoAdvance || _yielded || _hidden && !_background) {
      _changed();
      return;
    }
    if (book.mode==MusicOrder.repeatOne && progress!=null && progress.length>0) {
      unawaited(_restart(progress));
    } else {
      step(auto:true);
    }
  }

  Future<void> _restart(ReplayProgress progress) async {
    final revision=_turn;
    final ok=await seek(Duration.zero);
    if (_dead || revision!=_turn || !identical(session.replay,progress) || progress.seeking) return;
    if (!ok && progress.ended && session.canAutoAdvance) {
      await play();
    } else {
      _changed();
    }
  }

  Future<void> _previousFromStart() async {
    final turn=_turn;
    final paused=session.stage==Stage.paused;
    if (await seek(Duration.zero) && !_dead && turn==_turn && paused && session.stage==Stage.paused) {
      await session.toggle();
    }
  }

  void step({bool auto=false,bool previous=false,bool failed=false}) {
    if (_dead || _yielded || _hidden && !_background) return;
    if (previous && started && (session.replay?.target??0)>5000 && !busy) {
      unawaited(_previousFromStart());
      return;
    }
    try {
      if (book.advance(automatic:auto,previous:previous)!=null) unawaited(play(skipFailure:failed));
    } catch (_) {
      error='保存播放队列失败';
      changed();
    }
  }

  void toggle() {
    if (_dead || _yielded || busy) return;
    if (session.replay?.ended==true || !started) {
      unawaited(play(from:restartPosition));
    } else if (session.stage==Stage.paused || playing) {
      unawaited(session.toggle());
    } else {
      unawaited(play(from:_anchor));
    }
  }
  Future<void> changeOutput() async {
    if (_dead) return;
    if (playing || busy) {
      unawaited(play(from:_anchor));
    } else if (started) {
      await stop(remember:true);
    }
    changed();
  }

  bool _mediaKey(KeyEvent event) {
    if (_dead || _yielded || event is KeyUpEvent || book.current==null) return false;
    if (!started && event.logicalKey!=LogicalKeyboardKey.mediaPlay &&
        event.logicalKey!=LogicalKeyboardKey.mediaPlayPause) return false;
    final key=event.logicalKey;
    if (key==LogicalKeyboardKey.mediaFastForward || key==LogicalKeyboardKey.mediaRewind) {
      nudge(key==LogicalKeyboardKey.mediaFastForward?1:-1);
      return true;
    }
    if (event is! KeyDownEvent) return false;
    switch(key) {
      case LogicalKeyboardKey.mediaPlayPause:toggle();
      case LogicalKeyboardKey.mediaPlay:if (!playing) toggle();
      case LogicalKeyboardKey.mediaPause:if (playing) toggle();
      case LogicalKeyboardKey.mediaStop:unawaited(stop(remember:true));
      case LogicalKeyboardKey.mediaTrackPrevious:step(previous:true);
      case LogicalKeyboardKey.mediaTrackNext:step();
      default:return false;
    }
    return true;
  }

  void _checkBackground() {
    if (_dead || _background || !started) return;
    if (playing) {
      unawaited(session.toggle());
    } else if (busy || session.stage==Stage.failed) {
      unawaited(stop(remember:true));
    }
  }

  SystemTrack? _reported;
  void _syncPlayer({bool force=false}) {
    final host=s.window;
    if (_dead || host is! PhonePlayback) return;
    final decoder=session.active,track=book.current;
    if (busy) {
      if (started && track!=null && !_yielded && _background && _item==track.id) {
        final revision=_turn;
        host.playback(this,null,waiting:true,waitingFor:revision,background:true,systemPip:false,
          mixing:s.library.preference('allowAudioMixing')==true,
          media:systemMediaFor(track,'哔哩哔哩'),control:(event) {
            if (_dead || _turn!=revision || !started || _yielded) return;
            if (event==TransportAction.stop || event==TransportAction.removed ||
                event==TransportAction.pause || event==TransportAction.interrupt ||
                event==TransportAction.unavailable && _hidden) {
              unawaited(stop(remember:true));
            }
          });
      }
      return;
    }
    if (!started || decoder==null || track==null || _item!=track.id ||
        !(session.stage==Stage.playing || session.stage==Stage.paused)) {
      host.playback(this,null);
      _reported=null;
      return;
    }
    final stamp=clock.value;
    final previous=_reported;
    final SystemTrack state=(positionMs:stamp.position.inMilliseconds,lengthMs:stamp.length.inMilliseconds,
        rate:1.0,music:true,previous:true,next:true);
    // System players advance their own display between checkpoints. Re-send
    // immediately on a seek, track change or pause, otherwise only every 10 s.
    if (!force && previous!=null && previous.lengthMs==state.lengthMs &&
        (previous.positionMs-state.positionMs).abs()<10000) return;
    _reported=state;
    final turn=_turn;
    bool current()=>!_dead && turn==_turn && started && !_yielded &&
        identical(decoder,session.active) && track.id==book.current?.id;
    host.playback(this,decoder,playing:playing,systemPip:false,background:_background,
      mixing:s.library.preference('allowAudioMixing')==true,
      media:systemMediaFor(track,'哔哩哔哩'),track:state,
      skip:(direction){ if (current()) step(previous:direction<0); },
      seek:(target){ if (current()) unawaited(seek(target)); },
      control:(event){
        if (!current()) return;
        switch(event) {
          case TransportAction.play:if (!playing) toggle();
          case TransportAction.pause:session.pauseFromSystem();
          case TransportAction.interrupt:session.pauseFromSystem(temporary:playing);
          case TransportAction.resume:
            if ((!_hidden || _background) && !_yielded) {
              session.resumeAfterInterruption();
            } else {
              session.pauseFromSystem();
            }
          case TransportAction.stop:
          case TransportAction.removed:unawaited(stop(remember:true));
          case TransportAction.mute:
          case TransportAction.unmute:return;
          case TransportAction.unavailable:
            _unavailable=true;
            error='后台播放暂不可用，离开应用时将暂停';
            if (_hidden) _checkBackground();
            changed();
        }
      });
  }

  void reloadLibrary() {
    if (_dead) return;
    final refreshed=book.reload();
    if (started && _item!=book.current?.id) {
      unawaited(stop());
    } else if (started) {
      // The host may have restored background playback or audio mixing
      // without changing any of the queue data.
      _syncPlayer(force:true);
      if (_hidden) _checkBackground();
    }
    if (refreshed) scheduleMicrotask(changed);
  }
  void changed() { if (!_dead) notifyListeners(); }

  void _detachPlayer() {
    final host=s.window;
    if (host is PhonePlayback) host.playback(this,null);
    s.window.active(this,on:false,auto:false,awake:false);
  }

  Future<void> yieldToRoom() async {
    if (_dead) return;
    _handoffs++;
    if (started) await stop(remember:true);
  }
  void returnFromRoom() {
    if (!_dead && _handoffs>0) _handoffs--;
  }

  Future<void> stop({bool remember=false}) async {
    if (_dead) return;
    _saveTime();
    _detachClock();
    restartPosition=remember && _item!=null && _item==book.current?.id?_anchor:Duration.zero;
    if (!remember || _item!=book.current?.id) {
      clock.value=(position:Duration.zero,length:Duration.zero);
      _anchor=Duration.zero;
    }
    _item=null;
    _attachedTurn=-1;
    _turn++;
    cache?.cancel();
    _advance?.cancel();
    _advance=null;
    final held=_holding;
    _holding=null;
    _detachPlayer();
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
    _detachClock();
    HardwareKeyboard.instance.removeHandler(_mediaKey);
    clock.dispose();
    _turn++;
    _life.dispose();
    cache?.cancel();
    _advance?.cancel();
    _detachPlayer();
    final held=_holding;
    _holding=null;
    unawaited(session.dispose().whenComplete((){
      if (held!=null) _handoff(s).resume();
    }));
    super.dispose();
  }
}
