part of '../astra_presentation.dart';

extension _SavedWall on _WallState {
  BoxFit _fitFor(int slot)=>_slotFits[slot]??(fill?BoxFit.cover:_savedFit(store));

  Future<void> _chooseFit(BuildContext ctx,int slot) async {
    final key=selection.slots[slot];
    final modes=<BoxFit?>[null,..._fitModes.keys];
    final n=await _systemChoice(ctx,_tv,'画面 '+(slot+1).toString()+' · 本格画面比例',
        ['跟随全局',..._fitModes.values],selected:modes.indexOf(_slotFits[slot]));
    if(!mounted || !ctx.mounted || n==null || slot>=selection.count || selection.slots[slot]!=key) return;
    _updateView(() {
      if(n==0) { _slotFits.remove(slot); } else { _slotFits[slot]=modes[n]!; }
    });
    _sendSelection();
    _rememberWall();
  }

  Json? _loadMemory() {
    try {
      final session=WallLayoutSession(store,tv:_tv);
      final data=WallMemory.normalize(session.memory,tv:_tv);
      _layoutSession=session;
      return data;
    } catch (_) { return null; }
  }

  // A second playback window or an import can commit while this prompt
  // is visible. A late dismiss or debounce must never delete that layout.
  bool _commitWall(Json data)=>_layoutSession?.save(data)==true;

  bool _saveArrangement(ViewingSelection next,WallPlan? plan,{required bool layoutChanged}) {
    try {
      final cells=_wallData(next,plan??_plan,wide:layoutChanged?null:_savedWideLayout);
      if(cells==null || _layoutSession==null) throw const FormatException('缺少布局快照');
      final saved=_layoutSession!.save(cells,layout:layoutChanged?next.layout.name:null,plan:plan?.encode());
      // The immediate edit includes pending changes. A stale window should
      // neither fire its old timer nor silently overwrite the new baseline.
      _memoryWrite?.cancel();
      _memoryWrite=null;
      if(!saved) notice(context,ClientWords.of(context,'多画面记录已更改，请重新打开'));
      return saved;
    } catch (_) {
      notice(context,ClientWords.of(context,'布局保存失败，请检查可用空间'));
      return false;
    }
  }

  void _readCellOptions(Json data) {
    final cells=data['cellOptions'];
    _slotFits.clear();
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
      if(index is int && index>=0 && index<_fitModes.length) _slotFits[slot]=_fitModes.keys.elementAt(index);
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
    for(final (index,raw) in saved.take(9).indexed) {
      if(raw is! Json) continue;
      final room=Room.read(raw);
      if(!unique.add(room.chatRoom)) continue;
      if(index>=_limit || !sources.contains(room.id.source)) {
        // Retain normalized references only. Do not allocate decoders for
        // slots that this device cannot display or sources it lacks.
        _parkedSlots[index]=room;
        continue;
      }
      final known=_knownChannel(room.id.key);
      available[index]=known!=null && WallMemory.reference(known)!=null?known:room;
    }
    // With no eligible slots there is no prompt to abandon. Keep parked
    // rooms even if this device starts an unrelated stream in an empty cell.
    if(available.isEmpty) return;
    _pendingWall=true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if(!mounted || !_pendingWall || ModalRoute.of(context)?.isCurrent!=true) return;
      final answer=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        scrollable:true,title:const AstraText('恢复上次多画面？'),
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(ClientWords.of(ctx,'可恢复 {count} 个直播间，确认后重新获取直播。',args:{'count':available.length})),
          const SizedBox(height:12),
          for(final entry in available.entries)
            Text(ClientWords.of(ctx,'画面 {slot}',args:{'slot':entry.key+1})+' · '+entry.value.name,
                maxLines:1,overflow:TextOverflow.ellipsis),
          if(available.keys.any((slot)=>slot>=selection.count))
            const AstraText('隐藏的画面会在展开布局后播放。'),
          if(_parkedSlots.isNotEmpty)
            const AstraText('本机暂时打不开的直播间会保留原位置。'),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('不恢复')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('恢复')),
        ]));
      if(!mounted || !_pendingWall || visible.isNotEmpty) return;
      // Back or tapping outside leaves the visit available next time.
      if(answer==null) { wake(); return; }
      try {
        if (_layoutSession?.current!=true) {
          notice(context,ClientWords.of(context,'多画面记录已更改，请重新打开'));
          wake();
          return;
        }
      } catch (_) {
        notice(context,ClientWords.of(context,'加载失败'));
        wake();
        return;
      }
      _pendingWall=false;
      if(!answer) {
        _parkedSlots.clear();
        _savedWideLayout=null;
        final cleared=Map<String,Object?>.of(WallMemory.normalize(_wallSnapshot,tv:_tv)??data)
          ..remove('rooms')..remove('active')..remove('sound');
        try {
          if (!_commitWall(cleared)) notice(context,ClientWords.of(context,'保存失败'));
        } catch (_) { notice(context,ClientWords.of(context,'保存失败')); }
        wake();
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
    _updateView(()=>selection=next.copy(active:active,sound:sound));
    sync();
    wake();
  }

  void _rememberWall() {
    if(!_tv && selection.slots.any((key)=>key!=null)) {
      if (_pendingWall) { _parkedSlots.clear(); _savedWideLayout=null; }
      _pendingWall=false;
      final occupied={for(final id in selection.slots) if(rooms[id]!=null) rooms[id]!.chatRoom};
      _parkedSlots.removeWhere((slot,room)=>
          slot<selection.slots.length && selection.slots[slot]!=null || occupied.contains(room.chatRoom));
    }
    _memoryWrite?.cancel();
    _memoryWrite=Timer(const Duration(milliseconds:350),_saveWall);
  }

  Json? _wallData(ViewingSelection next,WallPlan plan,{String? wide}) {
    // After cancelling the dialog, presentation edits still need saving.
    // Keep the old bindings until the first actual assignment replaces them.
    final pending=_pendingWall?WallMemory.normalize(_wallSnapshot,tv:_tv):null;
    if(_pendingWall && pending==null) return null;
    final keys=next.slots;
    final extent=_parkedSlots.keys.fold<int>(keys.length,(n,i)=>i>=n?i+1:n);
    final optionCount=_chatRange==_CommentScope.custom ||
        _slotFits.keys.any((i)=>i>=keys.length) || _mutedChatSlots.any((i)=>i>=keys.length)
        ?9:keys.length;
    return <String,Object?>{
      'fillAvailable':plan.fillAvailable,
      'smallCellsLowQuality':plan.smallCellsLowQuality,
      'cellOptions':[
        for(var i=0;i<optionCount;i++) <String,Object?>{
          if(_slotFits[i]!=null) 'fit':_fitModes.keys.toList().indexOf(_slotFits[i]!),
          if(_mutedChatSlots.contains(i))
            'danmaku':false,
        },
      ],
      if(!_tv)...{
        'layout':wide??next.layout.name,
        if (pending!=null) ...{
          for(final field in const ['rooms','active','sound'])
            if(pending.containsKey(field)) field:pending[field],
        } else if (_parkedSlots.isNotEmpty || keys.any((key)=>key!=null)) ...{
          'rooms':[for(var i=0;i<extent;i++) WallMemory.reference(
              i<keys.length && keys[i]!=null?rooms[keys[i]]:_parkedSlots[i])],
          'active':next.active,'sound':next.sound,
        },
      },
      'danmaku':_wallChatEnabled,'danmakuScope':_chatRange.name,
    };
  }

  void _saveWall() {
    _memoryWrite?.cancel();
    _memoryWrite=null;
    final data=_wallData(selection,_plan,wide:_savedWideLayout);
    if(data==null) return;
    try {
      if (!_commitWall(data)) throw const FormatException('多画面记录保存失败');
    } catch (_) {
      if(mounted && !_warnedMemory && !_closingWall) {
        _warnedMemory=true;
        notice(context,ClientWords.of(context,'多画面记录保存失败'));
      }
    }
  }
}
