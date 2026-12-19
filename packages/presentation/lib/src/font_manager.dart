part of '../astra_presentation.dart';

class _FontManager extends StatefulWidget {
  const _FontManager(this.services,this.overlay,this.changed);
  final Services services;
  final bool overlay;
  final VoidCallback changed;
  @override State<_FontManager> createState()=>_FontManagerState();
}

enum _FontScope { all,ready,online }

class _FontManagerState extends State<_FontManager> {
  LocalFonts get fonts=>widget.services.fonts;
  bool get tv=>widget.services.televisionLayout;
  final search=TextEditingController();
  final scroll=ScrollController();
  late final catalog={for (final entry in fonts.catalogue) entry.key:entry};
  bool processing=false;
  String? latest,downloading;
  int received=0;
  String query='';
  _FontScope scope=_FontScope.all;
  String get _action=>widget.overlay?'设为弹幕字体':'设为应用字体';
  String _word(String key,{Map<String,Object> args=const {}})=>ClientWords.of(context,key,args:args);
  String? get selected=>fonts.selected(widget.overlay);

  @override void dispose() {
    if (downloading!=null) fonts.cancelInstall();
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _search(String text) {
    search.text=text;
    setState(()=>query=text.trim().toLowerCase());
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> _run(Future<void> Function() execute) async {
    if (processing || !mounted) return;
    setState(()=>processing=true);
    try {
      await execute();
    } catch (e) {
      if (mounted) notice(context,e is Failure?e.description:
        _word(downloading!=null?'字体下载未完成，请检查网络和剩余空间':'字体操作未完成，请检查文件及剩余空间'));
    } finally {
      widget.changed();
      if (mounted) setState(() { processing=false;downloading=null;received=0; });
    }
  }

  Future<void> _import()=>_run(() async {
    final result=await fonts.importFile();
    if (!mounted || result==null) return;
    latest=result.key;
    scope=_FontScope.ready;
    _search('');
    notice(context,_word(result.existing?'该字体已存在，可直接预览':'已导入，预览后可应用'));
  });

  Future<void> _link(FontListing info,bool license) async {
    try {
      if (await fonts.openFontLink(info.key,license:license)) return;
    } catch (_) { /* Preserve the address if the system has no browser. */ }
    if (!mounted) return;
    final uri=license?info.license:info.official;
    if (uri!=null) await _systemChoice(context,tv,info.label,[_word('关闭')],info:uri.toString());
  }

  Future<void> _download(FontListing item) async {
    final choice=await _systemChoice(context,tv,item.label,[
      _word('取消'),_word('下载到本机'),if (item.license!=null) _word('查看许可协议'),
      if (item.official!=null) _word('项目主页'),
    ],info:item.rights+' · '+_word('字体文件数 · {count}',args:{'count':item.count})+' · '+
        _bytes(item.bytes)+'\n'+_word('按需从 GitHub 下载。下载完成后可单独预览和选择字重。'));
    if (!mounted || choice==null || choice==0) return;
    if (choice!=1) { await _link(item,choice==2 && item.license!=null);return; }
    await _run(() async {
      setState(()=>downloading=item.key);
      await fonts.install(item.key,(n){
        if (mounted && downloading==item.key &&
            (n-received>=262144 || n==item.bytes)) setState(()=>received=n);
      });
      if (!mounted) return;
      latest=item.key;
      scope=_FontScope.ready;
      _search('');
      notice(context,_word('已下载「{name}」，尚未应用',args:{'name':item.label}));
    });
  }

  Future<void> _delete(String key,String label) async {
    final used=fonts.selected(false)==key || fonts.selected(true)==key;
    final count=catalog[key]?.count??1;
    final info=_word('仅移除 PureLive 内的字体文件（{count} 个），保留导入原件。',args:{'count':count})+
        (used?'\n'+_word('使用此字体的界面或弹幕将恢复系统默认字体。'):'');
    final title=_word('删除「{name}」？',args:{'name':label});
    final remove=_word('删除本机副本');
    final confirmed=tv
        ? await _systemChoice(context,true,title,[_word('取消'),remove],info:info,danger:1)==1
        : await _confirmRemoval(context,false,title,info,remove);
    if (confirmed && mounted) {
      await _run(()=>fonts.remove(key));
    }
  }

  Future<void> _preview(String key,String label,String? file) async {
    final family=await fonts.preview(key,file:file);
    if (!mounted) return;
    final apply=await showDialog<bool>(context:context,builder:(ctx) {
      final sample=Column(crossAxisAlignment:CrossAxisAlignment.start,
        mainAxisSize:MainAxisSize.min,children:[
          Text(file??ClientWords.of(ctx,'跟随界面字重'),style:tv?_tvMenuDetail(ctx):Theme.of(ctx).textTheme.bodySmall),
          const SizedBox(height:16),
          for (final (line,size,weight) in const [
            ('夏日海岸 · 海边的慢直播',22.0,FontWeight.w600),
            ('欢迎来到直播间，今晚一起听海。',17.0,FontWeight.w400),
            ('PureLive   19:30   1080P60',15.0,FontWeight.w500),
          ]) Padding(padding:const EdgeInsets.only(bottom:10),
            child:Text(ClientWords.of(ctx,line),style:TextStyle(fontFamily:family,fontSize:size,fontWeight:weight,height:1.5))),
        ]);
      if (tv) return Dialog(insetPadding:const EdgeInsets.all(18),backgroundColor:_tvPanel,
        child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:660),
          child:SingleChildScrollView(padding:const EdgeInsets.all(20),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
              Semantics(header:true,child:Text(label,style:_tvMenuHeading(ctx))),
              const SizedBox(height:10),sample,
              _TvRow('取消',()=>Navigator.pop(ctx,false),translate:true,autofocus:true,firstInPane:true),
              _TvRow(_action,()=>Navigator.pop(ctx,true),translate:true),
            ]))));
      return AlertDialog(scrollable:true,title:Text(label),content:sample,actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:AstraText(_action)),
        ]);
    });
    if (apply==true && mounted) await fonts.chooseFace(key,widget.overlay,file);
  }

  Future<void> _style(String key,String label)=>_run(() async {
    final available=await fonts.faces(key);
    if (!mounted || available.isEmpty) return;
    final active=fonts.pinned(key,widget.overlay);
    final index=available.indexWhere((e)=>e.file==active);
    final choice=await _systemChoice(context,tv,_word('选择字重 · {name}',args:{'name':label}),[
      _word('跟随界面字重'),
      for (final face in available)
        (face.weight>0?face.weight.toString()+' · ':'')+face.file,
    ],selected:index+1,info:_word('固定后，该用途只加载选中的字体文件。'));
    if (mounted && choice!=null) await _preview(key,label,choice==0?null:available[choice-1].file);
  });

  Future<void> _options(String key,String label) async {
    final listing=catalog[key];
    final face=fonts.pinned(key,widget.overlay);
    final options=[
      '预览并应用',if ((listing?.count??0)>1) '字重与样式',
      if (listing?.license!=null) '查看许可协议',
      if (widget.services.desktop!=null) '打开所在文件夹',
      '删除本机副本',
    ];
    final choice=await _systemChoice(context,tv,label,[for(final option in options) _word(option)],
      danger:options.length-1,info:face??(listing?.rights??_word('本地导入')));
    if (!mounted || choice==null) return;
    switch (options[choice]) {
      case '预览并应用': await _run(()=>_preview(key,label,face));
      case '字重与样式': await _style(key,label);
      case '查看许可协议': if (listing!=null) await _link(listing,true);
      case '打开所在文件夹':
        await _run(() async {
          if (!await fonts.revealFont(key) && mounted) notice(context,_word('系统未打开字体目录'));
        });
      case '删除本机副本': await _delete(key,label);
    }
  }

  Widget _row(String label,String state,VoidCallback run,{bool selected=false,bool first=false,
      IconData icon=Icons.font_download_outlined}) {
    if (tv) return _TvRow(label,run,enabled:!processing,autofocus:first,selected:selected,wrapTitle:true,
      value:state,leading:Icon(selected?Icons.check:icon,color:_tvInk));
    return ListTile(leading:Icon(icon),selected:selected,enabled:!processing,
      title:Text(label,maxLines:2,overflow:TextOverflow.ellipsis),subtitle:Text(state),
      trailing:Icon(selected?Icons.check:Icons.chevron_right),onTap:run);
  }

  @override
  Widget build(BuildContext context) {
    final all=fonts.choices,active=selected;
    bool matches(String key,String label)=>[key,label,catalog[key]?.rights??'']
        .join(' ').toLowerCase().contains(query);
    final ready=all.keys.where((key)=>matches(key,all[key]!)).toList();
    if (latest!=null && ready.remove(latest)) ready.insert(0,latest!);
    final online=catalog.values.where((v)=>!all.containsKey(v.key) && matches(v.key,v.label)).toList();
    final names=[if (scope!=_FontScope.online) ...ready,
      if (scope!=_FontScope.ready) ...online.map((v)=>v.key)];
    final job=catalog[downloading];
    const filters=['全部','已就绪','可下载'];
    final title=widget.overlay?'弹幕字体':'应用字体';
    if (tv && job!=null) {
      // While installing, cancellation is the only active action. Keep it
      // in the same scroll surface even if a long family name wraps.
      return PopScope(canPop:false,child:_systemPanel(context,true,ClientWords.of(context,title),[
        Text(job.label,style:_tvMenuText(context).copyWith(color:Theme.of(context).colorScheme.onSurface)),
        const SizedBox(height:10),
        LinearProgressIndicator(value:received/job.bytes),
        _TvRow('取消下载',fonts.cancelInstall,translate:true,autofocus:true,firstInPane:true,
            value:_bytes(received)+' / '+_bytes(job.bytes)),
      ]));
    }
    final body=Column(children:[
      if (job!=null) ...[
        LinearProgressIndicator(value:received/job.bytes),
        ListTile(title:Text(job.label),subtitle:Text(_bytes(received)+' / '+_bytes(job.bytes)),
          trailing:TextButton(autofocus:tv,onPressed:fonts.cancelInstall,child:const AstraText('取消下载'))),
      ] else if (processing) const LinearProgressIndicator(),
      Expanded(child:ListView.builder(controller:scroll,padding:const EdgeInsets.all(12),
        itemCount:1+names.length+(names.isEmpty?1:0),itemBuilder:(ctx,i){
          if (i==0) return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            if (tv) _TvRow('查找字体',() async {
              final value=await _TvEditor.of(widget.services).askFor(context,widget.services,
                _word('查找字体'),_word('名称或许可协议'),initial:search.text,limit:100);
              if (mounted && value!=null) _search(value);
            },autofocus:true,firstInPane:true,translate:true,
              value:query.isEmpty?ClientWords.of(ctx,'全部'):search.text.trim(),enabled:!processing)
            else TextField(controller:search,maxLength:100,onChanged:(text)=>setState(()=>query=text.trim().toLowerCase()),
              decoration:InputDecoration(prefixIcon:const Icon(AstraIcons.search),hintText:_word('搜索字体名称或许可协议'),
                counterText:'',suffixIcon:query.isEmpty?null:IconButton(tooltip:_word('清空搜索'),onPressed:()=>_search(''),
                  icon:const Icon(Icons.close)),border:const OutlineInputBorder())),
            const SizedBox(height:10),
            if (tv) _TvRow('筛选',() async {
              final picked=await _systemChoice(context,true,ClientWords.of(context,'筛选'),
                [for (final name in filters) ClientWords.of(context,name)],selected:scope.index);
              if (mounted && picked!=null) setState(()=>scope=_FontScope.values[picked]);
            },translate:true,value:ClientWords.of(ctx,filters[scope.index]),enabled:!processing)
            else Wrap(spacing:8,children:[for (final filter in _FontScope.values) ChoiceChip(
              label:AstraText(filters[filter.index]),selected:scope==filter,
              onSelected:(_)=>setState(()=>scope=filter))]),
            _row(_word('导入字体'),_word('TTF / OTF · 每份最多 64 MiB · 已导入 {count}/64',
              args:{'count':all.keys.where((v)=>!catalog.containsKey(v)).length}),
              _import,icon:Icons.file_open_outlined),
            _row(_word('系统默认'),_word(active==null?'正在使用':'恢复系统字体'),()=>_run(()=>fonts.apply(null,widget.overlay)),
              selected:active==null,icon:Icons.text_fields),
            const Divider(),
          ]);
          if (names.isEmpty) return const Padding(padding:EdgeInsets.all(18),child:AstraText('没有符合条件的字体'));
          final key=names[i-1],label=all[key];
          if (label!=null) return _row(label,[
            _word(key==active?'正在使用':'已就绪'),
            if (fonts.selected(!widget.overlay)==key) _word(widget.overlay?'应用使用中':'弹幕使用中'),
            if (fonts.pinned(key,widget.overlay) case final file?) file,
          ].join(' · '),()=>_options(key,label),selected:key==active);
          final item=catalog[key]!;
          return _row(item.label,_word('下载')+' · '+_bytes(item.bytes)+' · '+item.rights,
            ()=>_download(item),icon:Icons.download_outlined);
        })),
    ]);
    return PopScope(canPop:!processing,child:tv?_TvLayout(ClientWords.of(context,title),body):
      Scaffold(appBar:AppBar(title:AstraText(title)),body:SafeArea(child:body)));
  }
}
