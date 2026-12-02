import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_batch_room_picker.dart';
import 'package:pure_live/tv/widgets/tv_room_row.dart';

import '../qa_capture.dart';
import '../support.dart';

class _Site extends LiveSite {
  @override
  String get id => SiteIds.bilibili;
  @override
  String get name => 'Offline fixture';
}

void main() {
  for (final (scale, language) in [
    (1.0, AppLanguage.zh),
    (1.5, AppLanguage.zh),
    (2.0, AppLanguage.zh),
    (1.5, AppLanguage.en),
    (2.0, AppLanguage.en),
  ]) {
    testWidgets('TV batch remote selection stays visible at $scale ${language.name}', (tester) async {
      tester.view
        ..physicalSize = const Size(960, 540)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final strings = (await tester.runAsync(() => loadStrings(language)))!;
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
        await tester.runAsync(loadStrings);
      });
      await tester.runAsync(() async {
        for (final id in [for (var i = 1; i <= 12; i++) '${1100 + i}']) {
          await services.store.follows.add(LiveRoom(platform: SiteIds.bilibili, roomId: id, nick: 'Room $id'));
        }
      });
      List<LiveRoom>? result;
      final look = const LiveTheme().dark;
      await prepareQaFonts(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: _Site.new})),
          ],
          child: LiveUiScope(
            config: LiveUiConfig(strings: strings.ui),
            child: MaterialApp(
              theme: look,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                child: TvTheme(palette: TvPalette.of(look.colorScheme), child: child!),
              ),
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async => result = await pickTvStoredRooms(
                      context,
                      sourceRooms: [LiveRoom(platform: SiteIds.bilibili, roomId: '9999', nick: 'Source room')],
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvRoomRow>()?.room.roomId,
        '1101',
      );
      final viewport = tester.getRect(
        find.descendant(of: find.byType(TvRoomRows), matching: find.byType(Scrollable)).first,
      );
      final row = tester.getRect(find.byKey(const ValueKey('tv-batch-pick-bilibili:1101')));
      expect(row.top, greaterThanOrEqualTo(viewport.top - 0.5));
      expect(row.bottom, lessThanOrEqualTo(viewport.bottom + 0.5));
      await captureQaFrame(tester, 'tv-batch-${language.name}-${(scale * 100).round()}-row');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvRoomRow>()?.room.roomId,
        '1102',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      for (var index = 3; index <= 12; index++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(
          FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvRoomRow>()?.room.roomId,
          '${1100 + index}',
        );
        final viewport = tester.getRect(
          find.descendant(of: find.byType(TvRoomRows), matching: find.byType(Scrollable)).first,
        );
        final row = tester.getRect(find.byKey(ValueKey('tv-batch-pick-bilibili:${1100 + index}')));
        expect(row.top, greaterThanOrEqualTo(viewport.top - 0.5));
        expect(row.bottom, lessThanOrEqualTo(viewport.bottom + 0.5));
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'batch select all');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'batch confirm');
      await captureQaFrame(tester, 'tv-batch-${language.name}-${(scale * 100).round()}-confirm');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(result!.map((r) => r.roomId), ['1101', '1102']);
      expect(tester.takeException(), isNull);
    });
  }
}
