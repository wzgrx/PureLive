part of '../astra_presentation.dart';

extension _WallRotation on _WallState {
  Future<List<Room>> _sourceRooms(String name,{String? source}) async {
    switch(name) {
      case '热门':
        final provider=s.catalog.lookup(source??filter??'bilibili',Capability.directory);
        final revision=s.catalog.profileRevision?.call(provider.id);
        final list=await provider.browse();
        if (!mounted || _closingWall) return const [];
        if (revision!=s.catalog.profileRevision?.call(provider.id)) {
          throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
        }
        return store.preference('showUnplayableInDiscover')==true?list:
            list.where((room)=>room.listingNotice==null).toList();
      case '网络电视':
        await s.guide.ensureChannels();
        return s.guide.channels;
      case '历史记录': return store.history;
      case '轮播列表': return RoomQueue(store).read();
      case '关注': return store.favorites;
      default: return const [];
    }
  }

  String get _rotationKey=>_tv?WallRule.tvKey:WallRule.mobileKey;
  String get _failureKey=>_tv?'tvWallFallback.v1':'wallFallback.v1';

  bool get _wallAuto=>_wallAutoOverride??(store.preference('autoSwitchLiveFollows')==true);
  bool _mayReplace(int slot)=>slot>=0 && slot<selection.count && _wallAuto && !_fixedSlots.contains(slot);
  bool get _wallReady {
    if (!mounted || _closingWall || _outside || _pausedForWindow || _inMenu || _pressed.isNotEmpty ||
        _stoppingWall || _resolvingInput!=null || ModalRoute.isCurrentOf(context)!=true) return false;
    final lifecycle=WidgetsBinding.instance.lifecycleState;
    return lifecycle==null || lifecycle==AppLifecycleState.resumed ||
        s.desktop!=null && lifecycle==AppLifecycleState.inactive;
  }

  // Verify only active live cells. Failed cells already have a bounded
  // retry sequence; an exhausted round must never poll its candidates.
  Future<void> _checkPlayingCells() async {
    if (_checkingWall || !_wallReady || !_wallAuto || _typing()) return;
    final checks=s.catalog.statusChecks;
    final epoch=_rotationEpoch;
    final started=DateTime.now();
    final watching=<RoomId,({int slot,String key,WatchSession owner,Decoder decoder,Room room,AutoAdvance advance})>{};
    for (final (slot,key) in selection.slots.take(selection.count).indexed) {
      if (key==null || !_mayReplace(slot)) continue;
      final owner=mixer[key],advance=_advances[key];
      final room=owner?.room,decoder=owner?.active;
      if (owner==null || advance==null || room==null || decoder==null ||
          owner.stage!=Stage.playing || owner.systemPausing || owner.pausedByWindow || owner.info?.carousel!=null ||
          !RoomQueue.eligible(room) || room.status!=Broadcast.live || room.finitePlayback ||
          room.lookupHint || room.listingNotice!=null || !checks.supports(room)) continue;
      watching[room.id]=(slot:slot,key:key,owner:owner,decoder:decoder,room:room,advance:advance);
    }
    if (watching.isEmpty) return;
    bool current()=>_checkingWall && _rotationEpoch==epoch && _wallReady && !_typing();
    bool wanted(Room room) {
      final cell=watching[room.id];
      return cell!=null && _mayReplace(cell.slot) && selection.slots[cell.slot]==cell.key &&
          identical(mixer[cell.key],cell.owner) && identical(_advances[cell.key],cell.advance) &&
          identical(cell.owner.active,cell.decoder) && identical(cell.owner.room,cell.room) &&
          cell.owner.stage==Stage.playing && !cell.owner.systemPausing && !cell.owner.pausedByWindow;
    }
    _checkingWall=true;
    try {
      await checks.refresh(watching.values.map((cell)=>cell.room),monitor:true,parallel:3,
          current:current,wanted:wanted,result:(input,answer,_,requested) {
            if (answer?.status!=Broadcast.offline || requested==null || requested.isBefore(started) ||
                !current() || !wanted(input)) return;
            final cell=watching[input.id]!;
            cell.advance.confirmOffline(cell.owner,cell.room,answer!);
          });
    } catch (_) {
      // A failed or unavailable status read is not an end-of-stream signal.
    } finally {
      _checkingWall=false;
    }
  }

  void _restoreRotation() {
    _rotationRules.addAll(WallRule.read(store.preference(_rotationKey)));
    final saved=store.preference(_failureKey);
    if (saved is Json) {
      final enabled=saved['enabled'],fixed=saved['fixed'];
      if (enabled is bool) _wallAutoOverride=enabled;
      if (fixed is List) _fixedSlots.addAll(fixed.whereType<int>().where((v)=>v>=0 && v<9));
    }
    // Restore choices only. Timers start when the viewer chooses Start.
  }

  WallList _defaultList()=>switch(currentGroup) {
    '热门'=>(pool:WallPool.popular,argument:filter??'bilibili'),
    '轮播列表'=>(pool:WallPool.queue,argument:''),
    '历史记录'=>(pool:WallPool.history,argument:''),
    '网络电视'=>(pool:WallPool.iptv,argument:''),
    _=>(pool:WallPool.following,argument:''),
  };

  List<Room> _localList(WallList source)=>switch(source.pool) {
    WallPool.following=>store.favorites,
    WallPool.history=>store.history,
    WallPool.tag=>store.favorites.where((r)=>store.tagsFor(r.id).contains(source.argument)).toList(),
    WallPool.queue=>RoomQueue(store).read(),
    WallPool.iptv=>s.guide.channels,
    WallPool.popular=>const [],
  };

  Future<List<Room>> _loadList(WallList source) async {
    if (source.pool==WallPool.popular) return _sourceRooms('热门',source:source.argument);
    if (source.pool==WallPool.iptv) return _sourceRooms('网络电视');
    return _localList(source);
  }

  // Match the public directory's 28-second page deadline, including the
  // same dispatch margin as single-room fallback. Other lists stay short.
  Duration _listTimeout(WallList source,{bool editing=false})=>
      source.pool==WallPool.popular && source.argument=='tiktok'
          ?const Duration(seconds:32):Duration(seconds:editing?10:6);

  // The same room can be rendered in a different grid position. Copy the
  // old volume for each slot before changing keys. Chat stays indexed by slot.
  void _applyTurn(Map<int,Room> moves,{VoidCallback? transfer}) {
    if (moves.isEmpty || !_wallReady) return;
    final before=selection;
    final slots=[...before.slots];
    final levels=<int,double>{};
    final previousMuted=_mutedRoom;
    for (final entry in moves.entries) {
      final i=entry.key;
      if (i<0 || i>=before.count) return;
      final old=slots[i];
      if (old!=null) {
        levels[i]=mixer.level(old);
      }
      slots[i]=entry.value.id.key;
    }
    final unique=<RoomId>{};
    final identities=<String>{};
    for (final (i,id) in slots.indexed) {
      if (id==null) continue;
      final room=mixer[id]?.room??moves[i]??rooms[id];
      if (room==null || !identities.add(id) || !unique.add(room.chatRoom)) return;
    }
    var audio=before.sound;
    if (visible.isEmpty && !RoomAudio(store).silent) audio=slots.take(before.count).toList().indexWhere((id)=>id!=null);
    for (final entry in moves.entries) {
      final i=entry.key,id=entry.value.id.key;
      if (before.slots[i]!=id) _recordRevisions[i]=(_recordRevisions[i]??0)+1;
      rooms[id]=entry.value;
      if (before.slots[i]!=null && before.slots[i]==previousMuted) _mutedRoom=id;
      if (levels[i] case final level?) mixer.setLevel(id,level);
    }
    transfer?.call();
    _updateView(()=>selection=before.copy(slots:slots,sound:audio));
    sync();
  }

  bool _eligibleForTurn(int slot) {
    if (slot>=selection.count || _rotationRules[slot]?.enabled!=true) return false;
    final key=selection.slots[slot];
    if (key==null) return true;
    final session=mixer[key];
    if (session==null || session.systemPausing || session.pausedByWindow) return false;
    if (session.stage==Stage.playing) return session.active!=null;
    if (session.stage!=Stage.failed) return false;
    // Let the failed cell retry and finish its own fallback search first.
    final owner=session.room;
    return !_mayReplace(slot) || owner==null || !RoomQueue.eligible(owner) ||
        !AutoAdvance.recoverable(session) || _advances[key]?.handlingFailure!=true;
  }

  void configureRotation() {
    rotation?.cancel();
    rotation=null;
    _rotationEpoch++;
    if (!rotating) return;
    rotation=Timer.periodic(Duration(seconds:period),(_)=>unawaited(_turn()));
  }

  Future<void> _turn() async {
    if (!rotating || _checkingTurn || !_wallReady || _typing()) return;
    try {
      await _resolveTurn();
    } catch (_) {
      if (_wallReady && rotating) _reportTurnError();
    }
  }

  Future<void> _resolveTurn() async {
    // A tag can be renamed while this wall is open. Refresh the saved
    // references before each turn, and reject edits made during probes.
    final saved=WallRule.read(store.preference(_rotationKey));
    _rotationRules..clear()..addAll(saved);
    if (!saved.values.any((rule)=>rule.enabled)) {
      _updateView(()=>rotating=false);
      configureRotation();
      return;
    }
    final before=selection;
    final ticket=_rotationEpoch;
    final cells=<int,Room?>{
      for (int slot=0;slot<before.count;slot++)
        if (_eligibleForTurn(slot)) slot:mixer[before.slots[slot]??'']?.room??rooms[before.slots[slot]],
    };
    if (cells.isEmpty) return;
    final owners={for (final i in cells.keys) i:mixer[before.slots[i]??'']};
    final stages={for (final i in cells.keys) i:owners[i]?.stage};
    final decoders={for (final i in cells.keys) i:owners[i]?.active};
    final observed={for (final i in cells.keys) i:owners[i]?.room};
    bool active()=>mounted && !_closingWall && rotating && ticket==_rotationEpoch &&
        identical(selection,before) && _wallReady && !_typing();
    bool unchanged()=>active() && cells.keys.every((i)=>_eligibleForTurn(i) &&
        identical(owners[i],mixer[before.slots[i]??'']) && stages[i]==owners[i]?.stage &&
        identical(observed[i],owners[i]?.room) && identical(decoders[i],owners[i]?.active));
    _checkingTurn=true;
    try {
      final pool={for (final i in cells.keys) i:_rotationRules[i]!.source};
      final folders=<WallList,List<Room>>{};
      await Future.wait([
        for (final source in pool.values.toSet()) () async {
          try {
            folders[source]=await _loadList(source).timeout(_listTimeout(source));
          } catch (_) {
            folders[source]=const [];
          }
        }(),
      ]);
      if (!unchanged()) return;
      final fixed=<RoomId>{};
      final fixedKeys=<String>{};
      final playing=<RoomId,Room>{};
      for (final (slot,id) in before.slots.indexed) {
        if (id==null) continue;
        final old=mixer[id]?.room??rooms[id];
        if (old==null) return;
        if (!cells.containsKey(slot)) {
          fixed.add(old.chatRoom);
          fixedKeys.add(id);
          fixedKeys.add(old.id.key);
        } else if (stages[slot]==Stage.playing && old.status!=Broadcast.replay &&
            old.status!=Broadcast.offline && !old.lookupHint && !old.finitePlayback &&
            old.listingNotice==null && old.id.key==id) {
          playing[old.chatRoom]=old;
        } else {
          fixed.add(old.chatRoom);
          fixedKeys.add(id);
          fixedKeys.add(old.id.key);
        }
      }
      final candidates={
        for (final entry in cells.entries) entry.key:WallTurn.order(
            _rotationRules[entry.key]!,folders[pool[entry.key]]??const [],entry.value),
      };
      final turns=await WallTurn.resolve(checks:s.catalog.statusChecks,
        current:cells,candidates:candidates,playing:playing,active:unchanged,
        occupied:(room)=>fixedKeys.contains(room.id.key) || fixed.contains(room.chatRoom),
        stillListed:(slot,room)=>pool[slot]!.pool!=WallPool.tag ||
            store.tagsFor(room.id).contains(pool[slot]!.argument),
        fromDirectory:(slot,room)=>pool[slot]!.pool==WallPool.popular &&
            room.id.source==pool[slot]!.argument,
      );
      if (turns.isEmpty || !unchanged() || _typing()) return;
      final latest=WallRule.read(store.preference(_rotationKey));
      if (cells.keys.any((i)=>latest[i]?.source!=saved[i]?.source ||
          latest[i]?.order!=saved[i]?.order || latest[i]?.enabled!=true)) return;
      // Membership can change in a second window during a status request.
      // Do not partially apply a cycle that depended on a removed member.
      final members=<WallList,Set<RoomId>>{};
      for (final change in turns.entries) {
        final source=pool[change.key]!;
        if (source.pool==WallPool.popular) continue;
        // A queue stores the short ID only. A verified status can supply
        // the canonical chat channel for the first time during this turn.
        final current=members.putIfAbsent(source,()=> <RoomId>{
          for (final member in _localList(source)) ...[member.id,member.chatRoom],
        });
        if (!current.contains(change.value.id) && !current.contains(change.value.chatRoom)) return;
      }
      _applyTurn(turns);
    } on Failure catch (error) {
      if (active() && error.kind!=Problem.cancelled) _reportTurnError();
    } catch (_) {
      if (active()) _reportTurnError();
    } finally {
      _checkingTurn=false;
    }
  }

  void _reportTurnError() {
    if (_turnWarned) return;
    _turnWarned=true;
    notice(context,'本轮换台失败，已保留当前画面');
  }

  String get _failureSummary {
    if (!_wallAuto) return '未开启';
    final count=List.generate(selection.count,(i)=>i).where(_mayReplace).length;
    return '生效画面 $count / ${selection.count}';
  }

  Future<void> _failureOptions() async {
    if (!mounted || _closingWall || ModalRoute.of(context)?.isCurrent!=true) return;
    _rotationEpoch++;
    final count=selection.count;
    final fixed={..._fixedSlots};
    final original=store.preference(_failureKey);
    var enabled=_wallAuto;
    var follow=_wallAutoOverride==null;
    final applied=await _roomSheet<bool>(context,StatefulBuilder(builder:(ctx,draw) {
      final linked=store.preference('autoSwitchLiveFollows')==true;
      final active=follow?linked:enabled;
      return ColoredBox(color:_tv?_tvPanel:Theme.of(ctx).colorScheme.surface,
        child:SingleChildScrollView(padding:const EdgeInsets.all(16),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            AstraText('播放失败自动换台',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold,
                color:_tv?_tvInk:Theme.of(ctx).colorScheme.onSurface)),
            _systemLine(_tv,'多画面自动换台',()=>draw((){
              follow=false;
              enabled=!active;
            }),first:true,toggle:active),
            _systemLine(_tv,'跟随单间自动换台开关',()=>draw((){
              enabled=active;
              follow=!follow;
            }),toggle:follow),
            Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:8),
              child:Text('画面故障后先重试原房间，再按关注和备用来源查找。定时轮播会等待这次处理结束。',
                style:TextStyle(color:_tv?_tvSoft:Theme.of(ctx).colorScheme.onSurfaceVariant))),
            if (active) for (int i=0;i<count;i++)
              _systemLine(_tv,'画面 ${i+1} · 故障时换台',()=>draw((){
                if (!fixed.remove(i)) fixed.add(i);
              }),toggle:!fixed.contains(i),translate:false),
            _systemLine(_tv,'候选来源与优先级',() async {
              await _autoSettings(ctx,s,wall:true);
              if (ctx.mounted) draw((){});
            },value:'与单间共用',icon:AstraIcons.adjust),
            _systemLine(_tv,'应用',()=>Navigator.pop(ctx,true),icon:Icons.check),
            _systemLine(_tv,'取消',()=>Navigator.pop(ctx),icon:Icons.close),
          ])));
    }),label:'关闭自动换台设置');
    if (!mounted) return;
    if (applied==true) {
      try {
        final saved=replacePreferenceGroup(store,{_failureKey:original},{
          _failureKey:<String,Object?>{
            if (!follow) 'enabled':enabled,
            'fixed':fixed.toList()..sort(),
          },
        });
        if (!saved) {
          notice(context,'自动换台设置已更新，请重新打开设置');
          return;
        }
        _wallAutoOverride=follow?null:enabled;
        _fixedSlots..clear()..addAll(fixed);
      } catch (_) {
        notice(context,'自动换台设置保存失败，已保留原设置');
        return;
      }
    }
    // _observe disposes locked slots and enables new ones. Unchanged
    // slots retain their attempt history after the dialog is dismissed.
    group('轮播列表',RoomQueue(store).read());
    _observe();
    _updateView(() {});
  }

  Future<void> _editRotation() async {
    if (!mounted || _closingWall || ModalRoute.of(context)?.isCurrent!=true) return;
    _rotationEpoch++;
    final original=store.preference(_rotationKey);
    final previousPeriod=store.preference('wallPeriod');
    final fallback=WallRule(_defaultList(),store.preference('roomRotationOrder')=='shuffled'
        ?WallOrder.shuffled:WallOrder.ordered);
    final draft=WallRule.read(original);
    final count=selection.count;
    if (!draft.keys.any((i)=>i<count)) draft[selection.active]=fallback;
    var interval=period;
    final times={15,30,60,120,300,600,1800,3600,period}.toList()..sort();
    final tags={
      ...TagDirectory.read(store.preference(TagDirectory.key)).keys,
      for (final room in store.favorites) ...store.tagsFor(room.id),
    }.toList()..sort();
    final sources=<WallList,String>{
      (pool:WallPool.following,argument:''):'关注',
      (pool:WallPool.queue,argument:''):'轮播列表',
      (pool:WallPool.history,argument:''):'历史记录',
      (pool:WallPool.iptv,argument:''):'网络电视',
      for (final tag in tags) (pool:WallPool.tag,argument:tag):'标签 · $tag',
      for (final site in s.catalog.all)
        if (site.capabilities.contains(Capability.directory) && site.id!='iptv')
          (pool:WallPool.popular,argument:site.id):'热门 · ${site.title}',
    };
    final pools=sources.keys.toList(growable:false);
    const orders=['按列表顺序','倒序','随机播放'];
    bool busy=false;
    String? error;
    final apply=await _roomSheet<bool>(context,StatefulBuilder(builder:(ctx,draw) {
      Future<void> save() async {
        if (busy) return;
        final ticket=_rotationEpoch;
        final before=selection;
        final visibleSlots=draft.entries.where((e)=>e.key<count && e.value.enabled);
        if (visibleSlots.isEmpty) {
          draw(()=>error='请至少选择一个可见画面');
          return;
        }
        final lists=visibleSlots.map((e)=>e.value.source).toSet();
        if (!lists.every(sources.containsKey)) {
          draw(()=>error='所选标签或平台已移除，请重新选择来源');
          return;
        }
        draw(() { busy=true;error=null; });
        try {
          // Validate a shared source only once. Never use this opening-time
          // snapshot for a later automatic change.
          await Future.wait([
            for (final source in lists) () async {
              final pool=await _loadList(source).timeout(_listTimeout(source,editing:true));
              if (!pool.any(WallTurn.channel)) {
                throw Failure(Problem.unavailable,'${sources[source]} 暂无可轮播的直播间');
              }
            }(),
          ]);
          if (!mounted || !ctx.mounted || _closingWall || ModalRoute.isCurrentOf(ctx)!=true) return;
          // System Stop and a changed layout supersede an earlier Start.
          if (_rotationEpoch!=ticket || _stoppingWall || !identical(selection,before)) {
            draw(()=>error='记录已变化，请重新确认');
            return;
          }
          Navigator.pop(ctx,true);
        } catch (e) {
          if (ctx.mounted) draw(()=>error=e is Failure?e.description:'读取轮播来源失败，请重试');
        } finally {
          if (ctx.mounted) draw(()=>busy=false);
        }
      }
      Widget setting(String title,String value,List<String> options,int selected,ValueChanged<int> pick,
          {bool first=false})=>_systemLine(_tv,title,() async {
        final n=await _systemChoice(ctx,_tv,title,options,selected:math.max(0,selected));
        if (ctx.mounted && n!=null) draw(() { error=null;pick(n); });
      },first:first,value:value);
      final ink=_tv?_tvInk:Theme.of(ctx).colorScheme.onSurface;
      return ColoredBox(color:_tv?_tvPanel:Theme.of(ctx).colorScheme.surface,
        child:SingleChildScrollView(padding:const EdgeInsets.all(16),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          AstraText('定时轮播',style:TextStyle(color:ink,fontSize:22,fontWeight:FontWeight.bold)),
          if (busy) ...[
            const SizedBox(height:12),const LinearProgressIndicator(),
            Text('正在读取轮播来源…',style:TextStyle(color:ink)),
          ] else ...[
            if (error!=null) Text(error!,style:TextStyle(color:_tv?Colors.orangeAccent:Theme.of(ctx).colorScheme.error)),
            setting('轮播间隔','$interval 秒',[for (final n in times) '$n 秒'],
                times.indexOf(interval),(n)=>interval=times[n],first:true),
            for (int slot=0;slot<count;slot++) ...[
              _systemLine(_tv,'画面 ${slot+1} · 参与轮播',()=>draw((){
                final old=draft[slot];
                draft[slot]=old==null?fallback:old.copy(enabled:!old.enabled);
                error=null;
              }),toggle:draft[slot]?.enabled==true,translate:false),
              if (draft[slot] case final rule? when rule.enabled) ...[
                setting('轮播来源',sources[rule.source]??'来源已移除',
                    sources.values.toList(),pools.indexOf(rule.source),
                    (i)=>draft[slot]=rule.copy(source:pools[i])),
                setting('轮播顺序',orders[rule.order.index],orders,rule.order.index,
                    (i)=>draft[slot]=rule.copy(order:WallOrder.values[i])),
              ],
            ],
            _systemLine(_tv,rotating?'应用轮播设置':'开始轮播',save,icon:AstraIcons.play),
            if (rotating) _systemLine(_tv,'停止轮播',()=>Navigator.pop(ctx,false),icon:Icons.stop),
          ],
          _systemLine(_tv,'取消',()=>Navigator.pop(ctx),icon:Icons.close),
        ])));
    }),label:'取消轮播设置');
    if (!mounted || apply==null) return;
    if (apply) {
      try {
        final saved=replacePreferenceGroup(store,{_rotationKey:original,'wallPeriod':previousPeriod},{
          'wallPeriod':interval,
          _rotationKey:[for (final pair in draft.entries) pair.value.encode(pair.key)],
        });
        if (!saved) {
          notice(context,'轮播设置已更新，请重新打开设置');
          return;
        }
      } catch (_) {
        notice(context,'轮播设置保存失败，已保留原设置');
        return;
      }
      _rotationRules..clear()..addAll(draft);
      period=interval;
    }
    _turnWarned=false;
    _updateView(()=>rotating=apply);
    configureRotation();
    _observe();
  }
}
