import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';
import 'package:pure_live/features/multiview/widgets/overlay_cell_frame.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/tv/home/tv_dual_view_pane.dart';
import 'package:pure_live/tv/home/tv_multiview_canvas.dart';
import 'package:pure_live/tv/settings/tv_settings_style.dart';
import 'package:pure_live/tv/tv_theme.dart';

import '../features/live_play/live_play_support.dart';
import '../features/multiview/multiview_support.dart';
import '../qa_capture.dart';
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
  Object? error;
  StackTrace? stack;
  await tester.runAsync(() async {
    unawaited(
      services.close().then<void>(
        (_) => done = true,
        onError: (Object e, StackTrace s) {
          error = e;
          stack = s;
          done = true;
        },
      ),
    );
  });
  final clock = Stopwatch()..start();
  while (!done && clock.elapsed < const Duration(seconds: 10)) {
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  }
  expect(done, isTrue, reason: 'the unchanged service close must drain while both event loops advance');
  if (error != null) Error.throwWithStackTrace(error!, stack!);
}

Future<(AppServices, List<FakeEngine>)> _pump(WidgetTester tester, Size size) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await prepareQaFonts(tester);
  final strings = (await tester.runAsync(loadStrings))!;
  final services = (await tester.runAsync(testServices))!;
  addTearDown(() => _close(tester, services));
  final site = RoomsSite();
  final engines = <FakeEngine>[];
  final look = const LiveTheme().dark;
  await tester.runAsync(() async {
    for (final id in ['1', '2']) {
      await services.store.savedRoomQueue.add(pickRoom(id));
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => site})),
          danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.bilibili: FakeDanmaku.new})),
          playbackSessionFactoryProvider.overrideWithValue(({config}) {
            final engine = FakeEngine();
            engines.add(engine);
            return fakeSession(engine);
          }),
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
  return (services, engines);
}

void main() {
  testWidgets('issue325 TV host exposes native overlay controls and keeps the original owner', (tester) async {
    final (_, engines) = await _pump(tester, const Size(960, 540));
    final owner = tester.widget<TvMultiviewCanvas>(find.byType(TvMultiviewCanvas)).controller;
    expect(owner.overlayConfig.enabled, isFalse);
    final entry = find.byKey(const ValueKey('tv-multiview-overlay'));
    expect(entry, findsOneWidget);
    await _activate(tester, entry);
    expect(find.text(i18n('multiview_overlay_enabled')), findsOneWidget);
    expect(tester.widget<TvMultiviewCanvas>(find.byType(TvMultiviewCanvas)).controller, same(owner));
    expect(engines, isEmpty, reason: 'opening layout controls must not create a hidden playback engine');
    await _activate(tester, find.byKey(const ValueKey('overlay-enabled')));
    expect(owner.overlayConfig.enabled, isTrue);
    expect(find.byType(MultiviewOverlayCellFrame), findsOneWidget);
    await captureQaFrame(tester, 'issue325-tv-overlay-controls');
    await _activate(tester, find.byKey(const ValueKey('overlay-options-close')));
    expect(find.byKey(const ValueKey('overlay-options')), findsNothing);
    for (final index in [0, 1]) {
      final canvas = tester.widget<TvMultiviewCanvas>(find.byType(TvMultiviewCanvas));
      canvas.focusNodes[owner.cells[index].id]!.requestFocus();
      await tester.pump();
      await tester.runAsync(() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        await Future<void>.delayed(const Duration(seconds: 1));
        await tester.pump();
      });
      await _advance(tester);
      await _activate(tester, find.text('主播${index + 1}'));
      expect(owner.cells[index].room?.roomId, '${index + 1}');
      expect(owner.cells[index].playback.status, PlaybackStatus.playing);
    }
    final sessions = owner.cells.map((cell) => cell.session).toList();
    final openCount = engines.fold<int>(0, (sum, engine) => sum + engine.opens.length);
    await tester.runAsync(
      () => owner.setOverlayConfig(
        owner.overlayConfig.copyWith(sharedStyle: const MultiviewOverlayStyle(shape: MultiviewOverlayShape.circle)),
      ),
    );
    await _advance(tester);
    final aux = find.byKey(const ValueKey('tv-multiview-cell-1'));
    owner.setDanmakuEnabled(enabled: false);
    tester.widget<TvMultiviewCanvas>(find.byType(TvMultiviewCanvas)).focusNodes[owner.cells[1].id]!.requestFocus();
    await tester.pump();
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
    });
    await _advance(tester);
    expect(find.text(i18n('multiview_overlay_promote')), findsOneWidget);
    await captureQaFrame(tester, 'issue325-tv-circle-cell-menu');
    await _activate(tester, find.text(i18n('multiview_overlay_promote')));
    expect(owner.overlayProjection?.mainCellId, owner.cells[1].id);
    expect(owner.cells.map((cell) => cell.session), orderedEquals(sessions));
    expect(engines.fold<int>(0, (sum, engine) => sum + engine.opens.length), openCount);
    expect(aux, findsOneWidget);
    expect(find.byType(LiveVideoView), findsNWidgets(2));
    await captureQaFrame(tester, 'issue325-tv-circle-promoted');
    expect(tester.takeException(), isNull);
  });
}
