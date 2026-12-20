part of '../astra_presentation.dart';

enum _WallCommand { tune,link,play,retry,quality,line,options,record,listen,
  promote,clear,full,layout,translate,transcript,help }

typedef _WallAction=(_WallCommand,String,IconData);

extension _TvWallTools on _WallState {
  void _returnToGrid() {
    if(!mounted) return;
    _updateView(()=>_focusRevision++);
    wake();
  }

  Widget _tvFrame(Widget grid) {
    if(selection.full) return grid;
    final layout=_WallEditorState.modes[selection.layout]!;
    final rail=Focus(skipTraversal:true,canRequestFocus:false,onKeyEvent:(_,event) {
      if(event.logicalKey!=LogicalKeyboardKey.arrowLeft) return KeyEventResult.ignored;
      if(event is KeyDownEvent && !event.synthesized) _returnToGrid();
      return KeyEventResult.handled;
    },child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      _TvRow('画面布局',_tvLayout,translate:true,value:ClientWords.of(context,layout),focus:_tools,icon:AstraIcons.grid),
      _TvRow('主辅叠加',()=>_editPlan(overlay:true),translate:true,icon:Icons.layers_outlined),
      _TvRow('弹幕范围',()=>_commentScope(context),translate:true,
          value:ClientWords.of(context,_onPicture(store)?_scope.label:'已关闭'),icon:_onPicture(store)?AstraIcons.danActive:AstraIcons.dan),
      _TvRow('弹幕样式',_editWallChat,translate:true,icon:Icons.format_size),
      _TvRow('全屏',()=>change(selection.copy(full:true)),translate:true,icon:AstraIcons.full),
      _TvRow('帮助',_tvHelp,translate:true,icon:Icons.help_outline),
      _TvRow('定时轮播',_editRotation,value:rotating?ClientWords.of(context,'{seconds} 秒',args:{'seconds':period}):
          ClientWords.of(context,'未开启'),icon:rotating?AstraIcons.switchRoomActive:AstraIcons.switchRoom,translate:true),
      _TvRow('播放失败自动换台',_failureOptions,value:_failureSummary,icon:AstraIcons.next,translate:true),
      _TvRow('声音',_tvSound,value:!_hasSound || mix?ClientWords.of(context,_hasSound?'多路声音':'已静音'):
          ClientWords.of(context,'声音 · {index} 号',args:{'index':selection.sound+1}),
          icon:_hasSound?AstraIcons.soundActive:AstraIcons.sound,translate:true),
    ])));
    return _TvLayout('多画面',LayoutBuilder(builder:(ctx,box) {
      if(box.maxWidth<480 && box.maxHeight>=320) {
        return Column(children:[Expanded(child:grid),const SizedBox(height:8),
          SizedBox(height:box.maxHeight*.36,child:rail)]);
      }
      final width=(box.maxWidth*.30).clamp(190.0,340.0).toDouble();
      return Row(children:[Expanded(child:grid),const SizedBox(width:12),
        SizedBox(width:math.min(box.maxWidth*.48,width),child:rail)]);
    }),translate:true);
  }

  Future<void> _tvHelp() async {
    await _systemChoice(context,true,'多画面操作',['知道了'],info:
        '方向键移动，确认打开当前画面的选台和播放操作。向右进入工具栏，向左返回画面。'
        '\n主辅叠加时，上下键依次选择画面，左键回到主画面。'
        '\n全屏时，按方向键唤醒控件，按菜单键打开操作。返回键先关闭菜单，再退出全屏。');
  }

  Future<void> _tvLayout() async {
    final modes=_WallEditorState.modes.keys.where(selection.supports).toList();
    final index=await _systemChoice(context,true,ClientWords.of(context,'画面布局'),[
      for(final mode in modes) ClientWords.of(context,_WallEditorState.modes[mode]!),
    ],selected:modes.indexOf(selection.layout),
      info:'当前设备最多同时播放 '+_limit.toString()+' 个画面。隐藏的房间将暂停播放并保留位置。');
    if(!mounted || index==null) return;
    final next=modes[index];
    if(next==MatrixLayout.overlay || next==MatrixLayout.focus) {
      await _editPlan(overlay:next==MatrixLayout.overlay,focus:next==MatrixLayout.focus);
    } else {
      change(selection.changeLayout(next));
    }
  }

  Future<void> _tvSound() async {
    final before=selection;
    final slots=[for(int i=0;i<before.count;i++) if(before.slots[i]!=null) i];
    if(slots.isEmpty) { notice(context,ClientWords.of(context,'请先添加直播间')); return; }
    final index=await _systemChoice(context,true,ClientWords.of(context,'声音来源'),[
      ClientWords.of(context,'全部静音'),ClientWords.of(context,'同时播放各格声音'),
      for(final i in slots) ClientWords.of(context,'第 {index} 格',args:{'index':i+1})+' · '+
          (mixer[before.slots[i]!]?.room?.name??rooms[before.slots[i]]?.name??ClientWords.of(context,'直播间')),
    ],selected:!_hasSound?0:mix?1:slots.indexOf(selection.sound)+2);
    if(!mounted || _closingWall || index==null || ModalRoute.isCurrentOf(context)!=true) return;
    if(index==0) { change(selection.copy(sound:-1)); return; }
    // Turning mixing on must not unmute a deliberately silenced first
    // cell when another one is already audible.
    final slot=index==1?(slots.contains(before.sound)?before.sound:slots.first):slots[index-2];
    if(slot>=selection.count || selection.slots[slot]!=before.slots[slot]) return;
    if(index==1) {
      if (before.count!=selection.count ||
          !listEquals(before.slots.take(before.count).toList(),selection.slots.take(selection.count).toList())) return;
      final audible=slots.where((i)=>mixer.level(before.slots[i]!)>0).firstOrNull;
      if (audible!=null && mixer.level(before.slots[slot]!)<=0) {
        _chooseAudio(audible,mixed:true);
        return;
      }
    }
    _chooseAudio(slot,mixed:index==1);
  }

  Future<_WallCommand?> _tvMenu(int slot,Room? room,WatchSession? session) {
    final stage=session?.stage;
    final status=switch(stage) {
      Stage.playing=>'正在播放',Stage.paused=>'已暂停',Stage.failed=>'播放失败',
      _=>room==null?'添加直播间':'正在连接',
    };
    final captionSlot = _tr.activeMultiViewLeaseSlot;
    final captionStatus = !_tr.activeListenable.value
        ? ClientWords.of(context, '已关闭')
        : captionSlot == null
            ? ClientWords.of(context, '已暂停')
            : ClientWords.of(context, '译 · {index} 号', args: {'index': captionSlot + 1});
    final items=<_WallAction>[
      (_WallCommand.tune,room==null?'选择房间':'更换房间',AstraIcons.switchRoom),
      (_WallCommand.link,'链接与手机输入',Icons.add_link),
      if(session!=null)...[
        if(stage==Stage.playing || stage==Stage.paused)
          (_WallCommand.play,stage==Stage.paused?'继续播放':'暂停',
              stage==Stage.paused?AstraIcons.play:AstraIcons.playActive),
        (_WallCommand.retry,'刷新',AstraIcons.refresh),
        if(session.info!=null)...[
          (_WallCommand.quality,'画质',AstraIcons.quality),
          (_WallCommand.line,'线路',AstraIcons.line),
        ],
      ],
      if(room!=null)...[
        (_WallCommand.options,'画面设置',AstraIcons.adjust),
        if(session!=null && s.recorder.owner && room.link?.scheme!='file')
          (_WallCommand.record,'录制',AstraIcons.rec),
        (_WallCommand.listen,'仅收听本格',AstraIcons.soundActive),
        (_WallCommand.translate,'实时字幕与翻译',Icons.subtitles_outlined),
        if (_tr.transcriptFor(room.id.key).isNotEmpty)
          (_WallCommand.transcript,'本格字幕记录',Icons.history),
        if(slot!=0) (_WallCommand.promote,'与主画面互换',Icons.swap_horiz),
      ],
      (_WallCommand.full,selection.full?'退出全屏':'全屏',AstraIcons.full),
      (_WallCommand.layout,'画面布局',AstraIcons.grid),
      if(room!=null) (_WallCommand.clear,'移除本格',Icons.close),
      (_WallCommand.help,'帮助',Icons.help_outline),
    ];
    return _roomSheet<_WallCommand>(context,Builder(builder:(ctx)=>ColoredBox(color:_tvPanel,
      child:SingleChildScrollView(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(ClientWords.of(ctx,'第 {index} 格',args:{'index':slot+1})+' · '+ClientWords.of(ctx,status),
            style:const TextStyle(color:_tvInk,fontSize:22,fontWeight:FontWeight.bold)),
          if(room!=null) Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis,
              style:const TextStyle(color:_tvSoft,fontSize:17)),
          const SizedBox(height:12),
          for(final entry in items)
            _TvRow(entry.$2,()=>Navigator.pop(ctx,entry.$1),
                value:entry.$1==_WallCommand.translate?captionStatus:null,
                icon:entry.$3,autofocus:entry.$1==_WallCommand.tune,translate:true),
        ])))),width:430,label:ClientWords.of(context,'关闭画面操作'));
  }

  Future<void> _tvActions() async {
    if(_inMenu || !mounted) return;
    _rotationEpoch++;
    _inMenu=true;
    hide?.cancel();
    final slot=selection.active;
    final request=_searchVersion;
    final captionRevision=_captionRevisions[slot];
    final key=selected;
    final session=key==null?null:mixer[key];
    final room=session?.room??rooms[key];
    final recordCurrent=key!=null && session!=null?_recordBinding(slot,key,session):null;
    bool current()=>mounted && !_closingWall && request==_searchVersion &&
        selection.active==slot && selected==key &&
        (key==null || session==null || identical(mixer[key],session));
    try {
      final action=await _tvMenu(slot,room,session);
      if(action==null || (action==_WallCommand.record?recordCurrent?.call()!=true:!current())) return;
      switch(action) {
        case _WallCommand.tune:
        case _WallCommand.link:
          final before=selection;
          final Room? candidate;
          if(action==_WallCommand.link) {
            candidate=await _enterLink(context,s,slot:slot);
          } else {
            final result=await _chooseSlot(slot);
            candidate=result?.room;
          }
          if(!current() || !identical(selection,before) || candidate==null) return;
          final existing=_findSlot(candidate);
          if(existing>=0) {
            if (_rebind(candidate)) {
              change(selection.copy(active:existing));
              return;
            }
            if (candidate.id.key==key) return;
            change(selection.copy(active:existing));
            notice(context,'该直播间已在画面 '+(existing+1).toString());
            return;
          }
          final answer=await _systemChoice(context,true,
              '将'+candidate.name+'加入画面 '+(slot+1).toString()+'？',
              ['取消','确认加入'],info:room==null?candidate.title:'将替换当前的 '+room.name);
          if(answer==1 && current() && identical(selection,before)) _tuneSlot(slot,candidate);
        case _WallCommand.play:
          if(session!=null && (session.stage==Stage.playing || session.stage==Stage.paused)) {
            await session.toggle();
          }
        case _WallCommand.retry:
          _advances[key]?.reset();
          if(session!=null) await session.retry();
        case _WallCommand.quality:
        case _WallCommand.line:
          if(key!=null && session!=null) {
            await _slotPlayback(slot,key,session,action==_WallCommand.quality);
          }
        case _WallCommand.record:
          if(room!=null && session!=null && recordCurrent!=null) {
            await _tvRecord(slot,room,session,recordCurrent);
          }
        case _WallCommand.listen:
          if(key==null) return;
          _chooseAudio(slot);
        case _WallCommand.translate:
          await _openWallTranslation();
        case _WallCommand.transcript:
          if (room != null && captionRevision == _captionRevisions[slot] &&
              _captionRoom(key)?.id == room.id) {
            await _openWallTranscript(room.id.key);
          }
        case _WallCommand.options:
          if(key!=null && room!=null) await _tvOptions(slot,key,room,current);
        case _WallCommand.promote:
          change(selection.swap(0));
        case _WallCommand.clear:
          final cleared=selection.replace(null);
          final sound=cleared.slots.take(cleared.count).toList().indexWhere((id)=>id!=null);
          change(cleared.copy(sound:selection.sound==slot?sound:cleared.sound,full:selection.full));
        case _WallCommand.full:
          change(selection.copy(full:!selection.full));
        case _WallCommand.layout:
          await _tvLayout();
        case _WallCommand.help:
          await _tvHelp();
      }
    } catch (_) {
      if(mounted) notice(context,'画面操作失败，请重新选择');
    } finally {
      _inMenu=false;
      if(mounted) { _returnToGrid(); _observe(); }
    }
  }

  Future<void> _tvRecord(int slot,Room room,WatchSession session,bool Function() current) async {
    bool sameShow()=>current() && session.stage!=Stage.closing && Recorder.matchesPlayerRoom(room,session.room);
    void changed()=>notice(context,ClientWords.of(context,'录制状态已变化，请重新确认'));
    // Rebinding can keep the slot, channel key and session instance.
    // Bind both the menu selection and its confirmation to the displayed show.
    if (!sameShow()) { changed(); return; }
    final task=_roomTask(s.recorder,room);
    final stamp=task?.controlStamp;
    final busy=task?.cancellable==true;
    final stopping=task?.phase==RecordPhase.stopping;
    final label=task?.queued==true?'取消排队':busy && task?.running!=true?'取消重试':
        busy?'停止录制':'开始录制';
    final state=task==null?'尚未开始':stopping?_savingLabel(s.recorder,task):task.queued?'排队中':_states[task.phase]!;
    const capacity='最大同时录制任务数';
    final choices=[if(!stopping) label,
      if (task?.queued==true && s.recorder.atCapacity) capacity,'录制设置','关闭'];
    final heading=ClientWords.of(context,'录制画面 {index}',args:{'index':slot+1});
    final answer=await _systemChoice(context,true,heading+' · '+ClientWords.of(context,state),
      [for(final key in choices)ClientWords.of(context,key)],
      info:room.name+' · '+ClientWords.of(context,'只录制当前房间，换台后仍可在录制管理中查看。'));
    if(!current() || answer==null) return;
    if(choices[answer]=='关闭') return;
    if(!s.recorder.owner || !sameShow()) { changed(); return; }
    if(choices[answer]==capacity) {
      await _openRecordOptions(context,s,target:'maxTaskCount');
      return;
    }
    if(choices[answer]=='录制设置') {
      bool valid()=>sameShow() && identical(_roomTask(s.recorder,room),task);
      if (!valid()) {changed();return;}
      await _taskOptions(context,s,task?.room??room,current:valid);
      return;
    }
    if(choices[answer]!=label) return;
    final latest=_roomTask(s.recorder,room);
    if(!identical(latest,task) || latest?.controlStamp!=stamp || latest?.phase==RecordPhase.stopping) {
      changed();
      return;
    }
    if(busy && latest!=null) {
      s.recorder.stop(latest);
    } else {
      await _requestRecording(s,room,session);
    }
  }

  Future<void> _tvOptions(int slot,String key,Room room,bool Function() current) async {
    final supported=s.chat.containsKey(room.chatRoom.source);
    final title=ClientWords.of(context,'第 {index} 格',args:{'index':slot+1})+' · '+ClientWords.of(context,'设置');
    final fit=_fitModes[_slotFits[slot]]??'跟随全局';
    final chat=_onPicture(store) && _cellChatEnabled(key);
    final action=await _roomSheet<String>(context,Builder(builder:(ctx) {
      void pick(String value)=>Navigator.pop(ctx,value);
      return ColoredBox(color:_tvPanel,child:SingleChildScrollView(padding:const EdgeInsets.all(16),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(title,style:const TextStyle(fontSize:22,color:_tvInk,fontWeight:FontWeight.bold)),
          const SizedBox(height:12),
          _TvRow('显示格号和主播名',()=>pick('labels'),autofocus:true,toggled:labels,translate:true),
          _TvRow('本格画面比例',()=>pick('fit'),value:ClientWords.of(ctx,fit),translate:true),
          if(supported) _TvRow('本格弹幕',()=>pick('chat'),translate:true,toggled:chat),
          _TvRow('本格音量',()=>pick('volume'),value:mixer.level(key).round().toString()+'%',translate:true),
          _TvRow('主辅叠加',()=>pick('overlay'),translate:true),
          _TvRow('声音来源',()=>pick('audio'),translate:true),
        ])));
    }),label:ClientWords.of(context,'关闭画面设置'));
    if(!current() || action==null) return;
    switch(action) {
      case 'labels':
        store.setPreference('wallLabels',!labels);
        _updateView(()=>labels=!labels);
      case 'fit':
        await _chooseFit(context,slot);
      case 'chat':
        if(!_onPicture(store)) { notice(context,ClientWords.of(context,'请先在弹幕设置中开启画面弹幕')); return; }
        _updateView(()=>_setSlotChat(key,!chat));
        _updateComments(visible.toSet());
        _rememberWall();
      case 'volume':
        final levels={for(int i=0;i<=100;i+=5) i,mixer.level(key).round()}.toList()..sort();
        final index=await _systemChoice(context,true,ClientWords.of(context,'本格音量'),[for(final n in levels) '$n%'],
            selected:levels.indexOf(mixer.level(key).round()));
        if(index==null || !current()) return;
        _updateView(()=>_adjustLevel(key,levels[index].toDouble()));
        _commitLevels();
        sync();
      case 'overlay':
        await _editPlan(overlay:true);
      case 'audio':
        await _tvSound();
    }
  }

}
