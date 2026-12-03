import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_net/live_net.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/video_catalog.dart';
import 'package:pure_live/app/vod.dart';
import 'package:pure_live/features/video_catalog/video_catalog_page.dart';

import '../../support.dart';
import '../live_play/live_play_support.dart';

class _Source implements VideoCatalogSource {
  int pages = 0;
  @override
  String get site => 'bilibili';
  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async => const [
    VideoCatalogCategory(site: 'bilibili', id: 'one', name: 'Selected category'),
  ];
  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    pages++;
    return VideoCatalogPage([
      CatalogVideo.bilibili(
        VodArchive(
          bvid: pages == 1 ? 'BV1xx411c7mD' : 'BV1xx411c7mE',
          title: pages == 1 ? 'Old selected fixture' : 'Fresh replacement fixture',
          owner: const VodOwner(mid: 1, name: 'Public fixture'),
        ),
      ),
    ], hasMore: false);
  }
}

class _Routes extends NavigatorObserver {
  int pushes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    pushes++;
    // The assertion concerns navigation admission, not a new playback session.
    // Pop an unexpected route before it builds; its push still counts as failure.
    if (previousRoute != null) scheduleMicrotask(() => route.navigator?.pop());
  }
}

void main() {
  testWidgets('same-category refresh cancels a pending old-card playback open', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    await tester.runAsync(loadStrings);
    final source = _Source();
    final routes = _Routes();
    final gate = Completer<void>();
    addTearDown(() async {
      if (!gate.isCompleted) gate.complete();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            videoCatalogSourcesProvider.overrideWithValue({'bilibili': source}),
            beforeArchivePlaybackProvider.overrideWithValue(() => gate.future),
            playbackSessionFactoryProvider.overrideWithValue(({config}) => fakeSession(FakeEngine())),
          ],
          child: MaterialApp(
            theme: const LiveTheme().light,
            navigatorObservers: [routes],
            builder: (context, child) =>
                MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
            home: const PublicVideoCatalogPage(),
          ),
        ),
      );
      await tester.pump();
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
    });
    await tester.pumpAndSettle();
    final initialPushes = routes.pushes;
    await tester.tap(find.text('Old selected fixture'));
    await tester.pump();
    await tester.tap(find.byIcon(AppIcons.refresh));
    await tester.pumpAndSettle();
    expect(find.text('Fresh replacement fixture'), findsOneWidget);
    expect(find.text('Old selected fixture'), findsNothing);
    await tester.runAsync(() async {
      gate.complete();
      await tester.pump();
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
    });
    await tester.pumpAndSettle();
    expect(
      routes.pushes,
      initialPushes,
      reason: 'The old card lost its feed generation while admission/retirement waited',
    );
  });
}
