import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/player/live_rewind_bar.dart';
import 'package:pure_live/i18n/i18n.dart';

import '../../qa_capture.dart';
import '../../support.dart';
import 'live_play_support.dart';

void main() {
  setUpAll(loadStrings);
  for (final width in [393.0, 740.0, 1280.0]) {
    for (final language in [AppLanguage.zh, AppLanguage.en]) {
      testWidgets('rewind timeline fits $width with large $language text and seeks only cached data', (tester) async {
        await prepareQaFonts(tester);
        tester.view
          ..physicalSize = Size(width, 360)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final strings = currentStrings;
        currentStrings = await tester.runAsync(() => AppStrings.load(language, rootBundle));
        addTearDown(() => currentStrings = strings);
        final engine = FakeEngine()..liveSeekRanges = const [LiveRewindRange(Duration.zero, Duration(seconds: 8000))];
        final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
        await tester.runAsync(
          () => session.open(
            PlaybackRequest(
              site: SiteIds.bilibili,
              plan: PlaybackPlan(sources: const [LineSource(LivePlayLine('https://example.test/local-live.flv'))]),
            ),
          ),
        );
        engine.emit(const EnginePosition(Duration(seconds: 7900)));
        var interactions = 0;
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Center(
                child: RoomLiveRewindBar(session: session, onInteract: () => interactions++),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(Slider), findsOneWidget);
        expect(find.text('-01:40'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureQaFrame(tester, 'rewind-$width-${language.code}-200');
        await tester.tap(find.byKey(const ValueKey('room-live-rewind-return')));
        await tester.pump();
        expect(engine.seeks.last, const Duration(milliseconds: 7999800));
        expect(interactions, greaterThan(0));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(session.dispose);
      });
    }
  }
}
