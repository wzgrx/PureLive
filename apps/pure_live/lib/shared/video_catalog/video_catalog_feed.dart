import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';

/// One read-only catalog owner. Late pages cannot enter a different category.
final class VideoCatalogFeed extends ChangeNotifier {
  /// Owns cancellation, not the app transport.
  new(this.source);

  /// Platform adapter.
  final VideoCatalogSource source;

  /// Current official category metadata.
  List<VideoCatalogCategory> categories = const [];

  /// Selected category, including its parent namespace.
  VideoCatalogCategory? category;

  /// De-duplicated current category cards.
  List<CatalogVideo> items = const [];

  /// True during either category or page loading.
  bool busy = false;

  /// Last current-generation failure; existing cards remain usable.
  Object? error;

  /// Server continuation state.
  bool hasMore = false;
  bool _categoryError = false;
  int _page = 0;
  String? _cursor;
  int _generation = 0;

  /// Current discovery intent; refresh/reselection retires pending navigation.
  int get generation => _generation;

  bool _disposed = false;
  CancelToken? _cancel;
  Duration get _deadline => source is PublicVideoSource ? const Duration(seconds: 75) : const Duration(seconds: 30);
  bool _current(int g) => !_disposed && _generation == g;

  /// Refreshes official metadata; a transient failure keeps a prior valid list.
  Future<void> initialize() async {
    if (_disposed) return;
    final g = ++_generation;
    _cancel?.cancel();
    final cancel = _cancel = CancelToken();
    busy = true;
    error = null;
    _categoryError = false;
    notifyListeners();
    try {
      if (source case final RefreshableVideoCatalogSource refreshable) refreshable.invalidate();
      final offered = await source
          .categories(cancel: cancel)
          .timeout(
            _deadline,
            onTimeout: () {
              cancel.cancel();
              throw TimeoutException('Video catalog deadline');
            },
          );
      if (!_current(g)) return;
      if (offered.isEmpty) throw StateError('No video categories');
      final previous = category?.key;
      categories = List.unmodifiable(offered);
      category = offered.where((c) => c.key == previous).firstOrNull ?? offered.first;
    } on Object catch (e) {
      if (!_current(g)) return;
      error = e;
      _categoryError = true;
      busy = false;
      notifyListeners();
      return;
    }
    if (!_current(g)) return;
    busy = false;
    await select(category!, force: true);
  }

  /// Starts a new list; a cursor is never transferred across categories.
  Future<void> select(VideoCatalogCategory selected, {bool force = false}) async {
    if (_disposed || !force && category?.key == selected.key) return;
    if (!categories.any((c) => c.key == selected.key)) return;
    ++_generation;
    _cancel?.cancel();
    category = selected;
    items = const [];
    _page = 0;
    _cursor = null;
    hasMore = true;
    busy = false;
    error = null;
    _categoryError = false;
    await loadMore();
  }

  /// Retries the failed metadata or exact pending page, retaining valid cards.
  Future<void> retry() => _categoryError ? initialize() : loadMore();

  /// Fetches one server page. A failure retries the same page/cursor.
  Future<void> loadMore() async {
    final selected = category;
    if (_disposed || busy || !hasMore || selected == null) return;
    final g = _generation;
    final next = _page + 1;
    final cancel = _cancel = CancelToken();
    busy = true;
    error = null;
    notifyListeners();
    try {
      final result = await source
          .page(selected, page: next, cursor: _cursor, cancel: cancel)
          .timeout(
            _deadline,
            onTimeout: () {
              cancel.cancel();
              throw TimeoutException('Video catalog deadline');
            },
          );
      if (!_current(g)) return;
      final seen = {for (final item in items) item.key};
      final additions = [
        for (final item in result.items)
          if (item.site == source.site && item.id.isNotEmpty && seen.add(item.key)) item,
      ];
      items = List.unmodifiable([...items, ...additions].take(2000));
      _page = next;
      // An empty or repeated page cannot drive automatic endless scrolling.
      hasMore =
          result.hasMore &&
          additions.isNotEmpty &&
          next < 10000 &&
          items.length < 2000 &&
          (result.nextCursor == null || result.nextCursor != _cursor);
      _cursor = result.nextCursor;
    } on Object catch (e) {
      if (_current(g)) error = e;
    } finally {
      if (_current(g)) {
        busy = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _cancel?.cancel();
    super.dispose();
  }
}
