import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;

/// Private cache identity, stripped by the transport before HTTP.
const String imageDownloadKeyHeader = 'x-purelive-image-cache-key';

/// A logical image request that reached a bounded, terminal retirement.
///
/// Ordinary transport preemption never exposes this exception.
final class ImageDownloadRetiredException implements Exception {
  /// Creates an opaque retirement result without including a URL or headers.
  const new({required this.reason, this.cacheKey});

  /// Fixed reason: capacity, deadline, or disposed.
  final String reason;

  /// The managed memory identity, when this was a UI-owned request.
  final String? cacheKey;

  @override
  String toString() => 'Image download retired ($reason)';
}

/// One visible owner's interest in a managed image.
final class ImageDownloadLease {
  new _(this._group, this._release, this._available);

  final _InterestGroup _group;
  final void Function(_InterestGroup) _release;
  final bool Function() _available;
  bool _disposed = false;
  bool _retried = false;

  /// Stable shared memory key for this live group; the disk key is unchanged.
  String get cacheKey => _group.cacheKey;

  /// Internal identity to merge after the ordinary HTTP headers.
  Map<String, String> get headers => {imageDownloadKeyHeader: cacheKey};

  /// Allows at most one fresh resolution after this group's terminal result.
  bool canRetry(Object error) {
    if (_disposed ||
        _retried ||
        !_available() ||
        error is! ImageDownloadRetiredException ||
        error.cacheKey != cacheKey ||
        (error.reason != 'capacity' && error.reason != 'deadline')) {
      return false;
    }
    _retried = true;
    return true;
  }

  /// Relinquishes this owner once; an ordinary pause preserves the job future.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _release(_group);
  }
}

/// Immutable effective transport identity.
@immutable
final class ImageDownloadRequest {
  /// Creates a request after removing private transport hints.
  new({
    required this.url,
    required this.canonicalKey,
    required this.managedKey,
    required Map<String, String> headers,
    required this.directive,
    required this.maxBytes,
  }) : headers = Map.unmodifiable(headers),
       _headersIdentity = jsonEncode([
         for (final key in headers.keys.toList()..sort()) [key, headers[key]],
       ]);

  /// Complete source address.
  final String url;

  /// Existing disk-cache identity.
  final String canonicalKey;

  /// UI memory identity, or null for an explicit background consumer.
  final String? managedKey;

  /// Effective HTTP headers; never contains internal hints.
  final Map<String, String> headers;

  /// Proxy route fixed for this attempt's logical request.
  final String directive;

  /// Whole-response byte ceiling.
  final int maxBytes;

  final String _headersIdentity;

  @override
  bool operator ==(Object other) =>
      other is ImageDownloadRequest &&
      other.url == url &&
      other.canonicalKey == canonicalKey &&
      other._headersIdentity == _headersIdentity &&
      other.directive == directive &&
      other.maxBytes == maxBytes;

  @override
  int get hashCode => Object.hash(url, canonicalKey, _headersIdentity, directive, maxBytes);
}

/// One independently cancellable physical attempt.
final class ImageDownloadAttempt<T> {
  /// Creates an attempt. Cancellation must eventually settle [result].
  const new({required this.result, required this.cancel});

  /// Settles only this physical attempt, not the broker's logical future.
  final Future<T> result;

  /// Stops the owned transport; never closes a shared active client.
  final void Function() cancel;
}

/// Bounded logical jobs with priority for images that have active UI owners.
///
/// CacheManager's admission gate delegates here. Only [maxConcurrentDownloads]
/// physical attempts can be active, including attempts awaiting cancellation.
final class ImageRequestBroker<T> {
  /// Creates the application-owned queue.
  new({
    required this.startAttempt,
    this.maxConcurrentDownloads = 10,
    this.maxPendingRequests = 1024,
    this.requestLifetime = const Duration(minutes: 2),
  }) {
    if (maxConcurrentDownloads <= 0 || maxPendingRequests <= 0 || requestLifetime <= Duration.zero) {
      throw ArgumentError('Image broker limits must be positive');
    }
  }

  /// Starts one transport attempt after admission.
  final ImageDownloadAttempt<T> Function(ImageDownloadRequest request) startAttempt;

  /// Maximum real concurrent transports.
  final int maxConcurrentDownloads;

  /// Maximum unfinished logical jobs, including running jobs.
  final int maxPendingRequests;

  /// Total job lifetime, including pauses; attempts do not reset it.
  final Duration requestLifetime;

  static const _namespace = 'purelive-image-managed-v1:';
  static int _nextInstance = 0;
  final int _instance = _nextInstance++;
  int _nextGroup = 0;
  int _order = 0;
  bool _closed = false;
  bool _pumpScheduled = false;
  final _groups = <(String, String), _InterestGroup>{};
  final _managed = <String, _InterestGroup>{};
  final _jobs = <ImageDownloadRequest, _Job<T>>{};
  final _running = <_Slot<T>>{};
  final _drained = Completer<void>();

  /// Number of physical attempts, including cancellation acknowledgement.
  int get activeCount => _running.length;

  /// Number of unfinished logical jobs.
  int get pendingCount => _jobs.length;

  /// Decodes a managed key without changing its original disk identity.
  static String? canonicalManagedKey(String? key) {
    if (key == null || !key.startsWith(_namespace)) return null;
    final parts = key.substring(_namespace.length).split(':');
    if (parts.length != 3 || int.tryParse(parts[0]) == null || int.tryParse(parts[1]) == null) return null;
    final instance = int.parse(parts[0]);
    final generation = int.parse(parts[1]);
    if (instance < 0 || generation < 0 || '$instance' != parts[0] || '$generation' != parts[1]) return null;
    try {
      final decoded = utf8.decode(base64Url.decode(parts[2]));
      return base64Url.encode(utf8.encode(decoded)) == parts[2] ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// Whether [key] belongs to the managed memory namespace.
  static bool isManagedKey(String? key) => canonicalManagedKey(key) != null;

  /// Registers an active UI owner, sharing a stable group with other owners.
  ImageDownloadLease acquire({required String url, required String key}) {
    if (_closed) throw const ImageDownloadRetiredException(reason: 'disposed');
    final canonical = canonicalManagedKey(key) ?? key;
    final identity = (url, canonical);
    var group = _groups[identity];
    if (group == null || group.retired) {
      final memory = '$_namespace$_instance:${_nextGroup++}:${base64Url.encode(utf8.encode(canonical))}';
      group = _InterestGroup(url, canonical, memory);
      _groups[identity] = group;
      _managed[memory] = group;
    }
    group.owners++;
    group.touched = _order++;
    _trimGroups();
    _schedulePump();
    return ImageDownloadLease._(group, _release, () => !_closed);
  }

  void _release(_InterestGroup group) {
    if (group.owners > 0) group.owners--;
    group.touched = _order++;
    if (group.owners == 0) {
      for (final job in _jobs.values.where((job) => job.group == group).toList()) {
        if (!job.pinned) _pause(job);
      }
    }
    _trimGroups();
    _schedulePump();
  }

  /// Coalesces equal effective requests and admits them without a second FIFO.
  Future<T> request(ImageDownloadRequest request) {
    if (_closed) return Future.error(ImageDownloadRetiredException(reason: 'disposed', cacheKey: request.managedKey));
    final group = request.managedKey == null ? null : _managed[request.managedKey];
    if (request.managedKey != null && (group == null || group.retired || group.url != request.url)) {
      return Future.error(ImageDownloadRetiredException(reason: 'deadline', cacheKey: request.managedKey));
    }
    final existing = _jobs[request];
    if (existing != null) {
      existing.pinned = existing.pinned || request.managedKey == null;
      existing.group ??= group;
      _schedulePump();
      return existing.done.future;
    }
    if (_jobs.length >= maxPendingRequests) {
      _Job<T>? victim;
      for (final candidate in _jobs.values) {
        if (_priority(candidate) < 2 && (victim == null || _priority(candidate) < _priority(victim))) {
          victim = candidate;
        }
      }
      if (victim != null) _retire(victim, 'capacity');
    }
    if (_jobs.length >= maxPendingRequests) {
      if (group != null) {
        for (final sibling in _jobs.values.where((job) => job.group == group).toList()) {
          _retire(sibling, 'capacity');
        }
        _retireGroup(group);
      }
      return Future.error(ImageDownloadRetiredException(reason: 'capacity', cacheKey: request.managedKey));
    }
    final job = _Job<T>(request, group, _order++, pinned: request.managedKey == null);
    _jobs[request] = job;
    job.deadline = Timer(requestLifetime, () => _retire(job, 'deadline'));
    _schedulePump();
    return job.done.future;
  }

  int _priority(_Job<T> job) {
    if (job.group case final group? when !group.retired && group.owners > 0) return 2;
    return job.pinned ? 1 : 0;
  }

  void _schedulePump() {
    if (_closed || _pumpScheduled) return;
    _pumpScheduled = true;
    scheduleMicrotask(() {
      _pumpScheduled = false;
      _pump();
    });
  }

  void _pump() {
    if (_closed) return;
    while (true) {
      _Job<T>? next;
      for (final job in _jobs.values) {
        if (job.slot != null || _priority(job) == 0) continue;
        if (next == null ||
            _priority(job) > _priority(next) ||
            (_priority(job) == _priority(next) && job.order < next.order)) {
          next = job;
        }
      }
      if (next == null) return;
      if (_running.length >= maxConcurrentDownloads) {
        for (final slot in _running.toList()) {
          if (_priority(slot.job) < _priority(next)) {
            _pause(slot.job);
            return;
          }
        }
        return;
      }
      _start(next);
    }
  }

  void _start(_Job<T> job) {
    final slot = _Slot<T>(job, ++job.generation);
    job.slot = slot;
    _running.add(slot);
    try {
      final attempt = slot.attempt = startAttempt(job.request);
      unawaited(
        attempt.result.then<void>(
          (value) {
            _releaseSlot(slot);
            if (job.finished) return;
            if (job.generation != slot.generation) {
              _schedulePump();
              return;
            }
            _remove(job);
            job.done.complete(value);
          },
          onError: (Object error, StackTrace stack) {
            _releaseSlot(slot);
            if (job.finished) return;
            if (job.generation != slot.generation) {
              _schedulePump();
              return;
            }
            _remove(job);
            job.done.completeError(error, stack);
          },
        ),
      );
    } on Object catch (error, stack) {
      _releaseSlot(slot);
      _remove(job);
      job.done.completeError(error, stack);
    }
  }

  void _pause(_Job<T> job) {
    final slot = job.slot;
    if (slot == null || slot.generation != job.generation) return;
    job.generation++;
    slot.attempt?.cancel();
  }

  void _releaseSlot(_Slot<T> slot) {
    if (!_running.remove(slot)) return;
    if (identical(slot.job.slot, slot)) slot.job.slot = null;
    _schedulePump();
    if (_closed && _running.isEmpty && !_drained.isCompleted) _drained.complete();
  }

  void _remove(_Job<T> job) {
    if (job.finished) return;
    job.finished = true;
    job.deadline?.cancel();
    if (identical(_jobs[job.request], job)) _jobs.remove(job.request);
    _trimGroups();
    _schedulePump();
  }

  void _retire(_Job<T> job, String reason) {
    if (job.finished) return;
    final group = job.group;
    if (group != null) {
      final related = _jobs.values.where((candidate) => candidate.group == group).toList();
      _retireGroup(group);
      for (final candidate in related) {
        _retireOne(candidate, reason);
      }
    } else {
      _retireOne(job, reason);
    }
  }

  void _retireOne(_Job<T> job, String reason) {
    if (job.finished) return;
    _pause(job);
    _remove(job);
    job.done.completeError(
      ImageDownloadRetiredException(reason: reason, cacheKey: job.group?.cacheKey ?? job.request.managedKey),
    );
  }

  void _retireGroup(_InterestGroup group) {
    group.retired = true;
    _managed.remove(group.cacheKey);
    final identity = (group.url, group.canonicalKey);
    if (identical(_groups[identity], group)) _groups.remove(identity);
  }

  void _trimGroups() {
    while (_groups.length > maxPendingRequests) {
      _InterestGroup? oldest;
      for (final group in _groups.values) {
        if (group.owners != 0 || _jobs.values.any((job) => job.group == group)) continue;
        if (oldest == null || group.touched < oldest.touched) oldest = group;
      }
      if (oldest == null) return;
      _retireGroup(oldest);
    }
  }

  /// Retires every logical job and waits until all owned attempts settle.
  Future<void> dispose() {
    if (_closed) return _drained.future;
    _closed = true;
    for (final job in _jobs.values.toList()) {
      _retire(job, 'disposed');
    }
    for (final group in _groups.values) {
      group.retired = true;
    }
    _groups.clear();
    _managed.clear();
    if (_running.isEmpty && !_drained.isCompleted) _drained.complete();
    return _drained.future;
  }
}

final class _InterestGroup {
  new(this.url, this.canonicalKey, this.cacheKey);
  final String url;
  final String canonicalKey;
  final String cacheKey;
  int owners = 0;
  int touched = 0;
  bool retired = false;
}

final class _Job<T> {
  new(this.request, this.group, this.order, {required this.pinned});
  final ImageDownloadRequest request;
  _InterestGroup? group;
  final int order;
  bool pinned;
  final done = Completer<T>();
  Timer? deadline;
  _Slot<T>? slot;
  int generation = 0;
  bool finished = false;
}

final class _Slot<T> {
  new(this.job, this.generation);
  final _Job<T> job;
  final int generation;
  ImageDownloadAttempt<T>? attempt;
}
