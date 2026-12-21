part of '../astra_presentation.dart';

Future<void> _versions(BuildContext context,Services s,{ReleaseSnapshot? initial,bool history=false}) async {
  await Navigator.push(context,MaterialPageRoute<void>(
    builder:(_) => history ? _ReleaseHistory(s) : _Versions(s,initial)));
}

Future<void> _announce(BuildContext context,Services s,ReleaseSnapshot snapshot) async {
  final release=snapshot.remote;
  final tv=s.televisionLayout;
  final previous=FocusManager.instance.primaryFocus;
  final navigator=Navigator.of(context);
  final answer=await showDialog<int>(context:context,requestFocus:true,builder:(ctx) {
    final label=ClientWords.of(ctx,'有新版本  {version}',args:{'version':release.number.label});
    final preview=_ReleaseNotes.summary(release.notes);
    final info=preview.isEmpty ? ClientWords.of(ctx,'打开更新页查看安装包和版本记录') : preview;
    void choose(int index) {
      if(ctx.mounted && ModalRoute.isCurrentOf(ctx)==true) Navigator.pop(ctx,index);
    }
    if (tv) {
      return Dialog(backgroundColor:_tvPanel,child:ConstrainedBox(
        constraints:const BoxConstraints(maxWidth:580),
        child:SingleChildScrollView(padding:const EdgeInsets.all(22),child:Column(
          mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Semantics(header:true,child:Text(label,style:const TextStyle(fontSize:22,color:_tvInk,fontWeight:FontWeight.w700))),
            const SizedBox(height:12),
            Text(info,maxLines:3,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_tvSoft,fontSize:17)),
            const SizedBox(height:16),
            const _TvPackageActions([
              ('查看更新',Icons.system_update_alt),
              ('稍后',Icons.schedule),
              ('跳过这个构建',Icons.skip_next_outlined),
            ],0),
          ]))));
    }
    return AlertDialog(scrollable:true,title:Text(label),
      content:Text(info,maxLines:7,overflow:TextOverflow.ellipsis),actions:[
        TextButton(onPressed:()=>choose(2),child:const AstraText('跳过这个构建')),
        TextButton(onPressed:()=>choose(1),child:const AstraText('稍后')),
        FilledButton(onPressed:()=>choose(0),child:const AstraText('查看更新')),
      ]);
  });
  if (!context.mounted || !navigator.mounted) return;
  if (answer==0 && !navigator.canPop()) await _versions(context,s,initial:snapshot);
  if (answer==2) {
    try { s.library.setPreference('skippedUpdateVersion',release.number.id); }
    catch (_) { if(context.mounted) notice(context,ClientWords.of(context,'保存失败')); }
  }
  if(tv && previous!=null) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if(!context.mounted || !navigator.mounted || navigator.canPop()) return;
      final target=previous.context;
      final focus=FocusManager.instance.primaryFocus;
      if(target!=null && target.mounted && previous.canRequestFocus &&
          ModalRoute.isCurrentOf(target)==true && (focus==null || focus is FocusScopeNode)) {
        previous.requestFocus();
      }
    });
  }
}

Future<void> _visitRelease(BuildContext context,Services s,Uri uri) async {
  try {
    if (await s.releases.browse(uri)) return;
  } catch (_) { /* The TV may lack an external browser. */ }
  if (context.mounted) await _publicAddressFallback(context,s,uri,qr:false);
}

Future<void> _publicAddressFallback(BuildContext context,Services s,Uri uri,{bool qr=true}) async {
  if (qr && s.televisionLayout && s.qr!=null) {
    await _tvPublicAddress(context,s,uri);
    return;
  }
  if (context.mounted) {
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const AstraText('请在浏览器中打开'),content:SelectableText(uri.toString()),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('返回')),
        FilledButton(onPressed:() async {
          await Clipboard.setData(ClipboardData(text:uri.toString()));
          if (ctx.mounted) Navigator.pop(ctx);
        },child:const AstraText('复制地址')),
      ]));
  }
}

String _releaseProblem(Object e) => e is Failure ? e.description : '操作未完成，请稍后重试';

Future<int?> _packageMenu(BuildContext context,Services s,String title,String detail,
    List<(String,IconData)> actions,{int preferred=0}) {
  if (s.televisionLayout) {
    return showDialog<int>(context:context,requestFocus:true,builder:(ctx)=>Dialog(
      backgroundColor:_tvPanel,
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:660),
        child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Padding(padding:const EdgeInsets.fromLTRB(20,16,20,8),
            child:Text(ClientWords.of(ctx,title),maxLines:1,overflow:TextOverflow.ellipsis,
              style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold,color:_tvInk))),
          Flexible(child:SingleChildScrollView(
            padding:const EdgeInsets.fromLTRB(20,0,20,16),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text(detail,style:const TextStyle(color:_tvSoft,fontSize:17)),
              const SizedBox(height:14),
              _TvPackageActions(actions,preferred),
              _TvRow('取消',()=>Navigator.pop(ctx),icon:Icons.close,translate:true,wrapTitle:true),
            ]))),
        ]))));
  }
  Widget content(BuildContext ctx)=>SingleChildScrollView(
    padding:const EdgeInsets.fromLTRB(20,8,20,20),
    child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(ClientWords.of(ctx,title),style:Theme.of(ctx).textTheme.titleLarge),
      const SizedBox(height:10),
      Text(detail),
      const SizedBox(height:14),
      for (final (i,entry) in actions.indexed)
        ListTile(contentPadding:EdgeInsets.zero,title:AstraText(entry.$1),
          leading:Icon(entry.$2),trailing:const Icon(Icons.chevron_right),
          onTap:()=>Navigator.pop(ctx,i)),
      Align(alignment:Alignment.centerRight,child:TextButton(
        onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消'))),
    ]));
  return showModalBottomSheet<int>(context:context,useSafeArea:true,isScrollControlled:true,
    showDragHandle:true,constraints:const BoxConstraints(maxWidth:560),
    // The modal route protects the top and sides only. Reserve the bottom
    // outside the scroll view so Cancel stays above Android navigation.
    builder:(ctx)=>SafeArea(top:false,left:false,right:false,child:content(ctx)));
}

String _downloadLabel(BuildContext context,ReleaseStorage options) =>
    options.custom && !options.systemPicker ? options.label : ClientWords.of(context,options.label);

Future<bool> _downloadFolder(BuildContext context,Services s,{bool reset=false}) async {
  final options=s.releases.storage;
  final choice=await _packageMenu(context,s,reset?'恢复默认下载目录？':'选择下载目录',
    reset?ClientWords.of(context,'之前保存的文件会留在原处。'):
      ClientWords.of(context,'当前为 {folder}。断点续传保留在应用目录，校验后可另存副本。更换目录会保留已有文件。',
        args:{'folder':_downloadLabel(context,options)}),
    [
      ('使用默认目录',Icons.folder_outlined),
      if (!reset) (options.systemPicker?'每次选择副本位置':'选择其他目录',Icons.create_new_folder_outlined),
    ],preferred:!reset?1:0);
  if (choice==null || !context.mounted || ModalRoute.isCurrentOf(context)==false) return false;
  try {
    return await options.choose(useDefault:choice==0);
  } catch (e) {
    if (context.mounted) notice(context,ClientWords.of(context,_releaseProblem(e)));
    return false;
  }
}

class _Versions extends StatefulWidget {
  const _Versions(this.s,this.initial,{this.archive,this.requested})
      : assert((archive==null)==(requested==null));
  final PublishedRelease? archive;
  final ReleaseAsset? requested;
  final Services s;
  final ReleaseSnapshot? initial;
  @override
  State<_Versions> createState()=>_VersionsState();
}
class _VersionsState extends State<_Versions> with WidgetsBindingObserver {
  Services get s=>widget.s;
  bool get tv=>s.televisionLayout;
  late ReleaseSnapshot? snapshot=widget.initial;
  ReleaseNumber? installed;
  ReleaseAsset? choice;
  String? error;
  bool busy=false,saving=false,ready=false,opening=false;
  int received=0;
  // Once covered or backgrounded, an earlier tap cannot launch anything
  // even if the user returns while a large package is still being hashed.
  int _intent=0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context)!=true) _intent++;
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state!=AppLifecycleState.resumed) _intent++;
  }
  bool Function() _requestFor(ReleaseAsset asset) {
    final route=ModalRoute.of(context);
    final intent=_intent;
    return () => mounted && _intent==intent && route?.isCurrent==true &&
        choice==asset && WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
  }

  final _primary=FocusNode(debugLabel:'version primary');
  final _transferAction=FocusNode(debugLabel:'version file action');
  bool get historical=>widget.archive!=null;
  Uri get page=>widget.archive?.page??snapshot?.remote.page??Uri.parse('https://github.com/wzgrx/PureLive/releases');
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if(!historical) context.findAncestorStateOfType<_ClientState>()?._manualUpdateOpened();
    if(tv) {
      WidgetsBinding.instance.addPostFrameCallback((_)=>_restoreMenuFocus());
    }
    if (historical) {
      choice=widget.requested;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.isCurrentOf(context)==true) unawaited(_download(choice!));
      });
    } else if (snapshot==null) {
      unawaited(_check());
    } else {
      installed=snapshot!.installed;
      choice=snapshot!.remote.assets.firstOrNull;
    }
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (saving) s.releases.cancel();
    _primary.dispose();
    _transferAction.dispose();
    super.dispose();
  }
  void _restoreMenuFocus() {
    if(!mounted || !tv || ModalRoute.isCurrentOf(context)!=true) return;
    final focus=FocusManager.instance.primaryFocus;
    final target=focus?.context;
    if(focus is! FocusScopeNode && target!=null && target.mounted &&
        ModalRoute.of(target)==ModalRoute.of(context)) return;
    final node=historical?_transferAction:_primary;
    if(node.context!=null && node.canRequestFocus) node.requestFocus();
  }
  Future<void> _local() async {
    try {
      final value=await s.releases.installed();
      if (mounted) setState(()=>installed=value);
    } catch (e) {
      if (mounted && snapshot==null && error==null) setState(()=>error=_releaseProblem(e));
    }
  }

  Future<void> _check() async {
    if (busy || saving || opening || historical) return;
    setState(() { busy=true; error=null; });
    try {
      final result=await s.releases.check();
      if (!mounted) return;
      final previous=choice;
      final next=result.remote.assets.where((p)=>previous!=null && p.matches(previous)).firstOrNull ??
          result.remote.assets.firstOrNull;
      if (previous==null || next==null || !next.matches(previous)) {
        received=0;
        ready=false;
      }
      choice=next;
      installed=result.installed;
      snapshot=result;
    } catch (e) {
      if (!mounted) return;
      snapshot=snapshot?.offline();
      choice=null;
      ready=false;
      received=0;
      error=_releaseProblem(e);
      if (installed==null) await _local();
    } finally {
      if (mounted) {
        setState(()=>busy=false);
        if(tv) WidgetsBinding.instance.addPostFrameCallback((_)=>_restoreMenuFocus());
      }
    }
  }

  Future<void> _folder() async {
    if (saving || busy || opening) return;
    setState(()=>opening=true);
    try {
      await _downloadFolder(context,s);
    } finally {
      if (mounted) setState(()=>opening=false);
    }
  }

  bool _choosingSource=false;
  Future<void> _source(ReleaseAsset asset) async {
    if (_choosingSource || saving || busy || opening || asset!=choice ||
        ModalRoute.isCurrentOf(context)!=true) return;
    _choosingSource=true;
    final int? selected;
    try {
      final origin=s.library.preference('useGitHubOriginForUpdates')==true;
      // Neon retired its mirror list. Both legacy preferences resolve to GitHub.
      selected=await _packageMenu(context,s,origin?'GitHub 官方源':'下载来源 · GitHub 官方源',
          asset.name+'\n'+asset.uri.host+'/wzgrx/PureLive/releases  ·  '+asset.size.replaceAll(' ','\u00a0'),
          const [('在应用内下载并校验',Icons.download_outlined),('在浏览器中下载',Icons.open_in_new),
            ('复制下载链接',Icons.copy)]);
    } finally {
      _choosingSource=false;
    }
    if (!mounted || ModalRoute.isCurrentOf(context)!=true || selected==null ||
        choice!=asset || saving || busy || opening) return;
    if (selected==0) {
      await _download(asset);
      return;
    }
    try {
      if (selected==1) {
        if (!await s.releases.externalDownload(asset) && mounted) {
          notice(context,ClientWords.of(context,'未找到浏览器，可复制下载链接'));
        }
      } else {
        await Clipboard.setData(ClipboardData(text:asset.uri.toString()));
        if (mounted) notice(context,ClientWords.of(context,'已复制 GitHub 下载链接'));
      }
    } catch (e) {
      if (mounted) setState(()=>error=_releaseProblem(e));
    }
  }

  Future<void> _saveCopy(ReleaseAsset asset) => _handoff(asset,copy:true);

  Future<void> _download(ReleaseAsset asset) async {
    if (busy || opening || choice!=asset || ModalRoute.isCurrentOf(context)!=true) return;
    if (saving) {
      s.releases.cancel();
      return;
    }
    setState(()=>opening=true);
    try {
      if (await s.releases.storage.needsChoice()) {
        if (!mounted || ModalRoute.isCurrentOf(context)!=true || !await _downloadFolder(context,s)) return;
      }
    } catch (e) {
      error=_releaseProblem(e);
      return;
    } finally {
      if (mounted) setState(()=>opening=false);
    }
    if (!mounted || ModalRoute.isCurrentOf(context)!=true || choice!=asset) return;
    final requested=_requestFor(asset);
    setState(() { saving=true; error=null; ready=false; });
    try {
      await s.releases.download(asset,(count) {
        if (mounted && choice==asset && count!=received) setState(()=>received=count);
      });
      if (!mounted || choice!=asset) return;
      received=asset.bytes;
      ready=true;
    } catch (e) {
      if (e is Failure && e.kind==Problem.malformed) received=0;
      error=_releaseProblem(e);
    } finally {
      if (mounted) setState(()=>saving=false);
    }
    if (requested() && ready && s.releases.storage.custom && (!historical || !s.releases.storage.systemPicker)) {
      await _saveCopy(asset);
    }
    if (mounted && tv) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.isCurrentOf(context)!=true || choice!=asset) return;
        // Preserve deliberate navigation away from the progress row.
        final focused=FocusManager.instance.primaryFocus;
        if (_transferAction.context!=null && (focused==null || focused is FocusScopeNode ||
            focused==_transferAction)) _transferAction.requestFocus();
      });
    }
  }

  Future<void> _open(ReleaseAsset asset) => _handoff(asset,copy:false);

  Future<void> _handoff(ReleaseAsset asset,{required bool copy}) async {
    if (saving || busy || opening || !ready || choice!=asset || ModalRoute.isCurrentOf(context)!=true) return;
    setState(() { opening=true; error=null; });
    try {
      if (!copy && asset.action==PackageAction.setup) {
        final accepted=await showDialog<bool>(context:context,requestFocus:true,builder:(ctx) {
          void finish(bool value) {
            if(ctx.mounted && ModalRoute.isCurrentOf(ctx)==true) Navigator.pop(ctx,value);
          }
          return AlertDialog(scrollable:true,
            title:const AstraText('启动安装并退出 PureLive？'),
            content:const AstraText('系统接受安装请求后将关闭当前窗口，未保存的内容会丢失。'),
            actions:[
              TextButton(autofocus:true,onPressed:()=>finish(false),child:const AstraText('取消')),
              FilledButton(onPressed:()=>finish(true),child:const AstraText('安装并退出')),
            ]);
        });
        if(accepted!=true || !mounted || choice!=asset || !ready ||
            ModalRoute.isCurrentOf(context)!=true) return;
      }
      final requested=_requestFor(asset);
      if (!requested()) return;
      final info=copy
          ? await s.releases.saveCopy(asset,stillRequested:requested)
          : await s.releases.open(asset,stillRequested:requested);
      if (mounted && info!=null && choice==asset && ModalRoute.isCurrentOf(context)==true) {
        notice(context,ClientWords.of(context,info));
      }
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
    if (busy) return ClientWords.of(context,'正在检查正式版…');
    final snap=snapshot;
    if (snap==null) return ClientWords.of(context,'尚未检查更新');
    if (snap.lastKnown) return ClientWords.of(context,'上次检查结果  {version}',args:{'version':snap.remote.number.label});
    if (snap.newer) return ClientWords.of(context,'有新版本  {version}',args:{'version':snap.remote.number.label});
    if (snap.remote.number.compareTo(snap.installed)<0) return ClientWords.of(context,'本机版本高于正式版 {version}',args:{'version':snap.remote.number.label});
    return ClientWords.of(context,'已是最新正式版');
  }
  Widget row(String title,IconData icon,VoidCallback tap,{String? value,bool first=false,
      bool selected=false,bool transfer=false,Key? key}) {
    final caption=ClientWords.of(context,title);
    if (tv) return _TvRow(caption,tap,key:key??(first?const ValueKey('update-check'):null),
        focus:transfer?_transferAction:first?_primary:null,icon:icon,value:value,autofocus:first,
        firstInPane:first,selected:selected,wrapTitle:key is! ValueKey<Uri>);
    if (first && !transfer) return FilledButton.icon(onPressed:busy||saving||opening ? null:tap,
        icon:Icon(icon),label:Text(caption));
    return ListTile(key:key,leading:Icon(icon),title:Text(caption),selected:selected,
        subtitle:value==null ? null:Text(value),onTap:tap,
        trailing:Icon(selected?Icons.check_circle:Icons.chevron_right));
  }
  @override
  Widget build(BuildContext context) {
    final color=Theme.of(context).colorScheme;
    final asset=choice;
    final result=snapshot;
    final archive=widget.archive;
    final heading=archive==null?'版本更新':'历史版本';
    String word(String text)=>ClientWords.of(context,text);
    final auto=s.library.preference('enableAutoCheckUpdate')!=false;
    final body=SingleChildScrollView(padding:EdgeInsets.symmetric(horizontal:tv?6:16,vertical:8),
      child:Center(child:ConstrainedBox(constraints:BoxConstraints(maxWidth:tv?980:740),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(
            color:tv?_tvPanel:color.primaryContainer,borderRadius:BorderRadius.circular(16)),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(archive==null?'PureLive Astra  '+(installed?.displayLabel(word('开发版'))??''):word(heading)+'  '+archive.number.label,style:TextStyle(
                fontWeight:FontWeight.bold,fontSize:tv?21:17,color:tv?_tvInk:color.onPrimaryContainer)),
              const SizedBox(height:5),
              Semantics(liveRegion:true,child:Text(archive==null?status:
                  word('历史版本仅保存文件，不会自动安装。'),style:TextStyle(color:tv?_tvSoft:color.onPrimaryContainer))),
              if (result!=null && result.lastKnown)
                AstraText('暂未取得最新发布信息，请重新检查。',style:TextStyle(color:tv?_tvSoft:color.onPrimaryContainer)),
              if (error!=null) Padding(padding:const EdgeInsets.only(top:8),child:Text(ClientWords.of(context,error!),
                style:TextStyle(color:tv?const Color(0xffffc4bd):color.error))),
            ])),
          const SizedBox(height:14),
          if (!historical) row(busy?'检查中…':'检查更新',busy?AstraIcons.refreshActive:AstraIcons.refresh,_check,first:true),
          if (busy) const LinearProgressIndicator(),
          if (result!=null && result.remote.notes.isNotEmpty)
            row('本次更新说明',Icons.article_outlined,()=>_readNotes(context,s,result.remote)),
          if (result!=null && !result.lastKnown && result.newer && !result.canInstall)
            const Padding(padding:EdgeInsets.all(12),child:AstraText('发布构建号未增加，暂不提供安装。')),
          if (result!=null && result.canInstall) ...[
            if (asset==null) Padding(padding:const EdgeInsets.symmetric(vertical:12),
              child:Semantics(liveRegion:true,child:AstraText(result.listingUnavailable
                  ? '已获取新版本，安装包清单暂时不可用。请重新检查更新或查看发布页。'
                  : '尚无可校验的匹配安装包，请稍后重试或查看发布页。',style:TextStyle(color:color.onSurface)))),
            for (final item in result.remote.assets)
              row(item.name,Icons.inventory_2_outlined,(){
                if (!saving && !opening && !busy && choice!=item) setState((){
                  choice=item; ready=false; received=0; error=null;
                });
              },value:item.size,selected:item==asset,key:ValueKey(item.uri)),
          ],
          if (asset!=null && (historical || result?.canInstall==true)) ...[
            if (historical) Padding(padding:const EdgeInsets.all(10),child:Text(asset.name)),
            Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(
                'SHA-256  '+asset.digest,style:TextStyle(fontSize:tv?16:12,color:color.onSurfaceVariant))),
            if (received>0 || saving)
              LinearProgressIndicator(value:(received/asset.bytes).clamp(0.0,1.0).toDouble()),
            row(ready ? switch (asset.action) {
              PackageAction.android=>'打开系统安装器',PackageAction.setup=>'安装并退出',
              PackageAction.export=>'导出安装包',PackageAction.reveal=>'在文件夹中显示',
            } : saving ? (received==asset.bytes?'校验中…':'暂停下载') :
                received>0?'继续下载':'下载并校验',
              ready?Icons.check_circle_outline:Icons.download_outlined,
              ()=>ready?_open(asset):(historical || saving || received>0)?_download(asset):_source(asset),
              key:const ValueKey('release-download'),first:historical,transfer:true,
              value:opening?word('正在处理…'):ready?word('校验通过'):saving && received==asset.bytes?
                  word('暂停下载'):saving?(received*100/asset.bytes).toStringAsFixed(1)+'%':asset.size),
            if (ready && asset.action!=PackageAction.export &&
                (s.releases.storage.custom || s.releases.storage.systemPicker))
              row('保存更新包副本',Icons.save_alt,()=>_saveCopy(asset)),
            if ((ready || received>0) && !saving)
              row('其他下载方式',Icons.open_in_new,()=>_source(asset),value:word('GitHub 官方源')),
          ],
          const SizedBox(height:12),
          row('下载目录',Icons.folder_open_outlined,_folder,value:_downloadLabel(context,s.releases.storage)),
          if (!historical) ...[
            row('自动检查更新',Icons.update,()=>setState((){
              s.library.setPreference('enableAutoCheckUpdate',!auto);
            }),value:word(auto?'开':'关')),
            row('版本历史',AstraIcons.recent,()=>_versions(context,s,history:true)),
          ],
          row('在浏览器中查看发布页',Icons.open_in_new,()=>_visitRelease(context,s,page),value:'GitHub'),
          row('复制发布页地址',Icons.copy,() async {
            await Clipboard.setData(ClipboardData(text:page.toString()));
            if (context.mounted) notice(context,ClientWords.of(context,'已复制发布页地址'));
          }),
        ]))));
    return tv?_TvLayout(word(heading),body):Scaffold(
      appBar:AppBar(title:AstraText(heading)),body:SafeArea(child:body));
  }
}

Future<void> _readNotes(BuildContext context,Services s,PublishedRelease release) async {
  await Navigator.push(context,MaterialPageRoute<void>(
    builder:(_)=>_ReleaseReader(s,release)));
}

class _ReleaseReader extends StatefulWidget {
  const _ReleaseReader(this.s,this.record,{super.key,this.embedded=false});
  final bool embedded;
  final Services s;
  final PublishedRelease record;
  @override
  State<_ReleaseReader> createState()=>_ReleaseReaderState();
}
class _ReleaseReaderState extends State<_ReleaseReader> {
  final scroll=ScrollController();
  bool _files=false;
  @override
  void dispose() { scroll.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final entry=widget.record;
    final tv=widget.s.televisionLayout;
    final title=ClientWords.of(context,'更新说明')+'  '+entry.number.label;
    final note=entry.notes.isEmpty?'暂无说明':entry.notes;
    final notes=_ReleaseNotes(note,television:tv);
    final body=Scrollbar(controller:scroll,thumbVisibility:tv,child:SingleChildScrollView(
        controller:scroll,padding:const EdgeInsets.all(20),child:Center(child:ConstrainedBox(
          constraints:const BoxConstraints(maxWidth:900),child:tv?notes:SelectionArea(child:notes)))));
    if (!tv) {
      final link=IconButton(tooltip:ClientWords.of(context,'打开 GitHub 发布页'),icon:const Icon(Icons.open_in_new),
          onPressed:()=>_visitRelease(context,widget.s,entry.page));
      final contents=Column(children:[
        if(widget.embedded) Padding(padding:const EdgeInsets.fromLTRB(18,8,8,2),child:Row(children:[
          Expanded(child:Text(entry.number.label+'  '+entry.date,style:Theme.of(context).textTheme.titleMedium)),
          link,
        ])),
        if(entry.resources.isNotEmpty)
          Padding(padding:const EdgeInsets.fromLTRB(12,4,12,8),child:Wrap(spacing:10,runSpacing:4,children:[
            ChoiceChip(selected:!_files,label:const AstraText('更新说明'),onSelected:(_)=>setState(()=>_files=false)),
            ChoiceChip(selected:_files,label:const AstraText('下载文件'),onSelected:(_)=>setState(()=>_files=true)),
          ])),
        Expanded(child:entry.resources.isEmpty ? body : IndexedStack(index:_files?1:0,
            children:[body,_ReleaseFiles(widget.s,entry)])),
      ]);
      return widget.embedded ? contents : Scaffold(appBar:AppBar(title:Text(title),actions:[link]),
          body:SafeArea(child:contents));
    }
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
  // Rows in the two columns have different heights. Keep vertical
  // traversal local, with explicit Left/Right crossings by release ID.
  final _listPane = FocusScopeNode(debugLabel:'release list',
      directionalTraversalEdgeBehavior:TraversalEdgeBehavior.stop,
      traversalEdgeBehavior:TraversalEdgeBehavior.parentScope);
  final _detailPane = FocusScopeNode(debugLabel:'release details',
      directionalTraversalEdgeBehavior:TraversalEdgeBehavior.stop,
      traversalEdgeBehavior:TraversalEdgeBehavior.parentScope);
  @override
  void initState() {
    super.initState();
    unawaited(_load(false));
  }
  @override
  void dispose() {
    for (final node in choices.values) { node.dispose(); }
    filter.dispose(); listScroll.dispose();
    refresh.dispose(); detail.dispose();
    _listPane.dispose(); _detailPane.dispose();
    super.dispose();
  }
  Future<void> _load(bool force) async {
    if (loading) return;
    setState((){ loading=true; problem=null; });
    try {
      final list=await widget.s.releases.history(refresh:force);
      if (!mounted) return;
      items=list;
      final keys={for(final item in list) item.number.id};
      final obsolete=choices.keys.where((id)=>!keys.contains(id)).toList();
      if (obsolete.any((id)=>choices[id]?.hasFocus==true)) refresh.requestFocus();
      if (!keys.contains(selected)) selected=items.firstOrNull?.number.id;
      if (obsolete.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          for(final id in obsolete) {
            if (!items.any((r)=>r.number.id==id)) choices.remove(id)?.dispose();
          }
        });
      }
    } catch (e) {
      problem=_releaseProblem(e);
    } finally {
      if (mounted) setState(()=>loading=false);
    }
  }
  // Keep the release key and the list position independent of the selected
  // tab. Two builds can share the same marketing version.
  final filter=TextEditingController();
  final listScroll=ScrollController();
  String query='';
  void _filter(String value) {
    if (listScroll.hasClients) listScroll.jumpTo(0);
    setState(()=>query=value.trim().toLowerCase().replaceFirst(RegExp(r'^v(?=\d)'),''));
  }

  Widget _historyList(PublishedRelease? selectedRelease) {
    final s=widget.s;
    final results=query.isEmpty ? items : items.where((entry) =>
        entry.number.id.contains(query) || entry.date.contains(query) ||
        entry.notes.toLowerCase().contains(query) ||
        entry.resources.any((r)=>r.name.toLowerCase().contains(query))).toList();
    final current=results.contains(selectedRelease)?selectedRelease:results.firstOrNull;
    final padding=MediaQuery.paddingOf(context);
    final window=MediaQuery.sizeOf(context);
    Rect? fold;
    for (final feature in MediaQuery.displayFeaturesOf(context)) {
      if (feature.type!=ui.DisplayFeatureType.fold && feature.type!=ui.DisplayFeatureType.hinge) continue;
      final gap=feature.bounds.shift(Offset(-padding.left,0));
      if (gap.height>=window.height/2 && gap.left>=240 && window.width-padding.horizontal-gap.right>=300) {
        fold=gap;
        break;
      }
    }
    final divider=fold;
    final scale=MediaQuery.textScalerOf(context).scale(16);
    return Scaffold(appBar:AppBar(title:const AstraText('版本历史'),actions:[
      IconButton(onPressed:loading?null:()=>_load(true),tooltip:ClientWords.of(context,'刷新'),
          icon:Icon(loading?AstraIcons.refreshActive:AstraIcons.refresh)),
    ]),body:SafeArea(child:Column(children:[
      if (loading) const LinearProgressIndicator(),
      if (problem!=null) ListTile(title:Text(problem!,maxLines:2,overflow:TextOverflow.ellipsis),
          trailing:TextButton(onPressed:()=>_load(true),child:const AstraText('重试'))),
      Expanded(child:LayoutBuilder(builder:(ctx,box) {
        final split=current!=null && (divider!=null ||
            box.maxWidth>=840 && box.maxHeight>=400 && scale<=24);
        final index=Column(children:[
          Padding(padding:const EdgeInsets.fromLTRB(12,8,12,12),child:TextField(
              controller:filter,onChanged:_filter,maxLength:120,
              textInputAction:TextInputAction.search,decoration:InputDecoration(
                counterText:'',hintText:ClientWords.of(ctx,'搜索版本、日期或更新内容'),
                prefixIcon:const Icon(Icons.search),
                suffixIcon:query.isEmpty?null:IconButton(tooltip:ClientWords.of(ctx,'清空'),
                  onPressed:(){filter.clear();_filter('');},icon:const Icon(Icons.close)),
              ))),
          Expanded(child:results.isEmpty && !loading && problem==null
              ? const Center(child:AstraText('没有匹配的版本'))
              : ListView.builder(controller:listScroll,itemCount:results.length,
                padding:const EdgeInsets.symmetric(horizontal:10,vertical:4),itemBuilder:(ctx,index){
                  final item=results[index];
                  final excerpt=split?'':_ReleaseNotes.summary(item.notes);
                  return ListTile(key:ValueKey(item.number.id),selected:split && item==current,
                      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12)),
                      selectedTileColor:Theme.of(ctx).colorScheme.secondaryContainer,
                      title:Text(item.number.label),trailing:split?null:const Icon(Icons.chevron_right),
                      subtitle:Text([item.date,excerpt].where((v)=>v.isNotEmpty).join('\n'),
                          maxLines:3,overflow:TextOverflow.ellipsis),
                      onTap:() {
                        _select(item);
                        if (!split) unawaited(_readNotes(context,s,item));
                      });
                })),
        ]);
        if (!split && divider==null) return index;
        final width=divider?.left??(box.maxWidth*.32).clamp(265.0,330.0).toDouble();
        return Row(textDirection:TextDirection.ltr,children:[
          SizedBox(width:width,child:index),
          if (divider==null) const VerticalDivider(width:1)
          else SizedBox(width:divider.width),
          Expanded(child:current==null?const SizedBox.shrink():
              _ReleaseReader(s,current,embedded:true,key:ValueKey(current.number.id))),
        ]);
      })),
    ])));
  }

  Future<void> _compactDetail(PublishedRelease entry) async {
    _select(entry);
    final pick=await _packageMenu(context,widget.s,entry.number.label,entry.date,[
      ('更新说明',Icons.article_outlined),
      if (entry.resources.isNotEmpty) ('下载文件',Icons.download_outlined),
      ('打开 GitHub 发布页',Icons.open_in_new),
    ]);
    if (!mounted || pick==null || !items.contains(entry)) return;
    if (pick==0) {
      await _readNotes(context,widget.s,entry);
    } else if (pick==1 && entry.resources.isNotEmpty) {
      await Navigator.push(context,MaterialPageRoute<void>(
          builder:(_)=>_ReleaseFiles(widget.s,entry)));
    } else {
      await _visitRelease(context,widget.s,entry.page);
    }
  }

  void _select(PublishedRelease record,{bool move=false}) {
    setState(()=>selected=record.number.id);
    if (move) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && selected==record.number.id && ModalRoute.isCurrentOf(context)==true &&
            detail.context!=null) detail.requestFocus();
      });
    }
  }
  @override
  Widget build(BuildContext context) {
    final s=widget.s;
    final entry=items.where((item)=>item.number.id==selected).firstOrNull;
    if (!s.televisionLayout) return _historyList(entry);
    final textSize=MediaQuery.textScalerOf(context).scale(18);
    if (MediaQuery.sizeOf(context).width<textSize*36) {
      return _TvLayout(ClientWords.of(context,'版本历史'),ListView(children:[
        _TvRow(ClientWords.of(context,'刷新'),()=>_load(true),focus:refresh,
            firstInPane:true,autofocus:true,enabled:!loading),
        if (loading) const LinearProgressIndicator(),
        if (problem!=null) Text(problem!,style:const TextStyle(color:_tvSoft)),
        for (final record in items)
          _TvRow(record.number.label,()=>_compactDetail(record),value:record.date,
              key:ValueKey(record.number.id),selected:record==entry),
      ]));
    }
    final ink=Theme.of(context).colorScheme.onSurface;
    return _TvLayout(ClientWords.of(context,'版本历史'),Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if (loading) const LinearProgressIndicator(),
      if (problem!=null) Text(problem!,style:TextStyle(color:ink)),
      Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Expanded(flex:3,child:FocusScope(node:_listPane,onKeyEvent:(_,e) {
          if (e.logicalKey==LogicalKeyboardKey.arrowRight && e is KeyDownEvent && entry!=null) {
            final row=items.where((item)=>choices[item.number.id]?.hasFocus==true).firstOrNull;
            _select(row??entry,move:true);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },child:SingleChildScrollView(child:Column(children:[
          _TvRow(ClientWords.of(context,'刷新'),()=>_load(true),focus:refresh,autofocus:true,firstInPane:true,enabled:!loading),
          for (final record in items)
            _TvRow(record.number.label,()=>_select(record,move:true),
              key:ValueKey(record.number.id),selected:record==entry,focus:choices.putIfAbsent(record.number.id,()=>FocusNode())),
        ])))),
        const SizedBox(width:16),
        Expanded(flex:7,child:entry==null ? const SizedBox.shrink():
          FocusScope(node:_detailPane,onKeyEvent:(_,e){
            if (e.logicalKey==LogicalKeyboardKey.arrowLeft && e is KeyDownEvent) {
              (choices[entry.number.id]??refresh).requestFocus();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,
            children:[
              Padding(padding:const EdgeInsets.all(12),child:Text(entry.number.label+'   '+entry.date,
                style:TextStyle(color:ink,fontWeight:FontWeight.bold,fontSize:21))),
              Padding(padding:const EdgeInsets.all(12),child:Text(_ReleaseNotes.summary(entry.notes),
                maxLines:5,overflow:TextOverflow.ellipsis,style:TextStyle(color:ink,fontSize:17,height:1.4))),
              _TvRow(ClientWords.of(context,'更新说明'),()=>_readNotes(context,s,entry),focus:detail,firstInPane:true),
              if (entry.resources.isNotEmpty)
                _TvRow(ClientWords.of(context,'下载文件'),()=>Navigator.push(context,MaterialPageRoute<void>(
                  builder:(_)=>_ReleaseFiles(s,entry))),icon:Icons.download_outlined),
              _TvRow(ClientWords.of(context,'打开 GitHub 发布页'),()=>_visitRelease(context,s,entry.page)),
            ])))),
      ])),
    ]));
  }
}
