part of '../astra_presentation.dart';

/// Keep user intent separate from temporary changes made on hiding the app.
/// A change to one decoder must not turn video off in its successor.
extension _ListenInRoom on _Playing {
  bool get _fixedAudio {
    final decoder=session.active;
    return session.sourceAudioOnly || decoder is FixedAudioOutput && decoder.videoDisabled;
  }
  bool get _onlySound => _fixedAudio ||
      (_soundOwner!=null && identical(session.active,_soundOwner));
  bool get _canListen => !_fixedAudio && session.active is ListeningOutput &&
      (session.stage==Stage.playing || session.stage==Stage.paused);
  bool get _mobileHost => const {'android','ios'}.contains(widget.s.operatingSystem);
  bool get _outside => _mobileHost && _hidden && !floating;
  bool get _keepAudio => (_mediaUnavailable==null || _mediaUnavailable!=session.active) &&
      (_sleepListening || widget.s.library.preference('enableBackgroundPlay')==true);
  bool get _quietChat => _outside && (!_keepAudio ||
      widget.s.library.preference('backgroundPauseDanmaku')==true);
  bool get _needsSilence => widget.s.desktop!=null
      ? _minimized && widget.s.library.preference('desktopPauseWhenMinimized')==true
      : _outside && !_keepAudio;
  bool get _wantsAudio => _manualListening || (_outside && _keepAudio &&
      widget.s.library.preference('backgroundAudioOnly')==true);

  bool get _systemCommandBlocked=>session.systemPausing || (_deadline!=null &&
      !_deadline!.isAfter(DateTime.now())) || _mediaStopped!=null;

  void _publishPlayback() {
    _displayRateFor(widget.s).playing(this,
        mounted && !leaving && !_finished && session.stage==Stage.playing && !_onlySound?session.active:null);
    final host=widget.s.window;
    if (!_mobileHost || host is! PhonePlayback || !mounted || leaving) return;
    final running=session.stage==Stage.playing;
    final playing=running && !_finished;
    if (!playing || _onlySound) _overlayRelay?.suspend();
    final player=session.active;
    final progress=session.replay;
    final mixing=widget.s.library.preference('allowAudioMixing')==true;
    final timed=seekable && (_keepAudio || floating) && (_mediaStopped==null || _mediaStopped!=player) &&
        (widget.s.operatingSystem!='ios' || !mixing);
    _systemClock.bind(timed?progress:null,(){
      if (mounted && !leaving && identical(session.replay,progress) &&
          identical(session.active,player)) _publishPlayback();
    });
    if (player!=_mediaUnavailable) _mediaUnavailable=null;
    if (playing || _mediaStopped!=player) _mediaStopped=null;
    // Keep an existing foreground service through an in-place URL renewal.
    _backgroundWatch.update(session,away:_outside && _keepAudio && !_finished);
    if (_backgroundWatch.waiting) {
      _publishWaiting(host);
      return;
    }
    if (session.stage==Stage.resolving || session.stage==Stage.buffering) {
      // Rebind stop during URL renewal. The old decoder callback stops
      // accepting commands as soon as that decoder has been retired.
      if (_outside && _keepAudio && !_finished && room.listingNotice!=ListingNotice.carousel) {
        _publishWaiting(host,reopening:true);
      } else if (player==null && !_outside && !floating) {
        host.playback(this,null);
      }
      return;
    }
    if (player==null || _mediaStopped==player || (!running && session.stage!=Stage.paused)) {
      host.playback(this,null);
      return;
    }
    final library=widget.s.library;
    final preset=library.preference('floatWindowSize');
    final size=MiniPlacement.preset(preset);
    final ratio=_roomPicture.pipRatio(_videoW,_videoH);
    final field=MiniPlacement.scaleKey(ratio<1000);
    final previousScale=library.preference(field);
    final scale=preferenceRules[field]!.normalize(previousScale) as num;
    final roomId=room.id;
    final overlay=widget.s.operatingSystem=='android' && !_onlySound &&
        !widget.s.televisionLayout && !_usesSystemPip(library) && player is VideoSurfaceIdentity;
    final position=overlay?library.preference('floatWindowPosition'):null;
    void place(String anchor,double factor) {
      if (!mounted || leaving || !identical(player,session.active) || roomId!=room.id ||
          _roomPicture.pipRatio(_videoW,_videoH)!=ratio || _usesSystemPip(library)) return;
      if (MiniPlacement.parse(anchor)?.edge!=null) _overlayRelay?.suspend();
      try {
        // An intervening reset or a change made in the app wins over a
        // delayed gesture from the old native window.
        final saved=replacePreferenceGroup(library,{
          'floatWindowPosition':position,'floatWindowSize':preset,field:previousScale,
        },{'floatWindowPosition':anchor,field:factor});
        if (saved && _inApp && !floating) this._syncDock();
        _publishPlayback();
      } catch (_) { /* Keep the native window usable on a read-only store. */ }
    }
    final chapters=_loadedParts;
    final clipId=_clipId;
    final clips=timed && clipId!=null && !floating && !locked?_orderForClip(clipId):null;
    final index=clips?.index??(timed?chapters.indexWhere(room.sameEpisode):-1);
    final count=clips?.items.length??chapters.length;
    final track=_systemClock.read(previous:index>0,next:index>=0 && index+1<count);
    bool acceptsPosition()=>mounted && !leaving && !_needsSilence && !dragging &&
        !_episodeMenuBusy && !_choosing && !_textPanel && session.room?.id==roomId &&
        identical(session.active,player) && identical(session.replay,progress) &&
        !_systemCommandBlocked && (session.stage==Stage.playing || session.stage==Stage.paused);
    host.playback(this,player,playing:playing,background:_keepAudio,track:track,
        seek:track==null || progress==null?null:(position){
          if (!acceptsPosition() || progress.closed || progress.chapterLength<=0) return;
          final ms=position.inMilliseconds;
          if (ms<0 || ms>progress.chapterLength) return;
          _episodeIntent++;
          unawaited(progress.seekChapter(ms));
        },
        skip:track==null || index<0?null:(direction){
          if (!acceptsPosition() || direction.abs()!=1) return;
          final dest=index+direction;
          if (dest<0 || dest>=count) return;
          if (clips!=null) {
            unawaited(_navigateRecording(direction,published:clips));
            return;
          }
          if (!identical(chapters,_loadedParts)) return;
          unawaited(switchTo(chapters[dest],keepPaused:session.stage==Stage.paused));
        },
        muted:_onlySound || widget.s.televisionLayout?null:muted,
        systemPip:_usesSystemPip(library) &&
            (widget.s.operatingSystem!='ios' || !_onlySound && !_inApp),
        windowScale:(scale*size).toDouble(),
        placement:overlay?(anchor:position is String && MiniPlacement.parse(position)!=null?position:'',preset:size):null,
        placed:overlay?place:null,
        pipRatio:ratio,media:systemMediaFor(room,_siteTitle(widget.s,room.id.source)),
        mixing:mixing,control:(event) {
      if (!mounted || leaving || room.id!=roomId) return;
      // A matching room can already have a new player after a URL
      // refresh. Only the gap before replacement may consume an old stop.
      final active=session.active;
      if (!identical(active,player) && (active!=null ||
          event!=TransportAction.removed && event!=TransportAction.stop)) return;
      switch(event) {
        case TransportAction.play:
          _forgetMirrorReturn();
          if ((session.stage==Stage.paused || _finished) && !_needsSilence &&
              !_systemCommandBlocked) unawaited(_toggleMedia());
        case TransportAction.interrupt:
        case TransportAction.pause:
          if (_finished) return;
          _forgetMirrorReturn();
          final policy=identical(player,_policyOwner);
          _policyOwner=null;
          session.pauseFromSystem(temporary:event==TransportAction.interrupt && !_finished,
              policyPaused:policy);
        case TransportAction.resume:
          if (!_needsSilence && !_finished &&
              (_deadline==null || _deadline!.isAfter(DateTime.now()))) {
            session.resumeAfterInterruption();
          } else {
            session.pauseFromSystem();
          }
        case TransportAction.mute:
        case TransportAction.unmute:
          final silence=event==TransportAction.mute;
          if (muted==silence || _onlySound) return;
          _updateView(()=>muted=silence);
          rememberVolume();
          unawaited(applyVolume());
        case TransportAction.removed:
        case TransportAction.stop:
          _backgroundWatch.cancel();
          _forgetMirrorReturn();
          _policyOwner=null;
          _mediaStopped=player;
          _scheduleSleep(null);
          _advance.reset();
          _rotation?.cancel();
          _rotation=null;
          conversation.suspend();
          unawaited(session.sleep(keepPosition:seekable && event!=TransportAction.removed));
        case TransportAction.unavailable:
          _mediaUnavailable=player;
          if (_front) notice(context,'本次后台播放服务不可用，离开应用时将暂停');
          _policyChanged();
      }
    });
  }

  void _publishWaiting(PhonePlayback host,{bool reopening=false}) {
    final id=room.id;
    final source=systemMediaFor(room,_siteTitle(widget.s,id.source));
    final message=ClientWords.of(context,reopening || _backgroundWatch.reconnecting?'正在重新连接':'等待直播恢复');
    host.playback(this,null,waiting:true,waitingFor:id,background:true,systemPip:false,
      mixing:widget.s.library.preference('allowAudioMixing')==true,
      media:(title:source.title,subtitle:message,live:source.live,artwork:null),control:(event) {
        if (!mounted || leaving || room.id!=id) return;
        final opening=reopening && (session.stage==Stage.resolving || session.stage==Stage.buffering);
        if (!_backgroundWatch.waiting && !opening && (session.active!=null ||
            event!=TransportAction.removed && event!=TransportAction.stop)) return;
        if (event==TransportAction.play) {
          if (session.stage==Stage.failed && _backgroundWatch.reconnecting) unawaited(_retry());
          return;
        }
        if (event==TransportAction.mute || event==TransportAction.unmute ||
            event==TransportAction.resume) return;
        _backgroundWatch.cancel();
        _policyOwner=null;
        _forgetMirrorReturn();
        _advance.reset();
        _rotation?.cancel();
        _rotation=null;
        _scheduleSleep(null);
        conversation.suspend();
        unawaited(session.sleep());
      });
  }

  void _initListening() {
    if (widget.s.operatingSystem!='android' || widget.initial.finitePlayback ||
        widget.s.library.preference('enableAsmrSleepMode')!=true) return;
    _manualListening = _sleepListening = true;
    _lastMinutes = preferenceRules['asmrSleepMinutes']!
        .normalize(widget.s.library.preference('asmrSleepMinutes')) as int;
    _deadline = DateTime.now().add(Duration(minutes:_lastMinutes));
    _tickSleep();
  }

  void _onVisibility(AppLifecycleState state) {
    if (!_mobileHost) return;
    _hideTransition?.cancel();
    if (state==AppLifecycleState.hidden || state==AppLifecycleState.paused ||
        state==AppLifecycleState.detached) {
      void hide() {
        if (!mounted || leaving) return;
        _hidden = true;
        _policyChanged();
      }
      if (state!=AppLifecycleState.detached && !floating && widget.s.window.canFloat &&
          widget.s.library.preference('autoPip')==true &&
          (widget.s.operatingSystem!='ios' || !_inApp && _usesSystemPip(widget.s.library))) {
        // The platform can confirm automatic PiP just after the app is hidden.
        _hideTransition = Timer(const Duration(milliseconds:300),hide);
      } else {
        hide();
      }
    } else if (state==AppLifecycleState.resumed ||
        state==AppLifecycleState.inactive && floating) {
      _hidden = false;
      _policyChanged();
    }
  }

  void _policyChanged() {
    if (!mounted || leaving) return;
    _publishPlayback();
    if (_quietChat) {
      conversation.suspend();
    } else if (!_needsSilence && (session.stage==Stage.playing || session.stage==Stage.buffering)) {
      bindChat();
    }
    _syncListening();
    unawaited(_applyMinimize());
  }

  void _toggleListening() {
    if (!_canListen || _audioBusy) return;
    _audioFailed=null;
    _manualListening = !_onlySound;
    _syncListening();
  }

  void _syncListening() {
    if (!mounted || leaving) return;
    if (!identical(_soundOwner,session.active)) _soundOwner=null;
    if (!identical(_audioFailed?.$1,session.active) || _audioFailed?.$3!=_outside) _audioFailed=null;
    if (_audioBusy) {
      _audioPending=true;
      return;
    }
    final decoder = session.active;
    if (!_canListen || decoder is! ListeningOutput || _onlySound==_wantsAudio) return;
    if (_audioFailed==(decoder,_wantsAudio,_outside)) return;
    unawaited(_selectAudio(decoder,_wantsAudio));
  }

  Future<void> _selectAudio(ListeningOutput output,bool wanted) async {
    _audioBusy=true;
    final background = _outside;
    var applied=false;
    try {
      applied = await output.listenOnly(wanted);
    } catch (_) {
      // The previous track stays selected, or the decoder was retired.
    } finally {
      _audioBusy=false;
    }
    if (!mounted || leaving) return;
    if (identical(session.active,output)) {
      if (applied) {
        _audioFailed=null;
        _soundOwner = wanted ? output : null;
        _input.resetLens();
        if (!wanted && !_manualListening && _sleepListening) {
          _scheduleSleep(null);
        }
        _updateWindow();
        _syncVideoText();
        _updateView(() {});
      } else {
        _audioFailed=(output,wanted,background);
        if (!background && wanted==_manualListening) {
          _manualListening = _onlySound;
          if (!_manualListening && _sleepListening) _scheduleSleep(null);
          notice(context,wanted?'没有可单独播放的音轨':'恢复视频失败，请刷新播放');
        }
      }
    }
    if (_audioPending) {
      _audioPending=false;
      _syncListening();
    }
  }

  Widget _audioPoster() => Stack(fit:StackFit.expand,children:[
    const ColoredBox(color:Color(0xff101928)),
    if (room.cover!=null) ImageFiltered(
      imageFilter:ui.ImageFilter.blur(sigmaX:24,sigmaY:24,tileMode:ui.TileMode.clamp),
      child:_VisibleCover(widget.s.covers,room.cover,240)),
    const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
      begin:Alignment.topCenter,end:Alignment.bottomCenter,
      colors:[Color(0xb3091123),Color(0x8011243e),Color(0xe0091020)]))),
  ]);

  Widget _listenControls() => LayoutBuilder(builder:(ctx,box){
    final compact=box.maxHeight<156 || floating;
    final canRestore=!locked && !floating && !_fixedAudio && _canListen;
    return Center(child:FittedBox(fit:BoxFit.scaleDown,child:Column(mainAxisSize:MainAxisSize.min,children:[
      if (!compact) ClipOval(child:SizedBox.square(dimension:box.maxHeight<260?42:60,
          child:_VisibleCover(widget.s.covers,room.avatar,144,
            fallback:const ColoredBox(color:Colors.white12,
                child:Icon(AstraIcons.listenActive,color:Colors.white))))),
      if (!compact) const SizedBox(height:6),
      Text(ClientWords.of(context,_fixedAudio?'正在收听 · 音频直播':'正在收听 · 仅音频播放'),
          style:const TextStyle(color:Colors.white,fontSize:14,fontWeight:FontWeight.w600)),
      if (canRestore) Padding(padding:const EdgeInsets.only(top:4),child:TextButton(
          onPressed:_toggleListening,
          style:TextButton.styleFrom(foregroundColor:Colors.white,backgroundColor:const Color(0xa20b1529)),
          child:const AstraText('恢复视频'))),
    ])));
  });
}
