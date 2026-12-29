import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

const _epoch = TranslationEpoch(sessionGeneration: 1);

TimedAudioFrame _frame(int index, Uint8List data, [AudioFormat format = AudioFormat.pcm16kMono]) => TimedAudioFrame(
  epoch: _epoch,
  sequence: index,
  mediaStartUs: MediaTimeUs(index * 100000),
  durationUs: 100000,
  format: format,
  data: data,
);

void main() {
  final speech = makeSpeechPcm16(1600, 8192);
  final silence = Uint8List(3200);

  test('100 ms of right-only stereo speech triggers onset at 48 kHz for both PCM formats', () {
    final pcm = ByteData(4800 * 4);
    final floats = ByteData(4800 * 8);
    for (var i = 0; i < 4800; i++) {
      final sign = (i ~/ 240).isEven ? 1 : -1;
      pcm.setInt16(i * 4 + 2, sign * 8192, Endian.little);
      floats.setFloat32(i * 8 + 4, sign * 0.25, Endian.little);
    }
    const format = AudioFormat(encoding: AudioEncoding.pcmF32, sampleRate: 48000, channels: 2);
    for (final decision in [
      ZeroBloatLocalVad().processPcm16(pcm.buffer.asUint8List(), sampleRate: 48000, channels: 2),
      ZeroBloatLocalVad().processFrame(_frame(0, floats.buffer.asUint8List(), format)),
    ]) {
      expect(decision.isSpeech, isTrue);
      expect(decision.rmsEnergy, 0.125);
      expect(decision.zeroCrossingRate, closeTo(19 * 3 / 4799, 1e-9));
    }
  });

  test('silence emits EOS exactly once and only after speech', () {
    final vad = ZeroBloatLocalVad(hangoverUs: 100000, endOfSpeechSilenceUs: 200000);
    bool pause() => vad.processPcm16(silence).isEndOfSpeech;
    expect([pause(), pause(), pause()], everyElement(isFalse));
    expect(vad.processPcm16(speech).isSpeech, isTrue);
    expect([pause(), pause(), pause()], [false, true, false]);
  });

  test('external VAD accumulates AAC silence and emits a compressed EOS', () {
    const aac = AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2);
    const caps = SpeechCapabilities(modes: {SpeechMode.chunkedAsr}, acceptedFormats: [aac]);
    final gate = SilenceHallucinationGate(minSpeechDurationUs: 100000, endOfSpeechSilenceHoldUs: 200000);
    AudioGateDecision send(int i) =>
        gate.evaluateAudio(_frame(i, Uint8List(4), aac), capabilities: caps, externalVadSpeech: i == 0);
    expect(send(0).action, AudioGateAction.forwardSpeech);
    expect(send(1).consecutiveSilenceUs, 100000);
    final end = send(2);
    expect(end.action, AudioGateAction.emitEndOfSpeech);
    expect(end.isCompressedFrame, isTrue);
    expect(send(3).action, AudioGateAction.dropSilence);
    expect(
      SilenceHallucinationGate().evaluateAudio(_frame(0, Uint8List(4), aac), capabilities: caps).action,
      AudioGateAction.forwardSpeech,
    );
  });

  test('Whisper discards silence and honors pending EOS at the first eligible frame', () async {
    final http = FakeHttpClient()
      ..handler = (_, _, _) async => const TranslationHttpResponse(statusCode: 200, body: '{}');
    final provider = OpenAiCompatibleSpeechProvider(
      requiresApiKey: false,
      httpClient: http,
      vadAssistedFlush: true,
      chunkFlushDuration: const Duration(seconds: 1),
    );
    final session = await provider.open(const SpeechRequest(epoch: _epoch, mode: SpeechMode.chunkedAsr));
    addTearDown(session.cancel);
    for (var i = 0; i < 10; i++) {
      await session.send(_frame(i, silence));
    }
    expect(http.calls, isEmpty);
    await session.send(_frame(10, speech));
    for (var i = 11; i < 17; i++) {
      await session.send(_frame(i, silence));
    }
    expect(http.calls, isEmpty);
    await session.send(_frame(17, silence)); // 800 ms crosses the 750 ms minimum after EOS at 500 ms.
    expect(http.calls, hasLength(1));
    await session.send(_frame(18, silence));
    await session.finishInput();
    expect(http.calls, hasLength(1));
  });
}
