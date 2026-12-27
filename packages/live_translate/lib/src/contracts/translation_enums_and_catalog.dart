import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:meta/meta.dart';

/// Top-level inference placement for real-time translation.
enum TranslationMode {
  /// User-supplied cloud API credentials (OpenAI, DeepSeek, Qwen, Gemini, DeepL).
  cloudByok,

  /// Local or LAN PureLive Translate Companion host (`llama-server`, Ollama, Companion).
  companion,

  /// On-device offline runtime (available exclusively in PureLive AI builds).
  localOffline,
}

/// Timing policy for chat batches, caption previews and ASR endpointing.
enum TranslationLatencyProfile {
  /// Zero-wait offline batching, aggressive speculative partial translation, fast 0.55s ASR endpointing.
  ultraLow,

  /// Balanced partial throttle and 0.90s ASR endpointing.
  balanced,

  /// Higher-context clause buffering and 1.35s ASR endpointing.
  accurate,
}

/// Orthogonal input source selection (decoupled from inference placement).
enum TranslationInputSource {
  /// Use embedded/VOD subtitles when available, otherwise fall back to speech.
  autoPreferExisting,

  /// Use existing embedded/VOD subtitles only; never start ASR capture.
  existingSubtitleOnly,

  /// Always capture live speech audio even if embedded subtitles exist.
  speechOnly,
}

/// Output display form for the live caption overlay.
enum TranslationDisplayMode {
  /// Display both translated and original lines.
  bilingual,

  /// Display translated text only.
  targetOnly,

  /// Display original text only.
  sourceOnly,
}

/// Visual presets for caption overlay styling.
enum TranslationAppearancePreset {
  /// Balanced translucent scrim and subtle outline.
  standard,

  /// Lighter scrim for minimal visual weight.
  clean,

  /// Cinema dark bar with softer typography.
  cinema,

  /// High-contrast scrim and crisp stroke for accessibility and TV.
  highContrast,
}

/// Four-layer silence hallucination gate sensitivity.
enum SilenceGateLevel {
  /// Balanced sensitivity for typical livestreams.
  standard,

  /// Stricter silence & confidence filtering for noisy music/BGM streams.
  strict,
}

/// Glossary resolution priority (`room > streamer > global`).
enum GlossaryScope {
  /// Applies to all rooms and streamers matching the language pair.
  global,

  /// Applies to a specific streamer key.
  streamer,

  /// Applies to a specific room key (highest precedence).
  room,
}

/// Conflict handling when batch-importing glossary entries.
enum GlossaryImportConflictPolicy {
  /// Keep the existing entry unchanged on conflict.
  keepExisting,

  /// Overwrite the existing entry with the imported one.
  overwrite,

  /// Skip conflicting imported entries.
  skip,
}

/// Build distribution flavor: Standard ships 0 ONNX; PureLive AI adds local offline.
enum TranslationBuildFlavor {
  /// Standard build with strictly zero ONNX/model binary bloat.
  standard,

  /// PureLive AI build permitting on-device offline ASR/MT models under guardrails.
  pureLiveAi,
}

/// Kind of offline model managed by PureLive AI.
enum OfflineModelKind {
  /// Neural voice activity detector.
  vad,

  /// Streaming INT8 speech recognition model.
  streamingAsr,

  /// Offline INT8 neural machine translation model.
  textTranslation,
}

/// Atomic download, verification, trial-load, and rollback lifecycle for offline models.
enum OfflineModelStatus {
  /// Model package is not installed on this device.
  notInstalled,

  /// Model package is actively downloading.
  downloading,

  /// Download is paused and resumable.
  paused,

  /// Verifying SHA-256 checksum and archive integrity.
  verifying,

  /// Waiting for disk, memory, or playback resources before trial-load.
  waitingResource,

  /// Running isolated trial load before atomic activation.
  trialLoading,

  /// Installed, verified, and ready for offline inference.
  ready,

  /// Updating to a newer manifest version while keeping previous copy for rollback.
  updating,

  /// Restoring previous known-good version after failed update/load.
  rollingBack,

  /// Installation or verification failed.
  failed,
}

/// Normalized overlay anchor relative to the measured safe caption rect `[0..1]`.
@immutable
final class CaptionAnchor {
  /// Creates a normalized caption anchor.
  const new({this.anchorX = 0.5, this.anchorY = 1.0});

  /// Horizontal normalized anchor (`0.0` left .. `1.0` right).
  final double anchorX;

  /// Vertical normalized anchor (`0.0` top .. `1.0` bottom).
  final double anchorY;

  /// Returns a finite anchor clamped to `[0.0, 1.0]`.
  CaptionAnchor clamped() => CaptionAnchor(
    anchorX: anchorX.isFinite ? anchorX.clamp(0.0, 1.0) : 0.5,
    anchorY: anchorY.isFinite ? anchorY.clamp(0.0, 1.0) : 1.0,
  );

  /// Serializes this anchor to JSON.
  TranslationJson toJson() => {'x': anchorX, 'y': anchorY};

  /// Parses an anchor from JSON, returning null if malformed.
  static CaptionAnchor? fromJson(Object? raw) {
    if (raw is! TranslationJson) return null;
    final x = raw['x'];
    final y = raw['y'];
    if (x is! num || y is! num || !x.isFinite || !y.isFinite) return null;
    return CaptionAnchor(anchorX: x.toDouble(), anchorY: y.toDouble()).clamped();
  }

  @override
  bool operator ==(Object other) => other is CaptionAnchor && other.anchorX == anchorX && other.anchorY == anchorY;

  @override
  int get hashCode => Object.hash(anchorX, anchorY);
}

/// Scoped and language-pair-bound glossary entry (`room > streamer > global`).
@immutable
final class GlossaryEntry {
  /// Creates an immutable glossary entry.
  const new({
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

  /// Unique entry identifier.
  final String id;

  /// Source term to match.
  final String sourceTerm;

  /// Preferred target term translation.
  final String targetTerm;

  /// Source language tag (`auto`, `ja`, `en`, `ko`, etc.).
  final String sourceLanguage;

  /// Target language tag (`zh-CN`, `en`, etc.).
  final String targetLanguage;

  /// Scope determining resolution priority.
  final GlossaryScope scope;

  /// Room key when [scope] is [GlossaryScope.room].
  final String roomKey;

  /// Streamer key when [scope] is [GlossaryScope.streamer].
  final String streamerKey;

  /// Whether matching preserves case sensitivity.
  final bool caseSensitive;

  /// Returns a copy with selected fields replaced.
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

  /// Serializes this glossary entry to portable JSON.
  TranslationJson toJson() => {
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

  /// Parses a glossary entry from JSON, rejecting malformed or scope-incomplete items.
  static GlossaryEntry? fromJson(Object? raw) {
    if (raw is! TranslationJson) return null;
    String readStr(String key, [int maxLen = 256]) {
      final v = raw[key];
      if (v is! String || v.length > maxLen || v.contains('\u0000')) return '';
      return v.trim();
    }

    final id = readStr('id', 96);
    final sourceTerm = readStr('sourceTerm');
    final targetTerm = readStr('targetTerm');
    final sourceLang = readStr('sourceLanguage', 32);
    final targetLang = readStr('targetLanguage', 32);
    if (sourceTerm.isEmpty || targetTerm.isEmpty || sourceLang.isEmpty || targetLang.isEmpty) {
      return null;
    }
    final scopeName = readStr('scope', 32);
    final scope = GlossaryScope.values.asNameMap()[scopeName] ?? GlossaryScope.global;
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

/// Metadata manifest for one PureLive AI offline model package.
final class OfflineModelManifest {
  /// Creates an offline model manifest entry.
  const new({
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

  /// Canonical model identifier.
  final String modelId;

  /// Human-readable display title.
  final String displayName;

  /// Model category (VAD, streaming ASR, or text MT).
  final OfflineModelKind kind;

  /// Model package semantic version.
  final String version;

  /// Minimum compatible runtime version string.
  final String runtimeVersion;

  /// Supported source language tags.
  final List<String> supportedSourceLanguages;

  /// Supported target language tags.
  final List<String> supportedTargetLanguages;

  /// Compressed download size in bytes.
  final int downloadBytes;

  /// Installed disk footprint in bytes.
  final int installedBytes;

  /// Estimated resident memory usage in bytes.
  final int estimatedMemoryBytes;

  /// Minimum device RAM required in bytes.
  final int minimumRamBytes;

  /// Reference real-time factor on baseline ARM64 hardware.
  final double? referenceRtf;

  /// Expected SHA-256 package digest.
  final String sha256;

  /// Upstream license identifier.
  final String license;

  /// Upstream project/source identifier.
  final String source;

  /// Whether [referenceRtf] reflects a local benchmark measurement.
  final bool isMeasuredLocally;

  /// Peak additional disk space required before downloading/installing.
  int requiredAdditionalDiskBytes({
    int alreadyDownloadedBytes = 0,
    int workspaceBytes = 16 * 1024 * 1024,
    int safetyMarginBytes = 64 * 1024 * 1024,
  }) {
    final remainingDownload = (downloadBytes - alreadyDownloadedBytes).clamp(0, downloadBytes);
    return remainingDownload + installedBytes + workspaceBytes + safetyMarginBytes;
  }

  /// Serializes this manifest to JSON.
  TranslationJson toJson() => {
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
///
/// Explicitly excludes heavy or non-streaming models (SenseVoice INT8, NLLB-200,
/// 1.5B–3B LLMs, ML Kit).
abstract final class OfflineModelCatalog {
  static const int _mib = 1024 * 1024;
  static const int _minRam6GiB = 6 * 1024 * _mib;

  /// Silero VAD v5 lightweight speech boundary detector.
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

  /// Ultra-fast English streaming Zipformer 20M INT8 ASR (~42 MB disk, ~60 MB RAM, ref RTF 0.06).
  static const streamingZipformerEn20m = OfflineModelManifest(
    modelId: 'streaming-zipformer-en-20m',
    displayName: 'Streaming Zipformer EN 20M（极速英文语音）',
    kind: OfflineModelKind.streamingAsr,
    version: '1.0.0',
    runtimeVersion: 'sherpa-onnx-2.0',
    supportedSourceLanguages: ['en'],
    supportedTargetLanguages: [],
    downloadBytes: 42 * _mib,
    installedBytes: 42 * _mib,
    estimatedMemoryBytes: 60 * _mib,
    minimumRamBytes: _minRam6GiB,
    referenceRtf: 0.06,
    license: 'Apache-2.0',
    source: 'csukuangfj/sherpa-onnx-streaming-zipformer-en-20M-2023-02-17',
  );

  /// Streaming Zipformer INT8 multilingual streaming ASR.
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

  /// MarianMT / Bergamot INT8 Japanese-to-Chinese offline translator.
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

  /// MarianMT / Bergamot INT8 English-to-Chinese offline translator.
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

  /// MarianMT / Bergamot INT8 Korean-to-Chinese offline translator.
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

  /// Default five-model catalog. [streamingZipformerEn20m] is an optional
  /// English-only alternative to the multilingual streaming recognizer.
  static const List<OfflineModelManifest> pureLiveAiModels = [
    sileroVad,
    streamingZipformerInt8,
    marianJaZhInt8,
    marianEnZhInt8,
    marianKoZhInt8,
  ];
}

/// Read-only, non-disableable hardware, memory, thread, RTF, and thermal guardrails.
final class OfflineGuardrailSpec {
  /// Creates the immutable guardrail specification.
  const new();

  /// Minimum device RAM required to run PureLive AI offline models (6 GiB).
  static const int minRamBytes = 6 * 1024 * 1024 * 1024;

  /// Recommended device RAM for concurrent offline ASR + MT (8 GiB).
  static const int recommendedRamBytes = 8 * 1024 * 1024 * 1024;

  /// Shared thread ceiling across offline VAD + ASR + MT.
  static const int maxSharedThreads = 2;

  /// Target AI resident memory ceiling before preview degradation (400 MiB).
  static const int targetAiMemoryBytes = 400 * 1024 * 1024;

  /// Hard AI resident memory ceiling triggering MT/ASR protection (500 MiB).
  static const int degradeAiMemoryBytes = 500 * 1024 * 1024;

  /// Sustained real-time factor threshold triggering preview protection.
  static const double maxSustainedRtf = 0.7;

  /// Sustained duration window for RTF overload detection.
  static const Duration rtfSustainWindow = Duration(seconds: 30);

  /// Guardrails are strictly read-only and cannot be disabled by users.
  bool get canDisable => false;

  /// Offline overload or failure must never silently switch to a paid cloud engine.
  bool get allowAutoSwitchToPaidCloud => false;

  /// Severe thermal throttling triggers immediate protection (0s wait).
  bool get immediateThermalProtection => true;

  /// Checks whether the current device meets PureLive AI admission criteria.
  bool isHardwareEligible({
    required int totalRamBytes,
    required bool isArm64,
    required bool hardwareVideoDecodeVerified,
  }) => totalRamBytes >= minRamBytes && isArm64 && hardwareVideoDecodeVerified;
}
