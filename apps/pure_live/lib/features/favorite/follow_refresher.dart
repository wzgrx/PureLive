import 'dart:async';
import 'dart:developer';

import 'package:live_core/live_core.dart';

/// What one refresh pass found: the rooms to write back (fresh details, and
/// the stored room marked pending where the request failed) and how many
/// requests failed.
final class FollowRefreshResult {
  /// Creates the result.
  const new({required this.rooms, required this.failed, this.failedKeys = const {}, this.cancelled = false});

  /// Rooms for `FollowStore.update`, which merges each into the stored one
  /// (`LiveRoom.mergeFrom`: an empty or placeholder name, title or cover
  /// keeps the stored value).
  final List<LiveRoom> rooms;

  /// Requests that failed or timed out.
  final int failed;

  /// Exact failed identities for a caller joining a larger pass.
  final Set<String> failedKeys;

  /// No further requests or observations were admitted after cancellation.
  final bool cancelled;
}

/// Refreshes followed rooms (3.x `FavoriteController._refreshRoomDetails`):
/// bounded batches where supported, at most `concurrency` workers, one adapter per
/// platform, a time limit per request, and a pause of [cooldown] for a room
/// whose last request failed unless the caller bypasses it.
///
/// A failed request keeps the stored room with its state pending
/// (`LiveRoom.pendingAfterError`; 3.x reset it to offline-looking
/// `status: false`). Rooms of retired platforms, and of platforms without
/// an adapter in this build (I03.2 c6), are not requested and stay as
/// stored.
final class FollowRefresher {
  /// Creates the refresher over [sites].
  new({
    required this.sites,
    this.timeout = const Duration(seconds: 10),
    this.cooldown = const Duration(minutes: 5),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// The platforms.
  final SiteRegistry sites;

  /// The limit of one request (3.x `_roomRefreshTimeout`).
  final Duration timeout;

  /// How long a failed room is skipped by passes that honour it (3.x
  /// `_refreshFailureRetryAfter`).
  final Duration cooldown;

  final DateTime Function() _now;
  final Map<String, DateTime> _failedAt = {};

  /// Refreshes [rooms]; [onProgress] is called after each request with the
  /// number done and the total, [cancelled] is checked before each request.
  Future<FollowRefreshResult> refresh(
    List<LiveRoom> rooms, {
    required int concurrency,
    bool bypassCooldown = false,
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
    bool Function(String identity)? admit,
    void Function(LiveRoom room, DateTime checkedAt)? onVerified,
  }) async {
    final now = _now();
    final seen = <String>{};
    final queue = [
      for (final room in rooms)
        if (seen.add(room.identityKey) &&
            (admit?.call(room.identityKey) ?? true) &&
            !SiteIds.isRetired(room.platform) &&
            sites.maybeOf(room.platform) != null &&
            (bypassCooldown || !(now.difference(_failedAt[room.identityKey] ?? DateTime(0)) < cooldown)))
          room,
    ];
    final grouped = <String, List<LiveRoom>>{};
    final jobs = <List<LiveRoom>>[];
    for (final room in queue) {
      final site = sites.maybeOf(room.platform);
      if (site is! LiveSiteFollowBatchRefresher) {
        jobs.add([room]);
        continue;
      }
      final size = site is LiveSiteFollowBatchPolicy
          ? (site! as LiveSiteFollowBatchPolicy).maxFollowBatchSize?.clamp(2, 1000)
          : 20;
      final group = grouped.putIfAbsent(room.platform, () => [])..add(room);
      if (size != null && group.length >= size) {
        jobs.add(group);
        grouped.remove(room.platform);
      }
    }
    jobs.addAll(grouped.values);
    final results = <LiveRoom>[];
    var failed = 0;
    final failedKeys = <String>{};
    var done = 0;
    var next = 0;
    void report(LiveRoom requested, LiveRoom? fresh) {
      if ((cancelled?.call() ?? false) || !(admit?.call(requested.identityKey) ?? true)) return;
      if (fresh == null) {
        failed++;
        failedKeys.add(requested.identityKey);
        results.add(requested.pendingAfterError());
      } else {
        _failedAt.remove(requested.identityKey);
        results.add(fresh);
        onVerified?.call(fresh, _now());
      }
      onProgress?.call(++done, queue.length);
    }

    Future<void> worker() async {
      while (next < jobs.length && !(cancelled?.call() ?? false)) {
        final group = jobs[next++].where((room) => admit?.call(room.identityKey) ?? true).toList();
        if (group.isEmpty) continue;
        final site = sites.maybeOf(group.first.platform);
        if (group.length > 1 && site is LiveSiteFollowBatchRefresher) {
          var answers = const <String, LiveRoom>{};
          try {
            answers = await (site! as LiveSiteFollowBatchRefresher).refreshFollowBatch(group).timeout(timeout);
          } on Object {
            /* Missing rooms fall back within the same bounded worker pool. */
          }
          if (cancelled?.call() ?? false) return;
          for (final room in group) {
            if (!(admit?.call(room.identityKey) ?? true)) continue;
            final answer = answers[room.identityKey];
            if (answer != null && answer.hasSameIdentity(room)) {
              report(room, answer.withAudienceFallbackFrom(room));
            } else {
              jobs.add([room]);
            }
          }
        } else {
          final room = group.single;
          report(
            room,
            await _load(
              room,
              cancelled: () => (cancelled?.call() ?? false) || !(admit?.call(room.identityKey) ?? true),
            ),
          );
        }
      }
    }

    await Future.wait([for (var i = 0; i < concurrency.clamp(1, 20); i++) worker()]);
    return FollowRefreshResult(
      rooms: results,
      failed: failed,
      failedKeys: failedKeys,
      cancelled: cancelled?.call() ?? false,
    );
  }

  Future<LiveRoom?> _load(LiveRoom room, {bool Function()? cancelled}) async {
    final site = sites.maybeOf(room.platform);
    if (site == null) return null;
    try {
      final operation = site is LiveSiteRoomRefresher
          ? (site as LiveSiteRoomRefresher).getRoomDetailForRefresh(roomId: room.roomId)
          : site.getRoomDetail(roomId: room.roomId);
      final detail = await operation.timeout(timeout);
      if (cancelled?.call() ?? false) return null;
      _failedAt.remove(room.identityKey);
      return bindToFollow(room, detail).withAudienceFallbackFrom(room);
    } on Object catch (error) {
      if (cancelled?.call() ?? false) return null;
      _failedAt[room.identityKey] = _now();
      log('Follow refresh failed: ${room.identityKey}', name: 'FavoritePage', error: error);
      return null;
    }
  }
}

/// [detail] under [follow]'s identity: a platform may answer with another
/// id for the same room (3.x `bindFavoriteRefreshResultToRequest`), which
/// the merge into the stored follow and its tags would otherwise ignore.
LiveRoom bindToFollow(LiveRoom follow, LiveRoom detail) => detail.hasSameIdentity(follow)
    ? detail
    : LiveRoom.fromJson({...detail.toJson(), 'platform': follow.platform, 'roomId': follow.roomId});
