import 'package:purelive_astra_ui/library_field_64.dart';
import 'package:purelive_astra_ui/layout_host_64.dart';
import 'media_icons.dart';
import 'words.dart';
import 'package:material_ui/material_ui.dart';

import 'following.dart';
import 'collection_stats.dart';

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

enum HistoryPeriod {
  today('今天'), recent('近 7 天'),week('本周'),month('本月'),quarter('本季'),all('全部时间');
  const HistoryPeriod(this.label);
  final String label;

  bool includes(int? ago,DateTime date) {
    if (this==HistoryPeriod.all) return true;
    if (ago==null || ago<0) return false;
    final limit=switch(this) {
      HistoryPeriod.today=>1,HistoryPeriod.recent=>7,HistoryPeriod.week=>date.weekday,HistoryPeriod.month=>date.day,
      HistoryPeriod.quarter=>DateTime.utc(date.year,date.month,date.day)
          .difference(DateTime.utc(date.year,1+3*((date.month-1)~/3))).inDays+1,
      HistoryPeriod.all=>0,
    };
    return ago<limit;
  }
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
    this.journalRoom,
    this.backFromHost=false,
    this.referenceDate,this.visitAge=const {},
    this.revision=0,this.onInspectEvent,this.onInspectRoomEvent,this.onJournalDates,
    this.onDeleteEvents,this.onDeleteVisits,this.onExportEvents,
    this.onRemove,
    this.onSort,
    this.pagePlayback,
    this.orderLabel,
    this.groupByDay = true,
    this.division = const RoomDivision(),
    this.jump = true,
  });

  /// Newest first. A null limit means unbounded.
  final List<HistoryVisit> visits;
  final List<LocalWatchEvent> events;
  final FollowPhase phase;
  final int? limit;
  final Set<String> today;
  final bool journal;
  /// When set, [events] already contains only this room's events.
  final String? journalRoom;
  // Only the home shell owns back dispatch on its shared route.
  final bool backFromHost;
  final DateTime? referenceDate;
  final Map<String,int> visitAge;
  final int revision;
  final ValueChanged<int>? onInspectEvent;
  final void Function(int index,VoidCallback filterRoom)? onInspectRoomEvent;
  final Future<DateTimeRange?> Function(DateTimeRange? selected)? onJournalDates;
  final Future<bool> Function(List<int> indices)? onDeleteEvents;
  final Future<bool> Function(Set<String> ids)? onDeleteVisits;
  final Future<void> Function(List<int> indices)? onExportEvents;
  final JournalPreferences preferences;
  final ValueChanged<JournalPreferences> onPreferences;
  final ValueChanged<HistoryRequest> onRequest;
  final ValueChanged<FollowRoom> onOpen;
  final ValueChanged<FollowRoom>? onRemove;
  final ValueChanged<Set<String>>? onSort;
  final Widget Function(Iterable<String> Function() ids)? pagePlayback;
  final String? orderLabel;
  final bool groupByDay, jump;
  final RoomDivision division;
  final ValueChanged<Set<String>> onFollow;
  final VoidCallback onBack;
  @override
  State<HistorySurface> createState() => HistorySurfaceState();
}

class HistorySurfaceState extends State<HistorySurface> {
  late bool journal = widget.journal;
  bool oldest = false, filter = false;
  int _field = 0;
  int _category=0;
  int _page=0;
  Object? _pageScope;
  final query = TextEditingController();
  Set<String>? picked;
  late int period=widget.journalRoom==null?1:0;
  int kind=0;
  DateTimeRange? _customDays;
  ({String id,String label})? _roomFilter;
  final _eventScroll=ScrollController();

  void _onlyRoom(LocalWatchEvent event) {
    if (!mounted || !journal) return;
    setState((){
      _roomFilter=(id:event.room.id,label:event.room.host);
      eventSelection=null;
    });
    if (_eventScroll.hasClients) _eventScroll.jumpTo(0);
  }

  Future<void> _chooseDays() async {
    final pick=widget.onJournalDates;
    if (pick==null) return;
    final chosen=await pick(_customDays);
    if (!mounted || !journal || chosen==null) return;
    setState((){
      _customDays=chosen;
      eventSelection?.clear();
    });
  }

  final eventQuery=TextEditingController();
  Set<int>? eventSelection;
  bool oldestEvents=false;
  bool editing=false;
  @override
  void dispose() {
    query.dispose();
    _eventScroll.dispose();
    eventQuery.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(HistorySurface old) {
    super.didUpdateWidget(old);
    if (old.revision!=widget.revision) {
      eventSelection=null;
      final room=_roomFilter;
      if (room!=null && !widget.events.any((e)=>e.room.id==room.id)) _roomFilter=null;
    }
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
  bool get canStepBack=>journal
      ? eventSelection!=null || eventQuery.text.isNotEmpty || _roomFilter!=null || _customDays!=null
      : picked!=null || filter;

  bool stepBack() {
    if (!mounted || !canStepBack) return false;
    back();
    return true;
  }

  void back() {
    if (journal && eventSelection!=null) {
      setState(()=>eventSelection=null);
      return;
    }
    if (journal && eventQuery.text.isNotEmpty) {
      setState(eventQuery.clear);
      return;
    }
    if (journal && _roomFilter!=null) {
      setState(()=>_roomFilter=null);
      return;
    }
    if (journal && _customDays!=null) {
      setState(()=>_customDays=null);
      return;
    }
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
    if (widget.journalRoom!=null && action==HistoryRequest.clearEvents) {
      final remove=widget.onDeleteEvents;
      if (remove!=null && widget.events.isNotEmpty) {
        await remove(List<int>.generate(widget.events.length,(i)=>i,growable:false));
      }
      return;
    }
    if (action == HistoryRequest.clearEvents ||
        action == HistoryRequest.clearHistory) {
      final log = action == HistoryRequest.clearEvents;
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(log ? '清空本地观看记录？' : '清空历史记录？'),
          content: Text(log ? '将删除本机所有房间的观看事件。最近观看列表、关注和录制文件都会保留。' : '本地观看事件会保留。'),
          actions: [
            TextButton(
              autofocus:true,onPressed: () => Navigator.pop(c, false),
              child: const AstraText('取消'),
            ),
            FilledButton(
              style:FilledButton.styleFrom(backgroundColor:Theme.of(c).colorScheme.error,
                  foregroundColor:Theme.of(c).colorScheme.onError),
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
        ? ClientWords.of(context,'{count} 条',args:{'count':count})
        : ClientWords.of(context,'{count} / {limit} 条',args:{'count':count,'limit':widget.limit!});
    final options = journal
        ? {
            if (widget.journalRoom==null || widget.onExportEvents!=null)
              HistoryRequest.exportEvents: widget.journalRoom==null?'导出全部本地记录':ClientWords.of(context,'导出全部记录'),
            if (widget.events.isNotEmpty && (widget.journalRoom==null || widget.onDeleteEvents!=null))
              HistoryRequest.clearEvents:ClientWords.of(context,'清空本地记录'),
          }
        : {
            HistoryRequest.refresh: ClientWords.of(context,'刷新'),
            HistoryRequest.limit: ClientWords.of(context,'记录上限'),
            if (full) HistoryRequest.clearHistory: ClientWords.of(context,'清空历史记录'),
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
              eventSelection=null;
            }),
            child: Text(
              ClientWords.of(context,title),
              style: TextStyle(
                color: active ? pal.primary : pal.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    final page=LayoutBuilder(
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
              _category==3 && v.room.lane!=FollowLane.recorded ||
              _category>=4 && !HistoryPeriod.values[_category-3].includes(
                  widget.visitAge[v.room.id],widget.referenceDate??DateTime.now())) continue;
          final fields = switch (_field) {
            1=>[v.room.title],2=>[v.room.host],_=>[v.room.host,v.room.title,v.room.platform,v.room.id],
          };
          if (fields.any((field)=>field.toLowerCase().contains(needle))) {
            final key = widget.groupByDay ? v.day : (widget.orderLabel ?? '历史记录');
            (groups[key] ??= []).add(v);
          }
        }
        final scope = (needle,_category,_field,oldest,widget.orderLabel,
            widget.division.size,widget.division.count);
        if (_pageScope != scope) {
          _pageScope = scope;
          _page = 0;
        }
        final total = groups.values.fold<int>(0,(n,items)=>n+items.length);
        final pages = widget.division.pages(total);
        _page = _page.clamp(0,pages-1);
        final first = widget.division.start(total,_page);
        final last = widget.division.start(total,_page+1);
        final shown = <String,List<HistoryVisit>>{};
        int offset = 0;
        for (final group in groups.entries) {
          final length = group.value.length;
          final start = (first-offset).clamp(0,length);
          final end = (last-offset).clamp(0,length);
          if (end > start) shown[group.key] = group.value.sublist(start,end);
          offset += length;
          if (offset >= last) break;
        }
        void statistics() {
          AstraCountScope section(String title,Iterable<HistoryVisit> items)=>
              AstraCountScope(title,items.map((item)=>(platform:item.room.platform,
                group:ClientWords.of(context,item.room.lane==FollowLane.recorded?'回放':
                    item.room.lane==FollowLane.live?'直播':'其他'))),unit:'条');
          showAstraCounts(context,'观看历史统计',[
            if (pages>1) section('当前页',shown.values.expand((v)=>v)),
            if (needle.isNotEmpty || _category!=0 || pages>1)
              section('筛选结果',groups.values.expand((v)=>v)),
            section('全部历史',widget.visits),
          ]);
        }
        final removable=<String>{
          if (picked!=null) for (final group in groups.values) for (final v in group)
            if (picked!.contains(v.room.id)) v.room.id,
        };
        final categoryItems = <(String, String)>[
          ('cat_all', '全部'),
          ('cat_today', '今天'),
          ('cat_live', '直播'),
          ('cat_recorded', '回放'),
          if (widget.visitAge.isNotEmpty) ...const [
            ('cat_recent', '近 7 天'),
            ('cat_week', '本周'),
            ('cat_month', '本月'),
            ('cat_quarter', '本季'),
          ],
        ];
        // In compact Chinese layouts the first day and its actions share a
        // baseline. The date stays outside the movable tools.
        final inlineDay = !journal && full && !wide && !filter &&
            picked == null && shown.isNotEmpty &&
            (Localizations.of<ClientWords>(context, ClientWords) == null ||
             Localizations.localeOf(context).languageCode == 'zh') &&
            rect.maxWidth - margin * 2 >= 280 * scale +
                (widget.pagePlayback!=null && last-first>1 ? 48 : 0);
        Widget dayLabel(MapEntry<String,List<HistoryVisit>> section) => Text(
          '${ClientWords.of(context,section.key)} · ${section.value.length}',
          maxLines:1, overflow:TextOverflow.ellipsis,
          style: TextStyle(fontSize:14,fontWeight:FontWeight.w600,color:pal.primary),
        );
        final dockParts = <Part64>[
          if (!journal && full) ...[
            Part64(
              'search',
              ClientWords.of(context, filter ? '关闭筛选' : '筛选记录'),
              'tools',
              IconButton(
                onPressed: filter
                    ? resetFilter
                    : () => setState(() => filter = true),
                icon: Icon(filter ? Icons.close : AstraIcons.search),
                tooltip: ClientWords.of(context, filter ? '关闭筛选' : '筛选记录'),
              ),
            removable: false),
            if (picked == null) ...[
              if (widget.pagePlayback != null && last - first > 1)
                Part64(
                  'playback',
                  ClientWords.of(context, '连续播放'),
                  'tools',
                  widget.pagePlayback!(
                    () => shown.values
                        .expand((group) => group)
                        .map((v) => v.room.id),
                  ),
                ),
              Part64(
                'sort',
                ClientWords.of(context, widget.onSort != null ? '排序与标签' : '排序'),
                'tools',
                widget.onSort != null
                    ? IconButton(
                        tooltip:
                            ClientWords.of(context, '排序与标签') +
                            ' · ' +
                            ClientWords.of(context, widget.orderLabel ?? '最近'),
                        onPressed: () => widget.onSort!({
                          for (final group in groups.values)
                            for (final v in group) v.room.id,
                        }),
                        icon: const Icon(Icons.sort),
                      )
                    : TextButton(
                        onPressed: () => setState(() => oldest = !oldest),
                        child: AstraText(oldest ? '最早' : '最近'),
                      ),
              ),
              Part64(
                'batch',
                ClientWords.of(
                  context,
                  widget.onDeleteVisits == null ? '批量管理关注' : '批量管理',
                ),
                'tools',
                TextButton(
                  onPressed: () => setState(() => picked = <String>{}),
                  child: widget.onDeleteVisits == null
                      ? const AstraText('批量管理关注')
                      : const AstraText('批量管理'),
                ),
              ),
            ] else ...[
              Part64(
                'picked_count',
                ClientWords.of(context, '已选数量'),
                'tools',
                AstraText('已选 {count} 个', args: {'count': picked!.length}),
              ),
              Part64(
                'picked_menu',
                ClientWords.of(context, '选择当前结果'),
                'tools',
                PopupMenuButton<int>(
                  tooltip: '选择当前结果',
                  icon: const Icon(Icons.checklist),
                  onSelected: (n) => setState(() {
                    final ids = {
                      for (final group in groups.values)
                        for (final entry in group) entry.room.id,
                    };
                    if (picked == null) return;
                    if (n == 0) {
                      picked!.addAll(ids);
                    }
                    if (n == 1) {
                      for (final id in ids) {
                        if (!picked!.add(id)) picked!.remove(id);
                      }
                    }
                    if (n == 2) picked!.removeAll(ids);
                    if (n == 3) picked = ids;
                  }),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 0, child: Text('全选筛选结果')),
                    PopupMenuItem(value: 1, child: Text('反选筛选结果')),
                    PopupMenuItem(value: 2, child: Text('取消当前选择')),
                    PopupMenuItem(value: 3, child: Text('仅选筛选结果')),
                  ],
                ),
              ),
              Part64(
                'picked_cancel',
                ClientWords.of(context, '取消'),
                'tools',
                TextButton(
                  onPressed: () => setState(() => picked = null),
                  child: const AstraText('取消'),
                ),
              fixed: true),
              if (widget.onDeleteVisits != null)
                Part64(
                  'picked_delete',
                  ClientWords.of(context, '移除已选'),
                  'tools',
                  IconButton(
                    tooltip:
                        '移除当前筛选中已选的 ' + removable.length.toString() + ' 条历史',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: removable.isEmpty || editing
                        ? null
                        : () async {
                            setState(() => editing = true);
                            try {
                              final ok = await widget.onDeleteVisits!(
                                Set.unmodifiable(removable),
                              );
                              if (ok && mounted) setState(() => picked = null);
                            } finally {
                              if (mounted) setState(() => editing = false);
                            }
                          },
                  ),
                fixed: true),
              Part64(
                'picked_follow',
                ClientWords.of(context, '管理关注'),
                'tools',
                TextButton(
                  onPressed: picked!.isEmpty
                      ? null
                      : () {
                          widget.onFollow(Set.unmodifiable(picked!));
                          setState(() => picked = null);
                        },
                  child: const Text('管理关注'),
                ),
              ),
            ],
            if (filter) ...[
              for (final (index, item) in categoryItems.indexed)
                Part64(
                  item.$1,
                  ClientWords.of(context, item.$2),
                  'filters',
                  ChoiceChip(
                    label: AstraText(item.$2),
                    selected: index == _category,
                    onSelected: (_) => setState(() => _category = index),
                  ),
                ),
              if (picked != null)
                Part64(
                  'filter_match',
                  ClientWords.of(context, '当前匹配'),
                  'filters',
                  Text('当前匹配 ' + total.toString() + ' 间'),
                ),
            ],
          ],
        ];
        final heading = Row(
          children: [
            IconButton(
              onPressed: back,
              icon: const Icon(Icons.arrow_back),
              tooltip: ClientWords.of(context,'返回'),
            ),
            Expanded(
              child:widget.journalRoom!=null?Column(mainAxisSize:MainAxisSize.min,
                  crossAxisAlignment:CrossAxisAlignment.start,children:[
                const AstraText('本房间观看日志',maxLines:1,overflow:TextOverflow.ellipsis,
                    style:TextStyle(fontWeight:FontWeight.w600,fontSize:17)),
                Text(widget.journalRoom!,maxLines:1,overflow:TextOverflow.ellipsis,
                    style:TextStyle(fontSize:12,color:pal.onSurfaceVariant)),
              ]):Wrap(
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
                  if (journal || !full)
                    Text(journal?ClientWords.of(context,'仅保存在本机'):cap,
                      style:TextStyle(fontSize:12,color:pal.onSurfaceVariant))
                  else
                    Tooltip(message:ClientWords.of(context,'观看历史统计'),child:TextButton.icon(
                      style:TextButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:3),
                          minimumSize:const Size(40,30),tapTargetSize:MaterialTapTargetSize.shrinkWrap),
                      onPressed:statistics,icon:const Icon(Icons.bar_chart_rounded,size:17),
                      label:Text(cap,maxLines:1,overflow:TextOverflow.ellipsis))),

                ],
              ),
            ),
            if (inlineDay) dockParts.first.child,
            if (options.isNotEmpty) PopupMenuButton<HistoryRequest>(
              tooltip: ClientWords.of(context,'记录选项'),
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
                Icon(AstraIcons.recent, size: 36, color: pal.primary),
                const SizedBox(height: 8),
                AstraText(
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
                FilledButton.tonal(onPressed: run, child: AstraText(button)),
              ],
            ),
          ),
        );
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
        () => setState(() {
          query.clear();
          _category = 0;
        }),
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
              key: PageStorageKey(('visits',scope,_page)),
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
                  for (final section in shown.entries) ...[
                    if (!inlineDay || section.key != shown.keys.first)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical:10),
                          child: dayLabel(section),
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

        final searchField = Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: TextField(
            autofocus: true,
            controller: query,
            onChanged: (_) => setState(() {}),
            decoration: libraryField64(InputDecoration(
              prefixIcon: PopupMenuButton<int>(
                tooltip: '选择筛选范围',
                icon: const Icon(Icons.manage_search),
                initialValue: _field,
                onSelected: (v) => setState(() => _field = v),
                itemBuilder: (_) => [
                  for (final pair in const ['全部字段', '直播间标题', '主播名'].indexed)
                    PopupMenuItem(value: pair.$1, child: AstraText(pair.$2)),
                ],
              ),
              hintText: ClientWords.of(
                context,
                const ['主播、房间或平台', '直播间标题', '主播名'][_field],
              ),
              suffixIcon: IconButton(
                onPressed: () => setState(query.clear),
                icon: const Icon(Icons.clear),
                tooltip: ClientWords.of(context, '清空筛选'),
              ),
            ),Theme.of(context).colorScheme),
          ),
        );
        final top = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading,
            if (!journal && full)
              LayoutDock64(
                surface: 'historydock.${picked==null?'browse':'select'}.${filter?'filtered':'all'}',
                zones: filter
                    ? {
                        'tools': ClientWords.of(context, '工具'),
                        'filters': ClientWords.of(context, '筛选'),
                      }
                    : {'tools': ClientWords.of(context, '工具')},
                parts: inlineDay ? dockParts.skip(1).toList() : dockParts,
                builder: (lane) => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.journalRoom == null)
                      Row(
                        children: [
                          Expanded(child: navigation),
                          if (wide)
                            Expanded(
                              flex: 2,
                              child: Padding(
                                padding: EdgeInsets.only(right: margin),
                                child: lane('tools'),
                              ),
                            ),
                        ],
                      ),
                    const Divider(height: 1),
                    if (filter) ...[
                      searchField,
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: margin,
                          vertical: 4,
                        ),
                        child: lane('filters'),
                      ),
                    ],
                    if (!wide || widget.journalRoom != null)
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: margin,
                          vertical: 2,
                        ),
                        child: inlineDay ? Row(children: [
                            ConstrainedBox(
                              constraints:BoxConstraints(maxWidth:rect.maxWidth*.24),
                              child: dayLabel(shown.entries.first),
                            ),
                            const SizedBox(width:4),
                            Expanded(child:lane('tools')),
                          ]) : lane('tools'),
                      ),
                  ],
                ),
              )
            else ...[
              if (widget.journalRoom == null)
                Row(children: [Expanded(child: navigation)]),
              const Divider(height: 1),
            ],
          ],
        );
        return Column(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: rect.maxHeight * .72),
              child: SingleChildScrollView(child: top),
            ),
            if (!journal && ready && pages > 1)
              RoomPager(page:_page,pages:pages,jump:widget.jump,
                label:'共 $total 条',onMove:(page)=>setState(()=>_page=page)),
            Expanded(
              child: journal
                  ? events(rect.maxWidth >= 730 * scale, pal)
                  : records(),
            ),
          ],
        );
      },
    );
    return PopScope<Object?>(
      canPop:!canStepBack || !TickerMode.valuesOf(context).enabled,
      onPopInvokedWithResult:widget.backFromHost?null:(popped,_) {
        if (!popped) stepBack();
      },
      child:page,
    );
  }

  // Keep the source timestamps intact for filtering, grouping and selection.
  String _timeLabel(String value) {
    final split=value.indexOf(' ');
    final prefix=split<0?value:value.substring(0,split);
    if (!const {'今天','昨天','开始','停止','时间未知'}.contains(prefix)) return value;
    return ClientWords.of(context,prefix)+(split<0?'':value.substring(split));
  }

  Widget visitCard(HistoryVisit v, ColorScheme pal) {
    final room = v.room;
    final chosen = picked?.contains(room.id) ?? false;
    final span=(widget.groupByDay?'':ClientWords.of(context,v.day)+' ')+
        _timeLabel(v.from)+(v.until==null?'':' – '+_timeLabel(v.until!));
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
                            child: RoomSourceLabel(
                              room.statusKnown ? room.platform :
                                  room.platform+' · '+ClientWords.of(context,'状态未知'),
                              mark: room.siteMark,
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
                          const Icon(AstraIcons.recent, size: 14),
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
    final date=widget.referenceDate??DateTime.now();
    final range=HistoryPeriod.values[period];
    final term=eventQuery.text.trim().toLowerCase();
    final window=_customDays,room=_roomFilter;
    final filtered=window!=null || room!=null || period!=5 || kind!=0 || term.isNotEmpty;
    // Compare local calendar days, not elapsed 24-hour periods across DST.
    final today=DateTime.utc(date.year,date.month,date.day);
    int age(DateTime day)=>today.difference(DateTime.utc(day.year,day.month,day.day)).inDays;
    final youngest=window==null?null:age(window.end);
    final oldest=window==null?null:age(window.start);
    String rangeLabel(DateTimeRange days) {
      final words=MaterialLocalizations.of(context);
      final first=words.formatShortDate(days.start);
      return days.start==days.end?first:first+' – '+words.formatShortDate(days.end);
    }
    final selected=eventSelection;
    final indices=<int>[];
    for (final (i,e) in widget.events.indexed) {
      if (room!=null && e.room.id!=room.id || kind!=0 && e.stopped!=(kind==2)) continue;
      if (youngest!=null && oldest!=null) {
        if (e.daysAgo<youngest || e.daysAgo>oldest) continue;
      } else if (!range.includes(e.daysAgo,date)) {
        continue;
      }
      if (term.isNotEmpty &&
          ![e.room.host,e.room.title,e.room.platform,e.time].any((v)=>v.toLowerCase().contains(term))) continue;
      indices.add(i);
    }
    final visible=oldestEvents?indices.reversed.toList():indices;
    final target=selected==null?visible:visible.where(selected.contains).toList();
    void toggle(int index)=>setState((){
      if (selected!=null && !selected.add(index)) selected.remove(index);
    });
    void breakdown() {
      AstraCountScope section(String title,List<LocalWatchEvent> list) {
        final rooms=list.map((e)=>(e.room.platform,e.room.id)).toSet().length;
        return AstraCountScope(title,list.map((e)=>(platform:e.room.platform,group:ClientWords.of(context,e.stopped?'停止':'开始'))),
            unit:'条',hint:'涉及 '+rooms.toString()+' 个房间。同一房间可产生多条开始和停止记录。');
      }
      showAstraCounts(context,'本地观看统计',[
        if (selected!=null && target.isNotEmpty) section('已选择',[for (final i in target) widget.events[i]]),
        if (filtered) section('筛选结果',[for (final i in visible) widget.events[i]]),
        section('全部事件',widget.events),
      ]);
    }
    Widget control(String t, bool v, ValueChanged<bool> change) =>
        SwitchListTile(
          title: AstraText(t, style: const TextStyle(fontSize: 14)),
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
      key: const PageStorageKey('journal'),controller:_eventScroll,
      itemCount:1+visible.length,
      itemBuilder: (_, i) {
        if (i == 0)
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!wide && widget.journalRoom==null) prefsBox,
              TextField(controller:eventQuery,decoration:libraryField64(InputDecoration(
                labelText:'查找本地事件',hintText:'主播、标题、平台、房间号或时间',
                prefixIcon:const Icon(AstraIcons.search),
                suffixIcon:term.isEmpty?null:IconButton(icon:const Icon(Icons.close),tooltip:ClientWords.of(context,'清除搜索'),
                    onPressed:()=>setState((){eventQuery.clear();eventSelection?.clear();}))),Theme.of(context).colorScheme),
                onChanged:(_)=>setState(()=>eventSelection?.clear())),
              const SizedBox(height:8),
              choices(
                [for (final option in HistoryPeriod.values) ClientWords.of(context,option.label),
                 if (widget.onJournalDates!=null)
                   window==null?ClientWords.of(context,'自定义日期范围'):rangeLabel(window)],
                window==null?period:HistoryPeriod.values.length,
                (v) {
                  if (v==HistoryPeriod.values.length) { _chooseDays();return; }
                  setState(() {period=v;_customDays=null;eventSelection?.clear();});
                },
              ),
              if (room!=null) InputChip(
                avatar:const Icon(Icons.filter_alt_outlined,size:18),
                label:Text(room.label,maxLines:1,overflow:TextOverflow.ellipsis),
                onDeleted:()=>setState((){_roomFilter=null;eventSelection?.clear();})),
              choices(
                [for (final key in const ['全部事件','开始','停止']) ClientWords.of(context,key)],
                kind,
                (v) => setState(() {kind=v;eventSelection?.clear();}),
              ),
              Wrap(spacing:6,crossAxisAlignment:WrapCrossAlignment.center,children:[
                TextButton.icon(onPressed:breakdown,
                icon:const Icon(Icons.bar_chart_rounded,size:19),
                  label:Text('观看事件 · '+visible.length.toString()+' 条 · 按平台统计')),
                TextButton(onPressed:()=>setState(()=>oldestEvents=!oldestEvents),
                    child:AstraText(oldestEvents?'最早在前':'最近在前')),
                if (selected==null && widget.onDeleteEvents!=null && visible.isNotEmpty)
                  TextButton(onPressed:()=>setState(()=>eventSelection=<int>{}),child:const AstraText('批量选择')),
                if (selected!=null) ...[
                  TextButton(onPressed:()=>setState((){
                    if (selected.length==visible.length) {selected.clear();} else {selected.addAll(visible);}
                  }),child:AstraText(selected.length==visible.length?'取消全选':'全选筛选结果')),
                  TextButton(onPressed:()=>setState((){
                    for (final i in visible) {if (!selected.add(i)) selected.remove(i);}
                  }),child:const AstraText('反选')),
                  TextButton(onPressed:target.isEmpty || editing?null:() async {
                    setState(()=>editing=true);
                    try {
                      final ok=await widget.onDeleteEvents!(target);
                      if (ok && mounted) setState(()=>eventSelection=null);
                    } finally {
                      if (mounted) setState(()=>editing=false);
                    }
                  },child:Text('删除已选 '+target.length.toString()+' 条')),
                  TextButton(onPressed:()=>setState(()=>eventSelection=null),child:const Text('取消选择')),
                ],
                if (widget.onExportEvents!=null)
                  TextButton(onPressed:target.isEmpty?null:()=>widget.onExportEvents!(target),
                      child:AstraText(selected==null?'导出当前结果':'导出已选')),
              ]),
              if (visible.isEmpty) Padding(padding:const EdgeInsets.symmetric(vertical:12),
                child:Wrap(spacing:10,crossAxisAlignment:WrapCrossAlignment.center,children:[
                  Text(widget.events.isEmpty?'本机还没有观看事件':'当前时间和事件类型下没有记录'),
                  if (filtered)
                    TextButton(onPressed:()=>setState(() { period=5;kind=0;_roomFilter=null;_customDays=null;eventQuery.clear();eventSelection=null; }),child:const Text('查看全部事件')),
                ])),
            ],
          );
        final index=visible[i-1];
        final event=widget.events[index];
        return Material(
          color:selected?.contains(index)==true?pal.secondaryContainer:pal.surfaceContainerLow,
          child:InkWell(
            onTap:selected!=null?()=>toggle(index):widget.onInspectRoomEvent!=null
                ?()=>widget.onInspectRoomEvent!(index,()=>_onlyRoom(event))
                :widget.onInspectEvent==null?null:()=>widget.onInspectEvent!(index),
            onLongPress:widget.onDeleteEvents==null || selected!=null?null:
                ()=>setState(()=>eventSelection={index}),
            child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:12),
            child: Row(
              children: [
                if (selected!=null)
                  Icon(selected.contains(index)?Icons.check_box:Icons.check_box_outline_blank)
                else Icon(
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
                        '${event.room.platform} · ${ClientWords.of(context,event.stopped ? '停止观看' : '开始观看')}',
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
                    _timeLabel(event.time),
                    textAlign: TextAlign.end,
                    style: TextStyle(color: pal.onSurfaceVariant, fontSize: 12),
                  ),
                ),
              ],
            ),
          )),
        );
      },
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: wide && widget.journalRoom==null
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
