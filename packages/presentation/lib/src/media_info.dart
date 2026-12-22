part of '../astra_presentation.dart';

/// Shared geometry for player tools. Keeping the child under one set of
/// constraints also preserves keyboard focus when a desktop window resizes.
Future<T?> _roomSheet<T>(BuildContext context,Widget child,{double? videoEnd,
    double width=420,String label='关闭面板'}) {
  final status=MediaQuery.paddingOf(context).top;
  return showGeneralDialog<T>(context:context,barrierDismissible:true,barrierLabel:label,
    barrierColor:Colors.black26,transitionDuration:const Duration(milliseconds:170),
    pageBuilder:(ctx,_,_)=>Padding(padding:MediaQuery.viewInsetsOf(ctx),
        child:SafeArea(child:LayoutBuilder(builder:(ctx,bounds) {
      final size=MediaQuery.sizeOf(ctx);
      final side=size.width>=720 || size.width>size.height;
      final panelWidth=math.min(width,math.min(bounds.maxWidth,math.max(250.0,bounds.maxWidth*.8)));
      final maxH=bounds.maxHeight;
      final top=videoEnd!=null ? videoEnd-status :
          bounds.maxWidth*9/16+56;
      final gap=top.clamp(0.0,math.max(0.0,maxH-280)).toDouble();
      return Align(alignment:side?Alignment.centerRight:Alignment.bottomCenter,child:SizedBox(
        width:side?panelWidth:bounds.maxWidth,height:side?maxH:maxH-gap,
        child:Material(clipBehavior:Clip.antiAlias,color:Theme.of(ctx).colorScheme.surface,
            borderRadius:side?BorderRadius.zero:const BorderRadius.vertical(top:Radius.circular(20)),
            child:child)));
    }))),
    transitionBuilder:(ctx,anim,_,panel) {
      final size=MediaQuery.sizeOf(ctx);
      final side=size.width>=720 || size.width>size.height;
      if(MediaQuery.disableAnimationsOf(ctx)) return panel;
      return SlideTransition(position:Tween<Offset>(begin:side?const Offset(1,0):const Offset(0,1),
          end:Offset.zero).animate(CurvedAnimation(parent:anim,curve:Curves.easeOutCubic)),child:panel);
    });
}

class _MediaInfo extends StatefulWidget {
  const _MediaInfo(this.session,{this.television=false});
  final bool television;
  final WatchSession session;
  @override
  State<_MediaInfo> createState()=>_MediaInfoState();
}

class _MediaInfoState extends State<_MediaInfo> with WidgetsBindingObserver {
  Timer? _timer;
  int _token=0;
  bool _active=false,_copied=false;
  VideoMetrics? _last;
  final _window=PlaybackWindowStats();
  bool _changing=false;
  String? _trialMessage;

  String _route(StreamInfo info,int index) {
    final line=info.lines[index];
    final codec=videoCodecs[normalizedCodec(line.codec)]??_label(line.codec);
    final label=_qualityText(context,QualityOrder.caption(info.lines,index));
    return [
      label,
      ClientWords.of(context,'线路')+' '+QualityOrder.lineNumber(info,index).toString(),
      if (codec!='—') codec,if (line.formatId!=null) line.formatId!.toUpperCase(),
    ].join(' · ');
  }

  Future<void> _tryLine(StreamInfo media,int index,bool restore,bool lighter) async {
    final session=widget.session;
    if (_changing || !_active || !foreground || !identical(media,session.info)) return;
    final prior=!restore && identical(_owner,session.active) && identical(_stream,media) &&
        _selection==session.selected && _last?.frames!=null?_window.recent:null;
    setState(() {
      _changing=true;
      _trialMessage=null;
      _copied=false;
      _last=null;
      _window.clear();
    });
    try {
      await session.previewLiveLine(media,index,preferLighter:lighter,restore:restore,baseline:prior);
      if (!mounted || !identical(session,widget.session) || !identical(media,session.info)) return;
      if (session.stage==Stage.playing && session.selected==index) {
        // Retire the outstanding read before it can replace the new owner.
        _owner=session.active;
        _selection=index;
        _stream=media;
        _trialMessage=restore?'已恢复原线路':null;
        _schedule();
      }
    } finally {
      if (mounted) setState(()=>_changing=false);
    }
  }

  List<Widget> _trialActions() {
    final session=widget.session;
    final media=session.info;
    if (media==null || media.room.id.source!='xiaohongshu') return const [];
    if (_changing) return const [LinearProgressIndicator()];
    final current=identical(_owner,session.active) && identical(_stream,media) &&
        _selection==session.selected && session.stage==Stage.playing;
    final slow=current && _window.sustainedSlow,drops=current && _window.sustainedDrops;
    final lighter=drops || slow;
    final next=session.trialOption(preferLighter:lighter);
    final origin=session.trialOrigin;
    final feedback=origin!=null?'正在试用，未更改偏好':_trialMessage;
    Widget action(String label,int index,bool restore) {
      void run()=>unawaited(_tryLine(media,index,restore,lighter));
      if (widget.television) return _TvRow(label,run,translate:true,value:_route(media,index),
          icon:restore?AstraIcons.refresh:AstraIcons.line);
      return ListTile(leading:Icon(restore?AstraIcons.refresh:AstraIcons.line),
          title:AstraText(label),subtitle:Text(_route(media,index)),onTap:run);
    }
    return [
      if (feedback case final message?)
        Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:6),
          child:Semantics(liveRegion:true,child:AstraText(message,
            style:widget.television?const TextStyle(color:_tvInk):null))),
      if (next!=null && lighter)
        Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:4),
          child:AstraText(drops?'连续丢帧':'播放进度持续偏慢',
            style:widget.television?const TextStyle(color:_tvInk):null)),
      if (next!=null) action('试用其他线路',next,false),
      if (origin!=null) action('恢复原线路',origin,true),
    ];
  }
  Object? _stream;
  int? _selection;
  Decoder? _owner;
  bool get foreground=>WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active=ModalRoute.isCurrentOf(context)==true;
    _schedule();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state)=>_schedule();
  @override
  void dispose() {
    _token++;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _schedule() {
    final ticket=++_token;
    _timer?.cancel();
    _window.clear();
    _last=null;
    if (_active && foreground) _timer=Timer(Duration.zero,()=>_read(ticket));
  }

  Future<void> _read(int ticket) async {
    final session=widget.session;
    final active=session.active,source=session.info;
    final selected=session.selected;
    VideoMetrics? data;
    if(active is MediaMetrics) {
      try { data=await active.metrics().timeout(const Duration(seconds:2)); } catch (_) {}
    }
    if (!mounted || _token!=ticket || !_active || !foreground) return;
    setState(() {
      final current=identical(active,session.active) && identical(source,session.info) &&
          selected==session.selected && identical(session,widget.session);
      final same=identical(active,_owner) && identical(source,_stream) && _selection==selected;
      if (!current || !same) {
        if (!_changing) _trialMessage=null;
        _copied=false;
      }
      _window.add(current && same && session.stage==Stage.playing
          ?PlaybackSample.between(_last,data):null);
      _stream=source;
      _selection=selected;
      _owner=active;
      _last=current?data:null;
    });
    _timer=Timer(const Duration(seconds:1),()=>_read(ticket));
  }

  // Only short codec/device labels, measurements and the hostname may be
  // copied. No arbitrary decoder text, file path or media URL goes here.
  String _label(String? value) {
    final v=value?.trim()??'';
    return v.isNotEmpty && v.length<=100 &&
        RegExp(r'^[\w .,·()+\-\u4e00-\u9fff]+$').hasMatch(v)?v:'—';
  }
  // Keep the backend name verbatim in the panel and copied report.
  // The requested fallback list, interop driver and active decoder are
  // independent mpv properties. None proves a zero-copy presentation.
  String _activeDecoder(String? raw) {
    final value=_label(raw);
    if (value=='no') return ClientWords.of(context,'软件解码');
    if (value.endsWith('-copy')) {
      return value+' · '+ClientWords.of(context,'硬解后复制到内存');
    }
    return value;
  }

  // Distribution versions can include an epoch or a tilde. Preserve
  // those characters only in the version fields, never arbitrary paths.
  String _versionLabel(String? raw) {
    final text=raw?.trim()??'';
    return RegExp(r'^[A-Za-z0-9][A-Za-z0-9 ._+():~-]{0,159}$').hasMatch(text)?text:'—';
  }

  String _unit(double? value,String unit) {
    if(value==null || !value.isFinite || value<0) return '—';
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'),'')+' '+unit;
  }

  Map<String,String> _snapshot() {
    final session=widget.session;
    final data=identical(_owner,session.active) && identical(_stream,session.info) &&
        _selection==session.selected?_last:null;
    final frame=data?.frames;
    final recent=frame==null?null:_window.recent;
    final origin=session.trialBaseline;
    final prior=frame!=null && origin?.speed==frame.speed?origin:null;
    String compare(double? before,double? current,String unit) {
      final now=_unit(current,unit);
      return prior==null || before==null?now:_unit(before,unit)+' → '+now;
    }
    final info=session.info;
    final i=session.selected;
    final line=info!=null && i>=0 && i<info.lines.length?info.lines[i]:null;
    final uri=line?.uri;
    final slot=line?.carousel;
    // The decoder sees a loopback endpoint for owned HLS. Report only
    // the verified CDN host, never the local entry or its item path.
    final host=uri?.scheme=='file'?ClientWords.of(context,'本机文件'):
        line?.lease is DedicatedInput && line?.routeId?.isNotEmpty==true?line!.routeId!:
        line?.lease!=null && uri?.host=='127.0.0.1'?ClientWords.of(context,'应用内播放'):
        uri?.host??'';
    final declared=<String>[
      if (line?.declaredSize case final size?) size.width.toString()+' × '+size.height.toString(),
      if (line?.declaredBitrate case final rate? when rate>0) _unit(rate/1000000,'Mbps'),
    ];
    final bytes=data?.bytesPerSecond;
    final audio=[
      if(_label(data?.audio)!='—') _label(data?.audio),
      if((data?.sampleRate??0)>0) _unit(data!.sampleRate!/1000,'kHz'),
      if((data?.channels??0)>0) data!.channels.toString()+' '+ClientWords.of(context,'声道')
    ];
    final counts=data?.dropCounts;
    final buffer=_unit(data?.buffered,'s');
    final dropped=data?.dropped?.toString()??'—';
    final decoded=data==null || data.decoded==null?'—':(data.estimated?'约 ':'')+data.decoded.toString();
    return {
      '内核':_label(data?.engine),
      if (_versionLabel(data?.mpvVersion)!='—') 'mpv':_versionLabel(data?.mpvVersion),
      if (_versionLabel(data?.ffmpegVersion)!='—') 'FFmpeg':_versionLabel(data?.ffmpegVersion),
      '视频输出':_label(data?.output),
      if (_label(data?.audioOutput)!='—') '音频输出':_label(data?.audioOutput),
      '请求解码':data?.requested=='no'?ClientWords.of(context,'软件解码'):_label(data?.requested),
      '实际硬解':_activeDecoder(data?.hardware),
      if (_label(data?.interop)!='—') '硬解互操作':_label(data?.interop),
      if (_label(data?.gpuContext)!='—') '图形上下文':_label(data?.gpuContext),
      if (line!=null && line.quality.isNotEmpty)
        ClientWords.of(context,'当前画质'):_label(_qualityText(context,QualityOrder.caption(info!.lines,i))),
      if (declared.isNotEmpty) ClientWords.of(context,'平台标称'):declared.join(' · '),
      if (line!=null && line.codec.isNotEmpty)
        '线路标注':_label(videoCodecs[normalizedCodec(line.codec)]??line.codec),
      if (line!=null && line.label.isNotEmpty) '线路类型':_label(_lineContainer(line)),
      if (line?.origin case final source?) ClientWords.of(context,'来源提示'):ClientWords.of(context,
          source==SourceEncoding.candidate?'Raw 候选 · 仅依据平台线路标记，未核实原始码率':source.label),
      if (slot!=null) '房间轮播':'第 '+slot.part.toString()+' 段 · 起始 '+_duration(slot.offset),
      '视频编码':_label(data?.codec),
      '解码器':_label(data?.decoder),
      '分辨率':data!=null && (data.width??0)>1 && (data.height??0)>1 ?
          data.width.toString()+' × '+data.height.toString():'—',
      ClientWords.of(context,'帧率'):(data?.rate??0)>0?_unit(data?.rate,'fps'):'—',
      if (frame!=null) ...{
        if (prior!=null) ClientWords.of(context,'原线路 → 试用线路'):
            _unit(prior.seconds,'s')+' → '+_unit(recent?.seconds,'s'),
        ClientWords.of(context,'解码输出帧率'):compare(prior?.fps,recent?.fps,'fps'),
        ClientWords.of(context,'区间丢帧'):recent==null?'—':recent.dropped.toString()+' / '+_unit(recent.seconds,'s'),
        ClientWords.of(context,'播放速度'):_unit(frame.speed,'×'),
        if (data?.mediaPositionMs!=null)
          ClientWords.of(context,'实测播放进度'):compare(prior?.progress,recent?.progress,'×'),
        ClientWords.of(context,'区间丢帧率'):compare(
            prior?.dropRatio==null?null:prior!.dropRatio!*100,
            recent?.dropRatio==null?null:recent!.dropRatio!*100,'%'),
      },
      '音频':audio.isEmpty?'—':audio.join(' · '),
      if (counts!=null)
        '丢帧':"输出 ${counts.output??'—'} · 解码 ${counts.decoder??'—'}"
      else
        '丢帧 / 已解码':dropped+' / '+decoded,
      '缓冲':data?.waitingForCache==true?(buffer=='—'?'等待缓冲':'等待缓冲 · '+buffer):buffer,
      '下载速率':bytes==null?'—':bytes>=1048576?_unit(bytes/1048576,'MiB/s'):_unit(bytes/1024,'KiB/s'),
      '线路':line==null?'—':ClientWords.of(context,'线路')+' '+QualityOrder.lineNumber(info!,i).toString(),
      '流主机':host.isEmpty?'—':host,
    };
  }

  Future<void> _copy() async {
    final text=_snapshot().entries.map((row)=>ClientWords.of(context,row.key)+'  '+row.value).join('\n');
    try {
      await Clipboard.setData(ClipboardData(text:text));
      if(mounted)setState(()=>_copied=true);
    } catch (_) {
      if (mounted) setState(()=>_copied=false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors=Theme.of(context).colorScheme;
    return LayoutBuilder(builder:(ctx,box) {
      final column=box.maxWidth<310 || MediaQuery.textScalerOf(ctx).scale(14)>21;
      Widget row(MapEntry<String,String> pair) {
        final key=AstraText(pair.key,style:TextStyle(color:colors.onSurfaceVariant));
        final value=Text(pair.value,style:TextStyle(color:colors.onSurface,fontWeight:FontWeight.w600));
        return MergeSemantics(child:Padding(padding:const EdgeInsets.symmetric(horizontal:18,vertical:12),
          child:column?Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            key,const SizedBox(height:4),value]):
            Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
              SizedBox(width:104,child:key),const SizedBox(width:8),Expanded(child:value)])));
      }
      final items=_snapshot().entries.toList();
      final trials=_trialActions();
      if (widget.television) {
        return _tvToolPanel(context,ClientWords.of(context,'播放信息'),[
          _TvRow('关闭',()=>Navigator.pop(context),autofocus:true,translate:true,
            icon:Icons.close,firstInPane:true),
          ...trials,
          for (final entry in items) _TvRow(ClientWords.of(context,entry.key),(){
            _systemChoice(context,true,ClientWords.of(context,entry.key),[ClientWords.of(context,'关闭')],
                info:entry.value);
          },key:ValueKey(entry.key),value:entry.value),
          _TvRow(_copied?'已复制':'复制播放信息',_copy,translate:true,icon:_copied?Icons.done:Icons.copy_outlined),
        ]);
      }
      final actions=Align(alignment:Alignment.centerRight,child:Padding(padding:const EdgeInsets.all(12),
          child:FilledButton.icon(onPressed:_copy,icon:Icon(_copied?Icons.done:Icons.copy_outlined,size:18),
              label:AstraText(_copied?'已复制':'复制播放信息'))));
      return Column(children:[
        Padding(padding:const EdgeInsets.only(left:18,right:6,top:6),child:Row(children:[
          Expanded(child:AstraText('播放信息',style:Theme.of(context).textTheme.titleLarge,maxLines:1,
            overflow:TextOverflow.ellipsis)),
          IconButton(autofocus:true,onPressed:()=>Navigator.pop(context),
              tooltip:ClientWords.of(context,'关闭播放信息'),icon:const Icon(Icons.close))])),
        Expanded(child:ListView.separated(
            itemCount:items.length+trials.length+(box.maxHeight<300?1:0),
            separatorBuilder:(_,_)=>Divider(height:1,color:colors.outlineVariant),
            itemBuilder:(_,i)=>i<trials.length?trials[i]:
                i-trials.length<items.length?row(items[i-trials.length]):actions)),
        if(box.maxHeight>=300) actions,
      ]);
    });
  }
}
