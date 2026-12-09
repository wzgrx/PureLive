import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_net/live_net.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/video_catalog.dart';
import 'package:pure_live/features/video_catalog/video_catalog_page.dart';
import 'package:pure_live/shared/rooms/archive/archive_public_site.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

import '../../support.dart';

Future<Object?> _guest({
  required String site,
  required Uri page,
  required String capture,
  required String script,
  CancelToken? cancel,
}) async => script.contains('"mode":"categories"')
    ? {
        'kind': 'categories',
        'origin': 'https://www.instagram.com',
        'canonicalUrl': 'https://www.instagram.com/popular/',
        'categories': [
          {'keyword': 'generated', 'name': '测试分类', 'path': '/popular/generated/'},
        ],
      }
    : {
        'kind': 'catalog',
        'origin': 'https://www.instagram.com',
        'canonicalUrl': 'https://www.instagram.com/popular/generated/',
        'keyword': 'generated',
        'finiteSnapshot': true,
        'serverHasMore': false,
        'items': <Object?>[],
      };

void main() {
  setUpAll(loadStrings);

  test('Instagram registers the same public resolver and progress only with a guest bridge', () async {
    for (final enabled in [false, true]) {
      final services = await testServices();
      final container = ProviderContainer(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          publicGuestOperationProvider.overrideWithValue(enabled ? _guest : null),
        ],
      );
      try {
        final catalogs = container.read(videoCatalogSourcesProvider);
        final resolvers = container.read(publicVideoSourcesProvider);
        final progress = container.read(publicVideoProgressProvider);
        expect(catalogs.containsKey('instagram'), enabled);
        expect(resolvers.containsKey('instagram'), enabled);
        expect(progress.containsKey('instagram'), enabled);
        expect(services.sites.maybeOf('instagram'), isNull);
        if (enabled) {
          expect(catalogs['instagram'], isA<InstagramVideoCatalog>());
          expect(resolvers['instagram'], same(catalogs['instagram']));
          const selected = PublicWebVideo(site: 'instagram', id: '1234567890123456789', title: 'Generated video');
          const selection = ArchiveSelection(
            recording: ArchiveRecording(
              selected,
              title: 'Generated video',
              cover: '',
              date: null,
              duration: Duration.zero,
            ),
          );
          expect(PublicVideoArchiveSite.forSelection(selection, resolvers)!.name, 'Instagram');
          expect(platformName('instagram'), 'Instagram');
        }
      } finally {
        container.dispose();
        await services.close();
      }
    }
  });

  testWidgets('the real shared catalog shows the Instagram and Chinese category labels at 2x', (tester) async {
    tester.view
      ..physicalSize = const Size(480, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(testServices))!;
    final source = InstagramVideoCatalog(http: services.http, guest: _guest);
    addTearDown(() async {
      await tester.runAsync(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await Future<void>.delayed(const Duration(seconds: 1));
        await services.close();
      });
    });
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            videoCatalogSourcesProvider.overrideWithValue({'instagram': source}),
          ],
          child: MaterialApp(
            theme: const LiveTheme().light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2), disableAnimations: true),
              child: child!,
            ),
            home: const PublicVideoCatalogPage(),
          ),
        ),
      );
      await tester.pump();
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
    });
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Instagram'), findsOneWidget);
    expect(find.text('测试分类'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
