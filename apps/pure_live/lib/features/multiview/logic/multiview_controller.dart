import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';
import 'package:pure_live/features/multiview/logic/multiview_session.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/platform/system_access.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/danmaku/gift_flights.dart';
import 'package:pure_live/shared/rooms/auto_room_switch.dart';
import 'package:pure_live/shared/rooms/platform_texts.dart';
import 'package:pure_live/shared/rooms/play_quality.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';
import 'package:pure_live/shared/rooms/playback_preferences.dart';
import 'package:pure_live/shared/rooms/room_gain.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/watch_history/watch_journal_recorder.dart';

part 'multiview_chat.dart';
part 'multiview_overlay_controller.dart';

/// The arrangements of the multi-view grid (3.x `MultiviewLayout`).
enum MultiviewLayout {
  /// One view.
  single,

  /// Two side by side.
  dual,

  /// Two pictures explicitly stacked, independent of screen orientation.
  stacked,

  /// Two by two.
  quad,

  /// One large view and a column of small ones (grows on desktop).
  focus,

  /// Four equal pictures from top to bottom, including on a landscape window.
  vertical;

  /// Cells the layout starts with.
  int get capacity => switch (this) {
    MultiviewLayout.single => 1,
    MultiviewLayout.dual || MultiviewLayout.stacked => 2,
    MultiviewLayout.quad || MultiviewLayout.focus || MultiviewLayout.vertical => 4,
  };

  /// Columns of the plain grid.
  int get columns =>
      this == MultiviewLayout.single || this == MultiviewLayout.vertical || this == MultiviewLayout.stacked ? 1 : 2;

  /// Rows of the plain grid.
  int get rows => switch (this) {
    MultiviewLayout.vertical => 4,
    MultiviewLayout.quad || MultiviewLayout.focus || MultiviewLayout.stacked => 2,
    _ => 1,
  };

  /// Returns this layout when it fits [maxCells], else the largest fitting fallback.
  MultiviewLayout clampedTo(int maxCells) {
    if (capacity <= maxCells) return this;
    if (MultiviewLayout.dual.capacity <= maxCells) return MultiviewLayout.dual;
    return MultiviewLayout.single;
  }
}

/// Which independently owned cells receive visible flying messages.
enum MultiviewDanmakuScope {
  /// Preserve the existing selected-cell behavior.
  selected,

  /// Every enabled, playing cell keeps its own connection and filter.
  all,
}

/// Where a cell is (3.x `MultiviewCellStatus`; the playing state itself is
/// the session's [PlaybackState]).
enum CellStage {
  /// No room.
  empty,

  /// Fetching the room, its qualities and its stream.
  resolving,

  /// A stream is open in the cell's session.
  playing,

  /// The platform says the room is not on air.
  offline,

  /// The room or its stream could not be resolved; [MultiviewCell.failure].
  failed,
}

/// The platform of a picked room has no adapter (retired).
final class UnsupportedPlatform implements Exception {
  /// Creates the failure.
  const new(this.platform);

  /// The platform id.
  final String platform;

  @override
  String toString() => 'UnsupportedPlatform($platform)';
}

/// One cell of the grid. The controller changes it; the page reads it.
final class MultiviewCell {
  new _(this.id);

  /// A stable identity of the cell (its video keeps its state when the cell
  /// moves between the large slot and the column).
  final int id;

  LiveRoom? _room;
  CellStage _stage = CellStage.empty;
  Object? _failure;
  LiveSite? _site;
  PlaybackSession? _session;
  WatchJournalRecorder? _watchJournal;
  PlaybackPreferenceCapture? _preferenceCapture;
  String? _journalRoomKey;
  List<LivePlayQuality> _qualities = const [];
  int _qualityIndex = 0;
  bool _switching = false;
  bool _danmakuEnabled = true;
  int? _fitIndex;

  /// Null follows the global fit; explicit choices affect only this cell.
  int? get fitIndex => _fitIndex;
  late final _CellDanmaku _chat;

  /// This cell's independent flying-message opt-in.
  bool get danmakuEnabled => _danmakuEnabled;
  bool _interruptionNeedsReload = false;
  LivePlayQuality? _requestedQuality;
  double _volume = 1;
  int _epoch = 0;
  final Map<String, int> _roomInfoVersions = {};

  /// Counts the streams handed to the session (see the live room's).
  int _opens = 0;
  LiveQualityDiscoveryScope? _scope;
  late final AutoRoomSwitch _autoSwitch;
  StreamSubscription<PlaybackState>? _autoPlayback;

  void _cancelAutoPlayback() {
    unawaited(_autoPlayback?.cancel());
    _autoPlayback = null;
  }

  /// The room (the fetched detail once known).
  LiveRoom? get room => _room;

  /// Where the cell is.
  CellStage get stage => _stage;

  /// Why [stage] is [CellStage.failed].
  Object? get failure => _failure;

  /// The player; null until the cell first plays.
  PlaybackSession? get session => _session;

  /// The platform's qualities, best first.
  List<LivePlayQuality> get qualities => _qualities;

  /// The quality that plays.
  int get qualityIndex => _qualityIndex;

  /// A quality switch is resolving (the old stream keeps playing).
  bool get switching => _switching;

  /// The room's volume (the one the live room uses too), 0 to 1.
  double get volume => _volume;

  /// Whether picking a room may replace this cell without stopping a
  /// stream (3.x `isMultiviewCellAssignable`).
  bool get assignable => switch (_stage) {
    CellStage.empty || CellStage.offline || CellStage.failed => true,
    CellStage.resolving || CellStage.playing => false,
  };

  /// A stream is open.
  bool get playing => _stage == CellStage.playing;

  /// The session's state, idle when there is none.
  PlaybackState get playback => _session?.state ?? const PlaybackState();

  bool _offscreen = false;

  /// Scrolled out of sight (a small cell of the focus layout): the video is
  /// not decoded (sound only) until it is on screen again.
  bool get offscreen => _offscreen;
}

/// The multi-view logic (3.x `MultiviewController` without GetX): one
/// [PlaybackSession] per cell, one audible cell, the danmaku of the selected
/// cell, per-cell qualities and lines, and the last arrangement.
///
/// Everything it needs is passed in, so tests drive it with fakes.
class MultiviewController extends ChangeNotifier {
  /// Creates the controller; call [start].
  new({
    required this.siteOf,
    required this.newSession,
    required this.danmakuFor,
    required this.danmakuSupports,
    required this.store,
    this.mobile = false,
    this.persistSession = true,
    this.cellOptionsKey,
    this.allowAudioMix = true,
    this.preferLowQuality = false,
    MultiviewLayout initialLayout = MultiviewLayout.quad,
    int? maxCells,
    this.toast,
    this.danmakuStartTimeout = const Duration(seconds: 30),
    this.emotes,
    PlaybackInterruptionRegistry? interruptions,
    this.mayActInForeground,
    this.mayAutomaticallySwitch,
    DateTime Function()? now,
  }) : maxCells = maxCells ?? (mobile ? MultiviewLayout.focus.capacity : desktopMaxCells),
       _layout = initialLayout.clampedTo(maxCells ?? (mobile ? MultiviewLayout.focus.capacity : desktopMaxCells)),
       _now = now ?? DateTime.now {
    if (this.maxCells < 1 || this.maxCells > desktopMaxCells) {
      throw ArgumentError.value(this.maxCells, 'maxCells', 'must fit the decoder cap');
    }
    _mixAudio = allowAudioMix && store.settings.get(Settings.multiviewMixAudio);
    _filter = DanmakuMessageFilter(clock: _now);
    _cells.addAll([for (var i = 0; i < _layout.capacity; i++) _newCell()]);
    _unregisterInterruption = interruptions?.register(resource: this, owner: this, suspend: suspendPlayback);
  }

  /// Route/lifecycle authorization for automatic switches and interruption
  /// restorations. Existing manual/background audio behavior remains separate.
  final bool Function()? mayActInForeground;

  /// Automatic room replacement additionally waits for popup editors to close.
  final bool Function()? mayAutomaticallySwitch;
  final Set<MultiviewCell> _restoringMediaCells = {};

  /// Cancels fresh restoration work when its original foreground owner is lost.
  void reevaluateForegroundPolicy() {
    if (_disposed) return;
    final allowed = mayActInForeground?.call() ?? true;
    final maySwitch = mayAutomaticallySwitch?.call() ?? true;
    if (!allowed && _restoringMediaCells.isNotEmpty) {
      final cells = _restoringMediaCells.toList();
      _restoringMediaCells.clear();
      for (final cell in cells) {
        cell
          .._epoch += 1
          .._opens += 1
          .._interruptionNeedsReload = true
          .._stage = cell._session == null ? CellStage.failed : CellStage.playing;
        cell._scope?.cancel();
        cell._scope = null;
        cell._watchJournal?.end(WatchStopReason.interrupted);
        if (cell._session case final session?) unawaited(session.stop());
      }
      _notify();
    }
    for (final cell in _cells) {
      cell._autoSwitch.suspend(value: _interrupted || _overlay.isHidden(cell) || !allowed || !maySwitch);
    }
    unawaited(_syncDanmaku());
    unawaited(_overlay.reconcile());
  }

  void Function()? _unregisterInterruption;
  bool _interrupted = false;
  _MultiviewInterruption? _interruptionSnapshot;
  final Set<MultiviewCell> _deferredAssignments = {};
  final Map<MultiviewCell, double> _interruptionVolumes = {};

  /// Every cell, including a resolver without a native session, is fenced.
  bool get interruptionHeld => _interrupted;

  /// The bundled emoticon lists, for "屏蔽只有表情的弹幕" and "屏蔽超长弹幕"
  /// (D02.2 c3, as the room); null knows only the codes a message names and
  /// Unicode emoji.
  final EmoteLibrary? emotes;

  /// Most decoders at once on desktop (3.x); phones stay at four.
  static const int desktopMaxCells = 9;

  /// The meta key of the last arrangement (also in full backups).
  static const String sessionKey = multiviewSessionKey;

  /// The adapter of a platform; null for a retired one.
  final LiveSite? Function(String platform) siteOf;

  /// Makes a player for a cell.
  final PlaybackSession Function() newSession;

  /// A new danmaku connection of a platform.
  final DanmakuConnection Function(String platform) danmakuFor;

  /// Whether a platform has danmaku.
  final bool Function(String platform) danmakuSupports;

  /// Settings, follows, block lists and the last arrangement.
  final LiveStore store;

  /// A phone (four cells at most; the default volume of phones).
  final bool mobile;

  /// Whether this view restores or writes the ordinary desktop/phone layout.
  final bool persistSession;

  /// Optional geometry/options persistence without saving TV rooms or focus.
  final String? cellOptionsKey;

  bool _fillAvailable = false;

  /// Explicitly lets wall cells occupy their full available area.
  bool get fillAvailable => _fillAvailable;

  /// Changes only layout geometry; source scaling remains a per-cell choice.
  void setFillAvailable({required bool enabled}) {
    if (_disposed || _fillAvailable == enabled) return;
    _fillAvailable = enabled;
    _notify();
    unawaited(_save());
  }

  /// Whether the owner's audio policy permits concurrent audible cells.
  final bool allowAudioMix;

  Future<void>? _retirement;

  /// Completion of all decoder retirement requested by [dispose].
  Future<void> get retirement => _retirement ?? Future<void>.value();

  /// Most cells the focus layout may grow to.
  final int maxCells;

  /// Resource-conscious TV starts; explicit per-cell choices remain preferred.
  final bool preferLowQuality;

  /// Shows a short message.
  final void Function(String message)? toast;

  /// How long the first danmaku attempt may take (as the live room).
  final Duration danmakuStartTimeout;

  final DateTime Function() _now;
  late DanmakuMessageFilter _filter;
  final List<MultiviewCell> _cells = [];
  late final _overlay = _MultiviewOverlayOwner(this);

  /// Independent requested overlay geometry, disabled for every legacy session.
  MultiviewOverlayConfig get overlayConfig => _overlay.config;

  /// Effective geometry/bindings only; a renderer never creates a player.
  MultiviewOverlayProjection? get overlayProjection => _overlay.projection;

  /// Invalidates a visibility report even when its empty set stayed identical.
  int get presentationRevision => _overlay.revision;

  /// Software admission, retaining the owner's existing phone/TV/desktop cap.
  int get maxOverlayAux => _overlay.maxAux;

  /// A visible cell may receive input; parked cells never steal a picker/audio.
  bool isCellPresented(int index) => index >= 0 && index < _cells.length && !_overlay.isHidden(_cells[index]);

  /// Commits requested appearance and only reconciles changed visibility.
  Future<void> setOverlayConfig(MultiviewOverlayConfig config) => _overlay.setConfig(config);

  /// Geometry-only layout opt-in; it never calls the old shrinking setLayout.
  Future<void> setOverlayEnabled({required bool enabled}) async {
    var next = _overlay.config.copyWith(enabled: enabled);
    if (enabled && !_overlay.initialized) {
      final main = selectedIndex;
      final before = next.mainIndex;
      next = next.copyWith(
        mainIndex: main,
        slots: [
          for (final slot in next.slots)
            if (slot.cellIndex == main) slot.copyWith(cellIndex: before) else slot,
        ],
      );
    }
    await _overlay.setConfig(next);
  }

  /// Swaps visual roles while retaining stream, decoder, quality and manual fit.
  Future<void> setOverlayMain(int index) => _overlay.setMain(index);

  /// Reducing count parks extra cells and preserves their rooms/player objects.
  Future<void> setOverlayAuxCount(int count) => _overlay.setCount(count);

  /// Occupied anchors swap atomically rather than completely covering a peer.
  Future<void> setOverlayAnchor(int slot, MultiviewOverlayAnchor anchor) => _overlay.setAnchor(slot, anchor);

  final AutoRoomSwitchGroup _autoGroup = AutoRoomSwitchGroup();
  Timer? _autoRefresh;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  final StreamController<LiveMessage> _flying = StreamController.broadcast(sync: true);
  final StreamController<LiveRetraction> _retractions = StreamController.broadcast(sync: true);

  int _nextCellId = 0;
  MultiviewLayout _layout;
  int _focused = 0;
  int _audio = 0;
  bool _allMuted = false;
  bool _mixAudio = false;
  bool _smallCellsLowQuality = false;
  bool _danmakuEnabled = false;
  MultiviewDanmakuScope _danmakuScope = MultiviewDanmakuScope.selected;
  bool _started = false;
  Future<void>? _startFuture;
  bool _disposed = false;
  bool _restoring = false;
  List<LiveRoom?> _savedRooms = const [];

  /// Active stream subscriptions retained by this controller.
  @visibleForTesting
  int get activeSubscriptionCount => _subscriptions.length + _refusals.length;

  /// Whether the periodic automatic-refresh timer is currently active.
  @visibleForTesting
  bool get hasAutoRefreshTimer => _autoRefresh?.isActive ?? false;

  /// The cookie refusals heard, one per platform however many cells show
  /// it (B-7, E06.2 c4).
  final Map<String, StreamSubscription<void>> _refusals = {};

  MultiviewCell _newCell() {
    final cell = MultiviewCell._(_nextCellId++);
    cell._chat = _CellDanmaku(this, cell);
    cell._autoSwitch = AutoRoomSwitch(
      store: store,
      onRefresh: () async {
        final index = _cells.indexOf(cell);
        final room = cell.room;
        if (index >= 0 && room != null) await assign(index, room, automatic: true);
      },
      siteOf: siteOf,
      group: _autoGroup,
      maySwitch: () =>
          !_disposed &&
          !_interrupted &&
          _cells.contains(cell) &&
          !_overlay.isHidden(cell) &&
          (mayActInForeground?.call() ?? true) &&
          (mayAutomaticallySwitch?.call() ?? true),
      onSwitch: (next) {
        final index = _cells.indexOf(cell);
        if (index >= 0) unawaited(assign(index, next, automatic: true));
      },
      onExhausted: () => toast?.call(i18n('auto_room_switch_stopped')),
    );
    return cell;
  }

  void _syncAutoSwitch(MultiviewCell cell) {
    final room = cell.room;
    if (_disposed || room == null) return;
    cell._autoSwitch.update(
      room: room,
      playback: cell.playback,
      resolving: cell.stage == CellStage.resolving || cell.switching,
      unavailable: cell.stage == CellStage.failed && !room.isLiveStatusPending,
      replay: cell.playing && room.effectiveLiveStatus == LiveStatus.carousel,
    );
  }

  Future<void> _refreshAutoRoom(MultiviewCell cell) async {
    final room = cell.room;
    final site = cell._site;
    final epoch = cell._epoch;
    if (!store.settings.get(Settings.autoSwitchLiveFollows) || room == null || site == null || !cell.playing) return;
    if (!cell.playback.isActive || cell.playback.onDemand) return;
    try {
      final detail =
          await (site is LiveSiteSelectedRoomResolver
                  ? (site as LiveSiteSelectedRoomResolver).getSelectedRoomDetail(room, refresh: true)
                  : site.getRoomDetail(roomId: room.roomId))
              .timeout(const Duration(seconds: 10));
      if (!_current(cell, epoch) || !store.settings.get(Settings.autoSwitchLiveFollows)) return;
      if (detail.isExplicitlyOfflineNow) {
        cell._room = room.mergeFrom(detail);
        _notify();
      }
    } on Object {
      // Failed status checks are not evidence that a broadcast ended.
    }
  }

  /// The cells, in grid order.
  List<MultiviewCell> get cells => List.unmodifiable(_cells);

  /// The arrangement.
  MultiviewLayout get layout => _layout;

  /// The large cell of the focus layout.
  int get focusedIndex => _focused;

  /// The selected audio cell, used alone unless [mixAudio] is enabled.
  int get audioIndex => _audio;

  /// The cell the page-level controls act on: the large cell in the focus
  /// layout, else the audible one (3.x `_selectedCellIndex`).
  int get selectedIndex => _cells.isEmpty
      ? 0
      : (_overlay.projection?.mainIndex ?? (_layout == MultiviewLayout.focus ? _focused : _audio)).clamp(
          0,
          _cells.length - 1,
        );

  /// Every cell is silent.
  bool get allMuted => _allMuted;

  /// All filled cells may play their own audio; false preserves one source.
  bool get mixAudio => _mixAudio;

  /// Whether this cell currently has an enabled, nonzero audio output.
  bool isCellAudible(int index) =>
      index >= 0 && index < _cells.length && _cells[index].playing && _audibleVolume(_cells[index]) > 0;

  /// Small cells of the focus layout play the lowest quality.
  bool get smallCellsLowQuality => _smallCellsLowQuality;

  /// Danmaku fly over the selected cell.
  bool get danmakuEnabled => _danmakuEnabled;

  /// Every cell owns a distinct stream even when selected-only is chosen.
  MultiviewDanmakuScope get danmakuScope => _danmakuScope;

  /// Whether this index currently has an enabled, supported message target.
  bool danmakuVisibleIn(int index) => index >= 0 && index < _cells.length && _danmakuTargetFor(_cells[index]) != null;

  /// Stable per-cell messages, never a broadcast fan-out to other cells.
  Stream<LiveMessage> flyingFor(int index) => _cells[index]._chat.messages.stream;

  /// Retractions are scoped to their original room/connection too.
  Stream<LiveRetraction> retractionsFor(int index) => _cells[index]._chat.retractions.stream;

  /// Chooses the network/visibility scope without changing audio focus.
  void setDanmakuScope(MultiviewDanmakuScope scope) {
    if (_disposed || scope == _danmakuScope) return;
    _danmakuScope = scope;
    _notify();
    unawaited(_syncDanmaku());
    unawaited(_save());
  }

  /// Each cell can independently opt out while all-cell scope is active.
  void setCellDanmakuEnabled(int index, {required bool enabled}) {
    if (_disposed || index < 0 || index >= _cells.length || _cells[index]._danmakuEnabled == enabled) return;
    _cells[index]._danmakuEnabled = enabled;
    _notify();
    unawaited(_syncDanmaku());
    unawaited(_save());
  }

  /// The active fit, including a per-cell override without global mutation.
  int fitIndexFor(int index) => _cells[index]._fitIndex ?? store.settings.get(Settings.videoFitIndex);

  /// Changes geometry without reopening or replacing the native session.
  void setCellFit(int index, int? value) {
    if (_disposed || index < 0 || index >= _cells.length) return;
    final fit = value == null ? null : Settings.videoFitIndex.read(value);
    if (_cells[index]._fitIndex == fit) return;
    _cells[index]._fitIndex = fit;
    _notify();
    unawaited(_save());
  }

  /// Whether the focus layout may get another small cell.
  bool get canAddCell => !_overlay.config.enabled && _layout == MultiviewLayout.focus && _cells.length < maxCells;

  /// Rooms of the last visit that can be brought back (none once a cell
  /// was filled in this visit).
  List<LiveRoom?> get savedRooms => _savedRooms;

  /// Chat messages for the flying layer, as they pass the filters.
  Stream<LiveMessage> get flying => _flying.stream;

  /// Messages the platform took back.
  Stream<LiveRetraction> get retractions => _retractions.stream;

  void _notify() {
    if (!_disposed) {
      _cells.forEach(_syncAutoSwitch);
      notifyListeners();
      unawaited(_syncDanmaku());
    }
  }

  bool _current(MultiviewCell cell, int epoch) =>
      !_disposed &&
      !_interrupted &&
      cell._epoch == epoch &&
      _cells.contains(cell) &&
      (!_restoringMediaCells.contains(cell) || (mayActInForeground?.call() ?? true));

  /// Reads the last arrangement and follows the danmaku filters.
  Future<void> start() {
    if (_disposed) return Future<void>.value();
    if (_started) return _startFuture ?? Future<void>.value();
    _started = true;
    return _startFuture = _start();
  }

  Future<void> _start() async {
    _autoRefresh?.cancel();
    _autoRefresh = Timer.periodic(const Duration(seconds: 60), (_) {
      if (_disposed) return;
      for (final cell in _cells) {
        unawaited(_refreshAutoRoom(cell));
      }
    });
    _subscriptions
      ..add(store.blockLists.watch(BlockKind.keyword).listen((_) => unawaited(_reloadFilter())))
      ..add(store.blockLists.watch(BlockKind.user).listen((_) => unawaited(_reloadFilter())));
    for (final setting in _filterSettings) {
      _subscriptions.add(store.settings.watch(setting).skip(1).listen((_) => unawaited(_reloadFilter())));
    }
    if (allowAudioMix) {
      _subscriptions.add(store.settings.watch(Settings.multiviewMixAudio).skip(1).listen(_updateMixAudio));
    }
    _subscriptions.add(store.settings.watch(Settings.roomVolumeGains).skip(1).listen((_) => _syncRoomGains()));
    _subscriptions.add(store.settings.watch(Settings.volumeBoostDb).skip(1).listen((_) => _syncRoomGains()));
    _subscriptions.add(store.settings.watch(Settings.videoFitIndex).skip(1).listen((_) => _notify()));
    await _reloadFilter();
    if (_disposed) return;
    if (persistSession || cellOptionsKey != null) await _load();
  }

  static const List<Setting<Object>> _filterSettings = [
    Settings.collapseRepeatedDanmaku,
    Settings.repeatedDanmakuWindowSeconds,
    Settings.enableDanmakuSimilarityFilter,
    Settings.danmakuSimilarityThreshold,
    Settings.danmakuSimilarityCacheDuration,
    Settings.danmakuSimilarityMaxCacheSize,
    Settings.blockEmoteOnlyDanmaku,
    Settings.blockLongDanmaku,
    Settings.blockLongDanmakuLength,
    Settings.danmakuColoredOnly,
    Settings.danmakuMinUserLevel,
    Settings.danmakuMinFansLevel,
    Settings.filterDouyuSuspectedAutomatedMessages,
  ];

  Future<void> _reloadFilter() async {
    final settings = store.settings;
    final keywords = await store.blockLists.list(BlockKind.keyword);
    final users = await store.blockLists.list(BlockKind.user);
    if (_disposed) return;
    final filterSettings = DanmakuFilterSettings(
      collapseRepeated: settings.get(Settings.collapseRepeatedDanmaku),
      repeatedWindowSeconds: settings.get(Settings.repeatedDanmakuWindowSeconds),
      similarityEnabled: settings.get(Settings.enableDanmakuSimilarityFilter),
      similarityThreshold: settings.get(Settings.danmakuSimilarityThreshold),
      similarityCacheSeconds: settings.get(Settings.danmakuSimilarityCacheDuration),
      similarityMaxCacheSize: settings.get(Settings.danmakuSimilarityMaxCacheSize),
      blockedUsers: users,
      blockedKeywords: keywords,
      blockEmoteOnly: settings.get(Settings.blockEmoteOnlyDanmaku),
      blockLong: settings.get(Settings.blockLongDanmaku),
      blockLongLength: settings.get(Settings.blockLongDanmakuLength),
      coloredOnly: settings.get(Settings.danmakuColoredOnly),
      minUserLevel: settings.get(Settings.danmakuMinUserLevel),
      minFansLevel: settings.get(Settings.danmakuMinFansLevel),
      filterSuspectedAutomated: settings.get(Settings.filterDouyuSuspectedAutomatedMessages),
    );
    _filter.settings = filterSettings;
    for (final cell in _cells) {
      cell._chat.filter.settings = filterSettings;
    }
  }

  // ---- the last arrangement ----

  Future<void> _load() async {
    try {
      final raw = await store.meta.get(persistSession ? sessionKey : cellOptionsKey!);
      if (raw == null || _disposed) return;
      final json = jsonDecode(raw);
      if (json is! Map<String, Object?>) return;
      _fillAvailable = json['fillAvailable'] == true;
      if (persistSession) {
        _smallCellsLowQuality = json['smallCellsLowQuality'] == true;
        _danmakuEnabled = json['danmaku'] == true;
        _danmakuScope =
            MultiviewDanmakuScope.values.asNameMap()[json['danmakuScope']] ?? MultiviewDanmakuScope.selected;
      }
      final parsedOverlay = MultiviewOverlayConfig.fromJson(json['overlay']);
      if (parsedOverlay != null) {
        _overlay.config = parsedOverlay;
        _overlay.initialized = true;
        final count = json['ownedCellCount'];
        if (persistSession && count is int && count > _cells.length && count <= desktopMaxCells) {
          while (_cells.length < math.min(count, maxCells)) {
            _cells.add(_newCell());
          }
        }
      }
      final savedLayout = MultiviewLayout.values.asNameMap()[json['layout']];
      final layout = savedLayout?.clampedTo(maxCells);
      if (persistSession &&
          layout != null &&
          layout != _layout &&
          _cells.every((cell) => cell.stage == CellStage.empty)) {
        if (parsedOverlay != null) {
          _layout = layout;
          while (_cells.length < math.min(layout.capacity, maxCells)) {
            _cells.add(_newCell());
          }
        } else {
          await setLayout(layout, save: false);
        }
      }
      if (json['cellOptions'] case final List<Object?> options) {
        for (var i = 0; i < options.length && i < _cells.length; i++) {
          if (options[i] case final Map<String, Object?> option) {
            _cells[i]._danmakuEnabled = option['danmaku'] != false;
            final fit = option['fit'];
            if (fit is int) _cells[i]._fitIndex = Settings.videoFitIndex.read(fit);
          }
        }
      }
      final rooms = json['rooms'];
      if (persistSession && rooms is List<Object?> && _cells.every((cell) => cell.stage == CellStage.empty)) {
        _savedRooms = [
          for (final item in rooms.take(maxCells))
            if (item is Map<String, Object?>) _roomOrNull(item) else null,
        ];
        if (_savedRooms.every((room) => room == null)) _savedRooms = const [];
      }
      if (parsedOverlay != null) {
        if (parsedOverlay.enabled) _overlay._ensureOwned();
        await _overlay.reconcile();
      }
      _notify();
    } on Object catch (error, stackTrace) {
      developer.log('Reading the last multi-view failed', name: 'Multiview', error: error, stackTrace: stackTrace);
    }
  }

  static LiveRoom? _roomOrNull(Map<String, Object?> json) {
    try {
      final room = LiveRoom.fromJson(json);
      return room.platform.trim().isEmpty || room.roomId.trim().isEmpty ? null : room;
    } on Object {
      return null;
    }
  }

  Future<void> _save() async {
    if ((!persistSession && cellOptionsKey == null) || _disposed || _restoring) return;
    // Editing presentation before the user chooses Restore is not a decision
    // to discard that visit. Never prefer pending data over any current room.
    final pendingRooms =
        persistSession &&
            _savedRooms.isNotEmpty &&
            _cells.every((cell) => cell.stage == CellStage.empty && cell.room == null)
        ? _savedRooms
        : null;
    final json = {
      if (persistSession) 'layout': _layout.name,
      if (_overlay.initialized) 'overlay': _overlay.config.toJson(includeBindings: persistSession),
      if (persistSession && _overlay.initialized) 'ownedCellCount': _cells.length,

      if (persistSession) 'smallCellsLowQuality': _smallCellsLowQuality,
      if (persistSession) 'danmaku': _danmakuEnabled,
      if (_fillAvailable) 'fillAvailable': true,
      if (persistSession && _danmakuScope != MultiviewDanmakuScope.selected) 'danmakuScope': _danmakuScope.name,
      if (_cells.any((cell) => !cell._danmakuEnabled || cell._fitIndex != null))
        'cellOptions': [
          for (final cell in _cells)
            {'danmaku': cell._danmakuEnabled, if (cell._fitIndex != null) 'fit': cell._fitIndex},
        ],
      if (persistSession)
        'rooms': pendingRooms != null
            ? [
                for (final room in pendingRooms)
                  if (room != null) _cardFields(room) else null,
              ]
            : [
                for (final cell in _cells)
                  if (cell.room case final room? when cell.stage != CellStage.empty) _cardFields(room) else null,
              ],
    };
    try {
      await store.meta.set(persistSession ? sessionKey : cellOptionsKey!, jsonEncode(json));
    } on Object catch (error, stackTrace) {
      developer.log('Saving the multi-view failed', name: 'Multiview', error: error, stackTrace: stackTrace);
    }
  }

  /// What a restore needs (the danmaku and play data are fetched again).
  static Map<String, Object?> _cardFields(LiveRoom room) => LiveRoom(
    platform: room.platform,
    roomId: room.roomId,
    nick: room.nick,
    title: room.title,
    avatar: room.avatar,
    cover: room.cover,
  ).toJson();

  /// Opens the rooms of the last visit in their cells.
  Future<void> restoreLast() async {
    final rooms = _savedRooms;
    if (rooms.isEmpty || _disposed) return;
    _savedRooms = const [];
    _restoring = true;
    try {
      if (rooms.length > _cells.length) {
        if (_overlay.initialized) {
          while (_cells.length < math.min(rooms.length, maxCells)) {
            _cells.add(_newCell());
          }
          await _overlay.reconcile();
        } else {
          final target = MultiviewLayout.focus.clampedTo(maxCells);
          if (_layout != target) await setLayout(target, save: false);
          while (_cells.length < rooms.length && canAddCell) {
            addCell();
          }
        }
      }
      final pending = <Future<void>>[
        for (var i = 0; i < rooms.length && i < _cells.length; i++)
          if (rooms[i] case final room?) assign(i, room),
      ];
      _notify();
      await Future.wait(pending);
    } finally {
      _restoring = false;
    }
    await _save();
  }

  /// Forgets the last visit's rooms (the user starts afresh).
  void dismissSaved() {
    if (_disposed) return;
    _savedRooms = const [];
    _notify();
    unawaited(_save());
  }

  // ---- layout ----

  /// Changes the arrangement (3.x `setLayout`): cells beyond the new size are
  /// released; the first ones keep playing.
  Future<void> setLayout(MultiviewLayout next, {bool save = true}) async {
    if (_disposed || next.capacity > maxCells) return;
    if (_overlay.config.enabled) {
      _layout = next;
      while (_cells.length < next.capacity) {
        _cells.add(_newCell());
      }
      await _overlay.setConfig(_overlay.config.copyWith(enabled: false), save: save);
      return;
    }
    if (next == _layout) return;
    final capacity = next.capacity;
    final removed = _cells.length > capacity ? _cells.sublist(capacity) : const <MultiviewCell>[];
    if (removed.isNotEmpty) _cells.removeRange(capacity, _cells.length);
    while (_cells.length < capacity) {
      _cells.add(_newCell());
    }
    _layout = next;
    // Keep the selected cell large; the explicit audio mode controls small cells.
    if (next == MultiviewLayout.focus) _focused = _audio.clamp(0, capacity - 1);
    if (_focused >= capacity) _focused = capacity - 1;
    if (_audio >= capacity) _refocus(fallback: 0);
    _notify();
    unawaited(_syncDanmaku());
    if (save) unawaited(_save());
    await Future.wait(removed.map(_release));
    await _overlay.reconcile();
  }

  /// Adds an empty small cell to the focus layout.
  void addCell() {
    if (!canAddCell) return;
    _cells.add(_newCell());
    _notify();
  }

  /// Shows cell [index] large in the focus layout; its sound plays. With
  /// [smallCellsLowQuality] the new large cell gets the normal quality and
  /// the previous one the lowest (3.x `promoteCell`).
  Future<void> promote(int index) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    if (_overlay.config.enabled) {
      await _overlay.setMain(index);
      return;
    }
    final previous = _focused;
    _focused = index;
    await setAudioFocus(index);
    if (_disposed || !_smallCellsLowQuality || _layout != MultiviewLayout.focus || index >= _cells.length) return;
    final promoted = _cells[index];
    final normal = _normalQuality(promoted);
    if (promoted.playing && promoted.qualityIndex != normal) await _switchQuality(promoted, normal, manual: false);
    if (_disposed || previous == index || previous < 0 || previous >= _cells.length) return;
    final demoted = _cells[previous];
    if (demoted.playing && demoted.qualityIndex != demoted.qualities.length - 1) {
      await _switchQuality(demoted, demoted.qualities.length - 1, manual: false);
    }
  }

  // ---- rooms ----

  /// The cell that already shows [room], or -1.
  int indexOfRoom(LiveRoom room) =>
      _cells.indexWhere((cell) => cell.stage != CellStage.empty && (cell.room?.hasSameIdentity(room) ?? false));

  void _syncRoomGains() {
    for (final cell in _cells) {
      final room = cell.room;
      if (room != null) {
        unawaited(
          _guard(
            () => cell._session?.setVolumeGainDb(RoomGain.effective(store.settings, room)) ?? Future<void>.value(),
            'room gain',
          ),
        );
      }
    }
  }

  /// Fetches and plays [picked] in cell [index], preserving audio focus for automatic changes.
  Future<void> assign(int index, LiveRoom picked, {bool automatic = false, LivePlayQuality? preferredQuality}) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    final cell = _cells[index];
    final hadPending = !_restoring && _savedRooms.isNotEmpty;
    if (_interrupted) {
      if (!automatic) {
        if (!_restoring) _savedRooms = const [];
        if (cell._journalRoomKey != picked.identityKey) _closeWatchJournal(cell);
        cell
          .._epoch += 1
          .._scope?.cancel()
          .._scope = null
          .._room = picked
          .._site = siteOf(picked.platform)
          .._stage = CellStage.resolving
          .._failure = null
          .._qualities = const []
          .._volume = _roomVolume(picked)
          .._interruptionNeedsReload = true;
        _deferredAssignments.add(cell);
        if (hadPending) unawaited(_save());
        _notify();
      }
      return;
    }
    if (_overlay.isHidden(cell)) {
      if (!_restoring) _savedRooms = const [];
      _overlay.deferAssignment(cell, picked, automatic: automatic, quality: preferredQuality);
      return;
    }
    if (cell._journalRoomKey != picked.identityKey) _closeWatchJournal(cell);
    final wanted = preferredQuality ?? (cell.room?.identityKey == picked.identityKey ? cell._requestedQuality : null);
    cell
      .._requestedQuality = wanted
      .._interruptionNeedsReload = false
      .._autoSwitch.setRoom(picked, automatic: automatic);
    final volume = automatic ? cell._volume : _roomVolume(picked);
    final epoch = ++cell._epoch;
    cell._scope?.cancel();
    cell._scope = null;
    if (!_restoring) _savedRooms = const [];
    final site = siteOf(picked.platform);
    cell
      .._room = picked
      .._site = site
      .._failure = null
      .._qualities = const []
      .._qualityIndex = 0
      .._switching = false
      .._volume = volume
      .._stage = site == null ? CellStage.failed : CellStage.resolving;
    if (site == null) cell._failure = UnsupportedPlatform(picked.platform);
    if (hadPending) unawaited(_save());
    if (site case final LiveSiteCookieRefusals refusals when !_refusals.containsKey(picked.platform)) {
      // B-7: a refused cookie is said once, not once per cell.
      _refusals[picked.platform] = refusals.cookieRefusals.listen((_) {
        if (!_disposed) toast?.call(cookieRecoveryMessage(picked.platform));
      });
    }
    _notify();
    final previous = cell._session;
    if (previous != null && previous.state.status != PlaybackStatus.idle) await previous.stop();
    if (site == null) {
      cell._watchJournal?.end(WatchStopReason.failed);
      return;
    }
    if (!_current(cell, epoch)) return;

    final LiveRoom detail;
    try {
      detail = switch (site) {
        final LiveSiteSelectedRoomResolver selected => await selected.getSelectedRoomDetail(picked),
        final LiveSiteRecordRoomResolver strict => await strict.getRoomDetailForRecording(roomId: picked.roomId),
        _ => await site.getRoomDetail(roomId: picked.roomId),
      };
    } on Object catch (error, stackTrace) {
      if (!_current(cell, epoch)) return;
      developer.log('Room detail failed', name: 'Multiview', error: error, stackTrace: stackTrace);
      cell._room = picked.pendingAfterError();
      _fail(cell, error);
      return;
    }
    if (!_current(cell, epoch)) return;
    final room = cell._room = detail.withAudienceFallbackFrom(picked).fillFromDetail(picked);
    unawaited(_guard(() => store.follows.update([room]), 'follow snapshot'));
    if (!room.isPlayableNow) {
      cell._stage = CellStage.offline;
      cell._watchJournal?.end(WatchStopReason.offline);
      _notify();
      unawaited(_syncDanmaku());
      unawaited(_save());
      return;
    }
    await _play(
      cell,
      epoch,
      site,
      room,
      preserveAudioFocus: automatic,
      preservePause: automatic,
      preferredQuality: wanted,
    );
  }

  /// A carousel cell's "播放轮播" (E06.2 c1, as the live room's): the video
  /// in rotation from the platform's `play_time`; the room stays offline in
  /// the model, so follows and recording are untouched.
  Future<void> playCarousel(int index) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    final cell = _cells[index];
    final site = cell._site;
    final room = cell._room;
    if (cell._stage != CellStage.offline || site == null || room == null || !carouselPlayable(room)) return;
    final epoch = ++cell._epoch;
    cell
      .._stage = CellStage.resolving
      .._failure = null;
    _notify();
    await _play(cell, epoch, site, room);
  }

  /// The qualities of [room] and its stream in [cell], then the sound and
  /// the danmaku.
  Future<void> _play(
    MultiviewCell cell,
    int epoch,
    LiveSite site,
    LiveRoom room, {
    bool preserveAudioFocus = false,
    bool preservePause = false,
    LivePlayQuality? preferredQuality,
  }) async {
    final scope = cell._scope = LiveQualityDiscoveryScope();
    final List<LivePlayQuality> found;
    try {
      found = _normalizeQualities(await scope.discover(site, room));
    } on Object catch (error) {
      if (!_current(cell, epoch)) return;
      _fail(cell, error);
      return;
    } finally {
      if (identical(cell._scope, scope)) cell._scope = null;
      unawaited(scope.close());
    }
    if (!_current(cell, epoch)) return;
    if (found.isEmpty) {
      _fail(cell, StreamUnavailable(site.id, 'no qualities'));
      return;
    }
    if (preferredQuality?.manualOnly == true && !found.any((q) => q.selectionId == preferredQuality!.selectionId)) {
      found.add(preferredQuality!);
    }
    cell._qualities = found;
    final small = !_overlay.config.enabled && _layout == MultiviewLayout.focus && _cells.indexOf(cell) != _focused;
    final kept = preferredQuality == null ? -1 : found.indexWhere((q) => q.selectionId == preferredQuality.selectionId);
    final quality =
        store.playbackPreferences.of(room).qualityIndex(found) ??
        (kept >= 0 && store.settings.get(Settings.rememberRoomPlaybackSelection)
            ? kept
            : (_smallCellsLowQuality && small ? defaultQualityIndex(found, '流畅') : _normalQuality(cell)));
    final opened = await _openQuality(cell, quality, epoch, manual: false, preservePause: preservePause);
    if (!opened || !_current(cell, epoch)) return;
    final position = _cells.indexOf(cell);
    // A small cell of the focus layout starts silent (3.x); elsewhere the
    // new cell becomes the sound.
    if (!preserveAudioFocus &&
        (_layout != MultiviewLayout.focus || position == _focused) &&
        (!_overlay.config.enabled || position == _overlay.projection?.mainIndex)) {
      await setAudioFocus(position);
    } else {
      _applyVolumes();
    }
    unawaited(_syncDanmaku());
    unawaited(_save());
  }

  int _normalQuality(MultiviewCell cell) =>
      (cell.room == null ? null : store.playbackPreferences.of(cell.room!).qualityIndex(cell.qualities)) ??
      defaultQualityIndex(
        cell.qualities,
        preferLowQuality && _layout != MultiviewLayout.single ? '流畅' : store.settings.get(Settings.preferResolution),
        codec: store.settings.get(Settings.preferredVideoCodec),
      );

  void _fail(MultiviewCell cell, Object error) {
    cell
      .._stage = CellStage.failed
      .._failure = error
      .._qualities = const []
      .._switching = false;
    cell._watchJournal?.end(WatchStopReason.failed);
    final session = cell._session;
    if (session != null && session.state.status != PlaybackStatus.idle) unawaited(session.stop());
    _notify();
    unawaited(_syncDanmaku());
  }

  /// Resolves quality [index] of [cell] and opens it in the cell's session.
  Future<bool> _openQuality(
    MultiviewCell cell,
    int index,
    int epoch, {
    required bool manual,
    bool preservePause = false,
    RoomPlaybackPreferenceToken? preferenceToken,
  }) async {
    final site = cell._site;
    final room = cell._room;
    if (site == null || room == null) return false;
    final requested = cell._qualities[index];
    final LivePlayUrlResolution resolution;
    try {
      resolution = manual
          ? await site.resolvePlayUrlsForRecovery(detail: room, quality: requested)
          : await site.resolvePlayUrls(detail: room, quality: requested);
    } on Object catch (error) {
      if (!_current(cell, epoch)) return false;
      if (cell.playing) {
        // A failed switch keeps the stream that plays.
        if (manual) toast?.call(failureText(error));
        return false;
      }
      _fail(cell, error);
      return false;
    }
    if (!_current(cell, epoch)) return false;
    if (!resolution.hasSources) {
      if (cell.playing) {
        if (manual) toast?.call(i18n('cannot_read_play_url'));
        return false;
      }
      _fail(cell, StreamUnavailable(site.id, 'no urls'));
      return false;
    }
    // A LAN source (a home IPTV server) needs Android 17's local-network
    // permission first; refused, the user is told and the open fails as usual.
    await ensureLocalNetworkFor(resolution.lines.map((line) => line.url), toast: toast);
    if (!_current(cell, epoch)) return false;
    if (preservePause && cell._session?.state.status == PlaybackStatus.paused) {
      cell._stage = CellStage.playing;
      _notify();
      return false;
    }
    // C01.4: the live room's rule (a confirmed tier outside the list is
    // named by the platform); only a quality picked by hand is answered with
    // a toast, so cells entering together stay quiet.
    if (_overlay.deferResolved(cell, requested)) {
      return false;
    }
    final applied = resolveServedPlayQuality(
      platform: site.id,
      qualities: cell._qualities,
      requested: requested,
      resolution: resolution,
    );
    final appliedIndex = cell._qualities.indexWhere((q) => q.selectionId == applied.selectionId);
    final playing = appliedIndex >= 0 ? appliedIndex : index;
    if (manual && applied.selectionId != requested.selectionId) {
      toast?.call(i18n('quality_limited_to', args: {'quality': platformQualityName(applied.quality)}));
    }
    cell
      .._qualities = List.unmodifiable(List.of(cell._qualities)..[playing] = applied)
      .._qualityIndex = playing
      .._requestedQuality = applied
      .._stage = CellStage.playing
      .._failure = null;
    final opened = ++cell._opens;
    final session = cell._session ??= newSession();
    _bindWatchJournal(cell, session, room);
    cell._autoPlayback ??= session.states.listen((_) => _syncAutoSwitch(cell));
    _notify();
    final quality = cell._qualities[playing];
    session.setPresentationVisible(visible: !cell._offscreen && !_overlay.isHidden(cell));
    final plan = _plan(room, resolution);
    final capture = cell._preferenceCapture!;
    if (manual) {
      final token = preferenceToken ?? store.playbackPreferences.capture(room, quality: true);
      capture.arm(
        plan: plan,
        save: () => store.playbackPreferences.rememberQuality(room, requested, token: token),
      );
    } else {
      capture.cancel();
    }
    await session.open(
      PlaybackRequest(
        site: site.id,
        plan: plan,
        refresh: () => _refreshPlan(cell, epoch, opened, site, room, quality),
        audioOnly: cell._offscreen || _overlay.isHidden(cell),
        volume: _audibleVolume(cell),
        volumeGainDb: RoomGain.effective(store.settings, room),
      ),
    );
    capture.observeCurrent();
    return _current(cell, epoch);
  }

  /// The plan of a recovery of [cell]'s open [opened], which played
  /// [quality]; the tier the platform answers with is what the cell names
  /// (UPGRADES 11-1, E06.2 c5, as the live room: C01.4's rule, no toast).
  Future<PlaybackPlan> _refreshPlan(
    MultiviewCell cell,
    int epoch,
    int opened,
    LiveSite site,
    LiveRoom room,
    LivePlayQuality quality,
  ) async {
    bool current() => _current(cell, epoch) && cell._opens == opened && cell.playing;
    final requested = current() ? cell._qualities[cell._qualityIndex] : quality;
    final resolution = await site.resolvePlayUrlsForRecovery(detail: room, quality: requested);
    if (current()) {
      final served = resolveServedPlayQuality(
        platform: site.id,
        qualities: cell._qualities,
        requested: requested,
        resolution: resolution,
      );
      final found = cell._qualities.indexWhere((q) => q.selectionId == served.selectionId);
      final at = found >= 0 ? found : cell._qualityIndex;
      final shown = cell._qualities[at];
      if (at != cell._qualityIndex ||
          shown.quality != served.quality ||
          '${shown.selectionId}' != '${served.selectionId}' ||
          shown.isPlaybackUnconfirmed != served.isPlaybackUnconfirmed ||
          shown.gateway != served.gateway) {
        cell
          .._qualities = List.unmodifiable(List.of(cell._qualities)..[at] = served)
          .._qualityIndex = at;
        _notify();
      }
    }
    return _plan(room, resolution);
  }

  /// The cells whose video is out of sight ([MultiviewCell.offscreen], by
  /// [MultiviewCell.id]); the others are on screen. A cell out of sight
  /// stops decoding its video and its stalled-picture watchdog (UI_PLAN
  /// §9.3, 3.x `focus_rail_visibility.dart`); its sound, if any, goes on.
  void setOffscreen(Set<int> ids) {
    if (_disposed) return;
    for (final cell in _cells) {
      final offscreen = ids.contains(cell.id);
      if (offscreen == cell._offscreen) continue;
      cell._offscreen = offscreen;
      final session = cell._session;
      if (session == null) continue;
      final suppressed = offscreen || _overlay.isHidden(cell);
      session.setPresentationVisible(visible: !suppressed);
      if (cell.playing) unawaited(_guard(() => session.setAudioOnly(enabled: suppressed), 'video output'));
    }
  }

  /// The plan of [resolution]; a carousel video starts where the loop is
  /// (1-1: `play_time`), also after a recovery took the next one.
  PlaybackPlan _plan(LiveRoom room, LivePlayUrlResolution resolution) => preferredRoomPlaybackPlan(
    store,
    room,
    PlaybackPlan.of(
      resolution,
      codec: store.settings.get(Settings.preferredVideoCodec),
      onDemand: room.isRecord,
      start: resolution.start,
    ),
  );

  /// Plays quality [qualityIndex] in cell [index]; the old stream plays
  /// until the new one resolves.
  Future<void> selectQuality(int index, int qualityIndex) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    await _switchQuality(_cells[index], qualityIndex, manual: true);
  }

  Future<void> _switchQuality(MultiviewCell cell, int qualityIndex, {required bool manual}) async {
    if (_disposed || !cell.playing || cell._switching) return;
    if (qualityIndex < 0 || qualityIndex >= cell._qualities.length) return;
    if (qualityIndex == cell._qualityIndex) {
      if (manual && cell.playback.status == PlaybackStatus.playing && cell.room != null) {
        await _writePlaybackPreference(
          () => store.playbackPreferences.rememberQuality(cell.room!, cell._qualities[qualityIndex]),
        );
      }
      return;
    }
    cell._switching = true;
    _notify();
    try {
      final token = manual && cell.room != null ? store.playbackPreferences.capture(cell.room!, quality: true) : null;
      await _openQuality(cell, qualityIndex, cell._epoch, manual: manual, preferenceToken: token);
    } finally {
      cell._switching = false;
      _notify();
    }
  }

  Future<bool> _writePlaybackPreference(Future<void> Function() write) async {
    try {
      await write();
      return true;
    } on Object catch (error) {
      developer.log('Playback preference write failed: ${error.runtimeType}', name: 'PlaybackPreferences');
      if (!_disposed) toast?.call(i18n('playback_room_preferences_failed'));
      return false;
    }
  }

  /// Restores this room's quality to the current global default.
  Future<void> resetQualityPreference(int index) async {
    if (_disposed || index < 0 || index >= _cells.length || _interrupted) return;
    final cell = _cells[index];
    final room = cell.room;
    if (room == null) return;
    final epoch = cell._epoch;
    final opened = cell._opens;
    cell._preferenceCapture?.cancel();
    if (!await _writePlaybackPreference(() => store.playbackPreferences.resetQuality(room))) return;
    if (!_current(cell, epoch) || cell._opens != opened || cell.room?.identityKey != room.identityKey) return;
    cell._requestedQuality = null;
    await assign(_cells.indexOf(cell), room);
  }

  /// Restores only this room's line to the platform/global ordering.
  Future<void> resetLinePreference(int index) async {
    if (_disposed || index < 0 || index >= _cells.length || _interrupted) return;
    final cell = _cells[index];
    final room = cell.room;
    if (room == null) return;
    final epoch = cell._epoch;
    final opened = cell._opens;
    cell._preferenceCapture?.cancel();
    if (!await _writePlaybackPreference(() => store.playbackPreferences.resetLine(room))) return;
    if (!_current(cell, epoch) || cell._opens != opened || cell.room?.identityKey != room.identityKey) return;
    await retry(_cells.indexOf(cell), reload: true);
  }

  /// Plays line [line] of cell [index].
  Future<void> selectLine(int index, int line) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    final session = _cells[index]._session;
    if (session == null || !_cells[index].playing) return;
    final cell = _cells[index];
    final plan = session.plan;
    if (plan == null || line < 0 || line >= plan.sources.length) return;
    final source = plan.sources[line];
    final room = cell.room;
    if (line == session.state.lineIndex && cell.playback.status == PlaybackStatus.playing) {
      if (source is LineSource && room != null) {
        await _writePlaybackPreference(() => store.playbackPreferences.rememberLine(room, source.line));
      }
      return;
    }
    if (source is LineSource && room != null) {
      final token = store.playbackPreferences.capture(room, quality: false);
      cell._preferenceCapture?.arm(
        plan: plan,
        source: source,
        save: () => store.playbackPreferences.rememberLine(room, source.line, token: token),
      );
    }
    await session.selectLine(line);
    cell._preferenceCapture?.observeCurrent();
  }

  /// Pauses or resumes cell [index].
  Future<void> togglePlay(int index) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    final cell = _cells[index];
    final session = cell._session;
    if (_overlay.isHidden(cell)) {
      _overlay.manualPause(cell);
      await session?.pause();
      return;
    }
    if (_interrupted) {
      await session?.pause();
      return;
    }
    if (cell._interruptionNeedsReload && cell.room != null) {
      await assign(
        index,
        cell.room!,
        automatic: true,
        preferredQuality: cell.qualities.elementAtOrNull(cell.qualityIndex),
      );
      return;
    }
    if (session == null || !_cells[index].playing) return;
    await session.togglePlayPause();
  }

  /// Plays cell [index] again: the stream when only playback failed, else
  /// the whole room (the retry and refresh buttons).
  Future<void> retry(int index, {bool reload = false}) async {
    if (_disposed || _interrupted || index < 0 || index >= _cells.length) return;
    final cell = _cells[index];
    final room = cell.room;
    if (room == null) return;
    final session = cell._session;
    if (!reload &&
        cell.playing &&
        session != null &&
        session.state.status == PlaybackStatus.error &&
        session.state.failure != SourceFailureKind.terminal) {
      await session.retry();
      return;
    }
    await assign(index, room, preferredQuality: cell.qualities.elementAtOrNull(cell.qualityIndex));
  }

  /// Fences resolving cells before awaiting any native release. The returned
  /// lease restores only the same cell/room/session/generation, never bare IDs.
  Future<PlaybackInterruptionRestore?> suspendPlayback() async {
    if (_disposed || _interrupted) return null;
    _interrupted = true;
    final snapshots = <_CellInterruption>[];
    final barriers = <Future<void>>[];
    for (final cell in _cells) {
      cell._autoSwitch.suspend(value: true);
      final room = cell.room;
      if (room == null) continue;
      final session = cell._session;
      final stage = cell._stage;
      final paused =
          session?.state.status == PlaybackStatus.paused || session?.state.status == PlaybackStatus.completed;
      final quality = cell._qualities.elementAtOrNull(cell._qualityIndex) ?? cell._requestedQuality;
      final position = session?.state.position ?? Duration.zero;
      final lineId = session?.state.line?.lineId;
      cell
        .._epoch += 1
        .._opens += 1
        .._switching = false
        .._interruptionNeedsReload = true;
      final hold = session?.beginInterruption();
      if (hold != null) {
        final endObservation = cell._watchJournal?.captureEnd(WatchStopReason.interrupted);
        if (endObservation != null) {
          unawaited(
            hold.barrier.then<void>((_) => endObservation(), onError: (Object _, StackTrace _) => endObservation()),
          );
        }
      }
      snapshots.add(
        _CellInterruption(
          cell: cell,
          epoch: cell._epoch,
          key: room.identityKey,
          session: session,
          token: hold?.token,
          room: room,
          stage: stage,
          paused: paused,
          reload: stage == CellStage.resolving || cell.playing,
          quality: quality,
          position: position,
          lineId: lineId,
        ),
      );
      if (hold != null) barriers.add(hold.barrier);
      if (cell._scope case final scope?) {
        barriers.add(scope.close());
        cell._scope = null;
      }
    }
    final snapshot = _MultiviewInterruption(snapshots);
    _interruptionSnapshot = snapshot;
    for (final cell in _cells) {
      barriers.add(cell._chat.suspend());
    }
    _notify();
    try {
      await Future.wait(barriers);
    } on Object {
      await _restoreInterruption(snapshot, false);
      rethrow;
    }
    Future<void> restore(bool resume) => _restoreInterruption(snapshot, resume);
    return restore;
  }

  Future<void> _restoreInterruption(_MultiviewInterruption snapshot, bool resume) async {
    if (!identical(_interruptionSnapshot, snapshot)) return;
    final pending = <_CellInterruption>[];
    for (final saved in snapshot.cells) {
      final allowed = saved.token == null || saved.session!.endInterruption(saved.token!);
      final cell = saved.cell;
      final current =
          !_disposed &&
          _cells.contains(cell) &&
          cell._epoch == saved.epoch &&
          cell.room?.identityKey == saved.key &&
          identical(cell._session, saved.session);
      if (current &&
          resume &&
          allowed &&
          saved.reload &&
          !_overlay.isHidden(cell) &&
          (mayActInForeground?.call() ?? true)) {
        pending.add(saved);
        _interruptionVolumes[cell] = 0;
        cell._stage = CellStage.resolving;
      } else if (current && !saved.reload) {
        cell._stage = saved.stage;
      }
    }
    final deferred = _deferredAssignments.toList();
    _deferredAssignments.clear();
    _interruptionSnapshot = null;
    _interrupted = false;
    if (_disposed) return;
    try {
      for (final saved in pending) {
        final cell = saved.cell;
        final index = _cells.indexOf(cell);
        if (index < 0 || cell._epoch != saved.epoch || cell.room?.identityKey != saved.key) continue;
        _restoringMediaCells.add(cell);
        await assign(index, saved.room, automatic: true, preferredQuality: saved.quality);
        final session = cell._session;
        if (_disposed ||
            _interrupted ||
            !_cells.contains(cell) ||
            cell._epoch != saved.epoch + 1 ||
            cell.room?.identityKey != saved.key ||
            session == null ||
            !(mayActInForeground?.call() ?? true)) {
          continue;
        }
        if (saved.room.isRecord && saved.position > Duration.zero) await session.seek(saved.position);
        if (saved.lineId case final id?) {
          final sources = session.plan?.sources ?? const <PlaybackSource>[];
          final line = sources.indexWhere((source) => source is LineSource && source.line.lineId == id);
          if (line > 0) await session.selectLine(line);
        }
        if (saved.paused) await session.pause();
        cell._interruptionNeedsReload = false;
      }
      if (resume) {
        for (final cell in deferred) {
          final index = _cells.indexOf(cell);
          final room = cell.room;
          if (index >= 0 && room != null) await assign(index, room);
        }
      }
    } finally {
      _restoringMediaCells.clear();
      _interruptionVolumes.clear();
      if (!_disposed && !_interrupted) {
        for (final cell in _cells) {
          cell._autoSwitch.suspend(value: false);
        }
        _applyVolumes();
        _notify();
        await _syncDanmaku();
      }
    }
  }

  /// Empties cell [index] and releases its player (3.x `removeCell`).
  Future<void> remove(int index) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    if (!_restoring) _savedRooms = const [];
    final cell = _cells[index];
    final session = _clear(cell);
    if (_audio == index) _refocus(fallback: index);
    if (_focused == index) _focused = _firstPlaying() ?? 0;
    _notify();
    unawaited(_syncDanmaku());
    unawaited(_save());
    if (session != null) await session.dispose();
  }

  PlaybackSession? _clear(MultiviewCell cell) {
    _overlay.forget(cell);
    _closeWatchJournal(cell);
    cell._autoSwitch.clear();
    unawaited(cell._chat.suspend());
    cell._cancelAutoPlayback();
    cell._epoch++;
    cell._scope?.cancel();
    cell._scope = null;
    _deferredAssignments.remove(cell);
    final session = cell._session;
    cell
      .._requestedQuality = null
      .._interruptionNeedsReload = false
      .._session = null
      .._room = null
      .._site = null
      .._stage = CellStage.empty
      .._failure = null
      .._qualities = const []
      .._qualityIndex = 0
      .._switching = false;
    return session;
  }

  void _closeWatchJournal(MultiviewCell cell) {
    cell._watchJournal?.close();
    cell._preferenceCapture?.dispose();
    cell
      .._watchJournal = null
      .._preferenceCapture = null
      .._journalRoomKey = null;
  }

  void _bindWatchJournal(MultiviewCell cell, PlaybackSession session, LiveRoom room) {
    if (identical(cell._watchJournal?.session, session) && cell._journalRoomKey == room.identityKey) return;
    _closeWatchJournal(cell);
    final key = cell._journalRoomKey = room.identityKey;
    cell._preferenceCapture = PlaybackPreferenceCapture(
      session: session,
      current: () =>
          !_disposed &&
          !_interrupted &&
          !_overlay.isHidden(cell) &&
          _cells.contains(cell) &&
          identical(cell._session, session) &&
          cell.room?.identityKey == key &&
          cell.playing,
    );
    cell._watchJournal = WatchJournalRecorder(
      store: store,
      session: session,
      room: () => cell.room,
      now: _now,
      mayStart: () =>
          !_disposed &&
          !_interrupted &&
          !_overlay.isHidden(cell) &&
          _cells.contains(cell) &&
          identical(cell._session, session) &&
          cell.room?.identityKey == key &&
          cell.playing,
    );
  }

  Future<void> _release(MultiviewCell cell) async {
    final session = _clear(cell);
    cell._autoSwitch.dispose();
    await Future.wait<void>([cell._chat.dispose(), if (session != null) session.dispose()]);
  }

  int? _firstPlaying() {
    final index = _cells.indexWhere((cell) => cell.playing);
    return index < 0 ? null : index;
  }

  void _refocus({required int fallback}) {
    final target = _firstPlaying();
    if (target != null) {
      unawaited(setAudioFocus(target));
    } else {
      _audio = fallback.clamp(0, math.max(0, _cells.length - 1));
    }
  }

  // ---- sound ----

  double _roomVolume(LiveRoom room) {
    final settings = store.settings;
    final saved = <String, double>{
      for (final MapEntry(:key, :value) in settings.get(Settings.roomVolumes).entries)
        if (value is num) key: value.toDouble(),
    };
    return roomVolume(
      platform: room.platform,
      roomId: room.roomId,
      saved: saved,
      globalMute: settings.get(Settings.globalVolumeMute),
      mobile: mobile,
      defaultMobile: settings.get(Settings.defaultMobileVolume),
      defaultDesktop: settings.get(Settings.defaultDesktopVolume),
    );
  }

  double _audibleVolume(MultiviewCell cell) => _overlay.isHidden(cell)
      ? 0
      : _interruptionVolumes[cell] ?? (!_allMuted && (_mixAudio || _cells.indexOf(cell) == _audio) ? cell._volume : 0);

  void _updateMixAudio(bool enabled) {
    if (_disposed || enabled == _mixAudio) return;
    _mixAudio = enabled;
    _applyVolumes();
    _notify();
  }

  /// Persists the opt-in audio mode without rewriting the last arrangement.
  Future<void> setMixAudio({required bool enabled}) async {
    if (!allowAudioMix || _disposed || enabled == _mixAudio) return;
    await _guard(() async {
      await store.settings.set(Settings.multiviewMixAudio, enabled);
      _updateMixAudio(enabled);
    }, 'multiview audio mode');
  }

  void _applyVolumes() {
    for (final cell in _cells) {
      final session = cell._session;
      if (session != null && cell.playing) unawaited(session.setVolume(_audibleVolume(cell)));
    }
  }

  /// Selects cell [index]; other cells stay audible only in mixed audio mode.
  Future<void> setAudioFocus(int index) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    _audio = index;
    _applyVolumes();
    _notify();
    unawaited(_syncDanmaku());
  }

  /// Silences every cell, or restores the chosen single/multiple audio mode.
  void toggleMuteAll() {
    if (_disposed) return;
    _allMuted = !_allMuted;
    _applyVolumes();
    _notify();
  }

  /// Sets the volume of cell [index]; [save] keeps it for the room (the
  /// live room opens with it too). While a slider moves ([save] false) the
  /// page is not told: the slider shows its own value, so the cells and the
  /// picker do not rebuild on every step (docs/A-界面设计/A13-网络电视和多画面界面/A13.2-多画面 性能要点).
  Future<void> setVolume(int index, double volume, {bool save = false}) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    final cell = _cells[index].._volume = volume.isFinite ? volume.clamp(0, 1).toDouble() : 1;
    final session = cell._session;
    if (session != null && cell.playing) await session.setVolume(_audibleVolume(cell));
    if (!save) return;
    _notify();
    final room = cell.room;
    if (room == null) return;
    await _guard(() async {
      final saved = Map<String, Object?>.of(store.settings.get(Settings.roomVolumes));
      saved[roomVolumeKey(room.platform, room.roomId)] = cell._volume;
      await store.settings.set(Settings.roomVolumes, saved);
    }, 'room volume');
  }

  // ---- quality saver ----

  /// Turns the small-cell saver on or off (focus layout); playing small
  /// cells switch at once (3.x `_reconcileSmallCellQualities`).
  Future<void> setSmallCellsLowQuality({required bool enabled}) async {
    if (_disposed || enabled == _smallCellsLowQuality) return;
    _smallCellsLowQuality = enabled;
    _notify();
    unawaited(_save());
    if (_layout != MultiviewLayout.focus || _overlay.config.enabled) return;
    for (var i = 0; i < _cells.length; i++) {
      if (_disposed) return;
      final cell = _cells[i];
      if (i == _focused || !cell.playing || cell.qualities.isEmpty) continue;
      final target = enabled ? defaultQualityIndex(cell.qualities, '流畅') : _normalQuality(cell);
      if (cell.qualityIndex != target) await _switchQuality(cell, target, manual: false);
    }
  }

  // ---- danmaku ----

  /// Shows or hides the danmaku of the selected cell.
  void setDanmakuEnabled({required bool enabled}) {
    if (_disposed || enabled == _danmakuEnabled) return;
    _danmakuEnabled = enabled;
    _notify();
    unawaited(_save());
    if (enabled) {
      final room = _cells.isEmpty ? null : _cells[selectedIndex].room;
      if (room != null && !danmakuSupports(room.platform)) toast?.call(i18n('live_play_danmaku_unsupported'));
    }
    unawaited(_syncDanmaku());
  }

  LiveRoom? _danmakuTargetFor(MultiviewCell cell) {
    if (!_danmakuEnabled ||
        _disposed ||
        _interrupted ||
        !_cells.contains(cell) ||
        _overlay.isHidden(cell) ||
        !cell._danmakuEnabled ||
        !(mayActInForeground?.call() ?? true)) {
      return null;
    }
    if (_danmakuScope == MultiviewDanmakuScope.selected && !identical(cell, _cells[selectedIndex])) return null;
    final room = cell.room;
    if (!cell.playing ||
        room == null ||
        room.danmakuData == null ||
        !danmakuSupports(room.platform) ||
        room.platform == SiteIds.iptv) {
      return null;
    }
    return room;
  }

  /// Reconciles independent cell owners; same keys keep their live connection.
  Future<void> _syncDanmaku() => Future.wait<void>([
    for (final cell in _cells) _guard(() => cell._chat.sync(_danmakuTargetFor(cell)), 'cell danmaku synchronization'),
  ]);

  void _onCellDanmaku(MultiviewCell cell, _CellDanmaku chat, DanmakuEvent event) {
    if (_disposed || event is! DanmakuReceived) return;
    final message = event.message;
    switch (message.type) {
      case LiveMessageType.chat:
        if (chat.filter.accepts(message)) chat.emit(message);
      case LiveMessageType.retraction:
        if (message.data case final LiveRetraction retraction) {
          if (!chat.retractions.isClosed) chat.retractions.add(retraction);
          if (_cells.isNotEmpty && identical(cell, _cells[selectedIndex]) && !_retractions.isClosed) {
            _retractions.add(retraction);
          }
        }
      case LiveMessageType.gift:
        if (store.settings.get(Settings.danmakuShowGifts) && chat.filter.accepts(message)) chat.gifts.add(message);
      case LiveMessageType.roomInfo:
        if (message.data case final LiveRoomInfoUpdate update) {
          final room = cell.room;
          if (room == null) return;
          final key = '${update.broadcastId}:${update.section.name}';
          final previous = cell._roomInfoVersions[key];
          if (previous != null && update.version > 0 && update.version <= previous) return;
          if (cell._roomInfoVersions.length >= 32 && !cell._roomInfoVersions.containsKey(key)) {
            cell._roomInfoVersions.clear();
          }
          cell._roomInfoVersions[key] = update.version;
          cell._room = room.copyWith(broadcastInfo: update.applyTo(room.broadcastInfo));
          _notify();
        }
      case LiveMessageType.online || LiveMessageType.superChat || LiveMessageType.notice:
        return;
    }
  }

  Future<void> _guard(Future<void> Function() action, String what) async {
    try {
      await action();
    } on Object catch (error, stackTrace) {
      developer.log('$what failed', name: 'Multiview', error: error, stackTrace: stackTrace);
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _unregisterInterruption?.call();
    _unregisterInterruption = null;
    final snapshot = _interruptionSnapshot;
    _interruptionSnapshot = null;
    _interrupted = false;
    if (snapshot != null) {
      for (final saved in snapshot.cells) {
        if (saved.token case final token?) saved.session?.endInterruption(token);
      }
    }
    _deferredAssignments.clear();
    _interruptionVolumes.clear();
    _restoringMediaCells.clear();
    _disposed = true;
    _autoRefresh?.cancel();
    _autoRefresh = null;
    for (final subscription in [..._subscriptions, ..._refusals.values]) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _refusals.clear();
    final releases = <Future<void>>[];
    for (final cell in _cells) {
      releases.add(cell._chat.dispose());
      final session = _clear(cell);
      cell._autoSwitch.dispose();
      if (session != null) releases.add(session.dispose());
    }
    _overlay.clear();
    final retiring = Future.wait<void>(releases).then((_) {});
    _retirement = retiring;
    unawaited(_guard(() => retiring, 'decoder retirement'));
    unawaited(_flying.close());
    unawaited(_retractions.close());
    super.dispose();
  }
}

/// [qualities] without blank labels and repeated options (3.x
/// `normalizePlayQualities`).
List<LivePlayQuality> _normalizeQualities(List<LivePlayQuality> qualities) {
  final seen = <String>{};
  return [
    for (final quality in qualities)
      if (quality.quality.trim().isNotEmpty && seen.add('${quality.selectionId}')) quality,
  ];
}

final class _MultiviewInterruption {
  const new(this.cells);
  final List<_CellInterruption> cells;
}

final class _CellInterruption {
  const new({
    required this.cell,
    required this.epoch,
    required this.key,
    required this.session,
    required this.token,
    required this.room,
    required this.stage,
    required this.paused,
    required this.reload,
    required this.quality,
    required this.position,
    required this.lineId,
  });
  final MultiviewCell cell;
  final int epoch;
  final String key;
  final PlaybackSession? session;
  final Object? token;
  final LiveRoom room;
  final CellStage stage;
  final bool paused;
  final bool reload;
  final LivePlayQuality? quality;
  final Duration position;
  final String? lineId;
}
