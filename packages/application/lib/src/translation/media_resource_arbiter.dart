import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

/// Priority classes in the global media resource hierarchy:
/// `playback > recording > liveSpeechTranslation > recordingSubtitlePostProcess`.
enum MediaResourceKind {
  playback,
  recording,
  liveSpeechTranslation,
  recordingSubtitlePostProcess,
}

/// Active resource permit granted by [MediaResourceArbiter].
final class MediaResourcePermit {
  MediaResourcePermit._({
    required this.id,
    required this.kind,
    required this.ownerId,
    required this.onPreempt,
  });

  final int id;
  final MediaResourceKind kind;
  final String ownerId;
  final void Function(String reason) onPreempt;
  bool _revoked = false;

  bool get isActive => !_revoked;

  void _markRevoked() {
    _revoked = true;
  }

  void _notifyRevoked(String reason) {
    try {
      onPreempt(reason);
    } catch (_) {
      // Isolate preempt callback exceptions so recording startup and sibling revocations never abort.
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

  bool get hasActiveRecording => _activeRecordings.isNotEmpty;
  int get activeRecordingCount => _activeRecordings.length;

  int activePermitsOf(MediaResourceKind kind) =>
      _permits.values.where((p) => p.kind == kind && p.isActive).length;

  void addAvailabilityListener(void Function() listener) {
    if (!_availabilityListeners.contains(listener)) {
      _availabilityListeners.add(listener);
    }
  }

  void removeAvailabilityListener(void Function() listener) {
    _availabilityListeners.remove(listener);
  }

  /// Registers a new active recording and immediately preempts all lower-priority
  /// translation and subtitle post-processing permits without waiting on their cleanup.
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

  /// Requests a resource permit.
  MediaResourcePermit? acquire({
    required MediaResourceKind kind,
    required String ownerId,
    required void Function(String reason) onPreempt,
  }) {
    if (kind == MediaResourceKind.recording) {
      final id = ++_nextId;
      final recKey = 'permit:$id:$ownerId';
      final permit = MediaResourcePermit._(
        id: id,
        kind: kind,
        ownerId: ownerId,
        onPreempt: onPreempt,
      );
      _activeRecordings.add(recKey);
      _recordingPermitKeys[id] = recKey;
      _permits[id] = permit;
      final toPreempt = _detachLowerPriorityPermits();
      for (final old in toPreempt) {
        old._notifyRevoked('recording_preempted:$ownerId');
      }
      return permit;
    }

    if ((kind == MediaResourceKind.liveSpeechTranslation ||
            kind == MediaResourceKind.recordingSubtitlePostProcess) &&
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

    final permit = MediaResourcePermit._(
      id: ++_nextId,
      kind: kind,
      ownerId: ownerId,
      onPreempt: onPreempt,
    );
    _permits[permit.id] = permit;

    for (final old in superseded) {
      old._notifyRevoked('superseded_by:$ownerId');
    }

    if (!permit.isActive ||
        _permits[permit.id] != permit ||
        ((kind == MediaResourceKind.liveSpeechTranslation ||
                kind == MediaResourceKind.recordingSubtitlePostProcess) &&
            hasActiveRecording)) {
      _permits.remove(permit.id);
      permit._markRevoked();
      return null;
    }
    return permit;
  }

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
      } catch (_) {}
    }
  }
}

/// Owned thread-budget token issued by [OfflineExecutionBudget] (P1-16).
/// Releasing a token frees ONLY that token's threads, never affecting sibling controllers.
final class OfflineThreadPermit {
  OfflineThreadPermit._({
    required this.id,
    required this.ownerId,
    required this.threads,
    required OfflineExecutionBudget budget,
  }) : _budget = budget;

  final int id;
  final String ownerId;
  final int threads;
  final OfflineExecutionBudget _budget;
  bool _released = false;

  bool get isActive => !_released;

  void release() {
    if (_released) return;
    _released = true;
    _budget._releasePermit(id);
  }
}

/// Shared execution thread budget enforcing `<= 2` threads across offline VAD + ASR + MT (P1-16 / P1-45).
final class OfflineExecutionBudget {
  OfflineExecutionBudget({
    int maxSharedThreads = OfflineGuardrailSpec.maxSharedThreads,
  }) : maxSharedThreads = maxSharedThreads.clamp(
         1,
         OfflineGuardrailSpec.maxSharedThreads,
       );

  final int maxSharedThreads;
  final Map<int, int> _permitAllocations = {};
  final Map<String, OfflineThreadPermit> _legacyNamedPermits = {};
  final Set<void Function()> _availabilityListeners = {};
  int _nextPermitId = 0;

  void addAvailabilityListener(void Function() listener) {
    _availabilityListeners.add(listener);
  }

  void removeAvailabilityListener(void Function() listener) {
    _availabilityListeners.remove(listener);
  }

  int get allocatedThreads =>
      _permitAllocations.values.fold<int>(0, (sum, n) => sum + n);

  int get remainingThreads => maxSharedThreads - allocatedThreads;

  /// Issues a unique owned [OfflineThreadPermit] for one operation (ASR, MT, Chat, VAD).
  /// Returns `null` if no thread capacity remains.
  OfflineThreadPermit? acquirePermit(
    String ownerId, {
    int requestedThreads = 1,
  }) {
    if (requestedThreads <= 0 || remainingThreads <= 0) return null;
    final granted = requestedThreads.clamp(1, remainingThreads);
    final id = ++_nextPermitId;
    _permitAllocations[id] = granted;
    return OfflineThreadPermit._(
      id: id,
      ownerId: ownerId,
      threads: granted,
      budget: this,
    );
  }

  /// Legacy named-component convenience wrapper backed by owned permits.
  int acquire(String componentId, {int requestedThreads = 1}) {
    if (requestedThreads <= 0) return 0;
    _legacyNamedPermits.remove(componentId)?.release();
    final permit = acquirePermit(
      componentId,
      requestedThreads: requestedThreads,
    );
    if (permit == null) return 0;
    _legacyNamedPermits[componentId] = permit;
    return permit.threads;
  }

  bool validateThreadCount(int threads) =>
      threads >= 1 && threads <= maxSharedThreads;

  void release(String componentId) {
    _legacyNamedPermits.remove(componentId)?.release();
  }

  void _releasePermit(int id) {
    final removed = _permitAllocations.remove(id);
    if (removed != null && remainingThreads > 0) {
      for (final listener in _availabilityListeners.toList(growable: false)) {
        try {
          listener();
        } catch (_) {}
      }
    }
  }
}

/// Single-owner subtitle render arbiter eliminating native/overlay double-drawing (R4 / P1-09 / P1-36).
///
/// Strictly serializes acquire/release per `playerId` via an async queue so overlapping
/// operations can NEVER interleave or clobber a newer render owner's visibility state.
final class SubtitleRenderArbiter {
  final Map<String, _OwnedSubtitleLease> _leases = {};
  // A room can keep its ID while a quality change replaces its decoder.
  // Only the source that requested a pending acquisition can cancel it.
  final _pending = <String, ({Object token, SubtitleTrackSource source})>{};
  final Map<String, Future<void>> _playerQueues = {};

  SubtitleRenderLease? leaseFor(String playerId) => _leases[playerId]?.lease;

  SubtitleRenderOwner ownerFor(String playerId) =>
      _leases[playerId]?.lease.owner ?? SubtitleRenderOwner.none;

  Future<T> _serialize<T>(String playerId, Future<T> Function() action) {
    final prev = _playerQueues[playerId] ?? Future<void>.value();
    final completer = Completer<T>();
    final next = prev.catchError((Object _) {}).then((_) async {
      try {
        final res = await action();
        if (!completer.isCompleted) completer.complete(res);
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    _playerQueues[playerId] = next;
    next.whenComplete(() {
      if (identical(_playerQueues[playerId], next)) {
        _playerQueues.remove(playerId);
        _pending.remove(playerId);
      }
    });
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
    final token = Object();
    _pending[playerId] = (token: token, source: source);

    return _serialize(playerId, () async {
      if (!identical(_pending[playerId]?.token, token)) return null;

      var existing = _leases[playerId];
      if (existing != null &&
          identical(existing.source, source) &&
          existing.lease.owner == SubtitleRenderOwner.translationOverlay &&
          existing.lease.trackId == trackId) {
        return existing.lease;
      }

      if (existing != null && !identical(existing.source, source)) {
        _leases.remove(playerId);
        try {
          await existing.source.setNativeSubtitleVisible(
            existing.lease.previousNativeVisible,
          );
        } catch (_) {}
        if (!identical(_pending[playerId]?.token, token)) return null;
        existing = null;
      }

      final priorTrack = existing?.lease.previousTrackId ?? previousTrackId;
      final priorVisible =
          existing?.lease.previousNativeVisible ?? previousNativeVisible;

      // A track change can fail even on a previously working decoder.
      // Retire the old track before yielding so a failed hide cannot
      // leave an overlay lease behind after restoring native subtitles.
      if (existing != null) _leases.remove(playerId);
      var hidden = false;
      try {
        hidden = await source.setNativeSubtitleVisible(false);
      } catch (_) {
        // A disposed decoder may reject the platform call.
      }
      // P1-09: If superseded, ONLY restore native visibility if NO new owner holds the player!
      if (!identical(_pending[playerId]?.token, token)) {
        if ((hidden || existing != null) && !_leases.containsKey(playerId)) {
          try {
            await source.setNativeSubtitleVisible(priorVisible);
          } catch (_) {}
        }
        return null;
      }
      if (!hidden) {
        try {
          await source.setNativeSubtitleVisible(priorVisible);
        } catch (_) {}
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
    if (source == null || identical(_pending[playerId]?.source, source)) {
      _pending.remove(playerId);
    }

    return _serialize(playerId, () async {
      final owned = _leases[playerId];
      if (owned == null || source != null && !identical(source, owned.source)) return;
      _leases.remove(playerId);
      try {
        await owned.source.setNativeSubtitleVisible(
          owned.lease.previousNativeVisible,
        );
      } catch (_) {}
    });
  }

  void clear(String playerId) {
    _pending.remove(playerId);
    _leases.remove(playerId);
  }
}

final class _OwnedSubtitleLease {
  const _OwnedSubtitleLease({required this.lease, required this.source});
  final SubtitleRenderLease lease;
  final SubtitleTrackSource source;
}
