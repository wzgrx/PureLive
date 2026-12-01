import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/areas/douyin_area_manager.dart';

import '../qa_capture.dart';
import '../support.dart';

const area = LiveArea(platform: 'douyin', areaId: '1010016,1', areaName: '万象棋');
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadStrings);
  testWidgets('search and manual import preview before saving and reject stale discovery', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    var validated = 0;
    final held = Completer<List<LiveArea>>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          home: Scaffold(
            body: DouyinAreaManager(
              search: (text) async => text == 'hold' ? await held.future : [area],
              validate: (_) async {
                validated++;
              },
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.enterText(find.byKey(const ValueKey('custom-area-text')), '万象棋');
    await tester.tap(find.byKey(const ValueKey('custom-area-run')));
    await tester.pumpAndSettle();
    expect(find.text('万象棋'), findsWidgets);
    expect(await tester.runAsync(services.store.followAreas.all), isEmpty);
    await tester.tap(find.byKey(const ValueKey('custom-area-result-1010016,1')));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(services.store.followAreas.all), isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const ValueKey('custom-area-follow-confirm')));
    await settle(tester);
    expect(validated, 1);
    expect((await tester.runAsync(services.store.followAreas.all))!.single.areaId, '1010016,1');
    await tester.enterText(find.byKey(const ValueKey('custom-area-text')), 'hold');
    await tester.tap(find.byKey(const ValueKey('custom-area-run')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('custom-area-mode-manual')));
    await tester.pumpAndSettle();
    held.complete([const LiveArea(platform: 'douyin', areaId: '99,1', areaName: '迟到结果')]);
    await tester.pumpAndSettle();
    expect(find.text('迟到结果'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('custom-area-text')), 'invalid');
    await tester.enterText(find.byKey(const ValueKey('custom-area-name')), '新分区');
    await tester.tap(find.byKey(const ValueKey('custom-area-run')));
    await tester.pumpAndSettle();
    expect(find.textContaining('请检查分区ID'), findsOneWidget);
    expect(await tester.runAsync(services.store.followAreas.all), hasLength(1));
    expect(tester.takeException(), isNull);
  });
  for (final size in [const Size(393, 852), const Size(740, 360), const Size(1280, 800)]) {
    testWidgets('manual category editors remain scrollable and actions visible at $size', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      });
      await prepareQaFonts(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: const LiveTheme().dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: Scaffold(
              body: DouyinAreaManager(search: (_) async => [area], validate: (_) async {}),
            ),
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('custom-area-mode-manual')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('custom-area-name')));
      await tester.enterText(find.byKey(const ValueKey('custom-area-name')), '英雄联盟：万象棋');
      await tester.ensureVisible(find.byKey(const ValueKey('custom-area-text')));
      await tester.enterText(find.byKey(const ValueKey('custom-area-text')), '1010016,1');
      await tester.tap(find.byKey(const ValueKey('custom-area-run')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('custom-area-result-1010016,1')), findsOneWidget);
      await captureQaFrame(tester, 'custom-category-manual-${size.width.toInt()}');
      expect(tester.takeException(), isNull);
    });
  }
}
