part of '../astra_presentation.dart';

class _ProgrammeList extends StatefulWidget {
  const _ProgrammeList(this.guide,this.channel,this.selectProgramme,{super.key,this.directFocus=false});
  final bool directFocus;
  final ValueChanged<Programme?> selectProgramme;
  final Guide guide;
  final Room channel;
  @override
  State<_ProgrammeList> createState() => _ProgrammeListState();
}

class _ProgrammeListState extends State<_ProgrammeList> {
  List<Programme> entries = [];
  bool loading = false, earlier = false;
  DateTime? selectedDate;
  Timer? tick;
  @override
  void initState() {
    super.initState();
    _read();
    tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    tick?.cancel();
    super.dispose();
  }

  Future<void> _read({bool force = false}) async {
    if (loading) return;
    final guide = widget.guide;
    final cached = guide.programmes(widget.channel);
    if (cached.isEmpty || force) {
      setState(() { loading = true; entries = cached; });
      if (guide is ScopedGuide) {
        await (guide as ScopedGuide).refreshFor(widget.channel);
      } else {
        await guide.reload(channels: false);
      }
    }
    if (mounted)
      setState(() {
        entries = guide.programmes(widget.channel);
        loading = false;
      });
  }

  Future<void> select() async {
    final service = widget.guide;
    final all = service is ScopedGuide ? (service as ScopedGuide).namesFor(widget.channel) : service.guideIds;
    var term = '';
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, redraw) {
          final ids = all
              .where((v) => v.toLowerCase().contains(term.toLowerCase()))
              .toList();
          return AlertDialog(
            title: const Text('匹配节目单频道'),
            content: SizedBox(
              width: 460,
              height: 440,
              child: Column(
                children: [
                  TextField(
                    decoration: const InputDecoration(hintText: '查找电视台'),
                    onChanged: (v) => redraw(() => term = v.trim()),
                  ),
                  ListTile(
                    title: const Text('自动匹配'),
                    onTap: () => Navigator.pop(ctx, ''),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: ids.length,
                      itemBuilder: (_, i) => ListTile(
                        title: Text(ids[i]),
                        onTap: () => Navigator.pop(ctx, ids[i]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (result != null && mounted) {
      widget.guide.map(widget.channel, result.isEmpty ? null : result);
      _read();
    }
  }

  Future<void> _details(Programme entry) async {
    final now = DateTime.now();
    final live = entry.contains(now), upcoming = entry.start.isAfter(now);
    final problem = live || upcoming ? null : widget.channel.station.unavailable(entry,now);
    final confirmed = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
      title:Text(entry.name),scrollable:true,
      content:Text([
        time(entry.start) + ' – ' + time(entry.end),
        if (upcoming) '节目尚未开始',
        ?problem,
        if (entry.detail.isNotEmpty) entry.detail,
      ].join('\n\n')),
      actions:[
        TextButton(onPressed:() => Navigator.pop(ctx),child:const Text('关闭')),
        if (!upcoming && problem == null)
          FilledButton(onPressed:() => Navigator.pop(ctx,true),child:Text(live ? '返回直播' : '播放回看')),
      ],
    ));
    if (mounted && confirmed == true) widget.selectProgramme(live ? null : entry);
  }

  String two(int n) => n.toString().padLeft(2, '0');
  String time(DateTime at) => two(at.toLocal().hour) + ':' + two(at.toLocal().minute);
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    DateTime day(DateTime at) {
      final d = at.toLocal();
      return DateTime(d.year,d.month,d.day);
    }
    final today = day(now);
    final dates = {for (final p in entries) day(p.start),today}.toList()..sort();
    String label(DateTime d) {
      if (d == today) return '今天';
      if (d == DateTime(now.year,now.month,now.day-1)) return '昨天';
      if (d == DateTime(now.year,now.month,now.day+1)) return '明天';
      return d.month.toString() + '/' + d.day.toString();
    }
    final chosen = dates.contains(selectedDate) ? selectedDate : null;
    final items = entries.where((p) => chosen == null ? earlier || p.end.isAfter(now) :
        day(p.start) == chosen || chosen == today && p.contains(now)).toList();
    return Material(
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  widget.channel.timeshift == null ? '节目单' : '回看中',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                ),
              ),
              IconButton(
                autofocus:widget.directFocus,
                tooltip: earlier ? '从当前开始' : '包括已播',
                onPressed: () => setState(() { selectedDate = null; earlier = !earlier; }),
                icon: Icon(earlier ? Icons.schedule : Icons.history),
              ),
              IconButton(
                tooltip: '手动匹配',
                onPressed: loading ? null : select,
                icon: const Icon(Icons.link),
              ),
              IconButton(
                tooltip: '更新节目单',
                onPressed: loading ? null : () => _read(force: true),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (widget.channel.timeshift != null)
            ListTile(dense:true,title:Text(widget.channel.timeshift!.name,maxLines:1,overflow:TextOverflow.ellipsis),
              trailing:TextButton(onPressed:() => widget.selectProgramme(null),child:const Text('返回直播'))),
          if (entries.isNotEmpty)
            SingleChildScrollView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:12),
              child:Row(children:[
                ChoiceChip(label:Text(earlier ? '全部' : '当前及以后'),selected:chosen == null,
                  onSelected:(_) => setState(() => selectedDate = null)),
                for (final d in dates) Padding(padding:const EdgeInsets.only(left:6),child:ChoiceChip(
                  label:Text(label(d)),selected:d == chosen,
                  onSelected:(v) => setState(() => selectedDate = v ? d : null))),
              ])),
          if (loading) const LinearProgressIndicator(),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Text(
                        loading
                            ? '正在读取节目单'
                            : widget.guide.error ??
                                  (entries.isEmpty
                                      ? '暂未匹配此频道，可手动选择对应电视台'
                                      : '暂无后续节目，可查看已播记录'),
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (ctx, i) {
                      final info = items[i];
                      final active = info.contains(now);
                      final prefix =
                          info.start.toLocal().month.toString() +
                          '/' +
                          info.start.toLocal().day.toString() +
                          '  ';
                      return ListTile(
                        selected: active,
                        leading: active ? const Icon(Icons.play_arrow) : null,
                        title: Text(info.name),
                        subtitle: Text(
                          prefix +
                              time(info.start) +
                              ' – ' +
                              time(info.end) +
                              (active ? '   正在播出' : ''),
                        ),
                        trailing: !active && info.end.isBefore(now) &&
                            widget.channel.station.unavailable(info,now) == null
                          ? const Icon(Icons.restore,semanticLabel:'可回看') : null,
                        onTap:() => _details(info),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
