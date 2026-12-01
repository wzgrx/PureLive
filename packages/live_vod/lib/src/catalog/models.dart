import 'package:live_vod/src/douyu/models.dart';
import 'package:live_vod/src/huya/replay.dart';
import 'package:live_vod/src/models.dart';
import 'package:meta/meta.dart';

/// A public platform category, including its endpoint-specific parent key.
@immutable
final class VideoCatalogCategory {
  /// [id] and [parent] come from the platform catalog, not a live-room id.
  const new({required this.site, required this.id, required this.name, this.parent = ''});

  /// Platform transport namespace.
  final String site;

  /// Platform category key.
  final String id;

  /// Public label.
  final String name;

  /// Required parent/filter context, when the endpoint has one.
  final String parent;

  /// Stable per-source selection key.
  String get key => '$site:$parent:$id';
}

/// Ordinary video metadata; an expiring media source is resolved on selection.
@immutable
final class CatalogVideo {
  /// Wraps the established platform metadata without creating a live follow.
  const new({
    required this.site,
    required this.id,
    required this.title,
    required this.video,
    this.cover = '',
    this.author = '',
    this.duration = Duration.zero,
    this.publishedAt,
  });

  /// A Bilibili UGC entry, preserving its full part metadata.
  factory bilibili(VodArchive v) => CatalogVideo(
    site: 'bilibili',
    id: v.bvid,
    title: v.title,
    video: v,
    cover: v.cover,
    author: v.owner.name,
    duration: v.duration,
    publishedAt: v.publishedAt,
  );

  /// A Huya ordinary video, using the same permitted rendition resolver.
  factory huya(HuyaArchiveVideo v) => CatalogVideo(
    site: 'huya',
    id: v.id,
    title: v.title,
    video: v,
    cover: v.cover,
    author: v.authorName,
    duration: v.duration,
    publishedAt: DateTime.tryParse(v.date),
  );

  /// A Douyu ordinary video. Its hash id is retained exactly.
  factory douyu(DouyuVodVideo v) => CatalogVideo(
    site: 'douyu',
    id: v.id,
    title: v.title,
    video: v,
    cover: v.cover,
    author: v.authorName,
    duration: v.duration,
    publishedAt: v.publishedAt,
  );

  /// Platform transport namespace.
  final String site;

  /// Public video identity, distinct from the creator's room.
  final String id;

  /// Original title.
  final String title;

  /// Established platform object passed to the shared player.
  final Object video;

  /// Public cover.
  final String cover;

  /// Author label, never used to infer a creator id.
  final String author;

  /// Known duration, zero when absent.
  final Duration duration;

  /// Actual publish time when supplied.
  final DateTime? publishedAt;

  /// Stable identity across pages in this catalog.
  String get key => '$site:$id';
}

/// Server paging semantics, without guessing from the number of cards.
@immutable
final class VideoCatalogPage {
  /// [nextCursor] is present only for a cursor-based source.
  const new(this.items, {required this.hasMore, this.nextCursor});

  /// Public cards in platform order.
  final List<CatalogVideo> items;

  /// Whether this exact category/sort has another server page.
  final bool hasMore;

  /// Opaque continuation; never persisted in user data.
  final String? nextCursor;
}
