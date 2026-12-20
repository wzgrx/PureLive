part of '../astra_presentation.dart';

SharedDocument _hostDocument(MethodChannel channel,String id,Map<String,String> row) {
  final name=row['name']??'';
  final size=int.tryParse(row['size']??'')??0;
  final limit=SharedDocument.maxBytes(SharedDocument.kindOf(name));
  return SharedDocument(name,size,(active,progress) async {
    if (size<=0 || size>limit || !SharedDocument.validName(name)) {
      throw const Failure(Problem.malformed,'无法打开所选文件');
    }
    if (!active()) throw const Failure(Problem.cancelled,'操作已取消');
    final result=Uint8List(size);
    for (var offset=0;offset<size;) {
      if (!active()) throw const Failure(Problem.cancelled,'操作已取消');
      final length=math.min(SharedDocument.chunk,size-offset);
      final data=await channel.invokeMethod<Uint8List>('readDocument',{
        'id':id,'offset':offset,'length':length,
      }).timeout(const Duration(seconds:12));
      if (!active()) throw const Failure(Problem.cancelled,'操作已取消');
      if (data==null || data.length!=length) {
        throw const Failure(Problem.unavailable,'无法打开所选文件');
      }
      result.setRange(offset,offset+length,data);
      offset+=length;
      progress(offset);
    }
    return result;
  },error:row['error']);
}

extension _DocumentPresenter on _ClientState {
  Future<bool> _offerDocument(SharedDocument item,DateTime received) async {
    final ctx=navigator.currentState?.overlay?.context;
    if (ctx==null || !ctx.mounted || !_canOfferShare(clipboard:false)) return false;
    final intent=_roomIntent;
    occupied=true;
    try {
      final saved=await showDialog<bool>(
        context:ctx,barrierDismissible:false,
        builder:(_)=>_DocumentDialog(s,item,received,()=>mounted && intent==_roomIntent),
      );
      if (saved==true && mounted && ctx.mounted) {
        notice(ctx,ClientWords.of(ctx,item.kind==LinkResource.schedule?'已导入节目单':'已导入播放列表'));
      }
      return true;
    } finally {
      occupied=false;
      if (mounted) _AppleKeysState.refresh(s);
    }
  }
}

class _DocumentDialog extends StatefulWidget {
  const _DocumentDialog(this.s,this.item,this.received,this.owner);
  final Services s;
  final SharedDocument item;
  final DateTime received;
  final bool Function() owner;
  @override State<_DocumentDialog> createState()=>_DocumentDialogState();
}

class _DocumentDialogState extends State<_DocumentDialog> {
  late final _label=TextEditingController(text:SharedDocument.validName(widget.item.name)
      ?SharedDocument.suggestedName(widget.item.name):'');
  bool _busy=false;
  int _bytes=0,_generation=0;
  String? _error;
  Timer? _expiry;
  bool _timedOut=false;
  bool get _expired=>_timedOut || DateTime.now().difference(widget.received)>=SharedDocument.lifetime;
  @override void initState() {
    super.initState();
    final remaining=SharedDocument.lifetime-DateTime.now().difference(widget.received);
    if (remaining<=Duration.zero) {
      _timedOut=true;
      return;
    }
    _expiry=Timer(remaining>SharedDocument.lifetime?SharedDocument.lifetime:remaining,(){
      if (mounted) setState(() { _timedOut=true; });
    });
  }
  bool get _guide=>widget.item.kind==LinkResource.schedule;

  @override void dispose() {
    _generation++;
    _expiry?.cancel();
    _label.dispose();
    super.dispose();
  }

  void _cancel() {
    _generation++;
    Navigator.pop(context,false);
  }

  Future<void> _rename() async {
    if (_busy || _expired) return;
    final text=await _TvEditor.of(widget.s).askFor(context,widget.s,
        ClientWords.of(context,_guide?'节目源名称':'播放列表名称'),
        ClientWords.of(context,'输入名称'),initial:_label.text,limit:120);
    if (mounted && !_busy && !_expired && text!=null) setState(() { _label.text=text;_error=null; });
  }

  Future<void> _start() async {
    final load=widget.s.importDocument;
    if (_busy || _expired || load==null || widget.item.problem!=null) return;
    final name=_label.text.trim();
    if (name.isEmpty || name.length>120 ||
        name.contains(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'))) {
      setState(()=>_error='名称需在 1 至 120 字内');
      return;
    }
    final turn=++_generation;
    final route=ModalRoute.of(context);
    bool current()=>mounted && _generation==turn && widget.owner() &&
        route?.isCurrent==true && !_expired &&
        WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
    if (!current()) {setState(()=>_error='操作未完成，请稍后重试');return;}
    FocusScope.of(context).unfocus();
    setState(() { _busy=true;_bytes=0;_error=null; });
    try {
      final saved=await load(context,widget.item,name,current,(n) {
        if (current() && n!=_bytes) setState(()=>_bytes=n);
      });
      if (!mounted || turn!=_generation || route?.isCurrent!=true) return;
      if (saved) {
        Navigator.pop(context,true);
      } else if (!current()) {
        setState(()=>_error='操作未完成，请稍后重试');
      } else {
        // A declined replacement or multicast preview leaves data untouched.
        Navigator.pop(context,false);
      }
    } catch (error) {
      if (mounted && _generation==turn) {
        setState(()=>_error=switch (error) {
          Failure e=>e.description,
          FormatException e=>e.message,
          _=>'无法打开所选文件',
        });
      }
    } finally {
      if (mounted && _generation==turn) setState(()=>_busy=false);
    }
  }

  @override Widget build(BuildContext context) {
    final file=widget.item,tv=widget.s.televisionLayout;
    final problem=_expired?'分享文件已过期，请重新分享':switch (file.problem) {
      'tooLarge'=>_guide?'节目单超过 48 MB':'播放列表超过 16 MB',
      'full'=>'待处理的分享已满，请稍后重新分享',
      'invalid'=>'仅支持 M3U、M3U8、TXT、XML、GZ 或 JSON 文件',
      null when widget.s.importDocument!=null=>null,
      _=>'无法打开所选文件',
    };
    final title=problem!=null?'分享文件':_guide?'导入节目单':'导入播放列表';
    final label=ClientWords.of(context,_guide?'节目源名称':'播放列表名称');
    final filename=SharedDocument.validName(file.name)?file.name:'';
    final size=file.size<=0?'':file.size<1024?' · '+file.size.toString()+' B':
        file.size<SharedDocument.chunk?' · '+(file.size/1024).toStringAsFixed(1)+' KiB':
        ' · '+(file.size/SharedDocument.chunk).toStringAsFixed(1)+' MiB';
    final error=problem??_error;
    final colors=Theme.of(context).colorScheme;
    final busyLabel=_bytes==file.size?'正在处理…':'正在读取…';
    return Dialog(backgroundColor:tv?_tvPanel:null,child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:520),
      child:SingleChildScrollView(primary:false,padding:const EdgeInsets.all(20),child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(ClientWords.of(context,title),style:tv?_tvMenuHeading(context):Theme.of(context).textTheme.titleLarge),
          if (filename.isNotEmpty) Padding(padding:const EdgeInsets.symmetric(vertical:12),
            child:Text(filename+size,maxLines:3,overflow:TextOverflow.ellipsis,
              style:tv?_tvMenuDetail(context):Theme.of(context).textTheme.bodyMedium)),
          if (problem==null && !_busy)
            if (tv) _TvRow(label,_rename,value:_label.text,icon:Icons.edit_outlined)
            else TextField(controller:_label,maxLength:120,autocorrect:false,
              textInputAction:TextInputAction.done,onSubmitted:(_)=>_start(),
              decoration:InputDecoration(labelText:label,border:const OutlineInputBorder())),
          if (error!=null) Padding(padding:const EdgeInsets.symmetric(vertical:10),
            child:Semantics(liveRegion:true,child:Text(ClientWords.of(context,error),
              style:tv?_tvMenuDetail(context):TextStyle(color:colors.error)))),
          if (_busy && problem==null) ...[
            LinearProgressIndicator(value:_bytes==file.size?null:_bytes/file.size),
            const SizedBox(height:8),
            Semantics(liveRegion:true,child:Text(ClientWords.of(context,busyLabel),
              style:tv?_tvMenuDetail(context):null)),
          ],
          const SizedBox(height:12),
          if (tv) ...[
            if (problem==null && !_busy) _TvRow(ClientWords.of(context,'导入'),_start,
                icon:Icons.playlist_add,autofocus:true),
            _TvRow(ClientWords.of(context,problem==null?'取消':'关闭'),_cancel,
                autofocus:problem!=null || _busy),
          ] else Wrap(alignment:WrapAlignment.end,spacing:8,runSpacing:6,children:[
            TextButton(onPressed:_cancel,child:AstraText(problem==null?'取消':'关闭')),
            if (problem==null && !_busy)
              FilledButton(onPressed:_start,child:const AstraText('导入')),
          ]),
        ],
      )),
    ));
  }
}
