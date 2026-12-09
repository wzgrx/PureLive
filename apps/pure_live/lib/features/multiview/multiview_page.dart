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

  @override
  void initState() {
    super.initState();
    final services = ref.read(appServicesProvider);
    final store = services.store;
    final sites = ref.read(sitesProvider);
    final danmaku = ref.read(danmakuProvider);
    final sessions = ref.read(playbackSessionFactoryProvider);
    final config = _engineConfig(store.settings);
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
      maxCells: multiviewMaxCells(
        mobile: _mobile,
        processors: MultiviewPage.processors(),
        totalMemoryBytes: MultiviewPage.totalMemoryBytes(),
      ),
      toast: (message) => AppNavigator.toast(message),
      emotes: ref.read(emoteLibraryProvider),
    )..addListener(_onControllerChanged);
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
  static MpvEngineConfig _engineConfig(SettingsStore settings) => MpvEngineConfig(
    platform: mpvPlatformOf(defaultTargetPlatform) ?? MpvPlatform.linux,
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
  );

  void _onControllerChanged() {
    final cells = _controller.cells;
    bool exists(int? id) => cells.any((cell) => cell.id == id);
    _cellKeys.removeWhere((id, _) => !exists(id));
    bool visible(int? id) => cells.indexed.any((entry) => entry.$2.id == id && _controller.isCellPresented(entry.$1));
    if (!exists(_selectedId) || !visible(_selectedId)) _selectedId = null;
    if (!exists(_targetId) || !visible(_targetId)) _targetId = null;
  }

  void _foregroundPolicyChanged() {
    _controller.reevaluateForegroundPolicy();
    _armChromeTimer();
  }

  @override
  void dispose() {
    _chromeTimer?.cancel();
    _chromeTimer = null;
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
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    super.dispose();
  }

  // ---- selection and the picker's target ----

  /// The cell whose controls show: the one tapped or long-pressed last,
  /// else the controller's (the large cell in 1+3, else the audible one).
  int get _selectedIndex {
    final cells = _controller.cells;
    final index = cells.indexWhere(
      (cell) =>
          cell.id == _selectedId && cell.stage != CellStage.empty && _controller.isCellPresented(cells.indexOf(cell)),
    );
    return index >= 0 ? index : _controller.selectedIndex;
  }

  bool get _hasSelection {
    final cells = _controller.cells;
    final index = _selectedIndex;
    return index < cells.length && cells[index].stage != CellStage.empty;
  }

  /// The cell the picker fills: the one the user chose, else the first
  /// empty one, else one that failed or is offline, else the selected one
  /// (its room is replaced, "第 1 格换台").
  int get _targetIndex {
    // A cell panel's direct picker replaces that cell, even while another
    // cell is empty or a previous picker had a different target.
    if (_cellPickerVisible) return _selectedIndex;
    final cells = _controller.cells;
    final chosen = cells.indexWhere((cell) => cell.id == _targetId);
    if (chosen >= 0 && _controller.isCellPresented(chosen)) return chosen;
    final empty = cells.indexWhere(
      (cell) => cell.stage == CellStage.empty && _controller.isCellPresented(cells.indexOf(cell)),
    );
    if (empty >= 0) return empty;
    final assignable = cells.indexWhere((cell) => cell.assignable && _controller.isCellPresented(cells.indexOf(cell)));
    if (assignable >= 0) return assignable;
    return _selectedIndex;
  }

  /// A side panel or a wide upright panel keeps the picker below volume.
  /// Compact upright phones retain the shorter controls-only sheet.
  bool get _cellPickerVisible => _overlay == _Overlay.cell && _arrangement != _Arrangement.portrait;

  /// The picker is on screen (its target cell gets the dashed frame).
  bool get _pickerVisible => switch (_mode) {
    _DisplayMode.normal => switch (_arrangement) {
      _Arrangement.portrait => true,
      _Arrangement.wide => !_folded && _overlay != _Overlay.danmaku,
      _Arrangement.landscape => !_folded && _overlay != _Overlay.danmaku && (_columnPicker || !_hasSelection),
    },
    _ => _overlay == _Overlay.picker || _cellPickerVisible,
  };

  int? _shownIn(LiveRoom room) {
    final index = _controller.indexOfRoom(room);
    return index < 0 ? null : index + 1;
  }

  void _pick(LiveRoom room) {
    final cells = _controller.cells;
    final shown = _controller.indexOfRoom(room);
    if (shown >= 0) {
      // W4: the same stream twice only costs a decoder; select its cell.
      AppNavigator.toast(i18n('multiview_already_shown', args: {'index': '${shown + 1}'}));
      _select(shown);
      return;
    }
    final target = _targetIndex.clamp(0, cells.length - 1);
    final cell = cells[target];
    final smallCell = _controller.layout == MultiviewLayout.focus && target != _controller.focusedIndex;
    unawaited(_controller.assign(target, room));
    setState(() {
      // The next empty cell becomes the target, so rooms can be picked in a row.
      _targetId = null;
      if (!smallCell) _selectedId = cell.id;
      // A landscape phone keeps picking while cells are empty, then shows
      // the controls.
      _columnPicker = _controller.cells.any((other) => other.stage == CellStage.empty);
      if (_overlay == _Overlay.picker || _cellPickerVisible) _overlay = _Overlay.none;
    });
  }

  void _select(int index) {
    final cell = _controller.cells[index];
    setState(() {
      _selectedId = cell.id;
      _columnPicker = false;
      if (_overlay == _Overlay.picker || _cellPickerVisible) _overlay = _Overlay.none;
    });
    if (!cell.playing) return;
    if (_controller.overlayConfig.enabled) {
      unawaited(_controller.setAudioFocus(index));
    } else if (_controller.layout == MultiviewLayout.focus) {
      unawaited(_controller.promote(index));
    } else {
      unawaited(_controller.setAudioFocus(index));
    }
  }

  bool _remoteSelect(int delta) {
    final playing = _controller.cells.indexed
        .where((entry) => entry.$2.playing && _controller.isCellPresented(entry.$1))
        .map((entry) => entry.$1)
        .toList();
    if (playing.length < 2) return false;
    final at = playing.indexOf(_selectedIndex);
    final target = playing[(at + delta) % playing.length];
    _select(target);
    if (_controller.cells[target].room case final room?) _project(room);
    return true;
  }

  /// Makes cell [index] the picker's target and shows the picker.
  void _openPicker(int index) {
    setState(() {
      _targetId = _controller.cells[index].id;
      if (_mode == _DisplayMode.normal) {
        _folded = false;
        _columnPicker = true;
        if (_overlay == _Overlay.danmaku) _overlay = _Overlay.none;
      } else {
        _overlay = _Overlay.picker;
      }
    });
  }

  void _onCellTap(int index) {
    final cell = _controller.cells[index];
    if (cell.stage == CellStage.playing && cell.room != null) _project(cell.room!);
    switch (cell.stage) {
      case CellStage.playing:
        final overlay = _controller.overlayProjection;
        if (overlay != null) {
          _show(cell);
          if (_mode != _DisplayMode.normal && index == overlay.mainIndex) _setChromeVisible(!_barVisible);
          unawaited(_controller.setAudioFocus(index));
          _armChromeTimer();
          return;
        }
        if (_controller.layout == MultiviewLayout.focus) {
          if (_controller.focusedIndex != index) {
            setState(() {
              _barVisible = false;
              _selectedId = cell.id;
              _columnPicker = false;
            });
            unawaited(_controller.promote(index));
          } else {
            setState(() {
              _selectedId = cell.id;
              _columnPicker = false;
              // c14: the large cell's bar only where the controls are hidden.
              if (_mode != _DisplayMode.normal) _barVisible = !_barVisible;
            });
          }
          _armChromeTimer();
          return;
        }
        if (_mode != _DisplayMode.normal) {
          setState(() => _selectedId = cell.id);
          _setChromeVisible(!_barVisible);
        } else {
          _show(cell);
        }
        unawaited(_controller.setAudioFocus(index));
      case CellStage.resolving:
        _show(cell);
      case CellStage.empty || CellStage.offline || CellStage.failed:
        _openPicker(index);
    }
  }

  void _project(LiveRoom room) {
    final display = _projectionDisplay;
    if (display == null) return;
    final channel = _projection ??= ProjectionChannel(ref.read(appServicesProvider).dataRoot);
    unawaited(
      channel.select(ProjectionSelection(room, display: display)).catchError((Object error) {
        if (mounted) AppNavigator.toast(i18n('projection_failed'));
      }),
    );
  }

  Future<void> _toggleProjection() async {
    if (_projectionChoosing) return;
    if (_projectionDisplay != null) {
      await _applyProjection('off');
      return;
    }
    final saved = ref.read(storeProvider).settings.get(Settings.multiviewProjectionDisplay);
    if (saved.isEmpty) {
      await _applyProjection(saved);
      return;
    }
    try {
      if (saved != 'unset' &&
          ref.read(projectionDisplaysProvider)().any((display) => display.persistenceKey == saved)) {
        await _applyProjection(saved);
        return;
      }
    } on Object {
      // A disconnected display must not be silently replaced by another.
    }
    await _chooseProjection();
  }

  Future<void> _chooseProjection() async {
    if (_projectionChoosing) return;
    _projectionChoosing = true;
    try {
      await _chooseProjectionDisplay();
    } finally {
      _projectionChoosing = false;
    }
  }

  Future<void> _chooseProjectionDisplay() async {
    final displays = <DesktopDisplayGeometry>[];
    try {
      displays.addAll(ref.read(projectionDisplaysProvider)());
    } on Object {
      AppNavigator.toast(i18n('projection_failed'));
      return;
    }
    final selection = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(i18n('projection_title')),
        children: [
          Padding(padding: const EdgeInsets.all(16), child: Text(i18n('projection_hint'))),
          SimpleDialogOption(onPressed: () => Navigator.pop(context, 'off'), child: Text(i18n('projection_off'))),
          SimpleDialogOption(
            key: const ValueKey('projection-current'),
            onPressed: () => Navigator.pop(context, ''),
            child: Text(i18n('projection_current')),
          ),
          for (var i = 0; i < displays.length; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, displays[i].persistenceKey),
              child: Text(i18n('projection_display', args: {'index': '${i + 1}', 'name': displays[i].name})),
            ),
        ],
      ),
    );
    if (!mounted || selection == null) return;
    if (selection != 'off') {
      await ref.read(storeProvider).settings.set(Settings.multiviewProjectionDisplay, selection);
    }
    if (mounted) await _applyProjection(selection);
  }

  Future<void> _applyProjection(String selection) async {
    setState(() => _projectionDisplay = selection == 'off' ? null : selection);
    if (selection == 'off') {
      final channel = _projection;
      _projection = null;
      await channel?.close();
    } else if (_hasSelection) {
      final room = _controller.cells[_selectedIndex].room;
      if (room != null) _project(room);
    }
  }

  /// Shows [cell]'s controls (the landscape column leaves the picker).
  void _show(MultiviewCell cell) => setState(() {
    _selectedId = cell.id;
    _columnPicker = false;
  });

  /// Long press and right click (3.x's cell menu): the cell's controls, in
  /// place on the page, in a panel in the immersive and fullscreen modes.
  void _onCellLongPress(int index) {
    setState(() {
      _selectedId = _controller.cells[index].id;
      if (_mode == _DisplayMode.normal) {
        _columnPicker = false;
        _folded = false;
        if (_overlay == _Overlay.danmaku) _overlay = _Overlay.none;
      } else {
        _overlay = _Overlay.cell;
      }
    });
  }

  void _toggleDanmakuSettings() => setState(() {
    _overlay = _overlay == _Overlay.danmaku ? _Overlay.none : _Overlay.danmaku;
    _folded = false;
  });

  Future<void> _openLiveRoom(LiveRoom room) async {
    if (AppNavigator.foregroundRoomOpen case final open?) {
      await open(room);
      return;
    }
    final lease = await PlaybackInterruptionRegistry.instance.acquire();
    try {
      if (!mounted) return;
      await navigateRoomWithRetirement(room).retired;
    } finally {
      await lease.release(resume: mounted && (ModalRoute.isCurrentOf(context) ?? true));
    }
  }

  Future<PlaybackInterruptionRestore?> _suspendPresentation() async {
    if (!mounted || _presentationHeld) return null;
    _presentationHeld = true;
    final mode = _mode;
    final fullscreen = DesktopWindow.fullScreen.value;
    final sideways = MediaQuery.orientationOf(context) == Orientation.landscape;
    Future<void> restore(bool resume) async {
      try {
        bool current() => resume && mounted && !_appHidden && liveRouteObserver.isPageVisible(ModalRoute.of(context));
        if (!current()) return;
        if (_mode != mode) setState(() => _mode = mode);
        if (!_mobile) {
          await DesktopWindow.setFullScreen(on: fullscreen);
          return;
        }
        if (mode == _DisplayMode.fullscreen) {
          await SystemUiVisibility.fullscreen();
          if (current()) await ScreenOrientation.landscape();
        } else {
          await SystemUiVisibility.restore();
          if (current()) await ScreenOrientation.restore(sideways: sideways);
        }
      } finally {
        _presentationHeld = false;
      }
    }

    return restore;
  }

  void _setLayout(MultiviewLayout layout) {
    setState(() => _barVisible = false);
    _armChromeTimer();
    unawaited(_controller.setLayout(layout));
  }

  /// The rail's cells out of sight ([indexes]); every cell while the app
  /// is hidden. They decode no video (UI_PLAN §9.3).
  void _setOffscreen(Set<int> indexes) {
    _railOffscreen = indexes;
    final cells = _controller.cells;
    _controller.setOffscreen({
      for (final (index, cell) in cells.indexed)
        if (_appHidden || indexes.contains(index)) cell.id,
    });
  }

  void _setAppHidden(bool hidden) {
    if (hidden == _appHidden) return;
    _appHidden = hidden;
    _foregroundPolicyChanged();
    _setOffscreen(_railOffscreen);
  }

  // ---- display modes and leaving ----

  /// Closes what is open, one step at a time (7. 返回链): a panel, the
  /// landscape column's picker, the immersive or fullscreen mode. False when
  /// nothing was open.
  bool _stepBack() {
    if (_overlay != _Overlay.none) {
      _closeOverlay();
      return true;
    }
    if (_mode == _DisplayMode.normal && _arrangement == _Arrangement.landscape && _columnPicker && _hasSelection) {
      setState(() => _columnPicker = false);
      return true;
    }
    if (_mode != _DisplayMode.normal) {
      unawaited(_setMode(_DisplayMode.normal));
      return true;
    }
    return false;
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    if (event.logicalKey == LogicalKeyboardKey.escape) return _stepBack();
    if (_overlay != _Overlay.none) return false;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isMetaPressed || keyboard.isAltPressed || keyboard.isShiftPressed) {
      return false;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused?.widget is EditableText || focused?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return false;
    }
    if (const [
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.space,
    ].contains(event.logicalKey)) {
      _keyboardChromeFocus = true;
      _armChromeTimer();
    }
    if (event.logicalKey == LogicalKeyboardKey.keyM) {
      _controller.toggleMuteAll();
    } else if (event.logicalKey == LogicalKeyboardKey.keyF || event.logicalKey == LogicalKeyboardKey.f11) {
      unawaited(_setMode(_mode == _DisplayMode.fullscreen ? _DisplayMode.normal : _DisplayMode.fullscreen));
    } else if (event.logicalKey == LogicalKeyboardKey.keyI) {
      unawaited(_setMode(_mode == _DisplayMode.immersive ? _DisplayMode.normal : _DisplayMode.immersive));
    } else {
      return false;
    }
    return true;
  }

  void _setChromeVisible(bool visible) {
    if (!mounted) return;
    setState(() => _barVisible = visible);
    _armChromeTimer();
  }

  void _closeOverlay() {
    if (!mounted) return;
    setState(() => _overlay = _Overlay.none);
    _armChromeTimer();
  }

  Future<void> _showOverlayControls() async {
    _onChromeMenu(true);
    try {
      await showMultiviewOverlayControls(
        context,
        _controller,
        onPick: (index) async {
          if (!mounted || index < 0 || index >= _controller.cells.length) return;
          setState(() {
            _selectedId = _controller.cells[index].id;
            _overlay = _Overlay.picker;
          });
          _openPicker(index);
        },
      );
    } finally {
      _onChromeMenu(false);
    }
  }

  void _onChromeMenu(bool open) {
    if (!mounted) return;
    _chromeMenus = (_chromeMenus + (open ? 1 : -1)).clamp(0, 8);
    _armChromeTimer();
  }

  void _onChromePointer(int pointer, {required bool down}) {
    _keyboardChromeFocus = false;
    if (down) {
      _chromePointers.add(pointer);
    } else {
      _chromePointers.remove(pointer);
    }
    _armChromeTimer();
  }

  bool get _holdingChrome {
    if (_overlay != _Overlay.none ||
        _pointerOverChrome ||
        _pointerOverFocusControls ||
        _chromePointers.isNotEmpty ||
        _chromeMenus > 0 ||
        ModalRoute.of(context)?.isCurrent == false) {
      return true;
    }
    // A mouse click may leave a button focused after the pointer leaves.
    // Only actual keyboard navigation should pin controls through focus.
    if (!_keyboardChromeFocus) return false;
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused?.findAncestorWidgetOfExactType<_ExitButton>() != null ||
        focused?.findAncestorWidgetOfExactType<FocusControlBar>() != null ||
        focused?.findAncestorWidgetOfExactType<RecordButton>() != null;
  }

  void _armChromeTimer() {
    _chromeTimer?.cancel();
    _chromeTimer = null;
    if (!mounted) return;
    if (!_barVisible) _pointerOverFocusControls = false;
    if (_mode == _DisplayMode.normal || !_barVisible) return;
    final focus = _controller.layout == MultiviewLayout.focus || _controller.overlayConfig.enabled;
    if (!focus && !ref.read(storeProvider).settings.get(Settings.multiviewAutoHideControls)) return;
    if (_holdingChrome) return;
    // The main picture's transport is transient even when the optional
    // corner controls keep their original, default-visible preference.
    _chromeTimer = Timer(Duration(seconds: focus ? 3 : 5), () {
      _chromeTimer = null;
      if (!mounted || _mode == _DisplayMode.normal || _holdingChrome) return;
      _setChromeVisible(false);
    });
  }

  Widget _chromeOptions() {
    final hide = watchSetting(ref, Settings.multiviewAutoHideControls);
    final corner = watchSetting(ref, Settings.multiviewControlsCorner);
    return PopupMenuButton<String>(
      key: const ValueKey('multiview-chrome-options'),
      tooltip: i18n('multiview_chrome_options'),
      icon: const Icon(AppIcons.settingsVideo),
      onSelected: (value) async {
        final settings = ref.read(storeProvider).settings;
        if (value == 'autoHide') {
          await settings.set(Settings.multiviewAutoHideControls, !hide);
        } else {
          await settings.set(Settings.multiviewControlsCorner, value);
        }
      },
      itemBuilder: (_) => [
        CheckedPopupMenuItem(
          key: const ValueKey('multiview-chrome-auto-hide'),
          value: 'autoHide',
          checked: hide,
          child: Text(i18n('multiview_chrome_auto_hide'), maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        const PopupMenuDivider(),
        for (final value in const ['topLeft', 'topRight', 'bottomLeft', 'bottomRight'])
          CheckedPopupMenuItem(
            key: ValueKey('multiview-chrome-$value'),
            value: value,
            checked: corner == value,
            child: Text(i18n('multiview_chrome_$value')),
          ),
      ],
    );
  }

  /// The screen was sideways when the fullscreen began (a tablet held so):
  /// leaving turns it back sideways, not upright (issue #5).
  bool _sidewaysBefore = false;

  Future<void> _setMode(_DisplayMode mode) async {
    if (!mounted || mode == _mode) return;
    final previous = _mode;
    if (mode == _DisplayMode.fullscreen) {
      _sidewaysBefore = MediaQuery.orientationOf(context) == Orientation.landscape;
    }
    setState(() {
      _mode = mode;
      _pointerOverChrome = false;
      _pointerOverFocusControls = false;
      _chromePointers.clear();
      _chromeMenus = 0;
      _keyboardChromeFocus = false;
      _overlay = _Overlay.none;
      _barVisible =
          mode != _DisplayMode.normal &&
          _controller.layout != MultiviewLayout.focus &&
          !_controller.overlayConfig.enabled;
    });
    _armChromeTimer();
    if (!_mobile) {
      // The whole window on desktops (window_manager).
      if (mode == _DisplayMode.fullscreen || previous == _DisplayMode.fullscreen) {
        await DesktopWindow.setFullScreen(on: mode == _DisplayMode.fullscreen);
      }
      return;
    }
    try {
      if (mode == _DisplayMode.fullscreen) {
        await SystemUiVisibility.fullscreen();
        await ScreenOrientation.landscape();
      } else if (previous == _DisplayMode.fullscreen) {
        await _restoreSystemUi();
      }
    } on Object {
      // The page keeps working without the system bars change.
    }
  }

  /// The system bars back; the phone upright first while auto-rotate is off
  /// (O05.3).
  Future<void> _restoreSystemUi() async {
    await SystemUiVisibility.restore();
    await ScreenOrientation.restore(sideways: _sidewaysBefore);
  }

  void _onBack(bool didPop) {
    if (didPop || _stepBack()) return;
    unawaited(_exitSafely());
  }

  /// Takes every video off the screen, lets two frames pass, then closes
  /// (3.x: the compositor must not draw a texture the engine is releasing).
  Future<void> _exitSafely() async {
    if (_exiting) return;
    setState(() => _exiting = true);
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final popped = await Navigator.of(context).maybePop();
    // Nothing to go back to (the first page): show the videos again.
    if (!popped && mounted) setState(() => _exiting = false);
  }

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

  Widget _normal(BuildContext context) {
    final landscape = _arrangement == _Arrangement.landscape;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: landscape ? 0 : null,
        title: landscape
            ? Row(
                children: [
                  Text(i18n('multiview_title')),
                  const SizedBox(width: 16),
                  Flexible(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          LayoutSegments(controller: _controller, onChanged: _setLayout),
                          const SizedBox(width: 8 - toolbarToggleInset),
                          ToolbarToggles(
                            controller: _controller,
                            onDanmakuSettings: _toggleDanmakuSettings,
                            onOverlaySettings: () => unawaited(_showOverlayControls()),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              )
            : Text(i18n('multiview_title')),
        actions: [
          _chromeOptions(),
          if (!_mobile)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onSecondaryTap: () => unawaited(_chooseProjection()),
              child: ToolbarToggle(
                key: const ValueKey('multiview-projection'),
                tooltip: i18n('projection_title'),
                on: _projectionDisplay != null,
                onPressed: () => unawaited(_toggleProjection()),
                child: const Icon(AppIcons.newWindow, size: 22),
              ),
            ),
          ToolbarToggle(
            key: const ValueKey('multiview-mix-audio'),
            tooltip: i18n('multiview_mix_audio'),
            on: _controller.mixAudio,
            onPressed: () => unawaited(_controller.setMixAudio(enabled: !_controller.mixAudio)),
            child: const Icon(AppIcons.mixAudio, size: 22),
          ),
          IconButton(
            key: const ValueKey('multiview-immersive'),
            tooltip: '${i18n('multiview_immersive')}${_mobile ? '' : ' (I)'}',
            icon: const Icon(AppIcons.immersive),
            onPressed: () => unawaited(_setMode(_DisplayMode.immersive)),
          ),
          IconButton(
            key: const ValueKey('multiview-fullscreen'),
            tooltip: '${i18n('multiview_fullscreen')}${_mobile ? '' : ' (F / F11)'}',
            icon: const Icon(AppIcons.gridFullscreen),
            onPressed: () => unawaited(_setMode(_DisplayMode.fullscreen)),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) => switch (_arrangement) {
            _Arrangement.portrait => _portraitBody(box),
            _Arrangement.landscape => _landscapeBody(box),
            _Arrangement.wide => _wideBody(),
          },
        ),
      ),
    );
  }

  /// The layouts and the switches on a row of their own (portrait, wide).
  /// The switches' 48-point targets fill the row's height and reach into
  /// the padding beside them: the circles stay where they were.
  Widget _toolbar({required bool icons}) => Padding(
    key: const ValueKey('multiview-toolbar'),
    padding: EdgeInsets.fromLTRB(icons ? 16 : 12, 4, (icons ? 16 : 8) - toolbarToggleInset, 4),
    child: Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => Align(
              alignment: AlignmentDirectional.centerStart,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: LayoutSegments(
                  controller: _controller,
                  icons: icons,
                  // Narrow phones and 1+3's fourth switch: narrower segments
                  // before smaller words.
                  dense: !icons && box.maxWidth < LayoutSegments.width,
                  onChanged: _setLayout,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8 - toolbarToggleInset),
        ToolbarToggles(
          controller: _controller,
          onDanmakuSettings: _toggleDanmakuSettings,
          onOverlaySettings: () => unawaited(_showOverlayControls()),
        ),
      ],
    ),
  );

  /// c2: the 16:9 cells above, as tall as the width wants (at most half the
  /// page), the selected cell's controls and the picker below.
  Widget _portraitBody(BoxConstraints box) {
    final natural = WallGeometry.of(
      _controller.overlayConfig.enabled ? MultiviewLayout.single : _controller.layout,
      width: box.maxWidth,
    ).size.height;
    final height = math.min(natural, box.maxHeight * 0.5);
    return Column(
      children: [
        _toolbar(icons: false),
        if (_controller.savedRooms.isNotEmpty) _restoreBar(),
        SizedBox(height: height, child: _wall()),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: _controlsAndPicker()),
              if (_overlay == _Overlay.danmaku)
                Positioned.fill(
                  child: _danmakuPanel(
                    dragToClose: true,
                    radius: const BorderRadius.vertical(top: Radius.circular(16)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// c3: a landscape phone: the cells as tall as the page, the rest of the
  /// width for the column (the controls, or the picker while picking).
  Widget _landscapeBody(BoxConstraints box) {
    final restore = _controller.savedRooms.isNotEmpty;
    var wallWidth = box.maxWidth;
    if (!_folded) {
      final geometry = WallGeometry.of(
        _controller.overlayConfig.enabled ? MultiviewLayout.single : _controller.layout,
        fillAvailable: _controller.fillAvailable,
        width: box.maxWidth - _minColumnWidth,
        height: box.maxHeight - (restore ? 52 : 0),
      );
      final column = (box.maxWidth - geometry.contentWidth - 6).clamp(_minColumnWidth, _columnWidth);
      wallWidth = box.maxWidth - column;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: wallWidth,
          child: Column(
            children: [
              if (restore) _restoreBar(),
              Expanded(child: _wallWithHandle()),
            ],
          ),
        ),
        if (!_folded) Expanded(child: _column(wide: false)),
      ],
    );
  }

  /// c3: tablets and desktops alike: the toolbar, the cells, and a 360-point
  /// column with the controls above the picker.
  Widget _wideBody() => Column(
    children: [
      _toolbar(icons: true),
      if (_controller.savedRooms.isNotEmpty) _restoreBar(),
      Expanded(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _wallWithHandle(gap: 4)),
            if (!_folded) SizedBox(width: _columnWidth, child: _column(wide: true)),
          ],
        ),
      ),
    ],
  );

  Widget _wall({double gap = 3, Rect? avoid}) => MultiviewLevelGestures(
    controller: _controller,
    selectedIndex: _selectedIndex,
    enabled: _mobile && MediaQuery.orientationOf(context) == Orientation.landscape && _overlay == _Overlay.none,
    child: MultiviewWall(
      fillAvailable: _controller.fillAvailable,
      overlayProjection: _controller.overlayProjection,
      visibilityToken: _controller.presentationRevision,
      overlayMainFooter: _controller.overlayProjection != null && _mode != _DisplayMode.normal && _barVisible
          ? _mainControlBar(_controller.overlayProjection!.mainIndex)
          : null,
      layout: _controller.layout,
      count: _controller.cells.length,
      focused: _controller.focusedIndex,
      gap: gap,
      padding: gap,
      avoid: avoid,
      onAddCell: _controller.canAddCell ? _controller.addCell : null,
      onOffscreen: _setOffscreen,
      cellBuilder: _cell,
    ),
  );

  /// The wall with the column's fold handle on its right edge (22).
  Widget _wallWithHandle({double gap = 3}) => Stack(
    children: [
      Positioned.fill(child: _wall(gap: gap)),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: _FoldHandle(folded: _folded, onTap: () => setState(() => _folded = !_folded)),
      ),
    ],
  );

  /// The right column: the danmaku settings while open; else the controls
  /// and the picker (wide), or one of them (a landscape phone).
  Widget _column({required bool wide}) {
    final scheme = Theme.of(context).colorScheme;
    final Widget child;
    if (_overlay == _Overlay.danmaku) {
      child = _danmakuPanel();
    } else if (wide) {
      child = _controlsAndPicker(compact: true);
    } else if (_columnPicker || !_hasSelection) {
      child = RoomPicker(
        keyPrefix: 'multiview',
        shownIn: _shownIn,
        onPicked: _pick,
        header: _pickerHeader(onClose: _hasSelection ? () => setState(() => _columnPicker = false) : null),
      );
    } else {
      child = SingleChildScrollView(child: _controls(compact: true));
    }
    return DecoratedBox(
      key: const ValueKey('multiview-column'),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: BorderDirectional(start: BorderSide(color: scheme.outlineVariant)),
      ),
      child: child,
    );
  }

  Widget _controlsAndPicker({bool compact = false, bool scrollControls = false}) => LayoutBuilder(
    builder: (context, constraints) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_hasSelection) ...[
          if (scrollControls)
            // Leave room for direct selection in short windows or large
            // text. Both regions retain their own scrolling controls.
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: constraints.maxHeight / 2),
              child: SingleChildScrollView(child: _controls(compact: compact)),
            )
          else
            _controls(compact: compact),
          const Divider(height: 1),
        ],
        Expanded(
          child: RoomPicker(keyPrefix: 'multiview', shownIn: _shownIn, onPicked: _pick, header: _pickerHeader()),
        ),
      ],
    ),
  );

  Widget _controls({required bool compact}) {
    final cells = _controller.cells;
    final index = _selectedIndex;
    if (index < 0 || index >= cells.length) return const SizedBox.shrink();
    return MultiviewCellControls(
      key: ValueKey('multiview-controls-${cells[index].id}'),
      controller: _controller,
      index: index,
      compact: compact,
      onChangeRoom: () => _openPicker(index),
      onEnterRoom: (room) => unawaited(_openLiveRoom(room)),
    );
  }

  (String, String?) _pickerTitle() {
    final cells = _controller.cells;
    final target = _targetIndex.clamp(0, cells.length - 1);
    final room = cells[target].room;
    if (cells[target].stage == CellStage.empty || room == null) {
      return (i18n('multiview_pick_title', args: {'index': '${target + 1}'}), i18n('multiview_pick_hint'));
    }
    return (
      i18n('multiview_replace_title', args: {'index': '${target + 1}'}),
      i18n('multiview_replace_hint', args: {'name': room.displayNick(platformName(room.platform))}),
    );
  }

  Widget _pickerHeader({VoidCallback? onClose}) {
    final (title, hint) = _pickerTitle();
    return PickerHeader(title: title, hint: onClose == null ? hint : null, onClose: onClose);
  }

  Widget _danmakuPanel({bool dragToClose = false, BorderRadius? radius}) {
    final theme = Theme.of(context);
    return RoomSidePanel(
      key: const ValueKey('multiview-danmaku-panel'),
      title: i18n('danmaku_settings'),
      dragToClose: dragToClose,
      borderRadius: radius,
      onClose: _closeOverlay,
      actions: [
        Flexible(
          flex: 3,
          child: Text(
            i18n('multiview_danmaku_panel_hint'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.regular.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      ],
      child: const DanmakuSettingsContent(),
    );
  }

  Widget _restoreBar() {
    final count = _controller.savedRooms.whereType<LiveRoom>().length;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Material(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 4, 0),
          child: Row(
            children: [
              Icon(AppIcons.restoreLast, size: 18, color: scheme.onSecondaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  i18n('multiview_restore_hint', args: {'count': '$count'}),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSecondaryContainer),
                ),
              ),
              TextButton(onPressed: _controller.dismissSaved, child: Text(i18n('multiview_restore_dismiss'))),
              TextButton(
                key: const ValueKey('multiview-restore'),
                onPressed: () => unawaited(_controller.restoreLast()),
                child: Text(i18n('multiview_restore')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Immersive (the status bar stays) and fullscreen (no system bars): the
  /// cells alone on black, the exit and mute buttons in the top-left corner
  /// (c12), and a panel on the right (landscape) or at the bottom (portrait)
  /// for a long-pressed cell, the picker or the danmaku settings (c13).
  bool get _bareChromeVisible {
    if (_barVisible) return true;
    if (_controller.layout != MultiviewLayout.focus && !_controller.overlayConfig.enabled) {
      return !_autoHideControls || !_controller.cells.any((cell) => cell.playing);
    }
    final index = _controller.overlayProjection?.mainIndex ?? _controller.focusedIndex;
    final cells = _controller.cells;
    // Empty, failed and opening main cells keep an immediate exit route.
    return index < 0 || index >= cells.length || !cells[index].playing;
  }

  Widget _bare(BuildContext context, Size size) {
    final fullscreen = _mode == _DisplayMode.fullscreen;
    final padding = MediaQuery.paddingOf(context);
    final cells = _controller.cells;
    final room = cells.isEmpty ? null : cells[_selectedIndex].room;
    final canRecord = room != null && (ref.watch(recordingProvider)?.available ?? false);
    final corner = watchSetting(ref, Settings.multiviewControlsCorner);
    final right = corner.endsWith('Right');
    final bottom = corner.startsWith('bottom');
    const button = kMinInteractiveDimension;
    final width = button * (canRecord ? 5 : 4) + 8 * (canRecord ? 4 : 3);
    final left = right ? math.max(padding.left + 12, size.width - padding.right - 12 - width) : padding.left + 12;
    final top = bottom ? math.max(padding.top + 12, size.height - padding.bottom - 12 - button) : padding.top + 12;
    final exit = Rect.fromLTWH(left, top, button, button);
    final mute = exit.shift(const Offset(button + 8, 0));
    final mix = mute.shift(const Offset(button + 8, 0));
    final edit = mix.shift(const Offset(button + 8, 0));
    final record = edit.shift(const Offset(button + 8, 0));
    final controls = exit.expandToInclude(canRecord ? record : edit);
    final wall = fullscreen
        ? MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            removeLeft: true,
            removeRight: true,
            child: _wall(avoid: controls),
          )
        : SafeArea(child: _wall(avoid: controls.shift(Offset(-padding.left, -padding.top))));
    return Scaffold(
      backgroundColor: OnVideoColors.ground,
      body: Listener(
        onPointerDown: (event) => _onChromePointer(event.pointer, down: true),
        onPointerUp: (event) => _onChromePointer(event.pointer, down: false),
        onPointerCancel: (event) => _onChromePointer(event.pointer, down: false),
        child: MouseRegion(
          onHover: (event) {
            _keyboardChromeFocus = false;
            _pointerOverChrome = _bareChromeVisible && controls.contains(event.localPosition);
            if (!_barVisible) {
              _setChromeVisible(true);
            } else {
              _armChromeTimer();
            }
          },
          onExit: (_) {
            _pointerOverChrome = false;
            _armChromeTimer();
          },
          child: Stack(
            children: [
              Positioned.fill(child: wall),
              if (_bareChromeVisible) ...[
                Positioned.fromRect(
                  rect: exit,
                  child: _ExitButton(
                    key: ValueKey(fullscreen ? 'multiview-fullscreen-exit' : 'multiview-immersive-exit'),
                    icon: fullscreen ? AppIcons.gridExitFullscreen : AppIcons.exitImmersive,
                    tooltip: i18n(fullscreen ? 'multiview_fullscreen_exit' : 'multiview_immersive_exit'),
                    onTap: () => unawaited(_setMode(_DisplayMode.normal)),
                  ),
                ),
                Positioned.fromRect(
                  rect: mute,
                  child: Semantics(
                    button: true,
                    toggled: _controller.allMuted,
                    child: _ExitButton(
                      key: const ValueKey('multiview-bare-mute-all'),
                      icon: _controller.allMuted ? AppIcons.mutedAll : AppIcons.muteAll,
                      tooltip: i18n(_controller.allMuted ? 'multiview_unmute_all' : 'multiview_mute_all'),
                      onTap: _controller.toggleMuteAll,
                    ),
                  ),
                ),
                Positioned.fromRect(
                  rect: mix,
                  child: Semantics(
                    button: true,
                    toggled: _controller.mixAudio,
                    child: _ExitButton(
                      key: const ValueKey('multiview-bare-mix-audio'),
                      icon: AppIcons.mixAudio,
                      tooltip: i18n('multiview_mix_audio'),
                      onTap: () => unawaited(_controller.setMixAudio(enabled: !_controller.mixAudio)),
                    ),
                  ),
                ),
              ],
              if (_bareChromeVisible) ...[
                Positioned.fromRect(
                  rect: edit,
                  child: _ExitButton(
                    key: const ValueKey('multiview-bare-cell-controls'),
                    icon: AppIcons.settingsVideo,
                    tooltip: i18n('multiview_cell_options'),
                    onTap: () => setState(() => _overlay = _Overlay.cell),
                  ),
                ),
                if (canRecord)
                  Positioned.fromRect(
                    rect: record,
                    child: RecordButton(
                      key: const ValueKey('multiview-bare-record'),
                      room: room,
                      latest: () {
                        final current = _controller.cells;
                        final selected = _selectedIndex;
                        return selected >= 0 && selected < current.length ? current[selected].room ?? room : room;
                      },
                      onVideo: true,
                      enabled: !room.isRecord,
                    ),
                  ),
              ],
              if (_overlay != _Overlay.none) _overlayPanel(size),
            ],
          ),
        ),
      ),
    );
  }

  Widget _overlayPanel(Size size) {
    final side = size.width > size.height;
    void close() => _closeOverlay();
    final panel = switch (_overlay) {
      _Overlay.danmaku => _danmakuPanel(
        dragToClose: !side,
        radius: _panelRadius(side: side),
      ),
      _Overlay.cell => RoomSidePanel(
        key: const ValueKey('multiview-cell-panel'),
        title: i18n('multiview_cell_number', args: {'index': '${_selectedIndex + 1}'}),
        dragToClose: !side,
        borderRadius: _panelRadius(side: side),
        onClose: close,
        child: _cellPickerVisible
            ? _controlsAndPicker(compact: true, scrollControls: true)
            : SingleChildScrollView(child: _controls(compact: true)),
      ),
      _Overlay.picker || _Overlay.none => RoomSidePanel(
        key: const ValueKey('multiview-picker-panel'),
        title: _pickerTitle().$1,
        dragToClose: !side,
        borderRadius: _panelRadius(side: side),
        onClose: close,
        child: RoomPicker(keyPrefix: 'multiview', shownIn: _shownIn, onPicked: _pick),
      ),
    };
    if (side) {
      return Positioned(top: 0, bottom: 0, right: 0, width: math.min(_columnWidth, size.width / 2), child: panel);
    }
    final height = _overlay == _Overlay.cell && !_cellPickerVisible
        ? math.min<double>(320, size.height * 0.6)
        : size.height * 0.55;
    return Positioned(left: 0, right: 0, bottom: 0, height: height, child: panel);
  }

  static BorderRadius _panelRadius({required bool side}) => side
      ? const BorderRadius.horizontal(left: Radius.circular(16))
      : const BorderRadius.vertical(top: Radius.circular(16));

  Widget _cell(int index, {required bool large, required double nameInset}) {
    final cells = _controller.cells;
    final cell = cells[index];
    final focusLayout = _controller.layout == MultiviewLayout.focus || _controller.overlayConfig.enabled;
    final bar = large && focusLayout && _mode != _DisplayMode.normal && _barVisible;
    return MultiviewCellView(
      key: _cellKeys.putIfAbsent(cell.id, () => GlobalKey(debugLabel: 'multiview_cell_${cell.id}')),
      cell: cell,
      mirrored: watchSetting(ref, Settings.videoMirror),
      position: index + 1,
      audible: _controller.isCellAudible(index),
      mixAudio: _controller.mixAudio,
      pickTarget: _pickerVisible && index == _targetIndex && cell.assignable,
      saver: !_controller.overlayConfig.enabled && focusLayout && _controller.smallCellsLowQuality && !large,
      showVideo: !_exiting,
      // N01.2 c4 (D-035): "屏幕常亮" as in the room (3.x's cells always kept
      // the screen on).
      keepScreenOn: watchSetting(ref, Settings.enableScreenKeepOn),
      nameInset: nameInset,
      showCornerMarks: !large || _mode == _DisplayMode.normal || _bareChromeVisible,
      onTap: () => _onCellTap(index),
      onLongPress: cell.stage == CellStage.empty ? null : () => _onCellLongPress(index),
      onRetry: () => unawaited(_controller.retry(index)),
      onPlayCarousel: () => unawaited(_controller.playCarousel(index)),
      danmaku: MultiviewCellDanmaku(controller: _controller, index: index),
      fit: videoFits[_controller.fitIndexFor(index)],
      footer: bar && !_controller.overlayConfig.enabled ? _mainControlBar(index) : null,
    );
  }

  Widget _mainControlBar(int index) {
    final cells = _controller.cells;
    if (index < 0 || index >= cells.length) return const SizedBox.shrink();
    final cell = cells[index];
    return MouseRegion(
      onEnter: (_) {
        _pointerOverFocusControls = true;
        _armChromeTimer();
      },
      onExit: (_) {
        _pointerOverFocusControls = false;
        _armChromeTimer();
      },
      child: FocusControlBar(
        controller: _controller,
        index: index,
        fullscreen: _mode == _DisplayMode.fullscreen,
        onMenu: _onChromeMenu,
        onDanmakuSettings: () => setState(() => _overlay = _Overlay.danmaku),
        onVolume: () => setState(() {
          _selectedId = cell.id;
          _overlay = _Overlay.cell;
        }),
        onFullscreen: () =>
            unawaited(_setMode(_mode == _DisplayMode.fullscreen ? _DisplayMode.normal : _DisplayMode.fullscreen)),
      ),
    );
  }
}

/// The handle on the column's edge that folds it away and back (22, as
/// U.2d's chat column). It answers taps 48 wide (A04.1, docs/specs/UI.md
/// §5.4): the clear part reaches over the wall's edge, the tab and its
/// ripple stay 22.
class _FoldHandle extends StatelessWidget {
  const new({required this.folded, required this.onTap});

  final bool folded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: i18n(folded ? 'multiview_unfold_column' : 'multiview_fold_column'),
      child: Semantics(
        button: true,
        onTap: onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: onTap,
          child: SizedBox(
            width: kMinInteractiveDimension,
            height: 56,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ExcludeSemantics(
                child: Material(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: const BorderRadiusDirectional.horizontal(start: Radius.circular(8))
                      .resolve(Directionality.of(context)),
                  child: InkWell(
                    key: const ValueKey('multiview-fold'),
                    onTap: onTap,
                    child: SizedBox(
                      width: 22,
                      height: 56,
                      child: Icon(
                        folded ? AppIcons.unfoldLeft : AppIcons.foldRight,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The round button that leaves the immersive and fullscreen modes: the same
/// place and look in both (c12).
class _ExitButton extends StatelessWidget {
  const new({required this.icon, required this.tooltip, required this.onTap, super.key});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: OnVideoColors.scrim,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(
          dimension: kMinInteractiveDimension,
          child: Icon(icon, size: 22, color: OnVideoColors.foreground),
        ),
      ),
    ),
  );
}
