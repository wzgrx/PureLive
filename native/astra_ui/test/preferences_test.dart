import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  final rows = jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  test('dynamic color and refresh rate are mobile-only', () {
    const devices = ['windows', 'mac', 'linux', 'ios', 'ipad', 'android', 'pad'];
    void check(String id, String condition, List<String> supported) {
      final entry = lookupDirectory.singleWhere((e) => e.id == id);
      expect(entry.availability, condition);
      expect(
        devices.where((d) => supportsSettingPlatform(d, entry.availability)),
        supported,
        reason: id,
      );
    }

    check('setting.dynamic_color', 'Android', ['android', 'pad']);
    check('setting.refresh_rate', 'Android 或 iOS', [
      'ios', 'ipad', 'android', 'pad',
    ]);
  });
  test('dependent options, exclusivity, and bounded controls', () {
    final d = PreferenceDraft();
    expect(d.read('setting.playback_line_details'), false);
    expect(
      d.blockedBy('setting.refresh_interval', 'android'),
      'setting.auto_refresh',
    );
    d.update('setting.auto_refresh', true);
    expect(d.blockedBy('setting.refresh_interval', 'android'), isNull);
    d.update('setting.audience_online', true);
    expect(d.read('setting.audience_heat'), false);
    d.update('setting.pip_size', 326);
    expect(d.read('setting.pip_size'), 24);
    d.resetGroup('setting.pip_reset');
    expect(d.read('setting.pip_size'), 12);
    d.update('setting.compat_mode', true);
    expect(
      d.blockedBy('setting.hardware_decoding', 'android'),
      'setting.compat_mode',
    );
    expect(d.blockedBy('setting.hardware_decoding', 'windows'), isNull);
    d.dispose();
  });
  testWidgets('recording gift dependency and cancel deletion', (t) async {
    final d = PreferenceDraft();
    final calls = <String>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreferencesView(
            target: 'category.recording',
            draft: d,
            profile: 'android',
            onOpen: calls.add,
            onSearch: () {},
            onBack: () {},
          ),
        ),
      ),
    );
    Finder findItem(String k) => find.byKey(ValueKey('pref-' + k));
    await t.tap(findItem('search.rec_danmaku'));
    await t.pumpAndSettle();
    await t.tap(findItem('setting.record_danmaku_gifts'));
    await t.pumpAndSettle();
    expect(d.read('setting.record_danmaku_gifts'), isTrue);
    final clear = findItem('search.rec_clear_all');
    await t.ensureVisible(clear);
    await t.pumpAndSettle();
    await t.tap(clear);
    await t.pumpAndSettle();
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
  });
  testWidgets('slider updates draft and prerequisite locks it', (t) async {
    final d = PreferenceDraft();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreferencesView(
            target: 'setting.liquid_glass_frost',
            draft: d,
            profile: 'android',
            onOpen: (_) {},
            onSearch: () {},
            onBack: () {},
          ),
        ),
      ),
    );
    final frost = find.byKey(
      const ValueKey('range-setting.liquid_glass_frost'),
    );
    final bar = t.getRect(frost);
    await t.tapAt(Offset(bar.left + bar.width * .72, bar.center.dy));
    await t.pumpAndSettle();
    expect(d.read('setting.liquid_glass_frost'), greaterThan(50));
    await t.tap(find.byKey(const ValueKey('pref-setting.liquid_glass')));
    await t.pumpAndSettle();
    expect(t.widget<Slider>(frost).onChanged, isNull);
  });
  for (final x in rows.where((b) => b['view'] == 'prefDetail')) {
    testWidgets(x['key'], (t) async {
      final size = Size(x['width'] * 1.0, x['height'] * 1.0);
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final id = (x['key'] as String).split('--').first;
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: x['dark'] ? Brightness.dark : Brightness.light,
          ),
          home: Scaffold(
            body: PreferencesView(
              target: id,
              profile: x['platform'],
              secondary: x['stage'] == 'scroll1',
              onOpen: (_) {},
              onBack: () {},
              onSearch: () {},
            ),
          ),
        ),
      );
      await t.pump();
      if (id.startsWith('setting.')) {
        final row = find.byKey(ValueKey('pref-' + id));
        if ((id == 'setting.dynamic_color' || id == 'setting.refresh_rate') &&
            const {'windows', 'miniwin', 'mac', 'linux'}.contains(x['platform'])) {
          expect(row, findsNothing);
          return;
        }
        final bounds = t.getRect(row);
        expect(bounds.top, greaterThanOrEqualTo(48));
        expect(bounds.bottom, lessThanOrEqualTo(size.height + 1));
        expect(bounds.width, greaterThan(259));
      } else if (id == 'category.playback') {
        expect(
          find.byKey(const ValueKey('pref-setting.desktop_volume')),
          const {'windows', 'miniwin', 'mac', 'linux'}.contains(x['platform'])
              ? findsOneWidget
              : findsNothing,
        );
      } else if (id == 'category.recording') {
        expect(find.text('同时录制弹幕'), findsOneWidget);
      } else {
        expect(find.byTooltip('搜索设置'), findsOneWidget);
      }
    });
  }
}
