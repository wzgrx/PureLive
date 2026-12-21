import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

ViewingSelection initial(String stage) => ViewingSelection(
  slots: ['a', stage == 'add' ? null : 'b', 'c', 'd'],
  active: stage == 'add' ? 1 : 0,
  layout: switch (stage) {
    'duo' => MatrixLayout.duo,
    'overlay' => MatrixLayout.overlay,
    _ => MatrixLayout.grid,
  },
  full: stage == 'full',
);
Future<void> display(WidgetTester t, String stage, Size size, bool dark,
    {VoidCallback? translate, VoidCallback? audio, bool replaceSecond=true}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  var state = initial(stage);
  if (translate != null && replaceSecond) state = state.copy(active: 1);
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, setState) => MultiRoomPanel(
            value: state,
            translationSlot: translate == null ? null : 0,
            translationEnabled: translate != null,
            onTranslation: translate,
            onMix: audio,
            onMute: audio,
            onPlan: audio,
            onChange: (v) => setState(() => state = v),
            video: (id, audible) => ColoredBox(
              color: Colors.blueGrey,
              key: ValueKey('video-' + id),
              child: Center(child: Text(audible ? '发声' : '静音')),
            ),
            sources: const {
              '关注': ['a', 'b', 'c', 'd', 'e'],
              '历史记录': ['b', 'c'],
              '热门': ['e'],
            },
            catalogue: [
              for (final i in ['a', 'b', 'c', 'd', 'e'])
                Channel(i, '主播' + i, '多画面测试 · 第一个很长的房间标题 ' + i),
            ],
            onBack: () {},
            onSettings: () {},
          ),
        ),
      ),
    ),
  );
  await t.pump();
}

void main() {
  final items =
      jsonDecode(File('test/boards.json').readAsStringSync()) as List<dynamic>;
  for (final b in items.where((x) => x['view'] == 'multi')) {
    testWidgets(b['key'] as String, (t) async {
      final mode = b['stage'] as String,
          size = Size(
            (b['width'] as num).toDouble(),
            (b['height'] as num).toDouble(),
          );
      await display(t, mode, size, b['dark'] == true);
      expect(t.takeException(), isNull);
      expect(find.text('发声'), findsOneWidget);
      final count = mode == 'duo' ? 2 : 4;
      for (int i = 0; i < count; i++) {
        final tile = find.byKey(ValueKey('slot-' + i.toString()));
        expect(tile, findsOneWidget);
        final rect = t.getRect(tile);
        expect(rect.shortestSide, greaterThanOrEqualTo(44));
        expect(rect.right, lessThanOrEqualTo(size.width + 0.5));
        expect(rect.bottom, lessThanOrEqualTo(size.height + 0.5));
      }
      if (mode == 'add') expect(find.text('添加到第 2 格'), findsOneWidget);
      if (mode == 'full')
        expect(find.byTooltip('退出全屏').hitTestable(), findsOneWidget);
      if (mode == 'overlay') {
        final main = t.getRect(find.byKey(const ValueKey('slot-0')));
        for (int i = 1; i < 4; i++) {
          final auxiliary = t.getRect(
            find.byKey(ValueKey('slot-' + i.toString())),
          );
          expect(main.contains(auxiliary.center), isTrue);
        }
      }
    });
  }
  test('Moving the audible room carries its audio', () {
    final value = initial('main').select(2).replace('a');
    expect(value.slots, ['c', 'b', 'a', 'd']);
    expect(value.sound, 2);
    expect(value.replace(null).sound, -1);
  });
  test('An empty slot never becomes the audio source', () {
    final value = initial('add');
    expect(value.active, 1);
    expect(value.replace('e').slots, ['a', 'e', 'c', 'd']);
    expect(value.sound, 0);
    expect(() => value.copy(sound: 1), throwsArgumentError);
  });
  test('A single-room view retains the selected room and hidden slots', () {
    final value = initial('main').select(3).changeLayout(MatrixLayout.single);
    expect(value.slots.first, 'd');
    expect(value.active, 0);
    expect(value.sound, -1);
    expect(value.changeLayout(MatrixLayout.grid).slots.toSet(), {
      'd',
      'b',
      'c',
      'a',
    });
  });
  test('Hidden audio never jumps to an unrelated room', () {
    final original = initial('main').copy(sound: 3);
    expect(original.changeLayout(MatrixLayout.duo).sound, -1);
    expect(original.select(3).changeLayout(MatrixLayout.single).sound, 0);
  });
  testWidgets('portrait layout choices remain reachable with the complete audio bar', (t) async {
    var audioTaps=0;
    var translationTaps=0;
    await display(t,'main',const Size(320,568),false,replaceSecond:false,
        translate:()=>translationTaps++,audio:()=>audioTaps++);
    for(final mode in MatrixLayout.values) {
      final button=find.byKey(ValueKey('wall-layout-${mode.name}'));
      final rect=t.getRect(button);
      expect(rect.left,greaterThanOrEqualTo(0));
      expect(rect.right,lessThanOrEqualTo(320));
      expect(rect.shortestSide,greaterThanOrEqualTo(44));
      await t.tap(button);
      await t.pumpAndSettle();
      expect(t.widget<MultiRoomPanel>(find.byType(MultiRoomPanel)).value.layout,mode);
      final cc=t.getRect(find.byKey(const ValueKey('multiview-cc-lease-0')));
      final sound=t.getRect(find.byKey(const ValueKey('multiview-audio-badge')));
      expect(cc.overlaps(sound),isFalse,reason:mode.name);
      expect(t.getRect(find.byKey(const ValueKey('slot-0'))).contains(cc.center),isTrue);
      expect(find.text('发声'),findsOneWidget);
      expect(t.takeException(),isNull);
    }
    await t.tap(find.byKey(const ValueKey('multiview-translate-button')));
    await t.tap(find.byKey(const ValueKey('multiview-mix-audio')));
    await t.tap(find.byKey(const ValueKey('multiview-mute-all')));
    expect(translationTaps,1);
    expect(audioTaps,2);
    final search=find.byKey(const ValueKey('multiview-picker-search'));
    await t.enterText(search,'客厅');
    await t.pumpAndSettle();
    expect(t.widget<TextField>(search).focusNode!.hasFocus,isTrue);
    expect(find.text('客厅'),findsOneWidget);
  });
  testWidgets('narrow wall keeps translation on the sound tile while editing another', (t) async {
    var taps = 0;
    await display(t, 'duo', const Size(320, 680), true, translate: () { taps++; });
    expect(find.text('声音 · 1 号'), findsOneWidget);
    expect(find.text('译 · 1 号'), findsOneWidget);
    expect(find.textContaining('更换第 2 格'), findsOneWidget);
    expect(find.byKey(const ValueKey('multiview-cc-lease-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('multiview-cc-lease-1')), findsNothing);
    final action = find.byKey(const ValueKey('multiview-translate-button'));
    expect(action.hitTestable(), findsOneWidget);
    await t.tap(action);
    expect(taps, 1);
  });

  testWidgets('TV arrows move the remote focus independently of sound and captions', (t) async {
    final state = initial('main');
    int? focused;
    var tools = 0;
    int? menu;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: MultiRoomPanel(
      value: state, television: true, televisionFrame: (grid) => grid,
      onFocused: (slot) => focused = slot, onTools: () { tools++; },
      onSlotMenu: (slot) => menu = slot,
      translationSlot: 0, translationEnabled: true,
      video: (id, audible) => Text(audible ? 'Playing $id' : 'Silent $id'),
      onChange: (_) => fail('Navigation must not change selection or audio'),
      sources: const {}, catalogue: const [], onBack: () {}, onSettings: () {},
    ))));
    await t.pumpAndSettle();
    expect(focused, 0);
    for (final key in [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowRight]) {
      await t.sendKeyEvent(key);
      await t.pumpAndSettle();
    }
    expect(focused, 3);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(menu, 3);
    expect(find.text('Playing a'), findsOneWidget);
    expect(find.byKey(const ValueKey('multiview-cc-lease-0')), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(tools, 1);
  });

  testWidgets('Picker targets the empty cell and can return from fullscreen', (
    t,
  ) async {
    await display(t, 'add', const Size(393, 852), false);
    await t.tap(find.byKey(const ValueKey('candidate-b')));
    await t.pumpAndSettle();
    expect(find.text('更换第 2 格'), findsOneWidget);
    expect(find.byKey(const ValueKey('video-b')), findsOneWidget);
    await t.tap(find.byTooltip('全屏'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('退出全屏'));
    await t.pumpAndSettle();
    expect(find.text('更换第 2 格'), findsOneWidget);
  });
}
