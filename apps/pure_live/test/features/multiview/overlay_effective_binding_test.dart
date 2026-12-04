import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';

import '../../support.dart';
import '../live_play/live_play_support.dart';
import 'multiview_support.dart';

const _tvKey = 'issue325-effective-tv';
MultiviewController _controller(
  LiveStore store,
  List<FakeEngine> engines, {
  bool tv = false,
  int cap = 4,
  RoomsSite? site,
}) => MultiviewController(
  store: store,
  maxCells: cap,
  mobile: cap == 4,
  persistSession: !tv,
  cellOptionsKey: tv ? _tvKey : null,
  siteOf: (_) => site ?? RoomsSite(),
  newSession: () {
    final engine = FakeEngine();
    engines.add(engine);
    return fakeSession(engine);
  },
  danmakuFor: (_) => FakeDanmaku(),
  danmakuSupports: (_) => true,
);
Future<void> _close(MultiviewController controller) async {
  controller.dispose();
  await controller.retirement;
}

MultiviewOverlayPlacement _center(MultiviewController controller) =>
    controller.overlayProjection!.auxiliaries.singleWhere((slot) => slot.slotIndex == 4);
Future<({LiveStore store, MultiviewController controller, List<FakeEngine> engines})> _setup({bool tv = false}) async {
  final store = await memoryStore();
  final engines = <FakeEngine>[];
  final controller = _controller(store, engines, tv: tv);
  addTearDown(() async {
    await _close(controller);
    await store.close();
  });
  await controller.start();
  for (var i = 0; i < 4; i++) {
    await controller.assign(i, pickRoom('${i + 1}'));
  }
  await controller.setAudioFocus(0);
  var config = controller.overlayConfig.copyWith(
    enabled: true,
    presetId: 'custom',
    slots: [for (final (index, slot) in controller.overlayConfig.slots.indexed) slot.copyWith(enabled: index == 4)],
  );
  if (tv) config = MultiviewOverlayConfig.fromJson(config.toJson(includeBindings: false))!;
  await controller.setOverlayConfig(config);
  return (store: store, controller: controller, engines: engines);
}

void main() {
  setUpAll(loadStrings);
  for (final tv in [false, true]) {
    for (final toggle in [false, true]) {
      test(
        '${tv ? 'TV unbound' : 'phone overflow'} center keeps its actual room when ${toggle ? 'another role is enabled' : 'auxiliary count grows'}',
        () async {
          final h = await _setup(tv: tv);
          final c = h.controller;
          final before = _center(c);
          final room = c.cells[before.cellIndex].room!.identityKey;
          final sessions = c.cells.map((cell) => cell.session).toList();
          final ids = c.cells.map((cell) => cell.id).toList();
          await c.cells[before.cellIndex].session!.pause();
          if (toggle) {
            await c.setOverlayConfig(
              c.overlayConfig.copyWith(
                slots: [
                  for (final (index, slot) in c.overlayConfig.slots.indexed)
                    if (index == 0) slot.copyWith(enabled: true) else slot,
                ],
              ),
            );
          } else {
            await c.setOverlayAuxCount(2);
          }
          final after = _center(c);
          expect(
            after.cellId,
            before.cellId,
            reason: 'the visible center role must not silently switch to another actual cell',
          );
          expect(c.cells[after.cellIndex].room!.identityKey, room);
          expect(after.anchor, before.anchor);
          expect(after.style, before.style);
          expect(c.cells.map((cell) => cell.id), orderedEquals(ids));
          expect(
            c.cells[after.cellIndex].session!.wantsPlayback,
            isFalse,
            reason: 'adding another role must not undo a manual pause',
          );
          expect(c.cells.map((cell) => cell.session), orderedEquals(sessions));
          expect(c.cells, hasLength(4));
          expect(h.engines, hasLength(4));
          expect(
            h.engines.every((engine) => engine.opens.length == 1 && engine.stops == 0 && !engine.disposed),
            isTrue,
          );
        },
      );
    }
  }
  test('explicit visible binding swap remains an explicit room selection after fallback resolution', () async {
    final h = await _setup();
    final c = h.controller;
    await c.setOverlayAuxCount(2);
    final beforeCenter = _center(c);
    final beforeCorner = c.overlayProjection!.auxiliaries.singleWhere((slot) => slot.slotIndex == 0);
    final old = c.overlayConfig.slots[4].cellIndex;
    await c.setOverlayConfig(
      c.overlayConfig.copyWith(
        slots: [
          for (final (index, slot) in c.overlayConfig.slots.indexed)
            if (index == 4)
              slot.copyWith(cellIndex: beforeCorner.cellIndex)
            else if (index == 0)
              slot.copyWith(cellIndex: old, clearCellIndex: old == null)
            else
              slot,
        ],
      ),
    );
    expect(_center(c).cellId, beforeCorner.cellId);
    expect(c.overlayProjection!.auxiliaries.singleWhere((slot) => slot.slotIndex == 0).cellId, beforeCenter.cellId);
    expect(h.engines.every((engine) => engine.opens.length == 1), isTrue);
  });
  test('ordinary memento restores the actual center room on a larger capacity without auto-playing', () async {
    final h = await _setup();
    final first = h.controller;
    await first.setOverlayAuxCount(2);
    final expected = first.cells[_center(first).cellIndex].room!.roomId;
    await Future<void>.delayed(const Duration(seconds: 1));
    final saved = jsonDecode((await h.store.meta.get(MultiviewController.sessionKey))!) as Map;
    final savedSlots = (saved['overlay'] as Map)['slots'] as List;
    for (final placement in first.overlayProjection!.auxiliaries) {
      expect((savedSlots[placement.slotIndex] as Map)['cellIndex'], placement.cellIndex);
    }
    await _close(first);
    final engines = <FakeEngine>[];
    final restored = _controller(h.store, engines, cap: 6);
    addTearDown(() => _close(restored));
    await restored.start();
    expect(
      restored.cells,
      hasLength(4),
      reason: 'out-of-cap placeholder bindings must not allocate phantom cells on a larger client',
    );
    expect(engines, isEmpty, reason: 'reading a saved layout must not start playback');
    await restored.restoreLast();
    expect(restored.cells[_center(restored).cellIndex].room?.roomId, expected);
    final before = _center(restored).cellId;
    await restored.setOverlayAuxCount(3);
    expect(_center(restored).cellId, before);
    expect(restored.cells.length, lessThanOrEqualTo(6));
  });
  test('TV style reload strips bindings and rooms while later count changes retain its new actual center', () async {
    final h = await _setup(tv: true);
    final first = h.controller;
    await first.setOverlayAuxCount(2);
    await Future<void>.delayed(const Duration(seconds: 1));
    final saved = jsonDecode((await h.store.meta.get(_tvKey))!) as Map;
    expect(saved.containsKey('rooms'), isFalse);
    expect(saved.containsKey('focus'), isFalse);
    final overlay = saved['overlay'] as Map;
    expect(overlay.containsKey('mainIndex'), isFalse);
    expect((overlay['slots'] as List).every((slot) => !(slot as Map).containsKey('cellIndex')), isTrue);
    await _close(first);
    final engines = <FakeEngine>[];
    final restored = _controller(h.store, engines, tv: true);
    addTearDown(() => _close(restored));
    await restored.start();
    expect(restored.overlayConfig.mainIndex, 0);
    expect(restored.cells.every((cell) => cell.room == null), isTrue);
    expect(engines, isEmpty);
    final center = _center(restored);
    await restored.assign(center.cellIndex, pickRoom('42'));
    await restored.setOverlayAuxCount(3);
    expect(_center(restored).cellId, center.cellId);
    expect(restored.cells[_center(restored).cellIndex].room?.roomId, '42');
    expect(engines, hasLength(1));
    expect(engines.single.opens, hasLength(1));
  });
  test('editing count before explicit restore retains pending rooms across another restart without autoplay', () async {
    final h = await _setup();
    final expected = h.controller.cells[_center(h.controller).cellIndex].room!.roomId;
    await Future<void>.delayed(const Duration(seconds: 1));
    await _close(h.controller);
    final secondEngines = <FakeEngine>[];
    final second = _controller(h.store, secondEngines);
    addTearDown(() => _close(second));
    await second.start();
    expect(second.savedRooms.whereType<Object>(), hasLength(4));
    await second.setOverlayAuxCount(2);
    expect(second.cells.every((cell) => cell.room == null), isTrue);
    expect(secondEngines, isEmpty);
    await Future<void>.delayed(const Duration(seconds: 1));
    await _close(second);
    final thirdEngines = <FakeEngine>[];
    final third = _controller(h.store, thirdEngines);
    addTearDown(() => _close(third));
    await third.start();
    expect(thirdEngines, isEmpty);
    expect(
      third.savedRooms.whereType<Object>(),
      hasLength(4),
      reason: 'layout editing is not a decision to discard the pending room snapshot',
    );
    await third.restoreLast();
    expect(third.cells[_center(third).cellIndex].room?.roomId, expected);
  });
  for (final decision in [
    'dismiss',
    'assign',
    'hiddenAssign',
    'interruptedAssign',
    'ignoredAutomatic',
    'failedAssign',
    'remove',
  ]) {
    test(
      decision == 'ignoredAutomatic'
          ? 'ignored automatic interruption preserves pending rooms across restart'
          : 'explicit $decision consumes pending rooms and cannot resurrect them on restart',
      () async {
        final h = await _setup();
        await Future<void>.delayed(const Duration(seconds: 1));
        await _close(h.controller);
        final second = _controller(
          h.store,
          [],
          site: decision == 'failedAssign' ? (RoomsSite()..failing.add('9')) : null,
        );
        addTearDown(() => _close(second));
        await second.start();
        switch (decision) {
          case 'dismiss':
            second.dismissSaved();
          case 'assign':
            await second.assign(0, pickRoom('9'));
          case 'hiddenAssign':
            await second.assign(3, pickRoom('9'));
          case 'remove':
            await second.remove(0);
          case 'failedAssign':
            await second.assign(0, pickRoom('9'));
          case 'interruptedAssign':
            final interruptedRestore = await second.suspendPlayback();
            await second.assign(3, pickRoom('9'));
            await interruptedRestore?.call(false);
          case 'ignoredAutomatic':
            final ignoredRestore = await second.suspendPlayback();
            await second.assign(0, pickRoom('9'), automatic: true);
            await second.setOverlayAuxCount(2);
            await ignoredRestore?.call(false);
        }
        if (decision == 'ignoredAutomatic') {
          expect(
            second.savedRooms.whereType<Object>(),
            hasLength(4),
            reason: 'an ignored automatic request is not an accepted decision',
          );
        } else {
          expect(second.savedRooms, isEmpty, reason: 'an explicit replacement or clear consumes the old pending visit');
        }
        await Future<void>.delayed(const Duration(seconds: 1));
        await _close(second);
        final thirdEngines = <FakeEngine>[];
        final third = _controller(h.store, thirdEngines);
        addTearDown(() => _close(third));
        await third.start();
        expect(thirdEngines, isEmpty);
        await third.restoreLast();
        final roomIds = third.cells.map((cell) => cell.room?.roomId).whereType<String>();
        if (decision == 'ignoredAutomatic') {
          expect(roomIds.toSet(), {'1', '2', '3', '4'});
          return;
        }
        expect(roomIds, everyElement('9'));
        if (decision == 'assign' ||
            decision == 'hiddenAssign' ||
            decision == 'interruptedAssign' ||
            decision == 'failedAssign') {
          expect(third.cells.any((cell) => cell.room?.roomId == '9'), isTrue);
        } else {
          expect(roomIds, isEmpty);
          expect(thirdEngines, isEmpty);
        }
      },
    );
  }
}
