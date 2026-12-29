import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

Future<void> visitSearch(
  WidgetTester t,
  String stage,
  List<String> areas,
  List<String> commands,
  Future<void> Function() ready,
  Future<void> Function(Finder) press,
  Future<void> Function(String, Finder) check,
  Future<void> Function(Finder) reveal,
) async {
  Finder word(String s) => find.text(s, findRichText: true);
  Finder tip(String s) => find.byTooltip(s);
  final screen = t.view.physicalSize;
  final rail = screen.width >= 800 && screen.height > 460;
  final inline = rail || screen.width >= 700 && screen.height <= 460;
  final expected = [
    inline ? '搜索与平台' : '搜索输入',
    inline ? '筛选工具' : '搜索范围',
    '结果与历史',
    if (rail) '主导航',
  ];
  expect(areas, expected);
  await press(tip('编辑工具栏'));
  await check('zones', word('区域布局'));
  for (final (i, title) in expected.indexed) {
    final row = word('0${i + 1}  $title');
    await reveal(row);
    await press(row);
    await check('region-${i + 1}', i == 2 ? word('锁定卡片布局') : tip('返回区域'));
    if (i == 2) {
      await press(word('锁定卡片布局'));
      expect(word('卡片间距'), findsNothing);
      await press(word('锁定卡片布局'));
      expect(word('卡片间距'), findsOneWidget);
    }
    await press(tip('返回区域'));
  }
  await press(word('取消'));
  if (stage == 'error' || stage == 'loading') {
    await press(stage == 'error' ? word('重新搜索') : tip('刷新'));
    await check('retry', word('风起雪山，等日照金山'));
  }
  if (stage == 'empty') {
    await press(word('清空条件'));
    await check('query-clear', word('搜索全平台直播'));
  }
  if (stage == 'recent') {
    await press(tip('删除雪山'));
    await check('query-erase', word('撤销'));
    expect(word('雪山'), findsNothing);
    await press(word('撤销'));
    await check('query-undo', word('雪山'));
    expect(word('雪山'), findsOneWidget);
    await press(word('清空'));
    await check('query-clear-all', word('撤销'));
    await press(word('撤销'));
    await check('query-restore', word('雪山'));
    await press(tip('编辑工具栏'));
    final historyRow = word('03  结果与历史');
    await reveal(historyRow);
    await press(historyRow);
    await press(word('列表'));
    await press(word('完成'));
    await check('query-list', find.byType(ListTile));
    await press(tip('删除雪山'));
    await check('query-list-delete', word('撤销'));
    await press(word('撤销'));
    await press(word('雪山'));
    await check('query-again', word('风起雪山，等日照金山'));
  }

  await press(tip('排序'));
  await check('sort', word('排序方式'));
  await press(word('主播名称'));
  await press(tip('搜索平台'));
  await check('platform', word('直播平台'));
  final lastSite = word('快手').hitTestable().last;
  expect(lastSite, findsOneWidget);
  expect(t.getBottomRight(lastSite).dy, lessThan(screen.height));
  await press(word('哔哩哔哩').last);
  await check('query-source', tip('哔哩哔哩'));
  await press(tip('全部'));
  if (stage == 'people') await press(tip('直播间'));
  final input = find.byType(TextField).first;
  await t.enterText(input, '阿');
  await ready();
  await press(tip('搜索'));
  await check('query-submit', find.byType(GridView));
  await t.longPress(word('风起雪山，等日照金山').hitTestable().first);
  await ready();
  await check('query-room-edit', word('锁定卡片布局'));
  await press(word('取消'));
  await press(tip('主播'));
  await check('query-people', tip('关注主播'));
  await t.ensureVisible(word('阿岚在路上').first);
  await ready();
  await t.longPress(word('阿岚在路上').hitTestable().first);
  await ready();
  await check('query-people-edit', word('锁定卡片布局'));
  expect(word('直播状态'), findsNothing);
  expect(word('信息顺序'), findsNothing);
  await press(word('取消'));
  await press(tip('关注主播'));
  await check('follow', tip('已关注'));
  await press(tip('包含未开播'));
  await check('query-offline', tip('已关注'));
  expect(word('阿飞航拍'), findsNothing);
  await press(tip('包含未开播'));
  await check('query-all', word('阿飞航拍'));
  final toolRow = find.byKey(const ValueKey('region-1'));
  final gesture = await t.startGesture(
    t.getCenter(tip('搜索').hitTestable().first),
  );
  await t.pump(const Duration(milliseconds: 511));
  await gesture.moveTo(t.getTopLeft(toolRow) + const Offset(7, 13));
  await t.pump();
  await gesture.up();
  await ready();
  final relocated = find.descendant(of: toolRow, matching: tip('搜索'));
  await check('query-move', relocated);
  await t.enterText(input, '阿岚');
  await ready();
  await press(relocated);
  await check('query-moved-submit', word('阿岚在路上'));
  await press(tip('清空'));
  await check('query-reset', tip('粘贴并搜索'));
  var clipboard = '';
  final messenger = t.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async =>
        call.method == 'Clipboard.getData' ? {'text': clipboard} : null,
  );
  try {
    await press(tip('粘贴并搜索'));
    await check('query-empty-paste', word('未读到文字，请在输入框内粘贴'));
    clipboard = '阿海';
    await press(tip('粘贴并搜索'));
    await check('query-paste', word('阿海漫游记'));
    await press(tip('清空'));
    clipboard = 'https://live.bilibili.com/12345';
    await press(tip('粘贴并搜索'));
    expect(commands.last, 'route.LivePlay');
  } finally {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  }
}
