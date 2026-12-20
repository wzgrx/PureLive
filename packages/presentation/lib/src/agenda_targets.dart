part of '../astra_presentation.dart';

extension _EditPlanTargets on _PlansState {
  bool _onlyLive(List<_PlanEntry> entries)=>entries.every((e)=>
      e.tag!=null || e.appointment?.kind==AppointmentKind.live);

  String _editTitle(List<_PlanEntry> entries)=>_onlyLive(entries)?'修改插播目标':
      entries.every((e)=>e.appointment!=null && e.appointment!.kind!=AppointmentKind.live)
          ?'批量改时':'修改所选计划';

  Future<void> _editBatch(List<_PlanEntry> rows) async {
    if (rows.isEmpty) return;
    if (!_onlyLive(rows)) {
      if (rows.any((r)=>r.appointment==null || r.appointment!.kind==AppointmentKind.live)) {
        notice(context,'请分开选择定时计划和开播插播目标');
        return;
      }
      await change([for(final row in rows) row.appointment!]);
      return;
    }
    final version=agenda.editorVersion;
    final original={for(final row in rows) row.id:row};
    final blocked={
      for(final p in agenda.entries) if(p.kind==AppointmentKind.live) p.id,
      for(final tag in agenda.tagRules.keys) 'tag/'+tag,
    };
    final choices={...original};
    final candidates=<Room>[
      ...library.favorites,...library.history,...RoomQueue(library).read(),?widget.initial,
    ];
    for(final room in candidates) {
      if (!agenda.supports(room)) continue;
      final item=Appointment(room,AppointmentKind.live,0);
      if (blocked.contains(item.id)) continue;
      choices.putIfAbsent(item.id,()=>(id:item.id,title:room.name,enabled:true,
          subtitle:_siteTitle(widget.s,room.id.source)+' · '+room.id.value,tag:null,appointment:item));
    }
    final members=_tagMembers();
    final tags=<String>{...members.keys,...TagDirectory.read(library.preference(TagDirectory.key)).keys};
    for(final tag in tags) {
      final id='tag/'+tag;
      if (blocked.contains(id)) continue;
      choices[id]=(id:id,title:'标签 · '+tag,enabled:true,tag:tag,appointment:null,
          subtitle:'跟随标签变化 · '+(members[tag]??const <Room>[]).where(agenda.supports).length.toString()+' 间');
    }
    final picked=await Navigator.push<Set<String>>(context,MaterialPageRoute<Set<String>>(
      builder:(_)=>_LiveTargets(widget.s,choices.values.toList(),original.keys.toSet(),_agendaTags(library))));
    if (!mounted || picked==null) return;
    final keep=picked.intersection(original.keys.toSet());
    final added=[for (final id in picked) if (!original.containsKey(id)) choices[id]!];
    if (keep.length==original.length && added.isEmpty) return;
    final confirm=await _systemChoice(context,tv,'保存开播插播目标？',['返回','保存'],
        info:'保留 '+keep.length.toString()+' 项，移出 '+(original.length-keep.length).toString()+
            ' 项，新增 '+added.length.toString()+' 项。保留目标维持原来的启用或暂停状态，新增目标立即启用。其他计划不受影响。');
    if (!mounted || confirm!=1) return;
    try {
      agenda.replaceLiveTargets(selected:original.keys.toSet(),keep:keep,
          addRooms:[for(final row in added) if(row.appointment!=null) row.appointment!.room],
          addTags:{for(final row in added) if(row.tag!=null) row.tag!},expectedVersion:version);
      _updateView(selected.clear);
      notice(context,'开播插播目标已更新');
    } on Failure catch (e) {
      notice(context,e.description);
    } catch (_) {
      notice(context,'目标保存失败，原计划已保留');
    }
  }
}

class _LiveTargets extends StatefulWidget {
  const _LiveTargets(this.services,this.entries,this.original,this.tags);
  final Services services;
  final List<_PlanEntry> entries;
  final Set<String> original;
  final Map<String,List<String>> tags;

  @override
  State<_LiveTargets> createState()=>_LiveTargetsState();
}

class _LiveTargetsState extends State<_LiveTargets> {
  late final chosen={...widget.original};
  String query='';
  bool get tv=>widget.services.televisionLayout;
  void toggle(String id) { if(!chosen.add(id)) chosen.remove(id); }

  bool _matches(_PlanEntry item) {
    if (query.isEmpty || (item.title+' '+item.subtitle).toLowerCase().contains(query)) return true;
    final room=item.appointment?.room;
    return room!=null && _matchPlan(room,widget.tags,query);
  }

  Future<void> _filter() async {
    final value=await _TvEditor.of(widget.services).askFor(context,widget.services,
        '筛选插播目标','主播、标题、标签或房间号',initial:query);
    if (mounted && value!=null) setState(()=>query=value.trim().toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final rows=widget.entries.where(_matches).toList();
    final ids=rows.map((r)=>r.id).toList();
    final count=chosen.length.toString();
    final hidden=chosen.length-ids.where(chosen.contains).length;
    final description='已选 '+count+' 项'+(hidden>0?'，其中 '+hidden.toString()+' 项在筛选结果之外':'');
    void submit() {
      if (chosen.isEmpty) {
        notice(context,'请保留至少一个目标。要删除全部，请返回选择取消计划。');
      } else {
        Navigator.pop(context,Set.of(chosen));
      }
    }
    final header=<Widget>[
      if (tv)...[
        _TvRow('筛选目标',_filter,value:query.isEmpty?'全部':query,
            icon:AstraIcons.search,autofocus:true,firstInPane:true,translate:true),
        if (query.isNotEmpty) _TvRow('清空筛选',()=>setState(()=>query=''),translate:true),
        _TvRow('全选当前结果',()=>setState(()=>chosen.addAll(ids)),translate:true),
        _TvRow('反选当前结果',()=>setState(() {for(final id in ids) { toggle(id); }}),translate:true),
        _TvRow('下一步',submit,value:description,icon:Icons.done,translate:true),
      ] else ...[
        _planSearch((v)=>setState(()=>query=v)),
        _choosePlans(ids,chosen,()=>setState((){})),
      ],
      const Padding(padding:EdgeInsets.symmetric(vertical:10,horizontal:10),
          child:Text('取消勾选会移出原目标。已暂停的目标保留暂停状态，新增目标默认启用。')),
      if (rows.isEmpty) const Padding(padding:EdgeInsets.all(16),child:Text('没有匹配的目标')),
    ];
    final list=ListView.builder(padding:const EdgeInsets.all(12),
        itemCount:header.length+rows.length,itemBuilder:(ctx,index) {
      if (index<header.length) return header[index];
      final row=rows[index-header.length];
      final checked=chosen.contains(row.id);
      final state=widget.original.contains(row.id)?(row.enabled?'已启用':'已暂停'):'新增';
      void mark()=>setState(()=>toggle(row.id));
      final detail=state+' · '+row.subtitle;
      if (tv) return _TvRow(row.title,mark,key:ValueKey(row.id),value:detail,selected:checked,
          icon:checked?Icons.check_circle:Icons.radio_button_unchecked);
      return CheckboxListTile(key:ValueKey(row.id),title:Text(row.title),
          subtitle:Text(detail),value:checked,onChanged:(_)=>mark());
    });
    if (tv) return TelevisionSettings.page('修改开播插播目标',list);
    return Scaffold(appBar:AppBar(title:const Text('修改开播插播目标')),
      bottomNavigationBar:SafeArea(top:false,child:Padding(padding:const EdgeInsets.all(12),
        child:FilledButton(onPressed:chosen.isEmpty?null:submit,child:Text('下一步 · '+description)))),
      body:SafeArea(bottom:false,child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),child:list))));
  }
}
