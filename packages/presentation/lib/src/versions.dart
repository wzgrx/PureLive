part of '../astra_presentation.dart';

Future<void> _versions(BuildContext context,Services s,{ReleaseSnapshot? initial,bool history=false}) async {
  await Navigator.push(context,MaterialPageRoute<void>(
    builder:(_) => history ? _ReleaseHistory(s) : _Versions(s,initial)));
}

Future<void> _announce(BuildContext context,Services s,ReleaseSnapshot snapshot) async {
  final release=snapshot.remote;
  final tv=s.televisionLayout;
  final answer=await showDialog<int>(context:context,builder:(ctx) {
    final label='发现新版本 '+release.number.label;
    final info=release.notes.isEmpty ? '打开更新页查看安装包和版本记录' : release.notes;
    if (tv) {
      return Dialog(backgroundColor:const Color(0xff111723),child:ConstrainedBox(
        constraints:const BoxConstraints(maxWidth:580),
        child:SingleChildScrollView(padding:const EdgeInsets.all(22),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(label,style:const TextStyle(fontSize:22,color:_tvInk,fontWeight:FontWeight.w700)),
            const SizedBox(height:12),
            Text(info,maxLines:3,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_tvSoft,fontSize:17)),
            const SizedBox(height:16),
            _TvRow('查看更新',()=>Navigator.pop(ctx,1),autofocus:true),
            _TvRow('稍后',()=>Navigator.pop(ctx,0)),
            _TvRow('跳过这个构建',()=>Navigator.pop(ctx,2)),
          ]))));
    }
    return AlertDialog(scrollable:true,title:Text(label),
      content:Text(info,maxLines:7,overflow:TextOverflow.ellipsis),actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,2),child:const Text('跳过这个构建')),
        TextButton(onPressed:()=>Navigator.pop(ctx,0),child:const Text('稍后')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,1),child:const Text('查看更新')),
      ]);
  });
  if (!context.mounted) return;
  if (answer==1) await _versions(context,s,initial:snapshot);
  if (answer==2) s.library.setPreference('skippedUpdateVersion',release.number.id);
}

Future<void> _visitRelease(BuildContext context,Services s,Uri uri) async {
  try {
    if (await s.releases.browse(uri)) return;
  } catch (_) { /* The TV may lack an external browser. */ }
  if (context.mounted) {
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const Text('请在浏览器中打开'),content:SelectableText(uri.toString()),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const Text('返回')),
        FilledButton(onPressed:() async {
          await Clipboard.setData(ClipboardData(text:uri.toString()));
          if (ctx.mounted) Navigator.pop(ctx);
        },child:const Text('复制地址')),
      ]));
  }
}

String _releaseProblem(Object e) => e is Failure ? e.description : '操作未完成，请稍后重试';

class _Versions extends StatefulWidget {
  const _Versions(this.s,this.initial);
  final Services s;
  final ReleaseSnapshot? initial;
  @override
  State<_Versions> createState()=>_VersionsState();
}
class _VersionsState extends State<_Versions> {
  Services get s=>widget.s;
  bool get tv=>s.televisionLayout;
  late ReleaseSnapshot? snapshot=widget.initial;
  ReleaseNumber? installed;
  ReleaseAsset? choice;
  String? error;
  bool busy=false,saving=false,ready=false,opening=false;
  int received=0;
  Uri get page=>snapshot?.remote.page??Uri.parse('https://github.com/wzgrx/PureLive/releases');
  @override
  void initState() {
    super.initState();
    if (snapshot==null) {
      unawaited(_local());
    } else {
      installed=snapshot!.installed;
      choice=snapshot!.remote.assets.firstOrNull;
    }
  }
  @override
  void dispose() {
    if (saving) s.releases.cancel();
    super.dispose();
  }
  Future<void> _local() async {
    try {
      final value=await s.releases.installed();
      if (mounted) setState(()=>installed=value);
    } catch (e) {
      if (mounted && snapshot==null) setState(()=>error=_releaseProblem(e));
    }
  }

  Future<void> _check() async {
    if (busy || saving || opening) return;
    setState(() { busy=true; error=null; });
    try {
      final result=await s.releases.check();
      if (!mounted) return;
      final next=result.remote.assets.where((p)=>p.digest==choice?.digest).firstOrNull ??
          result.remote.assets.firstOrNull;
      if (next?.digest!=choice?.digest) {
        received=0;
        ready=false;
      }
      choice=next;
      installed=result.installed;
      snapshot=result;
    } catch (e) {
      error=_releaseProblem(e);
    } finally {
      if (mounted) setState(()=>busy=false);
    }
  }

  Future<void> _download(ReleaseAsset asset) async {
    if (busy || opening) return;
    if (saving) {
      s.releases.cancel();
      return;
    }
    setState(() { saving=true; error=null; ready=false; });
    try {
      await s.releases.download(asset,(count) {
        if (mounted) setState(()=>received=count);
      });
      ready=true;
    } catch (e) {
      if (e is Failure && e.kind==Problem.malformed) received=0;
      error=_releaseProblem(e);
    } finally {
      if (mounted) setState(()=>saving=false);
    }
  }

  Future<void> _open(ReleaseAsset asset) async {
    if (saving || busy || opening) return;
    if (asset.action==PackageAction.setup && await showDialog<bool>(
      context:context,builder:(ctx)=>AlertDialog(
        title:const Text('启动安装并退出 PureLive？'),
        content:const Text('系统接受安装请求后将关闭当前窗口，未保存的内容会丢失。'),
        actions:[
          TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const Text('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('安装并退出')),
        ]))!=true) return;
    if (!mounted) return;
    setState(() { opening=true; error=null; });
    try {
      final info=await s.releases.open(asset);
      if (mounted && info!=null) notice(context,info);
    } catch (e) {
      error=_releaseProblem(e);
      if (e is Failure && e.kind==Problem.malformed) {
        received=0;
        ready=false;
      }
    } finally {
      if (mounted) setState(()=>opening=false);
    }
  }

  String get status {
    if (busy) return '正在检查正式版…';
    final snap=snapshot;
    if (snap==null) return '尚未检查更新';
    if (snap.newer) return '有新版本  '+snap.remote.number.label;
    if (snap.remote.number.compareTo(snap.installed)<0) return '本机版本高于正式版 '+snap.remote.number.label;
    return '已是最新正式版';
  }
  Widget row(String title,IconData icon,VoidCallback tap,{String? value,bool first=false,bool selected=false}) {
    if (tv) return _TvRow(title,tap,value:value,autofocus:first,selected:selected);
    if (first) return FilledButton.icon(onPressed:busy||saving||opening ? null:tap,
        icon:Icon(icon),label:Text(title));
    return ListTile(leading:Icon(icon),title:Text(title),selected:selected,
        subtitle:value==null ? null:Text(value),onTap:tap,
        trailing:Icon(selected?Icons.check_circle:Icons.chevron_right));
  }
  @override
  Widget build(BuildContext context) {
    final color=Theme.of(context).colorScheme;
    final asset=choice;
    final result=snapshot;
    final auto=s.library.preference('enableAutoCheckUpdate')!=false;
    final body=SingleChildScrollView(padding:EdgeInsets.symmetric(horizontal:tv?6:16,vertical:8),
      child:Center(child:ConstrainedBox(constraints:BoxConstraints(maxWidth:tv?980:740),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(
            color:tv?_tvPanel:color.primaryContainer,borderRadius:BorderRadius.circular(16)),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('PureLive Astra  '+(installed?.label??''),style:TextStyle(
                fontWeight:FontWeight.bold,fontSize:tv?21:17,color:tv?_tvInk:color.onPrimaryContainer)),
              const SizedBox(height:5),
              Semantics(liveRegion:true,child:Text(status,style:TextStyle(color:tv?_tvSoft:color.onPrimaryContainer))),
              if (error!=null) Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,
                style:TextStyle(color:tv?const Color(0xffffc4bd):color.error))),
            ])),
          const SizedBox(height:14),
          row(busy?'检查中…':'检查更新',Icons.refresh,_check,first:true),
          if (busy) const LinearProgressIndicator(),
          if (result!=null && result.remote.notes.isNotEmpty)
            row('本次更新说明',Icons.article_outlined,()=>_readNotes(context,s,result.remote)),
          if (result!=null && result.newer) ...[
            if (asset==null) Padding(padding:const EdgeInsets.symmetric(vertical:12),
              child:Text('尚无可校验的匹配安装包，请稍后重试或查看发布页。',style:TextStyle(color:color.onSurface))),
            for (final item in result.remote.assets)
              row(item.name,Icons.inventory_2_outlined,(){
                if (!saving && !opening && !busy && choice!=item) setState((){
                  choice=item; ready=false; received=0; error=null;
                });
              },value:item.size,selected:item==asset),
            if (asset!=null) ...[
              Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(
                  'SHA-256  '+asset.digest,style:TextStyle(fontSize:tv?16:12,color:color.onSurfaceVariant))),
              if (received>0 || saving)
                LinearProgressIndicator(value:received/asset.bytes),
              row(ready ? switch (asset.action) {
                PackageAction.android=>'打开系统安装器',PackageAction.setup=>'安装并退出',
                PackageAction.export=>'导出安装包',PackageAction.reveal=>'在文件夹中显示',
              } : saving ? (received==asset.bytes?'校验中…':'暂停下载') :
                  received>0?'继续下载':'下载并校验',
                ready?Icons.check_circle_outline:Icons.download_outlined,
                ()=>ready?_open(asset):_download(asset),
                value:ready?'校验通过':saving?(received*100/asset.bytes).toStringAsFixed(1)+'%':asset.size),
            ],
          ],
          const SizedBox(height:12),
          row('自动检查更新',Icons.update,()=>setState((){
            s.library.setPreference('enableAutoCheckUpdate',!auto);
          }),value:auto?'开':'关'),
          row('版本历史',Icons.history,()=>_versions(context,s,history:true)),
          row('在浏览器中查看发布页',Icons.open_in_new,()=>_visitRelease(context,s,page),value:'GitHub'),
          row('复制发布页地址',Icons.copy,() async {
            await Clipboard.setData(ClipboardData(text:page.toString()));
            if (context.mounted) notice(context,'已复制发布页地址');
          }),
        ]))));
    return tv?_TvLayout('版本更新',body):Scaffold(
      appBar:AppBar(title:const Text('检查与安装更新')),body:SafeArea(child:body));
  }
}

Future<void> _readNotes(BuildContext context,Services s,PublishedRelease release) async {
  await Navigator.push(context,MaterialPageRoute<void>(
    builder:(_)=>_ReleaseReader(s,release)));
}

class _ReleaseReader extends StatefulWidget {
  const _ReleaseReader(this.s,this.record);
  final Services s;
  final PublishedRelease record;
  @override
  State<_ReleaseReader> createState()=>_ReleaseReaderState();
}
class _ReleaseReaderState extends State<_ReleaseReader> {
  final scroll=ScrollController();
  @override
  void dispose() { scroll.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final entry=widget.record;
    final tv=widget.s.televisionLayout;
    final title='版本说明  '+entry.number.label;
    final note=entry.notes.isEmpty?'暂无说明':entry.notes;
    final body=Scrollbar(controller:scroll,thumbVisibility:tv,child:SingleChildScrollView(
        controller:scroll,padding:const EdgeInsets.all(20),child:Center(child:ConstrainedBox(
          constraints:const BoxConstraints(maxWidth:900),child:tv
          ? Text(note,style:const TextStyle(color:_tvInk,fontSize:19,height:1.65))
          : SelectableText(note,style:const TextStyle(height:1.6))))));
    if (!tv) return Scaffold(appBar:AppBar(title:Text(title),actions:[
      IconButton(tooltip:'打开发布页',icon:const Icon(Icons.open_in_new),
        onPressed:()=>_visitRelease(context,widget.s,entry.page)),
    ]),body:SafeArea(child:body));
    return _TvLayout(title,Focus(autofocus:true,onKeyEvent:(_,e){
      if (e is KeyUpEvent) return KeyEventResult.ignored;
      final key=e.logicalKey;
      if (key==LogicalKeyboardKey.enter || key==LogicalKeyboardKey.select ||
          key==LogicalKeyboardKey.arrowLeft) {
        if (e is KeyDownEvent) Navigator.maybePop(context);
        return KeyEventResult.handled;
      }
      final up=key==LogicalKeyboardKey.arrowUp || key==LogicalKeyboardKey.pageUp;
      if (!up && key!=LogicalKeyboardKey.arrowDown && key!=LogicalKeyboardKey.pageDown) {
        return KeyEventResult.ignored;
      }
      if (scroll.hasClients) {
        final delta=scroll.position.viewportDimension*(up ? -.65:.65);
        scroll.jumpTo((scroll.offset+delta).clamp(0.0,scroll.position.maxScrollExtent).toDouble());
      }
      return KeyEventResult.handled;
    },child:DecoratedBox(decoration:BoxDecoration(color:_tvPanel,
      border:Border.all(width:2,color:_tvInk),borderRadius:BorderRadius.circular(12)),child:body)));
  }
}

class _ReleaseHistory extends StatefulWidget {
  const _ReleaseHistory(this.s);
  final Services s;
  @override
  State<_ReleaseHistory> createState()=>_ReleaseHistoryState();
}
class _ReleaseHistoryState extends State<_ReleaseHistory> {
  List<PublishedRelease> items=const [];
  bool loading=false;
  String? problem;
  String? selected;
  final refresh=FocusNode();
  final detail=FocusNode();
  final choices=<String,FocusNode>{};
  @override
  void initState() {
    super.initState();
    unawaited(_load(false));
  }
  @override
  void dispose() {
    for (final node in choices.values) { node.dispose(); }
    refresh.dispose(); detail.dispose();
    super.dispose();
  }
  Future<void> _load(bool force) async {
    if (loading) return;
    setState((){ loading=true; problem=null; });
    try {
      final list=await widget.s.releases.history(refresh:force);
      if (!mounted) return;
      items=list;
      if (!items.any((item)=>item.number.id==selected)) selected=items.firstOrNull?.number.id;
    } catch (e) {
      problem=_releaseProblem(e);
    } finally {
      if (mounted) setState(()=>loading=false);
    }
  }
  void _select(PublishedRelease record,{bool move=false}) {
    setState(()=>selected=record.number.id);
    if (move) detail.requestFocus();
  }
  @override
  Widget build(BuildContext context) {
    final s=widget.s;
    final entry=items.where((item)=>item.number.id==selected).firstOrNull;
    if (!s.televisionLayout) {
      return Scaffold(appBar:AppBar(title:const Text('版本历史'),actions:[
        IconButton(onPressed:loading?null:()=>_load(true),tooltip:'刷新',icon:const Icon(Icons.refresh)),
      ]),body:SafeArea(child:Column(children:[
        if (loading) const LinearProgressIndicator(),
        if (problem!=null) ListTile(title:Text(problem!),trailing:TextButton(
            onPressed:()=>_load(true),child:const Text('重试'))),
        Expanded(child:ListView.builder(itemCount:items.length,itemBuilder:(context,index){
          final item=items[index];
          return ListTile(title:Text(item.number.label),trailing:const Icon(Icons.chevron_right),
            subtitle:Text([item.date,item.notes].where((v)=>v.isNotEmpty).join('\n'),
              maxLines:3,overflow:TextOverflow.ellipsis),
            onTap:()=>_readNotes(context,s,item));
        })),
      ])));
    }
    final ink=Theme.of(context).colorScheme.onSurface;
    return _TvLayout('版本历史',Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if (loading) const LinearProgressIndicator(),
      if (problem!=null) Text(problem!,style:TextStyle(color:ink)),
      Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Expanded(flex:3,child:Focus(canRequestFocus:false,skipTraversal:true,onKeyEvent:(_,e) {
          if (e.logicalKey==LogicalKeyboardKey.arrowRight && e is KeyDownEvent && entry!=null) {
            final row=items.where((item)=>choices[item.number.id]?.hasFocus==true).firstOrNull;
            _select(row??entry,move:true);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },child:SingleChildScrollView(child:Column(children:[
          _TvRow(loading?'正在读取…':'刷新',()=>_load(true),focus:refresh,autofocus:true),
          for (final record in items)
            _TvRow(record.number.label,()=>_select(record,move:true),
              selected:record==entry,focus:choices.putIfAbsent(record.number.id,()=>FocusNode())),
        ])))),
        const SizedBox(width:16),
        Expanded(flex:7,child:entry==null ? const SizedBox.shrink():
          Focus(canRequestFocus:false,skipTraversal:true,onKeyEvent:(_,e){
            if (e.logicalKey==LogicalKeyboardKey.arrowLeft && e is KeyDownEvent) {
              (choices[entry.number.id]??refresh).requestFocus();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,
            children:[
              Padding(padding:const EdgeInsets.all(12),child:Text(entry.number.label+'   '+entry.date,
                style:TextStyle(color:ink,fontWeight:FontWeight.bold,fontSize:21))),
              Padding(padding:const EdgeInsets.all(12),child:Text(entry.notes,
                maxLines:5,overflow:TextOverflow.ellipsis,style:TextStyle(color:ink,fontSize:17,height:1.4))),
              _TvRow('阅读完整说明',()=>_readNotes(context,s,entry),focus:detail),
              _TvRow('查看发布页',()=>_visitRelease(context,s,entry.page)),
            ])))),
      ])),
    ]));
  }
}
