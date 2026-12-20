import 'dart:math' as math;
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';

/// Audio-layer decision from Layer 1 (energy) + Layer 2 (VAD & provider silence policy).
enum AudioGateAction {
  /// Forward frame to speech provider as active speech.
  forwardSpeech,

  /// Forward frame as silence context (required by streaming / E2E protocols).
  forwardSilenceContext,

  /// Emit explicit end-of-speech / chunk-flush boundary to provider.
  emitEndOfSpeech,

  /// Drop pure silence frame (saves upload bandwidth and prevents chunked Whisper hallucinations).
  dropSilence,
}

/// Output of audio frame inspection by [SilenceHallucinationGate].
final class AudioGateDecision {
  const AudioGateDecision({
    required this.action,
    required this.rms,
    required this.isSpeech,
    required this.consecutiveSilenceUs,
    required this.activeSpeechUs,
    this.isCompressedFrame = false,
  });

  final AudioGateAction action;
  final double rms;
  final bool isSpeech;
  final int consecutiveSilenceUs;
  final int activeSpeechUs;
  final bool isCompressedFrame;
}

/// Result of text-layer inspection (Layer 3 confidence + Layer 4 abnormal/hallucination filter).
final class TextGateDecision {
  const TextGateDecision({
    required this.accepted,
    this.rejectionReason = '',
    this.shouldResetContext = false,
  });

  final bool accepted;
  final String rejectionReason;
  final bool shouldResetContext;
}

/// Four-layer silence hallucination defense driven by [SpeechCapabilities] and [SilenceGateLevel]:
/// 1. Audio energy / RMS + adaptive noise floor (PCM only)
/// 2. Independent VAD (external Silero/ZeroBloat VAD or built-in ZCR+energy VAD) + provider silence policy
/// 3. Model confidence (`noSpeechProb`, `avgLogProb`, `compressionRatio`, chars-per-second ratio)
/// 4. Weak hallucination phrase detection + repetition suppression
///
/// Fixes applied:
/// - **P1-25**: Supports multi-segment final batches from a single audio window via
///   `consumeEvidence` flag + explicit [consumeSpeechEvidence] so segment 1 never
///   starves segment 2 of speech evidence.
/// - **P1-26**: Compressed frames without external VAD are forwarded when the provider
///   declares continuous/non-dropping policy instead of being silently dropped to zero!
final class SilenceHallucinationGate {
  SilenceHallucinationGate({
    this.level = SilenceGateLevel.standard,
    this.minSpeechDurationUs = 240000,
    this.endOfSpeechSilenceHoldUs = 550000,
    this.maxTrailingSilenceContextUs = 900000,
  });

  SilenceGateLevel level;
  final int minSpeechDurationUs;
  final int endOfSpeechSilenceHoldUs;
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

  /// Records the active speech window into the bounded submitted-window ledger so
  /// delayed (>2.2s) multi-segment Whisper responses still find their audio evidence (P1-8).
  void _commitActiveWindowIfAny() {
    final startUs = _activeWindowStartUs;
    if (startUs == null || _activeWindowSpeechUs < minSpeechDurationUs) {
      _activeWindowStartUs = null;
      _activeWindowEndUs = 0;
      _activeWindowSpeechUs = 0;
      return;
    }
    _submittedWindows.add((
      startUs: startUs,
      endUs: _activeWindowEndUs,
      speechUs: _activeWindowSpeechUs,
    ));
    while (_submittedWindows.length > _maxSubmittedWindows) {
      _submittedWindows.removeAt(0);
    }
    _activeWindowStartUs = null;
    _activeWindowEndUs = 0;
    _activeWindowSpeechUs = 0;
  }

  int _findWindowSpeechUs(
    MediaTimeUs? segmentStartUs,
    MediaTimeUs? segmentEndUs,
  ) {
    var best = 0;
    const marginUs =
        1500000; // 1.5s tolerance for chunk/provider timestamp drift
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
    if (_activeWindowSpeechUs > 0) {
      best = math.max(best, _activeWindowSpeechUs);
    }
    if (_submittedWindows.isNotEmpty) {
      best = math.max(best, _submittedWindows.first.speechUs);
    }
    return best;
  }

  /// Explicitly consumes submitted speech evidence up to [upToEndUs] once a full
  /// multi-segment response batch has been evaluated (P1-8 / P1-25).
  void consumeSpeechEvidence({MediaTimeUs? upToEndUs}) {
    _recentSpeechWindowUs = 0;
    _lastCommittedWindowSpeechUs = 0;
    if (upToEndUs == null) {
      if (_submittedWindows.isNotEmpty) {
        _submittedWindows.removeAt(0);
      }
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
    if (frame.discontinuity) {
      reset();
    }

    final isPcm =
        frame.format.encoding == AudioEncoding.pcmS16le ||
        frame.format.encoding == AudioEncoding.pcmF32;

    if (!isPcm) {
      // P1-26: Compressed frames cannot compute PCM RMS. Use external VAD when supplied;
      // otherwise obey provider continuous-audio policy instead of silently discarding all speech!
      final speech =
          externalVadSpeech ??
          (capabilities.requiresContinuousAudio ||
              capabilities.silencePolicy !=
                  SilenceHandlingPolicy.dropSilenceChunks);
      if (speech) {
        _consecutiveSilenceUs = 0;
        _activeSpeechUs += frame.durationUs;
        _recentSpeechWindowUs += frame.durationUs;
        if (_activeSpeechUs >= minSpeechDurationUs) {
          _inUtterance = true;
          _endOfSpeechEmitted = false;
        }
        return AudioGateDecision(
          action: AudioGateAction.forwardSpeech,
          rms: 0.0,
          isSpeech: true,
          consecutiveSilenceUs: 0,
          activeSpeechUs: _activeSpeechUs,
          isCompressedFrame: true,
        );
      }
      return AudioGateDecision(
        action: AudioGateAction.dropSilence,
        rms: 0.0,
        isSpeech: false,
        consecutiveSilenceUs: _consecutiveSilenceUs,
        activeSpeechUs: _activeSpeechUs,
        isCompressedFrame: true,
      );
    }

    // Layer 1: Energy / RMS + adaptive noise floor.
    final rms = computeRms(frame.data, frame.format);
    final energyMultiplier = level == SilenceGateLevel.strict ? 3.2 : 2.2;
    final minAbsThreshold = level == SilenceGateLevel.strict ? 0.015 : 0.008;
    final threshold = math.max(
      minAbsThreshold,
      _noiseFloorRms * energyMultiplier,
    );
    final energySpeech = rms >= threshold;

    // Layer 2: Independent VAD (external Silero/ZeroBloat VAD if supplied; else ZCR+energy).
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
      if (frameEnd > _activeWindowEndUs) {
        _activeWindowEndUs = frameEnd;
      }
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
      // Clear legacy carried scalar once genuine prolonged silence settles;
      // window-bound evidence in `_submittedWindows` remains available for delayed batches!
      if (_consecutiveSilenceUs >= endOfSpeechSilenceHoldUs * 4) {
        _lastCommittedWindowSpeechUs = 0;
      }
    }

    if (capabilities.requiresContinuousAudio ||
        capabilities.silencePolicy ==
            SilenceHandlingPolicy.preserveSilenceContext) {
      if (_inUtterance &&
          _consecutiveSilenceUs <= maxTrailingSilenceContextUs) {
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

    if (capabilities.silencePolicy ==
        SilenceHandlingPolicy.sendExplicitEndOfSpeech) {
      if (_inUtterance &&
          !_endOfSpeechEmitted &&
          _consecutiveSilenceUs >= endOfSpeechSilenceHoldUs) {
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

    // SilenceHandlingPolicy.dropSilenceChunks: flush at utterance silence boundary!
    if (_inUtterance &&
        !_endOfSpeechEmitted &&
        _consecutiveSilenceUs >= endOfSpeechSilenceHoldUs) {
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
  ///
  /// - When [isFinal] is `false`, speech evidence is preserved for the eventual final.
  /// - When [consumeEvidence] is `false`, multiple `SpeechFinal` segments from the
  ///   same Whisper chunk share the audio window's evidence (P1-25).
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
      return const TextGateDecision(
        accepted: false,
        rejectionReason: 'empty_text',
      );
    }

    final noSpeechLimit = level == SilenceGateLevel.strict ? 0.45 : 0.60;
    final avgLogProbLimit = level == SilenceGateLevel.strict ? -0.85 : -1.05;
    final compressionLimit = level == SilenceGateLevel.strict ? 2.2 : 2.5;

    // Layer 3: Model confidence metrics.
    if (noSpeechProb != null && noSpeechProb >= noSpeechLimit) {
      return _reject('high_no_speech_prob');
    }
    if (avgLogProb != null &&
        avgLogProb <= avgLogProbLimit &&
        _consecutiveSilenceUs >= endOfSpeechSilenceHoldUs) {
      return _reject('low_avg_logprob_in_silence');
    }
    if (compressionRatio != null && compressionRatio >= compressionLimit) {
      return _reject('high_compression_ratio_repetition');
    }

    // Layer 4A: Resolve evidence from explicit duration, submitted audio window, or active window (P1-8 / P1-25).
    final windowSpeechUs = _findWindowSpeechUs(segmentStartUs, segmentEndUs);
    final liveSpeechUs = _recentSpeechWindowUs > 0
        ? _recentSpeechWindowUs
        : _lastCommittedWindowSpeechUs;
    final observedSpeechUs =
        speechDurationUs ?? math.max(windowSpeechUs, liveSpeechUs);
    if (observedSpeechUs < minSpeechDurationUs &&
        _consecutiveSilenceUs >= endOfSpeechSilenceHoldUs) {
      return _reject('text_during_pure_silence');
    }

    // Layer 4B: Implausible text length from very brief audio burst.
    if (observedSpeechUs > 0 &&
        observedSpeechUs < 350000 &&
        cleaned.length > 32) {
      return _reject('implausible_length_for_duration');
    }

    // Layer 4C: Weak hallucination phrase check combined with silence/repetition context.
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

    // Layer 4D: Repeated long hallucination loop across adjacent finalized windows.
    if (isFinal &&
        _consecutiveRepeatCount >= 3 &&
        cleaned.length >= 12 &&
        _consecutiveSilenceUs > 0) {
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
    if (resetCtx) {
      _consecutiveAbnormalCount = 0;
    }
    return TextGateDecision(
      accepted: false,
      rejectionReason: reason,
      shouldResetContext: resetCtx,
    );
  }

  static bool _matchesWeakSignal(String normalized) {
    for (final signal in _weakHallucinationSignals) {
      if (normalized.contains(signal)) return true;
    }
    return false;
  }

  static double computeRms(Uint8List data, AudioFormat format) {
    if (data.isEmpty) return 0.0;
    if (format.encoding == AudioEncoding.pcmS16le) {
      final sampleCount = data.length ~/ 2;
      if (sampleCount == 0) return 0.0;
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
      if (sampleCount == 0) return 0.0;
      final view = ByteData.sublistView(data);
      var sumSquares = 0.0;
      for (var i = 0; i < sampleCount; i++) {
        final sample = view.getFloat32(i * 4, Endian.little);
        if (sample.isFinite) sumSquares += sample * sample;
      }
      return math.sqrt(sumSquares / sampleCount);
    }
    return 0.0;
  }

  static double computeZeroCrossingRate(Uint8List data, AudioFormat format) {
    if (data.isEmpty) return 0.0;
    if (format.encoding == AudioEncoding.pcmS16le) {
      final n = data.length ~/ 2;
      if (n < 2) return 0.0;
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
      if (n < 2) return 0.0;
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
    return 0.0;
  }
}
