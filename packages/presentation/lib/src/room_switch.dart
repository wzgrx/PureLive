part of '../astra_presentation.dart';

typedef _RoomOpen=Future<void> Function(Room room,{Iterable<Room>? origin});
typedef _RoomPick=({Room? room,bool rotation,bool settings});

extension _InlineChooser on _Playing {
  bool get _canPick=>!locked && !floating && !widget.s.televisionLayout &&
      !leaving && !seekable && room.id.source!='replay';
  bool get _longPick=>_canPick && widget.s.library.preference('livePlayLongPressSwitchRoom')==true;
  bool get _edgePick=>_canPick && widget.s.screen!=null &&
      widget.s.library.preference('livePlayRightEdgeSwitchRoom')==true;

  Future<void> _switchPanel() async {
    if(!mounted || !_canPick || _choosing || ModalRoute.of(context)?.isCurrent!=true) return;
    _choosing=true;
    _dropPress();
    _hide?.cancel();
    final current=room.id;
    try {
      final fallback=current.source=='iptv'?widget.s.guide.forChannel(room):const <Room>[];
      final choice=await _roomSheet<_RoomPick>(context,
        _SwitchRoom(widget.s,room,_activeGroup??(widget.origin.isEmpty || widget.related?fallback:widget.origin),
            _rotation!=null,widget.refreshFollows),
        width:480,label:'关闭切换直播间',videoEnd:_videoBottom());
      if(choice==null || !mounted || !_canPick || room.id!=current) return;
      if(choice.settings) {
        await _switchSettings();
      } else if(choice.rotation) {
        _toggleRotation();
      } else if(choice.room case final picked?) {
        if(picked.id!=room.id) await switchTo(picked);
      }
    } finally {
      _choosing=false;
      if(mounted && !leaving && ModalRoute.of(context)?.isCurrent==true) {
        _cinemaFocus.requestFocus();
        _reveal();
        _advance.observe(session);
      }
    }
  }
}

class _SwitchRoom extends StatefulWidget {
  const _SwitchRoom(this.s,this.active,this.origin,this.rotating,this.refreshFollows);
  final Services s;
  final Room active;
  final List<Room> origin;
  final bool rotating;
  final Future<void> Function() refreshFollows;
  @override
  State<_SwitchRoom> createState()=>_SwitchRoomState();
}

class _SwitchRoomState extends State<_SwitchRoom> {
  static const titles=<RoomShelf,String>{
    RoomShelf.following:'关注',RoomShelf.source:'来源',RoomShelf.history:'历史',
    RoomShelf.recorded:'回放',RoomShelf.queue:'列表',
  };
  Library get store=>widget.s.library;
  late final book=RoomBook(store,widget.origin);
  late RoomShelf group=titles.keys.firstWhere((key)=>book.shelves[key]!.isNotEmpty,
      orElse:()=>RoomShelf.following);
  late bool grid=store.preference('roomSwitcherLayout')!='list';
  final search=TextEditingController();
  final scroll=ScrollController();
  late final sites={for(final s in widget.s.catalog.all) s.id:s.title};
  bool busy=false;
  String? error,tag;
  int lookup=0;
  bool importantFirst=false;
  @override
  void dispose() {
    lookup++;
    scroll.dispose();
    search.dispose();
    super.dispose();
  }
  void _top(){
    if(scroll.hasClients) scroll.jumpTo(0);
  }
  void _choose(Room room) {
    if(ModalRoute.of(context)?.isCurrent==true) {
      Navigator.pop<_RoomPick>(context,(room:room,rotation:false,settings:false));
    }
  }
  void _change(RoomShelf next) {
    _top();
    setState(() {
      group=next;
      tag=null;
      search.clear();
      error=null;
      lookup++;
      busy=false;
    });
  }
  Future<void> _refresh() async {
    if(busy) return;
    final serial=++lookup;
    setState(() {busy=true;error=null;});
    try {
      await widget.refreshFollows();
      if(!mounted || serial!=lookup) return;
      book.reload();
      if(!book.tags.contains(tag)) tag=null;
    } catch (_) {
      if(mounted && serial==lookup) error='刷新失败，已保留原列表';
    } finally {
      if(mounted && serial==lookup) setState(()=>busy=false);
    }
  }
  Future<void> _submit(String raw) async {
    if(!raw.contains('://') || busy || ModalRoute.of(context)?.isCurrent!=true) return;
    final serial=++lookup;
    setState(() {busy=true;error=null;});
    try {
      final item=await widget.s.catalog.locate(raw.trim());
      if(!mounted || serial!=lookup || raw!=search.text) return;
      if(item==null) {error='未识别直播间链接';return;}
      _choose(item);
    } catch (_) {
      if(mounted && serial==lookup) error='暂时未能打开链接';
    } finally {
      if(mounted && serial==lookup) setState(()=>busy=false);
    }
  }

  Future<void> _filters() async {
    lookup++;
    if(busy) setState(()=>busy=false);
    var selected=tag;
    var priority=importantFirst;
    var longPress=store.preference('livePlayLongPressSwitchRoom')==true;
    var edge=store.preference('livePlayRightEdgeSwitchRoom')==true;
    final tags=book.tags;
    final save=await _roomSheet<bool>(context,StatefulBuilder(builder:(ctx,draw)=>
      ListView(padding:const EdgeInsets.all(16),children:[
        Row(children:[
          Expanded(child:AstraText('换台偏好',style:Theme.of(ctx).textTheme.titleLarge)),
          IconButton(tooltip:'取消',icon:const Icon(Icons.close),onPressed:()=>Navigator.pop(ctx)),
        ]),
        if(tags.isNotEmpty)...[
          const Text('按标签筛选当前分类'),
          Wrap(spacing:6,children:[
            for(final name in tags)
              FilterChip(label:Text(name,maxLines:1,overflow:TextOverflow.ellipsis),
                selected:selected==name,onSelected:(value)=>draw(()=>selected=value?name:null)),
          ]),
          if(tags.contains('特别关注'))
            SwitchListTile(title:const AstraText('特别关注优先'),value:priority,
                onChanged:(v)=>draw(()=>priority=v)),
        ],
        SwitchListTile(title:const Text('长按直播画面切换房间'),value:longPress,
            subtitle:const Text('长按弹幕仍打开弹幕操作'),onChanged:(v)=>draw(()=>longPress=v)),
        if(widget.s.screen!=null)
          SwitchListTile(title:const Text('从画面右边缘左滑换台'),value:edge,
              subtitle:const Text('左滑后打开列表，上下滑动仍调节音量'),onChanged:(v)=>draw(()=>edge=v)),
        ListTile(title:const Text('自动换台与轮播设置'),trailing:const Icon(Icons.chevron_right),
          onTap:()=>Navigator.pop(ctx,false)),
        OverflowBar(spacing:8,children:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('保存')),
        ]),
      ])),label:'关闭换台偏好');
    if(!mounted || save==null) return;
    if(!save) {
      Navigator.pop<_RoomPick>(context,(room:null,rotation:false,settings:true));
      return;
    }
    store.setPreference('livePlayLongPressSwitchRoom',longPress);
    if(widget.s.screen!=null) store.setPreference('livePlayRightEdgeSwitchRoom',edge);
    _top();
    setState(() {tag=selected;importantFirst=priority;});
  }

  Future<void> _updateQueue(Room room,String command) async {
    if(command=='add') {
      await _queueAppend(context,widget.s,[room]);
      if(mounted) setState(book.refreshQueue);
      return;
    }
    if(command=='remove') {
      final choice=await _systemChoice(context,widget.s.televisionLayout,'移出轮播列表？',
          ['取消','移出'],info:room.name+' · '+_profileLabel(widget.s,room));
      if(!mounted || choice!=1) return;
    }
    try {
      setState(()=>book.edit(room,remove:command=='remove',
        move:switch(command){'up'=>-1,'down'=>1,_=>null}));
    } catch (_) {
      setState(() { book.refreshQueue(); error='轮播列表保存失败，请重新选择'; });
    }
  }
  Widget _actions(Room room) {
    final queue=book.shelves[RoomShelf.queue]!;
    final i=book.queueIndex[room.id]??-1;
    if(i<0 && !RoomQueue.eligible(room)) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      tooltip:'管理轮播列表',onSelected:(v)=>_updateQueue(room,v),
      itemBuilder:(_)=>[
        if(i<0) const PopupMenuItem(value:'add',child:Text('加入轮播列表')),
        if(i>0) const PopupMenuItem(value:'up',child:AstraText('上移')),
        if(i>=0 && i<queue.length-1) const PopupMenuItem(value:'down',child:AstraText('下移')),
        if(i>=0) const PopupMenuItem(value:'remove',child:Text('移出轮播列表')),
      ]);
  }

  Widget _tile(Room item,bool card) {
    final active=item.id==widget.active.id;
    final theme=Theme.of(context);
    final notes=book.note(item);
    final name=notes.isNotEmpty?notes:item.name.isNotEmpty?item.name:_primaryRoomLabel(item);
    final seen=group==RoomShelf.history?book.visits[item.id]?.toLocal():null;
    final description=[
      if(seen!=null) _clockText(seen.hour*60+seen.minute),
      sites[item.id.source]??item.id.source,
      if(item.title!=name) item.title,
    ].where((s)=>s.isNotEmpty).join(' · ');
    final picture=_VisibleCover(widget.s.covers,item.cover??item.avatar,card?440:224);
    final label=Text(name,maxLines:1,overflow:TextOverflow.ellipsis,style:theme.textTheme.titleSmall);
    return Semantics(selected:active,child:Material(
      color:active?theme.colorScheme.secondaryContainer:theme.colorScheme.surfaceContainerLow,
      borderRadius:BorderRadius.circular(12),clipBehavior:Clip.antiAlias,
      child:InkWell(onTap:()=>_choose(item),child:card?Column(children:[
        Expanded(child:Stack(fit:StackFit.expand,children:[
          picture,
          Align(alignment:Alignment.bottomLeft,child:ColoredBox(color:Colors.black54,
            child:Padding(padding:const EdgeInsets.symmetric(horizontal:6,vertical:2),
              child:Text(description,maxLines:1,overflow:TextOverflow.ellipsis,
                  style:const TextStyle(fontSize:12,color:Colors.white))))),
        ])),
        Padding(padding:const EdgeInsets.only(left:10),child:SizedBox(height:48,
          child:Row(children:[Expanded(child:label),_actions(item)]))),
      ]):Padding(padding:const EdgeInsets.all(6),child:LayoutBuilder(builder:(ctx,box)=>
        Row(children:[
          if(box.maxWidth>=220)...[
            ClipRRect(borderRadius:BorderRadius.circular(8),child:SizedBox(
              width:math.min(108.0,box.maxWidth*.28),height:56,child:picture)),
            const SizedBox(width:10),
          ],
          Expanded(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,
            children:[label,Text(description,maxLines:2,overflow:TextOverflow.ellipsis,style:theme.textTheme.bodySmall)])),
          _actions(item),
        ]))))));
  }

  @override
  Widget build(BuildContext context) {
    final rows=book.filter(group,search.text,tag:tag,importantFirst:importantFirst);
    final color=Theme.of(context).colorScheme;
    final allowRotation=book.shelves[RoomShelf.queue]!.isNotEmpty || widget.rotating;
    final noData=search.text.trim().isNotEmpty || tag!=null?'没有匹配的直播间':switch(group) {
      RoomShelf.following=>'暂无正在直播的关注',
      RoomShelf.source=>'本次未从房间列表进入',
      RoomShelf.history=>'暂无观看记录',
      RoomShelf.recorded=>'暂无正在回放的关注',
      RoomShelf.queue=>'在其他分类中点击房间旁的菜单加入轮播',
    };
    return Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:LayoutBuilder(builder:(ctx,box) {
      final columns=(box.maxWidth/176).floor().clamp(1,4);
      final width=(box.maxWidth-(columns-1)*8)/columns;
      final tiles=grid && box.maxWidth>=170 && MediaQuery.textScalerOf(context).scale(14)<28;
      final compact=box.maxHeight<350 || box.maxWidth<290 || MediaQuery.textScalerOf(ctx).scale(14)>22;
      final footer=OverflowBar(spacing:4,children:[
            if(compact && (group==RoomShelf.following || group==RoomShelf.recorded))
              TextButton(onPressed:busy?null:_refresh,child:const Text('刷新关注')),
            TextButton(onPressed:()=>Navigator.pop<_RoomPick>(context,(room:null,rotation:false,settings:true)),
                child:const Text('轮播设置')),
            TextButton(onPressed:allowRotation?()=>Navigator.pop<_RoomPick>(
                context,(room:null,rotation:true,settings:false)):null,child:Text(widget.rotating?'停止轮播':'开始轮播')),
          ]);
      final content=CustomScrollView(controller:scroll,keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
        slivers:[
          SliverToBoxAdapter(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[
              Expanded(child:AstraText('切换直播间',maxLines:1,overflow:TextOverflow.ellipsis,
                  style:Theme.of(ctx).textTheme.titleMedium)),
              if(!compact && (group==RoomShelf.following || group==RoomShelf.recorded))
                IconButton(tooltip:'刷新关注',icon:const Icon(Icons.refresh),onPressed:busy?null:_refresh),
              IconButton(tooltip:grid?'列表视图':'网格视图',icon:Icon(grid?Icons.view_list:Icons.grid_view),
                onPressed:() {
                  setState(()=>grid=!grid);
                  store.setPreference('roomSwitcherLayout',grid?'grid':'list');
                }),
              IconButton(tooltip:'关闭切换直播间',icon:const Icon(Icons.close),onPressed:()=>Navigator.pop(ctx)),
            ]),
            Wrap(spacing:4,runSpacing:2,children:[
              for(final entry in titles.entries) Semantics(selected:group==entry.key,child:TextButton(
                style:TextButton.styleFrom(minimumSize:const Size(50,40),
                  padding:const EdgeInsets.symmetric(horizontal:10),
                  foregroundColor:group==entry.key?color.onSecondaryContainer:color.onSurface,
                  backgroundColor:group==entry.key?color.secondaryContainer:null),
                onPressed:()=>_change(entry.key),child:Text(entry.value))),
            ]),
            const SizedBox(height:6),
            Row(children:[
              Expanded(child:TextField(controller:search,textInputAction:TextInputAction.search,
                  onSubmitted:_submit,
                  onChanged:(_)=>setState((){error=null;lookup++;busy=false;}),
                  decoration:InputDecoration(isDense:true,hintText:'搜索主播或粘贴直播间链接',
                      prefixIcon:box.maxWidth<270?null:const Icon(Icons.search,size:20),
                      suffixIcon:search.text.isEmpty?null:IconButton(tooltip:'清除搜索',
                        onPressed:()=>setState((){search.clear();lookup++;busy=false;error=null;}),
                        icon:const Icon(Icons.clear)),border:const OutlineInputBorder()))),
              IconButton(tooltip:'换台偏好',icon:const Icon(Icons.settings_outlined),onPressed:_filters),
            ]),
            if(tag!=null) InputChip(label:Text(tag!),onDeleted:()=>setState(()=>tag=null)),
            if(busy) const LinearProgressIndicator(),
            if(error!=null) Text(error!,style:TextStyle(color:color.error)),
            if(!busy && error==null && rows.isEmpty)
              Padding(padding:const EdgeInsets.only(top:20),child:Center(child:Text(noData))),
            const SizedBox(height:10),
          ])),
          if(tiles)
            SliverGrid(delegate:SliverChildBuilderDelegate((_,i)=>_tile(rows[i],true),childCount:rows.length),
              gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount:columns,mainAxisSpacing:8,crossAxisSpacing:8,
                mainAxisExtent:48.0+(width*9/16).clamp(72.0,155.0).toDouble()))
          else
            SliverList(delegate:SliverChildBuilderDelegate((_,i)=>Padding(
              padding:const EdgeInsets.only(bottom:6),child:_tile(rows[i],false)),childCount:rows.length)),
          if(compact) SliverToBoxAdapter(child:footer),
        ]);
      return compact?content:Column(children:[
        Expanded(child:content),const Divider(height:1),footer,
      ]);
    }));
  }
}
