part of 'main.dart';

class _SyncPage extends StatefulWidget {
  const _SyncPage(this.host);
  final Host host;
  @override
  State<_SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<_SyncPage> {
  late final _exchange = LocalExchange(
    store:host.store,
    changed:() { if (mounted) setState(() {}); },
    onReceive:_receive,onSend:_offer,
  );
  bool reveal = false, working = false;
  String hint = '';
  int revision = 0;
  late final AppLifecycleListener lifecycle;
  Route<dynamic>? _prompt;
  bool _receiving = false;
  Host get host => widget.host;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onHide:_close,onPause:_close,onDetach:_close);
  }
  void _close() {
    revision++;
    _exchange.stop();
    final prompt = _prompt;
    _prompt = null;
    if (prompt != null && prompt.isActive) prompt.navigator?.removeRoute(prompt);
    if (mounted) setState(() { reveal = false; working = false; hint = '接收已关闭'; });
  }
  @override
  void dispose() {
    revision++;
    lifecycle.dispose();
    _exchange.stop();
    super.dispose();
  }

  bool current(int stamp) => mounted && stamp == revision;
  bool get ready => mounted && !working && !_receiving && ModalRoute.of(context)?.isCurrent == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  Future<T?> _dialog<T>(WidgetBuilder builder) async {
    if (!mounted || _prompt != null) return null;
    final route = DialogRoute<T>(context:context,builder:builder);
    _prompt = route;
    try { return await Navigator.of(context).push(route); }
    finally { if (_prompt == route) _prompt = null; }
  }

  Future<void> _busy(Future<void> Function(int stamp) operation) async {
    if (!ready) return;
    final stamp = revision;
    setState(() { working = true; hint = ''; });
    try {
      await operation(stamp);
    } catch (e) {
      if (current(stamp)) setState(() => hint = e is FormatException ? '请检查设备地址、配对码和资料格式' : _cloudError(e));
    } finally {
      if (current(stamp)) setState(() => working = false);
    }
  }

  DeviceData _mine() {
    final data = jsonDecode(host.store.exportProfile()) as Json;
    final events = host.store.records();
    if (events.isNotEmpty) data['localEvents'] = {'events':[for (final item in events) item.data]};
    return DeviceData(data);
  }

  Future<DeviceData?> _pick(String peer,DeviceData data,bool incoming) async {
    final totals = data.counts;
    final enabled = {for (final key in totals.keys) if (key != DataPart.localEvents) key};
    if (totals.isEmpty) throw const Failure(Problem.unavailable,'没有可以同步的资料');
    return _dialog<DeviceData>((ctx) => StatefulBuilder(builder:(ctx,refresh) => AlertDialog(
      scrollable:true,title:Text((incoming ? '接收自 ' : '发送给 ') + peer),
      content:SizedBox(width:440,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('仅在可信局域网中使用。资料通过 HTTP 传输，排除登录信息。'),
        TextButton(onPressed:() => refresh(() {
          if (enabled.length == totals.length) { enabled.clear(); } else { enabled.addAll(totals.keys); }
        }),child:Text(enabled.length == totals.length ? '取消全选' : '全选')),
        for (final part in DataPart.values)
          if (totals.containsKey(part)) CheckboxListTile(
            contentPadding:EdgeInsets.zero,title:Text(part.title),
            subtitle:part == DataPart.localEvents ? const Text('包含本机互动文字') : null,
            secondary:part == DataPart.settings ? null : Text(totals[part].toString()),
            value:enabled.contains(part),onChanged:(v) => refresh(() {
              if (v == true) { enabled.add(part); } else { enabled.remove(part); }
            })),
      ])),
      actions:[
        TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:enabled.isEmpty ? null : () => Navigator.pop(ctx,data.select(enabled)),
          child:Text(incoming ? '查看导入预览' : '允许发送')),
      ],
    )));
  }

  Future<bool> _receive(String peer,DeviceData data) async {
    if (!ready) return false;
    final stamp = revision;
    _receiving = true;
    try {
      final kept = await _pick(peer,data,true);
      if (!current(stamp) || kept == null || !_exchange.accepting) return false;
      return await host.preview(context,host.store.previewBackup(jsonEncode(kept.data)),
          valid:() => current(stamp) && _exchange.accepting);
    } finally {
      _receiving = false;
    }
  }
  Future<DeviceData?> _offer(String peer) async {
    if (!ready) return null;
    final stamp = revision;
    final kept = await _pick(peer,_mine(),false);
    return current(stamp) && _exchange.accepting ? kept : null;
  }

  Future<void> _listen(int stamp) async {
    final addresses = await LocalExchange.interfaces();
    if (!current(stamp)) return;
    if (addresses.isEmpty) throw const Failure(Problem.unavailable,'未找到局域网地址，请连接同一网络');
    final address = addresses.length == 1 ? addresses.single :
        await _dialog<InternetAddress>((ctx) => SimpleDialog(title:const Text('选择接收地址'),children:[
          for (final ip in addresses)
            SimpleDialogOption(onPressed:() => Navigator.pop(ctx,ip),child:Text(ip.address)),
        ]));
    if (current(stamp) && address != null) {
      reveal = false;
      await _exchange.listen(address);
    }
  }

  Future<void> _connect({String address = '',String pin = '',bool legacy = false}) async {
    final result = await _dialog<({String address,String pin,bool fetch})>((ctx) => AlertDialog(
      scrollable:true,title:Text(legacy ? '发送到旧版电视' : '连接局域网设备'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextFormField(autofocus:address.isEmpty,initialValue:address,
          autocorrect:false,enableSuggestions:false,decoration:const InputDecoration(labelText:'设备地址',hintText:'IP 或 IP:端口'),
          onChanged:(v) => address = v.trim()),
        if (!legacy) TextFormField(autofocus:address.isNotEmpty,initialValue:pin,
          keyboardType:TextInputType.number,maxLength:6,inputFormatters:[FilteringTextInputFormatter.digitsOnly],
          obscureText:true,decoration:const InputDecoration(labelText:'对方显示的六位配对码'),onChanged:(v) => pin = v)
        else const Text('旧电视使用独立协议，不使用配对码。将发送关注、分区、历史和弹幕设置，可能替换电视端原有资料。'),
      ]),
      actions:[
        TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
        if (!legacy) TextButton(onPressed:() => Navigator.pop(ctx,(address:address,pin:pin,fetch:true)),
          child:const Text('从对方接收')),
        FilledButton(onPressed:() => Navigator.pop(ctx,(address:address,pin:pin,fetch:false)),
          child:Text(legacy ? '下一步' : '选择发送内容')),
      ],
    ));
    if (!mounted || result == null) return;
    await _busy((stamp) async {
      final pair = LocalExchange.parse(result.address);
      final remote = pair.origin;
      final label = remote.authority;
      final code = result.pin.isEmpty ? pair.code : result.pin;
      if (legacy) {
        final confirmed = await host.confirm(context,'发送至旧电视？','确认目标为 ' + label + '，且电视已打开同步页面。');
        if (!confirmed || !current(stamp)) return;
        await _exchange.sendLegacyTv(remote,_mine());
      } else if (result.fetch) {
        final snapshot = await _exchange.get(remote,code);
        if (!current(stamp)) return;
        final kept = await _pick(label,snapshot,true);
        if (!current(stamp) || kept == null) return;
        await host.preview(context,host.store.previewBackup(jsonEncode(kept.data)),valid:() => current(stamp));
        return;
      } else {
        final packet = await _pick(label,_mine(),false);
        if (!current(stamp) || packet == null) return;
        await _exchange.send(remote,code,packet);
      }
      if (current(stamp)) setState(() => hint = '对方已确认接收');
    });
  }

  Future<void> _scan() async {
    final raw = await Navigator.push<String>(context,MaterialPageRoute(builder:(_) => const _PairScan()));
    if (!mounted || raw == null) return;
    try {
      final result = LocalExchange.parse(raw);
      _connect(address:result.origin.authority,pin:result.code);
    } catch (_) {
      setState(() => hint = '此二维码没有可用的设备地址');
    }
  }

  @override
  Widget build(BuildContext context) {
    final peers = _exchange.peers;
    return Scaffold(
      appBar:AppBar(title:const Text('局域网设备同步')),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:690),
        child:ListView(padding:const EdgeInsets.fromLTRB(16,8,16,28),children:[
          SwitchListTile(autofocus:true,title:const Text('允许本机接收连接'),
            subtitle:const Text('仅限可信局域网。每次请求都需确认，十分钟后自动关闭'),
            value:_exchange.accepting,onChanged:working ? null : (v) {
              if (v) { unawaited(_busy(_listen)); } else { _close(); }
            }),
          if (_exchange.accepting) ...[
            ListTile(title:Text(_exchange.name),subtitle:const Text('附近设备中显示的本机名称，每天更新')),
            ListTile(title:SelectableText(_exchange.address),subtitle:Text(reveal ? _exchange.code : '• • • • • •'),
              leading:const Icon(Icons.devices),trailing:TextButton(onPressed:() => setState(() => reveal = !reveal),
                child:Text(reveal ? '隐藏' : '显示配对码'))),
            if (reveal) ...[
              Center(child:Semantics(label:'设备同步二维码',child:CustomPaint(
                size:const Size.square(180),painter:_PairImage(_exchange.qr)))),
              Center(child:TextButton.icon(onPressed:_exchange.rotate,icon:const Icon(Icons.refresh),label:const Text('更换配对码'))),
            ],
          ],
          const Divider(),
          ListTile(title:const Text('查找附近的设备'),leading:const Icon(Icons.wifi_find),
            onTap:working ? null : () => _busy((ticket) async {
              await _exchange.discover();
              if (current(ticket)) setState(() => hint = '正在查找，未列出时可手动输入对方地址');
            })),
          for (final peer in peers)
            ListTile(leading:const Icon(Icons.devices_other),title:Text(peer.name),subtitle:Text(peer.origin.authority),
              trailing:const Icon(Icons.chevron_right),
              onTap:working ? null : () => _connect(address:peer.origin.authority)),
          if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)
            ListTile(leading:const Icon(Icons.qr_code_scanner),title:const Text('扫码连接'),onTap:working ? null : _scan),
          ListTile(leading:const Icon(Icons.keyboard_outlined),title:const AstraText('手动输入地址'),
            onTap:working ? null : () => _connect()),
          ListTile(leading:const Icon(Icons.tv),title:const Text('发送到旧版电视'),
            subtitle:const Text('仅用于接收旧版整包设置的独立电视客户端'),
            onTap:working ? null : () => _connect(legacy:true)),
          if (working) ...[
            const LinearProgressIndicator(),
            TextButton(onPressed:_close,child:const Text('取消本次连接')),
          ],
          if (hint.isNotEmpty) Padding(padding:const EdgeInsets.all(14),child:Text(hint)),
        ]),
      ))),
    );
  }
}

class _PairImage extends CustomPainter {
  _PairImage(this.data):matrix = QrImage(QrCode(payload:QrPayload.fromString(data),
      errorCorrectLevel:QrErrorCorrectLevel.low));
  final String data;
  final QrImage matrix;
  @override
  void paint(Canvas canvas,Size size) {
    canvas.drawRect(Offset.zero & size,Paint()..color = Colors.white);
    final n = matrix.moduleCount;
    final unit = size.shortestSide / (n+8);
    final ink = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (int y = 0;y<n;y++) {
      for (int x = 0;x<n;x++) {
        if (matrix.isDark(y,x)) canvas.drawRect(Rect.fromLTWH((x+4)*unit,(y+4)*unit,unit,unit),ink);
      }
    }
  }
  @override
  bool shouldRepaint(_PairImage old) => old.data != data;
}

class _PairScan extends StatefulWidget {
  const _PairScan({this.room=false});
  final bool room;
  @override
  State<_PairScan> createState() => _PairScanState();
}

class _PairScanState extends State<_PairScan> {
  bool done = false;
  Future<void> _manual() async {
    if(done) return;
    final value=await ask(context,'手动输入','直播间网址或 PureLive 分享码');
    if(!mounted || done || value==null || value.trim().isEmpty) return;
    if(value.length>16384) { notice(context,'请只填写直播间地址或分享码'); return; }
    done=true;
    Navigator.pop(context,value.trim());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(title:Text(widget.room?'扫描直播间二维码':'扫描对方的同步二维码')),
    body:!widget.room?_camera():SafeArea(child:LayoutBuilder(builder:(ctx,bounds) {
      final span=(bounds.maxWidth-44).clamp(1.0,460.0).toDouble();
      final size=span.clamp(1.0,(bounds.maxHeight*.62).clamp(1.0,460.0)).toDouble();
      return Center(child:SingleChildScrollView(padding:const EdgeInsets.all(14),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          Container(padding:const EdgeInsets.all(3),decoration:BoxDecoration(
            borderRadius:BorderRadius.circular(20),border:Border.all(
              color:Theme.of(ctx).colorScheme.primary,width:2)),
            child:SizedBox.square(dimension:size,child:ClipRRect(
              borderRadius:BorderRadius.circular(15),child:_camera()))),
          const SizedBox(height:18),
          const Text('将直播间二维码放入框内',textAlign:TextAlign.center),
          const SizedBox(height:12),
          OutlinedButton.icon(onPressed:_manual,icon:const Icon(Icons.edit_outlined),label:const Text('手动输入')),
        ])));
    })),
  );

  Widget _camera()=>MobileScanner(
      errorBuilder:(ctx,_) => Center(child:TextButton(onPressed:() => Navigator.pop(ctx),
        child:const Text('相机不可用，返回手动输入地址'))),
      onDetect:(capture) {
        if (done || !mounted || ModalRoute.of(context)?.isCurrent != true) return;
        for (final b in capture.barcodes) {
          final result = b.rawValue;
          if (result == null || result.trim().isEmpty || result.length>16384) continue;
          done = true;
          Navigator.pop(context,result.trim());
          return;
        }
      },
    );
}
