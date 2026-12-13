part of '../astra_presentation.dart';

/// A failed session can finish its backoff while a dialog covers the route.
/// Re-evaluate once on return, without polling behind other screens.
mixin _ResumePlaybackChecks<T extends StatefulWidget> on State<T> {
  bool? _visibleRoute;

  void resumePlaybackChecks();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current=ModalRoute.isCurrentOf(context)==true;
    final returning=current && _visibleRoute==false;
    _visibleRoute=current;
    if(returning) WidgetsBinding.instance.addPostFrameCallback((_) {
      if(mounted && ModalRoute.isCurrentOf(context)==true) resumePlaybackChecks();
    });
  }
}

Future<void> _autoSettings(BuildContext context,Services services) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder:(_) => _AutoSettings(services)));

class _AutoSettings extends StatefulWidget {
  const _AutoSettings(this.s);
  final Services s;
  @override
  State<_AutoSettings> createState() => _AutoSettingsState();
}

class _AutoSettingsState extends State<_AutoSettings> {
  Library get store => widget.s.library;
  Object read(String key) => preferenceRules[key]!.normalize(store.preference(key));
  void save(String key, Object value) => setState(() => store.setPreference(key,value));
  bool get tv=>widget.s.televisionLayout;
  Future<void> fallback() async {
    final areas=_AreaShelf(widget.s).read();
    final entries=<(String,Json)>[
      ('停止换台',{'mode':'stop'}),
      ('独立轮播列表',{'mode':'queue'}),
      for(final area in areas)
        (area.site.title+' · '+area.title,{
          'mode':'category','platform':area.site.id,
          'area':{'platform':area.site.id,'areaId':area.code,'areaName':area.title},
        }),
      for(final site in widget.s.catalog.all)
        if(site.capabilities.contains(Capability.directory) &&
            !const {'iptv','replay','direct'}.contains(site.id))
          (site.title+' · 热门',{'mode':'popular','platform':site.id}),
    ];
    final old=read('autoSwitchFallback') as Json;
    Object? area(Json entry)=>entry['area'] is Json?(entry['area'] as Json)['areaId']:null;
    final index=entries.indexWhere((option)=>option.$2['mode']==old['mode'] &&
        option.$2['platform']==old['platform'] && area(option.$2)==area(old));
    final result=await _systemChoice(context,tv,'没有可用关注时',[
      for(final entry in entries) entry.$1,
    ],selected:index);
    if(mounted && result!=null) save('autoSwitchFallback',entries[result].$2);
  }

  Future<void> _order() async {
    final choice=await _systemChoice(context,tv,'轮播顺序',['按列表顺序','随机顺序'],
        selected:read('roomRotationOrder')=='shuffled'?1:0);
    if(mounted && choice!=null) save('roomRotationOrder',choice==1?'shuffled':'ordered');
  }

  Future<void> _number(String key,String title,int min,int max) async {
    var raw=read(key).toString();
    String? error;
    final result=await showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(
        builder:(ctx,draw) {
      void submit() {
        final value=int.tryParse(raw);
        if(value==null || value<min || value>max) {
          draw(()=>error='请输入 $min 至 $max 的整数');
          return;
        }
        Navigator.pop(ctx,value);
      }
      return AlertDialog(scrollable:true,title:Text(title),
        content:TextFormField(autofocus:true,initialValue:raw,keyboardType:TextInputType.number,
          inputFormatters:[FilteringTextInputFormatter.digitsOnly],maxLength:max.toString().length,
          decoration:InputDecoration(errorText:error,
            labelText:min==0?'0 至 $max，0 表示不限':'每间播放 $min 至 $max 秒'),
          onChanged:(value) { raw=value; if(error!=null) draw(()=>error=null); },
          onFieldSubmitted:(_)=>submit()),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:submit,child:const AstraText('确认')),
        ]);
    }));
    if(mounted && result!=null) save(key,result);
  }

  @override
  Widget build(BuildContext context) {
    final on = read('autoSwitchLiveFollows') == true;
    final limit = read('autoSwitchCandidateLimit') as int;
    final source = read('autoSwitchFallback') as Json;
    final selected = widget.s.catalog.all.where((s) => s.id == source['platform']).firstOrNull;
    final area = source['area'];
    final next = switch (source['mode']) {
      'category' when area is Json && selected != null =>
          selected.title + ' · ' + (area['areaName'] ?? area['areaId']).toString(),
      'popular' when selected != null => selected.title + ' · 热门',
      'queue' => '独立轮播列表',
      _ => '停止换台',
    };
    final all=read('autoSwitchProbeAllFollows')==true;
    final body=ListView(padding:const EdgeInsets.fromLTRB(12,8,12,32),children:[
      _systemLine(tv,'关注列表自动换台',()=>save('autoSwitchLiveFollows',!on),first:true,toggle:on),
      const Padding(padding:EdgeInsets.symmetric(horizontal:16,vertical:6),
        child:Text('下播或恢复失败后先重试原房间两次，再寻找在播关注。')),
      if(on)...[
        _systemLine(tv,'检查全部关注',()=>save('autoSwitchProbeAllFollows',!all),toggle:all),
        const Padding(padding:EdgeInsets.symmetric(horizontal:16,vertical:6),
          child:Text('检查上次未开播或状态未知的主播会增加等待时间。')),
        _systemLine(tv,'每轮检查数量',()=>_number('autoSwitchCandidateLimit','每轮检查上限',0,10000),
          value:limit==0?'不限':'$limit 间'),
        _systemLine(tv,'没有可用关注时',fallback,value:next),
      ],
      if(tv)
        _TvRow('换台偏好',() async {
          if(await _tvSwitchRules(context,widget.s) && mounted) setState(() {});
        },icon:Icons.sort,value:'关注与备用来源')
      else for(final alternate in [false,true])
        _systemLine(tv,alternate?'备用来源优先级':'关注优先级',() async {
          if(await _priorityEditor(context,widget.s,alternate) && mounted) setState((){});
        },icon:Icons.sort,value:'特别关注、标签和关键词'),
      const Divider(),
      _systemLine(tv,'轮播列表',() async {
        await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>_QueueEditor(widget.s)));
        if(mounted) setState(() {});
      },value:RoomQueue(store).read().length.toString()+' 间 · 独立于关注'),
      _systemLine(tv,'轮播顺序',_order,value:read('roomRotationOrder')=='shuffled'?'随机顺序':'按列表顺序'),
      _systemLine(tv,'单间轮播间隔',()=>_number('roomRotationSeconds','每间播放秒数',5,86400),
          value:read('roomRotationSeconds').toString()+' 秒'),
      const Padding(padding:EdgeInsets.all(16),child:Text('在直播间的播放设置中启动或结束轮播。多画面可单独选择每格的来源和顺序。')),
    ]);
    if(tv) return _TvLayout('自动换台与轮播',body);
    return Scaffold(appBar:AppBar(title:const Text('自动换台与轮播')),
        body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:700),child:body)));
  }
}

class _QueueEditor extends StatefulWidget {
  const _QueueEditor(this.s,{this.current,this.candidate,this.rotating=false});
  final Room? current,candidate;
  final bool rotating;
  final Services s;
  @override
  State<_QueueEditor> createState() => _QueueState();
}

class _QueueState extends State<_QueueEditor> {
  late final queue = RoomQueue(widget.s.library);
  late List<Room> items = queue.read();
  void save() {
    try {
      queue.replace(items);
    } catch (_) {
      notice(context,'轮播列表保存失败');
    }
    setState(()=>items=queue.read());
  }

  void _append(Iterable<Room> extra) {
    final latest=queue.read();
    final ids=latest.map((room)=>room.id).toSet();
    final additions=extra.where((r)=>RoomQueue.eligible(r) && ids.add(r.id)).toList();
    if(additions.isEmpty) {
      setState(()=>items=latest);
      notice(context,'所选房间已在轮播列表中');
      return;
    }
    if(latest.length+additions.length>10000) {
      notice(context,'轮播列表最多容纳 10000 个房间，请减少选择');
      return;
    }
    items=[...latest,...additions];
    save();
  }

  void _returnChoice({Room? room,bool rotation=false,bool settings=false}) {
    if(widget.current==null) return;
    Navigator.pop<_RoomPick>(context,(room:room,rotation:rotation,settings:settings));
  }

  Future<void> _scheduleRoom(Room target) async {
    final selected=await _systemChoice(context,true,'定时打开 · '+target.name,
        ['每日定时','倒计时打开','管理观看计划']);
    if(!mounted || selected==null) return;
    if(selected==2) { await _watchPlans(context,widget.s,target); return; }
    final kind=selected==0?AppointmentKind.daily:AppointmentKind.countdown;
    final agenda=widget.s.agenda;
    final key=Appointment(target,kind,0).id;
    final previous=agenda.entries.where((plan)=>plan.id==key).firstOrNull;
    final time=await _planTime(context,kind,kind==AppointmentKind.daily?previous:null);
    if(!mounted || time==null) return;
    final plan=Appointment(target,kind,time);
    final answer=await _systemChoice(context,true,previous==null?'添加观看计划？':'更新已有观看计划？',
        ['取消','保存'],info:target.name+' · '+_planSummary(plan));
    if(!mounted || answer!=1) return;
    try {
      agenda.edit([plan]);
      notice(context,'已保存 · '+_planSummary(plan));
    } on Failure catch(e) {
      notice(context,e.description);
    } catch (_) { notice(context,'观看计划保存失败'); }
  }

  Future<void> _tvQueueItem(Room target) async {
    final index=items.indexWhere((room)=>room.id==target.id);
    if(index<0) return;
    final playing=widget.current!=null;
    final actions=[
      if(playing) '切换直播间',
      if(playing) widget.rotating?'结束轮播':'从此处开始轮播',
      '定时打开',if(index>0) '上移',if(index+1<items.length) '下移','移出队列',
    ];
    final pick=await _systemChoice(context,true,target.name+' · 房间操作',actions);
    if(!mounted || pick==null) return;
    final command=actions[pick];
    switch(command) {
      case '切换直播间': _returnChoice(room:target);
      case '从此处开始轮播': _returnChoice(room:target,rotation:true);
      case '结束轮播': _returnChoice(rotation:true);
      case '定时打开': await _scheduleRoom(target);
      default:
        final current=queue.read();
        final position=current.indexWhere((room)=>room.id==target.id);
        if(position<0) { setState(()=>items=current); return; }
        if(command=='移出队列') {
          final confirm=await _systemChoice(context,true,'将'+target.name+'移出轮播列表？',
              ['取消','移出队列'],info:'关注、历史记录和观看计划将保留。');
          if(!mounted || confirm!=1) return;
        }
        _reorder(target.id,command=='上移'?'up':command=='下移'?'down':'delete');
    }
  }

  void _reorder(RoomId id,String action) {
    final latest=queue.read();
    final index=latest.indexWhere((r)=>r.id==id);
    if(index>=0) {
      final target=action=='up'?index-1:index+1;
      if(action=='delete') {
        latest.removeAt(index);
      } else if(target>=0 && target<latest.length) {
        final entry=latest.removeAt(index);
        latest.insert(target,entry);
      }
    }
    items=latest;
    save();
  }

  Future<void> _addSource() async {
    final n=await _systemChoice(context,true,'添加房间',['从关注批量添加','从历史批量添加','链接与手机输入']);
    if(!mounted || n==null) return;
    if(n==2) {
      final room=await _enterLink(context,widget.s);
      if(!mounted || room==null) return;
      if(!RoomQueue.eligible(room)) { notice(context,'此房间不支持轮播'); return; }
      _append([room]);
      return;
    }
    await _import(n==0?'follows':'history');
  }

  Widget _tvQueue() {
    final current=widget.current;
    final candidate=widget.candidate;
    bool missing(Room room)=>RoomQueue.eligible(room) && !items.any((r)=>r.id==room.id);
    final controls=<Widget>[
      if(current!=null && missing(current))
        _TvRow('添加当前房间',()=>_append([current]),value:current.name,autofocus:true,icon:Icons.add),
      if(candidate!=null && candidate.id!=current?.id && missing(candidate))
        _TvRow('添加选中的房间',()=>_append([candidate]),value:candidate.name,icon:Icons.add),
      _TvRow('批量添加',_addSource,icon:Icons.playlist_add,autofocus:current==null || !missing(current)),
      if(current!=null && (items.isNotEmpty || widget.rotating))
        _TvRow(widget.rotating?'结束轮播':'开始轮播',()=>_returnChoice(rotation:true),icon:Icons.loop),
      if(current!=null && RoomQueue.eligible(current))
        _TvRow('定时打开',()=>_scheduleRoom(current),icon:Icons.schedule),
      if(current!=null)
        _TvRow('自动换台与轮播设置',()=>_returnChoice(settings:true),icon:Icons.tune),
    ];
    final body=ListView.builder(padding:const EdgeInsets.all(12),
        itemCount:controls.length+items.length,itemBuilder:(ctx,i) {
      if(i<controls.length) return controls[i];
      final item=items[i-controls.length];
      final playing=item.id==current?.id;
      return _TvRow(item.name,()=>_tvQueueItem(item),key:ValueKey(item.id.key),
          selected:playing,icon:playing?Icons.equalizer:Icons.live_tv,
          value:_siteTitle(widget.s,item.id.source));
    });
    if(current==null) return _TvLayout('轮播列表',body);
    return ColoredBox(color:_tvPanel,child:Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(18,12,10,2),child:Row(children:[
        Expanded(child:Text('轮播列表 · '+items.length.toString(),
            style:const TextStyle(color:_tvInk,fontSize:22,fontWeight:FontWeight.w700))),
        IconButton(tooltip:'关闭',onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close,color:_tvInk)),
      ])),
      Expanded(child:body),
    ]));
  }

  Future<void> _import(String from) async {
    if (from == 'link') {
      final text = await ask(context,'添加直播间','请输入直播间链接或分享文字');
      if (text == null || !mounted) return;
      try {
        final room = await widget.s.catalog.locate(text);
        if (!mounted) return;
        if (room == null || !RoomQueue.eligible(room)) { notice(context,'未找到可轮播的直播间'); return; }
        _append([room]);
      } catch (_) { if (mounted) notice(context,'链接解析失败'); }
      return;
    }
    final candidates = from == 'follows' ? widget.s.library.favorites : widget.s.library.history;
    final seen = items.map((r) => r.id).toSet();
    final list = candidates.where((r) => RoomQueue.eligible(r) && !seen.contains(r.id)).toList();
    if (list.isEmpty) { notice(context,'没有可加入的直播间'); return; }
    final chosen = <RoomId>{};
    String query = '';
    final confirmed = await showModalBottomSheet<bool>(context:context,isScrollControlled:true,useSafeArea:true,
        showDragHandle:true,builder:(ctx) => StatefulBuilder(builder:(ctx,redraw) {
      final visible = list.where((r) => [r.id.value,r.name,r.title].any((s) => s.toLowerCase().contains(query))).toList();
      return Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(ctx).bottom),
        child:FractionallySizedBox(heightFactor:.85,child:Column(children:[
          Row(children:[
            Expanded(child:TextField(decoration:const InputDecoration(hintText:'搜索主播或房间',prefixIcon:Icon(Icons.search)),
              onChanged:(s) => redraw(() => query=s.trim().toLowerCase()))),
            TextButton(onPressed:() => redraw(() => chosen.addAll(visible.map((r) => r.id))),child:const AstraText('全选')),
          ]),
          Expanded(child:ListView.builder(itemCount:visible.length,itemBuilder:(_,index) {
            final room = visible[index];
            return CheckboxListTile(value:chosen.contains(room.id),title:Text(room.name),
              subtitle:Text(room.id.key),onChanged:(v) => redraw(() {
                if (v == true) { chosen.add(room.id); } else { chosen.remove(room.id); }
              }));
          })),
          FilledButton(onPressed:chosen.isEmpty ? null : () => Navigator.pop(ctx,true),
            child:Text('添加 ' + chosen.length.toString() + ' 间')),
        ])));
    }));
    if (mounted && confirmed == true) {
      _append(list.where((r) => chosen.contains(r.id)));
    }
  }

  @override
  Widget build(BuildContext context) => widget.s.televisionLayout?_tvQueue():Scaffold(
    appBar:AppBar(title:const Text('轮播列表'),actions:[
      PopupMenuButton<String>(tooltip:'添加直播间',icon:const Icon(Icons.add),onSelected:_import,
        itemBuilder:(_) => const [
          PopupMenuItem(value:'follows',child:Text('从关注添加')),
          PopupMenuItem(value:'history',child:Text('从历史添加')),
          PopupMenuItem(value:'link',child:Text('粘贴直播间链接')),
        ]),
    ]),
    body:items.isEmpty ? const Center(child:Text('点右上角添加直播间，或从热门与分区长按卡片添加'))
      : ListView.builder(itemCount:items.length,itemBuilder:(ctx,index) {
        final room = items[index];
        return ListTile(key:ValueKey(room.id.key),title:Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis),
          subtitle:Text(room.id.key),trailing:PopupMenuButton<String>(tooltip:'管理房间',
            onSelected:(action) {
              _reorder(room.id,action);
            },itemBuilder:(_) => [
              if (index > 0) const PopupMenuItem(value:'up',child:AstraText('上移')),
              if (index + 1 < items.length) const PopupMenuItem(value:'down',child:AstraText('下移')),
              const PopupMenuItem(value:'delete',child:Text('从列表移除')),
            ]));
      }),
  );
}
