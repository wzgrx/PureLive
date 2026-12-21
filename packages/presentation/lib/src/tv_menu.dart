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
  follows(0,'favorites','关注',AstraIcons.heart),
  popular(1,'popular','热门',AstraIcons.hot),
  areas(2,'areas','分区',AstraIcons.area),
  followed(12,'followedAreas','已关注分区',Icons.bookmark_border),
  link(10,'link','链接播放',Icons.link,page:false),
  search(4,'search','搜索',AstraIcons.search,page:false),
  history(5,'history','历史',AstraIcons.recent),
  iptv(9,'iptv','网络电视',Icons.live_tv),
  wall(7,'multiview','多画面',AstraIcons.grid,page:false),
  record(3,'record','录制中心',AstraIcons.record),
  replay(8,'replay','直播回放',Icons.video_library_outlined,page:false),
  videos(11,'videos','热门视频',Icons.movie_outlined,page:false),
  videoSearch(13,'videoSearch','搜索视频',AstraIcons.search),
  videoMine(14,'videoMine','我的视频',Icons.person_outline),
  videoHome(15,'videoHome','视频首页',Icons.home_outlined),
  videoAreas(16,'videoAreas','视频分区',Icons.category_outlined),
  videoCinema(17,'videoCinema','影视',Icons.movie_filter_outlined),
  musicNow(18,'musicNow','正在播放',Icons.queue_music),
  musicSearch(19,'musicSearch','音乐搜索',AstraIcons.search),
  musicPlaylists(20,'musicPlaylists','我的歌单',Icons.library_music_outlined),
  musicDiscover(21,'musicDiscover','发现音乐',Icons.explore_outlined),
  musicMine(22,'musicMine','我的音乐',Icons.person_outline),
  mode(23,'mode','切换模式',Icons.swap_horiz,page:false),
  settings(6,'settings','设置',AstraIcons.prefs,page:false);

  const _TvPane(this.id,this.key,this.title,this.icon,{this.page=true});
  final int id;
  final String key,title;
  final IconData icon;
  final bool page;
  _TvMode get section=>id<13?_TvMode.live:id<18?_TvMode.video:_TvMode.music;
}

const _tvGlyphs=<String,(String,IconData)>{
  'heart':('爱心',AstraIcons.heart),'star':('星标',Icons.star_outline),
  'fire':('热门',AstraIcons.hot),'shapes':('分类',AstraIcons.area),
  'apps':('应用',Icons.apps),'compass':('发现',Icons.explore_outlined),
  'history':('历史',AstraIcons.recent),'time':('时间',Icons.schedule),
  'search':('搜索',AstraIcons.search),'tv':('电视',Icons.tv),
  'live':('直播',Icons.live_tv),'link':('链接',Icons.link),
  'film':('电影',Icons.movie_outlined),'music':('音乐',Icons.music_note),
  'image':('图片',Icons.image_outlined),'home':('首页',Icons.home_outlined),
  'bookmark':('书签',Icons.bookmark_border),'game':('游戏',Icons.sports_esports_outlined),
  'user':('个人',Icons.person_outline),'folder':('文件',Icons.folder_open),
  'rocket':('火箭',Icons.rocket_launch_outlined),'leaf':('树叶',Icons.eco_outlined),
  'sun':('太阳',Icons.wb_sunny_outlined),'moon':('月亮',Icons.dark_mode_outlined),
};

enum _RailEdit { order, visibility, icons, reset }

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

  // All modes share one list. Only permute this editor's slots, leaving
  // temporarily disabled entries (e.g. multiview) in their original positions.
  List<String> _mergedOrder() {
    final current=[for (final pane in order) pane.key];
    final editable=current.toSet();
    var next=0;
    return [
      for (final key in _read('tvMenuOrder').toSet())
        if (editable.contains(key)) current[next++] else key,
      ...current.skip(next),
    ];
  }

  void save(_RailEdit edit) {
    final reset=edit==_RailEdit.reset;
    final patch=<String,Object>{
      if (reset || edit==_RailEdit.order) 'tvMenuOrder':_mergedOrder(),
      if (reset || edit==_RailEdit.visibility) 'tvMenuHidden':[
        for (final item in hidden) item.key,
        for (final key in _read('tvMenuHidden'))
          if (!order.any((item)=>item.key==key)) key,
      ],
      if (reset || edit==_RailEdit.icons)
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
  int _focusRevision=0;
  _TvPane? _moving;
  List<_TvPane>? _draft;
  late final _back=_TvPaneBack(()=>_drop(save:false));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _back.bind(ModalRoute.of(context));
  }

  @override
  void dispose() {
    _back.dispose();
    for (final item in focus.values) { item.dispose(); }
    super.dispose();
  }

  void _restoreFocus(FocusNode? node) {
    final revision=++_focusRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision!=_focusRevision) return;
      final target = node?.context?.mounted==true?node:focus[model.order.first];
      final row=target?.context;
      if (target==null || row==null || !row.mounted || !target.canRequestFocus ||
          ModalRoute.isCurrentOf(row)!=true) return;
      target.requestFocus();
      unawaited(Scrollable.ensureVisible(row,alignment:.5));
    });
  }

  // Keep the focused pane's identity and the saved order independent of
  // the remote's repeated Up/Down events. Back discards the whole move.
  void _pickUp(_TvPane pane) {
    if (!mounted || ModalRoute.isCurrentOf(context)!=true ||
        choosing || _moving!=null || !model.order.contains(pane)) return;
    _back.canPopNotifier.value=false;
    setState(() {
      _moving=pane;
      _draft=model.order.toList();
    });
    _restoreFocus(focus[pane]);
  }

  void _drop({required bool save}) {
    final pane=_moving,draft=_draft;
    if (pane==null || draft==null) return;
    _moving=null;
    _draft=null;
    _back.canPopNotifier.value=true;
    if (save && !listEquals(draft,model.order)) {
      model.order..clear()..addAll(draft);
      commit(pane,_RailEdit.order);
    } else {
      setState((){});
      _restoreFocus(focus[pane]);
    }
  }

  KeyEventResult _editKey(_TvPane pane,KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key=event.logicalKey;
    final draft=_draft;
    if (draft!=null && _moving==pane) {
      if (key==LogicalKeyboardKey.arrowLeft || key==LogicalKeyboardKey.arrowRight ||
          key==LogicalKeyboardKey.contextMenu) return KeyEventResult.handled;
      if (key!=LogicalKeyboardKey.arrowUp && key!=LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
      final at=draft.indexOf(pane);
      final next=at+(key==LogicalKeyboardKey.arrowUp?-1:1);
      if (at>=0 && next>=0 && next<draft.length) {
        setState(()=>draft.insert(next,draft.removeAt(at)));
        _restoreFocus(focus[pane]);
      }
      return KeyEventResult.handled;
    }
    if (key!=LogicalKeyboardKey.arrowRight && key!=LogicalKeyboardKey.contextMenu) return KeyEventResult.ignored;
    if (event is KeyDownEvent && !event.synthesized) {
      if (key==LogicalKeyboardKey.contextMenu) {
        _pickUp(pane);
      } else {
        unawaited(edit(pane));
      }
    }
    return KeyEventResult.handled;
  }

  void commit(_TvPane? pane,_RailEdit edit) {
    try {
      model.save(edit);
      widget.changed();
    } catch (_) {
      model=_TvRailPlan(widget.s.library,group:model.mode);
      notice(context,'菜单设置保存失败');
    }
    setState((){});
    if (pane!=null) _restoreFocus(focus[pane]);
  }

  void toggle(_TvPane pane) {
    if (choosing) return;
    if (_moving!=null) {
      if (_moving==pane) _drop(save:true);
      return;
    }
    if (!model.hidden.remove(pane)) {
      if (pane.page && model.shown.where((e)=>e.page).length==1) {
        notice(context,'请至少保留一个内容页');
        return;
      }
      model.hidden.add(pane);
    }
    commit(pane,_RailEdit.visibility);
  }

  Future<void> edit(_TvPane pane) async {
    if (choosing) return;
    final at=model.order.indexOf(pane);
    if (at<0) return;
    choosing=true;
    var saved=false;
    try {
      final choices=[
        if (at>0) '上移',if (at+1<model.order.length) '下移',
        if (at>1) '移至顶部','更换图标',if (model.icons.containsKey(pane.key)) '恢复图标',
      ];
      final picked=await _systemChoice(context,true,ClientWords.of(context,pane.title,role:'nav'),
          [for(final choice in choices) ClientWords.of(context,choice)]);
      if (!mounted || picked==null) return;
      var change=_RailEdit.order;
      switch(choices[picked]) {
        case '上移': model.order.insert(at-1,model.order.removeAt(at));
        case '下移': model.order.insert(at+1,model.order.removeAt(at));
        case '移至顶部': model.order.insert(0,model.order.removeAt(at));
        case '恢复图标':
          model.icons.remove(pane.key);
          change=_RailEdit.icons;
        case '更换图标':
          if (!await pickIcon(pane)) return;
          change=_RailEdit.icons;
      }
      saved=true;
      commit(pane,change);
    } finally {
      choosing=false;
      if (!saved) _restoreFocus(focus[pane]);
    }
  }

  Future<bool> pickIcon(_TvPane pane) async {
    final current=model.icons[pane.key]??'';
    final label=ClientWords.of(context,pane.title,role:'nav');
    final result=await showDialog<String>(context:context,builder:(ctx)=>Dialog(
      insetPadding:const EdgeInsets.all(18),
      backgroundColor:_tvPanel,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520,maxHeight:540),
        child:SingleChildScrollView(padding:const EdgeInsets.all(18),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
            Padding(padding:const EdgeInsets.only(bottom:12),child:Text(label+' · '+ClientWords.of(ctx,'选择图标'),
              style:_tvMenuHeading(ctx))),
            for (final item in <String,(String,IconData)>{'':('默认图标',pane.icon),..._tvGlyphs}.entries)
              _TvRow(ClientWords.of(ctx,item.value.$1),()=>Navigator.pop(ctx,item.key),
                leading:Icon(item.value.$2,color:_tvInk),selected:item.key==current,
                firstInPane:item.key=='',wrapTitle:true,
                autofocus:item.key==current,value:item.key==current?'✓':null),
          ])))));
    if (!mounted || result==null || result==current) return false;
    if (result.isEmpty) {model.icons.remove(pane.key);} else {model.icons[pane.key]=result;}
    return true;
  }

  Future<void> iconList() async {
    if (choosing || _moving!=null) return;
    final origin=FocusManager.instance.primaryFocus;
    await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>StatefulBuilder(
      builder:(ctx,update)=>_systemPanel(ctx,true,'导航图标 · '+ClientWords.of(ctx,model.mode.title,role:'nav'),[
        for (final pane in model.order)
          _TvRow(ClientWords.of(ctx,pane.title,role:'nav'),() async {
            if (choosing) return;
            choosing=true;
            final item=FocusManager.instance.primaryFocus;
            try {
              if (await pickIcon(pane) && mounted) {
                commit(null,_RailEdit.icons);
                if (ctx.mounted) update((){});
              }
            } finally {
              choosing=false;
              if (mounted && ctx.mounted) _restoreFocus(item);
            }
          },key:ValueKey(pane),firstInPane:pane==model.order.first,wrapTitle:true,
            autofocus:pane==model.order.first,icon:model.icon(pane),
            value:ClientWords.of(ctx,_tvGlyphs[model.icons[pane.key]]?.$1??'默认图标')),
      ]))));
    _restoreFocus(origin);
  }

  Future<void> reset() async {
    if (choosing) return;
    choosing=true;
    final origin=FocusManager.instance.primaryFocus;
    var applied=false;
    try {
      final i=await _systemChoice(context,true,'重置显示、图标和顺序？',['取消','恢复默认']);
      if (!mounted || i!=1) return;
      model.hidden.clear();
      model.order..clear()..addAll(model.entries);
      for (final e in model.order) { model.icons.remove(e.key); }
      applied=true;
      commit(model.order.first,_RailEdit.reset);
    } finally {
      choosing=false;
      if (!applied) _restoreFocus(origin);
    }
  }

  @override
  Widget build(BuildContext context) {
    final moving=_moving;
    final order=_draft??model.order;
    final locked=moving!=null;
    return _systemPanel(context,true,ClientWords.of(context,'导航显示'),[
    ExcludeFocus(excluding:locked,child:_TvRow('编辑内容模式',() async {
      if (choosing) return;
      choosing=true;
      final origin=FocusManager.instance.primaryFocus;
      try {
        final choice=await _systemChoice(context,true,ClientWords.of(context,'编辑哪一组菜单？'),
          [for(final mode in _TvMode.values) ClientWords.of(context,mode.title,role:'nav')],
          selected:model.mode.index);
        if (mounted && choice!=null) setState(()=>model=_TvRailPlan(widget.s.library,group:_TvMode.values[choice]));
      } finally {
        choosing=false;
        _restoreFocus(origin);
      }
    },firstInPane:true,translate:true,value:ClientWords.of(context,model.mode.title,role:'nav'),
      enabled:!locked,icon:Icons.swap_horiz)),
    ExcludeFocus(excluding:locked,child:_TvRow('导航图标',iconList,
        enabled:!locked,translate:true,icon:AstraIcons.area)),
    Padding(padding:const EdgeInsets.all(10),child:Text(locked
      ? '↑ '+ClientWords.of(context,'上移')+'   ↓ '+ClientWords.of(context,'下移')+
        '   OK '+ClientWords.of(context,'保存')+'   ↩ '+ClientWords.of(context,'取消')
      : '确认显示或隐藏，按向右键、菜单键或长按调整顺序和图标。',
      style:_tvMenuDetail(context).copyWith(color:Theme.of(context).colorScheme.onSurfaceVariant))),
    for (final (index,pane) in order.indexed)
      Focus(key:ValueKey(pane),canRequestFocus:false,skipTraversal:true,
        descendantsAreFocusable:!locked || moving==pane,onKeyEvent:(_,event)=>_editKey(pane,event),
        child:_TvRow(ClientWords.of(context,pane.title,role:'nav'),()=>toggle(pane),
          focus:focus[pane],held:()=>_pickUp(pane),enabled:!locked || moving==pane,
          autofocus:!locked && index==0,selected:moving==pane,wrapTitle:true,
          icon:moving==pane?Icons.swap_vert:model.icon(pane),
          value:moving==pane?(index+1).toString()+' / '+order.length.toString():null,
          toggled:moving==pane?null:!model.hidden.contains(pane))),
    ExcludeFocus(excluding:locked,child:_TvRow('恢复默认菜单',reset,
        enabled:!locked,translate:true,icon:Icons.restart_alt)),
    ]);
  }
}
