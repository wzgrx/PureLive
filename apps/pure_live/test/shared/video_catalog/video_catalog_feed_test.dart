import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/shared/video_catalog/video_catalog_feed.dart';

const a = VideoCatalogCategory(site: 'douyu', id: '1', name: 'One');
const b = VideoCatalogCategory(site: 'douyu', id: '2', name: 'Two');
CatalogVideo video(String id) => CatalogVideo.douyu(DouyuVodVideo(id: id, title: id));

class _Source implements VideoCatalogSource {
  @override
  String get site => 'douyu';
  final requests = <({String id, int page, String? cursor, CancelToken? cancel})>[];
  late Future<VideoCatalogPage> Function(VideoCatalogCategory c, int page) answer;
  bool failCategories = false;
  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async {
    if (failCategories) throw StateError('temporary');
    return [a, b];
  }

  @override
  Future<VideoCatalogPage> page(VideoCatalogCategory category, {int page = 1, String? cursor, CancelToken? cancel}) {
    requests.add((id: category.id, page: page, cursor: cursor, cancel: cancel));
    return answer(category, page);
  }
}

void main() {
  test('late old-category results are cancelled and cannot replace the selected list', () async {
    final pending = Completer<VideoCatalogPage>();
    final source = _Source()
      ..answer = (c, page) =>
          c.id == a.id ? pending.future : Future.value(VideoCatalogPage([video('new')], hasMore: false));
    final feed = VideoCatalogFeed(source);
    addTearDown(feed.dispose);
    final old = feed.initialize();
    await Future<void>.delayed(Duration.zero);
    await feed.select(b);
    expect(source.requests.first.cancel!.isCancelled, isTrue);
    pending.complete(VideoCatalogPage([video('old')], hasMore: true, nextCursor: 'old-cursor'));
    await old;
    expect(feed.category!.key, b.key);
    expect(feed.items.single.id, 'new');
    expect(feed.hasMore, isFalse);
  });
  test('retry keeps the exact page/cursor, deduplicates and ends repeated continuations', () async {
    var failed = false;
    final source = _Source()
      ..answer = (c, page) async {
        if (page == 1) return VideoCatalogPage([video('one')], hasMore: true, nextCursor: 'cursor-1');
        if (!failed) {
          failed = true;
          throw StateError('temporary');
        }
        return VideoCatalogPage([video('one'), video('two')], hasMore: true, nextCursor: 'cursor-1');
      };
    final feed = VideoCatalogFeed(source);
    addTearDown(feed.dispose);
    await feed.initialize();
    await feed.loadMore();
    expect(feed.items.single.id, 'one');
    expect(feed.error, isNotNull);
    await feed.loadMore();
    expect(source.requests.map((r) => r.page), [1, 2, 2]);
    expect(source.requests.last.cursor, 'cursor-1');
    expect(feed.items.map((v) => v.id), ['one', 'two']);
    expect(feed.hasMore, isFalse);
  });
  test('category refresh failure retains the previous valid metadata and cards', () async {
    final source = _Source()..answer = (c, page) async => VideoCatalogPage([video('one')], hasMore: false);
    final feed = VideoCatalogFeed(source);
    addTearDown(feed.dispose);
    await feed.initialize();
    source.failCategories = true;
    await feed.initialize();
    expect(feed.categories, [a, b]);
    expect(feed.items.single.id, 'one');
    expect(feed.error, isNotNull);
    source.failCategories = false;
    await feed.retry();
    expect(feed.error, isNull);
    expect(source.requests, hasLength(2));
  });
}
