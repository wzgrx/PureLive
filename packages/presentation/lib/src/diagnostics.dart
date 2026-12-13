part of '../astra_presentation.dart';

Future<void> _networkSettings(BuildContext context,Services s) async {
  await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>_ProxyOptions(s)));
}
Future<void> _diagnostics(BuildContext context,Services s,{bool config=false}) async {
  await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>_Reports(s,config)));
}

Widget _systemPanel(BuildContext context,bool tv,String title,List<Widget> children) {
  final body=SingleChildScrollView(padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),
    child:Center(child:ConstrainedBox(constraints:BoxConstraints(maxWidth:tv?980:760),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children))));
  if (tv) return _TvLayout(title,body);
  return Scaffold(appBar:AppBar(title:Text(title)),body:SafeArea(child:body));
}

Widget _systemLine(bool tv,String label,VoidCallback run,
    {String? value,bool first=false,IconData? icon,bool? toggle}) {
  if (tv) return _TvRow(label,run,autofocus:first,icon:icon,toggled:toggle,
      value:toggle==null?value:(toggle?'开':'关'));
  if (toggle!=null) return SwitchListTile(title:Text(label),onChanged:(_)=>run(),
      subtitle:value==null?null:Text(value),value:toggle);
  return ListTile(title:Text(label),subtitle:value==null?null:Text(value),
    leading:icon==null?null:Icon(icon),onTap:run,trailing:const Icon(Icons.chevron_right));
}

Future<int?> _systemChoice(BuildContext context,bool tv,String title,List<String> items,
    {String? info,int selected=-1}) => showDialog<int>(context:context,builder:(ctx)=>Dialog(
      backgroundColor:tv?_tvPanel:null,
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:560),
        child:SingleChildScrollView(padding:const EdgeInsets.all(20),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(title,style:TextStyle(fontSize:20,fontWeight:FontWeight.bold,color:tv?_tvInk:null)),
            if (info!=null) Padding(padding:const EdgeInsets.only(top:12),
                child:Text(info,style:TextStyle(color:tv?_tvSoft:null))),
            const SizedBox(height:14),
            for (final pair in items.indexed)
              if (tv) _TvRow(pair.$2,()=>Navigator.pop(ctx,pair.$1),selected:pair.$1==selected,
                autofocus:pair.$1==(selected<0?0:selected))
              else ListTile(title:Text(pair.$2),autofocus:pair.$1==(selected<0?0:selected),
                selected:pair.$1==selected,trailing:pair.$1==selected?const Icon(Icons.check):null,
                onTap:()=>Navigator.pop(ctx,pair.$1)),
          ])))));

class _ProxyOptions extends StatefulWidget {
  const _ProxyOptions(this.s);
  final Services s;
  @override
  State<_ProxyOptions> createState()=>_ProxyOptionsState();
}

class _RouteDraft {
  _RouteDraft(Library store,this.scope) {
    final app=scope==RouteScope.app;
    final value=store.preference(app?'appProxyHost':'proxyHost');
    host=value is String?value:'';
    port=(store.preference(app?'appProxyPort':'proxyPort')??7897).toString();
    active=store.preference(app?'enableAppProxy':'enableProxy')==true;
  }
  final RouteScope scope;
  late String host,port;
  late bool active;
  String? result;
  bool checking=false;
  ProxyEndpoint? get endpoint=>ProxyEndpoint.parse(host,int.tryParse(port)??0);
}

class _ProxyOptionsState extends State<_ProxyOptions> {
  Services get s=>widget.s;
  bool get tv=>s.televisionLayout;
  late final routes=[for(final scope in RouteScope.values) _RouteDraft(s.library,scope)];

  Future<void> _edit(_RouteDraft item,bool address) async {
    if (item.checking) return;
    final answer=await ask(context,address?'代理主机':'代理端口',
        address?'IP 或主机名，不含协议和账号':'1 至 65535',initial:address?item.host:item.port);
    if (answer==null || !mounted) return;
    if (address?ProxyEndpoint.parse(answer,7897)==null:
        ProxyEndpoint.parse('localhost',int.tryParse(answer)??0)==null) {
      notice(context,address?'请输入有效的 IP 或主机名':'端口应为 1 至 65535');
      return;
    }
    setState((){
      if (address) {item.host=answer;} else {item.port=answer;}
      item.result='修改尚未保存';
    });
  }
  Future<void> _check(_RouteDraft item) async {
    if (item.checking) return;
    final endpoint=item.endpoint;
    if (endpoint==null) {notice(context,'请先填写有效的主机和端口');return;}
    final answer=await _systemChoice(context,tv,'检查连接',['取消','开始检查'],
      info:'通过该 HTTP 代理访问 GitHub 项目页，不发送任何登录信息。');
    if (!mounted || answer!=1) return;
    setState((){item.checking=true;item.result=null;});
    try {
      await s.checkEndpoint(endpoint);
      item.result='通过此代理可访问 GitHub';
    } catch (e) {
      item.result=e is Failure?e.description:'连接失败，请检查代理设置和网络';
    } finally {
      if (mounted) setState(()=>item.checking=false);
    }
  }
  Future<void> _save(_RouteDraft item) async {
    if (item.checking) return;
    final value=item.endpoint;
    if (item.active && value==null) {notice(context,'请先填写有效的主机和端口');return;}
    if (item.active) {
      final answer=await _systemChoice(context,tv,'启用代理？',['取消','保存并启用'],
        info:'仅使用你信任的代理。代理服务可以看到连接目标和未加密的内容。\n'+value!.authority);
      if (!mounted || answer!=1) return;
    }
    try {
      (s.library as LocalDiagnostics).setEndpoint(item.scope,value,enabled:item.active);
      setState(()=>item.result='已保存，新建连接时生效');
    } catch (_) { notice(context,'保存失败，请检查本地存储'); }
  }
  @override
  Widget build(BuildContext context)=>_systemPanel(context,tv,'网络与代理',[
    for(final item in routes) ...[
      _systemLine(tv,item.scope==RouteScope.app?'启用应用代理':'启用播放代理',(){
        if (item.checking) return;
        if (item.active) {
          try {
            (s.library as LocalDiagnostics).setEndpoint(item.scope,null,enabled:false);
          } catch (_) {notice(context,'关闭失败，请检查存储空间');return;}
        }
        setState((){
          item.active=!item.active;
          item.result=item.active?'请确认主机和端口并保存，才会生效':'已关闭，新建连接时生效';
        });
      },first:item.scope==RouteScope.app,toggle:item.active),
      Padding(padding:const EdgeInsets.fromLTRB(14,6,14,12),child:Text(item.scope==RouteScope.app?
          '数据请求、封面、弹幕、录制和版本检查使用此设置。独立登录窗口和设备配对除外。':
          '适用于 HTTP 和 HTTPS 视频及本地播放中转的上游。已打开的直播间需重新进入。')),
      if (item.active) ...[
      _systemLine(tv,'主机',()=>_edit(item,true),value:item.host.isEmpty?'未设置':item.host),
      _systemLine(tv,'端口',()=>_edit(item,false),value:item.port),
      _systemLine(tv,item.checking?'正在连接…':'检查连接',()=>_check(item)),
      _systemLine(tv,'保存'+(item.scope==RouteScope.app?'应用':'播放')+'代理',()=>_save(item)),
      ],
      if (item.result!=null) Padding(padding:const EdgeInsets.all(12),
        child:Semantics(liveRegion:true,child:Text(item.result!))),
      const Divider(height:28),
    ],
  ]);
}

class _Reports extends StatefulWidget {
  const _Reports(this.s,this.config);
  final Services s;
  final bool config;
  @override
  State<_Reports> createState()=>_ReportsState();
}
class _ReportsState extends State<_Reports> {
  Services get s=>widget.s;
  Library get store=>s.library;
  LocalDiagnostics get log=>store as LocalDiagnostics;
  bool get tv=>s.televisionLayout;
  bool session=true;
  int page=0;
  ReportLevel? filter;
  List<String> rows=[];
  static const chunk=25;
  @override
  void initState() {
    super.initState();
    _read();
  }
  void _read() {
    page=0;
    if (widget.config) {
      rows=[for(final pair in log.preview().entries) pair.key+'    '+pair.value.toString()];
      rows.sort();
    } else {
      rows=_logs(false);
    }
  }
  List<String> _logs(bool full)=>[
    for(final row in log.entries(session:full?false:session))
      if(full || filter==null || row.event.level==filter)
        row.at.toIso8601String().split('.').first.replaceFirst('T',' ')+'  '+
          row.event.level.label+'  '+row.event.title+
          (row.status==null?'':'  HTTP '+row.status.toString())
  ];
  Future<void> _scan(bool full) async {
    final text=full?_logs(true):rows;
    if (text.isEmpty) {notice(context,'没有对应的日志');return;}
    try {
      final ticket=await s.reportQr(text.join('\n'));
      if (!mounted || ModalRoute.of(context)?.isCurrent!=true ||
          WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) {
        ticket.stop();return;
      }
      try {
        await showDialog<void>(context:context,builder:(ctx)=>_LogTicket(ticket.image,
            full?'导出完整日志':'手机查看筛选结果',ticket.stop));
      } finally {
        ticket.stop();
      }
    } catch (_) {
      if (mounted) notice(context,'请连接同一局域网，或选择保存到文件');
    }
  }
  Future<void> _level(bool recording) async {
    final chosen=await _systemChoice(context,tv,recording?'记录级别':'筛选日志',
      [if (!recording) '全部级别',for(final l in ReportLevel.values) l.label],
      info:recording?'低于此级别的事件不会写入本机。':null);
    if (!mounted || chosen==null) return;
    if (recording) {
      store.setPreference('logLevel',ReportLevel.values[chosen].name);
    } else {
      filter=chosen==0?null:ReportLevel.values[chosen-1];
    }
    setState(_read);
  }
  Future<void> _clear() async {
    final answer=await _systemChoice(context,tv,'清空全部本地日志？',['取消','确定清空'],
      info:'包含此前运行的日志，观看历史和配置会保留。');
    if (answer==1 && mounted) {
      log.erase();
      setState(_read);
    }
  }
  Future<void> _export() async {
    if (rows.isEmpty) { notice(context,'当前没有可导出的记录'); return; }
    final copy=rows.join('\n');
    final answer=await _systemChoice(context,tv,'导出当前列表',['保存到文件','复制到剪贴板','取消'],
      info:widget.config?'仅导出已设定的非敏感选项，隐藏自定义文本。':'仅包括时间、级别、事件和响应码。共 '+rows.length.toString()+' 条。');
    if (!mounted || answer==null || answer==2) return;
    try {
      if (answer==0) {
        final saved=await s.saveDiagnostic(copy);
        if (mounted && saved) notice(context,'文件已保存');
      } else {
        await Clipboard.setData(ClipboardData(text:copy));
        if (mounted) notice(context,'已复制当前列表');
      }
    } catch (_) {
      if (mounted) notice(context,'导出失败，请检查文件选择器或使用复制');
    }
  }
  Future<void> _details(String line) async {
    final option=await _systemChoice(context,tv,widget.config?'配置项':'日志详情',
        ['返回','复制这条记录'],info:line);
    if (option==1) await Clipboard.setData(ClipboardData(text:line));
  }
  @override
  Widget build(BuildContext context) {
    final enabled=store.preference('enableLocalLog')==true;
    final level=ReportLevel.read(store.preference('logLevel'));
    return _systemPanel(context,tv,widget.config?'本地配置预览':'日志管理',[
      if (!widget.config) ...[
        _systemLine(tv,'启用本地日志',(){
          store.setPreference('enableLocalLog',!enabled);
          if (!enabled) log.report(SystemEvent.enabled);
          setState(_read);
        },first:true,toggle:enabled),
        Padding(padding:const EdgeInsets.all(12),
          child:Text('仅在本机保留最近 7 天内的 500 条事件。关闭记录后可手动清空。')),
        _systemLine(tv,'记录级别',()=>_level(true),value:level.label),
        _systemLine(tv,'时间范围',()=>setState((){session=!session;_read();}),
          value:session?'本次运行':'最近 7 天'),
        _systemLine(tv,'筛选日志',()=>_level(false),value:filter?.label??'全部级别'),
      ] else const Padding(padding:EdgeInsets.all(12),
        child:Text('列出已设定的可同步配置。自定义文本、地址、账号及内部记录已隐藏。')),
      _systemLine(tv,'刷新',()=>setState(_read),first:widget.config,icon:Icons.refresh),
      if (tv && !widget.config) ...[
        _systemLine(tv,'导出完整日志',()=>_scan(true),icon:Icons.qr_code,value:'扫码'),
        _systemLine(tv,'手机查看筛选结果',()=>_scan(false),icon:Icons.filter_alt_outlined),
      ],
      _systemLine(tv,'保存或复制当前列表',_export,icon:Icons.ios_share),
      if (!widget.config) _systemLine(tv,'清空日志',_clear,icon:Icons.delete_outline),
      const Divider(height:24),
      if (rows.isEmpty) const Padding(padding:EdgeInsets.all(16),child:Text('当前没有记录')),
      if (rows.length>chunk)
        _systemLine(tv,'选择页码',() async {
          final selected=await _systemChoice(context,tv,'选择页码',[
            for(int i=0;i<rows.length;i+=chunk) '第 '+(i~/chunk+1).toString()+' 页',
          ]);
          if (mounted && selected!=null) setState(()=>page=selected);
        },value:(page+1).toString()+' / '+((rows.length+chunk-1)~/chunk).toString()),
      for(final line in rows.skip(page*chunk).take(chunk))
        _systemLine(tv,line,()=>_details(line)),
    ]);
  }
}

class _LogTicket extends StatefulWidget {
  const _LogTicket(this.image,this.title,this.close,{this.download=false});
  final bool download;
  final Widget image;
  final String title;
  final VoidCallback close;
  @override
  State<_LogTicket> createState()=>_LogTicketState();
}
class _LogTicketState extends State<_LogTicket> {
  late final Timer timeout;
  late final AppLifecycleListener app;
  bool done=false;
  @override
  void initState(){
    super.initState();
    timeout=Timer(const Duration(minutes:2),_exit);
    app=AppLifecycleListener(onHide:_exit,onPause:_exit);
  }
  void _exit(){
    if (done || !mounted) return;
    done=true;
    widget.close();
    final route=ModalRoute.of(context);
    if (route?.isCurrent==true) {
      Navigator.pop(context);
    } else if (route!=null && route.isActive) {
      Navigator.removeRoute(context,route);
    }
  }
  @override
  void dispose(){
    done=true;
    timeout.cancel();
    app.dispose();
    widget.close();
    super.dispose();
  }
  @override
  Widget build(BuildContext context)=>Dialog(backgroundColor:_tvPanel,child:ConstrainedBox(
    constraints:const BoxConstraints(maxWidth:700),child:SingleChildScrollView(
      padding:const EdgeInsets.all(20),child:Wrap(alignment:WrapAlignment.center,
        crossAxisAlignment:WrapCrossAlignment.center,spacing:24,runSpacing:12,children:[
          SizedBox.square(dimension:MediaQuery.sizeOf(context).height<460?175:228,child:widget.image),
          SizedBox(width:305,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(widget.title,style:const TextStyle(fontSize:21,fontWeight:FontWeight.bold,color:_tvInk)),
            const SizedBox(height:14),
            Text(widget.download?'请用手机浏览器扫码下载。仅在可信局域网使用，限首台设备，两分钟后或关闭窗口即失效。':
                '仅在可信局域网使用。用手机浏览器扫码查看或复制，仅供首台设备访问。两分钟后或关闭此窗口即失效。',
                style:const TextStyle(color:_tvSoft,fontSize:16,height:1.45)),
            const SizedBox(height:12),
            _TvRow('结束分享',_exit,autofocus:true),
          ])),
        ]))));
}
