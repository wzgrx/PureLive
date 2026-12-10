// Wave 3 D3 Playback & Danmaku tests: 3-tab hub (播放核心 | 弹幕 | 解码内核),
// locked Desktop split pickers, platform gates (cellular mobile-only, MT9655
// TV-only), removed dead KernelTile/player_proxy_link/duplicate danmaku rows,
// audience moved to D2, and rebuilt single-column 820px PipDanmakuPage.
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/settings/playback_tiles.dart';
import 'package:pure_live/features/settings/settings_catalog.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/shield/shield_page.dart';
import 'package:pure_live/shared/danmaku/danmaku_color_palette.dart';

import '../../support.dart';
import 'settings_harness.dart';

Finder _text(String text) => find.text(text);

Finder _inRow(String id, Finder matching) => find.descendant(of: settingsRow(id), matching: matching);

SettingsRow _rowWidget(WidgetTester tester, String id) =>
    tester.widget<SettingsRow>(find.descendant(of: settingsRow(id), matching: find.byType(SettingsRow)).first);

void main() {
  setUpAll(loadStrings);

  group('D3 Tab 0: video page (ST-081..ST-115)', () {
    testWidgets('Android Basic rows in order; duplicates removed; cellular gated to mobile', (tester) async {
      await pumpSettings(tester, height: 3200, arguments: 'video');
      expect(find.byKey(const ValueKey('settings-playback-tabs')), findsOneWidget);
      expectInOrder(tester, [
        for (final id in [
          'prefer_resolution',
          'prefer_resolution_cellular',
          'show_cellular_warning',
          'preferred_codec',
          'video_fit',
          'global_mute',
          'mobile_volume',
          'fullscreen_default',
          'screen_keep_on',
          'portrait',
          'background_play',
          'background_guide',
          'float_play',
          'float_window_size',
          'auto_pip',
        ])
          settingsRow(id),
      ]);
      // Duplicates/relocated rows removed from Video (ST-105, ST-107, ST-112, ST-113).
      expect(settingsRow('video_danmaku_show'), findsNothing);
      expect(settingsRow('danmaku_style'), findsNothing);
      expect(settingsRow('audience'), findsNothing);
      expect(settingsRow('asmr_sleep'), findsNothing);
      expect(settingsRow('pip_danmaku'), findsNothing);
      expect(settingsRow('live_play_desktop_split_pickers'), findsNothing);
      expect(settingsRow('pip_on_top'), findsNothing);
      expect(settingsRow('desktop_volume'), findsNothing);
    });

    testWidgets('Desktop preserves locked livePlayDesktopSplitPickers & hides mobile-only cellular warning', (
      tester,
    ) async {
      await withPlatform(TargetPlatform.windows, () async {
        final h = await pumpSettings(tester, height: 3000, arguments: 'video');
        expect(settingsRow('show_cellular_warning'), findsNothing, reason: 'mobile-only (ST-086)');
        expect(settingsRow('auto_pip'), findsNothing);
        expect(settingsRow('screen_keep_on'), findsNothing);
        expect(
          settingsRow('live_play_desktop_split_pickers'),
          findsOneWidget,
          reason: 'Wave 2 locked setting preserved',
        );

        final initial = h.settings.get(Settings.livePlayDesktopSplitPickers);
        await tapSettings(tester, settingsRow('live_play_desktop_split_pickers'));
        expect(h.settings.get(Settings.livePlayDesktopSplitPickers), !initial);

        expectInOrder(tester, [
          settingsRow('desktop_volume'),
          settingsRow('live_play_desktop_split_pickers'),
          settingsRow('float_play'),
          settingsRow('float_window_size'),
          settingsRow('pip_on_top'),
        ]);

        // Advanced desktop rows live behind collapsible toggle.
        expect(settingsRow('pip_remember_position'), findsNothing);
        await expandSettingsAdvanced(tester, 'settings-advanced-video');
        expectInOrder(tester, [
          settingsRow('playback_hud'),
          settingsRow('pip_remember_position'),
          settingsRow('pip_reset_position'),
        ]);
      });
    });

    testWidgets('landscape phone and wide windows: rows centered up to 820px wide (ST-012)', (tester) async {
      for (final (width, height) in [(852.0, 393.0), (1280.0, 800.0), (1920.0, 1080.0)]) {
        await pumpSettings(tester, width: width, height: height, arguments: 'video');
        expect(find.byKey(const ValueKey('settings-page-playback')), findsOneWidget);
        expect(
          tester.getSize(settingsRow('global_mute')).width,
          lessThanOrEqualTo(readableContentMaxWidth),
          reason: '$width',
        );
      }
    });

    testWidgets('global mute, choice dialogs, mini-window size, block list, and background play gates', (tester) async {
      final h = await pumpSettings(tester, height: 3200, arguments: 'video');
      await tapSettings(tester, settingsRow('global_mute'));
      expect(h.settings.get(Settings.globalVolumeMute), isTrue);

      // Choice dialog.
      await tapSettings(tester, settingsRow('prefer_resolution'));
      expect(
        find.descendant(of: find.byKey(const ValueKey('settings-choice-原画')), matching: find.byIcon(AppIcons.selected)),
        findsOneWidget,
      );
      await tapSettings(tester, find.byKey(const ValueKey('settings-choice-超清')));
      expect(h.settings.get(Settings.preferResolution), '超清');

      // Mini-window size follows float_play.
      expect(_rowWidget(tester, 'float_window_size').enabled, isFalse);
      await tapSettings(tester, settingsRow('float_play'));
      expect(_rowWidget(tester, 'float_window_size').enabled, isTrue);
      await tapSettings(tester, settingsRow('float_window_size'));
      await tapSettings(tester, find.byKey(const ValueKey('settings-choice-large')));
      expect(h.settings.get(Settings.floatWindowSize), 'large');

      // Switch to Danmaku tab and verify block list opens embedded ShieldPage.
      await tapSettings(tester, find.byKey(const ValueKey('settings-playback-tab-1')));
      await tapSettings(tester, find.byKey(const ValueKey('danmaku-link-block')));
      expect(find.byType(ShieldPage), findsOneWidget);
    });

    testWidgets('background play: refused notification permission turns explanation red and keeps off', (tester) async {
      final denied = await pumpSettings(
        tester,
        height: 3200,
        arguments: 'video',
        overrides: [switchGateProvider.overrideWithValue((_) async => SwitchGateResult.denied)],
      );
      await tapSettings(tester, settingsRow('background_play'));
      expect(denied.settings.get(Settings.enableBackgroundPlay), isFalse);
      expect(_inRow('background_play', _text(withoutOrphan('通知权限已关闭：在系统设置里允许通知后再打开'))), findsOneWidget);
    });
  });

  group('portrait & relocated audience subpages', () {
    testWidgets('portrait subpage: detection off greys height and layout; restore clears overrides', (tester) async {
      final h = await pumpSettings(
        tester,
        height: 2400,
        arguments: 'video',
        seed: (s) => s.set(Settings.portraitRoomOverrides, {'bilibili:1': 'portrait'}),
      );
      await tapSettings(tester, settingsRow('portrait'));
      expectInOrder(tester, [
        for (final id in [
          'portrait_detect',
          'portrait_height',
          'portrait_layout',
          'portrait_fullscreen',
          'portrait_display',
          'portrait_swipe',
          'portrait_pip',
          'portrait_danmaku',
          'portrait_remember',
          'portrait_diagnostics',
          'portrait_reset',
        ])
          settingsRow(id),
      ]);
      await tapSettings(tester, settingsRow('portrait_detect'));
      expect(_rowWidget(tester, 'portrait_height').enabled, isFalse);
      await tapSettings(tester, settingsRow('portrait_swipe'));
      expect(h.settings.get(Settings.portraitFullscreenSwipeSwitch), isTrue);

      await tapSettings(tester, settingsRow('portrait_reset'));
      await tapSettings(tester, find.byKey(const ValueKey('settings-confirm')));
      expect(h.settings.get(Settings.enablePortraitStreamAdaptation), isTrue);
      expect(h.settings.get(Settings.portraitRoomOverrides), isEmpty);
    });

    testWidgets('audience subpage relocated to D2 Advanced; AudienceInfoPage uses SettingsGroup', (tester) async {
      final h = await pumpSettings(tester, height: 3600, arguments: 'platforms');
      await expandSettingsAdvanced(tester, 'settings-advanced-sources');
      await tapSettings(tester, settingsRow('audience'));
      expectInOrder(tester, [
        settingsRow('audience_heat'),
        settingsRow('audience_online'),
        settingsRow('audience_platforms'),
        settingsRow('audience_heat_only'),
        settingsRow('audience_info'),
      ]);
      final douyin = find.byKey(const ValueKey('settings-audience-douyin'));
      expect(tester.widget<SettingsSwitchRow>(douyin).enabled, isFalse);
      await tapSettings(tester, settingsRow('audience_online'));
      expect(h.settings.get(Settings.preferRealOnlineCounts), isTrue);
      await tapSettings(tester, douyin);
      expect(h.settings.get(Settings.realOnlinePlatforms), isNot(contains('douyin')));

      await tapSettings(tester, settingsRow('audience_info'));
      expect(find.byKey(const ValueKey('settings-audience-info')), findsOneWidget);
      expect(find.byType(SettingsGroup), findsWidgets);
      expect(find.textContaining('本场累计看过的人数'), findsOneWidget);
    });
  });

  group('D3 Tab 2: player decoder kernel (ST-135..ST-148)', () {
    testWidgets('dead kernel & redundant player_proxy_link removed; MT9655 gated to TV; MPV drivers in Advanced', (
      tester,
    ) async {
      final h = await pumpSettings(tester, height: 2400, arguments: 'playerKernel');
      expect(settingsRow('kernel'), findsNothing, reason: 'dead KernelTile removed (ST-135)');
      expect(settingsRow('player_proxy_link'), findsNothing, reason: 'redundant proxy redirect removed (ST-146)');
      expect(settingsRow('tv_native_surface_view'), findsNothing, reason: 'MT9655 gated strictly to TV (ST-144)');

      // Basic decoder controls visible immediately.
      expectInOrder(tester, [settingsRow('hardware_decoding'), settingsRow('compat_mode'), settingsRow('hard_stop')]);
      // MPV low-level drivers collapsed in Advanced.
      expect(settingsRow('custom_output'), findsNothing);
      await expandSettingsAdvanced(tester, 'settings-advanced-kernel');
      expectInOrder(tester, [
        settingsRow('custom_output'),
        settingsRow('video_output'),
        settingsRow('audio_output'),
        settingsRow('hardware_decoder'),
        settingsRow('kernel_reset'),
      ]);
      expect(find.byKey(const ValueKey('settings-mpv-docs')), findsOneWidget);

      // Takeover rules intact.
      expect(_rowWidget(tester, 'hardware_decoder').enabled, isFalse);
      await tapSettings(tester, settingsRow('custom_output'));
      expect(h.settings.get(Settings.customPlayerOutput), isTrue);
      expect(_rowWidget(tester, 'hardware_decoder').enabled, isTrue);
      expect(_rowWidget(tester, 'hardware_decoding').enabled, isFalse);

      await tapSettings(tester, settingsRow('compat_mode'));
      expect(_rowWidget(tester, 'hardware_decoder').enabled, isFalse);
    });

    test('tv_native_surface_view is shown only when isTelevision == true', () {
      final entry = settingsCatalog.singleWhere((e) => e.id == 'tv_native_surface_view');
      expect(entry.when(const SettingsEnv(platform: TargetPlatform.android)), isFalse);
      expect(entry.when(const SettingsEnv(platform: TargetPlatform.windows)), isFalse);
      expect(entry.when(const SettingsEnv(platform: TargetPlatform.android, isTelevision: true)), isTrue);
    });

    testWidgets('MPV decoder picker lists platform decoders and restores defaults cleanly', (tester) async {
      final h = await pumpSettings(
        tester,
        height: 2400,
        arguments: 'playerKernel',
        seed: (s) async {
          await s.set(Settings.customPlayerOutput, true);
          await s.set(Settings.preferResolution, '超清');
          await s.set(Settings.useHardStopOnExit, true);
        },
      );
      await expandSettingsAdvanced(tester, 'settings-advanced-kernel');
      await tapSettings(tester, settingsRow('hardware_decoder'));
      expect(find.byKey(const ValueKey('settings-mpv-decoder')), findsOneWidget);
      await tapSettings(tester, find.byKey(const ValueKey('settings-mpv-option-mediacodec')));
      expect(h.settings.get(Settings.videoHardwareDecoder), 'mediacodec');

      await tapSettings(tester, settingsRow('kernel_reset'));
      await tapSettings(tester, find.byKey(const ValueKey('settings-confirm')));
      expect(h.settings.get(Settings.useHardStopOnExit), isFalse);
      expect(h.settings.get(Settings.preferResolution), '超清');
    });
  });

  group('rebuilt single-column 820px PipDanmakuPage (ST-149..ST-158, Sheet 19)', () {
    testWidgets('phone & desktop both use centered 820px single-column with full-width dark preview on top', (
      tester,
    ) async {
      for (final size in [const Size(393, 2600), const Size(1280, 900)]) {
        await pumpSettings(tester, width: size.width, height: size.height, arguments: 'pipDanmaku');
        expect(find.byKey(const ValueKey('settings-pip-rows')), findsOneWidget);
        expect(find.byKey(const ValueKey('settings-pip-two-columns')), findsNothing, reason: 'no 3-col squeeze');
        final preview = find.byKey(const ValueKey('settings-pip-preview'));
        expect(preview, findsOneWidget);
        expect(topOf(tester, preview), lessThan(topOf(tester, settingsRow('pip_danmaku'))));
        expect(tester.getSize(preview).width, lessThanOrEqualTo(readableContentMaxWidth));
      }
    });

    testWidgets('disambiguated PiP rows, inline DanmakuColorPalette, counter, off-collapse, and reset', (tester) async {
      final h = await pumpSettings(tester, width: 393, height: 3200, arguments: 'pipDanmaku');
      expectInOrder(tester, [
        settingsRow('pip_danmaku'),
        settingsRow('pip_opacity'),
        settingsRow('pip_speed'),
        settingsRow('pip_size'),
        settingsRow('pip_weight'),
        settingsRow('pip_auto_scale'),
        settingsRow('pip_no_emoji'),
        settingsRow('pip_original_color'),
        settingsRow('pip_color'),
        settingsRow('pip_area'),
        settingsRow('pip_max_visible'),
        settingsRow('pip_interval'),
        settingsRow('pip_auto_fps'),
        settingsRow('pip_fps'),
        settingsRow('pip_reset'),
      ]);

      // Disambiguated labels prevent collisions in Settings Search (ST-005).
      expect(_inRow('pip_speed', _text('小窗弹幕滚动速度')), findsOneWidget);
      expect(_inRow('pip_size', _text('小窗弹幕字体大小')), findsOneWidget);
      expect(_inRow('pip_opacity', _text('小窗弹幕不透明度')), findsOneWidget);
      expect(_inRow('pip_area', _text('小窗弹幕显示区域')), findsOneWidget);

      // Inline DanmakuColorPalette without modal dialog.
      await tapSettings(tester, settingsRow('pip_original_color'));
      await tapSettings(tester, settingsRow('pip_color'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(DanmakuColorPalette), findsOneWidget);
      await tapSettings(tester, find.byKey(const ValueKey('danmaku-color-ff00cd00')));
      expect(h.settings.get(Settings.pipDanmakuColor), 0xFF00CD00);

      // Max visible counter & reset confirmation.
      await tapSettings(tester, find.byKey(const ValueKey('settings-entry-pip_max_visible-increase')));
      expect(h.settings.get(Settings.pipDanmakuMaxVisibleCount), Settings.pipDanmakuMaxVisibleCount.defaultValue + 1);

      await tapSettings(tester, settingsRow('pip_reset'));
      await tapSettings(tester, find.byKey(const ValueKey('settings-confirm')));
      expect(h.settings.get(Settings.pipDanmakuMaxVisibleCount), Settings.pipDanmakuMaxVisibleCount.defaultValue);
      expect(h.settings.get(Settings.pipDanmakuUseOriginalColor), isTrue);

      // Disabling PiP danmaku folds detail groups cleanly.
      await tapSettings(tester, settingsRow('pip_danmaku'));
      expect(h.settings.get(Settings.enablePipDanmaku), isFalse);
      expect(settingsRow('pip_speed'), findsNothing);
      expect(_text('小窗弹幕已关闭'), findsOneWidget);
      expect(settingsRow('pip_reset'), findsOneWidget);
    });
  });
}
