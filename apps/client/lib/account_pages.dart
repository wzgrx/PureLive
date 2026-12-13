part of 'main.dart';

typedef _Saved = ({String? selected,List<AccountInfo> items});

String _accountSummary(String site,AccountInfo p,{bool detail=false}) {
  final date=p.updated.toLocal();
  String two(int value)=>value.toString().padLeft(2,'0');
  final stamp=date.year.toString()+'-'+two(date.month)+'-'+two(date.day)+' '+two(date.hour)+':'+two(date.minute);
  final uid=p.uidFor(site);
  return [
    if (!detail && (p.note.isNotEmpty || p.confirmed)) p.display,
    if (uid!=null) 'UID '+uid,
    if (p.note.isNotEmpty) '本机备注',
    if (p.confirmed) '保存时已验证' else if (site=='xiaohongshu') '平台身份待确认' else '仅本机保存',
    if (detail || site=='douyu') '保存于 '+stamp,
  ].join(' · ');
}

class _AccountList extends StatefulWidget {
  const _AccountList(this.host);
  final Host host;
  @override
  State<_AccountList> createState() => _AccountListState();
}

class _AccountListState extends State<_AccountList> {
  late final book = widget.host.accounts;
  final _summaries = <String,Future<_Saved>>{};
  Future<void> _open(SignInSite site) async {
    book.retry(site.id);
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder:(_) => _AccountEditor(widget.host,site)));
    if (mounted) setState(() { _summaries.remove(site.id); });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(appBar:AppBar(title:const AstraText('平台账号')),body:SafeArea(child:Center(
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:720),child:ListView(
        padding:const EdgeInsets.fromLTRB(16,8,16,28),children:[
          Card(color:colors.secondaryContainer,child:ListTile(
            leading:Icon(Icons.lock_outline,color:colors.onSecondaryContainer),
            title:const Text('每个平台单独登录'),
            subtitle:const Text('登录资料仅保存在这台设备上，不随备份或局域网同步。退出后保留关注和观看记录。'))),
          for (final (i,site) in SignInSite.supported.indexed) ...[
            if (i == 0 || i == 5) Padding(padding:const EdgeInsets.fromLTRB(16,18,16,6),
              child:Text(i == 0 ? '常用平台' : '更多账号',style:TextStyle(color:colors.primary,fontWeight:FontWeight.w600))),
            FutureBuilder<_Saved>(future:_summaries.putIfAbsent(site.id,() => book.list(site.id)),builder:(_,result) {
              final profile = result.connectionState==ConnectionState.done?result.data:null;
              final current = profile == null ? null : profile.items.where((p) => p.id == profile.selected).firstOrNull;
              final status = result.hasError ? '读取失败 · 点按重试' : profile == null ? '正在读取' :
                  current != null ? _accountSummary(site.id,current) :
                  profile.items.isEmpty ? '未登录' : '有 ' + profile.items.length.toString() + ' 个账号可切换';
              return ListTile(autofocus:i == 0,
                leading:Icon(current == null ? Icons.account_circle_outlined : Icons.account_circle,
                  color:current == null ? colors.onSurfaceVariant : colors.primary),
                title:Text(site.title),subtitle:Text(status,maxLines:2,overflow:TextOverflow.ellipsis),
                trailing:const Icon(Icons.chevron_right),onTap:() => _open(site));
            }),
          ],
        ])))));
  }
}

class _AccountEditor extends StatefulWidget {
  const _AccountEditor(this.host,this.site);
  final Host host;
  final SignInSite site;
  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  final cookie = TextEditingController(), renewal = TextEditingController(),device = TextEditingController();
  SignInSite get site => widget.site;
  String get id => site.id;
  AccountBook get book => widget.host.accounts;
  late Future<_Saved> snapshot = book.list(id);
  bool busy = false;
  String? error;
  late bool force = widget.host.store.preference('douyuForceRenew') == true;
  void _erase() {
    cookie.clear();
    renewal.clear();
    device.clear();
  }
  @override
  void dispose() {
    cookie.dispose();
    renewal.dispose();
    device.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() { busy=true; error=null; });
    try {
      final result = await action();
      if (!mounted) return;
      _erase();
      snapshot = book.list(id);
      if (result != null) notice(context,result);
    } catch (e) {
      if (mounted) snapshot=book.list(id);
      error = e is Failure ? e.description : '账号操作未完成，请稍后重试';
    } finally {
      if (mounted) setState(() => busy=false);
    }
  }

  Future<void> _label(AccountInfo profile) async {
    var value=profile.note;
    final saved=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('小红书账号备注'),scrollable:true,
      content:TextFormField(initialValue:value,autofocus:true,maxLength:40,
        decoration:const InputDecoration(labelText:'本机备注',helperText:'仅用于区分账号，留空可清除',helperMaxLines:2),
        onChanged:(v)=>value=v,onFieldSubmitted:(v)=>Navigator.pop(ctx,v)),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,value),child:const AstraText('保存')),
      ]));
    if (!mounted || saved==null || saved.trim()==profile.note) return;
    await _run(() async {
      await book.labelRedAccount(profile,saved);
      return saved.trim().isEmpty?'已清除本机备注':'已保存本机备注';
    });
  }

  Future<void> _forget(AccountInfo profile,bool selected) async {
    final task = selected ? '退出登录' : '移除账号';
    final agreed = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
      title:Text(selected ? '退出' + site.title + '账号？' : '移除这个账号？'),
      scrollable:true,
      content:Text('只清除“' + profile.display +
          (profile.uidFor(id)==null?'':' · UID '+profile.id) +
          '”在这台设备上的登录资料。其他账号、关注和观看记录会保留。'),
      actions:[
        TextButton(onPressed:() => Navigator.pop(ctx,false),child:const AstraText('取消')),
        FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(ctx).colorScheme.error),
          onPressed:() => Navigator.pop(ctx,true),child:Text(task)),
      ]));
    if (!mounted || agreed != true) return;
    await _run(() async { await book.forget(id,profile.id); return '本机登录资料已移除'; });
  }

  Future<void> _scan() => _run(() async {
    final success = await Navigator.push<bool>(context,MaterialPageRoute(builder:(_) => _BiliScan(book)));
    return success == true ? '哔哩哔哩登录成功' : null;
  });

  Future<void> _web() => _run(() async {
    final revision = book.revision(id);
    final saved = await Navigator.push<bool>(context,MaterialPageRoute(
        builder:(_) => _OfficialLogin(site,book,revision)));
    return saved == true ? '已保存本机登录状态' : null;
  });

  String _result(AccountInfo p) => p.confirmed ? '已验证 · ' + p.title : '仅核对了本机字段，平台登录状态待确认';

  Widget _secret(TextEditingController field,String label) => Padding(
    padding:const EdgeInsets.symmetric(vertical:6),
    child:TextField(controller:field,obscureText:true,autocorrect:false,enableSuggestions:false,
      enableIMEPersonalizedLearning:false,keyboardType:TextInputType.visiblePassword,
      textInputAction:TextInputAction.done,decoration:InputDecoration(labelText:label,
        filled:true,border:const OutlineInputBorder(),suffixIcon:IconButton(
          tooltip:'清空' + label,icon:const Icon(Icons.clear),onPressed:field.clear))));

  @override
  Widget build(BuildContext context) {
    final tone = Theme.of(context).colorScheme;
    final online = const {'bilibili','douyin','soop'}.contains(id);
    return Scaffold(appBar:AppBar(title:Text(site.title + '账号')),body:SafeArea(child:Center(
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:680),
        child:FutureBuilder<_Saved>(future:snapshot,builder:(ctx,result) {
          if (result.hasError) {
            return Center(child:ListTile(title:const Text('暂时读不到本机登录资料'),
              subtitle:const Text('已有记录仍在。请检查设备的密钥服务后重试。'),
              trailing:IconButton(tooltip:ClientWords.of(context,'重新读取'),icon:const Icon(Icons.refresh),
                onPressed:() => setState(() { book.retry(id); snapshot = book.list(id); }))));
          }
          final data = result.connectionState==ConnectionState.done?result.data:null;
          if (data == null) return const Center(child:CircularProgressIndicator());
          final active = data.items.where((p) => p.id == data.selected).firstOrNull;
          return AbsorbPointer(absorbing:busy,child:ListView(padding:const EdgeInsets.all(16),children:[
            if (busy) const LinearProgressIndicator(),
            if (error != null) Semantics(liveRegion:true,child:ListTile(
              leading:Icon(Icons.info_outline,color:tone.error),title:Text(error!,style:TextStyle(color:tone.error)))),
            if (data.items.isNotEmpty) ...[
              Text('本机账号',style:Theme.of(context).textTheme.titleSmall),
              for (final p in data.items) Card(child:Column(children:[
                ListTile(leading:Icon(p.id == data.selected ? Icons.check_circle : Icons.person_outline,
                  color:p.id == data.selected ? tone.primary : tone.onSurfaceVariant),
                  title:Text(p.display,overflow:TextOverflow.ellipsis,maxLines:2),
                  subtitle:Text(_accountSummary(id,p,detail:true))),
                if (id=='xiaohongshu' && !p.confirmed)
                  const Padding(padding:EdgeInsets.symmetric(horizontal:16),
                    child:Text('能浏览直播也可能是访客。备注只在本机显示，重新登录其他账号后自动清除。')),
                Padding(padding:const EdgeInsets.symmetric(horizontal:10),
                  child:Wrap(alignment:WrapAlignment.end,children:[
                    if (p.id != data.selected)
                      TextButton(onPressed:() => _run(() async {
                        await book.select(id,p.id);
                        return '已切换，新请求会使用这个账号';
                      }),child:const AstraText('切换'))
                    else ...[
                      TextButton(onPressed:() => _run(() async => _result(await book.check(id))),
                        child:Text(online ? '检查登录状态' : '查看验证状态')),
                      if (id=='xiaohongshu')
                        TextButton(onPressed:()=>_label(p),child:Text(p.note.isEmpty?'添加备注':'编辑备注')),
                      if (p.renewable) TextButton(onPressed:() => _run(() async {
                        await book.renew();
                        return '斗鱼登录资料已更新';
                      }),child:const AstraText('立即续期')),
                    ],
                    TextButton(onPressed:() => _forget(p,p.id == data.selected),
                      child:Text(p.id == data.selected ? '退出登录' : '移除',style:TextStyle(color:tone.error))),
                  ])),
              ])),
              const SizedBox(height:16),
            ],
            if (id == 'bilibili')
              FilledButton.icon(icon:const Icon(Icons.qr_code),onPressed:_scan,
                label:Text(active == null ? '扫码登录' : '扫码添加账号')),
            if (_OfficialLogin.available) ...[
              const SizedBox(height:8),
              OutlinedButton.icon(icon:const Icon(Icons.open_in_browser),onPressed:_web,
                  label:Text('在' + site.title + '官网登录')),
            ],
            if (id == 'douyu')
              SwitchListTile(title:const Text('播放前主动续期'),
                subtitle:const Text('有续期资料时生效，短时间重复进房只请求一次。'),
                value:force,onChanged:(v) {
                  widget.host.store.setPreference('douyuForceRenew',v);
                  setState(() => force=v);
                }),
            const SizedBox(height:10),
            Card(child:ExpansionTile(title:const Text('手动登录'),initiallyExpanded:!_OfficialLogin.available && id != 'bilibili',
              childrenPadding:const EdgeInsets.fromLTRB(16,0,16,16),children:[
              Text('仅使用你自己在' + site.page.host + '的登录资料。请勿输入账号密码，也不要将登录资料发给其他人。'),
              const SizedBox(height:12),
              _secret(cookie,'Cookie'),
              if (id == 'douyu') ExpansionTile(title:const Text('高级续期设置'),
                subtitle:const Text('选填，需与上面的登录资料属于同一会话'),
                children:[_secret(renewal,'LTP0'),_secret(device,'dy_did')]),
              if (!online) const Padding(padding:EdgeInsets.symmetric(vertical:10),
                  child:Text('只检查字段格式，实际状态以平台响应为准。')),
              OverflowBar(spacing:10,alignment:MainAxisAlignment.end,children:[
                TextButton(onPressed:_erase,child:const AstraText('清空')),
                FilledButton(onPressed:() => _run(() async {
                  final saved = await book.submit(id,cookie.text,renewal:renewal.text,device:device.text,
                    current:() => mounted && ModalRoute.of(context)?.isCurrent == true);
                  return _result(saved);
                }),child:Text(online ? '验证并保存' : '保存到本机')),
              ]),
            ])),
            const ListTile(leading:Icon(Icons.info_outline),title:Text('更改账号后请重新打开直播间'),
              subtitle:Text('当前播放和录制不会强制中断。')),
          ]));
        })))));
  }
}

class _BiliScan extends StatefulWidget {
  const _BiliScan(this.book);
  final AccountBook book;
  @override
  State<_BiliScan> createState() => _BiliScanState();
}

class _BiliScanState extends State<_BiliScan> with WidgetsBindingObserver {
  int _generation = 0;
  Timer? _next;
  BiliLoginCode? _login;
  ScanStep step = ScanStep.waiting;
  String? failure;
  bool foreground = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(() => foreground = state == AppLifecycleState.resumed);
  }
  Future<void> _refresh() async {
    final current = ++_generation;
    _next?.cancel();
    setState(() { _login=null; failure=null; step=ScanStep.waiting; });
    try {
      final code = await widget.book.beginBili();
      if (!mounted || current != _generation) return;
      setState(() => _login=code);
      _schedule(code,current);
    } catch (_) {
      if (mounted && current == _generation) setState(() => failure='二维码加载失败，请刷新');
    }
  }
  void _schedule(BiliLoginCode code,int revision) {
    _next = Timer(const Duration(seconds:2),() async {
      bool current() => mounted && revision == _generation && ModalRoute.of(context)?.isCurrent == true;
      if (!current()) return;
      if (code.expired) { setState(() => step=ScanStep.expired); return; }
      if (!foreground) { _schedule(code,revision); return; }
      try {
        final result = await widget.book.scanBili(code,current);
        if (!current()) return;
        if (result == ScanStep.done) { Navigator.pop(context,true); return; }
        setState(() => step=result);
        if (step != ScanStep.expired) _schedule(code,revision);
      } catch (e) {
        if (current()) setState(() => failure=e is Failure ? e.description : '扫码状态读取失败，请刷新');
      }
    });
  }
  @override
  void dispose() {
    _generation++;
    _next?.cancel();
    _login=null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final ready = failure == null && step != ScanStep.expired;
    final label = failure ?? switch (step) {
      ScanStep.waiting => _login == null ? '正在获取二维码' : '请用哔哩哔哩客户端扫码',
      ScanStep.confirm => '已扫码，请在手机上确认',
      ScanStep.expired => '二维码已失效，请刷新',
      ScanStep.done => '已登录',
    };
    return Scaffold(appBar:AppBar(title:const Text('哔哩哔哩扫码登录')),
      body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          Semantics(liveRegion:true,child:Text(label,textAlign:TextAlign.center,style:Theme.of(context).textTheme.titleMedium)),
          const SizedBox(height:18),
          if (ready && _login != null && foreground)
            Semantics(image:true,label:'本机专用的哔哩哔哩登录二维码',child:ConstrainedBox(
              constraints:const BoxConstraints(maxWidth:300,maxHeight:300),child:AspectRatio(aspectRatio:1,
                child:CustomPaint(painter:_PairImage(_login!.url.toString())))))
          else if (ready) const CircularProgressIndicator(),
          const SizedBox(height:16),
          const Text('仅用于登录当前设备，请勿分享二维码。'),
          const SizedBox(height:12),
          FilledButton.tonalIcon(autofocus:true,onPressed:_refresh,icon:const Icon(Icons.refresh),label:const AstraText('刷新二维码')),
        ])))));
  }
}
