import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';

import '../../support.dart';
import '../live_play/live_play_support.dart';
import 'multiview_support.dart';

MultiviewController _controller(LiveStore store, List<FakeEngine> engines, {bool tv = false}) => MultiviewController(
  siteOf: (_) => RoomsSite(),
  newSession: () {
    final engine = FakeEngine();
    engines.add(engine);
    return fakeSession(engine);
  },
  danmakuFor: (_) => FakeDanmaku(),
  danmakuSupports: (_) => true,
  store: store,
  maxCells: tv ? 4 : 6,
  persistSession: !tv,
  cellOptionsKey: tv ? 'issue325-tv-options' : null,
  initialLayout: tv ? MultiviewLayout.single : MultiviewLayout.quad,
);

Future<void> _close(MultiviewController controller) async {
  controller.dispose();
  await controller.retirement;
}

void main() {
  setUpAll(loadStrings);
  test('ordinary overlay restores portable room roles without opening until explicit restore', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final first = _controller(store, []);
    await first.start();
    await first.assign(0, pickRoom('1'));
    await first.assign(1, pickRoom('2'));
    await first.setAudioFocus(0);
    await first.setOverlayEnabled(enabled: true);
    await first.setOverlayAuxCount(3);
    await first.setOverlayMain(3);
    await first.setOverlayConfig(
      first.overlayConfig.copyWith(
        sharedStyle: const MultiviewOverlayStyle(shape: MultiviewOverlayShape.circle, borderEnabled: true),
      ),
    );
    first.setCellDanmakuEnabled(1, enabled: false);
    final expected = first.overlayConfig;
    await Future<void>.delayed(const Duration(seconds: 1));
    await _close(first);
    final engines = <FakeEngine>[];
    final restored = _controller(store, engines);
    addTearDown(() => _close(restored));
    await restored.start();
    expect(restored.overlayConfig, expected);
    expect(restored.overlayProjection!.mainCellId, restored.cells[3].id);
    expect(restored.cells[1].danmakuEnabled, isFalse);
    expect(restored.cells.every((cell) => cell.room == null), isTrue);
    expect(engines, isEmpty, reason: 'restoring a presentation must not start saved streams automatically');
    await restored.restoreLast();
    expect(restored.cells.take(2).map((cell) => cell.room!.roomId), ['1', '2']);
    expect(engines, hasLength(2));
    expect(engines.every((engine) => engine.opens.length == 1), isTrue);
  });

  test('TV persists style but omits room main and auxiliary bindings and retains ordinary memento', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    const ordinary = '{"layout":"quad","rooms":[{"platform":"bilibili","roomId":"98"}]}';
    await store.meta.set(MultiviewController.sessionKey, ordinary);
    final first = _controller(store, [], tv: true);
    await first.start();
    await first.setOverlayEnabled(enabled: true);
    await first.assign(0, pickRoom('1'));
    await first.assign(1, pickRoom('2'));
    await first.setOverlayMain(1);
    await first.setOverlayAnchor(0, MultiviewOverlayAnchor.center);
    await first.setOverlayConfig(
      first.overlayConfig.copyWith(
        sharedStyle: const MultiviewOverlayStyle(shape: MultiviewOverlayShape.circle, margin: 16),
      ),
    );
    await Future<void>.delayed(const Duration(seconds: 1));
    final saved = jsonDecode((await store.meta.get('issue325-tv-options'))!) as Map<String, dynamic>;
    expect(saved.containsKey('rooms'), isFalse);
    expect(saved.containsKey('layout'), isFalse);
    final overlay = saved['overlay'] as Map<String, dynamic>;
    expect(overlay.containsKey('mainIndex'), isFalse);
    expect((overlay['slots'] as List).every((slot) => !(slot as Map).containsKey('cellIndex')), isTrue);
    await _close(first);
    final engines = <FakeEngine>[];
    final restored = _controller(store, engines, tv: true);
    addTearDown(() => _close(restored));
    await restored.start();
    expect(restored.overlayConfig.enabled, isTrue);
    expect(restored.overlayConfig.mainIndex, 0);
    for (final placement in restored.overlayProjection!.auxiliaries) {
      expect(
        restored.overlayConfig.slots[placement.slotIndex].cellIndex,
        placement.cellIndex,
        reason: 'runtime choices are explicit even though the persisted TV style omits room bindings',
      );
    }
    expect(restored.overlayProjection!.visibleCellIds, {restored.cells[0].id, restored.cells[1].id});
    expect(restored.overlayConfig.sharedStyle.shape, MultiviewOverlayShape.circle);
    expect(restored.overlayConfig.slots[0].anchor, MultiviewOverlayAnchor.center);
    expect(restored.cells.every((cell) => cell.room == null), isTrue);
    expect(engines, isEmpty);
    expect(await store.meta.get(MultiviewController.sessionKey), ordinary);
  });
}
