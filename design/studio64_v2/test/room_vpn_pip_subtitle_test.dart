import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart'
    show CaptionDisplayFormat, LiveCaptionOverlay, SurfacePanel64;
import 'package:purelive_astra_ui/studio64.dart';
import 'package:purelive_studio64_v2/atlas.dart';

void main() {
  testWidgets('Zone 2 shortcuts, live subtitle order and bilingual chat', (t) async {
    final book = (await t.runAsync(() => Atlas64.load()))!;
    final image = MemoryImage(File('samples/brand.png').readAsBytesSync());
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final room = find.byType(PortraitRoom64);
    final overlay = find.byType(LiveCaptionOverlay);
    final toggle = find.byKey(const ValueKey('live-translate-chat-toggle'));
    final pill = find.byKey(const ValueKey('live-translate-latency-pill'));
    final targets = find.textContaining('[译]', findRichText: true);
    final sources = find.textContaining('[原]', findRichText: true);

    Future<void> open(String id, int theme, {Map prefs = const {}}) async {
      final spec = book.keys[id]!;
      t.view.physicalSize = Size(spec.width, spec.height);
      await t.pumpWidget(MaterialApp(
        home: SurfaceFrame64(
          key: UniqueKey(),
          spec: spec,
          theme: theme,
          reduce: true,
          captionLayout: {'targetFirst': false, ...prefs},
          image: (_) => image,
          onAction: (_) {},
        ),
      ));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: id);
    }

    Future<void> tap(Finder finder) async {
      await t.tap(finder);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    Future<void> checkTranslation() async {
      expect(t.widget<PortraitRoom64>(room).translate, isTrue);
      final layer = t.widget<LiveCaptionOverlay>(overlay);
      expect(layer.appearance.targetFirst, isFalse);
      final source = find.text(layer.caption!.sourceText);
      final target = find.text(layer.caption!.targetText!);
      expect(t.getTopLeft(source).dy, lessThan(t.getTopLeft(target).dy));
      expect(find.descendant(of: pill, matching: find.text('1.0s')), findsOneWidget);
      expect(find.descendant(of: toggle, matching: find.text('文A')), findsOneWidget);
      expect(targets, findsWidgets);
      expect(sources, findsWidgets);
      await tap(toggle);
      expect(targets, findsNothing);
      expect(sources, findsNothing);
      expect(overlay, findsOneWidget);
      await tap(toggle);
      expect(targets, findsWidgets);
      expect(sources, findsWidgets);
    }

    for (final profile in ['android', 'windows']) {
      for (final theme in [1, 2]) {
        await open('route.LivePlay--$profile', theme);
        expect(overlay, findsNothing);
        expect(toggle, findsNothing);
        final plan = t.state<PortraitRoom64State>(room).plan;
        expect(plan.rows[2], ['vpn', 'cap', 'listen', 'pip']);
        for (final id in ['vpn', 'cap']) {
          expect(find.byKey(ValueKey('live-control-$id')).hitTestable(), findsOneWidget);
        }
        await tap(find.byKey(const ValueKey('live-control-cap')));
        expect(find.byKey(const ValueKey('room64-subtitle-preview')), findsOneWidget);
        await tap(find.byKey(const ValueKey('room64-subtitle-toggle')));
        await tap(find.byTooltip('关闭'));
        await checkTranslation();
      }
    }
    await open('translation.live--android', 1);
    await checkTranslation();
    await tap(find.text('醒目留言', findRichText: true));
    expect(find.textContaining('[译] 太阳', findRichText: true), findsOneWidget);
    await tap(toggle);
    expect(targets, findsNothing);
    expect(find.text('Is the sun coming up?', findRichText: true), findsOneWidget);

    await open('route.LivePlay--windows', 2, prefs: {
      'liveRoomEnabled': true,
      'format': 'sourceOnly',
      'ms': 500,
    });
    final layer = t.widget<LiveCaptionOverlay>(overlay);
    expect(layer.appearance.format, CaptionDisplayFormat.sourceOnly);
    expect(layer.caption!.sourceText, 'We made it just in time.');
  });

  testWidgets('5-Zone full customization and interaction matrix', (t) async {
    final book = (await t.runAsync(() => Atlas64.load()))!;
    final image = MemoryImage(File('samples/brand.png').readAsBytesSync());
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final events = <String>[];
    final room = find.byType(PortraitRoom64);
    Finder keyed(String key) => find.byKey(ValueKey(key));
    Future<void> settle() async {
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
    Future<void> tap(Finder target) async {
      await t.tap(target);
      await settle();
    }
    Future<void> open(String id, {bool bilingual = true}) async {
      final spec = book.keys[id]!;
      t.view.physicalSize = Size(spec.width, spec.height);
      await t.pumpWidget(MaterialApp(home: SurfaceFrame64(
        key: UniqueKey(), spec: spec, theme: 1, reduce: true,
        captionLayout: {if (bilingual) 'liveRoomEnabled': true},
        image: (_) => image, onAction: events.add,
      )));
      await settle();
    }
    Future<void> configure(Map<String, int> options, {String tool = 'recent'}) async {
      final state = t.state<PortraitRoom64State>(room);
      final plan = state.plan.clone();
      plan.rows[4] = [tool];
      plan.options.addAll(options);
      state.apply(plan);
      await settle();
    }

    final recent = keyed('live-control-recent');
    final latency = keyed('live-translate-latency-pill');
    final toggle = keyed('live-translate-chat-toggle');
    final tabs = find.byType(TabBar);
    final sc = find.descendant(of: tabs, matching: find.text('醒目留言'));
    final ticker = keyed('studio-live-sc-ticker');
    final strip = keyed('studio-live-filter-strip');
    await open('route.LivePlay--android', bilingual: false);
    expect(t.state<PortraitRoom64State>(room).plan.getValue('scTicker'), 1);
    expect(ticker, findsOneWidget);
    expect(t.widget<TabBar>(tabs).controller!.index, 0);
    expect(find.text('¥30'), findsNothing);
    await tap(find.descendant(of: ticker, matching: find.textContaining('山野来信 · ¥30')));
    expect(t.widget<TabBar>(tabs).controller!.index, 1);
    expect(find.text('山野来信'), findsOneWidget);
    expect(find.text('¥30'), findsOneWidget);

    await open('route.LivePlay--android');
    await configure({'scTicker': 0, 'filterBar': 0});
    for (final item in [recent, latency, toggle, find.byTooltip('消息设置')]) {
      expect(item.hitTestable(), findsOneWidget);
      expect(t.getCenter(item).dy, closeTo(t.getCenter(tabs).dy, 2));
    }
    expect(ticker, findsNothing);
    expect(strip, findsNothing);
    await configure({'reverse': 1, 'centerTabs': 1, 'scTicker': 1, 'filterBar': 1,
      'density': 2, 'stamp': 1, 'badge': 1, 'tint': 1, 'giftMerge': 0});
    expect(t.widget<TabBar>(tabs).tabAlignment, TabAlignment.center);
    expect(t.getCenter(sc).dx, lessThan(t.getCenter(find.text('弹幕列表')).dx));
    expect(ticker, findsOneWidget);
    expect(strip, findsOneWidget);
    expect(find.text('09:41'), findsWidgets);
    expect(find.text('Lv.12'), findsOneWidget);
    final normal = find.text('[译] 我们来得正好。');
    final highlight = find.text('[译] 太阳快升起来了吗？');
    expect(normal, findsOneWidget);
    await tap(find.descendant(of: strip, matching: find.text('醒目留言')));
    expect(highlight, findsOneWidget);
    expect(normal, findsNothing);
    await tap(find.descendant(of: tabs, matching: find.text('弹幕列表')));
    expect(normal, findsOneWidget);
    expect(highlight, findsNothing);
    await tap(sc);
    await tap(toggle);
    expect(find.text('Is the sun coming up?'), findsOneWidget);
    await configure({'highlights': 0, 'stamp': 0, 'badge': 0});
    expect(tabs, findsNothing);
    expect(find.text('[译] 我们来得正好。'), findsOneWidget);
    expect(find.text('Lv.12'), findsNothing);
    await tap(find.descendant(of: strip, matching: find.text('礼物')));
    expect(find.textContaining('送出 星光 × 1', findRichText: true), findsNWidgets(5));
    await configure({'giftMerge': 1});
    expect(find.textContaining('送出 星光 × 5', findRichText: true), findsOneWidget);

    void expectLatency(String label) {
      expect(find.descendant(of: latency, matching: find.text(label)), findsOneWidget);
    }
    expectLatency('1.0s');
    await tap(latency);
    expect(find.text('翻译引擎'), findsOneWidget);
    await tap(find.text('云端 BYOK'));
    await tap(find.byTooltip('关闭'));
    expectLatency('0.6s');
    await tap(latency);
    await t.scrollUntilVisible(
      find.text('+500ms'),
      160,
      scrollable: find.descendant(
        of: find.byType(SurfacePanel64),
        matching: find.byType(Scrollable),
      ).first,
    );
    expect(keyed('room64-sub-offset'), findsOneWidget);
    await tap(find.text('+500ms'));
    await tap(find.byTooltip('关闭'));
    expectLatency('+0.5s');
    final listen = keyed('live-control-listen');
    final stage = keyed('live-audio-only-stage');
    await tap(listen);
    expect(stage, findsOneWidget);
    expect(t.widget<PortraitRoom64>(room).audio, isTrue);
    await tap(listen);
    expect(stage, findsNothing);
    await tap(listen);
    await tap(stage);
    expect(stage, findsNothing);
    await tap(keyed('live-control-playPause'));
    await tap(keyed('live-control-refresh'));
    expect(t.widget<PortraitRoom64>(room).paused, isFalse);
    expect(find.text('已刷新直播流 · 1080P60'), findsOneWidget);
    final toast = keyed('live-room-toast');
    await tap(toast);
    expect(toast, findsNothing);
    final state = t.state<PortraitRoom64State>(room);
    state.apply(state.plan.clone()..rows[2] = ['listen', 'snap']);
    await settle();
    await tap(keyed('live-control-snap'));
    expect(find.text('已保存高清截图（演示）'), findsOneWidget);
    expect(events, containsAllInOrder(['listen', 'reload', 'snap']));
    await tap(toast);
    await tap(recent);
    final panel = find.byType(SurfacePanel64);
    expect(find.descendant(of: panel, matching: find.text('这里是哪里呀？')), findsOneWidget);
    await tap(find.byTooltip('关闭'));
    await configure({}, tool: 'stats');
    await tap(keyed('live-control-stats'));
    expect(find.descendant(of: panel, matching: find.text('18.6 万人气')), findsOneWidget);
    await tap(find.byTooltip('关闭'));
    await open('translation.live--windows');
    await configure({'filterBar': 1});
    expect(find.ancestor(of: recent, matching: find.byType(Room64Scope)), findsWidgets);
    expect(strip, findsOneWidget);
    expect(keyed('live-control-style'), findsOneWidget);
  });

  testWidgets('VPN drawer parity, 3-tab Subtitle Studio, and 7-state PiP scenarios', (t) async {
    final book = (await t.runAsync(() => Atlas64.load()))!;
    final image = MemoryImage(File('samples/brand.png').readAsBytesSync());
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);

    Future<void> open(String id, {int theme = 2}) async {
      final spec = book.keys[id]!;
      t.view.physicalSize = Size(spec.width, spec.height);
      await t.pumpWidget(MaterialApp(
        home: SurfaceFrame64(
          key: UniqueKey(),
          spec: spec,
          theme: theme,
          reduce: true,
          image: (_) => image,
          onAction: (_) {},
        ),
      ));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: id);
    }

    // 1. VPN drawer geometry + grouped/compact parity with `more` drawer on desktop & mobile.
    for (final profile in ['android', 'windows']) {
      await open('route.LivePlay--$profile');
      await t.tap(find.byKey(const ValueKey('room64-menu')));
      await t.pumpAndSettle();
      final morePanel = t.widget<SurfacePanel64>(find.byType(SurfacePanel64));
      final moreRect = t.getRect(find.byType(SurfacePanel64));
      expect(morePanel.grouped, isTrue);
      expect(morePanel.compact, isFalse);
      await t.tap(find.byTooltip('关闭'));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('live-control-vpn')));
      await t.pumpAndSettle();
      final vpnPanel = t.widget<SurfacePanel64>(find.byType(SurfacePanel64));
      final vpnRect = t.getRect(find.byType(SurfacePanel64));
      expect(vpnPanel.grouped, isTrue, reason: profile);
      expect(vpnPanel.compact, isFalse, reason: profile);
      expect(vpnRect, moreRect, reason: 'VPN and more drawers must match 1:1 on $profile');
      await t.tap(find.byTooltip('关闭'));
      await t.pumpAndSettle();
      if (profile == 'android') {
        expect(vpnRect.top, greaterThanOrEqualTo(250));
      } else {
        expect(vpnRect.left, greaterThan(t.view.physicalSize.width / 2));
      }
      for (final button in [find.byKey(const ValueKey('live-control-cap')), find.byTooltip('消息设置')]) {
        await t.tap(button);
        await t.pumpAndSettle();
        expect(t.getRect(find.byType(SurfacePanel64)), moreRect, reason: profile);
        await t.tap(find.byTooltip('关闭'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }
    }

    // 2. Full 3-tab Subtitle Design Studio controls.
    await open('route.LivePlay--windows');
    await t.tap(find.byKey(const ValueKey('live-control-cap')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('room64-subtitle-preview')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('room64-subtitle-toggle')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('room64-sub-preset-cinema')));
    await t.pumpAndSettle();
    await t.tap(find.text('引擎与同步'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('room64-sub-offset')), findsOneWidget);
    await t.tap(find.text('+500ms'));
    await t.pumpAndSettle();
    expect(find.text('+500 ms'), findsWidgets);
    await t.tap(find.text('聊天与记录'));
    await t.pumpAndSettle();
    expect(find.text('导出双语 SRT'), findsOneWidget);

    // 3. All 7 PiP states + aspect ratios + live PiP bilingual captions & translated danmaku.
    await open('route.LivePlay--windows--pip');
    expect(find.byKey(const ValueKey('pip-scenario-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('pip-live-captions')), findsOneWidget);
    expect(find.text('译'), findsOneWidget);
    expect(find.textContaining('Look at the snow mountain!'), findsOneWidget);
    final strip = find.byKey(const ValueKey('pip-scenario-strip'));
    for (final (label, stateKey) in const [
      ('纯净', 'pip-state-clean'),
      ('暂停', 'pip-state-paused'),
      ('缓冲重连', 'pip-state-buffering'),
      ('下播', 'pip-state-offline'),
      ('音频胶囊', 'pip-state-audio'),
      ('贴边收纳', 'pip-state-docked'),
      ('播放控制', 'pip-state-normal'),
    ]) {
      final chip = find.descendant(of: strip, matching: find.text(label));
      await t.ensureVisible(chip);
      await t.tap(chip);
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey(stateKey)), findsOneWidget, reason: label);
      expect(t.takeException(), isNull, reason: label);
    }
    for (final ratio in ['9:16', '1:1', '16:9']) {
      final chip = find.descendant(of: strip, matching: find.text(ratio));
      await t.ensureVisible(chip);
      await t.tap(chip);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: ratio);
    }

    // 4. Audio-capsule pause syncs playback command cleanly on pause and restore.
    final events = <String>[];
    final pipSpec = book.keys['route.LivePlay--windows--pip']!;
    t.view.physicalSize = Size(pipSpec.width, pipSpec.height);
    await t.pumpWidget(MaterialApp(
      home: SurfaceFrame64(
        key: UniqueKey(),
        spec: pipSpec,
        theme: 2,
        reduce: true,
        image: (_) => image,
        onAction: events.add,
      ),
    ));
    await t.pumpAndSettle();
    final audioChip = find.descendant(
      of: find.byKey(const ValueKey('pip-scenario-strip')),
      matching: find.text('音频胶囊'),
    );
    await t.tap(audioChip);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('pip-state-audio')), findsOneWidget);
    await t.tap(find.byTooltip('暂停'));
    await t.pumpAndSettle();
    expect(find.byTooltip('继续播放'), findsOneWidget, reason: 'audio pause button did not toggle paused! events=$events');
    expect(events.where((e) => e == 'play').length, 1, reason: 'events=$events');
    await t.tap(find.byTooltip('恢复画面'));
    await t.pumpAndSettle();
    expect(events.where((e) => e == 'play').length, 2);
  });
}
