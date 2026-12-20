part of '../astra_contracts.dart';

/// Top-level inference placement for real-time translation.
enum TranslationMode { cloudByok, companion, localOffline }

/// Orthogonal input source selection (decoupled from inference placement).
enum TranslationInputSource {
  autoPreferExisting,
  existingSubtitleOnly,
  speechOnly,
}

/// Output display form for the live caption overlay.
enum TranslationDisplayMode { bilingual, targetOnly, sourceOnly }

/// Visual presets for caption overlay styling.
enum TranslationAppearancePreset { standard, clean, cinema, highContrast }

/// Four-layer silence hallucination gate sensitivity.
enum SilenceGateLevel { standard, strict }

/// Resolution priority: room > streamer > global.
enum GlossaryScope { global, streamer, room }

/// Conflict handling when batch-importing glossary entries.
enum GlossaryImportConflictPolicy { keepExisting, overwrite, skip }

/// Build distribution flavor: Standard ships 0 ONNX; PureLive AI adds local offline.
enum TranslationBuildFlavor { standard, pureLiveAi }

/// Kind of offline model managed by PureLive AI.
enum OfflineModelKind { vad, streamingAsr, textTranslation }

/// Nine-state atomic download, verification, trial-load and rollback lifecycle.
enum OfflineModelStatus {
  notInstalled,
  downloading,
  paused,
  verifying,
  waitingResource,
  trialLoading,
  ready,
  updating,
  rollingBack,
  failed,
}

/// Normalized overlay anchor relative to the measured safe caption rect `[0..1]`.
final class CaptionAnchor {
  const CaptionAnchor({this.anchorX = 0.5, this.anchorY = 1.0});

  final double anchorX;
  final double anchorY;

  CaptionAnchor clamped() => CaptionAnchor(
    anchorX: anchorX.isFinite ? anchorX.clamp(0.0, 1.0) : 0.5,
    anchorY: anchorY.isFinite ? anchorY.clamp(0.0, 1.0) : 1.0,
  );

  Json toJson() => {'x': anchorX, 'y': anchorY};

  static CaptionAnchor? fromJson(Object? raw) {
    if (raw is! Json) return null;
    final x = raw['x'];
    final y = raw['y'];
    if (x is! num || y is! num || !x.isFinite || !y.isFinite) return null;
    return CaptionAnchor(
      anchorX: x.toDouble(),
      anchorY: y.toDouble(),
    ).clamped();
  }

  @override
  bool operator ==(Object other) =>
      other is CaptionAnchor &&
      other.anchorX == anchorX &&
      other.anchorY == anchorY;

  @override
  int get hashCode => Object.hash(anchorX, anchorY);
}

/// Scoped and language-pair-bound glossary entry (`room > streamer > global`).
final class GlossaryEntry {
  const GlossaryEntry({
    required this.id,
    required this.sourceTerm,
    required this.targetTerm,
    required this.sourceLanguage,
    required this.targetLanguage,
    this.scope = GlossaryScope.global,
    this.roomKey = '',
    this.streamerKey = '',
    this.caseSensitive = false,
  });

  final String id;
  final String sourceTerm;
  final String targetTerm;
  final String sourceLanguage;
  final String targetLanguage;
  final GlossaryScope scope;
  final String roomKey;
  final String streamerKey;
  final bool caseSensitive;

  GlossaryEntry copyWith({
    String? id,
    String? sourceTerm,
    String? targetTerm,
    String? sourceLanguage,
    String? targetLanguage,
    GlossaryScope? scope,
    String? roomKey,
    String? streamerKey,
    bool? caseSensitive,
  }) => GlossaryEntry(
    id: id ?? this.id,
    sourceTerm: sourceTerm ?? this.sourceTerm,
    targetTerm: targetTerm ?? this.targetTerm,
    sourceLanguage: sourceLanguage ?? this.sourceLanguage,
    targetLanguage: targetLanguage ?? this.targetLanguage,
    scope: scope ?? this.scope,
    roomKey: roomKey ?? this.roomKey,
    streamerKey: streamerKey ?? this.streamerKey,
    caseSensitive: caseSensitive ?? this.caseSensitive,
  );

  Json toJson() => {
    'id': id,
    'sourceTerm': sourceTerm,
    'targetTerm': targetTerm,
    'sourceLanguage': sourceLanguage,
    'targetLanguage': targetLanguage,
    'scope': scope.name,
    if (roomKey.isNotEmpty) 'roomKey': roomKey,
    if (streamerKey.isNotEmpty) 'streamerKey': streamerKey,
    if (caseSensitive) 'caseSensitive': true,
  };

  static GlossaryEntry? fromJson(Object? raw) {
    if (raw is! Json) return null;
    String readStr(String key, [int maxLen = 256]) {
      final v = raw[key];
      if (v is! String || v.length > maxLen || v.contains('\u0000')) return '';
      return v.trim();
    }

    final id = readStr('id', 96);
    final sourceTerm = readStr('sourceTerm', 256);
    final targetTerm = readStr('targetTerm', 256);
    final sourceLang = readStr('sourceLanguage', 32);
    final targetLang = readStr('targetLanguage', 32);
    if (sourceTerm.isEmpty ||
        targetTerm.isEmpty ||
        sourceLang.isEmpty ||
        targetLang.isEmpty) {
      return null;
    }
    final scopeName = readStr('scope', 32);
    final scope =
        GlossaryScope.values.asNameMap()[scopeName] ?? GlossaryScope.global;
    final roomKey = readStr('roomKey', 128);
    final streamerKey = readStr('streamerKey', 128);
    if (scope == GlossaryScope.room && roomKey.isEmpty) return null;
    if (scope == GlossaryScope.streamer && streamerKey.isEmpty) return null;
    return GlossaryEntry(
      id: id.isEmpty ? '${scope.name}:$sourceLang>$targetLang:$sourceTerm' : id,
      sourceTerm: sourceTerm,
      targetTerm: targetTerm,
      sourceLanguage: sourceLang,
      targetLanguage: targetLang,
      scope: scope,
      roomKey: roomKey,
      streamerKey: streamerKey,
      caseSensitive: raw['caseSensitive'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GlossaryEntry &&
      other.id == id &&
      other.sourceTerm == sourceTerm &&
      other.targetTerm == targetTerm &&
      other.sourceLanguage == sourceLanguage &&
      other.targetLanguage == targetLanguage &&
      other.scope == scope &&
      other.roomKey == roomKey &&
      other.streamerKey == streamerKey &&
      other.caseSensitive == caseSensitive;

  @override
  int get hashCode => Object.hash(
    id,
    sourceTerm,
    targetTerm,
    sourceLanguage,
    targetLanguage,
    scope,
    roomKey,
    streamerKey,
    caseSensitive,
  );
}

/// A registry snapshot of verified pairs. Two independent sets would turn
/// ja→zh-CN and en→zh-TW into four apparently available translations.
abstract interface class OfflineLanguageAccess {
  OfflineLanguageMatrix get offlineLanguages;
}

final class OfflineLanguageMatrix {
  OfflineLanguageMatrix({
    required Iterable<OfflineModelManifest> textModels,
    Iterable<String> speech = const [],
  }) : speechSources = Set.unmodifiable(speech.map(base)),
       pairs = Set.unmodifiable({
         for (final model in textModels)
           if (model.kind == OfflineModelKind.textTranslation)
             for (final from in model.supportedSourceLanguages)
               for (final to in model.supportedTargetLanguages) (base(from), to),
       });

  final Set<String> speechSources;
  final Set<(String, String)> pairs;
  static String base(String language) {
    final code = language.trim().toLowerCase().split(RegExp('[-_]')).first;
    return switch (code) {
      '' || 'und' || 'unknown' => 'auto',
      'eng' => 'en',
      'jpn' => 'ja',
      'kor' => 'ko',
      'zho' || 'chi' => 'zh',
      _ => code,
    };
  }

  bool canRecognize(String source) => speechSources.isNotEmpty &&
      (base(source) == 'auto' || speechSources.contains(base(source)));

  bool canTranslate(String source, String target, {bool fromSpeech = false}) {
    final lang = base(source);
    return pairs.any((pair) => pair.$2 == target &&
        (lang == 'auto' || pair.$1 == lang) &&
        (!fromSpeech || speechSources.contains(pair.$1)));
  }

  // Explicit settings and track metadata take precedence over script hints.
  // A Han-only string may be Japanese or Chinese. Never guess from the
  // installed packages, and never turn a mismatch into a cloud request.
  static final _kana = RegExp(r'[\u3041-\u3096\u30a1-\u30fa\uff66-\uff9f]');
  static final _hangul = RegExp(r'[\u3131-\u318e\uac00-\ud7a3]');
  static final _latin = RegExp('[a-zA-Z]');
  static final _other = RegExp(r'[\u3400-\u9fff\u0400-\u052f\u0600-\u06ff]');

  static String sourceFor(String requested, String text, {String detected = ''}) {
    final lang = base(requested);
    if (lang != 'auto') return lang;
    final hint = base(detected);
    if (hint != 'auto') return hint;
    final kana = _kana.hasMatch(text);
    final korean = _hangul.hasMatch(text);
    if (kana != korean) return kana ? 'ja' : 'ko';
    if (!kana && _latin.hasMatch(text) && !_other.hasMatch(text)) return 'en';
    return 'auto';
  }
}

/// Metadata manifest for one PureLive AI offline model package.
final class OfflineModelManifest {
  const OfflineModelManifest({
    required this.modelId,
    required this.displayName,
    required this.kind,
    required this.version,
    required this.runtimeVersion,
    required this.supportedSourceLanguages,
    required this.supportedTargetLanguages,
    required this.downloadBytes,
    required this.installedBytes,
    required this.estimatedMemoryBytes,
    required this.minimumRamBytes,
    required this.license,
    this.referenceRtf,
    this.sha256 = '',
    this.source = '',
    this.isMeasuredLocally = false,
  });

  final String modelId;
  final String displayName;
  final OfflineModelKind kind;
  final String version;
  final String runtimeVersion;
  final List<String> supportedSourceLanguages;
  final List<String> supportedTargetLanguages;
  final int downloadBytes;
  final int installedBytes;
  final int estimatedMemoryBytes;
  final int minimumRamBytes;
  final double? referenceRtf;
  final String sha256;
  final String license;
  final String source;
  final bool isMeasuredLocally;

  /// Peak additional disk space required before downloading/installing:
  /// remaining temp download + unpacked install + atomic switch workspace + safety margin.
  int requiredAdditionalDiskBytes({
    int alreadyDownloadedBytes = 0,
    int workspaceBytes = 16 * 1024 * 1024,
    int safetyMarginBytes = 64 * 1024 * 1024,
  }) {
    final remainingDownload = (downloadBytes - alreadyDownloadedBytes).clamp(
      0,
      downloadBytes,
    );
    return remainingDownload +
        installedBytes +
        workspaceBytes +
        safetyMarginBytes;
  }

  Json toJson() => {
    'modelId': modelId,
    'displayName': displayName,
    'kind': kind.name,
    'version': version,
    'runtimeVersion': runtimeVersion,
    'supportedSourceLanguages': supportedSourceLanguages,
    'supportedTargetLanguages': supportedTargetLanguages,
    'downloadBytes': downloadBytes,
    'installedBytes': installedBytes,
    'estimatedMemoryBytes': estimatedMemoryBytes,
    'minimumRamBytes': minimumRamBytes,
    if (referenceRtf != null) 'referenceRtf': referenceRtf,
    'sha256': sha256,
    'license': license,
    'source': source,
    'isMeasuredLocally': isMeasuredLocally,
  };
}

/// Curated 5-item PureLive AI offline catalog.
/// Explicitly excludes SenseVoice INT8, NLLB-200, 1.5B-3B LLMs, and ML Kit.
abstract final class OfflineModelCatalog {
  static const int _mib = 1024 * 1024;
  static const int _minRam6GiB = 6 * 1024 * _mib;

  static const sileroVad = OfflineModelManifest(
    modelId: 'silero-vad-v5',
    displayName: 'Silero VAD',
    kind: OfflineModelKind.vad,
    version: '5.1.2',
    runtimeVersion: 'onnxruntime-1.20',
    supportedSourceLanguages: ['auto'],
    supportedTargetLanguages: [],
    downloadBytes: 15 * _mib,
    installedBytes: 15 * _mib,
    estimatedMemoryBytes: 15 * _mib,
    minimumRamBytes: _minRam6GiB,
    referenceRtf: 0.02,
    license: 'MIT',
    source: 'silero-vad',
  );

  static const streamingZipformerInt8 = OfflineModelManifest(
    modelId: 'streaming-zipformer-int8',
    displayName: 'Streaming Zipformer INT8',
    kind: OfflineModelKind.streamingAsr,
    version: '1.0.0',
    runtimeVersion: 'sherpa-onnx-1.11',
    supportedSourceLanguages: ['ja', 'en', 'ko', 'zh'],
    supportedTargetLanguages: [],
    downloadBytes: 118 * _mib,
    installedBytes: 126 * _mib,
    estimatedMemoryBytes: 110 * _mib,
    minimumRamBytes: _minRam6GiB,
    referenceRtf: 0.18,
    license: 'Apache-2.0',
    source: 'k2-fsa/sherpa-onnx',
  );

  static const marianJaZhInt8 = OfflineModelManifest(
    modelId: 'marian-mt-ja-zh-int8',
    displayName: 'MarianMT / Bergamot INT8（日 → 中）',
    kind: OfflineModelKind.textTranslation,
    version: '1.0.0',
    runtimeVersion: 'bergamot-int8-1.0',
    supportedSourceLanguages: ['ja'],
    supportedTargetLanguages: ['zh-CN', 'zh-TW'],
    downloadBytes: 88 * _mib,
    installedBytes: 96 * _mib,
    estimatedMemoryBytes: 110 * _mib,
    minimumRamBytes: _minRam6GiB,
    referenceRtf: 0.06,
    license: 'MPL-2.0',
    source: 'browsermt/bergamot',
  );

  static const marianEnZhInt8 = OfflineModelManifest(
    modelId: 'marian-mt-en-zh-int8',
    displayName: 'MarianMT / Bergamot INT8（英 → 中）',
    kind: OfflineModelKind.textTranslation,
    version: '1.0.0',
    runtimeVersion: 'bergamot-int8-1.0',
    supportedSourceLanguages: ['en'],
    supportedTargetLanguages: ['zh-CN', 'zh-TW'],
    downloadBytes: 84 * _mib,
    installedBytes: 92 * _mib,
    estimatedMemoryBytes: 105 * _mib,
    minimumRamBytes: _minRam6GiB,
    referenceRtf: 0.05,
    license: 'MPL-2.0',
    source: 'browsermt/bergamot',
  );

  static const marianKoZhInt8 = OfflineModelManifest(
    modelId: 'marian-mt-ko-zh-int8',
    displayName: 'MarianMT / Bergamot INT8（韩 → 中）',
    kind: OfflineModelKind.textTranslation,
    version: '1.0.0',
    runtimeVersion: 'bergamot-int8-1.0',
    supportedSourceLanguages: ['ko'],
    supportedTargetLanguages: ['zh-CN', 'zh-TW'],
    downloadBytes: 86 * _mib,
    installedBytes: 94 * _mib,
    estimatedMemoryBytes: 108 * _mib,
    minimumRamBytes: _minRam6GiB,
    referenceRtf: 0.06,
    license: 'MPL-2.0',
    source: 'browsermt/bergamot',
  );

  static const List<OfflineModelManifest> pureLiveAiModels = [
    sileroVad,
    streamingZipformerInt8,
    marianJaZhInt8,
    marianEnZhInt8,
    marianKoZhInt8,
  ];
}

/// Non-disableable hardware, memory, thread, RTF, and thermal guardrails for PureLive AI.
final class OfflineGuardrailSpec {
  const OfflineGuardrailSpec();

  static const int minRamBytes = 6 * 1024 * 1024 * 1024;
  static const int recommendedRamBytes = 8 * 1024 * 1024 * 1024;
  static const int maxSharedThreads = 2;
  static const int targetAiMemoryBytes = 400 * 1024 * 1024;
  static const int degradeAiMemoryBytes = 500 * 1024 * 1024;
  static const double maxSustainedRtf = 0.7;
  static const Duration rtfSustainWindow = Duration(seconds: 30);

  /// Guardrails are strictly read-only and cannot be disabled by users.
  bool get canDisable => false;

  /// Offline overload/failure must NEVER silently switch to a paid cloud engine.
  bool get allowAutoSwitchToPaidCloud => false;

  /// Severe thermal throttling triggers immediate protection (0s wait).
  bool get immediateThermalProtection => true;

  bool isHardwareEligible({
    required int totalRamBytes,
    required bool isArm64,
    required bool hardwareVideoDecodeVerified,
  }) => totalRamBytes >= minRamBytes && isArm64 && hardwareVideoDecodeVerified;
}

/// Portable user preferences for real-time translation.
/// Default state is strictly OFF (`enabled = false`) for zero idle overhead.
final class TranslationPreferences {
  const TranslationPreferences({
    this.enabled = false,
    this.mode = TranslationMode.cloudByok,
    this.inputSource = TranslationInputSource.autoPreferExisting,
    this.sourceLanguage = 'auto',
    this.targetLanguage = 'zh-CN',
    this.displayMode = TranslationDisplayMode.bilingual,
    this.appearancePreset = TranslationAppearancePreset.standard,
    this.targetFontSize = 15.0,
    this.sourceFontSize = 12.0,
    this.scrimOpacity = 0.74,
    this.strokeEnabled = true,
    this.targetOnTop = true,
    this.preferLetterboxBottom = true,
    this.subtitleOffsetMs = 0,
    this.speechOffsetMs = 0,
    this.translateSuperChat = true,
    this.translateVisibleChat = false,
    this.preferExistingSubtitles = true,
    this.silenceGateLevel = SilenceGateLevel.standard,
    this.sessionBudgetCents = 0,
    this.dailyBudgetCents = 0,
    this.contextWindowSize = 4,
    this.includeRoomMetadata = true,
    this.speakCommittedCaptions = false,
    this.glossaryRevision = 0,
    this.glossary = const [],
    this.captionAnchors = const {},
    this.guardrails = const OfflineGuardrailSpec(),
    this.offlineCatalog = OfflineModelCatalog.pureLiveAiModels,
  });

  static const int minOffsetMs = -3000;
  static const int maxOffsetMs = 3000;
  static const int offsetStepMs = 100;

  /// Master switch. Default `false` (zero network/audio/FFmpeg/model overhead).
  final bool enabled;
  final TranslationMode mode;
  final TranslationInputSource inputSource;
  final String sourceLanguage;
  final String targetLanguage;
  final TranslationDisplayMode displayMode;
  final TranslationAppearancePreset appearancePreset;
  final double targetFontSize;
  final double sourceFontSize;
  final double scrimOpacity;
  final bool strokeEnabled;
  final bool targetOnTop;
  final bool preferLetterboxBottom;

  /// Independent display offset for existing/VOD subtitles (`-3000..+3000ms`).
  /// Positive = delay display; negative = show earlier.
  final int subtitleOffsetMs;

  /// Independent display offset for speech-generated captions (`-3000..+3000ms`).
  final int speechOffsetMs;

  /// Preference default `true`, but strictly gated by `enabled == true`.
  final bool translateSuperChat;
  final bool translateVisibleChat;
  final bool preferExistingSubtitles;
  final SilenceGateLevel silenceGateLevel;

  /// Budget caps in currency minor units (cents). `0` means no cap configured.
  final int sessionBudgetCents;
  final int dailyBudgetCents;

  /// Sliding context window of recent committed sentences (0..8, recommended 3..5).
  final int contextWindowSize;
  final bool includeRoomMetadata;
  final bool speakCommittedCaptions;

  final int glossaryRevision;
  final List<GlossaryEntry> glossary;
  final Map<String, CaptionAnchor> captionAnchors;
  final OfflineGuardrailSpec guardrails;
  final List<OfflineModelManifest> offlineCatalog;

  static int clampOffsetMs(int ms) => ms.clamp(minOffsetMs, maxOffsetMs);

  TranslationPreferences copyWith({
    bool? enabled,
    TranslationMode? mode,
    TranslationInputSource? inputSource,
    String? sourceLanguage,
    String? targetLanguage,
    TranslationDisplayMode? displayMode,
    TranslationAppearancePreset? appearancePreset,
    double? targetFontSize,
    double? sourceFontSize,
    double? scrimOpacity,
    bool? strokeEnabled,
    bool? targetOnTop,
    bool? preferLetterboxBottom,
    int? subtitleOffsetMs,
    int? speechOffsetMs,
    bool? translateSuperChat,
    bool? translateVisibleChat,
    bool? preferExistingSubtitles,
    SilenceGateLevel? silenceGateLevel,
    int? sessionBudgetCents,
    int? dailyBudgetCents,
    int? contextWindowSize,
    bool? includeRoomMetadata,
    bool? speakCommittedCaptions,
    int? glossaryRevision,
    List<GlossaryEntry>? glossary,
    Map<String, CaptionAnchor>? captionAnchors,
  }) => TranslationPreferences(
    enabled: enabled ?? this.enabled,
    mode: mode ?? this.mode,
    inputSource: inputSource ?? this.inputSource,
    sourceLanguage: sourceLanguage ?? this.sourceLanguage,
    targetLanguage: targetLanguage ?? this.targetLanguage,
    displayMode: displayMode ?? this.displayMode,
    appearancePreset: appearancePreset ?? this.appearancePreset,
    targetFontSize: (targetFontSize ?? this.targetFontSize).clamp(10.0, 48.0),
    sourceFontSize: (sourceFontSize ?? this.sourceFontSize).clamp(8.0, 36.0),
    scrimOpacity: (scrimOpacity ?? this.scrimOpacity).clamp(0.0, 1.0),
    strokeEnabled: strokeEnabled ?? this.strokeEnabled,
    targetOnTop: targetOnTop ?? this.targetOnTop,
    preferLetterboxBottom: preferLetterboxBottom ?? this.preferLetterboxBottom,
    subtitleOffsetMs: clampOffsetMs(subtitleOffsetMs ?? this.subtitleOffsetMs),
    speechOffsetMs: clampOffsetMs(speechOffsetMs ?? this.speechOffsetMs),
    translateSuperChat: translateSuperChat ?? this.translateSuperChat,
    translateVisibleChat: translateVisibleChat ?? this.translateVisibleChat,
    preferExistingSubtitles:
        preferExistingSubtitles ?? this.preferExistingSubtitles,
    silenceGateLevel: silenceGateLevel ?? this.silenceGateLevel,
    sessionBudgetCents: (sessionBudgetCents ?? this.sessionBudgetCents).clamp(
      0,
      1000000,
    ),
    dailyBudgetCents: (dailyBudgetCents ?? this.dailyBudgetCents).clamp(
      0,
      10000000,
    ),
    contextWindowSize: (contextWindowSize ?? this.contextWindowSize).clamp(
      0,
      8,
    ),
    includeRoomMetadata: includeRoomMetadata ?? this.includeRoomMetadata,
    speakCommittedCaptions:
        speakCommittedCaptions ?? this.speakCommittedCaptions,
    glossaryRevision: glossaryRevision ?? this.glossaryRevision,
    glossary: glossary ?? this.glossary,
    captionAnchors: captionAnchors ?? this.captionAnchors,
    guardrails: guardrails,
    offlineCatalog: offlineCatalog,
  );

  /// Portable-only serialization (strictly excludes keys, endpoints, tokens, models, caches).
  Json toPortableJson() => {
    'translationEnabled': enabled,
    'translationMode': mode.name,
    'translationInputSource': inputSource.name,
    'translationSourceLanguage': sourceLanguage,
    'translationTargetLanguage': targetLanguage,
    'translationDisplayMode': displayMode.name,
    'translationAppearancePreset': appearancePreset.name,
    'translationTargetFontSize': targetFontSize,
    'translationSourceFontSize': sourceFontSize,
    'translationScrimOpacity': scrimOpacity,
    'translationStrokeEnabled': strokeEnabled,
    'translationTargetOnTop': targetOnTop,
    'translationPreferLetterboxBottom': preferLetterboxBottom,
    'translationSubtitleOffsetMs': subtitleOffsetMs,
    'translationSpeechOffsetMs': speechOffsetMs,
    'translationTranslateSuperChat': translateSuperChat,
    'translationTranslateVisibleChat': translateVisibleChat,
    'translationPreferExistingSubtitles': preferExistingSubtitles,
    'translationSilenceGateLevel': silenceGateLevel.name,
    'translationSessionBudgetCents': sessionBudgetCents,
    'translationDailyBudgetCents': dailyBudgetCents,
    'translationContextWindowSize': contextWindowSize,
    'translationIncludeRoomMetadata': includeRoomMetadata,
    'translationSpeakCommittedCaptions': speakCommittedCaptions,
    'translationGlossaryRevision': glossaryRevision,
    'translationGlossary': {
      'revision': glossaryRevision,
      'entries': [for (final e in glossary) e.toJson()],
    },
    'translationCaptionAnchors': {
      for (final e in captionAnchors.entries) e.key: e.value.toJson(),
    },
  };

  static TranslationPreferences fromPortableJson(Json raw) {
    final safe = TranslationSyncIsolation.sanitizeForImport(raw);
    bool flag(String k, bool fallback) =>
        preferenceRules[k]?.normalize(safe[k]) as bool? ?? fallback;
    int integer(String k, int fallback) =>
        preferenceRules[k]?.normalize(safe[k]) as int? ?? fallback;
    double decimal(String k, double fallback) =>
        (preferenceRules[k]?.normalize(safe[k]) as num?)?.toDouble() ??
        fallback;
    String text(String k, String fallback) =>
        preferenceRules[k]?.normalize(safe[k]) as String? ?? fallback;

    final glossaryRaw = safe['translationGlossary'];
    final glossaryList = <GlossaryEntry>[];
    var rev = integer('translationGlossaryRevision', 0);
    if (glossaryRaw is Json) {
      final rawRev = glossaryRaw['revision'];
      if (rawRev is int && rawRev >= 0) rev = rawRev;
      final entries = glossaryRaw['entries'];
      if (entries is List) {
        for (final item in entries.take(4096)) {
          final parsed = GlossaryEntry.fromJson(item);
          if (parsed != null) glossaryList.add(parsed);
        }
      }
    }

    final anchorsRaw = safe['translationCaptionAnchors'];
    final anchors = <String, CaptionAnchor>{};
    if (anchorsRaw is Json) {
      for (final entry in anchorsRaw.entries.take(16)) {
        final anchor = CaptionAnchor.fromJson(entry.value);
        if (anchor != null) anchors[entry.key] = anchor;
      }
    }

    return TranslationPreferences(
      enabled: flag('translationEnabled', false),
      mode:
          TranslationMode.values.asNameMap()[text(
            'translationMode',
            'cloudByok',
          )] ??
          TranslationMode.cloudByok,
      inputSource:
          TranslationInputSource.values.asNameMap()[text(
            'translationInputSource',
            'autoPreferExisting',
          )] ??
          TranslationInputSource.autoPreferExisting,
      sourceLanguage: text('translationSourceLanguage', 'auto'),
      targetLanguage: text('translationTargetLanguage', 'zh-CN'),
      displayMode:
          TranslationDisplayMode.values.asNameMap()[text(
            'translationDisplayMode',
            'bilingual',
          )] ??
          TranslationDisplayMode.bilingual,
      appearancePreset:
          TranslationAppearancePreset.values.asNameMap()[text(
            'translationAppearancePreset',
            'standard',
          )] ??
          TranslationAppearancePreset.standard,
      targetFontSize: decimal('translationTargetFontSize', 15.0),
      sourceFontSize: decimal('translationSourceFontSize', 12.0),
      scrimOpacity: decimal('translationScrimOpacity', 0.74),
      strokeEnabled: flag('translationStrokeEnabled', true),
      targetOnTop: flag('translationTargetOnTop', true),
      preferLetterboxBottom: flag('translationPreferLetterboxBottom', true),
      subtitleOffsetMs: clampOffsetMs(
        integer('translationSubtitleOffsetMs', 0),
      ),
      speechOffsetMs: clampOffsetMs(integer('translationSpeechOffsetMs', 0)),
      translateSuperChat: flag('translationTranslateSuperChat', true),
      translateVisibleChat: flag('translationTranslateVisibleChat', false),
      preferExistingSubtitles: flag('translationPreferExistingSubtitles', true),
      silenceGateLevel:
          SilenceGateLevel.values.asNameMap()[text(
            'translationSilenceGateLevel',
            'standard',
          )] ??
          SilenceGateLevel.standard,
      sessionBudgetCents: integer('translationSessionBudgetCents', 0),
      dailyBudgetCents: integer('translationDailyBudgetCents', 0),
      contextWindowSize: integer('translationContextWindowSize', 4),
      includeRoomMetadata: flag('translationIncludeRoomMetadata', true),
      speakCommittedCaptions: flag('translationSpeakCommittedCaptions', false),
      glossaryRevision: rev,
      glossary: List.unmodifiable(glossaryList),
      captionAnchors: Map.unmodifiable(anchors),
    );
  }

  static TranslationPreferences fromLibrary(Library store) {
    final map = <String, Object?>{};
    for (final key in TranslationSyncIsolation.portableKeys) {
      final value = store.preference(key);
      if (value != null) map[key] = value;
    }
    return fromPortableJson(map);
  }

  void saveToLibrary(Library store) {
    final patch = toPortableJson();
    if (store is PreferenceBatch) {
      (store as PreferenceBatch).setPreferences(patch);
    } else {
      patch.forEach(store.setPreference);
    }
  }
}

/// Seven-category WebDAV & LAN bidirectional sync isolation classification (R7).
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

  /// 7. User-saved glossary entries with scope & lang pair (ALLOWED).
  portableGlossary,
}

/// Declarative rule entry for one translation sync isolation category.
final class TranslationIsolationRule {
  const TranslationIsolationRule({
    required this.category,
    required this.label,
    required this.webDavAllowed,
    required this.lanExchangeAllowed,
    required this.sensitiveBackupAllowed,
    required this.importAllowed,
  });

  final TranslationIsolationCategory category;
  final String label;
  final bool webDavAllowed;
  final bool lanExchangeAllowed;
  final bool sensitiveBackupAllowed;
  final bool importAllowed;

  bool get isPermanentlyBlocked =>
      !webDavAllowed &&
      !lanExchangeAllowed &&
      !sensitiveBackupAllowed &&
      !importAllowed;
}

/// Bidirectional WebDAV & LAN isolation registry for translation data.
abstract final class TranslationSyncIsolation {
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
    'translationInputSource',
    'translationSourceLanguage',
    'translationTargetLanguage',
    'translationDisplayMode',
    'translationAppearancePreset',
    'translationTargetFontSize',
    'translationSourceFontSize',
    'translationScrimOpacity',
    'translationStrokeEnabled',
    'translationTargetOnTop',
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
    'translationCaptionAnchors',
  };

  static final RegExp _blockedKeyPattern = RegExp(
    r'(?:translation.*(?:api[_-]?key|token|secret|auth|header|endpoint|url|companion|tls|fingerprint|pair|model[_-]?(?:dir|path|weight|manifest)|transcript|asr[_-]?cache|partial|intermediate[_-]?log))',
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

  static bool isBlockedKey(String key) =>
      blockedKeys.contains(key) || _blockedKeyPattern.hasMatch(key);

  static bool isBlockedValue(Object? value, [int depth = 0]) {
    if (depth > 8) return true;
    if (value is String) {
      return _secretValuePattern.hasMatch(value) ||
          _localPathOrUrlPattern.hasMatch(value);
    }
    if (value is List) {
      return value.any((item) => isBlockedValue(item, depth + 1));
    }
    if (value is Map) {
      for (final entry in value.entries) {
        final k = entry.key.toString();
        if (isBlockedKey(k) ||
            isBlockedValue(k, depth + 1) ||
            isBlockedValue(entry.value, depth + 1)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Strips all 5 blocked translation categories recursively across maps and lists
  /// before WebDAV/LAN export. Blocked categories are NEVER exported even when
  /// [includeSensitiveBackup] is true.
  static Json sanitizeForExport(
    Json input, {
    bool includeSensitiveBackup = false,
  }) {
    final _ =
        includeSensitiveBackup; // Intentionally ignored for R7 blocked classes.
    return _sanitizeMap(input, 0);
  }

  /// Drops all 5 blocked translation categories recursively across maps and lists
  /// during backup/LAN restore so remote payloads can never inject or overwrite
  /// local credentials, endpoints, paths, or caches.
  static Json sanitizeForImport(Json input) => _sanitizeMap(input, 0);

  /// Public recursive sanitizer for any nested JSON value (Map, List, primitive).
  /// Returns `null` when a value is blocked or exceeds max nesting depth.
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
      final asJson = <String, Object?>{
        for (final e in value.entries) e.key.toString(): e.value,
      };
      return _sanitizeMap(asJson, depth + 1);
    }
    return null;
  }

  /// Strongly-typed whitelist rebuild for a `translation` settings section or
  /// single top-level `{key: value}` portable translation preference (P0-5).
  /// Retains ONLY recognized [portableKeys] normalized through [preferenceRules]
  /// (rejecting Maps/Lists/URLs/paths for all scalar keys) plus schema-validated
  /// `translationGlossary` and `translationCaptionAnchors`.
  static Json sanitizeTranslationSection(Map<String, Object?> raw) {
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
      // P0-5: Scalar translation keys MUST NOT accept Map/List/URL/path payloads!
      if (value is Map || value is List) continue;
      if (isBlockedValue(value)) continue;
      final rule = preferenceRules[key];
      if (rule == null || !rule.canTransfer) continue;
      final normalized = rule.read(value);
      if (normalized == null || normalized is Map || normalized is List) {
        continue;
      }
      if (normalized is num && !normalized.isFinite) continue;
      if (isBlockedValue(normalized)) continue;
      out[key] = normalized;
    }
    return out;
  }

  static Json _sanitizeMap(Json input, int depth) {
    if (depth > 8) return const {};
    final out = <String, Object?>{};
    for (final entry in input.entries) {
      final key = entry.key;
      final value = entry.value;
      if (isBlockedKey(key) || isBlockedValue(key, depth + 1)) continue;

      if (key == 'translation' && value is Map) {
        final asJson = <String, Object?>{
          for (final e in value.entries) e.key.toString(): e.value,
        };
        out[key] = sanitizeTranslationSection(asJson);
        continue;
      }

      // P0-5: Route EVERY flat `translation*` key through the exact same typed
      // `sanitizeTranslationSection` pipeline (zero divergent scalar/map path).
      if (key.startsWith('translation')) {
        final rebuilt = sanitizeTranslationSection({key: value});
        if (rebuilt.containsKey(key)) {
          out[key] = rebuilt[key];
        }
        continue;
      }

      if (value is Map) {
        final asJson = <String, Object?>{
          for (final e in value.entries) e.key.toString(): e.value,
        };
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
        if (!_secretValuePattern.hasMatch(item) &&
            !_localPathOrUrlPattern.hasMatch(item)) {
          out.add(item);
        }
      } else if (item is List) {
        out.add(_sanitizeList(item, depth + 1));
      } else if (item is Map) {
        final asJson = <String, Object?>{
          for (final e in item.entries) e.key.toString(): e.value,
        };
        final cleaned = _sanitizeMap(asJson, depth + 1);
        if (cleaned.isNotEmpty || asJson.isEmpty) {
          out.add(cleaned);
        }
      }
    }
    return out;
  }

  static Json? _sanitizeGlossarySchema(Object? raw) {
    if (raw is! Map) return null;
    final revRaw = raw['revision'];
    final rev = revRaw is int && revRaw >= 0 ? revRaw : 0;
    final entriesRaw = raw['entries'];
    final safeEntries = <Json>[];
    if (entriesRaw is List) {
      for (final item in entriesRaw.take(4096)) {
        if (item is! Map) continue;
        final asJson = <String, Object?>{
          for (final e in item.entries) e.key.toString(): e.value,
        };
        if (isBlockedValue(asJson)) continue;
        final parsed = GlossaryEntry.fromJson(asJson);
        if (parsed != null) safeEntries.add(parsed.toJson());
      }
    }
    return {'revision': rev, 'entries': safeEntries};
  }

  static Json? _sanitizeAnchorsSchema(Object? raw) {
    if (raw is! Map) return null;
    final out = <String, Object?>{};
    for (final entry in raw.entries.take(16)) {
      final k = entry.key.toString();
      if (k.length > 64 || isBlockedKey(k) || isBlockedValue(k)) continue;
      if (entry.value is! Map) continue;
      final asJson = <String, Object?>{
        for (final e in (entry.value as Map).entries) e.key.toString(): e.value,
      };
      final parsed = CaptionAnchor.fromJson(asJson);
      if (parsed != null) out[k] = parsed.toJson();
    }
    return out;
  }

  /// Redacts API keys, bearer/DeepL tokens, auth headers, URL credentials, and
  /// pairing secrets from logs/diagnostics using `replaceAllMapped` (never literal `$1`).
  static String redactDiagnostic(String input) {
    var result = input;
    result = result.replaceAllMapped(
      _urlWithCredentialsPattern,
      (m) => '${m.group(1)}[REDACTED]:[REDACTED]@',
    );
    result = result.replaceAll(
      RegExp(r'sk-[A-Za-z0-9_-]{8,}'),
      'sk-••••[REDACTED]',
    );
    result = result.replaceAllMapped(
      RegExp(
        r'((?:Bearer|DeepL-Auth-Key)\s+)[A-Za-z0-9._~:/+-]+=*',
        caseSensitive: false,
      ),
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
