import 'dart:collection';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/favorite/favorite_rules.dart';

/// One caller's real metadata result; an empty/busy/cancelled request is not success.
final class FollowRefreshOutcome {
  /// Creates a result without retaining request URLs or transport context.
  const new({
    this.attemptedKeys = const {},
    this.failedKeys = const {},
    this.cancelled = false,
    this.persisted = true,
    this.busy = false,
  });

  /// Follow identities actually attempted in the pass.
  final Set<String> attemptedKeys;

  /// Exact identities whose metadata request failed.
  final Set<String> failedKeys;

  /// The owner stopped before applying all results.
  final bool cancelled;

  /// Metadata writes reached the follow store.
  final bool persisted;

  /// The finite request queue refused admission explicitly.
  final bool busy;

  /// At least one requested identity was attempted by an admitted owner.
  bool get executed => attemptedKeys.isNotEmpty && !cancelled && !busy;

  /// Restricts a shared pass result to one caller's identities.
  FollowRefreshOutcome forKeys(Set<String> keys) => FollowRefreshOutcome(
    attemptedKeys: attemptedKeys.intersection(keys),
    failedKeys: failedKeys.intersection(keys),
    cancelled: cancelled,
    persisted: persisted,
    busy: busy,
  );
}

/// A selected snapshot cannot cause requests for rooms no longer followed.
List<LiveRoom> actualFollowRefreshTargets(Iterable<LiveRoom> follows, Set<String> keys) => [
  for (final room in follows)
    if (keys.contains(room.identityKey)) room,
];

/// One fresh local-data snapshot reused for a union of due plans.
final class FollowRefreshContext {
  /// Creates a local snapshot without a network request.
  const new({required this.follows, required this.tags, required this.assignments, required this.views});

  /// Actual current follows, not a page's stale or history-only objects.
  final List<LiveRoom> follows;

  /// Current known tags, needed for the established untagged semantics.
  final List<StoreTag> tags;

  /// Local memberships.
  final Map<String, List<String>> assignments;

  /// Current enabled/revisioned saved definitions.
  final List<FollowRefreshView> views;
}

/// Loads a bounded metadata context once for many task selectors.
Future<FollowRefreshContext> loadFollowRefreshContext(LiveStore store) async {
  final follows = await store.follows.all();
  final tags = await store.tags.all();
  final assignments = await store.tags.assignments();
  final state = await store.followRefresh.read();
  return FollowRefreshContext(follows: follows, tags: tags, assignments: assignments, views: state.views);
}

/// Missing/changed definitions and deleted tags never turn into an all filter.
bool followRefreshReferencesValid(FollowRefreshScope scope, Iterable<FollowRefreshView> views, Set<String> knownTags) {
  if (!scope.valid) return false;
  if (scope.platform.isNotEmpty && !SiteIds.isSupported(scope.platform)) return false;
  var tags = scope.tagIds;
  if (scope.kind == 'view') {
    final view = views
        .where((value) => value.id == scope.viewId && value.revision == scope.viewRevision && value.enabled)
        .firstOrNull;
    if (view == null || !view.valid) return false;
    tags = view.tagIds;
  }
  return tags.every((tag) => tag == untaggedTag || knownTags.contains(tag));
}

/// Pure dispatch resolution. Null is invalid; an empty list is a valid zero match.
List<LiveRoom>? resolveFollowRefreshContext(FollowRefreshContext context, FollowRefreshScope scope) {
  final known = context.tags.map((tag) => tag.id).toSet();
  if (!followRefreshReferencesValid(scope, context.views, known)) return null;
  if (scope.kind == 'all') return List.of(context.follows);
  if (scope.kind == 'keys') return actualFollowRefreshTargets(context.follows, scope.keys.toSet());
  var selectedTags = scope.tagIds;
  var query = scope.query;
  if (scope.kind == 'view') {
    final view = context.views.singleWhere((value) => value.id == scope.viewId);
    selectedTags = view.tagIds;
    query = view.query;
  }
  final normalized = query.trim().toLowerCase();
  final seen = <String>{};
  return [
    for (final room in context.follows)
      if ((scope.platform.isEmpty || room.platform == scope.platform) &&
          (scope.group == 'all' || groupOf(room).name == scope.group) &&
          (selectedTags.isEmpty ||
              selectedTags.any((tag) => matchesRoomTag(room, tag, context.assignments, knownTags: known))) &&
          (normalized.isEmpty ||
              '${room.nick}\n${room.title}\n${room.roomId}\n${room.platform}'.toLowerCase().contains(normalized)) &&
          seen.add(room.identityKey))
        room,
  ];
}

/// Public preview/dispatch helper; it never fetches a platform or writes follows.
Future<List<LiveRoom>?> resolveFollowRefreshScope(LiveStore store, FollowRefreshScope scope) async =>
    resolveFollowRefreshContext(await loadFollowRefreshContext(store), scope);

/// Revalidates a queued exact selection from the writer's current follow table.
Future<List<LiveRoom>> actualFollowRefreshTargetsFromStore(LiveStore store, Set<String> keys) async =>
    actualFollowRefreshTargets(await store.follows.all(), keys);
