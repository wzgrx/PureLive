part of '../astra_presentation.dart';

List<Room>? _readBatchFollows(BuildContext context,Services s) {
  try {
    return s.library.favorites;
  } catch (_) {
    notice(context,ClientWords.of(context,'读取本机记录失败，请重试'));
    return null;
  }
}

Future<void> _exportFollows(BuildContext context,Services s) async {
  final rows=_readBatchFollows(context,s);
  if (rows==null) return;
  if(!rows.any((r)=>FollowImport.exportable(r.id))) { notice(context,'暂无可导出的关注');return; }
  await Navigator.push<bool>(context,MaterialPageRoute<bool>(builder:(_)=>
      _BatchPage(s,rows,false,null,exporting:true)));
}

Future<bool> _organize(BuildContext context,Services s,{List<Room>? rooms,bool remove=false,
    Set<String>? selected}) async {
  var candidates=rooms;
  var deleting=remove;
  if(!remove && (s.televisionLayout || rooms!=null)) {
    final saved=_readBatchFollows(context,s);
    if (saved==null) return false;
    final options=[
      if(rooms!=null) '关注本页房间',
      if(rooms!=null && rooms.any(RoomQueue.eligible)) '批量加入轮播列表',
      if(rooms!=null && rooms.any((r)=>RoomQueue.eligible(r)||s.agenda.supports(r))) '为本页房间安排观看',
      if(rooms!=null && rooms.any((v)=>FollowIdentity.followed(s.library,v))) '取消关注本页房间',
      '导入关注',
      if(saved.isNotEmpty) ...['批量取消关注','导出关注'],
    ];
    final action=await _systemChoice(context,s.televisionLayout,ClientWords.of(context,'批量管理关注'),options,
        info:'本页操作只使用打开菜单时已经加载的结果。导入和导出均可逐项选择。');
    if(!context.mounted || action==null) return false;
    switch(options[action]) {
      case '批量加入轮播列表':
        await _addQueueRooms(context,s,current:rooms!,startCurrent:true);
        return false;
      case '为本页房间安排观看':
        await _scheduleSelection(context,s,rooms!,selected:selected);
        return false;
      case '导出关注':
        await _exportFollows(context,s);
        return false;
      case '导入关注': candidates=null; selected=null;
      case '取消关注本页房间': deleting=true;
      case '批量取消关注': deleting=true; candidates=saved; selected=null;
    }
  }
  return await Navigator.push<bool>(context,
      _batchDestination(s,rooms:candidates,remove:deleting,selected:selected))==true;
}

MaterialPageRoute<bool> _batchDestination(Services s,{List<Room>? rooms,
    bool remove=false,Set<String>? selected})=>MaterialPageRoute<bool>(
  settings:const RouteSettings(name:'/follow_batch'),
  builder:(_)=>_BatchPage(s,rooms,remove,selected));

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
  final prefix=TextEditingController();
  // A selected backup may contain unrelated personal sections. Never put
  // its contents in the editable field or expose them to the input method.
  String? _document;
  String get _input=>_document??raw.text;
  final filter=TextEditingController();
  final picks=<RoomId>{};
  late final labels=_readLabels();
  Map<String,List<String>> _readLabels() {
    try {
      if (s.library is FollowNotes) return (s.library as FollowNotes).loadFollowNotes().labels;
    } catch (_) {
      // Filtering by label is optional; don't surface storage details.
    }
    return const {};
  }
  List<Room>? rooms;
  String? source;
  ImportProgress? progress;
  bool busy=false,writing=false,loading=false;
  int revision=0;
  String? warning;
  bool wrongFile=false;
  int present=0;

  @override
  void initState(){
    super.initState();
    if (widget.rooms!=null) _set(widget.rooms!);
  }
  void _set(List<Room> items) {
    final unique=<RoomId,Room>{};
    final preselected=<RoomId>{};
    final saved=widget.remove && items.any((r)=>const {'xiaohongshu','youtube'}.contains(r.id.source))
        ?{for (final item in s.library.favorites) item.id:item}:const <RoomId,Room>{};
    present=0;
    for(final item in items) {
      final key=widget.exporting?item.id:FollowIdentity.followKey(s.library,item);
      if (widget.selected?.contains(item.id.key)==true || widget.selected?.contains(key.key)==true) {
        preselected.add(key);
      }
      if (unique.containsKey(key)) continue;
      if(widget.exporting ? !FollowImport.exportable(key) : s.library.follows(key)!=widget.remove) {
        present++;continue;
      }
      final target=FollowIdentity.target(s.library,item,key,saved:saved);
      if (target!=null) unique[key]=target;
    }
    rooms=unique.values.toList();
    filter.clear();
    picks.clear();
    if (widget.selected!=null) {
      picks.addAll(unique.keys.where(preselected.contains));
    } else if(widget.rooms==null && !widget.remove) {
      picks.addAll(unique.keys);
    }
  }

  @override
  void dispose() {
    revision++;
    importer.cancel();
    filter.dispose();
    prefix.dispose();
    raw.dispose();
    super.dispose();
  }
  void _edited() {
    revision++;
    warning=null;
    wrongFile=false;
    progress=null;
    skippedRows=const [];
  }

  Future<void> _load() async {
    if (busy || loading) return;
    final stamp=++revision;
    final before=raw.text;
    setState((){loading=true;warning=null;});
    try {
      final input=await s.readFollowFile();
      if (input==null || !mounted || busy || rooms!=null) return;
      if (stamp!=revision || before!=raw.text) {
        if (progress==null) warning='所选文件和输入内容已变化，请重新选择';
        return;
      }
      _document=input;
      _edited();
    } catch (e) {
      if (mounted && stamp==revision) setState((){
        wrongFile=true;
        warning=e is Failure?e.description:'文件读取失败。请重新选择 4 MiB 以内的 UTF-8 文本或关注 JSON 文件。';
      });
    } finally {
      if (mounted) setState(()=>loading=false);
    }
  }

  void _showPreview(List<Room> list,{bool restoring=false}) {
    final unchecked={for (final room in rooms??draft??const <Room>[])
      if (!picks.contains(room.id)) room.id};
    final selected=picks.toSet();
    final revisiting=draft!=null;
    progress=importer.progress;
    skippedRows=importer.skippedRows;
    _set(list);
    if (restoring) {
      picks.removeAll(unchecked);
    } else if (revisiting) {
      picks.retainAll(selected);
    }
    if (rooms!.isEmpty) {
      rooms=null;
      warning='没有可新增的房间。请检查平台、房号和链接，或稍后重试。';
    } else {
      warning=null;
    }
    previousRaw=_input;
    previousSite=source;
    previousPrefix=prefix.text;
    review=false;
    draft=null;
  }

  Future<void> _preview() async {
    if(busy || loading) return;
    if(_input.trim().isEmpty) {setState(()=>warning='请粘贴内容或选择文件');return;}
    final stamp=++revision;
    if(draft!=null && previousRaw==_input && previousSite==source && previousPrefix==prefix.text) {
      setState(()=>_showPreview(importer.review(),restoring:true));
      return;
    }
    skippedRows=const [];
    final input=_input;
    final site=source;
    setState((){busy=true;warning=null;progress=null;});
    try {
      final list=await importer.preview(input,site:site,prefix:prefix.text,update:(value){
        if (mounted && stamp==revision) setState(()=>progress=value);
      });
      if (!mounted || stamp!=revision) return;
      _showPreview(list);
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
    setState((){busy=false;progress=null;warning='已取消，关注列表保持原样';});
  }

  Future<void> _commit() async {
    if (picks.isEmpty || rooms==null || writing || ModalRoute.of(context)?.isCurrent!=true) return;
    setState(()=>writing=true);
    try {
      await _confirmSelection();
    } finally {
      if (mounted) setState(()=>writing=false);
    }
  }

  Future<void> _confirmSelection() async {
    final snapshot=_sorted().where((r)=>picks.contains(r.id)).toList();
    if(widget.exporting) { await _saveFile(snapshot); return; }
    final verb=widget.remove?'取消关注':'关注';
    final answer=await _systemChoice(context,tv,'$verb '+snapshot.length.toString()+' 个房间？',
      ['返回检查','确定$verb',if(!widget.remove && s.library is TagLibrary) '关注并设置标签'],info:widget.remove?'按已勾选的房间移除，保留观看历史、标签和备注。':
        '只写入勾选的房间，保留已有关注和排序。');
    if(!mounted || answer==null || answer==0 || ModalRoute.of(context)?.isCurrent!=true) return;
    if (snapshot.any((r)=>FollowIdentity.followKey(s.library,r)!=r.id ||
        s.library.follows(r.id)!=widget.remove)) {
      setState(()=>_showCurrentSelection());
      notice(context,ClientWords.of(context,'记录已变化，请重新确认'));
      return;
    }
    if(answer==2) {
      final applied=await _assignTags(context,s,{for(final room in snapshot) room.id.key},
          remove:false,follow:snapshot);
      if(mounted && applied && ModalRoute.of(context)?.isCurrent==true) {
        notice(context,'已保存所选关注和标签');
        Navigator.pop(context,true);
      }
      return;
    }
    final int changed;
    try {
      changed=(s.library as FollowWriter).writeFollowing(snapshot,remove:widget.remove,requireAll:true);
    } on FollowSelectionChanged {
      if (!mounted) return;
      setState(()=>_showCurrentSelection());
      notice(context,ClientWords.of(context,'记录已变化，请重新确认'));
      return;
    } catch (_) {
      if (mounted) setState(()=>warning='保存失败，已回滚这次操作');
      return;
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent!=true) return;
    notice(context,'已$verb $changed 个房间');
    Navigator.pop(context,true);
  }

  _BatchOrder order=_BatchOrder.original;
  bool review=false;
  List<Room>? draft;
  String? previousRaw,previousSite,previousPrefix;
  List<SkippedFollow> skippedRows=const [];

  void _showCurrentSelection() {
    final kept=picks.toSet();
    if (widget.rooms==null) {
      _showPreview(importer.review(),restoring:true);
      picks.retainAll(kept);
      return;
    }
    _set(widget.rooms!);
    picks..clear()..addAll(rooms!.map((r)=>r.id).where(kept.contains));
    if (picks.isEmpty) review=false;
  }

  Future<void> _skipped() async {
    final items=skippedRows;
    final stamp=revision;
    final position=await _roomSheet<int>(context,ColoredBox(color:tv?_tvPanel:Theme.of(context).colorScheme.surface,
      child:ListView.builder(padding:const EdgeInsets.all(14),itemCount:items.length+1,itemBuilder:(ctx,i) {
        if(i==0) return _systemLine(tv,ClientWords.of(ctx,'跳过 {count} 项',args:{'count':items.length}),()=>Navigator.pop(ctx),
            translate:false,first:true,icon:Icons.close,value:ClientWords.of(ctx,'仅列出序号、平台、房号和原因'));
        final row=items[i-1],id=items[i-1].id;
        final rawId=importer.needsPlatform(row.position);
        const stride=FollowImport.positionStride;
        final label=[
          '第 '+(row.position~/stride+1).toString()+' 项',
          if(row.position%stride>0) '第 '+(row.position%stride+1).toString()+' 个链接',
          if(id!=null && FollowImport.exportable(id)) (sites[id.source]??id.source)+' · '+id.value,
          if(rawId!=null && id==null) rawId,
        ].join(' · ');
        if (rawId!=null) {
            return _systemLine(tv,label,()=>Navigator.pop(ctx,row.position),translate:false,
              value:[if(id!=null) ClientWords.of(ctx,row.reason),
                ClientWords.of(ctx,'为此房号选择平台')].join(' · '),icon:Icons.expand_more);
        }
          return tv?_TvRow(label,()=>_systemChoice(ctx,true,label,['返回'],info:ClientWords.of(ctx,row.reason)),
                value:ClientWords.of(ctx,row.reason)):
            ListTile(title:Text(label),subtitle:Text(ClientWords.of(ctx,row.reason)));
      })),label:'关闭跳过明细',width:540,videoEnd:0);
    if (position==null || !mounted || stamp!=revision || busy || writing) return;
    final id=importer.needsPlatform(position);
    if (id==null) return;
    final choice=await _systemChoice(context,tv,ClientWords.of(context,'为此房号选择平台'),
        sites.values.toList(),info:id);
    if (choice==null || !mounted || stamp!=revision || busy || writing) return;
    final list=importer.confirmPlatform(position,sites.keys.elementAt(choice));
    if (list==null) {
      notice(context,ClientWords.of(context,'房间号无效'));
      return;
    }
    setState(()=>_showPreview(list,restoring:true));
  }

  List<Room> _sorted() {
    final entries=List.of(rooms??const <Room>[]);
    if(order==_BatchOrder.original) return entries;
    return DisplayOrder.sorted<Room>(entries,(item)=>switch(order) {
      _BatchOrder.name=>item.name,
      _BatchOrder.title=>item.title,
      _BatchOrder.platform=>sites[item.id.source]??item.id.source,
      _BatchOrder.live=>item.status==Broadcast.live?'0':'1',
      _BatchOrder.original=>'',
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
      skippedRows=const [];
      rooms=null;
      progress=null;
      warning=null;
    });
  }

  Future<void> _receive() async {
    if(busy || loading) return;
    final stamp=++revision;
    try {
      final text=await s.receiveText(context);
      if(!mounted || stamp!=revision || text==null || text.trim().isEmpty) return;
      _document=null;
      raw.text=text;
      setState(_edited);
    } catch (_) { if(mounted && stamp==revision) setState(()=>warning='未收到手机输入，请重新连接'); }
  }

  Future<void> _saveFile(List<Room> chosen) async {
    if(chosen.isEmpty) return;
    final options=['取消','保存 JSON 文件',if(tv)'用手机扫码下载'];
    final choice=await _systemChoice(context,tv,'导出 '+chosen.length.toString()+' 个房间？',options,
        info:'文件只包含平台、房间号、主播名和房间标题。导出不会修改当前关注。');
    if(!mounted || choice==null || choice==0) return;
    setState(()=>warning=null);
    try {
      final text=await FollowImport.exportSelection(chosen);
      if(!mounted || ModalRoute.of(context)?.isCurrent!=true) return;
      if(choice==1) {
        final saved=await s.saveFollowFile(text);
        if(mounted && saved) notice(context,'已保存所选关注');
        return;
      }
      if (!await s.localDevices(context,'扫码下载关注文件') || !mounted) return;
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
          term.isEmpty?'筛选房间':filter.text,search,autofocus:true,icon:AstraIcons.search)):
          TextField(controller:filter,onChanged:(_)=>edit(()=>review=false),
            decoration:InputDecoration(prefixIcon:const Icon(AstraIcons.search),hintText:'主播、标题、房号、平台或标签',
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
        if (!widget.exporting && !widget.remove)
          TextButton(onPressed:canSave?()=>_scheduleSelection(context,s,
              entries.where((room)=>picks.contains(room.id)),
              selected:picks.map((id)=>id.key).toSet()):null,child:const Text('安排观看')),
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
      if (warning!=null) _note(ClientWords.of(context,warning!)),
    ];
    final revisiting=rooms!=null && widget.rooms==null;
    return PopScope<bool>(canPop:!revisiting && !writing && !busy,
      onPopInvokedWithResult:(done,_) {
        if(done || writing) return;
        if(busy) { _cancel(); return; }
        _backToInput();
      },child:Scaffold(appBar:AppBar(title:Text(title),actions:[
      if(rooms!=null && widget.rooms==null)
        TextButton(onPressed:writing?null:_backToInput,
          child:const Text('编辑来源')),
    ]),body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:860),
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:
        rooms==null?ListView(children:[
          const AstraText('可粘贴直播链接、分享码或平台和房号。已知平台的房号可离线预览，链接会向对应平台核对。'),
          ListTile(autofocus:tv,contentPadding:EdgeInsets.zero,
            title:const Text('裸房号所属平台'),subtitle:Text(sites[source]??'未指定'),
            trailing:const Icon(Icons.expand_more),onTap:busy?null:() async {
              final selected=await _systemChoice(context,tv,ClientWords.of(context,'选择平台'),['未指定',...sites.values]);
              if (selected!=null && mounted && !busy) setState(() {
                source=selected==0?null:sites.keys.elementAt(selected-1);
                _edited();
              });
            }),
          TextField(controller:prefix,enabled:!busy,keyboardType:TextInputType.url,
            autocorrect:false,enableSuggestions:false,onChanged:(_)=>setState(_edited),
            decoration:InputDecoration(labelText:ClientWords.of(context,'直播间链接前缀（可选）'),
              helperText:ClientWords.of(context,'只用于没有平台的房号，例如 https://www.huya.com/'),
              helperMaxLines:4,border:const OutlineInputBorder())),
          const SizedBox(height:12),
          if (_document!=null)
            ListTile(key:const ValueKey('follow-batch-source-summary'),contentPadding:EdgeInsets.zero,
              leading:const Icon(Icons.description_outlined),title:const AstraText('已选择关注文件'),
              subtitle:const AstraText('TXT、JSON 或 gzip，解压前后均不超过 4 MiB。'),
              trailing:TextButton(onPressed:busy?null:()=>setState(() {
                _document=null;
                _edited();
              }),child:const AstraText('取消')))
          else TextField(key:const ValueKey('follow-batch-input'),controller:raw,enabled:!busy,
            minLines:4,maxLines:9,autocorrect:false,enableSuggestions:false,
            onChanged:(_)=>setState(_edited),
            decoration:InputDecoration(hintText:'粘贴链接、房号或 JSON',border:const OutlineInputBorder(),
              helperText:ClientWords.of(context,'TXT、JSON 或 gzip，解压前后均不超过 4 MiB。'),helperMaxLines:3)),
          const SizedBox(height:14),
          Wrap(spacing:12,runSpacing:8,children:[
            if(tv) OutlinedButton.icon(onPressed:busy || loading?null:_receive,icon:const Icon(Icons.qr_code),
                label:const AstraText('手机输入')),
            OutlinedButton.icon(key:const ValueKey('follow-batch-file'),
              onPressed:busy || loading?null:_load,icon:const Icon(Icons.file_open),
              label:AstraText(wrongFile || _document!=null?'重新选择':'选择文件')),
            if (busy)
              FilledButton(onPressed:_cancel,child:const Text('取消解析'))
            else FilledButton(onPressed:busy || loading?null:_preview,child:Text(draft==null?'解析并预览':'下一步 · 返回预览')),
          ]),
          if (busy || loading) Padding(padding:const EdgeInsets.only(top:12),
            child:LinearProgressIndicator(value:!busy || value==null || value.total==0?null:value.seen/value.total)),
          ...banner,
        ]):_results(title,banner)))))));
  }
}
