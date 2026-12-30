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
