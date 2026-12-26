part of '../astra_presentation.dart';

/// Only recognized in-app page names are accepted. Do not interpret route
/// arguments as account data, server addresses or pending playback actions.
extension _ProfileRoutes on _ClientState {
  Route<dynamic>? _clientRoute(RouteSettings settings) {
    final path=settings.name;
    if (path==null || _pendingWelcome) return null;
    // Only a bounded text query can prefill search. Never forward a
    // RouteSettings object carrying callbacks, a URI or a player command.
    final raw=settings.arguments;
    final query=raw is String && raw.length<=16384 &&
        !RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]').hasMatch(raw)
        ?raw.trim():'';
    if (path=='/search') {
      // Build lazily: two pushes before the first frame must not both
      // attach the same GlobalKey to their query field.
      late final finder=_LiveFinder(s,open,initialKeyword:query,
          initialSite:raw is _DirectorySearch?raw.site:'',
          key:_remoteQuery.currentState==null?_remoteQuery:null);
      return MaterialPageRoute<void>(settings:RouteSettings(name:path),builder:(_)=>finder);
    }
    if (path=='/follow_batch') return _batchDestination(s);
    if (path=='/watch_journal' && raw!=null) {
      // A malformed room request must never silently expose the global
      // journal, particularly its clear-all action.
      if (raw is! Room || !_canReadRoomJournal(store,raw)) return null;
      final page=_historyDestination(journal:true,room:raw);
      return MaterialPageRoute<void>(settings:RouteSettings(name:path),builder:(_)=>page);
    }
    // A standalone catalogue owns its filters and stays underneath the
    // player. The in-room picker instead returns a typed Room to its caller.
    if (path=='/replay_archives' || path=='/douyu_vod' || path=='/huya_archives') {
      final initial=switch(path) {
        '/douyu_vod'=>'douyu',
        '/huya_archives'=>'huya',
        _=>null,
      };
      return MaterialPageRoute<void>(settings:RouteSettings(name:path),
          builder:(page)=>_Archives(s,initialSite:initial,
              initialQuery:initial==null?null:query,onPlay:(room) async {
            if (!mounted || !page.mounted || ModalRoute.isCurrentOf(page)!=true) return;
            await open(room);
          }));
    }
    return _pageRoute(path);
  }

  // Keep detail pages in the settings pane on wide screens. Their
  // destination factory is shared with the top-level route table.
  Route<void>? _pageRoute(String path) {
    Widget? target=s.accountPage?.call(path);
    if (s.recorder.owner && const {'/remote_sync','/web_dav_page','/iptv',
        '/playback_remote','/screen_mirror'}.contains(path)) {
      target=s.dataPage?.call(path);
    }
    target??=switch(path) {
      '/video_catalog'=>_PopularVideos(s,_openRoom),
      '/shield'=>_Shield(s),
      '/logs'=>_Reports(s,false),
      '/local_interaction'=>Scaffold(body:SafeArea(child:_LocalTools(s,LocalInteraction(store),null,null))),
      '/version_page'=>_Versions(s,null),
      '/version_history'=>_ReleaseHistory(s),
      '/about'=>_aboutPage(s),
      '/record_settings' when s.recorder.owner=>_recordOptionsPage(s),
      '/backup' when s.recorder.owner=>_backupPage(s),
      '/record_mannager' || '/recorder' when s.recorder.owner=>_recordingsDestination(),
      '/history' || '/watch_journal'=>_historyDestination(journal:path=='/watch_journal'),
      '/settings' || '/danmaku_settings'=>_settingsDestination(chat:path=='/danmaku_settings'),
      '/mine' || '/sign_in' || '/user_manage'=>_MigrationPage(s,path,_refreshProfile),
      '/settingTags' when store is TagLibrary=>_TagManager(s,work),
      '/hot_areas'=>_platformOrderPage(s),
      '/tool_box'=>_LinkToolbox(this),
      _=>null,
    };
    final page=target;
    if (page==null) return null;
    return MaterialPageRoute<void>(settings:RouteSettings(name:path),builder:(_)=>page);
  }

  Widget _settingsDestination({required bool chat})=>Builder(builder:(ctx) {
    // The main page also owns the preference callbacks used here.
    // Rebuild this route on their updates without rebuilding the navigator.
    ctx.dependOnInheritedWidgetOfExactType<_PreferenceScope>();
    if (tv) return _TvSettings(s,work,_exitTimer,(c)=>_pickTheme(c),
        _followSettings,_refreshProfile,showChat:chat);
    return _SettingsWorkspace(sections:_settingsSections,find:_findSettings,
        start:chat?_SettingsArea.chat:null,stacked:true,exit:()=>Navigator.pop(ctx));
  });

  void _refreshProfile() {
    if (mounted) _updateView(() {
      _loadInterface();
      background=s.wallpapers.current();
    });
  }

  void _discoverFrom(BuildContext page) {
    if (!mounted || !page.mounted || ModalRoute.isCurrentOf(page)!=true) return;
    Navigator.pop(page);
    select(1);
  }

  Widget _historyDestination({required bool journal,Room? room})=>Builder(builder:(page)=>Scaffold(
    body:SafeArea(child:_WatchHistory(s,open,()=>Navigator.pop(page),
        ()=>_discoverFrom(page),journal:journal,journalRoom:room))));

  Widget _recordingsDestination()=>Builder(builder:(page)=>Scaffold(
    appBar:AppBar(title:const AstraText('录制中心'),actions:[
      IconButton(tooltip:ClientWords.of(page,'打开本地视频'),icon:const Icon(Icons.folder_open),onPressed:()=>pick(page)),
      IconButton(tooltip:ClientWords.of(page,'录制设置'),icon:const Icon(AstraIcons.prefs),
          onPressed:()=>_recordSettings(page,s)),
    ]),
    body:SafeArea(child:_Records(s,open,()=>_discoverFrom(page)))));

  Future<void> _migration(BuildContext context,{bool signIn=false}) async {
    await Navigator.of(context,rootNavigator:true).pushNamed<void>(signIn?'/sign_in':'/mine');
    if (mounted) _updateView((){});
  }
}

class _MigrationPage extends StatefulWidget {
  const _MigrationPage(this.services,this.path,this.updated);
  final Services services;
  final String path;
  final VoidCallback updated;
  @override State<_MigrationPage> createState()=>_MigrationPageState();
}

class _MigrationPageState extends State<_MigrationPage> {
  Services get s=>widget.services;
  bool busy=false;
  bool get tv=>s.televisionLayout;
  Future<void> _open(int id) async {
    if (busy) return;
    if (id>=0 && !s.recorder.owner) { notice(context,ClientWords.of(context,'请在主窗口管理备份与同步'));return; }
    setState(()=>busy=true);
    try {
      switch(id) {
        case -2: await Navigator.of(context,rootNavigator:true).pushNamed<void>('/user_manage');
        case -1: await s.manageAccounts(context);
        case 9:
          if (tv) { await _tvTransfer(context,s); }
          else { await s.transfer(context); }
        default: await s.transferItem(context,id);
      }
      if (mounted && id>=0) widget.updated();
    } catch (_) {
      if (mounted) notice(context,ClientWords.of(context,'操作未完成，请检查所选来源'));
    } finally {
      if (mounted) setState(()=>busy=false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final migrating=widget.path=='/user_manage';
    final signin=widget.path=='/sign_in';
    final colors=Theme.of(context).colorScheme;
    String label(String source)=>ClientWords.of(context,source);
    final title=label(migrating?'旧版数据迁移':signin?'账号与同步':'我的数据');
    final items=[
      if (signin) (-1,'平台账号','单独管理各直播平台的登录状态',Icons.manage_accounts_outlined),
      if (migrating) ...[
        (0,'从备份文件恢复','选择 TXT、JSON、gzip 或加密备份，核对数量后合并',Icons.file_open_outlined),
        (1,'读取旧版数据库或 Hive 文件','支持 3.x 设置文件、独立电视库和旧版 SQLite 副本',Icons.storage_outlined),
        if (s.desktop!=null)
          (8,'选择旧版资料目录','从安装目录或资料目录中选择要预览的文件。',Icons.folder_open_outlined),
      ] else ...[
        (9,'备份与恢复','先备份本机资料，再恢复旧版数据',Icons.folder_open_outlined),
        (-2,'旧版数据迁移','支持 3.x 设置文件、独立电视库和旧版 SQLite 副本',Icons.move_to_inbox_outlined),
      ],
      (5,'WebDAV 云端备份','连接自己的服务器，按需上传或恢复',Icons.cloud_outlined),
      (6,'局域网设备同步','两台设备在线时连接并确认传输内容',Icons.devices_outlined),
      if (!signin) (-1,'平台账号','管理各平台登录状态，与本机数据分开保存',Icons.manage_accounts_outlined),
    ];
    final body=ListView(padding:const EdgeInsets.symmetric(horizontal:16,vertical:14),children:[
      DecoratedBox(decoration:BoxDecoration(color:colors.surfaceContainer,
          borderRadius:BorderRadius.circular(18)),child:Padding(padding:const EdgeInsets.all(18),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          AstraText('旧版云账号已停用',style:Theme.of(context).textTheme.titleLarge),
          const SizedBox(height:8),
          AstraText('本机保留 {follows} 个关注和 {records} 条观看记录。浏览直播无需登录旧版云账号。',
            args:{'follows':s.library.favoriteCount,'records':s.library.recentRoomCount}),
          const SizedBox(height:10),
          const AstraText('如果旧设备还在，请在旧客户端导出备份，再到这里选择文件。已有 WebDAV 备份时可从原目录恢复。'),
          if (migrating) ...[
            const SizedBox(height:10),
            const AstraText('建议先合并，已有记录会保留。平台账号需在本机重新登录。'),
          ],
        ]))),
      if (busy) const LinearProgressIndicator(),
      const SizedBox(height:12),
      for (final (id,name,description,icon) in items)
        if (tv) _TvRow(name,()=>_open(id),icon:icon,enabled:!busy,value:label(description),
          translate:true,wrapTitle:true,
          autofocus:id==items.first.$1,firstInPane:id==items.first.$1)
        else ListTile(leading:Icon(icon),title:AstraText(name),subtitle:AstraText(description),
          enabled:!busy,trailing:const Icon(Icons.chevron_right),onTap:()=>_open(id)),
    ]);
    return tv?_TvLayout(title,body):Scaffold(appBar:AppBar(title:Text(title)),body:SafeArea(
      child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:720),child:body))));
  }
}
