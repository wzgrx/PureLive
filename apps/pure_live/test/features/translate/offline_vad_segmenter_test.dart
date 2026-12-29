import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/asr_glossary_corrector.dart';
import 'package:pure_live/platform/asr_isolate_pool.dart';
import 'package:pure_live/platform/asr_text_overlap.dart';
import 'package:pure_live/platform/desktop_ffmpeg_aac_decoder.dart';
import 'package:pure_live/platform/offline_vad_segmenter.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

Float32List pcm(int length, [double value = 0]) => Float32List(length)..fillRange(0, length, value);

final class _Vad implements NeuralVadBackend {
  bool detected = false;
  int flushes = 0;
  int resets = 0;
  final fed = Float32RingBuffer();
  final queued = <NeuralVadSegment>[];
  NeuralVadSegment? onFlush;
  @override
  int get windowSize => 512;
  @override
  void acceptWaveform(Float32List samples) {
    expect(samples.length, windowSize);
    fed.addAll(samples);
  }

  @override
  bool isDetected() => detected;
  @override
  bool isEmpty() => queued.isEmpty;
  @override
  NeuralVadSegment popSegment() => queued.removeAt(0);

  @override
  void flush() {
    flushes++;
    if (onFlush != null) queued.add(onFlush!);
    onFlush = null;
  }

  @override
  void reset() {
    resets++;
    fed.clear();
  }

  @override
  void free() {}
}

void main() {
  final policy = VadPolicy.resolve(
    profile: TranslationLatencyProfile.ultraLow,
    silenceGateLevel: SilenceGateLevel.standard,
  );
  late _Vad vad;
  late OfflineVadSegmenter segmenter;
  late List<Float32List> decoded;
  final starts = <int>[];
  late String text;

  OfflineVadSegmenter create(NeuralVadBackend? backend, [VadTuningConfig? tuning]) => OfflineVadSegmenter(
    policy: tuning ?? policy,
    language: 'en',
    neuralVad: backend,
    decodeWindow: (samples, {hardSplit, start}) {
      decoded.add(samples);
      if (start != null) starts.add(start);
      return (text: text, lang: 'en', decodeUs: 7);
    },
  );

  setUp(() {
    vad = _Vad();
    decoded = [];
    starts.clear();
    text = 'Done.';
    segmenter = create(vad);
  });

  test('ring preserves ranges through wrap, growth and trimming', () {
    final ring = Float32RingBuffer(4)
      ..addAll(Float32List.fromList([1, 2, 3]))
      ..discardFirst(2)
      ..addAll(Float32List.fromList([0, 4, 5, 6, 7]), 1, 4);
    expect(ring.toFloat32List(), [3, 4, 5, 6]);
    ring.addAll(pcm(2, 7));
    expect(ring.toFloat32List(1, 5), [4, 5, 6, 7]);
    ring.keepLast(2);
    expect(ring.toFloat32List(), [7, 7]);
    ring.clear();
    expect(ring.isEmpty, isTrue);
  });

  test('delayed detection preserves pre-roll and leaves only post-boundary audio for the next preview', () {
    segmenter
      ..processAudio(pcm(4096, 9))
      ..processAudio(pcm(3584, 1));
    vad.detected = true;
    segmenter.processAudio(pcm(1024, 1));
    vad.queued.add(NeuralVadSegment(start: 4096, samples: pcm(4096, 1)));
    final step = segmenter.processAudio(pcm(1024, 2));
    expect(decoded.single, [...pcm(4096, 9), ...pcm(4096, 1)]);
    expect(step.emissions.single.isFinal, isTrue);
    expect(step.decodeUs, 7);
    expect(segmenter.processAudio(pcm(6144, 3)).emissions.single.isFinal, isFalse);
    expect(decoded.last, [...pcm(512, 1), ...pcm(1024, 2), ...pcm(6144, 3)]);
  });

  test('strict short endpoint clears speech and stale preview text', () {
    final strict = VadPolicy.resolve(
      profile: TranslationLatencyProfile.ultraLow,
      silenceGateLevel: SilenceGateLevel.strict,
    );
    segmenter = create(vad, strict);
    vad.detected = true;
    segmenter.processAudio(pcm(7168, 1));
    vad
      ..detected = false
      ..queued.add(NeuralVadSegment(start: 0, samples: pcm(3584)));
    expect(segmenter.processAudio(pcm(512)).endpointEmpty, isTrue);
    expect(segmenter.processAudio(pcm(8192)).decodedSteps, 0);
    expect(vad.flushes, 0);
    vad.detected = true;
    expect(segmenter.processAudio(pcm(7168, 2)).emissions.single.text, text);
    expect(decoded.last, isNot(contains(1)));
  });

  test('one drain rejects short speech and recovers up to 4096 samples without overlap', () {
    vad.detected = true;
    segmenter.processAudio(pcm(17408, 1));
    decoded.clear();
    vad
      ..detected = false
      ..queued.add(NeuralVadSegment(start: 4096, samples: pcm(512)))
      ..queued.add(NeuralVadSegment(start: 9216, samples: pcm(4096, 2)))
      ..queued.add(NeuralVadSegment(start: 13824, samples: pcm(4096, 3)));
    final step = segmenter.processAudio(pcm(512));
    expect((step.decodedSteps, step.endpointEmpty), (2, false));
    expect(starts, [5120, 13312]);
    expect(step.emissions.map((e) => (e.startSample, e.sampleCount)), [(5120, 8192), (13312, 4608)]);
    expect(decoded.first, [...pcm(4096, 1), ...pcm(4096, 2)]);
    expect(decoded.last, [...pcm(512, 1), ...pcm(4096, 3)]);
  });

  test('neural ceiling cuts the latest quiet window and replays the fractional tail', () {
    vad.detected = true;
    segmenter.processAudio(pcm(3584, 1));
    vad.queued.add(NeuralVadSegment(start: 0, samples: pcm(4096, 1)));
    segmenter.processAudio(pcm(512, 1));
    decoded.clear();
    final length = ((policy.maxSpeechSamples + 8000 + 511) ~/ 512) * 512;
    final input = pcm(length, 1)..fillRange(length - 32000, length - 31200, 0);
    final first = segmenter.processAudio(input).emissions.single;
    expect((first.isFinal, first.startSample, first.sampleCount), (true, 4096, length - 31520));
    final splitEnd = first.startSample + first.sampleCount;
    expect((vad.flushes, vad.resets, decoded.single.length), (0, 1, length - 31520));
    final carry = input.sublist(decoded.single.length);
    expect(vad.fed.toFloat32List(), carry.sublist(0, carry.length ~/ 512 * 512));
    final extra = pcm(512 - carry.length % 512, 2);
    segmenter.processAudio(extra);
    expect(vad.fed.toFloat32List(), [...carry, ...extra]);
    final preview = segmenter.processAudio(pcm(7168, 1)).emissions.single;
    expect((preview.isFinal, preview.startSample, preview.sampleCount), (false, splitEnd, vad.fed.length));
    segmenter.processAudio(pcm(37, 1));
    final realLength = vad.fed.length + 37;
    vad.onFlush = NeuralVadSegment(start: 0, samples: pcm(vad.fed.length + 512, 1));
    final last = segmenter.flush().emissions.single;
    expect((last.startSample, last.sampleCount), (splitEnd, realLength));
    expect(decoded.last.length, realLength);
    expect(starts, [0, 4096, splitEnd]);
  });

  test('silence after a neural hard split produces no previews or further splits', () {
    final ceiling = policy.maxSpeechSamples + 8000;
    vad.detected = true;
    segmenter.processAudio(pcm(512, 1));
    vad.detected = false;
    expect(segmenter.processAudio(pcm(ceiling)).emissions.single.isFinal, isTrue);
    expect(segmenter.processAudio(pcm(ceiling * 2)).decodedSteps, 0);
  });

  void hold() {
    text = 'It works because';
    vad.queued.add(NeuralVadSegment(start: 0, samples: pcm(4096, 1)));
    expect(segmenter.processAudio(pcm(512)).emissions, isEmpty);
  }

  test('held preview and final span the silence omitted from decoded PCM', () {
    segmenter.processAudio(pcm(3584, 1));
    hold();
    vad.detected = true;
    text = 'It works because we tried.';
    final preview = segmenter.processAudio(pcm(13824, 2)).emissions.single;
    expect((preview.startSample, preview.sampleCount), (0, 17920));
    vad
      ..detected = false
      ..queued.add(NeuralVadSegment(start: 10240, samples: pcm(8192, 2)));
    final finalCaption = segmenter.processAudio(pcm(512)).emissions.single;
    expect(decoded.last.length, 16384);
    expect((finalCaption.startSample, finalCaption.sampleCount), (0, 18432));
  });

  test('discard drops held text and partial frames and restarts the clock', () {
    hold();
    segmenter
      ..processAudio(pcm(51))
      ..discard();
    expect(vad.resets, 1);
    vad.detected = true;
    text = 'New session.';
    final preview = segmenter.processAudio(pcm(7168, 1)).emissions.single;
    expect((preview.startSample, preview.sampleCount, decoded.last.length), (0, 7168, 7168));
    expect(segmenter.flush().emissions, isEmpty);
  });

  test('resumed speech merges the held audio even if the next final arrives after grace', () {
    hold();
    vad.detected = true;
    segmenter.processAudio(pcm(8192, 2));
    text = 'It works because we tried.';
    vad
      ..detected = false
      ..queued.add(NeuralVadSegment(start: 4608, samples: pcm(8192, 2)));
    expect(segmenter.processAudio(pcm(512)).emissions.single.text, text);
    expect(decoded.last, [...pcm(4096, 1), ...pcm(8704, 2)]);
  });

  test('silence, flush and reset each release a held connector exactly once', () {
    hold();
    final grace = (policy.connectorGraceExtraSec * 16000).round();
    expect(segmenter.processAudio(pcm(grace - 1)).emissions, isEmpty);
    expect(segmenter.processAudio(pcm(1)).emissions.single.text, text);
    expect(segmenter.flush().emissions, isEmpty);
    hold();
    expect(segmenter.flush().emissions.single.text, text);
    hold();
    expect(segmenter.reset().emissions.single.text, text);
    expect(segmenter.reset().emissions, isEmpty);
  });

  test('terminal preview triggers an early neural flush', () {
    vad.detected = true;
    segmenter.processAudio(pcm(7168, 1));
    vad
      ..detected = false
      ..onFlush = NeuralVadSegment(start: 0, samples: pcm(7168, 1));
    expect(segmenter.processAudio(pcm(4096)).emissions.single.isFinal, isTrue);
    expect(vad.flushes, 1);
  });

  test('RMS uses punctuation and connector silence limits', () {
    final rms = create(null)..processAudio(pcm(7680, 1));
    final first = rms.processAudio(pcm(4160)).emissions.single;
    expect((first.isFinal, first.startSample, first.sampleCount), (true, 0, 10240));
    text = 'Try again because';
    final preview = rms.processAudio(pcm(7680, 1)).emissions.single;
    expect((preview.startSample, preview.sampleCount), (11840, 7680));
    expect(rms.processAudio(pcm(7680)).emissions, isEmpty);
    expect(rms.processAudio(pcm(6400)).emissions.single.isFinal, isTrue);
  });

  test('RMS hard split and flush count the fractional last frame exactly once', () {
    final rms = create(null);
    final first = rms.processAudio(pcm(policy.maxSpeechSamples + 5007, 1)).emissions.single;
    final last = rms.flush().emissions.single;
    expect(last.startSample, first.sampleCount);
    expect(last.startSample + last.sampleCount, policy.maxSpeechSamples + 5007);
    expect(starts, [0, first.sampleCount]);
  });

  test('boundary dedup respects Unicode, repetitions and hard split confidence', () {
    for (final word in ['café', 'привет', 'tiếng', 'über', 'español']) {
      expect(dedupAsrBoundaryOverlap('say $word!', '$word again'), 'again');
    }
    expect(dedupAsrBoundaryOverlap('哈哈', '哈哈继续'), '哈哈继续');
    expect(dedupAsrBoundaryOverlap('笑哈哈', '笑哈哈继续'), '继续');
    expect(dedupAsrBoundaryOverlap('go', 'go again'), 'go again');
    expect(dedupAsrBoundaryOverlap('run', 'run again', hardSplit: false), 'run again');
    expect(dedupAsrBoundaryOverlap('do it', 'do it again', hardSplit: false), 'again');
  });

  test('split carry follows the media end even when decoder input omits silence', () {
    final overlap = AsrSplitOverlap()..commit('hello', [1], hardSplit: true, start: 10, mediaEnd: 20);
    expect(overlap.window([2], start: 11), [2]);
    expect(overlap.window([2], start: 20), [1, 2]);
    expect(overlap.commit('hello world', [2], hardSplit: false, start: 20), 'world');
  });

  test('strict SenseVoice keeps carry on filtered previews and clears it on filtered finals', () {
    final raw = sherpa.OfflineRecognizerResult.fromJson({'text': 'go, go！', 'lang': '<|en|>', 'event': '<|BGM|>'});
    final overlap = AsrSplitOverlap()..commit('previous', [1], hardSplit: true);
    VadDecodeResult decode(int length, {bool strict = true, bool? hardSplit}) =>
        overlap.resolve(raw, pcm(length), modelType: 'sense_voice', strict: strict, decodeUs: 7, hardSplit: hardSplit);
    expect(decode(32000, strict: false).text, raw.text);
    expect(decode(32000), (text: '', lang: 'en', decodeUs: 7));
    expect(overlap.window([2]), [1, 2]);
    expect(decode(32000, hardSplit: false), decode(32000));
    expect(overlap.window([2]), [2]);
    expect(decode(25600, hardSplit: false).text, raw.text);
    expect(decode(0).text, raw.text);
    for (final event in ['Music', 'Applause', 'Laughter', 'Cry']) {
      final tagged = sherpa.OfflineRecognizerResult.fromJson({'text': 'hello', 'event': '<|$event|>'});
      String resolve(int n) =>
          overlap.resolve(tagged, pcm(n), modelType: 'sense_voice', strict: true, decodeUs: 7).text;
      expect(resolve(32001), isEmpty);
      expect(resolve(32000), 'hello');
    }
  });

  test('glossary repairs spelling without applying translation pairs or regex syntax', () {
    const terms = {'xqc': 'xQc', 'pog': '太强了', 'VALORANT': '无畏契约', 'asr:法克儿': 'Faker', 'asr:.*': 'bad'};
    expect(
      AsrGlossaryCorrector.repairSameScriptTerms('xqc pog VALORANT 和法克儿 xqcz', terms),
      'xQc pog VALORANT 和Faker xqcz',
    );
    expect(AsrGlossaryCorrector.buildHotwordsContent(terms), 'xQc\npog\nVALORANT\nFaker');
    expect(AsrGlossaryCorrector.apply('打野瓦', {'asr:打野': 'short', 'asr:打野瓦': '打瓦'}), '打瓦');
  });

  group('warm ASR slot', () {
    late AsrIsolatePool pool;
    var disposed = 0;
    setUp(() {
      pool = AsrIsolatePool();
      disposed = 0;
    });

    WarmAsrWorkerEntry worker() {
      final rx = ReceivePort();
      final errors = ReceivePort();
      addTearDown(rx.close);
      addTearDown(errors.close);
      return WarmAsrWorkerEntry(
        key: 'model',
        workerId: 1,
        isolate: Isolate.current,
        controlPort: rx.sendPort,
        receivePort: rx,
        errorPort: errors,
        vadActive: true,
      );
    }

    Future<bool> release(WarmAsrWorkerEntry entry, [Completer<bool>? reset]) => pool.release(
      entry,
      resetWorker: () => reset?.future ?? Future.syncValue(true),
      disposeWorker: () async {
        disposed++;
      },
    );

    test('reuses a match, disposes a mismatch and evicts idle workers once', () async {
      final entry = worker();
      expect(await release(entry), isTrue);
      expect(pool.take('model'), same(entry));
      expect(await release(entry), isTrue);
      expect(pool.take('other'), isNull);
      expect(disposed, 1);
      await pool.evictAll();
      expect(await release(worker()), isTrue);
      await pool.evictAll();
      expect(pool.take('model'), isNull);
      expect(disposed, 2);
    });

    testWidgets('expires at 45 seconds and rejects a stalled reset after 800 ms', (tester) async {
      expect(await release(worker()), isTrue);
      await tester.pump(const Duration(seconds: 44));
      expect(disposed, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(disposed, 1);
      final stalled = release(worker(), Completer<bool>());
      await tester.pump(const Duration(milliseconds: 800));
      expect(await stalled, isFalse);
      expect(disposed, 2);
    });

    test('shutdown during reset prevents resurrection and double disposal', () async {
      final reset = Completer<bool>();
      final returning = release(worker(), reset);
      expect(await release(worker()), isFalse);
      await pool.beginShutdown();
      reset.complete(true);
      expect(await returning, isFalse);
      expect(pool.take('model'), isNull);
      expect(await release(worker()), isFalse);
      expect(disposed, 3);
    });

    test('late reset after model eviction leaves the replacement slot intact', () async {
      final reset = Completer<bool>();
      final returning = release(worker(), reset);
      await pool.evictModel('model');
      final next = worker();
      expect(await release(next), isTrue);
      reset.complete(true);
      expect(await returning, isFalse);
      expect(pool.take('model'), same(next));
      expect(disposed, 1);
    });
  });

  test('shadow gate protects active speech and restores only the last 640 ms on wake', () {
    final gate = ShadowVadSpeechGate(vad: vad, policy: policy);
    expect(gate.filterChunk(pcm(49152), hasActiveHypothesis: true), isNotNull);
    final oversized = pcm(12288, 1)..fillRange(0, 2048, 9);
    expect(gate.filterChunk(oversized, hasActiveHypothesis: false), isNull);
    expect(gate.isPaused, isTrue);
    vad.detected = true;
    expect(gate.filterChunk(pcm(512, 2), hasActiveHypothesis: false), [...pcm(10240, 1), ...pcm(512, 2)]);
    expect(gate.isPaused, isFalse);
    gate.reset();
    expect(vad.resets, 1);
  });

  test('desktop high-pass is an output filter', () {
    const args = DesktopFfmpegAacDecoder.ffmpegArgs;
    final i = args.indexOf('pipe:0');
    expect(args.sublist(i + 1, i + 3), ['-af', 'highpass=f=80']);
  });
}
