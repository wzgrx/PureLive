import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/watch_history/watch_journal_page.dart';
import 'package:pure_live/tv/pages/tv_history_pane.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_grid.dart';
import 'package:pure_live/tv/widgets/tv_room_card.dart';
import 'package:pure_live/tv/widgets/tv_room_grid.dart';

import '../qa_capture.dart';
import '../support.dart';

final _room = LiveRoom(
  platform: 'bilibili',
  roomId: 'tv-journal-a',
  nick: '历史主播甲',
  title: '有完整本地观看时间的历史直播间标题',
  liveStatus: LiveStatus.live,
);
final _other = LiveRoom(
  platform: 'bilibili',
  roomId: 'tv-journal-b',
  nick: '历史主播乙',
  title: '另一个独立直播间',
  liveStatus: LiveStatus.live,
);

Future<void> _turn(WidgetTester tester) async {
  await tester.runAsync(() async {
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pump(const Duration(seconds: 1));
}

Future<(AppServices, DateTime)> _mount(
  WidgetTester tester, {
  bool enabled = true,
  Size size = const Size(960, 540),
  double textScale = 1,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await prepareQaFonts(tester);
  final at = DateTime.now().subtract(const Duration(minutes: 3));
  final services = (await tester.runAsync(() async {
    await loadStrings();
    final services = await testServices();
    await services.store.settings.set(Settings.watchJournalEnabled, true);
    await services.store.settings.set(Settings.textScaleFactor, textScale);
    await services.store.history.record(_room);
    await services.store.history.record(_other);
    await services.store.watchJournal.record(
      room: _room,
      at: at,
      kind: WatchJournalKind.started,
      session: 'generated-tv-a',
    );
    await services.store.watchJournal.record(
      room: _room,
      at: at.add(const Duration(minutes: 1)),
      kind: WatchJournalKind.stopped,
      session: 'generated-tv-a',
      reason: WatchStopReason.closed,
    );
    await services.store.settings.set(Settings.watchJournalEnabled, enabled);
    final theme = const LiveTheme(fontFamily: 'Roboto').dark;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: TvTheme(palette: TvPalette.of(theme.colorScheme), child: child!),
          ),
          home: const Scaffold(body: TvHistoryPane()),
        ),
      ),
    );
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
    return services;
  }))!;
  addTearDown(() async {
    await tester.runAsync(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await services.close();
    });
  });
  await _turn(tester);
  return (services, at);
}

Finder _entry(LiveRoom room, WatchJournalKind kind) =>
    find.byKey(ValueKey('history-journal-${WatchJournalStore.keyOf(room)}-${kind.name}'));

Finder _card(LiveRoom room) => find.byKey(ValueKey('tv-room-${room.identityKey}'));

Finder _visualCard(LiveRoom room) => find
    .descendant(
      of: _card(room),
      matching: find.byWidgetPredicate((widget) => widget is Container && widget.clipBehavior == Clip.antiAlias),
    )
    .first;

Future<void> _openMenu(WidgetTester tester, LiveRoom room) async {
  final card = tester.widget<TvRoomCard>(_card(room));
  card.focusNode!.requestFocus();
  await tester.pump();
  await tester.runAsync(() async {
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await _turn(tester);
}

void main() {
  testWidgets('TV history directly shows each room local start and stop without opening another page', (tester) async {
    final (services, at) = await _mount(tester);
    expect(find.byType(TvRoomCard), findsNWidgets(2));
    final stored = (await tester.runAsync(() => services.store.watchJournal.latest(WatchJournalStore.keyOf(_room))))!;
    expect(stored, hasLength(2), reason: 'the local data already exists before the view reads it');
    expect(_entry(_room, WatchJournalKind.started), findsOneWidget);
    expect(_entry(_room, WatchJournalKind.stopped), findsOneWidget);
    final start = tester.widget<Text>(_entry(_room, WatchJournalKind.started));
    expect(start.data, '${i18n('watch_journal_started')} ${watchJournalTime(at).substring(5, 16)}');
    expect(start.semanticsLabel, '${i18n('watch_journal_started')} ${watchJournalTime(at)}');
    expect(_entry(_other, WatchJournalKind.started), findsOneWidget);
    expect(tester.widget<Text>(_entry(_other, WatchJournalKind.started)).data, '${i18n('watch_journal_started')} —');
    expect(tester.takeException(), isNull);
  });
  testWidgets('a real TV card menu shows local clocks and opens the room-filtered journal', (tester) async {
    final (services, _) = await _mount(tester);
    await tester.runAsync(
      () => services.store.watchJournal.record(
        room: _other,
        at: DateTime.now(),
        kind: WatchJournalKind.started,
        session: 'generated-tv-b',
      ),
    );
    await _turn(tester);
    await _openMenu(tester, _room);
    final dialog = find.byKey(const ValueKey('tv-room-dialog'));
    expect(dialog, findsOneWidget, reason: 'the production card menu entry is actually reached');
    expect(find.descendant(of: dialog, matching: _entry(_room, WatchJournalKind.started)), findsOneWidget);
    expect(find.descendant(of: dialog, matching: _entry(_room, WatchJournalKind.stopped)), findsOneWidget);
    final open = find.byKey(const ValueKey('tv-room-dialog-watch-journal'));
    expect(open, findsOneWidget);
    await Scrollable.ensureVisible(tester.element(open), alignment: .5);
    await tester.pump();
    final words = find.descendant(of: open, matching: find.byType(Text)).first;
    Focus.of(tester.element(words)).requestFocus();
    await tester.pump();
    expect(Focus.of(tester.element(words)).hasFocus, isTrue);
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
    });
    await _turn(tester);
    await _turn(tester);
    expect(dialog, findsNothing, reason: 'the card dialog retires before entering the shared journal');
    final journal = tester.widget<WatchJournalPage>(find.byType(WatchJournalPage));
    expect(journal.store, same(services.store));
    expect(journal.room!.hasSameIdentity(_room), isTrue);
    expect(find.textContaining(_other.nick), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('master off preserves the original card geometry and does not enable collection', (tester) async {
    final (services, _) = await _mount(tester, enabled: false);
    expect(services.store.settings.get(Settings.watchJournalEnabled), isFalse);
    expect(find.byType(WatchJournalSummary), findsNothing);
    final box = tester.getSize(_card(_room));
    final scale = TvScale.of(tester.element(_card(_room)));
    expect(box.height, closeTo(TvRoomCard.heightFor(box.width, scale), .5));
    final title = find.descendant(of: _card(_room), matching: find.byType(TvMarquee));
    final titleWidth = tester.getSize(title).width;
    await captureQaFrame(tester, 'issue309-tv-history-default-off-960');
    await _openMenu(tester, _room);
    expect(find.byKey(const ValueKey('tv-room-journal-clock')), findsNothing);
    expect(find.byKey(const ValueKey('tv-room-dialog-watch-journal')), findsOneWidget);
    expect(services.store.settings.get(Settings.watchJournalEnabled), isFalse);
    await captureQaFrame(tester, 'issue309-tv-room-default-off-960');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _turn(tester);
    await tester.runAsync(() => services.store.settings.set(Settings.watchJournalEnabled, true));
    await _turn(tester);
    expect(_entry(_room, WatchJournalKind.started), findsOneWidget);
    expect(tester.getSize(title).width, greaterThanOrEqualTo(titleWidth));
    await captureQaFrame(tester, 'issue309-tv-history-enabled-960');
    await tester.runAsync(() => services.store.settings.set(Settings.watchJournalEnabled, false));
    await _turn(tester);
    expect(find.byType(WatchJournalSummary), findsNothing);
    expect(tester.getSize(_card(_room)).height, closeTo(box.height, .5));
  });

  testWidgets('new Store observations refresh their own room while Dpad focus remains stable', (tester) async {
    final (services, at) = await _mount(tester);
    final grid = tester.widget<TvRoomGrid>(find.byType(TvRoomGrid));
    final first = grid.rooms.first;
    final node = tester.widget<TvRoomCard>(_card(first)).focusNode!..requestFocus();
    await tester.pump();
    final later = at.add(const Duration(minutes: 2));
    await tester.runAsync(
      () => services.store.watchJournal.record(
        room: _room,
        at: later,
        kind: WatchJournalKind.stopped,
        session: 'generated-tv-a-new',
        reason: WatchStopReason.closed,
      ),
    );
    await _turn(tester);
    final updated = tester.widget<Text>(_entry(_room, WatchJournalKind.stopped));
    expect(updated.data, '${i18n('watch_journal_stopped')} ${watchJournalTime(later).substring(5, 16)}');
    expect(updated.semanticsLabel, '${i18n('watch_journal_stopped')} ${watchJournalTime(later)}');
    expect(tester.widget<Text>(_entry(_other, WatchJournalKind.stopped)).data, '${i18n('watch_journal_stopped')} —');
    expect(tester.widget<TvRoomCard>(_card(first)).focusNode, same(node));
    expect(node.hasFocus, isTrue);
    final columns = tester.widget<TvGrid>(find.byType(TvGrid)).columns;
    await tester.sendKeyEvent(columns == 1 ? LogicalKeyboardKey.arrowDown : LogicalKeyboardKey.arrowRight);
    await _turn(tester);
    expect(tester.widget<TvRoomCard>(_card(grid.rooms[1])).focusNode!.hasFocus, isTrue);
    await captureQaFrame(tester, 'issue309-tv-history-live-updated-960');
    expect(tester.takeException(), isNull);
  });

  for (final (size, name) in [(const Size(960, 540), '960-large'), (const Size(640, 360), '640-large')]) {
    testWidgets('TV clocks retain their full values and title space at $name', (tester) async {
      await _mount(tester, size: size, textScale: 2);
      final grid = tester.widget<TvRoomGrid>(find.byType(TvRoomGrid));
      final index = grid.rooms.indexWhere(_room.hasSameIdentity);
      tester.state<TvRoomGridState>(find.byType(TvRoomGrid)).focusIndex(index);
      await _turn(tester);
      final start = _entry(_room, WatchJournalKind.started);
      final stop = _entry(_room, WatchJournalKind.stopped);
      expect(start, findsOneWidget);
      expect(stop, findsOneWidget);
      final title = find.descendant(of: _card(_room), matching: find.byType(TvMarquee));
      final titleBox = tester.getRect(title);
      final startBox = tester.getRect(start);
      final stopBox = tester.getRect(stop);
      expect(titleBox.width, greaterThan(100));
      expect(startBox.top, greaterThanOrEqualTo(titleBox.bottom));
      expect(stopBox.bottom, lessThanOrEqualTo(tester.getRect(_visualCard(_room)).bottom + .5));
      final viewport = tester.getRect(find.byType(GridView));
      expect(startBox.top, greaterThanOrEqualTo(viewport.top - .5));
      expect(stopBox.bottom, lessThanOrEqualTo(viewport.bottom + .5));
      await captureQaFrame(tester, 'issue309-tv-history-$name');
      await _openMenu(tester, _room);
      final dialog = find.byKey(const ValueKey('tv-room-dialog'));
      final roomStop = find.descendant(of: dialog, matching: stop);
      expect(roomStop, findsOneWidget);
      await Scrollable.ensureVisible(tester.element(roomStop), alignment: .5);
      await tester.pump(const Duration(seconds: 1));
      expect(
        roomStop.hitTestable(),
        findsOneWidget,
        reason: 'the clock is readable in the actual room information list',
      );
      expect(find.descendant(of: dialog, matching: find.byKey(const ValueKey('tv-room-dialog-title'))), findsOneWidget);
      await captureQaFrame(tester, 'issue309-tv-room-$name');
      expect(tester.takeException(), isNull);
    });
  }
}
