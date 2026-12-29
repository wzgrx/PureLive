import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

Future<void> visitModeration(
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
  final spec = t.widget<SurfaceFrame64>(find.byType(SurfaceFrame64).first).spec;
  final id = spec.id;
  final shield = id == 'route.SettingsDanmuShield';
  final platforms = id == 'route.SettingsHotAreas';
  Finder key(String value) => find.byKey(ValueKey(value));
  Finder tip(String label) => find.byTooltip(label);
  Finder word(String label) => find.text(label, findRichText: true);
  Future<void> tap(Finder target) async {
    await reveal(target);
    await press(target);
  }

  Future<void> see(String name, Finder target) async {
    await reveal(target);
    await check(name, target.hitTestable());
  }

  expect(
    areas,
    platforms
        ? ['平台顺序', '显示工具', '平台列表']
        : shield
        ? ['过滤列表', '规则工具', '屏蔽内容']
        : ['弹幕预览', '样式工具', '显示与过滤'],
  );
  if (stage.startsWith('scroll')) {
    final marker = platforms
        ? key(
            'site-switch-${stage == 'scroll2'
                ? 'twitch'
                : spec.height < 460
                ? 'douyin'
                : 'cc'}',
          )
        : shield
        ? word('尚未屏蔽用户')
        : stage == 'scroll2'
        ? word('显示礼物消息')
        : word('显示范围');
    expect(marker.hitTestable(), findsOneWidget, reason: spec.key);
    expect(
      Scrollable.of(t.element(marker)).position.pixels,
      greaterThan(0),
      reason: '${spec.key} should reveal a distinct scroll position',
    );
  }

  await press(tip('编辑工具栏'));
  await check('zones', word('区域布局'));
  expect(key('area-row-3'), findsNothing);
  for (final (i, area) in areas.indexed) {
    await tap(word('0${i + 1}  $area'));
    await check('region-${i + 1}', tip('返回区域'));
    await press(tip('返回区域'));
  }
  await tap(word('更多布局设置'));
  await check('advanced', word('自定义布局'));
  await press(word('取消'));

  final label = platforms
      ? '恢复默认'
      : shield
      ? '添加关键词'
      : '播放滚动示例';
  final original = platforms ? key('site-restore') : tip(label);
  final header = key('region-0');
  final scroller = find
      .descendant(
        of: key('moderation-body'),
        matching: find.byType(Scrollable),
      )
      .first;
  if (platforms && stage.startsWith('scroll')) {
    // Offscreen sliver headers are absent from the finder tree. Scroll
    // back to the real toolbar before testing its long-press affordance.
    await t.scrollUntilVisible(
      original,
      -110,
      scrollable: scroller,
      maxScrolls: 12,
    );
    await ready();
  }
  await reveal(original);
  await t.longPress(original.hitTestable().first);
  await ready();
  await check('moderation-hold', tip('返回区域'));
  await press(word('取消'));
  await reveal(original);
  final drag = await t.startGesture(t.getCenter(original.hitTestable().first));
  await t.pump(const Duration(milliseconds: 510));
  await drag.moveTo(t.getTopLeft(header) + const Offset(76, 21));
  await t.pump();
  await drag.up();
  await ready();
  final moved = find.descendant(of: header, matching: tip(label));
  await check('moderation-move', moved.hitTestable());
  await press(moved);
  if (platforms) {
    await check('moved-reset', word('恢复平台默认设置？'));
    await press(word('取消'));
  } else if (shield) {
    await see('moved-add', word('请输入关键词'));
  } else {
    expect(key('chat-play-1'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    await ready();
  }
  await press(tip('编辑工具栏'));
  await press(tip('撤销'));
  await press(word('完成'));
  await see('moderation-undo', original);

  if (platforms) {
    Future<void> top() async {
      final pos = t.state<ScrollableState>(scroller).position;
      pos.jumpTo(pos.minScrollExtent);
      await ready();
    }

    await top();
    final bili = key('site-drag-bilibili');
    final douyu = key('site-drag-douyu');
    expect(t.getCenter(bili).dy, lessThan(t.getCenter(douyu).dy));
    final delta = t.getCenter(douyu).dy - t.getCenter(bili).dy;
    final origin = t.getCenter(bili.hitTestable());
    final pointer = await t.startGesture(origin);
    // Let the handle win the scroll gesture, then cross the neighbouring
    // row's centre with the actual drag proxy laid out.
    for (final part in [.4, .55, .75, .92]) {
      await pointer.moveTo(origin + Offset(0, delta * part));
      await t.pump(const Duration(milliseconds: 90));
    }
    await t.pump(const Duration(milliseconds: 300));
    await pointer.up();
    await ready();
    await top();
    expect(t.getCenter(bili).dy, greaterThan(t.getCenter(douyu).dy));
    await check('platform-order', douyu.hitTestable());
    await tap(key('site-switch-douyu'));
    expect(word('已显示 · 8'), findsOneWidget);
    expect(douyu, findsNothing);
    await check('platform-hidden', word('已显示 · 8'));
    await tap(key('site-hidden-toggle'));
    expect(tip('展开已隐藏的平台'), findsOneWidget);
    await tap(key('site-hidden-toggle'));
    await t.scrollUntilVisible(
      key('site-switch-douyu'),
      120,
      scrollable: scroller,
      maxScrolls: 20,
    );
    await ready();
    await see('platform-unhide', key('site-switch-douyu'));
    await tap(key('site-switch-douyu'));
    await see('platform-shown', douyu);
    await top();
    await tap(key('site-restore'));
    await check('platform-reset', word('恢复平台默认设置？'));
    await press(word('取消'));
    expect(word('恢复平台默认设置？'), findsNothing);
    await tap(key('site-restore'));
    await press(find.widgetWithText(FilledButton, '恢复默认'));
    await top();
    expect(t.getCenter(bili).dy, lessThan(t.getCenter(douyu).dy));
    await check('platform-restored', word('已显示 · 9'));
  } else if (shield) {
    final users = key('moderation-users');
    if (stage == 'main') await tap(word('已屏蔽用户'));
    await see('users-empty', word('尚未屏蔽用户'));
    await tap(word('已屏蔽用户'));
    expect(word('尚未屏蔽用户'), findsNothing);
    expect(users, findsOneWidget);
    await tap(word('合并相似弹幕'));
    await check('shield-switch', word('合并相似弹幕').hitTestable());
    await tap(word('合并相似弹幕'));
    final field = key('moderation-input');
    await reveal(field);
    Future<void> add(String text) async {
      await t.enterText(field, text);
      await ready();
      await press(tip('添加关键词'));
    }

    await add('   ');
    await check('keyword-empty', word('请输入关键词'));
    await add('Studio');
    await see('keyword-added', key('keyword:Studio'));
    await reveal(field);
    await add('STUDIO');
    await check('keyword-duplicate', word('关键词已存在'));
    await tap(tip('移除「Studio」'));
    expect(key('keyword:Studio'), findsNothing);
    await see('keyword-removed', key('moderation-undo'));
    await tap(key('moderation-undo'));
    await see('keyword-restored', key('keyword:Studio'));
  } else {
    for (final (i, size) in [20, 14, 16].indexed) {
      await tap(key('chat-preset-${[2, 3, 1][i]}'));
      expect(t.widget<Text>(key('chat-preview-text')).style!.fontSize, size);
      await check('preset-$i', key('chat-preview-text'));
    }
    await tap(word('显示弹幕'));
    await see('preview-muted', word('弹幕已关闭'));
    await tap(word('显示弹幕'));
    final play = tip('播放滚动示例');
    expect(play, findsOneWidget);
    await tap(play);
    await check('preview-play', key('chat-play-1'));
    await t.pump(const Duration(seconds: 6));
    await ready();
    for (final name in ['字号', '不透明度', '显示范围', '滚动速度']) {
      final slider = key('chat-slider:$name');
      await reveal(slider);
      final before = t.widget<Slider>(slider).value;
      final rect = t.getRect(slider);
      await t.tapAt(Offset(rect.left + rect.width * .71, rect.center.dy));
      await ready();
      final updated = t.widget<Slider>(slider);
      expect(updated.value, isNot(before), reason: name);
      expect(updated.label, isNull);
      final unit = switch (name) {
        '字号' => ' px',
        '滚动速度' => ' px/s',
        _ => '%',
      };
      final value = '${updated.value.round()}$unit';
      expect(updated.semanticFormatterCallback!(updated.value), '$name $value');
      expect(word(value), findsWidgets);
    }
    await see('custom', word('样式 · 自定义'));
    for (final name in ['显示主播徽章', '显示礼物消息', '显示本地弹幕', '合并相似弹幕']) {
      await tap(word(name));
    }
    expect(key('chat-badge'), findsNothing);
    expect(word('海风  送出星光 × 5'), findsNothing);
    expect(word('仅自己可见  期待下一站'), findsNothing);
    await see('chat-sample', word('消息预览'));
    await tap(word('粗体弹幕'));
    await tap(word('文字描边'));
    final style = t.widget<Text>(key('chat-preview-text')).style!;
    expect(style.shadows, isNull);
    expect(style.fontWeight, FontWeight.w400);
    await see('chat-advanced', word('文字描边'));
    await tap(word('屏蔽管理'));
    await open('route.SettingsDanmuShield');
    await check('chat-shield', key('moderation-input'));
    await press(tip('返回'));
    expect(commands.last, 'back');
    await open(null);
  }
  await press(tip('返回'));
  expect(commands.last, 'back');
}
