import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/app/services.dart';

/// Presentation configuration shared across shells, independent of refresh jobs.
final StreamProvider<RoomListPreferencesSnapshot> roomListPreferencesProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(storeProvider).roomListPreferences.watch(),
);

final StreamProvider<Map<String, int>> _dates = StreamProvider.autoDispose((ref) {
  final store = ref.watch(storeProvider);
  return store.database.watch({StoreTables.meta}, store.roomListPreferences.followedAt);
});
final StreamProvider<List<StoreTag>> _tags = StreamProvider.autoDispose(
  (ref) => ref.watch(storeProvider).tags.watchAll(),
);
final StreamProvider<Map<String, List<String>>> _assignments = StreamProvider.autoDispose(
  (ref) => ref.watch(storeProvider).tags.watchAssignments(),
);
final StreamProviderFamily<Map<String, Duration>, RoomListSurface> _durations = StreamProvider.autoDispose.family((
  ref,
  surface,
) {
  final store = ref.watch(storeProvider);
  final history = surface == RoomListSurface.history;
  return store.database.watch(
    {StoreTables.watchJournal, if (history) StoreTables.history else StoreTables.follows},
    () async {
      final rooms = history ? await store.history.all() : await store.follows.all();
      return await store.watchJournal.closedObservationDurations(rooms);
    },
  );
});

/// The explicitly selected order, defaulting to the original projection.
RoomListOrder roomListOrderOf(WidgetRef ref, RoomListSurface surface) =>
    (ref.watch(roomListPreferencesProvider).value ?? const RoomListPreferencesSnapshot()).orderFor(surface);

/// One list-level projection after filtering. Metrics are subscribed only when
/// their corresponding explicit mode needs them; legacy never reads the journal.
List<LiveRoom> projectRoomList(WidgetRef ref, List<LiveRoom> rooms, RoomListSurface surface) {
  final order = roomListOrderOf(ref, surface);
  return sortRoomList(
    rooms,
    order,
    followedAt: order == RoomListOrder.followedAt ? ref.watch(_dates).value ?? const {} : const {},
    watched: order == RoomListOrder.watchedTime ? ref.watch(_durations(surface)).value ?? const {} : const {},
    tags: order == RoomListOrder.tags ? ref.watch(_tags).value ?? const [] : const [],
    assignments: order == RoomListOrder.tags ? ref.watch(_assignments).value ?? const {} : const {},
  );
}
