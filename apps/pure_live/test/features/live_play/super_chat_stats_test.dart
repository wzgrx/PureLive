import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/danmaku/super_chat_stats.dart';
import 'package:pure_live/features/live_play/danmaku/super_chats.dart';
import 'package:pure_live/features/live_play/logic/membership_cards.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/tv/room/tv_super_chat_panel.dart';
import 'package:pure_live/tv/tv_theme.dart';

import '../../support.dart';
import 'live_play_support.dart';
import 'no_images.dart';

final DateTime _now = DateTime(2026, 12, 9, 20);

LiveSuperChatMessage _sc({
  required String id,
  required String user,
  String message = '加油',
  int price = 30,
  LiveGiftUnit unit = LiveGiftUnit.yuan,
  String priceText = '',
  bool expired = true,
  bool membership = false,
  DateTime? start,
}) {
  final begin =
      start ?? (expired ? _now.subtract(const Duration(minutes: 5)) : _now.subtract(const Duration(seconds: 10)));
  final end = expired ? _now.subtract(const Duration(minutes: 1)) : _now.add(const Duration(minutes: 5));
  return LiveSuperChatMessage(
    messageId: membership ? '$membershipCardIdPrefix$id' : id,
    userName: user,
    face: '',
    message: message,
    price: price,
    unit: unit,
    priceText: priceText,
    startTime: begin,
    endTime: end,
    backgroundColor: '#EDF5FF',
    backgroundBottomColor: '#2A60B2',
  );
}

void main() {
  setUpAll(loadStrings);

  group('computeSuperChatStats', () {
    test('returns empty snapshot when no cards exist', () {
      final stats = computeSuperChatStats(const [], const []);
      expect(stats.isEmpty, isTrue);
      expect(stats.totalCount, 0);
      expect(stats.activeCount, 0);
      expect(stats.expiredCount, 0);
      expect(stats.currencyTotals, isEmpty);
      expect(stats.tierBuckets, isEmpty);
      expect(stats.topSenders, isEmpty);
      expect(stats.capped, isFalse);
    });

    test('aggregates per-currency totals without mixing currencies and separates SC vs membership', () {
      final activeCny = _sc(id: 'cny-1', user: '小王', price: 100, expired: false);
      final expiredCny = _sc(id: 'cny-2', user: '小王', price: 3000, unit: LiveGiftUnit.fen);
      final guard = _sc(id: 'bilibili:g1', user: '舰长甲', price: 198, membership: true);
      final usd1 = _sc(id: 'usd-1', user: 'Alice', price: 5, unit: LiveGiftUnit.other, priceText: r'$5.00');
      final usd2 = _sc(id: 'usd-2', user: 'Alice', price: 10, unit: LiveGiftUnit.other, priceText: r'$10.50');
      final krw = _sc(id: 'krw-1', user: 'Min', price: 5000, unit: LiveGiftUnit.other, priceText: '₩5,000');
      final jpy = _sc(id: 'jpy-1', user: 'Ken', price: 500, unit: LiveGiftUnit.other, priceText: '¥500');
      final cheese = _sc(id: 'chzzk-1', user: 'Min', price: 1820, unit: LiveGiftUnit.cheese, priceText: '1,820 치즈');
      final gold = _sc(id: 'gold-1', user: '小李', price: 2000, unit: LiveGiftUnit.goldSeed);
      final unpricedSub = _sc(
        id: 'youtube:s1',
        user: 'Bob',
        price: 0,
        unit: LiveGiftUnit.other,
        priceText: '会员',
        membership: true,
      );

      final history = [activeCny, expiredCny, guard, usd1, usd2, krw, jpy, cheese, gold, unpricedSub];
      final stats = computeSuperChatStats(history, [activeCny]);

      expect(stats.totalCount, 10);
      expect(stats.activeCount, 1);
      expect(stats.expiredCount, 9);
      expect(stats.superChatCount, 8);
      expect(stats.membershipCount, 2);
      expect(stats.uniqueSenders, 7);
      expect(stats.capped, isFalse);

      final byKey = {for (final total in stats.currencyTotals) total.key: total};
      // CNY (100 + 30 + 198 = 328) MUST stay separate from YouTube JPY (¥500)!
      expect(byKey['unit:cny']?.amount, closeTo(328.0, 0.001));
      expect(byKey['unit:cny']?.count, 3);
      expect(byKey['unit:cny']?.formatted, 'CN¥328');
      expect(byKey['text:¥']?.amount, closeTo(500.0, 0.001));
      expect(byKey['text:¥']?.formatted, '¥500');
      expect(byKey[r'text:$']?.amount, closeTo(15.5, 0.001));
      expect(byKey[r'text:$']?.count, 2);
      expect(byKey[r'text:$']?.formatted, r'$15.50');
      expect(byKey['text:₩']?.amount, closeTo(5000.0, 0.001));
      expect(byKey['text:₩']?.formatted, '₩5,000');
      expect(byKey['text:치즈']?.amount, closeTo(1820.0, 0.001));
      expect(byKey['text:치즈']?.formatted, '1,820 치즈');
      expect(byKey['unit:goldSeed']?.amount, closeTo(2000.0, 0.001));
      expect(byKey.length, 6, reason: 'unpriced membership must not create a zero currency entry');
    });

    test('deduplicates active and history events via isSameEventAs and computes price tiers + top senders', () {
      final active = _sc(id: 'id-1', user: '大户', price: 2000, expired: false);
      final duplicateActive = _sc(id: 'id-1', user: '大户', price: 2000, expired: false);
      final mid = _sc(id: 'id-2', user: '观众A', price: 500);
      final low = _sc(id: 'id-3', user: '观众B');
      final tier50 = _sc(id: 'id-4', user: '观众C', price: 50);
      final tier100 = _sc(id: 'id-5', user: '观众D', price: 100);
      final tier1000 = _sc(id: 'id-6', user: '观众E', price: 1000);
      final guard = _sc(id: 'bilibili:m1', user: '观众F', price: 198, membership: true);

      final stats = computeSuperChatStats([active, mid, low, tier50, tier100, tier1000, guard], [duplicateActive]);

      expect(stats.totalCount, 7);
      expect(stats.activeCount, 1);
      expect(stats.expiredCount, 6);
      expect(stats.currencyTotals.single.formatted, '¥3,878');
      expect(stats.tierBuckets.map((b) => (b.id, b.count)).toList(), [
        (SuperChatTierIds.yuan2000, 1),
        (SuperChatTierIds.yuan1000, 1),
        (SuperChatTierIds.yuan500, 1),
        (SuperChatTierIds.yuan100, 1),
        (SuperChatTierIds.yuan50, 1),
        (SuperChatTierIds.yuanUnder50, 1),
        (SuperChatTierIds.membership, 1),
      ]);
      expect(stats.topSenders, hasLength(5));
      expect(stats.topSenders.map((s) => s.userName).toList(), ['大户', '观众E', '观众A', '观众F', '观众D']);
    });

    test('flags capped when history reaches superChatHistoryLimit', () {
      final history = List.generate(LiveRoomController.superChatHistoryLimit, (i) => _sc(id: 'cap-$i', user: '观众$i'));
      final stats = computeSuperChatStats(history, const []);
      expect(stats.capped, isTrue);
      expect(stats.totalCount, LiveRoomController.superChatHistoryLimit);
    });

    test('filterSuperChats filters by category and tier id accurately', () {
      final items = [
        _sc(id: 'a', user: 'u1', price: 500),
        _sc(id: 'b', user: 'u2'),
        _sc(id: 'c', user: 'u3', price: 198, membership: true),
      ];
      expect(filterSuperChats(items, SuperChatCategoryFilter.all), hasLength(3));
      expect(filterSuperChats(items, SuperChatCategoryFilter.superChatOnly).map((e) => e.messageId), ['a', 'b']);
      expect(filterSuperChats(items, SuperChatCategoryFilter.membershipOnly).map((e) => e.messageId), [
        '${membershipCardIdPrefix}c',
      ]);
      expect(
        filterSuperChats(
          items,
          SuperChatCategoryFilter.superChatOnly,
          tierId: SuperChatTierIds.yuan500,
        ).map((e) => e.messageId),
        ['a'],
      );
    });
  });

  group('SuperChatList watch-history stats UI', () {
    testWidgets(
      'shows collapsible stats header in history mode, filters categories and tiers, and shows 500-cap note',
      (tester) async {
        tester.view
          ..physicalSize = const Size(400, 1200)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final active = _sc(id: 'act-1', user: '在线大户', message: '正在生效', price: 100, expired: false);
        final expiredScHigh = _sc(id: 'exp-1', user: '豪气观众', message: '高额留言', price: 500);
        final expiredScLow = _sc(id: 'exp-2', user: '普通观众', message: '小额留言');
        final expiredUsd = _sc(
          id: 'exp-3',
          user: 'Overseas',
          message: 'Hello!',
          price: 5,
          unit: LiveGiftUnit.other,
          priceText: r'$5.00',
        );
        final expiredGuard = _sc(id: 'bilibili:g1', user: '舰长大人', message: '开通 舰长 ×1 个月', price: 198, membership: true);

        await tester.pumpWidget(
          LiveUiScope(
            config: LiveUiConfig(imageCacheManager: NoImages()),
            child: MaterialApp(
              theme: const LiveTheme().light,
              home: Scaffold(
                body: SizedBox(
                  width: 360,
                  height: 800,
                  child: SuperChatList(
                    messages: [active],
                    history: [expiredScHigh, expiredScLow, expiredUsd, expiredGuard, active],
                    now: () => _now,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        // Active mode does not show the history stats card.
        expect(find.byKey(const ValueKey('super-chat-stats-card')), findsNothing);

        await tester.tap(find.byKey(const ValueKey('super-chat-history-toggle')));
        await tester.pumpAndSettle();

        // Collapsed stats header appears with session summary + separate currency totals,
        // active card sender is NOT leaked while collapsed, and filter chips reflect
        // historical (expired) counts so every clickable chip matches the filtered list.
        expect(find.byKey(const ValueKey('super-chat-stats-card')), findsOneWidget);
        expect(find.byKey(const ValueKey('super-chat-stats-details')), findsNothing);
        expect(find.text(i18n('super_chat_stats_summary', args: {'count': '5', 'senders': '5'})), findsOneWidget);
        expect(find.text(i18n('super_chat_stats_filter_all', args: {'count': '4'})), findsOneWidget);
        expect(find.text(i18n('super_chat_stats_filter_sc', args: {'count': '3'})), findsOneWidget);
        expect(find.text(i18n('super_chat_stats_filter_membership', args: {'count': '1'})), findsOneWidget);
        expect(find.text('在线大户'), findsNothing);
        expect(find.text('¥828'), findsOneWidget);
        expect(find.text(r'$5'), findsOneWidget);

        // Filter to membership only.
        final membershipChip = find.byKey(const ValueKey('super-chat-filter-membership'));
        await tester.ensureVisible(membershipChip);
        await tester.tap(membershipChip);
        await tester.pump();
        expect(find.text('开通 舰长 ×1 个月'), findsOneWidget);
        expect(find.text('高额留言'), findsNothing);

        // Filter to paid super chats only.
        final scChip = find.byKey(const ValueKey('super-chat-filter-sc'));
        await tester.ensureVisible(scChip);
        await tester.tap(scChip);
        await tester.pump();
        expect(find.text('高额留言'), findsOneWidget);
        expect(find.text('小额留言'), findsOneWidget);
        expect(find.text('Hello!'), findsOneWidget);
        expect(find.text('开通 舰长 ×1 个月'), findsNothing);

        // Expand stats details: active-only tier (¥100) is NOT shown as a clickable
        // historical filter chip, while historical tiers (¥500) filter cleanly.
        await tester.tap(find.byKey(const ValueKey('super-chat-stats-toggle')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('super-chat-stats-details')), findsOneWidget);
        expect(find.byKey(const ValueKey('super-chat-top-sender-0')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('super-chat-tier-yuan_100')),
          findsNothing,
          reason: 'active-only tier must not offer a dead historical filter chip',
        );

        await tester.tap(find.byKey(const ValueKey('super-chat-tier-yuan_500')));
        await tester.pump();
        expect(find.text('高额留言'), findsOneWidget);
        expect(find.text('小额留言'), findsNothing);

        // Tapping the same tier again clears the tier filter.
        await tester.tap(find.byKey(const ValueKey('super-chat-tier-yuan_500')));
        await tester.pump();
        expect(find.text('小额留言'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('shows 500-cap notice when expanded on capped history', (tester) async {
      final capped = List.generate(
        LiveRoomController.superChatHistoryLimit,
        (i) => _sc(id: 'c-$i', user: '观众${i % 10}', message: '消息$i'),
      );
      await tester.pumpWidget(
        LiveUiScope(
          config: LiveUiConfig(imageCacheManager: NoImages()),
          child: MaterialApp(
            theme: const LiveTheme().dark,
            home: Scaffold(
              body: SizedBox(
                width: 360,
                height: 800,
                child: SuperChatList(messages: const [], history: capped, now: () => _now),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('super-chat-history-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('super-chat-stats-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('super-chat-stats-capped')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('narrow 240px width at 2x text scale fits without overflow across themes', (tester) async {
      tester.view
        ..physicalSize = const Size(400, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final items = [
        _sc(id: 'n1', user: '一个非常非常长名字的醒目留言观众', message: '窄列双倍字号测试', price: 500),
        _sc(
          id: 'n2',
          user: 'OverseasViewer',
          message: 'USD message',
          price: 10,
          unit: LiveGiftUnit.other,
          priceText: r'$10.00',
        ),
        _sc(id: 'bilibili:ng1', user: '长名字舰长', message: '开通 舰长 ×1 个月', price: 198, membership: true),
      ];
      for (final theme in [const LiveTheme().light, const LiveTheme().dark, const LiveTheme(pureBlack: true).dark]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          LiveUiScope(
            config: LiveUiConfig(imageCacheManager: NoImages()),
            child: MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 240,
                    height: 800,
                    child: SuperChatList(messages: const [], history: items, now: () => _now),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('super-chat-history-toggle')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('super-chat-stats-toggle')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('super-chat-stats-details')), findsOneWidget);
        expect(tester.getRect(find.byKey(const ValueKey('super-chat-stats-card'))).right, lessThanOrEqualTo(240.5));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('TvSuperChatPanel exposes the same session stats header and supports D-pad traversal', (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final store = (await tester.runAsync(() => LiveStore.memory(cipher: FakeCipher())))!;
      final danmaku = FakeDanmaku();
      final session = fakeSession(FakeEngine());
      final site = FakeSite(liveRoom());
      final controller = LiveRoomController(
        room: LiveRoom(platform: site.id, roomId: '42', nick: '主播'),
        site: site,
        session: session,
        danmaku: danmaku,
        danmakuSupported: true,
        store: store,
        toast: (_) {},
        now: () => _now,
        refreshInterval: Duration.zero,
        minuteLength: const Duration(seconds: 1),
      );
      addTearDown(() async {
        controller.dispose();
        await tester.runAsync(session.dispose);
        await tester.runAsync(store.close);
      });
      await tester.runAsync(controller.start);
      danmaku.emit(
        DanmakuReceived(
          LiveMessage(
            type: LiveMessageType.superChat,
            userName: '电视观众',
            message: '历史醒目留言',
            color: LiveMessageColor.white,
            data: _sc(id: 'tv-1', user: '电视观众', message: '历史醒目留言', price: 100),
          ),
        ),
      );
      final focus = FocusNode(debugLabel: 'tv sc panel');
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        LiveUiScope(
          config: LiveUiConfig(imageCacheManager: NoImages()),
          child: MaterialApp(
            theme: const LiveTheme().dark,
            home: TvTheme(
              palette: TvPalette.of(const LiveTheme().dark.colorScheme),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    width: 420,
                    height: 720,
                    child: TvSuperChatPanel(controller: controller, focusNode: focus, onClose: () {}),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('super-chat-stats-card')), findsOneWidget);
      expect(find.text('¥100'), findsOneWidget);
      // ArrowRight from history toggle traverses into stats controls cleanly.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
