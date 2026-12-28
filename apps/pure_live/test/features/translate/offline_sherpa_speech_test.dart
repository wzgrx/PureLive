import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/offline_sherpa_speech.dart';
import 'package:pure_live/shared/translate/translation_offline_controller.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

// Run the real worker and its control loop with observable stand-ins for the native handles.
final class _Recognizer extends Fake implements sherpa.OnlineRecognizer {
  new(this.name, this.log);
  final String name;
  final File log;
  int _acceptedSamples = 0;
  bool _pendingDecode = false;
  int _decodeCalls = 0;

  void record(String event) => log.writeAsStringSync('$name $event\n', mode: FileMode.append);

  @override
  sherpa.OnlineStream createStream({String hotwords = ''}) => _Stream(this);

  @override
  bool isReady(sherpa.OnlineStream stream) {
    if (name == 'ok') return true;
    if (name == 'burst') return _pendingDecode;
    return false;
  }

  @override
  void decode(sherpa.OnlineStream stream) {
    record('decode');
    if (name == 'burst') {
      _pendingDecode = false;
      _decodeCalls++;
      if (_decodeCalls > 1) sleep(const Duration(milliseconds: 25));
    }
  }

  @override
  sherpa.OnlineRecognizerResult getResult(sherpa.OnlineStream stream) => sherpa.OnlineRecognizerResult(
    text: name == 'burst' && _acceptedSamples >= 32000 ? 'Complete two second HLS sentence.' : '',
    tokens: const [],
    timestamps: const [],
  );

  @override
  bool isEndpoint(sherpa.OnlineStream stream) => name == 'burst' && _acceptedSamples >= 32000;

  @override
  void reset(sherpa.OnlineStream stream) {
    record('reset');
    _acceptedSamples = 0;
    _pendingDecode = false;
  }

  @override
  void free() => record('free recognizer');
}

final class _Stream extends Fake implements sherpa.OnlineStream {
  new(this.owner);
  final _Recognizer owner;

  @override
  void acceptWaveform({required Float32List samples, required int sampleRate}) {
    if (owner.name == 'burst') {
      if (owner._decodeCalls > 0) {
        owner._acceptedSamples += samples.length;
        owner.record('accept ${samples.length}');
      } else {
        owner.record('probe');
      }
      owner._pendingDecode = true;
      return;
    }
    owner.record('probe');
    if (owner.name == 'slow') sleep(const Duration(milliseconds: 200));
  }

  @override
  void free() => owner.record('free stream');
}

sherpa.OnlineRecognizer _createRecognizer(sherpa.OnlineRecognizerConfig config) {
  final rec = _Recognizer(config.model.transducer.encoder, File(config.model.tokens))..record(config.model.modelType);
  if (rec.name == 'broken') throw StateError('bad model');
  return rec;
}

void main() {
  late Directory root;
  late File log;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sherpa-test-');
    log = File('${root.path}/events');
  });
  tearDown(() => root.delete(recursive: true));

  ZipformerBundlePaths bundle(String name) => ZipformerBundlePaths(
    modelId: name,
    encoder: name,
    decoder: '',
    joiner: '',
    tokens: log.path,
    modelType: 'zipformer2',
  );
  const request = SpeechRequest(epoch: TranslationEpoch(), mode: SpeechMode.streamingAsr);

  test('only committed candidates enter the language-specific priority list', () async {
    final offline = TranslationOfflineController(modelRootDir: root, onChanged: () {});
    const models = OfflineModelCatalog.runnableAsrModels;
    for (final spec in models) {
      final dir = await Directory('${root.path}/${spec.modelId}').create();
      final encoder = offline.packManager.downloadUriFor(spec).pathSegments.last;
      final decoder = encoder.replaceFirst('encoder', 'decoder');
      for (final name in {
        encoder,
        decoder,
        decoder.replaceFirst('.int8', ''),
        encoder.replaceFirst('encoder', 'joiner'),
        'tokens.txt',
        '.ready',
      }) {
        await File('${dir.path}/$name').writeAsString('test');
      }
    }
    final [parakeet, senseVoice, nemotron, parakeetV3, kroko, zh, ko, multi, en, bilingual] = models
        .map((m) => m.modelId)
        .toList();
    List<String> ids(String lang) => offline.resolveReadyAsrCandidates(lang).map((b) => b.modelId).toList();
    expect(ids('en-US'), [nemotron, parakeetV3, parakeet, senseVoice, kroko, en, bilingual, multi]);
    expect(offline.resolveReadyAsrCandidates('en').first.modelType, 'online_nemo_transducer');
    expect(ids('zh'), [senseVoice, zh, bilingual, multi]);
    expect(offline.resolveReadyAsrCandidates('zh').first.modelType, 'sense_voice');
    expect(ids('ko_KR'), [senseVoice, ko]);
    expect(ids('ja'), [senseVoice, multi]);
    expect(ids('fr'), [parakeetV3]);
    expect(ids('auto'), [senseVoice, parakeetV3, nemotron, parakeet, kroko, multi, bilingual, zh, en, ko]);
    expect(
      offline.estimatedRunningRamBytesFor(sourceLanguage: 'en', includeHyMt: true),
      OfflineModelCatalog.nemotronStreamingEn06bInt8.estimatedMemoryBytes +
          OfflineModelCatalog.hyMt15_18bQ4Km.estimatedMemoryBytes,
    );
    expect(
      offline.estimatedRunningRamBytesFor(includeHyMt: false),
      OfflineModelCatalog.senseVoiceSmallInt8.estimatedMemoryBytes,
    );
    await File('${root.path}/$senseVoice/.ready').delete();
    await File('${root.path}/$ko/.ready').delete();
    expect(ids('ko'), isEmpty);
  });

  test('ASR boundary dedup and dangling connector helpers prevent stutter and mid-clause cuts', () {
    expect(dedupAsrBoundaryOverlap('tell them', 'tell them that we won'), 'that we won');
    expect(dedupAsrBoundaryOverlap('everybody gets filled.', 'Filled every game'), 'every game');
    expect(dedupAsrBoundaryOverlap('first line', 'completely new'), 'completely new');
    expect(endsWithDanglingConnector("I'm not a ratio because"), isTrue);
    expect(endsWithDanglingConnector('We are going to'), isTrue);
    expect(endsWithDanglingConnector('That is fine.'), isFalse);
  });

  test('failed initialization and probe release before the next candidate opens', () async {
    final selected = <String>[];
    final provider = SherpaOnnxOfflineSpeechProvider(
      bundle: bundle('broken'),
      fallbackBundles: [bundle('silent'), bundle('ok'), bundle('unused')],
      recognizerFactoryOverride: _createRecognizer,
      onModelReady: selected.add,
    );
    final kills = SherpaOnnxOfflineSpeechProvider.forcedWorkerKillCount;
    final session = await provider.open(request);
    await session.cancel();
    expect(selected, ['ok']);
    expect(await log.readAsLines(), [
      'broken zipformer2',
      'silent zipformer2',
      ...List.filled(12, 'silent probe'),
      'silent free stream',
      'silent free recognizer',
      'ok zipformer2',
      'ok probe',
      'ok decode',
      'ok free stream',
      'ok free stream',
      'ok free recognizer',
    ]);
    expect(SherpaOnnxOfflineSpeechProvider.forcedWorkerKillCount, kills);
  });

  test('startup timeout interrupts the probe and frees native handles before fallback', () async {
    final kills = SherpaOnnxOfflineSpeechProvider.forcedWorkerKillCount;
    final provider = SherpaOnnxOfflineSpeechProvider(
      bundle: bundle('slow'),
      fallbackBundles: [bundle('ok')],
      startupTimeout: const Duration(seconds: 1),
      recognizerFactoryOverride: _createRecognizer,
    );
    final session = await provider.open(request);
    await session.cancel();
    final events = await log.readAsLines();
    expect(events.where((e) => e == 'slow probe').length, inInclusiveRange(1, 11));
    expect(
      events,
      containsAllInOrder(['slow free stream', 'slow free recognizer', 'ok zipformer2', 'ok free recognizer']),
    );
    expect(SherpaOnnxOfflineSpeechProvider.forcedWorkerKillCount, kills);
  });

  test('2.0s HLS burst of 96 tiny 21.3ms frames coalesces cleanly without spurious backpressure resets', () async {
    final provider = SherpaOnnxOfflineSpeechProvider(
      bundle: bundle('burst'),
      recognizerFactoryOverride: _createRecognizer,
    );
    final session = await provider.open(request);
    final finals = <SpeechFinal>[];
    final sub = session.events.listen((ev) {
      if (ev is SpeechFinal) finals.add(ev);
    });

    // Send 96 contiguous 21.3ms PCM chunks (341 samples each = 32,736 samples ~= 2.046s),
    // mirroring a single Twitch 2.0s HLS .ts segment decoded frame-by-frame by MediaCodec.
    final pcmFrame = Uint8List(341 * 2);
    for (var i = 0; i < 96; i++) {
      await session.send(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: i + 1,
          mediaStartUs: MediaTimeUs(i * 21333),
          durationUs: 21333,
          format: AudioFormat.pcm16kMono,
          data: pcmFrame,
        ),
      );
    }
    await session.finishInput();
    await sub.cancel();
    await session.cancel();

    final events = await log.readAsLines();
    final acceptedTotal = events
        .where((e) => e.startsWith('burst accept '))
        .map((e) => int.parse(e.split(' ').last))
        .fold<int>(0, (sum, n) => sum + n);
    // 96 * 341 = 32,736 live samples (+ 4,800 tail silence samples from finishInput flush).
    expect(acceptedTotal, greaterThanOrEqualTo(96 * 341));
    expect(finals, hasLength(1));
    expect(finals.single.text, 'Complete two second HLS sentence.');
    // Only the normal endpoint reset + finishInput reset should occur (zero mid-burst backpressure resets).
    expect(events.where((e) => e == 'burst reset').length, lessThanOrEqualTo(2));
  });

  test('discontinuity send superseded by concurrent reset never feeds stale audio into newer epoch', () async {
    final provider = SherpaOnnxOfflineSpeechProvider(
      bundle: bundle('burst'),
      recognizerFactoryOverride: _createRecognizer,
    );
    final session = await provider.open(request);
    final resettable = session as ResettableSpeechSession;

    final staleSend = session.send(
      TimedAudioFrame(
        epoch: const TranslationEpoch(),
        sequence: 1,
        mediaStartUs: const MediaTimeUs(0),
        durationUs: 50000,
        format: AudioFormat.pcm16kMono,
        data: Uint8List(800 * 2),
        discontinuity: true,
      ),
    );
    final newerReset = resettable.reset();
    await Future.wait([staleSend, newerReset]);
    await session.cancel();

    final events = await log.readAsLines();
    // Stale discontinuity frame (800 samples) must be dropped after newer reset preempted it.
    expect(events.where((e) => e == 'burst accept 800'), isEmpty);
  });

  test('decoder-reported discontinuity never coalesces across boundary and resets worker between chunks', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('pure_live/test_aac_discontinuity');
    var decodeCall = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'open' || call.method == 'reset' || call.method == 'close') return true;
      if (call.method == 'decodeWithMeta') {
        decodeCall++;
        final sampleCount = decodeCall == 3 ? 333 : (decodeCall == 4 ? 444 : 222);
        return <String, Object?>{
          'owned': true,
          'pcm': Float32List(sampleCount).buffer.asUint8List(),
          'firstOutputPtsUs': decodeCall * 20000,
          'discontinuity': decodeCall == 4,
        };
      }
      if (call.method == 'flush') {
        return <String, Object?>{'owned': true, 'pcm': Uint8List(0), 'droppedFrames': 0, 'discontinuity': false};
      }
      return null;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    final provider = SherpaOnnxOfflineSpeechProvider(
      bundle: bundle('burst'),
      recognizerFactoryOverride: _createRecognizer,
      aacChannelOverride: channel,
    );
    final session = await provider.open(request);
    const aacFmt = AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2);
    for (var i = 1; i <= 4; i++) {
      await session.send(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: i,
          mediaStartUs: MediaTimeUs(i * 21333),
          durationUs: 21333,
          format: aacFmt,
          data: Uint8List.fromList([0xFF, 0xF1, 0x50, 0x80]),
        ),
      );
    }
    await session.finishInput();
    await session.cancel();

    final events = await log.readAsLines();
    final idxBefore = events.indexOf('burst accept 333');
    final idxAfter = events.indexOf('burst accept 444');
    expect(idxBefore, greaterThanOrEqualTo(0));
    expect(idxAfter, greaterThan(idxBefore));
    // Worker MUST receive an explicit reset strictly between pre-discontinuity (333) and post-discontinuity (444).
    expect(events.sublist(idxBefore + 1, idxAfter), contains('burst reset'));
  });
}
