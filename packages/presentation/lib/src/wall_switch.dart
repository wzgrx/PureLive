part of '../astra_presentation.dart';

typedef _SlotChoice = ({Room? room,bool options});

class _WallChooser extends StatefulWidget {
  const _WallChooser({required this.s,required this.slot,required this.slotOf,
    required this.current,required this.volume,required this.level,required this.ordering,this.initialSource});
  final _WallOrdering ordering;
  final String? initialSource;
  final Services s;
  final int slot;
  final int Function(Room) slotOf;
  final Room? current;
  final ValueChanged<double> volume;
  final double level;
  @override
  State<_WallChooser> createState()=>_WallChooserState();
}

class _WallChooserState extends State<_WallChooser> with _ViewUpdates<_WallChooser> {
  final query=TextEditingController();
  final _filter=_WallSearch<Room>((room)=>room);
  bool get tv=>widget.s.televisionLayout;
  late final follows=widget.s.library.favorites, history=widget.s.library.history;
  late final entries=<String,List<Room>>{
    '关注':follows,'历史记录':history,
    '轮播列表':RoomQueue(widget.s.library).read(),
    '网络电视':widget.s.guide.channels,
  };
  late String category=follows.isEmpty?'历史记录':'关注';
  late double volume=widget.level;
  bool waiting=false,_needsFreshPage=false;
  String? error;
  int generation=0;
  int? _pendingLink;
  String? _failedLink;

  void _editInput() {
    // Only cancel an in-flight link. Editing a local filter during a
    // directory request must not strand that page in its loading state.
    if (_pendingLink==generation) {
      generation++;
      waiting=false;
    }
    _pendingLink=null;
    _failedLink=null;
    error=null;
  }
  static const _remote={'热门','分区','关注的分区'};
  _WallDirectory? directory;
  StreamSubscription<String>? _accounts;

  late final _broadcasts=_broadcastVersion(widget.s.library);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Localizations.maybeLocaleOf(context);
    _checkDirectory();
  }

  void _checkDirectory() {
    final source=directory;
    if (source!=null) _invalidateSource(source.site.id);
  }

  void _invalidateSource(String site) {
    final source=directory;
    if (!mounted || source==null || site!=source.site.id || source.current) return;
    setState(() {
      // Keep the source label for retry. A pasted link has a separate
      // lifetime and must not be cancelled by an unrelated directory.
      _visible=entries[category]=const [];
      directory=_WallDirectory(widget.s,source.site,source.area);
      _needsFreshPage=true;
      if (_pendingLink!=generation) {
        waiting=false;
        if (_failedLink==null) error=source.staleMessage;
      }
    });
  }
  late List<Room> _visible=widget.ordering.sorted(category,entries[category]!);

  @override
  void initState() {
    super.initState();
    _broadcasts.addListener(_checkDirectory);
    _accounts=widget.s.catalog.profileChanges?.listen(_invalidateSource);
    final pick=widget.initialSource;
    if (pick!=null && _remote.contains(pick)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation==0 && ModalRoute.isCurrentOf(context)==true) unawaited(_pickSource(pick));
      });
    }
  }

  Future<void> _sort() async {
    final current=category;
    if (waiting || !await widget.ordering.choose(context,tv,current) || !mounted || current!=category) return;
    setState(()=>_visible=widget.ordering.sorted(current,entries[current]!));
  }

  Widget _sourceStrip() {
    final selected=directory;
    return Row(children:[
      Expanded(child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(
        children:[
          for (final name in [...entries.keys.where((key)=>!_remote.contains(key)),..._remote])
            Padding(padding:const EdgeInsets.symmetric(horizontal:4),child:ChoiceChip(
              key:ValueKey(name),label:AstraText(name),autofocus:tv && category==name,
              selected:category==name,onSelected:(_)=>_remote.contains(name)?_pickSource(name):_group(name))),
        ],
      ))),
      if (_WallOrdering.scope(category)!=null)
        IconButton(tooltip:ClientWords.of(context,'排序'),onPressed:waiting?null:_sort,
          color:tv?_tvInk:null,icon:const Icon(Icons.sort)),
      if (selected!=null) IconButton(tooltip:ClientWords.of(context,'刷新'),color:tv?_tvInk:null,
          onPressed:waiting?null:()=>_nextPage(refresh:true),icon:const Icon(AstraIcons.refresh)),
    ]);
  }

  Widget _matches(List<Room> list,String search) {
    final source=directory;
    final retry=error!=null;
    final more=source!=null && (source.more || _needsFreshPage);
    final again=retry || more;
    final label=waiting?'正在加载':retry?'重试':'加载更多';
    void advance() {
      if (waiting) return;
      if (retry && _failedLink==query.text.trim()) { unawaited(_submit(query.text));return; }
      if (source==null) { unawaited(_group(category));return; }
      unawaited(_nextPage());
    }
    final message=error??(waiting?'正在加载':'没有符合条件的来源');
    if (waiting && entries[category]?.isEmpty==true && source!=null &&
        source.site.id=='tiktok' && search.isEmpty) {
      return _TikDirectoryPending(widget.s,const Center(child:AstraActivity()),category:source.area?.route??'');
    }
    if (list.isEmpty && retry && !waiting && source!=null && source.site.id=='tiktok' &&
        _failedLink!=query.text.trim()) {
      return _TikDirectoryRecovery(widget.s,message,advance,category:source.area?.route??'');
    }
    if (list.isEmpty && !again) {
      return Center(child:SingleChildScrollView(child:AstraText(message,
          style:TextStyle(color:tv?_tvSoft:null))));
    }
    return ListView.builder(
      key:ValueKey((category,search,source)),
      itemCount:list.length+(again?1:0),
      itemBuilder:(_,index) {
        if (index<list.length) return _entry(list[index]);
        return Column(children:[
          if (!waiting && (error!=null || list.isEmpty))
            Padding(padding:const EdgeInsets.all(8),child:AstraText(message,
              style:TextStyle(color:tv?_tvSoft:null))),
          if (tv && !waiting)
            _TvRow(ClientWords.of(context,label),advance,icon:retry?AstraIcons.refresh:Icons.expand_more)
          else TextButton(onPressed:waiting?null:advance,child:AstraText(label)),
        ]);
      });
  }


  @override
  void dispose() {
    generation++;
    _broadcasts.removeListener(_checkDirectory);
    unawaited(_accounts?.cancel());
    query.dispose();
    super.dispose();
  }

  Future<void> _group(String next) async {
    final ticket=++generation;
    // A queue edit, subscription refresh or follow change in another
    // window can finish while this picker is showing a different source.
    List<Room> fresh;
    String? failure;
    try {
      fresh=switch(next) {
        '关注'=>widget.s.library.favorites,
        '历史记录'=>widget.s.library.history,
        '轮播列表'=>RoomQueue(widget.s.library).read(),
        '网络电视'=>widget.s.guide.channels,
        _=>entries[next]!,
      };
    } catch (e) {
      fresh=const [];
      failure=e is Failure?e.description:'读取轮播来源失败，请重试';
    }
    setState(() {
      if (directory!=null) entries.remove(category);
      category=next;
      _pendingLink=null;
      _failedLink=null;
      directory=null;
      query.clear();
      error=failure;
      waiting=false;
      entries[next]=fresh;
      _visible=widget.ordering.sorted(next,fresh);
    });
    if(failure!=null || next!='网络电视' || fresh.isNotEmpty) return;
    setState(()=>waiting=true);
    try {
      await widget.s.guide.ensureChannels().timeout(const Duration(seconds:20));
      if(mounted && generation==ticket) {
        entries[next]=widget.s.guide.channels;
        _visible=widget.ordering.sorted(next,entries[next]!);
      }
    } catch (_) {
      if(mounted && generation==ticket) error='频道读取失败，选择网络电视重试';
    } finally {
      if(mounted && generation==ticket) setState(()=>waiting=false);
    }
  }

  void _return(Room room,{bool fromDirectory=true}) {
    if (fromDirectory && directory?.current==false) {
      _checkDirectory();
      return;
    }
    if (fromDirectory && !_filter.filter(_visible,query.text.trim().toLowerCase())
        .any((item)=>identical(item,room))) return;
    if (ModalRoute.isCurrentOf(context)==true) Navigator.pop<_SlotChoice>(context,(room:room,options:false));
  }

  Future<void> _link() async {
    final result=await _enterLink(context,widget.s,slot:widget.slot);
    if (mounted && result!=null) _return(result,fromDirectory:false);
  }

  Future<void> _submit(String input) async {
    final value=input.trim();
    if(value.isEmpty || waiting || ModalRoute.isCurrentOf(context)!=true) return;
    final options=_switchTargets(widget.s,value);
    if (options==null) return;
    final ticket=++generation;
    bool active()=>mounted && generation==ticket && query.text.trim()==value &&
        ModalRoute.isCurrentOf(context)==true;
    setState(() {waiting=true;error=null;_pendingLink=ticket;_failedLink=null;});
    try {
      final result=await _resolveRoomInput(context,widget.s,options,active);
      if(active() && result!=null) _return(result,fromDirectory:false);
    } catch (e) {
      if(active()) {
        _failedLink=value;
        error=e is Failure?e.description:'链接解析失败，请稍后重试';
      }
    } finally {
      if(mounted && generation==ticket) setState(() {waiting=false;_pendingLink=null;});
    }
  }

  Widget _gain() {
    final text=volume.round().toString()+'%';
    return Padding(padding:const EdgeInsets.symmetric(horizontal:12),
      child:Row(children:[
        const Icon(AstraIcons.soundActive,size:20),
        Expanded(child:Slider(max:100,value:volume,semanticFormatterCallback:(v)=>v.round().toString()+'%',
          onChanged:(v) {setState(()=>volume=v);widget.volume(v);})),
        // Reserve exactly the width of the largest percentage in this font.
        Stack(alignment:Alignment.centerRight,children:[
          const ExcludeSemantics(child:Opacity(opacity:0,child:Text('100%'))),Text(text),
        ]),
      ]));
  }

  Widget _entry(Room room) {
    final slot=widget.slotOf(room);
    final selected=slot==widget.slot;
    if(tv) return _TvRow(room.name,()=>_return(room),wrapTitle:true,
        selected:selected,icon:selected?Icons.check:slot>=0?Icons.center_focus_strong:Icons.add_circle_outline,
        value:(slot<0?'':'画面 '+(slot+1).toString()+' · ')+room.title);
    final cover=room.cover;
    return ListTile(
      key:ValueKey(room.id.key),selected:selected,
      selectedTileColor:Theme.of(context).colorScheme.secondaryContainer,
      leading:cover==null ? const Icon(Icons.live_tv) :
        ClipRRect(borderRadius:BorderRadius.circular(6),child:SizedBox(
          width:58,height:38,child:_VisibleCover(widget.s.covers,cover,148))),
      title:Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis),
      subtitle:Text((slot<0?'':'第 '+(slot+1).toString()+' 格 · ')+room.title,
          maxLines:1,overflow:TextOverflow.ellipsis),
      trailing:Icon(selected?Icons.check_circle:slot>=0?Icons.center_focus_strong:Icons.add_circle_outline),
      onTap:()=>_return(room),
    );
  }

  @override
  Widget build(BuildContext context) {
    final search=query.text.trim().toLowerCase();
    final list=_filter.filter(_visible,search);
    // The enclosing room sheet already reserves the keyboard insets.
    return Material(color:tv?_tvPanel:Theme.of(context).colorScheme.surface,
      child:LayoutBuilder(builder:(context,box) {
        final short=box.maxHeight<350;
        return Column(children:[
          Offstage(offstage:box.maxHeight<220,child:Row(children:[
            const SizedBox(width:12),
            Expanded(child:Text('第 '+(widget.slot+1).toString()+' 格 · '+(widget.current?.name??'选择直播间'),
              style:Theme.of(context).textTheme.titleMedium?.copyWith(color:tv?_tvInk:null),maxLines:1,overflow:TextOverflow.ellipsis)),
            if(!tv) IconButton(tooltip:'本格设置',icon:const Icon(AstraIcons.adjust),
              onPressed:()=>Navigator.pop<_SlotChoice>(context,(room:null,options:true))),
            IconButton(tooltip:'关闭选台',color:tv?_tvInk:null,icon:const Icon(Icons.close),onPressed:()=>Navigator.pop(context)),
          ])),
          if(!tv && widget.current!=null) Offstage(offstage:short,child:_gain()),
          Offstage(offstage:box.maxHeight<195,child:_sourceStrip()),
          Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),child:TextField(
            controller:query,maxLines:1,style:tv?const TextStyle(color:_tvInk):null,
            textInputAction:TextInputAction.search,
            onSubmitted:_submit,onChanged:(_)=>setState(_editInput),
            decoration:InputDecoration(hintText:ClientWords.of(context,'主播、标题或直播间链接'),isDense:true,
              label:directory==null?null:Text(directory!.title,maxLines:1,overflow:TextOverflow.ellipsis),
              hintStyle:tv?const TextStyle(color:_tvSoft):null,
              prefixIconColor:tv?_tvSoft:null,suffixIconColor:tv?_tvInk:null,
              prefixIcon:const Icon(AstraIcons.search),
              suffixIcon:search.isEmpty?IconButton(tooltip:'链接与手机输入',onPressed:_link,icon:const Icon(Icons.add_link))
                  :IconButton(tooltip:'清除搜索',onPressed:()=>setState(() { query.clear(); _editInput(); }),
                      icon:const Icon(Icons.close)),
              border:const OutlineInputBorder()))),
          if(waiting)const LinearProgressIndicator(),
          Expanded(child:_matches(list,search)),
        ]);
      }));
  }
}
