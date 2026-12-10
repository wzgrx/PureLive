import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/favorite/favorite_controller.dart';
import 'package:pure_live/features/favorite/follow_refresher.dart';
import 'package:pure_live/tv/pages/tv_favorites_pane.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';
import 'package:pure_live/tv/widgets/tv_room_card.dart';

import '../features/favorite/follow_refresh_qa.dart';
import '../support.dart';

final class _Site extends LiveSite {
  @override
  String get id => SiteIds.douyu;
  @override
  String get name => id;
  final requested = <String>[];
  final rooms = <String, LiveRoom>{};
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    requested.add(roomId);
    return rooms[roomId]!;
  }
}

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pumpAndSettle();
}

Future<({AppServices services, FavoriteController controller, _Site site})> _pump(
  WidgetTester tester, {
  String mode = 'auto',
}) async {
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final site = _Site();
  final sites = SiteRegistry({SiteIds.douyu: () => site});
  late FavoriteController controller;
  final services = (await tester.runAsync(() async {
    final services = await testServices();
    await services.store.settings.set(Settings.favoritePagingMode, mode);
    await services.store.settings.set(Settings.favoritePageSize, 2);
    for (var index = 1; index <= 5; index++) {
      final room = LiveRoom(
        platform: SiteIds.douyu,
        roomId: '$index',
        nick: '主播$index',
        title: '标题$index',
        liveStatus: LiveStatus.live,
      );
      site.rooms[room.roomId] = room;
      await services.store.follows.add(room);
    }
    controller = FavoriteController(
      store: services.store,
      refresher: FollowRefresher(sites: sites),
    )..start();
    await controller.firstCheck;
    return services;
  }))!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  await tester.runAsync(loadStrings);
  final scheme = ColorScheme.fromSeed(seedColor: LiveTheme.brandBlue, brightness: Brightness.dark);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appServicesProvider.overrideWithValue(services),
        sitesProvider.overrideWithValue(sites),
        favoriteControllerProvider.overrideWith((ref) {
          ref.onDispose(controller.dispose);
          return controller;
        }),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorScheme: scheme, fontFamily: followRefreshQaFont),
        builder: followRefreshQaFrame,
        home: TvTheme(
          palette: TvPalette.of(scheme),
          child: const Scaffold(body: TvFavoritesPane()),
        ),
      ),
    ),
  );
  await _settle(tester);
  site.requested.clear();
  return (services: services, controller: controller, site: site);
}

void main() {
  setUpAll(loadFollowRefreshQaFonts);
  testWidgets('issue323 TV paging has remote entry and refreshes only the displayed page', (tester) async {
    final fixture = await _pump(tester, mode: 'on');
    expect(find.byType(TvRoomCard), findsNWidgets(2));
    final group = tester.widget<TvFocusable>(find.byKey(const ValueKey('tv-tab-live'))).focusNode!..requestFocus();
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final next = tester.widget<TvButton>(find.byKey(const ValueKey('tv-favorite-next-page'))).focusNode!;
    expect(next.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    expect(tester.widgetList<TvRoomCard>(find.byType(TvRoomCard)).map((card) => card.data.title).toSet(), {
      '标题3',
      '标题4',
    });
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(next.hasFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(next.hasFocus, isTrue, reason: 'Up restores the page control used to enter content');
    group.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(fixture.site.requested.toSet(), {'3', '4'});
    expect(fixture.site.requested, hasLength(2));
    await captureFollowRefreshQa(tester, 'tv-page-two');
  });
  testWidgets('issue323 TV auto paging policy keeps the continuous list and existing batch entry', (tester) async {
    await _pump(tester);
    expect(find.byKey(const ValueKey('tv-favorite-next-page')), findsNothing);
    expect(find.byType(TvRoomCard), findsNWidgets(5));
    expect(find.byKey(const ValueKey('tv-favorites-filter-drawer')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tv-favorites-filter-drawer')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tv-favorites-drawer')), findsOneWidget);
    expect(find.byKey(const ValueKey('tv-setting-fav-drawer-batch')), findsOneWidget);
    expect(find.byKey(const ValueKey('tv-favorite-refresh-tools')), findsOneWidget);
    await captureFollowRefreshQa(tester, 'tv-continuous-default');
  });
}
