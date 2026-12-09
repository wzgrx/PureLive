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

/// Optional in-memory discovery invalidation, separate from active playback.
/// Stateless sources already re-read their official pages on every request.
abstract interface class RefreshableVideoCatalogSource {
  /// Retires cached lists/cursors before a user requests fresh discovery.
  /// This never changes account state, current media or an owning transport.
  void invalidate();
}
