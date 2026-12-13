import 'words.dart';
import 'package:material_ui/material_ui.dart';

import 'following.dart';

/// Date labels and local timestamps come from the host, not the device clock.
/// The same room can have multiple events without duplicating the history card.
typedef HistoryVisit = ({
  FollowRoom room,
  String day,
  String from,
  String? until,
});
typedef LocalWatchEvent = ({
  FollowRoom room,
  String time,
  bool stopped,
  int daysAgo,
});
typedef JournalPreferences = ({bool enabled, bool starts, bool stops});

enum HistoryRequest {
  refresh,
  limit,
  clearHistory,
  exportEvents,
  clearEvents,
  discover,
}

class HistorySurface extends StatefulWidget {
  const HistorySurface({
    super.key,
    required this.visits,
    required this.events,
    required this.onRequest,
    required this.onOpen,
    required this.onFollow,
    required this.onBack,
    required this.onPreferences,
    required this.preferences,
    this.phase = FollowPhase.ready,
    this.limit = 50,
    this.today=const <String>{},
    this.journal = false,
    this.onRemove,
    this.onSort,
    this.orderLabel,
    this.groupByDay = true,
  });

  /// Newest first. A null limit means unbounded.
  final List<HistoryVisit> visits;
  final List<LocalWatchEvent> events;
  final FollowPhase phase;
  final int? limit;
  final Set<String> today;
  final bool journal;
  final JournalPreferences preferences;
  final ValueChanged<JournalPreferences> onPreferences;
  final ValueChanged<HistoryRequest> onRequest;
  final ValueChanged<FollowRoom> onOpen;
  final ValueChanged<FollowRoom>? onRemove;
  final ValueChanged<Set<String>>? onSort;
  final String? orderLabel;
  final bool groupByDay;
  final ValueChanged<Set<String>> onFollow;
  final VoidCallback onBack;
  @override
  State<HistorySurface> createState() => _HistorySurfaceState();
}

class _HistorySurfaceState extends State<HistorySurface> {
  late bool journal = widget.journal;
  bool oldest = false, filter = false;
  int _field = 0;
  int _category=0;
  final query = TextEditingController();
  Set<String>? picked;
  int period = 1, kind = 0;
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(HistorySurface old) {
    super.didUpdateWidget(old);
    if (widget.journal != old.journal) journal = widget.journal;
    if (widget.phase != FollowPhase.ready || widget.visits.isEmpty) {
      picked = null;
      filter = false;
      _category=0;
      query.clear();
    }
    picked?.retainAll(widget.visits.map((e) => e.room.id));
  }

  void resetFilter() => setState(() {
    filter = false;
    _category=0;
    query.clear();
  });
  void back() {
    if (!journal && picked != null) {
      setState(() => picked = null);
      return;
    }
    if (!journal && filter) {
      resetFilter();
      return;
    }
    widget.onBack();
  }

  Future<void> command(HistoryRequest action) async {
    if (action == HistoryRequest.clearEvents ||
        action == HistoryRequest.clearHistory) {
      final log = action == HistoryRequest.clearEvents;
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(log ? '清空本地观看记录？' : '清空历史记录？'),
          content: Text(log ? '最近看过的房间会保留。' : '本地观看事件会保留。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const AstraText('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('确定清空'),
            ),
          ],
        ),
      );
      if (!mounted || yes != true) return;
    }
    widget.onRequest(action);
  }

  @override
  Widget build(BuildContext context) {
    final pal = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final ready = widget.phase == FollowPhase.ready,
        full = ready && widget.visits.isNotEmpty;
    final count = ready ? widget.visits.length.toString() : '—';
    final cap = widget.limit == null
        ? '$count 条'
        : '$count / ${widget.limit} 条';
    final options = journal
        ? {
            HistoryRequest.exportEvents: '导出本地记录',
            if (widget.events.isNotEmpty) HistoryRequest.clearEvents: '清空本地记录',
          }
        : {
            HistoryRequest.refresh: '刷新',
            HistoryRequest.limit: '记录上限',
            if (full) HistoryRequest.clearHistory: '清空历史记录',
          };
    Widget tab(String title, bool index) {
      final active = index == journal;
      return Semantics(
        selected: active,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                width: 3,
                color: active ? pal.primary : Colors.transparent,
              ),
            ),
          ),
          child: TextButton(
            onPressed: () => setState(() {
              journal = index;
              picked = null;
            }),
            child: Text(
              title,
              style: TextStyle(
                color: active ? pal.primary : pal.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, rect) {
        final wide = rect.maxWidth >= 620 * scale,
            compact = rect.maxHeight < 480 && scale < 1.35;
        final columns = scale > 1.4 && rect.maxWidth < 520
            ? 1
            : rect.maxWidth < 520
            ? 2
            : rect.maxWidth < 820
            ? 3
            : rect.maxWidth < 1120
            ? 4
            : 6;
        final margin = compact && wide
            ? 26.0
            : rect.maxWidth < 520
            ? 10.0
            : 18.0;
        final needle = query.text.trim().toLowerCase();
        final groups = <String, List<HistoryVisit>>{};
        for (final v in oldest ? widget.visits.reversed : widget.visits) {
          if(_category==1 && !widget.today.contains(v.room.id) ||
              _category==2 && v.room.lane!=FollowLane.live ||
              _category==3 && v.room.lane!=FollowLane.recorded) continue;
          final fields = switch (_field) {
            1=>[v.room.title],2=>[v.room.host],_=>[v.room.host,v.room.title,v.room.platform,v.room.id],
          };
          if (fields.any((field)=>field.toLowerCase().contains(needle))) {
            final key = widget.groupByDay ? v.day : (widget.orderLabel ?? '历史记录');
            (groups[key] ??= []).add(v);
          }
        }
        final actions = <Widget>[
          if (picked == null) ...[
            if (widget.onSort!=null)
              IconButton(tooltip:'排序与标签 · '+(widget.orderLabel??'最近'),
                  onPressed:()=>widget.onSort!({for(final group in groups.values) for(final v in group) v.room.id}),
                  icon:const Icon(Icons.sort))
            else TextButton(
                onPressed: () => setState(() => oldest = !oldest),
                child: Text(oldest ? '最早' : '最近'),
              ),
            TextButton(
              onPressed: () => setState(() => picked = <String>{}),
              child: const Text('批量管理关注'),
            ),
          ] else ...[
            Text('已选 ${picked!.length} 个'),
            PopupMenuButton<int>(tooltip:'选择当前结果',icon:const Icon(Icons.checklist),
              onSelected:(n)=>setState(() {
                final ids={for(final group in groups.values) for(final entry in group) entry.room.id};
                if(picked==null) return;
                if(n==0) { picked!.addAll(ids); }
                if(n==1) {
                  for(final id in ids) { if(!picked!.add(id)) picked!.remove(id); }
                }
                if(n==2) picked!.removeAll(ids);
                if(n==3) picked=ids;
              }),itemBuilder:(_)=>const [
                PopupMenuItem(value:0,child:Text('全选筛选结果')),
                PopupMenuItem(value:1,child:Text('反选筛选结果')),
                PopupMenuItem(value:2,child:Text('取消当前选择')),
                PopupMenuItem(value:3,child:Text('仅选筛选结果')),
              ]),
            TextButton(
              onPressed: () => setState(() => picked = null),
              child: const AstraText('取消'),
            ),
            TextButton(
              onPressed: picked!.isEmpty
                  ? null
                  : () {
                      widget.onFollow(Set.unmodifiable(picked!));
                      setState(() => picked = null);
                    },
              child: const Text('管理已选'),
            ),
          ],
        ];
        final heading = Row(
          children: [
            IconButton(
              onPressed: back,
              icon: const Icon(Icons.arrow_back),
              tooltip: '返回',
            ),
            Expanded(
              child: Wrap(
                direction: compact ? Axis.horizontal : Axis.vertical,
                crossAxisAlignment: compact
                    ? WrapCrossAlignment.center
                    : WrapCrossAlignment.start,
                spacing: compact ? 12 : 0,
                children: [
                  const AstraText(
                    '观看记录',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
                  ),
                  Text(
                    journal ? '仅保存在本机' : cap,
                    style: TextStyle(fontSize: 12, color: pal.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (!journal && full)
              IconButton(
                onPressed: filter
                    ? resetFilter
                    : () => setState(() => filter = true),
                icon: Icon(filter ? Icons.close : Icons.search),
                tooltip: filter ? '关闭筛选' : '筛选记录',
              ),
            PopupMenuButton<HistoryRequest>(
              tooltip: '记录选项',
              onSelected: command,
              itemBuilder: (_) => [
                for (final e in options.entries)
                  PopupMenuItem(value: e.key, child: Text(e.value)),
              ],
            ),
          ],
        );
        final navigation = SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [tab('历史记录', false), tab('本地观看记录', true)]),
        );
        Widget msg(
          String title,
          String detail,
          String button,
          VoidCallback run,
        ) => Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.history, size: 36, color: pal.primary),
                const SizedBox(height: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  detail,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: pal.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                FilledButton.tonal(onPressed: run, child: Text(button)),
              ],
            ),
          ),
        );
        final inlineTools =
            !wide &&
            picked == null &&
            groups.isNotEmpty &&
            rect.maxWidth - margin * 2 >= 280 * scale;
        Widget records() {
          if (widget.phase == FollowPhase.error)
            return msg(
              '读取观看记录失败',
              '请重试，或稍后再打开此页。',
              '重试',
              () => command(HistoryRequest.refresh),
            );
          if (ready && !full)
            return msg(
              '暂无观看记录',
              '打开直播间后，可以在这里找到它。',
              '去看热门',
              () => command(HistoryRequest.discover),
            );
          if (ready && groups.isEmpty)
            return msg(
              '没有匹配的记录',
              '换个关键词，或清空筛选。',
              '清空筛选',
              resetFilter,
            );
          final gap = rect.maxWidth < 520 ? 9.0 : 12.0;
          final width =
              (rect.maxWidth - 2 * margin - (columns - 1) * gap) / columns;
          final tile = SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: gap,
            mainAxisExtent: width * 9 / 16 + 70 * scale.clamp(1, 3) + 18,
          );
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            child: CustomScrollView(
              key: const PageStorageKey('visits'),
              slivers: [
                if (!ready) ...[
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('正在读取观看记录…'),
                    ),
                  ),
                  SliverGrid.builder(
                    gridDelegate: tile,
                    itemCount: columns * (compact ? 1 : 3),
                    itemBuilder: (_, i) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AspectRatio(
                          aspectRatio: 16 / 9,
                          child: ColoredBox(color: pal.surfaceContainerHighest),
                        ),
                        for (final fraction in [.7, .45])
                          Container(
                            margin: const EdgeInsets.only(top: 10),
                            width: width * fraction,
                            height: 12,
                            color: pal.surfaceContainerHighest,
                          ),
                      ],
                    ),
                  ),
                ] else
                  for (final section in groups.entries) ...[
                    SliverToBoxAdapter(
                      child: Row(
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                '${section.key} · ${section.value.length}',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: pal.primary,
                                ),
                              ),
                            ),
                          ),
                          if (inlineTools && section.key == groups.keys.first)
                            ...actions,
                        ],
                      ),
                    ),
                    SliverGrid.builder(
                      gridDelegate: tile,
                      itemCount: section.value.length,
                      itemBuilder: (_, i) => visitCard(section.value[i], pal),
                    ),
                  ],
                const SliverToBoxAdapter(child: SizedBox(height: 16)),
              ],
            ),
          );
        }

        final top = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            heading,
            Row(
              children: [
                Expanded(child: navigation),
                if (wide && !journal && full)
                  Flexible(flex:2,child:SingleChildScrollView(scrollDirection:Axis.horizontal,
                      child:Row(children:actions))),
              ],
            ),
            const Divider(height: 1),
            if (!journal && filter)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: margin),
                child: TextField(
                  autofocus: true,
                  controller: query,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: PopupMenuButton<int>(
                      tooltip:'选择筛选范围',icon:const Icon(Icons.manage_search),
                      initialValue:_field,onSelected:(v)=>setState(()=>_field=v),
                      itemBuilder:(_)=>[for (final pair in const ['全部字段','直播间标题','主播名'].indexed)
                        PopupMenuItem(value:pair.$1,child:Text(pair.$2))]),
                    hintText:const ['主播、房间或平台','直播间标题','主播名'][_field],
                    suffixIcon: IconButton(
                      onPressed: () => setState(query.clear),
                      icon: const Icon(Icons.clear),
                      tooltip: '清空筛选',
                    ),
                  ),
                ),
              ),
            if(!journal && filter)
              SingleChildScrollView(scrollDirection:Axis.horizontal,padding:EdgeInsets.symmetric(horizontal:margin),
                child:Row(children:[
                  for(final (index,label) in const ['全部','今天','直播','回放'].indexed)
                    Padding(padding:const EdgeInsets.only(right:8),
                      child:ChoiceChip(label:Text(label),selected:index==_category,
                          onSelected:(_)=>setState(()=>_category=index))),
                  if(picked!=null) Text('当前匹配 '+groups.values.fold<int>(0,(n,g)=>n+g.length).toString()+' 间'),
                ])),
            if (!wide && !inlineTools && !journal && full)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: margin),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: actions,
                  ),
                ),
              ),
          ],
        );
        return Column(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: rect.maxHeight * .72),
              child: SingleChildScrollView(child: top),
            ),
            Expanded(
              child: journal
                  ? events(rect.maxWidth >= 730 * scale, pal)
                  : records(),
            ),
          ],
        );
      },
    );
  }

  Widget visitCard(HistoryVisit v, ColorScheme pal) {
    final room = v.room;
    final chosen = picked?.contains(room.id) ?? false;
    final span = v.until == null ? (widget.groupByDay?v.from:v.day+' '+v.from) : '${v.from} – ${v.until}';
    return Semantics(
      selected: chosen,
      child: Material(
        color: pal.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: () {
            if (picked == null) {
              widget.onOpen(room);
              return;
            }
            setState(() {
              if (!picked!.add(room.id)) picked!.remove(room.id);
            });
          },
          onLongPress: widget.onRemove == null || picked != null
              ? null
              : () => widget.onRemove!(room),
          child: Column(
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (room.visibleCover != null)
                      room.visibleCover!
                    else if (room.cover != null)
                      Image(image: room.cover!, fit: BoxFit.cover)
                    else
                      ColoredBox(
                        color: pal.surfaceContainerHighest,
                        child: const Icon(Icons.live_tv),
                      ),
                    Positioned(
                      left: 5,
                      top: 5,
                      right: 5,
                      child: Row(
                        children: [
                          Flexible(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Text(
                                  room.platform,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (picked != null)
                            ColoredBox(
                              color: Colors.black87,
                              child: Icon(
                                chosen
                                    ? Icons.check_circle
                                    : Icons.circle_outlined,
                                color: Colors.white,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      Row(
                        children: [
                          if (room.visibleAvatar!=null || room.avatar != null) ...[
                            room.visibleAvatar??CircleAvatar(
                              backgroundImage: room.avatar,
                              radius: 13,
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  room.host,
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  room.title,
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: pal.onSurfaceVariant,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 1),
                      Row(
                        children: [
                          const Icon(Icons.history, size: 14),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              span,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: pal.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget events(bool wide, ColorScheme pal) {
    final prefs = widget.preferences;
    final logs = widget.events
        .where(
          (e) =>
              (period == 2 || e.daysAgo < (period == 0 ? 1 : 7)) &&
              (kind == 0 || e.stopped == (kind == 2)),
        )
        .toList();
    Widget control(String t, bool v, ValueChanged<bool> change) =>
        SwitchListTile(
          title: Text(t, style: const TextStyle(fontSize: 14)),
          value: v,
          onChanged: change,
        );
    final prefsBox = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: pal.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          child: Column(
            children: [
              control(
                '记录观看事件',
                prefs.enabled,
                (on) => widget.onPreferences((
                  enabled: on,
                  starts: prefs.starts,
                  stops: prefs.stops,
                )),
              ),
              if (prefs.enabled) ...[
                control(
                  '开始观看',
                  prefs.starts,
                  (on) => widget.onPreferences((
                    enabled: true,
                    starts: on,
                    stops: prefs.stops,
                  )),
                ),
                control(
                  '停止观看',
                  prefs.stops,
                  (on) => widget.onPreferences((
                    enabled: true,
                    starts: prefs.starts,
                    stops: on,
                  )),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          prefs.enabled ? '暂停记录会保留已有事件。' : '已暂停记录，仍可查看已有事件。',
          style: TextStyle(color: pal.onSurfaceVariant, fontSize: 13),
        ),
        const SizedBox(height: 10),
      ],
    );
    Widget choices(List<String> labels, int index, ValueChanged<int> select) =>
        Wrap(
          spacing: 7,
          children: [
            for (final x in labels.indexed)
              ChoiceChip(
                showCheckmark: false,
                label: Text(x.$2, style: const TextStyle(fontSize: 13)),
                selected: index == x.$1,
                onSelected: (_) => select(x.$1),
              ),
          ],
        );
    final pane = ListView.builder(
      key: const PageStorageKey('journal'),
      itemCount: 1 + logs.length,
      itemBuilder: (_, i) {
        if (i == 0)
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!wide) prefsBox,
              choices(
                ['今天', '近 7 天', '全部时间'],
                period,
                (v) => setState(() => period = v),
              ),
              choices(
                ['全部事件', '开始', '停止'],
                kind,
                (v) => setState(() => kind = v),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  '观看事件 · ${logs.length} 条',
                  style: TextStyle(
                    color: pal.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (logs.isEmpty) const Text('暂无匹配的观看事件'),
            ],
          );
        final event = logs[i - 1];
        return Material(
          color: pal.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Icon(
                  event.stopped
                      ? Icons.stop_circle_outlined
                      : Icons.play_circle_outline,
                  color: event.stopped ? pal.onSurfaceVariant : pal.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        event.room.host,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${event.room.platform} · ${event.stopped ? '停止观看' : '开始观看'}',
                        style: TextStyle(
                          color: pal.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    event.time,
                    textAlign: TextAlign.end,
                    style: TextStyle(color: pal.onSurfaceVariant, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 7,
                      child: SingleChildScrollView(child: prefsBox),
                    ),
                    const SizedBox(width: 22),
                    Expanded(flex: 13, child: pane),
                  ],
                )
              : pane,
        ),
      ),
    );
  }
}
