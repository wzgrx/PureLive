import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_custom_areas.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

import '../qa_capture.dart';
import '../support.dart';

void main() {
  setUpAll(loadStrings);
  testWidgets('TV category import uses native input drafts and the same confirmed transaction', (tester) async {
    tester.view
      ..physicalSize = const Size(960, 540)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    final original = TvTextInput.prompt;
    final answers = ['1010016,1', '英雄联盟：万象棋'];
    TvTextInput.prompt = (
      context, {
      required title,
      hint = '',
      text = '',
      subtitle,
      numeric = false,
      suffix,
      maxLength,
    }) async => answers.removeAt(0);
    addTearDown(() => TvTextInput.prompt = original);
    final theme = const LiveTheme().dark;
    await prepareQaFonts(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          theme: theme,
          builder: (context, child) => TvTheme(palette: TvPalette.of(theme.colorScheme), child: child!),
          home: Scaffold(
            body: TvCustomAreaManager(search: (_) async => [], validate: (_) async {}),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('custom-area-mode-manual')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TvInputField).first);
    await tester.tap(find.byType(TvInputField).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TvInputField).last);
    await tester.tap(find.byType(TvInputField).last);
    await tester.pumpAndSettle();
    expect(answers, isEmpty);
    expect(await tester.runAsync(services.store.followAreas.all), isEmpty);
    await tester.tap(find.byKey(const ValueKey('custom-area-run')));
    await tester.pumpAndSettle();
    await captureQaFrame(tester, 'tv-custom-category-preview');
    await tester.tap(find.byKey(const ValueKey('custom-area-result-1010016,1')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const ValueKey('custom-area-follow-confirm')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect((await tester.runAsync(services.store.followAreas.all))!.single.areaName, '英雄联盟：万象棋');
    expect(tester.takeException(), isNull);
  });
}
