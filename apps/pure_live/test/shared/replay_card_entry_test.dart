import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/rooms/archive_navigation.dart';
import 'package:pure_live/shared/rooms/room_menu.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_room_dialog.dart';

import '../support.dart';

void main() {
  setUpAll(loadStrings);
  for (final tv in [false, true]) {
    testWidgets('offline follow cards open archives after closing the $tv menu, without opening live media', (
      tester,
    ) async {
      final services = (await tester.runAsync(testServices))!;
      final room = LiveRoom(platform: SiteIds.huya, roomId: '660000', nick: '离线主播', liveStatus: LiveStatus.offline);
      await tester.runAsync(() => services.store.follows.add(room));
      HuyaArchiveArguments? received;
      final theme = const LiveTheme().dark;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () => tv
                    ? showTvRoomDialog(context, store: services.store, room: room)
                    : showRoomMenu(context, store: services.store, room: room),
                child: const Text('Open'),
              ),
            ),
          ),
          GoRoute(
            path: RoutePath.kReplayArchives,
            builder: (context, state) {
              received = state.extra! as HuyaArchiveArguments;
              return Scaffold(
                body: TextButton(onPressed: () => context.pop(), child: const Text('Catalog')),
              );
            },
          ),
        ],
      );
      AppNavigator.router = router;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        AppNavigator.router = null;
        router.dispose();
        await tester.runAsync(services.close);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp.router(
            theme: theme,
            routerConfig: router,
            builder: (context, child) => tv ? TvTheme(palette: TvPalette.of(theme.colorScheme), child: child!) : child!,
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      if (!tv) {
        await tester.tap(find.byKey(const ValueKey('room-menu-more-toggle')));
        await tester.pumpAndSettle();
      }
      final entry = find.byKey(ValueKey(tv ? 'tv-room-card-replay' : 'room-menu-replay'));
      await tester.ensureVisible(entry);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.text('Catalog'), findsOneWidget);
      expect(received?.room, same(room));
      expect(received?.pickOnly, isFalse);
      expect(find.byKey(const ValueKey('room-menu')), findsNothing);
      expect(find.byKey(const ValueKey('tv-room-card-dialog')), findsNothing);
      await tester.tap(find.text('Catalog'));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  test('unsupported sources do not advertise a creator replay adapter', () {
    expect(supportsRoomArchives(LiveRoom(platform: SiteIds.douyin, roomId: '1')), isFalse);
    for (final platform in supportedArchivePlatforms) {
      expect(supportsRoomArchives(LiveRoom(platform: platform, roomId: '1')), isTrue);
    }
  });
}
