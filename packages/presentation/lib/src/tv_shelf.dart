part of '../astra_presentation.dart';

typedef _ShelfAction=({String id,String label,VoidCallback run,bool selected});
typedef _ShelfRoom=({Room room,String caption,bool marked});
_ShelfAction _action(String label,VoidCallback run,{bool active=false,String? id}) =>
    (id:id??label,label:label,run:run,selected:active);

/// One hardware focus owner keeps the remote independent of lazy grid
/// recycling and of viewport-dependent geometric traversal.
class _TvShelf extends StatefulWidget {
  const _TvShelf({super.key,this.more,this.tracks=false,
    this.compactEpisodes=false,this.profile,this.profileLine='',this.restore,this.progress=const {},required this.s,required this.title,required this.actions,required this.filters,
    required this.items,required this.onOpen,required this.onMenu,required this.onOptions,
    required this.empty,required this.focus,required this.revision});
  final Services s;
  final Map<RoomId,VideoBookmark> progress;
  final String title,empty;
  final Object revision;
  final FocusNode focus;
  final VoidCallback onMenu;
  final VoidCallback? more;
  final bool tracks,compactEpisodes;
  final MediaProfile? profile;
  final String profileLine;
  final RoomId? restore;
  final List<_ShelfAction> actions,filters;
  final List<_ShelfRoom> items;
  final ValueChanged<Room> onOpen,onOptions;
  @override
  State<_TvShelf> createState()=>_TvShelfState();
}

class _TvShelfState extends State<_TvShelf> {
  int band=0,action=0,filter=0,index=0,columns=1;
  double step=1;
  bool focused=false;
  final scroll=ScrollController();
  int? _requested;
  @override
  void initState() {
    super.initState();
    scroll.addListener(_requestNext);
  }
  void _requestNext() {
    if (mounted && widget.more!=null && _requested!=widget.items.length && scroll.hasClients &&
        scroll.position.hasContentDimensions && scroll.position.extentAfter<step*1.5) {
      _requested=widget.items.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _requested==widget.items.length) widget.more?.call();
      });
    }
  }
  final actionKeys=<int,GlobalKey>{}, filterKeys=<int,GlobalKey>{};
  @override
  void dispose() {
    _cancelHold();
    scroll.dispose();
    super.dispose();
  }
  @override
  void didUpdateWidget(_TvShelf old) {
    super.didUpdateWidget(old);
    // The current account or profile may finish loading while the user is
    // navigating. Keep the focused command, even if earlier actions appear.
    final previous=old.actions.elementAtOrNull(action);
    final moved=old.revision==widget.revision && previous!=null?
        widget.actions.indexWhere((item)=>item.id==previous.id):-1;
    action=moved>=0?moved:math.min(action,widget.actions.length-1);
    if (old.revision==widget.revision && previous!=null && moved<0 && band==0) action=0;
    filter=math.min(filter,widget.filters.length-1);
    if (old.revision!=widget.revision || (old.items.isEmpty && widget.items.isNotEmpty && widget.restore!=null)) {
      _cancelHold();
      _requested=null;
      index=math.max(0,widget.items.indexWhere((r)=>r.room.id==widget.restore));
      if (widget.restore!=null && widget.items.isNotEmpty &&
          widget.items[index].room.id==widget.restore) band=2;
      WidgetsBinding.instance.addPostFrameCallback((_){
        if (mounted && scroll.hasClients) scroll.jumpTo(0);
      });
    } else if (index<old.items.length && index<widget.items.length &&
        old.items[index].room.id!=widget.items[index].room.id) {
      final pos=widget.items.indexWhere((item)=>item.room.id==old.items[index].room.id);
      if (pos>=0) index=pos;
    }
    index=math.max(0,math.min(index,widget.items.length-1));
    if (old.more==null && widget.more!=null) _requested=null;
    if (widget.items.isEmpty && band==2) band=1;
    if (focused) _align();
  }

  void _align() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !focused) return;
      if (band!=2) {
        final ctx=(band==0?actionKeys[action]:filterKeys[filter])?.currentContext;
        if (ctx!=null) Scrollable.ensureVisible(ctx,alignment:.5);
        return;
      }
      if (!scroll.hasClients || !scroll.position.hasContentDimensions) return;
      final top=(index~/columns)*step;
      final offset=scroll.offset;
      final limit=top+step-scroll.position.viewportDimension;
      final next=top<offset?top:limit>offset?limit:offset;
      if (next!=offset) scroll.jumpTo(next.clamp(0.0,scroll.position.maxScrollExtent).toDouble());
    });
  }

  void _activate() {
    if (band==0) { widget.actions[action].run(); return; }
    if (band==1) { widget.filters[filter].run(); return; }
    if (index<widget.items.length) widget.onOpen(widget.items[index].room);
  }
  Timer? _hold;
  PhysicalKeyboardKey? _heldKey;
  RoomId? _heldRoom;
  bool get _sameCard=>mounted && focused && band==2 && index<widget.items.length &&
      widget.items[index].room.id==_heldRoom && ModalRoute.of(context)?.isCurrent==true;
  void _cancelHold() {
    _hold?.cancel();
    _hold=null;
    _heldRoom=null;
    _heldKey=null;
  }
  KeyEventResult _key(FocusNode node,KeyEvent e) {
    final key=e.logicalKey;
    if (_heldKey==e.physicalKey) {
      if (e is KeyUpEvent) {
        final play=_sameCard && !e.synthesized;
        _cancelHold();
        if (play) _activate();
      }
      return KeyEventResult.handled;
    }
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    if (e is KeyDownEvent) {
      _cancelHold();
      if (band==2 && index<widget.items.length &&
          _TvConfirmRelease.keys.contains(key)) {
        if (e.synthesized) return KeyEventResult.handled;
        final physical=e.physicalKey;
        _heldKey=physical;
        _heldRoom=widget.items[index].room.id;
        _hold=Timer(const Duration(milliseconds:550),(){
          final show=_sameCard;
          _cancelHold();
          if (show) {
            _TvConfirmRelease.capture(physical);
            widget.onOptions(widget.items[index].room);
          }
        });
        return KeyEventResult.handled;
      }
    }
    return move(key,e is KeyDownEvent);
  }

  bool remote(String action) {
    final key=const {
      'up':LogicalKeyboardKey.arrowUp,'down':LogicalKeyboardKey.arrowDown,
      'left':LogicalKeyboardKey.arrowLeft,'right':LogicalKeyboardKey.arrowRight,
      'ok':LogicalKeyboardKey.select,'menu':LogicalKeyboardKey.contextMenu,
    }[action];
    if (key!=null) _cancelHold();
    return key!=null && move(key,true)==KeyEventResult.handled;
  }

  KeyEventResult move(LogicalKeyboardKey k,bool first) {
    if (_TvConfirmRelease.keys.contains(k)) {
      if (first) _activate();
      return KeyEventResult.handled;
    }
    if (k==LogicalKeyboardKey.contextMenu || k==LogicalKeyboardKey.keyM) {
      if (band==2 && first && index<widget.items.length) widget.onOptions(widget.items[index].room);
      return KeyEventResult.handled;
    }
    final horizontal=k==LogicalKeyboardKey.arrowRight || k==LogicalKeyboardKey.arrowLeft;
    final vertical=k==LogicalKeyboardKey.arrowUp || k==LogicalKeyboardKey.arrowDown;
    if (!horizontal && !vertical) return KeyEventResult.ignored;
    if (horizontal) {
      final dx=k==LogicalKeyboardKey.arrowRight?1:-1;
      final col=band==0?action:band==1?filter:index%columns;
      if (col==0 && dx<0) {
        if (first) widget.onMenu();
        return KeyEventResult.handled;
      }
      if (band==0) {
        action=math.min(action+dx,widget.actions.length-1);
      } else if (band==1) {
        filter=math.min(filter+dx,widget.filters.length-1);
      } else if (col+dx<columns && index+dx<widget.items.length) {
        index+=dx;
      }
    } else if (k==LogicalKeyboardKey.arrowDown) {
      if (band==0) {
        band=1;
      } else if (band==1 && widget.items.isNotEmpty) {
        band=2;
      } else if (band==2 && (index~/columns+1)*columns<widget.items.length) {
        index=math.min(widget.items.length-1,index+columns);
      }
    } else {
      if (band==2 && index>=columns) {
        index-=columns;
      } else if (band>0) {
        band--;
      }
    }
    if (band==2 && index+columns*2>=widget.items.length && k==LogicalKeyboardKey.arrowDown) {
      widget.more?.call();
    }
    if (!mounted) return KeyEventResult.handled;
    setState((){});
    _align();
    return KeyEventResult.handled;
  }
  Widget _strip(int tier,List<_ShelfAction> actions,double height) {
    final keyMap=tier==0?actionKeys:filterKeys;
    return SizedBox(height:height,child:SingleChildScrollView(scrollDirection:Axis.horizontal,
      child:Row(children:[
        for (final pair in actions.indexed)
          Padding(key:keyMap.putIfAbsent(pair.$1,()=>GlobalKey()),
            padding:const EdgeInsets.fromLTRB(0,3,8,3),
            child:_tile(focused && band==tier && (tier==0?action:filter)==pair.$1,
              pair.$2.selected,(){
                setState(() {
                  band=tier;
                  if (tier==0) { action=pair.$1; } else { filter=pair.$1; }
                });
                widget.focus.requestFocus();
                _activate();
              },Padding(padding:const EdgeInsets.symmetric(horizontal:15),
                child:Center(child:ConstrainedBox(
                  constraints:BoxConstraints(maxWidth:math.max(100.0,MediaQuery.sizeOf(context).width*.54)),
                  child:Text(pair.$2.label,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(
                    fontSize:height<45?14:17,color:_tvInk,fontWeight:FontWeight.w600))))))),
      ])));
  }
  Widget _tile(bool hot,bool selected,VoidCallback tap,Widget content,{VoidCallback? options}) {
    return AstraFocusScale(hot,child:Semantics(focused:hot,selected:selected,button:true,child:Material(
      clipBehavior:Clip.antiAlias,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12),
        side:BorderSide(width:2.5,color:hot?_tvInk:selected?const Color(0xff88aeff):Colors.transparent)),
      color:hot?_tvActiveColor(context):selected?const Color(0xff244073):_tvPanel,
      child:InkWell(canRequestFocus:false,onTap:tap,onLongPress:options,child:content))));
  }
  Widget _profileHeading(MediaProfile data,double height,bool cover) {
    final season=widget.compactEpisodes;
    final heading=Theme.of(context).textTheme.titleLarge?.copyWith(color:_tvInk);
    return Padding(padding:const EdgeInsets.only(bottom:6),child:Row(children:[
      if (cover && data.picture!=null) ...[
        ClipRRect(borderRadius:BorderRadius.circular(season?12:48),
          child:SizedBox(width:season?200:82,height:season?116:82,
              child:_VisibleCover(widget.s.covers,data.picture,450))),
        const SizedBox(width:18),
      ],
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
        Text(widget.title,style:heading,maxLines:1,overflow:TextOverflow.ellipsis),
        if (widget.profileLine.isNotEmpty)
          Text(widget.profileLine,maxLines:1,overflow:TextOverflow.ellipsis,
            style:const TextStyle(color:_tvSoft,fontSize:15)),
        if (cover && season && data.summary.isNotEmpty)
          Text(data.summary,maxLines:1,overflow:TextOverflow.ellipsis,
            style:const TextStyle(color:_tvSoft,fontSize:15)),
        _strip(0,widget.actions,height),
      ])),
    ]));
  }

  Widget _episode(int pos,Room room,bool hot) {
    final mark=widget.progress[room.id];
    final caption=widget.items[pos].caption;
    final elapsed=mark==null?'':_duration(Duration(milliseconds:mark.positionMs));
    return _tile(hot,mark!=null,(){
      setState((){band=2;index=pos;});
      widget.focus.requestFocus();
      widget.onOpen(room);
    },Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:5),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisAlignment:MainAxisAlignment.center,
        children:[
          AstraFocusedTitle(room.title,focused:hot,style:const TextStyle(color:_tvInk,
            fontWeight:FontWeight.w600,fontSize:16)),
          if (caption.isNotEmpty || mark!=null)
            Text([if (elapsed.isNotEmpty) elapsed,if (caption.isNotEmpty) caption].join('  ·  '),
                maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_tvSoft,fontSize:13)),
          if (mark!=null) Padding(padding:const EdgeInsets.only(top:4),
            child:LinearProgressIndicator(value:mark.fraction,minHeight:3,backgroundColor:Colors.black45,
                color:const Color(0xff9ac8ff),semanticsLabel:ClientWords.of(context,'继续播放'),
                semanticsValue:elapsed)),
        ])),options:()=>widget.onOptions(room));
  }

  Widget _card(int pos) {
    final item=widget.items[pos];
    final room=item.room;
    final second=_secondRoomLabel(room);
    final hot=band==2 && focused && pos==index;
    if (widget.compactEpisodes) return _episode(pos,room,hot);
    if (room.id.source=='query') {
      final glyph=item.marked?AstraIcons.recent:AstraIcons.hot;
      return _tile(hot,false,(){
        setState((){band=2;index=pos;});
        widget.focus.requestFocus();
        widget.onOpen(room);
      },Padding(padding:const EdgeInsets.symmetric(horizontal:14),child:Row(children:[
        Icon(glyph,color:hot?_tvInk:_tvSoft,size:23),
        const SizedBox(width:12),
        Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,
            crossAxisAlignment:CrossAxisAlignment.start,children:[
          AstraFocusedTitle(room.title,focused:hot,
              style:const TextStyle(fontSize:16,color:_tvInk,fontWeight:FontWeight.w700)),
          Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_tvSoft,fontSize:13)),
        ])),
      ])),options:()=>widget.onOptions(room));
    }
    if (widget.tracks) {
      return _tile(hot,item.marked,(){
        setState((){band=2;index=pos;});
        widget.focus.requestFocus();
        widget.onOpen(room);
      },Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:7),child:Row(children:[
        SizedBox(width:38,child:Text((pos+1).toString().padLeft(2,'0'),
            maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_tvSoft))),
        ClipRRect(borderRadius:BorderRadius.circular(7),child:SizedBox.square(dimension:48,
            child:_VisibleCover(widget.s.covers,room.cover,112))),
        const SizedBox(width:12),
        Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,
          children:[
            Text(_primaryRoomLabel(room),maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(fontSize:16,color:_tvInk,fontWeight:FontWeight.bold)),
            Text(second,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:14,color:_tvSoft)),
          ])),
        if (MediaQuery.sizeOf(context).width>=490)
          ConstrainedBox(constraints:const BoxConstraints(maxWidth:96),child:Text(
            item.marked?'正在播放':item.caption,maxLines:1,overflow:TextOverflow.ellipsis,
            style:TextStyle(fontSize:14,color:item.marked?_tvInk:_tvSoft))),
      ])),options:()=>widget.onOptions(room));
    }
    return _tile(hot,item.marked,(){
      setState((){band=2;index=pos;});
      widget.focus.requestFocus();
      widget.onOpen(room);
    },Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Expanded(child:Stack(fit:StackFit.expand,children:[
        _VisibleCover(widget.s.covers,room.cover??room.avatar,480),
        if (item.caption.isNotEmpty) Positioned(right:6,bottom:6,left:6,child:Align(alignment:Alignment.bottomRight,
          child:Container(padding:const EdgeInsets.symmetric(horizontal:6,vertical:3),
            decoration:BoxDecoration(color:Colors.black87,borderRadius:BorderRadius.circular(6)),
            child:Text(item.caption,style:const TextStyle(fontSize:12,color:Colors.white),
              maxLines:1,overflow:TextOverflow.ellipsis)))),
        if (widget.progress[room.id] case final video?)
          Positioned(left:0,right:0,bottom:0,child:LinearProgressIndicator(
            value:video.fraction,minHeight:4,backgroundColor:Colors.black45,
            color:const Color(0xff9ac8ff),semanticsLabel:'观看进度',
            semanticsValue:_duration(Duration(milliseconds:video.positionMs)))),
        if (item.marked) const Positioned(left:7,top:6,child:Icon(Icons.check_circle,color:_tvInk)),
      ])),
      Padding(padding:const EdgeInsets.fromLTRB(12,7,12,0),child:AstraFocusedTitle(
        _primaryRoomLabel(room),focused:hot,style:const TextStyle(color:_tvInk,
          fontWeight:FontWeight.w700,fontSize:16))),
      Padding(padding:const EdgeInsets.fromLTRB(12,2,12,8),child:Text(second.isEmpty?room.id.source:second,
        maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_tvSoft,fontSize:14))),
    ]),options:()=>widget.onOptions(room));
  }
  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,box){
    final tiny=box.maxHeight<420;
    final scaler=MediaQuery.textScalerOf(context);
    final h=math.max(tiny?40.0:51.0,scaler.scale(17)*1.55+12);
    final words=widget.items.firstOrNull?.room.id.source=='query';
    final hasHeader=widget.profile!=null && !tiny &&
        box.maxHeight>h*2+scaler.scale(20)*4+160;
    final cover=box.maxWidth>=760 && scaler.scale(17)<=26 && box.maxHeight>510;
    final count=widget.compactEpisodes?
        ((box.maxWidth+4)/(math.max(168,scaler.scale(16)*10)+12)).floor().clamp(1,6).toInt():
        words?(box.maxWidth/math.max(252,scaler.scale(16)*15)).floor().clamp(1,4).toInt():
        widget.tracks ? 1 : (box.maxWidth/math.max(195,scaler.scale(16)*12)).floor().clamp(1,6).toInt();
    final extent=widget.compactEpisodes?math.max(72.0,scaler.scale(16)*3.2+22):
        words || widget.tracks ? math.max(68.0,scaler.scale(16)*3+16) : ((box.maxWidth-(count-1)*12)/count)*.55+scaler.scale(16)*3+22;
    if (columns!=count || extent+12!=step) {
      columns=count; step=extent+12;
      _align();
    }
    final summary=band==2 && widget.items.isNotEmpty?
        (words?widget.items[index].room.name+' · ':'')+_primaryRoomLabel(widget.items[index].room):
        band==0?widget.actions[action].label:widget.filters[filter].label;
    return Focus(focusNode:widget.focus,onKeyEvent:_key,onFocusChange:(v){
      if (!v) _cancelHold();
      setState(()=>focused=v);
      if (v) _align();
    },child:Semantics(liveRegion:focused,label:focused?summary:null,child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if (hasHeader)
          _profileHeading(widget.profile!,h,cover)
        else ...[
          if (!tiny) Padding(padding:const EdgeInsets.only(bottom:7),child:Text(widget.title,
            style:Theme.of(context).textTheme.titleLarge,maxLines:1,overflow:TextOverflow.ellipsis)),
          _strip(0,widget.actions,h),
        ],
        _strip(1,widget.filters,h),
        const SizedBox(height:6),
        Expanded(child:widget.items.isEmpty?Center(child:Text(widget.empty,textAlign:TextAlign.center)):
          GridView.builder(controller:scroll,padding:const EdgeInsets.all(4),itemCount:widget.items.length,
            gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:columns,
              mainAxisExtent:extent,crossAxisSpacing:12,mainAxisSpacing:12),
            itemBuilder:(_,i)=>_card(i))),
      ])));
  });
}

Future<int?> _shelfOptions(BuildContext context,Room room,List<String> actions)=>
    showDialog<int>(context:context,builder:(ctx)=>Dialog(backgroundColor:const Color(0xff121824),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520),
        child:SingleChildScrollView(padding:const EdgeInsets.all(18),child:Column(children:[
          Padding(padding:const EdgeInsets.all(10),child:Text(_primaryRoomLabel(room),
            maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_tvInk,fontSize:20))),
          for (final pair in actions.indexed)
            _TvRow(pair.$2,()=>Navigator.pop(ctx,pair.$1),autofocus:pair.$1==0),
        ])))));

class _TvChannels extends StatefulWidget {
  const _TvChannels(this.s,this.open,this.menu,this.focus);
  final Services s;
  final Future<void> Function(Room) open;
  final VoidCallback menu;
  final FocusNode focus;
  @override
  State<_TvChannels> createState()=>_TvChannelsState();
}
class _TvChannelsState extends State<_TvChannels> {
  Guide get guide=>widget.s.guide;
  StreamSubscription<void>? _catalogUpdates;
  String _list='';
  int _readVersion=0;
  bool _selecting=false;
  List<Room> channels=[];
  String group='',query='';
  bool favorites=false,plan=false,loading=false;
  String? issue;
  @override
  void initState(){
    super.initState();
    _readLocal();
    final source=guide;
    if (source is PlaylistEvents) {
      _catalogUpdates=(source as PlaylistEvents).playlistChanges.listen((_) {
        if (!mounted) return;
        // A local switch must remain usable during a slow subscription
        // refresh. An import can also change the choices without changing
        // the currently selected list.
        setState(_readLocal);
      });
    }
    unawaited(_read());
  }
  @override
  void dispose() {
    unawaited(_catalogUpdates?.cancel());
    super.dispose();
  }

  void _readLocal() {
    try {
      final next=guide.current;
      if (_list!=next) {
        _list=next;
        _readVersion++;
        loading=false;
        group='';
        query='';
        favorites=false;
        issue=null;
        channels=[];
      }
      channels=guide.channels;
      if (!channels.any((room)=>room.group==group)) group='';
    } catch (_) {
      issue='频道列表暂时不可用，请检查播放列表';
    }
  }

  Future<void> _pickPlaylist() async {
    if (_selecting || !mounted) return;
    _selecting=true;
    try {
      final previous=guide.current;
      final options=guide.playlists.entries.toList();
      if (options.length<2) { setState(_readLocal); return; }
      final picked=await _systemChoice(context,true,ClientWords.of(context,'IPTV 播放列表'),
          [for(final entry in options) entry.value],selected:options.indexWhere((e)=>e.key==previous));
      if (!mounted || picked==null || picked<0 || picked>=options.length) return;
      final entry=options[picked];
      if (guide.current!=previous || guide.playlists[entry.key]!=entry.value) {
        setState(_readLocal);
        notice(context,ClientWords.of(context,'同步设置已更改，请重新打开'));
        return;
      }
      if (entry.key==previous) return;
      guide.select(entry.key);
      setState(_readLocal);
    } catch (_) {
      if (mounted) notice(context,ClientWords.of(context,'频道列表暂时不可用，请检查播放列表'));
    } finally {
      _selecting=false;
      if (mounted && ModalRoute.of(context)?.isCurrent==true) widget.focus.requestFocus();
    }
  }
  Future<void> _read({bool refresh=false}) async {
    if (loading) return;
    final ticket=++_readVersion;
    setState((){loading=true; issue=null;});
    try {
      if (refresh && guide.current.isNotEmpty) {
        await guide.sync(guide.current);
      } else {
        await guide.ensureChannels();
      }
      if (mounted && ticket==_readVersion) issue=guide.error;
    } catch (_) {
      if (mounted && ticket==_readVersion) issue='频道列表暂时不可用，请检查播放列表';
    } finally {
      if (mounted && ticket==_readVersion) setState((){
        _readLocal();
        loading=false;
      });
    }
  }
  Future<void> _programme(Room room) async {
    final choice=await Navigator.of(context).push<Room>(MaterialPageRoute(
      builder:(ctx)=>_TvLayout(ClientWords.of(ctx,'节目单')+'  ·  '+room.name,_ProgrammeList(guide,room,
        (p)=>Navigator.pop(ctx,room.atProgramme(p)),directFocus:true,standalone:true))));
    if (choice!=null && mounted) await widget.open(choice);
    if (mounted) setState((){});
  }
  Future<void> _options(Room room) async {
    final saved=widget.s.library.follows(room.id);
    final i=await _shelfOptions(context,room,['播放频道','查看节目单',saved?'取消收藏':'收藏频道']);
    if (!mounted) return;
    if (i==0) await widget.open(room);
    if (i==1) await _programme(room);
    if (i==2) widget.s.library.favorite(room,!saved);
    if (mounted) setState((){});
  }
  @override
  Widget build(BuildContext context) {
    final library=widget.s.library;
    final lists=guide.playlists;
    final names={for (final room in channels) if (room.group.isNotEmpty) room.group};
    final items=<_ShelfRoom>[];
    final term=query.toLowerCase();
    for (final room in channels) {
      if (group.isNotEmpty && room.group!=group) continue;
      if (term.isNotEmpty && !(room.name+' '+room.title+' '+room.group).toLowerCase().contains(term)) continue;
      final saved=library.follows(room.id);
      if (favorites && !saved) continue;
      items.add((room:room,marked:saved,caption:plan?'查看节目单':
          room.group.isEmpty?'频道':room.group));
    }
    return _TvShelf(s:widget.s,title:'网络电视  ·  '+items.length.toString()+
        (loading?'  ·  加载中':issue==null?'':'  ·  刷新未完成'),
      focus:widget.focus,revision:(favorites,group,query,_list),
      items:items,onMenu:widget.menu,onOptions:_options,
      onOpen:(room) async {
        if (plan) { await _programme(room); return; }
        await widget.open(room);
        if (mounted) setState((){});
      },
      empty:loading?'正在加载频道':issue??(channels.isEmpty?'在 IPTV 设置中添加播放列表':
          favorites?'没有匹配的收藏频道，长按卡片或按菜单键收藏':'没有匹配的频道'),
      actions:[
        _action('全部频道',()=>setState((){favorites=false; plan=false;group='';query='';}),
            active:!favorites && !plan),
        _action('我的收藏',()=>setState((){favorites=!favorites;group='';}),active:favorites),
        _action('节目单',()=>setState(()=>plan=!plan),active:plan),
        if (lists.length>1) _action(ClientWords.of(context,'播放列表')+' · '+(lists[_list]??''),
            _pickPlaylist,id:'iptv.playlist'),
        _action('频道统计',()=>_roomBreakdown(context,widget.s,'频道统计',items.map((r)=>r.room),
            unit:'个',all:channels,allLabel:'全部频道')),
        _action('IPTV 设置',() async {
          await widget.s.manageTv(context);
          if (mounted) setState(_readLocal);
        }),
        _action('刷新',()=>_read(refresh:true)),
      ],filters:[
        _action('全部分组',()=>setState(()=>group=''),active:group.isEmpty),
        _action(query.isEmpty?'搜索频道':'清除搜索',() async {
          if (query.isNotEmpty) {setState(()=>query='');return;}
          final text=await _TvEditor.of(widget.s).askFor(context,widget.s,'搜索频道','频道名称或分组',share:true);
          if (mounted && text!=null) setState(()=>query=text);
        },active:query.isNotEmpty),
        for (final name in names)
          _action(name,()=>setState(()=>group=name),active:group==name),
      ]);
  }
}
