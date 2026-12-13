part of '../astra_presentation.dart';

class _ReceiverSheet extends StatefulWidget {
  const _ReceiverSheet(this.room,this.info,this.initial,this.stream,this.current,this.change);
  final Room room;
  final StreamInfo info;
  final int initial;
  final Stream<CastTarget> Function() stream;
  final CastTarget? current;
  final ValueChanged<CastTarget?> change;
  @override
  State<_ReceiverSheet> createState() => _ReceiverSheetState();
}

class _ReceiverSheetState extends State<_ReceiverSheet> {
  late int index = widget.initial;
  final targets = <CastTarget>[];
  StreamSubscription<CastTarget>? subscription;
  late CastTarget? selected = widget.current;
  bool finding = false,acting = false;
  String status = '',error = '';
  late final AppLifecycleListener lifecycle;
  List<Line> get lines => widget.info.lines;
  bool get available => lines.isNotEmpty && CastTarget.accepts(lines[index].uri);
  int revision = 0;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onPause:_cancel,onHide:_cancel);
    if (available) _start();
  }

  void _cancel() {
    revision++;
    unawaited(subscription?.cancel());
    subscription = null;
    if (mounted) setState(() => finding = false);
  }

  @override
  void dispose() {
    revision++;
    unawaited(subscription?.cancel());
    lifecycle.dispose();
    super.dispose();
  }

  void _start() {
    if (!available || finding) return;
    final ticket = ++revision;
    setState(() { error = ''; targets.clear(); finding = true; });
    subscription = widget.stream().listen((device) {
      if (mounted && ticket == revision) setState(() => targets.add(device));
    },onError:(Object e) {
      if (mounted && ticket == revision) {
        setState(() => error = e is Failure ? e.description : '未找到接收器，请检查局域网权限');
      }
    },onDone:() {
      if (mounted && ticket == revision) setState(() => finding = false);
    });
  }

  void _choose(int value) {
    if (value == index) return;
    setState(() { index = value; error = ''; });
    if (available && targets.isEmpty) _start();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (acting) return;
    setState(() { acting = true; error = ''; });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = e is Failure ? e.description : '接收器未正确响应，请重试');
    } finally {
      if (mounted) setState(() => acting = false);
    }
  }

  Future<void> _cast(CastTarget device) => _run(() async {
    final line = lines[index];
    final approved = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
      title:Text('投屏到 ' + device.title + '？'),scrollable:true,
      content:Text('接收器 ' + device.address + ' 将直接读取当前媒体链接。链接可能包含临时参数，请仅选择可信设备。' +
        (line.headers.isEmpty ? '' : '\n该线路另有请求头，接收器可能无法直接播放。')),
      actions:[
        TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:() => Navigator.pop(ctx,true),child:const AstraText('投屏')),
      ],
    ));
    if (!mounted || approved != true) return;
    try {
      await device.load(line.uri,widget.room.name);
    } on ReceiverOccupied {
      if (!mounted) return;
      final yes = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
        title:const Text('接收器正在使用'),content:const Text('停止接收器当前的播放并切换到这个直播间？'),
        actions:[
          TextButton(onPressed:() => Navigator.pop(ctx),child:const Text('保留当前播放')),
          FilledButton(onPressed:() => Navigator.pop(ctx,true),child:const AstraText('替换')),
        ],
      ));
      if (!mounted || yes != true) return;
      await device.load(line.uri,widget.room.name,replace:true);
    }
    widget.change(device);
    if (mounted) setState(() { selected = device; status = '已发送播放请求，请查看接收器画面'; });
  });

  Future<void> _control(CastCommand action) => _run(() async {
    final out = await selected!.command(action);
    if (action == CastCommand.stop) widget.change(null);
    if (!mounted) return;
    setState(() {
      status = switch (action) {
        CastCommand.stop => '已停止投屏',
        CastCommand.pause => '已发送暂停指令',
        CastCommand.play => '已发送播放指令',
        CastCommand.state => const {'PLAYING':'播放中','PAUSED_PLAYBACK':'已暂停','STOPPED':'已停止',
          'NO_MEDIA_PRESENT':'暂无媒体','TRANSITIONING':'正在切换'}[out] ?? '设备未报告播放状态',
      };
      if (action == CastCommand.stop) selected = null;
    });
  });

  @override
  Widget build(BuildContext context) {
    final qualities = lines.map((e) => e.quality).toSet();
    return SafeArea(child:ListView(shrinkWrap:true,padding:const EdgeInsets.fromLTRB(18,8,18,22),children:[
      Row(children:[
        Expanded(child:AstraText('DLNA 投屏',style:Theme.of(context).textTheme.titleLarge)),
        IconButton(tooltip:'关闭',onPressed:() => Navigator.pop(context),icon:const Icon(Icons.close)),
      ]),
      const Text('选择同一局域网中的接收器。切换投屏线路不影响本机。'),
      if (qualities.length > 1)
        Wrap(spacing:6,children:[for (final q in qualities)
          ChoiceChip(label:Text(q),selected:q == lines[index].quality,
            onSelected:acting ? null : (_) => _choose(lines.indexWhere((line) => line.quality == q)))]),
      Wrap(spacing:6,children:[for (final e in lines.indexed)
        if (e.$2.quality == lines[index].quality)
          ChoiceChip(label:Text(e.$2.quality + ' · 线路 ' + (e.$1 + 1).toString()),selected:index == e.$1,
            onSelected:acting ? null : (_) => _choose(e.$1))]),
      if (selected != null) ...[
        ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.cast_connected),
          title:Text(selected!.title),subtitle:Text(selected!.address)),
        Wrap(spacing:8,children:[for(final pair in const {
          CastCommand.play:'播放',CastCommand.pause:'暂停',CastCommand.state:'查询状态',CastCommand.stop:'停止投屏',
        }.entries) TextButton(onPressed:acting ? null : () => _control(pair.key),child:Text(pair.value))]),
      ],
      if (status.isNotEmpty) Text(status),
      if (finding || acting) const LinearProgressIndicator(),
      if (error.isNotEmpty) Text(error,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if (!available)
        const Text('该地址只适合本机播放，请切换 HTTP 或 HTTPS 线路。')
      else ...[
        for (final device in targets)
          ListTile(leading:const Icon(Icons.tv),title:Text(device.title),subtitle:Text(device.address),
            trailing:const Icon(Icons.chevron_right),onTap:acting ? null : () => _cast(device)),
        if (!finding && targets.isEmpty && error.isEmpty)
          const Text('暂未发现设备，请确认接收器已启用 DLNA'),
        TextButton.icon(onPressed:finding || acting ? null : _start,
          icon:const Icon(Icons.refresh),label:Text(finding ? '正在搜索' : '刷新设备')),
      ],
    ]));
  }
}
