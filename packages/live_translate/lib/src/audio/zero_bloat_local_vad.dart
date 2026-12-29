import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/src/contracts/audio_contracts.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Output of one [ZeroBloatLocalVad] analysis frame.
final class VadDecision {
  /// Creates a VAD analysis decision.
  const new({
    required this.isSpeech,
    required this.rmsEnergy,
    required this.dbfs,
    required this.zeroCrossingRate,
    required this.speechProbability,
    required this.consecutiveSilenceUs,
    required this.isEndOfSpeech,
    this.isEvaluated = true,
  });

  /// Whether speech is currently active (including hangover).
  final bool isSpeech;

  /// Linear RMS amplitude in `[0, 1]`.
  final double rmsEnergy;

  /// Loudness in dBFS.
  final double dbfs;

  /// Zero-crossing rate normalized to a 16 kHz sample rate.
  final double zeroCrossingRate;

  /// Heuristic speech probability in `[0, 1]`.
  final double speechProbability;

  /// Trailing silence duration in microseconds.
  final int consecutiveSilenceUs;

  /// Whether this frame crossed the end-of-speech silence boundary.
  final bool isEndOfSpeech;

  /// Whether the input frame was evaluated.
  final bool isEvaluated;
}

/// Pure-Dart energy + zero-crossing-rate (ZCR) lightweight VAD for `PureLive Standard`.
///
/// Ships with strictly 0 ONNX / 0 native binary overhead. Evaluates only
/// uncompressed PCM frames (`pcmS16le` / `pcmF32`) and resets cleanly on gaps,
/// discontinuities, and epoch transitions.
final class ZeroBloatLocalVad {
  /// Creates a zero-bloat pure-Dart VAD instance.
  new({
    this.level = SilenceGateLevel.standard,
    this.onsetFrames = 2,
    int? onsetDurationUs,
    this.hangoverUs = 360000,
    this.endOfSpeechSilenceUs = 600000,
  }) : onsetDurationUs = onsetDurationUs ?? onsetFrames * 20000;

  /// Creates a low-latency VAD tuned for real-time livestream speech segmentation,
  /// cutting speech-end detection wait by ~280 ms.
  factory lowLatency({SilenceGateLevel level = SilenceGateLevel.standard}) =>
      ZeroBloatLocalVad(level: level, onsetFrames: 1, hangoverUs: 180000, endOfSpeechSilenceUs: 320000);

  /// Strictness level controlling RMS and ZCR thresholds.
  final SilenceGateLevel level;

  /// Consecutive candidate speech frames sufficient for onset.
  final int onsetFrames;

  /// Candidate speech duration that can trigger onset before [onsetFrames].
  final int onsetDurationUs;

  /// Hangover duration in microseconds keeping speech active over brief pauses.
  final int hangoverUs;

  /// Trailing silence duration in microseconds triggering [VadDecision.isEndOfSpeech].
  final int endOfSpeechSilenceUs;

  double _noiseFloorRms = 0.004;
  int _consecutiveSpeechCandidate = 0;
  int _consecutiveSpeechUs = 0;
  int _consecutiveSilenceUs = 0;
  bool _inSpeech = false;
  bool _hasSpeechSinceLastEnd = false;
  TranslationEpoch? _lastEpoch;

  /// Current adaptive noise floor RMS estimate.
  double get noiseFloorRms => _noiseFloorRms;

  /// Whether the VAD is currently in speech state.
  bool get isInSpeech => _inSpeech;

  /// Accumulated trailing silence duration in microseconds.
  int get consecutiveSilenceUs => _consecutiveSilenceUs;

  /// Returns `true` only for uncompressed PCM frames this VAD can evaluate.
  static bool canEvaluate(TimedAudioFrame frame) =>
      frame.format.encoding == AudioEncoding.pcmS16le || frame.format.encoding == AudioEncoding.pcmF32;

  /// Resets noise floor and speech state.
  void reset() {
    _noiseFloorRms = 0.004;
    _consecutiveSpeechCandidate = 0;
    _consecutiveSpeechUs = 0;
    _consecutiveSilenceUs = 0;
    _inSpeech = false;
    _hasSpeechSinceLastEnd = false;
  }

  /// Resets speech/hangover state on upstream [AudioGap]s.
  void onGap(AudioGap gap) {
    _consecutiveSpeechCandidate = 0;
    _consecutiveSpeechUs = 0;
    _consecutiveSilenceUs = 0;
    _inSpeech = false;
    _hasSpeechSinceLastEnd = false;
    _lastEpoch = gap.epoch;
  }

  /// Analyzes a decoded PCM [TimedAudioFrame], throwing [ArgumentError] on compressed frames.
  VadDecision processFrame(TimedAudioFrame frame) {
    if (!canEvaluate(frame)) {
      throw ArgumentError.value(
        frame.format.encoding,
        'frame.format.encoding',
        'ZeroBloatLocalVad requires decoded PCM (pcmS16le or pcmF32); '
            'never pass compressed ${frame.format.encoding.name} frames',
      );
    }
    if (frame.discontinuity || (_lastEpoch != null && _lastEpoch != frame.epoch)) {
      reset();
    }
    _lastEpoch = frame.epoch;

    if (frame.format.encoding == AudioEncoding.pcmF32) {
      return _processFloat32(
        frame.data,
        sampleRate: frame.format.sampleRate,
        channels: frame.format.channels,
        durationUs: frame.durationUs,
      );
    }
    return processPcm16(
      frame.data,
      sampleRate: frame.format.sampleRate,
      channels: frame.format.channels,
      durationUs: frame.durationUs,
    );
  }

  /// Analyzes raw signed 16-bit little-endian PCM bytes.
  VadDecision processPcm16(Uint8List pcmBytes, {int sampleRate = 16000, int channels = 1, int? durationUs}) {
    final stride = math.max<int>(1, channels);
    final totalSamples = pcmBytes.length ~/ 2;
    final frameCount = totalSamples ~/ stride;
    final effectiveDurationUs = durationUs ?? (sampleRate > 0 ? (frameCount * 1000000) ~/ sampleRate : 20000);
    if (frameCount <= 0) return _finalize(rms: 0, zcr: 0, durationUs: effectiveDurationUs);

    final view = ByteData.sublistView(pcmBytes);
    var sumSquares = 0.0;
    var zeroCrossings = 0;
    var prevSample = 0.0;

    for (var i = 0; i < frameCount; i++) {
      var sum = 0;
      for (var channel = 0; channel < stride; channel++) {
        sum += view.getInt16((i * stride + channel) * 2, Endian.little);
      }
      final normalized = sum / (stride * 32768.0);
      sumSquares += normalized * normalized;
      if (i > 0 && ((normalized >= 0 && prevSample < 0) || (normalized < 0 && prevSample >= 0))) {
        zeroCrossings++;
      }
      prevSample = normalized;
    }

    final rms = math.sqrt(sumSquares / frameCount);
    final zcr = _normalizedZcr(zeroCrossings, frameCount, sampleRate);
    return _finalize(rms: rms, zcr: zcr, durationUs: effectiveDurationUs);
  }

  VadDecision _processFloat32(Uint8List pcmBytes, {int sampleRate = 16000, int channels = 1, int? durationUs}) {
    final stride = math.max<int>(1, channels);
    final totalSamples = pcmBytes.length ~/ 4;
    final frameCount = totalSamples ~/ stride;
    final effectiveDurationUs = durationUs ?? (sampleRate > 0 ? (frameCount * 1000000) ~/ sampleRate : 20000);
    if (frameCount <= 0) return _finalize(rms: 0, zcr: 0, durationUs: effectiveDurationUs);

    final view = ByteData.sublistView(pcmBytes);
    var sumSquares = 0.0;
    var zeroCrossings = 0;
    var prevSample = 0.0;

    for (var i = 0; i < frameCount; i++) {
      var sum = 0.0;
      for (var channel = 0; channel < stride; channel++) {
        final sample = view.getFloat32((i * stride + channel) * 4, Endian.little);
        if (sample.isFinite) sum += sample.clamp(-1.0, 1.0);
      }
      final normalized = sum / stride;
      sumSquares += normalized * normalized;
      if (i > 0 && ((normalized >= 0 && prevSample < 0) || (normalized < 0 && prevSample >= 0))) {
        zeroCrossings++;
      }
      prevSample = normalized;
    }

    final rms = math.sqrt(sumSquares / frameCount);
    final zcr = _normalizedZcr(zeroCrossings, frameCount, sampleRate);
    return _finalize(rms: rms, zcr: zcr, durationUs: effectiveDurationUs);
  }

  static double _normalizedZcr(int zeroCrossings, int frameCount, int sampleRate) {
    final rawZcr = frameCount > 1 ? zeroCrossings / (frameCount - 1) : 0.0;
    return rawZcr * (sampleRate > 0 ? sampleRate / 16000.0 : 1.0);
  }

  VadDecision _finalize({required double rms, required double zcr, required int durationUs}) {
    final dbfs = rms <= 1e-9 ? -120.0 : 20.0 * (math.log(rms) / math.ln10);
    final minAbsRms = level == SilenceGateLevel.strict ? 0.022 : 0.012;
    final snrMultiplier = level == SilenceGateLevel.strict ? 2.6 : 1.9;
    final minZcr = level == SilenceGateLevel.strict ? 0.015 : 0.008;
    final maxZcr = level == SilenceGateLevel.strict ? 0.42 : 0.55;

    final energyThreshold = math.max(minAbsRms, _noiseFloorRms * snrMultiplier);
    final rawSpeech = rms >= energyThreshold && zcr >= minZcr && zcr <= maxZcr;

    if (!rawSpeech) {
      _noiseFloorRms = ((_noiseFloorRms * 0.96) + (rms * 0.04)).clamp(0.0005, 0.06);
    }

    var isEndOfSpeech = false;
    final safeDurationUs = math.max<int>(0, durationUs);
    if (rawSpeech) {
      _consecutiveSpeechCandidate++;
      _consecutiveSpeechUs += safeDurationUs;
      _consecutiveSilenceUs = 0;
      if (_consecutiveSpeechCandidate >= onsetFrames ||
          (onsetFrames > 1 && safeDurationUs > 0 && _consecutiveSpeechUs >= onsetDurationUs)) {
        _inSpeech = true;
        _hasSpeechSinceLastEnd = true;
      }
    } else {
      _consecutiveSpeechCandidate = 0;
      _consecutiveSpeechUs = 0;
      _consecutiveSilenceUs += safeDurationUs;
      if (_consecutiveSilenceUs >= hangoverUs) _inSpeech = false;
      if (_hasSpeechSinceLastEnd && !_inSpeech && _consecutiveSilenceUs >= endOfSpeechSilenceUs) {
        isEndOfSpeech = true;
        _hasSpeechSinceLastEnd = false;
      }
    }

    final snrRatio = energyThreshold > 0 ? (rms / energyThreshold) : 0.0;
    final prob = rawSpeech
        ? (0.55 + (snrRatio - 1.0).clamp(0.0, 2.0) * 0.22).clamp(0.0, 0.99)
        : (_inSpeech ? 0.45 : (snrRatio * 0.35).clamp(0.0, 0.35));

    return VadDecision(
      isSpeech: _inSpeech,
      rmsEnergy: rms,
      dbfs: dbfs,
      zeroCrossingRate: zcr,
      speechProbability: prob,
      consecutiveSilenceUs: _consecutiveSilenceUs,
      isEndOfSpeech: isEndOfSpeech,
    );
  }
}
