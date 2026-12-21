part of '../astra_presentation.dart';

class _EpisodeMenu extends StatefulWidget {
  const _EpisodeMenu(this.store,this.queue,this.media,{super.key,this.inlineSelection,this.creator});
  final ValueChanged<Room?>? inlineSelection;
  final StreamInfo? media;
  bool get video=>media?.annotations!=null || media?.videoFiles!=null;
  final Room? creator;
  final Library store;
  final EpisodeQueue queue;
  List<Room> get rooms=>queue.items;
  @override
  State<_EpisodeMenu> createState() => _EpisodeMenuState();
}

class _EpisodeMenuState extends State<_EpisodeMenu> with _PlaybackPanel<_EpisodeMenu> {
  @override
  bool get inlinePanel=>widget.inlineSelection!=null;
  late bool autoplay=((widget.video?widget.store.preference('video.autoNext'):null)??
      widget.store.preference('replayAutoNext'))!=false;
  int get current=>widget.queue.index;
  // One catalogue read per panel. Reordering parts changes their visible
  // number, but not their content id. Never show a mark on the wrong row.
  late final VideoBookmark? _mark=_readMark();
  VideoBookmark? _readMark() {
    final series=widget.media?.annotations?.chapter?.series;
    if (series==null) return null;
    try {
      final raw=widget.store.preference(VideoBookmark.key);
      return raw is Json?VideoBookmark.parse(series,raw[series]):null;
    } catch (_) {
      return null;
    }
  }

  int? _savedAt(Room item) {
    final mark=_mark;
    final cid=item.episodeCid.isNotEmpty?item.episodeCid:widget.media?.episodeContentIds[item.id];
    if (widget.media?.sharedPageFile(cid)==true) return null;
    if (mark!=null && cid==mark.cid) {
      if (!mark.resumable) return null;
      if (mark.season) return item.id.value=='episode:'+mark.episode?mark.positionMs:null;
      return TrackId.parse(item)?.$1==mark.series?mark.positionMs:null;
    }
    try {
      // A different episode can own the series bookmark. Only a record
      // keyed by the current CID is safe when the publisher has reordered it.
      final parts=ReplayParts.of(item.id);
      if (parts!=null && !parts.soop && cid!=null) {
        final pos=parts.at(widget.store,cid);
        if (pos!=null) return pos>0?pos:null;
        if (parts.recent(widget.store)!=null) return null;
      }
      if (mark!=null) return null;
      final legacy=widget.store.preference('resume.'+ReplayProgress.identity(item).key);
      final pos=ReplayParts.milliseconds(legacy);
      return pos!=null && pos>0?pos:null;
    } catch (_) {
      return null;
    }
  }
  ScrollController? _scroll;

  final _rows=<int,FocusNode>{};
  final _automatic=FocusNode(debugLabel:'Episode autoplay');
  int? _movingTo;
  int _focusTicket=0;
  double _extent=0,_viewport=0;
  bool _closing=false;

  @override
  String get panelTitle=>ClientWords.of(context,'分集')+' · '+widget.rooms.length.toString();

  FocusNode _row(int index)=>_rows.putIfAbsent(index,()=>FocusNode(debugLabel:'Episode $index'));

  int? get _focusedIndex=>_movingTo??_rows.entries.where((entry)=>entry.value.hasFocus)
      .firstOrNull?.key;

  void cancelPendingFocus() {
    _focusTicket++;
    _movingTo=null;
  }

  // The scroll offset is in logical pixels. Changing text scale or the
  // available height can leave a kept-alive focus node outside the viewport.
  bool _inView(int index) {
    final controller=_scroll;
    if (controller==null || !controller.hasClients || _extent<=0) return false;
    final position=controller.position;
    if (!position.hasContentDimensions || position.viewportDimension<=0) return false;
    final top=index*_extent-position.pixels;
    return math.min(top+_extent,position.viewportDimension)-math.max(0.0,top)>=
        math.min(_extent,position.viewportDimension)-1;
  }

  void _layoutChanged(double extent,double viewport) {
    if (extent==_extent && viewport==_viewport) return;
    _extent=extent;
    _viewport=viewport;
    final index=_focusedIndex;
    if (index==null || _closing || viewport<=0) return;
    final ticket=_focusTicket;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _closing || ticket!=_focusTicket || !panelVisible ||
          _focusedIndex!=index || _inView(index)) return;
      _goTo(index);
    });
  }

  bool _goTo(int index) {
    if (_closing || !panelVisible || index<0 || index>=widget.rooms.length) return false;
    final controller=_scroll;
    if (controller==null || !controller.hasClients || _extent<=0) return false;
    final position=controller.position;
    if (!position.hasContentDimensions || position.viewportDimension<=0) return false;
    final ticket=++_focusTicket;
    _movingTo=index;
    final top=index*_extent;
    final bottom=top+_extent;
    final start=_extent>=position.viewportDimension || top<position.pixels?top:bottom>position.pixels+position.viewportDimension?
        bottom-position.viewportDimension:position.pixels;
    final offset=start.clamp(0.0,position.maxScrollExtent).toDouble();
    if ((offset-position.pixels).abs()>.5) controller.jumpTo(offset);
    // Jump before focusing. A lazily built episode can be outside the
    // mounted viewport, especially on a short screen with large fonts.
    void reveal() {
      if (!mounted || ticket!=_focusTicket) return;
      if (_closing || !panelVisible) {
        _movingTo=null;
        return;
      }
      final node=_row(index);
      if (node.context?.mounted!=true || !node.canRequestFocus) {
        _movingTo=null;
        return;
      }
      // requestFocus is applied in a microtask. Until then a second remote
      // step must use the requested row, and OK must not activate the old one.
      node.requestFocus();
      scheduleMicrotask(() {
        if (mounted && ticket==_focusTicket) _movingTo=null;
      });
    }
    if (_row(index).context!=null && offset==position.pixels) {
      reveal();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_)=>reveal());
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    return true;
  }

  @override
  bool focusPanel()=>_goTo(math.max(0,current));

  bool _step(int delta) {
    final index=_focusedIndex;
    if (index==null) {
      if (delta<0) return false;
      return _automatic.hasFocus?_goTo(0):focusPanel();
    }
    if (index==0 && delta==-1 && _automatic.canRequestFocus) {
      _focusTicket++;
      _movingTo=null;
      _automatic.requestFocus();
      return true;
    }
    return _goTo((index+delta).clamp(0,widget.rooms.length-1).toInt());
  }

  void _select(Room? item) {
    if (_closing || !panelVisible || item!=null && _movingTo!=null) return;
    cancelPendingFocus();
    final inline=widget.inlineSelection;
    if (inline!=null) {
      inline(item);
      return;
    }
    _closing=true;
    Navigator.of(context).pop<Room>(item);
  }

  KeyEventResult _onKey(FocusNode _,KeyEvent e) {
    if (e.synthesized || e is KeyUpEvent || _closing) return KeyEventResult.ignored;
    final key=e.logicalKey;
    if (_TvConfirmRelease.keys.contains(key)) {
      final index=_focusedIndex;
      if (_movingTo!=null || index!=null && !_inView(index)) {
        if (e is KeyDownEvent) {
          _TvConfirmRelease.capture(e.physicalKey);
          if (_movingTo==null && index!=null) _goTo(index);
        }
        return KeyEventResult.handled;
      }
    }
    final delta=key==LogicalKeyboardKey.arrowDown?1:key==LogicalKeyboardKey.arrowUp?-1:
        key==LogicalKeyboardKey.pageDown?5:key==LogicalKeyboardKey.pageUp?-5:
        _focusedIndex!=null && key==LogicalKeyboardKey.arrowRight?5:
        !inlinePanel && _focusedIndex!=null && key==LogicalKeyboardKey.arrowLeft?-5:0;
    if (delta==0 || _focusedIndex==null && !_automatic.hasFocus) return KeyEventResult.ignored;
    return _step(delta)?KeyEventResult.handled:KeyEventResult.ignored;
  }

  @override
  Future<bool> panelPress(String action) async {
    if (!panelVisible || _closing) return false;
    if (action=='back') {
      if (inlinePanel) return false;
      _select(null);
      return true;
    }
    final index=_focusedIndex;
    if (index!=null) {
      switch (action) {
        case 'up':return _step(-1);
        case 'down':return _step(1);
        case 'left':return _step(-5);
        case 'right':return _step(5);
        case 'ok':
          if (_movingTo!=null) return false;
          if (!_inView(index)) return _goTo(index);
          _select(widget.rooms[index]);
          return true;
      }
    }
    if (action=='down' && _automatic.hasFocus) return _goTo(0);
    return super.panelPress(action);
  }

  @override
  void dispose() {
    _focusTicket++;
    _automatic.dispose();
    for (final n in _rows.values) {n.dispose();}
    _scroll?.dispose();
    super.dispose();
  }

  Widget _episode(BuildContext context,int index,double scale) {
    final item=widget.rooms[index];
    final active=index==current;
    final saved=active?null:_savedAt(item);
    final subtitle=[
      if (active) ClientWords.of(context,'正在播放'),
      if (saved!=null) ClientWords.of(context,'上次看到 {time}',
          args:{'time':_duration(Duration(milliseconds:saved))}),
      if (item.group.isNotEmpty) item.group,
    ].join(' · ');
    final colors=Theme.of(context).colorScheme;
    final tint=active?colors.onSecondaryContainer:colors.onSurface;
    return Semantics(selected:active,child:Material(
      color:active?colors.secondaryContainer:Colors.transparent,
      clipBehavior:Clip.antiAlias,borderRadius:BorderRadius.circular(13),
      child:InkWell(
        focusNode:_row(index),
        autofocus:!inlinePanel && (active || current<0 && index==0),
        onTap:()=>_select(item),
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:12),
          child:Row(children:[
            SizedBox(width:38*scale,child:Align(alignment:Alignment.centerLeft,
              child:FittedBox(fit:BoxFit.scaleDown,child:Text((index+1).toString().padLeft(2,'0'),
                style:TextStyle(fontSize:14,color:tint,fontWeight:FontWeight.w600))))),
            Expanded(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,
              children:[
                Text(item.title,maxLines:2,overflow:TextOverflow.ellipsis,
                  style:TextStyle(fontSize:15,height:1.28,fontWeight:active?FontWeight.w600:FontWeight.w500,color:tint)),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height:4),
                  Text(subtitle,maxLines:1,overflow:TextOverflow.ellipsis,
                    style:TextStyle(fontSize:12,height:1.3,color:active?tint:colors.onSurfaceVariant)),
                ],
              ])),
            const SizedBox(width:8),
            Icon(active?Icons.equalizer_rounded:AstraIcons.play,size:21,color:active?colors.primary:tint),
          ])),
      )));
  }

  @override
  Widget build(BuildContext context) {
    final creator=widget.creator;
    final count=widget.rooms.length;
    final scaler=MediaQuery.textScalerOf(context);
    final scale=scaler.scale(15)/15;
    // Two title lines and one progress line can scale at different rates.
    final extent=math.max(70.0,scaler.scale(15)*2.56+scaler.scale(12)*1.3+24);
    final first=math.max(0,current-1);
    return Focus(canRequestFocus:false,skipTraversal:true,onKeyEvent:_onKey,child:SafeArea(child:Padding(padding:const EdgeInsets.fromLTRB(14,0,14,8),
      child:Column(children:[
        Row(children:[
          Expanded(child:Text(current<0?ClientWords.of(context,'分集')+' · '+count.toString():
              ClientWords.of(context,'选集 · 第 {i} 集，共 {n} 集',
                args:{'i':(current+1).toString(),'n':count.toString()}),maxLines:1,overflow:TextOverflow.ellipsis,
            style:Theme.of(context).textTheme.titleMedium)),
          IconButton(tooltip:ClientWords.of(context,inlinePanel?'全屏':'关闭'),onPressed:()=>_select(null),
            icon:Icon(inlinePanel?AstraIcons.full:Icons.close)),
        ]),
        SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          FilterChip(focusNode:_automatic,selected:autoplay,label:const AstraText('连续播放下一集'),
            onSelected:(v){
              try {
                widget.store.setPreference(widget.video?'video.autoNext':'replayAutoNext',v);
                setState(()=>autoplay=v);
              } catch (_) {
                notice(context,ClientWords.of(context,'保存连播设置失败'));
              }
            }),
          if (creator!=null) ...[
            const SizedBox(width:10),
            ActionChip(label:const AstraText('主播回放'),avatar:const Icon(AstraIcons.recent,size:18),
              onPressed:()=>_select(creator)),
          ],
        ])),
        const SizedBox(height:6),
        Expanded(child:LayoutBuilder(builder:(context,box){
          _layoutChanged(extent,box.maxHeight);
          // Start at the current episode on short landscape screens. Preserve
          // natural numbering and keep earlier items reachable above it.
          final initial=box.maxHeight<extent*2?math.max(0,current):first;
          final controller=_scroll??=ScrollController(
            initialScrollOffset:math.min(initial*extent,math.max(0.0,count*extent-box.maxHeight)),
            keepScrollOffset:false);
          return ListView.builder(
            controller:controller,primary:false,padding:EdgeInsets.zero,
            itemExtent:extent,itemCount:count,
            itemBuilder:(ctx,index)=>_episode(ctx,index,scale),
          );
        })),
      ]))));
  }
}
