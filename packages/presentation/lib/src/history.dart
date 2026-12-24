part of '../astra_presentation.dart';

bool _canReadRoomJournal(Library store,Room room)=>store is WatchJournal &&
    store is RoomJournalKeys && !const {'file','direct'}.contains(room.id.source);

Future<void> _roomJournal(BuildContext context,Services s,Room room) async {
  if (!_canReadRoomJournal(s.library,room)) return;
  await Navigator.of(context,rootNavigator:true).pushNamed<void>('/watch_journal',arguments:room);
}

class _WatchHistory extends StatefulWidget {
  const _WatchHistory(this.s,this.open,this.back,this.discover,
      {super.key,this.tvFocus,this.journal=false,this.backFromHost=false,this.journalRoom})
      :assert(journalRoom==null || journal);
  final Room? journalRoom;
  final bool backFromHost;
  final FocusNode? tvFocus;
  final Services s;
  final _RoomOpen open;
  final VoidCallback back,discover;
  final bool journal;
  @override
  State<_WatchHistory> createState() => _WatchHistoryState();
}

class _WatchHistoryState extends State<_WatchHistory> with WidgetsBindingObserver {
  Library get library => widget.s.library;
  WatchJournal get journal => library as WatchJournal;
  late final _names = {...videoSites,for (final site in widget.s.catalog.all) site.id:site.title};
  late List<RecentVisit> _recent;
  late List<WatchObservation> _events;
  Map<String,Room> _links=const {};
  int _revision=0;
  bool _savingEvents=false;
  void _reload()=>setState(_read);
  Map<RoomId,RoomVisitSpan> _spans=const {};

  ({DateTime? day,String start,String? end}) _when(RecentVisit visit,DateTime now) {
    final span=_spans[visit.room.id];
    final from=span?.start,until=span?.stop;
    final day=from??until??visit.seen?.toLocal();
    if (from!=null && until!=null) {
      final stop=(_days(from,until)==0?'':_date(until,now)+' ')+_clock(until);
      return (day:day,start:_clock(from),end:stop);
    }
    final caption=day==null?'时间未知':from!=null?'开始 '+_clock(from):
        until!=null?'停止 '+_clock(until):_clock(day);
    return (day:day,start:caption,end:null);
  }
  late JournalPreferences _choices;
  late int _limit;
  Set<RoomId>? _selected;
  Timer? feedback;
  String? result;
  void _removeEntry(Room room) {
    try {journal.removeRecent(room.id);}
    catch (_) {notice(context,'未能移除这条记录');return;}
    feedback?.cancel();
    setState(() {
      _read();
      result='已从观看历史移除「'+_primaryRoomLabel(room)+'」';
    });
    feedback=Timer(Duration(seconds:MediaQuery.accessibleNavigationOf(context)?12:4),(){
      if (mounted) setState(()=>result=null);
    });
  }
  Timer? _midnight;
  void _scheduleDate() {
    _midnight?.cancel();
    final now=DateTime.now();
    _midnight=Timer(DateTime(now.year,now.month,now.day+1).difference(now),(){
      if (!mounted) return;
      setState((){});
      _scheduleDate();
    });
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state!=AppLifecycleState.resumed || !mounted) return;
    _scheduleDate();
    setState((){});
  }
  @override void dispose(){
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    feedback?.cancel();
    super.dispose();
  }
  int _filter=0;
  int _page=0;
  Object? _pageScope;
  RoomDivision get _division => _PagePolicy.read(library,'history')
      .division(library,defaultOn:false);
  String _search='';
  KeywordScope _field=KeywordScope.all;
  RoomOrder _order = RoomOrder.legacy;
  Future<void> _openPage(Room first,{Iterable<Room>? origin}) async {
    await widget.open(first,origin:origin);
    if(mounted) setState(_read);
  }
  Future<void> _sort(Set<String> ids) async {
    if (await _roomOrder(context,widget.s,'history',ids,snapshot:_recent.map((visit)=>visit.room)) && mounted) setState(_read);
  }
  final _surface=GlobalKey<HistorySurfaceState>();
  bool _stepBack() {
    if (_surface.currentState?.stepBack()==true) return true;
    if (_selected!=null) {
      setState(()=>_selected=null);
      return true;
    }
    if (_search.isNotEmpty) {
      setState(()=>_search='');
      return true;
    }
    return false;
  }
  Future<void> _manageSelection(Set<String> keys) async {
    final rooms=[for(final visit in _recent) if(keys.contains(visit.room.id.key)) visit.room];
    if(rooms.isEmpty) {notice(context,'请先选择房间');return;}
    final changed=await _organize(context,widget.s,rooms:rooms,selected:keys);
    if(!mounted) return;
    setState(() {
      if(changed) _selected=null;
      _read();
    });
  }
  Future<void> _options(Room room) async {
    final saved=library.follows(room.id);
    final action=await _shelfOptions(context,room,['打开房间',saved?'取消关注':'关注房间','从观看历史移除']);
    if (!mounted) return;
    if (action==0) await widget.open(room);
    if(action==1) await _setFollowing(context,widget.s,room,!saved);
    if (action==2 && await _confirm('从观看历史移除「'+room.name+'」？其他房间和关注会保留。','移除') && mounted) {
      _removeEntry(room);
      return;
    }
    if (mounted) setState(_read);
  }
  Widget _shelf(DateTime now,FocusNode focus) {
    final rows=<_ShelfRoom>[];
    final q=_search.toLowerCase();
    final tags=q.isNotEmpty && _field==KeywordScope.all ?
        RoomOrdering.labels(library) : const <String,List<String>>{};
    for (final visit in _recent) {
      final room=visit.room;
      final stamp=_when(visit,now),at=stamp.day;
      final replay=room.status==Broadcast.replay || room.id.source=='replay' || room.timeshift!=null;
      final site=_roomSource(widget.s,room);
      if (_filter==1 && (at==null || _days(at,now)!=0) ||
          _filter==2 && (replay || room.status!=Broadcast.live) ||
          _filter==3 && !replay || _filter>=4 && !HistoryPeriod.values[_filter-3].includes(
              at==null?null:_days(at,now),now)) continue;
      if (q.isNotEmpty && !_field.text(room,extra:[site,...?tags[room.id.key]]).contains(q)) continue;
      rows.add((room:room,caption:at==null ? site:_date(at,now)+' '+stamp.start+
          (stamp.end==null?'':' – '+stamp.end!),
          marked:_selected?.contains(room.id)==true));
    }
    final eligible=<String>{
      if (_selected!=null) for (final row in rows) if (_selected!.contains(row.room.id)) row.room.id.key,
    };
    final division = _division;
    final scope = (_filter,_search,_order,_field,division.count,division.size);
    if (scope != _pageScope) {
      _pageScope = scope;
      _page = 0;
    }
    final pages = division.pages(rows.length);
    _page = _page.clamp(0,pages-1);
    final suffix = pages > 1 ? '  ·  第 ${_page+1} / $pages 页' : '';
    final pageRows=division.slice(rows,_page);
    return _TvShelf(s:widget.s,focus:focus,title:'观看历史  ·  '+rows.length.toString()+suffix,
      revision:(scope,_page),items:pageRows,onMenu:widget.back,onOptions:_options,
      empty:_recent.isEmpty?'还没有观看记录':'没有对应的观看记录，请调整筛选条件',
      onOpen:(room) async {
        final selected=_selected;
        if (selected!=null) {
          setState((){ if (!selected.add(room.id)) selected.remove(room.id); });
          return;
        }
        await widget.open(room,origin:pageRows.map((row)=>row.room));
        if (mounted) setState(_read);
      },actions:[
        if (_selected==null) ...[
          _action('刷新',()=>_request(HistoryRequest.refresh)),
          if(pageRows.length>1) ...[
            _action('一键轮播本页',()=>_playPage(context,widget.s,_openPage,pageRows.map((r)=>r.room),quick:true)),
            _action('本页轮播与换台',()=>_playPage(context,widget.s,_openPage,pageRows.map((r)=>r.room))),
          ],
          _action('按平台统计',()=>_roomBreakdown(context,widget.s,'观看历史统计',
              rows.map((v)=>v.room),page:pages>1?division.slice(rows,_page).map((v)=>v.room):null,
              all:_recent.map((v)=>v.room),unit:'条',allLabel:'全部历史')),
          _action('保留数量 · '+(_limit==0?'不限':_limit.toString()),()=>_request(HistoryRequest.limit)),
          _action('清空历史',() async {
            if (_recent.isEmpty) { notice(context,'暂无观看记录'); return; }
            if (await _confirm('清空观看历史？本地事件会保留。','确定清空') && mounted) {
              await _request(HistoryRequest.clearHistory);
            }
          }),
          _action('批量管理',()=>setState(()=>_selected=<RoomId>{})),
          _action('排序 · '+_order.title,()=>_sort(rows.map((row)=>row.room.id.key).toSet())),
          _action('本地事件',() async {
            await Navigator.of(context).push(MaterialPageRoute<void>(builder:(ctx)=>Scaffold(
              body:SafeArea(child:_WatchHistory(widget.s,widget.open,()=>Navigator.pop(ctx),(){
                Navigator.pop(ctx);
                widget.discover();
              },journal:true)))));
            if (mounted) setState(_read);
          }),
        ] else ...[
          if (library is JournalEditing)
            _action('移除筛选内已选 · '+eligible.length.toString(),() async {
              if (_selected!.isEmpty) { notice(context,'请先选择记录');return; }
              if (eligible.isEmpty) {notice(context,'当前筛选中没有已选历史');return;}
              final removed=await _deleteVisits(eligible);
              if (removed && mounted) setState(()=>_selected=null);
            }),
          _action('管理已选 · '+_selected!.length.toString(),()=>_manageSelection(
              _selected!.map((id)=>id.key).toSet())),
          _action('反选当前列表',()=>setState(() {
            for(final row in rows) {
              if(!_selected!.add(row.room.id)) _selected!.remove(row.room.id);
            }
          })),
          _action('全选当前列表',()=>setState(()=>_selected!.addAll(rows.map((item)=>item.room.id)))),
          _action('取消',()=>setState(()=>_selected=null)),
        ],
      ],filters:[
        if (pages > 1) ...[
          _action(_page == 0 ? '已是首页' : '上一页',(){
            if (_page>0) setState(()=>_page--);
          }),
          if (library.preference('page_show_goto_button') != false)
            _action('跳至第 '+(_page+1).toString()+' 页',() async {
              final picker = _remotePage(widget.s);
              if (picker == null) return;
              final target = await picker(context,_page,pages);
              if (mounted && target != null && _pageScope == scope) setState(()=>_page=target);
            }),
          _action(_page+1 == pages ? '已是末页' : '下一页',(){
            if (_page+1<pages) setState(()=>_page++);
          }),
        ],
        for (final pair in const ['全部','今天','直播','回放','近 7 天','本周','本月','本季'].indexed)
          _action(pair.$2,()=>setState(()=>_filter=pair.$1),active:_filter==pair.$1),
        _action(_search.isEmpty?'查找记录':'清除搜索',() async {
          if (_search.isNotEmpty) { setState(()=>_search=''); return; }
          final choice=await _systemChoice(context,true,'关键词范围',[for(final k in KeywordScope.values) k.label]);
          if (!mounted || choice==null) return;
          final field=KeywordScope.values[choice];
          final query=await _TvEditor.of(widget.s).askFor(context,widget.s,'查找观看记录',field.label);
          if (mounted && query!=null) setState((){_search=query;_field=field;});
        },active:_search.isNotEmpty),
      ]);
  }
  String _pad(int value) => value.toString().padLeft(2,'0');
  String _clock(DateTime at) => _pad(at.hour) + ':' + _pad(at.minute);
  int _days(DateTime at,DateTime today) => DateTime.utc(today.year,today.month,today.day)
      .difference(DateTime.utc(at.year,at.month,at.day)).inDays;
  String _date(DateTime at,DateTime today) => switch (_days(at,today)) {
    0 => '今天', 1 => '昨天',
    _ => [if(at.year != today.year) at.year.toString(),_pad(at.month),_pad(at.day)].join('-'),
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleDate();
    _read();
  }

  void _read() {
    _limit = preferenceRules['historyLimit']!.normalize(library.preference('historyLimit')) as int;
    _choices = (
      enabled:library.preference('localWatchJournalEnabled') == true,
      starts:library.preference('localWatchJournalStarts') != false,
      stops:library.preference('localWatchJournalStops') != false,
    );
    final scoped=widget.journalRoom;
    if (scoped!=null) {
      final index=library as RoomJournalKeys;
      final key=index.observationKey(scoped.id);
      final records=index is RoomObservationReader?index.observationsFor(scoped.id):journal.observations();
      _events=[for (final event in records)
          if (event.refersTo(scoped.id) && event.roomHash==key) event];
      _links={key:scoped};
      _spans=const {};
      _recent=const [];
      _revision++;
      return;
    }
    final visits = journal.recentVisits();
    final byKey = {for(final row in visits) row.room.id:row};
    final preferences = RoomOrdering.read(library);
    _order = preferences.order('history');
    _recent = [for (final room in preferences.sorted(library,'history',[for(final row in visits) row.room]))
        byKey[room.id]!];
    _selected?.retainAll(_recent.map((visit)=>visit.room.id));
    _events = journal.observations();
    final store=library;
    _revision++;
    _links=store is RoomJournalKeys?_findRooms(store as RoomJournalKeys):const {};
    _spans=store is RoomJournalKeys?latestWatchSpans(store as RoomJournalKeys,_recent,_events):const {};
  }

  Future<bool> _confirm(String title,String choice) async => await showDialog<bool>(
      context:context,builder:(ctx) => AlertDialog(title:Text(title),actions:[
        TextButton(autofocus:true,onPressed:() => Navigator.pop(ctx,false),child:const AstraText('取消')),
        FilledButton(onPressed:() => Navigator.pop(ctx,true),child:Text(choice)),
      ])) == true;

  Future<void> _request(HistoryRequest action) async {
    // Room-scoped deletion goes through removeEvents(snapshot), never the
    // global clear operation. Refresh and export read this room's list.
    if (widget.journalRoom!=null && action!=HistoryRequest.refresh &&
        action!=HistoryRequest.exportEvents) return;
    try {
      switch (action) {
        case HistoryRequest.clearEvents:
          journal.clearObservations();
        case HistoryRequest.clearHistory:
          library.clearHistory();
        case HistoryRequest.discover:
          widget.discover();
          return;
        case HistoryRequest.limit:
          if (!await _historyCapacity(context,widget.s)) return;
        case HistoryRequest.exportEvents:
          await _saveEvents(List.generate(_events.length,(i)=>i));
          return;
        case HistoryRequest.refresh:
          break;
      }
      if (mounted) setState(_read);
    } catch (_) { if (mounted) notice(context,'观看记录操作未完成'); }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    Widget withResult(Widget content)=>Column(children:[
      if(result case final label?) Material(color:Theme.of(context).colorScheme.surfaceContainerHigh,
        child:Row(children:[
          const SizedBox(width:14),const Icon(Icons.check_circle_outline,size:18),const SizedBox(width:8),
          Expanded(child:Semantics(liveRegion:true,child:Text(label,maxLines:1,overflow:TextOverflow.ellipsis))),
          IconButton(tooltip:'收起提示',onPressed:(){
            feedback?.cancel();setState(()=>result=null);
          },icon:const Icon(Icons.close,size:18)),
        ])),
      Expanded(key:const ValueKey('history-content'),child:content),
    ]);
    if (widget.tvFocus!=null) return withResult(_shelf(now,widget.tvFocus!));
    final choices = {for (final item in _recent) item.room.id.key:item.room};
    final visits = <HistoryVisit>[];
    final age=<String,int>{};
    for (final item in _recent) {
      final room=item.room;
      final stamp=_when(item,now),at=stamp.day;
      if (at!=null) age[room.id.key]=_days(at,now);
      visits.add((
        room:FollowRoom(id:room.id.key,host:room.name,title:room.playbackTitle,
          platform:_roomSource(widget.s,room),
          visibleCover:_VisibleCover(widget.s.covers,room.cover,480,allowRetry:true),
          visibleAvatar:room.avatar==null?null:_portraitImage(widget.s.covers,room.avatar,26),
          statusLabel:_roomStatusLabel(room),
          statusKnown:room.id.source=='replay' || room.timeshift!=null || room.status!=Broadcast.unknown,
          lane:room.id.source=='replay'||room.timeshift!=null?FollowLane.recorded:switch (room.status) {
            Broadcast.live => FollowLane.live, Broadcast.replay => FollowLane.recorded, _ => FollowLane.offline,
          }),
        day:at == null ? '早前记录' : _date(at,now),from:stamp.start,until:stamp.end,
      ));
    }
    final events = <LocalWatchEvent>[];
    for (final event in _events) {
      final room=_linkedRoom(event);
      final site=_eventSite(event,room);
      events.add((
        room:FollowRoom(id:event.roomHash,host:event.label.isEmpty ? site : event.label,
          title:room==null?'':room.id.source=='replay'?room.title:[room.title,room.id.value,room.publicHandle].join(' '),
          platform:site,lane:FollowLane.offline),
        time:_date(event.at,now) + ' ' + _clock(event.at),
        stopped:event.stopped,daysAgo:_days(event.at,now),
      ));
    }
    return withResult(HistorySurface(
      key:_surface,backFromHost:widget.backFromHost,
      journalRoom:widget.journalRoom==null?null:_primaryRoomLabel(widget.journalRoom!),
      division:_division,jump:library.preference('page_show_goto_button')!=false,
      pagePlayback:(ids)=>_pagePlayback(context,widget.s,_openPage,()=>ids().map((id)=>choices[id]).whereType<Room>()),
      onSort:_sort,orderLabel:_order.title,groupByDay:_order==RoomOrder.legacy || _order==RoomOrder.reverse,
      referenceDate:now,visitAge:age,today:{for(final e in age.entries) if(e.value==0) e.key},
      journal:widget.journal,visits:visits,events:events,limit:_limit == 0 ? null : _limit,
      preferences:_choices,onPreferences:(options) {
        savePreferenceGroup(library,{
          'localWatchJournalEnabled':options.enabled,
          'localWatchJournalStarts':options.starts,
          'localWatchJournalStops':options.stops,
        });
        setState(() => _choices = options);
      },
      onRequest:_request,onBack:widget.back,
      revision:_revision,onInspectRoomEvent:_inspectEvent,onJournalDates:_journalDates,
      onDeleteVisits:library is JournalEditing?_deleteVisits:null,
      onDeleteEvents:library is JournalEditing?_deleteEvents:null,
      onExportEvents:widget.s.saveJournalText!=null?_saveEvents:null,
      onOpen:(item) async {
        final room = choices[item.id];
        if (room == null) return;
        await widget.open(room);
        if (mounted) setState(_read);
      },
      onRemove:(item) async {
        final room = choices[item.id];
        if (room == null || !await _confirm('从观看历史移除「'+room.name+'」？其他房间和关注会保留。','移除') || !mounted) return;
        _removeEntry(room);
      },
      onFollow:_manageSelection,
    ));
  }
}

Future<void> _tvRoomJournal(BuildContext context,Library library,Room room) async {
  final active=library.preference('localWatchJournalEnabled')==true;
  final starts=library.preference('localWatchJournalStarts')!=false;
  final stops=library.preference('localWatchJournalStops')!=false;
  final state=!active?'未开启本地观看记录':!starts && !stops?'已暂停记录':
      starts && stops?'记录开始和停止':starts?'只记录开始':'只记录停止';
  final entries=library is RoomJournal?(library as RoomJournal).eventsFor(room.id):const <RoomVisitEvent>[];
  final body=[
    state,
    if (entries.isEmpty) '本机还没有这个房间的观看事件。' else ...[
      '最近 '+entries.length.toString()+' 条事件',
      for (final item in entries) item.at.toLocal().toString().split('.').first+
          (item.stopped?'　停止':'　开始'),
    ],
    '可在观看历史的「本地记录」中管理记录和导出。',
  ].join('\n\n');
  final full=library is RoomJournalKeys && library is WatchJournal;
  final choice=await _systemChoice(context,true,room.name.isEmpty?_primaryRoomLabel(room):room.name,
      [ClientWords.of(context,'关闭'),if (full) ClientWords.of(context,'本房间观看日志')],info:body);
  if (choice==1 && context.mounted && ModalRoute.isCurrentOf(context)==true) {
    await Navigator.of(context,rootNavigator:true).pushNamed<void>('/watch_journal',arguments:room);
  }
}
