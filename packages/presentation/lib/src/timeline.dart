part of '../astra_presentation.dart';

class _TimelineControls extends StatefulWidget {
  const _TimelineControls({
    super.key,
    required this.decoder,
    required this.id,
    required this.library,
    required this.paused,
    required this.full,
    required this.onDrag,
    required this.onAction,
  });
  final Timeline decoder;
  final RoomId id;
  final Library library;
  final bool paused, full;
  final ValueChanged<bool> onDrag;
  final ValueChanged<RoomAction> onAction;
  @override
  State<_TimelineControls> createState() => _TimelineControlsState();
}

class _TimelineControlsState extends State<_TimelineControls> {
  Timer? timer;
  bool busy = false, restored = false, writing = false;
  int now = 0, duration = 0, written = 0, serial = 0;
  double? target;
  double speed = 1;
  int? planned;
  String get saved => 'resume.' + widget.id.key;
  @override
  void initState() {
    super.initState();
    speed = (widget.library.preference('replayRate') as num? ?? 1)
        .toDouble()
        .clamp(.25, 4);
    timer = Timer.periodic(const Duration(milliseconds: 480), (_) => read());
    read();
  }

  @override
  void didUpdateWidget(_TimelineControls old) {
    super.didUpdateWidget(old);
    if (old.decoder != widget.decoder || old.id != widget.id) {
      serial++;
      restored = false;
      now = 0;
      duration = 0;
      target = null;
      written = 0;
      planned = null;
      read();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    serial++;
    if (duration > 0) persist();
    super.dispose();
  }

  void persist() {
    widget.library.setPreference(saved, duration - now < 8000 ? 0 : now);
    written = now;
  }

  Future<void> read() async {
    if (!mounted || busy || writing || target != null) return;
    busy = true;
    final n = serial;
    try {
      final position = await widget.decoder.readPosition();
      if (!mounted || serial != n || target != null || writing) return;
      final end = position.length.inMilliseconds;
      if (end <= 0) return;
      duration = end;
      now = position.position.inMilliseconds.clamp(0, end);
      if (!restored) {
        restored = true;
        if (speed != 1) await widget.decoder.rate(speed);
        if (!mounted || serial != n) return;
        final prev = widget.library.preference(saved);
        if (prev is int && prev > 3500 && prev < duration - 8000) {
          await seek(prev);
          return;
        }
      }
      if ((written - now).abs() >= 10000) persist();
      setState(() {});
    } catch (_) {
      /* A replaced decoder may reply after disposal. */
    } finally {
      busy = false;
    }
  }

  Future<void> seek(int ms) async {
    if (duration <= 0) return;
    planned = ms.clamp(0, duration);
    if (writing) return;
    writing = true;
    final n = ++serial;
    try {
      while (mounted && serial == n && planned != null) {
        final next = planned!;
        planned = null;
        await widget.decoder.seek(Duration(milliseconds: next));
        if (mounted && n == serial) setState(() => now = next);
      }
    } catch (_) {
      if (mounted && n == serial) notice(context, '当前文件暂时无法定位');
    } finally {
      writing = false;
    }
  }

  void jump(int seconds) => seek((planned ?? now) + seconds * 1000);
  void start() {
    if (duration <= 0) return;
    widget.onDrag(true);
    setState(() => target = now.toDouble());
  }

  void slide(double delta) {
    if (target != null)
      setState(
        () => target = (target! + delta * 300).clamp(0.0, duration.toDouble()),
      );
  }

  void cancel() {
    widget.onDrag(false);
    setState(() => target = null);
  }

  void finish() {
    final value = target;
    cancel();
    if (value != null) seek(value.round());
  }

  Future<void> rates() async {
    widget.onDrag(true);
    var picked = speed;
    final result = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, draw) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .78,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text('播放速度', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final v in const <double>[
                    .25,
                    .5,
                    .75,
                    1,
                    1.25,
                    1.5,
                    1.75,
                    2,
                    2.5,
                    3,
                    3.5,
                    4,
                  ])
                    ChoiceChip(
                      showCheckmark: false,
                      selected: (picked - v).abs() < .001,
                      onSelected: (_) => draw(() => picked = v),
                      label: Text(v.toString() + '×'),
                    ),
                ],
              ),
              Slider(
                value: picked,
                min: .25,
                max: 4,
                divisions: 75,
                onChanged: (v) => draw(() => picked = (v * 20).round() / 20),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => draw(
                      () => picked =
                          ((picked * 20).round() - 1).clamp(5, 80) / 20,
                    ),
                    child: const Text('−0.05'),
                  ),
                  Text(picked.toStringAsFixed(2) + '×'),
                  TextButton(
                    onPressed: () => draw(
                      () => picked =
                          ((picked * 20).round() + 1).clamp(5, 80) / 20,
                    ),
                    child: const Text('+0.05'),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => draw(() => picked = 1),
                    child: const Text('恢复 1×'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, picked),
                    child: const Text('应用'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    widget.onDrag(false);
    if (result == null) return;
    try {
      await widget.decoder.rate(result);
      if (!mounted) return;
      widget.library.setPreference('replayRate', result);
      setState(() => speed = result);
    } catch (_) {
      if (mounted) notice(context, '当前解码器不支持该倍速');
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = target ?? now.toDouble();
    final time = _duration(Duration(milliseconds: progress.round()));
    return Material(
      color: Colors.transparent,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.black87],
          ),
        ),
        child: IconTheme(
          data: const IconThemeData(color: Colors.white),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (target != null)
                Text(
                  '定位至 ' + time,
                  style: const TextStyle(
                    color: Colors.white,
                    backgroundColor: Colors.black54,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Text(
                      time,
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                    Expanded(
                      child: SizedBox(
                        height: 33,
                        child: Slider(
                          value: progress.clamp(0.0, duration.toDouble()),
                          max: duration <= 0 ? 1 : duration.toDouble(),
                          onChangeStart: (_) => start(),
                          onChangeEnd: (_) => finish(),
                          onChanged: duration == 0
                              ? null
                              : (v) => setState(() => target = v),
                        ),
                      ),
                    ),
                    Text(
                      _duration(Duration(milliseconds: duration)),
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 46,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      tooltip: widget.paused ? '播放' : '暂停',
                      onPressed: () => widget.onAction(RoomAction.playPause),
                      icon: Icon(
                        widget.paused ? Icons.play_arrow : Icons.pause,
                      ),
                    ),
                    IconButton(
                      tooltip: '后退 10 秒',
                      onPressed: () => jump(-10),
                      icon: const Icon(Icons.replay_10),
                    ),
                    IconButton(
                      tooltip: '快进 10 秒',
                      onPressed: () => jump(10),
                      icon: const Icon(Icons.forward_10),
                    ),
                    Flexible(
                      child: TextButton(
                        onPressed: rates,
                        child: Text(
                          speed.toString() + '×',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                    if (widget.id.source == 'replay')
                      IconButton(
                        tooltip: '画质',
                        onPressed: () => widget.onAction(RoomAction.quality),
                        icon: const Icon(Icons.hd_outlined),
                      ),
                    IconButton(
                      tooltip: '全屏',
                      onPressed: () => widget.onAction(RoomAction.full),
                      icon: Icon(
                        widget.full ? Icons.fullscreen_exit : Icons.fullscreen,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
