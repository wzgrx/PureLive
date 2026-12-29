import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_net/live_net.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/bootstrap.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/logic/predictive_back.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_geometry.dart';
import 'package:pure_live/features/multiview/logic/multiview_translation_binding.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_observer.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/rooms/platform_texts.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';
import 'package:pure_live/shared/rooms/playback_lines.dart';
import 'package:pure_live/shared/rooms/room_navigation.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/room_text_resolver.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/tv_translation_dialog.dart';
import 'package:pure_live/tv/home/tv_multiview_canvas.dart';
import 'package:pure_live/tv/home/tv_multiview_dialogs.dart';
import 'package:pure_live/tv/room/tv_live_play_page.dart' show tvEngineConfig;
import 'package:pure_live/tv/settings/tv_settings_style.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/wallpaper/tv_wallpaper_layer.dart';
import 'package:pure_live/tv/widgets/tv_batch_room_picker.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// TV live multiview: the existing two-view default, up to four explicit cells,
/// one audible source, per-cell chat/quality/line/fit and native remote controls.
final class TvDualViewPane extends ConsumerStatefulWidget {
  /// Home removes this owner when leaving the destination.
  const new({super.key});

  /// The processors of this device.
  @visibleForTesting
  static int Function() processors = () => Platform.numberOfProcessors;

  /// The memory of this device in bytes (null when unknown).
  @visibleForTesting
  static int? Function() totalMemoryBytes = () => deviceMemoryBytes;

  @override
  ConsumerState<TvDualViewPane> createState() => _TvDualViewPaneState();
}

enum _Action { pick, link, play, retry, quality, line, view, record, zoom, enter, promote, clear }

String _layoutName(MultiviewLayout layout) => i18n(switch (layout) {
  MultiviewLayout.single => 'tv_multiview_layout_single',
  MultiviewLayout.dual => 'tv_multiview_layout_horizontal',
  MultiviewLayout.stacked => 'tv_multiview_layout_stacked',
  MultiviewLayout.quad => 'tv_multiview_layout_quad',
  MultiviewLayout.focus => 'tv_multiview_layout_focus',
  MultiviewLayout.vertical => 'tv_multiview_layout_vertical',
});

class _TvDualViewPaneState extends ConsumerState<TvDualViewPane> {
  late MultiviewController _controller;
  MultiviewTranslationCoordinator? _translationCoordinator;
  late Future<bool> _ready;
  late final Future<void> _wallpaperReady;
  late final AppLifecycleListener _lifecycle;
  final _pending = <Future<void>>{};
  final _cellKeys = <int, GlobalKey>{};
  final _focusNodes = <int, FocusNode>{};
  final _fullKey = GlobalKey<_FullState>();
  Route<void>? _fullRoute;
  bool _foreground = true;
  bool _preparing = true;
  bool _failed = false;
  bool _choosing = false;
  bool _menuOpen = false;
  int _inputEpoch = 0;
  CancelToken? _inputCancel;
  bool get _desktop =>
      const {TargetPlatform.windows, TargetPlatform.linux, TargetPlatform.macOS}.contains(defaultTargetPlatform);
  Route<dynamic>? get _presentationRoute => _fullRoute?.isActive == true ? _fullRoute : ModalRoute.of(context);
  bool get _visible => mounted && _foreground && liveRouteObserver.isPageVisible(_presentationRoute);
  MultiviewController _createController() {
    final store = ref.read(storeProvider);
    final sites = ref.read(sitesProvider);
    final danmaku = ref.read(danmakuProvider);
    final create = ref.read(playbackSessionFactoryProvider);
    final memoryBytes = TvDualViewPane.totalMemoryBytes();
    final maxCells = multiviewMaxCells(
      mobile: true,
      processors: TvDualViewPane.processors(),
      totalMemoryBytes: memoryBytes,
    );
    final savedLayout =
        MultiviewLayout.values.asNameMap()[store.settings.get(Settings.tvMultiviewLayout)] ?? MultiviewLayout.dual;
    final layout = savedLayout.clampedTo(maxCells);
    return MultiviewController(
      siteOf: sites.maybeOf,
      newSession: () => create(
        config: tvEngineConfig(
          store.settings,
          allowLiveRewind: false,
          allowStandaloneWindow: false,
          allowNativeSurfaceView: false,
          concurrentCells: maxCells,
          totalMemoryBytes: memoryBytes,
        ),
      ),
      danmakuFor: danmaku.connectionFor,
      danmakuSupports: danmaku.supports,
      store: store,
      emotes: ref.read(emoteLibraryProvider),
      interruptions: PlaybackInterruptionRegistry.instance,
      mayActInForeground: () => _visible,
      mayAutomaticallySwitch: () => _visible && (_presentationRoute?.isCurrent ?? true),
      mobile: true,
      maxCells: maxCells,
      initialLayout: layout,
      persistSession: false,
      cellOptionsKey: 'tv.multiview.cellOptions',
      allowAudioMix: false,
      preferLowQuality: true,
      toast: (message) => AppNavigator.toast(message),
    );
  }

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    _controller = _createController()..addListener(_syncTranslation);
    _translationCoordinator = MultiviewTranslationCoordinator(
      controller: _controller,
      host: ref.read(translationHostProvider),
    );
    _wallpaperReady = TvWallpaperVideo.hold();
    _ready = _prepare(_controller);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _foreground = state == AppLifecycleState.resumed;
        _policyChanged();
        if (!_foreground) {
          for (var i = 0; i < _controller.cells.length; i++) {
            unawaited(_perform(_controller.remove(i)));
          }
        }
      },
    );
    liveRouteObserver.topPage.addListener(_policyChanged);
    liveRouteObserver.openPopups.addListener(_policyChanged);
  }

  Future<bool> _prepare(MultiviewController owner) async {
    try {
      await Future.wait<void>([_wallpaperReady, owner.start()]);
      if (!mounted || !identical(owner, _controller)) return false;
      setState(() {
        _preparing = false;
        _failed = false;
      });
      return true;
    } on Object {
      if (mounted && identical(owner, _controller)) {
        setState(() {
          _preparing = false;
          _failed = true;
        });
      }
      return false;
    }
  }

  void _syncTranslation() {
    if (mounted) _translationCoordinator?.sync();
  }

  void _policyChanged() => _controller.reevaluateForegroundPolicy();
  Future<void> _perform(Future<void> operation) async {
    _pending.add(operation);
    try {
      await operation;
    } on Object {
      if (mounted) AppNavigator.toast(i18n('tv_multiview_pick_failed'));
    } finally {
      _pending.remove(operation);
    }
  }

  Future<void> _retryInitialization() async {
    if (_preparing) return;
    setState(() => _preparing = true);
    _translationCoordinator?.dispose();
    _translationCoordinator = null;
    final previous = _controller
      ..removeListener(_syncTranslation)
      ..dispose();
    await previous.retirement;
    if (!mounted) return;
    setState(() {
      _controller = _createController()..addListener(_syncTranslation);
      _translationCoordinator = MultiviewTranslationCoordinator(
        controller: _controller,
        host: ref.read(translationHostProvider),
      );
    });
    _ready = _prepare(_controller);
    await _ready;
  }

  Future<void> _choose(BuildContext from, int index) async {
    if (_choosing || !_visible || index < 0 || index >= _controller.cells.length) return;
    _choosing = true;
    final owner = _controller;
    final cell = owner.cells[index];
    try {
      if (!await _ready || !mounted || !from.mounted || !_visible) return;
      final queue = await ref.read(storeProvider).savedRoomQueue.all();
      if (!mounted || !from.mounted || !_visible) return;
      final picked = await pickTvStoredRoom(
        from,
        sourceRooms: queue,
        initialSource: queue.isEmpty ? PickerSource.follows : PickerSource.source,
      );
      if (!mounted ||
          !from.mounted ||
          !_visible ||
          picked == null ||
          !identical(owner, _controller) ||
          !owner.cells.contains(cell)) {
        return;
      }
      final target = owner.cells.indexOf(cell);
      await owner.setAudioFocus(target);
      await _perform(owner.assign(target, picked));
    } finally {
      _choosing = false;
    }
  }

  Future<void> _link(BuildContext from, int index) async {
    if (_choosing || !_visible || index < 0 || index >= _controller.cells.length) return;
    _choosing = true;
    final cell = _controller.cells[index];
    final epoch = ++_inputEpoch;
    try {
      final text = await showTvInput(from, title: i18n('room_related_link'), maxLength: 4096);
      if (!mounted || !from.mounted || text == null || !_visible) return;
      final cancel = _inputCancel = CancelToken();
      final services = ref.read(appServicesProvider);
      final sites = ref.read(sitesProvider);
      final room = await resolveRoomReferenceText(
        text,
        links: LinkParser(sites, services.http),
        sites: sites,
        follows: services.store.follows,
        cancel: cancel,
      ).timeout(const Duration(seconds: 12));
      if (!mounted ||
          !from.mounted ||
          !_visible ||
          cancel.isCancelled ||
          epoch != _inputEpoch ||
          !_controller.cells.contains(cell)) {
        return;
      }
      if (room == null) {
        AppNavigator.toast(i18n('room_queue_link_invalid'));
        return;
      }
      final yes = await showTvConfirm(
        from,
        title: i18n('multiview_title'),
        message: '${room.displayNick(platformName(room.platform))} · ${platformName(room.platform)}',
        confirmLabel: i18n('confirm'),
      );
      if (yes && mounted && _visible && epoch == _inputEpoch && _controller.cells.contains(cell)) {
        await _perform(_controller.assign(_controller.cells.indexOf(cell), room));
      }
    } on Object {
      if (mounted && epoch == _inputEpoch) AppNavigator.toast(i18n('room_queue_link_invalid'));
    } finally {
      _inputCancel?.cancel();
      _inputCancel = null;
      _choosing = false;
    }
  }

  Future<void> _overlay(BuildContext from) async {
    final owner = _controller;
    if (!await _ready || !mounted || !from.mounted || !_visible || !identical(owner, _controller)) return;
    await showTvMultiviewOverlayControls(
      from,
      owner,
      onPick: (index) async {
        if (!mounted || !from.mounted || !_visible || !identical(owner, _controller)) return;
        if (index < 0 || index >= owner.cells.length) return;
        await _choose(from, index);
      },
    );
  }

  Future<void> _layout(BuildContext from) async {
    final value = await showTvChoice<String>(
      from,
      title: i18n('tv_multiview_layout'),
      current: _controller.overlayConfig.enabled ? 'overlay' : _controller.layout.name,
      options: [
        for (final layout in MultiviewLayout.values)
          if (layout.capacity <= _controller.maxCells) TvChoice(value: layout.name, label: _layoutName(layout)),
        TvChoice(value: 'overlay', label: i18n('multiview_overlay')),
      ],
    );
    if (!mounted || !from.mounted || value == null || !_visible) return;
    if (value == 'overlay') {
      await _overlay(from);
      return;
    }
    final layout = MultiviewLayout.values.asNameMap()[value];
    if (layout == null) return;
    await _perform(_controller.setLayout(layout));
    await ref.read(storeProvider).settings.set(Settings.tvMultiviewLayout, layout.name);
  }

  Future<void> _chat(BuildContext from) async {
    final current = !_controller.danmakuEnabled ? 'off' : _controller.danmakuScope.name;
    final value = await showTvChoice<String>(
      from,
      title: i18n('multiview_danmaku_scope'),
      current: current,
      options: [
        TvChoice(value: 'off', label: i18n('disabled')),
        TvChoice(value: 'selected', label: i18n('multiview_danmaku_selected')),
        TvChoice(value: 'all', label: i18n('multiview_danmaku_all')),
      ],
    );
    if (!mounted || !from.mounted || value == null || !_visible) return;
    if (value == 'off') {
      _controller.setDanmakuEnabled(enabled: false);
    } else {
      _controller
        ..setDanmakuScope(value == 'all' ? MultiviewDanmakuScope.all : MultiviewDanmakuScope.selected)
        ..setDanmakuEnabled(enabled: true);
    }
  }

  Future<void> _actions(BuildContext from, int index) async {
    if (_menuOpen || !_visible || index < 0 || index >= _controller.cells.length) return;
    final owner = _controller;
    unawaited(owner.setAudioFocus(index));
    final cell = owner.cells[index];
    _focusNodes[cell.id]?.requestFocus();
    final room = cell.room;
    if (room == null) {
      await _choose(from, index);
      return;
    }
    _menuOpen = true;
    final _Action? action;
    try {
      final paused = cell.playback.status == PlaybackStatus.paused || cell.playback.status == PlaybackStatus.stopped;
      action = await showTvMultiviewCellActions<_Action>(
        from,
        title: room.displayNick(platformName(room.platform)),
        items: [
          TvMultiviewActionItem(value: _Action.pick, label: i18n('multiview_change_room'), icon: AppIcons.changeRoom),
          TvMultiviewActionItem(value: _Action.link, label: i18n('tv_multiview_pick_link'), icon: TvIcons.menuLink),
          TvMultiviewActionItem(
            value: _Action.play,
            label: i18n(paused ? 'multiview_play' : 'multiview_pause'),
            icon: paused ? AppIcons.play : AppIcons.pause,
          ),
          TvMultiviewActionItem(value: _Action.retry, label: i18n('multiview_refresh'), icon: AppIcons.refresh),
          if (cell.qualities.isNotEmpty && !cell.switching)
            TvMultiviewActionItem(value: _Action.quality, label: i18n('select_quality'), icon: TvIcons.quality),
          if ((cell.session?.plan?.sources.length ?? 0) > 0)
            TvMultiviewActionItem(value: _Action.line, label: i18n('select_play_line'), icon: AppIcons.switchLine),
          TvMultiviewActionItem(value: _Action.view, label: i18n('multiview_cell_options'), icon: TvIcons.wallpaperFit),
          if (ref.read(recordingProvider)?.available ?? false)
            TvMultiviewActionItem(value: _Action.record, label: i18n('tv_multiview_record'), icon: TvIcons.replay),
          TvMultiviewActionItem(value: _Action.zoom, label: i18n('tv_multiview_zoom'), icon: TvIcons.focusZoom),
          TvMultiviewActionItem(value: _Action.enter, label: i18n('multiview_enter_room'), icon: TvIcons.modeLive),
          if (owner.overlayConfig.enabled || owner.layout == MultiviewLayout.focus)
            TvMultiviewActionItem(
              value: _Action.promote,
              label: i18n(owner.overlayConfig.enabled ? 'multiview_overlay_promote' : 'tv_multiview_promote'),
              icon: AppIcons.layoutFocus,
            ),
          TvMultiviewActionItem(
            value: _Action.clear,
            label: i18n('tv_multiview_clear'),
            icon: TvIcons.delete,
            danger: true,
          ),
        ],
      );
    } finally {
      _menuOpen = false;
    }
    if (!mounted ||
        !from.mounted ||
        action == null ||
        !_visible ||
        !identical(owner, _controller) ||
        !owner.cells.contains(cell)) {
      return;
    }
    final at = owner.cells.indexOf(cell);
    switch (action) {
      case _Action.pick:
        await _choose(from, at);
      case _Action.link:
        await _link(from, at);
      case _Action.play:
        await _perform(owner.togglePlay(at));
      case _Action.retry:
        await _perform(owner.retry(at, reload: true));
      case _Action.quality:
        final qualities = cell.qualities;
        final selected = await showTvChoice<int>(
          from,
          title: i18n('select_quality'),
          current: cell.qualityIndex,
          options: [for (final (i, q) in qualities.indexed) TvChoice(value: i, label: platformQualityLabel(q))],
        );
        if (mounted && _visible && selected != null && owner.cells.contains(cell)) {
          await _perform(owner.selectQuality(owner.cells.indexOf(cell), selected));
        }
      case _Action.line:
        final plan = cell.session?.plan;
        final details = ref.read(storeProvider).settings.get(Settings.playbackLineDetails);
        final selected = await showTvChoice<int>(
          from,
          title: i18n('select_play_line'),
          current: cell.playback.lineIndex,
          options: [
            for (final (i, source) in (plan?.sources ?? const <PlaybackSource>[]).indexed)
              TvChoice(
                value: i,
                label: playbackLineName(i, line: details && source is LineSource ? source.line : null),
                description: details && source is LineSource ? playbackLineOrigin(source.line) : null,
              ),
          ],
        );
        if (mounted && _visible && selected != null && owner.cells.contains(cell)) {
          await _perform(owner.selectLine(owner.cells.indexOf(cell), selected));
        }
      case _Action.view:
        await showTvMultiviewCellOptions(from, owner, at, onOpenOverlay: () => _overlay(from));
      case _Action.record:
        await showTvMultiviewRecordDialog(from, room: () => cell.room ?? room);
      case _Action.zoom:
        if (_fullRoute?.isActive == true) {
          _fullKey.currentState?.zoom(cell.id);
        } else {
          await _fullscreen(from, zoomedId: cell.id);
        }
      case _Action.enter:
        if (AppNavigator.foregroundRoomOpen case final open?) {
          await open(cell.room ?? room);
        } else {
          final lease = await PlaybackInterruptionRegistry.instance.acquire();
          try {
            await navigateRoomWithRetirement(cell.room ?? room).retired;
          } finally {
            await lease.release(resume: _visible);
          }
        }
      case _Action.promote:
        await _perform(owner.overlayConfig.enabled ? owner.setOverlayMain(at) : owner.promote(at));
      case _Action.clear:
        await _perform(owner.remove(at));
    }
  }

  Future<void> _fullscreen(BuildContext from, {int? zoomedId}) async {
    if (_fullRoute != null || !_visible || !await _ready || !mounted || !from.mounted) return;
    final navigator = Navigator.of(from);
    final retired = Completer<void>();
    final palette = TvTheme.of(from);
    final previousFull = DesktopWindow.fullScreen.value;
    final route = MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'tv-multiview-fullscreen'),
      builder: (_) => TvTheme(
        palette: palette,
        child: TvSettingsStyle(
          child: _FullView(
            key: _fullKey,
            host: this,
            zoomedId: zoomedId,
            onDisposed: () {
              if (!retired.isCompleted) retired.complete();
            },
          ),
        ),
      ),
    );
    setState(() => _fullRoute = route);
    // Detach the pane's surfaces before attaching them to another route.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !navigator.mounted) {
      if (mounted) setState(() => _fullRoute = null);
      return;
    }
    if (_desktop) await DesktopWindow.setFullScreen(on: true);
    try {
      await navigator.push(route);
      await retired.future;
    } finally {
      if (mounted) {
        if (_desktop && liveRouteObserver.isPageVisible(ModalRoute.of(context))) {
          await DesktopWindow.setFullScreen(on: previousFull);
        }
        if (mounted) {
          setState(() => _fullRoute = null);
          _controller.setOffscreen(const {});
          _policyChanged();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _fullRoute != null || !_visible) return;
            final cells = _controller.cells;
            if (cells.isNotEmpty) {
              _focusNodes[cells[_controller.audioIndex.clamp(0, cells.length - 1)].id]?.requestFocus();
            }
          });
        }
      }
    }
  }

  @override
  void dispose() {
    _inputEpoch++;
    _inputCancel?.cancel();
    _inputCancel = null;
    _lifecycle.dispose();
    liveRouteObserver.topPage.removeListener(_policyChanged);
    liveRouteObserver.openPopups.removeListener(_policyChanged);
    _translationCoordinator?.dispose();
    _translationCoordinator = null;
    _controller
      ..removeListener(_syncTranslation)
      ..dispose();
    final pending = [..._pending];
    _pending.clear();
    final cleanup = Future.wait<void>([...pending, _controller.retirement, _wallpaperReady]).then((_) {});
    unawaited(TvWallpaperVideo.releaseAfter(cleanup));
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    _focusNodes.clear();
    _cellKeys.clear();
    super.dispose();
  }

  Widget _toolbar(BuildContext from, TvScale scale) => Wrap(
    spacing: scale.px(8),
    runSpacing: scale.px(8),
    children: [
      TvButton(
        key: const ValueKey('tv-multiview-layout'),
        small: true,
        label: i18n('tv_multiview_layout'),
        onTap: () => unawaited(_layout(from)),
      ),
      TvButton(
        key: const ValueKey('tv-multiview-overlay'),
        small: true,
        label: i18n('multiview_overlay'),
        onTap: () => unawaited(_overlay(from)),
      ),
      TvButton(
        key: const ValueKey('tv-multiview-chat'),
        small: true,
        label: i18n('danmaku'),
        onTap: () => unawaited(_chat(from)),
      ),
      TvButton(
        key: const ValueKey('tv-multiview-translate'),
        small: true,
        label: '实时翻译',
        onTap: () => unawaited(showTvTranslationMenuDialog(from)),
      ),
      TvButton(
        key: const ValueKey('tv-multiview-full'),
        small: true,
        label: i18n('multiview_fullscreen'),
        onTap: () => unawaited(_fullscreen(from)),
      ),
      Semantics(
        button: true,
        label: i18n('tv_multiview_help'),
        child: TvButton(small: true, label: '?', onTap: () => unawaited(showTvMultiviewHelpDialog(from))),
      ),
      if (_failed)
        TvButton(
          key: const ValueKey('tv-multiview-retry-init'),
          small: true,
          label: i18n('retry'),
          onTap: () => unawaited(_retryInitialization()),
        ),
    ],
  );
  @override
  Widget build(BuildContext context) => TvSettingsStyle(
    child: Builder(
      builder: (from) {
        final scale = TvScale.of(from);
        final palette = TvTheme.of(from);
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    i18n('multiview_title'),
                    style: scale.font(TvTextSize.heading, weight: FontWeight.w600, color: palette.text),
                  ),
                  SizedBox(width: scale.px(16)),
                  Expanded(child: _toolbar(from, scale)),
                ],
              ),
              if (_failed)
                Padding(
                  padding: EdgeInsets.only(top: scale.px(6)),
                  child: Text(
                    i18n('tv_multiview_init_failed'),
                    style: scale.font(TvTextSize.small, color: palette.danger),
                  ),
                ),
              if (_preparing)
                Padding(
                  padding: EdgeInsets.only(top: scale.px(6)),
                  child: const LinearProgressIndicator(),
                ),
              SizedBox(height: scale.px(10)),
              Expanded(
                child: _fullRoute != null
                    ? const SizedBox.shrink()
                    : TvMultiviewCanvas(
                        controller: _controller,
                        cellKeys: _cellKeys,
                        focusNodes: _focusNodes,
                        onOpen: (context, index) => unawaited(_actions(context, index)),
                      ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _FullView extends StatefulWidget {
  const new({required this.host, required this.onDisposed, this.zoomedId, super.key});
  final _TvDualViewPaneState host;
  final int? zoomedId;
  final VoidCallback onDisposed;
  @override
  State<_FullView> createState() => _FullState();
}

class _FullState extends State<_FullView> {
  int? _zoomed;
  bool _controls = true;
  Timer? _hide;
  @override
  void initState() {
    super.initState();
    _zoomed = widget.zoomedId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cells = widget.host._controller.cells;
      final selected = _zoomed == null ? widget.host._controller.audioIndex : cells.indexWhere((c) => c.id == _zoomed);
      if (selected >= 0 && selected < cells.length) widget.host._focusNodes[cells[selected].id]?.requestFocus();
    });
    _arm();
  }

  void _arm() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _controls = false);
    });
  }

  void zoom(int? id) {
    setState(() {
      _zoomed = id;
      _controls = true;
    });
    _arm();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _hide = null;
    widget.onDisposed();
    super.dispose();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final backResult = RoomBackChannel.instance.handleKeyBack(event, () {
      if (_zoomed != null) {
        zoom(null);
      } else {
        Navigator.of(context).pop();
      }
    });
    if (backResult == KeyEventResult.handled) return backResult;
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (!_controls) {
      setState(() => _controls = true);
    }
    _arm();
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (_zoomed != null && !widget.host._controller.cells.any((cell) => cell.id == _zoomed)) _zoomed = null;
    return PopScope(
      canPop: _zoomed == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _zoomed != null) zoom(null);
      },
      child: Focus(
        onKeyEvent: _key,
        child: Scaffold(
          key: const ValueKey('tv-multiview-fullscreen'),
          backgroundColor: OnVideoColors.ground,
          body: Column(
            children: [
              if (_controls)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    TvScale.of(context).px(TvOverscan.horizontal),
                    TvScale.of(context).px(TvOverscan.vertical),
                    TvScale.of(context).px(TvOverscan.horizontal),
                    TvScale.of(context).px(8),
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Wrap(
                      spacing: TvScale.of(context).px(8),
                      runSpacing: TvScale.of(context).px(8),
                      children: [
                        TvButton(
                          label: i18n(_zoomed == null ? 'back' : 'tv_multiview_unzoom'),
                          small: true,
                          onTap: () {
                            if (_zoomed != null) {
                              zoom(null);
                            } else {
                              Navigator.of(context).pop();
                            }
                          },
                        ),
                        TvButton(
                          label: i18n('tv_multiview_layout'),
                          small: true,
                          onTap: () => unawaited(widget.host._layout(context)),
                        ),
                        TvButton(
                          key: const ValueKey('tv-multiview-overlay-full'),
                          label: i18n('multiview_overlay'),
                          small: true,
                          onTap: () => unawaited(widget.host._overlay(context)),
                        ),
                        TvButton(
                          label: i18n('danmaku'),
                          small: true,
                          onTap: () => unawaited(widget.host._chat(context)),
                        ),
                        TvButton(
                          key: const ValueKey('tv-multiview-translate-full'),
                          label: '实时翻译',
                          small: true,
                          onTap: () => unawaited(showTvTranslationMenuDialog(context)),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: TvMultiviewCanvas(
                  controller: widget.host._controller,
                  cellKeys: widget.host._cellKeys,
                  focusNodes: widget.host._focusNodes,
                  zoomedId: _zoomed,
                  full: true,
                  onOpen: (from, index) {
                    setState(() => _controls = true);
                    _arm();
                    unawaited(widget.host._actions(from, index));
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
