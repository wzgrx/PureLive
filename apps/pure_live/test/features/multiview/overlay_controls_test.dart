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
  // Finish the field's native caret/inset reveal before scrolling a different
  // target into view; the real tap must not race its pending reveal callback.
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
  testWidgets('overlay controls apply real presets after custom anchors without reloading sessions', (tester) async {
    final h = await _mount(tester);
    final c = h.controller;
    final sessions = c.cells.take(2).map((cell) => cell.session).toList();
    expect(c.overlayConfig.enabled, isFalse);
    await _tap(tester, _key('overlay-enabled'));
    expect(c.overlayProjection!.visibleIndices, [0, 1]);
    expect(c.overlayConfig.requestedAuxCount, 1);
    await _tap(tester, _key('overlay-slot-0-anchor'));
    await _tap(tester, find.text(i18n('multiview_overlay_center')).last);
    expect(c.overlayConfig.slots[0].anchor, MultiviewOverlayAnchor.center);
    await _tap(tester, _key('overlay-presets'));
    await _tap(tester, find.text(i18n('multiview_overlay_preset_fourCorners')).last);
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

  testWidgets('shared numeric size and per-slot shape retain overrides across disabling a role', (tester) async {
    final h = await _mount(tester);
    final c = h.controller;
    await _tap(tester, _key('overlay-enabled'));
    await _tap(tester, _key('overlay-shared-style'));
    await _tap(tester, _key('overlay-style-size'));
    await _tap(tester, find.text('35%').last);
    expect(c.overlayConfig.sharedStyle.scale, .35);
    await _tap(tester, _key('overlay-style-border'));
    expect(c.overlayConfig.sharedStyle.borderEnabled, isTrue);
    await _tap(tester, _key('overlay-options-close').last);
    await _tap(tester, _key('overlay-slot-0-style'));
    await _tap(tester, _key('overlay-style-override'));
    await _tap(tester, _key('overlay-style-shape'));
    await _tap(tester, find.text(i18n('multiview_overlay_circle')).last);
    expect(c.overlayConfig.slots[0].styleOverride!.shape, MultiviewOverlayShape.circle);
    expect(c.overlayConfig.sharedStyle.shape, MultiviewOverlayShape.rounded);
    await _tap(tester, _key('overlay-options-close').last);
    await _tap(tester, _key('overlay-count'));
    await _tap(tester, find.text('2').last);
    await _tap(tester, _key('overlay-slot-0'));
    expect(c.overlayConfig.slots[0].enabled, isFalse);
    expect(
      _key('overlay-slot-0-style'),
      findsNothing,
      reason: 'a disabled role keeps its toggle without redundant controls',
    );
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
      await _tap(tester, _key('overlay-shared-style'));
      await _tap(tester, _key('overlay-style-size'));
      expect(find.text('35%'), findsOneWidget);
      // Simulate the available area with the on-screen keyboard open; the
      // native number presenter or ordinary presets must remain dismissible.
      if (!tv) {
        expect(
          _key('app-dialog-compact-scroll'),
          findsNothing,
          reason: 'normal available height keeps the pinned frame',
        );
        await tester.enterText(find.byType(TextField).last, '99');
      }
      final inputBeforeResize = tv ? null : tester.widget<TextField>(find.byType(TextField).last).controller;
      final focusBeforeResize = FocusManager.instance.primaryFocus;
      tester.view.viewInsets = const FakeViewPadding(bottom: 120);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      if (!tv) {
        expect(tester.widget<TextField>(find.byType(TextField).last).controller, same(inputBeforeResize));
        expect(inputBeforeResize!.text, '99');
        expect(FocusManager.instance.primaryFocus, same(focusBeforeResize));
        if (size.height < 400) expect(_key('app-dialog-compact-scroll'), findsOneWidget);
        await _tap(tester, _key('settings-number-save'));
        expect(
          find.text(i18n('settings_number_range', args: {'min': '10', 'max': '45'})).hitTestable(),
          findsWidgets,
          reason: 'the invalid-value explanation must be visible, not only present below a clipped viewport',
        );
        expect(h.controller.overlayConfig.sharedStyle.scale, .28);
        await captureQaFrame(tester, 'issue325-controls-$name-keyboard-error');
      }
      expect(tester.takeException(), isNull);
      if (tv) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await _turn(tester);
      } else {
        await tester.enterText(find.byType(TextField).last, '35');
        await _tap(tester, _key('settings-number-save'));
        expect(h.controller.overlayConfig.sharedStyle.scale, .35);
      }
      tester.view.resetViewInsets();
      await tester.pump();
      await _tap(tester, _key('overlay-style-size'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _turn(tester);
      await _tap(tester, _key('overlay-options-close').last);
      await _tap(tester, _key('overlay-options-close'));
      expect(_key('overlay-options'), findsNothing);
      expect(h.engines.every((engine) => engine.opens.length == 1), isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
