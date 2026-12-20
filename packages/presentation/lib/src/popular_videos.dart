part of '../astra_presentation.dart';

class _PopularVideos extends StatefulWidget {
  const _PopularVideos(this.services,this.open);
  final Services services;
  final Future<void> Function(Room,{required bool Function() stillSelected}) open;
  @override
  State<_PopularVideos> createState() => _PopularVideosState();
}

class _PopularVideosState extends State<_PopularVideos> {
  late final VideoList _feed;
  final _filter = TextEditingController();
  final _cards = <VideoListing,ArchiveItem>{};
  final _bookmarks=<VideoListing,ArchiveStart?>{};
  bool get _tv => widget.services.televisionLayout;
  int _reset = 0;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    final api = widget.services.catalog.lookup('replay',Capability.replay) as VideoDirectory;
    _feed = VideoList(api,() { if (mounted) setState(() {}); });
    final store = widget.services.library;
    final previous = store.preference('video.order');
    _feed.order = VideoOrder.values.where((v)=>v.name==previous).firstOrNull ??
        switch (RoomOrdering.read(store).order('video')) {
          RoomOrder.nameAscending => VideoOrder.author,
          RoomOrder.nameDescending => VideoOrder.authorReverse,
          _ => VideoOrder.source,
        };
    unawaited(_feed.choose());
  }
  @override
  void dispose() {
    _filter.dispose();
    _feed.dispose();
    super.dispose();
  }

  void _change(String value) => setState(()=>_feed.query=value);

  Future<void> _refresh() async {
    if (_feed.busy) return;
    final origin=_reset;
    await _feed.choose();
    if (!mounted || origin!=_reset || _feed.busy) return;
    if (_feed.error!=null) {
      if (_feed.count>0) notice(context,ClientWords.of(context,_feed.error!));
      return;
    }
    setState(()=>_reset++);
  }

  void _clear() {
    if (_filter.text.isEmpty) {
      unawaited(_refresh());
      return;
    }
    _filter.clear();
    _change('');
  }

  Future<void> _open(ArchiveItem item) async {
    final selected = _feed[item.id];
    if (_opening || selected==null || !identical(_cards[selected],item)) return;
    final route=ModalRoute.of(context);
    final admitted=_feed.admission(selected);
    bool current()=>mounted && route?.isCurrent!=false && admitted();
    if (!current()) return;
    _opening=true;
    try {
      final media=selected.media;
      final resume=ArchiveStart.read(widget.services.library,media);
      await widget.open(resume?.apply(media)??media,stillSelected:current);
    } finally {
      _opening=false;
      if (mounted) setState(_bookmarks.clear);
    }
  }

  Future<void> _choose(Map<String,String> choices,{bool site=false}) async {
    final origin=_reset;
    final selected = site ? _feed.site : _feed.section;
    final pairs = choices.entries.toList(growable:false);
    final title=ClientWords.of(context,site?'选择平台':'选择分类');
    String label(MapEntry<String,String> entry) {
      if (!site && (entry.key.isEmpty || _feed.site=='youtube' && entry.value=='游戏视频')) {
        return ClientWords.of(context,entry.value);
      }
      return entry.value;
    }
    final position=pairs.indexWhere((entry)=>entry.key==selected);
    final index = _tv && pairs.length<=100
        ?await _systemChoice(context,true,title,[for (final entry in pairs) label(entry)],selected:position)
        :await showDialog<int>(context:context,builder:(ctx)=>Dialog(
      backgroundColor:_tv?_tvPanel:null,
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520,maxHeight:610),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          Padding(padding:const EdgeInsets.all(16),
            child:Text(title,style:TextStyle(fontSize:18,color:_tv?_tvInk:null))),
          Flexible(child:ListView.builder(shrinkWrap:true,itemCount:pairs.length,itemBuilder:(_,i) {
            final item = pairs[i], on = item.key == selected;
            void pick() => Navigator.pop(ctx,i);
            if (_tv) return _TvRow(label(item),pick,selected:on,autofocus:i==0);
            return ListTile(title:Text(label(item)),onTap:pick,selected:on,
              trailing:on?const Icon(Icons.check):null);
          })),
        ]))));
    if (index==null || !mounted || origin!=_reset ||
        selected!=(site?_feed.site:_feed.section)) return;
    final key = pairs[index].key;
    if (key==selected || !site && !_feed.sections.containsKey(key)) return;
    if (site) {
      _switch(key);
    } else {
      _filter.clear();
      _reset++;
      await _feed.choose(topic:key);
    }
  }

  void _switch(String key) {
    if (_feed.site == key) return;
    _filter.clear();
    _reset++;
    unawaited(_feed.choose(platform:key));
  }

  Future<void> _sort() async {
    final index = await _systemChoice(context,_tv,ClientWords.of(context,'排序方式'),[
      for (final order in VideoOrder.values)
        (order==VideoOrder.source?ClientWords.of(context,'默认')+' · ':'')+ClientWords.of(context,order.title),
    ],selected:_feed.order.index,info:ClientWords.of(context,
        '只排序已加载的 {count} 个视频。缺少日期、作者或时长的条目排在末尾。',args:{'count':_feed.count}));
    if (index!=null && mounted) {
      final store = widget.services.library;
      final order = VideoOrder.values[index];
      store.setPreference('video.order',order.name);
      RoomOrdering.read(store).setOrder(store,'video',switch(order) {
        VideoOrder.author=>RoomOrder.nameAscending,
        VideoOrder.authorReverse=>RoomOrder.nameDescending,
        _=>RoomOrder.legacy,
      });
      setState(()=>_feed.order=order);
    }
  }

  Future<void> _batch() async {
    if (_feed.busy) return;
    final origin=_reset,section=_feed.section;
    final changed=await _feed.nextBatch();
    if (!mounted || origin!=_reset || _feed.busy) return;
    if (changed==null) {
      if (_feed.section==section && _feed.error!=null) notice(context,ClientWords.of(context,_feed.error!));
    } else if (!changed && _feed.count>0) {
      notice(context,ClientWords.of(context,'没有更多视频，已保留当前列表'));
    } else {
      setState(()=>_reset++);
    }
  }

  Future<void> _tvFilter() async {
    final origin=_reset,route=ModalRoute.of(context);
    bool current()=>mounted && origin==_reset && route?.isCurrent!=false;
    final s=widget.services;
    final title=ClientWords.of(context,'筛选已加载的视频');
    final hint=ClientWords.of(context,'标题或作者');
    final choice=await _systemChoice(context,true,title,[
      ClientWords.of(context,'输入关键词'),ClientWords.of(context,'手机输入'),
      if (_filter.text.isNotEmpty) ClientWords.of(context,'清空'),
    ],selected:0,info:_filter.text.isEmpty?null:_filter.text);
    if (choice==null || !current()) return;
    final value=switch (choice) {
      0=>await _TvEditor.of(s).askFor(context,s,title,hint,
          initial:_filter.text,limit:128,share:true),
      1=>await s.receiveText(context),
      _=>'',
    };
    if (value==null || !current()) return;
    _filter.text=String.fromCharCodes(value.runes.take(128));
    _change(_filter.text);
  }

  Future<void> _website() async {
    final site=_feed.site,origin=_reset;
    final target = publicVideoPage(site,'');
    if (target==null) return;
    try {
      if (await widget.services.visitVideos?.call(site) == true) return;
    } catch (_) {}
    if (!mounted || _feed.site!=site || _reset!=origin || ModalRoute.isCurrentOf(context)==false) return;
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const AstraText('平台视频页'),content:SelectableText(target.toString()),
      actions:[TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('返回'))]));
  }

  Widget _toolbar() => LayoutBuilder(builder:(ctx,box) {
    final compact = box.maxWidth < 720 || MediaQuery.textScalerOf(ctx).scale(14)>20;
    final sections = _feed.sections;
    String label(String key)=>ClientWords.of(context,key);
    final caption=sections[_feed.section];
    final category=caption==null?label('选择分类'):
        _feed.section.isEmpty || _feed.site=='youtube' && caption=='游戏视频'?label(caption):caption;
    final selected = videoSites[_feed.site]!;
    final search = TextField(controller:_filter,maxLength:128,textInputAction:TextInputAction.search,
      decoration:InputDecoration(counterText:'',
      helperText:_feed.query.isEmpty?null:ClientWords.of(context,'筛选范围为已加载的 {count} 个视频',
          args:{'count':_feed.count}),helperMaxLines:2,
      hintText:label('筛选标题或作者'),isDense:true,prefixIcon:const Icon(AstraIcons.search,size:20),
      suffixIcon:_filter.text.isEmpty?null:IconButton(icon:const Icon(Icons.close),tooltip:label('清空筛选'),onPressed:_clear),
      border:OutlineInputBorder(borderRadius:BorderRadius.circular(12))),onChanged:_change);
    final actions = <Widget>[
      if (sections.length>1)
        ConstrainedBox(constraints:BoxConstraints(maxWidth:compact?math.min(180.0,box.maxWidth*.44):180),
          child:TextButton(onPressed:()=>_choose(sections),child:Row(mainAxisSize:MainAxisSize.min,children:[
            Flexible(child:Text(category,maxLines:1,overflow:TextOverflow.ellipsis)),
            const Icon(Icons.arrow_drop_down),
          ]))),
      IconButton(tooltip:label('换一批'),onPressed:_feed.busy?null:_batch,icon:const Icon(Icons.shuffle)),
      IconButton(tooltip:label('排序方式'),onPressed:_sort,icon:const Icon(Icons.sort)),
      if (_feed.error!=null || _feed.count==0 && !_feed.busy)
        IconButton(tooltip:label('查看平台视频页'),onPressed:_website,icon:const Icon(Icons.open_in_new)),
    ];
    if (_tv) return Wrap(spacing:8,runSpacing:6,children:[
      FilledButton.tonal(autofocus:true,onPressed:()=>_choose(videoSites,site:true),child:Text(selected)),
      OutlinedButton.icon(onPressed:_tvFilter,icon:const Icon(AstraIcons.search),label:Text(
          _filter.text.isEmpty?label('标题或作者'):_filter.text,maxLines:1,overflow:TextOverflow.ellipsis)),
      ...actions,
    ]);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        Expanded(child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          for (final e in videoSites.entries)
            Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(
              selected:_feed.site==e.key,showCheckmark:false,label:Text(e.value),
              onSelected:(_)=>_switch(e.key))),
        ]))),
        IconButton(tooltip:label('全部平台'),onPressed:()=>_choose(videoSites,site:true),icon:const Icon(Icons.expand_more)),
      ]),
      const SizedBox(height:6),
      if (compact) ...[search,Wrap(crossAxisAlignment:WrapCrossAlignment.center,children:actions)]
      else Row(children:[Expanded(child:search),...actions]),
      if (_feed.busy && _feed.count>0) const LinearProgressIndicator(),
    ]);
  });

  // A long catalogue may contain hundreds of items. Read progress only
  // for cards the viewport asks for, once per visit to the player.
  ({Duration watched,int? part})? _bookmark(ArchiveItem item) {
    final row=_feed[item.id];
    if (row==null || !identical(_cards[row],item)) return null;
    final mark=_bookmarks.putIfAbsent(row,()=>ArchiveStart.read(widget.services.library,row.media));
    if (mark==null || mark.ms<=0) return null;
    return (watched:Duration(milliseconds:mark.ms),part:mark.page);
  }

  ArchiveItem _card(VideoListing v) {
    return ArchiveItem(id:v.key,title:v.title,author:[videoSites[v.site]!,if (v.author.isNotEmpty && v.author!=videoSites[v.site]) v.author].join(' · '),
        date:v.published??DateTime.fromMillisecondsSinceEpoch(0),duration:v.length);
  }

  @override
  Widget build(BuildContext context) {
    final loading = _feed.busy && _feed.count==0;
    final firstError = _feed.error!=null && _feed.count==0;
    _cards.removeWhere((row,_) => !identical(_feed[row.key],row));
    _bookmarks.removeWhere((row,_)=>!_cards.containsKey(row));
    return Scaffold(body:SafeArea(child:ArchiveShelf(bookmark:_bookmark,
      key:ValueKey(_reset),collection:ArchiveCollection.videos,
      items:[for (final v in _feed.results()) _cards.putIfAbsent(v,()=>_card(v))],sources:const [],
      loadedCount:_feed.count,catalogTools:_toolbar(),orderLabel:ClientWords.of(context,_feed.order.title),errorText:_feed.error==null?null:ClientWords.of(context,_feed.error!),
      onClear:_clear,hasCatalogFilter:_filter.text.isNotEmpty,artwork:(item)=>AspectRatio(aspectRatio:16/9,
        child:ClipRRect(borderRadius:BorderRadius.circular(10),
          child:_VisibleCover(widget.services.covers,_feed[item.id]?.cover,480,
              fallback:const Center(child:Icon(Icons.movie_outlined))))),
      phase:loading?ArchivePhase.loading:firstError?ArchivePhase.error:ArchivePhase.main,
      onBack:()=>Navigator.pop(context),onSource:_switch,onCreator:(_)=>_tvFilter(),
      onOpen:_open,onRefresh:()=>unawaited(_refresh()),
      cursor:_feed.cursor,onNext:_feed.busy?null:(next) async {
        if (!await _feed.more(next) && _feed.error!=null) throw const Failure(Problem.transport,'未能继续加载');
      },
    )));
  }
}
