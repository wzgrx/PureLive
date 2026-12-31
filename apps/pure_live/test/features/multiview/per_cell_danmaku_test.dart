import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_session.dart';
import 'package:pure_live/features/multiview/widgets/cell_danmaku.dart';
import 'package:pure_live/shared/danmaku/styled_danmaku_overlay.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

import '../../support.dart';
import '../live_play/live_play_support.dart' show FakeEngine, fakeSession;
import 'multiview_support.dart';

class _Connection implements DanmakuConnection {
  final input = StreamController<DanmakuEvent>.broadcast(sync: true);
  final args = <Object?>[];
  Completer<void>? gate;
  int closes = 0;
  @override
  DanmakuStatus status = DanmakuStatus.idle;
  @override
  Stream<DanmakuEvent> get events => input.stream;
  @override
  bool get isConnected => status == DanmakuStatus.connected;
  @override
  Duration get heartbeatInterval => Duration.zero;
  @override
  void heartbeat() {}
  @override
  Future<void> connect(Object? value) async {
    args.add(value);
    if (gate case final gate?) await gate.future;
    status = DanmakuStatus.connected;
    input.add(const DanmakuReady());
  }

  @override
  Future<void> close() async {
    closes++;
    status = DanmakuStatus.idle;
  }

  void chat(String text) => input.add(
    DanmakuReceived(
      LiveMessage(
        type: LiveMessageType.chat,
        userName: 'Viewer',
        userId: 'viewer',
        message: text,
        color: LiveMessageColor.white,
      ),
    ),
  );
}

void main() {
  setUpAll(loadStrings);
  test('repeated reads return identical cell and selected-room streams', () async {
    final store = await memoryStore();
    final controller = multiviewController(store, RoomsSite());
    addTearDown(() async {
      controller.dispose();
      await controller.retirement;
      await store.close();
    });
    expect(identical(controller.flyingFor(0), controller.flyingFor(0)), isTrue);
    expect(identical(controller.retractionsFor(0), controller.retractionsFor(0)), isTrue);
    expect(identical(controller.flying, controller.flying), isTrue);
    expect(identical(controller.retractions, controller.retractions), isTrue);
  });
  test('all-cell scope delivers independent streams and one-cell disable never closes another room', () async {
    final store = await memoryStore();
    final connections = <_Connection>[];
    final controller = MultiviewController(
      siteOf: (_) => RoomsSite(),
      newSession: () => fakeSession(FakeEngine()),
      danmakuFor: (_) {
        final c = _Connection();
        connections.add(c);
        return c;
      },
      danmakuSupports: (_) => true,
      store: store,
    );
    final one = <String>[];
    final two = <String>[];
    final s1 = controller.flyingFor(0).listen((m) => one.add(m.message));
    final s2 = controller.flyingFor(1).listen((m) => two.add(m.message));
    addTearDown(() async {
      await s1.cancel();
      await s2.cancel();
      controller.dispose();
      await controller.retirement;
      for (final c in connections) {
        await c.input.close();
      }
      await store.close();
    });
    await controller.start();
    controller
      ..setDanmakuScope(MultiviewDanmakuScope.all)
      ..setDanmakuEnabled(enabled: true);
    await controller.assign(0, pickRoom('a'));
    await controller.assign(1, pickRoom('b'));
    await pumpEventQueue();
    expect(connections, hasLength(2));
    expect(connections.every((c) => c.isConnected), isTrue);
    connections[0].chat('only a');
    connections[1].chat('only b');
    expect(one, ['only a']);
    expect(two, ['only b']);
    controller.setCellDanmakuEnabled(0, enabled: false);
    await pumpEventQueue();
    expect(connections[0].isConnected, isFalse);
    expect(connections[1].isConnected, isTrue);
    connections[0].chat('late a');
    connections[1].chat('still b');
    expect(one, ['only a']);
    expect(two, ['only b', 'still b']);
  });
  test('selected scope remains default and switching to all keeps the already connected owner', () async {
    final store = await memoryStore();
    final connections = <_Connection>[];
    final controller = MultiviewController(
      siteOf: (_) => RoomsSite(),
      newSession: () => fakeSession(FakeEngine()),
      danmakuFor: (_) {
        final c = _Connection();
        connections.add(c);
        return c;
      },
      danmakuSupports: (_) => true,
      store: store,
    );
    addTearDown(() async {
      controller.dispose();
      await controller.retirement;
      for (final c in connections) {
        await c.input.close();
      }
      await store.close();
    });
    await controller.start();
    controller.setDanmakuEnabled(enabled: true);
    await controller.assign(0, pickRoom('a'));
    await controller.assign(1, pickRoom('b'));
    await pumpEventQueue();
    expect(controller.danmakuScope, MultiviewDanmakuScope.selected);
    expect(connections.where((c) => c.isConnected), hasLength(1));
    final kept = connections.singleWhere((c) => c.isConnected);
    controller.setDanmakuScope(MultiviewDanmakuScope.all);
    await pumpEventQueue();
    expect(kept.isConnected, isTrue);
    expect(connections.where((c) => c.isConnected), hasLength(2));
  });
  test('interruption closes every cell connection and old sockets cannot feed restored rooms', () async {
    final store = await memoryStore();
    final connections = <_Connection>[];
    final registry = PlaybackInterruptionRegistry();
    final controller = MultiviewController(
      siteOf: (_) => RoomsSite(),
      newSession: () => fakeSession(FakeEngine()),
      danmakuFor: (_) {
        final c = _Connection();
        connections.add(c);
        return c;
      },
      danmakuSupports: (_) => true,
      store: store,
      interruptions: registry,
    );
    final received = <String>[];
    final listener = controller.flyingFor(0).listen((m) => received.add(m.message));
    addTearDown(() async {
      await listener.cancel();
      controller.dispose();
      await controller.retirement;
      for (final c in connections) {
        await c.input.close();
      }
      await store.close();
    });
    await controller.start();
    controller
      ..setDanmakuScope(MultiviewDanmakuScope.all)
      ..setDanmakuEnabled(enabled: true);
    await controller.assign(0, pickRoom('a'));
    await controller.assign(1, pickRoom('b'));
    await pumpEventQueue();
    final old = connections.toList();
    final lease = await registry.acquire();
    expect(old.every((c) => !c.isConnected), isTrue);
    old.first.chat('held');
    expect(received, isEmpty);
    await lease.release();
    expect(connections.where((c) => c.isConnected), hasLength(2));
    old.first.chat('late');
    expect(received, isEmpty);
    connections.firstWhere((c) => c.isConnected).chat('new');
    expect(received, ['new']);
  });
  test('a connect handshake that completes after disable is closed again and never emits', () async {
    final store = await memoryStore();
    final gate = Completer<void>();
    final connections = <_Connection>[];
    final controller = MultiviewController(
      siteOf: (_) => RoomsSite(),
      newSession: () => fakeSession(FakeEngine()),
      danmakuFor: (_) {
        final c = _Connection()..gate = gate;
        connections.add(c);
        return c;
      },
      danmakuSupports: (_) => true,
      store: store,
    );
    final received = <String>[];
    final listener = controller.flyingFor(0).listen((m) => received.add(m.message));
    addTearDown(() async {
      await listener.cancel();
      controller.dispose();
      await controller.retirement;
      for (final c in connections) {
        await c.input.close();
      }
      await store.close();
    });
    await controller.start();
    controller.setDanmakuEnabled(enabled: true);
    await controller.assign(0, pickRoom('a'));
    await pumpEventQueue();
    controller.setDanmakuEnabled(enabled: false);
    await pumpEventQueue();
    gate.complete();
    await pumpEventQueue();
    expect(connections.single.isConnected, isFalse);
    connections.single.chat('late');
    expect(received, isEmpty);
  });
  test('cell fit and chat options persist independently without reopening media or changing global fit', () async {
    final store = await memoryStore();
    final engines = <FakeEngine>[];
    MultiviewController create() => MultiviewController(
      siteOf: (_) => RoomsSite(),
      newSession: () {
        final e = FakeEngine();
        engines.add(e);
        return fakeSession(e);
      },
      danmakuFor: (_) => _Connection(),
      danmakuSupports: (_) => false,
      store: store,
    );
    final controller = create();
    await controller.start();
    await controller.assign(0, pickRoom('a'));
    final session = controller.cells.first.session;
    controller
      ..setCellFit(0, 2)
      ..setCellDanmakuEnabled(0, enabled: false)
      ..setDanmakuScope(MultiviewDanmakuScope.all);
    await pumpEventQueue();
    expect(controller.cells.first.session, same(session));
    expect(engines.single.opens, hasLength(1));
    expect(controller.store.settings.get(Settings.videoFitIndex), 0);
    final saved = (await readMultiviewSession(store.meta))!;
    expect(saved['danmakuScope'], 'all');
    expect((saved['cellOptions']! as List).first, {'danmaku': false, 'fit': 2});
    controller.dispose();
    await controller.retirement;
    final restored = create();
    await restored.start();
    expect(restored.danmakuScope, MultiviewDanmakuScope.all);
    expect(restored.fitIndexFor(0), 2);
    expect(restored.cells.first.danmakuEnabled, isFalse);
    restored.dispose();
    await restored.retirement;
    await store.close();
  });

  testWidgets('Issue #374: MultiviewCellDanmaku preserves translated stream across host and toolbar rebuilds', (
    tester,
  ) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));
    final conn = _Connection();
    final controller = MultiviewController(
      siteOf: (_) => RoomsSite(),
      newSession: () => fakeSession(FakeEngine()),
      danmakuFor: (_) => conn,
      danmakuSupports: (_) => true,
      store: services.store,
    );
    final host = (await tester.runAsync(() async {
      final h = TranslationHost(store: services.store, observeLifecycle: false);
      await h.ready;
      await h.updatePreferences(
        h.preferences.copyWith(enabled: true, danmakuDisplayMode: TranslationDisplayMode.bilingual),
      );
      return h;
    }))!;
    try {
      unawaited(controller.start());
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      controller.setDanmakuEnabled(enabled: true);
      unawaited(controller.assign(0, pickRoom('a')));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      final tick = ValueNotifier<int>(0);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services), translationHostProvider.overrideWithValue(host)],
          child: MaterialApp(
            home: ValueListenableBuilder<int>(
              valueListenable: tick,
              builder: (_, _, _) => MultiviewCellDanmaku(controller: controller, index: 0, translateCell: true),
            ),
          ),
        ),
      );
      await tester.pump();
      final first = tester.widget<StyledDanmakuOverlay>(find.byType(StyledDanmakuOverlay)).messages;
      host.debugSetActiveCaptionForTest(null);
      tick.value++;
      await tester.pump();
      final second = tester.widget<StyledDanmakuOverlay>(find.byType(StyledDanmakuOverlay)).messages;
      expect(identical(first, second), isTrue);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      host.dispose();
      controller.dispose();
      await conn.input.close();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(seconds: 5));
    }
  });
}
