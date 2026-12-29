import 'dart:io';

import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';

/// Availability of an Apple Translation language pair.
enum AppleTranslationStatus {
  /// The language pack is ready for offline use.
  installed,

  /// The language pack can be downloaded.
  supported,

  /// Apple does not support this pair.
  unsupported,

  /// The framework or native plugin is unavailable.
  unavailable,
}

/// Native translation and timing for a single item or its enclosing batch.
typedef AppleTranslationOutput = ({String text, String sourceLang, int latencyMs, bool sameLanguage});

/// Method channel for Apple's on-device Translation framework.
final class AppleTranslationBridge {
  /// An injected channel also enables offline tests on non-Apple hosts.
  const new({this._channel});

  final MethodChannel? _channel;
  MethodChannel get _methods => _channel ?? const MethodChannel('pure_live/apple_translation');
  bool get _available => _channel != null || Platform.isIOS || Platform.isMacOS;

  /// Checks framework availability on the current OS version.
  Future<bool> isSupported() async {
    if (!_available) return false;
    try {
      return await _methods.invokeMethod<bool>('isSupported') ?? false;
    } on Object {
      return false;
    }
  }

  /// Checks a language pair without starting a download.
  Future<AppleTranslationStatus> checkAvailability({required String from, required String to}) async {
    if (!_available) return AppleTranslationStatus.unavailable;
    try {
      final result = await _methods.invokeMapMethod<String, Object?>('checkAvailability', {'from': from, 'to': to});
      return switch (result?['status']) {
        'installed' => AppleTranslationStatus.installed,
        'supported' => AppleTranslationStatus.supported,
        'unsupported' => AppleTranslationStatus.unsupported,
        _ => AppleTranslationStatus.unavailable,
      };
    } on Object {
      return AppleTranslationStatus.unavailable;
    }
  }

  AppleTranslationOutput _decode(Map<Object?, Object?> item, String from, int latencyMs) => (
    text: item['text'] as String? ?? '',
    sourceLang: item['sourceLang'] as String? ?? from,
    latencyMs: latencyMs,
    sameLanguage: item['sameLanguage'] == true,
  );

  /// Translates one string, preserving native error codes for the provider.
  Future<AppleTranslationOutput> translate({
    required String text,
    String from = 'auto',
    String to = 'zh-CN',
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final result = await _methods
        .invokeMapMethod<String, Object?>('translate', {'text': text, 'from': from, 'to': to})
        .timeout(timeout);
    return _decode(result ?? const {}, from, result?['latencyMs'] as int? ?? 0);
  }

  /// Indexes replies by ID because the native session can complete items out of order.
  Future<({Map<String, AppleTranslationOutput> items, int latencyMs})> translateBatch({
    required List<({String id, String text})> items,
    String from = 'auto',
    String to = 'zh-CN',
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final result = await _methods
        .invokeMapMethod<String, Object?>('translateBatch', {
          'items': [
            for (final item in items) {'id': item.id, 'text': item.text},
          ],
          'from': from,
          'to': to,
        })
        .timeout(timeout);
    final latencyMs = result?['latencyMs'] as int? ?? 0;
    final replies = result?['items'] as List<Object?>? ?? const [];
    return (
      items: {
        for (final reply in replies.whereType<Map<Object?, Object?>>())
          reply['id']! as String: _decode(reply, from, latencyMs),
      },
      latencyMs: latencyMs,
    );
  }

  /// Releases cached native sessions on a best-effort basis.
  Future<void> releaseSessions() async {
    if (!_available) return;
    try {
      await _methods.invokeMethod<void>('releaseSessions').timeout(const Duration(seconds: 5));
    } on Object {
      // Cleanup must not interrupt playback.
    }
  }
}

/// Offline text translation with Apple system language packs.
final class AppleNativeTextTranslator implements TextTranslator {
  /// Creates an Apple Translation provider.
  const new({this.bridge = const AppleTranslationBridge()});

  /// Native translation bridge.
  final AppleTranslationBridge bridge;

  @override
  String get id => 'offline_apple_translation';

  @override
  String get displayName => 'Apple 系统离线翻译';

  @override
  TranslationMode get mode => TranslationMode.localOffline;

  @override
  TextCapabilities get capabilities =>
      const TextCapabilities(supportsGlossary: true, usesLightweightNativeChatExecutor: true);

  @override
  Future<ProviderHealthResult> testConnection({String targetLanguage = 'zh-CN', String sourceLanguage = 'auto'}) async {
    final watch = Stopwatch()..start();
    final status = await bridge.isSupported()
        ? await bridge.checkAvailability(from: sourceLanguage, to: targetLanguage)
        : AppleTranslationStatus.unavailable;
    final installed = status == AppleTranslationStatus.installed;
    return ProviderHealthResult(
      ok: installed,
      authenticated: installed || status == AppleTranslationStatus.supported,
      latencyMs: watch.elapsedMilliseconds,
      errorKind: installed ? null : TranslationErrorKind.modelUnavailable,
      message: switch (status) {
        AppleTranslationStatus.installed => 'Apple 离线翻译语言包已安装',
        AppleTranslationStatus.supported => '请在 Apple 系统设置中下载所需的翻译语言包后重试',
        AppleTranslationStatus.unsupported => 'Apple 翻译不支持此语言组合，请更换语言',
        AppleTranslationStatus.unavailable => 'Apple 翻译不可用，请检查系统版本（iOS/iPadOS 18 或 macOS 15 及以上）',
      },
    );
  }

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) async* {
    final ctx = request.context;
    final from = request.sourceLanguage;
    final to = request.targetLanguage;
    final applySlangFixes = ctx.builtInSlangEnabled && ctx.enabledSlangPacks.isNotEmpty;
    final pending = <({TranslationItem item, ProtectedTranslationInput input})>[];
    bool cancelled() => request.cancelToken?.isCancelled ?? false;

    for (final item in request.items) {
      if (cancelled()) return;
      final exact = GlossaryTermProtector.matchExact(
        cleanedText: item.text.trim(),
        userGlossary: ctx.glossary,
        userGlossaryEntries: ctx.glossaryEntries,
        sourceLanguage: from,
        targetLanguage: to,
        builtInSlangEnabled: ctx.builtInSlangEnabled,
        enabledSlangPacks: ctx.enabledSlangPacks,
      );
      if (exact != null && exact.isNotEmpty) {
        yield TranslationResult(requestId: request.requestId, itemId: item.id, translatedText: exact);
        continue;
      }
      final input = GlossaryTermProtector.protect(
        text: item.text,
        userGlossary: ctx.glossary,
        userGlossaryEntries: ctx.glossaryEntries,
        sourceLanguage: from,
        targetLanguage: to,
        builtInSlangEnabled: ctx.builtInSlangEnabled,
        enabledSlangPacks: ctx.enabledSlangPacks,
      );
      pending.add((item: item, input: input));
    }

    if (cancelled()) return;
    try {
      Map<String, AppleTranslationOutput>? batch;
      if (pending.length > 1) {
        try {
          final result = await bridge.translateBatch(
            items: [for (final p in pending) (id: p.item.id, text: p.input.maskedText)],
            from: from,
            to: to,
          );
          batch = result.items;
        } on MissingPluginException {
          // Older plugins may only implement single-item translation.
        } on PlatformException catch (e) {
          if (e.code != 'unimplemented') rethrow;
        }
      }

      for (final (:item, :input) in pending) {
        if (cancelled()) return;
        var reply = batch == null ? await bridge.translate(text: input.maskedText, from: from, to: to) : batch[item.id];
        if (cancelled()) return;
        var text = reply?.text.trim() ?? '';
        if (reply != null && !reply.sameLanguage && text.isNotEmpty) {
          final restored = GlossaryTermProtector.restore(
            text,
            input,
            targetLanguage: to,
            applySlangFixes: applySlangFixes,
          );
          text = restored.text;
          if (!restored.allTokensRestored) {
            reply = await bridge.translate(text: item.text, from: from, to: to);
            if (cancelled()) return;
            text = to.trim().toLowerCase().startsWith('zh')
                ? GlossaryTermProtector.polishChineseTranslation(reply.text, applySlangFixes: applySlangFixes)
                : reply.text.trim();
          }
        }
        if (reply == null || (!reply.sameLanguage && text.isEmpty)) {
          yield TranslationFailure(
            requestId: request.requestId,
            error: const TranslationError(TranslationErrorKind.protocol, 'Apple 翻译返回空结果'),
          );
          continue;
        }
        yield TranslationResult(
          requestId: request.requestId,
          itemId: item.id,
          translatedText: reply.sameLanguage ? item.text : text,
          detectedSourceLanguage: reply.sourceLang,
          isSameLanguage: reply.sameLanguage,
        );
      }
    } on Object catch (e) {
      if (cancelled()) return;
      final kind = switch (e) {
        PlatformException(code: 'model_not_downloaded' || 'unsupported_language') =>
          TranslationErrorKind.modelUnavailable,
        _ => TranslationErrorKind.protocol,
      };
      yield TranslationFailure(
        requestId: request.requestId,
        error: TranslationError(kind, e is PlatformException ? e.message ?? e.code : 'Apple 翻译失败'),
      );
    }
  }
}
