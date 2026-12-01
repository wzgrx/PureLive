import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_room_notes.dart';

import '../support.dart';

void main() {
  setUpAll(loadStrings);
  testWidgets('TV edits multiline notes through the shared save and can cancel a cleared draft', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final room = LiveRoom(platform: 'soop', roomId: 'streamer', nick: '主播');
    await tester.runAsync(() => services.store.roomTools.setNote(room, 'Old\nNote'));
    final previous = TvRoomNoteInput.prompt;
    addTearDown(() => TvRoomNoteInput.prompt = previous);
    TvRoomNoteInput.prompt = (_, {required text, required title}) async => 'New\n备注';
    final scheme = const LiveTheme(primaryColor: Colors.blue).dark.colorScheme;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: scheme),
        home: TvTheme(
          palette: TvPalette.of(scheme),
          child: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showTvRoomNoteEditor(context, store: services.store, room: room),
                child: const Text('备注'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('备注'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tv-room-note-edit')));
    await tester.pumpAndSettle();
    expect(find.text('New\n备注'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tv-room-note-save')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect((await tester.runAsync(() => services.store.roomTools.noteOf(room)))!.text, 'New\n备注');
    await tester.tap(find.text('备注'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tv-room-note-clear')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tv-room-note-cancel')));
    await tester.pumpAndSettle();
    expect((await tester.runAsync(() => services.store.roomTools.noteOf(room)))!.text, 'New\n备注');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });

  testWidgets('TV multiline input keeps Enter as a newline until explicit confirmation', (tester) async {
    String? chosen;
    final scheme = const LiveTheme(primaryColor: Colors.blue).dark.colorScheme;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: scheme),
        home: TvTheme(
          palette: TvPalette.of(scheme),
          child: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => chosen = await showTvInput(context, title: '备注', maxLength: 2048, maxLines: 6),
                child: const Text('输入'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('输入'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byKey(const ValueKey('tv-text-input')));
    expect(field.maxLines, 6);
    expect(field.textInputAction, TextInputAction.newline);
    await tester.enterText(find.byKey(const ValueKey('tv-text-input')), 'First\nSecond');
    expect(chosen, isNull);
    await tester.tap(find.byKey(const ValueKey('tv-input-confirm')));
    await tester.pumpAndSettle();
    expect(chosen, 'First\nSecond');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('native note input requests multiline mode with a bound admitting every valid Unicode note', () async {
    final messages = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Map<Object?, Object?>? fields;
    messages.setMockMethodCallHandler(const MethodChannel('pure_live/app'), (call) async {
      fields = (call.arguments as Map).cast<Object?, Object?>();
      return 'Accepted\n备注';
    });
    addTearDown(() => messages.setMockMethodCallHandler(const MethodChannel('pure_live/app'), null));
    final result = await TvRoomNoteInput.nativePrompt(text: '😀' * 2048, title: '备注');
    expect(result, 'Accepted\n备注');
    expect(fields?['multiline'], isTrue);
    expect(fields?['maxLength'], 4096);
    expect((fields!['text']! as String).length, 4096);
  });
}
