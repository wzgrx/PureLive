import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_sync_isolation.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Portable user preferences for real-time translation.
///
/// Default state is strictly OFF (`enabled = false`) for zero idle overhead.
final class TranslationPreferences {
  /// Creates portable translation preferences.
  const new({
    this.enabled = false,
    this.mode = TranslationMode.cloudByok,
    this.latencyProfile = TranslationLatencyProfile.ultraLow,
    this.showLatencyHud = true,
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
    this.chatTargetOnTop = false,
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

  /// Reconstructs portable preferences safely through [TranslationSyncIsolation.sanitizeTranslationSection].
  factory fromPortableJson(TranslationJson raw) {
    final safe = TranslationSyncIsolation.sanitizeTranslationSection(raw);
    bool flag(String k, {required bool fallback}) => safe[k] is bool ? safe[k]! as bool : fallback;
    int integer(String k, int fallback) => safe[k] is int ? safe[k]! as int : fallback;
    double decimal(String k, double fallback) => safe[k] is num ? (safe[k]! as num).toDouble() : fallback;
    String text(String k, String fallback) => safe[k] is String ? safe[k]! as String : fallback;

    final glossaryRaw = safe['translationGlossary'];
    final glossaryList = <GlossaryEntry>[];
    var rev = integer('translationGlossaryRevision', 0);
    if (glossaryRaw is TranslationJson) {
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
    if (anchorsRaw is TranslationJson) {
      for (final entry in anchorsRaw.entries.take(16)) {
        final anchor = CaptionAnchor.fromJson(entry.value);
        if (anchor != null) anchors[entry.key] = anchor;
      }
    }

    return TranslationPreferences(
      enabled: flag('translationEnabled', fallback: false),
      mode: TranslationMode.values.asNameMap()[text('translationMode', 'cloudByok')] ?? TranslationMode.cloudByok,
      latencyProfile:
          TranslationLatencyProfile.values.asNameMap()[text('translationLatencyProfile', 'ultraLow')] ??
          TranslationLatencyProfile.ultraLow,
      showLatencyHud: flag('translationShowLatencyHud', fallback: true),
      inputSource:
          TranslationInputSource.values.asNameMap()[text('translationInputSource', 'autoPreferExisting')] ??
          TranslationInputSource.autoPreferExisting,
      sourceLanguage: text('translationSourceLanguage', 'auto'),
      targetLanguage: text('translationTargetLanguage', 'zh-CN'),
      displayMode:
          TranslationDisplayMode.values.asNameMap()[text('translationDisplayMode', 'bilingual')] ??
          TranslationDisplayMode.bilingual,
      appearancePreset:
          TranslationAppearancePreset.values.asNameMap()[text('translationAppearancePreset', 'standard')] ??
          TranslationAppearancePreset.standard,
      targetFontSize: decimal('translationTargetFontSize', 15),
      sourceFontSize: decimal('translationSourceFontSize', 12),
      scrimOpacity: decimal('translationScrimOpacity', 0.74),
      strokeEnabled: flag('translationStrokeEnabled', fallback: true),
      targetOnTop: flag('translationTargetOnTop', fallback: true),
      chatTargetOnTop: flag('translationChatTargetOnTop', fallback: false),
      preferLetterboxBottom: flag('translationPreferLetterboxBottom', fallback: true),
      subtitleOffsetMs: clampOffsetMs(integer('translationSubtitleOffsetMs', 0)),
      speechOffsetMs: clampOffsetMs(integer('translationSpeechOffsetMs', 0)),
      translateSuperChat: flag('translationTranslateSuperChat', fallback: true),
      translateVisibleChat: flag('translationTranslateVisibleChat', fallback: false),
      preferExistingSubtitles: flag('translationPreferExistingSubtitles', fallback: true),
      silenceGateLevel:
          SilenceGateLevel.values.asNameMap()[text('translationSilenceGateLevel', 'standard')] ??
          SilenceGateLevel.standard,
      sessionBudgetCents: integer('translationSessionBudgetCents', 0),
      dailyBudgetCents: integer('translationDailyBudgetCents', 0),
      contextWindowSize: integer('translationContextWindowSize', 4),
      includeRoomMetadata: flag('translationIncludeRoomMetadata', fallback: true),
      speakCommittedCaptions: flag('translationSpeakCommittedCaptions', fallback: false),
      glossaryRevision: rev,
      glossary: List.unmodifiable(glossaryList),
      captionAnchors: Map.unmodifiable(anchors),
    );
  }

  /// Minimum caption timing offset in milliseconds (-3.0s).
  static const int minOffsetMs = -3000;

  /// Maximum caption timing offset in milliseconds (+3.0s).
  static const int maxOffsetMs = 3000;

  /// Fine-tuning step size in milliseconds (0.1s).
  static const int offsetStepMs = 100;

  /// Master switch. Default `false` (zero network/audio/FFmpeg/model overhead).
  final bool enabled;

  /// Selected inference placement mode.
  final TranslationMode mode;

  /// Controls batch timing, partial translation and speech endpointing.
  final TranslationLatencyProfile latencyProfile;

  /// Whether the live room should display translation timing.
  final bool showLatencyHud;

  /// Selected input source priority.
  final TranslationInputSource inputSource;

  /// Source language hint (`auto` for automatic detection).
  final String sourceLanguage;

  /// Target translation language tag.
  final String targetLanguage;

  /// Overlay display mode (`bilingual`, `targetOnly`, `sourceOnly`).
  final TranslationDisplayMode displayMode;

  /// Visual caption style preset.
  final TranslationAppearancePreset appearancePreset;

  /// Translated line font size in logical pixels.
  final double targetFontSize;

  /// Source line font size in logical pixels.
  final double sourceFontSize;

  /// Translucent caption background opacity (`0.0..1.0`).
  final double scrimOpacity;

  /// Whether caption text outline/shadow is enabled.
  final bool strokeEnabled;

  /// Whether translated text renders above original text in bilingual mode.
  final bool targetOnTop;

  /// Whether translated chat/danmaku text renders above the original line.
  final bool chatTargetOnTop;

  /// Whether overlay prefers black letterbox bottom area when available.
  final bool preferLetterboxBottom;

  /// Independent display offset for existing/VOD subtitles (`-3000..+3000ms`).
  final int subtitleOffsetMs;

  /// Independent display offset for speech-generated captions (`-3000..+3000ms`).
  final int speechOffsetMs;

  /// Preference default `true`, strictly gated by `enabled == true`.
  final bool translateSuperChat;

  /// Whether visible regular chat lines are micro-batched for translation.
  final bool translateVisibleChat;

  /// Whether auto mode prefers existing text subtitle tracks over ASR.
  final bool preferExistingSubtitles;

  /// Four-layer silence hallucination filter strictness.
  final SilenceGateLevel silenceGateLevel;

  /// Session budget cap in currency cents (`0` = no cap).
  final int sessionBudgetCents;

  /// Daily budget cap in currency cents (`0` = no cap).
  final int dailyBudgetCents;

  /// Sliding context window of recent committed sentences (`0..8`, recommended `3..5`).
  final int contextWindowSize;

  /// Whether room title, streamer name, and category are sent as translation context.
  final bool includeRoomMetadata;

  /// Whether committed captions may be spoken aloud for accessibility.
  final bool speakCommittedCaptions;

  /// Monotonic glossary revision for cache invalidation.
  final int glossaryRevision;

  /// Portable scoped glossary entries.
  final List<GlossaryEntry> glossary;

  /// Saved normalized caption overlay anchor positions by surface key.
  final Map<String, CaptionAnchor> captionAnchors;

  /// Read-only non-disableable PureLive AI offline guardrails.
  final OfflineGuardrailSpec guardrails;

  /// Curated 5-item offline model catalog.
  final List<OfflineModelManifest> offlineCatalog;

  /// Clamps a millisecond timing offset to `[-3000, +3000]`.
  static int clampOffsetMs(int ms) => ms.clamp(minOffsetMs, maxOffsetMs);

  /// Returns a copy with validated/clamped updated fields.
  TranslationPreferences copyWith({
    bool? enabled,
    TranslationMode? mode,
    TranslationLatencyProfile? latencyProfile,
    bool? showLatencyHud,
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
    bool? chatTargetOnTop,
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
    latencyProfile: latencyProfile ?? this.latencyProfile,
    showLatencyHud: showLatencyHud ?? this.showLatencyHud,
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
    chatTargetOnTop: chatTargetOnTop ?? this.chatTargetOnTop,
    preferLetterboxBottom: preferLetterboxBottom ?? this.preferLetterboxBottom,
    subtitleOffsetMs: clampOffsetMs(subtitleOffsetMs ?? this.subtitleOffsetMs),
    speechOffsetMs: clampOffsetMs(speechOffsetMs ?? this.speechOffsetMs),
    translateSuperChat: translateSuperChat ?? this.translateSuperChat,
    translateVisibleChat: translateVisibleChat ?? this.translateVisibleChat,
    preferExistingSubtitles: preferExistingSubtitles ?? this.preferExistingSubtitles,
    silenceGateLevel: silenceGateLevel ?? this.silenceGateLevel,
    sessionBudgetCents: (sessionBudgetCents ?? this.sessionBudgetCents).clamp(0, 1000000),
    dailyBudgetCents: (dailyBudgetCents ?? this.dailyBudgetCents).clamp(0, 10000000),
    contextWindowSize: (contextWindowSize ?? this.contextWindowSize).clamp(0, 8),
    includeRoomMetadata: includeRoomMetadata ?? this.includeRoomMetadata,
    speakCommittedCaptions: speakCommittedCaptions ?? this.speakCommittedCaptions,
    glossaryRevision: glossaryRevision ?? this.glossaryRevision,
    glossary: glossary ?? this.glossary,
    captionAnchors: captionAnchors ?? this.captionAnchors,
    guardrails: guardrails,
    offlineCatalog: offlineCatalog,
  );

  /// Portable-only serialization (strictly excludes keys, endpoints, tokens, models, caches).
  TranslationJson toPortableJson() => {
    'translationEnabled': enabled,
    'translationMode': mode.name,
    'translationLatencyProfile': latencyProfile.name,
    'translationShowLatencyHud': showLatencyHud,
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
    'translationChatTargetOnTop': chatTargetOnTop,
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
    'translationCaptionAnchors': {for (final e in captionAnchors.entries) e.key: e.value.toJson()},
  };
}
