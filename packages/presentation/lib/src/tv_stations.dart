part of '../astra_presentation.dart';

String _primaryRoomLabel(Room item) {
  final text = item.title.trim();
  if (item.id.source == 'iptv' && item.name.trim().isNotEmpty) return item.name;
  return text.isEmpty ? item.name : text;
}

String _secondRoomLabel(Room item) {
  final text = _primaryRoomLabel(item);
  if (item.name.isNotEmpty && item.name != text) return item.name;
  if (item.title.isNotEmpty && item.title != text) return item.title;
  return item.group;
}

extension _RoomChooser on _Playing {
  Future<void> _chooseStation() async {
    if (_choosing || !mounted || locked || floating) return;
    _choosing = true;
    _hide?.cancel();
    try {
      final library = widget.s.library;
      final channel = room.id.source == 'iptv';
      final values = <RoomId,Room>{};
      void add(Iterable<Room> candidates) {
        for (final r in candidates) {
          if (r.id.source == 'replay' || r.timeshift != null) continue;
          values.putIfAbsent(r.id,() => r);
        }
      }
      if (channel) add(widget.s.guide.forChannel(room));
      add(_activeGroup??const <Room>[]);
      add(RoomQueue(library).read());
      add(library.favorites);
      add(library.history);
      values[room.id] = room;
      final snapshot = room.id;
      final result = await showGeneralDialog<_RoomPick>(context:context,
        barrierDismissible:true,barrierLabel:'关闭房间列表',
        barrierColor:Colors.black26,transitionDuration:const Duration(milliseconds:180),
        transitionBuilder:(_,animation,_,child) => SlideTransition(
          position:Tween<Offset>(begin:const Offset(1,0),end:Offset.zero)
            .animate(CurvedAnimation(parent:animation,curve:Curves.easeOut)),child:child),
        pageBuilder:(_,_,_) => _StationList(values.values.toList(),snapshot,widget.s,_rotation!=null));
      if(result==null || !mounted || leaving || room.id!=snapshot) return;
      if(result.settings) {
        await _switchSettings();
      } else if(result.rotation) {
        _toggleRotation(first:result.room);
      } else if(result.room case final target?) {
        if(target.id!=snapshot) await switchTo(target);
      }
    } finally {
      _choosing = false;
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        _advance.observe(session);
        _cinemaFocus.requestFocus();
        _armHide();
      }
    }
  }
}

class _StationList extends StatefulWidget {
  const _StationList(this.rooms,this.active,this.s,this.rotating);
  final Services s;
  final bool rotating;
  final List<Room> rooms;
  final RoomId active;
  @override State<_StationList> createState() => _StationListState();
}

class _StationListState extends State<_StationList> {
  late int index = math.max(0,widget.rooms.indexWhere((r) => r.id == widget.active));
  final scroll = ScrollController();
  double step = 90;
  bool _leaving = false;

  void _align() {
    if (!mounted || !scroll.hasClients || !scroll.position.hasContentDimensions) return;
    final start = index*step;
    final end = start + step - scroll.position.viewportDimension;
    final desired = start < scroll.offset ? start : (end > scroll.offset ? end : scroll.offset);
    scroll.jumpTo(desired.clamp(0.0,scroll.position.maxScrollExtent));
  }
  void _move(int delta) {
    final i = (index + delta).clamp(0,widget.rooms.length-1);
    if (index != i) setState(() => index=i);
    _align();
  }
  void _leave([Room? choice]) {
    if (_leaving) return;
    _leaving = true;
    Navigator.pop<_RoomPick>(context,choice==null?null:(room:choice,rotation:false,settings:false));
  }

  bool managing=false;
  Future<void> _queue() async {
    if(managing || _leaving) return;
    managing=true;
    try {
      final result=await _roomSheet<_RoomPick>(context,
        _QueueEditor(widget.s,current:widget.rooms.firstWhere((room)=>room.id==widget.active),
            candidate:widget.rooms[index],rotating:widget.rotating),
        width:478,label:'关闭轮播列表');
      if(!mounted || _leaving || result==null) return;
      _leaving=true;
      Navigator.pop(context,result);
    } finally {
      managing=false;
    }
  }
  KeyDownEvent? _confirm;
  KeyEventResult _keys(FocusNode _,KeyEvent e) {
    final key=e.logicalKey;
    if(key==LogicalKeyboardKey.select || key==LogicalKeyboardKey.enter ||
        key==LogicalKeyboardKey.numpadEnter || key==LogicalKeyboardKey.space) {
      if(e is KeyDownEvent) _confirm=e;
      if(e is KeyUpEvent) {
        final down=_confirm;
        _confirm=null;
        if(down!=null && down.logicalKey==key && !managing && !_leaving) {
          if(e.timeStamp-down.timeStamp>=const Duration(milliseconds:500)) {
            unawaited(_queue());
          } else {
            _leave(widget.rooms[index]);
          }
        }
      }
      return KeyEventResult.handled;
    }
    if(e is KeyUpEvent) return KeyEventResult.ignored;
    _confirm=null;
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
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final main = size.width >= 1100 ? 23.0 : 19.0;
    final sub = main-2;
    final scale = MediaQuery.textScalerOf(context);
    step = 34 + (scale.scale(main)+scale.scale(sub))*1.45;
    return SafeArea(child:Align(alignment:Alignment.centerRight,child:Material(
      color:_tvPanel,borderRadius:const BorderRadius.horizontal(left:Radius.circular(20)),
      child:SizedBox(width:math.min(size.width,math.max(346.0,size.width*.43)),height:size.height,
        child:Focus(autofocus:true,onKeyEvent:_keys,onFocusChange:(focused) { if(!focused) _confirm=null; },
          child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[
            Row(children:[
              Expanded(child:Text('房间列表 · ' + widget.rooms.length.toString(),maxLines:1,
                overflow:TextOverflow.ellipsis,style:TextStyle(color:_tvInk,fontSize:main,fontWeight:FontWeight.bold))),
              ExcludeFocus(child:IconButton(tooltip:'轮播列表',onPressed:_queue,icon:const Icon(Icons.playlist_play,color:_tvInk))),
              ExcludeFocus(child:IconButton(tooltip:'关闭',onPressed:() => _leave(),icon:const Icon(Icons.close,color:_tvInk))),
            ]),
            const SizedBox(height:8),
            Expanded(child:ListView.builder(controller:scroll,itemCount:widget.rooms.length,
              itemExtent:step,itemBuilder:(context,i) {
                final item = widget.rooms[i];
                final focused = index == i, active = item.id == widget.active;
                final subtitle = _secondRoomLabel(item);
                return Padding(padding:const EdgeInsets.symmetric(vertical:4,horizontal:3),
                  child:Semantics(selected:active,focused:focused,button:true,
                    child:Material(color:focused ? _tvActiveColor(context) : const Color(0xff252e40),
                      clipBehavior:Clip.antiAlias,shape:RoundedRectangleBorder(
                        borderRadius:BorderRadius.circular(12),
                        side:BorderSide(width:2.5,color:focused ? _tvInk : Colors.transparent)),
                      child:InkWell(canRequestFocus:false,onTap:() => _leave(item),
                        onLongPress:() { setState(()=>index=i); unawaited(_queue()); },child:Padding(
                        padding:const EdgeInsets.symmetric(horizontal:14),child:Row(children:[
                          if (active) const Padding(padding:EdgeInsets.only(right:10),
                            child:Icon(Icons.equalizer,color:_tvInk,semanticLabel:'播放中')),
                          Expanded(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
                            _FocusedTitle(_primaryRoomLabel(item),focused,
                              TextStyle(fontSize:main,color:_tvInk,fontWeight:FontWeight.w700,height:1.3)),
                            if (subtitle.isNotEmpty) Text(subtitle,maxLines:1,overflow:TextOverflow.ellipsis,
                              style:TextStyle(fontSize:sub,fontWeight:FontWeight.w600,color:_tvSoft,height:1.3)),
                          ])),
                        ]))))));
              })),
            if (size.height > 380) const Padding(padding:EdgeInsets.only(top:12),child:
              Text('确认换台　长按确认或右键打开轮播',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:_tvSoft,fontSize:15))),
          ])))))));
  }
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
