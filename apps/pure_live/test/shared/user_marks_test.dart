import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/danmaku/chat_feed.dart';
import 'package:pure_live/features/live_play/danmaku/chat_list.dart';
import 'package:pure_live/features/live_play/danmaku/message_panel.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/user_mark_manager.dart';
import 'package:pure_live/shared/danmaku/user_marks.dart';

import '../features/live_play/live_play_support.dart';
import '../support.dart';

const marked = MarkedChatUser(platform: 'bilibili', userId: '123', name: 'Original', style: UserMarkStyle.warm);
LiveMessage _message({String id = '123', String name = 'Renamed', bool local = false}) => LiveMessage(
  type: LiveMessageType.chat,
  userId: id,
  userName: name,
  message: 'Hello',
  color: LiveMessageColor.white,
  isLocal: local,
);
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadStrings);
  test('sender marks are scoped to platform and real id, never guessed from nicknames', () {
    final index = {marked.key: marked};
    expect(markedChatUser(index, 'bilibili', _message())?.userId, '123');
    expect(markedChatUser(index, 'huya', _message()), isNull);
    expect(markedChatUser(index, 'bilibili', _message(id: '999', name: 'Original')), isNull);
    expect(markedChatUser(index, 'bilibili', _message(id: '0')), isNull);
    expect(markedChatUser(index, 'bilibili', _message(local: true)), isNull);
  });

  for (final showName in [true, false]) {
    testWidgets('chat keeps its visible sender marker with names=$showName', (tester) async {
      final message = _message();
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Scaffold(
            body: ChatLineView(line: ChatLine.chat(message), userMark: marked, showName: showName),
          ),
        ),
      );
      expect(find.textContaining('★', findRichText: true), findsWidgets);
      expect(find.textContaining('Hello', findRichText: true), findsWidgets);
      expect(message.message, 'Hello', reason: 'presentation must not mutate copying or retraction identity');
      expect(message.userId, '123');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('flying marks change appearance without changing the actionable message', (tester) async {
    final messages = StreamController<LiveMessage>.broadcast(sync: true);
    final retractions = StreamController<LiveRetraction>.broadcast(sync: true);
    addTearDown(messages.close);
    addTearDown(retractions.close);
    const key = ValueKey('marked-overlay');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 400,
          height: 300,
          child: DanmakuOverlay(
            key: key,
            messages: messages.stream,
            retractions: retractions.stream,
            look: const DanmakuLook(),
            markedUserColor: (message) => message.userId == '123' ? Colors.amber : null,
          ),
        ),
      ),
    );
    final one = _message();
    final two = _message(id: '999');
    messages
      ..add(one)
      ..add(two);
    await tester.pump();
    final state = tester.state<DanmakuOverlayState>(find.byKey(key));
    expect(state.rectOf(one)!.width, greaterThan(state.rectOf(two)!.width));
    expect(state.messageAt(state.rectOf(one)!.center), same(one));
    expect(state.lastTextStyle?.color, isNotNull);
    retractions.add(const LiveRetraction.user('123'));
    await tester.pump();
    expect(state.rectOf(one), isNull);
    expect(state.rectOf(two), isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cached chat rows update on mark changes without changing the underlying messages', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final session = fakeSession(FakeEngine());
    final danmaku = FakeDanmaku();
    final controller = LiveRoomController(
      room: liveRoom(),
      site: FakeSite(liveRoom()),
      session: session,
      danmaku: danmaku,
      danmakuSupported: true,
      store: services.store,
      refreshInterval: Duration.zero,
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await tester.runAsync(session.dispose);
      await tester.runAsync(services.close);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          home: Scaffold(body: ChatList(controller: controller)),
        ),
      ),
    );
    await tester.runAsync(controller.start);
    await _settle(tester);
    expect(danmaku.connects, isNotEmpty);
    final message = _message();
    danmaku.emit(DanmakuReceived(message));
    await _settle(tester);
    expect(
      controller.chat.lines.where((line) => line.message?.userId == message.userId),
      isNotEmpty,
      reason: 'the message must enter the real feed before its row cache is checked',
    );
    Finder row() =>
        find.byWidgetPredicate((widget) => widget is ChatLineView && widget.line.message?.userId == message.userId);
    expect(tester.widget<ChatLineView>(row()).userMark, isNull);
    await tester.runAsync(() => services.store.roomTools.setUserMark(marked));
    await _settle(tester);
    expect(tester.widget<ChatLineView>(row()).userMark?.userId, '123');
    await tester.runAsync(() => services.store.roomTools.removeUserMark('bilibili', '123'));
    await _settle(tester);
    expect(tester.widget<ChatLineView>(row()).userMark, isNull);
    expect(message.message, 'Hello');
    expect(tester.takeException(), isNull);
  });

  testWidgets('message panel marks and unmarks a stable sender without requiring an ambient provider', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final session = fakeSession(FakeEngine());
    final controller = LiveRoomController(
      room: liveRoom(),
      site: FakeSite(liveRoom()),
      session: session,
      danmaku: FakeDanmaku(),
      danmakuSupported: true,
      store: services.store,
      refreshInterval: Duration.zero,
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await tester.runAsync(session.dispose);
      await tester.runAsync(services.close);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RoomMessagePanel(controller: controller, message: _message(), onClose: () {}),
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('live-play-mark-user')));
    await _settle(tester);
    expect((await tester.runAsync(services.store.roomTools.markedUsers))!.single.userId, '123');
    expect(find.text('取消标记'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('live-play-mark-user')));
    await _settle(tester);
    expect(await tester.runAsync(services.store.roomTools.markedUsers), isEmpty);
  });

  testWidgets('manager edits mark style and removes the stored identity independently of user blocks', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    await tester.runAsync(() async {
      await services.store.roomTools.setUserMark(marked);
      await services.store.blockLists.add(BlockKind.user, 'Original');
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  TextButton(onPressed: () => showUserMarkManager(context), child: const Text('Manage')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Manage'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('user-mark-actions-bilibili:123')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('标记样式'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('user-mark-style-cool')));
    await _settle(tester);
    expect((await tester.runAsync(services.store.roomTools.markedUsers))!.single.style, UserMarkStyle.cool);
    await tester.tap(find.byKey(const ValueKey('user-mark-actions-bilibili:123')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消标记'));
    await _settle(tester);
    expect(await tester.runAsync(services.store.roomTools.markedUsers), isEmpty);
    expect(await tester.runAsync(() => services.store.blockLists.list(BlockKind.user)), ['Original']);
  });
}
