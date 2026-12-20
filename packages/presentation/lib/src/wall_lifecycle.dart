part of '../astra_presentation.dart';

/// An audio-only change belongs to a decoder, never to the next room taking
/// over its tile. Serialize requests so a rapid hide/show restores video.
final class _WallPicture {
  bool listening=false,busy=false;
  bool? failed;
}

extension _WallLifecycle on _WallState {
  bool get _handheld=>const {'android','ios'}.contains(s.operatingSystem);
  bool get _mayContinue=>!_tv && !_serviceUnavailable && store.preference('enableBackgroundPlay')==true;
  bool get _silence=>_pausedForWindow || _outside && !_mayContinue;
  bool get _pauseChat=>_silence || _outside && store.preference('backgroundPauseDanmaku')==true;

  void _visibility(AppLifecycleState state) {
    if (_closingWall || !mounted) return;
    _rotationEpoch++;
    if (state!=AppLifecycleState.resumed) _pressed.clear();
    if (_handheld) {
      // An inactive Android window may only be showing the notification
      // shade. Wait for hidden/paused; inactive is also part of resuming.
      if (state==AppLifecycleState.resumed) {
        _outside=false;
      } else if (state==AppLifecycleState.hidden || state==AppLifecycleState.paused ||
          state==AppLifecycleState.detached) {
        _outside=true;
        hide?.cancel();
        _captionTimer?.cancel();
      }
    }
    _observe();
    updateScreen();
    if (state==AppLifecycleState.resumed && _handheld) wake();
  }

  void _applyVisibility(Set<String> keys) {
    mixer.setHidden(_silence);
    if (!_handheld) return;
    final active=<ListeningOutput>{};
    final backgroundAudio=_outside && _mayContinue && store.preference('backgroundAudioOnly')==true;
    for (final key in keys) {
      final session=mixer[key];
      final output=session?.active;
      if (session==null || output is! ListeningOutput || session.sourceAudioOnly) continue;
      active.add(output);
      if (session.stage!=Stage.playing && session.stage!=Stage.paused) continue;
      final picture=_pictures.putIfAbsent(output,_WallPicture.new);
      if (picture.failed!=backgroundAudio) picture.failed=null;
      if (!picture.busy && picture.listening!=backgroundAudio && picture.failed==null) {
        unawaited(_selectPicture(session,output,picture,backgroundAudio));
      }
    }
    _pictures.removeWhere((decoder,_)=>!active.contains(decoder));
    if (!_stoppingWall) _publishWall(keys);
  }

  Future<void> _selectPicture(WatchSession session,ListeningOutput output,_WallPicture state,bool listen) async {
    state.busy=true;
    var done=false;
    try {
      done=await output.listenOnly(listen);
    } catch (_) {
      // Some devices cannot disable video on an active surface.
    } finally {
      state.busy=false;
    }
    if (!mounted || _closingWall || !identical(_pictures[output],state) ||
        !identical(session.active,output)) return;
    if (done) {
      state.listening=listen;
    } else {
      state.failed=listen;
      if (!listen && !_outside) notice(context,ClientWords.of(context,'恢复视频失败，请刷新播放'));
    }
    _applyVisibility(visible.toSet());
  }

  void _forgetWallMedia() {
    _wallAudioOwner=null;
    final host=s.window;
    if (_publishedWall && host is PhonePlayback) host.playback(this,null);
    _publishedWall=false;
  }

  void _publishWall(Set<String> keys) {
    final host=s.window;
    if (host is! PhonePlayback || !_mayContinue || _closingWall) {
      _forgetWallMedia();
      return;
    }
    // The OS has one Now Playing target, even if several cells are audible.
    // Prefer the current sound owner, then the first audible playing cell.
    final sound=selection.sound;
    final candidates=<String>{
      if (sound>=0 && sound<selection.count && selection.slots[sound]!=null) selection.slots[sound]!,
      ...keys,
    };
    // The slot key survives canonicalization of a short room URL. Never
    // re-look up the session by the provider's possibly different public ID.
    final audible=<String,WatchSession>{
      for (final key in candidates)
        if (keys.contains(key) && _slotAudible(selection.slots.indexOf(key)))
          if (mixer[key] case final session?) key:session,
    };
    final playing=audible.entries.where((e)=>e.value.active!=null &&
        e.value.stage==Stage.playing).firstOrNull;
    if (playing==null && _continueWallReport(host,audible)) return;
    final entry=playing??audible.entries.where((e)=>e.value.active!=null &&
        e.value.stage==Stage.paused).firstOrNull;
    final leader=entry?.value,room=leader?.room,decoder=leader?.active;
    if (entry==null || leader==null || room==null || decoder==null) {
      _forgetWallMedia();
      return;
    }
    final key=entry.key;
    _publishedWall=true;
    _wallAudioOwner=playing==null?null:(key:key,session:leader,room:room);
    host.playback(this,decoder,playing:leader.stage==Stage.playing,background:true,systemPip:false,
        mixing:store.preference('allowAudioMixing')==true,
        media:systemMediaFor(room,_siteTitle(s,room.id.source)),control:(event) {
      if (!mounted || _closingWall || !_publishedWall || !identical(leader.active,decoder) ||
          !identical(mixer[key],leader) || !visible.contains(key)) return;
      _wallCommand(event);
    });
  }

  bool _continueWallReport(PhonePlayback host,Map<String,WatchSession> audible) {
    final previous=_wallAudioOwner;
    if (s.operatingSystem!='android' || !_publishedWall || previous==null ||
        !identical(audible[previous.key],previous.session)) return false;
    final session=previous.session,room=session.room;
    if (room==null || room.id!=previous.room.id || room.finitePlayback || room.channelRerun ||
        Mixer.changedProgramme(previous.room,room) ||
        session.stage!=Stage.resolving && session.stage!=Stage.buffering) return false;
    // Keep the *existing* foreground service during a same-cell line
    // renewal. No new service is requested for a silent or initial load.
    final media=systemMediaFor(previous.room,_siteTitle(s,room.id.source));
    final waiting=ClientWords.of(context,'正在重新连接');
    host.playback(this,null,waiting:true,waitingFor:(session,room.id),background:true,systemPip:false,
        media:(title:media.title,subtitle:waiting,live:media.live,artwork:null),
        mixing:store.preference('allowAudioMixing')==true,control:(event) {
      if (!mounted || _closingWall || !_publishedWall || _wallAudioOwner!=previous ||
          !identical(mixer[previous.key],session) || !visible.contains(previous.key) ||
          session.stage!=Stage.resolving && session.stage!=Stage.buffering) return;
      if (event==TransportAction.stop || event==TransportAction.removed ||
          event==TransportAction.unavailable || event==TransportAction.pause ||
          event==TransportAction.interrupt) {
        _wallCommand(event);
      }
    });
    return true;
  }

  void _wallCommand(TransportAction event) {
    if (event==TransportAction.unavailable) {
      _serviceUnavailable=true;
      if (!_outside) notice(context,ClientWords.of(context,'本次后台播放服务不可用，离开应用时将暂停'));
      _observe();
      return;
    }
    if (event==TransportAction.mute || event==TransportAction.unmute) {
      if ((event==TransportAction.mute)==_hasSound) mute();
      return;
    }
    final targets=visible.map((key)=>mixer[key]).nonNulls.toList();
    if (event==TransportAction.stop || event==TransportAction.removed) {
      _stoppingWall=true;
      _forgetWallMedia();
      _updateView(()=>rotating=false);
      configureRotation();
      for (final advance in _advances.values) {advance.reset();}
      for (final chat in _chat.values) {chat.dispose();}
      _chat.clear();
      _searchVersion++;
      _resolvingInput=null;
      gainTimer?.cancel();
      gainTimer=null;
      try {mixer.stopAll(visible);}
      finally {_stoppingWall=false;}
      return;
    }
    if (event==TransportAction.pause || event==TransportAction.interrupt) {
      _rotationEpoch++;
      mixer.pausePending(visible,temporary:event==TransportAction.interrupt);
    } else if (event==TransportAction.play || event==TransportAction.resume) {
      mixer.resumePending(explicit:event==TransportAction.play);
    }
    for (final session in targets) {
      if (session.active==null) continue;
      switch (event) {
        case TransportAction.interrupt:
          session.pauseFromSystem(temporary:true,policyPaused:session.pausedByWindow);
        case TransportAction.resume:
          session.resumeAfterInterruption();
        case TransportAction.pause:
          session.pauseFromSystem(transport:true,policyPaused:session.pausedByWindow);
        case TransportAction.play:
          session.playAfterTransportPause();
        default:
          break;
      }
    }
  }
}
