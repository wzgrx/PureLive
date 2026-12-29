import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

Future<void> display(
  WidgetTester t,
  Size size,
  LiveState state, {
  bool dark = false,
  double scale = 1,
  ValueChanged<String>? local,
  ValueChanged<RoomAction>? onAction,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        colorSchemeSeed: const Color(0xff235fd0),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: LiveRoomSurface(
          state: state,
          title: '雪山之巅，徒步大本营 · 超长直播间名字',
          host: '山野阿澈 · 户外',
          onLocalMessage: local ?? (_) {},
          onAction: onAction ?? (_) {},
          avatar: const CircleAvatar(child: Icon(Icons.person)),
          video: const ColoredBox(
            color: Colors.blueGrey,
            key: ValueKey('live-feed'),
          ),
          quality: '原画 1080P60 HDR 蓝光高帧率 · 仅用于布局验证',
          line: '线路 1',
          indicators: const Text(
            '12:28  1.8 MB/s',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          danmaku: const Text('画面弹幕'),
          messages: state == LiveState.loading
              ? const []
              : const [Text('当前房间弹幕')],
          highlights: const [Text('本场留言')],
          dockedPage: (mini) => AstraHomeShell(
            index: 0,
            onSelect: (_) {},
            body: (ctx, change) => FollowingView(
              dockedPlayer: mini,
              onBulkChanged: change,
              rooms: const [
                FollowRoom(
                  id: 'x',
                  title: '封面',
                  host: '1',
                  platform: '斗鱼',
                  lane: FollowLane.live,
                ),
              ],
              onSearch: () {},
              onRefresh: () {},
              onOpen: (_) {},
              onTags: (ids, {required bool remove}) async => true,
            ),
          ),
        ),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 130));
}

void separated(WidgetTester t) {
  final compact = find.byKey(const ValueKey('live-compact-stream'));
  final target = compact.evaluate().isEmpty
      ? find.byKey(const ValueKey('live-quality'))
      : compact;
  expect(target.hitTestable(), findsOneWidget);
  final quality = t.getRect(target);
  final tune = t.getRect(find.byTooltip('弹幕设置'));
  final full = t.getRect(
    find.byTooltip('全屏').evaluate().isEmpty
        ? find.byTooltip('收起全屏')
        : find.byTooltip('全屏'),
  );
  expect(quality.left, greaterThanOrEqualTo(tune.right + 5));
  expect(quality.right, lessThanOrEqualTo(full.left));
  expect(quality.width, greaterThanOrEqualTo(44));
}

void main() {
  final items =
      jsonDecode(File('test/boards.json').readAsStringSync()) as List<dynamic>;
  for (final b in items.where((x) => x['view'] == 'live')) {
    testWidgets(b['key'] as String, (t) async {
      final size = Size(
        (b['width'] as num).toDouble(),
        (b['height'] as num).toDouble(),
      );
      final mode = b['stage'] == 'super'
          ? LiveState.highlighted
          : LiveState.values.byName(b['stage'] as String);
      await display(t, size, mode, dark: b['dark'] == true);
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('live-feed')), findsOneWidget);
      switch (mode) {
        case LiveState.error:
          expect(find.text('重试').hitTestable(), findsOneWidget);
          expect(find.text('换线路').hitTestable(), findsOneWidget);
          expect(find.byType(LiveControlBar), findsNothing);
        case LiveState.loading:
          expect(find.text('正在连接直播源'), findsOneWidget);
          expect(find.text('画面弹幕'), findsNothing);
        case LiveState.clean:
          expect(find.byType(LiveControlBar), findsNothing);
          expect(find.text('画面弹幕'), findsNothing);
        case LiveState.lock:
          expect(
            t.getRect(find.byTooltip('解锁')).center.dx,
            greaterThan(size.width / 2),
          );
          expect(find.byType(LiveControlBar), findsNothing);
        case LiveState.pip:
          expect(find.byTooltip('关闭小窗').hitTestable(), findsOneWidget);
          expect(find.byType(FollowRoomCard), findsOneWidget);
          expect(
            t.getRect(find.byType(FollowRoomCard)).top,
            greaterThan(t.getRect(find.byTooltip('关闭小窗')).bottom),
          );
        default:
          separated(t);
          if (mode == LiveState.paused)
            expect(find.byTooltip('继续播放').hitTestable(), findsOneWidget);
          if (mode == LiveState.lost)
            expect(find.text('重新连接').hitTestable(), findsOneWidget);
          if (mode == LiveState.highlighted)
            expect(find.text('本场 1 条'), findsOneWidget);
          if (size.height > size.width)
            expect(find.textContaining('MB/s'), findsNothing);
      }
    });
  }
  testWidgets('Large fonts retain independent playback targets', (t) async {
    final commands = <RoomAction>[];
    await display(
      t,
      const Size(320, 680),
      LiveState.main,
      scale: 1.55,
      onAction: commands.add,
    );
    separated(t);
    await t.tap(find.byTooltip('弹幕设置'));
    await t.tap(find.byKey(const ValueKey('live-compact-stream')));
    await t.pumpAndSettle();
    expect(find.textContaining('线路 · 线路 1'), findsOneWidget);
    await t.tap(find.textContaining('画质 · 原画'));
    await t.pumpAndSettle();
    expect(commands, [RoomAction.chatSettings, RoomAction.quality]);
  });
  testWidgets('Retry and line switch are different actions', (t) async {
    final commands = <RoomAction>[];
    await display(
      t,
      const Size(320, 680),
      LiveState.error,
      onAction: commands.add,
    );
    await t.tap(find.text('重试'));
    await t.tap(find.text('换线路'));
    expect(commands, [RoomAction.retry, RoomAction.lines]);
  });
  testWidgets('Local draft keeps its audience visible at large text sizes', (t) async {
    final sent = <String>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: SizedBox(
              width: 280,
              child: LocalMessageBar.checked(
                onTools: () {},
                onSend: (value) {
                  sent.add(value);
                  return null;
                },
              ),
            ),
          ),
        ),
      ),
    ));
    final audience = find.text('仅自己可见');
    final editor = find.byType(EditableText);
    final submit = find.byTooltip('发送本地弹幕');
    expect(audience, findsOneWidget);
    expect(t.getRect(audience).right, lessThan(t.getRect(submit).left));
    await t.showKeyboard(editor);
    t.testTextInput.updateEditingValue(const TextEditingValue(
      text: '山顶见',
      composing: TextRange(start: 0, end: 3),
    ));
    await t.pumpAndSettle();
    expect(t.getRect(audience).bottom, lessThanOrEqualTo(t.getRect(editor).top + 2));
    await t.tap(submit);
    expect(sent, isEmpty);
    await t.enterText(editor, '山顶见');
    await t.pumpAndSettle();
    await t.tap(submit);
    await t.pumpAndSettle();
    expect(sent, ['山顶见']);
    expect(audience, findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('a rejected local draft survives until the same text is accepted', (t) async {
    final attempts = <String>[], drafts = <String>[];
    await t.pumpWidget(MaterialApp(home: Scaffold(
      body: LocalMessageBar.checked(
        initialDraft: '  山顶见  ',
        onDraftChanged: drafts.add,
        onSend: (text) {
          attempts.add(text);
          return attempts.length == 1 ? '请重试' : null;
        },
      ),
    )));
    final button = find.byKey(const ValueKey('local-composer-send'));
    final controller = t.widget<TextField>(find.byType(TextField)).controller!;
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.text('请重试'), findsOneWidget);
    expect(controller.text, '  山顶见  ');
    expect(drafts, isEmpty);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(attempts, ['山顶见', '山顶见']);
    expect(drafts, ['']);
    expect(controller.text, isEmpty);
    expect(find.text('请重试'), findsNothing);
  });

  testWidgets('Local send trims and clears once', (t) async {
    final values = <String>[];
    await display(t, const Size(393, 852), LiveState.main, local: values.add);
    await t.enterText(find.byType(TextField), '  山顶见  ');
    await t.tap(find.byTooltip('发送本地弹幕'));
    await t.pump();
    await t.tap(find.byTooltip('发送本地弹幕'));
    expect(values, ['山顶见']);
  });
  testWidgets('Unlock alone survives locked layout', (t) async {
    final commands = <RoomAction>[];
    await display(
      t,
      const Size(780, 360),
      LiveState.lock,
      onAction: commands.add,
    );
    await t.tap(find.byTooltip('解锁'));
    expect(commands, [RoomAction.unlock]);
    expect(find.byTooltip('暂停'), findsNothing);
  });
}
