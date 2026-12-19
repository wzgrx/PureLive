part of '../astra_presentation.dart';

Future<void> _manageLabels(BuildContext context,Services s,FollowWork work)=>
    Navigator.push<void>(context,MaterialPageRoute<void>(builder:(_)=>_TagManager(s,work)));

Map<String,String> _knownTags(Library store,Map<String,List<String>> memberships) {
  final names=TagDirectory.read(store.preference(TagDirectory.key));
  for(final tags in memberships.values) {
    for(final tag in tags) { names.putIfAbsent(tag,()=>''); }
  }
  return names;
}

Map<String,int> _tagCounts(Iterable<Room> rooms,Map<String,List<String>> labels) {
  final counts=<String,int>{};
  for(final room in rooms) {
    for(final tag in labels[room.id.key]??const <String>[]) {
      counts[tag]=(counts[tag]??0)+1;
    }
  }
  return counts;
}

Future<(String,String)?> _editTag(BuildContext context,Services s,Map<String,String> labels,
    {String? previous,bool special=false}) {
  final title=special?'新建特别关注标签':previous==null?'新建标签':'编辑标签';
  var name=previous??(special?'特别关注':''),note=labels[previous]??'';
  String? error;
  return showDialog<(String,String)>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,draw) {
    void save() {
      final key=name.trim();
      if(key.isEmpty || key.contains('\u0000')) { draw(()=>error='请输入标签名称');return; }
      if(key!=previous && labels.containsKey(key)) { draw(()=>error='已存在同名标签');return; }
      Navigator.pop(ctx,(key,note.trim()));
    }
    if(s.televisionLayout) {
      Future<void> change(bool description) async {
        final initial=description?note:name;
        final text=await _TvEditor.of(s).askFor(ctx,s,description?'标签说明':'标签名称',
            description?'可留空':'输入便于识别的名称',initial:initial,
            limit:math.max(description?40:15,initial.length));
        if(ctx.mounted && text!=null) draw(() {
          if(description) { note=text; } else { name=text; error=null; }
        });
      }
      return Dialog(backgroundColor:_tvPanel,child:ConstrainedBox(
        constraints:const BoxConstraints(maxWidth:630),
        child:SingleChildScrollView(padding:const EdgeInsets.all(16),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(title,
                style:const TextStyle(color:_tvInk,fontSize:22,fontWeight:FontWeight.bold)),
            const SizedBox(height:12),
            _TvRow('标签名称',()=>change(false),translate:true,autofocus:true,icon:Icons.edit_outlined,
                value:name.isEmpty?'填写标签名称':name),
            if(error!=null) Text(error!,style:const TextStyle(color:_tvInk)),
            _TvRow('标签说明',()=>change(true),value:note.isEmpty?'选填':note,translate:true),
            _TvRow('保存',save,translate:true,icon:Icons.check),
            _TvRow('取消',()=>Navigator.pop(ctx),translate:true,icon:Icons.close),
          ]))));
    }
    return AlertDialog(scrollable:true,title:Text(title),
      content:SizedBox(width:440,child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextFormField(initialValue:name,autofocus:true,maxLength:math.max(15,previous?.length??0),
            textInputAction:TextInputAction.next,decoration:InputDecoration(labelText:'标签名称',errorText:error),
            onChanged:(text) { name=text; if(error!=null) draw(()=>error=null); }),
        TextFormField(initialValue:note,maxLength:math.max(40,labels[previous]?.length??0),maxLines:2,
            decoration:const InputDecoration(labelText:'标签说明'),onChanged:(text)=>note=text),
      ])),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:save,child:const AstraText('保存')),
      ]);
  }));
}

class _TagManager extends StatefulWidget {
  const _TagManager(this.s,this.work);
  final Services s;
  final FollowWork work;
  @override State<_TagManager> createState()=>_TagManagerState();
}

class _TagManagerState extends State<_TagManager> {
  Library get store=>widget.s.library;
  bool get tv=>widget.s.televisionLayout;
  late Map<String,String> entries;
  late Map<String,List<String>> assignments;
  late Map<String,int> counts;

  @override
  void initState() { super.initState(); _read(); }

  void _read() {
    assignments=RoomOrdering.labels(store);
    entries=_knownTags(store,assignments);
    counts=_tagCounts(store.favorites,assignments);
  }

  void _save(Map<String,String> next,{String? oldName,String? newName,
      Set<String> add=const {},Set<String> remove=const {}}) {
    try {
      widget.work.commitLabel(before:oldName,after:newName,directory:next,add:add,remove:remove);
    } on Failure catch(e) { notice(context,e.description); return; }
    catch (_) { notice(context,'保存失败，请刷新后重试'); return; }
    if(oldName!=newName || add.isNotEmpty || remove.isNotEmpty) widget.s.agenda.reload();
    if(mounted) setState(_read);
  }

  Future<void> _edit([String? previous]) async {
    final result=await _editTag(context,widget.s,entries,previous:previous);
    if(!mounted || result==null) return;
    final (name,note)=result;
    if(previous!=name && widget.s.agenda.tagRules.containsKey(name)) {
      notice(context,'已有同名的标签开播规则，请先在观看计划中处理');
      return;
    }
    final next=<String,String>{};
    for(final item in entries.entries) {
      if(item.key==previous) { next[name]=note; } else { next[item.key]=item.value; }
    }
    if(previous==null) next[name]=note;
    _save(next,oldName:previous,newName:name);
  }

  void _move(int from,int to) {
    final ordered=entries.entries.toList();
    if(from==to || from<0 || from>=ordered.length) return;
    final item=ordered.removeAt(from);
    ordered.insert(to.clamp(0,ordered.length),item);
    _save(Map.fromEntries(ordered));
  }

  Future<void> _delete(String name) async {
    final count=counts[name]??0;
    final selected=alertNames(store,'liveAlertTagIds');
    final stop=selected.contains(name) && selected.length==1 &&
        alertNames(store,'liveAlertRoomKeys').isEmpty && store.preference('liveAlertEnabled')==true;
    final confirm=await _systemChoice(context,tv,'删除「'+name+'」？',['取消','删除标签'],info:[
      '将从 '+count.toString()+' 个已关注的直播间及其他已标记房间移除此标签，保留关注和观看记录。',
      if(widget.s.agenda.tagRules.containsKey(name)) '此标签的开播计划将一并删除。',
      if(stop) '这是开播提醒的最后一个筛选条件，删除后会暂停提醒。',
      '会移除相关的换台优先级。仅使用这个标签的刷新计划会暂停。',
    ].join('\n'));
    if(!mounted || confirm!=1) return;
    _save({...entries}..remove(name),oldName:name);
  }

  Future<void> _members(String name) async {
    final assigned={for(final room in store.favorites)
      if(assignments[room.id.key]?.contains(name)==true) room.id.key};
    final selected=await Navigator.push<Set<String>>(context,MaterialPageRoute(
        builder:(_)=>_TagMembers(widget.s,name,entries[name]??'',assigned)));
    if(!mounted || selected==null) return;
    _save(entries,oldName:name,newName:name,add:selected.difference(assigned),remove:assigned.difference(selected));
  }

  Future<void> _actions(int index) async {
    final name=entries.keys.elementAt(index);
    final actions=['查看和调整成员','编辑标签',if(index>0) '置顶',if(index>0)'上移',
      if(index+1<entries.length)'下移','删除标签'];
    final picked=await _systemChoice(context,tv,name,actions,info:entries[name]);
    if(picked==null || !mounted) return;
    switch(actions[picked]) {
      case '查看和调整成员': await _members(name);
      case '编辑标签': await _edit(name);
      case '置顶': _move(index,0);
      case '上移': _move(index,index-1);
      case '下移': _move(index,index+1);
      case '删除标签': await _delete(name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list=entries.keys.toList();
    Widget row(int index) {
      final name=list[index];
      final detail=[(counts[name]??0).toString()+' 间',if(entries[name]!.isNotEmpty) entries[name]!].join(' · ');
      final colors=Theme.of(context).colorScheme;
      final tones=[colors.primary,colors.secondary,colors.tertiary,colors.onSurfaceVariant];
      final n=name.runes.fold<int>(0,(hash,c)=>(hash*31+c)&0xffff);
      final dot=ExcludeSemantics(child:DecoratedBox(decoration:BoxDecoration(
          shape:BoxShape.circle,color:tones[n%tones.length],
          border:Border.all(color:tv?_tvInk:colors.surface,width:1)),child:const SizedBox.square(dimension:12)));
      if(tv) return _TvRow(name,()=>_actions(index),key:ValueKey(name),leading:dot,
          value:(counts[name]??0).toString()+' 间 · 编辑与排序',held:()=>_edit(name));
      final wide=MediaQuery.sizeOf(context).width>=MediaQuery.textScalerOf(context).scale(16)*23;
      return ListTile(key:ValueKey(name),
        leading:ReorderableDragStartListener(index:index,
            child:const SizedBox(width:32,height:48,child:Icon(Icons.drag_indicator,semanticLabel:'拖动排序'))),
        minLeadingWidth:32,horizontalTitleGap:8,
        title:Row(children:[dot,const SizedBox(width:8),
          Expanded(child:Text(name,maxLines:1,overflow:TextOverflow.ellipsis))]),
        subtitle:Text(detail,maxLines:2,overflow:TextOverflow.ellipsis),
        trailing:Row(mainAxisSize:MainAxisSize.min,children:[
          if (wide) ...[
            IconButton(tooltip:index==0?'已在首位':'移至首位',onPressed:index==0?null:()=>_move(index,0),
              icon:Icon(index==0?Icons.push_pin:Icons.push_pin_outlined)),
            IconButton(tooltip:'编辑标签',onPressed:()=>_edit(name),icon:const Icon(Icons.edit_outlined)),
          ],
          IconButton(tooltip:'标签操作',onPressed:()=>_actions(index),icon:const Icon(Icons.more_vert)),
        ]),
        onTap:()=>_members(name));
    }
    if(tv) return _TvLayout('标签管理',ListView.builder(itemCount:list.length+1,
        itemBuilder:(_,i)=>i==0?_TvRow('新建标签',()=>_edit(),translate:true,autofocus:true,icon:Icons.add):row(i-1)));
    return Scaffold(appBar:AppBar(title:const AstraText('标签管理'),actions:[
      IconButton(tooltip:'新建标签',onPressed:()=>_edit(),icon:const Icon(Icons.add)),
    ]),body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
      child:list.isEmpty?Center(child:FilledButton.icon(onPressed:()=>_edit(),
        icon:const Icon(Icons.add),label:const AstraText('新建标签'))):
        ReorderableListView.builder(buildDefaultDragHandles:false,itemCount:list.length,
            onReorderItem:_move,itemBuilder:(_,i)=>row(i))))));
  }
}

class _TagMembers extends StatefulWidget {
  const _TagMembers(this.s,this.name,this.description,this.current);
  final Services s;
  final String name,description;
  final Set<String> current;
  @override State<_TagMembers> createState()=>_TagMembersState();
}

class _TagMembersState extends State<_TagMembers> {
  late final selected={...widget.current};
  late final rooms=widget.s.library.favorites;
  String query='';
  bool edit=false;
  void toggle(String key)=>setState(() { if(!selected.add(key)) selected.remove(key); });
  void apply() {
    if(edit) { Navigator.pop(context,selected); } else { setState(()=>edit=true); }
  }
  @override
  Widget build(BuildContext context) {
    final tv=widget.s.televisionLayout;
    final list=[for(final room in rooms)
      if((edit || selected.contains(room.id.key)) &&
          (query.isEmpty || [room.name,room.id.key,room.title].join(' ').toLowerCase().contains(query))) room];
    final action=edit?'保存成员':'调整成员';
    final tools=[
      if(widget.description.isNotEmpty) Padding(padding:const EdgeInsets.all(12),child:Text(widget.description)),
      if(tv) _TvRow(action,apply,value:'已选 '+selected.length.toString()+' 间',autofocus:true),
      Padding(padding:const EdgeInsets.all(12),child:TextField(
        decoration:const InputDecoration(hintText:'主播、标题或房间号',prefixIcon:Icon(AstraIcons.search)),
        onChanged:(value)=>setState(()=>query=value.trim().toLowerCase()))),
      if(edit) _choosePlans(list.map((room)=>room.id.key),selected,()=>setState((){})),
      if(list.isEmpty) Padding(padding:const EdgeInsets.all(16),
          child:Text(edit?'没有匹配的关注':'此标签下暂无匹配的房间')),
    ];
    final body=ListView.builder(itemCount:tools.length+list.length,itemBuilder:(ctx,i) {
      if(i<tools.length) return tools[i];
      final room=list[i-tools.length];
      final checked=selected.contains(room.id.key);
      final subtitle=_siteTitle(widget.s,room.id.source)+' · '+room.title;
      void tap() {
        if(edit) { toggle(room.id.key); } else { setState(()=>edit=true); }
      }
      if(tv) return _TvRow(room.name,tap,value:subtitle,selected:edit && checked,
          icon:!edit?Icons.person_outline:checked?Icons.check_circle:Icons.radio_button_unchecked);
      return ListTile(onTap:tap,leading:_portraitImage(widget.s.covers,room.avatar,42),
        title:Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis),
        subtitle:Text(subtitle,maxLines:1,overflow:TextOverflow.ellipsis),
        trailing:edit?Checkbox(value:checked,onChanged:(_)=>tap()):const Icon(Icons.chevron_right));
    });
    if(tv) return _TvLayout(widget.name,body);
    return Scaffold(appBar:AppBar(title:Text(widget.name),actions:[
      TextButton(onPressed:apply,child:Text(action)),
    ]),body:SafeArea(child:body));
  }
}

/// A single room edits its complete selection. Batch changes are additive
/// or subtractive, leaving every other label on each room untouched.
Future<bool> _assignTags(BuildContext context,Services s,Set<String> ids,
    {bool? remove,List<Room> follow=const []}) async {
  if(ids.isEmpty) return false;
  final store=s.library;
  final memberships=RoomOrdering.labels(store);
  final directory=_knownTags(store,memberships);
  final total=_tagCounts(store.favorites,memberships);
  final counts=<String,int>{};
  for(final key in ids) {
    for(final label in memberships[key]??const <String>[]) {
      counts[label]=(counts[label]??0)+1;
    }
  }
  final single=remove==null && ids.length==1;
  final initial=single?counts.keys.toSet():<String>{};
  final checked={...initial};
  final created=<String,String>{};
  final tv=s.televisionLayout;
  String query='';
  if(remove==true && counts.isEmpty) { notice(context,'所选房间没有可移除的标签');return false; }
  final confirmed=await _roomSheet<bool>(context,StatefulBuilder(builder:(ctx,draw) {
    final visible=directory.keys.where((name)=>(remove!=true || counts.containsKey(name)) &&
        (query.isEmpty || name.toLowerCase().contains(query) ||
            directory[name]!.toLowerCase().contains(query))).toList();
    final ink=tv?_tvInk:Theme.of(ctx).colorScheme.onSurface;
    final title=follow.isNotEmpty?'关注并设置标签':single?'设置房间标签':(remove==true?'批量移除标签':'批量添加标签');
    Future<void> create() async {
      final result=await _editTag(ctx,s,directory);
      if(!ctx.mounted || result==null) return;
      draw(() {
        created[result.$1]=result.$2;
        directory[result.$1]=result.$2;
        checked.add(result.$1);
      });
    }
    final header=<Widget>[
      Text(title,style:TextStyle(color:ink,fontSize:21,fontWeight:FontWeight.bold)),
      Text('已选 '+checked.length.toString()+' 个标签 · '+ids.length.toString()+' 个房间',
          style:TextStyle(color:ink)),
      if(tv) _TvRow('保存',()=>Navigator.pop(ctx,true),translate:true,autofocus:true,icon:Icons.done),
      if(remove!=true) _systemLine(tv,'新建标签',create,icon:Icons.add),
      if(directory.length>6) Padding(padding:const EdgeInsets.symmetric(vertical:8),child:TextField(
          style:TextStyle(color:ink),decoration:InputDecoration(hintText:'搜索名称或说明',
            hintStyle:TextStyle(color:ink.withValues(alpha:.7)),prefixIcon:const Icon(AstraIcons.search)),
          onChanged:(v)=>draw(()=>query=v.trim().toLowerCase()))),
      if(visible.isEmpty) Padding(padding:const EdgeInsets.all(14),
          child:Text(directory.isEmpty?'新建第一个标签':'没有匹配的标签',style:TextStyle(color:ink))),
    ];
    final list=ListView.builder(padding:const EdgeInsets.fromLTRB(16,14,16,10),
        itemCount:header.length+visible.length,itemBuilder:(panel,i) {
      if(i<header.length) return header[i];
      final label=visible[i-header.length];
      void toggle()=>draw(() { if(!checked.add(label)) checked.remove(label); });
      final tally=(total[label]??0).toString()+' 间关注';
      if(tv) return _TvRow(label+' · '+tally,toggle,key:ValueKey(label),toggled:checked.contains(label));
      final detail=[tally,if(!single) '所选中已设置 '+(counts[label]??0).toString()+' 间',
        if(directory[label]!.isNotEmpty)directory[label]!].join(' · ');
      return CheckboxListTile(key:ValueKey(label),title:Text(label),
          subtitle:detail.isEmpty?null:Text(detail),value:checked.contains(label),onChanged:(_)=>toggle());
    });
    return ColoredBox(color:tv?_tvPanel:Theme.of(ctx).colorScheme.surface,
      child:Column(children:[
        Expanded(child:list),
        Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:8),child:OverflowBar(
          spacing:8,alignment:MainAxisAlignment.end,children:[
            TextButton(onPressed:()=>Navigator.pop(ctx),child:AstraText('取消',style:TextStyle(color:ink))),
            FilledButton(onPressed:single || checked.isNotEmpty?()=>Navigator.pop(ctx,true):null,
                child:Text(follow.isNotEmpty?'关注并保存':remove==true?'移除标签':'保存')),
          ])),
      ]));
  }),label:'取消标签修改');
  if(!context.mounted || confirmed!=true) return false;
  final additions=remove==true?<String>{}:checked.difference(initial);
  final deletions=remove==true?checked:initial.difference(checked);
  if(additions.isEmpty && deletions.isEmpty) return false;
  try {
    if(store is TagLibrary) {
      (store as TagLibrary).assignTags(ids,add:additions,remove:deletions,follow:follow,
          created:{for(final name in additions) if(created.containsKey(name)) name:created[name]!});
    } else {
      if(follow.isNotEmpty) return false;
      for(final label in additions) { store.setTags(ids,label,remove:false); }
      for(final label in deletions) { store.setTags(ids,label,remove:true); }
    }
    if(s.agenda.tagRules.isNotEmpty) s.agenda.reload();
    return true;
  } catch (_) {
    if(context.mounted) notice(context,'标签保存失败，请重试');
    return false;
  }
}

/// Binding changes the role of a label, never its name or existing members.
Future<bool> _bindSpecial(BuildContext context,Services s) async {
  final tv=s.televisionLayout,store=s.library;
  final memberships=RoomOrdering.labels(store);
  final directory=_knownTags(store,memberships);
  final counts=_tagCounts(store.favorites,memberships);
  final previous=RoomOrdering.read(store).special;
  var query='';
  final result=await _roomSheet<(String,String?)>(context,StatefulBuilder(builder:(ctx,draw) {
    Future<void> create() async {
      final fresh=await _editTag(ctx,s,directory,special:true);
      if (fresh!=null && ctx.mounted) Navigator.pop(ctx,(fresh.$1,fresh.$2));
    }
    final visible=directory.keys.where((name)=>name.toLowerCase().contains(query)).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Padding(padding:const EdgeInsets.fromLTRB(16,16,16,4),child:Text('绑定特别关注标签',
          style:Theme.of(ctx).textTheme.titleLarge)),
      if (directory.length>8) Padding(padding:const EdgeInsets.all(12),child:TextField(
        decoration:const InputDecoration(hintText:'按标签名称查找',prefixIcon:Icon(AstraIcons.search)),
        onChanged:(value)=>draw(()=>query=value.trim().toLowerCase()))),
      Expanded(child:visible.isEmpty?Center(child:Text(directory.isEmpty?'新建标签后即可绑定':'没有匹配的标签')):
        ListView.builder(itemCount:visible.length,itemBuilder:(row,i) {
          final name=visible[i],selected=name==previous;
          final amount=(counts[name]??0).toString()+' 间关注';
          void choose()=>Navigator.pop<(String,String?)>(ctx,(name,null));
          if(tv) return _TvRow(name,choose,selected:selected,value:amount,autofocus:i==0,
              icon:selected?Icons.check:null);
          return ListTile(title:Text(name),subtitle:Text(amount),selected:selected,onTap:choose,
            trailing:selected?const Icon(Icons.check):null);
        })),
      const Divider(),
      _systemLine(tv,'新建特别关注标签',create,icon:Icons.add),
    ]);
  }),label:'关闭特别关注标签');
  if (result==null || !context.mounted) return false;
  final (name,note)=result;
  if (name==previous && note==null) return false;
  try {
    final prefs=RoomOrdering.read(store);
    final current=_knownTags(store,RoomOrdering.labels(store));
    if (prefs.special!=previous || current.containsKey(name)!=(note==null)) {
      notice(context,'标签列表已变化，请重新选择');
      return false;
    }
    if (note!=null) {
      if (current.length>=10000) throw const Failure(Problem.unavailable,'标签数量已达上限');
      current[name]=note;
    }
    savePreferenceGroup(store,{
      RoomOrdering.key:{...prefs.encode(),'specialTagId':name},
      if(note!=null) TagDirectory.key:TagDirectory.encode(current),
    });
    return true;
  } catch(e) {
    notice(context,e is Failure?e.description:'绑定失败，请重新选择');
    return false;
  }
}
