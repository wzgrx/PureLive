import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> visitDevice(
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

  final sync = areas.first == '同步页头', remote = areas.first == '遥控页头';
  expect(
    areas,
    sync
        ? ['同步页头', '设备连接', '内容与方向']
        : remote
        ? ['遥控页头', '设备连接', '播放与推送']
        : ['镜像页头', '设备连接', '画面与显示'],
  );
  Future<void> hitRow(String name) => hit(key('device-' + name));
  Future<void> child(String route, String step, Finder target) async {
    await open(route);
    await check(step, target);
    await press(tip('返回'));
    expect(commands.last, 'back');
    await open(null);
  }

  final tools = tip('编辑工具栏');
  await press(tools);
  await check('zones', word('区域布局'));
  for (final (i, name) in areas.indexed) {
    final option = word('0${i + 1}  $name');
    await reveal(option);
    await press(option);
    await check('region-${i + 1}', tip('返回区域'));
    await press(tip('返回区域'));
  }
  await press(word('取消'));
  if (stage.startsWith('scroll')) {
    await t.drag(key('device-combined'), const Offset(0, 490));
    await ready();
    await check('device-earlier', word('配对码连接').hitTestable());
  }
  if (stage == 'connected') {
    await hit(word('断开连接'));
    await check('device-disconnect', word('配对码连接'));
  }
  await hitRow('find');
  await check('device-discover', word('选择接收设备'));
  if (!sync) {
    await hit(word(remote ? '扫码或输入地址' : '屏幕共享设置'));
    if (remote) {
      await child('ui.remote.sender', 'device-sender', word('扫码连接'));
    } else {
      await child('ui.remote.screen', 'device-sharing', word('共享提示'));
    }
    await hitRow('find');
  }
  await press(word('取消'));
  if (sync) {
    await hitRow('manual');
    await child('ui.remote.manual', 'device-manual', word('核对设备'));
  } else if (remote) {
    await hitRow('receiver');
    await child('ui.remote.receiver', 'device-receiver', word('开启接收'));
  }
  await hitRow('pair');
  await check('device-code', word('配对'));
  await press(word('配对'));
  await focus(word('断开连接'));
  await check('device-connected', word('断开连接').hitTestable());
  if (sync) {
    await hit(word('关注与分组'));
    await hit(word('偏好与布局'));
    await hitRow('send');
    await focus(word('请至少选择一项同步内容'));
    await check('device-none', word('请至少选择一项同步内容').hitTestable());
    await hit(word('观看历史'));
    await hitRow('send');
    await check('device-send', word('核对同步内容'));
    await press(word('取消'));
    await hitRow('receive');
    await check('device-receive', word('接收'));
    await press(word('接收'));
    await focus(word('已预览从客厅电视接收'));
    await check('device-preview', word('已预览从客厅电视接收').hitTestable());
  } else if (remote) {
    await hitRow('rooms');
    await check('device-rooms', key('device-room-1'));
    await press(key('device-room-1'));
    await focus(word('小北的厨房'));
    await check('device-switched', word('小北的厨房').hitTestable());
    await hit(find.byIcon(Icons.pause_circle_filled_rounded));
    await check('device-paused', word('已暂停'));
    await hitRow('pad');
    await child('ui.remote.dpad', 'device-pad', word('小北的厨房 · 已暂停'));
    await hitRow('link');
    await child('ui.remote.push', 'device-push', word('推送并播放'));
    await hitRow('mirror');
    await child('route.ScreenMirror', 'device-mirror', word('适应屏幕'));
    expect(word('小北的厨房'), findsOneWidget);
  } else {
    await hit(word('适应屏幕'));
    await hit(word('显示连接状态'));
    await check('device-cover', word('显示连接状态'));
    await hit(word('适应屏幕'));
    await hit(word('显示连接状态'));
    await check('device-contain', word('适应屏幕'));
    await hit(tip('全屏预览'));
    await check('mirror-full', tip('退出全屏'));
    await press(tip('退出全屏'));
    await check('mirror-back', tip('全屏预览'));
    await hit(tip('全屏预览'));
    await press(word('停止镜像'));
    await focus(word('配对码连接'));
    await check('mirror-stop', word('配对码连接').hitTestable());
  }
  final title = sync
      ? '观看历史'
      : remote
      ? '推送直播链接'
      : '显示连接状态';
  await focus(word(title));
  await t.longPress(word(title).hitTestable().first);
  await ready();
  await check('device-hold', tip('返回区域'));
  await press(word('取消'));
  await focus(word(title));
  final head = key('region-0');
  final drag = await t.startGesture(
    t.getCenter(word(title).hitTestable().first),
  );
  await t.pump(const Duration(milliseconds: 519));
  await drag.moveTo(t.getTopLeft(head) + const Offset(59, 20));
  await t.pump();
  await drag.up();
  await ready();
  final moved = find.descendant(of: head, matching: tip(title));
  await check('device-move', moved.hitTestable());
  await press(tools);
  await press(tip('撤销'));
  await press(word('完成'));
  await focus(word(title));
  await check('device-undo', word(title).hitTestable());
}
