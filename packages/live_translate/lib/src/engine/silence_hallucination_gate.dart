import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/src/contracts/audio_contracts.dart';
import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Audio-layer decision from Layer 1 (energy) + Layer 2 (VAD & provider silence policy).
enum AudioGateAction {
  /// Forward frame to speech provider as active speech.
  forwardSpeech,

  /// Forward frame as silence context (required by streaming / E2E protocols).
  forwardSilenceContext,

  /// Emit explicit end-of-speech / chunk-flush boundary to provider.
  emitEndOfSpeech,

  /// Drop pure silence frame (saves bandwidth and prevents chunked Whisper hallucinations).
  dropSilence,
}

/// Output of audio frame inspection by [SilenceHallucinationGate].
final class AudioGateDecision {
  /// Creates an audio gate decision.
  const new({
    required this.action,
    required this.rms,
    required this.isSpeech,
    required this.consecutiveSilenceUs,
    required this.activeSpeechUs,
    this.isCompressedFrame = false,
  });

  /// Action to take for this audio frame.
  final AudioGateAction action;

  /// Computed RMS energy (`0.0` for compressed frames).
  final double rms;

  /// Whether this frame was classified as active speech.
  final bool isSpeech;

  /// Cumulative trailing silence duration in microseconds.
  final int consecutiveSilenceUs;

  /// Cumulative active speech duration in microseconds.
  final int activeSpeechUs;

  /// Whether the evaluated frame carried compressed audio rather than PCM.
  final bool isCompressedFrame;
}

/// Result of text-layer inspection (Layer 3 confidence + Layer 4 hallucination filter).
final class TextGateDecision {
  /// Creates a text gate decision.
  const new({required this.accepted, this.rejectionReason = '', this.shouldResetContext = false});

  /// Whether the candidate transcript passed all layers.
  final bool accepted;

  /// Structured rejection reason when [accepted] is false.
  final String rejectionReason;

  /// Whether repeated abnormal rejections suggest resetting hypothesis context.
  final bool shouldResetContext;
}

/// Four-layer silence hallucination defense driven by [SpeechCapabilities] and [SilenceGateLevel]:
/// 1. Audio energy / RMS + adaptive noise floor (PCM only)
/// 2. Independent VAD (external Silero/ZeroBloat VAD or built-in ZCR+energy VAD) + provider policy
/// 3. Model confidence (`noSpeechProb`, `avgLogProb`, `compressionRatio`)
/// 4. Weak hallucination phrase detection + repetition suppression
final class SilenceHallucinationGate {
  /// Creates a four-layer silence hallucination gate.
  new({
    this.level = SilenceGateLevel.standard,
    this.minSpeechDurationUs = 240000,
    this.endOfSpeechSilenceHoldUs = 550000,
    this.maxTrailingSilenceContextUs = 900000,
  });

  /// Active filtering strictness level.
  SilenceGateLevel level;

  /// Minimum active speech duration required before declaring an utterance.
  final int minSpeechDurationUs;

  /// Trailing silence duration required to emit end-of-speech.
  final int endOfSpeechSilenceHoldUs;

  /// Maximum trailing silence context forwarded after an utterance ends.
  final int maxTrailingSilenceContextUs;

  double _noiseFloorRms = 0.004;
  int _consecutiveSilenceUs = 0;
  int _activeSpeechUs = 0;
  bool _inUtterance = false;
  bool _endOfSpeechEmitted = false;
  int _recentSpeechWindowUs = 0;
  int _lastCommittedWindowSpeechUs = 0;
  int? _activeWindowStartUs;
  int _activeWindowEndUs = 0;
  int _activeWindowSpeechUs = 0;
  final List<({int startUs, int endUs, int speechUs})> _submittedWindows = [];
  static const int _maxSubmittedWindows = 16;

  String _lastNormalizedText = '';
  int _consecutiveRepeatCount = 0;
  int _consecutiveAbnormalCount = 0;

  static const Set<String> _weakHallucinationSignals = {
    '感谢观看',
    '感谢收看',
    '谢谢观看',
    '谢谢收看',
    '字幕由',
    '请不吝点赞',
    '订阅频道',
    'thank you for watching',
    'thanks for watching',
    'please subscribe',
    'subtitles by',
    'amara.org',
    'mbc 뉴스',
    '시청해 주셔서 감사합니다',
    '구독과 좋아요',
    'ご視聴ありがとうございました',
    'チャンネル登録',
    '字幕作成',
  };

  /// Resets all acoustic, window, and repetition state.
  void reset() {
    _noiseFloorRms = 0.004;
    _consecutiveSilenceUs = 0;
    _activeSpeechUs = 0;
    _inUtterance = false;
    _endOfSpeechEmitted = false;
    _recentSpeechWindowUs = 0;
    _lastCommittedWindowSpeechUs = 0;
    _activeWindowStartUs = null;
    _activeWindowEndUs = 0;
    _activeWindowSpeechUs = 0;
    _submittedWindows.clear();
    _lastNormalizedText = '';
    _consecutiveRepeatCount = 0;
    _consecutiveAbnormalCount = 0;
  }

  void _commitActiveWindowIfAny() {
    final startUs = _activeWindowStartUs;
    if (startUs == null || _activeWindowSpeechUs < minSpeechDurationUs) {
      _activeWindowStartUs = null;
      _activeWindowEndUs = 0;
      _activeWindowSpeechUs = 0;
      return;
    }
    _submittedWindows.add((startUs: startUs, endUs: _activeWindowEndUs, speechUs: _activeWindowSpeechUs));
    while (_submittedWindows.length > _maxSubmittedWindows) {
      _submittedWindows.removeAt(0);
    }
    _activeWindowStartUs = null;
    _activeWindowEndUs = 0;
    _activeWindowSpeechUs = 0;
  }

  int _findWindowSpeechUs(MediaTimeUs? segmentStartUs, MediaTimeUs? segmentEndUs) {
    var best = 0;
    const marginUs = 1500000;
    if (segmentStartUs != null) {
      final segStart = segmentStartUs.us;
      final segEnd = segmentEndUs?.us ?? (segStart + 1000000);
      if (_activeWindowStartUs != null &&
          _activeWindowEndUs + marginUs >= segStart &&
          _activeWindowStartUs! - marginUs <= segEnd) {
        best = math.max(best, _activeWindowSpeechUs);
      }
      for (final w in _submittedWindows) {
        if (w.endUs + marginUs >= segStart && w.startUs - marginUs <= segEnd) {
          best = math.max(best, w.speechUs);
        }
      }
      return best;
    }
    if (_activeWindowSpeechUs > 0) best = math.max(best, _activeWindowSpeechUs);
    if (_submittedWindows.isNotEmpty) best = math.max(best, _submittedWindows.first.speechUs);
    return best;
  }

  /// Explicitly consumes submitted speech evidence up to [upToEndUs] once a full
  /// multi-segment response batch has been evaluated.
  void consumeSpeechEvidence({MediaTimeUs? upToEndUs}) {
    _recentSpeechWindowUs = 0;
    _lastCommittedWindowSpeechUs = 0;
    if (upToEndUs == null) {
      if (_submittedWindows.isNotEmpty) _submittedWindows.removeAt(0);
      return;
    }
    const marginUs = 250000;
    _submittedWindows.removeWhere((w) => w.endUs <= upToEndUs.us + marginUs);
  }

  /// Evaluates Layers 1 & 2 for an incoming [TimedAudioFrame].
  AudioGateDecision evaluateAudio(
    TimedAudioFrame frame, {
    required SpeechCapabilities capabilities,
    bool? externalVadSpeech,
  }) {
    if (frame.discontinuity) reset();

    final isPcm = frame.format.encoding == AudioEncoding.pcmS16le || frame.format.encoding == AudioEncoding.pcmF32;

    if (!isPcm) {
      final speech =
          externalVadSpeech ??
          (capabilities.requiresContinuousAudio ||
              capabilities.silencePolicy != SilenceHandlingPolicy.dropSilenceChunks);
      if (speech) {
        _consecutiveSilenceUs = 0;
        _activeSpeechUs += frame.durationUs;
        _recentSpeechWindowUs += frame.durationUs;
        _lastCommittedWindowSpeechUs = _recentSpeechWindowUs;
        final frameStart = frame.mediaStartUs.us;
        final frameEnd = frameStart + frame.durationUs;
        _activeWindowStartUs ??= frameStart;
        if (frameEnd > _activeWindowEndUs) _activeWindowEndUs = frameEnd;
        _activeWindowSpeechUs += frame.durationUs;
        if (_activeSpeechUs >= minSpeechDurationUs) {
          _inUtterance = true;
          _endOfSpeechEmitted = false;
        }
        return AudioGateDecision(
          action: AudioGateAction.forwardSpeech,
          rms: 0,
          isSpeech: true,
          consecutiveSilenceUs: 0,
          activeSpeechUs: _activeSpeechUs,
          isCompressedFrame: true,
        );
      }
      return AudioGateDecision(
        action: AudioGateAction.dropSilence,
        rms: 0,
        isSpeech: false,
        consecutiveSilenceUs: _consecutiveSilenceUs,
        activeSpeechUs: _activeSpeechUs,
        isCompressedFrame: true,
      );
    }

    final rms = computeRms(frame.data, frame.format);
    final energyMultiplier = level == SilenceGateLevel.strict ? 3.2 : 2.2;
    final minAbsThreshold = level == SilenceGateLevel.strict ? 0.015 : 0.008;
    final threshold = math.max(minAbsThreshold, _noiseFloorRms * energyMultiplier);
    final energySpeech = rms >= threshold;

    final zcr = computeZeroCrossingRate(frame.data, frame.format);
    final builtInVadSpeech = energySpeech && zcr >= 0.005 && zcr <= 0.65;
    final isSpeech = externalVadSpeech != null
        ? (externalVadSpeech && (energySpeech || rms >= minAbsThreshold * 0.6))
        : builtInVadSpeech;

    if (isSpeech) {
      _consecutiveSilenceUs = 0;
      _activeSpeechUs += frame.durationUs;
      _recentSpeechWindowUs += frame.durationUs;
      _lastCommittedWindowSpeechUs = _recentSpeechWindowUs;
      final frameStart = frame.mediaStartUs.us;
      final frameEnd = frameStart + frame.durationUs;
      _activeWindowStartUs ??= frameStart;
      if (frameEnd > _activeWindowEndUs) _activeWindowEndUs = frameEnd;
      _activeWindowSpeechUs += frame.durationUs;
      if (_activeSpeechUs >= minSpeechDurationUs) {
        _inUtterance = true;
        _endOfSpeechEmitted = false;
      }
      return AudioGateDecision(
        action: AudioGateAction.forwardSpeech,
        rms: rms,
        isSpeech: true,
        consecutiveSilenceUs: 0,
        activeSpeechUs: _activeSpeechUs,
      );
    }

    _noiseFloorRms = (_noiseFloorRms * 0.95 + rms * 0.05).clamp(0.001, 0.05);
    _consecutiveSilenceUs += frame.durationUs;
    if (_consecutiveSilenceUs >= endOfSpeechSilenceHoldUs) {
      _activeSpeechUs = 0;
      _commitActiveWindowIfAny();
      if (_consecutiveSilenceUs >= endOfSpeechSilenceHoldUs * 4) {
        _lastCommittedWindowSpeechUs = 0;
      }
    }

    if (capabilities.requiresContinuousAudio ||
        capabilities.silencePolicy == SilenceHandlingPolicy.preserveSilenceContext) {
      if (_inUtterance && _consecutiveSilenceUs <= maxTrailingSilenceContextUs) {
        return AudioGateDecision(
          action: AudioGateAction.forwardSilenceContext,
          rms: rms,
          isSpeech: false,
          consecutiveSilenceUs: _consecutiveSilenceUs,
          activeSpeechUs: _activeSpeechUs,
        );
      }
      if (capabilities.requiresContinuousAudio) {
        return AudioGateDecision(
          action: AudioGateAction.forwardSilenceContext,
          rms: rms,
          isSpeech: false,
          consecutiveSilenceUs: _consecutiveSilenceUs,
          activeSpeechUs: _activeSpeechUs,
        );
      }
      _inUtterance = false;
      return AudioGateDecision(
        action: AudioGateAction.dropSilence,
        rms: rms,
        isSpeech: false,
        consecutiveSilenceUs: _consecutiveSilenceUs,
        activeSpeechUs: _activeSpeechUs,
      );
    }

    if (capabilities.silencePolicy == SilenceHandlingPolicy.sendExplicitEndOfSpeech) {
      if (_inUtterance && !_endOfSpeechEmitted && _consecutiveSilenceUs >= endOfSpeechSilenceHoldUs) {
        _endOfSpeechEmitted = true;
        _inUtterance = false;
        return AudioGateDecision(
          action: AudioGateAction.emitEndOfSpeech,
          rms: rms,
          isSpeech: false,
          consecutiveSilenceUs: _consecutiveSilenceUs,
          activeSpeechUs: 0,
        );
      }
      if (_inUtterance) {
        return AudioGateDecision(
          action: AudioGateAction.forwardSilenceContext,
          rms: rms,
          isSpeech: false,
          consecutiveSilenceUs: _consecutiveSilenceUs,
          activeSpeechUs: _activeSpeechUs,
        );
      }
      return AudioGateDecision(
        action: AudioGateAction.dropSilence,
        rms: rms,
        isSpeech: false,
        consecutiveSilenceUs: _consecutiveSilenceUs,
        activeSpeechUs: 0,
      );
    }

    if (_inUtterance && !_endOfSpeechEmitted && _consecutiveSilenceUs >= endOfSpeechSilenceHoldUs) {
      _endOfSpeechEmitted = true;
      _inUtterance = false;
      return AudioGateDecision(
        action: AudioGateAction.emitEndOfSpeech,
        rms: rms,
        isSpeech: false,
        consecutiveSilenceUs: _consecutiveSilenceUs,
        activeSpeechUs: 0,
      );
    }
    return AudioGateDecision(
      action: AudioGateAction.dropSilence,
      rms: rms,
      isSpeech: false,
      consecutiveSilenceUs: _consecutiveSilenceUs,
      activeSpeechUs: _activeSpeechUs,
    );
  }

  /// Evaluates Layers 3 & 4 for a candidate ASR/E2E transcript.
  TextGateDecision evaluateTranscript({
    required String text,
    required SpeechCapabilities capabilities,
    bool isFinal = true,
    bool consumeEvidence = true,
    double? noSpeechProb,
    double? avgLogProb,
    double? compressionRatio,
    int? speechDurationUs,
    MediaTimeUs? segmentStartUs,
    MediaTimeUs? segmentEndUs,
  }) {
    final cleaned = text.trim();
    if (cleaned.isEmpty) {
      return const TextGateDecision(accepted: false, rejectionReason: 'empty_text');
    }

    final noSpeechLimit = level == SilenceGateLevel.strict ? 0.45 : 0.60;
    final avgLogProbLimit = level == SilenceGateLevel.strict ? -0.85 : -1.05;
    final compressionLimit = level == SilenceGateLevel.strict ? 2.2 : 2.5;

    if (noSpeechProb != null && noSpeechProb >= noSpeechLimit) {
      return _reject('high_no_speech_prob');
    }
    if (avgLogProb != null && avgLogProb <= avgLogProbLimit && _consecutiveSilenceUs >= endOfSpeechSilenceHoldUs) {
      return _reject('low_avg_logprob_in_silence');
    }
    if (compressionRatio != null && compressionRatio >= compressionLimit) {
      return _reject('high_compression_ratio_repetition');
    }

    final windowSpeechUs = _findWindowSpeechUs(segmentStartUs, segmentEndUs);
    final liveSpeechUs = _recentSpeechWindowUs > 0 ? _recentSpeechWindowUs : _lastCommittedWindowSpeechUs;
    final observedSpeechUs = speechDurationUs ?? math.max(windowSpeechUs, liveSpeechUs);
    if (observedSpeechUs < minSpeechDurationUs && _consecutiveSilenceUs >= endOfSpeechSilenceHoldUs) {
      return _reject('text_during_pure_silence');
    }

    if (observedSpeechUs > 0 && observedSpeechUs < 350000 && cleaned.length > 32) {
      return _reject('implausible_length_for_duration');
    }

    final normalized = cleaned.toLowerCase();
    final isWeakSignal = _matchesWeakSignal(normalized);
    if (isFinal) {
      if (normalized == _lastNormalizedText) {
        _consecutiveRepeatCount++;
      } else {
        _lastNormalizedText = normalized;
        _consecutiveRepeatCount = 1;
      }
    }

    if (isWeakSignal) {
      final lowSpeechContext =
          observedSpeechUs < minSpeechDurationUs * 2 ||
          (isFinal && _consecutiveRepeatCount >= 2) ||
          (noSpeechProb != null && noSpeechProb >= 0.30);
      if (lowSpeechContext) {
        return _reject('weak_hallucination_in_low_speech');
      }
    }

    if (isFinal && _consecutiveRepeatCount >= 3 && cleaned.length >= 12 && _consecutiveSilenceUs > 0) {
      return _reject('repeated_hallucination_loop');
    }

    _consecutiveAbnormalCount = 0;
    if (isFinal && consumeEvidence) {
      _recentSpeechWindowUs = 0;
    }
    return const TextGateDecision(accepted: true);
  }

  TextGateDecision _reject(String reason) {
    _consecutiveAbnormalCount++;
    final resetCtx = _consecutiveAbnormalCount >= 3;
    if (resetCtx) _consecutiveAbnormalCount = 0;
    return TextGateDecision(accepted: false, rejectionReason: reason, shouldResetContext: resetCtx);
  }

  static bool _matchesWeakSignal(String normalized) {
    for (final signal in _weakHallucinationSignals) {
      if (normalized.contains(signal)) return true;
    }
    return false;
  }

  /// Computes normalized RMS energy for PCM16LE or PCMF32 bytes.
  static double computeRms(Uint8List data, AudioFormat format) {
    if (data.isEmpty) return 0;
    if (format.encoding == AudioEncoding.pcmS16le) {
      final sampleCount = data.length ~/ 2;
      if (sampleCount == 0) return 0;
      final view = ByteData.sublistView(data);
      var sumSquares = 0.0;
      for (var i = 0; i < sampleCount; i++) {
        final sample = view.getInt16(i * 2, Endian.little) / 32768.0;
        sumSquares += sample * sample;
      }
      return math.sqrt(sumSquares / sampleCount);
    }
    if (format.encoding == AudioEncoding.pcmF32) {
      final sampleCount = data.length ~/ 4;
      if (sampleCount == 0) return 0;
      final view = ByteData.sublistView(data);
      var sumSquares = 0.0;
      for (var i = 0; i < sampleCount; i++) {
        final sample = view.getFloat32(i * 4, Endian.little);
        if (sample.isFinite) sumSquares += sample * sample;
      }
      return math.sqrt(sumSquares / sampleCount);
    }
    return 0;
  }

  /// Computes normalized zero-crossing rate for PCM16LE or PCMF32 bytes.
  static double computeZeroCrossingRate(Uint8List data, AudioFormat format) {
    if (data.isEmpty) return 0;
    if (format.encoding == AudioEncoding.pcmS16le) {
      final n = data.length ~/ 2;
      if (n < 2) return 0;
      final view = ByteData.sublistView(data);
      var crossings = 0;
      var prev = view.getInt16(0, Endian.little);
      for (var i = 1; i < n; i++) {
        final cur = view.getInt16(i * 2, Endian.little);
        if ((prev >= 0 && cur < 0) || (prev < 0 && cur >= 0)) crossings++;
        prev = cur;
      }
      return crossings / (n - 1);
    }
    if (format.encoding == AudioEncoding.pcmF32) {
      final n = data.length ~/ 4;
      if (n < 2) return 0;
      final view = ByteData.sublistView(data);
      var crossings = 0;
      var prev = view.getFloat32(0, Endian.little);
      for (var i = 1; i < n; i++) {
        final cur = view.getFloat32(i * 4, Endian.little);
        if ((prev >= 0 && cur < 0) || (prev < 0 && cur >= 0)) crossings++;
        prev = cur;
      }
      return crossings / (n - 1);
    }
    return 0;
  }
}
