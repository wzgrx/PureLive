part of '../astra_presentation.dart';

enum _WallSequence {
  ordered('按列表顺序'), reverse('倒序'), shuffled('随机播放');
  const _WallSequence(this.label);
  final String label;
}

typedef _SlotRule=({String group,_WallSequence order});

extension _WallRotation on _WallState {
  Future<List<Room>> _sourceRooms(String name,{String? source}) async {
    switch(name) {
      case '热门':
        final provider=s.catalog.lookup(source??filter??'bilibili',Capability.directory);
        final list=await provider.browse();
        if(!mounted) return const [];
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

  Future<void> _failureOptions() async {
    for(final control in _advances.values) { control.reset(); }
    await _autoSettings(context,s);
    if(!mounted) return;
    group('轮播列表',RoomQueue(store).read());
    _observe();
    setState(() {});
  }

  Future<void> _editRotation() async {
    if(!mounted || ModalRoute.of(context)?.isCurrent!=true) return;
    final fallback=(group:currentGroup,order:store.preference('roomRotationOrder')=='shuffled'
        ?_WallSequence.shuffled:_WallSequence.ordered);
    final draft={for(final rule in _rotationRules.entries) if(rule.key<selection.count) rule.key:rule.value};
    if(draft.isEmpty) draft[selection.active]=fallback;
    var interval=period;
    final times={15,30,60,120,300,600,1800,3600,period}.toList()..sort();
    final sources=groups.keys.toList();
    final count=selection.count;
    final loaded=<String,List<Room>>{};
    bool busy=false;
    String? error;
    final apply=await _roomSheet<bool>(context,StatefulBuilder(builder:(ctx,draw) {
      final visibleSlots=draft.keys.where((i)=>i<count).toList();
      Future<void> save() async {
        if(busy) return;
        if(visibleSlots.isEmpty) { draw(()=>error='请至少选择一个可见画面'); return; }
        draw(() { busy=true; error=null; });
        loaded.clear();
        try {
          for(final source in visibleSlots.map((i)=>draft[i]!.group).toSet()) {
            final list=await _sourceRooms(source).timeout(const Duration(seconds:12));
            if(!mounted || !ctx.mounted || ModalRoute.of(ctx)?.isCurrent!=true) return;
            if(!list.any((room)=>room.status!=Broadcast.offline)) {
              draw(()=>error=source+' 暂无可用直播间，请更换来源');
              return;
            }
            loaded[source]=list;
          }
          if(ctx.mounted && mounted && ModalRoute.of(ctx)?.isCurrent==true) Navigator.pop(ctx,true);
        } catch (_) {
          if(ctx.mounted) draw(()=>error='读取轮播来源失败，请重试');
        } finally {
          if(ctx.mounted) draw(()=>busy=false);
        }
      }
      Widget setting(String title,String value,List<String> options,int selected,ValueChanged<int> pick,
          {bool first=false})=>_systemLine(_tv,title,() async {
        final n=await _systemChoice(ctx,_tv,title,options,selected:selected);
        if(ctx.mounted && n!=null) draw(() { error=null; pick(n); });
      },first:first,value:value);
      final ink=_tv?_tvInk:Theme.of(ctx).colorScheme.onSurface;
      return ColoredBox(color:_tv?_tvPanel:Theme.of(ctx).colorScheme.surface,
        child:SingleChildScrollView(padding:const EdgeInsets.all(16),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('定时轮播',style:TextStyle(color:ink,fontSize:22,fontWeight:FontWeight.bold)),
          if(busy) ...[
            const SizedBox(height:12),const LinearProgressIndicator(),
            Text('正在读取轮播来源…',style:TextStyle(color:ink)),
          ] else ...[
            if(error!=null) Text(error!,style:TextStyle(color:_tv?Colors.orangeAccent:Theme.of(ctx).colorScheme.error)),
            setting('轮播间隔','$interval 秒',[for(final n in times) '$n 秒'],
                times.indexOf(interval),(n)=>interval=times[n],first:true),
            for(int slot=0;slot<count;slot++) ...[
              _systemLine(_tv,'画面 '+(slot+1).toString()+' 参与轮播',()=>draw(() {
                if(draft.remove(slot)==null) draft[slot]=fallback;
                error=null;
              }),toggle:draft.containsKey(slot)),
              if(draft[slot] case final rule?) ...[
                setting('轮播来源',rule.group,sources,sources.indexOf(rule.group),
                    (i)=>draft[slot]=(group:sources[i],order:rule.order)),
                setting('轮播顺序',rule.order.label,[
                  for(final order in _WallSequence.values) order.label,
                ],rule.order.index,(i)=>draft[slot]=(group:rule.group,order:_WallSequence.values[i])),
              ],
            ],
            _systemLine(_tv,rotating?'应用轮播设置':'开始轮播',save,icon:Icons.play_arrow),
            if(rotating) _systemLine(_tv,'停止轮播',()=>Navigator.pop(ctx,false),icon:Icons.stop),
          ],
          _systemLine(_tv,'取消',()=>Navigator.pop(ctx),icon:Icons.close),
        ])));
    }),label:'取消轮播设置');
    if(!mounted || apply==null) return;
    if(apply) {
      try {
        store.setPreference('wallPeriod',interval);
      } catch (_) {
        notice(context,'轮播间隔保存失败，已保留原设置');
        return;
      }
      for(final entry in loaded.entries) { group(entry.key,entry.value); }
      _rotationRules..clear()..addAll(draft);
      period=interval;
    }
    setState(()=>rotating=apply);
    configureRotation();
    _observe();
  }

  void configureRotation() {
    rotation?.cancel();
    if(!rotating) return;
    rotation=Timer.periodic(Duration(seconds:period),(_) {
      if(!mounted || _inMenu || ModalRoute.of(context)?.isCurrent!=true) return;
      var next=selection;
      final occupied={for(final key in selection.slots.whereType<String>()) rooms[key]?.chatRoom};
      for(final entry in _rotationRules.entries) {
        final slot=entry.key;
        if(slot>=next.count) continue;
        final current=next.slots[slot];
        if(current!=null && mixer[current]?.stage==Stage.paused) continue;
        final rule=entry.value;
        final candidates=groups[rule.group]??const <String>[];
        final count=candidates.length;
        if(count==0) continue;
        final reverse=rule.order==_WallSequence.reverse;
        final shuffled=rule.order==_WallSequence.shuffled;
        final order=shuffled?([...candidates]..shuffle()):candidates;
        final index=current==null?-1:order.indexOf(current);
        final start=shuffled?0:index<0?(reverse?count-1:0):index+(reverse?-1:1);
        for(int step=0;step<count;step++) {
          final id=order[(start+(reverse?-step:step))%count];
          final candidate=rooms[id];
          if(candidate==null || candidate.status==Broadcast.offline ||
              occupied.contains(candidate.chatRoom) || next.slots.contains(id)) continue;
          occupied.add(candidate.chatRoom);
          if(current!=null) mixer.setLevel(id,mixer.level(current));
          next=next.copy(active:slot).replace(id);
          break;
        }
      }
      if(identical(next,selection)) return;
      if(visible.isEmpty && !RoomAudio(store).silent) {
        final first=next.slots.take(next.count).toList().indexWhere((key)=>key!=null);
        if(first>=0) next=next.copy(sound:first);
      }
      setState(()=>selection=next.copy(active:selection.active));
      sync();
    });
  }
}
