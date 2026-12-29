import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

Future<List<String>> mountHistory(
  WidgetTester t, {
  String stage = 'main',
  bool journal = false,
  bool dark = false,
  bool english = false,
  Size size = const Size(393, 852),
  double scale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final actions = <String>[];
  JournalPreferences prefs = (enabled: true, starts: true, stops: true);
  final rooms = [
    for (int i = 0; i < 10; i++)
      FollowRoom(
        id: 'd$i',
        title: '同名的房间和一段很长的说明应该截断$i',
        host: '山野阿澈$i',
        platform: '示例$i',
        lane: FollowLane.live,
      ),
  ];
  await t.pumpWidget(
    MaterialApp(
      localizationsDelegates: english ? const [ClientWords.delegate] : null,
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: SafeArea(
          child: StatefulBuilder(
            builder: (_, refresh) => HistorySurface(
              journal: journal,
              phase: stage == 'error'
                  ? FollowPhase.error
                  : stage == 'loading'
                  ? FollowPhase.loading
                  : FollowPhase.ready,
              preferences: prefs,
              onPreferences: (v) => refresh(() => prefs = v),
              visits: [
                if (stage != 'empty')
                  for (int i = 0; i < rooms.length; i++)
                    (
                      room: rooms[i],
                      day: i < 6 ? '今天' : '昨天',
                      from: '12:24',
                      until: i == 0 ? null : '13:15',
                    ),
              ],
              events: [
                for (int d in [0, 1, 9])
                  for (final end in [true, false])
                    (room: rooms[d], time: '12:30', daysAgo: d, stopped: end),
              ],
              onRequest: (e) => actions.add(e.name),
              onOpen: (r) => actions.add(r.id),
              onFollow: (ids) => actions.add(ids.join(',')),
              onBack: () => actions.add('back'),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return actions;
}

void main() {
  testWidgets('English history keeps dates and counters localized at phone width', (t) async {
    // Package tests mount the same catalogue without the consuming app's prefix.
    // Limit the fixture to avoid off-isolate asset decoding under the fake clock.
    final labels = jsonDecode(File('assets/languages/en.json').readAsStringSync()) as Map;
    final catalogue = utf8.encode(jsonEncode({
      for (final key in ['历史记录','本地观看记录','今天','{count} / {limit} 条']) key: labels[key],
    })).buffer.asByteData();
    t.binding.defaultBinaryMessenger.setMockMessageHandler('flutter/assets', (key) async {
      final path = utf8.decode(key!.buffer.asUint8List(key.offsetInBytes, key.lengthInBytes));
      return path == 'packages/purelive_astra_ui/assets/languages/en.json' ? catalogue : null;
    });
    await mountHistory(t, size: const Size(360, 640), english: true);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Local watch journal'), findsOneWidget);
    expect(find.text('10 / 50'), findsOneWidget);
    expect(find.text('Today · 6'), findsOneWidget);
    expect(find.text('山野阿澈0'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  final rows = jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  for (final b in rows.where(
    (b) => ['recent', 'journal'].contains(b['view']),
  )) {
    testWidgets(b['key'] as String, (t) async {
      final size = Size(
        (b['width'] as num).toDouble(),
        (b['height'] as num).toDouble(),
      );
      final stage = b['stage'] as String, journal = b['view'] == 'journal';
      final actions = await mountHistory(
        t,
        size: size,
        journal: journal,
        stage: stage,
        dark: b['dark'],
      );
      expect(t.takeException(), isNull);
      expect(find.text('本地观看记录'), findsOneWidget);
      if (journal) {
        expect(find.text('记录观看事件'), findsOneWidget);
        expect(find.text('观看事件 · 4 条 · 按平台统计'), findsOneWidget);
      } else if (stage == 'empty' || stage == 'error') {
        final button = find.text(stage == 'error' ? '重试' : '去看热门');
        expect(button.hitTestable(), findsOneWidget);
        expect(t.getRect(button).bottom, lessThan(size.height));
        await t.tap(button);
        await t.pumpAndSettle();
        expect(actions, [stage == 'error' ? 'refresh' : 'discover']);
      } else if (stage == 'loading') {
        expect(find.text('正在读取观看记录…'), findsOneWidget);
        expect(find.text('批量管理关注'), findsNothing);
        expect(find.text('— / 50 条'), findsOneWidget);
      } else {
        if (size.width < 520) {
          final a = t.getCenter(find.text('今天 · 6')).dy;
          final b = t.getCenter(find.text('批量管理关注')).dy;
          expect((a - b).abs(), lessThan(2));
        }
        expect(find.text('10 / 50 条'), findsOneWidget);
        expect(find.text('山野阿澈0').hitTestable(), findsOneWidget);
        expect(find.text('12:24'), findsOneWidget);
      }
    });
  }
  testWidgets(
    'History host or platform filter can clear no matches and back exits search first',
    (t) async {
      final calls = await mountHistory(t);
      await t.tap(find.byTooltip('筛选记录'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '示例3');
      await t.pumpAndSettle();
      expect(find.text('山野阿澈3'), findsOneWidget);
      expect(find.text('山野阿澈1'), findsNothing);
      await t.enterText(find.byType(TextField), 'no match');
      await t.pumpAndSettle();
      await t.tap(find.text('清空筛选'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('返回'));
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(calls, isEmpty);
    },
  );
  testWidgets(
    'History selection uses stable room keys until explicit confirmation',
    (t) async {
      final calls = await mountHistory(t);
      for (final name in ['批量管理关注', '山野阿澈0', '管理关注']) {
        await t.tap(find.text(name));
        await t.pumpAndSettle();
      }
      expect(calls, ['d0']);
      await t.tap(find.text('最近'));
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('昨天 · 4')).dy,
        lessThan(t.getTopLeft(find.text('今天 · 6')).dy),
      );
    },
  );
  testWidgets(
    'Journal pause preserves previous rows and date filters combine with event type',
    (t) async {
      await mountHistory(t, journal: true);
      for (final name in ['记录观看事件', '今天', '停止']) {
        await t.tap(find.text(name));
        await t.pumpAndSettle();
      }
      expect(find.text('观看事件 · 1 条 · 按平台统计'), findsOneWidget);
      expect(find.text('已暂停记录，仍可查看已有事件。'), findsOneWidget);
      expect(find.text('示例0 · 停止观看'), findsOneWidget);
      await t.tap(find.text('全部时间'));
      await t.pumpAndSettle();
      expect(find.text('观看事件 · 3 条 · 按平台统计'), findsOneWidget);
    },
  );
  testWidgets(
    'Journal clear and history clear request separate consent and can cancel',
    (t) async {
      final calls = await mountHistory(t);
      for (final name in ['清空历史记录', '清空本地记录']) {
        if (name == '清空本地记录') {
          await t.tap(find.text('本地观看记录'));
          await t.pumpAndSettle();
        }
        await t.tap(find.byTooltip('记录选项'));
        await t.pumpAndSettle();
        await t.tap(find.text(name));
        await t.pumpAndSettle();
        await t.tap(find.text(name == '清空历史记录' ? '取消' : '确定清空'));
        await t.pumpAndSettle();
      }
      expect(calls, ['clearEvents']);
    },
  );
  testWidgets(
    'Narrow history at double size remains scrollable after switching to journal',
    (t) async {
      await mountHistory(t, size: const Size(320, 640), scale: 2);
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.text('本地观看记录'));
      await t.pumpAndSettle();
      await t.tap(find.text('本地观看记录'));
      await t.pumpAndSettle();
      expect(find.text('记录观看事件'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
