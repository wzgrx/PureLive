import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/offline_hymt_scheduler.dart';
import 'package:pure_live/platform/offline_hymt_translator.dart';
import 'package:pure_live/platform/offline_translate_helpers.dart';

/// Compact descriptor of an on-device offline neural translation language pack.
@immutable
final class OfflineLanguagePack {
  /// Creates a language pack descriptor.
  const new({required this.code, required this.label, required this.approxMb, this.builtin = false});

  /// BCP-47 language code (`en`, `ja`, `ko`, `zh`, ...).
  final String code;

  /// User-facing Chinese label.
  final String label;

  /// Approximate on-disk model size in megabytes.
  final int approxMb;

  /// Whether built directly into the ML Kit Translate runtime (no download/delete).
  final bool builtin;
}

/// Real device RAM, ABI, process RSS/PSS, hardware video decode, and Android thermal snapshot.
@immutable
final class OfflineDeviceTelemetry {
  /// Creates a telemetry snapshot.
  const new({
    required this.totalRamBytes,
    required this.availRamBytes,
    required this.isArm64,
    required this.thermalSeverity,
    required this.processPssBytes,
    required this.nativeHeapBytes,
    this.lowMemory = false,
    this.hwDecoderAvailable = true,
    this.loadedTranslatorPairs = 0,
    this.telemetryTimedOut = false,
  });

  /// Total physical device RAM in bytes.
  final int totalRamBytes;

  /// Currently available system RAM in bytes.
  final int availRamBytes;

  /// Whether the device supports ARM64 ABI.
  final bool isArm64;

  /// Mapped Android thermal severity.
  final ThermalSeverity thermalSeverity;

  /// App process PSS memory footprint in bytes.
  final int processPssBytes;

  /// Native heap allocated bytes.
  final int nativeHeapBytes;

  /// Whether Android reports a low-memory pressure condition.
  final bool lowMemory;

  /// Whether Android reports a hardware-accelerated H.264/HEVC video decoder.
  final bool hwDecoderAvailable;

  /// Number of ML Kit native Translator instances currently resident in memory.
  final int loadedTranslatorPairs;

  /// Whether the native telemetry probe timed out or failed on Android (conservative fallback).
  final bool telemetryTimedOut;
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
    OfflineLanguagePackInfo(code: 'en', label: '英语（内置基准语种）', hint: 'YouTube / Twitch / Kick · 无需下载', isPrimary: true),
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
    OfflineLanguagePack(code: 'en', label: '英语（内置基准语种）', approxMb: 0, builtin: true),
    OfflineLanguagePack(code: 'es', label: '西班牙语', approxMb: 30),
    OfflineLanguagePack(code: 'fr', label: '法语', approxMb: 30),
    OfflineLanguagePack(code: 'de', label: '德语', approxMb: 30),
    OfflineLanguagePack(code: 'ru', label: '俄语', approxMb: 30),
    OfflineLanguagePack(code: 'th', label: '泰语', approxMb: 30),
    OfflineLanguagePack(code: 'vi', label: '越南语', approxMb: 30),
    OfflineLanguagePack(code: 'id', label: '印尼语', approxMb: 30),
  ];

  static const MethodChannel _channel = MethodChannel('pure_live/offline_translate');
  static Future<OfflineDeviceTelemetry?>? _inFlightTelemetry;
  static Zone? _inFlightTelemetryZone;

  static bool get _inFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

  static const OfflineDeviceTelemetry _unverifiedAndroidTelemetry = OfflineDeviceTelemetry(
    totalRamBytes: 0,
    availRamBytes: 0,
    isArm64: false,
    thermalSeverity: ThermalSeverity.nominal,
    processPssBytes: 0,
    nativeHeapBytes: 0,
    hwDecoderAvailable: false,
    telemetryTimedOut: true,
  );

  /// Returns whether the current platform implements native on-device ML Kit translation.
  Future<bool> isSupported() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final call = _channel.invokeMethod<bool>('isSupported');
      return await call ?? false;
    } on Object {
      return false;
    }
  }

  /// Reads real Android device RAM, ABI, hardware decoder status, process PSS, and thermal severity.
  /// Bounded by a 2-second timeout and single-flight deduplication so slow calls cannot overlap or stall.
  Future<OfflineDeviceTelemetry?> getDeviceTelemetry() {
    if (defaultTargetPlatform != TargetPlatform.android) return Future.syncValue(null);
    final existing = _inFlightTelemetry;
    if (existing != null && identical(_inFlightTelemetryZone, Zone.current)) return existing;
    final zone = Zone.current;
    final pending = _fetchDeviceTelemetry();
    _inFlightTelemetry = pending;
    _inFlightTelemetryZone = zone;
    unawaited(
      pending.whenComplete(() {
        if (identical(_inFlightTelemetry, pending)) {
          _inFlightTelemetry = null;
          _inFlightTelemetryZone = null;
        }
      }),
    );
    return pending;
  }

  Future<OfflineDeviceTelemetry?> _fetchDeviceTelemetry() async {
    try {
      final raw = await _channel
          .invokeMapMethod<String, Object?>('getDeviceTelemetry')
          .timeout(const Duration(seconds: 2));
      if (raw == null) return _inFlutterTest ? null : _unverifiedAndroidTelemetry;
      final thermal = switch ((raw['thermalStatus'] as String?) ?? 'nominal') {
        'fair' => ThermalSeverity.fair,
        'serious' => ThermalSeverity.serious,
        'critical' => ThermalSeverity.critical,
        _ => ThermalSeverity.nominal,
      };
      return OfflineDeviceTelemetry(
        totalRamBytes: (raw['totalRamBytes'] as num?)?.toInt() ?? 0,
        availRamBytes: (raw['availRamBytes'] as num?)?.toInt() ?? 0,
        isArm64: raw['isArm64'] == true,
        thermalSeverity: thermal,
        processPssBytes: (raw['processPssBytes'] as num?)?.toInt() ?? 0,
        nativeHeapBytes: (raw['nativeHeapBytes'] as num?)?.toInt() ?? 0,
        lowMemory: raw['lowMemory'] == true,
        hwDecoderAvailable: raw['hwDecoderAvailable'] == true,
        loadedTranslatorPairs: (raw['loadedTranslatorPairs'] as num?)?.toInt() ?? 0,
      );
    } on MissingPluginException {
      return _inFlutterTest ? null : _unverifiedAndroidTelemetry;
    } on Object {
      // Real Android timeout / platform error: return conservative unverified telemetry
      // so callers never fabricate 8 GiB RAM + verified HW decode.
      return _unverifiedAndroidTelemetry;
    }
  }

  /// Lists all installed ML Kit language pack codes on this device (throws on platform error if [strict]).
  Future<Set<String>> listInstalled({bool strict = false}) async {
    if (!await isSupported()) return const {};
    try {
      final raw = await _channel.invokeListMethod<String>('listInstalled').timeout(const Duration(seconds: 10));
      return raw == null ? const {} : raw.toSet();
    } on Object {
      if (strict) rethrow;
      return const {};
    }
  }

  /// Downloads the ML Kit neural translation pack (~30 MB) for [langCode].
  Future<void> downloadModel(String langCode, {Duration timeout = const Duration(seconds: 60)}) async {
    await _channel.invokeMethod<Object?>('downloadModel', {'lang': langCode}).timeout(timeout);
  }

  /// Deletes the ML Kit neural translation pack for [langCode] to free storage.
  Future<void> deleteModel(String langCode, {Duration timeout = const Duration(seconds: 15)}) async {
    await _channel.invokeMethod<Object?>('deleteModel', {'lang': langCode}).timeout(timeout);
  }

  /// Releases idle native ML Kit `Translator` instances to free resident RAM.
  Future<void> releaseTranslators() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<Object?>('releaseTranslators').timeout(const Duration(seconds: 5));
    } on Object {
      // Best-effort native cleanup.
    }
  }

  /// Pre-warms ML Kit native weights in memory so the first live caption translates in ~5-15 ms.
  Future<bool> warmUp({required String from, required String to}) async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel
              .invokeMethod<bool>('warmUp', {'from': from, 'to': to})
              .timeout(const Duration(seconds: 10)) ??
          false;
    } on Object {
      return false;
    }
  }

  /// Translates [text] 100% offline on device; returns translated text, detected source,
  /// latency, and whether source & target languages matched (benign passthrough).
  Future<({String text, String sourceLang, int latencyMs, bool sameLanguage})> translate({
    required String text,
    String from = 'auto',
    String to = 'zh',
    bool autoDownload = false,
    int priority = 0,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final res = await _channel
        .invokeMapMethod<String, Object?>('translate', {
          'text': text,
          'from': from,
          'to': to,
          'autoDownload': autoDownload,
          'priority': priority,
        })
        .timeout(timeout);
    final translated = (res?['text'] as String?) ?? '';
    final sourceLang = (res?['sourceLang'] as String?) ?? from;
    final latencyMs = (res?['latencyMs'] as num?)?.toInt() ?? 0;
    final sameLanguage = res?['sameLanguage'] == true;
    return (text: translated, sourceLang: sourceLang, latencyMs: latencyMs, sameLanguage: sameLanguage);
  }
}

final class _OfflineCacheEntry {
  const new(this.value, this.bytes, this.insertedAt);

  final String value;
  final int bytes;
  final DateTime insertedAt;
}

/// Zero-latency two-tier [TextTranslator] combining:
/// - Tier 0 (`0 ms`): Invisible-char cleanup, bot/URL filter, Glossary v3 (emojis/kaomoji/slang/regex/keepOriginal), LRU cache
/// - Tier 1 (`15–30 ms`): Pre-warmed Android ML Kit neural translation for instant speech previews & chat bursts
/// - Tier 2 (`~120–250 ms TTFT`): Resident on-device `Tencent Hy-MT3-1.8B Q4_K_M` streaming refinement
///   for speech finals & SuperChats with matched-only terminology intervention & rolling dialogue context
final class OnDeviceOfflineTextTranslator implements TextTranslator {
  /// Creates an on-device offline text translator.
  new({this.bridge = const OfflineTranslateBridge(), this.hyMtEngine, this.installedMlKitLanguages});

  /// Native ML Kit bridge.
  final OfflineTranslateBridge bridge;

  /// Optional resident flagship `Hy-MT3-1.8B` engine for Tier 2 streaming refinement.
  final OfflineHyMtEngine? hyMtEngine;

  /// Current ML Kit packs, or null when the native bridge manages availability.
  final Set<String> Function()? installedMlKitLanguages;

  bool _hasMlKitPacksFor(String sourceLanguage, String targetLanguage) {
    final installed = installedMlKitLanguages?.call();
    if (installed == null) return true;
    final source = shortOfflineLanguage(sourceLanguage);
    final target = shortOfflineLanguage(targetLanguage);

    final automatic = source.isEmpty || source == 'auto';
    if (automatic && target == 'en') {
      // English is built in, but auto-detection still needs a possible source pack.
      return installed.any((lang) => lang != 'en');
    }

    return _missingMlKitPacks(installed, source, target).isEmpty;
  }

  static Iterable<String> _missingMlKitPacks(Set<String> installed, String source, String target) sync* {
    if (target != 'en' && !installed.contains(target)) yield target;
    if (source.isNotEmpty && source != 'auto' && source != 'en' && !installed.contains(source)) yield source;
  }

  static const int _maxCacheEntries = 4096;
  static const int _maxCacheBytes = 2 * 1024 * 1024;
  static const Duration _cacheTtl = Duration(minutes: 20);
  // Preferences hold immutable lists. Index exact candidates once per glossary
  // so chat bursts never re-sort the full glossary for each token.
  static var _glossaryIndex = Expando<Map<String, List<GlossaryEntry>>>();
  static final LinkedHashMap<String, _OfflineCacheEntry> _lruCache = LinkedHashMap<String, _OfflineCacheEntry>();
  static int _lruBytes = 0;

  // Strips Chatterino/7TV anti-duplicate invisible codepoints (U+034F CGJ, zero-width spaces,
  // BOM, and Unicode Tag block U+E0000..U+E007F commonly appended to Twitch spam).
  static final RegExp _invisibleNoiseRe = RegExp(
    r'[\u034F\u061C\u200B-\u200F\u2060\uFEFF\u{E0000}-\u{E007F}]+',
    unicode: true,
  );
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

  @override
  String get id => (hyMtEngine?.isReady ?? false) ? 'offline_hymt_18b_hybrid' : 'offline_mlkit_neural';

  @override
  String get displayName => (hyMtEngine?.isReady ?? false) ? '腾讯混元 Hy-MT3 1.8B + ML Kit 双层离线翻译' : '本机离线神经网络翻译';

  @override
  TranslationMode get mode => TranslationMode.localOffline;

  @override
  TextCapabilities get capabilities {
    final hyReady = hyMtEngine?.isReady ?? false;
    return TextCapabilities(
      supportsStreaming: hyReady,
      supportsContextWindow: hyReady,
      supportsGlossary: true,
      usesDraftPreviewTier: hyReady,
      usesLightweightNativeChatExecutor:
          defaultTargetPlatform == TargetPlatform.android &&
          (installedMlKitLanguages == null || installedMlKitLanguages!().any((lang) => lang != 'en') || !hyReady),
    );
  }

  /// Strips invisible spam/anti-dup characters before lookup or ML Kit inference.
  static String cleanInput(String raw) => raw.replaceAll(_invisibleNoiseRe, '').trim();

  /// Normalizes chat input for ML Kit without changing its cache key.
  @visibleForTesting
  static String prepareChatForMlKit(String text) => prepareOfflineChat(text);

  /// Clears the in-memory 0 ms LRU cache (e.g. after glossary update).
  static void clearCache() {
    _lruCache.clear();
    _lruBytes = 0;
    _glossaryIndex = Expando<Map<String, List<GlossaryEntry>>>();
  }

  static Map<String, List<GlossaryEntry>> _indexTerms(List<GlossaryEntry> entries) {
    final index = <String, List<GlossaryEntry>>{};
    for (final entry in entries) {
      final key = GlossaryResolver.normalizeTerm(cleanInput(entry.sourceTerm));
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
    bool builtInSlangEnabled = true,
    List<String> enabledSlangPacks = SlangPackCategory.defaultEnabledIds,
    bool allowMlKitCache = true,
  }) {
    final cleaned = cleanInput(text);
    final normalized = GlossaryResolver.normalizeTerm(cleaned);
    var active = const <String, String>{};
    var activeEntries = const <GlossaryEntry>[];
    if (glossary.isNotEmpty) {
      activeEntries = GlossaryResolver.resolveEntries(
        entries: glossary,
        sourceLanguage: sourceLanguage,
        targetLanguage: targetLanguage,
        roomKey: roomKey,
        streamerKey: streamerKey,
      );
      final index = _glossaryIndex[glossary] ??= _indexTerms(glossary);
      final candidates = index[normalized];
      if (candidates != null) {
        final exact = GlossaryResolver.normalizeTerm(cleaned, caseSensitive: true);
        active = GlossaryResolver.resolve(
          entries: [
            for (final entry in candidates)
              if (!entry.caseSensitive ||
                  GlossaryResolver.normalizeTerm(cleanInput(entry.sourceTerm), caseSensitive: true) == exact)
                entry,
          ],
          sourceLanguage: sourceLanguage,
          targetLanguage: targetLanguage,
          roomKey: roomKey,
          streamerKey: streamerKey,
        );
      }
    }
    final allGlossaryFp = GlossaryResolver.fingerprintEntries(activeEntries);
    return _lookupInstant(
      cleaned,
      normalized,
      sourceLanguage,
      targetLanguage,
      active,
      glossaryEntries: activeEntries,
      builtInSlangEnabled: builtInSlangEnabled,
      enabledSlangPacks: enabledSlangPacks,
      glossaryFingerprint: allGlossaryFp,
      allowCacheRead: allowMlKitCache,
    );
  }

  static String _contextSignature(List<CommittedSentence> recentSentences) {
    for (var i = recentSentences.length - 1; i >= 0; i--) {
      final src = recentSentences[i].sourceText.trim();
      if (src.isNotEmpty && src.length <= 80) return jsonEncode([src]);
    }
    return '';
  }

  String _cacheKey(
    String source,
    String target,
    String exactSourceText, {
    required bool builtInSlangEnabled,
    required List<String> enabledSlangPacks,
    required String glossaryFingerprint,
    String tier = 'mlkit',
    String? modelId,
    String contextSignature = '',
    int maxTokens = 0,
  }) => jsonEncode([
    tier,
    source.trim().toLowerCase(),
    target.trim().toLowerCase(),
    if (builtInSlangEnabled) enabledSlangPacks else null,
    glossaryFingerprint,
    contextSignature,
    if (tier == 'hymt') ...[modelId ?? hyMtEngine?.cacheModelKey ?? '', HyMtPromptBuilder.templateVersion, maxTokens],
    exactSourceText,
  ]);

  String? _lookupInstant(
    String cleaned,
    String normalized,
    String source,
    String target,
    Map<String, String> glossary, {
    required bool builtInSlangEnabled,
    required List<String> enabledSlangPacks,
    required String glossaryFingerprint,
    List<GlossaryEntry> glossaryEntries = const [],
    String tier = 'mlkit',
    String? modelId,
    String contextSignature = '',
    int maxTokens = 0,
    bool allowCacheRead = true,
  }) {
    if (normalized.isEmpty || _botOrUrlRe.hasMatch(normalized)) return '';

    var result = GlossaryTermProtector.matchExact(
      cleanedText: cleaned,
      userGlossary: glossaryEntries.isNotEmpty ? const {} : glossary,
      userGlossaryEntries: glossaryEntries,
      sourceLanguage: source,
      targetLanguage: target,
      builtInSlangEnabled: builtInSlangEnabled,
      enabledSlangPacks: enabledSlangPacks,
    );
    // Known tokens such as 8888 and www take priority over the generic noise rule.
    if (result == null && _onlyNoiseRe.hasMatch(normalized)) return '';
    if (allowCacheRead) {
      result ??= _readCache(
        _cacheKey(
          source,
          target,
          cleaned,
          builtInSlangEnabled: builtInSlangEnabled,
          enabledSlangPacks: enabledSlangPacks,
          glossaryFingerprint: glossaryFingerprint,
          tier: tier,
          modelId: modelId,
          contextSignature: contextSignature,
          maxTokens: maxTokens,
        ),
      );
    }
    if (result != null) {
      _totalRequests++;
      _fastPathHits++;
      _lastLatencyMs = 0;
    }
    return result;
  }

  static String? _readCache(String key) {
    final hit = _lruCache.remove(key);
    if (hit == null) return null;
    if (DateTime.now().difference(hit.insertedAt) > _cacheTtl) {
      _lruBytes = (_lruBytes - hit.bytes).clamp(0, _maxCacheBytes * 4);
      return null;
    }
    _lruCache[key] = hit;
    return hit.value;
  }

  static const int _maxCacheEntryBytes = 16 * 1024;

  static void _writeCache(String key, String value) {
    final entryBytes = (key.length + value.length) * 2;
    if (entryBytes > _maxCacheEntryBytes) return;
    final prev = _lruCache.remove(key);
    if (prev != null) _lruBytes = (_lruBytes - prev.bytes).clamp(0, _maxCacheBytes * 4);
    _lruCache[key] = _OfflineCacheEntry(value, entryBytes, DateTime.now());
    _lruBytes += entryBytes;
    while (_lruCache.length > _maxCacheEntries || _lruBytes > _maxCacheBytes) {
      final oldestKey = _lruCache.keys.first;
      final removed = _lruCache.remove(oldestKey);
      if (removed != null) _lruBytes = (_lruBytes - removed.bytes).clamp(0, _maxCacheBytes * 4);
    }
  }

  @override
  Future<ProviderHealthResult> testConnection({String targetLanguage = 'zh', String sourceLanguage = 'auto'}) async {
    final sw = Stopwatch()..start();
    ProviderHealthResult unavailable(String message, {TranslationErrorKind? kind}) => ProviderHealthResult(
      ok: false,
      authenticated: true,
      latencyMs: sw.elapsedMilliseconds,
      errorKind: kind ?? TranslationErrorKind.modelUnavailable,
      message: message,
    );

    final hyMt = hyMtEngine;
    if (hyMt != null && hyMt.isReady) {
      const ready = '腾讯混元 Hy-MT3 1.8B 旗舰离线翻译已常驻就绪（断网可用 · 流式输出）';
      final needsProbe =
          defaultTargetPlatform == TargetPlatform.android && !_hasMlKitPacksFor(sourceLanguage, targetLanguage);
      if (needsProbe) {
        final prompt = HyMtPromptBuilder.buildPrompt(
          sourceText: shortOfflineLanguage(targetLanguage) == 'en' ? '你好' : 'Hello',
          targetLanguage: targetLanguage,
          modelId: hyMt.loadedModelId,
        );
        final probe = hyMt.translatePrompt(
          requestId: 'health',
          itemId: 'probe',
          prompt: prompt,
          maxTokens: 16,
          priority: false,
        );
        var translated = false;
        await for (final event in probe) {
          if (event is TranslationFailure) return unavailable(event.error.message, kind: event.error.kind);
          if (event is TranslationResult) translated = event.translatedText.trim().isNotEmpty;
        }
        if (!translated) return unavailable('Hy-MT3 未返回译文');
      }
      return ProviderHealthResult(
        ok: true,
        authenticated: true,
        latencyMs: needsProbe ? sw.elapsedMilliseconds : hyMt.lastTtftMs ?? sw.elapsedMilliseconds,
        message: ready,
      );
    }

    if (!await bridge.isSupported()) {
      return ProviderHealthResult(
        ok: false,
        authenticated: false,
        latencyMs: sw.elapsedMilliseconds,
        message: '当前平台不支持 Android ML Kit 本机离线翻译',
      );
    }
    try {
      final installed = await bridge.listInstalled(strict: true);
      final source = shortOfflineLanguage(sourceLanguage);
      final target = shortOfflineLanguage(targetLanguage);
      final missing = _missingMlKitPacks(installed, source, target);
      if (missing.isNotEmpty) {
        return unavailable('缺少离线语言包：${missing.join(', ')}（当前已装：${installed.join(', ')}）');
      }
      // Run a real 1-word warm inference check when a testable source != target pack exists.
      String? probeFrom;
      if (source != 'auto' && source.isNotEmpty) {
        if (source != target) probeFrom = source;
      } else if (target != 'en') {
        probeFrom = 'en';
      } else {
        probeFrom = installed.where((lang) => lang != 'en').firstOrNull;
      }
      if (probeFrom == null) {
        final samePair = source != 'auto' && source == target;
        if (samePair) {
          return ProviderHealthResult(
            ok: true,
            authenticated: true,
            latencyMs: sw.elapsedMilliseconds,
            message: '已安装 (${installed.join(', ')}) · 源语种与目标语种相同，无需跨语种推理',
          );
        }
        return unavailable('仅安装内置英语包，请至少再下载一个源语言包（如中文/日语）后再进行跨语种离线翻译');
      }
      if (!await bridge.warmUp(from: probeFrom, to: target)) {
        return unavailable('离线翻译语言包预热失败（$probeFrom -> $target），请重新下载语言包');
      }
      return ProviderHealthResult(
        ok: true,
        authenticated: true,
        latencyMs: sw.elapsedMilliseconds,
        message: '已就绪 · 实测推理通过 ($probeFrom -> $target) · 已安装 ${installed.length} 个语种 (${installed.join(', ')})',
      );
    } on Object catch (e) {
      return ProviderHealthResult(
        ok: false,
        authenticated: false,
        latencyMs: sw.elapsedMilliseconds,
        errorKind: TranslationErrorKind.protocol,
        message: '查询本机 ML Kit 语言包失败：$e',
      );
    }
  }

  static final RegExp _stripSpaceAndPunct = RegExp(r'[\s\p{P}\p{S}]+', unicode: true);

  /// Detects garbled or pass-through ML Kit outputs such as space-stripped
  /// cross-script echoes (`언젠가 내달라` -> `언젠가내달라`) or Hangul/Kana
  /// outputs containing zero Hanzi when targeting Chinese.
  @visibleForTesting
  static bool isInvalidMlKitOutput({required String source, required String output, required String targetLanguage}) {
    final trimmedOut = output.trim();
    if (trimmedOut.isEmpty) return true;
    final srcCompact = source.replaceAll(_stripSpaceAndPunct, '').toLowerCase();
    final outCompact = trimmedOut.replaceAll(_stripSpaceAndPunct, '').toLowerCase();
    if (srcCompact.isNotEmpty && srcCompact == outCompact) return true;
    if (targetLanguage.trim().toLowerCase().startsWith('zh')) {
      var han = 0;
      var kana = 0;
      var hangul = 0;
      for (final r in trimmedOut.runes) {
        if ((r >= 0x4E00 && r <= 0x9FFF) || (r >= 0x3400 && r <= 0x4DBF)) {
          han++;
        } else if (r >= 0x3040 && r <= 0x30FF) {
          kana++;
        } else if ((r >= 0xAC00 && r <= 0xD7AF) || (r >= 0x3130 && r <= 0x318F)) {
          hangul++;
        }
      }
      if (han == 0 && (hangul > 0 || kana > 0)) return true;
    }
    return false;
  }

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) async* {
    final ctx = request.context;
    final glossaryFp = ctx.glossaryEntries.isNotEmpty
        ? GlossaryResolver.fingerprintEntries(ctx.glossaryEntries)
        : GlossaryResolver.fingerprint(ctx.glossary);
    final hyMt = hyMtEngine;
    // Without ML Kit packs, reserve Hy-MT3 for committed text and skip speech previews.
    final isDesktop = defaultTargetPlatform != TargetPlatform.android;
    final mlKitReady = !isDesktop && _hasMlKitPacksFor(request.sourceLanguage, request.targetLanguage);
    final canUseHyMt =
        hyMt != null &&
        hyMt.isReady &&
        !request.isPreview &&
        (isDesktop || request.isSuperChat || !request.isChat || !mlKitReady);
    if (!canUseHyMt && request.isPreview && hyMt != null && hyMt.isReady && !mlKitReady) return;
    final cacheTier = canUseHyMt ? 'hymt' : 'mlkit';
    final hyMtCtxSig = canUseHyMt && !request.isChat ? _contextSignature(ctx.recentSentences) : '';

    final priority = request.isChat ? (request.isSuperChat ? 1 : 0) : (request.isPreview ? 1 : 2);
    Future<({TranslationEvent? event, bool abortBatch})> translateOneWithMlKit(
      TranslationItem item,
      String text, {
      required bool isFallbackFromHyMt,
    }) async {
      if (request.cancelToken?.isCancelled ?? false) return (event: null, abortBatch: true);
      _totalRequests++;
      final sw = Stopwatch()..start();
      try {
        final protected = GlossaryTermProtector.protect(
          text: request.isChat ? collapseOfflineChat(text) : text,
          userGlossary: ctx.glossary,
          userGlossaryEntries: ctx.glossaryEntries,
          sourceLanguage: request.sourceLanguage,
          targetLanguage: request.targetLanguage,
          builtInSlangEnabled: ctx.builtInSlangEnabled,
          enabledSlangPacks: ctx.enabledSlangPacks,
        );
        final mlKitText = request.isChat ? prepareChatForMlKit(protected.maskedText) : protected.maskedText;
        var res = await bridge.translate(
          text: mlKitText,
          from: request.sourceLanguage,
          to: request.targetLanguage,
          priority: priority,
        );
        if (request.cancelToken?.isCancelled ?? false) return (event: null, abortBatch: true);
        var out = res.text.trim();
        var sameLang = res.sameLanguage;
        final applySlangFixes = ctx.builtInSlangEnabled && ctx.enabledSlangPacks.isNotEmpty;
        if (!sameLang && protected.hasReplacements && out.isNotEmpty) {
          final restored = GlossaryTermProtector.restore(
            out,
            protected,
            targetLanguage: request.targetLanguage,
            applySlangFixes: applySlangFixes,
          );
          if (restored.allTokensRestored) {
            out = restored.text;
          } else {
            final fallbackInput = request.isChat ? prepareChatForMlKit(text) : text;
            final rawRes = await bridge.translate(
              text: fallbackInput,
              priority: priority,
              from: request.sourceLanguage,
              to: request.targetLanguage,
            );
            if (request.cancelToken?.isCancelled ?? false) return (event: null, abortBatch: true);
            res = rawRes;
            sameLang = rawRes.sameLanguage;
            out = request.targetLanguage.trim().toLowerCase().startsWith('zh')
                ? GlossaryTermProtector.polishChineseTranslation(rawRes.text, applySlangFixes: applySlangFixes)
                : rawRes.text.trim();
          }
        } else if (out.isNotEmpty && request.targetLanguage.trim().toLowerCase().startsWith('zh')) {
          out = GlossaryTermProtector.polishChineseTranslation(out, applySlangFixes: applySlangFixes);
        }
        _lastLatencyMs = sw.elapsedMilliseconds;
        final resolvedSrc = res.sourceLang.isNotEmpty ? res.sourceLang : request.sourceLanguage;
        if (sameLang) {
          return (
            event: TranslationResult(
              requestId: request.requestId,
              itemId: item.id,
              translatedText: text,
              detectedSourceLanguage: res.sourceLang,
              isSameLanguage: true,
              isFallbackTier: isFallbackFromHyMt,
            ),
            abortBatch: false,
          );
        }
        if (out.isEmpty || isInvalidMlKitOutput(source: text, output: out, targetLanguage: request.targetLanguage)) {
          return (
            event: TranslationFailure(
              requestId: request.requestId,
              error: const TranslationError(TranslationErrorKind.protocol, '本机离线翻译未能产出有效目标语译文'),
            ),
            abortBatch: false,
          );
        }
        final resolvedKey = _cacheKey(
          resolvedSrc,
          request.targetLanguage,
          text,
          builtInSlangEnabled: ctx.builtInSlangEnabled,
          enabledSlangPacks: ctx.enabledSlangPacks,
          glossaryFingerprint: glossaryFp,
        );
        _writeCache(resolvedKey, out);
        // Also populate the request's `auto` cache key so subsequent auto-mode lookups hit in 0 ms!
        if (request.sourceLanguage.trim().toLowerCase() != resolvedSrc.trim().toLowerCase()) {
          final autoKey = _cacheKey(
            request.sourceLanguage,
            request.targetLanguage,
            text,
            builtInSlangEnabled: ctx.builtInSlangEnabled,
            enabledSlangPacks: ctx.enabledSlangPacks,
            glossaryFingerprint: glossaryFp,
          );
          _writeCache(autoKey, out);
        }
        return (
          event: TranslationResult(
            requestId: request.requestId,
            itemId: item.id,
            translatedText: out,
            detectedSourceLanguage: res.sourceLang,
            isFallbackTier: isFallbackFromHyMt,
          ),
          abortBatch: false,
        );
      } on PlatformException catch (e) {
        final isMissingPack = e.code == 'model_not_downloaded';
        final abortBatch = isMissingPack && !(request.isChat && request.sourceLanguage == 'auto');
        return (
          event: TranslationFailure(
            requestId: request.requestId,
            error: TranslationError(
              isMissingPack ? TranslationErrorKind.modelUnavailable : TranslationErrorKind.protocol,
              e.message ?? '本机离线翻译失败',
            ),
          ),
          abortBatch: abortBatch,
        );
      } on Object catch (e) {
        return (
          event: TranslationFailure(
            requestId: request.requestId,
            error: TranslationError(TranslationErrorKind.protocol, e.toString()),
          ),
          abortBatch: false,
        );
      }
    }

    final pending = <({TranslationItem item, String text, int tokens})>[];
    final initialCacheModel = canUseHyMt ? hyMt.cacheModelKey : null;
    for (final item in request.items) {
      if (request.cancelToken?.isCancelled ?? false) return;
      final text = cleanInput(item.text);
      final normalized = GlossaryResolver.normalizeTerm(text);
      final dynamicMaxTokens = canUseHyMt ? (request.maxTokens ?? (text.runes.length * 2 + 24).clamp(32, 128)) : 0;
      final fast = _lookupInstant(
        text,
        normalized,
        request.sourceLanguage,
        request.targetLanguage,
        ctx.glossary,
        glossaryEntries: ctx.glossaryEntries,
        builtInSlangEnabled: ctx.builtInSlangEnabled,
        enabledSlangPacks: ctx.enabledSlangPacks,
        glossaryFingerprint: glossaryFp,
        tier: cacheTier,
        modelId: initialCacheModel,
        contextSignature: hyMtCtxSig,
        maxTokens: dynamicMaxTokens,
      );
      if (fast != null) {
        if (fast.isNotEmpty) {
          yield TranslationResult(requestId: request.requestId, itemId: item.id, translatedText: fast);
        }
        continue;
      }

      if (canUseHyMt &&
          shouldShortCircuitTargetLanguage(
            text: text,
            sourceLanguage: request.sourceLanguage,
            targetLanguage: request.targetLanguage,
            recentSentences: ctx.recentSentences,
          )) {
        yield TranslationResult(
          requestId: request.requestId,
          itemId: item.id,
          translatedText: text,
          detectedSourceLanguage: request.targetLanguage,
          isSameLanguage: true,
        );
        continue;
      }
      pending.add((item: item, text: text, tokens: dynamicMaxTokens));
    }
    if (pending.isEmpty || (request.cancelToken?.isCancelled ?? false)) return;
    if (!canUseHyMt) {
      if (isDesktop) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: const TranslationError(
            TranslationErrorKind.modelUnavailable,
            '桌面离线翻译请先下载并启用「混元 Hy-MT3 1.8B」，或切换云端 API / 局域网主机',
          ),
        );
        return;
      }
      yield* streamBoundedConcurrent(
        pending,
        (entry) => translateOneWithMlKit(entry.item, entry.text, isFallbackFromHyMt: false),
        cancelToken: request.cancelToken,
      );
      return;
    }

    // Extract ONLY matched glossary/slang terms for this sentence (prevents unused term bleed!).
    List<({String source, String target})> matchedTerms(String text) => GlossaryTermProtector.protect(
      text: text,
      userGlossary: ctx.glossary,
      userGlossaryEntries: ctx.glossaryEntries,
      sourceLanguage: request.sourceLanguage,
      targetLanguage: request.targetLanguage,
      builtInSlangEnabled: ctx.builtInSlangEnabled,
      enabledSlangPacks: ctx.enabledSlangPacks,
      protectSpecialFormats: false,
    ).matchedTerms;

    String keyFor(String text, int dynamicMaxTokens, String? modelId) => _cacheKey(
      request.sourceLanguage,
      request.targetLanguage,
      text,
      builtInSlangEnabled: ctx.builtInSlangEnabled,
      enabledSlangPacks: ctx.enabledSlangPacks,
      glossaryFingerprint: glossaryFp,
      tier: 'hymt',
      modelId: modelId,
      contextSignature: hyMtCtxSig,
      maxTokens: dynamicMaxTokens,
    );

    final regularChat = request.isChat && !request.isSuperChat;
    bool shouldYieldChat() => regularChat && hyMt.hasPendingUrgentWork;
    final batchChat = isDesktop && regularChat && !request.isPreview;
    for (var start = 0; start < pending.length;) {
      if ((request.cancelToken?.isCancelled ?? false) || shouldYieldChat()) return;
      final remaining = pending.length - start;
      final count = !batchChat
          ? 1
          : remaining == 4
          ? 2
          : remaining.clamp(1, HyMtPromptBuilder.maxMicroBatchItems);
      final slice = pending.sublist(start, start + count);
      start += count;
      if (count >= 2) {
        final batchCacheModel = hyMt.cacheModelKey;
        final batchGen = hyMt.modelGeneration;
        bool staleBatch() => hyMt.modelGeneration != batchGen;
        final prompt = HyMtPromptBuilder.buildMicroBatchPrompt(
          items: [for (final entry in slice) entry.text],
          targetLanguage: request.targetLanguage,
          modelId: hyMt.loadedModelId,
          matchedTerms: [for (final entry in slice) ...matchedTerms(entry.text)],
        );
        if (prompt != null) {
          final sw = Stopwatch()..start();
          _totalRequests += count;
          String? raw;
          TranslationFailure? batchFailure;
          await for (final event in hyMt.translatePrompt(
            requestId: request.requestId,
            itemId: slice.first.item.id,
            prompt: prompt,
            maxTokens: slice.fold<int>(0, (sum, entry) => sum + entry.tokens),
            lane: OfflineHyMtLane.chat,
            stopOnDoubleNewline: false,
            cleanSingleOutput: false,
            cancelToken: request.cancelToken,
          )) {
            if (request.cancelToken?.isCancelled ?? false) return;
            if (event is TranslationFailure) {
              batchFailure = event;
              break;
            }
            if (event is TranslationResult) raw = event.translatedText;
          }
          if (request.cancelToken?.isCancelled ?? false) return;
          if (staleBatch()) {
            if (!hyMt.isReady) return;
            continue;
          }
          if (batchFailure != null) {
            if (!hyMt.isReady || batchFailure.error.kind == TranslationErrorKind.modelUnavailable) {
              yield batchFailure;
              return;
            }
          } else if (raw == null) {
            if (shouldYieldChat()) return;
            continue;
          }
          final outputs = raw == null ? null : HyMtPromptBuilder.parseMicroBatchOutput(raw, expectedCount: count);
          if (outputs != null) {
            _lastLatencyMs = sw.elapsedMilliseconds;
            for (final (i, entry) in slice.indexed) {
              if (request.cancelToken?.isCancelled ?? false) return;
              if (staleBatch()) break;
              _writeCache(keyFor(entry.text, entry.tokens, batchCacheModel), outputs[i]);
              yield TranslationResult(requestId: request.requestId, itemId: entry.item.id, translatedText: outputs[i]);
            }
            continue;
          }
        }
      }
      for (final (:item, :text, tokens: dynamicMaxTokens) in slice) {
        if ((request.cancelToken?.isCancelled ?? false) || shouldYieldChat()) return;
        _totalRequests++;
        final sw = Stopwatch()..start();
        final itemCacheModel = hyMt.cacheModelKey;
        final itemGen = hyMt.modelGeneration;
        bool staleItem() => hyMt.modelGeneration != itemGen;
        final prompt = HyMtPromptBuilder.buildPrompt(
          sourceText: text,
          targetLanguage: request.targetLanguage,
          matchedTerms: matchedTerms(text),
          modelId: hyMt.loadedModelId,
          allowContext: !request.isChat && !request.isPreview,
          recentSentences: ctx.recentSentences,
        );
        String? hyMtFinal;
        TranslationFailure? hyMtFailure;
        await for (final ev in hyMt.translatePrompt(
          requestId: request.requestId,
          itemId: item.id,
          prompt: prompt,
          maxTokens: dynamicMaxTokens,
          lane: request.isSuperChat
              ? OfflineHyMtLane.superChat
              : (request.isChat ? OfflineHyMtLane.chat : OfflineHyMtLane.speechFinal),
          cancelToken: request.cancelToken,
        )) {
          if (request.cancelToken?.isCancelled ?? false) return;
          if (ev is TranslationPartial && !staleItem()) {
            yield ev;
          } else if (ev is TranslationResult && ev.translatedText.trim().isNotEmpty) {
            hyMtFinal = ev.translatedText.trim();
          } else if (ev is TranslationFailure) {
            hyMtFailure = ev;
          }
        }
        if (request.cancelToken?.isCancelled ?? false) return;
        if (staleItem()) {
          if (!hyMt.isReady) return;
          continue;
        }
        if (hyMtFinal != null && hyMtFinal.isNotEmpty) {
          _lastLatencyMs = sw.elapsedMilliseconds;
          _writeCache(keyFor(text, dynamicMaxTokens, itemCacheModel), hyMtFinal);
          yield TranslationResult(requestId: request.requestId, itemId: item.id, translatedText: hyMtFinal);
          continue;
        }
        if (hyMtFailure == null && shouldYieldChat()) return;
        if (!mlKitReady) {
          if (hyMtFailure != null) yield hyMtFailure;
          continue;
        }
        final outcome = await translateOneWithMlKit(item, text, isFallbackFromHyMt: true);
        if (request.cancelToken?.isCancelled ?? false) return;
        if (outcome.event != null) yield outcome.event!;
        if (outcome.abortBatch) return;
      }
    }
  }
}
