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
import 'package:pure_live/features/favorite/favorite_rules.dart';
import 'package:pure_live/features/favorite/follow_refresher.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/rooms/platform_picker.dart';
import 'package:pure_live/tv/pages/tv_favorites_pane.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_tabs.dart';

import '../../qa_capture.dart';
import '../../support.dart';

const _ids = ['douyu', 'huya', 'bilibili', 'twitch', 'youtube', 'kick'];

final class _Site extends LiveSite {
  new(this.id);
  @override
  final String id;
  @override
  String get name => id;
  final requested = <String>[];
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    requested.add(roomId);
    return _room(id);
  }
}

LiveRoom _room(String id) => LiveRoom(
  platform: id,
  roomId: id,
  nick: '主播 $id',
  title: id == 'douyu' || id == 'youtube' ? 'keep' : 'other',
  liveStatus: id == 'bilibili' || id == 'kick' ? LiveStatus.offline : LiveStatus.live,
);
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pumpAndSettle();
}

FocusNode _node(WidgetTester tester, Finder finder) =>
    tester.widget<Focus>(find.descendant(of: finder, matching: find.byType(Focus)).first).focusNode!;
Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<({AppServices services, FavoriteController controller, List<_Site> sites, StoreTag tag})> _pump(
  WidgetTester tester, {
  bool tv = false,
  Size size = const Size(393, 852),
  double scale = 1,
  bool empty = false,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await prepareQaFonts(tester);
  final sites = [for (final id in _ids) _Site(id)];
  final registry = SiteRegistry({for (final site in sites) site.id: () => site});
  late StoreTag tag;
  final services = (await tester.runAsync(() async {
    final services = await testServices();
    await services.store.settings.set(Settings.refreshFavoriteOnStart, false);
    await services.store.settings.set(Settings.refreshFavoriteOnCategoryChange, false);
    await services.store.settings.set(Settings.hotAreasList, _ids);
    if (!empty) {
      for (final id in _ids) {
        await services.store.follows.add(_room(id));
      }
    }
    tag = (await services.store.tags.add('筛选标签'))!;
    if (!empty) {
      for (final id in ['douyu', 'youtube']) {
        await services.store.tags.setTagsOf(_room(id), [tag.id]);
      }
    }
    await services.store.followRefresh.saveView(FollowRefreshView(id: 'keep', name: 'Keep view', query: 'keep'));
    return services;
  }))!;
  final strings = (await tester.runAsync(loadStrings))!;
  late FavoriteController controller;
  await tester.runAsync(() async {
    controller = FavoriteController(
      store: services.store,
      refresher: FollowRefresher(sites: registry),
    )..start();
    await controller.firstCheck;
  });
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await tester.runAsync(services.close);
  });
  final scheme = ColorScheme.fromSeed(seedColor: LiveTheme.brandBlue, brightness: Brightness.dark);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appServicesProvider.overrideWithValue(services),
        sitesProvider.overrideWithValue(registry),
        favoriteControllerProvider.overrideWithValue(controller),
      ],
      child: MaterialApp(
        theme: tv ? ThemeData(colorScheme: scheme) : const LiveTheme(primaryColor: LiveTheme.brandBlue).dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            navigationMode: tv ? NavigationMode.directional : NavigationMode.traditional,
          ),
          child: LiveUiScope(
            config: LiveUiConfig(strings: strings.ui),
            child: TvTheme(palette: TvPalette.of(scheme), child: child!),
          ),
        ),
        home: tv ? const Scaffold(body: TvFavoritesPane()) : const FavoritePage(route: RouteArgs(RoutePath.kFavorite)),
      ),
    ),
  );
  await _settle(tester);
  return (services: services, controller: controller, sites: sites, tag: tag);
}

void _noRequests(List<_Site> sites) => expect([for (final site in sites) ...site.requested], isEmpty);
void main() {
  testWidgets('issue333 hiding follows status, tag and view projection while retaining current zero and all-zero All', (
    tester,
  ) async {
    final f = await _pump(tester);
    expect(f.controller.platforms, [allPlatforms, ..._ids]);
    await tester.runAsync(() => f.services.store.roomListPreferences.setHideEmptyFavoritePlatforms(true));
    await _settle(tester);
    expect(f.controller.platforms, [allPlatforms, 'douyu', 'huya', 'twitch', 'youtube']);
    f.controller.selectTag(f.tag.id);
    await tester.pumpAndSettle();
    expect(f.controller.platforms, [allPlatforms, 'douyu', 'youtube']);
    await tester.runAsync(() => f.services.store.roomListPreferences.setHideEmptyFavoritePlatforms(false));
    await _settle(tester);
    expect(f.controller.tagId, f.tag.id, reason: 'hiding never changes the existing tag selection');
    await tester.tap(find.byKey(const ValueKey('favorite-all-platforms')).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('favorite-platform-huya')).hitTestable());
    await tester.pumpAndSettle();
    expect(f.controller.tagId, allTags, reason: 'explicit platform choice retains the existing legacy reset');
    expect(f.controller.platforms, [allPlatforms, ..._ids]);
    f.controller.selectTag(f.tag.id);
    await tester.pumpAndSettle();
    await tester.runAsync(() => f.services.store.roomListPreferences.setHideEmptyFavoritePlatforms(true));
    await _settle(tester);
    expect(f.controller.tagId, f.tag.id);
    expect(f.controller.platform, 'huya');
    expect(f.controller.platforms, [allPlatforms, 'douyu', 'huya', 'youtube']);
    f.controller.selectView('keep');
    await tester.pumpAndSettle();
    expect(f.controller.platforms, [allPlatforms, 'douyu', 'huya', 'youtube']);
    expect(f.controller.viewId, 'keep');
    f.controller.selectPlatform(allPlatforms);
    f.controller.selectGroup(FollowGroup.replay);
    await tester.pumpAndSettle();
    expect(f.controller.platforms, [allPlatforms]);
    expect(find.byKey(const ValueKey('favorite-sort')).hitTestable(), findsOneWidget);
    _noRequests(f.sites);
    expect(await tester.runAsync(f.services.store.follows.all), hasLength(_ids.length));
  });

  for (final (name, size, scale) in [
    ('phone', const Size(393, 852), 1.0),
    ('short-2x', const Size(740, 320), 2.0),
    ('desktop', const Size(1280, 800), 1.0),
  ]) {
    testWidgets('issue333 $name quick picker reaches far zero platform and preserves view without refresh', (
      tester,
    ) async {
      final f = await _pump(tester, size: size, scale: scale);
      f.controller.selectView('keep');
      await tester.pumpAndSettle();
      final opener = find.byKey(const ValueKey('favorite-all-platforms'));
      expect(tester.getSize(opener).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(opener.hitTestable());
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('favorite-platform-settings')), findsNothing);
      final target = find.byKey(const ValueKey('favorite-platform-kick'));
      await tester.scrollUntilVisible(
        target,
        100,
        scrollable: find
            .descendant(of: find.byKey(const ValueKey('favorite-platform-picker')), matching: find.byType(Scrollable))
            .last,
      );
      await tester.pumpAndSettle();
      expect(find.descendant(of: target, matching: find.byType(PlatformLogo)), findsOneWidget);
      await captureQaFrame(tester, 'issue333-$name-picker');
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
      expect(f.controller.platform, 'kick');
      expect(f.controller.group, FollowGroup.live);
      expect(f.controller.viewId, 'keep');
      await tester.runAsync(() => f.services.store.roomListPreferences.setHideEmptyFavoritePlatforms(true));
      await _settle(tester);
      expect(f.controller.platforms, [allPlatforms, 'douyu', 'youtube', 'kick']);
      expect(f.controller.platform, 'kick');
      await captureQaFrame(tester, 'issue333-$name-current-zero');
      _noRequests(f.sites);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'issue333 TV Dpad chooses a far platform; Back and selection restore the opener, and hiding is reversible',
    (tester) async {
      final f = await _pump(tester, tv: true, size: const Size(1280, 720), scale: 1.3);
      final drawerTrigger = find.byKey(const ValueKey('tv-favorites-filter-drawer'));
      final opener = find.byKey(const ValueKey('tv-setting-fav-drawer-platforms'));
      Future<void> openDrawer() async {
        _node(tester, drawerTrigger).requestFocus();
        await tester.pumpAndSettle();
        await _press(tester, LogicalKeyboardKey.enter);
        expect(find.byKey(const ValueKey('tv-favorites-drawer')), findsOneWidget);
      }

      Future<void> closeDrawer() async {
        _node(tester, find.byKey(const ValueKey('tv-favorites-drawer-close'))).requestFocus();
        await tester.pumpAndSettle();
        await _press(tester, LogicalKeyboardKey.enter);
      }

      await openDrawer();
      _node(tester, opener).requestFocus();
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.enter);
      expect(find.byKey(const ValueKey('tv-favorites-panel')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-favorites-panel-display')), findsNothing);
      expect(_node(tester, find.byKey(const ValueKey('tv-platform-panel-all'))).hasFocus, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_node(tester, opener).hasPrimaryFocus, isTrue);
      await _press(tester, LogicalKeyboardKey.enter);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(_node(tester, find.byKey(const ValueKey('tv-platform-panel-kick'))).hasFocus, isTrue);
      await captureQaFrame(tester, 'issue333-tv-picker-dpad-last');
      await _press(tester, LogicalKeyboardKey.enter);
      expect(_node(tester, opener).hasPrimaryFocus, isTrue);
      final platformTabs = tester
          .widgetList<TvTabBar>(find.byType(TvTabBar))
          .where((bar) => bar.tabs.any((tab) => tab.id == 'kick'))
          .single;
      expect(platformTabs.tabs[platformTabs.selected].id, 'kick');
      await tester.runAsync(() => f.services.store.roomListPreferences.setHideEmptyFavoritePlatforms(true));
      await _settle(tester);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(tester.widget<TvButton>(find.byKey(const ValueKey('tv-platform-panel-kick'))).selected, isTrue);
      expect(find.byKey(const ValueKey('tv-platform-panel-bilibili')), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await closeDrawer();
      final tagOpener = find.byKey(ValueKey('tv-tab-${f.tag.id}'));
      _node(tester, tagOpener).requestFocus();
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.enter);
      await openDrawer();
      _node(tester, opener).requestFocus();
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.enter);
      expect(find.byKey(const ValueKey('tv-platform-panel-huya')), findsNothing);
      expect(find.byKey(const ValueKey('tv-platform-panel-kick')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await closeDrawer();
      _node(tester, find.byKey(const ValueKey('tv-tab-replay'))).requestFocus();
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.enter);
      await openDrawer();
      _node(tester, opener).requestFocus();
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.enter);
      expect(find.byKey(const ValueKey('tv-platform-panel-all')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-platform-panel-kick')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-platform-panel-douyu')), findsNothing);
      expect(tester.widget<TvButton>(find.byKey(const ValueKey('tv-platform-panel-kick'))).selected, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('tv-setting-fav-drawer-sort')).hitTestable());
        await Future<void>.delayed(const Duration(seconds: 1));
        await tester.pump();
      });
      await tester.pumpAndSettle();
      final restore = find.text(i18n('favorite_show_empty_platforms'));
      await tester.ensureVisible(restore);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(restore.hitTestable());
        await Future<void>.delayed(const Duration(seconds: 1));
      });
      await tester.pumpAndSettle();
      expect((await tester.runAsync(f.services.store.roomListPreferences.read))!.hideEmptyFavoritePlatforms, isFalse);
      await captureQaFrame(tester, 'issue333-tv-restored');
      _noRequests(f.sites);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('issue333 no-follow page keeps an explicit restore action', (tester) async {
    final f = await _pump(tester, empty: true);
    await tester.runAsync(() => f.services.store.roomListPreferences.setHideEmptyFavoritePlatforms(true));
    await _settle(tester);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('favorite-sort')).hitTestable());
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
    });
    await tester.pumpAndSettle();
    final restore = find.byKey(const ValueKey('room-list-option-@empty-platforms'));
    await tester.ensureVisible(restore);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(restore.hitTestable());
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    expect((await tester.runAsync(f.services.store.roomListPreferences.read))!.hideEmptyFavoritePlatforms, isFalse);
    expect(await tester.runAsync(f.services.store.follows.all), isEmpty);
    _noRequests(f.sites);
  });

  testWidgets('issue333 shared ordinary picker keeps original Popular keys and configuration action by default', (
    tester,
  ) async {
    await tester.runAsync(loadStrings);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PlatformPicker(ids: ['douyu'], current: 0)),
      ),
    );
    expect(find.byKey(const ValueKey('popular-platform-picker')), findsOneWidget);
    expect(find.byKey(const ValueKey('popular-platform-settings')), findsOneWidget);
    expect(find.byKey(const ValueKey('popular-platform-douyu')), findsOneWidget);
  });
}
