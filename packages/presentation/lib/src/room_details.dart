part of '../astra_presentation.dart';

Future<Room?> _details(BuildContext context, Services s, Room room,{ChatSession? chat}) {
  final panel = _RoomDetails(s, room,chat:chat);
  if (MediaQuery.sizeOf(context).width >= 650) {
    return showDialog<Room>(
      context: context,
      builder: (ctx) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: SizedBox(width: 480, child: panel),
      ),
    );
  }
  return showModalBottomSheet<Room>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: panel,
    ),
  );
}

class _RoomDetails extends StatefulWidget {
  const _RoomDetails(this.s, this.room,{this.chat});
  final ChatSession? chat;
  final Services s;
  final Room room;
  @override
  State<_RoomDetails> createState() => _DetailsState();
}

class _DetailsState extends State<_RoomDetails> {
  Library get store => widget.s.library;
  Room get room => widget.room;
  bool _matching=false;
  Future<void> _matchBroadcast() async {
    if (_matching) return;
    final replacement=await _enterLink(context,widget.s);
    if (!mounted || replacement==null) return;
    setState(()=>_matching=true);
    try {
      final provider=widget.s.catalog.lookup(room.id.source,Capability.playback);
      if (provider is! BroadcastMatch) return;
      final linked=await (provider as BroadcastMatch).matchBroadcast(room,replacement)
          .timeout(const Duration(seconds:15));
      if (!mounted || !store.follows(room.id)) return;
      final update=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('更新到同一主播的新场次？'),
        content:Text(linked.name+' · '+linked.title+'\n原来的标签、备注和观看记录会保留。'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('更新并打开'))],
      ));
      if(!mounted || update!=true || !store.follows(room.id)) return;
      store.refreshRoom(linked);
      Navigator.pop(context,linked);
    } catch (e) {
      if (mounted) notice(context,e is Failure ? e.description:'暂未取得场次信息，原关注已保留');
    } finally {
      if (mounted) setState(()=>_matching=false);
    }
  }
  late final note = TextEditingController(text: store.note(room.id));
  final search = TextEditingController();
  bool history = false;
  int page = 0;
  String? problem;
  @override
  void dispose() {
    note.dispose();
    search.dispose();
    super.dispose();
  }

  Widget identity(Room item, {Widget? action, VoidCallback? onTap}) {
    final image = item.avatar ?? item.cover;
    final source = widget.s.catalog.all
        .where((v) => v.id == item.id.source)
        .firstOrNull;
    return ListTile(
      onTap: onTap,
      leading:_portraitImage(widget.s.covers,image,40),
      title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          source?.title ?? item.id.source,
          if (item.id.source != 'direct') item.id.value,
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: action,
    );
  }

  void add(Room? other) {
    if (other == null || other.id == room.id) {
      setState(() => problem = other == null ? '请输入可识别的直播间链接' : '请选择另一个直播间');
      return;
    }
    store.connectRooms(room, other);
    search.clear();
    setState(() {
      page = 0;
      problem = null;
    });
  }

  Future<void> tag() async {
    final value = await ask(context, '添加标签', '标签名称');
    if (!mounted || value == null || value.trim().isEmpty) return;
    if (value.length > 80) {
      setState(() => problem = '标签应在 80 字以内');
      return;
    }
    store.setTags([room.id.key], value, remove: false);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final area = _AreaLink.fromRoom(widget.s,room);
    final stats = store.visits(room.id);
    final linked = store.related(room.id);
    final tags = store.tagsFor(room.id);
    final current = store.follows(room.id);
    final query = search.text.trim().toLowerCase();
    final choices = page == 2
        ? (history ? store.history : store.favorites)
              .where(
                (r) =>
                    r.id != room.id &&
                    !linked.any((l) => l.id == r.id) &&
                    [
                      r.name,
                      r.title,
                      r.id.value,
                    ].join(' ').toLowerCase().contains(query),
              )
              .toList()
        : <Room>[];
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            child: Row(
              children: [
                if (page != 0)
                  BackButton(
                    onPressed: () {
                      setState(() {
                        page = 0;
                        problem = null;
                      });
                      search.clear();
                    },
                  ),
                Expanded(
                  child: Text(
                    ['房间资料', room.name + ' · 房间备注', '关联直播间'][page],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const CloseButton(),
              ],
            ),
          ),
          if (problem != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                problem!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (page == 2) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                controller: search,
                onChanged: (_) => setState(() => problem = null),
                onSubmitted: (v) => add(widget.s.catalog.identify(v)),
                decoration: InputDecoration(
                  hintText: '直播间链接或搜索主播',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: '关联链接',
                    icon: const Icon(Icons.add_link),
                    onPressed: () =>
                        add(widget.s.catalog.identify(search.text)),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final pair in [(false, '从关注选择'), (true, '从历史选择')])
                    ChoiceChip(
                      label: Text(pair.$2),
                      selected: history == pair.$1,
                      onSelected: (_) => setState(() {
                        history = pair.$1;
                        search.clear();
                        problem = null;
                      }),
                    ),
                ],
              ),
            ),
            Flexible(
              child: choices.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('没有匹配项，可直接添加直播间链接。'),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: choices.length,
                      itemBuilder: (_, i) => identity(
                        choices[i],
                        action: const Icon(Icons.add_circle_outline),
                        onTap: () => add(choices[i]),
                      ),
                    ),
            ),
          ] else if (page == 1)
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    autofocus: true,
                    controller: note,
                    minLines: 3,
                    maxLines: 8,
                    maxLength: 2048,
                    decoration: const InputDecoration(
                      labelText: '备注内容',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: note.clear,
                      child: const Text('清空备注'),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => setState(() {
                          page = 0;
                          note.text = store.note(room.id);
                        }),
                        child: const AstraText('取消'),
                      ),
                      FilledButton(
                        onPressed: () {
                          store.annotate(room, note.text);
                          setState(() => page = 0);
                        },
                        child: const AstraText('保存'),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  identity(
                    room,
                    action: IconButton(
                      tooltip: current ? '取消关注' : '关注',
                      icon: Icon(
                        current ? Icons.favorite : Icons.favorite_border,
                      ),
                      onPressed: () =>
                          setState(() => store.favorite(room, !current)),
                    ),
                  ),
                  if (widget.chat case final chat?)
                    _RoomNotices(chat,room.chatRoom,tv:widget.s.televisionLayout),
                  if(current && room.id.source=='xiaohongshu')
                    ListTile(leading:const Icon(Icons.link),
                      title:Text(_matching?'正在核对主播身份':'关联本场直播链接'),
                      subtitle:Text(room.broadcastId.isEmpty?'仅关联同一主播的新场次':'当前场次 '+room.broadcastId),
                      onTap:_matching?null:_matchBroadcast),
                  if ((widget.s.catalog.lookup('replay',Capability.replay) as ReplayDirectory).sites.contains(room.id.source))
                    ListTile(
                      leading:const Icon(Icons.video_library_outlined),
                      title:const Text('查看主播回放'),
                      trailing:const Icon(Icons.chevron_right),
                      onTap:() async {
                        final selected = await Navigator.of(context).push<Room>(
                          MaterialPageRoute(builder:(_) => _Archives(widget.s,creator:room)));
                        if (mounted && selected != null) Navigator.pop(context,selected);
                      },
                    ),
                  if (RoomQueue.eligible(room))
                    ListTile(
                      leading:const Icon(Icons.event_available_outlined),
                      title:const Text('观看计划'),
                      onTap:() => _watchPlans(context,widget.s,room),
                    ),
                  if (RoomQueue.eligible(room))
                    ListTile(
                      leading:const Icon(Icons.playlist_add),
                      title:const Text('加入轮播列表'),
                      onTap:() {
                        RoomQueue(store).add([room]);
                        notice(context,'已加入轮播列表');
                      },
                    ),
                  if (area != null)
                    ListTile(
                      leading: const Icon(Icons.grid_view),
                      title: Text(area.title,maxLines:1,overflow:TextOverflow.ellipsis),
                      subtitle: Text(area.site.title + ' · 进入分区'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap:() async {
                        final selected = await Navigator.of(context).push<Room>(
                          MaterialPageRoute<Room>(builder:(ctx) =>
                            _AreaRooms(widget.s,area,(other,{origin}) async => Navigator.of(ctx).pop(other))),
                        );
                        if (mounted && selected != null) Navigator.of(context).pop(selected);
                      },
                    ),
                  if (stats.visits > 0 || room.started != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Text(
                        [
                          if (room.started != null)
                            '开播 ' +
                                room.started!
                                    .toLocal()
                                    .toString()
                                    .split('.')
                                    .first,
                          if (stats.visits > 0)
                            '看过 ' +
                                stats.visits.toString() +
                                ' 次 · 最近 ' +
                                stats.last!
                                    .toLocal()
                                    .toString()
                                    .split('.')
                                    .first,
                        ].join('\n'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ListTile(
                    leading: const Icon(Icons.edit_note),
                    title: const AstraText('房间备注'),
                    subtitle: Text(
                      store.note(room.id).isEmpty
                          ? '添加备注'
                          : store.note(room.id),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => setState(() {
                      note.text = store.note(room.id);
                      page = 1;
                    }),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 6,
                      children: [
                        for (final name in tags)
                          InputChip(
                            label: Text(name),
                            onDeleted: () => setState(
                              () => store.setTags(
                                [room.id.key],
                                name,
                                remove: true,
                              ),
                            ),
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.add, size: 18),
                          label: const AstraText('标签'),
                          onPressed: tag,
                        ),
                      ],
                    ),
                  ),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.hub_outlined),
                    title: const Text('关联直播间'),
                    trailing: const Icon(Icons.add),
                    onTap: () => setState(() => page = 2),
                  ),
                  for (final item in linked)
                    identity(
                      item,
                      onTap: () => Navigator.pop(context, item),
                      action: IconButton(
                        tooltip: '解除关联',
                        icon: const Icon(Icons.link_off),
                        onPressed: () =>
                            setState(() => store.disconnect(item.id)),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _RoomNotices extends StatelessWidget {
  const _RoomNotices(this.chat,this.id,{required this.tv});
  final ChatSession chat;
  final RoomId id;
  final bool tv;

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream:chat.bulletinChanges,builder:(ctx,_) {
      if (!chat.hasBulletin(id)) return const SizedBox.shrink();
      final time=chat.bulletin(id,BulletinField.schedule);
      final intro=chat.bulletin(id,BulletinField.introduction);
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if (time.isNotEmpty)
          ListTile(leading:const Icon(Icons.event_note_outlined),
            title:const Text('开播预告'),subtitle:Text(time)),
        if (intro.isNotEmpty)
          ExpansionTile(leading:const Icon(Icons.campaign_outlined),
            title:const Text('主播动态'),
            subtitle:Text(intro,maxLines:2,overflow:TextOverflow.ellipsis),
            expandedCrossAxisAlignment:CrossAxisAlignment.stretch,
            childrenPadding:const EdgeInsets.fromLTRB(16,4,16,14),
            children:[tv ? Text(intro) : SelectableText(intro)]),
      ]);
    });
}
