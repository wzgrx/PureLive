import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/rooms/room_live_policy_dialog.dart';

import '../qa_capture.dart';
import '../support.dart';

Future<void> _open(
  WidgetTester tester, {
  double width = 393,
  double height = 852,
  double scale = 1,
  ValueChanged<RoomLiveOpenPolicy?>? result,
}) async {
  tester.view
    ..physicalSize = Size(width, height)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await prepareQaFonts(tester);
  final strings = (await tester.runAsync(loadStrings))!;
  await tester.pumpWidget(
    LiveUiScope(
      config: LiveUiConfig(strings: strings.ui),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: const LiveTheme(primaryColor: Colors.blue).light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const ValueKey('open-policy'),
              onPressed: () async => result?.call(
                await editRoomLiveOpenPolicy(
                  context,
                  policy: const RoomLiveOpenPolicy(),
                  tags: const [StoreTag(id: 'cooking', name: '厨房')],
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open-policy')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('policy editor validates the stable interval and commits all choices once', (tester) async {
    RoomLiveOpenPolicy? saved;
    await _open(tester, result: (value) => saved = value);
    await tester.enterText(find.byKey(const ValueKey('live-policy-hold')), '5000');
    await tester.ensureVisible(find.byKey(const ValueKey('live-policy-save')));
    await tester.tap(find.byKey(const ValueKey('live-policy-save')));
    await tester.pumpAndSettle();
    expect(find.text('请输入0～3600之间的整数'), findsOneWidget);
    expect(saved, isNull);
    await tester.enterText(find.byKey(const ValueKey('live-policy-hold')), '45');
    await tester.ensureVisible(find.byKey(const ValueKey('live-policy-reverse')));
    await tester.tap(find.byKey(const ValueKey('live-policy-reverse')));
    await tester.enterText(find.byKey(const ValueKey('live-policy-keyword')), '  cooking  ');
    await tester.ensureVisible(find.byKey(const ValueKey('live-policy-save')));
    await tester.tap(find.byKey(const ValueKey('live-policy-save')));
    await tester.pumpAndSettle();
    expect(saved?.order, RoomLiveOpenOrder.reverse);
    expect(saved?.keyword, 'cooking');
    expect(saved?.holdSeconds, 45);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancel returns no preference changes', (tester) async {
    var completed = false;
    RoomLiveOpenPolicy? saved;
    await _open(
      tester,
      result: (value) {
        saved = value;
        completed = true;
      },
    );
    await tester.enterText(find.byKey(const ValueKey('live-policy-keyword')), 'pending');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    expect(saved, isNull);
  });

  for (final sample in [
    (name: 'portrait', width: 393.0, height: 852.0, scale: 1.0),
    (name: 'landscape', width: 852.0, height: 393.0, scale: 1.0),
    (name: 'large-text', width: 360.0, height: 900.0, scale: 2.0),
  ]) {
    testWidgets('policy editor remains usable at ${sample.name}', (tester) async {
      await _open(tester, width: sample.width, height: sample.height, scale: sample.scale, result: (_) {});
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const ValueKey('live-policy-hold')));
      expect(find.byKey(const ValueKey('live-policy-hold')), findsOneWidget);
      await captureQaFrame(tester, 'live-policy-${sample.name}');
      await tester.ensureVisible(find.byKey(const ValueKey('live-policy-save')));
      await tester.tap(find.byKey(const ValueKey('live-policy-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('live-policy-save')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
