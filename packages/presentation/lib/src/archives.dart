part of '../astra_presentation.dart';

class _Archives extends StatefulWidget {
  const _Archives(this.services, {this.creator});
  final Services services;
  final Room? creator;
  @override
  State<_Archives> createState() => _ArchivesState();
}

class _ArchivesState extends State<_Archives> {
  late final api = widget.services.catalog.lookup(
    'replay',
    Capability.replay,
  ) as ReplayDirectory;
  late String site = widget.creator?.id.source ?? 'huya';
  late Room? owner = widget.creator;
  final keyword = TextEditingController();
  final loaded = <RoomId, Room>{};
  DateTimeRange? dates;
  bool newest = true, busy = false, more = true;
  int generation = 0, page = 0;
  String? error;
  final scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    if (owner != null) load();
    scroll.addListener(() {
      if (scroll.hasClients &&
          scroll.position.extentAfter < 390 &&
          error == null)
        load();
    });
  }

  @override
  void dispose() {
    generation++;
    scroll.dispose();
    keyword.dispose();
    super.dispose();
  }

  Future<void> load({bool reset = false}) async {
    if (reset) {
      generation++;
      page = 0;
      more = true;
      busy = false;
      loaded.clear();
      error = null;
      if (scroll.hasClients) scroll.jumpTo(0);
    }
    final selected = owner;
    if (selected == null || busy || !more) return;
    final job = ++generation;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final next = await api.archives(selected, page + 1);
      if (!mounted || job != generation) return;
      final before = loaded.length;
      for (final item in next) loaded[item.id] = item;
      more = next.isNotEmpty && before != loaded.length;
      page++;
    } catch (e) {
      if (mounted && job == generation)
        error = e is Failure ? e.description : '回放列表加载失败，可重试';
    } finally {
      if (mounted && job == generation) setState(() => busy = false);
    }
  }

  String stamp(DateTime at) => at.toLocal().toString().split(' ').first;
  Future<void> dateFilter() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2005),
      lastDate: now,
      initialDateRange: dates,
      helpText: '选择回放日期',
      saveText: '应用',
    );
    if (range != null && mounted) setState(() => dates = range);
  }

  Future<void> choose() async {
    final s = widget.services;
    final all = {
      for (final entry in [...s.library.history, ...s.library.favorites])
        if (entry.id.source == site) entry.id: entry,
    };
    String text = '';
    final result = await showDialog<Room>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('选择主播'),
        content: SizedBox(
          width: 480,
          height: 390,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                onChanged: (v) => text = v.trim(),
                decoration: const InputDecoration(hintText: '房间号或直播间链接'),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  children: [
                    for (final item in all.values)
                      ListTile(
                        title: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(item.id.value),
                        onTap: () => Navigator.pop(ctx, item),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final found = s.catalog.identify(text);
              if (found != null && found.id.source == site) {
                Navigator.pop(ctx, found);
                return;
              }
              if (RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(text)) {
                Navigator.pop(
                  ctx,
                  Room(RoomId(site, text), name: text, title: '直播回放'),
                );
              } else {
                notice(ctx, '请填写当前平台的直播间地址');
              }
            },
            child: const Text('查看回放'),
          ),
        ],
      ),
    );
    if (result != null && mounted) {
      setState(() {
        owner = result;
        keyword.clear();
        dates = null;
      });
      await load(reset: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    final query = keyword.text.trim().toLowerCase();
    final results = loaded.values.where((r) {
      if (query.isNotEmpty &&
          !(r.name + ' ' + r.title).toLowerCase().contains(query))
        return false;
      if (dates == null) return true;
      final when = r.started?.toLocal();
      final end = dates!.end;
      return when != null &&
          !when.isBefore(dates!.start) &&
          when.isBefore(DateTime(end.year, end.month, end.day + 1));
    }).toList();
    results.sort((a, b) {
      final av = a.started?.millisecondsSinceEpoch,
          bv = b.started?.millisecondsSinceEpoch;
      if (av == null || bv == null)
        return av == bv
            ? 0
            : av == null
            ? 1
            : -1;
      return newest ? bv.compareTo(av) : av.compareTo(bv);
    });
    return Scaffold(
      appBar: AppBar(
        title: const Text('直播回放'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: owner == null ? null : () => load(reset: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: CustomScrollView(
            controller: scroll,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final item in s.catalog.all.where(
                            (e) => api.sites.contains(e.id),
                          ))
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(item.title),
                                showCheckmark: false,
                                selected: item.id == site,
                                onSelected: (_) {
                                  if (item.id == site) return;
                                  setState(() {
                                    site = item.id;
                                    owner = null;
                                    keyword.clear();
                                    dates = null;
                                  });
                                  load(reset: true);
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: keyword,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: '筛选已加载的标题或主播',
                        isDense: true,
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: '清空关键词',
                          onPressed: () => setState(keyword.clear),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton.icon(
                          onPressed: dateFilter,
                          icon: const Icon(Icons.date_range_outlined),
                          label: Text(
                            dates == null
                                ? '全部日期'
                                : stamp(dates!.start) +
                                      ' 至 ' +
                                      stamp(dates!.end),
                          ),
                        ),
                        if (dates != null)
                          IconButton(
                            tooltip: '清除日期',
                            onPressed: () => setState(() => dates = null),
                            icon: const Icon(Icons.clear),
                          ),
                        TextButton.icon(
                          onPressed: choose,
                          icon: const Icon(Icons.person_search_outlined),
                          label: Text(owner == null ? '选择主播' : '更换主播'),
                        ),
                        IconButton(
                          tooltip: newest ? '最近在前' : '最早在前',
                          onPressed: () => setState(() => newest = !newest),
                          icon: Icon(newest ? Icons.south : Icons.north),
                        ),
                      ],
                    ),
                    if (owner != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          owner!.name +
                              ' · 已加载 ' +
                              loaded.length.toString() +
                              ' 条 · 符合 ' +
                              results.length.toString() +
                              ' 条',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
              SliverLayoutBuilder(
                builder: (ctx, c) {
                  final columns = (c.crossAxisExtent / 195).floor().clamp(
                    c.crossAxisExtent >= 300 ? 2 : 1,
                    6,
                  );
                  final width =
                      (c.crossAxisExtent - (columns - 1) * 12) / columns;
                  Widget card(BuildContext ctx,Room v) {
                      final image = _image(v.cover);
                      final resume = widget.services.library.preference('resume.' + v.id.key);
                      return InkWell(
                        key:ValueKey(v.id),
                        onTap:() => Navigator.pop(ctx,v),
                        borderRadius: BorderRadius.circular(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AspectRatio(
                              aspectRatio: 16 / 9,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    const ColoredBox(
                                      color: Colors.black12,
                                      child: Center(
                                        child: Icon(Icons.play_circle_outline),
                                      ),
                                    ),
                                    if (image != null)
                                      Image(
                                        image: image,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) =>
                                            const SizedBox.shrink(),
                                      ),
                                    if (resume is int && resume > 0)
                                      Positioned(left:5,top:5,right:5,child:Align(alignment:Alignment.centerLeft,
                                        child:DecoratedBox(decoration:BoxDecoration(color:Colors.black54,
                                          borderRadius:BorderRadius.circular(5)),child:Padding(
                                          padding:const EdgeInsets.symmetric(horizontal:5,vertical:3),
                                          child:Text('上次 ' + _duration(Duration(milliseconds:resume)),maxLines:1,
                                            overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white)))))),
                                    if (v.group.isNotEmpty)
                                      Positioned(
                                        right: 6,
                                        bottom: 6,
                                        child: ColoredBox(
                                          color: Colors.black54,
                                          child: Padding(
                                            padding: const EdgeInsets.all(3),
                                            child: Text(
                                              v.group,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              v.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                            Text(v.name,maxLines:1,overflow:TextOverflow.ellipsis,
                              style:Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      );
                  }
                  // One lazy sliver keeps long catalogues navigable on TVs.
                  final rows = <(String?,List<Room>)>[];
                  String? last;
                  for (final room in results) {
                    final date = room.started == null ? '日期未知' : stamp(room.started!);
                    if (date != last || rows.last.$2.length == columns) {
                      rows.add((last != date ? date : null,<Room>[]));
                      last = date;
                    }
                    rows.last.$2.add(room);
                  }
                  return SliverList.builder(itemCount:rows.length,itemBuilder:(ctx,index) {
                    final (date,items) = rows[index];
                    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      if (date != null)
                        Padding(padding:const EdgeInsets.fromLTRB(2,10,2,10),
                          child:Text(date,style:Theme.of(ctx).textTheme.titleSmall)),
                      Wrap(spacing:12,runSpacing:10,children:[
                        for (final room in items) SizedBox(width:width,child:card(ctx,room)),
                      ]),
                      const SizedBox(height:10),
                    ]);
                  });
                },
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: owner == null
                        ? FilledButton.icon(
                            onPressed: choose,
                            icon: const Icon(Icons.person_search),
                            label: const Text('选择主播查看回放'),
                          )
                        : busy
                        ? const CircularProgressIndicator()
                        : error != null
                        ? TextButton(
                            onPressed: () => load(),
                            child: Text(error! + ' · 重试'),
                          )
                        : more
                        ? TextButton(
                            onPressed: () => load(),
                            child: const Text('继续加载'),
                          )
                        : Text(results.isEmpty ? '暂无符合条件的公开回放' : '已到末尾'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
