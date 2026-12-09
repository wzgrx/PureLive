import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/search/search_model.dart';

/// Reorders loaded streamer results without converting or changing their DTOs.
/// Unsupported metrics keep the model's existing projection and tie order.
List<AnchorResult> sortLoadedSearchAnchors(Iterable<AnchorResult> items, RoomListOrder order) {
  String? known(String value) {
    final text = value.trim().toLowerCase();
    return text.isEmpty ? null : text;
  }

  return switch (order) {
    RoomListOrder.platform => stableNullableOrder<AnchorResult, String>(
      items,
      value: (item) => SiteIds.isSupported(item.platform) ? known(item.platform) : null,
      compare: (a, b) => a.compareTo(b),
    ),
    RoomListOrder.nameAscending || RoomListOrder.nameDescending => stableNullableOrder<AnchorResult, String>(
      items,
      value: (item) => known(item.item.userName),
      compare: (a, b) => a.compareTo(b),
      descending: order == RoomListOrder.nameDescending,
    ),
    _ => items.toList(growable: false),
  };
}
