import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/video_catalog.dart';
import 'package:pure_live/features/video_catalog/video_catalog_page.dart';

import '../../qa_capture.dart';
import '../../support.dart';

class _Source implements VideoCatalogSource {
  new(this.site);
  @override
  final String site;
  final visits = <(String, int)>[];
  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async => [
    VideoCatalogCategory(site: site, id: 'one', name: '热门'),
    VideoCatalogCategory(site: site, id: 'two', name: '科技与数码'),
  ];
  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    visits.add((category.id, page));
    return VideoCatalogPage([
      for (var i = (page - 1) * 20; i < page * 20; i++)
        CatalogVideo.bilibili(
          VodArchive(
            bvid: 'BV1xx411c${i.toString().padLeft(3, '0')}',
            title: '${category.name} $i：一段很长的标题用于检查文字布局',
            owner: const VodOwner(mid: 1, name: '视频作者的公开名称'),
            duration: const Duration(minutes: 3),
          ),
        ),
    ], hasMore: false);
  }
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

void main() {
  for (final spec in [
    (const Size(393, 852), 1.0, false),
    (const Size(740, 393), 1.5, false),
    (const Size(1280, 720), 2.0, false),
    (const Size(1280, 720), 2.0, true),
  ]) {
    testWidgets('public video catalog uses real categories and bounded layout $spec', (tester) async {
      await tester.runAsync(loadStrings);
      await prepareQaFonts(tester);
      tester.view
        ..physicalSize = spec.$1
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final services = (await tester.runAsync(testServices))!;
      if (spec.$3) await tester.runAsync(() => services.store.settings.set(Settings.uiMode, 'tv'));
      final source = _Source('bilibili');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            videoCatalogSourcesProvider.overrideWithValue({'bilibili': source, 'huya': _Source('huya')}),
          ],
          child: MaterialApp(
            theme: spec.$3 ? const LiveTheme().dark : const LiveTheme().light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(spec.$2), disableAnimations: true),
              child: child!,
            ),
            home: const PublicVideoCatalogPage(),
          ),
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      });
      await settle(tester);
      expect(source.visits, [('one', 1)]);
      expect(find.textContaining('热门 0：'), findsOneWidget);
      expect(find.textContaining('视频作者'), findsWidgets);
      expect(find.text('platform_bilibili'), findsNothing);
      if (spec.$3) {
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'tab bilibili');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'tab bilibili::one');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
      } else {
        await tester.tap(find.text('科技与数码'));
      }
      await settle(tester);
      expect(source.visits.last, ('two', 1));
      expect(find.textContaining('科技与数码 0：'), findsOneWidget);
      if (spec.$3) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        for (var i = 0; i < 12; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
        }
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'cell 18');
      }
      expect(tester.takeException(), isNull);
      await captureQaFrame(tester, 'catalog-${spec.$1.width}-${spec.$1.height}-${spec.$2}-${spec.$3}');
    });
  }
}
