import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Audit a live editor after the visible toolbar button has opened it.
/// Report only routes that were tapped, presented and returned from.
Future<void> walkLayoutEditor(
  WidgetTester t,
  List<String> visited, {
  required bool room,
}) async {
  Finder key(String value) => find.byKey(ValueKey(value));
  Finder label(String text) => find.text(text, findRichText: true);
  void shown(Finder f, String name) {
    if (f.evaluate().isEmpty) throw StateError('missing $name');
  }

  Future<void> tap(Finder finder, String name) async {
    shown(finder, name);
    if (finder.hitTestable().evaluate().isEmpty) {
      await t.ensureVisible(finder.first);
      await t.pump();
    }
    shown(finder.hitTestable(), 'hit target $name');
    await t.tap(finder.hitTestable().first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 540));
  }

  if (room) {
    for (var i = 1; i <= 6; i++) {
      await tap(key('room64-zone-$i'), 'room $i');
      shown(key('room64-content-$i'), 'room section $i');
      visited.add('room-$i');
    }
    await tap(label('取消'), 'cancel room');
    if (key('room64-save').evaluate().isNotEmpty)
      throw StateError('room left open');
    return;
  }
  final panel = key('area-panel-null');
  final scroll = find.descendant(of: panel, matching: find.byType(Scrollable));
  final more = label('更多布局设置');
  Future<void> reveal(Finder f) async {
    if (f.evaluate().isEmpty) {
      shown(scroll, 'regions list');
      await t.scrollUntilVisible(
        f,
        80,
        scrollable: scroll.first,
        maxScrolls: 10,
      );
      await t.pump();
    }
    shown(f, 'overview row');
  }

  // An overview may omit unused zones, or show an informational row only.
  // Read its actual children so even rows below the fold get exercised.
  final list = t.widget<ListView>(panel);
  final children = (list.childrenDelegate as SliverChildListDelegate).children;
  for (final item in children) {
    if (item.key case ValueKey<String>(value: final name)
        when name.startsWith('area-row-')) {
      final z = int.parse(name.split('-').last);
      final row = key(name);
      await reveal(row);
      final ink = find.descendant(of: row, matching: find.byType(InkWell));
      if (t.widget<InkWell>(ink.first).onTap == null) continue;
      final title = find.descendant(
        of: row,
        matching: find.textContaining(RegExp('^0[1-4]  '), findRichText: true),
      );
      final caption = t.widget<RichText>(title).text.toPlainText().substring(4);
      await tap(row, name);
      shown(key('area-panel-$z'), 'options for $name');
      await tap(find.byTooltip('返回区域'), 'return from $name');
      shown(panel, 'restored overview');
      visited.add('zone-${z + 1}|$caption');
    }
  }
  await reveal(more);
  await tap(more, 'advanced');
  await t.pump(const Duration(milliseconds: 540));
  shown(label('自定义布局'), 'advanced title');
  final shells = key('layout-section-3').evaluate().isEmpty
      ? [0, 2]
      : [0, 1, 2];
  for (final (i, section) in shells.indexed) {
    await tap(key('layout-section-${i + 1}'), 'layout $section');
    shown(find.byKey(ValueKey(section)), 'layout tab $section');
    visited.add(['page', 'menu', 'navigation'][section]);
  }
  await tap(label('取消'), 'cancel advanced');
  if (key('layout-section-1').evaluate().isNotEmpty)
    throw StateError('advanced left open');
}
