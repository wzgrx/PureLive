part of '../astra_presentation.dart';

/// Slot numbers identify existing page controllers, independent of their
/// position in the visible rail. Persisted values are stable pane names.
enum _TvMode {
  live('直播'),video('视频'),music('音乐');
  const _TvMode(this.title);
  final String title;
  static _TvMode read(Library store) {
    final value=store.preference('tvPlaybackMode');
    return values.where((item)=>item.name==value).firstOrNull??live;
  }
}

enum _TvPane {
  follows(0,'favorites','关注',Icons.favorite_border),
  popular(1,'popular','热门',Icons.local_fire_department_outlined),
  areas(2,'areas','分区',Icons.grid_view),
  followed(12,'followedAreas','已关注分区',Icons.bookmark_border),
  link(10,'link','链接播放',Icons.link,page:false),
  search(4,'search','搜索',Icons.search,page:false),
  history(5,'history','历史',Icons.history),
  iptv(9,'iptv','网络电视',Icons.live_tv),
  wall(7,'multiview','多画面',Icons.view_quilt_outlined,page:false),
  record(3,'record','录制中心',Icons.album_outlined),
  replay(8,'replay','直播回放',Icons.video_library_outlined,page:false),
  videos(11,'videos','热门视频',Icons.movie_outlined,page:false),
  videoSearch(13,'videoSearch','搜索视频',Icons.search),
  videoMine(14,'videoMine','我的视频',Icons.person_outline),
  videoHome(15,'videoHome','视频首页',Icons.home_outlined),
  videoAreas(16,'videoAreas','视频分区',Icons.category_outlined),
  videoCinema(17,'videoCinema','影视',Icons.movie_filter_outlined),
  musicNow(18,'musicNow','正在播放',Icons.queue_music),
  musicSearch(19,'musicSearch','音乐搜索',Icons.search),
  musicPlaylists(20,'musicPlaylists','我的歌单',Icons.library_music_outlined),
  musicDiscover(21,'musicDiscover','发现音乐',Icons.explore_outlined),
  musicMine(22,'musicMine','我的音乐',Icons.person_outline),
  mode(23,'mode','切换模式',Icons.swap_horiz,page:false),
  settings(6,'settings','设置',Icons.settings,page:false);

  const _TvPane(this.id,this.key,this.title,this.icon,{this.page=true});
  final int id;
  final String key,title;
  final IconData icon;
  final bool page;
  _TvMode get section=>id<13?_TvMode.live:id<18?_TvMode.video:_TvMode.music;
}

const _tvGlyphs=<String,(String,IconData)>{
  'heart':('爱心',Icons.favorite_border),'star':('星标',Icons.star_outline),
  'fire':('热门',Icons.local_fire_department_outlined),'shapes':('分类',Icons.category_outlined),
  'apps':('应用',Icons.apps),'compass':('发现',Icons.explore_outlined),
  'history':('历史',Icons.history),'time':('时间',Icons.schedule),
  'search':('搜索',Icons.search),'tv':('电视',Icons.tv),
  'live':('直播',Icons.live_tv),'link':('链接',Icons.link),
  'film':('电影',Icons.movie_outlined),'music':('音乐',Icons.music_note),
  'image':('图片',Icons.image_outlined),'home':('首页',Icons.home_outlined),
  'bookmark':('书签',Icons.bookmark_border),'game':('游戏',Icons.sports_esports_outlined),
  'user':('个人',Icons.person_outline),'folder':('文件',Icons.folder_open),
  'rocket':('火箭',Icons.rocket_launch_outlined),'leaf':('树叶',Icons.eco_outlined),
  'sun':('太阳',Icons.wb_sunny_outlined),'moon':('月亮',Icons.dark_mode_outlined),
};

class _TvRailPlan {
  _TvRailPlan(this.store,{_TvMode? group}) : mode=group??_TvMode.read(store) {
    final byName={for(final pane in entries) pane.key:pane};
    for(final key in _read('tvMenuOrder')) {
      final pane=byName.remove(key);
      if (pane!=null) order.add(pane);
    }
    order.addAll(byName.values);
    final blocked=_read('tvMenuHidden').toSet();
    hidden.addAll(order.where((e)=>blocked.contains(e.key)));
    if (!order.any((e)=>e.page && !hidden.contains(e))) {
      hidden.remove(order.firstWhere((e)=>e.page));
    }
    for(final value in _read('tvMenuIcons')) {
      final pair=value.split(':');
      if (pair.length==2 && _tvGlyphs.containsKey(pair.last)) {
        icons.putIfAbsent(pair.first,()=>pair.last);
      }
    }
  }

  final Library store;
  final _TvMode mode;
  final order=<_TvPane>[];
  final hidden=<_TvPane>{};
  final icons=<String,String>{};
  Iterable<_TvPane> get entries {
    final wall=store.preference('enableMultiView')!=false;
    return _TvPane.values.where((e)=>e.section==mode && e!=_TvPane.settings &&
        e!=_TvPane.mode && (e!=_TvPane.wall || wall));
  }
  List<_TvPane> get shown=>[_TvPane.mode,...order.where((e)=>!hidden.contains(e)),_TvPane.settings];
  int get home {
    final target=switch(mode) {
      _TvMode.music=>_TvPane.musicMine,_TvMode.video=>_TvPane.videoHome,_TvMode.live=>_TvPane.follows,
    };
    return shown.contains(target)?target.id:shown.firstWhere((e)=>e.page).id;
  }
  IconData icon(_TvPane pane)=>_tvGlyphs[icons[pane.key]]?.$2??pane.icon;
  List<String> _read(String key) {
    final list=store.preference(key);
    return list is List ? list.whereType<String>().take(256).toList() : const [];
  }

  void save() {
    // Preserve entries from other modes when editing a single rail.
    final names={for(final pane in order) pane.key};
    final patch=<String,Object>{
      'tvMenuOrder':[for(final item in order) item.key,
        ..._read('tvMenuOrder').where((name)=>!names.contains(name))],
      'tvMenuHidden':[for(final item in hidden) item.key,
        ..._read('tvMenuHidden').where((name)=>!names.contains(name))],
      'tvMenuIcons':[for(final e in icons.entries) e.key+':'+e.value],
    };
    final db=store;
    if (db is PreferenceBatch) {
      (db as PreferenceBatch).setPreferences(patch);
    } else {
      patch.forEach(db.setPreference);
    }
  }
}

class _TvRailEditor extends StatefulWidget {
  const _TvRailEditor(this.s,this.changed);
  final Services s;
  final VoidCallback changed;
  @override
  State<_TvRailEditor> createState()=>_TvRailEditorState();
}

class _TvRailEditorState extends State<_TvRailEditor> {
  late _TvRailPlan model=_TvRailPlan(widget.s.library);
  final focus={for (final row in _TvPane.values) row:FocusNode(debugLabel:row.title)};
  bool choosing=false;
  @override
  void dispose() {
    for (final item in focus.values) { item.dispose(); }
    super.dispose();
  }

  void commit(_TvPane? pane) {
    try {
      model.save();
      widget.changed();
    } catch (_) {
      model=_TvRailPlan(widget.s.library);
      notice(context,'菜单设置保存失败');
    }
    setState((){});
    if (pane!=null) WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final node=focus[pane]!;
      node.requestFocus();
      if (node.context case final ctx?) Scrollable.ensureVisible(ctx,alignment:.5);
    });
  }

  void toggle(_TvPane pane) {
    if (!model.hidden.remove(pane)) {
      if (pane.page && model.shown.where((e)=>e.page).length==1) {
        notice(context,'请至少保留一个内容页');
        return;
      }
      model.hidden.add(pane);
    }
    commit(pane);
  }

  Future<void> edit(_TvPane pane) async {
    if (choosing) return;
    choosing=true;
    try {
      final at=model.order.indexOf(pane);
      final choices=[
        if (at>0) '上移',if (at+1<model.order.length) '下移',
        if (at>1) '移至顶部','更换图标',if (model.icons.containsKey(pane.key)) '恢复图标',
      ];
      final picked=await _systemChoice(context,true,ClientWords.of(context,pane.title,role:'nav'),choices);
      if (!mounted || picked==null) return;
      switch(choices[picked]) {
        case '上移': model.order.insert(at-1,model.order.removeAt(at));
        case '下移': model.order.insert(at+1,model.order.removeAt(at));
        case '移至顶部': model.order.insert(0,model.order.removeAt(at));
        case '恢复图标': model.icons.remove(pane.key);
        case '更换图标':
          if (!await pickIcon(pane)) return;
      }
      commit(pane);
    } finally {choosing=false;}
  }

  Future<bool> pickIcon(_TvPane pane) async {
    final current=model.icons[pane.key]??'';
    final label=ClientWords.of(context,pane.title,role:'nav');
    final result=await showDialog<String>(context:context,builder:(ctx)=>Dialog(
      backgroundColor:_tvPanel,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520,maxHeight:540),
        child:SingleChildScrollView(padding:const EdgeInsets.all(18),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
            Padding(padding:const EdgeInsets.only(bottom:12),child:Text(label+' · 选择图标',
              style:Theme.of(ctx).textTheme.titleLarge?.copyWith(color:_tvInk))),
            for (final item in <String,(String,IconData)>{'':('默认图标',pane.icon),..._tvGlyphs}.entries)
              _TvRow(ClientWords.of(ctx,item.value.$1),()=>Navigator.pop(ctx,item.key),
                leading:Icon(item.value.$2,color:_tvInk),selected:item.key==current,
                autofocus:item.key==current,value:item.key==current?'✓':null),
          ])))));
    if (!mounted || result==null || result==current) return false;
    if (result.isEmpty) {model.icons.remove(pane.key);} else {model.icons[pane.key]=result;}
    return true;
  }

  Future<void> iconList() async {
    await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>StatefulBuilder(
      builder:(ctx,update)=>_systemPanel(ctx,true,'导航图标 · '+ClientWords.of(ctx,model.mode.title,role:'nav'),[
        for (final pane in model.order)
          _TvRow(ClientWords.of(ctx,pane.title,role:'nav'),() async {
            if (choosing) return;
            choosing=true;
            try {
              if (await pickIcon(pane) && mounted) {
                commit(null);
                if (ctx.mounted) update((){});
              }
            } finally {choosing=false;}
          },autofocus:pane==model.order.first,icon:model.icon(pane),
            value:ClientWords.of(ctx,_tvGlyphs[model.icons[pane.key]]?.$1??'默认图标')),
      ]))));
  }

  Future<void> reset() async {
    final i=await _systemChoice(context,true,'重置显示、图标和顺序？',['取消','恢复默认']);
    if (!mounted || i!=1) return;
    model.hidden.clear();
    model.order..clear()..addAll(model.entries);
    for (final e in model.order) { model.icons.remove(e.key); }
    commit(model.order.first);
  }

  @override
  Widget build(BuildContext context)=>_systemPanel(context,true,'导航显示',[
    _TvRow('编辑内容模式',() async {
      final choice=await _systemChoice(context,true,'编辑哪一组菜单？',[for(final mode in _TvMode.values) mode.title]);
      if (mounted && choice!=null) setState(()=>model=_TvRailPlan(widget.s.library,group:_TvMode.values[choice]));
    },value:model.mode.title,icon:Icons.swap_horiz),
    _TvRow('导航图标',iconList,icon:Icons.grid_view_outlined),
    const Padding(padding:EdgeInsets.all(10),child:Text('确认显示或隐藏，按向右键、菜单键或长按调整顺序和图标。')),
    for (final pane in model.order)
      Focus(key:ValueKey(pane),canRequestFocus:false,skipTraversal:true,onKeyEvent:(_,event) {
        if (event is KeyUpEvent || !const {LogicalKeyboardKey.arrowRight,LogicalKeyboardKey.contextMenu}
            .contains(event.logicalKey)) return KeyEventResult.ignored;
        if (event is KeyDownEvent) unawaited(edit(pane));
        return KeyEventResult.handled;
      },child:_TvRow(ClientWords.of(context,pane.title,role:'nav'),()=>toggle(pane),focus:focus[pane],held:()=>edit(pane),
          autofocus:model.order.first==pane,icon:model.icon(pane),toggled:!model.hidden.contains(pane))),
    _TvRow('恢复默认菜单',reset,icon:Icons.restart_alt),
  ]);
}
