import 'dart:async';
import 'dart:math';

import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/app/app_log.dart';

/// Local playback ownership, never the broadcaster's actual uptime.
/// Retained floating/full-screen/background presentations share this observer.
final class WatchJournalRecorder {
  /// Failed opens do not create start observations. [mayStart] fences owners
  /// that were replaced or interrupted while an old callback was pending.
  new({required this.store, required this.session, required this.room, DateTime Function()? now, this.mayStart})
    : _now = now ?? DateTime.now {
    _states = session.states.listen(_changed);
    _settings = store.settings.changes.listen((setting) {
      if (setting == Settings.watchJournalEnabled ||
          setting == Settings.watchJournalStarts ||
          setting == Settings.watchJournalStops) {
        if (!store.watchJournal.enabled) {
          _observed = null;
          _token = null;
        } else {
          _changed(session.state);
        }
      }
    });
    _changed(session.state);
  }

  /// Shared local database; its close drains queued observations.
  final LiveStore store;

  /// Stable playback owner rather than a transient texture or source line.
  final PlaybackSession session;

  /// Resolved room, sampled only when playback actually starts.
  final LiveRoom? Function() room;

  /// Whether this observer still belongs to the selected playback owner.
  final bool Function()? mayStart;
  final DateTime Function() _now;
  late final StreamSubscription<PlaybackState> _states;
  late final StreamSubscription<Setting<Object>> _settings;
  LiveRoom? _observed;
  String? _token;
  bool _closed = false;
  static final _random = Random.secure();
  static int _sequence = 0;

  /// Reconciles a controller that became ready after its player notification.
  /// It still requires the session's actual playing state.
  void observeCurrent() => _changed(session.state);

  void _changed(PlaybackState state) {
    if (_closed) return;
    if (state.status == PlaybackStatus.completed) {
      end(WatchStopReason.completed);
      return;
    }
    // This is the session's published exhausted/unplayable state. Raw engine
    // errors under automatic recovery remain opening/buffering instead.
    if (state.status == PlaybackStatus.error) {
      end(WatchStopReason.failed);
      return;
    }
    // Internal quality/line/retry stops, buffering and pause keep ownership.
    if (state.status != PlaybackStatus.playing || !store.watchJournal.enabled || mayStart?.call() == false) return;
    if (!store.settings.get(Settings.watchJournalStarts) && !store.settings.get(Settings.watchJournalStops)) return;
    final target = room();
    if (target == null || !isStorableRoom(target)) return;
    if (_observed?.identityKey == target.identityKey) return;
    end(WatchStopReason.closed);
    final at = _now();
    final token = '${at.microsecondsSinceEpoch}-${_sequence++}-${_random.nextInt(1 << 32)}';
    _observed = target;
    _token = token;
    _write(() => store.watchJournal.record(room: target, at: at, kind: WatchJournalKind.started, session: token));
  }

  /// Stops the current observation once; never invents an unsuccessful start
  /// or backfills an end after an unexpected process death.
  void end(WatchStopReason reason) {
    final target = _observed;
    final token = _token;
    _observed = null;
    _token = null;
    if (target == null || token == null) return;
    _write(
      () => store.watchJournal.record(
        room: target,
        at: _now(),
        kind: WatchJournalKind.stopped,
        session: token,
        reason: reason,
      ),
    );
  }

  /// Captures the observation being retired. A late native stop barrier must
  /// not end a newer observation on the same retained session/controller.
  void Function() captureEnd(WatchStopReason reason) {
    final expected = _token;
    return () {
      if (_token == expected) end(reason);
    };
  }

  void _write(Future<void> Function() task) {
    try {
      unawaited(task().catchError(_writeFailed));
    } on Object catch (error) {
      _writeFailed(error);
    }
  }

  void _writeFailed(Object error) {
    // Exception messages/SQL/native arguments may contain local identifiers.
    AppLog.instance.warning('local-watch', 'write-failed type=${error.runtimeType}');
  }

  /// Retires callbacks before unsubscribe awaits; repeated closes are inert.
  void close() {
    if (_closed) return;
    _closed = true;
    end(WatchStopReason.closed);
    unawaited(_states.cancel());
    unawaited(_settings.cancel());
  }
}
