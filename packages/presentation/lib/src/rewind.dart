part of '../astra_presentation.dart';

Future<void> _rewindLimit(BuildContext context,Services s) async {
  const amounts=[256,512,1024,2048,4096,8192];
  final current=preferenceRules['livePlayRewindMiB']!.normalize(s.library.preference('livePlayRewindMiB'));
  final value=await _systemChoice(context,s.televisionLayout,ClientWords.of(context,'单场磁盘缓存预算'),
    [for(final n in amounts) n<1024?'$n MiB':'${n~/1024} GiB'],
    selected:amounts.indexOf(current as int));
  if (value!=null && context.mounted) s.library.setPreference('livePlayRewindMiB',amounts[value]);
}

Future<void> _rewindSheet(BuildContext context,WatchSession session,Services s,RewindComments comments) async {
  final active=session.liveBuffer;
  if (active==null) return;
  if (s.televisionLayout) {
    await showDialog<void>(context:context,builder:(_)=>Dialog(backgroundColor:_tvPanel,
        child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:560),
          child:_LiveSeek(session,active,comments,tv:s))));
    return;
  }
  await showModalBottomSheet<void>(context:context,useSafeArea:true,isScrollControlled:true,
    builder:(_)=>_LiveSeek(session,active,comments));
}

class _LiveSeek extends StatefulWidget {
  const _LiveSeek(this.session,this.source,this.comments,{super.key,this.tv,this.onDetails,this.onHold});
  final VoidCallback? onDetails;
  final void Function(Object,bool)? onHold;
  final RewindComments comments;
  final Services? tv;
  final WatchSession session;
  final LiveBuffer source;
  @override
  State<_LiveSeek> createState()=>_LiveSeekState();
}

class _LiveSeekState extends State<_LiveSeek> {
  Timer? pulse;
  LiveWindow? range;
  String? hint;
  double? drag;
  bool reading=false, seeking=false, loaded=false, editing=false;
  int revision=0,_sampleVersion=-1;
  bool _cancelled=false;
  late final int _origin=widget.comments.windowEpoch;
  bool get inline=>widget.onDetails!=null;
  bool get current=>valid && widget.session.canSeekBuffer &&
      _sampleVersion==widget.session.liveSeekVersion;
  bool get valid=>_origin==widget.comments.windowEpoch &&
      identical(widget.source,widget.session.liveBuffer) &&
      {Stage.playing,Stage.paused}.contains(widget.session.stage);

  @override
  void initState() {
    super.initState();
    pulse=Timer.periodic(const Duration(seconds:1),(_)=>_read());
    unawaited(_read());
  }
  @override
  void dispose() {
    pulse?.cancel();
    widget.onHold?.call(this,false);
    revision++;
    super.dispose();
  }

  Future<void> _read() async {
    if (!mounted) return;
    if (!valid) {
      pulse?.cancel();
      widget.onHold?.call(this,false);
      setState(() { range=null; drag=null; loaded=true; hint='线路已切换，请重新打开回退面板。'; });
      return;
    }
    if (!current && !seeking && (range!=null || drag!=null)) {
      widget.onHold?.call(this,false);
      setState(() { range=null;drag=null;_cancelled=true; });
    }
    if (!widget.session.canSeekBuffer) {
      if (!loaded) setState(()=>loaded=true);
      return;
    }
    if (reading || seeking || editing || drag!=null || widget.comments.moving ||
        loaded && ModalRoute.isCurrentOf(context)==false) return;
    reading=true;
    final version=widget.session.liveSeekVersion;
    final ticket=revision;
    LiveWindow? next;
    try { next=await widget.source.readWindow().timeout(const Duration(seconds:2)); }
    catch (_) { next=null; }
    reading=false;
    if (!mounted || !valid || editing || drag!=null || ticket!=revision) return;
    if (!widget.session.canSeekBuffer || version!=widget.session.liveSeekVersion) return;
    setState(() { _sampleVersion=version;loaded=true;range=next?.valid==true?next:null; });
  }

  Future<void> _seek(Duration lag,{LiveWindow? snapshot}) async {
    if (seeking || !mounted) return;
    if (!current || widget.comments.moving || ModalRoute.isCurrentOf(context)!=true) {
      setState(()=>drag=null);
      widget.onHold?.call(this,false);
      return;
    }
    revision++;
    setState(() { seeking=true; drag=null; hint=null; });
    widget.onHold?.call(this,true);
    var ok=false;
    final version=_sampleVersion;
    final wasPaused=widget.session.stage==Stage.paused;
    bool stillOwned()=>mounted && current && version==_sampleVersion &&
        ModalRoute.isCurrentOf(context)==true;
    try {
      ok=await widget.comments.move(widget.source,lag,snapshot:snapshot??range,canCommit:stillOwned);
      if (!stillOwned()) return;
      if (ok && wasPaused && lag==Duration.zero && widget.session.stage==Stage.paused) {
        await widget.session.toggle();
      }
      if (!mounted || !valid) return;
      if (ok && !inline && ModalRoute.isCurrentOf(context)==true) {
        Navigator.pop(context);
        return;
      }
    } catch (_) {
      ok=false;
    } finally {
      if (mounted) {
        widget.onHold?.call(this,false);
        final error=ok?null:'片段已过期，请重新选择。';
        setState(() { hint=error; seeking=false; });
        if (inline && error!=null && stillOwned()) {
          notice(context,_word(error));
        }
        if (inline || !ok) unawaited(_read());
      }
    }
  }

  String _time(Duration d) {
    String two(int n)=>n.toString().padLeft(2,'0');
    return (d.inHours==0?'':two(d.inHours)+':')+two(d.inMinutes%60)+':'+two(d.inSeconds%60);
  }

  Future<void> _atPosition(LiveWindow snapshot) async {
    if (editing || seeking || !current) return;
    final services=widget.tv!;
    editing=true;
    try {
      final seconds=await _tvNumberEntry(context,services,_word('从缓存起点定位'),
          initial:(snapshot.position-snapshot.first).inSeconds,min:0,max:snapshot.span.inSeconds,
          hint:_word('输入 0 至 {limit} 秒',{'limit':snapshot.span.inSeconds}));
      if (!mounted || seconds==null || !current || ModalRoute.isCurrentOf(context)!=true) return;
      final target=snapshot.first+Duration(seconds:seconds);
      final now=await widget.source.readWindow().timeout(const Duration(seconds:2));
      if (!mounted || !current || ModalRoute.isCurrentOf(context)!=true) return;
      if (now==null || !now.valid) {
        setState(()=>hint='片段已过期，请重新选择。');
        return;
      }
      final previousClock=snapshot.mediaTime, currentClock=now.mediaTime;
      // A relative offset from the previous manifest cannot be used as an
      // absolute frame after the timeline type changes during number entry.
      if ((previousClock==null)!=(currentClock==null)) {
        setState(()=>hint='片段已过期，请重新选择。');
        return;
      }
      final adjusted=previousClock==null || currentClock==null ? target :
          now.position+(previousClock-currentClock)+(target-snapshot.position);
      if (adjusted<now.first || adjusted>now.edge) {
        setState(()=>hint='片段已过期，请重新选择。');
        return;
      }
      await _seek(now.edge-adjusted,snapshot:now);
    } on Exception {
      if (mounted) setState(()=>hint='暂时读不到缓存位置，请稍后再试。');
    } finally {
      editing=false;
      if (mounted && ModalRoute.isCurrentOf(context)==true) unawaited(_read());
    }
  }

  bool get _canRestart => current && loaded && !seeking && !editing &&
      widget.comments.delayed && (range==null || hint!=null);

  void _restartLive() {
    if (!_canRestart || ModalRoute.isCurrentOf(context)!=true) return;
    final session=widget.session;
    Navigator.pop(context);
    unawaited(session.retry());
  }


  String _word(String key,[Map<String,Object> values=const {}])=>
      ClientWords.of(context,key,args:values);
  String _delay(Duration d)=>_word('距直播 {time}',{'time':_time(d)});
  String _cached(LiveWindow value)=>_word('已缓存 {time}',{'time':_time(value.span)});
  String _step(int n)=>_word('退 {seconds} 秒',{'seconds':n});
  String get _waiting {
    if(!valid) return _word('线路已切换，请重新打开回退面板。');
    if(widget.session.rewindAwaitingResume) return _word('继续播放时将重新连接。');
    if(!widget.session.canSeekBuffer) return _word('已暂停');
    if(widget.session.directRewindFallback || widget.session.rewindUsage?.disabled==true) {
      return _word('仅使用播放器可回退的范围。');
    }
    return _word('等待可回退片段，部分线路不支持回退。');
  }

  String? _diskLabel(LiveWindow window) {
    final dvr=widget.session.rewindUsage;
    if(dvr?.disabled==true || widget.session.directRewindFallback) {
      return _word('仅使用播放器可回退的范围。');
    }
    final limit=dvr?.limit??window.limit;
    if(limit==null) return null;
    String size(int? bytes) {
      if(bytes==null) return '—';
      if(bytes>0 && bytes<1048576) return '<1 MiB';
      if(bytes>=1073741824 && bytes%1073741824==0) return (bytes~/1073741824).toString()+' GiB';
      return (bytes~/1048576).toString()+' MiB';
    }
    return [
      _word('本地缓存 {used} / {limit}',{'used':size(dvr?.bytes??window.bytes),'limit':size(limit)}),
      if(dvr?.limited==true) _word('已清理旧片段'),
      if(dvr==null) _word(window.capped?'已停止写盘':'预算可能短时超出'),
    ].join(' · ');
  }

  static const _about='换房、换线或重连后重新缓存。画面回放近期弹幕，列表和醒目留言保持实时。';

  Widget _ruler(LiveWindow window,{required bool inline}) {
    final span=window.span.inMilliseconds.toDouble();
    final behind=(drag??window.delay.inMilliseconds.toDouble()).clamp(0.0,span).toDouble();
    void change(double value) {
      if (!mounted || !valid || seeking || _cancelled) return;
      if (drag==null) {
        revision++;
        widget.onHold?.call(this,true);
      }
      setState(()=>drag=(span-value).clamp(0.0,span).toDouble());
    }
    final slider=Slider(
      key:ValueKey(inline?'live-rewind-slider':'live-rewind-sheet-slider'),
      autofocus:!inline && widget.session.stage==Stage.playing,
      padding:const EdgeInsets.symmetric(horizontal:10),
      max:span,value:span-behind,
      semanticFormatterCallback:(v)=>_delay(Duration(milliseconds:(span-v).round())),
      onChangeStart:seeking?null:(v) {
        _cancelled=false;
        change(v);
      },
      onChanged:seeking?null:change,
      onChangeEnd:seeking?null:(v) {
        if (_cancelled || !mounted || !valid) return;
        unawaited(_seek(Duration(milliseconds:(span-v).clamp(0.0,span).round()),snapshot:window));
      },
    );
    return Listener(
      onPointerDown:(_) {
        _cancelled=false;
        widget.onHold?.call(this,true);
      },
      onPointerUp:(_) {
        if (drag==null && !seeking) widget.onHold?.call(this,false);
      },
      onPointerCancel:(_) {
        _cancelled=true;
        if (!mounted || seeking) return;
        setState(()=>drag=null);
        widget.onHold?.call(this,false);
        unawaited(_read());
      },
      child:Semantics(label:_word('直播回退'),child:inline?SliderTheme(
        data:SliderTheme.of(context).copyWith(trackHeight:3,thumbColor:Colors.white,
          inactiveTrackColor:Colors.white38,activeTrackColor:const Color(0xffbad1ff),
          overlayColor:Colors.white24,overlayShape:const RoundSliderOverlayShape(overlayRadius:15),
          thumbShape:const RoundSliderThumbShape(enabledThumbRadius:6,elevation:0,pressedElevation:0)),
        child:slider):slider),
    );
  }

  Widget _inlineBar(LiveWindow? window) {
    if (window==null) return const SizedBox.shrink();
    final offset=drag==null?window.delay:Duration(milliseconds:drag!.round());
    final summary=[_cached(window),if (_diskLabel(window) case final storage?) storage].join('\n');
    final label=_word('返回直播');
    return SizedBox(height:44,child:DecoratedBox(
      decoration:const BoxDecoration(gradient:LinearGradient(
        begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Colors.transparent,Colors.black54])),
      child:LayoutBuilder(builder:(ctx,bounds) {
        final scaled=MediaQuery.textScalerOf(ctx).scale(12);
        final showLabel=bounds.maxWidth>=460 && scaled<=17;
        final narrow=bounds.maxWidth<290;
        final width=math.min(bounds.maxWidth*.28,offset.inHours>0?106.0:82.0);
        return Row(children:[
          if (!narrow) SizedBox(width:width,child:Tooltip(message:summary,child:TextButton(
            onPressed:seeking?null:widget.onDetails,
            style:TextButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:4),
                foregroundColor:Colors.white,disabledForegroundColor:Colors.white70),
            child:FittedBox(fit:BoxFit.scaleDown,child:Text('−'+_time(offset),
              semanticsLabel:_delay(offset),style:const TextStyle(fontSize:13,
                fontFeatures:[ui.FontFeature.tabularFigures()])))))),
          if (narrow) IconButton(tooltip:summary,onPressed:seeking?null:widget.onDetails,
              color:Colors.white,icon:const Icon(AstraIcons.rewind,size:20)),
          Expanded(child:_ruler(window,inline:true)),
          if (showLabel) ConstrainedBox(constraints:BoxConstraints(maxWidth:bounds.maxWidth*.28),
            child:TextButton.icon(
              onPressed:seeking?null:()=>_seek(Duration.zero),
              style:TextButton.styleFrom(foregroundColor:Colors.white,
                  padding:const EdgeInsets.symmetric(horizontal:6)),
              icon:const Icon(AstraIcons.liveEdge,size:18),
              label:Text(label,maxLines:1,overflow:TextOverflow.ellipsis)))
          else IconButton(tooltip:label,color:Colors.white,
            onPressed:seeking?null:()=>_seek(Duration.zero),
            icon:const Icon(AstraIcons.liveEdge,size:21)),
        ]);
      })));
  }

  Widget _tvPanelBody(LiveWindow? window) {
    final ready=window!=null && current && !widget.comments.moving && !seeking && !editing;
    final canStep=window!=null && window.position-window.first>=const Duration(seconds:10);
    return SingleChildScrollView(padding:const EdgeInsets.all(20),child:Column(
      mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(window==null?_word('直播回退'):_word('直播回退')+' · '+_cached(window),
            style:const TextStyle(color:_tvInk,fontSize:22,fontWeight:FontWeight.bold)),
        if (!loaded || seeking) const LinearProgressIndicator(),
        Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text(
          hint!=null?_word(hint!):window==null?_waiting:_delay(window.delay),
          style:const TextStyle(color:_tvSoft))),
        if (window!=null)...[
          for (final seconds in const [10,30,60])
            _TvRow(_step(seconds),
              ()=>_seek(window.delay+Duration(seconds:seconds)),
              autofocus:seconds==10 && canStep,firstInPane:seconds==10,
              enabled:ready && window.delay+Duration(seconds:seconds)<=window.span),
          _TvRow('缓存起点',()=>_seek(window.span),translate:true,enabled:ready,autofocus:!canStep),
          _TvRow('自定义位置',()=>_atPosition(window),enabled:ready,translate:true),
          _TvRow('返回直播',()=>_seek(Duration.zero),translate:true,enabled:ready,icon:AstraIcons.liveEdge),
          if (_diskLabel(window) case final value?) Text(value,style:const TextStyle(color:_tvSoft)),
          const AstraText(_about,style:TextStyle(color:_tvSoft)),
        ],
        if (_canRestart)
          _TvRow('重新连接直播并清空缓存',_restartLive,translate:true,icon:AstraIcons.refresh),
        _TvRow('关闭',()=>Navigator.pop(context),translate:true,autofocus:window==null,firstInPane:window==null),
      ]));
  }

  @override
  Widget build(BuildContext context) {
    final window=current?range:null;
    if (inline) return _inlineBar(window);
    if (widget.tv!=null) return _tvPanelBody(window);
    final media=MediaQuery.sizeOf(context);
    return SafeArea(child:ConstrainedBox(constraints:BoxConstraints(maxHeight:media.height*.84),
      child:ListView(shrinkWrap:true,padding:const EdgeInsets.fromLTRB(20,10,20,20),children:[
        Row(children:[
          Expanded(child:AstraText('直播回退',style:Theme.of(context).textTheme.titleLarge)),
          IconButton(onPressed:()=>Navigator.pop(context),tooltip:_word('关闭'),icon:const Icon(Icons.close)),
        ]),
        if (hint!=null) Text(_word(hint!),style:TextStyle(color:Theme.of(context).colorScheme.error)),
        if (!loaded) const LinearProgressIndicator()
        else if (window==null && hint==null)
          Padding(padding:const EdgeInsets.symmetric(vertical:14),
            child:Text(_waiting))
        else if(window!=null) ...[
          Wrap(spacing:14,runSpacing:4,alignment:WrapAlignment.spaceBetween,children:[
            Text(_cached(window),style:Theme.of(context).textTheme.bodyMedium),
            Text(_delay(drag==null?window.delay:Duration(milliseconds:drag!.round())),
                style:Theme.of(context).textTheme.titleSmall),
          ]),
          _ruler(window,inline:false),
          Wrap(spacing:8,runSpacing:8,children:[
            for(final seconds in [10,30,60])
              OutlinedButton(
                onPressed:seeking || window.delay+Duration(seconds:seconds)>window.span ? null :
                    ()=>_seek(window.delay+Duration(seconds:seconds)),
                child:Text(_step(seconds))),
            FilledButton(onPressed:seeking?null:()=>_seek(Duration.zero),child:const AstraText('返回直播')),
          ]),
          const SizedBox(height:12),
          if (_diskLabel(window) case final value?) ...[
            Text(value,style:Theme.of(context).textTheme.bodySmall),
            const SizedBox(height:6),
          ],
          AstraText(_about,style:Theme.of(context).textTheme.bodySmall),
        ],
        if (_canRestart) OutlinedButton(
          onPressed:_restartLive,child:const AstraText('重新连接直播并清空缓存')),
      ])));
  }
}
