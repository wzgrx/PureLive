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
  const _MediaInfo(this.session);
  final WatchSession session;
  @override
  State<_MediaInfo> createState()=>_MediaInfoState();
}

class _MediaInfoState extends State<_MediaInfo> with WidgetsBindingObserver {
  Timer? _timer;
  int _token=0;
  bool _active=false,_copied=false;
  VideoMetrics? _last;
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
    if (_active && foreground) _timer=Timer(Duration.zero,()=>_read(ticket));
  }

  Future<void> _read(int ticket) async {
    final active=widget.session.active;
    VideoMetrics? data;
    if(active is MediaMetrics) {
      try { data=await active.metrics().timeout(const Duration(seconds:2)); } catch (_) {}
    }
    if (!mounted || _token!=ticket || !_active || !foreground) return;
    setState(() {
      _owner=widget.session.active;
      _last=identical(active,_owner)?data:null;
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
  String _unit(double? value,String unit) {
    if(value==null || !value.isFinite || value<0) return '—';
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'),'')+' '+unit;
  }

  Map<String,String> _snapshot() {
    final session=widget.session;
    final data=identical(_owner,session.active)?_last:null;
    final info=session.info;
    final i=session.selected;
    final line=info!=null && i>=0 && i<info.lines.length?info.lines[i]:null;
    final uri=line?.uri;
    final host=uri?.scheme=='file'?'本机文件':uri?.host ?? '';
    final route=info?.routes.keys.toList().indexOf(info.currentRoute)??-1;
    final bytes=data?.bytesPerSecond;
    final audio=[
      if(_label(data?.audio)!='—') _label(data?.audio),
      if((data?.sampleRate??0)>0) _unit(data!.sampleRate!/1000,'kHz'),
      if((data?.channels??0)>0) data!.channels.toString()+' 声道'
    ];
    final dropped=data?.dropped?.toString()??'—';
    final decoded=data==null || data.decoded==null?'—':(data.estimated?'约 ':'')+data.decoded.toString();
    return {
      '内核':_label(data?.engine),
      '视频输出':_label(data?.output),
      '请求解码':data?.requested=='no'?'软件解码':_label(data?.requested),
      '实际硬解':data?.hardware=='no'?'软件解码':_label(data?.hardware),
      '视频编码':_label(data?.codec),
      '解码器':_label(data?.decoder),
      '分辨率':data!=null && (data.width??0)>1 && (data.height??0)>1 ?
          data.width.toString()+' × '+data.height.toString():'—',
      '帧率':(data?.rate??0)>0?_unit(data?.rate,'fps'):'—',
      '音频':audio.isEmpty?'—':audio.join(' · '),
      '丢帧 / 已解码':dropped+' / '+decoded,
      '缓冲':_unit(data?.buffered,'秒'),
      '下载速率':bytes==null?'—':bytes>=1048576?_unit(bytes/1048576,'MiB/s'):_unit(bytes/1024,'KiB/s'),
      '线路':line==null?'—':'线路 '+(route>=0?route+1:i+1).toString(),
      '流主机':host.isEmpty?'—':host,
    };
  }

  Future<void> _copy() async {
    final text=_snapshot().entries.map((row)=>row.key+'  '+row.value).join('\n');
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
        final key=Text(pair.key,style:TextStyle(color:colors.onSurfaceVariant));
        final value=Text(pair.value,style:TextStyle(color:colors.onSurface,fontWeight:FontWeight.w600));
        return MergeSemantics(child:Padding(padding:const EdgeInsets.symmetric(horizontal:18,vertical:12),
          child:column?Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            key,const SizedBox(height:4),value]):
            Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
              SizedBox(width:104,child:key),const SizedBox(width:8),Expanded(child:value)])));
      }
      final items=_snapshot().entries.toList();
      final actions=Align(alignment:Alignment.centerRight,child:Padding(padding:const EdgeInsets.all(12),
          child:FilledButton.icon(onPressed:_copy,icon:Icon(_copied?Icons.done:Icons.copy_outlined,size:18),
              label:Text(_copied?'已复制':'复制播放信息'))));
      return Column(children:[
        Padding(padding:const EdgeInsets.only(left:18,right:6,top:6),child:Row(children:[
          Expanded(child:AstraText('播放信息',style:Theme.of(context).textTheme.titleLarge,maxLines:1,
            overflow:TextOverflow.ellipsis)),
          IconButton(autofocus:true,onPressed:()=>Navigator.pop(context),
              tooltip:'关闭播放信息',icon:const Icon(Icons.close))])),
        Expanded(child:ListView.separated(
            itemCount:items.length+(box.maxHeight<300?1:0),
            separatorBuilder:(_,_)=>Divider(height:1,color:colors.outlineVariant),
            itemBuilder:(_,i)=>i<items.length?row(items[i]):actions)),
        if(box.maxHeight>=300) actions,
      ]);
    });
  }
}
