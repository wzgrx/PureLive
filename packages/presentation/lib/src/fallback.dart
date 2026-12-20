part of '../astra_presentation.dart';

String _fallbackLabel(Services s,FallbackTarget choice) {
  final site=s.catalog.all.where((p)=>p.id==choice.platform).firstOrNull;
  return switch(choice.mode) {
    FallbackMode.history=>'观看历史',
    FallbackMode.queue=>'独立轮播列表',
    FallbackMode.popular=>(site?.title??choice.platform)+' · 热门',
    FallbackMode.category=>(site?.title??choice.platform)+' · '+choice.name,
  };
}

String _fallbackSummary(Services s) {
  final steps=AutoFallback.read(s.library);
  if (steps.isEmpty) return '停止换台';
  final first=_fallbackLabel(s,steps.first);
  return steps.length==1?first:'先检查 '+first+'，共 '+steps.length.toString()+' 个来源';
}

class _FallbackEditor extends StatefulWidget {
  const _FallbackEditor(this.services);
  final Services services;
  @override
  State<_FallbackEditor> createState()=>_FallbackEditorState();
}

class _FallbackEditorState extends State<_FallbackEditor> {
  Services get s=>widget.services;
  bool get tv=>s.televisionLayout;
  late final draft=AutoFallback.read(s.library).toList();
  late final String original;
  late final List<FallbackTarget> basedOn;

  @override
  void initState() {
    super.initState();
    basedOn=List.unmodifiable(draft);
    original=AutoFallback.order(basedOn);
  }

  void _save() {
    try {
      AutoFallback.save(s.library,draft,expected:original,basedOn:basedOn);
      Navigator.pop(context,true);
    } on Failure catch(error) {
      notice(context,error.description);
    } catch (_) {
      notice(context,'备用来源保存失败，原设置已保留');
    }
  }

  Future<T?> _push<T>(Widget page)=>Navigator.push<T>(context,MaterialPageRoute<T>(builder:(_)=>page));

  Future<void> _add() async {
    final kind=await _systemChoice(context,tv,'添加备用来源',
        ['独立轮播列表','观看历史','指定平台的热门直播','指定分区的直播'],
        info:'按添加顺序检查。可选多个平台和分区，保存前可以调整顺序。');
    if (!mounted || kind==null) return;
    FallbackTarget? target;
    if (kind<2) {
      target=kind==0?FallbackTarget.queue:FallbackTarget.history;
    } else {
      final saved=_AreaShelf(s).read().where((entry)=>entry.target==null && entry.address.officialPage==null).toList();
      final scope=kind==2?1:await _systemChoice(context,tv,'选择备用分区来源',
          ['已关注分区 · '+saved.length.toString()+' 个','浏览平台分区']);
      if (!mounted || scope==null) return;
      if (scope==0) {
        if (saved.isEmpty) {notice(context,'还没有已关注的分区，可从平台浏览添加');return;}
        target=await _push<FallbackTarget>(_FallbackPicker(s,saved:saved));
      } else {
        final provider=await _push<Source>(_FallbackPicker(s,areaSites:kind==3));
        if (!mounted || provider==null) return;
        if (kind==2) {
          target=FallbackTarget.parse({'mode':'popular','platform':provider.id});
        } else if (provider is AreaSource) {
          target=await _push<FallbackTarget>(_FallbackPicker(s,site:provider));
        }
      }
    }
    if (!mounted || target==null) return;
    final before=_signature(draft);
    final merged=AutoFallback.enrichTargets([...draft,target],AutoFallback.read(s.library));
    final picked=merged.removeLast();
    setState(() { draft..clear()..addAll(merged); });
    final old=draft.indexWhere((entry)=>entry.key==picked.key);
    if (old>=0) {
      if (!listEquals(before,_signature(draft))) {
        notice(context,'已补充分区地址，保存后生效');
      } else {
        notice(context,'该来源已排在第 '+(old+1).toString()+' 位');
      }
      return;
    }
    setState(()=>draft.add(picked));
  }

  Future<void> _edit(FallbackTarget item) async {
    final index=draft.indexOf(item);
    if (index<0) return;
    final actions=[
      if (index>1) '移到首位',
      if (index>0) '上移',
      if (index+1<draft.length) '下移',
      '移出备用来源',
    ];
    final pick=await _systemChoice(context,tv,_fallbackLabel(s,item),actions,
        info:'第 '+(index+1).toString()+' 位 · 移出不会删除观看记录、轮播房间或已关注分区。');
    if (pick==null || !mounted || draft.indexOf(item)!=index) return;
    final action=actions[pick];
    setState(() {
      draft.removeAt(index);
      if (action!='移出备用来源') {
        draft.insert(action=='移到首位'?0:index+(action=='上移'?-1:1),item);
      }
    });
  }

  Future<void> _stop() async {
    final pick=await _systemChoice(context,tv,'没有可用关注时停止换台？',['保留顺序','清空备用来源'],
        info:'只清空当前选择。点击保存后生效。');
    if (mounted && pick==1) setState(draft.clear);
  }

  // The public route or game number can be filled without moving the
  // entry. That is still a change the user can save.
  List<(String,String?,String)> _signature(List<FallbackTarget> entries)=>[
    for (final item in entries) (item.key,item.address?.route,item.legacyGameId),
  ];

  @override
  Widget build(BuildContext context) {
    final dirty=!listEquals(_signature(basedOn),_signature(draft));
    final body=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Expanded(child:ListView.builder(
        padding:const EdgeInsets.fromLTRB(12,4,12,12),
        itemCount:draft.length+2,
        itemBuilder:(ctx,index) {
          if (index==0) return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            const Padding(padding:EdgeInsets.fromLTRB(12,8,12,12),
                child:AstraText('先检查关注，再按顺序检查备用来源。热门和分区只检查第一页。没有可接替的房间时，等待新开播或重新加入轮播的房间。')),
            _systemLine(tv,'添加备用来源',_add,first:true,icon:Icons.add),
            if (draft.isEmpty) const Padding(padding:EdgeInsets.all(16),
                child:Text('当前没有备用来源，检查完关注后停止换台。')),
          ]);
          if (index>draft.length) return draft.isEmpty?const SizedBox.shrink():
            _systemLine(tv,'清空备用来源',_stop,icon:Icons.remove_circle_outline);
          final item=draft[index-1];
          final label=_fallbackLabel(s,item);
          final mark=s.catalog.all.where((p)=>p.id==item.platform).firstOrNull;
          final prefix=index.toString()+'  ·  ';
          final icon=item.mode==FallbackMode.queue?AstraIcons.episodes:AstraIcons.recent;
          final leading=mark==null?null:_SiteBadge(mark);
          return tv?_TvRow(prefix+label,()=>_edit(item),leading:leading,icon:mark==null?icon:null,
              value:'调整或移出'):ListTile(leading:leading??Icon(icon),
              title:Text(prefix+label),onTap:()=>_edit(item),
              trailing:const Icon(Icons.more_horiz));
        })),
      Padding(padding:const EdgeInsets.all(10),child:tv?
        _TvRow(dirty?'保存检查顺序':'完成',dirty?_save:()=>Navigator.pop(context,false),
            icon:Icons.check):FilledButton.icon(onPressed:dirty?_save:()=>Navigator.pop(context,false),
            icon:const Icon(Icons.check),label:Text(dirty?'保存检查顺序':'完成'))),
    ]);
    if (tv) return TelevisionSettings.page('备用直播来源',body);
    return Scaffold(appBar:AppBar(title:const Text('备用直播来源')),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:720),child:body))));
  }
}

/// Same search and keyboard navigation for popular, bookmarked and live areas.
class _FallbackPicker extends StatefulWidget {
  const _FallbackPicker(this.s,{this.areaSites=false,this.saved,this.site,this.forWall=false});
  final bool forWall;
  final Services s;
  final bool areaSites;
  final List<_AreaLink>? saved;
  final AreaSource? site;
  @override
  State<_FallbackPicker> createState()=>_FallbackPickerState();
}

class _FallbackPickerState extends State<_FallbackPicker> {
  bool get tv=>widget.s.televisionLayout;
  bool get providers=>widget.saved==null && widget.site==null;
  late final sites=_SiteOrder(widget.s).visible.where((v)=>
      !const {'iptv','replay','direct','file'}.contains(v.id) &&
      (!widget.forWall || v.capabilities.contains(Capability.playback)) &&
      (widget.areaSites?v is AreaSource:!widget.forWall || v.capabilities.contains(Capability.directory))).toList();
  String filter='',group='';
  String? error;
  bool loading=false;
  List<_AreaLink> areas=const [];
  _AreaPages? _pages;
  StreamSubscription<String>? _changes;
  int _request=0;
  int? _profile;
  bool _allowed(_AreaLink link)=>link.address.officialPage==null && (widget.forWall || link.target==null);

  String _language='';
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Localizations.maybeLocaleOf(context);
    _checkLanguage();
  }

  bool _checkLanguage() {
    final site=widget.site;
    if (site==null || _language==_catalogLanguage(site)) return false;
    _pages?.dispose();
    setState(() {
      _pages=null;
      areas=const [];
      if (site.id!='twitch') group='';
      loading=true;
      error=null;
    });
    unawaited(_fetch());
    return true;
  }

  void _accountChanged(String id) {
    if (!mounted || id!=widget.site?.id) return;
    _request++;
    _pages?.dispose();
    setState(() {
      _pages=null;
      loading=false;
      group='';
      areas=const [];
      error='账号已更改，请刷新列表';
    });
  }

  @override
  void dispose() {
    _request++;
    unawaited(_changes?.cancel());
    _pages?.dispose();
    super.dispose();
  }
  @override
  void initState() {
    super.initState();
    if (widget.site!=null) {
      _changes=widget.s.catalog.profileChanges?.listen(_accountChanged);
      loading=true;
      unawaited(_fetch());
    } else {
      areas=widget.saved??const [];
    }
  }

  Future<void> _fetch() async {
    final site=widget.site!;
    final ticket=++_request;
    _language=_catalogLanguage(site);
    final profile=widget.s.catalog.profileRevision?.call(site.id);
    try {
      final catalog=site is PagedAreas?await site.openAreas().timeout(const Duration(seconds:20)):null;
      // A TikTok drawer may follow a separate homepage read. Each
      // document has a bounded host timeout; allow both to finish.
      final entries=catalog?.first.index.categories??await site.categories()
          .timeout(Duration(seconds:site.id=='tiktok'?60:20));
      if (!mounted || _request!=ticket || _checkLanguage()) return;
      if (profile!=widget.s.catalog.profileRevision?.call(site.id)) {
        _accountChanged(site.id);
        return;
      }
      final allowed=<_AreaLink>[
        for (final row in entries.entries)
          if (DirectoryArea(site.id,row.key).valid &&
              row.value.isNotEmpty && row.value.length<=150) _AreaLink.entry(site,entries,row),
      ];
      setState(() {
        _profile=profile;
        areas=allowed.where(_allowed).toList();
        if (catalog!=null) {
          _pages?.dispose();
          if (!catalog.tags.containsKey(group)) group='';
          _pages=_AreaPages(site,catalog,(){
            if (mounted && !_checkLanguage()) setState((){});
          },shelf:_AreaShelf(widget.s))..select(group,filter);
        }
        error=null;
        loading=false;
      });
    } catch (e) {
      if (mounted && ticket==_request && !_checkLanguage()) setState(() {
        error=e is Failure?e.description:'读取分区失败，请重试';
        loading=false;
      });
    }
  }

  void _pick(_AreaLink link) {
    if (_checkLanguage()) return;
    if (widget.site!=null && _profile!=widget.s.catalog.profileRevision?.call(link.site.id)) {
      _accountChanged(link.site.id);
      return;
    }
    if (link.missingSlug) {
      notice(context,ClientWords.of(context,'旧分区缺少链接，请重新搜索并关注'));
      return;
    }
    if (widget.forWall) {
      if (link.address.officialPage!=null) {notice(context,'请选择有效的直播分区');return;}
      Navigator.pop<_AreaLink>(context,link);
      return;
    }
    final item=FallbackTarget.parse({'mode':'category','platform':link.site.id,
      'area':{'platform':link.site.id,'areaId':link.gameId.isEmpty?link.address.backupCode:link.gameId,
        if (link.site.id=='twitch') 'shortName':link.code,
        'areaName':link.title,'areaType':link.address.backupType}});
    if (item==null) {notice(context,'请选择有效的直播分区');return;}
    Navigator.pop(context,item);
  }

  Future<void> _search() async {
    final word=await _TvEditor.of(widget.s).askFor(context,widget.s,'搜索','平台、分类或分区名称',initial:filter);
    if (word!=null && mounted) _filter(word);
  }

  void _filter(String word,{bool debounce=false}) {
    setState(() {
      filter=word.trim();
      _pages?.select(group,filter,debounce:debounce);
    });
  }

  @override
  Widget build(BuildContext context) {
    final title=providers?widget.forWall?ClientWords.of(context,'选择平台'):'选择备用平台':
        widget.site==null?ClientWords.of(context,'关注的分区'):widget.site!.title+' · '+ClientWords.of(context,'分区');
    final q=filter.toLowerCase();
    final pages=_pages;
    final local=widget.site==null || pages!=null?<String>[]:areas.map((v)=>v.section).toSet().toList();
    final grouped=pages?.catalog.tags??{for (final label in local) label:label};
    final groups=grouped.keys.toList();
    final tail=pages?.hasNext==true;
    final list=providers?sites.where((v)=>(v.title+' '+v.id).toLowerCase().contains(q)).toList():null;
    final choices=pages?.visible()??areas.where((v)=>(q.isNotEmpty || group.isEmpty || group==v.section) &&
        (v.site.title+' '+v.label+' '+v.code+' '+v.gameId).toLowerCase().contains(q)).toList();
    final hits=choices.where(_allowed).toList();
    final revision=_request;
    final count=list?.length??hits.length;

    Future<void> chooseGroup() async {
      final names=[ClientWords.of(context,'全部分区'),...grouped.values];
      final choice=await _systemChoice(context,tv,'按分类筛选',names,selected:groups.indexOf(group)+1);
      if (choice!=null && mounted && revision==_request && ModalRoute.isCurrentOf(context)==true) setState(() {
        group=choice==0?'':groups[choice-1];
        pages?.select(group,filter);
      });
    }
    Widget content() {
      if (loading && widget.site?.id=='tiktok') {
        return _TikDirectoryPending(widget.s,const Center(child:AstraActivity()),areas:true);
      }
      if (loading) return const Center(child:AstraActivity());
      if (error!=null && widget.site?.id=='tiktok') {
        return _TikDirectoryRecovery(widget.s,error!,(){
          setState(()=>loading=true);
          unawaited(_fetch());
        });
      }
      if (error!=null) return Center(child:_systemLine(tv,error!+' · 重试',(){
        setState(()=>loading=true);
        unawaited(_fetch());
      },icon:AstraIcons.refresh));
      if (count==0 && tail) return pages!.tail(context);
      if (count==0) return Center(child:Text(ClientWords.of(context,'没有符合条件的来源')));
      return LayoutBuilder(builder:(ctx,box) {
        final size=MediaQuery.textScalerOf(ctx).scale(tv?19:15);
        final cols=providers?math.max(1,math.min(tv?4:5,(box.maxWidth/(size*10+50)).floor())):1;
        final tiles=GridView.builder(
          key:pages?.scrollKey??ValueKey((q,group)),padding:const EdgeInsets.only(bottom:12),
          itemCount:count+(tail?1:0),gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount:cols,mainAxisExtent:math.max(tv?78.0:62.0,size*2.8+36)),
          itemBuilder:(_,i) {
            if (i==count) return pages!.tail(context);
            final site=list==null?hits[i].site:list[i];
            final name=list!=null?site.title:widget.site==null?
                site.title+' · '+hits[i].title:hits[i].label;
            void pick() {
              if (!mounted || revision!=_request || ModalRoute.isCurrentOf(context)!=true) return;
              if (list==null) { _pick(hits[i]); } else { Navigator.pop(context,site); }
            }
            if (tv) return _TvRow(name,pick,leading:_SiteBadge(site));
            return Card(clipBehavior:Clip.antiAlias,child:InkWell(onTap:pick,
              child:Padding(padding:const EdgeInsets.symmetric(horizontal:12),
                child:Row(children:[_SiteBadge(site),const SizedBox(width:10),
                  Expanded(child:Text(name,maxLines:2,overflow:TextOverflow.ellipsis))]))));
          });
        return pages?.watch(tiles)??tiles;
      });
    }
    final body=Padding(padding:const EdgeInsets.symmetric(horizontal:12),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(tv) _TvRow(filter.isEmpty?'搜索':'搜索 · '+filter,_search,icon:AstraIcons.search,
            autofocus:true,firstInPane:true)
        else Padding(padding:const EdgeInsets.symmetric(vertical:8),child:TextField(
          onChanged:(value)=>_filter(value,debounce:true),
          decoration:InputDecoration(prefixIcon:const Icon(AstraIcons.search),
            hintText:providers?'搜索平台':'搜索分类、分区或编号',border:const OutlineInputBorder()))),
        if((pages==null?groups.length>1:groups.isNotEmpty) && q.isEmpty)
          _systemLine(tv,'分类',chooseGroup,value:group.isEmpty?ClientWords.of(context,'全部分区'):(grouped[group]??group),icon:AstraIcons.area),
        Expanded(child:content()),
      ]));
    if(tv) return TelevisionSettings.page(title,body);
    return Scaffold(appBar:AppBar(title:Text(title)),
        body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1080),child:body))));
  }
}
