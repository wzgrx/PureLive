part of '../astra_presentation.dart';

// Use the same local identity as ReplayProgress, including the actual format.
// A remux can have its own seek position and must not inherit the original's.
String? _recordingMark(BuildContext context,Library store,CapturedFile file) {
  try {
    final ms=ReplayParts.milliseconds(store.preference(CapturedFile.positionKey(file.id)));
    if (ms==null || !ReplayProgress.canResumeRecording(ms)) return null;
    return ClientWords.of(context,'上次看到 {time}',args:{'time':_duration(Duration(milliseconds:ms))});
  } catch (_) { return null; }
}

bool _sameRecording(CapturedFile a,CapturedFile b)=>a.id==b.id && a.roomKey==b.roomKey &&
    a.created==b.created && a.modified==b.modified && a.size==b.size && a.importIdentity==b.importIdentity &&
    a.incomplete==b.incomplete && a.recovered==b.recovered && a.recoveryBytes==b.recoveryBytes &&
    a.probeAudio==b.probeAudio && a.importOrder==b.importOrder;

typedef _ClipOrder=({String id,List<CapturedFile> files,List<CapturedFile> items,int index});
final _clipOrders=Expando<_ClipOrder>('recording order');

extension _LocalRecordNavigation on _Playing {
  String? get _clipId=>room.id.source=='direct' && room.link?.scheme=='file' &&
      room.id.value.startsWith('clip-')?room.id.value.substring(5):null;

  _ClipOrder _orderForClip(String id) {
    final jobs=widget.s.recorder;
    final cached=_clipOrders[this];
    if (cached!=null && cached.id==id && identical(cached.files,jobs.files)) return cached;
    final items=jobs.related(id);
    final order=(id:id,files:jobs.files,items:items,index:items.indexWhere((file)=>file.id==id));
    _clipOrders[this]=order;
    return order;
  }

  ({int current,int total})? get _clipPosition {
    final id=_clipId;
    if (id==null) return null;
    final order=_orderForClip(id);
    return order.index<0?null:(current:order.index+1,total:order.items.length);
  }

  Future<void> _recordNavigation([int step=0])=>_navigateRecording(step);

  // A system shortcut is valid only for its published source and neighbour.
  // Never allow a rescan to turn a skip into an unrelated file selection.
  Future<void> _navigateRecording(int step,{_ClipOrder? published}) async {
    final id=_clipId;
    final system=published!=null;
    bool allowed()=>mounted && !leaving && !locked && !floating && !_inApp &&
        !dragging && !_needsSilence && !_systemCommandBlocked &&
        (_front || system && _outside && _keepAudio) && ModalRoute.of(context)?.isCurrent==true;
    if (id==null || _choosing || !allowed()) return;
    final revision=++_episodeIntent;
    final generation=remoteGeneration;
    final player=session.active;
    final snapshot=published??_orderForClip(id);
    if (snapshot.id!=id || system && (step.abs()!=1 || snapshot.index<0)) return;
    final wanted=snapshot.index+step;
    final expected=step!=0 && snapshot.index>=0 && wanted>=0 && wanted<snapshot.items.length
        ?snapshot.items[wanted]:null;
    if (system && expected==null) return;
    void report(String message) {
      if (mounted && _front) notice(context,ClientWords.of(context,message));
    }
    _choosing=true;
    _hide?.cancel();
    final jobs=widget.s.recorder;
    final before=room;
    final folder=jobs.storage?.folderPath;
    final prior=jobs.files.where((file)=>file.id==id).firstOrNull;
    Room? opened;
    bool current()=>allowed() && _episodeIntent==revision && remoteGeneration==generation &&
        identical(session.active,player) && room.id==before.id && room.link==before.link && _clipId==id;
    try {
      final read=await jobs.refreshFiles();
      if (!current()) return;
      if (!read) {report('录制文件列表读取失败，请重试');return;}
      final order=_orderForClip(id);
      final list=order.items,index=order.index;
      if (index<0) { report('录制文件已变化，请刷新后再试'); return; }
      if (jobs.storage?.folderPath!=folder || prior!=null && !_sameRecording(prior,list[index]) ||
          snapshot.index>=0 && !_sameRecording(snapshot.items[snapshot.index],list[index]) ||
          jobs.archive.open(list[index]).link!=room.link) {
        report('录制文件已变化，请刷新后再试');
        return;
      }
      _updateView((){});
      final CapturedFile? next;
      if(step!=0) {
        final position=index+step;
        if(position<0 || position>=list.length) {
          report(step<0?'已是第一段录制':'已是最后一段录制');
          return;
        }
        next=list[position];
        if (expected!=null && !_sameRecording(next,expected)) {
          report('录制文件已变化，请刷新后再试');
          return;
        }
      } else {
        next=await _roomSheet<CapturedFile>(context,
            _ClipPicker(list,index,widget.s.televisionLayout,widget.s.library),width:476,
            videoEnd:_videoBottom(),label:'关闭录制列表');
      }
      if(!current() || next==null || next.id==id) return;
      if (step==0) {
        final valid=await jobs.refreshFiles();
        if (!current()) return;
        if (!valid) { report('录制文件列表读取失败，请重试');return; }
        // The picker can outlive a rescan or folder switch. A still-valid
        // neighbour alone does not establish which room is currently open.
        final source=jobs.files.where((file)=>_sameRecording(file,list[index])).firstOrNull;
        if (source==null || jobs.storage?.folderPath!=folder ||
            jobs.archive.open(source).link!=before.link) {
          report('录制文件已变化，请刷新后再试');
          return;
        }
      }
      final chosen=next;
      final latest=jobs.files.where((file)=>_sameRecording(file,chosen)).firstOrNull;
      if (latest==null || jobs.storage?.folderPath!=folder || jobs.changingTake(latest.id)) {
        report('录制文件已变化，请刷新后再试');
        return;
      }
      final target=jobs.archive.open(latest);
      opened=target;
      await jobs.hold(latest,()=>switchTo(target,keepPaused:session.stage==Stage.paused));
    } on Failure catch(error) {
      if (current()) report(error.description);
    } catch (_) {
      if (current()) report('录制文件暂不可用，请检查保存目录');
    } finally {
      _choosing=false;
      if (mounted && !leaving && _mobileHost && _clipId!=null) _publishPlayback();
      if (!system && _front && (current() || mounted && !leaving && !locked && !floating && opened!=null &&
          room.id==opened.id && room.link==opened.link && ModalRoute.isCurrentOf(context)==true)) {
        _cinemaFocus.requestFocus();
        _reveal();
      }
    }
  }
}

class _ClipPicker extends StatefulWidget {
  const _ClipPicker(this.files,this.index,this.tv,this.store);
  final Library store;
  final List<CapturedFile> files;
  final int index;
  final bool tv;
  @override State<_ClipPicker> createState()=>_ClipPickerState();
}

class _ClipPickerState extends State<_ClipPicker> {
  late final ScrollController scroll;
  late double extent;
  bool initial=true;
  final _nodes=<int,FocusNode>{};
  int? _moving;
  int _ticket=0;

  FocusNode _node(int i)=>_nodes.putIfAbsent(i,()=>FocusNode(debugLabel:'Recording $i'));
  int? get _focused=>_moving??_nodes.entries.where((e)=>e.value.hasFocus).firstOrNull?.key;

  void _move(int i) {
    if (i<0 || i>=widget.files.length || !scroll.hasClients) return;
    final position=scroll.position;
    if (!position.hasContentDimensions) return;
    final ticket=++_ticket;
    _moving=i;
    final offset=(i*extent-(position.viewportDimension-extent)/2)
        .clamp(0.0,position.maxScrollExtent).toDouble();
    scroll.jumpTo(offset);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ticket!=_ticket) return;
      _moving=null;
      final node=_node(i);
      if (ModalRoute.isCurrentOf(context)==true && node.context!=null && node.canRequestFocus) {
        node.requestFocus();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  KeyEventResult _key(FocusNode _,KeyEvent event) {
    if (event.synthesized || event is KeyUpEvent) return KeyEventResult.ignored;
    final index=_focused;
    if (index==null || !scroll.hasClients) return KeyEventResult.ignored;
    final step=math.max(1,(scroll.position.viewportDimension/extent).floor());
    final key=event.logicalKey;
    final to=switch (key) {
      LogicalKeyboardKey.arrowDown=>index+1,LogicalKeyboardKey.arrowUp=>index-1,
      LogicalKeyboardKey.pageDown=>index+step,LogicalKeyboardKey.pageUp=>index-step,
      LogicalKeyboardKey.home=>0,LogicalKeyboardKey.end=>widget.files.length-1,
      _=>null,
    };
    if (to==null || index==0 && key==LogicalKeyboardKey.arrowUp) return KeyEventResult.ignored;
    _move(to.clamp(0,widget.files.length-1).toInt());
    return KeyEventResult.handled;
  }
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scaler=MediaQuery.textScalerOf(context);
    extent=widget.tv?48.0+_tvMenuUnit(context)*5.6:52.0+scaler.scale(64);
    if(initial) {
      scroll=ScrollController(initialScrollOffset:extent*widget.index,keepScrollOffset:false);
      initial=false;
    } else {
      final index=_focused;
      if (index!=null) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _move(index); });
    }
  }
  @override void dispose() {
    _ticket++;
    for (final node in _nodes.values) { node.dispose(); }
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tv=widget.tv;
    final colors=Theme.of(context).colorScheme;
    final ink=tv?_tvInk:colors.onSurface;
    return ColoredBox(color:tv?_tvPanel:colors.surface,child:Column(children:[
      Padding(padding:const EdgeInsets.only(left:16,right:6),child:Row(children:[
        Expanded(child:Text(ClientWords.of(context,'第 {current} / {total} 段',
            args:{'current':widget.index+1,'total':widget.files.length})+' · '+ClientWords.of(context,'同一直播间的录制'),
            style:TextStyle(color:ink,fontSize:18,fontWeight:FontWeight.bold),
            maxLines:1,overflow:TextOverflow.ellipsis)),
        IconButton(tooltip:'关闭',onPressed:()=>Navigator.pop(context),icon:Icon(Icons.close,color:ink)),
      ])),
      Expanded(child:Focus(canRequestFocus:false,skipTraversal:true,onKeyEvent:_key,
        child:ListView.builder(key:const ValueKey('recording-files'),controller:scroll,itemExtent:extent,
          itemCount:widget.files.length,itemBuilder:(ctx,i) {
        final item=widget.files[i];
        final active=widget.index==i;
        final date=item.created.toLocal().toString().split('.').first;
        final title=item.importedName.isEmpty?date:item.importedName;
        final info=[if (item.importedName.isNotEmpty) date,
          item.id.split('.')[1].toUpperCase(),_bytes(item.size),
          if(item.incomplete) ClientWords.of(ctx,'中断原片'),?_recordingMark(ctx,widget.store,item),
        ].join(' · ');
        void choose() {
          if (_moving==null && ModalRoute.isCurrentOf(ctx)==true) Navigator.pop(ctx,item);
        }
        final key=ValueKey('recording-file-'+item.id);
        if(tv) return _TvRow(title,choose,key:key,focus:_node(i),autofocus:active,selected:active,value:info,
            icon:active?Icons.equalizer:Icons.movie_outlined);
        return Center(child:ListTile(key:key,focusNode:_node(i),selected:active,autofocus:active,onTap:choose,
            selectedTileColor:colors.secondaryContainer,
            leading:Icon(active?Icons.equalizer:Icons.movie_outlined),
            title:Text(title,maxLines:1,overflow:TextOverflow.ellipsis),
            subtitle:Text(info,maxLines:2,overflow:TextOverflow.ellipsis)));
      }))),
    ]));
  }
}
