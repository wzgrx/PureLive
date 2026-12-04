import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/settings/settings_dialogs.dart';
import 'package:pure_live/shared/settings/settings_text_presenter.dart';

import '../../support.dart';

void main() {
  setUpAll(loadStrings);

  Future<({Completer<int?> result, List<String> drafts, List<AppOptionRequest> requests})> mount(
    WidgetTester tester, {
    required List<String?> answers,
    int current = 30,
    bool preset = false,
  }) async {
    final result = Completer<int?>();
    final drafts = <String>[];
    final requests = <AppOptionRequest>[];
    final strings = (await tester.runAsync(loadStrings))!;
    await tester.pumpWidget(
      LiveUiScope(
        config: LiveUiConfig(strings: strings.ui),
        child: MaterialApp(
          home: Scaffold(
            body: AppOptionPresenter(
              present: (context, request) async {
                requests.add(request);
                return preset ? request.selected : request.options.last.value;
              },
              child: SettingsTextPresenter(
                prompt: (context, {required title, required initial, maxLength}) async {
                  drafts.add(initial);
                  return answers.removeAt(0);
                },
                child: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async => result.complete(
                      await showNumberDialog(
                        context: context,
                        title: 'Interval',
                        current: current,
                        presets: const [5, 10, 30],
                        min: 5,
                        max: 360,
                        label: (value) => '$value',
                      ),
                    ),
                    child: const Text('Open numeric editor'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open numeric editor'));
    await tester.pumpAndSettle();
    return (result: result, drafts: drafts, requests: requests);
  }

  testWidgets('native numeric presenter retains non-preset current value and skips text for a quick pick', (
    tester,
  ) async {
    final h = await mount(tester, answers: [], current: 7, preset: true);
    expect(await h.result.future, 7);
    expect(h.requests.single.selected, 7);
    expect(h.requests.single.options.any((option) => option.value == 7), isTrue);
    expect(h.drafts, isEmpty);
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets('native numeric presenter validates custom input and preserves the invalid draft for correction', (
    tester,
  ) async {
    final h = await mount(tester, answers: ['4', '7']);
    expect(await h.result.future, 7);
    expect(h.drafts, ['30', '4']);
    expect(find.byType(EditableText), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('native numeric presenter cancellation does not return an applied value', (tester) async {
    final h = await mount(tester, answers: [null]);
    expect(await h.result.future, isNull);
    expect(h.drafts, ['30']);
    expect(tester.takeException(), isNull);
  });
}
