import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';

/// Descriptor of an on-device offline neural translation language pack (ML Kit on Android).
final class OfflineLanguagePack {
  /// Creates a language pack descriptor.
  const new({required this.code, required this.label, required this.approxMb});

  /// BCP-47 language code (`en`, `ja`, `ko`, `zh`, ...).
  final String code;

  /// User-facing Chinese label.
  final String label;

  /// Approximate on-disk model size in megabytes.
  final int approxMb;
}

/// Real on-device offline neural translation bridge over `pure_live/offline_translate`.
///
/// Backed by Google ML Kit Translate on Android (~30 MB per language pack, downloaded on demand,
/// 15-40 ms local neural inference, zero API key and zero internet after download).
final class OfflineTranslateBridge {
  /// Creates a bridge bound to [channel].
  const new({this.channel = const MethodChannel('pure_live/offline_translate')});

  /// Native method channel.
  final MethodChannel channel;

  /// Curated on-device neural language packs for live streaming.
  static const List<OfflineLanguagePack> supportedPacks = [
    OfflineLanguagePack(code: 'zh', label: '简体中文（基础目标包）', approxMb: 30),
    OfflineLanguagePack(code: 'ja', label: '日语（VTuber / 游戏直播）', approxMb: 30),
    OfflineLanguagePack(code: 'ko', label: '韩语（CHZZK / SOOP）', approxMb: 30),
    OfflineLanguagePack(code: 'en', label: '英语（YouTube / Twitch / Kick）', approxMb: 30),
    OfflineLanguagePack(code: 'es', label: '西班牙语', approxMb: 30),
    OfflineLanguagePack(code: 'fr', label: '法语', approxMb: 30),
    OfflineLanguagePack(code: 'de', label: '德语', approxMb: 30),
    OfflineLanguagePack(code: 'ru', label: '俄语', approxMb: 30),
    OfflineLanguagePack(code: 'th', label: '泰语', approxMb: 30),
    OfflineLanguagePack(code: 'vi', label: '越南语', approxMb: 30),
    OfflineLanguagePack(code: 'id', label: '印尼语', approxMb: 30),
  ];

  /// Whether this host platform supports the native on-device offline neural translator.
  Future<bool> isSupported() async {
    if (!Platform.isAndroid) return false;
    try {
      return await channel.invokeMethod<bool>('isSupported') ?? false;
    } on Object {
      return false;
    }
  }

  /// Returns installed BCP-47 language codes currently stored on device.
  Future<Set<String>> listInstalled() async {
    if (!Platform.isAndroid) return const {};
    try {
      final raw = await channel.invokeMethod<List<Object?>>('listInstalled');
      if (raw == null) return const {};
      return {for (final item in raw) item.toString().toLowerCase()};
    } on Object {
      return const {};
    }
  }

  /// Downloads the real on-device neural translation model for [langCode].
  Future<void> downloadModel(String langCode) async {
    await channel.invokeMethod<Object?>('downloadModel', {'lang': langCode});
  }

  /// Deletes the downloaded neural translation model for [langCode] to reclaim storage.
  Future<void> deleteModel(String langCode) async {
    await channel.invokeMethod<Object?>('deleteModel', {'lang': langCode});
  }

  /// Runs real 100%-offline on-device translation and returns `(text, sourceLang, latencyMs)`.
  Future<({String text, String sourceLang, int latencyMs})> translate({
    required String text,
    required String sourceLang,
    required String targetLang,
    bool autoDownload = false,
  }) async {
    final res = await channel.invokeMethod<Map<Object?, Object?>>('translate', {
      'text': text,
      'from': sourceLang,
      'to': targetLang,
      'autoDownload': autoDownload,
    });
    if (res == null) throw const TranslationError(TranslationErrorKind.protocol, '本机离线翻译未返回结果');
    return (
      text: (res['text'] ?? '').toString(),
      sourceLang: (res['sourceLang'] ?? sourceLang).toString(),
      latencyMs: (res['latencyMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// PureLive [TextTranslator] executing 100% locally via [OfflineTranslateBridge].
final class OnDeviceOfflineTextTranslator implements TextTranslator {
  /// Creates an on-device offline text translator.
  const new({this.bridge = const OfflineTranslateBridge()});

  /// Native bridge.
  final OfflineTranslateBridge bridge;

  @override
  String get id => 'android_mlkit_offline';

  @override
  String get displayName => '本机离线神经网络翻译';

  @override
  TranslationMode get mode => TranslationMode.localOffline;

  @override
  TextCapabilities get capabilities => const TextCapabilities(supportsGlossary: true);

  @override
  Future<ProviderHealthResult> testConnection() async {
    final supported = await bridge.isSupported();
    if (!supported) {
      return const ProviderHealthResult(
        ok: false,
        authenticated: true,
        latencyMs: 0,
        errorKind: TranslationErrorKind.unsupportedFormat,
        message: '当前桌面平台请配置本机 llama-server / Ollama 或局域网 Companion',
      );
    }
    final installed = await bridge.listInstalled();
    if (installed.isEmpty) {
      return const ProviderHealthResult(
        ok: false,
        authenticated: true,
        latencyMs: 0,
        errorKind: TranslationErrorKind.protocol,
        message: '尚未下载离线语言包，请先在下方下载「中文 + 目标直播语种」',
      );
    }
    return ProviderHealthResult(
      ok: true,
      authenticated: true,
      latencyMs: 1,
      availableModels: installed.toList(),
      message: '已就绪 · 本机已安装 ${installed.length} 个离线语言包 (${installed.join(', ')})',
    );
  }

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) async* {
    for (final item in request.items) {
      if (request.cancelToken?.isCancelled ?? false) return;
      try {
        final res = await bridge.translate(
          text: item.text,
          sourceLang: request.sourceLanguage,
          targetLang: request.targetLanguage,
        );
        yield TranslationResult(
          requestId: request.requestId,
          itemId: item.id,
          translatedText: res.text,
          detectedSourceLanguage: res.sourceLang,
        );
      } on PlatformException catch (e) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: TranslationError(TranslationErrorKind.protocol, e.message ?? '离线翻译失败 (${e.code})'),
        );
        return;
      }
    }
  }
}
