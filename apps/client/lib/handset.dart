part of 'main.dart';

class _HandsetPage extends StatefulWidget {
  const _HandsetPage(this.host,{this.mirror=false});
  final bool mirror;
  final Host host;
  @override
  State<_HandsetPage> createState() => _HandsetPageState();
}

class _HandsetPageState extends State<_HandsetPage> {
  MediaRemote get remote => widget.host.mediaRemote;
  _ScreenLink get link=>widget.host.mirror;
  String? offered;
  Handset? client;
  List<LocalPeer> peers = [];
  Json state = const {};
  String target = '',hint = '';
  bool pending = false;
  Timer? _poll;
  bool _reading = false;
  late final AppLifecycleListener lifecycle;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onHide:_leave);
    link.addListener(_redraw);
  }

  void _redraw() {
    if (mounted) {
      if (link.occupied) offered=null;
      setState((){});
    }
  }

  void _disconnect() {
    _poll?.cancel();
    final current = client;
    client = null;
    offered=null;
    state = const {};
    target = '';
    if (current!=null) {
      final call=link.current;
      if (call!=null && identical(call.client,current)) {
        call.detached=true;
      } else {
        unawaited(current.close());
      }
    }
  }

  void _leave() {
    if (link.choosing) return;
    _disconnect();
    if (mounted) setState(() { peers = []; hint = '接收与遥控已断开'; });
  }

  @override
  void dispose() {
    lifecycle.dispose();
    link.removeListener(_redraw);
    _disconnect();
    super.dispose();
  }

  Future<void> run(Future<void> Function() op) async {
    if (pending || !mounted) return;
    setState(() { pending = true; hint = ''; });
    try {
      await op();
    } catch (e) {
      if (mounted) setState(() => hint = e is Failure ? e.description :
          e is FormatException ? '请核对设备地址和配对码' : '连接失败，请检查设备和网络');
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  Future<void> enable() => run(() async {
    final list = await LocalExchange.interfaces();
    if (!mounted) return;
    if (list.isEmpty) throw const Failure(Problem.unavailable,'请先连接局域网');
    final address = await showDialog<InternetAddress>(context:context,builder:(ctx) => SimpleDialog(
      title:const AstraText('开启遥控接收'),
      children:[
        const Padding(padding:EdgeInsets.symmetric(horizontal:20,vertical:10),
          child:Text('仅在可信网络使用。配对后可控制本应用播放、推送直播间和填写搜索词。切到后台后断开连接。')),
        for (final ip in list) SimpleDialogOption(onPressed:() => Navigator.pop(ctx,ip),
          child:Text('使用 ' + ip.address)),
        SimpleDialogOption(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
      ],
    ));
    if (address == null || !mounted) return;
    final html = await rootBundle.loadString('assets/remote.html');
    if (!mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    await remote.enable(address,html);
  });

  Future<void> reload() async {
    final control = client;
    if (control == null || _reading || link.occupied) return;
    _reading = true;
    try {
      final response = await control.status();
      if (!mounted || control != client) return;
      final page = response['targetId'],data = response['state'];
      setState(() {
        final mode=response['mirror'];
        offered=mode=='push' || mode=='view'?mode as String:null;
        target = page is String ? page : '';
        state = data is Json ? data : const {};
        if (hint == '连接中断，请刷新或重新配对') hint = '';
      });
    } catch (_) {
      if (mounted && control == client) setState(() => hint = '连接中断，请刷新或重新配对');
    } finally { _reading = false; }
  }

  Future<void> connect([String address = '']) async {
    var code = '';
    final confirmed = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
      scrollable:true,title:const Text('连接播放设备'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextFormField(initialValue:address,autofocus:address.isEmpty,autocorrect:false,
          decoration:const InputDecoration(labelText:'对方显示的局域网地址'),
          onChanged:(v) => address = v.trim()),
        TextFormField(autofocus:address.isNotEmpty,keyboardType:TextInputType.number,
          inputFormatters:[FilteringTextInputFormatter.digitsOnly],maxLength:6,obscureText:true,
          decoration:const InputDecoration(labelText:'对方显示的配对码'),onChanged:(v) => code = v),
      ]),
      actions:[
        TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:() => Navigator.pop(ctx,true),child:const Text('配对')),
      ],
    ));
    if (confirmed != true || !mounted) return;
    await run(() async {
      final origin = LocalExchange.parse(address).origin;
      if (remote.running && Uri.parse(remote.url).origin == origin.origin) {
        throw const Failure(Problem.unavailable,'请选择另一台设备');
      }
      final session = Handset(origin);
      try {
        await session.pair(code);
        if (!mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
          await session.close();
          return;
        }
        _disconnect();
        client = session;
        await reload();
        if (mounted && client == session) {
          _poll = Timer.periodic(const Duration(seconds:3),(_) { if (!pending) unawaited(reload()); });
        }
      } catch (_) {
        await session.close();
        rethrow;
      }
    });
  }

  Future<void> send(String key,[double? amount]) => run(() async {
    final session = client;
    if (session == null || target.isEmpty) return;
    final media=const {'saveFrame','recordLive','stopLive'}.contains(key);
    if (media && mounted) setState(()=>hint='请在接收端确认本次请求');
    await session.command(target,key,amount);
    if (!mounted || client!=session) return;
    if (media) setState(()=>hint='接收端已确认，请在接收端查看结果');
    await reload();
  });

  Future<void> push({bool input = false}) async {
    final session = client,field = state['inputId'],view = target;
    if (session == null || input && field is! int) return;
    final text = await ask(context,input ? '填写电视搜索框' : '推送直播间',
        input ? '输入主播名或房间号' : '支持的直播间链接或分享文本');
    if (!mounted || client != session || text == null || text.isEmpty) return;
    await run(() async {
      if (input) {
        await session.text(view,field as int,text);
      } else {
        await session.room(text);
      }
      await reload();
    });
  }

  Widget controller(Handset control) {
    final actions = state['commands'];
    bool can(String name) => !pending && actions is List && actions.contains(name);
    Widget button(String key,IconData icon,String label) => IconButton.filledTonal(
      tooltip:ClientWords.of(context,label),icon:Icon(icon),onPressed:can(key) ? () => send(key) : null,
      style:IconButton.styleFrom(minimumSize:const Size(62,54)));
    final volume = state['volume'];
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      ListTile(leading:const Icon(Icons.tv),title:Text(control.name),
        subtitle:Text(target.isEmpty ? '等待接收端返回首页或播放器' : (state['nick'] ?? state['title'] ?? '').toString(),
          maxLines:2,overflow:TextOverflow.ellipsis),
        trailing:TextButton(onPressed:() => setState(_disconnect),child:const Text('断开'))),
      const SizedBox(height:12),
      Center(child:button('up',Icons.keyboard_arrow_up,'上')),
      Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        button('left',Icons.keyboard_arrow_left,'左'),
        Padding(padding:const EdgeInsets.all(7),child:FilledButton(onPressed:can('ok') ? () => send('ok') : null,
          style:FilledButton.styleFrom(minimumSize:const Size(64,64),shape:const CircleBorder(),padding:EdgeInsets.zero),
          child:const AstraText('确定'))),
        button('right',Icons.keyboard_arrow_right,'右'),
      ]),
      Center(child:button('down',Icons.keyboard_arrow_down,'下')),
      const SizedBox(height:16),
      Wrap(alignment:WrapAlignment.center,spacing:6,runSpacing:6,children:[
        for (final item in const {
          'previous':'上一台','play':'播放','pause':'暂停','next':'下一台','back':'返回','home':'首页',
          'refresh':'刷新','fullscreen':'全屏','danmaku':'弹幕','mute':'静音',
        }.entries) SizedBox(width:98,child:FilledButton.tonal(
          style:FilledButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:6)),
          onPressed:can(item.key) ? () => send(item.key) : null,child:AstraText(item.value))),
      ]),
      if (actions is List && actions.any(const {'saveFrame','recordLive','stopLive'}.contains)) ...[
        const Divider(height:28),
        const Text('在接收端保存',style:TextStyle(fontWeight:FontWeight.w600)),
        const SizedBox(height:6),
        Text('只保存当前视频，需在接收端确认。'+
            (state['recordState'] is String?'  录制 · '+(state['recordState'] as String):'')),
        const SizedBox(height:8),
        Wrap(spacing:8,runSpacing:6,children:[
          if (actions.contains('saveFrame'))
            OutlinedButton.icon(onPressed:can('saveFrame')?()=>send('saveFrame'):null,
              icon:const Icon(Icons.photo_camera_outlined),label:const AstraText('保存视频帧')),
          if (actions.contains('recordLive'))
            OutlinedButton.icon(onPressed:can('recordLive')?()=>send('recordLive'):null,
              icon:const Icon(Icons.fiber_manual_record_outlined),label:const AstraText('开始录制')),
          if (actions.contains('stopLive'))
            OutlinedButton.icon(onPressed:can('stopLive')?()=>send('stopLive'):null,
              icon:const Icon(Icons.stop_circle_outlined),label:const AstraText('停止录制')),
        ]),
      ],
      if (volume is num) ...[
        Text('音量  ' + (volume * 100).round().toString() + '%'),
        Slider(value:volume.toDouble().clamp(0,1),
          onChanged:can('volume') ? (v) => setState(() => state = {...state,'volume':v}) : null,
          onChangeEnd:(v) => send('volume',v)),
      ],
      ListTile(leading:const Icon(Icons.link),title:const Text('推送直播间'),
        onTap:pending || target.isEmpty ? null : () => push()),
      ListTile(leading:const Icon(Icons.keyboard),title:const Text('填写搜索词'),
        subtitle:state['inputId'] == null ? const Text('请先在对方设备上聚焦直播搜索框') : null,
        onTap:pending || state['inputId'] == null ? null : () => push(input:true)),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(title:Text(widget.mirror?'局域网屏幕镜像':'播放遥控'),actions:[
      if (client != null) IconButton(tooltip:'更新状态',onPressed:reload,icon:const Icon(Icons.refresh)),
    ]),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:610),
      child:ValueListenableBuilder<int>(valueListenable:widget.host.remoteChanges,builder:(context,_,_) =>
        ListView(padding:const EdgeInsets.fromLTRB(16,10,16,24),children:[
          if (pending) const LinearProgressIndicator(),
          if (hint.isNotEmpty) Padding(padding:const EdgeInsets.all(8),child:Text(hint)),
          if(widget.mirror && !link.occupied && client==null && remote.devices.isEmpty)
            const ListTile(leading:Icon(Icons.cast),title:Text('先配对另一台设备'),
                subtitle:Text('连接同一局域网，在接收端允许遥控，使用另一台设备配对。完成后选择共享方向并在本机确认。')),
          this._mirrorOptions(context),
          if (!link.occupied) ...[
          if (widget.host.movie case final _ScreenMovie movie) movie.panel(),
          if (client != null)
            controller(client!)
          else ...[
            SwitchListTile(autofocus:true,title:const Text('允许其他设备遥控'),
              subtitle:Text(remote.running ? '已配对 ' + remote.controllers.length.toString() + ' 台设备' : '仅本应用，默认关闭'),
              value:remote.running,onChanged:pending ? null : (v) { if (v) { unawaited(enable()); } else { remote.stop(); } }),
            if (remote.running) ...[
              Center(child:Semantics(label:'遥控连接地址二维码',child:CustomPaint(
                painter:_PairImage(remote.url),size:const Size.square(168)))),
              Center(child:SelectableText(remote.url)),
              Center(child:Text(remote.code,style:Theme.of(context).textTheme.headlineMedium?.copyWith(letterSpacing:5))),
              const Center(child:Text('在手机浏览器打开地址，输入配对码，然后在本机返回直播间。',textAlign:TextAlign.center)),
              Center(child:TextButton(onPressed:remote.revoke,child:const Text('断开全部设备并换码'))),

            ],
            const Divider(),
            ListTile(leading:const Icon(Icons.wifi_find),title:const Text('查找附近的播放设备'),
              onTap:pending ? null : () => run(() async {
                final found = await Handset.find();
                if (!mounted) return;
                setState(() {
                  peers = found.where((p) => p.origin.toString() + '/' != remote.url).toList();
                  if (peers.isEmpty) hint = '未发现设备，请确认对方已开启遥控';
                });
              })),
            for (final p in peers)
              ListTile(title:Text(p.name),subtitle:Text(p.origin.authority),leading:const Icon(Icons.tv),
                onTap:pending ? null : () => connect(p.origin.authority)),
            if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)
              ListTile(leading:const Icon(Icons.qr_code_scanner),title:const Text('扫描接收端地址'),
                onTap:pending ? null : () async {
                  final code = await Navigator.push<String>(context,MaterialPageRoute(builder:(_) => const _PairScan()));
                  if (mounted && code != null) await connect(code);
                }),
            ListTile(leading:const Icon(Icons.keyboard),title:const Text('手动填写接收端地址'),
              onTap:pending ? null : () => connect()),
          ],
          ],
        ]),
      ),
    ))),
  );
}
