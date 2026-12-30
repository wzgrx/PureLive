import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart' show LiveStore;
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/offline_sherpa_speech.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_host_helpers.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_offline_controller.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../../support.dart' show FakeCipher;

final class _Http extends Fake implements TranslationHttpClient;

final class _SpeechSecrets extends Fake implements TranslationSecretStore {
  final keys = <String, String>{};
  final endpoints = <String, String>{};

  @override
  Future<String?> readApiKey(String providerId) async => keys[providerId];

  @override
  Future<String?> readCustomEndpoint(String providerId) async => endpoints[providerId];
}

// Run the real worker and its control loop with observable stand-ins for the native handles.
final class _Recognizer extends Fake implements sherpa.OnlineRecognizer {
  new(this.name, this.log, this.transcript);
  final String transcript;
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
    text: _acceptedSamples < 32000
        ? ''
        : transcript.isEmpty
        ? 'Complete two second HLS sentence.'
        : _acceptedSamples >= 56000
        ? '$transcript More speech.'
        : transcript,
    tokens: const [],
    timestamps: const [],
  );

  @override
  bool isEndpoint(sherpa.OnlineStream stream) => _acceptedSamples >= (transcript.isEmpty ? 32000 : 56000);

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
  void inputFinished() {}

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
  final model = config.model.transducer;
  final rec = _Recognizer(model.encoder, File(config.model.tokens), model.decoder)..record(config.model.modelType);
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

  ZipformerBundlePaths bundle(String name, {String text = '', String type = 'zipformer2'}) =>
      ZipformerBundlePaths(modelId: name, encoder: name, decoder: text, joiner: '', tokens: log.path, modelType: type);
  const request = SpeechRequest(epoch: TranslationEpoch(), mode: SpeechMode.streamingAsr);

  test('health requires every transducer file to exist and be non-empty', () async {
    final joiner = File('${root.path}/joiner');
    final provider = SherpaOnnxOfflineSpeechProvider(
      bundle: ZipformerBundlePaths(
        modelId: 'local',
        encoder: log.path,
        decoder: log.path,
        joiner: joiner.path,
        tokens: log.path,
      ),
    );
    await log.writeAsString('model');
    final missing = await provider.testConnection();
    expect(missing.ok, isFalse);
    expect(missing.errorKind, TranslationErrorKind.modelUnavailable);
    await joiner.create();
    expect((await provider.testConnection()).ok, isFalse);
    await joiner.writeAsString('weights');
    expect((await provider.testConnection()).ok, isTrue);
  });

  test('a config change during open cancels and frees the superseded worker', () async {
    var epoch = 1;
    final provider = SherpaOnnxOfflineSpeechProvider(
      bundle: bundle('ok'),
      configEpochProvider: () => epoch,
      recognizerFactoryOverride: _createRecognizer,
      onModelReady: (_) => fail('stale worker reported ready'),
    );
    final opening = provider.open(request);
    epoch++;
    await expectLater(
      opening,
      throwsA(isA<TranslationError>().having((e) => e.kind, 'kind', TranslationErrorKind.cancelled)),
    );
    expect((await log.readAsLines()).last, 'ok free recognizer');
  });

  TimedAudioFrame audio(int samples, int startUs) => TimedAudioFrame(
    epoch: const TranslationEpoch(),
    sequence: startUs,
    mediaStartUs: MediaTimeUs(startUs),
    durationUs: samples * 1000000 ~/ 16000,
    format: AudioFormat.pcm16kMono,
    data: Uint8List(samples * 2)..fillRange(0, samples * 2, 16),
  );

  test('final times follow media samples and language follows script or Latin hint', () async {
    for (final (hint, text, expected) in [
      ('fr', 'Bonjour', 'fr'),
      ('es', 'Hola', 'es'),
      ('vi', 'Xin chào', 'vi'),
      ('auto', 'Московская фирма<unk>Скала технологий', 'ru'),
      ('auto', 'สวัสดี', 'th'),
    ]) {
      final provider = SherpaOnnxOfflineSpeechProvider(
        bundle: bundle('burst', text: text),
        recognizerFactoryOverride: _createRecognizer,
      );
      final session = await provider.open(
        SpeechRequest(epoch: request.epoch, mode: request.mode, sourceLanguage: hint),
      );
      final events = session.events.where((e) => e is SpeechFinal).cast<SpeechFinal>().toList();
      await session.send(audio(32000, 7000000));
      await session.finishInput();
      await session.cancel();
      final result = (await events).single;
      expect(result.detectedLanguage, expected);
      expect(result.text, text.replaceAll('<unk>', ' '));
      expect((result.startUs!.us, result.endUs!.us), (7000000, 9000000));
    }
  });

  test('Nemotron soft commit retains the stream and emits only the new suffix', () async {
    final provider = SherpaOnnxOfflineSpeechProvider(
      bundle: bundle('burst', type: 'online_nemo_transducer', text: 'We are watching faker.'),
      recognizerFactoryOverride: _createRecognizer,
    );
    final session = await provider.open(
      SpeechRequest(epoch: request.epoch, mode: request.mode, glossary: const {'faker': 'Faker'}),
    );
    final events = session.events.where((e) => e is SpeechFinal).cast<SpeechFinal>().toList();
    await session.send(audio(40000, 1000000));
    await session.send(audio(16000, 3500000));
    await session.finishInput();
    await session.cancel();
    final finals = await events;
    expect(finals.map((e) => e.text), ['We are watching Faker.', 'More speech.']);
    expect(finals.first.endUs!.us, 3500000);
    expect(finals.last.startUs!.us, 3500000);
    expect(finals.last.endUs!.us, 4500000);
  });

  test('Sherpa reads the current silence level on open and reports worker VAD status', () async {
    var level = SilenceGateLevel.standard;
    final statuses = <(bool, String?)>[];
    final provider = SherpaOnnxOfflineSpeechProvider(
      bundle: bundle('ok'),
      recognizerFactoryOverride: _createRecognizer,
      silenceGateLevelProvider: () => level,
      onVadStatus: ({required active, fallbackReason}) => statuses.add((active, fallbackReason)),
    );
    for (level in [SilenceGateLevel.strict, SilenceGateLevel.standard]) {
      final session = await provider.open(request);
      await session.cancel();
      expect((session as dynamic).silenceGateLevel, level);
    }
    expect(statuses, [(false, null), (false, null)]);
  });

  test('bundled Silero v6.3 replaces stale v5 after checksum verification', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final offline = TranslationOfflineController(modelRootDir: root, onChanged: () {});
    final stale = await File('${root.path}/silero_vad_v5.onnx').writeAsString('stale');
    final target = File('${root.path}${Platform.pathSeparator}silero_vad_v6_3.onnx');
    expect(await offline.ensureBundledSileroVadPath(), target.absolute.path);
    expect((await sha256.bind(target.openRead()).single).toString(), OfflineModelCatalog.sileroVad.sha256);
    expect(stale.existsSync(), isFalse);
  });

  test('HY-MT reserves a thread for active ASR on Android and smaller desktops', () {
    const threads = TranslationOfflineController.resolveHyMtThreads;
    expect(threads(platform: TargetPlatform.android, asrActive: true), 1);
    expect(threads(platform: TargetPlatform.android, asrActive: false), 2);
    expect(threads(platform: TargetPlatform.linux, asrActive: true, cpuCores: 4), 1);
    expect(threads(platform: TargetPlatform.windows, asrActive: false, cpuCores: 4), 2);
    expect(threads(platform: TargetPlatform.macOS, asrActive: true, cpuCores: 8), 4);
  });

  test('retired HY-MT1.5 files and preferences are ignored', () async {
    const retired = 'hy-mt1.5-1.8b-q4km';
    final offline = TranslationOfflineController(modelRootDir: root, onChanged: () {});
    final dir = await Directory('${root.path}/$retired').create();
    await File('${dir.path}/.ready').writeAsString('ready');
    await File('${dir.path}/$retired.gguf').writeAsString('legacy');
    offline.hydrateLocalOverrides(preferredHyMtModelId: retired);
    expect(offline.preferredHyMtModelId, isEmpty);
    offline.setPreferredHyMtModelId(retired);
    expect(offline.preferredHyMtModelId, isEmpty);
    expect(offline.resolveInstalledHyMtModelRaw(), isNull);
  });

  test('Peel and TinyASR use sliding windows and lead compatible mobile packs', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final offline = TranslationOfflineController(modelRootDir: root, onChanged: () {});
    Future<void> install(String id, List<String> files) async {
      final dir = await Directory('${root.path}/$id').create();
      for (final file in [...files, '.ready']) {
        await File('${dir.path}/$file').writeAsString('test');
      }
    }

    for (final peel in TinyAsrModelCatalog.peelModels) {
      await install(peel.modelId, [
        'encoder.int8.onnx',
        'decoder.int8.onnx',
        'joiner.int8.onnx',
        'tokens.txt',
        'bpe.vocab',
      ]);
    }
    for (final pack in TinyAsrModelCatalog.gzipSpecsById.values) {
      await install(pack.modelId, [pack.localFile]);
    }
    await install(OfflineModelCatalog.senseVoiceSmallInt8.modelId, ['model.int8.onnx', 'tokens.txt']);
    await install(OfflineModelCatalog.dolphinSmallCtcInt8.modelId, ['model.int8.onnx', 'tokens.txt']);
    final en = offline.resolveReadyAsrCandidates('en');
    expect(en.take(2).map((b) => b.modelId), TinyAsrModelCatalog.peelModels.map((m) => m.modelId));
    expect(en.first.isOfflineSliding, isTrue);
    expect(en.first.bpeVocab, endsWith('bpe.vocab'));
    for (final lang in ['ja', 'ko', 'yue', 'th', 'vi']) {
      final first = offline.resolveReadyAsrCandidates(lang).first;
      expect(first.modelId, 'tinyasr-${lang == 'th' ? 'th-lo' : lang}');
      expect(first.isOfflineSliding, isTrue);
    }
    expect(offline.resolveReadyAsrCandidates('auto').last.tinyLidModelPath, endsWith('tinylid.bin'));
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(offline.resolveReadyAsrCandidates('en').first.modelId, OfflineModelCatalog.peelListen1_71mbEnInt8.modelId);
  });

  test('only committed candidates enter the language-specific priority list', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('pure_live/offline_translate');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var ramGiB = 8;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => switch (call.method) {
        'isSupported' => true,
        'getDeviceTelemetry' => {'totalRamBytes': ramGiB << 30},
        _ => null,
      },
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    final offline = TranslationOfflineController(modelRootDir: root, onChanged: () {});
    final models = OfflineModelCatalog.runnableAsrModels.where(
      (m) => !m.modelId.startsWith('tinyasr-') && !m.modelId.startsWith('peel-'),
    );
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
    await offline.refresh();
    final [parakeet, xAsr, paraformerGeneral, senseVoice, nemotron, dolphin, parakeetV3] = models
        .map((m) => m.modelId)
        .toList();
    List<String> ids(String lang) => offline.resolveReadyAsrCandidates(lang).map((b) => b.modelId).toList();
    expect(ids('en-US'), [parakeet, senseVoice, nemotron, parakeetV3]);
    expect(offline.resolveReadyAsrCandidates('en').first.modelType, 'nemo_transducer');
    expect(ids('zh'), [xAsr, paraformerGeneral, senseVoice, dolphin]);
    expect(offline.resolveReadyAsrCandidates('zh').first.modelType, 'zipformer2');
    for (final lang in ['yue', 'ko_KR', 'ja']) {
      expect(ids(lang), [senseVoice, dolphin]);
    }
    expect(ids('th'), [dolphin]);
    expect(ids('vi'), [dolphin]);
    expect(ids('fr'), [parakeetV3, dolphin]);
    expect(ids('auto'), [senseVoice, xAsr, paraformerGeneral, parakeet, parakeetV3, dolphin, nemotron]);
    expect(
      offline.estimatedRunningRamBytesFor(sourceLanguage: 'en', includeHyMt: true),
      OfflineModelCatalog.parakeetTdt110mEnInt8.estimatedMemoryBytes +
          OfflineModelCatalog.hyMt3_18bQ4Km.estimatedMemoryBytes,
    );
    expect(
      offline.estimatedRunningRamBytesFor(sourceLanguage: 'zh', includeHyMt: false),
      OfflineModelCatalog.xAsr480msZhEnPunctInt8.estimatedMemoryBytes,
    );
    String? runtimeKey() => offline.activeAsrRuntimeKey(
      selected: offline.resolveInstalledAsrBundle(sourceLanguage: 'zh'),
      effectiveAsrLanguage: 'zh',
    );
    final initialKey = runtimeKey();
    const punct = OfflineModelCatalog.punctCtTransformerZhEnInt8;
    final dir = await Directory('${root.path}/${punct.modelId}').create();
    await File('${dir.path}/model.int8.onnx').writeAsString('model');
    expect(offline.hasInstalledPunctuationModel, isFalse);
    await File('${dir.path}/.ready').writeAsString('fingerprint');
    expect(runtimeKey(), isNot(initialKey));
    expect(
      offline.estimatedRunningRamBytesFor(sourceLanguage: 'zh'),
      OfflineModelCatalog.xAsr480msZhEnPunctInt8.estimatedMemoryBytes,
    );
    offline.setPreferredAsrModelId(paraformerGeneral);
    const extra = 95 * 1024 * 1024;
    expect(
      offline.estimatedRunningRamBytesFor(sourceLanguage: 'zh'),
      OfflineModelCatalog.paraformerZhGeneralInt8.estimatedMemoryBytes + extra,
    );
    offline.setPreferredAsrModelId('');
    expect(
      offline.estimatedRunningRamBytesFor(sourceLanguage: 'vi'),
      OfflineModelCatalog.dolphinSmallCtcInt8.estimatedMemoryBytes + extra,
    );
    expect(
      offline.estimatedRunningRamBytesFor(includeHyMt: false),
      OfflineModelCatalog.senseVoiceSmallInt8.estimatedMemoryBytes,
    );
    await offline.deletePack(punct.modelId);
    expect(runtimeKey(), initialKey);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(ids('en').first, nemotron);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    ramGiB = 12;
    await offline.refresh();
    expect(ids('en'), [nemotron, parakeetV3, parakeet, senseVoice]);
    expect(ids('auto'), [senseVoice, xAsr, paraformerGeneral, parakeet, parakeetV3, dolphin, nemotron]);
    // A manual pin is respected only when language-compatible.
    offline.setPreferredAsrModelId(parakeet);
    expect(ids('en').first, parakeet);
    expect(ids('zh').first, xAsr);
    expect(ids('yue'), [senseVoice, dolphin]);
    await File('${root.path}/$xAsr/.ready').delete();
    expect(ids('zh').first, paraformerGeneral);
    // Retired legacy model IDs normalize cleanly back to auto selection.
    offline.setPreferredAsrModelId('paraformer-zh-int8-2025-10-07');
    expect(offline.preferredAsrModelId, isEmpty);
    await File('${root.path}/$paraformerGeneral/.ready').delete();
    expect(ids('zh'), [senseVoice, dolphin]);
    await File('${root.path}/$senseVoice/.ready').delete();
    expect(ids('ko'), [dolphin]);
    await File('${root.path}/$dolphin/.ready').delete();
    expect(ids('ko'), isEmpty);
    expect(ids('yue'), isEmpty);

    // Retired legacy directories left over on upgrading devices are detected and reclaimed without touching active packs.
    final retiredDir = await Directory('${root.path}/paraformer-zh-int8-2025-10-07').create();
    await File('${retiredDir.path}/model.int8.onnx').writeAsString('legacy-weights');
    await offline.refresh();
    expect(offline.retiredLegacyBytes, 14);
    expect(await offline.clearRetiredLegacyModels(), 14);
    expect(offline.retiredLegacyBytes, 0);
    expect(retiredDir.existsSync(), isFalse);
    expect(offline.resolveReadyAsrCandidates('en').first.modelId, nemotron);
  });

  test('speech presets isolate credentials and reject invalid endpoints without fallback', () async {
    final secrets = _SpeechSecrets();
    Future<SpeechProvider?> build(CloudProviderSelection cloud) =>
        buildCloudSpeechProvider(cloud: cloud, secrets: secrets, http: _Http());
    final legacy = CloudProviderSelection.fromJson({'textPreset': 'opencodeGo', 'realtimeWsUrl': 'wss://old.test'});
    expect(legacy.speechProviderKey, legacy.textProviderKey);
    expect(legacy.speechModel, 'whisper-1');
    secrets.keys[legacy.textProviderKey] = 'text';
    secrets.endpoints[legacy.textProviderKey] = 'https://[bad';
    expect(await build(legacy), isNull);
    expect(await build(legacy.copyWith(useDeepL: true)), isNull);

    for (final preset in [CloudSpeechPreset.groqWhisperTurbo, CloudSpeechPreset.dashscopeQwenAsr]) {
      final selection = legacy.copyWith(useDeepL: preset == CloudSpeechPreset.groqWhisperTurbo, speechPreset: preset);
      expect(selection.realtimeWsUrl, isEmpty);
      final cloud = CloudProviderSelection.fromJson(selection.copyWith(realtimeWsUrl: 'wss://asr.test').toJson());
      final key = 'speech:${preset.id}';
      expect(cloud.speechProviderKey, key);
      expect(await build(cloud), isNull);
      secrets.keys[key] = preset.id;
      final provider = (await build(cloud))! as OpenAiCompatibleSpeechProvider;
      expect(provider.id, 'cloud-speech:${preset.id}');
      expect(provider.apiKey, preset.id);
      expect(provider.model, preset.defaultModel);
      expect(provider.wireProtocol, preset.wireProtocol);
      expect(
        provider.capabilities.modes.contains(SpeechMode.streamingAsr),
        preset.wireProtocol == SpeechWireProtocol.multipartTranscriptions,
      );
      expect(cloud.copyWith(clearRealtimeWsUrl: true).toJson(), isNot(contains('realtimeWsUrl')));
      secrets.endpoints[key] = 'relative/path';
      expect(await build(cloud), isNull);
    }
  });

  test('host saves separate speech credentials in the sealed store', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    addTearDown(store.close);
    final host = TranslationHost(store: store, modelRootDir: root);
    addTearDown(host.dispose);
    await host.ready;
    const cloud = CloudProviderSelection(useDeepL: true, speechPreset: CloudSpeechPreset.customOpenAiSpeech);
    await host.saveCloudConfig(selection: cloud, apiKey: 'text-key', speechApiKey: 'speech-key');
    final secrets = store.translation.secrets;
    expect(host.maskedSpeechApiKey, secrets.maskSecret('speech-key'));
    expect(host.maskedApiKey, secrets.maskSecret('text-key'));
    Future<SpeechProvider?> build() => buildCloudSpeechProvider(cloud: cloud, secrets: secrets, http: _Http());
    expect(await build(), isNull);
    await host.saveCloudConfig(selection: cloud, speechCustomEndpoint: 'https://asr.test/v1');
    expect(((await build())! as OpenAiCompatibleSpeechProvider).apiKey, 'speech-key');
  });

  test('ASR boundary dedup, CJK-Latin protection, and Paraformer normalization stay safe and idempotent', () {
    expect(dedupAsrBoundaryOverlap('tell them', 'tell them that we won'), 'that we won');
    expect(dedupAsrBoundaryOverlap('everybody gets filled.', 'Filled every game'), 'every game');
    expect(dedupAsrBoundaryOverlap('first line', 'completely new'), 'completely new');
    expect(dedupAsrBoundaryOverlap('你们一定要记住', '一定要记住这个位置'), '这个位置');
    expect(dedupAsrBoundaryOverlap('大杀特杀', '完全不同的新句子'), '完全不同的新句子');
    expect(dedupAsrBoundaryOverlap('没看ID', '记住ID好吧'), '记住ID好吧');
    expect(endsWithDanglingConnector("I'm not a ratio because"), isTrue);
    expect(endsWithDanglingConnector('We are going to'), isTrue);
    expect(endsWithDanglingConnector('That is fine.'), isFalse);

    expect(normalizeParaformerText('没看 i d 好吧没接 id，主 a 的'), '没看ID好吧没接ID，主A的');
    expect(normalizeParaformerText('记住 id 滋滋说明 a 这边打 f p s'), '记住ID滋滋说明A这边打FPS');
    expect(
      normalizeParaformerText('玩 Valorant 用 Mac mini 看 iPhone 16 a/b 测试'),
      '玩 Valorant 用 Mac mini 看 iPhone 16 a/b 测试',
    );
    expect(normalizeParaformerText('I am a cat'), 'I am a cat');
    final normalizedOnce = normalizeParaformerText('没看 i d 好吧，看 b 站打 lol');
    expect(normalizedOnce, '没看ID好吧，看B站打LOL');
    expect(normalizeParaformerText(normalizedOnce), normalizedOnce);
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
    // The flush adds 800 ms of silence after all 96 live frames.
    expect(acceptedTotal, 96 * 341 + 12800);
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
