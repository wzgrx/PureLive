import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Opt-in, zero-production-overhead JSONL QA trace recorder for long-soak
/// real-device subtitle & danmaku comparisons.
///
/// Strictly dormant unless `/storage/emulated/0/Android/data/com.mystyle.purelive/files/qa_trace.flag`
/// exists at room attach time; auto-closes after 65 minutes and uses a bounded
/// single serialized writer so playback and translation never block on disk I/O.
final class TranslationQaTraceRecorder {
  /// Creates an initially dormant recorder.
  new();

  static const String _androidFlagPath = '/storage/emulated/0/Android/data/com.mystyle.purelive/files/qa_trace.flag';
  static const String _androidOutPath = '/storage/emulated/0/Android/data/com.mystyle.purelive/files/qa_trace.jsonl';
  static const int _maxQueuedLines = 512;
  static const Duration _maxSessionDuration = Duration(minutes: 65);

  bool _enabled = false;
  bool _probing = false;
  DateTime? _startedAt;
  final Queue<String> _queue = Queue();
  bool _writing = false;
  IOSink? _sink;

  /// Whether trace recording is currently active.
  bool get isActive => _enabled;

  static ({String flag, String out})? _resolveTracePaths() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return (flag: _androidFlagPath, out: _androidOutPath);
    }
    final envDir = Platform.environment['PURELIVE_QA_TRACE_DIR']?.trim() ?? '';
    if (envDir.isEmpty) return null;
    final sep = Platform.pathSeparator;
    final base = envDir.endsWith(sep) ? envDir.substring(0, envDir.length - 1) : envDir;
    return (flag: '$base${sep}qa_trace.flag', out: '$base${sep}qa_trace.jsonl');
  }

  /// Asynchronously checks whether the opt-in QA flag exists; safe to call on room attach.
  Future<void> probeFlag() async {
    if (_probing || _enabled) return;
    final paths = _resolveTracePaths();
    if (paths == null) return;
    _probing = true;
    try {
      if (!File(paths.flag).existsSync()) return;
      final outFile = File(paths.out);
      outFile.parent.createSync(recursive: true);
      _sink = outFile.openWrite(mode: FileMode.append);
      _startedAt = DateTime.now();
      _enabled = true;
      record({'ev': 'qa_session_start', 'tsMs': DateTime.now().millisecondsSinceEpoch});
    } on Object {
      _enabled = false;
    } finally {
      _probing = false;
    }
  }

  /// Appends one structured JSON event if the opt-in QA flag is active.
  void record(Map<String, Object?> event) {
    if (!_enabled) return;
    final started = _startedAt;
    if (started != null && DateTime.now().difference(started) > _maxSessionDuration) {
      unawaited(close());
      return;
    }
    if (_queue.length >= _maxQueuedLines) {
      _queue.removeFirst();
    }
    _queue.addLast(jsonEncode(event));
    if (!_writing) {
      unawaited(_drain());
    }
  }

  Future<void> _drain() async {
    if (_writing) return;
    _writing = true;
    try {
      while (_enabled && _queue.isNotEmpty) {
        final sink = _sink;
        if (sink == null) break;
        final batch = StringBuffer();
        var count = 0;
        while (_queue.isNotEmpty && count < 32) {
          batch.writeln(_queue.removeFirst());
          count++;
        }
        sink.write(batch.toString());
        await sink.flush();
      }
    } on Object {
      _enabled = false;
    } finally {
      _writing = false;
    }
  }

  /// Flushes pending lines and closes the sink cleanly.
  Future<void> close() async {
    _enabled = false;
    _queue.clear();
    final sink = _sink;
    _sink = null;
    if (sink != null) {
      try {
        await sink.flush();
        await sink.close();
      } on Object {
        // Ignore teardown I/O error.
      }
    }
  }
}
