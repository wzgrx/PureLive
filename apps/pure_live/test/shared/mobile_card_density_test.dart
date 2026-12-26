import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/room_grid.dart';

import '../qa_capture.dart';
import '../support.dart';

void main() {
  for (final viewport in [const Size(393, 852), const Size(740, 360), const Size(1280, 800)]) {
    testWidgets('mobile follow density uses current setting and real card metrics at $viewport', (tester) async {
      tester.view
        ..physicalSize = viewport
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      });
      final timeOn = RoomCardAppearance.standard.copyWith(showLiveDuration: true);
      expect(RoomCardAppearance.standard.showLiveDuration, isFalse);
      expect(RoomCardAppearance.standard.textScrollTarget, RoomCardTextScrollTarget.none);
      var columns = 0;
      var itemWidth = 0.0;
      var extent = 0.0;
      await prepareQaFonts(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: const LiveTheme().dark,
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(size: viewport, textScaler: const TextScaler.linear(1.5)),
                child: Consumer(
                  builder: (context, ref, _) => LayoutBuilder(
                    builder: (context, constraints) {
                      final geometry = RoomGridGeometry.ofGrid(
                        context,
                        ref,
                        width: constraints.maxWidth,
                        spacing: 6,
                        appearance: timeOn,
                        follows: true,
                        phone: true,
                      );
                      columns = geometry.columns;
                      itemWidth = geometry.itemWidth;
                      extent = geometry.extent;
                      return GridView.builder(
                        padding: EdgeInsets.all(roomGridPaddingFor(viewport.width)),
                        gridDelegate: geometry.delegate(spacing: 6, mainSpacing: 6),
                        itemCount: 8,
                        itemBuilder: (_, i) => LiveRoomCard(
                          appearance: timeOn,
                          data: const RoomCardData(
                            platformId: 'douyin',
                            title: '很长的直播标题与比赛信息',
                            anchorName: '特别长的昵称主播 한국어',
                            isLive: true,
                            durationLabel: '已播 2:31:18',
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      void checkConfiguredGeometry() {
        final first = find.byType(LiveRoomCard).first;
        Finder field(String key) => find.descendant(of: first, matching: find.byKey(ValueKey(key)));
        final card = tester.getRect(first);
        final name = tester.getRect(field('room-card-anchor-name'));
        final duration = tester.getRect(field('room-card-duration'));
        final cover = tester.getRect(find.descendant(of: first, matching: find.byType(AspectRatio)).first);
        expect(tester.widget<LiveRoomCard>(first).appearance, timeOn);
        expect(card.width, closeTo(itemWidth, 0.01));
        expect(card.height, closeTo(extent, 0.01));
        expect(name.width, greaterThanOrEqualTo(card.width - 64));
        expect(duration.width, greaterThan(0));
        expect(duration.top, greaterThanOrEqualTo(cover.bottom - 1));
        expect(duration.bottom, lessThanOrEqualTo(card.bottom));
        expect(duration.overlaps(name), isFalse);
      }

      checkConfiguredGeometry();
      final standard = columns;
      expect(standard, greaterThanOrEqualTo(2));
      await captureQaFrame(tester, 'follow-card-standard-${viewport.width.toInt()}');
      await tester.runAsync(() => services.store.settings.set(Settings.roomCardMobileSize, 'large'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      expect(columns, lessThan(standard));
      if (viewport.width < 600) expect(columns, 1);
      expect(find.text('已播 2:31:18'), findsWidgets);
      checkConfiguredGeometry();
      expect(services.store.settings.get(Settings.roomCardSize), 'standard');
      await captureQaFrame(tester, 'follow-card-large-${viewport.width.toInt()}');
      expect(tester.takeException(), isNull);
    });
  }
}
