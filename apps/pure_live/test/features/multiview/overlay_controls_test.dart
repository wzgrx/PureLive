import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';
import 'package:pure_live/features/multiview/widgets/overlay_controls.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/danmaku/danmaku_color_palette.dart';
import 'package:pure_live/tv/settings/tv_settings_style.dart';
import 'package:pure_live/tv/tv_theme.dart';

import '../../qa_capture.dart';
import '../../support.dart';
import '../live_play/live_play_support.dart';
import 'multiview_support.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _turn(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  if (finder.evaluate().isEmpty) {
    final scroll = find.descendant(of: _key('overlay-options-scroll').last, matching: find.byType(Scrollable));
    tester.state<ScrollableState>(scroll.last).position.jumpTo(0);
    await tester.pump();
    await tester.scrollUntilVisible(finder, 180, scrollable: scroll.last, maxScrolls: 40);
  }
  for (var attempt = 0; attempt < 2; attempt++) {
    await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    if (finder.hitTestable().evaluate().isNotEmpty) break;
  }
  expect(finder.hitTestable(), findsOneWidget, reason: 'the real target must be visible before tapping');
  await tester.runAsync(() async {
    await tester.tap(finder);
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
}

final class _Harness {
  new(this.store, this.controller, this.engines);
  final LiveStore store;
  final MultiviewController controller;
  final List<FakeEngine> engines;
}

Future<_Harness> _mount(
  WidgetTester tester, {
  Size size = const Size(960, 740),
  double textScale = 1,
  bool tv = false,
  Future<void> Function(int)? onPick,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await prepareQaFonts(tester);
  final h = (await tester.runAsync(() async {
    await loadStrings();
    final store = await memoryStore();
    final engines = <FakeEngine>[];
    final c = MultiviewController(
      siteOf: (_) => RoomsSite(),
      newSession: () {
        final engine = FakeEngine();
        engines.add(engine);
        return fakeSession(engine);
      },
      danmakuFor: (_) => FakeDanmaku(),
      danmakuSupports: (_) => true,
      store: store,
      maxCells: 6,
    );
    await c.start();
    await c.assign(0, pickRoom('1'));
    await c.assign(1, pickRoom('2'));
    await c.setAudioFocus(0);
    final look = const LiveTheme().light;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: look,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: TvTheme(
            palette: TvPalette.of(look.colorScheme),
            child: tv ? TvSettingsStyle(child: child!) : child!,
          ),
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              key: const ValueKey('open-controls'),
              onPressed: () => unawaited(showMultiviewOverlayControls(context, c, nativeTv: tv, onPick: onPick)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    return _Harness(store, c, engines);
  }))!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    await tester.runAsync(() async {
      h.controller.dispose();
      await h.controller.retirement;
      await h.store.close();
    });
  });
  await _tap(tester, _key('open-controls'));
  return h;
}

void main() {
  testWidgets('2-tab overlay sheet applies live anchor and presets with zero nested dialogs', (tester) async {
    final h = await _mount(tester);
    final c = h.controller;
    final sessions = c.cells.take(2).map((cell) => cell.session).toList();
    expect(c.overlayConfig.enabled, isFalse);
    expect(
      Theme.of(tester.element(_key('overlay-options'))).brightness,
      Brightness.dark,
      reason: '2-tab overlay sheet is Forced-Dark even in Light theme',
    );
    expect(_key('overlay-anchor-preview'), findsOneWidget);
    await _tap(tester, _key('overlay-enabled'));
    expect(c.overlayProjection!.visibleIndices, [0, 1]);
    expect(c.overlayConfig.requestedAuxCount, 1);
    // Single-tap anchor move directly on the live 9-point preview canvas (zero nested dialog).
    await _tap(tester, _key('overlay-anchor-center'));
    expect(c.overlayConfig.slots[0].anchor, MultiviewOverlayAnchor.center);
    expect(find.byType(AppModalDialog), findsNothing);
    // Single-tap preset chip (zero nested dialog).
    await _tap(tester, _key('overlay-preset-fourCorners'));
    expect(c.overlayConfig.requestedAuxCount, 4);
    expect(c.overlayConfig.slots.take(4).map((slot) => slot.anchor).toSet(), {
      MultiviewOverlayAnchor.topLeft,
      MultiviewOverlayAnchor.topRight,
      MultiviewOverlayAnchor.bottomLeft,
      MultiviewOverlayAnchor.bottomRight,
    });
    expect(c.cells.take(2).map((cell) => cell.session), sessions);
    expect(h.engines, hasLength(2));
    expect(h.engines.every((engine) => engine.opens.length == 1 && !engine.disposed), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('2-tab overlay sheet edits size, border stepper, palette, opacity, badge, and per-slot shape inline', (
    tester,
  ) async {
    final h = await _mount(tester);
    final c = h.controller;
    await _tap(tester, _key('overlay-enabled'));
    // Adjust shared size inline slider on Tab 1 (no showNumberDialog).
    final sizeSlider = _key('overlay-style-size');
    await tester.scrollUntilVisible(
      sizeSlider,
      180,
      scrollable: find.descendant(of: _key('overlay-options-scroll'), matching: find.byType(Scrollable)).first,
    );
    await tester.pump();
    final sliderWidget = tester.widget<Slider>(sizeSlider);
    sliderWidget.onChanged!(35);
    await _turn(tester);
    expect(c.overlayConfig.sharedStyle.scale, .35);

    // Switch to Tab 2 (Appearance) — zero nested modals.
    await _tap(tester, _key('overlay-tab-style'));
    await _tap(tester, _key('overlay-style-border'));
    expect(c.overlayConfig.sharedStyle.borderEnabled, isTrue);
    await _tap(tester, _key('overlay-border-inc'));
    expect(c.overlayConfig.sharedStyle.borderWidth, 1.5);
    expect(find.byType(DanmakuColorPalette), findsOneWidget);
    final firstSwatch = find.byKey(
      ValueKey('danmaku-color-${danmakuColorSwatches.first.toARGB32().toRadixString(16)}'),
    );
    await _tap(tester, firstSwatch);
    expect(c.overlayConfig.sharedStyle.borderArgb, danmakuColorSwatches.first.toARGB32());
    await _tap(tester, _key('overlay-style-theme-color'));
    expect(c.overlayConfig.sharedStyle.borderArgb, isNull);

    // Opacity slider & Show badge toggle inline.
    final opacitySlider = _key('overlay-style-opacity');
    await tester.scrollUntilVisible(
      opacitySlider,
      180,
      scrollable: find.descendant(of: _key('overlay-options-scroll'), matching: find.byType(Scrollable)).first,
    );
    await tester.pump();
    tester.widget<Slider>(opacitySlider).onChanged!(75);
    await _turn(tester);
    expect(c.overlayConfig.sharedStyle.opacity, .75);
    await _tap(tester, _key('overlay-style-show-badge'));
    expect(c.overlayConfig.sharedStyle.showBadge, isFalse);

    // Per-slot override on slot 0 without nested _stylePage dialog.
    await _tap(tester, _key('overlay-scope-slot'));
    await _tap(tester, _key('overlay-style-override'));
    await _tap(tester, _key('overlay-tab-layout'));
    await _tap(tester, _key('overlay-shape-circle'));
    expect(c.overlayConfig.slots[0].styleOverride!.shape, MultiviewOverlayShape.circle);
    expect(c.overlayConfig.sharedStyle.shape, MultiviewOverlayShape.rounded);

    // Slot count chip + toggle slot 0 off/on retains per-slot override.
    await _tap(tester, _key('overlay-count-2'));
    await _tap(tester, _key('overlay-slot-0'));
    expect(c.overlayConfig.slots[0].enabled, isFalse);
    await _tap(tester, _key('overlay-slot-0'));
    expect(c.overlayConfig.slots[0].styleOverride!.shape, MultiviewOverlayShape.circle);
    expect(h.engines.every((engine) => engine.opens.length == 1), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('per-cell danmaku flags survive the independent global switch', (tester) async {
    final h = await _mount(tester);
    final c = h.controller..setDanmakuEnabled(enabled: true);
    await tester.pump();
    await _tap(tester, _key('overlay-enabled'));
    await _tap(tester, _key('overlay-main-danmaku'));
    expect(c.cells[c.overlayProjection!.mainIndex].danmakuEnabled, isFalse);
    await _tap(tester, _key('overlay-slot-0-danmaku'));
    expect(c.cells[1].danmakuEnabled, isFalse);
    await _tap(tester, _key('overlay-danmaku-master'));
    expect(c.danmakuEnabled, isFalse);
    await _tap(tester, _key('overlay-danmaku-master'));
    expect(c.danmakuEnabled, isTrue);
    expect(c.cells.take(2).every((cell) => !cell.danmakuEnabled), isTrue);
    expect(h.engines.every((engine) => engine.opens.length == 1), isTrue);
  });

  testWidgets('room picker callback starts only after the controls route is removed', (tester) async {
    int? selected;
    var dialogPresentAtPick = true;
    final h = await _mount(
      tester,
      onPick: (index) async {
        selected = index;
        dialogPresentAtPick = _key('overlay-options').evaluate().isNotEmpty;
      },
    );
    await _tap(tester, _key('overlay-enabled'));
    await _tap(tester, _key('overlay-slot-0-room'));
    await _turn(tester);
    expect(selected, 1);
    expect(dialogPresentAtPick, isFalse);
    expect(_key('overlay-options'), findsNothing);
    expect(h.engines, hasLength(2));
  });

  for (final (size, scale, tv, name) in [
    (const Size(320, 740), 2.0, false, 'phone-320-large'),
    (const Size(740, 320), 2.0, false, 'landscape-740-large'),
    (const Size(960, 540), 1.0, true, 'tv-960'),
  ]) {
    testWidgets('overlay controls stay readable and closable at $name', (tester) async {
      final h = await _mount(tester, size: size, textScale: scale, tv: tv);
      final hint = find.text(i18n('multiview_overlay_hint'));
      expect(hint, findsOneWidget);
      if (tv) {
        final paragraph = tester.renderObject<RenderParagraph>(hint);
        final foreground = paragraph.text.style!.color!.computeLuminance();
        final background = TvTheme.of(tester.element(hint)).raised.computeLuminance();
        final contrast = foreground > background
            ? (foreground + .05) / (background + .05)
            : (background + .05) / (foreground + .05);
        expect(
          contrast,
          greaterThanOrEqualTo(4.5),
          reason: 'explanations must remain readable on the actual dark TV dialog',
        );
      }
      await _tap(tester, _key('overlay-enabled'));
      expect(h.controller.overlayConfig.enabled, isTrue);
      await captureQaFrame(tester, 'issue325-controls-$name');
      if (tv) {
        await _tap(tester, _key('overlay-shared-style'));
        await _tap(tester, _key('overlay-style-size'));
        expect(find.text('35%'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await _turn(tester);
        await _tap(tester, _key('overlay-options-close').last);
        await _tap(tester, _key('overlay-options-close'));
      } else {
        await _tap(tester, _key('overlay-tab-style'));
        await _tap(tester, _key('overlay-style-border'));
        expect(h.controller.overlayConfig.sharedStyle.borderEnabled, isTrue);
        await captureQaFrame(tester, 'issue325-controls-$name-tab2');
        await _tap(tester, _key('overlay-options-close'));
      }
      expect(_key('overlay-options'), findsNothing);
      expect(h.engines.every((engine) => engine.opens.length == 1), isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
