import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> visitWall(
  WidgetTester t,
  String stage,
  Future<void> Function() ready,
  Future<void> Function(Finder) press,
  Future<void> Function(String, Finder) check,
  Future<void> Function(Finder) reveal,
) async {
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder word(String text) => find.text(text, findRichText: true);
  Finder tip(String text) => find.byTooltip(text);
  Finder page(String name) => find.byKey(PageStorageKey(name));
  Future<void> child(String panel, String text) async {
    final item = find.descendant(of: page(panel), matching: word(text));
    if (item.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        item,
        88,
        scrollable: find
            .descendant(of: page(panel), matching: find.byType(Scrollable))
            .first,
        maxScrolls: 15,
      );
    }
    await t.ensureVisible(item.first);
    await ready();
    await press(item);
  }

  if (stage == 'full') {
    await press(tip('退出全屏'));
    await check('wall-return', tip('编辑工具栏'));
  }
  await press(tip('编辑工具栏'));
  await check('zones', word('区域布局'));
  for (final (i, title) in ['多画面页头', '画面模式', '画面与声源', '单格与选台'].indexed) {
    final row = word('0${i + 1}  $title');
    await reveal(row);
    await press(row);
    await check('region-${i + 1}', tip('返回区域'));
    if (i == 2) {
      await press(word('无缝'));
      await press(word('标准').first);
    }
    await press(tip('返回区域'));
  }
  await press(word('取消'));
  await press(tip('选择直播间'));
  await check('wall-rooms', page('rooms'));
  await press(tip('关闭'));
  await press(tip('字幕记录'));
  await check('wall-transcript', page('transcript'));
  await press(tip('关闭'));
  if (stage == 'add') {
    await press(key('wall-cell-3'));
    await check('wall-add', page('rooms'));
    await child('rooms', '日落放映社');
    await press(word('确认选择'));
    await check('wall-filled', key('wall-grip-3'));
    await press(key('wall-cell-0'));
  }
  await press(tip('单格操作'));
  await check('wall-cell', page('cell'));
  for (final (name, id) in [
    ('单格录制', 'cellRecord'),
    ('字幕记录', 'transcript'),
    ('选择直播间', 'rooms'),
  ]) {
    await child('cell', name);
    await check('wall-$id-detail', page(id));
    if (id == 'cellRecord') {
      await child('cellRecord', '录制设置');
      await check('wall-recordPrefs', page('recordPrefs'));
      await press(tip('返回'));
    }
    await press(tip('返回'));
  }
  await press(tip('关闭'));
  await press(key('wall-quality'));
  await check('wall-quality', word('蓝光 1080P'));
  await press(word('蓝光 1080P'));
  await press(key('wall-line'));
  await check('wall-line', word('线路 2'));
  await press(word('线路 2'));
  await press(tip('暂停单格播放'));
  await check('wall-pause', tip('继续单格播放'));
  await press(tip('继续单格播放'));
  await press(tip('使用当前声音'));
  expect(key('wall-audible'), findsNothing);
  await press(tip('使用当前声音'));
  expect(key('wall-audible'), findsOneWidget);
  await press(word('四宫格'));
  final start = t.getTopLeft(key('wall-grip-0')) + const Offset(10, 9);
  final dest = t.getCenter(key('wall-cell-1'));
  final gesture = await t.startGesture(start);
  await t.pump(const Duration(milliseconds: 660));
  await gesture.moveTo(dest);
  await t.pump();
  await gesture.up();
  await ready();
  expect(
    find.descendant(of: key('wall-cell-1'), matching: key('wall-audible')),
    findsOneWidget,
  );
  await check('wall-swap', word('蓝光'));
  final subtitle = tip('字幕记录');
  final targetLane = key('region-3');
  final relocate = await t.startGesture(t.getCenter(subtitle));
  await t.pump(const Duration(milliseconds: 510));
  await relocate.moveTo(t.getTopLeft(targetLane) + const Offset(8, 11));
  await t.pump();
  await relocate.up();
  await ready();
  final moved = find.descendant(of: targetLane, matching: subtitle);
  expect(moved, findsOneWidget);
  await check('wall-relocate', moved);
  await press(moved);
  await check('wall-relocated-open', page('transcript'));
  await press(tip('关闭'));
  for (final (i, label) in ['双画面', '主辅', '单画面', '一主三辅', '四联', '四宫格'].indexed) {
    await t.ensureVisible(word(label));
    await ready();
    await press(word(label));
    await check('wall-layout-$i', key('wall-audible'));
  }
  await press(tip('画面 1 操作'));
  await check('wall-options', page('cell'));
  await child('cell', '移除当前画面');
  await check('wall-empty', word('为此空位选台'));
  await press(word('为此空位选台'));
  await check('wall-replace', page('rooms'));
  await child('rooms', '阿岚在路上');
  await press(word('确认选择'));
  expect(word('为此空位选台'), findsNothing);
  await press(tip('全屏'));
  await check('wall-full', tip('退出全屏'));
  for (var i = 0; i < 4; i++) {
    expect(key('wall-grip-$i').hitTestable(), findsOneWidget);
    expect(tip('画面 ${i + 1} 操作').hitTestable(), findsOneWidget);
  }
  await press(tip('恢复声音'));
  await press(tip('全部静音'));
  await press(tip('单格操作'));
  await check('wall-full-cell', page('cell'));
  await press(tip('关闭'));
  await press(tip('选择直播间'));
  await check('wall-full-rooms', page('rooms'));
  await press(tip('关闭'));
  await press(tip('退出全屏'));
}
