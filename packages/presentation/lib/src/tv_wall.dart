part of '../astra_presentation.dart';

enum _WallCommand { tune,link,play,retry,quality,line,options,record,listen,
  promote,clear,full,layout,help }

typedef _WallAction=(_WallCommand,String,IconData);

extension _TvWallTools on _WallState {
  void _returnToGrid() {
    if(!mounted) return;
    setState(()=>_focusRevision++);
    wake();
  }

  Widget _tvFrame(Widget grid) {
    if(selection.full) return grid;
    final layout=_WallEditorState.modes[selection.layout]!;
    final rail=Focus(skipTraversal:true,canRequestFocus:false,onKeyEvent:(_,event) {
      if(event.logicalKey!=LogicalKeyboardKey.arrowLeft) return KeyEventResult.ignored;
      if(event is KeyDownEvent) _returnToGrid();
      return KeyEventResult.handled;
    },child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      _TvRow('画面布局',_tvLayout,value:layout,focus:_tools,icon:Icons.grid_view),
      _TvRow('主辅叠加',()=>_editPlan(overlay:true),icon:Icons.layers_outlined),
      _TvRow('弹幕范围',()=>_commentScope(context),
          value:_onPicture(store)?_scope.label:'已关闭',icon:Icons.chat_bubble_outline),
      _TvRow('全屏',()=>change(selection.copy(full:true)),icon:Icons.fullscreen),
      _TvRow('帮助',_tvHelp,icon:Icons.help_outline),
      _TvRow('定时轮播',_editRotation,value:rotating?'$period 秒':'未开启',icon:Icons.loop),
      _TvRow('播放失败自动换台',_failureOptions,icon:Icons.skip_next),
      _TvRow('声音',_tvSound,value:selection.sound<0?'已静音':mix?'多路声音':
          '画面 '+(selection.sound+1).toString(),icon:Icons.volume_up),
    ])));
    return _TvLayout('多画面',LayoutBuilder(builder:(ctx,box) {
      if(box.maxWidth<480 && box.maxHeight>=320) {
        return Column(children:[Expanded(child:grid),const SizedBox(height:8),
          SizedBox(height:box.maxHeight*.36,child:rail)]);
      }
      final width=(box.maxWidth*.30).clamp(190.0,340.0).toDouble();
      return Row(children:[Expanded(child:grid),const SizedBox(width:12),
        SizedBox(width:math.min(box.maxWidth*.48,width),child:rail)]);
    }));
  }

  Future<void> _tvHelp() async {
    await _systemChoice(context,true,'多画面操作',['知道了'],info:
        '方向键移动，确认打开当前画面的选台和播放操作。向右进入工具栏，向左返回画面。'
        '\n主辅叠加时，上下键依次选择画面，左键回到主画面。'
        '\n全屏时，按方向键唤醒控件，按菜单键打开操作。返回键先关闭菜单，再退出全屏。');
  }

  Future<void> _tvLayout() async {
    final modes=_WallEditorState.modes.keys.where(selection.supports).toList();
    final index=await _systemChoice(context,true,'画面布局',[
      for(final mode in modes) _WallEditorState.modes[mode]!,
    ],selected:modes.indexOf(selection.layout),
      info:'当前设备最多同时播放 '+_limit.toString()+' 个画面。隐藏的房间将暂停播放并保留位置。');
    if(!mounted || index==null) return;
    final next=modes[index];
    if(next==MatrixLayout.overlay) {
      await _editPlan(overlay:true);
    } else {
      change(selection.changeLayout(next));
    }
  }

  Future<void> _tvSound() async {
    final slots=[for(int i=0;i<selection.count;i++) if(selection.slots[i]!=null) i];
    if(slots.isEmpty) { notice(context,'请先添加直播间'); return; }
    final index=await _systemChoice(context,true,'声音来源',[
      '全部静音','同时播放各格声音',
      for(final i in slots) '画面 '+(i+1).toString()+' · '+rooms[selection.slots[i]]!.name,
    ],selected:selection.sound<0?0:mix?1:slots.indexOf(selection.sound)+2);
    if(!mounted || index==null) return;
    if(index==0) { change(selection.copy(sound:-1)); return; }
    final slot=index==1?slots.first:slots[index-2];
    if(slot>=selection.count || selection.slots[slot]==null) return;
    mix=index==1;
    store.setPreference('mixAudio',mix);
    change(selection.copy(sound:slot));
  }

  Future<_WallCommand?> _tvMenu(int slot,Room? room,WatchSession? session) {
    final stage=session?.stage;
    final status=switch(stage) {
      Stage.playing=>'正在播放',Stage.paused=>'已暂停',Stage.failed=>'播放失败',
      _=>room==null?'添加直播间':'正在连接',
    };
    final items=<_WallAction>[
      (_WallCommand.tune,room==null?'选择房间':'更换房间',Icons.live_tv),
      (_WallCommand.link,'链接与手机输入',Icons.add_link),
      if(session!=null)...[
        if(stage==Stage.playing || stage==Stage.paused)
          (_WallCommand.play,stage==Stage.paused?'继续播放':'暂停',
              stage==Stage.paused?Icons.play_arrow:Icons.pause),
        (_WallCommand.retry,'刷新',Icons.refresh),
        if(session.info!=null)...[
          (_WallCommand.quality,'画质',Icons.hd_outlined),
          (_WallCommand.line,'线路',Icons.alt_route),
        ],
      ],
      if(room!=null)...[
        (_WallCommand.options,'画面设置',Icons.tune),
        if(session!=null && s.recorder.owner && room.link?.scheme!='file')
          (_WallCommand.record,'录制',Icons.fiber_manual_record),
        (_WallCommand.listen,'仅收听本格',Icons.volume_up),
        if(slot!=0) (_WallCommand.promote,'与主画面互换',Icons.swap_horiz),
      ],
      (_WallCommand.full,selection.full?'退出全屏':'全屏',Icons.fullscreen),
      (_WallCommand.layout,'画面布局',Icons.grid_view),
      if(room!=null) (_WallCommand.clear,'移除本格',Icons.close),
      (_WallCommand.help,'帮助',Icons.help_outline),
    ];
    return _roomSheet<_WallCommand>(context,Builder(builder:(ctx)=>ColoredBox(color:_tvPanel,
      child:SingleChildScrollView(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('画面 '+(slot+1).toString()+' · '+status,
            style:const TextStyle(color:_tvInk,fontSize:22,fontWeight:FontWeight.bold)),
          if(room!=null) Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis,
              style:const TextStyle(color:_tvSoft,fontSize:17)),
          const SizedBox(height:12),
          for(final entry in items)
            _TvRow(entry.$2,()=>Navigator.pop(ctx,entry.$1),
                icon:entry.$3,autofocus:entry.$1==_WallCommand.tune),
        ])))),width:430,label:'关闭画面操作');
  }

  Future<void> _tvActions() async {
    if(_inMenu || !mounted) return;
    _inMenu=true;
    hide?.cancel();
    final slot=selection.active;
    final key=selected;
    final room=rooms[key];
    final session=key==null?null:mixer[key];
    bool current()=>mounted && selection.active==slot && selected==key &&
        (key==null || session==null || identical(mixer[key],session));
    try {
      final action=await _tvMenu(slot,room,session);
      if(action==null || !current()) return;
      switch(action) {
        case _WallCommand.tune:
        case _WallCommand.link:
          final Room? candidate;
          if(action==_WallCommand.link) {
            candidate=await _enterLink(context,s,slot:slot);
          } else {
            final result=await _chooseSlot(slot);
            candidate=result?.room;
          }
          if(!current() || candidate==null || candidate.id.key==key) return;
          final existing=_findSlot(candidate);
          if(existing>=0) {
            change(selection.copy(active:existing));
            notice(context,'该直播间已在画面 '+(existing+1).toString());
            return;
          }
          final answer=await _systemChoice(context,true,
              '将'+candidate.name+'加入画面 '+(slot+1).toString()+'？',
              ['取消','确认加入'],info:room==null?candidate.title:'将替换当前的 '+room.name);
          if(answer==1 && current()) _tuneSlot(slot,candidate);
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
          if(room!=null && session!=null) await _tvRecord(slot,room,session,current);
        case _WallCommand.listen:
          if(key==null) return;
          store.setPreference('mixAudio',false);
          mix=false;
          change(selection.copy(sound:slot));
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
    final task=s.recorder[room.id];
    final busy=task?.cancellable==true;
    final stopping=task?.phase==RecordPhase.stopping;
    final label=task?.queued==true?'取消排队':busy && task?.running!=true?'取消重试':
        busy?'停止录制':'开始录制';
    final state=task==null?'尚未开始':task.queued?'排队中':_states[task.phase]!;
    final choices=[if(!stopping) label,'录制设置','关闭'];
    final answer=await _systemChoice(context,true,'录制画面 '+(slot+1).toString()+' · '+state,
      choices,info:room.name+' · 只录制当前房间，换台后仍可在录制管理中查看。');
    if(!current() || answer==null) return;
    if(choices[answer]=='录制设置') { await _taskOptions(context,s,room); return; }
    if(choices[answer]!=label) return;
    final latest=s.recorder[room.id];
    if(!identical(task,latest) || busy!=(latest?.cancellable==true) ||
        latest?.phase==RecordPhase.stopping) {
      notice(context,'录制状态已变化，请重新确认');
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
    final title='画面 '+(slot+1).toString()+' · 设置';
    final fit=_crop[key]??fill;
    final chat=_onPicture(store) && _commentsFor(key);
    final action=await _roomSheet<String>(context,Builder(builder:(ctx) {
      void pick(String value)=>Navigator.pop(ctx,value);
      return ColoredBox(color:_tvPanel,child:SingleChildScrollView(padding:const EdgeInsets.all(16),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(title,style:const TextStyle(fontSize:22,color:_tvInk,fontWeight:FontWeight.bold)),
          const SizedBox(height:12),
          _TvRow('显示格号和主播名',()=>pick('labels'),autofocus:true,toggled:labels),
          _TvRow('本格画面比例',()=>pick('fit'),value:_crop[key]==null?'跟随全局':fit?'铺满':'完整'),
          if(supported) _TvRow('本格弹幕',()=>pick('chat'),toggled:chat),
          _TvRow('本格音量',()=>pick('volume'),value:mixer.level(key).round().toString()+'%'),
          _TvRow('主辅叠加',()=>pick('overlay')),
          _TvRow('声音来源',()=>pick('audio')),
        ])));
    }),label:'关闭画面设置');
    if(!current() || action==null) return;
    switch(action) {
      case 'labels':
        store.setPreference('wallLabels',!labels);
        setState(()=>labels=!labels);
      case 'fit':
        final mode=await _systemChoice(context,true,'本格画面比例',['跟随全局','完整显示','铺满画面'],
            selected:_crop[key]==null?0:fit?2:1);
        if(mode==null || !current()) return;
        setState(() { if(mode==0) { _crop.remove(key); } else { _crop[key]=mode==2; } });
      case 'chat':
        if(!_onPicture(store)) { notice(context,'请先在弹幕设置中开启画面弹幕'); return; }
        setState(()=>_setSlotChat(key,!chat));
        _updateComments(visible.toSet());
      case 'volume':
        final levels={for(int i=0;i<=100;i+=5) i,mixer.level(key).round()}.toList()..sort();
        final index=await _systemChoice(context,true,'本格音量',[for(final n in levels) '$n%'],
            selected:levels.indexOf(mixer.level(key).round()));
        if(index==null || !current()) return;
        mixer.setLevel(key,levels[index].toDouble());
        sync();
      case 'overlay':
        await _editPlan(overlay:true);
      case 'audio':
        await _tvSound();
    }
  }

}
