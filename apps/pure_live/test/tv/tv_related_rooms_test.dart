import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/related_rooms.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_related_rooms.dart';

import '../support.dart';

final anchor = LiveRoom(platform: 'bilibili', roomId: '1', nick: 'Anchor');
final target = LiveRoom(platform: 'huya', roomId: '2', nick: 'Target');
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

Future<AppServices> _mount(
  WidgetTester tester, {
  required ValueChanged<RelatedRoomOpen?> onPicked,
  Future<LiveRoom?> Function(String, CancelToken)? resolve,
}) async {
  final services = (await tester.runAsync(testServices))!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  final strings = (await tester.runAsync(loadStrings))!;
  await tester.runAsync(() async {
    await services.store.follows.add(anchor);
    await services.store.follows.add(target);
  });
  final look = const LiveTheme(primaryColor: LiveTheme.brandBlue).dark;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appServicesProvider.overrideWithValue(services)],
      child: LiveUiScope(
        config: LiveUiConfig(strings: strings.ui),
        child: MaterialApp(
          theme: look,
          builder: (context, child) => TvTheme(palette: TvPalette.of(look.colorScheme), child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    onPicked(await showTvRelatedRooms(context, store: services.store, room: anchor, resolve: resolve)),
                child: const Text('Manage'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return services;
}

void main() {
  testWidgets('TV stored-room selection confirms before writing and returns a playback choice without opening it', (
    tester,
  ) async {
    RelatedRoomOpen? picked;
    final services = await _mount(tester, onPicked: (value) => picked = value);
    await tester.tap(find.text('Manage'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('tv-related-follows')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('tv-stored-room-picker')), findsOneWidget);
    expect(find.byKey(const ValueKey('tv-room-row-bilibili:1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('tv-room-row-huya:2')));
    await _settle(tester);
    expect(find.text('关联这个直播间？'), findsOneWidget);
    expect(await tester.runAsync(() => services.store.roomTools.relatedTo(anchor)), isEmpty);
    await tester.tap(find.text('关联'));
    await _settle(tester);
    expect(find.text('关联这个直播间？'), findsNothing);
    expect(
      (await tester.runAsync(() => services.store.roomTools.relatedTo(target)))!.single.identityKey,
      anchor.identityKey,
    );
    await tester.tap(find.byKey(const ValueKey('tv-related-huya:2')));
    await tester.pumpAndSettle();
    expect(picked?.room.identityKey, target.identityKey);
    expect(picked?.group.map((r) => r.identityKey), [anchor.identityKey, target.identityKey]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('native-input editing cancels older work and closing fences a late TV result', (tester) async {
    final old = TvTextInput.prompt;
    addTearDown(() => TvTextInput.prompt = old);
    TvTextInput.prompt = (
      _, {
      required title,
      hint = '',
      text = '',
      subtitle,
      numeric = false,
      suffix,
      maxLength,
    }) async => 'https://www.huya.com/2';
    final later = Completer<LiveRoom?>();
    CancelToken? token;
    final services = await _mount(
      tester,
      onPicked: (_) {},
      resolve: (_, cancel) {
        token = cancel;
        return later.future;
      },
    );
    await tester.tap(find.text('Manage'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('tv-related-input')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('tv-related-parse')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tv-related-close')));
    await tester.pumpAndSettle();
    expect(token?.isCancelled, isTrue);
    later.complete(target);
    await _settle(tester);
    expect(find.text('关联这个直播间？'), findsNothing);
    expect(await tester.runAsync(() => services.store.roomTools.relatedTo(anchor)), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
