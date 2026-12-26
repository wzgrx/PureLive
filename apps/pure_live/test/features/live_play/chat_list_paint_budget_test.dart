// The chat list and the frame the flying danmaku is drawn in: a room sending
// 200 messages a second used to rebuild, lay out and repaint the whole list
// in every frame, and an off-screen list used to do it too. These count the
// list's builds; the overlay's cost is measured in
// test/shared/danmaku_overlay_test.dart.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/danmaku/chat_list.dart';
import 'package:pure_live/features/live_play/live_play_page.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/logic/room_orientation.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';

import '../../support.dart';
import 'live_play_support.dart';

final class _Room {
  new(this.services, this.danmaku);

  final AppServices services;
  final FakeDanmaku danmaku;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() async {
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pump();
}

Future<_Room> _pump(
  WidgetTester tester, {
  Size size = const Size(400, 900),
  Map<Setting<Object>, Object> settings = const {},
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  RoomOrientationChoice.clearSession();
  final services = (await tester.runAsync(testServices))!;
  await tester.runAsync(loadStrings);
  for (final entry in settings.entries) {
    await tester.runAsync(() => services.store.settings.set(entry.key, entry.value));
  }
  final previous = AppNavigator.toast;
  AppNavigator.toast = (_) {};
  addTearDown(() => AppNavigator.toast = previous);
  final platform = FakeSite(liveRoom(startedAt: DateTime.now().subtract(const Duration(minutes: 30))));
  final danmaku = FakeDanmaku();
  await tester.runAsync(() async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(SiteRegistry({platform.id: () => platform})),
          danmakuProvider.overrideWithValue(DanmakuRegistry({platform.id: () => danmaku})),
          playbackSessionFactoryProvider.overrideWithValue(({config}) => fakeSession(FakeEngine())),
        ],
        child: MaterialApp(
          theme: const LiveTheme().light,
          home: LivePlayPage(
            route: RouteArgs(
              RoutePath.kLivePlay,
              arguments: LiveRoom(platform: platform.id, roomId: '6', nick: '主播'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pump();
  danmaku.emit(const DanmakuReady());
  await _settle(tester);
  return _Room(services, danmaku);
}

Future<void> _close(WidgetTester tester, _Room room) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pump(const Duration(seconds: 5));
  await tester.runAsync(room.services.close);
}

int _sent = 0;

void _chat(FakeDanmaku danmaku, int count) {
  for (var i = 0; i < count; i++) {
    danmaku.emit(
      DanmakuReceived(
        LiveMessage(
          type: LiveMessageType.chat,
          userName: '观众${_sent % 9}',
          message: '第 $_sent 条',
          color: LiveMessageColor.white,
        ),
      ),
    );
    _sent++;
  }
}

void main() {
  testWidgets('PR330 two quiet arrivals keep their original next-frame visibility', (tester) async {
    final room = await _pump(tester);
    try {
      _chat(room.danmaku, 3);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();
      expect(find.textContaining('第 ${_sent - 1} 条', findRichText: true), findsOneWidget);
      _chat(room.danmaku, 2);
      await tester.pump();
      expect(find.textContaining('第 ${_sent - 2} 条', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('第 ${_sent - 1} 条', findRichText: true),
        findsOneWidget,
        reason: 'A quiet batch of two must not wait for a busy-room timer',
      );
    } finally {
      await _close(tester, room);
    }
  });

  testWidgets('a busy room rebuilds the list about fifteen times a second, not once a frame', (tester) async {
    final room = await _pump(tester);
    expect(find.byType(ChatList), findsOneWidget);
    var listBuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget.key == const ValueKey('live-play-chat')) {
        listBuilds++;
      }
    };
    try {
      // 60 frames at 60 Hz, five messages each: 300 messages a second.
      for (var f = 0; f < 60; f++) {
        _chat(room.danmaku, 5);
        await tester.pump(const Duration(microseconds: 16667));
      }
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    // 60 frames of messages: one slice every 66 ms is at most 21 rebuilds.
    expect(listBuilds, lessThanOrEqualTo(22), reason: 'the list keeps its own budget, not a frame a batch');
    // The batch waiting in the 66 ms slice lands on the next slice.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.textContaining('第 ${_sent - 1} 条'), findsOneWidget, reason: 'the lines still arrive');
    await _close(tester, room);
  });

  testWidgets('folded away, the list is not rebuilt; unfolded, it shows what it missed', (tester) async {
    final room = await _pump(tester, size: const Size(1280, 800), settings: {Settings.livePlayChatCollapsed: true});
    expect(find.byType(ChatList), findsOneWidget, reason: 'it keeps its place in the tree');
    var listBuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget.key == const ValueKey('live-play-chat')) {
        listBuilds++;
      }
    };
    try {
      for (var f = 0; f < 20; f++) {
        _chat(room.danmaku, 5);
        await tester.pump(const Duration(microseconds: 16667));
      }
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    expect(listBuilds, 0, reason: 'nobody looks at a folded column');
    await tester.runAsync(() => room.services.store.settings.set(Settings.livePlayChatCollapsed, false));
    // The column unfolds over 200 ms; the list shows its lines under it.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump();
    expect(find.textContaining('第 ${_sent - 1} 条'), findsOneWidget, reason: 'the lines it missed, in one batch');
    await _close(tester, room);
  });

  testWidgets('held: the way back to the bottom is a layer of its own, and the lines leave it alone', (tester) async {
    final room = await _pump(tester);
    _chat(room.danmaku, 60);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await tester.drag(find.byKey(const ValueKey('live-play-chat')), const Offset(0, 300));
    for (var f = 0; f < 3; f++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
    const button = ValueKey('live-play-new-messages');
    expect(find.byKey(button), findsOneWidget);
    expect(find.byKey(const ValueKey('live-play-new-messages-paint')), findsOneWidget, reason: 'its own layer');
    var buttonBuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget.key == button) buttonBuilds++;
    };
    try {
      for (var f = 0; f < 20; f++) {
        _chat(room.danmaku, 3);
        await tester.pump(const Duration(microseconds: 16667));
      }
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    // Only its words move: the button itself keeps its build (and the count
    // in it is what the lines change).
    expect(buttonBuilds, 0, reason: 'a batch of lines rebuilds the list, not the button');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.descendant(of: find.byKey(button), matching: find.byType(Text)), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(button), matching: find.textContaining('条新弹幕')),
      findsOneWidget,
      reason: 'the count still comes in',
    );
    await _close(tester, room);
  });

  testWidgets('another tab: the list keeps its lines, not its rebuilds', (tester) async {
    final room = await _pump(tester, size: const Size(1280, 800));
    await tester.tap(find.byType(Tab).at(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    var listBuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget.key == const ValueKey('live-play-chat')) {
        listBuilds++;
      }
    };
    try {
      for (var f = 0; f < 20; f++) {
        _chat(room.danmaku, 5);
        await tester.pump(const Duration(microseconds: 16667));
      }
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    expect(listBuilds, 0);
    await tester.tap(find.byType(Tab).at(0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.textContaining('第 ${_sent - 1} 条'), findsOneWidget);
    await _close(tester, room);
  });

  testWidgets('PR330: sustained 1-2 msg/frame stream still obeys the 15 Hz paint budget', (tester) async {
    final room = await _pump(tester);
    try {
      // Seed snapshot content and let the cooldown elapse so we start clean.
      _chat(room.danmaku, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      var listBuilds = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget.key == const ValueKey('live-play-chat')) {
          listBuilds++;
        }
      };
      try {
        // 60 frames at 60 Hz with 1-2 messages each (60-120 msg/s) used to
        // satisfy `added - _seen <= 2` every frame and bypass the 66 ms cap.
        for (var f = 0; f < 60; f++) {
          _chat(room.danmaku, f.isEven ? 1 : 2);
          await tester.pump(const Duration(microseconds: 16667));
        }
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(
        listBuilds,
        lessThanOrEqualTo(20),
        reason: 'sustained 1-2 msg/frame arrivals must obey the 66 ms paint budget (~15 Hz), not rebuild 60 times',
      );
      // Pending lines land on the next slice, and after >= 66 ms a quiet arrival
      // is still immediate.
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();
      expect(find.textContaining('第 ${_sent - 1} 条', findRichText: true), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 80));
      _chat(room.danmaku, 1);
      await tester.pump();
      expect(
        find.textContaining('第 ${_sent - 1} 条', findRichText: true),
        findsOneWidget,
        reason: 'quiet arrival after cooldown still shows on the very next frame',
      );
    } finally {
      await _close(tester, room);
    }
  });

  testWidgets('PR330: switching inactive mid-burst cancels pending flush timer cleanly', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    await tester.runAsync(loadStrings);
    final platform = FakeSite(liveRoom(startedAt: DateTime.now().subtract(const Duration(minutes: 30))));
    final danmaku = FakeDanmaku();
    final session = fakeSession(FakeEngine());
    final controller = LiveRoomController(
      room: LiveRoom(platform: platform.id, roomId: '6', nick: '主播'),
      site: platform,
      session: session,
      danmaku: danmaku,
      danmakuSupported: true,
      store: services.store,
      toast: (_) {},
      refreshInterval: Duration.zero,
      minuteLength: const Duration(seconds: 1),
    );
    final active = ValueNotifier<bool>(true);
    try {
      await tester.runAsync(controller.start);
      danmaku.emit(const DanmakuReady());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: const LiveTheme().light,
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: active,
                builder: (context, isActive, _) => ChatList(controller: controller, active: isActive),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      _chat(danmaku, 1);
      await tester.pump();
      // Trigger a throttled burst that arms the 66 ms _flush timer.
      _chat(danmaku, 5);
      await tester.pump(const Duration(microseconds: 16667));
      // Flip active true -> false before the 66 ms timer fires.
      active.value = false;
      await tester.pump();
      var listBuilds = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget.key == const ValueKey('live-play-chat')) {
          listBuilds++;
        }
      };
      try {
        // Advance past the 66 ms timer window; cancelled timer must not rebuild.
        await tester.pump(const Duration(milliseconds: 120));
        _chat(danmaku, 4);
        await tester.pump(const Duration(milliseconds: 120));
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(listBuilds, 0, reason: 'inactive chat list must cancel pending flush timer and stay quiet');
      active.value = true;
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('第 ${_sent - 1} 条', findRichText: true), findsOneWidget);
    } finally {
      active.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await tester.runAsync(session.dispose);
      await tester.runAsync(services.close);
    }
  });
}
