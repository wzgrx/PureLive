part of '../astra_presentation.dart';

/// A draft belongs to the dialog. Changing a source or a keyword only
/// changes the visible slice. Identical rooms across shelves count once.
Future<List<Room>?> _pickStoredRooms(BuildContext context,Services s,{
    required bool Function(Room) eligible,required int capacity,
    bool one=false, bool history=false, List<Room> current=const [],
    String title='批量选择直播间',bool currentOnly=false}) {
  if (currentOnly && current.isEmpty) return Future.value(null);
  final picker=_StoredRooms(s,eligible,capacity,one,history,current,title,currentOnly);
  if(s.televisionLayout || MediaQuery.sizeOf(context).width>=700) {
    return showDialog<List<Room>>(context:context,builder:(ctx)=>Dialog(
        clipBehavior:Clip.antiAlias,backgroundColor:s.televisionLayout?_tvPanel:null,
        child:SizedBox(width:820,height:650,child:picker)));
  }
  return showModalBottomSheet<List<Room>>(context:context,isScrollControlled:true,
      useSafeArea:true,builder:(ctx)=>Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(ctx).bottom),
        child:FractionallySizedBox(heightFactor:.92,child:picker)));
}

class _StoredRooms extends StatefulWidget {
  const _StoredRooms(this.s,this.eligible,this.capacity,this.one,this.history,this.current,this.title,this.currentOnly);
  final Services s;
  final bool Function(Room) eligible;
  final int capacity;
  final bool one,history,currentOnly;
  final List<Room> current;
  final String title;
  @override State<_StoredRooms> createState()=>_StoredRoomsState();
}

class _StoredRoomsState extends State<_StoredRooms> {
  Services get s=>widget.s;
  bool get tv=>s.televisionLayout;
  final chosen=<RoomId,Room>{};
  final filter=TextEditingController();
  final scroll=ScrollController();
  late final labels=RoomOrdering.labels(s.library);
  late final platforms={for(final site in s.catalog.all) site.id:site.title};
  late final shelves=<String,List<Room>>{
    if(!widget.currentOnly) '关注':_dedupe(s.library.favorites),
    if(!widget.currentOnly) '历史':_dedupe(s.library.history),
    if(widget.current.isNotEmpty) '当前列表':_dedupe(widget.current),
  };
  late String source=widget.currentOnly?'当前列表':widget.history?'历史':'关注';
  bool reviewing=false;
  String keyword='';

  List<Room> _dedupe(Iterable<Room> rooms) {
    final seen=<RoomId>{};
    return [for(final room in rooms) if(widget.eligible(room) && seen.add(room.id)) room];
  }
  List<Room> get _visible {
    if(reviewing) return chosen.values.toList();
    return shelves[source]!.where((r)=>keyword.isEmpty || [
      r.name,r.title,r.id.value,r.id.source,platforms[r.id.source]??'',
      ...?labels[r.id.key],
    ].any((term)=>term.toLowerCase().contains(keyword))).toList();
  }

  @override
  void dispose() { filter.dispose(); scroll.dispose(); super.dispose(); }

  void _reset() {
    setState((){});
    if(scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> _source() async {
    final list=shelves.keys.toList();
    final index=await _systemChoice(context,tv,'来源列表',[
      for(final key in list) key+' · '+shelves[key]!.length.toString(),
    ],selected:list.indexOf(source));
    if(!mounted || index==null) return;
    source=list[index];
    reviewing=false;
    _reset();
  }

  Future<void> _search() async {
    final value=await _TvEditor.of(s).askFor(context,s,'筛选直播间','主播、标题、标签、平台或房间号',
        initial:filter.text);
    if(!mounted || value==null) return;
    filter.text=value;
    keyword=value.trim().toLowerCase();
    reviewing=false;
    _reset();
  }

  void _toggle(Room room) {
    if(widget.one) { Navigator.pop(context,[room]);return; }
    setState(() {
      if(chosen.remove(room.id)==null) chosen[room.id]=room;
      if(chosen.isEmpty) reviewing=false;
    });
  }

  Future<void> _bulk(List<Room> visible) async {
    final choice=await _systemChoice(context,tv,'当前筛选结果 · '+visible.length.toString()+' 间',
        ['全选','反选','取消选择'],info:'只修改当前结果，保留其他列表已选的房间。');
    if(choice==null || !mounted) return;
    setState(() {
      for(final room in visible) {
        if(choice==2 || choice==1 && chosen.containsKey(room.id)) {
          chosen.remove(room.id);
        } else {
          chosen.putIfAbsent(room.id,()=>room);
        }
      }
      if(chosen.isEmpty) reviewing=false;
    });
  }

  void _review() {
    reviewing=!reviewing;
    _reset();
  }

  Widget _actions(List<Room> visible) {
    final overflow=chosen.length-widget.capacity;
    final canSave=overflow<=0 && chosen.isNotEmpty;
    final color=tv?_tvInk:Theme.of(context).colorScheme.onSurface;
    Widget action(String name,VoidCallback? tap,{bool first=false})=>TextButton(
        autofocus:first,onPressed:tap,
        style:TextButton.styleFrom(foregroundColor:color,disabledForegroundColor:color.withValues(alpha:.48),
            minimumSize:Size(64,tv?54:46)),child:Text(name));
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        Expanded(child:Text(widget.title,maxLines:1,overflow:TextOverflow.ellipsis,
            style:TextStyle(fontWeight:FontWeight.bold,fontSize:20,color:color))),
        IconButton(tooltip:'取消',onPressed:()=>Navigator.pop(context),color:color,icon:const Icon(Icons.close)),
      ]),
      if(!tv && !reviewing) TextField(controller:filter,
          textInputAction:TextInputAction.search,decoration:InputDecoration(hintText:'主播、标题、标签或房号',
            prefixIcon:const Icon(AstraIcons.search),suffixIcon:keyword.isEmpty?null:IconButton(
              tooltip:'清空筛选',onPressed:(){filter.clear(); keyword='';_reset();},icon:const Icon(Icons.clear))),
          onChanged:(v){ keyword=v.trim().toLowerCase();_reset(); }),
      SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
        if (!widget.currentOnly) action(source+' ▾',_source,first:tv),
        if(tv) action(keyword.isEmpty?'筛选':'修改筛选',_search,first:widget.currentOnly),
        if(!widget.one) ...[
          action('选择操作',visible.isEmpty?null:()=>_bulk(visible)),
          action(reviewing?'返回结果':'已选 '+chosen.length.toString(),chosen.isEmpty?null:_review),
          FilledButton(onPressed:canSave?()=>Navigator.pop(context,chosen.values.toList()):null,
              child:const AstraText('确认')),
        ],
      ])),
      if(tv && keyword.isNotEmpty && !reviewing) Text('筛选 · '+filter.text,
          maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_tvSoft)),
      if(overflow>0) Text('剩余 '+widget.capacity.toString()+' 个位置，请减少 '+overflow.toString()+' 间',
          style:TextStyle(color:tv?_tvInk:Theme.of(context).colorScheme.error)),
    ]);
  }
  @override
  Widget build(BuildContext context) {
    final list=_visible;
    return SafeArea(child:Padding(padding:const EdgeInsets.all(12),child:LayoutBuilder(builder:(ctx,bounds)=>
      Column(children:[
        ConstrainedBox(constraints:BoxConstraints(maxHeight:bounds.maxHeight*.58),
            child:SingleChildScrollView(child:_actions(list))),
        Expanded(child:list.isEmpty?Center(child:Text(keyword.isEmpty?'该来源没有可选房间，请更换来源':'没有匹配房间',
            style:TextStyle(color:tv?_tvSoft:null))):ListView.builder(controller:scroll,itemCount:list.length,
          itemBuilder:(ctx,index) {
            final room=list[index];
            final description=_profileLabel(s,room);
            final checked=chosen.containsKey(room.id);
            if(tv) return _TvRow(room.name,()=>_toggle(room),key:ValueKey(room.id),
                leading:_ProfileMark(s,room),value:description,selected:checked,
                icon:widget.one?null:checked?Icons.check_circle:Icons.radio_button_unchecked);
            return ListTile(key:ValueKey(room.id),onTap:()=>_toggle(room),leading:_ProfileMark(s,room),
              selected:checked,title:Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis),
              subtitle:Text(description,maxLines:1,overflow:TextOverflow.ellipsis),
              trailing:widget.one?const Icon(Icons.chevron_right):
                  Checkbox(value:checked,onChanged:(_)=>_toggle(room)));
          })),
      ]))));
  }
}

/// Always recompute capacity against the latest saved list after confirmation.
Future<void> _queueAppend(BuildContext context,Services s,Iterable<Room> rooms) async {
  final requested=rooms.toList();
  final queue=RoomQueue(s.library);
  try {
    final pending=queue.preview(requested);
    if(pending.rooms.isEmpty) {
      notice(context,pending.repeated>0?'所选房间已经在列表中':'没有可轮播的房间');
      return;
    }
    if(pending.excess>0) {
      notice(context,'轮播列表上限为 100 间，请减少 '+pending.excess.toString()+' 间');
      return;
    }
    final first=pending.rooms.first;
    final ok=await _systemChoice(context,s.televisionLayout,'加入轮播列表？',['取消','确认加入'],
        info:[if(pending.rooms.length==1) first.name+' · '+_profileLabel(s,first),
          pending.summary,'已有 '+pending.existing.toString()+' 间，按所选顺序追加。'].join('\n'));
    if(ok!=1 || !context.mounted) return;
    final added=queue.add(pending.rooms);
    notice(context,added.rooms.isEmpty?'所选房间已经在列表中':added.summary);
  } on FormatException catch(e) {
    if(context.mounted) notice(context,e.message);
  } catch (_) {
    if(context.mounted) notice(context,'轮播列表保存失败');
  }
}
