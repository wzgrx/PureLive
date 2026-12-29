import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> visitSettings(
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
  final width = t.view.physicalSize.width;
  final split = width >= 790 && t.view.physicalSize.height >= 500;
  final expected = ['设置页头', '常用设置', '设置分组', if (split) '主导航'];
  const names = [
    'appearance',
    'navigation',
    'playback',
    'danmaku',
    'recording',
    'accounts',
    'platforms',
    'iptv',
    'backupSync',
    'remoteCast',
    'general',
    'about',
  ];
  const titles = [
    '外观与主题',
    '导航与布局',
    '播放与解码',
    '弹幕与屏蔽',
    '录制设置',
    '平台账号',
    '平台与刷新',
    'IPTV 直播源',
    '备份与同步',
    '遥控与投屏',
    '通用与网络',
    '关于与更新',
  ];
  final directory = find.byKey(const PageStorageKey('settings-overview'));
  Future<void> clear() async {
    if (tip('清空搜索').hitTestable().evaluate().isNotEmpty)
      await press(tip('清空搜索'));
  }

  Future<void> categoryVisible(int i) async {
    final item = key('settings-category-' + names[i]);
    if (item.evaluate().isEmpty) {
      final list = find
          .descendant(of: directory, matching: find.byType(Scrollable))
          .first;
      final pos = t.state<ScrollableState>(list).position;
      pos.jumpTo(pos.minScrollExtent);
      await ready();
      await t.scrollUntilVisible(item, 120, scrollable: list, maxScrolls: 20);
    }
    await t.ensureVisible(item);
    await ready();
    expect(item.hitTestable(), findsOneWidget);
  }

  void expectCategory(int i) {
    final entry = key('settings-category-' + names[i]);
    expect(entry.hitTestable(), findsOneWidget);
    if (split) {
      expect(t.widget<ListTile>(entry).selected, isTrue, reason: titles[i]);
    }
  }

  Future<void> child(String route, String step, Finder marker) async {
    expect(commands.last, route);
    await open(route);
    await check(step, marker);
    await press(tip('返回'));
    expect(commands.last, 'back');
    await open(null);
    await clear();
  }

  expect(areas, expected);
  await press(tip('编辑工具栏'));
  await check('zones', word('区域布局'));
  for (final (i, title) in expected.indexed) {
    final row = word('0${i + 1}  $title');
    await reveal(row);
    await press(row);
    await check('region-${i + 1}', tip('返回区域'));
    if (i == 2) {
      if (split) {
        final active = switch (stage) {
          'results' => '弹幕与屏蔽',
          'scroll1' => '平台账号',
          _ => '外观与主题',
        };
        expect(
          find.descendant(of: key('area-panel-2'), matching: word(active)),
          findsOneWidget,
        );
      }
      final switchItem = key('area-switch-item');
      final lookup = key('area-filter-2');
      await reveal(switchItem);
      await press(switchItem);
      await check('settings-picker', lookup);
      final target = stage == 'results' ? '显示弹幕' : '弹幕与屏蔽';
      await t.enterText(lookup, target);
      await ready();
      final chip = find.widgetWithText(ChoiceChip, target);
      await reveal(chip);
      await check('settings-filter', chip);
      await press(chip);
      expect(lookup, findsNothing);
      await check(
        'settings-selected',
        find.descendant(of: key('area-panel-2'), matching: word(target)),
      );
      await reveal(tip('锁定此项'));
      await press(tip('锁定此项'));
      await check('settings-locked', tip('解锁此项'));
      await press(tip('解锁此项'));
      expect(tip('锁定此项'), findsOneWidget);
    }
    await press(tip('返回区域'));
  }
  await reveal(word('更多布局设置'));
  await press(word('更多布局设置'));
  await ready();
  await check('settings-advanced', word('自定义布局'));
  await press(word('取消'));
  await clear();
  final field = find.byType(TextField).first;
  await press(tip('查找设置'));
  await t.enterText(field, 'zzzz-empty-setting');
  await ready();
  await check('settings-empty', word('没有匹配的设置'));
  await press(word('查看全部设置'));
  await t.enterText(field, '弹幕');
  await ready();
  final item = key('settings-option-setting.danmaku_show');
  await check('settings-results', item);
  if (split) {
    final toggle = find.descendant(of: item, matching: find.byType(Switch));
    expect(t.widget<Switch>(toggle).value, isTrue);
    await press(item);
    await check('settings-toggle', toggle);
    expect(t.widget<Switch>(toggle).value, isFalse);
    await press(item);
    await clear();
  } else {
    await t.ensureVisible(item);
    await ready();
    await press(item);
    await child('setting.danmaku_show', 'settings-toggle', word('显示弹幕'));
  }
  await check('settings-back', directory);
  await categoryVisible(0);
  final appearance = key('settings-category-appearance');
  await t.longPress(appearance);
  await ready();
  await check('settings-hold', tip('返回区域'));
  await press(word('取消'));
  final header = key('region-0');
  final drag = await t.startGesture(t.getCenter(appearance));
  await t.pump(const Duration(milliseconds: 510));
  await drag.moveTo(t.getCenter(header));
  await t.pump();
  await drag.up();
  await ready();
  final moved = find.descendant(of: header, matching: tip('外观与主题'));
  await check('settings-drag', moved);
  await press(moved);
  if (split) {
    await check('settings-moved', key('settings-option-setting.theme_mode'));
  } else {
    expect(commands.last, 'category.appearance');
  }
  await press(tip('编辑工具栏'));
  await press(tip('撤销'));
  await press(word('完成'));
  await check('settings-undo', appearance);
  for (final (i, id) in names.indexed) {
    await categoryVisible(i);
    await press(key('settings-category-' + id));
    if (split) {
      if (i == 5) {
        expect(word('未配置'), findsNWidgets(5));
        await check('settings-platform', word('哔哩哔哩'));
        // Visit only the local Studio previews. Never submit login actions.
        const previews = {
          '哔哩哔哩': 'BiliBiliQRLogin',
          '斗鱼': 'DouyuAccountCookie',
          '虎牙': 'HuyaCookie',
          '抖音': 'DouyinCookie',
          '快手': 'KuaishouCookie',
          '平台账号管理': 'SettingsAccount',
        };
        for (final preview in previews.entries) {
          await press(word(preview.key));
          await child(
            'route.' + preview.value,
            'settings-account-' + preview.value,
            word(preview.value == 'SettingsAccount' ? '登录状态' : preview.key),
          );
          expectCategory(i);
          expect(word(preview.key).hitTestable(), findsOneWidget);
        }
      }
      await press(tip('打开完整分类'));
    }
    await child('category.' + id, 'settings-category-$i', word(titles[i]));
    expectCategory(i);
  }
}
