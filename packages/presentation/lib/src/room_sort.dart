part of '../astra_presentation.dart';

/// Receives a snapshot of the visible category, independent of pagination.
/// Only a separately saved manual edit changes the persisted follow sequence.
Future<bool> _roomOrder(BuildContext context,Services services,String list,Set<String> shown,
    {required Iterable<Room> snapshot,bool specialOnly=false,VoidCallback? toggleSpecial,String? filter,void Function(String,KeywordScope)? setFilter}) async {
  final store = services.library;
  final current = RoomOrdering.read(store);
  final loaded=[for (final room in snapshot) if (shown.contains(room.id.key)) room];
  final tv=services.televisionLayout;
  final options = RoomOrder.values.toList();
  final actions = [
    for (final v in options)
      v==RoomOrder.legacy && list=='history'?'最近观看':
          v==RoomOrder.special?ClientWords.of(context,'优先「{name}」',args:{'name':current.special}):
          v==RoomOrder.manual && list=='favorites'?'手动调整并保存关注顺序':v.title,
    if (toggleSpecial!=null) specialOnly?'显示全部关注':'只看特别关注',
    if (setFilter!=null) filter?.isNotEmpty==true?'清除关键词筛选':'按关键词筛选当前列表',
    '绑定特别关注标签 · '+current.special,
    if (loaded.isNotEmpty) '批量整理房间',
  ];
  final choice = await _systemChoice(context,tv,'排序与标签',actions,
    selected:options.indexOf(current.order(list)),
    info:(const {'popular','category','search'}.contains(list)?
      '继续加载时保持已有房间的位置。再次选择排序可重排全部已加载结果。':'')+
      '观看时长只统计本机有起止记录的时段，缺失值排在末尾。手动调整关注顺序需另行保存。');
  if (choice==null || !context.mounted) return false;
  if (choice<options.length) {
    if (list=='favorites' && options[choice]==RoomOrder.manual) return _manualOrder(context,store,shown,tv:tv);
    RoomOrdering.read(store).setOrder(store,list,options[choice]);
    return true;
  }
  var offset = choice-options.length;
  if (toggleSpecial!=null) {
    if (offset==0) { toggleSpecial(); return true; }
    offset--;
  }
  if (setFilter!=null && offset==0) {
    if (filter?.isNotEmpty==true) {
      setFilter('',KeywordScope.all);
      return true;
    }
    final field = await _systemChoice(context,services.televisionLayout,'关键词范围',
        [for(final scope in KeywordScope.values) scope.label]);
    if (field==null || !context.mounted) return false;
    final scope = KeywordScope.values[field];
    final term = await _TvEditor.of(services).askFor(context,services,'筛选当前列表',scope.label);
    if (term==null || !context.mounted) return false;
    setFilter(term.trim(),scope);
    return true;
  }
  if (setFilter!=null) offset--;
  if (offset==0) return _bindSpecial(context,services);
  final picked=await _pickStoredRooms(context,services,eligible:(r)=>shown.contains(r.id.key),
      capacity:shown.length,current:loaded,currentOnly:true,title:'选择要整理的房间');
  if (picked==null || picked.isEmpty || !context.mounted) return false;
  return _organizeSelection(context,services,picked,favorites:list=='favorites');
}

Future<bool> _organizeSelection(BuildContext context,Services s,List<Room> picked,{required bool favorites}) async {
  final ids={for(final row in picked) row.id.key};
  final store=s.library,tv=s.televisionLayout;
  final label=RoomOrdering.read(store).special;
  final count=ids.length.toString();
  final choice=await _roomSheet<int>(context,Builder(builder:(ctx) {
    Widget group(String text)=>Semantics(header:true,child:Padding(
        padding:const EdgeInsets.symmetric(horizontal:12,vertical:10),
        child:Text(text,style:Theme.of(ctx).textTheme.titleMedium)));
    Widget action(String title,int index,IconData icon)=>_systemLine(tv,title,()=>Navigator.pop(ctx,index),first:index==0,icon:icon);
    return ListView(padding:const EdgeInsets.all(16),children:[
      Text('整理已选 '+count+' 间房间',style:Theme.of(ctx).textTheme.titleLarge),
      group('标签'),
      action('添加标签',0,Icons.label_outline),
      action('移除标签',1,Icons.label_off_outlined),
      action('加入「'+label+'」',2,Icons.star_outline),
      action('移出「'+label+'」',3,Icons.remove_circle_outline),
      if (favorites && ids.length>1 && store is FollowArrangement) ...[
        const Divider(),group('关注顺序'),action('调整所选房间顺序',4,Icons.sort),
      ],
      if (picked.any(RoomQueue.eligible))
        action('加入轮播列表',6,Icons.playlist_add),
      if (picked.any((r)=>FollowIdentity.followed(store,r)))
        action('批量取消关注',7,Icons.playlist_remove),
      const Divider(),action('取消',5,Icons.close),
    ]);
  }),label:'关闭批量整理');
  if (choice==null || choice==5 || !context.mounted) return false;
  if (choice==6) {
    await _queueAppend(context,s,picked);
    return false;
  }
  if (choice==7) {
    return _organize(context,s,rooms:picked,remove:true,selected:ids);
  }
  if (choice<2) return _assignTags(context,s,ids,remove:choice==1);
  if (choice==4) return _manualOrder(context,store,ids,tv:tv);
  final remove=choice==3;
  final accepted=await _systemChoice(context,tv,remove?'移除标签':'添加标签',['取消','确认'],
      info:'将为所选 '+count+' 个房间'+(remove?'移除':'添加')+'「'+label+'」。');
  if (accepted!=1 || !context.mounted) return false;
  try {
    if (RoomOrdering.read(store).special!=label) {
      notice(context,'特别关注标签已变化，请重新选择');
      return false;
    }
    store.setTags(ids,label,remove:remove);
    if (s.agenda.tagRules.containsKey(label)) s.agenda.reload();
    return true;
  } catch (_) {
    notice(context,'标签未能保存');
    return false;
  }
}

Future<bool> _priorityEditor(BuildContext context,Services services,bool secondary) async {
  final store = services.library;
  final prefs = RoomOrdering.read(store);
  final rule = secondary?prefs.secondary:prefs.primary;
  final labels = rule.labels.toSet();
  final available = DisplayOrder.labels({...labels,...RoomOrdering.labels(store).values.expand((v)=>v)});
  var words = rule.words.join('\n');
  var special = rule.special;
  var field = rule.scope;
  final result = await showDialog<SwitchRanking>(context:context,builder:(ctx)=>StatefulBuilder(
    builder:(dialog,change)=>AlertDialog(
      scrollable:true,title:Text(secondary?'备用来源优先级':'关注优先级'),
      content:SizedBox(width:480,child:Column(mainAxisSize:MainAxisSize.min,
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('特别关注优先，其次匹配标签，再匹配关键词。同级保留原换台顺序，其他房间仍可候选。'),
          SwitchListTile(contentPadding:EdgeInsets.zero,autofocus:true,
              title:AstraText('优先「{name}」',args:{'name':prefs.special}),value:special,
              onChanged:(v)=>change(()=>special=v)),
          Wrap(spacing:6,children:[
            for(final mode in KeywordScope.values) ChoiceChip(label:Text(mode.label),
              selected:field==mode,onSelected:(_)=>change(()=>field=mode)),
          ]),
          TextFormField(initialValue:words,minLines:2,maxLines:5,maxLength:2020,
              decoration:const InputDecoration(labelText:'主播名或标题关键词',hintText:'每行一个，最多 20 个'),
              onChanged:(v)=>words=v),
          if (available.isNotEmpty) ...[
            const AstraText('优先标签'),
            Wrap(spacing:6,runSpacing:4,children:[
              for (final tag in available) FilterChip(label:Text(tag),selected:labels.contains(tag),
                onSelected:(on)=>change((){
                  if (on) { if(labels.length<100) labels.add(tag); } else { labels.remove(tag); }
                })),
            ]),
          ],
        ])),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,const SwitchRanking()),child:const Text('清除优先级')),
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:() {
          final entries=words.split(RegExp(r'[\r\n，,]+')).map((v)=>v.trim()).where((v)=>v.isNotEmpty).toSet();
          if (entries.length>20 || entries.any((e)=>e.length>100)) {
            notice(ctx,'最多 20 个关键词，每个不超过 100 个字符');
            return;
          }
          Navigator.pop(ctx,SwitchRanking(scope:field,special:special,words:entries.toList(),labels:labels.toList()));
        },child:const AstraText('保存')),
      ],
    )));
  if (result==null || !context.mounted) return false;
  RoomOrdering.read(store).setPriority(store,secondary,result);
  return true;
}

Future<bool> _manualOrder(BuildContext context,Library data,Set<String> visible,{required bool tv}) async {
  if (data is! FollowArrangement) return false;
  final original = data.favorites;
  final expected = original.map((r)=>r.id.key).toList();
  final rows = original.where((r)=>visible.contains(r.id.key)).toList();
  if (rows.length < 2) {
    notice(context,'当前列表至少需要两个房间');
    return false;
  }
  final save = tv?await showDialog<bool>(context:context,builder:(_)=>_TvOrderEditor(rows)):
      await showDialog<bool>(context:context,builder:(ctx)=>Dialog(
    child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:570,maxHeight:650),
      child:StatefulBuilder(builder:(dialog,change) {
        void move(int index,int by) {
          final target = index+by;
          if (target<0 || target>=rows.length) return;
          change(()=>rows.insert(target,rows.removeAt(index)));
        }
        return Column(mainAxisSize:MainAxisSize.min,children:[
          const Padding(padding:EdgeInsets.fromLTRB(16,14,16,6),
            child:Text('手动调整直播间顺序',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600))),
          Flexible(child:ListView.builder(shrinkWrap:true,itemCount:rows.length,itemBuilder:(_,i) {
            final row = rows[i];
            return Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
              child:Row(children:[
                SizedBox(width:32,child:Text((i+1).toString(),maxLines:1,overflow:TextOverflow.ellipsis)),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(row.name,maxLines:1,overflow:TextOverflow.ellipsis),
                  Text(row.title,style:Theme.of(dialog).textTheme.bodySmall,maxLines:1,overflow:TextOverflow.ellipsis),
                ])),
                IconButton(tooltip:'上移 '+row.name,onPressed:i==0?null:()=>move(i,-1),
                    icon:const Icon(Icons.arrow_upward)),
                IconButton(tooltip:'下移 '+row.name,onPressed:i+1==rows.length?null:()=>move(i,1),
                    icon:const Icon(Icons.arrow_downward)),
              ]));
          })),
          Padding(padding:const EdgeInsets.all(10),child:Wrap(spacing:10,children:[
            TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const AstraText('取消')),
            FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const AstraText('保存')),
          ])),
        ]);
      }))));
  if (save!=true || !context.mounted) return false;
  try {
    (data as FollowArrangement).arrange(expected,rows.map((r)=>r.id.key).toList());
    return true;
  } on StateError {
    notice(context,'关注列表已变化，请重新打开排序');
  } catch (_) {
    notice(context,'保存顺序失败，原有顺序已保留');
  }
  return false;
}

/// The row that owns focus moves with the room. Cancel a lift to restore
/// its origin, or exit the editor to discard the entire draft.
class _TvOrderEditor extends StatefulWidget {
  const _TvOrderEditor(this.rows);
  final List<Room> rows;
  @override State<_TvOrderEditor> createState()=>_TvOrderEditorState();
}

class _TvOrderEditorState extends State<_TvOrderEditor> {
  List<Room> get rows=>widget.rows;
  int? holding;
  int start=0;
  final scroll=ScrollController();
  final nodes=<RoomId,FocusNode>{};
  @override void dispose() {
    scroll.dispose();
    for (final node in nodes.values) {node.dispose();}
    super.dispose();
  }

  void toggle(int index) {
    if (holding!=null && holding!=index) return;
    setState(() {
      if (holding==null) {start=index;holding=index;} else {holding=null;}
    });
  }

  void _move(int target,{bool cancel=false}) {
    final from=holding;
    if (from==null || target<0 || target>=rows.length) return;
    final item=rows[from];
    setState((){
      rows.insert(target,rows.removeAt(from));
      holding=cancel?null:target;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.isCurrentOf(context)!=true || !scroll.hasClients) return;
      final node=nodes.putIfAbsent(item.id,()=>FocusNode());
      if (node.context==null) {
        scroll.jumpTo((target*extent).clamp(0.0,scroll.position.maxScrollExtent).toDouble());
      }
      void focusMovedRow() {
        if (!mounted || ModalRoute.isCurrentOf(context)!=true || rows[target].id!=item.id) return;
        final row=node.context;
        if (row==null || !row.mounted) return;
        node.requestFocus();
        unawaited(Scrollable.ensureVisible(row,alignment:.5));
      }
      if (node.context!=null) {focusMovedRow();}
      else { WidgetsBinding.instance.addPostFrameCallback((_)=>focusMovedRow()); }
    });
  }

  double get extent=>math.max(76.0,MediaQuery.textScalerOf(context).scale(20)*2+42);
  KeyEventResult _key(FocusNode _,KeyEvent event) {
    if (holding==null || event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey==LogicalKeyboardKey.escape || event.logicalKey==LogicalKeyboardKey.browserBack) {
      _move(start,cancel:true);
      return KeyEventResult.handled;
    }
    if (event.logicalKey==LogicalKeyboardKey.arrowUp) {
      _move(holding!-1);
    } else if (event.logicalKey==LogicalKeyboardKey.arrowDown) {
      _move(holding!+1);
    } else if (event.logicalKey!=LogicalKeyboardKey.arrowLeft && event.logicalKey!=LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override Widget build(BuildContext context) {
    final indices={for (final (index,item) in rows.indexed) item.id:index};
    return PopScope<bool>(canPop:holding==null,onPopInvokedWithResult:(popped,_) {
      if(!popped && holding!=null) _move(start,cancel:true);
    },child:Dialog(backgroundColor:_tvPanel,child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:720,maxHeight:660),
      child:Padding(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(holding==null?'调整关注顺序 · 确认拿起房间':'上下移动 · 确认放下 · 返回撤销本次移动',
            maxLines:2,overflow:TextOverflow.ellipsis,
            style:const TextStyle(fontSize:18,color:_tvInk,fontWeight:FontWeight.bold)),
          const SizedBox(height:8),
          Expanded(child:Focus(canRequestFocus:false,onKeyEvent:_key,child:ListView.builder(
            controller:scroll,itemCount:rows.length,itemExtent:extent,
            findChildIndexCallback:(key)=>key is ValueKey<RoomId>?indices[key.value]:null,
            itemBuilder:(ctx,i) {
              final room=rows[i],active=holding==i;
              return _TvRow((i+1).toString()+'   '+_primaryRoomLabel(room),()=>toggle(i),
                key:ValueKey<RoomId>(room.id),focus:nodes.putIfAbsent(room.id,()=>FocusNode()),
                icon:active?Icons.unfold_more:Icons.drag_indicator,autofocus:i==0 && holding==null,
                selected:active,compact:true);
            }))),
          if(holding==null) Row(children:[
            Expanded(child:_TvRow('取消',()=>Navigator.pop(context,false),translate:true,icon:Icons.close,compact:true)),
            Expanded(child:_TvRow('保存顺序',()=>Navigator.pop(context,true),icon:Icons.check,compact:true,translate:true)),
          ]) else Padding(padding:const EdgeInsets.all(12),child:Text(
            '已拿起第 '+(holding!+1).toString()+' 间 · 按确认放下',style:const TextStyle(color:_tvSoft))),
        ])))));
  }
}

Future<bool> _tvSwitchRules(BuildContext context,Services s) async {
  final store=s.library;
  final prefs=RoomOrdering.read(store);
  final draft=[prefs.primary,prefs.secondary];
  final directory=_knownTags(store,RoomOrdering.labels(store));
  final tags={...directory.keys,...prefs.primary.labels,...prefs.secondary.labels}.toList();
  final created=<String,String>{};
  final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(
    builder:(ctx,draw) {
      Widget row(int index) {
        final current=draft[index];
        final title=index==0?'关注优先级':'备用来源优先级';
        void patch({List<String>? words,List<String>? labels,bool? special,KeywordScope? scope}) {
          draw(()=>draft[index]=SwitchRanking(words:words??current.words,labels:labels??current.labels,
              special:special??current.special,scope:scope??current.scope));
        }
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(title,style:const TextStyle(color:_tvInk,fontSize:19,fontWeight:FontWeight.bold)),
          _TvRow('优先关键词',() async {
            final raw=await ask(ctx,title+' · 关键词','用逗号分隔，最多 20 个',initial:current.words.join('，'));
            if(!ctx.mounted || raw==null) return;
            final items=raw.split(RegExp(r'[\r\n,，]+')).map((v)=>v.trim()).where((v)=>v.isNotEmpty).toSet();
            if(items.length>20 || items.any((value)=>value.length>100)) {
              notice(ctx,'最多 20 个关键词，每个不超过 100 个字符');
              return;
            }
            patch(words:items.toList());
          },translate:true,value:current.words.isEmpty?'未设置':current.words.join('、'),autofocus:index==0),
          _TvRow('匹配范围',() async {
            final choice=await _systemChoice(ctx,true,'关键词范围',
                [for(final scope in KeywordScope.values) scope.label],selected:current.scope.index);
            if(ctx.mounted && choice!=null) patch(scope:KeywordScope.values[choice]);
          },value:current.scope.label,translate:true),
          _TvRow('优先标签',() async {
            final additions=<String,String>{};
            final chosen=current.labels.toSet();
            final apply=await _roomSheet<bool>(ctx,StatefulBuilder(builder:(panel,change)=>
              ColoredBox(color:_tvPanel,child:ListView.builder(padding:const EdgeInsets.all(14),
                itemCount:tags.length+additions.length+3,itemBuilder:(item,i) {
                  if(i==0) return _TvRow('应用标签',()=>Navigator.pop(panel,true),
                      value:'已选 '+chosen.length.toString()+' 项',icon:Icons.check,translate:true);
                  if(i==1) return _TvRow('新建标签',() async {
                    if(chosen.length>=100) { notice(panel,'最多选择 100 个标签'); return; }
                    final result=await _editTag(panel,s,{...directory,...created,...additions});
                    if(result==null || !panel.mounted) return;
                    change(() {
                      additions[result.$1]=result.$2;
                      chosen.add(result.$1);
                    });
                  },translate:true,autofocus:tags.isEmpty,icon:Icons.add);
                  if(i==2) return _TvRow('清空选择',()=>change(chosen.clear),icon:Icons.clear,translate:true);
                  final tag=i-3<tags.length?tags[i-3]:additions.keys.elementAt(i-3-tags.length);
                  return _TvRow(tag,() {
                    if(!chosen.contains(tag) && chosen.length>=100) {
                      notice(panel,'最多选择 100 个标签');
                      return;
                    }
                    change(() { if(!chosen.add(tag)) chosen.remove(tag); });
                  },autofocus:i==3 && tags.isNotEmpty,toggled:chosen.contains(tag));
                }))),label:'取消标签调整');
            if(ctx.mounted && apply==true) {
              for(final e in additions.entries.where((item)=>chosen.contains(item.key))) {
                tags.add(e.key);
                created[e.key]=e.value;
              }
              patch(labels:chosen.toList());
            }
          },translate:true,value:current.labels.isEmpty?'未设置':current.labels.join('、')),
          _TvRow(ClientWords.of(context,'优先「{name}」',args:{'name':prefs.special}),
              ()=>patch(special:!current.special),toggled:current.special,wrapTitle:true),
        ]);
      }
      return Dialog(backgroundColor:_tvPanel,child:ConstrainedBox(
        constraints:const BoxConstraints(maxWidth:650),
        child:SingleChildScrollView(padding:const EdgeInsets.all(20),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            const AstraText('换台偏好',style:TextStyle(color:_tvInk,fontSize:23,fontWeight:FontWeight.bold)),
            const SizedBox(height:8),
            const Text('依次匹配特别关注、标签和关键词。同级保留原顺序，没有可用关注时才检查备用来源。',
                style:TextStyle(color:_tvSoft)),
            const SizedBox(height:16),row(0),const Divider(),row(1),const Divider(),
            _TvRow('恢复默认',()=>draw(() {
              draft[0]=const SwitchRanking();
              draft[1]=const SwitchRanking();
            }),translate:true,icon:Icons.restart_alt),
            _TvRow('保存',()=>Navigator.pop(ctx,true),translate:true,icon:Icons.check),
            _TvRow('取消',()=>Navigator.pop(ctx),translate:true),
          ]))));
    }));
  if(!context.mounted || ok!=true) return false;
  try {
    final used=draft.expand((rule)=>rule.labels).toSet();
    final selected={for(final e in created.entries) if(used.contains(e.key)) e.key:e.value};
    RoomOrdering.read(store).setPriorities(store,draft[0],draft[1],created:selected);
    return true;
  } catch (_) {
    notice(context,'换台偏好未保存，请重试');
    return false;
  }
}
