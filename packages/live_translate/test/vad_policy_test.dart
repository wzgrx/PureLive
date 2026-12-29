import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

void main() {
  test('speech minimum and shadow pause stay aligned with the gate at 16 kHz', () {
    const profile = TranslationLatencyProfile.balanced;
    final standard = VadPolicy.resolve(profile: profile, silenceGateLevel: SilenceGateLevel.standard);
    final strict = VadPolicy.resolve(profile: profile, silenceGateLevel: SilenceGateLevel.strict);

    expect((standard.threshold, standard.minSpeechDurationSec, standard.minFinalSamples), (0.45, 0.20, 3200));
    expect((strict.threshold, strict.minSpeechDurationSec, strict.minFinalSamples), (0.65, 0.25, 4000));
    expect((standard.shadowThreshold, standard.shadowPauseSilenceSec, standard.shadowPauseSamples), (0.25, 3.0, 48000));
    expect((strict.shadowThreshold, strict.shadowPauseSilenceSec, strict.shadowPauseSamples), (0.40, 2.0, 32000));
  });

  for (final (profile, svo, sov, online, slidingMax, paraMax, onlineMax, step) in const [
    (TranslationLatencyProfile.ultraLow, 0.46, 0.58, 0.85, 5.5, 5.0, 10.0, 6720),
    (TranslationLatencyProfile.balanced, 0.68, 0.78, 1.05, 7.5, 6.5, 12.0, 9280),
    (TranslationLatencyProfile.accurate, 1.05, 1.15, 1.15, 10.5, 8.5, 15.0, 13600),
  ]) {
    test('$profile preserves language tails and model speech limits', () {
      VadTuningConfig resolve(String language, [String model = 'nemo_transducer']) => VadPolicy.resolve(
        profile: profile,
        silenceGateLevel: SilenceGateLevel.standard,
        effectiveAsrLanguage: language,
        modelType: model,
      );

      final english = resolve('en-US');
      expect(english.isSovLanguage, isFalse);
      expect((english.minSilenceDurationSec, english.maxSpeechDurationSec), (svo, slidingMax));
      expect(english.previewStepSamples, step);
      expect(english.connectorGraceExtraSec, 0.42);
      expect(english.punctFastSilenceSamples, profile == TranslationLatencyProfile.ultraLow ? 4048 : 5120);
      expect(resolve('zh', 'paraformer').maxSpeechDurationSec, paraMax);
      final nemo = resolve('auto', 'online_nemo_transducer');
      expect((nemo.minSilenceDurationSec, nemo.maxSpeechDurationSec), (online, onlineMax));

      for (final config in [resolve(' JA-jp '), resolve('ko_KR', 'online_nemo_transducer')]) {
        expect(config.isSovLanguage, isTrue);
        expect(config.minSilenceDurationSec, sov);
        expect(config.trailingSilenceSamples, (sov * 16000).round());
        expect(config.connectorGraceSamples, config.trailingSilenceSamples + 7680);
      }
    });
  }

  test('connectors match whole English words and multilingual clause endings', () {
    for (final text in ['I think THAT ', "we're", "I can't", '但是', '今日は雨なので', '배고프지만']) {
      expect(VadPolicy.endsWithDanglingConnector(text), isTrue, reason: text);
    }
    expect(VadPolicy.endsWithDanglingConnector('続けて', language: 'ja-JP'), isTrue);
    expect(VadPolicy.endsWithDanglingConnector('雨が', language: 'zh'), isFalse);
    for (final text in ['', '  ', 'island', '已经结束', '끝났어요']) {
      expect(VadPolicy.endsWithDanglingConnector(text), isFalse, reason: text);
    }
  });

  test('terminal punctuation overrides connector grace after trimming', () {
    for (final mark in ['.', '?', '!', '。', '？', '！']) {
      expect(VadPolicy.endsWithTerminalPunctuation('and$mark  '), isTrue);
      expect(VadPolicy.endsWithDanglingConnector('and$mark  '), isFalse);
    }
    expect(VadPolicy.endsWithTerminalPunctuation('  '), isFalse);
    expect(VadPolicy.endsWithTerminalPunctuation('Wait, '), isFalse);
  });

  test('Silero v6.3 pins the 16 kHz ONNX size and digest', () {
    const model = OfflineModelCatalog.sileroVad;
    expect(model.version, '6.3.0');
    expect((model.downloadBytes, model.installedBytes), (1250932, 1250932));
    expect(model.sha256, '59892301a48e373121ff29ef512598b4e5ff7ebba1a461e05d490fb3c21b354b');
  });
}
