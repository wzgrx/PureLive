part of '../astra_presentation.dart';

class _PopularVideos extends StatefulWidget {
  const _PopularVideos(this.services,this.open);
  final Services services;
  final _RoomOpen open;
  @override
  State<_PopularVideos> createState() => _PopularVideosState();
}

class _PopularVideosState extends State<_PopularVideos> {
  late final VideoList _feed;
  final _filter = TextEditingController();
  final _cards = <VideoListing,ArchiveItem>{};
  bool get _tv => widget.services.televisionLayout;
  int _reset = 0;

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

  void _clear() {
    if (_filter.text.isEmpty) {
      _reset++;
      unawaited(_feed.choose(topic:''));
    } else {
      _filter.clear();
      _change('');
    }
  }

  Future<void> _open(ArchiveItem item) async {
    final selected = _feed[item.id];
    if (selected == null) return;
    await widget.open(selected.media);
    if (mounted) setState(() => _cards.remove(selected));
  }

  Future<void> _choose(Map<String,String> choices,{bool site=false}) async {
    final selected = site ? _feed.site : _feed.section;
    final pairs = choices.entries.toList(growable:false);
    final index = await showDialog<int>(context:context,builder:(ctx)=>Dialog(
      backgroundColor:_tv?_tvPanel:null,
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520,maxHeight:610),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          Padding(padding:const EdgeInsets.all(16),
            child:Text(site?'选择平台':'选择分类',style:TextStyle(fontSize:18,color:_tv?_tvInk:null))),
          Flexible(child:ListView.builder(shrinkWrap:true,itemCount:pairs.length,itemBuilder:(_,i) {
            final item = pairs[i], on = item.key == selected;
            void pick() => Navigator.pop(ctx,i);
            if (_tv) return _TvRow(item.value,pick,selected:on,autofocus:i==0);
            return ListTile(title:Text(item.value),onTap:pick,selected:on,
              trailing:on?const Icon(Icons.check):null);
          })),
        ]))));
    if (index == null || !mounted) return;
    final key = pairs[index].key;
    if (key == selected) return;
    if (site) {
      _switch(key);
    } else {
      _reset++;
      await _feed.choose(topic:key);
    }
  }

  void _switch(String key) {
    if (_feed.site == key) return;
    _filter.clear();
    _feed.query='';
    _reset++;
    unawaited(_feed.choose(platform:key));
  }

  Future<void> _sort() async {
    final index = await _systemChoice(context,_tv,'排序方式',[
      for (final order in VideoOrder.values) order.title+(_feed.order==order?' · 当前':''),
    ],info:'仅排序已加载的视频。缺少日期、作者或时长的条目排在末尾。');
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
    final cursor = _feed.cursor;
    if (cursor == null) {
      _reset++;
      await _feed.choose();
      return;
    }
    final existing = _feed.count;
    final first = _feed.results().firstOrNull?.key;
    final replaced = await _feed.more(cursor,replace:true);
    if (!mounted) return;
    if (!replaced && _feed.error!=null) {
      notice(context,_feed.error!);
    } else if (replaced && _feed.count == existing && first != null && _feed[first] != null) {
      notice(context,'没有更多视频，已保留当前列表');
    } else if (replaced) {
      setState(()=>_reset++);
    }
  }

  Future<void> _tvFilter() async {
    var draft = _filter.text;
    final value = await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const Text('筛选已加载的视频'),
      content:TextFormField(initialValue:draft,autofocus:true,maxLength:128,
          decoration:const InputDecoration(hintText:'标题或作者'),
          onChanged:(text)=>draft=text,onFieldSubmitted:(text)=>Navigator.pop(ctx,text)),
      actions:[
        TextButton(onPressed:() async {
          final text = await widget.services.receiveText(ctx);
          if (text!=null && ctx.mounted) Navigator.pop(ctx,text);
        },child:const Text('手机输入')),
        TextButton(onPressed:()=>Navigator.pop(ctx,''),child:const AstraText('清空')),
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,draft),child:const AstraText('确定')),
      ]));
    if (value!=null && mounted) {
      _filter.text=String.fromCharCodes(value.runes.take(128));
      _change(_filter.text);
    }
  }

  Future<void> _website() async {
    final target = publicVideoPage(_feed.site,'');
    if (target==null) return;
    try {
      if (await widget.services.visitVideos?.call(_feed.site) == true) return;
    } catch (_) {}
    if (!mounted) return;
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const Text('平台视频页'),content:SelectableText(target.toString()),
      actions:[TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('返回'))]));
  }

  Widget _toolbar() => LayoutBuilder(builder:(ctx,box) {
    final compact = box.maxWidth < 720 || MediaQuery.textScalerOf(ctx).scale(14)>20;
    final sections = _feed.sections;
    final category = sections[_feed.section]??'选择分类';
    final selected = videoSites[_feed.site]!;
    final search = TextField(controller:_filter,decoration:InputDecoration(
      hintText:'筛选标题或作者',isDense:true,prefixIcon:const Icon(Icons.search,size:20),
      suffixIcon:_filter.text.isEmpty?null:IconButton(icon:const Icon(Icons.close),tooltip:'清空筛选',onPressed:_clear),
      border:OutlineInputBorder(borderRadius:BorderRadius.circular(12))),onChanged:_change);
    final actions = <Widget>[
      if (sections.length>1)
        ConstrainedBox(constraints:BoxConstraints(maxWidth:compact?math.min(180.0,box.maxWidth*.44):180),
          child:TextButton(onPressed:()=>_choose(sections),child:Row(mainAxisSize:MainAxisSize.min,children:[
            Flexible(child:Text(category,maxLines:1,overflow:TextOverflow.ellipsis)),
            const Icon(Icons.arrow_drop_down),
          ]))),
      IconButton(tooltip:'换一批',onPressed:_feed.busy?null:_batch,icon:const Icon(Icons.shuffle)),
      IconButton(tooltip:'排序方式',onPressed:_sort,icon:const Icon(Icons.sort)),
      if (_feed.error!=null || _feed.count==0 && !_feed.busy)
        IconButton(tooltip:'查看平台视频页',onPressed:_website,icon:const Icon(Icons.open_in_new)),
    ];
    if (_tv) return Wrap(spacing:8,runSpacing:6,children:[
      FilledButton.tonal(autofocus:true,onPressed:()=>_choose(videoSites,site:true),child:Text(selected)),
      OutlinedButton.icon(onPressed:_tvFilter,icon:const Icon(Icons.search),label:Text(
          _filter.text.isEmpty?'标题或作者':_filter.text,maxLines:1,overflow:TextOverflow.ellipsis)),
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
        IconButton(tooltip:'全部平台',onPressed:()=>_choose(videoSites,site:true),icon:const Icon(Icons.expand_more)),
      ]),
      const SizedBox(height:6),
      if (compact) ...[search,Wrap(crossAxisAlignment:WrapCrossAlignment.center,children:actions)]
      else Row(children:[Expanded(child:search),...actions]),
      if (_feed.busy && _feed.count>0) const LinearProgressIndicator(),
    ]);
  });

  ArchiveItem _card(VideoListing v) {
    final offset = widget.services.library.preference('resume.'+v.media.id.key);
    return ArchiveItem(id:v.key,title:v.title,author:v.author.isEmpty?videoSites[v.site]!:v.author,
        date:v.published??DateTime.fromMillisecondsSinceEpoch(0),duration:v.length,
        watched:offset is int && offset>0 ? Duration(milliseconds:offset) : Duration.zero);
  }

  @override
  Widget build(BuildContext context) {
    final loading = _feed.busy && _feed.count==0;
    final firstError = _feed.error!=null && _feed.count==0;
    _cards.removeWhere((row,_) => !identical(_feed[row.key],row));
    return Scaffold(body:SafeArea(child:ArchiveShelf(
      key:ValueKey(_reset),collection:ArchiveCollection.videos,
      items:[for (final v in _feed.results()) _cards.putIfAbsent(v,()=>_card(v))],sources:const [],
      catalogTools:_toolbar(),orderLabel:_feed.order.title,errorText:_feed.error,
      onClear:_clear,artwork:(item)=>AspectRatio(aspectRatio:16/9,
        child:ClipRRect(borderRadius:BorderRadius.circular(10),
          child:_VisibleCover(widget.services.covers,_feed[item.id]?.cover,480,
              fallback:const Center(child:Icon(Icons.movie_outlined))))),
      phase:loading?ArchivePhase.loading:firstError?ArchivePhase.error:ArchivePhase.main,
      onBack:()=>Navigator.pop(context),onSource:_switch,onCreator:(_)=>_tvFilter(),
      onOpen:_open,onRefresh:(){_reset++;unawaited(_feed.choose());},
      cursor:_feed.cursor,onNext:(next) async {
        if (!await _feed.more(next) && _feed.error!=null) throw const Failure(Problem.transport,'未能继续加载');
      },
    )));
  }
}
