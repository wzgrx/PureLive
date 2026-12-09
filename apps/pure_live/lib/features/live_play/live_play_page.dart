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

  @override
  void initState() {
    super.initState();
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
      final config = _engineConfig(store.settings);
      final key = engineConfigKey(config);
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

  /// The parts of [room] on [site], playing on [session].
  RoomRuntime _newRuntime(
    LiveRoom room,
    LiveSite site, {
    required PlaybackSession session,
    required Object? playerConfig,
    bool initialAudioOnly = false,
    ArchiveSelection? initialArchive,
  }) {
    final store = ref.read(storeProvider);
    final danmaku = ref.read(danmakuProvider);
    final sites = ref.read(sitesProvider);
    final controller = LiveRoomController(
      room: room,
      site: site,
      archiveSiteOf: sites.maybeOf,
      initialArchive: initialArchive,
      archiveFactory: roomArchiveFactory(
        ref,
        session,
        firstVolume: initialArchive == null
            ? null
            : store.settings.get(Settings.globalVolumeMute)
            ? 0
            : store.settings.get(_platform.mobile ? Settings.defaultMobileVolume : Settings.defaultDesktopVolume),
      ),
      session: session,
      danmaku: danmaku.connectionFor(site.id),
      danmakuSupported: danmaku.supports(site.id),
      store: store,
      interruptions: PlaybackInterruptionRegistry.instance,
      mayRestoreInterruption: () =>
          mounted && _rotationForeground && liveRouteObserver.isPageVisible(ModalRoute.of(context)),
      mobile: _platform.mobile,
      toast: (message) => AppNavigator.toast(message),
      // 3.x's automatic ASMR mode: Android only.
      sleepSessionOnStart: _platform.android && store.settings.get(Settings.enableAsmrSleepMode),
      network: ref.read(networkProbeProvider),
      emotes: ref.read(emoteLibraryProvider),
      now: ref.read(roomClockProvider),
      initialAudioOnly: initialAudioOnly,
    );
    final background = RoomBackgroundPolicy(
      controller: controller,
      settings: store.settings,
      desktop: _platform.desktop,
      desktopMinimized: _platform.desktop ? DesktopWindow.minimized : null,
      // O01.3: a stream that failed away from the app is tried again as
      // soon as a network is back.
      online: ref.read(networkChangesProvider).map((kind) => kind != NetworkKind.none),
    )..start();
    final audioFocus = SystemAudioFocus.available
        ? (RoomAudioFocus(
            session: session,
            port: SystemAudioFocus.instance,
            mixWithOthers: store.settings.get(Settings.allowAudioMixing),
            mixingChanges: store.settings.watch(Settings.allowAudioMixing).skip(1),
            // Where the background policy would not let it play, the end
            // of a call waits for the app to come back.
            mayPlayNow: () =>
                !controller.interruptionHeld &&
                (background.mayStartInBackground ||
                    shouldContinueInBackground(
                      backgroundPlaybackEnabled: store.settings.get(Settings.enableBackgroundPlay),
                      sleepSessionActive: controller.sleepSessionActive,
                    )),
          )..start())
        : null;
    if (audioFocus != null) {
      // O01.3: a call away from the app keeps the foreground service until
      // the room resumes; a pause from the notification cancels the resume.
      background
        ..interrupted = (() => audioFocus.pausedUntilInterruptionEnds)
        ..onUserPause = audioFocus.forgetResume;
    }
    return RoomRuntime(
      controller: controller,
      session: session,
      orientation: RoomOrientationChoice(settings: store.settings, room: room),
      reconnect: ReconnectWatch(session.states),
      background: background,
      audioFocus: audioFocus,
      playerConfig: playerConfig,
      detachOnTaskRemoval: () {
        if (mounted) {
          _closingOnPurpose = true;
          AppNavigator.offAllNamed(RoutePath.kInitial);
        }
      },
    );
  }

  /// Makes [runtime] the page's room, with this visit's local interaction
  /// (U.2k: it holds no subscription, so the room it talks to may be one the
  /// floating window hands back, U.2j) and mini window (U.2j).
  void _attachRoom(RoomRuntime runtime, {bool automatic = false}) {
    _runtime = runtime;
    _unregisterPresentation ??= PlaybackInterruptionRegistry.instance.register(
      resource: this,
      owner: this,
      suspend: _suspendPresentation,
    );
    if (widget.route.arguments case LiveRoomArgs(:final onRetire)) {
      onRetire?.call(_pageRetired.future);
    }
    if (widget.route.arguments case final ArchiveRoomArguments args) {
      args.onRetire?.call(_pageRetired.future);
    }
    final controller = _controller = runtime.controller;
    _autoRoomSwitch?.setRoom(controller.room, automatic: automatic);
    controller.addListener(_syncAutoRoomSwitch);
    _autoRoomStates = runtime.session.states.listen((_) => _syncAutoRoomSwitch());
    _syncAutoRoomSwitch();
    _orientation = runtime.orientation;
    _reconnect = runtime.reconnect;
    final store = ref.read(storeProvider);
    final settings = store.settings;
    _local = LocalRoomSession(
      interaction: ref.read(localInteractionProvider),
      room: controller,
      overlayShown: () => localOverlayShown(settings),
      toast: (message) => AppNavigator.toast(message),
      // D08.1 c6: what was sent here before comes back.
      events: store.localEvents,
    );
    _mini =
        RoomMiniWindow(
            controller: controller,
            settings: settings,
            leaveFullscreen: _exitFullscreen,
            closeRoom: _closeOnPurpose,
            shrinkToMini: _shrinkToMini,
          )
          ..addListener(_onMini)
          ..startAutoPip();
  }

  Future<PlaybackInterruptionRestore?> _suspendPresentation() async {
    if (!mounted || _presentationHeld) return null;
    final runtime = _runtime;
    final display = _display;
    final systemFullscreen = DesktopWindow.fullScreen.value;
    final sideways = MediaQuery.orientationOf(context) == Orientation.landscape;
    final forceLandscape = _restorePortrait;
    final policy = FullscreenOrientation.of(_layoutSettings().policy);
    _presentationHeld = true;
    Future<void> restore(bool resume) async {
      try {
        bool current() =>
            resume &&
            mounted &&
            identical(_runtime, runtime) &&
            _rotationForeground &&
            liveRouteObserver.isPageVisible(ModalRoute.of(context));
        if (!current()) return;
        if (_display != display) setState(() => _display = display);
        if (_platform.desktop) {
          await DesktopWindow.setFullScreen(on: systemFullscreen);
          return;
        }
        if (!_platform.mobile) return;
        if (display == RoomDisplay.inline) {
          await SystemUiVisibility.restore();
          if (current()) await ScreenOrientation.restore(sideways: sideways);
          return;
        }
        await SystemUiVisibility.fullscreen();
        if (!current()) return;
        if (display == RoomDisplay.portraitFullscreen) {
          await ScreenOrientation.portrait();
        } else if (!forceLandscape && policy == FullscreenOrientation.followSystem) {
          await ScreenOrientation.free();
        } else {
          await ScreenOrientation.landscape();
        }
      } finally {
        _presentationHeld = false;
      }
    }

    return restore;
  }

  /// Lets go of the parts [_attachRoom] made.
  void _detachRoom() {
    _controller?.removeListener(_syncAutoRoomSwitch);
    unawaited(_autoRoomStates?.cancel());
    _autoRoomStates = null;
    _local?.dispose();
    _mini
      ?..removeListener(_onMini)
      ..dispose();
  }

  void _syncAutoRoomSwitch() {
    final controller = _controller;
    if (controller == null) return;
    controller.reevaluateInterruptionRestoration();
    final television = ref.read(televisionDeviceProvider);
    final tvReplay = controller.isArchive && showsTvInterface(ref.read(storeProvider).settings, television: television);
    if (!tvReplay) {
      _tvReplayEntered = false;
    } else if (!_tvReplayEntered) {
      _tvReplayEntered = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(controller, _controller) && controller.isArchive && _display == RoomDisplay.inline) {
          unawaited(_enterFullscreen(landscape: true));
        }
      });
    }
    if (_rotation.active) _rotation.observe(controller.room, eligible: _canRotate);
    _autoRoomSwitch?.update(
      room: controller.room,
      playback: controller.session.state,
      resolving: controller.stage == RoomStage.loading || controller.switching || controller.switchingLine,
      unavailable: controller.stage == RoomStage.unplayable || controller.stage == RoomStage.failed,
      replay: controller.playingCarousel,
    );
  }

  bool get _canRotate {
    final controller = _controller;
    return mounted &&
        _rotationForeground &&
        !_pip &&
        !_details &&
        _panels.value == null &&
        (ModalRoute.isCurrentOf(context) ?? true) &&
        controller != null &&
        !controller.interruptionHeld &&
        !controller.isArchive &&
        !controller.switching &&
        !controller.switchingLine &&
        controller.sleepDeadline == null &&
        !controller.sleepTimerFinished &&
        (controller.stage == RoomStage.playing && controller.session.state.status == PlaybackStatus.playing ||
            controller.stage == RoomStage.offline && controller.room.isExplicitlyOfflineNow ||
            controller.stage == RoomStage.unplayable);
  }

  void _startRoomRotation(List<LiveRoom> rooms, RoomRotationOptions options) {
    final current = _controller?.room;
    final sites = ref.read(sitesProvider);
    final eligible = rooms.where((room) => sites.maybeOf(room.platform) != null).toList();
    if (current == null || eligible.length < 2) {
      AppNavigator.toast(i18n('room_rotation_unavailable'));
      return;
    }
    if (!eligible.any(current.hasSameIdentity)) _pickRoom(eligible.first, eligible);
    unawaited(saveRoomRotationOptions(ref.read(storeProvider).settings, options));
    setState(() {
      _rotationRooms = List.unmodifiable(eligible);
      _rotation.start(_rotationRooms, interval: options.interval, order: options.order);
    });
    unawaited(_queueRotationEdits?.cancel());
    _queueRotationEdits = ref
        .read(storeProvider)
        .savedRoomQueue
        .watch()
        .listen(
          (rooms) {
            if (!mounted || !_rotation.active) return;
            final available = rooms.where((room) => ref.read(sitesProvider).maybeOf(room.platform) != null).toList();
            if (_rotation.updateRooms(available)) setState(() => _rotationRooms = List.unmodifiable(available));
            if (!_rotation.active) {
              unawaited(_queueRotationEdits?.cancel());
              _queueRotationEdits = null;
            }
            _syncAutoRoomSwitch();
          },
          onError: (Object _) {
            if (mounted) {
              _stopRoomRotation();
              AppNavigator.toast(i18n('room_rotation_queue_failed'));
            }
          },
        );
    _panels.close();
    _syncAutoRoomSwitch();
  }

  void _stopRoomRotation() {
    unawaited(_queueRotationEdits?.cancel());
    _queueRotationEdits = null;
    setState(() {
      _rotation.stop();
      _rotationRooms = const [];
    });
  }

  bool _rotateTo(LiveRoom next) {
    if (!_canRotate || ref.read(sitesProvider).maybeOf(next.platform) == null) return false;
    _playlist = RoomPlaylist(_rotationRooms, current: next);
    _switchRoom(next, automatic: true);
    return true;
  }

  /// The portrait fullscreen's swipe let go past the switch (U.2b2): the
  /// room [step] places along the list.
  void _swipeTo(int step) {
    final playlist = _playlist;
    if (!mounted || playlist == null || !playlist.swipeable || _display != RoomDisplay.portraitFullscreen) return;
    _switchRoom(playlist.move(step));
  }

  bool _remoteChannel(int step) {
    final playlist = _playlist;
    if (!mounted || playlist == null || !playlist.swipeable) return false;
    _switchRoom(playlist.move(step));
    return true;
  }

  /// A room picked in the switch panel (U.2m c2): shown in this page on the
  /// same player, staying in fullscreen, like a swipe; the portrait
  /// fullscreen then swipes through [group], the list it was picked from.
  void _pickRoom(LiveRoom room, List<LiveRoom> group) {
    final sites = ref.read(sitesProvider);
    if (sites.maybeOf(room.platform) == null) {
      AppNavigator.toast(i18n('platform_retired'));
      return;
    }
    final usable = [
      for (final item in group)
        if (sites.maybeOf(item.platform) != null) item,
    ];
    _playlist = usable.isEmpty ? null : RoomPlaylist(usable, current: room);
    _switchRoom(room);
  }

  /// Shows [room] in this page on the same player (3.x `switchRoom` kept the
  /// page too): the room before stops and lets the player go, then [room]
  /// starts on it. Swipes meanwhile wait their turn, and only the last room
  /// starts.
  void _switchRoom(LiveRoom room, {bool automatic = false}) {
    final old = _runtime;
    final site = ref.read(sitesProvider).maybeOf(room.platform);
    if (old == null || site == null) return;
    if (!automatic && _rotation.active) _stopRoomRotation();
    unawaited(_autoFullscreen?.cancel());
    _autoFullscreen = null;
    _panels.close();
    _detachRoom();
    final runtime = _newRuntime(
      room,
      site,
      session: old.session,
      playerConfig: old.playerConfig,
      initialAudioOnly: automatic && old.controller.audioOnly,
    );
    setState(() {
      _attachRoom(runtime, automatic: automatic);
      // Everything of the room before is built afresh, the player too.
      _roomEpoch++;
      _memory = RoomViewMemory(panelStop: _memory.panelStop);
      _playerKey = GlobalKey(debugLabel: 'room-player');
      _details = false;
      _entryHint = false;
    });
    Future<void> release() async {
      try {
        // Handed over only once stopped: a stop still running would stop
        // what the next room opens.
        await old.dispose(keep: (_) {});
      } on Object catch (error, stack) {
        developer.log('Releasing the room before failed', name: 'LivePlay', error: error, stackTrace: stack);
      }
    }

    final previous = _handover;
    final handover = _handover = previous == null ? release() : previous.then((_) => release());
    unawaited(
      handover.whenComplete(() {
        if (identical(_handover, handover)) _handover = null;
        if (mounted && identical(_runtime, runtime) && !runtime.disposed) unawaited(runtime.controller.start());
      }),
    );
  }

  /// The player settings (M9) as the engine's configuration.
  static MpvEngineConfig _engineConfig(SettingsStore settings) => MpvEngineConfig(
    platform: mpvPlatformOf(defaultTargetPlatform) ?? MpvPlatform.linux,
    hardwareDecoding: settings.get(Settings.enableCodec),
    customOutput: settings.get(Settings.customPlayerOutput),
    standaloneWindow: settings.get(Settings.standaloneMpvWindow),
    videoOutputDriver: settings.get(Settings.videoOutputDriver),
    hardwareDecoder: settings.get(Settings.videoHardwareDecoder),
    audioOutputDriver: settings.get(Settings.audioOutputDriver),
    androidCompatibility: settings.get(Settings.playerCompatMode),
    rtxVideoSuperResolution: settings.get(Settings.enableRtxVsr),
    volumeGainDb: settings.get(Settings.volumeBoostDb),
    liveRewindEnabled: settings.get(Settings.livePlayRewind),
    liveRewindDiskMiB: settings.get(Settings.livePlayRewindMiB),
  );

  /// What decides whether a kept player fits ([PlayerStandby]): every field
  /// of [config] (it has no `==`).
  static Object engineConfigKey(MpvEngineConfig config) => (
    config.platform,
    config.hardwareDecoding,
    config.customOutput,
    config.standaloneWindow,
    config.videoOutputDriver,
    config.hardwareDecoder,
    config.audioOutputDriver,
    config.androidCompatibility,
    config.androidSurfaceView,
    config.rtxVideoSuperResolution,
    config.volumeGainDb,
    config.liveRewindEnabled,
    config.liveRewindDiskMiB,
  );

  /// Picture-in-picture or the desktop mini window began or ended.
  void _onMini() {
    final mini = _mini;
    if (mounted && mini != null) setState(() => _pip = mini.compact);
  }

  /// The desktop mini window's ✕ (J3): the room closes without the floating
  /// window, back to the page before it.
  void _closeOnPurpose() {
    if (!mounted) return;
    _closingOnPurpose = true;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      AppNavigator.offAllNamed(RoutePath.kInitial);
    }
  }

  void _onPanel() {
    if (!mounted) return;
    setState(() {
      if (_panels.value != null) _details = false;
    });
  }

  @override
  void dispose() {
    final exitBarriers = <Future<void>>[];
    _unregisterPresentation?.call();
    _rotationLifecycle.dispose();
    unawaited(_queueRotationEdits?.cancel());
    _roomKeys.dispose();
    _panels.removeListener(_syncAutoRoomSwitch);
    _rotation.dispose();
    if (_remoteTarget case final target?) _remote?.unregister(target);
    _autoRoomSwitch?.dispose();
    liveRouteObserver.topPage.removeListener(_syncAutoRoomSwitch);
    liveRouteObserver.openPopups.removeListener(_syncAutoRoomSwitch);
    _controller?.removeListener(_syncAutoRoomSwitch);
    unawaited(_autoRoomStates?.cancel());
    if (identical(RoomCommands.current.value, _commands)) RoomCommands.current.value = null;
    DesktopWindow.fullScreen.removeListener(_windowFullScreenChanged);
    OverlayWindow.active.removeListener(_overlayShown);
    exitBarriers.add(RoomBackChannel.instance.release(this));
    unawaited(_autoFullscreen?.cancel());
    unawaited(_shape?.cancel());
    final mini = _mini;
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
    _swipe.dispose();
    _switchGroup.dispose();
    _detectedPortrait.dispose();
    _guideReveal.dispose();
    _local?.dispose();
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
    super.dispose();
  }

  /// Whether the stream is laid out as portrait: the room's orientation
  /// choice over what the player found, with portrait adaptation on.
  bool _portraitStream(_LayoutSettings settings) =>
      settings.adaptation &&
      isPortraitLayout(_orientation?.value ?? RoomOrientation.automatic, detected: _detectedPortrait.value);

  _LayoutSettings _layoutSettings() => (
    adaptation: ref.read(storeProvider).settings.get(Settings.enablePortraitStreamAdaptation),
    adaptiveHeight: ref.read(storeProvider).settings.get(Settings.portraitAdaptiveHeight),
    mode: ref.read(storeProvider).settings.get(Settings.portraitLayoutMode),
    policy: ref.read(storeProvider).settings.get(Settings.portraitFullscreenPolicy),
    collapsed: ref.read(storeProvider).settings.get(Settings.livePlayChatCollapsed),
    wideFooter: ref.read(storeProvider).settings.get(Settings.livePlayWideFooter),
    pickersInVideo: ref.read(storeProvider).settings.get(Settings.livePlayPickersInVideo),
    swipe: ref.read(storeProvider).settings.get(Settings.portraitFullscreenSwipeSwitch),
  );

  /// Enters fullscreen: the portrait fullscreen for a portrait stream on a
  /// phone (U.2b change 5, whatever the room layout), else the landscape
  /// one; [landscape] forces a one-off landscape fullscreen ("横屏全屏") that
  /// turns the phone back upright when it ends.
  Future<void> _enterFullscreen({bool landscape = false}) async {
    if (_display != RoomDisplay.inline && _display != RoomDisplay.windowFullscreen) return;
    final settings = _layoutSettings();
    final orientation = FullscreenOrientation.of(settings.policy);
    final mobile = _platform.mobile;
    final portrait =
        !landscape &&
        portraitFullscreenEligible(
          mobile: mobile,
          portraitStream: _portraitStream(settings),
          adaptation: settings.adaptation,
          policy: settings.policy,
        );
    setState(() {
      _display = portrait ? RoomDisplay.portraitFullscreen : RoomDisplay.fullscreen;
      _entryHint = portrait;
    });
    if (!mobile) {
      // The whole window on desktops (3.x `WindowHelper`; window_manager).
      await DesktopWindow.setFullScreen(on: true);
      return;
    }
    _restorePortrait = landscape;
    _sidewaysBefore = mounted && MediaQuery.orientationOf(context) == Orientation.landscape;
    await SystemUiVisibility.fullscreen();
    if (portrait) {
      await ScreenOrientation.portrait();
    } else if (!landscape && orientation == FullscreenOrientation.followSystem) {
      await ScreenOrientation.free();
    } else {
      await ScreenOrientation.landscape();
    }
  }

  /// The portrait room's panel pulled down or its handle tapped: the
  /// portrait fullscreen, whatever the fullscreen orientation setting (3.x
  /// `enterPortraitFullScreen`).
  Future<void> _enterPortraitFullscreen() async {
    if (_display != RoomDisplay.inline || !_platform.mobile) return;
    setState(() {
      _display = RoomDisplay.portraitFullscreen;
      _entryHint = true;
    });
    _restorePortrait = false;
    _sidewaysBefore = mounted && MediaQuery.orientationOf(context) == Orientation.landscape;
    await SystemUiVisibility.fullscreen();
    await ScreenOrientation.portrait();
  }

  /// The window went into or out of the screen's full screen by itself
  /// (A18.2 c8): leaving it any way (the Mac's green button, ⌃⌘F, Esc of
  /// the system) leaves the room's full screen too; on a Mac the green
  /// button in the room fills the screen with the picture, as the room's
  /// full screen button does.
  void _windowFullScreenChanged() {
    if (!mounted || !_platform.desktop || _presentationHeld) return;
    final on = DesktopWindow.fullScreen.value;
    final filling = _display == RoomDisplay.fullscreen || _display == RoomDisplay.portraitFullscreen;
    if (!on && filling) {
      setState(() {
        _display = RoomDisplay.inline;
        _entryHint = false;
      });
    } else if (on &&
        _display == RoomDisplay.inline &&
        DesktopWindow.macStyle &&
        (ModalRoute.isCurrentOf(context) ?? true)) {
      setState(() => _display = RoomDisplay.fullscreen);
    }
  }

  /// Whether the page closes into the app's floating window (A07.25).
  bool _intoOverlay = false;

  /// Whether the page closes into the in-app floating window whatever
  /// "离开直播间时小窗播放" says: the mini window button (A07.25 c7).
  bool _intoMini = false;

  /// Where the picture was as the page closed (A07.25 M1).
  Rect? _leavingPicture;

  /// Whether the floating window already plays the room (A07.25 M1).
  bool _handedOver = false;

  /// Hands the room to the in-app floating window as the page begins to
  /// close (A07.25 M1): the window comes out of the picture and goes to its
  /// corner while the page leaves under it (the page goes on drawing the
  /// same player until it is gone). Waiting for the page's end would show the
  /// picture again where it was after the page had slid away.
  void _handOver() {
    final runtime = _runtime;
    if (_handedOver || !mounted || runtime == null) return;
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
    if (!float || !floating.canShow) return;
    _handedOver = true;
    floating.show(runtime, from: _leavingPicture);
  }

  /// The mini window button (A07.25 c7): the room shrinks into the in-app
  /// floating window and the page before it shows; the app stays.
  void _shrinkToMini() {
    if (!mounted) return;
    _intoMini = true;
    _leavingPicture = _mini?.pictureRect;
    _handOver();
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      AppNavigator.offAllNamed(RoutePath.kInitial);
    }
  }

  /// The app's floating window over other apps showed while this room was
  /// on top (A07.25): the room goes on in the in-app floating window, which
  /// fills it, and this page opens again when the app comes back.
  void _overlayShown() {
    if (!mounted || !OverlayWindow.active.value || _intoOverlay) return;
    final runtime = _runtime;
    if (!(ModalRoute.isCurrentOf(context) ?? false) || runtime == null || FloatingRoom.instance.runtime != null) {
      return;
    }
    _intoOverlay = true;
    _leavingPicture = null;
    OverlayWindow.fromRoomPage = runtime.controller.room;
    AppNavigator.back<void>();
  }

  /// Back to the room page.
  Future<void> _exitFullscreen() async {
    final was = _display;
    if (was == RoomDisplay.inline) return;
    setState(() {
      _display = RoomDisplay.inline;
      _entryHint = false;
    });
    if (was == RoomDisplay.windowFullscreen) return;
    if (_platform.desktop) {
      await DesktopWindow.setFullScreen(on: false);
      return;
    }
    final upright = _restorePortrait;
    _restorePortrait = false;
    await _restoreSystemUi(upright: upright);
  }

  /// The system bars back; the phone upright first while auto-rotate is off,
  /// [upright] whatever (O05.3; 3.x `exitFullscreenWithOrientationRestore`).
  Future<void> _restoreSystemUi({bool upright = false}) async {
    await SystemUiVisibility.restore();
    await ScreenOrientation.restore(upright: upright, sideways: _sidewaysBefore);
  }

  /// The fullscreen button, double tap and F; in the in-window fullscreen
  /// they leave it (3.x).
  void _toggleFullscreen() => unawaited(_display == RoomDisplay.inline ? _enterFullscreen() : _exitFullscreen());

  /// Windows middle click switches the system fullscreen independently of
  /// the in-window layout; F and double tap keep their existing behavior.
  void _toggleSystemFullscreen() =>
      unawaited(_display == RoomDisplay.fullscreen ? _exitFullscreen() : _enterFullscreen());

  /// Desktops: the in-window fullscreen (3.x `toggleWindowFullScreen`).
  void _toggleWindowFullscreen() {
    if (_display == RoomDisplay.windowFullscreen) {
      unawaited(_exitFullscreen());
    } else if (_display == RoomDisplay.inline) {
      setState(() => _display = RoomDisplay.windowFullscreen);
    }
  }

  void _toggleChat(bool collapsed) =>
      unawaited(ref.read(storeProvider).settings.set(Settings.livePlayChatCollapsed, !collapsed));

  void _toggleDetails() {
    _panels.close();
    setState(() => _details = !_details);
  }

  void _openDetails() {
    _panels.close();
    if (!_details) setState(() => _details = true);
  }

  void _closeDetails() {
    if (_details) setState(() => _details = false);
  }

  /// Whether back closes the room: nothing of the room's own is open.
  bool get _poppable =>
      _display == RoomDisplay.inline && !_details && _panels.value == null && !(_mini?.desktop ?? false);

  /// Android's back held by the room (F.1c, 3.x `LivePlayBackScope`): a
  /// dialog or sheet over the room closes first; then the room's own chain
  /// ([_back]); else the room closes, or the app goes back to the system
  /// when the room is the first page.
  Future<void> _nativeBack() async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (ModalRoute.of(context)?.isCurrent == false) {
      await navigator.maybePop();
      return;
    }
    if (!_poppable) {
      _back();
      return;
    }
    if (!await navigator.maybePop()) await SystemNavigator.pop();
  }

  /// Back and Esc: a panel first, then the fullscreen, then the details,
  /// then the room.
  void _back() {
    final mini = _mini;
    if (mini != null && mini.desktop) {
      unawaited(mini.backToRoom());
    } else if (_panels.value != null) {
      _panels.close();
    } else if (_replayRemote.cancelInteraction()) {
      _roomKeys.requestFocus();
    } else if (_display != RoomDisplay.inline) {
      unawaited(_exitFullscreen());
    } else if (_details) {
      _closeDetails();
    }
  }

  /// The guide button and the replay mark (U.2g 按钮 8, 11): in fullscreen
  /// the guide opens on the right; on a wide window a folded column
  /// unfolds; then the guide scrolls to the programme being watched.
  void _revealGuide() {
    if (_display != RoomDisplay.inline) {
      _panels.open(RoomPanelKind.guide);
    } else if (_guideFolded) {
      setState(() => _guideFolded = false);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _guideReveal.value++;
    });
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

  KeyEventResult _roomShortcut(FocusNode node, KeyEvent event) {
    final controller = _controller;
    final directionalReplay =
        controller?.isArchive == true && MediaQuery.navigationModeOf(context) == NavigationMode.directional;
    if (directionalReplay && ModalRoute.of(context)?.isCurrent == true) {
      final key = event.logicalKey;
      if (_panels.value != null) {
        if (event is KeyDownEvent &&
            {LogicalKeyboardKey.escape, LogicalKeyboardKey.goBack, LogicalKeyboardKey.contextMenu}.contains(key)) {
          _closeReplayPanel();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }
      if (event is KeyDownEvent &&
          (key == LogicalKeyboardKey.contextMenu ||
              node.hasPrimaryFocus && {LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowDown}.contains(key))) {
        _panels.open(RoomPanelKind.archiveCatalog);
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          {LogicalKeyboardKey.escape, LogicalKeyboardKey.goBack}.contains(key) &&
          _replayRemote.cancelInteraction()) {
        _roomKeys.requestFocus();
        return KeyEventResult.handled;
      }
      final handled = _replayRemote.handle(event, surfaceFocused: node.hasPrimaryFocus);
      if (handled == KeyEventResult.handled) return handled;
    }

    if (event is KeyDownEvent &&
        _controller?.isArchive == true &&
        node.hasPrimaryFocus &&
        {LogicalKeyboardKey.select, LogicalKeyboardKey.enter}.contains(event.logicalKey)) {
      unawaited(_controller!.togglePlayback());
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.keyM) return KeyEventResult.ignored;
    if (ModalRoute.of(context)?.isCurrent != true) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isMetaPressed || keyboard.isAltPressed || keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused?.widget is EditableText || focused?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    if (controller == null) return KeyEventResult.ignored;
    unawaited(controller.toggleMute());
    return KeyEventResult.handled;
  }

  void _closeReplayPanel() {
    _panels.close();
    _roomKeys.requestFocus();
  }

  Widget _page(BuildContext context, LiveRoomController controller, _LayoutSettings settings) {
    final page = PopScope(
      canPop: _poppable,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          // A07.25 M1: where the picture is, while it still is; the window
          // takes over once the page below is known (the next frame).
          _leavingPicture ??= _mini?.pictureRect;
          SchedulerBinding.instance.addPostFrameCallback((_) => _handOver());
        } else {
          _back();
        }
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _back,
          const SingleActivator(LogicalKeyboardKey.keyF, includeRepeats: false): () {
            if (!(_mini?.desktop ?? false)) _toggleFullscreen();
          },
          const SingleActivator(LogicalKeyboardKey.f11, includeRepeats: false): () {
            if (!(_mini?.desktop ?? false)) _toggleSystemFullscreen();
          },
          const SingleActivator(LogicalKeyboardKey.space): () => unawaited(controller.togglePlayback()),
          // 3.x `VideoKeyboard`: arrows change the room's volume, R reloads.
          if (!(controller.isArchive && MediaQuery.navigationModeOf(context) == NavigationMode.directional)) ...{
            const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                unawaited(controller.setVolume(controller.volume + 0.05, save: true)),
            const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                unawaited(controller.setVolume(controller.volume - 0.05, save: true)),
          },
          const SingleActivator(LogicalKeyboardKey.keyR): () => unawaited(controller.load()),
          // F.1d: a keyboard's media keys (3.x `VideoKeyboard`).
          const SingleActivator(LogicalKeyboardKey.mediaPlay): () => unawaited(controller.session.resume()),
          const SingleActivator(LogicalKeyboardKey.mediaPause): () => unawaited(controller.session.pause()),
          const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () => unawaited(controller.togglePlayback()),
        },
        child: Focus(
          focusNode: _roomKeys,
          autofocus: true,
          onKeyEvent: _roomShortcut,
          // iOS's back swipe is off while the room holds its back (A18.1 c3).
          child: EdgeSwipeBack(
            enabled: defaultTargetPlatform == TargetPlatform.iOS && !_poppable && !_pip,
            onBack: _back,
            child: _pip
                ? _player(controller, settings, arrangement: ControlsArrangement.inline)
                : _display == RoomDisplay.inline
                ? _buildInline(context, controller, settings)
                : _buildFullscreen(controller, settings),
          ),
        ),
      ),
    );
    return PlaybackKeyboardScope(child: page);
  }

  /// One player element for every layout (normal, fullscreen,
  /// picture-in-picture): its controls' state and the picture survive the
  /// switches instead of being built anew (M13.16). A new room swiped to
  /// gets a new one (U.2b2).
  GlobalKey _playerKey = GlobalKey(debugLabel: 'room-player');

  Widget _player(
    LiveRoomController controller,
    _LayoutSettings settings, {
    required ControlsArrangement arrangement,
    PicturePresentation presentation = PicturePresentation.plain,
    double covered = 0,
    WideBarActions? wide,
    VoidCallback? onBack,
    RoomSwipeController? swipe,
    Widget? edge,
    VoidCallback? onTitle,
    bool pickersInBar = false,
    bool replayActionsInBar = false,
    Alignment alignment = Alignment.center,
  }) => RoomPlayer(
    key: _playerKey,
    controller: controller,
    display: _display,
    arrangement: arrangement,
    platform: _platform,
    pip: _pip,
    portraitStream: _portraitStream(settings),
    presentation: presentation,
    overlayBottom: covered,
    wide: wide,
    orientation: _orientation!,
    reconnect: _reconnect,
    onToggleFullscreen: _toggleFullscreen,
    onWindowFullscreen: _platform.desktop ? _toggleWindowFullscreen : null,
    onSystemFullscreen: _platform.platform == TargetPlatform.windows ? _toggleSystemFullscreen : null,
    onBack: onBack ?? () => unawaited(_exitFullscreen()),
    onSwipeUp: _display == RoomDisplay.portraitFullscreen ? () => unawaited(_exitFullscreen()) : null,
    entryHint: _entryHint,
    onOpenGuide: _revealGuide,
    swipe: swipe,
    edge: edge,
    onTitle: onTitle,
    pickersInBar: pickersInBar,
    replayActionsInBar: replayActionsInBar,
    replayRemote: _replayRemote,
    alignment: alignment,
  );

  /// The open panel, or nothing.
  Widget _panelOf(LiveRoomController controller, {required bool portrait}) => switch (_panels.value) {
    RoomPanelKind.archiveRate => Material(
      color: Theme.of(context).colorScheme.surface,
      child: ArchiveRateDialog(
        key: const ValueKey('archive-rate-editor'),
        rate: controller.archive?.rate ?? 1,
        embedded: true,
        onClose: _panels.close,
        onSelected: (rate) async {
          final archive = controller.archive;
          final ok = await archive?.setRate(rate) ?? false;
          if (!mounted || !identical(archive, controller.archive)) return;
          if (!ok) AppNavigator.toast(i18n('archive_rate_unavailable'));
          _panels.close();
        },
      ),
    ),
    RoomPanelKind.archiveCatalog => RoomSidePanel(
      key: const ValueKey('archive-catalog-panel'),
      title: i18n('archive_scenes'),
      onClose: _closeReplayPanel,
      dragToClose: portrait,
      child: FocusScope(
        autofocus: true,
        child: RoomReplayLibrary(controller: controller, onClose: _closeReplayPanel),
      ),
    ),
    RoomPanelKind.record => RoomRecordPanel(
      key: const ValueKey('panel-record'),
      room: () => controller.room,
      qualities: () => controller.qualities,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.danmaku => RoomDanmakuSettingsPanel(
      key: const ValueKey('panel-danmaku'),
      controller: controller,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.superChat => RoomSuperChatPanel(
      key: const ValueKey('panel-super-chats'),
      controller: controller,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.guide => Material(
      key: const ValueKey('panel-guide'),
      elevation: 2,
      child: SafeArea(
        top: false,
        left: false,
        child: IptvGuideView(controller: controller, onClose: _panels.close, reveal: _guideReveal),
      ),
    ),
    // U.2k: the local interaction and its style page; the style by itself
    // from a composer's star.
    RoomPanelKind.localInteraction => LocalInteractionPanel(
      key: const ValueKey('panel-local'),
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.localStyle => LocalInteractionPanel(
      key: const ValueKey('panel-local-style'),
      onClose: _panels.close,
      dragToClose: portrait,
      startWithStyle: true,
    ),
    // U.2m: switch rooms in place.
    RoomPanelKind.switchRoom => RoomSwitchPanel(
      key: const ValueKey('panel-switch'),
      controller: controller,
      source: _source,
      group: _switchGroup,
      onPick: _pickRoom,
      rotationActive: _rotation.active,
      onStartRotation: _startRoomRotation,
      onStopRotation: _stopRoomRotation,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    // U.2n: the room menu's settings and a long-pressed danmaku.
    RoomPanelKind.sleepTimer => RoomSleepTimerPanel(
      key: const ValueKey('panel-timer'),
      controller: controller,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.volume => RoomVolumePanel(
      key: const ValueKey('panel-volume'),
      controller: controller,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.streamLink => RoomStreamPanel(
      key: const ValueKey('panel-stream-link'),
      controller: controller,
      use: StreamUse.copy,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.playbackInfo => PlaybackInfoPanel(
      controller: controller,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.cast => RoomStreamPanel(
      key: const ValueKey('panel-cast'),
      controller: controller,
      use: StreamUse.cast,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.message => RoomMessagePanel(
      // Another message is another panel.
      key: ValueKey(_panels.message),
      controller: controller,
      message: _panels.message!,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    // A07.23: the room menu from the picture's bars, less what they show.
    RoomPanelKind.menu => RoomMenuPanel(
      key: const ValueKey('panel-menu'),
      controller: controller,
      onBars: menuEntriesOnBars(landscape: !portrait, cast: castSupported(_platform.platform)),
      onClose: _panels.close,
      dragToClose: portrait,
      recordInMenu: _compactPortraitChrome,
      orientation: _compactPortraitChrome ? _orientation : null,
    ),
    null => const SizedBox.shrink(key: ValueKey('no-panel')),
  };

  /// The panel sliding in: up from the picture's lower edge in [portrait],
  /// in from the right otherwise; at once when the system asks for less
  /// motion.
  Widget _panelLayer(LiveRoomController controller, {required bool portrait}) {
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: still ? Duration.zero : const Duration(milliseconds: 220),
      reverseDuration: still ? Duration.zero : const Duration(milliseconds: 160),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => SlideTransition(
        position: Tween(begin: portrait ? const Offset(0, 1) : const Offset(1, 0), end: Offset.zero).animate(animation),
        child: child,
      ),
      child: _panelOf(controller, portrait: portrait),
    );
  }

  /// [below] with the panel on its right, [roomSidePanelWidth] wide and the
  /// full height (landscape, fullscreen, wide windows: over the chat
  /// column, never over the picture's left half).
  Widget _withSidePanel(LiveRoomController controller, Widget below) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth / 2 < roomSidePanelWidth ? constraints.maxWidth / 2 : roomSidePanelWidth;
      return Stack(
        fit: StackFit.expand,
        children: [
          below,
          if (_panels.value != null)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              right: width,
              child: GestureDetector(
                key: const ValueKey('live-play-panel-dismiss'),
                behavior: HitTestBehavior.opaque,
                onTap: _panels.close,
                child: Semantics(button: true, label: i18n('close'), child: const SizedBox.expand()),
              ),
            ),
          Positioned(
            key: const ValueKey('live-play-side-panel'),
            top: 0,
            right: 0,
            bottom: 0,
            width: width,
            child: _panelLayer(controller, portrait: false),
          ),
        ],
      );
    },
  );

  /// [child] (the chat under the picture) keeps the height it had without
  /// the keyboard while an open panel covers it (A07.18): squeezed by a
  /// panel's keyboard it only overflowed (the guest hint over the lines),
  /// out of sight. The same tree either way, so the chat keeps its state.
  Widget _coveredByPanel(Widget child, {required double keyboard}) {
    final extra = _panels.value == null ? 0.0 : keyboard;
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, box) => OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: box.maxHeight + extra,
          maxHeight: box.maxHeight + extra,
          child: child,
        ),
      ),
    );
  }

  /// The panel over everything under the picture, whose lower edge is
  /// [top] from the top of the area (portrait). The keyboard ([keyboard]
  /// high, A07.18) pushes the panel up over the picture by as much, so it
  /// keeps its height and a filter's results stay above the keyboard; it
  /// is back under the picture once the keyboard goes.
  Widget _panelUnderPicture(LiveRoomController controller, {required double top, required double keyboard, Key? key}) =>
      Positioned(
        key: key,
        left: 0,
        right: 0,
        bottom: 0,
        top: math.max(0, top - keyboard),
        child: ClipRect(child: _panelLayer(controller, portrait: true)),
      );

  /// [below] with the panel over its lower part (a channel without chat on
  /// a phone, the portrait fullscreen); the area shrinks by the [keyboard]
  /// while it is up and the panel keeps its height (A07.18).
  Widget _withPanelAtBottom(LiveRoomController controller, Widget below, {double keyboard = 0}) => LayoutBuilder(
    builder: (context, constraints) => Stack(
      fit: StackFit.expand,
      children: [
        below,
        Positioned(
          key: const ValueKey('live-play-bottom-panel'),
          left: 0,
          right: 0,
          bottom: 0,
          height: math.min(constraints.maxHeight, (constraints.maxHeight + keyboard) * 0.6),
          child: ClipRect(child: _panelLayer(controller, portrait: true)),
        ),
      ],
    ),
  );

  /// The fullscreen's toasts sit above its bottom bar instead of on it
  /// (docs/A-界面设计/A02-组件/A02.2-弹窗组件 c12, U.2n c10): 16 over the landscape bar, or
  /// over the portrait fullscreen's two rows.
  Widget _toastsAboveBars(Widget page) {
    final size = MediaQuery.sizeOf(context);
    final upright =
        controlsArrangement(
          display: _display,
          page: RoomPageLayout.landscape,
          width: size.width,
          height: size.height,
          mobile: _platform.mobile,
        ) ==
        ControlsArrangement.portraitFullscreen;
    final theme = Theme.of(context);
    final inset = theme.snackBarTheme.insetPadding ?? const EdgeInsets.fromLTRB(16, 8, 16, 16);
    return Theme(
      data: theme.copyWith(
        snackBarTheme: theme.snackBarTheme.copyWith(
          insetPadding: inset.copyWith(bottom: fullscreenBottomBarHeight(portrait: upright) + inset.bottom),
        ),
      ),
      child: page,
    );
  }

  Widget _buildFullscreen(LiveRoomController controller, _LayoutSettings settings) =>
      _toastsAboveBars(_fullscreen(controller, settings));

  // The keyboard's height is read above the Scaffold, whose body no longer
  // sees it (A07.18).
  Widget _fullscreen(LiveRoomController controller, _LayoutSettings settings) => Builder(
    builder: (context) => _fullscreenScaffold(controller, settings, keyboard: MediaQuery.viewInsetsOf(context).bottom),
  );

  Widget _fullscreenScaffold(LiveRoomController controller, _LayoutSettings settings, {required double keyboard}) =>
      Scaffold(
        backgroundColor: OnVideoColors.ground,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final arrangement = controlsArrangement(
              display: _display,
              page: RoomPageLayout.landscape,
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              mobile: _platform.mobile,
            );
            final portrait = _portraitStream(settings);
            final upright = arrangement == ControlsArrangement.portraitFullscreen;
            // U.2b2: the portrait fullscreen swipes through the list the room
            // came from, with its setting on.
            final playlist = _playlist;
            final swipe =
                upright &&
                    _display == RoomDisplay.portraitFullscreen &&
                    settings.swipe &&
                    _platform.mobile &&
                    playlist != null &&
                    playlist.swipeable
                ? (_swipe..neighbours(previous: playlist.neighbour(-1), next: playlist.neighbour(1)))
                : null;
            final player = _player(
              controller,
              settings,
              arrangement: arrangement,
              presentation: portrait
                  ? (upright ? PicturePresentation.portraitModes : PicturePresentation.ambient)
                  // A landscape stream in the portrait fullscreen (swiped to, or
                  // forced landscape) sits in the middle over the ambient
                  // background (U.2b2).
                  : _display == RoomDisplay.portraitFullscreen && upright
                  ? PicturePresentation.ambient
                  : PicturePresentation.plain,
              swipe: swipe,
            );
            final picture = swipe == null
                ? player
                : RoomSwipeStage(key: const ValueKey('live-play-swipe-stage'), controller: swipe, child: player);
            // Panels in the portrait fullscreen rise from the bottom (U.2b →
            // U.2f), elsewhere they come in from the right.
            return upright
                ? _withPanelAtBottom(controller, picture, keyboard: keyboard)
                : _withSidePanel(controller, picture);
          },
        ),
      );

  Widget _infoBar(LiveRoomController controller, {bool showFigures = true, bool showPickers = true}) =>
      controller.isArchive
      ? RoomReplayInfo(controller: controller, showPickers: showPickers)
      : RoomInfoBar(
          controller: controller,
          detailsOpen: _details,
          onToggleDetails: _toggleDetails,
          showFigures: showFigures,
          showPickers: showPickers,
          compactPortrait: _compactPortraitChrome,
        );

  /// The details over [below] (the chat), sliding in unless the system asks
  /// for less motion.
  Widget _withDetails(LiveRoomController controller, Widget below) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        below,
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          reverseDuration: const Duration(milliseconds: 160),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: still
                ? child
                : SlideTransition(
                    position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(animation),
                    child: child,
                  ),
          ),
          child: _details
              ? RoomDetailsPanel(
                  key: const ValueKey('details'),
                  controller: controller,
                  showReplayEntry: _compactPortraitChrome,
                  onClose: _closeDetails,
                  onSwitchRoom: _pickRoom,
                )
              : const SizedBox.shrink(key: ValueKey('no-details')),
        ),
      ],
    );
  }

  /// The strip, a divider and the chat with the details over it; with
  /// [composerCollapsed] the local composer is a star on the chat list
  /// (the portrait room's panel, A07.17 c3).
  Widget _chatColumn(
    LiveRoomController controller, {
    bool composerCollapsed = false,
    bool figuresBelowVideo = false,
    bool pickersInVideo = false,
    bool onScreen = true,
  }) => ListenableSelector<bool>(
    listenable: controller,
    selector: () => controller.isArchive,
    builder: (context, _, _) => Column(
      children: [
        _infoBar(controller, showFigures: !figuresBelowVideo, showPickers: !pickersInVideo),
        const Divider(height: 1),
        Expanded(
          child: _withDetails(
            controller,
            ChatPanel(
              controller: controller,
              detailsOpen: _details,
              memory: _memory,
              composerCollapsed: composerCollapsed,
              visible: onScreen,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildInline(BuildContext context, LiveRoomController controller, _LayoutSettings settings) => LayoutBuilder(
    builder: (context, page) {
      if (controller.isArchive && page.maxHeight < 300 && page.maxWidth < 600 && page.maxWidth > page.maxHeight) {
        return Scaffold(
          body: SafeArea(
            child: _withSidePanel(
              controller,
              _player(controller, settings, arrangement: ControlsArrangement.landscape, onBack: _back),
            ),
          ),
        );
      }
      final portrait = _portraitStream(settings);
      // Above the Scaffold, whose body no longer sees it (A07.18).
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      final layout = roomPageLayout(
        width: page.maxWidth,
        height: page.maxHeight,
        mobile: _platform.mobile,
        portraitPanel: portraitPanelEligible(
          portraitStream: portrait,
          adaptation: settings.adaptation,
          adaptiveHeight: settings.adaptiveHeight,
          layoutMode: settings.mode,
        ),
      );
      return Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          leading: IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(AppIcons.back),
          ),
          title: RoomHeader(
            controller: controller,
            onDetails: _openDetails,
            compactPortrait: _compactPortraitChrome && page.maxHeight >= page.maxWidth,
            orientation: _orientation,
          ),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (controller.site.id == SiteIds.iptv) {
                return _channel(controller, settings, layout, constraints, keyboard: keyboard);
              }
              return switch (layout) {
                RoomPageLayout.wide => _wide(controller, settings, constraints, portrait: portrait),
                RoomPageLayout.landscape => _phoneLandscape(controller, settings, portrait: portrait),
                RoomPageLayout.portraitPanel => _portraitPanel(controller, settings, keyboard: keyboard),
                RoomPageLayout.phone => _phone(controller, settings, constraints, keyboard: keyboard),
              };
            },
          ),
        ),
      );
    },
  );

  /// An IPTV channel (docs/A-界面设计/A07-直播间界面/A07.7-直播间的状态 c16, Z1): the guide where a room
  /// has its chat. Phone layout: the picture at 16:9 and the guide under it
  /// (3.x left that space empty); wide: the guide in the right column, which
  /// the same edge handle as the chat column's folds away (U.2d).
  Widget _channel(
    LiveRoomController controller,
    _LayoutSettings settings,
    RoomPageLayout layout,
    BoxConstraints constraints, {
    double keyboard = 0,
  }) {
    final guide = IptvGuideView(
      key: const ValueKey('live-play-guide-view'),
      controller: controller,
      reveal: _guideReveal,
    );
    if (layout == RoomPageLayout.wide || layout == RoomPageLayout.landscape) {
      final column = chatColumnWidth(constraints.maxWidth);
      return _withSidePanel(
        controller,
        Row(
          key: const ValueKey('live-play-channel-split'),
          children: [
            Expanded(
              child: _player(
                controller,
                settings,
                arrangement: ControlsArrangement.inline,
                // B09 c5 (audit B-19): with the controls, off the picture's
                // right edge otherwise.
                edge: _ColumnHandle(
                  key: const ValueKey('live-play-guide-fold'),
                  folded: _guideFolded,
                  tooltip: i18n(_guideFolded ? 'live_play_guide_unfold' : 'live_play_guide_fold'),
                  onPressed: () => setState(() => _guideFolded = !_guideFolded),
                ),
              ),
            ),
            if (!_guideFolded) ...[
              const VerticalDivider(width: 1),
              SizedBox(width: column, child: _withDetails(controller, guide)),
            ],
          ],
        ),
      );
    }
    final height = (constraints.maxWidth * 9 / 16).clamp(0.0, constraints.maxHeight * 0.6);
    final channel = Column(
      key: const ValueKey('live-play-channel-stack'),
      children: [
        SizedBox(
          height: height,
          child: _player(controller, settings, arrangement: ControlsArrangement.inline),
        ),
        Expanded(child: _withDetails(controller, guide)),
      ],
    );
    // The panels rise over everything under the picture (U.2f).
    return Stack(
      fit: StackFit.expand,
      children: [
        channel,
        _panelUnderPicture(controller, top: height, keyboard: keyboard),
      ],
    );
  }

  /// A phone, a tablet held upright, a narrow window (U.2d change 2): the
  /// 16:9 picture over the strip and the chat; panels cover everything under
  /// the picture (U.2f), rising over it with the keyboard (A07.18).
  Widget _phone(
    LiveRoomController controller,
    _LayoutSettings settings,
    BoxConstraints constraints, {
    double keyboard = 0,
  }) {
    final height = (constraints.maxWidth * 9 / 16).clamp(0.0, constraints.maxHeight * 0.6);
    return Stack(
      fit: StackFit.expand,
      children: [
        Column(
          key: const ValueKey('live-play-portrait-stack'),
          children: [
            SizedBox(
              key: const ValueKey('live-play-video-box'),
              height: height,
              child: _player(
                controller,
                settings,
                arrangement: ControlsArrangement.inline,
                pickersInBar: settings.pickersInVideo,
              ),
            ),
            Expanded(
              child: _coveredByPanel(
                _chatColumn(controller, pickersInVideo: settings.pickersInVideo),
                keyboard: keyboard,
              ),
            ),
          ],
        ),
        _panelUnderPicture(controller, top: height, keyboard: keyboard, key: const ValueKey('live-play-below-panel')),
      ],
    );
  }

  /// A portrait stream on a phone or a narrow window (U.2b): the picture
  /// under the three-stop panel.
  ///
  /// A07.17 c3: the picture sits at the top of the area (centred, the
  /// area's extra height left a black strip over it and hid as much more
  /// under the panel), and the local composer is a star on the chat list,
  /// so the middle stop keeps five lines of chat in view.
  Widget _portraitPanel(LiveRoomController controller, _LayoutSettings settings, {double keyboard = 0}) =>
      PortraitPanelLayout(
        key: const ValueKey('live-play-portrait-panel'),
        mode: settings.mode,
        mobile: _platform.mobile,
        onPortraitFullscreen: _platform.mobile ? () => unawaited(_enterPortraitFullscreen()) : null,
        onFullscreen: () => unawaited(_enterFullscreen(landscape: _platform.mobile)),
        player: (covered) => _player(
          controller,
          settings,
          arrangement: ControlsArrangement.inline,
          covered: covered,
          pickersInBar: settings.pickersInVideo,
          alignment: Alignment.topCenter,
        ),
        stop: _memory.panelStop,
        onStop: (stop) => _memory.panelStop = stop,
        content: _chatColumn(controller, composerCollapsed: true, pickersInVideo: settings.pickersInVideo),
        panels: _panelLayer(controller, portrait: true),
        keyboard: keyboard,
      );

  /// A07.17 c2 (choice A): a phone held sideways, not in fullscreen. The
  /// picture takes the full height under the app bar; on its right only the
  /// chat list, [phoneLandscapeChatWidth] wide (the tablet's split put the
  /// strip, the tabs, the login hint and the composer there and left one
  /// line of chat). The strip folds into the picture's title, which opens
  /// the details over the list; the quality and line move to the bottom
  /// bar. Panels come in from the right as in the wide room.
  Widget _phoneLandscape(LiveRoomController controller, _LayoutSettings settings, {required bool portrait}) {
    final scheme = Theme.of(context).colorScheme;
    final player = _player(
      controller,
      settings,
      arrangement: ControlsArrangement.inline,
      presentation: portrait ? PicturePresentation.ambient : PicturePresentation.plain,
      onTitle: _toggleDetails,
      pickersInBar: true,
      replayActionsInBar: true,
    );
    return _withSidePanel(
      controller,
      Row(
        key: const ValueKey('live-play-phone-landscape'),
        children: [
          Expanded(
            child: ColoredBox(color: OnVideoColors.ground, child: player),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: scheme.outlineVariant)),
            ),
            child: SizedBox(
              key: const ValueKey('live-play-landscape-chat'),
              width: phoneLandscapeChatWidth,
              child: _withDetails(
                controller,
                ListenableSelector<bool>(
                  listenable: controller,
                  selector: () => controller.isArchive,
                  builder: (context, archive, _) => archive
                      ? RoomReplayLibrary(controller: controller)
                      : ChatList(controller: controller, memory: _memory, active: !_details),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 840 and wider (U.2d): the picture beside the chat column (34 %, 300 to
  /// 400), which folds away from the bottom bar or its edge handle and stays
  /// folded for the next room (change 7). The picture fills the area up to
  /// the split (A07.41); portrait streams take its full height over the
  /// ambient background (U.2b change 13). The figures and the time on air sit
  /// under the picture while the wide footer is on (Settings.livePlayWideFooter,
  /// A07.44) and above the chat while it is off; the quality and line follow
  /// Settings.livePlayPickersInVideo (A07.46), staying in the bar when the
  /// chat is folded and the footer is off. Panels and the details cover the
  /// chat column, or come in from the right while it is folded (change 8).
  Widget _wide(
    LiveRoomController controller,
    _LayoutSettings settings,
    BoxConstraints constraints, {
    required bool portrait,
  }) {
    final collapsed = settings.collapsed;
    final chatWidth = chatColumnWidth(constraints.maxWidth);
    final still = MediaQuery.disableAnimationsOf(context);
    final player = ListenableSelector<bool>(
      listenable: controller,
      selector: () => controller.isArchive,
      builder: (_, archive, _) => _player(
        controller,
        settings,
        arrangement: ControlsArrangement.inline,
        presentation: portrait ? PicturePresentation.ambient : PicturePresentation.plain,
        wide: WideBarActions(chatCollapsed: collapsed, onToggleChat: () => _toggleChat(collapsed)),
        // B09 c5 (audit B-19): the handle shows and hides with the controls;
        // standing on the picture's right edge it took the volume drag and
        // the taps on the danmaku there.
        edge: _ColumnHandle(
          key: const ValueKey('live-play-chat-handle'),
          folded: collapsed,
          tooltip: i18n(collapsed ? 'live_play_show_chat' : 'live_play_hide_chat'),
          onPressed: () => _toggleChat(collapsed),
        ),
        // A replay never renders the wide footer. The chat being folded
        // must not hide both its source pickers and its replay actions.
        pickersInBar: settings.pickersInVideo || (collapsed && (archive || !settings.wideFooter)),
        replayActionsInBar: collapsed,
      ),
    );
    final video = ColoredBox(
      color: OnVideoColors.ground,
      child: portrait ? player : SizedBox.expand(key: const ValueKey('live-play-video-frame'), child: player),
    );
    // The player viewport follows the split boundary, while its own fit
    // preserves the source aspect. Controls and the chat handle therefore
    // never follow a narrower, centred 16:9 wrapper.
    final picture = Column(
      children: [
        Expanded(child: video),
        // The figures and the pickers sit under the picture while the
        // setting is on (A07.44); with it off they stay above the chat. A
        // replay room never takes the bar: its strip belongs to the chat
        // column, so the archive listener stays.
        if (settings.wideFooter)
          ListenableSelector<bool>(
            listenable: controller,
            selector: () => controller.isArchive,
            builder: (context, archive, _) => archive
                ? const SizedBox.shrink()
                : Material(
                    key: const ValueKey('live-play-wide-footer'),
                    color: Theme.of(context).colorScheme.surface,
                    child: SafeArea(
                      top: false,
                      left: false,
                      right: false,
                      child: RoomInfoBar(
                        controller: controller,
                        detailsOpen: _details,
                        onToggleDetails: _toggleDetails,
                        showTitle: false,
                        compactPortrait: _compactPortraitChrome,
                        showPickers: !settings.pickersInVideo,
                      ),
                    ),
                  ),
          ),
      ],
    );
    final scheme = Theme.of(context).colorScheme;
    final row = Row(
      key: const ValueKey('live-play-desktop-split'),
      children: [
        Expanded(child: picture),
        AnimatedContainer(
          key: const ValueKey('live-play-chat-box'),
          duration: still ? Duration.zero : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          width: collapsed ? 0 : chatWidth,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: chatWidth,
              maxWidth: chatWidth,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: scheme.outlineVariant)),
                ),
                child: _chatColumn(
                  controller,
                  figuresBelowVideo: settings.wideFooter,
                  pickersInVideo: settings.pickersInVideo,
                  // Folded to nothing (width 0): the list keeps its place and
                  // its lines, and stops rebuilding until it is unfolded.
                  onScreen: !collapsed,
                ),
              ),
            ),
          ),
        ),
      ],
    );
    return _withSidePanel(
      controller,
      collapsed && _details
          ? Stack(
              fit: StackFit.expand,
              children: [
                row,
                Positioned(
                  key: const ValueKey('live-play-side-details'),
                  top: 0,
                  right: 0,
                  bottom: 0,
                  width: constraints.maxWidth / 2 < roomSidePanelWidth ? constraints.maxWidth / 2 : roomSidePanelWidth,
                  child: Material(
                    color: scheme.surface,
                    elevation: 2,
                    child: RoomDetailsPanel(controller: controller, onClose: _closeDetails, onSwitchRoom: _pickRoom),
                  ),
                ),
              ],
            )
          : row,
    );
  }
}

/// The handle on the edge of a wide room's right column (the chat, U.2d
/// change 7; an IPTV channel's guide, U.2g 按钮 12): a 22 × 56 tab, 40 × 64
/// to touch; the chevron points the way the column goes.
class _ColumnHandle extends StatelessWidget {
  const new({required this.folded, required this.tooltip, required this.onPressed, super.key});

  final bool folded;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: 40,
          height: 64,
          child: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: 22,
              height: 56,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
                ),
                child: Icon(
                  folded ? AppIcons.chatColumnUnfold : AppIcons.chatColumnFold,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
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
