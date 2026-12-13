part of '../astra_presentation.dart';

class _RoomList extends StatelessWidget {
  const _RoomList(
    this.rooms,
    this.open, {
    required this.services,
    this.next,
    this.busy = false,
  });
  final Services services;
  final List<Room> rooms;
  final Future<void> Function(Room room) open;
  final VoidCallback? next;
  final bool busy;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context);
      final compact = box.maxWidth < 600;
      final minWidth = (compact ? 152.0 : 225.0) * math.max(1.0,scaler.scale(14) / 18);
      final gap=_metric(services.library,'crossAxisSpacing');
      final vertical=_metric(services.library,'mainAxisSpacing');
      final columns=((box.maxWidth-24+gap)/(minWidth+gap)).floor().clamp(1,7);
      final width = math.max(1.0,(box.maxWidth - 24 - (columns - 1)*gap) / columns);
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
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
          itemCount: rooms.length + (next == null ? 0 : 1),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: vertical,
            mainAxisExtent: width * 9 / 16 + 18 +
                (scaler.scale(titleSize) + scaler.scale(captionSize)) * 1.42,
          ),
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
  final Future<void> Function(Room room) open;
  final bool search;
  final _AreaLink? area;
  @override
  State<_Browser> createState() => _BrowserState();
}

class _BrowserState extends State<_Browser> {
  final query = TextEditingController();
  final remoteInput = FocusNode(debugLabel:'Room search');
  var source = 'bilibili';
  bool available(Source s)=>s.capabilities.contains(widget.search?Capability.search:Capability.directory);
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
  String? error;
  int epoch = 0, page = 0;
  String word = '';
  bool busy = false, more = true, submitted = false;
  bool _cellular=false;
  bool _dismissed=false;
  @override
  void initState() {
    super.initState();
    final preferred = widget.s.library.preference('defaultSource');
    if (preferred is String &&
        widget.s.catalog.all.any(
          (v) =>
              v.id == preferred &&
              v.capabilities.contains(Capability.directory),
        ))
      source = preferred;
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

  Future<void> load({bool append = false}) async {
    if (append && (busy || !more)) return;
    final token = ++epoch;
    setState(() {
      if (!append) {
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
      setState(() {
        rooms.addAll(fresh);
        page = requested;
        more = fresh.isNotEmpty;
      });
    } catch (e) {
      if (mounted && epoch == token)
        setState(() {
          error = e is Failure ? e.description : '暂时无法读取直播列表，请检查网络';
          more = false;
        });
    } finally {
      if (mounted && epoch == token) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
          _SiteStrip(
            widget.s.catalog.all.where(available).toList(), source, switchSource,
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
          ),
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
              onPressed: () => switchSource(source),
              child: const Text('重试'),
            ),
          ),
        if (rooms.isNotEmpty)
          Padding(padding:const EdgeInsets.symmetric(horizontal:14),child:Row(children:[
            Expanded(child:Text('已加载 '+rooms.length.toString()+(source=='iptv'?' 个频道':' 个直播间'),
              maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.bodySmall)),
            TextButton.icon(icon:const Icon(Icons.playlist_add,size:18),label:const Text('批量关注'),
              onPressed:() async {
                final changed=await _organize(context,widget.s,rooms:List.of(rooms));
                if (mounted && changed) setState((){});
              }),
          ])),
        Expanded(
          child: rooms.isNotEmpty
              ? _RoomList(
                  rooms,
                  (room) async {
                    await widget.open(room);
                    if (mounted) setState(() {});
                  },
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
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: focused ? color : Colors.transparent,
              width: 3,
            ),
          ),
          child: child,
        );
      },
    ),
  );
}

class _VisibleCover extends StatefulWidget {
  const _VisibleCover(this.pool,this.address,this.pixels);
  final Covers pool;
  final Uri? address;
  final int pixels;
  @override
  State<_VisibleCover> createState() => _VisibleCoverState();
}

class _VisibleCoverState extends State<_VisibleCover> {
  CoverRequest? _request;
  Uint8List? _bytes;
  @override
  void initState() { super.initState(); _load(); }

  void _load() {
    _request?.release();
    _request = null;
    _bytes = null;
    final uri = widget.address;
    if (uri == null) return;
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
    Widget empty() => ColoredBox(
      color:Theme.of(context).colorScheme.surfaceContainerHighest,
      child:const Center(child:Icon(Icons.live_tv,size:30)),
    );
    final bytes = _bytes;
    if (bytes == null) return empty();
    return Image.memory(bytes,cacheWidth:widget.pixels,fit:BoxFit.cover,
        excludeFromSemantics:true,filterQuality:FilterQuality.low,
        errorBuilder:(_,_,_) => empty());
  }
}
