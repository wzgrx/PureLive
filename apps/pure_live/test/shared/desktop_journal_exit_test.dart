// Deterministic real-store coverage of the production desktop exit boundary.
// Native-host end-to-end acceptance remains a separate normal-package check.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/app/desktop/close_dialog.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/shared/watch_history/watch_journal_recorder.dart';

import '../features/live_play/live_play_support.dart';
import '../support.dart';

Future<LiveStore> _store() async {
  final s = await LiveStore.memory(cipher: FakeCipher());
  await s.settings.set(Settings.watchJournalEnabled, true);
  return s;
}

Future<({WatchJournalRecorder recorder, PlaybackSession session, FakeEngine engine})> _watch(
  LiveStore store,
  String id,
) async {
  final engine = FakeEngine()..onOpen = (_) async {};
  final session = fakeSession(engine);
  final room = LiveRoom(platform: SiteIds.bilibili, roomId: id, title: 'Generated local playback');
  final recorder = WatchJournalRecorder(store: store, session: session, room: () => room);
  await session.open(
    PlaybackRequest(
      site: room.platform,
      plan: PlaybackPlan(
        sources: const [LineSource(LivePlayLine('https://media.example.test/generated.mp4'))],
        onDemand: true,
      ),
    ),
  );
  engine
    ..emit(const EngineBuffering(buffering: false))
    ..emit(const EnginePlaying(playing: true));
  await pumpEventQueue();
  await store.watchJournal.drained;
  return (recorder: recorder, session: session, engine: engine);
}

Future<List<WatchJournalEntry>> _rows(LiveStore store) async {
  await pumpEventQueue();
  await store.watchJournal.drained;
  return (await store.watchJournal.list()).reversed.toList();
}

WindowCloser _closer(
  LiveStore store, {
  required Future<void> Function() exit,
  CloseChoice? choice = (action: CloseAction.exit, remember: false),
  bool tray = false,
  bool mac = false,
  void Function()? hidden,
  void Function()? minimized,
  void Function()? failed,
}) => WindowCloser(
  settings: store.settings,
  primary: true,
  hasTray: () => tray,
  recordings: () => 0,
  ask: ({required tray, required recording, required askRemember, required remember}) async => choice,
  hide: () async {
    hidden?.call();
  },
  minimize: () async {
    minimized?.call();
  },
  exit: exit,
  show: () async {},
  failed: () => failed?.call(),
  hideOnClose: mac,
);

void main() {
  test('exit finishes only this Store active observers; old crash and peer Store remain open', () async {
    final a = await _store();
    final b = await _store();
    final one = await _watch(a, 'one');
    final two = await _watch(a, 'two');
    final peer = await _watch(b, 'peer');
    addTearDown(() async {
      one.recorder.close();
      two.recorder.close();
      peer.recorder.close();
      await Future.wait([one.session.dispose(), two.session.dispose(), peer.session.dispose()]);
      await a.close();
      await b.close();
    });
    await a.watchJournal.record(
      room: LiveRoom(platform: SiteIds.bilibili, roomId: 'old-generated'),
      at: DateTime.now(),
      kind: WatchJournalKind.started,
      session: 'generated-old-dead-owner',
    );
    final exit = await WatchJournalRecorder.finishForAppExit(a);
    final rows = await _rows(a);
    expect(rows.where((x) => x.kind == WatchJournalKind.started), hasLength(3));
    expect(rows.where((x) => x.kind == WatchJournalKind.stopped), hasLength(2));
    expect(
      rows.where((x) => x.kind == WatchJournalKind.stopped).every((x) => x.reason == WatchStopReason.exitRequested),
      isTrue,
    );
    expect(rows.where((x) => x.session == 'generated-old-dead-owner'), hasLength(1));
    expect(await _rows(b), hasLength(1));
    exit
      ..commit()
      ..commit();
    one.recorder.close();
    two.recorder.close();
    expect(await _rows(a), hasLength(5));
  });
  test('native refusal resumes a new observation span on the same engine without reopen', () async {
    final store = await _store();
    final owner = await _watch(store, 'same-session');
    addTearDown(() async {
      owner.recorder.close();
      await owner.session.dispose();
      await store.close();
    });
    final first = (await _rows(store)).single;
    final opens = owner.engine.opens.length;
    final exit = await WatchJournalRecorder.finishForAppExit(store);
    exit.resumeAfterRefusedExit();
    final rows = await _rows(store);
    expect(rows.map((x) => x.kind), [WatchJournalKind.started, WatchJournalKind.stopped, WatchJournalKind.started]);
    expect(rows[1].reason, WatchStopReason.exitRequested);
    expect(rows[1].session, first.session);
    expect(rows[2].session, isNot(first.session));
    expect(identical(owner.recorder.session, owner.session), isTrue);
    expect(owner.engine.opens, hasLength(opens));
    expect(owner.session.state.status, PlaybackStatus.playing);
  });
  test('original SQLite stop-write failure is surfaced, tokens retry once and drain alone is not success', () async {
    final store = await _store();
    final owner = await _watch(store, 'write-failure');
    addTearDown(() async {
      owner.recorder.close();
      await owner.session.dispose();
      await store.close();
    });
    final first = (await _rows(store)).single;
    await store.database.run(
      'CREATE TRIGGER generated_exit_fail BEFORE INSERT ON watch_journal '
      "WHEN NEW.kind='stopped' BEGIN SELECT RAISE(ABORT,'generated exit write failure'); END",
    );
    Object? failure;
    try {
      await WatchJournalRecorder.finishForAppExit(store);
    } on Object catch (error) {
      failure = error;
    }
    expect(failure, isNotNull);
    await store.watchJournal.drained;
    expect(await _rows(store), hasLength(1));
    await store.database.run('DROP TRIGGER generated_exit_fail');
    final retry = await WatchJournalRecorder.finishForAppExit(store);
    final rows = await _rows(store);
    expect(rows, hasLength(2));
    expect(rows.last.session, first.session);
    expect(rows.last.reason, WatchStopReason.exitRequested);
    retry.commit();
  });

  test('production exit bridge never reaches native destroy while the real journal writer is gated', () async {
    final store = await _store();
    final owner = await _watch(store, 'writer-gate');
    addTearDown(() async {
      owner.recorder.close();
      await owner.session.dispose();
      await store.close();
    });
    final entered = Completer<void>();
    final release = Completer<void>();
    var destroys = 0;
    final writer = store.database.transaction(() async {
      entered.complete();
      await release.future;
    });
    await entered.future.timeout(const Duration(seconds: 5));
    final closing = finishDesktopWindowExit(
      store: store,
      setPreventClose: (_) async {},
      destroy: () async {
        destroys++;
      },
    );
    try {
      await pumpEventQueue();
      expect(destroys, 0);
    } finally {
      if (!release.isCompleted) release.complete();
      await writer;
    }
    await closing;
    final rows = await _rows(store);
    expect(destroys, 1);
    expect(rows, hasLength(2));
    expect(rows.last.reason, WatchStopReason.exitRequested);
  });
  for (final mode in ['cancel', 'hide', 'minimize', 'mac-hide']) {
    test('close $mode keeps watching without a new observation boundary', () async {
      final store = await _store();
      final owner = await _watch(store, 'no-exit-$mode');
      addTearDown(() async {
        owner.recorder.close();
        await owner.session.dispose();
        await store.close();
      });
      var exits = 0;
      var hides = 0;
      var minimizes = 0;
      final closer = _closer(
        store,
        choice: mode == 'cancel' ? null : (action: CloseAction.minimize, remember: false),
        tray: mode == 'hide',
        mac: mode == 'mac-hide',
        hidden: () {
          hides++;
        },
        minimized: () {
          minimizes++;
        },
        exit: () async {
          exits++;
          await finishDesktopWindowExit(store: store, setPreventClose: (_) async {}, destroy: () async {});
        },
      );
      await closer.close();
      expect(exits, 0);
      expect(await _rows(store), hasLength(1));
      expect(hides, mode == 'hide' || mode == 'mac-hide' ? 1 : 0);
      expect(minimizes, mode == 'minimize' ? 1 : 0);
      expect(owner.session.state.status, PlaybackStatus.playing);
    });
  }
  test('close and tray exit join one production finish and native destroy', () async {
    final store = await _store();
    final owner = await _watch(store, 'single-flight');
    addTearDown(() async {
      owner.recorder.close();
      await owner.session.dispose();
      await store.close();
    });
    final entered = Completer<void>();
    final release = Completer<void>();
    var destroys = 0;
    final closer = _closer(
      store,
      exit: () => finishDesktopWindowExit(
        store: store,
        setPreventClose: (_) async {},
        beforeDestroy: () async {
          entered.complete();
          await release.future;
        },
        destroy: () async {
          destroys++;
        },
      ),
    );
    final first = closer.close();
    final second = closer.exitFromTray();
    try {
      await entered.future.timeout(const Duration(seconds: 5));
      expect(identical(first, second), isTrue);
      expect(destroys, 0);
    } finally {
      if (!release.isCompleted) release.complete();
    }
    await Future.wait([first, second]);
    expect(destroys, 1);
    expect(await _rows(store), hasLength(2));
  });
  test('real stop-write failure uses closer failure and a later click can retry without duplicate stop', () async {
    final store = await _store();
    final owner = await _watch(store, 'closer-retry');
    addTearDown(() async {
      owner.recorder.close();
      await owner.session.dispose();
      await store.close();
    });
    await store.database.run(
      'CREATE TRIGGER generated_exit_fail BEFORE INSERT ON watch_journal '
      "WHEN NEW.kind='stopped' BEGIN SELECT RAISE(ABORT,'generated exit write failure'); END",
    );
    var destroys = 0;
    var failures = 0;
    final closer = _closer(
      store,
      failed: () {
        failures++;
      },
      exit: () => finishDesktopWindowExit(
        store: store,
        setPreventClose: (_) async {},
        destroy: () async {
          destroys++;
        },
      ),
    );
    await closer.close();
    expect(failures, 1);
    expect(destroys, 0);
    expect(await _rows(store), hasLength(1));
    await store.database.run('DROP TRIGGER generated_exit_fail');
    await closer.close();
    expect(failures, 1);
    expect(destroys, 1);
    expect(await _rows(store), hasLength(2));
  });
  test('native error remains the original error when restoring preventClose also fails', () async {
    final store = await _store();
    final owner = await _watch(store, 'native-error');
    addTearDown(() async {
      owner.recorder.close();
      await owner.session.dispose();
      await store.close();
    });
    final original = StateError('generated-native-close');
    final restore = StateError('generated-prevent-close-restore');
    final opens = owner.engine.opens.length;
    final protection = <bool>[];
    await expectLater(
      finishDesktopWindowExit(
        store: store,
        setPreventClose: (value) async {
          protection.add(value);
          if (value) throw restore;
        },
        destroy: () async {
          throw original;
        },
      ),
      throwsA(same(original)),
    );
    final rows = await _rows(store);
    expect(protection, [false, true]);
    expect(rows, hasLength(3));
    expect(rows[1].reason, WatchStopReason.exitRequested);
    expect(rows[2].kind, WatchJournalKind.started);
    expect(owner.engine.opens, hasLength(opens));
  });
  test('optout and reenable while the exit writer waits never backfills the forgotten token', () async {
    final store = await _store();
    final owner = await _watch(store, 'optout-gate');
    addTearDown(() async {
      owner.recorder.close();
      await owner.session.dispose();
      await store.close();
    });
    final entered = Completer<void>();
    final toggle = Completer<void>();
    final toggled = Completer<void>();
    final release = Completer<void>();
    final writer = store.database.transaction(() async {
      entered.complete();
      await toggle.future;
      await store.settings.set(Settings.watchJournalEnabled, false);
      await store.settings.set(Settings.watchJournalEnabled, true);
      toggled.complete();
      await release.future;
    });
    await entered.future.timeout(const Duration(seconds: 5));
    final finishing = WatchJournalRecorder.finishForAppExit(store);
    try {
      toggle.complete();
      await toggled.future.timeout(const Duration(seconds: 5));
      await pumpEventQueue();
    } finally {
      if (!toggle.isCompleted) toggle.complete();
      if (!release.isCompleted) release.complete();
      await writer;
    }
    final attempt = await finishing;
    expect(await _rows(store), hasLength(1));
    attempt.resumeAfterRefusedExit();
    final rows = await _rows(store);
    expect(rows, hasLength(2));
    expect(rows.every((x) => x.kind == WatchJournalKind.started), isTrue);
  });
}
