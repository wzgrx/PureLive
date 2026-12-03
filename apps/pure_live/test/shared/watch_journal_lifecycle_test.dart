import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';
import 'package:pure_live/shared/watch_history/watch_journal_recorder.dart';

import '../features/live_play/live_play_support.dart';
import '../features/multiview/multiview_support.dart';
import '../support.dart';

Future<LiveStore> _store() async {
  final store = await LiveStore.memory(cipher: FakeCipher());
  await store.settings.set(Settings.watchJournalEnabled, true);
  return store;
}

Future<List<WatchJournalEntry>> _entries(LiveStore store) async {
  await pumpEventQueue();
  await store.watchJournal.drained;
  return (await store.watchJournal.list()).reversed.toList();
}

PlaybackRequest _request({bool onDemand = false, bool empty = false}) => PlaybackRequest(
  site: SiteIds.bilibili,
  plan: PlaybackPlan(
    sources: empty ? [] : [const LineSource(LivePlayLine('https://media.example/generated.mp4'))],
    onDemand: onDemand,
  ),
);

LiveRoomController _controller(
  LiveStore store,
  FakeSite site,
  PlaybackSession session, {
  PlaybackInterruptionRegistry? registry,
}) => LiveRoomController(
  room: site.room,
  site: site,
  session: session,
  danmaku: FakeDanmaku(),
  danmakuSupported: false,
  store: store,
  interruptions: registry,
  refreshInterval: Duration.zero,
);

final class _StopGateEngine implements PlayerEngine {
  final delegate = FakeEngine();
  Completer<void>? entered;
  Completer<void>? release;
  @override
  Stream<EngineEvent> get events => delegate.events;
  @override
  bool get reportsFrames => false;
  @override
  Future<void> open(EngineMedia media) => delegate.open(media);
  @override
  Future<void> play() => delegate.play();
  @override
  Future<void> pause() => delegate.pause();
  @override
  Future<void> seek(Duration position) => delegate.seek(position);
  @override
  Future<void> setVolume(double volume) => delegate.setVolume(volume);
  @override
  Future<void> setAudioOnly({required bool enabled}) => delegate.setAudioOnly(enabled: enabled);
  @override
  Future<void> stop() async {
    if (release case final pending?) {
      if (!entered!.isCompleted) entered!.complete();
      await pending.future;
    }
    await delegate.stop();
  }

  @override
  Future<void> dispose() => delegate.dispose();
}

class _GatedRooms extends RoomsSite {
  final entered = Completer<void>();
  final answer = Completer<LiveRoom>();
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    if (roomId != 'late') return await super.getRoomDetail(roomId: roomId);
    if (!entered.isCompleted) entered.complete();
    return await answer.future;
  }
}

void main() {
  setUpAll(loadStrings);

  test('journal starts only on actual playing; internal stop, buffer and pause keep one observation', () async {
    final store = await _store();
    final engine = FakeEngine()..onOpen = (_) async {};
    final session = fakeSession(engine);
    final recorder = WatchJournalRecorder(store: store, session: session, room: liveRoom);
    addTearDown(() async {
      recorder.close();
      await session.dispose();
      await store.close();
    });
    await session.open(_request());
    expect(await _entries(store), isEmpty);
    engine
      ..emit(const EngineBuffering(buffering: false))
      ..emit(const EnginePlaying(playing: true));
    final first = (await _entries(store)).single;
    expect(first.kind, WatchJournalKind.started);
    engine.emit(const EngineBuffering(buffering: true));
    await session.pause();
    await session.stop();
    await session.open(_request());
    engine
      ..emit(const EngineBuffering(buffering: false))
      ..emit(const EnginePlaying(playing: true));
    expect(await _entries(store), hasLength(1));
    recorder
      ..close()
      ..close();
    await session.setVolume(0.4);
    final rows = await _entries(store);
    expect(rows.map((r) => r.kind), [WatchJournalKind.started, WatchJournalKind.stopped]);
    expect(rows.last.reason, WatchStopReason.closed);
    expect(rows.last.session, first.session);
  });

  test('enabling while playing samples now; opt-out never invents a close or backfills a session', () async {
    final store = await _store();
    await store.settings.set(Settings.watchJournalEnabled, false);
    final engine = FakeEngine();
    final session = fakeSession(engine);
    final recorder = WatchJournalRecorder(store: store, session: session, room: liveRoom);
    addTearDown(() async {
      recorder.close();
      await session.dispose();
      await store.close();
    });
    await session.open(_request());
    expect(await _entries(store), isEmpty);
    await store.settings.set(Settings.watchJournalEnabled, true);
    expect(await _entries(store), hasLength(1));
    await store.settings.set(Settings.watchJournalEnabled, false);
    await pumpEventQueue();
    await store.settings.set(Settings.watchJournalEnabled, true);
    expect(await _entries(store), hasLength(2));
    recorder.close();
    final rows = await _entries(store);
    expect(rows.map((r) => r.kind), [WatchJournalKind.started, WatchJournalKind.started, WatchJournalKind.stopped]);
    expect(rows[0].session, isNot(rows[1].session));
    expect(rows.last.session, rows[1].session);
  });

  test('stops-only records no unsuccessful opens and retains an actual-play observation', () async {
    final store = await _store();
    await store.settings.set(Settings.watchJournalStarts, false);
    final engine = FakeEngine();
    final session = fakeSession(engine);
    final recorder = WatchJournalRecorder(store: store, session: session, room: liveRoom);
    addTearDown(() async {
      recorder.close();
      await session.dispose();
      await store.close();
    });
    await session.open(_request(empty: true));
    expect(await _entries(store), isEmpty);
    await session.open(_request());
    expect(await _entries(store), isEmpty);
    recorder.close();
    final rows = await _entries(store);
    expect(rows, hasLength(1));
    expect(rows.single.kind, WatchJournalKind.stopped);
    expect(rows.single.reason, WatchStopReason.closed);
  });

  test('completed and exhausted errors stop once; actual playback afterwards creates a new correlation', () async {
    final store = await _store();
    final engine = FakeEngine();
    final session = fakeSession(engine);
    final recorder = WatchJournalRecorder(store: store, session: session, room: liveRoom);
    addTearDown(() async {
      recorder.close();
      await session.dispose();
      await store.close();
    });
    await session.open(_request(onDemand: true));
    engine.emit(const EngineCompleted());
    await session.retry();
    await session.open(_request(empty: true));
    recorder.close();
    final rows = await _entries(store);
    expect(rows.map((r) => r.kind), [
      WatchJournalKind.started,
      WatchJournalKind.stopped,
      WatchJournalKind.started,
      WatchJournalKind.stopped,
    ]);
    expect(rows[1].reason, WatchStopReason.completed);
    expect(rows[3].reason, WatchStopReason.failed);
    expect(rows[0].session, rows[1].session);
    expect(rows[2].session, rows[3].session);
    expect(rows[0].session, isNot(rows[2].session));
  });

  test('late retirement callbacks cannot stop a newer observation on the retained session', () async {
    final store = await _store();
    final session = fakeSession(FakeEngine());
    final recorder = WatchJournalRecorder(store: store, session: session, room: liveRoom);
    addTearDown(() async {
      recorder.close();
      await session.dispose();
      await store.close();
    });
    final emptyBarrier = recorder.captureEnd(WatchStopReason.interrupted);
    await session.open(_request());
    emptyBarrier();
    final oldBarrier = recorder.captureEnd(WatchStopReason.interrupted);
    recorder.end(WatchStopReason.closed);
    await session.open(_request());
    oldBarrier();
    expect((await _entries(store)).map((r) => r.kind), [
      WatchJournalKind.started,
      WatchJournalKind.stopped,
      WatchJournalKind.started,
    ]);
  });

  test('room quality, line, retry and retained presentation keep one watch; disposal closes it once', () async {
    final store = await _store();
    final engine = FakeEngine();
    final session = fakeSession(engine);
    final controller = _controller(store, FakeSite(liveRoom()), session);
    addTearDown(() async {
      controller.dispose();
      await session.dispose();
      await store.close();
    });
    await controller.start();
    final first = (await _entries(store)).single;
    await controller.selectQuality((controller.qualityIndex + 1) % controller.qualities.length);
    await session.selectLine(1);
    await session.pause();
    session.setPresentationVisible(visible: false);
    await session.resume();
    engine.emit(const EnginePlaying(playing: true));
    session.setPresentationVisible(visible: true);
    await controller.retry();
    expect(engine.opens.length, greaterThanOrEqualTo(4));
    expect(await _entries(store), hasLength(1));
    controller
      ..dispose()
      ..dispose();
    await session.setVolume(0.3);
    final rows = await _entries(store);
    expect(rows, hasLength(2));
    expect(rows.last.reason, WatchStopReason.closed);
    expect(rows.last.session, first.session);
  });

  test('failed room entry has no start; explicit offline stop and actual return are distinct observations', () async {
    final store = await _store();
    final engine = FakeEngine();
    final session = fakeSession(engine);
    final site = FakeSite(liveRoom())..detailError = const ApiChanged(SiteIds.bilibili);
    final controller = _controller(store, site, session);
    addTearDown(() async {
      controller.dispose();
      await session.dispose();
      await store.close();
    });
    await controller.start();
    expect(await _entries(store), isEmpty);
    site.detailError = null;
    await controller.retry();
    site.room = liveRoom(status: LiveStatus.offline);
    await controller.load();
    engine.emit(const EnginePlaying(playing: true));
    final stopped = await _entries(store);
    expect(stopped, hasLength(2));
    expect(stopped.last.reason, WatchStopReason.offline);
    site.room = liveRoom();
    await controller.load();
    final rows = await _entries(store);
    expect(rows, hasLength(3));
    expect(rows.last.kind, WatchJournalKind.started);
    expect(rows.last.session, isNot(rows.first.session));
  });

  test(
    'scheduled room interruption records only after the native barrier and restarts on actual restoration',
    () async {
      final store = await _store();
      final engine = _StopGateEngine();
      final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
      final registry = PlaybackInterruptionRegistry();
      final controller = _controller(store, FakeSite(liveRoom()), session, registry: registry);
      addTearDown(() async {
        if (engine.release case final gate? when !gate.isCompleted) gate.complete();
        controller.dispose();
        await session.dispose();
        await store.close();
      });
      await controller.start();
      engine
        ..entered = Completer<void>()
        ..release = Completer<void>();
      final acquiring = registry.acquire();
      await engine.entered!.future;
      engine.delegate.emit(const EnginePlaying(playing: true));
      expect(await _entries(store), hasLength(1));
      engine.release!.complete();
      final lease = await acquiring;
      final ended = await _entries(store);
      expect(ended, hasLength(2));
      expect(ended.last.reason, WatchStopReason.interrupted);
      engine.release = null;
      await lease.release();
      final restored = await _entries(store);
      expect(restored, hasLength(3));
      expect(restored.last.kind, WatchJournalKind.started);
      expect(restored.last.session, isNot(restored.first.session));
    },
  );

  test(
    'multiview same-room reload and quality retain observers; replacement and removal close only their cell',
    () async {
      final store = await _store();
      final site = RoomsSite();
      final engines = <FakeEngine>[];
      final controller = multiviewController(store, site, engines: engines);
      addTearDown(() async {
        controller.dispose();
        await controller.retirement;
        await store.close();
      });
      await controller.start();
      await controller.assign(0, pickRoom('1'));
      await controller.assign(1, pickRoom('2'));
      final firstSession = controller.cells[0].session;
      await controller.selectQuality(0, (controller.cells[0].qualityIndex + 1) % controller.cells[0].qualities.length);
      await controller.selectLine(0, 1);
      await controller.setAudioFocus(1);
      await controller.retry(0, reload: true);
      expect(controller.cells[0].session, same(firstSession));
      expect(await _entries(store), hasLength(2));
      await controller.assign(0, pickRoom('3'));
      final replaced = await _entries(store);
      expect(replaced, hasLength(4));
      expect(replaced[2].roomKey, WatchJournalStore.keyOf(pickRoom('1')));
      expect(replaced[2].reason, WatchStopReason.closed);
      expect(replaced[3].roomKey, WatchJournalStore.keyOf(pickRoom('3')));
      await controller.remove(0);
      controller.dispose();
      await controller.retirement;
      final rows = await _entries(store);
      expect(rows.where((r) => r.kind == WatchJournalKind.started), hasLength(3));
      expect(rows.where((r) => r.kind == WatchJournalKind.stopped), hasLength(3));
    },
  );

  test('a late multiview callback cannot attribute the retired player to a newly selected pending room', () async {
    final store = await _store();
    final site = _GatedRooms();
    final engines = <FakeEngine>[];
    final controller = multiviewController(store, site, engines: engines);
    addTearDown(() async {
      if (!site.answer.isCompleted) site.answer.complete(pickRoom('late'));
      controller.dispose();
      await controller.retirement;
      await store.close();
    });
    await controller.start();
    await controller.assign(0, pickRoom('1'));
    final assigning = controller.assign(0, pickRoom('late'));
    await site.entered.future;
    engines.first.emit(const EnginePlaying(playing: true));
    expect(await _entries(store), hasLength(2));
    site.answer.complete(pickRoom('late'));
    await assigning;
    final rows = await _entries(store);
    expect(rows, hasLength(3));
    expect(rows.last.roomKey, WatchJournalStore.keyOf(pickRoom('late')));
    expect(rows.last.kind, WatchJournalKind.started);
  });

  test('multiview interruption ends each actual cell and a fresh restored play gets a new session', () async {
    final store = await _store();
    final controller = multiviewController(store, RoomsSite());
    addTearDown(() async {
      controller.dispose();
      await controller.retirement;
      await store.close();
    });
    await controller.start();
    await controller.assign(0, pickRoom('1'));
    await controller.assign(1, pickRoom('2'));
    final suspending = controller.suspendPlayback();
    await controller.assign(0, pickRoom('ignored'), automatic: true);
    final restore = await suspending;
    final ended = await _entries(store);
    expect(ended, hasLength(4));
    expect(
      ended.where((r) => r.kind == WatchJournalKind.stopped).every((r) => r.reason == WatchStopReason.interrupted),
      isTrue,
    );
    await restore!(true);
    final rows = await _entries(store);
    expect(rows, hasLength(6));
    for (final room in ['1', '2']) {
      final starts = rows
          .where((r) => r.roomKey == WatchJournalStore.keyOf(pickRoom(room)) && r.kind == WatchJournalKind.started)
          .toList();
      expect(starts, hasLength(2));
      expect(starts[0].session, isNot(starts[1].session));
    }
  });
}
