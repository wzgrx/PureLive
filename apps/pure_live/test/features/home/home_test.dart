import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/app.dart';
import 'package:pure_live/app/fonts.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/startup.dart';
import 'package:pure_live/features/areas/areas_page.dart';
import 'package:pure_live/features/favorite/favorite_page.dart';
import 'package:pure_live/features/home/home_page.dart';
import 'package:pure_live/features/home/home_views.dart';
import 'package:pure_live/features/live_play/live_play_page.dart';
import 'package:pure_live/features/popular/popular_page.dart';
import 'package:pure_live/features/recorder/recorder_page.dart';
import 'package:pure_live/features/search/search_page.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/app_router.dart';
import 'package:pure_live/routes/route_observer.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/images.dart';
import 'package:pure_live/shared/navigation/home_menu.dart';
import 'package:pure_live/shared/navigation/home_menu_button.dart';

import '../../qa_capture.dart';
import '../../support.dart';

Future<AppServices> _pump(
  WidgetTester tester, {
  required double width,
  double height = 900,
  List<String>? menus,
  bool bottomBarOnWide = false,
  bool compactBar = false,
  bool qaFont = false,
}) async {
  tester.view
    ..physicalSize = Size(width, height)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final services = (await tester.runAsync(() async {
    final services = await testServices();
    await services.store.settings.set(Settings.showSplashPage, false);
    if (menus != null) await services.store.settings.set(Settings.savedMenuIds, menus);
    if (bottomBarOnWide) await services.store.settings.set(Settings.homeBottomBarOnWide, true);
    if (compactBar) await services.store.settings.set(Settings.homeBottomBarCompact, true);
    return services;
  }))!;
  final strings = (await tester.runAsync(loadStrings))!;
  await prepareQaFonts(tester);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appServicesProvider.overrideWithValue(services)],
      child: PureLiveApp(strings: strings, bundle: FileAssetBundle()),
    ),
  );
  await tester.pumpAndSettle();
  final font = Platform.environment['PURELIVE_QA_FONT'];
  if (qaFont && Platform.environment['PURELIVE_QA_DIR']?.isNotEmpty == true && font?.isNotEmpty == true) {
    final fonts = ProviderScope.containerOf(tester.element(find.byType(PureLiveApp))).read(fontLibraryProvider);
    await tester.runAsync(() async {
      final folder = Directory('${fonts.root.path}/PureLiveQa314');
      await folder.create(recursive: true);
      await File(font!).copy('${folder.path}/review.ttf');
      expect(await fonts.load('PureLiveQa314'), isTrue);
      await services.store.settings.set(Settings.fontFamilyName, 'PureLiveQa314');
    });
    await tester.pumpAndSettle();
  }
  return services;
}

void main() {
  testWidgets('Wave 1 mobile portrait restores 1-tap search and clean 2-section home menu without dual overflow', (
    tester,
  ) async {
    final services = await _pump(
      tester,
      width: 393,
      height: 852,
      menus: ['popular', 'favorites', 'areas', 'record'],
      qaFont: true,
    );
    try {
      await tester.runAsync(() => services.store.settings.set(Settings.enableMultiView, true));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-search')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-more')), findsNothing);
      await captureQaFrame(tester, 'issue314-portrait-home');
      await tester.tap(find.byKey(const ValueKey('home-menu')));
      await tester.pumpAndSettle();
      for (final id in ['history', 'openLink', 'multiview', 'replay', 'settings']) {
        expect(find.byKey(ValueKey('home-menu-$id')), findsOneWidget, reason: id);
      }
      expect(find.byKey(const ValueKey('home-menu-about')), findsNothing);
      expect(find.byKey(const ValueKey('home-menu-backup')), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final desktop in [false, true]) {
    testWidgets('Wave 1 narrow non-compact shell keeps 1-tap search without dual overflow, desktop=$desktop', (
      tester,
    ) async {
      final services = await _pump(
        tester,
        width: desktop ? 393 : 852,
        height: desktop ? 852 : 393,
        bottomBarOnWide: !desktop,
      );
      try {
        expect(find.byKey(const ValueKey('home-menu')), findsOneWidget);
        expect(find.byKey(const ValueKey('home-search')), findsOneWidget);
        expect(find.byKey(const ValueKey('home-more')), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      }
    }, variant: TargetPlatformVariant.only(desktop ? TargetPlatform.windows : TargetPlatform.android));
  }
  testWidgets('single custom home destination keeps 1-tap search while disabled multiview stays hidden', (
    tester,
  ) async {
    final services = await _pump(tester, width: 393, height: 852, menus: ['favorites']);
    try {
      await tester.runAsync(() => services.store.settings.set(Settings.enableMultiView, false));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-menu')));
      await tester.pumpAndSettle();
      for (final id in ['history', 'openLink', 'replay', 'settings']) {
        expect(find.byKey(ValueKey('home-menu-$id')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('home-menu-multiview')), findsNothing);
      await tester.tapAt(const Offset(200, 600));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-search')));
      await tester.pumpAndSettle();
      expect(tester.widget<SearchPage>(find.byType(SearchPage)).route.path, RoutePath.kSearch);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final dark in [false, true]) {
    testWidgets('issue 200: custom tablet wallpaper joins rail safe areas and app bar, dark=$dark', (tester) async {
      final services = await _pump(tester, width: 1024, height: 768);
      addTearDown(() => tester.runAsync(services.close));
      tester.view.padding = const FakeViewPadding(top: 28, bottom: 20, left: 8);
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        const bounds = ui.Rect.fromLTWH(0, 0, 1024, 768);
        canvas.drawRect(
          bounds,
          ui.Paint()
            ..shader = ui.Gradient.linear(ui.Offset.zero, const ui.Offset(1024, 768), [
              const ui.Color(0xff126d78),
              const ui.Color(0xff503b89),
            ]),
        );
        for (var i = 0; i < 9; i++) {
          canvas.drawCircle(
            ui.Offset(i * 150, 180 + (i % 3) * 210),
            110,
            ui.Paint()..color = const ui.Color(0x408bdbd5),
          );
        }
        final picture = recorder.endRecording();
        final image = await picture.toImage(1024, 768);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        picture.dispose();
        final folder = Directory('${services.dataRoot.path}/custom_background')..createSync(recursive: true);
        File('${folder.path}/background-200.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        await services.store.settings.set(Settings.customBackground, {
          'kind': 'image',
          'file': 'background-200.png',
          'mask': 0.25,
        });
        await services.store.settings.set(Settings.themeMode, dark ? 'Dark' : 'Light');
      });
      for (var n = 0; n < 8; n++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final rail = find.byKey(const ValueKey('home-rail'));
      final material = tester.widget<Material>(rail);
      expect(material.color!.a, lessThan(1), reason: 'the rail must reveal the wallpaper surface');
      final surface = find.byKey(const ValueKey('home-rail-surface'));
      final shell = tester.widget<Scaffold>(find.ancestor(of: surface, matching: find.byType(Scaffold)).first);
      final bounds = tester.getRect(find.byWidget(shell.body!));
      expect(tester.getRect(surface).top, bounds.top);
      expect(tester.getRect(surface).bottom, bounds.bottom, reason: 'the entire shell safe area shares the surface');
      final bar = find.byType(AppBar).first;
      expect(Theme.of(tester.element(bar)).appBarTheme.backgroundColor!.a, lessThan(1));
      expect(
        tester.getRect(bar).top,
        bounds.top,
        reason: 'tab AppBar consumes status-bar padding internally with zero top SafeArea bleed (BR-015)',
      );
      await captureQaFrame(tester, 'issue200-tablet-${dark ? 'Dark' : 'Light'}');
      await tester.runAsync(() => services.store.settings.set(Settings.customBackground, <String, Object?>{}));
      await tester.pumpAndSettle();
      expect(tester.widget<Material>(rail).color!.a, 1, reason: 'disabled backgrounds keep the original opaque theme');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('A06.9: a mouse drags the short desktop rail scrollbar thumb', (tester) async {
    final services = await _pump(tester, width: 1000, height: 400);
    addTearDown(() => tester.runAsync(services.close));
    final rail = find.byKey(const ValueKey('home-rail'));
    final scrollable = find.descendant(of: rail, matching: find.byType(Scrollable)).first;
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(100));
    final bounds = tester.getRect(rail);
    await tester.sendEventToBinding(PointerScrollEvent(position: bounds.center, scrollDelta: const Offset(0, 30)));
    await tester.pumpAndSettle();
    final before = position.pixels;
    expect(before, greaterThan(0));
    final start = Offset(bounds.right - 4, bounds.top + 50);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: start);
    await tester.pump(const Duration(seconds: 1));
    await mouse.down(start);
    await mouse.moveBy(const Offset(0, 120));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(before + 50), reason: 'the thumb, not the content, was dragged');
    expect(tester.takeException(), isNull);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  for (final glass in [true, false]) {
    for (final menu in HomeMenu.values) {
      for (final single in [true, false]) {
        testWidgets('hidden navigation keeps content outside system insets: ${menu.id}, glass=$glass, single=$single', (
          tester,
        ) async {
          final services = await _pump(
            tester,
            width: 400,
            menus: [menu.id, if (!single) ...HomeMenu.values.where((other) => other != menu).map((other) => other.id)],
          );
          addTearDown(() => tester.runAsync(services.close));
          tester.view.padding = const FakeViewPadding(left: 12, top: 48, right: 8, bottom: 24);
          tester.view.viewPadding = const FakeViewPadding(left: 12, top: 48, right: 8, bottom: 24);
          await tester.runAsync(() async {
            await services.store.settings.set(Settings.liquidGlass, glass);
            await services.store.settings.set(Settings.homeNavigationAutoHide, true);
          });
          await tester.pumpAndSettle();
          final page = find.byType(switch (menu) {
            HomeMenu.favorites => FavoritePage,
            HomeMenu.popular => PopularPage,
            HomeMenu.areas => AreasPage,
            HomeMenu.record => RecorderPage,
          });
          final element = tester.element(page);
          void scroll(double delta) => ScrollUpdateNotification(
            metrics: FixedScrollMetrics(
              minScrollExtent: 0,
              maxScrollExtent: 2000,
              pixels: 300,
              viewportDimension: 700,
              axisDirection: AxisDirection.down,
              devicePixelRatio: 1,
            ),
            context: element,
            scrollDelta: delta,
            dragDetails: DragUpdateDetails(globalPosition: Offset.zero, delta: Offset(0, -delta)),
          ).dispatch(element);
          scroll(30);
          await tester.pumpAndSettle();
          expect(find.byType(AppBar), findsNothing);
          final scaffold = tester.widget<Scaffold>(find.descendant(of: page, matching: find.byType(Scaffold)).first);
          final bounds = tester.getRect(find.byWidget(scaffold.body!));
          expect(bounds.top, greaterThanOrEqualTo(48), reason: 'content must stay below the status bar');
          expect(bounds.left, greaterThanOrEqualTo(12), reason: 'content must avoid the left cutout');
          expect(bounds.right, lessThanOrEqualTo(392), reason: 'content must avoid the right cutout');
          expect(bounds.bottom, lessThanOrEqualTo(876), reason: 'content must avoid system navigation');
          scroll(-30);
          await tester.pumpAndSettle();
          expect(find.byType(AppBar), findsOneWidget);
          expect(tester.element(page), same(element), reason: 'inset changes must preserve the live page state');
          await tester.pumpWidget(const SizedBox.shrink());
        }, variant: TargetPlatformVariant.only(TargetPlatform.android));
      }
    }
  }

  testWidgets('issue 65: hiding navigation removes the followed-platform header too', (tester) async {
    final services = await _pump(tester, width: 400);
    addTearDown(() => tester.runAsync(services.close));
    await tester.runAsync(() async {
      await services.store.settings.set(Settings.liquidGlass, false);
      await services.store.settings.set(Settings.homeNavigationAutoHide, true);
      await services.store.follows.add(LiveRoom(platform: SiteIds.bilibili, roomId: 'qa-header', nick: 'QA'));
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('favorite-platform-tabs')), findsOneWidget);
    final context = tester.element(find.byType(FavoritePage));
    ScrollUpdateNotification(
      metrics: FixedScrollMetrics(
        minScrollExtent: 0,
        maxScrollExtent: 2000,
        pixels: 300,
        viewportDimension: 700,
        axisDirection: AxisDirection.down,
        devicePixelRatio: 1,
      ),
      context: context,
      scrollDelta: 30,
      dragDetails: DragUpdateDetails(globalPosition: Offset.zero, delta: const Offset(0, -30)),
    ).dispatch(context);
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing, reason: 'the complete header, including the platform row, must hide');
    expect(find.byKey(const ValueKey('favorite-platform-tabs')), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('issue 65: navigation label options preserve accessible names', (tester) async {
    final services = await _pump(tester, width: 1280);
    await tester.runAsync(
      () => services.store.settings.set(
        const BoolSetting('desktopNavigationLabels', section: 'theme', defaultValue: true),
        false,
      ),
    );
    await tester.pumpAndSettle();
    final rail = find.byKey(const ValueKey('home-rail'));
    expect(find.descendant(of: rail, matching: find.byType(Text)), findsNothing);
    expect(
      find.descendant(
        of: rail,
        matching: find.byWidgetPredicate((widget) => widget is Tooltip && widget.message == '搜索直播'),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('issue 65: Android hides both navigation bars on vertical user scroll and restores them', (tester) async {
    final services = await _pump(tester, width: 400);
    await tester.runAsync(() async {
      await services.store.settings.set(Settings.liquidGlass, false);
      await services.store.settings.set(
        const BoolSetting('homeNavigationAutoHide', section: 'theme', defaultValue: false),
        true,
      );
    });
    await tester.pumpAndSettle();
    void scroll(double delta, AxisDirection axis, {bool user = true, double pixels = 300}) {
      final context = tester.element(find.byType(FavoritePage));
      ScrollUpdateNotification(
        metrics: FixedScrollMetrics(
          minScrollExtent: 0,
          maxScrollExtent: 2000,
          pixels: pixels,
          viewportDimension: 700,
          axisDirection: axis,
          devicePixelRatio: 1,
        ),
        context: context,
        scrollDelta: delta,
        dragDetails: user ? DragUpdateDetails(globalPosition: Offset.zero, delta: Offset(0, -delta)) : null,
      ).dispatch(context);
    }

    expect(find.byType(NavigationBar), findsOneWidget);
    scroll(30, AxisDirection.right);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget, reason: 'horizontal paging leaves navigation visible');
    scroll(30, AxisDirection.down, user: false);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget, reason: 'programmatic scrolling leaves navigation visible');
    scroll(30, AxisDirection.down);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    scroll(0, AxisDirection.down, user: false, pixels: 0);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget, reason: 'the jump-to-top action restores navigation too');
    scroll(30, AxisDirection.down);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    scroll(-30, AxisDirection.down);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.getSize(find.byType(AppBar)).height, greaterThan(0));
    scroll(30, AxisDirection.down);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    scroll(-2, AxisDirection.down, pixels: 0);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget, reason: 'returning to the start always restores navigation');
    scroll(30, AxisDirection.down);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(700, 400);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-rail')), findsOneWidget, reason: 'rotation restores the navigation layout');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final glass in [true, false]) {
    testWidgets('issue 65: mobile labels can be hidden in either bottom bar (glass=$glass)', (tester) async {
      final services = await _pump(tester, width: 400);
      addTearDown(() => tester.runAsync(services.close));
      await tester.runAsync(() async {
        await services.store.settings.set(Settings.liquidGlass, glass);
        await services.store.settings.set(Settings.mobileNavigationLabels, false);
        await services.store.settings.set(Settings.homeNavigationAutoHide, true);
      });
      await tester.pumpAndSettle();
      if (glass) {
        expect(tester.widget<LiquidGlassBar>(find.byType(LiquidGlassBar)).showLabels, isFalse);
        expect(find.descendant(of: find.byType(LiquidGlassBar), matching: find.byType(Text)), findsNothing);
      } else {
        expect(
          tester.widget<NavigationBar>(find.byType(NavigationBar)).labelBehavior,
          NavigationDestinationLabelBehavior.alwaysHide,
        );
      }
      final context = tester.element(find.byType(FavoritePage));
      ScrollUpdateNotification(
        metrics: FixedScrollMetrics(
          minScrollExtent: 0,
          maxScrollExtent: 2000,
          pixels: 300,
          viewportDimension: 700,
          axisDirection: AxisDirection.down,
          devicePixelRatio: 1,
        ),
        context: context,
        scrollDelta: 30,
        dragDetails: DragUpdateDetails(globalPosition: Offset.zero, delta: const Offset(0, -30)),
      ).dispatch(context);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(LiquidGlassBar), findsNothing);
      await tester.runAsync(() => services.store.settings.set(Settings.homeNavigationAutoHide, false));
      await tester.pumpAndSettle();
      expect(glass ? find.byType(LiquidGlassBar) : find.byType(NavigationBar), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  test("every page 3.x registered has a route, each built by its page folder's class", () {
    expect(
      {RoutePath.kInitial, ...pageRoutes.keys},
      {
        RoutePath.kInitial, RoutePath.kSignIn, RoutePath.kMine, RoutePath.kUserManage, RoutePath.kFavorite, //
        RoutePath.kPopular, RoutePath.kAreas, RoutePath.kSettings, RoutePath.kHistory, RoutePath.kSearch,
        RoutePath.kBackup, RoutePath.kIptv, RoutePath.kAbout, RoutePath.kAreaRooms, RoutePath.kLivePlay,
        RoutePath.kMultiview, RoutePath.kSettingsAccount, RoutePath.kBiliBiliWebLogin, RoutePath.kBiliBiliQRLogin,
        RoutePath.kSettingsDanmuShield, RoutePath.kSettingsHotAreas, RoutePath.kVersionHistory, RoutePath.kToolbox,
        RoutePath.kFavoriteAreas, RoutePath.kHuyaCookie, RoutePath.kDouyuAccountCookie, RoutePath.kDouyinCookie,
        RoutePath.kDouyuCookie, RoutePath.kTwitchCookie, RoutePath.kYyCookie, RoutePath.kSoop,
        RoutePath.kKuaishouCookie, RoutePath.kWebDavPage, RoutePath.kSplash, RoutePath.kVersionPage,
        RoutePath.kRecordPage, RoutePath.kRecorder, RoutePath.kRecordSettings, RoutePath.kWebSearch,
        RoutePath.kSettingsTags,
        RoutePath.kRemoteSync,
        RoutePath.kPlaybackRemote,
        RoutePath.kScreenMirror,
        RoutePath.kDouyuVod,
        RoutePath.kHuyaArchives,
        RoutePath.kReplayArchives,
        RoutePath.kArchivePlayer,
        RoutePath.kVideoCatalog,
        RoutePath.kWatchJournal,
        RoutePath.kFollowBatch,
        RoutePath.kQrScan,
        // U.2k: the local interaction settings (3.x pushed the page directly).
        RoutePath.kLocalInteraction,
        // U.11a: the log page moved out of the backup page (3.x) into settings.
        RoutePath.kLogs,
        // F02 c1: 设置 → 弹幕, the live room's danmaku settings on a page of their own.
        RoutePath.kDanmakuSettings,
        RoutePath.kLiveTranslation,
        RoutePath.kProxySubscriptions,
      },
    );
  });

  test('menus: saved order, unknown and repeated ids dropped, the same on the bar and the rail', () {
    expect(HomeMenu.fromIds(['areas', 'bogus', 'favorites', 'areas']), [HomeMenu.areas, HomeMenu.favorites]);
    // U.3b c3: the recording centre is a destination on the rail too.
    expect(visibleHomeMenus(['record', 'popular']), [HomeMenu.record, HomeMenu.popular]);
    // Nothing usable saved: every destination (3.x showed an empty page).
    expect(visibleHomeMenus(['bogus']), HomeMenu.values);
  });

  testWidgets('A06.5 c1: Android system bars are see-through; their icons follow the theme, also when it changes', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final services = await _pump(tester, width: 400);
      for (final (mode, icons) in [('Light', Brightness.dark), ('Dark', Brightness.light)]) {
        await tester.runAsync(() => services.store.settings.set(Settings.themeMode, mode));
        await tester.pumpAndSettle();
        final style = SystemChrome.latestStyle!;
        expect(style.systemNavigationBarColor, const Color(0x00000000), reason: mode);
        expect(style.systemNavigationBarDividerColor, const Color(0x00000000), reason: mode);
        expect(style.systemNavigationBarIconBrightness, icons, reason: mode);
        expect(style.statusBarColor, const Color(0x00000000), reason: mode);
        expect(style.statusBarIconBrightness, icons, reason: mode);
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('phone: bottom bar of the saved menus; follows again refreshes them', (tester) async {
    final services = await _pump(tester, width: 400);
    // A01.6: liquid glass by default.
    expect(find.byType(LiquidGlassBar), findsOneWidget);
    expect(find.byWidgetPredicate((widget) => '${widget.key}'.contains('home-nav-')), findsNWidgets(4));
    expect(find.widgetWithText(AppBar, '已开播'), findsOneWidget);

    await tester.tap(_navItem('热门'));
    await tester.pumpAndSettle();
    // U.4b: the popular page's title place holds its platform tabs (3.x).
    expect(find.byType(PopularPage), findsOneWidget);

    await tester.tap(_navItem('关注'));
    await tester.pumpAndSettle();
    final before = HomeSignals.favoritesReselected.value;
    await tester.tap(_navItem('关注'));
    await tester.pumpAndSettle();
    expect(HomeSignals.favoritesReselected.value, before + 1);

    // One destination: no bar (3.x).
    await tester.runAsync(() => services.store.settings.set(Settings.savedMenuIds, ['popular']));
    await tester.pumpAndSettle();
    expect(find.byType(LiquidGlassBar), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    // U.4b: the popular page's title place holds its platform tabs (3.x).
    expect(find.byType(PopularPage), findsOneWidget);
    await tester.runAsync(services.close);
  });

  testWidgets('phone bar: top-left 2-section menu and top-right 1-tap search (BR-016, BR-018)', (tester) async {
    final services = await _pump(tester, width: 393);
    final bar = find.widgetWithText(AppBar, '已开播');
    final menu = find.descendant(of: bar, matching: find.byTooltip('菜单'));
    final search = find.descendant(of: bar, matching: find.byKey(const ValueKey('home-search')));
    expect(menu, findsOneWidget);
    expect(search, findsOneWidget);
    expect(find.descendant(of: bar, matching: find.byTooltip('更多')), findsNothing);
    expect(find.descendant(of: menu, matching: find.byIcon(AppIcons.appMenu)), findsOneWidget);
    expect(find.descendant(of: search, matching: find.byIcon(AppIcons.search)), findsOneWidget);
    expect(find.byIcon(Remix.menu_search_line), findsNothing);
    expect(tester.getCenter(menu).dx, lessThan(60));
    expect(tester.getCenter(search).dx, greaterThan(330));
    final target = find.ancestor(of: menu, matching: find.byType(IconButton)).first;
    expect(tester.getSize(target).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(search).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(search).height, greaterThanOrEqualTo(48));

    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(liveRouteObserver.currentRoute.value, RoutePath.kSearch);
    AppNavigator.back();
    await tester.pumpAndSettle();
    await tester.runAsync(services.close);
  });

  testWidgets('phone bottom bar: four destinations, their order and icons; areas has the shapes (U.3a c7)', (
    tester,
  ) async {
    final services = await _pump(tester, width: 393);
    final ids = ['favorites', 'popular', 'areas', 'record'];
    final rects = [for (final id in ids) tester.getRect(find.byKey(ValueKey('home-nav-$id')))];
    for (var i = 1; i < rects.length; i++) {
      expect(rects[i].left, greaterThan(rects[i - 1].left));
    }
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-nav-favorites')),
        matching: find.byIcon(AppIcons.homeFavoritesSelected),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const ValueKey('home-nav-areas')), matching: find.byIcon(Remix.shapes_line)),
      findsOneWidget,
    );
    expect(find.byIcon(Remix.apps_2_line), findsNothing);
    expect(
      find.descendant(of: find.byKey(const ValueKey('home-nav-record')), matching: find.byIcon(AppIcons.homeRecord)),
      findsOneWidget,
    );
    await tester.runAsync(services.close);
  });

  testWidgets('phone menu: search, history, link and multi-view join the original settings, about and backup', (
    tester,
  ) async {
    final services = await _pump(tester, width: 393);
    final tokens = LiveColorTokens.of(tester.element(find.byType(HomePage)));
    final bar = find.widgetWithText(AppBar, '已开播');

    Future<void> checkMenu(Finder button, List<(String, String, IconData)> rows, {required bool right}) async {
      await tester.tap(button);
      await tester.pumpAndSettle();
      final buttonRect = tester.getRect(find.ancestor(of: button, matching: find.byType(IconButton)).first);
      double? top;
      for (final (key, label, icon) in rows) {
        final row = find.byKey(ValueKey(key));
        expect(row, findsOneWidget, reason: label);
        final rect = tester.getRect(row);
        expect(rect.height, 48, reason: label);
        if (top != null) expect(rect.top, greaterThan(top), reason: label);
        top = rect.top;
        final text = tester.widget<Text>(find.descendant(of: row, matching: find.text(label)));
        expect(text.style?.fontSize, 14, reason: label);
        final iconWidget = tester.widget<Icon>(find.descendant(of: row, matching: find.byIcon(icon)));
        expect(iconWidget.size, AppIconSizes.md, reason: label);
        expect(iconWidget.color, tokens.inkSecondary, reason: label);
        // Next to the button, below it.
        expect(rect.top, greaterThan(buttonRect.bottom), reason: label);
        // Lined up with the button, but Material keeps menus 8 from the
        // screen's edge.
        if (right) {
          expect(rect.right, closeTo(math.min(buttonRect.right, 393 - 8), 1), reason: label);
        } else {
          expect(rect.left, closeTo(math.max(buttonRect.left, 8), 1), reason: label);
        }
      }
      final menuMaterial = tester.widget<Material>(
        find.ancestor(of: find.byKey(ValueKey(rows.first.$1)), matching: find.byType(Material)).first,
      );
      expect(menuMaterial.color, tokens.elevated);
      expect((menuMaterial.shape! as RoundedRectangleBorder).borderRadius, AppRadii.menu);
      await tester.tapAt(const Offset(200, 600));
      await tester.pumpAndSettle();
    }

    await checkMenu(find.descendant(of: bar, matching: find.byTooltip('菜单')), [
      ('home-menu-history', '观看记录', AppIcons.watchHistory),
      ('home-menu-openLink', '链接解析', AppIcons.openLink),
      ('home-menu-multiview', '多画面', AppIcons.multiview),
      ('home-menu-replay', '直播回放', AppIcons.vodCatalog),
      ('home-menu-settings', '设置', AppIcons.settings),
    ], right: false);
    expect(find.text('历史记录'), findsNothing);
    expect(find.text('链接访问'), findsNothing);

    // Multi-view off leaves all other menu actions reachable and drops redundant about/backup.
    await tester.runAsync(() => services.store.settings.set(Settings.enableMultiView, false));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: bar, matching: find.byTooltip('菜单')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-menu-multiview')), findsNothing);
    expect(find.byKey(const ValueKey('home-menu-about')), findsNothing);
    expect(find.byKey(const ValueKey('home-menu-backup')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('home-menu-history')));
    await tester.pumpAndSettle();
    expect(liveRouteObserver.currentRoute.value, RoutePath.kHistory);
    AppNavigator.back();
    await tester.pumpAndSettle();

    await tester.tap(find.descendant(of: bar, matching: find.byTooltip('菜单')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-menu-settings')));
    await tester.pumpAndSettle();
    expect(liveRouteObserver.currentRoute.value, RoutePath.kSettings);
    // Router-level Escape pops secondary pages cleanly (DS-067).
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(liveRouteObserver.currentRoute.value, RoutePath.kInitial);
    await tester.runAsync(services.close);
  });

  test('the app menu: drops redundant about/backup and adds new window last on desktop', () {
    expect(appMenuItems(newWindow: false), [AppMenuItem.settings]);
    expect(appMenuItems(newWindow: true), [AppMenuItem.settings, AppMenuItem.newWindow]);
    expect(AppMenuItem.newWindow.icon, AppIcons.newPlayerWindow);
    expect(homeActions(multiView: true), HomeAction.values);
    expect(homeActions(multiView: false), [HomeAction.search, HomeAction.history, HomeAction.openLink]);
  });

  testWidgets('phone recording tab: folder, settings, and 1-tap search stay visible without dual overflow', (
    tester,
  ) async {
    final services = await _pump(tester, width: 393);
    await tester.tap(find.byKey(const ValueKey('home-nav-record')));
    await tester.pumpAndSettle();
    final bar = find.widgetWithText(AppBar, '录制中心');
    expect(find.descendant(of: bar, matching: find.byTooltip('菜单')), findsOneWidget);
    expect(find.descendant(of: bar, matching: find.byKey(const ValueKey('recorder-settings'))), findsOneWidget);
    expect(find.descendant(of: bar, matching: find.byKey(const ValueKey('home-search'))), findsOneWidget);
    expect(find.descendant(of: bar, matching: find.byTooltip('更多')), findsNothing);
    await tester.tap(find.descendant(of: bar, matching: find.byTooltip('菜单')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-menu-history')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-menu-settings')), findsOneWidget);
    await tester.runAsync(services.close);
  });

  testWidgets(
    'rail from 600: right-side-up collapsible 88/208 rail with destinations on top and Settings pinned bottom',
    (tester) async {
      final services = await _pump(tester, width: 1280, height: 800);
      expect(find.byKey(const ValueKey('home-rail')), findsOneWidget);
      expect(find.byType(LiquidGlassBar), findsNothing);
      // The page bars have no menu buttons on the rail, and the rail retires the top-left popup.
      expect(find.descendant(of: find.byType(AppBar), matching: find.byTooltip('更多')), findsNothing);
      expect(find.byKey(const ValueKey('home-menu')), findsNothing);
      final rail = find.byKey(const ValueKey('home-rail'));
      expect(tester.getSize(rail).width, HomeRailMetrics.width);
      final order = [
        'home-rail-toggle',
        'home-nav-favorites',
        'home-nav-popular',
        'home-nav-areas',
        'home-nav-record',
        'home-rail-separator',
        'home-rail-search',
        'home-rail-history',
        'home-rail-openLink',
        'home-rail-multiview',
        'home-rail-replay',
        'home-rail-settings',
      ];
      final tops = [for (final key in order) tester.getRect(find.byKey(ValueKey(key))).top];
      for (var i = 1; i < tops.length; i++) {
        expect(tops[i], greaterThan(tops[i - 1]), reason: order[i]);
      }
      // Collapsed 88 px rail uses concise labels with zero truncation.
      for (final (key, label, icon) in [
        ('home-rail-search', '搜索', AppIcons.search),
        ('home-rail-history', '历史', AppIcons.watchHistory),
        ('home-rail-openLink', '链接', AppIcons.openLink),
        ('home-rail-multiview', '多画面', AppIcons.multiview),
        ('home-rail-settings', '设置', AppIcons.settings),
      ]) {
        final tool = find.byKey(ValueKey(key));
        expect(find.descendant(of: tool, matching: find.text(label)), findsOneWidget);
        expect(
          tester.getCenter(find.descendant(of: tool, matching: find.text(label))).dy,
          greaterThan(tester.getCenter(find.descendant(of: tool, matching: find.byIcon(icon))).dy),
        );
      }
      expect(find.descendant(of: rail, matching: find.byIcon(Remix.shapes_line)), findsOneWidget);

      // Expanding the rail transitions smoothly to 208 px with full horizontal labels.
      await tester.tap(find.byKey(const ValueKey('home-rail-toggle')));
      await tester.pumpAndSettle();
      expect(tester.getSize(rail).width, HomeRailMetrics.expandedWidth);
      expect(find.descendant(of: rail, matching: find.text('搜索直播')), findsOneWidget);
      expect(find.descendant(of: rail, matching: find.text('观看记录')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home-rail-toggle')));
      await tester.pumpAndSettle();
      expect(tester.getSize(rail).width, HomeRailMetrics.width);

      // The recording centre is a destination: the rail stays, no page is pushed.
      await tester.tap(find.byKey(const ValueKey('home-nav-record')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, '录制中心'), findsOneWidget);
      expect(rail, findsOneWidget);
      expect(liveRouteObserver.currentRoute.value, RoutePath.kInitial);
      expect(find.descendant(of: find.byType(AppBar), matching: find.byType(BackButton)), findsNothing);

      // Settings pinned at the bottom opens Settings directly.
      await tester.tap(find.byKey(const ValueKey('home-rail-settings')));
      await tester.pumpAndSettle();
      expect(liveRouteObserver.currentRoute.value, RoutePath.kSettings);
      AppNavigator.back();
      await tester.pumpAndSettle();

      // A rail tool opens its page.
      await tester.tap(find.byKey(const ValueKey('home-rail-history')));
      await tester.pumpAndSettle();
      expect(liveRouteObserver.currentRoute.value, RoutePath.kHistory);
      AppNavigator.back();
      await tester.pumpAndSettle();

      // Only the recording centre saved: one destination, never an empty page.
      await tester.runAsync(() => services.store.settings.set(Settings.savedMenuIds, ['record']));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-nav-record')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-nav-favorites')), findsNothing);
      expect(find.text('尚未选择任何菜单'), findsNothing);
      await tester.runAsync(services.close);
    },
  );

  testWidgets('the rail starts at 600 wide (U.3b c6; 3.x: above 680)', (tester) async {
    var services = await _pump(tester, width: 600);
    expect(find.byKey(const ValueKey('home-rail')), findsOneWidget);
    expect(find.byType(LiquidGlassBar), findsNothing);
    await tester.runAsync(services.close);
    await tester.pumpWidget(const SizedBox.shrink());

    services = await _pump(tester, width: 599);
    expect(find.byKey(const ValueKey('home-rail')), findsNothing);
    expect(find.byType(LiquidGlassBar), findsOneWidget);
    await tester.runAsync(services.close);
  });

  testWidgets('V02.6 (issue #4): a tablet may keep the bottom bar; the glass capsule stays narrow in the middle', (
    tester,
  ) async {
    var services = await _pump(tester, width: 1280, height: 800, bottomBarOnWide: true);
    expect(find.byKey(const ValueKey('home-rail')), findsNothing);
    final glass = find.byType(LiquidGlassBar);
    expect(glass, findsOneWidget);
    final capsule = tester.getRect(glass);
    expect(capsule.width, GlassMetrics.barMaxWidth);
    expect(capsule.center.dx, closeTo(640, 0.5));
    // The rail's tools are reached as on a phone: 2-section menu and 1-tap search.
    final bar = find.widgetWithText(AppBar, '已开播');
    for (final tooltip in ['菜单', '搜索直播']) {
      expect(
        find.descendant(of: bar, matching: find.byTooltip(tooltip)),
        findsOneWidget,
        reason: tooltip,
      );
    }
    expect(find.descendant(of: bar, matching: find.byTooltip('更多')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('home-nav-popular')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-rail')), findsNothing);
    await tester.runAsync(services.close);
    await tester.pumpWidget(const SizedBox.shrink());

    // A phone's capsule is as before: the width less the margins.
    services = await _pump(tester, width: 393, bottomBarOnWide: true);
    expect(tester.getRect(find.byType(LiquidGlassBar)).width, 393 - 2 * GlassMetrics.barMargin);
    await tester.runAsync(services.close);
    await tester.pumpWidget(const SizedBox.shrink());

    // Phones and tablets only: a desktop window keeps its rail.
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      services = await _pump(tester, width: 1280, height: 800, bottomBarOnWide: true);
      expect(find.byKey(const ValueKey('home-rail')), findsOneWidget);
      expect(find.byType(LiquidGlassBar), findsNothing);
      await tester.runAsync(services.close);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('issue 14: dragging the lower rail scrolls the whole short landscape rail', (tester) async {
    final services = await _pump(tester, width: 852, height: 393);
    final topToggle = find.byKey(const ValueKey('home-rail-toggle'));
    final initialTop = tester.getTopLeft(topToggle).dy;
    await tester.dragFrom(const Offset(40, 330), const Offset(0, -280));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(topToggle).dy, lessThan(initialTop - 40));
    final settings = find.byKey(const ValueKey('home-rail-settings'));
    await tester.ensureVisible(settings);
    await tester.pumpAndSettle();
    expect(settings.hitTestable(), findsOneWidget);
    await tester.dragFrom(const Offset(40, 150), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(topToggle.hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('home-nav-favorites')).hitTestable(), findsOneWidget);
    await tester.runAsync(services.close);
  });

  testWidgets('short landscape rail: every destination remains reachable with large text and safe areas', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 20);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 20);
    final services = await _pump(tester, width: 740, height: 280);
    expect(find.byKey(const ValueKey('home-rail')), findsOneWidget);
    final rail = tester.getRect(find.byKey(const ValueKey('home-rail')));
    for (final id in ['favorites', 'popular', 'areas', 'record']) {
      final target = find.byKey(ValueKey('home-nav-$id'));
      await tester.scrollUntilVisible(
        target,
        80,
        scrollable: find.descendant(of: find.byKey(const ValueKey('home-rail')), matching: find.byType(Scrollable)),
      );
      await tester.pumpAndSettle();
      expect(target.hitTestable(), findsOneWidget, reason: id);
      final rect = tester.getRect(target);
      expect(rect.bottom, lessThanOrEqualTo(rail.bottom), reason: id);
      expect(rect.top, greaterThanOrEqualTo(rail.top), reason: id);
    }
    await tester.dragFrom(rail.center, const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-rail-toggle')).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.runAsync(services.close);
  });

  testWidgets('A01.5, A01.6: liquid glass: the bar floats as a glass capsule over the page; off, the plain bar', (
    tester,
  ) async {
    // A status bar and a gesture area, as on a phone.
    tester.view.padding = const FakeViewPadding(top: 40, bottom: 20);
    tester.view.viewPadding = const FakeViewPadding(top: 40, bottom: 20);
    final services = await _pump(tester, width: 400);
    // On by default (A01.6). A capsule 12 in from the sides, 68 high, 6
    // above the gesture handle in the middle of the area (V02.11: 18 from
    // the bottom, not 20 + 12).
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.getRect(find.byType(LiquidGlassBar)), const Rect.fromLTRB(12, 814, 388, 882));
    // The page goes on under it, and its lists know how much it covers
    // (capsule + smudge-free bottom clearance).
    expect(tester.getRect(find.byType(FavoritePage)).bottom, 900);
    final page = tester.element(find.byType(FavoritePage));
    expect(GlassBarInset.of(page), 98);
    await tester.tap(_navItem('热门'));
    await tester.pumpAndSettle();
    expect(find.byType(PopularPage), findsOneWidget);

    // Held and dragged along the bar, the drop follows; let go over the
    // next destination, that one is chosen.
    final from = tester.getCenter(_navItem('热门'));
    final to = tester.getCenter(_navItem('分区'));
    await tester.dragFrom(from, Offset(to.dx - from.dx, 0));
    await tester.pumpAndSettle();
    expect(find.byType(AreasPage), findsOneWidget);
    // Dragged far past the last one it stays on the last one.
    await tester.dragFrom(to, const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(find.byType(RecorderPage), findsOneWidget);

    // A larger system font: no overflow.
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.platformDispatcher.clearTextScaleFactorTestValue();

    // The rail of a wide window has no glass.
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.byType(LiquidGlassBar), findsNothing);
    tester.view.physicalSize = const Size(400, 900);
    await tester.pumpAndSettle();

    // A01.8: the "玻璃质感" slider reaches the frosted bottom nav capsule.
    expect(tester.widget<LiquidGlassBar>(find.byType(LiquidGlassBar)).frost, 0.5);
    await tester.runAsync(() => services.store.settings.set(Settings.liquidGlassFrost, 0.9));
    await tester.pumpAndSettle();
    expect(tester.widget<LiquidGlassBar>(find.byType(LiquidGlassBar)).frost, 0.9);

    await tester.runAsync(() => services.store.settings.set(Settings.liquidGlass, false));
    await tester.pumpAndSettle();
    expect(find.byType(LiquidGlassBar), findsNothing);
    expect(tester.getRect(find.byType(NavigationBar)), const Rect.fromLTRB(0, 800, 400, 900));
    await tester.runAsync(services.close);
  });

  testWidgets('V02.11 (issue #9): the capsule sits just above the home indicator; the compact bars are lower', (
    tester,
  ) async {
    Rect capsule() => tester.getRect(find.byType(LiquidGlassBar));
    double inset() => GlassBarInset.of(tester.element(find.byType(FavoritePage)));
    // An iPhone: its home indicator at the bottom of the 34; the capsule 20
    // up instead of 34 + 12.
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(top: 59, bottom: 34);
      var services = await _pump(tester, width: 393, height: 852);
      expect(capsule(), const Rect.fromLTRB(12, 764, 381, 832));
      expect(inset(), 88 + AppSpacing.sm);
      await tester.runAsync(() => services.store.settings.set(Settings.homeBottomBarCompact, true));
      await tester.pumpAndSettle();
      expect(capsule(), const Rect.fromLTRB(12, 776, 381, 832));
      expect(inset(), 76 + AppSpacing.sm);
      // The plain bar: 64 instead of Material's 80, over the indicator's room.
      await tester.runAsync(() => services.store.settings.set(Settings.liquidGlass, false));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(NavigationBar)), const Rect.fromLTRB(0, 754, 393, 852));
      // A larger system font: neither compact bar overflows.
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.runAsync(() => services.store.settings.set(Settings.liquidGlass, true));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.runAsync(services.close);
      await tester.pumpWidget(const SizedBox.shrink());

      // Android's buttons: the capsule stays 12 above them.
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.padding = const FakeViewPadding(top: 40, bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(top: 40, bottom: 48);
      services = await _pump(tester, width: 393, height: 852);
      expect(capsule(), const Rect.fromLTRB(12, 724, 381, 792));
      await tester.runAsync(services.close);
      await tester.pumpWidget(const SizedBox.shrink());

      // No room at the bottom (gestures without a handle): 12, as before.
      tester.view.resetPadding();
      tester.view.resetViewPadding();
      services = await _pump(tester, width: 393, height: 852, compactBar: true);
      expect(capsule(), const Rect.fromLTRB(12, 784, 381, 840));
      await tester.runAsync(services.close);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a larger system font: bar, menus and rail do not overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    var services = await _pump(tester, width: 1280, height: 800);
    expect(tester.takeException(), isNull);
    await tester.runAsync(services.close);
    await tester.pumpWidget(const SizedBox.shrink());
    services = await _pump(tester, width: 393);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('菜单'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-menu-history')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-menu-settings')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(200, 600));
    await tester.pumpAndSettle();
    await tester.runAsync(services.close);
  });

  testWidgets('Z05.3: a language picked in the settings reaches the home under them at once, its state kept', (
    tester,
  ) async {
    final services = await _pump(tester, width: 393);
    final before = tester.state(find.byType(FavoritePage));
    Finder label(String text) =>
        find.descendant(of: find.byKey(const ValueKey('home-nav-favorites')), matching: find.text(text));
    expect(label('关注'), findsOneWidget);
    unawaited(AppNavigator.toNamed<void>(RoutePath.kSettings));
    await tester.pumpAndSettle();
    await tester.runAsync(() => services.store.settings.set(Settings.language, AppLanguage.ja.displayName));
    // The words load from the asset bundle off the test's fake clock.
    for (var i = 0; i < 20 && currentStrings?.language != AppLanguage.ja; i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect(currentStrings?.language, AppLanguage.ja);
    AppNavigator.back<void>();
    await tester.pumpAndSettle();
    expect(label('フォロー'), findsOneWidget);
    expect(find.textContaining('オンライン'), findsWidgets);
    expect(tester.state(find.byType(FavoritePage)), same(before));
    await tester.runAsync(services.close);
  });

  testWidgets('crossing the rail width keeps the page (its state is not rebuilt)', (tester) async {
    final services = await _pump(tester, width: 393);
    final before = tester.state(find.byType(FavoritePage));
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-rail')), findsOneWidget);
    expect(tester.state(find.byType(FavoritePage)), same(before));
    await tester.runAsync(services.close);
  });

  testWidgets('a live room opens with its room; a retired platform is refused', (tester) async {
    final services = await _pump(tester, width: 400);
    final toasts = <String>[];
    AppNavigator.toast = toasts.add;

    await AppNavigator.toLiveRoomDetail(
      liveRoom: LiveRoom(platform: 'huajiao', roomId: 'x'),
    );
    await tester.pumpAndSettle();
    expect(toasts.single, contains('下线'));
    expect(find.byType(LivePlayPage), findsNothing);

    await AppNavigator.toLiveRoomDetail(
      liveRoom: LiveRoom(platform: 'Bilibili', roomId: '23030429', nick: '主播'),
    );
    // A second tap while the room comes in is ignored (3.x).
    await AppNavigator.toLiveRoomDetail(
      liveRoom: LiveRoom(platform: 'huya', roomId: '1'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LivePlayPage), findsOneWidget);
    expect(find.text('主播'), findsWidgets);

    AppNavigator.back();
    await tester.pumpAndSettle();
    expect(find.byType(LivePlayPage), findsNothing);
    await tester.pump(AppNavigator.openGuard);
    await tester.runAsync(services.close);
  });

  testWidgets('splash first when it is on, then home; start-up work and image settings are wired', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(testServices))!;
    final strings = (await tester.runAsync(loadStrings))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: PureLiveApp(strings: strings, bundle: FileAssetBundle()),
      ),
    );
    await tester.pump();
    expect(find.text('欢迎使用'), findsOneWidget);
    // The follow check starts after the first frame; the splash waits for it.
    expect(AppStartup.followCheck, isNotNull);
    final config = LiveUiScope.of(tester.element(find.text('欢迎使用')));
    expect(config.imageHeaders?.call('https://i0.hdslb.com/a.jpg')?['Referer'], 'https://live.bilibili.com/');
    expect(config.imageHeaders?.call('https://img.example.com/a.jpg')?.containsKey('Referer'), isFalse);
    final epoch = config.imageCacheEpoch;
    imageCacheEpoch.value++;
    await tester.pump();
    expect(LiveUiScope.of(tester.element(find.text('欢迎使用'))).imageCacheEpoch, epoch + 1);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('欢迎使用'), findsNothing);
    expect(find.widgetWithText(AppBar, '已开播'), findsOneWidget);
    // The update check after two seconds stays quiet without a network.
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-version-dialog')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });

  testWidgets('Wave 1 BR-001/BR-006/DS-067: newly registered routes and global Escape respect open dialogs first', (
    tester,
  ) async {
    expect(pageRoutes.containsKey(RoutePath.kWatchJournal), isTrue);
    expect(pageRoutes.containsKey(RoutePath.kFollowBatch), isTrue);
    expect(pageRoutes.containsKey(RoutePath.kArchivePlayer), isTrue);
    expect(pageRoutes.containsKey(RoutePath.kQrScan), isTrue);
    expect(pageRoutes.containsKey(RoutePath.kRecorder), isTrue);
    expect(pageRoutes.containsKey(RoutePath.kRecordPage), isTrue);
    expect(pageRoutes.containsKey(RoutePath.kDouyuVod), isTrue);
    expect(pageRoutes.containsKey(RoutePath.kHuyaArchives), isTrue);

    final services = await _pump(tester, width: 1200);
    unawaited(AppNavigator.toNamed<void>(RoutePath.kToolbox));
    await tester.pumpAndSettle();
    expect(AppNavigator.router.canPop(), isTrue);

    // Open a modal dialog over the secondary route: Escape must close the dialog first, not pop the route.
    final routeContext = tester.element(find.byType(Scaffold).last);
    showDialog<void>(
      context: routeContext,
      builder: (context) => AppDialog(
        title: '测试弹窗',
        content: const Text('内容'),
        actions: [DialogCancelButton(onPressed: () => Navigator.pop(context))],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('测试弹窗'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('测试弹窗'), findsNothing);
    expect(AppNavigator.router.canPop(), isTrue, reason: 'Escape dismissed dialog without popping underlying route');

    // Second Escape on the secondary route itself pops back to Home.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(AppNavigator.router.canPop(), isFalse);
    expect(find.byKey(const ValueKey('home-rail')), findsOneWidget);
    await tester.runAsync(services.close);
  });
}

/// A destination of the home page's liquid glass bar.
Finder _navItem(String label) => find.descendant(of: find.byType(LiquidGlassBar), matching: find.text(label));
