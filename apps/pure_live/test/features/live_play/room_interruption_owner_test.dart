import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';

import '../../support.dart';
import 'live_play_support.dart';

class _GatedSite extends FakeSite {
  new(this.phase) : super(liveRoom());
  final String phase;
  final entered = Completer<void>();
  final finish = Completer<void>();
  bool _once = false;
  Future<void> gate(String step) async {
    if (step != phase || _once) return;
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

class _RestoreGateSite extends FakeSite {
  new() : super(liveRoom());
  bool gated = false;
  final entered = Completer<void>();
  final finish = Completer<void>();
  @override
  Future<List<String>> getPlayUrls({required LiveRoom detail, required LivePlayQuality quality}) async {
    if (gated) {
      gated = false;
      entered.complete();
      await finish.future;
    }
    return await super.getPlayUrls(detail: detail, quality: quality);
  }
}

void main() {
  setUpAll(loadStrings);
  for (final phase in ['detail', 'qualities', 'urls']) {
    test('interruption fences a pending $phase result and reloads the original owner once', () async {
      final store = await LiveStore.memory(cipher: FakeCipher());
      final engine = FakeEngine();
      final session = fakeSession(engine);
      final registry = PlaybackInterruptionRegistry();
      final site = _GatedSite(phase);
      final controller = LiveRoomController(
        room: liveRoom(),
        site: site,
        session: session,
        danmaku: FakeDanmaku(),
        danmakuSupported: true,
        store: store,
        interruptions: registry,
        refreshInterval: Duration.zero,
      );
      addTearDown(() async {
        controller.dispose();
        await session.dispose();
        await store.close();
      });
      final starting = controller.start();
      await site.entered.future;
      final lease = await registry.acquire();
      expect(controller.interruptionHeld, isTrue);
      expect(engine.opens, isEmpty);
      site.finish.complete();
      await starting;
      expect(engine.opens, isEmpty, reason: 'the late resolver cannot pass the media gate');
      await lease.release();
      expect(controller.interruptionHeld, isFalse);
      expect(engine.opens, hasLength(1));
      await controller.start();
      expect(engine.opens, hasLength(1), reason: 'deferred initialization is idempotent');
    });
  }
  test('an originally paused room restores muted first and keeps its exact volume paused', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final engine = FakeEngine();
    final session = fakeSession(engine);
    final registry = PlaybackInterruptionRegistry();
    final controller = LiveRoomController(
      room: liveRoom(),
      site: FakeSite(liveRoom()),
      session: session,
      danmaku: FakeDanmaku(),
      danmakuSupported: true,
      store: store,
      interruptions: registry,
      refreshInterval: Duration.zero,
    );
    addTearDown(() async {
      controller.dispose();
      await session.dispose();
      await store.close();
    });
    await controller.start();
    await controller.setVolume(0.35);
    await session.pause();
    final lease = await registry.acquire();
    await lease.release();
    expect(engine.opens, hasLength(2));
    expect(engine.openVolumes.last, 0);
    expect(session.state.volume, 0.35);
    expect(session.state.status.name, 'paused');
  });
  test('a user pause while held and a disposed owner never auto reopen', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final engine = FakeEngine();
    final session = fakeSession(engine);
    final registry = PlaybackInterruptionRegistry();
    final controller = LiveRoomController(
      room: liveRoom(),
      site: FakeSite(liveRoom()),
      session: session,
      danmaku: FakeDanmaku(),
      danmakuSupported: true,
      store: store,
      interruptions: registry,
      refreshInterval: Duration.zero,
    );
    addTearDown(() async {
      controller.dispose();
      await session.dispose();
      await store.close();
    });
    await controller.start();
    final lease = await registry.acquire();
    await controller.togglePlayback();
    await lease.release();
    expect(engine.opens, hasLength(1));
    final next = await registry.acquire();
    controller.dispose();
    await next.release();
    expect(session.interruptionHeld, isFalse);
    expect(engine.opens, hasLength(1));
  });
  test('an initial open deferred before initialization resumes without duplicate subscriptions', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final engine = FakeEngine();
    final session = fakeSession(engine);
    final registry = PlaybackInterruptionRegistry();
    final danmaku = FakeDanmaku();
    final controller = LiveRoomController(
      room: liveRoom(),
      site: FakeSite(liveRoom()),
      session: session,
      danmaku: danmaku,
      danmakuSupported: true,
      store: store,
      interruptions: registry,
      refreshInterval: Duration.zero,
    );
    addTearDown(() async {
      controller.dispose();
      await session.dispose();
      await store.close();
    });
    final lease = await registry.acquire();
    await controller.start();
    expect(engine.opens, isEmpty);
    await lease.release();
    await controller.start();
    expect(engine.opens, hasLength(1));
    expect(danmaku.connects, hasLength(1));
  });
  for (final intent in ['pause', 'sleep', 'volume']) {
    test('a $intent during fresh restoration wins over the interruption snapshot', () async {
      final store = await LiveStore.memory(cipher: FakeCipher());
      final engine = FakeEngine();
      final session = fakeSession(engine);
      final registry = PlaybackInterruptionRegistry();
      final site = _RestoreGateSite();
      final controller = LiveRoomController(
        room: liveRoom(),
        site: site,
        session: session,
        danmaku: FakeDanmaku(),
        danmakuSupported: true,
        store: store,
        interruptions: registry,
        refreshInterval: Duration.zero,
        minuteLength: const Duration(seconds: 1),
      );
      addTearDown(() async {
        controller.dispose();
        await session.dispose();
        await store.close();
      });
      await controller.start();
      await controller.setVolume(0.7);
      final lease = await registry.acquire();
      site.gated = true;
      final restoring = lease.release();
      await site.entered.future;
      if (intent == 'pause') {
        await controller.togglePlayback();
      }
      if (intent == 'volume') {
        await controller.setVolume(0.2);
      }
      if (intent == 'sleep') {
        controller.setSleepTimer(enabled: true, minutes: 1);
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      site.finish.complete();
      await restoring;
      if (intent == 'volume') {
        expect(engine.opens, hasLength(2));
        expect(engine.openVolumes.last, 0.2);
        expect(session.state.volume, 0.2);
      } else {
        expect(engine.opens, hasLength(1));
      }
      expect(controller.interruptionHeld, isFalse);
    });
  }
  test('a foreground route lost while fresh restoration resolves cannot reopen behind another page', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final engine = FakeEngine();
    final session = fakeSession(engine);
    final registry = PlaybackInterruptionRegistry();
    final site = _RestoreGateSite();
    var foreground = true;
    final controller = LiveRoomController(
      room: liveRoom(),
      site: site,
      session: session,
      danmaku: FakeDanmaku(),
      danmakuSupported: true,
      store: store,
      interruptions: registry,
      refreshInterval: Duration.zero,
      mayRestoreInterruption: () => foreground,
    );
    addTearDown(() async {
      controller.dispose();
      await session.dispose();
      await store.close();
    });
    await controller.start();
    final lease = await registry.acquire();
    site.gated = true;
    final restoring = lease.release();
    await site.entered.future;
    foreground = false;
    controller.reevaluateInterruptionRestoration();
    site.finish.complete();
    await restoring;
    expect(engine.opens, hasLength(1));
    foreground = true;
    await controller.togglePlayback();
    expect(engine.opens, hasLength(2));
  });
}
