import 'package:live_store/live_store.dart';
import 'package:live_vod/live_vod.dart';

/// Orders only already loaded catalog DTOs, preserving every original object.
/// It never changes a source cursor, fabricates a LiveRoom or resolves media.
List<CatalogVideo> sortLoadedCatalogVideos(Iterable<CatalogVideo> items, RoomListOrder order) {
  String? known(String value) {
    final text = value.trim().toLowerCase();
    return text.isEmpty ? null : text;
  }

  return switch (order) {
    RoomListOrder.platform => stableNullableOrder<CatalogVideo, String>(
      items,
      value: (item) => known(item.site),
      compare: (a, b) => a.compareTo(b),
    ),
    RoomListOrder.nameAscending || RoomListOrder.nameDescending => stableNullableOrder<CatalogVideo, String>(
      items,
      value: (item) => known(item.author),
      compare: (a, b) => a.compareTo(b),
      descending: order == RoomListOrder.nameDescending,
    ),
    _ => items.toList(growable: false),
  };
}
