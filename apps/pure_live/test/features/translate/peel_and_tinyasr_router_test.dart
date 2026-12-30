import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/platform/offline_tinyasr_ffi.dart';
import 'package:pure_live/platform/peel_text_formatter.dart';
import 'package:pure_live/platform/tinylid_router.dart';

void main() {
  test('tags affect the next word and punctuation stays attached', () {
    expect(
      PeelTextFormatter.tidy('<.> <cap> <unk> 2fast <,> <upp> obs <!> <x> why <?> yes <.> <upp>'),
      '2Fast, OBS! why? yes.',
    );
    expect(PeelTextFormatter.tidy('<cap> <unk> <?>'), isEmpty);
  });

  test('only final transcripts convert spoken numbers', () {
    const raw = 'twenty three <,> two hundred fifty <,> two thousand twenty six <.>';
    expect(PeelTextFormatter.tidy(raw), 'twenty three, two hundred fifty, two thousand twenty six.');
    expect(PeelTextFormatter.tidy(raw, finalOutput: true), '23, 250, 2026.');
    expect(PeelTextFormatter.tidy('a one of zero one nineteen', finalOutput: true), 'a one of 0 1 19');
  });

  test('window pads on the right and truncates at the upper bound', () {
    final pcm = Float32List.fromList([1, 2, 3]);
    final padded = PeelTextFormatter.padWindow(pcm);
    expect(padded, hasLength(16000));
    expect(padded.take(4), [1, 2, 3, 0]);
    expect(PeelTextFormatter.padWindow(pcm, minSamples: 1, maxSamples: 2), [1, 2]);
  });

  test('hotwords are sanitized, deduplicated, bounded and replaced', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    const write = PeelTextFormatter.writeHotwordsFile;
    expect(await write(dir, ['', '日本語', 'x' * 49]), isNull);
    final path = await write(dir, [' OBS ', 'obs', 'A\nB\x00', 'FPS'], maxTerms: 2);
    expect(await File(path!).readAsLines(), ['OBS', 'A B']);
    expect(await write(dir, ['FPS']), path);
    expect(await File(path).readAsLines(), ['FPS']);
  });

  TinyLidSpeechChunk chunk(int n, [int start = 0]) =>
      TinyLidSpeechChunk(pcm: Float32List(n), mediaStartUs: start, durationUs: n * 1000000 ~/ 16000);
  const ja = TinyLidPrediction(lang: 'ja', probability: 0.72);
  const candidates = ['ja', 'en'];

  test('two qualifying votes lock and replay only once', () {
    final lengths = <int>[];
    final router = TinyLidRouter(
      candidates: candidates,
      predictor: (pcm, langs) {
        expect(langs, candidates);
        lengths.add(pcm.length);
        return ja;
      },
    );
    expect(router.state, TinyLidRouterState.idle);
    final chunks = [chunk(16000), chunk(8000), chunk(8000)];
    expect(router.addSpeech(chunks.first).state, TinyLidRouterState.probing);
    expect(router.addSpeech(chunks[1]).lockedLanguage, isNull);
    final decision = router.addSpeech(chunks.last);
    expect(decision.state, TinyLidRouterState.locked);
    expect(decision.lockedLanguage, 'ja');
    expect(decision.replayChunks, chunks);
    expect(router.addSpeech(chunk(8000)).replayChunks, isEmpty);
    expect(lengths, [24000, 32000]);
    router.reset();
    expect(router.state, TinyLidRouterState.idle);
    expect(router.addSpeech(chunk(24000)).lockedLanguage, isNull);
    router.close();
    expect(router.addSpeech(chunk(24000)).state, TinyLidRouterState.closed);
  });

  test('a decisive single window needs 2.5 seconds and a runner-up margin', () {
    TinyLidDecision probe(int n, double second) => TinyLidRouter(
      candidates: candidates,
      predictor: (_, _) => TinyLidPrediction(
        lang: 'ja',
        probability: 0.91,
        top: [(lang: 'ja', probability: 0.91), (lang: 'en', probability: second)],
      ),
    ).addSpeech(chunk(n));
    expect(probe(39999, 0.09).lockedLanguage, isNull);
    expect(probe(40000, 0.8).lockedLanguage, isNull);
    expect(probe(40000, 0.09).lockedLanguage, 'ja');
  });

  test('other and empty predictions break the streak', () {
    for (final lang in ['other', '']) {
      final votes = [ja, TinyLidPrediction(lang: lang, probability: 1), ja, ja];
      final router = TinyLidRouter(candidates: candidates, predictor: (_, _) => votes.removeAt(0));
      for (var i = 0; i < 3; i++) {
        expect(router.addSpeech(chunk(24000)).state, TinyLidRouterState.probing);
      }
      expect(router.addSpeech(chunk(24000)).lockedLanguage, 'ja');
    }
  });

  test('an oversized chunk predicts and replays its last ten seconds', () {
    final speech = chunk(176000, 2000000)..pcm[16000] = 1;
    final router = TinyLidRouter(
      candidates: candidates,
      requiredConsecutiveVotes: 1,
      predictor: (pcm, _) => pcm.length == 160000 && pcm.first == 1 ? ja : null,
    );
    final decision = router.addSpeech(speech);
    expect(decision.lockedLanguage, 'ja');
    final tail = decision.replayChunks.single;
    expect((tail.pcm.length, tail.pcm.first, tail.mediaStartUs, tail.durationUs), (160000, 1, 3000000, 10000000));
  });

  test('9s plus 1.2s locks on the second vote and replays the last ten seconds', () {
    const vote = TinyLidPrediction(lang: 'ja', probability: 0.80);
    final router = TinyLidRouter(candidates: candidates, predictor: (_, _) => vote);
    expect(router.addSpeech(chunk(144000, 1000000)).state, TinyLidRouterState.probing);
    final decision = router.addSpeech(chunk(19200, 10000000));
    expect(decision.state, TinyLidRouterState.locked);
    expect(decision.replayChunks.map((c) => c.pcm.length), [140800, 19200]);
    expect(decision.replayChunks.first.mediaStartUs, 1200000);
  });

  test('timeout counts evicted speech and drains only the last ten seconds once', () {
    final router = TinyLidRouter(candidates: candidates, predictor: (_, _) => null);
    final last = chunk(80000, 6000000);
    router.addSpeech(chunk(96000));
    final decision = router.addSpeech(last);
    expect(decision.state, TinyLidRouterState.fallbackLocked);
    expect(decision.lockedLanguage, 'auto');
    expect(decision.replayChunks.map((c) => c.pcm.length), [80000, 80000]);
    expect(decision.replayChunks.last, last);
    expect(router.addSpeech(last).replayChunks, isEmpty);
  });

  const lib = '/home/wzgrx/projects/purelive/native/purelive_tinyasr/build/libpurelive_tinyasr.so';
  const models = '/tmp/tinyasr_bench/models/tinyasr_raw';
  const asrPath = '$models/ja.tzf';
  const lidPath = '$models/tinylid.bin';
  final available = [lib, asrPath, lidPath].every((path) => File(path).existsSync());
  test('real TinyASR and TinyLID ABI smoke', () {
    final api = PureLiveTinyAsrLibrary.open(overridePath: lib);
    expect(api.abiVersion, 1);
    expect(api.engineVersion, greaterThan(0));
    final pcm = Float32List(3200);
    final asr = TinyAsrNativeModel.load(api, asrPath);
    try {
      expect(asr.languages, contains('ja'));
      expect(asr.decodeSegment(Float32List(0), language: 'ja'), isEmpty);
      asr.decodeSegment(pcm, language: 'ja', beam: 1, hotwords: ['東京']);
      expect(() => asr.decodeSegment(pcm, language: 'invalid'), throwsStateError);
    } finally {
      asr.dispose();
    }
    asr.dispose();
    expect(() => asr.languages, throwsStateError);
    final lid = TinyLidNativeModel.load(api, lidPath);
    try {
      final prediction = lid.predictSpeech(pcm, candidates: candidates);
      expect(prediction.top.first.lang, prediction.lang);
      expect(prediction.top.first.probability, prediction.probability);
      expect(prediction.probability, inInclusiveRange(0, 1));
    } finally {
      lid.dispose();
    }
    lid.dispose();
  }, skip: available ? false : 'Local TinyASR library or weights absent');
}
