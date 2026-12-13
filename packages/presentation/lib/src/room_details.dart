part of '../astra_presentation.dart';

Future<Room?> _details(BuildContext context, Services s, Room room,{ChatSession? chat,ValueChanged<_RelatedOrigin>? onGroup}) {
  final panel = _RoomDetails(s, room,chat:chat,onGroup:onGroup);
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
  const _RoomDetails(this.s, this.room,{this.chat,this.onGroup});
  final ValueChanged<_RelatedOrigin>? onGroup;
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
  Widget identity(Room item,{Widget? action,VoidCallback? onTap}) {
    if(widget.s.televisionLayout) return Row(children:[
      Expanded(child:ColoredBox(color:_tvPanel,child:_TvRow(item.name,onTap??_toggle,
        leading:_ProfileMark(widget.s,item),value:_profileLabel(widget.s,item),autofocus:item.id==room.id))),
      if(action!=null) action,
    ]);
    return ListTile(onTap:onTap,leading:_ProfileMark(widget.s,item),
      title:Text(item.name,maxLines:1,overflow:TextOverflow.ellipsis),
      subtitle:Text(_profileLabel(widget.s,item),maxLines:1,overflow:TextOverflow.ellipsis),
      trailing:action);
  }

  Future<void> _toggle() async {
    await _setFollowing(context,widget.s,room,!store.follows(room.id));
    if(mounted) setState((){});
  }

  Future<void> _manageRelated() async {
    final result=await _roomSheet<(Room,_RelatedOrigin)>(context,_ManageRelated(widget.s,room),
        width:540,label:'关闭关联直播间',videoEnd:0);
    if(!mounted) return;
    if(result==null) { setState((){});return; }
    widget.onGroup?.call(result.$2);
    Navigator.pop(context,result.$1);
  }

  void _playRelated(Room selected) {
    final members=store.related(room.id);
    if(!members.any((v)=>v.id==selected.id)) { setState((){});return; }
    widget.onGroup?.call(_RelatedOrigin([room,...members]));
    Navigator.pop(context,selected);
  }

  Future<void> tag() async {
    if(await _assignTags(context,widget.s,{room.id.key}) && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final area = _AreaLink.fromRoom(widget.s,room);
    final stats = store.visits(room.id);
    final linked = store.related(room.id);
    final tags = store.tagsFor(room.id);
    final current = store.follows(room.id);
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
                Expanded(
                  child: Text(
                    '房间资料',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const CloseButton(),
              ],
            ),
          ),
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
                      onPressed:_toggle,
                    ),
                  ),
                  if(RelatedChange.supports(room.id) || room.id.publicPage!=null)
                    ListTile(leading:const Icon(Icons.share_outlined),title:const Text('分享直播间'),
                      onTap:()=>_shareCard(context,widget.s,room)),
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
                      onTap:() async {
                        await _queueAppend(context,widget.s,[room]);
                        if(mounted) setState((){});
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
                    onTap:() async {
                      if(await _editRoomNote(context,widget.s,room) && mounted) setState((){});
                    },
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
                  if(RelatedChange.supports(room.id) || linked.isNotEmpty) ...[
                    const Divider(),
                    ListTile(leading:const Icon(Icons.hub_outlined),title:const Text('关联直播间'),
                      subtitle:Text(linked.isEmpty?'通过链接、关注或历史添加':
                          '已关联 '+linked.length.toString()+' 个直播间 · 点击管理'),
                      trailing:const Icon(Icons.chevron_right),onTap:_manageRelated),
                    for(final item in linked) identity(item,onTap:()=>_playRelated(item),
                        action:const Icon(Icons.play_arrow_outlined)),
                  ],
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
