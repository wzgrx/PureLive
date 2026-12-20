part of '../astra_presentation.dart';

extension _RemotePage on _ClientState {
  _LiveFinderState? get _searching {
    final s = _remoteQuery.currentState;
    return s != null && ModalRoute.of(s.context)?.isCurrent == true ? s : null;
  }

  Future<ResumeAfterMirror?> _pauseForMirror() async {
    final player=playback.currentState;
    if (player==null || !player.mounted || player.leaving || player._finished ||
        player.session.stage!=Stage.playing || player.session.active==null) return null;
    final generation=player.remoteGeneration;
    final decoder=player.session.active;
    final ticket=Object();
    player._mirrorPause=ticket;
    player._pendingMirrorReturn=null;
    bool stillHere()=>mounted && player.mounted && !player.leaving && !player._finished &&
        identical(player._mirrorPause,ticket) && player.remoteGeneration==generation &&
        identical(player.session.active,decoder) && identical(playback.currentState,player);
    await player.session.toggle();
    if (!stillHere() || player.session.stage!=Stage.paused) {
      if (identical(player._mirrorPause,ticket)) player._forgetMirrorReturn();
      return null;
    }
    return () async {
      if (!stillHere()) return;
      player._pendingMirrorReturn=() async {
        if (!stillHere()) return;
        player._forgetMirrorReturn();
        if (player.session.stage==Stage.paused) await player.session.toggle();
      };
      await player._resumeMirrorWhenVisible();
    };
  }

  (String,Json)? _currentControls() {
    final controls=_focusedControls();
    if(controls==null) return null;
    // Queued actions targeting the same Flutter page before the native
    // dialog opened must not survive after it is dismissed.
    return (controls.$1+'-'+_dock._routeRevision.toString()+'-'+
        _TvEditor.of(s).revision.toString(),controls.$2);
  }

  (String,Json)? _focusedControls() {
    if (!mounted || _pendingWelcome || _exitInProgress || _dock._moving || occupied) return null;
    final nav = navigator.currentState;
    if (nav == null) return null;
    final editor=_TvEditor.of(s);
    final lifecycle=WidgetsBinding.instance.lifecycleState;
    // Android may mark Flutter inactive while its Activity's own dialog
    // has input focus. Only expose the explicitly shared editor in that
    // state. The native host checks the dialog and session on each key.
    final dialogFocus=lifecycle==AppLifecycleState.inactive && s.operatingSystem=='android' &&
        s.televisionLayout && editor.field!=null;
    if (lifecycle!=AppLifecycleState.resumed && !dialogFocus) return null;
    final p = playback.currentState;
    final q = _searching;
    if(editor.active) {
      final id=editor.field;
      if(id==null) return null;
      return ('tv-input-'+id.toString(),<String,Object?>{
        'title':ClientWords.of(nav.context,'电视搜索输入'),'commands':_TvEditor.buttons,'inputId':id,'canPush':false,
      });
    }
    final panel=_visiblePanel;
    if (panel!=null) {
      if (p!=null && (p.leaving || p.floating || p.locked)) return null;
      return panel.panelState();
    }
    const navigation = ['up','down','left','right','ok','back','home'];
    if (p != null) {
      if (!p.mounted || ModalRoute.of(p.context)?.isCurrent != true || p.floating || p.locked || p.leaving) return null;
      final r = p.room;
      final public = !const {'file','direct'}.contains(r.id.source) && r.link?.scheme!='file';
      final replay=p.seekable;
      final bar=p.timeline.currentState;
      final publishedReplay=public && replay && p._clipId==null &&
          (r.id.source=='replay' || r.huyaRecording || r.jdRecording);
      final episodes=publishedReplay && p._offersParts && !p._episodeMenuBusy;
      final index=p._loadedParts.indexWhere(r.sameEpisode);
      final timelineId=bar==null?'':('-'+identityHashCode(bar.clock).toString());
      return ('player-'+identityHashCode(p).toString()+'-'+p.remoteGeneration.toString()+timelineId,<String,Object?>{
        'nick':public ? r.name : '本地播放','title':public ? r.title : '',
        'platform':r.id.source,'paused':p._finished || p.session.stage == Stage.paused,
        'volume':p.muted ? 0.0 : (p.volume/100).clamp(0,1),
        'kind':replay?'replay':'live',
        if (public && replay && bar!=null && bar.duration>0) ...{
          'positionMs':bar.clock.chapterTarget.clamp(0,bar.duration),'lengthMs':bar.duration,
        },
        'commands':[...navigation,'play','pause','refresh','fullscreen','danmaku','volume','mute',
          if (!replay || episodes && index>0) 'previous',
          if (!replay || episodes && index>=0 && index+1<p._loadedParts.length) 'next',
          if (episodes) 'episodes',
          if (replay && bar!=null && !bar.previewing && !p.dragging) ...[
            if (bar.duration>0) ...['seekBack','seekForward',if (public) 'seekTo'],
            'speed',
          ],
          if (!replay && p.widget.s.televisionLayout) 'stations',
          if (public) ...p._mediaRequests()],
        if ((public && s.recorder.owner && !p.seekable ? _roomTask(s.recorder,r) : null) case final RecordTask task)
          'recordState':task.queued?'排队中':_states[task.phase],
      });
    }
    if (q != null) {
      return ('search-' + identityHashCode(q).toString(),<String,Object?>{
        'title':'搜索','commands':navigation,
        if (q.remoteInput.hasFocus) 'inputId':identityHashCode(q.remoteInput),
      });
    }
    final media=_mediaPane.currentState;
    if (tv && !pushing && media!=null) {
      final screen=media.full.currentState;
      const transport=['play','pause','previous','next'];
      if (screen!=null && ModalRoute.of(screen.context)?.isCurrent==true) {
        final clock=screen.remoteClock;
        // A queued drag must expire when a track or decoder changes, even
        // when its successor has exactly the same duration.
        final id='music-'+identityHashCode(screen).toString()+'-'+screen.player._turn.toString()+
            (clock==null?'':'-'+identityHashCode(clock).toString());
        return (id,<String,Object?>{
          'title':'正在播放','kind':'music','paused':!screen.player.playing,
          if (clock!=null) ...{
            'positionMs':clock.chapterTarget.clamp(0,clock.chapterLength),'lengthMs':clock.chapterLength,
          },
          'commands':[...navigation,...transport,'menu',
            if (screen.remoteSeekable) ...['seekBack','seekForward','seekTo']],
        });
      }
      if (nav.canPop() || ModalRoute.of(media.context)?.isCurrent!=true) return null;
      final target='media-'+tab.toString()+'-'+identityHashCode(media.folder).toString();
      if (media._typing) {
        // Text, OK and Back belong to this opening of the editor. Queued
        // transport presses from its parent must never reach the new view.
        return (target+'-edit-'+media._editId.toString(),<String,Object?>{
          'title':ClientWords.of(media.context,media._importing?'导入外部歌单':'输入关键词'),
          'commands':const ['ok','back'],'canPush':false,
          if (media.input.hasFocus) 'inputId':media._editId,
          'inputLimit':media._inputLimit,'inputKind':media._importing?'playlist':'search',
        });
      }
      return (target,<String,Object?>{
        'title':media.widget.pane.title,'commands':[...navigation,'refresh','menu',if (media.music) ...transport],
        if (media.music) 'kind':'music',
        if (media.music) 'paused':media.deck?.playing!=true,
      });
    }
    if (pushing || nav.canPop() || !const {0,1,2,5}.contains(tab)) return null;
    return ('home-' + tab.toString(),<String,Object?>{
      'title':const {0:'关注',1:'热门',2:'分区',5:'观看记录'}[tab],
      'commands':navigation,
    });
  }

  Future<bool> _pushRoom(String text,bool Function() valid) async {
    final view = _currentControls();
    if (view == null || !valid() || _TvEditor.of(s).active || view.$2['canPush']==false) return false;
    final room = await s.catalog.locate(text);
    if (room == null || !RoomQueue.eligible(room) || !mounted || !valid() ||
        _currentControls()?.$1 != view.$1) return false;
    final player = playback.currentState;
    if (player != null) {
      unawaited(player.switchTo(room));
    } else {
      unawaited(open(room));
    }
    return true;
  }

  Future<bool> _insertSearch(int id,String input) async {
    final editor=_TvEditor.of(s);
    if(editor.active) {
      if (_currentControls()?.$2['inputId']!=id ||
          input.contains('://') || s.extractLinks(input).isNotEmpty) return false;
      return editor.insert(id,input);
    }
    final panel=_visiblePanel;
    if (panel!=null) return panel.panelText(id,input);
    final q = _searching;
    if (q==null) {
      final media=_mediaPane.currentState;
      return media!=null && _currentControls()?.$2['inputId']==id && media.receive(id,input);
    }
    if (!q.remoteInput.hasFocus || identityHashCode(q.remoteInput) != id ||
        input.length > 512 || input.contains('\n')) return false;
    q.query.value = TextEditingValue(text:input,selection:TextSelection.collapsed(offset:input.length));
    return true;
  }

  Future<bool> _remoteAction(String action,double? amount,bool Function() valid) async {
    if (!valid() || _currentControls()==null) return false;
    final editor=_TvEditor.of(s);
    if(editor.active) return editor.press(action);
    final panel=_visiblePanel;
    if (panel!=null) return panel.panelPress(action);
    if (const {'saveFrame','recordLive','stopLive'}.contains(action)) {
      final room=playback.currentState;
      if (room==null || !room._mediaRequests().contains(action)) return false;
      return room._confirmMediaRequest(action,valid);
    }
    final p = playback.currentState;
    final focus = FocusManager.instance.primaryFocus;
    final media=_mediaPane.currentState;
    if (tv && p==null && _searching==null && media!=null && media._typing &&
        navigator.currentState?.canPop()==false && ModalRoute.of(media.context)?.isCurrent==true) {
      return media.remote(action);
    }
    if (action=='back') {
      if (p!=null) { p.back();return true; }
      final nav=navigator.currentState;
      if (nav==null) return false;
      if (nav.canPop()) return nav.maybePop();
      // Remote Back may move within home, but never terminate the receiver.
      _stepHomeBack();
      return true;
    }
    if (tv && p==null && _searching==null && media!=null) {
      final screen=media.full.currentState;
      if (screen!=null && ModalRoute.of(screen.context)?.isCurrent==true) {
        if (screen.remote(action,amount:amount)) return true;
      } else if (navigator.currentState?.canPop()==false) {
        final rail=_tvPlan.shown.where((pane)=>_tvRail[pane.id].hasFocus).firstOrNull;
        if (rail!=null && (action=='right' || action=='ok')) {
          _intoPage(rail.id);
          return true;
        }
        if (media.remote(action)) return true;
      }
    }
    final direction=_remoteDirection[action];
    if (p!=null && p._onReplayShelf && (direction!=null || action=='ok')) {
      final menu=p._tvEpisodes.currentState;
      if (direction==TraversalDirection.left && (menu==null || menu._focusedIndex!=null)) {
        p._tvPicture();
        return true;
      }
      if (menu!=null) return menu.panelPress(action);
      if (direction!=null) return focus?.focusInDirection(direction)??false;
      final ctx=focus?.context;
      if (ctx==null || !ctx.mounted || ModalRoute.of(ctx)?.isCurrent!=true ||
          focus?.ancestors.contains(p._tvShelfFocus)!=true) return false;
      Actions.maybeInvoke(ctx,const ActivateIntent());
      return true;
    }
    if (direction != null) {
      if (p!=null && !p.seekable && p.widget.s.televisionLayout &&
          direction==TraversalDirection.left && (p._cinemaFocus.hasPrimaryFocus || !p.controls)) {
        unawaited(p._chooseStation());
        return true;
      }
      if (p!=null && !p.seekable && p.widget.s.televisionLayout &&
          p._cinemaFocus.hasPrimaryFocus && direction==TraversalDirection.down) {
        p._focusLiveBar();
        return true;
      }
      if (p!=null && p.seekable && p.timeline.currentState?.trackFocused==true) {
        final bar=p.timeline.currentState!;
        if (bar.previewing) return false;
        if (direction==TraversalDirection.up) {
          p._cinemaFocus.requestFocus();
          return true;
        }
        if (direction==TraversalDirection.down) {
          bar.leaveTrack();
          return true;
        }
        return p._remoteJump(direction==TraversalDirection.left?-10:10);
      }
      if (p!=null && p.seekable && p._backToPicture && direction==TraversalDirection.up) {
        if (p.timeline.currentState?.focusTrack()!=true) p._cinemaFocus.requestFocus();
        return true;
      }
      if (p != null && p.seekable && p._cinemaFocus.hasPrimaryFocus) {
        if (direction==TraversalDirection.up && p._focusInlineParts()) return true;
        if (direction == TraversalDirection.up && p._offersParts) {
          unawaited(p._selectEpisode());
          return true;
        }
        if (direction == TraversalDirection.down) return p._enterReplayActions();
        if (direction==TraversalDirection.left || direction==TraversalDirection.right) {
          return p._remoteJump(direction==TraversalDirection.left?-10:10);
        }
      }
      if (p != null && !p.controls) {
        p._reveal();
        return true;
      }
      p?._reveal();
      return focus?.focusInDirection(direction) ?? false;
    }
    if (action == 'home') {
      if (p != null) p.exitRemote();
      final nav = navigator.currentState;
      nav?.popUntil((route) => route.isFirst);
      if (mounted) select(_landing);
      return true;
    }
    if (action == 'ok') {
      final query = _searching;
      if (query != null && query.remoteInput.hasFocus) {
        final text=query.query.text;
        if(query.tv && text.trim().isEmpty) {
          unawaited(query._tvType());
          return true;
        }
        final inputs=_roomInputs(s,text);
        if(inputs.length>1 || inputs.any((v)=>s.catalog.identify(v)?.id.source=='direct') ||
            (text.contains('://') || s.extractLinks(text).isNotEmpty) &&
                (inputs.isEmpty || s.catalog.identify(inputs.first)==null)) return false;
        unawaited(query.submit());
        return true;
      }
      if (p!=null && p.seekable && p.widget.s.televisionLayout &&
          (p._cinemaFocus.hasPrimaryFocus || p.timeline.currentState?.trackFocused==true || !p.controls)) {
        if (p.timeline.currentState?.previewing==true) return false;
        return p._enterReplayActions();
      }
      if (p != null && (p._cinemaFocus.hasPrimaryFocus || !p.controls)) {
        p._reveal();
        return true;
      }
      final ctx = focus?.context;
      if (ctx == null || !ctx.mounted || ModalRoute.of(ctx)?.isCurrent != true ||
          ctx.findAncestorWidgetOfExactType<EditableText>() != null) return false;
      Actions.maybeInvoke(ctx,const ActivateIntent());
      return true;
    }
    return p != null && await p.handleControl(action,amount);
  }
}

extension _RoomCommands on _Playing {
  Iterable<String> _mediaRequests() sync* {
    if (!mounted || leaving || locked || floating || room.id.source=='file' ||
        room.id.source=='direct' || room.link?.scheme=='file') return;
    final playing=session.stage==Stage.playing || session.stage==Stage.paused;
    if (playing && !_onlySound && session.active is VideoFrameReader && !_input.capturing) {
      yield 'saveFrame';
    }
    final recorder=widget.s.recorder;
    final actual=session.room;
    if (!recorder.owner || seekable || actual==null || actual.finitePlayback ||
        !Recorder.matchesPlayerRoom(room,actual)) return;
    final task=_roomTask(recorder,room);
    if (task?.phase==RecordPhase.stopping) return;
    if (task?.cancellable==true) {
      yield 'stopLive';
    } else if (playing && session.info!=null) {
      yield 'recordLive';
    }
  }

  Future<bool> _confirmMediaRequest(String action,bool Function() valid) async {
    final owner=session.active;
    final id=room.id;
    final stamp=remoteGeneration;
    final recorder=widget.s.recorder;
    final requestRoom=room;
    final previous=_roomTask(recorder,requestRoom);
    final control=previous?.controlStamp;
    final navigator=Navigator.of(context);
    final route=ModalRoute.of(context);
    final frame=action=='saveFrame';
    final start=action=='recordLive';
    final title=frame?'保存当前视频帧':start?'开始录制直播':'停止当前录制';
    bool current()=>mounted && valid() && room.id==id && stamp==remoteGeneration &&
        WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed &&
        identical(session.active,owner) && _mediaRequests().contains(action) &&
        (frame || (Recorder.matchesPlayerRoom(requestRoom,room) &&
            identical(previous,_roomTask(recorder,room)) && previous?.controlStamp==control));
    if (!current() || route?.isCurrent!=true) return false;

    // While this route is on top no remote navigation or activation is
    // advertised. Confirmation always comes from the receiving device.
    var declined=false;
    final prompt=DialogRoute<bool>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:Text('遥控请求 · '+title),
      content:Text(room.name+'\n'+(frame?'只保存视频画面，文件留在这台设备上。':
        start?'保存当前直播流，不包含其他应用画面。可在录制中心停止。':
        '停止本场录制或排队，已保存的文件会保留。')+'\n请在 12 秒内确认。'),
      actions:[
        TextButton(autofocus:true,onPressed:(){
          declined=true;
          Navigator.pop(ctx,false);
        },child:const Text('拒绝本次请求')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(title)),
      ]));
    final deadline=Stopwatch()..start();
    final check=Timer.periodic(const Duration(milliseconds:300), (_) {
      if (prompt.isActive && navigator.mounted &&
          (deadline.elapsedMilliseconds>=12000 || !current() || !prompt.isCurrent)) {
        navigator.removeRoute(prompt,false);
      }
    });
    try {
      final accepted=await navigator.push(prompt);
      if (declined && accepted==false) throw const RemoteDeclined();
      if (accepted!=true || deadline.elapsedMilliseconds>=12000 ||
          !current() || route?.isCurrent!=true) return false;
    } finally {
      check.cancel();
    }
    if (frame) {
      unawaited(_input.frame(authorized:()=>mounted && valid() && room.id==id &&
          remoteGeneration==stamp && !leaving && !locked && !floating &&
          WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed && route?.isCurrent==true));
    } else if (!start) {
      if (previous==null) return false;
      recorder.stop(previous);
    } else {
      unawaited(_requestRecording(widget.s,room,session).catchError((Object _) {
        if (mounted && room.id==id) notice(context,'录制未启动，请检查录制中心');
      }));
    }
    return true;
  }

  bool _remoteJump(int seconds) {
    final bar=timeline.currentState;
    if (bar==null || bar.clock.closed || bar.duration<=0 || dragging || bar.previewing) return false;
    _reveal();
    bar.jump(seconds);
    return true;
  }

  Future<bool> handleControl(String action,double? amount) async {
    if (!mounted || leaving || locked || floating) return false;
    switch (action) {
      case 'seekTo':
        final track=timeline.currentState;
        if (amount==null || !amount.isFinite || amount<0 || amount>1 || !seekable ||
            track==null || track.clock.closed || track.duration<=0 || dragging || track.previewing ||
            const {'file','direct'}.contains(room.id.source) || room.link?.scheme=='file') return false;
        _reveal();
        unawaited(track.seek((amount*track.duration).round()));
        return true;
      case 'seekBack':return _remoteJump(-10);
      case 'seekForward':return _remoteJump(10);
      case 'episodes':
        if (!_offersParts || _episodeMenuBusy || !seekable || _clipId!=null) return false;
        unawaited(_selectEpisode());
        return true;
      case 'stations':
        if (!widget.s.televisionLayout || seekable || _choosing) return false;
        unawaited(_chooseStation());
        return true;
      case 'speed':
        final bar=timeline.currentState;
        if (!seekable || dragging || bar==null || bar.clock.closed || bar.previewing) return false;
        _reveal();
        unawaited(bar.rates());
        return true;
      case 'play':
      case 'pause':
        if (session.stage != Stage.playing && session.stage != Stage.paused) return false;
        if ((action == 'play') == (session.stage == Stage.paused || _finished)) await _toggleMedia();
        return true;
      case 'refresh':
        unawaited(_retry());
        return true;
      case 'fullscreen':
        menu(RoomAction.full);
        return true;
      case 'danmaku':
        menu(RoomAction.toggleChat);
        return true;
      case 'volume':
      case 'mute':
        if (action == 'volume' && (amount == null || !amount.isFinite)) return false;
        await changeRemoteVolume(amount,action == 'mute');
        return true;
      case 'previous':
      case 'next':
        final r = room;
        if (seekable) {
          final index=_loadedParts.indexWhere(r.sameEpisode);
          final delta=action=='next'?1:-1;
          if (!_offersParts || _episodeMenuBusy || _clipId!=null || index<0 ||
              index+delta<0 || index+delta>=_loadedParts.length) return false;
          unawaited(_stepEpisode(delta));
          return true;
        }
        final store = widget.s.library;
        final forward = action == 'next';
        final book=RoomQueue(store);
        var items=r.id.source=='iptv'?widget.s.guide.channels:_activeGroup;
        if (items==null) {
          final queue=book.read();
          if (queue.any((item)=>item.id==r.id)) items=queue;
        }
        final Room? next;
        if (items==null) {
          next=book.adjacentFollow(r.id,forward:forward);
        } else {
          if (items.isEmpty) return false;
          final pos=items.indexWhere((item)=>item.id==r.id);
          next=items[pos<0?(forward?0:items.length-1):(pos+(forward?1:-1))%items.length];
        }
        if (next==null || next.id==r.id) return false;
        unawaited(switchTo(next));
        return true;
      default:
        return false;
    }
  }
}

Future<Room?> _enterLink(BuildContext context,Services s,{int? slot,bool queue=false,bool plan=false}) =>
    showDialog<Room>(context:context,builder:(_)=>_LinkDialog(s,slot,queue,plan));

class _LinkDialog extends StatefulWidget {
  const _LinkDialog(this.s,this.slot,this.queue,this.plan);
  final bool queue,plan;
  final Services s;
  final int? slot;
  @override
  State<_LinkDialog> createState()=>_LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  final field=TextEditingController();
  final confirm=FocusNode();
  String? error;
  bool busy=false;

  @override
  void dispose() {
    field.dispose();
    confirm.dispose();
    super.dispose();
  }
  Future<void> _receive() async {
    final value=await widget.s.receiveText(context);
    if (!mounted || value==null) return;
    field.value=TextEditingValue(text:value,selection:TextSelection.collapsed(offset:value.length));
    setState(()=>error=null);
    confirm.requestFocus();
  }

  Future<void> _submit({bool schedule=false}) async {
    if(busy) return;
    final value=field.text.trim();
    if(value.isEmpty) { setState(()=>error='请先输入直播间链接或分享内容'); return; }
    setState(() { busy=true; error=null; });
    try {
      bool active()=>mounted && value==field.text.trim() && ModalRoute.isCurrentOf(context)==true;
      final standalone=!schedule && !widget.plan && !widget.queue && widget.slot==null;
      final choices=_roomInputs(widget.s,value,resources:standalone);
      final resolved=await _resolveRoomInput(context,widget.s,choices,active,
          confirmCode:!widget.queue,resources:standalone);
      if (!active() || resolved==null) return;
      if (schedule || widget.plan) {
        if (!RoomQueue.eligible(resolved)) {
          setState(()=>error='观看计划需要平台直播间链接，回放和临时媒体地址不支持加入计划');
          return;
        }
        final site=widget.s.catalog.all.where((p)=>p.id==resolved.id.source).firstOrNull;
        Room room=resolved;
        if (site is StatusSource) {
          room=await (site as StatusSource).status(resolved).timeout(const Duration(seconds:10));
        }
        if (!active()) return;
        if (room.id!=resolved.id || room.lookupHint || !RoomQueue.eligible(room)) {
          setState(()=>error='尚未确认该直播间，请核对链接后重试');
          return;
        }
        if (widget.plan) {
          Navigator.pop(context,room);
        } else {
          final saved=await _scheduleSelection(context,widget.s,[room]);
          if (saved && mounted && ModalRoute.isCurrentOf(context)==true) Navigator.pop(context);
        }
        return;
      }
      Navigator.pop(context,resolved);
    } catch (e) {
      if (mounted && value==field.text.trim()) setState(()=>error=ClientWords.of(context,
          e is Failure?e.description:'链接解析失败，请稍后重试'));
    } finally { if(mounted) setState(()=>busy=false); }
  }

  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.plan?'从链接添加观看计划':widget.queue?'添加到轮播列表':widget.slot==null?'链接播放':'为画面 '+(widget.slot!+1).toString()+' 添加直播间'),
    scrollable:true,
    content:SizedBox(width:480,child:Column(mainAxisSize:MainAxisSize.min,
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const AstraText('支持直播间网址或完整分享内容。'),
        const SizedBox(height:14),
        if(widget.s.televisionLayout) ...[
          ColoredBox(color:_tvPanel,child:_TvRow(ClientWords.of(context,'直播间链接'),() async {
            if(busy) return;
            final text=await _TvEditor.of(widget.s).askFor(context,widget.s,ClientWords.of(context,'直播间链接'),
                ClientWords.of(context,'粘贴网址或分享文本'),initial:field.text,limit:16384);
            if(!mounted || text==null) return;
            setState(() { field.text=text; error=null; });
            if(text.isNotEmpty) confirm.requestFocus();
          },icon:Icons.link,value:field.text.isEmpty?'输入或粘贴':'已填写，按确认键编辑')),
          if(error!=null) Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        ] else TextField(controller:field,minLines:1,maxLines:4,maxLength:16384,enabled:!busy,
          decoration:InputDecoration(labelText:ClientWords.of(context,'直播间链接'),hintText:ClientWords.of(context,'粘贴网址或分享文本'),
              errorText:error,counterText:'',border:const OutlineInputBorder()),
          keyboardType:TextInputType.multiline,onChanged:(_) { if(error!=null)setState(()=>error=null); }),
        const SizedBox(height:12),
        OutlinedButton.icon(autofocus:widget.s.televisionLayout,icon:const Icon(Icons.qr_code),
          onPressed:busy?null:_receive,label:const AstraText('手机输入')),
        const SizedBox(height:8),
        FilledButton(focusNode:confirm,onPressed:busy?null:_submit,
          child:Text(busy?'正在识别…':widget.queue || widget.plan?'预览房间':widget.slot==null?'打开链接':'识别并添加')),
        if (!widget.queue && !widget.plan && widget.slot==null)
          TextButton.icon(onPressed:busy?null:()=>_submit(schedule:true),
              icon:const Icon(Icons.alarm),label:const Text('为这个直播间安排观看')),
      ])),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const AstraText('取消'))],
  );
}
