import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/bootstrap.dart';
import 'package:pure_live/app/commands.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/network.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/ui_mode.dart';
import 'package:pure_live/app/video_catalog.dart';
import 'package:pure_live/app/vod.dart';
import 'package:pure_live/features/live_play/buttons/room_menu_button.dart';
import 'package:pure_live/features/live_play/buttons/room_menu_panel.dart';
import 'package:pure_live/features/live_play/danmaku/chat_list.dart';
import 'package:pure_live/features/live_play/danmaku/chat_panel.dart';
import 'package:pure_live/features/live_play/danmaku/danmaku_settings_panel.dart';
import 'package:pure_live/features/live_play/danmaku/message_panel.dart';
import 'package:pure_live/features/live_play/danmaku/super_chat_panel.dart';
import 'package:pure_live/features/live_play/dialogs/iptv_guide.dart';
import 'package:pure_live/features/live_play/dialogs/playback_info_panel.dart';
import 'package:pure_live/features/live_play/dialogs/room_dialogs.dart';
import 'package:pure_live/features/live_play/dialogs/room_proxy_sheet.dart';
import 'package:pure_live/features/live_play/dialogs/stream_dialogs.dart';
import 'package:pure_live/features/live_play/layout/edge_swipe_back.dart';
import 'package:pure_live/features/live_play/layout/portrait_panel.dart';
import 'package:pure_live/features/live_play/layout/room_details.dart';
import 'package:pure_live/features/live_play/layout/room_header.dart';
import 'package:pure_live/features/live_play/layout/room_info_bar.dart';
import 'package:pure_live/features/live_play/layout/room_panel.dart';
import 'package:pure_live/features/live_play/layout/room_view_memory.dart';
import 'package:pure_live/features/live_play/local_interaction/local_composer.dart';
import 'package:pure_live/features/live_play/local_interaction/local_interaction_panel.dart';
import 'package:pure_live/features/live_play/local_interaction/local_interaction_scope.dart';
import 'package:pure_live/features/live_play/logic/audio_focus.dart';
import 'package:pure_live/features/live_play/logic/background_playback.dart';
import 'package:pure_live/features/live_play/logic/mini_window.dart';
import 'package:pure_live/features/live_play/logic/player_standby.dart';
import 'package:pure_live/features/live_play/logic/predictive_back.dart';
import 'package:pure_live/features/live_play/logic/reconnect_watch.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/logic/room_layout.dart';
import 'package:pure_live/features/live_play/logic/room_orientation.dart';
import 'package:pure_live/features/live_play/logic/room_playlist.dart';
import 'package:pure_live/features/live_play/logic/room_refresh_rate.dart';
import 'package:pure_live/features/live_play/logic/room_runtime.dart';
import 'package:pure_live/features/live_play/logic/room_switch.dart';
import 'package:pure_live/features/live_play/mini/room_mini_window.dart';
import 'package:pure_live/features/live_play/player/player_controls.dart';
import 'package:pure_live/features/live_play/player/player_view.dart';
import 'package:pure_live/features/live_play/player/room_swipe.dart';
import 'package:pure_live/features/live_play/record/record_panel.dart';
import 'package:pure_live/features/live_play/replay/replay_remote.dart';
import 'package:pure_live/features/live_play/replay/room_replay_controls.dart';
import 'package:pure_live/features/live_play/switch_room/room_switch_panel.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/platform/overlay_window.dart';
import 'package:pure_live/platform/playback_keyboard_scope.dart';
import 'package:pure_live/platform/screen_orientation.dart';
import 'package:pure_live/platform/system_ui.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_observer.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/background/custom_background.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/remote/playback_remote.dart';
import 'package:pure_live/shared/remote/playback_target.dart';
import 'package:pure_live/shared/rooms/archive/archive_public_site.dart';
import 'package:pure_live/shared/rooms/archive/archive_rate_dialog.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/archive/bilibili_archive_controller.dart';
import 'package:pure_live/shared/rooms/auto_room_switch.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';
import 'package:pure_live/shared/rooms/room_rotation_dialog.dart';
import 'package:pure_live/shared/rooms/timed_room_rotation.dart';
import 'package:pure_live/shared/translate/glossary_manager_sheet.dart';
import 'package:pure_live/shared/translate/translation_control_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

part 'live_play_page_runtime.dart';
part 'live_play_page_display.dart';
part 'live_play_page_panels.dart';
part 'live_play_page_layouts.dart';

/// The room's clock: the danmaku filter, the gift lines' limit and combo
/// window go by it (tests replace it with their simulated time).
final Provider<DateTime Function()> roomClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The live room (argument: the `LiveRoom`, or a `LiveRoomArgs` with the
/// list it was opened from) (3.x `lib/modules/live_play`).
///
/// Routes: `RoutePath.kLivePlay`.
///
/// One room, one picture: the player is mounted once and moves between the
/// layouts ([RoomDisplay], docs/specs/UI.md §5.3), which follow the space
/// the page gets ([roomPageLayout]):
///
/// - 840 and wider: the picture beside the chat column (U.2d), which folds
///   away and stays folded for the next room;
/// - narrower: the picture on top and the strip and chat below, or for a
///   portrait stream the picture filling the area under a three-stop panel
///   (U.2b);
/// - under 480 high (a phone held sideways): the picture at the full height
///   and only the chat list on its right; the strip folds into the picture's
///   title (A07.17 c2);
/// - fullscreen (U.2c), the portrait fullscreen (U.2b) and, on desktops, the
///   in-window fullscreen.
///
/// The room details open over the chat (never over the picture). The record
/// and danmaku settings panels (U.2f) open under the picture in portrait and
/// on the right otherwise, never over the picture's left half; at the bottom
/// in the portrait fullscreen. Back and Esc close a panel first, then leave
/// fullscreen, then close the details, then the room. On Android the room
/// holds the system's back while it is open ([RoomBackChannel], F.1c).
///
/// U.2j: the room's player, danmaku and logic live in a [RoomRuntime]. When
/// the page closes with "退出小窗播放" on and the room playing, the in-app
/// floating window takes it over ([FloatingRoom]); opening the same room
/// again takes it back, so nothing is built twice. Closing without the
/// floating window stops the player and, unless "播放器强制销毁" is on, keeps
/// it for the next room ([PlayerStandby], F.1d). The picture's mini window
/// button ([RoomMiniWindow]) enters Android's picture-in-picture or shrinks a
/// desktop window to the mini window; the page then shows only the picture.
///
/// U.2b2: opened from a list ([LiveRoomArgs.playlist]) and with "竖屏全屏上下滑
/// 换台" on, the portrait fullscreen's middle third swipes up to the next
/// room of the list and down to the previous ([RoomSwipeController]). The
/// page stays and so does the player: the room's [RoomRuntime] is replaced
/// by one for the new room on the same session.
class LivePlayPage extends ConsumerStatefulWidget {
  /// Creates the page for [route].
  const new({required this.route, super.key});

  /// The path and arguments the page was opened with.
  final RouteArgs route;

  @override
  ConsumerState<LivePlayPage> createState() => _LivePlayPageState();
}

/// The settings the page's layout follows, read once per build.
typedef _LayoutSettings = ({
  bool adaptation,
  bool adaptiveHeight,
  String mode,
  String policy,
  bool collapsed,
  bool wideFooter,
  bool pickersInVideo,
  bool swipe,
});

class _LivePlayPageState extends ConsumerState<LivePlayPage> with SingleTickerProviderStateMixin {
  RoomRuntime? _runtime;
  final _pageRetired = Completer<void>();
  VoidCallback? _unregisterPresentation;
  bool _presentationHeld = false;
  RoomMiniWindow? _mini;

  /// Where the player waits for the next room (F.1d).
  PlayerStandby? _standby;

  /// The page closes on purpose (the desktop mini window's ✕): no floating
  /// window.
  bool _closingOnPurpose = false;
  late final SettingsStore _settings;
  LiveRoomController? _controller;
  AutoRoomSwitch? _autoRoomSwitch;
  bool _tvReplayEntered = false;
  StreamSubscription<PlaybackState>? _autoRoomStates;
  RoomOrientationChoice? _orientation;
  late ReconnectWatch _reconnect;
  StreamSubscription<PlaybackState>? _autoFullscreen;
  StreamSubscription<PlaybackState>? _shape;
  RoomDisplay _display = RoomDisplay.inline;

  /// A landscape fullscreen forced from a portrait room turns the phone back
  /// upright when it ends, auto-rotate on or off (appendix A 11).
  bool _restorePortrait = false;

  /// The screen was sideways when the fullscreen began (a tablet held so):
  /// leaving turns it back sideways, not upright (issue #5).
  bool _sidewaysBefore = false;
  bool _entryHint = false;
  bool _pip = false;
  bool _details = false;
  String? _problem;

  /// What the player found, or before the first frame what the platform
  /// declared: a portrait picture.
  final ValueNotifier<bool> _detectedPortrait = ValueNotifier(false);

  /// The record or danmaku settings panel (U.2f); one at a time, and not
  /// together with the details.
  final RoomPanelController _panels = RoomPanelController();
  VoidCallback? _releaseBackgroundSuppression;
  VoidCallback? _releaseQuietWindow;
  final FocusNode _roomKeys = FocusNode(debugLabel: 'room playback keys');
  final ReplayRemoteBinding _replayRemote = ReplayRemoteBinding();

  /// Ticks when the IPTV guide should show the programme being watched
  /// (U.2g c16: the picture's guide button, the replay mark).
  final ValueNotifier<int> _guideReveal = ValueNotifier(0);

  /// The IPTV guide's column is folded away (wide windows, U.2g c16).
  bool _guideFolded = false;

  /// The local interaction in this room (U.2k).
  LocalRoomSession? _local;

  /// The display's refresh rate follows the video's frame rate (U.2i).
  RoomRefreshRate? _refreshRate;

  /// The list the portrait fullscreen swipes through (U.2b2): the one the
  /// room was opened from, or the group of the switch panel a room was
  /// picked from (U.2m c2); null for a lone room.
  RoomPlaylist? _playlist;
  late final TimedRoomRotation _rotation = TimedRoomRotation(switchTo: _rotateTo);
  late final AppLifecycleListener _rotationLifecycle;
  List<LiveRoom> _rotationRooms = const [];
  bool _rotationForeground = true;
  StreamSubscription<List<LiveRoom>>? _queueRotationEdits;

  /// The list the room was opened from, as it came (the switch panel's
  /// "来源列表", U.2m c5).
  List<LiveRoom> _source = const [];

  /// The switch panel's group, kept while the page stays (U.2m X1).
  final ValueNotifier<RoomSwitchGroup?> _switchGroup = ValueNotifier(null);

  /// The portrait fullscreen's swipe between the rooms of [_playlist]; its
  /// motion runs on the page's ticker, since the stage of a room swiped to
  /// is built afresh while it lands (A03.3).
  late final RoomSwipeController _swipe;

  /// A room swiped away still stopping the player, or null: the next room
  /// starts once it is done, and every stop waits for the one before (the
  /// session takes one stop at a time).
  Future<void>? _handover;

  /// Counts the rooms shown: the page's room parts are built afresh for each.
  int _roomEpoch = 0;

  /// The chat's tab and place and the portrait panel's stop while the page
  /// swaps layouts (B09 c4, audit B-12); a room switched to starts afresh
  /// but keeps the stop.
  RoomViewMemory _memory = RoomViewMemory();

  /// One player element for every layout (normal, fullscreen,
  /// picture-in-picture): its controls' state and the picture survive the
  /// switches instead of being built anew (M13.16). A new room swiped to
  /// gets a new one (U.2b2).
  GlobalKey _playerKey = GlobalKey(debugLabel: 'room-player');

  /// Whether the page closes into the app's floating window (A07.25).
  bool _intoOverlay = false;

  /// Whether the page closes into the in-app floating window whatever
  /// "离开直播间时小窗播放" says: the mini window button (A07.25 c7).
  bool _intoMini = false;

  /// Where the picture was as the page closed (A07.25 M1).
  Rect? _leavingPicture;

  /// Whether the floating window already plays the room (A07.25 M1).
  bool _handedOver = false;

  RoomPlatform get _platform => RoomPlatform.current();

  // MediaQuery here belongs to this app window, not the underlying video area.
  bool get _compactPortraitChrome =>
      _platform.mobile &&
      MediaQuery.navigationModeOf(context) != NavigationMode.directional &&
      MediaQuery.orientationOf(context) == Orientation.portrait;

  late final RoomCommands _commands = _RoomMenu(this);
  PlaybackRemote? _remote;
  RemotePlaybackTarget? _remoteTarget;
  bool _projectionWindow = false;

  void _mutate(VoidCallback fn) => setState(fn);

  // Real instance methods so addListener/removeListener share canonical tear-off identity.
  void _syncAutoRoomSwitch() => _handleAutoRoomSwitch();
  void _windowFullScreenChanged() => _handleWindowFullScreenChanged();
  void _overlayShown() => _handleOverlayShown();
  void _onMini() => _handleMiniChanged();
  void _onPanel() => _handlePanelChanged();

  @override
  void initState() {
    super.initState();
    _releaseQuietWindow = LiveTransitionQuietGate.beginQuietWindow();
    _releaseBackgroundSuppression = CustomBackgroundFrame.suppressForPlayback();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _rotationForeground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _rotationLifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _rotationForeground = state == AppLifecycleState.resumed;
        _syncAutoRoomSwitch();
      },
    );
    _panels.addListener(_syncAutoRoomSwitch);
    RoomCommands.current.value = _commands;
    DesktopWindow.fullScreen.addListener(_windowFullScreenChanged);
    OverlayWindow.active.addListener(_overlayShown);
    _swipe = RoomSwipeController(onSwitch: _swipeTo, vsync: this);
    final (room, playlist) = switch (widget.route.arguments) {
      ArchiveRoomArguments(:final selection) => (selection.presenter, const <LiveRoom>[]),
      LiveRoomArgs(:final room, :final playlist) => (room, playlist),
      final LiveRoom room => (room, const <LiveRoom>[]),
      _ => (null, const <LiveRoom>[]),
    };
    if (room == null) {
      _problem = i18n('get_room_info_failed_retry');
      return;
    }
    final site =
        ref.read(sitesProvider).maybeOf(room.platform) ??
        switch (widget.route.arguments) {
          ArchiveRoomArguments(:final selection) => PublicVideoArchiveSite.forSelection(
            selection,
            ref.read(publicVideoSourcesProvider),
          ),
          _ => null,
        };
    if (site == null) {
      _problem = i18n('platform_retired');
      return;
    }
    final store = ref.read(storeProvider);
    final services = ref.read(appServicesProvider);
    _remote = services.remoteControl;
    _projectionWindow = services.launch.projection && !services.launch.isPrimary;
    _remoteTarget = playbackRemoteTarget(
      available: () => mounted && (ModalRoute.isCurrentOf(context) ?? true),
      room: () => _controller?.room,
      session: () => _controller?.session,
      refresh: () async => await _controller?.load(),
      volume: (value) async => await _controller?.setVolume(value, save: true),
      navigation: {
        'fullscreen': () async {
          _commands.toggleFullScreen();
          return true;
        },
        'danmaku': () async {
          await _commands.toggleDanmaku();
          return true;
        },
        'back': () async {
          await AppNavigator.mouseBack();
          return true;
        },
        'previous': () async => _remoteChannel(-1),
        'up': () async => _remoteChannel(-1),
        'next': () async => _remoteChannel(1),
        'down': () async => _remoteChannel(1),
      },
    );
    _remote!.register(_remoteTarget!);
    _settings = store.settings;
    _autoRoomSwitch = AutoRoomSwitch(
      store: store,
      onRefresh: () async => await _controller?.load(preservePause: true),
      siteOf: ref.read(sitesProvider).maybeOf,
      maySwitch: () =>
          !_rotation.active &&
          mounted &&
          !(_controller?.interruptionHeld ?? false) &&
          !(_controller?.isArchive ?? false) &&
          _controller?.sleepDeadline == null &&
          !(_controller?.sleepTimerFinished ?? false) &&
          (ModalRoute.isCurrentOf(context) ?? true) &&
          (_controller?.mayAutoStart?.call() ?? true),
      onSwitch: (next) {
        if (!mounted) return;
        _playlist = RoomPlaylist(_playlist?.rooms ?? const [], current: next);
        _switchRoom(next, automatic: true);
        AppNavigator.toast(i18n('auto_room_switched', args: {'name': next.nick}));
      },
      onExhausted: () => AppNavigator.toast(i18n('auto_room_switch_stopped')),
    );
    liveRouteObserver.topPage.addListener(_syncAutoRoomSwitch);
    liveRouteObserver.openPopups.addListener(_syncAutoRoomSwitch);
    final standby = ref.read(playerStandbyProvider);
    _standby = standby;
    if (playlist.isNotEmpty) _playlist = RoomPlaylist(playlist, current: room);
    _source = playlist;
    // The same room still playing in the floating window plays on here; any
    // other floating room stops (3.x `toLiveRoomDetail`).
    final adopted = FloatingRoom.instance.claim(room);
    final RoomRuntime runtime;
    if (adopted != null) {
      runtime = adopted;
    } else {
      final config = _LivePlayPageRuntime._engineConfig(store.settings);
      final key = _LivePlayPageRuntime.engineConfigKey(config);
      // The player the last room left, when it is configured the same way.
      final session = standby.take(config: key) ?? ref.read(playbackSessionFactoryProvider)(config: config);
      runtime = _newRuntime(
        room,
        site,
        session: session,
        playerConfig: key,
        initialArchive: widget.route.arguments is ArchiveRoomArguments
            ? (widget.route.arguments! as ArchiveRoomArguments).selection
            : null,
      );
    }
    _attachRoom(runtime);
    final session = runtime.session;
    final controller = runtime.controller;
    _panels.addListener(_onPanel);
    _refreshRate = RoomRefreshRate(session: session, settings: store.settings)..start();
    // F.1b: before the first frame the size the platform declares for the
    // line lays the room out (3.x `LiveStreamGeometryHint`); the decoder's
    // wins once known.
    _detectedPortrait.value = session.state.expectsPortrait;
    unawaited(_shape?.cancel());
    _shape = session.states.listen((state) {
      if (state.expectsPortrait != _detectedPortrait.value) _detectedPortrait.value = state.expectsPortrait;
    });
    final autoFullscreen =
        store.settings.get(Settings.enableFullScreenDefault) ||
        (widget.route.arguments is LiveRoomArgs && (widget.route.arguments! as LiveRoomArgs).startFullscreen);
    if (adopted != null && session.state.status == PlaybackStatus.playing && autoFullscreen) {
      // Back from the floating window the stream already plays.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _display == RoomDisplay.inline) unawaited(_enterFullscreen());
      });
    } else if (autoFullscreen) {
      // 3.x entered fullscreen once the stream played.
      unawaited(_autoFullscreen?.cancel());
      _autoFullscreen = session.states.listen((state) {
        if (state.status != PlaybackStatus.playing) return;
        unawaited(_autoFullscreen?.cancel());
        _autoFullscreen = null;
        if (mounted && _display == RoomDisplay.inline) unawaited(_enterFullscreen());
      });
    }
    if (adopted == null) unawaited(controller.start());
    if (widget.route.arguments case final ArchiveRoomArguments args) {
      args.onRetire?.call(_pageRetired.future);
    }
    // F.1c (3.x `LivePlayBackScope`): Android hands every back to the room
    // while it is open, before Flutter could pop it.
    if (_platform.android) unawaited(RoomBackChannel.instance.hold(this, _nativeBack));
  }

  @override
  void dispose() {
    _releaseBackgroundSuppression?.call();
    _releaseBackgroundSuppression = null;
    final exitBarriers = <Future<void>>[];
    _unregisterPresentation?.call();
    _unregisterPresentation = null;
    _rotationLifecycle.dispose();
    unawaited(_queueRotationEdits?.cancel());
    _queueRotationEdits = null;
    _roomKeys.dispose();
    _panels.removeListener(_syncAutoRoomSwitch);
    _rotation.dispose();
    if (_remoteTarget case final target?) _remote?.unregister(target);
    _remoteTarget = null;
    _autoRoomSwitch?.dispose();
    _autoRoomSwitch = null;
    liveRouteObserver.topPage.removeListener(_syncAutoRoomSwitch);
    liveRouteObserver.openPopups.removeListener(_syncAutoRoomSwitch);
    _controller?.removeListener(_syncAutoRoomSwitch);
    unawaited(_autoRoomStates?.cancel());
    _autoRoomStates = null;
    if (identical(RoomCommands.current.value, _commands)) RoomCommands.current.value = null;
    DesktopWindow.fullScreen.removeListener(_windowFullScreenChanged);
    OverlayWindow.active.removeListener(_overlayShown);
    exitBarriers.add(RoomBackChannel.instance.release(this));
    unawaited(_autoFullscreen?.cancel());
    _autoFullscreen = null;
    unawaited(_shape?.cancel());
    _shape = null;
    final mini = _mini;
    _mini = null;
    if (mini != null) {
      mini.removeListener(_onMini);
      // A room leaving while the window is its mini window gives the window
      // back first.
      if (mini.desktop) exitBarriers.add(DesktopWindow.exitMini());
      mini.dispose();
    }
    final fullscreen = _display == RoomDisplay.fullscreen || _display == RoomDisplay.portraitFullscreen;
    if (fullscreen && _platform.mobile) exitBarriers.add(_restoreSystemUi(upright: _restorePortrait));
    // The brightness gesture overrides the window's only inside the room.
    exitBarriers.add(DeviceControls.resetBrightness());
    // The projection window outlives each room. Its replacement may already
    // be fullscreen when this old page finishes its route transition.
    if (fullscreen && _platform.desktop && !_projectionWindow) {
      exitBarriers.add(DesktopWindow.setFullScreen(on: false));
    }
    _refreshRate?.dispose();
    _refreshRate = null;
    _swipe.dispose();
    _switchGroup.dispose();
    _detectedPortrait.dispose();
    _guideReveal.dispose();
    _local?.dispose();
    _local = null;
    _panels
      ..removeListener(_onPanel)
      ..dispose();
    final runtime = _runtime;
    if (widget.route.arguments case final ArchiveRoomArguments args when runtime != null) {
      final archive = runtime.controller.archive;
      final video = archive?.video;
      args.onProgress?.call(
        runtime.controller.archiveSelection?.recording.id ?? args.selection.recording.id,
        video is BilibiliArchivePart ? video.part.page : null,
        archive?.position ?? Duration.zero,
      );
    }
    if (runtime != null) exitBarriers.add(runtime.retirement);
    // Handed to the floating window as the page began to close (A07.25 M1).
    if (runtime != null && !_handedOver) {
      final floating = FloatingRoom.instance;
      final float =
          _intoMini ||
          _intoOverlay ||
          shouldFloatOnLeave(
            enabled: _settings.get(Settings.floatPlay),
            stage: runtime.controller.stage,
            suppressed:
                _closingOnPurpose ||
                (widget.route.arguments is LiveRoomArgs && (widget.route.arguments! as LiveRoomArgs).appointment),
            topRoute: liveRouteObserver.currentRoute.value,
          );
      final standby = _standby;
      if (float && floating.canShow) {
        // A07.25 M1: the window comes out of where the picture was.
        floating.show(runtime, from: _leavingPicture);
      } else {
        final Future<void> Function() release;
        if (standby == null || _settings.get(Settings.useHardStopOnExit)) {
          release = runtime.dispose;
        } else {
          // "播放器强制销毁" off (3.x default): the stopped player waits for
          // the next room (F.1d).
          release = () => runtime.dispose(keep: (session) => standby.keep(session, config: runtime.playerConfig));
        }
        // A swipe still stopping the player goes first (U.2b2).
        final pending = _handover;
        // Stopping can settle shared watch-time notifiers observed by the
        // replacement room. Do that after the widget-unmount lock is released.
        unawaited(
          Future<void>.microtask(() async {
            if (pending != null) await pending;
            await release();
          }),
        );
      }
    }
    unawaited(_pageRetired.future.catchError((Object _) {}));
    unawaited(
      Future.wait(exitBarriers).then<void>(
        (_) {
          _pageRetired.complete();
        },
        onError: (Object error, StackTrace stack) {
          _pageRetired.completeError(error, stack);
        },
      ),
    );
    _releaseQuietWindow?.call();
    _releaseQuietWindow = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final runtime = _runtime;
    if (runtime == null) return _buildRoom(context);
    return ValueListenableBuilder<bool>(
      valueListenable: runtime.retiring,
      builder: (context, retiring, _) => retiring ? const SizedBox.shrink() : _buildRoom(context),
    );
  }

  Widget _buildRoom(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return Scaffold(
        backgroundColor: CustomBackgroundFrame.baseBackgroundColorOf(context),
        appBar: AppBar(),
        body: AppStatusView(type: AppStatusType.error, title: _problem, subtitle: ''),
      );
    }
    // The layout follows these settings; read here so a change rebuilds.
    final settings = (
      adaptation: watchSetting(ref, Settings.enablePortraitStreamAdaptation),
      adaptiveHeight: watchSetting(ref, Settings.portraitAdaptiveHeight),
      mode: watchSetting(ref, Settings.portraitLayoutMode),
      policy: watchSetting(ref, Settings.portraitFullscreenPolicy),
      collapsed: watchSetting(ref, Settings.livePlayChatCollapsed),
      wideFooter: watchSetting(ref, Settings.livePlayWideFooter),
      pickersInVideo: watchSetting(ref, Settings.livePlayPickersInVideo),
      swipe: watchSetting(ref, Settings.portraitFullscreenSwipeSwitch),
    );
    return RoomMiniScope(
      notifier: _mini!,
      child: LocalRoomScope(
        session: _local!,
        child: RoomPanelScope(
          notifier: _panels,
          child: IptvGuideScope(
            reveal: _revealGuide,
            // A room swiped to (U.2b2) builds its parts afresh.
            child: KeyedSubtree(
              key: ValueKey(_roomEpoch),
              child: ListenableBuilder(
                listenable: Listenable.merge([_orientation, _detectedPortrait]),
                builder: (context, _) => _page(context, controller, settings),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The room's part of the Mac's "播放" menu (A18.2 c4): what space, R and F
/// do here.
final class _RoomMenu implements RoomCommands {
  new(this._state);

  final _LivePlayPageState _state;

  @override
  Future<void> togglePlay() async => await _state._controller?.togglePlayback();

  @override
  Future<void> refresh() async => await _state._controller?.load();

  @override
  void toggleFullScreen() {
    if (_state.mounted && !(_state._mini?.desktop ?? false)) _state._toggleFullscreen();
  }

  @override
  void toggleWindowFullScreen() {
    if (_state.mounted && _state._platform.desktop) _state._toggleWindowFullscreen();
  }

  @override
  Future<void> toggleDanmaku() async {
    final settings = _state.ref.read(storeProvider).settings;
    await settings.set(Settings.hideDanmaku, !settings.get(Settings.hideDanmaku));
  }

  @override
  void danmakuSettings() => _state._panels.open(RoomPanelKind.danmaku);

  @override
  Future<void> toggleAudioOnly() async {
    final controller = _state._controller;
    if (controller == null || controller.stage != RoomStage.playing) return;
    await controller.setAudioOnly(enabled: !controller.audioOnly);
  }

  @override
  void volume() => _state._panels.open(RoomPanelKind.volume);

  @override
  void record() => _state._panels.open(RoomPanelKind.record);
}
