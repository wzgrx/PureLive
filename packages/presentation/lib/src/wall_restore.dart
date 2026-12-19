part of '../astra_presentation.dart';

extension _SavedWall on _WallState {
  String get _memoryKey=>_tv?WallMemory.television:WallMemory.session;

  BoxFit _fitFor(int slot)=>_fits[slot]??(fill?BoxFit.cover:_savedFit(store));

  Future<void> _chooseFit(BuildContext ctx,int slot) async {
    final key=selection.slots[slot];
    final modes=<BoxFit?>[null,..._fitModes.keys];
    final n=await _systemChoice(ctx,_tv,'画面 '+(slot+1).toString()+' · 本格画面比例',
        ['跟随全局',..._fitModes.values],selected:modes.indexOf(_fits[slot]));
    if(!mounted || !ctx.mounted || n==null || slot>=selection.count || selection.slots[slot]!=key) return;
    setState(() {
      if(n==0) { _fits.remove(slot); } else { _fits[slot]=modes[n]!; }
    });
    _sendSelection();
    _rememberWall();
  }

  Json? _loadMemory() {
    try {
      return WallMemory.normalize(store.preference(_memoryKey),tv:_tv);
    } catch (_) { return null; }
  }

  void _readCellOptions(Json data) {
    final cells=data['cellOptions'];
    _fits.clear();
    _mutedChatSlots.clear();
    _wallChatEnabled=data['danmaku']==true;
    _chatRange=switch(data['danmakuScope']) {
      'all'=>_CommentScope.all,'audible'=>_CommentScope.audible,
      'custom'=>_CommentScope.custom,_=>_CommentScope.active,
    };
    if(cells is! List) return;
    if (_chatRange==_CommentScope.custom) {
      // Earlier positive lists never opted newly introduced cells in.
      for (int i=cells.length;i<9;i++) { _mutedChatSlots.add(i); }
    }
    // Keep options for slots that only a larger device will display.
    for(final (slot,raw) in cells.take(9).indexed) {
      if(raw is! Json) continue;
      if(raw['danmaku']==false) _mutedChatSlots.add(slot);
      final index=raw['fit'];
      if(index is int && index>=0 && index<_fitModes.length) _fits[slot]=_fitModes.keys.elementAt(index);
    }
  }

  void _offerLastWall(Json data) {
    // Per-cell preferences belong to the wall, even if none of the saved
    // rooms will be reopened or the restore prompt is dismissed.
    _readCellOptions(data);
    final saved=data['rooms'];
    if(_tv || saved is! List || saved.isEmpty) return;
    final sources={for(final site in s.catalog.all)
      if(site.capabilities.contains(Capability.playback)) site.id};
    final available=<int,Room>{};
    final unique=<RoomId>{};
    for(final (index,raw) in saved.take(_limit).indexed) {
      if(raw is! Json) continue;
      final room=Room.read(raw);
      if(!sources.contains(room.id.source) || !unique.add(room.chatRoom)) continue;
      final known=rooms[room.id.key];
      available[index]=known!=null && WallMemory.reference(known)!=null?known:room;
    }
    if(available.isEmpty) return;
    _pendingWall=true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if(!mounted || !_pendingWall || ModalRoute.of(context)?.isCurrent!=true) return;
      final answer=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        scrollable:true,title:const Text('恢复上次多画面？'),
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('上次有 '+available.length.toString()+' 个直播间可恢复，确认后将重新获取直播。'),
          const SizedBox(height:12),
          for(final entry in available.entries)
            Text('画面 '+(entry.key+1).toString()+' · '+entry.value.name,
                maxLines:1,overflow:TextOverflow.ellipsis),
          if(available.keys.any((slot)=>slot>=selection.count))
            const Text('布局外的画面保留位置，展开后才会播放。'),
          if(available.length<saved.whereType<Json>().length)
            const Text('已跳过超出本机容量或缺少播放来源的房间。'),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('不恢复')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('恢复')),
        ]));
      if(!mounted || !_pendingWall || visible.isNotEmpty) return;
      // Back or tapping outside leaves the visit available next time.
      if(answer==null) return;
      _pendingWall=false;
      if(!answer) {
        final cleared=Map<String,Object?>.of(data)
          ..remove('rooms')..remove('active')..remove('sound');
        try { store.setPreference(_memoryKey,cleared); }
        catch (_) { notice(context,'上次多画面记录未清除'); }
        return;
      }
      _resumeLastWall(data,available);
    });
  }

  void _resumeLastWall(Json data,Map<int,Room> available) {
    final slots=List<String?>.filled(_limit,null);
    for(final entry in available.entries) {
      final id=entry.value.id.key;
      rooms[id]=entry.value;
      slots[entry.key]=id;
    }
    var next=selection.copy(slots:slots,sound:-1);
    final highest=available.keys.last;
    if(!available.keys.any((i)=>i<next.count) || highest>=next.count && data['layout']==null) {
      next=next.changeLayout(_limit==2?MatrixLayout.duo:highest<4?MatrixLayout.grid:MatrixLayout.focus,
          railCount:highest>=4?highest+1:null);
    }
    final focusSlot=data['active'],audio=data['sound'];
    final active=focusSlot is int && focusSlot<next.count && available.containsKey(focusSlot)
        ?focusSlot:available.keys.first;
    final sound=RoomAudio(store).silent || audio==-1 ? -1 :
        audio is int && audio<next.count && available.containsKey(audio)?audio:active;
    setState(()=>selection=next.copy(active:active,sound:sound));
    sync();
    wake();
  }

  void _rememberWall() {
    if(!_tv && selection.slots.any((key)=>key!=null)) _pendingWall=false;
    _memoryWrite?.cancel();
    _memoryWrite=Timer(const Duration(milliseconds:350),_saveWall);
  }

  void _saveWall() {
    _memoryWrite?.cancel();
    _memoryWrite=null;
    // After cancelling the dialog, presentation edits still need saving.
    // Keep the old bindings until the first actual assignment replaces them.
    final pending=_pendingWall?_loadMemory():null;
    if(_pendingWall && pending==null) return;
    final keys=selection.slots;
    final optionCount=_chatRange==_CommentScope.custom ||
        _fits.keys.any((i)=>i>=keys.length) || _mutedChatSlots.any((i)=>i>=keys.length)
        ?9:keys.length;
    final data=<String,Object?>{
      'fillAvailable':_plan.fillAvailable,
      'smallCellsLowQuality':_plan.smallCellsLowQuality,
      'cellOptions':[
        for(var i=0;i<optionCount;i++) <String,Object?>{
          if(_fits[i]!=null) 'fit':_fitModes.keys.toList().indexOf(_fits[i]!),
          if(_mutedChatSlots.contains(i))
            'danmaku':false,
        },
      ],
      if(!_tv)...{
        'layout':selection.layout.name,
        if (pending!=null) ...{
          for(final field in const ['rooms','active','sound'])
            if(pending.containsKey(field)) field:pending[field],
        } else if (keys.any((key)=>key!=null)) ...{
          'rooms':[for(final key in keys) WallMemory.reference(rooms[key])],
          'active':selection.active,'sound':selection.sound,
        },
      },
      'danmaku':_wallChatEnabled,'danmakuScope':_chatRange.name,
    };
    try {
      store.setPreference(_memoryKey,data);
    } catch (_) {
      if(mounted && !_warnedMemory && !_closingWall) {
        _warnedMemory=true;
        notice(context,'多画面记录保存失败');
      }
    }
  }
}
