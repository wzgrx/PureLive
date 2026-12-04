import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/danmaku/connection_health.dart';
import 'package:pure_live/shared/danmaku/managed_connection.dart';

import '../../support.dart';

final class _Protocol implements DanmakuConnection, DanmakuStartupBudget {
  final controller = StreamController<DanmakuEvent>.broadcast(sync: true);
  Completer<void>? gate;
  Object? failure;
  bool ready = true;
  bool resourceOpen = false;
  int starts = 0;
  int closes = 0;
  @override
  DanmakuStatus status = DanmakuStatus.idle;
  @override
  Stream<DanmakuEvent> get events => controller.stream;
  @override
  bool get isConnected => status == DanmakuStatus.connected;
  @override
  Duration get heartbeatInterval => const Duration(seconds: 45);
  @override
  Duration get startupBudget => const Duration(seconds: 90);
  @override
  void heartbeat() {}
  void emit(DanmakuEvent event) {
    status = switch (event) {
      DanmakuReady() => DanmakuStatus.connected,
      DanmakuReconnecting() => DanmakuStatus.reconnecting,
      DanmakuClosed() => DanmakuStatus.closed,
      _ => status,
    };
    controller.add(event);
  }

  @override
  Future<void> connect(Object? args) async {
    starts++;
    status = DanmakuStatus.connecting;
    if (gate case final waiting?) await waiting.future;
    if (failure case final Exception error) throw error;
    if (failure case final Error error) throw error;
    resourceOpen = true;
    if (ready) emit(const DanmakuReady());
  }

  @override
  Future<void> close() async {
    closes++;
    resourceOpen = false;
    status = DanmakuStatus.idle;
  }
}

Future<void> _set(WidgetTester tester, SettingsStore settings, Map<Setting<Object>, Object> values) async {
  await tester.runAsync(() async {
    for (final entry in values.entries) {
      await settings.set(entry.key, entry.value);
    }
  });
  await tester.pump();
}

Future<void> _finish(WidgetTester tester, ManagedDanmakuConnection connection, Future<void> Function() close) async {
  var done = false;
  Object? failure;
  StackTrace? trace;
  await tester.runAsync(() async {
    unawaited(
      () async {
        await connection.close();
        await close();
      }().then(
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
  expect(done, isTrue, reason: 'Original connection/store cleanup must complete');
  if (failure case final error?) Error.throwWithStackTrace(error, trace!);
}

void main() {
  testWidgets('finite extra retries follow only terminal recoverable closure', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final all = <_Protocol>[];
    final hub = DanmakuConnectionHub();
    final connection = ManagedDanmakuConnection(
      platform: 'douyu',
      settings: services.store.settings,
      hub: hub,
      now: tester.binding.clock.now,
      factory: () {
        final protocol = _Protocol();
        all.add(protocol);
        return protocol;
      },
    );
    addTearDown(() async {
      await _finish(tester, connection, services.close);
    });
    await _set(tester, services.store.settings, {
      Settings.danmakuConnectionManaged: true,
      Settings.danmakuConnectionRetryEnabled: true,
      Settings.danmakuConnectionRetryCount: 2,
      Settings.danmakuConnectionRetrySeconds: 5,
    });
    await connection.connect('SYNTHETIC_ROOM');
    all.last.emit(const DanmakuReconnecting(DanmakuInterruption.disconnected));
    await tester.pump(const Duration(seconds: 10));
    expect(all, hasLength(1), reason: 'Native recovery already owns its socket');
    all.last.emit(const DanmakuClosed(DanmakuCloseReason.reconnectsExhausted));
    await tester.pump(const Duration(seconds: 5));
    expect(all, hasLength(2), reason: 'Opt-in terminal recovery should start one extra attempt');
    all.last.emit(const DanmakuClosed(DanmakuCloseReason.connectionFailed));
    await tester.pump(const Duration(seconds: 5));
    expect(all, hasLength(3));
    all.last.emit(const DanmakuClosed(DanmakuCloseReason.connectionFailed));
    await tester.pump(const Duration(seconds: 60));
    expect(all, hasLength(3), reason: 'The explicit extra attempt budget is finite');
  });

  testWidgets('default off passes native events and startup budget without extra work', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final all = <_Protocol>[];
    final hub = DanmakuConnectionHub();
    final connection = ManagedDanmakuConnection(
      platform: 'bilibili',
      settings: services.store.settings,
      hub: hub,
      now: tester.binding.clock.now,
      factory: () {
        final protocol = _Protocol();
        all.add(protocol);
        return protocol;
      },
    );
    final events = <DanmakuEvent>[];
    final subscription = connection.events.listen(events.add);
    addTearDown(() async {
      await subscription.cancel();
      await _finish(tester, connection, services.close);
    });
    expect(connection.startupBudget, const Duration(seconds: 90));
    expect(hub.value, isEmpty);
    await connection.connect('SYNTHETIC_ROOM');
    all.single.emit(const DanmakuReconnecting(DanmakuInterruption.disconnected));
    all.single.emit(const DanmakuReady());
    all.single.emit(const DanmakuClosed(DanmakuCloseReason.connectionFailed));
    await tester.pump(const Duration(seconds: 600));
    expect(all, hasLength(1));
    expect(events.whereType<DanmakuReconnecting>(), hasLength(1));
    expect(connection.health.value.nextAt, isNull);
    await connection.close();
    expect(hub.value, isEmpty);
    expect(
      connection.startupBudget,
      const Duration(seconds: 90),
      reason: 'A reusable closed wrapper must not downgrade its next bootstrap budget',
    );
    expect(connection.heartbeatInterval, const Duration(seconds: 45));
  });
  testWidgets('a pending A cannot delay B or forward late events or close B', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final all = <_Protocol>[];
    final gate = Completer<void>();
    final connection = ManagedDanmakuConnection(
      platform: 'douyu',
      settings: services.store.settings,
      hub: DanmakuConnectionHub(),
      now: tester.binding.clock.now,
      factory: () {
        final protocol = _Protocol();
        if (all.isEmpty) protocol.gate = gate;
        all.add(protocol);
        return protocol;
      },
    );
    final events = <DanmakuEvent>[];
    final subscription = connection.events.listen(events.add);
    addTearDown(() async {
      if (!gate.isCompleted) gate.complete();
      await subscription.cancel();
      await _finish(tester, connection, services.close);
    });
    final pendingA = connection.connect('A');
    var aDone = false;
    unawaited(pendingA.then((_) => aDone = true));
    await tester.pump();
    await connection.connect('B');
    expect(all, hasLength(2));
    await tester.pump();
    expect(aDone, isTrue, reason: 'Retirement completes the old wrapper wait and cancels its startup timer');
    expect(connection.status, DanmakuStatus.connected);
    expect(all.last.closes, 0);
    gate.complete();
    await pendingA;
    await tester.pump();
    expect(all.first.resourceOpen, isFalse, reason: 'Late native resource belongs to A and must be closed again');
    expect(all.first.closes, 2);
    all.first.emit(const DanmakuClosed(DanmakuCloseReason.credentialsUnavailable));
    expect(connection.status, DanmakuStatus.connected);
    expect(events.whereType<DanmakuClosed>(), isEmpty);
    expect(all.last.closes, 0);
  });

  testWidgets('close cancels a queued manual request and late startup cannot resurrect health', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final all = <_Protocol>[];
    final gate = Completer<void>();
    final hub = DanmakuConnectionHub();
    final connection = ManagedDanmakuConnection(
      platform: 'douyu',
      settings: services.store.settings,
      hub: hub,
      now: tester.binding.clock.now,
      factory: () {
        final protocol = _Protocol()..gate = gate;
        all.add(protocol);
        return protocol;
      },
    );
    addTearDown(() async {
      if (!gate.isCompleted) gate.complete();
      await _finish(tester, connection, services.close);
    });
    final pending = connection.connect('A');
    await tester.pump();
    await connection.reconnectNow();
    expect(connection.health.value.nextAction, DanmakuConnectionAction.manual);
    await connection.close();
    gate.complete();
    await pending;
    await tester.pump(const Duration(seconds: 120));
    expect(all, hasLength(1));
    expect(hub.value, isEmpty);
    expect(connection.status, DanmakuStatus.idle);
  });

  testWidgets('credentials stop every automatic plan and master off never closes native recovery', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final all = <_Protocol>[];
    final connection = ManagedDanmakuConnection(
      platform: 'bilibili',
      settings: services.store.settings,
      hub: DanmakuConnectionHub(),
      now: tester.binding.clock.now,
      factory: () {
        final protocol = _Protocol();
        all.add(protocol);
        return protocol;
      },
    );
    addTearDown(() => _finish(tester, connection, services.close));
    await _set(tester, services.store.settings, {
      Settings.danmakuConnectionManaged: true,
      Settings.danmakuConnectionRetryEnabled: true,
      Settings.danmakuConnectionPeriodicEnabled: true,
      Settings.danmakuConnectionPeriodicSeconds: 60,
      Settings.danmakuConnectionCountdownEnabled: true,
      Settings.danmakuConnectionCountdownSeconds: 10,
      Settings.danmakuConnectionDailyEnabled: true,
    });
    await connection.connect('A');
    all.last.emit(const DanmakuClosed(DanmakuCloseReason.credentialsUnavailable));
    await tester.pump(const Duration(days: 2));
    expect(all, hasLength(1));
    expect(connection.health.value.nextAt, isNull);
    await connection.connect('B');
    all.last.emit(const DanmakuReconnecting(DanmakuInterruption.disconnected));
    await _set(tester, services.store.settings, {Settings.danmakuConnectionManaged: false});
    await tester.pump(const Duration(seconds: 600));
    expect(all, hasLength(2));
    expect(all.last.closes, 0);
    expect(connection.status, DanmakuStatus.reconnecting);
  });

  testWidgets('countdown fires only once per external session and cancel skips only the next periodic occurrence', (
    tester,
  ) async {
    final services = (await tester.runAsync(testServices))!;
    final all = <_Protocol>[];
    final connection = ManagedDanmakuConnection(
      platform: 'douyu',
      settings: services.store.settings,
      hub: DanmakuConnectionHub(),
      now: tester.binding.clock.now,
      factory: () {
        final protocol = _Protocol();
        all.add(protocol);
        return protocol;
      },
    );
    addTearDown(() => _finish(tester, connection, services.close));
    await _set(tester, services.store.settings, {
      Settings.danmakuConnectionManaged: true,
      Settings.danmakuConnectionCountdownEnabled: true,
      Settings.danmakuConnectionCountdownSeconds: 10,
    });
    await connection.connect('A');
    await tester.pump(const Duration(seconds: 10));
    expect(all, hasLength(2));
    await tester.pump(const Duration(seconds: 100));
    expect(all, hasLength(2));
    await _set(tester, services.store.settings, {
      Settings.danmakuConnectionPeriodicEnabled: true,
      Settings.danmakuConnectionPeriodicSeconds: 60,
    });
    connection.cancelNext();
    await tester.pump(const Duration(seconds: 60));
    expect(all, hasLength(2));
    await tester.pump(const Duration(seconds: 60));
    expect(all, hasLength(3));
  });

  testWidgets('additional runs deduplicate only stable super-chat IDs and external rooms reset that window', (
    tester,
  ) async {
    final services = (await tester.runAsync(testServices))!;
    final all = <_Protocol>[];
    final connection = ManagedDanmakuConnection(
      platform: 'douyu',
      settings: services.store.settings,
      hub: DanmakuConnectionHub(),
      now: tester.binding.clock.now,
      factory: () {
        final protocol = _Protocol();
        all.add(protocol);
        return protocol;
      },
    );
    final received = <LiveMessage>[];
    final subscription = connection.events
        .where((e) => e is DanmakuReceived)
        .listen((e) => received.add((e as DanmakuReceived).message));
    addTearDown(() async {
      await subscription.cancel();
      await _finish(tester, connection, services.close);
    });
    LiveMessage sc(String id) => LiveMessage(
      type: LiveMessageType.superChat,
      userName: 'synthetic',
      message: 'same legitimate content',
      color: LiveMessageColor.white,
      data: LiveSuperChatMessage(
        messageId: id,
        userName: 'synthetic',
        face: '',
        message: 'same legitimate content',
        price: 1,
        startTime: DateTime(2026),
        endTime: DateTime(2026, 1, 2),
        backgroundColor: '',
        backgroundBottomColor: '',
      ),
    );
    await connection.connect('A');
    all.last.emit(DanmakuReceived(sc('server-1')));
    await connection.reconnectNow();
    all.last.emit(DanmakuReceived(sc('server-1')));
    all.last.emit(DanmakuReceived(sc('server-2')));
    expect(received, hasLength(2), reason: 'Same ID replays are suppressed; distinct purchases with equal text remain');
    await connection.connect('B');
    all.last.emit(DanmakuReceived(sc('server-1')));
    expect(received, hasLength(3));
  });
  testWidgets('manual success restores credential-paused periodic plans without repeating a consumed countdown', (
    tester,
  ) async {
    final services = (await tester.runAsync(testServices))!;
    final all = <_Protocol>[];
    final connection = ManagedDanmakuConnection(
      platform: 'bilibili',
      settings: services.store.settings,
      hub: DanmakuConnectionHub(),
      now: tester.binding.clock.now,
      factory: () {
        final protocol = _Protocol();
        all.add(protocol);
        return protocol;
      },
    );
    addTearDown(() => _finish(tester, connection, services.close));
    await _set(tester, services.store.settings, {
      Settings.danmakuConnectionManaged: true,
      Settings.danmakuConnectionPeriodicEnabled: true,
      Settings.danmakuConnectionPeriodicSeconds: 60,
      Settings.danmakuConnectionCountdownEnabled: true,
      Settings.danmakuConnectionCountdownSeconds: 10,
      Settings.danmakuConnectionDailyEnabled: true,
    });
    await connection.connect('A');
    await tester.pump(const Duration(seconds: 10));
    expect(all, hasLength(2));
    all.last.emit(const DanmakuClosed(DanmakuCloseReason.credentialsUnavailable));
    await tester.pump(const Duration(seconds: 120));
    expect(all, hasLength(2));
    await connection.reconnectNow();
    expect(all, hasLength(3));
    expect(connection.health.value.nextAction, DanmakuConnectionAction.periodic);
    await tester.pump(const Duration(seconds: 10));
    expect(all, hasLength(3), reason: 'The already consumed countdown is not armed again');
    await tester.pump(const Duration(seconds: 50));
    expect(all, hasLength(4));
  });

  testWidgets('daily uses local calendar and skips a missed deadline before postponing a busy startup', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final all = <_Protocol>[];
    var now = DateTime(2026, 12, 4, 11, 59, 59);
    final connection = ManagedDanmakuConnection(
      platform: 'douyu',
      settings: services.store.settings,
      hub: DanmakuConnectionHub(),
      now: () => now,
      factory: () {
        final protocol = _Protocol();
        all.add(protocol);
        return protocol;
      },
    );
    addTearDown(() => _finish(tester, connection, services.close));
    await _set(tester, services.store.settings, {
      Settings.danmakuConnectionManaged: true,
      Settings.danmakuConnectionDailyEnabled: true,
      Settings.danmakuConnectionDailyMinute: 720,
    });
    await connection.connect('A');
    now = DateTime(2026, 12, 4, 12);
    await tester.pump(const Duration(seconds: 1));
    expect(all, hasLength(2));
    expect(connection.health.value.nextAt, DateTime(2026, 12, 5, 12));
    now = DateTime(2026, 12, 5, 11, 59, 59);
    await connection.connect('B');
    all.last.emit(const DanmakuReconnecting(DanmakuInterruption.disconnected));
    now = DateTime(2026, 12, 5, 13);
    await tester.pump(const Duration(seconds: 1));
    expect(all, hasLength(3), reason: 'Sleep/clock jumps do not replay a missed daily action');
    expect(connection.health.value.nextAt, DateTime(2026, 12, 6, 12));
    all.last.emit(const DanmakuReady());
    await tester.pump(const Duration(seconds: 1));
    expect(all, hasLength(3));
  });

  testWidgets('hung A is bounded while B starts immediately and late throw cannot alter B', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final all = <_Protocol>[];
    final gate = Completer<void>();
    final connection = ManagedDanmakuConnection(
      platform: 'douyu',
      settings: services.store.settings,
      hub: DanmakuConnectionHub(),
      now: tester.binding.clock.now,
      factory: () {
        final protocol = _Protocol();
        if (all.isEmpty) protocol.gate = gate;
        all.add(protocol);
        return protocol;
      },
    );
    addTearDown(() async {
      if (!gate.isCompleted) gate.complete();
      await _finish(tester, connection, services.close);
    });
    final pending = connection.connect('A');
    await tester.pump();
    await connection.connect('B');
    expect(all.last.isConnected, isTrue);
    await tester.pump(const Duration(seconds: 91));
    await pending;
    expect(all.last.closes, 0);
    expect(connection.status, DanmakuStatus.connected);
    gate.completeError(StateError('SYNTHETIC_LATE_FAILURE'));
    await tester.pump();
    expect(connection.status, DanmakuStatus.connected);
    expect(all.last.closes, 0);
  });

  test('factory decoration is optional and unsupported platforms never acquire a wrapper', () {
    var built = 0;
    var decorated = 0;
    final raw = DanmakuRegistry({
      'douyu': () {
        built++;
        return _Protocol();
      },
    });
    expect(raw.connectionFor(' DOUYU '), isA<_Protocol>());
    expect(built, 1);
    final managed = DanmakuRegistry(
      {'douyu': _Protocol.new},
      decorate: (id, factory) {
        expect(id, 'douyu');
        decorated++;
        return factory();
      },
    );
    expect(managed.connectionFor('unknown'), isA<EmptyDanmakuConnection>());
    expect(decorated, 0);
    expect(managed.connectionFor('douyu'), isA<_Protocol>());
    expect(decorated, 1);
  });
  for (final refusal in [
    const NeedsLogin('douyu', 'SYNTHETIC_REFUSAL'),
    const RiskControl('douyu', detail: 'SYNTHETIC_REFUSAL'),
  ]) {
    testWidgets('explicit ${refusal.runtimeType} refuses every automatic action', (tester) async {
      final services = (await tester.runAsync(testServices))!;
      final all = <_Protocol>[];
      final connection = ManagedDanmakuConnection(
        platform: 'douyu',
        settings: services.store.settings,
        hub: DanmakuConnectionHub(),
        now: tester.binding.clock.now,
        factory: () {
          final protocol = _Protocol()..failure = refusal;
          all.add(protocol);
          return protocol;
        },
      );
      addTearDown(() => _finish(tester, connection, services.close));
      await _set(tester, services.store.settings, {
        Settings.danmakuConnectionManaged: true,
        Settings.danmakuConnectionRetryEnabled: true,
        Settings.danmakuConnectionPeriodicEnabled: true,
        Settings.danmakuConnectionPeriodicSeconds: 60,
        Settings.danmakuConnectionCountdownEnabled: true,
        Settings.danmakuConnectionCountdownSeconds: 10,
      });
      await connection.connect('A');
      expect(connection.health.value.credentialsUnavailable, isTrue);
      await tester.pump(const Duration(seconds: 600));
      expect(all, hasLength(1));
      expect(connection.health.value.nextAt, isNull);
    });
  }
  testWidgets('closing the store retires active plans and native owner before another action', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final all = <_Protocol>[];
    final hub = DanmakuConnectionHub();
    final connection = ManagedDanmakuConnection(
      platform: 'douyu',
      settings: services.store.settings,
      hub: hub,
      now: tester.binding.clock.now,
      factory: () {
        final protocol = _Protocol();
        all.add(protocol);
        return protocol;
      },
    );
    addTearDown(() => _finish(tester, connection, services.close));
    await _set(tester, services.store.settings, {
      Settings.danmakuConnectionManaged: true,
      Settings.danmakuConnectionPeriodicEnabled: true,
      Settings.danmakuConnectionPeriodicSeconds: 60,
    });
    await connection.connect('A');
    var done = false;
    Object? error;
    await tester.runAsync(() async {
      unawaited(
        services.store.close().then(
          (_) => done = true,
          onError: (Object failure) {
            error = failure;
            done = true;
          },
        ),
      );
    });
    for (var i = 0; i < 10 && !done; i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    }
    expect(done, isTrue);
    expect(error, isNull);
    expect(hub.value, isEmpty);
    expect(connection.health.value.nextAt, isNull);
    expect(all.single.closes, greaterThan(0));
    await tester.pump(const Duration(seconds: 600));
    expect(all, hasLength(1));
  });
  testWidgets('1000 messages preserve events and deadlines without timer churn or health rebuilds', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final all = <_Protocol>[];
    final connection = ManagedDanmakuConnection(
      platform: 'douyu',
      settings: services.store.settings,
      hub: DanmakuConnectionHub(),
      now: tester.binding.clock.now,
      factory: () {
        final protocol = _Protocol();
        all.add(protocol);
        return protocol;
      },
    );
    var received = 0;
    var notifications = 0;
    var timers = 0;
    final events = connection.events.where((e) => e is DanmakuReceived).listen((_) => received++);
    void changed() => notifications++;
    connection.health.addListener(changed);
    addTearDown(() async {
      connection.health.removeListener(changed);
      await events.cancel();
      await _finish(tester, connection, services.close);
    });
    await _set(tester, services.store.settings, {
      Settings.danmakuConnectionManaged: true,
      Settings.danmakuConnectionPeriodicEnabled: true,
      Settings.danmakuConnectionPeriodicSeconds: 60,
    });
    await runZoned(
      () => connection.connect('A'),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          timers++;
          return parent.createTimer(zone, duration, callback);
        },
      ),
    );
    final next = connection.health.value.nextAt;
    notifications = 0;
    timers = 0;
    for (var i = 0; i < 1000; i++) {
      all.single.emit(
        DanmakuReceived(
          LiveMessage(
            type: LiveMessageType.chat,
            userName: 'synthetic',
            message: 'local fixture $i',
            color: LiveMessageColor.white,
          ),
        ),
      );
    }
    expect(received, 1000);
    expect(all, hasLength(1));
    expect(connection.health.value.nextAt, next);
    expect(timers, 0, reason: 'Messages never alter a reconnect deadline');
    expect(notifications, lessThanOrEqualTo(1), reason: 'Last-message health is published at most once per second');
    await _set(tester, services.store.settings, {Settings.danmakuConnectionManaged: false});
    notifications = 0;
    timers = 0;
    for (var i = 0; i < 1000; i++) {
      all.single.emit(
        DanmakuReceived(
          LiveMessage(
            type: LiveMessageType.chat,
            userName: 'synthetic',
            message: 'local fixture $i',
            color: LiveMessageColor.white,
          ),
        ),
      );
    }
    expect(received, 2000);
    expect(timers, 0);
    expect(notifications, lessThanOrEqualTo(1));
    expect(connection.health.value.nextAt, isNull);
  });
  testWidgets('failed manual recovery cannot be bypassed by changing automatic plan settings', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final protocols = <_Protocol>[];
    final connection = ManagedDanmakuConnection(
      platform: 'douyu',
      settings: services.store.settings,
      hub: DanmakuConnectionHub(),
      now: tester.binding.clock.now,
      factory: () {
        final protocol = _Protocol()
          ..failure = protocols.isEmpty
              ? const NeedsLogin('douyu', 'SYNTHETIC')
              : protocols.length == 1
              ? const NetworkFailure('douyu', 'SYNTHETIC')
              : null;
        protocols.add(protocol);
        return protocol;
      },
    );
    addTearDown(() => _finish(tester, connection, services.close));
    await _set(tester, services.store.settings, {
      Settings.danmakuConnectionManaged: true,
      Settings.danmakuConnectionRetryEnabled: true,
    });
    await connection.connect('A');
    await connection.reconnectNow();
    expect(protocols, hasLength(2));
    await _set(tester, services.store.settings, {
      Settings.danmakuConnectionPeriodicEnabled: true,
      Settings.danmakuConnectionPeriodicSeconds: 60,
      Settings.danmakuConnectionCountdownEnabled: true,
      Settings.danmakuConnectionCountdownSeconds: 10,
      Settings.danmakuConnectionDailyEnabled: true,
    });
    expect(
      connection.health.value.nextAt,
      isNull,
      reason: 'Only a successful manual Ready may release credential-paused plans',
    );
    await tester.pump(const Duration(seconds: 600));
    expect(protocols, hasLength(2));
    await connection.reconnectNow();
    expect(protocols, hasLength(3));
    expect(connection.health.value.nextAt, isNotNull);
  });
}
