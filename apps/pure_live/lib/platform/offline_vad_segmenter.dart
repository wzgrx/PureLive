import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:live_translate/live_translate.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Decoded ASR transcript, detected language tag, and decode duration in microseconds.
typedef VadDecodeResult = ({String text, String lang, int decodeUs});

/// Growable PCM queue. Only growth copies existing samples.
final class Float32RingBuffer {
  /// Creates a ring buffer with initial [capacity] samples.
  new([int capacity = 4096]) : _data = Float32List(capacity);

  Float32List _data;
  int _head = 0;
  int _length = 0;

  /// Number of stored samples.
  int get length => _length;

  /// Whether no samples are stored.
  bool get isEmpty => length == 0;

  /// Whether at least one sample is stored.
  bool get isNotEmpty => length != 0;

  /// Appends `[start, end)` from [samples] to the tail of this ring buffer.
  void addAll(Float32List samples, [int start = 0, int? end]) {
    final count = RangeError.checkValidRange(start, end, samples.length) - start;
    if (count == 0) return;
    if (length + count > _data.length) {
      final grown = Float32List(math.max(length + count, _data.length * 2));
      _copyTo(grown, 0, length);
      _data = grown;
      _head = 0;
    }
    final tail = (_head + length) % _data.length;
    final first = math.min(count, _data.length - tail);
    _data
      ..setRange(tail, tail + first, samples, start)
      ..setRange(0, count - first, samples, start + first);
    _length += count;
  }

  /// Drops up to [count] samples from the head of the queue.
  void discardFirst(int count) {
    final drop = count.clamp(0, length);
    if (drop == 0) return;
    _head = (_head + drop) % _data.length;
    _length -= drop;
  }

  /// Retains only the most recent [count] samples.
  void keepLast(int count) => discardFirst(length - count);

  /// Empties all stored samples.
  void clear() => discardFirst(length);

  void _copyTo(Float32List out, int start, int count) {
    if (count == 0) return;
    final offset = (_head + start) % _data.length;
    final first = math.min(count, _data.length - offset);
    out
      ..setRange(0, first, _data, offset)
      ..setRange(first, count, _data);
  }

  /// Copies `[start, end)` into a contiguous [Float32List].
  Float32List toFloat32List([int start = 0, int? end]) {
    final out = Float32List(RangeError.checkValidRange(start, end, length) - start);
    _copyTo(out, start, out.length);
    return out;
  }
}

/// A finalized speech segment emitted by a [NeuralVadBackend].
@immutable
final class NeuralVadSegment {
  /// Creates a segment starting at sample offset [start] with PCM [samples].
  const new({required this.start, required this.samples});

  /// Starting sample offset relative to the stream origin.
  final int start;

  /// 16 kHz mono Float32 speech samples.
  final Float32List samples;
}

/// Minimal abstraction over a frame-oriented neural voice activity detector.
abstract interface class NeuralVadBackend {
  /// Exact frame size in samples expected by [acceptWaveform].
  int get windowSize;

  /// Feeds one [windowSize]-sample frame into the detector.
  void acceptWaveform(Float32List samples);

  /// Whether speech is currently active.
  bool isDetected();

  /// Whether no finalized speech segments are queued.
  bool isEmpty();

  /// Pops and returns the oldest queued finalized segment.
  NeuralVadSegment popSegment();

  /// Flushes any active speech into the output queue.
  void flush();

  /// Resets internal recurrent state and clears queued segments.
  void reset();

  /// Releases native detector resources.
  void free();
}

/// Concrete [NeuralVadBackend] backed by `sherpa_onnx.VoiceActivityDetector`.
final class SherpaNeuralVadBackend implements NeuralVadBackend {
  /// Wraps an initialized Sherpa voice activity detector.
  new(this._vad);

  final sherpa.VoiceActivityDetector _vad;

  @override
  int get windowSize => _vad.config.sileroVad.windowSize;

  @override
  void acceptWaveform(Float32List samples) => _vad.acceptWaveform(samples);

  @override
  bool isDetected() => _vad.isDetected();

  @override
  bool isEmpty() => _vad.isEmpty();

  @override
  NeuralVadSegment popSegment() {
    final seg = _vad.front();
    _vad.pop();
    return NeuralVadSegment(start: seg.start, samples: seg.samples);
  }

  @override
  void flush() => _vad.flush();

  @override
  void reset() => _vad.reset();

  @override
  void free() => _vad.free();
}

/// Yields complete VAD frames, retaining partial samples in [carry] across chunks.
/// Consume only through the current frame so a split can insert replay before the next frame.
Iterable<Float32List> vadWindows(Float32List samples, int size, Float32RingBuffer carry) sync* {
  var i = 0;
  while (i < samples.length) {
    final end = math.min(samples.length, i + size - carry.length);
    carry.addAll(samples, i, end);
    if (carry.length < size) break;
    final frame = carry.toFloat32List();
    carry.clear();
    yield frame;
    i = end;
  }
}

Float32List _concat(Float32List a, Float32List b) => Float32List(a.length + b.length)
  ..setAll(0, a)
  ..setAll(a.length, b);

/// Lightweight shadow VAD gate that pauses online Nemotron 0.6B decoding during
/// sustained silence/BGM while keeping a 640 ms pre-roll for instant wake-up.
final class ShadowVadSpeechGate {
  /// Creates a shadow gate backed by [vad] and [policy].
  new({required this.vad, required this.policy});

  /// Optional neural VAD backend (pass-through when null).
  final NeuralVadBackend? vad;

  /// Active VAD timing policy.
  final VadTuningConfig policy;

  static const int _preRollSamples = 10240;
  final _preRoll = Float32RingBuffer(_preRollSamples);
  final _carry = Float32RingBuffer(512);
  int _consecutiveNonSpeechSamples = 0;
  bool _paused = false;

  /// Whether streaming ASR decoding is currently paused due to sustained silence.
  bool get isPaused => _paused;

  /// Filters an incoming 16 kHz PCM chunk, returning `null` while paused on silence.
  Float32List? filterChunk(Float32List samples, {required bool hasActiveHypothesis}) {
    final backend = vad;
    if (backend == null) return samples;
    var speech = false;
    for (final frame in vadWindows(samples, backend.windowSize, _carry)) {
      backend.acceptWaveform(frame);
      final detected = backend.isDetected();
      speech |= detected;
      _consecutiveNonSpeechSamples = detected ? 0 : _consecutiveNonSpeechSamples + frame.length;
      while (!backend.isEmpty()) {
        backend.popSegment();
      }
    }
    _paused =
        !speech && !hasActiveHypothesis && _consecutiveNonSpeechSamples + _carry.length >= policy.shadowPauseSamples;
    if (_paused) {
      _preRoll
        ..keepLast(_preRollSamples - samples.length)
        ..addAll(samples, math.max(0, samples.length - _preRollSamples));
      return null;
    }
    if (_preRoll.isEmpty) return samples;
    final result = _concat(_preRoll.toFloat32List(), samples);
    _preRoll.clear();
    return result;
  }

  /// Resets silence tracking, pre-roll buffer, and neural VAD state.
  void reset() {
    vad?.reset();
    _preRoll.clear();
    _carry.clear();
    _consecutiveNonSpeechSamples = 0;
    _paused = false;
  }

  /// Releases the underlying neural VAD backend.
  void dispose() => vad?.free();
}

/// Structured output from a single [OfflineVadSegmenter] step.
final class VadStep {
  /// Partial and final captions in absolute 16 kHz samples within this media epoch.
  final emissions = <({String text, String lang, bool isFinal, int startSample, int sampleCount})>[];

  /// Whether an endpoint closed without emitting non-empty text.
  bool endpointEmpty = false;

  /// Cumulative ASR decode time in microseconds during this step.
  int decodeUs = 0;

  /// Count of ASR decode invocations during this step.
  int decodedSteps = 0;

  /// Appends a decoded caption result or marks an empty final endpoint.
  void emit(VadDecodeResult result, {bool isFinal = true, int startSample = 0, int sampleCount = 0}) {
    if (result.text.isEmpty) {
      endpointEmpty = isFinal;
    } else {
      emissions.add((
        text: result.text,
        lang: result.lang,
        isFinal: isFinal,
        startSample: startSample,
        sampleCount: sampleCount,
      ));
    }
  }
}

/// One 16 kHz stream, with shared preview, endpoint and hard-split ownership.
final class OfflineVadSegmenter {
  /// Creates a segmenter using [policy], [language], optional [neuralVad], and [decodeWindow].
  new({required this.policy, required this.language, required this.decodeWindow, this.neuralVad});

  /// Active VAD threshold and timing configuration.
  final VadTuningConfig policy;

  /// Effective ASR language code used for connector rules.
  final String language;

  /// Optional neural VAD backend (falls back to adaptive RMS when null).
  final NeuralVadBackend? neuralVad;

  /// Callback decoding a speech window into text and timing.
  final VadDecodeResult Function(Float32List samples, {bool? hardSplit, int? start}) decodeWindow;

  final _uttRing = Float32RingBuffer();
  final _vadCarry = Float32RingBuffer(512);
  int _epochSampleOffset = 0;
  int _abs(int localSample) => _epochSampleOffset + localSample;
  int _totalFedSamples = 0;
  int _lastCommittedEndSample = 0;
  int _samplesSincePreview = 0;
  int _trailingSilenceSamples = 0;
  int _speechRun = 0;
  int get _uttStartSample => _totalFedSamples - _uttRing.length;
  bool _inSpeech = false;
  double _noise = 0.008;
  String _lastPreviewText = '';
  ({Float32List samples, int start, int end, VadDecodeResult result})? _heldConnectorSegment;
  int? _graceEnd;
  late VadStep _step;

  VadDecodeResult _decode(Float32List samples, {bool? hardSplit, int? start}) {
    final result = decodeWindow(samples, hardSplit: hardSplit, start: start);
    _step.decodeUs += result.decodeUs;
    _step.decodedSteps++;
    return result;
  }

  /// Processes one 16 kHz mono Float32 PCM batch and returns any emitted captions.
  VadStep processAudio(Float32List samples) {
    _step = VadStep();
    final vad = neuralVad;
    for (final frame in vadWindows(samples, vad?.windowSize ?? 320, _vadCarry)) {
      _uttRing.addAll(frame);
      _totalFedSamples += frame.length;
      vad?.acceptWaveform(frame);
      final detected = vad?.isDetected() ?? _rmsSpeech(frame);
      _speechRun = detected ? _speechRun + 1 : 0;
      if (detected) _graceEnd = null;
      if (_speechRun >= (vad == null ? 2 : 1)) _inSpeech = true;
      // Retain the full 4096-sample pre-roll through Silero's onset confirmation delay.
      if (!_inSpeech) _uttRing.keepLast(policy.minFinalSamples + 6144);
      _samplesSincePreview += _inSpeech ? frame.length : 0;
      _trailingSilenceSamples = _inSpeech && !detected ? _trailingSilenceSamples + frame.length : 0;
      if (vad != null && !vad.isEmpty()) _drain(vad);
      if (_graceEnd != null && _totalFedSamples >= _graceEnd!) _emitHeld();
      if (!_inSpeech || _uttRing.length < policy.minFinalSamples) continue;
      final fast =
          _trailingSilenceSamples >= policy.punctFastSilenceSamples &&
          VadPolicy.endsWithTerminalPunctuation(_lastPreviewText);
      if (vad == null) {
        final limit = _connector(_lastPreviewText, _uttRing.length)
            ? policy.connectorGraceSamples
            : policy.trailingSilenceSamples;
        if (fast || _trailingSilenceSamples >= limit) {
          final trim = math.max(0, _trailingSilenceSamples - 2560);
          final end = math.max(policy.minFinalSamples, _uttRing.length - trim);
          final absStart = _abs(_uttStartSample);
          _step.emit(
            _decode(_uttRing.toFloat32List(0, end), hardSplit: false, start: absStart),
            startSample: absStart,
            sampleCount: end,
          );
          _boundary(false);
          _uttRing.clear();
        } else if (detected && _uttRing.length >= policy.maxSpeechSamples) {
          _split();
        }
        continue;
      }
      final ceiling = _uttRing.length >= policy.maxSpeechSamples + 8000;
      if (!fast) {
        if (ceiling) _split();
        continue;
      }
      vad.flush();
      if (ceiling && vad.isEmpty()) {
        _split();
      } else {
        _drain(vad, forced: ceiling);
      }
    }
    if (_graceEnd != null && _totalFedSamples + _vadCarry.length >= _graceEnd!) _emitHeld();
    if (_inSpeech &&
        _samplesSincePreview >= policy.previewStepSamples &&
        _step.decodedSteps == 0 &&
        !_step.endpointEmpty) {
      _samplesSincePreview = 0;
      final preview = _uttRing.toFloat32List(math.max(0, _uttRing.length - policy.maxSpeechSamples));
      final held = _heldConnectorSegment;
      final result = _decode(held == null ? preview : _concat(held.samples, preview));
      if (result.text.isNotEmpty && result.text != _lastPreviewText) {
        _lastPreviewText = result.text;
        final previewStart = held?.start ?? _abs(_totalFedSamples - preview.length);
        final previewSpan = math.max(1, _abs(_totalFedSamples) - previewStart);
        _step.emit(result, isFinal: false, startSample: previewStart, sampleCount: previewSpan);
      }
    }
    return _step;
  }

  bool _connector(String text, int length) =>
      length < policy.maxSpeechSamples - 16000 && VadPolicy.endsWithDanglingConnector(text, language: language);

  void _emitHeld() {
    final held = _heldConnectorSegment;
    if (held != null) _step.emit(held.result, startSample: held.start, sampleCount: held.end - held.start);
    _heldConnectorSegment = null;
    _graceEnd = null;
  }

  void _commit(Float32List samples, {required bool hard, required int sampleCount, int? start}) {
    final held = _heldConnectorSegment;
    final mergedSamples = held != null ? _concat(held.samples, samples) : samples;
    final effectiveStart = held?.start ?? start;
    final effectiveEnd = start != null && sampleCount > 0
        ? start + sampleCount
        : (effectiveStart ?? 0) + mergedSamples.length;
    final result = _decode(mergedSamples, hardSplit: hard, start: effectiveStart);
    if (result.text.isEmpty && held != null) return _emitHeld();
    _heldConnectorSegment = null;
    _graceEnd = null;
    if (effectiveStart != null && !hard && _connector(result.text, mergedSamples.length)) {
      _heldConnectorSegment = (samples: mergedSamples, start: effectiveStart, end: effectiveEnd, result: result);
      _graceEnd = _totalFedSamples + (policy.connectorGraceExtraSec * 16000).round();
    } else {
      _step.emit(
        result,
        startSample: effectiveStart ?? 0,
        sampleCount: math.max(1, effectiveEnd - (effectiveStart ?? 0)),
      );
    }
  }

  void _boundary(bool active) {
    _inSpeech = active;
    _speechRun = _trailingSilenceSamples = _samplesSincePreview = 0;
    _lastPreviewText = '';
  }

  void _drain(NeuralVadBackend vad, {bool forced = false, int? realEndLocal}) {
    while (!vad.isEmpty()) {
      final seg = vad.popSegment();
      final length = realEndLocal == null
          ? seg.samples.length
          : (realEndLocal - seg.start).clamp(0, seg.samples.length);
      final segEnd = seg.start + length;
      final base = _uttStartSample;
      final lo = math.max(_lastCommittedEndSample, math.max(base, seg.start - 4096));
      final short = length < policy.minFinalSamples;
      final preRoll = !short && lo < seg.start && seg.start <= _totalFedSamples
          ? _uttRing.toFloat32List(lo - base, seg.start - base)
          : null;
      // Held and rejected segments also own their audio on this detector timeline.
      _lastCommittedEndSample = math.max(_lastCommittedEndSample, segEnd);
      _uttRing.discardFirst(segEnd - base);
      _boundary(vad.isDetected());
      if (short) {
        if (vad.isEmpty() && !_inSpeech) {
          _uttRing.clear();
          _emitHeld();
          _step.endpointEmpty = _step.emissions.isEmpty;
        }
        continue;
      }
      final hard = forced || length >= policy.maxSpeechSamples - 4 * vad.windowSize;
      final localStart = preRoll == null ? seg.start : lo;
      final absStart = _abs(localStart);
      final span = segEnd - localStart;
      final speech = length == seg.samples.length ? seg.samples : Float32List.sublistView(seg.samples, 0, length);
      _commit(preRoll == null ? speech : _concat(preRoll, speech), hard: hard, start: absStart, sampleCount: span);
      if (_inSpeech) {
        _samplesSincePreview = _uttRing.length;
        _graceEnd = null;
      }
    }
  }

  bool _rmsSpeech(Float32List frame) {
    var energy = 0.0;
    var high = 0.0;
    var prev = frame.first;
    for (final s in frame) {
      energy += s * s;
      high += (s - prev) * (s - prev);
      prev = s;
    }
    final rms = math.sqrt(energy / frame.length);
    if (rms >= math.max(0.011, _noise * 2.25) && (high >= energy * 0.0196 || rms >= 0.045)) return true;
    _noise = (_noise + (rms < _noise ? 0.08 : 0.015) * (rms - _noise)).clamp(0.004, 0.055);
    return false;
  }

  void _split() {
    final samples = _uttRing.toFloat32List();
    var cut = samples.length;
    var best = double.infinity;
    for (var i = samples.length - math.min<int>(samples.length ~/ 3, 32000); i + 640 <= samples.length; i += 160) {
      var energy = 0.0;
      for (var j = i; j < i + 640; j++) {
        energy += samples[j] * samples[j];
      }
      if (energy <= best) {
        best = energy;
        cut = i + 320;
      }
    }
    final localStart = _uttStartSample;
    final absStart = _abs(localStart);
    _commit(Float32List.sublistView(samples, 0, cut), hard: true, start: absStart, sampleCount: cut);
    final vad = neuralVad;
    if (vad == null) {
      _boundary(true);
      _uttRing.discardFirst(cut);
      return;
    }
    _epochSampleOffset += localStart + cut;
    vad.reset();
    _lastCommittedEndSample = 0;
    // vadWindows clears the current frame before yielding. Replay precedes all unread input.
    assert(_vadCarry.isEmpty, 'Split must occur at a frame boundary');
    final carry = Float32List.sublistView(samples, cut);
    vadWindows(carry, vad.windowSize, _vadCarry).forEach(vad.acceptWaveform);
    _boundary(vad.isDetected());
    _totalFedSamples = carry.length - _vadCarry.length;
    _uttRing
      ..clear()
      ..addAll(carry, 0, _totalFedSamples);
    if (!_inSpeech) _uttRing.keepLast(policy.minFinalSamples + 6144);
  }

  /// Flushes any remaining speech at end-of-stream and resets state.
  VadStep flush() {
    _step = VadStep();
    final vad = neuralVad;
    if (vad != null) {
      final realEndLocal = _totalFedSamples + _vadCarry.length;
      if (_vadCarry.isNotEmpty) vad.acceptWaveform(Float32List(vad.windowSize)..setAll(0, _vadCarry.toFloat32List()));
      vad.flush();
      _drain(vad, realEndLocal: realEndLocal);
    } else if (_inSpeech) {
      final absStart = _abs(_uttStartSample);
      _uttRing.addAll(_vadCarry.toFloat32List());
      if (_uttRing.length >= policy.minFinalSamples) {
        _step.emit(
          _decode(_uttRing.toFloat32List(), hardSplit: false, start: absStart),
          startSample: absStart,
          sampleCount: _uttRing.length,
        );
      }
    }
    return _clear(flush: true);
  }

  /// Resets speech buffers and emits any held dangling connector segment.
  VadStep reset() => _clear(flush: false);

  /// Drops session state without releasing a held caption to the next worker lease.
  void discard() {
    _heldConnectorSegment = null;
    _noise = 0.008;
    _clear(flush: false);
  }

  VadStep _clear({required bool flush}) {
    if (!flush) _step = VadStep();
    _emitHeld();
    _boundary(false);
    _epochSampleOffset = 0;
    _totalFedSamples = 0;
    _lastCommittedEndSample = 0;
    _uttRing.clear();
    _vadCarry.clear();
    neuralVad?.reset();
    _step.endpointEmpty = flush && _step.emissions.isEmpty;
    return _step;
  }

  /// Releases the underlying neural VAD backend.
  void dispose() => neuralVad?.free();
}
