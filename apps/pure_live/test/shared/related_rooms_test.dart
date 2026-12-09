import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/rooms/related_rooms.dart';

import '../support.dart';

final anchor = LiveRoom(platform: 'bilibili', roomId: '1', nick: 'Anchor');
final target = LiveRoom(platform: 'huya', roomId: '2', nick: 'Target');
final third = LiveRoom(platform: 'douyu', roomId: '3', nick: 'Third');

Future<AppServices> _mount(
  WidgetTester tester, {
  List<LiveRoom> follows = const [],
  List<LiveRoom> history = const [],
  Future<LiveRoom?> Function(String, CancelToken)? resolve,
  void Function(LiveRoom, List<LiveRoom>)? onOpen,
}) async {
  final services = (await tester.runAsync(testServices))!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
  final strings = (await tester.runAsync(loadStrings))!;
  await tester.runAsync(() async {
    for (final room in follows) {
      await services.store.follows.add(room);
    }
    for (final room in history) {
      await services.store.history.record(room);
    }
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appServicesProvider.overrideWithValue(services)],
      child: LiveUiScope(
        config: LiveUiConfig(strings: strings.ui),
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showRelatedRooms(context, store: services.store, room: anchor, resolve: resolve, onOpen: onOpen),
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

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('link preview confirms before writing and opens the chosen group through its supplied owner', (
    tester,
  ) async {
    LiveRoom? opened;
    List<LiveRoom>? group;
    final services = await _mount(
      tester,
      follows: [target],
      onOpen: (room, rooms) {
        opened = room;
        group = rooms;
      },
    );
    await tester.tap(find.text('Manage'));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('room-related-input')), 'https://www.huya.com/2');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('room-related-parse')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('room-related-confirm')), findsOneWidget);
    expect(await tester.runAsync(() => services.store.roomTools.relatedTo(anchor)), isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => services.store.roomTools.relatedTo(anchor)), isEmpty);
    await tester.tap(find.byKey(const ValueKey('room-related-parse')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('room-related-commit')));
    await _settle(tester);
    expect(
      (await tester.runAsync(() => services.store.roomTools.relatedTo(target)))!.single.identityKey,
      anchor.identityKey,
    );
    await tester.tap(find.byKey(const ValueKey('related-room-huya:2')));
    await tester.pumpAndSettle();
    expect(opened?.identityKey, target.identityKey);
    expect(group!.map((r) => r.identityKey), [anchor.identityKey, target.identityKey]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shared follows/history picker adds and removal keeps notes and follows', (tester) async {
    final services = await _mount(tester, follows: [anchor, target], history: [third]);
    await tester.runAsync(() => services.store.roomTools.setNote(target, 'Keep note'));
    await tester.tap(find.text('Manage'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('room-related-follows')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('related-room-pick-bilibili:1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('related-room-pick-huya:2')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('room-related-commit')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('room-related-history')));
    await _settle(tester);
    expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('related-room-picker-history'))).selected, isTrue);
    await tester.tap(find.byKey(const ValueKey('related-room-pick-douyu:3')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('room-related-commit')));
    await _settle(tester);
    expect(await tester.runAsync(() => services.store.roomTools.relatedTo(anchor)), hasLength(2));
    await tester.tap(find.byKey(const ValueKey('related-remove-huya:2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room-related-remove-confirm')));
    await _settle(tester);
    expect(
      (await tester.runAsync(() => services.store.roomTools.relatedTo(anchor)))!.single.identityKey,
      third.identityKey,
    );
    expect(await tester.runAsync(() => services.store.follows.contains(target)), isTrue);
    expect((await tester.runAsync(() => services.store.roomTools.noteOf(target)))!.text, 'Keep note');
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing during resolution cannot show a late confirmation or write a relationship', (tester) async {
    final later = Completer<LiveRoom?>();
    CancelToken? token;
    final services = await _mount(
      tester,
      resolve: (_, cancel) {
        token = cancel;
        return later.future;
      },
    );
    await tester.tap(find.text('Manage'));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('room-related-input')), 'https://www.huya.com/2');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('room-related-parse')));
    await tester.pump();
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(token?.isCancelled, isTrue);
    later.complete(target);
    await _settle(tester);
    expect(find.byKey(const ValueKey('room-related-confirm')), findsNothing);
    expect(await tester.runAsync(() => services.store.roomTools.relatedTo(anchor)), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('details quick switches call the existing owner without opening a second route', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    await tester.runAsync(loadStrings);
    await tester.runAsync(() => services.store.roomTools.associate(anchor, target));
    LiveRoom? chosen;
    List<LiveRoom>? group;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RelatedRoomSummary(
            store: services.store,
            room: anchor,
            onOpen: (room, rooms) {
              chosen = room;
              group = rooms;
            },
          ),
        ),
      ),
    );
    await _settle(tester);
    final quick = find.byKey(const ValueKey('related-quick-huya:2'));
    expect(find.descendant(of: quick, matching: find.byType(CommonAvatar)), findsOneWidget);
    expect(find.descendant(of: quick, matching: find.byType(PlatformLogo)), findsOneWidget);
    expect(find.descendant(of: quick, matching: find.text('Target')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('related-quick-huya:2')));
    await tester.pump();
    expect(chosen?.identityKey, target.identityKey);
    expect(group!.map((r) => r.identityKey), [anchor.identityKey, target.identityKey]);
    expect(find.byKey(const ValueKey('room-related-dialog')), findsNothing);
  });

  testWidgets('335 related management shows avatar, platform and name without changing the relation', (tester) async {
    final services = await _mount(tester);
    await tester.runAsync(() => services.store.roomTools.associate(anchor, target));
    await tester.tap(find.text('Manage'));
    await _settle(tester);
    final row = find.byKey(const ValueKey('related-room-huya:2'));
    expect(find.descendant(of: row, matching: find.byType(CommonAvatar)), findsOneWidget);
    expect(find.descendant(of: row, matching: find.byType(PlatformLogo)), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('Target')), findsOneWidget);
    final actual = await tester.runAsync(() => services.store.roomTools.relatedTo(anchor));
    expect(actual!.map((room) => room.identityKey), [target.identityKey]);
    expect(tester.takeException(), isNull);
  });
}
