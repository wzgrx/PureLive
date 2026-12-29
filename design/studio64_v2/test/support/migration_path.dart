import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

Future<void> visitMigration(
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
  Future<void> show(Finder target) async {
    await Scrollable.ensureVisible(t.element(target.first), alignment: .5);
    await ready();
  }

  Future<void> hit(Finder target) async {
    await show(target);
    await press(target);
  }

  final spec = t.widget<SurfaceFrame64>(find.byType(SurfaceFrame64).first).spec;
  final batch = spec.id == 'route.FollowBatch';
  expect(
    areas,
    batch ? ['批量关注', '输入与识别', '关注预览'] : ['资料页头', '数据迁移', '说明与平台账号'],
  );
  final tools = tip('编辑工具栏');
  if (spec.protected) {
    expect(tools, findsNothing);
    await check('migration-fixed', word('旧版云账号服务已停用'));
  } else {
    await press(tools);
    await check('zones', word('区域布局'));
    for (final (i, name) in areas.indexed) {
      final entry = word('0${i + 1}  $name');
      await reveal(entry);
      await press(entry);
      await check('region-${i + 1}', tip('返回区域'));
      await press(tip('返回区域'));
    }
    await press(word('取消'));
    final label = batch ? '填入示例' : '本地备份';
    final row = word(label), header = key('region-0');
    await show(row);
    await t.longPress(row.hitTestable().first);
    await ready();
    await check('migration-hold', tip('返回区域'));
    await press(word('取消'));
    final drag = await t.startGesture(t.getCenter(row.hitTestable().first));
    await t.pump(const Duration(milliseconds: 510));
    await drag.moveTo(t.getTopLeft(header) + const Offset(76, 21));
    await t.pump();
    await drag.up();
    await ready();
    final moved = find.descendant(of: header, matching: tip(label));
    await check('migration-move', moved.hitTestable());
    await press(moved);
    if (batch) {
      await check('batch-example', word('已选 3 / 3'));
    } else {
      expect(commands.last, 'route.Backup');
    }
    await press(tools);
    await press(tip('撤销'));
    await press(word('完成'));
    await show(row);
    await check('migration-undo', row.hitTestable());
    if (batch) {
      final first = key('batch-room-0/12345');
      final entry = word('03  关注预览');
      await press(tools);
      await reveal(entry);
      await press(entry);
      for (final value in ['隐藏', '紧凑', '左侧']) {
        final option = word(value);
        await hit(option);
      }
      await check('batch-layout', word('左侧').hitTestable());
      await press(word('完成'));
      await show(first);
      final result = t.widget<CheckboxListTile>(first);
      expect(result.secondary, isNull);
      expect(result.controlAffinity, ListTileControlAffinity.leading);
      expect(result.dense, isTrue);
      await check('batch-left', first.hitTestable());
      await press(tools);
      await reveal(entry);
      await press(entry);
      await hit(word('恢复清单默认'));
      await press(word('完成'));
      expect(t.widget<CheckboxListTile>(first).secondary, isNotNull);
      await show(first);
      await check('batch-restored', first.hitTestable());
    }
  }
  if (!batch) {
    for (final (name, id, label) in [
      ('平台账号', 'SettingsAccount', '平台账号'),
      ('本地备份', 'Backup', '本机备份'),
      ('设备同步', 'RemoteSync', '局域网设备同步'),
      ('WebDAV', 'WebDavPage', 'WebDAV 云端存储'),
    ]) {
      await hit(word(name));
      await open('route.' + id);
      await check('migration-' + id, word(label));
      await press(tip('返回'));
      expect(commands.last, 'back');
      await open(null);
    }
    await check('migration-return', word('旧版云账号服务已停用'));
    return;
  }

  await hit(key('batch-clear'));
  final input = key('batch-input');
  await show(input);
  await t.enterText(input, '13579');
  await ready();
  await hit(key('batch-platform'));
  await check('batch-sites', word('虎牙'));
  await hit(word('斗鱼'));
  await check('batch-room', word('已选 1 / 1'));
  await hit(key('batch-advanced'));
  final prefix = key('batch-prefix');
  await show(prefix);
  await t.enterText(prefix, 'https://www.huya.com/foo/');
  await ready();
  await show(prefix);
  await check('batch-bad-prefix', word('请填写直播平台根地址'));
  expect(word('已选 1 / 1'), findsNothing);
  await t.enterText(prefix, 'https://www.huya.com/');
  await ready();
  await check('batch-prefix', word('已选 1 / 1'));
  await hit(tip('清除前缀'));
  await hit(key('batch-advanced'));
  await hit(word('从文件导入'));
  await check('batch-source', word('载入示例'));
  await press(word('取消'));
  await check('batch-kept', word('已选 1 / 1'));
  await hit(word('从文件导入'));
  await press(word('载入示例'));
  await show(word('重复 1 条 · 未识别 1 条'));
  await check('batch-skipped', word('重复 1 条 · 未识别 1 条').hitTestable());
  await hit(word('反选'));
  await check('batch-none', word('已选 0 / 3'));
  await hit(word('全选'));
  await hit(word('房间号 · 6789'));
  await check('batch-subset', word('已选 2 / 3'));
  await press(word('确认关注 · 2'));
  await check('batch-confirm', word('确认批量关注'));
  await press(word('确认'));
  await check('batch-done', word('已预览 2 个房间'));
}
