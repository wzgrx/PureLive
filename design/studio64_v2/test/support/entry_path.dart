import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

Future<void> visitEntry(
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
  final frame = find.byType(SurfaceFrame64).first;
  Future<void> go(Finder f, String dest, String label) async {
    await hit(f);
    await open(dest);
    expect(t.widget<SurfaceFrame64>(frame).spec.id, dest);
    await check(label, frame);
    await open(null);
  }

  Future<void> editor(String label) async {
    final tools = tip('编辑工具栏');
    if (tools.evaluate().isNotEmpty) {
      await press(tools);
      await check('zones', word('区域布局'));
      for (final (i, title) in areas.indexed) {
        final row = word('0${i + 1}  ' + title);
        await reveal(row);
        if (spec.id == 'route.Toolbox' && i == 2) {
          expect(
            find.descendant(of: key('area-row-2'), matching: word('固定')),
            findsOneWidget,
          );
          continue;
        }
        await press(row);
        await check('region-${i + 1}', tip('返回区域'));
        await press(tip('返回区域'));
      }
      await press(word('取消'));
    }
    final f = word(label);
    await show(f);
    await t.longPress(f.hitTestable().first);
    await ready();
    await check('entry-hold', tip('返回区域'));
    await press(tip('返回区域'));
    await press(word('取消'));
  }

  Future<void> move(String label, String route) async {
    final row = word(label), header = key('region-0');
    await show(row);
    final drag = await t.startGesture(t.getCenter(row.hitTestable().first));
    await t.pump(const Duration(milliseconds: 510));
    await drag.moveTo(t.getTopLeft(header) + const Offset(76, 21));
    await t.pump();
    await drag.up();
    await ready();
    final moved = find.descendant(of: header, matching: tip(label));
    await check('entry-drag', moved.hitTestable());
    await press(moved);
    expect(commands.last, route);
    await open(route);
    await check('entry-drag-target', frame);
  }

  if (spec.id == 'route.SettingsAccount') {
    await editor('哔哩哔哩');
    await hit(word('海外'));
    await check('entry-overseas', key('site-row:twitch'));
    expect(key('site-row:douyu'), findsNothing);
    await hit(word('国内'));
    await check('entry-local', key('site-row:douyu'));
    expect(key('site-row:twitch'), findsNothing);
    await hit(word('全部'));
    await show(key('site-row:soop'));
    await check('entry-last', key('site-row:soop').hitTestable());
    expect(key('site-row:cc'), findsNothing);
    for (final name in ['xiaohongshu']) {
      await hit(key('site-row:' + name));
      await check('entry-info-' + name, word('尚未配置账号'));
      await hit(word('返回平台列表'));
    }
    for (final pair in const {
      'bilibili': 'BiliBiliQRLogin',
      'huya': 'HuyaCookie',
      'douyu': 'DouyuAccountCookie',
      'douyin': 'DouyinCookie',
      'yy': 'YyCookie',
      'kuaishou': 'KuaishouCookie',
      'soop': 'Soop',
      'twitch': 'TwitchCookie',
    }.entries) {
      await go(
        key('site-row:' + pair.key),
        'route.' + pair.value,
        'entry-site-' + pair.key,
      );
    }
    await move('哔哩哔哩', 'route.BiliBiliQRLogin');
    return;
  }
  if (spec.id == 'route.Toolbox') {
    await editor('批量关注');
    await hit(word('支持的直链 · 5 个平台'));
    await check(
      'entry-platforms',
      find.textContaining('未联网解析短链', findRichText: true),
    );
    await hit(word('填入示例'));
    await check('entry-example', word('房间号 · 12345'));
    await go(word('预览直播间'), 'route.LivePlay', 'entry-room');
    await t.enterText(find.byType(TextField), '不匹配的链接');
    await ready();
    await hit(word('预览直播间'));
    await check(
      'entry-bad-link',
      find.textContaining('未识别房间', findRichText: true),
    );
    await hit(word('清空'));
    for (final pair in const {
      '批量关注': 'FollowBatch',
      '热门视频': 'VideoCatalog',
      '直播回放': 'ReplayArchives',
      '斗鱼回看与视频': 'DouyuVod',
    }.entries) {
      await go(word(pair.key), 'route.' + pair.value, 'entry-' + pair.value);
    }
    await move('批量关注', 'route.FollowBatch');
    return;
  }
  final qr = spec.id == 'route.BiliBiliQRLogin';
  final web = spec.id == 'route.BiliBiliWebLogin';
  if (spec.stage == 'error') {
    await hit(word(qr ? '刷新示例' : '重试'));
    await check(
      'entry-retry',
      word(
        qr
            ? '等待扫码'
            : web
            ? '等待网页授权'
            : '尚未配置',
      ),
    );
  }
  await hit(word('预览确认步骤'));
  await check('entry-confirm', word('继续'));
  await hit(word('取消'));
  expect(word('已预览确认步骤'), findsNothing);
  await show(word('预览确认步骤'));
  await check('entry-cancel', word('预览确认步骤').hitTestable());
  await hit(word('预览确认步骤'));
  await hit(word('继续'));
  await show(word('已预览确认步骤'));
  await check('entry-seen', word('已预览确认步骤'));
  await hit(word('重新预览'));
  if (spec.id == 'route.DouyuAccountCookie') {
    final info = find.textContaining('本演示不执行续期', findRichText: true);
    if (info.evaluate().isEmpty) await hit(word('续期说明'));
    await show(info);
    await check('entry-renewal', info);
    await hit(word('续期说明'));
    expect(info, findsNothing);
  }
  if (qr || web)
    await go(
      word(qr ? '切换到网页登录' : '切换到扫码登录'),
      qr ? 'route.BiliBiliWebLogin' : 'route.BiliBiliQRLogin',
      'entry-swap',
    );
  await go(word('平台账号管理'), 'route.SettingsAccount', 'entry-accounts');
}
