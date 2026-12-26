import 'dart:async';
import 'dart:collection';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_record/live_record.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/favorite/favorite_refresh_scope.dart';
import 'package:pure_live/features/favorite/favorite_rules.dart';
import 'package:pure_live/features/favorite/follow_refresher.dart';
import 'package:pure_live/features/favorite/live_alert_watch.dart';
import 'package:pure_live/features/favorite/live_alerts.dart';
import 'package:pure_live/platform/live_alert_channel.dart';
import 'package:pure_live/shared/navigation/home_menu.dart';

/// The follows state, kept for the whole app session like 3.x's
/// `FavoriteController` (a GetX singleton): the home shell builds only the
/// visible tab, so the page itself comes and goes.
///
/// "开播提醒" (O01.1) posts through [liveAlertPosterProvider] (Android) and
/// also reads the recorder's checks of the same rooms.
final Provider<FavoriteController> favoriteControllerProvider = Provider((ref) {
  final services = ref.watch(appServicesProvider);
  final controller = FavoriteController(
    store: services.store,
    refresher: FollowRefresher(sites: services.sites),
    followsReady: services.followsReady,
    postLiveAlert: ref.watch(liveAlertPosterProvider),
    liveAlertBackground: ref.watch(liveAlertBackgroundProvider),
  );
  final recorderChecks = services.recorder?.changes.listen(controller.recorderChanged);
  ref.onDispose(() {
    unawaited(recorderChecks?.cancel());
    controller.dispose();
  });
  return controller..start();
});

/// What the follows page shows and how it refreshes (3.x
/// `FavoriteController` and `favorite_startup_policy.dart`).
///
/// The follows, tags and their assignments come from the store and are
/// watched, so a follow added or a room updated anywhere shows here. A
/// refresh writes the fresh details back through `FollowStore.update`
/// (merge, not replace), all of a pass at once so cards do not reshuffle
/// as single requests finish (3.x).
///
/// Refreshes: every follow once at start, after the identity migration
/// (3.x verified on launch); the visible platform and tag on pull, on the
/// refresh button and when the follows tab is selected again; every follow
/// on the `autoRefreshFavorite` timer (silently) and when the app returns
/// from the background (`refreshFavoriteOnResume`, at most every 15 s).
///
/// "开播提醒" ([liveAlerts], O01.1; V01.1 L2, L5): every pass's rooms go to
/// it; the passes the user starts and watches (the start check, pull,
/// selecting follows again, the room switcher's button) only record what
/// is live. With "关注自动刷新" off and the alerts on, a timer checks only
/// the follows the alerts cover, every [liveAlertCheckInterval].
final class FavoriteController extends ChangeNotifier {
  /// Creates the controller; [postLiveAlert] posts "开播提醒" (null: none on
  /// this platform), whose own checks run every [liveAlertCheckInterval].
  new({
    required this.store,
    required this.refresher,
    Future<void>? followsReady,
    DateTime Function()? now,
    LiveAlertPoster? postLiveAlert,
    this.liveAlertCheckInterval = LiveAlerts.checkInterval,
    this.liveAlertBackground,
  }) : _followsReady = followsReady ?? Future<void>.value(),
       _now = now ?? DateTime.now,
       liveAlerts = postLiveAlert == null ? null : LiveAlerts(settings: store.settings, post: postLiveAlert, now: now);

  /// Storage and settings.
  final LiveStore store;

  /// Runs the requests.
  final FollowRefresher refresher;

  /// "开播提醒"; null where nothing can be posted.
  final LiveAlerts? liveAlerts;

  /// How often "开播提醒" checks the follows it covers while "关注自动刷新"
  /// is off ([LiveAlerts.checkInterval]; shorter in tests).
  final Duration liveAlertCheckInterval;

  /// The background check's side (O01.2; Android): null where there is
  /// none.
  final LiveAlertBackground? liveAlertBackground;

  final Future<void> _followsReady;
  final DateTime Function() _now;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  Timer? _autoRefresh;
  bool _disposed = false;

  /// The follows, in the user's order; empty until [loaded].
  List<LiveRoom> rooms = const [];

  /// The tags, in the user's order.
  List<StoreTag> tags = const [];

  /// Local named query/tag classifications; disabled/missing selections stay empty.
  List<FollowRefreshView> views = const [];

  /// Selected custom classification, mutually exclusive with the legacy tag chip.
  String? viewId;
  Completer<void>? _categoryStop;

  /// Tag ids of each room, by identity key.
  Map<String, List<String>> assignments = const {};

  /// Local projection preferences; changing these never refreshes membership.
  RoomListPreferencesSnapshot listPreferences = const RoomListPreferencesSnapshot();
  Map<String, int> _followDates = const {};
  Map<String, Duration> _watchDurations = const {};
  StreamSubscription<Map<String, Duration>>? _sortJournal;
  int _sortEpoch = 0;

  /// The order shared with the TV follows shell.
  RoomListOrder get listOrder => listPreferences.orderFor(RoomListSurface.favorites);

  /// Whether the follows have been read once.
  bool loaded = false;

  /// The tab shown.
  FollowGroup group = FollowGroup.live;

  /// The platform shown ([allPlatforms] for all).
  String platform = allPlatforms;

  /// The tag shown ([allTags] for all).
  String tagId = allTags;

  /// The first check of every follow is running: cards show "verifying"
  /// (3.x `isVerifyingFavorites`).
  bool verifying = false;

  /// A refresh is running.
  bool refreshing = false;

  /// Progress of a visible refresh (0..1); null when none is shown.
  final ValueNotifier<double?> progress = ValueNotifier(null);

  /// Determinate `(checked, total)` progress of the active refresh pass (#285);
  /// null while idle. Updated even for background/startup passes so TV progress
  /// bars show exact counts instead of infinite buffering.
  final ValueNotifier<({int checked, int total})?> refreshProgress = ValueNotifier(null);

  /// Whether at least one manual exact/paged refresh request is in flight (#323).
  bool get exactRefreshing => _exactRequests > 0;

  /// Bumped to ask the page to show a tab (the empty state's "show offline").
  final ValueNotifier<FollowGroup?> requestedGroup = ValueNotifier(null);

  /// When the last refresh of every follow ended.
  DateTime? lastFullRefreshAt;

  /// Requests that failed in the last pass.
  int lastFailed = 0;

  Future<FollowRefreshOutcome>? _running;
  Completer<void>? _autoFullStop;
  int _exactRequests = 0;
  final Set<Completer<void>> _disposeWaiters = {};
  Set<String> _runningKeys = const {};
  Map<String, Set<Object>> _runningTickets = const {};
  List<RoomLiveOpenRule> _liveOpenRules = const [];
  final Set<Future<void>> _verifiedWork = {};

  /// Waits for verified observation persistence, without waiting for navigation.
  Future<void> verifiedObservationsSettled() async {
    while (_verifiedWork.isNotEmpty) {
      await Future.wait(_verifiedWork.toList());
    }
  }

  String get _ruleSignature => [
    for (final r in _liveOpenRules)
      if (r.enabled) '${r.id}@${r.revision}',
  ].join('|');
  bool get _watchesLive => _liveOpenRules.any((r) => r.enabled);
  ({List<LiveRoom> rooms, Map<String, List<RoomLiveOpenTicket>> tickets, String revision}) _withLiveOpenTargets(
    List<LiveRoom> base, {
    bool appendMissing = true,
  }) {
    final targets = {for (final room in base) room.identityKey: room};
    final tickets = <String, List<RoomLiveOpenTicket>>{};
    if (_watchesLive) {
      final knownTags = tags.map((t) => t.id).toSet();
      for (final rule in _liveOpenRules.where((r) => r.enabled)) {
        final matched = rule.room != null
            ? [rule.room!]
            : [
                for (final room in (appendMissing ? rooms : base))
                  if (knownTags.contains(rule.tagId) && (assignments[room.identityKey]?.contains(rule.tagId) ?? false))
                    room,
              ];
        for (final room in matched) {
          if (!appendMissing && !targets.containsKey(room.identityKey)) continue;
          targets.putIfAbsent(room.identityKey, () => room);
          tickets.putIfAbsent(room.identityKey, () => []).add(RoomLiveOpenTicket(rule.id, rule.revision));
        }
      }
    }
    final targetRevision =
        tickets.entries
            .map((entry) => '${entry.key}:${entry.value.map((ticket) => '${ticket.id}@${ticket.revision}').join(',')}')
            .toList()
          ..sort();
    return (
      rooms: targets.values.toList(),
      tickets: tickets,
      revision: _watchesLive ? '$_ruleSignature;${targetRevision.join(';')}' : '',
    );
  }

  /// Cancels any in-flight automatic or implicit full follow scan (#323).
  void _cancelAutoFullRefresh() {
    final stop = _autoFullStop;
    _autoFullStop = null;
    if (stop != null && !stop.isCompleted) stop.complete();
  }

  /// True when the user turned off automatic refresh and enabled paging, so
  /// implicit lifecycle hooks must not launch unpaged full scans (#323).
  bool get _pagedManualOnly =>
      !store.settings.get(Settings.autoRefreshFavorite) && store.settings.get(Settings.favoritePagingMode) == 'on';

  void _liveOpenTargetsChanged() {
    if (_disposed || !loaded || !_watchesLive) return;
    // #323: Never trigger a full follow scan when live-open rules or refresh
    // settings change — check only the explicit live-open targets.
    unawaited(_enqueue(const [], full: false, visible: false, bypassCooldown: false, alert: false));
  }

  void _verified(LiveRoom room, DateTime at, Map<String, List<RoomLiveOpenTicket>> tickets) {
    final wanted = tickets[room.identityKey];
    if (_disposed || !_watchesLive || wanted == null || wanted.isEmpty) return;
    final work = store.roomLiveOpen.observeVerified(room, at, wanted).catchError(_logError);
    _verifiedWork.add(work);
    unawaited(
      work.then<void>((_) {
        _verifiedWork.remove(work);
      }),
    );
  }

  final Completer<List<LiveRoom>> _firstLoad = Completer();

  /// Starts watching the store and the home signals and checks every follow.
  void start() {
    _subscriptions
      ..add(
        store.roomLiveOpen.watch().listen((rules) {
          final before = _ruleSignature;
          _liveOpenRules = rules;
          if (before != _ruleSignature) _liveOpenTargetsChanged();
        }, onError: _logError),
      )
      ..add(
        store.follows.watchAll().listen((value) {
          rooms = value;
          _restartSortMetrics();
          loaded = true;
          if (!_firstLoad.isCompleted) _firstLoad.complete(value);
          _notify();
        }, onError: _followsFailed),
      )
      ..add(
        store.tags.watchAll().listen((value) {
          if (listEquals(tags, value)) return;
          final changed = !setEquals(tags.map((tag) => tag.id).toSet(), value.map((tag) => tag.id).toSet());
          tags = value;
          if (changed) _liveOpenTargetsChanged();
          if (tagId != allTags && tagId != untaggedTag && !value.any((tag) => tag.id == tagId)) tagId = allTags;
          _notify();
        }, onError: _logError),
      )
      ..add(
        store.tags.watchAssignments().listen((value) {
          final changed =
              assignments.length != value.length ||
              assignments.entries.any((entry) => !listEquals(entry.value, value[entry.key]));
          if (!changed) return;
          assignments = value;
          if (changed) _liveOpenTargetsChanged();
          _notify();
        }, onError: _logError),
      )
      ..add(store.followRefresh.watch().listen(_viewsChanged, onError: _logError))
      ..add(
        store.roomListPreferences.watch().listen((value) {
          final before = listOrder;
          listPreferences = value;
          if (before != listOrder) _restartSortMetrics();
          _notify();
        }, onError: _logError),
      )
      ..add(store.settings.changes.listen(_settingChanged));
    HomeSignals.favoritesReselected.addListener(_reselected);
    HomeSignals.resumedAfterBackground.addListener(_resumed);
    _scheduleAutoRefresh();
    _firstCheck = _verifyAll();
    _track(_syncBackground());
  }

  /// The order of live and replay follows, from the settings.
  FollowOrder get order => FollowOrder(
    preferRealOnline: store.settings.get(Settings.preferRealOnlineCounts),
    realOnlinePlatforms: store.settings.get(Settings.realOnlinePlatforms).toSet(),
    tags: tags,
  );

  /// The platform tabs.
  List<String> get platforms => platformsForCategory(group, platform, tagId: tagId, viewId: viewId);

  /// Platform tabs for an explicit shell context; All and the current choice
  /// survive zero-count hiding, so a display toggle never switches sources.
  List<String> platformsForCategory(
    FollowGroup group,
    String current, {
    String tagId = allTags,
    String? viewId,
    List<String>? platformOrder,
  }) {
    final all = platformTabs(rooms, platformOrder ?? store.settings.get(Settings.hotAreasList));
    if (!listPreferences.hideEmptyFavoritePlatforms) return all;
    return [
      for (final id in all)
        if (id == allPlatforms ||
            id == current ||
            roomsForCategory(group, id, tagId: tagId, viewId: viewId, ordered: false).isNotEmpty)
          id,
    ];
  }

  /// The follows of [group] on [forPlatform] with the selected tag.
  List<LiveRoom> roomsFor(FollowGroup group, String forPlatform) =>
      roomsForCategory(group, forPlatform, tagId: tagId, viewId: viewId);

  /// One explicit category context, also used by the TV's independent tabs.
  List<LiveRoom> roomsForCategory(
    FollowGroup group,
    String forPlatform, {
    String tagId = allTags,
    String? viewId,
    bool ordered = true,
  }) {
    final base = roomsOf(
      rooms,
      group: group,
      platform: forPlatform,
      tagId: viewId == null ? tagId : allTags,
      assignments: assignments,
      order: order,
      sortLegacy: ordered && listOrder == RoomListOrder.legacy,
    );
    List<LiveRoom> project(List<LiveRoom> values) => !ordered
        ? values
        : sortRoomList(
            values,
            listOrder,
            followedAt: _followDates,
            watched: _watchDurations,
            tags: tags,
            assignments: assignments,
          );
    if (viewId == null) return project(base);
    final view = views.where((value) => value.id == viewId && value.enabled).firstOrNull;
    if (view == null) return const [];
    return project(
      resolveFollowRefreshContext(
            FollowRefreshContext(follows: base, tags: tags, assignments: assignments, views: views),
            FollowRefreshScope.view(view.id, view.revision),
          ) ??
          const [],
    );
  }

  void _restartSortMetrics() {
    final epoch = ++_sortEpoch;
    unawaited(_sortJournal?.cancel());
    _sortJournal = null;
    _followDates = const {};
    _watchDurations = const {};
    if (listOrder == RoomListOrder.followedAt) {
      unawaited(
        store.roomListPreferences
            .followedAt()
            .then((value) {
              if (_disposed || epoch != _sortEpoch) return;
              _followDates = value;
              _notify();
            })
            .catchError(_logError),
      );
    } else if (listOrder == RoomListOrder.watchedTime) {
      _sortJournal = store.watchJournal.watchClosedObservationDurations(List.of(rooms)).listen((value) {
        if (_disposed || epoch != _sortEpoch) return;
        _watchDurations = value;
        _notify();
      }, onError: _logError);
    }
  }

  /// An invalid selected definition stays empty instead of reverting to all.
  bool get selectedViewAvailable {
    if (viewId == null) return true;
    final view = views.where((value) => value.id == viewId && value.enabled).firstOrNull;
    return view != null &&
        followRefreshReferencesValid(
          FollowRefreshScope.view(view.id, view.revision),
          views,
          tags.map((tag) => tag.id).toSet(),
        );
  }

  /// Keeps a page snapshot tied to its actual category rather than a stale tab.
  String categoryStamp(String forPlatform) {
    final view = views.where((value) => value.id == viewId).firstOrNull;
    return '${group.name}|$forPlatform|$tagId|${viewId ?? ''}|${view?.revision ?? 0}|${view?.enabled ?? false}|${listOrder.name}';
  }

  void _viewsChanged(FollowRefreshSnapshot state) {
    final same =
        views.length == state.views.length &&
        List.generate(views.length, (i) => i).every((i) {
          final a = views[i];
          final b = state.views[i];
          return a.id == b.id &&
              a.revision == b.revision &&
              a.name == b.name &&
              a.enabled == b.enabled &&
              a.position == b.position &&
              a.query == b.query &&
              listEquals(a.tagIds, b.tagIds);
        });
    if (same) return;
    final previous = views.where((value) => value.id == viewId).firstOrNull;
    views = state.views;
    final current = views.where((value) => value.id == viewId).firstOrNull;
    if (viewId != null && (previous?.revision != current?.revision || previous?.enabled != current?.enabled)) {
      _categoryChanged();
    }
    _notify();
  }

  /// Selects a named category without turning a deleted one into the full list.
  void selectView(String? value) {
    if (viewId == value) return;
    viewId = value;
    tagId = allTags;
    _notify();
    _categoryChanged();
  }

  void _categoryChanged() {
    final previous = _categoryStop;
    if (previous != null && !previous.isCompleted) previous.complete();
    _categoryStop = null;
    if (_disposed || !loaded || !store.settings.get(Settings.refreshFavoriteOnCategoryChange)) return;
    final selected = roomsFor(group, platform);
    if (selected.isEmpty) return;
    final owner = _categoryStop = Completer<void>();
    unawaited(
      refreshExact(
        selected,
        bypassCooldown: false,
        cancelled: () => _disposed || _categoryStop != owner,
        whenCancelled: owner.future,
      ).whenComplete(() {
        if (identical(_categoryStop, owner)) _categoryStop = null;
        if (!owner.isCompleted) owner.complete();
      }),
    );
  }

  /// The tags offered for the shown tab and platform.
  List<StoreTag> get visibleTags => visibleTagSummary.tags;

  /// Counts and visible tag choices for the current status and platform.
  FollowTagSummary get visibleTagSummary =>
      tagSummaryOf(rooms, group: group, platform: platform, tags: tags, assignments: assignments);

  /// Shows [value]; the tag filter goes back to all (3.x).
  void selectGroup(FollowGroup value) {
    if (group == value) return;
    group = value;
    tagId = allTags;
    _notify();
    _categoryChanged();
  }

  /// Shows [value]; the tag filter goes back to all (3.x).
  void selectPlatform(String value) {
    if (platform == value) return;
    platform = value;
    tagId = allTags;
    _notify();
    _categoryChanged();
  }

  /// Filters by tag [value].
  void selectTag(String value) {
    if (tagId == value && viewId == null) return;
    tagId = value;
    viewId = null;
    _notify();
    _categoryChanged();
  }

  /// Asks the page to show [value].
  // A request to the page, not a property of the controller.
  // ignore: use_setters_to_change_properties
  void showGroup(FollowGroup value) => requestedGroup.value = value;

  /// Refreshes the follows of the shown platform and tag, whatever their
  /// state (3.x pull to refresh, `_fullRefreshFilterRooms`).
  Future<void> refreshVisible({String? platform, String? tagId}) async {
    final shownPlatform = platform ?? this.platform;
    final shownTag = tagId ?? this.tagId;
    final known = {for (final tag in tags) tag.id};
    final targets = [
      for (final room in rooms)
        if (onPlatform(room, shownPlatform) && matchesRoomTag(room, shownTag, assignments, knownTags: known)) room,
    ];
    await _enqueue(targets, full: false, visible: true, bypassCooldown: true, alert: false);
  }

  /// Exact identities only: no expired selection, history-only room, or appended automation target.
  Future<FollowRefreshOutcome> refreshExact(
    Iterable<LiveRoom> selected, {
    bool bypassCooldown = true,
    bool Function()? cancelled,
    Future<void>? whenCancelled,
    bool Function(String identity)? admit,
    Future<bool> Function()? canStart,
  }) async {
    final keys = selected.map((room) => room.identityKey).toSet();
    if (keys.isEmpty || _disposed) return const FollowRefreshOutcome();
    if (_exactRequests >= 8) return const FollowRefreshOutcome(busy: true);
    // #323: Manual paged/scoped refresh immediately preempts any running
    // automatic or implicit full scan so paged refresh is never starved.
    _cancelAutoFullRefresh();
    _exactRequests++;
    _notify();
    try {
      final result = await _enqueue(
        const [],
        full: false,
        visible: true,
        bypassCooldown: bypassCooldown,
        alert: false,
        appendLiveTargets: false,
        cancelled: cancelled,
        whenCancelled: whenCancelled,
        admit: admit,
        canStart: canStart,
        resolveTargets: () => actualFollowRefreshTargetsFromStore(store, keys),
      );
      return result.forKeys(keys);
    } on Object {
      return const FollowRefreshOutcome(persisted: false);
    } finally {
      _exactRequests--;
      _notify();
    }
  }

  /// Legacy full refresh retains its automation targets; cancellation belongs to this caller only.
  Future<void> refreshAll({
    bool visible = true,
    bool bypassCooldown = true,
    bool alert = true,
    bool Function()? cancelled,
    Future<void>? whenCancelled,
  }) async {
    await _enqueue(
      rooms,
      full: true,
      visible: visible,
      bypassCooldown: bypassCooldown,
      alert: alert,
      cancelled: cancelled,
      whenCancelled: whenCancelled,
    );
  }

  /// The follows "开播提醒" covers ([liveAlertRooms]).
  List<LiveRoom> get liveAlertTargets => liveAlertRooms(
    rooms,
    chosen: store.settings.get(Settings.liveAlertTagIds),
    tags: tags,
    assignments: assignments,
    rooms: store.settings.get(Settings.liveAlertRoomKeys),
  );

  /// The recorder's task list after a change: its fresh checks of rooms go
  /// to "开播提醒" like a pass's rooms.
  void recorderChanged(List<RecordTask> tasks) {
    final alerts = liveAlerts;
    if (alerts == null || _disposed) return;
    final checked = alerts.recorderChecks(tasks);
    if (checked.isEmpty) return;
    alerts.observe(checked, covered: _covered());
  }

  Set<String> _covered() => {for (final room in liveAlertTargets) room.identityKey};

  /// The first check of every follow (started by [start]; the splash page
  /// waits for it a little, 3.x).
  Future<void> get firstCheck => _firstCheck;
  Future<void> _firstCheck = Future.value();

  Future<void> _verifyAll() async {
    verifying = true;
    _notify();
    try {
      final first = await _firstLoad.future;
      await _followsReady;
      if (_disposed) return;
      if (!store.settings.get(Settings.refreshFavoriteOnStart) || _pagedManualOnly) {
        if (_watchesLive) await _enqueue(const [], full: false, visible: false, bypassCooldown: false, alert: false);
        return;
      }
      // Read again only when the identity migration had follows to move;
      // otherwise the watched list is current.
      final all = first.any(LegacyRules.needsIdentityMigration) ? await store.follows.all() : rooms;
      if (_disposed) return;
      await _runCancellableAutoFull(targets: all, visible: true, bypassCooldown: true, alert: false);
    } on Object catch (error, stack) {
      _logError(error, stack);
    } finally {
      verifying = false;
      _notify();
    }
  }

  /// Runs one pass after the one running; a pass of every follow already
  /// running covers the new request (3.x coalesced with the startup pass).
  Future<FollowRefreshOutcome> _enqueue(
    List<LiveRoom> targets, {
    required bool full,
    required bool visible,
    required bool bypassCooldown,
    required bool alert,
    bool appendLiveTargets = true,
    bool Function()? cancelled,
    Future<void>? whenCancelled,
    bool Function(String identity)? admit,
    Future<bool> Function()? canStart,
    Future<List<LiveRoom>> Function()? resolveTargets,
  }) async {
    const cancelledResult = FollowRefreshOutcome(cancelled: true, persisted: false);
    var signalled = false;
    final stop = whenCancelled?.then<FollowRefreshOutcome>(
      (_) {
        signalled = true;
        return cancelledResult;
      },
      onError: (Object _, StackTrace _) {
        signalled = true;
        return cancelledResult;
      },
    );
    bool stopped() => _disposed || signalled || (cancelled?.call() ?? false);
    Future<FollowRefreshOutcome> wait(Future<FollowRefreshOutcome> running) async {
      final closing = Completer<void>();
      _disposeWaiters.add(closing);
      try {
        return await Future.any([running, closing.future.then((_) => cancelledResult), ?stop]);
      } finally {
        _disposeWaiters.remove(closing);
        if (!closing.isCompleted) closing.complete();
      }
    }

    Future<({List<LiveRoom> rooms, Map<String, List<RoomLiveOpenTicket>> tickets, String revision})> prepare({
      bool refreshFull = false,
    }) async => _withLiveOpenTargets(
      resolveTargets == null ? (refreshFull && full ? rooms : targets) : await resolveTargets(),
      appendMissing: appendLiveTargets,
    );
    var prepared = await prepare();
    if (stopped()) return cancelledResult;
    if (prepared.rooms.isEmpty) return const FollowRefreshOutcome();
    while (true) {
      for (var running = _running; running != null; running = _running) {
        final coveredKeys = _runningKeys;
        final coveredTickets = _runningTickets;
        final previous = await wait(running);
        if (stopped()) return cancelledResult;
        prepared = await prepare(refreshFull: true);
        if (prepared.rooms.isEmpty) return const FollowRefreshOutcome();
        if (canStart != null && !await canStart()) return cancelledResult;
        if (stopped()) return cancelledResult;
        final covered = prepared.rooms.every(
          (room) =>
              coveredKeys.contains(room.identityKey) &&
              previous.attemptedKeys.contains(room.identityKey) &&
              (prepared.tickets[room.identityKey] ?? const <RoomLiveOpenTicket>[]).every(
                (ticket) => coveredTickets[room.identityKey]?.contains((ticket.id, ticket.revision)) ?? false,
              ),
        );
        if (covered && !previous.cancelled) return previous;
      }
      if (stopped()) return cancelledResult;
      if (canStart != null && !await canStart()) return cancelledResult;
      if (stopped()) return cancelledResult;
      // The asynchronous guard may have yielded admission to another request.
      if (_running != null) continue;
      final pass = _pass(
        prepared.rooms,
        full: full,
        visible: visible,
        bypassCooldown: bypassCooldown,
        alert: alert,
        tickets: prepared.tickets,
        cancelled: stopped,
        admit: admit,
      );
      _running = pass;
      _runningKeys = prepared.rooms.map((room) => room.identityKey).toSet();
      _runningTickets = {
        for (final entry in prepared.tickets.entries)
          entry.key: <Object>{for (final ticket in entry.value) (ticket.id, ticket.revision)},
      };
      try {
        return await pass;
      } finally {
        if (identical(_running, pass)) {
          _running = null;
          _runningKeys = const {};
          _runningTickets = const {};
        }
      }
    }
  }

  Future<void> _runCancellableAutoFull({
    required bool visible,
    required bool bypassCooldown,
    required bool alert,
    List<LiveRoom>? targets,
  }) async {
    _cancelAutoFullRefresh();
    final stop = _autoFullStop = Completer<void>();
    try {
      await _enqueue(
        targets ?? rooms,
        full: true,
        visible: visible,
        bypassCooldown: bypassCooldown,
        alert: alert,
        cancelled: () => stop.isCompleted,
        whenCancelled: stop.future,
      );
    } finally {
      if (identical(_autoFullStop, stop)) _autoFullStop = null;
      if (!stop.isCompleted) stop.complete();
    }
  }

  Future<FollowRefreshOutcome> _pass(
    List<LiveRoom> targets, {
    required bool full,
    required bool visible,
    required bool bypassCooldown,
    required bool alert,
    required Map<String, List<RoomLiveOpenTicket>> tickets,
    required bool Function() cancelled,
    bool Function(String identity)? admit,
  }) async {
    refreshing = true;
    if (visible) progress.value = 0;
    refreshProgress.value = (checked: 0, total: targets.length);
    _notify();
    FollowRefreshResult? result;
    try {
      result = await refresher.refresh(
        targets,
        concurrency: store.settings.get(Settings.maxConcurrentRefresh),
        bypassCooldown: bypassCooldown,
        cancelled: cancelled,
        admit: admit,
        onVerified: (room, at) => _verified(room, at, tickets),
        onProgress: (done, total) {
          if (_disposed) return;
          refreshProgress.value = (checked: done, total: total);
          if (visible) progress.value = total == 0 ? 1 : done / total;
        },
      );
      if (cancelled()) {
        return FollowRefreshOutcome(
          cancelled: true,
          persisted: false,
          attemptedKeys: result.rooms.map((room) => room.identityKey).toSet(),
          failedKeys: result.failedKeys,
        );
      }
      if (_backgroundOn) liveAlerts?.tracker.adopt((await liveAlertBackground?.file.read())?.states ?? const {});
      if (cancelled()) return const FollowRefreshOutcome(cancelled: true, persisted: false);
      liveAlerts?.observe(result.rooms, covered: _covered(), quiet: !alert);
      if (_backgroundOn) _track(_writeWatch());
      lastFailed = result.failed;
      if (result.rooms.isNotEmpty) await store.follows.update(result.rooms);
      if (full) lastFullRefreshAt = _now();
      if (!_disposed && targets.isNotEmpty) {
        refreshProgress.value = (checked: targets.length, total: targets.length);
      }
      return FollowRefreshOutcome(
        attemptedKeys: result.rooms.map((room) => room.identityKey).toSet(),
        failedKeys: result.failedKeys,
      );
    } on Object catch (error, stack) {
      _logError(error, stack);
      return FollowRefreshOutcome(
        persisted: false,
        attemptedKeys: result?.rooms.map((room) => room.identityKey).toSet() ?? const {},
        failedKeys: result?.failedKeys ?? const {},
      );
    } finally {
      refreshing = false;
      if (!_disposed) {
        progress.value = null;
        refreshProgress.value = null;
      }
      _notify();
    }
  }

  void _reselected() {
    if (refreshing || _pagedManualOnly || !store.settings.get(Settings.refreshFavoriteOnReselect)) return;
    unawaited(refreshVisible());
  }

  void _resumed() {
    if (_pagedManualOnly || !store.settings.get(Settings.refreshFavoriteOnResume)) return;
    final last = lastFullRefreshAt;
    if (last != null && _now().difference(last) < HomeSignals.resumeRefreshAfter) return;
    unawaited(_runCancellableAutoFull(visible: true, bypassCooldown: true, alert: true));
  }

  void _settingChanged(Setting<Object> setting) {
    if (setting == Settings.autoRefreshFavorite ||
        setting == Settings.autoRefreshInterval ||
        setting == Settings.liveAlertEnabled) {
      if (setting == Settings.liveAlertEnabled && !(liveAlerts?.enabled ?? false)) liveAlerts?.tracker.forget();
      if (setting == Settings.autoRefreshFavorite && !store.settings.get(Settings.autoRefreshFavorite)) {
        _cancelAutoFullRefresh();
      }
      _scheduleAutoRefresh();
      if (setting == Settings.autoRefreshFavorite && store.settings.get(Settings.autoRefreshFavorite)) {
        _liveOpenTargetsChanged();
      }
      _track(_syncBackground());
    } else if (setting == Settings.refreshFavoriteOnStart && !store.settings.get(Settings.refreshFavoriteOnStart)) {
      _cancelAutoFullRefresh();
    } else if (setting == Settings.favoritePagingMode && _pagedManualOnly) {
      _cancelAutoFullRefresh();
    } else if (setting == Settings.liveAlertBackground ||
        setting == Settings.liveAlertTagIds ||
        setting == Settings.liveAlertRoomKeys) {
      _track(_syncBackground());
    } else if (setting == Settings.preferRealOnlineCounts ||
        setting == Settings.realOnlinePlatforms ||
        setting == Settings.hotAreasList) {
      _notify();
    }
  }

  /// "关注自动刷新" checks every follow at its interval; without it, the
  /// alerts check only the follows they cover, every
  /// [liveAlertCheckInterval]; with neither nothing runs (V01.1 L2).
  void _scheduleAutoRefresh() {
    _autoRefresh?.cancel();
    _autoRefresh = null;
    if (store.settings.get(Settings.autoRefreshFavorite)) {
      final minutes = store.settings.get(Settings.autoRefreshInterval);
      _autoRefresh = Timer.periodic(Duration(minutes: minutes), (_) {
        if (!store.settings.get(Settings.autoRefreshFavorite)) return;
        unawaited(_runCancellableAutoFull(visible: false, bypassCooldown: false, alert: true));
      });
    } else {
      _cancelAutoFullRefresh();
      if (liveAlerts?.enabled ?? false) {
        _autoRefresh = Timer.periodic(
          liveAlertCheckInterval,
          (_) => unawaited(_enqueue(liveAlertTargets, full: false, visible: false, bypassCooldown: false, alert: true)),
        );
      }
    }
  }

  /// Whether the background check runs (O01.2): "开播提醒" and "后台也检查"
  /// on, where there is one.
  bool get _backgroundOn =>
      liveAlertBackground != null && (liveAlerts?.enabled ?? false) && store.settings.get(Settings.liveAlertBackground);

  final Set<Future<void>> _backgroundWork = {};

  void _track(Future<void> work) {
    _backgroundWork.add(work);
    unawaited(work.whenComplete(() => _backgroundWork.remove(work)));
  }

  /// Completes once every write of the background check's file started so
  /// far is done (tests: a write still under way would land after the test
  /// moved its clock on).
  @visibleForTesting
  Future<void> backgroundSettled() async {
    while (_backgroundWork.isNotEmpty) {
      await Future.wait(_backgroundWork.toList());
    }
  }

  /// Turns the background check on or off to match the settings; on, the
  /// shared file gets the covered follows now; off, it goes.
  Future<void> _syncBackground() async {
    final background = liveAlertBackground;
    if (background == null || _disposed) return;
    final on = _backgroundOn;
    try {
      await background.schedule(on: on);
      if (on) {
        await _firstLoad.future;
        await _writeWatch();
      } else {
        await background.file.clear();
      }
    } on Object catch (error, stack) {
      _logError(error, stack);
    }
  }

  /// Writes the covered follows, what is known of them and when the app
  /// checks next (its timer, give or take [LiveAlertBackground.grace]).
  Future<void> _writeWatch() async {
    final background = liveAlertBackground;
    final alerts = liveAlerts;
    if (background == null || alerts == null || _disposed || !_backgroundOn) return;
    // What the background check wrote meanwhile is newer: kept, not
    // overwritten by an older state of this app.
    try {
      alerts.tracker.adopt((await background.file.read())?.states ?? const {});
    } on Object catch (error, stack) {
      _logError(error, stack);
    }
    if (_disposed || !_backgroundOn) return;
    final targets = liveAlertTargets;
    final keys = {for (final room in targets) room.identityKey};
    final interval = store.settings.get(Settings.autoRefreshFavorite)
        ? Duration(minutes: store.settings.get(Settings.autoRefreshInterval))
        : liveAlertCheckInterval;
    try {
      await background.file.write(
        LiveAlertWatch(
          rooms: targets,
          names: {for (final room in targets) room.identityKey: background.nameOf(room)},
          states: {
            for (final MapEntry(:key, :value) in alerts.tracker.states.entries)
              if (keys.contains(key)) key: value,
          },
          texts: background.texts(),
          nextCheck: _now().add(interval + LiveAlertBackground.grace),
        ),
      );
    } on Object catch (error, stack) {
      _logError(error, stack);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// The follows could not be read: show the empty page instead of the
  /// skeleton and let the start check end.
  void _followsFailed(Object error, StackTrace stack) {
    _logError(error, stack);
    loaded = true;
    if (!_firstLoad.isCompleted) _firstLoad.complete(rooms);
    _notify();
  }

  void _logError(Object error, [StackTrace? stack]) =>
      log('Follows failed', name: 'FavoritePage', error: error, stackTrace: stack);

  @override
  void dispose() {
    _disposed = true;
    _sortEpoch++;
    unawaited(_sortJournal?.cancel());
    _cancelAutoFullRefresh();
    final categoryStop = _categoryStop;
    if (categoryStop != null && !categoryStop.isCompleted) categoryStop.complete();
    for (final waiter in _disposeWaiters.toList()) {
      if (!waiter.isCompleted) waiter.complete();
    }
    _disposeWaiters.clear();
    _autoRefresh?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    HomeSignals.favoritesReselected.removeListener(_reselected);
    HomeSignals.resumedAfterBackground.removeListener(_resumed);
    progress.dispose();
    refreshProgress.dispose();
    requestedGroup.dispose();
    super.dispose();
  }
}
