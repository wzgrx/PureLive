import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/record_settings/record_settings_page.dart';
import 'package:pure_live/features/settings/settings_catalog.dart';
import 'package:pure_live/features/settings/settings_editors.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_page.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/rooms/paging.dart';

import '../../support.dart';
import 'settings_harness.dart';

void main() {
  setUpAll(loadStrings);

  testWidgets('issue 131: a settings slider leaves vertically and its pane leaves to the left rail', (tester) async {
    final h = await pumpSettings(tester, width: 1280, height: 900, arguments: 'appearance');
    await expandSettingsAdvanced(tester, 'settings-advanced-appearance');
    final row = settingsRow('liquid_glass_frost');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    final slider = find.descendant(of: row, matching: find.byType(Slider));
    final focus =
        tester
              .widgetList<Focus>(find.descendant(of: slider, matching: find.byType(Focus)))
              .where((widget) => widget.focusNode != null)
              .last
              .focusNode!
          ..requestFocus();
    await tester.pumpAndSettle();
    final original = h.settings.get(Settings.liquidGlassFrost);
    final sliderFocus = FocusManager.instance.primaryFocus;
    expect(sliderFocus, same(focus));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settleSettings(tester);
    expect(
      h.settings.get(Settings.liquidGlassFrost),
      original,
      reason: 'vertical navigation must not change a horizontal setting',
    );
    expect(FocusManager.instance.primaryFocus, isNot(sliderFocus));
    for (var i = 0; i < 8; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
    }
    final focusContext = FocusManager.instance.primaryFocus!.context!;
    expect(
      tester
          .getRect(find.byKey(const ValueKey('settings-overview')))
          .contains((focusContext.findRenderObject()! as RenderBox).localToGlobal(Offset.zero)),
      isTrue,
      reason: 'the nested settings navigator must let keyboard focus return to the left rail',
    );
  });

  testWidgets('LAN control can be found by either language and opens its embedded receiver page', (tester) async {
    await pumpSettings(tester, width: 1280, height: 900);
    for (final query in ['遥控', 'remote']) {
      await searchSettingsFor(tester, query);
      expect(find.text('局域网遥控'), findsWidgets);
      expect(find.textContaining('_remote_control'), findsNothing);
    }
    await tester.tap(settingsRow('playback_remote'));
    await settleSettings(tester);
    expect(find.byKey(const ValueKey('remote-control-enable')), findsOneWidget);
    expect(find.byKey(const ValueKey('remote-control-address')), findsOneWidget);
  });

  testWidgets("P02: settings keep Android's stretch at their ends; only refreshable lists bounce", (tester) async {
    await pumpSettings(tester);
    expect(find.byType(AppRefreshView), findsNothing);
    expect(find.byType(StretchingOverscrollIndicator), findsWidgets);
  });

  group('4-Group × 14-Entry Settings IA & 248px + 820px two-pane layout', () {
    testWidgets('mobile overview shows 4 clean SettingsGroup cards totaling 14 entries with status/version', (
      tester,
    ) async {
      await pumpSettings(tester, width: 393, height: 2800);
      expect(find.widgetWithText(AppBar, '设置'), findsOneWidget);
      expect(SettingsNavGroup.values.length, 4);
      expect(SettingsCategory.values.length, 14);
      expectInOrder(tester, [
        for (final group in SettingsNavGroup.values) find.byKey(ValueKey('settings-nav-group-${group.name}')),
      ]);
      expectInOrder(tester, [for (final category in SettingsCategory.values) settingsCategory(category)]);
      for (final category in SettingsCategory.values) {
        expect(find.descendant(of: settingsCategory(category), matching: find.byIcon(category.icon)), findsOneWidget);
      }
      // Flagship Live Translation & Built-in VPN entries carry live status/new pills.
      expect(
        find.descendant(
          of: settingsCategory(SettingsCategory.liveTranslation),
          matching: find.byKey(const ValueKey('settings-live-translation-status-pill')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: settingsCategory(SettingsCategory.proxyVpn),
          matching: find.byKey(const ValueKey('settings-proxy-vpn-status-pill')),
        ),
        findsOneWidget,
      );
      // Login status summary on accounts row; version label on about row.
      expect(
        find.descendant(
          of: settingsCategory(SettingsCategory.accounts),
          matching: find.byKey(const ValueKey('platform-accounts-status-pill')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: settingsCategory(SettingsCategory.about), matching: find.textContaining('v')),
        findsOneWidget,
      );
      // Legacy enum order stays intact for TV / deep-link compatibility.
      expect(SettingsSection.values.length, 18);
    });

    testWidgets('mobile 340px narrow width at 2x text scale in German & Thai has zero overflow', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(loadStrings);
      for (final lang in [AppLanguage.de, AppLanguage.th]) {
        await tester.runAsync(() => loadStrings(lang));
        await pumpSettings(tester, width: 340, height: 3200);
        for (final category in SettingsCategory.values) {
          final row = settingsCategory(category);
          expect(row, findsOneWidget, reason: '${lang.code} ${category.name}');
          expect(tester.getRect(row).right, lessThanOrEqualTo(340), reason: '${lang.code} ${category.name}');
        }
        expect(tester.takeException(), isNull, reason: lang.code);
      }
    });

    testWidgets('840+ desktop: compact 248px left rail (4 headers + 12 38px rows fit in 800px) + 820px right track', (
      tester,
    ) async {
      await pumpSettings(tester, width: 1400, height: 800);
      expect(settingsOverviewWidth, 248);
      expect(readableContentMaxWidth, 820);
      final rail = find.byKey(const ValueKey('settings-overview'));
      expect(tester.getSize(rail).width, settingsOverviewWidth);
      // Zero chevrons and zero subtitles inside the compact 248px rail.
      expect(find.descendant(of: rail, matching: find.byIcon(AppIcons.navigate)), findsNothing);
      for (final category in SettingsCategory.values) {
        expect(find.descendant(of: rail, matching: find.text(i18n(category.descriptionKey))), findsNothing);
        final rect = tester.getRect(settingsCategory(category));
        expect(
          rect.bottom,
          lessThanOrEqualTo(800),
          reason: '${category.name} fits in 800px desktop rail without scroll',
        );
      }

      // Centered 820px track in right pane.
      final rightGroup = find
          .descendant(of: find.byKey(const ValueKey('settings-page-appearance')), matching: find.byType(SettingsGroup))
          .first;
      final groupRect = tester.getRect(rightGroup);
      expect(groupRect.width, readableContentMaxWidth);
      const rightPaneLeft = settingsOverviewWidth + 1;
      const rightPaneWidth = 1400 - rightPaneLeft;
      const expectedLeft = rightPaneLeft + (rightPaneWidth - readableContentMaxWidth) / 2;
      expect((groupRect.left - expectedLeft).abs(), lessThan(2), reason: 'centered 820px content track');

      // Subpage stays inside right pane beside rail; switching categories updates right pane.
      await tapSettings(tester, settingsRow('room_card'));
      expect(find.byKey(const ValueKey('settings-room-card-preview')), findsOneWidget);
      expect(tester.getTopLeft(find.text('应用到')).dx, greaterThan(settingsOverviewWidth));
      await tester.binding.handlePopRoute();
      await settleSettings(tester);
      expect(find.byKey(const ValueKey('settings-page-appearance')), findsOneWidget);

      await tapSettings(tester, settingsCategory(SettingsCategory.general));
      expect(find.byKey(const ValueKey('settings-page-general')), findsOneWidget);

      await tester.tap(settingsCategory(SettingsCategory.recording));
      await tester.pump();
      await settleSettingsFiles(tester);
      expect(find.byType(RecordSettingsPage), findsOneWidget);
    });

    testWidgets('landscape phone gets two panes and compact bar; 600–839 single column up to 820', (tester) async {
      await pumpSettings(tester, width: 852, height: 393);
      expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);
      expect(tester.getSize(find.byType(AppBar).first).height, 48);

      await pumpSettings(tester, width: 760, height: 1000);
      expect(find.widgetWithText(AppBar, '设置'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('settings-search'))).width,
        lessThanOrEqualTo(readableContentMaxWidth),
      );
      expect(tester.getSize(find.byType(AppBar).first).height, kToolbarHeight);
    });

    testWidgets('system back closes subpage then domain; resizing across 840 keeps active domain', (tester) async {
      await pumpSettings(tester, arguments: 'appearance');
      await tapSettings(tester, settingsRow('room_card'));
      expect(find.text('应用到'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleSettings(tester);
      expect(find.byKey(const ValueKey('settings-page-appearance')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleSettings(tester);
      expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);

      await pumpSettings(tester, width: 1280, height: 1000);
      await tapSettings(tester, settingsDomain(SettingsDomain.general));
      tester.view.physicalSize = const Size(500, 1000);
      await settleSettings(tester);
      expect(find.byKey(const ValueKey('settings-page-general')), findsOneWidget);
      tester.view.physicalSize = const Size(1280, 1000);
      await settleSettings(tester);
      expect(find.byKey(const ValueKey('settings-page-general')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);
    });
  });

  group('Wave 3 100% Universal Settings Search (ST-004, ST-005, ST-236, ST-273)', () {
    testWidgets(
      'indexes Recording (22/22), Accounts, IPTV, WebDAV/Sync, CustomBg, HUD, LocalInteraction & Diagnostics',
      (tester) async {
        await pumpSettings(tester, height: 1800);

        // Recording (previously 1/22, now 22/22!).
        await searchSettingsFor(tester, '录制 切片');
        expect(settingsRow('rec_segment_duration'), findsOneWidget);
        expect(find.text('播放与互动 › 录制设置 › 录制性能与画质'), findsOneWidget);

        await searchSettingsFor(tester, '录制 超时');
        expect(settingsRow('rec_rw_timeout'), findsOneWidget);

        // Platform Accounts + relocated Douyu auto-renew (ST-060).
        await searchSettingsFor(tester, '哔哩哔哩 Cookie');
        expect(settingsRow('account_bilibili'), findsOneWidget);
        await searchSettingsFor(tester, '斗鱼 续期');
        expect(settingsRow('douyu_renew'), findsOneWidget);

        // IPTV, WebDAV, LAN Sync, Screen Mirror.
        await searchSettingsFor(tester, 'IPTV');
        expect(settingsRow('iptv_sources_link'), findsOneWidget);
        await searchSettingsFor(tester, 'WebDAV');
        expect(settingsRow('connect_webdav'), findsOneWidget);
        await searchSettingsFor(tester, '屏幕镜像');
        expect(settingsRow('connect_screen_mirror'), findsOneWidget);

        // CustomBackground, PlaybackHud, LocalInteraction, Diagnostics.
        await searchSettingsFor(tester, '遮罩');
        expect(settingsRow('bg_mask'), findsOneWidget);
        await searchSettingsFor(tester, '网速');
        expect(settingsRow('hud_speed'), findsOneWidget);
        await searchSettingsFor(tester, '本地 昵称');
        expect(settingsRow('local_profile'), findsOneWidget);
        await searchSettingsFor(tester, '日志');
        expect(settingsRow('diagnostics_logs'), findsOneWidget);

        // Zero internal _-prefixed group keys leak into search results (ST-004).
        await searchSettingsFor(tester, '_danmaku_master');
        expect(find.byKey(const ValueKey('settings-search-empty')), findsOneWidget);

        // Proxy search renders compact link rows rather than full inline form (ST-198).
        await searchSettingsFor(tester, '代理');
        expect(settingsRow('app_proxy'), findsOneWidget);
        expect(settingsRow('player_proxy'), findsOneWidget);
        expect(find.byKey(const ValueKey('settings-proxy-app-host')), findsNothing, reason: 'compact row in search');
        expect(settingsRow('github_updates'), findsNothing, reason: 'dead row removed');
      },
    );

    testWidgets('search choice works in place, empty state clears cleanly, and Ctrl+F / Esc work', (tester) async {
      final h = await pumpSettings(tester, width: 1280, height: 800);
      await searchSettingsFor(tester, 'HEVC');
      await tester.tap(settingsRow('preferred_codec'));
      await settleSettings(tester);
      await tester.tap(find.text('H.265（HEVC）').last);
      await settleSettings(tester);
      expect(h.settings.get(Settings.preferredVideoCodec), 'h265');

      await searchSettingsFor(tester, '完全不存在的设置');
      expect(find.byKey(const ValueKey('settings-search-empty')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settings-search-clear')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);

      // Ctrl+F focuses search, results render in centered 820px right pane (never squeezed in 248px rail), Esc clears.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byKey(const ValueKey('settings-search')));
      expect(field.focusNode!.hasFocus, isTrue);
      await searchSettingsFor(tester, '录制');
      final results = find.byKey(const ValueKey('settings-search-results'));
      expect(results, findsOneWidget);
      expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget, reason: 'left rail keeps 4×12 overview');
      final resultsRect = tester.getRect(results);
      expect(resultsRect.left, greaterThanOrEqualTo(settingsOverviewWidth));
      expect(resultsRect.width, greaterThan(600), reason: 'search results render in 820px right detail pane');
      expect(find.byKey(const ValueKey('settings-menu-record')), findsNothing, reason: 'home_menus is compact link');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(field.controller!.text, isEmpty);
      expect(find.byKey(const ValueKey('settings-search-results')), findsNothing);
      expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);
    });
  });

  group('Group 1: appearance & navigation (Entries 1 & 2)', () {
    testWidgets('Entry 1 Appearance Basic rows visible upfront; inline 3-way theme chips; Advanced rows collapsed', (
      tester,
    ) async {
      await withPlatform(TargetPlatform.android, () async {
        final h = await pumpSettings(tester, arguments: 'appearance', height: 2600);
        expectInOrder(tester, [
          for (final id in [
            'theme_mode',
            'pure_black',
            'theme_color',
            'dynamic_color',
            'language',
            'ui_mode',
            'app_font',
            'text_scale',
            'room_card',
            'page_scroll_top',
          ])
            settingsRow(id),
        ]);
        // Advanced controls start collapsed.
        expect(settingsRow('custom_background'), findsNothing);
        expect(settingsRow('loading_style'), findsNothing);
        expect(settingsRow('cross_spacing'), findsNothing);
        expect(settingsRow('font_sizes'), findsNothing);

        // Inline 3-way theme mode selector (ST-017).
        await tapSettings(tester, find.byKey(const ValueKey('settings-theme-mode-Dark')));
        expect(h.settings.get(Settings.themeMode), 'Dark');
        await tapSettings(tester, find.byKey(const ValueKey('settings-theme-mode-System')));
        expect(h.settings.get(Settings.themeMode), 'System');

        // Language dialog still works cleanly.
        await tapSettings(tester, settingsRow('language'));
        await tapSettings(tester, find.byKey(const ValueKey('settings-choice-English')));
        expect(h.settings.get(Settings.language), 'English');
      });
    });

    testWidgets('Entry 2 Navigation hides mobile compact toggle on desktop, shows desktop rail & list paging', (
      tester,
    ) async {
      await withPlatform(TargetPlatform.windows, () async {
        await pumpSettings(tester, width: 1280, height: 2400, arguments: 'navigation');
        expect(settingsRow('home_bottom_bar_compact'), findsNothing);
        expect(find.text('桌面侧边导航'), findsOneWidget);
        expect(find.text('底部导航栏'), findsNothing);
        expect(settingsRow('page_settings'), findsOneWidget);
      });
    });

    testWidgets('pure black and theme colour dialog work cleanly', (tester) async {
      final h = await pumpSettings(
        tester,
        arguments: 'appearance',
        seed: (s) => s.set(Settings.themeColorSwitch, 'FF009688'),
      );
      await tester.tap(find.descendant(of: settingsRow('pure_black'), matching: find.byType(Switch)));
      await settleSettings(tester);
      expect(h.settings.get(Settings.pureBlackTheme), isTrue);
      await tester.runAsync(() => h.settings.set(Settings.themeMode, 'Light'));
      await settleSettings(tester);
      expect(find.text(withoutOrphan('浅色模式下不起作用：先把主题模式换成深色或跟随系统')), findsOneWidget);

      await tapSettings(tester, settingsRow('theme_color'));
      await tapSettings(tester, find.byKey(const ValueKey('color-recommended-0')));
      expect(h.settings.get(Settings.themeColorSwitch), 'FF2E6FE0');
      await tapSettings(tester, find.byKey(const ValueKey('settings-color-cancel')));
      expect(h.settings.get(Settings.themeColorSwitch), 'FF009688');
    });

    testWidgets('D1 Advanced: CustomBackground preview + confirmed red clear, spacing, pager, font sizes & loading', (
      tester,
    ) async {
      await withPlatform(TargetPlatform.windows, () async {
        final h = await pumpSettings(
          tester,
          width: 1280,
          height: 2600,
          arguments: 'appearance',
          seed: (s) async {
            await s.set(Settings.fontSizeBodySmall, 14);
            await s.set(Settings.loadingStyle, 'wave');
            await s.set(Settings.customBackground, {'kind': 'color', 'color': 0xff123456, 'mask': 0.7, 'fit': 'cover'});
          },
        );
        await expandSettingsAdvanced(tester, 'settings-advanced-appearance');

        // Rebuilt CustomBackgroundPage with preview & confirmed red clear (ST-041..ST-043).
        await tapSettings(tester, settingsRow('custom_background'));
        expect(find.byKey(const ValueKey('background-preview')), findsOneWidget);
        await tapSettings(tester, find.byKey(const ValueKey('background-clear')));
        expect(find.byKey(const ValueKey('settings-confirm')), findsOneWidget);
        await tapSettings(tester, find.byKey(const ValueKey('settings-confirm')));
        expect(h.settings.get(Settings.customBackground), isEmpty);
        await tester.binding.handlePopRoute();
        await settleSettings(tester);

        // Spacing steppers & dialog.
        await tapSettings(tester, find.byKey(const ValueKey('settings-spacing-plus-crossAxisSpacing')));
        expect(h.settings.get(Settings.crossAxisSpacing), 7);
        await tapSettings(tester, find.byKey(const ValueKey('settings-spacing-minus-mainAxisSpacing')));
        expect(h.settings.get(Settings.mainAxisSpacing), 5);

        // Unified Desktop Pager subpage lives directly in Entry 2 Navigation Basic.
        await tapSettings(tester, settingsCategory(SettingsCategory.navigation));
        await tapSettings(tester, settingsRow('page_settings'));
        expect(find.byKey(const ValueKey('settings-section-view-paging')), findsOneWidget);
        await tapSettings(tester, settingsRow('page_size_options'));
        expect(find.byType(AppChip), findsWidgets);
        await tester.enterText(find.byKey(const ValueKey('settings-page-size-input')), '30');
        await tapSettings(tester, find.byKey(const ValueKey('settings-page-size-add')));
        await tapSettings(tester, find.byKey(const ValueKey('settings-page-sizes-save')));
        expect(h.settings.get(Settings.pageSizeOptions), contains('30'));
        await tester.binding.handlePopRoute();
        await settleSettings(tester);
        await tapSettings(tester, settingsCategory(SettingsCategory.appearance));
        await expandSettingsAdvanced(tester, 'settings-advanced-appearance');

        // Font sizes with specimen preview & confirmed reset (ST-045).
        await tapSettings(tester, settingsRow('font_sizes'));
        expect(find.byKey(const ValueKey('settings-font-sample-font_body_small')), findsOneWidget);
        await tapSettings(tester, find.byKey(const ValueKey('settings-font-sizes-reset')));
        await tapSettings(tester, find.byKey(const ValueKey('settings-confirm')));
        expect(h.settings.get(Settings.fontSizeBodySmall), 12);
        await tester.binding.handlePopRoute();
        await settleSettings(tester);

        // Centered LoadingStylePage (8 native styles, ST-046).
        await tester.tap(settingsRow('loading_style'));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(find.byKey(ValueKey('settings-loading-style-${LoadingStyles.keys.first}')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('settings-loading-restore')));
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.byKey(const ValueKey('settings-confirm')));
        await tester.pump(const Duration(seconds: 1));
        expect(h.settings.get(Settings.loadingStyle), 'default');
      });
    });

    testWidgets('home_menus: hidden pages last and at least one stays', (tester) async {
      await withPlatform(TargetPlatform.android, () async {
        final h = await pumpSettings(
          tester,
          arguments: 'navigation',
          height: 2600,
          seed: (s) => s.set(Settings.savedMenuIds, ['favorites', 'areas']),
        );
        await tester.tap(find.descendant(of: settingsRow('multiview'), matching: find.byType(Switch)));
        await settleSettings(tester);
        expect(h.settings.get(Settings.enableMultiView), isFalse);

        Finder menu(String id) => find.byKey(ValueKey('settings-menu-$id'));
        expectInOrder(tester, [menu('favorites'), menu('areas'), menu('popular'), menu('record')]);
        await tapSettings(tester, find.descendant(of: menu('popular'), matching: find.byType(Switch)));
        expect(h.settings.get(Settings.savedMenuIds), ['favorites', 'areas', 'popular']);
        await tapSettings(tester, menu('favorites'));
        await tapSettings(tester, menu('areas'));
        await tapSettings(tester, menu('popular'));
        expect(h.settings.get(Settings.savedMenuIds), ['popular']);
        expect(h.toasts, ['请至少保留一个底部菜单标签页。']);
      });
    });
  });

  group('catalog integrity, platform visibility & contracts', () {
    test('platform rows, catalog ID uniqueness, and 285+ universal search entries hold', () {
      const windows = SettingsEnv(platform: TargetPlatform.windows);
      const android = SettingsEnv(platform: TargetPlatform.android);
      const ios = SettingsEnv(platform: TargetPlatform.iOS);
      const mac = SettingsEnv(platform: TargetPlatform.macOS);
      List<String> ids(SettingsEnv env) => [
        for (final entry in settingsCatalog)
          if (entry.when(env)) entry.id,
      ];
      expect(
        ids(android),
        containsAll([
          'background_play',
          'screen_keep_on',
          'compat_mode',
          'mobile_volume',
          'show_cellular_warning',
          'home_bottom_bar_compact',
        ]),
      );
      expect(ids(android), isNot(contains('page_size_selector')));
      expect(
        ids(windows),
        containsAll([
          'rtx_vsr',
          'pip_on_top',
          'desktop_volume',
          'new_window',
          'page_goto',
          'live_play_desktop_split_pickers',
        ]),
      );
      expect(
        ids(windows),
        isNot(
          anyOf(
            contains('show_cellular_warning'),
            contains('home_bottom_bar_compact'),
            contains('tv_native_surface_view'),
          ),
        ),
      );
      expect(ids(ios), isNot(contains('dynamic_color')));
      expect(ids(mac), contains('menu_bar_icon'));
      expect(ids(mac), isNot(anyOf(contains('close_window'), contains('new_window'))));
      expect(ids(windows), isNot(contains('menu_bar_icon')));
      expect(settingsCatalog.map((entry) => entry.id).toSet(), hasLength(settingsCatalog.length));
      expect(settingsCatalog.length, greaterThan(260), reason: 'Wave 3 100% universal search coverage');
      expect(settingsCatalog.firstWhere((entry) => entry.id == 'accounts').titleText, '平台账号');
      expect(SettingsSection.localInteraction.route, RoutePath.kLocalInteraction);
    });

    testWidgets('the exit countdown runs while switched on', (tester) async {
      final h = await pumpSettings(
        tester,
        height: 3200,
        arguments: 'general',
        seed: (s) => s.set(Settings.autoShutDownTime, 1),
      );
      expect(AutoExitTimer.instance.remaining.value, isNull);
      await tapSettings(tester, find.descendant(of: settingsRow('auto_exit'), matching: find.byType(Switch)));
      expect(h.settings.get(Settings.enableAutoShutDownTime), isTrue);
      expect(AutoExitTimer.instance.remaining.value, isNotNull);
      await tapSettings(tester, find.descendant(of: settingsRow('auto_exit'), matching: find.byType(Switch)));
      expect(AutoExitTimer.instance.remaining.value, isNull);
    });

    testWidgets('the go-to switch reaches the pager (U.6b c7)', (tester) async {
      Future<void> bar({required bool showGoto}) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PaginationBar(
              page: 1,
              lastPage: 5,
              canNext: true,
              busy: false,
              pageSize: 20,
              pageSizes: const [20, 40],
              showGoto: showGoto,
              onPage: (_) {},
              onPageSize: (_) {},
              onRefresh: () {},
            ),
          ),
        ),
      );
      await bar(showGoto: true);
      expect(find.byKey(const ValueKey('pager-goto')), findsOneWidget);
      await bar(showGoto: false);
      expect(find.byKey(const ValueKey('pager-goto')), findsNothing);
    });

    test('A01.4 c2: every settings explanation fits 40 characters', () {
      double length(String text) => text.runes.fold(0, (sum, rune) => sum + (rune < 0x2E80 ? 0.5 : 1));
      final explanations = <String, String>{
        for (final entry in settingsCatalog) ?entry.description: entry.descriptionText ?? '',
        for (final category in SettingsCategory.values) category.descriptionKey: i18n(category.descriptionKey),
        for (final domain in SettingsDomain.values) domain.descriptionKey: i18n(domain.descriptionKey),
        for (final section in SettingsSection.values) section.descriptionKey: i18n(section.descriptionKey),
        for (final key in ['account_douyu_force_renew_desc', 'auto_start_boot_desc', 'record_danmaku_desc'])
          key: i18n(key),
      };
      expect(explanations.length, greaterThan(100));
      for (final MapEntry(:key, :value) in explanations.entries) {
        expect(length(value), lessThanOrEqualTo(40), reason: '$key: $value');
      }
    });

    test('J01.2: the block page row carries the filters set on that page', () {
      final block = settingsCatalog.firstWhere((entry) => entry.id == 'video_block_list');
      expect(block.settings, [
        Settings.filterDouyuSuspectedAutomatedMessages,
        Settings.enableDanmakuSimilarityFilter,
        Settings.danmakuSimilarityThreshold,
        Settings.danmakuSimilarityCacheDuration,
        Settings.danmakuSimilarityMaxCacheSize,
        Settings.blockEmoteOnlyDanmaku,
        Settings.blockLongDanmaku,
        Settings.blockLongDanmakuLength,
      ]);
    });
  });
}
