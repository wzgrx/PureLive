import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/favorite/favorite_controller.dart';
import 'package:pure_live/features/favorite/favorite_page.dart';
import 'package:pure_live/features/favorite/follow_refresher.dart';
import 'package:pure_live/features/home/home_page.dart';
import 'package:pure_live/features/home/home_views.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/navigation/home_menu.dart';
import 'package:pure_live/shared/rooms/room_notes.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_room_notes.dart';

import '../qa_capture.dart';
import '../support.dart';

final class _Site extends LiveSite {
  new(this.rooms);
  final List<LiveRoom> rooms;
  @override
  String get id => 'douyu';
  @override
  String get name => 'Test';
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async => rooms.firstWhere((room) => room.roomId == roomId);
}

void main() {
  testWidgets('home Back cancels selection once before the background action', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    await tester.runAsync(loadStrings);
    final room = LiveRoom(platform: 'douyu', roomId: '1', liveStatus: LiveStatus.live);
    await tester.runAsync(() async {
      await services.store.follows.add(room);
      await services.store.settings.set(Settings.savedMenuIds, ['favorites', 'popular']);
    });
    final sites = SiteRegistry({
      'douyu': () => _Site([room]),
    });
    final controller = FavoriteController(
      store: services.store,
      refresher: FollowRefresher(sites: sites),
    );
    var backgrounded = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          favoriteControllerProvider.overrideWith((ref) {
            ref.onDispose(controller.dispose);
            return controller..start();
          }),
          homeMoveToBackProvider.overrideWithValue(() async {
            backgrounded++;
          }),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('favorite-select-rooms')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('favorite-selected-count')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('favorite-selected-count')), findsNothing);
    expect(backgrounded, 0, reason: 'consuming selection Back cannot also background the app');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(backgrounded, 1);
  });

  testWidgets('TV note footer remains reachable with a long room name and large text', (tester) async {
    tester.view
      ..physicalSize = const Size(960, 540)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareQaFonts(tester);
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    await tester.runAsync(loadStrings);
    final room = LiveRoom(platform: 'soop', roomId: 'streamer', nick: '很长的主播昵称' * 12);
    await tester.runAsync(() => services.store.roomTools.setNote(room, '长备注内容。' * 120));
    final theme = const LiveTheme(primaryColor: LiveTheme.brandBlue).dark;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: TvTheme(
          palette: TvPalette.of(theme.colorScheme),
          child: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showTvRoomNoteEditor(context, store: services.store, room: room),
                child: const Text('备注'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('备注'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tv-room-note-save')).hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('tv-room-note-cancel')).hitTestable(), findsOneWidget);
    final reading = tester.widget<SingleChildScrollView>(
      find.descendant(
        of: find.byKey(const ValueKey('tv-room-note-editor')),
        matching: find.byType(SingleChildScrollView),
      ),
    );
    final before = reading.controller!.offset;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(reading.controller!.offset, greaterThan(before), reason: 'a remote can read beyond the first visible lines');

    expect(tester.takeException(), isNull);
    await captureQaFrame(tester, 'room-note-tv-960-540-1.5-dark');
    await tester.tap(find.byKey(const ValueKey('tv-room-note-cancel')));
    await tester.pumpAndSettle();
  });

  for (final (width, height, scale, dark) in [
    (393.0, 852.0, 1.3, true),
    (393.0, 852.0, 1.0, false),
    (740.0, 360.0, 1.5, true),
    (1280.0, 800.0, 1.5, false),
    (740.0, 360.0, 1.5, false),
  ]) {
    testWidgets('room tools stay reachable on $width x $height at $scale, dark=$dark', (tester) async {
      tester.view
        ..physicalSize = Size(width, height)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await prepareQaFonts(tester);
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      });
      final rooms = [
        for (var i = 1; i <= 2; i++)
          LiveRoom(platform: 'douyu', roomId: '$i', nick: '主播 $i', title: '比赛直播间 $i', liveStatus: LiveStatus.live),
      ];
      await tester.runAsync(() async {
        for (final room in rooms) {
          await services.store.follows.add(room);
        }
        await services.store.settings.set(Settings.autoRefreshFavorite, false);
        await services.store.roomTools.setNote(
          rooms.first,
          List.filled(10, '记录喜欢的直播内容和关注原因，之后回来也能认出这个直播间。').join('\n'),
        );
      });
      final strings = (await tester.runAsync(
        () => loadStrings(width == 740 && !dark ? AppLanguage.en : AppLanguage.zh),
      ))!;
      final sites = SiteRegistry({'douyu': () => _Site(rooms)});
      final controller = FavoriteController(
        store: services.store,
        refresher: FollowRefresher(sites: sites),
      );
      const page = FavoritePage(route: RouteArgs(RoutePath.kFavorite, inHome: true));
      const look = LiveTheme(primaryColor: LiveTheme.brandBlue, schemeVariant: DynamicSchemeVariant.fidelity);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            sitesProvider.overrideWithValue(sites),
            favoriteControllerProvider.overrideWith((ref) {
              ref.onDispose(controller.dispose);
              return controller..start();
            }),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? look.dark : look.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: LiveUiScope(
                config: LiveUiConfig(strings: strings.ui),
                child: child!,
              ),
            ),
            home: width < 600
                ? HomeMobileView(
                    menus: HomeMenu.values,
                    selected: HomeMenu.favorites,
                    onSelected: (_) {},
                    glass: true,
                    glassBlur: false,
                    body: page,
                  )
                : HomeTabletView(menus: HomeMenu.values, selected: HomeMenu.favorites, onSelected: (_) {}, body: page),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorite-select-rooms')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorite-select-all')));
      await tester.pumpAndSettle();
      final add = find.byKey(const ValueKey('favorite-bulk-add-tags'));
      final remove = find.byKey(const ValueKey('favorite-bulk-remove-tags'));
      expect(add.hitTestable(), findsOneWidget);
      expect(remove, findsOneWidget);
      if (width < 600) {
        final bar = tester.getRect(find.byKey(const ValueKey('home-glass-bar')));
        expect(
          tester.getRect(add).overlaps(bar),
          isFalse,
          reason: 'selection controls must remain above the real glass navigation',
        );
        expect(tester.getRect(remove).overlaps(bar), isFalse);
      }
      expect(tester.takeException(), isNull);
      final suffix = '${width.toInt()}-${height.toInt()}-$scale-${dark ? 'dark' : 'light'}';
      await captureQaFrame(tester, 'room-selection-$suffix');
      await tester.tap(find.byKey(const ValueKey('favorite-select-cancel')));
      await tester.pumpAndSettle();
      unawaited(editRoomNote(tester.element(find.byType(FavoritePage)), store: services.store, room: rooms.first));
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('room-note-save')).hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('app-input-clear')).hitTestable(), findsOneWidget);
      expect(find.text(i18n('cancel')).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await captureQaFrame(tester, 'room-note-$suffix');
      await tester.tap(find.text(i18n('cancel')));
      await tester.pumpAndSettle();
    });
  }
}
