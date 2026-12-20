part of 'main.dart';

String _cloudError(Object error) => switch (error) {
  Failure f => f.description,
  FormatException _ => '请检查地址、目录或备份格式',
  _ => '操作未完成，请核对设备存储和服务器状态',
};

class _DavPage extends StatefulWidget {
  const _DavPage(this.host);
  final Host host;
  @override
  State<_DavPage> createState() => _DavPageState();
}

class _DavPageState extends State<_DavPage> {
  Host get host => widget.host;
  final keyFocus=_BackupFocus();
  late int _connection;
  bool get _currentConnection=>mounted && _connection==profiles.connectionVersion;
  bool _checkConnection() {
    if (_currentConnection) return true;
    if (mounted) setState(reset);
    return false;
  }
  late final StreamSubscription<void> _receiptChanges;
  @override
  void initState() {
    super.initState();
    _connection=profiles.connectionVersion;
    _receiptChanges=backups.receiptChanges.listen((_) {
      if (mounted) setState((){});
    });
  }
  @override
  void dispose() {
    unawaited(_receiptChanges.cancel());
    keyFocus.dispose();
    super.dispose();
  }
  DavProfiles get profiles => host.dav;
  DavBackups get backups => host.backups;
  final path = <String>[];
  List<DavFile> files = const [];
  bool loading = false,loaded = false;
  String? error;
  DavEndpoint? get selected => profiles.selected;
  String get location => path.isEmpty ? '服务器根目录' : path.join('/');
  int version = 0;

  void reset() {
    _connection=profiles.connectionVersion;
    version++;
    path.clear();
    files = const [];
    loading = loaded = false;
    error = null;
    backups.reschedule();
  }

  Future<void> run(Future<void> Function(DavRemote remote) task) async {
    if (!_checkConnection()) return;
    final server = selected;
    if (server == null || loading) return;
    final epoch = version;
    setState(() { loading = true; error = null; });
    try {
      final login = await profiles.login(server);
      if (_currentConnection && epoch == version && selected?.id == server.id) {
        await task(DavRemote(server,login,connected:()=>
            _currentConnection && epoch==version && selected?.id==server.id));
      }
    } catch (e) {
      if (mounted && epoch == version) setState(() => error = _cloudError(e));
    } finally {
      if (mounted && epoch == version && _checkConnection()) setState(() => loading = false);
    }
  }

  Future<void> _load(DavRemote remote,List<String> next) async {
    final epoch=version;
    bool valid()=>_currentConnection && epoch==version && selected?.id==remote.server.id;
    if (!valid()) return;
    final list = await remote.list(next);
    if (!valid()) return;
    setState(() {
      path..clear()..addAll(next);
      files = list;
      loaded = true;
    });
  }
  Future<void> refresh([List<String>? next]) =>
    run((remote) => _load(remote,next ?? List.of(path)));

  Future<void> edit([DavEndpoint? server]) async {
    if (!_checkConnection()) return;
    final added = await showDialog<bool>(context:context,
      builder:(_) => _DavEditor(profiles,server));
    if (mounted && added == true) setState(reset);
  }

  Future<void> choose() async {
    if (!_checkConnection()) return;
    final policy=profiles.policyVersion;
    final result = await showDialog<DavEndpoint>(context:context,builder:(ctx) => SimpleDialog(
      title:const Text('切换服务器'),children:[
        for (final item in profiles.entries) ListTile(
          title:Text(item.label,maxLines:1,overflow:TextOverflow.ellipsis),
          subtitle:Text(item.base.host),selected:item.id == selected?.id,
          trailing:item.id == selected?.id ? const Icon(Icons.check) : null,
          onTap:() => Navigator.pop(ctx,item)),
        const Padding(padding:EdgeInsets.all(16),child:Text('切换后需要重新启用自动备份。')),
      ]));
    if (!mounted || result == null || result.id == selected?.id) return;
    try {
      profiles.select(result,expectedPolicy:policy);
      setState(reset);
    } catch (e) {
      if (_checkConnection()) notice(context,_cloudError(e));
    }
  }

  Future<void> removeProfile() async {
    if (!_checkConnection()) return;
    final policy=profiles.policyVersion;
    final current = selected;
    if (current == null || !await host.confirm(context,'移除本机服务器配置？',
        '移除 ' + current.label + ' 和本机保存的登录信息，保留所有远端文件。') || !mounted) return;
    try {
      profiles.delete(current,expectedPolicy:policy);
      setState(reset);
    } catch (e) {
      if (_checkConnection()) notice(context,_cloudError(e));
    }
  }

  Future<void> upload(bool onlyFollows) async {
    if (!_checkConnection()) return;
    final server=selected;
    if (server==null || loading) return;
    final original=location,ticket=version,policyAtOpen=profiles.policyVersion,folder=List<String>.of(path);
    bool current()=>mounted && ticket==version && policyAtOpen==profiles.policyVersion && selected?.id==server.id &&
        selected?.base==server.base && location==original;
    var include=host.store.preference('backupContents')!='data';
    var includeTv=false,includeWall=false,includeInteractions=false,secure=false;
    final hasInteractions=!onlyFollows && host.store.hasInteractionBackup;
    final available=!onlyFollows && host.store.hasTvBackup;
    final hasWall=!onlyFollows && host.store.hasWallBackup;
    final accepted=await showDialog<bool>(context:context,builder:(dialog)=>StatefulBuilder(
      builder:(ctx,draw)=>AlertDialog(scrollable:true,
        title:Text(onlyFollows?'上传关注备份？':'上传资料备份？'),
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(server.base.host+' · '+original),
          if (server.base.scheme=='http')
            Text('当前连接为明文 HTTP。',style:TextStyle(color:Theme.of(ctx).colorScheme.error)),
          const SizedBox(height:12),
          if (onlyFollows) const Text('包含平台关注和分区。') else ...[
            const Text('包含关注、历史、标签、备注和观看计划。默认排除平台账号、录制文件和本地互动正文。'),
            SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('包含可迁移设置'),
              value:include,onChanged:(value)=>draw((){
                include=value;
                if (!value) {includeTv=false;includeWall=false;}
              })),
            if (hasInteractions && server.base.scheme=='https')
              _InteractionBackupChoice(includeInteractions,(v)=>draw(()=>includeInteractions=v)),
            if (hasInteractions && server.base.scheme!='https')
              const AstraText('手动上传本地互动记录需要 HTTPS 连接。'),
            if (include && hasWall && server.base.scheme=='https')
              _WallLayoutChoice(includeWall,(v)=>draw(()=>includeWall=v)),
            if (include && hasWall && server.base.scheme!='https')
              const AstraText('手动上传多画面布局需要 HTTPS 连接。'),
            if (include && available && server.base.scheme=='https')
              _TvAttachmentSwitch(includeTv,(v)=>draw(()=>includeTv=v),remote:true,encrypted:secure),
            if (include && available && server.base.scheme!='https')
              const Text('手动上传网络电视资料需要 HTTPS 连接。'),
            _AccountAttachment(secure,server.base.scheme=='https'?(v)=>draw(()=>secure=v):null),
            const Text('只记住设置选项。自动备份单独设置，始终排除频道和订阅地址。'),
          ],
        ]),
        actions:[
          TextButton(autofocus:true,onPressed:()=>_closeBackupDialog<bool>(dialog,false),child:const AstraText('取消')),
          FilledButton(onPressed:()=>_closeBackupDialog<bool>(dialog,true),child:Text(secure?'设置口令并上传':'上传压缩备份')),
        ])));
    if (!current() || accepted!=true) return;
    await run((remote) async {
      if (!current()) return;
      bool active()=>current() && (!secure || !host.mirror.occupied);
      if (!active()) throw const Failure(Problem.cancelled,'请先结束屏幕共享');
      final lock=secure?await _newBackupLock(context,active):null;
      try {
        if (!active() || secure && lock==null) return;
        await backups.manual(remote,folder,onlyFollows:onlyFollows,includeSettings:include,
            includeTv:includeTv,includeWall:includeWall,includeInteractions:includeInteractions,
            current:active,lock:lock);
      } finally {
        lock?.dispose();
      }
      if (!current()) return;
      var saved=true;
      if (!onlyFollows) {
        try { host.store.setPreference('backupContents',include?'settings':'data'); }
        catch (_) { saved=false; }
      }
      notice(context,saved?'已上传新备份':'已上传，未记住本次选择');
      await _load(remote,folder);
    });
  }

  Future<void> create() async {
    if (loading || !_checkConnection()) return;
    final at=version,folder=List<String>.of(path),original=location;
    bool valid()=>_currentConnection && version==at && location==original;
    final name = await ask(context,'新建目录','单层目录名称');
    if (!valid() || name == null || name.isEmpty) return;
    if (!DavEndpoint.validSegment(name)) { notice(context,'请输入有效的单层目录名称'); return; }
    await run((remote) async {
      if (!valid()) return;
      await remote.create([...folder,name]);
      if (valid()) await _load(remote,folder);
    });
  }

  Future<void> fileMenu(DavFile file,{bool direct=false}) async {
    if (!_checkConnection()) return;
    final server=selected;
    final at=version,locationAtOpen=location,policyAtOpen=profiles.policyVersion,folder=List<String>.of(path);
    if (server==null || file.folder || loading) return;
    bool current()=>mounted && version==at && policyAtOpen==profiles.policyVersion && selected?.id==server.id &&
        location==locationAtOpen && files.contains(file);
    final menu = direct?0:await showDialog<int>(context:context,builder:(ctx) => SimpleDialog(
      title:Text(file.name,maxLines:2,overflow:TextOverflow.ellipsis),
      children:[
        for (final action in const ['预览并恢复','下载副本','删除远端备份'].indexed)
          ListTile(autofocus:action.$1==0,title:Text(action.$2),onTap:()=>Navigator.pop(ctx,action.$1)),
      ],
    ));
    if (!current() || menu==null) return;
    if (menu==2) {
      final agreed=await showDialog<bool>(context:context,builder:(ctx) {
        final colors=Theme.of(ctx).colorScheme;
        return AlertDialog(scrollable:true,title:const Text('删除远端备份？'),
          content:Text([server.label+' · '+locationAtOpen,file.name,
            '只删除选中的远端文件。删除后不可恢复，保留本机资料。'].join('\n\n')),
          actions:[
            TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
            FilledButton(style:FilledButton.styleFrom(backgroundColor:colors.error,foregroundColor:colors.onError),
              onPressed:()=>Navigator.pop(ctx,true),child:const Text('删除远端文件')),
          ]);
      });
      if (agreed!=true || !current()) return;
    }
    await run((remote) async {
      if (!current()) return;
      if (menu==2) {
        if (file.tag==null) {
          final latest=(await remote.list(folder)).where((item)=>item.name==file.name).firstOrNull;
          if (!current()) return;
          if (latest!=file) throw const Failure(Problem.cancelled,'远端文件已发生变化，请刷新目录再确认');
        }
        await remote.remove(folder,file,current:current);
        if (current()) await _load(remote,folder);
        return;
      }
      final data = await remote.load(folder,file);
      if (!current()) return;
      if (menu == 1) {
        final suffix=BackupLock.protected(data) || file.name.toLowerCase().endsWith('.plb')
            ? '.plb' : file.name.toLowerCase().endsWith('.gz') ? '.json.gz' : '.json';
        final location = await FilePicker.saveFile(fileName:'PureLive-download' + suffix,bytes:data);
        if (mounted && location != null) notice(context,'已保存本地副本');
      } else {
        final plan=await host._decodeBackup(context,data,file.name,valid:current);
        if (plan!=null && current()) await host.preview(context,plan,valid:current);
      }
    });
  }

  Future<void> policy() async {
    if (!_checkConnection()) return;
    final current = selected;
    if (current == null) return;
    await showDialog<void>(context:context,builder:(_) => _BackupOptions(backups,current,host));
    if (mounted) setState(() {});
  }
  void up() {
    if (path.isNotEmpty && !loading) unawaited(refresh(path.take(path.length-1).toList()));
  }
  static bool isBackup(DavFile entry) => RegExp(r'\.(?:json(?:\.gz)?|plb)$',caseSensitive:false).hasMatch(entry.name);
  String size(int count) => count < 0 ? '' : count < 1024 ? count.toString() + ' B' :
      count < 1048576 ? (count / 1024).toStringAsFixed(1) + ' KB' : (count / 1048576).toStringAsFixed(1) + ' MB';

  @override
  Widget build(BuildContext context) {
    if (!_currentConnection) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _checkConnection(); });
      return const SizedBox.shrink();
    }
    final server = selected;
    final configured = server != null && profiles.ready(server);
    final choices = profiles.entries;
    final last = server == null ? null : backups.last(server);
    final retry=server==null?null:backups.retryAt(server);
    final retryNote=retry==null?null:retry.isAfter(DateTime.now())
        ?ClientWords.of(context,'上次自动备份失败，最早于 {time} 重试。',
            args:{'time':retry.toLocal().toString().substring(0,16)})
        :ClientWords.of(context,'上次自动备份失败，等待重试。');
    final visible = files.where((v) => v.folder || isBackup(v)).toList();
    void help() { showDialog<void>(context:context,builder:(ctx) => AlertDialog(
              title:const Text('连接与备份'),scrollable:true,
              content:const Text('使用云盘提供的 WebDAV 目录和应用专用密码，优先选择 HTTPS。可先测试连接，再手动查看目录。自动备份只上传，恢复始终先预览。开启账号备份后，.plb 文件使用独立口令加密，仅在原设备密钥有效时恢复登录记录。换机请重新登录。云盘密码与互动正文始终排除。'),
              actions:[
                TextButton(onPressed:()=>Navigator.push<void>(ctx,
                  MaterialPageRoute(builder:(_)=>const _DavDiagram())),child:const Text('查看流程图')),
                TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('知道了')),
              ],
            )); }
    if (TelevisionSettings.active(context)) {
      return PopScope(
        canPop:path.isEmpty,
        onPopInvokedWithResult:(popped,_) { if (!popped) up(); },
        child:TelevisionSettings.page('WebDAV 云端备份',ListView.builder(
          controller:keyFocus.list,padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),
          itemCount:visible.length+1,
          itemBuilder:(ctx,index) {
            if (index>0) {
              final entry=visible[index-1];
              final description=[if (!entry.folder && entry.name.toLowerCase().endsWith('.plb')) '加密',
                  if(entry.modified!=null) entry.modified.toString().substring(0,16),
                  if(!entry.folder) size(entry.size)].join(' · ');
              if (entry.folder) return TelevisionSettings.row(entry.name,
                  ()=>unawaited(refresh([...path,entry.name])),
                  busy:loading,icon:Icons.folder_outlined,value:description);
              return _TvBackupEntry(keyFocus,entry.name,description,index,
                key:ValueKey((server?.id,location,entry.name)),
                busy:loading,activate:(more)=>fileMenu(entry,direct:!more));
            }
            return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              TelevisionSettings.row('添加服务器',()=>edit(),focus:keyFocus.header,first:true,busy:loading,icon:Icons.add,translate:true),
              if (choices.isNotEmpty)
                TelevisionSettings.row(server?.label ?? '选择服务器',choose,busy:loading,
                    value:server?.base.host,icon:Icons.cloud_outlined),
              if (server!=null) ...[
                TelevisionSettings.row(configured?'编辑登录信息':'填写登录信息',
                    ()=>edit(server),busy:loading),
                TelevisionSettings.row('移除配置',removeProfile,busy:loading,translate:true),
              ],
              if (server!=null && configured) ...[
                if (server.base.scheme=='http')
                  const Text('此服务器使用明文 HTTP，网络中的其他人可能读取登录信息和备份。'),
                TelevisionSettings.row('上传当前资料',()=>upload(false),busy:loading,
                    icon:Icons.cloud_upload_outlined,translate:true),
                TelevisionSettings.row('仅上传关注',()=>upload(true),busy:loading,translate:true),
                TelevisionSettings.row('自动备份',policy,busy:loading,icon:Icons.schedule,
                  value:(backups.active?'每 ${backups.hours} 小时':'未开启')+
                    (backups.includesAccounts?' · 加密':'')+
                    (last==null?'':' · 最近成功 '+last.toString().substring(0,16)),translate:true),
                if (retryNote!=null) Text(retryNote,style:TextStyle(color:Theme.of(context).colorScheme.error)),
                TelevisionSettings.row('新建目录',create,busy:loading,translate:true),
                if (path.isNotEmpty) TelevisionSettings.row('上一级',up,busy:loading,
                    icon:Icons.arrow_upward,translate:true),
                TelevisionSettings.row(loaded?'刷新目录':'浏览目录',()=>refresh(),
                    value:location,icon:AstraIcons.refresh,busy:loading),
                if (loaded && !loading && visible.isEmpty) const Text('当前目录没有备份文件'),
              ],
              TelevisionSettings.row('使用帮助',help,icon:Icons.help_outline,translate:true),
              if (loading) const LinearProgressIndicator(),
              if (error!=null) Text(error!,style:TextStyle(color:Theme.of(ctx).colorScheme.error)),
            ]);
          },
        )),
      );
    }
    return PopScope(
      canPop:path.isEmpty,
      onPopInvokedWithResult:(popped,_) { if (!popped) up(); },
      child:Scaffold(
        appBar:AppBar(title:const AstraText('WebDAV 云端备份'),
          leading:BackButton(onPressed:path.isNotEmpty ? up : () => Navigator.pop(context)),
          actions:[
            IconButton(tooltip:'添加服务器',autofocus:server == null,onPressed:loading ? null : () => edit(),icon:const Icon(Icons.add)),
            IconButton(tooltip:'使用帮助',onPressed:help,icon:const Icon(Icons.help_outline)),
          ]),
        body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
          child:ListView.builder(padding:const EdgeInsets.fromLTRB(16,8,16,24),itemCount:visible.length + 1,
            itemBuilder:(ctx,index) {
              if (index == 0) return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                if (choices.isEmpty)
                  ListTile(title:const Text('连接你的云盘'),subtitle:const Text('备份、浏览和恢复 PureLive 资料'),
                    leading:const Icon(Icons.cloud_outlined),onTap:() => edit())
                else
                  ListTile(autofocus:true,title:Text(server?.label ?? '选择服务器'),
                    subtitle:Text(server == null ? '选择旧库导入的地址' :
                      server.base.host + (configured ? '' : ' · 待填写登录信息')),
                    leading:const Icon(Icons.cloud_outlined),trailing:const Icon(Icons.expand_more),
                    onTap:loading ? null : choose),
                if (server != null) Wrap(spacing:6,children:[
                  TextButton(onPressed:loading ? null : () => edit(server),
                    child:Text(configured ? '编辑登录信息' : '填写登录信息')),
                  TextButton(onPressed:loading ? null : removeProfile,child:const AstraText('移除配置')),
                ]),
                if (server != null && configured) ...[
                  if (server.base.scheme == 'http')
                    Text('此服务器使用明文 HTTP，网络中的其他人可能读取登录信息和备份。',
                      style:TextStyle(color:Theme.of(context).colorScheme.error)),
                  FilledButton.icon(onPressed:loading ? null : () => upload(false),
                    icon:const Icon(Icons.cloud_upload_outlined),label:const AstraText('上传当前资料')),
                  ListTile(title:const AstraText('自动备份'),leading:const Icon(Icons.schedule),
                    subtitle:Text((backups.active ? '每 ' + backups.hours.toString() + ' 小时' : '未开启') +
                      (backups.includesAccounts?' · 加密':'') +
                      (last == null ? '' : ' · 最近成功 ' + last.toString().substring(0,16))+
                      (retryNote==null?'':'\n'+retryNote)),
                    trailing:const Icon(Icons.chevron_right),onTap:loading ? null : policy),
                  const Divider(),
                  ListTile(contentPadding:EdgeInsets.zero,title:Text(location,maxLines:2,overflow:TextOverflow.ellipsis),
                    leading:path.isEmpty ? const Icon(Icons.folder_open) : IconButton(
                      tooltip:'上一级',onPressed:loading ? null : up,icon:const Icon(Icons.arrow_upward)),
                    trailing:IconButton(tooltip:'刷新目录',onPressed:loading ? null : () => refresh(),icon:const Icon(AstraIcons.refresh))),
                  Wrap(spacing:6,children:[
                    if (!loaded) TextButton(onPressed:loading ? null : () => refresh(),child:const Text('浏览目录')),
                    TextButton(onPressed:loading ? null : () => upload(true),child:const AstraText('仅上传关注')),
                    TextButton(onPressed:loading ? null : create,child:const AstraText('新建目录')),
                  ]),
                  if (loading) const LinearProgressIndicator(),
                  if (loaded && !loading && visible.isEmpty) const Text('当前目录没有备份文件'),
                ],
                if (error != null) Padding(padding:const EdgeInsets.all(8),
                  child:Text(error!,style:TextStyle(color:Theme.of(ctx).colorScheme.error))),
              ]);
              final entry = visible[index-1];
              void use() {
                if (entry.folder) {
                  unawaited(refresh([...path,entry.name]));
                } else {
                  unawaited(fileMenu(entry));
                }
              }
              return GestureDetector(onSecondaryTap:entry.folder || loading?null:use,child:ListTile(
                leading:Icon(entry.folder ? Icons.folder_outlined : entry.name.toLowerCase().endsWith('.plb') ? Icons.lock_outline : Icons.description_outlined),
                title:Text(entry.name,maxLines:2,overflow:TextOverflow.ellipsis),
                subtitle:Text([if (!entry.folder && entry.name.toLowerCase().endsWith('.plb')) '加密',
                  if (entry.modified != null) entry.modified.toString().substring(0,16),
                  if (!entry.folder) size(entry.size)].join(' · ')),
                onTap:loading ? null : entry.folder?use:()=>fileMenu(entry,direct:true),
                onLongPress:loading || entry.folder?null:use,
                trailing:entry.folder ? const Icon(Icons.chevron_right) : IconButton(
                  tooltip:'备份操作',onPressed:loading ? null : use,icon:const Icon(Icons.more_horiz)),
              ));
            },
          ),
        ))),
      ),
    );
  }
}

class _DavEditor extends StatefulWidget {
  const _DavEditor(this.profiles,this.server);
  final DavProfiles profiles;
  final DavEndpoint? server;
  @override
  State<_DavEditor> createState() => _DavEditorState();
}

class _DavEditorState extends State<_DavEditor> {
  late final int _expectedPolicy;
  @override
  void initState() {
    super.initState();
    _expectedPolicy=widget.profiles.policyVersion;
  }
  late String name = widget.server?.label ?? '';
  late String address = widget.server?.base.toString() ?? '';
  String user = '',password = '';
  bool waiting = false,allowHttp = false;
  String? error;
  String? checked;

  Future<void> request(bool save) async {
    if (waiting) return;
    setState(() { waiting = true; error = null; checked = null; });
    try {
      final endpoint = DavEndpoint.create(name,address);
      final creds = DavLogin(user.trim(),password)..validate();
      if (endpoint.base.scheme == 'http' && !allowHttp) {
        setState(() => error = '请使用 HTTPS，或先确认明文 HTTP 风险');
        return;
      }
      if (!save) {
        await DavRemote(endpoint,creds).list(const [],check:true);
        if (mounted) setState(() => checked = '已连接，可读取此目录');
        return;
      }
      if (widget.profiles.ready(endpoint)) {
        final replace = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
          title:const AstraText('替换本机登录信息？'),
          scrollable:true,
          content:Text([
            ClientWords.of(ctx,creds.empty?'用户名和密码为空，将保存为匿名连接。':'将保存这次填写的用户名和密码。'),
            ClientWords.of(ctx,'自动备份需重新启用。新计划单独计时，保留此前上传的文件。'),
          ].join('\n\n')),
          actions:[
            TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('返回')),
            FilledButton(onPressed:() => Navigator.pop(ctx,true),child:const AstraText('替换')),
          ]));
        if (!mounted || replace != true) return;
      }
      bool current()=>mounted && ModalRoute.isCurrentOf(context)==true;
      if (!current()) return;
      await widget.profiles.save(endpoint,creds,expectedPolicy:_expectedPolicy,current:current);
      if (current()) Navigator.pop(context,true);
    } catch (e) {
      if (mounted) setState(() => error = _cloudError(e));
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  void change(VoidCallback op) => setState(() { error = null; checked = null; op(); });

  @override
  Widget build(BuildContext context) {
    final fixed = widget.server != null;
    return PopScope(canPop:!waiting,child:AlertDialog(
      title:Text(fixed ? '填写登录信息' : '添加 WebDAV 配置'),scrollable:true,
      content:SizedBox(width:480,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,
        children:[
          TextFormField(initialValue:name,autofocus:!fixed,enabled:!fixed && !waiting,
              decoration:const InputDecoration(labelText:'配置名称'),onChanged:(v) => change(() => name = v)),
          TextFormField(initialValue:address,enabled:!fixed && !waiting,keyboardType:TextInputType.url,
              decoration:const InputDecoration(labelText:'目录地址',hintText:'https://…/dav/'),
              autocorrect:false,enableSuggestions:false,
              onChanged:(v) => change(() { address = v; allowHttp = false; })),
          TextFormField(autofocus:fixed,enabled:!waiting,autocorrect:false,enableSuggestions:false,
              decoration:const InputDecoration(labelText:'用户名'),onChanged:(v) => change(() => user = v)),
          TextFormField(enabled:!waiting,obscureText:true,autocorrect:false,enableSuggestions:false,
              decoration:const InputDecoration(labelText:'密码或应用专用密码'),
              onChanged:(v) => change(() => password = v)),
          if (address.trim().toLowerCase().startsWith('http:'))
            CheckboxListTile(contentPadding:EdgeInsets.zero,title:const Text('继续使用明文 HTTP'),
              subtitle:const Text('请仅在可信网络中使用。密码和文件可能被读取。'),
              value:allowHttp,onChanged:waiting ? null : (v) => change(() => allowHttp = v == true)),
          if (waiting) const LinearProgressIndicator(),
          if (error != null || checked != null) Padding(padding:const EdgeInsets.only(top:12),
            child:Text(error ?? checked!,style:TextStyle(color:error == null ?
              Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.error))),
        ])),
      actions:[
        TextButton(onPressed:waiting ? null : () => request(false),child:const AstraText('测试连接')),
        TextButton(onPressed:waiting ? null : () => Navigator.pop(context),child:const AstraText('取消')),
        FilledButton(onPressed:waiting ? null : () => request(true),child:const AstraText('保存')),
      ],
    ));
  }
}

class _BackupOptions extends StatefulWidget {
  const _BackupOptions(this.backups,this.server,this.host);
  final Host host;
  final DavBackups backups;
  final DavEndpoint server;
  @override
  State<_BackupOptions> createState() => _BackupOptionsState();
}
class _BackupOptionsState extends State<_BackupOptions> {
  late bool enabled = widget.backups.active, follows = widget.backups.follows;
  late bool secure=widget.backups.includesAccounts;
  late final int policyAtOpen;
  @override void initState() {super.initState();policyAtOpen=widget.backups.profiles.policyVersion;}
  bool saving=false,replaceKey=false;
  late int interval=widget.backups.hours,keep=widget.backups.keep;
  late String path=widget.backups.directory;
  String? error;
  bool get connected=>policyAtOpen==widget.backups.profiles.policyVersion &&
      widget.backups.profiles.selected?.id==widget.server.id &&
      widget.backups.profiles.ready(widget.server);

  String? get pathError {
    try { DavBackups.path(path);return null; }
    catch (_) { return '请填写相对目录，最多八层，层级间用 / 分隔'; }
  }

  Future<int?> _choose(String label,List<String> values,int initial)=>showDialog<int>(
    context:context,builder:(ctx)=>SimpleDialog(title:Text(label),children:[
      for(final (i,text) in values.indexed)
        ListTile(selected:i==initial,autofocus:i==initial,title:Text(text),
          trailing:i==initial?const Icon(Icons.check):null,onTap:()=>Navigator.pop(ctx,i)),
    ]));

  Future<void> _number({required bool hours}) async {
    final selected=hours?interval:keep;
    final options={
      ...(hours?const [1,6,12,24,48,72,168]:const [1,3,7,15,30]),selected,
    }.toList()..sort();
    final title=hours?'备份间隔':'保留份数',unit=hours?'小时':'份',max=hours?168:100;
    final i=await _choose(title,[
      for(final n in options) n.toString()+' '+unit+(hours && n==24?' · 一天':''),
      '自定义',
    ],options.indexOf(selected));
    if (!mounted || i==null) return;
    int? value;
    if (i<options.length) {
      value=options[i];
    } else {
      int? draft=selected;
      value=await showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,draw)=>
        AlertDialog(title:Text(title),scrollable:true,content:TextFormField(
          initialValue:selected.toString(),autofocus:true,keyboardType:TextInputType.number,
          inputFormatters:[FilteringTextInputFormatter.digitsOnly,LengthLimitingTextInputFormatter(3)],
          decoration:InputDecoration(suffixText:unit,helperText:'1 至 '+max.toString()+' '+unit,
            errorText:draft==null?'超出范围，请重新输入':null),
          onChanged:(raw)=>draw(() {
            final n=int.tryParse(raw);
            draft=n!=null && n>=1 && n<=max?n:null;
          })),actions:[
            TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
            FilledButton(onPressed:draft==null?null:()=>Navigator.pop(ctx,draft),child:const AstraText('确定')),
          ])));
    }
    if (mounted && value!=null) setState(() {if (hours) {interval=value!;} else {keep=value!;} });
  }

  Future<void> _content() async {
    final index=await _choose('备份内容',['应用资料与设置','仅关注和分区'],follows?1:0);
    if (mounted && index!=null) setState((){follows=index==1;if(follows) secure=false;});
  }

  Future<void> apply() async {
    if (saving) return;
    final protect=secure && enabled && !follows;
    final folder=path;
    final previous=(enabled,follows,secure,interval,keep,replaceKey);
    bool current()=>mounted && connected && path==folder &&
        (enabled,follows,secure,interval,keep,replaceKey)==previous && !widget.host.mirror.occupied;
    setState(() {saving=true;error=null;});
    BackupLock? key;
    try {
      if (widget.backups.profiles.policyVersion!=policyAtOpen ||
          widget.backups.profiles.selected?.id!=widget.server.id || (enabled && !connected)) {
        setState(()=>error='服务器或登录信息已变化，请重新打开设置');
        return;
      }
      if (protect) {
        if (!current()) throw const Failure(Problem.cancelled,'请先结束屏幕共享');
        if (replaceKey || !widget.backups.canReuse(widget.server,folder)) {
          key=await _newBackupLock(context,current);
          if (key==null || !current()) return;
        }
        await widget.backups.protect(server:widget.server,directory:folder,
            hours:interval,keep:keep,current:current,lock:key);
      } else {
        if (widget.backups.includesAccounts && enabled) {
          final accepted=await widget.host.confirm(context,'后续自动备份将不再加密',
              '新的自动备份使用普通压缩文件，排除平台账号。已有加密文件仍需原口令打开。');
          if (!accepted || !mounted || !connected) return;
        }
        widget.backups.change(directory:folder,enable:enabled,hours:interval,keep:keep,follows:follows,
            expectedPolicy:policyAtOpen,server:widget.server);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(()=>error=_cloudError(e));
    } finally {
      key?.dispose();
      if (mounted) setState(()=>saving=false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready=connected,validation=pathError;
    Widget choice(String title,String value,VoidCallback change)=>ListTile(contentPadding:EdgeInsets.zero,
      title:Text(title),subtitle:Text(value),trailing:const Icon(Icons.chevron_right),onTap:saving?null:change);
    return AlertDialog(
      title:const AstraText('自动备份'),scrollable:true,
      content:SizedBox(width:460,child:Column(mainAxisSize:MainAxisSize.min,
          crossAxisAlignment:CrossAxisAlignment.start,children:[
        SwitchListTile(autofocus:true,contentPadding:EdgeInsets.zero,title:Text(widget.server.label),
          subtitle:Text(ready?'应用在前台时按间隔上传，启动或返回前台时检查到期任务。':'请先填写服务器登录信息。'),
          value:enabled,onChanged:saving || !ready && !enabled?null:(v)=>setState(()=>enabled=v)),
        const Text('保存前请确认连接可用。启用后已到期的备份可能立即上传。'),
        const SizedBox(height:16),
        TextFormField(initialValue:path,enabled:!saving,decoration:InputDecoration(labelText:'远端相对目录',
          helperText:widget.server.base.host,errorText:validation,border:const OutlineInputBorder()),
          onChanged:(value)=>setState(() { path=value;error=null; })),
        choice('备份内容',follows?'仅关注和分区':'应用资料与设置',_content),
        if (!follows && enabled) ...[
          _AccountAttachment(secure,widget.server.base.scheme=='https' && !saving
              ?(v)=>setState(()=>secure=v):null,automatic:true),
          if (secure && widget.backups.canReuse(widget.server,path))
            CheckboxListTile(contentPadding:EdgeInsets.zero,value:replaceKey,
              title:const Text('更新备份口令'),subtitle:const Text('已有文件仍需原口令打开'),
              onChanged:saving?null:(v)=>setState(()=>replaceKey=v==true)),
        ],
        choice('备份间隔',interval.toString()+' 小时',()=>_number(hours:true)),
        choice('保留份数',keep.toString()+' 份',()=>_number(hours:false)),
        const Text('排除云盘密码和本地互动正文。仅清理本机在此目录创建、版本匹配的同类自动备份。普通与加密文件分别保留。'),
        if (error!=null) Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ])),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context),child:const AstraText('取消')),
        FilledButton(onPressed:saving || validation!=null || enabled && !ready?null:apply,
          child:Text(saving?'保存中…':secure && enabled && !follows &&
              (replaceKey || !widget.backups.canReuse(widget.server,path))?'设置口令并保存':'保存设置')),
      ]);
  }
}
