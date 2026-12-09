// Low-RAM Android TV multiview clamping tests (<= 2 GiB caps maxCells to 2,
// clamps persisted 4-cell tvMultiviewLayout to dual, and hides 4-cell choices).
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/tv/home/tv_dual_view_pane.dart';
import 'package:pure_live/tv/home/tv_multiview_canvas.dart';
import 'package:pure_live/tv/settings/tv_settings_style.dart';
import 'package:pure_live/tv/tv_theme.dart';

import '../features/live_play/live_play_support.dart';
import '../features/multiview/multiview_support.dart';
import '../support.dart';

Future<void> _advance(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pump();
}

Future<void> _activate(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  final descendants = find.descendant(of: finder, matching: find.byType(Text));
  final text = descendants.evaluate().isEmpty ? finder : descendants.first;
  Focus.of(tester.element(text)).requestFocus();
  await tester.pump();
  await tester.runAsync(() async {
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await _advance(tester);
}

Future<void> _close(WidgetTester tester, AppServices services) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 6));
  var done = false;
  await tester.runAsync(() async {
    unawaited(services.close().whenComplete(() => done = true));
  });
  final clock = Stopwatch()..start();
  while (!done && clock.elapsed < const Duration(seconds: 10)) {
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  }
  expect(done, isTrue);
}

void main() {
  testWidgets('2 GiB TV clamps persisted quad layout to dual and hides four-cell layout choices', (tester) async {
    final previousMemory = TvDualViewPane.totalMemoryBytes;
    TvDualViewPane.totalMemoryBytes = () => 2 * 1024 * 1024 * 1024;
    addTearDown(() => TvDualViewPane.totalMemoryBytes = previousMemory);

    tester.view
      ..physicalSize = const Size(960, 540)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final strings = (await tester.runAsync(loadStrings))!;
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => _close(tester, services));
    final site = RoomsSite();
    final look = const LiveTheme().dark;

    await tester.runAsync(() async {
      await services.store.settings.set(Settings.tvMultiviewLayout, MultiviewLayout.quad.name);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => site})),
            danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.bilibili: FakeDanmaku.new})),
            playbackSessionFactoryProvider.overrideWithValue(({config}) => fakeSession(FakeEngine())),
          ],
          child: LiveUiScope(
            config: LiveUiConfig(strings: strings.ui),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: look,
              builder: (context, child) => TvTheme(
                palette: TvPalette.of(look.colorScheme),
                child: TvSettingsStyle(child: child!),
              ),
              home: const Scaffold(body: TvDualViewPane()),
            ),
          ),
        ),
      );
      await tester.pump();
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
    });
    await _advance(tester);

    final owner = tester.widget<TvMultiviewCanvas>(find.byType(TvMultiviewCanvas)).controller;
    expect(owner.maxCells, 2);
    expect(owner.layout, MultiviewLayout.dual);
    expect(owner.cells, hasLength(2));

    await _activate(tester, find.byKey(const ValueKey('tv-multiview-layout')));
    expect(find.text(i18n('tv_multiview_layout_single')), findsOneWidget);
    expect(find.text(i18n('tv_multiview_layout_horizontal')), findsOneWidget);
    expect(find.text(i18n('tv_multiview_layout_stacked')), findsOneWidget);
    expect(find.text(i18n('tv_multiview_layout_quad')), findsNothing);
    expect(find.text(i18n('tv_multiview_layout_focus')), findsNothing);
    expect(find.text(i18n('tv_multiview_layout_vertical')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
