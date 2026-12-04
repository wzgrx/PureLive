import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/danmaku/connection_health.dart';

final class _Run {
  new(this.connection);
  final DanmakuConnection connection;
  StreamSubscription<DanmakuEvent>? subscription;
  void cancelEvents() {
    unawaited(subscription?.cancel().catchError((Object _) {}));
    subscription = null;
  }

  final ended = Completer<void>();
  Timer? startupTimer;
  bool starting = true;
  bool retired = false;
  bool lateCleaned = false;
  Future<void>? retirement;
}

/// Opt-in plans around isolated protocol runs. The default preserves native
/// recovery; silence is telemetry only and never triggers reconnection.
final class ManagedDanmakuConnection implements DanmakuConnection, DanmakuStartupBudget, DanmakuConnectionControl {
  /// Creates an idle wrapper. The original factory is constructed once for its
  /// startup capability, then used as the first run without opening a socket.
  new({
    required this.platform,
    required this.factory,
    required this.settings,
    required this.hub,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _seed = factory();
    _declaredBudget = _budget(_seed);
    _declaredHeartbeat = _seed!.heartbeatInterval;
    _health = ValueNotifier(_snapshot());
  }

  /// Registered namespace, never a private room/account label.
  final String platform;

  /// A new protocol object per attempt prevents old native work touching B.
  final DanmakuConnectionFactory factory;

  /// Changes are observed only while this owner is active.
  final SettingsStore settings;

  /// App-instance telemetry, without connection arguments.
  final DanmakuConnectionHub hub;
  final DateTime Function() _now;
  DanmakuConnection? _seed;
  late Duration _declaredBudget;
  late Duration _declaredHeartbeat;
  late final ValueNotifier<DanmakuConnectionHealth> _health;
  final _events = StreamController<DanmakuEvent>.broadcast(sync: true);
  final _plans = <DanmakuConnectionAction, DateTime>{};
  final _seenSuperChats = <String, DateTime>{};
  Timer? _timer;
  int _epoch = 0;
  int? _id;
  bool _active = false;
  Object? _args;
  _Run? _run;
  StreamSubscription<Setting<Object>>? _settings;
  DanmakuStatus _status = DanmakuStatus.idle;
  DateTime? _lastMessage;
  DateTime? _lastHealthMessageAt;
  int _retries = 0;
  int _additionalRuns = 0;
  bool _credentials = false;
  bool _plansPausedForCredentials = false;
  bool _countdownConsumed = false;
  String? _dailyConsumed;

  /// Keys affecting this connection policy, independent of appearance changes.
  static const policyKeys = <Setting<Object>>{
    Settings.danmakuConnectionManaged,
    Settings.danmakuConnectionRetryEnabled,
    Settings.danmakuConnectionRetryCount,
    Settings.danmakuConnectionRetrySeconds,
    Settings.danmakuConnectionPeriodicEnabled,
    Settings.danmakuConnectionPeriodicSeconds,
    Settings.danmakuConnectionCountdownEnabled,
    Settings.danmakuConnectionCountdownSeconds,
    Settings.danmakuConnectionDailyEnabled,
    Settings.danmakuConnectionDailyMinute,
  };
  bool get _enabled => settings.get(Settings.danmakuConnectionManaged);
  @override
  ValueListenable<DanmakuConnectionHealth> get health => _health;
  @override
  Stream<DanmakuEvent> get events => _events.stream;
  @override
  DanmakuStatus get status => _status;
  @override
  bool get isConnected => status == DanmakuStatus.connected;
  @override
  Duration get heartbeatInterval => _declaredHeartbeat;
  @override
  Duration get startupBudget => _declaredBudget;
  Duration _budget(DanmakuConnection? connection) => switch (connection) {
    final DanmakuStartupBudget budget => budget.startupBudget,
    _ => const Duration(seconds: 30),
  };
  MapEntry<DanmakuConnectionAction, DateTime>? get _next {
    if (_plans.isEmpty) return null;
    return _plans.entries.reduce((a, b) => a.value.isBefore(b.value) ? a : b);
  }

  DanmakuConnectionHealth _snapshot() => DanmakuConnectionHealth(
    id: _id ?? 0,
    platform: platform,
    status: _status,
    managed: _enabled,
    lastMessageAt: _lastMessage,
    nextAt: _next?.value,
    nextAction: _next?.key,
    retries: _retries,
    recoveryPending:
        _active &&
        _status == DanmakuStatus.closed &&
        _enabled &&
        !_credentials &&
        !_plansPausedForCredentials &&
        _plans.containsKey(DanmakuConnectionAction.retry),
    credentialsUnavailable: _credentials || _plansPausedForCredentials,
  );
  void _publish() => _health.value = _snapshot();
  bool _current(int epoch, _Run run) => _active && epoch == _epoch && identical(run, _run) && !run.retired;

  @override
  Future<void> connect(Object? args) async {
    final epoch = ++_epoch;
    _cancelTimer();
    _plans.clear();
    final previous = _run;
    _run = null;
    if (previous != null) unawaited(_retire(previous));
    _active = true;
    _id ??= hub.allocateId();
    _args = args;
    _lastMessage = null;
    _lastHealthMessageAt = null;
    _credentials = false;
    _plansPausedForCredentials = false;
    _retries = 0;
    _additionalRuns = 0;
    _countdownConsumed = false;
    _dailyConsumed = null;
    _seenSuperChats.clear();
    hub.activate(this);
    _settings ??= settings.changes
        .where(policyKeys.contains)
        .listen(
          _policyChanged,
          onDone: () {
            unawaited(close());
          },
        );
    _policyChanged(null);
    await _start(epoch);
  }

  Future<void> _retire(_Run run) => run.retirement ??= () async {
    // Capture this run before any await. A later connect never reuses it.
    run
      ..retired = true
      ..cancelEvents();
    run.startupTimer?.cancel();
    run.startupTimer = null;
    if (!run.ended.isCompleted) run.ended.complete();
    try {
      // A broken platform cleanup must not block a distinct new owner forever.
      await Future<void>.sync(run.connection.close).timeout(_budget(run.connection));
    } on Object {
      // No raw exception/arguments are retained or surfaced in telemetry.
    }
  }();

  Future<void> _start(int epoch) async {
    if (!_active || epoch != _epoch) return;
    final previous = _run;
    _run = null;
    if (previous != null) unawaited(_retire(previous));
    final inner = _seed ?? factory();
    _seed = null;
    _declaredBudget = _budget(inner);
    _declaredHeartbeat = inner.heartbeatInterval;
    final run = _Run(inner);
    _run = run;
    _status = DanmakuStatus.connecting;
    _publish();
    run.subscription = inner.events.listen((event) {
      if (!_current(epoch, run)) return;
      switch (event) {
        case DanmakuReady():
          _status = DanmakuStatus.connected;
          _credentials = false;
          _plans.remove(DanmakuConnectionAction.retry);
          if (_plansPausedForCredentials) {
            _plansPausedForCredentials = false;
            _policyChanged(null);
          }
        case DanmakuReceived(:final message):
          final at = _now();
          _lastMessage = at;
          final forward = _acceptSuperChat(message);
          final published = _lastHealthMessageAt;
          if (published == null || at.isBefore(published) || at.difference(published) >= const Duration(seconds: 1)) {
            _lastHealthMessageAt = at;
            _publish();
          }
          if (forward && _current(epoch, run)) _events.add(event);
          return;
        case DanmakuReconnecting():
          _status = DanmakuStatus.reconnecting;
          _plans.remove(DanmakuConnectionAction.retry);
        case DanmakuClosed(:final reason):
          _status = DanmakuStatus.closed;
          _credentials = reason == DanmakuCloseReason.credentialsUnavailable;
          if (_credentials) {
            _plansPausedForCredentials = true;
            _plans.clear();
          } else {
            _planRetry();
          }
      }
      _arm();
      _publish();
      if (_current(epoch, run)) _events.add(event);
    });
    try {
      final opening = Future<void>.sync(() => inner.connect(_args));
      // Native work can outlive close/timeout. Its actual completion cleans
      // only its retired object again, never the replacement connection.
      unawaited(opening.then((_) => _cleanLate(run), onError: (Object _, StackTrace _) => _cleanLate(run)));
      final deadline = Completer<void>();
      run.startupTimer = Timer(_budget(inner), () => deadline.completeError(TimeoutException('Chat startup budget')));
      try {
        await Future.any<void>([opening, run.ended.future, deadline.future]);
      } finally {
        run.startupTimer?.cancel();
        run.startupTimer = null;
      }
    } on Object catch (error) {
      if (!_current(epoch, run)) return;
      if (error is ArgumentError || error is FormatException) {
        _status = DanmakuStatus.closed;
        _plans.clear();
        _arm();
        _publish();
        rethrow;
      }
      _status = DanmakuStatus.closed;
      _credentials =
          error is NeedsLogin ||
          error is RiskControl ||
          (error is DanmakuStartFailure && error.reason == DanmakuCloseReason.credentialsUnavailable);
      if (_credentials) {
        _plansPausedForCredentials = true;
        _plans.clear();
      } else {
        _planRetry();
      }
      final reason = _credentials ? DanmakuCloseReason.credentialsUnavailable : DanmakuCloseReason.connectionFailed;
      unawaited(_retire(run));
      _arm();
      _publish();
      // Health observers must see this exact owner's retry plan before the
      // close event. They may synchronously stop or replace this owner.
      // Retirement has already fenced native callbacks, so _current would
      // incorrectly reject this legitimate logical close notification.
      if (_active && epoch == _epoch && identical(run, _run)) {
        _events.add(DanmakuClosed(reason));
      }
    } finally {
      run.starting = false;
      if (_current(epoch, run)) {
        _arm();
        _publish();
      }
    }
  }

  Future<void> _cleanLate(_Run run) async {
    if (!run.retired || run.lateCleaned) return;
    run.lateCleaned = true;
    try {
      await Future<void>.sync(run.connection.close).timeout(_budget(run.connection));
    } on Object {
      // A late failure cannot escape to a new owner or expose protocol data.
    }
  }

  bool _acceptSuperChat(LiveMessage message) {
    if (message.type != LiveMessageType.superChat) return true;
    final id = switch (message.data) {
      final LiveSuperChatMessage sc when sc.messageId.isNotEmpty => sc.messageId,
      _ => message.messageId,
    };
    if (id.isEmpty || id.length > 512) return true;
    final now = _now();
    _seenSuperChats.removeWhere((_, at) => now.difference(at) >= const Duration(minutes: 10));
    final duplicate = _seenSuperChats.containsKey(id);
    _seenSuperChats.remove(id);
    _seenSuperChats[id] = now;
    while (_seenSuperChats.length > 512) {
      _seenSuperChats.remove(_seenSuperChats.keys.first);
    }
    // The default does not add deduplication to the original protocol. Only
    // extra runs share this small server-ID window; never compare chat text.
    return _additionalRuns == 0 || !duplicate;
  }

  void _planRetry() {
    if (!_active ||
        !_enabled ||
        _credentials ||
        _plansPausedForCredentials ||
        !settings.get(Settings.danmakuConnectionRetryEnabled) ||
        _retries >= settings.get(Settings.danmakuConnectionRetryCount)) {
      return;
    }
    _plans.putIfAbsent(
      DanmakuConnectionAction.retry,
      () => _now().add(Duration(seconds: settings.get(Settings.danmakuConnectionRetrySeconds))),
    );
  }

  DateTime _nextDaily(DateTime now) {
    final minute = settings.get(Settings.danmakuConnectionDailyMinute);
    var date = DateTime(now.year, now.month, now.day, minute ~/ 60, minute % 60);
    if (!date.isAfter(now) || _dailyConsumed == _day(date)) {
      date = DateTime(now.year, now.month, now.day + 1, minute ~/ 60, minute % 60);
    }
    return date;
  }

  String _day(DateTime at) => '${at.year}-${at.month}-${at.day}';
  void _policyChanged(Setting<Object>? changed) {
    if (!_active) return;
    if (!_enabled) {
      _plans.clear();
    } else if (_credentials || _plansPausedForCredentials) {
      _plans.removeWhere((action, _) => action != DanmakuConnectionAction.manual);
    } else {
      final now = _now();
      void plan(DanmakuConnectionAction action, bool enabled, DateTime Function() at, Set<Setting<Object>> keys) {
        if (!enabled) {
          _plans.remove(action);
          return;
        }
        if (changed == null || keys.contains(changed) || changed == Settings.danmakuConnectionManaged) {
          _plans[action] = at();
        }
      }

      plan(
        DanmakuConnectionAction.periodic,
        settings.get(Settings.danmakuConnectionPeriodicEnabled),
        () => now.add(Duration(seconds: settings.get(Settings.danmakuConnectionPeriodicSeconds))),
        {Settings.danmakuConnectionPeriodicEnabled, Settings.danmakuConnectionPeriodicSeconds},
      );
      plan(
        DanmakuConnectionAction.countdown,
        !_countdownConsumed && settings.get(Settings.danmakuConnectionCountdownEnabled),
        () => now.add(Duration(seconds: settings.get(Settings.danmakuConnectionCountdownSeconds))),
        {Settings.danmakuConnectionCountdownEnabled, Settings.danmakuConnectionCountdownSeconds},
      );
      plan(DanmakuConnectionAction.daily, settings.get(Settings.danmakuConnectionDailyEnabled), () => _nextDaily(now), {
        Settings.danmakuConnectionDailyEnabled,
        Settings.danmakuConnectionDailyMinute,
      });
      if (!settings.get(Settings.danmakuConnectionRetryEnabled) ||
          _retries >= settings.get(Settings.danmakuConnectionRetryCount)) {
        _plans.remove(DanmakuConnectionAction.retry);
      } else if (_status == DanmakuStatus.closed) {
        if (changed == Settings.danmakuConnectionRetrySeconds) _plans.remove(DanmakuConnectionAction.retry);
        _planRetry();
      }
    }
    _arm();
    _publish();
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _arm() {
    _cancelTimer();
    final next = _next;
    if (!_active || next == null) return;
    final wait = next.value.difference(_now());
    final epoch = _epoch;
    _timer = Timer(wait < const Duration(seconds: 1) ? const Duration(seconds: 1) : wait, () => _due(epoch));
  }

  void _due(int epoch) {
    if (!_active || epoch != _epoch) return;
    final next = _next;
    if (next == null) return;
    final action = next.key;
    if (action != DanmakuConnectionAction.manual && (!_enabled || _credentials || _plansPausedForCredentials)) {
      _plans.remove(action);
      _arm();
      _publish();
      return;
    }
    final now = _now();
    if (next.value.isAfter(now)) {
      _arm();
      return;
    }
    // Check the original calendar deadline before postponing a busy native
    // startup. Otherwise repeatedly moving it by one second could revive a
    // daily action missed while the app was suspended.
    if (action == DanmakuConnectionAction.daily && now.difference(next.value) > const Duration(minutes: 1)) {
      _plans[action] = _nextDaily(now);
      _arm();
      _publish();
      return;
    }
    if (_run?.starting == true || _status == DanmakuStatus.reconnecting || _status == DanmakuStatus.connecting) {
      _plans[action] = now.add(const Duration(seconds: 1));
      _arm();
      _publish();
      return;
    }
    _plans.remove(action);
    switch (action) {
      case DanmakuConnectionAction.retry:
        if (_retries >= settings.get(Settings.danmakuConnectionRetryCount)) {
          _arm();
          _publish();
          return;
        }
        _retries++;
      case DanmakuConnectionAction.periodic:
        _plans[action] = now.add(Duration(seconds: settings.get(Settings.danmakuConnectionPeriodicSeconds)));
      case DanmakuConnectionAction.countdown:
        _countdownConsumed = true;
      case DanmakuConnectionAction.daily:
        _dailyConsumed = _day(now);
        _plans[action] = _nextDaily(now);
        if (now.difference(next.value) > const Duration(minutes: 1)) {
          _arm();
          _publish();
          return;
        }
      case DanmakuConnectionAction.manual:
        _credentials = false;
    }
    _additionalRuns++;
    unawaited(_start(epoch).catchError((Object _) {}));
    _arm();
    _publish();
  }

  @override
  void heartbeat() => _run?.connection.heartbeat();
  @override
  Future<void> reconnectNow() async {
    if (!_active) return;
    // A manual request replaces its plan, but waits for native initial/recovery
    // work rather than creating parallel requests within the same logical run.
    if (_run?.starting == true || _status == DanmakuStatus.connecting || _status == DanmakuStatus.reconnecting) {
      _plans[DanmakuConnectionAction.manual] = _now().add(const Duration(seconds: 1));
      _arm();
      _publish();
      return;
    }
    _credentials = false;
    _plans.remove(DanmakuConnectionAction.retry);
    _additionalRuns++;
    await _start(_epoch);
  }

  @override
  void cancelNext() {
    final next = _next;
    if (next == null) return;
    _plans.remove(next.key);
    switch (next.key) {
      case DanmakuConnectionAction.countdown:
        _countdownConsumed = true;
      case DanmakuConnectionAction.periodic:
        _plans[next.key] = next.value.add(Duration(seconds: settings.get(Settings.danmakuConnectionPeriodicSeconds)));
      case DanmakuConnectionAction.daily:
        final at = next.value;
        _plans[next.key] = DateTime(at.year, at.month, at.day + 1, at.hour, at.minute);
      case DanmakuConnectionAction.retry || DanmakuConnectionAction.manual:
        break;
    }
    _arm();
    _publish();
  }

  @override
  Future<void> close() async {
    // Invalidate and capture every old resource before the first await. A
    // connect(B) during close(A) owns distinct settings/events/native objects.
    _active = false;
    _epoch++;
    _cancelTimer();
    _plans.clear();
    _seenSuperChats.clear();
    _args = null;
    _status = DanmakuStatus.idle;
    final previous = _run;
    _run = null;
    final unused = _seed;
    _seed = null;
    if (unused != null) unawaited(_retire(_Run(unused)));
    unawaited(_settings?.cancel().catchError((Object _) {}));
    _settings = null;
    hub.retire(this);
    _publish();
    if (previous != null) await _retire(previous);
  }
}
