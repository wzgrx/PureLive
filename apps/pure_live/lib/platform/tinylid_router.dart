import 'dart:collection';
import 'dart:typed_data';

import 'package:pure_live/platform/offline_tinyasr_ffi.dart';

/// Lifecycle of a speech-only language probe.
enum TinyLidRouterState {
  /// Waiting for speech.
  idle,

  /// Collecting evidence.
  probing,

  /// A language won the vote.
  locked,

  /// The speech budget expired.
  fallbackLocked,

  /// Speech input is disabled.
  closed,
}

/// One timestamped Silero speech segment.
final class TinyLidSpeechChunk {
  /// Wraps a segment that remains unchanged through replay.
  const new({required this.pcm, required this.mediaStartUs, required this.durationUs});

  /// Mono 16 kHz speech.
  final Float32List pcm;

  /// Original media position.
  final int mediaStartUs;

  /// Speech duration in microseconds.
  final int durationUs;

  TinyLidSpeechChunk _tail(int maxSamples) {
    if (maxSamples <= 0 || pcm.length <= maxSamples) return this;
    final trimmedSamples = pcm.length - maxSamples;
    final trimmedUs = trimmedSamples * 1000000 ~/ 16000;
    return TinyLidSpeechChunk(
      pcm: pcm.sublist(trimmedSamples),
      mediaStartUs: mediaStartUs + trimmedUs,
      durationUs: (durationUs - trimmedUs).clamp(0, durationUs),
    );
  }
}

/// Routing result for a single input chunk.
final class TinyLidDecision {
  const new _(this.state, this.lockedLanguage, this.confidence, this.replayChunks);

  /// State after processing this input.
  final TinyLidRouterState state;

  /// Language code, auto for fallback, or null before lock.
  final String? lockedLanguage;

  /// Winning probability at lock.
  final double confidence;

  /// Buffered speech returned only on the transition to a lock.
  final List<TinyLidSpeechChunk> replayChunks;
}

/// Votes over growing speech windows without running another VAD.
final class TinyLidRouter {
  /// Configures the speech probe and its bounded replay history.
  new({
    required this._predictor,
    required List<String> candidates,
    int maxReplaySamples = 160000,
    int minWindowSamples = 24000,
    double multiWindowThreshold = 0.72,
    double singleWindowHighThreshold = 0.90,
    double minTop2Margin = 0.20,
    int requiredConsecutiveVotes = 2,
    int maxProbeSpeechUs = 10000000,
  }) : _candidates = List.unmodifiable(candidates),
       _maxReplay = maxReplaySamples,
       _minWindow = minWindowSamples,
       _multi = multiWindowThreshold,
       _high = singleWindowHighThreshold,
       _margin = minTop2Margin,
       _required = requiredConsecutiveVotes,
       _timeout = maxProbeSpeechUs;

  final TinyLidPrediction? Function(Float32List, List<String>) _predictor;
  final List<String> _candidates;
  final int _maxReplay;
  final int _minWindow;
  final int _required;
  final int _timeout;
  final double _multi;
  final double _high;
  final double _margin;
  final _chunks = Queue<TinyLidSpeechChunk>();
  var _samples = 0;
  var _duration = 0;
  var _votes = 0;
  String? _last;
  TinyLidRouterState _state = TinyLidRouterState.idle;
  String? _language;
  var _confidence = 0.0;

  /// Current probe status.
  TinyLidRouterState get state => _state;

  TinyLidDecision _decision([List<TinyLidSpeechChunk> replay = const []]) =>
      TinyLidDecision._(_state, _language, _confidence, replay);

  /// Adds speech in media order and drains buffered chunks on first lock.
  TinyLidDecision addSpeech(TinyLidSpeechChunk chunk) {
    if (_state == TinyLidRouterState.closed || _language != null || chunk.pcm.isEmpty) return _decision();
    _state = TinyLidRouterState.probing;
    // Count all speech toward timeout, even when only the tail fits in replay.
    _duration += chunk.durationUs;
    final buffered = chunk._tail(_maxReplay);
    _chunks.add(buffered);
    _samples += buffered.pcm.length;
    while (_chunks.isNotEmpty && _samples > _maxReplay) {
      final excess = _samples - _maxReplay;
      final head = _chunks.removeFirst();
      if (head.pcm.length <= excess) {
        _samples -= head.pcm.length;
      } else {
        final trimmed = head._tail(head.pcm.length - excess);
        _chunks.addFirst(trimmed);
        _samples -= head.pcm.length - trimmed.pcm.length;
      }
    }
    if (_samples >= _minWindow) {
      final window = Float32List(_samples);
      var offset = 0;
      for (final part in _chunks) {
        window.setAll(offset, part.pcm);
        offset += part.pcm.length;
      }
      final prediction = _predictor(window, _candidates);
      final lang = prediction?.lang.trim() ?? '';
      if (prediction == null || lang.isEmpty || lang == 'other') {
        _votes = 0;
      } else {
        final probability = prediction.probability;
        _votes = probability >= _multi ? (lang == _last ? _votes + 1 : 1) : 0;
        _last = lang;
        final top = prediction.top;
        final decisive =
            _samples >= 40000 &&
            probability >= _high &&
            top.length >= 2 &&
            top.first.probability - top[1].probability >= _margin;
        if (decisive || _votes >= _required) {
          _state = TinyLidRouterState.locked;
          _language = lang;
          _confidence = probability;
        }
      }
    }
    if (_language == null) {
      if (_duration < _timeout) return _decision();
      _state = TinyLidRouterState.fallbackLocked;
      _language = 'auto';
    }
    final replay = _chunks.toList(growable: false);
    _clear();
    return _decision(replay);
  }

  void _clear() {
    _chunks.clear();
    _samples = _duration = _votes = 0;
    _last = null;
  }

  /// Starts a fresh probe.
  void reset() {
    _clear();
    _language = null;
    _confidence = 0;
    _state = TinyLidRouterState.idle;
  }

  /// Discards buffered speech and ignores incoming segments.
  void close() {
    reset();
    _state = TinyLidRouterState.closed;
  }
}
