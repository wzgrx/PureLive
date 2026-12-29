import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart' show AstraIcons;
import 'package:purelive_astra_ui/studio64.dart';

Future<void> visitReceiver(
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
  final host = t.widget<SurfaceFrame64>(find.byType(SurfaceFrame64).first);
  final pad = host.spec.id == 'ui.remote.dpad';
  expect(areas, pad ? ['遥控页头', '方向与节目', '播放与音量'] : ['接收页头', '接收状态', '配对与设备']);
  Finder tip(String name) => find.byTooltip(name);
  Finder word(String name) => find.text(name, findRichText: true);
  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> hit(Finder f) async {
    await reveal(f);
    await press(f);
  }

  final tools = tip('编辑工具栏');
  await press(tools);
  await check('zones', word('区域布局'));
  for (final (i, name) in areas.indexed) {
    await hit(word('0${i + 1}  $name'));
    await check('region-${i + 1}', tip('返回区域'));
    await press(tip('返回区域'));
  }
  await press(word('取消'));

  // Verify a moved action is still functional, then undo the placement.
  final label = pad ? '弹幕' : '如何配对';
  final original = pad ? key('pad-' + label) : word(label);
  await reveal(original);
  await t.longPress(original.hitTestable().first);
  await ready();
  await check('control-hold', tip('返回区域'));
  await press(word('取消'));
  await reveal(original);
  final header = key('region-0');
  final drag = await t.startGesture(t.getCenter(original.hitTestable().first));
  await t.pump(const Duration(milliseconds: 519));
  await drag.moveTo(t.getTopLeft(header) + const Offset(62, 20));
  await t.pump();
  await drag.up();
  await ready();
  final moved = find.descendant(of: header, matching: tip(label));
  await check('control-move', moved.hitTestable());
  await press(moved);
  if (pad)
    expect(
      find.descendant(of: header, matching: find.byIcon(AstraIcons.danActive)),
      findsOneWidget,
    );
  final feedback = pad ? word('最近操作 · 弹幕') : key('receiver-steps');
  await reveal(feedback);
  await check('control-apply', feedback.hitTestable());
  await press(moved);
  await press(tools);
  await press(tip('撤销'));
  await press(word('完成'));
  await reveal(original);
  await check('control-undo', original.hitTestable());
  if (pad) {
    final center = t.getCenter(key('pad-确认'));
    expect(t.getCenter(key('pad-向上')).dy, lessThan(center.dy));
    expect(t.getCenter(key('pad-向下')).dy, greaterThan(center.dy));
    expect(t.getCenter(key('pad-向左')).dx, lessThan(center.dx));
    expect(t.getCenter(key('pad-向右')).dx, greaterThan(center.dx));
    for (final (i, cmd) in const [
      '向上',
      '向下',
      '向左',
      '向右',
      '确认',
      '返回',
      '首页',
      '刷新',
      '下一台',
      '暂停',
      '播放',
      '上一台',
      '全屏',
      '弹幕',
      '静音',
    ].indexed) {
      final target = key('pad-' + cmd);
      await hit(target);
      expect(word('最近操作 · ' + cmd), findsOneWidget);
      if (cmd == '下一台') expect(word('小北的厨房 · 正在播放'), findsOneWidget);
      if (cmd == '暂停') expect(word('小北的厨房 · 已暂停'), findsOneWidget);
      if (cmd == '播放') expect(word('小北的厨房 · 正在播放'), findsOneWidget);
      if (cmd == '上一台') expect(word('阿岚在路上 · 正在播放'), findsOneWidget);
      await check('pad-$i', target.hitTestable());
    }
    expect(find.byIcon(AstraIcons.danActive), findsOneWidget);
    expect(find.byIcon(AstraIcons.fullActive), findsOneWidget);
    await hit(key('pad-弹幕'));
    expect(find.byIcon(AstraIcons.danActive), findsNothing);
    expect(find.byIcon(AstraIcons.dan), findsOneWidget);
    final slider = key('pad-volume');
    expect(t.widget<Slider>(slider).value, 0);
    await hit(key('pad-静音'));
    expect(t.widget<Slider>(slider).value, 45);
    await reveal(slider);
    final box = t.getRect(slider);
    await t.tapAt(box.centerRight - Offset(box.width * .24, 0));
    await ready();
    final volume = t.widget<Slider>(slider).value;
    expect(volume, greaterThan(45));
    await check('pad-volume', word('${volume.round()}%'));
  } else {
    final power = key('receiver-power');
    bool enabled(String label) =>
        t.widget<ListTile>(find.byKey(ValueKey((host.spec.id, label)))).enabled;
    void stopped() {
      expect(word('尚未开启接收'), findsOneWidget);
      expect(word('82 64 10'), findsNothing);
      expect(enabled('复制配对码'), isFalse);
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, '复制配对码'),
          matching: find.byIcon(Icons.chevron_right_rounded),
        ),
        findsNothing,
      );
      expect(find.descendant(of: header, matching: tip('复制配对码')), findsNothing);
      expect(word('撤销配对'), findsNothing);
      expect(word('模拟设备配对'), findsNothing);
      expect(word('已配对设备 · 0'), findsOneWidget);
    }

    stopped();
    await hit(power);
    await check('receive-on', word('82 64 10'));
    expect(enabled('复制配对码'), isTrue);
    await press(tools);
    await hit(word('03  配对与设备'));
    await check('receive-controls', word('复制配对码').hitTestable());
    await press(word('取消'));
    await hit(word('复制配对码'));
    await check('receive-copy', word('已演示复制，未写入系统剪贴板'));
    await hit(word('模拟设备配对'));
    await check('receive-pair', word('已配对设备 · 1'));
    await hit(power);
    await check('receive-stop', word('停止接收遥控？'));
    await press(word('取消'));
    await check('receive-cancel', word('82 64 10'));
    await hit(power);
    await press(word('停止接收'));
    stopped();
    await check('receive-off', word('配对码已隐藏'));
    await hit(power);
    expect(word('已演示复制，未写入系统剪贴板'), findsNothing);
    expect(word('13 57 90'), findsOneWidget);
    await press(tools);
    await hit(word('03  配对与设备'));
    await hit(word('接收页头'));
    await press(word('完成'));
    final copy = find.descendant(of: header, matching: tip('复制配对码'));
    await press(copy);
    await check('receive-shortcut', word('已演示复制，未写入系统剪贴板'));

    await hit(word('模拟设备配对'));
    await hit(word('撤销配对'));
    await check('receive-revoke', word('确认撤销'));
    await press(word('取消'));
    expect(word('已配对设备 · 1'), findsOneWidget);
    await hit(word('撤销配对'));
    await press(word('确认撤销'));
    await check('receive-empty', word('暂无已配对设备'));
    expect(word('48 20 62'), findsOneWidget);
    expect(word('已演示复制，未写入系统剪贴板'), findsNothing);
    expect(word('已配对设备 · 0'), findsOneWidget);
    expect(word('撤销配对'), findsNothing);
    await hit(power);
    await press(word('停止接收'));
    stopped();
    await check('receive-inactive', word('配对码已隐藏'));
  }
  expect(commands, isEmpty);
  await press(tip('返回'));
  expect(commands.last, 'back');
}
