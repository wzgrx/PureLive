import 'dart:math' as math;

import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

export 'package:pure_live/shared/translate/translation_palette.dart';

/// Supported translation target languages with localized labels.
const Map<String, String> translationTargetLanguages = {
  'zh-CN': '简体中文',
  'zh-TW': '繁體中文',
  'en': 'English',
  'ja': '日本語',
  'ko': '한국어',
};

/// Supported speech and translation source languages.
const Map<String, String> translationSourceLanguages = {
  'auto': '自动识别',
  'zh-CN': '简体中文',
  'yue': '粤语 (廣東話)',
  'en': 'English',
  'ja': '日本語',
  'ko': '한국어',
  'es': 'Español',
  'fr': 'Français',
  'de': 'Deutsch',
  'ru': 'Русский',
  'it': 'Italiano',
  'pt': 'Português',
  'th': 'ไทย (泰语)',
  'vi': 'Tiếng Việt (越南语)',
  'id': 'Bahasa Indonesia (印尼语)',
  'ar': 'العربية (阿拉伯语)',
  'hi': 'हिन्दी (印地语)',
};

/// Resolves a human-readable label for [languageCode].
String translationLanguageLabel(String languageCode) =>
    translationTargetLanguages[languageCode] ?? translationSourceLanguages[languageCode] ?? languageCode;

/// Cloud provider selection stored as non-secret metadata (keys stay in [TranslationSecretStore]).
final class CloudProviderSelection {
  /// Creates a cloud provider selection.
  const new({
    this.textPreset = OpenAiProviderPreset.deepseek,
    this.useDeepL = false,
    this.textModel = 'deepseek-flash',
    this.plainTextMtMode = false,
    this.deepLModelType = 'prefer_quality_optimized',
    this.deepLGlossaryId = '',
    this.speechPreset = CloudSpeechPreset.inheritTextProvider,
    String? speechModel,
    this._realtimeWsUrl = '',
  }) : speechModel = speechModel ?? (speechPreset == CloudSpeechPreset.inheritTextProvider ? 'whisper-1' : '');

  /// Reconstructs from meta JSON safely.
  factory fromJson(Map<String, Object?> raw) {
    final presetName = raw['textPreset'] is String ? raw['textPreset']! as String : '';
    final preset =
        OpenAiProviderPreset.values.where((p) => p.name == presetName).firstOrNull ?? OpenAiProviderPreset.deepseek;
    final useDeepL = raw['useDeepL'] == true;
    final textModel = raw['textModel'] is String && (raw['textModel']! as String).trim().isNotEmpty
        ? (raw['textModel']! as String).trim()
        : (useDeepL ? 'deepl-api' : preset.defaultModel);
    final speechPreset =
        CloudSpeechPreset.values.where((p) => p.name == raw['speechPreset']).firstOrNull ??
        CloudSpeechPreset.inheritTextProvider;
    final speechModel = raw['speechModel'] is String ? (raw['speechModel']! as String).trim() : null;
    final wsUrl = raw['realtimeWsUrl'] is String ? (raw['realtimeWsUrl']! as String).trim() : '';
    return CloudProviderSelection(
      textPreset: preset,
      useDeepL: useDeepL,
      textModel: !useDeepL && preset == OpenAiProviderPreset.deepseek && textModel == 'deepseek-chat'
          ? preset.defaultModel
          : textModel,
      plainTextMtMode: raw['plainTextMtMode'] == true,
      deepLModelType: raw['deepLModelType'] is String ? raw['deepLModelType']! as String : 'prefer_quality_optimized',
      deepLGlossaryId: raw['deepLGlossaryId'] is String ? raw['deepLGlossaryId']! as String : '',
      speechPreset: speechPreset,
      speechModel: speechModel,
      realtimeWsUrl: wsUrl,
    );
  }

  /// Active OpenAI-compatible preset (DeepSeek / Qwen / OpenAI / Gemini / llama-server / Ollama).
  final OpenAiProviderPreset textPreset;

  /// Whether DeepL is selected as the cloud text translator.
  final bool useDeepL;

  /// Model name for text translation.
  final String textModel;

  /// Forces plain-text translation even when the model name is unrecognized.
  final bool plainTextMtMode;

  /// DeepL translation model preference.
  final String deepLModelType;

  /// Optional DeepL glossary identifier.
  final String deepLGlossaryId;

  /// Speech service, inherited from the text provider for legacy configurations.
  final CloudSpeechPreset speechPreset;

  /// Model name for speech recognition (`whisper-1`, `gpt-4o-mini-transcribe`, etc.).
  final String speechModel;

  final String _realtimeWsUrl;

  /// Optional WebSocket URI for streaming speech recognition.
  String get realtimeWsUrl {
    if (speechPreset.defaultRealtimeWsUrl.isNotEmpty) {
      return _realtimeWsUrl.isNotEmpty ? _realtimeWsUrl : speechPreset.defaultRealtimeWsUrl;
    }
    return speechPreset.wireProtocol == SpeechWireProtocol.multipartTranscriptions ? _realtimeWsUrl : '';
  }

  /// Provider key used in [TranslationSecretStore].
  String get textProviderKey => useDeepL ? 'deepl' : textPreset.name;

  /// Whether the selected model is recognized as a dedicated translation model.
  bool get isAutoDedicatedMtModel => isDedicatedMtModelName(textModel, preset: textPreset);

  /// Whether the selected provider uses manual or automatic plain-text translation.
  bool get effectivePlainTextMtMode => !useDeepL && (plainTextMtMode || isAutoDedicatedMtModel);

  /// Checks a model name using the translator's provider profile.
  static bool isDedicatedMtModelName(String model, {OpenAiProviderPreset preset = OpenAiProviderPreset.openai}) {
    return resolveCloudModelProfile(
      providerId: preset.id,
      host: '',
      model: model,
      disableThinking: true,
      isLocalLlamaServer: preset == OpenAiProviderPreset.llamaServer,
      isLocalOllama: preset == OpenAiProviderPreset.ollama,
    ).isDedicatedMt;
  }

  /// Whether speech has its own credentials and endpoint.
  bool get hasDecoupledSpeechProvider => speechPreset != CloudSpeechPreset.inheritTextProvider;

  /// Logical key for the selected speech service.
  String get speechProviderKey => hasDecoupledSpeechProvider ? 'speech:${speechPreset.id}' : textProviderKey;

  /// Model override or the selected service's default.
  String get effectiveSpeechModel => speechModel.trim().isNotEmpty ? speechModel.trim() : speechPreset.defaultModel;

  /// Human-readable speech service and model.
  String get speechSummary => hasDecoupledSpeechProvider
      ? '${speechPreset.displayName} ($effectiveSpeechModel)'
      : '跟随文本服务商 ($effectiveSpeechModel)';

  /// Human-readable cloud summary.
  String get summary => useDeepL ? 'DeepL ($textModel)' : '${textPreset.displayName} ($textModel)';

  /// Returns a copy with updated fields.
  CloudProviderSelection copyWith({
    OpenAiProviderPreset? textPreset,
    bool? useDeepL,
    String? textModel,
    bool? plainTextMtMode,
    String? deepLModelType,
    String? deepLGlossaryId,
    CloudSpeechPreset? speechPreset,
    String? speechModel,
    String? realtimeWsUrl,
    bool clearRealtimeWsUrl = false,
  }) {
    final nextTextPreset = textPreset ?? this.textPreset;
    final nextUseDeepL = useDeepL ?? this.useDeepL;
    final textChanged = nextTextPreset != this.textPreset || nextUseDeepL != this.useDeepL;
    final nextSpeechPreset = speechPreset ?? this.speechPreset;
    final speechPresetChanged = nextSpeechPreset != this.speechPreset;
    final speechIdentityChanged =
        speechPresetChanged || (nextSpeechPreset == CloudSpeechPreset.inheritTextProvider && textChanged);
    return CloudProviderSelection(
      textPreset: nextTextPreset,
      useDeepL: nextUseDeepL,
      textModel:
          textModel ?? (textChanged ? (nextUseDeepL ? 'deepl-api' : nextTextPreset.defaultModel) : this.textModel),
      plainTextMtMode: plainTextMtMode ?? this.plainTextMtMode,
      deepLModelType: deepLModelType ?? this.deepLModelType,
      deepLGlossaryId: deepLGlossaryId ?? this.deepLGlossaryId,
      speechPreset: nextSpeechPreset,
      speechModel: speechModel ?? (speechPresetChanged ? null : this.speechModel),
      realtimeWsUrl: clearRealtimeWsUrl ? '' : realtimeWsUrl ?? (speechIdentityChanged ? '' : _realtimeWsUrl),
    );
  }

  /// Serializes non-secret provider selection.
  Map<String, Object?> toJson() => {
    'textPreset': textPreset.name,
    'useDeepL': useDeepL,
    'textModel': textModel,
    if (plainTextMtMode) 'plainTextMtMode': true,
    'deepLModelType': deepLModelType,
    'deepLGlossaryId': deepLGlossaryId,
    'speechPreset': speechPreset.name,
    'speechModel': speechModel,
    if (_realtimeWsUrl.isNotEmpty) 'realtimeWsUrl': _realtimeWsUrl,
  };
}

/// Measured player-local coordinate geometry used to place captions without
/// colliding with controls, Douyin streamer bar, lock button, or TV overscan.
final class CaptionLayoutGeometry {
  /// Creates a layout geometry snapshot.
  const new({
    required this.viewport,
    required this.videoContent,
    this.letterboxBottom,
    this.systemInsets = EdgeInsets.zero,
    this.topControls,
    this.bottomControls,
    this.streamerBar,
    this.lockButton,
    this.progressBar,
    this.modalPanel,
    this.keyboard,
  });

  /// Minimum safe bottom clearance in Douyin vertical fullscreen (`>= 152 px`).
  static const double douyinVerticalMinBottomInset = 152;

  /// Player viewport rect.
  final Rect viewport;

  /// Video content rect inside [viewport].
  final Rect videoContent;

  /// System safe-area insets.
  final EdgeInsets systemInsets;

  /// Optional bottom letterbox region.
  final Rect? letterboxBottom;

  /// Optional top controls obstruction rect.
  final Rect? topControls;

  /// Optional bottom controls obstruction rect.
  final Rect? bottomControls;

  /// Optional portrait/Douyin bottom streamer bar rect.
  final Rect? streamerBar;

  /// Optional lock button obstruction rect.
  final Rect? lockButton;

  /// Optional VOD/rewind progress bar rect.
  final Rect? progressBar;

  /// Optional modal side panel rect.
  final Rect? modalPanel;

  /// Optional soft keyboard obstruction rect.
  final Rect? keyboard;

  /// Computes the hard safe rectangle in player-local coordinates.
  ///
  /// When [isDouyinVertical] is `true`, strictly enforces
  /// `bottomInset >= max(152.0, measuredBottomObstruction + 8.0)`.
  Rect computeSafeRect({
    bool isDouyinVertical = false,
    bool isTelevision = false,
    bool controlsVisible = true,
    bool preferLetterboxBottom = false,
  }) {
    var left = viewport.left + systemInsets.left + (isTelevision ? 64.0 : 12.0);
    var right = viewport.right - systemInsets.right - (isTelevision ? 64.0 : 12.0);
    var top = viewport.top + systemInsets.top + (isTelevision ? 36.0 : 10.0);
    var bottomInset = systemInsets.bottom + (isTelevision ? (controlsVisible ? 164.0 : 36.0) : 10.0);

    if (topControls != null) top = math.max(top, topControls!.bottom + 8.0);

    var measuredBottomObstruction = 0.0;
    for (final obstacle in [bottomControls, streamerBar, progressBar, keyboard]) {
      if (obstacle == null) continue;
      final heightFromBottom = (viewport.bottom - obstacle.top).clamp(0.0, viewport.height);
      measuredBottomObstruction = math.max(measuredBottomObstruction, heightFromBottom);
    }
    if (measuredBottomObstruction > 0) bottomInset = math.max(bottomInset, measuredBottomObstruction + 8.0);
    if (isDouyinVertical) {
      bottomInset = math.max(bottomInset, math.max(douyinVerticalMinBottomInset, measuredBottomObstruction + 8.0));
    }

    if (lockButton != null) {
      if (lockButton!.center.dx >= viewport.center.dx) {
        right = math.min(right, lockButton!.left - 8.0);
      } else {
        left = math.max(left, lockButton!.right + 8.0);
      }
    }
    if (modalPanel != null) {
      if (modalPanel!.left > viewport.center.dx) {
        right = math.min(right, modalPanel!.left - 8.0);
      } else if (modalPanel!.right < viewport.center.dx) {
        left = math.max(left, modalPanel!.right + 8.0);
      }
    }

    final bottom = viewport.bottom - bottomInset;
    if (preferLetterboxBottom &&
        !isDouyinVertical &&
        letterboxBottom != null &&
        letterboxBottom!.height >= 56.0 &&
        !controlsVisible) {
      final lbTop = math.max(top, letterboxBottom!.top + 4.0);
      final lbBottom = math.min(viewport.bottom - systemInsets.bottom - 6.0, letterboxBottom!.bottom - 4.0);
      if (lbBottom - lbTop >= 48.0) return Rect.fromLTRB(left, lbTop, math.max(left + 40, right), lbBottom);
    }

    if (right <= left + 40) {
      left = viewport.left + 8.0;
      right = viewport.right - 8.0;
    }
    if (right <= left + 16.0 || bottom <= top + 20.0) return Rect.zero;
    return Rect.fromLTRB(left, top, right, bottom);
  }
}

/// Visual appearance parameters derived from [TranslationPreferences].
final class CaptionAppearanceConfig {
  /// Creates an appearance configuration.
  const new({
    this.displayMode = TranslationDisplayMode.bilingual,
    this.targetFontSize = 15,
    this.sourceFontSize = 12,
    this.scrimOpacity = 0.74,
    this.strokeEnabled = true,
    this.targetFirst = true,
    this.highContrast = false,
    this.targetTextColor,
    this.sourceTextColor,
    this.scrimColor,
    this.strokeColor = CaptionOverlayColors.strokeDefault,
    this.strokeWidth = 2.0,
    this.glowEnabled = false,
    this.glowColor = CaptionOverlayColors.glowDefault,
    this.glowRadius = 10.0,
    this.fontFamily,
    this.fontWeight = FontWeight.w600,
    this.maxLines = 3,
    this.horizontalAlign = TextAlign.center,
    this.cornerRadius = 10.0,
  });

  /// Constructs an appearance config directly from [TranslationPreferences].
  factory fromPreferences(TranslationPreferences prefs, {bool isLandscape = false, bool hasCustomFont = false}) {
    final effectiveDisplay = isLandscape ? prefs.effectiveLandscapeCaptionDisplayMode : prefs.displayMode;
    final effectiveTargetFirst = isLandscape ? prefs.effectiveLandscapeCaptionTargetOnTop : prefs.targetOnTop;
    final resolvedFamily = switch (prefs.fontFamily) {
      'sans' => 'sans-serif',
      'serif' => 'serif',
      'mono' => 'monospace',
      'rounded' => 'sans-serif-medium',
      'custom' => hasCustomFont ? 'PureLiveCustomSubtitle' : null,
      _ => null,
    };
    final resolvedWeight = switch (prefs.fontWeightIndex) {
      0 => FontWeight.w400,
      2 => FontWeight.values[6],
      _ => FontWeight.w600,
    };
    final resolvedAlign = switch (prefs.captionHorizontalAlign) {
      'left' => TextAlign.left,
      'right' => TextAlign.right,
      _ => TextAlign.center,
    };
    return CaptionAppearanceConfig(
      displayMode: effectiveDisplay,
      targetFontSize: prefs.targetFontSize,
      sourceFontSize: prefs.sourceFontSize,
      scrimOpacity: prefs.scrimOpacity,
      strokeEnabled: prefs.strokeEnabled,
      targetFirst: effectiveTargetFirst,
      highContrast: prefs.appearancePreset == TranslationAppearancePreset.highContrast,
      targetTextColor: Color(prefs.targetTextColor),
      sourceTextColor: Color(prefs.sourceTextColor),
      scrimColor: Color(prefs.scrimColor),
      strokeColor: Color(prefs.strokeColor),
      strokeWidth: prefs.strokeWidth,
      glowEnabled: prefs.glowEnabled,
      glowColor: Color(prefs.glowColor),
      glowRadius: prefs.glowRadius,
      fontFamily: resolvedFamily,
      fontWeight: resolvedWeight,
      maxLines: prefs.captionMaxLines,
      horizontalAlign: resolvedAlign,
      cornerRadius: prefs.captionCornerRadius,
    );
  }

  /// Active bilingual / targetOnly / sourceOnly mode (after landscape override).
  final TranslationDisplayMode displayMode;

  /// Translated line font size in sp.
  final double targetFontSize;

  /// Original line font size in sp.
  final double sourceFontSize;

  /// Backdrop opacity `[0.0 .. 1.0]`.
  final double scrimOpacity;

  /// Whether text stroke/outline is drawn.
  final bool strokeEnabled;

  /// Whether translated text renders above original text.
  final bool targetFirst;

  /// Whether high-contrast scrim styling is enabled.
  final bool highContrast;

  /// Custom translated text color (falls back to palette when null).
  final Color? targetTextColor;

  /// Custom original text color (falls back to palette when null).
  final Color? sourceTextColor;

  /// Custom scrim background base color (falls back to palette when null).
  final Color? scrimColor;

  /// Text outline stroke color.
  final Color strokeColor;

  /// Text outline stroke width in logical pixels.
  final double strokeWidth;

  /// Whether neon/soft bloom glow is enabled behind text.
  final bool glowEnabled;

  /// Glow bloom color.
  final Color glowColor;

  /// Glow blur radius in logical pixels.
  final double glowRadius;

  /// Resolved font family (`null` for system default).
  final String? fontFamily;

  /// Primary text weight (`w400 / w600 / w700`).
  final FontWeight fontWeight;

  /// Maximum display lines for the primary caption line (`2..4`).
  final int maxLines;

  /// Horizontal text alignment inside the caption card.
  final TextAlign horizontalAlign;

  /// Caption backdrop corner radius (`0..20`).
  final double cornerRadius;
}

/// View model representing a single utterance; `draft` strictly never exposes target text.
final class CaptionLineModel {
  /// Creates a caption line view model.
  const new({
    required this.utteranceId,
    required this.phase,
    required this.sourceText,
    this.stablePrefixLength,
    this.targetText,
    this.translationFailed = false,
  });

  /// Creates a view model from a domain [LiveCaptionEntry].
  factory fromEntry(LiveCaptionEntry entry) => CaptionLineModel(
    utteranceId: entry.identity.utteranceId,
    phase: entry.phase,
    sourceText: entry.sourceText,
    stablePrefixLength: entry.stableSourcePrefix.isEmpty ? null : entry.stableSourcePrefix.length,
    targetText: entry.translatedText,
    translationFailed: entry.translationStatus == CaptionTranslationStatus.failed,
  );

  /// Stable utterance identity preventing cross-sentence mismatch.
  final String utteranceId;

  /// Progressive lifecycle phase (`draft / stabilized / committed`).
  final CaptionPhase phase;

  /// Source-language text.
  final String sourceText;

  /// Optional length of the stabilized prefix in [sourceText].
  final int? stablePrefixLength;

  /// Target-language text when ready or previewed.
  final String? targetText;

  /// Whether final translation failed (promotes source text to primary styling).
  final bool translationFailed;

  /// Effective target text; strictly `null` in [CaptionPhase.draft] or on failure.
  String? get effectiveTarget {
    if (phase == CaptionPhase.draft || translationFailed) return null;
    final trimmed = targetText?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

/// Classification for non-dismissible guardrail and arbitration banners.
enum GuardBannerKind {
  /// Offline thermal throttling or sustained RTF overload.
  thermalOrRtf,

  /// Offline memory exceeded 500 MB degrade cap.
  memoryDegraded,

  /// Live recording preempted translation resources.
  recordingPreempted,

  /// Cloud budget ceiling reached.
  budgetExhausted,

  /// Playback mode does not expose a synchronized audio source.
  playbackUnsupported,
}

/// Banner model surfaced in controls and settings when guardrails activate.
final class GuardBannerModel {
  /// Creates a guardrail banner model.
  const new({required this.kind, required this.title, required this.message, required this.actionLabel});

  /// Banner category.
  final GuardBannerKind kind;

  /// Short bold heading.
  final String title;

  /// Concise explanation.
  final String message;

  /// Optional action label.
  final String actionLabel;
}
