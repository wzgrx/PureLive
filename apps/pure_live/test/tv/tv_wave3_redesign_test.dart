import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/routes/tv_router.dart';
import 'package:pure_live/tv/home/tv_home_page.dart';
import 'package:pure_live/tv/room/tv_danmaku_drawer.dart';
import 'package:pure_live/tv/settings/tv_settings_catalog.dart';
import 'package:pure_live/tv/tv_theme.dart';

import '../support.dart';

void main() {
  test('Wave 3 TV-001/TV-002: tvSettingsRootTitles maps shared routes explicitly without about fallback', () {
    expect(tvSettingsRootTitles[RoutePath.kPlaybackRemote], 'remote_control_title');
    expect(tvSettingsRootTitles[RoutePath.kMine], 'account_title');
    expect(tvSettingsRootTitles[RoutePath.kSettingsAccount], 'account_title');
    expect(tvSettingsRootTitles[RoutePath.kWebDavPage], 'webdav');
    expect(tvSettingsRootTitles[RoutePath.kLogs], 'log_manage');
    expect(tvSettingsRootTitles[RoutePath.kVersionPage], 'check_update');
    expect(tvSettingsRootTitles[RoutePath.kAbout], 'about');
    expect(tvSettingsRootTitles[RoutePath.kLiveTranslation], 'settings_cat_live_translation');
    expect(tvSettingsRootTitles[RoutePath.kProxySubscriptions], 'settings_cat_proxy_vpn');
    for (final path in [
      RoutePath.kMine,
      RoutePath.kSettingsAccount,
      RoutePath.kWebDavPage,
      RoutePath.kLogs,
      RoutePath.kVersionPage,
      RoutePath.kPlaybackRemote,
    ]) {
      expect(tvSettingsRootTitles[path], isNot('about'), reason: '$path must not fall back to about');
    }
  });

  test('Wave 3 TV-003/TV-010/TV-077: 5% overscan, capped scaling, distinct TV icons, and 6-category settings', () {
    const scale = TvScale(unit: 0.5, textScale: 2);
    final overscan = TvOverscan.padding(scale);
    expect(overscan.left, 48);
    expect(overscan.right, 48);
    expect(overscan.top, 28);
    expect(overscan.bottom, 28);
    expect(scale.pxTextCapped(42), closeTo(42 * 1.25, 0.01));
    expect(scale.pxTextCapped(42, maxScale: 1.15), closeTo(42 * 1.15, 0.01));
    expect(TvIcons.modeLive, isNot(TvIcons.menuIptv));
    expect(TvIcons.modeVideo, isNot(TvIcons.menuVideo));
    expect(TvIcons.wallpaperLocal, isNot(TvIcons.wallpaperLibrary));
    expect(TvSettingsCategory.values.map((c) => c.name).toList(), const [
      'appearance',
      'navigation',
      'playback',
      'danmaku',
      'accountSync',
      'system',
    ]);
  });

  test('Wave 3 TV-038/TV-064: setTvDanmakuVisible synchronizes enableDanmakuDisplay and hideDanmaku', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    addTearDown(store.close);
    await store.settings.set(Settings.hideDanmaku, true);
    await store.settings.set(Settings.enableDanmakuDisplay, false);

    await setTvDanmakuVisible(store.settings, visible: true);
    expect(store.settings.get(Settings.enableDanmakuDisplay), isTrue);
    expect(store.settings.get(Settings.hideDanmaku), isFalse);

    await setTvDanmakuVisible(store.settings, visible: false);
    expect(store.settings.get(Settings.enableDanmakuDisplay), isFalse);
    expect(store.settings.get(Settings.hideDanmaku), isFalse);
  });

  testWidgets('Wave 3 TV-003: TvSafeArea applies 5% overscan padding around its child', (tester) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData.fromView(tester.view),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: TvTheme(
            palette: TvPalette.of(
              ColorScheme.fromSeed(seedColor: const Color(0xFF4F8CFF), brightness: Brightness.dark),
            ),
            child: const TvSafeArea(child: SizedBox.expand(key: ValueKey('safe-body'))),
          ),
        ),
      ),
    );
    final rect = tester.getRect(find.byKey(const ValueKey('safe-body')));
    expect(rect.left, closeTo(48, 0.5));
    expect(rect.right, closeTo(960 - 48, 0.5));
    expect(rect.top, closeTo(28, 0.5));
    expect(rect.bottom, closeTo(540 - 28, 0.5));
  });

  testWidgets('Wave 3 Visual QA: standalone TvSettingsCatalog applies 5% overscan clearance', (tester) async {
    tester.view
      ..physicalSize = const Size(960, 540)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(loadStrings);
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF4F8CFF), brightness: Brightness.dark);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          theme: ThemeData(colorScheme: scheme),
          home: TvTheme(
            palette: TvPalette.of(scheme),
            child: const Scaffold(body: TvSettingsCatalog()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byKey(const ValueKey('tv-settings-catalog')));
    expect(rect.left, closeTo(48, 0.5));
    expect(rect.top, closeTo(28, 0.5));
    expect(rect.right, closeTo(960 - 48, 0.5));
    expect(rect.bottom, closeTo(540 - 28, 0.5));
  });

  for (final size in [const Size(1280, 720), const Size(1920, 1080)]) {
    testWidgets('Wave 3 Visual QA: Live rail fits all 9 entries without slicing at $size', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.runAsync(loadStrings);
      final services = (await tester.runAsync(testServices))!;
      await tester.runAsync(() => services.store.meta.set(TvHomePage.noticeKey, '1'));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 6));
        await tester.runAsync(services.close);
      });
      final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF4F8CFF), brightness: Brightness.dark);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: ThemeData(colorScheme: scheme),
            home: TvTheme(palette: TvPalette.of(scheme), child: const TvHomePage()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final menu = find.byKey(const ValueKey('tv-home-menu'));
      final scroll = tester.state<ScrollableState>(find.descendant(of: menu, matching: find.byType(Scrollable)).first);
      expect(scroll.position.maxScrollExtent, lessThanOrEqualTo(0.5), reason: 'all 9 Live items must fit at $size');
      final multiview = tester.getRect(find.byKey(const ValueKey('tv-menu-multiview')));
      final settings = tester.getRect(find.byKey(const ValueKey('tv-menu-settings')));
      expect(multiview.bottom, lessThan(settings.top), reason: '多画面 must sit cleanly above the settings divider');
    });
  }
}
