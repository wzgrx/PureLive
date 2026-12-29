import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

const views = ['importList', 'myData', 'oldSignIn', 'oldAccount'];
Future<List<String>> mount(
  WidgetTester t, {
  String view = 'importList',
  Size size = const Size(393, 852),
  bool dark = false,
  bool tail = false,
  double scale = 1,
  Future<bool> Function(Set<String>)? write,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final log = <String>[];
  final page = view == 'importList'
      ? FollowImportPanel(
          source: '我的关注.json',
          showTail: tail,
          entries: [
            for (int i = 0; i < 12; i++)
              FollowCandidate(
                key: 'line-$i',
                room: FollowRoom(
                  id: 'r$i',
                  title: '房间',
                  host: '主播$i',
                  platform: '示例${i % 4}',
                  lane: FollowLane.live,
                ),
                number: (32001 + i).toString(),
                selected: true,
                status: switch (i) {
                  2 => FollowCandidateStatus.existing,
                  4 => FollowCandidateStatus.duplicate,
                  6 => FollowCandidateStatus.unknown,
                  10 => FollowCandidateStatus.failed,
                  _ => FollowCandidateStatus.ready,
                },
              ),
          ],
          onBack: () => log.add('back'),
          onEdit: () => log.add('edit'),
          onResolve: (item) => log.add(item.key),
          onCommit:
              write ??
              (ids) async {
                log.add(ids.join(','));
                return true;
              },
        )
      : LegacyAccountPanel(
          origin: switch (view) {
            'myData' => AccountBookmark.mine,
            'oldSignIn' => AccountBookmark.signIn,
            _ => AccountBookmark.manage,
          },
          onOpen: (dest) => log.add(dest.name),
          onBack: () => log.add('back'),
        );
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(body: SafeArea(child: page)),
    ),
  );
  await t.pumpAndSettle();
  return log;
}

void main() {
  final cases = jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  for (final row in cases.where((v) => views.contains(v['view']))) {
    testWidgets(row['key'], (t) async {
      final view = row['view'] as String, tail = row['stage'] == 'scroll1';
      final size = Size(
        (row['width'] as num).toDouble(),
        (row['height'] as num).toDouble(),
      );
      await mount(t, size: size, dark: row['dark'], view: view, tail: tail);
      expect(t.takeException(), isNull);
      if (view == 'importList') {
        expect(find.text('已选 8 项'), findsOneWidget);
        expect(find.text('合并关注').hitTestable(), findsOneWidget);
        expect(
          find
              .byKey(ValueKey(tail ? 'candidate-line-11' : 'candidate-line-0'))
              .hitTestable(),
          findsOneWidget,
        );
        expect(
          t.getRect(find.text('合并关注')).bottom,
          lessThanOrEqualTo(size.height),
        );
      } else {
        expect(find.text('云端账号已停用'), findsOneWidget);
        expect(find.text('继续登录'), findsNothing);
        if (view == 'oldSignIn') {
          expect(find.textContaining('请在「平台账号」中登录'), findsOneWidget);
          expect(find.textContaining('下方'), findsNothing);
        }
        for (final value in AccountDestination.values) {
          expect(find.byKey(ValueKey(value)), findsOneWidget);
        }
        final backupLabel = view == 'oldAccount' ? '从备份文件恢复' : '备份与恢复';
        final platforms = t.getTopLeft(find.text('平台账号')).dy,
            backup = t.getTopLeft(find.text(backupLabel)).dy;
        expect(platforms < backup, view == 'oldSignIn');
        expect(find.text(backupLabel).hitTestable(), findsOneWidget);
      }
    });
  }
  testWidgets(
    'Old sign-in links keep platform identity separate from data transfers',
    (t) async {
      final log = await mount(t, view: 'oldSignIn', size: const Size(320, 680));
      for (final target in AccountDestination.values) {
        final entry = find.byKey(ValueKey(target));
        await t.ensureVisible(entry);
        await t.pumpAndSettle();
        await t.tap(entry);
        await t.pumpAndSettle();
      }
      expect(log, ['backup', 'sync', 'webdav', 'platforms']);
    },
  );
  testWidgets(
    'Visible-only invert and select do not silently lose hidden candidates',
    (t) async {
      final log = await mount(t);
      await t.enterText(find.byType(TextField), '32001');
      await t.pumpAndSettle();
      expect(find.text('含未显示的 7 项'), findsOneWidget);
      await t.tap(find.text('反选'));
      await t.pumpAndSettle();
      expect(find.text('已选 7 项'), findsOneWidget);
      await t.tap(find.text('全选当前'));
      await t.pumpAndSettle();
      await t.tap(find.text('合并关注'));
      await t.pumpAndSettle();
      expect(log.single.split(',').toSet(), {
        'line-0',
        'line-1',
        'line-3',
        'line-5',
        'line-7',
        'line-8',
        'line-9',
        'line-11',
      });
    },
  );
  testWidgets(
    'Resolve unknown platforms separately and reject existing or failed candidates',
    (t) async {
      final log = await mount(t);
      for (final i in [2, 4, 6, 10]) {
        await t.enterText(find.byType(TextField), (32001 + i).toString());
        await t.pumpAndSettle();
        await t.tap(find.byKey(ValueKey('candidate-line-$i')));
        await t.pumpAndSettle();
      }
      expect(log, ['line-6']);
      expect(find.text('已选 8 项'), findsOneWidget);
    },
  );
  testWidgets('Import is single-flight and errors retain the selection', (
    t,
  ) async {
    final signal = Completer<bool>();
    var calls = 0;
    await mount(
      t,
      write: (_) {
        calls++;
        return signal.future;
      },
    );
    await t.tap(find.text('合并关注'));
    await t.pump();
    await t.tap(find.text('合并中…'));
    await t.pump();
    expect(calls, 1);
    signal.complete(false);
    await t.pumpAndSettle();
    expect(find.text('已选 8 项'), findsOneWidget);
    expect(find.textContaining('合并失败'), findsOneWidget);
  });
  testWidgets(
    'Large text on a small display keeps the import action and backup reachable',
    (t) async {
      await mount(t, size: const Size(320, 640), scale: 2);
      expect(t.takeException(), isNull);
      expect(find.text('合并关注').hitTestable(), findsOneWidget);
      await mount(t, size: const Size(320, 640), scale: 2, view: 'oldAccount');
      await t.ensureVisible(find.text('平台账号'));
      await t.pumpAndSettle();
      expect(find.text('平台账号').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
