part of '../astra_presentation.dart';

class _WatchHistory extends StatefulWidget {
  const _WatchHistory(this.s,this.open,this.back,this.discover,{this.journal=false});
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
    _recent = journal.recentVisits();
    _events = journal.observations();
  }

  Future<bool> _confirm(String title,String choice) async => await showDialog<bool>(
      context:context,builder:(ctx) => AlertDialog(title:Text(title),actions:[
        TextButton(onPressed:() => Navigator.pop(ctx,false),child:const Text('取消')),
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
    final choices = {for (final item in _recent) item.room.id.key:item.room};
    final visits = <HistoryVisit>[];
    for (final item in _recent) {
      final room = item.room, at = item.seen;
      visits.add((
        room:FollowRoom(id:room.id.key,host:room.name,title:room.title,
          platform:_names[room.id.source] ?? room.id.source,
          visibleCover:_VisibleCover(widget.s.covers,room.cover,480),
          avatar:_image(room.avatar,pixels:96),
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
