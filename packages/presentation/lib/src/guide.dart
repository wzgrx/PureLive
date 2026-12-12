part of '../astra_presentation.dart';

class _ProgrammeList extends StatefulWidget {
  const _ProgrammeList(this.guide, this.channel);
  final Guide guide;
  final Room channel;
  @override
  State<_ProgrammeList> createState() => _ProgrammeListState();
}

class _ProgrammeListState extends State<_ProgrammeList> {
  List<Programme> entries = [];
  bool loading = false, earlier = false;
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
    if (guide.count == 0 || force) {
      setState(() => loading = true);
      await guide.reload(channels: false);
    }
    if (mounted)
      setState(() {
        entries = guide.programmes(widget.channel);
        loading = false;
      });
  }

  Future<void> select() async {
    final all = widget.guide.guideIds;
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

  String two(int n) => n.toString().padLeft(2, '0');
  String time(DateTime at) => two(at.hour) + ':' + two(at.minute);
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final items = earlier
        ? entries
        : entries.where((p) => p.end.isAfter(now)).toList();
    return Material(
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 14),
              const Expanded(
                child: Text(
                  '节目单',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                ),
              ),
              IconButton(
                tooltip: earlier ? '从当前开始' : '包括已播',
                onPressed: () => setState(() => earlier = !earlier),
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
                          info.start.month.toString() +
                          '/' +
                          info.start.day.toString() +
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
                        onTap: info.detail.isEmpty
                            ? null
                            : () => showDialog<void>(
                                context: ctx,
                                builder: (d) => AlertDialog(
                                  title: Text(info.name),
                                  content: SingleChildScrollView(
                                    child: Text(info.detail),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(d),
                                      child: const Text('关闭'),
                                    ),
                                  ],
                                ),
                              ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
