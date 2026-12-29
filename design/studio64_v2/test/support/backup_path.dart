import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> visitBackup(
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
  Future<void> focus(Finder target) async {
    await Scrollable.ensureVisible(t.element(target.first), alignment: .5);
    await ready();
  }

  Future<void> hit(Finder target) async {
    await focus(target);
    await press(target);
  }

  final screen = t.view.physicalSize;
  final compact = screen.width >= 684 && screen.height < 460;
  final create = compact ? tip('新建备份') : word('新建备份');
  final expected = ['备份与恢复', '保存与传输', '备份内容与记录'];
  expect(areas, expected);
  // Even a board opened below the fold must keep its tools and original scope.
  if (stage.startsWith('scroll')) {
    expect(word('WebDAV'), findsOneWidget);
    expect(word('观看历史'), findsOneWidget);
  }
  await press(tip('编辑工具栏'));
  await check('zones', word('区域布局'));
  for (final (i, title) in expected.indexed) {
    final row = word('0${i + 1}  $title');
    await reveal(row);
    await press(row);
    await check('region-${i + 1}', tip('返回区域'));
    expect(word('本区暂无可移动的操作。可从其他区域移入。'), findsNothing);
    await press(tip('返回区域'));
  }
  await press(word('取消'));
  await hit(word('关注与分组'));
  await hit(word('偏好与布局'));
  await hit(word('同步到电视'));
  expect(word('请至少选择一项备份内容').hitTestable(), findsOneWidget);
  await check('backup-none', word('请至少选择一项备份内容'));
  await hit(word('观看历史'));
  await hit(create);
  await check('backup-create', word('创建'));
  await press(word('取消'));
  expect(word('本机备份 · 1'), findsNothing);
  await hit(create);
  await press(word('创建'));
  await focus(word('本机备份 · 1'));
  await check('backup-new', word('本机备份 · 1'));
  await press(word('本机备份 · 1'));
  await check('backup-single', key('backup-part-观看历史'));
  expect(key('backup-part-关注与分组'), findsNothing);
  await press(tip('关闭'));
  await hit(tip('周末看播的操作'));
  await check('backup-menu', word('仅恢复关注'));
  // A label can be mounted yet clipped below a short popup's last row.
  final lastAction = word('删除备份');
  final grid = find.ancestor(of: lastAction, matching: find.byType(GridView));
  expect(t.getRect(grid).contains(t.getBottomLeft(lastAction)), isTrue);
  expect(lastAction.hitTestable(), findsOneWidget);
  await press(word('仅恢复关注'));
  await check('backup-follows', word('下一步 · 1 项'));
  await press(word('下一步 · 1 项'));
  await check('backup-confirm', word('确认恢复'));
  await press(word('取消'));
  expect(word('周末看播'), findsOneWidget);
  await hit(tip('本机备份 · 1的操作'));
  await check('backup-options', word('删除备份'));
  expect(word('仅恢复关注'), findsNothing);
  await press(word('删除备份'));
  await check('backup-delete', word('确认删除'));
  await press(word('取消'));
  expect(word('本机备份 · 1'), findsOneWidget);
  await hit(tip('本机备份 · 1的操作'));
  await press(word('删除备份'));
  await press(word('确认删除'));
  expect(word('本机备份 · 1'), findsNothing);
  await hit(key('backup-dir'));
  await check('backup-folder', word('备份目录'));
  await press(word('文档 / PureLive').last);
  await focus(word('此目录还没有备份'));
  await check('backup-empty', word('此目录还没有备份'));
  await hit(key('backup-dir'));
  await press(word('默认目录').last);
  expect(word('周末看播'), findsOneWidget);
  await hit(word('本地文件'));
  await check('backup-picker', word('选择本地文件'));
  await press(word('旧手机备份.json'));
  await check('backup-file', word('下一步 · 2 项'));
  await hit(key('backup-part-偏好与布局'));
  await hit(key('backup-part-关注与分组'));
  await check('backup-required', word('请选择恢复内容'));
  await hit(key('backup-part-关注与分组'));
  await press(word('下一步 · 1 项'));
  await press(word('恢复'));
  final note = word('已预览恢复「旧手机备份.json」 · 1 项');
  await focus(note);
  await check('backup-result', note);
  await hit(word('同步到电视'));
  await check('backup-tv', word('发送'));
  await press(word('发送'));
  await hit(word('设备同步'));
  expect(commands.last, 'route.RemoteSync');
  await focus(word('WebDAV'));
  await t.longPress(word('WebDAV').hitTestable().first);
  await ready();
  await check('backup-hold', tip('返回区域'));
  await press(word('取消'));
  await focus(word('WebDAV'));
  final header = key('region-0');
  final drag = await t.startGesture(
    t.getCenter(word('WebDAV').hitTestable().first),
  );
  await t.pump(const Duration(milliseconds: 519));
  await drag.moveTo(t.getTopLeft(header) + const Offset(66, 21));
  await t.pump();
  await drag.up();
  await ready();
  final moved = find.descendant(of: header, matching: tip('WebDAV'));
  await check('backup-move', moved);
  await press(moved);
  expect(commands.last, 'route.WebDavPage');
  await open('route.WebDavPage');
  await check('backup-webdav', word('WebDAV 云端存储'));
  await open(null);
  await hit(word('设备同步'));
  await open('route.RemoteSync');
  await check('backup-sync', word('选择同步内容，再连接另一台设备。'));
  await open(null);
  await press(tip('返回'));
  expect(commands.last, 'back');
}
