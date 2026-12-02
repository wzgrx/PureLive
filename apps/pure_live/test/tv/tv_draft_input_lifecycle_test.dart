import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/share_code.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_saved_queue_add.dart';

import '../support.dart';

void main() {
  setUpAll(loadStrings);
  testWidgets('native keyboard confirmation previews a queued link before its separate write confirmation', (
    tester,
  ) async {
    final services = (await tester.runAsync(testServices))!;
    final room = LiveRoom(platform: SiteIds.bilibili, roomId: '1', nick: 'Room 1');
    await tester.runAsync(() => services.store.follows.add(room));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    final original = TvTextInput.prompt;
    TvTextInput.prompt = (
      context, {
      required title,
      hint = '',
      text = '',
      subtitle,
      numeric = false,
      suffix,
      maxLength,
    }) async => encodeRoomShareCode(room);
    addTearDown(() => TvTextInput.prompt = original);
    final look = const LiveTheme().dark;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          theme: look,
          builder: (context, child) => TvTheme(palette: TvPalette.of(look.colorScheme), child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  TextButton(onPressed: () => showTvSavedQueueAdd(context), child: const Text('Open')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('queue-link-confirm')), findsOneWidget);
    expect(await tester.runAsync(services.store.savedRoomQueue.all), isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect((await tester.runAsync(services.store.savedRoomQueue.all))!.single.roomId, '1');
    expect(tester.takeException(), isNull);
  });
  testWidgets('a native result after the owning field unmounts cannot write its disposed controller', (tester) async {
    final pending = Completer<String?>();
    final original = TvTextInput.prompt;
    TvTextInput.prompt = (
      context, {
      required title,
      hint = '',
      text = '',
      subtitle,
      numeric = false,
      suffix,
      maxLength,
    }) => pending.future;
    addTearDown(() => TvTextInput.prompt = original);
    final draft = TextEditingController(text: 'before');
    final look = const LiveTheme().dark;
    await tester.pumpWidget(
      MaterialApp(
        theme: look,
        home: TvTheme(
          palette: TvPalette.of(look.colorScheme),
          child: Scaffold(
            body: TvDraftInputField(controller: draft, hint: 'Fixture', autofocus: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    draft.dispose();
    pending.complete('late');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
