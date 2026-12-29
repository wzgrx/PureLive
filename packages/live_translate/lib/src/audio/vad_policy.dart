import 'dart:math' as math;

import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:meta/meta.dart';

/// Speech boundary settings for 16 kHz ASR input.
@immutable
final class VadTuningConfig {
  /// Creates a set of VAD thresholds and timings in seconds.
  const new({
    required this.threshold,
    required this.shadowThreshold,
    required this.minSilenceDurationSec,
    required this.minSpeechDurationSec,
    required this.maxSpeechDurationSec,
    required this.connectorGraceExtraSec,
    required this.punctFastSilenceSec,
    required this.previewStepSec,
    required this.shadowPauseSilenceSec,
    required this.isSovLanguage,
  });

  /// Minimum probability for offline speech detection.
  final double threshold;

  /// Minimum probability for speech in Nemotron's shadow VAD.
  final double shadowThreshold;

  /// Trailing silence needed to end a normal utterance.
  final double minSilenceDurationSec;

  /// Shortest speech segment eligible for finalization.
  final double minSpeechDurationSec;

  /// Longest speech segment before a forced split.
  final double maxSpeechDurationSec;

  /// Additional wait after an unfinished clause.
  final double connectorGraceExtraSec;

  /// Shortened wait after terminal punctuation.
  final double punctFastSilenceSec;

  /// Interval between partial decoding attempts.
  final double previewStepSec;

  /// Sustained silence before Nemotron's shadow VAD pauses decoding.
  final double shadowPauseSilenceSec;

  /// Whether the language uses subject-object-verb timing.
  final bool isSovLanguage;

  /// Minimum speech samples for a final result.
  int get minFinalSamples => (minSpeechDurationSec * 16000).round();

  /// Normal trailing silence in samples.
  int get trailingSilenceSamples => (minSilenceDurationSec * 16000).round();

  /// Total trailing silence in samples after a dangling connector.
  int get connectorGraceSamples => ((minSilenceDurationSec + connectorGraceExtraSec) * 16000).round();

  /// Trailing silence in samples after terminal punctuation.
  int get punctFastSilenceSamples => (punctFastSilenceSec * 16000).round();

  /// Maximum speech samples per segment.
  int get maxSpeechSamples => (maxSpeechDurationSec * 16000).round();

  /// Samples between previews.
  int get previewStepSamples => (previewStepSec * 16000).round();

  /// Silent samples before pausing decoding.
  int get shadowPauseSamples => (shadowPauseSilenceSec * 16000).round();
}

/// Language and model specific timing for speech segmentation.
abstract final class VadPolicy {
  static final _languageSeparator = RegExp('[-_]');
  static final _terminal = RegExp(r'[.?!。？！]$');
  static final _english = RegExp(
    r'\b(?:and|or|but|because|so|if|that|which|when|while|to|for|with|of|in|on|at|the|a|an|is|are|was|were|'
    'be|been|being|have|has|had|do|does|did|will|would|can|could|should|just|like|very|really|not|no|'
    r"don|doesn|didn|won|can't|dont|im|youre|theyre|we're|it's|that's)$",
    caseSensitive: false,
  );
  static final _chinese = RegExp(r'(?:因为|但是|然后|就是|不过|如果|所以|而且|或者|虽然|只要|要是)$');
  static final _japanese = RegExp(r'(?:て|で|けど|けれど|から|のに|ので|が|たら|なら)$');
  static final _korean = RegExp(r'(?:는데|지만|해서|니까|면서|거든|거나|으면)$');

  static String _languageCode(String language) => language.trim().toLowerCase().split(_languageSeparator).first;

  /// Whether a language tag identifies Japanese or Korean.
  static bool isSovLanguage(String language) => switch (_languageCode(language)) {
    'ja' || 'ko' => true,
    _ => false,
  };

  /// Resolves the speech and silence limits for one ASR session.
  static VadTuningConfig resolve({
    required TranslationLatencyProfile profile,
    required SilenceGateLevel silenceGateLevel,
    String effectiveAsrLanguage = 'auto',
    String modelType = 'nemo_transducer',
  }) {
    final isSov = isSovLanguage(effectiveAsrLanguage);
    final isStrict = silenceGateLevel == SilenceGateLevel.strict;
    final isOnlineStreaming = modelType == 'online_nemo_transducer' || modelType == 'zipformer2';

    double byProfile(double ultraLow, double balanced, double accurate) => switch (profile) {
      TranslationLatencyProfile.ultraLow => ultraLow,
      TranslationLatencyProfile.balanced => balanced,
      TranslationLatencyProfile.accurate => accurate,
    };

    final silence = switch ((isSov, isOnlineStreaming)) {
      (true, _) => byProfile(0.58, 0.78, 1.15),
      (false, true) => byProfile(0.85, 1.05, 1.15),
      (false, false) => byProfile(0.46, 0.68, 1.05),
    };
    return VadTuningConfig(
      threshold: isStrict ? 0.65 : 0.45,
      shadowThreshold: isStrict ? 0.40 : 0.25,
      minSilenceDurationSec: silence,
      minSpeechDurationSec: isStrict ? 0.25 : 0.20,
      maxSpeechDurationSec: switch (modelType) {
        'paraformer' => byProfile(5, 6.5, 8.5),
        _ when isOnlineStreaming => byProfile(10, 12, 15),
        _ => byProfile(5.5, 7.5, 10.5),
      },
      connectorGraceExtraSec: isSov ? 0.48 : 0.42,
      punctFastSilenceSec: math.min(0.32, silence * 0.55),
      previewStepSec: byProfile(0.42, 0.58, 0.85),
      shadowPauseSilenceSec: isStrict ? 2.0 : 3.0,
      isSovLanguage: isSov,
    );
  }

  /// Whether the final non-whitespace character closes a sentence.
  static bool endsWithTerminalPunctuation(String text) => _terminal.hasMatch(text.trimRight());

  /// Whether a trailing word or particle suggests the speaker will continue.
  static bool endsWithDanglingConnector(String text, {String language = 'auto'}) {
    final tail = text.trimRight();
    if (tail.isEmpty || endsWithTerminalPunctuation(tail)) return false;
    if (_english.hasMatch(tail) || _chinese.hasMatch(tail) || _korean.hasMatch(tail)) return true;

    // Every Korean ending contains Hangul and every Japanese particle contains kana, even the single characters.
    final lang = _languageCode(language);
    return (lang == 'ja' || lang == 'auto') && _japanese.hasMatch(tail);
  }
}
