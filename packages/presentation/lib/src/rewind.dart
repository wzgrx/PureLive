part of '../astra_presentation.dart';

Future<void> _rewindLimit(BuildContext context,Services s) async {
  const amounts=[256,512,1024,2048,4096,8192];
  final value=await _systemChoice(context,s.televisionLayout,'单场磁盘缓存预算',
    [for(final n in amounts) n<1024?'$n MiB':'${n~/1024} GiB']);
  if (value!=null && context.mounted) s.library.setPreference('livePlayRewindMiB',amounts[value]);
}

Future<void> _rewindSheet(BuildContext context,WatchSession session) async {
  final active=session.active;
  if (!session.canBuffer || active is! LiveBuffer) return;
  await showModalBottomSheet<void>(context:context,useSafeArea:true,isScrollControlled:true,
    builder:(_)=>_LiveSeek(session,active as LiveBuffer));
}

class _LiveSeek extends StatefulWidget {
  const _LiveSeek(this.session,this.source);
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
  bool reading=false, seeking=false, loaded=false;
  int revision=0;
  bool get valid=>identical(widget.source,widget.session.active) &&
      widget.session.canBuffer && {Stage.playing,Stage.paused}.contains(widget.session.stage);

  @override
  void initState() {
    super.initState();
    pulse=Timer.periodic(const Duration(seconds:1),(_)=>_read());
    unawaited(_read());
  }
  @override
  void dispose() {
    pulse?.cancel();
    revision++;
    super.dispose();
  }

  Future<void> _read() async {
    if (reading || seeking || drag!=null) return;
    if (!valid) {
      pulse?.cancel();
      if(mounted)setState(() { range=null; loaded=true; hint='线路已变更，请重新打开直播回退'; });
      return;
    }
    reading=true;
    final ticket=revision;
    LiveWindow? next;
    try { next=await widget.source.readWindow().timeout(const Duration(seconds:2)); }
    catch (_) { next=null; }
    reading=false;
    if (!mounted || !valid || drag!=null || ticket!=revision) return;
    setState(() { loaded=true; range=next?.valid==true ? next:null; });
  }

  Future<void> _seek(Duration lag) async {
    if(seeking || !mounted) return;
    revision++;
    setState(() { seeking=true; drag=null; hint=null; });
    try {
      if(valid && await widget.source.moveBehind(lag) && mounted && valid) {
        if (lag==Duration.zero && widget.session.stage==Stage.paused) await widget.session.toggle();
        if (mounted && valid) { Navigator.pop(context); return; }
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() { hint='这段缓存已失效，请重新选择'; seeking=false; });
    unawaited(_read());
  }

  String _time(Duration d) {
    String two(int n)=>n.toString().padLeft(2,'0');
    return (d.inHours==0?'':two(d.inHours)+':')+two(d.inMinutes%60)+':'+two(d.inSeconds%60);
  }

  @override
  Widget build(BuildContext context) {
    final window=range;
    final media=MediaQuery.sizeOf(context);
    return SafeArea(child:ConstrainedBox(constraints:BoxConstraints(maxHeight:media.height*.84),
      child:ListView(shrinkWrap:true,padding:const EdgeInsets.fromLTRB(20,10,20,20),children:[
        Row(children:[
          Expanded(child:AstraText('直播回退',style:Theme.of(context).textTheme.titleLarge)),
          IconButton(onPressed:()=>Navigator.pop(context),tooltip:'关闭',icon:const Icon(Icons.close)),
        ]),
        if (hint!=null) Text(hint!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        if (!loaded) const LinearProgressIndicator()
        else if (window==null && hint==null)
          const Padding(padding:EdgeInsets.symmetric(vertical:14),
            child:Text('暂时没有连续可回退的片段。刚进房可稍等几秒，部分直播线路不支持回退。'))
        else if(window!=null) ...[
          Text('可回退 '+_time(window.span)+'    距直播 '+
            _time(drag==null?window.delay:Duration(milliseconds:drag!.round()))),
          Slider(
            autofocus:widget.session.stage==Stage.playing,
            max:window.span.inMilliseconds.toDouble(),
            value:window.span.inMilliseconds.toDouble()-(drag??window.delay.inMilliseconds.toDouble()),
            semanticFormatterCallback:(v)=>'距直播 '+_time(Duration(milliseconds:window.span.inMilliseconds-v.round())),
            onChanged:seeking?null:(v)=>setState(()=>drag=window.span.inMilliseconds.toDouble()-v),
            onChangeEnd:seeking?null:(v)=>_seek(Duration(milliseconds:window.span.inMilliseconds-v.round())),
          ),
          Wrap(spacing:8,runSpacing:8,children:[
            for(final seconds in [10,30,60])
              OutlinedButton(
                onPressed:seeking || window.delay+Duration(seconds:seconds)>window.span ? null :
                    ()=>_seek(window.delay+Duration(seconds:seconds)),
                child:Text('退 $seconds 秒')),
            FilledButton(onPressed:seeking?null:()=>_seek(Duration.zero),child:const AstraText('返回直播')),
          ]),
          const SizedBox(height:12),
          if (window.limit!=null)
            Text('磁盘用量 ${window.bytes==null?"未确认":(window.bytes!~/1048576).toString()+" MiB"}'
                ' · 预算 ${window.limit!~/1048576} MiB'+(window.capped?' · 已停止写盘':' · 采样期间可能短时超出')),
          const Text('换房或换线后以新的播放范围为准。弹幕仍为实时消息。'),
        ],
      ])));
  }
}
