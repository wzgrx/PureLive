import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> visitAbout(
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
  Finder key(String value) => find.byKey(ValueKey(value));
  Finder tip(String title) => find.byTooltip(title);
  Finder word(String text) => find.text(text, findRichText: true);
  final tools = tip('编辑工具栏');
  final version = key('about-version');
  final auto = key('about:updateAuto');
  final history = key('about:updateHistory');
  final project = key('about:projectHome');
  final license = key('about:projectLicenses');
  final notice = key('about:projectNotice');
  final toggle = find.descendant(of: auto, matching: find.byType(Switch));
  bool checked() => t.widget<Switch>(toggle).value;
  Future<void> showAboutGroup(Finder item, {bool project = false}) async {
    if (stage != 'scroll1' || item.evaluate().isNotEmpty) return;
    // The previous sliver lives before the project anchor. Flutter excludes
    // its offstage subtree from ordinary finders until we scroll back.
    final list = find
        .descendant(of: key('about-scroll'), matching: find.byType(Scrollable))
        .first;
    await t.scrollUntilVisible(
      item,
      project ? 100 : -100,
      scrollable: list,
      maxScrolls: 12,
    );
    await ready();
  }

  Future<void> tap(Finder item) async {
    if (item == version || item == history || item == toggle) {
      await showAboutGroup(item);
    }
    if (item == project || item == license || item == notice) {
      await showAboutGroup(item, project: true);
    }
    await reveal(item);
    await press(item);
  }

  Future<void> enter(String id, Finder item) async {
    await tap(item);
    expect(commands.last, id);
    await open(id);
  }

  Future<void> back() async {
    await press(tip('返回'));
    expect(commands.last, 'back');
    await open(null);
    await showAboutGroup(toggle);
    expect(checked(), isFalse);
  }

  const expected = ['关于页头', '版本与更新', '项目信息'];
  expect(areas, expected);
  if (stage == 'scroll1') {
    expect(project.hitTestable(), findsOneWidget);
    expect(version.hitTestable(), findsNothing);
  }
  await press(tools);
  await check('zones', word('区域布局'));
  for (final (i, area) in expected.indexed) {
    await tap(word('0${i + 1}  $area'));
    await check('region-${i + 1}', tip('返回区域'));
    await press(tip('返回区域'));
  }
  await tap(word('更多布局设置'));
  await check('about-advanced', word('自定义布局'));
  await press(word('取消'));
  final messenger = t.binding.defaultBinaryMessenger;
  String? clipboard;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      clipboard = call.arguments['text'] as String;
    }
    return null;
  });
  try {
    await tap(version);
    expect(clipboard, startsWith('PureLive Studio 6.4 · 设计预览'));
    expect(clipboard, contains('v6.1.1+6102'));
    await check('about-version', word('6.4 · 已复制'));
    expect(checked(), isTrue);
    await tap(toggle);
    expect(checked(), isFalse);
    await check('about-auto', toggle);
    await enter('route.VersionPage', key('about:updateCheck'));
    final releaseAuto=find.descendant(of:key('release:auto'),matching:find.byType(Switch));
    expect(t.widget<Switch>(releaseAuto).value,isFalse);
    await check('about-check', word('PureLive Studio'));
    await tap(releaseAuto);
    expect(t.widget<Switch>(releaseAuto).value,isTrue);
    await press(tip('返回'));
    expect(commands.last,'back');
    await open(null);
    await showAboutGroup(toggle);
    expect(checked(),isTrue);
    await tap(toggle);
    await enter('route.VersionPage',key('about:updateCheck'));
    expect(t.widget<Switch>(releaseAuto).value,isFalse);
    await back();
    await enter('route.VersionHistory', history);
    await check('about-history', word('历史版本 · 离线摘录'));
    final summary = find.textContaining('修复快速切换平台', findRichText: true);
    expect(summary, findsOneWidget);
    await tap(word('PureLive 5.8.0'));
    expect(summary, findsNothing);
    await check('about-history-collapse', word('PureLive 5.8.0'));
    await back();
    await tap(toggle);
    expect(checked(), isTrue);
    await tap(project);
    await check('about-project', key('about-copy-url'));
    await tap(key('about-copy-url'));
    expect(clipboard, 'https://github.com/wzgrx/PureLive');
    await check('about-copy', word('项目地址已复制'));
    await press(tip('关闭'));
  } finally {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  }
  await tap(license);
  await check('about-license', key('about-license-list'));
  await tap(word('Studio 字体'));
  final body = key('about-license-text');
  final licenseText = t.widgetList<SelectableText>(
    find.descendant(of: body, matching: find.byType(SelectableText)),
  );
  expect(
    licenseText.any(
      (line) => line.data?.contains('SIL OPEN FONT LICENSE') == true,
    ),
    isTrue,
  );
  await check('about-license-detail', body);
  await press(tip('返回'));
  expect(key('about-license-list'), findsOneWidget);
  await press(tip('关闭'));
  await tap(notice);
  await check('about-notice', word('本地数据'));
  await press(tip('关闭'));
  await showAboutGroup(history);
  await reveal(history);
  await t.longPress(history);
  await ready();
  await check('about-hold', tip('返回区域'));
  await press(word('取消'));
  final head = key('region-0');
  final gesture = await t.startGesture(t.getCenter(history));
  await t.pump(const Duration(milliseconds: 510));
  await gesture.moveTo(t.getCenter(head));
  await t.pump();
  await gesture.up();
  await ready();
  final moved = find.descendant(of: head, matching: tip('版本历史'));
  await check('about-drag', moved);
  await press(moved);
  expect(commands.last, 'route.VersionHistory');
  await press(tools);
  await press(tip('撤销'));
  await press(word('完成'));
  await showAboutGroup(history);
  await reveal(history);
  await check('about-undo', history.hitTestable());
}
