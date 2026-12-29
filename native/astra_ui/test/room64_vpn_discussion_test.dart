import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

// 1x1 transparent PNG for Studio SurfaceFrame64 preview tests.
final _samplePng = MemoryImage(
  Uint8List.fromList(const [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
    0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
    0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  ]),
);

void main() {
  group('RoomPlan vpn slot and Zone 4/5 flags', () {
    const vpn = 'vpn';

    test('standard rows match legacy JSON and VPN fits only zones 1–3', () {
      final plan = RoomPlan.standard();
      final legacy = RoomPlan.decode(
        '{"version":1,"rows":[[],["follow"],["listen","pip"],'
        '["play","reload","dan","tune","quality","full"],[],[],["style"]],'
        '"options":{},"pins":[],"groups":{}}',
      )!;
      expect(plan.toMap(), legacy.toMap());
      expect(
        [for (var z = 1; z <= 6; z++) if (plan.accepts(vpn, z)) z],
        [1, 2, 3],
      );
      expect(
        ['scTicker', 'filterBar', 'giftMerge'].map(legacy.getValue),
        [1, 0, 1],
      );
      expect(roomToolInfo64(vpn), ('代理节点', Icons.vpn_lock_rounded));
    });

    test('move, exchange, remove and pin VPN', () {
      final plan = RoomPlan.standard().move(vpn, 1)!.move(vpn, 2)!;
      expect(plan.exchange()!.zone(vpn), 3);
      expect(plan.move(vpn, 0)!.zone(vpn), -1);
      plan.pins.add(vpn);
      expect(
        [plan.move(vpn, 3), plan.move(vpn, 0), plan.exchange()],
        everyElement(isNull),
      );
    });

    for (final key in ['scTicker', 'filterBar', 'giftMerge']) {
      test('$key accepts only 0 and 1 and round-trips with VPN', () {
        final plan = RoomPlan.standard().move(vpn, 3)!;
        for (final value in [-1, 0, 1, 2]) {
          plan.options[key] = value;
          final valid = value == 0 || value == 1;
          expect(plan.valid, valid);
          expect(
            RoomPlan.decode(plan.toMap())?.toMap(),
            valid ? plan.toMap() : null,
          );
        }
      });
    }
  });

  group('PortraitRoom64 VPN badge & editor toggles', () {
    testWidgets(
      'renders active VPN status pill in lane with >=44dp hit target, zero overflow, and action dispatch',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(393, 852);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);

        var vpnTaps = 0;
        final plan = RoomPlan.standard().move('vpn', 2)!;

        await t.pumpWidget(
          MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.dark),
            home: PortraitRoom64(
              title: 'Tokyo Night Walk',
              host: 'Twitch',
              quality: '原画 1080P60',
              initial: plan,
              vpnLabel: '38ms',
              vpnActive: true,
              video: const ColoredBox(color: Colors.black),
              discussion: LiveDiscussionPanel(
                messagesLabel: '弹幕列表',
                onMessages: () {},
                onHighlights: () {},
                count: 12,
                settings: DiscussionAction(
                  '设置',
                  const Icon(Icons.settings),
                  () {},
                ),
                messages: const Text('消息'),
                composer: LocalMessageBar(onSend: (_) {}),
              ),
              onBack: () {},
              onMore: () {},
              actions: {
                for (final id in RoomPlan.allowed.keys)
                  id: () {
                    if (id == 'vpn') vpnTaps++;
                  },
              },
            ),
          ),
        );
        await t.pumpAndSettle();

        final vpnBtn = find.byKey(const ValueKey('live-control-vpn'));
        expect(vpnBtn, findsOneWidget);
        expect(find.byKey(const ValueKey('live-vpn-pill')), findsOneWidget);
        expect(find.text('38ms'), findsOneWidget);
        expect(t.getRect(vpnBtn).height, greaterThanOrEqualTo(44));
        expect(t.getRect(vpnBtn).width, greaterThanOrEqualTo(44));

        await t.tap(vpnBtn);
        await t.pumpAndSettle();
        expect(vpnTaps, 1);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'Zone 4/5 editor toggles scTicker, filterBar, giftMerge and controls LiveDiscussionPanel slots',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(393, 852);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);

        RoomPlan? saved;
        await t.pumpWidget(
          MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.light),
            home: PortraitRoom64(
              title: '雪山日出',
              host: '户外',
              quality: '原画 1080P60',
              video: const ColoredBox(color: Colors.black),
              discussion: LiveDiscussionPanel(
                messagesLabel: '弹幕列表',
                onMessages: () {},
                onHighlights: () {},
                count: 8,
                scTicker: const SizedBox(
                  key: ValueKey('test-sc-ticker'),
                  height: 32,
                  child: Center(child: Text('SC 倒计时条')),
                ),
                filterStrip: const SizedBox(
                  key: ValueKey('test-filter-strip'),
                  height: 32,
                  child: Center(child: Text('弹幕筛选条')),
                ),
                jumpToLatest: FilledButton(
                  key: const ValueKey('test-jump-latest'),
                  onPressed: () {},
                  child: const Text('回到底部 + 12 条新弹幕'),
                ),
                settings: DiscussionAction(
                  '设置',
                  const Icon(Icons.settings),
                  () {},
                ),
                messages: ListView.builder(
                  itemCount: 30,
                  itemBuilder: (_, i) => Text('消息 #$i'),
                ),
                composer: LocalMessageBar(onSend: (_) {}),
              ),
              onBack: () {},
              onMore: () {},
              onSave: (p) => saved = p,
              actions: {for (final id in RoomPlan.allowed.keys) id: () {}},
            ),
          ),
        );
        await t.pumpAndSettle();

        // Default flags: scTicker=1 (visible), filterBar=0 (hidden), jumpToLatest visible.
        expect(find.byKey(const ValueKey('test-sc-ticker')), findsOneWidget);
        expect(find.byKey(const ValueKey('test-filter-strip')), findsNothing);
        expect(find.byKey(const ValueKey('test-jump-latest')), findsOneWidget);

        // Verify unread SC badge uses tabular figures.
        final badgeText = t.widget<Text>(find.text('8'));
        expect(
          badgeText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Open Layout Editor via long press on menu button.
        await t.longPress(find.byKey(const ValueKey('room64-menu')));
        await t.pumpAndSettle();

        // Switch to Zone 4 (聊天标签) -> toggle scTicker OFF and filterBar ON.
        await t.tap(find.byKey(const ValueKey('room64-zone-4')));
        await t.pumpAndSettle();
        await t.tap(find.text('置顶醒目留言倒计时条'));
        await t.pumpAndSettle();
        await t.tap(find.text('弹幕快捷筛选条'));
        await t.pumpAndSettle();

        // Switch to Zone 5 (消息列表) -> toggle giftMerge OFF.
        await t.tap(find.byKey(const ValueKey('room64-zone-5')));
        await t.pumpAndSettle();
        await t.scrollUntilVisible(
          find.text('礼物连击合并'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await t.tap(find.text('礼物连击合并'));
        await t.pumpAndSettle();

        // Save layout changes.
        await t.tap(find.byKey(const ValueKey('room64-save')));
        await t.pumpAndSettle();

        expect(saved, isNotNull);
        expect(saved!.flag('scTicker'), isFalse);
        expect(saved!.flag('filterBar'), isTrue);
        expect(saved!.flag('giftMerge'), isFalse);

        // LiveDiscussionPanel reflects updated RoomPlan flags immediately!
        expect(find.byKey(const ValueKey('test-sc-ticker')), findsNothing);
        expect(find.byKey(const ValueKey('test-filter-strip')), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'Studio live room opens interactive PanelHost64 VPN quick node & failover tray',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(393, 852);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);

        final spec = SurfaceSpec64(
          ['route.LivePlay--android', 393, 852, false, 'live', '默认', '0.main', ''],
          {'title': '直播间', 'group': 'room'},
        );
        final plan = RoomPlan.standard().move('vpn', 2)!;

        await t.pumpWidget(
          MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.light),
            home: SurfaceFrame64(
              spec: spec,
              roomPlan: plan,
              reduce: true,
              onAction: (_) {},
              image: (_) => _samplePng,
            ),
          ),
        );
        await t.pumpAndSettle();

        // Initial Studio VPN pill displays 38ms.
        expect(find.byKey(const ValueKey('live-control-vpn')), findsOneWidget);
        expect(find.text('38ms'), findsOneWidget);

        // Tap VPN slot -> opens interactive PanelHost64 tray.
        await t.tap(find.byKey(const ValueKey('live-control-vpn')));
        await t.pumpAndSettle();
        expect(find.text('代理节点与快捷切换'), findsOneWidget);
        expect(find.byKey(const ValueKey('room64-vpn-failover')), findsOneWidget);
        expect(find.byKey(const ValueKey('room64-vpn-opt-sg')), findsOneWidget);
        expect(find.byKey(const ValueKey('room64-vpn-opt-direct')), findsOneWidget);

        // Select SG-Edge-01 -> closes tray and updates live pill to 44ms.
        await t.tap(find.byKey(const ValueKey('room64-vpn-opt-sg')));
        await t.pumpAndSettle();
        expect(find.text('44ms'), findsOneWidget);

        // Reopen tray and switch to Direct (直连).
        await t.tap(find.byKey(const ValueKey('live-control-vpn')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('room64-vpn-opt-direct')));
        await t.pumpAndSettle();
        expect(find.text('直连'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  });
}
