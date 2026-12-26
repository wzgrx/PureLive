import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/widgets/cell_danmaku.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/portrait_chat_overlay.dart';
import 'package:pure_live/shared/danmaku/styled_danmaku_overlay.dart';

Finder _listText(String text) => find.textContaining(text, findRichText: true);

LiveMessage _message(int id) => LiveMessage(
  type: LiveMessageType.chat,
  userName: '观众',
  userId: '$id',
  messageId: '$id',
  message: '消息$id',
  color: LiveMessageColor.white,
);

void main() {
  late StreamController<LiveMessage> messages;
  late StreamController<LiveRetraction> retractions;
  late GlobalKey<StyledDanmakuOverlayState> key;
  setUp(() {
    messages = StreamController.broadcast(sync: true);
    retractions = StreamController.broadcast(sync: true);
    key = GlobalKey();
  });
  tearDown(() async {
    await messages.close();
    await retractions.close();
  });
  Future<void> show(
    WidgetTester tester, {
    DanmakuLook look = const DanmakuLook(),
    bool legacy = false,
    bool running = true,
    bool ticking = true,
    bool visible = true,
    double topClearance = 0,
    Stream<LiveMessage>? source,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: const LiveTheme().dark,
        home: TickerMode(
          enabled: ticking,
          child: StyledDanmakuOverlay(
            key: key,
            messages: source ?? messages.stream,
            retractions: retractions.stream,
            look: look,
            legacyStacked: legacy,
            running: running,
            visible: visible,
            topClearance: topClearance,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) => tester.pumpWidget(const SizedBox.shrink());

  testWidgets('default is only the existing renderer; combined styles share one single-subscription input', (
    tester,
  ) async {
    final single = StreamController<LiveMessage>(sync: true);
    await show(tester, source: single.stream);
    expect(find.byType(PortraitChatOverlay), findsNothing);
    single.add(_message(1));
    await tester.pump();
    expect(tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay)).flyingCount, 1);
    await show(tester, source: single.stream, look: const DanmakuLook(topEnabled: true, listEnabled: true));
    single.add(_message(2));
    await tester.pump();
    expect(_listText('消息2'), findsOneWidget);
    expect(tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay)).flyingCount, greaterThanOrEqualTo(1));
    expect(tester.takeException(), isNull);
    await close(tester);
    // Start the source's asynchronous close in the real event envelope;
    // awaiting its done future in FakeAsync strands later pump futures.
    await tester.runAsync(single.close);
  });

  testWidgets('legacy portrait remains exclusive and keeps eight seconds despite the new three-second setting', (
    tester,
  ) async {
    await show(
      tester,
      legacy: true,
      look: const DanmakuLook(topEnabled: true, bottomEnabled: true, listEnabled: true, fixedSeconds: 3),
    );
    expect(find.byType(DanmakuOverlay), findsNothing);
    messages.add(_message(1));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(_listText('消息1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(_listText('消息1'), findsNothing);
    await close(tester);
  });

  testWidgets('combined list uses its bounded rows and configurable lifetime', (tester) async {
    await show(tester, look: const DanmakuLook(scrollEnabled: false, listEnabled: true, listRows: 2, fixedSeconds: 3));
    messages
      ..add(_message(1))
      ..add(_message(2))
      ..add(_message(3));
    await tester.pump();
    expect(tester.state<PortraitChatOverlayState>(find.byType(PortraitChatOverlay)).visibleCount, 2);
    expect(_listText('消息1'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    expect(tester.state<PortraitChatOverlayState>(find.byType(PortraitChatOverlay)).visibleCount, 0);
    await close(tester);
  });

  testWidgets('list freezes under pause and ancestor TickerMode and drops remote arrivals', (tester) async {
    const look = DanmakuLook(scrollEnabled: false, listEnabled: true, fixedSeconds: 3);
    await show(tester, look: look);
    messages.add(_message(1));
    await tester.pump();
    await show(tester, look: look, running: false);
    messages.add(_message(2));
    await tester.pump(const Duration(seconds: 5));
    expect(_listText('消息1'), findsOneWidget);
    expect(_listText('消息2'), findsNothing);
    await show(tester, look: look, ticking: false);
    await tester.pump(const Duration(seconds: 5));
    expect(_listText('消息1'), findsOneWidget);
    await show(tester, look: look);
    await tester.pump(const Duration(seconds: 4));
    expect(_listText('消息1'), findsNothing);
    await close(tester);
  });

  testWidgets('list hit testing is transformed to the shared player coordinates and pin holds the same message', (
    tester,
  ) async {
    await show(tester, look: const DanmakuLook(scrollEnabled: false, listEnabled: true, fixedSeconds: 3));
    final message = _message(1);
    messages.add(message);
    await tester.pump();
    final root = tester.renderObject<RenderBox>(find.byType(StyledDanmakuOverlay));
    final point = root.globalToLocal(tester.getCenter(_listText('消息1')));
    expect(key.currentState!.messageAt(point), same(message));
    expect(key.currentState!.pinAt(point), same(message));
    await tester.pump(const Duration(seconds: 5));
    expect(_listText('消息1'), findsOneWidget);
    key.currentState!.unpin();
    retractions.add(const LiveRetraction.message('1'));
    await tester.pump();
    expect(_listText('消息1'), findsNothing);
    await close(tester);
  });

  testWidgets('a replaced room and master hide clear every style without retaining old stream messages', (
    tester,
  ) async {
    final other = StreamController<LiveMessage>(sync: true);
    const look = DanmakuLook(topEnabled: true, listEnabled: true);
    await show(tester, look: look);
    messages.add(_message(1));
    await tester.pump();
    await show(tester, look: look, source: other.stream);
    messages.add(_message(2));
    other.add(_message(3));
    await tester.pump();
    expect(_listText('消息1'), findsNothing);
    expect(_listText('消息2'), findsNothing);
    expect(_listText('消息3'), findsOneWidget);
    await show(tester, look: look, source: other.stream, visible: false);
    expect(tester.state<PortraitChatOverlayState>(find.byType(PortraitChatOverlay)).visibleCount, 0);
    expect(tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay)).flyingCount, 0);
    await close(tester);
    // Start the source's asynchronous close in the real event envelope;
    // awaiting its done future in FakeAsync strands later pump futures.
    await tester.runAsync(other.close);
  });

  test('compact multiview typography preserves every independent style option', () {
    const base = DanmakuLook(
      scrollEnabled: false,
      reverse: true,
      topEnabled: true,
      bottomEnabled: true,
      listEnabled: true,
      fixedSeconds: 13,
      listRows: 2,
    );
    final compact = multiviewOverlayDanmakuLook(base, const Size(100, 60));
    expect(compact.fontSize, lessThanOrEqualTo(base.fontSize));
    expect(compact.scrollEnabled, isFalse);
    expect(compact.reverse, isTrue);
    expect(compact.topEnabled, isTrue);
    expect(compact.bottomEnabled, isTrue);
    expect(compact.listEnabled, isTrue);
    expect(compact.fixedSeconds, 13);
    expect(compact.listRows, 2);
  });

  testWidgets('332 simultaneous scroll + top + bottom + list keeps fixed rows clear of list and switches direction', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(800, 480)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const allStyles = DanmakuLook(topEnabled: true, bottomEnabled: true, listEnabled: true, listRows: 3);
    await show(tester, look: allStyles);
    messages.add(_message(1));
    await tester.pump();
    final overlay = tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay));
    final list = tester.state<PortraitChatOverlayState>(find.byType(PortraitChatOverlay));
    expect(overlay.flyingCount, 3, reason: 'scroll + top + bottom copies coexist');
    expect(list.visibleCount, 1, reason: 'recent list receives the same message');
    final rects = overlay.debugFlying.map((entry) => entry.$2).toList();
    // Scrolling copy must not overlap either fixed lane.
    for (var i = 0; i < rects.length; i++) {
      for (var j = i + 1; j < rects.length; j++) {
        expect(rects[i].overlaps(rects[j]), isFalse, reason: 'combined styles must keep distinct lanes');
      }
    }
    // Bottom-fixed copy stays clear above the recent-list row.
    final listRowBox = tester.getRect(_listText('消息1'));
    final bottomFixed = rects.reduce((a, b) => a.bottom > b.bottom ? a : b);
    expect(bottomFixed.bottom, lessThanOrEqualTo(listRowBox.top + 1));

    // Runtime direction toggle R->L to L->R clears scrolling copy while keeping fixed copies intact.
    await show(tester, look: allStyles.copyWith(reverse: true));
    expect(overlay.flyingCount, 2, reason: 'only scrolling copy clears on direction flip; top & bottom stay');
    messages.add(_message(2));
    await tester.pump();
    final reversedScrolling = overlay.debugFlying.where((entry) => entry.$2.right <= 1).toList();
    expect(reversedScrolling, hasLength(1), reason: 'new scrolling copy enters from left edge (L->R)');
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('RM-088: topClearance keeps flying danmaku lanes safely below top player bar', (tester) async {
    tester.view
      ..physicalSize = const Size(800, 480)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await show(tester, topClearance: 64, look: const DanmakuLook(topEnabled: true));
    messages.add(_message(1));
    await tester.pump();
    final overlay = tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay));
    expect(overlay.flyingCount, 2);
    for (final (_, rect) in overlay.debugFlying) {
      expect(rect.top, greaterThanOrEqualTo(64), reason: 'must clear top bar icons');
    }
    await close(tester);
  });
}
