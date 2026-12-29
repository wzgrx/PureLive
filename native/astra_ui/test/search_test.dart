import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

const records = [
  SearchHit(
    id: '1',
    title: '雪山之巅',
    host: '山野阿澈',
    platform: '哔哩哔哩',
    tags: ['旅行'],
  ),
  SearchHit(id: '2', title: '披萨', host: '深夜食堂', platform: '斗鱼'),
  SearchHit(
    id: '3',
    title: '很长很长的海滨旅行标题展示不下要省略末尾文字',
    host: '林间的风',
    platform: '虎牙',
  ),
  SearchHit(id: '4', title: '旅行', host: '无声剧场', platform: '斗鱼', live: false),
];
Future<List<String>> runPanel(
  WidgetTester t,
  String stage, {
  Size size = const Size(320, 680),
  bool dark = false,
  Future<String?> Function()? paste,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final trace = <String>[];
  final panel = AstraSearchPanel(
    hits: records,
    platforms: const ['哔哩哔哩', '斗鱼', '虎牙', '抖音', '快手'],
    query: stage == 'main' || stage == 'recent' ? '' : '旅行',
    phase: SearchPhase.values.byName(stage),
    recents: const ['山野阿澈', '手作披萨', '旅行'],
    watched: records,
    following: const {'1'},
    onBack: () => trace.add('back'),
    onVisit: (h) => trace.add(h.id),
    onHistory: () => trace.add('watched'),
    onFollow: (h, f) => trace.add('follow ' + h.id + ' ' + f.toString()),
    onRecent: (q) => trace.add('recent ' + q.join(',')),
    onOpenRoom: (address) => trace.add(address.platform + ' ' + address.room),
    onPaste: paste,
    onCancel: () => trace.add('cancel'),
    onRetry: (query) => trace.add('retry ' + query),
  );
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      home: size.width >= 900
          ? AstraHomeShell(index: 4, onSelect: (_) {}, body: (_, _) => panel)
          : Scaffold(body: SafeArea(child: panel)),
    ),
  );
  await t.pump();
  return trace;
}

void main() {
  final matrix =
      jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  for (final b in matrix.where((v) => v['view'] == 'find')) {
    testWidgets(b['key'] as String, (t) async {
      final stage = b['stage'] as String;
      final size = Size(
        (b['width'] as num).toDouble(),
        (b['height'] as num).toDouble(),
      );
      await runPanel(t, stage, size: size, dark: b['dark'] == true);
      expect(t.takeException(), isNull);
      final marker = switch (stage) {
        'empty' => '修改关键词',
        'loading' => '正在搜索“旅行”',
        'error' => '重新搜索',
        'people' => '相关主播 · 3',
        'recent' => '全部记录',
        _ => '查看最近搜索',
      };
      expect(find.text(marker), findsOneWidget);
      expect(t.getRect(find.text(marker)).bottom, lessThan(size.height));
      final field = t.getRect(find.byType(TextField));
      expect(field.width, greaterThan(152));
      expect(field.overlaps(t.getRect(find.byTooltip('筛选与排序'))), isFalse);
      if (stage == 'loading') {
        expect(find.text('取消'), findsOneWidget);
        expect(find.text('重新搜索'), findsNothing);
      }
      if (stage == 'people') {
        expect(find.text('深夜食堂'), findsNothing);
        expect(find.text('未开播'), findsNothing);
        expect(find.text('斗鱼 · 未开播'), findsOneWidget);
      }
    });
  }
  testWidgets('Search prompt stays reachable with a short viewport and large text', (t) async {
    var opened = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: SizedBox(width: 280, height: 140, child: AstraSearchPrompt(
          icon: AstraIcons.search,
          title: '搜索直播间',
          description: '输入关键词、房间号或直播链接',
          action: '粘贴并打开或搜索',
          onAction: () => opened++,
        )),
      ),
    ))));
    final action = find.text('粘贴并打开或搜索');
    await t.ensureVisible(action);
    await t.pumpAndSettle();
    await t.tap(action);
    expect(opened, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('Shared search toolbar submits through IME and clears without another search', (t) async {
    final events = await runPanel(t, 'main');
    expect(find.byType(AstraSearchToolbar), findsOneWidget);
    expect(find.byType(AstraSearchPrompt), findsOneWidget);
    await t.enterText(find.byType(TextField), '旅行');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(events, ['recent 旅行,山野阿澈,手作披萨']);
    await t.tap(find.byTooltip('清除关键词'));
    await t.pumpAndSettle();
    expect(events.length, 1);
    expect(t.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
    await t.tap(find.text('查看最近搜索'));
    await t.pumpAndSettle();
    expect(find.text('最近搜索'), findsOneWidget);
  });

  test('Direct room addresses require the expected host and path', () {
    for (final item in const {
      'https://live.bilibili.com/123?p=1': '123',
      'https://douyu.com/xyz': 'xyz',
      'https://www.huya.com/956': '956',
      'https://live.douyin.com/334': '334',
      'http://live.kuaishou.com/u/ab-c/': 'ab-c',
    }.entries) {
      expect(RoomAddress.parse('快来看 ' + item.key + '。')?.room, item.value);
    }
    for (final invalid in [
      'https://live.bilibili.com/a',
      'https://douyu.com.invalid/123',
      'https://abc@douyu.com/123',
      'https://live.kuaishou.com/abc',
      'https://douyu.com:8080/x',
      'https://huya.com/a/b',
      'https://huya.com/' + 'a' * 65,
    ]) {
      expect(RoomAddress.parse(invalid), isNull);
    }
  });
  testWidgets(
    'Explicit paste waits for confirmation and does not store links',
    (t) async {
      int count = 0;
      final trace = await runPanel(
        t,
        'main',
        paste: () async {
          count++;
          return '分享 https://live.bilibili.com/12345';
        },
      );
      expect(count, 0);
      await t.tap(find.byTooltip('粘贴直播链接'));
      await t.pumpAndSettle();
      expect(count, 1);
      expect(trace, isEmpty);
      await t.tap(find.text('进入直播间'));
      expect(trace, ['哔哩哔哩 12345']);
    },
  );
  testWidgets('Late paste must not overwrite edits', (t) async {
    final request = Completer<String?>();
    await runPanel(t, 'main', paste: () => request.future);
    await t.tap(find.byTooltip('粘贴直播链接'));
    await t.pump();
    await t.enterText(find.byType(TextField), '保留文字');
    request.complete('https://live.bilibili.com/12345');
    await t.pumpAndSettle();
    expect(find.text('保留文字'), findsOneWidget);
    expect(find.text('进入直播间'), findsNothing);
  });
  testWidgets(
    'Cancel retains the query and retry sends only the current query',
    (t) async {
      final events = await runPanel(t, 'loading');
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(events, ['cancel']);
      expect(find.text('旅行'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      final next = await runPanel(t, 'error');
      await t.tap(find.text('重新搜索'));
      expect(next, ['retry 旅行']);
    },
  );
  testWidgets('Search history clear confirmation preserves watched rooms', (
    t,
  ) async {
    final trace = await runPanel(t, 'recent');
    await t.tap(find.text('清除'));
    await t.pumpAndSettle();
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(trace, isEmpty);
    await t.tap(find.text('清除'));
    await t.pumpAndSettle();
    await t.tap(find.text('清除搜索记录'));
    await t.pumpAndSettle();
    expect(find.text('最近搜索'), findsNothing);
    await t.tap(find.text('全部记录'));
    expect(trace, ['recent ', 'watched']);
  });
  testWidgets(
    'Host, selected scope and live filters compose without accidental visits',
    (t) async {
      final trace = await runPanel(t, 'people');
      await t.tap(find.text('已关注'));
      await t.pumpAndSettle();
      expect(trace, ['follow 1 false']);
      await t.tap(find.byTooltip('筛选与排序'));
      await t.pumpAndSettle();
      await t.tap(find.text('仅看直播'));
      await t.pumpAndSettle();
      expect(find.text('无声剧场'), findsNothing);
      await t.tap(find.byTooltip('搜索范围'));
      await t.pumpAndSettle();
      await t.tap(find.text('虎牙'));
      await t.pumpAndSettle();
      expect(find.text('相关主播 · 1'), findsOneWidget);
      await t.tap(find.text('林间的风'));
      expect(trace.last, '3');
    },
  );
}
