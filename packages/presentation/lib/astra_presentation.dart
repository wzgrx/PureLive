import 'dart:async';
import 'dart:collection' show ListBase, Queue;
import 'dart:ui' as ui;
import 'dart:math' as math;

import 'src/archive_position.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show debugPrint, listEquals, ValueListenable;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:flutter/gestures.dart' show PointerScrollEvent,PointerSignalEvent,kBackMouseButton;
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart' hide RoomOrder;
export 'package:purelive_astra_ui/purelive_astra_ui.dart' show ClientLanguage,ClientWords,AstraText,AstraIcons,AstraStateMark,AstraSiteMark,AstraActivity,AstraRemotePad,IncomingMirror,
        CompanionHostView,OfflineModelItem,OfflineModelPhase,RecordingSubtitleExportOptions,
        CaptionLayoutGeometry,CaptionAppearanceConfig,CaptionLineModel,StudioCaptionPhase,
        LiveCaptionOverlay,TvTranslationMenuDialog;

part 'src/flight.dart';
part 'src/frame_diagnostics.dart';
part 'src/overlay_comments.dart';
part 'src/overlay_art.dart';
part 'src/flight_ink.dart';
part 'src/portrait_flights.dart';
part 'src/gift_display.dart';
part 'src/chat_controls.dart';
part 'src/versions.dart';
part 'src/release_files.dart';
part 'src/release_notes.dart';
part 'src/diagnostics.dart';
part 'src/storage_controls.dart';
part 'src/desktop.dart';
part 'src/apple_commands.dart';
part 'src/guest_choices.dart';
part 'src/output_controls.dart';
part 'src/settings_workspace.dart';
part 'src/settings_search.dart';
part 'src/tag_manager.dart';
part 'src/appearance.dart';
part 'src/color_studio.dart';
part 'src/font_manager.dart';
part 'src/home_navigation.dart';
part 'src/pip_appearance.dart';
part 'src/chat_pictures.dart';
part 'src/receivers.dart';
part 'src/remote.dart';
part 'src/replay_navigation.dart';
part 'src/episodes.dart';
part 'src/tv_replay.dart';
part 'src/insights.dart';
part 'src/connection_controls.dart';
part 'src/highlight_summary.dart';
part 'src/wall.dart';
part 'src/tv_wall.dart';
part 'src/tv_room_tools.dart';
part 'src/wall_rotation.dart';
part 'src/wall_restore.dart';
part 'src/wall_chat.dart';
part 'src/wall_editor.dart';
part 'src/wall_switch.dart';
part 'src/wall_directory.dart';
part 'src/wall_lifecycle.dart';
part 'src/record.dart';
part 'src/record_playback.dart';
part 'src/record_library.dart';
part 'src/timeline.dart';
part 'src/video_captions.dart';
part 'src/archives.dart';
part 'src/douyu_archives.dart';
part 'src/popular_videos.dart';
part 'src/room_details.dart';
part 'src/related_rooms.dart';
part 'src/room_sharing.dart';
part 'src/share_inbox.dart';
part 'src/document_inbox.dart';
part 'src/stored_rooms.dart';
part 'src/guide.dart';
part 'src/television.dart';
part 'src/tv_back.dart';
part 'src/tv_sources.dart';
part 'src/tv_menu.dart';
part 'src/tv_welcome.dart';
part 'src/tv_media.dart';
part 'src/tv_video.dart';
part 'src/tv_profiles.dart';
part 'src/tv_discussion.dart';
part 'src/music_deck.dart';
part 'src/music_screen.dart';
part 'src/music_sources.dart';
part 'src/music_folders.dart';
part 'src/live_alerts.dart';
part 'src/background_guide.dart';
part 'src/backdrops.dart';
part 'src/tv_stations.dart';
part 'src/tv_shelf.dart';
part 'src/room.dart';
part 'src/chat_list.dart';
part 'src/room_rotation.dart';
part 'src/docked_room.dart';
part 'src/mini_player.dart';
part 'src/room_quality.dart';
part 'src/video_modes.dart';
part 'src/rewind.dart';
part 'src/video_input.dart';
part 'src/room_layout.dart';
part 'src/room_sound.dart';
part 'src/room_listening.dart';
part 'src/system_labels.dart';
part 'src/room_switch.dart';
part 'src/hud.dart';
part 'src/media_info.dart';
part 'src/directory.dart';
part 'src/collection_counts.dart';
part 'src/live_finder.dart';
part 'src/tv_editor.dart';
part 'src/areas.dart';
part 'src/custom_areas.dart';
part 'src/platform_list.dart';
part 'src/profile_routes.dart';
part 'src/link_tools.dart';
part 'src/link_actions.dart';
part 'src/shield.dart';
part 'src/marks.dart';
part 'src/auto_settings.dart';
part 'src/fallback.dart';
part 'src/room_sort.dart';
part 'src/audience_view.dart';
part 'src/history.dart';
part 'src/history_actions.dart';
part 'src/agenda.dart';
part 'src/agenda_tools.dart';
part 'src/agenda_targets.dart';
part 'src/exit_countdown.dart';
part 'src/display_rate.dart';
part 'src/batch.dart';
part 'src/follow_tools.dart';
part 'src/card_style.dart';
part 'src/sleep.dart';
part 'src/interaction.dart';
part 'src/local_style.dart';
part 'src/translation_bridge.dart';

class Services {
  const Services({
    required this.catalog,this.publicSource,
    required this.extractLinks,
    this.mediaForUri,this.handleLink,
    this.webSearch,
    this.qr,
    this.scanRoom,
    this.scanCompanion,
    required this.readFollowFile,
    required this.saveFollowFile,
    this.desktop,
    this.operatingSystem='',
    this.visitRoom,
    this.visitArea,
    this.visitTikTokDirectory,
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
    required this.localDevices,
    required this.control,
    required this.showRemote,this.showMirror,
    this.captureLayer,this.disposeCapture,
    required this.covers,
    required this.window,
    this.incoming = const Stream.empty(),
    this.incomingFiles=const Stream.empty(),this.inboxSignals=const Stream.empty(),
    this.importDocument,
    this.launcherSignals=const Stream.empty(),this.launcher,this.localizeSystem,
    this.chat = const {},
    required this.library,
    required this.guide,
    required this.player,
    required this.discardStandby,
    required this.recorder,
    this.recordingVisits,this.matchRecordingPositions,
    this.recordingPermission,
    required this.exportFile,
    required this.exportJournal,
    this.saveJournalText,this.saveJournalReport,
    required this.saveInteractions,
    this.software,
    this.detachedPlayer,
    this.diskRewind=false,
    required this.display,
    this.wallDisplay,
    required this.openFile,
    required this.transfer,
    required this.transferItem,
    this.hasPriorInstallation=false,
    required this.manageTv,
    required this.manageAccounts,
    required this.accountSites,
    required this.manageSite,this.accountPage,this.dataPage,
    required this.releases,
    required this.checkEndpoint,
    required this.saveDiagnostic,
    this.saveTranslation,
    required this.reportQr,
    required this.wallpapers,
    required this.receiveText,
    this.translation,
    this.television = false,
  });
  final Catalog catalog;
  final Source Function(String site)? publicSource;
  final Iterable<Uri> Function(String) extractLinks;
  final Room Function(Uri)? mediaForUri;
  final Future<bool> Function(BuildContext,Uri,LinkOperation,String,bool Function())? handleLink;
  final Future<Room?> Function(BuildContext,String,Uri)? webSearch;
  final Widget Function(String)? qr;
  final Future<String?> Function(BuildContext)? scanRoom;
  final Future<String?> Function(BuildContext)? scanCompanion;
  final Future<String?> Function() readFollowFile;
  final Future<bool> Function(String) saveFollowFile;
  final ReleaseChannel releases;
  final DesktopHost? desktop;
  final String operatingSystem;
  final Future<bool> Function(RoomId)? visitRoom;
  final Future<bool> Function(DirectoryArea)? visitArea;
  final Future<bool> Function(String)? visitTikTokDirectory;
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
  final Future<bool> Function(String text, {required bool srt})? saveTranslation;
  final Future<({Widget image,VoidCallback stop})> Function(String,{bool favorites}) reportQr;
  final WatchAgenda agenda;
  final ForegroundBackup backups;
  final Stream<List<CastTarget>> Function() receivers;
  final Future<bool> Function(BuildContext,String) localDevices;
  final MediaControls control;
  final Future<void> Function(BuildContext) showRemote;
  final Future<void> Function(BuildContext)? showMirror;
  final Widget Function(Widget)? captureLayer;
  final VoidCallback? disposeCapture;
  final Covers covers;
  final PlaybackWindow window;
  final Stream<String> incoming;
  final Stream<SharedDocument> incomingFiles;
  final Stream<void> inboxSignals;
  final Future<bool> Function(BuildContext,SharedDocument,String,bool Function(),ValueChanged<int>)? importDocument;
  final Stream<void> launcherSignals;
  final Future<void> Function(Map<String,String> labels)? localizeSystem;
  final Future<({String key,Room? room})?> Function(bool take)? launcher;
  final Recorder recorder;
  final Stream<void>? recordingVisits;
  final Future<Map<int,int>?> Function(BuildContext,RecordingSelection)? matchRecordingPositions;
  final Future<bool> Function()? recordingPermission;
  final Future<String?> Function(Uri) exportFile;
  final Future<bool> Function() exportJournal;
  final Future<bool> Function(String text)? saveJournalText,saveJournalReport;
  final Future<bool> Function(String) saveInteractions;
  final Map<String, LiveChat> chat;
  final Library library;
  final Guide guide;
  final Decoder Function() player;
  final void Function() discardStandby;
  final Decoder Function()? software,detachedPlayer;
  final bool diskRewind;
  final Widget Function(Decoder, BoxFit) display;
  final Widget Function(Decoder, BoxFit)? wallDisplay;
  final Future<Room?> Function() openFile;
  final Future<void> Function(BuildContext) manageTv, manageAccounts, transfer;
  final Map<String,String> accountSites;
  final Future<void> Function(BuildContext,String) manageSite;
  final Widget? Function(String path)? accountPage;
  final Widget? Function(String path)? dataPage;
  final Future<void> Function(BuildContext,int) transferItem;
  final bool hasPriorInstallation;
  final WallpaperShelf wallpapers;
  final Future<String?> Function(BuildContext) receiveText;
  final TranslationHost? translation;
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

// Only detached settings pages depend on this scope. Root settings
// receive the same state through their ordinary parent rebuild.
class _PreferenceScope extends InheritedWidget {
  const _PreferenceScope({required super.child});
  @override
  bool updateShouldNotify(_PreferenceScope oldWidget)=>true;
}

class PureClient extends StatefulWidget {
  const PureClient(this.services, {super.key, this.initial,this.onPresented});
  final ValueChanged<bool>? onPresented;
  final Services services;
  final Room? initial;
  @override
  State<PureClient> createState() => _ClientState();
}

// Feature extensions belong to the owning view, but only the State itself
// can notify Flutter. A late modal or platform callback cannot revive it.
mixin _ViewUpdates<T extends StatefulWidget> on State<T> {
  void _updateView(VoidCallback update) {
    if (mounted) setState(update);
  }
}

class _ClientState extends State<PureClient> with WidgetsBindingObserver,_ViewUpdates<PureClient> {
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
    final choice=await _systemChoice(ctx,true,ClientWords.of(ctx,'切换内容模式'),[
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
      _deck?.reloadLibrary();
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
  late bool _pendingWelcome=tv && s.recorder.owner && !_tvAcknowledged(store);
  bool _homeStarted=false;
  final navigator = GlobalKey<NavigatorState>();
  bool _mouseReturning=false;
  Future<void> _mouseBack(PointerDownEvent e) async {
    if (s.desktop==null || _mouseReturning || e.buttons!=kBackMouseButton) return;
    final nav=navigator.currentState;
    if (nav==null || !mounted) return;
    _mouseReturning=true;
    try {
      // A default tab can veto a route pop for a local filter or batch
      // edit, even though the root navigator has only one page.
      if (nav.canPop() || tab!=_landing || tv && _inContent || _dock.active ||
          tab==0 && _tvFollow.currentState?.editingSelection==true ||
          (tab==2 || tab==12) && _areas.currentState?.canStepBack==true ||
          tab==5 && _historyTab.currentState?._surface.currentState?.canStepBack==true) {
        await this._tvBackOwner(nav).maybePop();
      }
    } finally {_mouseReturning=false;}
  }
  final _areas = GlobalKey<_CategoryState>();
  final _settingsPage=GlobalKey<_SettingsWorkspaceState>();
  // The Navigator sees a pushed route immediately. Its modal scope and
  // PopScope handlers only exist after the first build. A second Back in
  // this gap must target that route, never fall through to platform exit.
  bool _deferBackUntilBuilt() {
    final route=_dock._top;
    if (route is! ModalRoute || !route.isCurrent || route.subtreeContext!=null) return false;
    final revision=_dock._routeRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision!=_dock._routeRevision || !route.isCurrent ||
          route.subtreeContext?.mounted!=true || _exitInProgress || this._tvEditorOwnsBack ||
          WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return;
      unawaited(route.navigator!.maybePop());
    });
    return true;
  }

  @override
  Future<bool> didPopRoute() async =>
      mounted && s.operatingSystem=='android' && _deferBackUntilBuilt();

  // A single Android Back dispatch must either unwind one home level or
  // present one question. A modal route owns its own subsequent Back.
  bool _promptingExit = false;
  DialogRoute<bool>? _homeExitPrompt;
  bool _exitInProgress = false;
  Future<void> _onHomeBack(BuildContext home) async {
    if (!mounted || _promptingExit || _exitInProgress ||
        ModalRoute.isCurrentOf(home) != true || this._tvEditorOwnsBack) return;
    final exitAtRail = tv && s.operatingSystem == 'android';
    if (_stepHomeBack(exitAtRail: exitAtRail)) {
      if (tv) store.recordEvent(SystemEvent.tvBackHome);
      return;
    }
    if (!exitAtRail) return;
    final origin=_tvRail.indexWhere((node)=>node.hasFocus);
    _promptingExit = true;
    try {
      store.recordEvent(SystemEvent.tvBackPrompt);
      final prompt = _homeExitPrompt = DialogRoute<bool>(
        context: home,
        builder: (dialog) => Dialog(
          backgroundColor: _tvPanel,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                AstraText('退出 PureLive？',style:_tvMenuHeading(dialog)),
                const SizedBox(height: 14),
                _TvRow('继续观看', () => Navigator.pop(dialog, false),translate:true,
                    autofocus:true,firstInPane:true,icon:AstraIcons.play),
                _TvRow('退出应用', () => Navigator.pop(dialog, true),translate:true,
                    icon: Icons.exit_to_app),
              ]),
            ),
          ),
        ),
      );
      final leave=await Navigator.of(home,rootNavigator:true).push<bool>(prompt);
      if (!mounted || !home.mounted || !tv || _exitInProgress ||
          ModalRoute.of(home)?.isCurrent!=true) return;
      if (leave == true) {
        await _exitPlayback(manual: true);
      } else {
        store.recordEvent(SystemEvent.tvBackDismissed);
      }
      if (mounted && tv && home.mounted && ModalRoute.of(home)?.isCurrent == true) {
        if (origin>=0 && _tvRail[origin].context!=null && _tvRail[origin].canRequestFocus) {
          _tvRail[origin].requestFocus();
        } else {
          _toMenu();
        }
      }
    } finally {
      _homeExitPrompt=null;
      _promptingExit = false;
    }
  }

  bool _stepHomeBack({bool exitAtRail = false}) {
    if (!mounted) return false;
    if (!tv && tab==0 && _tvFollow.currentState?.stepBack()==true) return true;
    // The rail selection changes synchronously, but the selected page
    // receives focus after layout. Back in between cancels that transfer,
    // without consulting the old page or opening the exit dialog.
    if (tv && _pendingContentFocus==_roomIntent) {
      _toMenu();
      return true;
    }
    if (tab==6 && _settingsPage.currentState!=null) { _settingsPage.currentState!.back();return true; }
    // An inactive panel can retain a folder, a query or an in-flight read.
    // The rail owns Back as soon as focus has left the content pane.
    if ((!tv || _inContent) && (tab==2 || tab==12) && _areas.currentState?.back()==true) return true;
    if (tab==5 && (!tv || _inContent) && _historyTab.currentState?._stepBack()==true) return true;
    if (_dock.active && tab==_landing) { _dock.close();return true; }
    if (tv && _inContent) {
      if (_mediaPane.currentState?.back()==true) return true;
      if (tab==0 && _tvFollow.currentState?.stepBack()==true) return true;
      _toMenu();
      return true;
    }
    if (exitAtRail || tab==_landing) return false;
    select(_landing);
    if (tv) _toMenu();
    return true;
  }

  final _tvFollow = GlobalKey<FollowingViewState>();
  final _historyTab=GlobalKey<_WatchHistoryState>();
  final _shelfFocus=FocusNode(debugLabel:'电视卡片区');
  final _tvRail = List.generate(_TvPane.values.length,(i) => FocusNode(debugLabel:'侧栏 $i'));
  final _tvBody = FocusScopeNode(debugLabel:'电视内容');
  bool _inContent = false,_railFocused=false;
  int? _pendingContentFocus;
  void _toMenu() {
    if (!mounted || !tv) return;
    _pendingContentFocus=null;
    final target=_tvRail[tab].context==null ? _landing : tab;
    final node=_tvRail[target];
    if (node.context?.mounted!=true || !node.canRequestFocus) return;
    // A second real press may arrive before the focus notification.
    // Give the rail ownership as soon as this transfer is requested.
    if (_inContent) setState(()=>_inContent=false);
    node.requestFocus();
  }
  void _intoPage(int next) {
    select(next);
    final request=_roomIntent;
    if (!_TvPane.values.any((entry)=>entry.id==next && entry.page)) return;
    _pendingContentFocus=request;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pendingContentFocus!=request) return;
      _pendingContentFocus=null;
      if (!mounted || !tv || request!=_roomIntent || tab != next || _tvBody.context == null ||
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
    // Grow within the existing rail bounds. At 960 dp a fixed 158 dp
    // leaves only 85 dp after the icon and splits words like Recordings.
    final railWidth=compact?62.0:(size.width*.20).clamp(158.0,185.0).toDouble();
    return Scaffold(backgroundColor:background == null ? null : Colors.transparent,body:SafeArea(
      child:Padding(padding:EdgeInsets.fromLTRB(margin,8,margin,8),child:Row(children:[
        SizedBox(width:railWidth,
          child:Focus(skipTraversal:true,canRequestFocus:false,onFocusChange:(value) {
            if (mounted && _railFocused!=value) setState(()=>_railFocused=value);
          },onKeyEvent:(_,e) {
            if (e is KeyUpEvent) return KeyEventResult.ignored;
            final slot = visible.indexWhere((e)=>_tvRail[e.id].hasFocus);
            if (slot < 0) return KeyEventResult.ignored;
            final key = e.logicalKey;
            if (e.synthesized) return KeyEventResult.ignored;
            if (key == LogicalKeyboardKey.arrowRight) {
              if (e is KeyDownEvent) _intoPage(visible[slot].id);
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
              final next = slot + (key == LogicalKeyboardKey.arrowUp ? -1 : 1);
              if (next >= 0 && next < visible.length) {
                // A newer rail command supersedes the previous page's
                // pending post-frame focus request, even within one frame.
                _pendingContentFocus=null;
                _tvRail[visible[next].id].requestFocus();
              }
              return KeyEventResult.handled;
            }
            if (key==LogicalKeyboardKey.arrowLeft) {
              _pendingContentFocus=null;
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },child:SingleChildScrollView(
            padding:const EdgeInsets.symmetric(vertical:4),
            child:Column(mainAxisSize:MainAxisSize.min,children:[
              for (final e in visible)
                _TvRow(e==_TvPane.mode?ClientWords.of(context,plan.mode.title,role:'nav')+' · '+
                    ClientWords.of(context,'切换'):ClientWords.of(context,e.title,role:'nav'),
                  () => _intoPage(e.id),key:ValueKey(e.key),icon:plan.icon(e),compact:compact,wrapTitle:true,
                  firstInPane:e==visible.first,focus:_tvRail[e.id],autofocus:e.id==tab,selected:e.id==tab && !_railFocused),
            ])))),
        SizedBox(width:compact ? 6 : 16),
        Expanded(child:FocusScope(node:_tvBody,onFocusChange:(value) {
          if (mounted && _inContent != value) setState(() => _inContent=value);
        },child:FocusTraversalGroup(child:KeyedSubtree(key:ValueKey(tab),child:body(context,(_) {}))))),
      ]))));
  }
  final _remoteQuery = GlobalKey<_LiveFinderState>();
  final _appleKeys=GlobalKey<_AppleKeysState>();
  late final AppLifecycleListener lifecycle;
  StreamSubscription<String>? shared;
  StreamSubscription<SharedDocument>? _documents;
  StreamSubscription<void>? _inboxSignals;
  Timer? _return;
  int? lastClipboard;
  bool occupied = false;
  final playback = GlobalKey<_Playing>();
  late final _dock=_RoomDock(this);
  late final _inbox=_ShareInbox(this);
  Future<void> checkInput({String? incoming}) async {
    _inbox.accept(incoming);
  }

  bool _available() {
    final nav = navigator.currentState;
    if (!mounted || _pendingWelcome || occupied || nav == null || _dock._moving || _exitInProgress ||
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) return false;
    final p = playback.currentState;
    return p == null ? !pushing && !nav.canPop() : p.canInterruptPlayback;
  }

  Future<void> _interrupt(Room target,AgendaDelivery deliver) async {
    if (!_available() || _openingWall || _dock.active) return;
    final p=playback.currentState;
    if(p==null) {
      await _openRoom(target,deliver:deliver);
    } else {
      deliver(() {
        if(!identical(playback.currentState,p) || !p.canInterruptPlayback) return false;
        p.interrupt(target);
        return true;
      });
    }
  }

  void _backupNotice(String message) {
    final ctx = navigator.currentState?.overlay?.context;
    if (mounted && ctx != null && ctx.mounted) notice(ctx,ClientWords.of(ctx,message));
  }

  bool _updateChecked=false;
  Timer? _updateTimer;
  ReleaseSnapshot? _waitingUpdate;
  int _checkVisit=0;

  void _manualUpdateOpened() {
    _updateTimer?.cancel();
    _updateTimer=null;
    _updateChecked=true;
    _waitingUpdate=null;
    _checkVisit++;
  }

  bool get _canAnnounce=>mounted && _homeStarted && !_pendingWelcome && s.recorder.owner &&
      !pushing && !_openingWall && !_dock.active && !_retiringRoute &&
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed &&
      _dock._top?.isFirst==true && _available();

  void _scheduleUpdate() {
    if(!mounted || !_homeStarted || !s.recorder.owner || _updateTimer!=null ||
        _updateChecked && _waitingUpdate==null ||
        WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return;
    if(store.preference('enableAutoCheckUpdate')==false) {
      _waitingUpdate=null;
      return;
    }
    _updateTimer=Timer(const Duration(seconds:8),() async {
      _updateTimer=null;
      if(!mounted || !_canAnnounce || store.preference('enableAutoCheckUpdate')==false) return;
      final visit=_checkVisit;
      final revision=_dock._routeRevision;
      _updateChecked=true;
      try {
        final result=_waitingUpdate??await s.releases.check();
        if(!mounted || visit!=_checkVisit) return;
        _waitingUpdate=null;
        if(!result.canInstall || store.preference('enableAutoCheckUpdate')==false ||
            result.remote.number.skippedBy(store.preference('skippedUpdateVersion'))) return;
        // The user can start playback, open a menu or leave the app during
        // the network request. Resume the prompt only after a quiet home visit.
        if(!_canAnnounce || _dock._routeRevision!=revision) {
          _waitingUpdate=result;
          if(_canAnnounce) _scheduleUpdate();
          return;
        }
        final ctx=navigator.currentState?.overlay?.context;
        if(ctx!=null && ctx.mounted) await _announce(ctx,s,result);
      } catch (_) {
        // A failed background check must not interrupt playback or imply currency.
      }
    });
  }

  StreamSubscription<String>? _openAlert;
  StreamSubscription<void>? _scopeChange;
  StreamSubscription<void>? _openRecordings;
  bool _showingRecords=false;
  bool _trayRecordsPending=false;

  void _trayRecordings() {
    final desktop=s.desktop;
    if(!mounted || desktop==null || _trayRecordsPending || _showingRecords ||
        _pendingWelcome || _exitInProgress || !s.recorder.owner) return;
    _trayRecordsPending=true;
    final revision=_dock._routeRevision;
    if(desktop.miniature) desktop.restoreVideo();
    // The native menu can run while the window is still restoring. Let
    // Flutter reattach the player before pushing a page over it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _trayRecordsPending=false;
      if(!mounted || revision!=_dock._routeRevision || _exitInProgress ||
          _pendingWelcome || _showingRecords || desktop.miniature) return;
      final player=playback.currentState;
      if(_dock._top is PopupRoute || _openingWall || _retiringRoute ||
          pushing && (player==null || player.leaving || player.locked || player.floating ||
              ModalRoute.isCurrentOf(player.context)!=true)) {
        final ctx=navigator.currentState?.overlay?.context;
        if(ctx!=null && ctx.mounted) notice(ctx,ClientWords.of(ctx,'请先完成当前操作，再打开录制中心'));
        return;
      }
      unawaited(_recordingCenter());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _recordingCenter() async {
    final nav=navigator.currentState;
    if(!mounted || nav==null || _showingRecords) return;
    if(!nav.canPop() && !pushing) { select(3);return; }
    _showingRecords=true;
    try {
      final selected=await _browseRecordings(nav,s);
      if(!mounted || selected==null) return;
      final view=playback.currentState;
      if(view!=null && !view.leaving && !view.locked && !view.floating &&
          ModalRoute.of(view.context)?.isCurrent==true) {
        await view.switchTo(selected);
      } else if(!pushing) {
        await open(selected);
      } else if(nav.overlay?.context case final context?) {
        notice(context,ClientWords.of(context,'请先完成当前操作，再打开录制中心'));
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
    } else if (screen!=null && screen.canInterruptPlayback) {
      unawaited(screen.switchTo(room));
    } else if(!pushing && navigator.currentState?.canPop()==false) {
      unawaited(open(room));
    } else {
      final ctx=navigator.currentState?.overlay?.context;
      if(ctx!=null) notice(ctx,ClientWords.of(ctx,'{name} 已开播，可从关注页打开',args:{'name':room.name}));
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

  // Keep per-window audio authorization separate from focus-only tasks
  // such as polling the clipboard. A restored window may still be inactive.
  DesktopSessionMonitor? get _monitor => switch (s.desktop) {
    DesktopSessionMonitor monitor => monitor,
    _ => null,
  };

  void _sessionChanged() {
    if (!mounted) return;
    _translationVisibility(WidgetsBinding.instance.lifecycleState);
    unawaited(playback.currentState?._resumeMirrorWhenVisible());
  }

  void _translationVisibility(AppLifecycleState? state) {
    final host=s.translation;
    if (host==null) return;
    final locked=_monitor?.sessionLocked;
    final hidden=state==AppLifecycleState.hidden || state==AppLifecycleState.paused ||
        state==AppLifecycleState.detached;
    if (locked==null) {
      if (state==AppLifecycleState.inactive) host.notifyScreenLocked(true);
      if (hidden) host.notifyAppBackgrounded(true);
      if (state==AppLifecycleState.resumed) {
        host.notifyScreenLocked(false);
        host.notifyAppBackgrounded(false);
      }
      return;
    }
    final background=hidden || s.desktop!.playbackHidden;
    // Apply restrictions before releasing either guard. Unlocking must
    // never briefly restart audio for a window still hidden in the tray.
    if (background) host.notifyAppBackgrounded(true);
    host.notifyScreenLocked(locked);
    if (!background) host.notifyAppBackgrounded(false);
  }

  void _foreground() {
    if(s.recorder.owner) _inbox.resumed();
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
    _inbox.suspend();
    if(s.launcher case final update?) unawaited(update(false).then<void>((_){}).catchError((Object _){}));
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
    if (_pendingWelcome || !_homeStarted) return;
    _foreground();
    _return?.cancel();
    if (s.recorder.owner && store.preference('detectClipboardRooms') == true)
      _return = Timer(const Duration(milliseconds: 850), () => checkInput());
  }

  @override
  void didHaveMemoryPressure() {
    _followList.clear();
    final pool=s.covers;
    if(pool is ReclaimableCovers) (pool as ReclaimableCovers).trimMemory();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    tab=_landing;
    if (!_pendingWelcome && s.recorder.owner) _exitTimer.configure();
    s.control
      ..snapshot = this._currentControls
      ..perform = this._remoteAction
      ..suspendForMirror=this._pauseForMirror
      ..share = this._pushRoom
      ..enter = this._insertSearch;
    s.desktop?.confirm=_closeDesktop;
    s.desktop?.records=_trayRecordings;
    s.agenda.attachGuarded(canOpen:_available,dispatch:_interrupt);
    _monitor?.sessionChanged=_sessionChanged;
    if (_monitor?.sessionLocked!=null) _sessionChanged();
    lifecycle = AppLifecycleListener(
      onStateChange:_translationVisibility,
      onResume: resume,
      onPause:_suspend,
      onInactive:_suspend,
      onHide:() { _suspend(); s.control.stop?.call(); },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onPresented?.call(false);
      if (!_pendingWelcome) _beginHome();
    });
  }

  void _beginHome() {
    if (!mounted || _homeStarted || _pendingWelcome) return;
    _homeStarted=true;
    _openAlert=s.alerts?.opened.listen(_notification);
    final alerts=s.alerts;
    if (s.recorder.owner && alerts is AlertScopeEvents) {
      _scopeChange=(alerts as AlertScopeEvents).changes.listen((_) {
        if (!mounted) return;
        work.configureAlerts();
        setState((){});
      });
    }
    _openRecordings=s.recordingVisits?.listen((_)=>unawaited(_recordingCenter()));
    shared=s.incoming.listen((text)=>checkInput(incoming:text));
    _documents=s.incomingFiles.listen(_inbox.acceptDocument);
    _inboxSignals=s.inboxSignals.listen((_)=>_inbox.wakeNative());
    if (WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed) {
      if (widget.initial==null) {resume();}
      else {_foreground();}
    }
    if (widget.initial!=null) unawaited(open(widget.initial!));
  }

  bool pushing = false, _openingWall=false;
  bool _syncingSources=false;
  int _roomIntent=0;
  bool _retiringRoute=false;
  int? _afterPopWall;

  void _playerPopped() { _retiringRoute=true; }

  void _completeHandoff() {
    _retiringRoute=false;
    _showDeferredFollows();
    final ticket=_afterPopWall;
    _afterPopWall=null;
    if (ticket==null || !mounted) return;
    // Wait until the old overlay has lost focus and its player is detached.
    // A new selection, another route, or leaving the rail cancels the tap.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !tv || !_allowWall || ticket!=_roomIntent ||
          _openingWall || pushing || _dock.active || !_available() ||
          !_tvRail[_TvPane.wall.id].hasFocus) return;
      select(_TvPane.wall.id);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }
  Future<void> open(Room room,{Iterable<Room>? origin}) => _openRoom(room,origin:origin);

  Future<void> _openRoom(Room room,{Iterable<Room>? origin,AgendaDelivery? deliver,
      ValueChanged<VideoChapter>? onVideoEnded,bool Function()? stillSelected}) async {
    if (pushing || _openingWall || !mounted || _pendingWelcome || _dock._moving ||
        stillSelected?.call()==false) return;
    if (_dock.active) {
      if(deliver==null) await _dock.restore(next:room,origin:origin,onVideoEnded:onVideoEnded);
      return;
    }
    final intent=++_roomIntent;
    final launchingPage=_dock._top;
    final source=List<Room>.unmodifiable(origin??const <Room>[]);
    final music=_deck;
    final nav=navigator.currentState;
    if(nav==null) return;
    // A user-initiated open has precedence while a schedule is preparing.
    var ownsPush=deliver==null;
    if(ownsPush) pushing=true;
    // An ordinary tap may come from a catalogue on top of the home
    // route. A scheduled delivery must obey the stricter home guard.
    // Recheck after both music and wallpaper give up their decoders.
    bool ready()=>mounted && nav.mounted && intent==_roomIntent &&
        stillSelected?.call()!=false && identical(nav,navigator.currentState) && identical(music,_deck) &&
        playback.currentState==null && !_dock.active && !_dock._moving &&
        !_openingWall && !_exitInProgress && !_pendingWelcome &&
        (launchingPage is! PageRoute || launchingPage.isCurrent) &&
        (deliver==null || _available());
    try {
      if (music!=null) await music.yieldToRoom();
      if (!ready()) return;
      final screen=_RoomScreen(s,room,origin:source,related:origin is _RelatedOrigin,refreshFollows:refresh,followUpdates:_followUpdates,key:playback,
          rotation:origin is _RelatedOrigin?origin.plan:null,page:origin is PageChannels?origin:null,
          onVideoEnded:onVideoEnded,
          dock:_dock.available?_dock:null);
      await _handoff(s).present(nav,_playerRoute(screen),onPopped:_playerPopped,deliver:(push) {
        if (!ready()) return false;
        if (deliver==null) return push();
        return deliver(() {
          if (!ready()) return false;
          ownsPush=true;
          pushing=true;
          return push();
        });
      });
    } finally {
      music?.returnFromRoom();
      if(ownsPush) {
        pushing=false;
        _completeHandoff();
        if (mounted) { _inbox.ready(); setState(() {}); }
      }
    }
  }

  void select(int i) {
    _roomIntent++;
    if (tv && i==_TvPane.mode.id) { unawaited(_changeMode());return; }
    if (i==0 && tab==0) work.reselect();
    if (tv && i == 6) {
      navigator.currentState!.pushNamed<void>('/settings');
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
      if (_openingWall || pushing || _dock._moving) {
        if (tv && _retiringRoute && !_dock._moving && _tvRail[_TvPane.wall.id].hasFocus) {
          _afterPopWall=_roomIntent;
        }
        return;
      }
      if (_dock.active) _dock.close();
      _openingWall=true;
      final ticket=_roomIntent;
      final launchingPage=_dock._top;
      final music=_deck;
      unawaited(() async {
        try {
          if (music!=null) await music.yieldToRoom();
          if (!mounted || navigator.currentState==null || ticket!=_roomIntent) return;
          final nav=navigator.currentState!;
          await _handoff(s).present(nav,
            MaterialPageRoute<void>(settings:const RouteSettings(name:'/multiview'),
                allowSnapshotting:false,builder: (_) => _PlayerKeys(s.desktop,_Wall(s))),
            onPopped:_playerPopped,deliver:(push) {
              if (!mounted || !identical(nav,navigator.currentState) || ticket!=_roomIntent ||
                  launchingPage is PageRoute && !launchingPage.isCurrent ||
                  pushing || _exitInProgress || _dock._moving || !_allowWall) return false;
              return push();
            });
        } finally {
          music?.returnFromRoom();
          _openingWall=false;
          _completeHandoff();
        }
      }());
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
    navigator.currentState!.pushNamed<void>('/video_catalog');
  }

  Future<void> archives() async {
    await navigator.currentState!.pushNamed<void>('/replay_archives');
  }

  bool _finderPending=false;
  Future<void> search() async {
    final existing=_remoteQuery.currentState;
    if (existing!=null) {
      if (existing.current) existing.remoteInput.requestFocus();
      return;
    }
    if (_finderPending) return;
    _finderPending=true;
    try {
      await navigator.currentState!.pushNamed<void>('/search');
    } finally {
      _finderPending=false;
      if (mounted) setState(() {});
    }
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

  Future<void> menu(BuildContext context) async {
    final desktop=s.desktop!=null && !tv;
    final visible=_savedPages(store);
    final hasRooms=store.favoriteCount>0;
    Widget panel(BuildContext sheet) {
      Widget entry(IconData icon,String label,VoidCallback? action,{bool first=false})=>ListTile(
        leading:Icon(icon),title:AstraText(label,role:'nav'),autofocus:first,enabled:action!=null,
        onTap:action==null?null:()=>Navigator.pop<VoidCallback>(sheet,action));
      return SafeArea(top:false,child:ListView(shrinkWrap:true,padding:const EdgeInsets.only(bottom:8),
        children:[
          entry(AstraIcons.recent,'观看历史',()=>select(5),first:desktop),
          entry(AstraIcons.line,'链接播放',()=>select(10)),
          entry(AstraIcons.search,'搜索或粘贴链接',search),
          entry(AstraIcons.tune,'工具箱',()=>Navigator.of(context,rootNavigator:true).pushNamed<void>('/tool_box')),
          if (_allowWall) entry(AstraIcons.grid,'多画面',()=>select(7)),
          if (!tv) for (final (id,page) in _homePages.indexed)
            if (!visible.contains(id)) entry(page.$3,page.$2,()=>select(id)),
          entry(Icons.movie_outlined,'热门视频',_popularVideos),
          entry(Icons.video_library_outlined,'直播回放',archives),
          entry(Icons.folder_open,'打开本地视频',()=>pick(context)),
          if (s.desktop!=null && store.preference('enableNewWindowPlay')!=false)
            entry(Icons.open_in_new,'新建独立播放窗口',()=>_openDesktop(context,s)),
          const Divider(),
          entry(Icons.playlist_add,'批量关注',()=>_batch()),
          entry(Icons.playlist_remove,'批量取消关注',hasRooms?()=>_batch(remove:true):null),
          entry(Icons.file_download_outlined,'选择关注并导出',hasRooms?()=>_exportFollows(context,s):null),
          entry(Icons.storage_outlined,'我的数据',()=>_migration(context)),
          const Divider(),
          entry(AstraIcons.prefs,'设置',()=>select(6)),
        ]));
    }
    final action=desktop?await showDialog<VoidCallback>(context:context,builder:(ctx)=>
      Dialog(child:ConstrainedBox(constraints:BoxConstraints(maxWidth:460,
          maxHeight:MediaQuery.sizeOf(ctx).height*.78),child:panel(ctx)))):
        await showModalBottomSheet<VoidCallback>(context:context,useSafeArea:true,showDragHandle:true,
          isScrollControlled:true,builder:(ctx)=>FractionallySizedBox(heightFactor:.78,child:panel(ctx)));
    if (mounted && context.mounted && !_pendingWelcome) action?.call();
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

  final _followList=_FollowListCache();
  FollowRoom _followItem(Room r,Map<String,String> platforms) => FollowRoom(
    id:r.id.key,title:r.title,host:r.name,platform:platforms[r.id.source]??r.id.source,
    statusKnown:r.status!=Broadcast.unknown,
    lane:switch (r.status) {
      Broadcast.offline || Broadcast.unknown => FollowLane.offline,
      Broadcast.replay => FollowLane.recorded,
      Broadcast.live => FollowLane.live,
    },
  );

  FollowRoom _visibleFollowCard(FollowRoom row,Room r,RoomNotes? annotations,String? audience,Set<String> watches) {
    final labels=annotations==null?store.tagsFor(r.id):annotations.labels[row.id]??const <String>[];
    final note=annotations==null?store.note(r.id):annotations.notes[row.id]??'';
    return FollowRoom(
      id:row.id,platform:row.platform,lane:row.lane,host:row.host,
      liveAlert:watches.contains(row.id),
      statusKnown:row.statusKnown,statusLabel:_roomStatusLabel(r),channelRerun:r.channelRerun,
      title:note.isEmpty && labels.isEmpty?row.title:[
        if (note.isNotEmpty) note,
        if (labels.isNotEmpty) labels.join(' · '),
        row.title,
      ].join('  '),
      audience:audience,
      visibleCover:_VisibleCover(s.covers,r.cover,480,allowRetry:true,refreshable:r.status==Broadcast.live),
      visibleAvatar:_portraitImage(s.covers,r.avatar,28),
      elapsed:_elapsedFor(r),startedAt:r.started,
    );
  }

  String _activeView='',_followSearch='';
  bool _specialOnly=false;
  KeywordScope _followField=KeywordScope.all;
  bool _announcedRefresh=false,_deferredFollows=false;
  ({int completed,int total})? _coveredProgress;
  bool get _libraryCovered=>!_dock.active && (pushing || _openingWall) && _dock._top?.isFirst==false;

  void _showDeferredFollows() {
    if (!mounted || !_deferredFollows || _libraryCovered) return;
    _followsChanged();
  }

  // Player dialogs can be visible while the library route is covered.
  // Notify them once at the end of a pass, never on each progress update.
  final _followUpdates=ValueNotifier<int>(0);
  void _followWorkChanged() {
    if (!mounted) return;
    if (!work.running) _followUpdates.value++;
    _followsChanged();
  }

  void _followsChanged() {
    if (!mounted) return;
    // Recording plans and alert observations continue. Do not read and sort
    // the library under a full player or a multi-view decoder wall.
    if (_libraryCovered) {
      _deferredFollows=true;
      return;
    }
    _deferredFollows=false;
    final last=_coveredProgress;
    if (last!=null) {
      _reportFollowProgress(work.running?last.completed:0,work.running?last.total:0);
    }
    setState(() {
      if (_activeView.isNotEmpty) {
        final view=work.views[_activeView];
        if (view==null || view.disabled || view.missingTag) _activeView='';
      }
    });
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
  final _followProgress=ValueNotifier<({int completed,int total})>((completed:0,total:0));
  Timer? _progressHold;
  void _reportFollowProgress(int completed,int total) {
    if (!mounted) return;
    _progressHold?.cancel();
    _progressHold=null;
    if (_libraryCovered) {
      _coveredProgress=(completed:completed,total:total);
      _deferredFollows=true;
      return;
    }
    _coveredProgress=null;
    _followProgress.value=(completed:completed,total:total);
    if (total<=0 || completed!=total) return;
    // The final list rebuild may run before the last progress frame.
    // Leave the finished row in place briefly, without blocking a new scan.
    _progressHold=Timer(const Duration(milliseconds:1200),() {
      _progressHold=null;
      if (mounted) _followProgress.value=(completed:0,total:0);
    });
  }
  late final work=FollowWork(store,FollowRefresh(s.catalog,store),
      progress:_reportFollowProgress,
      alerts:s.recorder.owner && s.alerts is AlertScopeEvents?s.alerts as AlertScopeEvents:null,
      change:_followWorkChanged,
      observed:(quiet){
        final monitor=s.agenda.beginMonitorObservation();
        final service=s.alerts;
        return (room,requested) {
          monitor?.call(room,requested);
          service?.observed(room,quiet:quiet,requested:requested);
        };
      },
      // This State builds MaterialApp. Resolve messages below its locale
      // delegate, including counts which need interpolation before display.
      describeCounts:(updated,kept) {
        final ctx=navigator.currentState?.overlay?.context;
        return mounted && ctx!=null && ctx.mounted ? _refreshCounts(ctx,updated,kept) : '';
      },
      message:_backupNotice);
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _deck?.dispose();
    for (final node in _tvRail) { node.dispose(); }
    _shelfFocus.dispose();
    _tvBody.dispose();
    _updateTimer?.cancel();
    _inbox.dispose();
    _monitor?.sessionChanged=null;
    lifecycle.dispose();
    _return?.cancel();
    shared?.cancel();
    unawaited(_documents?.cancel());
    unawaited(_inboxSignals?.cancel());
    unawaited(_openAlert?.cancel());
    unawaited(_scopeChange?.cancel());
    unawaited(_openRecordings?.cancel());
    work.dispose();
    _progressHold?.cancel();
    _followProgress.dispose();
    _followUpdates.dispose();
    s.desktop?.confirm=null;
    s.desktop?.records=null;
    s.control.detach();
    s.agenda.dispose();
    s.backups.dispose();
    _coversTimer?.cancel();
    _dock.dispose();
    s.translation?.dispose();
    s.disposeCapture?.call();
    s.discardStandby();
    _displayRates.dispose();
    if (s.recorder.owner) _exitTimer.dispose();
    s.covers.dispose();
    unawaited(s.recorder.dispose());
    super.dispose();
  }

  ClientWords? _publishedWords;
  void _systemLanguage(BuildContext context) {
    final publish=s.localizeSystem;
    if (publish==null) return;
    final words=Localizations.of<ClientWords>(context,ClientWords);
    if (words==null || identical(words,_publishedWords)) return;
    _publishedWords=words;
    final labels=_systemLabels(context,android:s.operatingSystem=='android');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(_publishedWords,words)) return;
      unawaited(publish(labels));
    });
  }

  TrayLabels? _trayLabels;
  void _trayLanguage(BuildContext context) {
    final host=s.desktop;
    if (host is! LocalizedTray || s.desktop?.secondary==true) return;
    final labels=(
      show:ClientWords.of(context,'显示 PureLive'),
      hide:ClientWords.of(context,'隐藏窗口'),
      recordings:ClientWords.of(context,'录制中心',role:'menu'),
      exit:ClientWords.of(context,'退出 PureLive'),
      count:ClientWords.of(context,'{count} 路录制中'),
    );
    if (_trayLabels==labels) return;
    _trayLabels=labels;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _trayLabels!=labels || !identical(host,s.desktop)) return;
      (host as LocalizedTray).updateTrayLabels(labels);
    });
  }

  void _refreshMini() {
    final state=playback.currentState;
    if (mounted && _dock.active && state!=null && state.mounted) state._syncDock();
  }
  Future<void> refresh()=>work.request();
  Widget? _refreshStatus(BuildContext context) {
    final refresh=work.refresh;
    final text=Theme.of(context).textTheme.bodySmall;
    final count=work.running?0:refresh.retryableCount;
    if (work.running && refresh.total>0 || count==0 && _progressHold!=null) {
      return ValueListenableBuilder<({int completed,int total})>(
        valueListenable:_followProgress,
        builder:(ctx,status,_) {
          if (status.total<=0) return const SizedBox.shrink();
          final label=ClientWords.of(ctx,'刷新')+' '+status.completed.toString()+' / '+status.total.toString();
          return Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:4),child:Row(children:[
            Expanded(child:LinearProgressIndicator(value:(status.completed/status.total).clamp(0.0,1.0).toDouble(),
              minHeight:tv?5:3,semanticsLabel:label)),
            const SizedBox(width:12),
            Flexible(child:ExcludeSemantics(child:Text(label,style:tv?Theme.of(ctx).textTheme.bodyMedium:text,
                maxLines:1,overflow:TextOverflow.ellipsis))),
          ]));
        },
      );
    }
    if (count==0) return null;
    return Material(color:Theme.of(context).colorScheme.surfaceContainerLow,child:Padding(
      padding:const EdgeInsets.only(left:14,right:4),child:Row(children:[
        Expanded(flex:3,child:AstraText('{count} 间未刷新，已保留原状态',args:{'count':count},style:text,
          maxLines:2,overflow:TextOverflow.ellipsis)),
        Flexible(flex:2,child:TextButton(onPressed:work.retryFailures,
            child:const AstraText('仅重试失败项',maxLines:2,overflow:TextOverflow.ellipsis))),
        IconButton(tooltip:ClientWords.of(context,'收起刷新提示'),onPressed:work.dismissFailures,icon:const Icon(Icons.close,size:18)),
      ])));
  }

  Map<_SettingsArea,List<Widget>> _settingsSections(BuildContext ctx) {
    final hasFollows=store.favoriteCount>0;
    Widget flag(
      String key,
      String label,
      IconData icon, {
      bool defaultValue = false,
    }) => SwitchListTile(
      key:ValueKey(key),title: AstraText(label),
      secondary: AstraNavGlyph(icon,selected:store.preference(key) as bool? ?? defaultValue),
      value: store.preference(key) as bool? ?? defaultValue,
      onChanged:(b) {
        setState((){
          if (s.operatingSystem=='ios' && key=='autoPip' && b) store.setPreference('useSystemPip',true);
          store.setPreference(key,b);
        });
        if(key=='showCellularWarning') _noticeVersion(store).value++;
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
          subtitle:const AstraText('图片、视频、纯色与渐变'),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>_wallpaperSettings(ctx),
        ),
      ],
      _SettingsArea.navigation:[
        ListTile(leading:const Icon(Icons.tv),title:const AstraText('界面模式'),
          subtitle:const AstraText('仅应用于本机'),
          trailing:DropdownButton<String>(value:store.interfaceChoice,
            items:[for (final opt in _layoutNames.entries) DropdownMenuItem(value:opt.key,child:AstraText(opt.value))],
            onChanged:(mode) async {
              if (mode==null || mode==store.interfaceChoice) return;
              if ((mode=='tv' || mode=='auto' && s.television) && !await _enterTelevision(ctx,store)) return;
              if (!ctx.mounted || !mounted) return;
              store.setPreference('uiMode',mode);
              setState(() {
                _loadInterface();
              });
            })),
        _cardEntry(ctx),
        flag('enableMultiView','多画面',Icons.view_quilt_outlined,defaultValue:true),
        _HomePagesEditor(store),
        ListTile(leading:const Icon(Icons.view_list_outlined),title:const AstraText('分页设置'),
          subtitle:const AstraText('关注和列表的每页数量、跳页与刷新方式'),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>_followSettings(ctx)),
        ..._layoutControls(ctx),
      ],
      _SettingsArea.playback:[
        SwitchListTile(secondary:const Icon(Icons.hd_outlined),title:const AstraText('B 站优先原画源'),
          subtitle:const AstraText('只对平台返回的原画线路排序，保留其他线路。实际码率和转码情况以平台为准。'),
          value:store.preference('bilibiliPreferRaw')==true,
          onChanged:(v)=>setState(()=>store.setPreference('bilibiliPreferRaw',v))),
        ..._playbackMemory(ctx,store,false,(){if(mounted) setState((){});}),
        _fitControl(ctx,store,false,(_){if(mounted) setState((){});}),
        flag('mirror','水平镜像',Icons.flip),
        flag('enableFullScreenDefault','进入直播间自动全屏',AstraIcons.full),
        if(s.desktop!=null)
          flag('livePlayDesktopSplitPickers','桌面宽屏分开显示画质与线路',Icons.splitscreen),
        flag('livePlayChatCollapsed','宽屏默认收起聊天栏',Icons.view_sidebar_outlined),
        if (s.screen!=null)
          flag('showCellularWarning','移动数据提醒',Icons.signal_cellular_alt,defaultValue:true),
        for (final option in [
          ('preferResolution','首选画质'),
          if (s.screen!=null) ('preferResolutionCellular','移动网络首选画质'),
        ])
          ListTile(leading:const Icon(Icons.hd_outlined),title:AstraText(option.$2),
            subtitle:AstraText(preferenceRules[option.$1]!.normalize(store.preference(option.$1)).toString()),
            onTap:() async {
              final choices=preferenceRules[option.$1]!.choices!;
              final current=preferenceRules[option.$1]!.normalize(store.preference(option.$1));
              final picked=await _systemChoice(ctx,false,ClientWords.of(ctx,option.$2),[for (final label in choices) ClientWords.of(ctx,label)],
                  selected:choices.indexOf(current.toString()),
                  info:ClientWords.of(ctx,'优先选择平台实际提供的画质，记住的房间设置优先。'));
              if (picked!=null && mounted) setState(()=>store.setPreference(option.$1,choices[picked]));
            }),
        if (s.screen!=null) ListTile(leading:const Icon(Icons.stay_primary_portrait),title:const AstraText('竖屏直播和全屏方向'),
          subtitle:const AstraText('自适应高度、手势、方向和聊天布局'),onTap:()=>_portraitChoices(ctx,s)),
        flag('livePlayWideFooter','宽屏视频下方显示信息栏',Icons.view_agenda_outlined,defaultValue:true),
        ListTile(leading:const Icon(Icons.access_time),title:const AstraText('播放信息显示'),
          subtitle:const AstraText('时间、电池、当前视频输入速率和显示位置'),onTap:()=>_hudOptions(ctx,s)),
        flag(
          'keepOn',
          '播放时保持屏幕常亮',
          Icons.brightness_6_outlined,
          defaultValue: true,
        ),
        ..._decoderPreferences(ctx),
        _audioDefaults(ctx,s,(){if(mounted) setState((){});}),
        flag('livePlayRewind','直播回退（下次进房生效）',AstraIcons.rewind),
        if(s.diskRewind && store.preference('livePlayRewind')==true)
          ListTile(leading:const Icon(Icons.storage),title:const AstraText('单场磁盘缓存预算'),
            subtitle:Text((store.preference('livePlayRewindMiB')??1024).toString()+' MiB · '+
                ClientWords.of(ctx,'预算可能短时超出')+'\n'+
                ClientWords.of(ctx,'部分直播在暂停期间仍会消耗流量。')),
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
                DropdownMenuItem(value: codec.key, child: AstraText(codec.value)),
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
            ListTile(leading:const Icon(Icons.battery_charging_full),title:const AstraText('后台播放检查'),
                subtitle:const AstraText('通知、后台限制、电池优化与流量节省'),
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
              subtitle:AstraText('{minutes} 分钟 · 仅音频播放，到时暂停',
                args:{'minutes':store.preference('asmrSleepMinutes')??60}),
              onTap:() async {
                final current=preferenceRules['asmrSleepMinutes']!.normalize(store.preference('asmrSleepMinutes')) as int;
                final value=await _durationPicker(ctx,title:'自动助眠播放时长',initial:current);
                if (mounted && value!=null && value>0) setState(()=>store.setPreference('asmrSleepMinutes',value));
              }),
        ],
        if (_dock.available) ...[
          flag('floatPlay','返回列表后继续小窗播放',AstraIcons.pip),
          _miniSettings(ctx,s,(){
            _refreshMini();
            if (mounted) setState(() {});
          }),
        ],
        if (s.window.canFloat || _dock.available) ...[
          if (s.desktop==null && s.window.canFloat) flag('autoPip',
              s.operatingSystem=='ios'?'离开应用时自动进入系统画中画':'播放中离开应用时进入小窗', AstraIcons.pip),
          if (s.desktop==null) flag(
            'pipPause',
            '关闭小窗后暂停播放',
            Icons.pause_circle_outline,
          ),
          flag('pipChat', s.operatingSystem=='ios'?'应用内小窗中显示弹幕':'小窗中显示弹幕', AstraIcons.dan,defaultValue:true),
          ListTile(leading:const Icon(Icons.tune),title:const AstraText('小窗弹幕样式和密度'),
            trailing:const Icon(Icons.chevron_right),onTap:() async {
              await _openPipAppearance(ctx,store);
              _refreshMini();
              if (mounted) setState(() {});
            }),
        ],
      ],
      _SettingsArea.chat:[
        ListTile(
          key: const ValueKey('setting.live_translation'),
          leading: const StudioTranslateIcon(
            StudioTranslateGlyph.translateCaption,
            size: 20,
            active: true,
          ),
          title: const AstraText('实时字幕与翻译'),
          subtitle: Text(
            "${_translationStatusSummary(ctx, _translationFor(s))} · ${ClientWords.of(ctx, '字幕浮层、离线模型、局域网主机与术语表')}",
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _openTranslationSettings(
            ctx,
            s,
            onChanged: () {
              if (mounted) setState(() {});
            },
          ),
        ),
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
        ListTile(leading:const Icon(Icons.tune),title:const AstraText('弹幕样式模板'),
          subtitle:const AstraText('精简、舒适、密集或我的模板'),
          onTap:() async {
            if (await _chooseLook(ctx,s) && mounted) setState((){});
          }),
        SwitchListTile(secondary:const Icon(Icons.campaign_outlined),title:const AstraText('小红书观众活动'),
          subtitle:const AstraText('显示进场、点赞等提示，不影响普通弹幕和礼物'),
          value:store.preference('redChatPresence')==true,
          onChanged:(v)=>setState(()=>store.setPreference('redChatPresence',v))),
        SwitchListTile(secondary:const Icon(Icons.forum_outlined),title:const AstraText('YouTube 显示全部聊天'),
          subtitle:const AstraText('下次连接时优先使用全部聊天，未提供时使用平台默认视图'),
          value:store.preference('youtubeShowAllChat')==true,
          onChanged:(v)=>setState(()=>store.setPreference('youtubeShowAllChat',v))),
        ListTile(
          leading:const Icon(Icons.auto_awesome_outlined),
          title:const AstraText('本地互动'),
          subtitle:const AstraText('弹幕样式、常用语、模拟礼物和记录'),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>Navigator.of(ctx).push<void>(this._pageRoute('/local_interaction')!),
        ),
        ListTile(
          leading:const Icon(Icons.shield_outlined),
          title:const AstraText('弹幕屏蔽'),
          subtitle:const AstraText('关键词、用户和相似弹幕'),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>Navigator.of(ctx).push<void>(this._pageRoute('/shield')!),
        ),
      ],
      _SettingsArea.capture:[
        if(s.alerts!=null)
          ListTile(leading:const Icon(Icons.notifications_active_outlined),
            title:const AstraText('开播提醒'),subtitle:const AstraText('选择房间、标签和后台检查方式'),
            onTap:()=>Navigator.of(ctx,rootNavigator:true).push(MaterialPageRoute<void>(
              builder:(_)=>_AlertsPage(s)))) ,
        ListTile(leading:const Icon(AstraIcons.rec),title:const AstraText('录制设置'),
          subtitle:const AstraText('录制弹幕、保存礼物、文件上限与 MP4 转封装'),
          onTap:()=>_openRecordOptions(ctx,s)),
        ListTile(
          leading:const Icon(Icons.event_available_outlined),
          title:const AstraText('观看计划'),
          subtitle:const AstraText('每日定时、倒计时打开和开播插播'),
          trailing:const Icon(Icons.chevron_right),
          onTap:() => _watchPlans(ctx,s),
        ),
      ],
      _SettingsArea.accounts:[
        ListTile(leading:const Icon(Icons.account_circle_outlined),title:const AstraText('账号与同步'),
          subtitle:const AstraText('旧版云账号状态、平台账号与数据迁移'),trailing:const Icon(Icons.chevron_right),
          onTap:()=>this._migration(ctx,signIn:true)),
        ListTile(leading:const Icon(Icons.manage_accounts_outlined),
          title:const AstraText('平台账号'),subtitle:const AstraText('登录、续期和切换哔哩哔哩账号'),
          trailing:const Icon(Icons.chevron_right),onTap:() => s.manageAccounts(ctx)),
        if (_settingsPage.currentState?.query.isNotEmpty==true)
          for (final site in s.accountSites.entries)
            ListTile(leading:const Icon(Icons.person_outline),
              title:AstraText('{name}账号',args:{'name':site.value}),
              subtitle:AstraText(switch(site.key) {
                'bilibili'=>'账号管理 · {site} · B站 · 扫码登录',
                'douyu'=>'账号管理 · {site} · 登录续期',
                _=>'账号管理 · {site} · 平台登录',
              },args:{'site':site.key}),
              trailing:const Icon(Icons.chevron_right),onTap:()=>s.manageSite(ctx,site.key)),
        ListTile(
          leading:const Icon(AstraIcons.recent),
          title:const AstraText('本地观看记录'),
          subtitle:const AstraText('开始和停止事件，仅保存在本机'),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>Navigator.of(ctx).push<void>(this._pageRoute('/watch_journal')!),
        ),
      ],
      _SettingsArea.platforms:[
        if(store is TagLibrary)
          ListTile(leading:const Icon(Icons.label_outline),title:const AstraText('标签管理'),
              subtitle:const AstraText('新建、排序、调整成员和备注'),
              onTap:()=>_manageLabels(ctx,s,work)),
        ListTile(leading:const Icon(Icons.groups_outlined),title:const AstraText('观看数据与排行口径'),
          subtitle:AstraText(store.preference('preferRealOnlineCounts')==true?'在线人数优先':'平台热度优先'),
          onTap:()=>_audienceOptions(ctx,s,(){if(mounted)setState((){});})),
        ListTile(leading:const Icon(Icons.translate),title:const AstraText('Twitch 语言筛选'),
          subtitle:Text(_languageCaption(store,context:ctx)),trailing:const Icon(Icons.chevron_right),
          onTap:()=>_twitchFilter(ctx,store,(){if(mounted)setState((){});})),
        flag('hideEmptyFavoritePlatforms','关注页隐藏当前分类为空的平台',Icons.filter_alt_outlined),
        ListTile(leading:const Icon(Icons.sync),title:const AstraText('关注分页与刷新'),
          subtitle:const AstraText('分页方式、自动刷新、触发条件和并发'),
          onTap:()=>_followSettings(ctx)),
        ListTile(leading:const Icon(Icons.view_list_outlined),title:const AstraText('平台显示与排序'),
          subtitle:AstraText('{count} 个平台可见',args:{'count':_SiteOrder(s).shown.length}),
          onTap:() async {
            await _platformList(ctx,s);
            if (mounted) setState((){});
          }),
        flag('showUnplayableInDiscover','显示受限和轮播房间',Icons.visibility_outlined),
        ListTile(leading:const Icon(Icons.public),title:const AstraText('首选直播平台'),
          subtitle:AstraText(_siteTitle(s,_SiteOrder(s).preferred)),
          trailing:const Icon(Icons.chevron_right),onTap:() async {
            final sites=_SiteOrder(s).visible;
            final value=await _systemChoice(ctx,false,ClientWords.of(ctx,'首选直播平台'),[for(final site in sites) ClientWords.of(ctx,site.title)]);
            if (mounted && value!=null) setState(()=>store.setPreference('defaultSource',sites[value].id));
          }),
        ListTile(
          leading:const Icon(Icons.switch_video_outlined),
          title:const AstraText('自动换台与轮播'),
          subtitle:const AstraText('关注列表、备用来源和轮播顺序'),
          trailing:const Icon(Icons.chevron_right),
          onTap:() => _autoSettings(ctx,s),
        ),
      ],
      _SettingsArea.television:[
        if(s.guide case final GuideSubscriptions subscriptions)
          ListTile(leading:const Icon(Icons.sync),title:const AstraText('同步全部网络来源'),
            subtitle:Text(subscriptions.syncReport??ClientWords.of(ctx,'播放列表和节目单，不包含本地文件')),
            onTap:() async {
              if(_syncingSources) return;
              _syncingSources=true;
              try {
                notice(ctx,ClientWords.of(ctx,'正在同步播放列表和节目单'));
                await subscriptions.syncSources(manual:true);
                if(ctx.mounted) notice(ctx,subscriptions.syncReport??ClientWords.of(ctx,'同步已结束'));
              } catch (_) {
                if(ctx.mounted) notice(ctx,ClientWords.of(ctx,'部分来源同步失败，已保留原数据'));
              } finally {
                _syncingSources=false;
                if(mounted) setState((){});
              }
            }),
        ListTile(
          leading: const Icon(Icons.playlist_play),
          title: const AstraText('IPTV 播放列表'),
          onTap: () async {
            await s.manageTv(ctx);
            if (mounted) setState(() {});
          },
        ),
      ],
      _SettingsArea.backup:[
        ListTile(leading:const Icon(Icons.folder_shared_outlined),title:const AstraText('我的数据与旧版迁移'),
          subtitle:const AstraText('查看本机关注和历史数量，恢复旧设备上的资料'),onTap:()=>this._migration(ctx)),
        ListTile(leading:const Icon(Icons.playlist_add),title:const AstraText('批量关注'),
            subtitle:const AstraText('粘贴链接、房号、文本或 JSON'),
            onTap:() async {if (await _organize(ctx,s) && mounted) setState((){});}),
        ListTile(leading:const Icon(Icons.playlist_remove),title:const AstraText('批量取消关注'),
          onTap:!hasFollows?null:() async {
            if(await _organize(ctx,s,rooms:store.favorites,remove:true) && mounted) setState((){});
          }),
        ListTile(leading:const Icon(Icons.file_download_outlined),title:const AstraText('选择关注并导出'),
          subtitle:const AstraText('按主播、平台、标签或房间标题筛选'),
          onTap:!hasFollows?null:()=>_exportFollows(ctx,s)),
        if (!s.recorder.owner) const ListTile(title:AstraText('请在主窗口管理备份和同步')),
        if (s.recorder.owner && s.desktop!=null)
          ListTile(leading:const Icon(Icons.folder_open_outlined),
            title:const AstraText('选择旧版资料目录'),
            subtitle:const AstraText('从安装目录或资料目录中选择要预览的文件。'),
            trailing:const Icon(Icons.chevron_right),onTap:() async {
              await s.transferItem(ctx,8);
              if (mounted) setState((){
                _loadInterface();
                background=s.wallpapers.current();
              });
            }),
        if (s.recorder.owner) for(final option in transferOptions.indexed)
          ListTile(leading:Icon(option.$1<2?Icons.file_open_outlined:option.$1<5?Icons.file_download_outlined:
            option.$1==5?Icons.cloud_outlined:option.$1==7?Icons.folder_outlined:Icons.devices),title:AstraText(option.$2),
            subtitle:switch(option.$1) {
              0=>const AstraText('从文件恢复，预览后可仅导入关注与分区'),
              1=>const AstraText('支持 3.x 设置文件、独立电视库和旧版 SQLite 副本'),
              3=>AstraText(s.desktop==null?'本地备份，选择是否包含设置':'本地备份，选择备份目录与内容'),
              5=>const AstraText('远程备份、恢复和自动备份'),
              6=>const AstraText('连接电脑、手机或同步 TV 数据'),
              7=>const AstraText('管理应用专用目录中的备份，支持导出、预览与单项删除'),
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
          title:const AstraText('播放遥控'),
          subtitle:const AstraText('局域网配对、屏幕共享、镜像与浏览器遥控'),
          onTap:() => s.showRemote(ctx),
        ),
      ],
      _SettingsArea.general:[
        if (s.covers case final ManagedCovers pool) ...this._cacheActions(ctx,pool),
        if (store is WatchJournal)
          ListTile(leading:const Icon(AstraIcons.recent),title:const AstraText('观看历史上限'),
            subtitle:Text(_historyLimitLabel(store,context:ctx)),trailing:const Icon(Icons.chevron_right),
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
          subtitle:AstraText('更新包 · {path}',args:{'path':_downloadLabel(ctx,s.releases.storage)},
            maxLines:2,overflow:TextOverflow.ellipsis),
          onTap:() async {if (await _downloadFolder(ctx,s) && mounted) setState((){});}),
        if (s.releases.storage.custom)
          ListTile(leading:const Icon(Icons.folder_off_outlined),title:const AstraText('恢复默认下载目录'),
            subtitle:const AstraText('保留已下载的文件'),
            onTap:() async {if (await _downloadFolder(ctx,s,reset:true) && mounted) setState((){});}),
        ListTile(leading:const Icon(Icons.dns_outlined),title:const AstraText('网络与代理'),
          subtitle:const AstraText('分别配置应用和视频播放的 HTTP 代理'),
          onTap:()=>_networkSettings(ctx,s)),
      ],
      _SettingsArea.about:[
        ListTile(key:const ValueKey('about'),
          leading: const Icon(Icons.system_update_alt),
          title:const AstraText('检查与安装更新'),
          subtitle:const AstraText('在线更新、自动检查更新、版本历史和安装包校验'),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>_versions(ctx,s),
        ),
        ListTile(leading:const Icon(AstraIcons.recent),title:const AstraText('版本历史'),
          onTap:()=>_versions(ctx,s,history:true)),
        ListTile(leading:const Icon(Icons.open_in_new),title:const AstraText('打开 GitHub 发布页'),
          onTap:()=>_visitRelease(ctx,s,Uri.parse('https://github.com/wzgrx/PureLive/releases'))),
        ListTile(leading:const Icon(Icons.article_outlined),title:const AstraText('开源许可'),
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
  bool _reviewingPrior=false;
  Future<void> _openPrior(BuildContext ctx) async {
    if (_reviewingPrior || !mounted || !s.recorder.owner || _dock._top is PopupRoute) return;
    _reviewingPrior=true;
    try {
      await s.transferItem(ctx,1);
      if (!mounted) return;
      setState(() {
        _followList.clear();
        _loadInterface();
        background=s.wallpapers.current();
      });
    } finally {
      _reviewingPrior=false;
    }
  }

  Widget body(BuildContext ctx, ValueChanged<bool> bulk) {
    if (tab!=0) _followList.clear();
    if (tv && tab>=13 && tab<=22) {
      final pane=_TvPane.values.firstWhere((e)=>e.id==tab);
      return _TvMedia(s,pane,_openRoom,_toMenu,_shelfFocus,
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
              icon: const Icon(AstraIcons.prefs),
              onPressed: () => _recordSettings(ctx, s),
            ),
          ],
        );
      case 5:
        return _WatchHistory(s,open,tv?_toMenu:()=>select(_landing),()=>select(1),
          key:_historyTab,tvFocus:tv?_shelfFocus:null,backFromHost:true);
      case 9:
        return _TvChannels(s,open,_toMenu,_shelfFocus);
      case 6:
        return _SettingsWorkspace(key:_settingsPage,sections:_settingsSections,find:_findSettings,exit:()=>select(_landing));
      default:
        final data=_followList.read(s,_followItem);
        final order=data.order,rooms=data.rooms,byKey=data.byKey;
        final annotations=data.annotations;
        final audience=_cardAudience(ctx,store);
        final query=_followSearch.toLowerCase();
        final keys=_followList.filter(data,work.views[_activeView],_specialOnly,_followField,query);
        final watches=s.alerts!=null && store.preference('liveAlertEnabled')==true?
            alertNames(store,'liveAlertRoomKeys'):const <String>{};
        final division = _followPages(ctx);
        final ordering=order.order('favorites');
        return FollowingView(
          key:_tvFollow,backFromHost:true,
          onGoLeft:tv ? _toMenu : null,
          rooms:data.rows,
          resolveCard:(row) {
            final r=byKey[row.id]!;
            return _visibleFollowCard(row,r,annotations,audience.caption(r,order:ordering),watches);
          },
          onSearch: search,
          onMigrate:s.hasPriorInstallation && s.recorder.owner ? ()=>_openPrior(ctx) : null,
          onOpen: (r) => open(byKey[r.id]!),
          onOpenFrom: (r,visible) => open(byKey[r.id]!,
              origin:visible.map((key)=>byKey[key]).whereType<Room>()),
          captureMenuRelease:tv?_TvConfirmRelease.capture:null,
          onRoomMenu: (r) async {
            _RelatedOrigin? group;
            final next=await _details(ctx,s,byKey[r.id]!,onGroup:(v)=>group=v);
            if(!mounted) return;
            setState((){});
            if(next!=null) await open(next,origin:group);
          },
          onRefresh: refresh,
          refreshStatus:_refreshStatus(ctx),
          pageSize:division.size,pageCount:division.count,pickPage:_remotePage(s),
          sizeOptions:_pageOptions(store,ctx),
          onSize:division.count>0 || division.size==0 || store.preference('page_show_size_selector')==false?null:
              (n)=>setState(()=>store.setPreference('favoritePageSize',n)),
          jump:store.preference('page_show_goto_button')!=false,
          tools:_openRefresh,
          pagePlayback:(ids)=>_pagePlayback(ctx,s,open,()=>ids().map((id)=>byKey[id]).whereType<Room>()),
          orderName:ordering.title,
          onSort:(items) async {
            if(await _roomOrder(ctx,s,'favorites',items,snapshot:rooms,specialOnly:_specialOnly,
                toggleSpecial:()=>_specialOnly=!_specialOnly,filter:_followSearch,
                setFilter:(v,scope){_followSearch=v;_followField=scope;}) && mounted) setState((){});
          },
          hideEmpty:store.preference('hideEmptyFavoritePlatforms')==true,
          siteBadge:(label){
            final site=s.catalog.all.where((item)=>item.title==label).firstOrNull;
            return site==null?null:_SiteBadge(site);
          },
          pickSite:_favoritePlatforms,
          group:[if (_activeView.isNotEmpty) _activeView,if (_specialOnly) order.special,
            if (query.isNotEmpty) _followSearch].join(' · '),
          groupKeys:keys,
          exitFilter:()=>setState((){_activeView='';_specialOnly=false;_followSearch='';}),
          targetWidth:_cardWidth(ctx),
          cardOptions:()=>_cardSettings(ctx),
          pageChanged:(ids,category){
            if (store.preference(category?'refreshFavoriteOnCategoryChange':'refreshFavoriteOnPageChange')==true) {
              unawaited(work.requestPage({for(final id in ids) if(byKey[id] case final room?) room.id}));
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
      onGenerateRoute:this._clientRoute,
      navigatorObservers:[_dock],
      title: 'PureLive Astra',
      debugShowCheckedModeBanner: false,
      theme: theme,
      themeAnimationDuration:store.preference('reduceMotion')==true || MediaQuery.disableAnimationsOf(context)
          ?Duration.zero:kThemeAnimationDuration,
      locale:ClientLanguage.selected(store.preference('language'))?.locale,
      supportedLocales:[for (final item in ClientLanguage.values) item.locale],
      localeListResolutionCallback:(locales,_)=>ClientLanguage.resolve(null,locales??const []).locale,
      localizationsDelegates:const [ClientWords.delegate,...GlobalMaterialLocalizations.delegates],
      builder:(ctx,child){
        _trayLanguage(ctx);
        _systemLanguage(ctx);
        final media=MediaQuery.of(ctx);
        // Route snapshots and the live player can briefly expose the space
        // behind Navigator while the two routes change scale or opacity.
        final root=ColoredBox(color:scheme.surface.withAlpha(255),
            child:_PreferenceScope(child:_dock.host(child!)));
        final body=const {'ios','macos'}.contains(s.operatingSystem)?
            _AppleKeys(this,root,key:_appleKeys):root;
        final reduced=media.disableAnimations || store.preference('reduceMotion')==true;
        return MediaQuery(data:media.copyWith(
            navigationMode:tv?NavigationMode.directional:media.navigationMode,
            disableAnimations:reduced,textScaler:reading==1?media.textScaler:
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
                zoom:tv && !reduced && store.preference('tvFocusZoom')!=false,
                child:Focus(canRequestFocus:false,skipTraversal:true,includeSemantics:false,
                  onKeyEvent:tv?this._tvFallbackBack:null,
                  child:_TvAppearance(s,background,tv && s.television,
                    tv?theme.listTileTheme.titleTextStyle:null,s.captureLayer?.call(body)??body)))))));
      },
      home: _pendingWelcome?_TvWelcome(
        ()=>this._completeWelcome(accepted:true),()=>this._completeWelcome(accepted:false),
        exit:s.operatingSystem=='android' || s.desktop!=null):Builder(
        builder: (ctx) => PopScope(
          canPop: !_dock.active && tab == _landing && (!tv || (!_inContent && s.operatingSystem != 'android')),
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            unawaited(_onHomeBack(ctx));
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Keep an opaque base even during route snapshots, resize and
              // image errors. Only the home scaffold itself is translucent.
              ColoredBox(color: scheme.surface.withAlpha(255)),
              if (background != null) _WallpaperLayer(s,background!),
              Theme(
                data: theme,
                child: _LiveNoticeHost(s,_notification,child:Builder(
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
                      floatingPlayer:_dock.active,
                      jumpEnabled:tab!=2 && tab!=12 && store.preference('page_show_scroll_top')!=false,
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
                )),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
