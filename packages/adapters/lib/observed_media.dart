part of 'playlist_relay.dart';

/// A tap follows consumer demand. A cancelled or failed HTTP response never
/// becomes speech input. If a listener is too slow, drop the tap, not playback.
extension _ObservedMedia on _LocalHls {
  Stream<List<int>> _observeResponse(
    Stream<List<int>> input,
    int size,
    int generation,
    int limit,
    void Function(Uint8List bytes) onComplete,
  ) async* {
    bool current() => !_closed && _hasObserver && _observerGeneration == generation;
    if (!current() || size == 0 || size > limit || _tapReads >= _LocalHls._maxTapReads) {
      yield* input;
      return;
    }
    _tapReads++;
    try {
      BytesBuilder? buffer = BytesBuilder();
      await for (final data in input) {
        if (buffer != null) {
          if (!current() || buffer.length + data.length > limit) {
            buffer = null;
          } else {
            buffer.add(data);
            final relay = this;
            if (relay is _DirectLiveHls) relay.observedBytes += data.length;
          }
        }
        yield data;
      }
      if (current() && buffer != null && buffer.isNotEmpty &&
          (size < 0 || size == buffer.length)) {
        try {
          onComplete(buffer.takeBytes());
        } on Exception {
          // Optional media metadata can be invalid even when the player
          // accepts the original bytes. Keep the playback response intact.
        }
      }
    } finally {
      _tapReads--;
    }
  }

  void _rememberMap(String path, Uint8List bytes) {
    _audioMaps.remove(path);
    if (!_FragmentShape(bytes).valid(initialization: true, requireAudio: true)) return;
    if (_audioMaps.length >= 2) _audioMaps.remove(_audioMaps.keys.first);
    _audioMaps[path] = bytes;
  }

  // The store already admitted this object as a full segment. Observing its
  // actual response also covers FLV converted to fMP4 while rewinding.
  Stream<List<int>> _observeSaved(
    Stream<List<int>> input,
    _Saved item,
    _SegmentStore disk,
    int observerGeneration,
    int diskGeneration,
  ) {
    final clip = item.segment;
    final init = disk._init;
    if (!_hasObserver || disk._map != null && init == null) return input;
    final duration = _SegmentStore._duration.firstMatch(clip.info);
    final seconds = double.tryParse(duration?[1] ?? '');
    if (seconds == null || !seconds.isFinite || seconds <= 0) return input;
    final key = _LocalHls._renditionKeyFor(disk._playlist ?? _master);
    final meta = _PlaylistSegmentMeta(
      renditionKey: key,
      sequence: clip.number,
      durationUs: (seconds * Duration.microsecondsPerSecond).round(),
      mediaStartUs: 0,
      discontinuity: _flv?._discontinuities.contains(clip.number) == true,
    );
    return _observeResponse(input, item.bytes, observerGeneration, _LocalHls._tapLimit,
        (bytes) {
      if (disk.generation != diskGeneration) return;
      _notifySegment(observerGeneration, meta, entry, bytes,
          init == null ? 'video/mp2t' : 'video/mp4', localInit: init);
    });
  }
}
