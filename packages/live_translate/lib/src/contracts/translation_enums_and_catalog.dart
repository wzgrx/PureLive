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

/// Matching mode for a [GlossaryEntry], supporting regular terms, exact short
/// chat tokens, emojis/kaomoji/symbols, safe regular expressions, and verbatim
/// keep-original passthrough protection.
enum GlossaryMatchMode {
  /// Whole-word matching for Latin/ASCII terms; substring matching for CJK and symbols.
  word,

  /// Triggers only when the entire trimmed message equals the term (e.g. `W`, `L`, `+2`).
  exact,

  /// Substring match anywhere without word boundaries (e.g. `💀`, `o7`, `¯\_(ツ)_/¯`, `:tf:`).
  contains,

  /// Safe regular expression match (`sourceTerm` is a regex; `targetTerm` supports `$1`..`$9`).
  regex,

  /// Preserves the matched term verbatim through neural translation without translating it.
  keepOriginal,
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
    this.matchMode = GlossaryMatchMode.word,
  });

  /// Unique entry identifier.
  final String id;

  /// Source term or pattern to match.
  final String sourceTerm;

  /// Preferred target term translation (ignored/defaults to [sourceTerm] for [GlossaryMatchMode.keepOriginal]).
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

  /// Matching strategy for this entry (defaults to [GlossaryMatchMode.word]).
  final GlossaryMatchMode matchMode;

  /// Validates that [pattern] is a safe, bounded regular expression (<= 128 chars,
  /// compiles cleanly, and avoids catastrophic nested quantifiers).
  static bool isValidRegexPattern(String pattern) {
    final trimmed = pattern.trim();
    if (trimmed.isEmpty || trimmed.length > 128) return false;
    // Reject obvious catastrophic backtracking constructs like `(a+)+`, `(\w*)*`, `(.*)+`.
    if (RegExp(r'\([^()]*[+*][^()]*\)[+*{]').hasMatch(trimmed)) return false;
    try {
      RegExp(trimmed, unicode: true);
      return true;
    } on FormatException {
      return false;
    }
  }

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
    GlossaryMatchMode? matchMode,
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
    matchMode: matchMode ?? this.matchMode,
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
    if (matchMode != GlossaryMatchMode.word) 'matchMode': matchMode.name,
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
    final modeName = readStr('matchMode', 32);
    final matchMode = GlossaryMatchMode.values.asNameMap()[modeName] ?? GlossaryMatchMode.word;
    final rawTarget = readStr('targetTerm');
    final targetTerm = rawTarget.isEmpty && matchMode == GlossaryMatchMode.keepOriginal ? sourceTerm : rawTarget;
    final sourceLang = readStr('sourceLanguage', 32);
    final targetLang = readStr('targetLanguage', 32);
    if (sourceTerm.isEmpty || targetTerm.isEmpty || sourceLang.isEmpty || targetLang.isEmpty) {
      return null;
    }
    if (matchMode == GlossaryMatchMode.regex && !isValidRegexPattern(sourceTerm)) {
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
      matchMode: matchMode,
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
      other.caseSensitive == caseSensitive &&
      other.matchMode == matchMode;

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
    matchMode,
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

/// Hardware performance tier for mobile on-device offline ASR + MT curation.
enum OfflinePerformanceTier {
  /// Entry-level / 4–6 GB RAM phones: ultra-lightweight ASR + instant ML Kit MT.
  lowEnd(
    label: '低配省电',
    deviceSpec: '4–6 GB 内存手机 · 老机型/低发热优先',
    recommendedAsrIds: ['parakeet-tdt-110m-en-int8', 'sensevoice-small-int8-2025'],
    recommendedMtSummary: 'ML Kit 轻量神经翻译（~30 MB/语种）',
    measuredSpeed: '弹幕/字幕 15–30 ms 瞬译 · ASR RTF 0.015–0.05',
    measuredRam: '约 180–260 MB 内存 · 低发热省电',
    pros: ['体积极小，下载快，几乎不占运行内存与电量', '弹幕刷屏零卡顿，老款中低端手机也能稳定开字幕'],
    cons: ['长句与复杂电竞梗直译偏生硬（需配合内置黑话术语表）', '首次下载 ML Kit 语言包需连通 Google 服务'],
  ),

  /// Mainstream 8 GB RAM phones: SenseVoice/Parakeet + two-tier ML Kit preview + HY-MT 1.8B (1-thread).
  midRange(
    label: '中配均衡',
    deviceSpec: '8 GB 主流手机 · 兼顾流畅与字幕组画质',
    recommendedAsrIds: ['sensevoice-small-int8-2025', 'parakeet-tdt-110m-en-int8'],
    recommendedMtSummary: '双层引擎（ML Kit 15ms 预览/弹幕 + 混元 1.8B 单线程精译定稿）',
    measuredSpeed: '预览 15 ms · 混元精译首字 ~127–220 ms',
    measuredRam: '约 280–360 MB 内存（权重 mmap 共享映射）',
    pros: ['弹幕与草稿 0 卡顿，主播定稿自动升级字幕组级自然中文', '混元 1.8B 单线程运行省电一半，魔搭国内直连免翻墙下载'],
    cons: ['需预留约 1.3 GB 磁盘空间', '超长复合句精译需 0.6–1.8 秒（期间先显示 ML Kit 实时预览不空白）'],
  ),

  /// Flagship 12–16 GB RAM phones: Nemotron 0.6B true streaming + SenseVoice 5-lang + HY-MT 1.8B.
  flagship(
    label: '旗舰满血',
    deviceSpec: '12–16 GB 旗舰手机 · 最高精度与零漏词',
    recommendedAsrIds: ['nemotron-streaming-en-0.6b-int8', 'sensevoice-small-int8-2025'],
    recommendedMtSummary: '腾讯混元 HY-MT1.5 1.8B Q4_K_M 全速双层 + 上下文与术语干预',
    measuredSpeed: '首字实测 116–177 ms · 流式逐字输出 · 真流式 0 截断',
    measuredRam: '约 360–440 MB 内存（严格 2 线程护栏防过热）',
    pros: ['英文快语速/重口音/强游戏音效近乎零漏词，日韩中粤自动切 SenseVoice', '接近云端大模型的自然翻译，支持电竞黑话术语干预与多轮上下文连贯'],
    cons: ['模型总计占用约 1.7–1.9 GB 存储空间', '长时间连续高负载直播耗电高于轻量档'],
  );

  new({
    required this.label,
    required this.deviceSpec,
    required this.recommendedAsrIds,
    required this.recommendedMtSummary,
    required this.measuredSpeed,
    required this.measuredRam,
    required this.pros,
    required this.cons,
  });

  /// Short tier title.
  final String label;

  /// Target hardware description shown to users.
  final String deviceSpec;

  /// Ordered recommended ASR model IDs for this tier.
  final List<String> recommendedAsrIds;

  /// Summary of the recommended text translation stack.
  final String recommendedMtSummary;

  /// Empirically measured latency/speed summary.
  final String measuredSpeed;

  /// Empirically measured RAM & thermal profile.
  final String measuredRam;

  /// Clear advantages shown directly on the tier card.
  final List<String> pros;

  /// Clear limitations / trade-offs shown honestly on the tier card.
  final List<String> cons;

  /// Recommends the best mobile tier from detected total device RAM bytes.
  static OfflinePerformanceTier recommendForRamBytes(int totalRamBytes) {
    if (totalRamBytes <= 0) return OfflinePerformanceTier.midRange;
    const gib = 1024 * 1024 * 1024;
    if (totalRamBytes < 7 * gib) return OfflinePerformanceTier.lowEnd;
    if (totalRamBytes < 11 * gib) return OfflinePerformanceTier.midRange;
    return OfflinePerformanceTier.flagship;
  }
}

/// Immutable 1-tier hardware & model recommendation tailored to a specific PureLive client form factor.
final class ClientTierRecommendation {
  /// Creates a client-specific tier recommendation.
  const new({
    required this.tier,
    required this.label,
    required this.deviceSpec,
    required this.asrSummary,
    required this.mtSummary,
    required this.measuredSpeed,
    required this.measuredRam,
    required this.pros,
    required this.cons,
    this.recommendedModelIds = const [],
    this.preferCloudOrCompanion = false,
  });

  /// Canonical 3-level performance tier (`lowEnd` / `midRange` / `flagship`).
  final OfflinePerformanceTier tier;

  /// Concise tier title shown in the 3-segment switcher.
  final String label;

  /// Target hardware profile description for this client OS/form factor.
  final String deviceSpec;

  /// Recommended speech recognition model / path.
  final String asrSummary;

  /// Recommended text translation engine / model.
  final String mtSummary;

  /// Measured or hardware-calibrated latency/RTF profile.
  final String measuredSpeed;

  /// Memory & thermal footprint profile.
  final String measuredRam;

  /// Clear advantages.
  final List<String> pros;

  /// Honest trade-offs / hardware caveats.
  final List<String> cons;

  /// Curated model IDs in [OfflineModelCatalog] matching this tier.
  final List<String> recommendedModelIds;

  /// True when local large models are unsafe or unsupported on this client tier (e.g. 2–4 GB TV / iPhone).
  final bool preferCloudOrCompanion;
}

/// All eight PureLive client operating systems and form factors with dedicated hardware guidance.
enum OfflineClientFormFactor {
  /// Android smartphones (`shortestSide < 600dp`, non-TV).
  androidPhone('Android 手机', isDesktop: false, supportsAndroidNativeMt: true, supportsLocalAsr: true),

  /// Android tablets & unfolded foldables (`shortestSide >= 600dp`, non-TV).
  androidTablet('Android 平板', isDesktop: false, supportsAndroidNativeMt: true, supportsLocalAsr: true),

  /// Android TV & set-top boxes (D-Pad remote, strict 2–4 GB RAM guardrail on common boxes).
  androidTv('电视 TV', isDesktop: false, supportsAndroidNativeMt: true, supportsLocalAsr: true),

  /// iPhone (iOS smartphone with strict Jetsam ~1.5–3 GB per-app memory cap).
  iosPhone('iPhone', isDesktop: false, supportsAndroidNativeMt: false, supportsLocalAsr: true),

  /// iPad (iPadOS tablet: A-series & Apple Silicon M1–M4, 2-pane preview + letterbox captions).
  ipad('iPad 平板', isDesktop: false, supportsAndroidNativeMt: false, supportsLocalAsr: true),

  /// macOS (Apple Silicon M1–M4 unified memory Metal GPU vs Intel Mac).
  macos('macOS', isDesktop: true, supportsAndroidNativeMt: false, supportsLocalAsr: true),

  /// Windows PC (integrated GPU ultrabooks vs NVIDIA CUDA / AMD Vulkan discrete GPUs).
  windows('Windows', isDesktop: true, supportsAndroidNativeMt: false, supportsLocalAsr: true),

  /// Linux desktop / SteamOS handheld / ARM64 workstation (CUDA / Vulkan / ROCm / CPU).
  linux('Linux', isDesktop: true, supportsAndroidNativeMt: false, supportsLocalAsr: true);

  new(this.label, {required this.isDesktop, required this.supportsAndroidNativeMt, required this.supportsLocalAsr});

  /// Localized display label for UI chips and banners.
  final String label;

  /// Whether this client is a desktop OS capable of running 7B GGUF via local Ollama / llama-server.
  final bool isDesktop;

  /// Whether this client has native Android ML Kit + `libpurelive_llama.so` embedded runtime.
  final bool supportsAndroidNativeMt;

  /// Whether Sherpa-ONNX offline ASR bundles can run locally on this client.
  final bool supportsLocalAsr;

  /// Returns the 3 hardware-calibrated tiers specifically engineered for this client.
  List<ClientTierRecommendation> get tiers => switch (this) {
    OfflineClientFormFactor.androidPhone => const [
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.lowEnd,
        label: '低配省电',
        deviceSpec: '4–6 GB 内存 Android 手机 · 老机型/低发热优先',
        asrSummary: 'Parakeet 110M (130 MB 英文) 或 SenseVoice (228 MB 5语)',
        mtSummary: 'ML Kit 轻量神经翻译（~30 MB/语种，15–30 ms）',
        measuredSpeed: '弹幕/字幕 15–30 ms · ASR RTF 0.015–0.05',
        measuredRam: '约 180–260 MB 内存 · 低发热省电',
        pros: ['体积极小，下载快，几乎不占运行内存与电量', '弹幕刷屏零卡顿，老款 4–6 GB 手机也能稳定开字幕'],
        cons: ['长句与复杂电竞梗直译偏生硬（需配合内置黑话术语表）', '首次下载 ML Kit 语言包需连通 Google 服务'],
        recommendedModelIds: ['parakeet-tdt-110m-en-int8', 'sensevoice-small-int8-2025'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.midRange,
        label: '中配均衡',
        deviceSpec: '8 GB 主流 Android 手机 · 流畅与字幕组画质兼顾',
        asrSummary: 'SenseVoice 5语 (228 MB) 或 Parakeet 110M EN (130 MB)',
        mtSummary: '双层引擎（ML Kit 15ms 预览/弹幕 + 混元 1.8B 单线程精译定稿）',
        measuredSpeed: '预览 15 ms · 混元单线程首字 ~127–220 ms',
        measuredRam: '约 280–360 MB 内存（权重 mmap 共享映射）',
        pros: ['弹幕与草稿 0 卡顿，主播定稿自动升级字幕组级自然中文', '混元 1.8B 单线程运行省电一半，魔搭国内直连免翻墙下载'],
        cons: ['需预留约 1.3 GB 磁盘空间', '超长复合句精译约 0.6–1.8 秒（期间先显 ML Kit 实时预览）'],
        recommendedModelIds: ['sensevoice-small-int8-2025', 'parakeet-tdt-110m-en-int8', 'hy-mt1.5-1.8b-q4km'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.flagship,
        label: '旗舰满血',
        deviceSpec: '12–16 GB 旗舰 Android 手机 · 最高精度与零漏词',
        asrSummary: 'Nemotron 0.6B EN 真流式 (631 MB) + SenseVoice 5语 (228 MB)',
        mtSummary: '腾讯混元 HY-MT1.5 1.8B Q4_K_M 全速双层 + 上下文与术语干预',
        measuredSpeed: '首字实测 116–177 ms · 流式逐字输出 · 真流式零截断',
        measuredRam: '约 360–440 MB 内存（严格 2 线程护栏防过热）',
        pros: ['英文快语速/重口音/强游戏音效近乎零漏词，日韩中粤自动切 SenseVoice', '接近云端大模型的自然译文，支持电竞黑话与多轮语境连贯'],
        cons: ['模型总计占用约 1.7–1.9 GB 存储空间', '长时间连续高负载直播耗电高于轻量档'],
        recommendedModelIds: ['nemotron-streaming-en-0.6b-int8', 'sensevoice-small-int8-2025', 'hy-mt1.5-1.8b-q4km'],
      ),
    ],
    OfflineClientFormFactor.androidTablet => const [
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.lowEnd,
        label: '入门平板',
        deviceSpec: '4–6 GB 入门 Android 平板 · 轻量长续航',
        asrSummary: 'Parakeet 110M EN (130 MB) / SenseVoice 5语 (228 MB)',
        mtSummary: 'ML Kit 轻量神经翻译（~30 MB/语种，15–30 ms）',
        measuredSpeed: '15–30 ms 瞬译 · 横屏黑边字幕零遮挡',
        measuredRam: '约 200 MB 内存 · 几乎不掉电',
        pros: ['低配平板长时间看播不发热、不杀后台', '大屏自动启用左侧固定预览与宽屏黑边字幕'],
        cons: ['复杂语境长句翻译不如混元 1.8B 自然'],
        recommendedModelIds: ['parakeet-tdt-110m-en-int8', 'sensevoice-small-int8-2025'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.midRange,
        label: '主流平板',
        deviceSpec: '8 GB 主流平板 / 折叠屏（小米/华为/三星 Tab）',
        asrSummary: 'SenseVoice 5语 (228 MB) + Parakeet 110M EN (130 MB)',
        mtSummary: '双层引擎（ML Kit 弹幕瞬译 + 混元 1.8B Q4_K_M 精译主播）',
        measuredSpeed: '首字 ~120–190 ms · 大机身散热持久稳频',
        measuredRam: '约 300–360 MB 内存',
        pros: ['平板大机身散热面积远超手机，连续 3 小时跑混元 1.8B 不降频', '支持多画面/分屏同时预览，断网零费用'],
        cons: ['需约 1.3 GB 存储空间'],
        recommendedModelIds: ['sensevoice-small-int8-2025', 'parakeet-tdt-110m-en-int8', 'hy-mt1.5-1.8b-q4km'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.flagship,
        label: '旗舰平板',
        deviceSpec: '12–16 GB 旗舰平板 / 折叠屏（骁龙 8 系 / 天玑旗舰）',
        asrSummary: 'Nemotron 0.6B EN 真流式 (631 MB) + SenseVoice 5语 (228 MB)',
        mtSummary: '混元 HY-MT1.5 1.8B Q4_K_M 满血双层（或局域网接电脑 7B）',
        measuredSpeed: '首字 ~116 ms · 持续满频几乎零掉帧',
        measuredRam: '约 380–450 MB 内存',
        pros: ['移动端最强持续性能与散热，兼得大屏视野与字幕组级离线精度', '横屏黑边字幕 + 分屏聊天翻译互不遮挡'],
        cons: ['模型总占约 1.9 GB 磁盘空间'],
        recommendedModelIds: ['nemotron-streaming-en-0.6b-int8', 'sensevoice-small-int8-2025', 'hy-mt1.5-1.8b-q4km'],
      ),
    ],
    OfflineClientFormFactor.androidTv => const [
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.lowEnd,
        label: '普通电视(2–4G)',
        deviceSpec: '2–4 GB 内存智能电视 / 常见电视盒子（推荐首选方案）',
        asrSummary: '交给云端 API 或局域网电脑主机（本机零语音模型开销）',
        mtSummary: '云端 API（DeepSeek 极速）或 局域网主机（家里电脑/Mac 混元 7B）',
        measuredSpeed: '局域网主机 < 120 ms · 电视 CPU 占用 < 3%',
        measuredRam: '< 30 MB 内存 · 彻底杜绝电视 OOM 闪退',
        pros: ['2–4 GB 电视最稳方案：零发热、不卡 4K60 硬解、不闪退', '如果家里有电脑/Mac/NAS，电视直接免费白嫖 7B 冠军模型'],
        cons: ['纯离网无电脑时无法在 2–4 GB 电视本地跑大模型'],
        preferCloudOrCompanion: true,
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.midRange,
        label: '高配盒子(6–8G)',
        deviceSpec: '6–8 GB 内存旗舰电视盒（如 Shield Pro / 高端 ARM64 盒子）',
        asrSummary: '轻量 Parakeet 110M EN (130 MB) 或 SenseVoice 5语 (228 MB)',
        mtSummary: 'ML Kit 轻量神经翻译（~30 MB，15–30 ms）或云端 DeepSeek',
        measuredSpeed: 'ML Kit 20–40 ms · 保留充足内存给 4K 播放',
        measuredRam: '约 200–280 MB 内存（严禁同时加载 1.8B 大模型）',
        pros: ['无需家里开电脑也能在电视本机离线听写 + 瞬译', '遥控器 D-Pad 菜单一键开关与微调偏移'],
        cons: ['电视盒 CPU 算力弱于手机，不建议开启 631 MB Nemotron 或 1.8B LLM'],
        recommendedModelIds: ['parakeet-tdt-110m-en-int8', 'sensevoice-small-int8-2025'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.flagship,
        label: '客厅局域网满血',
        deviceSpec: '任意电视 / 投影仪 + 局域网 Windows/macOS/Linux 主机',
        asrSummary: '电脑端 Parakeet v3 / SenseVoice / Whisper Large v3 Turbo',
        mtSummary: '电脑端 腾讯混元 HY-MT1.5 7B（WMT25 冠军，GPU < 80 ms）',
        measuredSpeed: '客厅大屏端到端 < 300 ms · 影院级大字号双语字幕',
        measuredRam: '电视端零额外内存占用，全部算力由局域网电脑承担',
        pros: ['客厅看海外赛事/VTuber 终极形态：电视零负担 + 7B 冠军翻译画质', '支持 5% 电视安全边距防过扫描裁切'],
        cons: ['需同一 WiFi 下有一台开机运行 Ollama / llama-server 的电脑'],
        preferCloudOrCompanion: true,
      ),
    ],
    OfflineClientFormFactor.iosPhone => const [
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.lowEnd,
        label: '日常省电(推荐)',
        deviceSpec: '全系 iPhone（4–6 GB 内存，iOS Jetsam 内存限制严苛）',
        asrSummary: '优先 CC 字幕 / 云端 Whisper / 局域网 Mac 听写',
        mtSummary: '云端 API（OpenCode Go DeepSeek 1214 极速 / 自带 Key）',
        measuredSpeed: '端到端 250–600 ms · iPhone 零发热不杀后台',
        measuredRam: '< 40 MB 内存 · 100% 避开 iOS Jetsam 强杀',
        pros: ['iPhone 最稳最省电方案，长时间看播绝不触发系统内存闪退', '翻译自然度与电竞黑话理解达到云端顶级水准'],
        cons: ['需联网（纯离线模式暂不包含 Android 专有 ML Kit / JNI 库）'],
        preferCloudOrCompanion: true,
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.midRange,
        label: '混合离线听写',
        deviceSpec: '6–8 GB 内存 iPhone（iPhone 14 Pro / 15 / 16 / 17 系列）',
        asrSummary: '本机轻量 Parakeet 110M EN (130 MB) / SenseVoice 5语 (228 MB)',
        mtSummary: '云端 DeepSeek 文本翻译（极低费用，省去云端语音账单）',
        measuredSpeed: '本地听写 RTF < 0.04 + 云端文本流式首字 ~300 ms',
        measuredRam: '约 220 MB 内存（严格留在 iOS 安全水位内）',
        pros: ['本机免费听写主播语音，只把纯文本送云端翻译，省 90% 费用', '内置 Silero VAD v5 防止歌回误识别'],
        cons: ['iPhone 严禁加载 631 MB Nemotron 或 1.8B GGUF（极易触发 iOS 强杀）'],
        recommendedModelIds: ['parakeet-tdt-110m-en-int8', 'sensevoice-small-int8-2025'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.flagship,
        label: '联动 Mac/PC 7B',
        deviceSpec: 'iPhone + 同局域网 Mac / Windows / Linux 主机',
        asrSummary: '局域网主机（Parakeet v3 / SenseVoice）',
        mtSummary: '局域网主机 腾讯混元 HY-MT1.5 7B（WMT25 冠军 · 零费用）',
        measuredSpeed: '局域网内 < 150 ms · 手机不发热不掉电',
        measuredRam: 'iPhone 几乎零内存占用',
        pros: ['在家用 iPhone 躺在床上也能免费享受 Mac/PC 独显的 7B 满血翻译', '零 API 费用，隐私数据不出家庭内网'],
        cons: ['离开家庭 WiFi 后需自动切回云端 API'],
        preferCloudOrCompanion: true,
      ),
    ],
    OfflineClientFormFactor.ipad => const [
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.lowEnd,
        label: 'A 系列 iPad',
        deviceSpec: '3–6 GB 内存入门 iPad / iPad mini（A14–A17）',
        asrSummary: '云端 / 局域网听写，或轻量 Parakeet 110M EN (130 MB)',
        mtSummary: '云端 API（DeepSeek 极速）或 局域网接 Mac 7B',
        measuredSpeed: '大屏宽屏黑边字幕 · 零发热长续航',
        measuredRam: '< 180 MB 内存 · 分屏/台前调度不闪退',
        pros: ['自动启用 iPad 左侧固定实时预览双栏布局与黑边区防遮挡字幕', '兼顾多任务分屏聊天与长时间看播续航'],
        cons: ['A 系列入门 iPad 内存偏小，不建议本地装 600 MB+ 大语音包'],
        recommendedModelIds: ['parakeet-tdt-110m-en-int8'],
        preferCloudOrCompanion: true,
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.midRange,
        label: 'M 系列 iPad(8G)',
        deviceSpec: '8 GB 内存 Apple Silicon iPad Air / Pro（M1 / M2 / M3 / M4）',
        asrSummary: '本机 SenseVoice 5语 (228 MB) 或 Parakeet 110M EN (130 MB)',
        mtSummary: '云端 DeepSeek 精译 或 局域网 Mac 混元 7B',
        measuredSpeed: 'M 芯片听写极速 RTF < 0.02 · 几乎零延迟',
        measuredRam: '约 240 MB 内存（8 GB iPadOS 安全余量充足）',
        pros: ['充分发挥 M 系列芯片算力实现近零延迟免费听写', '横屏多画面 + 宽屏黑边双语字幕体验极佳'],
        cons: ['受 iPadOS 沙盒约束，7B 本地大模型仍建议放在同局域网 Mac 运行'],
        recommendedModelIds: ['sensevoice-small-int8-2025', 'parakeet-tdt-110m-en-int8'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.flagship,
        label: 'iPad Pro(16G)+Mac',
        deviceSpec: '16 GB iPad Pro 或 iPad 联动局域网 Mac 旗舰主机',
        asrSummary: '本机 Nemotron 0.6B / SenseVoice 或 局域网 Mac 主机',
        mtSummary: '局域网 Mac 混元 HY-MT1.5 7B（Metal 加速 < 50 ms）或 云端旗舰',
        measuredSpeed: '端到端 < 220 ms · 影院级大屏字幕体验',
        measuredRam: '16 GB iPad Pro 轻松驾驭高精度本地听写',
        pros: ['16 GB 高配 iPad Pro 可流畅跑高精度英文真流式听写', '配合家里 Mac 秒连 7B 冠军模型，免费零限速'],
        cons: ['iPadOS 暂不支持内置 Android JNI 版混元 1.8B，需配云端或局域网主机'],
        recommendedModelIds: ['sensevoice-small-int8-2025', 'nemotron-streaming-en-0.6b-int8'],
      ),
    ],
    OfflineClientFormFactor.macos => const [
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.lowEnd,
        label: '8G Mac / Intel',
        deviceSpec: '8 GB 统一内存 M1/M2 Mac 或 Intel MacBook',
        asrSummary: 'SenseVoice 5语 (228 MB) 或 Parakeet 110M EN (130 MB)',
        mtSummary: '本机 Ollama / llama-server 运行 混元 HY-MT1.5 1.8B Q4_K_M',
        measuredSpeed: 'Apple Silicon Metal 加速 < 45 ms · 极低内存占用',
        measuredRam: '约 1.5 GB 统一内存 · 不挤占浏览器与多开直播',
        pros: ['8 GB Mac 也能 100% 本地免费流畅跑混元 1.8B，速度比手机快 3 倍', '原生 Metal 硬件加速，风扇安静不吵'],
        cons: ['8 GB 内存跑 7B 模型易触发 swap 变慢，推荐锁定 1.8B 或云端'],
        recommendedModelIds: ['sensevoice-small-int8-2025', 'parakeet-tdt-110m-en-int8'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.midRange,
        label: '16–24G M系列(推荐)',
        deviceSpec: '16–24 GB Apple Silicon Mac（M1/M2/M3/M4 Pro/Air/Mini）',
        asrSummary: 'Parakeet TDT 0.6B v3 (25语 641 MB) + SenseVoice 5语 (228 MB)',
        mtSummary: '本机 Ollama / llama-server 运行 混元 HY-MT1.5 7B Q4_K_M (4.41 GB)',
        measuredSpeed: 'Metal GPU 首字 < 50 ms · WMT25 30 语种冠军画质',
        measuredRam: '约 5.2 GB 统一内存（16–24 GB 余量充裕）',
        pros: ['免费断网享 WMT25 冠军级 7B 翻译质量，响应快过多数云端 API', '支持欧美 25 语种 + 东亚 5 语种全能听写'],
        cons: ['需约 5 GB 磁盘空间下载 7B GGUF + 语音模型'],
        recommendedModelIds: ['parakeet-tdt-0.6b-v3-int8', 'sensevoice-small-int8-2025'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.flagship,
        label: '32G+ 家庭算力主机',
        deviceSpec: '32 GB+ Mac Studio / MacBook Pro（M Pro / Max / Ultra）',
        asrSummary: 'Parakeet TDT 0.6B v3 + Nemotron 0.6B EN + SenseVoice 5语',
        mtSummary: '混元 HY-MT1.5 7B Q8_0 无损精度（7.6 GB）+ 局域网共享给全屋设备',
        measuredSpeed: 'Metal 满速 < 35 ms · 多房间同时翻译零排队',
        measuredRam: '约 8.5 GB 统一内存 · 兼任全屋 iPhone/iPad/TV 翻译主机',
        pros: ['无损 Q8_0 精度 + 同时给家里手机/iPad/电视提供局域网 7B 算力', '一键复制局域网启动命令，全平台零额外 API 费用'],
        cons: ['需约 8 GB 磁盘空间，对外共享时建议保持同局域网安全访问'],
        recommendedModelIds: [
          'parakeet-tdt-0.6b-v3-int8',
          'nemotron-streaming-en-0.6b-int8',
          'sensevoice-small-int8-2025',
        ],
      ),
    ],
    OfflineClientFormFactor.windows => const [
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.lowEnd,
        label: '核显轻薄本(8–16G)',
        deviceSpec: '8–16 GB 内存无独显 Windows 轻薄本 / 办公本',
        asrSummary: 'SenseVoice 5语 (228 MB) 或 Parakeet 110M EN (130 MB)',
        mtSummary: '本机 llama-server / Ollama 运行 混元 1.8B Q4_K_M (CPU / Vulkan)',
        measuredSpeed: '多核 CPU / Vulkan 首字 ~70–130 ms · 办公看播两不误',
        measuredRam: '约 1.6 GB 内存 · 不抢占系统与硬解资源',
        pros: ['无独显笔记本也能免费 100% 本地跑混元 1.8B，翻译自然度远超机翻', '下载小、开机即用'],
        cons: ['纯 CPU 跑 7B 模型会较慢且风扇起飞，核显本首选 1.8B 或云端'],
        recommendedModelIds: ['sensevoice-small-int8-2025', 'parakeet-tdt-110m-en-int8'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.midRange,
        label: '主流独显(6–8G显存)',
        deviceSpec: 'NVIDIA RTX 3060/4060/4070 或 AMD 8G+ 独显（16 GB+ 内存）',
        asrSummary: 'Parakeet TDT 0.6B v3 (25语 641 MB) + SenseVoice 5语 (228 MB)',
        mtSummary: '本机 Ollama / llama-server 跑 混元 HY-MT1.5 7B Q4_K_M (`-ngl 99`)',
        measuredSpeed: 'CUDA / Vulkan GPU 首字 < 55 ms · WMT25 冠军画质',
        measuredRam: '约 5.0 GB 显存 + 1 GB 系统内存（游戏挂后台余量充足）',
        pros: ['RTX/Radeon 独显全层卸载 GPU，速度极快且几乎不占 CPU', 'WMT25 冠军级 7B 译文，免费断网且支持 33 语种与术语干预'],
        cons: ['边玩大型 3A 游戏边开直播时如显存紧张，可临时切 1.8B 仅占 1.3 GB 显存'],
        recommendedModelIds: ['parakeet-tdt-0.6b-v3-int8', 'sensevoice-small-int8-2025'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.flagship,
        label: '旗舰独显(12G+显存)',
        deviceSpec: 'RTX 4070 Ti/4080/4090/5080/5090 等 12–24 GB 显存主机',
        asrSummary: 'Parakeet TDT 0.6B v3 + Nemotron 0.6B EN + SenseVoice 5语',
        mtSummary: '混元 HY-MT1.5 7B Q8_0 无损（7.6 GB）+ 局域网共享给手机/平板/TV',
        measuredSpeed: 'CUDA 满速 < 30 ms · 多路多画面同时翻译零压力',
        measuredRam: '约 8.5 GB 显存 · 可作为家庭局域网旗舰算力中心',
        pros: ['最高无损 Q8_0 翻译精度，同时喂饱家里 Android/iPhone/iPad/TV', '一键复制 `--host 0.0.0.0` 命令，免配置局域网联动'],
        cons: ['需约 8 GB 磁盘空间；共享局域网时确保 Windows 防火墙放行端口'],
        recommendedModelIds: [
          'parakeet-tdt-0.6b-v3-int8',
          'nemotron-streaming-en-0.6b-int8',
          'sensevoice-small-int8-2025',
        ],
      ),
    ],
    OfflineClientFormFactor.linux => const [
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.lowEnd,
        label: '掌机/ARM/轻薄本',
        deviceSpec: '4–8 GB Linux 轻薄本 / Steam Deck / ARM64 迷你主机',
        asrSummary: 'Parakeet 110M EN (130 MB) / SenseVoice 5语 (228 MB)',
        mtSummary: '本机 llama-server 跑 混元 1.8B Q4_K_M (Vulkan/CPU) 或云端 API',
        measuredSpeed: 'Vulkan / 多核 CPU 首字 ~80–150 ms · 掌机续航友好',
        measuredRam: '约 1.5 GB 内存',
        pros: ['SteamOS / Ubuntu / Arch / ARM64 Linux 全兼容，零闭源依赖', '轻量化配置不拖慢桌面合成器与 MPV 硬解'],
        cons: ['8 GB 以下内存不建议本地加载 7B 模型'],
        recommendedModelIds: ['parakeet-tdt-110m-en-int8', 'sensevoice-small-int8-2025'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.midRange,
        label: '桌面独显(CUDA/ROCm)',
        deviceSpec: '16 GB+ Linux 桌面 + NVIDIA CUDA 或 AMD ROCm/Vulkan 独显',
        asrSummary: 'Parakeet TDT 0.6B v3 (25语 641 MB) + SenseVoice 5语 (228 MB)',
        mtSummary: '本机 llama-server / Ollama 跑 混元 HY-MT1.5 7B Q4_K_M (`-ngl 99`)',
        measuredSpeed: 'CUDA / ROCm / Vulkan 首字 < 50 ms · 原生高性能',
        measuredRam: '约 5.0 GB 显存 + 1 GB 系统内存',
        pros: ['Linux 原生 llama.cpp / Vulkan / CUDA 零虚拟化损耗，效率全平台最高', 'WMT25 冠军级 7B 译文，完全开源可控'],
        cons: ['需自行安装对应 CUDA / Vulkan / ROCm 驱动与 llama-server/Ollama'],
        recommendedModelIds: ['parakeet-tdt-0.6b-v3-int8', 'sensevoice-small-int8-2025'],
      ),
      ClientTierRecommendation(
        tier: OfflinePerformanceTier.flagship,
        label: 'Linux 工作站/家庭服',
        deviceSpec: '32 GB+ 内存 / 12 GB+ 显存 Linux 工作站或 HomeLab 服务器',
        asrSummary: 'Parakeet TDT 0.6B v3 + Nemotron 0.6B EN + SenseVoice 5语',
        mtSummary: '混元 HY-MT1.5 7B Q8_0 无损 + systemd 常驻共享给全屋客户端',
        measuredSpeed: 'CUDA/ROCm < 30 ms · 7×24 小时服务全屋手机/平板/TV',
        measuredRam: '约 8.5 GB 显存 · 完美充当 PureLive 局域网翻译中心',
        pros: ['一台 Linux 服务器即可为全屋 Android、iPhone、iPad、电视提供 7B 满血字幕', '支持 systemd 后台守护，开播即连零等待'],
        cons: ['需约 8 GB 存储并注意仅监听内网网段保障安全'],
        recommendedModelIds: [
          'parakeet-tdt-0.6b-v3-int8',
          'nemotron-streaming-en-0.6b-int8',
          'sensevoice-small-int8-2025',
        ],
      ),
    ],
  };

  /// Recommends the optimal tier (`lowEnd` / `midRange` / `flagship`) for this client given hardware specs.
  OfflinePerformanceTier recommendTier({required int totalRamBytes, int cpuCores = 0, bool hasDiscreteGpu = false}) {
    const gib = 1024 * 1024 * 1024;
    return switch (this) {
      OfflineClientFormFactor.androidPhone ||
      OfflineClientFormFactor.androidTablet => OfflinePerformanceTier.recommendForRamBytes(totalRamBytes),
      OfflineClientFormFactor.androidTv =>
        totalRamBytes >= 6 * gib ? OfflinePerformanceTier.midRange : OfflinePerformanceTier.lowEnd,
      OfflineClientFormFactor.iosPhone => OfflinePerformanceTier.lowEnd,
      OfflineClientFormFactor.ipad =>
        totalRamBytes >= 12 * gib
            ? OfflinePerformanceTier.flagship
            : totalRamBytes >= 7 * gib
            ? OfflinePerformanceTier.midRange
            : OfflinePerformanceTier.lowEnd,
      OfflineClientFormFactor.macos =>
        totalRamBytes >= 30 * gib
            ? OfflinePerformanceTier.flagship
            : totalRamBytes >= 14 * gib
            ? OfflinePerformanceTier.midRange
            : OfflinePerformanceTier.lowEnd,
      OfflineClientFormFactor.windows || OfflineClientFormFactor.linux =>
        (totalRamBytes >= 30 * gib && (hasDiscreteGpu || cpuCores >= 12))
            ? OfflinePerformanceTier.flagship
            : (hasDiscreteGpu || totalRamBytes >= 14 * gib)
            ? OfflinePerformanceTier.midRange
            : OfflinePerformanceTier.lowEnd,
    };
  }
}

/// Curated PureLive AI offline catalog organized by clear ASR vs MT roles and hardware tiers.
abstract final class OfflineModelCatalog {
  static const int _mib = 1024 * 1024;
  static const int _minRam4GiB = 4 * 1024 * _mib;
  static const int _minRam6GiB = 6 * 1024 * _mib;

  /// Silero VAD v5 lightweight speech boundary detector (bundled inside app assets).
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

  /// FunAudioLLM SenseVoiceSmall INT8 (2024-07-17 official multilingual): 5-in-1 ASR (zh/en/ja/ko/yue + auto-LID + ITN).
  /// Verified locally across all 5 languages (RTF 0.038@t2, 0.052@t1) + real Twitch live audio (RTF 0.024).
  static const senseVoiceSmallInt8 = OfflineModelManifest(
    modelId: 'sensevoice-small-int8-2025',
    displayName: 'SenseVoice Small（中/英/日/韩/粤 5 语合一）',
    kind: OfflineModelKind.streamingAsr,
    version: '2024.07.17',
    runtimeVersion: 'sherpa-onnx-2.0',
    supportedSourceLanguages: ['auto', 'zh', 'en', 'ja', 'ko', 'yue'],
    supportedTargetLanguages: [],
    downloadBytes: 239549735,
    installedBytes: 239549735,
    estimatedMemoryBytes: 210 * _mib,
    minimumRamBytes: _minRam4GiB,
    referenceRtf: 0.04,
    license: 'FunAudioLLM-Open',
    sha256: '7082cf5fd51f42b472e5ba363925cc343dc27399c7be1599e836d0df97bd7f61',
    source: 'csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17',
    isMeasuredLocally: true,
  );

  /// NVIDIA Parakeet TDT 0.6B v3 INT8 (Desktop 25-language European + EN SOTA ASR).
  static const parakeetTdt06bV3Int8 = OfflineModelManifest(
    modelId: 'parakeet-tdt-0.6b-v3-int8',
    displayName: 'Parakeet TDT 0.6B v3（电脑端 25 语种旗舰 · 欧美全语种最高精度）',
    kind: OfflineModelKind.streamingAsr,
    version: '3.0.0',
    runtimeVersion: 'sherpa-onnx-2.0',
    supportedSourceLanguages: ['auto', 'en', 'es', 'fr', 'de', 'it', 'pt', 'ru', 'nl', 'pl', 'sv', 'tr'],
    supportedTargetLanguages: [],
    downloadBytes: 671607391,
    installedBytes: 671607391,
    estimatedMemoryBytes: 420 * _mib,
    minimumRamBytes: 12 * 1024 * _mib,
    referenceRtf: 0.08,
    license: 'CC-BY-4.0',
    sha256: 'df1816da3e1a67f87bad6b09f987c36aaecf3e19ebe34a2e5f4fc02fed49b2c3',
    source: 'csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8',
  );

  /// NVIDIA Nemotron-Speech-Streaming EN 0.6B INT8 (O(1) cache-aware native streaming NeMo Transducer).
  static const nemotronStreamingEn06bInt8 = OfflineModelManifest(
    modelId: 'nemotron-streaming-en-0.6b-int8',
    displayName: 'Nemotron 0.6B EN（旗舰英文真流式 · 快语速/强抗噪最高准确度）',
    kind: OfflineModelKind.streamingAsr,
    version: '1.0.0',
    runtimeVersion: 'sherpa-onnx-2.0',
    supportedSourceLanguages: ['en'],
    supportedTargetLanguages: [],
    downloadBytes: 661919397,
    installedBytes: 661919397,
    estimatedMemoryBytes: 340 * _mib,
    minimumRamBytes: 8 * 1024 * _mib,
    referenceRtf: 0.19,
    license: 'NVIDIA-Open-Model',
    sha256: '2f165fca0dd40583cc304c660dfad340a8c751ffd34519ff92c562b8b04b2c79',
    source: 'csukuangfj/sherpa-onnx-nemotron-speech-streaming-en-0.6b-int8-2026-01-14',
    isMeasuredLocally: true,
  );

  /// NVIDIA Parakeet TDT 110M EN INT8 (NeMo Transducer, ~130 MB, RTF ~0.015, strong game-noise robustness).
  static const parakeetTdt110mEnInt8 = OfflineModelManifest(
    modelId: 'parakeet-tdt-110m-en-int8',
    displayName: 'Parakeet TDT 110M EN（轻量英文专精 · 极速抗噪省电）',
    kind: OfflineModelKind.streamingAsr,
    version: '1.0.0',
    runtimeVersion: 'sherpa-onnx-2.0',
    supportedSourceLanguages: ['en'],
    supportedTargetLanguages: [],
    downloadBytes: 136490421,
    installedBytes: 136490421,
    estimatedMemoryBytes: 175 * _mib,
    minimumRamBytes: _minRam4GiB,
    referenceRtf: 0.015,
    license: 'CC-BY-4.0',
    sha256: '4014a1794238f39c0c0888a651fb03e2beea52b5ee181b569e54773b7b99aebb',
    source: 'punitd/sherpa-onnx-nemo-parakeet_tdt_transducer_110m-en-36000-int8',
    isMeasuredLocally: true,
  );

  /// Streaming ASR released on 2025-08-06.
  static const streamingZipformerEnKroko = OfflineModelManifest(
    modelId: 'streaming-zipformer-en-kroko-2025-08-06',
    displayName: 'Kroko EN 2025（轻量英文流式 + 标点）',
    kind: OfflineModelKind.streamingAsr,
    version: '1.0.0',
    runtimeVersion: 'sherpa-onnx-2.0',
    supportedSourceLanguages: ['en'],
    supportedTargetLanguages: [],
    downloadBytes: 71 * _mib,
    installedBytes: 71 * _mib,
    estimatedMemoryBytes: 110 * _mib,
    minimumRamBytes: _minRam6GiB,
    referenceRtf: 0.04,
    license: 'CC-BY-SA',
    sha256: '587974984affa5459f77da9410525d74f39232ea13c5034c010e07735d30571e',
    source: 'csukuangfj/sherpa-onnx-streaming-zipformer-en-kroko-2025-08-06',
  );

  /// Streaming Mandarin INT8 transducer.
  static const streamingZipformerZh2025 = OfflineModelManifest(
    modelId: 'streaming-zipformer-zh-int8-2025',
    displayName: 'Zipformer 中文 INT8 2025',
    kind: OfflineModelKind.streamingAsr,
    version: '1.0.0',
    runtimeVersion: 'sherpa-onnx-2.0',
    supportedSourceLanguages: ['zh'],
    supportedTargetLanguages: [],
    downloadBytes: 160 * _mib,
    installedBytes: 160 * _mib,
    estimatedMemoryBytes: 185 * _mib,
    minimumRamBytes: _minRam6GiB,
    license: 'NOASSERTION',
    sha256: '02734f36967f372a49708824ac2c310e702b05eb8abc85fc24698c61f2d0a236',
    source: 'csukuangfj/sherpa-onnx-streaming-zipformer-zh-int8-2025-06-30',
  );

  /// Streaming Korean INT8 transducer.
  static const streamingZipformerKo2024 = OfflineModelManifest(
    modelId: 'streaming-zipformer-ko-2024',
    displayName: 'Zipformer 韩语 INT8 2024',
    kind: OfflineModelKind.streamingAsr,
    version: '1.0.0',
    runtimeVersion: 'sherpa-onnx-2.0',
    supportedSourceLanguages: ['ko'],
    supportedTargetLanguages: [],
    downloadBytes: 127 * _mib,
    installedBytes: 127 * _mib,
    estimatedMemoryBytes: 160 * _mib,
    minimumRamBytes: _minRam6GiB,
    license: 'NOASSERTION',
    sha256: '6afc010e467058f3bc07cbd2145b16c0263d386fc3a4ddbd2a5522e265350136',
    source: 'k2-fsa/sherpa-onnx-streaming-zipformer-korean-2024-06-16',
  );

  /// Streaming ASR released on 2025-02-10.
  static const streamingZipformerMultilingual8 = OfflineModelManifest(
    modelId: 'streaming-zipformer-multilingual-8lang',
    displayName: 'Zipformer 8 语种全能（日 / 英 / 中 / 泰 / 越 / 俄 / 印尼）',
    kind: OfflineModelKind.streamingAsr,
    version: '1.0.0',
    runtimeVersion: 'sherpa-onnx-2.0',
    supportedSourceLanguages: ['ja', 'en', 'zh', 'th', 'vi', 'ru', 'id', 'ar'],
    supportedTargetLanguages: [],
    downloadBytes: 339 * _mib,
    installedBytes: 339 * _mib,
    estimatedMemoryBytes: 280 * _mib,
    minimumRamBytes: _minRam6GiB,
    referenceRtf: 0.22,
    license: 'NOASSERTION',
    sha256: '60aeda7283b435a2208cffd48bea81361456894740edc9660d7197b0ff99e512',
    source: 'csukuangfj/sherpa-onnx-streaming-zipformer-ar_en_id_ja_ru_th_vi_zh-2025-02-10',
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
    sha256: 'ed988606362b3edd4ca62e524ffbdb2b413d885155b9e5db0a1b962d9b79de0d',
    source: 'csukuangfj/sherpa-onnx-streaming-zipformer-en-20M-2023-02-17',
  );

  /// Streaming Zipformer INT8 bilingual (Chinese + English) streaming ASR (~189 MiB disk).
  static const streamingZipformerInt8 = OfflineModelManifest(
    modelId: 'streaming-zipformer-int8',
    displayName: 'Streaming Zipformer 中英双语 INT8（中 / 英实时语音）',
    kind: OfflineModelKind.streamingAsr,
    version: '1.0.0',
    runtimeVersion: 'sherpa-onnx-2.0',
    supportedSourceLanguages: ['zh', 'en'],
    supportedTargetLanguages: [],
    downloadBytes: 189 * _mib,
    installedBytes: 189 * _mib,
    estimatedMemoryBytes: 165 * _mib,
    minimumRamBytes: _minRam6GiB,
    referenceRtf: 0.18,
    license: 'Apache-2.0',
    sha256: '95977eeae02f14614af6171e0f582955dcf59e068688380b4ab7e256a2b8100c',
    source: 'csukuangfj/sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20',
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

  /// Tencent Hunyuan HY-MT1.5 1.8B Q4_K_M flagship on-device neural translation model
  /// (100% offline via resident `libpurelive_llama.so` mmap, 33 languages, matched-only terminology & context).
  static const hyMt15_18bQ4Km = OfflineModelManifest(
    modelId: 'hy-mt1.5-1.8b-q4km',
    displayName: '腾讯混元 HY-MT1.5 1.8B（旗舰离线神经翻译 · 字幕组级画质 · 魔搭国内直连）',
    kind: OfflineModelKind.textTranslation,
    version: '1.5.0',
    runtimeVersion: 'purelive-llama-1.0',
    supportedSourceLanguages: ['auto', 'en', 'ja', 'ko', 'es', 'fr', 'de', 'ru', 'th', 'vi', 'id', 'zh'],
    supportedTargetLanguages: ['zh-CN', 'zh-TW', 'en', 'ja', 'ko'],
    downloadBytes: 1133080512,
    installedBytes: 1133080512,
    estimatedMemoryBytes: 96 * _mib,
    minimumRamBytes: 8 * 1024 * _mib,
    referenceRtf: 0.12,
    license: 'Tencent-HY-Community',
    sha256: '42e2c1f37b1b0612f3504d97a8bf9e92c0682cdf01e6c1a3ff9a4034f1abf2b4',
    source: 'Tencent-Hunyuan/HY-MT1.5-1.8B-GGUF',
    isMeasuredLocally: true,
  );

  /// Tencent Hunyuan HY-MT1.5 7B Q4_K_M desktop powerhouse (WMT25 champion; runs on desktop GPU / Apple Silicon via llama-server or Ollama).
  static const hyMt15_7bQ4Km = OfflineModelManifest(
    modelId: 'hy-mt1.5-7b-q4km',
    displayName: '腾讯混元 HY-MT1.5 7B Q4_K_M（电脑端旗舰 · WMT25 冠军 · 独显/Apple Silicon）',
    kind: OfflineModelKind.textTranslation,
    version: '1.5.0',
    runtimeVersion: 'desktop-llama-server',
    supportedSourceLanguages: ['auto', 'en', 'ja', 'ko', 'es', 'fr', 'de', 'ru', 'th', 'vi', 'id', 'zh'],
    supportedTargetLanguages: ['zh-CN', 'zh-TW', 'en', 'ja', 'ko'],
    downloadBytes: 4624649312,
    installedBytes: 4624649312,
    estimatedMemoryBytes: 4800 * _mib,
    minimumRamBytes: 16 * 1024 * _mib,
    referenceRtf: 0.05,
    license: 'Tencent-HY-Community',
    sha256: 'c5bf8bcd304f3e50c1ba184b7fdce66c17eb904f8638d723749ea9e10115a1be',
    source: 'Tencent-Hunyuan/HY-MT1.5-7B-GGUF',
  );

  /// Curated 3 best-in-class mobile ASR models (zero choice paralysis):
  /// 1. Parakeet TDT 110M EN (low/mid English specialist)
  /// 2. SenseVoice Small 5-lang (mid/high multilingual zh/en/ja/ko/yue)
  /// 3. Nemotron 0.6B EN (flagship true O(1) streaming English)
  static const List<OfflineModelManifest> curatedMobileAsrModels = [
    parakeetTdt110mEnInt8,
    senseVoiceSmallInt8,
    nemotronStreamingEn06bInt8,
  ];

  /// Curated desktop powerhouse ASR models (25-lang Parakeet v3 + SenseVoice 5-lang + Nemotron EN).
  static const List<OfflineModelManifest> curatedDesktopAsrModels = [
    parakeetTdt06bV3Int8,
    senseVoiceSmallInt8,
    nemotronStreamingEn06bInt8,
  ];

  /// Legacy Zipformer ASR packs retained solely for backward compatibility with already-installed devices.
  static const List<OfflineModelManifest> legacyCompatibilityAsrModels = [
    streamingZipformerEnKroko,
    streamingZipformerZh2025,
    streamingZipformerKo2024,
    streamingZipformerMultilingual8,
    streamingZipformerEn20m,
    streamingZipformerInt8,
  ];

  /// Verified on-device streaming ASR bundles wired to the live sherpa-onnx runtime.
  static const List<OfflineModelManifest> runnableAsrModels = [
    ...curatedMobileAsrModels,
    parakeetTdt06bV3Int8,
    ...legacyCompatibilityAsrModels,
  ];

  /// Verified on-device flagship neural text translation models wired to native mobile runtime.
  static const List<OfflineModelManifest> runnableTextModels = [hyMt15_18bQ4Km];

  /// All runnable offline model bundles manageable via `OfflineModelPackManager`.
  static const List<OfflineModelManifest> allRunnableModels = [...runnableTextModels, ...runnableAsrModels];

  /// Legacy five-model specification catalog retained for manifest schema contracts.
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

  /// Target AI resident memory ceiling before preview degradation (400 MiB baseline for 6 GiB devices).
  static const int targetAiMemoryBytes = 400 * 1024 * 1024;

  /// Hard AI resident memory ceiling triggering MT/ASR protection (500 MiB baseline for 6 GiB devices).
  static const int degradeAiMemoryBytes = 500 * 1024 * 1024;

  /// Hardware-tiered target AI resident memory ceiling scaled to total device RAM:
  /// 6–8 GiB baseline -> 400 MiB; 12–16 GiB flagship -> 900 MiB (enables concurrent Nemotron 0.6B + HY-MT1.5 1.8B).
  static int targetAiMemoryBytesForRam(int totalRamBytes) {
    const gib = 1024 * 1024 * 1024;
    if (totalRamBytes >= 11 * gib) return 900 * 1024 * 1024;
    return targetAiMemoryBytes;
  }

  /// Hardware-tiered hard AI resident memory ceiling scaled to total device RAM:
  /// 6–8 GiB baseline -> 500 MiB; 12–16 GiB flagship -> 1200 MiB.
  static int degradeAiMemoryBytesForRam(int totalRamBytes) {
    const gib = 1024 * 1024 * 1024;
    if (totalRamBytes >= 11 * gib) return 1200 * 1024 * 1024;
    return degradeAiMemoryBytes;
  }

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
