part of '../astra_presentation.dart';

extension _RemotePage on _ClientState {
  _LiveFinderState? get _searching {
    final s = _remoteQuery.currentState;
    return s != null && ModalRoute.of(s.context)?.isCurrent == true ? s : null;
  }

  Future<ResumeAfterMirror?> _pauseForMirror() async {
    final player=playback.currentState;
    if (player==null || !player.mounted || player.leaving || player._finished ||
        player.session.stage!=Stage.playing) return null;
    final generation=player.remoteGeneration;
    final decoder=player.session.active;
    bool stillHere()=>mounted && player.mounted && !player.leaving &&
        player.remoteGeneration==generation && identical(player.session.active,decoder) &&
        identical(playback.currentState,player);
    await player.session.toggle();
    if (!stillHere() || player.session.stage!=Stage.paused) return null;
    return () async {
      if (stillHere() && player.session.stage==Stage.paused &&
          WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed) await player.session.toggle();
    };
  }

  (String,Json)? _currentControls() {
    final controls=_focusedControls();
    if(controls==null) return null;
    // Queued actions targeting the same Flutter page before the native
    // dialog opened must not survive after it is dismissed.
    return (controls.$1+'-'+_TvEditor.of(s).revision.toString(),controls.$2);
  }

  (String,Json)? _focusedControls() {
    if (!mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed || occupied) return null;
    final nav = navigator.currentState;
    if (nav == null) return null;
    final p = playback.currentState;
    final q = _searching;
    final editor=_TvEditor.of(s);
    if(editor.active) {
      final id=editor.field;
      if(id==null) return null;
      return ('tv-input-'+id.toString(),<String,Object?>{
        'title':'电视搜索输入','commands':_TvEditor.buttons,'inputId':id,
      });
    }
    const navigation = ['up','down','left','right','ok','back','home'];
    if (p != null) {
      if (!p.mounted || ModalRoute.of(p.context)?.isCurrent != true || p.floating || p.locked || p.leaving) return null;
      final r = p.room;
      final public = !const {'file','direct'}.contains(r.id.source);
      return ('player-' + identityHashCode(p).toString() + '-' + p.remoteGeneration.toString(),<String,Object?>{
        'nick':public ? r.name : '本地播放','title':public ? r.title : '',
        'platform':r.id.source,'paused':p._finished || p.session.stage == Stage.paused,
        'volume':p.muted ? 0.0 : (p.volume/100).clamp(0,1),
        'commands':[...navigation,'play','pause','refresh','fullscreen','danmaku','volume','mute','previous','next',
          if (public) ...p._mediaRequests()],
        if ((public && s.recorder.owner && !p.seekable ? s.recorder[r.id] : null) case final RecordTask task)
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
        return ('music-'+identityHashCode(screen).toString(),<String,Object?>{
          'title':'正在播放','paused':!screen.player.playing,
          'commands':[...navigation,...transport,'menu'],
        });
      }
      if (nav.canPop() || ModalRoute.of(media.context)?.isCurrent!=true) return null;
      return ('media-'+tab.toString()+'-'+identityHashCode(media.folder).toString(),<String,Object?>{
        'title':media.widget.pane.title,'commands':[...navigation,'refresh','menu',if (media.music) ...transport],
        if (media.music) 'paused':media.deck?.playing!=true,
        if (media._typing && media.input.hasFocus) 'inputId':identityHashCode(media.input),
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
    if (view == null || !valid() || _TvEditor.of(s).active) return false;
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
      if(input.contains('://') || s.extractLinks(input).isNotEmpty) return false;
      return editor.insert(id,input);
    }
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
    if (const {'saveFrame','recordLive','stopLive'}.contains(action)) {
      final room=playback.currentState;
      if (room==null || !room._mediaRequests().contains(action)) return false;
      return room._confirmMediaRequest(action,valid);
    }
    final p = playback.currentState;
    final focus = FocusManager.instance.primaryFocus;
    final media=_mediaPane.currentState;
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
        if (screen.remote(action)) return true;
      } else if (navigator.currentState?.canPop()==false) {
        final rail=_tvPlan.shown.where((pane)=>_tvRail[pane.id].hasFocus).firstOrNull;
        if (rail!=null && (action=='right' || action=='ok')) {
          _intoPage(rail.id);
          return true;
        }
        if (media.remote(action)) return true;
      }
    }
    final direction = const {
      'up':TraversalDirection.up,'down':TraversalDirection.down,
      'left':TraversalDirection.left,'right':TraversalDirection.right,
    }[action];
    if (direction != null) {
      if (p != null && p.seekable && p._cinemaFocus.hasPrimaryFocus) {
        if (direction == TraversalDirection.up && p._offersParts) {
          unawaited(p._selectEpisode());
          return true;
        }
        if (direction == TraversalDirection.down) {
          p._reveal();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (p.mounted) p.timeline.currentState?.focusActions();
          });
          return true;
        }
      }
      if (p != null && !p.controls) {
        p._reveal();
        return true;
      }
      if (p != null && p.seekable && p._cinemaFocus.hasPrimaryFocus &&
          {TraversalDirection.left,TraversalDirection.right}.contains(direction)) {
        p.timeline.currentState?.jump(direction == TraversalDirection.left ? -10 : 10);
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
    if (!recorder.owner || seekable || session.room?.id!=room.id ||
        session.room?.finitePlayback==true) return;
    final task=recorder[room.id];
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
    final previous=recorder[id];
    final startTime=previous?.started;
    final navigator=Navigator.of(context);
    final route=ModalRoute.of(context);
    final frame=action=='saveFrame';
    final start=action=='recordLive';
    final title=frame?'保存当前视频帧':start?'开始录制直播':'停止当前录制';
    bool current()=>mounted && valid() && room.id==id && stamp==remoteGeneration &&
        WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed &&
        identical(session.active,owner) && _mediaRequests().contains(action) &&
        (frame || (identical(previous,recorder[id]) && previous?.started==startTime));
    if (!current() || route?.isCurrent!=true) return false;

    // While this route is on top no remote navigation or activation is
    // advertised. Confirmation always comes from the receiving device.
    final prompt=DialogRoute<bool>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:Text('遥控请求 · '+title),
      content:Text(room.name+'\n'+(frame?'只保存视频画面，文件留在这台设备上。':
        start?'保存当前直播流，不包含其他应用画面。可在录制中心停止。':
        '停止本场录制或排队，已保存的文件会保留。')+'\n请在 12 秒内确认。'),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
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
      if (await navigator.push(prompt)!=true || deadline.elapsedMilliseconds>=12000 ||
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

  Future<bool> handleControl(String action,double? amount) async {
    if (!mounted || leaving || locked || floating) return false;
    switch (action) {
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
        if (action == 'volume' && amount == null) return false;
        changeRemoteVolume(amount,action == 'mute');
        await applyVolume();
        return true;
      case 'previous':
      case 'next':
        final r = room;
        final store = widget.s.library;
        final queue = RoomQueue(store).read();
        final items = r.id.source == 'replay' ? _loadedParts :
            r.id.source == 'iptv' ? widget.s.guide.channels :
            _activeGroup??(queue.any((v) => v.id == r.id) ? queue :
                store.favorites.where(RoomQueue.eligible).toList());
        if (items.isEmpty) return false;
        final pos = items.indexWhere((v) => v.id == r.id);
        final forward = action == 'next';
        final next = items[pos < 0 ? (forward ? 0 : items.length - 1) :
          (pos + (forward ? 1 : -1)) % items.length];
        if (next.id == r.id) return false;
        unawaited(switchTo(next));
        return true;
      default:
        return false;
    }
  }
}

Future<Room?> _enterLink(BuildContext context,Services s,{int? slot,bool queue=false}) =>
    showDialog<Room>(context:context,builder:(_)=>_LinkDialog(s,slot,queue));

class _LinkDialog extends StatefulWidget {
  const _LinkDialog(this.s,this.slot,this.queue);
  final bool queue;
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

  Future<void> _submit() async {
    if(busy) return;
    final value=field.text.trim();
    if(value.isEmpty) { setState(()=>error='请先输入直播间链接或分享内容'); return; }
    setState(() { busy=true; error=null; });
    try {
      final choices=_roomInputs(widget.s,value);
      final selected=choices.length>1?await _selectInput(context,widget.s,choices):choices.firstOrNull??value;
      if(!mounted || value!=field.text.trim() || selected==null) return;
      final resolved=await widget.s.catalog.locate(selected).timeout(const Duration(seconds:12));
      if (!mounted || value!=field.text.trim()) return;
      if (resolved==null || resolved.id.source=='file') {
        setState(()=>error='未识别该链接，请检查后重新输入');
        return;
      }
      if(RoomShare.decode(selected)!=null && !widget.queue &&
          !await _confirmCode(context,widget.s,resolved)) return;
      if(mounted && value==field.text.trim()) Navigator.pop(context,resolved);
    } catch (_) {
      if (mounted) setState(()=>error='读取直播间失败，请检查链接或网络');
    } finally { if(mounted) setState(()=>busy=false); }
  }

  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.queue?'添加到轮播列表':widget.slot==null?'链接播放':'为画面 '+(widget.slot!+1).toString()+' 添加直播间'),
    scrollable:true,
    content:SizedBox(width:480,child:Column(mainAxisSize:MainAxisSize.min,
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('支持直播间网址或完整分享内容。'),
        const SizedBox(height:14),
        if(widget.s.televisionLayout) ...[
          ColoredBox(color:_tvPanel,child:_TvRow('直播间链接',() async {
            if(busy) return;
            final text=await _TvEditor.of(widget.s).askFor(context,widget.s,'直播间链接',
                '请输入网址或分享文本',initial:field.text,limit:16384);
            if(!mounted || text==null) return;
            setState(() { field.text=text; error=null; });
            if(text.isNotEmpty) confirm.requestFocus();
          },icon:Icons.link,value:field.text.isEmpty?'输入或粘贴':'已填写，按确认键编辑')),
          if(error!=null) Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        ] else TextField(controller:field,minLines:1,maxLines:4,maxLength:16384,enabled:!busy,
          decoration:InputDecoration(labelText:'直播间链接',hintText:'粘贴网址或分享文本',
              errorText:error,counterText:'',border:const OutlineInputBorder()),
          keyboardType:TextInputType.multiline,onChanged:(_) { if(error!=null)setState(()=>error=null); }),
        const SizedBox(height:12),
        OutlinedButton.icon(autofocus:widget.s.televisionLayout,icon:const Icon(Icons.qr_code),
          onPressed:busy?null:_receive,label:const Text('手机输入')),
        const SizedBox(height:8),
        FilledButton(focusNode:confirm,onPressed:busy?null:_submit,
          child:Text(busy?'正在识别…':widget.queue?'预览房间':widget.slot==null?'打开链接':'识别并添加')),
      ])),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const AstraText('取消'))],
  );
}
