import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:live_translate/live_translate.dart';

int _nextNativeAacDecoderSessionId = 0;

/// Allocates a strictly monotonic positive session ID shared by all callers of
/// the native `pure_live/aac_pcm_decoder` channel (Android MediaCodec / iOS AudioToolbox).
int allocateNativeAacDecoderSessionId() => ++_nextNativeAacDecoderSessionId;

/// Persistent streaming desktop AAC -> 16 kHz mono Float32 PCM decoder backed by
/// a child `ffmpeg` process (used on Linux / Windows / macOS where Android's
/// hardware `MediaCodec` MethodChannel is unavailable).
final class DesktopFfmpegAacDecoder {
  /// Creates a decoder that emits decoded PCM chunks to [onPcm].
  new({required this.onPcm, this.onError, this.ffmpegExecutableOverride});

  /// Callback invoked with 16 kHz mono Float32 little-endian PCM bytes and media timestamp.
  final void Function(Uint8List pcmBytes, int mediaTsUs) onPcm;

  /// Optional error callback when `ffmpeg` cannot be started or exits unexpectedly.
  final void Function(String message)? onError;

  /// Optional explicit path to `ffmpeg` executable (useful for tests).
  final String? ffmpegExecutableOverride;

  Process? _proc;
  Process? _drainingProc;
  StreamSubscription<List<int>>? _stdoutSub;
  StreamSubscription<List<int>>? _stderrSub;
  Completer<void>? _stdoutDone;

  /// Completes when the current child's stdout ends or is detached.
  @visibleForTesting
  Future<void>? get stdoutDone => _stdoutDone?.future;

  final BytesBuilder _remainder = BytesBuilder(copy: false);
  int _procGen = 0;
  // Replacing a child invalidates its callbacks, but preserves frames queued after the seek.
  int _resetGen = 0;
  bool _closed = false;
  int _lastMediaTsUs = 0;
  int? _anchorMediaUs;
  int _emittedSamples = 0;
  int? _expectedInputEndUs;
  Future<void> _lifecycleChain = Future<void>.value();

  /// Exact `ffmpeg` CLI arguments converting streaming AAC into 80 Hz high-passed 16 kHz mono Float32 PCM.
  @visibleForTesting
  static const List<String> ffmpegArgs = [
    '-hide_banner',
    '-loglevel',
    'error',
    '-probesize',
    '32',
    '-analyzeduration',
    '0',
    '-fflags',
    '+nobuffer+discardcorrupt',
    '-flags',
    'low_delay',
    '-f',
    'aac',
    '-i',
    'pipe:0',
    '-af',
    'highpass=f=80',
    '-flush_packets',
    '1',
    '-f',
    'f32le',
    '-ac',
    '1',
    '-ar',
    '16000',
    'pipe:1',
  ];

  static const List<int> _adtsSampleRates = [
    96000,
    88200,
    64000,
    48000,
    44100,
    32000,
    24000,
    22050,
    16000,
    12000,
    11025,
    8000,
    7350,
  ];

  static bool _isAbsolutePath(String p) {
    if (p.isEmpty) return false;
    if (Platform.isWindows) {
      return RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(p) || p.startsWith(r'\\');
    }
    return p.startsWith('/');
  }

  static String _normalizeDir(String p) {
    final trimmed = p.trim().replaceAll(RegExp(r'^"+|"+$'), '');
    final sep = Platform.pathSeparator;
    var out = trimmed.replaceAll('/', sep).replaceAll(r'\', sep);
    while (out.length > 3 && out.endsWith(sep)) {
      out = out.substring(0, out.length - 1);
    }
    return Platform.isWindows ? out.toLowerCase() : out;
  }

  /// Resolves an available `ffmpeg` executable on desktop platforms using only
  /// explicit absolute paths and excluding the process current working directory
  /// to prevent untrusted binary planting.
  static Future<String?> resolveFfmpegPath() async {
    final exeName = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
    final sep = Platform.pathSeparator;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final cwdNorm = _normalizeDir(Directory.current.path);
    final candidates = <String>[
      '$exeDir$sep$exeName',
      '$exeDir${sep}bin$sep$exeName',
      '$exeDir${sep}data$sep$exeName',
      if (!Platform.isWindows) '/usr/local/bin/ffmpeg',
      if (!Platform.isWindows) '/usr/bin/ffmpeg',
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    final envPath = Platform.environment['PATH'] ?? Platform.environment['Path'] ?? '';
    final pathSep = Platform.isWindows ? ';' : ':';
    for (final rawDir in envPath.split(pathSep)) {
      final dir = rawDir.trim().replaceAll(RegExp(r'^"+|"+$'), '');
      if (dir.isEmpty || !_isAbsolutePath(dir)) continue;
      if (_normalizeDir(dir) == cwdNorm) continue;
      final candidate = '$dir$sep$exeName';
      if (File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _lifecycleChain = _lifecycleChain.then((_) async {
      try {
        completer.complete(await action());
      } on Object catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Ensures the streaming `ffmpeg` child process is running.
  Future<bool> ensureStarted() {
    final resetGen = _resetGen;
    return _serialize(() async => resetGen == _resetGen && await _ensureStartedSerialized(_procGen));
  }

  Future<bool> _ensureStartedSerialized(int expectedGen) async {
    if (_closed || expectedGen != _procGen) return false;
    if (_proc != null) return true;
    try {
      if (_drainingProc != null) {
        await _stopProcess(bumpGen: false);
      }
      final exe = ffmpegExecutableOverride ?? await resolveFfmpegPath();
      if (_closed || expectedGen != _procGen) return false;
      if (exe == null || exe.isEmpty) {
        onError?.call('本机未找到 ffmpeg，桌面端离线语音转写需要系统或内置 ffmpeg');
        return false;
      }
      final proc = await Process.start(exe, ffmpegArgs);
      if (_closed || expectedGen != _procGen) {
        try {
          proc.kill();
        } on Object {
          // Ignore stale child kill errors.
        }
        return false;
      }
      final stdoutDone = Completer<void>();
      _clearTimingState();
      _proc = proc;
      _stdoutDone = stdoutDone;
      _stdoutSub = proc.stdout.listen(
        (chunk) {
          if (_closed || expectedGen != _procGen || chunk.isEmpty) return;
          _remainder.add(chunk);
          final len = _remainder.length;
          // Emit strictly 4-byte-aligned Float32 samples (>= 1280 bytes = 20 ms).
          final aligned = len - (len % 4);
          if (aligned >= 1280) {
            final all = _remainder.takeBytes();
            if (aligned < all.length) {
              _remainder.add(all.sublist(aligned));
            }
            _emitPcm(all, aligned);
          }
        },
        onDone: () {
          if (!stdoutDone.isCompleted) stdoutDone.complete();
          if (!_closed && expectedGen == _procGen && identical(_proc, proc)) {
            _proc = null;
            _clearTimingState();
          }
        },
        onError: (_) {
          if (!stdoutDone.isCompleted) stdoutDone.complete();
        },
      );
      _stderrSub = proc.stderr.listen((_) {}, onError: (_) {});
      return true;
    } on Object catch (e) {
      onError?.call('启动桌面 AAC 解码进程失败：$e');
      return false;
    }
  }

  void _emitPcm(Uint8List bytes, int aligned) {
    final sampleCount = aligned ~/ 4;
    final chunkTsUs = (_anchorMediaUs ?? _lastMediaTsUs) + ((_emittedSamples * 1000000) ~/ 16000);
    _emittedSamples += sampleCount;
    onPcm(Uint8List.sublistView(bytes, 0, aligned), chunkTsUs);
  }

  /// Submits one AAC frame (ADTS or raw AAC) to the streaming `ffmpeg` stdin pipe.
  Future<void> addFrame(TimedAudioFrame frame) {
    if (_closed || frame.data.isEmpty) return Future<void>.value();
    final resetGen = _resetGen;
    final payload = frame.isRawAac ? _wrapAdts(frame) : frame.data;
    final tsUs = frame.mediaStartUs.us;
    return _serialize(() async {
      if (_closed || resetGen != _resetGen) return;
      var activeGen = _procGen;
      final expected = _expectedInputEndUs;
      final discontinuous = frame.discontinuity || (expected != null && (tsUs - expected).abs() > 150000);
      if (discontinuous && _proc != null) {
        await _stopProcess(bumpGen: true);
        if (_closed || resetGen != _resetGen) return;
        activeGen = _procGen;
      }
      if (_proc == null && !await _ensureStartedSerialized(activeGen)) return;
      final proc = _proc;
      if (_closed || activeGen != _procGen || proc == null) return;
      _lastMediaTsUs = tsUs;
      final frameDurUs = frame.durationUs > 0 ? frame.durationUs : 21333;
      _anchorMediaUs ??= tsUs;
      _expectedInputEndUs = tsUs + frameDurUs;
      try {
        proc.stdin.add(payload);
        await proc.stdin.flush().timeout(const Duration(milliseconds: 500));
      } on Object {
        // Broken or stalled pipe: terminate the stuck child and release subscriptions so teardown never hangs.
        if (identical(_proc, proc)) {
          await _stopProcess(bumpGen: false);
        } else {
          try {
            proc.kill();
          } on Object {
            // Ignore kill errors.
          }
        }
      }
    });
  }

  /// Drains all queued AAC input through `ffmpeg` until stdout EOF, flushing any
  /// remaining 4-byte-aligned Float32 tail samples before cleaning up the process.
  Future<void> finishInput({Duration timeout = const Duration(seconds: 2)}) {
    if (_closed) return Future<void>.value();
    final resetGen = _resetGen;
    return _serialize(() async {
      if (_closed || resetGen != _resetGen) return;
      final gen = _procGen;
      final proc = _proc;
      final stdoutDone = _stdoutDone;
      if (proc != null) {
        _proc = null;
        _drainingProc = proc;
        try {
          await proc.stdin.close().timeout(const Duration(milliseconds: 500));
        } on Object {
          // Ignore close errors.
        }
        if (stdoutDone != null && !stdoutDone.isCompleted) {
          try {
            await stdoutDone.future.timeout(timeout);
          } on Object {
            // Bounded wait prevents deadlocking on stuck decoder pipes.
          }
        }
      }
      if (_closed || gen != _procGen) {
        if (proc != null) {
          try {
            proc.kill();
          } on Object {
            // Ignore kill errors.
          }
        }
        if (identical(_drainingProc, proc)) _drainingProc = null;
        return;
      }
      final rem = _remainder.takeBytes();
      final aligned = rem.length - (rem.length % 4);
      if (aligned >= 4) {
        _emitPcm(rem, aligned);
      }
      await _stopProcess(bumpGen: true);
    });
  }

  void _interruptActiveProcesses() {
    final done = _stdoutDone;
    if (done != null && !done.isCompleted) done.complete();
    for (final p in <Process?>[_proc, _drainingProc]) {
      if (p == null) continue;
      try {
        p.kill();
      } on Object {
        // Ignore kill errors.
      }
    }
  }

  /// Resets the decoder pipeline cleanly on discontinuity/seek (discards buffered audio).
  Future<void> reset() {
    _resetGen++;
    _procGen++;
    _interruptActiveProcesses();
    return _serialize(() async {
      await _stopProcess(bumpGen: false);
      _remainder.clear();
    });
  }

  /// Permanently closes the decoder and kills any child `ffmpeg` process.
  Future<void> close() {
    _closed = true;
    _procGen++;
    _interruptActiveProcesses();
    return _serialize(() async {
      await _stopProcess(bumpGen: false);
      _remainder.clear();
    });
  }

  void _clearTimingState() {
    _remainder.clear();
    _anchorMediaUs = null;
    _emittedSamples = 0;
    _expectedInputEndUs = null;
  }

  Future<void> _stopProcess({required bool bumpGen}) async {
    if (bumpGen) _procGen++;
    _clearTimingState();
    final proc = _proc;
    final draining = _drainingProc;
    final stdoutDone = _stdoutDone;
    _proc = null;
    _drainingProc = null;
    _stdoutDone = null;
    if (stdoutDone != null && !stdoutDone.isCompleted) {
      stdoutDone.complete();
    }
    await _stdoutSub?.cancel();
    _stdoutSub = null;
    await _stderrSub?.cancel();
    _stderrSub = null;
    for (final p in <Process?>[proc, draining]) {
      if (p == null) continue;
      try {
        await p.stdin.close().timeout(const Duration(milliseconds: 250));
      } on Object {
        // Ignore close errors.
      }
      try {
        p.kill();
      } on Object {
        // Ignore kill errors.
      }
    }
  }

  static Uint8List _wrapAdts(TimedAudioFrame frame) {
    final data = frame.data;
    if (data.length >= 2 && data[0] == 0xFF && (data[1] & 0xF0) == 0xF0) return data;
    final srIdx = _adtsSampleRates.indexOf(frame.format.sampleRate);
    final freqIndex = srIdx >= 0 ? srIdx : 3; // Default 48 kHz.
    final channels = frame.format.channels.clamp(1, 7);
    final profile = ((frame.audioObjectType > 0 ? frame.audioObjectType : 2) - 1).clamp(0, 3);
    final frameLen = data.length + 7;
    final out = Uint8List(frameLen);
    out[0] = 0xFF;
    out[1] = 0xF1;
    out[2] = ((profile & 0x03) << 6) | ((freqIndex & 0x0F) << 2) | ((channels >> 2) & 0x01);
    out[3] = ((channels & 0x03) << 6) | ((frameLen >> 11) & 0x03);
    out[4] = (frameLen >> 3) & 0xFF;
    out[5] = ((frameLen & 0x07) << 5) | 0x1F;
    out[6] = 0xFC;
    out.setRange(7, frameLen, data);
    return out;
  }
}
