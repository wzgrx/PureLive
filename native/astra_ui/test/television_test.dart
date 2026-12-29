import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/src/television_index.dart';

void main() {
  final rows = jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  final model = jsonDecode(tvAtlasData) as Map;
  testWidgets('wide TV scales real controls to the available surface', (
    t,
  ) async {
    t.view.physicalSize = const Size(1600, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TelevisionWalkthrough(
            target: 'tv.route.Initial',
            profile: 'tvwide',
          ),
        ),
      ),
    );
    await t.pump();
    final last = t.getRect(find.byKey(const ValueKey('tv-17')));
    expect(last.right, greaterThan(1500));
    expect(last.bottom, greaterThan(770));
    expect(last.right, lessThan(1600));
    expect(last.bottom, lessThan(900));
  });
  testWidgets('TV remote enters live room and restores the focused room', (
    t,
  ) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TelevisionWalkthrough(
            target: 'tv.route.Initial',
            profile: 'tv',
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    for (final k in [
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.select,
    ]) {
      await t.sendKeyEvent(k);
      await t.pumpAndSettle();
    }
    expect(find.text('原画1080P60'), findsOneWidget);
    expect(find.text('深夜窑炉 · 手作披萨'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('原画1080P60'), findsNothing);
    await t.pump(const Duration(milliseconds: 225));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    final hub = t.widget<TelevisionHub>(find.byType(TelevisionHub));
    expect(hub.restore, 11);
  });
  testWidgets('TV keeps a single range for multiple screens', (t) async {
    final choices = <Object?>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TelevisionHub(
            target: 'ui.tv.multi-danmaku',
            stage: 'main',
            profile: 'tv',
            onBack: () {},
            onOpen: (_) {},
            onChanged: (_, s) => choices.add(s),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pumpAndSettle();
    expect(choices, ['仅选中画面']);
    expect(find.text('✓'), findsOneWidget);
  });
  testWidgets('TV back cancels a pending move without saving', (t) async {
    final events = <Object?>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TelevisionHub(
            target: 'ui.tv.room-order',
            stage: 'main',
            profile: 'tv',
            onBack: () {},
            onOpen: (_) {},
            onChanged: (_, s) => events.add(s),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final first = t.getCenter(find.text('山野阿澈'));
    for (final k in [LogicalKeyboardKey.select, LogicalKeyboardKey.arrowDown]) {
      await t.sendKeyEvent(k);
      await t.pump();
    }
    expect(t.getCenter(find.text('山野阿澈')).dy, greaterThan(first.dy));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(t.getCenter(find.text('山野阿澈')), first);
    expect(events, isEmpty);
  });
  for (final x in rows.where((x) => x['view'] == 'tv63')) {
    test(x['key'], () {
      final id = (x['key'] as String).split('--').first;
      final frame =
          model['pages'][id + '@' + x['stage']][x['platform'] == 'tvwide'
              ? 'wide'
              : 'normal'];
      final targets = (frame['nodes'] as List)
          .where((n) => n['action'] != null)
          .toList();
      if (x['stage'] == 'clean') {
        expect(targets, isEmpty);
        return;
      }
      expect(frame['initial'], inInclusiveRange(0, targets.length - 1));
      final bounds = <Rect>[];
      final scale = x['width'] / 1280.0;
      for (final n in targets) {
        final b = n['b'] as List;
        final r = Rect.fromLTWH(
          b[0] * scale,
          b[1] * scale,
          b[2] * scale,
          b[3] * scale,
        );
        expect(r.width, greaterThanOrEqualTo(44));
        expect(r.height, greaterThanOrEqualTo(44));
        expect(r.bottom, lessThanOrEqualTo(x['height'] + 0.1));
        expect(r.right, lessThanOrEqualTo(x['width'] + 0.1));
        expect(bounds.any((e) => e.overlaps(r)), isFalse);
        bounds.add(r);
      }
      if (id.endsWith('quality') || id.endsWith('line'))
        expect(targets.where((t) => t['value'] == '✓').length, 1);
    });
  }
}
