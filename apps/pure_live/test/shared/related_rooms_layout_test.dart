import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/related_rooms.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_related_rooms.dart';

import '../qa_capture.dart';
import '../support.dart';

void main() {
  for (final (width, height, scale, television) in [
    (393.0, 852.0, 1.3, false),
    (740.0, 360.0, 1.5, false),
    (1280.0, 800.0, 1.5, false),
    (960.0, 540.0, 1.5, true),
  ]) {
    testWidgets('related rooms fit $width x $height at $scale, tv=$television', (tester) async {
      tester.view
        ..physicalSize = Size(width, height)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await prepareQaFonts(tester);
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      });
      final strings = (await tester.runAsync(loadStrings))!;
      final anchor = LiveRoom(platform: 'bilibili', roomId: '1', nick: '主播名字很长' * 6);
      final extra = LiveRoom(platform: 'douyu', roomId: '99', nick: '可关联直播间');
      await tester.runAsync(() async {
        for (final site in ['huya', 'douyu', 'chzzk']) {
          await services.store.roomTools.associate(
            anchor,
            LiveRoom(platform: site, roomId: '2', nick: '关联的主播名字很长' * 5),
          );
        }
        await services.store.follows.add(extra);
      });
      final theme = const LiveTheme(primaryColor: LiveTheme.brandBlue).dark;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: LiveUiScope(
            config: LiveUiConfig(strings: strings.ui),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              builder: (context, child) {
                final scaled = MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                );
                return television ? TvTheme(palette: TvPalette.of(theme.colorScheme), child: scaled) : scaled;
              },
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async {
                      if (television) {
                        await showTvRelatedRooms(context, store: services.store, room: anchor);
                      } else {
                        await showRelatedRooms(context, store: services.store, room: anchor);
                      }
                    },
                    child: const Text('Manage'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Manage'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final suffix = '${width.toInt()}-${height.toInt()}-$scale-${television ? 'tv' : 'normal'}';
      await captureQaFrame(tester, 'related-group-$suffix');
      final input = find.byKey(ValueKey(television ? 'tv-related-input' : 'room-related-input'));
      await tester.ensureVisible(input);
      await tester.pumpAndSettle();
      expect(input.hitTestable(), findsOneWidget);
      expect(find.byKey(ValueKey(television ? 'tv-related-parse' : 'room-related-parse')), findsOneWidget);
      await captureQaFrame(tester, 'related-input-$suffix');
      final follows = find.byKey(ValueKey(television ? 'tv-related-follows' : 'room-related-follows'));
      await tester.ensureVisible(follows);
      await tester.tap(follows);
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (television) {
        expect(find.byKey(const ValueKey('tv-room-row-douyu:99')), findsOneWidget);
      } else {
        final query = find.byKey(const ValueKey('related-room-picker-search'));
        await tester.ensureVisible(query);
        await tester.enterText(query, '99');
        await tester.pump();
        final element = tester.element(query);
        tester.view.physicalSize = Size(width, height * 0.8);
        await tester.pumpAndSettle();
        expect(
          identical(element, tester.element(query)),
          isTrue,
          reason: 'a short window must keep the active picker editor',
        );
        expect(find.byKey(const ValueKey('related-room-pick-douyu:99')), findsOneWidget);
      }
      await captureQaFrame(tester, 'related-picker-$suffix');
      expect(tester.takeException(), isNull);
    });
  }
}
