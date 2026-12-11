import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../support.dart';
import 'settings_harness.dart';

Finder _switchOf(String id) => find.descendant(of: settingsRow(id), matching: find.byType(Switch));

void main() {
  setUpAll(loadStrings);

  testWidgets('screen styles are independent persistent settings and disabling a style preserves its values', (
    tester,
  ) async {
    final h = await pumpSettings(tester, height: 5000, arguments: 'danmaku');
    await expandSettingsAdvanced(tester, 'danmaku-advanced-toggle');
    expect(tester.widget<Switch>(_switchOf('danmaku_scroll_enabled')).value, isTrue);
    for (final id in ['danmaku_top_enabled', 'danmaku_bottom_enabled', 'danmaku_list_enabled']) {
      expect(tester.widget<Switch>(_switchOf(id)).value, isFalse);
    }
    expect(
      tester
          .widget<Slider>(find.descendant(of: settingsRow('danmaku_list_rows'), matching: find.byType(Slider)))
          .onChanged,
      isNull,
    );

    for (final id in ['danmaku_top_enabled', 'danmaku_bottom_enabled', 'danmaku_list_enabled']) {
      await tapSettings(tester, settingsRow(id));
    }
    tester
        .widget<Slider>(find.descendant(of: settingsRow('danmaku_fixed_seconds'), matching: find.byType(Slider)))
        .onChanged!(11);
    tester
        .widget<Slider>(find.descendant(of: settingsRow('danmaku_list_rows'), matching: find.byType(Slider)))
        .onChanged!(2);
    await tester.pump(const Duration(milliseconds: 300));
    await settleSettings(tester);

    await tapSettings(tester, settingsRow('danmaku_reverse'));
    await tapSettings(tester, find.byKey(const ValueKey('settings-choice-true')));
    await tapSettings(tester, settingsRow('danmaku_scroll_enabled'));
    await tapSettings(tester, settingsRow('danmaku_list_enabled'));

    expect(h.settings.get(Settings.danmakuScrollEnabled), isFalse);
    expect(h.settings.get(Settings.danmakuReverse), isTrue);
    expect(h.settings.get(Settings.danmakuTopEnabled), isTrue);
    expect(h.settings.get(Settings.danmakuBottomEnabled), isTrue);
    expect(h.settings.get(Settings.danmakuListEnabled), isFalse);
    expect(h.settings.get(Settings.danmakuFixedSeconds), 11);
    expect(h.settings.get(Settings.danmakuListRows), 2);
    expect(
      tester
          .widget<Slider>(find.descendant(of: settingsRow('danmaku_list_rows'), matching: find.byType(Slider)))
          .onChanged,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings search exposes the same direction and list controls under screen styles', (tester) async {
    await pumpSettings(tester);
    await searchSettingsFor(tester, '反向');
    expect(settingsRow('danmaku_reverse'), findsOneWidget);
    expect(find.text('播放与互动 › 弹幕与屏蔽 › 画面样式'), findsOneWidget);
    await searchSettingsFor(tester, '列表 行数');
    expect(settingsRow('danmaku_list_rows'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
