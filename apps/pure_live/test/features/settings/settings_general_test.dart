// Wave 3 D6 (General, Proxy, About & Updates, Unified Sleep/Auto-Exit) and
// D2 (Sources, Platforms, Accounts summary card, Refresh & Live Alert).
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/account/account_page.dart';
import 'package:pure_live/features/settings/playback_tiles.dart';
import 'package:pure_live/features/settings/settings_catalog.dart';
import 'package:pure_live/features/settings/settings_editors.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/tags/tags_page.dart';

import '../../support.dart';
import 'settings_harness.dart';

Finder _text(String text) => find.text(text);

Finder _inRow(String id, Finder matching) => find.descendant(of: settingsRow(id), matching: matching);

SettingsRow _rowWidget(WidgetTester tester, String id) =>
    tester.widget<SettingsRow>(find.descendant(of: settingsRow(id), matching: find.byType(SettingsRow)).first);

void main() {
  setUpAll(loadStrings);

  group('D6 general, unified timer, about/updates & desktop window (ST-187..ST-197)', () {
    testWidgets(
      'phones: display, splash, unified exit/sleep timer, clipboard, updates/about; dead github_updates gone',
      (tester) async {
        final h = await pumpSettings(tester, height: 3600, arguments: 'general');
        expectInOrder(tester, [
          for (final id in [
            'refresh_rate',
            'splash',
            'auto_exit',
            'auto_exit_minutes',
            'asmr_sleep',
            'asmr_minutes',
            'clipboard_rooms',
            'auto_update',
            'online_update_entry',
            'version_history_entry',
            'about_entry',
            'app_proxy',
            'player_proxy',
            'local_backup_entry',
            'cache_size',
            'history_limit',
          ])
            settingsRow(id),
        ]);
        // Dead github_updates row removed (ST-194).
        expect(settingsRow('github_updates'), findsNothing);
        expect(settingsRow('windows_display'), findsNothing);
        expect(_inRow('refresh_rate', _text('省电')), findsOneWidget);
        expect(_inRow('refresh_rate', _text(withoutOrphan('当前 60 Hz，最高 60 Hz'))), findsOneWidget);

        // Refresh rate policy dialog.
        await tapSettings(tester, settingsRow('refresh_rate'));
        expect(_text('省电（默认） · 低耗电'), findsOneWidget);
        expect(find.byType(DialogOptionRow), findsNWidgets(3));
        await tapSettings(tester, find.byKey(const ValueKey('settings-choice-balanced')));
        expect(h.settings.get(Settings.refreshRateMode), 'balanced');
        expect(_inRow('refresh_rate', _text('均衡')), findsOneWidget);

        // Clipboard rooms toggle.
        expect(h.settings.get(Settings.detectClipboardRooms), isTrue);
        await tapSettings(tester, settingsRow('clipboard_rooms'));
        expect(h.settings.get(Settings.detectClipboardRooms), isFalse);

        // Android ASMR sleep timer unified under D6 timer group (ST-107, ST-196).
        expect(_rowWidget(tester, 'asmr_minutes').enabled, isFalse);
        await tapSettings(tester, settingsRow('asmr_sleep'));
        expect(h.settings.get(Settings.enableAsmrSleepMode), isTrue);
        expect(_rowWidget(tester, 'asmr_minutes').enabled, isTrue);
        await tapSettings(tester, settingsRow('asmr_minutes'));
        await tapSettings(tester, find.byKey(const ValueKey('settings-number-120')));
        expect(h.settings.get(Settings.asmrSleepMinutes), 120);
      },
    );

    testWidgets('exit timer: remaining time on length row and quick pick applies', (tester) async {
      final h = await pumpSettings(tester, height: 3200, arguments: 'general');
      expect(_inRow('auto_exit_minutes', _text('120 分钟')), findsOneWidget);
      await tapSettings(tester, settingsRow('auto_exit'));
      expect(h.settings.get(Settings.enableAutoShutDownTime), isTrue);
      expect(_inRow('auto_exit_minutes', find.textContaining('剩余时间')), findsOneWidget);
      await tapSettings(tester, settingsRow('auto_exit_minutes'));
      expect(_text('自定义时长'), findsOneWidget);
      expect(_text('输入 1～525600 分钟'), findsOneWidget);
      await tapSettings(tester, find.byKey(const ValueKey('settings-number-30')));
      expect(h.settings.get(Settings.autoShutDownTime), 30);
      await tapSettings(tester, settingsRow('auto_exit'));
      expect(AutoExitTimer.instance.remaining.value, isNull);
    });

    testWidgets('Windows: unified Launch/Window card + window_size in D6 Advanced', (tester) async {
      await withPlatform(TargetPlatform.windows, () async {
        final h = await pumpSettings(tester, width: 1280, height: 3200, arguments: 'general');
        expect(h.settings.get(Settings.rememberWindowGeometry), isTrue);
        expectInOrder(tester, [
          for (final id in [
            'refresh_rate',
            'startup',
            'remember_window_geometry',
            'splash',
            'close_window',
            'new_window',
          ])
            settingsRow(id),
        ]);
        expect(settingsRow('dont_ask_exit'), findsNothing);
        expect(settingsRow('window_size'), findsNothing, reason: 'window_size lives in D6 Advanced (ST-191)');
        expect(_inRow('close_window', _text('每次询问')), findsOneWidget);

        await tapSettings(tester, settingsRow('close_window'));
        expect(_text('缩到托盘，直播照常'), findsOneWidget);
        await tapSettings(tester, find.byKey(const ValueKey('settings-choice-minimize')));
        expect(h.settings.get(Settings.dontAskExit), isTrue);
        expect(h.settings.get(Settings.exitChoose), 'minimize');
        expect(_inRow('close_window', _text('最小化到托盘')), findsOneWidget);
        await tapSettings(tester, settingsRow('close_window'));
        await tapSettings(tester, find.byKey(const ValueKey('settings-choice-ask')));
        expect(h.settings.get(Settings.dontAskExit), isFalse);

        // Expand D6 Advanced for window_size.
        await expandSettingsAdvanced(tester, 'settings-advanced-general');
        expect(_inRow('window_size', _text('1280 × 720')), findsOneWidget);
        await tapSettings(tester, settingsRow('window_size'));
        expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('settings-window-size-1280'))).selected, isTrue);
        await tester.enterText(find.byKey(const ValueKey('settings-window-height')), '100');
        await tapSettings(tester, find.byKey(const ValueKey('settings-window-size-apply')));
        expect(_text('请输入支持范围内的窗口尺寸'), findsOneWidget);
        await tapSettings(tester, find.byKey(const ValueKey('settings-window-size-1600')));
        await tapSettings(tester, find.byKey(const ValueKey('settings-window-size-apply')));
        expect(h.settings.get(Settings.windowWidth), 1600);
        expect(h.settings.get(Settings.windowHeight), 900);
        expect(h.settings.get(Settings.rememberWindowGeometry), isFalse);
        expect(h.toasts, ['设置已应用']);
      });
    });

    test('the refresh rate shows on iPhones with ProMotion only (U.17a)', () {
      expect(const SettingsEnv(platform: TargetPlatform.iOS).hasRefreshRate, isFalse);
      expect(const SettingsEnv(platform: TargetPlatform.iOS, fastDisplay: true).hasRefreshRate, isTrue);
      expect(const SettingsEnv(platform: TargetPlatform.linux).hasRefreshRate, isFalse);
    });
  });

  group('D2 sources, inline accounts card, platforms & refresh (ST-054..ST-080)', () {
    testWidgets(
      'inline PlatformAccountsSummaryCard tops D2; Basic platforms/IPTV/tags; Advanced discovery & triggers',
      (tester) async {
        final h = await pumpSettings(tester, height: 3600, arguments: 'platforms');
        expect(find.byType(PlatformAccountsSummaryCard), findsOneWidget);
        expectInOrder(tester, [
          find.byType(PlatformAccountsSummaryCard),
          settingsRow('platform_list'),
          settingsRow('prefer_platform'),
          settingsRow('iptv_sources_link'),
          settingsRow('tags'),
          settingsRow('auto_refresh'),
          settingsRow('refresh_interval'),
        ]);
        // Duplicate douyu_renew removed from D2 Discover (ST-060).
        expect(settingsRow('douyu_renew'), findsNothing);
        // Advanced rows start collapsed.
        expect(settingsRow('show_unplayable'), findsNothing);
        expect(settingsRow('refresh_concurrency'), findsNothing);
        expect(settingsRow('audience'), findsNothing);

        expect(_inRow('prefer_platform', find.byType(PlatformLogo)), findsOneWidget);
        expect(_inRow('prefer_platform', _text('哔哩哔哩')), findsOneWidget);
        await tapSettings(tester, settingsRow('prefer_platform'));
        await tester.enterText(find.byKey(const ValueKey('settings-platform-filter')), 'zzzz');
        await tester.pump();
        expect(_text('没有匹配的平台'), findsOneWidget);
        await tester.enterText(find.byKey(const ValueKey('settings-platform-filter')), '斗鱼');
        await tester.pump();
        await tapSettings(tester, find.byKey(const ValueKey('settings-platform-douyu')));
        expect(h.settings.get(Settings.preferPlatform), 'douyu');

        await tapSettings(tester, settingsRow('tags'));
        expect(find.byType(TagsPage), findsOneWidget);
        await tester.binding.handlePopRoute();
        await settleSettings(tester);

        // Expand D2 Advanced to access triggers, concurrency, covers, and audience.
        await expandSettingsAdvanced(tester, 'settings-advanced-sources');
        expectInOrder(tester, [
          settingsRow('show_unplayable'),
          settingsRow('twitch_languages'),
          settingsRow('audience'),
          settingsRow('refresh_on_resume'),
          settingsRow('refresh_concurrency'),
          settingsRow('refresh_on_start'),
          settingsRow('refresh_on_reselect'),
          settingsRow('refresh_on_page_change'),
          settingsRow('refresh_on_category_change'),
          settingsRow('refresh_covers'),
          settingsRow('cover_interval'),
        ]);
      },
    );

    testWidgets('issue323: follow paging in unified D1 paging subpage and explicit refresh triggers in D2 Advanced', (
      tester,
    ) async {
      await withPlatform(TargetPlatform.windows, () async {
        final h = await pumpSettings(tester, arguments: 'appearance', height: 2600);
        await expandSettingsAdvanced(tester, 'settings-advanced-appearance');
        await tapSettings(tester, settingsRow('page_settings'));
        expect(h.settings.get(Settings.favoritePagingMode), 'auto');
        expect(h.settings.get(Settings.favoritePageSize), 0);
        await tapSettings(tester, settingsRow('favorite_paging_mode'));
        await tapSettings(tester, find.byKey(const ValueKey('settings-choice-on')));
        expect(h.settings.get(Settings.favoritePagingMode), 'on');
        await tapSettings(tester, settingsRow('favorite_page_size'));
        await tester.enterText(find.byKey(const ValueKey('settings-number-input')), '17');
        await tapSettings(tester, find.byKey(const ValueKey('settings-number-save')));
        expect(h.settings.get(Settings.favoritePageSize), 17);
      });

      final h = await pumpSettings(tester, arguments: 'refresh', height: 3600);
      await expandSettingsAdvanced(tester, 'settings-advanced-sources');
      for (final (id, setting, initial) in [
        ('refresh_on_start', Settings.refreshFavoriteOnStart, true),
        ('refresh_on_reselect', Settings.refreshFavoriteOnReselect, true),
        ('refresh_on_page_change', Settings.refreshFavoriteOnPageChange, false),
        ('refresh_on_category_change', Settings.refreshFavoriteOnCategoryChange, false),
      ]) {
        expect(h.settings.get(setting), initial);
        await tapSettings(tester, settingsRow(id));
        expect(h.settings.get(setting), !initial);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('refresh interval non-preset input, follow intervals, and concurrency stepper + held repeat', (
      tester,
    ) async {
      final h = await pumpSettings(
        tester,
        arguments: 'refresh',
        height: 3600,
        seed: (settings) async {
          await settings.set(Settings.maxConcurrentRefresh, 1);
        },
      );
      expect(_rowWidget(tester, 'refresh_interval').enabled, isFalse);
      await tapSettings(tester, settingsRow('auto_refresh'));
      expect(_rowWidget(tester, 'refresh_interval').enabled, isTrue);

      await tapSettings(tester, settingsRow('refresh_interval'));
      for (final value in followRefreshMinutes) {
        expect(find.byKey(ValueKey('settings-number-$value')), findsOneWidget);
      }
      await tester.enterText(find.byKey(const ValueKey('settings-number-input')), '7');
      await tapSettings(tester, find.byKey(const ValueKey('settings-number-save')));
      expect(h.settings.get(Settings.autoRefreshInterval), 7);
      expect(_inRow('refresh_interval', _text('7 分钟')), findsOneWidget);

      await tapSettings(tester, settingsRow('refresh_interval'));
      await tapSettings(tester, find.byKey(const ValueKey('settings-number-90')));
      expect(h.settings.get(Settings.autoRefreshInterval), 90);
      expect(_inRow('refresh_interval', _text('1.5 小时')), findsOneWidget);

      await expandSettingsAdvanced(tester, 'settings-advanced-sources');
      final plus = find.byKey(const ValueKey('settings-entry-refresh_concurrency-increase'));
      await tapSettings(tester, plus);
      expect(h.settings.get(Settings.maxConcurrentRefresh), 2);
      final gesture = await tester.startGesture(tester.getCenter(plus));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await gesture.up();
      await settleSettings(tester);
      expect(h.settings.get(Settings.maxConcurrentRefresh), greaterThan(2));
    });

    testWidgets('O01.1 "开播提醒": in D2 Basic on Android; tags follow it; refused notifications show error', (
      tester,
    ) async {
      final h = await pumpSettings(
        tester,
        arguments: 'refresh',
        height: 3600,
        overrides: [switchGateProvider.overrideWithValue((_) async => SwitchGateResult.granted)],
      );
      expectInOrder(tester, [settingsRow('auto_refresh'), settingsRow('live_alert'), settingsRow('live_alert_tags')]);
      expect(h.settings.get(Settings.liveAlertEnabled), isFalse);
      expect(_inRow('live_alert_tags', _text(withoutOrphan('打开“开播提醒”后生效'))), findsOneWidget);

      await tapSettings(tester, settingsRow('live_alert'));
      expect(h.settings.get(Settings.liveAlertEnabled), isTrue);

      final tags = (await tester.runAsync(() async {
        final store = h.services.store;
        return [(await store.tags.add('常看'))!, (await store.tags.add('游戏'))!];
      }))!;
      await settleSettings(tester);
      final second = find.byKey(ValueKey('settings-live-alert-tag-${tags[1].id}'));
      await tapSettings(tester, second);
      expect(h.settings.get(Settings.liveAlertTagIds), [tags[1].id]);
      await tapSettings(tester, find.byKey(ValueKey('settings-live-alert-tag-${tags[0].id}')));
      expect(h.settings.get(Settings.liveAlertTagIds), [tags[0].id, tags[1].id]);
      await tapSettings(tester, second);
      expect(h.settings.get(Settings.liveAlertTagIds), [tags[0].id]);

      await tester.runAsync(() => h.settings.set(Settings.liveAlertRoomKeys, ['douyu:1', 'huya:2']));
      await settleSettings(tester);
      final rooms = find.byKey(const ValueKey('settings-live-alert-rooms'));
      expect(find.descendant(of: rooms, matching: findWords('另外单独打开的主播：2 位')), findsOneWidget);
      await tapSettings(tester, find.byKey(const ValueKey('settings-live-alert-rooms-clear')));
      expect(h.settings.get(Settings.liveAlertRoomKeys), isEmpty);

      final denied = await pumpSettings(
        tester,
        arguments: 'refresh',
        height: 3600,
        overrides: [switchGateProvider.overrideWithValue((_) async => SwitchGateResult.denied)],
      );
      await tapSettings(tester, settingsRow('live_alert'));
      expect(denied.settings.get(Settings.liveAlertEnabled), isFalse);
      expect(_inRow('live_alert', _text(withoutOrphan('通知权限已关闭：在系统设置里允许通知后再打开'))), findsOneWidget);
    });

    test('O01.1: "开播提醒" is Android only', () {
      for (final (platform, shown) in [
        (TargetPlatform.android, true),
        (TargetPlatform.windows, false),
        (TargetPlatform.linux, false),
        (TargetPlatform.iOS, false),
      ]) {
        final env = SettingsEnv(platform: platform);
        final ids = [
          for (final entry in settingsCatalog)
            if (entry.when(env)) entry.id,
        ];
        expect(ids.contains('live_alert') && ids.contains('live_alert_tags'), shown, reason: '$platform');
      }
    });
  });

  group('D6 network proxy with test button & sync-with-app action (ST-198..ST-199)', () {
    testWidgets('proxy fields stay greyed while off, validate bad port, and copy app proxy into player proxy', (
      tester,
    ) async {
      final h = await pumpSettings(tester, height: 3600, arguments: 'network');
      expectInOrder(tester, [settingsRow('app_proxy'), settingsRow('player_proxy')]);
      final appHost = find.byKey(const ValueKey('settings-proxy-app-host'));
      final appPort = find.byKey(const ValueKey('settings-proxy-app-port'));
      final playerHost = find.byKey(const ValueKey('settings-proxy-player-host'));
      final playerPort = find.byKey(const ValueKey('settings-proxy-player-port'));

      expect(tester.widget<TextField>(playerHost).enabled, isFalse);
      expect(tester.getTopLeft(playerPort).dy, greaterThan(tester.getTopLeft(playerHost).dy));

      await tapSettings(tester, find.byKey(const ValueKey('settings-proxy-app-switch')));
      await tester.enterText(appHost, '10.0.0.5');
      await tester.enterText(appPort, '8080');
      await tester.pump(const Duration(seconds: 1));
      await settleSettings(tester);
      expect(h.settings.get(Settings.appProxyHost), '10.0.0.5');
      expect(h.settings.get(Settings.appProxyPort), 8080);

      // "与软件代理保持一致" copies app proxy into player proxy (ST-199).
      await tapSettings(tester, find.byKey(const ValueKey('settings-proxy-player-switch')));
      expect(find.byKey(const ValueKey('settings-proxy-player-test')), findsOneWidget);
      await tapSettings(tester, find.byKey(const ValueKey('settings-proxy-sync-app')));
      expect(h.settings.get(Settings.proxyHost), '10.0.0.5');
      expect(h.settings.get(Settings.proxyPort), 8080);

      // Bad port shows validation error.
      await tester.enterText(playerPort, '70000');
      await tester.pump();
      expect(_text('请输入 1 到 65535 之间的端口'), findsOneWidget);
      await tester.enterText(playerPort, '1080');
      await tester.pump(const Duration(seconds: 1));
      await settleSettings(tester);
      expect(h.settings.get(Settings.proxyPort), 1080);
    });

    testWidgets('from 420 wide the address and port sit side by side', (tester) async {
      await pumpSettings(tester, width: 760, height: 3200, arguments: 'network');
      final host = find.byKey(const ValueKey('settings-proxy-app-host'));
      final port = find.byKey(const ValueKey('settings-proxy-app-port'));
      expect(tester.getTopLeft(port).dy, tester.getTopLeft(host).dy);
      expect(tester.getSize(host).width, greaterThan(tester.getSize(port).width));
    });
  });
}
