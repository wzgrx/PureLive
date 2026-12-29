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
  testWidgets('wall source overflow keeps the selected channel accessible beside fixed actions', (t) async {
    t.view.physicalSize=const Size(1268,685);
    t.view.devicePixelRatio=1;
    addTearDown(t.view.reset);
    final chosen=<String>[];
    await t.pumpWidget(MaterialApp(home:Scaffold(body:MultiRoomPanel(
      value:initial('add'),onChange:(_){},onBack:(){},onSettings:(){},
      video:(_,_)=>const SizedBox(),catalogue:const [],
      sources:const {'关注':[],'轮播列表':[],'历史记录':[],'热门':[],'网络电视':[]},
      onExplore:chosen.add,onSource:chosen.add,onSortSource:(_){},
    ))));
    final more=find.byTooltip('更多来源');
    await t.enterText(find.byKey(const ValueKey('multiview-picker-search')),'search');
    await t.tap(more);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(PopupMenuItem<String>,'网络电视'));
    await t.pumpAndSettle();
    expect(chosen,['网络电视']);
    expect(find.text('search'),findsNothing);
    expect(find.text('网络电视').hitTestable(),findsOneWidget);
    await t.tap(more);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(PopupMenuItem<String>,'分区'));
    await t.pumpAndSettle();
    expect(chosen,['网络电视','分区']);
    expect(find.text('网络电视').hitTestable(),findsOneWidget);
  });

  testWidgets('inline popular picker keeps a next page for an empty filter', (t) async {
    t.view.physicalSize=const Size(910,540);
    t.view.devicePixelRatio=1;
    addTearDown(t.view.reset);
    var page=1;
    String? picked;
    await t.pumpWidget(MaterialApp(home:Scaffold(body:StatefulBuilder(builder:(_,update) {
      return MultiRoomPanel(
        value:initial('add'),onChange:(_){},onBack:(){},onSettings:(){},
        video:(_,_)=>const SizedBox(),
        sources:{'热门':['first',if(page==2)'next']},
        catalogue:[Channel('first','first','第一间'),Channel('next','second','第二间')],
        popularPage:page==2?null:(label:'加载更多',action:()=>update(()=>page++)),
        onPick:(_,key)=>picked=key,
      );
    }))));
    await t.enterText(find.byKey(const ValueKey('multiview-picker-search')),'第二');
    await t.pump();
    expect(find.byKey(const ValueKey('candidate-first')),findsNothing);
    await t.tap(find.byKey(const ValueKey('multiview-more')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('multiview-more')),findsNothing);
    await t.tap(find.byKey(const ValueKey('candidate-next')));
    await t.pumpAndSettle();
    expect(picked,'next');
  });

  testWidgets('floating toolbar clears badges and captions without resizing video', (t) async {
    for (final corner in [Alignment.topLeft,Alignment.bottomRight]) {
      final plan=WallPlan();
      plan.captionFor(true).place=corner==Alignment.topLeft?LabelPlace.lowerLeft:LabelPlace.upperRight;
      await t.pumpWidget(MaterialApp(home:Scaffold(body:MultiRoomPanel(
        value:ViewingSelection(slots:['a','b'],layout:MatrixLayout.single,full:true),
        autoHide:true,corner:corner,plan:plan,translationSlot:0,
        sources:const {},catalogue:const [Channel('a','节目','视频')],
        video:(_,__)=>const ColoredBox(key:ValueKey('screen'),color:Colors.black),
        onChange:(_){},onBack:(){},onSettings:(){},
      ))));
      await t.pumpAndSettle();
      final bar=t.getRect(find.byWidgetPredicate((w)=>w is Material && w.key is GlobalKey));
      final video=find.byKey(const ValueKey('screen'));
      final bounds=t.getRect(video);
      expect(bounds.size,const Size(796,446));
      final safe=WallOverlayInsets.of(t.element(video)).deflateRect(bounds);
      expect(safe.overlaps(bar),isFalse);
      for(final key in ['multiview-audio-badge','multiview-cc-lease-0']) {
        final badge=t.getRect(find.byKey(ValueKey(key)));
        expect(badge.overlaps(bar),isFalse);
        expect(safe.contains(badge.center),isTrue);
      }
    }
  });
  testWidgets('overlay keeps number, CC and sound inside curved edges without collisions', (t) async {
    // The smaller disc has room for sound and CC, but not a third badge.
    for (final edge in [104.0, 160.0]) {
      final plan=WallPlan()..fillAvailable=true;
      plan.common..shape=AuxShape.circle..size=.4..border=4;
      await t.pumpWidget(MaterialApp(home:Scaffold(body:Center(child:SizedBox.square(
        dimension:edge/.4,
        child:MultiRoomPanel(
          value:ViewingSelection(slots:['a','b'],layout:MatrixLayout.overlay,
            active:1,sound:1,full:true),
          plan:plan,autoHide:true,corner:Alignment.bottomLeft,translationSlot:1,translationEnabled:true,
          sources:const {},catalogue:const [Channel('b','正在翻译','直播')],
          video:(_,__)=>const ColoredBox(color:Colors.black),
          onChange:(_){},onBack:(){},onSettings:(){},
        ),
      )))));
      await t.pump();
      final slot=find.byKey(const ValueKey('slot-1'));
      final frame=t.getRect(slot);
      expect(frame.width,closeTo(edge,.01));
      final badges=[
        t.getRect(find.byKey(const ValueKey('multiview-cc-lease-1'))),
        t.getRect(find.byKey(const ValueKey('multiview-audio-badge'))),
      ];
      final number=find.descendant(of:slot,matching:find.text('2'));
      if(edge>120) badges.add(t.getRect(number));
      for(var i=0;i<badges.length;i++) {
        final badge=badges[i];
        for(final point in [badge.topLeft,badge.topRight,badge.bottomLeft,badge.bottomRight]) {
          expect((point-frame.center).distance,lessThanOrEqualTo(edge/2-4));
        }
        for(final other in badges.skip(i+1)) {expect(badge.overlaps(other),isFalse);}
      }
      expect(number,edge>120?findsOneWidget:findsNothing);
      expect(t.takeException(),isNull);
    }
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
