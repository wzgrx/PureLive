import 'dart:async';

import 'package:live_translate/src/contracts/subtitle_contracts.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Priority classes in the global media resource hierarchy:
/// `playback > recording > liveSpeechTranslation > recordingSubtitlePostProcess`.
enum MediaResourceKind {
  /// Highest-priority live/VOD playback.
  playback,

  /// Live recording; preempts translation & subtitle post-processing immediately.
  recording,

  /// Real-time live speech ASR/translation pipeline.
  liveSpeechTranslation,

  /// Recording subtitle `.srt` post-processing.
  recordingSubtitlePostProcess,
}

/// Active resource permit granted by [MediaResourceArbiter].
final class MediaResourcePermit {
  new _({required this.id, required this.kind, required this.ownerId, required this.onPreempt});

  /// Monotonic permit identifier.
  final int id;

  /// Priority kind of this permit.
  final MediaResourceKind kind;

  /// Owning subsystem/job identifier.
  final String ownerId;

  /// Synchronous preemption callback invoked when a higher-priority task claims resources.
  final void Function(String reason) onPreempt;
  bool _revoked = false;

  /// Whether this permit has not been released or preempted.
  bool get isActive => !_revoked;

  void _markRevoked() => _revoked = true;

  void _notifyRevoked(String reason) {
    try {
      onPreempt(reason);
    } on Object {
      // Isolate preempt callback exceptions so recording startup never aborts.
    }
  }
}

/// Global media resource arbiter enforcing:
/// `playback > recording > speech translation & recording subtitle post-processing`.
final class MediaResourceArbiter {
  int _nextId = 0;
  final Set<String> _activeRecordings = {};
  final Map<int, String> _recordingPermitKeys = {};
  final Map<int, MediaResourcePermit> _permits = {};
  final List<void Function()> _availabilityListeners = [];

  /// Whether at least one recording is currently active.
  bool get hasActiveRecording => _activeRecordings.isNotEmpty;

  /// Number of currently active recordings.
  int get activeRecordingCount => _activeRecordings.length;

  /// Number of active permits currently held for [kind].
  int activePermitsOf(MediaResourceKind kind) => _permits.values.where((p) => p.kind == kind && p.isActive).length;

  /// Registers a listener notified when all recordings finish and resources become available.
  void addAvailabilityListener(void Function() listener) {
    if (!_availabilityListeners.contains(listener)) {
      _availabilityListeners.add(listener);
    }
  }

  /// Removes a previously registered availability [listener].
  void removeAvailabilityListener(void Function() listener) {
    _availabilityListeners.remove(listener);
  }

  /// Registers a new active recording and immediately preempts all lower-priority
  /// translation and subtitle post-processing permits without waiting on cleanup.
  void registerRecordingStarted(String recordingId) {
    _activeRecordings.add(recordingId);
    final toPreempt = _detachLowerPriorityPermits();
    for (final permit in toPreempt) {
      permit._notifyRevoked('recording_preempted:$recordingId');
    }
  }

  /// Marks a recording finished and notifies waiting translation/export tasks.
  void registerRecordingFinished(String recordingId) {
    final removed = _activeRecordings.remove(recordingId);
    if (removed && _activeRecordings.isEmpty) {
      _notifyAvailabilityListeners();
    }
  }

  /// Requests a resource permit for [kind]. Returns null if denied by an active recording.
  MediaResourcePermit? acquire({
    required MediaResourceKind kind,
    required String ownerId,
    required void Function(String reason) onPreempt,
  }) {
    if (kind == MediaResourceKind.recording) {
      final id = ++_nextId;
      final recKey = 'permit:$id:$ownerId';
      final permit = MediaResourcePermit._(id: id, kind: kind, ownerId: ownerId, onPreempt: onPreempt);
      _activeRecordings.add(recKey);
      _recordingPermitKeys[id] = recKey;
      _permits[id] = permit;
      final toPreempt = _detachLowerPriorityPermits();
      for (final old in toPreempt) {
        old._notifyRevoked('recording_preempted:$ownerId');
      }
      return permit;
    }

    if ((kind == MediaResourceKind.liveSpeechTranslation || kind == MediaResourceKind.recordingSubtitlePostProcess) &&
        hasActiveRecording) {
      return null;
    }

    final superseded = <MediaResourcePermit>[];
    if (kind == MediaResourceKind.liveSpeechTranslation) {
      for (final p in _permits.values.toList(growable: false)) {
        if (p.kind == MediaResourceKind.liveSpeechTranslation) {
          _permits.remove(p.id);
          p._markRevoked();
          superseded.add(p);
        }
      }
    }

    final permit = MediaResourcePermit._(id: ++_nextId, kind: kind, ownerId: ownerId, onPreempt: onPreempt);
    _permits[permit.id] = permit;

    for (final old in superseded) {
      old._notifyRevoked('superseded_by:$ownerId');
    }

    if (!permit.isActive ||
        _permits[permit.id] != permit ||
        ((kind == MediaResourceKind.liveSpeechTranslation || kind == MediaResourceKind.recordingSubtitlePostProcess) &&
            hasActiveRecording)) {
      _permits.remove(permit.id);
      permit._markRevoked();
      return null;
    }
    return permit;
  }

  /// Releases [permit] and notifies waiting consumers if the last recording ended.
  void release(MediaResourcePermit? permit) {
    if (permit == null) return;
    _permits.remove(permit.id);
    permit._markRevoked();
    final recKey = _recordingPermitKeys.remove(permit.id);
    if (recKey != null) {
      final removed = _activeRecordings.remove(recKey);
      if (removed && _activeRecordings.isEmpty) {
        _notifyAvailabilityListeners();
      }
    }
  }

  List<MediaResourcePermit> _detachLowerPriorityPermits() {
    final detached = <MediaResourcePermit>[];
    for (final p in _permits.values.toList(growable: false)) {
      if (p.kind == MediaResourceKind.liveSpeechTranslation ||
          p.kind == MediaResourceKind.recordingSubtitlePostProcess) {
        _permits.remove(p.id);
        p._markRevoked();
        detached.add(p);
      }
    }
    return detached;
  }

  void _notifyAvailabilityListeners() {
    final listeners = List<void Function()>.of(_availabilityListeners);
    for (final listener in listeners) {
      try {
        listener();
      } on Object {
        // Isolate listener failures.
      }
    }
  }
}

/// Owned thread-budget token issued by [OfflineExecutionBudget].
final class OfflineThreadPermit {
  new _({required this.id, required this.ownerId, required this.threads, required this._budget});

  /// Monotonic token identifier.
  final int id;

  /// Component identifier owning these threads.
  final String ownerId;

  /// Number of granted shared offline threads.
  final int threads;

  final OfflineExecutionBudget _budget;
  bool _released = false;

  /// Whether this permit has not yet been released.
  bool get isActive => !_released;

  /// Releases only this permit's allocated threads back to the shared budget.
  void release() {
    if (_released) return;
    _released = true;
    _budget._releasePermit(id);
  }
}

/// Shared execution thread budget enforcing `<= 2` threads across offline VAD + ASR + MT.
final class OfflineExecutionBudget {
  /// Creates a shared thread budget clamped to [OfflineGuardrailSpec.maxSharedThreads].
  new({int maxSharedThreads = OfflineGuardrailSpec.maxSharedThreads})
    : maxSharedThreads = maxSharedThreads.clamp(1, OfflineGuardrailSpec.maxSharedThreads);

  /// Hard ceiling on total concurrent offline threads.
  final int maxSharedThreads;

  final Map<int, int> _permitAllocations = {};
  final Map<String, OfflineThreadPermit> _legacyNamedPermits = {};
  final Set<void Function()> _availabilityListeners = {};
  int _nextPermitId = 0;

  /// Registers a callback invoked when offline thread capacity becomes available.
  void addAvailabilityListener(void Function() listener) => _availabilityListeners.add(listener);

  /// Unregisters a previously registered availability [listener].
  void removeAvailabilityListener(void Function() listener) => _availabilityListeners.remove(listener);

  /// Currently allocated offline thread count.
  int get allocatedThreads => _permitAllocations.values.fold<int>(0, (sum, n) => sum + n);

  /// Remaining unallocated offline thread count.
  int get remainingThreads => maxSharedThreads - allocatedThreads;

  /// Issues a unique owned [OfflineThreadPermit], or null if no thread capacity remains.
  OfflineThreadPermit? acquirePermit(String ownerId, {int requestedThreads = 1}) {
    if (requestedThreads <= 0 || remainingThreads <= 0) return null;
    final granted = requestedThreads.clamp(1, remainingThreads);
    final id = ++_nextPermitId;
    _permitAllocations[id] = granted;
    return OfflineThreadPermit._(id: id, ownerId: ownerId, threads: granted, budget: this);
  }

  /// Named-component convenience wrapper backed by owned permits.
  int acquire(String componentId, {int requestedThreads = 1}) {
    if (requestedThreads <= 0) return 0;
    _legacyNamedPermits.remove(componentId)?.release();
    final permit = acquirePermit(componentId, requestedThreads: requestedThreads);
    if (permit == null) return 0;
    _legacyNamedPermits[componentId] = permit;
    return permit.threads;
  }

  /// Returns whether [threads] lies within `[1, maxSharedThreads]`.
  bool validateThreadCount(int threads) => threads >= 1 && threads <= maxSharedThreads;

  /// Releases any named permit held by [componentId].
  void release(String componentId) {
    _legacyNamedPermits.remove(componentId)?.release();
  }

  void _releasePermit(int id) {
    final removed = _permitAllocations.remove(id);
    if (removed != null && remainingThreads > 0) {
      for (final listener in _availabilityListeners.toList(growable: false)) {
        try {
          listener();
        } on Object {
          // Isolate listener failures.
        }
      }
    }
  }
}

/// Single-owner subtitle render arbiter eliminating native/overlay double-drawing.
///
/// Strictly serializes acquire/release per `playerId` via an async queue so
/// overlapping operations can never interleave or clobber a newer render owner.
final class SubtitleRenderArbiter {
  final Map<String, _OwnedSubtitleLease> _leases = {};
  final Map<String, int> _opGenerations = {};
  final Map<String, Future<void>> _playerQueues = {};

  /// Active render lease for [playerId], if any.
  SubtitleRenderLease? leaseFor(String playerId) => _leases[playerId]?.lease;

  /// Active visual render owner for [playerId].
  SubtitleRenderOwner ownerFor(String playerId) => _leases[playerId]?.lease.owner ?? SubtitleRenderOwner.none;

  Future<T> _serialize<T>(String playerId, Future<T> Function() action) {
    final prev = _playerQueues[playerId] ?? Future<void>.value();
    final completer = Completer<T>();
    final next = prev.catchError((Object _) {}).then((_) async {
      try {
        final res = await action();
        if (!completer.isCompleted) completer.complete(res);
      } on Object catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    _playerQueues[playerId] = next;
    unawaited(
      next.whenComplete(() {
        if (identical(_playerQueues[playerId], next)) {
          unawaited(_playerQueues.remove(playerId));
        }
      }),
    );
    return completer.future;
  }

  /// Transfers visual render ownership to [SubtitleRenderOwner.translationOverlay].
  Future<SubtitleRenderLease?> acquireTranslationOverlay({
    required String playerId,
    required String trackId,
    required SubtitleTrackSource source,
    String? previousTrackId,
    bool previousNativeVisible = true,
    MonotonicTimeUs nowMonotonicUs = const MonotonicTimeUs(0),
  }) {
    final gen = (_opGenerations[playerId] ?? 0) + 1;
    _opGenerations[playerId] = gen;

    return _serialize(playerId, () async {
      if (_opGenerations[playerId] != gen) return null;

      final existing = _leases[playerId];
      if (existing != null &&
          identical(existing.source, source) &&
          existing.lease.owner == SubtitleRenderOwner.translationOverlay &&
          existing.lease.trackId == trackId) {
        return existing.lease;
      }

      if (existing != null && !identical(existing.source, source)) {
        _leases.remove(playerId);
        try {
          await existing.source.setNativeSubtitleVisible(existing.lease.previousNativeVisible);
        } on Object {
          // Best-effort restore on old player source.
        }
        if (_opGenerations[playerId] != gen) return null;
      }

      final priorTrack = existing?.lease.previousTrackId ?? previousTrackId;
      final priorVisible = existing?.lease.previousNativeVisible ?? previousNativeVisible;

      final hidden = await source.setNativeSubtitleVisible(false);
      if (_opGenerations[playerId] != gen) {
        if (hidden && !_leases.containsKey(playerId)) {
          try {
            await source.setNativeSubtitleVisible(priorVisible);
          } on Object {
            // Best-effort restore when superseded without a new owner.
          }
        }
        return null;
      }
      if (!hidden) {
        try {
          await source.setNativeSubtitleVisible(priorVisible);
        } on Object {
          // Best-effort rollback on failed takeover.
        }
        return null;
      }

      final lease = SubtitleRenderLease(
        playerId: playerId,
        trackId: trackId,
        owner: SubtitleRenderOwner.translationOverlay,
        previousTrackId: priorTrack,
        previousNativeVisible: priorVisible,
        acquiredAtUs: nowMonotonicUs,
      );
      _leases[playerId] = _OwnedSubtitleLease(lease: lease, source: source);
      return lease;
    });
  }

  /// Releases translation overlay ownership and restores the user's prior native subtitle visibility.
  Future<void> release(String playerId, {SubtitleTrackSource? source}) {
    final gen = (_opGenerations[playerId] ?? 0) + 1;
    _opGenerations[playerId] = gen;

    return _serialize(playerId, () async {
      final owned = _leases.remove(playerId);
      if (owned == null) return;
      final targetSource = source ?? owned.source;
      try {
        await targetSource.setNativeSubtitleVisible(owned.lease.previousNativeVisible);
      } on Object {
        // Best-effort restore on release.
      }
    });
  }

  /// Drops local lease bookkeeping for [playerId] without touching disposed players.
  void clear(String playerId) {
    _opGenerations[playerId] = (_opGenerations[playerId] ?? 0) + 1;
    _leases.remove(playerId);
  }
}

final class _OwnedSubtitleLease {
  const new({required this.lease, required this.source});
  final SubtitleRenderLease lease;
  final SubtitleTrackSource source;
}
