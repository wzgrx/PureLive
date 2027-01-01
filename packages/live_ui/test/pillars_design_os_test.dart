import 'dart:async';
import 'dart:ui' show FrameTiming;

import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget body, {double textScale = 1, double topPadding = 24}) => MediaQuery(
  data: MediaQueryData(
    size: const Size(390, 844),
    padding: EdgeInsets.only(top: topPadding, bottom: 16),
    textScaler: TextScaler.linear(textScale),
  ),
  child: LivePillarConfig(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: const LiveTheme().light,
      builder: (_, child) => LiveIslandHost(child: child ?? const SizedBox.shrink()),
      home: Scaffold(body: body),
    ),
  ),
);

void main() {
  group('Pillar 7: LiveSpringController & LiveSpringValueBuilder', () {
    testWidgets('inherits momentum across rapid retargeting and settles cleanly', (tester) async {
      final target = ValueNotifier<double>(0);
      addTearDown(target.dispose);
      var latestValue = -1.0;

      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<double>(
            valueListenable: target,
            builder: (_, value, _) => LiveSpringValueBuilder(
              target: value,
              builder: (_, v, _, _) => Text((latestValue = v).toStringAsFixed(2)),
            ),
          ),
        ),
      );
      expect(latestValue, closeTo(0, 0.001));

      target.value = 3;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(latestValue, greaterThan(0.2));

      target.value = 1;
      await tester.pumpAndSettle();
      expect(latestValue, closeTo(1, 0.02));
    });

    test('LiveSymmetricSpringCurve evaluates symmetrically at endpoints and flipped', () {
      final curve = LiveSymmetricSpringCurve();
      expect(curve.transform(0), 0);
      expect(curve.transform(1), 1);
      expect(curve.flipped, same(curve));
    });
  });

  group('Pillar 5: LiveSlidingSegmentBar', () {
    testWidgets('renders single opaque thumb without overflow under 1.25x and 1.35x text scaling', (tester) async {
      var selected = 0;
      for (final scale in [1.0, 1.25, 1.35]) {
        await tester.pumpWidget(
          _app(
            Padding(
              padding: const EdgeInsets.all(12),
              child: StatefulBuilder(
                builder: (_, setState) => LiveSlidingSegmentBar<int>(
                  selected: selected,
                  onChanged: (next) => setState(() => selected = next),
                  options: const [
                    LiveSegmentOption(key: ValueKey('seg-0'), value: 0, label: '沉浸大图'),
                    LiveSegmentOption(key: ValueKey('seg-1'), value: 1, label: '均衡网格'),
                    LiveSegmentOption(key: ValueKey('seg-2'), value: 2, label: '极客密表'),
                  ],
                ),
              ),
            ),
            textScale: scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('live_motion_single_thumb')), findsOneWidget);
        expect(find.byType(InkWell), findsNothing);
        await tester.tap(find.byKey(const ValueKey('seg-2')));
        await tester.pumpAndSettle();
        expect(selected, 2);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('Pillar 4 & 6: showLiveFluidSheet, LiveSubTrayShell, Popover & InlineConfirm', () {
    test('A+B solver honors 34% / 58% / 90% magnetic detents and free-stop parking', () {
      final snapHalf = resolveLiveSheetReleaseTarget(
        fraction: 0.56,
        velocityPxPerSec: 0,
        mode: LiveSheetPhysicsMode.hybridAB,
      );
      expect(snapHalf.shouldDismiss, isFalse);
      expect(snapHalf.snappedToDetent, isTrue);
      expect(snapHalf.targetFraction, kLiveSheetDetentHalf);

      final freeMid = resolveLiveSheetReleaseTarget(
        fraction: 0.72,
        velocityPxPerSec: 0,
        mode: LiveSheetPhysicsMode.hybridAB,
      );
      expect(freeMid.snappedToDetent, isFalse);
      expect(freeMid.targetFraction, closeTo(0.72, 0.001));

      final dismiss = resolveLiveSheetReleaseTarget(
        fraction: 0.16,
        velocityPxPerSec: 0,
        mode: LiveSheetPhysicsMode.hybridAB,
      );
      expect(dismiss.shouldDismiss, isTrue);

      expect(computeLiveSheetScrimAlpha(fraction: 0.58, clearHalfScrim: true), 0);
      expect(computeLiveSheetScrimAlpha(fraction: 0.60, clearHalfScrim: true), 0);
      expect(computeLiveSheetScrimAlpha(fraction: 0.90, clearHalfScrim: true), greaterThan(0));
    });

    testWidgets('half-screen sheet keeps alpha 0 scrim, pinned footer reachable, and pushes/pops sub-tray', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                key: const ValueKey('open-sheet'),
                onPressed: () => unawaited(
                  showLiveFluidSheet<void>(
                    context,
                    title: '直播间设置',
                    footer: const SizedBox(height: 40, child: Center(child: Text('主按钮底部固定'))),
                    body: (sheetContext) => Column(
                      children: [
                        ElevatedButton(
                          key: const ValueKey('push-sub'),
                          onPressed: () => LiveTrayController.maybeOf(sheetContext)?.pushPage(
                            LiveTrayPage(title: '快捷槽子页', heightFactor: 0.68, builder: (_) => const Text('子页内容')),
                          ),
                          child: const Text('进入子页'),
                        ),
                        for (var i = 0; i < 15; i++) SizedBox(height: 44, child: Text('条目 $i')),
                      ],
                    ),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('open-sheet')));
      await tester.pumpAndSettle();

      final scrim = tester.widget<ColoredBox>(find.byKey(const ValueKey('live_fluid_sheet_scrim')));
      expect((scrim.color.a * 255).round(), 0);
      expect(find.byKey(const ValueKey('live_fluid_sheet_footer')), findsOneWidget);
      expect(find.text('主按钮底部固定'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('push-sub')));
      await tester.pumpAndSettle();
      expect(find.text('子页内容'), findsOneWidget);
      expect(find.byKey(const ValueKey('live_tray_back_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('live_fluid_sheet_card')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('live_tray_back_btn')));
      await tester.pumpAndSettle();
      expect(find.text('子页内容'), findsNothing);
      expect(find.byKey(const ValueKey('push-sub')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('live_fluid_sheet_close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('live_fluid_sheet_card')), findsNothing);
    });

    testWidgets('showLiveAnchoredPopover returns selected value and LiveInlineConfirmButton requires 2 taps', (
      tester,
    ) async {
      String? picked;
      var confirmed = 0;
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              Builder(
                builder: (ctx) => ElevatedButton(
                  key: const ValueKey('open-pop'),
                  onPressed: () async {
                    picked = await showLiveAnchoredPopover<String>(
                      ctx,
                      title: '线路切换',
                      items: const [
                        LivePopoverItem(key: ValueKey('pop-a'), value: 'A', label: '主线路', selected: true),
                        LivePopoverItem(key: ValueKey('pop-b'), value: 'B', label: '备用线路'),
                      ],
                    );
                  },
                  child: const Text('弹层'),
                ),
              ),
              LiveInlineConfirmButton(label: '清空缓存', confirmLabel: '确认清空', onConfirmed: () => confirmed++),
            ],
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('open-pop')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('live_anchored_popover_card')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pop-b')));
      await tester.pumpAndSettle();
      expect(picked, 'B');

      await tester.tap(find.byKey(const ValueKey('live_inline_confirm_arm')));
      await tester.pump();
      expect(confirmed, 0);
      await tester.tap(find.byKey(const ValueKey('live_inline_confirm_commit')));
      await tester.pump();
      expect(confirmed, 1);
    });
  });

  group('Pillar 10 & 13: LiveIslandHost 58dp clearance, 4s undo & LiveViewportSafe', () {
    testWidgets('LiveIslandHost clears topPad + 58dp and supports 4-second optimistic undo', (tester) async {
      var undone = false;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => ElevatedButton(
              key: const ValueKey('trigger-undo'),
              onPressed: () => LiveIsland.showUndo(context, message: '已取消关注主播甲', onUndo: () => undone = true),
              child: const Text('取关'),
            ),
          ),
          topPadding: 32,
        ),
      );

      await tester.tap(find.byKey(const ValueKey('trigger-undo')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final islandRect = tester.getRect(find.byKey(const ValueKey('live_island_host')));
      expect(islandRect.top, greaterThanOrEqualTo(32 + kLiveTopBarSafeClearance));
      expect(find.text('已取消关注主播甲'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('live_island_undo_action')));
      await tester.pumpAndSettle();
      expect(undone, isTrue);
      expect(find.byKey(const ValueKey('live_island_host')), findsNothing);
    });

    testWidgets(
      'LiveViewportSafe, LiveBalancedDockRow & LiveEditorialMetaLine survive 1.25x & 1.35x without overflow',
      (tester) async {
        await tester.pumpWidget(
          _app(
            SizedBox(
              width: 320,
              child: LiveViewportSafe(
                clearTopBar: true,
                horizontalPadding: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const LiveEditorialMetaLine(
                      segments: ['超长主播昵称测试示例', '哔哩哔哩', '12.8万人气', '已播 2h15m'],
                      alertLabel: '回放',
                    ),
                    const SizedBox(height: 12),
                    const LiveInkSkeleton.cards(count: 2, label: '加载中'),
                    const SizedBox(height: 12),
                    LiveBalancedDockRow(
                      secondarySlots: const Text('小窗 · 录制 · 翻译', maxLines: 1, overflow: TextOverflow.ellipsis),
                      primaryAction: FilledButton(onPressed: () {}, child: const Text('立即进入直播间')),
                    ),
                  ],
                ),
              ),
            ),
            textScale: 1.35,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('live_editorial_meta_alert')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Pillar 11: LiveFrameTelemetry, LiveTransitionQuietGate & LivePointerPrewarm', () {
    test('LiveFrameTelemetry computes exact UI/GPU P50, P95, and <= 8.33ms 120Hz pass rate', () {
      LiveFrameTelemetry.reset();
      for (var i = 0; i < 8; i++) {
        LiveFrameTelemetry.recordSample(uiMicros: 2500 + i * 200, rasterMicros: 3200 + i * 250);
      }
      LiveFrameTelemetry.recordSample(uiMicros: 9500, rasterMicros: 4000);
      LiveFrameTelemetry.recordSample(uiMicros: 3000, rasterMicros: 11200);

      final snap = LiveFrameTelemetry.snapshot();
      expect(snap.sampleCount, 10);
      expect(snap.uiP50Ms, closeTo(3.5, 0.4));
      expect(snap.gpuP95Ms, closeTo(11.2, 0.1));
      expect(snap.pass120HzPct, closeTo(80.0, 0.1));
      expect(snap.meets120HzBudget, isFalse);

      LiveFrameTelemetry.reset();
      LiveFrameTelemetry.recordTimings([
        FrameTiming(
          vsyncStart: 0,
          buildStart: 1000,
          buildFinish: 4000,
          rasterStart: 4000,
          rasterFinish: 7500,
          rasterFinishWallTime: 7500,
        ),
      ]);
      final fromEngine = LiveFrameTelemetry.snapshot();
      expect(fromEngine.sampleCount, 1);
      expect(fromEngine.uiP50Ms, closeTo(3.0, 0.01));
      expect(fromEngine.gpuP50Ms, closeTo(3.5, 0.01));
      expect(fromEngine.pass120HzPct, 100);
      expect(fromEngine.meets120HzBudget, isTrue);
    });

    testWidgets('LiveTransitionQuietGate 0-220ms window & LivePointerPrewarm onPointerDown', (tester) async {
      LiveTransitionQuietGate.reset();
      final release = LiveTransitionQuietGate.beginQuietWindow();
      expect(LiveTransitionQuietGate.isQuietWindowActive, isTrue);
      expect(LiveTransitionQuietGate.isShellFrozen, isTrue);
      await tester.pump(const Duration(milliseconds: 230));
      expect(LiveTransitionQuietGate.isQuietWindowActive, isFalse);
      release();

      final events = <String>[];
      await tester.pumpWidget(
        _app(
          LivePointerPrewarm(
            onPrewarm: () => events.add('prewarm'),
            child: GestureDetector(
              key: const ValueKey('prewarm-card'),
              onTap: () => events.add('tap'),
              child: const SizedBox(width: 140, height: 80, child: Text('房间卡片')),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('prewarm-card')));
      await tester.pump();
      expect(events, ['prewarm', 'tap']);
    });
  });

  group('Pillar 1 & 2: LiveQuickSlots & LiveBrowseDensity', () {
    testWidgets('LiveQuickSlotState reorders, toggles 4-5 slots, and round-trips serialization', (tester) async {
      var state = LiveQuickSlotCatalog.defaults;
      expect(state.visibleSlots.length, 5);
      expect(state.visibleSlots.first, LiveQuickSlotId.pip);

      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: StatefulBuilder(
              builder: (_, setState) => Column(
                children: [
                  LiveQuickSlotBar(state: state, onSlotTap: (_) {}),
                  LiveQuickSlotEditor(state: state, onChanged: (next) => setState(() => state = next)),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('quick_slot_up_record')));
      await tester.pumpAndSettle();
      expect(state.visibleSlots.first, LiveQuickSlotId.record);

      await tester.tap(find.byKey(const ValueKey('quick_slot_toggle_audioOnly')));
      await tester.pumpAndSettle();
      expect(state.visibleSlots.length, 4);
      await tester.tap(find.byKey(const ValueKey('quick_slot_toggle_cast')));
      await tester.pumpAndSettle();
      expect(state.visibleSlots, contains(LiveQuickSlotId.cast));

      expect(LiveQuickSlotState.decode(orderIds: state.orderIds, enabledIds: state.enabledIds), state);
    });

    testWidgets('LiveBrowseDensity computes gallery/balanced/compactTable metrics and renders 1.25x compact row', (
      tester,
    ) async {
      final gallery = LiveBrowseDensityMetrics.compute(density: LiveBrowseDensity.gallery, viewportWidth: 390);
      final balanced = LiveBrowseDensityMetrics.compute(density: LiveBrowseDensity.balanced, viewportWidth: 390);
      final compact = LiveBrowseDensityMetrics.compute(
        density: LiveBrowseDensity.compactTable,
        viewportWidth: 390,
        textScale: 1.25,
      );
      expect(gallery.columns, 1);
      expect(balanced.columns, 2);
      expect(compact.columns, 1);
      expect(compact.showCover, isFalse);
      expect(compact.rowHeight, lessThan(balanced.rowHeight));

      await tester.pumpWidget(
        _app(
          const Padding(
            padding: EdgeInsets.all(12),
            child: LiveCompactRoomTableRow(
              title: '极客密表测试直播间 · 万级关注快速扫台',
              anchorName: '测试主播',
              platformName: '哔哩哔哩',
              isLive: true,
              audienceText: '4.5万',
              durationText: '1h20m',
            ),
          ),
          textScale: 1.25,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('极客密表测试直播间 · 万级关注快速扫台'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'LiveIslandHost promotes frontmost undo action focus after top toast expires and handles ActivateIntent',
      (tester) async {
        var undone = 0;
        late BuildContext hostCtx;
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(navigationMode: NavigationMode.directional),
            child: LiveUiScope(
              config: const LiveUiConfig(),
              child: MaterialApp(
                home: LiveIslandHost(
                  child: Builder(
                    builder: (ctx) {
                      hostCtx = ctx;
                      return const Scaffold();
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        LiveIsland.showUndo(hostCtx, message: '已取消关注', onUndo: () => undone++);
        await tester.pump();
        LiveIsland.show(hostCtx, '已刷新列表', duration: const Duration(milliseconds: 500));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        final focused = FocusManager.instance.primaryFocus?.context;
        expect(focused, isNotNull);
        Actions.invoke(focused!, const ActivateIntent());
        await tester.pump();
        expect(undone, 1);
      },
    );
  });
}
