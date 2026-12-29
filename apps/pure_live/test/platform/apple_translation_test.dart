import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/apple_translation.dart';

const _channel = MethodChannel('pure_live/apple_translation');
const _bridge = AppleTranslationBridge(channel: _channel);
const _provider = AppleNativeTextTranslator(bridge: _bridge);

TranslationRequest _request(List<String> texts, {TranslationCancelToken? token}) => TranslationRequest(
  requestId: 'request',
  epoch: const TranslationEpoch(),
  items: [for (final (i, text) in texts.indexed) TranslationItem(id: '$i', text: text)],
  targetLanguage: 'zh-CN',
  context: const TranslationContext(glossary: {'Orion': '猎户座'}, builtInSlangEnabled: false),
  cancelToken: token,
);

Map<String, Object> _reply(String text, {bool same = false}) => {
  'text': text,
  'sourceLang': same ? 'zh' : 'en',
  'latencyMs': 12,
  'sameLanguage': same,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late Object? Function(MethodCall) respond;

  setUp(() {
    calls.clear();
    respond = (_) => throw MissingPluginException();
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return respond(call);
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('probes support and reports how to install a supported language pair', () async {
    expect(_provider.capabilities.supportsBatch, isTrue);
    expect(_provider.capabilities.maxBatchItems, 16);
    var status = 'installed';
    respond = (call) => call.method == 'isSupported' ? true : {'status': status};
    expect(await _bridge.isSupported(), isTrue);
    expect(calls.single.arguments, isNull);
    for (final value in AppleTranslationStatus.values) {
      status = value.name;
      expect(await _bridge.checkAvailability(from: 'en', to: 'ja'), value);
      final health = await _provider.testConnection(sourceLanguage: 'en', targetLanguage: 'ja');
      expect(calls.last.method, 'checkAvailability');
      expect(calls.last.arguments, {'from': 'en', 'to': 'ja'});
      expect(health.ok, status == 'installed');
      expect(health.authenticated, status == 'installed' || status == 'supported');
      if (!health.ok) expect(health.errorKind, TranslationErrorKind.modelUnavailable);
      if (status == 'supported') {
        expect(health.message, contains('系统设置'));
        expect(health.message, contains('下载'));
      }
    }
  });

  test('missing plugin disables the provider and cleanup is best effort', () async {
    expect((await _provider.testConnection()).ok, isFalse);
    expect(calls.single.method, 'isSupported');
    expect(await _bridge.checkAvailability(from: 'auto', to: 'zh-CN'), AppleTranslationStatus.unavailable);
    await _bridge.releaseSessions();
    expect(calls.last.method, 'releaseSessions');
    expect(calls.last.arguments, isNull);
  });

  test('exact terms bypass native calls and the only pending item uses translate', () async {
    respond = (call) {
      final args = call.arguments as Map<Object?, Object?>;
      return _reply((args['text']! as String).replaceFirst('Find', '寻找'));
    };
    final events = await _provider.translate(_request(['Orion', 'Find Orion'])).toList();
    expect(calls.single.method, 'translate');
    expect(calls.single.arguments, {'text': 'Find 7731001', 'from': 'auto', 'to': 'zh-CN'});
    expect((events.first as TranslationResult).translatedText, '猎户座');
    final result = events.last as TranslationResult;
    expect(result.translatedText, '寻找猎户座');
    expect(result.detectedSourceLanguage, 'en');
  });

  test('restores masked batch items by ID and retries only the damaged one unmasked', () async {
    respond = (call) => call.method == 'translateBatch'
        ? {
            'items': [
              {'id': '1', ..._reply('丢失占位符')},
              {'id': '0', ..._reply('寻找 7731001')},
            ],
            'latencyMs': 24,
          }
        : _reply('观察 猎户座');
    final events = await _provider.translate(_request(['Find Orion', 'Watch Orion'])).toList();
    expect(calls.map((call) => call.method), ['translateBatch', 'translate']);
    expect(calls.first.arguments, {
      'items': [
        {'id': '0', 'text': 'Find 7731001'},
        {'id': '1', 'text': 'Watch 7731001'},
      ],
      'from': 'auto',
      'to': 'zh-CN',
    });
    expect(calls.last.arguments, {'text': 'Watch Orion', 'from': 'auto', 'to': 'zh-CN'});
    final results = events.cast<TranslationResult>();
    expect(results.map((e) => (e.itemId, e.translatedText)), [('0', '寻找猎户座'), ('1', '观察猎户座')]);
  });

  for (final missing in [true, false]) {
    test('falls back to single calls for missing or unimplemented batch (missing=$missing)', () async {
      respond = (call) {
        if (call.method == 'translateBatch') {
          if (missing) throw MissingPluginException();
          throw PlatformException(code: 'unimplemented');
        }
        return _reply('', same: calls.length == 2);
      };
      final events = await _provider.translate(_request(['你好', 'Hello'])).toList();
      expect(calls.map((call) => call.method), ['translateBatch', 'translate', 'translate']);
      final same = events.first as TranslationResult;
      expect(same.isSameLanguage, isTrue);
      expect(same.translatedText, '你好');
      expect((events.last as TranslationFailure).error.kind, TranslationErrorKind.protocol);
    });
  }

  test('maps only missing packs and unsupported languages to model errors', () async {
    for (final code in ['model_not_downloaded', 'unsupported_language', 'unavailable']) {
      respond = (_) => throw PlatformException(code: code);
      final event = await _provider.translate(_request(['Hello', 'Goodbye'])).single;
      final kind = code == 'unavailable' ? TranslationErrorKind.protocol : TranslationErrorKind.modelUnavailable;
      expect((event as TranslationFailure).error.kind, kind);
    }
    expect(calls.map((call) => call.method), everyElement('translateBatch'));
  });

  test('cancellation suppresses fast hits, late replies and retries', () async {
    final token = TranslationCancelToken();
    respond = (_) {
      token.cancel();
      return _reply('丢失占位符');
    };
    expect(await _provider.translate(_request(['Find Orion'], token: token)).toList(), isEmpty);
    expect(await _provider.translate(_request(['Orion', 'Hello'], token: token)).toList(), isEmpty);
    expect(calls, hasLength(1));
  });
}
