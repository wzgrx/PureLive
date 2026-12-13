part of '../astra_presentation.dart';

class _WatchHistory extends StatefulWidget {
  const _WatchHistory(this.s,this.open,this.back,this.discover,{super.key,this.tvFocus,this.journal=false});
  final FocusNode? tvFocus;
  final Services s;
  final Future<void> Function(Room) open;
  final VoidCallback back,discover;
  final bool journal;
  @override
  State<_WatchHistory> createState() => _WatchHistoryState();
}

class _WatchHistoryState extends State<_WatchHistory> {
  Library get library => widget.s.library;
  WatchJournal get journal => library as WatchJournal;
  late final _names = {for (final site in widget.s.catalog.all) site.id:site.title};
  late List<RecentVisit> _recent;
  late List<WatchObservation> _events;
  late JournalPreferences _choices;
  late int _limit;
  Set<RoomId>? _selected;
  int _filter=0;
  String _search='';
  KeywordScope _field=KeywordScope.all;
  RoomOrder _order = RoomOrder.legacy;
  Future<void> _sort(Set<String> ids) async {
    if (await _roomOrder(context,widget.s,'history',ids) && mounted) setState(_read);
  }
  bool _stepBack() {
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
  void _followSelected() {
    final has=library.favorites.map((r)=>r.id).toSet();
    var count=0;
    for (final v in _recent) {
      if (_selected?.contains(v.room.id)==true && has.add(v.room.id)) {
        library.favorite(v.room,true);
        count++;
      }
    }
    setState(()=>_selected=null);
    notice(context,'新增关注 $count 个房间');
  }
  Future<void> _options(Room room) async {
    final saved=library.favorites.any((item)=>item.id==room.id);
    final action=await _shelfOptions(context,room,['打开房间',saved?'取消关注':'关注房间','从观看历史移除']);
    if (!mounted) return;
    if (action==0) await widget.open(room);
    if (action==1) library.favorite(room,!saved);
    if (action==2 && await _confirm('从历史中移除这个房间？','移除') && mounted) {
      journal.removeRecent(room.id);
    }
    if (mounted) setState(_read);
  }
  Widget _shelf(DateTime now,FocusNode focus) {
    final rows=<_ShelfRoom>[];
    final q=_search.toLowerCase();
    final tags=q.isNotEmpty && _field==KeywordScope.all ?
        RoomOrdering.labels(library) : const <String,List<String>>{};
    for (final visit in _recent) {
      final room=visit.room,at=visit.seen?.toLocal();
      final replay=room.status==Broadcast.replay || room.id.source=='replay' || room.timeshift!=null;
      final site=_names[room.id.source]??room.id.source;
      if (_filter==1 && (at==null || _days(at,now)!=0) ||
          _filter==2 && (replay || room.status!=Broadcast.live) ||
          _filter==3 && !replay) continue;
      if (q.isNotEmpty && !_field.text(room,extra:[site,...?tags[room.id.key]]).contains(q)) continue;
      rows.add((room:room,caption:at==null ? site:_date(at,now)+' '+_clock(at),
          marked:_selected?.contains(room.id)==true));
    }
    return _TvShelf(s:widget.s,focus:focus,title:'观看历史  ·  '+rows.length.toString(),
      revision:(_filter,_search,_order),items:rows,onMenu:widget.back,onOptions:_options,
      empty:_recent.isEmpty?'还没有观看记录':'没有对应的观看记录，请调整筛选条件',
      onOpen:(room) async {
        final selected=_selected;
        if (selected!=null) {
          setState((){ if (!selected.add(room.id)) selected.remove(room.id); });
          return;
        }
        await widget.open(room);
        if (mounted) setState(_read);
      },actions:[
        if (_selected==null) ...[
          _action('刷新',()=>_request(HistoryRequest.refresh)),
          _action('保留数量 · '+(_limit==0?'不限':_limit.toString()),()=>_request(HistoryRequest.limit)),
          _action('清空历史',() async {
            if (_recent.isEmpty) { notice(context,'暂无观看记录'); return; }
            if (await _confirm('清空观看历史？本地事件会保留。','确定清空') && mounted) {
              await _request(HistoryRequest.clearHistory);
            }
          }),
          _action('批量关注',()=>setState(()=>_selected=<RoomId>{})),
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
          _action('确认关注 · '+_selected!.length.toString(),_followSelected),
          _action('全选当前列表',()=>setState(()=>_selected!.addAll(rows.map((item)=>item.room.id)))),
          _action('取消',()=>setState(()=>_selected=null)),
        ],
      ],filters:[
        for (final pair in const ['全部','今天','直播','回放'].indexed)
          _action(pair.$2,()=>setState(()=>_filter=pair.$1),active:_filter==pair.$1),
        _action(_search.isEmpty?'查找记录':'清除搜索',() async {
          if (_search.isNotEmpty) { setState(()=>_search=''); return; }
          final choice=await _systemChoice(context,true,'关键词范围',[for(final k in KeywordScope.values) k.label]);
          if (!mounted || choice==null) return;
          final field=KeywordScope.values[choice];
          final query=await ask(context,'查找观看记录',field.label);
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
    _read();
  }

  void _read() {
    _limit = preferenceRules['historyLimit']!.normalize(library.preference('historyLimit')) as int;
    _choices = (
      enabled:library.preference('localWatchJournalEnabled') == true,
      starts:library.preference('localWatchJournalStarts') != false,
      stops:library.preference('localWatchJournalStops') != false,
    );
    final visits = journal.recentVisits();
    final byKey = {for(final row in visits) row.room.id:row};
    final preferences = RoomOrdering.read(library);
    _order = preferences.order('history');
    _recent = [for (final room in preferences.sorted(library,'history',[for(final row in visits) row.room]))
        byKey[room.id]!];
    _selected?.retainAll(_recent.map((visit)=>visit.room.id));
    _events = journal.observations();
  }

  Future<bool> _confirm(String title,String choice) async => await showDialog<bool>(
      context:context,builder:(ctx) => AlertDialog(title:Text(title),actions:[
        TextButton(autofocus:true,onPressed:() => Navigator.pop(ctx,false),child:const AstraText('取消')),
        FilledButton(onPressed:() => Navigator.pop(ctx,true),child:Text(choice)),
      ])) == true;

  Future<void> _request(HistoryRequest action) async {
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
          final raw = await ask(context,'保留最近观看的房间','0 表示不限制',initial:_limit.toString());
          if (!mounted || raw == null) return;
          final cap = int.tryParse(raw);
          if (cap == null || cap < 0) { notice(context,'输入非负整数'); return; }
          if (cap > 0 && cap < _recent.length &&
              !await _confirm('仅保留最近 $cap 个房间并移除更早的记录？','确定')) return;
          if (!mounted) return;
          journal.historyCapacity(cap);
        case HistoryRequest.exportEvents:
          if (!await _confirm('导出时间、平台和事件类型？文件会排除房号、昵称及会话编号。','选择位置')) return;
          if (!mounted) return;
          final saved = await widget.s.exportJournal();
          if (mounted && saved) notice(context,'已导出本地事件');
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
    if (widget.tvFocus!=null) return _shelf(now,widget.tvFocus!);
    final choices = {for (final item in _recent) item.room.id.key:item.room};
    final visits = <HistoryVisit>[];
    for (final item in _recent) {
      final room = item.room, at = item.seen;
      visits.add((
        room:FollowRoom(id:room.id.key,host:room.name,title:room.title,
          platform:_names[room.id.source] ?? room.id.source,
          visibleCover:_VisibleCover(widget.s.covers,room.cover,480),
          visibleAvatar:room.avatar==null?null:_portraitImage(widget.s.covers,room.avatar,26),
          lane:switch (room.status) {
            Broadcast.live => FollowLane.live, Broadcast.replay => FollowLane.recorded, _ => FollowLane.offline,
          }),
        day:at == null ? '早前记录' : _date(at,now),from:at == null ? '时间未知' : _clock(at),until:null,
      ));
    }
    final events = <LocalWatchEvent>[];
    for (final event in _events) {
      final site = _names[event.platform] ?? event.platform;
      events.add((
        room:FollowRoom(id:event.roomHash,host:event.label.isEmpty ? site : event.label,
          title:'',platform:site,lane:FollowLane.offline),
        time:_date(event.at,now) + ' ' + _clock(event.at),
        stopped:event.stopped,daysAgo:_days(event.at,now),
      ));
    }
    return HistorySurface(
      onSort:_sort,orderLabel:_order.title,groupByDay:_order==RoomOrder.legacy || _order==RoomOrder.reverse,
      journal:widget.journal,visits:visits,events:events,limit:_limit == 0 ? null : _limit,
      preferences:_choices,onPreferences:(options) {
        library.setPreference('localWatchJournalEnabled',options.enabled);
        library.setPreference('localWatchJournalStarts',options.starts);
        library.setPreference('localWatchJournalStops',options.stops);
        setState(() => _choices = options);
      },
      onRequest:_request,onBack:widget.back,
      onOpen:(item) async {
        final room = choices[item.id];
        if (room == null) return;
        await widget.open(room);
        if (mounted) setState(_read);
      },
      onRemove:(item) async {
        final room = choices[item.id];
        if (room == null || !await _confirm('从历史中移除这个房间？','移除') || !mounted) return;
        journal.removeRecent(room.id);
        setState(_read);
      },
      onFollow:(ids) {
        int added = 0;
        final existing = library.favorites.map((r) => r.id).toSet();
        for (final id in ids) {
          final room = choices[id];
          if (room == null || !existing.add(room.id)) continue;
          library.favorite(room,true);
          added++;
        }
        notice(context,'新增关注 $added 个房间');
      },
    );
  }
}
