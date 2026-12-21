part of '../astra_presentation.dart';

// One monotonic admission clock covers the session buffer, asynchronous
// stream delivery, pre-layout queue and lane reservation. Viewports may be
// created after a packet was sent. Animation still uses the ticker alone.
final class _ChatPaint {
  _ChatPaint(this.event,this.tint,{Duration queuedFor=Duration.zero})
      :arrival=clock.elapsed-(queuedFor.isNegative?Duration.zero:queuedFor);
  static final clock=Stopwatch()..start();
  final ChatEvent event;
  final Color? tint;
  final Duration arrival;
  bool get priority=>event.kind==ChatKind.local || event.kind==ChatKind.highlight ||
      event.kind==ChatKind.gift && event.gift?.tier==GiftTier.premium;
  Duration get lifetime=>priority?flightQueueLifetime*2:flightQueueLifetime;
}
/// Both display surfaces use the same gift wording, name visibility and
/// image-free fallback. No room address or message metadata is forwarded.
(String,String)? _flightWords(BuildContext context,_ChatPaint data,
    {required bool plain,required bool showNames,required String? streamer}) {
  final event=data.event,mark=data.tint;
  final gift=event.kind==ChatKind.gift?event.gift:null;
  final raw = plain ? event.withoutPictures.trim() : event.text;
  if (raw.isEmpty) return null;
  var prefix=mark==null?'':'★ ';
  var message=raw;
  if (gift!=null) {
    final sender=showNames?event.author.trim():'';
    final name=sender.isEmpty?'':_FlightText.single(sender.characters.take(48).toString());
    prefix=name.isEmpty?'':name+' ';
    message=_giftSentence(context,event,raw,streamer,showNames);
    if (gift.count>0 && (gift.count>1 || raw.startsWith('送出 ')) &&
        !raw.contains('×') && !raw.contains('x'+gift.count.toString())) {
      message+=' ×'+gift.count.toString();
    }
  }
  return (prefix,message);
}

typedef _PaintedMessage = ({_FlightText painter,ChatEvent event});

const _moveMode=1,_upperMode=2,_lowerMode=4,_prizeMode=8,_localMode=16;

final class _FlightTicket {
  _FlightTicket(this.data,this.deadline,this.remaining);
  final _ChatPaint data;
  final Duration deadline;
  int remaining;
}

/// Incoming packets, video playback and screen refresh run on separate clocks.
/// Only a delivered presentation tick changes the layout clock.
final class _FlightCanvas extends StatefulWidget {
  const _FlightCanvas({
    this.systemPip=false,this.headerClearance=0,this.captionTop,
    super.key, this.streamer, this.showNames=true, this.showGifts=true, this.localWhenPaused=false, this.transcript, this.giftClearance=EdgeInsets.zero, this.family, this.opacityOverride, this.previewArea, required this.input, required this.covers, required this.size, required this.speed,
    required this.running, required this.areaLimit, required this.preferences, required this.floating,
  });
  final String? family,streamer;
  final bool showNames,showGifts,localWhenPaused;
  final EdgeInsets giftClearance;
  final double headerClearance;
  final double? captionTop;
  final Rect? transcript;
  final Stream<_ChatPaint> input;
  final double size,speed,areaLimit;
  final double? opacityOverride,previewArea;
  final bool running,floating,systemPip;
  final Library preferences;
  final Covers covers;
  @override
  State<_FlightCanvas> createState() => _FlightCanvasState();
}

class _FlightCanvasState extends State<_FlightCanvas>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _prints=_FlightPrints();
  // A queued clip can lose its last lease before its loader starts. In
  // that case its completion never fires; the observer must not retain it.
  final _pausedPosters=Expando<bool>();
  final _pendingPins=Expando<bool>();
  late final _model = _FlightModel(() => _emitClock.elapsed);
  late final ticker = createTicker(_tick);
  late StreamSubscription<_ChatPaint> _sub;
  Duration? _previous;
  Timer? _idle;
  // Muting a ticker preserves its elapsed time. Keep this true until the
  // first actual step even after the timer has already requested a frame.
  bool _sleeping=false;
  bool _foreground = true, _visible = true;
  // Only the OS-owned picture can remain visible after the application
  // hides. Desktop mini windows and in-app docked players use the same
  // compact look but must not consume the hidden interval on resume.
  bool get _drawable=>(_foreground || widget.systemPip) && _visible;
  bool get _running=>widget.running && _drawable;
  bool get _localOnly=>!widget.running && widget.localWhenPaused && _drawable;
  bool get _parked=>_model.lanes.allHeld && _model.lanes.waitingCount==0 &&
      _model._fixed.isEmpty && _incoming.isEmpty && _urgent.isEmpty && _local.isEmpty;
  bool get _animate=>_running?_busy && !_parked:_localOnly && (_local.isNotEmpty || _model.localWork);
  late FlightCadence _cadence;
  int get _fps=>_cadence.fps;
  double _displayRate = 60;
  double _pipFont = 12, _pipSpeed = 90, _strokeWidth = 1.5;
  bool _scalePip = true;
  int? _tint;
  Duration _spacing = Duration.zero;
  Stopwatch get _emitClock=>_ChatPaint.clock;
  Duration _nextMessage = Duration.zero;
  int _paintAge=0;
  int _lastPeriod=0;
  bool _repeated=false;
  int _rateFrames=0;
  double _opacity = 1;
  FontWeight _weight = FontWeight.w500;
  bool _outline = true, _plain = false, _motion = true;
  bool _scroll = true,_top = false,_bottom = false;
  int _fixedSeconds = 6;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PaintingBinding.instance.systemFonts.addListener(_prints.clear);
    final state=WidgetsBinding.instance.lifecycleState;
    _foreground=state==null || state==AppLifecycleState.resumed || state==AppLifecycleState.inactive;
    _configure();
    _sub = widget.input.listen(_receive);
  }

  // Size, speed, frame rate and the remote count affect future admissions.
  // Keep the current positions, measured glyphs and waiting order when the
  // user only changes these controls.
  Object get _layoutRules=>(_opacity,_plain,_model.portion,
      _model.compact,_model.reserveTop,_model.reserveBottom);
  void configure() {
    final before=_layoutRules,reverse=_model.reverse;
    _configure();
    if (_layoutRules!=before) {
      _resetFlights();
      return;
    }
    final turn=reverse!=_model.reverse;
    final disable=(!_top?_upperMode:0)|(!_bottom?_lowerMode:0)|(!_scroll||turn?_moveMode:0);
    if (disable!=0) {
      for (final queue in [_incoming,_urgent]) {
        queue.removeWhere((entry) {
          if (entry.data.event.kind==ChatKind.gift) return false;
          entry.remaining&=~disable;
          return entry.remaining==0;
        });
      }
      _model.updateModes(upper:_top,lower:_bottom,moving:_scroll,flip:turn);
    }
    _sync();
  }

  int _frameLimit=60;
  void _applyCadence() {
    _cadence=FlightCadence(_displayRate,_frameLimit);
    _lastPeriod=0;
    _repeated=false;
  }

  void _readFrameLimit() {
    final group=widget.floating?'pipDanmaku':'danmaku';
    Object read(String key)=>preferenceRules[key]!.normalize(widget.preferences.preference(key));
    _frameLimit=FlightCadence.limit(compact:widget.floating,
        automatic:read(group+'AutoFps')==true,configured:read(group+'Fps') as int,
        mode:read('refreshRateMode') as String);
    _applyCadence();
  }

  void _configure() {
    Object option(String name) => preferenceRules[name]!.normalize(widget.preferences.preference(name));
    Object visual(String name) => option((widget.floating ? 'pipDanmaku' : 'danmaku') + name);
    _readFrameLimit();
    _weight = FontWeight.values[((visual('FontWeight') as int) ~/ 100 - 1).clamp(0,8)];
    _opacity = widget.opacityOverride??(visual('Opacity') as num).toDouble();
    _strokeWidth = (option('danmakuFontBorder') as num).toDouble();
    _nextMessage = Duration.zero;
    _tint = null;
    if (widget.floating) {
      _spacing = Duration(milliseconds:((visual('EmitInterval') as num)*1000).round());
      _pipFont = (visual('FontSize') as num).toDouble();
      _pipSpeed = (visual('Speed') as num).toDouble();
      _scalePip = visual('AutoScale') == true;
      if (visual('UseOriginalColor') == false) _tint = visual('Color') as int;
    }
    _plain = option(widget.floating ? 'pipDanmaNoEmojiMode' : 'noEmojiMode') == true;
    _outline = option('enableDanmakuStroke') == true;
    _scroll = option('danmakuScrollEnabled') == true;
    _top = option('danmakuTopEnabled') == true;
    _bottom = option('danmakuBottomEnabled') == true;
    _fixedSeconds = option('danmakuFixedSeconds') as int;
    _prints.resize(visual('MaxVisibleCount') as int);
    _model
      ..transcript=widget.transcript
      ..headerClearance=widget.headerClearance
      ..captionTop=widget.captionTop
      ..giftClearance=widget.giftClearance
      ..portion = widget.previewArea??math.min(widget.areaLimit,(visual('Area') as num).toDouble())
      ..maximum = visual('MaxVisibleCount') as int
      ..preview = widget.previewArea!=null
      ..movingEnabled = _scroll
      ..rowHint = math.max(14.0,(widget.floating?_pipFont:widget.size)*1.45)
      ..compact = widget.floating
      ..reserveTop = widget.floating || widget.previewArea!=null ? 0 : (option('danmakuTopArea') as num).toDouble()
      ..reserveBottom = widget.floating || widget.previewArea!=null ? 0 : (option('danmakuBottomArea') as num).toDouble()
      ..reverse = option('danmakuReverse') == true;
  }

  @override
  void didUpdateWidget(_FlightCanvas old) {
    super.didUpdateWidget(old);
    _model.headerClearance=widget.headerClearance;
    _model.captionTop=widget.captionTop;
    _model.giftClearance=widget.giftClearance;
    _model.transcript=widget.transcript;
    _model.rowHint=math.max(14.0,(widget.floating?_pipFont:widget.size)*1.45);
    final changedInput=old.input!=widget.input;
    final changedLayout=old.floating!=widget.floating || old.areaLimit!=widget.areaLimit ||
        old.opacityOverride!=widget.opacityOverride || old.previewArea!=widget.previewArea;
    if (changedInput) unawaited(_sub.cancel());
    if (changedLayout) _configure();
    if (changedInput || changedLayout || old.family!=widget.family || old.covers!=widget.covers) {
      _resetFlights();
      if (changedInput) _sub=widget.input.listen(_receive);
      return;
    }
    if (old.showNames && !widget.showNames || old.showGifts && !widget.showGifts) {
      refilter((event)=>event.kind==ChatKind.gift);
    }
    if (old.running!=widget.running || old.systemPip!=widget.systemPip ||
        old.localWhenPaused!=widget.localWhenPaused) {
      // A local message can keep the ticker active across both playback
      // states. Never apply an old partial frame to the new clock.
      _previous=null;
      _lastPeriod=_paintAge=0;
      _repeated=false;
      _sync();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wasVisible=_visible;
    _visible = TickerMode.valuesOf(context).enabled;
    final hz = View.of(context).display.refreshRate;
    if (hz.isFinite && hz > 0 && hz != _displayRate) {
      _displayRate = hz;
      _applyCadence();
    }
    final motion = !MediaQuery.disableAnimationsOf(context);
    final changedMotion=motion!=_motion;
    _motion=motion;
    if (changedMotion) {
      _resetFlights();
    } else {
      _sync();
    }
    if (!wasVisible && _drawable) {
      _readFrameLimit();
      _model.repaintVisible();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // On desktop an unfocused window may still be fully visible.
    final visible = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    final changed=_foreground!=visible;
    _foreground = visible;
    if (changed) _sync();
    // A static pin may be the only remaining content. Repaint once even
    // when the ticker is asleep. A visible focus change is not a pause.
    if (_drawable && (state==AppLifecycleState.resumed || changed && visible)) {
      _model.repaintVisible();
    }
  }

  void _wakeCanvas() {
    _idle?.cancel();
    _idle=null;
    // A timer must never override a disabled ancestor (a covered route,
    // hidden desktop window or the floating player's modal guard).
    if (!mounted || !_animate || !_visible ||
        !TickerMode.getValuesNotifier(context).value.enabled) return;
    if (ticker.muted) ticker.muted=false;
    if (!ticker.isActive) ticker.start();
  }

  void _sync() {
    if (!_running) {
      _incoming.clear();
      _urgent.clear();
      _model.lanes.discardWaiting(keepLocal:true);
      _model.release();
      _nextMessage=Duration.zero;
    }
    if (!_animate || !ticker.isActive) {
      _sleeping=false;
      _previous=null;
      _lastPeriod=_paintAge=0;
      _repeated=false;
    }
    if (_animate) {
      _wakeCanvas();
    } else {
      _idle?.cancel();
      _idle=null;
      if (ticker.isActive) ticker.stop();
      if (_drawable && (!_running || _parked)) _watchPausedPosters();
    }
  }

  // A fixed emote may finish loading during a rest. The poster can
  // become available before the rest of the animation. Wake only its
  // current owner, without retaining the route while the request runs.
  void _watchPin(_Clip clip) {
    if (_pendingPins[clip]==true) return;
    _pendingPins[clip]=true;
    unawaited(_pinReady(WeakReference(this),clip));
  }

  static Future<void> _pinReady(WeakReference<_FlightCanvasState> ref,_Clip clip) async {
    void wake() {
      final state=ref.target;
      if (state==null || !state.mounted || state._idle==null ||
          !clip.alive || clip.frames.isEmpty) return;
      if (state._model._fixed.values.any((row)=>
          row.$1.painter._held.any((item)=>identical(item.$1,clip)))) {
        state._wakeCanvas();
      }
    }
    if (clip.frames.isEmpty) {
      await clip.poster;
      wake();
    }
    if (!clip.ready.isCompleted) {
      await clip.ready.future;
      if (clip.frames.length>1) wake();
    }
  }

  // A paused or buffering picture has no tick to reveal an emote that
  // finished loading. Repaint the existing reservations once on completion;
  // neither the motion clock nor the pending queues should advance.
  void _watchPausedPosters() {
    void watch(_FlightText painter) {
      for (final (clip,_) in painter._held) {
        if (clip.ready.isCompleted || _pausedPosters[clip]==true) continue;
        _pausedPosters[clip]=true;
        unawaited(_posterReady(WeakReference(this),clip));
      }
    }
    for (final item in _model.lanes.visible) { watch(item.value.painter); }
    for (final pin in _model._fixed.values) { watch(pin.$1.painter); }
  }

  static Future<void> _posterReady(WeakReference<_FlightCanvasState> ref,_Clip clip) async {
    await clip.poster;
    final state=ref.target;
    if (state==null || !state.mounted || !state._drawable || state._running && !state._parked && state._model._heldBand==null ||
        !clip.alive || clip.frames.isEmpty) return;
    // Another room or the transcript may be the only remaining owner.
    bool uses(_FlightText painter)=>painter._held.any((slot)=>identical(slot.$1,clip));
    final model=state._model;
    if (model.lanes.visible.any((item)=>uses(item.value.painter)) ||
        model._fixed.values.any((pin)=>uses(pin.$1.painter))) model.repaintVisible();
  }

  // A reconnect may deliver several seconds of events in one microtask.
  // Hold only references here. Text layout and emote leases start just before
  // admission to the visible lanes. The transcript has its own delivery path.
  final _local = Queue<_FlightTicket>();
  final _urgent = Queue<_FlightTicket>();
  final _incoming = Queue<_FlightTicket>();
  late final _queues=[_local,_urgent,_incoming];
  bool _preferLower=false;
  bool get _busy => _local.isNotEmpty || _urgent.isNotEmpty || _incoming.isNotEmpty || _model.busy;

  void _discardPending() {
    _preferLower=false;
    _nextTicketExpiry=null;
    _local.clear();
    _urgent.clear();
    _incoming.clear();
  }

  @override
  void didHaveMemoryPressure() => _prints.clear();

  void _resetFlights() {
    _prints.clear();
    _discardPending();
    _nextMessage=Duration.zero;
    _model.clear();
    // A fixed label may have muted an active ticker until its wake timer.
    // Clearing the last label must retire both, even for a replay seek or
    // chat reset that does not rebuild the widget or change playback state.
    _blockedModes=0;
    _sync();
  }

  void refilter(bool Function(ChatEvent) remove) {
    _incoming.removeWhere((entry)=>remove(entry.data.event));
    _urgent.removeWhere((entry)=>remove(entry.data.event));
    _local.removeWhere((entry)=>remove(entry.data.event));
    _model.retract(remove);
    _prints.clear();
    _sync();
  }

  Duration? _nextTicketExpiry;
  void _rememberTicket(Duration deadline) {
    if (_nextTicketExpiry==null || deadline<_nextTicketExpiry!) _nextTicketExpiry=deadline;
  }

  void _expireTickets(Duration now) {
    // A direct gift can arrive before an older, buffered highlight.
    // Do not assume admission order is also expiration order.
    if (_nextTicketExpiry==null || now<=_nextTicketExpiry!) return;
    _nextTicketExpiry=null;
    for (final queue in _queues) {
      queue.removeWhere((ticket) {
        if (now>ticket.deadline) {
          if (FrameDiagnostics.enabled) _model._trace._skipped++;
          return true;
        }
        _rememberTicket(ticket.deadline);
        return false;
      });
    }
  }

  void _receive(_ChatPaint data) {
    if (data.event.kind==ChatKind.deletion) {
      refilter(data.event.withdraws);
      return;
    }
    final event=data.event;
    final local=event.kind==ChatKind.local;
    final gift=event.kind==ChatKind.gift;
    if (gift && !widget.showGifts) return;
    if (!_running && !(_localOnly && local) || _model.portion<=0 || _opacity==0) return;
    final now=_emitClock.elapsed;
    final premium=!widget.floating && gift && event.gift?.tier==GiftTier.premium;
    final urgent=local || event.kind==ChatKind.highlight || premium;
    final deadline=data.arrival+_model.lanes.maxAge*(urgent?2:1);
    if (now>deadline) {
      if (FrameDiagnostics.enabled) _model._trace._skipped++;
      return;
    }
    if (widget.floating && !urgent) {
      if (now<_nextMessage) return;
      _nextMessage=now+_spacing;
    }
    // One incoming event owns a bit per requested placement. A full top
    // queue must not duplicate its scrolling copy or block the bottom row.
    final modes=local?_localMode:premium?_prizeMode:gift?_moveMode:
        (_scroll?_moveMode:0)|(_top?_upperMode:0)|(_bottom?_lowerMode:0);
    if (modes==0) return;
    if (_local.length+_urgent.length+_incoming.length>=_model.lanes.limit) _expireTickets(now);
    if (_local.length+_urgent.length+_incoming.length>=_model.lanes.limit) {
      if (_incoming.isNotEmpty) {
        _incoming.removeFirst();
      } else if (urgent && _urgent.isNotEmpty) {
        _urgent.removeFirst();
      } else if (local) {
        _local.removeFirst();
      } else {
        return;
      }
    }
    (local?_local:urgent?_urgent:_incoming).addLast(_FlightTicket(data,deadline,modes));
    _rememberTicket(deadline);
    // Do not restart vsync for every arrival during a burst of the same
    // blocked kind. A different placement or a local post still wakes now.
    if (_idle!=null && !local && (_model.remoteFull ||
        (modes & ~_blockedModes)==0)) return;
    if (!ticker.isActive || _idle!=null) _wakeCanvas();
  }

  int _blockedModes=0;
  void _prepareFrame() {
    _blockedModes=0;
    if (_incoming.isEmpty && _urgent.isEmpty && _local.isEmpty) return;
    final start=_emitClock.elapsed;
    _expireTickets(start);
    if (!_model.sized) return;
    final budget=(1000000~/(_fps*8)).clamp(600,2000);
    final batch=_fps>=90?3:4;
    var count=0;
    var blocked=0;
    for (final queue in _queues) {
      if (queue.isEmpty) continue;
      final local=identical(queue,_local);
      if (!local && (_localOnly || _model.remoteFull)) break;
      // A scroll-only backlog has no top, bottom or premium tickets to
      // look for. Stop as soon as all placements in this queue are blocked.
      final possible=local?_localMode:_moveMode|(_top?_upperMode:0)|(_bottom?_lowerMode:0)|
          (identical(queue,_urgent)?_prizeMode:0);
      // Examine each pending event at most once. Advance a successfully
      // placed bit immediately, regardless of whether the frame budget ends.
      var removed=false;
      for (final ticket in queue) {
        if (count>=batch || (blocked & possible)==possible) break;
        var pending=ticket.remaining & ~blocked;
        if (pending==0) continue;
        if (!local && _model.remoteFull) break;
        while (pending!=0) {
          if (count>=batch || !local && _model.remoteFull) break;
          // With one spare fixed row, continuously arriving new messages
          // must take turns. Older tickets with a single bit retain priority.
          final fixed=pending & (_upperMode|_lowerMode);
          final mode=_preferLower && fixed==(_upperMode|_lowerMode) && pending==fixed
              ?_lowerMode:pending & -pending;
          pending&=~mode;
          int? slot;
          if (mode==_moveMode) {
            if (_model.lanes.waitingCount>=math.max(2,_model.capacity)) {
              blocked|=mode;
              continue;
            }
          } else if (!local) {
            slot=_model.freeSlot(mode==_lowerMode,premium:mode==_prizeMode);
            if (slot==null) {
              blocked|=mode;
              continue;
            }
          }
          if (mode==_upperMode || mode==_lowerMode) _preferLower=mode==_upperMode;
          ticket.remaining&=~mode;
          _layoutMessage(ticket,slot:slot,priority:!identical(queue,_incoming));
          count++;
          if (ticket.remaining==0) removed=true;
          if (_emitClock.elapsedMicroseconds-start.inMicroseconds>=budget) {
            count=batch;
            break;
          }
        }
      }
      if (removed) queue.removeWhere((entry)=>entry.remaining==0);
      if (count>=batch) break;
    }
    // If every candidate is waiting for a standing row, scanning the same
    // queue on every vsync cannot admit anything. Keep the normal expiry
    // wakeup. New arrivals, retractions and configuration still wake early.
    if(count==0) _blockedModes=blocked;
    if (FrameDiagnostics.enabled) {
      final trace=_model._trace;
      trace._work=math.max(trace._work,_emitClock.elapsedMicroseconds-start.inMicroseconds);
    }
  }

  void _layoutMessage(_FlightTicket ticket,{required int? slot,required bool priority}) {
    final now=_emitClock.elapsed;
    if (now>ticket.deadline) {
      if (FrameDiagnostics.enabled) _model._trace._skipped++;
      return;
    }
    if (FrameDiagnostics.enabled) {
      final trace=_model._trace;
      trace._age=math.max(trace._age,(now-ticket.data.arrival).inMicroseconds);
    }
    final data=ticket.data;
    final event=data.event,mark=data.tint;
    final gift=event.kind==ChatKind.gift?event.gift:null;
    final words=_flightWords(context,data,plain:_plain,showNames:widget.showNames,streamer:widget.streamer);
    if (words==null) return;
    final (prefix,message)=words;
    final scale = _scalePip && _model.size.width > 0 ? (_model.size.width/350).clamp(.65,2.0) : 1.0;
    final font = widget.floating ? math.max(math.min(10.0,_pipFont),_pipFont*scale) : widget.size;
    final speed = widget.floating ? _pipSpeed*scale : widget.speed;
    final tone = mark == null ? Color(_tint ?? (0xff000000 | (event.color & 0xffffff)))
        : Color.lerp(mark,Colors.white,.35)!;
    final custom = event.kind == ChatKind.local && event.localStyle.isNotEmpty
        ? <String,Object?>{..._preset('clean'),...event.localStyle} : null;
    final placement = custom?['danmakuPlacement'] ?? 'scroll';
    final featured=gift?.tier==GiftTier.premium && !widget.floating;
    final painter=_FlightText(prefix,message,
        custom != null ? _localText(custom,opacity:_opacity) : TextStyle(
          color:tone.withValues(alpha:_opacity),
          backgroundColor:mark == null ? null : Colors.black.withValues(alpha:_opacity*.55),
          fontFamily:widget.family,fontWeight:_weight,fontSize:font,
          shadows:_outline && _strokeWidth > 0 ? [
            for (final dir in const [Offset(-1,0),Offset(1,0),Offset(0,-1),Offset(0,1)])
              Shadow(offset:dir*_strokeWidth,blurRadius:.6,color:Colors.black.withValues(alpha:_opacity*.85)),
          ] : null,
        ),event,_poolFor(widget.covers),_prints,_plain,_opacity,_motion);
    // Text shaping can itself cost the final milliseconds of a deadline.
    // A fixed message bypasses the lanes, so enforce this before pinning.
    final measuredAt=_emitClock.elapsed;
    if (measuredAt>ticket.deadline) {
      painter.dispose();
      return;
    }
    final local=event.kind==ChatKind.local;
    if (local && (placement!='scroll' || _localOnly && !_model.openLocalLane(painter,font))) {
      final lower=placement=='bottom';
      final space=_model.freeSlot(lower)??(placement=='scroll'?_model.freeSlot(true):null);
      final hold=placement=='scroll'?4000:(custom?['danmakuFixedDurationMs'] as int?)??4000;
      _model.pin((painter:painter,event:event),space??(lower?-1:0),
          Duration(milliseconds:hold),preserveRemote:true);
    } else if (slot!=null) {
      _model.pin((painter:painter,event:event),slot,Duration(seconds:featured?4:_fixedSeconds));
    } else {
      _model.enqueue((painter:painter,event:event),
          (custom?['danmakuSpeed'] as num?)?.toDouble() ?? speed,font,measuredAt-data.arrival,priority:priority);
    }
  }

  void _tick(Duration elapsed) {
    if (!_animate) { _sync(); return; }
    final last = _previous;
    // A repeated callback carries no elapsed presentation time.
    if (last!=null && elapsed<=last) {
      if (elapsed==last) _repeated=true;
      return;
    }
    _previous = elapsed;
    // Refresh rate can change without a resize. Re-read it occasionally,
    // not on each vsync, and leave the active lanes intact.
    if (++_rateFrames>=30) {
      _rateFrames=0;
      final rate=View.of(context).display.refreshRate;
      if (rate.isFinite && rate>0 && (rate-_displayRate).abs()>.1) {
        _displayRate=rate;
        _applyCadence();
      }
    }
    // An inactive desktop window can remain visible at 1 Hz. Hiding it
    // already clears the previous tick. Do not cap visible time at 50 ms.
    var delta=last==null?0:(elapsed-last).inMicroseconds;
    // Variable refresh can deliver t, t, t+2 periods. The duplicate did
    // not paint. Avoid a double step only on this cadence, never on a slow
    // visible window, a ticker wakeup or an ordinary delayed frame.
    if (last!=null && _repeated && _lastPeriod>0 &&
        ((_lastPeriod-_cadence.periodUs).abs()<=250 ||
            (_lastPeriod*_fps-1000000).abs()<=_fps*250) &&
        (delta-2*_lastPeriod).abs()<=250) {
      delta=_lastPeriod;
    }
    _lastPeriod=delta;
    _repeated=false;
    _paintAge+=delta;
    if (last!=null && !_cadence.due(_paintAge,delta)) return;
    final advance=Duration(microseconds:_paintAge);
    _paintAge=0;
    if (FrameDiagnostics.enabled) {
      final waiting=_local.length+_urgent.length+_incoming.length+_model.lanes.waitingCount;
      // A standing label can intentionally sleep for 250 ms. Do not
      // misreport that as a skipped rolling frame.
      _model._trace.tick(_sleeping || _model.lanes.visible.isEmpty?0:advance.inMicroseconds,waiting,_fps);
    }
    _model.step(advance,localOnly:_localOnly,prepare:_prepareFrame);
    _sleeping=false;
    if (!_animate) {
      _sync();
    } else if (_local.isEmpty && (_model.remoteFull || _blockedModes!=0 ||
        _urgent.isEmpty && _incoming.isEmpty) && _model.canIdle) {
      // Keep ageing the queue even if the only usable row is being held.
      // Elapsed time advances on wake; the held items keep their own clock.
      final delay=_model.idleDelay(_cadence,_watchPin);
      if (delay==null) return;
      if (_localOnly || _model._heldBand!=null) _watchPausedPosters();
      _sleeping=true;
      ticker.muted=true;
      _idle??=Timer(delay,_wakeCanvas);
    }
  }

  ChatEvent? touch(Offset point,bool hold,bool controls) {
    if (!_running || controls && (point.dy < (widget.floating?52:widget.headerClearance) ||
        point.dy > _model.size.height - 62)) return null;
    final event=_model.hit(point,hold);
    // A long press can leave a high refresh-rate canvas entirely still.
    // Stop its ticker without losing the poster-ready notification. A new
    // input, release or retraction can all make the canvas runnable again.
    if (hold && event!=null && _parked) _sync();
    return event;
  }
  void release() {
    final resume=_parked;
    // When there is a sleeping frame, account for its elapsed hold before
    // release. Otherwise the first resumed frame jumps by up to 250 ms.
    _model.release(afterSleep:_sleeping && !resume);
    if (resume && mounted) {
      _sync();
    } else if (_idle!=null) {
      _wakeCanvas();
    }
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child:RepaintBoundary(child:CustomPaint(painter:_PaintFlights(_model),willChange:true)),
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PaintingBinding.instance.systemFonts.removeListener(_prints.clear);
    unawaited(_sub.cancel());
    _idle?.cancel();
    ticker.dispose();
    _discardPending();
    _model.dispose();
    _prints.clear();
    super.dispose();
  }
}

class _FlightModel extends ChangeNotifier {
  _FlightModel(Duration Function() waitClock) {
    lanes=Lanes<_PaintedMessage>(limit:64,gap:40,waitClock:waitClock,onRetired:_retireFlight);
  }
  late final Lanes<_PaintedMessage> lanes;
  late final _trace=_FlightTrace();
  EdgeInsets giftClearance=EdgeInsets.zero;
  Rect? transcript;

  // A larger glyph, local preset or emote may increase the common spacing.
  // Only revisit the retained heights when the last tallest item leaves.
  final _rowHeights=<_FlightText,double>{};
  double _peak=0;
  int _atPeak=0;
  double get _reservedHeight {
    if (_atPeak==0) {
      _peak=0;
      for (final value in _rowHeights.values) {
        _includeHeight(value);
      }
    }
    return _peak;
  }

  // Admission needs room for the largest candidate. A candidate still
  // waiting behind a held or occupied lane must not move the painted rows.
  bool _placing=false;
  double? _visiblePeak;
  double get height {
    if (_placing || lanes.waitingCount==0) return _reservedHeight;
    final cached=_visiblePeak;
    if (cached!=null) return cached;
    var peak=0.0;
    for (final item in lanes.visible) {
      peak=math.max(peak,_rowHeights[item.value.painter]??0.0);
    }
    return _visiblePeak=peak;
  }

  void _includeHeight(double value) {
    if (value>_peak) {
      _peak=value;
      _atPeak=1;
    } else if (value==_peak) {
      _atPeak++;
    }
  }

  void _retireFlight(_PaintedMessage entry) {
    final previous=_rowHeights.remove(entry.painter);
    if (previous==_peak && _atPeak>0) _atPeak--;
    if (previous==_visiblePeak) _visiblePeak=null;
    entry.painter.dispose();
  }
  // Slot n counts down from the top. ~n counts up from the bottom.
  // Keeping the slot number lets a release or a withdrawal leave a hole
  // without moving the row currently underneath a finger.
  final _fixed = <int,(_PaintedMessage,Duration,Duration)>{};
  final _covered = <int,(_PaintedMessage,Duration,Duration)>{};
  int _upperRows=0,_lowerRows=0;
  double _pitch=0;
  bool movingEnabled=true,preview=false;
  double rowHint=26;
  void _measureBands() {
    _upperRows=_lowerRows=0;
    _pitch=0;
    for (final row in _fixed.entries) {
      if (row.key<0) {
        _lowerRows=math.max(_lowerRows,-row.key);
      } else {
        _upperRows=math.max(_upperRows,row.key+1);
      }
      _pitch=math.max(_pitch,row.value.$1.painter.height+4);
    }
  }

  bool openLocalLane(_FlightText painter,double font) {
    // A local style can be taller than every visible remote. Decide against
    // the grid we would have after adding it, not the old row count.
    final unit=math.max(height,_requiredHeight(painter,font));
    final rows=_rows(size.height-margin,fraction:_fixed.isEmpty,unit:unit);
    if (rows==0) return false;
    var occupied=0;
    for (final entry in lanes.visible) {
      if (!entry.local && entry.lane<rows) occupied|=1<<entry.lane;
    }
    return occupied!=(1<<rows)-1;
  }

  bool _restoreBands() {
    if (_covered.isEmpty) return false;
    var restored=false;
    _covered.removeWhere((slot,band) {
      if (band.$2<=_mediaTime) {
        band.$1.painter.dispose();
        return true;
      }
      if (_fixed.containsKey(slot)) return false;
      _fixed[slot]=band;
      restored=true;
      return true;
    });
    if (restored) _measureBands();
    return restored;
  }
  int _pinnedThisFrame=0;
  bool get busy => lanes.busy || _fixed.isNotEmpty;
  void repaintVisible() {
    if (_fixed.isNotEmpty || lanes.visible.isNotEmpty) notifyListeners();
  }
  // No continuous motion remains. Wake for the first pin expiry or
  // animated glyph change. Held labels and paused remote rows keep their
  // own clocks, so only an explicit release can restart those deadlines.
  Duration? idleDelay(FlightCadence cadence,void Function(_Clip) watch) {
    var remaining=1000000;
    for (final row in _fixed.entries) {
      final pin=row.value;
      if (row.key==_heldBand?.slot ||
          lanes.remotePaused && pin.$1.event.kind!=ChatKind.local) continue;
      final now=_timeFor(pin.$1);
      remaining=math.min(remaining,(pin.$2-now).inMicroseconds);
      remaining=pin.$1.painter.nextInkChangeUs(now-pin.$3,remaining,watch);
    }
    return cadence.restBefore(remaining);
  }

  int _admissionRows=0;
  bool get canIdle {
    if (!lanes.busy) return _fixed.isNotEmpty;
    // A standing band can leave no room for the measured candidate. The
    // painted row height excludes that candidate, so reuse the actual grid.
    return lanes.canWaitForSpace(_admissionRows,remoteFull:remoteFull);
  }
  bool get localWork=>lanes.localWork || _fixed.values.any((row)=>row.$1.event.kind==ChatKind.local);
  Duration _mediaTime=Duration.zero,_localTime=Duration.zero;
  Duration _timeFor(_PaintedMessage entry)=>entry.event.kind==ChatKind.local?_localTime:_mediaTime;

  int get _remotePins {
    var count=_covered.length;
    for (final pin in _fixed.values) {
      if (pin.$1.event.kind!=ChatKind.local) count++;
    }
    return count;
  }
  bool get remoteFull=>lanes.remoteVisible+_remotePins>=maximum;

  // The screen fraction applies to the whole overlay, including bottom
  // labels. Keep the controls and the recent-message list clear when they
  // leave a readable line. Otherwise fit the label beside the list.
  ({double start,double end}) _bandRange(double unit) {
    final upper=_baseMargin(false),edge=size.height-_baseMargin(true);
    final span=math.max(0.0,edge-upper);
    final allowed=math.min(edge,upper+math.max(unit,span*portion));
    var start=math.max(upper,giftClearance.top);
    var end=math.min(allowed,size.height-giftClearance.bottom);
    if (end-start<unit) {
      start=upper;
      end=allowed;
    }
    final list=transcript;
    if (list!=null && list.bottom>start && list.top<end && list.top-start>=unit) {
      end=list.top;
    }
    return (start:start,end:math.max(start,end));
  }

  int? freeSlot(bool lower,{bool premium=false}) {
    if (!sized || portion<=0) return null;
    final unit=math.max(1.0,math.max(rowHint,_pitch));
    final range=_bandRange(unit);
    final space=range.end-range.start;
    if (space<=2) return null;
    final count=(space/unit).floor().clamp(1,_maxRows).toInt();
    final other=lower?_upperRows:_lowerRows;
    final slots=premium?count:math.min(preview?1:3,count);
    for (var i=0;i<slots;i++) {
      final slot=lower?~i:i;
      if (_fixed.containsKey(slot)) continue;
      final required=other+math.max(i+1,lower?_lowerRows:_upperRows);
      if (required>count) continue;
      // Leave a rolling row when both kinds are enabled. Do not penalize
      // an already occupied hole or a gift on a single-row display.
      if (!premium && movingEnabled && count>1 && required==count &&
          required>_upperRows+_lowerRows) continue;
      return slot;
    }
    return null;
  }

  ({int slot,Duration at})? _heldBand;

  void pin(_PaintedMessage entry,int slot,Duration duration,{bool preserveRemote=false}) {
    if (_heldBand?.slot==slot) {
      entry.painter.dispose();
      return;
    }
    final old=_fixed.remove(slot);
    if (old!=null && preserveRemote && old.$1.event.kind!=ChatKind.local) {
      _covered[slot]=old;
    } else {
      old?.$1.painter.dispose();
    }
    final now=_timeFor(entry);
    _fixed[slot]=(entry,now+duration,now);
    _measureBands();
    _pinnedThisFrame++;
  }

  bool _releaseAfterAdvance=false;
  void release({bool afterSleep=false}) {
    if (afterSleep && (lanes.allHeld || _heldBand!=null)) {
      _releaseAfterAdvance=true;
      return;
    }
    _releaseAfterAdvance=false;
    lanes.release();
    final held=_heldBand;
    if (held==null) return;
    _heldBand=null;
    final entry=_fixed[held.slot];
    if (entry!=null) {
      final shift=_timeFor(entry.$1)-held.at;
      _fixed[held.slot]=(entry.$1,entry.$2+shift,entry.$3+shift);
    }
  }

  Duration _pinClock(int slot) {
    final held=_heldBand;
    final pin=_fixed[slot]!;
    final clock=held!=null && held.slot==slot?held.at:_timeFor(pin.$1);
    return clock-pin.$3;
  }

  double get _slotHeight {
    final slots=_upperRows+_lowerRows;
    if (slots==0) return 0;
    final available=math.max(0.0,size.height-top-bottom);
    final track=movingEnabled && lanes.busy && available>=height+slots*14?height:0.0;
    return math.min(_pitch,(available-track)/slots);
  }

  Rect _pinBounds(int slot,_FlightText p) {
    final step=_slotHeight;
    final base=slot<0?size.height-bottom+slot*step:top+slot*step;
    final width=math.max(1.0,p.width),height=math.max(1.0,p.height);
    Rect fit(double right) {
      final scale=math.min(1.0,math.min(math.max(0.0,right-20)/width,math.max(0.0,step-2)/height));
      return Rect.fromLTWH((right-p.width*scale)/2,
          base+(step-p.height*scale)/2,p.width*scale,p.height*scale);
    }
    final whole=fit(size.width);
    final list=transcript;
    return list!=null && list.overlaps(whole)?fit(list.left):whole;
  }

  void paintPinned(Canvas canvas) {
    final halfStep=_slotHeight/2;
    for (final pair in _fixed.entries) {
      final p=pair.value.$1.painter;
      final bounds=_pinBounds(pair.key,p);
      if (bounds.isEmpty || p.width<=0) continue;
      canvas.save();
      final center=bounds.top+bounds.height/2;
      canvas.clipRect(Rect.fromLTRB(0,center-halfStep,size.width,center+halfStep),doAntiAlias:false);
      canvas.translate(bounds.left,bounds.top);
      canvas.scale(bounds.width/p.width);
      p.paint(canvas,Offset.zero,_pinClock(pair.key));
      canvas.restore();
    }
  }
  double portion = 1;
  int maximum = 48;
  bool reverse = false,compact = false;
  double reserveTop = 0, reserveBottom = 0;
  Size size = Size.zero;
  bool get sized=>!size.isEmpty && size.isFinite;
  double get _edge=>size.height<160?4.0:8.0;
  // Keep the full lane grid alive while transient controls or captions
  // cover it. All painters and hit tests use the same current origin.
  double headerClearance=0;
  double? captionTop;
  double _baseMargin(bool lower) {
    final margin=_configuredMargin(lower);
    if (!lower) return math.max(margin,headerClearance);
    final ceiling=captionTop;
    return ceiling==null?margin:math.max(margin,size.height-ceiling+4);
  }

  double get _gridHeight=>size.height-_configuredMargin(false)-_configuredMargin(true);
  double _configuredMargin(bool lower)=>compact?5.0:
      math.min(size.height*.45,(lower?reserveBottom:reserveTop)+_edge);

  double _margin(bool lower) {
    if (_fixed.isEmpty) return _baseMargin(lower);
    final range=_bandRange(math.max(rowHint,_pitch));
    return lower?size.height-range.end:range.start;
  }
  double get top=>_margin(false);
  double get bottom=>_margin(true);
  double inset(bool lower) => (lower?_lowerRows:_upperRows)*_slotHeight;
  double get margin => top + bottom + inset(false) + inset(true);
  int get capacity => _rows(size.height-margin,fraction:_fixed.isEmpty);
  int _rows(double free,{bool fraction=true,double? unit}) {
    final pitch=unit??height;
    if (pitch<=0 || !free.isFinite || free+1e-6<pitch || portion<=0) return 0;
    return ((free*(fraction?portion:1.0)+1e-6)/pitch).floor().clamp(1,_maxRows).toInt();
  }

  double _requiredHeight(_FlightText painter,double font)=>math.max(
      font*(compact?1.8:1.45),painter.height+2*_flightBleed(painter.inkPad));

  void enqueue(_PaintedMessage entry,double speed,double font,Duration queuedFor,
      {required bool priority}) {
    final inset = 2*_flightBleed(entry.painter.inkPad);
    final requiredHeight=_requiredHeight(entry.painter,font);
    // An unusually tall local preset must not reset every active flight.
    // The pinned rows have independent lifetimes and can briefly take
    // up the entire viewport. Queue through that interval, bounded by maxAge.
    if (sized && requiredHeight>_gridHeight) {
      entry.painter.dispose();
      return;
    }
    _rowHeights[entry.painter]=requiredHeight;
    // If the previous maximum has just disappeared, the next height read
    // rebuilds it from the whole set, including this addition.
    if (_atPeak!=0) _includeHeight(requiredHeight);
    lanes.add(entry,entry.painter.width.ceilToDouble()+inset,speed,
        queuedFor:queuedFor,priority:priority,local:entry.event.kind==ChatKind.local);
  }

  void step(Duration delta,{required bool localOnly,required VoidCallback prepare}) {
    final next=lanes.now+delta;
    _localTime=next;
    if (!localOnly) _mediaTime+=delta;
    final hadScrolling=lanes.visible.isNotEmpty;
    final previousPins=_fixed.length;
    final previousStep=hadScrolling?0.0:_slotHeight;
    _fixed.removeWhere((lower,entry) {
      final clock=entry.$1.event.kind==ChatKind.local?next:_mediaTime;
      if (_heldBand?.slot==lower || entry.$2>clock) return false;
      entry.$1.painter.dispose();
      return true;
    });
    if (_fixed.length!=previousPins) _measureBands();
    final restored=_restoreBands();
    lanes.advanceClock(next,sized?size.width:0.0,localOnly:localOnly);
    if (_releaseAfterAdvance) release();
    if (sized && lanes.busy) {
      // Filter against the full viewport, never the temporary gift bands.
      // Dropping all lanes on a zero-row estimate would also retire shorter
      // messages that still fit once the oversized entry has gone.
      final available=_gridHeight;
      if (portion<=0 || _reservedHeight>available) {
        lanes.removeWhere((entry)=>portion<=0 || (_rowHeights[entry.painter]??0)>available);
      }
    }
    final unpinned=sized?_rows(_gridHeight):0;
    // Advance old clocks before admitting a packet delivered at the end of
    // a long frame. The new item starts now and gets its full display time.
    _placing=true;
    try {
      prepare();
      final pending=lanes.waitingCount;
      _admissionRows=sized?capacity:0;
      lanes.admit(_admissionRows,maximum:maximum-_remotePins,perFrame:math.max(0,4-_pinnedThisFrame),
          retainRows:unpinned,preferLane:giftClearance==EdgeInsets.zero && transcript==null?null:_clearOfBars);
      // Most messages share a font. Keep the cached maximum when none
      // of the admitted items could have grown it.
      final previous=_visiblePeak;
      if (previous!=null && lanes.waitingCount!=pending && _reservedHeight>previous) _visiblePeak=null;
    } finally {
      _placing=false;
    }
    final inserted=_pinnedThisFrame!=0;
    _pinnedThisFrame=0;
    // Keep ticking the expiry clock without repainting an unchanged label
    // over the video texture. Include the frame that clears the last flight.
    if (hadScrolling || lanes.visible.isNotEmpty || inserted || restored || previousPins!=_fixed.length ||
        previousStep!=_slotHeight || _fixed.entries.any((e) {
          final painter=e.value.$1.painter;
          return painter.needsFrame(_pinClock(e.key)) && !_pinBounds(e.key,painter).isEmpty;
        })) {
      notifyListeners();
    }
  }

  bool _clearOfBars(_PaintedMessage item,int lane) {
    final list=transcript;
    final start=firstRow+height*lane;
    if (list!=null && start<list.bottom && start+height>list.top) return false;
    if (item.event.kind!=ChatKind.gift) return true;
    return start>=giftClearance.top && start+height<=size.height-giftClearance.bottom;
  }

  double get firstRow=>top+inset(false);

  // Same logical coordinates for RTL/LTR, painting and touch. A delayed
  // layout or a wider fallback glyph must not let a follower paint over its
  // predecessor. Reuse one edge per row rather than allocating per frame.
  static const _maxRows=28;
  final _rowEnds=List<double>.filled(_maxRows,double.negativeInfinity);
  void beginPositions(int rows)=>_rowEnds.fillRange(0,rows,double.negativeInfinity);

  Offset origin(Flight<_PaintedMessage> item,double first,{bool painting=false}) {
    final lane=item.lane;
    final raw=item.x(size.width,lanes.clockOf(item));
    final x=math.max(raw,_rowEnds[lane]+lanes.gap);
    if (FrameDiagnostics.enabled && painting) _trace.spacing(x,raw,_rowEnds[lane]);
    final painter=item.value.painter;
    final extent=math.max(item.width,painter.width);
    _rowEnds[lane]=x+extent;
    final left=reverse?size.width-x-extent:x;
    final pitch=height;
    return Offset(left+(extent-painter.width)/2,first+lane*pitch+(pitch-painter.height)/2);
  }

  ChatEvent? hit(Offset point,bool hold) {
    if (!(Offset.zero & size).contains(point) || transcript?.contains(point)==true) return null;
    for (final pair in _fixed.entries) {
      final entry=pair.value.$1;
      final bounds=_pinBounds(pair.key,entry.painter);
      if (!bounds.isEmpty && bounds.contains(point)) {
        if (hold) _heldBand??=(slot:pair.key,at:_timeFor(entry));
        return entry.event;
      }
    }
    final rows=capacity,first=firstRow;
    beginPositions(rows);
    for (final message in lanes.visible) {
      if (message.lane>=rows) continue;
      final rect = origin(message,first) & message.value.painter.size;
      final top=first+message.lane*height;
      if (point.dy>=top && point.dy<top+height && rect.inflate(2).contains(point)) {
        if (hold) lanes.press(message);
        return message.value.event;
      }
    }
    return null;
  }

  void updateModes({required bool upper,required bool lower,required bool moving,required bool flip}) {
    if (flip) {
      lanes.removeWhere((_)=>true);
    } else if (!moving) {
      lanes.removeWhere((entry)=>entry.event.kind!=ChatKind.local && entry.event.kind!=ChatKind.gift);
    }
    bool retire(int slot,(_PaintedMessage,Duration,Duration) row) {
      final entry=row.$1;
      if ((slot<0?lower:upper) || entry.event.kind==ChatKind.gift || entry.event.kind==ChatKind.local) return false;
      if (_heldBand?.slot==slot && identical(_fixed[slot]?.$1.painter,entry.painter)) _heldBand=null;
      entry.painter.dispose();
      return true;
    }
    _covered.removeWhere(retire);
    _fixed.removeWhere(retire);
    _measureBands();
    notifyListeners();
  }

  void retract(bool Function(ChatEvent) remove) {
    bool withdrawn(_PaintedMessage entry) => remove(entry.event);
    lanes.removeWhere(withdrawn);
    _covered.removeWhere((_,item) {
      if (!withdrawn(item.$1)) return false;
      item.$1.painter.dispose();
      return true;
    });
    _fixed.removeWhere((lower,item) {
      if (!withdrawn(item.$1)) return false;
      if (_heldBand?.slot==lower) _heldBand=null;
      item.$1.painter.dispose();
      return true;
    });
    _measureBands();
    _restoreBands();
    notifyListeners();
  }

  void _clearPinned() {
    _releaseAfterAdvance=false;
    _heldBand=null;
    for (final e in _covered.values) { e.$1.painter.dispose(); }
    _covered.clear();
    for (final e in _fixed.values) { e.$1.painter.dispose(); }
    _fixed.clear();
    _measureBands();
    _pinnedThisFrame=0;
  }

  void clear() {
    if (FrameDiagnostics.enabled) _trace.flush();
    _mediaTime=_localTime=Duration.zero;
    _clearPinned();
    lanes.clear();
    notifyListeners();
  }
  @override
  void dispose() {
    if (FrameDiagnostics.enabled) _trace.flush();
    _clearPinned();
    lanes.clear();
    super.dispose();
  }
}

class _PaintFlights extends CustomPainter {
  _PaintFlights(this.model) : clearance=model.giftClearance, transcript=model.transcript,
      rowHint=model.rowHint,header=model.headerClearance,caption=model.captionTop,super(repaint:model);
  final _FlightModel model;
  final EdgeInsets clearance;
  final Rect? transcript;
  final double rowHint,header;
  final double? caption;

  @override
  void paint(Canvas canvas,Size size) {
    model.size = size;
    if (!model.sized) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size,doAntiAlias:false);
    // A list can grow while items are already moving. Preserve all clocks
    // and lane reservations, even while the list covers part of a row.
    if (transcript case final list?) {
      canvas.clipRect(list,clipOp:ui.ClipOp.difference,doAntiAlias:false);
    }
    // An ancestor can resize or repaint between two animation ticks. Respect
    // the current pinned bands even before the next placement pass.
    final rows=model.capacity,first=model.firstRow;
    model.beginPositions(rows);
    if (FrameDiagnostics.enabled) {
      final trace=model._trace;
      trace._paints++;
      trace._fixed=math.max(trace._fixed,model._fixed.length);
      trace._visible=math.max(trace._visible,model.lanes.visible.length);
    }
    for (final item in model.lanes.visible) {
      if (item.lane>=rows) continue;
      final at=model.origin(item,first,painting:true);
      final painter=item.value.painter;
      final pad=_flightBleed(painter.inkPad);
      if (at.dx-pad>=size.width || at.dx+painter.width+pad<=0) continue;
      final age=model.lanes.clockOf(item)-item.start;
      if (painter._ink!=null) {
        painter.paint(canvas,at,age);
      } else {
        // Decoded pictures and their fallback text share the same immutable
        // reservation. Switching the image cannot expand the paint bounds.
        canvas.save();
        canvas.clipRect((at & painter.size).inflate(pad),doAntiAlias:false);
        painter.paint(canvas,at,age);
        canvas.restore();
      }
    }
    model.paintPinned(canvas);
    canvas.restore();
  }
  @override
  bool shouldRepaint(_PaintFlights old) => old.model != model || old.clearance!=clearance ||
      old.transcript!=transcript || old.rowHint!=rowHint || old.header!=header || old.caption!=caption;
}

// This is a cadence target for the current display, not a measured rate.
Widget _frameHint(BuildContext context,Library store,{required bool compact,
    required bool automatic,required int configured}) {
  final hz=View.of(context).display.refreshRate;
  if (!hz.isFinite || hz<1 || hz>1000) return const SizedBox.shrink();
  final mode=preferenceRules['refreshRateMode']!.normalize(store.preference('refreshRateMode')) as String;
  final cap=FlightCadence.limit(compact:compact,automatic:automatic,configured:configured,mode:mode);
  final pacing=FlightCadence(hz,cap);
  return Text(hz.round().toString()+' Hz → '+pacing.fps.toString()+' fps',textDirection:TextDirection.ltr);
}

class _OverlayMetrics extends StatefulWidget {
  const _OverlayMetrics(this.library,this.commit,{super.key});
  final Library library;
  final void Function(String,Object) commit;
  @override
  State<_OverlayMetrics> createState() => _OverlayMetricsState();
}

class _OverlayMetricsState extends State<_OverlayMetrics> {
  final values = <String,Object>{};
  Object read(String name) => values.putIfAbsent(name,() =>
      preferenceRules[name]!.normalize(widget.library.preference(name)));
  void set(String name,Object value) {
    setState(() => values[name] = preferenceRules[name]!.normalize(value));
    widget.commit(name,values[name]!);
  }
  Widget bar(String key,String label,int steps,{String unit = '',bool decimal = false}) {
    final rule = preferenceRules[key]!;
    final value = (read(key) as num).toDouble();
    final title = value.toStringAsFixed(decimal ? 1 : 0) + unit;
    return Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(dense:true,title:Text(label),trailing:Text(title)),
      Slider(min:rule.low!.toDouble(),max:rule.high!.toDouble(),value:value,label:title,
        divisions:steps,onChanged:(v) => setState(() => values[key] = rule.normalize(v)),
        onChangeEnd:(v) => set(key,v)),
    ]);
  }
  @override
  Widget build(BuildContext context) => ExpansionTile(
    title:const Text('间距、字重与性能'),children:[
      bar('danmakuTopArea','顶部留白',600,unit:' px',decimal:true),
      bar('danmakuBottomArea','底部留白',600,unit:' px',decimal:true),
      bar('danmakuFontWeight','文字粗细',8),
      bar('danmakuFontBorder','描边宽度',16,decimal:true,unit:' px'),
      bar('danmakuMaxVisibleCount','同时显示上限',110,unit:' 条'),
      SwitchListTile(title:const AstraText('弹幕帧率跟随界面刷新率'),value:read('danmakuAutoFps') == true,
        subtitle:_frameHint(context,widget.library,compact:false,automatic:read('danmakuAutoFps')==true,
          configured:read('danmakuFps') as int),
        onChanged:(v) => set('danmakuAutoFps',v)),
      if (read('danmakuAutoFps') == false) bar('danmakuFps','弹幕帧率上限',14,unit:' fps'),
    ]);
}

Future<bool> _chooseLook(BuildContext context,Services s) async {
  final db=s.library,tv=s.televisionLayout;
  final current=DanmakuLook.capture(db,tv:tv);
  final saved=db.preference(DanmakuLook.saved);
  final custom=current.restore(saved);
  final presets=tv?DanmakuLook.tvPresets:DanmakuLook.presets;
  final labels=[
    for(final entry in presets.entries)
      entry.key+' · '+(entry.value.$1*100).round().toString()+'% 区域 · '+entry.value.$3.toString()+' 号字',
    '保存当前样式为我的模板',
    if (custom!=null) '应用我的模板',
  ];
  final picked=await _systemChoice(context,tv,ClientWords.of(context,'弹幕样式模板'),labels,
      info:custom==null && saved is String && saved.isNotEmpty ?
        '已保存的模板格式有误，当前样式已保留。可以重新保存。':
        '预设使用自动帧率，保留纯文字选择和手动帧率。我的模板会保存这些选项。');
  if (picked==null || !context.mounted) return false;
  try {
    if (picked==presets.length) {
      if (saved is String && saved.isNotEmpty) {
        final choice=await _systemChoice(context,tv,'覆盖我的模板？',['取消','覆盖']);
        if (!context.mounted || choice!=1) return false;
      }
      current.save(db);
      notice(context,'已保存当前弹幕样式');
      return false;
    }
    final look=picked<presets.length ? current.preset(presets.keys.elementAt(picked),tv:tv) : custom;
    if (look==null) return false;
    look.apply(db,tv:tv);
    notice(context,'已应用弹幕样式');
    return true;
  } catch (_) {
    if (context.mounted) notice(context,'弹幕样式保存失败');
    return false;
  }
}
