part of '../astra_presentation.dart';

class _RoomScreen extends StatefulWidget {
  const _RoomScreen(this.s,this.initial,{required this.origin,required this.refreshFollows,this.dock,super.key});
  final _RoomDock? dock;
  final List<Room> origin;
  final Future<void> Function() refreshFollows;
  final Services s;
  final Room initial;
  @override
  State<_RoomScreen> createState() => _Playing();
}

class _Playing extends State<_RoomScreen> {
  VoidCallback? _playingFile;
  Decoder? _observedPlayer;
  void Function()? _detachSize;
  int _videoW = 0, _videoH = 0;
  double? _chatShare;
  late bool _collapsed=widget.s.library.preference('livePlayChatCollapsed')==true;
  bool _firstLayout=true;
  bool _wasWide=false;
  void _watchGeometry(Decoder? current) {
    if (identical(current,_observedPlayer)) return;
    _detachSize?.call();
    _detachSize = null;
    _observedPlayer = current;
    if (current is VideoGeometry) {
      _detachSize = current.watchSize((w,h) {
        if (!mounted || session.active != current || w <= 1 || h <= 1 ||
            (_videoW == w && _videoH == h)) return;
        final portrait=_upright,firstMeasurement=_videoW<=1 || _videoH<=1;
        setState(() { _videoW=w; _videoH=h; });
        _publishPlayback();
        if (full && !floating && (firstMeasurement || portrait!=_upright)) _applyRotation();
      });
    }
  }
  RoomPicture? _orientation;
  RoomPicture get _roomPicture {
    final current=_orientation;
    if (current!=null && current.id==room.id) return current;
    return _orientation=RoomPicture(widget.s.library,room.id);
  }
  bool get _upright=>_roomPicture.upright(_videoW,_videoH);
  static const _portraitModes = {'followGlobal':'跟随全局','upperQuarter':'顶部四分之一',
    'reduced':'缩小字号','hidden':'隐藏弹幕'};
  late String _portraitChat = widget.s.library.preference('portraitDanmakuMode') as String? ?? 'followGlobal';
  late bool _stacked = widget.s.library.preference('portraitFullscreenDanmakuLayout') == 'stacked';

  final input = StreamController<_ChatPaint>.broadcast();
  late final _local = LocalInteraction(widget.s.library);
  final _effects = GlobalKey<_GiftEffectsState>();
  RoomId? _restored;
  bool _front = true;
  bool _hidden=false, _manualListening=false, _sleepListening=false;
  bool _audioBusy=false, _audioPending=false;
  Decoder? _mediaUnavailable, _mediaStopped;
  Timer? _hideTransition;
  ListeningOutput? _soundOwner;
  (ListeningOutput,bool,bool)? _audioFailed;
  AppLifecycleListener? _visibility;
  void _countTime() {
    if (!mounted) return;
    _local.watching((_front || floating) && session.stage == Stage.playing ? room : null);
  }

  void _useRecord(InteractionRecord event) {
    if (!mounted) return;
    final shown = _local.display(event);
    conversation.addPrivate(shown,overlay:_local.read('showAsDanmaku') == true);
    if (event.type == InteractionType.gift && _local.read('enableGiftEffects') == true) {
      final tier = _local.read('giftEffectLevel');
      final gift = LocalItem.lookup(event.gift);
      if (gift != null && tier != 'off' && (tier != 'bigOnly' || gift.cost >= 1000)) {
        _effects.currentState?.show(event,gift,_local.nickname);
      }
    }
  }

  Future<void> _interact() async {
    final id = room.id;
    await _localTools(context,widget.s,local:_local,room:room,
      display:(e) { if (mounted && room.id == id) _useRecord(e); });
    if (mounted) setState(() {});
  }
  var _flight = GlobalKey<_FlightCanvasState>();
  late bool _pauseFlights = widget.s.library.preference('danmakuPausedBehavior') != 'continue';
  late bool _tapFlights = widget.s.library.preference('enableDanmakuTapInteraction') != false;
  late bool _holdFlights = widget.s.library.preference('holdDanmakuOnPress') != false;
  late final _input=_VideoInput(this);
  final _contacts = <int>{};
  ChatEvent? _pressedEvent;
  Offset? _pressFrom;
  void _dropPress() {
    _flight.currentState?.release();
    _pressFrom = null;
    _pressedEvent = null;
  }
  void _touchDown(PointerDownEvent event) {
    _contacts.add(event.pointer);
    _input.edgeDown(event,_contacts.length);
    _dropPress();
    if (!chat || locked || _contacts.length != 1) return;
    _pressFrom = event.localPosition;
    _pressedEvent = _flight.currentState?.touch(event.localPosition,_holdFlights,controls);
  }
  void _touchEnd(PointerEvent event) {
    _contacts.remove(event.pointer);
    _input.releasePointer(event);
    _flight.currentState?.release();
    _pressFrom = null;
    if (event is PointerCancelEvent) {
      _pressedEvent = null;
      _input.cancelEdge();
    }
  }
  bool _handleMessage(bool enabled) {
    final entry = _pressedEvent;
    _dropPress();
    if (!enabled || locked || !chat || entry == null || entry.kind == ChatKind.local) return false;
    unawaited(_moderate(entry));
    return true;
  }
  late bool _pressFlights = widget.s.library.preference('enableDanmakuLongPressInteraction') != false;
  late double _area = (widget.s.library.preference('danmakuArea') as num? ?? 1).toDouble().clamp(0,1);
  late double _opacity = (widget.s.library.preference('danmakuOpacity') as num? ?? 1).toDouble().clamp(0,1);
  late bool _reverse = widget.s.library.preference('danmakuReverse') == true;
  late bool _plainChat = widget.s.library.preference('noEmojiMode') == true;
  late bool _stroke = widget.s.library.preference('enableDanmakuStroke') != false;

  void _applyFlights(String key,Object value) {
    widget.s.library.setPreference(key,value);
    _flight.currentState?.configure();
  }
  late final _marks = SenderMarks(widget.s.library);
  SenderMark? _mark(ChatEvent event) => _marks.find(room.id.source,event.senderId);
  void _refreshMarks() {
    if (!mounted) return;
    _marks.reload();
    revision.value++;
  }

  late final AutoAdvance _advance = AutoAdvance(widget.s.catalog,widget.s.library,
    canMove:() => mounted && !leaving && _rotation == null && _interruptedFrom == null && !floating &&
        ModalRoute.of(context)?.isCurrent == true,
    occupied:(candidate) => candidate.id == room.id,
    replace:(candidate) {
      if (!mounted) return;
      notice(context,'自动换台至 ' + candidate.name);
      unawaited(switchTo(candidate,automatic:true));
    },
    exhausted:() { if (mounted) notice(context,'本轮没有确认到其他在播房间'); },
  );
  Timer? _rotation;
  final _shuffle = math.Random();
  final _round = <RoomId>{};

  void _rotate() {
    if (!mounted || leaving || locked || floating || ModalRoute.of(context)?.isCurrent != true ||
        session.stage == Stage.paused || session.stage == Stage.resolving ||
        session.stage == Stage.buffering || room.id.source == 'replay') return;
    final candidates = RoomQueue(widget.s.library).read();
    if (candidates.isEmpty) {
      _rotation?.cancel();
      setState(() => _rotation = null);
      notice(context,'轮播列表已清空');
      return;
    }
    final available = candidates.where((r) => r.id != room.id).toList();
    if (available.isEmpty) return;
    Room next;
    if (widget.s.library.preference('roomRotationOrder') == 'shuffled') {
      _round.add(room.id);
      if (available.every((r) => _round.contains(r.id))) _round.clear();
      available.removeWhere((r) => _round.contains(r.id));
      next = available[_shuffle.nextInt(available.length)];
    } else {
      final i = candidates.indexWhere((r) => r.id == room.id);
      next = candidates[(i + 1) % candidates.length];
    }
    _round.add(next.id);
    unawaited(switchTo(next));
  }

  void _toggleRotation() {
    if (_rotation != null) {
      _rotation!.cancel();
      setState(() => _rotation = null);
      _advance.observe(session);
      return;
    }
    final queue = RoomQueue(widget.s.library).read();
    if (queue.isEmpty) { notice(context,'请先在自动换台设置中添加轮播房间'); return; }
    final seconds = preferenceRules['roomRotationSeconds']!
        .normalize(widget.s.library.preference('roomRotationSeconds')) as int;
    _advance.reset();
    _round.clear();
    setState(() => _rotation = Timer.periodic(Duration(seconds:seconds),(_) => _rotate()));
    if (!queue.any((v) => v.id == room.id)) unawaited(switchTo(queue.first));
  }

  Future<void> _switchSettings() async {
    final rotating = _rotation != null;
    _rotation?.cancel();
    _rotation = null;
    _advance.reset();
    await _autoSettings(context,widget.s);
    if (!mounted) return;
    if (rotating) _toggleRotation();
    _advance.observe(session);
  }

  StreamSubscription<void>? _completion;
  Decoder? _episodeOwner;
  Future<List<Room>>? _parts;
  List<Room> _loadedParts = const [];
  bool _finished = false;
  bool get _offersParts => room.id.source == 'replay' &&
      (_loadedParts.length > 1 || session.info?.episodes != null);

  void _unbindEpisodes() {
    unawaited(_completion?.cancel());
    _completion = null;
    _episodeOwner = null;
    _loadedParts = const [];
    _parts = null;
    _finished = false;
  }

  void _attachEpisodes() {
    final player = session.active;
    if (identical(player,_episodeOwner)) return;
    _unbindEpisodes();
    if (player == null || !seekable) return;
    _episodeOwner = player;
    if (player is MediaCompletion) {
      _completion = (player as MediaCompletion).completed.listen((_) {
        if (mounted && identical(session.active,player)) unawaited(_ended(player));
      });
    }
    if (room.id.source == 'replay' && session.info?.episodes != null) {
      unawaited(_getEpisodes());
    }
  }

  Future<List<Room>> _getEpisodes() {
    final info = session.info;
    final loader = info?.episodes;
    if (loader == null) return Future.value([room]);
    return _parts ??= loader().then((list) {
      if (mounted && session.info == info && list.any((r) => r.id == room.id)) {
        setState(() => _loadedParts = list);
        return list;
      }
      return <Room>[];
    }).catchError((Object _) {
      if (mounted && session.info == info) _parts = null;
      return <Room>[];
    });
  }

  Future<void> _ended(Decoder player) async {
    if (_finished || leaving || session.stage != Stage.playing) return;
    _finished = true;
    timeline.currentState?.completed();
    if (timeline.currentState == null && room.id.source == 'replay') {
      widget.s.library.setPreference('resume.' + room.id.key,0);
    }
    final id = room.id;
    final list = await _getEpisodes();
    if (!mounted || leaving || room.id != id || !identical(session.active,player) ||
        session.stage != Stage.playing) return;
    final index = list.indexWhere((item) => item.id == id);
    if (index >= 0 && index+1 < list.length && !locked && !floating &&
        widget.s.library.preference('replayAutoNext') != false &&
        ModalRoute.of(context)?.isCurrent == true) {
      notice(context,'开始播放第 ' + (index+2).toString() + ' 集');
      unawaited(switchTo(list[index+1]));
    } else {
      _reveal();
      setState(() {});
      notice(context,'已播放完毕');
    }
  }

  Future<void> _selectEpisode() async {
    if (!_offersParts) return;
    final info = session.info;
    _hide?.cancel();
    final list = await _getEpisodes();
    if (!mounted || session.info != info || ModalRoute.of(context)?.isCurrent != true) return;
    if (list.length < 2) {
      notice(context,list.isEmpty ? '分集读取失败，请重试' : '本场只有一段回放');
      _armHide();
      return;
    }
    final selected = await showModalBottomSheet<Room>(context:context,useSafeArea:true,
      isScrollControlled:true,showDragHandle:true,
      constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height * .81,maxWidth:620),
      builder:(_) => _EpisodeMenu(widget.s.library,list,room.id));
    if (!mounted || session.info != info) return;
    if (selected != null && selected.id != room.id) await switchTo(selected);
    if (mounted) _armHide();
  }

  Future<void> _toggleMedia() async {
    _policyOwner=null;
    if (_finished) {
      setState(() => _finished = false);
      await _retry();
    } else {
      await session.toggle();
    }
  }

  Future<void> _retry() {
    _advance.reset();
    return session.retry();
  }

  late final WatchSession session = WatchSession(
    widget.s.catalog,
    widget.s.library,
    () {
      final detached=widget.s.detachedPlayer;
      if (detached != null && widget.s.library.preference('standaloneMpvWindow')==true) {
        return detached();
      }
      final target = widget.s.player();
      if (target is DirectVideoOutput) {
        final surface = widget.s.television
            ? widget.s.televisionLayout && widget.s.library.preference('tvNativeSurfaceView') == true
            : PlaybackOutput(widget.s.operatingSystem,widget.s.library).useSurface;
        target.preferSurface(!mirror && surface);
      }
      return target;
    },
    () {
      if (mounted) {
        setState(() {});
        _updateWindow();
        if (_minimized || _outside || _policyOwner!=null) scheduleMicrotask(_applyMinimize);
        scheduleMicrotask(_syncListening);
        scheduleMicrotask(bindChat);
        _countTime();
        _advance.observe(session);
        _armHide();
      }
    },
    software: widget.s.software,
    initialVolume:()=>_effectiveLevel,
    initialTrim:()=>_trim,
    singleRoom:true,retireDecoder:_handoff(widget.s).retire,
  );
  Room get room => session.room ?? widget.initial;
  Timer? _hide;
  Timer? _sleepTimer;
  DateTime? _deadline, _notifiedDeadline;
  DialogRoute<int>? _warning;
  AppLifecycleListener? _sleepLifecycle;
  int _lastMinutes = 30;

  Future<void> _setTimer() async {
    final previous = _deadline;
    final value = await _durationPicker(context,title:'定时关闭',initial:_lastMinutes,
        running:previous,sleep:true);
    if (!mounted || value == null) return;
    if (value > 0) _lastMinutes = value;
    _scheduleSleep(value == 0 ? null : DateTime.now().add(Duration(minutes:value)));
    notice(context,value == 0 ? '本次定时已取消' : value.toString() + ' 分钟后暂停播放');
  }

  void _scheduleSleep(DateTime? end) {
    _sleepTimer?.cancel();
    if (end==null) _sleepListening=false;
    if (end!=_deadline && _warning!=null) {
      final warning=_warning!;
      _warning=null;
      if (warning.isActive) warning.navigator?.removeRoute(warning);
    }
    _notifiedDeadline = null;
    setState(() => _deadline = end);
    if (end != null) _tickSleep();
  }

  void _tickSleep() {
    _sleepTimer?.cancel();
    final end = _deadline;
    if (!mounted || leaving || end == null) return;
    final left = end.difference(DateTime.now());
    if (left <= Duration.zero) {
      _deadline = null;
      _sleepListening=false;
      _policyOwner=null;
      final route = _warning;
      _warning = null;
      if (route != null && route.isActive) route.navigator?.removeRoute(route);
      _rotation?.cancel();
      _rotation = null;
      _advance.reset();
      conversation.suspend();
      _hide?.cancel();
      controls = true;
      unawaited(session.sleep(keepPosition:seekable));
      notice(context,'已到定时时间，播放已暂停');
      return;
    }
    const warning = Duration(seconds:30);
    if (left > warning) {
      // Long timers are split so a clock correction or device wake is observed.
      final wait = left - warning;
      _sleepTimer = Timer(wait > const Duration(hours:6) ? const Duration(hours:6) : wait,_tickSleep);
      return;
    }
    if (_notifiedDeadline != end && _warning == null) {
      if (floating || locked || ModalRoute.of(context)?.isCurrent != true ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        _sleepTimer = Timer(left < const Duration(seconds:1) ? left : const Duration(seconds:1),_tickSleep);
        return;
      }
      _notifiedDeadline = end;
      unawaited(_showWarning(end));
    }
    _sleepTimer = Timer(left,_tickSleep);
  }

  Future<void> _showWarning(DateTime end) async {
    final route = DialogRoute<int>(context:context,barrierDismissible:false,
      builder:(_) => _SleepWarning(end));
    _warning = route;
    final result = await Navigator.of(context).push(route);
    if (_warning != route || !mounted) return;
    _warning = null;
    if (_deadline != end || result == null) return;
    _scheduleSleep(result == 0 ? null : end.add(Duration(minutes:result)));
  }

  StreamSubscription<WindowMode>? _windowEvents;
  bool floating = false, systemFull=false;
  void _updateWindow() {
    final playing = session.stage == Stage.playing;
    _publishPlayback();
    widget.s.window.active(
      this,
      on: playing,
      awake: !_onlySound && widget.s.library.preference('keepOn') != false,
      auto:
          !_onlySound && widget.s.library.preference('autoPip') == true &&
          !widget.s.television,
    );
  }

  CastTarget? _casting;
  Future<void> _cast() async {
    final info = session.info;
    if (info == null || info.lines.isEmpty) { notice(context,'等待媒体地址加载'); return; }
    _hide?.cancel();
    await showModalBottomSheet<void>(context:context,useSafeArea:true,isScrollControlled:true,
      constraints:BoxConstraints(maxWidth:600,maxHeight:MediaQuery.sizeOf(context).height * .86),
      builder:(_) => _ReceiverSheet(room,info,session.selected.clamp(0,info.lines.length-1),
        widget.s.receivers,_casting,(device) { if (mounted) setState(() => _casting = device); }));
    if (mounted) _armHide();
  }

  Future<void> _float() async {
    if (session.stage != Stage.playing) return;
    if (_canDock && (!widget.s.window.canFloat || !_usesSystemPip(widget.s.library))) {
      widget.dock!.minimize(this);
      return;
    }
    final ok = await widget.s.window.enter();
    if (!ok && mounted) {
      if (_canDock) {
        notice(context,'系统画中画未开启，已切换到应用内小窗');
        widget.dock!.minimize(this);
      } else {
        notice(context,'小窗未开启，请检查系统画中画权限');
      }
    }
  }

  int _trim=0;
  _DesktopFaderState? _volumeDrag;
  Timer? _volumeWrite;
  void queueVolume() {
    _volumeWrite?.cancel();
    _volumeWrite=Timer(const Duration(milliseconds:200),rememberVolume);
  }
  void rememberVolume() {
    _volumeWrite?.cancel();
    _volumeWrite=null;
    try { _audio.save(room.id,_effectiveLevel); }
    catch (_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if(mounted && !leaving) notice(context,'音量未保存');
      });
    }
  }
  bool _minimized=false,_changingPause=false;
  Decoder? _policyOwner;
  Future<void> _applyMinimize() async {
    if (_changingPause || !mounted || leaving) return;
    final current=session.active;
    if (!identical(current,_policyOwner)) _policyOwner=null;
    if (current==null) return;
    final stop=_needsSilence;
    if (stop && session.stage==Stage.playing && _policyOwner==null) {
      _policyOwner=current;
    } else if (!stop && _policyOwner==current && session.stage==Stage.paused) {
      _policyOwner=null;
    } else {
      return;
    }
    _changingPause=true;
    try {
      await session.toggle();
    } finally {
      _changingPause=false;
      if (mounted && !leaving && (_needsSilence!=stop || current!=session.active)) {
        scheduleMicrotask(_applyMinimize);
      }
    }
  }
  void _windowChanged(WindowMode mode) {
    if (!mounted) return;
    if (mode==WindowMode.minimized || mode==WindowMode.restored) {
      _minimized=mode==WindowMode.minimized;
      unawaited(_applyMinimize());
      return;
    }
    setState((){
      floating=mode==WindowMode.floating;
      systemFull=mode==WindowMode.fullscreen;
    });
    _countTime();
    if (mode==WindowMode.floating) _input.reset(brightness:true);
    if (mode==WindowMode.dismissed && widget.s.library.preference('pipPause')==true) {
      _policyOwner=null;
      if (session.stage==Stage.playing) unawaited(session.toggle());
    } else if (_mobileHost) {
      _policyChanged();
    }
    if (mode == WindowMode.normal && !locked) {
      if (full) _applyRotation();
      _reveal();
      _advance.observe(session);
    }
  }

  bool dragging = false, _choosing = false;
  final _cinemaFocus = FocusNode(debugLabel: 'Player canvas');
  void _armHide() {
    _hide?.cancel();
    if (!mounted ||
        !controls ||
        locked ||
        dragging || _volumeDrag!=null ||
        session.stage != Stage.playing)
      return;
    _hide = Timer(const Duration(seconds: 4), () {
      if (!mounted || locked || _volumeDrag!=null || dragging || session.stage != Stage.playing || !controls)
        return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      final refocus = _cinemaFocus.hasFocus;
      setState(() => controls = false);
      if (refocus) _cinemaFocus.requestFocus();
    });
  }

  void _reveal() {
    if (!mounted || locked) return;
    if (!controls) setState(() => controls = true);
    _armHide();
  }

  KeyEventResult _wake(FocusNode node, KeyEvent event) {
    final keyboard=HardwareKeyboard.instance;
    if (locked || keyboard.isControlPressed || keyboard.isMetaPressed || keyboard.isAltPressed ||
        keyboard.isShiftPressed || _typing() || ModalRoute.of(context)?.isCurrent!=true) {
      return KeyEventResult.ignored;
    }
    if (event is KeyRepeatEvent && seekable && _cinemaFocus.hasPrimaryFocus &&
        (event.logicalKey == LogicalKeyboardKey.arrowLeft || event.logicalKey == LogicalKeyboardKey.arrowRight)) {
      timeline.currentState?.jump(event.logicalKey == LogicalKeyboardKey.arrowLeft ? -10 : 10);
      _reveal();
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (widget.s.televisionLayout && !seekable && !floating &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft && (_cinemaFocus.hasPrimaryFocus || !controls)) {
      unawaited(_chooseStation());
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.contextMenu) {
      _reveal();
      if (_offersParts) { unawaited(_selectEpisode()); } else { menu(RoomAction.more); }
      return KeyEventResult.handled;
    }
    if (seekable && _cinemaFocus.hasPrimaryFocus && event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _reveal();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && controls && !locked && ModalRoute.of(context)?.isCurrent == true) {
          timeline.currentState?.focusActions();
        }
      });
      return KeyEventResult.handled;
    }
    if (seekable && _offersParts && _cinemaFocus.hasPrimaryFocus && event.logicalKey == LogicalKeyboardKey.arrowUp) {
      unawaited(_selectEpisode());
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.f11 && widget.s.desktop!=null) {
      unawaited(_systemVideo());
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyF) {
      _reveal();
      menu(RoomAction.full);
      return KeyEventResult.handled;
    }
    if (widget.s.desktop!=null && _cinemaFocus.hasPrimaryFocus &&
        (event.logicalKey==LogicalKeyboardKey.arrowUp || event.logicalKey==LogicalKeyboardKey.arrowDown)) {
      _changeGain((muted?0.0:volume)+(event.logicalKey==LogicalKeyboardKey.arrowUp?5:-5));
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyM) {
      _toggleSilence();
      return KeyEventResult.handled;
    }
    if (seekable &&
        _cinemaFocus.hasPrimaryFocus &&
        (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
            event.logicalKey == LogicalKeyboardKey.arrowRight)) {
      _reveal();
      timeline.currentState?.jump(
        event.logicalKey == LogicalKeyboardKey.arrowLeft ? -10 : 10,
      );
      return KeyEventResult.handled;
    }
    final wake = {
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.select,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.space,
    };
    if (!wake.contains(event.logicalKey)) return KeyEventResult.ignored;
    if (!controls) {
      _reveal();
      return KeyEventResult.handled;
    }
    _armHide();
    if (_cinemaFocus.hasPrimaryFocus &&
        {
          LogicalKeyboardKey.select,
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.space,
        }.contains(event.logicalKey)) {
      unawaited(_toggleMedia());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool get seekable => room.finitePlayback;
  final timeline = GlobalKey<_TimelineControlsState>();
  bool full = false, locked = false, controls = true, leaving = false;
  late bool chat = widget.s.library.preference('localOverlay') != false && widget.s.library.preference('hideDanmaku') != true;
  late bool showNames = widget.s.library.preference('showChatNames') != false;
  late bool showGifts = widget.s.library.preference('showChatGifts') != false;
  late bool flyGifts = widget.s.library.preference('danmakuShowGifts') == true;
  late bool valuable = widget.s.library.preference('chatGiftsAboveTier') == true;
  late bool showYuan = widget.s.library.preference('giftValueInYuan') == true;

  late bool _quickHighlights = widget.s.library.preference('showFullscreenSuperChat') != false;
  late bool _scrollChat = widget.s.library.preference('danmakuScrollEnabled') != false;
  late bool _topChat = widget.s.library.preference('danmakuTopEnabled') == true;
  late bool _bottomChat = widget.s.library.preference('danmakuBottomEnabled') == true;
  late bool _listChat = widget.s.library.preference('danmakuListEnabled') == true;
  late int _fixedSeconds = preferenceRules['danmakuFixedSeconds']!.normalize(
    widget.s.library.preference('danmakuFixedSeconds')) as int;
  late int _listRows = preferenceRules['danmakuListRows']!.normalize(
    widget.s.library.preference('danmakuListRows')) as int;
  late bool _listCards = widget.s.library.preference('danmakuListStyle') == 'card';
  late String _listSpacing = preferenceRules['danmakuListLineSpacing']!.normalize(
    widget.s.library.preference('danmakuListLineSpacing')) as String;
  late int _listSize = preferenceRules['danmakuListFontSize']!.normalize(
    widget.s.library.preference('danmakuListFontSize')) as int;

  Future<void> _insights([int tab = 0]) async {
    final source = widget.s.catalog.all.where((item) => item.id == room.id.source).firstOrNull;
    await showModalBottomSheet<void>(context:context,useSafeArea:true,isScrollControlled:true,
      constraints:const BoxConstraints(maxWidth:670),showDragHandle:true,
      builder:(_) => FractionallySizedBox(heightFactor:.8,child:
        _Insights(conversation,widget.s.library,source?.title ?? room.id.source,section:tab)));
    if (mounted) _armHide();
  }

  Widget _compactChat({bool stacked = false}) => IgnorePointer(child:RepaintBoundary(
    child:LayoutBuilder(builder:(context,box) {
      final textSize = _listSize > 0 ? _listSize.toDouble() : box.maxWidth < 600 ? 13.0 : 16.0;
      final gap = switch (_listSpacing) {'compact' => 2.0,'loose' => 8.0,_ => 4.0};
      final rowHeight = MediaQuery.textScalerOf(context).scale(textSize) * 1.45 + gap + (_listCards ? 8 : 2);
      final top = box.maxHeight >= 260 ? 60.0 : 12.0;
      final bottom = controls ? (seekable ? 104.0 : 68.0) : 14.0;
      final count = ((box.maxHeight - top - bottom)/rowHeight).floor().clamp(0,_listRows);
      if (count == 0) return const SizedBox.shrink();
      return Padding(padding:EdgeInsets.fromLTRB(8,top,12,bottom),
        child:Align(alignment:stacked ? Alignment.bottomLeft : Alignment.bottomRight,
          child:SizedBox(width:math.min(340.0,box.maxWidth*(stacked ? .79 : .55)),
            child:ValueListenableBuilder<int>(valueListenable:revision,builder:(ctx,_,_) {
              final rows = conversation.messages.toList().reversed.where(_visibleMessage).take(count).toList().reversed;
              return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:stacked ? CrossAxisAlignment.start : CrossAxisAlignment.end,children:[
                for (final entry in rows) SizedBox(key:ObjectKey(entry),height:rowHeight,child:Align(alignment:stacked ? Alignment.centerLeft : Alignment.centerRight,
                  child:DecoratedBox(decoration:BoxDecoration(
                    color:Colors.black.withValues(alpha:_listCards ? .58 : .36),borderRadius:BorderRadius.circular(7)),
                    child:Padding(padding:EdgeInsets.symmetric(horizontal:7,vertical:_listCards ? 3 : 0),
                      child:Text.rich(TextSpan(children:[
                        if (showNames && entry.author.isNotEmpty) TextSpan(text:entry.author + '  '),
                        _chatContent(entry,widget.s.covers,textOnly:_plainChat,size:textSize*1.15),
                      ]),
                        maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:Colors.white,
                          height:1.25,fontSize:textSize)))))),
              ]);
            }))));
    }),
  ));

  bool _visibleMessage(ChatEvent event) {
    if (event.kind != ChatKind.gift) return true;
    if (!showGifts) return false;
    final price = event.gift?.estimatedYuan;
    return !valuable || price == null || price >= 10;
  }
  double volume = 100;
  bool muted = false;
  int _lookRevision=0;
  late double font=DanmakuLook.readMetric(widget.s.library,'danmakuFontSize');
  late double speed=DanmakuLook.readMetric(widget.s.library,'danmakuSpeed');

  void _readLook() {
    final db=widget.s.library;
    _lookRevision++;
    _area=DanmakuLook.readMetric(db,'danmakuArea');
    _opacity=DanmakuLook.readMetric(db,'danmakuOpacity');
    _plainChat=db.preference('noEmojiMode')==true;
    _stroke=db.preference('enableDanmakuStroke')!=false;
    font=DanmakuLook.readMetric(db,'danmakuFontSize');
    speed=DanmakuLook.readMetric(db,'danmakuSpeed');
    if (widget.s.televisionLayout) {
      font=(double.tryParse(db.preference('tvFont').toString())??20.0).clamp(10,60).toDouble();
      speed=(double.tryParse(db.preference('tvSpeed').toString())??95.0).clamp(20,400).toDouble();
    }
  }
  BoxFit fit = BoxFit.contain;
  bool mirror = false;
  @override
  void initState() {
    super.initState();
    mirror = widget.s.library.preference('mirror') == true;
    fit=_savedFit(widget.s.library);
    _readLook();
    FocusManager.instance.addListener(_armHide);
    _restoreAudio(widget.initial.id);
    _windowEvents = widget.s.window.modes.listen(_windowChanged);
    _initListening();
    final state = WidgetsBinding.instance.lifecycleState;
    _front = state == AppLifecycleState.resumed;
    _hidden = state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
    _visibility = AppLifecycleListener(onStateChange:(state) {
      _front = state == AppLifecycleState.resumed;
      if (!_front) _input.reset(brightness:true);
      _onVisibility(state);
      _countTime();
    });
    _sleepLifecycle = AppLifecycleListener(onResume:() {
      if (_deadline != null) _tickSleep();
    });
    _playingFile=widget.s.recorder.holdPlayback(widget.initial);
    session.enter(widget.initial);
  }

  @override
  void dispose() {
    if(_volumeWrite!=null || _volumeDrag!=null) rememberVolume();
    _volumeDrag=null;
    _rotation?.cancel();
    _watchGeometry(null);
    _unbindEpisodes();
    _sleepLifecycle?.dispose();
    _visibility?.dispose();
    _hideTransition?.cancel();
    _local.dispose();
    _sleepTimer?.cancel();
    _advance.dispose();
    _windowEvents?.cancel();
    _input.dispose();
    unawaited(widget.s.screen?.leaveVideo(this));
    widget.s.desktop?.restoreVideo();
    final controls=widget.s.window;
    _displayRateFor(widget.s).playing(this,null);
    if (controls is PhonePlayback) controls.playback(this,null);
    widget.s.window.active(this, on: false, auto: false, awake: false);
    FocusManager.instance.removeListener(_armHide);
    _hide?.cancel();
    _cinemaFocus.dispose();
    final release=_playingFile;
    _playingFile=null;
    unawaited(session.dispose().whenComplete(() {release?.call();}));
    conversation.close();
    revision.dispose();
    input.close();
    super.dispose();
  }

  int _audioIntent=0;
  Future<void> applyVolume() async {
    final target=session.active;
    if(target==null) return;
    final revision=++_audioIntent;
    var applied=false;
    try { applied=await session.adjustAudio(); } catch (_) {}
    if(!mounted || leaving || revision!=_audioIntent || session.active!=target) return;
    if(!applied && _reportedTrim!=(_trim,target)) {
      _reportedTrim=(_trim,target);
      notice(context,'当前输出未完整应用音量设置');
    }
  }
  (int,Decoder)? _reportedTrim;

  void _setFader(double level) {
    if(!mounted || leaving || locked) return;
    setState(()=>_changeLevel(level));
    unawaited(applyVolume());
  }
  Future<void> _enterLevel() async {
    final id=room.id;
    final value=await enterVolume(context);
    if(!mounted || leaving || id!=room.id || value==null) return;
    _setFader(value.toDouble());
    rememberVolume();
    _reveal();
  }

  Future<int?> enterVolume(BuildContext context) async {
    var value = _effectiveLevel.round().toString();
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) {
        void submit(String text) {
          final v = int.tryParse(text);
          if (v != null) Navigator.pop(ctx, v.clamp(0, 100));
        }

        return AlertDialog(
          title: const Text('播放器音量'),
          content: TextFormField(
            autofocus: true,
            initialValue: value,
            onChanged: (text) => value = text,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(3),
            ],
            decoration: const InputDecoration(
              helperText: '0–100，更高响度请调整房间增益',
              suffixText: '%',
            ),
            onFieldSubmitted: submit,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const AstraText('取消'),
            ),
            FilledButton(
              onPressed: () => submit(value),
              child: const AstraText('应用'),
            ),
          ],
        );
      },
    );

    return result;
  }

  Future<void> details() async {
    final next = await _details(context, widget.s, room,chat:conversation);
    if (!mounted) return;
    setState(() {});
    if (next == null) return;
    if (next.id.source == 'replay' && room.id.source != 'replay') liveParent = room;
    await switchTo(next);
  }

  int remoteGeneration = 1;
  void exitRemote() {
    leaving = true;
    remoteGeneration++;
  }
  void changeRemoteVolume(double? value,bool toggle) {
    setState(() {
      if (toggle) {
        muted = !muted;
      } else {
        _changeLevel(value!.clamp(0,1) * 100);
      }
    });
    rememberVolume();
    _indicateSound();
  }
  Room? _interruptedFrom;
  bool get interruptible => mounted && !locked && !floating && !leaving &&
      _rotation == null && _deadline == null && RoomQueue.eligible(room) &&
      (session.stage == Stage.playing || session.stage == Stage.failed) &&
      ModalRoute.of(context)?.isCurrent == true;

  void interrupt(Room next) {
    if (room.id == next.id) return;
    _interruptedFrom ??= room;
    _advance.reset();
    notice(context,'观看计划已打开 ' + next.name + '，返回可继续观看原直播间');
    unawaited(switchTo(next,interrupting:true));
  }

  Future<void> switchTo(Room next,{bool automatic = false,bool interrupting = false}) async {
    if (!mounted || next.id == room.id && room.chatRoom==next.chatRoom &&
        next.timeshift?.start == room.timeshift?.start) return;
    if(_volumeWrite!=null || _volumeDrag!=null) rememberVolume();
    _unbindEpisodes();
    _watchGeometry(null);
    _reportedTrim=null;
    _appliedSound=null;
    _videoW = _videoH = 0;
    _input.reset();
    _chatShare=null;
    remoteGeneration++;
    if (!interrupting || next.id == _interruptedFrom?.id) _interruptedFrom = null;
    if (!automatic) _advance.reset();
    if (next.id.source != 'replay') liveParent = null;
    conversation.close();
    _restored = null;
    _local.endCombo();
    _effects.currentState?.clear();
    _dropPress();
    _contacts.clear();
    _flight = GlobalKey<_FlightCanvasState>();
    conversation = _newConversation();
    special = false;
    _restoreAudio(next.id);
    controls = true;
    final previousFile=_playingFile;
    _playingFile=widget.s.recorder.holdPlayback(next);
    try {
      final opening=session.enter(next);
      if (full && !floating && _roomPicture.choice!=RoomAxis.automatic) _applyRotation();
      await opening;
    } finally { previousFile?.call(); }
  }

  Room? liveParent;
  bool get canReplay =>
      (widget.s.catalog.lookup('replay', Capability.replay) as ReplayDirectory)
          .sites
          .contains(room.id.source);
  Future<void> archives() async {
    final creator = liveParent ?? room;
    final selection = await Navigator.push<Room>(
      context,
      MaterialPageRoute(builder: (_) => _Archives(widget.s, creator: creator)),
    );
    if (!mounted || selection == null) return;
    liveParent = creator;
    await switchTo(selection);
  }

  Future<void> toLive() async {
    final original = liveParent;
    if (original != null) {
      liveParent = null;
      await switchTo(original);
    }
  }

  void follow() {
    final lib = widget.s.library;
    lib.favorite(room, !lib.follows(room.id));
    setState(() {});
  }

  void back() {
    if (leaving) return;
    if (_inApp) { widget.dock!.close();return; }
    if (locked) {
      setState(() => locked = false);
      _armHide();
      return;
    }
    if (widget.s.desktop!=null && (systemFull || floating)) {
      widget.s.desktop!.restoreVideo();
      return;
    }
    if (full) {
      _setFull(false);
      return;
    }
    if (room.timeshift != null) {
      _selectShow(null);
      return;
    }
    final resume = _interruptedFrom;
    if (resume != null) {
      setState(() => _interruptedFrom = null);
      unawaited(switchTo(resume));
      return;
    }
    if (_dockOnBack) {
      widget.dock!.minimize(this);
      return;
    }
    leaving = true;
    Navigator.pop(context);
  }

  void send(String value) {
    final v = value.trim();
    if (v.isEmpty) return;
    if (!_local.enabled) {
      notice(context,'请先在本地互动设置中启用');
      return;
    }
    if (v.characters.length > 120) {
      notice(context, '弹幕最长 120 字');
      return;
    }
    try {
      _useRecord(_local.chat(room,v));
    } catch (_) {
      notice(context,'本机存储出错，弹幕未保存');
    }
  }

  Future<void> _visitRoom() async {
    final id = room.id, page = room.id.publicPage;
    if (page == null) return;
    try {
      if (await widget.s.visitRoom?.call(id) == true) return;
    } catch (_) { /* A TV may have no registered browser. */ }
    if (!mounted || room.id != id) return;
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const Text('直播间网页'),content:SelectableText(page.toString()),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('返回')),
        FilledButton(onPressed:() async {
          try {
            await Clipboard.setData(ClipboardData(text:page.toString()));
            if (ctx.mounted) Navigator.pop(ctx);
          } catch (_) {
            if (ctx.mounted) notice(ctx,'请手动复制直播间链接');
          }
        },child:const AstraText('复制链接')),
      ]));
  }

  Future<void> _showMetrics() async {
    if(!mounted || leaving || floating || widget.s.televisionLayout) return;
    _hide?.cancel();
    await _roomSheet<void>(context,_MediaInfo(session),
        videoEnd:_videoBottom(),label:'关闭播放信息');
    if(mounted && !leaving) { _cinemaFocus.requestFocus(); _reveal(); }
  }

  void menu(RoomAction action) async {
    _armHide();
    switch (action) {
      case RoomAction.audio:
        _toggleListening();
        return;
      case RoomAction.playPause:
        await _toggleMedia();
        return;
      case RoomAction.refresh:
      case RoomAction.retry:
        await _retry();
        return;
      case RoomAction.full:
        if (systemFull || floating) {
          widget.s.desktop?.restoreVideo();
          return;
        }
        _setFull(!full);
        return;
      case RoomAction.toggleChat:
        setState(() => chat = !chat);
        widget.s.library.setPreference('localOverlay', chat);
        if (chat) widget.s.library.setPreference('hideDanmaku',false);
        return;
      case RoomAction.quality:
      case RoomAction.lines:
        await _pickMedia(action==RoomAction.quality);
        return;
      case RoomAction.compose:
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (ctx) => SafeArea(
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: LocalMessageBar(
                onTools:() {
                  Navigator.pop(ctx);
                  unawaited(_interact());
                },
                onSend: (text) {
                  send(text);
                  Navigator.pop(ctx);
                },
              ),
            ),
          ),
        );
        return;
      case RoomAction.chatSettings:
      case RoomAction.more:
        final local = action == RoomAction.chatSettings;
        await showModalBottomSheet<void>(
          context: context,
          useSafeArea: true,
          showDragHandle: true,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, redraw) {
              void update(VoidCallback op) {
                setState(op);
                redraw(() {});
              }

              return ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                children: [
                  Text(
                    local ? '弹幕设置' : '播放设置',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  if (local) ...[
                    for (final entry in const ['本场弹幕统计','醒目留言历史与统计','连接诊断与重连设置'].indexed)
                      ListTile(title:Text(entry.$2),trailing:const Icon(Icons.chevron_right),onTap:() {
                        Navigator.pop(ctx);
                        unawaited(_insights(entry.$1));
                      }),
                    SwitchListTile(title:const AstraText('上舰和开会员进醒目留言'),
                      subtitle:const Text('关闭后移除本场会员卡片，保留其他醒目留言'),
                      value:conversation.includeMembership,onChanged:(value) {
                        update(()=>conversation.setMembership(value));
                      }),
                    SwitchListTile(title:const Text('全屏显示醒目留言入口'),value:_quickHighlights,onChanged:(v) {
                      update(() => _quickHighlights = v);
                      widget.s.library.setPreference('showFullscreenSuperChat',v);
                    }),
                    for (final kind in [
                      ('滚动弹幕','danmakuScrollEnabled',_scrollChat),
                      ('顶部固定弹幕','danmakuTopEnabled',_topChat),
                      ('底部固定弹幕','danmakuBottomEnabled',_bottomChat),
                      ('全屏右侧弹幕列表','danmakuListEnabled',_listChat),
                    ])
                      SwitchListTile(title:Text(kind.$1),value:kind.$3,onChanged:(v) {
                        update(() {
                          switch (kind.$2) {
                            case 'danmakuScrollEnabled':_scrollChat = v;
                            case 'danmakuTopEnabled':_topChat = v;
                            case 'danmakuBottomEnabled':_bottomChat = v;
                            case 'danmakuListEnabled':_listChat = v;
                          }
                        });
                        _applyFlights(kind.$2,v);
                      }),
                    if (_topChat || _bottomChat) ...[
                      ListTile(title:const AstraText('固定弹幕停留时间'),trailing:Text(_fixedSeconds.toString() + ' 秒')),
                      Slider(min:3,max:15,divisions:12,value:_fixedSeconds.toDouble(),
                        onChanged:(v) => update(() => _fixedSeconds = v.round()),
                        onChangeEnd:(v) => _applyFlights('danmakuFixedSeconds',v.round())),
                    ],
                    ListTile(title:const AstraText('竖屏全屏弹幕布局'),
                      subtitle:const Text('仅影响竖屏全屏播放'),
                      trailing:PopupMenuButton<bool>(initialValue:_stacked,
                        onSelected:(v) {
                          update(() => _stacked = v);
                          widget.s.library.setPreference('portraitFullscreenDanmakuLayout',v ? 'stacked' : 'rolling');
                        },
                        itemBuilder:(_) => const [
                          PopupMenuItem(value:false,child:AstraText('滚动')),
                          PopupMenuItem(value:true,child:Text('左下角堆叠')),
                        ],child:Padding(padding:const EdgeInsets.symmetric(vertical:14,horizontal:4),
                          child:Text(_stacked ? '左下角堆叠 ▾' : '滚动 ▾')))),
                    ListTile(title:const Text('竖屏直播弹幕'),
                      subtitle:const Text('按实际视频方向生效'),
                      trailing:PopupMenuButton<String>(initialValue:_portraitChat,
                        onSelected:(v) {
                          update(() => _portraitChat = v);
                          widget.s.library.setPreference('portraitDanmakuMode',v);
                        },itemBuilder:(_) => [
                          for (final opt in _portraitModes.entries)
                            PopupMenuItem(value:opt.key,child:Text(opt.value)),
                        ],child:Padding(padding:const EdgeInsets.symmetric(vertical:14,horizontal:4),
                          child:Text((_portraitModes[_portraitChat] ?? '跟随全局') + ' ▾')))),
                    if (_listChat || _stacked) ...[
                      SwitchListTile(title:const Text('列表卡片底色'),value:_listCards,onChanged:(v) {
                        update(() => _listCards = v);
                        widget.s.library.setPreference('danmakuListStyle',v ? 'card' : 'compact');
                      }),
                      ListTile(title:const AstraText('列表行数'),trailing:Text(_listRows.toString())),
                      Slider(min:1,max:6,divisions:5,value:_listRows.toDouble(),
                        onChanged:(v) => update(() => _listRows = v.round()),
                        onChangeEnd:(v) => widget.s.library.setPreference('danmakuListRows',v.round())),
                      ListTile(title:const Text('列表字号'),trailing:Text(_listSize == 0 ? '自动' : _listSize.toString())),
                      Slider(min:11,max:22,divisions:11,value:_listSize == 0 ? 11 : _listSize.toDouble(),
                        onChanged:(v) => update(() => _listSize = v.round() == 11 ? 0 : v.round()),
                        onChangeEnd:(_) => widget.s.library.setPreference('danmakuListFontSize',_listSize)),
                      Wrap(spacing:8,children:[
                        for (final item in const {'compact':'紧凑','standard':'标准','loose':'宽松'}.entries)
                          ChoiceChip(label:Text(item.value),selected:_listSpacing == item.key,onSelected:(_) {
                            update(() => _listSpacing = item.key);
                            widget.s.library.setPreference('danmakuListLineSpacing',item.key);
                          }),
                      ]),
                    ],
                    ListTile(
                      title: const AstraText('屏蔽管理'),
                      leading: const Icon(Icons.shield_outlined),
                      trailing: const Icon(Icons.chevron_right),
                      subtitle: Text('本场已屏蔽 ' + (conversation.filter?.blocked ?? 0).toString() + ' 条'),
                      onTap:() {
                        Navigator.of(ctx).pop();
                        Navigator.of(context).push(MaterialPageRoute<void>(builder:(_) =>
                          _Shield(widget.s.library,session:conversation,onChange:_refreshMarks)));
                      },
                    ),
                    SwitchListTile(
                      title: const Text('在聊天列表显示昵称'),
                      value: showNames,
                      onChanged: (value) {
                        update(() => showNames = value);
                        widget.s.library.setPreference('showChatNames',value);
                      },
                    ),
                    SwitchListTile(
                      title: const AstraText('在聊天列表显示礼物'),
                      value: showGifts,
                      onChanged: (value) {
                        update(() => showGifts = value);
                        widget.s.library.setPreference('showChatGifts', value);
                      },
                    ),
                    if (showGifts) ...[
                      SwitchListTile(
                        title: const Text('只显示高价值礼物'),
                        subtitle: const Text('约 10 元起，保留平台未提供价格的礼物'),
                        value: valuable,
                        onChanged: (value) {
                          update(() => valuable = value);
                          widget.s.library.setPreference('chatGiftsAboveTier', value);
                        },
                      ),
                      SwitchListTile(
                        title: const Text('用人民币估算礼物价值'),
                        subtitle: const Text('仅供参考，实际金额以平台为准'),
                        value: showYuan,
                        onChanged: (value) {
                          update(() => showYuan = value);
                          widget.s.library.setPreference('giftValueInYuan', value);
                        },
                      ),
                    ],
                    SwitchListTile(
                      title: const AstraText('飞行弹幕显示礼物'),
                      value: flyGifts,
                      onChanged: (value) {
                        update(() => flyGifts = value);
                        widget.s.library.setPreference('danmakuShowGifts', value);
                      },
                    ),
                    SwitchListTile(title:const Text('点击画面弹幕管理'),
                      value:_tapFlights,onChanged:(v) {
                        update(() => _tapFlights=v);
                        _applyFlights('enableDanmakuTapInteraction',v);
                      }),
                    SwitchListTile(title:const AstraText('按住飞行弹幕让它停住'),
                      value:_holdFlights,onChanged:(v) {
                        update(() => _holdFlights=v);
                        _applyFlights('holdDanmakuOnPress',v);
                      }),
                    SwitchListTile(title:const Text('长按画面弹幕管理'),
                      value:_pressFlights,onChanged:(v) {
                        update(() => _pressFlights=v);
                        _applyFlights('enableDanmakuLongPressInteraction',v);
                      }),
                    SwitchListTile(title:const Text('暂停播放时暂停弹幕'),
                      value:_pauseFlights,onChanged:(v) {
                        update(() => _pauseFlights=v);
                        _applyFlights('danmakuPausedBehavior',v ? 'pause' : 'continue');
                      }),
                    SwitchListTile(title:const Text('反向滚动'),
                      value:_reverse,onChanged:(v) {
                        update(() => _reverse=v);
                        _applyFlights('danmakuReverse',v);
                      }),
                    SwitchListTile(title:const Text('弹幕纯文字模式'),
                      subtitle:const Text('隐藏画面中的平台表情，聊天列表保留文字'),
                      value:_plainChat,onChanged:(v) {
                        update(() => _plainChat=v);
                        _applyFlights('noEmojiMode',v);
                      }),
                    if (widget.s.window.canFloat)
                      ListTile(title:const Text('小窗弹幕样式和密度'),
                        trailing:const Icon(Icons.chevron_right),
                        onTap:() async {
                          await _openPipAppearance(ctx,widget.s.library);
                          if (!mounted || !ctx.mounted) return;
                          update(() {});
                          _flight.currentState?.configure();
                        }),
                    SwitchListTile(title:const Text('文字描边'),
                      value:_stroke,onChanged:(v) {
                        update(() => _stroke=v);
                        _applyFlights('enableDanmakuStroke',v);
                      }),
                    ListTile(title:const Text('弹幕样式模板'),
                      subtitle:const Text('精简、舒适、密集或我的模板'),
                      trailing:const Icon(Icons.chevron_right),
                      onTap:() async {
                        if (!await _chooseLook(ctx,widget.s) || !mounted || !ctx.mounted) return;
                        update(_readLook);
                        _flight.currentState?.configure();
                      }),
                    _OverlayMetrics(widget.s.library,_applyFlights,key:ValueKey(_lookRevision)),
                    ListTile(title:const Text('弹幕区域'),trailing:Text((_area*100).round().toString() + '%')),
                    Slider(value:_area,divisions:20,onChanged:(v) => update(() => _area=v),
                      onChangeEnd:(v) => _applyFlights('danmakuArea',v)),
                    ListTile(title:const AstraText('不透明度'),trailing:Text((_opacity*100).round().toString() + '%')),
                    Slider(value:_opacity,divisions:20,onChanged:(v) => update(() => _opacity=v),
                      onChangeEnd:(v) => _applyFlights('danmakuOpacity',v)),
                    ListTile(
                      title: const AstraText('字号'),
                      trailing: Text(font.round().toString()),
                    ),
                    Slider(
                      value: font,
                      min: 10,
                      max: 60,
                      divisions: 50,
                      onChanged: (v) => update(() => font = v),
                      onChangeEnd: (v) =>
                          widget.s.televisionLayout ? widget.s.library.setPreference('tvFont',v.round().toString()) :
                              widget.s.library.setPreference('overlaySize',v),
                    ),
                    ListTile(
                      title: const Text('速度'),
                      trailing: Text(speed.round().toString() + ' 像素/秒'),
                    ),
                    Slider(
                      value: speed,
                      min: 20,
                      max: 400,
                      onChanged: (v) => update(() => speed = v),
                      onChangeEnd: (v) =>
                          widget.s.televisionLayout ? widget.s.library.setPreference('tvSpeed',v.round().toString()) :
                              widget.s.library.setPreference('overlaySpeed',v),
                    ),
                  ] else ...[
                    if (_canPick)
                      ListTile(leading:const Icon(Icons.swap_horiz),title:const AstraText('切换直播间'),
                        onTap:() { Navigator.pop(ctx); unawaited(_switchPanel()); }),
                    if (!widget.s.televisionLayout)
                      ListTile(leading:const Icon(Icons.analytics_outlined),title:const AstraText('播放信息'),
                          subtitle:const Text('分辨率、编码、丢帧与缓冲'),
                          onTap:() { Navigator.pop(ctx); unawaited(_showMetrics()); }),
                    ListTile(leading:const Icon(Icons.access_time),title:const Text('播放信息显示'),
                      onTap:() async {
                        await _hudOptions(ctx,widget.s);
                        if (mounted) setState((){});
                      }),
                    if (widget.s.screen!=null && !widget.s.televisionLayout)
                      ListTile(leading:const Icon(Icons.crop_rotate),
                        title:const Text('当前房间画面识别'),subtitle:Text(_roomPicture.choice.title),
                        onTap:() async {
                          await _selectRoomAxis(ctx);
                          if (mounted && ctx.mounted) update((){});
                        }),
                    if (widget.s.screen!=null)
                      ListTile(leading:const Icon(Icons.screen_rotation_outlined),title:const Text('画面与方向'),
                        onTap:() async {
                          await _portraitChoices(ctx,widget.s,current:_roomPicture);
                          if(!mounted) return;
                          update((){
                            _chatShare=null;
                            _stacked=widget.s.library.preference('portraitFullscreenDanmakuLayout')=='stacked';
                          });
                          _publishPlayback();
                          if(full) _applyRotation();
                        }),
                    if (widget.s.desktop!=null && widget.s.library.preference('enableNewWindowPlay')!=false &&
                        !const {'file','direct','iptv'}.contains(room.id.source))
                      ListTile(leading:const Icon(Icons.launch),title:const Text('在独立窗口播放'),
                        onTap:(){
                          Navigator.pop(ctx);
                          unawaited(_openDesktop(context,widget.s,room:room));
                        }),
                    if (widget.s.desktop!=null && session.info!=null)
                      ListTile(leading:const Icon(Icons.open_in_new),title:const Text('在外部播放器中打开'),
                        subtitle:const Text('mpv 或 VLC · 将暂停本页播放'),onTap:(){
                          Navigator.pop(ctx);
                          unawaited(_externalPlayer(context,widget.s,session));
                        }),
                    if (!_onlySound && session.active is VideoFrameReader)
                      ListTile(leading:const Icon(Icons.photo_camera_outlined),title:const AstraText('保存视频帧'),
                        subtitle:const Text('PNG，不包含弹幕和控制栏'),onTap:(){
                          Navigator.pop(ctx);
                          unawaited(_input.frame());
                        }),
                    if (_input.lens.value.$1>1)
                      ListTile(leading:const Icon(Icons.zoom_out_map),title:const Text('还原视频画面'),
                        onTap:(){Navigator.pop(ctx);_input.resetLens();}),
                    if (room.id.source == 'iptv')
                      ListTile(leading:const Icon(Icons.calendar_month),title:const AstraText('查看节目单'),
                        onTap:() { Navigator.pop(ctx); unawaited(_guideSheet()); }),
                    if (full || widget.s.televisionLayout) ...[
                      ListTile(leading:const Icon(Icons.favorite_border),
                        title:Text(widget.s.library.follows(room.id) ? '取消关注' : '关注'),
                        onTap:() { Navigator.pop(ctx); follow(); }),
                      ListTile(leading:const Icon(Icons.lock_outline),title:const Text('锁定画面'),
                        onTap:() { Navigator.pop(ctx); setState(() => locked = true); }),
                    ],
                    ListTile(
                      leading:Icon(_casting == null ? Icons.cast : Icons.cast_connected),
                      title:const AstraText('DLNA 投屏'),
                      onTap:() {
                        Navigator.pop(ctx);
                        unawaited(_cast());
                      },
                    ),
                    if (_canListen)
                      ListTile(leading:Icon(_onlySound ? Icons.videocam_outlined : Icons.headphones),
                        title:Text(_onlySound?'恢复视频':'仅音频播放'),
                        onTap:(){Navigator.pop(ctx);menu(RoomAction.audio);}),
                    ListTile(
                      leading:const Icon(Icons.bedtime_outlined),
                      title:const AstraText('定时关闭'),
                      subtitle:Text(_deadline == null ? '暂停播放前 30 秒提醒' :
                        '预计 ' + _clockText(_deadline!.hour * 60 + _deadline!.minute) + ' 暂停播放'),
                      onTap:() {
                        Navigator.pop(ctx);
                        unawaited(_setTimer());
                      },
                    ),
                    if (RoomQueue.eligible(room)) ...[
                      ListTile(leading:const Icon(Icons.event_available_outlined),
                        title:const Text('观看计划'),onTap:() {
                          Navigator.pop(ctx);
                          _watchPlans(context,widget.s,room);
                        }),
                      ListTile(leading:const Icon(Icons.switch_video_outlined),
                        title:const Text('自动换台与轮播'),onTap:() {
                          Navigator.pop(ctx);
                          _switchSettings();
                        }),
                      ListTile(leading:Icon(_rotation == null ? Icons.playlist_play : Icons.stop_circle_outlined),
                        title:Text(_rotation == null ? '开始轮播' : '结束轮播'),onTap:() {
                          Navigator.pop(ctx);
                          _toggleRotation();
                        }),
                    ],
                    ListTile(
                      leading: const Icon(Icons.hub_outlined),
                      title: const Text('备注与关联直播间'),
                      onTap: () {
                        Navigator.pop(ctx);
                        details();
                      },
                    ),
                    if (!seekable && session.canBuffer && session.active is LiveBuffer &&
                        !_onlySound)
                      ListTile(leading:const Icon(Icons.replay),title:const AstraText('直播回退'),
                        subtitle:const Text('查看可回退范围或返回直播'),
                        onTap:() { Navigator.pop(ctx); unawaited(_rewindSheet(context,session)); }),
                    if (room.id.source == 'replay')
                      ListTile(leading:const Icon(Icons.hd_outlined),title:const Text('回放画质'),
                        onTap:() { Navigator.pop(ctx); menu(RoomAction.quality); }),
                    if (_offersParts)
                      ListTile(leading:const Icon(Icons.playlist_play),title:const Text('回放分集'),
                        onTap:() { Navigator.pop(ctx); unawaited(_selectEpisode()); }),
                    if (canReplay || liveParent != null)
                      ListTile(
                        leading: const Icon(Icons.video_library_outlined),
                        title: const AstraText('直播回放'),
                        onTap: () {
                          Navigator.pop(ctx);
                          archives();
                        },
                      ),
                    if (liveParent != null)
                      ListTile(
                        title: const AstraText('返回直播'),
                        onTap: () {
                          Navigator.pop(ctx);
                          toLive();
                        },
                      ),
                    if ((widget.s.window.canFloat || widget.dock!=null) && !widget.s.televisionLayout)
                      ListTile(
                        leading: const Icon(Icons.picture_in_picture_alt),
                        title: const AstraText('画中画'),
                        onTap: session.stage != Stage.playing
                            ? null
                            : () {
                                Navigator.pop(ctx);
                                _float();
                              },
                      ),
                    if (!seekable) _RecordAction(widget.s, session, row: true),
                    ListTile(
                      leading: IconButton(
                        tooltip: ClientWords.of(context,muted ? '取消静音' : '静音'),
                        icon: Icon(muted ? Icons.volume_off : Icons.volume_up),
                        onPressed: () {
                          _toggleSilence();
                          redraw((){});
                        },
                      ),
                      title: const Text('播放器音量'),
                      trailing: TextButton(
                        onPressed: () async {
                          final v = await enterVolume(ctx);
                          if (v == null || !ctx.mounted || !mounted) return;
                          update(()=>_changeLevel(v.toDouble()));
                          await applyVolume();
                          if (mounted) rememberVolume();
                          if (ctx.mounted) redraw(() {});
                        },
                        child: Text(_effectiveLevel.round().toString() + '%'),
                      ),
                    ),
                    Slider(
                      value: _effectiveLevel,
                      max: 100,
                      onChangeEnd: (_) => rememberVolume(),
                      onChanged: (v) {
                        update(()=>_changeLevel(v));
                        applyVolume().whenComplete(() {
                          if (ctx.mounted) redraw(() {});
                        });
                      },
                    ),
                    ListTile(
                      leading:const Icon(Icons.equalizer),
                      title:const AstraText('本房间音量增益'),
                      trailing:Text(_decibels(_trim)),
                      onTap:() async {
                        await _editTrim();
                        if(ctx.mounted) redraw((){});
                      },
                    ),
                    SwitchListTile(
                      title: const AstraText('水平镜像'),
                      value: mirror,
                      onChanged: (v) async {
                        final current = session.active;
                        if (v && current is DirectVideoOutput) {
                          try { await current.useTexture(); } catch (_) {
                            if (ctx.mounted) notice(ctx,'切换视频输出失败，请稍后重试');
                            return;
                          }
                        }
                        if (mounted && ctx.mounted) {
                          widget.s.library.setPreference('mirror',v);
                          update(() => mirror=v);
                        }
                      },
                    ),
                    _fitControl(ctx,widget.s.library,widget.s.televisionLayout,(next) {
                      if(mounted && ctx.mounted) update(()=>fit=next);
                    }),
                  ],
                ],
              );
            },
          ),
        );
        if (mounted) _advance.observe(session);
        return;
      default:
        return;
    }
  }

  Widget bar(bool cinema) {
    final lines = session.info?.lines;
    final current = lines == null ? null : lines[session.selected];
    final routeIndex =
        session.info?.routes.keys.toList().indexOf(
          session.info!.currentRoute,
        ) ??
        -1;
    final quality=current?.quality??'画质';
    final line='线路 '+(routeIndex<0?session.selected+1:routeIndex+1).toString();
    final buttons=LiveControlBar(
      mergedPicker:_splitPickers?null:_mergedStream(quality,line,onVideo:true),
      showPickers:cinema || _pickInVideo,
      quality:quality,line:line,
      paused: session.stage == Stage.paused,
      full: cinema,
      showChat: chat,
      onAction: menu,
    );
    if (widget.s.desktop==null) return buttons;
    return LayoutBuilder(builder:(ctx,box)=>box.maxWidth<796?buttons:
      Row(children:[Expanded(child:buttons),_DesktopFader(this,key:ValueKey(room.id))]));
  }

  Widget video(bool cinema) => Focus(
    focusNode: _cinemaFocus,
    autofocus: true,
    onKeyEvent: _wake,
    child: MouseRegion(
      onHover: (_) => _reveal(),
      cursor: controls ? MouseCursor.defer : SystemMouseCursors.none,
      child: _picture(cinema),
    ),
  );

  Widget _picture(bool cinema) {
    final player = session.active;
    final portraitFull = cinema && !floating && MediaQuery.orientationOf(context) == Orientation.portrait;
    final portraitMode = _upright && !floating ? _portraitChat : 'followGlobal';
    final showChat = chat && portraitMode != 'hidden' && (!floating || widget.s.library.preference('pipChat') != false);
    final stacked = portraitFull && _stacked;
    final connecting =
        session.stage == Stage.resolving || session.stage == Stage.buffering;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (player != null)
            _input.transform(Transform.flip(flipX:mirror,child:_videoFit(player,portraitFull))),
          if (_onlySound) _audioPoster(),
          if (!floating && !locked && !_onlySound && !connecting && widget.s.screen!=null &&
              widget.s.library.preference('showPortraitDiagnostics')==true)
            IgnorePointer(child:SafeArea(child:Align(alignment:const Alignment(-.92,-.34),
              child:DecoratedBox(decoration:BoxDecoration(color:Colors.black.withValues(alpha:.72),
                borderRadius:BorderRadius.circular(7)),child:Padding(
                  padding:const EdgeInsets.symmetric(horizontal:9,vertical:5),
                  child:Text(_axisDescription,maxLines:1,overflow:TextOverflow.ellipsis,
                    style:const TextStyle(color:Colors.white,fontSize:12))))))),

          if (showChat && !stacked)
            KeyedSubtree(
              key: ValueKey(room.id),
              child: _FlightCanvas(
                key:_flight,
                family:widget.s.activeFont(true),
                covers:widget.s.covers,
                preferences:widget.s.library,
                running:session.stage == Stage.playing || (!_pauseFlights && session.stage == Stage.paused),
                floating:floating,
                input: input.stream,
                size: portraitMode == 'reduced' ? (font*.85).roundToDouble() : font,
                areaLimit:switch (portraitMode) {'upperQuarter' => .25,'reduced' => .5,_ => 1.0},
                speed: speed,
              ),
            ),
          if (showChat && cinema && !floating && (stacked || _listChat))
            Positioned.fill(child:_compactChat(stacked:stacked)),
          Listener(onPointerSignal:_wheel,onPointerDown:_touchDown,onPointerUp:_touchEnd,onPointerCancel:_touchEnd,
            onPointerMove:(event) {
              final from = _pressFrom;
              if (from != null && (from - event.localPosition).distance > 16) _dropPress();
            },
            child:GestureDetector(
            behavior: HitTestBehavior.translucent,
            onSecondaryTap:(){
              if (_handleMessage(_pressFlights) || locked || widget.s.desktop==null) return;
              menu(RoomAction.full);
            },
            onTertiaryTapUp:widget.s.desktop==null || locked ? null : (_)=>_systemVideo(),
            onTap: () {
              if (locked || _handleMessage(_tapFlights)) return;
              if (controls) {
                setState(() => controls = false);
              } else {
                _reveal();
              }
            },
            onLongPressStart:locked || (!(_pressFlights && chat) && !_longPick)?null:(_) {
              if(_handleMessage(_pressFlights)) return;
              if(_longPick && _contacts.length==1) unawaited(_switchPanel());
            },
            onDoubleTap: locked ? null : _toggleMedia,
            onScaleStart:locked || floating?null:_input.start,
            onScaleUpdate:locked || floating?null:_input.change,
            onScaleEnd:locked || floating?null:_input.finish,
          )),
          if (_onlySound && !connecting && session.stage!=Stage.failed) _listenControls(),
          if (!floating) Positioned.fill(child:IgnorePointer(
            child:_GiftEffects(key:_effects))),
          if (connecting)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AstraActivity(color: Colors.white),
                  if (session.recovery != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        session.recovery!,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                ],
              ),
            ),
          if (session.stage == Stage.paused && session.active == null && !locked)
            Center(child:FilledButton.tonalIcon(onPressed:session.toggle,
              icon:const Icon(Icons.play_arrow),label:const Text('继续观看'))),
          if (session.stage == Stage.failed)
            Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      session.problem!.description,
                      style: const TextStyle(color: Colors.white),
                      textAlign: TextAlign.center,
                    ),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: _retry,
                          child: const AstraText('重试'),
                        ),
                        if (session.problem?.kind==Problem.login && const {
                          'soop','bilibili','douyu','huya','twitch','kuaishou','douyin','xiaohongshu','yy',
                        }.contains(room.id.source))
                          TextButton(onPressed:()=>widget.s.manageAccounts(context),
                              child:const Text('账号与登录')),
                        if (room.id.publicPage != null)
                          TextButton(onPressed:_visitRoom,child:const Text('在网页打开')),
                        if (session.info != null)
                          TextButton(
                            onPressed: () => menu(RoomAction.lines),
                            child: const AstraText('换线路'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (!floating && player!=null && !connecting)
            _Hud(s:widget.s,source:player,controls:controls && !locked,full:cinema,seekable:seekable),
          if (!floating && !locked) _input.indicator(widget.s.desktop!=null),
          if (!floating && !locked) Align(alignment:Alignment.centerRight,
            child:ValueListenableBuilder<(double,Offset)>(valueListenable:_input.lens,builder:(_,lens,_) {
              if(lens.$1<1.02) return const SizedBox.shrink();
              return Padding(padding:const EdgeInsets.only(right:10),child:Material(
                color:Colors.black54,shape:const CircleBorder(),child:IconButton(
                  tooltip:ClientWords.of(context,'还原画面'),icon:const Icon(Icons.zoom_out_map,color:Colors.white),
                  onPressed:_input.resetLens)));
            })),
          if (controls && floating && widget.s.desktop!=null)
            Align(alignment:Alignment.topRight,child:_miniActions()),
          if (controls && !locked && !floating) ...[
            Align(
              alignment: Alignment.topCenter,
              child: LayoutBuilder(builder:(context,bar) => Row(
                children: [
                  if (cinema)
                    IconButton(
                      color: Colors.white,
                      tooltip: ClientWords.of(context,'返回'),
                      icon: const Icon(Icons.arrow_back),
                      onPressed: back,
                    ),
                  Expanded(
                    child: cinema && widget.s.televisionLayout
                        ? Text(room.name.isEmpty ? room.title : room.name,
                            maxLines:1,overflow:TextOverflow.ellipsis,
                            style:TextStyle(fontSize:bar.maxWidth >= 1100 ? 23 : 19,
                              fontWeight:FontWeight.w700,color:Colors.white))
                        : cinema ? Text(
                            room.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white),
                          )
                        : const SizedBox.shrink(),
                  ),
                  if (bar.maxWidth>=800 && !seekable && session.canBuffer && session.active is LiveBuffer &&
                      !_onlySound)
                    IconButton(tooltip:ClientWords.of(context,'直播回退'),color:Colors.white,onPressed:()=>_rewindSheet(context,session),
                        icon:const Icon(Icons.replay)),
                  if (_canListen && (bar.maxWidth>=(cinema?780:348)))
                    IconButton(tooltip:ClientWords.of(context,_onlySound?'恢复视频':'仅音频播放'),color:Colors.white,
                      onPressed:()=>menu(RoomAction.audio),
                      icon:Icon(_onlySound?Icons.videocam_outlined:Icons.headphones)),
                  if (!_onlySound && bar.maxWidth>=720 && session.active is VideoFrameReader)
                    IconButton(tooltip:ClientWords.of(context,'保存视频帧'),color:Colors.white,onPressed:_input.frame,
                        icon:const Icon(Icons.photo_camera_outlined)),
                  if (_canPick && bar.maxWidth>=(cinema?435:310))
                    IconButton(color:Colors.white,tooltip:ClientWords.of(context,'切换直播间'),icon:const Icon(Icons.swap_horiz),
                        onPressed:_switchPanel),
                  if (cinema && !seekable && widget.s.televisionLayout && bar.maxWidth >= 510)
                    IconButton(color:Colors.white,tooltip:ClientWords.of(context,'房间列表'),icon:const Icon(Icons.live_tv),
                      onPressed:_chooseStation),
                  if (cinema && bar.maxWidth >= 310)
                    IconButton(
                      color: Colors.white,
                      tooltip: ClientWords.of(context,'关注'),
                      onPressed: follow,
                      icon: Icon(
                        widget.s.library.follows(room.id)
                            ? Icons.favorite
                            : Icons.favorite_border,
                      ),
                    ),
                  if (cinema && bar.maxWidth >= 240)
                    IconButton(
                      color: Colors.white,
                      tooltip: ClientWords.of(context,'锁定'),
                      onPressed: () => setState(() => locked = true),
                      icon: const Icon(Icons.lock_open),
                    ),
                  if ((widget.s.window.canFloat || widget.dock!=null) &&
                      !widget.s.television &&
                      bar.maxWidth >= (cinema ? 440 : 230))
                    IconButton(
                      tooltip: ClientWords.of(context,'画中画'),
                      icon: const Icon(
                        Icons.picture_in_picture_alt,
                        color: Colors.white,
                      ),
                      onPressed: session.stage == Stage.playing ? _float : null,
                    ),
                  if (cinema && _quickHighlights && bar.maxWidth >= 600 && widget.s.chat.containsKey(room.id.source))
                    IconButton(tooltip:'醒目留言历史',onPressed:() => _insights(1),color:Colors.white,
                      icon:const Icon(Icons.chat_bubble_outline)),
                  if (bar.maxWidth >= (cinema ? 500 : 280))
                    IconButton(tooltip:ClientWords.of(context,'DLNA 投屏'),onPressed:_cast,color:Colors.white,
                      icon:Icon(_casting == null ? Icons.cast : Icons.cast_connected)),
                  if (room.timeshift != null)
                    IconButton(tooltip:'返回频道直播',onPressed:() => _selectShow(null),
                      icon:const Icon(Icons.live_tv,color:Colors.white))
                  else if (liveParent != null && bar.maxWidth < 400)
                    IconButton(tooltip:ClientWords.of(context,'返回直播'),onPressed:toLive,icon:const Icon(Icons.live_tv,color:Colors.white))
                  else if (liveParent != null)
                    TextButton(
                      onPressed: toLive,
                      child: const AstraText(
                        '返回直播',
                        style: TextStyle(color: Colors.white),
                      ),
                    )
                  else if (!seekable &&
                      bar.maxWidth >= (cinema ? 360 : 220))
                    _RecordAction(widget.s, session),
                  if (room.id.source == 'iptv' && bar.maxWidth >= (cinema ? 360 : 280))
                    IconButton(color:Colors.white,tooltip:ClientWords.of(context,'查看节目单'),
                      onPressed:_guideSheet,icon:const Icon(Icons.calendar_month)),
                  IconButton(color:Colors.white,tooltip:ClientWords.of(context,'播放设置'),
                    onPressed:() => menu(RoomAction.more),icon:const Icon(Icons.more_horiz)),
                ],
              )),
            ),
            if (!seekable && !connecting && session.stage != Stage.failed)
              Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(height: 56, child: bar(cinema)),
              ),
          ],
          if (!floating &&
              seekable &&
              player is Timeline &&
              !connecting &&
              session.stage != Stage.failed)
            Align(
              alignment: Alignment.bottomCenter,
              child: Offstage(
                offstage: !controls || locked,
                child: _TimelineControls(
                  key: timeline,
                  decoder: player as Timeline,
                  showPickers:cinema || _pickInVideo,splitPickers:_splitPickers,
                  id:room.timeshift == null ? room.id : RoomId('iptv',room.id.value + '@' +
                      room.timeshift!.start.millisecondsSinceEpoch.toString()),
                  library: widget.s.library,
                  paused: _finished || session.stage == Stage.paused,
                  episodes:_offersParts ? _selectEpisode : null,
                  frames:session.info?.previewFrames,
                  returnToPicture:_cinemaFocus.requestFocus,
                  resumed:() { if (mounted && _finished) setState(() => _finished = false); },
                  full: cinema,
                  onDrag: (v) {
                    dragging = v;
                    _armHide();
                  },
                  onAction: menu,
                ),
              ),
            ),
          if (locked && !floating)
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                color: Colors.white,
                tooltip: ClientWords.of(context,'解锁'),
                icon: const Icon(Icons.lock),
                onPressed: () {
                  setState(() => locked = false);
                  _armHide();
                },
              ),
            ),
        ],
      ),
    );
  }

  late ChatSession conversation = _newConversation();
  ChatSession _newConversation() => ChatSession(
    () {
      if (mounted) revision.value++;
    },
    (value) {
      if (chat) input.add((ChatEvent(ChatKind.local,value),null));
    },
    retract:(removal) {
      final pressed = _pressedEvent;
      if (pressed != null && removal.withdraws(pressed)) _dropPress();
      if (!input.isClosed) input.add((removal,null));
    },
    showEvent:(event) {
      if (!chat || !mounted) return;
      final mark = _mark(event);
      final color = mark == null ? null : _markColor(mark.style,Theme.of(context).colorScheme);
      input.add((event,color));
    },
    preferences:widget.s.library,
    flyGifts: () => flyGifts,
    filter: ChatFilter(widget.s.library),
  );
  final revision = ValueNotifier(0);
  bool special = false;
  Decoder? _appliedSound;
  void bindChat() {
    if (!mounted || session.stage != Stage.playing) return;
    _watchGeometry(session.active);
    if(_firstLayout) {
      _firstLayout=false;
      if(!seekable && !widget.s.televisionLayout && !full &&
          widget.s.library.preference('enableFullScreenDefault')==true) {
        final initial=room.id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if(mounted && !leaving && !locked && !floating && !full && !systemFull &&
              room.id==initial && session.stage==Stage.playing && ModalRoute.of(context)?.isCurrent==true) {
            _setFull(true);
          }
        });
      }
    }
    _attachEpisodes();
    if (_appliedSound!=session.active) {
      _appliedSound=session.active;
      if (_trim!=0) unawaited(applyVolume());
    }
    final source = widget.s.chat[room.id.source];
    if (source != null && !_quietChat) conversation.attach(room.chatRoom, source);
    if (_restored != room.id) {
      _restored = room.id;
      for (final entry in _local.restore(room)) {
        if (conversation.messages.any((v) => v.kind == ChatKind.local && v.id == entry.id)) continue;
        conversation.addPrivate(entry,overlay:false);
      }
    }
  }

  void _selectShow(Programme? selection) {
    if (!mounted || room.id.source != 'iptv') return;
    unawaited(switchTo(room.atProgramme(selection)));
  }

  Future<void> _guideSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: .82,
        child:_ProgrammeList(widget.s.guide,room,(value) {
          Navigator.pop(ctx);
          _selectShow(value);
        }),
      ),
    );
  }

  Widget panel() => room.id.source == 'iptv'
      ? _ProgrammeList(widget.s.guide,room,_selectShow,key:ValueKey(room.id))
      : _chatPanel();

  Future<void> _moderate(ChatEvent event) async {
    final author = event.author.trim();
    final validName = author.isNotEmpty && !ChatFilter.masked(author) && author != '快手用户';
    final mark = SenderMark(room.id.source,event.senderId,name:validName ? author : '');
    final action = await showModalBottomSheet<String>(context:context,useSafeArea:true,showDragHandle:true,
      builder:(ctx) => ListView(shrinkWrap:true,children:[
        ListTile(title:Text(event.text,maxLines:3,overflow:TextOverflow.ellipsis),
          subtitle:showNames && validName ? Text(author) : null),
        if (mark.valid)
          ListTile(leading:const Icon(Icons.star_outline),title:Text(_mark(event) == null ? '标记用户' : '管理标记'),
            onTap:() => Navigator.pop(ctx,'mark')),
        ListTile(leading:const Icon(Icons.copy),title:const Text('复制内容'),
          onTap:() => Navigator.pop(ctx,'copy')),
        ListTile(leading:const Icon(Icons.filter_alt_outlined),title:const Text('屏蔽关键词'),
          onTap:() => Navigator.pop(ctx,'shieldList')),
        if (validName)
          ListTile(leading:const Icon(Icons.person_off_outlined),title:const Text('屏蔽这个昵称'),
            subtitle:const Text('所有平台中相同昵称的消息都会被过滤'),
            onTap:() => Navigator.pop(ctx,'blockedDanmakuUsers')),
      ]));
    if (action == null || !mounted) return;
    if (action == 'mark') {
      await _changeMark(context,_marks,mark);
      _refreshMarks();
      return;
    }
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text:event.text));
      if (mounted) notice(context,'已复制消息');
      return;
    }
    final value = action == 'shieldList'
        ? await ask(context,'屏蔽关键词','输入需要屏蔽的片段',initial:event.text) : author;
    if (value == null || value.isEmpty || !mounted) return;
    if (value.length > 500) { notice(context,'关键词过长，请选择一段文字'); return; }
    if (value.startsWith('/') && value.endsWith('/') && ChatFilter.pattern(value) == null) {
      notice(context,'该表达式暂不支持'); return;
    }
    final saved = ChatFilter.list(widget.s.library,action);
    if (saved.any((s) => s.toLowerCase() == value.toLowerCase())) return;
    widget.s.library.setPreference(action,[...saved,value]);
    conversation.filter?.reload();
    conversation.reapply();
    notice(context,'已添加屏蔽规则');
  }

  Widget _chatPanel() => ValueListenableBuilder(
    valueListenable: revision,
    builder: (context, _, child) {
      final status = conversation.state;
      final online = widget.s.chat.containsKey(room.id.source);
      final highlights = conversation.highlights;
      final entries = special
          ? highlights.values.toList()
          : conversation.messages.where(_visibleMessage).toList();
      final c = Theme.of(context).colorScheme;
      final hint = switch (status) {
        ChatStatus.starting => '正在连接',
        ChatStatus.reconnecting => '重连中',
        ChatStatus.unavailable => '重新连接',
        ChatStatus.active => '已连接',
        _ => '本地',
      };
      return Column(
        children: [
          SizedBox(
            height: 50,
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        TextButton(
                          onPressed: () => setState(() => special = false),
                          child: Text(
                            ClientWords.of(context,online?'弹幕列表':'本地弹幕'),
                            style: TextStyle(
                              color: special ? c.onSurfaceVariant : c.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (conversation.hasBulletin(room.chatRoom))
                          TextButton.icon(onPressed:details,
                            icon:const Icon(Icons.event_note_outlined,size:17),
                            label:Text(conversation.bulletin(room.chatRoom,BulletinField.schedule).isEmpty
                                ? '主播动态' : '开播预告')),
                        if (MediaQuery.sizeOf(context).width<780 && _pickInVideo &&
                            (room.started!=null || room.online!=null || room.popularity!=null ||
                              conversation.audienceFor(room.chatRoom).isNotEmpty))
                          _AudienceLine(conversation,room),
                        if (online)
                          TextButton(
                            onPressed: () { if (special) { unawaited(_insights(1)); } else { setState(() => special = true); } },
                            child: Text(
                              ClientWords.of(context,'醒目留言')+' '+highlights.length.toString(),
                              style: TextStyle(
                                color: special ? c.primary : c.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (online) IconButton(
                  tooltip:hint + ' · 连接诊断',onPressed:() => _insights(2),
                  icon:Icon(status == ChatStatus.active ? Icons.cloud_done_outlined : Icons.cloud_sync_outlined,size:19)),
                IconButton(tooltip:special ? '醒目留言统计' : '本场弹幕统计',
                  onPressed:() => _insights(special ? 1 : 0),icon:const Icon(Icons.bar_chart,size:21)),
                IconButton(
                  onPressed: () => menu(RoomAction.chatSettings),
                  tooltip: ClientWords.of(context,'弹幕设置'),
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
            ),
          ),
          if (conversation.reason != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                conversation.reason!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          Expanded(
            child: entries.isEmpty
                ? Center(
                    child: Text(
                      special
                          ? '本场暂无醒目留言'
                          : online
                          ? '等待弹幕'
                          : '发送的消息仅自己可见',
                      style: TextStyle(color: c.onSurfaceVariant),
                    ),
                  )
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.symmetric(
                      vertical: 7,
                      horizontal: 12,
                    ),
                    itemCount: entries.length,
                    itemBuilder: (_, i) {
                      final e = entries[entries.length - i - 1];
                      final feature = e.kind == ChatKind.highlight || (special && e.membership);
                      final image = e.gift?.icon;
                      final mark = _mark(e);
                      final highlight = mark == null ? null : _markColor(mark.style,c);
                      final price = e.gift?.displayValue(asYuan:!feature && showYuan) ?? '';
                      return InkWell(
                        onLongPress:e.kind == ChatKind.text || e.kind == ChatKind.gift ? () => _moderate(e) : null,
                        onSecondaryTap:e.kind == ChatKind.text || e.kind == ChatKind.gift ? () => _moderate(e) : null,
                        child:Container(
                        decoration: feature
                            ? BoxDecoration(
                                color: c.tertiaryContainer,
                                borderRadius: BorderRadius.circular(10),
                              )
                            : null,
                        padding: EdgeInsets.symmetric(
                          vertical: feature ? 9 : 4,
                          horizontal: feature ? 10 : 1,
                        ),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              if (e.kind == ChatKind.gift)
                                WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: image == null
                                        ? Icon(Icons.card_giftcard_outlined,size:17,color:c.tertiary)
                                        : SizedBox.square(dimension:20,child:_VisibleCover(widget.s.covers,image,64,
                                            fit:BoxFit.contain,fallback:Icon(Icons.card_giftcard_outlined,size:17,color:c.tertiary))),
                                  ),
                                ),
                              if (mark != null)
                                TextSpan(text:mark.note.isEmpty ? '★ ' : '★ ' + mark.note + '  ',
                                    style:TextStyle(color:highlight,fontWeight:FontWeight.w700)),
                              if (!showNames && e.kind == ChatKind.local)
                                TextSpan(text:'本机  ',style:TextStyle(color:c.primary,fontWeight:FontWeight.w600)),
                              if (showNames && (e.userLevel ?? 0) > 0)
                                TextSpan(text:'Lv.' + e.userLevel.toString() + ' ',
                                    style:TextStyle(color:c.primary,fontWeight:FontWeight.w600,fontSize:12)),
                              if (showNames && e.badge.isNotEmpty)
                                WidgetSpan(
                                  alignment:ui.PlaceholderAlignment.middle,
                                  child:_ChatMedal(room.id.source,e),
                                ),
                              if (showNames && e.author.isNotEmpty)
                                TextSpan(
                                  text: e.author + '  ',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: feature
                                        ? c.onTertiaryContainer
                                        : c.primary,
                                  ),
                                ),
                              if (feature && e.cents > 0)
                                TextSpan(
                                  text: _paidLabel(e.cents) + '  ',
                                  style: TextStyle(
                                    color: c.onTertiaryContainer,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              _chatContent(e,widget.s.covers,textOnly:_plainChat,
                                style: TextStyle(
                                  color: feature
                                      ? c.onTertiaryContainer
                                      : e.kind == ChatKind.gift || e.kind == ChatKind.local
                                      ? c.tertiary
                                      : highlight ?? c.onSurface,
                                ),
                              ),
                              if (price.isNotEmpty)
                                TextSpan(
                                  text: '  ' + price,
                                  style: TextStyle(color:c.onSurfaceVariant,fontSize:12),
                                ),
                            ],
                          ),
                          style: const TextStyle(height: 1.5),
                        ),
                      ));
                    },
                  ),
          ),
          if (_local.enabled)
            LocalMessageBar(key:ValueKey(room.id),onSend:send,onTools:_interact)
          else
            TextButton(onPressed:_interact,child:const Text('本地互动已停用 · 设置')),
        ],
      );
    },
  );
  @override
  Widget build(BuildContext context) {
    if (_inApp) return _dockedPlayer();
    final size = MediaQuery.sizeOf(context);
    final cinema =
        floating ||
        systemFull ||
        full ||
        size.height < 440 ||
        widget.s.televisionLayout;
    final wide = size.width >= 780;
    final followed = widget.s.library.follows(room.id);
    return PopScope(
      canPop: !_dockOnBack && !locked && !full && !systemFull && !(floating && widget.s.desktop!=null) && _interruptedFrom == null && room.timeshift == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) back();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(
            LogicalKeyboardKey.escape,
            includeRepeats: false,
          ): back,
        },
        child: Scaffold(
          appBar: cinema
              ? null
              : AppBar(
                  leading: BackButton(onPressed: back),
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        room.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  actions: [
                    if (canReplay || liveParent != null)
                      IconButton(
                        onPressed: archives,
                        tooltip: ClientWords.of(context,'直播回放'),
                        icon: const Icon(Icons.video_library_outlined),
                      ),
                    IconButton(
                      tooltip: '备注与关联直播间',
                      icon: const Icon(Icons.hub_outlined),
                      onPressed: details,
                    ),
                    IconButton(
                      onPressed: follow,
                      tooltip:ClientWords.of(context,followed?'取消关注':'关注'),
                      icon: Icon(
                        followed ? Icons.favorite : Icons.favorite_border,
                      ),
                    ),
                  ],
                ),
          backgroundColor: cinema ? Colors.black : Theme.of(context).colorScheme.surface,
          body: SafeArea(
            child:cinema ? video(true):wide ? _wideLayout():_phoneLayout(),
          ),
        ),
      ),
    );
  }
}

/// Reserve the level before ellipsizing the name. A narrow gradient keeps the
/// source colours visible even when the two ends need different contrast.
class _ChatMedal extends StatelessWidget {
  const _ChatMedal(this.source,this.message);
  final String source;
  final ChatEvent message;

  static const _huya = [
    0x45b977,0x369edb,0x8c6bdf,0xd661a0,0xe67648,
    0xcda13e,0xc259df,0xdf5360,0xa58137
  ];

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final rank = message.fansLevel ?? 0;
    final palette = message.badgePalette;
    final fallback = source == 'huya' && rank > 0
        ? Color(0xff000000 | _huya[((rank-1) ~/ 5).clamp(0,_huya.length-1)])
        : c.tertiary;
    Color from(int? value,Color otherwise) => value == null ? otherwise : Color(0xff000000 | value);
    final a = from(palette?.start,fallback), b = from(palette?.end,a);
    final edge = from(palette?.edge,a);
    final dark = c.brightness == Brightness.dark;
    Color tint(Color value) => Color.alphaBlend(value.withValues(alpha:dark ? .22 : .13),c.surface);
    final label = message.badge.trim().replaceAll(RegExp(r'\s+'),' ');
    final ink = dark ? Colors.white : Colors.black;
    final foreground = Color.lerp(a,ink,dark ? .69 : .64)!;
    return Semantics(
      label:rank > 0 ? '粉丝牌 $label，$rank 级' : label,
      excludeSemantics:true,
      child:Padding(padding:const EdgeInsetsDirectional.only(end:5),child:Container(
        constraints:const BoxConstraints(maxWidth:130),
        decoration:BoxDecoration(
          gradient:LinearGradient(colors:[tint(a),tint(b)]),
          borderRadius:BorderRadius.circular(7),
          border:Border.all(color:edge.withValues(alpha:.56),width:.8)),
        padding:const EdgeInsets.symmetric(horizontal:5,vertical:1),
        child:DefaultTextStyle(
          style:TextStyle(fontSize:11,height:1.25,fontWeight:FontWeight.w700,color:foreground),
          maxLines:1,overflow:TextOverflow.ellipsis,
          child:Row(mainAxisSize:MainAxisSize.min,children:[
            Flexible(child:Text(label)),
            if (rank > 0) ...[
              const SizedBox(width:4),
              ConstrainedBox(constraints:const BoxConstraints(maxWidth:42),
                child:Text(rank.toString(),softWrap:false)),
            ]
          ])
        )
      ))
    );
  }
}
