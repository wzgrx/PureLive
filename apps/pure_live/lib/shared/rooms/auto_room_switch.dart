import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/rooms/auto_room_fallback.dart';

/// Room reservations shared by the cells of one multi-view.
final class AutoRoomSwitchGroup {
  final Map<Object, String> _rooms = {};

  /// Whether another cell already owns [room].
  bool available(Object owner, LiveRoom room) =>
      !_rooms.entries.any((entry) => entry.key != owner && entry.value == room.identityKey);

  /// Claims a room synchronously, before another asynchronous lookup finishes.
  void claim(Object owner, LiveRoom room) => _rooms[owner] = room.identityKey;

  /// Releases a removed cell.
  void release(Object owner) => _rooms.remove(owner);
}

/// Opt-in, bounded switching through freshly confirmed online follows.
///
/// Existing player recovery always runs first. Network-loss errors continue
/// probing in PlaybackSession and therefore never trigger this scheduler.
/// A failed candidate is tried once until playback stays healthy for 30 seconds
/// or the user chooses a room or toggles the setting. No polling starts after
/// the candidate list is exhausted.
final class AutoRoomSwitch {
  /// Creates a scheduler for one room page or multi-view cell.
  new({
    required this.store,
    required this.siteOf,
    required this.onSwitch,
    required this.maySwitch,
    this.onRefresh,
    this.onExhausted,
    AutoRoomSwitchGroup? group,
    this.lookupTimeout = const Duration(seconds: 10),
    math.Random? random,
  }) : _group = group ?? AutoRoomSwitchGroup(),
       _random = random ?? math.Random() {
    _settings = store.settings.changes.listen((key) {
      if (key != Settings.autoSwitchLiveFollows &&
          key != Settings.autoSwitchProbeAllFollows &&
          key != Settings.autoSwitchFallback &&
          key != Settings.autoSwitchCandidateLimit) {
        return;
      }
      _cancel();
      _resetConfirmations();
      _attempted.clear();
      _exhausted = false;
      _evaluate();
    });
    _followChanges = store.follows.watchAll().listen(_followsChanged, onError: (Object _, StackTrace _) {});
    _queueChanges = store.savedRoomQueue.watch().listen(_queueChanged, onError: (Object _, StackTrace _) {});
    _preferenceChanges = store.roomListPreferences.watch().listen((preferences) {
      final signature = jsonEncode([
        preferences.primary.toJson(),
        preferences.secondary.toJson(),
        preferences.specialTagId,
      ]);
      final before = _preferenceSignature;
      _preferenceSignature = signature;
      if (_disposed || before == null || before == signature) return;
      _cancel();
      _resetConfirmations();
      _attempted.clear();
      _exhausted = false;
      _evaluate();
    }, onError: (Object _, StackTrace _) {});
  }

  /// Local follows and the opt-in preference.
  final LiveStore store;

  /// Platform adapter lookup.
  final LiveSite? Function(String platform) siteOf;

  /// Replaces this room without changing the surrounding layout or audio focus.
  final void Function(LiveRoom room) onSwitch;

  /// The owning page's lifecycle and background-play policy.
  final bool Function() maySwitch;

  /// Reloads the current room before replacing it after exhausted recovery.
  final Future<void> Function()? onRefresh;

  /// Called once when this round has no usable candidate.
  final void Function()? onExhausted;

  /// Maximum time for one database or platform lookup.
  final Duration lookupTimeout;

  final AutoRoomSwitchGroup _group;
  final math.Random _random;
  final Object _owner = Object();
  final Set<String> _attempted = {};
  String? _checking;
  late final StreamSubscription<Setting<Object>> _settings;
  late final StreamSubscription<List<LiveRoom>> _followChanges;
  late final StreamSubscription<List<LiveRoom>> _queueChanges;
  late final StreamSubscription<RoomListPreferencesSnapshot> _preferenceChanges;
  String? _preferenceSignature;
  Set<String>? _knownOnline;
  List<String>? _knownQueue;

  /// Each level makes at most this many detail requests per round.
  static const maxCandidateChecks = 20;

  int _budget(int available) {
    final value = store.settings.get(Settings.autoSwitchCandidateLimit);
    return value == 0 ? available : value;
  }

  // Public recommendation/category sources supply a finite page, never an
  // unbounded platform crawl when the user chooses all current candidates.
  int get _pageBudget {
    final value = store.settings.get(Settings.autoSwitchCandidateLimit);
    return value == 0 ? 100 : value.clamp(1, 100);
  }

  void _followsChanged(List<LiveRoom> rooms) {
    final online = {
      for (final room in rooms)
        if (room.isLiveNow) room.identityKey,
    };
    final before = _knownOnline;
    _knownOnline = online;
    if (before == null || _disposed) return;
    final fresh = online.difference(before);
    if (fresh.isEmpty) return;
    _attempted.removeAll(fresh);
    _exhausted = false;
    _evaluate();
  }

  void _queueChanged(List<LiveRoom> rooms) {
    final keys = rooms.map((r) => r.identityKey).toList();
    final before = _knownQueue;
    _knownQueue = keys;
    if (_disposed ||
        before == null ||
        AutoRoomFallback.fromJson(store.settings.get(Settings.autoSwitchFallback)).mode != AutoRoomFallbackMode.queue) {
      return;
    }
    if (keys.length == before.length &&
        List.generate(keys.length, (i) => keys[i] == before[i]).every((equal) => equal)) {
      return;
    }
    _attempted.removeAll(keys.toSet().difference(before.toSet()));
    _cancel();
    _exhausted = false;
    _evaluate();
  }

  Timer? _pending;
  Timer? _healthy;
  Timer? _retryDelay;
  int _refreshes = 0;
  LiveRoom? _room;
  PlaybackState _playback = const PlaybackState();
  bool _resolving = true;
  bool _unavailable = false;
  bool _replay = false;
  bool _held = false;
  bool _suspended = false;
  bool _exhausted = false;
  bool _searching = false;
  bool _disposed = false;
  int _epoch = 0;

  /// A round stopped after trying every available online follow.
  bool get exhausted => _exhausted;

  /// Binds a new room; explicit user choices start a fresh round.
  void setRoom(LiveRoom room, {bool automatic = false}) {
    if (!automatic || _room?.identityKey != room.identityKey) _resetConfirmations();
    _cancel();
    _healthy?.cancel();
    _healthy = null;
    _room = room;
    _playback = const PlaybackState();
    _resolving = true;
    _unavailable = false;
    _replay = false;
    _held = false;
    if (!automatic) {
      _attempted.clear();
      _exhausted = false;
    }
    _group.claim(_owner, room);
  }

  /// Supplies actual controller and player state, never inferred UI text.
  void update({
    required LiveRoom room,
    required PlaybackState playback,
    required bool resolving,
    required bool unavailable,
    bool replay = false,
  }) {
    if (_disposed) return;
    _room = room;
    _group.claim(_owner, room);
    _playback = playback;
    _resolving = resolving;
    _unavailable = unavailable;
    _replay = replay;
    if (playback.status == PlaybackStatus.paused ||
        (playback.status == PlaybackStatus.stopped && !resolving && !unavailable && !room.isExplicitlyOfflineNow)) {
      _held = true;
    } else if (playback.status == PlaybackStatus.opening || playback.status == PlaybackStatus.playing) {
      _held = false;
    }
    if (store.settings.get(Settings.autoSwitchLiveFollows) &&
        playback.status == PlaybackStatus.playing &&
        room.isLiveNow &&
        !replay &&
        !unavailable) {
      _healthy ??= Timer(const Duration(seconds: 30), () {
        _healthy = null;
        _attempted.clear();
        _exhausted = false;
        _refreshes = 0;
      });
    } else {
      _healthy?.cancel();
      _healthy = null;
    }
    _evaluate();
  }

  /// Pauses candidate lookups while another page temporarily owns playback.
  void suspend({required bool value}) {
    _suspended = value;
    _evaluate();
  }

  /// Empties a reusable cell and releases its reservation.
  void clear() {
    _resetConfirmations();
    _cancel();
    _healthy?.cancel();
    _healthy = null;
    _room = null;
    _attempted.clear();
    _exhausted = false;
    _group.release(_owner);
  }

  bool get _eligible {
    final room = _room;
    if (_disposed || _suspended || _held || _resolving || _exhausted || room == null) return false;
    if (!store.settings.get(Settings.autoSwitchLiveFollows) || !maySwitch()) return false;
    if (_replay || room.catchUp.isActive || _playback.onDemand || room.effectiveLiveStatus == LiveStatus.replay) {
      return false;
    }
    if (_playback.status == PlaybackStatus.paused || _playback.recovering) return false;
    if (_playback.error case PlayerException(code: networkLostCode)) return false;
    return room.isExplicitlyOfflineNow || _unavailable || _playback.status == PlaybackStatus.error;
  }

  void _evaluate() {
    if (!_eligible) {
      _cancel();
    } else if (!_searching && _pending == null && _retryDelay == null) {
      // Avoid replacing widgets inside a synchronous controller notification.
      _pending = Timer(const Duration(seconds: 1), () {
        _pending = null;
        if (!_eligible) return;
        if (onRefresh != null && _refreshes < 2) {
          _refreshCurrent();
        } else {
          unawaited(_next());
        }
      });
    }
  }

  void _cancel() {
    if (_checking case final identity?) _attempted.remove(identity);
    _checking = null;
    _epoch++;
    _pending?.cancel();
    _pending = null;
    _searching = false;
  }

  void _resetConfirmations() {
    _retryDelay?.cancel();
    _retryDelay = null;
    _refreshes = 0;
  }

  void _refreshCurrent() {
    _refreshes++;
    // A full reload may finish before native playback starts. Give it time.
    _retryDelay = Timer(const Duration(seconds: 20), () {
      _retryDelay = null;
      _evaluate();
    });
    unawaited(
      Future<void>.sync(onRefresh!).catchError((Object _) {
        // Failed confirmation is not evidence that a broadcast ended.
      }),
    );
  }

  bool _current(int epoch) => epoch == _epoch && _eligible;

  Future<void> _next() async {
    final epoch = ++_epoch;
    _searching = true;
    final current = _room!;
    _attempted.add(current.identityKey);
    try {
      final follows = await store.follows.all().timeout(lookupTimeout);
      if (!_current(epoch)) return;
      final at = follows.indexWhere(current.hasSameIdentity);
      final ordered = at < 0 ? follows : [...follows.skip(at + 1), ...follows.take(at + 1)];
      final probeAll = store.settings.get(Settings.autoSwitchProbeAllFollows);
      final fallback = AutoRoomFallback.fromJson(store.settings.get(Settings.autoSwitchFallback));
      final preferences = await store.roomListPreferences.read().timeout(lookupTimeout);
      final knownTags = {for (final tag in await store.tags.all().timeout(lookupTimeout)) tag.id};
      final assignments = await store.tags.assignments().timeout(lookupTimeout);
      if (!_current(epoch)) return;
      // Every source shares the same attempt/reservation identities. Secondary
      // candidates are fetched only after primary follows actually run out.
      for (final secondary in [false, true]) {
        if (!_current(epoch)) return;
        final preference = secondary ? preferences.secondary : preferences.primary;
        final source = secondary ? await _secondary(fallback, prioritized: !preference.isEmpty) : ordered;
        if (!_current(epoch)) return;
        final candidates = rankRoomCandidates(
          source,
          preference,
          assignments: assignments,
          knownTags: knownTags,
          specialTagId: preferences.specialTagId,
        );
        var checked = 0;
        for (final candidate in candidates) {
          if (!_current(epoch)) return;
          if ((!secondary && !probeAll && !candidate.isLiveNow) ||
              _attempted.contains(candidate.identityKey) ||
              !_group.available(_owner, candidate)) {
            continue;
          }
          final site = siteOf(candidate.platform);
          if (site == null) continue;
          if (checked++ >= _budget(candidates.length)) break;
          _attempted.add(candidate.identityKey);
          _checking = candidate.identityKey;
          LiveRoom detail;
          try {
            detail = await site.getRoomDetail(roomId: candidate.roomId).timeout(lookupTimeout);
          } on TimeoutException {
            if (epoch == _epoch) _checking = null;
            // A slow room must not hide later eligible rooms in this finite round.
            continue;
          } on Object {
            if (epoch == _epoch) _checking = null;
            continue;
          }
          if (!_current(epoch)) return;
          if (!detail.isLiveNow ||
              detail.isRestricted ||
              detail.platform != site.id ||
              !_group.available(_owner, detail)) {
            _checking = null;
            continue;
          }
          // A deleted follow or queue reference cannot win a pending lookup.
          final retained = !secondary
              ? await store.follows.contains(candidate).timeout(lookupTimeout)
              : fallback.mode != AutoRoomFallbackMode.queue ||
                    (await store.savedRoomQueue.all().timeout(lookupTimeout)).any(candidate.hasSameIdentity);
          if (!_current(epoch)) return;
          _checking = null;
          if (!retained || !_group.available(_owner, detail)) continue;
          detail = detail.fillFromDetail(candidate);
          _attempted.add(detail.identityKey);
          _group.claim(_owner, detail);
          onSwitch(detail);
          return;
        }
      }
      if (_current(epoch)) {
        _exhausted = true;
        onExhausted?.call();
      }
    } on Object {
      if (_current(epoch)) {
        _exhausted = true;
        onExhausted?.call();
      }
    } finally {
      if (epoch == _epoch) {
        _checking = null;
        _searching = false;
      }
    }
  }

  Future<List<LiveRoom>> _secondary(AutoRoomFallback source, {bool prioritized = false}) async {
    // An explicitly configured preference may rank one finite source page
    // before the detail budget; the empty default preserves the old page size.
    final pageBudget = prioritized ? 100 : _pageBudget;
    switch (source.mode) {
      case AutoRoomFallbackMode.stop:
        return const [];
      case AutoRoomFallbackMode.queue:
        return await store.savedRoomQueue.all().timeout(lookupTimeout);
      case AutoRoomFallbackMode.popular:
        final found =
            await (siteOf(source.platform)?.getRecommendRooms(pageSize: pageBudget) ?? Future.syncValue(<LiveRoom>[]))
                .timeout(lookupTimeout);
        return found.take(pageBudget).toList()..shuffle(_random);
      case AutoRoomFallbackMode.category:
        final site = siteOf(source.platform);
        final area = source.area;
        if (site == null || area == null) return const [];
        final found = await site.getCategoryRooms(area, pageSize: pageBudget).timeout(lookupTimeout);
        return found.take(pageBudget).toList()..shuffle(_random);
    }
  }

  /// Cancels pending work; late platform responses cannot replace another room.
  void dispose() {
    _disposed = true;
    _cancel();
    _healthy?.cancel();
    unawaited(_settings.cancel());
    unawaited(_followChanges.cancel());
    unawaited(_queueChanges.cancel());
    unawaited(_preferenceChanges.cancel());
    _resetConfirmations();
    _group.release(_owner);
  }
}
