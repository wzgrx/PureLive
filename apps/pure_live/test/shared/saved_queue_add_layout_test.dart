import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/saved_queue_add.dart';

import '../qa_capture.dart';
import '../support.dart';

void main() {
  setUpAll(loadStrings);
  for (final size in [const Size(393, 852), const Size(740, 360), const Size(1280, 800)]) {
    testWidgets('add-room controls stay reachable at $size with large text', (tester) async {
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
            home: const Scaffold(body: SavedQueueAddDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('queue-link-input'));
      await tester.ensureVisible(input);
      await tester.enterText(input, 'https://live.example.invalid/fixture');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('queue-link-parse')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('queue-add-pick')).hitTestable(), findsOneWidget);
      await captureQaFrame(tester, 'queue-add-${size.width.toInt()}');
      expect(tester.takeException(), isNull);
    });
  }
}
