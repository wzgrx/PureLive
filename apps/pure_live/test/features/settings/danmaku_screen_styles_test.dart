import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';

import '../../support.dart';
import 'settings_harness.dart';

Finder _switch(String key) => find.byKey(ValueKey('danmaku-switch-$key'));
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(loadStrings);

  testWidgets('screen styles are independent persistent settings and disabling a style preserves its values', (
    tester,
  ) async {
    final h = await pumpSettings(tester, height: 4000, arguments: 'danmaku');
    expect(tester.widget<Switch>(_switch('scrollEnabled')).value, isTrue);
    for (final name in ['topEnabled', 'bottomEnabled', 'listEnabled']) {
      expect(tester.widget<Switch>(_switch(name)).value, isFalse);
    }
    final seconds = find.byKey(const ValueKey('danmaku-counter-fixedSeconds'));
    final rows = find.byKey(const ValueKey('danmaku-counter-listRows'));
    expect(tester.widget<CountButton>(seconds).enabled, isFalse);
    expect(tester.widget<CountButton>(rows).enabled, isFalse);
    for (final name in ['topEnabled', 'bottomEnabled', 'listEnabled']) {
      await tester.tap(_switch(name));
      await _settle(tester);
    }
    expect(tester.widget<CountButton>(seconds).enabled, isTrue);
    tester.widget<CountButton>(seconds).onChanged(11);
    tester.widget<CountButton>(rows).onChanged(2);
    await _settle(tester);
    await tester.tap(find.text('左至右'));
    await _settle(tester);
    await tester.tap(_switch('scrollEnabled'));
    await tester.tap(_switch('listEnabled'));
    await _settle(tester);
    expect(h.settings.get(Settings.danmakuScrollEnabled), isFalse);
    expect(h.settings.get(Settings.danmakuReverse), isTrue);
    expect(h.settings.get(Settings.danmakuTopEnabled), isTrue);
    expect(h.settings.get(Settings.danmakuBottomEnabled), isTrue);
    expect(h.settings.get(Settings.danmakuListEnabled), isFalse);
    expect(h.settings.get(Settings.danmakuFixedSeconds), 11);
    expect(h.settings.get(Settings.danmakuListRows), 2);
    expect(tester.widget<CountButton>(rows).enabled, isFalse);
    expect(find.text(i18n('danmaku_style_legacy_stacked')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings search exposes the same direction and list controls under screen styles', (tester) async {
    await pumpSettings(tester);
    await searchSettingsFor(tester, '反向');
    expect(settingsRow('danmaku_reverse'), findsOneWidget);
    expect(find.text('弹幕 › 画面样式'), findsOneWidget);
    await searchSettingsFor(tester, '列表 行数');
    expect(settingsRow('danmaku_list_rows'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
