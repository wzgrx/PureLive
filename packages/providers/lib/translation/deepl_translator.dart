import 'dart:async';
import 'dart:convert';

import 'package:astra_contracts/astra_contracts.dart';

import 'translation_http.dart';

/// DeepL Free & Pro REST API text translator adapter.
///
/// Fixes applied:
/// - **P2-5**: Counts Unicode code points (`runes.length`) and prefers `billed_characters`.
/// - **P2-6**: Reports `authenticated: false` on HTTP 403 as well as 401.
/// - **P2-8**: Uses the LAST 3 committed sentences for context (not oldest 3).
final class DeepLTextTranslator implements CostEstimatingTextTranslator {
  DeepLTextTranslator({
    required this.apiKey,
    this.id = 'deepl',
    this.displayName = 'DeepL',
    bool? isPro,
    Uri? customBaseUri,
    this.centsPer1MChars = 2500.0,
    TranslationHttpClient? httpClient,
  }) : isPro = isPro ?? !apiKey.trim().endsWith(':fx'),
       _baseUri =
           customBaseUri ??
           Uri.parse(
             (isPro ?? !apiKey.trim().endsWith(':fx'))
                 ? 'https://api.deepl.com/v2'
                 : 'https://api-free.deepl.com/v2',
           ),
       _http = httpClient ?? IoTranslationHttpClient();

  @override
  final String id;

  @override
  final String displayName;

  @override
  TranslationMode get mode => TranslationMode.cloudByok;

  final String apiKey;
  final bool isPro;
  final Uri _baseUri;
  final double centsPer1MChars;
  final TranslationHttpClient _http;

  @override
  TextCapabilities get capabilities => const TextCapabilities(
    supportsStreaming: false,
    supportsBatch: true,
    supportsContextWindow: true,
    supportsGlossary: false,
    supportsSourceLanguageDetection: true,
    maxBatchItems: 32,
    maxBatchChars: 4000,
    maxContextSentences: 3,
    supportedTargetLanguages: {
      'zh-CN',
      'zh-TW',
      'en',
      'en-US',
      'en-GB',
      'ja',
      'ko',
      'de',
      'fr',
      'es',
    },
  );

  @override
  double estimateRequestCostCents({
    required int inputChars,
    int itemCount = 1,
  }) {
    if (!isPro || inputChars <= 0) return 0.0;
    return (inputChars * centsPer1MChars) / 1000000.0;
  }

  Map<String, String> _headers() => {
    'Authorization': 'DeepL-Auth-Key ${apiKey.trim()}',
    'Accept': 'application/json',
  };

  static String mapLanguageCode(String code, {required bool isTarget}) {
    final norm = code.trim().toLowerCase();
    return switch (norm) {
      'zh' || 'zh-cn' || 'zh-hans' => isTarget ? 'ZH-HANS' : 'ZH',
      'zh-tw' || 'zh-hant' || 'zh-hk' => isTarget ? 'ZH-HANT' : 'ZH',
      'en' => isTarget ? 'EN-US' : 'EN',
      'en-us' => isTarget ? 'EN-US' : 'EN',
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
    if (request.cancelToken?.isCancelled == true) return;
    if (apiKey.trim().isEmpty) {
      yield TranslationFailure(
        requestId: request.requestId,
        error: const TranslationError(
          TranslationErrorKind.authentication,
          '未配置 DeepL API Key',
        ),
      );
      return;
    }

    // P2-8: Select the FINAL 3 committed sentences, not the oldest 3.
    final recent = request.context.recentSentences;
    final tail = recent.length > 3 ? recent.sublist(recent.length - 3) : recent;
    final contextString = tail.map((s) => s.sourceText).join(' ');

    final body = <String, Object?>{
      'text': [for (final item in request.items) item.text],
      'target_lang': mapLanguageCode(request.targetLanguage, isTarget: true),
      if (request.sourceLanguage.isNotEmpty && request.sourceLanguage != 'auto')
        'source_lang': mapLanguageCode(request.sourceLanguage, isTarget: false),
      if (contextString.isNotEmpty) 'context': contextString,
      'show_billed_characters': true,
    };

    try {
      final resp = await _http.postJson(
        joinApiPath(_baseUri, '/translate'),
        body,
        headers: _headers(),
        cancelToken: request.cancelToken,
      );
      if (request.cancelToken?.isCancelled == true) return;
      if (!resp.isSuccess) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: mapHttpError(resp),
        );
        return;
      }

      final decoded = jsonDecode(resp.body);
      if (decoded is! Json || decoded['translations'] is! List) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: const TranslationError(
            TranslationErrorKind.protocol,
            'DeepL 响应格式无效',
          ),
        );
        return;
      }

      final list = decoded['translations'] as List;
      // P2-5: Count Unicode code points (`runes.length`), preferring server `billed_characters`.
      var billedChars = 0;
      var serverConfirmed = false;
      for (final row in list) {
        if (row is Json) {
          final bc = safeJsonInt(row['billed_characters']);
          if (bc != null && bc >= 0) {
            billedChars += bc;
            serverConfirmed = true;
          }
        }
      }
      final effectiveChars = serverConfirmed
          ? billedChars
          : request.items.fold<int>(0, (acc, e) => acc + e.text.runes.length);

      yield TranslationUsage(
        inputChars: effectiveChars,
        estimatedCostCents: isPro
            ? (effectiveChars * centsPer1MChars) / 1000000.0
            : 0.0,
        isServerConfirmed: serverConfirmed,
      );

      for (var i = 0; i < request.items.length && i < list.length; i++) {
        final row = list[i];
        if (row is! Json) continue;
        final text = safeJsonString(row['text'])?.trim() ?? '';
        if (text.isEmpty) continue;
        yield TranslationResult(
          requestId: request.requestId,
          itemId: request.items[i].id,
          translatedText: text,
          detectedSourceLanguage:
              safeJsonString(row['detected_source_language'])?.toLowerCase() ??
              '',
        );
      }
    } on TranslationError catch (e) {
      yield TranslationFailure(requestId: request.requestId, error: e);
    } on FormatException catch (e) {
      yield TranslationFailure(
        requestId: request.requestId,
        error: TranslationError(
          TranslationErrorKind.protocol,
          'DeepL JSON 解析失败: ${e.message}',
        ),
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
        // P2-6: DeepL uses HTTP 403 for invalid API keys as well as 401!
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
        message:
            'DeepL ${isPro ? 'Pro' : 'Free'} 鉴权通过 · 延迟 ${resp.latencyMs} ms',
      );
    } on TranslationError catch (e) {
      return ProviderHealthResult(
        ok: false,
        authenticated: false,
        latencyMs: 0,
        message: e.message,
        errorKind: e.kind,
      );
    }
  }
}
