part of '../astra_presentation.dart';

RoomGridSpec _directoryGrid(BuildContext context,Services service,double available) {
  final scale=MediaQuery.textScalerOf(context);
  final compact=available<600;
  final target=_targetCardWidth(context,service);
  final gap=_metric(service.library,'crossAxisSpacing').clamp(0.0,available*.12).toDouble();
  return RoomGridSpec(available:available,tileTarget:target??(compact?152:225),
      captionHeight:18+(scale.scale(compact?14:16)+scale.scale(compact?12:14))*1.42,
      gap:gap,vertical:_metric(service.library,'mainAxisSpacing'),
      padding:const EdgeInsets.fromLTRB(12,10,12,24),
      readability:math.max(1.0,scale.scale(14)/18),maxColumns:target==null?7:14);
}

class _RoomList extends StatelessWidget {
  const _RoomList(
    this.rooms,
    this.open, {
    required this.services,
    super.key,
    this.next,
    this.order,
    this.busy = false,
  });
  final Services services;
  final List<Room> rooms;
  final RoomOrder? order;
  final _RoomOpen open;
  final VoidCallback? next;
  final bool busy;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final compact = box.maxWidth < 600;
      final audience=AudienceDisplay(services.library);
      final spec=_directoryGrid(context,services,box.maxWidth);
      final width=spec.width;
      final preview = (width * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(180,640);
      final titleSize = compact ? 14.0 : 16.0;
      final captionSize = compact ? 12.0 : 14.0;
      return NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 260 &&
              n is ScrollUpdateNotification &&
              !busy)
            next?.call();
          return false;
        },
        child: GridView.builder(
          padding:spec.padding,
          itemCount: rooms.length + (next == null ? 0 : 1),
          gridDelegate:spec.layout,
          itemBuilder: (context, index) {
            if (index == rooms.length)
              return Center(
                child: busy
                    ? const CircularProgressIndicator()
                    : TextButton(onPressed: next, child: const Text('加载更多')),
              );
            final r = rooms[index];
            final area = _AreaLink.fromRoom(services,r);
            return _RoomFocus(
              key: ValueKey(r.id.key),
              child: Material(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => open(r),
                  onLongPress: () async {
                    final next = await _details(context, services, r);
                    if (next != null && context.mounted) open(next);
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _VisibleCover(services.covers,r.cover,preview),
                            if (r.listingNotice case final limit?)
                              Positioned(top:7,left:7,right:40,child:Align(alignment:Alignment.topLeft,
                                child:DecoratedBox(decoration:BoxDecoration(color:Colors.black87,
                                  borderRadius:BorderRadius.circular(7)),child:Padding(
                                  padding:const EdgeInsets.symmetric(horizontal:7,vertical:3),
                                  child:Text(limit.label,style:const TextStyle(color:Colors.white,fontSize:12),
                                      maxLines:1,overflow:TextOverflow.ellipsis))))),
                            if (audience.caption(r,order:order) case final metric?)
                              Positioned(left:6,bottom:6,right:6,child:Align(alignment:Alignment.bottomLeft,
                                child:DecoratedBox(decoration:BoxDecoration(color:Colors.black54,
                                  borderRadius:BorderRadius.circular(6)),child:Padding(
                                    padding:const EdgeInsets.symmetric(horizontal:6,vertical:2),
                                    child:Text(metric,style:const TextStyle(color:Colors.white,fontSize:11),
                                      maxLines:1,overflow:TextOverflow.ellipsis))))),
                            if (services.library.follows(r.id))
                              const Positioned(
                                right: 8,
                                top: 8,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(11),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 3,
                                    ),
                                    child: Text(
                                      '已关注',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: compact ? 7 : 12,
                          vertical: 6,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.title.isEmpty ? r.name : r.title,
                              style: TextStyle(fontSize:titleSize,height:1.35,fontWeight:FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    r.name,
                                    style:TextStyle(fontSize:captionSize,height:1.35),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (r.group.isNotEmpty && (width >= 210 || area != null))
                                  Flexible(
                                    child: InkWell(
                                      onTap:area == null ? null : () => Navigator.of(context).push(
                                        MaterialPageRoute<void>(builder:(_) => _AreaRooms(services,area,open))),
                                      child:Padding(
                                        padding:const EdgeInsets.only(left:6),
                                        child:Text(
                                          r.group,
                                          style:TextStyle(fontSize:captionSize,height:1.35,
                                            color:area == null ? Theme.of(context).colorScheme.onSurfaceVariant :
                                                Theme.of(context).colorScheme.primary),
                                          maxLines:1,
                                          overflow:TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
    },
  );
}

class _Browser extends StatefulWidget {
  const _Browser(this.s, this.open, {super.key, this.search = false, this.area});
  final Services s;
  final _RoomOpen open;
  final bool search;
  final _AreaLink? area;
  @override
  State<_Browser> createState() => _BrowserState();
}

class _BrowserState extends State<_Browser> {
  final query = TextEditingController();
  final remoteInput = FocusNode(debugLabel:'Room search');
  var source = 'bilibili';
  String _filter = '';
  KeywordScope _field=KeywordScope.all;
  bool available(Source s)=>s.capabilities.contains(widget.search?Capability.search:Capability.directory);
  List<Source> _availableSites(_SiteOrder order) {
    final sites=order.visible.where(available).toList();
    if (widget.search) {
      // Search-only providers have no tabs in the popular room directory.
      sites.addAll(widget.s.catalog.all.where((v)=>available(v) && !order.sites.containsKey(v.id)));
    }
    return sites.isEmpty ? widget.s.catalog.all.where(available).toList() : sites;
  }
  void switchSource(String id){
    final selected=widget.s.catalog.all.firstWhere((v)=>v.id==id);
    source=id;
    word=query.text.trim();
    if(word.isEmpty&&!selected.capabilities.contains(Capability.directory)){
      epoch++;
      setState((){
        busy=false;
        submitted=false;
        rooms=[];
        error='请填写 '+selected.title+' 账号或直播间链接';
      });
      return;
    }
    load();
  }
  List<Room> rooms = [];
  List<RoomId> _previous = const [];
  bool _temporary=false;
  bool get _includeMarked => _temporary || widget.s.library.preference('showUnplayableInDiscover')==true;
  void _toggleMarked() => setState(() {
    _temporary=!_temporary;
    _reorder();
  });
  int _revision=0;
  void _reorder() {
    _previous=const [];
    _revision++;
  }
  String get _scope => widget.search?'search':widget.area!=null?'category':'popular';

  List<Room> _results(RoomOrdering prefs) {
    final needle=_filter.trim().toLowerCase(),store=widget.s.library;
    final extra=needle.isNotEmpty && _field==KeywordScope.all;
    final tags=extra ? RoomOrdering.labels(store) : const <String,List<String>>{};
    final sources=extra ? {for(final s in widget.s.catalog.all) s.id:s.title} : const <String,String>{};
    final include=_includeMarked;
    final visible=include?rooms:rooms.where((r)=>r.listingNotice==null).toList();
    final candidates=needle.isEmpty ? visible : visible.where((r) =>
      _field.text(r,extra:[sources[r.id.source]??'',...?tags[r.id.key]]).contains(needle)).toList();
    if (_previous.isEmpty || prefs.order(_scope)==RoomOrder.legacy) {
      return prefs.sorted(store,_scope,candidates);
    }
    // Once a provider cursor advances, keep the rooms already shown in place.
    // Only sort newcomers until the user applies a new filter, order or reload.
    final byId={for(final room in candidates) room.id:room};
    final prefix=[for(final id in _previous) if (byId.remove(id) case final room?) room];
    return [...prefix,...prefs.sorted(store,_scope,byId.values.toList())];
  }
  String? error;
  int epoch = 0, page = 0;
  String word = '';
  bool busy = false, more = true, submitted = false;
  bool _cellular=false;
  bool _dismissed=false;
  @override
  void initState() {
    super.initState();
    final order=_SiteOrder(widget.s);
    final candidates=_availableSites(order);
    source=candidates.any((v)=>v.id==order.preferred) ? order.preferred :
        (candidates.firstOrNull?.id??source);
    if (widget.area != null) source = widget.area!.site.id;
    if (!widget.search) load();
  }

  @override
  void dispose() {
    epoch++;
    remoteInput.dispose();
    query.dispose();
    super.dispose();
  }

  bool locating = false;
  Future<void> submit() async {
    if (locating) return;
    final input = query.text.trim();
    if (input.isEmpty) return;
    locating = true;
    try {
      final direct = await widget.s.catalog.locate(input);
      if (!mounted || input != query.text.trim()) return;
      if (direct != null) {
        await widget.open(direct);
        return;
      }
      if (input.contains('://')) {
        setState(() => error = '未识别直播间链接，请检查地址');
        return;
      }
    } catch (_) {
      if (mounted) setState(() => error = '直播间地址解析失败，请稍后重试');
      return;
    } finally {
      locating = false;
    }
    word = input;
    await load();
  }

  Future<void> load({bool append = false,bool retry = false}) async {
    if (append && (busy || !more && !retry)) return;
    final token = ++epoch;
    setState(() {
      if (!append) {
        _temporary=false;
        _reorder();
        page = 0;
        rooms = [];
        more = true;
      }
      error = null;
      busy = true;
      submitted = true;
    });
    final requested = page + 1;
    try {
      final route=await widget.s.catalog.network();
      if (!mounted || token!=epoch) return;
      setState((){
        _cellular=route==DataPath.mobile;
        _dismissed=false;
      });
      if (route==DataPath.offline && source!='iptv') {
        throw const Failure(Problem.transport,'设备当前离线，恢复连接后请重试');
      }
      if (source == 'iptv' && widget.area == null) {
        await widget.s.guide.ensureChannels();
        if (!mounted || token != epoch) return;
      }
      final batch = widget.area != null
          ? await widget.area!.site.area(widget.area!.code, requested)
          : await widget.s.catalog
                .lookup(
                  source,
                  word.isEmpty ? Capability.directory : Capability.search,
                )
                .browse(page: requested, keyword: word);
      if (epoch != token || !mounted) return;
      final known = rooms.map((r) => r.id).toSet();
      final area = widget.area;
      final fresh = batch.where((r) => known.add(r.id)).map((r) {
        if (area == null || r.id.source != area.site.id || r.areaId.isNotEmpty) return r;
        return Room.read({...r.toJson(), 'areaId':area.code, 'area':area.title});
      }).toList();
      if (append && fresh.isNotEmpty) {
        final order=RoomOrdering.read(widget.s.library);
        if (order.order(_scope)!=RoomOrder.legacy) {
          _previous=_results(order).map((entry)=>entry.id).toList(growable:false);
        }
      }
      setState(() {
        rooms.addAll(fresh);
        page = requested;
        more = fresh.isNotEmpty;
      });
    } catch (e) {
      if (mounted && epoch == token)
        setState(() {
          error = e is Failure ? e.description : e is FormatException ?
              '平台返回的目录格式已变化，请稍后刷新' : '暂时无法读取直播列表，请检查网络';
          more = false;
        });
    } finally {
      if (mounted && epoch == token) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = _scope;
    final prefs = RoomOrdering.read(widget.s.library);
    final needle = _filter.trim().toLowerCase();
    final shown = _results(prefs);
    final marked=rooms.where((r)=>r.listingNotice!=null).length;
    final hidden=_includeMarked ? 0 : marked;
    Future<void> organize() async {
      final changed=await _organize(context,widget.s,rooms:List.of(shown));
      if (mounted && changed) setState(_reorder);
    }
    final content = Column(
      children: [
        if (widget.search)
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              autofocus: true,
              controller: query,
              focusNode:remoteInput,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => submit(),
              decoration: InputDecoration(
                hintText: '主播、房间号或播放链接',
                border: const OutlineInputBorder(),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '粘贴',
                      icon: const Icon(Icons.content_paste),
                      onPressed: () async {
                        final text = await Clipboard.getData('text/plain');
                        if (mounted && text?.text != null) {
                          query.text = text!.text!;
                          await submit();
                        }
                      },
                    ),
                    IconButton(
                      tooltip: '搜索',
                      icon: const Icon(Icons.search),
                      onPressed: submit,
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (widget.area == null)
          AstraHomeHeader(child:_SiteStrip(
            _availableSites(_SiteOrder(widget.s)), source, switchSource,
            tv:widget.s.televisionLayout,
            after:Row(mainAxisSize:MainAxisSize.min,children:[
              if (source == 'iptv')
                IconButton(
                  tooltip:'管理频道',icon:const Icon(Icons.playlist_add),
                  onPressed:() async {
                    await widget.s.manageTv(context);
                    if (mounted) load();
                  },
                ),
              if (submitted)
                IconButton(tooltip:'刷新', icon:const Icon(Icons.refresh),onPressed:busy ? null : () => load()),
            ]),
          )),
        if (_cellular && !_dismissed && widget.s.library.preference('showCellularWarning')!=false)
          Material(color:Theme.of(context).colorScheme.secondaryContainer,child:Row(children:[
            const SizedBox(width:14),
            const Expanded(child:Text('正在使用移动数据',maxLines:2,overflow:TextOverflow.ellipsis)),
            TextButton(onPressed:(){
              widget.s.library.setPreference('showCellularWarning',false);
              setState(()=>_dismissed=true);
            },child:const Text('不再显示')),
            IconButton(tooltip:'仅关闭本次提醒',onPressed:()=>setState(()=>_dismissed=true),
              icon:const Icon(Icons.close)),
          ])),
        if (source == 'iptv' && widget.s.guide.playlists.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final e in widget.s.guide.playlists.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 4,
                    ),
                    child: ChoiceChip(
                      label: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(
                          e.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      selected: e.key == widget.s.guide.current,
                      onSelected: (_) {
                        widget.s.guide.select(e.key);
                        load();
                      },
                    ),
                  ),
              ],
            ),
          ),
        if (error != null)
          ListTile(
            title: Text(error!),
            trailing: TextButton(
              onPressed: busy ? null : () => load(append:rooms.isNotEmpty,retry:true),
              child: const Text('重试'),
            ),
          ),
        if (rooms.isNotEmpty)
          Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:LayoutBuilder(
            builder:(ctx,bounds)=>Row(children:[
            Expanded(child:Text(needle.isNotEmpty ? '匹配 '+shown.length.toString()+' / '+(rooms.length-hidden).toString() :
                '已加载 '+shown.length.toString()+(source=='iptv'?' 个频道':' 个直播间'),
              maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.bodySmall)),
            if (hidden>0 || _temporary) IconButton(
                tooltip:_temporary?'重新隐藏受限房间':'本次显示 '+hidden.toString()+' 个受限房间',
                onPressed:_toggleMarked,icon:Icon(_temporary?Icons.visibility:Icons.visibility_off_outlined)),
            if (needle.isNotEmpty) IconButton(tooltip:'清除筛选 · '+_filter,
              onPressed:()=>setState((){_filter='';_reorder();}),icon:const Icon(Icons.filter_alt_off_outlined)),
            IconButton(tooltip:'排序与标签 · '+prefs.order(scope).title,icon:const Icon(Icons.sort),
              onPressed:() async {
                if (await _roomOrder(context,widget.s,scope,shown.map((r)=>r.id.key).toSet(),
                    filter:_filter,setFilter:(v,field){_filter=v;_field=field;}) && mounted) {
                  setState(_reorder);
                }
              }),
            if (bounds.maxWidth < 340 || MediaQuery.textScalerOf(ctx).scale(14)>20)
              IconButton(tooltip:'批量关注',icon:const Icon(Icons.playlist_add),
                onPressed:shown.isEmpty?null:organize)
            else
              TextButton.icon(icon:const Icon(Icons.playlist_add,size:18),label:const Text('批量关注'),
                onPressed:shown.isEmpty?null:organize),
          ]))),
        Expanded(
          child: rooms.isNotEmpty && shown.isEmpty ?
              Center(child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
                Text(hidden==rooms.length?'已隐藏 '+hidden.toString()+' 个受限房间':'已加载的结果中没有匹配项'),
                Wrap(children:[
                  if (hidden>0) TextButton(onPressed:_toggleMarked,child:const Text('本次显示')),
                  if (needle.isNotEmpty) TextButton(onPressed:()=>setState((){_filter='';_reorder();}),child:const Text('清除筛选')),
                  if (more) FilledButton.tonal(onPressed:busy?null:()=>load(append:true),
                    child:Text(busy?'加载中':'继续加载')),
                ]),
              ])))
              : rooms.isNotEmpty
              ? _DirectoryPages(
                  shown,
                  (room,{origin}) async {
                    await widget.open(room,origin:origin??shown);
                    if (mounted) setState(() {});
                  },
                  key:ValueKey((source,word,widget.area?.code,prefs.order(scope),_filter,_field,_revision)),
                  order:prefs.order(scope),
                  services: widget.s,
                  busy: busy,
                  next: more ? () => load(append: true) : null,
                )
              : Center(
                  child: busy
                      ? const CircularProgressIndicator()
                      : Text(
                          error != null
                              ? ''
                              : !submitted
                              ? '输入关键词或粘贴分享内容'
                              : source == 'iptv'
                              ? '暂无频道，请先添加播放列表'
                              : '没有符合条件的直播间',
                        ),
                ),
        ),
      ],
    );
    return widget.search
        ? Scaffold(
            appBar: AppBar(title:const Text('搜索'),actions:[
              IconButton(tooltip:'手机输入',icon:const Icon(Icons.qr_code),onPressed:() async {
                final text=await widget.s.receiveText(context);
                if (!mounted || text==null) return;
                query.value=TextEditingValue(text:text,selection:TextSelection.collapsed(offset:text.length));
                remoteInput.requestFocus();
              }),
            ]),
            body: SafeArea(child: content),
          )
        : content;
  }
}

class _RoomFocus extends StatelessWidget {
  const _RoomFocus({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    child: Builder(
      builder: (ctx) {
        final focused = Focus.of(ctx).hasFocus;
        final color = Theme.of(context).brightness == Brightness.dark
            ? Colors.white
            : const Color(0xff1853b8);
        return AstraFocusScale(focused,child:DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: focused ? color : Colors.transparent,
              width: 3,
            ),
          ),
          child: child,
        ));
      },
    ),
  );
}

class _VisibleCover extends StatefulWidget {
  const _VisibleCover(this.pool,this.address,this.pixels,{this.fallback,this.fit=BoxFit.cover});
  final Widget? fallback;
  final BoxFit fit;
  final Covers pool;
  final Uri? address;
  final int pixels;
  @override
  State<_VisibleCover> createState() => _VisibleCoverState();
}

class _VisibleCoverState extends State<_VisibleCover> {
  CoverRequest? _request;
  Uint8List? _bytes;
  bool? _enabled;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled=TickerMode.of(context);
    if(_enabled==enabled) return;
    _enabled=enabled;
    if(!enabled) {
      _request?.release();
      _request=null;
    } else if(_bytes==null) {
      _load();
    }
  }

  void _load() {
    _request?.release();
    _request = null;
    _bytes = null;
    final uri = widget.address;
    if (uri == null || _enabled!=true) return;
    final job = widget.pool.watch(uri);
    _request = job;
    job.image.then((data) {
      if (!mounted || _request?.image != job.image || data == null) return;
      setState(() => _bytes = data);
    });
  }

  @override
  void didUpdateWidget(_VisibleCover old) {
    super.didUpdateWidget(old);
    if (old.address != widget.address || old.pool != widget.pool) _load();
  }

  @override
  void dispose() {
    _request?.release();
    _request = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget empty() => widget.fallback??ColoredBox(
      color:Theme.of(context).colorScheme.surfaceContainerHighest,
      child:const Center(child:Icon(Icons.live_tv,size:30)),
    );
    final bytes = _bytes;
    if (bytes == null) return empty();
    return Image.memory(bytes,cacheWidth:widget.pixels,fit:widget.fit,
        excludeFromSemantics:true,filterQuality:FilterQuality.low,
        errorBuilder:(_,_,_) => empty());
  }
}

Widget _portraitImage(Covers pool,Uri? image,double size)=>ClipOval(
  child:SizedBox.square(
    dimension:size,
    child:_VisibleCover(pool,image,96,
      fallback:const Center(child:Icon(Icons.person_outline,size:16))),
  ),
);

/// Paging locally and fetching another provider batch are different actions.
/// The provider cursor is advanced by _BrowserState only. A window resize
/// never resets the selected source, the current search or its cursor.
class _DirectoryPages extends StatefulWidget {
  const _DirectoryPages(this.rooms,this.open,{super.key,required this.services,
      required this.busy,this.next,this.order});
  final List<Room> rooms;
  final RoomOrder? order;
  final _RoomOpen open;
  final Services services;
  final bool busy;
  final VoidCallback? next;
  @override
  State<_DirectoryPages> createState()=>_DirectoryPagesState();
}

class _DirectoryPagesState extends State<_DirectoryPages> {
  int _anchor=0;
  int? _requested;
  Library get store=>widget.services.library;
  bool get paging=>widget.services.desktop!=null && !widget.services.televisionLayout;

  void _fill(int end) {
    final count=widget.rooms.length;
    if(end<=count || widget.busy || widget.next==null || _requested==count) return;
    _requested=count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.busy || _requested!=count || widget.rooms.length!=count) return;
      widget.next?.call();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!paging) return _RoomList(widget.rooms,widget.open,order:widget.order,services:widget.services,busy:widget.busy,next:widget.next);
    return LayoutBuilder(builder:(ctx,c) {
      final spec=_directoryGrid(ctx,widget.services,c.maxWidth);
      final preferred=preferenceRules['page_default_size']!.normalize(store.preference('page_default_size')) as int;
      final capacity=preferred==0?spec.capacity(c.maxHeight-48):preferred;
      final loaded=widget.rooms.length;
      final pages=math.max(1,(loaded+capacity-1)~/capacity);
      final page=(_anchor~/capacity).clamp(0,pages-1);
      final waiting=_anchor>=loaded && widget.next!=null;
      if(widget.next==null && _anchor>=loaded) _anchor=page*capacity;
      _fill((page+1)*capacity+(waiting?1:0));
      return Column(children:[
        RoomPager(page:page,pages:pages,more:widget.next!=null,busy:widget.busy,
          size:preferred,choices:_pageOptions(store),jump:store.preference('page_show_goto_button')!=false,
          onMove:(n) {
            if(n<0 || n>pages || n==pages && widget.next==null) return;
            // A whole source page may have been excluded by a local filter.
            // An explicit next action may request another batch at the same count.
            setState((){
              if (n==pages) _requested=null;
              _anchor=n*capacity;
            });
          },
          onSize:store.preference('page_show_size_selector')==false?null:(n) {
            store.setPreference('page_default_size',n);
            setState(()=>_anchor=page*capacity);
          }),
        Expanded(child:_RoomList(widget.rooms.skip(page*capacity).take(capacity).toList(),
          widget.open,key:ValueKey((page,capacity)),services:widget.services,order:widget.order)),
      ]);
    });
  }
}
