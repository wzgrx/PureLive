part of 'danmaku_overlay.dart';

/// A complete animation, or one explicit still fallback. Reservations stay
/// charged through cache eviction until the last recorded picture releases it.
final class _EmoteFrames {
  new(this.frames, List<int> durations, {required this.allocation, this.repetitions = -1})
    : frameDurationsMs = [
        for (final duration in durations)
          if (duration > 0) duration else 100,
      ] {
    totalDurationMs = frameDurationsMs.fold(0, (sum, duration) => sum + duration);
  }
  final List<ui.Image> frames;
  final List<int> frameDurationsMs;
  final int repetitions;
  final _EmoteAllocation allocation;
  late final int totalDurationMs;
  int _users = 0;
  bool _dropped = false;
  bool _freed = false;
  int get count => frames.length;
  bool get animated => count > 1;
  ui.Image get first => frames.first;
  bool get alive => !_freed;
  void retain() => _users++;
  void release() {
    if (_users > 0) _users--;
    if (_users == 0 && _dropped) dispose();
  }

  void drop() {
    _dropped = true;
    if (_users == 0) dispose();
  }

  ui.Image frameAtElapsed(int elapsedMs) {
    if (count == 1) return first;
    final elapsed = math.max(0, elapsedMs);
    if (repetitions >= 0 && elapsed >= totalDurationMs * (repetitions + 1)) return frames.last;
    var remaining = elapsed % totalDurationMs;
    for (var index = 0; index < count; index++) {
      if (remaining < frameDurationsMs[index]) return frames[index];
      remaining -= frameDurationsMs[index];
    }
    return frames.last;
  }

  void dispose() {
    if (_freed) return;
    _freed = true;
    for (final image in frames) {
      image.dispose();
    }
    frames.clear();
    allocation.release();
  }
}

final class _EmoteAllocation {
  new(this.pool, this.bytes, this.frames);
  final _EmotePool pool;
  final int bytes;
  final int frames;
  bool _released = false;
  void release() {
    if (_released) return;
    _released = true;
    pool.residentBytes -= bytes;
    pool.residentFrames -= frames;
  }
}

final class _EmoteJob {
  new(this.owner, this.load, this.work);
  final _EmoteImages owner;
  final _EmoteLoad load;
  final Future<_EmoteFrames?> Function() work;
  final Completer<_EmoteFrames?> result = Completer();
}

/// One aggregate bound for multiview as well as ordinary rooms. A native await
/// that cannot be cancelled keeps its decoder slot until actual cleanup.
final class _EmotePool {
  static const int maxBytes = 32 * 1024 * 1024;
  static const maxFrames = 320;
  static const maxActive = 2;
  static const maxQueued = 64;
  final Queue<_EmoteJob> _queue = Queue();
  final Set<_EmoteImages> _caches = {};
  int active = 0;
  int residentBytes = 0;
  int residentFrames = 0;
  Map<String, int> get snapshot => {
    'active': active,
    'queued': _queue.length,
    'bytes': residentBytes,
    'frames': residentFrames,
  };
  _EmoteAllocation? reserve(int bytes, int frames) {
    bool fits() => residentBytes + bytes <= maxBytes && residentFrames + frames <= maxFrames;
    while (!fits()) {
      var freed = false;
      for (final cache in _caches.toList()) {
        if (cache._evictUnused()) freed = true;
        if (fits()) break;
      }
      if (!freed) return null;
    }
    residentBytes += bytes;
    residentFrames += frames;
    return _EmoteAllocation(this, bytes, frames);
  }

  Future<_EmoteFrames?> submit(_EmoteImages owner, _EmoteLoad load, Future<_EmoteFrames?> Function() work) {
    if (_queue.length >= maxQueued || !load.active) return Future.value();
    final job = _EmoteJob(owner, load, work);
    _queue.add(job);
    _drain();
    return job.result.future;
  }

  void cancel(_EmoteImages owner) {
    for (final job in _queue.where((job) => identical(job.owner, owner)).toList()) {
      _queue.remove(job);
      job.result.complete();
    }
  }

  void _drain() {
    while (active < maxActive && _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      if (!job.load.active || job.owner._disposed) {
        job.result.complete();
        continue;
      }
      active++;
      unawaited(() async {
        try {
          job.result.complete(await job.work());
        } on Object {
          job.result.complete();
        } finally {
          active--;
          _drain();
        }
      }());
    }
  }
}

final class _EmoteLoad {
  bool active = true;
  Timer? timer;
  void cancel() {
    active = false;
    timer?.cancel();
  }
}

/// Decodes bounded complete sequences. Too many frames, an exhausted budget or
/// an oversized source degrades to a still or text, never a truncated loop.
final class _EmoteImages {
  new(this._onReady) {
    pool._caches.add(this);
  }
  static final _EmotePool pool = _EmotePool();
  static const capacity = 64;
  static const int maxEncodedBytes = 4 * 1024 * 1024;
  static const maxFrames = 128;
  static const int maxIntrinsicPixels = 4 * 1024 * 1024;
  static const maxDimension = 4096;
  static const height = 96;
  static const width = 384;
  static const loadTimeout = Duration(seconds: 10);
  final VoidCallback _onReady;
  final LinkedHashMap<String, _EmoteFrames?> _done = LinkedHashMap();
  final Map<String, _EmoteLoad> _loading = {};
  bool _disposed = false;
  final LinkedHashMap<String, DateTime> _failedUntil = LinkedHashMap();
  static String _keyOf(ChatEmoteSegment emote) => '${emote.asset}\u0000${emote.url}';
  ui.Image? imageOf(ChatSegment emote) => framesOf(emote)?.first;
  _EmoteFrames? framesOf(ChatSegment emote) {
    if (emote is! ChatEmoteSegment) return null;
    final key = _keyOf(emote);
    if (!_done.containsKey(key)) return null;
    final frames = _done.remove(key);
    _done[key] = frames; // Keep failed entries too: no per-frame retry loop.
    return frames;
  }

  bool ready(List<ChatSegment> segments) {
    var ready = true;
    for (final segment in segments) {
      if (segment is! ChatEmoteSegment || (segment.asset.isEmpty && segment.url.isEmpty)) continue;
      final key = _keyOf(segment);
      final failedUntil = _failedUntil[key];
      if (_done.containsKey(key)) {
        if (_done[key] != null || (failedUntil != null && DateTime.now().isBefore(failedUntil))) continue;
        _done.remove(key);
      }
      if (failedUntil != null && DateTime.now().isBefore(failedUntil)) continue;
      _failedUntil.remove(key);
      ready = false;
      if (_loading.containsKey(key)) continue;
      final load = _loading[key] = _EmoteLoad();
      load.timer = Timer(loadTimeout, () {
        load.cancel();
        _finish(key, load, null);
      });
      unawaited(pool.submit(this, load, () => _decode(segment, load)).then((frames) => _finish(key, load, frames)));
    }
    return ready;
  }

  void _finish(String key, _EmoteLoad load, _EmoteFrames? frames) {
    if (_disposed || !identical(_loading[key], load)) {
      frames?.dispose();
      return;
    }
    _loading.remove(key);
    load.cancel();
    _done[key] = frames;
    if (frames == null) {
      _failedUntil.remove(key);
      _failedUntil[key] = DateTime.now().add(const Duration(seconds: 30));
      while (_failedUntil.length > 256) {
        _failedUntil.remove(_failedUntil.keys.first);
      }
    }
    while (_done.length > capacity) {
      _done.remove(_done.keys.first)?.drop();
    }
    _onReady();
  }

  bool _evictUnused() {
    for (final key in _done.keys.toList()) {
      final frames = _done[key];
      if (frames == null || frames._users != 0) continue;
      _done.remove(key)?.drop();
      return true;
    }
    return false;
  }

  Future<Uint8List?> _bytesOf(ChatEmoteSegment emote, _EmoteLoad load) async {
    if (emote.asset.isNotEmpty) {
      try {
        final asset = await rootBundle.load(emote.asset);
        if (!load.active) return null;
        if (asset.lengthInBytes <= maxEncodedBytes) {
          return asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes);
        }
      } on Object {
        /* A missing bundled picture retains its network fallback. */
      }
    }
    if (!load.active || emote.url.isEmpty) return null;
    final manager = AppImageCache.manager;
    if (manager == null) return null;
    try {
      var info = await manager.getFileFromCache(emote.url);
      if (!load.active) return null;
      info ??= await manager.downloadFile(
        emote.url,
        authHeaders: {...?networkImageHeaders(emote.url), imageDownloadLimitHeader: '$maxEncodedBytes'},
      );
      if (!load.active || await info.file.length() > maxEncodedBytes) return null;
      final bytes = await info.file.readAsBytes();
      return load.active && bytes.length <= maxEncodedBytes ? bytes : null;
    } on Object {
      return null;
    }
  }

  Future<_EmoteFrames?> _decode(ChatEmoteSegment emote, _EmoteLoad load) async {
    final bytes = await _bytesOf(emote, load);
    if (bytes == null || bytes.isEmpty || !load.active) return null;
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    _EmoteAllocation? allocation;
    final images = <ui.Image>[];
    final durations = <int>[];
    var transferred = false;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      if (!load.active) return null;
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (!load.active) return null;
      final sourceWidth = descriptor.width;
      final sourceHeight = descriptor.height;
      if (sourceWidth <= 0 ||
          sourceHeight <= 0 ||
          sourceWidth > maxDimension ||
          sourceHeight > maxDimension ||
          sourceWidth * sourceHeight > maxIntrinsicPixels) {
        return null;
      }
      final scale = math.min(1, math.min(width / sourceWidth, height / sourceHeight));
      final targetWidth = math.max(1, (sourceWidth * scale).round());
      final targetHeight = math.max(1, (sourceHeight * scale).round());
      codec = await descriptor.instantiateCodec(targetWidth: targetWidth, targetHeight: targetHeight);
      if (!load.active) return null;
      var count = codec.frameCount <= maxFrames ? codec.frameCount : 1;
      if (count < 1) return null;
      final frameBytes = targetWidth * targetHeight * 4;
      allocation = pool.reserve(frameBytes * count, count);
      if (allocation == null && count > 1) {
        count = 1;
        allocation = pool.reserve(frameBytes, 1);
      }
      if (allocation == null) return null;
      for (var index = 0; index < count; index++) {
        final frame = await codec.getNextFrame();
        if (!load.active) {
          frame.image.dispose();
          return null;
        }
        images.add(frame.image);
        durations.add(frame.duration.inMilliseconds);
      }
      final result = _EmoteFrames(images, durations, repetitions: codec.repetitionCount, allocation: allocation);
      transferred = true;
      return result;
    } on Object {
      return null;
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
      if (!transferred) {
        for (final image in images) {
          image.dispose();
        }
        allocation?.release();
      }
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    pool._caches.remove(this);
    for (final load in _loading.values) {
      load.cancel();
    }
    _loading.clear();
    pool.cancel(this);
    for (final frames in _done.values) {
      frames?.drop();
    }
    _done.clear();
  }
}
