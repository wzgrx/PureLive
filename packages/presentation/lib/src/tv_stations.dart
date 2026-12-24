part of '../astra_presentation.dart';

String _primaryRoomLabel(Room item) {
  final text = item.title.trim();
  if (item.id.source == 'iptv' && item.name.trim().isNotEmpty) return item.name;
  return text.isEmpty ? item.name : text;
}

String _secondRoomLabel(Room item) {
  final text = _primaryRoomLabel(item);
  if (item.name.isNotEmpty && item.name != text) return item.name;
  final title=item.playbackTitle;
  if (title.isNotEmpty && title != text) return title;
  return item.group;
}

/// Keep station order fixed while the dialog is open. Resolve stored rooms
/// when scrolled into view, then re-read the selected key on confirmation.
/// This keeps focus stable if another window edits or reorders the shelf.
final class _StationChoices {
  _StationChoices(this.active,this.library,this.origin) {
    reload();
  }
  final Library library;
  final List<Room> origin;
  late final LibraryIndex? _lookup=library is LibraryIndex ? library as LibraryIndex : null;

  void reload() {
    _entries.clear();
    _direct.clear();
    _recent.clear();
    void add(Iterable<Room> candidates) {
      for (final room in candidates) {
        if (room.id.source=='replay' || room.timeshift!=null) continue;
        _entries.putIfAbsent(room.id.key,()=>null);
        _direct.putIfAbsent(room.id.key,()=>room);
      }
    }
    add(origin);
    add(RoomQueue(library).read());
    final db=_lookup;
    if (db==null) {
      add(library.favorites);
      add(library.history);
    } else {
      for (final shelf in const [StoredShelf.follow,StoredShelf.history]) {
        for (final key in db.orderedKeys(shelf)) {
          if (!key.startsWith('replay:')) _entries.putIfAbsent(key,()=>shelf);
        }
      }
    }
    _entries[active.id.key]=null;
    _direct[active.id.key]=active;
    // Preserve the identity under a held remote key. Deleted slots stay
    // disabled until the next opening. New candidates append in shelf order.
    final known=_order.toSet();
    _order.addAll(_entries.keys.where((key)=>!known.contains(key)));
  }

  final Room active;
  final _entries=<String,StoredShelf?>{};
  final _direct=<String,Room>{};
  final _recent=<String,Room>{};
  final _order=<String>[];
  int get length=>_order.length;
  int get selected=>_order.indexOf(active.id.key);

  Room? at(int index,{bool confirm=false}) {
    final key=_order[index];
    final shelf=_entries[key];
    if (shelf==null) return _direct[key];
    final cached=_recent.remove(key);
    final room=confirm || cached==null ? _lookup?.roomByKey(shelf,key) : cached;
    if (room==null || room.id.key!=key || room.timeshift!=null) return null;
    if (_recent.length>=40) _recent.remove(_recent.keys.first);
    _recent[key]=room;
    return room;
  }
}

typedef _ChannelPick = ({Room room,int? position,int? total});

/// A transient header shares the player's measured caption exclusion area.
class _ChannelHint extends StatelessWidget {
  const _ChannelHint(this.pick,this.services);
  final _ChannelPick pick;
  final Services services;

  @override
  Widget build(BuildContext context) {
    final item=pick.room;
    final title=_primaryRoomLabel(item);
    final site=services.catalog.all.where((s)=>s.id==item.id.source).firstOrNull;
    final mark=_SiteBadge.image(item.id.source);
    final detail=[_secondRoomLabel(item),if (site!=null) site.title].where((v)=>v.isNotEmpty).join(' · ');
    final label=pick.position==null?null:'${pick.position} / ${pick.total}';
    return IgnorePointer(child:SafeArea(bottom:false,child:LayoutBuilder(builder:(context,box) {
      final unit=_tvMenuUnit(context);
      final inset=box.maxWidth*.04;
      final width=math.min(box.maxWidth-2*inset,math.max(420.0,box.maxWidth*.48));
      if (width<120 || box.maxHeight<unit*1.5+30) return const SizedBox.shrink();
      final showMark=mark!=null && width>=unit*10 && box.maxHeight>=76;
      final showDetail=detail.isNotEmpty && box.maxHeight>=unit*3+36;
      final top=math.min(box.maxHeight*.2,math.max(0.0,box.maxHeight-(showDetail?unit*3:unit*1.5)-36));
      return Align(alignment:Alignment.topLeft,heightFactor:1,child:Padding(
        padding:EdgeInsets.only(left:inset,top:top),
        child:Semantics(liveRegion:true,child:Container(
          width:width,padding:const EdgeInsets.symmetric(horizontal:16,vertical:12),
          decoration:BoxDecoration(color:const Color(0xde070c19),borderRadius:BorderRadius.circular(15)),
          child:Row(children:[
            if (showMark) ...[AstraSiteMark(mark,size:39),const SizedBox(width:14)],
            Expanded(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(title,maxLines:1,overflow:TextOverflow.ellipsis,
                  style:_tvMenuText(context).copyWith(color:Colors.white,fontWeight:FontWeight.w600,height:1.35)),
              if (showDetail) Text(detail,maxLines:1,overflow:TextOverflow.ellipsis,
                  style:_tvMenuDetail(context).copyWith(color:const Color(0xffd0d9e8),height:1.35)),
            ])),
            if (label!=null && width>=unit*12) ...[
              const SizedBox(width:12),
              ConstrainedBox(constraints:BoxConstraints(maxWidth:width*.34),
                child:DecoratedBox(decoration:BoxDecoration(color:Colors.white12,borderRadius:BorderRadius.circular(9)),
                  child:Padding(padding:const EdgeInsets.symmetric(horizontal:9,vertical:4),
                    child:FittedBox(fit:BoxFit.scaleDown,child:Text(label,maxLines:1,
                        style:_tvMenuDetail(context).copyWith(color:Colors.white,height:1.25)))))),
            ],
          ]),
        )),
      ));
    })));
  }
}

extension _RoomChooser on _Playing {
  // Resolve a burst against the opening order once, not by starting a
  // decoder, chat subscription and history write for every intermediate row.
  _ChannelPick? _channelTarget(int delta) {
    final current=room;
    final book=RoomQueue(widget.s.library);
    final tv=widget.s.televisionLayout;
    final iptv=current.id.source=='iptv';
    List<Room>? items=iptv?null:_activeGroup;
    if (items==null && tv && !widget.related && widget.origin.length>1 &&
        widget.origin.any((item)=>item.id==current.id)) {
      items=widget.origin;
    }
    if (items==null && iptv) items=widget.s.guide.channels;
    if (items==null) {
      final queue=book.read();
      if (queue.any((item)=>item.id==current.id)) items=queue;
    }
    if (items==null) {
      var next=current;
      for (var i=0;i<delta.abs();i++) {
        final adjacent=book.adjacentFollow(next.id,forward:delta>0);
        if (adjacent==null) return null;
        next=adjacent;
      }
      return (room:next,position:null,total:null);
    }
    if (items.isEmpty) return null;
    final start=items.indexWhere((item)=>item.id==current.id);
    var index=start<0 && delta<0?0:start;
    var left=delta.abs();
    // Keep the original snapshot (often thousands of follows). Walk only
    // as far as requested, skipping finite videos in mixed TV directories.
    while (left>0) {
      var checked=0;
      do {
        if (++checked>items.length) return null;
        index=(index+delta.sign)%items.length;
      } while (tv && items[index].finitePlayback);
      left--;
    }
    return (room:items[index],position:index+1,total:items.length);
  }

  bool get _canTune => mounted && widget.s.televisionLayout && !seekable &&
      _front && !leaving && !locked && !floating && !_inApp && !_choosing &&
      !_tvMenuOpen && !_editingCaption && !_transcriptPane && !dragging &&
      !_needsSilence && _cinemaFocus.hasPrimaryFocus && ModalRoute.isCurrentOf(context)==true;

  void _cancelTuning() {
    _channelTimer?.cancel();
    _channelTimer=null;
    _tuningRemote=null;
    _channelDelta=0;
  }

  bool _tune(int step,{required bool channelKey,bool Function()? valid}) {
    if (!_canTune || !channelKey && controls) return false;
    if (!channelKey && widget.origin.length<2 && room.id.source!='iptv' &&
        !RoomQueue.eligible(room)) return false;
    final previous=_tuningRemote;
    if ((previous==null)!=(valid==null) || previous?.call()==false) _cancelTuning();
    _tuningRemote=valid;
    _channelDelta+=step;
    _channelTimer?.cancel();
    _channelTimer=Timer(const Duration(milliseconds:300),() {
      final delta=_channelDelta;
      _cancelTuning();
      if (delta==0 || !_canTune || valid?.call()==false) return;
      final target=_channelTarget(delta);
      if (target==null) {
        if (!channelKey && delta>0) _focusLiveBar();
        else notice(context,'暂无其他在播房间');
      } else if (target.room.id!=room.id) {
        unawaited(switchTo(target.room,tuning:controls?null:target));
      }
    });
    return true;
  }

  Future<void> _chooseStation() async {
    if (_choosing || !mounted || locked || floating) return;
    _cancelTuning();
    _choosing = true;
    _hide?.cancel();
    try {
      final library = widget.s.library;
      final snapshot=room.id,visit=remoteGeneration;
      final activeGroup=_activeGroup;
      final source=activeGroup??(widget.related?const <Room>[]:widget.origin);
      final choices=_StationChoices(room,library,[
        if (room.id.source=='iptv') ...widget.s.guide.forChannel(room),
        ...?activeGroup,
      ]);
      final result = await showGeneralDialog<_RoomPick>(context:context,
        barrierDismissible:true,barrierLabel:ClientWords.of(context,'关闭房间列表'),
        barrierColor:Colors.black26,transitionDuration:const Duration(milliseconds:180),
        transitionBuilder:(_,animation,_,child) => SlideTransition(
          position:Tween<Offset>(begin:const Offset(1,0),end:Offset.zero)
            .animate(CurvedAnimation(parent:animation,curve:Curves.easeOut)),child:child),
        pageBuilder:(_,_,_) => _StationList(choices,widget.s,_rotation!=null,widget.followUpdates,source));
      if(result==null || !mounted || leaving || room.id!=snapshot || visit!=remoteGeneration ||
          ModalRoute.isCurrentOf(context)!=true) return;
      if(result.settings) {
        await _switchSettings();
      } else if(result.rotation) {
        _toggleRotation(first:result.room);
      } else if(result.room case final target?) {
        if(target.id!=snapshot) await switchTo(target);
      }
    } finally {
      _choosing=false;
      _rotation?.observe();
      _recheckRotation();
      if (mounted && !leaving && ModalRoute.of(context)?.isCurrent == true) {
        _advance.observe(session);
        _cinemaFocus.requestFocus();
        _armHide();
      }
    }
  }
}

class _StationList extends StatefulWidget {
  const _StationList(this.rooms,this.s,this.rotating,this.followUpdates,this.source);
  final List<Room> source;
  final ValueListenable<int> followUpdates;
  final Services s;
  final bool rotating;
  final _StationChoices rooms;
  @override State<_StationList> createState() => _StationListState();
}

class _StationListState extends State<_StationList> with _PlaybackPanel<_StationList> {
  @override
  String get panelTitle=>ClientWords.of(context,'房间列表')+' · '+widget.rooms.length.toString();

  @override
  Future<bool> panelPress(String action) async {
    if (!panelVisible || managing || _leaving || widget.rooms.length==0) return false;
    _cancelHold();
    switch(action) {
      case 'up':_move(-1);
      case 'down':_move(1);
      case 'left':_move(-5);
      case 'right':_move(5);
      case 'back':_leave();
      case 'ok':_choose(index);
      default:return false;
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    widget.followUpdates.addListener(_reloadStations);
  }

  void _reloadStations() => setState(widget.rooms.reload);

  late int index = widget.rooms.selected;
  final scroll = ScrollController();
  final _focus = FocusNode(debugLabel:'房间列表');
  double step = 90;
  bool _leaving = false;
  Timer? _hold;
  PhysicalKeyboardKey? _heldKey;

  void _cancelHold() {
    _hold?.cancel();
    _hold = null;
    _heldKey = null;
  }

  void _align() { if (mounted) _revealQueueEntry(scroll,index,step); }
  void _move(int delta) {
    final i = (index + delta).clamp(0,widget.rooms.length-1);
    if (index != i) setState(() => index=i);
    _align();
  }
  void _leave([Room? choice]) {
    if (_leaving || managing || ModalRoute.isCurrentOf(context) != true) return;
    _cancelHold();
    _leaving = true;
    Navigator.pop<_RoomPick>(context,choice==null?null:(room:choice,rotation:false,settings:false));
  }

  Room? _confirmed(int position) {
    final target=widget.rooms.at(position,confirm:true);
    if (target==null && mounted) {
      setState((){});
      notice(context,ClientWords.of(context,'房间已变化'));
    }
    return target;
  }

  void _choose(int position) {
    if (_leaving || managing || ModalRoute.isCurrentOf(context)!=true) return;
    final target=_confirmed(position);
    if (target!=null) _leave(target);
  }

  bool managing=false;
  Future<void> _queue() async {
    if(managing || _leaving || ModalRoute.isCurrentOf(context)!=true) return;
    _cancelHold();
    final candidate=_confirmed(index);
    if (candidate==null) return;
    managing=true;
    try {
      final result=await _roomSheet<_RoomPick>(context,
        _QueueEditor(widget.s,current:widget.rooms.active,
            candidate:candidate,origin:widget.source,rotating:widget.rotating),
        width:478,label:ClientWords.of(context,'关闭轮播列表'));
      if(!mounted || _leaving || ModalRoute.isCurrentOf(context)!=true) return;
      if(result==null) { _reloadStations();return; }
      _leaving=true;
      Navigator.pop(context,result);
    } finally {
      managing=false;
      if (mounted && !_leaving && ModalRoute.isCurrentOf(context) == true) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_leaving && ModalRoute.isCurrentOf(context) == true && _focus.canRequestFocus) {
            _focus.requestFocus();
          }
        });
      }
    }
  }
  KeyEventResult _keys(FocusNode _,KeyEvent e) {
    if (managing || _leaving || ModalRoute.isCurrentOf(context) != true) {
      return KeyEventResult.handled;
    }
    final key=e.logicalKey;
    if (_TvConfirmRelease.keys.contains(key)) {
      if(e is KeyDownEvent) {
        if (e.synthesized) return KeyEventResult.handled;
        _cancelHold();
        final physical=e.physicalKey;
        _heldKey = physical;
        _hold = Timer(const Duration(milliseconds:550), () {
          final open = mounted && !managing && !_leaving && ModalRoute.isCurrentOf(context) == true;
          _cancelHold();
          if (open) {
            _TvConfirmRelease.capture(physical);
            unawaited(_queue());
          }
        });
      } else if(e is KeyUpEvent) {
        final active = _heldKey == e.physicalKey;
        if (active) _cancelHold();
        if(active && !e.synthesized && !managing && !_leaving &&
            ModalRoute.isCurrentOf(context) == true) {
          _choose(index);
        }
      }
      return KeyEventResult.handled;
    }
    if(e is KeyUpEvent) return KeyEventResult.ignored;
    if(e.synthesized) return KeyEventResult.handled;
    _cancelHold();
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      _move(key == LogicalKeyboardKey.arrowDown ? 1 : -1);
    } else if (key == LogicalKeyboardKey.pageDown || key == LogicalKeyboardKey.pageUp) {
      _move(key == LogicalKeyboardKey.pageDown ? 5 : -5);
    } else if(key==LogicalKeyboardKey.arrowRight || key==LogicalKeyboardKey.contextMenu) {
      if(e is KeyDownEvent) unawaited(_queue());
    } else if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.escape) {
      if (e is KeyDownEvent) _leave();
    } else { return KeyEventResult.ignored; }
    return KeyEventResult.handled;
  }
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback((_) => _align());
  }
  @override void dispose() {
    widget.followUpdates.removeListener(_reloadStations);
    _cancelHold();
    _focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final menu=_tvMenuText(context),detail=_tvMenuDetail(context);
    final heading=_tvMenuHeading(context);
    final activePage=ModalRoute.isCurrentOf(context)==true && TickerMode.valuesOf(context).enabled;
    final scale=MediaQuery.textScalerOf(context);
    final unit=scale.scale(menu.fontSize!),secondary=scale.scale(detail.fontSize!);
    final titleHeight=scale.scale(heading.fontSize!)*1.45;
    final height=size.height-MediaQuery.paddingOf(context).vertical;
    final bodyHeight=height-36-math.max(48.0,titleHeight);
    final twoLines=math.max(76.0,30+(unit+secondary)*1.45);
    final showSubtitle=bodyHeight>=twoLines;
    step=showSubtitle?twoLines:math.max(56.0,20+unit*1.45);
    final showHint=height>380 && bodyHeight>=step*2+secondary*3+12;
    final panelWidth=math.min(size.width,math.max(math.max(346.0,unit*16),size.width*.43));
    return SafeArea(child:Align(alignment:Alignment.centerRight,child:Material(
      color:_tvPanel,borderRadius:const BorderRadius.horizontal(left:Radius.circular(20)),
      child:SizedBox(width:panelWidth,height:double.infinity,
        child:Focus(focusNode:_focus,autofocus:true,onKeyEvent:_keys,onFocusChange:(focused) {
          if(!focused) {
            _cancelHold();
          }
        },
          child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[
            Row(children:[
              Expanded(child:Text(panelTitle,maxLines:1,overflow:TextOverflow.ellipsis,style:heading)),
              ExcludeFocus(child:IconButton(tooltip:ClientWords.of(context,'轮播列表'),onPressed:_queue,
                  icon:const Icon(AstraIcons.episodes,color:_tvInk))),
              ExcludeFocus(child:IconButton(tooltip:ClientWords.of(context,'关闭'),onPressed:() => _leave(),
                  icon:const Icon(Icons.close,color:_tvInk))),
            ]),
            const SizedBox(height:8),
            Expanded(child:ListView.builder(controller:scroll,itemCount:widget.rooms.length,
              itemExtent:step,itemBuilder:(context,i) {
                final item = widget.rooms.at(i);
                final focused = index == i, active = item?.id == widget.rooms.active.id;
                final subtitle = item==null?'':[
                  if (!active && item.status==Broadcast.live) ClientWords.of(context,'直播中'),
                  if (!active && item.status==Broadcast.offline) ClientWords.of(context,'未开播'),
                  _secondRoomLabel(item),
                ].where((part)=>part.isNotEmpty).join(' · ');
                final title = item==null?ClientWords.of(context,'房间已变化'):_primaryRoomLabel(item);
                return _tvQueueEntry(context,title:title,subtitle:subtitle,showSubtitle:showSubtitle,
                    active:active,focused:focused,activePage:activePage,menu:menu,detail:detail,
                    onTap:item==null?null:() => _choose(i),
                    onHold:item==null?null:() { setState(()=>index=i); unawaited(_queue()); });
              })),
            if (showHint) Padding(padding:const EdgeInsets.only(top:12),child:
              AstraText('确认换台　长按确认或右键打开轮播',maxLines:2,overflow:TextOverflow.ellipsis,style:detail)),
          ])))))));
  }
}

void _revealQueueEntry(ScrollController scroll,int index,double step) {
  if (!scroll.hasClients || !scroll.position.hasContentDimensions ||
      !scroll.position.hasViewportDimension) return;
  final start = index*step;
  final height=scroll.position.viewportDimension;
  if (height<=0) return;
  final end = start + step - height;
  final desired = step>=height || start<scroll.offset ? start : math.max(end,scroll.offset);
  final offset=desired.clamp(0.0,scroll.position.maxScrollExtent).toDouble();
  if ((offset-scroll.offset).abs()>.5) scroll.jumpTo(offset);
}

Widget _tvQueueEntry(BuildContext context,{required String title,required String subtitle,
    required bool showSubtitle,required bool active,required bool focused,required bool activePage,
    required TextStyle menu,required TextStyle detail,required VoidCallback? onTap,
    VoidCallback? onHold,bool paused=false}) {
  return Padding(padding:const EdgeInsets.symmetric(vertical:4,horizontal:3),
    child:Semantics(selected:active,focused:focused,button:true,enabled:onTap!=null,
      child:Material(color:focused ? _tvActiveColor(context) : const Color(0xff252e40),
        clipBehavior:Clip.antiAlias,shape:RoundedRectangleBorder(
          borderRadius:BorderRadius.circular(12),
          side:BorderSide(width:2.5,color:focused ? _tvInk : Colors.transparent)),
        child:InkWell(canRequestFocus:false,onTap:onTap,
          onLongPress:onHold,child:Padding(
          padding:const EdgeInsets.symmetric(horizontal:14),child:Row(children:[
            if (active) Padding(padding:const EdgeInsets.only(right:10),
              child:Icon(paused?Icons.pause:Icons.equalizer,color:_tvInk,
                  semanticLabel:ClientWords.of(context,paused?'已暂停':'播放中'))),
            Expanded(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
              _FocusedTitle(showSubtitle || subtitle.isEmpty?title:title+' · '+subtitle,
                focused && activePage,menu.copyWith(fontWeight:FontWeight.w700,height:1.3)),
              if (showSubtitle && subtitle.isNotEmpty) Text(subtitle,maxLines:1,overflow:TextOverflow.ellipsis,
                style:detail.copyWith(height:1.3)),
            ])),
          ]))))));
}

class _FocusedTitle extends StatefulWidget {
  const _FocusedTitle(this.text,this.active,this.style);
  final String text;
  final bool active;
  final TextStyle style;
  @override State<_FocusedTitle> createState() => _FocusedTitleState();
}

class _FocusedTitleState extends State<_FocusedTitle> {
  final controller = ScrollController();
  int mark = 0;
  Timer? timer;
  @override
  void didUpdateWidget(_FocusedTitle old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.active != widget.active || old.style != widget.style) _start();
  }
  @override
  void didChangeDependencies() { super.didChangeDependencies(); _start(); }
  void _start() {
    final serial = ++mark;
    timer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || serial != mark || !controller.hasClients) return;
      controller.jumpTo(0);
      if (widget.active && !MediaQuery.disableAnimationsOf(context)) _slide(serial,true);
    });
  }
  void _slide(int serial,bool forward) {
    timer = Timer(const Duration(milliseconds:1100),() async {
      if (!mounted || serial != mark || !controller.hasClients || !widget.active) return;
      final length = controller.position.maxScrollExtent;
      if (length <= 0) return;
      await controller.animateTo(forward ? length : 0,
          duration:Duration(milliseconds:(length*22).round().clamp(900,60000)),curve:Curves.linear);
      if (mounted && mark == serial) _slide(serial,!forward);
    });
  }
  @override
  void dispose() { timer?.cancel(); controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    if (!widget.active || MediaQuery.disableAnimationsOf(context)) {
      return Text(widget.text,style:widget.style,maxLines:1,overflow:TextOverflow.ellipsis);
    }
    return SingleChildScrollView(scrollDirection:Axis.horizontal,controller:controller,
      physics:const NeverScrollableScrollPhysics(),child:Text(widget.text,style:widget.style,maxLines:1));
  }
}
