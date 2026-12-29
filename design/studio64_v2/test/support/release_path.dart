import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> visitRelease(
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
  Finder word(String value) => find.text(value, findRichText: true);
  Finder tip(String value) => find.byTooltip(value);
  Future<void> tap(Finder item) async {
    await reveal(item);
    await press(item);
  }

  Future<void> enter(Finder item, String id) async {
    await tap(item);
    expect(commands.last, id);
    await open(id);
  }

  Future<void> back() async {
    await press(tip('返回'));
    expect(commands.last, 'back');
    await open(null);
  }

  final history = areas.first == '历史页头';
  final expected = history
      ? ['历史页头', '版本列表', '内容与文件']
      : ['更新页头', '版本与偏好', '检查与获取'];
  expect(areas, expected);
  final tools = tip('编辑工具栏');
  await press(tools);
  await check('zones', word('区域布局'));
  for (final (i, area) in expected.indexed) {
    await tap(word('0' + (i + 1).toString() + '  ' + area));
    await check('region-' + (i + 1).toString(), tip('返回区域'));
    await press(tip('返回区域'));
  }
  await tap(word('更多布局设置'));
  await check('release-advanced', word('自定义布局'));
  await press(word('取消'));

  final link = key(history ? 'release:check' : 'release:history');
  if (history) {
    final first = key('archive-entry-0');
    final second = key('archive-entry-1');
    final last = key('archive-entry-3');
    final summary = find.textContaining('修复快速切换平台', findRichText: true);
    expect(summary, findsOneWidget);
    await tap(first);
    expect(summary, findsNothing);
    await check('archive-collapse', first);
    Future<void> verifyFiles(
      String version,
      int build, {
      bool capture = false,
    }) async {
      await tap(key('release:detailFiles'));
      expect(word('v$version · 构建 $build'), findsOneWidget);
      final list = key('archive-file-list');
      if (capture) await check('archive-files', list);
      final scrollable = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      final state = t.state<ScrollableState>(scrollable);
      final files = <String>{};
      for (int page = 0; page < 30; page++) {
        final labels = t.widgetList<Text>(
          find.descendant(of: list, matching: find.byType(Text)),
        );
        for (final label in labels) {
          final text = label.data ?? '';
          if (text.startsWith('PureLive-$version-$build-')) files.add(text);
        }
        if (state.position.extentAfter < 1) break;
        final height = state.position.viewportDimension;
        await t.timedDrag(
          scrollable,
          Offset(0, -height * .64),
          const Duration(milliseconds: 440),
        );
        await ready();
      }
      expect(files, hasLength(10));
      await press(tip('关闭'));
    }

    await tap(first);
    await check('archive-expand', summary);
    await verifyFiles('5.8.0', 5152);
    await tap(key('archive-entry-2'));
    await verifyFiles('5.7.3', 5149);
    await tap(last);
    await verifyFiles('5.7.2', 5148);
    await tap(key('release:order'));
    expect(t.getTopLeft(last).dy, lessThan(t.getTopLeft(first).dy));
    await check('archive-order', last);
    await tap(second);
    final info = word('v5.7.4 · 更新内容');
    expect(summary, findsNothing);
    await check('archive-select', info);
    await verifyFiles('5.7.4', 5150, capture: true);
    await enter(link, 'route.VersionPage');
    await check('archive-check', word('PureLive Studio'));
    await back();
    await reveal(info);
    await check('archive-return', info);
    expect(t.getTopLeft(last).dy, lessThan(t.getTopLeft(first).dy));
  } else {
    final toggle = find.descendant(
      of: key('release:auto'),
      matching: find.byType(Switch),
    );
    bool enabled() => t.widget<Switch>(toggle).value;
    expect(enabled(), isTrue);
    await tap(toggle);
    expect(enabled(), isFalse);
    await check('update-auto', toggle);
    await enter(link, 'route.VersionHistory');
    await check('update-history', word('历史版本 · 离线摘录'));
    await back();
    expect(enabled(), isFalse);
    await check('update-return', toggle);
    if (stage == 'error') {
      expect(key('release:detailPackage'), findsNothing);
      await tap(key('release:detailRetry'));
      await check('update-retry', key('release:detailPackage'));
      expect(key('release:detailRetry'), findsNothing);
    }
    final format = key('release-format');
    final before = t.widget<Text>(format).data!;
    await tap(key('release:detailPackage'));
    final choices = find.descendant(
      of: key('release-package-list'),
      matching: find.byWidgetPredicate(
        (w) =>
            w is ListTile &&
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('release-option-'),
      ),
    );
    final optionCount = choices.evaluate().length;
    expect(
      optionCount,
      before == 'x64 · tar.gz'
          ? 1
          : before == 'arm64-v8a · APK'
          ? 3
          : 2,
    );
    for (int i = optionCount - 1; i >= 0; i--) {
      final choice = choices.at(i);
      await tap(choice);
      expect(
        find.descendant(
          of: choice,
          matching: find.byIcon(Icons.radio_button_checked),
        ),
        findsOneWidget,
      );
    }
    if (optionCount > 1) await tap(choices.at(1));
    await check('update-package', key('release-package-list'));
    await tap(key('release-source'));
    await check('update-source', key('release-source-details'));
    expect(word('GitHub Releases'), findsOneWidget);
    await press(tip('返回'));
    expect(key('release-package-list'), findsOneWidget);
    await press(tip('关闭'));
    final after = t.widget<Text>(format).data!;
    if (before != 'x64 · tar.gz') expect(after, isNot(before));
    await tap(key('release:detailGuide'));
    await check('update-guide', key('release-guide-body'));
    expect(find.textContaining(after, findRichText: true), findsWidgets);
    expect(key('release-source-details'), findsNothing);
    await press(tip('关闭'));
  }

  // Move the same independently editable shortcut that triggered the child page.
  await reveal(link);
  await t.longPress(link);
  await ready();
  await check('release-hold', tip('返回区域'));
  await press(word('取消'));
  await reveal(link);
  final head = key('region-0');
  final move = await t.startGesture(t.getCenter(link));
  await t.pump(const Duration(milliseconds: 510));
  await move.moveTo(t.getCenter(head));
  await t.pump();
  await move.up();
  await ready();
  final moved = find.descendant(
    of: head,
    matching: tip(history ? '检查更新' : '版本历史'),
  );
  await check('release-drag', moved);
  final count = commands.length;
  await press(moved);
  expect(commands.length, greaterThan(count));
  expect(commands.last, history ? 'route.VersionPage' : 'route.VersionHistory');
  await press(tools);
  await press(tip('撤销'));
  await press(word('完成'));
  await reveal(link);
  await check('release-undo', link.hitTestable());
}
