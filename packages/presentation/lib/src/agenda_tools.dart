part of '../astra_presentation.dart';

typedef _PlanEntry=({String id,String title,String subtitle,bool enabled,
    Appointment? appointment,String? tag});

extension _PlanTools on _PlansState {
  bool get tv=>widget.s.televisionLayout;

  Map<String,List<Room>> _tagMembers() {
    final names=RoomOrdering.labels(library);
    final result=<String,List<Room>>{};
    for(final room in library.favorites) {
      if(!RoomQueue.eligible(room) && !agenda.supports(room)) continue;
      for(final name in (names[room.id.key]??const <String>[]).toSet()) {
        (result[name]??=[]).add(room);
      }
    }
    return result;
  }

  Future<void> _fromLink() async {
    final room=await _enterLink(context,widget.s,plan:true);
    if (mounted && room!=null) await _scheduleSelection(context,widget.s,[room]);
  }

  Future<void> _chooseTag() async {
    final version=agenda.editorVersion;
    final members=_tagMembers();
    final tags=DisplayOrder.labels(members.keys);
    if(tags.isEmpty) { notice(context,'请先给关注的直播间添加标签'); return; }
    final picked=await _systemChoice(context,tv,ClientWords.of(context,'按标签预设'),[
      for(final name in tags) name+' · '+members[name]!.length.toString()+' 间',
    ]);
    if(picked==null || !mounted) return;
    final name=tags[picked];
    final choice=await _systemChoice(context,tv,name+' · 添加计划',
        ['开播时打开','每日定时','倒计时打开'],
        info:'开播规则跟随标签中的关注变化，仅检查支持开播状态的来源。定时和倒计时仅保存本次选择的房间。');
    if(choice==null || !mounted) return;
    if(choice>0) {
      final targets=members[name]!.where(RoomQueue.eligible).map((room)=>room.id.key).toSet();
      if(targets.isEmpty) {notice(context,'该标签当前只有录播频道，请选择开播时打开');return;}
      await _addRooms(choice==1?AppointmentKind.daily:AppointmentKind.countdown,
          targets:targets);
      return;
    }
    if(agenda.tagRules[name]==true) { notice(context,'该标签的开播规则已生效'); return; }
    final count=members[name]!.where(agenda.supports).length;
    final confirm=await _systemChoice(context,tv,'启用「'+name+'」开播规则？',['取消','启用'],
        info:'当前支持检查 '+count.toString()+' 间。首次确认在播时可能立即打开，移出标签后将停止跟随。');
    if(!mounted || confirm!=1) return;
    try { agenda.edit(const [],expectedVersion:version,tagChanges:{name:true}); }
    on Failure catch(error) { notice(context,error.description); }
    catch (_) { notice(context,'标签规则未保存'); }
  }

  Future<void> _addRooms(AppointmentKind? kind,{Set<String>? targets}) async {
    final version=agenda.editorVersion;
    final result=await Navigator.of(context).push<List<Appointment>>(MaterialPageRoute(
        builder:(_)=>_PlanPicker(widget.s,widget.initial,kind,targets:targets)));
    if(!mounted || result==null || result.isEmpty) return;
    apply(result,expectedVersion:version);
  }

  List<_PlanEntry> _rows(List<Appointment> plans) {
    final tags=agenda.tagRules;
    final members=tags.isEmpty?<String,List<Room>>{}:_tagMembers();
    return [
      if(type==null || type==AppointmentKind.live)
        for(final entry in tags.entries)
          if(entry.key.toLowerCase().contains(query) ||
              (members[entry.key]??const <Room>[]).any((room)=>_matchPlan(room,labels,query)))
            (id:'tag/'+entry.key,title:'标签 · '+entry.key,
              subtitle:'开播时打开 · '+(members[entry.key]??const <Room>[]).where(agenda.supports).length.toString()+' 间',
              tag:entry.key,enabled:entry.value,appointment:null),
      for(final plan in plans)
        (id:plan.id,title:plan.room.name,subtitle:_planSummary(plan)+' · '+_siteTitle(widget.s,plan.room.id.source),
          tag:null,enabled:plan.enabled,appointment:plan),
    ];
  }

  Future<void> _modify(List<_PlanEntry> rows,bool? enable) async {
    if(rows.isEmpty) return;
    final version=agenda.editorVersion;
    final remove=enable==null;
    if(remove) {
      final title=rows.length==1?'删除「'+rows.single.title+'」的计划？':
          '取消选中的 '+rows.length.toString()+' 项计划？';
      final answer=await _systemChoice(context,tv,title,['保留','删除计划'],
          info:(rows.length==1?rows.single.subtitle+'。':'')+
              '只删除选中的计划，其余计划、关注、标签和轮播列表会保留。');
      if(!mounted || answer!=1) return;
    }
    final fresh={for(final plan in agenda.entries) plan.id:plan};
    final now=DateTime.now().millisecondsSinceEpoch;
    final jobs=<Appointment>[];
    final changes=<String,bool?>{};
    final tags=agenda.tagRules;
    for(final entry in rows) {
      final tag=entry.tag;
      if(tag!=null) {
        if(tags.containsKey(tag)) changes[tag]=enable;
        continue;
      }
      final job=fresh[entry.id];
      if(job==null) continue;
      if(enable==true && job.kind==AppointmentKind.countdown && job.value<=now) {
        notice(context,'选中项含到期的倒计时，请先重新设置时长');
        return;
      }
      jobs.add(remove?job:job.edit(enabled:enable));
    }
    try {
      agenda.edit(jobs,remove:remove,tagChanges:changes,expectedVersion:version);
      _updateView(selected.clear);
    } on Failure catch(error) { notice(context,error.description); }
    catch (_) { notice(context,'计划未保存，请检查本地存储'); }
  }

  Future<void> _entryActions(_PlanEntry entry) async {
    final job=entry.appointment;
    final version=agenda.editorVersion;
    final live=job==null || job.kind==AppointmentKind.live;
    final actions=[entry.enabled?'暂停计划':'启用计划',
      if(live) ...['修改插播目标','插播优先级'] else '修改时间',
      '删除计划'];
    final answer=await _systemChoice(context,tv,entry.title,actions,info:entry.subtitle);
    if(!mounted || answer==null) return;
    if (version!=agenda.editorVersion) { notice(context,'观看计划已更新，请重新选择');return; }
    if(answer==0) { await _modify([entry],!entry.enabled);return; }
    if(answer==actions.length-1) { await _modify([entry],null);return; }
    if(answer==1) { await _editBatch([entry]);return; }
    await _planPolicy(context,widget.s);
  }

  Future<void> _filterPlans() async {
    final kinds=[null,...AppointmentKind.values];
    final next=await _systemChoice(context,true,'筛选预设目标',
        ['全部类型',..._planKinds.values],selected:kinds.indexOf(type));
    if(!mounted || next==null) return;
    final text=await _TvEditor.of(widget.s).askFor(context,widget.s,'筛选预设目标','主播、标题、房间号或标签',initial:query);
    if(!mounted || text==null) return;
    _updateView(() { type=kinds[next]; query=text.trim().toLowerCase(); selected.clear(); });
  }

  Widget _televisionPlans(List<Appointment> visible) {
    final rows=_rows(visible);
    final chosen=rows.where((item)=>selected.contains(item.id)).toList();
    final filtered=query.isNotEmpty || type!=null;
    void mark(_PlanEntry row)=>_updateView(() {
      if(!selected.add(row.id)) selected.remove(row.id);
    });
    final controls=<Widget>[
      if(!batch)...[
        _TvRow('定时打开',()=>_addRooms(AppointmentKind.daily),translate:true,icon:Icons.alarm,autofocus:true,firstInPane:true),
        _TvRow('开播时打开',()=>_addRooms(AppointmentKind.live),icon:Icons.live_tv,translate:true),
        _TvRow('倒计时打开',()=>_addRooms(AppointmentKind.countdown),icon:Icons.timer,translate:true),
        _TvRow('按标签预设',_chooseTag,translate:true,icon:Icons.label_outline),
        _TvRow('从直播间链接添加',_fromLink,icon:Icons.link,translate:true),
        _TvRow('批量操作',()=>_updateView(()=>batch=true),icon:Icons.checklist,translate:true),
        _TvRow('插播设置',()=>_planPolicy(context,widget.s),translate:true,icon:AstraIcons.adjust),
      ] else ...[
        _TvRow('完成批量操作',()=>_updateView(() { batch=false; selected.clear(); }),
            value:'已选 '+chosen.length.toString()+' 项',autofocus:true,firstInPane:true,icon:Icons.done,translate:true),
        _TvRow('全选当前结果',()=>_updateView(()=>selected.addAll(rows.map((item)=>item.id))),translate:true),
        _TvRow('反选',()=>_updateView(() {
          for(final item in rows) { if(!selected.add(item.id)) selected.remove(item.id); }
        }),translate:true),
        if(chosen.isNotEmpty)...[
          _TvRow(_editTitle(chosen),()=>_editBatch(chosen),icon:Icons.edit_outlined),
          _TvRow('暂停所选计划',()=>_modify(chosen,false),translate:true),
          _TvRow('启用所选计划',()=>_modify(chosen,true),translate:true),
          _TvRow('取消所选计划',()=>_modify(chosen,null),translate:true),
        ],
      ],
      _TvRow('筛选',_filterPlans,translate:true,icon:AstraIcons.search,
          value:[_planKinds[type]??'全部类型',if(query.isNotEmpty)query].join(' · ')),
      if(filtered) _TvRow('清空筛选',()=>_updateView(() { type=null; query=''; selected.clear(); }),translate:true),
      if(rows.isEmpty) Padding(padding:const EdgeInsets.all(16),
          child:Text(filtered?'没有匹配的计划':'暂无观看计划')),
    ];
    return PopScope(canPop:!batch,onPopInvokedWithResult:(popped,_) {
      if(!popped && mounted && batch) _updateView(() { batch=false; selected.clear(); });
    },child:_TvLayout(batch?'批量管理预设':'直播间预设',ListView.builder(
      key:ValueKey(batch),itemCount:controls.length+rows.length,itemBuilder:(ctx,index) {
        if(index<controls.length) return controls[index];
        final row=rows[index-controls.length];
        final checked=selected.contains(row.id);
        return _TvRow(row.title,() {
          if(batch) { mark(row); } else { unawaited(_entryActions(row)); }
        },key:ValueKey(row.id),selected:checked,
          icon:batch?(checked?Icons.check_circle:Icons.radio_button_unchecked):
              row.tag!=null?Icons.label_outline:Icons.live_tv,
          value:row.subtitle+(row.enabled?'':' · 暂停'));
      })));
  }
}

extension _TelevisionPlanTargets on _PlanPickerState {
  Widget _televisionTargets(List<Room> rooms,bool Function(Room) supports) {
    final allowed=rooms.where(supports).map((room)=>room.id.key).toList();
    final controls=<Widget>[
      Padding(padding:const EdgeInsets.fromLTRB(16,4,16,10),
        child:Text(_explanation,style:const TextStyle(color:_tvSoft))),
      _TvRow('筛选房间',() async {
        final text=await _TvEditor.of(widget.s).askFor(context,widget.s,'筛选房间','主播、标题、房间号或标签',initial:query);
        if(mounted && text!=null) _updateView(()=>query=text.trim().toLowerCase());
      },autofocus:true,value:query.isEmpty?ClientWords.of(context,'全部房间'):query,icon:AstraIcons.search,translate:true),
      _TvRow('全选当前结果',()=>_updateView(()=>selected.addAll(allowed)),translate:true),
      _TvRow('反选当前结果',()=>_updateView(() {
        for(final id in allowed) { if(!selected.add(id)) selected.remove(id); }
      }),translate:true),
      if(selected.isNotEmpty) ...[
        _TvRow('清空选择',()=>_updateView(selected.clear),translate:true),
        _TvRow('确认目标',save,value:'共 '+selected.length.toString()+' 间，含筛选外已选项',icon:Icons.done,translate:true),
      ],
      if(rooms.isEmpty) const Padding(padding:EdgeInsets.all(16),child:Text('暂无匹配的房间')),
    ];
    return _TvLayout(_planKinds[kind]!+' · 选择目标',ListView.builder(
      itemCount:controls.length+rooms.length,itemBuilder:(ctx,index) {
        if(index<controls.length) return controls[index];
        final room=rooms[index-controls.length];
        final checked=selected.contains(room.id.key);
        return _TvRow(room.name,() {
          if(!checked && !supports(room)) { notice(context,_availability(room));return; }
          _updateView(() { if(!selected.add(room.id.key)) selected.remove(room.id.key); });
        },key:ValueKey(room.id.key),selected:checked,
          icon:checked?Icons.check_circle:Icons.radio_button_unchecked,
          value:supports(room) && room.status!=Broadcast.replay
              ? _siteTitle(widget.s,room.id.source) : _availability(room));
      }));
  }
}
