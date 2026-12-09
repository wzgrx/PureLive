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
    _live.add(this);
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
    if (_exits[store]?.committed ?? false) close();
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
  static final _live = <WatchJournalRecorder>{};
  static final _exits = Expando<_JournalExitPreparation>();

  /// Called only after the window's exit choice has been approved.
  /// Never scans old database sessions or another process's owners.
  static Future<WatchJournalExitAttempt> finishForAppExit(LiveStore store) {
    final previous = _exits[store];
    if (previous != null) return previous.ready.future;
    final preparation = _JournalExitPreparation(store);
    _exits[store] = preparation; // Fence both current and late-created observers.
    preparation.owned = [
      for (final recorder in _live.toList())
        if (identical(recorder.store, store) && recorder._observed != null && recorder._token != null)
          (recorder: recorder, room: recorder._observed!, token: recorder._token!, at: recorder._now()),
    ];
    unawaited(() async {
      try {
        await store.watchJournal.finishObservedExit([
          for (final row in preparation.owned)
            (room: row.room, at: row.at, session: row.token, stillOwned: () => row.recorder._token == row.token),
        ]);
        await store.watchJournal.drained;
        for (final row in preparation.owned) {
          if (row.recorder._token == row.token) {
            row.recorder._observed = null;
            row.recorder._token = null;
          }
        }
        preparation.ready.complete(WatchJournalExitAttempt._(preparation));
      } on Object catch (error, stack) {
        try {
          preparation.resume(); // Atomic batch failed: old tokens were not cleared.
        } on Object catch (restoreError) {
          AppLog.instance.warning('local-watch', 'exit-restore-failed type=${restoreError.runtimeType}');
        }
        preparation.ready.completeError(error, stack);
      }
    }());
    return preparation.ready.future;
  }

  /// Reconciles a controller that became ready after its player notification.
  /// It still requires the session's actual playing state.
  void observeCurrent() => _changed(session.state);

  void _changed(PlaybackState state) {
    if (_closed || _exits[store] != null) return;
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
    if (_exits[store] case final preparing?) {
      preparing.deferred[this] = reason;
      return;
    }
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
    _live.remove(this);
    end(WatchStopReason.closed);
    unawaited(_states.cancel());
    unawaited(_settings.cancel());
  }
}

/// Candidate B semantics: native close refusal resumes a NEW logical span.
/// This is explicit close-attempt accounting, not exact database rollback.
/// It never reopens, resumes or replaces a native playback session.
final class WatchJournalExitAttempt {
  new _(this._preparation);
  final _JournalExitPreparation _preparation;

  /// Retires local observers after the native exit was accepted.
  void commit() => _preparation.commit();

  /// Samples a new span only if the same current owner is really playing.
  /// No native playback session is opened, resumed or replaced.
  void resumeAfterRefusedExit() => _preparation.resume();
}

final class _JournalExitPreparation {
  new(this.store);
  final LiveStore store;
  final ready = Completer<WatchJournalExitAttempt>();
  List<({WatchJournalRecorder recorder, LiveRoom room, String token, DateTime at})> owned = [];
  final deferred = <WatchJournalRecorder, WatchStopReason>{};
  bool committed = false;
  bool resumed = false;
  void commit() {
    if (committed || resumed) return;
    committed = true;
    for (final recorder in WatchJournalRecorder._live.toList()) {
      if (identical(recorder.store, store)) recorder.close();
    }
    // Retain this weak per-store fence until the process actually exits.
  }

  void resume() {
    if (committed || resumed) return;
    resumed = true;
    if (identical(WatchJournalRecorder._exits[store], this)) WatchJournalRecorder._exits[store] = null;
    // Preserve a real owner close/switch which occurred while the exit write waited.
    for (final entry in deferred.entries) {
      entry.key.end(entry.value);
    }
    for (final recorder in WatchJournalRecorder._live.toList()) {
      if (identical(recorder.store, store)) recorder.observeCurrent();
    }
  }
}
