import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> visitRecord(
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
  Finder word(String s) => find.text(s, findRichText: true);
  Finder tip(String s) => find.byTooltip(s);
  Finder key(String s) => find.byKey(ValueKey(s));
  Finder bucket(int id) => key('record-filter-$id');
  Finder task(int id) => key('record-action-$id');
  Future<void> focus(Finder f, {bool atStart = false}) async {
    if (f.hitTestable().evaluate().isNotEmpty) return;
    if (f.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        f,
        atStart ? -140 : 140,
        scrollable: find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first,
        maxScrolls: 14,
      );
    }
    await Scrollable.ensureVisible(t.element(f.first), alignment: .5);
    await ready();
  }

  Future<void> hit(Finder f) async {
    await focus(f);
    await press(f);
  }

  Future<void> top() async {
    // Scroll boards must keep their real off-screen management controls.
    if (word('存储位置').evaluate().isEmpty) {
      await t.scrollUntilVisible(
        word('存储位置'),
        -148,
        scrollable: find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first,
        maxScrolls: 14,
      );
      await ready();
    }
    await focus(word('存储位置'));
  }

  Future<void> active() async {
    await top();
    if (stage == 'files') await hit(word('录制任务'));
  }

  Future<void> child(String route, String label, Finder verified) async {
    expect(commands.last, route);
    await open(route);
    await check(label, verified);
    await open(null);
  }

  void counts({int active = 1, int idle = 1}) {
    final n = [12, active, 4, 4, 2, idle];
    expect(n.skip(1).reduce((a, b) => a + b), n.first);
    for (final (i, value) in n.indexed) {
      expect(
        find.descendant(of: bucket(i), matching: word('$value')),
        findsOneWidget,
      );
    }
  }

  final expected = ['录制页头', '管理与筛选', '录制清单', '主导航'];
  expect(areas, expected);
  await press(tip('编辑工具栏'));
  await check('zones', word('区域布局'));
  for (final (i, title) in expected.indexed) {
    final row = word('0${i + 1}  $title');
    await reveal(row);
    await press(row);
    await check('region-${i + 1}', i == 2 ? word('任务封面') : tip('返回区域'));
    if (i == 2) {
      await hit(word('隐藏'));
      await hit(word('显示'));
    }
    await press(tip('返回区域'));
  }
  await press(word('取消'));
  await top();
  await hit(word('存储位置'));
  await child('ui.record.directory', 'rec-storage', word('录制目录'));
  await top();
  await hit(word('录制设置'));
  await child('route.RecordSettings', 'rec-settings', word('录制设置'));
  await active();
  if (stage == 'empty') {
    await hit(word('预览录制面板'));
    await child('ui.record.panel', 'rec-panel', word('停止录制'));
    await hit(word('已保存文件'));
    await focus(word('暂无本地录像'));
    await check('rec-files-empty', word('查看存储位置'));
    await hit(word('查看存储位置'));
    expect(commands.last, 'ui.record.directory');
    return;
  }
  // A landscape scroll scene can have the filter panel in view, while
  // the right-hand list has already moved well beyond its polling header.
  await focus(key('record-polling'), atStart: true);
  await press(key('record-polling'));
  await check('rec-polling', word('开播检测已开启'));
  await hit(key('record-polling'));
  await focus(bucket(1));
  counts();
  for (final (id, label) in [
    '全部 12',
    '录制 1',
    '等待 4',
    '异常 4',
    '已保存 2',
    '闲置 1',
  ].indexed) {
    await focus(bucket(id));
    await t.longPress(bucket(id));
    await ready();
    final selected = find.descendant(
      of: key('area-panel-1'),
      matching: word(label),
    );
    expect(selected, findsWidgets);
    if (id == 3) await check('rec-hold', selected);
    await press(word('取消'));
  }
  await press(bucket(1));
  await focus(task(0));
  await check('rec-active', tip('暂停录制'));
  await press(task(0));
  await focus(word('查看已暂停任务'));
  await check('rec-pause', word('录制已暂停'));
  expect(tip('暂停录制'), findsNothing);
  counts(active: 0, idle: 2);
  await press(word('查看已暂停任务'));
  await focus(task(0));
  await check('rec-idle', tip('继续录制'));
  await press(task(0));
  await focus(bucket(5));
  counts();
  await check('rec-resume', tip('开始录制'));
  await hit(task(6));
  await focus(word('查看全部任务'));
  await check('rec-no-idle', word('暂无闲置任务'));
  counts(active: 2, idle: 0);
  await press(word('查看全部任务'));
  await focus(bucket(2));
  final filterTarget = key('region-0');
  final moveFilter = await t.startGesture(t.getCenter(bucket(2)));
  await t.pump(const Duration(milliseconds: 518));
  await moveFilter.moveTo(t.getTopLeft(filterTarget) + const Offset(73, 18));
  await t.pump();
  await moveFilter.up();
  await ready();
  final relocated = find.descendant(of: filterTarget, matching: tip('等待 4'));
  await check('rec-filter-move', relocated);
  expect(bucket(2), findsNothing);
  await press(relocated);
  await focus(task(1));
  await check('rec-waiting', tip('任务操作'));
  await hit(key('record-start-4'));
  await check(
    'rec-manual',
    find.descendant(of: filterTarget, matching: tip('等待 3')),
  );
  expect(task(4), findsNothing);
  await hit(task(1));
  await child('ui.record.task', 'rec-task', word('小北的厨房 · 录制任务'));
  await active();
  await hit(bucket(3));
  await focus(task(2));
  await check('rec-failed', tip('查看原因'));
  await hit(key('record-retry-5'));
  await focus(bucket(3));
  await check('rec-retry', find.descendant(of: bucket(3), matching: word('3')));
  expect(task(5), findsNothing);
  await hit(task(2));
  await child('ui.record.reason', 'rec-reason', word('录制失败原因'));
  await active();
  await hit(bucket(4));
  await focus(task(3));
  await check(
    'rec-saved',
    find.descendant(of: key('record-row-3'), matching: word('已保存')),
  );
  await press(task(3));
  await child('ui.record.player', 'rec-player', word('今天开着小蓝去旅行.mp4'));
  await active();
  await focus(word('已保存文件'));
  final header = key('region-0');
  final drag = await t.startGesture(t.getCenter(word('已保存文件')));
  await t.pump(const Duration(milliseconds: 515));
  await drag.moveTo(t.getTopLeft(header) + const Offset(79, 17));
  await t.pump();
  await drag.up();
  await ready();
  final moved = find.descendant(of: header, matching: tip('已保存文件'));
  await check('rec-move', moved);
  await press(moved);
  await focus(task(3));
  await check('rec-files', tip('播放录像'));
  await hit(key('record-again-3'));
  await check('rec-again', word('开始录制'));
  await press(word('开始录制'));
  await check('rec-retained', task(3));
  expect(tip('播放录像'), findsWidgets);
  await hit(task(3));
  await child('ui.record.player', 'rec-previous', word('今天开着小蓝去旅行.mp4'));

  // The retained file still opens its own player. Its "查看任务" shortcut
  // navigates to the ongoing job, where pausing must not save a new clip.
  await hit(key('record-again-3'));
  await hit(key('record-row-3'));
  await open('ui.record.task');
  await check('rec-running-task', word('停止并保存'));
  expect(word('日落放映社 · 录制任务'), findsOneWidget);
  await hit(word('打开录制目录'));
  await child('ui.record.directory', 'rec-task-dir', word('录制目录'));
  await hit(task(3));
  await hit(bucket(5));
  await focus(task(3));
  await check('rec-holding', tip('继续录制'));
  expect(find.descendant(of: bucket(4), matching: word('1')), findsOneWidget);

  await hit(key('record-row-3'));
  await open('ui.record.task');
  await hit(word('停止并保存'));
  await check('rec-confirm-stop', word('确认保存'));
  final beforeCancel = commands.length;
  await press(word('取消'));
  expect(commands, hasLength(beforeCancel));
  await check('rec-cancel-stop', word('停止并保存'));
  await press(word('停止并保存'));
  await press(word('确认保存'));
  expect(commands.last, 'back');
  await open(null);
  await focus(task(3));
  await check(
    'rec-stopped',
    find.descendant(of: key('record-row-3'), matching: tip('播放录像')),
  );
  expect(find.descendant(of: bucket(4), matching: word('2')), findsOneWidget);

  Finder playing(String s) =>
      find.descendant(of: key('record-clip-title'), matching: word(s));
  await hit(task(3));
  await open('ui.record.player');
  await check('rec-new-clip', playing('今天开着小蓝去旅行 (2).mp4'));
  await press(tip('下一段'));
  await check('rec-old-clip', playing('今天开着小蓝去旅行.mp4'));
  if (t.view.physicalSize.height / t.view.devicePixelRatio >= 420) {
    final row = find.byKey(
      const ValueKey(('ui.record.player', '今天开着小蓝去旅行.mp4')),
    );
    final list = find.ancestor(of: row, matching: find.byType(ListView)).first;
    final bounds = t.getRect(list);
    final item = t.getRect(row);
    expect(item.top, greaterThanOrEqualTo(bounds.top - 0.5));
    expect(item.bottom, lessThanOrEqualTo(bounds.bottom + 0.5));
    expect(
      find.descendant(of: row, matching: word('正在播放')).hitTestable(),
      findsOneWidget,
    );
  }
}
