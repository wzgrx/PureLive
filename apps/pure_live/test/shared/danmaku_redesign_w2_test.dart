import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/danmaku/chat_list.dart';
import 'package:pure_live/features/live_play/danmaku/chat_panel.dart';
import 'package:pure_live/features/live_play/danmaku/danmaku_settings_panel.dart';
import 'package:pure_live/features/live_play/danmaku/message_panel.dart';
import 'package:pure_live/features/live_play/local_interaction/effects/local_gift_flyer.dart';
import 'package:pure_live/features/live_play/local_interaction/local_composer.dart';
import 'package:pure_live/features/live_play/local_interaction/local_gift_effect.dart';
import 'package:pure_live/features/live_play/local_interaction/local_interaction_panel.dart';
import 'package:pure_live/features/live_play/local_interaction/local_interaction_scope.dart';
import 'package:pure_live/features/live_play/local_interaction/logic/local_catalog.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/danmaku/connection_health.dart';
import 'package:pure_live/shared/danmaku/connection_settings.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/danmaku_settings_content.dart';

import '../features/live_play/live_play_support.dart';
import '../support.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
  }
}

LiveRoomController _roomController(AppServices services, {FakeSite? site}) {
  final platform = site ?? FakeSite(liveRoom());
  return LiveRoomController(
    room: LiveRoom(platform: platform.id, roomId: '6', nick: '主播'),
    site: platform,
    session: fakeSession(FakeEngine()),
    danmaku: FakeDanmaku(),
    danmakuSupported: true,
    store: services.store,
  );
}

Future<AppServices> _pumpApp(
  WidgetTester tester,
  Widget home, {
  Size size = const Size(393, 852),
  ThemeData? theme,
  DanmakuConnectionHub? hub,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final services = (await tester.runAsync(testServices))!;
  addTearDown(() => tester.runAsync(services.close));
  final strings = (await tester.runAsync(loadStrings))!;
  final previousToast = AppNavigator.toast;
  AppNavigator.toast = (_) {};
  addTearDown(() => AppNavigator.toast = previousToast);
  final registry = DanmakuRegistry(const {});
  if (hub != null) attachDanmakuConnectionHub(registry, hub);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appServicesProvider.overrideWithValue(services),
        if (hub != null) danmakuProvider.overrideWithValue(registry),
      ],
      child: LiveUiScope(
        config: LiveUiConfig(strings: strings.ui),
        child: MaterialApp(theme: theme ?? const LiveTheme().dark, home: home),
      ),
    ),
  );
  await _settle(tester);
  return services;
}

final class _FakeConnectionControl implements DanmakuConnectionControl {
  new(DanmakuConnectionHealth initial) : health = ValueNotifier(initial);

  @override
  final ValueNotifier<DanmakuConnectionHealth> health;

  int reconnectCalls = 0;
  int cancelCalls = 0;

  @override
  Future<void> reconnectNow() async => reconnectCalls++;

  @override
  void cancelNext() => cancelCalls++;
}

void main() {
  group('3-Tab Danmaku & Filter Drawer (RM-073..RM-087)', () {
    testWidgets('Tab 1 shows live preview, 1-row preset strip, and Basic 6 with inline conditional stroke', (
      tester,
    ) async {
      final services = await _pumpApp(
        tester,
        const Scaffold(body: DanmakuSettingsContent(tabbed: true, platform: SiteIds.bilibili)),
        size: const Size(393, 900),
      );
      expect(find.byKey(const ValueKey('danmaku-drawer-tabs')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-tab-basic')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-tab-filter')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-tab-advanced')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-live-preview')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-preset-strip')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-template-danmaku_template_best')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-template-danmaku_template_comfort')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-template-danmaku_template_dense')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-template-reset')), findsOneWidget);

      // Basic 6 controls present on Tab 1.
      expect(find.byKey(const ValueKey('danmaku-setting-area')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-setting-opacity')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-setting-speed')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-setting-fontSize')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-setting-stroke')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-setting-collapse')), findsOneWidget);

      // Conditional inline stroke thickness follows enableDanmakuStroke.
      expect(find.byKey(const ValueKey('danmaku-stroke-inline-stepper')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('danmaku-switch-stroke')));
      await tester.tap(find.byKey(const ValueKey('danmaku-switch-stroke')));
      await _settle(tester);
      expect(services.store.settings.get(Settings.enableDanmakuStroke), isFalse);
      expect(find.byKey(const ValueKey('danmaku-stroke-inline-stepper')), findsNothing);

      // Applying high-density preset updates display area & opacity.
      await tester.ensureVisible(find.byKey(const ValueKey('danmaku-template-danmaku_template_dense')));
      await tester.tap(find.byKey(const ValueKey('danmaku-template-danmaku_template_dense')));
      await _settle(tester);
      expect(services.store.settings.get(Settings.danmakuArea), closeTo(0.55, 0.01));
    });

    testWidgets('Tab 2 hides Douyu filter on Bilibili, shows vector star, and exposes content toggles', (tester) async {
      await _pumpApp(
        tester,
        const Scaffold(body: DanmakuSettingsContent(tabbed: true, platform: SiteIds.bilibili)),
        size: const Size(393, 1400),
      );
      await tester.tap(find.byKey(const ValueKey('danmaku-tab-filter')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('user-mark-manage')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('user-mark-manage')),
          matching: find.byIcon(AppIcons.settingsPreferPlatform),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('★', findRichText: true), findsNothing);
      expect(find.text('过滤斗鱼疑似自动弹幕'), findsNothing);
      expect(find.byKey(const ValueKey('danmaku-switch-showGifts')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-switch-noEmoji')), findsOneWidget);
    });

    testWidgets('Tab 3 accordions respect showChatListSettings/showPipSettings and support PiP drill-in', (
      tester,
    ) async {
      // MultiView context gates: chat list and PiP sections hidden cleanly.
      await _pumpApp(
        tester,
        const Scaffold(body: DanmakuSettingsContent(tabbed: true, showChatListSettings: false, showPipSettings: false)),
        size: const Size(393, 1200),
      );
      await tester.tap(find.byKey(const ValueKey('danmaku-tab-advanced')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('danmaku-adv-screen-styles')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-adv-connection')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-adv-chat-list')), findsNothing);
      expect(find.byKey(const ValueKey('danmaku-adv-pip')), findsNothing);

      // Full room context: PiP drill-in opens sub-view and navigates back cleanly.
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      final strings = (await tester.runAsync(loadStrings))!;
      final controller = _roomController(services);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: LiveUiScope(
            config: LiveUiConfig(strings: strings.ui),
            child: MaterialApp(
              theme: const LiveTheme().dark,
              home: Scaffold(
                body: RoomDanmakuSettingsPanel(controller: controller, onClose: _noop),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('danmaku-tab-advanced')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('danmaku-adv-chat-list')), findsOneWidget);
      expect(find.byKey(const ValueKey('danmaku-adv-pip')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('danmaku-adv-toggle-pip')));
      await tester.tap(find.byKey(const ValueKey('danmaku-adv-toggle-pip')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('danmaku-pip-details-entry')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('danmaku-pip-details-entry')));
      await tester.tap(find.byKey(const ValueKey('danmaku-pip-details-entry')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('danmaku-pip-detail-view')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('danmaku-pip-detail-back')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('danmaku-pip-detail-view')), findsNothing);
    });
  });

  group('DanmakuConnectionDiagnosticsCard (RM-079)', () {
    testWidgets('renders empty state when idle and live telemetry with manual reconnect when attached', (tester) async {
      final emptyHub = DanmakuConnectionHub();
      addTearDown(emptyHub.dispose);
      await _pumpApp(tester, const Scaffold(body: DanmakuConnectionDiagnosticsCard()), hub: emptyHub);
      expect(find.byKey(const ValueKey('danmaku-connection-diagnostics-card')), findsOneWidget);

      final hub = DanmakuConnectionHub();
      addTearDown(hub.dispose);
      final control = _FakeConnectionControl(
        DanmakuConnectionHealth(
          id: hub.allocateId(),
          platform: SiteIds.bilibili,
          status: DanmakuStatus.connected,
          managed: true,
          lastMessageAt: DateTime.now(),
        ),
      );
      addTearDown(control.health.dispose);
      hub.activate(control);
      addTearDown(() => hub.retire(control));
      await _pumpApp(tester, const Scaffold(body: DanmakuConnectionDiagnosticsCard()), hub: hub);
      expect(find.byKey(const ValueKey('danmaku-health-1')), findsOneWidget);
      await tester.tap(find.text('立即重连'));
      await tester.pump();
      expect(control.reconnectCalls, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('2-Tab ChatPanel, RoomNoticeState, SuperChatCard & RoomMessagePanel', () {
    testWidgets('RM-057/068: ChatPanel has 2 live tabs only + trailing gear button', (tester) async {
      var openedSettings = 0;
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      final strings = (await tester.runAsync(loadStrings))!;
      final controller = _roomController(services);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: LiveUiScope(
            config: LiveUiConfig(strings: strings.ui),
            child: MaterialApp(
              theme: const LiveTheme().light,
              home: Scaffold(
                body: ChatPanel(controller: controller, onOpenDanmakuSettings: () => openedSettings++),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      final tabBar = tester.widget<TabBar>(find.byKey(const ValueKey('live-play-tabs')));
      expect(tabBar.tabs, hasLength(2));
      expect(
        find.descendant(of: find.byKey(const ValueKey('live-play-tabs')), matching: find.text('弹幕设置')),
        findsNothing,
      );
      expect(
        find.descendant(of: find.byKey(const ValueKey('live-play-tabs')), matching: find.text('屏蔽管理')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('chat-panel-danmaku-settings')));
      await tester.pump();
      expect(openedSettings, 1);
    });

    testWidgets('ChatPanel portrait header dynamically adapts font size and never clips or occludes super-chat badge', (
      tester,
    ) async {
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      final strings = (await tester.runAsync(loadStrings))!;
      final now = DateTime.now();
      final site = FakeSite(liveRoom())
        ..superChats = [
          for (var i = 0; i < 12; i++)
            LiveSuperChatMessage(
              userName: '观众$i',
              face: '',
              message: '加油 $i',
              price: 30,
              startTime: now.subtract(const Duration(seconds: 5)),
              endTime: now.add(const Duration(minutes: 5)),
              backgroundColor: '#EDF5FF',
              backgroundBottomColor: '#2A60B2',
            ),
        ];
      final controller = _roomController(services, site: site);
      addTearDown(controller.dispose);
      await tester.runAsync(controller.load);

      for (final (width, textScale) in const [(360.0, 1.0), (393.0, 1.0), (393.0, 1.3)]) {
        tester.view
          ..physicalSize = Size(width, 640)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [appServicesProvider.overrideWithValue(services)],
            child: LiveUiScope(
              config: LiveUiConfig(strings: strings.ui),
              child: MaterialApp(
                theme: const LiveTheme().light,
                home: MediaQuery(
                  data: MediaQueryData(size: Size(width, 640), textScaler: TextScaler.linear(textScale)),
                  child: Scaffold(body: ChatPanel(controller: controller)),
                ),
              ),
            ),
          ),
        );
        await _settle(tester);

        expect(tester.takeException(), isNull, reason: 'width=$width scale=$textScale must not overflow');
        final tabsRect = tester.getRect(find.byKey(const ValueKey('live-play-tabs')));
        final dockRect = tester.getRect(find.byKey(const ValueKey('chat-panel-quick-dock')));
        final scTabFinder = find.byKey(const ValueKey('live-play-super-chat-count'));
        final badgeFinder = find.descendant(of: scTabFinder, matching: find.text('12'));
        expect(badgeFinder, findsOneWidget);

        final scTabRect = tester.getRect(scTabFinder);
        final badgeRect = tester.getRect(badgeFinder);
        expect(scTabRect.right, lessThanOrEqualTo(tabsRect.right + 0.5), reason: 'width=$width scale=$textScale');
        expect(badgeRect.right, lessThanOrEqualTo(tabsRect.right + 0.5), reason: 'width=$width scale=$textScale');
        expect(badgeRect.right, lessThanOrEqualTo(dockRect.left + 0.5), reason: 'badge must not touch quick dock');
        expect(tester.widget<TabLabel>(scTabFinder).labelFontSize, lessThan(14.0));
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('RM-060: RoomNoticeState hides expand button on 1-line notice and shows it only on overflow', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        Scaffold(
          body: RoomNoticeState(
            room: LiveRoom(platform: SiteIds.bilibili, roomId: '1', notice: '每晚八点开播'),
          ),
        ),
        size: const Size(393, 600),
      );
      expect(find.byKey(const ValueKey('live-play-offline-notice-more')), findsNothing);

      await _pumpApp(
        tester,
        Scaffold(
          body: RoomNoticeState(
            room: LiveRoom(platform: SiteIds.bilibili, roomId: '1', notice: '欢迎来到直播间，${'这里是超长直播公告内容，' * 12}'),
          ),
        ),
        size: const Size(393, 600),
      );
      final more = find.byKey(const ValueKey('live-play-offline-notice-more'));
      expect(more, findsOneWidget);
      expect(find.descendant(of: more, matching: find.text('展开')), findsOneWidget);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.descendant(of: more, matching: find.text('收起')), findsOneWidget);
    });

    testWidgets('RM-064: SuperChatCard normalizes currency without duplicating currency icon', (tester) async {
      final now = DateTime(2026, 10, 23, 12);
      final yuanSc = LiveSuperChatMessage(
        userName: '观众A',
        face: '',
        message: '你好',
        price: 30,
        priceText: '￥30',
        startTime: now,
        endTime: now.add(const Duration(minutes: 2)),
        backgroundColor: '#EDF5FF',
        backgroundBottomColor: '#2A60B2',
      );
      final usdSc = LiveSuperChatMessage(
        userName: 'ViewerB',
        face: '',
        message: 'Hello',
        price: 5,
        priceText: r'$5.00',
        startTime: now,
        endTime: now.add(const Duration(minutes: 2)),
        backgroundColor: '#EDF5FF',
        backgroundBottomColor: '#2A60B2',
      );
      final clock = ValueNotifier(now);
      addTearDown(clock.dispose);
      await _pumpApp(
        tester,
        Scaffold(
          body: Column(
            children: [
              SuperChatCard(superChat: yuanSc, clock: clock),
              SuperChatCard(superChat: usdSc, clock: clock),
            ],
          ),
        ),
      );
      expect(find.text('¥30'), findsOneWidget);
      expect(find.text(r'$5.00'), findsOneWidget);
      expect(find.byIcon(AppIcons.superChatPrice), findsNothing);
    });

    testWidgets('RM-066: RoomMessagePanel uses vector star icon instead of raw Unicode ★', (tester) async {
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      final strings = (await tester.runAsync(loadStrings))!;
      final controller = _roomController(services);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: LiveUiScope(
            config: LiveUiConfig(strings: strings.ui),
            child: MaterialApp(
              theme: const LiveTheme().dark,
              home: Scaffold(
                body: RoomMessagePanel(
                  controller: controller,
                  message: const LiveMessage(
                    type: LiveMessageType.chat,
                    userName: '观众甲',
                    userId: 'u42',
                    message: '测试消息',
                    color: LiveMessageColor.white,
                  ),
                  onClose: _noop,
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(find.byIcon(AppIcons.settingsPreferPlatform), findsOneWidget);
      expect(find.textContaining('★', findRichText: true), findsNothing);
    });
  });

  group('DanmakuOverlay topClearance (RM-088) & Local Interaction (RM-091..RM-098)', () {
    testWidgets('RM-088: DanmakuOverlay keeps scroll and top lanes at or below topClearance', (tester) async {
      final messages = StreamController<LiveMessage>.broadcast(sync: true);
      addTearDown(messages.close);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 600,
            height: 360,
            child: DanmakuOverlay(
              messages: messages.stream,
              retractions: const Stream.empty(),
              look: const DanmakuLook(topEnabled: true),
              topClearance: 72,
            ),
          ),
        ),
      );
      messages.add(
        const LiveMessage(type: LiveMessageType.chat, userName: '观众', message: '避让顶栏', color: LiveMessageColor.white),
      );
      await tester.pump();
      final state = tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay));
      expect(state.flyingCount, 2);
      for (final (_, rect) in state.debugFlying) {
        expect(rect.top, greaterThanOrEqualTo(72));
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('RM-091/092/097/098: unified hint, single-line identity card, and w600 gift typography', (
      tester,
    ) async {
      final services = await _pumpApp(tester, const SizedBox.shrink());
      final local = LocalInteraction(services.store.settings);
      addTearDown(local.dispose);
      final gift = LocalCatalog.giftsFor(SiteIds.bilibili).first;
      final giftMessage = local.sendGift(gift, platform: SiteIds.bilibili)!;
      final show = LocalGiftShow(giftMessage, 1, revision: 1);
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().dark,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                expect(localComposerHint(context, null, 120), '发送本地弹幕，只有你看得到');
                expect(localComposerHint(context, null, 400), '发送本地弹幕，只有你看得到');
                return Column(
                  children: [
                    SizedBox(
                      width: 300,
                      child: LocalIdentityCard(
                        interaction: local,
                        pack: LocalCatalog.packFor(SiteIds.bilibili),
                        platform: SiteIds.bilibili,
                        compact: true,
                      ),
                    ),
                    LocalGiftBanner(show: show),
                    UnconstrainedBox(child: LocalGiftFlyerLine(show: show)),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
      final status = tester.widget<Text>(find.byKey(const ValueKey('local-identity-status')));
      expect(status.maxLines, 1);
      expect(status.softWrap, isFalse);

      // Verify zero w700/w800 weights on LocalGiftBanner & LocalGiftFlyerLine.
      for (final widget in tester.widgetList<Text>(
        find.descendant(of: find.byType(LocalGiftBanner), matching: find.byType(Text)),
      )) {
        expect(widget.style?.fontWeight, isNot(FontWeight.w700));
        expect(widget.style?.fontWeight, isNot(FontWeight.w800));
      }
      for (final widget in tester.widgetList<Text>(
        find.descendant(of: find.byType(LocalGiftFlyerLine), matching: find.byType(Text)),
      )) {
        expect(widget.style?.fontWeight, isNot(FontWeight.w700));
        expect(widget.style?.fontWeight, isNot(FontWeight.w800));
      }
    });
  });
}

void _noop() {}
