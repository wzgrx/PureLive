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

class _SlowPublicSource extends _Source implements PublicVideoSource {
  final pending = Completer<List<VideoCatalogCategory>>();
  CancelToken? token;
  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) {
    token = cancel;
    return pending.future;
  }

  @override
  Future<List<PublicVideoPart>> detail(PublicWebVideo video, {CancelToken? cancel}) => throw UnimplementedError();
}

void main() {
  testWidgets('guest catalog waits for its finite native budget and cancels on the outer deadline', (tester) async {
    final source = _SlowPublicSource();
    final feed = VideoCatalogFeed(source);
    addTearDown(feed.dispose);
    final initializing = feed.initialize();
    await tester.pump(const Duration(seconds: 74));
    expect(feed.busy, isTrue);
    expect(source.token!.isCancelled, isFalse);
    await tester.pump(const Duration(seconds: 2));
    await initializing;
    expect(feed.busy, isFalse);
    expect(feed.error, isA<TimeoutException>());
    expect(source.token!.isCancelled, isTrue);
  });

  test('late old-category results are cancelled and cannot replace the selected list', () async {
    final pending = Completer<VideoCatalogPage>();
    final source = _Source()
      ..answer = (c, page) =>
          c.id == a.id ? pending.future : Future.syncValue(VideoCatalogPage([video('new')], hasMore: false));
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

  test('issue248: nextBatch rotates unseen pages, invalidates on wrap, and reports unchanged repeats', () async {
    var batchCalls = 0;
    final source = _Source()
      ..answer = (c, page) async {
        batchCalls++;
        return switch (page) {
          1 => VideoCatalogPage([video('p1-a'), video('p1-b')], hasMore: true, nextCursor: 'c1'),
          2 => VideoCatalogPage([video('p2-a'), video('p2-b')], hasMore: false),
          _ => const VideoCatalogPage([], hasMore: false),
        };
      };
    final feed = VideoCatalogFeed(source);
    addTearDown(feed.dispose);
    await feed.initialize();
    expect(feed.items.map((v) => v.id), ['p1-a', 'p1-b']);

    // Advances to page 2 and replaces visible list with fresh batch.
    expect(await feed.nextBatch(), isTrue);
    expect(feed.items.map((v) => v.id), ['p2-a', 'p2-b']);
    expect(feed.hasMore, isFalse);

    // At end of pagination, wraps back to page 1 (differs from page 2).
    expect(await feed.nextBatch(), isTrue);
    expect(feed.items.map((v) => v.id), ['p1-a', 'p1-b']);
    expect(batchCalls, 3);

    // When upstream repeats the exact same single-page snapshot, reports false honestly.
    source.answer = (c, page) async => VideoCatalogPage([video('p1-a'), video('p1-b')], hasMore: false);
    await feed.select(b);
    expect(await feed.nextBatch(), isFalse);
    expect(feed.items.map((v) => v.id), ['p1-a', 'p1-b']);
  });
}
