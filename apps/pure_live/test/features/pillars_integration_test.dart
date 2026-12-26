import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/buttons/room_menu_panel.dart';
import 'package:pure_live/features/live_play/danmaku/danmaku_settings_panel.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_section_view.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/danmaku/block_manager.dart';
import 'package:pure_live/shared/pillars/pillar_preferences.dart';
import 'package:pure_live/shared/rooms/room_grid.dart';
import 'package:pure_live/shared/rooms/room_menu.dart';

import '../support.dart';
import 'live_play/live_play_support.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pumpAndSettle();
  }
}

LiveRoomController _roomController(AppServices services) {
  final site = FakeSite(liveRoom());
  return LiveRoomController(
    room: LiveRoom(platform: site.id, roomId: '6', nick: '主播甲'),
    site: site,
    session: fakeSession(FakeEngine()),
    danmaku: FakeDanmaku(),
    danmakuSupported: true,
    store: services.store,
  );
}

Future<AppServices> _pumpHost(
  WidgetTester tester, {
  required Widget home,
  double textScale = 1,
  double topPadding = 24,
  Size size = const Size(393, 852),
  ThemeData? theme,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final services = (await tester.runAsync(testServices))!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  final strings = (await tester.runAsync(loadStrings))!;
  final prevToast = AppNavigator.toast;
  AppNavigator.toast = (_) {};
  addTearDown(() => AppNavigator.toast = prevToast);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [appServicesProvider.overrideWithValue(services)],
      child: LiveUiScope(
        config: LiveUiConfig(strings: strings.ui),
        child: LivePillarConfig(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme ?? const LiveTheme().light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: EdgeInsets.only(top: topPadding, bottom: 16),
                textScaler: TextScaler.linear(textScale),
              ),
              child: LiveIslandHost(child: child ?? const SizedBox.shrink()),
            ),
            home: home,
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return services;
}

void main() {
  setUpAll(loadStrings);

  group('Live Room Half-Screen Clear Fluid Sheet & Single-Shell Sub-Tray', () {
    testWidgets('showRoomMenuFluidSheet keeps alpha 0 scrim and pushes/pops quick-slot editor inside one shell', (
      tester,
    ) async {
      late LiveRoomController controller;
      final services = await _pumpHost(
        tester,
        theme: const LiveTheme().dark,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                key: const ValueKey('open-room-menu-sheet'),
                onPressed: () => unawaited(showRoomMenuFluidSheet(context, controller: controller)),
                child: const Text('打开菜单'),
              ),
            ),
          ),
        ),
      );
      controller = _roomController(services);
      addTearDown(controller.dispose);

      await tester.tap(find.byKey(const ValueKey('open-room-menu-sheet')));
      await _settle(tester);

      // Half-screen clear scrim (`<= 60%` -> `alpha == 0`) lets upper video shine through!
      final scrim = tester.widget<ColoredBox>(find.byKey(const ValueKey('live_fluid_sheet_scrim')));
      expect((scrim.color.a * 255).round(), 0);
      expect(find.byKey(const ValueKey('room-menu-list')), findsOneWidget);

      // Drill into video-fit sub-tray inside the exact same fluid sheet shell.
      await tester.tap(find.byKey(const ValueKey('room-menu-videofit-more')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('video-fit-6')), findsOneWidget);
      expect(find.byKey(const ValueKey('live_tray_back_btn')), findsOneWidget);

      // Return via `<- 返回` breadcrumb without losing parent sheet.
      await tester.tap(find.byKey(const ValueKey('live_tray_back_btn')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('room-menu-list')), findsOneWidget);

      // Scroll to quick-slot bar and open quick-slot reorder sub-tray in the same shell.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('live_quick_slot_customize')),
        120,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('room-menu-list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('live_quick_slot_customize')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('live_quick_slot_editor')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quick_slot_up_record')));
      await _settle(tester);
      expect(quickSlotStateOf(services.store.settings).visibleSlots.first, LiveQuickSlotId.record);

      await tester.tap(find.byKey(const ValueKey('live_fluid_sheet_close')));
      await _settle(tester);
    });

    testWidgets('showRoomDanmakuSettings opens half-screen clear-scrim fluid sheet outside RoomPanelScope', (
      tester,
    ) async {
      late LiveRoomController controller;
      final services = await _pumpHost(
        tester,
        theme: const LiveTheme().dark,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                key: const ValueKey('open-danmaku-sheet'),
                onPressed: () => showRoomDanmakuSettings(context, controller),
                child: const Text('弹幕设置'),
              ),
            ),
          ),
        ),
      );
      controller = _roomController(services);
      addTearDown(controller.dispose);

      await tester.tap(find.byKey(const ValueKey('open-danmaku-sheet')));
      await _settle(tester);

      final scrim = tester.widget<ColoredBox>(find.byKey(const ValueKey('live_fluid_sheet_scrim')));
      expect((scrim.color.a * 255).round(), 0);
      expect(find.byKey(const ValueKey('live_fluid_sheet_card')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('live_fluid_sheet_close')));
      await _settle(tester);
    });
  });

  group('Settings Diagnostics 120Hz Card & Playback Density/Quick-Slot Persistence', () {
    testWidgets('SettingsSubpage.diagnostics displays live 120Hz FrameTiming metrics and resets cleanly', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        home: const Scaffold(
          body: SettingsSectionView(section: SettingsSection.general, subpage: SettingsSubpage.diagnostics),
        ),
      );
      LiveFrameTelemetry.reset();
      LiveFrameTelemetry.recordSample(uiMicros: 2100, rasterMicros: 3400);
      LiveFrameTelemetry.recordSample(uiMicros: 2600, rasterMicros: 4100);
      await tester.pump();

      expect(find.byKey(const ValueKey('pillar-frame-budget-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('pillar-frame-budget-pass-rate')), findsOneWidget);
      expect(find.text('100.0%'), findsOneWidget);
      expect(find.byKey(const ValueKey('pillar-metric-ui-p50')), findsOneWidget);
      expect(find.byKey(const ValueKey('pillar-metric-gpu-p95')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pillar-frame-budget-reset')));
      await tester.pump();
      expect(LiveFrameTelemetry.snapshot().sampleCount, 0);
    });

    testWidgets('SettingsCategory.playback persists 3-tier browse density and quick-slot order', (tester) async {
      final services = await _pumpHost(
        tester,
        size: const Size(393, 2800),
        home: const SettingsCategoryPage(category: SettingsCategory.playback),
      );

      final picker = find.byKey(const ValueKey('pillar-browse-density-picker'));
      await tester.ensureVisible(picker);
      await _settle(tester);
      expect(picker, findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('live_browse_density_compactTable')));
      await _settle(tester);
      expect(browseDensityOf(services.store.settings), LiveBrowseDensity.compactTable);

      await tester.tap(find.byKey(const ValueKey('pillar-quick-slots-configure')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('live_quick_slot_editor')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quick_slot_up_translate')));
      await _settle(tester);
      expect(quickSlotStateOf(services.store.settings).ordered[1], LiveQuickSlotId.translate);

      await tester.tap(find.byKey(const ValueKey('pillar-quick-slots-done')));
      await _settle(tester);
    });
  });

  group('Card Touch-Down Prewarm, Compact Table Density & 4s Optimistic Undo Island', () {
    testWidgets('RoomGridCard triggers LiveRoomPrewarmHub on pointer down and renders compactTable at 1.25x', (
      tester,
    ) async {
      LiveRoomPrewarmHub.instance.reset();
      final room = LiveRoom(platform: SiteIds.bilibili, roomId: '10086', nick: '预热主播', title: '120Hz 流畅直播测试');
      var opened = false;
      final services = await _pumpHost(
        tester,
        textScale: 1.25,
        home: Scaffold(
          body: SizedBox(
            width: 240,
            height: 220,
            child: RoomGridCard(room: room, onOpen: () => opened = true),
          ),
        ),
      );

      await tester.tap(find.byType(RoomGridCard));
      await tester.pump();
      expect(LiveRoomPrewarmHub.instance.lastPrewarmedKey.value, room.identityKey);
      expect(opened, isTrue);

      await tester.runAsync(() => saveBrowseDensity(services.store.settings, LiveBrowseDensity.compactTable));
      await _settle(tester);
      expect(find.byType(LiveCompactRoomTableRow), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('unfollowRoom & shield keyword removal use 4s LiveIsland.showUndo with 58dp clearance', (tester) async {
      final targetRoom = LiveRoom(platform: SiteIds.bilibili, roomId: '99', nick: '主播乙', title: '测试间');
      late final AppServices services;
      services = await _pumpHost(
        tester,
        topPadding: 30,
        home: Scaffold(
          body: Column(
            children: [
              Builder(
                builder: (context) => ElevatedButton(
                  key: const ValueKey('do-unfollow'),
                  onPressed: () =>
                      unawaited(unfollowRoom(context, store: services.store, room: targetRoom, confirmed: true)),
                  child: const Text('取关'),
                ),
              ),
              const Expanded(child: DanmakuBlockManager()),
            ],
          ),
        ),
      );

      await tester.runAsync(() async {
        await services.store.follows.add(targetRoom);
        await services.store.blockLists.add(BlockKind.keyword, '剧透弹幕');
      });
      await _settle(tester);

      // 1. Unfollow room -> 4s undo island clears topPad + 58dp -> tap undo restores follow!
      await tester.tap(find.byKey(const ValueKey('do-unfollow')));
      await _settle(tester);
      expect(await tester.runAsync(services.store.follows.count), 0);
      final islandRect = tester.getRect(find.byKey(const ValueKey('live_island_host')));
      expect(islandRect.top, greaterThanOrEqualTo(30 + kLiveTopBarSafeClearance));
      await tester.tap(find.byKey(const ValueKey('live_island_undo_action')));
      await _settle(tester);
      expect(await tester.runAsync(services.store.follows.count), 1);

      // 2. Delete shield keyword inside dialog -> floating LiveIsland undo sits ABOVE dialog -> restores keyword!
      await tester.tap(find.byKey(const ValueKey('block-manage-keyword')));
      await _settle(tester);
      expect(find.text('剧透弹幕'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('block-entry-remove-keyword-剧透弹幕')));
      await _settle(tester);
      expect(await tester.runAsync(() => services.store.blockLists.list(BlockKind.keyword)), isEmpty);
      expect(find.byKey(const ValueKey('live_island_undo_action')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('live_island_undo_action')));
      await _settle(tester);
      expect(await tester.runAsync(() => services.store.blockLists.list(BlockKind.keyword)), ['剧透弹幕']);
    });
  });
}
