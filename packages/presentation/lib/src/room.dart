part of '../astra_presentation.dart';

class _RoomScreen extends StatefulWidget {
  const _RoomScreen(this.s,this.initial,{required this.origin,this.related=false,this.rotation,this.page,required this.refreshFollows,required this.followUpdates,this.dock,this.onVideoEnded,super.key});
  final ValueChanged<VideoChapter>? onVideoEnded;
  final _RoomDock? dock;
  final List<Room> origin;
  final bool related;
  final RotationPlan? rotation;
  final PageChannels? page;
  final Future<void> Function() refreshFollows;
  final ValueListenable<int> followUpdates;
  final Services s;
  final Room initial;
  @override
  State<_RoomScreen> createState() => _Playing();
}

/// The operation sheet may outlive the pressed gesture. A withdrawal
/// invalidates its callbacks immediately, even if a second dialog is above it.
final class _MessageInspection {
  _MessageInspection(this.event,this.portraitSession);
  final ChatEvent event;
  // A rotation may replace the portrait state while a sheet is open.
  // A different room gets its own key and must not inherit this hold.
  final Object portraitSession;
  ModalRoute<dynamic>? route;
  bool valid=true;
  bool _queued=false;

  void invalidate() {
    valid=false;
    final current=route;
    if (current==null || _queued || !current.isActive) return;
    _queued=true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (current.isActive && identical(current,route)) {
        current.navigator?.removeRoute(current);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }
}

class _Playing extends State<_RoomScreen> with _ResumePlaybackChecks<_RoomScreen>,_ViewUpdates<_RoomScreen> {
  @override
  void resumePlaybackChecks() {
    if(!leaving && !_choosing && !floating && !_inApp) _advance.observe(session);
  }

  VoidCallback? _playingFile;
  Decoder? _observedPlayer;
  void Function()? _detachSize;
  int _videoW = 0, _videoH = 0;
  double? _chatShare,_chatPanelWidth;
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
        if (portrait!=_upright) this._syncVideoText();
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
  TranslationHost get _tr => _translationFor(widget.s);
  bool _transcriptPane = false;
  bool _editingCaption = false;
  bool _tvMenuOpen = false;
  Rect? _captionOccupiedRect;
  int _captionLayoutId = 0, _lastCaptionReport = 0;
  Decoder? _trDecoder;
  VideoTextClock? _trText;
  ReplayProgress? _trReplay;

  void _attachTranslationPlayback() {
    _trAttached = true;
    _trDecoder = session.active;
    _trText = _videoText;
    _trReplay = session.replay;
    _tr.attachRoom(room, decoder: _trDecoder, replay: _trReplay,
        subtitles: _trText?.hasCaptions == true ? _trText : null);
    if (_trReplay == null) _rewindComments.syncCursor();
  }

  bool _trAttached = false;
  final Set<String> _dispatchedChatIds = {};
  StreamSubscription<void>? _chatPolicySub;
  Object? _chatPolicy;
  Map<String, ChatEvent> _visibleChat = const {};

  void _resetChatTranslation() {
    _chatPolicy = null;
    _visibleChat = const {};
    _dispatchedChatIds.clear();
  }

  void _syncChatTranslation() {
    if (!mounted || leaving || !_tr.activeListenable.value) return;
    final host = _tr;
    final prefs = host.preferences;
    final auth = host.snapshot.authorization;
    final binding = switch (host) {
      ChatTranslationViewport viewport => viewport.chatBindingFor(room.id.key),
      _ => null,
    };
    final policy = (room.id.key, binding, prefs.translateVisibleChat,
        prefs.translateSuperChat, prefs.targetLanguage, prefs.glossaryRevision,
        auth.effectiveSuperChat, auth.effectiveVisibleChat);
    if (_chatPolicy == policy) return;
    _chatPolicy = policy;
    _dispatchedChatIds.clear();
    if (host is! ChatTranslationViewport || binding != null) {
      _dispatchVisibleChatForTranslation();
    }
    revision.value++;
  }

  void _onChatViewport(ChatSession source, List<ChatEvent> rows) {
    if (!mounted || leaving || !identical(source, conversation)) return;
    final next = {for (final row in rows) _stableChatMsgId(row): row};
    for (final id in _visibleChat.keys) {
      if (!next.containsKey(id)) _dispatchedChatIds.remove(id);
    }
    _visibleChat = next;
    if (_tr case ChatTranslationViewport viewport) {
      viewport.retainVisibleChat(room.id.key, next.keys.toSet());
    }
    for (final row in next.values) {
      _dispatchChatEventIfEligible(row, isSuperChat: false);
    }
  }

  void _onTranslationActiveChanged() {
    if (!mounted) return;
    final active = _tr.activeListenable.value;
    if (active) {
      _attachTranslationPlayback();
      _tr.notifyPlaybackPaused(session.stage == Stage.paused);
      // P1-11: Always synchronize full casting boolean (including false!).
      _tr.notifyUnsupportedPlayback(
        _casting != null,
        reason: _casting != null ? 'DLNA 投屏模式不支持同步取音' : '',
      );
      _syncChatTranslation();
      setState((){});
    } else {
      if (_trAttached) {
        _trAttached = false;
        _trDecoder = null;
        _trText = null;
        _trReplay = null;
        _tr.detachRoom(room.id.key);
      }
      _resetChatTranslation();
      setState(() {
        _captionOccupiedRect = null;
        _editingCaption = false;
      });
    }
  }

  (Rect videoContent, Rect? letterboxBottom) _computeVideoBounds(
    double w,
    double h,
  ) {
    final viewport = Rect.fromLTWH(0, 0, w, h);
    if (_videoW <= 0 || _videoH <= 0 || w <= 0 || h <= 0) {
      return (viewport, null);
    }
    final videoRatio = _videoW / _videoH;
    final boxRatio = w / h;
    if (fit == BoxFit.contain) {
      if (videoRatio > boxRatio) {
        final fittedH = w / videoRatio;
        final top = (h - fittedH) * 0.5;
        final content = Rect.fromLTWH(0, top, w, fittedH);
        final lb = h - content.bottom > 8
            ? Rect.fromLTRB(0, content.bottom, w, h)
            : null;
        return (content, lb);
      } else {
        final fittedW = h * videoRatio;
        final left = (w - fittedW) * 0.5;
        return (Rect.fromLTWH(left, 0, fittedW, h), null);
      }
    }
    return (viewport, null);
  }

  final _anonymousChatIds = Expando<String>();
  int _chatSequence = 0;

  String _stableChatMsgId(ChatEvent e) {
    if (e.id.isNotEmpty) return '${e.kind.name}:${e.id}';
    return _anonymousChatIds[e] ??= 'anonymous:${identityHashCode(this)}:${e.kind.name}:${++_chatSequence}';
  }

  void _dispatchChatEventIfEligible(ChatEvent e, {required bool isSuperChat}) {
    if (!_tr.activeListenable.value || e.interfaceNotice || e.replayed ||
        (e.kind!=ChatKind.text && e.kind!=ChatKind.highlight)) return;
    final p = _tr.preferences;
    if (isSuperChat && !p.translateSuperChat) return;
    if (!isSuperChat && (widget.s.televisionLayout || !p.translateVisibleChat)) return;
    final msgId = _stableChatMsgId(e);
    if (_dispatchedChatIds.contains(msgId)) return;
    // P1-15: Commit deduplication ONLY after controller confirms acceptance!
    final accepted = _tr.enqueueChatMessage(
      room,
      e,
      isSuperChat: isSuperChat,
      presentationId: msgId,
    );
    if (accepted) {
      _dispatchedChatIds.add(msgId);
      if (_dispatchedChatIds.length > 4000) {
        _dispatchedChatIds.remove(_dispatchedChatIds.first);
      }
    }
  }

  void _dispatchVisibleChatForTranslation() {
    if (!mounted || !_tr.activeListenable.value) return;
    final p = _tr.preferences;
    if (p.translateSuperChat) {
      for (final sc in conversation.highlights.values) {
        if (_visibleMessage(sc)) _dispatchChatEventIfEligible(sc, isSuperChat: true);
      }
    }
    if (p.translateVisibleChat && !widget.s.televisionLayout) {
      for (final e in _visibleChat.values) {
        _dispatchChatEventIfEligible(e, isSuperChat: false);
      }
    }
  }

  String _captionFormKey(bool cinema, bool portraitFull, bool wide) =>
      widget.s.televisionLayout
      ? 'tv'
      : portraitFull && _upright
      ? 'douyin_vertical'
      : cinema
      ? 'landscape'
      : wide
      ? 'wide'
      : 'phone_portrait';
  Widget _buildCaptionOverlayLayer(
    _CaptionBounds box, {
    required bool cinema,
    required bool portraitFull,
    required bool editing,
  }) => StreamBuilder<void>(
    stream: _tr.changes,
    builder: (ctx, _) {
      final p = _tr.preferences;
      if (!p.enabled && !editing) {
        return const SizedBox.shrink();
      }
      final w = box.maxWidth;
      final h = box.maxHeight;
      final isDouyinVert = portraitFull && _upright;
      final wideRoom = MediaQuery.sizeOf(ctx).width >= 780;
      final formKey = _captionFormKey(cinema, portraitFull, wideRoom);
      final savedAnchor = p.captionAnchors[formKey];
      final (videoContent, letterboxBottom) = _computeVideoBounds(w, h);
      final mediaPadding = MediaQuery.paddingOf(ctx);
      final viewInsets = MediaQuery.viewInsetsOf(ctx);
      final keyboardRect = viewInsets.bottom > 0
          ? Rect.fromLTWH(
              0,
              math.max(0, h - viewInsets.bottom),
              w,
              viewInsets.bottom,
            )
          : null;
      final geom = CaptionLayoutGeometry(
        viewport: Rect.fromLTWH(0, 0, w, h),
        videoContent: videoContent,
        systemInsets: mediaPadding,
        topControls: box.header,
        bottomControls: box.transport,
        keyboard: keyboardRect,
        letterboxBottom: letterboxBottom,
        lockButton: locked
            ? Rect.fromLTWH(
                math.max(0, w - 72),
                math.max(0, h * 0.5 - 24),
                72,
                48,
              )
            : null,
      );
      final binding = _tr.activeCaptionBinding;
      final rawCap = _trAttached && binding != null &&
          binding.roomKey == room.id.key && binding.leaseGeneration == null &&
          identical(session.active, _trDecoder) ? _tr.activeCaption : null;
      // P1-10: Existing-subtitle captions render ONLY when renderOwner == translationOverlay.
      final allowCap =
          rawCap != null &&
          (!rawCap.isFromExistingSubtitle ||
              _tr.snapshot.renderOwner ==
                  SubtitleRenderOwner.translationOverlay);
      final layoutId = ++_captionLayoutId;
      return LiveCaptionOverlay(
        anchorScope: (room.id.key, formKey),
        enabled: p.enabled || editing,
        geometry: geom,
        appearance: _toUiAppearance(p,
            effectiveMode: editing ? null : _tr.snapshot.activeDisplayMode),
        caption: allowCap ? _toUiCaptionLine(rawCap) : null,
        isDouyinVertical: isDouyinVert,
        isTelevision: widget.s.televisionLayout,
        controlsVisible: controls && !locked,
        locked: locked,
        editing: editing && !locked,
        anchor: savedAnchor == null
            ? const Offset(0.5, 1.0)
            : Offset(savedAnchor.anchorX, savedAnchor.anchorY),
        fontFamily: widget.s.activeFont(true),
        onAnchorChanged: (next) {
          // P1-23: Committed once on Done; appearance-only update (no provider rebind).
          final current = _tr.preferences;
          final map = Map<String, CaptionAnchor>.of(current.captionAnchors)
            ..[formKey] = CaptionAnchor(
              anchorX: next.dx,
              anchorY: next.dy,
            ).clamped();
          _tr.updateAppearancePreferences(current.copyWith(captionAnchors: map));
        },
        onEditComplete: () => setState(() => _editingCaption = false),
        onEditCancel: () => setState(() => _editingCaption = false),
        onEditReset: () {
          final current = _tr.preferences;
          final map = Map<String, CaptionAnchor>.of(current.captionAnchors)
            ..remove(formKey);
          _tr.updateAppearancePreferences(current.copyWith(captionAnchors: map));
        },
        onOpenTranscript: () => setState(() => _transcriptPane = true),
        onOccupiedRectChanged: (rect) {
          // Lock and fullscreen can replace the entire player subtree. An
          // outgoing overlay clears its bounds after the new one reports.
          if (!mounted || layoutId < _lastCaptionReport) return;
          _lastCaptionReport = layoutId;
          if (_captionOccupiedRect != rect) {
            setState(() => _captionOccupiedRect = rect);
          }
        },
      );
    },
  );

  VoidCallback? _restoreTranslationSpeed() {
    final replay = session.replay;
    final decoder = session.active;
    if (replay == null) return null;
    return () async {
      bool current() => mounted && !leaving && identical(replay, session.replay) &&
          identical(decoder, session.active);
      if (!current() || replay.speed == 1) return;
      // Use the same serialized player command as the rate picker. The
      // translation clock follows the confirmed rate, never the tap.
      final applied = await replay.changeSpeed(1);
      if (!applied && current()) notice(context, ClientWords.of(context, '当前解码器不支持该倍速'));
    };
  }

  Future<void> _openControlSheetForRoom() async {
    final size = MediaQuery.sizeOf(context);
    final lateral = size.width >= 600 || size.width > size.height;
    _hide?.cancel();
    await _openTranslationControlSheet(
      context,
      widget.s,
      roomKey: room.id.key,
      streamerKey: room.name.isEmpty ? null : '${room.id.source}:${room.name}',
      locked: locked,
      lateral: lateral,
      restoreSpeed: _restoreTranslationSpeed(),
      onEnterPositionEdit: () {
        if (!locked && mounted) setState(() => _editingCaption = true);
      },
      onOpenTranscript: () {
        if (mounted) setState(() => _transcriptPane = true);
      },
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    if (mounted) _armHide();
  }

  Future<void> _openTvTranslate() async {
    if (_tvMenuOpen || leaving || !mounted) return;
    final visit = remoteGeneration;
    final source = FocusManager.instance.primaryFocus;
    final fromBar = _liveTranslate.hasPrimaryFocus;
    _hide?.cancel();
    setState(() => _tvMenuOpen = true);
    try {
      await _openTvTranslationMenu(context, widget.s, roomKey: room.id.key,
          restoreSpeed: _restoreTranslationSpeed());
    } finally {
      if (mounted) {
        setState(() => _tvMenuOpen = false);
        _armHide();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || leaving || visit != remoteGeneration || _tvMenuOpen ||
              locked || floating || ModalRoute.isCurrentOf(context) != true) return;
          // Re-enable the underlying scope before requesting focus. The
          // live bar may have disappeared during a retry or programme swap.
          final target = fromBar ? _liveTranslate : source;
          if (target != null && target.context != null && target.canRequestFocus) {
            target.requestFocus();
          } else if (controls && _livePlay.context != null && _livePlay.canRequestFocus) {
            _livePlay.requestFocus();
          } else if (_cinemaFocus.canRequestFocus) {
            _cinemaFocus.requestFocus();
          }
        });
      }
    }
  }

  bool _front = true;
  bool _hidden=false, _manualListening=false, _sleepListening=false;
  bool _audioBusy=false, _audioPending=false;
  Decoder? _mediaUnavailable, _mediaStopped;
  final _systemClock=SystemReplayClock();
  late final _backgroundWatch=BackgroundWatch(widget.s.catalog,
      allowed:()=>mounted && !leaving && _outside && _keepAudio && !_finished &&
          (_deadline==null || _deadline!.isAfter(DateTime.now())),
      exhausted:(opening) {
        if(!mounted || leaving) return;
        if(opening) {
          unawaited(session.sleep());
        } else {
          _publishPlayback();
        }
      });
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
    if (_videoTranscript.isNotEmpty) this._addTranscriptRow(shown);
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
  var _portraits = GlobalKey<_PortraitFlightsState>();

  double get _listBottom=>DanmakuLook.readMetric(widget.s.library,'danmakuBottomArea');

  WidgetSpan _senderStar(BuildContext ctx,double size,Color color) => WidgetSpan(
    alignment:PlaceholderAlignment.middle,
    child:Padding(padding:const EdgeInsetsDirectional.only(end:3),
        child:Icon(Icons.star_rounded,size:size,color:color,
            semanticLabel:ClientWords.of(ctx,'标记用户'))),
  );

  Widget _portraitMessages(EdgeInsets safe, bool running, String mode) {
    if (_opacity <= 0 || _area <= 0) return const SizedBox.shrink();
    final revealed = controls && !locked;
    final captionSpace = _videoText?.showCaptions == true
        ? math.min(94.0, MediaQuery.sizeOf(context).height * .18) : 0.0;
    final clearance = EdgeInsets.fromLTRB(
      safe.left + 10,
      safe.top + (revealed ? 60 : 12),
      safe.right + 10,
      safe.bottom + (revealed ? (seekable ? 104 : _showRuler ? 112 : 68) : 14) + captionSpace + _listBottom,
    );
    final size = (_listSize > 0 ? _listSize.toDouble() : font.clamp(12.0, 22.0).toDouble()) *
        (mode == 'reduced' ? .85 : 1.0);
    final weight = preferenceRules['danmakuFontWeight']!.normalize(
        widget.s.library.preference('danmakuFontWeight')) as int;
    final family = widget.s.activeFont(true);
    final gap = switch (_listSpacing) {'compact' => 2.0, 'loose' => 8.0, _ => 4.0};
    return _PortraitFlights(
      key: _portraits,
      input: input.stream,
      running: running,
      sheetOpen: identical(_inspection?.portraitSession,_portraits),
      areaLimit: mode=='upperQuarter'?math.min(_area,.25):_area,
      limit: _listRows,
      spacing: gap,
      textOnly: _plainChat,
      clearance: clearance,
      label: (ctx, event, tint) {
        final mark = _mark(event);
        final palette = Theme.of(ctx).colorScheme;
        final highlight = mark != null ? _markColor(mark.style, palette) :
            event.senderId.isEmpty ? tint : null;
        final name = Color.lerp(highlight ?? palette.primary, Colors.white, .62);
        final color = highlight ?? Color(0xff000000 | (event.color & 0xffffff));
        final ink = TextStyle(
          fontFamily: family, fontSize: size, height: 1.32,
          fontWeight: FontWeight.values[(weight ~/ 100 - 1).clamp(0, 8).toInt()],
          color: color.computeLuminance() < .22 ? Color.lerp(color, Colors.white, .48) : color,
          shadows: _stroke ? const [Shadow(blurRadius: 2, color: Colors.black)] : null,
        );
        final author = showNames ? _chatAuthor(ctx,event).trim() : '';
        return Opacity(opacity: _opacity, child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: _listCards ? .58 : .36),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: _listCards ? 4 : 2),
            child: Text.rich(TextSpan(style: ink, children: [
              if (highlight != null) _senderStar(ctx,size,name??highlight),
              ?_questionSpan(event,size),
              if (author.isNotEmpty) TextSpan(text: author + '：', style: TextStyle(color: name)),
              if (_plainChat) TextSpan(text: event.withoutPictures)
              else _chatContent(event, widget.s.covers, textOnly: false, size: size * 1.1,
                  giftText: _chatPresentationText(ctx, event, room, showNames)),
            ]), maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        ));
      },
    );
  }

  var _flight = GlobalKey<_FlightCanvasState>();
  final _pictureComments=GlobalKey(debugLabel:'仅画面弹幕');
  late bool _pauseFlights = widget.s.library.preference('danmakuPausedBehavior') != 'continue';
  late bool _tapFlights = widget.s.library.preference('enableDanmakuTapInteraction') != false;
  late bool _holdFlights = widget.s.library.preference('holdDanmakuOnPress') != false;
  late final _input=_VideoInput(this);
  final _contacts = <int>{};
  // The canvas and transport are siblings in the player Stack. Watching the
  // whole surface lets a touch on either cancel a seek on the other.
  final _seekContacts=<int>{};
  void _watchSeekTouches(PointerDownEvent event) {
    if (widget.s.desktop!=null && event.kind==ui.PointerDeviceKind.mouse) {
      _mouseInput=true;
      _mouseButtons.add(event.pointer);
      _hide?.cancel();
    }
    if (!seekable || event.kind!=ui.PointerDeviceKind.touch) return;
    _seekContacts.add(event.pointer);
    if (_seekContacts.length<2) return;
    _input._abortSeek();
    timeline.currentState?.interruptTouches();
  }
  void _forgetSeekTouch(PointerEvent event) {
    _seekContacts.remove(event.pointer);
    if (_mouseButtons.remove(event.pointer) && _mouseButtons.isEmpty) _armHide();
  }
  ChatEvent? _pressedEvent;
  Offset? _pressFrom;
  void _dropPress() {
    _flight.currentState?.release();
    _portraits.currentState?.release();
    _pressFrom = null;
    _pressedEvent = null;
  }
  void _touchDown(PointerDownEvent event) {
    _contacts.add(event.pointer);
    _input.edgeDown(event,_contacts.length);
    _dropPress();
    if (!chat || locked || _contacts.length != 1) return;
    _pressFrom = event.localPosition;
    _pressedEvent = _portraits.currentState?.touch(event.localPosition,_holdFlights) ??
        _flight.currentState?.touch(event.localPosition,_holdFlights,controls);
  }
  void _touchEnd(PointerEvent event) {
    _contacts.remove(event.pointer);
    _input.releasePointer(event);
    _flight.currentState?.release();
    _portraits.currentState?.release();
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

  void _syncRewindChat() {
    _rewindComments.bind(session.liveBuffer,paused:session.stage!=Stage.playing,
        viewerPause:session.stage==Stage.paused,continueWhilePaused:!_pauseFlights);
  }

  void _applyFlights(String key,Object value) {
    widget.s.library.setPreference(key,value);
    _flight.currentState?.configure();
    if (key=='danmakuBottomArea' && mounted && (_listChat || _stacked)) setState(() {});
  }
  late final _marks = SenderMarks(widget.s.library);
  SenderMark? _mark(ChatEvent event) => _marks.find(room.id.source,event.senderId);
  void _refreshMarks() {
    if (!mounted) return;
    _marks.reload();
    if (_portraits.currentState!=null) setState(() {});
    revision.value++;
  }

  late final AutoAdvance _advance = AutoAdvance(widget.s.catalog,widget.s.library,
    canMove:() => mounted && !leaving && !locked && !_needsSilence && !_choosing &&
        _rotation==null && !_inApp && !floating && !dragging && _front &&
        ModalRoute.of(context)?.isCurrent == true,
    occupied:(candidate) => candidate.id==room.id || candidate.chatRoom==room.chatRoom,
    replace:(candidate) {
      if (!mounted) return;
      notice(context,'自动换台至 ' + candidate.name);
      unawaited(switchTo(candidate,automatic:true));
    },
    exhausted:() { if (mounted) notice(context,'本轮没有确认到其他在播房间'); },
  );
  RoomRotation? _rotation;
  bool _editingRotation=false,_rotationVisible=false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rotationVisible=ModalRoute.isCurrentOf(context)==true;
    if (_rotationVisible) {
      _advance.viewRestored();
    } else {
      this._cancelTuning();
      _clearChannelHint();
    }
    _rotation?.observe();
  }

  VideoTextClock? _videoText;
  final _videoRows=Queue<(int,ChatEvent)>();
  final _videoTranscript=Queue<ChatEvent>();
  bool _transcriptQueued=false;
  bool _textPanel=false;
  int _episodeIntent=0;
  Object? _episodeMenu;
  bool _episodeLoading=false;
  bool _tvWindowed=false;
  final _tvShelfFocus=FocusNode(debugLabel:'TV replay shelf');
  final _tvShelfStart=FocusNode(debugLabel:'TV replay shelf actions');
  GlobalKey<_EpisodeMenuState> _tvEpisodes=GlobalKey<_EpisodeMenuState>();
  bool get _episodeMenuBusy=>_episodeMenu!=null;
  bool _cancelEpisodeLoad() {
    if (!_episodeLoading) return false;
    _episodeIntent++;
    _episodeMenu=null;
    setState(()=>_episodeLoading=false);
    if (_mobileHost) _publishPlayback();
    _armHide();
    return true;
  }
  Decoder? _episodeOwner;
  Future<EpisodeQueue>? _parts;
  EpisodeQueue _episodeQueue=EpisodeQueue.empty;
  List<Room> get _loadedParts=>_episodeQueue.items;
  bool _finished = false;
  Room? get _archiveCreator {
    final current=room;
    if (current.huyaRecording || current.jdRecording) return current;
    if (current.id.source!='replay') return null;
    final site=current.id.value.split(':').first;
    final original=_replayOwner;
    if (original!=null && original.id.source==site && (current.userId.isEmpty ||
        original.userId.isEmpty || current.userId==original.userId)) return original;
    return _ownerOfRecording(current);
  }
  bool get _creatorReplays=>_archiveCreator!=null;
  bool get _offersParts => _clipId!=null || room.huyaRecording || room.jdRecording || room.id.source == 'replay' &&
      (_loadedParts.length > 1 || session.info?.episodes != null || _creatorReplays);

  void _unbindEpisodes() {
    _episodeIntent++;
    _episodeOwner=null;
    if (_tvEpisodes.currentState!=null) _tvEpisodes=GlobalKey<_EpisodeMenuState>();
    _episodeQueue=EpisodeQueue.empty;
    _parts=null;
    _finished=false;
    _episodeMenu=null;
    _episodeLoading=false;
    _dragOwner=null;
  }

  void _attachEpisodes() {
    final player=session.active;
    if (identical(player,_episodeOwner)) return;
    _unbindEpisodes();
    if (player==null || !seekable) return;
    _episodeOwner=player;
    _finished=session.replay?.episodeEnded??false;
    if (room.id.source=='replay' && session.info?.episodes!=null) {
      unawaited(_getEpisodes());
    }
  }

  Future<EpisodeQueue> _getEpisodes() {
    final info=session.info;
    final loader=info?.episodes;
    if (loader==null) return Future.value(EpisodeQueue.resolve(room,[room]));
    final owner=session.active,id=room.id;
    bool current()=>mounted && !leaving && session.info==info &&
        identical(session.active,owner) && room.id==id;
    return _parts??=Future<List<Room>>.sync(loader).then((list) {
      if (!current()) return EpisodeQueue.empty;
      final queue=EpisodeQueue.resolve(room,list);
      if (queue.items.isEmpty) {
        _parts=null;
        return EpisodeQueue.empty;
      }
      final focusShelf=this._onReplayShelf && _tvShelfStart.hasFocus;
      setState(()=>_episodeQueue=queue);
      if (focusShelf && queue.items.length>1) this._restoreInlineAfterLoad(owner,id);
      if (_mobileHost) _publishPlayback();
      return queue;
    }).catchError((Object _) {
      if (current()) _parts=null;
      return EpisodeQueue.empty;
    });
  }

  bool _mayAdvance(Decoder player,ReplayProgress clock) =>
      mounted && !leaving && _front && !locked && !floating && !_inApp &&
      !_choosing && !_episodeMenuBusy && !this._onReplayShelf && !_textPanel && !dragging && !clock.seeking &&
      session.canAutoAdvance && identical(session.active,player) &&
      identical(session.replay,clock) && ModalRoute.of(context)?.isCurrent==true;

  bool get _automaticEpisode {
    final store=widget.s.library;
    final choice=session.info?.annotations==null && session.info?.videoFiles==null?
        null:store.preference('video.autoNext');
    return (choice??store.preference('replayAutoNext'))!=false;
  }

  Future<void> _ended(Decoder player) async {
    final clock=session.replay;
    if (!mounted || leaving || clock==null || !clock.episodeEnded || !identical(player,session.active)) return;
    final chapter=session.info?.annotations?.chapter;
    if (chapter!=null && session.info?.sharedVideoPage!=true) widget.onVideoEnded?.call(chapter);
    _attachEpisodes();
    final revision=++_episodeIntent,seekRevision=clock.intent;
    setState(()=>_finished=true);
    _updateWindow();
    _reveal();
    if (!_mayAdvance(player,clock)) return;
    // switchTo starts a new room generation and clears its predecessor's
    // draft. Check again after loading the list: typing may have begun then.
    bool canContinue()=>_automaticEpisode && !_composingLocal && _localDraft.isEmpty;
    if (canContinue()) {
      final id=room.id;
      final queue=await _getEpisodes();
      if (!_mayAdvance(player,clock) || room.id!=id || !_finished ||
          _episodeIntent!=revision || clock.intent!=seekRevision) return;
      final index=queue.index,list=queue.items;
      if (canContinue() && index>=0 && index+1<list.length) {
        notice(context,ClientWords.of(context,'开始播放第 {i} 集',args:{'i':(index+2).toString()}));
        await switchTo(list[index+1]);
        return;
      }
    }
    // A bottom snackbar would cover the editor above the system keyboard.
    if (_discussionKey.currentContext!=null && _local.enabled) {
      _input._tell(ClientWords.of(context,'已结束'));
    } else {
      notice(context,ClientWords.of(context,'已播放完毕'));
    }
  }

  void _seekResumed(Decoder player) {
    if (!mounted || leaving || !identical(session.active,player)) return;
    _episodeIntent++;
    setState(()=>_finished=false);
    _updateWindow();
    _armHide();
  }

  Future<void> _stepEpisode(int step) async {
    if (!_offersParts || leaving || _choosing || locked || floating || _episodeMenuBusy) return;
    final ticket=++_episodeIntent;
    final info=session.info,id=room.id;
    final queue=await _getEpisodes();
    final list=queue.items;
    if (!mounted || leaving || ticket!=_episodeIntent || info!=session.info || room.id!=id ||
        !_front || locked || floating || _inApp || _choosing || _episodeMenuBusy ||
        ModalRoute.of(context)?.isCurrent!=true) return;
    if (list.isEmpty) {
      notice(context,ClientWords.of(context,'分集读取失败，请重试'));
      return;
    }
    final index=queue.index;
    if (index<0 || index+step<0 || index+step>=list.length) {
      notice(context,ClientWords.of(context,index<0?'请重新选择分集':step<0?'已是第一集':'已是最后一集'));
      return;
    }
    await switchTo(list[index+step],keepPaused:session.stage==Stage.paused);
  }

  Future<void> _selectEpisode() async {
    if (_cancelEpisodeLoad()) return;
    if (!_offersParts || leaving || _episodeMenuBusy || locked || floating || !_front || _inApp) return;
    if (this._showReplayShelf && _tvEpisodes.currentState!=null && this._focusInlineParts()) return;
    _episodeIntent++;
    final request=Object();
    _episodeMenu=request;
    if (_clipId==null && session.info?.episodes!=null && _loadedParts.isEmpty) {
      setState(()=>_episodeLoading=true);
    }
    if (_mobileHost) _publishPlayback();
    final toolbar=timeline.currentState;
    final restoreParts=toolbar?.episodeFocused==true;
    final owner=session.active;
    final initial=room.id;
    try {
      await _episodePicker();
    } finally {
      if (mounted && identical(_episodeMenu,request)) {
        _episodeMenu=null;
        if (_episodeLoading) setState(()=>_episodeLoading=false);
        if (_mobileHost) _publishPlayback();
        if (!leaving && _front && !locked && !floating && !_inApp &&
            (identical(session.active,owner) || room.id==initial) && widget.s.televisionLayout &&
            ModalRoute.of(context)?.isCurrent==true) {
          if (restoreParts && controls && toolbar!=null && identical(toolbar,timeline.currentState)) {
            toolbar.restoreEpisodeFocus();
          } else {
            _cinemaFocus.requestFocus();
          }
        }
        _armHide();
      }
    }
  }

  Future<void> _episodePicker() async {
    if(_clipId!=null) { await _recordNavigation(); return; }
    final info = session.info;
    final request=_episodeMenu;
    _hide?.cancel();
    final queue=await _getEpisodes();
    final list=queue.items;
    if (!mounted || leaving || request==null || !identical(_episodeMenu,request) ||
        session.info!=info || !_front || locked || floating || _inApp ||
        ModalRoute.of(context)?.isCurrent!=true) return;
    if (_episodeLoading) setState(()=>_episodeLoading=false);
    // A failed query must stay on the player. Only a confirmed single video
    // may lead directly to its author's catalogue.
    if (list.length==1 && _creatorReplays) {
      await archives();
      if (mounted) _armHide();
      return;
    }
    if (list.length < 2) {
      notice(context,ClientWords.of(context,list.isEmpty?'分集读取失败，请重试':'本场只有一段回放'));
      _armHide();
      return;
    }
    final menu=_EpisodeMenu(widget.s.library,queue,info,creator:_archiveCreator);
    final size=MediaQuery.sizeOf(context);
    final side=widget.s.televisionLayout || size.width>=720 || size.width>size.height;
    final selected=side
        ? await _roomSheet<Room>(context,menu,width:widget.s.televisionLayout?552:456,
            label:ClientWords.of(context,'关闭'))
        : await showModalBottomSheet<Room>(context:context,useSafeArea:true,
            isScrollControlled:true,showDragHandle:true,
            constraints:BoxConstraints(maxHeight:size.height*.81,maxWidth:620),builder:(_)=>menu);
    if (!mounted || leaving || !_front || floating || locked || _inApp ||
        ModalRoute.of(context)?.isCurrent!=true) return;
    // A file handoff under an open picker still belongs to the same list.
    final sameChapter=info?.videoFiles!=null && session.info?.room.id==info?.room.id &&
        identical(session.info?.episodeContentIds,info?.episodeContentIds);
    if (session.info!=info && !sameChapter) return;
    if (selected!=null && selected.id==_archiveCreator?.id) {
      await archives();
    } else if (selected!=null && !identical(selected,queue.current)) {
      await switchTo(selected,keepPaused:session.stage==Stage.paused);
    }
    if (mounted) _armHide();
  }

  // Only a pause issued by this particular incoming call may be undone.
  // Closing the call while hidden defers that decision to the next foreground.
  Object? _mirrorPause;
  Object? _pendingMirrorReturn;

  void _forgetMirrorReturn() {
    if (_mirrorPause==null) return;
    _mirrorPause=null;
    _pendingMirrorReturn=null;
    unawaited(session.setMirrorPaused(false,resume:false));
  }

  Future<void> _resumeMirrorWhenVisible() async {
    final ticket=_pendingMirrorReturn;
    if (ticket==null || !identical(ticket,_mirrorPause) || !mounted || leaving ||
        _minimized || _needsSilence) return;
    final desktop=widget.s.desktop;
    final state=WidgetsBinding.instance.lifecycleState;
    final locked=desktop is DesktopSessionMonitor
        ? (desktop as DesktopSessionMonitor).sessionLocked : null;
    // A visible Windows player can lose focus before the peer hangs up.
    // Only an explicit unlocked session can substitute for foreground focus.
    if (desktop?.playbackHidden==true || locked==true) return;
    if (!(_front && state==AppLifecycleState.resumed) &&
        !(state==AppLifecycleState.inactive && locked==false)) return;
    _pendingMirrorReturn=null;
    _mirrorPause=null;
    await session.setMirrorPaused(false,resume:!_finished);
  }

  Future<void> _toggleMedia() async {
    _forgetMirrorReturn();
    _policyOwner=null;
    _episodeIntent++;
    if (_finished) {
      final clock=session.replay;
      if (clock==null || clock.length<=0) {
        await _retry();
        return;
      }
      final moved=await session.restartFinishedReplay(clock);
      if (!mounted || leaving || !identical(clock,session.replay)) return;
      if (!moved) {
        if (!clock.seeking && clock.episodeEnded && !session.systemPausing && !session.pausedByWindow) {
          await _retry();
        }
      } else if (session.stage==Stage.paused) {
        await session.toggle();
      }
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
        if (session.replay==null && (_episodeOwner!=null || dragging)) _unbindEpisodes();
        this._syncVideoText();
        _syncRewindChat();
        setState(() {});
        _updateWindow();
        if (_minimized || _outside || _policyOwner!=null) scheduleMicrotask(_applyMinimize);
        scheduleMicrotask(_syncListening);
        scheduleMicrotask(_bindPlayer);
        _countTime();
        _rotation?.observe();
        if (_tr.activeListenable.value) {
          if (!_trAttached || !identical(session.active, _trDecoder) ||
              !identical(_trText, _videoText) || !identical(_trReplay, session.replay)) {
            _attachTranslationPlayback();
            // P1-11: Synchronize complete casting state on decoder transition.
            _tr.notifyUnsupportedPlayback(
              _casting != null,
              reason: _casting != null ? 'DLNA 投屏模式不支持同步取音' : '',
            );
          }
          _tr.notifyPlaybackPaused(session.stage == Stage.paused);
        }
        if(_rotation==null) _advance.observe(session);
        _armHide();
      }
    },
    software: widget.s.software,
    initialVolume:()=>_effectiveLevel,
    initialTrim:()=>_trim,
    singleRoom:true,retireDecoder:_handoff(widget.s).retire,
    canReopenPausedReplay:()=>mounted && !leaving && _front && !_hidden &&
        !_outside && !_minimized && !_inApp && !floating && !_needsSilence &&
        (_deadline==null || _deadline!.isAfter(DateTime.now())) &&
        ModalRoute.isCurrentOf(context)==true,
    replayFinished:(player)=>unawaited(_ended(player)),replayResumed:_seekResumed,
  );
  Room get room => session.room ?? widget.initial;
  // Only the archive's own placeholder is a UI label. A provider title
  // or an imported recording's custom name must stay verbatim.
  String get _roomHeading=>_clipId!=null && room.title=='本地录制'
      ?ClientWords.of(context,'录制文件'):room.title;
  Timer? _hide;
  Timer? _sleepTimer;
  DateTime? _deadline, _notifiedDeadline;
  DialogRoute<int>? _warning;
  AppLifecycleListener? _sleepLifecycle;
  int _lastMinutes = 30;

  Future<void> _setTimer() async {
    final previous = _deadline;
    final value = widget.s.televisionLayout
        ? await _tvSleepDuration(context,widget.s,_lastMinutes,previous)
        : await _durationPicker(context,title:'定时关闭',initial:_lastMinutes,running:previous,sleep:true);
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
      _backgroundWatch.cancel();
      _forgetMirrorReturn();
      _policyOwner=null;
      final route = _warning;
      _warning = null;
      if (route != null && route.isActive) route.navigator?.removeRoute(route);
      _rotation?.cancel();
      _rotation = null;
      _advance.usePage(null);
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
  _OverlayRelay? _overlayRelay;
  bool floating = false, systemFull=false;
  void _updateWindow() {
    if (!leaving) widget.s.desktop?.caption(this,room.link?.scheme=='file' || room.id.source=='direct'?'':room.name);
    final playing = !leaving && session.stage == Stage.playing && !_finished;
    _publishPlayback();
    widget.s.window.active(
      this,
      on: playing,
      awake: !_onlySound && widget.s.library.preference('keepOn') != false,
      auto:
          !_onlySound && widget.s.library.preference('autoPip') == true &&
          !widget.s.television && (widget.s.operatingSystem!='ios' || !_inApp),
    );
  }

  _CastSelection? _casting;
  int _receiverEpoch=0;
  IconData get _castMark {
    final selection=_casting;
    final current=session.info?.room;
    return selection!=null && selection.attached && current!=null &&
        room.id==current.id && CastPlan.sameProgramme(selection.source,current)
        ? AstraIcons.castActive : AstraIcons.cast;
  }
  // An attached receiver still needs its stop button after a room switch.
  // Do not start device discovery for a non-transferable playback input.
  bool get _offerCast=>_casting!=null || !MediaLink.requiresClient(room);
  Future<void> _cast() async {
    if (!_offerCast) return;
    final info=session.info;
    if ((info==null || info.lines.isEmpty) && _casting==null) {
      notice(context,'等待媒体地址加载');
      return;
    }
    if (_casting==null && info!=null && (info.videoFiles!=null ||
        info.lines[session.selected.clamp(0,info.lines.length-1)].fragmentsOnly)) {
      notice(context,ClientWords.of(context,'此画质仅支持应用内播放'));
      return;
    }
    _hide?.cancel();
    final id=room.id;
    final account=session.viewerRevision(id);
    final codec=session.preferredCodec;
    bool current()=>mounted && !leaving && _front && !floating && !_inApp && !locked &&
        identical(session.info,info) && room.id==id && session.preferredCodec==codec &&
        session.viewerRevision(id)==account;
    try {
      if (!await widget.s.localDevices(context,'投屏') || !current() ||
          ModalRoute.of(context)?.isCurrent!=true) return;
      final epoch=++_receiverEpoch;
      CastPlan? plan;
      if (info!=null && info.lines.isNotEmpty) {
        final index=session.selected.clamp(0,info.lines.length-1).toInt();
        final split=info.lines[index].audioFile!=null;
        try {
          final output=split?await info.independentVideo():info;
          if (!current() || epoch!=_receiverEpoch || index!=session.selected ||
              !mounted || ModalRoute.isCurrentOf(context)!=true) return;
          plan=CastPlan(output,split?0:index,codec,widget.s.publicSource);
        } catch (_) {
          if (!current() || epoch!=_receiverEpoch || !mounted || index!=session.selected) return;
          if (_casting==null) {
            notice(context,ClientWords.of(context,'此画质仅支持应用内播放'));
            return;
          }
          // Keep controls for an existing receiver even when the new
          // video has no complete, independently playable rendition.
        }
      }
      if (!mounted || !current() || epoch!=_receiverEpoch) return;
      await showModalBottomSheet<void>(context:context,useSafeArea:true,isScrollControlled:true,
        constraints:BoxConstraints(maxWidth:600,maxHeight:MediaQuery.sizeOf(context).height*.86),
        builder:(_)=>_ReceiverSheet(plan:plan,stream:widget.s.receivers,current:_casting,
          samePlayback:()=>current() && epoch==_receiverEpoch,
          detailed:widget.s.library.preference('detailedLines')==true,
          change:(selection) {
            if (mounted && !leaving && epoch==_receiverEpoch) {
              setState(()=>_casting=selection);
              if (_tr.activeListenable.value) {
                _tr.notifyUnsupportedPlayback(selection!=null,reason:selection==null?'':'投屏期间实时取音暂停');
              }
            }
          }));
    } finally { if (mounted && !leaving) _armHide(); }
  }

  bool _openingPicture=false;
  Future<void> _float() async {
    if (session.stage != Stage.playing || _openingPicture || floating || leaving) return;
    if (_canDock && (!widget.s.window.canFloat || !_usesSystemPip(widget.s.library))) {
      widget.dock!.minimize(this);
      return;
    }
    final original=session.active;
    setState(()=>_openingPicture=true);
    final bool ok;
    try {
      ok=await widget.s.window.enter();
    } finally {
      if (mounted) setState(()=>_openingPicture=false);
    }
    if (!mounted || leaving || _inApp || floating || !identical(session.active,original) ||
        session.stage!=Stage.playing) return;
    if (!ok) {
      if (_canDock) {
        notice(context,ClientWords.of(context,'系统画中画未开启，已切换到应用内小窗'));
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
    if (widget.s.desktop!=null) {
      session.setWindowPaused(_needsSilence);
      return;
    }
    final current=session.active;
    if (!identical(current,_policyOwner)) _policyOwner=null;
    if (current==null) return;
    final stop=_needsSilence;
    if (stop && session.stage==Stage.playing && _policyOwner==null && !session.systemPausing) {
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
  void _lockPlayer() {
    if (!mounted || leaving || floating || locked) return;
    _portraitHint(false);
    _hide?.cancel();
    _dropPress();
    _input.cancelDrag();
    timeline.currentState?.cancel();
    setState(() { locked=true; controls=false; });
    _rotation?.observe();
  }

  void _unlockPlayer() {
    if (!mounted || !locked) return;
    setState(() { locked=false; controls=true; });
    _rotation?.observe();
    _ShareInbox.wake(widget.s);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || leaving || locked || floating || ModalRoute.of(context)?.isCurrent!=true) return;
      _cinemaFocus.requestFocus();
      _advance.observe(session);
      _armHide();
    });
  }

  void _windowChanged(WindowMode mode) {
    if (!mounted || leaving) return;
    if (mode==WindowMode.minimized || mode==WindowMode.floating) {
      _episodeIntent++;
      timeline.currentState?.cancel();
      session.replay?.checkpoint();
      _dragOwner=null;
    }
    if (mode==WindowMode.minimized || mode==WindowMode.restored) {
      final before=_minimized;
      _minimized=mode==WindowMode.minimized;
      _rotation?.observe();
      this._syncVideoText();
      unawaited(_applyMinimize());
      if (before && !_minimized) {
        scheduleMicrotask(_resumeMirrorWhenVisible);
        _advance.observe(session);
        if (!locked && !floating) _reveal();
      }
      return;
    }
    setState((){
      floating=mode==WindowMode.floating;
      systemFull=mode==WindowMode.fullscreen;
    });
    _overlayRelay?.close();
    _overlayRelay=floating?_OverlayRelay.connect(this):null;
    this._syncVideoText();
    _countTime();
    _rotation?.observe();
    if (mode==WindowMode.floating) _input.reset(brightness:true);
    if(!floating) _ShareInbox.wake(widget.s);
    if (mode==WindowMode.dismissed && widget.s.library.preference('pipPause')==true) {
      _forgetMirrorReturn();
      _policyOwner=null;
      _backgroundWatch.cancel();
      if (session.stage==Stage.playing || session.stage==Stage.paused) {
        session.pauseFromSystem();
      } else if(session.stage==Stage.buffering || session.stage==Stage.resolving) {
        unawaited(session.sleep());
      }
    } else if (_mobileHost) {
      _policyChanged();
    }
    if (mode==WindowMode.fullscreen && !locked) _reveal();
    if (mode == WindowMode.normal && !locked) {
      if (full) _applyRotation();
      _reveal();
      _advance.observe(session);
    }
  }

  Object? _dragOwner;
  bool get dragging=>_dragOwner!=null;
  bool _choosing = false;
  Timer? _channelTimer,_channelExpiry;
  _ChannelPick? _channelHint;
  bool Function()? _tuningRemote;
  int _channelDelta=0;
  final _cinemaFocus = FocusNode(debugLabel: 'Player canvas');
  final _livePlay=FocusNode(debugLabel:'电视直播播放暂停');
  final _liveTranslate=FocusNode(debugLabel:'电视直播翻译');
  final _replayFocus=FocusNode(debugLabel:'播放控制栏');
  bool get _backToPicture=>widget.s.televisionLayout && controls &&
      !locked && !floating && _replayFocus.hasFocus;
  final _mouseButtons=<int>{};
  bool _mouseInput=false;

  // Desktop focus highlights are traditional for both mouse and keyboard.
  // Observe keys before a focused slider or button consumes them. Never
  // steal keyboard/remote focus while the user navigates the controls.
  KeyEventResult _watchPlayerKeys(KeyEvent event) {
    if (_mouseInput && mounted && !leaving && !event.synthesized &&
        (event is KeyDownEvent || event is KeyRepeatEvent) &&
        _cinemaFocus.hasFocus && ModalRoute.isCurrentOf(context)==true) {
      _mouseInput=false;
      _armHide();
    }
    return KeyEventResult.ignored;
  }

  bool get _mouseDriving=>widget.s.desktop!=null && !widget.s.televisionLayout && _mouseInput;
  bool get _focusedControls=>_cinemaFocus.hasFocus && !_cinemaFocus.hasPrimaryFocus &&
      (widget.s.televisionLayout || !_mouseDriving && FocusManager.instance.highlightMode==FocusHighlightMode.traditional);
  // A desktop window can receive input before Flutter sends its first
  // lifecycle event. This exception is for idle controls only, not playback
  // or background policy. Explicit focus loss still cancels the timer.
  bool get _canAutoHide=>!_minimized && (_front ||
      widget.s.desktop!=null && WidgetsBinding.instance.lifecycleState==null);
  void _armHide() {
    _hide?.cancel();
    if (!mounted || leaving || !_canAutoHide || _tvMenuOpen || _editingCaption || _mouseButtons.isNotEmpty ||
        !controls ||
        _finished || _episodeMenuBusy || _episodeLoading || _textPanel || _composingLocal || _focusedControls ||
        locked ||
        dragging || _volumeDrag!=null || _rewindInput!=null || _rewindOpen ||
        session.stage != Stage.playing)
      return;
    _hide = Timer(const Duration(seconds: 4), () {
      if (!mounted || leaving || !_canAutoHide || _tvMenuOpen || locked || _finished || _episodeMenuBusy ||
          _mouseButtons.isNotEmpty || _volumeDrag!=null || dragging || session.stage!=Stage.playing || !controls)
        return;
      if (ModalRoute.of(context)?.isCurrent != true || _focusedControls || _composingLocal ||
          _episodeLoading || _rewindInput!=null || _rewindOpen || MediaQuery.accessibleNavigationOf(context)) return;
      final track=timeline.currentState;
      // F11 or Space can be pressed with the pointer parked on the timeline.
      // A passive hover must not pin fullscreen controls after a shortcut.
      // Active drags and keyboard focus are protected separately.
      final desktopCinema=widget.s.desktop!=null && !widget.s.televisionLayout && (systemFull || full);
      if (track?.previewing==true || track?.hovering==true && !desktopCinema) {
        _armHide();
        return;
      }
      final refocus = _cinemaFocus.hasFocus;
      setState(() => controls = false);
      if (refocus) _cinemaFocus.requestFocus();
    });
  }

  void _clearChannelHint() {
    _channelExpiry?.cancel();
    _channelExpiry=null;
    _channelHint=null;
  }

  void _reveal() {
    if (!mounted || locked) return;
    _clearChannelHint();
    if (!controls) setState(() => controls = true);
    _armHide();
  }

  // A physical or paired remote can request Back between revealing the
  // toolbar and the frame where its first button becomes focusable.
  int _focusCommand=0;
  int? _enteringBar;
  void _requestBarFocus({required bool ready,required VoidCallback focus}) {
    final owner=session.active,command=++_focusCommand;
    _reveal();
    if (ready && _cinemaFocus.hasPrimaryFocus) {
      focus();
      return;
    }
    _enteringBar=command;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_enteringBar!=command) return;
      _enteringBar=null;
      if (mounted && _front && command==_focusCommand && controls && !locked && !floating && !leaving &&
          !this._onReplayShelf && identical(session.active,owner) &&
          ModalRoute.isCurrentOf(context)==true) focus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _enterReplayActions() {
    final bar=timeline.currentState;
    if (!mounted || leaving || locked || floating || !seekable || bar==null) return false;
    _requestBarFocus(ready:bar.visible,focus:() {
      if (identical(timeline.currentState,bar)) bar.focusActions();
    });
    return true;
  }

  KeyEventResult _wake(FocusNode node, KeyEvent event) {
    final keyboard=HardwareKeyboard.instance;
    if (locked || _typing() || ModalRoute.of(context)?.isCurrent != true) {
      return KeyEventResult.ignored;
    }
    if (widget.s.televisionLayout && !seekable && !event.synthesized &&
        (event is KeyDownEvent || event is KeyRepeatEvent)) {
      final key=event.logicalKey;
      final channel=key==LogicalKeyboardKey.channelUp || key==LogicalKeyboardKey.channelDown;
      if (channel || key==LogicalKeyboardKey.arrowUp || key==LogicalKeyboardKey.arrowDown) {
        final previous=key==LogicalKeyboardKey.channelUp || key==LogicalKeyboardKey.arrowUp;
        if (this._tune(previous?-1:1,channelKey:channel)) return KeyEventResult.handled;
      } else {
        this._cancelTuning();
      }
    }
    // P1-8: Never intercept T / Shift+T / Alt+T when translation is OFF
    // unless the user explicitly enabled translation hotkeys.
    final translationHotkeysReady =
        _tr.preferences.enabled ||
        widget.s.library.preference('enableTranslationShortcuts') == true;
    if (translationHotkeysReady &&
        event is KeyDownEvent &&
        !keyboard.isControlPressed &&
        !keyboard.isMetaPressed) {
      if (event.logicalKey == LogicalKeyboardKey.keyT) {
        if (keyboard.isShiftPressed && !keyboard.isAltPressed) {
          menu(RoomAction.translateMenu);
          return KeyEventResult.handled;
        }
        if (keyboard.isAltPressed && !keyboard.isShiftPressed) {
          setState(() => _transcriptPane = !_transcriptPane);
          return KeyEventResult.handled;
        }
        if (!keyboard.isShiftPressed && !keyboard.isAltPressed) {
          menu(RoomAction.translate);
          return KeyEventResult.handled;
        }
      }
      if (_tr.preferences.enabled &&
          !keyboard.isShiftPressed &&
          !keyboard.isAltPressed &&
          (event.logicalKey == LogicalKeyboardKey.bracketLeft ||
              event.logicalKey == LogicalKeyboardKey.bracketRight)) {
        final delta = event.logicalKey == LogicalKeyboardKey.bracketRight
            ? 100
            : -100;
        final next = _stepCaptionOffset(_tr, delta);
        if (next == null) return KeyEventResult.handled;
        notice(
          context,
          "${ClientWords.of(context, '字幕偏移')} ${TranslateControlSheet.formatOffsetSeconds(next, context: context)}",
        );
        return KeyEventResult.handled;
      }
    }
    if (locked || keyboard.isControlPressed || keyboard.isMetaPressed || keyboard.isAltPressed ||
        keyboard.isShiftPressed || _typing() || ModalRoute.of(context)?.isCurrent!=true) {
      return KeyEventResult.ignored;
    }
    final key=event.logicalKey;
    final state=timeline.currentState;
    final transport=key==LogicalKeyboardKey.mediaRewind || key==LogicalKeyboardKey.mediaFastForward;
    final direction=key==LogicalKeyboardKey.arrowLeft || key==LogicalKeyboardKey.mediaRewind?-1:
        key==LogicalKeyboardKey.arrowRight || key==LogicalKeyboardKey.mediaFastForward?1:0;
    if (seekable && !floating && direction!=0 && state!=null &&
        (transport || _cinemaFocus.hasPrimaryFocus || state.trackFocused || state.remoteActive)) {
      if (event is KeyUpEvent) {
        return state.remoteUp(direction,event)?KeyEventResult.handled:KeyEventResult.ignored;
      }
      if (event is KeyDownEvent || event is KeyRepeatEvent) {
        _reveal();
        // Ignore a repeat continuing across Back, a modal or a decoder swap.
        if (!event.synthesized) {
          state.remoteStep(direction,event.physicalKey,repeat:event is KeyRepeatEvent);
        }
        return KeyEventResult.handled;
      }
    }
    if (!event.synthesized && _cinemaFocus.hasPrimaryFocus && widget.s.desktop==null &&
        !widget.s.televisionLayout && !seekable && !floating && !_choosing && !_inApp &&
        (key==LogicalKeyboardKey.arrowUp || key==LogicalKeyboardKey.arrowDown) &&
        widget.s.library.preference('livePlayRemoteSwitchRoom')==true && RoomQueue.eligible(room) &&
        _rotation==null && _deadline==null) {
      // Keep repeats and key-up on the surface. Only the original physical
      // press can replace a live decoder. Text inputs and menus keep arrows.
      if (event is KeyDownEvent && interruptible) {
        this._adjacentLiveRoom(key==LogicalKeyboardKey.arrowDown);
      }
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent || event.synthesized) return KeyEventResult.ignored;
    if (state!=null && state.remoteActive) {
      if (_TvConfirmRelease.keys.contains(key)) {
        _TvConfirmRelease.capture(event.physicalKey);
        state.finish(ReplayInput.remote);
        _reveal();
        return KeyEventResult.handled;
      }
      if (key==LogicalKeyboardKey.arrowUp || key==LogicalKeyboardKey.arrowDown ||
          key==LogicalKeyboardKey.contextMenu || key==LogicalKeyboardKey.mediaPlayPause ||
          key==LogicalKeyboardKey.mediaPlay || key==LogicalKeyboardKey.mediaPause ||
          key==LogicalKeyboardKey.mediaTrackNext || key==LogicalKeyboardKey.mediaTrackPrevious) {
        state.cancel();
      }
    }
    if (seekable && !floating && state!=null && state.trackFocused) {
      if (key==LogicalKeyboardKey.arrowUp) {
        _cinemaFocus.requestFocus();
        return KeyEventResult.handled;
      }
      if (key==LogicalKeyboardKey.arrowDown || _TvConfirmRelease.keys.contains(key)) {
        if (_TvConfirmRelease.keys.contains(key)) _TvConfirmRelease.capture(event.physicalKey);
        state.leaveTrack();
        return KeyEventResult.handled;
      }
    }
    if (seekable && !floating && (key==LogicalKeyboardKey.mediaTrackNext ||
        key==LogicalKeyboardKey.mediaTrackPrevious) && _offersParts) {
      final step=key==LogicalKeyboardKey.mediaTrackNext?1:-1;
      if (_clipId!=null) {
        unawaited(_recordNavigation(step));
      } else {
        unawaited(_stepEpisode(step));
      }
      return KeyEventResult.handled;
    }
    if (seekable && !floating && (key==LogicalKeyboardKey.mediaPlayPause ||
        key==LogicalKeyboardKey.mediaPlay || key==LogicalKeyboardKey.mediaPause)) {
      _reveal();
      final paused=_finished || session.stage==Stage.paused;
      if (key==LogicalKeyboardKey.mediaPlayPause || key==LogicalKeyboardKey.mediaPlay && paused ||
          key==LogicalKeyboardKey.mediaPause && !paused) unawaited(_toggleMedia());
      return KeyEventResult.handled;
    }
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
    if (!seekable && widget.s.televisionLayout && _cinemaFocus.hasPrimaryFocus &&
        event.logicalKey==LogicalKeyboardKey.arrowDown) {
      this._focusLiveBar();
      return KeyEventResult.handled;
    }
    final enterReplayBar=widget.s.televisionLayout && key!=LogicalKeyboardKey.space &&
        _TvConfirmRelease.keys.contains(key);
    if (seekable && !floating && state!=null && _cinemaFocus.hasPrimaryFocus &&
        (key==LogicalKeyboardKey.arrowDown || enterReplayBar)) {
      if (enterReplayBar) _TvConfirmRelease.capture(event.physicalKey);
      _enterReplayActions();
      return KeyEventResult.handled;
    }
    if (this._showReplayShelf && _cinemaFocus.hasPrimaryFocus && key==LogicalKeyboardKey.arrowUp &&
        this._focusInlineParts()) return KeyEventResult.handled;
    if (seekable && _offersParts && _cinemaFocus.hasPrimaryFocus && event.logicalKey == LogicalKeyboardKey.arrowUp) {
      unawaited(_selectEpisode());
      return KeyEventResult.handled;
    }
    if (widget.s.desktop!=null && _cinemaFocus.hasPrimaryFocus) {
      if (event.logicalKey==LogicalKeyboardKey.keyR && !floating && !_choosing) {
        unawaited(_retry());
        return KeyEventResult.handled;
      }
      if (event.logicalKey==LogicalKeyboardKey.space) {
        _reveal();
        unawaited(_toggleMedia());
        return KeyEventResult.handled;
      }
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
    const wake = [
      ..._TvConfirmRelease.keys,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
    ];
    if (!wake.contains(event.logicalKey)) return KeyEventResult.ignored;
    if (!controls) {
      _reveal();
      return KeyEventResult.handled;
    }
    _armHide();
    if (_cinemaFocus.hasPrimaryFocus && _TvConfirmRelease.keys.contains(key)) {
      unawaited(_toggleMedia());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool get seekable => room.finitePlayback;
  final timeline = GlobalKey<_TimelineControlsState>();
  (bool,bool,bool,bool,RoomId)? _appleState;
  bool full = false, locked = false, controls = true, leaving = false;
  late bool _masterChat=_chatEnabled(widget.s.library);
  late bool chat=_onPicture(widget.s.library);
  late bool showNames = widget.s.library.preference('showChatNames') != false;
  late _GiftDisplay _gifts=_GiftDisplay(widget.s.library);
  void _readGifts() {
    if (!mounted) return;
    setState(()=>_gifts=_GiftDisplay(widget.s.library));
    if (!_gifts.fly) conversation.clearFlyingGifts();
    revision.value++;
  }

  late bool _quickHighlights = widget.s.library.preference('showFullscreenSuperChat') != false;
  late bool _listChat = widget.s.library.preference('danmakuListEnabled') == true;
  late int _listRows = preferenceRules['danmakuListRows']!.normalize(
    widget.s.library.preference('danmakuListRows')) as int;
  late bool _listCards = widget.s.library.preference('danmakuListStyle') == 'card';
  late String _listSpacing = preferenceRules['danmakuListLineSpacing']!.normalize(
    widget.s.library.preference('danmakuListLineSpacing')) as String;
  late int _listSize = preferenceRules['danmakuListFontSize']!.normalize(
    widget.s.library.preference('danmakuListFontSize')) as int;

  Future<void> _insights([int tab = 0, bool history = false]) async {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _hide?.cancel();
    final source = widget.s.catalog.all.where((item) => item.id == room.id.source).firstOrNull;
    await showModalBottomSheet<void>(context:context,useSafeArea:true,isScrollControlled:true,
      requestFocus:true,
      constraints:const BoxConstraints(maxWidth:670),showDragHandle:true,
      builder:(_) => FractionallySizedBox(heightFactor:.8,child:
        _Insights(conversation,widget.s.library,source?.title ?? room.id.source,section:tab,
          history:history,tv:widget.s.televisionLayout,showNames:showNames,questionCovers:_questionCovers)));
    if (!mounted) return;
    if (widget.s.televisionLayout && ModalRoute.of(context)?.isCurrent == true &&
        !_cinemaFocus.hasFocus && _cinemaFocus.canRequestFocus) {
      _cinemaFocus.requestFocus();
    }
    _armHide();
  }

  Widget _compactChat(Widget Function(Rect?) flights,EdgeInsets safe) =>
      LayoutBuilder(builder:(context,box) {
    final textSize=_listSize>0?_listSize.toDouble():box.maxWidth<600?13.0:16.0;
    final gap=switch (_listSpacing) {'compact'=>2.0,'loose'=>8.0,_=>4.0};
    final rowHeight=MediaQuery.textScalerOf(context).scale(textSize)*1.45+gap+(_listCards?8:2);
    final top=safe.top+(box.maxHeight>=260?60.0:12.0);
    if (_opacity<=0 || _area<=0 || !box.hasBoundedHeight) return flights(null);
    final bottom=safe.bottom+(controls && !locked?(seekable?104.0:_showRuler?112.0:68.0):14.0)+
        (_videoText?.showCaptions==true?math.min(94.0,box.maxHeight*.18):0.0)+_listBottom;
    // Use the same height budget for the transcript and the exclusion
    // rectangle passed to the rolling layer. Never reserve a partial row.
    final fraction=math.min(_area,_upright && _portraitChat=='upperQuarter' ? .25 : .36);
    final available=math.min(box.maxHeight-top-bottom,math.min(320.0,box.maxHeight*fraction));
    final count=box.maxHeight-top-bottom<rowHeight?0:
        (available/rowHeight).floor().clamp(1,_listRows).toInt();
    final right=safe.right+12;
    final width=math.min(340.0,(box.maxWidth-safe.horizontal)*.55);
    if (count==0 || width<=14) return flights(null);

    // Changes to the transcript should not rebuild the moving layer unless
    // the area it must avoid has changed. The revision can tick many times
    // between changes of room, settings, orientation or safe insets.
    Rect? occupied;
    Widget? moving;
    return ValueListenableBuilder<int>(valueListenable:revision,builder:(ctx,_,_) {
      final rows=<ChatEvent>[];
      final live=_videoText==null;
      final length=live?conversation.messages.length:_videoRows.length;
      for (var i=length-1;i>=0 && rows.length<count;i--) {
        final entry=live?conversation.messages.elementAt(i):_videoRows.elementAt(i).$2;
        if (_visibleMessage(entry)) rows.add(entry);
      }
      final height=rows.length*rowHeight;
      final area=rows.isEmpty?null:Rect.fromLTWH(
          box.maxWidth-right-width,box.maxHeight-bottom-height,width,height).inflate(4);
      if (moving==null || occupied!=area) {
        occupied=area;
        moving=flights(area);
      }
      return Stack(fit:StackFit.expand,children:[
        moving!,
        if (rows.isNotEmpty) Positioned(right:right,bottom:bottom,width:width,
          child:IgnorePointer(child:RepaintBoundary(child:Column(
            mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.end,
            children:[
              for (final entry in rows.reversed)
                SizedBox(key:ObjectKey(entry),height:rowHeight,child:Align(
                  alignment:Alignment.centerRight,
                  child:DecoratedBox(decoration:BoxDecoration(
                    color:Colors.black.withValues(alpha:_listCards ? .58 : .36),
                    borderRadius:BorderRadius.circular(7)),
                    child:Padding(padding:EdgeInsets.symmetric(horizontal:7,vertical:_listCards?3:0),
                      child:Text.rich(TextSpan(children:[
                        if (_mark(entry) case final mark?)
                          _senderStar(ctx,textSize,_markColor(mark.style,Theme.of(ctx).colorScheme)),
                        ?_questionSpan(entry,textSize),
                        if (showNames && entry.author.isNotEmpty) TextSpan(text:_chatAuthor(ctx,entry)+'  '),
                        _chatContent(entry,widget.s.covers,textOnly:_plainChat,size:textSize*1.15,
                            giftText:_chatPresentationText(context,entry,room,showNames)),
                      ]),maxLines:1,overflow:TextOverflow.ellipsis,
                          style:TextStyle(color:Colors.white,height:1.25,fontSize:textSize)))))),
            ])))),
      ]);
    });
  });

  bool _visibleMessage(ChatEvent event)=>_gifts.visible(event);
  double volume = 100;
  bool muted = false;
  int _lookRevision=0;
  late double font=DanmakuLook.readMetric(widget.s.library,'danmakuFontSize',tv:widget.s.televisionLayout);
  late double speed=DanmakuLook.readMetric(widget.s.library,'danmakuSpeed',tv:widget.s.televisionLayout);

  void _readLook() {
    final db=widget.s.library;
    _lookRevision++;
    _area=DanmakuLook.readMetric(db,'danmakuArea');
    _opacity=DanmakuLook.readMetric(db,'danmakuOpacity');
    _plainChat=db.preference('noEmojiMode')==true;
    _stroke=db.preference('enableDanmakuStroke')!=false;
    font=DanmakuLook.readMetric(db,'danmakuFontSize',tv:widget.s.televisionLayout);
    speed=DanmakuLook.readMetric(db,'danmakuSpeed',tv:widget.s.televisionLayout);
  }
  BoxFit fit = BoxFit.contain;
  bool mirror = false;
  int _mirrorIntent=0;
  late final bool _observeDesktopKeys=widget.s.desktop!=null;

  Future<bool> _prepareMirror(BuildContext panel) async {
    final intent=++_mirrorIntent;
    final owner=room.id;
    bool current()=>mounted && panel.mounted && !leaving && intent==_mirrorIntent &&
        owner==room.id && !_onlySound && ModalRoute.isCurrentOf(panel)!=false;
    // A quality change can replace the decoder while the platform is
    // attaching the texture. Never mark a still-direct output as mirrored.
    for (var attempt=0;attempt<3 && current();attempt++) {
      final output=session.active;
      if (output is! DirectVideoOutput) return true;
      try {
        await output.useTexture();
      } catch (_) {
        if (!current()) return false;
        if (!identical(session.active,output)) continue;
        break;
      }
      if (current() && identical(session.active,output)) return true;
    }
    if (current()) notice(panel,ClientWords.of(panel,'切换视频输出失败，请稍后重试'));
    return false;
  }
  @override
  void initState() {
    super.initState();
    mirror = widget.s.library.preference('mirror') == true;
    fit=_savedFit(widget.s.library);
    _readLook();
    FocusManager.instance.addListener(_armHide);
    if (_observeDesktopKeys) FocusManager.instance.addEarlyKeyEventHandler(_watchPlayerKeys);
    _restoreAudio(widget.initial.id);
    _windowEvents = widget.s.window.modes.listen(_windowChanged);
    final desktop=widget.s.desktop;
    if (desktop!=null) {
      // A replacement route can inherit an already full-screen window.
      // The shell will not necessarily send another transition event.
      final first=widget.initial;
      desktop.caption(this,first.link?.scheme=='file' || first.id.source=='direct'?'':first.name);
      systemFull=desktop.systemFull;
      floating=desktop.miniature;
      _minimized=desktop.playbackHidden;
      if (_minimized) session.setWindowPaused(_needsSilence);
    }
    _tr.activeListenable.addListener(_onTranslationActiveChanged);
    _chatPolicySub = _tr.changes.listen((_) => _syncChatTranslation());
    if (_tr.activeListenable.value) {
      _trAttached = true;
      _tr.attachRoom(widget.initial);
    }
    _initListening();
    final state = WidgetsBinding.instance.lifecycleState;
    _front = state == AppLifecycleState.resumed;
    _hidden = state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
    _visibility = AppLifecycleListener(onStateChange:(state) {
      _front = state == AppLifecycleState.resumed;
      _rotation?.observe();
      if (!_front) {
        this._cancelTuning();
        _focusCommand++;
        _episodeIntent++;
        _cancelEpisodeLoad();
        timeline.currentState?.cancel();
        session.replay?.checkpoint();
        // A window can lose focus before the final pointer-up. Release
        // the gesture without suspending playback in a visible window.
        _dropPress();
        _contacts.clear();
        _seekContacts.clear();
        _mouseButtons.clear();
        _hide?.cancel();
        _input.background();
      } else {
        _input.foreground();
      }
      _onVisibility(state);
      this._syncVideoText();
      if (_pendingMirrorReturn!=null) scheduleMicrotask(_resumeMirrorWhenVisible);
      if (_front) {
        _armHide();
        if (!_mobileHost && session.stage==Stage.buffering) scheduleMicrotask(bindChat);
        if (mounted && !leaving && session.stage==Stage.failed) _advance.observe(session);
      }
      _countTime();
    });
    _sleepLifecycle = AppLifecycleListener(onResume:() {
      if (_deadline != null) _tickSleep();
    });
    _playingFile=widget.s.recorder.holdPlayback(widget.initial);
    session.enter(widget.initial);
    final page=widget.page;
    if(page!=null && !page.timed) _advance.usePage(page);
    final rotation=page!=null && page.timed?RotationPlan.forPage(widget.s.library,page):widget.rotation;
    if(rotation!=null) WidgetsBinding.instance.addPostFrameCallback((_) {
      if(mounted && !leaving && room.id==widget.initial.id && _rotation==null) {
        this._startRotation(rotation);
      }
    });
  }

  @override
  void dispose() {
    if(_volumeWrite!=null || _volumeDrag!=null) rememberVolume();
    this._cancelTuning();
    _clearChannelHint();
    unawaited(_chatPolicySub?.cancel());
    _tr.activeListenable.removeListener(_onTranslationActiveChanged);
    if (_trAttached) {
      _trAttached = false;
      _tr.detachRoom(room.id.key);
    }
    _captionOccupiedRect = null;
    _resetChatTranslation();
    _volumeDrag=null;
    _rotation?.cancel();
    _watchGeometry(null);
    _unbindEpisodes();
    this._dropVideoText();
    _sleepLifecycle?.dispose();
    _visibility?.dispose();
    _backgroundWatch.cancel();
    _forgetMirrorReturn();
    _hideTransition?.cancel();
    _local.dispose();
    _sleepTimer?.cancel();
    _entryTimer?.cancel();
    _advance.dispose();
    _overlayRelay?.close();
    _overlayRelay=null;
    _windowEvents?.cancel();
    _systemClock.clear();
    final desktop=widget.s.desktop;
    if (desktop is DesktopVideoRelease) {
      (desktop as DesktopVideoRelease).releaseVideo(this);
    } else {
      desktop?.caption(this,null);
      desktop?.restoreVideo();
    }
    _input.dispose();
    unawaited(widget.s.screen?.leaveVideo(this));
    final controls=widget.s.window;
    _displayRateFor(widget.s).playing(this,null);
    if (controls is PhonePlayback) controls.playback(this,null);
    widget.s.window.active(this, on: false, auto: false, awake: false);
    FocusManager.instance.removeListener(_armHide);
    if (_observeDesktopKeys) FocusManager.instance.removeEarlyKeyEventHandler(_watchPlayerKeys);
    _hide?.cancel();
    _livePlay.dispose();
    _liveTranslate.dispose();
    _tvShelfFocus.dispose();
    _tvShelfStart.dispose();
    _replayFocus.dispose();
    _cinemaFocus.dispose();
    final release=_playingFile;
    _playingFile=null;
    unawaited(session.dispose().whenComplete(() {release?.call();}));
    _rewindComments.dispose();
    _readingPosition.clear();
    conversation.close();
    revision.dispose();
    input.close();
    super.dispose();
  }

  void _acceptRoomMix(int trim,{required double? level,required bool silent}) {
    setState(() {
      _trim=trim;
      if(level!=null) {
        _volumeWrite?.cancel();
        _volumeWrite=null;
        volume=level;
        muted=silent;
        _audioIntent++;
      }
    });
    _publishPlayback();
  }

  int _audioIntent=0;
  Future<void> applyVolume() async {
    final target=session.active;
    if(target==null) return;
    final revision=++_audioIntent;
    var applied=false;
    try { applied=await session.adjustAudio(); } catch (_) {}
    if(!mounted || leaving || revision!=_audioIntent || session.active!=target) return;
    _publishPlayback();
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
    final visit=remoteGeneration;
    final value=await enterVolume(context);
    if(!mounted || leaving || locked || visit!=remoteGeneration || value==null) return;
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
          if (v != null && ModalRoute.isCurrentOf(ctx)==true) Navigator.pop(ctx, v.clamp(0, 100));
        }

        return AlertDialog(
          title: const AstraText('播放器音量'),
          content: TextFormField(
            autofocus: true,
            initialValue: value,
            onChanged: (text) => value = text,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(3),
            ],
            decoration: InputDecoration(
              helperText: ClientWords.of(ctx,'0–100，更高响度请调整房间增益'),
              helperMaxLines: 3,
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

  late List<Room>? _relatedOrder=widget.related?widget.origin:null;

  List<Room>? get _activeGroup {
    final previous=_relatedOrder;
    if(previous==null || !previous.any((row)=>row.id==room.id)) return null;
    final others=widget.s.library.related(room.id);
    if(others.isEmpty) return null;
    final members={room.id:room,for(final item in others) item.id:item};
    return [for(final row in previous) if(members.remove(row.id) case final item?) item,...members.values];
  }

  Future<void> details() async {
    final original=room.id;
    _RelatedOrigin? group;
    Room? creator;
    final next=await _details(context,widget.s,room,chat:conversation,onGroup:(v)=>group=v,
      rotating:_rotation?.plan.linked==true,
      onCreator:(value)=>creator=value);
    if(!mounted || original!=room.id) return;
    this._applyRelated(group);
    this._recheckRotation();
    setState(() {});
    if (next == null) return;
    if ((next.id.source=='replay' || next.jdRecording) && room.id.source!='replay') {
      if (!room.jdRecording && next.id!=room.id) liveParent=room;
      _replayOwner=creator??room;
    }
    await switchTo(next);
  }

  int remoteGeneration = 1;
  void exitRemote() {
    _forgetMirrorReturn();
    leaving = true;
    remoteGeneration++;
  }
  Future<void> changeRemoteVolume(double? value,bool toggle) async {
    if(!mounted || leaving || (!toggle && (value==null || !value.isFinite))) return;
    setState(() {
      if (toggle) {
        muted = !muted;
      } else {
        _changeLevel(value!.clamp(0,1) * 100);
      }
    });
    rememberVolume();
    if(!_inApp) _indicateSound();
    await applyVolume();
  }
  Room? _interruptedFrom;
  bool get canInterruptPlayback=>interruptible && _advance.page==null;
  bool get interruptible => mounted && _front && !locked && !floating && !leaving && !_needsSilence &&
      !_choosing && !_inApp && !dragging &&
      _rotation == null && _deadline == null && RoomQueue.eligible(room) &&
      (session.stage == Stage.playing || session.stage == Stage.failed) &&
      ModalRoute.of(context)?.isCurrent == true;

  bool _newBroadcast(Room next) {
    if(next.id!=room.id) return false;
    if(room.chatRoom!=next.chatRoom && next.liveOccurrence.isNotEmpty) return true;
    if (next.id.source=='youtube') {
      final selected=YouTubeAddress.selected(next);
      if (selected.isNotEmpty && selected!=YouTubeAddress.selected(room)) return true;
      if (room.status!=Broadcast.live && next.status==Broadcast.live) return true;
      if (next.facts?.upcoming==true && room.facts?.upcoming!=true &&
          session.stage==Stage.failed) return true;
    }
    final changed=next.channelChangeFrom(room);
    if (changed!=null) return changed;
    final prior=room.streamOccurrence,current=next.streamOccurrence;
    return prior.isNotEmpty && current.isNotEmpty && prior!=current;
  }

  void interrupt(Room next) {
    if (room.id==next.id) {
      if (_newBroadcast(next)) {
        // Rebind the decoder and chat without growing the return stack.
        _advance.reset();
        unawaited(switchTo(next,interrupting:true));
      } else if (session.stage==Stage.failed) {
        unawaited(_retry());
      }
      return;
    }
    _interruptedFrom ??= room;
    _advance.reset();
    notice(context,'观看计划已打开 ' + next.name + '，返回可继续观看原直播间');
    unawaited(switchTo(next,interrupting:true));
  }

  Future<void> switchTo(Room next,{bool automatic=false,bool interrupting=false,bool keepPaused=false,bool rotating=false,_ChannelPick? tuning}) async {
    this._cancelTuning();
    // A different page can intentionally reuse the same video file.
    if (!mounted || !next.hasVideoPosition && next.id==room.id && next.sameEpisode(room) &&
        (room.chatRoom==next.chatRoom || room.episodeCid.isNotEmpty && next.episodeCid.isNotEmpty) &&
        (next.id.source!='iptv' || next.sameChannelSelection(room)) && !_newBroadcast(next)) return;
    _focusCommand++;
    _editingCaption = false;
    _transcriptPane = false;
    _captionOccupiedRect = null;
    _resetChatTranslation();
    _trDecoder = null;
    _trText = null;
    _trReplay = null;
    if (_trAttached) {
      _tr.detachRoom(room.id.key);
      if (_tr.activeListenable.value) {
        _tr.attachRoom(next);
      } else {
        _trAttached = false;
      }
    } else if (_tr.activeListenable.value) {
      _trAttached = true;
      _tr.attachRoom(next);
    }
    if (!seekable || !next.finitePlayback) _tvWindowed=false;
    if(!rotating) this._manualRotationTarget(next);
    _backgroundWatch.cancel();
    if(_volumeWrite!=null || _volumeDrag!=null) rememberVolume();
    _unbindEpisodes();
    this._dropVideoText();
    _watchGeometry(null);
    _reportedTrim=null;
    _appliedSound=null;
    _videoW = _videoH = 0;
    _input.reset(brightness:!_front);
    _chatShare=null;
    _forgetMirrorReturn();
    remoteGeneration++;
    _localDraft='';
    final composer=_composerRoute;
    if (composer!=null && composer.isCurrent) composer.navigator?.pop();
    // A fallback after an interrupted broadcast ends is still part of
    // that interruption. Only a manual switch abandons the return path.
    if ((!interrupting && !automatic) || next.id==_interruptedFrom?.id) _interruptedFrom=null;
    if (!automatic) _advance.reset();
    if (next.id.source!='replay' && !(next.jdRecording && next.fromArchive)) { liveParent=null;_replayOwner=null; }
    _rewindComments.dispose();
    _bufferingChat=null;
    conversation.close();
    _restored = null;
    _local.endCombo();
    _effects.currentState?.clear();
    _dropPress();
    _contacts.clear();
    _seekContacts.clear();
    _flight = GlobalKey<_FlightCanvasState>();
    _portraits = GlobalKey<_PortraitFlightsState>();
    conversation = _newConversation();
    special = false;
    _guestHintDismissed=false;
    _restoreAudio(next.id);
    _clearChannelHint();
    _channelHint=tuning;
    controls=tuning==null;
    if (tuning!=null) {
      _channelExpiry=Timer(const Duration(seconds:3),() {
        if (mounted) setState(()=>_channelHint=null);
      });
    }
    final previousFile=_playingFile;
    _playingFile=widget.s.recorder.holdPlayback(next);
    try {
      final opening=session.enter(next,keepPaused:keepPaused,interrupting:interrupting);
      if (full && !floating && _roomPicture.choice!=RoomAxis.automatic) _applyRotation();
      await opening;
    } finally { previousFile?.call(); }
  }

  Room? liveParent,_replayOwner;
  bool get canReplay =>
      (widget.s.catalog.lookup('replay', Capability.replay) as ReplayDirectory)
          .sites
          .contains(room.id.source);
  Future<void> archives() async {
    final original=room;
    final creator=_archiveCreator??liveParent??original;
    Room? selectedCreator;
    final selection = await Navigator.push<Room>(
      context,
      MaterialPageRoute<Room>(settings:const RouteSettings(name:'/replay_archives'),
          builder: (_) => _Archives(widget.s,creator:creator,playing:original.id,
        onCreator:(value)=>selectedCreator=value)),
    );
    if (!mounted || leaving || room.id!=original.id || selection==null) return;
    if (original.id.source!='replay' && !original.jdRecording && selection.id!=original.id) liveParent=original;
    _replayOwner=selectedCreator??_ownerOfRecording(selection);
    await switchTo(selection);
  }

  Future<void> toLive() async {
    final original = liveParent;
    if (original != null) {
      liveParent = null;
      await switchTo(original);
    }
  }

  Future<void> follow() async {
    final item=room;
    if(await _setFollowing(context,widget.s,item,!FollowIdentity.followed(widget.s.library,item)) && mounted) {
      setState((){});
    }
  }

  void back() {
    this._cancelTuning();
    final enteringBar=widget.s.televisionLayout && _enteringBar==_focusCommand;
    _focusCommand++;
    if (leaving || _cancelEpisodeLoad()) return;
    if (_editingCaption || _transcriptPane) {
      setState(() { _editingCaption=false; _transcriptPane=false; });
      return;
    }
    _episodeIntent++;
    if (timeline.currentState?.cancel()==true) { _reveal();return; }
    if (this._onReplayShelf) {this._tvPicture();return;}
    if (enteringBar || _backToPicture) {
      _cinemaFocus.requestFocus();
      setState(()=>controls=false);
      return;
    }
    if (_inApp) { widget.dock!.close();return; }
    if (locked) {
      _unlockPlayer();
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

  // Drafts live only in this player. Inline and fullscreen fields may be
  // mounted at the same time during a rotation or a route transition.
  String _localDraft='';
  int _draftView=0;
  bool _composingLocal=false;
  ModalRoute<void>? _composerRoute;

  String? _commitLocal(String value) {
    final text=value.trim();
    if (!_local.enabled) return '请先在本地互动设置中启用';
    if (text.isEmpty || text.characters.length>120) return '弹幕最长 120 字';
    final InteractionRecord saved;
    try {
      saved=_local.chat(room,text);
    } catch (_) {
      return '本机存储出错，弹幕未保存';
    }
    // The journal is the commit point. A display problem must never
    // encourage a retry that would record the same message twice.
    try {
      _useRecord(saved);
    } catch (_) {
      if (mounted) notice(context,ClientWords.of(context,'弹幕已保存，暂时无法显示'));
    }
    return null;
  }

  void send(String value) {
    if (value.trim().isEmpty) return;
    final error=_commitLocal(value);
    if (error!=null && mounted) notice(context,ClientWords.of(context,error));
  }

  Widget _localField({BuildContext? sheet}) {
    final owner=remoteGeneration;
    final target=room.id;
    bool current()=>mounted && !leaving && owner==remoteGeneration && target==room.id &&
        (sheet==null || sheet.mounted && ModalRoute.isCurrentOf(sheet)==true);
    return LocalMessageBar.checked(
      key:ValueKey((target,owner,_draftView)),
      autofocus:sheet!=null,
      initialDraft:_localDraft,
      onDraftChanged:(text) {
        if (current()) _localDraft=text;
      },
      onTools:() {
        if (!current()) return;
        if (sheet!=null) Navigator.pop(sheet);
        unawaited(_interact());
      },
      onSend:(text) {
        if (!mounted || sheet!=null && !sheet.mounted) return '直播间已切换，请重新输入';
        if (!current()) return ClientWords.of(sheet??context,'直播间已切换，请重新输入');
        final failure=_commitLocal(text);
        if (failure!=null) return ClientWords.of(sheet??context,failure);
        _localDraft='';
        if (sheet!=null && sheet.mounted) Navigator.pop(sheet);
        return null;
      },
    );
  }

  Future<void> _composeLocal() async {
    if (_composingLocal || !mounted || leaving) return;
    if (!_local.enabled) {
      await _interact();
      return;
    }
    final owner=remoteGeneration;
    _composingLocal=true;
    _hide?.cancel();
    try {
      await showModalBottomSheet<void>(context:context,isScrollControlled:true,useSafeArea:true,
        builder:(ctx) {
          _composerRoute=ModalRoute.of<void>(ctx);
          if (!mounted || leaving || owner!=remoteGeneration) {
            return const SafeArea(child:Padding(padding:EdgeInsets.all(20),
              child:AstraText('直播间已切换，请重新输入')));
          }
          return Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(ctx).bottom),
            child:SafeArea(top:false,child:SingleChildScrollView(primary:false,
              child:_localField(sheet:ctx))));
        },
      );
    } finally {
      _composerRoute=null;
      _composingLocal=false;
      if (mounted && !leaving) {
        // Recreate any inline field mounted behind the sheet from the
        // final draft, including the empty value after a successful send.
        setState(()=>_draftView++);
        _armHide();
      }
    }
  }

  Future<void> _visitRoom() async {
    final id = room.shareId, page = id.sharePage;
    if (page == null) return;
    if (widget.s.televisionLayout && widget.s.qr!=null) {
      await _tvPublicAddress(context,widget.s,page);
      return;
    }
    try {
      if (await widget.s.visitRoom?.call(id) == true) return;
    } catch (_) { /* A TV may have no registered browser. */ }
    if (!mounted || room.shareId != id) return;
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const Text('暂未打开直播间网页'),
      content:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        const Text('系统未打开这个链接。可复制到浏览器，或在系统应用设置中检查默认浏览器。返回后继续留在直播间。'),
        const SizedBox(height:10),SelectableText(page.toString()),
      ]),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('返回')),
        FilledButton(onPressed:() async {
          try {
            await _copyPublicRoom(ctx,page.toString());
            if (ctx.mounted) Navigator.pop(ctx);
          } catch (_) {
            if (ctx.mounted) notice(ctx,'请手动复制直播间链接');
          }
        },child:const AstraText('复制链接')),
      ]));
  }

  bool get _linkAvailable=>!seekable && widget.s.publicSource!=null && MediaLink.supported(room);

  Future<void> _playbackLink() async {
    if (!mounted || leaving || floating || !_linkAvailable || _choosing) return;
    final target=room;
    bool current()=>mounted && !leaving && !floating && !seekable && room.id==target.id;
    _hide?.cancel();
    _choosing=true;
    try {
      await _mediaLinkSheet(context,widget.s,target,current:current);
    } finally {
      _choosing=false;
      if (current() && ModalRoute.isCurrentOf(context)==true) {
        _cinemaFocus.requestFocus();
        _reveal();
      }
    }
  }

  Future<void> _showMetrics() async {
    if(!mounted || leaving || floating || _choosing || locked) return;
    _hide?.cancel();
    final tv=widget.s.televisionLayout;
    _choosing=true;
    try {
      await _roomSheet<void>(context,_MediaInfo(session,television:tv),width:tv?520:420,
          videoEnd:tv?0:_videoBottom(),label:ClientWords.of(context,'关闭播放信息'));
    } finally {
      _choosing=false;
      if(mounted && !leaving && !floating && ModalRoute.isCurrentOf(context)==true) {
        if (_cinemaFocus.canRequestFocus) _cinemaFocus.requestFocus();
        _reveal();
      }
    }
  }

  RoomAction? _activeTool;

  Object? _rewindInput;
  bool _rewindOpen=false;
  bool get _offerRewind=>!seekable && !floating && !_onlySound && !session.sourceAudioOnly && session.canBuffer &&
      session.active is LiveBuffer && identical(session.active,session.liveBuffer);
  bool get _showRuler=>_offerRewind && !widget.s.televisionLayout &&
      session.canSeekBuffer && !locked &&
      (session.stage==Stage.playing || session.stage==Stage.paused);

  void _holdRewind(Object owner,bool hold) {
    if (hold) {
      _rewindInput=owner;
      _hide?.cancel();
    } else if (identical(_rewindInput,owner)) {
      _rewindInput=null;
      // The slider may have been removed by a source change in this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !leaving && _rewindInput==null) _armHide();
      });
    }
  }

  Future<void> _openRewind() async {
    if (!mounted || leaving || !_offerRewind || _rewindOpen || _rewindInput!=null) return;
    _rewindOpen=true;
    _hide?.cancel();
    try {
      await _rewindSheet(context,session,widget.s,_rewindComments);
    } finally {
      _rewindOpen=false;
      if (mounted && !leaving) _armHide();
    }
  }

  Widget _liveTransport(bool cinema) {
    if (widget.s.televisionLayout) {
      return Focus(focusNode:_replayFocus,canRequestFocus:false,skipTraversal:true,
          child:ExcludeFocus(excluding:_tvMenuOpen,child:this._televisionBar()));
    }
    final buttons=SizedBox(height:56,child:bar(cinema));
    final source=session.liveBuffer;
    if (!_showRuler || source==null) return buttons;
    final epoch=_rewindComments.windowEpoch;
    return LayoutBuilder(builder:(_,bounds) {
      if (bounds.maxHeight<100 || bounds.maxWidth<230) return buttons;
      return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        _LiveSeek(session,source,_rewindComments,key:ValueKey((source,epoch)),
          onDetails:_openRewind,onHold:_holdRewind),
        buttons,
      ]);
    });
  }

  IconData get _rewindMark=>_rewindComments.delayed ? AstraIcons.rewindActive : AstraIcons.rewind;
  int _toolEpoch=0;
  void menu(RoomAction action,{bool advanced=false}) async {
    if (!mounted || leaving) return;
    const highlighted={RoomAction.refresh,RoomAction.retry,RoomAction.quality,
        RoomAction.lines,RoomAction.chatSettings};
    if (!highlighted.contains(action)) {
      await _showRoomAction(action,advanced:advanced);
      return;
    }
    final ticket=++_toolEpoch;
    setState(()=>_activeTool=action==RoomAction.retry?RoomAction.refresh:action);
    _rotation?.observe();
    try {
      await _showRoomAction(action,advanced:advanced);
    } finally {
      // A previous sheet can finish dismissing after a new one has opened.
      if (mounted && ticket==_toolEpoch) {
        setState(()=>_activeTool=null);
        _rotation?.observe();
      }
    }
  }

  Future<void> _showRoomAction(RoomAction action,{required bool advanced}) async {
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
        if (widget.s.televisionLayout && seekable && !floating) {
          this._toggleReplayLayout();
          return;
        }
        if (systemFull || floating) {
          widget.s.desktop?.restoreVideo();
          return;
        }
        _setFull(!full);
        return;
      case RoomAction.toggleChat:
        this._switchFlights();
        return;
      case RoomAction.quality:
      case RoomAction.lines:
        await _pickMedia(action==RoomAction.quality);
        return;
      case RoomAction.translate:
        if (widget.s.televisionLayout) {
          await _openTvTranslate();
          return;
        }
        final next = !_tr.preferences.enabled;
        await _tr.setSessionEnabled(next);
        if (mounted) {
          setState(() {});
          notice(
            context,
            next ? "${ClientWords.of(context, '已开启实时翻译')} · ${_translationStatusSummary(context, _tr)}"
                : ClientWords.of(context, '已关闭实时翻译'),
          );
        }
        return;
      case RoomAction.translateMenu:
        if (widget.s.televisionLayout) {
          await _openTvTranslate();
          return;
        }
        await _openControlSheetForRoom();
        return;
      case RoomAction.compose:
        await _composeLocal();
        return;
      case RoomAction.chatSettings:
      case RoomAction.more:
        final local = action == RoomAction.chatSettings;
        if (widget.s.televisionLayout && !advanced) {
          await this._tvTools(danmaku:local);
          return;
        }
        final panelVisit=remoteGeneration;
        bool volumeAvailable()=>mounted && !leaving && !locked && panelVisit==remoteGeneration;
        var panelTab=0;
        var switchingMirror=false;
        final useTabs=local && !widget.s.televisionLayout;
        final body=StatefulBuilder(builder:(ctx,redraw) {
              void update(VoidCallback op) {
                setState(op);
                redraw(() {});
              }

              Widget section(String label)=>Semantics(header:true,child:Padding(
                padding:const EdgeInsets.fromLTRB(12,16,12,6),
                child:Text(label,style:Theme.of(ctx).textTheme.titleSmall?.copyWith(
                    color:Theme.of(ctx).colorScheme.primary))));
              Widget sample({bool compact=false})=>_ChatSample(widget.s,sampleSize:font,sampleSpeed:speed,
                sampleOpacity:_opacity,sampleArea:_area,compact:compact);
              final list=ListView(primary:false,
                key:PageStorageKey<String>('play-options-'+panelTab.toString()),
                shrinkWrap:!useTabs,
                padding:const EdgeInsets.fromLTRB(14,6,14,26),
                children:[
                  if (!useTabs) Text(ClientWords.of(ctx,local?'弹幕设置':'播放设置'),
                    style:Theme.of(ctx).textTheme.titleLarge),
                  if (local) ...[
                    if (!useTabs || panelTab==0) ...[
                    ..._chatControls(ctx,widget.s.library,() {
                      this._syncChatOptions();
                      redraw((){});
                    },inRoom:true),
                    section('字号与画面'),
                    ListTile(title:const AstraText('弹幕区域'),trailing:Text((_area*100).round().toString() + '%')),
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
                          widget.s.library.setPreference(widget.s.televisionLayout?'tvFont':'overlaySize',v),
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
                          widget.s.library.setPreference(widget.s.televisionLayout?'tvSpeed':'overlaySpeed',v),
                    ),
                    SwitchListTile(title:const Text('文字描边'),
                      value:_stroke,onChanged:(v) {
                        update(() => _stroke=v);
                        _applyFlights('enableDanmakuStroke',v);
                      }),
                    ListTile(title:const AstraText('弹幕样式模板'),
                      subtitle:const AstraText('精简、舒适、密集或我的模板'),
                      trailing:const Icon(Icons.chevron_right),
                      onTap:() async {
                        if (!await _chooseLook(ctx,widget.s) || !mounted || !ctx.mounted) return;
                        update(_readLook);
                        _flight.currentState?.configure();
                      }),
                    ],
                    if(!useTabs || panelTab==2) ...[
                    section('列表与位置'),
                    _portraitChatChoice(ctx,widget.s.library,() {
                      if (!mounted || !ctx.mounted) return;
                      update(()=>_stacked=widget.s.library.preference('portraitFullscreenDanmakuLayout')=='stacked');
                    },inRoom:true),
                    ListTile(title:const AstraText('竖屏直播弹幕'),
                      subtitle:const Text('按实际视频方向生效'),
                      trailing:PopupMenuButton<String>(initialValue:_portraitChat,
                        onSelected:(v) {
                          update(() => _portraitChat = v);
                          this._syncVideoText();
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
                    if(!useTabs)
                    ListTile(
                      title: const AstraText('屏蔽管理'),
                      leading: const Icon(Icons.shield_outlined),
                      trailing: const Icon(Icons.chevron_right),
                      subtitle: Text('本场已屏蔽 ' + (conversation.filter?.blocked ?? 0).toString() + ' 条'),
                      onTap:() {
                        Navigator.of(ctx).pop();
                        final panel=_Shield(widget.s,session:conversation,onChange:_refreshMarks);
                        if(widget.s.televisionLayout) {
                          unawaited(_roomSheet<void>(context,panel,width:490,label:'关闭弹幕屏蔽'));
                        } else {
                          Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>panel));
                        }
                      },
                    ),
                    section('礼物与醒目留言'),
                    ..._giftRows(ctx,widget.s.library,() {
                      _readGifts();
                      redraw((){});
                    }),
                    SwitchListTile(title:const AstraText('上舰和开会员进醒目留言'),
                      subtitle:const Text('关闭后移除本场会员卡片，保留其他醒目留言'),
                      value:conversation.includeMembership,onChanged:(value) {
                        update(()=>conversation.setMembership(value));
                      }),
                    SwitchListTile(title:const AstraText('全屏显示醒目留言入口'),value:_quickHighlights,onChanged:(v) {
                      update(() => _quickHighlights = v);
                      widget.s.library.setPreference('showFullscreenSuperChat',v);
                    }),
                    section('交互与样式'),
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
                        _syncRewindChat();
                        if (mounted && !leaving) setState((){});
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
                      ListTile(title:const AstraText('小窗弹幕样式和密度'),
                        trailing:const Icon(Icons.chevron_right),
                        onTap:() async {
                          await _openPipAppearance(ctx,widget.s.library);
                          if (!mounted || !ctx.mounted) return;
                          update(() {});
                          _flight.currentState?.configure();
                        }),
                    section('性能与间距'),
                    _OverlayMetrics(widget.s.library,(key,value) { _applyFlights(key,value); redraw((){}); },key:ValueKey(_lookRevision)),
                    ListTile(leading:const Icon(AstraIcons.refresh),title:const Text('恢复默认外观'),
                      subtitle:const Text('保留屏蔽规则、标记和自定义模板'),onTap:() async {
                        final reset=await _systemChoice(ctx,widget.s.televisionLayout,'恢复弹幕默认外观？',
                          ['取消','恢复默认'],info:'将恢复区域、留白、字号、字重、速度、描边、透明度及自动帧率。');
                        if (!mounted || !ctx.mounted || reset!=1) return;
                        try {
                          final tv=widget.s.televisionLayout;
                          DanmakuLook.capture(widget.s.library,tv:tv).preset('恢复默认',tv:tv).apply(widget.s.library,tv:tv);
                          update(_readLook);
                          _flight.currentState?.configure();
                        } catch (_) { notice(ctx,'恢复失败，请重新打开设置'); }
                      }),
                    section('统计与连接'),
                    for (final entry in const ['本场弹幕统计','醒目留言历史与统计','弹幕连接与重连'].indexed)
                      ListTile(title:AstraText(entry.$2),trailing:const Icon(Icons.chevron_right),onTap:() {
                        Navigator.pop(ctx);
                        unawaited(_insights(entry.$1));
                      }),
                    ],
                  ] else ...[
                    section('播放与画面'),
                    if (_canPick)
                      ListTile(leading:const Icon(AstraIcons.switchRoom),title:const AstraText('切换直播间'),
                        onTap:() { Navigator.pop(ctx); unawaited(_switchPanel()); }),
                    if (!widget.s.televisionLayout)
                      ListTile(leading:const Icon(Icons.analytics_outlined),title:const AstraText('播放信息'),
                          subtitle:const Text('分辨率、编码、丢帧与缓冲'),
                          onTap:() { Navigator.pop(ctx); unawaited(_showMetrics()); }),
                    if (widget.s.televisionLayout && widget.s.library is RoomJournal &&
                        !const {'direct','file'}.contains(room.id.source))
                      ListTile(leading:const Icon(AstraIcons.recent),title:const AstraText('本房间观看日志'),
                        onTap:()=>_tvRoomJournal(ctx,widget.s.library,room))
                    else if (_canReadRoomJournal(widget.s.library,room))
                      ListTile(leading:const Icon(AstraIcons.recent),title:const AstraText('本房间观看日志'),
                        onTap:()=>_roomJournal(ctx,widget.s,room)),
                    ListTile(leading:const Icon(Icons.access_time),title:const AstraText('播放信息显示'),
                      onTap:() async {
                        await _hudOptions(ctx,widget.s);
                        if (mounted) setState((){});
                      }),
                    if (!_onlySound && widget.s.screen!=null && !widget.s.televisionLayout)
                      ListTile(leading:Icon(_roomPicture.choice==RoomAxis.automatic
                          ? AstraIcons.frameScan : AstraIcons.frameScanActive),
                        title:const Text('当前房间画面识别'),subtitle:Text(_roomPicture.choice.title),
                        onTap:() async {
                          await _selectRoomAxis(ctx);
                          if (mounted && ctx.mounted) update((){});
                        }),
                    if (!_onlySound && widget.s.screen!=null)
                      ListTile(leading:Icon(_upright ? AstraIcons.orientationActive : AstraIcons.orientation),
                        title:const Text('画面与方向'),
                        onTap:() async {
                          await _portraitChoices(ctx,widget.s,current:_roomPicture);
                          if(!mounted) return;
                          update((){
                            _chatShare=null;
                            _stacked=widget.s.library.preference('portraitFullscreenDanmakuLayout')=='stacked';
                            _portraitChat=widget.s.library.preference('portraitDanmakuMode') as String? ?? 'followGlobal';
                          });
                          this._syncVideoText();
                          _publishPlayback();
                          if(full) _applyRotation();
                        }),
                    if (!_onlySound && session.active is VideoFrameReader)
                      ListTile(leading:const Icon(AstraIcons.snapshot),title:const AstraText('保存视频帧'),
                        subtitle:const Text('预览原帧或含弹幕画面，均不包含控制栏'),onTap:(){
                          Navigator.pop(ctx);
                          unawaited(_input.frame());
                        }),
                    if (!_onlySound && _input.lens.value.$1>1)
                      ListTile(leading:const Icon(Icons.zoom_out_map),title:const Text('还原视频画面'),
                        onTap:(){Navigator.pop(ctx);_input.resetLens();}),
                    if (room.id.source == 'iptv')
                      ListTile(leading:const Icon(Icons.calendar_month),title:const AstraText('查看节目单'),
                        onTap:() { Navigator.pop(ctx); unawaited(_guideSheet()); }),
                    if (full || widget.s.televisionLayout) ...[
                      ListTile(leading:const Icon(AstraIcons.heart),
                        title:Text(FollowIdentity.followed(widget.s.library,room) ? '取消关注' : '关注'),
                        onTap:() { Navigator.pop(ctx); follow(); }),
                      ListTile(leading:const Icon(AstraIcons.lockActive),title:const Text('锁定画面'),
                        onTap:() { Navigator.pop(ctx); _lockPlayer(); }),
                    ],
                    if (widget.s.alerts!=null && FollowIdentity.followed(widget.s.library,room) && alertEligible(room))
                      _RoomAlertSwitch(widget.s,room,key:ValueKey(room.id)),
                    section('输出与分享'),
                    if (_linkAvailable && !widget.s.televisionLayout)
                    ListTile(
                      key: const ValueKey('room-menu-translate'),
                      leading: const StudioTranslateIcon(
                        StudioTranslateGlyph.translateCaption,
                        size: 20,
                        active: true,
                      ),
                      title: const AstraText('实时字幕与翻译'),
                      subtitle: Text(_translationStatusSummary(context, _tr)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(_openControlSheetForRoom());
                      },
                    ),
                      ListTile(leading:const Icon(AstraIcons.line),title:const AstraText('获取播放直链'),
                        subtitle:const Text('单独选择公开画质和线路'),
                        onTap:(){ Navigator.pop(ctx); unawaited(_playbackLink()); }),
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
                    if (!_onlySound && (widget.s.window.canFloat || widget.dock!=null) && !widget.s.televisionLayout)
                      ListTile(
                        leading: const Icon(AstraIcons.pip),
                        title: const AstraText('画中画'),
                        onTap: session.stage != Stage.playing
                            ? null
                            : () {
                                Navigator.pop(ctx);
                                _float();
                              },
                      ),
                    if (_offerCast) ListTile(
                      leading:Icon(_castMark),
                      title:const AstraText('DLNA 投屏'),
                      onTap:() {
                        Navigator.pop(ctx);
                        unawaited(_cast());
                      },
                    ),
                    if (_canListen)
                      ListTile(leading:Icon(_onlySound ? AstraIcons.videoMode : AstraIcons.listen),
                        title:Text(_onlySound?'恢复视频':'仅音频播放'),
                        onTap:(){Navigator.pop(ctx);menu(RoomAction.audio);}),
                    section('本机工具与计划'),
                    if (!widget.s.televisionLayout)
                      ListTile(leading:const Icon(AstraIcons.send),
                        title:AstraText(_local.enabled?'发送本地弹幕':'本地互动已停用 · 设置'),
                        onTap:(){ Navigator.pop(ctx); menu(RoomAction.compose); }),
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
                    if (RoomQueue.eligible(room) || widget.s.agenda.supports(room))
                      ListTile(leading:const Icon(Icons.event_available_outlined),
                        title:const AstraText('观看计划'),onTap:() {
                          Navigator.pop(ctx);
                          _watchPlans(context,widget.s,room);
                        }),
                    if (_rotation!=null || RoomQueue.eligible(room)) ...[
                      ListTile(leading:const Icon(AstraIcons.switchRoom),
                        title:const AstraText('自动换台与轮播'),
                        subtitle:_advance.page!=null?const AstraText('本页自动换台中'):null,onTap:() {
                          Navigator.pop(ctx);
                          this._switchSettings();
                        }),
                      ListTile(leading:Icon(_rotation == null ? AstraIcons.switchRoom : AstraIcons.switchRoomActive),
                        title:AstraText(_rotation == null ? '开始轮播' : '停止轮播'),
                        subtitle:_rotation?.plan.linked==true?const AstraText('关联房间'):
                            _rotation?.plan.page!=null?const AstraText('本页轮播'):null,onTap:() {
                          Navigator.pop(ctx);
                          this._toggleRotation();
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
                    if (_offerRewind)
                      ListTile(leading:Icon(_rewindMark),title:const AstraText('直播回退'),
                        subtitle:const Text('查看可回退范围或返回直播'),
                        onTap:() { Navigator.pop(ctx); unawaited(_openRewind()); }),
                    if (room.id.source == 'replay')
                      ListTile(leading:const Icon(AstraIcons.quality),title:const AstraText('回放画质'),
                        onTap:() { Navigator.pop(ctx); menu(RoomAction.quality); }),
                    if (_offersParts)
                      ListTile(leading:const Icon(AstraIcons.episodes),title:Text(_clipId==null?'回放分集':'同一直播间的录制'),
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
                        leading:const Icon(AstraIcons.liveEdge),
                        title: const AstraText('返回直播'),
                        onTap: () {
                          Navigator.pop(ctx);
                          toLive();
                        },
                      ),
                    if (!seekable) _RecordAction(widget.s, session, row: true),
                    ListTile(
                      leading: IconButton(
                        tooltip: ClientWords.of(context,muted ? '取消静音' : '静音'),
                        icon: Icon(muted ? AstraIcons.sound : AstraIcons.soundActive),
                        onPressed: () {
                          if(!volumeAvailable()) return;
                          _toggleSilence();
                          redraw((){});
                        },
                      ),
                      title: const AstraText('播放器音量'),
                      trailing: TextButton(
                        onPressed: () async {
                          if(!volumeAvailable()) return;
                          final v = await enterVolume(ctx);
                          if (v == null || !ctx.mounted || !volumeAvailable()) return;
                          update(()=>_changeLevel(v.toDouble()));
                          rememberVolume();
                          await applyVolume();
                        },
                        child: Text(_effectiveLevel.round().toString() + '%'),
                      ),
                    ),
                    Slider(
                      value: _effectiveLevel,
                      max: 100,
                      onChangeEnd: (_) { if(volumeAvailable()) rememberVolume(); },
                      onChanged: (v) {
                        if(!volumeAvailable()) return;
                        update(()=>_changeLevel(v));
                        queueVolume();
                        unawaited(applyVolume());
                      },
                    ),
                    ListTile(
                      leading:const Icon(Icons.equalizer),
                      title:const AstraText('本房间音量增益'),
                      trailing:Text(_decibels(_trim)),
                      onTap:() async {
                        if(!volumeAvailable()) return;
                        await _editTrim();
                        if(ctx.mounted) redraw((){});
                      },
                    ),
                    if (!_onlySound) SwitchListTile(
                      title: const AstraText('水平镜像'),
                      value: mirror,
                      onChanged:switchingMirror?null:(v) async {
                        if (switchingMirror || v==mirror) return;
                        redraw(()=>switchingMirror=true);
                        try {
                          if (v && !await _prepareMirror(ctx)) return;
                          if (!mounted || !ctx.mounted || leaving || ModalRoute.isCurrentOf(ctx)==false) return;
                          widget.s.library.setPreference('mirror',v);
                          update(()=>mirror=v);
                        } catch (_) {
                          if (ctx.mounted) notice(ctx,ClientWords.of(ctx,'操作未完成，请稍后重试'));
                        } finally {
                          if (ctx.mounted) redraw(()=>switchingMirror=false);
                        }
                      },
                    ),
                    if (!_onlySound) _fitControl(ctx,widget.s.library,widget.s.televisionLayout,(next) {
                      if(mounted && ctx.mounted) update(()=>fit=next);
                    }),
                  ],
                ],
              );
              if (!useTabs) return list;
              return Column(children:[
                Padding(padding:const EdgeInsets.only(left:14,right:4),child:Row(children:[
                  Expanded(child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
                    for (final (index,title) in const ['外观','屏蔽管理','更多'].indexed)
                      Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(
                        showCheckmark:false,label:AstraText(title),selected:index==panelTab,
                        onSelected:(_){
                          FocusScope.of(ctx).unfocus();
                          redraw(()=>panelTab=index);
                        })),
                  ]))),
                  IconButton(tooltip:'关闭弹幕设置',onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close)),
                ])),
                const Divider(height:1),
                Expanded(child:IndexedStack(index:panelTab==1?1:0,sizing:StackFit.expand,children:[
                  ExcludeFocus(excluding:panelTab==1,child:TickerMode(enabled:panelTab!=1,
                    child:LayoutBuilder(builder:(_,space) {
                      if (panelTab!=0) return list;
                      if (space.maxHeight<255) {
                        return Column(children:[
                          if (space.maxHeight>=135) SizedBox(
                            height:math.min(80.0,space.maxHeight*.4),child:sample(compact:true)),
                          Expanded(child:list),
                        ]);
                      }
                      return Column(children:[
                        Padding(padding:const EdgeInsets.fromLTRB(14,8,14,0),child:sample()),
                        Expanded(child:list),
                      ]);
                    }))),
                  ExcludeFocus(excluding:panelTab!=1,
                    child:_Shield(widget.s,session:conversation,onChange:_refreshMarks,embedded:true)),
                ])),
              ]);
        });
        if (useTabs) {
          await _roomSheet<void>(context,body,width:510,videoEnd:full?0:_videoBottom(),label:'关闭弹幕设置');
        } else {
          await showModalBottomSheet<void>(context:context,useSafeArea:true,showDragHandle:true,
            builder:(_)=>body);
        }
        if (mounted) _advance.observe(session);
        return;
      default:
        return;
    }
  }

  Widget bar(bool cinema) {
    final (:quality,:line,:ready)=_streamLabels;
    final size = MediaQuery.sizeOf(context);
    final isPortraitPhone = size.width < 600 && size.height >= size.width;
    final portraitFull =
        cinema &&
        !floating &&
        MediaQuery.orientationOf(context) == Orientation.portrait;
    // P2-3: Exclude Douyin vertical form even on portrait tablets.
    final allowCc =
        !isPortraitPhone &&
        !(portraitFull && _upright) &&
        !widget.s.televisionLayout;
    final buttons=LiveControlBar(
      showTranslateButton: allowCc,
      translationActive: _tr.preferences.enabled,
      translationTooltip:
          '${ClientWords.of(context, '字幕翻译')} · ${_translationStatusSummary(context, _tr)}${widget.s.desktop != null ? ' (T)' : ''}',
      pickersEnabled:ready,activeAction:_activeTool,
      onMenuOpen:()=>_hide?.cancel(),onMenuCancel:_armHide,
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
      Row(children:[Expanded(child:buttons),_DesktopFader(this,key:ValueKey((room.id,remoteGeneration)))]));
  }

  Widget video(bool cinema) => Focus(
    focusNode: _cinemaFocus,
    autofocus: true,
    onKeyEvent: _wake,
    onFocusChange:(focused) {
      if (!focused && mounted && !leaving) {
        this._cancelTuning();
        final state=timeline.currentState;
        if (state!=null && state.remoteActive) state.cancel();
      }
    },
    child: MouseRegion(
      onHover:(event) {
        if (event.kind==ui.PointerDeviceKind.mouse) _mouseInput=true;
        _reveal();
      },
      cursor: controls || locked || session.stage!=Stage.playing || _finished
          ? MouseCursor.defer : SystemMouseCursors.none,
      child: Listener(
        onPointerDown:_watchSeekTouches,onPointerUp:_forgetSeekTouch,onPointerCancel:_forgetSeekTouch,
        child:_picture(cinema),
      ),
    ),
  );

  Future<void> _failureDetails(Failure failure) async {
    final title=switch (failure.kind) {
      Problem.offline=>'主播尚未开播',
      Problem.unsupported=>'当前来源或设备不支持这一播放方式',
      Problem.login=>'平台需要有效的登录状态',
      Problem.unavailable=>'当前没有可用的直播源',
      Problem.throttled=>'平台暂时限制了请求频率',
      Problem.transport=>'读取媒体时连接中断',
      Problem.malformed=>'直播源返回的内容格式异常',
      Problem.decoder=>'播放器未能正常输出画面或声音',
      Problem.cancelled=>'播放请求已取消',
    };
    final http=failure.httpStatus;
    final platform=widget.s.catalog.all.where((v)=>v.id==room.id.source).firstOrNull?.title;
    final snapshot=[
      title,
      if (platform!=null) '来源　'+platform,
      '客户端　'+widget.s.operatingSystem,
      '问题类型　'+failure.kind.name,
      if (http!=null && http>=100 && http<=599) 'HTTP　'+http.toString(),
      if (_streamLabels.ready) '当前线路　'+_streamLabels.line,
    ].join('\n');
    _hide?.cancel();
    try {
      final copy=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        scrollable:true,title:const Text('错误详情'),
        content:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
          SelectableText(snapshot),
          const SizedBox(height:12),
          Text('仅复制以上摘要，不含播放地址和账号信息。',style:Theme.of(ctx).textTheme.bodySmall),
        ]),
        actions:[
          TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('关闭')),
          FilledButton.icon(onPressed:()=>Navigator.pop(ctx,true),icon:const Icon(Icons.copy,size:18),
            label:const Text('复制摘要')),
        ]));
      if (copy!=true || !mounted) return;
      await Clipboard.setData(ClipboardData(text:snapshot));
      if (mounted) notice(context,'已复制错误摘要');
    } on PlatformException {
      if (mounted) notice(context,'复制失败，可选中摘要手动复制');
    } finally {
      if (mounted && !leaving) {
        _armHide();
        _advance.observe(session);
      }
    }
  }

  Widget _failurePanel() {
    final problem=session.problem;
    final offline=problem?.kind==Problem.offline;
    final account=problem?.kind==Problem.login && const {
      'soop','bilibili','douyu','huya','twitch','kuaishou','douyin','xiaohongshu','yy',
    }.contains(room.id.source);
    final preview=offline && room.facts?.upcoming==true;
    final when=preview?_previewTime(context,room.facts?.scheduledFor):'';
    final reason=preview
        ?[ClientWords.of(context,'开播预告'),if (when.isNotEmpty) when].join(' · ')
        :ClientWords.of(context,problem?.description??'暂时无法播放');
    final compact=locked || floating;
    return LayoutBuilder(builder:(ctx,box) {
      final inset=controls && !compact && box.maxHeight>=120?48.0:0.0;
      final content=Column(mainAxisSize:MainAxisSize.min,children:[
        if (box.maxHeight-inset>=175)
          Padding(padding:const EdgeInsets.only(bottom:8),child:AstraStateMark(
            offline?AstraIcons.offline:AstraIcons.loadError,size:44,color:Colors.white)),
        Text(reason,style:const TextStyle(color:Colors.white,fontSize:14,height:1.4),
          textAlign:TextAlign.center,maxLines:compact?2:null,overflow:compact?TextOverflow.ellipsis:null),
        if (!compact) Padding(padding:const EdgeInsets.only(top:8),child:Wrap(
          alignment:WrapAlignment.center,spacing:6,runSpacing:4,children:[
            FilledButton.tonalIcon(onPressed:_retry,icon:const Icon(AstraIcons.refresh,size:18),
              label:const AstraText('重试')),
            if (preview) TextButton.icon(
              style:TextButton.styleFrom(foregroundColor:Colors.white),
              onPressed:details,icon:const Icon(Icons.event_note_outlined,size:18),
              label:const AstraText('直播间详情')),
            if ((session.info?.routes.length??0)>1 || (session.info?.lines.length??0)>1)
              TextButton.icon(style:TextButton.styleFrom(foregroundColor:Colors.white),
              onPressed:()=>menu(RoomAction.lines),icon:const Icon(AstraIcons.line,size:18),
              label:const AstraText('换线路')),
            if (account) TextButton(style:TextButton.styleFrom(foregroundColor:Colors.white),
              onPressed:()=>widget.s.manageAccounts(context),child:const Text('账号与登录')),
            if (room.shareId.sharePage!=null) TextButton(style:TextButton.styleFrom(foregroundColor:Colors.white),
              onPressed:_visitRoom,child:const AstraText('在网页打开')),
            if (problem!=null) TextButton(style:TextButton.styleFrom(foregroundColor:Colors.white),
              onPressed:()=>_failureDetails(problem),child:const Text('错误详情')),
          ])),
      ]);
      return Padding(padding:EdgeInsets.only(top:inset),
        child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:540),
          child:SingleChildScrollView(primary:false,padding:EdgeInsets.symmetric(
            horizontal:locked?58:12,vertical:8),child:content))));
    });
  }

  Widget _picture(bool cinema) {
    final player = session.active;
    final connecting =
        session.stage == Stage.resolving || session.stage == Stage.buffering;
    final text = _videoText;
    final original = text!=null && text.hasCaptions && !_onlySound && !connecting && !dragging;
    final editing = _editingCaption && !locked;
    final translate = !floating && (editing || _tr.activeListenable.value);
    final portraitFull = cinema && !floating && MediaQuery.orientationOf(context) == Orientation.portrait;
    final portraitMode = _upright && !floating ? _portraitChat : 'followGlobal';
    final showChat = _overlayRelay==null && chat && session.stage!=Stage.resolving && session.stage!=Stage.failed && portraitMode != 'hidden' && (!floating || widget.s.library.preference('pipChat') != false);
    final stacked = portraitFull && _stacked;
    final running=_videoText!=null ? session.stage==Stage.playing && !_finished :
        session.stage==Stage.playing || (!_pauseFlights && session.stage==Stage.paused);
    final safe=cinema?MediaQuery.paddingOf(context):EdgeInsets.zero;
    final giftBars=floating?EdgeInsets.zero:EdgeInsets.only(
        top:safe.top+56,bottom:safe.bottom+(seekable?88:widget.s.televisionLayout?72:_showRuler?100:56));
    // A short inline picture can fit the transport but no header. Use
    // the same minimum geometry as the header's own layout pass.
    bool fitsHeader(BoxConstraints bounds,[double transport=0]) =>
        bounds.maxHeight-transport>=48 && bounds.maxWidth>=(cinema?96:48);
    final liveButtons=!seekable && !connecting && !widget.s.televisionLayout;
    Widget flights(Rect? transcript) => LayoutBuilder(
      key: ValueKey(room.id),
      builder: (_,bounds) => _FlightCanvas(
        key:_flight,giftClearance:giftBars,transcript:transcript,
        streamer:room.name,showNames:showNames,showGifts:_gifts.fly,
        localWhenPaused:session.stage==Stage.paused,
        family:widget.s.activeFont(true),
        covers:widget.s.covers,
        preferences:widget.s.library,
        running:running,
        floating:floating,
        systemPip:floating && _mobileHost,
        input: input.stream,
        size: portraitMode == 'reduced' ? (font*.85).roundToDouble() : font,
        areaLimit: switch (portraitMode) {
          'upperQuarter' => .25,
          'reduced' => .5,
          _ => 1.0,
        },
        headerClearance: controls && !locked && fitsHeader(bounds,liveButtons?56:0)
            ? giftBars.top : 0,
        captionTop: !floating && _tr.activeListenable.value ? _captionOccupiedRect?.top : null,
        speed: speed,
      ),
    );
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (player case WindowedOutput(standalone:true)) ...[
            if (session.stage==Stage.playing && !_onlySound && !_finished)
              const Center(child:AstraText('画面正在独立 mpv 窗口播放',textAlign:TextAlign.center,
                  style:TextStyle(color:Color(0xffccd6ec),fontSize:16))),
          ] else if (player != null)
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

          if (showChat) Positioned.fill(child:RepaintBoundary(key:_pictureComments,
            child:stacked?_portraitMessages(safe,running,portraitMode)
                :cinema && !floating && _listChat?_compactChat(flights,safe):flights(null))),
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
              if (locked || _input.suppressTap || _handleMessage(_tapFlights)) return;
              if (timeline.currentState?.cancel()==true) { _reveal();return; }
              if (controls) {
                setState(() => controls = false);
              } else {
                _reveal();
              }
            },
            onLongPressStart:locked || (!(_pressFlights && chat) && !_longPick)?null:(_) {
              if(_input.suppressTap || _handleMessage(_pressFlights)) return;
              if(_longPick && _contacts.length==1) unawaited(_switchPanel());
            },
            onDoubleTap: locked ? null : () { if (!_input.suppressTap) _toggleMedia(); },
            onScaleStart:locked || floating?null:_input.start,
            onScaleUpdate:locked || floating?null:_input.change,
            onScaleEnd:locked || floating?null:_input.finish,
          )),
          if (!locked && _onlySound && !connecting && session.stage!=Stage.failed) _listenControls(),
          if (!floating) Positioned.fill(child:IgnorePointer(
            child:_GiftEffects(key:_effects))),
          if (connecting || session.stage==Stage.failed)
            Positioned.fill(child:IgnorePointer(child:ColoredBox(
              color:session.stage==Stage.resolving?Colors.black:
                  session.stage==Stage.failed?Colors.black87:Colors.black38))),
          if (connecting)
            Center(child:SingleChildScrollView(
              padding:const EdgeInsets.symmetric(vertical:12,horizontal:16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AstraActivity(color: Colors.white),
                  if (!floating)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(ClientWords.of(context,session.recovery??
                          (session.stage==Stage.resolving?'正在连接直播源':'正在缓冲')),
                        maxLines:2,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,
                        style:const TextStyle(color:Colors.white,fontSize:13)),
                    ),
                ],
              ),
            )),
          if (session.stage==Stage.paused && !locked && !floating &&
              (session.active==null || widget.s.desktop!=null && !session.pausedByWindow && !_minimized))
            Center(child:FilledButton.tonalIcon(onPressed:_toggleMedia,
              icon:const Icon(AstraIcons.play),label:AstraText(session.active==null?'继续观看':'已暂停 · 继续播放'))),
          if (session.stage == Stage.failed)
            _failurePanel(),
          if (!floating && !locked && player!=null && !connecting && session.stage!=Stage.failed)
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
          if (!floating || original) ClipRect(child:CustomMultiChildLayout(
            delegate:_PlayerBands(),
            children:[
            if (!locked && !floating && !controls && _channelHint!=null && session.stage!=Stage.failed)
              LayoutId(id:_PlayerBand.header,child:_ChannelHint(_channelHint!,widget.s)),
            if (!locked && !floating && controls) LayoutId(id:_PlayerBand.header,
              child: LayoutBuilder(builder:(context,bar) {
                if (!fitsHeader(bar)) return const SizedBox.shrink();
                return DecoratedBox(
                  decoration:const BoxDecoration(gradient:LinearGradient(
                    begin:Alignment.topCenter,end:Alignment.bottomCenter,
                    colors:[Color(0xAA000000),Colors.black54,Colors.transparent],
                    stops:[0,.62,1],
                  )),
                  child:Row(children: [
                  if (cinema)
                    IconButton(
                      color: Colors.white,
                      tooltip: ClientWords.of(context,'返回'),
                      icon: const Icon(Icons.arrow_back),
                      onPressed: back,
                    ),
                  Expanded(
                    child: room.timeshift!=null ? _programmeHeading(room.timeshift!)
                        : cinema && _videoText?.hasCaptions==true
                        ? _PartHeading(session.info?.room??room,_videoText!,tv:widget.s.televisionLayout)
                        : cinema && widget.s.televisionLayout
                        ? Text(room.name.isEmpty ? _roomHeading : room.name,
                            maxLines:1,overflow:TextOverflow.ellipsis,
                            style:TextStyle(fontSize:bar.maxWidth >= 1100 ? 23 : 19,
                              fontWeight:FontWeight.w700,color:Colors.white))
                        : cinema ? Text(
                            _roomHeading,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white),
                          )
                        : const SizedBox.shrink(),
                  ),
                  if (bar.maxWidth>=800 && _offerRewind)
                    IconButton(tooltip:ClientWords.of(context,'直播回退'),color:Colors.white,onPressed:_openRewind,
                        icon:Icon(_rewindMark)),
                  if (_canListen && (bar.maxWidth>=(cinema?780:room.timeshift==null?348:460)))
                    IconButton(tooltip:ClientWords.of(context,_onlySound?'恢复视频':'仅音频播放'),color:Colors.white,
                      onPressed:()=>menu(RoomAction.audio),
                      icon:Icon(_onlySound?AstraIcons.videoMode:AstraIcons.listen)),
                  if (!_onlySound && bar.maxWidth>=720 && session.active is VideoFrameReader)
                    ValueListenableBuilder<bool>(valueListenable:_input.takingFrame,
                      builder:(ctx,busy,_)=>IconButton(
                        tooltip:ClientWords.of(ctx,busy?'正在保存':'保存视频帧'),
                        color:Colors.white,disabledColor:Colors.white70,onPressed:busy?null:_input.frame,
                        icon:Icon(busy?AstraIcons.snapshotActive:AstraIcons.snapshot))),
                  if (_canPick && bar.maxWidth>=(cinema?435:room.timeshift==null?310:380))
                    IconButton(color:Colors.white,tooltip:ClientWords.of(context,'切换直播间'),icon:const Icon(AstraIcons.switchRoom),
                        onPressed:_switchPanel),
                  if (cinema && !seekable && widget.s.televisionLayout && bar.maxWidth >= 510)
                    IconButton(color:Colors.white,tooltip:ClientWords.of(context,'房间列表'),icon:const Icon(AstraIcons.rows),
                      onPressed:_chooseStation),
                  if (cinema && bar.maxWidth >= (room.timeshift==null?310:386))
                    IconButton(
                      color: Colors.white,
                      tooltip: ClientWords.of(context,'关注'),
                      onPressed: follow,
                      icon: Icon(
                        FollowIdentity.followed(widget.s.library,room)
                            ? AstraIcons.heartActive
                            : AstraIcons.heart,
                      ),
                    ),
                  if (cinema && bar.maxWidth >= (room.timeshift==null?240:300))
                    IconButton(
                      color: Colors.white,
                      tooltip: ClientWords.of(context,'锁定'),
                      onPressed: _lockPlayer,
                      icon: const Icon(AstraIcons.lock),
                    ),
                  if ((widget.s.window.canFloat || widget.dock!=null) &&
                      !widget.s.television &&
                      bar.maxWidth >= (cinema ? 440 : room.timeshift==null ? 230 : 270))
                    IconButton(
                      tooltip: ClientWords.of(context,'画中画'),
                      icon: Icon(
                        _openingPicture?AstraIcons.pipActive:AstraIcons.pip,
                        color: Colors.white,
                      ),
                      onPressed: session.stage == Stage.playing ? _float : null,
                    ),
                  if (cinema && !room.roomRecording && _quickHighlights && bar.maxWidth >= 600 && widget.s.chat.containsKey(room.id.source))
                    ValueListenableBuilder(
                      valueListenable: revision,
                      builder: (context, _, child) {
                        final earlier = conversation.hasEarlierCards;
                        return IconButton(
                          tooltip: earlier ? '醒目留言 · 本次观看历史' : '醒目留言',
                          onPressed: () => _insights(1, earlier),
                          color: Colors.white,
                          icon: Icon(earlier ? AstraIcons.recent : Icons.chat_bubble_outline),
                        );
                      },
                    ),
                  if (_offerCast && bar.maxWidth >= (cinema ? 500 : 280))
                    IconButton(tooltip:ClientWords.of(context,'DLNA 投屏'),onPressed:_cast,color:Colors.white,
                      icon:Icon(_castMark)),
                  if (room.timeshift != null)
                    IconButton(tooltip:ClientWords.of(context,'返回直播'),onPressed:() => _selectShow(null),
                      icon:const Icon(AstraIcons.liveEdge,color:Colors.white))
                  else if (liveParent != null && bar.maxWidth < 400)
                    IconButton(tooltip:ClientWords.of(context,'返回直播'),onPressed:toLive,icon:const Icon(AstraIcons.liveEdge,color:Colors.white))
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
                  if (room.id.source == 'iptv' && room.timeshift==null && bar.maxWidth >= (cinema ? 360 : 280))
                    IconButton(color:Colors.white,tooltip:ClientWords.of(context,'查看节目单'),
                      onPressed:_guideSheet,icon:const Icon(Icons.calendar_month)),
                  IconButton(color:Colors.white,tooltip:ClientWords.of(context,'播放设置'),
                    onPressed:() => menu(RoomAction.more),
                    icon:Icon(_activeTool==RoomAction.more?AstraIcons.roomMenuActive:AstraIcons.roomMenu)),
                ]));
              }),
            ),
            if (!locked && !floating && controls && !seekable && !connecting && session.stage != Stage.failed)
              LayoutId(id:_PlayerBand.transport,
                child:_liveTransport(cinema),
              ),
            if (!locked && !floating && seekable && player is Timeline && session.replay!=null &&
                !connecting && session.stage != Stage.failed)
              LayoutId(id:_PlayerBand.transport,
              child: Focus(focusNode:_replayFocus,canRequestFocus:false,skipTraversal:true,
                descendantsAreFocusable:controls,
                child:Offstage(
                offstage: !controls,
                child: _TimelineControls(
                  key: timeline,
                  progress:session.replay!,visible:controls,
                  annotations:_videoText,textOptions:this._videoOptions,
                  toggleComments:this._setVideoComments,
                  showPickers:(cinema || _pickInVideo) && _timelineChoices,splitPickers:_splitPickers,
                  paused: _finished || session.stage == Stage.paused,
                  episodes:_offersParts ? _selectEpisode : null,
                  loadingEpisodes:_episodeLoading,
                  comments:widget.s.televisionLayout && !TrackId.music(room) &&
                      (TrackId.parse(room)!=null || session.info?.annotations?.discussionId.isNotEmpty==true)
                      ?this._filmComments:null,
                  adjacent:_clipId!=null?(step)=>unawaited(_recordNavigation(step)):
                      widget.s.televisionLayout && _loadedParts.length>1?(step)=>unawaited(_stepEpisode(step)):null,
                  recording:_clipId!=null,clipPosition:_clipPosition,
                  frames:session.info?.previewFrames,
                  pictureFocus:_cinemaFocus,television:widget.s.televisionLayout,
                  full: cinema && !this._showReplayShelf,
                  onDrag:(owner,held){
                    if (!mounted || leaving || !held && !identical(owner,_dragOwner)) return;
                    if (held) _episodeIntent++;
                    setState(()=>_dragOwner=held?owner:null);
                    _armHide();
                  },
                  onAction: menu,activeAction:_activeTool,
                ),
              )),
            ),
            if (original || translate)
              LayoutId(id:_PlayerBand.captions,child:LayoutBuilder(builder:(context,constraints) {
                final bounds=constraints as _CaptionBounds;
                return Stack(fit:StackFit.expand,children:[
                  if (original) _TimedSubtitles(text,key:ObjectKey(text),
                    translation:translate?_tr:null,bounds:bounds,small:floating),
                  if (translate) _buildCaptionOverlayLayer(bounds,cinema:cinema,
                    portraitFull:portraitFull,editing:editing),
                ]);
              })),
          ])),
          if (_showEntry && _mayRestoreChat && !connecting && session.stage!=Stage.failed)
            Positioned(left:12,right:12,bottom:controls?(_showRuler?114:70):20,child:IgnorePointer(
              child:Center(child:Semantics(liveRegion:true,child:DecoratedBox(
                decoration:BoxDecoration(color:Colors.black87,borderRadius:BorderRadius.circular(16)),
                child:const Padding(padding:EdgeInsets.symmetric(horizontal:14,vertical:7),
                  child:Text('已进入竖屏全屏 · 从中间上滑恢复弹幕栏',
                    style:TextStyle(color:Colors.white,fontSize:13),maxLines:2,
                    overflow:TextOverflow.ellipsis,textAlign:TextAlign.center))))))),
          if (locked && !floating)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(padding:const EdgeInsets.only(right:10),child:Material(
                color:Colors.black54,shape:const CircleBorder(),
                child:IconButton(
                  autofocus:true,color:Colors.white,
                  tooltip:ClientWords.of(context,'解锁'),
                  icon:const Icon(AstraIcons.lockActive),
                  onPressed:_unlockPlayer,
                ),
              )),
            ),
          if (!floating && _transcriptPane && !locked && (cinema || room.id.source=='iptv'))
            Positioned.fill(child:Stack(children:[
              ModalBarrier(color:Colors.black45,dismissible:true,onDismiss:()=>setState(()=>_transcriptPane=false)),
              Align(alignment:Alignment.centerRight,child:ConstrainedBox(
                constraints:const BoxConstraints(maxWidth:440),child:Material(
                  child:SafeArea(child:_transcriptView())))),
            ])),
        ],
      ),
    );
  }

  Timer? _entryTimer;
  bool _showEntry=false;
  void _portraitHint(bool next) {
    _entryTimer?.cancel();
    _showEntry=next;
    if (!next) return;
    _entryTimer=Timer(const Duration(milliseconds:2500),() {
      if (mounted && _showEntry) setState(()=>_showEntry=false);
    });
  }

  late final _rewindComments=RewindComments(
    onCursor:(source,position,live,jump) {
      if (!mounted || leaving || !_trAttached || _trReplay != null ||
          !identical(_trDecoder, source) || !identical(session.active, source)) return;
      final host = _tr;
      if (host is LiveTranslationCursor && _tr.activeListenable.value) {
        (host as LiveTranslationCursor).notifyLiveCursor(source,position,live:live,jump:jump);
      }
    },
    onChanged:() { if (mounted && !leaving) setState(() {}); },
    clearScreen:() {
      if (!mounted || leaving) return;
      _dropPress();
      _overlayRelay?.clear();
      _flight.currentState?._resetFlights();
      _portraits.currentState?.clear();
    },
    present:(event,{required bool replay})=>_presentComment(event,replay:replay),
  );
  void _presentComment(ChatEvent event,{bool replay=false,Duration queuedFor=Duration.zero}) {
    if (!chat || !mounted || leaving || input.isClosed) return;
    if (replay && (conversation.filter?.existing(event)==false ||
        event.kind==ChatKind.gift && !_gifts.fly)) return;
    final mark=_mark(event);
    final color=mark==null?null:_markColor(mark.style,Theme.of(context).colorScheme);
    input.add(_ChatPaint(event,color,queuedFor:queuedFor));
  }
  late ChatSession conversation = _newConversation();
  ChatSession _newConversation() => ChatSession(
    () {
      if (mounted) revision.value++;
    },
    (value) {
      if (chat) input.add(_ChatPaint(ChatEvent(ChatKind.local,value),null));
    },
    retract:(removal) {
      _rewindComments.removeWhere(removal.withdraws);
      _invalidateActions(removal.withdraws);
      if (!input.isClosed) input.add(_ChatPaint(removal,null));
    },
    onHighlight: (event, card) {
      if (!mounted || leaving) return;
      if (event.id.isEmpty && !identical(event, card)) {
        _anonymousChatIds[card] = _stableChatMsgId(event);
      }
      if (_visibleMessage(event)) _dispatchChatEventIfEligible(event, isSuperChat: true);
    },
    showQueued:(event,age) {
      if (!chat || !mounted || leaving) return;
      _rewindComments.add(event,onLive:()=>_presentComment(event,queuedFor:age));
    },
    discardHistory:() {
      _inspection?.invalidate();
      _rewindComments.clearHistory();
    },
    refilterHistory:(remove) {
      _invalidateActions(remove);
      _rewindComments.removeWhere(remove);
      _portraits.currentState?.removeWhere(remove);
      _overlayRelay?.removeWhere(remove);
      _flight.currentState?.refilter(remove);
      _videoTranscript.removeWhere(remove);
      _videoRows.removeWhere((row)=>remove(row.$2));
    },
    preferences:widget.s.library,
    profileChanges:widget.s.catalog.profileChanges,
    listGift:(event)=>mounted && _gifts.visible(event),
    flyGifts: () => mounted && chat && _gifts.fly,
    filter: ChatFilter(widget.s.library),
  );
  final revision = ValueNotifier(0);
  bool special = false;
  Covers? get _questionCovers=>const {'kilakila','douyu'}.contains(room.id.source) && showNames && !_plainChat
      ?widget.s.covers:null;
  WidgetSpan? _questionSpan(ChatEvent event,double size) {
    final picture=_questionPortrait(_questionCovers,event,size.clamp(12.0,24.0).toDouble());
    return picture==null?null:WidgetSpan(alignment:ui.PlaceholderAlignment.middle,
        child:Padding(padding:const EdgeInsets.only(right:5),child:picture));
  }
  bool _guestHintDismissed=false;
  static final _maskedNickname=RegExp(r'[*＊•]{2,}');
  bool _missingChatName(ChatEvent event)=>event.kind==ChatKind.text && !event.automated &&
      (event.author.trim().isEmpty || _maskedNickname.hasMatch(event.author));
  Decoder? _appliedSound;
  ChatSession? _bufferingChat;

  void _attachLiveChat(Room current,LiveChat source) {
    conversation.attach(current.chatRoom,source,started:current.started,occurrence:current.streamOccurrence,
        carousel:current.listingNotice==ListingNotice.carousel,target:source.addressFor(current));
  }

  void _prepareGuestChat() {
    final media=session.info;
    final confirmed=media?.room;
    if (!_front || _outside || _minimized || _quietChat || _needsSilence ||
        !_masterChat || session.systemPausing || media==null || confirmed==null ||
        confirmed.id.source!='xiaohongshu' || confirmed.status!=Broadcast.live ||
        confirmed.lookupHint || confirmed.listingNotice!=null || confirmed.finitePlayback ||
        !identical(confirmed,session.room) || !RedLiveLink.valid(confirmed.chatRoom.value) ||
        media.lines.isEmpty) return;
    final source=widget.s.chat[confirmed.id.source];
    if (source==null) return;
    // The visitor page can begin loading alongside the decoder. Reuse
    // ChatSession's programme binding when the first video frame arrives.
    if (conversation.state==ChatStatus.idle) _bufferingChat=conversation;
    _attachLiveChat(confirmed,source);
  }

  // A manual episode or quality change can open the replacement decoder
  // paused. Its geometry and episode controls must follow that decoder
  // immediately, without starting the chat or waiting for a Play command.
  void _bindPlayer() {
    if (!mounted || leaving) return;
    final ready=session.stage==Stage.playing || session.stage==Stage.paused;
    _watchGeometry(ready?session.active:null);
    if (ready) _attachEpisodes();
    bindChat();
  }

  void bindChat() {
    if (!mounted || leaving) return;
    if (session.stage==Stage.buffering) {
      _prepareGuestChat();
      return;
    }
    if (session.stage!=Stage.playing) {
      if (session.stage==Stage.failed || session.stage==Stage.idle || session.stage==Stage.closing) {
        if (identical(_bufferingChat,conversation)) conversation.suspend();
        _bufferingChat=null;
      }
      return;
    }
    _bufferingChat=null;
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
    if (_appliedSound!=session.active) {
      _appliedSound=session.active;
      if (_trim!=0) unawaited(applyVolume());
    }
    final source = widget.s.chat[room.id.source];
    if (room.roomRecording) {
      if (conversation.state!=ChatStatus.idle) conversation.suspend();
    } else if (source!=null && _masterChat && !_quietChat) {
      _attachLiveChat(room,source);
    }
    if (_restored != room.id) {
      _restored = room.id;
      for (final entry in _local.restore(room)) {
        if (conversation.messages.any((v) => v.kind == ChatKind.local && v.id == entry.id)) continue;
        if (_videoTranscript.isNotEmpty) this._addTranscriptRow(entry);
        conversation.addPrivate(entry,overlay:false);
      }
    }
  }

  Widget _programmeHeading(Programme show) {
    final start=show.start.toLocal(), end=show.end.toLocal();
    final time=_clockText(start.hour*60+start.minute);
    final range=time+' – '+_clockText(end.hour*60+end.minute);
    final title=range+' · '+show.name;
    return LayoutBuilder(builder:(context,box) {
      final scale=MediaQuery.textScalerOf(context).scale(14)/14;
      final w=box.maxWidth/scale;
      final text=w<90?time:w<163?'回看 '+time:w<264?range:title;
      // Keep the header and its subtitle exclusion area at the button height.
      return Align(heightFactor:1,alignment:AlignmentDirectional.centerStart,child:Tooltip(
        message:ClientWords.of(context,'查看节目单')+' · '+title,child:TextButton(
          style:TextButton.styleFrom(foregroundColor:Colors.white,
            minimumSize:const Size(44,44),padding:const EdgeInsets.symmetric(horizontal:6)),
          onPressed:_guideSheet,
          child:Text(text,maxLines:1,overflow:TextOverflow.ellipsis,
            style:const TextStyle(fontWeight:FontWeight.w600,shadows:[Shadow(blurRadius:4)])))));
    });
  }

  void _selectShow(Programme? selection) {
    if (!mounted || room.id.source != 'iptv') return;
    unawaited(switchTo(room.atProgramme(selection)));
  }

  Future<void> _guideSheet() async {
    if (leaving || !mounted || room.id.source!='iptv' || floating || locked ||
        ModalRoute.of(context)?.isCurrent!=true) return;
    final original=room,visit=remoteGeneration;
    final tv=widget.s.televisionLayout;
    // A null route result means dismissal. A live channel is an explicit
    // selection, even when the guide was opened from a past programme.
    final selected=await _roomSheet<Room>(context,Builder(builder:(ctx)=>
        _ProgrammeList(widget.s.guide,original,(value)=>Navigator.pop(ctx,original.atProgramme(value)),
          directFocus:tv)),width:tv?530:440,label:ClientWords.of(context,'关闭'));
    if (!mounted || leaving || selected==null || remoteGeneration!=visit ||
        !room.sameChannelSelection(original) || floating || locked) return;
    _selectShow(selected.timeshift);
  }

  Widget panel() => room.id.source == 'iptv'
      ? _ProgrammeList(widget.s.guide,room,_selectShow,key:ValueKey(room.id))
      : Stack(
          fit: StackFit.expand,
          children: [
            Visibility(
              visible: !_transcriptPane,
              maintainState: true,
              child: _chatPanel(),
            ),
            if (_transcriptPane) _transcriptView(),
          ],
        );

  _MessageInspection? _inspection;
  void _invalidateActions(bool Function(ChatEvent) remove) {
    final pressed=_pressedEvent;
    if (pressed!=null && remove(pressed)) _dropPress();
    final active=_inspection;
    if (active!=null && remove(active.event)) active.invalidate();
  }

  Future<void> _moderate(ChatEvent event) async {
    if (!mounted || leaving || _inspection!=null) return;
    final menu=_inspection=_MessageInspection(event,_portraits);
    _portraits.currentState?.sheet(true);
    try {
      await _messageAction(menu);
    } finally {
      if (identical(menu,_inspection)) {
        _inspection=null;
        if (mounted && identical(menu.portraitSession,_portraits)) {
          _portraits.currentState?.sheet(false);
        }
      }
    }
  }

  Future<void> _messageAction(_MessageInspection menu) async {
    final original=room.id;
    final event=menu.event;
    bool current()=>mounted && !leaving && original==room.id && menu.valid &&
        identical(menu,_inspection);
    final localText=_local.enabled && event.kind==ChatKind.text &&
        event.text.trim().isNotEmpty && event.text.characters.length<=120;
    final author = event.author.trim();
    final validName = author.isNotEmpty && !ChatFilter.masked(author) && author != '快手用户';
    final mark = SenderMark(room.id.source,event.senderId,name:validName ? author : '');
    final action = await showModalBottomSheet<String>(context:context,useSafeArea:true,showDragHandle:true,
      builder:(ctx) {
        menu.route=ModalRoute.of(ctx);
        if (!current()) {
          menu.invalidate();
          return const SizedBox.shrink();
        }
        void choose(String action) {
          if (current() && menu.route?.isCurrent==true) Navigator.pop(ctx,action);
        }
        return ListView(shrinkWrap:true,children:[
        ListTile(title:Text(event.text,maxLines:3,overflow:TextOverflow.ellipsis),
          subtitle:showNames && validName ? Text(author) : null),
        if (localText)
          ListTile(leading:const Icon(AstraIcons.send),title:const Text('跟发到本机'),
            subtitle:const Text('仅自己可见，不会发送给主播或其他观众'),
            onTap:()=>choose('local')),
        if (localText)
          ListTile(leading:const Icon(Icons.bookmark_add_outlined),title:const AstraText('保存为常用语'),
            onTap:()=>choose('phrase')),
        if (mark.valid)
          ListTile(leading:const Icon(Icons.star_outline),title:Text(_mark(event) == null ? '标记用户' : '管理标记'),
            onTap:() => choose('mark')),
        ListTile(leading:const Icon(Icons.copy),title:const AstraText('复制内容'),
          onTap:() => choose('copy')),
        ListTile(leading:const Icon(Icons.filter_alt_outlined),title:const AstraText('屏蔽关键词'),
          onTap:() => choose('shieldList')),
        if (validName)
          ListTile(leading:const Icon(Icons.person_off_outlined),title:const Text('屏蔽这个昵称'),
            subtitle:const Text('所有平台中相同昵称的消息都会被过滤'),
            onTap:() => choose('blockedDanmakuUsers')),
        ]);
      });
    menu.route=null;
    if (action==null || !current()) return;
    if (action=='local' || action=='phrase') {
      if (!localText || !_local.enabled) return;
      if (action=='local') {send(event.text);return;}
      final result=_rememberLocalPhrase(_local,event.text);
      if (mounted) notice(context,ClientWords.of(context,result??'已保存'));
      return;
    }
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
        ? await _TvEditor.of(widget.s).askFor(context,widget.s,'屏蔽关键词','输入需要屏蔽的片段',
            initial:event.text,limit:math.max(500,event.text.length)) : author;
    if (value==null || value.isEmpty || !current()) return;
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

  // Keep the active IME connection when the adaptive panel moves below
  // the picture or into a side pane while its editable is focused.
  final _discussionKey=GlobalKey(debugLabel:'Room discussion');
  final _readingPosition=_ChatReadingPosition();
  Widget _withTranslation(ChatEvent e,bool feature,Widget original) {
    final host = _tr;
    if (!host.activeListenable.value || e.interfaceNotice || e.replayed ||
        (e.kind != ChatKind.text && e.kind != ChatKind.highlight)) return original;
    final sc = e.kind == ChatKind.highlight;
    final prefs = host.preferences;
    if (sc ? !prefs.translateSuperChat
        : (widget.s.televisionLayout || !prefs.translateVisibleChat)) return original;
    final roomKey = room.id.key;
    final id = _stableChatMsgId(e);

    Widget annotated() {
      final note = host.messageTranslation(roomKey, id);
      if (note == null || note.targetLanguage != prefs.targetLanguage ||
          note.isSuperChat != sc) return original;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          original,
          ChatTranslationNote(translatedText: note.translatedText, isSuperChat: feature),
        ],
      );
    }

    if (host case ChatTranslationViewport viewport) {
      final binding = viewport.chatBindingFor(roomKey);
      if (binding == null) return original;
      return StreamBuilder<void>(
        stream: binding.store.watchRow(roomKey, id),
        builder: (_, _) => annotated(),
      );
    }
    return ValueListenableBuilder<int>(
      valueListenable: host.chatTranslationRevision,
      builder: (_, _, _) => annotated(),
    );
  }

  Widget _transcriptView() => _RoomTranscriptPane(
    services: widget.s,
    roomKey: room.id.key,
    returnHint: ClientWords.of(context, '返回恢复：{tab}', args: {
      'tab': ClientWords.of(context, special ? '醒目留言' : '弹幕列表'),
    }),
    onBack: () => setState(() => _transcriptPane = false),
  );

  Widget _chatPanel() => _ChatSurface(
    key:_discussionKey,revision:revision,
    builder: (context) {
      final status = conversation.state;
      final online = !room.roomRecording && widget.s.chat.containsKey(room.id.source);
      final timed = _videoText!=null;
      final now = DateTime.now();
      final highlights = conversation.highlights.values
          .where((event) => conversation.isCurrentCard(event, now)).toList();
      final earlier = conversation.highlights.length - highlights.length;
      final reading=special || timed?null:_readingPosition;
      final held=reading?.forSession(conversation);
      final entries = special
          ? highlights
          : held!=null ? const <ChatEvent>[] :
              (timed && _videoTranscript.isNotEmpty?_videoTranscript:conversation.messages)
                  .where(_visibleMessage).toList();
      final c = Theme.of(context).colorScheme;
      final guestHint=room.id.source=='bilibili' && !special && showNames && _masterChat &&
          !_guestHintDismissed && status==ChatStatus.active &&
          (held?.remaining??entries).any(_missingChatName);
      final connectionReason=conversation.reason==null?null:ClientWords.of(context,conversation.reason!);
      final reconnect=online && _masterChat && !_quietChat &&
          (status==ChatStatus.reconnecting || status==ChatStatus.unavailable);
      final hint = switch (status) {
        ChatStatus.starting => '正在连接',
        ChatStatus.reconnecting => '重连中',
        ChatStatus.unavailable => '重新连接',
        ChatStatus.active => '已连接',
        _ => '本地',
      };
      return CustomMultiChildLayout(delegate:_DiscussionBands(),children:[
        LayoutId(id:_DiscussionBand.heading,child:SingleChildScrollView(primary:false,
          child:Column(mainAxisSize:MainAxisSize.min,children:[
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
                            ClientWords.of(context,online || timed?'弹幕列表':'本地弹幕'),
                            style: TextStyle(
                              color: special ? c.onSurfaceVariant : c.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (conversation.hasBulletin(room.chatRoom) || room.facts?.hasText==true)
                          TextButton.icon(onPressed:details,
                            icon:const Icon(Icons.event_note_outlined,size:17),
                            label:Text(ClientWords.of(context,
                                conversation.bulletin(room.chatRoom,BulletinField.schedule).isNotEmpty ||
                                room.facts?.scheduledFor!=null ? '开播预告' : '主播动态'))),
                        // The first count may arrive well after the last
                        // message. Keep its own zero-width observer mounted.
                        if (MediaQuery.sizeOf(context).width<780 && _pickInVideo)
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
                        if (online && special && earlier > 0 && highlights.isNotEmpty)
                          IconButton(
                            tooltip: '本次观看历史 · $earlier 条',
                            onPressed: () => _insights(1, true),
                            icon: const Icon(AstraIcons.recent, size: 21),
                          ),
                      ],
                    ),
                  ),
                ),
                if (_tr.activeListenable.value || _tr.transcriptFor(room.id.key).isNotEmpty)
                  IconButton(tooltip:ClientWords.of(context,'字幕记录'),onPressed:()=>setState(()=>_transcriptPane=true),
                    icon:const StudioTranslateIcon(StudioTranslateGlyph.transcriptHistory,size:19,active:true)),
                if (online && _masterChat) IconButton(
                  tooltip:ClientWords.of(context,hint)+' · '+ClientWords.of(context,'弹幕连接与重连'),onPressed:() => _insights(2),
                  icon:Icon(status == ChatStatus.active ? Icons.cloud_done_outlined : Icons.cloud_sync_outlined,size:19)),
                if (timed) IconButton(tooltip:ClientWords.of(context,'视频弹幕'),
                  onPressed:this._videoOptions,icon:Icon(_videoText?.commentsEnabled==true?
                      AstraIcons.danActive:AstraIcons.dan))
                else IconButton(tooltip:ClientWords.of(context,special ? '醒目留言统计' : '本场弹幕统计'),
                  onPressed:() => _insights(special ? 1 : 0),icon:const Icon(Icons.bar_chart,size:21)),
                IconButton(
                  onPressed: () => menu(RoomAction.chatSettings),
                  tooltip: ClientWords.of(context,'弹幕设置'),
                  icon: Icon(_activeTool==RoomAction.chatSettings?AstraIcons.tuneActive:AstraIcons.tune),
                ),
              ],
            ),
          ),
          if (!_masterChat && online)
            Material(color:c.surfaceContainerHighest,child:ListTile(
              dense:true,title:const AstraText('弹幕连接已关闭'),
              subtitle:const AstraText('已保留本场历史'),
              trailing:TextButton(onPressed:()=>_writeChat(context,widget.s.library,
                  {'localOverlay':true},this._syncChatOptions),child:const AstraText('启用'))))
          else if (guestHint)
            _MissingNameHint(key:ValueKey(conversation),
              hide:(){ if(mounted) setState(()=>_guestHintDismissed=true); })
          else if (!reconnect && connectionReason!=null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Tooltip(
                message:connectionReason,
                excludeFromSemantics:true,
                child:Text(
                  connectionReason,
                  maxLines:1,overflow:TextOverflow.ellipsis,
                ),
              ),
            ),
        ]))),
        LayoutId(id:_DiscussionBand.messages,child:ClipRect(
            child: entries.isEmpty && held==null
                ? Center(
                    child: special && earlier > 0
                        ? TextButton.icon(
                            icon: const Icon(AstraIcons.recent),
                            onPressed: () => _insights(1, true),
                            label: Text('查看本次观看历史 · $earlier 条'),
                          )
                        : !special && timed
                        ? _ReplayDiscussionHint(_videoText!,local:_local.enabled)
                        : _DiscussionHint(
                            special
                                ? '暂无醒目留言'
                                : online
                                ? (_masterChat?'等待新弹幕':'当前时段没有弹幕')
                                : _local.enabled?'本地弹幕，仅自己可见':'当前时段没有弹幕',
                          ),
                  )
                : _ChatLines(
                    key:ValueKey((conversation,conversation.listEpoch,special,timed)),
                    position:reading,session:conversation,lines:entries,
                    visible:_visibleMessage,
                    onViewport: !special && !_transcriptPane && !widget.s.televisionLayout &&
                        _tr.activeListenable.value && _tr.preferences.translateVisibleChat
                        ? _onChatViewport : null,
                    refresh:(){ if (mounted) revision.value++; },
                    row:(e) {
                      final feature = e.kind == ChatKind.highlight || (special && e.membership);
                      final image = e.gift?.icon;
                      final mark = _mark(e);
                      final highlight = mark == null ? null : _markColor(mark.style,c);
                      final price = e.gift?.displayValue(asYuan:!feature && _gifts.yuan) ?? '';
                      final author=showNames?_chatAuthor(context,e):'';
                      final named=author.isNotEmpty;
                      final hasBadge=showNames && (e.badge.isNotEmpty || (e.userLevel??0)>0);
                      final split=named && (hasBadge || author.characters.length>12 || feature ||
                          MediaQuery.textScalerOf(context).scale(14)>18);
                      return InkWell(
                        onTap:widget.s.desktop!=null && (e.kind==ChatKind.text || e.kind==ChatKind.gift)?
                            ()=>_moderate(e):null,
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
                          child: _withTranslation(e,feature,Text.rich(
                          TextSpan(
                            children: [
                              ?_questionSpan(e,20),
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
                              if (mark != null) ...[
                                _senderStar(context,16,highlight!),
                                if (mark.note.isNotEmpty)
                                  TextSpan(text:mark.note+'  ',style:TextStyle(color:highlight,fontWeight:FontWeight.w700)),
                              ],
                              if (e.kind == ChatKind.local && !named)
                                TextSpan(text:ClientWords.of(context,'本地')+'  ',style:TextStyle(color:c.primary,fontWeight:FontWeight.w600)),
                              if (showNames && (e.userLevel ?? 0) > 0)
                                TextSpan(text:'Lv.' + e.userLevel.toString() + ' ',
                                    style:TextStyle(color:c.primary,fontWeight:FontWeight.w600,fontSize:12)),
                              if (showNames && e.badge.isNotEmpty)
                                _chatMedalSpan(room.id.source,e),
                              if (named)
                                WidgetSpan(alignment:ui.PlaceholderAlignment.middle,child:ConstrainedBox(
                                  constraints:BoxConstraints(maxWidth:math.min(260.0,MediaQuery.sizeOf(context).width*.52)),
                                  child:Padding(padding:const EdgeInsets.only(right:6),child:Text(author,
                                    // WidgetSpan already scales its entire child with the paragraph.
                                    textScaler:TextScaler.noScaling,
                                    maxLines:1,softWrap:false,overflow:TextOverflow.ellipsis,
                                    style:TextStyle(fontWeight:FontWeight.w600,
                                      color:feature?c.onTertiaryContainer:c.primary))))),
                              if (feature && e.cents > 0)
                                TextSpan(
                                  text: _paidLabel(e.cents) + '  ',
                                  style: TextStyle(
                                    color: c.onTertiaryContainer,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              if (split) const TextSpan(text:'\n'),
                              _chatContent(e,widget.s.covers,textOnly:_plainChat,
                                giftText:_chatPresentationText(context,e,room,showNames),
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
                        )                        ),
                      ));
                    },
                  ),
        )),
        if (reconnect) LayoutId(id:_DiscussionBand.retry,
          child:SingleChildScrollView(primary:false,
            child:_ChatReconnectLine(conversation,key:ValueKey(conversation.retryAt)))),
        LayoutId(id:_DiscussionBand.input,child:SingleChildScrollView(primary:false,reverse:true,
          child:_local.enabled ? _localField() :
              TextButton(onPressed:_interact,child:const AstraText('本地互动已停用 · 设置')))),
      ]);
    },
  );
  @override
  Widget build(BuildContext context) {
    if(const {'macos','ios'}.contains(widget.s.operatingSystem)) {
      final state=(_inApp,locked,floating,seekable,room.id);
      if(state!=_appleState) {
        _appleState=state;
        _AppleKeysState.refresh(widget.s);
      }
    }
    if (_inApp) return _dockedPlayer();
    final size = MediaQuery.sizeOf(context);
    final cinema =
        locked ||
        floating ||
        systemFull ||
        full ||
        size.height < 440 ||
        widget.s.televisionLayout;
    final hinge=cinema?null:this._playerHinge(context);
    final wide = size.width >= 780 || hinge!=null;
    final followed = FollowIdentity.followed(widget.s.library,room);
    return PopScope(
      // On TV the focused layer can change before another frame builds.
      // Let back() inspect it at dispatch, just as Escape and remote Back do.
      canPop: !widget.s.televisionLayout && !_transcriptPane && !_editingCaption && !_episodeLoading && !dragging && !_dockOnBack &&
          !locked && !full && !systemFull && !(floating && widget.s.desktop!=null) && _interruptedFrom == null && room.timeshift == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && ModalRoute.isCurrentOf(context)==true) back();
      },
      child: Focus(
        canRequestFocus:false,skipTraversal:true,
        onKeyEvent:(_,event) {
          const escape=SingleActivator(LogicalKeyboardKey.escape,includeRepeats:false);
          if (!escape.accepts(event,HardwareKeyboard.instance)) return KeyEventResult.ignored;
          // Focus restoration can synthesize a Down for an already held
          // Escape. It must never close the player behind a dismissed sheet.
          if (event.synthesized) return KeyEventResult.handled;
          if (ModalRoute.isCurrentOf(context)!=true) return KeyEventResult.ignored;
          back();
          return KeyEventResult.handled;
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
                        _roomHeading,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (_videoText case final text? when text.hasCaptions)
                        _PartHeading(session.info?.room??room,text,byline:true)
                      else
                        Text(
                          room.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                  actions: [
                    if (widget.s.desktop case final desktop?)
                      IconButton(tooltip:desktop.pinned?'取消窗口置顶':'窗口置顶',
                        icon:Icon(desktop.pinned?Icons.push_pin:Icons.push_pin_outlined),
                        onPressed:() {
                          if (desktop.setPinned(!desktop.pinned)) { setState((){}); }
                          else {notice(context,'当前窗口暂不支持置顶');}
                        }),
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
                        followed ? AstraIcons.heartActive : AstraIcons.heart,
                      ),
                    ),
                  ],
                ),
          backgroundColor: cinema ? Colors.black : Theme.of(context).colorScheme.surface,
          body: SafeArea(
            child:widget.s.televisionLayout && seekable?this._televisionReplay():
                cinema ? video(true):wide ? _wideLayout(hinge):_phoneLayout(),
          ),
        ),
      ),
    );
  }
}

/// Reserve the level before ellipsizing the name. A narrow gradient keeps the
/// source colours visible even when the two ends need different contrast.
String _chatAuthor(BuildContext context,ChatEvent event) {
  if (event.kind!=ChatKind.local || event.id.isEmpty || event.author.isEmpty) return event.author;
  return ClientWords.of(context,event.replayed?'之前发的':'本地')+' · '+event.author;
}

String _chatBadge(BuildContext context,ChatEvent event) =>
    event.kind==ChatKind.local?ClientWords.of(context,event.badge):event.badge;

// A WidgetSpan scales its child once. Inheriting the same text scaler in
// the medal would multiply the user's accessibility setting a second time.
WidgetSpan _chatMedalSpan(String source,ChatEvent event)=>WidgetSpan(
    alignment:ui.PlaceholderAlignment.middle,
    child:MediaQuery.withNoTextScaling(child:_ChatMedal(source,event)));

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
    final label = _chatBadge(context,message).trim().replaceAll(RegExp(r'\s+'),' ');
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

class _MissingNameHint extends StatefulWidget {
  const _MissingNameHint({required this.hide,super.key});
  final VoidCallback hide;
  @override State<_MissingNameHint> createState()=>_MissingNameHintState();
}

class _MissingNameHintState extends State<_MissingNameHint> {
  Timer? timer;
  @override void initState() {
    super.initState();
    timer=Timer(const Duration(seconds:6),dismiss);
  }
  void dismiss(){
    timer?.cancel();
    if (mounted) widget.hide();
  }
  @override void dispose(){timer?.cancel();super.dispose();}
  @override Widget build(BuildContext context)=>Padding(
    padding:const EdgeInsets.only(left:14,right:4),child:Row(children:[
      Expanded(child:Text('部分消息未返回完整昵称',maxLines:2,overflow:TextOverflow.ellipsis,
        style:Theme.of(context).textTheme.bodySmall)),
      IconButton(tooltip:'收起提示',onPressed:dismiss,icon:const Icon(Icons.close,size:18)),
    ]));
}

class _ChatReconnectLine extends StatefulWidget {
  const _ChatReconnectLine(this.chat,{super.key});
  final ChatSession chat;
  @override State<_ChatReconnectLine> createState()=>_ChatReconnectLineState();
}

class _ChatReconnectLineState extends State<_ChatReconnectLine> {
  Timer? timer;
  @override void initState() {
    super.initState();
    if (widget.chat.retryAt!=null) {
      timer=Timer.periodic(const Duration(seconds:1),(tick){
        if (!mounted || widget.chat.state!=ChatStatus.reconnecting) {tick.cancel();return;}
        setState((){});
      });
    }
  }
  @override void dispose(){timer?.cancel();super.dispose();}
  @override Widget build(BuildContext context) {
    final chat=widget.chat,deadline=chat.retryAt;
    final seconds=deadline==null?null:math.max(0,(deadline.difference(DateTime.now()).inMilliseconds/1000).ceil());
    final reason=ClientWords.of(context,chat.reason??'弹幕连接已断开');
    final retry=seconds==null?null:seconds>0
        ?ClientWords.of(context,'弹幕将在 {seconds} 秒后重连',args:{'seconds':seconds})
        :ClientWords.of(context,'正在重连弹幕');
    void reconnect() {
      if (chat.state==ChatStatus.unavailable || chat.state==ChatStatus.reconnecting) chat.connect();
    }
    return Material(color:Theme.of(context).colorScheme.surfaceContainer,child:Padding(
      padding:const EdgeInsets.symmetric(horizontal:12),child:LayoutBuilder(builder:(context,bounds){
        // Reserve room for the error and countdown even with long translations or large type.
        final compact=bounds.maxWidth<20*MediaQuery.textScalerOf(context).scale(14);
        return Row(children:[
          Expanded(child:Tooltip(message:retry==null?reason:'$reason\n$retry',excludeFromSemantics:true,
            child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(reason,maxLines:3,overflow:TextOverflow.ellipsis),
              if (retry!=null) Text(retry,style:Theme.of(context).textTheme.bodySmall,
                  maxLines:3,overflow:TextOverflow.ellipsis),
            ]))),
          if (compact) IconButton(onPressed:reconnect,tooltip:ClientWords.of(context,'立即重连'),
              icon:const Icon(AstraIcons.refresh))
          else ConstrainedBox(constraints:BoxConstraints(maxWidth:bounds.maxWidth*.38),
              child:TextButton(onPressed:reconnect,
                  child:const AstraText('立即重连',maxLines:2,overflow:TextOverflow.ellipsis))),
        ]);
      })));
  }
}
