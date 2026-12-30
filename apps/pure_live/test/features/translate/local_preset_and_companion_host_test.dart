import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_host_helpers.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

import '../../support.dart';

final class _Http extends Fake implements StreamingTranslationHttpClient {
  @override
  Future<TranslationHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  }) async => const TranslationHttpResponse(statusCode: 200, body: '{"data":[{"id":"deepseek-flash"}]}', latencyMs: 7);

  @override
  Stream<TranslationSseEvent> postJsonSse(
    Uri uri,
    Map<String, Object?> body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) async* {
    throw const TranslationError(TranslationErrorKind.protocol, 'broken stream');
  }

  @override
  Future<TranslationHttpResponse> postJson(
    Uri uri,
    Map<String, Object?> body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) async {
    expect(uri.path, '/v1/pair');
    expect(body, {'code': '123456'});
    expect(headers, isNot(contains('Authorization')));
    return const TranslationHttpResponse(statusCode: 200, body: '{"token":"candidate"}');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TranslationHost host;
  late TranslationSecretStore secrets;
  final http = _Http();
  setUp(() async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    addTearDown(store.close);
    secrets = store.translation.secrets;
    host = TranslationHost(store: store, httpClient: http, observeLifecycle: false);
    addTearDown(host.dispose);
    await host.ready;
  });

  for (final preset in [OpenAiProviderPreset.ollama, OpenAiProviderPreset.llamaServer]) {
    test('T-05: $preset uses local ASR and free BYOK translation', () async {
      final cloud = host.cloudSelection.copyWith(textPreset: preset);
      await host.saveCloudConfig(selection: cloud);
      final text = await buildCloudTextTranslator(cloud: cloud, secrets: secrets, http: http);
      expect(text?.mode, TranslationMode.cloudByok);
      expect((text! as CostEstimatingTextTranslator).estimateRequestCostCents(inputChars: 1000), 0);
      expect(host.usesLocalAsr, isTrue);
    });
  }

  test('T-05: migrate only DeepSeek and reset model on provider changes', () {
    final cloud = CloudProviderSelection.fromJson({'textPreset': 'deepseek', 'textModel': 'deepseek-chat'});
    expect(cloud.textModel, 'deepseek-flash');
    expect(host.cloudSelection.textModel, 'deepseek-flash');
    final qwen = cloud.copyWith(textPreset: OpenAiProviderPreset.qwen);
    expect(qwen.textModel, OpenAiProviderPreset.qwen.defaultModel);
    final custom = qwen.copyWith(textModel: 'deepseek-chat');
    expect(CloudProviderSelection.fromJson(custom.toJson()).textModel, 'deepseek-chat');
    final deepl = custom.copyWith(useDeepL: true, deepLGlossaryId: 'g', deepLModelType: 'quality_optimized');
    expect(deepl.textModel, 'deepl-api');
    expect(CloudProviderSelection.fromJson(deepl.toJson()).toJson(), deepl.toJson());
    expect(deepl.copyWith(useDeepL: false).textModel, qwen.textModel);
  });

  test('T-05: validate the host and normalize pins before writing credentials', () async {
    const url = 'https://localhost';
    Future<void> save(String host, String pin) =>
        secrets.writeCompanionCredentials(host: host, token: 'saved', tlsFingerprint: pin);
    await save(url, List.filled(32, 'AB').join(':'));
    await expectLater(save('https:///missing', ''), throwsArgumentError);
    await expectLater(save('ftp://localhost', ''), throwsArgumentError);
    await expectLater(save(url, '1234'), throwsArgumentError);
    await expectLater(save(url, 'zz' * 32), throwsArgumentError);
    expect((await secrets.readCompanionCredentials())?.tlsFingerprint, 'ab' * 32);
    final creds = await host.exchangeCompanionPairingCode(host: url, pairingCode: '123456');
    expect(creds.token, 'candidate');
    final probe = await host.probeCompanionConfig(host: url, token: creds.token);
    expect(probe.ok, isFalse);
    expect((await secrets.readCompanionCredentials())?.token, 'saved');
  });

  test('T-05: a successful catalog lookup cannot mask a failed streaming probe', () async {
    await host.saveCloudConfig(selection: host.cloudSelection, apiKey: 'test');
    final result = await host.testConnection();
    expect(result.ok, isFalse);
    expect(result.authenticated, isTrue);
    expect(result.latencyMs, 7);
    expect(result.errorKind, TranslationErrorKind.protocol);
    expect(host.connectionSummary, startsWith('连接失败 · 探针未通过'));
  });

  test('T-05: a separate speech provider needs its own key', () async {
    final cloud = host.cloudSelection.copyWith(speechPreset: CloudSpeechPreset.deepgramNova3);
    await host.saveCloudConfig(selection: cloud, apiKey: 'text');
    final result = await host.testConnection();
    expect(result.ok, isFalse);
    expect(result.errorKind, TranslationErrorKind.authentication);
    expect(cloud.realtimeWsUrl, startsWith('wss://'));
  });
}
