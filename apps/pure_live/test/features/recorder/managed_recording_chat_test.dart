import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_record/live_record.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/app/recording.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/danmaku/connection_health.dart';
import 'package:pure_live/shared/danmaku/managed_connection.dart';

import '../../support.dart';
import '../live_play/live_play_support.dart';

final class _Protocol implements DanmakuConnection, DanmakuStartupBudget {
  final controller = StreamController<DanmakuEvent>.broadcast(sync: true);
  DanmakuCloseReason? initialFailure;
  Exception? startError;
  Completer<void>? gate;
  @override
  DanmakuStatus status = DanmakuStatus.idle;
  @override
  Stream<DanmakuEvent> get events => controller.stream;
  @override
  bool get isConnected => status == DanmakuStatus.connected;
  @override
  Duration get heartbeatInterval => const Duration(seconds: 45);
  @override
  Duration get startupBudget => const Duration(seconds: 80);
  @override
  void heartbeat() {}
  void emit(DanmakuEvent event) {
    status = switch (event) {
      DanmakuReady() => DanmakuStatus.connected,
      DanmakuClosed() => DanmakuStatus.closed,
      _ => status,
    };
    controller.add(event);
  }

  @override
  Future<void> connect(Object? args) async {
    status = DanmakuStatus.connecting;
    if (gate case final waiting?) await waiting.future;
    if (startError case final error?) throw error;
    final failure = initialFailure;
    emit(failure == null ? const DanmakuReady() : DanmakuClosed(failure));
  }

  @override
  Future<void> close() async {
    status = DanmakuStatus.idle;
  }
}

Future<void> _drain(WidgetTester tester, Future<void> Function() operation) async {
  var done = false;
  Object? failure;
  StackTrace? trace;
  await tester.runAsync(() async {
    unawaited(
      operation().then(
        (_) => done = true,
        onError: (Object error, StackTrace stack) {
          failure = error;
          trace = stack;
          done = true;
        },
      ),
    );
  });
  for (var i = 0; i < 10 && !done; i++) {
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  }
  expect(done, isTrue, reason: 'The original connector/store cleanup must drain');
  if (failure case final error?) Error.throwWithStackTrace(error, trace!);
}

RecordTask _task() => RecordTask(
  taskId: 'bilibili_synthetic',
  platform: SiteIds.bilibili,
  roomId: '6',
  title: 'fixture',
  nick: 'fixture',
  avatar: '',
  cover: '',
  createTime: DateTime(2026, 12, 4),
);
typedef _Fixture = ({
  AppServices services,
  List<_Protocol> protocols,
  DanmakuConnectionHub hub,
  RecordChatConnector connect,
  void Function(Completer<void>) holdNext,
});
Future<_Fixture> _fixture(
  WidgetTester tester, {
  bool firstFails = false,
  int retryCount = 1,
  bool throwFirstExtra = false,
  Completer<void>? firstGate,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final services = (await tester.runAsync(testServices))!;
  await tester.runAsync(() async {
    await services.store.settings.set(Settings.danmakuConnectionManaged, true);
    await services.store.settings.set(Settings.danmakuConnectionRetryEnabled, true);
    await services.store.settings.set(Settings.danmakuConnectionRetrySeconds, 5);
    await services.store.settings.set(Settings.danmakuConnectionRetryCount, retryCount);
  });
  final protocols = <_Protocol>[];
  var nextGate = firstGate;
  final hub = DanmakuConnectionHub();
  final registry = DanmakuRegistry(
    {
      SiteIds.bilibili: () {
        final protocol = _Protocol()..gate = nextGate;
        nextGate = null;
        if (protocols.isEmpty && firstFails) protocol.initialFailure = DanmakuCloseReason.connectionFailed;
        if (protocols.length == 1 && throwFirstExtra) protocol.startError = TimeoutException('synthetic transient');
        protocols.add(protocol);
        return protocol;
      },
    },
    decorate: (platform, factory) =>
        ManagedDanmakuConnection(platform: platform, factory: factory, settings: services.store.settings, hub: hub),
  );
  final connect = recordChatConnector(
    sites: SiteRegistry({SiteIds.bilibili: () => FakeSite(liveRoom())}),
    danmaku: registry,
    store: services.store,
    timeout: timeout,
  );
  addTearDown(() async {
    for (final control in [...hub.value]) {
      await _drain(tester, (control as ManagedDanmakuConnection).close);
    }
    await _drain(tester, services.close);
  });
  return (
    services: services,
    protocols: protocols,
    hub: hub,
    connect: connect,
    holdNext: (Completer<void> gate) => nextGate = gate,
  );
}

void main() {
  testWidgets('recording retains an initially failed managed connector until finite retry becomes ready', (
    tester,
  ) async {
    final f = await _fixture(tester, firstFails: true);
    var ended = 0;
    final received = <LiveMessage>[];
    final connection = await tester.runAsync(() => f.connect(_task(), onMessage: received.add, onEnded: () => ended++));
    expect(connection, isNotNull, reason: 'A real pending finite retry is still owned by this recording');
    addTearDown(() => _drain(tester, connection!.stop));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 6)));
    await tester.pump();
    expect(f.protocols, hasLength(2));
    expect(f.protocols.last.isConnected, isTrue);
    f.protocols.last.emit(
      const DanmakuReceived(
        LiveMessage(type: LiveMessageType.chat, userName: 'fixture', message: 'kept', color: LiveMessageColor.white),
      ),
    );
    expect(received.map((m) => m.message), ['kept']);
    expect(ended, 0);
  });
  testWidgets('recording ends once when retry is exhausted or an actual finite pending retry is cancelled', (
    tester,
  ) async {
    final f = await _fixture(tester);
    var ended = 0;
    final connection = (await tester.runAsync(() => f.connect(_task(), onMessage: (_) {}, onEnded: () => ended++)))!;
    addTearDown(() => _drain(tester, connection.stop));
    f.protocols.last.emit(const DanmakuClosed(DanmakuCloseReason.connectionFailed));
    expect(ended, 0);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 6)));
    await tester.pump();
    f.protocols.last.emit(const DanmakuClosed(DanmakuCloseReason.connectionFailed));
    expect(ended, 1);
    await _drain(tester, connection.stop);
    final another = (await tester.runAsync(() => f.connect(_task(), onMessage: (_) {}, onEnded: () => ended++)))!;
    addTearDown(() => _drain(tester, another.stop));
    f.protocols.last.emit(const DanmakuClosed(DanmakuCloseReason.connectionFailed));
    expect(ended, 1);
    f.hub.value.single.cancelNext();
    expect(ended, 2);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump();
    expect(ended, 2);
  });
  testWidgets('stop removes the recording health listener and late retry results cannot revive delivery', (
    tester,
  ) async {
    final initialGate = (await tester.runAsync(() async => Completer<void>()))!;
    final f = await _fixture(tester, firstGate: initialGate, timeout: const Duration(seconds: 1));
    var ended = 0;
    final received = <LiveMessage>[];
    RecordChatConnection? selected;
    Object? openError;
    await tester.runAsync(() async {
      final observed = f
          .connect(_task(), onMessage: received.add, onEnded: () => ended++)
          .then(
            (value) => selected = value,
            onError: (Object error) {
              openError = error;
            },
          );
      await Future<void>.delayed(const Duration(seconds: 2));
      initialGate.complete();
      await observed;
    });
    expect(
      openError,
      isNull,
      reason: 'A declared 80-second bootstrap cannot be cut to the generic one-second fixture budget',
    );
    final connection = selected!;
    final gate = Completer<void>();
    f.protocols.last.emit(const DanmakuClosed(DanmakuCloseReason.connectionFailed));
    expect(ended, 0);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 6)));
    await tester.pump();
    // A later manual action is explicitly held; stopping owns its retirement.
    f.holdNext(gate);
    final pending = f.hub.value.single.reconnectNow();
    await tester.pump();
    await _drain(tester, connection.stop);
    gate.complete();
    await pending;
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump();
    f.protocols.last.emit(
      const DanmakuReceived(
        LiveMessage(type: LiveMessageType.chat, userName: 'fixture', message: 'late', color: LiveMessageColor.white),
      ),
    );
    expect(received, isEmpty);
    expect(ended, 0);
    expect(f.hub.value, isEmpty);
  });
  testWidgets('a throwing extra attempt publishes its remaining recovery before recording sees Closed', (tester) async {
    final f = await _fixture(tester, retryCount: 2, throwFirstExtra: true);
    var ended = 0;
    final messages = <LiveMessage>[];
    final connection = (await tester.runAsync(
      () => f.connect(_task(), onMessage: messages.add, onEnded: () => ended++),
    ))!;
    addTearDown(() => _drain(tester, connection.stop));
    f.protocols.first.emit(const DanmakuClosed(DanmakuCloseReason.connectionFailed));
    expect(ended, 0);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 6)));
    await tester.pump();
    expect(f.protocols, hasLength(2));
    expect(ended, 0, reason: 'The failed first extra attempt still owns its second finite retry');
    final health = f.hub.value.single.health.value;
    expect(health.recoveryPending, isTrue);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 6)));
    await tester.pump();
    expect(f.protocols, hasLength(3));
    expect(f.protocols.last.isConnected, isTrue);
    f.protocols.last.emit(
      const DanmakuReceived(
        LiveMessage(
          type: LiveMessageType.chat,
          userName: 'fixture',
          message: 'after second retry',
          color: LiveMessageColor.white,
        ),
      ),
    );
    expect(messages.map((m) => m.message), ['after second retry']);
    f.protocols.last.emit(const DanmakuClosed(DanmakuCloseReason.connectionFailed));
    expect(ended, 1, reason: 'Only the exhausted budget ends the recording connector once');
  });
}
