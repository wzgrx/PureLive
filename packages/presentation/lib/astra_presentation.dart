import 'dart:async';
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:flutter/gestures.dart' show PointerScrollEvent,PointerSignalEvent,kBackMouseButton;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
export 'package:purelive_astra_ui/purelive_astra_ui.dart' show ClientLanguage,ClientWords,AstraText;

part 'src/flight.dart';
part 'src/gift_display.dart';
part 'src/chat_controls.dart';
part 'src/versions.dart';
part 'src/diagnostics.dart';
part 'src/storage_controls.dart';
part 'src/desktop.dart';
part 'src/guest_choices.dart';
part 'src/output_controls.dart';
part 'src/settings_workspace.dart';
part 'src/settings_search.dart';
part 'src/tag_manager.dart';
part 'src/appearance.dart';
part 'src/home_navigation.dart';
part 'src/pip_appearance.dart';
part 'src/chat_pictures.dart';
part 'src/receivers.dart';
part 'src/remote.dart';
part 'src/episodes.dart';
part 'src/insights.dart';
part 'src/wall.dart';
part 'src/tv_wall.dart';
part 'src/wall_rotation.dart';
part 'src/wall_restore.dart';
part 'src/wall_chat.dart';
part 'src/wall_editor.dart';
part 'src/wall_switch.dart';
part 'src/record.dart';
part 'src/record_playback.dart';
part 'src/timeline.dart';
part 'src/archives.dart';
part 'src/popular_videos.dart';
part 'src/room_details.dart';
part 'src/related_rooms.dart';
part 'src/room_sharing.dart';
part 'src/stored_rooms.dart';
part 'src/guide.dart';
part 'src/television.dart';
part 'src/tv_menu.dart';
part 'src/tv_media.dart';
part 'src/music_deck.dart';
part 'src/music_screen.dart';
part 'src/music_sources.dart';
part 'src/live_alerts.dart';
part 'src/background_guide.dart';
part 'src/backdrops.dart';
part 'src/tv_stations.dart';
part 'src/tv_shelf.dart';
part 'src/room.dart';
part 'src/docked_room.dart';
part 'src/mini_player.dart';
part 'src/room_quality.dart';
part 'src/video_modes.dart';
part 'src/rewind.dart';
part 'src/video_input.dart';
part 'src/room_layout.dart';
part 'src/room_sound.dart';
part 'src/room_listening.dart';
part 'src/room_switch.dart';
part 'src/hud.dart';
part 'src/media_info.dart';
part 'src/directory.dart';
part 'src/live_finder.dart';
part 'src/tv_editor.dart';
part 'src/areas.dart';
part 'src/platform_list.dart';
part 'src/shield.dart';
part 'src/marks.dart';
part 'src/auto_settings.dart';
part 'src/room_sort.dart';
part 'src/audience_view.dart';
part 'src/history.dart';
part 'src/agenda.dart';
part 'src/agenda_tools.dart';
part 'src/exit_countdown.dart';
part 'src/display_rate.dart';
part 'src/batch.dart';
part 'src/follow_tools.dart';
part 'src/card_style.dart';
part 'src/sleep.dart';
part 'src/interaction.dart';
part 'src/local_style.dart';

class Services {
  const Services({
    required this.catalog,
    required this.extractLinks,
    this.webSearch,
    this.qr,
    this.scanRoom,
    required this.readFollowFile,
    required this.saveFollowFile,
    this.desktop,
    this.operatingSystem='',
    this.visitRoom,
    this.visitVideos,
    this.wallLimit=4,
    this.alerts,
    this.screen,
    required this.saveFrame,
    required this.activeFont,
    required this.fonts,
    required this.accent,
    required this.agenda,
    required this.backups,
    required this.receivers,
    required this.control,
    required this.showRemote,this.showMirror,
    this.captureLayer,this.disposeCapture,
    required this.covers,
    required this.window,
    this.incoming = const Stream.empty(),
    this.chat = const {},
    required this.library,
    required this.guide,
    required this.player,
    required this.discardStandby,
    required this.recorder,
    this.recordingVisits,
    this.recordingPermission,
    required this.exportFile,
    required this.exportJournal,
    required this.saveInteractions,
    this.software,
    this.detachedPlayer,
    this.diskRewind=false,
    required this.display,
    required this.openFile,
    required this.transfer,
    required this.transferItem,
    required this.manageTv,
    required this.manageAccounts,
    required this.accountSites,
    required this.manageSite,
    required this.releases,
    required this.checkEndpoint,
    required this.saveDiagnostic,
    required this.reportQr,
    required this.wallpapers,
    required this.receiveText,
    this.television = false,
  });
  final Catalog catalog;
  final Iterable<Uri> Function(String) extractLinks;
  final Future<Room?> Function(BuildContext,String,Uri)? webSearch;
  final Widget Function(String)? qr;
  final Future<String?> Function(BuildContext)? scanRoom;
  final Future<String?> Function() readFollowFile;
  final Future<bool> Function(String) saveFollowFile;
  final ReleaseChannel releases;
  final DesktopHost? desktop;
  final String operatingSystem;
  final Future<bool> Function(RoomId)? visitRoom;
  final Future<bool> Function(String)? visitVideos;
  final int wallLimit;
  final LiveAlerts? alerts;
  final ScreenControls? screen;
  final Future<bool> Function(Uint8List) saveFrame;
  final String? Function(bool overlay) activeFont;
  final LocalFonts fonts;
  final Future<int?> Function() accent;
  final Future<void> Function(ProxyEndpoint) checkEndpoint;
  final Future<bool> Function(String) saveDiagnostic;
  final Future<({Widget image,VoidCallback stop})> Function(String,{bool favorites}) reportQr;
  final WatchAgenda agenda;
  final ForegroundBackup backups;
  final Stream<CastTarget> Function() receivers;
  final MediaControls control;
  final Future<void> Function(BuildContext) showRemote;
  final Future<void> Function(BuildContext)? showMirror;
  final Widget Function(Widget)? captureLayer;
  final VoidCallback? disposeCapture;
  final Covers covers;
  final PlaybackWindow window;
  final Stream<String> incoming;
  final Recorder recorder;
  final Stream<void>? recordingVisits;
  final Future<bool> Function()? recordingPermission;
  final Future<String?> Function(Uri) exportFile;
  final Future<bool> Function() exportJournal;
  final Future<bool> Function(String) saveInteractions;
  final Map<String, LiveChat> chat;
  final Library library;
  final Guide guide;
  final Decoder Function() player;
  final void Function() discardStandby;
  final Decoder Function()? software,detachedPlayer;
  final bool diskRewind;
  final Widget Function(Decoder, BoxFit) display;
  final Future<Room?> Function() openFile;
  final Future<void> Function(BuildContext) manageTv, manageAccounts, transfer;
  final Map<String,String> accountSites;
  final Future<void> Function(BuildContext,String) manageSite;
  final Future<void> Function(BuildContext,int) transferItem;
  final WallpaperShelf wallpapers;
  final Future<String?> Function(BuildContext) receiveText;
  final bool television;
  bool get televisionLayout => library.useTelevision(television);
}

void notice(BuildContext context, String text) {
  if (context.mounted)
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
}

Future<String?> ask(
  BuildContext context,
  String title,
  String hint, {
  String? initial,
}) async {
  var value = initial ?? '';
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: value,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onChanged: (v) => value = v,
        onFieldSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const AstraText('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, value.trim()),
          child: const AstraText('确定'),
        ),
      ],
    ),
  );
}

class PureLaunch extends StatelessWidget {
  const PureLaunch({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner:false,theme:ThemeData.light(),darkTheme:ThemeData.dark(),
    home:const Scaffold(body:AstraLaunchView()),
  );
}

class PureClient extends StatefulWidget {
  const PureClient(this.services, {super.key, this.initial,this.onPresented});
  final ValueChanged<bool>? onPresented;
  final Services services;
  final Room? initial;
  @override
  State<PureClient> createState() => _ClientState();
}

class _ClientState extends State<PureClient> {
  Services get s => widget.services;
  Library get store => s.library;
  int tab = 0;
  late _TvRailPlan _tvPlan=_TvRailPlan(store);
  final _mediaPane=GlobalKey<_TvMediaState>();
  _MusicDeck? _deck;
  _MusicDeck get _music=>_deck??=_MusicDeck(s);

  Future<void> _changeMode() async {
    final ctx=navigator.currentState?.overlay?.context;
    if (!mounted || !tv || ctx==null || navigator.currentState!.canPop()) return;
    final current=_tvPlan.mode;
    final choice=await _systemChoice(ctx,true,'切换内容模式',[
      for(final mode in _TvMode.values) (mode==current?'✓  ':'')+ClientWords.of(ctx,mode.title,role:'nav')]);
    if (!mounted || !tv || choice==null || _TvMode.values[choice]==current) return;
    final mode=_TvMode.values[choice];
    store.setPreference('tvPlaybackMode',mode.name);
    if (current==_TvMode.music) {
      _deck?.dispose();
      _deck=null;
    }
    setState((){
      _tvPlan=_TvRailPlan(store);
      tab=_landing;
      _inContent=false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && tv) _toMenu();
    });
  }
  int get _landing => tv ? _tvPlan.home : _savedPages(store).first;
  void _loadInterface() {
    final previous=tv;
    tv=s.televisionLayout;
    if (tv && _dock.active) _dock.close();
    _displayRates.configure();
    if (s.recorder.owner) _exitTimer.configure();
    _scheduleCovers();
    if (previous!=tv) background=s.wallpapers.current();
    if (!tv || _TvMode.read(store)!=_TvMode.music) {
      _deck?.dispose();
      _deck=null;
    }
    if (tv) {
      final plan=_tvPlan=_TvRailPlan(store);
      if (!previous || !plan.shown.any((e)=>e.page && e.id==tab)) tab=plan.home;
    } else if (previous) {
      tab=_savedPages(store).first;
    }
  }
  bool get _allowWall => store.preference('enableMultiView')!=false;
  late WallpaperScene? background = s.wallpapers.current();
  int? _accent;
  bool _readingAccent=false;
  late bool tv = s.televisionLayout;
  final navigator = GlobalKey<NavigatorState>();
  bool _mouseReturning=false;
  Future<void> _mouseBack(PointerDownEvent e) async {
    if (s.desktop==null || _mouseReturning || e.buttons!=kBackMouseButton) return;
    final nav=navigator.currentState;
    if (nav==null || !mounted) return;
    _mouseReturning=true;
    try {
      if (nav.canPop() || tab!=_landing || tv && _inContent) await nav.maybePop();
    } finally {_mouseReturning=false;}
  }
  final _areas = GlobalKey<_CategoryState>();
  final _settingsPage=GlobalKey<_SettingsWorkspaceState>();
  bool _stepHomeBack() {
    if (!mounted) return false;
    if (_dock.active && tab==_landing) { _dock.close();return true; }
    if (tab==6 && _settingsPage.currentState!=null) { _settingsPage.currentState!.back();return true; }
    if ((tab==2 || tab==12) && _areas.currentState?.back()==true) return true;
    if (tv && _mediaPane.currentState?.back()==true) return true;
    if (tv && _inContent) {
      if (tab==0 && _tvFollow.currentState?.stepBack()==true) return true;
      if (tab==5 && _tvHistory.currentState?._stepBack()==true) return true;
      _toMenu();
      return true;
    }
    if (tab==_landing) return false;
    select(_landing);
    if (tv) _toMenu();
    return true;
  }

  final _tvFollow = GlobalKey<FollowingViewState>();
  final _tvHistory=GlobalKey<_WatchHistoryState>();
  final _shelfFocus=FocusNode(debugLabel:'电视卡片区');
  final _tvRail = List.generate(_TvPane.values.length,(i) => FocusNode(debugLabel:'侧栏 $i'));
  final _tvBody = FocusScopeNode(debugLabel:'电视内容');
  bool _inContent = false;
  void _toMenu() {
    if (!mounted || !tv) return;
    final target=_tvRail[tab].context==null ? _landing : tab;
    _tvRail[target].requestFocus();
  }
  void _intoPage(int next) {
    select(next);
    if (!_TvPane.values.any((entry)=>entry.id==next && entry.page)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !tv || tab != next || _tvBody.context == null ||
          ModalRoute.of(_tvBody.context!)?.isCurrent != true) return;
      if ((tab==5 || tab==9 || tab>=13) && _shelfFocus.context!=null) {
        _shelfFocus.requestFocus();
      } else if (tab == 0 && _tvFollow.currentState != null) {
        _tvFollow.currentState!.focusFilters();
      } else {
        final children = _tvBody.traversalDescendants.where((node) => node.canRequestFocus);
        if (children.isNotEmpty) children.first.requestFocus();
      }
    });
  }
  Widget _tvHome(BuildContext context,Size size) {
    final plan=_tvPlan;
    final visible=plan.shown;
    final compact = size.width < 520 ||
        store.preference('tvMenuAlwaysExpanded')!=true && (_inContent || size.width<760);
    final margin = size.width < 520 ? 4.0 : 14.0;
    return Scaffold(backgroundColor:background == null ? null : Colors.transparent,body:SafeArea(
      child:Padding(padding:EdgeInsets.fromLTRB(margin,8,margin,8),child:Row(children:[
        SizedBox(width:compact ? 62 : size.width >= 1000 ? 185 : 158,
          child:Focus(skipTraversal:true,canRequestFocus:false,onKeyEvent:(_,e) {
            if (e is KeyUpEvent) return KeyEventResult.ignored;
            final slot = visible.indexWhere((e)=>_tvRail[e.id].hasFocus);
            if (slot < 0) return KeyEventResult.ignored;
            final key = e.logicalKey;
            if (key == LogicalKeyboardKey.arrowRight) {
              if (e is KeyDownEvent) _intoPage(visible[slot].id);
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
              final next = slot + (key == LogicalKeyboardKey.arrowUp ? -1 : 1);
              if (next >= 0 && next < visible.length) _tvRail[visible[next].id].requestFocus();
              return KeyEventResult.handled;
            }
            return key == LogicalKeyboardKey.arrowLeft ? KeyEventResult.handled : KeyEventResult.ignored;
          },child:SingleChildScrollView(
            padding:const EdgeInsets.symmetric(vertical:4),
            child:Column(mainAxisSize:MainAxisSize.min,children:[
              for (final e in visible)
                _TvRow(e==_TvPane.mode?ClientWords.of(context,plan.mode.title,role:'nav')+' · '+
                    ClientWords.of(context,'切换'):ClientWords.of(context,e.title,role:'nav'),
                  () => _intoPage(e.id),key:ValueKey(e.key),icon:plan.icon(e),compact:compact,
                  focus:_tvRail[e.id],autofocus:e.id==tab,selected:e.id==tab),
            ])))),
        SizedBox(width:compact ? 6 : 16),
        Expanded(child:FocusScope(node:_tvBody,onFocusChange:(value) {
          if (mounted && _inContent != value) setState(() => _inContent=value);
        },child:FocusTraversalGroup(child:KeyedSubtree(key:ValueKey(tab),child:body(context,(_) {}))))),
      ]))));
  }
  final _remoteQuery = GlobalKey<_LiveFinderState>();
  late final AppLifecycleListener lifecycle;
  StreamSubscription<String>? shared;
  Timer? _return;
  int? lastClipboard;
  bool occupied = false;
  final playback = GlobalKey<_Playing>();
  late final _dock=_RoomDock(this);
  Future<void> checkInput({String? incoming}) async {
    final fromClipboard = incoming == null;
    if (!mounted ||
        occupied ||
        navigator.currentState == null ||
        (fromClipboard && navigator.currentState!.canPop()))
      return;
    if (_TvEditor.of(s).active) return;
    if (fromClipboard && store.preference('detectClipboardRooms') != true)
      return;
    occupied = true;
    try {
      final text =
          incoming ?? (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (text == null ||
          text.trim().isEmpty ||
          text.length > 16384 ||
          !mounted)
        return;
      if (fromClipboard) {
        if (_writtenShares.contains(text.trim()) || lastClipboard == text.hashCode) return;
        lastClipboard = text.hashCode;
      }
      final ctx = navigator.currentState?.overlay?.context;
      if (ctx == null || !ctx.mounted) return;
      final choices=_roomInputs(s,text);
      if(choices.isEmpty) {
        if (!fromClipboard) notice(ctx, '分享内容中未找到支持的直播间');
        return;
      }
      final selected=choices.length==1?choices.first:await _selectInput(ctx,s,choices);
      if(!mounted || !ctx.mounted || selected==null ||
          fromClipboard && navigator.currentState?.canPop()!=false) return;
      final identified=s.catalog.identify(selected);
      final short=identified==null;
      if(identified!=null && RoomShare.decode(selected)!=null) {
        if(!await _confirmCode(ctx,s,identified) || !mounted) return;
      } else if ((fromClipboard && choices.length==1) || identified?.id.source == 'direct' || short) {
        final label =
            s.catalog.all
                .where((v) => v.id == identified?.id.source)
                .firstOrNull
                ?.title ??
            '直播';
        final ok = await showDialog<bool>(
          context: ctx,
          builder: (c) => AlertDialog(
            title: Text(fromClipboard ? '发现剪贴板中的链接' : '打开分享内容'),
            content: Text(short ? '解析直播短链接并查看房间？' : '打开' + label + '链接？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('忽略'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const AstraText('打开'),
              ),
            ],
          ),
        );
        if (!mounted || ok != true) return;
      }
      final room = identified ?? await s.catalog.locate(selected);
      if (!mounted || fromClipboard && navigator.currentState!.canPop()) return;
      if (room != null) {
        final playing = playback.currentState;
        if (_dock.ready) {
          unawaited(open(room));
        } else if (playing != null) {
          if (ModalRoute.of(playing.context)?.isCurrent == true)
            await playing.switchTo(room);
          else if (ctx.mounted)
            notice(ctx, '请关闭当前弹窗后再分享');
        } else {
          unawaited(open(room));
        }
      } else if (ctx.mounted) {
        notice(ctx, '短链接没有指向可识别的直播间');
      }
    } catch (_) {
      final ctx = navigator.currentState?.overlay?.context;
      if (!fromClipboard && ctx != null && ctx.mounted)
        notice(ctx, '打开分享失败，请尝试直接粘贴完整链接');
    } finally {
      occupied = false;
    }
  }

  bool _available() {
    final nav = navigator.currentState;
    if (!mounted || occupied || nav == null ||
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) return false;
    final p = playback.currentState;
    return p == null ? !pushing && !nav.canPop() : p.interruptible;
  }

  bool _interrupt(Room target) {
    if (!_available()) return false;
    final p = playback.currentState;
    if (p == null) {
      unawaited(open(target));
    } else {
      p.interrupt(target);
    }
    return true;
  }

  void _backupNotice(String message) {
    final ctx = navigator.currentState?.overlay?.context;
    if (mounted && ctx != null && ctx.mounted) notice(ctx,message);
  }

  bool _updateChecked=false;
  Timer? _updateTimer;
  void _scheduleUpdate() {
    if (_updateChecked || _updateTimer!=null || store.preference('enableAutoCheckUpdate')==false) return;
    _updateTimer=Timer(const Duration(seconds:8),() async {
      _updateTimer=null;
      if (!mounted || !_available() || pushing || store.preference('enableAutoCheckUpdate')==false ||
          WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return;
      _updateChecked=true;
      try {
        final result=await s.releases.check();
        if (!mounted || !_available() || pushing || !result.newer ||
            WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed ||
            store.preference('enableAutoCheckUpdate')==false ||
            store.preference('skippedUpdateVersion')==result.remote.number.id) return;
        final ctx=navigator.currentState?.overlay?.context;
        if (ctx!=null && ctx.mounted) await _announce(ctx,s,result);
      } catch (_) {
        // A failed background check must not interrupt playback or imply currency.
      }
    });
  }

  StreamSubscription<String>? _openAlert;
  StreamSubscription<void>? _openRecordings;
  bool _showingRecords=false;
  Future<void> _recordingCenter() async {
    final nav=navigator.currentState;
    if(!mounted || nav==null || _showingRecords) return;
    if(!nav.canPop() && !pushing) { select(3);return; }
    _showingRecords=true;
    try {
      final selected=await nav.push<Room>(MaterialPageRoute<Room>(builder:(ctx)=>Scaffold(
          appBar:AppBar(title:const AstraText('录制中心'),actions:[
            IconButton(tooltip:'录制设置',onPressed:()=>_recordSettings(ctx,s),icon:const Icon(Icons.settings)),
          ]),body:SafeArea(child:_Records(s,(room) async {
            if(ctx.mounted) Navigator.pop(ctx,room);
          },()=>Navigator.pop(ctx))))));
      if(!mounted || selected==null) return;
      final view=playback.currentState;
      if(view!=null && !view.leaving && !view.locked && !view.floating &&
          ModalRoute.of(view.context)?.isCurrent==true) {
        await view.switchTo(selected);
      } else if(!pushing) {
        await open(selected);
      } else if(nav.overlay?.context case final context?) {
        notice(context,'请先关闭当前播放器面板，再打开录制');
      }
    } finally {_showingRecords=false;}
  }
  Future<void> _configureAlerts() async {
    try { await s.alerts?.sync(); } catch (_) { /* The setting page reports delivery status. */ }
  }
  void _notification(String key) {
    if(!mounted || store.preference('liveAlertEnabled')!=true) return;
    final room=alertSelection(store).where((r)=>r.id.key==key).firstOrNull;
    if(room==null) return;
    final screen=playback.currentState;
    if (_dock.ready && navigator.currentState?.canPop()==false) {
      unawaited(open(room));
    } else if (screen!=null && screen.interruptible) {
      unawaited(screen.switchTo(room));
    } else if(!pushing && navigator.currentState?.canPop()==false) {
      unawaited(open(room));
    } else {
      final ctx=navigator.currentState?.overlay?.context;
      if(ctx!=null) notice(ctx,room.name+' 已开播，可从关注页打开');
    }
  }

  late final _exitTimer=_ExitCountdown(store,this._timedExit);
  Timer? _coversTimer;
  int _sizeVersion=0;
  bool _removingImages=false;
  late final _displayRates=_displayRateFor(s);
  void _scheduleCovers() {
    _coversTimer?.cancel();
    _coversTimer=null;
    final pool=s.covers;
    if (!mounted || pool is! RefreshableCovers || store.preference('autoRefreshThumbnails')!=true ||
        WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return;
    final minutes=preferenceRules['thumbnailRefreshInterval']!.normalize(
        store.preference('thumbnailRefreshInterval')) as int;
    _coversTimer=Timer(Duration(minutes:minutes),(){
      if (!mounted) return;
      if (WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed &&
          store.preference('autoRefreshThumbnails')==true) pool.refreshVisible();
      _scheduleCovers();
    });
  }

  void _foreground() {
    _displayRates.foreground(true);
    if (s.recorder.owner) _exitTimer.configure();
    _scheduleCovers();
    if (!s.recorder.owner) {
      work.foreground(true);
      return;
    }
    unawaited(_configureAlerts());
    _scheduleUpdate();
    unawaited(_refreshAccent());
    s.agenda.foreground(true);
    work.foreground(true);
    s.backups.foreground(true,_backupNotice);
  }

  void _suspend() {
    s.discardStandby();
    _displayRates.foreground(false);
    _coversTimer?.cancel();
    _coversTimer=null;
    if(store.preference('liveAlertEnabled')==true) unawaited(_configureAlerts());
    _return?.cancel();
    _updateTimer?.cancel();
    _updateTimer=null;
    s.agenda.foreground(false);
    work.foreground(false);
    s.backups.foreground(false,_backupNotice);
  }

  void resume() {
    _foreground();
    _return?.cancel();
    if (s.recorder.owner && store.preference('detectClipboardRooms') == true)
      _return = Timer(const Duration(milliseconds: 850), () => checkInput());
  }

  @override
  void initState() {
    super.initState();
    tab=_landing;
    if (s.recorder.owner) _exitTimer.configure();
    s.control
      ..snapshot = this._currentControls
      ..perform = this._remoteAction
      ..suspendForMirror=this._pauseForMirror
      ..share = this._pushRoom
      ..enter = this._insertSearch;
    s.desktop?.confirm=_closeDesktop;
    s.desktop?.records=(){
      if (!mounted || pushing || navigator.currentState?.canPop()!=false) return;
      select(3);
    };
    s.agenda.attach(canOpen:_available,dispatch:_interrupt);
    lifecycle = AppLifecycleListener(
      onResume: resume,
      onPause:_suspend,
      onInactive:_suspend,
      onHide:() { _suspend(); s.control.stop?.call(); },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onPresented?.call(false);
      _openAlert=s.alerts?.opened.listen(_notification);
      _openRecordings=s.recordingVisits?.listen((_)=>unawaited(_recordingCenter()));
      shared = s.incoming.listen((text) => checkInput(incoming: text));
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        if (widget.initial == null) {
          resume();
        } else {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _foreground();
          });
        }
      }
    });
    if (widget.initial != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) open(widget.initial!);
      });
  }

  bool pushing = false, _openingWall=false;
  bool _syncingSources=false;
  Future<void> open(Room room,{Iterable<Room>? origin}) async {
    if (pushing || !mounted || _dock._moving) return;
    if (_dock.active) {
      await _dock.restore(next:room,origin:origin);
      return;
    }
    final source=List<Room>.unmodifiable(origin??const <Room>[]);
    pushing = true;
    try {
      if (_deck?.started==true) await _deck!.stop();
      if (!mounted) return;
      final screen=_RoomScreen(s,room,origin:source,related:origin is _RelatedOrigin,refreshFollows:refresh,key:playback,
          dock:_dock.available?_dock:null);
      await _handoff(s).present(navigator.currentState!,_playerRoute(screen));
    } finally {
      pushing = false;
      if (mounted) setState(() {});
    }
  }

  void select(int i) {
    if (tv && i==_TvPane.mode.id) { unawaited(_changeMode());return; }
    if (i==0 && tab==0 && store.preference('refreshFavoriteOnReselect')!=false) {
      unawaited(work.request(visible:false));
    }
    if (tv && i == 6) {
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => _TvSettings(s,work,_exitTimer,(ctx)=>_pickTheme(ctx), () {
            if (mounted)
              setState(() {
                _loadInterface();
                background = s.wallpapers.current();
              });
          }),
        ),
      );
      return;
    }
    if (i == 11) {
      _popularVideos();
      return;
    }
    if (i == 10) {
      final ctx=navigator.currentState?.overlay?.context;
      if (ctx!=null) unawaited(_tvLink(ctx));
      return;
    }
    if (i == 8) {
      archives();
      return;
    }
    if (i == 7) {
      if (!_allowWall) return;
      if (_openingWall || pushing || _dock._moving) return;
      if (_dock.active) _dock.close();
      _openingWall=true;
      unawaited(_handoff(s).present(navigator.currentState!,
        MaterialPageRoute<void>(builder: (_) => _PlayerKeys(s.desktop,_Wall(s))),
      ).whenComplete(()=>_openingWall=false));
      return;
    }
    if (i == 4) {
      search();
      return;
    }
    setState(() => tab = i);
  }

  Future<void> _tvLink(BuildContext ctx) async {
    final room=await _enterLink(ctx,s);
    if(room!=null && mounted && !pushing && navigator.currentState?.canPop()==false) {
      await open(room);
    }
  }

  void _popularVideos() {
    navigator.currentState!.push(MaterialPageRoute<void>(
        builder:(_)=>_PopularVideos(s,open)));
  }

  Future<void> archives() async {
    final result = await navigator.currentState!.push<Room>(
      MaterialPageRoute(builder: (_) => _Archives(s)),
    );
    if (result != null && mounted) await open(result);
  }

  Future<void> search() async {
    await navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => _LiveFinder(s,open,key:_remoteQuery)),
    );
    if (mounted) setState(() {});
  }

  Future<bool> tag(
    BuildContext context,
    Set<String> ids, {
    required bool remove,
  }) async {
    final changed=await _assignTags(context,s,ids,remove:remove);
    if(mounted && changed) setState(() {});
    return changed;
  }

  void menu(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          if (_allowWall)
            ListTile(leading:const Icon(Icons.view_quilt_outlined),title:const AstraText('多画面'),
              onTap:(){ Navigator.pop(ctx);select(7); }),
          if (!tv)
            for (final e in _homePages.indexed)
              if (!_savedPages(store).contains(e.$1))
                ListTile(leading:Icon(e.$2.$3),title:AstraText(e.$2.$2,role:'nav'),
                  onTap:(){Navigator.pop(ctx);select(e.$1);}),
          for (final row in [
            (Icons.search, '搜索或粘贴链接', 4),
            (Icons.movie_outlined, '热门视频', 11),
            (Icons.video_library_outlined, '直播回放', 8),
            (Icons.history, '观看历史', 5),
            (Icons.settings_outlined, '设置', 6),
          ])
            ListTile(
              leading: Icon(row.$1),
              title: AstraText(row.$2,role:'nav'),
              onTap: () {
                Navigator.pop(ctx);
                select(row.$3);
              },
            ),
          ListTile(leading:const Icon(Icons.playlist_add),title:const AstraText('批量关注'),
            onTap:(){
              Navigator.pop(ctx);
              unawaited(_batch());
            }),
          ListTile(leading:const Icon(Icons.playlist_remove),title:const Text('批量取消关注'),
            onTap:store.favorites.isEmpty?null:(){
              Navigator.pop(ctx);
              unawaited(_batch(remove:true));
            }),
          ListTile(leading:const Icon(Icons.file_download_outlined),title:const Text('选择关注并导出'),
              onTap:store.favorites.isEmpty?null:() {
                Navigator.pop(ctx);
                final overlay=navigator.currentState?.overlay?.context;
                if(overlay!=null) unawaited(_exportFollows(overlay,s));
              }),
          if (s.desktop!=null && store.preference('enableNewWindowPlay')!=false)
            ListTile(leading:const Icon(Icons.open_in_new),title:const AstraText('新建独立播放窗口'),onTap:(){
              Navigator.pop(ctx);
              unawaited(_openDesktop(context,s));
            }),
          ListTile(
            leading: const Icon(Icons.folder_open),
            title: const Text('打开本地视频'),
            onTap: () {
              Navigator.pop(ctx);
              pick(context);
            },
          ),
        ],
      ),
    );
  }

  Future<bool> _batch({bool remove=false,Set<String>? selected}) async {
    final ctx=navigator.currentState?.overlay?.context;
    if (ctx==null || !ctx.mounted) return false;
    final changed=await _organize(ctx,s,rooms:remove?store.favorites:null,remove:remove,selected:selected);
    if (mounted && changed) setState((){});
    return changed;
  }
  Future<void> pick(BuildContext ctx) async {
    try {
      final file = await s.openFile();
      if (file != null && mounted) await open(file);
    } catch (_) {
      if (ctx.mounted) notice(ctx, '无法打开所选文件');
    }
  }

  FollowRoom card(Room r, RoomNotes? annotations, String? audience) {
    final labels = annotations == null ? store.tagsFor(r.id) : annotations.labels[r.id.key] ?? const <String>[];
    final note = annotations == null ? store.note(r.id) : annotations.notes[r.id.key] ?? '';
    return FollowRoom(
      id: r.id.key,
      host: r.name,
      title: [
        if (note.isNotEmpty) note,
        if (labels.isNotEmpty) labels.join(' · '),
        r.title,
      ].join('  '),
      platform:
          s.catalog.all.where((v) => v.id == r.id.source).firstOrNull?.title ??
          r.id.source,
      lane: switch (r.status) {
        Broadcast.offline || Broadcast.unknown => FollowLane.offline,
        Broadcast.replay => FollowLane.recorded,
        _ => FollowLane.live,
      },
      audience:audience,
      visibleCover:_VisibleCover(s.covers,r.cover,480,refreshable:r.status==Broadcast.live),
      visibleAvatar:_portraitImage(s.covers,r.avatar,28),
      elapsed:_elapsedFor(r),startedAt:r.started,
    );
  }

  String _activeView='',_followSearch='';
  bool _specialOnly=false;
  KeywordScope _followField=KeywordScope.all;
  bool _announcedRefresh=false;
  void _followsChanged() {
    if (!mounted) return;
    setState(() {});
    if (_announcedRefresh || tab!=0 || navigator.currentState?.canPop()!=false) return;
    _announcedRefresh=true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && tab==0 && navigator.currentState?.canPop()==false) {
        widget.onPresented?.call(true);
      } else {
        _announcedRefresh=false;
      }
    });
  }
  late final work=FollowWork(store,FollowRefresh(s.catalog,store),
      change:_followsChanged,
      observed:(quiet){
        final revision=s.agenda.revision;
        return (room) {
          s.agenda.observed(room,revision);
          s.alerts?.observed(room,quiet:quiet);
        };
      },
      message:_backupNotice);
  @override
  void dispose() {
    _deck?.dispose();
    for (final node in _tvRail) { node.dispose(); }
    _shelfFocus.dispose();
    _tvBody.dispose();
    _updateTimer?.cancel();
    lifecycle.dispose();
    _return?.cancel();
    shared?.cancel();
    unawaited(_openAlert?.cancel());
    unawaited(_openRecordings?.cancel());
    work.dispose();
    s.desktop?.confirm=null;
    s.desktop?.records=null;
    s.control.detach();
    s.agenda.dispose();
    s.backups.dispose();
    _coversTimer?.cancel();
    _dock.dispose();
    s.disposeCapture?.call();
    s.discardStandby();
    _displayRates.dispose();
    if (s.recorder.owner) _exitTimer.dispose();
    s.covers.dispose();
    unawaited(s.recorder.dispose());
    super.dispose();
  }

  void _refreshMini() {
    final state=playback.currentState;
    if (mounted && _dock.active && state!=null && state.mounted) state._syncDock();
  }
  Future<void> refresh()=>work.request();

  Map<_SettingsArea,List<Widget>> _settingsSections(BuildContext ctx) {
    Widget flag(
      String key,
      String label,
      IconData icon, {
      bool defaultValue = false,
    }) => SwitchListTile(
      key:ValueKey(key),title: AstraText(label),
      secondary: Icon(icon),
      value: store.preference(key) as bool? ?? defaultValue,
      onChanged:(b) {
        setState(()=>store.setPreference(key,b));
        if(key=='autoPip' || key=='pipChat' || key=='enableBackgroundPlay') _refreshMini();
        if(key=='enableBackgroundPlay' && b) unawaited(_offerBackgroundCheck(ctx,s));
      },
    );
    return {
      _SettingsArea.appearance:[
        ListTile(leading:const Icon(Icons.translate),title:const AstraText('语言'),
          subtitle:Text(_currentLanguage(ctx,store)),trailing:const Icon(Icons.chevron_right),
          onTap:() async {
            if (await _chooseLanguage(ctx,store,false) && mounted) setState((){});
          }),
        ..._appearanceControls(ctx),
        ListTile(
          leading:const Icon(Icons.wallpaper),title:const AstraText('背景设置'),
          subtitle:const Text('图片、视频、纯色与渐变'),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>_wallpaperSettings(ctx),
        ),
      ],
      _SettingsArea.navigation:[
        ListTile(leading:const Icon(Icons.tv),title:const AstraText('界面模式'),
          subtitle:const Text('仅应用于本机'),
          trailing:DropdownButton<String>(value:store.interfaceChoice,
            items:[for (final opt in _layoutNames.entries) DropdownMenuItem(value:opt.key,child:Text(opt.value))],
            onChanged:(mode) {
              if (mode == null) return;
              store.setPreference('uiMode',mode);
              setState(() {
                _loadInterface();
              });
            })),
        _cardEntry(ctx),
        flag('enableMultiView','多画面',Icons.view_quilt_outlined,defaultValue:true),
        _HomePagesEditor(store),
        ListTile(leading:const Icon(Icons.view_list_outlined),title:const AstraText('分页设置'),
          subtitle:const Text('关注和列表的每页数量、跳页与刷新方式'),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>_followSettings(ctx)),
        ..._layoutControls(ctx),
      ],
      _SettingsArea.playback:[
        SwitchListTile(secondary:const Icon(Icons.hd_outlined),title:const Text('B 站优先原画源'),
          subtitle:const Text('只对平台返回的原画线路排序，保留其他线路。实际码率和转码情况以平台为准。'),
          value:store.preference('bilibiliPreferRaw')==true,
          onChanged:(v)=>setState(()=>store.setPreference('bilibiliPreferRaw',v))),
        ..._playbackMemory(ctx,store,false,(){if(mounted) setState((){});}),
        _fitControl(ctx,store,false,(_){if(mounted) setState((){});}),
        flag('mirror','水平镜像',Icons.flip),
        flag('enableFullScreenDefault','进入直播间自动全屏',Icons.fullscreen),
        if(s.desktop!=null)
          flag('livePlayDesktopSplitPickers','桌面宽屏分开显示画质与线路',Icons.splitscreen),
        flag('livePlayChatCollapsed','宽屏默认收起聊天栏',Icons.view_sidebar_outlined),
        if (s.screen!=null)
          flag('showCellularWarning','移动数据提醒',Icons.signal_cellular_alt,defaultValue:true),
        for (final option in [
          ('preferResolution','首选画质'),
          if (s.screen!=null) ('preferResolutionCellular','移动网络首选画质'),
        ])
          ListTile(leading:const Icon(Icons.hd_outlined),title:Text(option.$2),
            subtitle:Text(preferenceRules[option.$1]!.normalize(store.preference(option.$1)).toString()),
            onTap:() async {
              final choices=preferenceRules[option.$1]!.choices!;
              final picked=await _systemChoice(ctx,false,option.$2,choices);
              if (picked!=null && mounted) setState(()=>store.setPreference(option.$1,choices[picked]));
            }),
        if (s.screen!=null) ListTile(leading:const Icon(Icons.stay_primary_portrait),title:const Text('竖屏直播和全屏方向'),
          subtitle:const Text('自适应高度、手势、方向和聊天布局'),onTap:()=>_portraitChoices(ctx,s)),
        flag('livePlayWideFooter','宽屏视频下方显示信息栏',Icons.view_agenda_outlined,defaultValue:true),
        ListTile(leading:const Icon(Icons.access_time),title:const Text('播放信息显示'),
          subtitle:const Text('时间、电池、当前视频输入速率和显示位置'),onTap:()=>_hudOptions(ctx,s)),
        flag(
          'keepOn',
          '播放时保持屏幕常亮',
          Icons.brightness_6_outlined,
          defaultValue: true,
        ),
        ..._decoderPreferences(ctx),
        _audioDefaults(ctx,s,(){if(mounted) setState((){});}),
        flag('livePlayRewind','直播回退（下次进房生效）',Icons.replay),
        if(s.diskRewind && store.preference('livePlayRewind')==true)
          ListTile(leading:const Icon(Icons.storage),title:const Text('单场磁盘缓存预算'),
            subtitle:Text((store.preference('livePlayRewindMiB')??1024).toString()+' MiB · 采样期间可能短时超出'),
            onTap:() async {
              await _rewindLimit(ctx,s);
              if (mounted) setState((){});
            }),
        ListTile(
          leading: const Icon(Icons.video_settings),
          title: const AstraText('优先视频编码'),
          trailing: DropdownButton<String>(
            value:store.playbackCodec,
            items: [
              for (final codec in videoCodecs.entries)
                DropdownMenuItem(value: codec.key, child: Text(codec.value)),
            ],
            onChanged: (v) {
              if (v != null)
                setState(() => store.setPreference('preferredVideoCodec', v));
            },
          ),
        ),
        flag('livePlayLongPressSwitchRoom','长按直播画面切换房间',Icons.touch_app),
        if(s.screen!=null) flag('livePlayRightEdgeSwitchRoom','从画面右边缘左滑换台',Icons.swipe_left),
        flag('livePlayPickersInVideo','画质和线路固定在画面',Icons.tune),
        flag('detailedLines', '显示详细线路信息', Icons.route),
        flag('autoRecover', '播放失败时自动恢复', Icons.sync, defaultValue: true),
        if (const {'android','ios'}.contains(s.operatingSystem)) ...[
          flag('allowAudioMixing','与其他应用同时播放音频',Icons.library_music_outlined),
          flag('enableBackgroundPlay','后台继续播放',Icons.play_circle_outline),
          if(s.alerts case final BackgroundAccess access)
            ListTile(leading:const Icon(Icons.battery_charging_full),title:const Text('后台播放检查'),
                subtitle:const Text('通知、后台限制、电池优化与流量节省'),
                onTap:()=>Navigator.push(ctx,MaterialPageRoute<void>(builder:(_)=>_BackgroundCheck(access,store)))),
          if (store.preference('enableBackgroundPlay')==true) ...[
            flag('backgroundAudioOnly','后台仅播放音频',Icons.headphones),
            flag('backgroundPauseDanmaku','后台暂停接收弹幕',Icons.speaker_notes_off_outlined),
          ],
        ],
        if (s.operatingSystem=='android') ...[
          flag('enableAsmrSleepMode','新直播间自动助眠',Icons.bedtime_outlined),
          if (store.preference('enableAsmrSleepMode')==true)
            ListTile(leading:const Icon(Icons.timer_outlined),title:const AstraText('自动助眠播放时长'),
              subtitle:Text((store.preference('asmrSleepMinutes')??60).toString()+' 分钟 · 仅音频播放，到时暂停'),
              onTap:() async {
                final current=preferenceRules['asmrSleepMinutes']!.normalize(store.preference('asmrSleepMinutes')) as int;
                final value=await _durationPicker(ctx,title:'自动助眠播放时长',initial:current);
                if (mounted && value!=null && value>0) setState(()=>store.setPreference('asmrSleepMinutes',value));
              }),
        ],
        if (_dock.available) ...[
          flag('floatPlay','返回列表后继续小窗播放',Icons.picture_in_picture_alt_outlined),
          _miniSettings(ctx,s,(){
            _refreshMini();
            if (mounted) setState(() {});
          }),
        ],
        if (s.window.canFloat || _dock.available) ...[
          if (s.desktop==null && s.window.canFloat) flag('autoPip', '播放中离开应用时进入小窗', Icons.picture_in_picture_alt),
          if (s.desktop==null) flag(
            'pipPause',
            '关闭小窗后暂停播放',
            Icons.pause_circle_outline,
          ),
          flag('pipChat', '小窗中显示弹幕', Icons.chat_bubble_outline,defaultValue:true),
          ListTile(leading:const Icon(Icons.tune),title:const Text('小窗弹幕样式和密度'),
            trailing:const Icon(Icons.chevron_right),onTap:() async {
              await _openPipAppearance(ctx,store);
              _refreshMini();
              if (mounted) setState(() {});
            }),
        ],
      ],
      _SettingsArea.chat:[
        _ChatSample(s),
        ..._chatControls(ctx,store,() {
          playback.currentState?._syncChatOptions();
          if (mounted) setState((){});
        }),
        _fontButton(ctx,true),
        ..._renderOptions(ctx,s,() {
          playback.currentState?._syncChatOptions();
          if (mounted) setState((){});
        },tv:false),
        ..._giftRows(ctx,store,() {
          playback.currentState?._readGifts();
          if (mounted) setState((){});
        }),
        ListTile(leading:const Icon(Icons.tune),title:const Text('弹幕样式模板'),
          subtitle:const Text('精简、舒适、密集或我的模板'),
          onTap:() async {
            if (await _chooseLook(ctx,s) && mounted) setState((){});
          }),
        SwitchListTile(secondary:const Icon(Icons.forum_outlined),title:const AstraText('YouTube 显示全部聊天'),
          subtitle:const Text('下次连接时优先使用全部聊天，未提供时使用平台默认视图'),
          value:store.preference('youtubeShowAllChat')==true,
          onChanged:(v)=>setState(()=>store.setPreference('youtubeShowAllChat',v))),
        ListTile(
          leading:const Icon(Icons.auto_awesome_outlined),
          title:const AstraText('本地互动'),
          subtitle:const Text('弹幕样式、常用语、模拟礼物和记录'),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>Navigator.push(ctx,MaterialPageRoute<void>(builder:(_)=>Scaffold(
            body:SafeArea(child:_LocalTools(s,LocalInteraction(store),null,null))))),
        ),
        ListTile(
          leading:const Icon(Icons.shield_outlined),
          title:const AstraText('弹幕屏蔽'),
          subtitle:const Text('关键词、用户和相似弹幕'),
          trailing:const Icon(Icons.chevron_right),
          onTap:() => Navigator.push(ctx,MaterialPageRoute<void>(builder:(_) => _Shield(s))),
        ),
      ],
      _SettingsArea.capture:[
        if(s.alerts!=null)
          ListTile(leading:const Icon(Icons.notifications_active_outlined),
            title:const AstraText('开播提醒'),subtitle:const Text('选择房间、标签和后台检查方式'),
            onTap:()=>Navigator.of(ctx,rootNavigator:true).push(MaterialPageRoute<void>(
              builder:(_)=>_AlertsPage(s)))) ,
        ListTile(leading:const Icon(Icons.fiber_manual_record_outlined),title:const AstraText('录制设置'),
          subtitle:const Text('录制弹幕、保存礼物、文件上限与 MP4 转封装'),
          onTap:()=>_openRecordOptions(ctx,s)),
        ListTile(
          leading:const Icon(Icons.event_available_outlined),
          title:const Text('观看计划'),
          subtitle:const Text('每日定时、倒计时打开和开播插播'),
          trailing:const Icon(Icons.chevron_right),
          onTap:() => _watchPlans(ctx,s),
        ),
      ],
      _SettingsArea.accounts:[
        ListTile(leading:const Icon(Icons.manage_accounts_outlined),
          title:const AstraText('平台账号'),subtitle:const Text('登录、续期和切换哔哩哔哩账号'),
          trailing:const Icon(Icons.chevron_right),onTap:() => s.manageAccounts(ctx)),
        if (_settingsPage.currentState?.query.isNotEmpty==true)
          for (final site in s.accountSites.entries)
            ListTile(leading:const Icon(Icons.person_outline),
              title:Text(site.value+'账号'),subtitle:Text('账号管理 · '+site.key+
                (site.key=='bilibili'?' · B站 · 扫码登录':site.key=='douyu'?' · 登录续期':' · 平台登录')),
              trailing:const Icon(Icons.chevron_right),onTap:()=>s.manageSite(ctx,site.key)),
        ListTile(
          leading:const Icon(Icons.history),
          title:const AstraText('本地观看记录'),
          subtitle:const Text('开始和停止事件，仅保存在本机'),
          trailing:const Icon(Icons.chevron_right),
          onTap:() => Navigator.push(ctx,MaterialPageRoute<void>(builder:(route) => Scaffold(
            body:SafeArea(child:_WatchHistory(s,open,() => Navigator.pop(route),() {
              Navigator.pop(route);
              select(1);
            },journal:true)),
          ))),
        ),
      ],
      _SettingsArea.platforms:[
        if(store is TagLibrary)
          ListTile(leading:const Icon(Icons.label_outline),title:const Text('标签管理'),
              subtitle:const Text('新建、排序、调整成员和备注'),
              onTap:()=>_manageLabels(ctx,s,work)),
        ListTile(leading:const Icon(Icons.groups_outlined),title:const AstraText('观看数据与排行口径'),
          subtitle:Text(store.preference('preferRealOnlineCounts')==true?'在线人数优先':'平台热度优先'),
          onTap:()=>_audienceOptions(ctx,s,(){if(mounted)setState((){});})),
        ListTile(leading:const Icon(Icons.translate),title:const AstraText('Twitch 语言筛选'),
          subtitle:Text(_languageCaption(store)),trailing:const Icon(Icons.chevron_right),
          onTap:()=>_twitchFilter(ctx,store,(){if(mounted)setState((){});})),
        flag('hideEmptyFavoritePlatforms','关注页隐藏当前分类为空的平台',Icons.filter_alt_outlined),
        ListTile(leading:const Icon(Icons.sync),title:const Text('关注分页与刷新'),
          subtitle:const Text('分页方式、自动刷新、触发条件和并发'),
          onTap:()=>_followSettings(ctx)),
        ListTile(leading:const Icon(Icons.view_list_outlined),title:const Text('平台显示与排序'),
          subtitle:Text('已显示 '+_SiteOrder(s).shown.length.toString()+' 个平台'),
          onTap:() async {
            await _platformList(ctx,s);
            if (mounted) setState((){});
          }),
        flag('showUnplayableInDiscover','显示受限和轮播房间',Icons.visibility_outlined),
        ListTile(leading:const Icon(Icons.public),title:const AstraText('首选直播平台'),
          subtitle:Text(_siteTitle(s,_SiteOrder(s).preferred)),
          trailing:const Icon(Icons.chevron_right),onTap:() async {
            final sites=_SiteOrder(s).visible;
            final value=await _systemChoice(ctx,false,'首选直播平台',[for(final site in sites) site.title]);
            if (mounted && value!=null) setState(()=>store.setPreference('defaultSource',sites[value].id));
          }),
        ListTile(
          leading:const Icon(Icons.switch_video_outlined),
          title:const Text('自动换台与轮播'),
          subtitle:const Text('关注列表、备用来源和轮播顺序'),
          trailing:const Icon(Icons.chevron_right),
          onTap:() => _autoSettings(ctx,s),
        ),
      ],
      _SettingsArea.television:[
        if(s.guide case final GuideSubscriptions subscriptions)
          ListTile(leading:const Icon(Icons.sync),title:const AstraText('同步全部网络来源'),
            subtitle:Text(subscriptions.syncReport??'播放列表和节目单，不包含本地文件'),
            onTap:() async {
              if(_syncingSources) return;
              _syncingSources=true;
              try {
                notice(ctx,'正在同步播放列表和节目单');
                await subscriptions.syncSources(manual:true);
                if(ctx.mounted) notice(ctx,subscriptions.syncReport??'同步已结束');
              } catch (_) {
                if(ctx.mounted) notice(ctx,'部分来源同步失败，已保留原数据');
              } finally {
                _syncingSources=false;
                if(mounted) setState((){});
              }
            }),
        ListTile(
          leading: const Icon(Icons.playlist_play),
          title: const Text('IPTV 播放列表'),
          onTap: () async {
            await s.manageTv(ctx);
            if (mounted) setState(() {});
          },
        ),
      ],
      _SettingsArea.backup:[
        ListTile(leading:const Icon(Icons.playlist_add),title:const AstraText('批量关注'),
            subtitle:const Text('粘贴链接、房号、文本或 JSON'),
            onTap:() async {if (await _organize(ctx,s) && mounted) setState((){});}),
        ListTile(leading:const Icon(Icons.playlist_remove),title:const Text('批量取消关注'),
          onTap:store.favorites.isEmpty?null:() async {
            if(await _organize(ctx,s,rooms:store.favorites,remove:true) && mounted) setState((){});
          }),
        ListTile(leading:const Icon(Icons.file_download_outlined),title:const Text('选择关注并导出'),
          subtitle:const Text('按主播、平台、标签或房间标题筛选'),
          onTap:store.favorites.isEmpty?null:()=>_exportFollows(ctx,s)),
        if (!s.recorder.owner) const ListTile(title:Text('请在主窗口管理备份和同步')),
        if (s.recorder.owner) for(final option in transferOptions.indexed)
          ListTile(leading:Icon(option.$1<2?Icons.file_open_outlined:option.$1<5?Icons.file_download_outlined:
            option.$1==5?Icons.cloud_outlined:Icons.devices),title:AstraText(option.$2),
            subtitle:switch(option.$1) {
              0=>const Text('从文件恢复，预览后可仅导入关注与分区'),
              3=>Text(s.desktop==null?'本地备份，选择是否包含设置':'本地备份，选择备份目录与内容'),
              5=>const Text('远程备份、恢复和自动备份'),
              6=>const Text('连接电脑、手机或同步 TV 数据'),
              _=>null,
            },
            trailing:const Icon(Icons.chevron_right),onTap:() async {
              await s.transferItem(ctx,option.$1);
              if (mounted) setState((){
                _loadInterface();
                background=s.wallpapers.current();
              });
            }),
      ],
      _SettingsArea.remote:[
        ListTile(
          leading:const Icon(Icons.settings_remote_outlined),
          title:const Text('播放遥控'),
          subtitle:const Text('局域网配对、屏幕共享、镜像与浏览器遥控'),
          onTap:() => s.showRemote(ctx),
        ),
      ],
      _SettingsArea.general:[
        if (s.covers case final ManagedCovers pool) ...this._cacheActions(ctx,pool),
        if (store is WatchJournal)
          ListTile(leading:const Icon(Icons.history),title:const AstraText('观看历史上限'),
            subtitle:Text(_historyLimitLabel(store)),trailing:const Icon(Icons.chevron_right),
            onTap:() async {
              if (await _historyCapacity(ctx,s) && mounted) setState((){});
            }),
        if (_displayRates.enabled) ...[
          _rateMode(ctx,s,false,()=>setState((){})),
          _matchRate(ctx,s,false,()=>setState((){})),
        ],
        if (s.desktop!=null) ..._desktopPreferences(ctx),
        if (s.recorder.owner) _ExitControl(_exitTimer,tv:false,
            homeOnly:s.desktop==null && s.operatingSystem!='android'),
        flag(
          'detectClipboardRooms',
          '返回应用时识别剪贴板直播链接',
          Icons.content_paste_search,
        ),
        ListTile(leading:const Icon(Icons.folder_open_outlined),title:const AstraText('下载目录'),
          subtitle:Text('更新包 · '+s.releases.storage.label,maxLines:2,overflow:TextOverflow.ellipsis),
          onTap:() async {if (await _downloadFolder(ctx,s) && mounted) setState((){});}),
        if (s.releases.storage.custom)
          ListTile(leading:const Icon(Icons.folder_off_outlined),title:const AstraText('恢复默认下载目录'),
            subtitle:const Text('保留已下载的文件'),
            onTap:() async {if (await _downloadFolder(ctx,s,reset:true) && mounted) setState((){});}),
        ListTile(leading:const Icon(Icons.dns_outlined),title:const Text('网络与代理'),
          subtitle:const Text('分别配置应用和视频播放的 HTTP 代理'),
          onTap:()=>_networkSettings(ctx,s)),
      ],
      _SettingsArea.about:[
        ListTile(key:const ValueKey('about'),
          leading: const Icon(Icons.system_update_alt),
          title:const Text('检查与安装更新'),
          subtitle:const Text('在线更新、自动检查更新、版本历史和安装包校验'),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>_versions(ctx,s),
        ),
        ListTile(leading:const Icon(Icons.history),title:const AstraText('版本历史'),
          onTap:()=>_versions(ctx,s,history:true)),
        ListTile(leading:const Icon(Icons.open_in_new),title:const Text('打开 GitHub 发布页'),
          onTap:()=>_visitRelease(ctx,s,Uri.parse('https://github.com/wzgrx/PureLive/releases'))),
        ListTile(leading:const Icon(Icons.article_outlined),title:const Text('开源许可'),
          onTap:()=>showLicensePage(context:ctx,applicationName:'PureLive Astra',useRootNavigator:false)),
        ListTile(leading:const Icon(Icons.receipt_long_outlined),title:const AstraText('日志管理'),
          onTap:()=>_diagnostics(ctx,s)),
        ListTile(leading:const Icon(Icons.data_object),title:const AstraText('本地配置预览'),
          onTap:()=>_diagnostics(ctx,s,config:true)),
      ],
    };
  }

  Widget bar(
    BuildContext ctx,
    String title,
    Widget child, {
    List<Widget> actions = const [],
  }) => Column(
    children: [
      AstraHomeHeader(child:SizedBox(
        height: 58,
        child: Row(
          children: [
            if (tab > 3 && !tv)
              IconButton(
                tooltip:ClientWords.of(ctx,'返回首页'),
                onPressed: () => select(_landing),
                icon: const Icon(Icons.arrow_back),
              )
            else
              const SizedBox(width: 16),
            Expanded(
              child: AstraText(title,role:'nav',maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(ctx).textTheme.titleLarge),
            ),
            ...actions,
            IconButton(
              tooltip:ClientWords.of(ctx,'菜单'),
              onPressed: () => menu(ctx),
              icon: const Icon(Icons.more_horiz),
            ),
          ],
        ),
      )),
      Expanded(child: child),
    ],
  );
  Widget body(BuildContext ctx, ValueChanged<bool> bulk) {
    if (tv && tab>=13 && tab<=22) {
      final pane=_TvPane.values.firstWhere((e)=>e.id==tab);
      return _TvMedia(s,pane,open,_toMenu,_shelfFocus,
          key:_mediaPane,deck:pane.section==_TvMode.music?_music:null);
    }
    switch (tab) {
      case 1:
        return bar(ctx, '热门', _Browser(s, open,key:ValueKey(store.preference('defaultSource'))),
            actions:[IconButton(tooltip:ClientWords.of(ctx,'热门视频'),onPressed:_popularVideos,icon:const Icon(Icons.movie_outlined))]);
      case 2:
      case 12:
        return bar(ctx,tab==12?'已关注分区':'分区',
            _Categories(s,open,key:_areas,startSaved:tab==12));
      case 3:
        if (!s.recorder.owner) {
          return bar(ctx,'录制中心',const Center(child:Text('请在主窗口管理录制和计划任务')));
        }
        return bar(
          ctx,
          '录制中心',
          _Records(s, open, () => select(1)),
          actions: [
            IconButton(
              tooltip: '打开本地视频',
              icon: const Icon(Icons.folder_open),
              onPressed: () => pick(ctx),
            ),
            IconButton(
              tooltip: '录制设置',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => _recordSettings(ctx, s),
            ),
          ],
        );
      case 5:
        return _WatchHistory(s,open,tv?_toMenu:()=>select(_landing),()=>select(1),
          key:tv?_tvHistory:null,tvFocus:tv?_shelfFocus:null);
      case 9:
        return _TvChannels(s,open,_toMenu,_shelfFocus);
      case 6:
        return _SettingsWorkspace(key:_settingsPage,sections:_settingsSections,find:_findSettings,exit:()=>select(_landing));
      default:
        final order = RoomOrdering.read(store);
        final audience = AudienceDisplay(store);
        final rooms = order.sorted(store,'favorites',store.favorites);
        final metadata = store;
        final annotations = metadata is FollowNotes && rooms.isNotEmpty
            ? (metadata as FollowNotes).loadFollowNotes() : null;
        final byKey = {for (final r in rooms) r.id.key: r};
        final scope = work.views[_activeView]?.resolve(store).map((id)=>id.key).toSet();
        final query = _followSearch.toLowerCase();
        bool matches(Room r) {
          if (scope!=null && !scope.contains(r.id.key)) return false;
          final labels = annotations?.labels[r.id.key] ?? const <String>[];
          if (_specialOnly && !labels.contains(order.special)) return false;
          return query.isEmpty || _followField.text(r,extra:[...labels,annotations?.notes[r.id.key]??'']).contains(query);
        }
        return FollowingView(
          key:tv ? _tvFollow : null,
          onGoLeft:tv ? _toMenu : null,
          rooms: [for (final r in rooms) card(r,annotations,audience.caption(r,order:order.order('favorites')))],
          onSearch: search,
          onOpen: (r) => open(byKey[r.id]!),
          onOpenFrom: (r,visible) => open(byKey[r.id]!,
              origin:visible.map((key)=>byKey[key]).whereType<Room>()),
          onRoomMenu: (r) async {
            _RelatedOrigin? group;
            final next=await _details(ctx,s,byKey[r.id]!,onGroup:(v)=>group=v);
            if(!mounted) return;
            setState((){});
            if(next!=null) await open(next,origin:group);
          },
          onRefresh: refresh,
          pageSize:_followPageSize(rooms.length),
          sizeOptions:_pageOptions(store),
          onSize:store.preference('page_show_size_selector')==false?null:
              (n)=>setState(()=>store.setPreference('favoritePageSize',n)),
          jump:store.preference('page_show_goto_button')!=false,
          tools:_openRefresh,
          orderName:order.order('favorites').title,
          onSort:(items) async {
            if(await _roomOrder(ctx,s,'favorites',items,specialOnly:_specialOnly,
                toggleSpecial:()=>_specialOnly=!_specialOnly,filter:_followSearch,
                setFilter:(v,scope){_followSearch=v;_followField=scope;}) && mounted) setState((){});
          },
          hideEmpty:store.preference('hideEmptyFavoritePlatforms')==true,
          siteBadge:(label){
            final site=s.catalog.all.where((item)=>item.title==label).firstOrNull;
            return site==null?null:_SiteBadge(site);
          },
          pickSite:_favoritePlatforms,
          group:[if (_activeView.isNotEmpty) _activeView,if (_specialOnly) '特别关注',
            if (query.isNotEmpty) _followSearch].join(' · '),
          groupKeys:scope==null && !_specialOnly && query.isEmpty ? null :
              {for (final r in rooms) if (matches(r)) r.id.key},
          exitFilter:()=>setState((){_activeView='';_specialOnly=false;_followSearch='';}),
          targetWidth:_cardWidth(ctx),
          cardOptions:()=>_cardSettings(ctx),
          pageChanged:(ids,category){
            if (store.preference(category?'refreshFavoriteOnCategoryChange':'refreshFavoriteOnPageChange')==true) {
              unawaited(work.request(only:{for(final room in rooms) if(ids.contains(room.id.key)) room.id},visible:false));
            }
          },
          onUnfollow:(ids)=>_batch(remove:true,selected:ids),
          onTags: (ids, {required remove}) => tag(ctx, ids, remove: remove),
          onBulkChanged: bulk,
          onMenu: () => menu(ctx),
          style:_styleFor(ctx,s),
          horizontal:_metric(store,'crossAxisSpacing'),
          vertical:_metric(store,'mainAxisSpacing'),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme=_clientTheme(context);
    final scheme=theme.colorScheme;
    final reading=_metric(store,'textScaleFactor');
    return MaterialApp(
      navigatorKey: navigator,
      navigatorObservers:[_dock],
      title: 'PureLive Astra',
      debugShowCheckedModeBanner: false,
      theme: theme,
      locale:ClientLanguage.selected(store.preference('language'))?.locale,
      supportedLocales:[for (final item in ClientLanguage.values) item.locale],
      localeListResolutionCallback:(locales,_)=>ClientLanguage.resolve(null,locales??const []).locale,
      localizationsDelegates:const [ClientWords.delegate,...GlobalMaterialLocalizations.delegates],
      builder:(ctx,child){
        final media=MediaQuery.of(ctx);
        final body=_dock.host(child!);
        return MediaQuery(data:media.copyWith(textScaler:reading==1?media.textScaler:
            _ReadingScale(media.textScaler,reading)),
            child:AstraActivityStyle(AstraActivityStyle.resolve(store.preference('loadingStyle')),
              child:Listener(onPointerDown:(event){
                _mouseBack(event);
                _displayRates.begin(event.pointer);
              },onPointerUp:(event)=>_displayRates.end(event.pointer),
              onPointerCancel:(event)=>_displayRates.end(event.pointer),
              child:NotificationListener<ScrollNotification>(onNotification:(event) {
                if (event is ScrollUpdateNotification && (event.scrollDelta??0)!=0) _displayRates.scroll();
                return false;
              },child:AstraTvEffects(
                zoom:tv && store.preference('tvFocusZoom')!=false,
                child:_TvAppearance(s,background,tv && s.television,s.captureLayer?.call(body)??body))))));
      },
      home: Builder(
        builder: (ctx) => PopScope(
          canPop: !_dock.active && tab == _landing && (!tv || !_inContent),
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            _stepHomeBack();
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Keep an opaque base even during route snapshots, resize and
              // image errors. Only the home scaffold itself is translucent.
              ColoredBox(color: scheme.surface),
              if (background != null) _WallpaperLayer(s,background!),
              Theme(
                data: theme,
                child: Builder(
                  builder: (c) {
                    final size = MediaQuery.sizeOf(c);
                    if (tv) return _tvHome(c,size);
                    if (tab==6) return body(c,(_){});
                    if (tab > 3 &&
                        size.width < 600 &&
                        size.height >= size.width)
                      return Scaffold(backgroundColor:background == null ? null : Colors.transparent,
                          body:SafeArea(child:body(c,(_) {})));
                    return AstraHomeShell(pages:_savedPages(store),multi:_allowWall,
                      showWallpaper:background != null,
                      motionWallpaper:background?.video!=null,
                      jumpEnabled:store.preference('page_show_scroll_top')!=false,
                      showLabels:store.preference('mobileNavigationLabels')!=false,
                      sideLabels:store.preference('desktopNavigationLabels')!=false,
                      wideBottom:store.preference('homeBottomBarOnWide')==true,
                      compact:store.preference('homeBottomBarCompact')==true,
                      autoHide:store.preference('homeNavigationAutoHide')==true,
                      glass:store.preference('liquidGlass')!=false,
                      frost:_metric(store,'liquidGlassFrost'),
                      index: tab,
                      onSelect: select,
                      body: body,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
