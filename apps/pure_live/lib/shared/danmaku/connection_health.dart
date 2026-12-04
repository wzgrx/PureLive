import 'package:flutter/foundation.dart';
import 'package:live_danmaku/live_danmaku.dart';

/// The app-owned plan, without protocol details or room credentials.
enum DanmakuConnectionAction {
  /// An additional attempt after terminal native recovery.
  retry,

  /// A user-enabled periodic refresh.
  periodic,

  /// One action in this external connection session.
  countdown,

  /// One local-calendar time each day.
  daily,

  /// An explicit user request waiting for current startup.
  manual,
}

/// Safe in-memory connection telemetry. Silence is not classified as failure.
@immutable
final class DanmakuConnectionHealth {
  /// Creates one immutable observation.
  const new({
    required this.id,
    required this.platform,
    required this.status,
    required this.managed,
    this.lastMessageAt,
    this.nextAt,
    this.nextAction,
    this.retries = 0,
    this.recoveryPending = false,
    this.credentialsUnavailable = false,
  });

  /// App-local ordinal; not a room/account identifier.
  final int id;

  /// Registered platform namespace only.
  final String platform;

  /// Current actual protocol state.
  final DanmakuStatus status;

  /// Whether additional automatic plans are enabled.
  final bool managed;

  /// Time of the last decoded message, never its contents.
  final DateTime? lastMessageAt;

  /// Next app-owned plan, if any.
  final DateTime? nextAt;

  /// Its reason.
  final DanmakuConnectionAction? nextAction;

  /// Additional failure attempts in this external connection session.
  final int retries;

  /// An actual finite extra retry is currently scheduled for this active
  /// terminal connection. Other periodic/daily actions do not imply recovery.
  final bool recoveryPending;

  /// Automatic actions stop for unavailable credentials.
  final bool credentialsUnavailable;
}

/// Narrow controls shown for one current app-owned connection.
abstract interface class DanmakuConnectionControl {
  /// Changes only when health data changes.
  ValueListenable<DanmakuConnectionHealth> get health;

  /// An explicit user request; never starts a retired connection.
  Future<void> reconnectNow();

  /// Cancels the next app-owned action without closing the protocol.
  void cancelNext();
}

/// App-instance list of currently owned connections, without room arguments.
final class DanmakuConnectionHub extends ValueNotifier<List<DanmakuConnectionControl>> {
  /// Creates an empty local hub.
  new() : super(const []);
  int _ordinal = 0;

  /// Assigns a harmless display ordinal.
  int allocateId() => ++_ordinal;

  /// Adds an active owner once.
  void activate(DanmakuConnectionControl connection) {
    if (!value.contains(connection)) value = List.unmodifiable([...value, connection]);
  }

  /// Removes it synchronously on retirement.
  void retire(DanmakuConnectionControl connection) {
    if (value.contains(connection)) value = List.unmodifiable(value.where((c) => !identical(c, connection)));
  }
}

final _hubs = Expando<DanmakuConnectionHub>();

/// Associates only the production registry with its app-local health hub.
void attachDanmakuConnectionHub(DanmakuRegistry registry, DanmakuConnectionHub hub) => _hubs[registry] = hub;

/// Test/default registries have no app-owned connection management.
DanmakuConnectionHub? danmakuConnectionHubOf(DanmakuRegistry registry) => _hubs[registry];
