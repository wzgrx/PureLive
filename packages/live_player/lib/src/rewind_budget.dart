import 'dart:async';

/// Storage state for one current media open; no paths or source URLs escape.
enum RewindStorageMode {
  /// Disk caching has not been requested (or this source is on demand).
  memory,

  /// New packets are being retained on disk.
  disk,

  /// The disk budget was reached; new packets use bounded memory instead.
  limited,

  /// The native disk cache could not be confirmed.
  unavailable,
}

/// Watches mpv's actual disk allocation, not its packet metadata limit.
/// Disabling cache-on-disk stops future disk writes without reloading media;
/// the existing file is unlinked and retained until this media is unloaded.
/// This is a sampled budget: one in-flight sample/write may exceed the target.
final class RewindDiskBudget {
  /// Creates a per-engine watcher. The reads and writes stay on the native
  /// asynchronous command path, so the UI and cancellation stay responsive.
  new({required this.read, required this.setDisk, required this.limitBytes});

  /// Reads demuxer-cache-state/file-cache-bytes (missing before initialization).
  final Future<String> Function() read;

  /// Changes cache-on-disk for this open only.
  final Future<void> Function(bool enabled) setDisk;

  /// Target allocation before further disk caching is disabled.
  final int limitBytes;

  /// Confirmed mode of the current open.
  RewindStorageMode mode = RewindStorageMode.memory;

  /// Last confirmed byte count. Retained after the disk budget is reached.
  int bytes = 0;
  Timer? _timer;
  int _generation = 0;
  bool _reading = false;
  int _missing = 0;

  /// Invalidates all pending samples, including those from the previous room.
  void reset() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _missing = 0;
    bytes = 0;
    mode = RewindStorageMode.memory;
  }

  /// Called after a live open configured cache-on-disk. A fresh timer belongs
  /// only to that open; pause does not stop disk accounting.
  void start() {
    reset();
    mode = RewindStorageMode.disk;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(sample()));
  }

  /// Performs at most one native query. Three absent samples indicate an
  /// unsupported/failed cache, rather than a fictitious zero-byte disk cache.
  Future<void> sample() async {
    if (_reading || mode != RewindStorageMode.disk) return;
    _reading = true;
    final generation = _generation;
    try {
      String raw;
      try {
        raw = await read().timeout(const Duration(seconds: 3));
      } on Object {
        raw = '';
      }
      if (generation != _generation || mode != RewindStorageMode.disk) return;
      final value = int.tryParse(raw);
      if (value != null && value >= 0) {
        bytes = value;
        _missing = 0;
        // Reserve headroom for the next sample; this is not a native hard cap.
        final reserve = (limitBytes ~/ 16).clamp(1024 * 1024, 64 * 1024 * 1024);
        if (value < limitBytes - reserve) return;
        mode = RewindStorageMode.limited;
      } else {
        if (++_missing < 3) return;
        mode = RewindStorageMode.unavailable;
      }
      _timer?.cancel();
      _timer = null;
      try {
        await setDisk(false);
      } on Object {
        // A failure is visible; do not silently claim that disk writes stopped.
        if (generation == _generation) mode = RewindStorageMode.unavailable;
      }
    } finally {
      _reading = false;
    }
  }
}
