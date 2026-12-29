import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> visitHistory(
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
  Finder key(String id) => find.byKey(ValueKey(id));
  Finder word(String value) => find.text(value, findRichText: true);
  Finder tip(String value) => find.byTooltip(value);
  Future<void> hit(Finder f) async {
    await reveal(f);
    await press(f);
  }

  Future<void> show(String label, Finder f) async {
    await reveal(f);
    await check(label, f.hitTestable());
  }

  Future<void> back() async {
    final nativeBack = find.byType(BackButton);
    await press(
      nativeBack.hitTestable().evaluate().isNotEmpty ? nativeBack : tip('返回'),
    );
    expect(commands.last, 'back');
    await open(null);
  }

  final event = areas.first == '日志页头';
  final expected = event
      ? ['日志页头', '日志筛选', '统计与事件', '主导航']
      : ['观看历史', '历史筛选', '观看记录', '主导航'];
  expect(areas, expected);
  final editor = tip('编辑工具栏');
  await press(editor);
  await check('zones', word('区域布局'));
  for (final (i, name) in expected.indexed) {
    await hit(word('0${i + 1}  $name'));
    await check('region-${i + 1}', tip('返回区域'));
    await press(tip('返回区域'));
  }
  await hit(word('更多布局设置'));
  await check('watch-advanced', word('自定义布局'));
  await press(word('取消'));

  final link = key('button:journal');
  final target = event ? 'route.History' : 'route.WatchJournal';
  await t.longPress(link);
  await ready();
  await check('watch-hold', tip('返回区域'));
  await press(word('取消'));
  final head = key('region-0');
  final drag = await t.startGesture(t.getCenter(link));
  await t.pump(const Duration(milliseconds: 510));
  await drag.moveTo(t.getCenter(head));
  await t.pump();
  await drag.up();
  await ready();
  final moved = find.descendant(
    of: head,
    matching: tip(event ? '观看历史' : '观看日志'),
  );
  await check('watch-drag', moved.hitTestable());
  await press(moved);
  expect(commands.last, target);
  await press(editor);
  await press(tip('撤销'));
  await press(word('完成'));
  await check('watch-undo', link.hitTestable());

  final menu = key(event ? 'journal:more' : 'history:more');
  if (stage == 'empty') {
    await press(menu);
    expect(t.widget<ListTile>(key('history-clear')).enabled, isFalse);
    await check('history-none', word('历史管理'));
    await press(tip('关闭'));
    await hit(word('去热门看看'));
    expect(commands.last, 'route.Popular');
    await open('route.Popular');
    await check('history-popular', word('哔哩哔哩'));
    return;
  }
  if (stage == 'error' || stage == 'loading') {
    await hit(stage == 'error' ? word('重新读取') : key('history:contentRefresh'));
    await check('history-retry', key('watch-row-0'));
    await press(link);
    await open(target);
    await check('history-journal', word('1 小时 56 分钟'));
    await back();
    await check('history-resumed', key('watch-row-0'));
    return;
  }

  final input = key('history-filter-field');
  await t.enterText(input, '无此主播');
  await ready();
  await show('watch-no-match', word('清空筛选'));
  await hit(word('清空筛选'));
  await t.enterText(input, '厨房');
  await ready();
  await check('watch-query', key('watch-row-1'));
  expect(key('watch-row-0'), findsNothing);
  await press(tip('清空搜索'));
  await hit(find.descendant(of: head, matching: word('直播')));
  await check('watch-live', key('watch-row-0'));
  expect(key('watch-row-1'), findsNothing);
  await hit(find.descendant(of: head, matching: word('回放')));
  await check('watch-replay', key('watch-row-1'));
  expect(key('watch-row-0'), findsNothing);
  await hit(word('全部记录'));
  await press(link);
  await open(target);
  await check(
    'watch-linked',
    key(event ? 'history-count' : 'journal-duration'),
  );
  await back();
  await check('watch-return', link);

  Future<void> player(int i, String title) async {
    // Open a specific non-default room. A generic default player is a failure.
    await hit(key('watch-row-$i'));
    final route = i.isEven
        ? 'route.LivePlay/history:$i'
        : 'route.ArchivePlayer/$i:5812:0';
    expect(commands.last, route);
    await open(route);
    await check(i.isEven ? 'watch-room' : 'watch-archive', word(title));
    if (i.isOdd && t.view.physicalSize.height < 460) {
      await press(tip('返回'));
      await check('watch-archive-portrait', word(title));
    }
    await back();
    await check('watch-restored-$i', link);
  }

  await player(2, '潮起时，远方的灯塔');
  await player(1, '深夜窑炉，第一份披萨');

  final confirm = key('watch-confirm');
  final order = key('button:direction');
  if (event) {
    expect(word('1 小时 56 分钟'), findsOneWidget);
    await press(key('journal:period'));
    await check('journal-period', word('本周'));
    await hit(word('本周'));
    await check('journal-week', word('2 小时 34 分钟'));
    await hit(key('journal:contentKind1'));
    expect(key('watch-event-0-end'), findsNothing);
    await show('journal-starts', key('watch-event-0-start'));
    await hit(key('journal:contentKind2'));
    expect(key('watch-event-0-start'), findsNothing);
    await show('journal-stops', key('watch-event-0-end'));
    await hit(order);
    await show('journal-earliest', key('watch-event-5-end'));
    await hit(order);
    await press(menu);
    await check('journal-options', word('日志选项'));
    for (final item in ['starts', 'stops', 'enabled']) {
      await hit(key('watch-journal-$item'));
    }
    expect(
      t.widget<SwitchListTile>(key('watch-journal-starts')).onChanged,
      isNull,
    );
    await check('journal-disabled', key('watch-journal-enabled'));
    await press(tip('关闭'));
    await show('journal-paused', word('已暂停记录'));
    await press(menu);
    for (final item in ['enabled', 'starts', 'stops']) {
      await hit(key('watch-journal-$item'));
    }
    await hit(key('watch-journal-export'));
    final body = key('watch-export-body');
    await check('journal-export', body);
    final value = t.widget<SelectableText>(body).data!;
    expect(value.split('\n').length, 6);
    expect(value, contains('停止观看'));
    expect(value, isNot(contains('开始观看')));
    expect(value, isNot(contains('小北')));
    await press(tip('关闭'));
    await hit(key('journal:contentKind0'));
    await press(menu);
    await hit(key('watch-journal-clear'));
    await check('journal-warning', confirm);
    await press(word('取消'));
    expect(key('journal-duration'), findsOneWidget);
    await press(menu);
    await hit(key('watch-journal-clear'));
    await press(confirm);
    await check('journal-cleared', word('还没有观看日志'));
    await press(link);
    await open(target);
    await check('journal-history-kept', key('watch-row-0'));
    await back();
    expect(word('还没有观看日志'), findsOneWidget);
    return;
  }

  await press(order);
  await check('history-earliest', key('watch-row-5'));
  await press(order);
  final first = key('watch-row-0');
  // Tap the artwork side so the remove affordance is never activated.
  await t.longPressAt(t.getTopLeft(first) + const Offset(42, 32));
  await ready();
  await check('history-room-menu', key('history-open'));
  await hit(key('history-follow'));
  await press(key('history:contentFollow'));
  await check('history-batch', word('批量关注'));
  expect(t.widget<CheckboxListTile>(key('history-check-0')).value, isTrue);
  await hit(key('history-follow-all'));
  await check('history-select', word('已选 5 位'));
  await hit(key('history-follow-save'));
  await press(menu);
  await check('history-more', word('历史管理'));
  await hit(key('history-limit'));
  await check('history-presets', key('history-limit-50'));
  await hit(key('history-limit-0'));
  final custom = find.descendant(
    of: key('history-limit-custom'),
    matching: find.byType(TextField),
  );
  await reveal(custom);
  await t.enterText(custom, '-1');
  await ready();
  await show('history-invalid', word('请输入非负整数'));
  await t.enterText(custom, '4');
  await ready();
  await hit(key('history-limit-save'));
  await check('history-reduce', confirm);
  await press(confirm);
  await check('history-limited', word('观看历史  4 / 4 条'));
  await hit(key('history-remove-0'));
  await check('history-remove', confirm);
  await press(word('取消'));
  await hit(key('history-remove-0'));
  await press(confirm);
  expect(first, findsNothing);
  await hit(find.descendant(of: head, matching: word('回放')));
  await press(menu);
  await hit(key('history-clear'));
  await check('history-clear-filter', word('清空筛选结果？'));
  await press(confirm);
  await show('history-empty-filter', word('清空筛选'));
  await hit(word('清空筛选'));
  expect(key('watch-row-2'), findsOneWidget);
  expect(key('watch-row-1'), findsNothing);
  await press(menu);
  await hit(key('history-clear'));
  await check('history-clear-all', word('清空观看历史？'));
  await press(confirm);
  await check('history-cleared', word('还没有观看记录'));
  await press(link);
  await open(target);
  await check('history-journal-kept', word('1 小时 56 分钟'));
  await back();
  expect(word('还没有观看记录'), findsOneWidget);
}
