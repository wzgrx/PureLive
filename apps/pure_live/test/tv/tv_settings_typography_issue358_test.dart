import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/iptv/iptv_page.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/tv/settings/tv_platform_settings_page.dart';
import 'package:pure_live/tv/settings/tv_settings_section_page.dart';
import 'package:pure_live/tv/tv_app.dart';
import 'package:pure_live/tv/wallpaper/tv_wallpaper_pages.dart';

import '../support.dart';

double _fontSizeOfText(WidgetTester tester, String label) {
  final finder = find.text(label);
  expect(finder, findsWidgets, reason: 'Expected text "$label" to be rendered');
  final widget = tester.widget<Text>(finder.first);
  final size = widget.style?.fontSize;
  expect(size, isNotNull, reason: 'Expected explicit fontSize for "$label"');
  return size!;
}

double _fontSizeOfRichOrText(WidgetTester tester, String label) {
  final plain = find.text(label);
  if (plain.evaluate().isNotEmpty) {
    final w = tester.widget(plain.first);
    if (w is Text && w.style?.fontSize != null) return w.style!.fontSize!;
    if (w is RichText) {
      final span = w.text;
      if (span.style?.fontSize != null) return span.style!.fontSize!;
    }
  }
  final rich = find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == label);
  expect(rich, findsWidgets, reason: 'Expected RichText or Text "$label"');
  final rt = tester.widget<RichText>(rich.first);
  final size = rt.text.style?.fontSize;
  expect(size, isNotNull, reason: 'Expected explicit fontSize on RichText "$label"');
  return size!;
}

void main() {
  for (final surface in const [Size(960, 540), Size(1280, 720)]) {
    testWidgets(
      '#358: TV settings row title, subtitle, and group sizes match strictly across Wallpaper, Platforms, and IPTV (${surface.width.toInt()}x${surface.height.toInt()})',
      (tester) async {
        tester.view.physicalSize = surface;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final services = (await tester.runAsync(testServices))!;
        addTearDown(() => tester.runAsync(services.close));

        Future<void> pumpTvPage(Widget page) async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [appServicesProvider.overrideWithValue(services)],
              child: MaterialApp(
                theme: const LiveTheme().dark,
                builder: (_, child) => TvAppFrame(child: child!),
                home: page,
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        // 1. 外观与背景 -> 背景设置 (native TvSettingsRow / TvSettingsGroup)
        await pumpTvPage(const TvWallpaperSettingsPage());
        final wallpaperGroupSize = _fontSizeOfText(tester, i18n('tv_wallpaper_sources'));
        final wallpaperTitleSize = _fontSizeOfText(tester, i18n('tv_wallpaper_solid'));
        final wallpaperSubtitleSize = _fontSizeOfText(tester, i18n('tv_wallpaper_solid_desc'));

        // 2. 导航与平台 -> 平台显示 (native TvOrderEditor / TvSettingsRow)
        await pumpTvPage(const TvPlatformSettingsPage());
        final platformDisplayRow = tester.widget<Text>(
          find
              .descendant(of: find.byKey(const ValueKey('tv-setting-order-bilibili')), matching: find.byType(Text))
              .first,
        );
        expect(platformDisplayRow.style?.fontSize, wallpaperTitleSize);

        // 3. 导航与平台 -> 平台显示与授权 (SettingsSectionView -> SettingsRowStyle)
        await pumpTvPage(const TvSettingsSectionPage(section: SettingsSection.platforms));
        final platformsGroupSize = _fontSizeOfText(tester, i18n('settings_group_platforms'));
        final platformsTitleSize = _fontSizeOfRichOrText(tester, i18n('platform_display'));
        final platformsSubtitleSize = _fontSizeOfRichOrText(tester, i18n('platform_display_subtitle'));
        expect(platformsGroupSize, wallpaperGroupSize, reason: 'group title font size must match Wallpaper settings');
        expect(platformsTitleSize, wallpaperTitleSize, reason: 'row title font size must match Wallpaper settings');
        expect(
          platformsSubtitleSize,
          wallpaperSubtitleSize,
          reason: 'row subtitle font size must match Wallpaper settings',
        );

        // 4. 导航与平台 -> IPTV 设置 (IptvPage hosted inside TvSettingsScaffold -> SettingsRowStyle)
        await pumpTvPage(
          TvSettingsScaffold(
            title: i18n('iptv_settings'),
            contentHasHeader: true,
            child: const IptvPage(route: RouteArgs(RoutePath.kIptv)),
          ),
        );
        final iptvGroupSize = _fontSizeOfText(tester, i18n('iptv_group_playlists'));
        final iptvTitleSize = _fontSizeOfRichOrText(tester, i18n('import_playlist'));
        final iptvSubtitleSize = _fontSizeOfRichOrText(tester, i18n('iptv_import_playlist_desc'));
        expect(iptvGroupSize, wallpaperGroupSize, reason: 'IPTV group header size must match Wallpaper settings');
        expect(iptvTitleSize, wallpaperTitleSize, reason: 'IPTV row title size must match Wallpaper settings');
        expect(iptvSubtitleSize, wallpaperSubtitleSize, reason: 'IPTV row subtitle size must match Wallpaper settings');

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
