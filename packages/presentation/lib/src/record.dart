part of '../astra_presentation.dart';

const _states = {
  RecordPhase.idle: '已暂停',
  RecordPhase.waiting: '待开播',
  RecordPhase.starting: '正在连接',
  RecordPhase.recording: '录制中',
  RecordPhase.stopping: '正在保存',
  RecordPhase.saved: '已保存',
  RecordPhase.failed: '异常',
};

String _bytes(int size) => size >= 1073741824
    ? (size / 1073741824).toStringAsFixed(2) + ' GB'
    : (size / 1048576).toStringAsFixed(1) + ' MB';
String _duration(Duration d) => [
  d.inHours,
  d.inMinutes.remainder(60),
  d.inSeconds.remainder(60),
].map((n) => n.toString().padLeft(2, '0')).join(':');

class _RecordAction extends StatelessWidget {
  const _RecordAction(this.services, this.session, {this.row = false});
  final Services services;
  final WatchSession session;
  final bool row;
  @override
  Widget build(BuildContext context) {
    final recorder = services.recorder;
    final room = session.room;
    if (room == null || room.link?.scheme == 'file')
      return const SizedBox.shrink();
    return StreamBuilder<void>(
      stream: recorder.changes,
      builder: (ctx, _) {
        final t = recorder[room.id];
        final active = t != null && t.running;
        final text = active ? '停止录制' : '开始录制';
        void run() {
          if (active) {
            recorder.stop(t);
          } else {
            final live = session.info;
            recorder.start(
              room,
              selected: live == null ? null : live.lines[session.selected],
            );
          }
        }

        final icon = Icon(
          active ? Icons.stop_circle : Icons.fiber_manual_record_outlined,
          color: active
              ? const Color(0xffff5656)
              : row
              ? null
              : Colors.white,
        );
        if (row)
          return Column(
            children: [
              ListTile(
                leading: icon,
                title: Text(text),
                subtitle: t != null ? Text(t.note ?? _states[t.phase]!) : null,
                onTap: run,
              ),
              if (!['direct', 'iptv'].contains(room.id.source))
                SwitchListTile(
                  title: const Text('开播自动录制'),
                  value: t?.automatic ?? false,
                  onChanged: (v) => recorder.automatic(room, v),
                ),
            ],
          );
        return IconButton(tooltip: text, onPressed: run, icon: icon);
      },
    );
  }
}

Future<void> _recordSettings(BuildContext context, Services s) async {
  await showModalBottomSheet<void>(context:context,useSafeArea:true,
    showDragHandle:true,isScrollControlled:true,builder:(_)=>_recordOptions(s));
}

Widget _recordOptions(Services s) {
  final store=s.library;
  return StatefulBuilder(
      builder: (c, draw) {
        Widget option(String title, String key, {bool enabled = true}) =>
            SwitchListTile(
              title: Text(title),
              value: store.preference(key) == true,
              onChanged: enabled
                  ? (v) => draw(() => store.setPreference(key, v))
                  : null,
            );
        const limits = [0, 256, 512, 1024, 2048, 4096, 8192];
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(c).height * .8,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(
                title: Text('录制设置'),
                subtitle: Text('下次开始录制时生效。请在录制期间保持应用运行。'),
              ),
              option('同时保存弹幕', 'recordChat'),
              option(
                '弹幕中包含礼物',
                'recordGifts',
                enabled: store.preference('recordChat') == true,
              ),
              option('完成后尝试转封装为 MP4', 'remuxMP4'),
              ListTile(
                title: const Text('单个文件上限'),
                trailing: DropdownButton<int>(
                  value: limits.contains(store.preference('clipLimitMB'))
                      ? store.preference('clipLimitMB') as int
                      : 0,
                  items: [
                    for (final n in limits)
                      DropdownMenuItem(
                        value: n,
                        child: Text(n == 0 ? '不限' : n.toString() + ' MiB'),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null)
                      draw(() => store.setPreference('clipLimitMB', v));
                  },
                ),
              ),
              const ListTile(
                leading: Icon(Icons.folder_outlined),
                title: Text('应用录制目录'),
                subtitle: Text('原片与转封装文件分开保存。移除任务会保留文件，卸载应用前请先导出。'),
              ),
            ],
          ),
        );
      });
}

class _Records extends StatefulWidget {
  const _Records(this.s, this.open, this.goLive);
  final Services s;
  final Future<void> Function(Room) open;
  final VoidCallback goLive;
  @override
  State<_Records> createState() => _RecordsState();
}

class _RecordsState extends State<_Records> {
  Recorder get jobs => widget.s.recorder;
  bool saved = false;
  String filter = '全部';
  @override
  void initState() {
    super.initState();
    jobs.refresh();
  }

  Widget row(Iterable<Widget> items) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final w in items)
          Padding(padding: const EdgeInsets.only(right: 8), child: w),
      ],
    ),
  );
  Widget empty() => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.folder_special_outlined, size: 42),
          const SizedBox(height: 14),
          Text(
            saved
                ? '暂无已保存文件'
                : filter == '全部'
                ? '暂无录制任务'
                : '没有匹配的任务',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text('从直播间开始录制，任务会出现在这里。'),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: widget.goLive,
            icon: const Icon(Icons.live_tv),
            label: const Text('去看直播'),
          ),
        ],
      ),
    ),
  );
  Widget task(RecordTask t) {
    final label = t.running
        ? '停止录制'
        : t.phase == RecordPhase.failed
        ? '重试'
        : '开始录制';
    final start = t.started;
    final details = t.running && start != null
        ? _duration(DateTime.now().difference(start)) + ' · ' + _bytes(t.bytes)
        : t.note;
    final picture = _image(t.room.cover);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ListTile(
            leading: picture == null
                ? const Icon(Icons.live_tv)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: Image(
                      image: picture,
                      width: 68,
                      height: 42,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(Icons.live_tv),
                    ),
                  ),
            title: Text(
              t.room.name,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
            subtitle: Text(
              t.room.title,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
            onTap: () => widget.open(t.room),
            trailing: PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'auto') {
                  jobs.automatic(t.room, !t.automatic);
                }
                if (v == 'remove') jobs.forget(t);
              },
              itemBuilder: (_) => [
                if (!['direct', 'iptv'].contains(t.room.id.source))
                  PopupMenuItem(
                    value: 'auto',
                    child: Text(t.automatic ? '关闭开播自动录制' : '开播自动录制'),
                  ),
                if (!t.running)
                  const PopupMenuItem(
                    value: 'remove',
                    child: Text('移除任务，保留文件'),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    _states[t.phase]!,
                    if (t.automatic) '自动',
                    ?details,
                  ].join('  '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: t.phase == RecordPhase.failed
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.primary,
                  ),
                ),
                const Divider(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: () => setState(() => saved = true),
                      child: const Text('查看文件'),
                    ),
                    FilledButton.tonal(
                      onPressed: t.phase == RecordPhase.stopping
                          ? null
                          : () {
                              if (t.running) {
                                jobs.stop(t);
                              } else {
                                jobs.start(t.room);
                              }
                            },
                      child: Text(label),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _fileAction(String command, CapturedFile item) async {
    try {
      if (command == 'play') {
        await widget.open(jobs.archive.open(item));
      }
      if (command == 'convert') {
        final message = await jobs.convert(item);
        if (mounted) notice(context, message ?? '已另存 MP4，原片保留');
      }
      if (command == 'export') {
        final file = jobs.archive.open(item).link!;
        final message = await widget.s.exportFile(file);
        if (mounted && message != null) notice(context, message);
      }
      if (command == 'delete') {
        final yes = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('删除这份录制？'),
            content: Text(item.name + ' · ' + item.id),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('删除'),
              ),
            ],
          ),
        );
        if (yes == true) await jobs.remove(item);
      }
    } catch (e) {
      if (mounted)
        notice(context, e is Failure ? e.description : '操作失败，请检查文件或目录权限');
    }
  }

  Widget file(CapturedFile item) {
    final busy = jobs.converting.contains(item.id);
    final ext = item.id.split('.')[1].toUpperCase();
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.movie_outlined),
            title: Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              item.created.toLocal().toString().split('.').first +
                  ' · ' +
                  _bytes(item.size),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: PopupMenuButton<String>(
              onSelected: (v) => _fileAction(v, item),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'export', child: Text('导出原文件')),
                if (!busy && !item.id.endsWith('.mp4'))
                  const PopupMenuItem(value: 'convert', child: Text('另存为 MP4')),
                if (!busy)
                  const PopupMenuItem(value: 'delete', child: Text('删除文件')),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    busy
                        ? '正在转封装'
                        : item.incomplete
                        ? '中断原片 · ' + ext
                        : ext,
                  ),
                ),
                FilledButton.tonal(
                  onPressed: () => _fileAction('play', item),
                  child: const Text('播放'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: jobs.changes,
    builder: (ctx, _) {
      final cards = jobs.tasks.toList().reversed.toList();
      final groups = <String, List<RecordTask>>{
        '全部': cards,
        '录制中': cards.where((t) => t.running).toList(),
        for (final p in [
          RecordPhase.waiting,
          RecordPhase.saved,
          RecordPhase.failed,
          RecordPhase.idle,
        ])
          _states[p]!: cards.where((t) => t.phase == p).toList(),
      };
      final list = groups[filter]!;
      final count = saved ? jobs.files.length : list.length;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            row([
              for (final pair in [(false, '任务'), (true, '已保存文件')])
                ChoiceChip(
                  selected: saved == pair.$1,
                  label: Text(pair.$2),
                  onSelected: (_) => setState(() => saved = pair.$1),
                ),
            ]),
            if (!saved)
              row([
                for (final e in groups.entries)
                  ChoiceChip(
                    selected: filter == e.key,
                    label: Text(e.key + ' ' + e.value.length.toString()),
                    onSelected: (_) => setState(() => filter = e.key),
                  ),
              ]),
            Expanded(
              child: count == 0
                  ? empty()
                  : LayoutBuilder(
                      builder: (ctx, c) {
                        final columns = (c.maxWidth / 360).floor().clamp(1, 4);
                        return ListView.builder(
                          padding: const EdgeInsets.only(top: 8, bottom: 100),
                          itemCount: (count / columns).ceil(),
                          itemBuilder: (_, i) => Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (
                                int j = i * columns;
                                j < (i + 1) * columns;
                                j++
                              )
                                Expanded(
                                  child: j >= count
                                      ? const SizedBox.shrink()
                                      : saved
                                      ? file(jobs.files[j])
                                      : task(list[j]),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      );
    },
  );
}
