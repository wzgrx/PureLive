part of '../astra_presentation.dart';

/// The history file list is intentionally separate from the current update
/// snapshot. Even a verified archive is a manual, clearly labelled download.
class _ReleaseFiles extends StatefulWidget {
  const _ReleaseFiles(this.s,this.record);
  final Services s;
  final PublishedRelease record;
  @override
  State<_ReleaseFiles> createState() => _ReleaseFilesState();
}

class _ReleaseFilesState extends State<_ReleaseFiles> {
  bool _selecting = false;

  Future<void> _select(ReleaseResource resource) async {
    if (_selecting) return;
    final s = widget.s, file = resource.verified;
    final record = widget.record;
    _selecting = true;
    try {
      final pick = await _packageMenu(context,s,'下载历史版本？',[
        record.number.label+'  ·  '+resource.uri.host+'/'+resource.uri.pathSegments.take(2).join('/'),
        resource.name,
        if (file!=null) file.size+'  ·  SHA-256\n'+file.digest,
        ClientWords.of(context,file==null
            ?'此文件只提供浏览器下载，应用不会安装。'
            :'历史版本仅保存文件，不会自动安装。'),
      ].join('\n\n'),[
        if (file!=null) ('下载并校验',Icons.download_outlined),
        ('在浏览器中下载',Icons.open_in_new),
        ('复制下载链接',Icons.copy),
      ]);
      if (!mounted || pick==null || !identical(record,widget.record) ||
          ModalRoute.isCurrentOf(context)!=true) return;
      if (file!=null && pick==0) {
        await Navigator.push(context,MaterialPageRoute<void>(
            builder:(_)=>_Versions(s,null,archive:record,requested:file)));
      } else if (pick==(file==null?0:1)) {
        await _visitRelease(context,s,resource.uri);
      } else {
        await Clipboard.setData(ClipboardData(text:resource.uri.toString()));
        if (mounted) notice(context,'已复制 GitHub 下载链接');
      }
    } catch (e) {
      if (mounted) notice(context,_releaseProblem(e));
    } finally {
      _selecting=false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry=widget.record, s=widget.s;
    final tv=s.televisionLayout;
    Widget row(ReleaseResource resource,int index) {
      final local=resource.verified;
      final label=ClientWords.of(context,local==null?'在浏览器中下载':'下载并校验');
      final detail=local==null ? label : label+' · '+local.size;
      if (tv) {
        return _TvRow(resource.name,()=>_select(resource),
            key:ValueKey(resource.uri),value:detail,firstInPane:index==0,
            autofocus:index==0,icon:local==null?Icons.open_in_new:Icons.download_outlined);
      }
      return ListTile(key:ValueKey(resource.uri),
          leading:Icon(local==null?Icons.open_in_new:Icons.download_outlined),
          title:Text(resource.name),subtitle:Text(detail),
          trailing:const Icon(Icons.chevron_right),onTap:()=>_select(resource));
    }
    final body=ListView(padding:EdgeInsets.symmetric(horizontal:tv?6:12,vertical:8),children:[
      for (final (i,resource) in entry.resources.indexed) row(resource,i),
      if (tv)
        _TvRow(ClientWords.of(context,'打开 GitHub 发布页'),()=>_visitRelease(context,s,entry.page),
            autofocus:entry.resources.isEmpty,icon:Icons.open_in_new)
      else
        ListTile(title:const AstraText('打开 GitHub 发布页'),leading:const Icon(Icons.open_in_new),
            onTap:()=>_visitRelease(context,s,entry.page)),
    ]);
    return tv ? _TvLayout(ClientWords.of(context,'下载文件')+' · '+entry.number.label,body) : body;
  }
}

/// A modal must focus an actionable row, not just its enclosing scroll view.
/// On a remote, left and right also work for the two folder options.
class _TvPackageActions extends StatefulWidget {
  const _TvPackageActions(this.actions,this.preferred);
  final List<(String,IconData)> actions;
  final int preferred;
  @override
  State<_TvPackageActions> createState()=>_TvPackageActionsState();
}

class _TvPackageActionsState extends State<_TvPackageActions> {
  bool _answered=false;
  late final nodes=List.generate(widget.actions.length,(i)=>FocusNode(debugLabel:'package action '+i.toString()));
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.isCurrentOf(context)!=true || nodes.isEmpty ||
          nodes.any((node)=>node.hasFocus)) return;
      final route=ModalRoute.of(context);
      final focus=FocusManager.instance.primaryFocus;
      final other=focus?.context;
      if(focus is! FocusScopeNode && other!=null && other.mounted && ModalRoute.of(other)==route) return;
      nodes[widget.preferred].requestFocus();
    });
  }
  @override
  void dispose() {
    for (final node in nodes) {node.dispose();}
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => Focus(canRequestFocus:false,skipTraversal:true,
      onKeyEvent:(_,event) {
        final key=event.logicalKey;
        if (event is KeyUpEvent || nodes.length!=2 ||
            (key!=LogicalKeyboardKey.arrowLeft && key!=LogicalKeyboardKey.arrowRight)) {
          return KeyEventResult.ignored;
        }
        if (event is KeyDownEvent) nodes[key==LogicalKeyboardKey.arrowLeft?0:1].requestFocus();
        return KeyEventResult.handled;
      },
      child:Column(mainAxisSize:MainAxisSize.min,children:[
        for (final (i,entry) in widget.actions.indexed)
          _TvRow(entry.$1,(){
            if(_answered || !mounted || ModalRoute.isCurrentOf(context)!=true) return;
            _answered=true;
            Navigator.pop(context,i);
          },icon:entry.$2,translate:true,wrapTitle:true,
              focus:nodes[i],autofocus:i==widget.preferred,firstInPane:i==0),
      ]));
}
