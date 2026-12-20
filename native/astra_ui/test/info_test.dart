import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

const archive = [
  ReleaseEntry(
    version: '5.8.0',
    build: 5152,
    date: '2026-12-03',
    notes: '修复平台封面和切换体验。',
    files: [(name: 'PureLive-5.8.0-5152-desktop-package.zip', size: '48 MB')],
  ),
  ReleaseEntry(
    version: '5.7.4',
    build: 5150,
    date: '2026-12-01',
    notes: '上一个版本的说明。',
  ),
  ReleaseEntry(version: '1.1.3', date: '2022-10-11', notes: '早期记录。'),
];
Future<List<String>> showPanel(
  WidgetTester t, {
  String view = 'archive',
  bool dark = false,
  Size size = const Size(393, 852),
  String stage = 'main',
  bool failed = false,
  double scale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final events = <String>[];
  final panel = view == 'product'
      ? ProductInfoPanel(
          name: '纯粹直播',
          buildLabel: 'PureLive · Astra 6.3',
          logo: const Icon(Icons.live_tv),
          automatic: true,
          preview: true,
          onAutomatic: (v) => events.add('auto $v'),
          onAction: (v) => events.add(v.name),
          onBack: () => events.add('back'),
          projectHost: 'github.com/wzgrx/PureLive',
          revealProject: stage == 'scroll1',
        )
      : ReleaseIndexPanel(
          entries: archive,
          offline: true,
          failed: failed,
          onBack: () => events.add('back'),
          onRefresh: () => events.add('refresh'),
          onSource: (e) => events.add('source ' + e.version),
          onFile: (e, i) => events.add('file ' + e.version + ' $i'),
        );
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(body: SafeArea(child: panel)),
    ),
  );
  await t.pumpAndSettle();
  return events;
}

void main() {
  final rows = jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  for (final b in rows.where(
    (v) => ['product', 'archive'].contains(v['view']),
  )) {
    testWidgets(b['key'] as String, (t) async {
      final size = Size(
        (b['width'] as num).toDouble(),
        (b['height'] as num).toDouble(),
      );
      final view = b['view'] as String, stage = b['stage'] as String;
      await showPanel(t, size: size, view: view, stage: stage, dark: b['dark']);
      expect(t.takeException(), isNull);
      if (view == 'product') {
        expect(find.text('设计预览'), findsOneWidget);
        expect(find.text('复制版本信息'), findsOneWidget);
        final location = t.getRect(
          find.text(stage == 'scroll1' ? '项目声明' : '版本历史'),
        );
        expect(location.bottom, lessThan(size.height));
        expect(location.top, greaterThanOrEqualTo(10));
      } else {
        expect(find.text('存档最新'), findsOneWidget);
        expect(find.text('当前'), findsNothing);
        expect(
          find.text('修复平台封面和切换体验。'),
          size.width >= 840 && size.height >= 450
              ? findsOneWidget
              : findsNothing,
        );
        expect(
          t
              .getRect(find.byType(TextField))
              .overlaps(t.getRect(find.byTooltip('刷新历史'))),
          isFalse,
        );
        expect(find.textContaining('构建 null'), findsNothing);
      }
    });
  }
  testWidgets('Narrow archive opens detail and keeps query on return', (
    t,
  ) async {
    await showPanel(t, size: const Size(320, 680));
    await t.enterText(find.byType(TextField), 'v5.7.4');
    await t.pumpAndSettle();
    expect(find.text('1 条'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('release-5.7.4-5150')));
    await t.pumpAndSettle();
    expect(find.text('上一个版本的说明。'), findsOneWidget);
    await t.tap(find.byTooltip('返回列表'));
    await t.pumpAndSettle();
    expect(find.text('1 条'), findsOneWidget);
  });
  testWidgets(
    'Desktop replaces details on search and never shows a stale release after a miss',
    (t) async {
      final log = await showPanel(t, size: const Size(1176, 768), failed: true);
      await t.tap(find.text('重试'));
      await t.pumpAndSettle();
      expect(log, ['refresh']);
      await t.enterText(find.byType(TextField), '5150');
      await t.pumpAndSettle();
      expect(find.text('上一个版本的说明。'), findsOneWidget);
      await t.enterText(find.byType(TextField), '未知关键词');
      await t.pumpAndSettle();
      expect(find.text('上一个版本的说明。'), findsNothing);
      expect(find.text('没有匹配的版本'), findsOneWidget);
      await t.tap(find.byTooltip('清除搜索'));
      await t.pumpAndSettle();
      await t.tap(find.text('下载文件'));
      await t.pumpAndSettle();
      await t.tap(find.text('PureLive-5.8.0-5152-desktop-package.zip'));
      expect(log.last, 'file 5.8.0 0');
    },
  );
  testWidgets(
    'About sends separate actions for update preference and package history',
    (t) async {
      final log = await showPanel(t, view: 'product');
      await t.tap(find.text('自动检查更新'));
      await t.tap(find.text('版本历史'));
      await t.tap(find.text('复制版本信息'));
      expect(log, ['auto false', 'history', 'copyBuild']);
    },
  );
  testWidgets('Enlarged text switches archive to a single list', (t) async {
    await showPanel(t, size: const Size(900, 660), scale: 1.75);
    expect(find.text('更新说明'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
