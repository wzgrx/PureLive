import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_net/live_net.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/video_catalog.dart';
import 'package:pure_live/features/video_catalog/video_catalog_page.dart';

import '../../support.dart';

final class _Source implements VideoCatalogSource {
  new(this.site);
  @override
  final String site;
  int visits = 0;
  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async => [
    VideoCatalogCategory(site: site, id: 'public', name: 'Public category'),
  ];
  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    visits++;
    return VideoCatalogPage([
      CatalogVideo(
        site: site,
        id: 'AAAAAAAAAAA',
        title: '$site ordinary selection',
        video: PublicWebVideo(site: site, id: 'AAAAAAAAAAA', title: '$site ordinary selection'),
      ),
    ], hasMore: false);
  }
}

void main() {
  testWidgets('YouTube and TikTok ordinary tabs retain selected platform without live labels', (tester) async {
    await tester.runAsync(loadStrings);
    final services = (await tester.runAsync(testServices))!;
    final youtube = _Source('youtube');
    final tiktok = _Source('tiktok');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          videoCatalogSourcesProvider.overrideWithValue({'youtube': youtube, 'tiktok': tiktok}),
        ],
        child: MaterialApp(theme: const LiveTheme().light, home: const PublicVideoCatalogPage()),
      ),
    );
    try {
      await tester.pumpAndSettle();
      expect(find.text('YouTube'), findsOneWidget);
      expect(find.text('TikTok'), findsOneWidget);
      expect(find.text('YouTube Live'), findsNothing);
      expect(find.text('youtube ordinary selection'), findsOneWidget);
      expect(youtube.visits, 1);
      await tester.tap(find.text('TikTok'));
      await tester.pumpAndSettle();
      expect(find.text('tiktok ordinary selection'), findsOneWidget);
      expect(tiktok.visits, 1);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    }
  });
}
