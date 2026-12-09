import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/features/video_catalog/video_catalog_order.dart';

CatalogVideo entry(String id, String author, {String site = 'kwai'}) {
  final video = PublicWebVideo(site: site, id: id, title: 'Generated $id', author: author);
  return CatalogVideo(site: site, id: id, title: video.title, author: author, video: video);
}

void main() {
  test('author sort is stable and unknown-last in both directions with exact native DTO identities', () {
    final b = entry('9999999999999999999', 'Beta');
    final empty = entry('5238680898680107949', '');
    final a = entry('5238680898680107950', 'alpha');
    final tie = entry('5238680898680107951', ' ALPHA ');
    final source = [b, empty, a, tie];
    final ascending = sortLoadedCatalogVideos(source, RoomListOrder.nameAscending);
    expect(ascending, [a, tie, b, empty]);
    expect(sortLoadedCatalogVideos(source, RoomListOrder.nameDescending), [b, a, tie, empty]);
    expect(source, [b, empty, a, tie]);
    for (final item in ascending) {
      expect(identical(item, source.singleWhere((old) => old.id == item.id)), isTrue);
      expect(identical(item.video, source.singleWhere((old) => old.id == item.id).video), isTrue);
    }
    expect(ascending[2].id, '9999999999999999999');
  });

  test('video-only platform labels sort without a fake LiveSite and legacy keeps source order', () {
    final kwai = entry('generated-k', 'K');
    final ig = entry('generated-i', 'I', site: 'instagram');
    final unknown = entry('generated-u', 'U', site: '');
    final source = [kwai, unknown, ig];
    expect(sortLoadedCatalogVideos(source, RoomListOrder.platform), [ig, kwai, unknown]);
    expect(sortLoadedCatalogVideos(source, RoomListOrder.legacy), source);
    expect(
      sortLoadedCatalogVideos(source, RoomListOrder.watchedTime),
      source,
      reason: 'An unsupported loaded-video metric never fabricates room/history data',
    );
  });

  test('issue248: local keyword filter matches title and author tokens case-insensitively', () {
    const items = [
      CatalogVideo(
        site: 'youtube',
        id: '1',
        title: 'Flutter Shader Demo',
        author: 'Alice',
        video: PublicWebVideo(site: 'youtube', id: '1', title: 'Flutter Shader Demo', author: 'Alice'),
      ),
      CatalogVideo(
        site: 'youtube',
        id: '2',
        title: 'Gaming Highlights',
        author: 'Bob',
        video: PublicWebVideo(site: 'youtube', id: '2', title: 'Gaming Highlights', author: 'Bob'),
      ),
    ];
    expect(filterLoadedCatalogVideos(items, '  '), items);
    expect(filterLoadedCatalogVideos(items, 'shader alice').map((v) => v.id), ['1']);
    expect(filterLoadedCatalogVideos(items, 'BOB').map((v) => v.id), ['2']);
    expect(filterLoadedCatalogVideos(items, 'unmatched'), isEmpty);
  });
}
