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

/// Filters already loaded catalog DTOs by case-insensitive whitespace-separated
/// tokens against each video's title and author, preserving order.
List<CatalogVideo> filterLoadedCatalogVideos(Iterable<CatalogVideo> items, String query) {
  final tokens = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList(growable: false);
  if (tokens.isEmpty) return items.toList(growable: false);
  return [
    for (final item in items)
      if (tokens.every((token) => _matchesCatalogVideo(item, token))) item,
  ];
}

bool _matchesCatalogVideo(CatalogVideo item, String token) =>
    item.title.toLowerCase().contains(token) || item.author.toLowerCase().contains(token);
