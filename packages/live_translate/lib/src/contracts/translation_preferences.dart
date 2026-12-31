import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_sync_isolation.dart';
import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:live_translate/src/engine/slang_glossary_catalog.dart';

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
    this.landscapeDisplayMode,
    this.chatDisplayMode = TranslationDisplayMode.bilingual,
    this.danmakuDisplayMode = TranslationDisplayMode.sourceOnly,
    this.targetTextColor = 0xFFFFFFFF,
    this.sourceTextColor = 0xFFE2E8F0,
    this.scrimColor = 0xFF0A0F1A,
    this.strokeColor = 0xFF000000,
    this.strokeWidth = 2.0,
    this.glowEnabled = false,
    this.glowColor = 0xFF38BDF8,
    this.glowRadius = 10.0,
    this.fontFamily = '',
    this.fontWeightIndex = 1,
    this.captionMaxLines = 3,
    this.captionHoldSeconds = 6,
    this.captionHorizontalAlign = 'center',
    this.captionCornerRadius = 10.0,
    this.appearancePreset = TranslationAppearancePreset.standard,
    this.targetFontSize = 15.0,
    this.sourceFontSize = 12.0,
    this.scrimOpacity = 0.74,
    this.strokeEnabled = true,
    this.targetOnTop = true,
    this.landscapeCaptionTargetOnTop,
    this.chatTargetOnTop = false,
    this.danmakuTargetOnTop,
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
    this.builtInSlangEnabled = true,
    this.enabledSlangPacks = SlangPackCategory.defaultEnabledIds,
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

    final slangPacksRaw = safe['translationEnabledSlangPacks'];
    final List<String> resolvedSlangPacks;
    if (slangPacksRaw is List) {
      final seen = <String>{};
      final parsed = <String>[];
      for (final item in slangPacksRaw.take(16)) {
        if (item is String && SlangPackCategory.byId(item) != null && seen.add(item)) {
          parsed.add(item);
        }
      }
      resolvedSlangPacks = List.unmodifiable(parsed);
    } else {
      resolvedSlangPacks = SlangPackCategory.defaultEnabledIds;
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
      landscapeDisplayMode: TranslationDisplayMode.values.asNameMap()[safe['translationLandscapeDisplayMode']],
      chatDisplayMode:
          TranslationDisplayMode.values.asNameMap()[safe['translationChatDisplayMode']] ??
          TranslationDisplayMode.bilingual,
      danmakuDisplayMode:
          TranslationDisplayMode.values.asNameMap()[safe['translationDanmakuDisplayMode']] ??
          TranslationDisplayMode.sourceOnly,
      targetTextColor: integer('translationTargetTextColor', 0xFFFFFFFF),
      sourceTextColor: integer('translationSourceTextColor', 0xFFE2E8F0),
      scrimColor: integer('translationScrimColor', 0xFF0A0F1A),
      strokeColor: integer('translationStrokeColor', 0xFF000000),
      strokeWidth: decimal('translationStrokeWidth', 2),
      glowEnabled: flag('translationGlowEnabled', fallback: false),
      glowColor: integer('translationGlowColor', 0xFF38BDF8),
      glowRadius: decimal('translationGlowRadius', 10),
      fontFamily: text('translationFontFamily', ''),
      fontWeightIndex: integer('translationFontWeightIndex', 1),
      captionMaxLines: integer('translationCaptionMaxLines', 3),
      captionHoldSeconds: integer('translationCaptionHoldSeconds', 6),
      captionHorizontalAlign: text('translationCaptionHorizontalAlign', 'center'),
      captionCornerRadius: decimal('translationCaptionCornerRadius', 10),
      appearancePreset:
          TranslationAppearancePreset.values.asNameMap()[text('translationAppearancePreset', 'standard')] ??
          TranslationAppearancePreset.standard,
      targetFontSize: decimal('translationTargetFontSize', 15),
      sourceFontSize: decimal('translationSourceFontSize', 12),
      scrimOpacity: decimal('translationScrimOpacity', 0.74),
      strokeEnabled: flag('translationStrokeEnabled', fallback: true),
      targetOnTop: flag('translationTargetOnTop', fallback: true),
      landscapeCaptionTargetOnTop: safe['translationLandscapeCaptionTargetOnTop'] is bool
          ? safe['translationLandscapeCaptionTargetOnTop']! as bool
          : null,
      chatTargetOnTop: flag('translationChatTargetOnTop', fallback: false),
      danmakuTargetOnTop: safe['translationDanmakuTargetOnTop'] is bool
          ? safe['translationDanmakuTargetOnTop']! as bool
          : null,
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
      builtInSlangEnabled: flag('translationBuiltInSlangEnabled', fallback: true),
      enabledSlangPacks: resolvedSlangPacks,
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

  /// Landscape override, or null to follow the regular caption mode.
  final TranslationDisplayMode? landscapeDisplayMode;

  /// Display mode for chat list items.
  final TranslationDisplayMode chatDisplayMode;

  /// Display mode for flying danmaku.
  final TranslationDisplayMode danmakuDisplayMode;

  /// Translated caption ARGB color.
  final int targetTextColor;

  /// Source caption ARGB color.
  final int sourceTextColor;

  /// Caption background ARGB color.
  final int scrimColor;

  /// Text outline ARGB color.
  final int strokeColor;

  /// Text outline width in logical pixels.
  final double strokeWidth;

  /// Whether to draw a glow behind captions.
  final bool glowEnabled;

  /// Glow ARGB color.
  final int glowColor;

  /// Glow radius in logical pixels.
  final double glowRadius;

  /// Portable family selector. The custom font file stays on this device.
  final String fontFamily;

  /// Index into w400, w600 and w700.
  final int fontWeightIndex;

  /// Maximum number of caption lines.
  final int captionMaxLines;

  /// Seconds to retain a committed caption. Zero keeps it until replaced.
  final int captionHoldSeconds;

  /// Horizontal alignment within the caption.
  final String captionHorizontalAlign;

  /// Caption background corner radius in logical pixels.
  final double captionCornerRadius;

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

  /// Whether translated text renders above original text in bilingual mode (portrait speech).
  final bool targetOnTop;

  /// Independent bilingual order for landscape speech captions (`null` inherits [targetOnTop]).
  final bool? landscapeCaptionTargetOnTop;

  /// Whether translated portrait chat/SuperChat text renders above the original line.
  final bool chatTargetOnTop;

  /// Independent bilingual order for landscape flying danmaku (`null` inherits [chatTargetOnTop]).
  final bool? danmakuTargetOnTop;

  /// Effective display mode for landscape speech captions (Zone 3).
  TranslationDisplayMode get effectiveLandscapeCaptionDisplayMode => landscapeDisplayMode ?? displayMode;

  /// Whether portrait or windowed captions request translated text.
  bool get needsPortraitCaptionTranslation => displayMode != TranslationDisplayMode.sourceOnly;

  /// Whether landscape captions request translated text after applying inheritance.
  bool get needsLandscapeCaptionTranslation =>
      effectiveLandscapeCaptionDisplayMode != TranslationDisplayMode.sourceOnly;

  /// Whether either caption layout requests translated text.
  bool get needsCaptionTranslation => needsPortraitCaptionTranslation || needsLandscapeCaptionTranslation;

  /// Uses both layouts until the host reports the viewport orientation.
  bool needsCaptionTranslationFor({bool? isLandscape}) => switch (isLandscape) {
    true => needsLandscapeCaptionTranslation,
    false => needsPortraitCaptionTranslation,
    null => needsCaptionTranslation,
  };

  /// Whether flying danmaku or an enabled chat channel requests translated text.
  bool get needsChatOrDanmakuTranslation =>
      danmakuDisplayMode != TranslationDisplayMode.sourceOnly ||
      (chatDisplayMode != TranslationDisplayMode.sourceOnly && (translateVisibleChat || translateSuperChat));

  /// Whether captions, chat, or danmaku request translation, independent of the master switch.
  bool needsAnyTextTranslation({bool? isLandscape}) =>
      needsCaptionTranslationFor(isLandscape: isLandscape) || needsChatOrDanmakuTranslation;

  /// Whether the session is enabled with only original text requested.
  bool isPureSourceTranscription({bool? isLandscape}) => enabled && !needsAnyTextTranslation(isLandscape: isLandscape);

  /// Selects original text on every surface while preserving the master switch and channel preferences.
  TranslationPreferences toPureSourceOnly() => copyWith(
    displayMode: TranslationDisplayMode.sourceOnly,
    landscapeDisplayMode: TranslationDisplayMode.sourceOnly,
    chatDisplayMode: TranslationDisplayMode.sourceOnly,
    danmakuDisplayMode: TranslationDisplayMode.sourceOnly,
  );

  /// Effective bilingual order for landscape speech captions (Zone 3).
  bool get effectiveLandscapeCaptionTargetOnTop => landscapeCaptionTargetOnTop ?? targetOnTop;

  /// Effective bilingual order for landscape flying danmaku (Zone 4).
  bool get effectiveDanmakuTargetOnTop => danmakuTargetOnTop ?? chatTargetOnTop;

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

  /// Whether built-in livestream/gaming/VTuber slang conversion packs are enabled.
  final bool builtInSlangEnabled;

  /// Active built-in slang category pack IDs ([SlangPackCategory.id]).
  final List<String> enabledSlangPacks;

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
    TranslationDisplayMode? landscapeDisplayMode,
    bool clearLandscapeDisplayMode = false,
    TranslationDisplayMode? chatDisplayMode,
    TranslationDisplayMode? danmakuDisplayMode,
    int? targetTextColor,
    int? sourceTextColor,
    int? scrimColor,
    int? strokeColor,
    double? strokeWidth,
    bool? glowEnabled,
    int? glowColor,
    double? glowRadius,
    String? fontFamily,
    int? fontWeightIndex,
    int? captionMaxLines,
    int? captionHoldSeconds,
    String? captionHorizontalAlign,
    double? captionCornerRadius,
    TranslationAppearancePreset? appearancePreset,
    double? targetFontSize,
    double? sourceFontSize,
    double? scrimOpacity,
    bool? strokeEnabled,
    bool? targetOnTop,
    bool? landscapeCaptionTargetOnTop,
    bool clearLandscapeCaptionTargetOnTop = false,
    bool? chatTargetOnTop,
    bool? danmakuTargetOnTop,
    bool clearDanmakuTargetOnTop = false,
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
    bool? builtInSlangEnabled,
    List<String>? enabledSlangPacks,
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
    landscapeDisplayMode: clearLandscapeDisplayMode ? null : landscapeDisplayMode ?? this.landscapeDisplayMode,
    chatDisplayMode: chatDisplayMode ?? this.chatDisplayMode,
    danmakuDisplayMode: danmakuDisplayMode ?? this.danmakuDisplayMode,
    targetTextColor: (targetTextColor ?? this.targetTextColor).clamp(0, 0xFFFFFFFF),
    sourceTextColor: (sourceTextColor ?? this.sourceTextColor).clamp(0, 0xFFFFFFFF),
    scrimColor: (scrimColor ?? this.scrimColor).clamp(0, 0xFFFFFFFF),
    strokeColor: (strokeColor ?? this.strokeColor).clamp(0, 0xFFFFFFFF),
    strokeWidth: (strokeWidth ?? this.strokeWidth).clamp(0.0, 6.0),
    glowEnabled: glowEnabled ?? this.glowEnabled,
    glowColor: (glowColor ?? this.glowColor).clamp(0, 0xFFFFFFFF),
    glowRadius: (glowRadius ?? this.glowRadius).clamp(0.0, 24.0),
    fontFamily: TranslationSyncIsolation.fontFamilies.contains(fontFamily ?? this.fontFamily)
        ? (fontFamily ?? this.fontFamily)
        : '',
    fontWeightIndex: (fontWeightIndex ?? this.fontWeightIndex).clamp(0, 2),
    captionMaxLines: (captionMaxLines ?? this.captionMaxLines).clamp(2, 4),
    captionHoldSeconds: (captionHoldSeconds ?? this.captionHoldSeconds).clamp(0, 15),
    captionHorizontalAlign:
        TranslationSyncIsolation.horizontalAlignments.contains(captionHorizontalAlign ?? this.captionHorizontalAlign)
        ? (captionHorizontalAlign ?? this.captionHorizontalAlign)
        : 'center',
    captionCornerRadius: (captionCornerRadius ?? this.captionCornerRadius).clamp(0.0, 20.0),
    appearancePreset: appearancePreset ?? this.appearancePreset,
    targetFontSize: (targetFontSize ?? this.targetFontSize).clamp(10.0, 48.0),
    sourceFontSize: (sourceFontSize ?? this.sourceFontSize).clamp(8.0, 36.0),
    scrimOpacity: (scrimOpacity ?? this.scrimOpacity).clamp(0.0, 1.0),
    strokeEnabled: strokeEnabled ?? this.strokeEnabled,
    targetOnTop: targetOnTop ?? this.targetOnTop,
    landscapeCaptionTargetOnTop: clearLandscapeCaptionTargetOnTop
        ? null
        : landscapeCaptionTargetOnTop ?? this.landscapeCaptionTargetOnTop,
    chatTargetOnTop: chatTargetOnTop ?? this.chatTargetOnTop,
    danmakuTargetOnTop: clearDanmakuTargetOnTop ? null : danmakuTargetOnTop ?? this.danmakuTargetOnTop,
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
    builtInSlangEnabled: builtInSlangEnabled ?? this.builtInSlangEnabled,
    enabledSlangPacks: enabledSlangPacks == null
        ? this.enabledSlangPacks
        : List.unmodifiable(enabledSlangPacks.where((id) => SlangPackCategory.byId(id) != null).toSet()),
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
    'translationLandscapeDisplayMode': landscapeDisplayMode?.name ?? 'follow',
    'translationChatDisplayMode': chatDisplayMode.name,
    'translationDanmakuDisplayMode': danmakuDisplayMode.name,
    'translationTargetTextColor': targetTextColor,
    'translationSourceTextColor': sourceTextColor,
    'translationScrimColor': scrimColor,
    'translationStrokeColor': strokeColor,
    'translationStrokeWidth': strokeWidth,
    'translationGlowEnabled': glowEnabled,
    'translationGlowColor': glowColor,
    'translationGlowRadius': glowRadius,
    'translationFontFamily': fontFamily,
    'translationFontWeightIndex': fontWeightIndex,
    'translationCaptionMaxLines': captionMaxLines,
    'translationCaptionHoldSeconds': captionHoldSeconds,
    'translationCaptionHorizontalAlign': captionHorizontalAlign,
    'translationCaptionCornerRadius': captionCornerRadius,
    'translationAppearancePreset': appearancePreset.name,
    'translationTargetFontSize': targetFontSize,
    'translationSourceFontSize': sourceFontSize,
    'translationScrimOpacity': scrimOpacity,
    'translationStrokeEnabled': strokeEnabled,
    'translationTargetOnTop': targetOnTop,
    if (landscapeCaptionTargetOnTop != null) 'translationLandscapeCaptionTargetOnTop': landscapeCaptionTargetOnTop,
    'translationChatTargetOnTop': chatTargetOnTop,
    if (danmakuTargetOnTop != null) 'translationDanmakuTargetOnTop': danmakuTargetOnTop,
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
    'translationBuiltInSlangEnabled': builtInSlangEnabled,
    'translationEnabledSlangPacks': enabledSlangPacks,
    'translationCaptionAnchors': {for (final e in captionAnchors.entries) e.key: e.value.toJson()},
  };
}
