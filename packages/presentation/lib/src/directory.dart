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
      final columns = (box.maxWidth / 284).floor().clamp(1, 6);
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
            crossAxisSpacing: 12,
            mainAxisSpacing: 16,
            mainAxisExtent:
                ((box.maxWidth - 24 - (columns - 1) * 12) / columns) * 9 / 16 +
                72,
          ),
          itemBuilder: (context, index) {
            if (index == rooms.length)
              return Center(
                child: busy
                    ? const CircularProgressIndicator()
                    : TextButton(onPressed: next, child: const Text('加载更多')),
              );
            final r = rooms[index];
            final image = _image(r.cover);
            final fallback = ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: const Center(child: Icon(Icons.live_tv, size: 34)),
            );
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
                            SizedBox.expand(
                              child: image == null
                                  ? fallback
                                  : Image(
                                      image: image,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => fallback,
                                    ),
                            ),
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
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.title.isEmpty ? r.name : r.title,
                              style: Theme.of(context).textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    r.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (r.group.isNotEmpty)
                                  Flexible(
                                    child: Text(
                                      r.group,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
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
  const _Browser(this.s, this.open, {this.search = false, this.area});
  final Services s;
  final Future<void> Function(Room room) open;
  final bool search;
  final String? area;
  @override
  State<_Browser> createState() => _BrowserState();
}

class _BrowserState extends State<_Browser> {
  final query = TextEditingController();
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
    if (!widget.search) load();
  }

  @override
  void dispose() {
    epoch++;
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
      if (source == 'iptv' && widget.area == null) {
        await widget.s.guide.ensureChannels();
        if (!mounted || token != epoch) return;
      }
      final batch = widget.area != null
          ? await widget.s.area(widget.area!, requested)
          : await widget.s.catalog
                .lookup(
                  source,
                  word.isEmpty ? Capability.directory : Capability.search,
                )
                .browse(page: requested, keyword: word);
      if (epoch != token || !mounted) return;
      final known = rooms.map((r) => r.id).toSet();
      final fresh = batch.where((r) => known.add(r.id)).toList();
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
          Row(
            children: [
              PopupMenuButton<String>(
                tooltip: '选择平台',
                icon: const Icon(Icons.grid_view),
                onSelected: (key) {
                  switchSource(key);
                },
                itemBuilder: (_) => [
                  for (final item in widget.s.catalog.all.where(
                    available,
                  ))
                    CheckedPopupMenuItem(
                      value: item.id,
                      checked: source == item.id,
                      child: Text(item.title),
                    ),
                ],
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final item in widget.s.catalog.all.where(
                        available,
                      ))
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: ChoiceChip(
                            label: Text(item.title),
                            selected: source == item.id,
                            onSelected: (_) {
                              switchSource(item.id);
                            },
                          ),
                        ),
                      if (source == 'iptv')
                        IconButton(
                          tooltip: '管理频道',
                          icon: const Icon(Icons.playlist_add),
                          onPressed: () async {
                            await widget.s.manageTv(context);
                            if (mounted) load();
                          },
                        ),
                      if (submitted)
                        IconButton(
                          tooltip: '刷新',
                          icon: const Icon(Icons.refresh),
                          onPressed: () => load(),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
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
              onPressed: () => load(append: false),
              child: const Text('重试'),
            ),
          ),
        Expanded(
          child: rooms.isNotEmpty
              ? _RoomList(
                  rooms,
                  widget.open,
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
            appBar: AppBar(title: const Text('搜索')),
            body: SafeArea(child: content),
          )
        : content;
  }
}

class _Categories extends StatefulWidget {
  const _Categories(this.s, this.open);
  final Services s;
  final Future<void> Function(Room room) open;
  @override
  State<_Categories> createState() => _CategoryState();
}

class _CategoryState extends State<_Categories> {
  late Future<Map<String, String>> items = widget.s.categories();
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: items,
    builder: (context, snap) {
      if (snap.hasError || snap.data?.isEmpty == true)
        return Center(
          child: TextButton(
            onPressed: () => setState(() => items = widget.s.categories()),
            child: const Text('分区加载失败，点击重试'),
          ),
        );
      if (!snap.hasData)
        return const Center(child: CircularProgressIndicator());
      final list = snap.data!.entries.toList();
      return ListView.builder(
        itemCount: list.length,
        itemBuilder: (ctx, i) {
          final pair = list[i];
          return ListTile(
            title: Text(pair.value),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              ctx,
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: Text(pair.value)),
                  body: _Browser(widget.s, widget.open, area: pair.key),
                ),
              ),
            ),
          );
        },
      );
    },
  );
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
