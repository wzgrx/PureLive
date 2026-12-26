// Wave 3 ST-111..ST-134 (Sheet 19): unified canonical Danmaku Settings page
// (D3 Tab 1 + standalone RoutePath.kDanmakuSettings) built on native
// SettingsGroup/SettingsRow, dark live preview, quick presets, Basic/Advanced
// tiers, and universal Settings Search crumbs.
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/local_interaction/local_interaction_settings_page.dart';
import 'package:pure_live/features/settings/danmaku_page.dart';
import 'package:pure_live/features/settings/playback_tiles.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_page.dart';
import 'package:pure_live/features/shield/shield_page.dart';
import 'package:pure_live/routes/app_router.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';

import '../../support.dart';
import 'settings_harness.dart';

Finder _switchOf(String id) => find.descendant(of: settingsRow(id), matching: find.byType(Switch));

void main() {
  setUpAll(loadStrings);

  testWidgets('D3 Tab 1 opens canonical Danmaku settings with dark preview, presets, Basic core, and Advanced tier', (
    tester,
  ) async {
    final h = await pumpSettings(tester, height: 3200);
    await tapSettings(tester, settingsCategory(SettingsCategory.danmaku));

    expect(find.byKey(const ValueKey('settings-section-view-danmaku')), findsOneWidget);
    expect(find.byKey(const ValueKey('danmaku-live-preview')), findsOneWidget);

    // Master switch #1 + flying danmaku toggle + quick presets + Basic core rows.
    expectInOrder(tester, [
      find.byKey(const ValueKey('danmaku-live-preview')),
      settingsRow('danmaku_show'),
      settingsRow('danmaku_on_video'),
      find.byKey(const ValueKey('danmaku-save-template')),
      settingsRow('danmaku_area'),
      settingsRow('danmaku_opacity'),
      settingsRow('danmaku_speed'),
      settingsRow('danmaku_font_size'),
      settingsRow('danmaku_stroke'),
      settingsRow('collapse_repeated'),
      settingsRow('danmaku_list_style'),
      settingsRow('danmaku_list_font_size'),
      settingsRow('danmaku_show_gifts'),
      find.byKey(const ValueKey('danmaku-settings-more')),
    ]);

    // Advanced rows start collapsed.
    expect(settingsRow('danmaku_max_visible'), findsNothing);
    expect(settingsRow('danmaku_youtube_all'), findsNothing);

    // Master switch & inverted flying-danmaku switch write straight to store.
    await tapSettings(tester, settingsRow('danmaku_show'));
    expect(h.settings.get(Settings.enableDanmakuDisplay), isFalse);
    await tapSettings(tester, settingsRow('danmaku_show'));
    expect(h.settings.get(Settings.enableDanmakuDisplay), isTrue);

    expect(tester.widget<Switch>(_switchOf('danmaku_on_video')).value, isTrue);
    await tapSettings(tester, settingsRow('danmaku_on_video'));
    expect(h.settings.get(Settings.hideDanmaku), isTrue);
    expect(tester.widget<Switch>(_switchOf('danmaku_on_video')).value, isFalse);

    // Stroke toggle writes to store.
    expect(h.settings.get(Settings.enableDanmakuStroke), isTrue);
    await tapSettings(tester, settingsRow('danmaku_stroke'));
    expect(h.settings.get(Settings.enableDanmakuStroke), isFalse);

    // Quick preset save & restore buttons work.
    await tapSettings(tester, find.byKey(const ValueKey('danmaku-save-template')));
    expect(h.settings.get(Settings.savedDanmakuTemplate), isNotEmpty);
    expect(find.byKey(const ValueKey('danmaku-apply-template')), findsOneWidget);

    // Links to Font Manager, Block List (embedded in SettingsPane), and PiP Danmaku.
    expect(find.byKey(const ValueKey('danmaku-link-font')), findsOneWidget);
    await tapSettings(tester, find.byKey(const ValueKey('danmaku-link-pip')));
    expect(find.byType(PipDanmakuPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settleSettings(tester);

    await tapSettings(tester, find.byKey(const ValueKey('danmaku-link-block')));
    expect(find.byType(ShieldPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settleSettings(tester);

    await tapSettings(tester, find.byKey(const ValueKey('danmaku-link-local-interaction')));
    expect(find.byType(LocalInteractionSettingsPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settleSettings(tester);

    // Back returns to the 6-domain overview.
    await tester.tap(find.byType(BackButton));
    await settleSettings(tester);
    expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);
  });

  testWidgets('wide: D3 Danmaku opens inside centered 820px right pane beside 248px rail', (tester) async {
    await pumpSettings(tester, width: 1280, height: 800, arguments: 'danmaku');
    expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-section-view-danmaku')), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('settings-page-danmaku'))).dx,
      greaterThanOrEqualTo(settingsOverviewWidth),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('danmaku-live-preview'))).width,
      lessThanOrEqualTo(readableContentMaxWidth),
    );
  });

  testWidgets('search finds danmaku settings under "播放与弹幕 › ..." with Remix icons and no duplicates', (tester) async {
    await pumpSettings(tester);
    await searchSettingsFor(tester, '显示弹幕');
    expect(settingsRow('danmaku_show'), findsOneWidget);
    expect(settingsRow('video_danmaku_show'), findsNothing, reason: 'duplicate ST-112 removed');

    await searchSettingsFor(tester, '弹幕 速度');
    expect(settingsRow('danmaku_speed'), findsOneWidget);
    expect(find.text('播放与互动 › 弹幕与屏蔽 › 样式'), findsOneWidget);

    await searchSettingsFor(tester, '暂停');
    expect(settingsRow('danmaku_paused'), findsOneWidget);

    await searchSettingsFor(tester, '礼物');
    expect(settingsRow('danmaku_show_gifts'), findsOneWidget);
    expect(find.text('播放与互动 › 弹幕与屏蔽 › 弹幕列表'), findsWidgets);

    await searchSettingsFor(tester, '列表样式');
    expect(settingsRow('danmaku_list_style'), findsOneWidget);

    await searchSettingsFor(tester, '用户名');
    expect(settingsRow('danmaku_show_names'), findsOneWidget);

    await searchSettingsFor(tester, '相似');
    expect(settingsRow('video_block_list'), findsOneWidget);
  });

  testWidgets('A08.9 (D-038): tap switch explanation matches spec', (tester) async {
    await pumpSettings(tester);
    await searchSettingsFor(tester, '点击 弹幕');
    expect(settingsRow('danmaku_tap'), findsOneWidget);
    expect(
      find.descendant(of: settingsRow('danmaku_tap'), matching: find.text(withoutOrphan('控制条显示时点按画面上的弹幕打开操作面板'))),
      findsOneWidget,
    );
  });

  testWidgets('D05.2 & D03.4: max visible count and hold-on-press live inside Advanced tier and Search', (
    tester,
  ) async {
    final h = await pumpSettings(tester, height: 6000, arguments: 'danmaku');
    await expandSettingsAdvanced(tester, 'danmaku-advanced-toggle');

    expect(settingsRow('danmaku_max_visible'), findsOneWidget);
    expect(find.descendant(of: settingsRow('danmaku_max_visible'), matching: find.text('48 条')), findsOneWidget);
    expect(tester.widget<Switch>(_switchOf('danmaku_hold_on_press')).value, isTrue);
    await tapSettings(tester, settingsRow('danmaku_hold_on_press'));
    expect(h.settings.get(Settings.holdDanmakuOnPress), isFalse);

    await pumpSettings(tester);
    await searchSettingsFor(tester, '同屏');
    expect(settingsRow('danmaku_max_visible'), findsOneWidget);
    expect(find.text('播放与互动 › 弹幕与屏蔽 › 流畅度'), findsOneWidget);
    await searchSettingsFor(tester, '按住');
    expect(settingsRow('danmaku_hold_on_press'), findsOneWidget);
    expect(find.text('播放与互动 › 弹幕与屏蔽 › 画面弹幕交互'), findsOneWidget);
  });

  test('its route opens the canonical DanmakuSettingsPage', () {
    final page = pageRoutes[RoutePath.kDanmakuSettings]!(const RouteArgs(RoutePath.kDanmakuSettings));
    expect(page, isA<DanmakuSettingsPage>());
  });

  group('A08.12 & A08.15: gift switches, chat list size/spacing, and 2x text scale', () {
    testWidgets('gift switches follow parent showChatGifts; membership cards stays independent', (tester) async {
      final h = await pumpSettings(tester, height: 6000, arguments: 'danmaku');
      await expandSettingsAdvanced(tester, 'danmaku-advanced-toggle');

      for (final id in ['danmaku_valuable_gifts', 'danmaku_gift_yuan', 'danmaku_fly_gifts']) {
        expect(tester.widget<Switch>(_switchOf(id)).value, isFalse, reason: id);
      }
      expect(tester.widget<Switch>(_switchOf('danmaku_membership_cards')).value, isTrue);

      await tapSettings(tester, settingsRow('danmaku_valuable_gifts'));
      expect(h.settings.get(Settings.chatGiftsAboveTier), isTrue);
      await tapSettings(tester, settingsRow('danmaku_gift_yuan'));
      expect(h.settings.get(Settings.giftValueInYuan), isTrue);
      await tapSettings(tester, settingsRow('danmaku_fly_gifts'));
      expect(h.settings.get(Settings.danmakuShowGifts), isTrue);

      // Disabling showChatGifts greys out valuableGifts & giftYuan while keeping membershipCards active.
      await tapSettings(tester, settingsRow('danmaku_show_gifts'));
      expect(tester.widget<Switch>(_switchOf('danmaku_valuable_gifts')).onChanged, isNull);
      expect(tester.widget<Switch>(_switchOf('danmaku_gift_yuan')).onChanged, isNull);
      expect(tester.widget<Switch>(_switchOf('danmaku_membership_cards')).onChanged, isNotNull);

      await tapSettings(tester, settingsRow('danmaku_membership_cards'));
      expect(h.settings.get(Settings.superChatIncludesMembership), isFalse);
    });

    testWidgets('chat list font size, spacing, and 2x text scale at 360px have zero overflow', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpSettings(tester, width: 360, height: 9000, arguments: 'danmaku');
      await expandSettingsAdvanced(tester, 'danmaku-advanced-toggle');
      for (final id in [
        'danmaku_show',
        'danmaku_list_style',
        'danmaku_list_font_size',
        'danmaku_list_spacing',
        'danmaku_valuable_gifts',
        'danmaku_gift_yuan',
        'danmaku_fly_gifts',
      ]) {
        expect(settingsRow(id), findsOneWidget, reason: id);
        expect(tester.getRect(settingsRow(id)).right, lessThanOrEqualTo(360), reason: id);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('search finds gift rows and chat list size/spacing under "播放与弹幕 › ..."', (tester) async {
      await pumpSettings(tester);
      await searchSettingsFor(tester, '值钱');
      expect(settingsRow('danmaku_valuable_gifts'), findsOneWidget);
      expect(find.text('播放与互动 › 弹幕与屏蔽 › 弹幕列表'), findsOneWidget);

      await searchSettingsFor(tester, '换算成元');
      expect(settingsRow('danmaku_gift_yuan'), findsOneWidget);

      await searchSettingsFor(tester, '飞行 礼物');
      expect(settingsRow('danmaku_fly_gifts'), findsOneWidget);
      expect(find.text('播放与互动 › 弹幕与屏蔽 › 显示范围'), findsOneWidget);

      for (final words in ['上舰', '醒目留言 会员']) {
        await searchSettingsFor(tester, words);
        expect(settingsRow('danmaku_membership_cards'), findsOneWidget, reason: words);
      }

      for (final words in ['字号', '文字大小']) {
        await searchSettingsFor(tester, words);
        expect(settingsRow('danmaku_list_font_size'), findsOneWidget, reason: words);
      }
      for (final words in ['行距', '间距']) {
        await searchSettingsFor(tester, words);
        expect(settingsRow('danmaku_list_spacing'), findsOneWidget, reason: words);
      }
    });
  });
}
