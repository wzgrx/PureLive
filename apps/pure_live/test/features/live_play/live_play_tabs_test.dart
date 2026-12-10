// The room's four tabs of U.2e (docs/A-界面设计/A08-弹幕界面/A08.1-弹幕列表和弹幕设置页/README.md): the chat
// list's states, super chats, the settings tab and the block list.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/danmaku/super_chats.dart';
import 'package:pure_live/features/live_play/live_play_page.dart';
import 'package:pure_live/features/live_play/logic/room_orientation.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/danmaku/block_manager.dart';
import 'package:pure_live/shared/danmaku/chat_list_settings.dart';

import '../../support.dart';
import 'live_play_support.dart';

/// A danmaku server that does not answer.
final class _SilentDanmaku implements DanmakuConnection {
  final StreamController<DanmakuEvent> _events = StreamController.broadcast(sync: true);

  /// Connection attempts.
  int connects = 0;

  @override
  DanmakuStatus status = DanmakuStatus.idle;

  @override
  Stream<DanmakuEvent> get events => _events.stream;

  @override
  bool get isConnected => false;

  @override
  Duration get heartbeatInterval => Duration.zero;

  @override
  Future<void> connect(Object? args) {
    connects++;
    status = DanmakuStatus.connecting;
    return Completer<void>().future;
  }

  @override
  void heartbeat() {}

  @override
  Future<void> close() async => status = DanmakuStatus.idle;
}

/// Douyin: no super chats (3.x).
class _DouyinSite extends FakeSite {
  new(super.room);

  @override
  String get id => SiteIds.douyin;
}

final class _Room {
  new(this.services, this.danmaku);

  final AppServices services;
  final DanmakuConnection danmaku;
}

Future<_Room> _pump(
  WidgetTester tester, {
  FakeSite? site,
  double width = 400,
  double height = 900,
  DanmakuConnection? danmaku,
  bool danmakuSupported = true,
  Future<void> Function(LiveStore store)? before,
}) async {
  tester.view
    ..physicalSize = Size(width, height)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  RoomOrientationChoice.clearSession();
  final services = (await tester.runAsync(testServices))!;
  await tester.runAsync(loadStrings);
  if (before != null) await tester.runAsync(() => before(services.store));
  final previous = AppNavigator.toast;
  AppNavigator.toast = (_) {};
  addTearDown(() => AppNavigator.toast = previous);
  final platform = site ?? FakeSite(liveRoom(startedAt: DateTime.now().subtract(const Duration(minutes: 30))));
  final connection = danmaku ?? FakeDanmaku();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appServicesProvider.overrideWithValue(services),
        sitesProvider.overrideWithValue(SiteRegistry({platform.id: () => platform})),
        danmakuProvider.overrideWithValue(DanmakuRegistry({if (danmakuSupported) platform.id: () => connection})),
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
  await _settle(tester);
  return _Room(services, connection);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

Future<void> _close(WidgetTester tester, _Room room) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  await tester.pump(const Duration(seconds: 5));
  await tester.runAsync(room.services.close);
}

Finder _in(String key, Finder finder) => find.descendant(of: find.byKey(ValueKey(key)), matching: finder);

/// [texts] found, top to bottom.
List<String> _topDown(WidgetTester tester, List<String> texts) {
  final found = [
    for (final text in texts)
      if (find.text(text).evaluate().isNotEmpty) text,
  ]..sort((a, b) => tester.getTopLeft(find.text(a).first).dy.compareTo(tester.getTopLeft(find.text(b).first).dy));
  return found;
}

LiveSuperChatMessage _superChat(String name, int price, String top, String bottom, DateTime start, Duration left) =>
    LiveSuperChatMessage(
      userName: name,
      face: '',
      message: '$name 的留言',
      price: price,
      startTime: start,
      endTime: start.add(left),
      backgroundColor: top,
      backgroundBottomColor: bottom,
    );

void main() {
  group('chat list states (c2, c3)', () {
    testWidgets('connecting says so in the middle; the timeout offers to reconnect', (tester) async {
      final danmaku = _SilentDanmaku();
      final room = await _pump(tester, danmaku: danmaku);
      expect(find.byKey(const ValueKey('live-play-chat-connecting')), findsOneWidget);
      expect(_in('live-play-chat-connecting', find.text('开始连接弹幕服务器')), findsOneWidget);
      await tester.pump(const Duration(seconds: 31));
      await tester.pump();
      expect(find.byKey(const ValueKey('live-play-chat-timeout')), findsOneWidget);
      expect(find.text('弹幕服务器连接超时'), findsOneWidget);
      expect(find.text('已自动释放，可以重新连接'), findsOneWidget);
      await tester.tap(find.text('重新连接'));
      await tester.pump();
      expect(danmaku.connects, 2);
      expect(find.byKey(const ValueKey('live-play-chat-connecting')), findsOneWidget);
      // The second attempt times out as well before the room closes.
      await tester.pump(const Duration(seconds: 31));
      await _close(tester, room);
    });

    testWidgets('connected and quiet, then the first message brings the list (U.2a labels)', (tester) async {
      final room = await _pump(tester);
      expect(find.text('还没有弹幕'), findsOneWidget);
      expect(find.text('弹幕服务器连接正常，新弹幕会显示在这里'), findsOneWidget);
      (room.danmaku as FakeDanmaku).chat('前排', user: '星河');
      await tester.pump();
      // A batch that arrived with another in the same frame shows in the next
      // slice (66 ms), not twice in one frame.
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('还没有弹幕'), findsNothing);
      expect(find.byKey(const ValueKey('live-play-system-line')), findsWidgets);
      expect(find.byKey(const ValueKey('live-play-chat-line')), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('a platform without danmaku says so; the other tabs still work', (tester) async {
      final room = await _pump(tester, danmakuSupported: false);
      expect(find.text('哔哩哔哩的直播间没有弹幕'), findsOneWidget);
      expect(find.text('醒目留言、弹幕设置、屏蔽管理照常可用'), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('display off: the hint and a button that turns it back on', (tester) async {
      final room = await _pump(tester, before: (store) => store.settings.set(Settings.enableDanmakuDisplay, false));
      expect(find.text('全局弹幕显示已关闭'), findsOneWidget);
      expect(find.text('仍可切换到“弹幕设置”调整主播放器和小窗弹幕。'), findsOneWidget);
      await tester.tap(find.text('开启弹幕显示'));
      await _settle(tester);
      expect(room.services.store.settings.get(Settings.enableDanmakuDisplay), isTrue);
      expect(find.text('全局弹幕显示已关闭'), findsNothing);
      await _close(tester, room);
    });

    testWidgets('"N 条新弹幕" uses the ink on the primary colour (c4)', (tester) async {
      final room = await _pump(tester, height: 600);
      final danmaku = room.danmaku as FakeDanmaku;
      for (var i = 0; i < 30; i++) {
        danmaku.chat('第 $i 条');
      }
      // A busy room's lines come in one batch, in the next slice (66 ms).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await tester.drag(find.byKey(const ValueKey('live-play-chat')), const Offset(0, 300));
      await tester.pump();
      danmaku.chat('新的');
      await tester.pump();
      final button = tester.widget<FilledButton>(find.byKey(const ValueKey('live-play-new-messages')));
      final scheme = Theme.of(tester.element(find.byType(LivePlayPage))).colorScheme;
      expect(button.style?.foregroundColor?.resolve({}), scheme.onPrimary);
      await _close(tester, room);
    });
  });

  group('super chats (c5-c7)', () {
    testWidgets('issue #16: show and hide expired history, with an ended label', (tester) async {
      await tester.runAsync(loadStrings);
      final now = DateTime(2026, 10, 23, 12);
      final ended = _superChat(
        '历史观众',
        30,
        '#EDF5FF',
        '#2A60B2',
        now.subtract(const Duration(minutes: 2)),
        const Duration(minutes: 1),
      );
      final active = _superChat(
        '当前观众',
        30,
        '#EDF5FF',
        '#2A60B2',
        now.subtract(const Duration(seconds: 10)),
        const Duration(minutes: 1),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Scaffold(
            body: SuperChatList(messages: [active], history: [ended, active], now: () => now),
          ),
        ),
      );
      expect(find.text('当前观众'), findsOneWidget);
      expect(find.text('历史观众'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('super-chat-history-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('历史观众'), findsOneWidget);
      expect(
        find.text('当前观众'),
        findsNothing,
        reason: 'history opens past cards immediately, without repeating active cards',
      );
      expect(find.text('已结束'), findsOneWidget);
      expect(find.text('返回当前留言'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('super-chat-history-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('历史观众'), findsNothing);
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Scaffold(
            body: SuperChatList(
              messages: const [],
              history: [ended, active],
              now: () => now.add(const Duration(minutes: 2)),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('super-chat-history-toggle')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('super-chat-history-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('已结束'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Scaffold(
            body: SuperChatList(messages: [active], history: [active], now: () => now),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('super-chat-history-toggle')),
        findsNothing,
        reason: 'current cards alone do not advertise unavailable older history',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('newest first, ink by contrast, no shadow, one shared clock', (tester) async {
      final now = DateTime.now();
      final site = FakeSite(liveRoom())
        ..superChats = [
          _superChat(
            '清欢',
            50,
            '#DBFFFD',
            '#427D9E',
            now.subtract(const Duration(seconds: 30)),
            const Duration(minutes: 1),
          ),
          _superChat(
            '星河',
            30,
            '#EDF5FF',
            '#2A60B2',
            now.subtract(const Duration(seconds: 20)),
            const Duration(minutes: 2),
          ),
          _superChat(
            '夜猫子',
            100,
            '#FFF1C5',
            '#E2B52B',
            now.subtract(const Duration(seconds: 10)),
            const Duration(minutes: 5),
          ),
        ];
      final room = await _pump(tester, site: site);
      await tester.tap(_in('live-play-tabs', find.text('醒目留言')));
      await tester.pumpAndSettle();
      expect(_topDown(tester, ['夜猫子', '星河', '清欢']), ['夜猫子', '星河', '清欢']);
      // The ￥100 gold takes dark ink (3.x: white at 1.9:1).
      final body = tester.widget<SelectableText>(
        find.descendant(of: find.byKey(const ValueKey('super-chat-body')).first, matching: find.byType(SelectableText)),
      );
      expect(body.style?.color, InkOnColor.ink);
      for (final element in find.byKey(const ValueKey('super-chat-card')).evaluate()) {
        final decoration = (element.widget as DecoratedBox).decoration as BoxDecoration;
        expect(decoration.boxShadow, isNull);
      }
      expect(find.byKey(const ValueKey('super-chat-time')), findsNWidgets(3));
      expect(find.text('SC'), findsNWidgets(3));
      await _close(tester, room);
    });

    testWidgets('a platform without super chats says so (c7)', (tester) async {
      final room = await _pump(tester, site: _DouyinSite(liveRoom()));
      await tester.tap(_in('live-play-tabs', find.text('醒目留言')));
      await tester.pumpAndSettle();
      expect(find.text('暂无醒目留言'), findsOneWidget);
      expect(find.text('抖音的直播间没有醒目留言。'), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('D07.2: CHZZK, YouTube and the other new ones have super chats; empty, they say "会显示在这里"', (
      tester,
    ) async {
      for (final id in [SiteIds.chzzk, SiteIds.youtube, SiteIds.kick, SiteIds.sixRoom]) {
        final room = await _pump(tester, site: FakeSite(liveRoom())..siteId = id);
        await tester.tap(_in('live-play-tabs', find.text('醒目留言')));
        await tester.pumpAndSettle();
        expect(find.text('暂无醒目留言'), findsOneWidget, reason: id);
        expect(find.text('当前直播间的付费留言会显示在这里。'), findsOneWidget, reason: id);
        expect(find.textContaining('没有醒目留言'), findsNothing, reason: id);
        await _close(tester, room);
      }
    });

    testWidgets('a narrow column stacks the head (3.x, under 280)', (tester) async {
      final now = DateTime(2026, 10, 1, 21);
      final superChat = _superChat('夜猫子', 100, '#FFF1C5', '#E2B52B', now, const Duration(minutes: 4, seconds: 36));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 290,
              child: SuperChatList(messages: [superChat], now: () => now),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('super-chat-head-stacked')), findsOneWidget);
      expect(find.text('04:36'), findsOneWidget);
      expect(superChatRemaining(superChat, now.add(const Duration(minutes: 5))), '00:00');
    });
  });

  group('3-tab danmaku settings sheet (RM-057, RM-068, RM-073..RM-087)', () {
    Future<void> openDanmakuSheet(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('chat-panel-danmaku-settings')));
      await tester.pumpAndSettle();
    }

    testWidgets('2-tab ChatPanel opens 3-tab Danmaku Sheet; PiP drill-in keeps units and color/toggle rules', (
      tester,
    ) async {
      final room = await _pump(tester, height: 1400);
      expect(_in('live-play-tabs', find.text('弹幕设置')), findsNothing);
      expect(_in('live-play-tabs', find.text('屏蔽管理')), findsNothing);
      await openDanmakuSheet(tester);
      final panel = find.byKey(const ValueKey('panel-danmaku'));
      expect(panel, findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-live-preview')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-preset-strip')), findsOneWidget);
      // Tab 3 -> PiP accordion -> drill-in sub-view keeps units and original-color gate.
      await tester.tap(find.byKey(const ValueKey('danmaku-tab-advanced')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('danmaku-adv-chat-list')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-adv-pip')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('danmaku-adv-toggle-pip')));
      await tester.tap(find.byKey(const ValueKey('danmaku-adv-toggle-pip')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('danmaku-pip-details-entry')));
      await tester.tap(find.byKey(const ValueKey('danmaku-pip-details-entry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('danmaku-value-pipFontSize')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('danmaku-value-pipFontSize'))).data, '12.0 px');
      expect(tester.widget<Text>(find.byKey(const ValueKey('danmaku-value-pipSpeed'))).data, '90 px/s');
      expect(tester.widget<Text>(find.byKey(const ValueKey('danmaku-value-pipInterval'))).data, '0.35 秒');
      final colour = find.ancestor(
        of: find.byKey(const ValueKey('danmaku-setting-pipColor')),
        matching: find.byType(InkWell),
      );
      expect(tester.widget<InkWell>(colour.first).onTap, isNull);
      await tester.tap(find.byKey(const ValueKey('danmaku-switch-pipOriginalColor')));
      await _settle(tester);
      expect(tester.widget<InkWell>(colour.first).onTap, isNotNull);
      // Mini window danmaku off folds the rest away (3.x).
      await tester.tap(find.byKey(const ValueKey('danmaku-switch-pip')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('danmaku-setting-pipFontSize')), findsNothing);
      expect(room.services.store.settings.get(Settings.enablePipDanmaku), isFalse);
      await _close(tester, room);
    });

    testWidgets("the picture's danmaku settings panel ends with the chat list and PiP accordions (E1 A)", (
      tester,
    ) async {
      final room = await _pump(tester, height: 1400);
      await tester.tap(find.byKey(const ValueKey('live-play-danmaku-settings')));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('panel-danmaku'));
      await tester.tap(find.descendant(of: panel, matching: find.byKey(const ValueKey('danmaku-tab-advanced'))));
      await tester.pumpAndSettle();
      expect(find.descendant(of: panel, matching: find.byKey(const ValueKey('danmaku-adv-chat-list'))), findsOneWidget);
      expect(find.descendant(of: panel, matching: find.byKey(const ValueKey('danmaku-adv-pip'))), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('A08.12: the 3-tab sheet exposes flying-gift toggle in Tab 2 and list gift toggles in Tab 3', (
      tester,
    ) async {
      final room = await _pump(tester, height: 1600);
      await openDanmakuSheet(tester);
      final panel = find.byKey(const ValueKey('panel-danmaku'));
      await tester.tap(find.descendant(of: panel, matching: find.byKey(const ValueKey('danmaku-tab-filter'))));
      await tester.pumpAndSettle();
      final showGifts = find.descendant(of: panel, matching: find.byKey(const ValueKey('danmaku-switch-showGifts')));
      await tester.ensureVisible(showGifts);
      await tester.tap(showGifts);
      await _settle(tester);
      expect(room.services.store.settings.get(Settings.danmakuShowGifts), isTrue);

      await tester.tap(find.descendant(of: panel, matching: find.byKey(const ValueKey('danmaku-tab-advanced'))));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('danmaku-adv-toggle-chat-list')));
      await tester.tap(find.byKey(const ValueKey('danmaku-adv-toggle-chat-list')));
      await tester.pumpAndSettle();
      expect(_topDown(tester, ['在聊天列表显示礼物', '只显示值钱的礼物', '礼物价值换算成元']), ['在聊天列表显示礼物', '只显示值钱的礼物', '礼物价值换算成元']);
      await _close(tester, room);
    });

    testWidgets('A08.15: Tab 3 chat-list accordion has "列表文字大小" and "行间距"', (tester) async {
      final room = await _pump(tester, height: 1600);
      await openDanmakuSheet(tester);
      final panel = find.byKey(const ValueKey('panel-danmaku'));
      await tester.tap(find.descendant(of: panel, matching: find.byKey(const ValueKey('danmaku-tab-advanced'))));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('danmaku-adv-toggle-chat-list')));
      await tester.tap(find.byKey(const ValueKey('danmaku-adv-toggle-chat-list')));
      await tester.pumpAndSettle();
      const expected = ['列表文字大小', '行间距', '显示用户名'];
      expect(_topDown(tester, expected), expected);
      await tester.ensureVisible(find.text('紧密'));
      await tester.tap(find.text('紧密'));
      await _settle(tester);
      expect(room.services.store.settings.get(Settings.danmakuListLineSpacing), 'compact');
      final spacing = find.descendant(of: panel, matching: find.byKey(const ValueKey('danmaku-list-spacing')));
      expect(tester.widget<SegmentedButton<ChatSpacing>>(spacing).selected, {ChatSpacing.compact});
      await _close(tester, room);
    });
  });

  testWidgets('D07.2: "上舰和开会员进醒目留言" is on, after the gift rows, inside Tab 3 chat-list accordion', (tester) async {
    final room = await _pump(tester, height: 1600);
    await tester.tap(find.byKey(const ValueKey('chat-panel-danmaku-settings')));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('panel-danmaku'));
    await tester.tap(find.descendant(of: panel, matching: find.byKey(const ValueKey('danmaku-tab-advanced'))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('danmaku-adv-toggle-chat-list')));
    await tester.tap(find.byKey(const ValueKey('danmaku-adv-toggle-chat-list')));
    await tester.pumpAndSettle();
    const expected = ['在聊天列表显示礼物', '只显示值钱的礼物', '礼物价值换算成元', '上舰和开会员进醒目留言'];
    expect(_topDown(tester, expected), expected);
    final sw = find.descendant(of: panel, matching: find.byKey(const ValueKey('danmaku-switch-membershipCards')));
    expect(tester.widget<Switch>(sw).value, isTrue, reason: 'on by default (D-040)');
    await tester.ensureVisible(sw);
    await tester.tap(sw);
    await _settle(tester);
    expect(room.services.store.settings.get(Settings.superChatIncludesMembership), isFalse);
    expect(tester.widget<Switch>(sw).value, isFalse);
    await _close(tester, room);
  });

  group('block list (c11-c16, E3, E4, RM-083..086)', () {
    Future<LiveStore> host(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(400, 2000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      await tester.runAsync(loadStrings);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: const LiveTheme().light,
            home: const Scaffold(body: DanmakuBlockManager()),
          ),
        ),
      );
      await _settle(tester);
      return services.store;
    }

    testWidgets('unified top card first, then keyword add and filters; similarity sliders auto-collapse', (
      tester,
    ) async {
      await host(tester);
      expect(_topDown(tester, ['标记用户', '已添加0个关键词', '已屏蔽用户（0）', '弹幕关键词屏蔽', '平台弹幕过滤', '相似弹幕过滤']), [
        '标记用户',
        '已添加0个关键词',
        '已屏蔽用户（0）',
        '弹幕关键词屏蔽',
        '平台弹幕过滤',
        '相似弹幕过滤',
      ]);
      await tester.tap(find.byKey(const ValueKey('block-manage-keyword')));
      await _settle(tester);
      expect(find.text('暂无屏蔽关键词'), findsOneWidget);
      expect(findWords('添加关键词后，包含该内容的弹幕将被自动过滤'), findsOneWidget);
      await tester.tap(find.byType(DialogCancelButton));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('block-manage-user')));
      await _settle(tester);
      expect(find.text('还没有屏蔽的用户；长按弹幕可屏蔽发送者'), findsOneWidget);
      await tester.tap(find.byType(DialogCancelButton));
      await _settle(tester);
      // RM-086: dependent similarity sliders auto-collapse while the filter is off and appear when enabled.
      expect(find.byKey(const ValueKey('danmaku-slider-similarityThreshold')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('danmaku-switch-similarity')));
      await _settle(tester);
      final slider = tester.widget<Slider>(find.byKey(const ValueKey('danmaku-slider-similarityThreshold')));
      expect(slider.onChanged, isNotNull);
    });

    testWidgets('add, a duplicate is said under the field and kept; remove with undo', (tester) async {
      final store = await host(tester);
      await tester.enterText(find.byKey(const ValueKey('live-play-block-input')), '剧透');
      await tester.tap(find.byKey(const ValueKey('live-play-block-add')));
      await _settle(tester);
      expect(await tester.runAsync(() => store.blockLists.list(BlockKind.keyword)), ['剧透']);
      expect(find.byKey(const ValueKey('block-manage-keyword')), findsOneWidget);
      expect(find.text('已添加1个关键词'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('live-play-block-input')), '剧透');
      await tester.tap(find.byKey(const ValueKey('live-play-block-add')));
      await _settle(tester);
      expect(find.text('“剧透”已经在屏蔽列表里'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('live-play-block-input'))).controller?.text, '剧透');

      await tester.tap(find.byKey(const ValueKey('block-manage-keyword')));
      await _settle(tester);
      // Only the × removes (a 48-high target), and it can be undone.
      expect(tester.getSize(find.byKey(const ValueKey('block-entry-remove-keyword-剧透'))).height, 48);
      await tester.tap(find.text('剧透').last);
      await _settle(tester);
      expect(await tester.runAsync(() => store.blockLists.list(BlockKind.keyword)), ['剧透']);
      await tester.tap(find.byKey(const ValueKey('block-entry-remove-keyword-剧透')));
      await _settle(tester);
      expect(await tester.runAsync(() => store.blockLists.list(BlockKind.keyword)), isEmpty);
      expect(find.text('已移除“剧透”'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('撤销'));
      await _settle(tester);
      expect(await tester.runAsync(() => store.blockLists.list(BlockKind.keyword)), ['剧透']);
      await tester.tap(find.byType(DialogCancelButton));
      await _settle(tester);
    });
  });

  group('wide and landscape (c17)', () {
    testWidgets('1280 x 800 puts the tabs in the right column; a phone held sideways only the list', (tester) async {
      final wide = await _pump(tester, width: 1280, height: 800);
      expect(find.byKey(const ValueKey('live-play-desktop-split')), findsOneWidget);
      final tabs = tester.getRect(find.byKey(const ValueKey('live-play-tabs')));
      expect(tabs.left, greaterThan(640));
      await _close(tester, wide);

      // A07.17 c2: the phone's column is the chat list alone.
      final phone = await _pump(tester, width: 852, height: 393);
      expect(find.byKey(const ValueKey('live-play-phone-landscape')), findsOneWidget);
      expect(find.byKey(const ValueKey('live-play-tabs')), findsNothing);
      expect(tester.getRect(find.byKey(const ValueKey('live-play-landscape-chat'))).left, greaterThan(426));
      await _close(tester, phone);
    });
  });
}
