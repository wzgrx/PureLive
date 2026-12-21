part of 'main.dart';

class _SyncPage extends StatefulWidget {
  const _SyncPage(this.host);
  final Host host;
  @override
  State<_SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<_SyncPage> {
  late final _exchange = LocalExchange(
    directory: const BonjourDirectory(),
    store:host.store,
    changed:() { if (mounted) setState(() {}); },
    onReceive:_receive,onSend:_offer,onStopped:_reset,onReviewExpired:_expireIncoming,
  );
  bool reveal = false, working = false, answering = false;
  String hint = '';
  int revision = 0;
  late final AppLifecycleListener lifecycle;
  final _prompts=<Route<dynamic>>{};
  Host get host => widget.host;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onHide:_close,onPause:_close,onDetach:_close);
  }
  void _close() {
    _exchange.stop();
    _reset();
  }

  void _reset() => _dismissTransfer('接收已关闭');

  void _expireIncoming() {
    if (!mounted || !answering) return;
    _dismissTransfer(ClientWords.of(context,'同步请求已结束，请使用新配对码重试。'));
  }

  void _dismissTransfer(String message) {
    answering=false;
    revision++;
    final pending=_prompts.toList().reversed;
    _prompts.clear();
    for (final prompt in pending) {
      if (prompt.isActive) prompt.navigator?.removeRoute(prompt);
    }
    if (mounted) setState(() { reveal=false; working=false; hint=message; });
  }
  @override
  void dispose() {
    revision++;
    lifecycle.dispose();
    _exchange.stop();
    super.dispose();
  }

  bool current(int stamp) => mounted && stamp == revision;
  bool get ready => !working && _canPrompt;
  bool get _canPrompt => mounted && _prompts.isEmpty && ModalRoute.of(context)?.isCurrent == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  Future<T?> _dialog<T>(WidgetBuilder builder) async {
    if (!mounted || _prompts.isNotEmpty) return null;
    return _transferDialog<T>(context:context,routes:_prompts,builder:builder);
  }

  Future<void> _busy(Future<void> Function(int stamp) operation) async {
    final stamp=revision;
    if (!ready || !await _allowLocalDevices(context,'局域网设备同步') || !current(stamp) || !ready) return;
    setState(() { working = true; hint = ''; });
    try {
      await operation(stamp);
    } catch (e) {
      if (current(stamp)) setState(() => hint = e is FormatException ? '请检查设备地址、配对码和资料格式' : _cloudError(e));
    } finally {
      if (current(stamp)) setState(() => working = false);
    }
  }

  DeviceData _mine() => host.store.deviceSnapshot();

  Future<DeviceData?> _pick(String peer,DeviceData data,bool incoming,{bool checksOwners=true}) async {
    final totals = data.counts;
    if (totals.isEmpty) throw const Failure(Problem.unavailable,'没有可以同步的资料');
    final omitted=checksOwners?const <DataPart>{}:data.needsPresenterChecks.intersection(totals.keys.toSet());
    for (final part in omitted) { totals.remove(part); }
    final ordinary = totals.keys.where((key)=>key!=DataPart.localEvents).toSet();
    final enabled = {...ordinary};
    return _dialog<DeviceData>((ctx) => StatefulBuilder(builder:(ctx,refresh) {
      final all=enabled.containsAll(ordinary);
      final tv=TelevisionSettings.active(ctx);
      void select(DataPart part,bool checked) => refresh(() {
        if (checked) { enabled.add(part); } else { enabled.remove(part); }
      });
      Widget choice(DataPart part) {
        final title=ClientWords.of(ctx,part.title);
        final selected=enabled.contains(part);
        final count=part==DataPart.settings?null:totals[part];
        final details=part==DataPart.localEvents
            ?ClientWords.of(ctx,'包含本地弹幕正文和模拟礼物，请单独选择。'):null;
        if (tv) return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          TelevisionSettings.row(count==null?title:'$title · $count',()=>select(part,!selected),checked:selected),
          if (details!=null) Padding(padding:const EdgeInsets.fromLTRB(14,0,14,10),child:Text(details)),
        ]);
        return CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(title),
            subtitle:details==null?null:Text(details),secondary:count==null?null:Text(count.toString()),
            value:selected,onChanged:(v)=>select(part,v==true));
      }
      return AlertDialog(scrollable:true,
        title:Text(ClientWords.of(ctx,incoming?'接收自 {peer}':'发送给 {peer}',args:{'peer':peer})),
        content:SizedBox(width:440,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          const AstraText('仅在可信局域网中使用。资料通过 HTTP 传输，排除登录信息。'),
          if (omitted.isNotEmpty) Padding(padding:const EdgeInsets.only(top:10),
            child:Text(ClientWords.of(ctx,'接收端需更新才能核对小红书主播。此次已排除 {parts}。',
                args:{'parts':omitted.map((part)=>ClientWords.of(ctx,part.title)).join(' / ')}),
                style:TextStyle(color:Theme.of(ctx).colorScheme.primary,fontWeight:FontWeight.w600))),
          if (answering) Text(ClientWords.of(ctx,'本次请求最多保留 {seconds} 秒，超时后请重新配对。',
              args:{'seconds':LocalExchange.reviewWindow.inSeconds})),
          if (ordinary.isNotEmpty) TextButton(onPressed:()=>refresh(() {
            if (all) { enabled.removeAll(ordinary); } else { enabled.addAll(ordinary); }
          }),child:AstraText(all?'取消常规项':'全选常规项')),
          for (final part in DataPart.values) if (ordinary.contains(part)) choice(part),
          if (totals.containsKey(DataPart.localEvents)) ...[
            if (ordinary.isNotEmpty) const Divider(),
            choice(DataPart.localEvents),
          ],
        ])),
        actions:[
          TextButton(onPressed:()=>_closeBackupDialog(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:enabled.isEmpty?null:()=>_closeBackupDialog(ctx,data.select(enabled)),
              child:AstraText(incoming?'查看导入预览':'允许发送')),
        ]);
    }));
  }

  // Both push and pull must pass through this device's own explicit selection.
  Future<bool> _reviewIncoming(String peer,DeviceData data,bool Function() live) async {
    final kept=await _pick(peer,data,true);
    if (!live() || kept==null) return false;
    final plan=await host.store.readTransfer(kept.data);
    if (!live()) return false;
    return host.preview(context,plan,valid:live,routes:_prompts,
        interactionsSelected:kept.counts.containsKey(DataPart.localEvents));
  }

  Future<T> _respond<T>(T rejected,Future<T> Function(int stamp) respond) async {
    if (!ready || !_exchange.reviewing) return rejected;
    final stamp=revision;
    setState(() { working=true; answering=true; hint=''; });
    try {
      return await respond(stamp);
    } catch (error) {
      if (current(stamp)) setState(()=>hint=_cloudError(error));
      return rejected;
    } finally {
      if (current(stamp)) setState(() { working=false; answering=false; });
    }
  }

  Future<bool> _receive(String peer,DeviceData data) => _respond<bool>(false,(stamp) async {
    bool live()=>current(stamp) && _exchange.reviewing;
    return _reviewIncoming(peer,data,live);
  });

  Future<DeviceData?> _offer(String peer) => _respond<DeviceData?>(null,(stamp) async {
    final kept=await _pick(peer,_mine(),false,checksOwners:_exchange.requesterChecksOwners);
    return current(stamp) && _exchange.reviewing ? kept : null;
  });

  Future<void> _listen(int stamp) async {
    final addresses = await LocalExchange.interfaces();
    if (!current(stamp)) return;
    if (addresses.isEmpty) throw const Failure(Problem.unavailable,'未找到局域网地址，请连接同一网络');
    final address = addresses.length == 1 ? addresses.single :
        await _dialog<InternetAddress>((ctx) => SimpleDialog(title:const Text('选择接收地址'),children:[
          for (final ip in addresses)
            SimpleDialogOption(onPressed:() => _closeBackupDialog(ctx,ip),child:Text(ip.address)),
        ]));
    if (current(stamp) && address != null) {
      reveal = false;
      await _exchange.listen(address);
    }
  }

  Future<bool?> _direction(String address) {
    final discovered=_exchange.peers.where((p)=>p.origin.authority==address).firstOrNull;
    return _dialog<bool>((ctx)=>AlertDialog(scrollable:true,title:const Text('选择同步方向'),
      content:SizedBox(width:470,child:Column(mainAxisSize:MainAxisSize.min,
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(discovered?.name??'局域网设备',style:Theme.of(ctx).textTheme.titleMedium),
          Text(address),
          const SizedBox(height:10),
          const Text('请先核对设备名称和地址。双方确认后才会导入所选资料。'),
          const Divider(),
          ListTile(leading:const Icon(Icons.file_download_outlined),title:const Text('从对方接收'),
            subtitle:const Text('对方同意后，在本机预览并选择要导入的内容'),
            onTap:()=>_closeBackupDialog(ctx,true)),
          ListTile(leading:const Icon(Icons.file_upload_outlined),title:const Text('发送给对方'),
            subtitle:const Text('下一步选择本机资料，接收方可拒绝'),
            onTap:()=>_closeBackupDialog(ctx,false)),
        ])),
      actions:[TextButton(autofocus:true,onPressed:()=>_closeBackupDialog(ctx),child:const AstraText('取消'))]));
  }

  Future<void> _connect({String address = '',String pin = '',bool legacy = false}) async {
    if (!ready) return;
    final stampBefore=revision;
    final result = await _dialog<({String address,String pin})>((ctx) => AlertDialog(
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
        TextButton(onPressed:() => _closeBackupDialog(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:() => _closeBackupDialog(ctx,(address:address,pin:pin)),
          child:Text(legacy?'下一步':'核对设备')),
      ],
    ));
    if (!current(stampBefore) || result==null || !ready) return;
    late Uri remote;
    late String code;
    try {
      final pair=LocalExchange.parse(result.address);
      remote=pair.origin;
      code=result.pin.isEmpty?pair.code:result.pin;
      if (!legacy && !RegExp(r'^\d{6}$').hasMatch(code)) throw const FormatException();
    } catch (_) {
      setState(()=>hint=legacy?'请检查电视设备地址':'请检查设备地址和六位配对码');
      return;
    }
    final label=remote.authority;
    final fetch=legacy?false:await _direction(label);
    if (!current(stampBefore) || fetch==null || !ready) return;
    await _busy((stamp) async {
      if (legacy) {
        final confirmed = await host.confirm(context,'发送至旧电视？','确认目标为 ' + label + '，且电视已打开同步页面。',routes:_prompts);
        if (!confirmed || !current(stamp)) return;
        await _exchange.sendLegacyTv(remote,_mine());
      } else if (fetch) {
        final snapshot = await _exchange.get(remote,code);
        if (!current(stamp)) return;
        await _reviewIncoming(label,snapshot,()=>current(stamp));
        return;
      } else {
        final sent=await _exchange.sendSelected(remote,code,(checksOwners) async {
          if (!current(stamp) || !_canPrompt) return null;
          final packet=await _pick(label,_mine(),false,checksOwners:checksOwners);
          return current(stamp)?packet:null;
        });
        if (!sent) return;
      }
      if (current(stamp)) setState(() => hint = '对方已确认接收');
    });
  }

  Future<void> _scan() async {
    if (!ready) return;
    final stamp=revision;
    final raw = await Navigator.push<String>(context,_scannerPage());
    if (!current(stamp) || !ready || raw == null) return;
    try {
      final result = LocalExchange.parse(raw);
      await _connect(address:result.origin.authority,pin:result.code);
    } catch (_) {
      if (current(stamp)) setState(() => hint = '此二维码没有可用的设备地址');
    }
  }

  @override
  Widget build(BuildContext context) {
    final peers = _exchange.peers;
    void receive(bool value) {
      if (value) { unawaited(_busy(_listen)); } else { _close(); }
    }
    void discover() => unawaited(_busy((ticket) async {
      await _exchange.discover();
      if (current(ticket)) setState(() => hint = '正在查找，未列出时可手动输入对方地址');
    }));
    if (TelevisionSettings.active(context)) {
      return TelevisionSettings.page('局域网设备同步',ListView(
        padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),
        children:[
          TelevisionSettings.row('允许本机接收连接',()=>receive(!_exchange.accepting),
              checked:_exchange.accepting,first:true,busy:working,translate:true),
          const Padding(padding:EdgeInsets.all(12),
            child:Text('仅限可信局域网。每次请求都需确认，十分钟后自动关闭。')),
          if (_exchange.accepting) ...[
            Padding(padding:const EdgeInsets.all(12),child:Text(_exchange.name)),
            TelevisionSettings.row(reveal?'隐藏配对码':'显示配对码',
                ()=>setState(()=>reveal=!reveal),value:_exchange.address,icon:Icons.devices),
            if (reveal) ...[
              Center(child:Text(_exchange.code,style:Theme.of(context).textTheme.titleLarge)),
              Center(child:Semantics(label:'设备同步二维码',child:CustomPaint(
                size:const Size.square(180),painter:_PairImage(_exchange.qr)))),
              TelevisionSettings.row('更换配对码',_exchange.rotate,icon:AstraIcons.refresh,translate:true),
            ],
          ],
          TelevisionSettings.row('查找附近的设备',discover,icon:Icons.wifi_find,busy:working,translate:true),
          for(final peer in peers)
            TelevisionSettings.row(peer.name,()=>_connect(address:peer.origin.authority),
                value:peer.origin.authority,busy:working,icon:Icons.devices_other),
          if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)
            TelevisionSettings.row('扫码连接',_scan,icon:Icons.qr_code_scanner,busy:working,translate:true),
          TelevisionSettings.row('手动输入地址',()=>_connect(),icon:Icons.keyboard_outlined,busy:working,translate:true),
          TelevisionSettings.row('发送到旧版电视',()=>_connect(legacy:true),busy:working,
              icon:Icons.tv,value:'旧版整包设置',translate:true),
          if (working) ...[
            const LinearProgressIndicator(),
            TelevisionSettings.row('取消本次连接',_close,translate:true),
          ],
          if (hint.isNotEmpty) Padding(padding:const EdgeInsets.all(14),child:Text(hint)),
        ],
      ));
    }
    return Scaffold(
      appBar:AppBar(title:const AstraText('局域网设备同步')),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:690),
        child:ListView(padding:const EdgeInsets.fromLTRB(16,8,16,28),children:[
          SwitchListTile(autofocus:true,title:const AstraText('允许本机接收连接'),
            subtitle:const Text('仅限可信局域网。每次请求都需确认，十分钟后自动关闭'),
            value:_exchange.accepting,onChanged:working ? null : receive),
          if (_exchange.accepting) ...[
            ListTile(title:Text(_exchange.name),subtitle:const Text('附近设备中显示的本机名称，每天更新')),
            ListTile(title:SelectableText(_exchange.address),subtitle:Text(reveal ? _exchange.code : '• • • • • •'),
              leading:const Icon(Icons.devices),trailing:TextButton(onPressed:() => setState(() => reveal = !reveal),
                child:Text(reveal ? '隐藏' : '显示配对码'))),
            if (reveal) ...[
              Center(child:Semantics(label:'设备同步二维码',child:CustomPaint(
                size:const Size.square(180),painter:_PairImage(_exchange.qr)))),
              Center(child:TextButton.icon(onPressed:_exchange.rotate,icon:const Icon(AstraIcons.refresh),label:const AstraText('更换配对码'))),
            ],
          ],
          const Divider(),
          ListTile(title:const AstraText('查找附近的设备'),leading:const Icon(Icons.wifi_find),
            onTap:working ? null : discover),
          for (final peer in peers)
            ListTile(leading:const Icon(Icons.devices_other),title:Text(peer.name),subtitle:Text(peer.origin.authority),
              trailing:const Icon(Icons.chevron_right),
              onTap:working ? null : () => _connect(address:peer.origin.authority)),
          if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)
            ListTile(leading:const Icon(Icons.qr_code_scanner),title:const AstraText('扫码连接'),onTap:working ? null : _scan),
          ListTile(leading:const Icon(Icons.keyboard_outlined),title:const AstraText('手动输入地址'),
            onTap:working ? null : () => _connect()),
          ListTile(leading:const Icon(Icons.tv),title:const AstraText('发送到旧版电视'),
            subtitle:const Text('仅用于接收旧版整包设置的独立电视客户端'),
            onTap:working ? null : () => _connect(legacy:true)),
          if (working) ...[
            const LinearProgressIndicator(),
            TextButton(onPressed:_close,child:const AstraText('取消本次连接')),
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

MaterialPageRoute<String> _scannerPage({bool room=false,bool companion=false})=>MaterialPageRoute<String>(
    settings:const RouteSettings(name:'/qr_scan'),fullscreenDialog:true,
    builder:(_)=>_PairScan(room:room,companion:companion));

class _PairScan extends StatefulWidget {
  const _PairScan({required this.room,required this.companion});
  final bool room,companion;
  @override
  State<_PairScan> createState() => _PairScanState();
}

class _PairScanState extends State<_PairScan> {
  bool done = false;
  Future<void> _manual() async {
    if (done || ModalRoute.isCurrentOf(context)!=true) return;
    final value=await ask(context,'手动输入','直播间网址或 PureLive 分享码');
    if (!mounted || done || value==null || value.trim().isEmpty ||
        ModalRoute.isCurrentOf(context)!=true) return;
    if(value.length>16384) { notice(context,'请只填写直播间地址或分享码'); return; }
    done=true;
    Navigator.pop(context,value.trim());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(title:Text(widget.companion?'扫描翻译主机配对码':widget.room?'扫描直播间二维码':'扫描对方的同步二维码')),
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
          OutlinedButton.icon(onPressed:_manual,icon:const Icon(Icons.edit_outlined),label:const AstraText('手动输入')),
        ])));
    })),
  );

  Widget _camera()=>MobileScanner(
      errorBuilder:(ctx,_) => Center(child:TextButton(
        onPressed:widget.room?_manual:()=>Navigator.pop(ctx),
        child:widget.room?const AstraText('手动输入'):const Text('相机不可用，返回手动输入地址'))),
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
