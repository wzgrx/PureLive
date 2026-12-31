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
part 'multiview_controller_layout.dart';
part 'multiview_controller_media.dart';
part 'multiview_controller_persistence.dart';
part 'multiview_controller_playback.dart';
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
  void reevaluateForegroundPolicy() => _reevaluateForegroundPolicy();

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
  void setFillAvailable({required bool enabled}) => _setFillAvailable(enabled: enabled);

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
  Future<void> setOverlayEnabled({required bool enabled}) => _setOverlayEnabled(enabled: enabled);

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
  late final Stream<LiveMessage> _flyingStream = _flying.stream;
  late final Stream<LiveRetraction> _retractionsStream = _retractions.stream;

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
  Stream<LiveMessage> flyingFor(int index) => _cells[index]._chat.messagesStream;

  /// Retractions are scoped to their original room/connection too.
  Stream<LiveRetraction> retractionsFor(int index) => _cells[index]._chat.retractionsStream;

  /// Chooses the network/visibility scope without changing audio focus.
  void setDanmakuScope(MultiviewDanmakuScope scope) => _setDanmakuScope(scope);

  /// Each cell can independently opt out while all-cell scope is active.
  void setCellDanmakuEnabled(int index, {required bool enabled}) => _setCellDanmakuEnabled(index, enabled: enabled);

  /// The active fit, including a per-cell override without global mutation.
  int fitIndexFor(int index) => _cells[index]._fitIndex ?? store.settings.get(Settings.videoFitIndex);

  /// Changes geometry without reopening or replacing the native session.
  void setCellFit(int index, int? value) => _setCellFit(index, value);

  /// Whether the focus layout may get another small cell.
  bool get canAddCell => !_overlay.config.enabled && _layout == MultiviewLayout.focus && _cells.length < maxCells;

  /// Rooms of the last visit that can be brought back (none once a cell
  /// was filled in this visit).
  List<LiveRoom?> get savedRooms => _savedRooms;

  /// Chat messages for the flying layer, as they pass the filters.
  Stream<LiveMessage> get flying => _flyingStream;

  /// Messages the platform took back.
  Stream<LiveRetraction> get retractions => _retractionsStream;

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

  // ---- layout & arrangement ----

  /// Opens the rooms of the last visit in their cells.
  Future<void> restoreLast() => _restoreLast();

  /// Forgets the last visit's rooms (the user starts afresh).
  void dismissSaved() => _dismissSaved();

  /// Changes the arrangement (3.x `setLayout`): cells beyond the new size are
  /// released; the first ones keep playing.
  Future<void> setLayout(MultiviewLayout next, {bool save = true}) => _setLayout(next, save: save);

  /// Adds an empty small cell to the focus layout.
  void addCell() => _addCell();

  /// Shows cell [index] large in the focus layout; its sound plays. With
  /// [smallCellsLowQuality] the new large cell gets the normal quality and
  /// the previous one the lowest (3.x `promoteCell`).
  Future<void> promote(int index) => _promote(index);

  /// The cell that already shows [room], or -1.
  int indexOfRoom(LiveRoom room) => _indexOfRoom(room);

  /// The cells whose video is out of sight ([MultiviewCell.offscreen], by
  /// [MultiviewCell.id]); the others are on screen. A cell out of sight
  /// stops decoding its video and its stalled-picture watchdog (UI_PLAN
  /// §9.3, 3.x `focus_rail_visibility.dart`); its sound, if any, goes on.
  void setOffscreen(Set<int> ids) => _setOffscreen(ids);

  /// Empties cell [index] and releases its player (3.x `removeCell`).
  Future<void> remove(int index) => _remove(index);

  // ---- playback & rooms ----

  /// Fetches and plays [picked] in cell [index], preserving audio focus for automatic changes.
  Future<void> assign(int index, LiveRoom picked, {bool automatic = false, LivePlayQuality? preferredQuality}) =>
      _assign(index, picked, automatic: automatic, preferredQuality: preferredQuality);

  /// A carousel cell's "播放轮播" (E06.2 c1, as the live room's): the video
  /// in rotation from the platform's `play_time`; the room stays offline in
  /// the model, so follows and recording are untouched.
  Future<void> playCarousel(int index) => _playCarousel(index);

  /// Plays quality [qualityIndex] in cell [index]; the old stream plays
  /// until the new one resolves.
  Future<void> selectQuality(int index, int qualityIndex) => _selectQuality(index, qualityIndex);

  /// Restores this room's quality to the current global default.
  Future<void> resetQualityPreference(int index) => _resetQualityPreference(index);

  /// Restores only this room's line to the platform/global ordering.
  Future<void> resetLinePreference(int index) => _resetLinePreference(index);

  /// Plays line [line] of cell [index].
  Future<void> selectLine(int index, int line) => _selectLine(index, line);

  /// Pauses or resumes cell [index].
  Future<void> togglePlay(int index) => _togglePlay(index);

  /// Plays cell [index] again: the stream when only playback failed, else
  /// the whole room (the retry and refresh buttons).
  Future<void> retry(int index, {bool reload = false}) => _retry(index, reload: reload);

  // ---- interruption, audio, quality saver & danmaku ----

  /// Fences resolving cells before awaiting any native release. The returned
  /// lease restores only the same cell/room/session/generation, never bare IDs.
  Future<PlaybackInterruptionRestore?> suspendPlayback() => _suspendPlayback();

  /// Persists the opt-in audio mode without rewriting the last arrangement.
  Future<void> setMixAudio({required bool enabled}) => _setMixAudio(enabled: enabled);

  /// Selects cell [index]; other cells stay audible only in mixed audio mode.
  Future<void> setAudioFocus(int index) => _setAudioFocus(index);

  /// Silences every cell, or restores the chosen single/multiple audio mode.
  void toggleMuteAll() => _toggleMuteAll();

  /// Sets the volume of cell [index]; [save] keeps it for the room (the
  /// live room opens with it too). While a slider moves ([save] false) the
  /// page is not told: the slider shows its own value, so the cells and the
  /// picker do not rebuild on every step (docs/A-界面设计/A13-网络电视和多画面界面/A13.2-多画面 性能要点).
  Future<void> setVolume(int index, double volume, {bool save = false}) => _setVolume(index, volume, save: save);

  /// Turns the small-cell saver on or off (focus layout); playing small
  /// cells switch at once (3.x `_reconcileSmallCellQualities`).
  Future<void> setSmallCellsLowQuality({required bool enabled}) => _setSmallCellsLowQuality(enabled: enabled);

  /// Shows or hides the danmaku of the selected cell.
  void setDanmakuEnabled({required bool enabled}) => _setDanmakuEnabled(enabled: enabled);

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
