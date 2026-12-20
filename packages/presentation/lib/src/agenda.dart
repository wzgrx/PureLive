part of '../astra_presentation.dart';

Future<void> _watchPlans(BuildContext context,Services services,[Room? room]) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder:(_) => _Plans(services,room),
    ));

const _planKinds = <AppointmentKind,String>{
  AppointmentKind.daily:'每日定时',
  AppointmentKind.countdown:'倒计时打开',
  AppointmentKind.live:'开播插播',
};

String _clockText(int minutes) =>
    (minutes ~/ 60).toString().padLeft(2,'0') + '∶' + (minutes % 60).toString().padLeft(2,'0');

String _planSummary(Appointment plan) {
  if (plan.kind == AppointmentKind.daily) return '每日 ' + _clockText(plan.value);
  if (plan.kind == AppointmentKind.live) return '开播插播';
  if (plan.claimed > 0) return '已执行';
  final at = plan.deadline(DateTime.now())!;
  if (at.isBefore(DateTime.now())) return '倒计时到期';
  return at.month.toString() + ' 月 ' + at.day.toString() + ' 日 ' + _clockText(at.hour * 60 + at.minute);
}

Future<int?> _planTime(BuildContext context,AppointmentKind kind,
    [Appointment? current,Services? services]) async {
  if (kind==AppointmentKind.live) return 0;
  final daily=kind==AppointmentKind.daily;
  final initial=daily?current?.value??1200:
      current==null?30:current.deadline(DateTime.now())!.difference(DateTime.now()).inMinutes.clamp(1,525600).toInt();
  if (services!=null && services.televisionLayout) {
    var text=daily?_clockText(initial).replaceAll('∶',':'):initial.toString();
    while (context.mounted) {
      final input=await _TvEditor.of(services).askFor(context,services,
          daily?'每日定时打开':'倒计时打开',daily?'输入 24 小时时间，如 08:30 或 0830':'输入 1 至 525600 分钟',
          initial:text,limit:6);
      if (input==null || !context.mounted) return null;
      text=input.trim().replaceAll('：',':').replaceAll('∶',':');
      if (daily) {
        final clock=RegExp(r'^(\d{1,2}):?(\d{2})$').firstMatch(text);
        if (clock!=null) {
          final hour=int.parse(clock[1]!),minute=int.parse(clock[2]!);
          if (hour<24 && minute<60) return hour*60+minute;
        }
      } else {
        final minutes=int.tryParse(text);
        if (minutes!=null && minutes>0 && minutes<=525600) {
          return DateTime.now().add(Duration(minutes:minutes)).millisecondsSinceEpoch;
        }
      }
      final retry=await _systemChoice(context,true,daily?'时间需要在 00:00 至 23:59 之间':'请输入 1 至 525600 分钟',
          ['取消','重新输入'],selected:1);
      if (retry!=1) return null;
    }
    return null;
  }
  if (daily) {
    final time=await showTimePicker(context:context,helpText:'每天打开直播间的时间',
      initialTime:TimeOfDay(hour:initial~/60,minute:initial%60),
      builder:(ctx,child)=>MediaQuery(data:MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat:true),child:child!));
    return time==null?null:time.hour*60+time.minute;
  }
  final minutes=await _durationPicker(context,title:'倒计时打开',initial:initial);
  return minutes==null?null:DateTime.now().add(Duration(minutes:minutes)).millisecondsSinceEpoch;
}

class _Plans extends StatefulWidget {
  const _Plans(this.s,this.initial);
  final Services s;
  final Room? initial;
  @override
  State<_Plans> createState() => _PlansState();
}

class _PlansState extends State<_Plans> with _ViewUpdates<_Plans> {
  final selected = <String>{};
  String query = '';
  AppointmentKind? type;
  WatchAgenda get agenda => widget.s.agenda;
  Library get library => widget.s.library;
  late final labels = _agendaTags(library);

  void apply(Iterable<Appointment> items,{required int expectedVersion}) {
    try {
      agenda.edit(items,expectedVersion:expectedVersion);
      setState(selected.clear);
    } on Failure catch (error) {
      notice(context,error.description);
    } catch (_) {
      notice(context,'观看计划保存失败');
    }
  }

  bool batch=false;
  Future<void> add()=>_addRooms(type);

  Future<void> change(List<Appointment> plans) async {
    if (plans.isEmpty || plans.any((p)=>p.kind==AppointmentKind.live)) return;
    final version=agenda.editorVersion;
    final type=await _systemChoice(context,tv,'修改 '+plans.length.toString()+' 项定时计划',
        ['每日定时','倒计时打开'],selected:plans.first.kind==AppointmentKind.daily?0:1,
        info:'共用一个新时间，已暂停的计划仍然暂停。');
    if (type==null || !mounted) return;
    final kind=type==0?AppointmentKind.daily:AppointmentKind.countdown;
    final initial=plans.where((p)=>p.kind==kind).firstOrNull;
    final value=await _planTime(context,kind,initial,widget.s);
    if (value==null || !mounted) return;
    final example=Appointment(plans.first.room,kind,value);
    final confirm=await _systemChoice(context,tv,'保存新的时间？',['取消','保存'],
        info:_planSummary(example)+' · '+plans.length.toString()+' 项，包含 '+
            plans.where((p)=>!p.enabled).length.toString()+' 项已暂停计划。');
    if (!mounted || confirm!=1) return;
    try {
      agenda.reschedule(plans,kind,value,expectedVersion:version);
      setState(selected.clear);
    } on Failure catch(error) {
      notice(context,error.description);
    } catch (_) {
      notice(context,'计划保存失败，请重试');
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream:agenda.changes,
    builder:(context,_) {
      final entries=agenda.entries;
      final visible=entries.where((p)=>(type==null || p.kind==type) &&
          _matchPlan(p.room,labels,query)).toList();
      if(tv) return _televisionPlans(visible);
      final rows=_rows(visible);
      final active=rows.where((row)=>selected.contains(row.id)).toList();
      final total=entries.length+agenda.tagRules.length;
      void choose(String id)=>setState(() { if(!selected.add(id)) selected.remove(id); });
      void filter(AppointmentKind? kind)=>setState(() { type=kind;selected.clear(); });
      return Scaffold(
        appBar:AppBar(title:const AstraText('观看计划'),actions:[
          IconButton(tooltip:ClientWords.of(context,'插播设置'),onPressed:()=>_planPolicy(context,widget.s),icon:const Icon(AstraIcons.adjust)),
          IconButton(tooltip:'新增计划',autofocus:true,onPressed:add,icon:const Icon(Icons.add)),
        ]),
        bottomNavigationBar:active.isEmpty?null:SafeArea(top:false,child:Wrap(
          alignment:WrapAlignment.center,children:[
            TextButton(onPressed:()=>setState(selected.clear),child:Text('取消选择 '+active.length.toString())),
            TextButton(onPressed:()=>_editBatch(active),child:Text(_editTitle(active))),
            TextButton(onPressed:()=>_modify(active,false),child:const AstraText('暂停')),
            TextButton(onPressed:()=>_modify(active,true),child:const AstraText('启用')),
            TextButton(onPressed:()=>_modify(active,null),child:const AstraText('删除')),
          ])),
        body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
          child:ListView.builder(padding:const EdgeInsets.fromLTRB(12,8,12,28),
            itemCount:rows.length+1,itemBuilder:(context,i) {
              if(i==0) return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                ListTile(leading:const Icon(Icons.link),title:const AstraText('从直播间链接添加'),
                    subtitle:const Text('解析后选择时间或开播插播'),onTap:_fromLink),
                ListTile(leading:const Icon(Icons.label_outline),title:const AstraText('按标签预设'),
                    subtitle:const Text('开播插播跟随关注标签，定时打开保存当前成员'),onTap:_chooseTag),
                if(widget.initial!=null)
                  FilledButton.tonalIcon(onPressed:add,icon:const Icon(Icons.add_alarm),
                    label:Text('为 '+widget.initial!.name+' 安排观看',maxLines:1,overflow:TextOverflow.ellipsis)),
                const Padding(padding:EdgeInsets.symmetric(vertical:12),
                  child:Text('应用在前台时按本地时间执行。错过两分钟将跳过定时计划。插播后可返回原直播间。')),
                _planSearch((v)=>setState(() {query=v;selected.clear();})),
                Wrap(spacing:8,children:[
                  ChoiceChip(label:Text('全部 '+total.toString()),selected:type==null,onSelected:(_)=>filter(null)),
                  for(final item in _planKinds.entries)
                    ChoiceChip(label:Text(item.value),selected:type==item.key,onSelected:(v)=>filter(v?item.key:null)),
                ]),
                if(rows.isNotEmpty) _choosePlans(rows.map((r)=>r.id),selected,()=>setState((){})),
                if(rows.isEmpty) Padding(padding:const EdgeInsets.only(top:35),
                  child:Text(total==0?'暂无计划，点击右上角添加':'没有符合条件的计划',textAlign:TextAlign.center)),
              ]);
              final row=rows[i-1];
              return ListTile(key:ValueKey(row.id),selected:selected.contains(row.id),
                leading:Checkbox(value:selected.contains(row.id),onChanged:(_)=>choose(row.id)),
                title:Text(row.title,maxLines:1,overflow:TextOverflow.ellipsis),
                subtitle:Text(row.subtitle+(row.enabled?'':' · 暂停')),
                trailing:active.isEmpty?Switch(value:row.enabled,onChanged:(v)=>_modify([row],v)):null,
                onTap:() {
                  if (active.isEmpty) { unawaited(_entryActions(row)); } else { choose(row.id); }
                },
                onLongPress:()=>choose(row.id));
            }),
        ))),
      );
    },
  );
}

Map<String,List<String>> _agendaTags(Library store) =>
    store is FollowNotes ? (store as FollowNotes).loadFollowNotes().labels :
      {for(final room in store.favorites) room.id.key:store.tagsFor(room.id)};

bool _matchPlan(Room room,Map<String,List<String>> labels,String query) =>
    query.isEmpty || [room.id.key,room.name,room.title].join(' ').toLowerCase().contains(query) ||
    (labels[room.id.key] ?? const <String>[]).any((t) => t.toLowerCase().contains(query));

Widget _planSearch(ValueChanged<String> onChanged) => TextField(
  decoration:const InputDecoration(prefixIcon:Icon(AstraIcons.search),hintText:'主播、房间号、标题或标签'),
  onChanged:(v) => onChanged(v.trim().toLowerCase()));

Widget _choosePlans(Iterable<String> ids,Set<String> selected,VoidCallback changed) => Wrap(children:[
  TextButton(onPressed:() { selected.addAll(ids); changed(); },child:const AstraText('全选当前结果')),
  TextButton(onPressed:() {
    for (final key in ids) {
      if (!selected.add(key)) selected.remove(key);
    }
    changed();
  },child:const AstraText('反选')),
  if (selected.isNotEmpty) TextButton(onPressed:() {selected.clear();changed();},child:const AstraText('清空选择')),
]);

/// Work on the caller's current results. Selection does not change follows,
/// history or the independent rotation queue.
Future<bool> _scheduleSelection(BuildContext context,Services s,Iterable<Room> candidates,
    {Set<String>? selected}) async {
  final rooms=<String,Room>{};
  for (final r in candidates) {
    if (!r.lookupHint && (RoomQueue.eligible(r) || s.agenda.supports(r))) rooms[r.id.key]=r;
  }
  if (rooms.isEmpty) { notice(context,'暂无可安排观看的直播间');return false; }
  final kinds=[
      if (rooms.values.any(RoomQueue.eligible)) ...[AppointmentKind.daily,AppointmentKind.countdown],
      if (rooms.values.any(s.agenda.supports)) AppointmentKind.live];
  final choice=await _systemChoice(context,s.televisionLayout,'为这些房间安排观看',
      [for(final kind in kinds) _planKinds[kind]!],
      info:'从当前 '+rooms.length.toString()+' 间中选择。只在应用处于前台时打开，不会改变关注或轮播列表。');
  if (!context.mounted || choice==null) return false;
  final kind=kinds[choice];
  final version=s.agenda.editorVersion;
  final initial=selected??(rooms.length==1?rooms.keys.toSet():<String>{});
  final changes=await Navigator.push<List<Appointment>>(context,MaterialPageRoute<List<Appointment>>(
      builder:(_)=>_PlanPicker(s,null,kind,pool:rooms.values.toList(),targets:initial)));
  if (!context.mounted || changes==null || changes.isEmpty) return false;
  try {
    s.agenda.edit(changes,expectedVersion:version);
    notice(context,'已为 '+changes.length.toString()+' 间直播间安排观看');
    return true;
  } on Failure catch (error) {
    notice(context,error.description);
  } catch (_) {
    notice(context,'观看计划保存失败');
  }
  return false;
}

class _PlanPicker extends StatefulWidget {
  const _PlanPicker(this.s,this.initial,this.preselected,{this.targets,this.pool});
  final List<Room>? pool;
  final Set<String>? targets;
  final Services s;
  final Room? initial;
  final AppointmentKind? preselected;
  @override
  State<_PlanPicker> createState() => _PlanPickerState();
}

class _PlanPickerState extends State<_PlanPicker> with _ViewUpdates<_PlanPicker> {
  late AppointmentKind kind=widget.preselected??
      (widget.initial?.status==Broadcast.replay ? AppointmentKind.live : AppointmentKind.daily);
  Library get store => widget.s.library;
  late final labels = _agendaTags(store);
  late final rooms = {for (final room in (widget.pool??[
    ...RoomQueue(store).read(),...store.history,...store.favorites,?widget.initial,
  ])) if (!room.lookupHint && (RoomQueue.eligible(room) || widget.s.agenda.supports(room))) room.id.key:room};
  final selected = <String>{};
  String query = '';
  bool _allowed(Room room)=>kind==AppointmentKind.live
      ? widget.s.agenda.supports(room) : RoomQueue.eligible(room);
  String _availability(Room room)=>ClientWords.of(context,room.status==Broadcast.replay
      ? (kind==AppointmentKind.live?'录播中，等待下次开播':'录播中，仅可安排开播插播')
      : '仅支持定时打开');

  @override
  void initState() {
    super.initState();
    final first = widget.initial;
    if(widget.targets case final targets?) {
      selected.addAll(targets.where((key)=>rooms.containsKey(key) &&
          _allowed(rooms[key]!)));
    } else if(first!=null && rooms.containsKey(first.id.key) &&
        _allowed(first)) {
      selected.add(first.id.key);
    }
  }

  String get _explanation=>ClientWords.of(context,kind==AppointmentKind.live
      ? '首次确认在播即切入。录播和未开播时只检查状态，等待真正开播。'
      : kind==AppointmentKind.daily
          ? '按本地时间执行。同一房间可设置多个时段，相同时间只保留一个计划。'
          : '从确认时开始计时。到期时在前台打开一次，错过两分钟将跳过。');
  bool _saving=false;

  Future<void> save() async {
    if(_saving || !mounted) return;
    _saving=true;
    try {
      await _confirmSelection();
    } finally {
      _saving=false;
    }
  }

  Future<void> _confirmSelection() async {
    final targets = rooms.entries.where((e) => selected.contains(e.key)).map((e) => e.value).toList();
    if (targets.isEmpty) return;
    final unsupported=targets.where((r)=>!_allowed(r)).firstOrNull;
    if (unsupported!=null) {
      notice(context,unsupported.name+' · '+_availability(unsupported));
      return;
    }
    final value = await _planTime(context,kind,null,widget.s);
    if (value == null || !mounted) return;
    final existing = {for (final e in widget.s.agenda.entries) e.id:e};
    final result=widget.s.agenda.additions(targets,kind,value);
    final count = result.where((v)=>existing[v.id]?.enabled==false).length;
    if (count > 0) {
      final confirm=await _systemChoice(context,widget.s.televisionLayout,
          '重新启用 '+count.toString()+' 个已暂停的计划？',['返回','重新启用'],
          info:kind==AppointmentKind.live?'其他开播插播保持原状。':
              '同一房间相同时间的计划将重新启用，不同时间的计划单独保留。');
      if(!mounted || confirm!=1) return;
    }
    if(ModalRoute.isCurrentOf(context)==true) Navigator.pop(context,result);
  }

  @override
  Widget build(BuildContext context) {
    final list = rooms.values.where((r) => _matchPlan(r,labels,query)).toList();
    final supported=_allowed;
    if(widget.s.televisionLayout) return _televisionTargets(list,supported);
    return Scaffold(
      appBar:AppBar(title:const Text('新增观看计划')),
      bottomNavigationBar:SafeArea(child:Padding(padding:const EdgeInsets.all(12),
        child:FilledButton(onPressed:selected.isEmpty ? null : save,
          child:Text((kind == AppointmentKind.live ? '启用插播' : '设置时间') + ' · ' + selected.length.toString() + ' 间')))),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
        child:ListView.builder(padding:const EdgeInsets.all(12),itemCount:list.length + 1,itemBuilder:(context,i) {
          if (i == 0) return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Wrap(spacing:8,children:[for (final pair in _planKinds.entries)
              ChoiceChip(autofocus:kind == pair.key,selected:kind == pair.key,label:Text(pair.value),
                onSelected:(_) => setState(() { kind = pair.key; selected.removeWhere((id) => !supported(rooms[id]!)); }))]),
            Padding(padding:const EdgeInsets.symmetric(vertical:8),
              child:Text(_explanation,style:Theme.of(context).textTheme.bodyMedium)),
            _planSearch((v) => setState(() => query = v)),
            _choosePlans(list.where(supported).map((v) => v.id.key),selected,() => setState(() {})),
            if (list.isEmpty) Text(rooms.isEmpty ? '请先关注或打开一个直播间' : '没有匹配的房间'),
          ]);
          final r = list[i-1];
          final enabled = supported(r);
          return CheckboxListTile(value:selected.contains(r.id.key),
            title:Text(r.name,maxLines:1,overflow:TextOverflow.ellipsis),
            subtitle:Text(r.id.source + ' · ' + (enabled && r.status!=Broadcast.replay ? r.title : _availability(r)),
              maxLines:1,overflow:TextOverflow.ellipsis),
            onChanged:!enabled && !selected.contains(r.id.key) ? null : (on) => setState(() {
              if (on == true) { selected.add(r.id.key); } else { selected.remove(r.id.key); }
            }));
        }),
      ))),
    );
  }
}

Future<void> _planPolicy(BuildContext context,Services services) async {
  final store=services.library;
  String label(String key)=>ClientWords.of(context,key);
  const orderHint='定时打开优先。多间同时开播时，先看标签，再看主播或标题关键词，最后按添加顺序选择。';
  const interval='连续打开间隔（秒）';
  const bounds='0 至 3600 秒，默认 30 秒';
  const invalid='请输入 0 至 3600 的整数';
  final raw = store.preference('roomLiveOpenPolicy');
  final policy = raw is Json ? raw : const <String,Object?>{};
  var keyword = (policy['keyword'] ?? '').toString();
  var tag = (policy['priorityTag'] ?? '').toString();
  var seconds = (policy['holdSeconds'] ?? 30).toString();
  var reverse = policy['order'] == 'reverse';
  final labels = DisplayOrder.labels(_agendaTags(store).values.expand((tags) => tags).toSet());
  if(tag.isNotEmpty && !labels.contains(tag)) labels.add(tag);
  Future<bool?> television() => showDialog<bool>(context:context,builder:(dialog)=>
    Dialog(backgroundColor:_tvPanel,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:640),
      child:StatefulBuilder(builder:(ctx,update)=>SingleChildScrollView(
        padding:const EdgeInsets.all(20),child:Column(
          mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            const AstraText('插播设置',style:TextStyle(color:_tvInk,fontSize:22,fontWeight:FontWeight.bold)),
            const Padding(padding:EdgeInsets.symmetric(vertical:10),
                child:AstraText(orderHint,style:TextStyle(color:_tvSoft))),
            _TvRow('优先最近添加的计划',()=>update(()=>reverse=!reverse),
                translate:true,toggled:reverse,autofocus:true,firstInPane:true),
            _TvRow('优先关键词',() async {
              final next=await _TvEditor.of(services).askFor(ctx,services,label('优先关键词'),
                  label('不设优先关键词'),initial:keyword,limit:100);
              if (next!=null && ctx.mounted) update(()=>keyword=next.trim());
            },translate:true,value:keyword.isEmpty?label('不设优先关键词'):keyword),
            if (labels.isNotEmpty || tag.isNotEmpty)
              _TvRow('优先标签',() async {
                final index=await _systemChoice(ctx,true,label('优先标签'),[label('不设优先标签'),...labels],
                    selected:labels.indexOf(tag)+1);
                if (ctx.mounted && index!=null) update(()=>tag=index==0?'':labels[index-1]);
              },translate:true,value:tag.isEmpty?label('不设优先标签'):tag),
            _TvRow(interval,() async {
              final next=await _tvNumberEntry(ctx,services,label(interval),initial:int.tryParse(seconds)??30,
                  min:0,max:3600,hint:label(bounds));
              if (next!=null && ctx.mounted) update(()=>seconds=next.toString());
            },translate:true,value:seconds),
            _TvRow('保存',()=>Navigator.pop(dialog,true),translate:true,icon:Icons.check),
            _TvRow('取消',()=>Navigator.pop(dialog,false),translate:true,icon:Icons.close),
          ]))))));
  final accepted = services.televisionLayout?await television():await showDialog<bool>(
    context:context,builder:(ctx) => StatefulBuilder(builder:(context,update) {
      final length = int.tryParse(seconds);
      final valid = length != null && length >= 0 && length <= 3600;
      return AlertDialog(
        title:const AstraText('插播设置'),
        scrollable:true,
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          const AstraText(orderHint),
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const AstraText('优先最近添加的计划'),
            value:reverse,onChanged:(v) => update(() => reverse = v)),
          TextFormField(initialValue:keyword,maxLength:100,decoration:InputDecoration(
              labelText:label('优先关键词'),hintText:label('不设优先关键词')),
            onChanged:(v) => keyword = v.trim()),
          if (labels.isNotEmpty || tag.isNotEmpty) ...[
            const AstraText('优先标签'),
            Wrap(spacing:6,children:[
              ChoiceChip(label:const AstraText('不设优先标签'),selected:tag.isEmpty,onSelected:(_) => update(() => tag = '')),
              for (final name in labels) ChoiceChip(
                label:Text(name),selected:tag==name,onSelected:(on)=>update(()=>tag=on?name:'')),
            ]),
          ],
          TextFormField(initialValue:seconds,keyboardType:TextInputType.number,
            inputFormatters:[FilteringTextInputFormatter.digitsOnly],
            decoration:InputDecoration(labelText:label(interval),helperText:label(bounds),
              helperMaxLines:2,errorMaxLines:2,errorText:valid?null:label(invalid)),
            onChanged:(v) => update(() => seconds = v)),
        ]),
        actions:[
          TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:valid ? () => Navigator.pop(ctx,true) : null,child:const AstraText('保存')),
        ],
      );
    }),
  );
  if (accepted==true && context.mounted) {
    final hold=int.tryParse(seconds);
    if (hold==null || hold<0 || hold>3600) { notice(context,label(invalid));return; }
    try {
      final ok=replacePreferenceGroup(store,{'roomLiveOpenPolicy':raw},{
        'roomLiveOpenPolicy':{'keyword':keyword,'priorityTag':tag,
            'order':reverse?'reverse':'forward','holdSeconds':hold},
      });
      if (!ok) notice(context,label('其他窗口已修改插播偏好，请重新打开'));
    } catch (_) { notice(context,label('保存失败')); }
  }
}
