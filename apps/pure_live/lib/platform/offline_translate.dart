import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';

/// Compact descriptor of an on-device offline neural translation language pack.
@immutable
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

/// Descriptor for an Android ML Kit on-device offline neural language pack.
@immutable
final class OfflineLanguagePackInfo {
  /// Creates a language pack descriptor.
  const new({
    required this.code,
    required this.label,
    required this.hint,
    this.approxSizeMb = 30,
    this.isPrimary = false,
  });

  /// BCP-47 language tag passed to ML Kit (`zh`, `ja`, `ko`, `en`, ...).
  final String code;

  /// Human-readable Chinese label.
  final String label;

  /// Short subtitle describing common live platforms for this language.
  final String hint;

  /// Approximate download size in megabytes.
  final int approxSizeMb;

  /// Whether shown in the primary quick-install list by default.
  final bool isPrimary;
}

/// Curated on-device offline neural translation language packs (~30 MB each).
abstract final class OfflineLanguageCatalog {
  /// Primary live-streaming languages pinned at the top.
  static const List<OfflineLanguagePackInfo> primary = [
    OfflineLanguagePackInfo(code: 'zh', label: '简体中文（基础目标包）', hint: '中译外与外译中必装目标包', isPrimary: true),
    OfflineLanguagePackInfo(
      code: 'ja',
      label: '日语（VTuber / 游戏直播）',
      hint: 'YouTube / Twitch / niconico',
      isPrimary: true,
    ),
    OfflineLanguagePackInfo(code: 'ko', label: '韩语（CHZZK / SOOP）', hint: 'CHZZK / SOOP / Twitch KR', isPrimary: true),
    OfflineLanguagePackInfo(code: 'en', label: '英语（YouTube / Twitch / Kick）', hint: '默认内置基准语种', isPrimary: true),
  ];

  /// Additional downloadable offline languages.
  static const List<OfflineLanguagePackInfo> extended = [
    OfflineLanguagePackInfo(code: 'es', label: '西班牙语', hint: 'Twitch / YouTube 西语主播'),
    OfflineLanguagePackInfo(code: 'fr', label: '法语', hint: 'Twitch / Kick 法语直播'),
    OfflineLanguagePackInfo(code: 'de', label: '德语', hint: 'Twitch 德语主播'),
    OfflineLanguagePackInfo(code: 'ru', label: '俄语', hint: 'Twitch / VK Play 俄语直播'),
    OfflineLanguagePackInfo(code: 'th', label: '泰语', hint: 'YouTube / TikTok 泰语直播'),
    OfflineLanguagePackInfo(code: 'vi', label: '越南语', hint: 'YouTube / Nimo 越南语直播'),
    OfflineLanguagePackInfo(code: 'id', label: '印尼语', hint: 'YouTube / TikTok 印尼语直播'),
  ];

  /// Full supported list.
  static const List<OfflineLanguagePackInfo> all = [...primary, ...extended];
}

/// Platform MethodChannel bridge to Android ML Kit (`pure_live/offline_translate`).
final class OfflineTranslateBridge {
  /// Creates the platform bridge.
  const new();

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

  static const MethodChannel _channel = MethodChannel('pure_live/offline_translate');

  /// Returns whether the current platform implements native on-device ML Kit translation.
  Future<bool> isSupported() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('isSupported') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Lists all installed ML Kit language pack codes on this device.
  Future<Set<String>> listInstalled() async {
    if (!await isSupported()) return const {};
    try {
      final raw = await _channel.invokeListMethod<String>('listInstalled');
      return raw == null ? const {} : raw.toSet();
    } on PlatformException {
      return const {};
    }
  }

  /// Downloads the ML Kit neural translation pack (~30 MB) for [langCode].
  Future<void> downloadModel(String langCode) async {
    await _channel.invokeMethod<Object?>('downloadModel', {'lang': langCode});
  }

  /// Deletes the ML Kit neural translation pack for [langCode] to free storage.
  Future<void> deleteModel(String langCode) async {
    await _channel.invokeMethod<Object?>('deleteModel', {'lang': langCode});
  }

  /// Pre-warms ML Kit native weights in memory so the first live caption translates in ~5-15 ms.
  Future<bool> warmUp({required String from, required String to}) async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('warmUp', {'from': from, 'to': to}) ?? false;
    } on Object {
      return false;
    }
  }

  /// Translates [text] 100% offline on device; returns translated text, detected source & latency.
  Future<({String text, String sourceLang, int latencyMs})> translate({
    required String text,
    String from = 'auto',
    String to = 'zh',
    bool autoDownload = false,
  }) async {
    final res = await _channel.invokeMapMethod<String, Object?>('translate', {
      'text': text,
      'from': from,
      'to': to,
      'autoDownload': autoDownload,
    });
    final translated = (res?['text'] as String?) ?? '';
    final sourceLang = (res?['sourceLang'] as String?) ?? from;
    final latencyMs = (res?['latencyMs'] as num?)?.toInt() ?? 0;
    return (text: translated, sourceLang: sourceLang, latencyMs: latencyMs);
  }
}

/// Zero-latency [TextTranslator] combining:
/// - 0 ms bot-command / URL / noise filter (prevents `!peanuts` -> `！花生`)
/// - 0 ms livestream slang & user glossary fast-path
/// - 0 ms 4,096-entry normalized LRU cache
/// - Pre-warmed Android ML Kit neural translation on cache misses
final class OnDeviceOfflineTextTranslator implements TextTranslator {
  /// Creates an on-device offline text translator.
  new({this.bridge = const OfflineTranslateBridge()});

  /// Native ML Kit bridge.
  final OfflineTranslateBridge bridge;

  static const int _maxCacheEntries = 4096;
  // Preferences hold immutable lists. Index exact candidates once per glossary
  // so chat bursts never re-sort the full glossary for each token.
  static var _glossaryIndex = Expando<Map<String, List<GlossaryEntry>>>();
  static final LinkedHashMap<String, String> _lruCache = LinkedHashMap<String, String>();

  static final RegExp _botOrUrlRe = RegExp(
    r'^(?:[!/][\p{L}\p{N}_-]+(?:\s+.*)?|https?://\S+|www\.\S+|@\S+)$',
    caseSensitive: false,
    unicode: true,
  );
  static final RegExp _onlyNoiseRe = RegExp(r'^(?:[\s\p{N}\p{P}\p{S}\p{M}\u200D]+|(.)\1{2,})$', unicode: true);

  /// Duration of the last translation, including platform channel overhead.
  int? get lastLatencyMs => _lastLatencyMs;
  int? _lastLatencyMs;

  /// Completed synchronous translations, excluding noise.
  int get fastPathHits => _fastPathHits;
  int _fastPathHits = 0;

  /// Fast hits and native requests. A cache probe that misses is counted only at inference.
  int get totalRequests => _totalRequests;
  int _totalRequests = 0;

  /// 0 ms instant livestream slang dictionary when translating to Simplified Chinese.
  static const Map<String, String> _zhSlangFastPath = {
    'gg': '打得好 (GG)',
    'ggwp': '打得漂亮 (GGWP)',
    'ez': '太轻松了 (EZ)',
    'nt': '尽力了 (NT)',
    'wp': '漂亮操作 (WP)',
    'lmao': '笑死',
    'lmfao': '笑死我了',
    'lol': '哈哈',
    'kekl': '爆笑 (KEKL)',
    'kekw': '爆笑 (KEKW)',
    'pog': '太秀了 (Pog)',
    'poggers': '太强了 (Poggers)',
    'omegalul': '笑喷了',
    'w': '漂亮 (W)',
    'l': '寄了 (L)',
    'rip': '寄了 (RIP)',
    'f': '致敬 (F)',
    'o7': '敬礼 (o7)',
    'glhf': '祝好运，玩得开心！',
    'xd': '哈哈哈',
    'ty': '谢谢',
    'tysm': '太感谢了！',
    'thx': '谢谢',
    'goat': '史上最强',
    'cap': '瞎说',
    'no cap': '不骗你',
    'fr': '真的',
    'based': '说得好',
    'copium': '自我安慰',
    'afk': '暂离 (AFK)',
    'brb': '马上回来',
    'omg': '天哪',
    'wtf': '什么鬼',
    'nice': '漂亮！',
    'clutch': '极限残局！',
    'lets go': '冲啊！',
    "let's go": '冲啊！',
    '草': '哈哈',
    'www': '哈哈哈',
    'wwww': '哈哈哈哈',
    '8888': '鼓掌 8888',
    'ナイス': '漂亮！',
    'すごい': '太厉害了！',
    'かわいい': '好可爱！',
    'おめでとう': '恭喜！',
    'ありがとう': '谢谢',
    'ㅎㅎㅎ': '呵呵呵',
    '대박': '太牛了！',
    '나이스': '漂亮！',
    'ㄱㄱ': '冲冲冲！',
    'ㅋㅋㅋ': '哈哈哈',
    'ㅋㅋㅋㅋ': '哈哈哈哈',
  };

  @override
  String get id => 'offline_mlkit_neural';

  @override
  String get displayName => '本机离线神经网络翻译';

  @override
  TranslationMode get mode => TranslationMode.localOffline;

  @override
  TextCapabilities get capabilities => const TextCapabilities(supportsGlossary: true);

  /// Clears the in-memory 0 ms LRU cache (e.g. after glossary update).
  static void clearCache() {
    _lruCache.clear();
    _glossaryIndex = Expando<Map<String, List<GlossaryEntry>>>();
  }

  static Map<String, List<GlossaryEntry>> _indexTerms(List<GlossaryEntry> entries) {
    final index = <String, List<GlossaryEntry>>{};
    for (final entry in entries) {
      final key = GlossaryResolver.normalizeTerm(entry.sourceTerm);
      (index[key] ??= []).add(entry);
    }
    return index;
  }

  /// Returns a ready translation, '' for noise, or null when neural inference is needed.
  String? tryTranslateInstantSync(
    String text, {
    required String targetLanguage,
    List<GlossaryEntry> glossary = const [],
    String sourceLanguage = 'auto',
    String roomKey = '',
    String streamerKey = '',
  }) {
    final normalized = GlossaryResolver.normalizeTerm(text);
    var active = const <String, String>{};
    if (glossary.isNotEmpty) {
      final index = _glossaryIndex[glossary] ??= _indexTerms(glossary);
      final candidates = index[normalized];
      if (candidates != null) {
        final exact = GlossaryResolver.normalizeTerm(text, caseSensitive: true);
        active = GlossaryResolver.resolve(
          entries: [
            for (final entry in candidates)
              if (!entry.caseSensitive ||
                  GlossaryResolver.normalizeTerm(entry.sourceTerm, caseSensitive: true) == exact)
                entry,
          ],
          sourceLanguage: sourceLanguage,
          targetLanguage: targetLanguage,
          roomKey: roomKey,
          streamerKey: streamerKey,
        );
      }
    }
    return _lookupInstant(normalized, sourceLanguage, targetLanguage, active);
  }

  static String _cacheKey(String source, String target, String normalized) =>
      '${source.trim().toLowerCase()}|${target.trim().toLowerCase()}|$normalized';

  String? _lookupInstant(String normalized, String source, String target, Map<String, String> glossary) {
    if (normalized.isEmpty || _botOrUrlRe.hasMatch(normalized)) return '';

    String? result;
    for (final entry in glossary.entries) {
      if (GlossaryResolver.normalizeTerm(entry.key) == normalized && entry.value.trim().isNotEmpty) {
        result = entry.value.trim();
        break;
      }
    }
    if (target.trim().toLowerCase().startsWith('zh')) {
      result ??= _zhSlangFastPath[normalized];
    }
    // Known tokens such as 8888 and www take priority over the generic noise rule.
    if (result == null && _onlyNoiseRe.hasMatch(normalized)) return '';
    result ??= _readCache(_cacheKey(source, target, normalized));
    if (result != null) {
      _totalRequests++;
      _fastPathHits++;
      _lastLatencyMs = 0;
    }
    return result;
  }

  static String? _readCache(String key) {
    final hit = _lruCache.remove(key);
    if (hit != null) _lruCache[key] = hit;
    return hit;
  }

  static void _writeCache(String key, String value) {
    _lruCache.remove(key);
    _lruCache[key] = value;
    while (_lruCache.length > _maxCacheEntries) {
      _lruCache.remove(_lruCache.keys.first);
    }
  }

  @override
  Future<ProviderHealthResult> testConnection() async {
    final sw = Stopwatch()..start();
    final supported = await bridge.isSupported();
    if (!supported) {
      return ProviderHealthResult(
        ok: false,
        authenticated: false,
        latencyMs: sw.elapsedMilliseconds,
        message: '当前平台不支持 Android ML Kit 本机离线翻译',
      );
    }
    final installed = await bridge.listInstalled();
    return ProviderHealthResult(
      ok: installed.isNotEmpty,
      authenticated: true,
      latencyMs: sw.elapsedMilliseconds,
      message: '已就绪 · 本机已安装 ${installed.length} 个离线语言包 (${installed.join(', ')})',
    );
  }

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) async* {
    for (final item in request.items) {
      if (request.cancelToken?.isCancelled ?? false) return;
      final text = item.text.trim();
      final normalized = GlossaryResolver.normalizeTerm(text);
      final fast = _lookupInstant(normalized, request.sourceLanguage, request.targetLanguage, request.context.glossary);
      if (fast != null) {
        if (fast.isNotEmpty) {
          yield TranslationResult(requestId: request.requestId, itemId: item.id, translatedText: fast);
        }
        continue;
      }

      if (defaultTargetPlatform != TargetPlatform.android) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: const TranslationError(
            TranslationErrorKind.protocol,
            '当前桌面平台请配置本机 llama-server / Ollama 或局域网 Companion',
          ),
        );
        return;
      }

      _totalRequests++;
      final sw = Stopwatch()..start();
      try {
        final res = await bridge.translate(text: text, from: request.sourceLanguage, to: request.targetLanguage);
        if (request.cancelToken?.isCancelled ?? false) return;
        _lastLatencyMs = sw.elapsedMilliseconds;
        final out = res.text.trim();
        final key = _cacheKey(request.sourceLanguage, request.targetLanguage, normalized);
        if (out.isEmpty || out.toLowerCase() == text.toLowerCase()) {
          _writeCache(key, '');
        } else {
          _writeCache(key, out);
          yield TranslationResult(requestId: request.requestId, itemId: item.id, translatedText: out);
        }
      } on PlatformException catch (e) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: TranslationError(TranslationErrorKind.protocol, e.message ?? '本机离线翻译失败'),
        );
        return;
      } on Object catch (e) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: TranslationError(TranslationErrorKind.protocol, e.toString()),
        );
        return;
      }
    }
  }
}
