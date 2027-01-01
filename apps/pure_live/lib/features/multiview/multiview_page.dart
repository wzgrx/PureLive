import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/bootstrap.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/desktop/display_geometry.dart';
import 'package:pure_live/app/desktop/projection_channel.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_geometry.dart';
import 'package:pure_live/features/multiview/logic/multiview_translation_binding.dart';
import 'package:pure_live/features/multiview/widgets/cell_controls.dart';
import 'package:pure_live/features/multiview/widgets/cell_danmaku.dart';
import 'package:pure_live/features/multiview/widgets/cell_view.dart';
import 'package:pure_live/features/multiview/widgets/focus_bar.dart';
import 'package:pure_live/features/multiview/widgets/level_gestures.dart';
import 'package:pure_live/features/multiview/widgets/overlay_controls.dart';
import 'package:pure_live/features/multiview/widgets/toolbar.dart';
import 'package:pure_live/features/multiview/widgets/wall.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/platform/playback_keyboard_scope.dart';
import 'package:pure_live/platform/screen_orientation.dart';
import 'package:pure_live/platform/system_ui.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_observer.dart';
import 'package:pure_live/shared/danmaku/danmaku_settings_content.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/navigation/edge_swipe_back.dart';
import 'package:pure_live/shared/panels/side_panel.dart';
import 'package:pure_live/shared/record/record_button.dart';
import 'package:pure_live/shared/remote/playback_remote.dart';
import 'package:pure_live/shared/remote/playback_target.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';
import 'package:pure_live/shared/rooms/room_navigation.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/rooms/video_fit.dart';
import 'package:pure_live/shared/translate/translation_control_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

part 'multiview_page_actions.dart';
part 'multiview_page_chrome.dart';
part 'multiview_page_layouts.dart';
part 'multiview_page_panels.dart';

/// Reads the current monitors without retaining native display handles.
final Provider<List<DesktopDisplayGeometry> Function()> projectionDisplaysProvider = Provider(
  (ref) => readDesktopDisplays,
);

/// Multi-view (3.x `lib/modules/multiview`, docs/A-界面设计/A13-网络电视和多画面界面/A13.2-多画面): several
/// rooms at once, one of them audible, in a 1×1, 1×2, 2×2 or 1+3 wall of
/// 16:9 cells. Laid out as the live room: the picture area above (portrait)
/// or on the left (landscape, wide), the selected cell's controls and the
/// room picker below it or in a right column that folds away.
///
/// Routes: `RoutePath.kMultiview`.
class MultiviewPage extends ConsumerStatefulWidget {
  /// Creates the page for [route].
  const new({required this.route, super.key});

  /// The path and arguments the page was opened with.
  final RouteArgs route;

  /// The processors of this device (the cells it may decode, UI_PLAN §9.3).
  @visibleForTesting
  static int Function() processors = () => Platform.numberOfProcessors;

  /// The memory of this device in bytes (null when unknown).
  @visibleForTesting
  static int? Function() totalMemoryBytes = () => deviceMemoryBytes;

  @override
  ConsumerState<MultiviewPage> createState() => _MultiviewPageState();
}

/// The page's chrome: everything, the cells alone with the status bar, or
/// the cells alone with the system bars hidden (3.x `_DisplayMode`).
enum _DisplayMode { normal, immersive, fullscreen }

/// Where the page puts the cells and their controls (by the page's own
/// size, never the screen's: c15).
enum _Arrangement {
  /// The cells above, the selected cell's controls and the picker below.
  portrait,

  /// A landscape phone: the toolbar in the app bar, the cells on the left,
  /// the controls or the picker in the right column.
  landscape,

  /// Tablets and desktops: the cells on the left, the controls and the
  /// picker in a 360-point right column.
  wide,
}

/// The panel open over the page.
enum _Overlay {
  none,

  /// The danmaku settings (U.2f's panel).
  danmaku,

  /// The cell's controls (immersive and fullscreen: long press).
  cell,

  /// The room picker (immersive and fullscreen: tap on an empty cell).
  picker,
}

bool get _mobile => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

/// The right column of wide screens (U.2f's panel width).
const double _columnWidth = roomSidePanelWidth;

/// The landscape phone's right column is at least this wide: the selected
/// cell's five 48-point buttons on one row with 8 at each side.
const double _minColumnWidth = 256;

class _MultiviewPageState extends ConsumerState<MultiviewPage> {
  late final MultiviewController _controller;
  VoidCallback? _unregisterPresentation;
  bool _presentationHeld = false;
  final Map<int, GlobalKey> _cellKeys = {};
  _DisplayMode _mode = _DisplayMode.normal;
  _Arrangement _arrangement = _Arrangement.portrait;
  _Overlay _overlay = _Overlay.none;
  bool _exiting = false;
  bool _barVisible = false;
  Timer? _chromeTimer;
  bool _pointerIdle = false;
  Timer? _pointerIdleTimer;
  bool _pointerOverChrome = false;
  bool _pointerOverFocusControls = false;
  final Set<int> _chromePointers = {};
  int _chromeMenus = 0;
  bool _keyboardChromeFocus = false;
  bool _autoHideControls = false;
  bool _folded = false;
  bool _columnPicker = false;
  int? _selectedId;
  int? _targetId;
  Set<int> _railOffscreen = const {};
  bool _appHidden = false;
  late final AppLifecycleListener _lifecycle;
  ProjectionChannel? _projection;
  String? _projectionDisplay;
  bool _projectionChoosing = false;
  PlaybackRemote? _remote;
  RemotePlaybackTarget? _remoteTarget;
  TranslationHost? _translationHost;
  MultiviewTranslationCoordinator? _translationCoordinator;

  /// The screen was sideways when the fullscreen began (a tablet held so):
  /// leaving turns it back sideways, not upright (issue #5).
  bool _sidewaysBefore = false;

  @override
  void initState() {
    super.initState();
    _translationHost = ref.read(translationHostProvider);
    final services = ref.read(appServicesProvider);
    final store = services.store;
    final sites = ref.read(sitesProvider);
    final danmaku = ref.read(danmakuProvider);
    final sessions = ref.read(playbackSessionFactoryProvider);
    final memoryBytes = MultiviewPage.totalMemoryBytes();
    final maxCells = multiviewMaxCells(
      mobile: _mobile,
      processors: MultiviewPage.processors(),
      totalMemoryBytes: memoryBytes,
    );
    final config = _engineConfig(store.settings, concurrentCells: maxCells, totalMemoryBytes: memoryBytes);
    _controller = MultiviewController(
      siteOf: sites.maybeOf,
      newSession: () => sessions(config: config),
      danmakuFor: danmaku.connectionFor,
      danmakuSupports: danmaku.supports,
      store: store,
      interruptions: PlaybackInterruptionRegistry.instance,
      mayActInForeground: () => mounted && !_appHidden && liveRouteObserver.isPageVisible(ModalRoute.of(context)),
      mayAutomaticallySwitch: () => mounted && !_appHidden && (ModalRoute.isCurrentOf(context) ?? true),
      mobile: _mobile,
      maxCells: maxCells,
      toast: (message) => AppNavigator.toast(message),
      emotes: ref.read(emoteLibraryProvider),
    )..addListener(_onControllerChanged);
    _translationCoordinator = MultiviewTranslationCoordinator(controller: _controller, host: _translationHost!);
    _unregisterPresentation = PlaybackInterruptionRegistry.instance.register(
      resource: this,
      owner: this,
      suspend: _suspendPresentation,
    );
    _remote = services.remoteControl;
    _remoteTarget = playbackRemoteTarget(
      available: () => mounted && (ModalRoute.isCurrentOf(context) ?? true),
      room: () => _controller.cells[_selectedIndex].room,
      session: () => _controller.cells[_selectedIndex].session,
      refresh: () => _controller.retry(_selectedIndex, reload: true),
      volume: (value) => _controller.setVolume(_selectedIndex, value),
      navigation: {
        'fullscreen': () async {
          await _setMode(_mode == _DisplayMode.fullscreen ? _DisplayMode.normal : _DisplayMode.fullscreen);
          return true;
        },
        'danmaku': () async {
          _controller.setDanmakuEnabled(enabled: !_controller.danmakuEnabled);
          return true;
        },
        'back': AppNavigator.mouseBack,
        'previous': () async => _remoteSelect(-1),
        'up': () async => _remoteSelect(-1),
        'next': () async => _remoteSelect(1),
        'down': () async => _remoteSelect(1),
      },
    );
    _remote!.register(_remoteTarget!);
    unawaited(_controller.start());
    HardwareKeyboard.instance.addHandler(_onKey);
    FocusManager.instance.addListener(_armChromeTimer);
    // No video is decoded while the app is out of sight (UI_PLAN §9.3).
    _lifecycle = AppLifecycleListener(onHide: () => _setAppHidden(true), onShow: () => _setAppHidden(false));
    liveRouteObserver.topPage.addListener(_foregroundPolicyChanged);
    liveRouteObserver.openPopups.addListener(_foregroundPolicyChanged);
  }

  /// The player settings (M9) as the engine's configuration (as the live
  /// room).
  static MpvEngineConfig _engineConfig(SettingsStore settings, {int concurrentCells = 2, int? totalMemoryBytes}) {
    final platform = mpvPlatformOf(defaultTargetPlatform) ?? MpvPlatform.linux;
    final budget = MpvDemuxerBudget.forDevice(
      totalMemoryBytes: totalMemoryBytes,
      android: platform == MpvPlatform.android,
      concurrentCells: concurrentCells,
    );
    return MpvEngineConfig(
      platform: platform,
      hardwareDecoding: settings.get(Settings.enableCodec),
      customOutput: settings.get(Settings.customPlayerOutput),
      // Keep the embedded default; the single-room window preference never applies to cells.
      videoOutputDriver: switch (defaultTargetPlatform) {
        TargetPlatform.windows || TargetPlatform.linux => 'libmpv',
        _ => settings.get(Settings.videoOutputDriver),
      },
      hardwareDecoder: settings.get(Settings.videoHardwareDecoder),
      audioOutputDriver: settings.get(Settings.audioOutputDriver),
      androidCompatibility: settings.get(Settings.playerCompatMode),
      rtxVideoSuperResolution: settings.get(Settings.enableRtxVsr),
      volumeGainDb: settings.get(Settings.volumeBoostDb),
      demuxerMaxBytes: budget.demuxerMaxBytes,
      demuxerMaxBackBytes: budget.demuxerMaxBackBytes,
      cacheSecs: budget.cacheSecs,
      demuxerReadaheadSecs: budget.demuxerReadaheadSecs,
    );
  }

  void _onControllerChanged() {
    final cells = _controller.cells;
    bool exists(int? id) => cells.any((cell) => cell.id == id);
    _cellKeys.removeWhere((id, _) => !exists(id));
    bool visible(int? id) => cells.indexed.any((entry) => entry.$2.id == id && _controller.isCellPresented(entry.$1));
    if (!exists(_selectedId) || !visible(_selectedId)) _selectedId = null;
    if (!exists(_targetId) || !visible(_targetId)) _targetId = null;
    if (mounted) {
      _translationCoordinator?.sync(selectedCellId: _selectedId);
    }
  }

  void _foregroundPolicyChanged() {
    _controller.reevaluateForegroundPolicy();
    _armChromeTimer();
  }

  @override
  void dispose() {
    _chromeTimer?.cancel();
    _chromeTimer = null;
    _pointerIdleTimer?.cancel();
    _pointerIdleTimer = null;
    _chromePointers.clear();
    _cellKeys.clear();
    FocusManager.instance.removeListener(_armChromeTimer);
    liveRouteObserver.topPage.removeListener(_foregroundPolicyChanged);
    liveRouteObserver.openPopups.removeListener(_foregroundPolicyChanged);
    _unregisterPresentation?.call();
    if (_remoteTarget case final target?) _remote?.unregister(target);
    unawaited(_projection?.close());
    _lifecycle.dispose();
    HardwareKeyboard.instance.removeHandler(_onKey);
    if (_mode == _DisplayMode.fullscreen && _mobile) unawaited(_restoreSystemUi());
    if (_mode == _DisplayMode.fullscreen && !_mobile) unawaited(DesktopWindow.setFullScreen(on: false));
    _translationCoordinator?.dispose();
    _translationCoordinator = null;
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    super.dispose();
  }

  void _mutate(VoidCallback fn) => setState(fn);

  // ---- build ----

  static _Arrangement _arrangementOf(Size size) {
    // A short and wide page is a landscape phone, whatever its width (5.1);
    // a phone's split screen (compact both ways) stays upright (A04.1).
    if (WindowClass.of(size).isPhoneLandscape) return _Arrangement.landscape;
    if (size.width >= 840) return _Arrangement.wide;
    return _Arrangement.portrait;
  }

  @override
  Widget build(BuildContext context) {
    _autoHideControls = watchSetting(ref, Settings.multiviewAutoHideControls);
    final page = PopScope(
      canPop: _exiting,
      onPopInvokedWithResult: (didPop, _) => _onBack(didPop),
      child: EdgeSwipeBack(
        // PopScope intentionally waits for the video textures to leave the tree.
        // iOS does not dispatch its disabled pop gesture, so use that same safe
        // exit path from the edge without bypassing panels or fullscreen.
        enabled: defaultTargetPlatform == TargetPlatform.iOS && !_exiting,
        onBack: () => _onBack(false),
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => LayoutBuilder(
            builder: (context, constraints) {
              _arrangement = _arrangementOf(constraints.biggest);
              return _mode == _DisplayMode.normal ? _normal(context) : _bare(context, constraints.biggest);
            },
          ),
        ),
      ),
    );
    return PlaybackKeyboardScope(child: page);
  }
}
