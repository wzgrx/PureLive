import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';

import '../../support.dart';
import '../live_play/live_play_support.dart';
import 'multiview_support.dart';

class _GatedSite extends RoomsSite {
  final gate = Completer<LiveRoom>();
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) =>
      roomId == '3' ? gate.future : super.getRoomDetail(roomId: roomId);
}

void main() {
  setUpAll(loadStrings);
  Future<({MultiviewController controller, List<FakeEngine> engines, Future<void> Function() close})> setup({
    RoomsSite? site,
  }) async {
    final store = await memoryStore();
    final engines = <FakeEngine>[];
    final controller = MultiviewController(
      siteOf: (_) => site ?? RoomsSite(),
      newSession: () {
        final e = FakeEngine();
        engines.add(e);
        return fakeSession(e);
      },
      danmakuFor: (_) => FakeDanmaku(),
      danmakuSupports: (_) => true,
      store: store,
      maxCells: 4,
      mobile: true,
    );
    await controller.start();
    Future<void> close() async {
      controller.dispose();
      await controller.retirement;
      await store.close();
    }

    addTearDown(close);
    return (controller: controller, engines: engines, close: close);
  }

  test('main role and appearance changes retain the same healthy sessions and opens', () async {
    final h = await setup();
    final c = h.controller;
    await c.assign(0, pickRoom('1'));
    await c.assign(1, pickRoom('2'));
    await c.setAudioFocus(0);
    final before = c.cells.take(2).map((cell) => cell.session).toList();
    await c.setOverlayEnabled(enabled: true);
    expect(c.overlayProjection!.visibleIndices, [0, 1]);
    final intents = before.map((s) => s!.playIntentRevision).toList();
    for (final shape in MultiviewOverlayShape.values) {
      await c.setOverlayConfig(
        c.overlayConfig.copyWith(
          sharedStyle: c.overlayConfig.sharedStyle.copyWith(shape: shape, margin: 12, borderEnabled: true),
          presetId: 'custom',
        ),
      );
      await c.setOverlayAnchor(0, MultiviewOverlayAnchor.bottomLeft);
    }
    await c.setOverlayMain(1);
    expect(c.overlayProjection!.mainIndex, 1);
    expect(c.cells.take(2).map((cell) => cell.session), before);
    expect(h.engines, hasLength(2));
    expect(h.engines.map((e) => e.opens.length), [1, 1]);
    expect(h.engines.every((e) => e.stops == 0 && !e.disposed), isTrue);
    expect(before.map((s) => s!.playIntentRevision), intents);
  });
  test('only owned park pauses resume; a user pause and a repeated direct session pause stay paused', () async {
    final h = await setup();
    final c = h.controller;
    for (var i = 0; i < 4; i++) {
      await c.assign(i, pickRoom('${i + 1}'));
    }
    await c.setAudioFocus(0);
    await c.togglePlay(3);
    await c.setOverlayEnabled(enabled: true);
    expect(c.cells[2].session!.wantsPlayback, isFalse);
    expect(c.cells[3].session!.wantsPlayback, isFalse);
    expect(c.isCellPresented(2), isFalse);
    expect(c.cells[2].playback.audioOnly, isTrue);
    await c.setOverlayAuxCount(3);
    expect(c.cells[2].session!.wantsPlayback, isTrue);
    expect(c.cells[3].session!.wantsPlayback, isFalse);
    await c.setOverlayAuxCount(1);
    await c.cells[2].session!.pause();
    final manualIntent = c.cells[2].session!.playIntentRevision;
    await c.setOverlayAuxCount(3);
    expect(c.cells[2].session!.wantsPlayback, isFalse);
    expect(c.cells[2].session!.playIntentRevision, manualIntent);
    expect(h.engines.every((e) => e.opens.length == 1 && !e.disposed), isTrue);
  });
  test('a delayed hidden room resolver cannot open an invisible player and opens once when restored', () async {
    final site = _GatedSite();
    final h = await setup(site: site);
    final c = h.controller;
    final assigning = c.assign(2, pickRoom('3'));
    await Future<void>.delayed(const Duration(seconds: 1));
    await c.setOverlayEnabled(enabled: true);
    site.gate.complete(pickRoom('3'));
    await assigning;
    expect(h.engines, isEmpty, reason: 'late detail/quality must not open while parked');
    await c.setOverlayAuxCount(3);
    expect(h.engines, hasLength(1));
    expect(h.engines.single.opens, hasLength(1));
    expect(c.cells[2].session!.wantsPlayback, isTrue);
  });
  test('disabling overlay preserves the owned grid streams instead of shrinking or disposing them', () async {
    final h = await setup();
    final c = h.controller;
    for (var i = 0; i < 4; i++) {
      await c.assign(i, pickRoom('${i + 1}'));
    }
    await c.setAudioFocus(0);
    final sessions = c.cells.map((cell) => cell.session).toList();
    await c.setOverlayEnabled(enabled: true);
    await c.setOverlayEnabled(enabled: false);
    expect(c.layout, MultiviewLayout.quad);
    expect(c.cells.map((cell) => cell.session), sessions);
    expect(c.cells.every((cell) => cell.session!.wantsPlayback), isTrue);
    expect(h.engines.every((e) => e.opens.length == 1 && e.stops == 0 && !e.disposed), isTrue);
  });

  test('a failed native pause cannot leave a parked cell silently decoding', () async {
    final h = await setup();
    final c = h.controller;
    for (var i = 0; i < 4; i++) {
      await c.assign(i, pickRoom('${i + 1}'));
    }
    await c.setAudioFocus(0);
    final pauseGate = Completer<void>();
    h.engines[2].onPause = () => pauseGate.future;
    final applying = c.setOverlayEnabled(enabled: true);
    await Future<void>.delayed(const Duration(seconds: 1));
    pauseGate.completeError(StateError('synthetic native pause failure'));
    await applying;
    expect(
      h.engines[2].stops,
      greaterThan(0),
      reason: 'failed pause needs a resource-safe input fallback, not only a hidden flag',
    );
    expect(h.engines[0].stops, 0);
    expect(h.engines[1].stops, 0);
    await c.setOverlayAuxCount(3);
    expect(c.cells[2].session!.wantsPlayback, isFalse, reason: 'a failed quiesce must not be auto-resumed by layout');
  });

  test('late park pause failure still quiesces the old input after hidden assignment changes room epoch', () async {
    final h = await setup();
    final c = h.controller;
    for (var i = 0; i < 4; i++) {
      await c.assign(i, pickRoom('${i + 1}'));
    }
    await c.setAudioFocus(0);
    final gate = Completer<void>();
    h.engines[2].onPause = () => gate.future;
    final applying = c.setOverlayEnabled(enabled: true);
    await Future<void>.delayed(const Duration(seconds: 1));
    await c.assign(2, pickRoom('9'));
    expect(c.cells[2].room!.roomId, '9');
    gate.completeError(StateError('synthetic late native pause failure'));
    await applying;
    expect(
      h.engines[2].stops,
      greaterThan(0),
      reason: 'metadata epoch changes cannot abandon the still-owned old native input',
    );
    expect(h.engines[2].opens, hasLength(1));
    expect(h.engines[0].stops, 0);
    expect(h.engines[1].stops, 0);
    await c.setOverlayAuxCount(3);
    expect(h.engines[2].opens, hasLength(2), reason: 'the old-input fallback must not discard an explicit new room');
    expect(c.cells[2].room!.roomId, '9');
    expect(c.cells[2].session!.wantsPlayback, isTrue);
  });

  test('an obsolete park pause failure cannot stop a newer input on the same session', () async {
    final h = await setup();
    final c = h.controller;
    for (var i = 0; i < 4; i++) {
      await c.assign(i, pickRoom('${i + 1}'));
    }
    await c.setAudioFocus(0);
    final gate = Completer<void>();
    h.engines[2].onPause = () => gate.future;
    final applying = c.setOverlayEnabled(enabled: true);
    await Future<void>.delayed(const Duration(seconds: 1));
    final restoring = c.setOverlayAuxCount(3);
    await c.assign(2, pickRoom('9'));
    final stops = h.engines[2].stops;
    expect(h.engines[2].opens, hasLength(2));
    gate.completeError(StateError('synthetic obsolete native pause failure'));
    await applying;
    await restoring;
    expect(c.cells[2].room!.roomId, '9');
    expect(c.cells[2].session!.wantsPlayback, isTrue);
    expect(
      h.engines[2].stops,
      stops,
      reason: 'a stale park owns the previous input, not the current session object forever',
    );
  });

  test('late successful native pause cannot publish paused over a newer playing input', () async {
    final h = await setup();
    final c = h.controller;
    for (var i = 0; i < 4; i++) {
      await c.assign(i, pickRoom('${i + 1}'));
    }
    await c.setAudioFocus(0);
    final gate = Completer<void>();
    h.engines[2].onPause = () => gate.future;
    final applying = c.setOverlayEnabled(enabled: true);
    await Future<void>.delayed(const Duration(seconds: 1));
    final restoring = c.setOverlayAuxCount(3);
    await c.assign(2, pickRoom('9'));
    expect(c.cells[2].session!.state.status, PlaybackStatus.playing);
    gate.complete();
    await applying;
    await restoring;
    expect(c.cells[2].session!.wantsPlayback, isTrue);
    expect(
      c.cells[2].session!.state.status,
      PlaybackStatus.playing,
      reason: 'old pause completion must not mutate the new input state',
    );
    expect(h.engines[2].opens, hasLength(2));
  });

  test('late successful pause cannot undo a newer explicit resume on the same input', () async {
    final h = await setup();
    final c = h.controller;
    await c.assign(0, pickRoom('1'));
    final session = c.cells[0].session!;
    final gate = Completer<void>();
    h.engines[0].onPause = () => gate.future;
    final pausing = session.pause();
    await Future<void>.delayed(const Duration(seconds: 1));
    await session.resume();
    expect(session.wantsPlayback, isTrue);
    gate.complete();
    await pausing;
    expect(session.state.status, isNot(PlaybackStatus.paused), reason: 'same-input resume is a newer user intent');
    expect(session.wantsPlayback, isTrue);
    expect(h.engines[0].opens, hasLength(1));
  });
  test('switching the main to enabled disabled and parked roles preserves unique room bindings', () async {
    final h = await setup();
    final c = h.controller;
    for (var i = 0; i < 4; i++) {
      await c.assign(i, pickRoom('${i + 1}'));
    }
    await c.setAudioFocus(0);
    final sessions = c.cells.map((cell) => cell.session).toList();
    await c.setOverlayEnabled(enabled: true);
    for (final index in [1, 3, 2, 0]) {
      await c.setOverlayMain(index);
      expect(c.overlayConfig.valid, isTrue);
      expect(c.overlayProjection!.mainCellId, c.cells[index].id);
      expect(c.overlayProjection!.visibleCellIds, hasLength(2));
      expect(c.cells.map((cell) => cell.room!.roomId), ['1', '2', '3', '4']);
      expect(c.cells.map((cell) => cell.session), sessions);
    }
    await c.setOverlayAuxCount(3);
    expect(c.overlayProjection!.visibleCellIds, hasLength(4));
    expect(c.cells.every((cell) => cell.session!.wantsPlayback), isTrue);
    expect(h.engines.every((engine) => engine.opens.length == 1 && engine.stops == 0 && !engine.disposed), isTrue);
  });

  test('auxiliary count retains an explicitly enabled center role on equal count and growth', () async {
    final h = await setup();
    final c = h.controller;
    final slots = [for (final (index, slot) in c.overlayConfig.slots.indexed) slot.copyWith(enabled: index == 4)];
    await c.setOverlayConfig(c.overlayConfig.copyWith(enabled: true, slots: slots, presetId: 'custom'));
    final before = c.overlayConfig;
    final actualCenter = c.overlayProjection!.auxiliaries.singleWhere((slot) => slot.slotIndex == 4).cellId;
    await c.setOverlayAuxCount(1);
    expect(c.overlayConfig, before, reason: 'confirming the displayed count must not switch to a different corner');
    await c.setOverlayAuxCount(2);
    expect(c.overlayConfig.slots[4].enabled, isTrue, reason: 'growing adds a role without removing the chosen center');
    expect(c.overlayConfig.requestedAuxCount, 2);
    expect(
      c.overlayConfig.slots.map((slot) => (slot.anchor, slot.styleOverride)),
      before.slots.map((slot) => (slot.anchor, slot.styleOverride)),
    );
    expect(c.overlayProjection!.auxiliaries.singleWhere((slot) => slot.slotIndex == 4).cellId, actualCenter);
    final enabled = c.overlayConfig.slots.indexed.where((entry) => entry.$2.enabled).map((entry) => entry.$1).toList();
    await c.setOverlayAuxCount(1);
    expect(c.overlayConfig.slots[enabled.first].enabled, isTrue);
    expect(
      c.overlayConfig.slots[enabled.last].enabled,
      isFalse,
      reason: 'shrinking removes only the current enabled tail',
    );
    expect(h.engines, isEmpty);
  });
  for (final control in ['pause', 'stop']) {
    test('a user $control after a deferred explicit assignment cancels opening that room', () async {
      final h = await setup();
      final c = h.controller;
      for (var i = 0; i < 4; i++) {
        await c.assign(i, pickRoom('${i + 1}'));
      }
      await c.setAudioFocus(0);
      final gate = Completer<void>();
      var pauses = 0;
      h.engines[2].onPause = () => ++pauses == 1 ? gate.future : Future<void>.value();
      final applying = c.setOverlayEnabled(enabled: true);
      await Future<void>.delayed(const Duration(seconds: 1));
      await c.assign(2, pickRoom('9'));
      if (control == 'pause') {
        await c.togglePlay(2);
      } else {
        await c.cells[2].session!.stop();
      }
      gate.completeError(StateError('synthetic old-input pause failure'));
      await applying;
      await c.setOverlayAuxCount(3);
      expect(c.cells[2].room!.roomId, '9');
      expect(h.engines[2].opens, hasLength(1), reason: 'a newer user control cancels only this queued room');
      expect(c.cells[2].session!.wantsPlayback, isFalse);
      expect(h.engines[0].stops, 0);
      expect(h.engines[1].stops, 0);
    });
  }
}
