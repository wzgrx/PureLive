part of '../astra_presentation.dart';

Future<void> _exportFollows(BuildContext context,Services s) async {
  final rows=s.library.favorites;
  if(!rows.any((r)=>RelatedChange.supports(r.id))) { notice(context,'暂无可导出的关注');return; }
  await Navigator.push<bool>(context,MaterialPageRoute<bool>(builder:(_)=>
      _BatchPage(s,rows,false,null,exporting:true)));
}

Future<bool> _organize(BuildContext context,Services s,{List<Room>? rooms,bool remove=false,
    Set<String>? selected}) async {
  var candidates=rooms;
  var deleting=remove;
  if(!remove && (s.televisionLayout || rooms!=null)) {
    final options=[
      if(rooms!=null) '关注本页房间',
      if(rooms!=null && rooms.any((v)=>s.library.follows(v.id))) '取消关注本页房间',
      '导入关注',
      if(s.library.favorites.isNotEmpty) ...['批量取消关注','导出关注'],
    ];
    final action=await _systemChoice(context,s.televisionLayout,'批量管理关注',options,
        info:'本页操作只使用打开菜单时已经加载的结果。导入和导出均可逐项选择。');
    if(!context.mounted || action==null) return false;
    switch(options[action]) {
      case '导出关注':
        await _exportFollows(context,s);
        return false;
      case '导入关注': candidates=null; selected=null;
      case '取消关注本页房间': deleting=true;
      case '批量取消关注': deleting=true; candidates=s.library.favorites; selected=null;
    }
  }
  return await Navigator.push<bool>(context,MaterialPageRoute<bool>(builder:(_)=>
      _BatchPage(s,candidates,deleting,selected)))==true;
}

enum _BatchOrder {
  original('原始顺序'),platform('按平台'),name('按主播名称'),title('按房间标题'),live('在播优先');
  const _BatchOrder(this.label);
  final String label;
}

class _BatchPage extends StatefulWidget {
  const _BatchPage(this.s,this.rooms,this.remove,this.selected,{this.exporting=false});
  final bool exporting;
  final Services s;
  final List<Room>? rooms;
  final bool remove;
  final Set<String>? selected;
  @override
  State<_BatchPage> createState()=>_BatchPageState();
}

class _BatchPageState extends State<_BatchPage> {
  Services get s=>widget.s;
  bool get tv=>s.televisionLayout;
  late final importer=FollowImport(s.catalog,s.library,s.extractLinks);
  late final sites={for (final source in s.catalog.all)
    if(source is StatusSource && !const ['direct','replay','iptv'].contains(source.id))
      source.id:source.title};
  final raw=TextEditingController();
  final filter=TextEditingController();
  final picks=<RoomId>{};
  late final labels=s.library is FollowNotes ?
      (s.library as FollowNotes).loadFollowNotes().labels:const <String,List<String>>{};
  List<Room>? rooms;
  String? source;
  ImportProgress? progress;
  bool busy=false,writing=false;
  int revision=0;
  String? warning;
  int present=0;

  @override
  void initState(){
    super.initState();
    if (widget.rooms!=null) _set(widget.rooms!);
  }
  void _set(List<Room> items) {
    final unique=<RoomId,Room>{};
    present=0;
    for(final item in items) {
      if (unique.containsKey(item.id)) continue;
      if(widget.exporting ? !RelatedChange.supports(item.id) : s.library.follows(item.id)!=widget.remove) {
        present++;continue;
      }
      unique[item.id]=item;
    }
    rooms=unique.values.toList();
    filter.clear();
    picks.clear();
    if (widget.selected!=null) {
      picks.addAll(unique.keys.where((id)=>widget.selected!.contains(id.key)));
    } else if(widget.rooms==null && !widget.remove) {
      picks.addAll(unique.keys);
    }
  }

  @override
  void dispose() {
    revision++;
    importer.cancel();
    filter.dispose();
    raw.dispose();
    super.dispose();
  }
  Future<void> _load() async {
    if (busy) return;
    setState((){busy=true;warning=null;});
    try {
      final input=await s.readFollowFile();
      if (input!=null && mounted) raw.text=input;
    } catch (_) {
      if (mounted) setState(()=>warning='请选择 4 MiB 以内的 UTF-8 文本或 JSON 文件');
    } finally {
      if (mounted) setState(()=>busy=false);
    }
  }
  Future<void> _preview() async {
    if(busy) return;
    if(raw.text.trim().isEmpty) {setState(()=>warning='请粘贴内容或选择文件');return;}
    if(draft!=null && previousRaw==raw.text && previousSite==source) {
      setState(() { rooms=draft; progress=previousStats; skippedRows=previousSkips; warning=null; draft=null; });
      return;
    }
    final stamp=++revision;
    skippedRows=const [];
    final input=raw.text;
    final site=source;
    setState((){busy=true;warning=null;progress=null;});
    try {
      final list=await importer.preview(input,site:site,update:(value){
        if (mounted && stamp==revision) setState(()=>progress=value);
      });
      if (!mounted || stamp!=revision) return;
      skippedRows=importer.skippedRows;
      if (list.isEmpty) {
        warning='没有可新增的房间。请检查平台、房号和链接，或稍后重试。';
      } else {
        final revisiting=draft!=null;
        final kept=picks.toSet();
        _set(list);
        if(revisiting) picks.retainAll(kept);
        previousRaw=input;
        previousSite=site;
        review=false;
        draft=null;
      }
    } catch (e) {
      if (mounted && stamp==revision) warning=e is Failure?e.description:
          '内容格式有误，或超过 5,000 条记录。请检查文本或拆分文件。';
    } finally {
      if (mounted && stamp==revision) setState(()=>busy=false);
    }
  }
  void _cancel(){
    revision++;
    importer.cancel();
    setState((){busy=false;warning='已取消，关注列表保持原样';});
  }

  Future<void> _commit() async {
    if (picks.isEmpty || rooms==null || writing) return;
    final snapshot=_sorted().where((r)=>picks.contains(r.id)).toList();
    if(widget.exporting) { await _saveFile(snapshot); return; }
    final verb=widget.remove?'取消关注':'关注';
    final answer=await _systemChoice(context,tv,'$verb '+snapshot.length.toString()+' 个房间？',
      ['返回检查','确定$verb',if(!widget.remove && s.library is TagLibrary) '关注并设置标签'],info:widget.remove?'按已勾选的房间移除，保留观看历史、标签和备注。':
        '只写入勾选的房间，保留已有关注和排序。');
    if(!mounted || answer==null || answer==0) return;
    if(answer==2) {
      final applied=await _assignTags(context,s,{for(final room in snapshot) room.id.key},
          remove:false,follow:snapshot);
      if(mounted && applied) {
        notice(context,'已保存所选关注和标签');
        Navigator.pop(context,true);
      }
      return;
    }
    setState(()=>writing=true);
    try {
      final changed=(s.library as FollowWriter).writeFollowing(snapshot,remove:widget.remove);
      if (!mounted) return;
      notice(context,'已$verb $changed 个房间');
      Navigator.pop(context,true);
    } catch (_) {
      if (mounted) setState((){writing=false;warning='保存失败，已回滚这次操作';});
    }
  }

  _BatchOrder order=_BatchOrder.original;
  bool review=false;
  List<Room>? draft;
  String? previousRaw,previousSite;
  ImportProgress? previousStats;
  List<SkippedFollow> skippedRows=const [],previousSkips=const [];

  Future<void> _skipped() async {
    final items=skippedRows;
    await _roomSheet<void>(context,ColoredBox(color:tv?_tvPanel:Theme.of(context).colorScheme.surface,
      child:ListView.builder(padding:const EdgeInsets.all(14),itemCount:items.length+1,itemBuilder:(ctx,i) {
        if(i==0) return _systemLine(tv,'跳过 '+items.length.toString()+' 项',()=>Navigator.pop(ctx),
            first:true,icon:Icons.close,value:'仅列出序号、平台、房号和原因');
        final row=items[i-1],id=items[i-1].id;
        final label=[
          '第 '+(row.position~/16+1).toString()+' 项',
          if(row.position%16>0) '第 '+(row.position%16+1).toString()+' 个链接',
          if(id!=null && RelatedChange.supports(id)) (sites[id.source]??id.source)+' · '+id.value,
        ].join(' · ');
        return tv?_TvRow(label,()=>_systemChoice(ctx,true,label,['返回'],info:row.reason),value:row.reason):
            ListTile(title:Text(label),subtitle:Text(row.reason));
      })),label:'关闭跳过明细',width:540,videoEnd:0);
  }

  List<Room> _sorted() {
    final entries=List.of(rooms??const <Room>[]);
    if(order==_BatchOrder.original) return entries;
    final index={for(final (i,r) in entries.indexed) r.id:i};
    String field(Room item)=>switch(order) {
      _BatchOrder.name=>item.name.toLowerCase(),
      _BatchOrder.title=>item.title.toLowerCase(),
      _BatchOrder.platform=>sites[item.id.source]??item.id.source,
      _BatchOrder.live=>item.status==Broadcast.live?'0':'1',
      _BatchOrder.original=>'',
    };
    return entries..sort((a,b) {
      final rank=field(a).compareTo(field(b));
      return rank!=0?rank:index[a.id]!.compareTo(index[b.id]!);
    });
  }

  Future<void> _sort() async {
    final n=await _systemChoice(context,tv,'直播间排序',[for(final option in _BatchOrder.values) option.label],
        selected:order.index,info:'按当前顺序保存勾选项，已有关注的顺序保持不变。');
    if(n!=null && mounted) setState(()=>order=_BatchOrder.values[n]);
  }

  void _backToInput() {
    if(widget.rooms!=null || rooms==null || writing) return;
    setState(() {
      draft=rooms;
      previousStats=progress;
      previousSkips=skippedRows;
      skippedRows=const [];
      rooms=null;
      progress=null;
      warning=null;
    });
  }

  Future<void> _receive() async {
    if(busy) return;
    try {
      final text=await s.receiveText(context);
      if(!mounted || text==null || text.trim().isEmpty) return;
      raw.text=text;
      setState(()=>warning=null);
    } catch (_) { if(mounted) setState(()=>warning='未收到手机输入，请重新连接'); }
  }

  Future<void> _saveFile(List<Room> chosen) async {
    if(chosen.isEmpty || writing) return;
    final options=['取消','保存 JSON 文件',if(tv)'用手机扫码下载'];
    final choice=await _systemChoice(context,tv,'导出 '+chosen.length.toString()+' 个房间？',options,
        info:'文件只包含平台、房间号、主播名和房间标题。导出不会修改当前关注。');
    if(!mounted || choice==null || choice==0) return;
    setState(() { writing=true; warning=null; });
    try {
      final text=await FollowImport.exportSelection(chosen);
      if(!mounted || ModalRoute.of(context)?.isCurrent!=true) return;
      if(choice==1) {
        final saved=await s.saveFollowFile(text);
        if(mounted && saved) notice(context,'已保存所选关注');
        return;
      }
      final ticket=await s.reportQr(text,favorites:true);
      try {
        if(!mounted || ModalRoute.of(context)?.isCurrent!=true ||
            WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return;
        await showDialog<void>(context:context,builder:(_)=>
            _LogTicket(ticket.image,'手机扫码下载关注文件',ticket.stop,download:true));
      } finally { ticket.stop(); }
    } on FormatException catch(e) {
      if(mounted) setState(()=>warning=e.message);
    } catch (_) {
      if(mounted) setState(()=>warning=choice==1?'文件未保存，请检查目录或换一个位置':'请连接同一局域网，或保存到本地文件');
    } finally {
      if(mounted) setState(()=>writing=false);
    }
  }

  Widget _results(String title,List<Widget> banner) {
    final term=filter.text.trim().toLowerCase();
    final entries=_sorted();
    final matches=entries.where((r)=>review?picks.contains(r.id):term.isEmpty ||
        [r.name,r.title,r.id.value,sites[r.id.source]??r.id.source,...?labels[r.id.key]]
            .any((v)=>v.toLowerCase().contains(term))).toList();
    final visible=matches.map((r)=>r.id).toSet();
    final hidden=picks.where((id)=>!visible.contains(id)).length;
    final canSave=!writing && picks.isNotEmpty;
    final action=widget.exporting?'导出':title;
    void edit(VoidCallback change) {
      if(writing) return;
      setState(() { change(); if(picks.isEmpty) review=false; });
    }
    Future<void> search() async {
      final text=await _TvEditor.of(s).askFor(context,s,'筛选房间','主播、标题、房号、平台或标签',initial:filter.text);
      if(text!=null && mounted) edit(() { filter.text=text; review=false; });
    }
    final input=Row(children:[
      Expanded(child:tv?ColoredBox(color:_tvPanel,child:_TvRow(
          term.isEmpty?'筛选房间':filter.text,search,autofocus:true,icon:Icons.search)):
          TextField(controller:filter,onChanged:(_)=>edit(()=>review=false),
            decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'主播、标题、房号、平台或标签',
              suffixIcon:term.isEmpty?null:IconButton(tooltip:'清除筛选',onPressed:()=>edit(() {
                filter.clear(); review=false;
              }),icon:const Icon(Icons.clear))))),
      IconButton(tooltip:'排序 · '+order.label,onPressed:writing?null:_sort,icon:const Icon(Icons.sort)),
    ]);
    final header=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      ...banner,
      if(present>0) _note(widget.exporting?'已跳过 '+present.toString()+' 项临时或不支持的房间':
          widget.remove?'已排除 '+present.toString()+' 个未关注房间':'已排除 '+present.toString()+' 个已关注房间'),
      if(!review && hidden>0) _note('另有 '+hidden.toString()+' 间已选房间不在当前筛选范围内。'),
      if(review) _note('正在查看全部勾选项'),
      Wrap(spacing:6,children:[
        if(!review) ...[
          TextButton(onPressed:()=>edit(()=>picks.addAll(visible)),child:Text('全选当前 '+matches.length.toString()+' 项')),
          TextButton(onPressed:()=>edit(()=>picks.removeAll(visible)),child:const Text('取消当前选择')),
          TextButton(onPressed:()=>edit(() {
            for(final id in visible) {if(!picks.add(id)) picks.remove(id);}
          }),child:const Text('反选当前')),
          if(term.isNotEmpty) TextButton(onPressed:()=>edit(() {
            picks..clear()..addAll(visible);
          }),child:const Text('仅选筛选结果')),
        ],
        TextButton(onPressed:()=>edit(picks.clear),child:const Text('全部清除')),
      ]),
      if(matches.isEmpty) _note('没有可选择的房间'),
    ]);
    return LayoutBuilder(builder:(ctx,bounds) {
      final footer=Wrap(alignment:WrapAlignment.end,spacing:6,children:[
        TextButton(onPressed:canSave?()=>edit(()=>review=!review):null,
            child:Text(review?'返回筛选':'查看已选')),
        FilledButton(onPressed:canSave?_commit:null,
            child:Text(action+' · '+picks.length.toString()+' 间')),
      ]);
      final list=ListView.builder(itemCount:matches.length+1,
          itemBuilder:(ctx,i) {
            if(i==0) return header;
            final room=matches[i-1];
            final name=room.name.isEmpty?room.title:room.name;
            final info=_profileLabel(s,room)+(room.title.isNotEmpty?' · '+room.title:'');
            if(tv) return ColoredBox(color:_tvPanel,child:_TvRow(name,
                ()=>edit(()=>_toggleId(room.id)),leading:_ProfileMark(s,room),
                value:info,selected:picks.contains(room.id),
                icon:picks.contains(room.id)?Icons.check_circle:Icons.radio_button_unchecked));
            return CheckboxListTile(value:picks.contains(room.id),
              secondary:_ProfileMark(s,room),
              title:Text(name,maxLines:1,overflow:TextOverflow.ellipsis),
              subtitle:Text(info,maxLines:2,overflow:TextOverflow.ellipsis),
              onChanged:writing?null:(_)=>edit(()=>_toggleId(room.id)));
          });
      // A keyboard-induced resize must never reparent the focused editor.
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        ConstrainedBox(constraints:BoxConstraints(maxHeight:bounds.maxHeight*.38),
            child:SingleChildScrollView(child:input)),
        Expanded(child:list),
        ConstrainedBox(constraints:BoxConstraints(maxHeight:bounds.maxHeight*.30),
            child:SingleChildScrollView(padding:const EdgeInsets.symmetric(vertical:6),child:footer)),
      ]);
    });
  }

  void _toggleId(RoomId id) { if(!picks.add(id)) picks.remove(id); }

  Widget _note(String text)=>Padding(padding:const EdgeInsets.symmetric(vertical:8),
    child:Semantics(liveRegion:true,child:Text(text)));
  @override
  Widget build(BuildContext context) {
    final value=progress;
    final title=widget.exporting?'导出关注列表':widget.remove?'批量取消关注':'批量关注';
    final banner=[
      if (value!=null) _note('已处理 '+value.seen.toString()+' / '+value.total.toString()+
          '  ·  已关注 '+value.existing.toString()+'  ·  重复 '+value.duplicate.toString()+
          '  ·  未识别或失败 '+value.failed.toString()),
      if(skippedRows.isNotEmpty) Align(alignment:AlignmentDirectional.centerStart,
        child:TextButton.icon(onPressed:_skipped,icon:const Icon(Icons.info_outline),
            label:Text('查看跳过明细 · '+skippedRows.length.toString()))),
      if (warning!=null) _note(warning!),
    ];
    final revisiting=rooms!=null && widget.rooms==null;
    return PopScope<bool>(canPop:!revisiting && !writing && !busy,
      onPopInvokedWithResult:(done,_) {
        if(done || writing) return;
        if(busy) { if(progress!=null) _cancel(); return; }
        _backToInput();
      },child:Scaffold(appBar:AppBar(title:Text(title),actions:[
      if(rooms!=null && widget.rooms==null)
        TextButton(onPressed:writing?null:_backToInput,
          child:const Text('编辑来源')),
    ]),body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:860),
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:
        rooms==null?ListView(children:[
          const Text('逐行粘贴直播间链接、PureLive 分享码，或使用“平台:房号”。仅有房号时请先选平台。预览会向对应平台核对状态，不会打开播放器。'),
          ListTile(autofocus:tv,contentPadding:EdgeInsets.zero,
            title:const Text('裸房号所属平台'),subtitle:Text(sites[source]??'未指定'),
            trailing:const Icon(Icons.expand_more),onTap:busy?null:() async {
              final selected=await _systemChoice(context,tv,'选择平台',['未指定',...sites.values]);
              if (selected!=null && mounted) setState(()=>source=selected==0?null:sites.keys.elementAt(selected-1));
            }),
          TextField(controller:raw,enabled:!busy,minLines:4,maxLines:9,autocorrect:false,enableSuggestions:false,
            decoration:const InputDecoration(hintText:'粘贴链接、房号或 JSON',border:OutlineInputBorder())),
          const SizedBox(height:14),
          Wrap(spacing:12,runSpacing:8,children:[
            if(tv) OutlinedButton.icon(onPressed:busy?null:_receive,icon:const Icon(Icons.qr_code),
                label:const Text('手机输入')),
            OutlinedButton.icon(onPressed:busy?null:_load,icon:const Icon(Icons.file_open),label:const AstraText('选择文件')),
            if (busy && progress!=null)
              FilledButton(onPressed:_cancel,child:const Text('取消解析'))
            else FilledButton(onPressed:busy?null:_preview,child:Text(draft==null?'解析并预览':'下一步 · 返回预览')),
          ]),
          if (busy) Padding(padding:const EdgeInsets.only(top:12),
            child:LinearProgressIndicator(value:value==null || value.total==0?null:value.seen/value.total)),
          ...banner,
        ]):_results(title,banner)))))));
  }
}
