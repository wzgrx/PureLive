import 'package:flutter_test/flutter_test.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/shared/video_catalog/video_catalog_feed.dart';

final class _UnusedHttp implements LiveHttp {
  @override
  Future<LiveResponse> send(LiveRequest request) => throw UnimplementedError();
  @override
  Future<LiveStreamedResponse> open(LiveRequest request) => throw UnimplementedError();
  @override
  void close() {}
}

void main() {
  test('manual refresh re-reads selected TikTok category even when server returns identical videos', () async {
    final reads = <String, int>{};
    final source = TikTokVideoCatalog(
      http: _UnusedHttp(),
      guest: ({required site, required page, required capture, required script, cancel}) async {
        const groups = [
          {'Type': 120, 'Name': 'All'},
          {'Type': 104, 'Name': 'Comedy'},
        ];
        if (script.contains('"mode":"categories"')) return {'kind': 'categories', 'categories': groups};
        final id = script.contains('"categoryType":104') ? '104' : '120';
        reads.update(id, (count) => count + 1, ifAbsent: () => 1);
        return {
          'kind': 'catalog',
          'categories': groups,
          'selected': id,
          'finiteSnapshot': true,
          'items': [
            {
              'type': 'video',
              'id': id == '104' ? '1234567890123456790' : '1234567890123456789',
              'username': 'author',
              'title': 'Same official response',
            },
          ],
        };
      },
    );
    final feed = VideoCatalogFeed(source);
    addTearDown(feed.dispose);
    await feed.initialize();
    final selected = feed.categories.last;
    await feed.select(selected);
    final ids = feed.items.map((item) => item.id).toList();
    final before = reads[selected.id]!;
    await feed.initialize();
    expect(feed.category!.key, selected.key);
    expect(
      reads[selected.id],
      before + 1,
      reason: 'refresh must ask the official provider again, even inside the snapshot TTL',
    );
    expect(feed.items.map((item) => item.id), ids, reason: 'a real re-read may honestly return the same content');
  });
  test('manual refresh re-reads selected Xiaohongshu category without losing its namespace', () async {
    final reads = <String, int>{};
    final source = XiaohongshuVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async {
        const groups = [
          {'id': 'homefeed.video_v3', 'name': 'Videos'},
          {'id': 'homefeed.game', 'name': 'Games'},
        ];
        if (script.contains('"mode":"categories"')) return {'kind': 'categories', 'categories': groups};
        final id = script.contains('"categoryId":"homefeed.game"') ? 'homefeed.game' : 'homefeed.video_v3';
        reads.update(id, (count) => count + 1, ifAbsent: () => 1);
        return {
          'kind': 'catalog',
          'categories': groups,
          'selected': id,
          'items': [
            {
              'type': 'video',
              'id': id == 'homefeed.game' ? '000000000000000000000002' : '000000000000000000000001',
              'title': 'Same selected category',
              'pageToken': 'synthetic-public-context',
              'pageSource': 'pc_cfeed',
            },
          ],
        };
      },
    );
    final feed = VideoCatalogFeed(source);
    addTearDown(feed.dispose);
    await feed.initialize();
    final selected = feed.categories.last;
    await feed.select(selected);
    final before = reads[selected.id]!;
    await feed.initialize();
    expect(feed.error, isNull);
    expect(feed.category!.key, selected.key);
    expect(reads[selected.id], before + 1, reason: 'manual refresh must invalidate the cached selected-page snapshot');
  });
}
