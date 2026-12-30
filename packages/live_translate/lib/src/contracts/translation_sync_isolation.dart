import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Seven-category WebDAV & LAN bidirectional sync isolation classification.
enum TranslationIsolationCategory {
  /// 1. API Keys, Tokens, Authorization headers (ALWAYS BLOCKED).
  credentials,

  /// 2. Custom endpoints and URLs containing credentials (ALWAYS BLOCKED).
  customEndpoints,

  /// 3. Companion host addresses, pairing secrets, TLS fingerprints (ALWAYS BLOCKED).
  companionSecrets,

  /// 4. Offline model weights, temp downloads, rollback copies, local paths (ALWAYS BLOCKED).
  offlineModels,

  /// 5. Transcript history, ASR caches, recording intermediate logs & `.partial` (ALWAYS BLOCKED).
  transcriptsAndCaches,

  /// 6. Subtitle look, target language, offsets, display mode (ALLOWED).
  portablePreferences,

  /// 7. User-saved glossary entries with scope & language pair (ALLOWED).
  portableGlossary,
}

/// Declarative rule entry for one translation sync isolation category.
final class TranslationIsolationRule {
  /// Creates a sync isolation rule entry.
  const new({
    required this.category,
    required this.label,
    required this.webDavAllowed,
    required this.lanExchangeAllowed,
    required this.sensitiveBackupAllowed,
    required this.importAllowed,
  });

  /// Category represented by this rule.
  final TranslationIsolationCategory category;

  /// Localized human-readable description.
  final String label;

  /// Whether WebDAV sync may transfer this category.
  final bool webDavAllowed;

  /// Whether LAN device sync may transfer this category.
  final bool lanExchangeAllowed;

  /// Whether sensitive backups may include this category.
  final bool sensitiveBackupAllowed;

  /// Whether backup/LAN restore may accept this category on import.
  final bool importAllowed;

  /// Whether this category is permanently blocked in all transfer directions.
  bool get isPermanentlyBlocked => !webDavAllowed && !lanExchangeAllowed && !sensitiveBackupAllowed && !importAllowed;
}

/// Bidirectional WebDAV & LAN isolation registry and recursive sanitizer.
abstract final class TranslationSyncIsolation {
  /// All 7 isolation categories (5 permanently blocked, 2 portable).
  static const List<TranslationIsolationRule> rules = [
    TranslationIsolationRule(
      category: TranslationIsolationCategory.credentials,
      label: 'API Key、Token、认证头',
      webDavAllowed: false,
      lanExchangeAllowed: false,
      sensitiveBackupAllowed: false,
      importAllowed: false,
    ),
    TranslationIsolationRule(
      category: TranslationIsolationCategory.customEndpoints,
      label: '自定义服务地址与含凭据 URL',
      webDavAllowed: false,
      lanExchangeAllowed: false,
      sensitiveBackupAllowed: false,
      importAllowed: false,
    ),
    TranslationIsolationRule(
      category: TranslationIsolationCategory.companionSecrets,
      label: 'Companion 地址、配对密钥、TLS 指纹',
      webDavAllowed: false,
      lanExchangeAllowed: false,
      sensitiveBackupAllowed: false,
      importAllowed: false,
    ),
    TranslationIsolationRule(
      category: TranslationIsolationCategory.offlineModels,
      label: '离线模型权重、临时下载、旧版、本机路径',
      webDavAllowed: false,
      lanExchangeAllowed: false,
      sensitiveBackupAllowed: false,
      importAllowed: false,
    ),
    TranslationIsolationRule(
      category: TranslationIsolationCategory.transcriptsAndCaches,
      label: '字幕记录、ASR 缓存、录播中间日志与 .partial',
      webDavAllowed: false,
      lanExchangeAllowed: false,
      sensitiveBackupAllowed: false,
      importAllowed: false,
    ),
    TranslationIsolationRule(
      category: TranslationIsolationCategory.portablePreferences,
      label: '字幕外观样式、目标语言、偏移偏好',
      webDavAllowed: true,
      lanExchangeAllowed: true,
      sensitiveBackupAllowed: true,
      importAllowed: true,
    ),
    TranslationIsolationRule(
      category: TranslationIsolationCategory.portableGlossary,
      label: '用户主动保存的术语表（含必要作用域）',
      webDavAllowed: true,
      lanExchangeAllowed: true,
      sensitiveBackupAllowed: true,
      importAllowed: true,
    ),
  ];

  /// Explicit non-portable local/sensitive translation preference keys.
  static const Set<String> blockedKeys = {
    'translationApiKey',
    'translationAuthToken',
    'translationAuthHeaders',
    'translationCustomEndpoint',
    'translationCloudTextProviderId',
    'translationCloudSpeechProviderId',
    'translationCloudTextModel',
    'translationCloudSpeechModel',
    'translationCompanionHost',
    'translationCompanionToken',
    'translationCompanionPairCode',
    'translationCompanionTlsFingerprint',
    'translationCustomFontPath',
    'translationOfflineModelDir',
    'translationOfflineModelManifest',
    'translationOfflineModelPaths',
    'translationTranscriptCache',
    'translationTranscriptHistory',
    'translationAsrCacheDir',
    'translationRecordingPartialDir',
    'translationRecordingIntermediateLogs',
    'translationExperimentalWindowsLiveCaptions',
    'translationUseAppleTranslation',
  };

  /// Explicit portable translation preference keys allowed in WebDAV / LAN sync.
  static const Set<String> portableKeys = {
    'translationEnabled',
    'translationMode',
    'translationLatencyProfile',
    'translationShowLatencyHud',
    'translationInputSource',
    'translationSourceLanguage',
    'translationTargetLanguage',
    'translationDisplayMode',
    'translationLandscapeDisplayMode',
    'translationChatDisplayMode',
    'translationDanmakuDisplayMode',
    'translationTargetTextColor',
    'translationSourceTextColor',
    'translationScrimColor',
    'translationStrokeColor',
    'translationStrokeWidth',
    'translationGlowEnabled',
    'translationGlowColor',
    'translationGlowRadius',
    'translationFontFamily',
    'translationFontWeightIndex',
    'translationCaptionMaxLines',
    'translationCaptionHoldSeconds',
    'translationCaptionHorizontalAlign',
    'translationCaptionCornerRadius',
    'translationAppearancePreset',
    'translationTargetFontSize',
    'translationSourceFontSize',
    'translationScrimOpacity',
    'translationStrokeEnabled',
    'translationTargetOnTop',
    'translationLandscapeCaptionTargetOnTop',
    'translationChatTargetOnTop',
    'translationDanmakuTargetOnTop',
    'translationPreferLetterboxBottom',
    'translationSubtitleOffsetMs',
    'translationSpeechOffsetMs',
    'translationTranslateSuperChat',
    'translationTranslateVisibleChat',
    'translationPreferExistingSubtitles',
    'translationSilenceGateLevel',
    'translationSessionBudgetCents',
    'translationDailyBudgetCents',
    'translationContextWindowSize',
    'translationIncludeRoomMetadata',
    'translationSpeakCommittedCaptions',
    'translationGlossaryRevision',
    'translationGlossary',
    'translationBuiltInSlangEnabled',
    'translationEnabledSlangPacks',
    'translationCaptionAnchors',
  };

  static final RegExp _blockedKeyPattern = RegExp(
    '(?:translation.*(?:api[_-]?key|token|secret|auth|header|endpoint|url|companion|tls|fingerprint|pair|model[_-]?(?:dir|path|weight|manifest)|transcript|asr[_-]?cache|partial|intermediate[_-]?log))',
    caseSensitive: false,
  );

  static final RegExp _secretValuePattern = RegExp(
    r'(?:sk-[A-Za-z0-9_-]{12,}|bearer\s+\S+|deepl-auth-key\s+\S+|\b(?:api[_-]?key|access[_-]?token|token|secret|authorization|password|pair[_-]?code|tls[_-]?fingerprint)\s*[:=]\s*\S+)',
    caseSensitive: false,
  );

  static final RegExp _localPathOrUrlPattern = RegExp(
    r'(?:://|^(?:[A-Za-z]:[\\/]|/|\\\\)|\.partial$|\.onnx$|\.jsonl$)',
    caseSensitive: false,
  );

  static final RegExp _urlWithCredentialsPattern = RegExp(
    r'([a-z][a-z0-9+.-]*://)([^/\s:@]+):([^/\s@]+)@',
    caseSensitive: false,
  );

  static final RegExp _safeLangTag = RegExp(r'^[A-Za-z]{2,8}(?:-[A-Za-z0-9]{2,8})*$');

  /// Whether [key] matches a blocked credential, endpoint, path, or cache key.
  static bool isBlockedKey(String key) => blockedKeys.contains(key) || _blockedKeyPattern.hasMatch(key);

  /// Whether [value] (recursively up to depth 8) contains blocked secrets, URLs, or local paths.
  static bool isBlockedValue(Object? value, [int depth = 0]) {
    if (depth > 8) return true;
    if (value is String) {
      return _secretValuePattern.hasMatch(value) || _localPathOrUrlPattern.hasMatch(value);
    }
    if (value is List) {
      return value.any((item) => isBlockedValue(item, depth + 1));
    }
    if (value is Map) {
      for (final entry in value.entries) {
        final k = entry.key.toString();
        if (isBlockedKey(k) || isBlockedValue(k, depth + 1) || isBlockedValue(entry.value, depth + 1)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Strips all 5 blocked translation categories recursively before WebDAV/LAN export.
  ///
  /// Blocked categories are never exported even when [includeSensitiveBackup] is true.
  static TranslationJson sanitizeForExport(TranslationJson input, {bool includeSensitiveBackup = false}) {
    final _ = includeSensitiveBackup;
    return _sanitizeMap(input, 0);
  }

  /// Drops all 5 blocked translation categories recursively during backup/LAN restore.
  static TranslationJson sanitizeForImport(TranslationJson input) => _sanitizeMap(input, 0);

  /// Recursive sanitizer for any nested JSON value (Map, List, primitive).
  static Object? sanitizeValue(Object? value, {int depth = 0}) {
    if (depth > 8) return null;
    if (value == null || value is bool) return value;
    if (value is num) return value.isFinite ? value : null;
    if (value is String) {
      return isBlockedValue(value, depth) ? null : value;
    }
    if (value is List) {
      return _sanitizeList(value, depth + 1);
    }
    if (value is Map) {
      final asJson = <String, Object?>{for (final e in value.entries) e.key.toString(): e.value};
      return _sanitizeMap(asJson, depth + 1);
    }
    return null;
  }

  /// Strongly-typed whitelist rebuild for a `translation` settings section or
  /// flat portable translation preference keys.
  ///
  /// Retains only recognized [portableKeys] validated against strict scalar types
  /// (rejecting Maps/Lists/URLs/paths for scalar keys) plus schema-validated
  /// `translationGlossary` and `translationCaptionAnchors`.
  static TranslationJson sanitizeTranslationSection(Map<String, Object?> raw) {
    final out = <String, Object?>{};
    for (final key in portableKeys) {
      if (!raw.containsKey(key)) continue;
      final value = raw[key];
      if (key == 'translationGlossary') {
        final validated = _sanitizeGlossarySchema(value);
        if (validated != null) out[key] = validated;
        continue;
      }
      if (key == 'translationCaptionAnchors') {
        final validated = _sanitizeAnchorsSchema(value);
        if (validated != null) out[key] = validated;
        continue;
      }
      if (key == 'translationEnabledSlangPacks') {
        if (value is List) {
          final safePacks = <String>[
            for (final item in value.take(16))
              if (item is String && RegExp(r'^[a-z0-9_]{2,32}$').hasMatch(item.trim())) item.trim(),
          ];
          out[key] = safePacks;
        }
        continue;
      }
      if (value is Map || value is List) continue;
      if (isBlockedValue(value)) continue;
      final normalized = normalizeScalarPortablePreference(key, value);
      if (normalized == null || normalized is Map || normalized is List) continue;
      if (normalized is num && !normalized.isFinite) continue;
      if (isBlockedValue(normalized)) continue;
      out[key] = normalized;
    }
    return out;
  }

  /// Portable font choices without local paths.
  static const fontFamilies = {'', 'sans', 'serif', 'mono', 'rounded', 'custom'};

  /// Supported caption alignments.
  static const horizontalAlignments = {'left', 'center', 'right'};

  /// Strictly normalizes a scalar portable translation preference value by [key].
  static Object? normalizeScalarPortablePreference(String key, Object? raw) {
    bool? readBool() => raw is bool ? raw : null;
    int? readInt(int min, int max) => raw is int ? raw.clamp(min, max) : null;
    double? readDouble(double min, double max) => raw is num && raw.isFinite ? raw.toDouble().clamp(min, max) : null;
    String? readEnum(Iterable<String> allowed) {
      if (raw is! String) return null;
      final trimmed = raw.trim();
      return allowed.contains(trimmed) ? trimmed : null;
    }

    String? readLang() {
      if (raw is! String) return null;
      final trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed.length > 32) return null;
      if (trimmed == 'auto') return 'auto';
      return _safeLangTag.hasMatch(trimmed) ? trimmed : null;
    }

    return switch (key) {
      'translationEnabled' ||
      'translationShowLatencyHud' ||
      'translationGlowEnabled' ||
      'translationChatTargetOnTop' ||
      'translationDanmakuTargetOnTop' ||
      'translationStrokeEnabled' ||
      'translationTargetOnTop' ||
      'translationLandscapeCaptionTargetOnTop' ||
      'translationPreferLetterboxBottom' ||
      'translationTranslateSuperChat' ||
      'translationTranslateVisibleChat' ||
      'translationPreferExistingSubtitles' ||
      'translationIncludeRoomMetadata' ||
      'translationSpeakCommittedCaptions' ||
      'translationBuiltInSlangEnabled' => readBool(),
      'translationLatencyProfile' => readEnum(TranslationLatencyProfile.values.map((e) => e.name)),
      'translationMode' => readEnum(TranslationMode.values.map((e) => e.name)),
      'translationInputSource' => readEnum(TranslationInputSource.values.map((e) => e.name)),
      'translationStrokeWidth' => readDouble(0, 6),
      'translationGlowRadius' => readDouble(0, 24),
      'translationFontFamily' => readEnum(fontFamilies),
      'translationFontWeightIndex' => readInt(0, 2),
      'translationCaptionMaxLines' => readInt(2, 4),
      'translationCaptionHoldSeconds' => readInt(0, 15),
      'translationCaptionHorizontalAlign' => readEnum(horizontalAlignments),
      'translationCaptionCornerRadius' => readDouble(0, 20),
      'translationTargetTextColor' ||
      'translationSourceTextColor' ||
      'translationScrimColor' ||
      'translationStrokeColor' ||
      'translationGlowColor' => readInt(0, 0xFFFFFFFF),
      'translationLandscapeDisplayMode' when raw == 'follow' => 'follow',
      'translationLandscapeDisplayMode' ||
      'translationChatDisplayMode' ||
      'translationDanmakuDisplayMode' ||
      'translationDisplayMode' => readEnum(TranslationDisplayMode.values.map((e) => e.name)),
      'translationAppearancePreset' => readEnum(TranslationAppearancePreset.values.map((e) => e.name)),
      'translationSilenceGateLevel' => readEnum(SilenceGateLevel.values.map((e) => e.name)),
      'translationSourceLanguage' || 'translationTargetLanguage' => readLang(),
      'translationTargetFontSize' => readDouble(10, 48),
      'translationSourceFontSize' => readDouble(8, 36),
      'translationScrimOpacity' => readDouble(0, 1),
      'translationSubtitleOffsetMs' || 'translationSpeechOffsetMs' => readInt(-3000, 3000),
      'translationSessionBudgetCents' => readInt(0, 1000000),
      'translationDailyBudgetCents' => readInt(0, 10000000),
      'translationContextWindowSize' => readInt(0, 8),
      'translationGlossaryRevision' => readInt(0, 1 << 30),
      _ => null,
    };
  }

  static TranslationJson _sanitizeMap(TranslationJson input, int depth) {
    if (depth > 8) return const {};
    final out = <String, Object?>{};
    for (final entry in input.entries) {
      final key = entry.key;
      final value = entry.value;
      if (isBlockedKey(key) || isBlockedValue(key, depth + 1)) continue;

      if (key == 'translation' && value is Map) {
        final asJson = <String, Object?>{for (final e in value.entries) e.key.toString(): e.value};
        out[key] = sanitizeTranslationSection(asJson);
        continue;
      }

      if (key.startsWith('translation')) {
        final rebuilt = sanitizeTranslationSection({key: value});
        if (rebuilt.containsKey(key)) {
          out[key] = rebuilt[key];
        }
        continue;
      }

      if (value is Map) {
        final asJson = <String, Object?>{for (final e in value.entries) e.key.toString(): e.value};
        out[key] = _sanitizeMap(asJson, depth + 1);
      } else if (value is List) {
        out[key] = _sanitizeList(value, depth + 1);
      } else if (value is String) {
        if (_secretValuePattern.hasMatch(value)) continue;
        out[key] = value;
      } else {
        out[key] = value;
      }
    }
    return out;
  }

  static List<Object?> _sanitizeList(List<Object?> input, int depth) {
    if (depth > 8) return const [];
    final out = <Object?>[];
    for (final item in input.take(8192)) {
      if (item == null || item is bool) {
        out.add(item);
      } else if (item is num) {
        if (item.isFinite) out.add(item);
      } else if (item is String) {
        if (!_secretValuePattern.hasMatch(item) && !_localPathOrUrlPattern.hasMatch(item)) {
          out.add(item);
        }
      } else if (item is List) {
        out.add(_sanitizeList(item, depth + 1));
      } else if (item is Map) {
        final asJson = <String, Object?>{for (final e in item.entries) e.key.toString(): e.value};
        final cleaned = _sanitizeMap(asJson, depth + 1);
        if (cleaned.isNotEmpty || asJson.isEmpty) {
          out.add(cleaned);
        }
      }
    }
    return out;
  }

  static TranslationJson? _sanitizeGlossarySchema(Object? raw) {
    if (raw is! Map) return null;
    final revRaw = raw['revision'];
    final rev = revRaw is int && revRaw >= 0 ? revRaw : 0;
    final entriesRaw = raw['entries'];
    final safeEntries = <TranslationJson>[];
    if (entriesRaw is List) {
      for (final item in entriesRaw.take(4096)) {
        if (item is! Map) continue;
        final asJson = <String, Object?>{for (final e in item.entries) e.key.toString(): e.value};
        if (isBlockedValue(asJson)) continue;
        final parsed = GlossaryEntry.fromJson(asJson);
        if (parsed != null) safeEntries.add(parsed.toJson());
      }
    }
    return {'revision': rev, 'entries': safeEntries};
  }

  static TranslationJson? _sanitizeAnchorsSchema(Object? raw) {
    if (raw is! Map) return null;
    final out = <String, Object?>{};
    for (final entry in raw.entries.take(16)) {
      final k = entry.key.toString();
      if (k.length > 64 || isBlockedKey(k) || isBlockedValue(k)) continue;
      if (entry.value is! Map) continue;
      final asJson = <String, Object?>{for (final e in (entry.value as Map).entries) e.key.toString(): e.value};
      final parsed = CaptionAnchor.fromJson(asJson);
      if (parsed != null) out[k] = parsed.toJson();
    }
    return out;
  }

  /// Redacts API keys, bearer/DeepL tokens, auth headers, URL credentials, and
  /// pairing secrets from logs and diagnostics before any truncation.
  static String redactDiagnostic(String input) {
    var result = input;
    result = result.replaceAllMapped(_urlWithCredentialsPattern, (m) => '${m.group(1)}[REDACTED]:[REDACTED]@');
    result = result.replaceAll(
      RegExp(
        '(?:oc_sk_|gsk_)[A-Za-z0-9_-]{8,}|AIza[A-Za-z0-9_-]{20,}|'
        '[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}:fx',
      ),
      '[REDACTED]',
    );
    result = result.replaceAll(RegExp('sk-[A-Za-z0-9_-]{8,}'), 'sk-••••[REDACTED]');
    result = result.replaceAllMapped(
      RegExp(r'((?:Bearer|DeepL-Auth-Key)\s+)[A-Za-z0-9._~:/+-]+=*', caseSensitive: false),
      (m) => '${m.group(1)}[REDACTED]',
    );
    result = result.replaceAllMapped(
      RegExp(
        r'((?:authorization|x-api-key|x-purelive-tls-fingerprint|api[_-]?key|access[_-]?token|token|secret|password|pair[_-]?code|tls[_-]?fingerprint)\s*[:=]\s*)[^\s,;"}&]+',
        caseSensitive: false,
      ),
      (m) => '${m.group(1)}[REDACTED]',
    );
    return result;
  }
}
