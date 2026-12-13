part of '../astra_presentation.dart';

/// Keep user intent separate from temporary changes made on hiding the app.
/// A change to one decoder must not turn video off in its successor.
extension _ListenInRoom on _Playing {
  bool get _fixedAudio {
    final lines=session.info?.lines;
    return lines!=null && session.selected>=0 && session.selected<lines.length &&
        lines[session.selected].audioOnly;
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

  void _publishPlayback() {
    _displayRateFor(widget.s).playing(this,
        mounted && !leaving && session.stage==Stage.playing && !_onlySound?session.active:null);
    final host=widget.s.window;
    if (!_mobileHost || host is! PhonePlayback || !mounted || leaving) return;
    final playing=session.stage==Stage.playing;
    final player=session.active;
    if (player!=_mediaUnavailable) _mediaUnavailable=null;
    if (playing || _mediaStopped!=player) _mediaStopped=null;
    // Keep an existing foreground service through an in-place URL renewal.
    if (session.stage==Stage.resolving || session.stage==Stage.buffering) return;
    if (player==null || _mediaStopped==player || (!playing && session.stage!=Stage.paused)) {
      host.playback(this,null);
      return;
    }
    final library=widget.s.library;
    final size=switch(library.preference('floatWindowSize')) {
      'small'=>.8,'large'=>1.25,_=>1.0,
    };
    final ratio=_roomPicture.pipRatio(_videoW,_videoH);
    final field=ratio<1000?'floatWindowPortraitScale':'floatWindowLandscapeScale';
    final scale=preferenceRules[field]!.normalize(library.preference(field)) as num;
    host.playback(this,player,playing:playing,background:_keepAudio,
        systemPip:_usesSystemPip(library),windowScale:(scale*size).toDouble(),
        pipRatio:ratio,
        mixing:widget.s.library.preference('allowAudioMixing')==true,control:(event) {
      if (!mounted || leaving || session.active!=player) return;
      switch(event) {
        case TransportAction.play:
          if (session.stage==Stage.paused && !_needsSilence) unawaited(_toggleMedia());
        case TransportAction.pause:
          if (session.stage==Stage.playing) unawaited(_toggleMedia());
        case TransportAction.stop:
          _policyOwner=null;
          _mediaStopped=player;
          _scheduleSleep(null);
          _advance.reset();
          _rotation?.cancel();
          _rotation=null;
          conversation.suspend();
          unawaited(session.sleep(keepPosition:seekable));
        case TransportAction.unavailable:
          _mediaUnavailable=player;
          if (_front) notice(context,'本次后台播放服务不可用，离开应用时将暂停');
          _policyChanged();
      }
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
          widget.s.library.preference('autoPip')==true) {
        // Android may deliver the PiP callback just after onPause.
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
    } else if (!_needsSilence && session.stage==Stage.playing) {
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
        setState(() {});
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
                child:Icon(Icons.headphones,color:Colors.white))))),
      if (!compact) const SizedBox(height:6),
      Text(_fixedAudio?'音频直播':'仅音频播放',
          style:const TextStyle(color:Colors.white,fontSize:14,fontWeight:FontWeight.w600)),
      if (canRestore) Padding(padding:const EdgeInsets.only(top:4),child:TextButton(
          onPressed:_toggleListening,
          style:TextButton.styleFrom(foregroundColor:Colors.white,backgroundColor:const Color(0xa20b1529)),
          child:const AstraText('恢复视频'))),
    ])));
  });
}
