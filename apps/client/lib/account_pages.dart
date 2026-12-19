part of 'main.dart';

typedef _Saved = ({String? selected,List<AccountInfo> items});

String _redAccountState(AccountInfo p)=>p.expired?'登录已过期':
    p.confirmed?'上次核对已通过':'平台身份待确认';

String _accountSummary(BuildContext context,String site,AccountInfo p,{bool detail=false}) {
  String two(int value)=>value.toString().padLeft(2,'0');
  String stamp(DateTime time) {
    final date=time.toLocal();
    return date.year.toString()+'-'+two(date.month)+'-'+two(date.day)+' '+two(date.hour)+':'+two(date.minute);
  }
  final uid=p.uidFor(site);
  return [
    if (site=='xiaohongshu') ClientWords.of(context,_redAccountState(p)),
    if (!detail && (p.note.isNotEmpty || p.confirmed)) p.display,
    if (uid!=null) 'UID '+uid,
    if (p.note.isNotEmpty) '本机备注',
    if (detail && p.note.isNotEmpty && p.confirmed) p.title,
    if (site!='xiaohongshu') p.confirmed?'保存时已验证':'仅本机保存',
    if (detail && p.checkedAt!=null) ClientWords.of(context,'上次核对')+' '+stamp(p.checkedAt!),
    if (detail || site=='douyu') '保存于 '+stamp(p.updated),
  ].join(' · ');
}

const _platformPaths={
  '/bilibili_qr_login':'bilibili','/bilibili_web_login':'bilibili',
  '/douyu_cookie':'douyin','/douyin_cookie':'douyin',
  '/douyu_account_cookie':'douyu','/huya_cookie':'huya',
  '/kuaishou_cookie':'kuaishou','/twitch_cookie':'twitch','/yy_cookie':'yy','/soop':'soop',
  '/xiaohongshu_cookie':'xiaohongshu',
};

// Legacy named destinations remain local. They show a method chooser and
// never initiate authorization or consume data from route arguments.
Widget? _accountPage(Host host,String route,{required bool secondary}) {
  final target=_platformPaths[route];
  if (target==null && route!='/settings_account') return null;
  return Builder(builder:(ctx) {
    if (!secondary && host.mirror.occupied) {
      return Scaffold(appBar:AppBar(title:const AstraText('平台账号')),
        body:const SafeArea(child:Center(child:Text('请先结束屏幕共享，再管理平台账号'))));
    }
    if (target==null) return _AccountList(host);
    return _AccountEditor(host,SignInSite.get(target),preferWeb:route=='/bilibili_web_login');
  });
}

Widget _accountBrand(SignInSite site,{double size=38})=>AstraSiteMark(
  AssetImage('assets/platforms/'+site.id+'.webp'),size:size,
  fallback:(_)=>Icon(Icons.account_circle_outlined,size:size*.8));

class _AccountList extends StatefulWidget {
  const _AccountList(this.host);
  final Host host;
  @override State<_AccountList> createState()=>_AccountListState();
}

enum _AccountScope { all('全部'),saved('已保存'),empty('未登录');
  const _AccountScope(this.title);
  final String title;
}

typedef _AccountStatus=({int count,bool? saved,AccountInfo? selected});
class _AccountListState extends State<_AccountList> {
  static const overseas={'twitch','soop'};
  late final book=widget.host.accounts;
  final summaries=<String,_AccountStatus>{};
  final revisions=<String,int>{};
  final search=TextEditingController();
  String query='';
  _AccountScope scope=_AccountScope.all;
  bool opening=false;

  @override void initState() {
    super.initState();
    for (final site in SignInSite.supported) { unawaited(_read(site)); }
  }
  @override void dispose(){search.dispose();super.dispose();}

  Future<void> _read(SignInSite site) async {
    final id=site.id,serial=(revisions[site.id]??0)+1;
    revisions[id]=serial;
    _AccountStatus result;
    try {
      final profile=await book.list(id);
      final selected=profile.items.where((p)=>p.id==profile.selected).firstOrNull;
      result=(count:profile.items.length,saved:profile.items.isNotEmpty,selected:selected);
    } catch (_) {
      result=(count:0,saved:null,selected:null);
    }
    if (mounted && serial==revisions[id]) setState(()=>summaries[id]=result);
  }

  Future<void> _open(SignInSite site) async {
    if (opening) return;
    if (widget.host.mirror.occupied) {notice(context,'请先结束屏幕共享');return;}
    opening=true;
    try {
      book.retry(site.id);
      await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>_AccountEditor(widget.host,site)));
      if (mounted) await _read(site);
    } finally { opening=false; }
  }

  bool _matches(SignInSite site) {
    final state=summaries[site.id];
    if (scope!=_AccountScope.all && state?.saved!= (scope==_AccountScope.saved)) return false;
    return [site.title,site.id,site.page.host,if (site.id=='bilibili') 'B站 哔站']
        .join(' ').toLowerCase().contains(query);
  }

  Widget _card(SignInSite site,bool tv,bool first) {
    final state=summaries[site.id];
    final selected=state?.selected;
    final label=selected!=null?_accountSummary(context,site.id,selected):
        state==null?ClientWords.of(context,'正在读取本机账号'):
        state.saved==null?ClientWords.of(context,'读取失败 · 选择后重试'):
        state.count==0?ClientWords.of(context,'未登录'):
        ClientWords.of(context,'已保存 {count} 个账号，未选择',args:{'count':state.count});
    if (tv) return TelevisionSettings.row(site.title,()=>_open(site),
      key:ValueKey(site.id),value:label,leading:_accountBrand(site,size:34),first:first);
    return ListTile(key:ValueKey(site.id),leading:_accountBrand(site),
      title:Text(site.title),subtitle:Text(label,maxLines:2,overflow:TextOverflow.ellipsis),
      trailing:const Icon(Icons.chevron_right),onTap:()=>_open(site));
  }

  @override Widget build(BuildContext context) {
    final tv=TelevisionSettings.active(context);
    final tones=Theme.of(context).colorScheme;
    final platforms=SignInSite.supported;
    final visible=platforms.where(_matches).toList();
    final local=visible.where((s)=>!overseas.contains(s.id)).toList();
    final other=visible.where((s)=>overseas.contains(s.id)).toList();
    final saved=summaries.values.where((s)=>s.saved==true).length;
    final checked=summaries.values.where((s)=>s.selected?.confirmed==true).length;
    final failed=summaries.values.where((s)=>s.saved==null).length;
    final allRead=summaries.length==platforms.length;
    // An unread platform is neither a confirmed empty account nor a logout.
    final summary=!allRead?ClientWords.of(context,'正在读取本机账号'):[
      if (failed==0 && saved==0) ClientWords.of(context,'尚无已保存的平台账号'),
      if (saved>0) ClientWords.of(context,'已保存 {count} / {total} 个平台',
          args:{'count':saved,'total':platforms.length}),
      if (checked>0) ClientWords.of(context,'通过验证 {count} 个',args:{'count':checked}),
      if (failed>0) ClientWords.of(context,'{count} 个平台读取失败，选择后重试',args:{'count':failed}),
    ].join(' · ');
    final content=ListView(padding:const EdgeInsets.fromLTRB(16,8,16,28),children:[
      Card(color:tones.secondaryContainer,child:ListTile(
        leading:Icon(Icons.lock_outline,color:tones.onSecondaryContainer),title:Text(summary),
        subtitle:const Text('每个平台独立管理。登录信息留在这台设备上，退出后保留关注和观看记录。'))),
      if (!tv) Padding(padding:const EdgeInsets.symmetric(vertical:10),
        child:TextField(controller:search,onChanged:(v)=>setState(()=>query=v.trim().toLowerCase()),
          textInputAction:TextInputAction.search,maxLength:80,
          decoration:InputDecoration(hintText:'搜索平台名称或官网域名',counterText:'',
            prefixIcon:const Icon(AstraIcons.search),border:const OutlineInputBorder(),
            suffixIcon:query.isEmpty?null:IconButton(tooltip:'清空搜索',icon:const Icon(Icons.clear),
              onPressed:()=>setState((){search.clear();query='';}))))),
      Wrap(spacing:8,children:[for(final option in _AccountScope.values)
        ChoiceChip(label:Text(option.title),selected:scope==option,
          onSelected:(_)=>setState(()=>scope=option))]),
      for (final (group,rows) in [('国内平台',local),('海外平台',other)])
        if (rows.isNotEmpty) ...[
          Padding(padding:const EdgeInsets.fromLTRB(16,18,16,6),child:Text(group+' · '+rows.length.toString(),
            style:TextStyle(color:tones.primary,fontWeight:FontWeight.w600))),
          for (final site in rows) _card(site,tv,site==visible.first),
        ],
      if (visible.isEmpty && allRead) Center(child:Column(children:[
        const SizedBox(height:20),
        const AstraStateMark(AstraIcons.emptySearch),
        const Text('没有符合条件的平台'),
        TextButton(onPressed:()=>setState(() {scope=_AccountScope.all;query='';search.clear();}),
          child:const Text('查看全部平台')),
      ])),
    ]);
    return tv?TelevisionSettings.page('平台账号',content):Scaffold(
      appBar:AppBar(title:const AstraText('平台账号')),body:SafeArea(child:Center(
        child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:720),child:content))));
  }
}

class _AccountEditor extends StatefulWidget {
  const _AccountEditor(this.host,this.site,{this.preferWeb=false});
  final bool preferWeb;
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
      if (result != null) notice(context,ClientWords.of(context,result));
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

  String _result(AccountInfo p) => p.expired?'登录已过期':p.confirmed ? '已验证 · ' + p.title : '仅核对了本机字段，平台登录状态待确认';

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
          if (result.connectionState!=ConnectionState.done) {
            return Center(child:CircularProgressIndicator(semanticsLabel:ClientWords.of(ctx,'正在读取本机账号')));
          }
          final data=result.data;
          if (data==null || result.hasError) {
            void retry() => setState(() { book.retry(id); snapshot=book.list(id); });
            return Center(child:SingleChildScrollView(padding:const EdgeInsets.all(20),
              child:Column(mainAxisSize:MainAxisSize.min,children:[
                Semantics(liveRegion:true,child:Text(ClientWords.of(ctx,'暂时读不到本机登录资料'),
                    textAlign:TextAlign.center,style:Theme.of(ctx).textTheme.titleMedium)),
                const SizedBox(height:8),
                Text(ClientWords.of(ctx,'已有记录仍在。请检查设备的密钥服务后重试。'),textAlign:TextAlign.center),
                const SizedBox(height:16),
                FilledButton.icon(autofocus:TelevisionSettings.active(ctx),onPressed:retry,
                    icon:const Icon(AstraIcons.refresh),label:Text(ClientWords.of(ctx,'重新读取'))),
              ])));
          }
          final active = data.items.where((p) => p.id == data.selected).firstOrNull;
          return AbsorbPointer(absorbing:busy,child:ListView(padding:const EdgeInsets.all(16),children:[
            if (busy) const LinearProgressIndicator(),
            ListTile(contentPadding:EdgeInsets.zero,leading:_accountBrand(site,size:46),
              title:Text(site.title+' · '+(active==null?ClientWords.of(context,'未登录'):id=='xiaohongshu'?
                ClientWords.of(context,_redAccountState(active)):active.confirmed?'保存时已验证':'本机已保存')),
              subtitle:Text(site.page.host,style:const TextStyle(fontFeatures:[ui.FontFeature.tabularFigures()]))),
            if (!online && id!='xiaohongshu') Padding(padding:const EdgeInsets.only(bottom:12),
              child:Text('本机仅核对资料格式，登录状态以'+site.title+'实际返回为准。',
                style:TextStyle(color:tone.onSurfaceVariant))),
            if (id=='xiaohongshu' && active?.expired!=true)
              const Padding(padding:EdgeInsets.only(bottom:12),
                child:AstraText('先保存到本机，再点击检查登录状态。仅能浏览直播时仍可能是访客。')),
            if (error != null) Semantics(liveRegion:true,child:ListTile(
              leading:Icon(Icons.info_outline,color:tone.error),title:Text(ClientWords.of(context,error!),style:TextStyle(color:tone.error)))),
            if (data.items.isNotEmpty) ...[
              Text('本机账号',style:Theme.of(context).textTheme.titleSmall),
              for (final p in data.items) Card(child:Column(children:[
                ListTile(leading:Icon(p.expired ? Icons.error_outline : p.id == data.selected ?
                    (p.confirmed?Icons.check_circle:Icons.radio_button_checked):Icons.person_outline,
                  color:p.expired?tone.error:p.id == data.selected ? tone.primary : tone.onSurfaceVariant),
                  title:Text(p.display,overflow:TextOverflow.ellipsis,maxLines:2),
                  subtitle:Text(_accountSummary(context,id,p,detail:true))),
                if (id=='xiaohongshu' && p.expired)
                  const Padding(padding:EdgeInsets.symmetric(horizontal:16),
                    child:AstraText('请重新登录，当前按访客使用。')),
                Padding(padding:const EdgeInsets.symmetric(horizontal:10),
                  child:Wrap(alignment:WrapAlignment.end,children:[
                    if (p.id != data.selected)
                      TextButton(onPressed:() => _run(() async {
                        await book.select(id,p.id);
                        return '已切换，新请求会使用这个账号';
                      }),child:const AstraText('切换'))
                    else ...[
                      if (!p.expired)
                        TextButton(onPressed:() => _run(() async => _result(await book.check(id,expected:p))),
                          child:AstraText(online || id=='xiaohongshu' ? '检查登录状态' : '查看验证状态')),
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
              FilledButton.icon(autofocus:!widget.preferWeb,icon:const Icon(Icons.qr_code),onPressed:_scan,
                label:Text(active == null ? '扫码登录' : '扫码添加账号')),
            if (id=='twitch') Padding(padding:const EdgeInsets.only(top:8),
              child:OutlinedButton.icon(icon:const Icon(Icons.qr_code),
                label:const AstraText('Twitch 弹幕授权'),
                onPressed:() async {
                  if (widget.host.mirror.occupied) {
                    notice(context,ClientWords.of(context,'请先结束屏幕共享'));
                    return;
                  }
                  await Navigator.push<void>(context,MaterialPageRoute(
                      builder:(_)=>_TwitchAccessPage(widget.host)));
                })),
            if (_OfficialLogin.available) ...[
              const SizedBox(height:8),
              OutlinedButton.icon(autofocus:widget.preferWeb || id!='bilibili',icon:const Icon(Icons.open_in_browser),onPressed:_web,
                  label:Text('在' + site.title + '官网登录')),
            ],
            if (!_OfficialLogin.available) const Padding(padding:EdgeInsets.only(top:10),
              child:Text('此设备未提供内置网页登录，请从可用方式中选择。')),
            const SizedBox(height:10),
            Card(child:ExpansionTile(title:Text(site.title+' · 手动登录'),initiallyExpanded:!_OfficialLogin.available,
              childrenPadding:const EdgeInsets.fromLTRB(16,0,16,16),children:[
              Text('仅使用你自己在' + site.page.host + '的登录资料。请勿输入账号密码，也不要将登录资料发给其他人。'),
              const SizedBox(height:12),
              _secret(cookie,'Cookie'),
              if (id == 'douyu') ExpansionTile(title:const Text('高级续期设置'),
                subtitle:const Text('选填，需与上面的登录资料属于同一会话'),
                children:[_secret(renewal,'LTP0'),_secret(device,'dy_did')]),
              OverflowBar(spacing:10,alignment:MainAxisAlignment.end,children:[
                TextButton(onPressed:_erase,child:const AstraText('清空')),
                FilledButton(onPressed:() => _run(() async {
                  final saved = await book.submit(id,cookie.text,renewal:renewal.text,device:device.text,
                    current:() => mounted && ModalRoute.of(context)?.isCurrent == true);
                  return _result(saved);
                }),child:Text(online ? '验证并保存' : '保存到本机')),
              ]),
            ])),
            if (id=='douyu') ...[
              const Divider(height:24),
              SwitchListTile(title:const AstraText('定时刷新播放地址'),
                subtitle:const AstraText('斗鱼直播约每 5 分钟断流时可开启。仅影响播放地址，不刷新登录信息。'),
                value:force,onChanged:(v) {
                  widget.host.store.setPreference('douyuForceRenew',v);
                  setState(()=>force=v);
                }),
            ],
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
    final state=WidgetsBinding.instance.lifecycleState;
    foreground=state==null || state==AppLifecycleState.resumed;
    if (foreground) unawaited(_refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted || foreground==(state==AppLifecycleState.resumed)) return;
    _generation++;
    _next?.cancel();
    setState(() {
      foreground=state==AppLifecycleState.resumed;
      if (_login?.expired==true) step=ScanStep.expired;
    });
    if (!foreground || failure!=null || step==ScanStep.expired) return;
    final code=_login;
    if (code!=null) { _schedule(code,_generation); }
    else { unawaited(_refresh()); }
  }

  void _leave() {
    _generation++;
    _next?.cancel();
    Navigator.pop(context,false);
  }
  Future<void> _refresh() async {
    if (!foreground || !mounted) return;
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
      bool current() => mounted && foreground && revision==_generation &&
          identical(code,_login) && ModalRoute.of(context)?.isCurrent==true;
      if (!current()) return;
      if (code.expired) { setState(()=>step=ScanStep.expired);return; }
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
    final waiting=step==ScanStep.confirm && ready;
    final colors=Theme.of(context).colorScheme;
    final code=_login;
    return Scaffold(appBar:AppBar(title:const Text('哔哩哔哩扫码登录'),
        leading:BackButton(onPressed:_leave)),
      body:SafeArea(child:LayoutBuilder(builder:(_,box){
        final width=math.min(296.0,math.max(120.0,box.maxWidth-48));
        final face= SizedBox.square(dimension:width,child:DecoratedBox(decoration:BoxDecoration(
          color:colors.surfaceContainerHigh,borderRadius:BorderRadius.circular(18)),
          child:Center(child:!foreground?const Icon(Icons.visibility_off_outlined,size:42):
            !ready?FilledButton.icon(autofocus:true,onPressed:_refresh,icon:const Icon(AstraIcons.refresh),
              label:const AstraText('刷新二维码')):
            waiting?Icon(Icons.smartphone_rounded,size:64,color:colors.primary):
            code==null?const AstraActivity(size:36):
            Semantics(image:true,label:'本机专用的哔哩哔哩登录二维码',child:ColoredBox(color:Colors.white,
              child:Padding(padding:const EdgeInsets.all(12),child:SizedBox.expand(
                child:CustomPaint(painter:_PairImage(code.url.toString())))))))));
        final actions=Column(mainAxisSize:MainAxisSize.min,children:[
          _accountBrand(SignInSite.get('bilibili'),size:38),
          const SizedBox(height:10),
          Semantics(liveRegion:true,child:Text(label,textAlign:TextAlign.center,
              style:Theme.of(context).textTheme.titleMedium)),
          const SizedBox(height:12),
          Text(waiting?'完成确认后会自动返回。取消将保留原账号。':'只用于当前设备登录，请勿分享二维码。',
            textAlign:TextAlign.center,style:TextStyle(color:colors.onSurfaceVariant)),
          const SizedBox(height:12),
          if (ready && foreground && code!=null)
            OutlinedButton.icon(onPressed:_refresh,icon:const Icon(AstraIcons.refresh),
              label:Text(waiting?'重新扫码':'刷新二维码')),
          TextButton(autofocus:ready,onPressed:_leave,child:const Text('取消并返回登录方式')),
        ]);
        return Center(child:SingleChildScrollView(padding:const EdgeInsets.all(20),child:
          box.maxWidth>=680?ConstrainedBox(constraints:const BoxConstraints(maxWidth:780),child:
            Row(children:[face,const SizedBox(width:32),Expanded(child:actions)])):
          Column(mainAxisSize:MainAxisSize.min,children:[face,const SizedBox(height:18),actions])));
      })));
  }
}
