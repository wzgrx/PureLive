import 'dart:async';

import 'package:live_translate/live_translate.dart';
import 'package:pure_live/shared/translate/translation_room_binding.dart';

/// Maps player positions to the input's PTS timeline for caption scheduling.
final class TranslationPlaybackClockBridge {
  /// Uses [now] to schedule retries after a failed origin read.
  new({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  TranslationPlaybackClockBinding? _binding;
  TranslationSessionController? _controller;
  WeakReference<TranslationSessionController>? _lastClockController;
  int? _clockSession;
  StreamSubscription<Duration>? _posSub;
  int _generation = 0;
  double? _demuxerStartSec;
  bool _demuxerOriginResolved = false;
  bool _originFetchInFlight = false;
  int _originRetryCount = 0;
  DateTime? _nextOriginRetryAt;
  Duration? _lastRawPos;
  bool _disposed = false;

  /// Replaces the active room and waits for its clock origin before publishing ticks.
  void attach({required TranslationRoomBinding? room, required TranslationSessionController? controller}) {
    if (_disposed) return;
    detach();
    if (controller == null) return;
    if (room case final TranslationPlaybackClockBinding binding) {
      _controller = controller;
      _binding = binding;
      _lastClockController = WeakReference(controller);
      _clockSession = controller.timeline.epoch.sessionGeneration;
      controller.invalidatePlaybackClock();
      _posSub = binding.playbackPositionChanges.listen(_onPosition);
      final initial = binding.playbackPosition;
      if (initial != null && !initial.isNegative) _lastRawPos = initial;
      unawaited(_refreshDemuxerOrigin(_generation));
    } else {
      // A clockless source cannot end a resync wait. A new room session already cleared it.
      if (identical(_lastClockController?.target, controller) &&
          _clockSession == controller.timeline.epoch.sessionGeneration) {
        unawaited(controller.onSourceChanged());
      }
      _lastClockController = null;
      _clockSession = null;
    }
  }

  /// Drops the old input's position while keeping the room subscription.
  void onInputChanged() {
    if (_disposed) return;
    _resetOrigin();
    _controller?.invalidatePlaybackClock();
    if (_binding != null && _controller != null) {
      unawaited(_refreshDemuxerOrigin(_generation));
    }
  }

  /// Stops forwarding ticks and discards any pending origin read.
  void detach() {
    _resetOrigin();
    unawaited(_posSub?.cancel());
    _posSub = null;
    _binding = null;
    _controller = null;
  }

  /// Permanently releases the room subscription.
  void dispose() {
    _disposed = true;
    detach();
  }

  void _resetOrigin() {
    _generation++;
    _demuxerStartSec = null;
    _demuxerOriginResolved = false;
    _originFetchInFlight = false;
    _originRetryCount = 0;
    _nextOriginRetryAt = null;
    _lastRawPos = null;
  }

  void _onPosition(Duration pos) {
    if (_disposed || _controller == null || _binding == null || pos.isNegative) return;

    // A seek or splice can change the PTS origin without replacing the input.
    if (_lastRawPos != null && pos + const Duration(milliseconds: 750) < _lastRawPos!) {
      _resetOrigin();
      _controller?.invalidatePlaybackClock();
    }
    _lastRawPos = pos;
    if (!_demuxerOriginResolved) {
      if (!_originFetchInFlight && (_nextOriginRetryAt == null || !_now().isBefore(_nextOriginRetryAt!))) {
        unawaited(_refreshDemuxerOrigin(_generation));
      }
      return;
    }
    _pushPosition(pos);
  }

  void _pushPosition(Duration pos) {
    final originUs = (_demuxerStartSec! * 1000000.0).round();
    final rawUs = originUs + pos.inMicroseconds;
    if (rawUs >= 0) {
      _controller?.updatePlaybackClock(mediaTimeUs: MediaTimeUs(rawUs), playbackRate: _binding!.playbackRate);
    }
  }

  Future<void> _refreshDemuxerOrigin(int gen) async {
    if (_disposed || gen != _generation || _originFetchInFlight || _binding == null) return;
    _originFetchInFlight = true;
    double? value;
    try {
      value = await _binding!.readDemuxerStartTimeSeconds();
    } on Object {
      value = null;
    }

    // An older read must never clear the in-flight flag of a newer input.
    if (gen == _generation) _originFetchInFlight = false;
    if (_disposed || gen != _generation || _controller == null || _binding == null) return;
    // Pre-roll can start below zero. Only the combined timestamp must be nonnegative.
    if (value == null || !value.isFinite) {
      _originRetryCount++;
      final backoffMs = (100 << (_originRetryCount - 1).clamp(0, 4)).clamp(100, 1000);
      _nextOriginRetryAt = _now().add(Duration(milliseconds: backoffMs));
      return;
    }
    _demuxerStartSec = value;
    _demuxerOriginResolved = true;
    _originRetryCount = 0;
    _nextOriginRetryAt = null;
    final pos = _lastRawPos;
    if (pos != null && !pos.isNegative) _pushPosition(pos);
  }
}
