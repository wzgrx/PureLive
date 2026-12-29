import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> visitSettingResults(
  WidgetTester t,
  String stage,
  List<String> areas,
  List<String> commands,
  Future<void> Function() ready,
  Future<void> Function(Finder) press,
  Future<void> Function(String, Finder) check,
  Future<void> Function(Finder) reveal,
  Future<void> Function(String? route) open,
) async {
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder word(String name) => find.text(name, findRichText: true);
  Finder tip(String name) => find.byTooltip(name);
  final split = t.view.physicalSize.width >= 790;
  final expected = ['搜索页头', '搜索与筛选', '设置结果', if (split) '主导航'];
  const quality = '画质和线路放在播放器控制栏';
  const toggleId = 'setting.live_play_pickers_in_video';
  final hit = key('settings-option-' + toggleId);
  final field = find.byType(TextField).first;
  final playback = key('settings-category-playback');
  void expectReturned() {
    expect(t.widget<TextField>(field).controller!.text, '画质');
    expect(hit.hitTestable(), findsOneWidget);
    final title = t.widget<ListTile>(hit).title! as Text;
    expect(title.textSpan?.toPlainText(), quality);
  }

  Future<void> child(String route, String step, Finder marker) async {
    expect(commands.last, route);
    await open(route);
    await check(step, marker);
    await press(tip('返回'));
    expect(commands.last, 'back');
    await open(null);
    expectReturned();
  }

  expect(areas, expected);
  expectReturned();
  await press(tip('编辑工具栏'));
  await check('zones', word('区域布局'));
  for (final (i, title) in expected.indexed) {
    final row = word('0${i + 1}  $title');
    await reveal(row);
    await press(row);
    await check('region-${i + 1}', tip('返回区域'));
    await press(tip('返回区域'));
  }
  await press(word('取消'));
  await press(tip('清空搜索'));
  await check('result-directory', playback);
  await t.enterText(field, 'zzzz-empty-setting');
  await ready();
  await check('result-empty', word('没有匹配的设置'));
  await press(word('查看全部设置'));
  await t.enterText(field, '画质');
  await ready();
  await check('result-highlight', hit);
  expectReturned();
  if (split) {
    final toggle = find.descendant(of: hit, matching: find.byType(Switch));
    final initial = t.widget<Switch>(toggle).value;
    await press(hit);
    await check('result-toggle', toggle);
    expect(t.widget<Switch>(toggle).value, !initial);
    await press(hit);
    expect(t.widget<Switch>(toggle).value, initial);
    final recording = key('settings-category-recording');
    await press(recording);
    await check('result-recording', recording);
    expect(t.widget<ListTile>(recording).selected, isTrue);
    expect(hit, findsNothing);
    await press(playback);
    await press(tip('打开完整分类'));
  } else {
    await press(hit);
    await child(toggleId, 'result-toggle', word(quality));
    await press(playback);
  }
  await child('category.playback', 'result-full', word('播放与解码'));
  await t.longPress(hit);
  await ready();
  await check('result-editor', tip('返回区域'));
  await reveal(tip('锁定此项'));
  await press(tip('锁定此项'));
  await check('result-locked', tip('解锁此项'));
  await press(tip('解锁此项'));
  await press(word('取消'));
  final header = key('region-0');
  final gesture = await t.startGesture(t.getCenter(hit));
  await t.pump(const Duration(milliseconds: 510));
  await gesture.moveTo(t.getCenter(header));
  await t.pump();
  await gesture.up();
  await ready();
  await check(
    'result-moved',
    find.descendant(of: header, matching: tip(quality)),
  );
  await press(tip('编辑工具栏'));
  await press(tip('撤销'));
  await press(word('完成'));
  await check('result-restored', hit);
  expectReturned();
}
