import 'dart:async';
import 'dart:convert';

import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:live_translate/src/providers/translation_http.dart';

/// DeepL Free & Pro REST API text translator adapter.
final class DeepLTextTranslator implements CostEstimatingTextTranslator {
  /// Creates a DeepL text translator.
  new({
    required this.apiKey,
    this.id = 'deepl',
    this.glossaryId,
    this.modelType = 'prefer_quality_optimized',
    this.displayName = 'DeepL',
    bool? isPro,
    Uri? customBaseUri,
    this.centsPer1MChars = 2500.0,
    TranslationHttpClient? httpClient,
  }) : isPro = isPro ?? !apiKey.trim().endsWith(':fx'),
       _baseUri =
           customBaseUri ??
           Uri.parse(
             (isPro ?? !apiKey.trim().endsWith(':fx')) ? 'https://api.deepl.com/v2' : 'https://api-free.deepl.com/v2',
           ),
       _http = httpClient ?? IoTranslationHttpClient();

  @override
  final String id;

  @override
  final String displayName;

  @override
  TranslationMode get mode => TranslationMode.cloudByok;

  /// DeepL authentication key (`...:fx` selects Free endpoint automatically).
  final String apiKey;

  /// Optional DeepL glossary identifier.
  final String? glossaryId;

  /// DeepL model preference. Pass null to use the service default.
  final String? modelType;

  /// Whether this key targets DeepL Pro rather than Free.
  final bool isPro;
  final Uri _baseUri;

  /// Estimated Pro cost in cents per 1M characters.
  final double centsPer1MChars;
  final TranslationHttpClient _http;

  @override
  TextCapabilities get capabilities => TextCapabilities(
    supportsGlossary: glossaryId?.trim().isNotEmpty ?? false,
    supportsContextWindow: true,
    maxBatchItems: 32,
    maxBatchChars: 4000,
    maxContextSentences: 3,
    supportedTargetLanguages: const {'zh-CN', 'zh-TW', 'en', 'en-US', 'en-GB', 'ja', 'ko', 'de', 'fr', 'es'},
  );

  @override
  double estimateRequestCostCents({required int inputChars, int itemCount = 1}) {
    if (!isPro || inputChars <= 0) return 0;
    return (inputChars * centsPer1MChars) / 1000000.0;
  }

  Map<String, String> _headers() => {'Authorization': 'DeepL-Auth-Key ${apiKey.trim()}', 'Accept': 'application/json'};

  /// Maps BCP-47 language tags to DeepL API codes.
  static String mapLanguageCode(String code, {required bool isTarget}) {
    final norm = code.trim().toLowerCase();
    return switch (norm) {
      'zh' || 'zh-cn' || 'zh-hans' => isTarget ? 'ZH-HANS' : 'ZH',
      'zh-tw' || 'zh-hant' || 'zh-hk' => isTarget ? 'ZH-HANT' : 'ZH',
      'en' || 'en-us' => isTarget ? 'EN-US' : 'EN',
      'en-gb' => isTarget ? 'EN-GB' : 'EN',
      'ja' || 'ja-jp' => 'JA',
      'ko' || 'ko-kr' => 'KO',
      'pt' => isTarget ? 'PT-BR' : 'PT',
      _ => norm.split('-').first.toUpperCase(),
    };
  }

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) async* {
    if (request.items.isEmpty) return;
    if (request.cancelToken?.isCancelled ?? false) return;
    if (apiKey.trim().isEmpty) {
      yield TranslationFailure(
        requestId: request.requestId,
        error: const TranslationError(TranslationErrorKind.authentication, '未配置 DeepL API Key'),
      );
      return;
    }

    final recent = request.context.recentSentences;
    final tail = recent.length > 3 ? recent.sublist(recent.length - 3) : recent;
    final contextString = tail.map((s) => s.sourceText).join(' ');

    final source = mapLanguageCode(request.sourceLanguage, isTarget: false);
    final hasSource = source.isNotEmpty && source != 'AUTO';
    final body = <String, Object?>{
      'text': [for (final item in request.items) item.text],
      'target_lang': mapLanguageCode(request.targetLanguage, isTarget: true),
      if (hasSource) 'source_lang': source,
      if (contextString.isNotEmpty) 'context': contextString,
      if (modelType?.trim().isNotEmpty ?? false) 'model_type': modelType!.trim(),
      if (hasSource && (glossaryId?.trim().isNotEmpty ?? false)) 'glossary_id': glossaryId!.trim(),
      'show_billed_characters': true,
    };

    try {
      final resp = await _http.postJson(
        joinApiPath(_baseUri, '/translate'),
        body,
        headers: _headers(),
        cancelToken: request.cancelToken,
      );
      if (request.cancelToken?.isCancelled ?? false) return;
      if (!resp.isSuccess) {
        yield TranslationFailure(requestId: request.requestId, error: mapHttpError(resp));
        return;
      }

      final decoded = jsonDecode(resp.body);
      if (decoded is! TranslationJson || decoded['translations'] is! List) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: const TranslationError(TranslationErrorKind.protocol, 'DeepL 响应格式无效'),
        );
        return;
      }

      final list = decoded['translations']! as List;
      if (list.length != request.items.length) {
        throw const TranslationError(TranslationErrorKind.protocol, 'DeepL 返回条数与请求不匹配');
      }
      final results = <TranslationResult>[];
      var billedChars = 0;
      var serverConfirmed = true;
      for (var i = 0; i < list.length; i++) {
        final row = list[i];
        final text = row is TranslationJson ? row['text'] : null;
        if (row is! TranslationJson || text is! String || text.trim().isEmpty) {
          throw const TranslationError(TranslationErrorKind.protocol, 'DeepL 返回了空译文条目');
        }
        final count = row['billed_characters'];
        if (count is int && count >= 0) {
          billedChars += count;
        } else {
          billedChars += request.items[i].text.runes.length;
          serverConfirmed = false;
        }
        results.add(
          TranslationResult(
            requestId: request.requestId,
            itemId: request.items[i].id,
            translatedText: text.trim(),
            detectedSourceLanguage: safeJsonString(row['detected_source_language'])?.toLowerCase() ?? '',
          ),
        );
      }
      yield TranslationUsage(
        inputChars: billedChars,
        estimatedCostCents: estimateRequestCostCents(inputChars: billedChars),
        isServerConfirmed: serverConfirmed,
      );
      yield* Stream.fromIterable(results);
    } on TranslationError catch (e) {
      yield TranslationFailure(requestId: request.requestId, error: e);
    } on FormatException catch (e) {
      yield TranslationFailure(
        requestId: request.requestId,
        error: TranslationError(TranslationErrorKind.protocol, 'DeepL JSON 解析失败: ${e.message}'),
      );
    }
  }

  @override
  Future<ProviderHealthResult> testConnection() async {
    if (apiKey.trim().isEmpty) {
      return const ProviderHealthResult(
        ok: false,
        authenticated: false,
        latencyMs: 0,
        message: '未配置 DeepL API Key',
        errorKind: TranslationErrorKind.authentication,
      );
    }

    try {
      final resp = await _http.get(
        joinApiPath(_baseUri, '/usage'),
        headers: _headers(),
        timeout: const Duration(seconds: 10),
      );
      if (!resp.isSuccess) {
        final err = mapHttpError(resp);
        final authed =
            resp.statusCode != 401 &&
            resp.statusCode != 403 &&
            err.kind != TranslationErrorKind.authentication &&
            err.kind != TranslationErrorKind.permission;
        return ProviderHealthResult(
          ok: false,
          authenticated: authed,
          latencyMs: resp.latencyMs,
          message: err.message,
          errorKind: err.kind,
        );
      }
      return ProviderHealthResult(
        ok: true,
        authenticated: true,
        latencyMs: resp.latencyMs,
        message: 'DeepL ${isPro ? 'Pro' : 'Free'} 鉴权通过 · 延迟 ${resp.latencyMs} ms',
      );
    } on TranslationError catch (e) {
      return ProviderHealthResult(ok: false, authenticated: false, latencyMs: 0, message: e.message, errorKind: e.kind);
    }
  }
}
