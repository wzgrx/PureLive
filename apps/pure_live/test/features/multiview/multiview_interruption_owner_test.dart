import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';

import '../../support.dart';
import '../live_play/live_play_support.dart';
import 'multiview_support.dart';

class _GatedRooms extends RoomsSite {
  new(this.phase);
  final String phase;
  final entered = Completer<void>();
  final finish = Completer<void>();
  bool _once = false;
  Future<void> gate(String step) async {
    if (_once || phase != step) return;
    _once = true;
    entered.complete();
    await finish.future;
  }

  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    await gate('detail');
    return await super.getRoomDetail(roomId: roomId);
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoom detail}) async {
    await gate('qualities');
    return await super.getPlayQualities(detail: detail);
  }

  @override
  Future<List<String>> getPlayUrls({required LiveRoom detail, required LivePlayQuality quality}) async {
    await gate('urls');
    return await super.getPlayUrls(detail: detail, quality: quality);
  }
}

class _RestoringRooms extends RoomsSite {
  bool gate = false;
  final entered = Completer<void>();
  final finish = Completer<void>();
  @override
  Future<List<String>> getPlayUrls({required LiveRoom detail, required LivePlayQuality quality}) async {
    if (gate) {
      gate = false;
      entered.complete();
      await finish.future;
    }
    return await super.getPlayUrls(detail: detail, quality: quality);
  }
}

MultiviewController create(
  LiveStore store,
  RoomsSite site,
  PlaybackInterruptionRegistry registry,
  List<FakeEngine> engines, {
  bool Function()? mayAct,
}) => MultiviewController(
  siteOf: (_) => site,
  newSession: () {
    final engine = FakeEngine();
    engines.add(engine);
    return fakeSession(engine);
  },
  danmakuFor: (_) => FakeDanmaku(),
  danmakuSupports: (_) => false,
  store: store,
  interruptions: registry,
  mayActInForeground: mayAct,
);
void main() {
  setUpAll(loadStrings);
  for (final phase in ['detail', 'qualities', 'urls']) {
    test('resolving cell $phase is fenced before the interruption barrier', () async {
      final store = await memoryStore();
      final site = _GatedRooms(phase);
      final registry = PlaybackInterruptionRegistry();
      final engines = <FakeEngine>[];
      final controller = create(store, site, registry, engines);
      addTearDown(() async {
        controller.dispose();
        await controller.retirement;
        await store.close();
      });
      await controller.start();
      final assigning = controller.assign(0, pickRoom('1'));
      await site.entered.future;
      final lease = await registry.acquire();
      expect(controller.interruptionHeld, isTrue);
      expect(engines, isEmpty);
      site.finish.complete();
      await assigning;
      expect(engines, isEmpty);
      await lease.release();
      expect(engines.single.opens, hasLength(1));
      expect(controller.cells.first.room?.roomId, '1');
    });
  }
  test('mixed cells preserve session, audio focus, volume and original paused intent', () async {
    final store = await memoryStore();
    final registry = PlaybackInterruptionRegistry();
    final engines = <FakeEngine>[];
    final controller = create(store, RoomsSite(), registry, engines);
    addTearDown(() async {
      controller.dispose();
      await controller.retirement;
      await store.close();
    });
    await controller.start();
    await controller.assign(0, pickRoom('1'));
    await controller.assign(1, pickRoom('2'));
    await controller.setMixAudio(enabled: true);
    await controller.setVolume(0, 0.3);
    await controller.setVolume(1, 0.7);
    final first = controller.cells[0].session!;
    final second = controller.cells[1].session!;
    await first.pause();
    final audio = controller.audioIndex;
    final lease = await registry.acquire();
    await lease.release();
    expect(controller.cells[0].session, same(first));
    expect(controller.cells[1].session, same(second));
    expect(controller.audioIndex, audio);
    expect(first.state.status.name, 'paused');
    expect(second.state.status.name, 'playing');
    expect(first.state.volume, 0.3);
    expect(second.state.volume, 0.7);
    expect(engines.map((e) => e.opens.length), [2, 2]);
    expect(engines.every((e) => e.openVolumes.last == 0), isTrue);
  });
  test('same slot replacement while held opens the new explicit room, never the old snapshot', () async {
    final store = await memoryStore();
    final registry = PlaybackInterruptionRegistry();
    final engines = <FakeEngine>[];
    final controller = create(store, RoomsSite(), registry, engines);
    addTearDown(() async {
      controller.dispose();
      await controller.retirement;
      await store.close();
    });
    await controller.start();
    await controller.assign(0, pickRoom('1'));
    final id = controller.cells.first.id;
    final lease = await registry.acquire();
    await controller.assign(0, pickRoom('2'));
    expect(engines.single.opens, hasLength(1));
    await lease.release();
    expect(controller.cells.first.id, id);
    expect(controller.cells.first.room?.roomId, '2');
    expect(engines.single.opens, hasLength(2));
  });
  test('removed and user-paused held cells do not reopen by stale ID', () async {
    final store = await memoryStore();
    final registry = PlaybackInterruptionRegistry();
    final engines = <FakeEngine>[];
    final controller = create(store, RoomsSite(), registry, engines);
    addTearDown(() async {
      controller.dispose();
      await controller.retirement;
      await store.close();
    });
    await controller.start();
    await controller.assign(0, pickRoom('1'));
    await controller.assign(1, pickRoom('2'));
    final lease = await registry.acquire();
    await controller.togglePlay(0);
    await controller.remove(1);
    await lease.release();
    expect(engines.every((e) => e.opens.length == 1), isTrue);
    expect(controller.cells[1].room, isNull);
  });
  test('a foreground owner lost during a fresh cell restore cancels its late input', () async {
    final store = await memoryStore();
    final site = _RestoringRooms();
    final registry = PlaybackInterruptionRegistry();
    final engines = <FakeEngine>[];
    var allowed = true;
    final controller = create(store, site, registry, engines, mayAct: () => allowed);
    addTearDown(() async {
      controller.dispose();
      await controller.retirement;
      await store.close();
    });
    await controller.start();
    await controller.assign(0, pickRoom('1'));
    final lease = await registry.acquire();
    site.gate = true;
    final restoring = lease.release();
    await site.entered.future;
    allowed = false;
    controller.reevaluateForegroundPolicy();
    site.finish.complete();
    await restoring;
    expect(engines.single.opens, hasLength(1));
    expect(controller.interruptionHeld, isFalse);
    allowed = true;
    controller.reevaluateForegroundPolicy();
    await controller.togglePlay(0);
    expect(engines.single.opens, hasLength(2));
    expect(controller.cells.first.room?.roomId, '1');
  });
}
