import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';

/// Read-only anonymous discovery, separate from broadcast replay catalogs.
abstract interface class VideoCatalogSource {
  /// Platform transport namespace.
  String get site;

  /// Current official category metadata.
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel});

  /// One page; a category change starts at page 1 without an old cursor.
  Future<VideoCatalogPage> page(VideoCatalogCategory category, {int page = 1, String? cursor, CancelToken? cancel});
}
