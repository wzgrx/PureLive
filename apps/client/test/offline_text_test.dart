import 'dart:async';
import 'dart:isolate';

import 'package:astra/translation_host.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

// Exercise queue ownership without adding native libraries to Standard.
void _worker(List<Object> args) async {
  final parent = args.first as SendPort;
  final input = ReceivePort();
  parent.send(input.sendPort);
  await for (final message in input) {
    if (message == null) break;
    final (text, _) = message as (String, int);
    parent.send((text.trim(), 2, 1));
  }
  input.close();
}

void main() {
  const en = OfflineModelCatalog.marianEnZhInt8;
  const ja = OfflineModelCatalog.marianJaZhInt8;
  TranslationRequest request(String text, {String language = 'auto',
      String target = 'zh-CN', TranslationCancelToken? cancel}) => TranslationRequest(
    requestId: 'cap', epoch: const TranslationEpoch(),
    items: [TranslationItem(id: 'a', text: text)],
    context: const TranslationContext(glossary: {'Pure': '纯', 'PureLive': '纯享'}),
    sourceLanguage: language, targetLanguage: target, cancelToken: cancel,
  );

  test('capabilities never invent pairs from independent language sets', () {
    OfflineModelManifest pair(String from, String to) => OfflineModelManifest(
      modelId: from, displayName: from, version: '1', runtimeVersion: '1',
      kind: OfflineModelKind.textTranslation, license: 'fixture',
      supportedSourceLanguages: [from], supportedTargetLanguages: [to],
      downloadBytes: 1, installedBytes: 1, estimatedMemoryBytes: 1, minimumRamBytes: 1,
    );
    final matrix = OfflineLanguageMatrix(
      textModels: [pair('ja', 'zh-CN'), pair('en', 'zh-TW')],
      speech: ['ja'],
    );
    expect(matrix.canTranslate('ja-JP', 'zh-CN'), isTrue);
    expect(matrix.canTranslate('ja', 'zh-TW'), isFalse);
    expect(matrix.canTranslate('en', 'zh-CN'), isFalse);
    expect(matrix.canTranslate('auto', 'zh-TW'), isTrue);
    expect(matrix.canTranslate('auto', 'zh-TW', fromSpeech: true), isFalse);
    expect(matrix.canTranslate('auto', 'zh-CN', fromSpeech: true), isTrue);
    expect(matrix.canRecognize('en-US'), isFalse);
    expect(OfflineLanguageMatrix.sourceFor('auto', '配信', detected: 'jpn'), 'ja');
    expect(OfflineLanguageMatrix.sourceFor('auto', '配信'), 'auto');
    expect(OfflineLanguageMatrix.sourceFor('auto', 'hello', detected: 'und'), 'en');
    expect(OfflineLanguageMatrix.sourceFor('ko', 'hello', detected: 'en'), 'ko');
  });

  test('one unknown or unsupported chat line cannot swallow later results', () async {
    final provider = OfflineTextProvider(worker: _worker,
        models: () => {en.modelId: en}, paths: (_) async => {'id': en.modelId});
    addTearDown(provider.stop);
    final events = await provider.translate(const TranslationRequest(
      requestId: 'chat', epoch: TranslationEpoch(), targetLanguage: 'zh-CN',
      items: [
        TranslationItem(id: 'a', text: '配信'),
        TranslationItem(id: 'b', text: 'first'),
        TranslationItem(id: 'c', text: 'こんにちは'),
        TranslationItem(id: 'd', text: 'last'),
      ],
    )).toList();
    expect(events.whereType<TranslationResult>().map((e) => e.itemId), ['b', 'd']);
    expect(events.whereType<TranslationFailure>(), isEmpty);
    expect((events.last as TranslationUsage).inputChars, 9);
  });

  test('warm model reuse, longest term and explicit language switching', () async {
    final loads = <String>[];
    final provider = OfflineTextProvider(worker: _worker,
        models: () => {en.modelId: en, ja.modelId: ja},
        paths: (id) async {
          loads.add(id);
          return {'id': id};
        });
    addTearDown(provider.stop);
    Future<TranslationResult> result(String text, {String language = 'auto'}) async {
      final events = await provider.translate(request(text, language: language)).toList();
      expect(events.last, isA<TranslationUsage>());
      return events.first as TranslationResult;
    }
    expect((await result('PureLive!hello')).translatedText, '纯享!hello');
    expect((await result('again')).detectedSourceLanguage, 'en');
    expect((await result('配信', language: 'ja')).detectedSourceLanguage, 'ja');
    expect((await result('おはよう')).detectedSourceLanguage, 'ja');
    expect(loads, [en.modelId, ja.modelId]);
  });

  test('ambiguous source and uninstalled target never load a graph', () async {
    var attempts = 0;
    final provider = OfflineTextProvider(worker: _worker,
        models: () => {en.modelId: en},
        paths: (_) async {
          attempts++;
          return null;
        });
    addTearDown(provider.stop);
    for (final req in [request('配信'), request('hello', target: 'ko'), request('おはよう')]) {
      final event = await provider.translate(req).single as TranslationFailure;
      expect(event.error.kind, TranslationErrorKind.unsupportedLanguage);
    }
    expect(attempts, 0);
  });

  test('cancel while checking files prevents a late start', () async {
    final started = Completer<void>();
    final files = Completer<Map<String, String>?>();
    final provider = OfflineTextProvider(worker: _worker,
        models: () => {en.modelId: en}, paths: (_) {
          started.complete();
          return files.future;
        });
    addTearDown(provider.stop);
    final cancel = TranslationCancelToken();
    final pending = provider.translate(request('hello', cancel: cancel)).single;
    await started.future;
    cancel.cancel();
    files.complete({'id': en.modelId});
    expect((await pending as TranslationFailure).error.kind, TranslationErrorKind.cancelled);
    expect(provider.busy, isFalse);
  });
}
