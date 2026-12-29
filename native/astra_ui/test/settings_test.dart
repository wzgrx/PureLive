import 'dart:io';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

List read(String name) =>
    jsonDecode(File('test/$name.json').readAsStringSync()) as List;
final catalog = read('options_catalog');
bool applies(String name, String device) {
  final ios = device.startsWith('ios') || device == 'ipad';
  final win = device == 'windows' || device == 'miniwin';
  final desktop = win || device == 'mac' || device == 'linux';
  final android = !ios && !desktop;
  return switch (name) {
    '通用' => true,
    'Android' => android,
    '除 iOS 外' => !ios,
    '桌面端' => desktop,
    'Android 或 iOS' => !desktop,
    'Windows 或 Linux' => win || device == 'linux',
    'Windows' => win,
    '电视模式' => false,
    'macOS' => device == 'mac',
    'Android、Windows 或支持高刷新率的 iOS 设备' => android || win || ios,
    _ => throw StateError('Unknown availability $name'),
  };
}

const hints = {
  'category.navigation': '首页底栏、平板侧栏、多画面入口',
  'category.appearance': '主题、语言、字号、卡片与加载动画',
  'category.playback': '清晰度、画面比例、小窗与回看',
  'category.danmaku': '弹幕外观、关键字和屏蔽规则',
  'category.platforms': '平台顺序、首选直播平台与刷新间隔',
  'category.recording': '清晰度、保存目录与空间限制',
  'category.accounts': '平台登录与授权管理',
  'category.general': '启动方式、代理、日志与缓存',
  'category.iptv': '频道列表、节目单与更新间隔',
  'category.remoteCast': '连接设备、跨屏播放',
  'category.backupSync': '导入、导出、WebDAV',
  'category.about': '版本记录、许可与开源项目',
};
const icons = [
  Icons.palette_outlined,
  Icons.menu,
  Icons.movie_outlined,
  Icons.chat_bubble_outline,
  Icons.fiber_manual_record_outlined,
  Icons.account_box_outlined,
  Icons.apps,
  Icons.tv,
  Icons.storage,
  Icons.cast,
  Icons.settings_outlined,
  Icons.info_outline,
];
List<SettingsEntry> entries(String profile) {
  final result = <SettingsEntry>[];
  for (final x in catalog) {
    if (!applies(x['availability'] as String, profile)) continue;
    final key = x['id'] as String;
    final index = catalog
        .where((e) => (e['id'] as String).startsWith('category.'))
        .toList()
        .indexOf(x);
    result.add(
      SettingsEntry(
        key,
        x['title'] as String,
        x['section'] as String,
        hint:
            hints[key] ?? (x['appearance'] == true ? '' : x['hint'] as String),
        appearance: x['appearance'] == true,
        icon: index < 0 ? Icons.tune : icons[index],
      ),
    );
  }
  return result;
}

Future<List<String>> open(
  WidgetTester t, {
  String profile = 'android',
  Size size = const Size(393, 852),
  String stage = 'main',
  bool dark = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final log = <String>[];
  final panel = AstraSettingsPanel(
    entries: entries(profile),
    query: stage == 'results' ? '弹幕' : '',
    accountLabel: '未登录',
    toggles: const {
      'setting.pure_black': false,
      'setting.liquid_glass': true,
      'setting.dynamic_color': true,
      'setting.page_scroll_top': true,
    },
    numbers: const {
      'setting.text_scale': 100,
      'setting.cross_spacing': 8,
      'setting.main_spacing': 8,
    },
    values: const {
      'setting.ui_mode': '自动',
      'setting.app_font': '系统默认',
      'setting.language': '简体中文',
      'setting.theme_color': '海蓝',
    },
    position: stage.startsWith('scroll')
        ? (stage == 'scroll1' && profile == 'land' ? 0.5 : 1)
        : 0,
    onOpen: log.add,
    onBack: () => log.add('back'),
    onToggle: (id, v) => log.add('$id-$v'),
    onNumber: (id, v) => log.add('$id-$v'),
    onTheme: (theme) => log.add(theme.name),
  );
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      home: size.width >= 900
          ? AstraHomeShell(index: 6, onSelect: (_) {}, body: (_, _) => panel)
          : Scaffold(body: SafeArea(child: panel)),
    ),
  );
  await t.pumpAndSettle();
  return log;
}

Finder entry(String key) => find.byKey(ValueKey('entry-' + key));
void main() {
  for (final b in read('boards').where((v) => v['view'] == 'options')) {
    testWidgets(b['key'] as String, (t) async {
      final profile = b['platform'] as String, stage = b['stage'] as String;
      final size = Size(
        (b['width'] as num).toDouble(),
        (b['height'] as num).toDouble(),
      );
      await open(
        t,
        profile: profile,
        size: size,
        stage: stage,
        dark: b['dark'] == true,
      );
      expect(t.takeException(), isNull);
      expect(find.byTooltip('返回'), findsOneWidget);
      final rect = t.getRect(find.byType(TextField));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThan(135));
      expect(rect.overlaps(t.getRect(find.byTooltip('返回'))), isFalse);
      if (stage == 'results') {
        expect(entry('setting.danmaku_show'), findsOneWidget);
        expect(
          t.getRect(entry('setting.danmaku_show')).bottom,
          lessThan(size.height),
        );
        expect(
          entry('setting.background_pause_danmaku'),
          applies('Android', profile) ? findsOneWidget : findsNothing,
        );
        expect(find.text('弹幕帧率跟随界面刷新率'), findsNWidgets(2));
      } else if (size.width >= 900) {
        expect(find.text('主题模式'), findsOneWidget);
        expect(find.byType(ChoiceChip), findsNWidgets(3));
        expect(
          find.text('动态取色'),
          profile == 'ipad' ? findsNothing : findsOneWidget,
        );
        if (stage == 'scroll1')
          expect(
            t.getRect(entry('setting.main_spacing')).bottom,
            lessThanOrEqualTo(size.height),
          );
      } else {
        expect(find.text('关于与更新'), findsOneWidget);
        if (stage.startsWith('scroll') &&
            (profile != 'land' || stage == 'scroll2')) {
          expect(
            t.getRect(entry('category.about')).bottom,
            lessThanOrEqualTo(size.height),
          );
        }
      }
    });
  }
  testWidgets(
    'Narrow page returns to the original list offset after searching',
    (t) async {
      final log = await open(
        t,
        profile: 'narrow',
        size: const Size(320, 680),
        stage: 'scroll1',
      );
      final before = t.getRect(entry('category.about'));
      await t.enterText(find.byType(TextField), '弹幕');
      await t.pumpAndSettle();
      final small = entry('setting.pip_auto_fps');
      await t.ensureVisible(small);
      await t.pumpAndSettle();
      await t.tap(small);
      expect(log, ['setting.pip_auto_fps']);
      await t.tap(find.byTooltip('返回'));
      await t.pumpAndSettle();
      expect(t.getRect(entry('category.about')), before);
      expect(log.length, 1);
      await t.tap(find.byTooltip('返回'));
      expect(log.last, 'back');
    },
  );
  testWidgets('Quality synonym plus no-result edit', (t) async {
    await open(t);
    await t.enterText(find.byType(TextField), '画质');
    await t.pumpAndSettle();
    expect(find.text('默认录制清晰度'), findsOneWidget);
    await t.enterText(find.byType(TextField), '并不存在的词');
    await t.pumpAndSettle();
    await t.tap(find.text('修改搜索词'));
    await t.pump();
    expect(
      t
          .widget<TextField>(find.byType(TextField))
          .controller!
          .selection
          .isCollapsed,
      isFalse,
    );
  });
  testWidgets('Theme and switch commands report different setting changes', (
    t,
  ) async {
    final log = await open(t, profile: 'pad', size: const Size(1024, 768));
    await t.tap(find.text('深色'));
    await t.pumpAndSettle();
    await t.tap(find.text('纯黑背景'));
    await t.pumpAndSettle();
    expect(log, ['dark', 'setting.pure_black-true']);
  });
}
