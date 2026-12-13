part of '../astra_presentation.dart';

class _TimelineControls extends StatefulWidget {
  const _TimelineControls({
    super.key,
    required this.decoder,
    required this.id,
    required this.library,
    required this.paused,
    required this.full,
    required this.showPickers,
    required this.splitPickers,
    required this.onDrag,
    required this.returnToPicture,
    required this.resumed,
    this.episodes,this.adjacent,
    this.frames,
    required this.onAction,
  });
  final Timeline decoder;
  final VoidCallback? episodes;
  final ValueChanged<int>? adjacent;
  String get speedKey=>adjacent==null?'replayRate':'recordingRate';
  final Future<FrameIndex?> Function()? frames;
  final VoidCallback returnToPicture,resumed;
  final RoomId id;
  final Library library;
  final bool paused, full,showPickers,splitPickers;
  final ValueChanged<bool> onDrag;
  final ValueChanged<RoomAction> onAction;
  @override
  State<_TimelineControls> createState() => _TimelineControlsState();
}

class _TimelineControlsState extends State<_TimelineControls> {
  Timer? timer;
  final _primary = FocusNode(debugLabel:'Replay actions');
  final _parts = FocusNode(debugLabel:'Choose episode');
  FrameIndex? _frames;
  bool _fetching = false;
  int? _hover;
  bool _ended = false;
  int _media=0, _rateRequest=0;
  DateTime? _nextPreview;
  void _retireRequests() {
    _media++;
    _rateRequest++;
    serial++;
    busy=false;
    writing=false;
    _fetching=false;
    _nextPreview=null;
    planned=_destination=null;
  }
  Future<void> _preview() async {
    final load = widget.frames, owner = widget.decoder;
    if (_fetching || _frames!=null || load==null || _nextPreview?.isAfter(DateTime.now())==true) return;
    final media=_media;
    _fetching = true;
    try {
      final frames = await load();
      if (mounted && media==_media && widget.decoder==owner && load==widget.frames) {
        setState(()=>_frames=frames);
      }
    } catch (_) {
      // A missing optional preview must never interfere with playback.
    } finally {
      if (mounted && media==_media) {
        _fetching=false;
        if (_frames==null) _nextPreview=DateTime.now().add(const Duration(seconds:15));
      }
    }
  }

  int? _destination;
  void focusActions() {
    if (widget.episodes != null && _parts.context != null) {
      _parts.requestFocus();
    } else {
      _primary.requestFocus();
    }
  }
  void completed() {
    _ended = true;
    _retireRequests();
    widget.library.setPreference(saved,0);
  }

  bool busy = false, restored = false, writing = false;
  int now = 0, duration = 0, written = 0, serial = 0;
  double? target;
  double speed = 1;
  int? planned;
  String get saved => 'resume.' + widget.id.key;
  double _storedSpeed() {
    final value=widget.library.preference(widget.speedKey);
    return value is num && value.isFinite?value.clamp(.25,4).toDouble():1.0;
  }
  @override
  void initState() {
    super.initState();
    speed=_storedSpeed();
    timer = Timer.periodic(const Duration(milliseconds: 480), (_) => read());
    read();
  }

  @override
  void didUpdateWidget(_TimelineControls old) {
    super.didUpdateWidget(old);
    if(old.speedKey!=widget.speedKey) speed=_storedSpeed();
    if (old.decoder != widget.decoder || old.id != widget.id) {
      if (duration > 0 && !_ended && restored) {
        old.library.setPreference('resume.' + old.id.key,duration-now < 8000 ? 0 : now);
      }
      _retireRequests();
      _ended = false;
      _frames = null;
      _fetching = false;
      _hover = null;
      _destination = null;
      restored = false;
      now = 0;
      duration = 0;
      target = null;
      written = 0;
      planned = null;
      read();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    _primary.dispose();
    _parts.dispose();
    _retireRequests();
    if (duration > 0) persist();
    super.dispose();
  }

  void persist() {
    if (_ended || !restored) return;
    widget.library.setPreference(saved, duration - now < 8000 ? 0 : now);
    written = now;
  }

  Future<void> read() async {
    if (!mounted || busy || writing || target != null || _ended) return;
    busy = true;
    final n = serial,media=_media;
    try {
      final position = await widget.decoder.readPosition();
      if (!mounted || serial != n || target != null || writing) return;
      final end = position.length.inMilliseconds;
      if (end <= 0) return;
      duration = end;
      now = position.position.inMilliseconds.clamp(0, end);
      if (!restored) {
        restored = true;
        if (speed != 1) {
          final ticket=_rateRequest;
          try {
            await widget.decoder.rate(speed);
          } catch (_) {
            // A rate unsupported by this output must not discard the saved position.
            if (mounted && media==_media && ticket==_rateRequest) speed=1;
          }
        }
        if (!mounted || serial != n) return;
        final prev = widget.library.preference(saved);
        if (prev is int && prev > 3500 && prev < duration - 8000) {
          await seek(prev);
          return;
        }
      }
      if ((written - now).abs() >= 10000) persist();
      setState(() {});
    } catch (_) {
      /* A replaced decoder may reply after disposal. */
    } finally {
      if (media==_media) busy=false;
    }
  }

  Future<void> seek(int ms) async {
    if (duration <= 0) return;
    planned = ms.clamp(0, duration);
    if (writing) return;
    writing = true;
    final n = ++serial;
    try {
      while (mounted && serial == n && planned != null) {
        final next = planned!;
        planned = null;
        _destination = next;
        await widget.decoder.seek(Duration(milliseconds: next));
        if (mounted && n == serial) {
          if (_ended && next < duration) { _ended = false; widget.resumed(); }
          setState(() => now = next);
          _destination = null;
          persist();
        }
      }
    } catch (_) {
      if (mounted && n == serial) notice(context, '当前文件暂时无法定位');
    } finally {
      if (n==serial) {
        _destination=null;
        writing=false;
      }
    }
  }

  void jump(int seconds) => seek((planned ?? _destination ?? now) + seconds * 1000);
  void start() {
    if (duration <= 0) return;
    widget.onDrag(true);
    unawaited(_preview());
    setState(() { _hover = null; target = now.toDouble(); });
  }

  void slide(double delta) {
    if (target != null)
      setState(
        () => target = (target! + delta * 300).clamp(0.0, duration.toDouble()),
      );
  }

  void cancel() {
    widget.onDrag(false);
    setState(() => target = null);
  }

  void finish() {
    final value = target;
    cancel();
    if (value != null) seek(value.round());
  }

  Future<void> rates() async {
    final ticket=++_rateRequest;
    final owner=widget.decoder;
    widget.onDrag(true);
    var picked = speed;
    final result = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, draw) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .78,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              AstraText('播放速度', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final v in const <double>[
                    .25,
                    .5,
                    .75,
                    1,
                    1.25,
                    1.5,
                    1.75,
                    2,
                    2.5,
                    3,
                    3.5,
                    4,
                  ])
                    ChoiceChip(
                      showCheckmark: false,
                      selected: (picked - v).abs() < .001,
                      onSelected: (_) => draw(() => picked = v),
                      label: Text(v.toString() + '×'),
                    ),
                ],
              ),
              Slider(
                value: picked,
                min: .25,
                max: 4,
                divisions: 75,
                onChanged: (v) => draw(() => picked = (v * 20).round() / 20),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => draw(
                      () => picked =
                          ((picked * 20).round() - 1).clamp(5, 80) / 20,
                    ),
                    child: const Text('−0.05'),
                  ),
                  Text(picked.toStringAsFixed(2) + '×'),
                  TextButton(
                    onPressed: () => draw(
                      () => picked =
                          ((picked * 20).round() + 1).clamp(5, 80) / 20,
                    ),
                    child: const Text('+0.05'),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => draw(() => picked = 1),
                    child: const Text('恢复 1×'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, picked),
                    child: const AstraText('应用'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    widget.onDrag(false);
    if (result==null || ticket!=_rateRequest) return;
    try {
      await owner.rate(result);
    } catch (_) {
      if (mounted && ticket==_rateRequest) notice(context,'当前解码器不支持该倍速');
      return;
    }
    if (!mounted || ticket!=_rateRequest) return;
    setState(()=>speed=result);
    try {
      widget.library.setPreference(widget.speedKey,result);
    } catch (_) {
      notice(context,'倍速已生效，但未能保存');
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = target ?? now.toDouble();
    final time = _duration(Duration(milliseconds: progress.round()));
    final preview = target?.round() ?? _hover;
    return Material(
      color: Colors.transparent,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.black87],
          ),
        ),
        child: IconTheme(
          data: const IconThemeData(color: Colors.white),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (preview != null)
                Flexible(child:_SeekCard(_frames,preview)),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Text(
                      time,
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                    Expanded(
                      child: SizedBox(
                        height: 33,
                        child:LayoutBuilder(builder:(context,box) => MouseRegion(
                          onExit:(_) { if (mounted && _hover != null) setState(() => _hover = null); },
                          onHover:(event) {
                            if (target != null || duration <= 0 || box.maxWidth <= 0) return;
                            unawaited(_preview());
                            final fraction = ((event.localPosition.dx-12)/math.max(1,box.maxWidth-24)).clamp(0,1);
                            setState(() => _hover = (duration * fraction).round());
                          },
                          child:Slider(
                          value: progress.clamp(0.0, duration.toDouble()),
                          max: duration <= 0 ? 1 : duration.toDouble(),
                          onChangeStart: (_) => start(),
                          onChangeEnd: (_) => finish(),
                          onChanged: duration == 0
                              ? null
                              : (v) => setState(() => target = v),
                        ))),
                      ),
                    ),
                    Text(
                      _duration(Duration(milliseconds: duration)),
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Focus(
                canRequestFocus:false,
                onKeyEvent:(_,e) {
                  if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.arrowUp) {
                    widget.returnToPicture();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child:LayoutBuilder(builder:(context,box) {
                  final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0,2.0);
                  final replay = widget.id.source == 'replay';
                  final width = 2 * 48 + (widget.episodes != null ? 48 : 0) + 70 * scale;
                  final hd = replay && widget.showPickers;
                  final split = hd && widget.splitPickers && box.maxWidth>=width+96;
                  final adjacent=widget.adjacent!=null && box.maxWidth>=width+96;
                  final skip=box.maxWidth>=width+(adjacent?96:0)+(split?96:hd?48:0)+96;
                  return Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
                    if(adjacent) IconButton(tooltip:'上一段录制',
                      onPressed:()=>widget.adjacent!(-1),icon:const Icon(Icons.skip_previous)),
                    IconButton(focusNode:_primary,tooltip:widget.paused ? '播放' : '暂停',
                      onPressed:() => widget.onAction(RoomAction.playPause),
                      icon:Icon(widget.paused ? Icons.play_arrow : Icons.pause)),
                    if(adjacent) IconButton(tooltip:'下一段录制',
                      onPressed:()=>widget.adjacent!(1),icon:const Icon(Icons.skip_next)),
                    if (skip) ...[
                      IconButton(tooltip:'后退 10 秒',onPressed:() => jump(-10),icon:const Icon(Icons.replay_10)),
                      IconButton(tooltip:'快进 10 秒',onPressed:() => jump(10),icon:const Icon(Icons.forward_10)),
                    ],
                    if (widget.episodes != null)
                      IconButton(focusNode:_parts,tooltip:widget.adjacent==null?'选择分集':'选择录制文件',onPressed:widget.episodes,
                        icon:const Icon(Icons.playlist_play)),
                    Flexible(child:TextButton(onPressed:rates,child:FittedBox(fit:BoxFit.scaleDown,
                      child:Text(speed.toString() + '×',style:const TextStyle(color:Colors.white))))),
                    if (split) ...[
                      IconButton(tooltip:'画质',onPressed:() => widget.onAction(RoomAction.quality),
                        icon:const Icon(Icons.hd_outlined)),
                      IconButton(tooltip:'线路',onPressed:() => widget.onAction(RoomAction.lines),
                        icon:const Icon(Icons.route_outlined)),
                    ] else if (hd)
                      PopupMenuButton<RoomAction>(tooltip:'画质与线路',icon:const Icon(Icons.hd_outlined),
                        onSelected:widget.onAction,itemBuilder:(_)=>const [
                          PopupMenuItem(value:RoomAction.quality,child:AstraText('画质')),
                          PopupMenuItem(value:RoomAction.lines,child:AstraText('线路')),
                        ]),
                    IconButton(tooltip:'全屏',onPressed:() => widget.onAction(RoomAction.full),
                      icon:Icon(widget.full ? Icons.fullscreen_exit : Icons.fullscreen)),
                  ]);
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeekCard extends StatelessWidget {
  const _SeekCard(this.index,this.position);
  final FrameIndex? index;
  final int position;
  @override
  Widget build(BuildContext context) {
    final board = index;
    final frame = board?.find(position);
    final time = Text('定位至 ' + _duration(Duration(milliseconds:position)),
      maxLines:1,style:const TextStyle(fontSize:12,color:Colors.white,backgroundColor:Colors.black54));
    return LayoutBuilder(builder:(ctx,box) {
      if (board == null || frame == null || box.maxHeight < 55) return time;
      final height = math.min(92.0,box.maxHeight);
      final width = math.min(165.0,height * board.width / board.height);
      final x = board.columns == 1 ? 0.0 : 2*frame.column/(board.columns-1)-1;
      final y = board.rows == 1 ? 0.0 : 2*frame.row/(board.rows-1)-1;
      return ClipRRect(borderRadius:BorderRadius.circular(9),child:SizedBox(width:width,height:height,
        child:Stack(fit:StackFit.expand,children:[
          OverflowBox(alignment:Alignment(x,y),
            minWidth:width*board.columns,maxWidth:width*board.columns,
            minHeight:height*board.rows,maxHeight:height*board.rows,
            child:Image.network(frame.url.toString(),headers:board.headers,
              key:ValueKey(frame.url),fit:BoxFit.fill,cacheWidth:math.min(2048,board.width*board.columns),
              excludeFromSemantics:true,errorBuilder:(_,_,_) => const ColoredBox(color:Colors.black54))),
          Align(alignment:Alignment.bottomCenter,child:time),
        ])));
    });
  }
}
