import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/watch_history/watch_journal_page.dart';

import '../qa_capture.dart';
import '../support.dart';

final _now = DateTime(2026, 12, 3, 12);
final _room = LiveRoom(platform: 'bilibili', roomId: '943152', nick: 'PrivateNameMarker');

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pumpAndSettle();
}

/// Start native SQLite work in real async, including the frame that builds
/// a newly selected stream. A delay after a fake-origin queue is too late.
Future<void> _tapReal(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.runAsync(() async {
    await tester.tap(target);
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pumpAndSettle();
}

Future<AppServices> _pump(
  WidgetTester tester, {
  bool enabled = false,
  bool entries = false,
  LiveRoom? room,
  double width = 420,
  double height = 960,
  double scale = 1,
  WatchJournalSaver? saver,
  String? fontFamily,
  bool dark = false,
  DateTime Function()? clock,
}) async {
  tester.view
    ..physicalSize = Size(width, height)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await prepareQaFonts(tester);
  final now = clock ?? () => _now;
  final services = (await tester.runAsync(() async {
    final s = await testServices(now: now);
    await s.store.settings.set(Settings.watchJournalEnabled, enabled);
    if (entries) {
      await s.store.watchJournal.record(
        room: _room,
        at: _now,
        kind: WatchJournalKind.started,
        session: 'private-session-marker',
      );
      await s.store.watchJournal.record(
        room: _room,
        at: _now.add(const Duration(minutes: 5)),
        kind: WatchJournalKind.stopped,
        session: 'private-session-marker',
        reason: WatchStopReason.closed,
      );
      await s.store.watchJournal.record(
        room: LiveRoom(platform: 'huya', roomId: '943153', nick: 'YesterdayMarker'),
        at: _now.subtract(const Duration(days: 1)),
        kind: WatchJournalKind.started,
        session: 'yesterday',
      );
    }
    return s;
  }))!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => services.close().timeout(const Duration(seconds: 15)));
  });
  final strings = (await tester.runAsync(loadStrings))!;
  final oldToast = AppNavigator.toast;
  AppNavigator.toast = (_) {};
  addTearDown(() => AppNavigator.toast = oldToast);
  await tester.runAsync(() async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          watchJournalClockProvider.overrideWithValue(now),
          if (saver != null) watchJournalSaverProvider.overrideWithValue(saver),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: RepaintBoundary(
            key: const ValueKey('journal-capture'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: _qaTheme(dark, fontFamily),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: WatchJournalPage(store: services.store, room: room),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await _settle(tester);
  return services;
}

ThemeData _qaTheme(bool dark, String? fontFamily) {
  final theme = LiveTheme(primaryColor: const Color(0xff2e6fe0), fontFamily: fontFamily);
  return dark ? theme.dark : theme.light;
}

void main() {
  setUpAll(() async {
    final font = Platform.environment['PURELIVE_FEEDBACK_FONT'];
    if (font != null) {
      final bytes = await File(font).readAsBytes();
      await (FontLoader('JournalNotoQA')..addFont(Future.syncValue(bytes.buffer.asByteData()))).load();
    }
  });

  for (final sample in [
    (name: 'phone', width: 420.0, height: 900.0, scale: 1.0, dark: false),
    (name: 'phone-large', width: 420.0, height: 900.0, scale: 1.3, dark: false),
    (name: 'landscape', width: 740.0, height: 360.0, scale: 1.0, dark: false),
    (name: 'desktop-dark', width: 1280.0, height: 800.0, scale: 1.0, dark: true),
  ]) {
    testWidgets('journal visual QA ${sample.name}', (tester) async {
      final s = await _pump(
        tester,
        enabled: true,
        width: sample.width,
        height: sample.height,
        scale: sample.scale,
        dark: sample.dark,
        fontFamily: Platform.environment['PURELIVE_FEEDBACK_FONT'] == null ? null : 'JournalNotoQA',
      );
      final room = LiveRoom(platform: 'bilibili', roomId: '943152', nick: '本机示例主播');
      await tester.runAsync(() async {
        await s.store.watchJournal.record(room: room, at: _now, kind: WatchJournalKind.started, session: 'qa-only');
        await s.store.watchJournal.record(
          room: room,
          at: _now.add(const Duration(minutes: 3)),
          kind: WatchJournalKind.stopped,
          session: 'qa-only',
          reason: WatchStopReason.closed,
        );
      });
      await _settle(tester);
      expect(tester.takeException(), isNull);
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('journal-capture')));
      final bytes = (await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        final bytes = data!.buffer.asUint8List();
        final output = Platform.environment['PURELIVE_JOURNAL_QA_OUT'];
        if (output != null) {
          final dir = await Directory(output).create(recursive: true);
          await File('${dir.path}/journal-${sample.name}.png').writeAsBytes(bytes);
        }
        return bytes;
      }))!;
      expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    });
  }

  test('local exports never overwrite an existing or concurrent export', () async {
    final dir = await Directory.systemTemp.createTemp('purelive-journal-files-');
    addTearDown(() => dir.delete(recursive: true));
    final existing = File('${dir.path}/purelive-watch-${_now.microsecondsSinceEpoch}-0.txt');
    await existing.writeAsString('retained');
    final files = await Future.wait([
      writeWatchJournalExport(dir, 'one', now: _now),
      writeWatchJournalExport(dir, 'two', now: _now),
    ]);
    expect(files[0].path, isNot(files[1].path));
    expect(await files[0].readAsString(), 'one');
    expect(await files[1].readAsString(), 'two');
    expect(await existing.readAsString(), 'retained');
  });

  testWidgets('journal is opt-in and its categories do not silently enable capture', (tester) async {
    final s = await _pump(tester);
    expect(s.store.watchJournal.enabled, isFalse);
    expect(find.text('此范围暂无本地记录'), findsOneWidget);
    await _tapReal(tester, find.byKey(const ValueKey('watch-journal-enabled')));
    expect(s.store.watchJournal.enabled, isTrue);
    await _tapReal(tester, find.byKey(const ValueKey('watch-journal-options')));
    await _tapReal(tester, find.byKey(const ValueKey('watch-journal-starts')));
    expect(s.store.settings.get(Settings.watchJournalStarts), isFalse);
    expect(s.store.settings.get(Settings.watchJournalStops), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('calendar and type filters use real retained local observations', (tester) async {
    await _pump(tester, enabled: true, entries: true);
    expect(find.text('YesterdayMarker'), findsNothing);
    await _tapReal(tester, find.byKey(const ValueKey('watch-journal-period-all')));
    await tester.scrollUntilVisible(find.text('YesterdayMarker'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('YesterdayMarker'), findsOneWidget);
    await _tapReal(tester, find.byKey(const ValueKey('watch-journal-kind-stopped')));
    expect(find.text('YesterdayMarker'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('export writes an explicitly selected local file and excludes names, IDs and session tokens', (
    tester,
  ) async {
    final dir = (await tester.runAsync(() => Directory.systemTemp.createTemp('purelive-journal-ui-')))!;
    addTearDown(() => tester.runAsync(() => dir.delete(recursive: true)));
    String? text;
    await _pump(
      tester,
      enabled: true,
      entries: true,
      saver: (value) async {
        final file = await File('${dir.path}/journal.txt').writeAsString(value);
        text = value;
        return file.path;
      },
    );
    // Both the event and its real SQLite/isolate/file completion belong to
    // runAsync. Spawning the isolate under FakeAsync can stall its reply.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('watch-journal-export')));
      for (var attempt = 0; attempt < 10 && text == null; attempt++) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    });
    await tester.pumpAndSettle();
    expect(text, contains('本地观看记录（脱敏）'));
    expect(text, contains('开始观看'));
    expect(text, contains('停止观看'));
    expect(text, contains('哔哩哔哩'));
    expect(text, contains('离开或切换了观看画面'));
    for (final omitted in ['PrivateNameMarker', '943152', 'private-session-marker', 'YesterdayMarker']) {
      expect(text, isNot(contains(omitted)));
    }
    expect(await tester.runAsync(() async => File('${dir.path}/journal.txt').existsSync()), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('idle expired observations cannot reappear in an all-time export', (tester) async {
    var now = _now;
    String? exported;
    final s = await _pump(
      tester,
      enabled: true,
      entries: true,
      clock: () => now,
      saver: (text) async {
        exported = text;
        return 'local-export-test.txt';
      },
    );
    expect(find.text('PrivateNameMarker'), findsWidgets);
    await tester.runAsync(() => s.store.settings.set(Settings.watchJournalEnabled, false));
    now = now.add(const Duration(days: 367));
    await _tapReal(tester, find.byKey(const ValueKey('watch-journal-period-all')));
    expect(find.text('此范围暂无本地记录'), findsOneWidget);
    expect(await tester.runAsync(() => s.store.database.rows('SELECT id FROM watch_journal')), isEmpty);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('watch-journal-export')));
      for (var attempt = 0; attempt < 10 && exported == null; attempt++) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    });
    await tester.pumpAndSettle();
    expect(exported, contains('本地观看记录（脱敏）'));
    expect(exported, isNot(contains('2026-12-03')));
    expect(exported, isNot(contains('PrivateNameMarker')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('room-scoped clear remains cancelable and preserves other rooms', (tester) async {
    final s = await _pump(tester, enabled: true, entries: true, room: _room);
    await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('watch-journal-clear'))));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('取消')));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(s.store.watchJournal.list), hasLength(3));
    // Register both halves of the dialog action in real async time, so its
    // continuation can commit SQLite before a separate read awaits it.
    await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('watch-journal-clear'))));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final empty = s.store.watchJournal
          .watch(roomKey: WatchJournalStore.keyOf(_room))
          .firstWhere((rows) => rows.isEmpty);
      await tester.tap(find.byKey(const ValueKey('watch-journal-clear-confirm')));
      await empty.timeout(const Duration(seconds: 10));
    });
    await tester.pumpAndSettle();
    final retained = (await tester.runAsync(s.store.watchJournal.list))!;
    expect(retained.single.label, 'YesterdayMarker');
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(360, 800), const Size(840, 360)]) {
    testWidgets('journal wraps filters and scrolls large text at $size', (tester) async {
      await _pump(tester, width: size.width, height: size.height, scale: 2);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const ValueKey('watch-journal-period-quarter')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
