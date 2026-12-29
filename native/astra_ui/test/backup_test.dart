import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

const examples = [
  BackupRecord('a', '周末看播', '11 月 27 日 · 268 KB'),
  BackupRecord('b', '我的关注', '11 月 26 日 · 32 KB', followingOnly: true),
  BackupRecord('c', '出发前备份', '11 月 24 日 · 246 KB'),
  BackupRecord('d', '旧手机关注', '11 月 22 日 · 29 KB', followingOnly: true),
];
Future<List<String>> displayBackup(
  WidgetTester t, {
  Size size = const Size(393, 852),
  bool dark = false,
  String profile = 'android',
  String stage = 'main',
  List<BackupRecord>? files = examples,
  bool failed = false,
  Completer<void>? wait,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final events = <String>[];
  final desk = ['windows', 'mac', 'linux', 'miniwin'].contains(profile);
  final hasRail = size.width >= 900;
  final two = [
    'windows',
    'mac',
    'padmini',
    'ipad',
    'iosland',
  ].contains(profile);
  final panel = BackupPanel(
    files: files,
    readFailed: failed,
    allowScan: !desk,
    canReveal: desk,
    twoColumns: two,
    initialPage: stage.startsWith('scroll') ? int.parse(stage.substring(6)) : 0,
    onBack: () => events.add('back'),
    onCommand: (command, entry) async {
      events.add(command.name + ' ' + (entry?.id ?? ''));
      if (wait != null) await wait.future;
    },
    side: hasRail
        ? SizedBox(
            width: 215,
            child: ListView(
              children: [
                const BackButton(),
                for (final title in [
                  '外观与主题',
                  '播放与解码',
                  '平台账号',
                  '备份与同步',
                  '通用与网络',
                ])
                  ListTile(title: Text(title), selected: title == '备份与同步'),
              ],
            ),
          )
        : null,
  );
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      home: hasRail
          ? AstraHomeShell(index: 6, onSelect: (_) {}, body: (_, _) => panel)
          : Scaffold(body: SafeArea(child: panel)),
    ),
  );
  if (files == null)
    await t.pump();
  else
    await t.pumpAndSettle();
  return events;
}

void main() {
  final all = jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  for (final b in all.where((x) => x['view'] == 'backup')) {
    testWidgets(b['key'] as String, (t) async {
      final stage = b['stage'] as String, p = b['platform'] as String;
      final size = Size(
        (b['width'] as num).toDouble(),
        (b['height'] as num).toDouble(),
      );
      await displayBackup(
        t,
        size: size,
        profile: p,
        dark: b['dark'] == true,
        stage: stage,
      );
      expect(t.takeException(), isNull);
      for (final name in [
        'WebDAV',
        '设备同步',
        '同步到电视',
        '创建备份',
        '恢复备份',
        '仅导出关注',
        '仅导入关注',
        '备份目录',
        '目录中的备份',
      ]) {
        expect(find.text(name), findsOneWidget);
      }
      expect(find.byType(Switch), findsNothing);
      final desktop = ['windows', 'mac', 'miniwin', 'linux'].contains(p);
      expect(find.text('打开所在文件夹'), desktop ? findsOneWidget : findsNothing);
      expect(find.text(desktop ? '输入电视上的同步地址' : '扫描电视上的二维码'), findsOneWidget);
      expect(t.getRect(find.byTooltip('刷新本地列表')).top, greaterThanOrEqualTo(0));
      final first = t.getRect(find.byKey(const ValueKey('backup-a')));
      expect(first.overlaps(t.getRect(find.byTooltip('周末看播的更多操作'))), isFalse);
      if (stage.startsWith('scroll') && (p != 'land' || stage == 'scroll2')) {
        expect(t.getRect(find.text('旧手机关注')).bottom, lessThan(size.height));
      }
    });
  }
  testWidgets(
    'Follow-only files never offer full restore and deletion needs confirmation',
    (t) async {
      final log = await displayBackup(t);
      final more = find.byTooltip('我的关注的更多操作');
      await t.ensureVisible(more);
      await t.pumpAndSettle();
      await t.tap(more);
      await t.pumpAndSettle();
      expect(find.text('预览完整备份'), findsNothing);
      await t.tap(find.text('删除备份'));
      await t.pumpAndSettle();
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(log, isEmpty);
      await t.tap(more);
      await t.pumpAndSettle();
      await t.tap(find.text('删除备份'));
      await t.pumpAndSettle();
      await t.tap(find.text('确认删除'));
      await t.pumpAndSettle();
      expect(log, ['delete b']);
    },
  );
  testWidgets('Recovery requests preview with the correct file and scope', (
    t,
  ) async {
    final log = await displayBackup(t);
    for (final id in ['a', 'b']) {
      final f = find.byKey(ValueKey('backup-' + id));
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }
    expect(log, ['restore a', 'importFollowing b']);
  });
  testWidgets('Ignore duplicate commands while a backup is pending', (t) async {
    final pending = Completer<void>();
    final log = await displayBackup(t, wait: pending);
    await t.tap(find.text('创建备份'));
    await t.pump();
    await t.tap(find.text('设备同步'));
    await t.pump();
    expect(log, ['create ']);
    pending.complete();
    await t.pumpAndSettle();
    await t.tap(find.text('同步到电视'));
    await t.pumpAndSettle();
    expect(log.last, 'scanTv ');
  });
  testWidgets('No files, loading and read error are distinct', (t) async {
    await displayBackup(t, files: null);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await displayBackup(t, files: const []);
    expect(find.text('此目录还没有备份'), findsOneWidget);
    final log = await displayBackup(t, files: const [], failed: true);
    final retry = find.text('读取失败，重试');
    await t.ensureVisible(retry);
    await t.pumpAndSettle();
    await t.tap(retry);
    await t.pumpAndSettle();
    expect(log, ['refresh ']);
  });
}
