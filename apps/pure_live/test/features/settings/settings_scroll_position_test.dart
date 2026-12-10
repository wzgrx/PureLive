// A11.6 + Wave 3 6-Domain: back from a page or subpage restores scroll
// positions cleanly across phone, two-pane desktop, and width resizes.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/record_settings/record_settings_page.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_page.dart';
import 'package:pure_live/features/shield/shield_page.dart';

import '../../scroll_support.dart';
import '../../support.dart';
import 'settings_harness.dart';

ScrollPosition _position(WidgetTester tester, String key) => scrollPositionOf(tester, find.byKey(ValueKey(key)));

Future<double> _scroll(WidgetTester tester, String key, double by) => scrollDown(tester, find.byKey(ValueKey(key)), by);

Future<double> _open(WidgetTester tester, String key, Finder row) async {
  final list = find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Scrollable)).first;
  await tester.scrollUntilVisible(row, 120, scrollable: list);
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  final pixels = _position(tester, key).pixels;
  await tester.tap(row);
  await tester.pump();
  await settleSettings(tester);
  return pixels;
}

void main() {
  setUpAll(loadStrings);

  group('phone (one column)', () {
    testWidgets('Wave 3 ST-016: 6-domain overview fits on one phone screen without scrolling', (tester) async {
      await pumpSettings(tester, width: 393, height: 852);
      for (final domain in SettingsDomain.values) {
        final rect = tester.getRect(settingsDomain(domain));
        expect(rect.top, greaterThanOrEqualTo(0), reason: domain.name);
        expect(rect.bottom, lessThanOrEqualTo(852), reason: '${domain.name} fits within 1 phone viewport');
      }
    });

    testWidgets('domain -> back (button and system back) returns cleanly to the 6-domain overview', (tester) async {
      await pumpSettings(tester, height: 800);
      await tapSettings(tester, settingsDomain(SettingsDomain.general));
      expect(find.byKey(const ValueKey('settings-page-general')), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await settleSettings(tester);
      expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);

      await tapSettings(tester, settingsDomain(SettingsDomain.playback));
      expect(find.byKey(const ValueKey('settings-page-playback')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleSettings(tester);
      expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);
    });

    testWidgets('two levels deep: D3 Video -> Portrait subpage -> back -> back keeps scroll position', (tester) async {
      await pumpSettings(tester, height: 800);
      await tapSettings(tester, settingsDomain(SettingsDomain.playback));
      await _scroll(tester, 'settings-section-view-video', 300);
      final video = await _open(tester, 'settings-section-view-video', settingsRow('portrait'));
      expect(find.byKey(const ValueKey('settings-section-view-portrait')), findsOneWidget);
      await _scroll(tester, 'settings-section-view-portrait', 200);

      await tester.binding.handlePopRoute();
      await settleSettings(tester);
      expect(_position(tester, 'settings-section-view-video').pixels, video);
      await tester.binding.handlePopRoute();
      await settleSettings(tester);
      expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);
    });

    testWidgets('D3 Danmaku -> embedded ShieldPage -> back restores Danmaku scroll position', (tester) async {
      final h = await pumpSettings(tester, height: 800);
      await tapSettings(tester, settingsDomain(SettingsDomain.playback));
      await tapSettings(tester, find.byKey(const ValueKey('settings-playback-tab-1')));
      final before = await _open(
        tester,
        'settings-section-view-danmaku',
        find.byKey(const ValueKey('danmaku-link-block')),
      );
      expect(before, greaterThan(0));
      expect(h.opened, isEmpty);
      expect(find.byType(ShieldPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleSettings(tester);
      expect(_position(tester, 'settings-section-view-danmaku').pixels, before);
    });

    testWidgets('search results -> reveal target -> back keeps search results scrolled; new query resets to 0', (
      tester,
    ) async {
      await pumpSettings(tester, height: 800);
      await searchSettingsFor(tester, '弹幕');
      final row = settingsRow('pip_danmaku_entry');
      final list = find
          .descendant(of: find.byKey(const ValueKey('settings-search-results')), matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(row, 300, maxScrolls: 100, scrollable: list);
      await tester.pumpAndSettle();
      final before = _position(tester, 'settings-search-results').pixels;
      expect(before, greaterThan(0));
      await tapSettings(tester, row);
      expect(find.byKey(const ValueKey('settings-page-playback')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleSettings(tester);
      expect(_position(tester, 'settings-search-results').pixels, before);

      await searchSettingsFor(tester, '代理');
      expect(_position(tester, 'settings-search-results').pixels, 0);
    });
  });

  group('wide (two panes)', () {
    for (final (name, size) in [
      ('1280 × 800', const Size(1280, 800)),
      ('landscape phone 852 × 393', const Size(852, 393)),
    ]) {
      testWidgets('$name: right pane keeps its page under a sub-page and embeds D4 recording cleanly', (tester) async {
        final h = await pumpSettings(tester, width: size.width, height: size.height);
        await tapSettings(tester, settingsDomain(SettingsDomain.playback));
        expect(find.byKey(const ValueKey('settings-page-playback')), findsOneWidget);
        await _scroll(tester, 'settings-section-view-video', 300);
        final video = await _open(tester, 'settings-section-view-video', settingsRow('portrait'));
        await tester.binding.handlePopRoute();
        await settleSettings(tester);
        expect(_position(tester, 'settings-section-view-video').pixels, video);

        await tester.tap(settingsDomain(SettingsDomain.recording));
        await tester.pump();
        await settleSettingsFiles(tester);
        expect(h.opened, isEmpty);
        expect(find.byType(RecordSettingsPage), findsOneWidget);
        expect(tester.getTopLeft(find.byType(RecordSettingsPage)).dx, greaterThanOrEqualTo(settingsOverviewWidth));
      });
    }

    testWidgets('turning across 840 keeps the open domain page scroll position', (tester) async {
      await pumpSettings(tester, width: 1280, height: 700);
      await tapSettings(tester, settingsDomain(SettingsDomain.playback));
      final before = await _scroll(tester, 'settings-section-view-video', 220);
      tester.view.physicalSize = const Size(500, 700);
      await settleSettings(tester);
      expect(find.byKey(const ValueKey('settings-overview')), findsNothing);
      expect(_position(tester, 'settings-section-view-video').pixels, before);
    });
  });
}
