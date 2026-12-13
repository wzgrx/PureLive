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
    version++;
    path.clear();
    files = const [];
    loading = loaded = false;
    error = null;
    backups.reschedule();
  }

  Future<void> run(Future<void> Function(DavRemote remote) task) async {
    final server = selected;
    if (server == null || loading) return;
    final epoch = version;
    setState(() { loading = true; error = null; });
    try {
      final login = await profiles.login(server);
      if (mounted && epoch == version && selected?.id == server.id) {
        await task(DavRemote(server,login));
      }
    } catch (e) {
      if (mounted && epoch == version) setState(() => error = _cloudError(e));
    } finally {
      if (mounted && epoch == version) setState(() => loading = false);
    }
  }

  Future<void> _load(DavRemote remote,List<String> next) async {
    final list = await remote.list(next);
    if (!mounted || selected?.id != remote.server.id) return;
    setState(() {
      path..clear()..addAll(next);
      files = list;
      loaded = true;
    });
  }
  Future<void> refresh([List<String>? next]) =>
    run((remote) => _load(remote,next ?? List.of(path)));

  Future<void> edit([DavEndpoint? server]) async {
    final added = await showDialog<bool>(context:context,
      builder:(_) => _DavEditor(profiles,server));
    if (mounted && added == true) setState(reset);
  }

  Future<void> choose() async {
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
    profiles.select(result);
    setState(reset);
  }

  Future<void> removeProfile() async {
    final current = selected;
    if (current == null || !await host.confirm(context,'移除本机服务器配置？',
        '移除 ' + current.label + ' 和本机保存的登录信息，保留所有远端文件。') || !mounted) return;
    profiles.delete(current);
    setState(reset);
  }

  Future<void> upload(bool onlyFollows) async {
    final current = selected;
    if (current == null) return;
    final ok = await host.confirm(context,onlyFollows ? '上传关注备份？' : '上传资料备份？',
      current.base.host + ' · ' + location + '\n' +
      (onlyFollows ? '包含平台关注和分区。' : '包含关注、历史、备注和可导出的设置，排除登录信息和本地互动记录。') +
      (current.base.scheme == 'http' ? '\n当前连接为明文 HTTP。' : ''));
    if (!mounted || !ok || selected?.id != current.id) return;
    await run((remote) async {
      final folder = List.of(path);
      await backups.manual(remote,folder,onlyFollows:onlyFollows);
      if (!mounted) return;
      notice(context,'已上传新备份');
      await _load(remote,folder);
    });
  }

  Future<void> create() async {
    final name = await ask(context,'新建目录','单层目录名称');
    if (!mounted || name == null || name.isEmpty) return;
    if (!DavEndpoint.validSegment(name)) { notice(context,'请输入有效的单层目录名称'); return; }
    await run((remote) async {
      await remote.create([...path,name]);
      if (mounted) await _load(remote,List.of(path));
    });
  }

  Future<void> fileMenu(DavFile file) async {
    final menu = await showDialog<int>(context:context,builder:(ctx) => SimpleDialog(
      title:Text(file.name,maxLines:2,overflow:TextOverflow.ellipsis),
      children:[
        for (final action in const ['预览并恢复','下载副本','删除远端备份'].indexed)
          SimpleDialogOption(onPressed:() => Navigator.pop(ctx,action.$1),child:Text(action.$2)),
      ],
    ));
    if (!mounted || menu == null) return;
    if (menu == 2 && !await host.confirm(context,'删除远端备份？','仅删除当前目录中的 ' + file.name + '，此操作不可撤销。')) return;
    if (!mounted) return;
    await run((remote) async {
      final folder = List.of(path);
      if (menu == 2) {
        await remote.remove(folder,file);
        if (mounted) await _load(remote,folder);
        return;
      }
      final data = await remote.load(folder,file);
      if (!mounted) return;
      if (menu == 1) {
        final suffix = file.name.toLowerCase().endsWith('.gz') ? '.json.gz' : '.json';
        final location = await FilePicker.saveFile(fileName:'PureLive-download' + suffix,bytes:data);
        if (mounted && location != null) notice(context,'已保存本地副本');
      } else {
        await host.preview(context,host.store.previewBytes(data));
      }
    });
  }

  Future<void> policy() async {
    final current = selected;
    if (current == null) return;
    await showDialog<void>(context:context,builder:(_) => _BackupOptions(backups,current));
    if (mounted) setState(() {});
  }
  void up() {
    if (path.isNotEmpty && !loading) unawaited(refresh(path.take(path.length-1).toList()));
  }
  static bool isBackup(DavFile entry) => RegExp(r'\.json(?:\.gz)?$',caseSensitive:false).hasMatch(entry.name);
  String size(int count) => count < 0 ? '' : count < 1024 ? count.toString() + ' B' :
      count < 1048576 ? (count / 1024).toStringAsFixed(1) + ' KB' : (count / 1048576).toStringAsFixed(1) + ' MB';

  @override
  Widget build(BuildContext context) {
    final server = selected;
    final configured = server != null && profiles.ready(server);
    final choices = profiles.entries;
    final last = server == null ? null : backups.last(server);
    final visible = files.where((v) => v.folder || isBackup(v)).toList();
    return PopScope(
      canPop:path.isEmpty,
      onPopInvokedWithResult:(popped,_) { if (!popped) up(); },
      child:Scaffold(
        appBar:AppBar(title:const Text('WebDAV 云端备份'),
          leading:BackButton(onPressed:path.isNotEmpty ? up : () => Navigator.pop(context)),
          actions:[
            IconButton(tooltip:'添加服务器',autofocus:server == null,onPressed:loading ? null : () => edit(),icon:const Icon(Icons.add)),
            IconButton(tooltip:'使用帮助',onPressed:() => showDialog<void>(context:context,builder:(ctx) => AlertDialog(
              title:const Text('连接与备份'),scrollable:true,
              content:const Text('使用云盘提供的 WebDAV 目录和应用专用密码，优先选择 HTTPS。可先测试连接，再手动查看目录。自动备份只上传，恢复始终先预览。本机保存的密码和互动正文不包含在备份中。'),
              actions:[TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('知道了'))],
            )),icon:const Icon(Icons.help_outline)),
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
                  TextButton(onPressed:loading ? null : removeProfile,child:const Text('移除配置')),
                ]),
                if (server != null && configured) ...[
                  if (server.base.scheme == 'http')
                    Text('此服务器使用明文 HTTP，网络中的其他人可能读取登录信息和备份。',
                      style:TextStyle(color:Theme.of(context).colorScheme.error)),
                  FilledButton.icon(onPressed:loading ? null : () => upload(false),
                    icon:const Icon(Icons.cloud_upload_outlined),label:const Text('上传当前资料')),
                  ListTile(title:const AstraText('自动备份'),leading:const Icon(Icons.schedule),
                    subtitle:Text((backups.active ? '每 ' + backups.hours.toString() + ' 小时' : '未开启') +
                      (last == null ? '' : ' · 最近成功 ' + last.toString().substring(0,16))),
                    trailing:const Icon(Icons.chevron_right),onTap:loading ? null : policy),
                  const Divider(),
                  ListTile(contentPadding:EdgeInsets.zero,title:Text(location,maxLines:2,overflow:TextOverflow.ellipsis),
                    leading:path.isEmpty ? const Icon(Icons.folder_open) : IconButton(
                      tooltip:'上一级',onPressed:loading ? null : up,icon:const Icon(Icons.arrow_upward)),
                    trailing:IconButton(tooltip:'刷新目录',onPressed:loading ? null : () => refresh(),icon:const Icon(Icons.refresh))),
                  Wrap(spacing:6,children:[
                    if (!loaded) TextButton(onPressed:loading ? null : () => refresh(),child:const Text('浏览目录')),
                    TextButton(onPressed:loading ? null : () => upload(true),child:const Text('仅上传关注')),
                    TextButton(onPressed:loading ? null : create,child:const Text('新建目录')),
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
              return ListTile(
                leading:Icon(entry.folder ? Icons.folder_outlined : Icons.description_outlined),
                title:Text(entry.name,maxLines:2,overflow:TextOverflow.ellipsis),
                subtitle:Text([if (entry.modified != null) entry.modified.toString().substring(0,16),
                  if (!entry.folder) size(entry.size)].join(' · ')),
                onTap:loading ? null : use,
                trailing:entry.folder ? const Icon(Icons.chevron_right) : IconButton(
                  tooltip:'备份操作',onPressed:loading ? null : use,icon:const Icon(Icons.more_horiz)),
              );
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
          title:const Text('替换本机登录信息？'),
          content:Text('将保存这次填写的用户名和密码。' + (creds.empty ? '当前为空，将按匿名连接保存。' : '')),
          actions:[
            TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('返回')),
            FilledButton(onPressed:() => Navigator.pop(ctx,true),child:const AstraText('替换')),
          ]));
        if (!mounted || replace != true) return;
      }
      await widget.profiles.save(endpoint,creds);
      if (mounted) Navigator.pop(context,true);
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
  const _BackupOptions(this.backups,this.server);
  final DavBackups backups;
  final DavEndpoint server;
  @override
  State<_BackupOptions> createState() => _BackupOptionsState();
}
class _BackupOptionsState extends State<_BackupOptions> {
  late bool enabled = widget.backups.active, follows = widget.backups.follows;
  late String interval = widget.backups.hours.toString(),keep = widget.backups.keep.toString();
  late String path = widget.backups.directory;
  String? error;

  void apply() {
    final h = int.tryParse(interval),copies = int.tryParse(keep);
    if (h == null || h < 1 || h > 168 || copies == null || copies < 1 || copies > 100) {
      setState(() => error = '间隔需为 1 至 168 小时，保留 1 至 100 份');
      return;
    }
    try {
      if (widget.backups.profiles.selected?.id != widget.server.id) {
        setState(() => error = '当前服务器已变更，请重新打开设置');
        return;
      }
      widget.backups.change(directory:path,enable:enabled,hours:h,keep:copies,follows:follows);
      Navigator.pop(context);
    } catch (e) {
      setState(() => error = _cloudError(e));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title:const AstraText('自动备份'),scrollable:true,
    content:SizedBox(width:460,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      SwitchListTile(autofocus:true,contentPadding:EdgeInsets.zero,title:Text(widget.server.label),
        subtitle:const Text('应用在前台时按间隔上传，启动或返回前台时检查到期任务'),
        value:enabled,onChanged:(v) => setState(() => enabled = v)),
      TextFormField(initialValue:path,decoration:const InputDecoration(labelText:'相对目录'),
        onChanged:(v) => path = v),
      TextFormField(initialValue:interval,keyboardType:TextInputType.number,
        decoration:const InputDecoration(labelText:'间隔（小时）'),onChanged:(v) => interval = v),
      TextFormField(initialValue:keep,keyboardType:TextInputType.number,
        decoration:const InputDecoration(labelText:'保留份数'),onChanged:(v) => keep = v),
      SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('仅备份关注和分区'),
        value:follows,onChanged:(v) => setState(() => follows = v)),
      const Text('备份排除登录信息和本地互动正文。仅清理本机在此目录创建的同类自动备份，无法确认文件版本时保留副本。'),
      if (error != null) Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ])),
    actions:[
      TextButton(onPressed:() => Navigator.pop(context),child:const AstraText('取消')),
      FilledButton(onPressed:apply,child:const AstraText('应用')),
    ],
  );
}
