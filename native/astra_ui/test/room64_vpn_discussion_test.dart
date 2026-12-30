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

    Future<void> pumpDiscussion(WidgetTester t, ValueChanged<RoomPlan> onSave) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(393, 852);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);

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
            onSave: onSave,
            actions: {for (final id in RoomPlan.allowed.keys) id: () {}},
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets(
      'Zone 4/5 editor toggles scTicker, filterBar, giftMerge and controls LiveDiscussionPanel slots',
      (t) async {
        RoomPlan? saved;
        await pumpDiscussion(t, (p) => saved = p);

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
        await t.ensureVisible(find.text('弹幕快捷筛选条'));
        await t.tap(find.text('弹幕快捷筛选条'));
        await t.pumpAndSettle();

        // Switch to Zone 5 (消息列表) -> toggle giftMerge OFF.
        await t.tap(find.byKey(const ValueKey('room64-zone-5')));
        await t.pumpAndSettle();
        final optScroll = find.descendant(
          of: find.byKey(const ValueKey('room64-options')),
          matching: find.byType(Scrollable),
        ).first;
        await t.scrollUntilVisible(
          find.text('礼物连击合并'),
          200,
          scrollable: optScroll,
        );
        await t.ensureVisible(find.text('礼物连击合并'));
        await t.pumpAndSettle();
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
      'Zone 4 gates highlight settings and saves at most three tools',
      (t) async {
        RoomPlan? saved;
        await pumpDiscussion(t, (p) => saved = p);
        final ticker = find.byKey(const ValueKey('test-sc-ticker'));
        expect(ticker, findsOneWidget);
        await t.longPress(find.byKey(const ValueKey('room64-drag-tabs')));
        await t.pumpAndSettle();
        final options = find.byKey(const ValueKey('room64-options'));
        final preview = find.byKey(const ValueKey('room64-zone4-preview'));
        expect(find.descendant(of: options, matching: preview), findsOneWidget);
        expect(find.descendant(of: preview, matching: find.text('醒目留言')), findsOneWidget);
        SwitchListTile tile(String label) =>
            t.widget(find.widgetWithText(SwitchListTile, label));
        const dependent = ['醒目留言在前', '置顶醒目留言倒计时条'];
        for (final label in dependent) {
          expect(tile(label).onChanged, isNotNull);
        }
        await t.tap(find.text('显示醒目留言入口'));
        await t.pumpAndSettle();
        for (final label in dependent) {
          expect(tile(label).onChanged, isNull);
        }
        expect(find.descendant(of: preview, matching: find.text('醒目留言')), findsNothing);

        final scroll = find.descendant(of: options, matching: find.byType(Scrollable)).first;
        const tools = ['recent', 'filter', 'stats'];
        for (final id in tools) {
          final chip = find.widgetWithText(ActionChip, '${roomToolInfo64(id).$1} ＋');
          await t.scrollUntilVisible(chip, 180, scrollable: scroll);
          await t.ensureVisible(chip);
          await t.pumpAndSettle();
          await t.tap(chip);
          await t.pumpAndSettle();
        }
        await t.scrollUntilVisible(find.textContaining('当前工具 (3/3)'), -160, scrollable: scroll);
        expect(find.textContaining('当前工具 (3/3)'), findsOneWidget);
        final remaining = find.descendant(
          of: options,
          matching: find.byWidgetPredicate((w) => w is ActionChip && w.avatar != null),
        );
        await t.scrollUntilVisible(remaining.first, 160, scrollable: scroll);
        expect(remaining, findsNWidgets(4));
        for (final chip in t.widgetList<ActionChip>(remaining)) {
          expect(chip.onPressed, isNull);
        }
        await t.tap(find.byKey(const ValueKey('room64-save')));
        await t.pumpAndSettle();
        expect(options, findsNothing);
        expect(saved!.rows[4], tools);
        expect(saved!.flag('highlights'), isFalse);
        expect(saved!.flag('scTicker'), isTrue);
        expect(ticker, findsNothing);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'Quality, more, subtitles, chat and VPN share the sheet below the video',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(393, 852);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);

        final actions = <String>[];
        final spec = SurfaceSpec64(
          ['route.LivePlay--android', 393, 852, false, 'live', '默认', '0.main', ''],
          {'title': '直播间', 'group': 'room'},
        );
        final plan = RoomPlan.standard().move('vpn', 2)!.move('cap', 2)!;
        final visit = StudioVisit64();
        Widget room() => MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.light),
            home: SurfaceFrame64(
              key: UniqueKey(),
              visit: visit,
              spec: spec,
              roomPlan: plan,
              reduce: true,
              onAction: actions.add,
              image: (_) => _samplePng,
            ),
          );
        await t.pumpWidget(room());
        await t.pumpAndSettle();

        // 1. Default Studio VPN pill displays 28ms (aligned 1:1 with tokyo JP-Tokyo-01 · 28ms).
        expect(find.byKey(const ValueKey('live-control-vpn')), findsOneWidget);
        expect(find.text('28ms'), findsOneWidget);

        Rect sheetBounds() {
          final panel = t.widget<SurfacePanel64>(find.byType(SurfacePanel64));
          expect(panel.compact, isFalse);
          expect(panel.grouped, isTrue);
          expect(find.byType(PanelTitle64), findsOneWidget);
          expect(find.byType(RoomSheetTitle), findsNothing);
          return panel.bounds;
        }

        await t.tap(find.byKey(const ValueKey('live-quality')));
        await t.pumpAndSettle();
        await t.tap(find.textContaining('画质 ·'));
        await t.pumpAndSettle();
        expect(find.text('画质'), findsOneWidget);
        final bounds = sheetBounds();
        expect(bounds.top, greaterThanOrEqualTo(250));
        expect(bounds, Rect.fromLTRB(0, 60 + 393 * 9 / 16, 393, 852));
        await t.tap(find.byTooltip('关闭'));
        await t.pumpAndSettle();

        for (final (key, title) in const [
          ('room64-menu', '更多操作'),
          ('live-control-cap', '实时字幕与翻译'),
          ('live-control-chatSettings', '弹幕设置'),
        ]) {
          await t.tap(find.byKey(ValueKey(key)));
          await t.pumpAndSettle();
          expect(find.text(title), findsOneWidget);
          expect(sheetBounds(), bounds, reason: title);
          await t.tap(find.byTooltip('关闭'));
          await t.pumpAndSettle();
        }

        for (final (key, zone) in [('room64-menu', 1), ('room64-drag-tabs', 4)]) {
          await t.longPress(find.byKey(ValueKey(key)));
          await t.pumpAndSettle();
          expect(find.text('布局与操作'), findsOneWidget);
          expect(find.byKey(ValueKey('room64-content-$zone')), findsOneWidget);
          expect(sheetBounds(), bounds, reason: key);
          await t.tap(find.text('取消'));
          await t.pumpAndSettle();
        }

        await t.tap(find.byKey(const ValueKey('live-control-vpn')));
        await t.pumpAndSettle();
        expect(find.text('代理节点'), findsOneWidget);
        expect(sheetBounds(), bounds);
        expect(find.byKey(const ValueKey('room64-vpn-failover')), findsOneWidget);
        expect(find.byKey(const ValueKey('room64-vpn-opt-tokyo')), findsOneWidget);
        expect(find.byKey(const ValueKey('room64-vpn-opt-hk')), findsOneWidget);
        expect(find.byKey(const ValueKey('room64-vpn-opt-sg')), findsOneWidget);

        // Failover cycles tokyo (28ms) -> hk (36ms) and closes the drawer.
        await t.tap(find.byKey(const ValueKey('room64-vpn-failover')));
        await t.pumpAndSettle();
        expect(find.text('36ms'), findsOneWidget);

        // Reopen and failover again -> sg (44ms).
        await t.tap(find.byKey(const ValueKey('live-control-vpn')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('room64-vpn-failover')));
        await t.pumpAndSettle();
        expect(find.text('44ms'), findsOneWidget);

        // Reopen and switch to Direct (直连).
        await t.tap(find.byKey(const ValueKey('live-control-vpn')));
        await t.pumpAndSettle();
        await t.scrollUntilVisible(
          find.byKey(const ValueKey('room64-vpn-opt-direct')),
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await t.tap(find.byKey(const ValueKey('room64-vpn-opt-direct')));
        await t.pumpAndSettle();
        expect(find.text('直连'), findsOneWidget);
        await t.pumpWidget(room());
        await t.pumpAndSettle();
        expect(find.text('直连'), findsOneWidget);

        // Reopen and tap footer link -> closes popup and dispatches proxy.hub.
        await t.tap(find.byKey(const ValueKey('live-control-vpn')));
        await t.pumpAndSettle();
        await t.scrollUntilVisible(
          find.byKey(const ValueKey('room64-vpn-open-hub')),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await t.tap(find.byKey(const ValueKey('room64-vpn-open-hub')));
        await t.pumpAndSettle();
        expect(actions, contains('proxy.hub'));
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'Short portrait sheets stay below video with a Zone 1 tool and 2x text',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(400, 500);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);
        final plan = RoomPlan.standard().move('listen', 1)!.move('vpn', 2)!;
        await t.pumpWidget(MaterialApp(
          home: SurfaceFrame64(
            spec: SurfaceSpec64(
              ['route.LivePlay--android', 400, 500, false, 'live', '默认', '0.main', ''],
              {'title': '直播间', 'group': 'room'},
            ),
            fontScale: 2,
            roomPlan: plan,
            reduce: true,
            onAction: (_) {},
            image: (_) => _samplePng,
          ),
        ));
        await t.pumpAndSettle();
        final room = find.byType(PortraitRoom64);
        expect(MediaQuery.textScalerOf(t.element(room)), const TextScaler.linear(2.0));
        final video = find.byWidget(t.widget<PortraitRoom64>(room).video);
        final expectedVideoBottom = t.getRect(video).bottom;
        expect(expectedVideoBottom, 500 - 144);
        final menu = find.byKey(const ValueKey('room64-menu'));
        for (final title in ['代理节点', '更多操作', '布局与操作']) {
          final edit = title == '布局与操作';
          if (edit) {
            await t.longPress(menu);
          } else {
            await t.tap(title == '更多操作' ? menu : find.byKey(const ValueKey('live-control-vpn')));
          }
          await t.pumpAndSettle();
          expect(t.widget<PanelTitle64>(find.byType(PanelTitle64)).title, title);
          final panel = t.widget<SurfacePanel64>(find.byType(SurfacePanel64));
          expect(panel.bounds.top, greaterThanOrEqualTo(expectedVideoBottom), reason: title);
          expect(t.takeException(), isNull, reason: title);
          await t.tap(edit ? find.text('取消') : find.byTooltip('关闭'));
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: title);
        }
      },
    );

    testWidgets(
      'more -> vpn -> back stack flow preserves navigation stack and updates subtitle',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(393, 852);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);

        final spec = SurfaceSpec64(
          ['route.LivePlay--android', 393, 852, false, 'live', '默认', '0.main', ''],
          {'title': '直播间', 'group': 'room'},
        );

        await t.pumpWidget(
          MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.dark),
            home: SurfaceFrame64(
              spec: spec,
              reduce: true,
              onAction: (_) {},
              image: (_) => _samplePng,
            ),
          ),
        );
        await t.pumpAndSettle();

        // Open more menu -> tap 代理节点 link.
        await t.tap(find.byKey(const ValueKey('room64-menu')));
        await t.pumpAndSettle();
        expect(find.text('更多操作'), findsOneWidget);
        expect(find.text('代理节点'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(SurfacePanel64),
            matching: find.text('28ms'),
          ),
          findsOneWidget,
        );

        await t.tap(find.text('代理节点'));
        await t.pumpAndSettle();

        // Pushed onto stack: PanelTitle64 shows back button + 代理节点.
        expect(find.byTooltip('返回'), findsOneWidget);
        expect(find.byKey(const ValueKey('room64-vpn-opt-hk')), findsOneWidget);

        // Select HK node inside stack -> stays on VPN subpage with updated state.
        await t.tap(find.byKey(const ValueKey('room64-vpn-opt-hk')));
        await t.pumpAndSettle();
        expect(find.byTooltip('返回'), findsOneWidget);

        // Pop back to 更多操作 -> 代理节点 subtitle & live VPN pill immediately reflect 36ms.
        await t.tap(find.byTooltip('返回'));
        await t.pumpAndSettle();
        expect(find.text('更多操作'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(SurfacePanel64),
            matching: find.text('36ms'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('live-vpn-pill')),
            matching: find.text('36ms'),
          ),
          findsOneWidget,
        );

        await t.tap(find.byTooltip('关闭'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      },
    );

    testWidgets('Subtitle preview follows the shared switch and preset', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(393, 852);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      Map prefs = {};
      await t.pumpWidget(MaterialApp(
        theme: AstraTheme.build(brightness: Brightness.light),
        home: SurfaceFrame64(
          spec: SurfaceSpec64(
            ['route.LivePlay--android', 393, 852, false, 'live', '默认', '0.main', ''],
            {'title': '直播间', 'group': 'room'},
          ),
          previewTool: 'translate',
          onCaptionLayout: (value) => prefs = value,
          reduce: true,
          onAction: (_) {},
          image: (_) => _samplePng,
        ),
      ));
      await t.pumpAndSettle();
      final preview = find.byKey(const ValueKey('room64-subtitle-preview'));
      expect(preview, findsOneWidget);
      await t.tap(find.byKey(const ValueKey('room64-subtitle-toggle')));
      await t.pumpAndSettle();
      expect(prefs['liveRoomEnabled'], isTrue);
      expect(prefs['enabled'], isTrue);
      await t.tap(find.byKey(const ValueKey('room64-sub-preset-cinema')));
      await t.pumpAndSettle();
      expect(prefs['preset'], 'cinema');
      expect(prefs['black'], isTrue);
      await t.tap(find.text('引擎与同步'));
      await t.pumpAndSettle();
      await t.tap(find.text('云端 BYOK'));
      await t.pumpAndSettle();
      expect(find.descendant(of: preview, matching: find.text('云端 BYOK')), findsOneWidget);
    });

    testWidgets(
      'VPN previewTool renders cleanly with zero overflow across narrow, landscape, desktop, and TV',
      (t) async {
        final cases = <(String, double, double, bool, Brightness)>[
          ('narrow', 320, 640, false, Brightness.light),
          ('landscape', 852, 393, false, Brightness.dark),
          ('desktop', 1280, 800, false, Brightness.light),
          ('tv', 1280, 720, true, Brightness.dark),
        ];
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);

        for (final (name, w, h, tv, brightness) in cases) {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = Size(w, h);
          final spec = SurfaceSpec64(
            ['route.LivePlay--$name', w, h, tv, 'live', '默认', '0.main', ''],
            {'title': '直播间', 'group': 'room'},
          );

          await t.pumpWidget(
            MaterialApp(
              key: ValueKey(name),
              theme: AstraTheme.build(brightness: brightness),
              home: SurfaceFrame64(
                spec: spec,
                previewTool: 'vpn',
                reduce: true,
                onAction: (_) {},
                image: (_) => _samplePng,
              ),
            ),
          );
          await t.pumpAndSettle();

          expect(find.byType(PanelTitle64), findsOneWidget, reason: name);
          expect(find.text('代理节点'), findsOneWidget, reason: name);
          expect(
            find.byKey(const ValueKey('room64-vpn-failover')),
            findsOneWidget,
            reason: name,
          );
          expect(t.takeException(), isNull, reason: name);
        }
      },
    );

    testWidgets(
      'ScreenMirror fullscreen preview uses PanelHost64 confirm + PanelTitle64 (zero Dialog.fullscreen)',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(393, 852);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);

        final spec = SurfaceSpec64(
          [
            'route.ScreenMirror--android--connected',
            393,
            852,
            false,
            'workspace',
            '已连接',
            '0.main',
            '',
          ],
          {'title': '屏幕镜像', 'group': 'device'},
        );

        await t.pumpWidget(
          MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.dark),
            home: SurfaceFrame64(
              spec: spec,
              reduce: true,
              onAction: (_) {},
              image: (_) => _samplePng,
            ),
          ),
        );
        await t.pumpAndSettle();

        // Tap 全屏预览 -> opens PanelHost64 confirm modal with PanelTitle64 and zero raw Dialog.
        final verticalScroll = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        );
        await t.scrollUntilVisible(
          find.byTooltip('全屏预览'),
          200,
          scrollable: verticalScroll.first,
        );
        await t.tap(find.byTooltip('全屏预览'));
        await t.pumpAndSettle();

        expect(find.byType(Dialog), findsNothing);
        expect(find.byType(PanelTitle64), findsOneWidget);
        expect(find.byType(SurfacePanel64), findsOneWidget);
        expect(find.byTooltip('退出全屏'), findsOneWidget);
        expect(find.text('停止镜像'), findsOneWidget);

        await t.tap(find.byTooltip('退出全屏'));
        await t.pumpAndSettle();
        expect(find.byTooltip('全屏预览'), findsOneWidget);

        // Reopen and tap 停止镜像 -> disconnects cleanly.
        await t.tap(find.byTooltip('全屏预览'));
        await t.pumpAndSettle();
        await t.tap(find.text('停止镜像'));
        await t.pumpAndSettle();
        expect(find.byType(PanelTitle64), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  });
}
