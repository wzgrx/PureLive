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
  final _discovery = NearbyLookup();
  Json state = const {};
  String target = '',hint = '';
  bool pending = false;
  Timer? _poll,_settled;
  int _readSerial=0;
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
      if (link.occupied) _clearPanel();
      setState((){});
    }
  }

  // An invitation, the remote target and its controls belong to one snapshot.
  // Invalidate in-flight reads as well, including those started before a call.
  void _clearPanel() {
    _settled?.cancel();
    _readSerial++;
    _reading=false;
    offered=null;
    state=const {};
    target='';
  }

  void _disconnect() {
    _poll?.cancel();
    _clearPanel();
    final current = client;
    client = null;
    if (current!=null) {
      final call=link.current;
      if (call!=null && identical(call.client,current)) {
        call.detached=true;
      } else {
        unawaited(current.close());
      }
    }
  }

  int _foreground=0;
  bool _activePage(int serial)=>mounted && serial==_foreground &&
      ModalRoute.of(context)?.isCurrent==true &&
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;

  void _leave() {
    _foreground++;
    _discovery.cancel();
    if (link.choosing) return;
    _disconnect();
    if (mounted) setState(() { peers = []; hint = '接收与遥控已断开'; });
  }

  @override
  void dispose() {
    lifecycle.dispose();
    _discovery.cancel();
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
    final serial=_foreground;
    if (!await _allowLocalDevices(context,'接收遥控与镜像连接') || !_activePage(serial)) return;
    final list = await LocalExchange.interfaces();
    if (!mounted || !_activePage(serial)) return;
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
    if (address == null || !_activePage(serial)) return;
    final html = await rootBundle.loadString('assets/remote.html');
    if (!_activePage(serial)) return;
    await remote.enable(address,html);
  });

  Future<void> reload({bool force=false}) async {
    final control=client;
    if (control==null || _reading && !force || link.occupied) return;
    final ticket=++_readSerial;
    _reading=true;
    try {
      final response = await control.status();
      if (!mounted || control != client || ticket!=_readSerial || link.occupied) return;
      final page = response['targetId'],data = response['state'];
      setState(() {
        final mode=response['mirror'];
        offered=mode=='push' || mode=='view'?mode as String:null;
        target = page is String ? page : '';
        state = data is Json ? data : const {};
        if (hint == '连接中断，请刷新或重新配对') hint = '';
      });
    } catch (error) {
      if (!mounted || control!=client || ticket!=_readSerial || link.occupied) return;
      setState(() {
        if (error is Failure && error.httpStatus==401) {
          _disconnect();
          hint=error.description;
        } else {
          _clearPanel();
          hint='连接中断，请刷新或重新配对';
        }
      });
    } finally { if (ticket==_readSerial) _reading=false; }
  }

  Future<void> connect([String address = '']) async {
    final serial=_foreground;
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
    if (confirmed != true || !mounted || !_activePage(serial)) return;
    await run(() async {
      final origin = LocalExchange.parse(address).origin;
      if (!await _allowLocalDevices(context,'连接播放设备') || !_activePage(serial)) return;
      if (remote.running && Uri.parse(remote.url).origin == origin.origin) {
        throw const Failure(Problem.unavailable,'请选择另一台设备');
      }
      final session = Handset(origin);
      try {
        await session.pair(code);
        if (!_activePage(serial)) {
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
    _settled?.cancel();
    // A pre-command poll must not overwrite a later panel or timeline.
    _readSerial++;
    _reading=false;
    final before=target;
    try {
      await session.command(before,key,amount);
      if (!mounted || client!=session) return;
      if (media) setState(()=>hint='接收端已确认，请在接收端查看结果');
    } finally {
      if (mounted && client==session) {
        await reload(force:true);
        if (mounted && client==session && (target.isEmpty || target==before) &&
            const {'episodes','stations','speed','ok','back','menu','up','left','next','previous'}.contains(key)) {
          _settled=Timer(const Duration(milliseconds:350),(){
            if (mounted && !pending && client==session) unawaited(reload());
          });
        }
      }
    }
  });

  Future<void> push({bool input = false}) async {
    final session = client,field = state['inputId'],view = target;
    if (session == null || view.isEmpty || input && field is! int) return;
    final playlist=input && state['inputKind']=='playlist';
    final limit=state['inputLimit'];
    final text = await ask(context,ClientWords.of(context,playlist?'导入外部歌单':input?'填写搜索词':'推送直播间'),
        ClientWords.of(context,playlist?'歌单链接、编号或已配对手机输入':input?'输入主播名或房间号':'支持的直播间链接或分享文本'));
    if (!mounted || client != session || text == null || text.isEmpty) return;
    if (!input && (target!=view || state['canPush']==false)) {
      setState(()=>hint='接收端页面已变化，请刷新状态');
      return;
    }
    if (input && (state['inputId']!=field || target!=view)) {
      setState(()=>hint='电视输入框已切换，请重新输入');
      return;
    }
    if (input && limit is int && limit>0 && limit<=512 && text.length>limit) {
      setState(()=>hint='输入内容超过 '+limit.toString()+' 个字符');
      return;
    }
    await run(() async {
      if (input) {
        await session.text(view,field as int,text);
      } else {
        await session.room(text);
      }
      await reload(force:true);
    });
  }

  Widget controller(Handset control) {
    final actions = state['commands'];
    bool can(String name) => !pending && actions is List && actions.contains(name);
    final volume=state['volume'];
    final scoped=state['canPush']==false;
    final playbackTarget=target;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      ListTile(leading:const Icon(Icons.tv),title:Text(control.name,maxLines:1,overflow:TextOverflow.ellipsis),
        subtitle:Text(target.isEmpty ? ClientWords.of(context,'等待接收端返回首页或播放器') : (state['nick'] ?? state['title'] ?? '').toString(),
          maxLines:2,overflow:TextOverflow.ellipsis),
        trailing:IconButton(tooltip:ClientWords.of(context,'断开连接'),
            onPressed:()=>setState(_disconnect),icon:const Icon(Icons.link_off_rounded))),
      const SizedBox(height:12),
      AstraRemotePad(commands:actions is List?actions.whereType<String>().toSet():const <String>{},
        send:(key)=>unawaited(send(key)),kind:state['kind']?.toString()??'',
        lengthMs:state['lengthMs'] is int?state['lengthMs'] as int:0,
        positionMs:state['positionMs'] is int?state['positionMs'] as int:0,
        busy:pending,paused:state['paused']==true,playbackKey:playbackTarget,
        seek:(value){
          if (mounted && client==control && !pending && playbackTarget==target) {
            unawaited(send('seekTo',value));
          }
        }),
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
              icon:const Icon(AstraIcons.snapshot),label:const AstraText('保存视频帧')),
          if (actions.contains('recordLive'))
            OutlinedButton.icon(onPressed:can('recordLive')?()=>send('recordLive'):null,
              icon:const Icon(AstraIcons.rec),label:const AstraText('开始录制')),
          if (actions.contains('stopLive'))
            OutlinedButton.icon(onPressed:can('stopLive')?()=>send('stopLive'):null,
              icon:const Icon(AstraIcons.recActive),label:const AstraText('停止录制')),
        ]),
      ],
      if (volume is num) ...[
        Text('音量  ' + (volume * 100).round().toString() + '%'),
        Slider(value:volume.toDouble().clamp(0,1),
          onChanged:can('volume') ? (v) => setState(() => state = {...state,'volume':v}) : null,
          onChangeEnd:(v) => send('volume',v)),
      ],
      if (!scoped) ListTile(leading:const Icon(Icons.link),title:const AstraText('推送直播间'),
        onTap:pending || target.isEmpty ? null : () => push()),
      if (!scoped || state['inputId']!=null) ListTile(leading:const Icon(Icons.keyboard),
        title:AstraText(state['inputKind']=='playlist'?'导入外部歌单':'填写搜索词'),
        subtitle:state['inputId'] == null ? const Text('请先在电视端打开搜索输入框') : null,
        onTap:pending || state['inputId'] == null ? null : () => push(input:true)),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(title:Text(widget.mirror?'局域网屏幕镜像':'播放遥控'),actions:[
      if (client != null) IconButton(tooltip:'更新状态',onPressed:reload,icon:const Icon(AstraIcons.refresh)),
    ]),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:610),
      child:ValueListenableBuilder<int>(valueListenable:widget.host.remoteChanges,builder:(context,_,_) =>
        ListView(padding:const EdgeInsets.fromLTRB(16,10,16,24),children:[
          if (pending) const LinearProgressIndicator(),
          if (hint.isNotEmpty) Semantics(liveRegion:true,child:Padding(
            padding:const EdgeInsets.all(8),child:Text(hint))),
          if (TelevisionSettings.active(context) && !widget.mirror && client==null && !link.occupied)
            ListTile(leading:const Icon(Icons.tv),title:const Text('电视接收端'),
              subtitle:Text(remote.running?'在同一局域网内扫码配对。遥控仅作用于 PureLive。':
                '让手机与电视连接同一局域网，再开启下方开关。显示配对信息后，在手机上选择这台电视。')),
          if(widget.mirror && !link.occupied && client==null && remote.devices.isEmpty)
            const ListTile(leading:Icon(AstraIcons.cast),title:Text('先配对另一台设备'),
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
                final serial=_foreground;
                if (!await _allowLocalDevices(context,'查找播放设备') || !_activePage(serial)) return;
                final nearby = _discovery.find(const BonjourDirectory(), LocalService.remote);
                final found = <Uri,LocalPeer>{};
                try {
                  for (final peer in await Handset.find()) {
                    found[peer.origin] = peer;
                  }
                } on SocketException {
                  // Bonjour can still resolve a receiver when UDP is unavailable.
                }
                for (final peer in await nearby) {
                  found.putIfAbsent(peer.origin, () => peer);
                }
                if (!_activePage(serial)) return;
                setState(() {
                  peers = found.values.where((p) => p.origin.toString() + '/' != remote.url).take(48).toList();
                  if (peers.isEmpty) hint = '未发现设备，请确认对方已开启遥控';
                });
              })),
            for (final p in peers)
              ListTile(title:Text(p.name),subtitle:Text(p.origin.authority),leading:const Icon(Icons.tv),
                onTap:pending ? null : () => connect(p.origin.authority)),
            if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)
              ListTile(leading:const Icon(Icons.qr_code_scanner),title:const Text('扫描接收端地址'),
                onTap:pending ? null : () async {
                  final code = await Navigator.push<String>(context,_scannerPage());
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
