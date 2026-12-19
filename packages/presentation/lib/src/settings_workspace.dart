part of '../astra_presentation.dart';

const transferOptions=[
  '导入 JSON 或 gzip 备份',
  '读取旧版数据库或 Hive 文件',
  '导出平台关注（排除本地视频与直链）',
  '创建本地备份（JSON）',
  '创建压缩备份（gzip）',
  'WebDAV 云端备份',
  '局域网设备同步',
  '本机备份管理',
];

String _siteTitle(Services services,Object selected) =>
    services.catalog.all.where((site)=>site.id==selected).firstOrNull?.title??'自动选择';

enum _SettingsArea {
  appearance('外观与主题',Icons.palette_outlined),
  navigation('导航与布局',Icons.dashboard_outlined),
  playback('播放与解码',Icons.play_circle_outline),
  chat('弹幕设置',AstraIcons.danActive),
  capture('录制与通知',AstraIcons.rec),
  accounts('账号与隐私',Icons.manage_accounts_outlined),
  platforms('平台与刷新',Icons.public),
  television('IPTV 直播源',Icons.live_tv),
  backup('备份与同步',Icons.cloud_outlined),
  remote('遥控与投屏',Icons.settings_remote_outlined),
  general('通用与网络',Icons.desktop_windows_outlined),
  about('关于与更新',Icons.info_outline);
  const _SettingsArea(this.title,this.icon);
  final String title;
  final IconData icon;
}

typedef _PaneSettings=Map<_SettingsArea,List<Widget>> Function(BuildContext);

/// A single navigator owns detail routes at every breakpoint. Width affects
/// the space given to each column, never the identity of the content route.
class _SettingsWorkspace extends StatefulWidget {
  const _SettingsWorkspace({super.key,required this.sections,required this.find,required this.exit,
      this.start,this.stacked=false});
  final _SettingsArea? start;
  final bool stacked;
  final _PaneSettings sections;
  final VoidCallback exit;
  final List<_SettingHit> Function(BuildContext,String) find;
  @override
  State<_SettingsWorkspace> createState()=>_SettingsWorkspaceState();
}

class _SettingsWorkspaceState extends State<_SettingsWorkspace> {
  final pane=GlobalKey<NavigatorState>();
  final field=TextEditingController();
  final searchKey=GlobalKey();
  final input=FocusNode();
  final side=ScrollController();
  late bool detail=widget.start!=null;
  bool wide=false;
  String query='';
  late _SettingsArea area=widget.start??_SettingsArea.appearance;

  @override
  void dispose(){
    side.dispose();
    field.dispose();
    input.dispose();
    super.dispose();
  }
  void back() {
    final stack=pane.currentState;
    if (stack!=null && stack.canPop()) {
      unawaited(stack.maybePop());
    } else if (field.text.isNotEmpty) {
      field.clear();
      setState(()=>query='');
    } else if (detail && !wide && area!=widget.start) {
      setState(()=>detail=false);
    } else {
      widget.exit();
    }
  }

  void choose(_SettingsArea selected) {
    pane.currentState?.popUntil((route)=>route.isFirst);
    field.clear();
    input.unfocus();
    setState((){area=selected;query='';detail=true;});
  }
  void search(String value) {
    pane.currentState?.popUntil((route)=>route.isFirst);
    setState(()=>query=value.trim().toLowerCase());
  }

  Widget _searchBar() => Padding(padding:const EdgeInsets.fromLTRB(12,8,12,12),child:TextField(
    key:searchKey,focusNode:input,controller:field,onChanged:search,onSubmitted:(_)=>input.unfocus(),
    decoration:InputDecoration(hintText:ClientWords.of(context,'搜索设置'),prefixIcon:const Icon(AstraIcons.search),
      suffixIcon:query.isEmpty?null:IconButton(tooltip:ClientWords.of(context,'清空搜索'),icon:const Icon(Icons.close),
        onPressed:(){field.clear();search('');}),
      border:const OutlineInputBorder(borderRadius:BorderRadius.all(Radius.circular(14))),
      isDense:true)));

  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,box){
    final colors=Theme.of(context).colorScheme;
    final scale=MediaQuery.textScalerOf(context).scale(16)/16;
    wide=box.maxWidth>=math.max(720,690*scale);
    if (!wide && pane.currentState?.canPop()==true) detail=true;
    final left=wide || !detail && query.isEmpty;
    final right=wide || detail || query.isNotEmpty;
    final theme=Theme.of(context);
    final paneTheme=wide?theme.copyWith(appBarTheme:theme.appBarTheme.copyWith(
        centerTitle:false,titleSpacing:16,toolbarHeight:58,
        titleTextStyle:theme.textTheme.titleMedium?.copyWith(
            fontWeight:FontWeight.w700,color:colors.onSurface))):theme;
    final navWidth=wide?(box.maxWidth*.225).clamp(198.0,286.0).toDouble():box.maxWidth;

    final workspace=CallbackShortcuts(bindings:{
      const SingleActivator(LogicalKeyboardKey.escape,includeRepeats:false):back,
    },child:Scaffold(
      backgroundColor:colors.surface,
      body:SafeArea(child:Stack(fit:StackFit.expand,children:[
        Positioned(left:0,top:0,bottom:0,width:navWidth,
          child:ExcludeFocus(excluding:!left,child:Offstage(offstage:!left,child:ColoredBox(
            color:colors.surfaceContainerLow,child:Column(children:[
              SizedBox(height:58,child:Row(children:[
                BackButton(onPressed:widget.exit),
                Expanded(child:AstraText('设置',style:Theme.of(context).textTheme.titleLarge)),
              ])),
              if (wide) _searchBar(),
              if (!wide) ListTile(leading:const Icon(AstraIcons.search),title:const AstraText('搜索设置'),
                onTap:(){
                  setState(()=>detail=true);
                  WidgetsBinding.instance.addPostFrameCallback((_){if(mounted) input.requestFocus();});
                }),
              Expanded(child:ListView(controller:side,padding:const EdgeInsets.all(8),children:[
                for(final group in _SettingsArea.values)
                  Padding(padding:const EdgeInsets.symmetric(vertical:2),child:ListTile(
                    selected:wide && query.isEmpty && area==group,
                    selectedTileColor:colors.secondaryContainer,
                    selectedColor:colors.onSecondaryContainer,
                    shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12)),
                    leading:Icon(group.icon,size:21),minLeadingWidth:20,
                    title:AstraText(group.title,maxLines:2,overflow:TextOverflow.ellipsis),
                    trailing:wide?null:const Icon(Icons.chevron_right),
                    onTap:()=>choose(group))),
              ])),
            ]))))),
        Positioned.fill(left:wide?navWidth:0,child:ExcludeFocus(excluding:!right,child:Offstage(offstage:!right,
          child:_SettingsContent(owner:this,area:area,wide:wide,query:query,sections:widget.sections,
            child:Theme(data:paneTheme,child:Navigator(key:pane,onGenerateRoute:(_)=>MaterialPageRoute<void>(
                builder:(_)=>const _SettingsDetail()))))))),
      ])),
    ));
    if (!widget.stacked) return workspace;
    return PopScope<void>(canPop:false,onPopInvokedWithResult:(popped,_) {
      if (!popped && mounted) back();
    },child:workspace);
  });
}

class _SettingsContent extends InheritedWidget {
  const _SettingsContent({required super.child,required this.owner,required this.area,
    required this.wide,required this.query,required this.sections});
  final _SettingsWorkspaceState owner;
  final _SettingsArea area;
  final bool wide;
  final String query;
  final _PaneSettings sections;
  @override
  bool updateShouldNotify(_SettingsContent old)=>true;
}

class _SettingsDetail extends StatelessWidget {
  const _SettingsDetail({this.destination});
  final (_SettingsArea,String)? destination;
  String _label(BuildContext context,Widget row){
    if(row is KeyedSubtree) return _label(context,row.child);
    if(row is _SettingRange) {
      return [row.title,ClientWords.of(context,row.title),_alsoKnownAs(context,row.title)].join(' ').toLowerCase();
    }
    if (row is _LoginLaunchRow) return '开机自动启动 自启动 登录系统 登录启动 启动项 '+ClientWords.of(context,'开机自动启动').toLowerCase();
    if (row is _HomePagesEditor) {
      const terms=['首页菜单','排序','隐藏','拖动','关注','热门','分区','录制中心'];
      return [...terms,for (final term in terms) ClientWords.of(context,term)].join(' ').toLowerCase();
    }
    final (title,sub)=switch(row) {
      ListTile tile=>(tile.title,tile.subtitle),
      SwitchListTile tile=>(tile.title,tile.subtitle),
      _=>(null,null)
    };
    final words=<String>[];
    final key=row.key;
    if (key is ValueKey<String>) words.add(_alsoKnownAs(context,key.value));
    if (title is Text && title.data!=null) words.add(_alsoKnownAs(context,title.data!));
    for (final label in [title,sub]) {
      if (label is! Text || label.data==null) continue;
      final raw=label.data!;
      words.add(raw);
      if (label is AstraText) {
        words.add(ClientWords.of(context,raw,role:label.role,args:label.args));
        words.addAll(label.args.values.map((v)=>v.toString()));
      }
      if (raw=='语言') words.add('language '+ClientLanguage.values.map((e)=>e.title).join(' '));
    }
    return words.join(' ').toLowerCase();
  }

  @override
  Widget build(BuildContext context) {
    final scope=context.dependOnInheritedWidgetOfExactType<_SettingsContent>()!;
    final areas=scope.sections(context);
    final screen=destination?.$1??scope.area;
    final query=destination==null?scope.query:'';
    final palette=Theme.of(context).colorScheme;
    final groups=<_SettingsArea,List<Widget>>{};
    final hits=query.isEmpty?const <_SettingHit>[]:scope.owner.widget.find(context,query);
    final best=[for(final hit in hits) if(hit.score<=1) hit.row];
    final parts=query.split(RegExp(r'\s+')).map(_searchKey).where((v)=>v.isNotEmpty).toSet();
    for (final g in _SettingsArea.values) {
      if (query.isEmpty && screen!=g) continue;
      final rows=areas[g]??const [];
      final areaWords=_searchKey(g.title+' '+ClientWords.of(context,g.title));
      final visible=query.isEmpty || (parts.isNotEmpty && parts.every(areaWords.contains))
          ? rows : rows.where((row){
              final text=_searchKey(_label(context,row));
              return parts.isNotEmpty && parts.every((part)=>text.contains(part) || areaWords.contains(part));
            }).toList();
      final related=[
        for(int score=2;score<=4;score++)
          for(final hit in hits) if(hit.area==g && hit.score==score) hit.row,
        ...visible,
      ];
      if(related.isNotEmpty) groups[g]=related;
    }
    return Scaffold(appBar:AppBar(automaticallyImplyLeading:false,
      leading:scope.wide && destination==null?null:BackButton(onPressed:scope.owner.back),
      title:AstraText(query.isEmpty?screen.title:'搜索结果',maxLines:1,overflow:TextOverflow.ellipsis)),
      body:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if (!scope.wide && destination==null) scope.owner._searchBar(),
        Expanded(child:ListView(
          key:query.isEmpty?PageStorageKey(screen.name):ValueKey('search.'+query),
          padding:const EdgeInsets.fromLTRB(14,8,14,30),children:[
            if(best.isNotEmpty) Center(child:ConstrainedBox(
                constraints:const BoxConstraints(maxWidth:760),
                child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  Padding(padding:const EdgeInsets.fromLTRB(8,4,8,8),
                      child:Text(ClientWords.of(context,'精确匹配')+' · '+best.length.toString(),style:TextStyle(color:palette.primary))),
                  Material(color:palette.surfaceContainerLow,borderRadius:BorderRadius.circular(16),
                      clipBehavior:Clip.antiAlias,child:Column(children:best)),
                ]))),
            if (groups.isEmpty && best.isEmpty) const Padding(padding:EdgeInsets.all(24),child:AstraText('没有找到相关设置')),
            for (final pair in groups.entries)
              Align(alignment:Alignment.topCenter,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
                child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  if (query.isNotEmpty) Padding(padding:const EdgeInsets.fromLTRB(8,18,8,8),
                    child:AstraText(pair.key.title,style:TextStyle(color:palette.primary,fontWeight:FontWeight.w600))),
                  Material(color:palette.surfaceContainerLow,
                    borderRadius:BorderRadius.circular(16),clipBehavior:Clip.antiAlias,child:Column(
                      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                        for(final row in pair.value.indexed) ...[
                          if (row.$1!=0) Divider(indent:54,height:1,color:palette.outlineVariant),
                          if(destination!=null && row.$2.key==ValueKey(destination!.$2))
                            _SettingTarget(key:ValueKey('highlight.'+destination!.$2),child:row.$2)
                          else row.$2,
                        ]
                      ])),
                ]))),
          ])),
      ]));
  }
}

String _currentLanguage(BuildContext context,Library store) {
  final choice=ClientLanguage.selected(store.preference('language'));
  if (choice!=null) return choice.title;
  final device=ClientLanguage.resolve(null,ui.PlatformDispatcher.instance.locales);
  return ClientWords.of(context,'跟随系统')+' · '+device.title;
}

Future<bool> _chooseLanguage(BuildContext context,Library store,bool tv) async {
  final choice=ClientLanguage.selected(store.preference('language'));
  final languages=<ClientLanguage?>[null,...ClientLanguage.values];
  final items=[for (final entry in languages)
    (entry==choice?'✓  ':'')+(entry?.title??ClientWords.of(context,'跟随系统'))];
  final picked=await _systemChoice(context,tv,ClientWords.of(context,'语言'),items);
  if (!context.mounted || picked==null || languages[picked]==choice) return false;
  try {
    store.setPreference('language',languages[picked]?.title??'system');
    return true;
  } catch (_) {
    notice(context,ClientWords.of(context,'保存失败'));
    return false;
  }
}
