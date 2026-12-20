part of '../astra_presentation.dart';

/// Only an explicit selection in the association dialog overrides the
/// normal swipe queue. Other room origins keep their usual behavior.
final class _RelatedOrigin extends Iterable<Room> {
  _RelatedOrigin(Iterable<Room> members,{this.plan,this.stop=false}):rooms=List<Room>.unmodifiable(members);
  final RotationPlan? plan;
  final bool stop;
  final List<Room> rooms;
  @override
  Iterator<Room> get iterator=>rooms.iterator;
}

class _ProfileMark extends StatelessWidget {
  const _ProfileMark(this.s,this.room);
  final Services s;
  final Room room;
  @override
  Widget build(BuildContext context) {
    final site=s.catalog.all.where((item)=>item.id==room.id.source).firstOrNull;
    return SizedBox.square(dimension:50,child:Stack(children:[
      _portraitImage(s.covers,room.avatar??room.cover,42),
      if(site!=null) PositionedDirectional(end:0,bottom:0,child:DecoratedBox(
        decoration:BoxDecoration(color:s.televisionLayout?_tvPanel:Theme.of(context).colorScheme.surface,
          borderRadius:BorderRadius.circular(7)),
        child:Padding(padding:const EdgeInsets.all(2),child:_SiteBadge(site)))),
    ]));
  }
}

String _profileLabel(Services s,Room room) {
  final name=s.catalog.all.where((item)=>item.id==room.id.source).firstOrNull?.title;
  return [name??room.id.source,if(RelatedChange.supports(room.id)) room.id.value].join(' · ');
}

/// Order and interval apply to this group for this viewing session only.
/// Read the membership again after closing the editor, including TV input.
Future<_RelatedOrigin?> _groupRotation(BuildContext context,Services s,Room anchor,
    {required bool running}) async {
  final group=[anchor,...s.library.related(anchor.id)];
  if(running) return _RelatedOrigin(group,stop:true);
  final members=group.where(RotationPlan.eligible).toList();
  String label(String key)=>ClientWords.of(context,key);
  if(!RotationPlan.eligible(anchor) || members.length<2) {
    notice(context,label('轮播至少需要两个直播间'));
    return null;
  }
  final defaults=RotationPlan.saved(s.library);
  final choice=await showRoomRotationOptions(context,count:members.length,
    initialSeconds:defaults.seconds,initialShuffle:defaults.shuffled,
    television:!s.televisionLayout?null:(page,hint,seconds,random,select,changeOrder) {
      return Dialog(backgroundColor:_tvPanel,child:ConstrainedBox(
          constraints:const BoxConstraints(maxWidth:560),child:SingleChildScrollView(
            padding:const EdgeInsets.all(20),child:Column(
              mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                const AstraText('关联房间轮播',style:TextStyle(color:_tvInk,fontSize:22,fontWeight:FontWeight.bold)),
                const SizedBox(height:8),
                Text(hint,style:const TextStyle(color:_tvSoft)),
                const SizedBox(height:12),
                _TvRow('按列表顺序',()=>changeOrder(false),translate:true,
                    selected:!random,icon:AstraIcons.switchRoom,firstInPane:true),
                _TvRow('随机顺序',()=>changeOrder(true),translate:true,
                    selected:random,icon:Icons.shuffle),
                _TvRow('每间播放时长',() async {
                  final value=await _tvNumberEntry(page,s,label('每间播放时长'),
                      initial:seconds,min:5,max:86400,hint:label('每间播放 5 至 86400 秒'));
                  if(value!=null && page.mounted) select(value);
                },translate:true,value:ClientWords.of(page,'{seconds} 秒',args:{'seconds':seconds}),icon:Icons.timer_outlined),
                _TvRow('开始轮播',()=>Navigator.pop(page,true),translate:true,
                    autofocus:true,icon:AstraIcons.play),
                _TvRow('取消',()=>Navigator.pop(page,false),translate:true,icon:Icons.close),
              ]))));
    });
  if(choice==null || !context.mounted) return null;
  final current=[anchor,...s.library.related(anchor.id)];
  if(!listEquals(current.map((r)=>r.id).toList(),group.map((r)=>r.id).toList()) ||
      !listEquals(current.where(RotationPlan.eligible).map((r)=>r.id).toList(),
          members.map((r)=>r.id).toList())) {
    notice(context,label('记录已变化，请重新确认'));
    return null;
  }
  return _RelatedOrigin(current,plan:RotationPlan(seconds:choice.seconds,shuffled:choice.shuffled,related:current));
}

Widget _groupButton(Services services,bool running,VoidCallback? onPressed) {
  final text=running?'停止轮播':'关联房间轮播';
  final icon=running?AstraIcons.switchRoomActive:AstraIcons.switchRoom;
  if(services.televisionLayout) return ColoredBox(color:_tvPanel,child:_TvRow(text,
      onPressed??(() {}),enabled:onPressed!=null,translate:true,icon:icon));
  return ListTile(leading:Icon(icon),title:AstraText(text),enabled:onPressed!=null,
      trailing:running?null:const Icon(Icons.chevron_right),onTap:onPressed);
}

class _ManageRelated extends StatefulWidget {
  const _ManageRelated(this.s,this.anchor,{this.rotating=false});
  final bool rotating;
  final Services s;
  final Room anchor;
  @override State<_ManageRelated> createState()=>_ManageRelatedState();
}

enum _RelatedPool { saved, following, history }

class _ManageRelatedState extends State<_ManageRelated> {
  Services get s=>widget.s;
  Library get store=>s.library;
  Room get anchor=>widget.anchor;
  bool get tv=>s.televisionLayout;
  final input=TextEditingController();
  final scroll=ScrollController();
  _RelatedPool pool=_RelatedPool.saved;
  String? problem;
  bool busy=false;
  int revision=0;

  @override
  void dispose() {
    revision++;
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _reset([_RelatedPool? next]) {
    revision++;
    if(next!=null) { pool=next; input.clear(); }
    setState(() { busy=false; problem=null; });
    if(scroll.hasClients) scroll.jumpTo(0);
  }
  bool _current(int ticket)=>mounted && revision==ticket && ModalRoute.of(context)?.isCurrent==true;

  Future<Room?> _lookup(String value,int ticket) async {
    final choices=_roomInputs(s,value);
    final selected=choices.length>1?await _selectInput(context,s,choices):choices.firstOrNull;
    if(!_current(ticket) || selected==null && choices.isNotEmpty) return null;
    if(selected==null) throw const FormatException('请粘贴直播间链接，或从关注和历史中选择');
    final room=await s.catalog.locate(selected).timeout(const Duration(seconds:7));
    if(!_current(ticket)) return null;
    if(room==null || !RelatedChange.supports(room.id)) {
      throw const FormatException('链接中没有可长期关联的直播间');
    }
    final known=store.favorites.where((entry)=>entry.id==room.id).firstOrNull??
        store.history.where((entry)=>entry.id==room.id).firstOrNull;
    if(known!=null) return known;
    final site=s.catalog.all.where((entry)=>entry.id==room.id.source).firstOrNull;
    if(site is StatusSource) {
      try {
        final fresh=await (site as StatusSource).status(room).timeout(const Duration(seconds:5));
        if(fresh.id==room.id) return fresh;
      } catch (_) {
        // A valid offline room may have no public profile available.
      }
    }
    return room;
  }

  Future<void> _connect([Room? candidate]) async {
    if(busy) return;
    final ticket=++revision;
    setState(() { busy=true; problem=null; });
    try {
      final target=candidate??await _lookup(input.text.trim(),ticket);
      if(!_current(ticket) || target==null) return;
      final proposal=RelatedChange.preview(store,anchor,target);
      final merge=proposal.joiningGroup;
      final decision=await _systemChoice(context,tv,merge?'合并关联组？':'关联直播间？',
          ['取消',merge?'合并关联':'确认关联'],info:[
            anchor.name+'  ↔  '+target.name,
            _profileLabel(s,target),
            if(merge) '该房间已有关联，合并后共 '+proposal.count.toString()+' 个房间，可在组内切换。',
            '关注、备注和观看记录分别保留。',
          ].join('\n'));
      if(!_current(ticket) || decision!=1) return;
      store.connectRooms(proposal);
      _reset(_RelatedPool.saved);
    } on FormatException catch(e) {
      if(_current(ticket)) setState(()=>problem=e.message);
    } catch (_) {
      if(_current(ticket)) setState(()=>problem='关联失败，请检查链接或稍后重试');
    } finally {
      if(mounted && revision==ticket) setState(()=>busy=false);
    }
  }

  Future<void> _remove(Room target) async {
    if(busy) return;
    final ticket=++revision;
    try {
      final members=RelatedChange.members(store,anchor.id);
      if(!members.contains(target.id) || members.length<2) {
        _reset();
        return;
      }
      final choice=await _systemChoice(context,tv,'将「'+target.name+'」移出关联组？',['取消','移出关联'],
          info:_profileLabel(s,target)+'\n'+(members.length==2?'移出后本组解除。':'其余房间仍可互相切换。')+
              '关注和备注会保留。');
      if(!_current(ticket) || choice!=1) return;
      store.disconnect(target.id,expected:members);
      _reset(_RelatedPool.saved);
    } catch(e) {
      if(_current(ticket)) setState(()=>problem=e is FormatException?e.message:'移除失败，请重试');
    }
  }

  Future<void> _rotateGroup() async {
    if(busy) return;
    final ticket=++revision;
    final origin=await _groupRotation(context,s,anchor,running:widget.rotating);
    if(!_current(ticket)) return;
    if(origin!=null) {
      Navigator.pop(context,(anchor,origin));
    } else {
      setState(() {});
    }
  }

  void _play(Room item) {
    if(busy) return;
    final group=[anchor,...store.related(anchor.id)];
    final current=group.where((r)=>r.id==item.id).firstOrNull;
    if(current==null) { _reset(); return; }
    Navigator.pop(context,(current,_RelatedOrigin(group)));
  }
  Widget _card(Room item,bool saved) {
    final label=_profileLabel(s,item);
    void activate()=>saved?_play(item):unawaited(_connect(item));
    final photo=_ProfileMark(s,item);
    final unlink=IconButton(tooltip:'移出关联',color:tv?_tvSoft:null,
        onPressed:busy?null:()=>_remove(item),icon:const Icon(Icons.link_off));
    if(tv) return Row(children:[
      Expanded(child:_TvRow(item.name,activate,leading:photo,value:label)),
      if(saved) unlink,
    ]);
    return ListTile(leading:photo,onTap:busy?null:activate,
        title:Text(item.name,maxLines:1,overflow:TextOverflow.ellipsis),
        subtitle:Text(label,maxLines:2,overflow:TextOverflow.ellipsis),
        trailing:saved?unlink:const Icon(Icons.add_circle_outline));
  }

  Future<void> _chooseSaved(bool history) async {
    final ticket=revision;
    final excluded=RelatedChange.members(store,anchor.id);
    final choice=await _pickStoredRooms(context,s,one:true,capacity:1,history:history,
        title:'选择直播间',eligible:(v)=>RelatedChange.supports(v.id) && !excluded.contains(v.id));
    if(_current(ticket) && choice!=null && choice.isNotEmpty) await _connect(choice.first);
  }

  Future<void> _type() async {
    final ticket=revision;
    final saved=pool==_RelatedPool.saved;
    final value=await _TvEditor.of(s).askFor(context,s,saved?'输入房间链接':'查找房间',
        saved?'粘贴直播间链接或分享内容':'主播、房间号或平台',initial:input.text,limit:saved?16384:200);
    if(!_current(ticket) || value==null) return;
    input.text=value;
    _reset();
    if(saved && value.isNotEmpty) await _connect();
  }

  Widget _header(int count) {
    final saved=pool==_RelatedPool.saved;
    final color=tv?_tvInk:Theme.of(context).colorScheme.onSurface;
    final source=pool==_RelatedPool.following?'关注':'历史';
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        Expanded(child:Text(saved?'关联直播间 · '+count.toString():'从'+source+'选择',
            style:TextStyle(fontWeight:FontWeight.bold,fontSize:20,color:color))),
        IconButton(tooltip:'关闭',icon:const Icon(Icons.close),color:color,onPressed:()=>Navigator.pop(context)),
      ]),
      Text(anchor.name+' · '+_profileLabel(s,anchor),maxLines:2,overflow:TextOverflow.ellipsis,
        style:TextStyle(color:color)),
      const SizedBox(height:12),
      if(tv) ...[
        _TvRow(saved?'输入房间链接':'查找房间',_type,autofocus:true,icon:saved?Icons.link:AstraIcons.search,
            value:saved?null:input.text),
        if(saved) ...[
          _TvRow('从关注选择',()=>_chooseSaved(false),translate:true),
          _TvRow('从历史选择',()=>_chooseSaved(true),translate:true),
        ] else _TvRow('返回关联列表',()=>_reset(_RelatedPool.saved),translate:true),
      ] else ...[
        TextField(controller:input,maxLength:saved?16384:200,
          textInputAction:saved?TextInputAction.done:TextInputAction.search,
          onChanged:(_)=>_reset(),onSubmitted:(_){ if(saved) unawaited(_connect()); },
          decoration:InputDecoration(counterText:'',border:const OutlineInputBorder(),
            hintText:saved?'粘贴直播间链接或分享内容':'搜索主播、房间号或平台',
            suffixIcon:saved?IconButton(tooltip:'预览关联',icon:const Icon(Icons.add_link),
              onPressed:busy?null:_connect):IconButton(tooltip:'清除搜索',onPressed:() {
                input.clear(); _reset();
              },icon:const Icon(Icons.close)))),
        const SizedBox(height:8),
        Wrap(spacing:6,children:[
          for(final pair in [(_RelatedPool.saved,'已关联'),(_RelatedPool.following,'从关注选择'),
              (_RelatedPool.history,'从历史选择')])
            ChoiceChip(label:Text(pair.$2),selected:pair.$1==pool,
              onSelected:(_)=>_reset(pair.$1)),
        ]),
      ],
      if(saved && (widget.rotating || count>0 && RotationPlan.eligible(anchor)))
        _groupButton(s,widget.rotating,busy?null:_rotateGroup),
      if(busy) const LinearProgressIndicator(),
      if(problem!=null) Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(problem!,
        style:TextStyle(color:tv?_tvInk:Theme.of(context).colorScheme.error))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final linked=store.related(anchor.id);
    final saved=pool==_RelatedPool.saved;
    final omitted={anchor.id,...linked.map((entry)=>entry.id)};
    final keyword=input.text.trim().toLowerCase();
    final choices=saved?linked:(pool==_RelatedPool.following?store.favorites:store.history)
      .where((r)=>RelatedChange.supports(r.id) && !omitted.contains(r.id) &&
        (keyword.isEmpty || [r.name,r.title,r.id.value,r.id.source,_profileLabel(s,r)]
            .join(' ').toLowerCase().contains(keyword))).toList();
    return PopScope<(Room,_RelatedOrigin)>(
      canPop:saved && !busy,
      onPopInvokedWithResult:(done,_) {
        if(!done && mounted) _reset(busy?null:_RelatedPool.saved);
      },child:ColoredBox(color:tv?_tvPanel:Theme.of(context).colorScheme.surface,
        child:ListView.builder(controller:scroll,padding:const EdgeInsets.fromLTRB(14,8,14,24),
          itemCount:1+math.max<int>(1,choices.length)+(saved && linked.isNotEmpty?1:0),
          itemBuilder:(ctx,i) {
            if(i==0) return _header(linked.length);
            if(choices.isEmpty) return Padding(padding:const EdgeInsets.all(16),
                child:Text(saved?'还没有关联房间。可通过链接、关注或历史添加。':'没有匹配的房间',
                style:TextStyle(color:tv?_tvSoft:null)));
            if(i>choices.length) return _systemLine(tv,'将当前房间移出关联组',
                ()=>_remove(anchor),icon:Icons.link_off);
            return _card(choices[i-1],saved);
          })));
  }
}

/// A single-room follow action retains local annotations and group membership.
Future<bool> _setFollowing(BuildContext context,Services s,Room room,bool desired) async {
  final store=s.library;
  final key=FollowIdentity.followKey(store,room);
  if(store.follows(key)==desired) return false;
  final target=FollowIdentity.target(store,room,key);
  if (target==null) return false;
  if(!desired) {
    final individual=alertNames(store,'liveAlertRoomKeys');
    final pause=individual.length==1 && individual.contains(key.key) &&
        alertNames(store,'liveAlertTagIds').isEmpty && store.preference('liveAlertEnabled')==true;
    final choice=await _systemChoice(context,s.televisionLayout,'取消关注「'+target.name+'」？',
      ['保留','取消关注'],info:_profileLabel(s,target)+'\n只从本机关注列表移除，保留备注、关联和观看历史。'+
          (pause?'\n'+ClientWords.of(context,'移除最后一个提醒对象后将暂停提醒。'):''));
    if(!context.mounted || choice!=1) return false;
    if(!store.follows(key) || FollowIdentity.followKey(store,room)!=key) {
      notice(context,ClientWords.of(context,'记录已变化，请重新确认'));
      return false;
    }
  }
  try {
    store.favorite(target,desired);
    if (desired && !FollowIdentity.followed(store,room)) {
      if (context.mounted) notice(context,ClientWords.of(context,'记录已变化，请重新确认'));
      return false;
    }
    return true;
  }
  catch (_) { if(context.mounted) notice(context,'关注状态保存失败');return false; }
}

Future<bool> _editRoomNote(BuildContext context,Services s,Room room) async {
  final key=FollowIdentity.followKey(s.library,room);
  final original=s.library.note(key);
  final tv=s.televisionLayout;
  var draft=original;
  int reset=0;
  String? error;
  return await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(ctx,draw) {
        void save() {
          try {
            final target=FollowIdentity.target(s.library,room,key);
            if (target==null || FollowIdentity.followKey(s.library,room)!=key) {
              draw(()=>error=ClientWords.of(ctx,'记录已变化，请重新确认'));
              return;
            }
            final value=draft.trim();
            if(value!=original) s.library.annotate(target,value,expected:original);
            Navigator.pop(ctx,true);
          } catch(e) {
            draw(()=>error=e is FormatException?e.message:'保存失败，已保留输入内容');
          }
        }
        void clear() => draw(() { draft=''; reset++; error=null; });
        final title=room.name+' · 本地备注';
        if(tv) return Dialog(backgroundColor:_tvPanel,child:ConstrainedBox(
          constraints:const BoxConstraints(maxWidth:640),
          child:SingleChildScrollView(padding:const EdgeInsets.all(16),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text(title,maxLines:2,overflow:TextOverflow.ellipsis,
                  style:const TextStyle(color:_tvInk,fontSize:21,fontWeight:FontWeight.bold)),
              const SizedBox(height:12),
              _TvRow('备注内容',() async {
                final value=await _TvEditor.of(s).askFor(ctx,s,title,'请输入备注',
                    initial:draft,limit:2048,multiline:true);
                if(ctx.mounted && value!=null) draw(() { draft=value; error=null; });
              },translate:true,value:draft.isEmpty?'添加备注':draft,autofocus:true,icon:Icons.edit_note),
              if(error!=null) Text(error!,style:const TextStyle(color:_tvInk)),
              _TvRow('清空备注',clear,icon:Icons.clear,translate:true),
              _TvRow('保存',save,translate:true,icon:Icons.check),
              _TvRow('取消',()=>Navigator.pop(ctx),translate:true,icon:Icons.close),
            ]))));
        return AlertDialog(scrollable:true,title:Text(title,maxLines:2,overflow:TextOverflow.ellipsis),
          content:SizedBox(width:480,child:TextFormField(
            key:ValueKey(reset),initialValue:draft,minLines:3,maxLines:8,autofocus:true,maxLength:2048,
            decoration:InputDecoration(labelText:'备注内容',border:const OutlineInputBorder(),errorText:error),
            onChanged:(v){ draft=v; if(error!=null) draw(()=>error=null); })),
          actions:[
            TextButton(onPressed:clear,child:const AstraText('清空备注')),
            TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
            FilledButton(onPressed:save,child:const AstraText('保存')),
          ]);
      }))==true;
}
