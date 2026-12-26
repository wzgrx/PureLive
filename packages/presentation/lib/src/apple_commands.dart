part of '../astra_presentation.dart';

enum _AppleAction {
  preferences('设置…',','),
  find('搜索直播间','f'),
  link('打开链接…','l'),
  history('观看记录','y'),
  follows('关注','1'),
  popular('热门','2'),
  areas('分区','3'),
  records('录制中心','4'),
  back('返回','['),
  reload('刷新直播','r',player:true),
  pause('播放或暂停','p',player:true),
  gain('音量…','m',shift:true,player:true),
  comments('显示或隐藏弹幕','d',player:true),
  controls('弹幕设置…','d',shift:true,player:true),
  listen('仅音频','a',shift:true,player:true),
  record('开始或停止录制','r',shift:true,player:true),
  theater('播放器全屏','f',shift:true,player:true),
  window('窗口全屏','f',alt:true,player:true),
  newWindow('新建播放窗口','n'),
  close('关闭窗口','w'),
  exit('退出 PureLive Astra','q'),
  about('关于 PureLive Astra',''),
  update('检查更新…',''),
  matrix('多画面',''),
  changes('版本历史',''),
  project('项目主页','');

  const _AppleAction(this.label,this.key,{this.shift=false,this.alt=false,this.player=false});
  final String label,key;
  final bool shift,alt,player;
  bool get tablet=>index<=_AppleAction.reload.index;
  SingleActivator? get shortcut {
    if(key.isEmpty) return null;
    final logical=LogicalKeyboardKey.findKeyByKeyId(key.codeUnitAt(0));
    if(logical==null) return null;
    return SingleActivator(logical,meta:true,shift:shift,alt:alt,includeRepeats:false);
  }
}

extension _AppleNavigation on _ClientState {
  _Playing? get _visibleRoom {
    final player=playback.currentState;
    if(player==null || !player.mounted || player.leaving || player._inApp ||
        player.locked || player.floating || ModalRoute.of(player.context)?.isCurrent!=true) return null;
    return player;
  }

  Future<void> _appleHome(int destination) async {
    final nav=navigator.currentState;
    if(nav==null || _dock._moving || _openingWall) return;
    if(nav.canPop()) {
      await nav.maybePop();
      if(!mounted || !nav.mounted || nav.canPop()) return;
    }
    if(mounted) select(destination);
  }

  Future<void> _appleOpen(bool searchMode) async {
    final nav=navigator.currentState;
    final ctx=nav?.overlay?.context;
    if(nav==null || ctx==null || !ctx.mounted) return;
    final existing=_remoteQuery.currentState;
    if(searchMode && existing!=null) {
      if(existing.current) existing.remoteInput.requestFocus();
      return;
    }
    final player=_visibleRoom;
    if(searchMode && player==null) { await search();return; }
    _RelatedOrigin? group;
    final room=searchMode?await nav.push<Room>(MaterialPageRoute<Room>(
      builder:(page)=>_LiveFinder(s,(selected,{origin}) async {
        if(origin is _RelatedOrigin) group=origin;
        if(page.mounted) Navigator.pop(page,selected);
      },key:_remoteQuery))):await _enterLink(ctx,s);
    if(!mounted || room==null) return;
    if(player!=null && identical(player,_visibleRoom)) {
      player._relatedOrder=group?.rooms;
      await player.switchTo(room);
      if(mounted && identical(player,_visibleRoom) && player.room.id==room.id) player._applyRelated(group);
    } else if(player==null && !pushing) {
      await open(room,origin:group);
    }
  }

  Future<void> _appleInvoke(_AppleAction action) async {
    final nav=navigator.currentState;
    final ctx=nav?.overlay?.context;
    if(!mounted || nav==null || ctx==null || !ctx.mounted) return;
    if(action==_AppleAction.back) {
      if(nav.canPop()) { await nav.maybePop(); } else { _stepHomeBack(); }
      return;
    }
    if(occupied || _dock._top is PopupRoute || _TvEditor.of(s).active) return;
    if(action.player) {
      final player=_visibleRoom;
      if(player!=null && !_typing()) await player._performMenuAction(action);
      return;
    }
    switch(action) {
      case _AppleAction.follows: await _appleHome(0);
      case _AppleAction.popular: await _appleHome(1);
      case _AppleAction.areas: await _appleHome(2);
      case _AppleAction.history: await _appleHome(5);
      case _AppleAction.preferences: await _appleHome(6);
      case _AppleAction.records: await _recordingCenter();
      case _AppleAction.link: await _appleOpen(false);
      case _AppleAction.find: await _appleOpen(true);
      case _AppleAction.newWindow: await _openDesktop(ctx,s);
      case _AppleAction.close: await s.desktop?.requestClose();
      case _AppleAction.exit: await s.desktop?.requestExit();
      case _AppleAction.about:
        ReleaseNumber? installed;
        try {
          installed=await s.releases.installed();
        } on Exception {
          // Keep the license viewer available even without package metadata.
        }
        if (!mounted || !ctx.mounted || !identical(nav,navigator.currentState) ||
            occupied || _dock._top is PopupRoute || _TvEditor.of(s).active) return;
        showAboutDialog(context:ctx,applicationName:'PureLive Astra',
          applicationVersion:installed?.displayLabel(ClientWords.of(ctx,'开发版')));
      case _AppleAction.matrix: select(7);
      case _AppleAction.update: await _versions(ctx,s);
      case _AppleAction.changes: await _versions(ctx,s,history:true);
      case _AppleAction.project:
        await _visitRelease(ctx,s,Uri.parse('https://github.com/wzgrx/PureLive'));
      default: return;
    }
  }
}

extension _AppleRoomMenu on _Playing {
  Future<void> _performMenuAction(_AppleAction action) async {
    if(!mounted || locked || leaving) return;
    _reveal();
    switch(action) {
      case _AppleAction.pause: menu(RoomAction.playPause);
      case _AppleAction.reload: menu(RoomAction.refresh);
      case _AppleAction.gain: await _enterLevel();
      case _AppleAction.comments: menu(RoomAction.toggleChat);
      case _AppleAction.controls: menu(RoomAction.chatSettings);
      case _AppleAction.listen: menu(RoomAction.audio);
      case _AppleAction.theater: menu(RoomAction.full);
      case _AppleAction.window: await widget.s.desktop?.toggleSystem();
      case _AppleAction.record:
        final recorder=widget.s.recorder;
        final actual=session.room;
        if(!recorder.owner || room.link?.scheme=='file' || seekable || actual==null ||
            !Recorder.matchesPlayerRoom(room,actual)) return;
        final current=_roomTask(recorder,room);
        if(current?.phase==RecordPhase.stopping) return;
        if(current!=null && current.cancellable) {
          recorder.stop(current);
        } else {
          await _requestRecording(widget.s,room,session);
        }
      default: return;
    }
  }
}

/// macOS installs native menus. iPad receives one table for the system's
/// Command-key overlay and uses Flutter bindings only if the host is absent.
class _AppleKeys extends StatefulWidget {
  const _AppleKeys(this.client,this.child,{super.key});
  final _ClientState client;
  final Widget child;
  @override State<_AppleKeys> createState()=>_AppleKeysState();
}

class _AppleKeysState extends State<_AppleKeys> {
  static const channel=MethodChannel('astra/key_commands');
  static final _bound=Expando<_AppleKeysState>();
  static void refresh(Services s)=>_bound[s]?._afterFocus();
  _ClientState get client=>widget.client;
  bool get mac=>client.s.operatingSystem=='macos';
  bool installed=false;
  int serial=0;
  String? last;
  bool get popup=>client._dock._top is PopupRoute;
  String label(String text)=>ClientWords.of(context,text,role:'menu');

  @override
  void initState() {
    super.initState();
    _bound[client.s]=this;
    if(!mac) channel.setMethodCallHandler(_onKey);
    FocusManager.instance.addListener(_afterFocus);
  }

  @override
  void dispose() {
    serial++;
    if(identical(_bound[client.s],this)) _bound[client.s]=null;
    if(!mac) channel.setMethodCallHandler(null);
    FocusManager.instance.removeListener(_afterFocus);
    super.dispose();
  }

  bool scheduled=false;
  void _afterFocus() {
    if(!mounted || scheduled) return;
    scheduled=true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduled=false;
      if(mounted) setState((){});
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _enabled(_AppleAction action) {
    if(action==_AppleAction.back) return true;
    if(popup || client.occupied || _TvEditor.of(client.s).active) return false;
    if(action.player) {
      final room=client._visibleRoom;
      if(room==null || _typing()) return false;
      if(action==_AppleAction.record) return client.s.recorder.owner &&
          !room.seekable && room.room.link?.scheme!='file';
      return true;
    }
    if(action==_AppleAction.matrix) return client._allowWall && !client.pushing && !client._openingWall;
    if(action==_AppleAction.newWindow) return client.store.preference('enableNewWindowPlay')!=false;
    if(action==_AppleAction.records) return client.s.recorder.owner;
    return true;
  }

  final _running=<_AppleAction>{};
  Future<void> _run(_AppleAction action) async {
    if(!mounted || !client.mounted || !_enabled(action)) return;
    if(!_running.add(action)) {
      // An open search route owns the first command until it pops.
      // A second Cmd-F should focus that field, not push another finder.
      if(action==_AppleAction.find) {
        final finder=client._remoteQuery.currentState;
        if(finder!=null && finder.current) finder.remoteInput.requestFocus();
      }
      return;
    }
    try { await client._appleInvoke(action); }
    catch (_) { if(mounted) client._backupNotice('操作未完成，请返回当前页面重试'); }
    finally {
      _running.remove(action);
      if(mounted) _afterFocus();
    }
  }

  Future<void> _onKey(MethodCall call) async {
    if(!mounted || call.method!='activate') return;
    final match=_AppleAction.values.where((item)=>item.tablet && item.name==call.arguments).firstOrNull;
    if(match!=null) unawaited(_run(match));
  }

  void _installTablet() {
    final enabled=[for(final item in _AppleAction.values) if(item.tablet && _enabled(item)) item];
    final signature=[Localizations.localeOf(context).toLanguageTag(),for(final action in enabled) action.name].join('/');
    if(signature==last) return;
    last=signature;
    final generation=++serial;
    final entries=[
      for(final action in enabled)
        {'command':action.name,'input':action.key,'label':label(action.label)},
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if(!mounted || generation!=serial) return;
      var active=false;
      try {
        active=await channel.invokeMethod<bool>('replace',entries)==true;
      } on MissingPluginException { /* Use the Flutter shortcuts. */ }
      on PlatformException { /* Keep keyboard navigation available. */ }
      if(mounted && generation==serial && installed!=active) setState(()=>installed=active);
    });
  }

  @override
  Widget build(BuildContext context) {
    if(mac) return PlatformMenuBar(menus:_menus(),child:widget.child);
    _installTablet();
    return CallbackShortcuts(bindings:{
      if(!installed) for(final action in _AppleAction.values)
        if(action.tablet && _enabled(action) && action.shortcut!=null)
          action.shortcut!:()=>unawaited(_run(action)),
    },child:widget.child);
  }

  List<PlatformMenuItem> _menus() {
    PlatformMenuItem item(_AppleAction action)=>PlatformMenuItem(
        label:label(action.label),shortcut:action.shortcut,
        onSelected:_enabled(action)?()=>unawaited(_run(action)):null);
    PlatformMenuItemGroup group(List<_AppleAction> actions)=>
        PlatformMenuItemGroup(members:actions.map(item).toList());
    List<PlatformMenuItem> native(List<PlatformProvidedMenuItemType> types) {
      final items=[for(final type in types)
        if(PlatformProvidedMenuItem.hasMenu(type)) PlatformProvidedMenuItem(type:type)];
      return [if(items.isNotEmpty) PlatformMenuItemGroup(members:items)];
    }
    PlatformMenuItem edit(String name,LogicalKeyboardKey key,Intent intent,{bool shift=false}) =>
        PlatformMenuItem(label:label(name),shortcut:SingleActivator(key,meta:true,shift:shift),
          onSelected:() {
            final target=FocusManager.instance.primaryFocus?.context;
            if(target!=null && target.mounted) Actions.maybeInvoke(target,intent);
          });
    const cause=SelectionChangedCause.keyboard;
    return [
      PlatformMenu(label:'PureLive Astra',menus:[
        group([_AppleAction.about,_AppleAction.update]),
        group([_AppleAction.preferences]),
        ...native([PlatformProvidedMenuItemType.servicesSubmenu]),
        ...native([PlatformProvidedMenuItemType.hide,PlatformProvidedMenuItemType.hideOtherApplications,
          PlatformProvidedMenuItemType.showAllApplications]),
        group([_AppleAction.exit]),
      ]),
      PlatformMenu(label:label('文件'),menus:[
        group([_AppleAction.link,_AppleAction.newWindow,_AppleAction.matrix]),
        group([_AppleAction.close]),
      ]),
      PlatformMenu(label:label('编辑'),menus:[
        PlatformMenuItemGroup(members:[
          edit('撤销',LogicalKeyboardKey.keyZ,const UndoTextIntent(cause)),
          edit('重做',LogicalKeyboardKey.keyZ,const RedoTextIntent(cause),shift:true),
        ]),
        PlatformMenuItemGroup(members:[
          edit('剪切',LogicalKeyboardKey.keyX,const CopySelectionTextIntent.cut(cause)),
          edit('复制',LogicalKeyboardKey.keyC,CopySelectionTextIntent.copy),
          edit('粘贴',LogicalKeyboardKey.keyV,const PasteTextIntent(cause)),
          edit('全选',LogicalKeyboardKey.keyA,const SelectAllTextIntent(cause)),
        ]),
        group([_AppleAction.find]),
      ]),
      PlatformMenu(label:label('显示'),menus:[
        group([_AppleAction.follows,_AppleAction.popular,_AppleAction.areas,_AppleAction.records,_AppleAction.history]),
        group([_AppleAction.back]),
        ...native([PlatformProvidedMenuItemType.toggleFullScreen]),
      ]),
      PlatformMenu(label:label('播放'),menus:[
        group([_AppleAction.pause,_AppleAction.reload,_AppleAction.gain]),
        group([_AppleAction.comments,_AppleAction.controls,_AppleAction.listen,_AppleAction.record]),
        group([_AppleAction.theater,_AppleAction.window]),
      ]),
      PlatformMenu(label:label('窗口'),menus:[
        ...native([PlatformProvidedMenuItemType.minimizeWindow,PlatformProvidedMenuItemType.zoomWindow]),
        ...native([PlatformProvidedMenuItemType.arrangeWindowsInFront]),
      ]),
      PlatformMenu(label:label('帮助'),menus:[item(_AppleAction.project),item(_AppleAction.changes)]),
    ];
  }
}
