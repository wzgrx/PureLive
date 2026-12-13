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

Future<int?> _planTime(BuildContext context,AppointmentKind kind,[Appointment? current]) async {
  if (kind == AppointmentKind.live) return 0;
  if (kind == AppointmentKind.daily) {
    final initial = current?.value ?? 1200;
    final time = await showTimePicker(context:context,
      helpText:'每天打开直播间的时间',
      initialTime:TimeOfDay(hour:initial ~/ 60,minute:initial % 60),
      builder:(ctx,child) => MediaQuery(data:MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat:true),child:child!));
    return time == null ? null : time.hour * 60 + time.minute;
  }
  final minutes = await _durationPicker(context,title:'倒计时打开',
      initial:current == null ? 30 : current.deadline(DateTime.now())!.difference(DateTime.now()).inMinutes);
  return minutes == null ? null : DateTime.now().add(Duration(minutes:minutes)).millisecondsSinceEpoch;
}

class _Plans extends StatefulWidget {
  const _Plans(this.s,this.initial);
  final Services s;
  final Room? initial;
  @override
  State<_Plans> createState() => _PlansState();
}

class _PlansState extends State<_Plans> {
  final selected = <String>{};
  String query = '';
  AppointmentKind? type;
  WatchAgenda get agenda => widget.s.agenda;
  Library get library => widget.s.library;
  late final labels = _agendaTags(library);

  void apply(Iterable<Appointment> items,{bool remove = false}) {
    try {
      agenda.edit(items,remove:remove);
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
    if (plans.isEmpty) return;
    final first = plans.first;
    if (plans.any((p) => p.kind != first.kind)) {
      notice(context,'请先选择同一种计划再修改时间');
      return;
    }
    if (first.kind == AppointmentKind.live) {
      await _planPolicy(context,library);
      return;
    }
    final value = await _planTime(context,first.kind,first);
    if (value == null || !mounted) return;
    apply(plans.map((p) => p.edit(value:value,enabled:true,claimed:0,at:0)));
  }

  void enable(List<Appointment> plans,bool enabled) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (enabled && plans.any((p) => p.kind == AppointmentKind.countdown && p.value <= now)) {
      notice(context,'所选倒计时已到期，请重新设置时长');
      return;
    }
    apply(plans.map((p) => p.edit(enabled:enabled)));
  }

  Future<void> remove(List<Appointment> plans) async {
    final yes = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
      title:Text('删除 ' + plans.length.toString() + ' 项计划？'),
      content:const Text('已关注的主播和轮播列表会保留。'),
      actions:[
        TextButton(onPressed:() => Navigator.pop(ctx),child:const Text('保留')),
        FilledButton(onPressed:() => Navigator.pop(ctx,true),child:const AstraText('删除')),
      ],
    ));
    if (mounted && yes == true) apply(plans,remove:true);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream:agenda.changes,
    builder:(context,_) {
      final entries = agenda.entries;
      final active = entries.where((p) => selected.contains(p.id)).toList();
      final visible = entries.where((p) =>
        (type == null || p.kind == type) && _matchPlan(p.room,labels,query)).toList();
      if(tv) return _televisionPlans(visible);
      final tags=_rows(const [],onlyTags:true);
      void choose(String id) => setState(() { if (!selected.add(id)) selected.remove(id); });
      return Scaffold(
        appBar:AppBar(title:const Text('观看计划'),actions:[
          IconButton(tooltip:'插播顺序与间隔',onPressed:() => _planPolicy(context,library),
              icon:const Icon(Icons.tune)),
          IconButton(tooltip:'新增计划',autofocus:true,onPressed:add,icon:const Icon(Icons.add)),
        ]),
        bottomNavigationBar:active.isEmpty ? null : SafeArea(child:Wrap(
          alignment:WrapAlignment.center,children:[
            TextButton(onPressed:() => setState(selected.clear),child:Text('取消选择 ' + active.length.toString())),
            TextButton(onPressed:() => change(active),child:Text(
              active.every((p) => p.kind == AppointmentKind.live) ? '插播设置' : '改时并启用')),
            TextButton(onPressed:() => enable(active,false),child:const AstraText('暂停')),
            TextButton(onPressed:() => enable(active,true),child:const AstraText('启用')),
            TextButton(onPressed:() => remove(active),child:const AstraText('删除')),
          ])),
        body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
          child:ListView.builder(padding:const EdgeInsets.fromLTRB(12,8,12,28),
            itemCount:visible.length + 1,itemBuilder:(context,i) {
              if (i == 0) return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                ListTile(leading:const Icon(Icons.label_outline),title:const Text('按标签预设'),
                    subtitle:const Text('开播插播跟随关注标签，定时打开保存当前成员'),onTap:_chooseTag),
                if (widget.initial != null)
                  FilledButton.tonalIcon(onPressed:add,icon:const Icon(Icons.add_alarm),
                    label:Text('为 ' + widget.initial!.name + ' 安排观看',maxLines:1,overflow:TextOverflow.ellipsis)),
                const Padding(padding:EdgeInsets.symmetric(vertical:12),
                  child:Text('应用在前台时按本地时间执行。错过两分钟将跳过定时计划。插播后可返回原直播间。')),
                _planSearch((v) => setState(() => query = v)),
                Wrap(spacing:6,children:[
                  ChoiceChip(label:Text('全部 ' + entries.length.toString()),selected:type == null,
                      onSelected:(_) => setState(() => type = null)),
                  for (final item in _planKinds.entries)
                    ChoiceChip(label:Text(item.value),selected:type == item.key,
                      onSelected:(v) => setState(() => type = v ? item.key : null)),
                ]),
                if (visible.isNotEmpty) _choosePlans(visible.map((p) => p.id),selected,() => setState(() {})),
                for(final tag in tags)
                  ListTile(leading:const Icon(Icons.label_outline),title:Text(tag.title),
                    subtitle:Text(tag.subtitle),onTap:()=>_entryActions(tag),
                    trailing:Switch(value:tag.enabled,onChanged:(v)=>_modify([tag],v))),
                if (visible.isEmpty && tags.isEmpty) Padding(padding:const EdgeInsets.only(top:35),
                  child:Text(entries.isEmpty ? '暂无计划，点击右上角添加' : '没有符合条件的计划',textAlign:TextAlign.center)),
              ]);
              final p = visible[i-1];
              return ListTile(
                key:ValueKey(p.id),
                leading:Checkbox(value:selected.contains(p.id),onChanged:(_) => choose(p.id)),
                selected:selected.contains(p.id),
                title:Text(p.room.name,maxLines:1,overflow:TextOverflow.ellipsis),
                subtitle:Text(_planSummary(p) + ' · ' + p.room.id.source + (p.enabled ? '' : ' · 停用')),
                trailing:Switch(value:p.enabled,onChanged:(v) => enable([p],v)),
                onTap:() => selected.isEmpty ? change([p]) : choose(p.id),
                onLongPress:() => choose(p.id),
              );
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
  decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'主播、房间号、标题或标签'),
  onChanged:(v) => onChanged(v.trim().toLowerCase()));

Widget _choosePlans(Iterable<String> ids,Set<String> selected,VoidCallback changed) => Wrap(children:[
  TextButton(onPressed:() { selected.addAll(ids); changed(); },child:const Text('全选当前结果')),
  TextButton(onPressed:() {
    for (final key in ids) {
      if (!selected.add(key)) selected.remove(key);
    }
    changed();
  },child:const AstraText('反选')),
  if (selected.isNotEmpty) TextButton(onPressed:() {selected.clear();changed();},child:const Text('清空选择')),
]);

class _PlanPicker extends StatefulWidget {
  const _PlanPicker(this.s,this.initial,this.preselected,{this.targets});
  final Set<String>? targets;
  final Services s;
  final Room? initial;
  final AppointmentKind? preselected;
  @override
  State<_PlanPicker> createState() => _PlanPickerState();
}

class _PlanPickerState extends State<_PlanPicker> {
  late AppointmentKind kind = widget.preselected ?? AppointmentKind.daily;
  Library get store => widget.s.library;
  late final labels = _agendaTags(store);
  late final rooms = {for (final room in [
    ...RoomQueue(store).read(),...store.history,...store.favorites,?widget.initial,
  ]) if (RoomQueue.eligible(room)) room.id.key:room};
  final selected = <String>{};
  String query = '';

  @override
  void initState() {
    super.initState();
    final first = widget.initial;
    if(widget.targets case final targets?) {
      selected.addAll(targets.where(rooms.containsKey));
    } else if(first!=null && rooms.containsKey(first.id.key) &&
        (kind!=AppointmentKind.live || widget.s.agenda.supports(first))) {
      selected.add(first.id.key);
    }
  }

  Future<void> save() async {
    final targets = rooms.entries.where((e) => selected.contains(e.key)).map((e) => e.value).toList();
    if (targets.isEmpty) return;
    if (kind == AppointmentKind.live && targets.any((r) => !widget.s.agenda.supports(r))) {
      notice(context,'所选来源中有房间缺少开播状态，请取消勾选或选择定时打开');
      return;
    }
    final value = await _planTime(context,kind);
    if (value == null || !mounted) return;
    final existing = {for (final e in widget.s.agenda.entries) e.id:e};
    final result = <Appointment>[];
    for (final r in targets) {
      final item = Appointment(r,kind,value);
      final saved = existing[item.id];
      result.add(saved != null && kind == AppointmentKind.live ? saved.edit(enabled:true) : item);
    }
    final count = result.where((v) => existing.containsKey(v.id)).length;
    if (count > 0) {
      final confirm = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
        title:Text('更新 ' + count.toString() + ' 个已有计划？'),
        content:const Text('同一房间的同类设置会更新并启用，其他计划保留。'),
        actions:[
          TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('返回')),
          FilledButton(onPressed:() => Navigator.pop(ctx,true),child:const AstraText('更新')),
        ],
      ));
      if (!mounted || confirm != true) return;
    }
    Navigator.pop(context,result);
  }

  @override
  Widget build(BuildContext context) {
    final list = rooms.values.where((r) => _matchPlan(r,labels,query)).toList();
    bool supported(Room room) => kind != AppointmentKind.live || widget.s.agenda.supports(room);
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
            if (kind == AppointmentKind.live) const Padding(padding:EdgeInsets.symmetric(vertical:8),
              child:Text('首次确认在播即切入。未开播时只检查状态，不启动播放器。')),
            _planSearch((v) => setState(() => query = v)),
            _choosePlans(list.where(supported).map((v) => v.id.key),selected,() => setState(() {})),
            if (list.isEmpty) Text(rooms.isEmpty ? '请先关注或打开一个直播间' : '没有匹配的房间'),
          ]);
          final r = list[i-1];
          final enabled = kind != AppointmentKind.live || widget.s.agenda.supports(r);
          return CheckboxListTile(value:selected.contains(r.id.key),
            title:Text(r.name,maxLines:1,overflow:TextOverflow.ellipsis),
            subtitle:Text(r.id.source + ' · ' + (enabled ? r.title : '仅支持定时打开'),
              maxLines:1,overflow:TextOverflow.ellipsis),
            onChanged:!enabled && !selected.contains(r.id.key) ? null : (on) => setState(() {
              if (on == true) { selected.add(r.id.key); } else { selected.remove(r.id.key); }
            }));
        }),
      ))),
    );
  }
}

Future<void> _planPolicy(BuildContext context,Library store) async {
  final raw = store.preference('roomLiveOpenPolicy');
  final policy = raw is Json ? raw : const <String,Object?>{};
  var keyword = (policy['keyword'] ?? '').toString();
  var tag = (policy['priorityTag'] ?? '').toString();
  var seconds = (policy['holdSeconds'] ?? 30).toString();
  var reverse = policy['order'] == 'reverse';
  final labels = _agendaTags(store).values.expand((tags) => tags).toSet().toList()..sort();
  final accepted = await showDialog<bool>(
    context:context,builder:(ctx) => StatefulBuilder(builder:(context,update) {
      final length = int.tryParse(seconds);
      final valid = length != null && length >= 0 && length <= 3600;
      return AlertDialog(
        title:const Text('开播插播顺序'),
        scrollable:true,
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('多间同时开播时，优先打开匹配标题、主播或标签的房间。定时打开优先于插播。'),
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('优先最近添加的计划'),
            value:reverse,onChanged:(v) => update(() => reverse = v)),
          TextFormField(initialValue:keyword,maxLength:100,decoration:const InputDecoration(labelText:'主播或标题关键词'),
            onChanged:(v) => keyword = v.trim()),
          if (labels.isNotEmpty || tag.isNotEmpty) ...[
            const Text('优先关注标签'),
            Wrap(spacing:6,children:[
              ChoiceChip(label:const AstraText('不限'),selected:tag.isEmpty,onSelected:(_) => update(() => tag = '')),
              for (final name in labels) ChoiceChip(label:Text(name),selected:tag == name,
                onSelected:(on) => update(() => tag = on ? name : '')),
            ]),
          ],
          TextFormField(initialValue:seconds,keyboardType:TextInputType.number,
            inputFormatters:[FilteringTextInputFormatter.digitsOnly],
            decoration:InputDecoration(labelText:'连续打开间隔（秒）',helperText:'0 至 3600 秒，默认 30 秒',
              errorText:valid ? null : '请输入有效间隔'),
            onChanged:(v) => update(() => seconds = v)),
        ]),
        actions:[
          TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:valid ? () => Navigator.pop(ctx,true) : null,child:const AstraText('保存')),
        ],
      );
    }),
  );
  if (accepted == true) {
    store.setPreference('roomLiveOpenPolicy',{
      'keyword':keyword,'priorityTag':tag,'order':reverse ? 'reverse' : 'forward','holdSeconds':int.parse(seconds),
    });
  }
}
