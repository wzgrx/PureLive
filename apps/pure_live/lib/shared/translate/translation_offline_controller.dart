import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';
import 'package:path/path.dart' as p;
import 'package:pure_live/platform/apple_translation.dart';
import 'package:pure_live/platform/offline_sherpa_speech.dart';
import 'package:pure_live/platform/offline_translate.dart';

/// Stateful coordinator for on-device offline neural language packs (Android ML Kit)
/// and verified runnable open-source streaming ASR model bundles on disk.
final class TranslationOfflineController {
  /// Creates an offline model coordinator rooted at [modelRootDir].
  new({
    required Directory modelRootDir,
    required this.onChanged,
    this.bridge = const OfflineTranslateBridge(),
    String Function(Uri uri)? proxyResolver,
  }) : packManager = OfflineModelPackManager(modelRootDir, proxyResolver: proxyResolver);

  /// Android ML Kit native bridge.
  final OfflineTranslateBridge bridge;

  /// Pure-Dart HTTP open-source model pack manager.
  final OfflineModelPackManager packManager;

  /// Notifies the owning translation host to trigger UI rebuilds.
  final void Function() onChanged;

  bool _nativeSupported = false;
  Set<String> _installedLangs = const {};
  final Set<String> _downloadingLangs = {};
  Map<String, OfflinePackStatus> _packStatuses = const {};
  int _packDiskBytes = 0;
  int _retiredLegacyBytes = 0;
  String? _statusMessage;
  bool _statusIsError = false;
  String? _lastListError;
  String? _sileroVadPath;
  OfflineDeviceTelemetry? _deviceTelemetry;
  int _desktopTotalRamBytes = 0;
  String _desktopGpuHint = '';
  bool _desktopHasDiscreteGpu = false;
  bool _desktopProbed = false;
  String _preferredAsrModelId = '';
  String _preferredHyMtModelId = '';
  bool _hyMtEnabled = true;

  /// User-pinned offline ASR model ID (`''` = automatic smart selection).
  String get preferredAsrModelId => _preferredAsrModelId;

  /// User-pinned HY-MT model ID, or an empty string for automatic selection.
  String get preferredHyMtModelId => _preferredHyMtModelId;

  /// Whether embedded HY-MT translation is enabled.
  bool get hyMtEnabled => _hyMtEnabled;

  static String _activeModelId(String id) =>
      OfflineModelPackManager.retiredLegacyModelIds.contains(id.trim()) ? '' : id.trim();

  /// Hydrates device-local model preference overrides at startup without extra notifications.
  void hydrateLocalOverrides({
    String preferredAsrModelId = '',
    String preferredHyMtModelId = '',
    bool hyMtEnabled = true,
  }) {
    _preferredAsrModelId = _activeModelId(preferredAsrModelId);
    _preferredHyMtModelId = _activeModelId(preferredHyMtModelId);
    _hyMtEnabled = hyMtEnabled;
  }

  /// Sets or clears (`''`) the manually preferred offline ASR model ID.
  void setPreferredAsrModelId(String modelId) {
    final clean = _activeModelId(modelId);
    if (_preferredAsrModelId == clean) return;
    _preferredAsrModelId = clean;
    onChanged();
  }

  /// Pins an embedded model or restores automatic selection with an empty ID.
  void setPreferredHyMtModelId(String modelId) {
    final clean = _activeModelId(modelId);
    if (_preferredHyMtModelId == clean) return;
    _preferredHyMtModelId = clean;
    onChanged();
  }

  /// Enables or disables HY-MT without deleting installed models.
  void setHyMtEnabled({required bool enabled}) {
    if (_hyMtEnabled == enabled) return;
    _hyMtEnabled = enabled;
    onChanged();
  }

  /// Latest probed Android hardware telemetry (RAM, ABI, thermal), if available.
  OfflineDeviceTelemetry? get deviceTelemetry => _deviceTelemetry;

  /// Whether the app is currently running on a desktop OS (Windows, macOS, Linux).
  bool get isDesktopPlatform =>
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  /// Detected total system RAM in bytes across Android and Desktop platforms (0 if unavailable).
  int get detectedTotalRamBytes {
    final androidRam = _deviceTelemetry?.totalRamBytes ?? 0;
    if (androidRam > 0) return androidRam;
    return _desktopTotalRamBytes;
  }

  /// Logical CPU core count on this device.
  int get detectedCpuCores => Platform.numberOfProcessors;

  /// Detected desktop GPU / accelerator hint (e.g. `Apple Silicon Metal`, `NVIDIA CUDA`, `Vulkan / ROCm`).
  String get detectedGpuHint => _desktopGpuHint;

  /// Whether a discrete GPU or high-bandwidth Apple Silicon Metal accelerator was detected.
  bool get hasDiscreteGpu => _desktopHasDiscreteGpu;

  /// Resolves the exact PureLive client form factor across all 8 supported platforms.
  OfflineClientFormFactor detectClientFormFactor({required bool isTelevision, required double shortestSideLogicalPx}) =>
      switch (defaultTargetPlatform) {
        TargetPlatform.android =>
          isTelevision
              ? OfflineClientFormFactor.androidTv
              : shortestSideLogicalPx >= 600
              ? OfflineClientFormFactor.androidTablet
              : OfflineClientFormFactor.androidPhone,
        TargetPlatform.iOS =>
          shortestSideLogicalPx >= 600 ? OfflineClientFormFactor.ipad : OfflineClientFormFactor.iosPhone,
        TargetPlatform.macOS => OfflineClientFormFactor.macos,
        TargetPlatform.windows => OfflineClientFormFactor.windows,
        TargetPlatform.linux => OfflineClientFormFactor.linux,
        TargetPlatform.fuchsia => OfflineClientFormFactor.linux,
      };

  /// Auto-recommended mobile hardware tier derived from detected total RAM.
  OfflinePerformanceTier get recommendedMobileTier =>
      OfflinePerformanceTier.recommendForRamBytes(detectedTotalRamBytes);

  /// Auto-recommended tier for a specific [client] using detected RAM, CPU cores, and GPU.
  OfflinePerformanceTier recommendedTierFor(OfflineClientFormFactor client) => client.recommendTier(
    totalRamBytes: detectedTotalRamBytes,
    cpuCores: detectedCpuCores,
    hasDiscreteGpu: _desktopHasDiscreteGpu,
  );

  /// Whether this desktop machine meets flagship 7B workstation criteria (`>= 14 GiB` RAM & `>= 8` cores).
  bool get isDesktopWorkstation =>
      isDesktopPlatform &&
      (_desktopHasDiscreteGpu || (detectedTotalRamBytes >= 14 * 1024 * 1024 * 1024 && detectedCpuCores >= 8));

  static ({int ramBytes, String gpuHint, bool hasDiscreteGpu}) _probeDesktopHardwareSync() {
    var ramBytes = 0;
    var gpuHint = '';
    var hasDiscrete = false;
    try {
      if (Platform.isLinux) {
        final f = File('/proc/meminfo');
        if (f.existsSync()) {
          for (final line in f.readAsLinesSync()) {
            if (line.startsWith('MemTotal:')) {
              final kb = int.tryParse(line.replaceAll(RegExp('[^0-9]'), ''));
              if (kb != null && kb > 0) ramBytes = kb * 1024;
            }
          }
        }
        if (File('/dev/nvidia0').existsSync()) {
          gpuHint = 'NVIDIA CUDA';
          hasDiscrete = true;
        } else if (File('/dev/kfd').existsSync()) {
          gpuHint = 'AMD ROCm / Vulkan';
          hasDiscrete = true;
        } else if (File('/dev/dri/renderD128').existsSync()) {
          gpuHint = 'Vulkan GPU';
        } else {
          gpuHint = 'CPU';
        }
      } else if (Platform.isMacOS) {
        final mem = Process.runSync('sysctl', const ['-n', 'hw.memsize']);
        final bytes = int.tryParse('${mem.stdout}'.trim());
        if (bytes != null && bytes > 0) ramBytes = bytes;
        final arch = Process.runSync('uname', const ['-m']);
        final isArm = '${arch.stdout}'.trim() == 'arm64';
        gpuHint = isArm ? 'Apple Silicon Metal' : 'Intel Mac';
        hasDiscrete = isArm && ramBytes >= 14 * 1024 * 1024 * 1024;
      } else if (Platform.isWindows) {
        final mem = Process.runSync('powershell', const [
          '-NoProfile',
          '-Command',
          '(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory',
        ]);
        final bytes = int.tryParse('${mem.stdout}'.trim());
        if (bytes != null && bytes > 0) ramBytes = bytes;
        final nv = Process.runSync('where', const ['nvidia-smi']);
        if (nv.exitCode == 0) {
          gpuHint = 'NVIDIA CUDA';
          hasDiscrete = true;
        } else {
          gpuHint = 'CPU / Vulkan';
        }
      }
    } on Object {
      // Best-effort non-fatal desktop hardware detection.
    }
    return (ramBytes: ramBytes, gpuHint: gpuHint, hasDiscreteGpu: hasDiscrete);
  }

  Future<String?>? _sileroVadFuture;

  /// Extracted on-disk path to bundled Silero VAD v6.3, if extracted.
  String? get sileroVadPath => _sileroVadPath;

  /// Ensures the bundled MIT Silero VAD v6.3 ONNX model is extracted to
  /// app-private storage so background ASR isolates can run neural speech endpointing.
  Future<String?> ensureBundledSileroVadPath() {
    final pending = _sileroVadFuture;
    if (pending != null) return pending;
    final run = _extractBundledSileroVad();
    _sileroVadFuture = run;
    return run.whenComplete(() {
      if (identical(_sileroVadFuture, run)) _sileroVadFuture = null;
    });
  }

  Future<String?> _extractBundledSileroVad() async {
    const model = OfflineModelCatalog.sileroVad;
    Future<bool> verified(File file) async =>
        FileSystemEntity.typeSync(file.path, followLinks: false) == FileSystemEntityType.file &&
        file.lengthSync() == model.installedBytes &&
        (await sha256.bind(file.openRead()).single).toString() == model.sha256;

    void removeIfRegular(File file) {
      try {
        if (FileSystemEntity.typeSync(file.path, followLinks: false) == FileSystemEntityType.file) {
          file.deleteSync();
        }
      } on FileSystemException {
        // A stale or temporary file must not prevent use of a verified model.
      }
    }

    _sileroVadPath = null;
    try {
      final root = packManager.rootDir;
      await root.create(recursive: true);
      final target = File(p.join(root.path, 'silero_vad_v6_3.onnx'));
      if (!await verified(target)) {
        final data = await rootBundle.load('assets/models/silero_vad.onnx');
        if (data.lengthInBytes != model.installedBytes) return null;
        final tmp = File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
        try {
          await tmp.create(exclusive: true);
          await tmp.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
          if (!await verified(tmp)) return null;
          await tmp.rename(target.path);
        } finally {
          removeIfRegular(tmp);
        }
      }
      removeIfRegular(File(p.join(root.path, 'silero_vad_v5.onnx')));
      return _sileroVadPath = target.absolute.path;
    } on Object {
      return null;
    }
  }

  /// Whether Android on-device ML Kit neural translation is available.
  bool get nativeSupported => _nativeSupported;

  /// Installed ML Kit BCP-47 language codes (`zh`, `ja`, `ko`, `en`, ...).
  Set<String> get installedLanguages => Set.unmodifiable(_installedLangs);

  /// BCP-47 language codes currently being downloaded.
  Set<String> get downloadingLanguages => Set.unmodifiable(_downloadingLangs);

  /// Download/install status of each runnable open-source ASR bundle on disk.
  Map<String, OfflinePackStatus> get packStatuses => Map.unmodifiable(_packStatuses);

  /// Total bytes occupied by downloaded open-source packs on disk.
  int get packDiskBytes => _packDiskBytes;

  /// Reclaimable bytes occupied by retired legacy model directories/files left over from older versions.
  int get retiredLegacyBytes => _retiredLegacyBytes;

  /// Whether mainland mirror (`hf-mirror.com`) is enabled for open-source packs.
  bool get useChinaMirror => packManager.useChinaMirror;

  /// Latest operational message for offline model management.
  String? get statusMessage => _statusMessage;

  /// Whether [statusMessage] is an error.
  bool get statusIsError => _statusIsError;

  /// Error encountered while querying ML Kit installed languages, if any.
  String? get lastListError => _lastListError;

  /// Refreshes both ML Kit installed languages and verified runnable ASR bundles.
  Future<void> refresh() async {
    _nativeSupported = await bridge.isSupported();
    _lastListError = null;
    if (_nativeSupported) {
      try {
        _installedLangs = await bridge.listInstalled(strict: true);
      } on Object catch (e) {
        _lastListError = e.toString();
        _statusIsError = true;
        _statusMessage = '查询本机 ML Kit 语言包失败：$e';
      }
      _deviceTelemetry = await bridge.getDeviceTelemetry();
    } else {
      _installedLangs = const {};
      if (isDesktopPlatform && !_desktopProbed && !Platform.environment.containsKey('FLUTTER_TEST')) {
        _desktopProbed = true;
        final probed = _probeDesktopHardwareSync();
        _desktopTotalRamBytes = probed.ramBytes;
        _desktopGpuHint = probed.gpuHint;
        _desktopHasDiscreteGpu = probed.hasDiscreteGpu;
      }
    }
    _packStatuses = await packManager.scanAll(catalog: OfflineModelCatalog.allRunnableModels);
    _packDiskBytes = await packManager.totalDiskBytes();
    _retiredLegacyBytes = await packManager.scanRetiredLegacyBytes();
    onChanged();
  }

  /// Toggles the HuggingFace mirror (`hf-mirror.com` vs `huggingface.co`).
  void setUseChinaMirror({required bool enabled}) {
    packManager.useChinaMirror = enabled;
    onChanged();
  }

  /// Downloads an Android ML Kit offline neural translation language pack (~30 MB).
  Future<void> downloadLanguage(String langCode) async {
    final short = langCode.trim().toLowerCase().split(RegExp('[-_]')).first;
    if (short == 'en') {
      _installedLangs = {..._installedLangs, 'en'};
      _statusIsError = false;
      _statusMessage = '英语为 ML Kit 内置基准语种，无需下载';
      onChanged();
      return;
    }
    if (_downloadingLangs.contains(short)) return;
    _downloadingLangs.add(short);
    _statusIsError = false;
    _statusMessage = '正在下载离线神经翻译语言包（$short，约 30 MB，中国大陆网络建议开启系统 VPN）…';
    onChanged();
    try {
      await bridge.downloadModel(short);
      _installedLangs = await bridge.listInstalled(strict: true);
      final verified = await bridge.warmUp(from: short == 'zh' ? 'en' : short, to: short == 'zh' ? 'zh' : 'en');
      _statusIsError = false;
      _statusMessage = verified ? '离线语言包（$short）下载并验证完成，已可断网实时翻译' : '离线语言包（$short）已下载，请再确保已安装目标语种（如中文包）';
    } on TimeoutException {
      _statusIsError = true;
      _statusMessage = '离线语言包（$short）下载超时（60 秒）：ML Kit 经 Google 服务拉取，请检查系统网络或 VPN 后重试';
    } on Object catch (e) {
      _statusIsError = true;
      _statusMessage = '离线语言包（$short）下载失败：$e';
    } finally {
      _downloadingLangs.remove(short);
      onChanged();
    }
  }

  /// Deletes an Android ML Kit offline neural translation language pack.
  Future<void> deleteLanguage(String langCode) async {
    final short = langCode.trim().toLowerCase().split(RegExp('[-_]')).first;
    if (short == 'en') {
      _statusIsError = false;
      _statusMessage = '英语为内置基准语种，无需删除';
      onChanged();
      return;
    }
    try {
      await bridge.deleteModel(short);
      _installedLangs = await bridge.listInstalled();
      _statusIsError = false;
      _statusMessage = '已删除离线语言包（$short）';
    } on Object catch (e) {
      _statusIsError = true;
      _statusMessage = '删除离线语言包失败：$e';
    }
    onChanged();
  }

  /// Downloads an open-source streaming ASR or flagship offline translation bundle
  /// with live progress & SHA-256 verification.
  Future<void> downloadPack(OfflineModelManifest spec) async {
    final isRunnable = OfflineModelCatalog.allRunnableModels.any((m) => m.modelId == spec.modelId);
    if (!isRunnable) {
      _statusIsError = true;
      _statusMessage = '${spec.displayName} 当前版本无本地推理运行时支持，无法下载';
      onChanged();
      return;
    }
    if (_packStatuses[spec.modelId]?.state == OfflinePackInstallState.downloading) return;
    _statusIsError = false;
    _statusMessage = '正在下载 ${spec.displayName}…';
    _packStatuses = {
      ..._packStatuses,
      spec.modelId: OfflinePackStatus(
        spec: spec,
        state: OfflinePackInstallState.downloading,
        totalBytes: spec.downloadBytes,
      ),
    };
    onChanged();
    try {
      await _evictPackWorkers(spec.modelId);
      final res = await packManager.download(
        spec,
        onProgress: (p) {
          _packStatuses = {..._packStatuses, spec.modelId: p};
          onChanged();
        },
      );
      _packStatuses = {..._packStatuses, spec.modelId: res.status};
      _packDiskBytes = await packManager.totalDiskBytes();
      _statusIsError = false;
      _statusMessage = '${spec.displayName} 下载并校验完成（SHA256: ${res.sha256Hex.substring(0, 8)}…）';
    } on Object catch (e) {
      _statusIsError = true;
      _statusMessage = '${spec.displayName} 下载失败：$e';
    } finally {
      onChanged();
    }
  }

  /// Cancels an active open-source pack download.
  void cancelPackDownload(String modelId) {
    packManager.cancelDownload(modelId);
    _statusIsError = false;
    _statusMessage = '已取消模型下载';
    onChanged();
  }

  /// Deletes an installed open-source pack from device storage.
  Future<void> deletePack(String modelId) async {
    if (_preferredAsrModelId == modelId) _preferredAsrModelId = '';
    await _evictPackWorkers(modelId);
    await packManager.delete(modelId);
    await refresh();
    _statusIsError = false;
    _statusMessage = '已清理模型文件，释放存储空间';
    onChanged();
  }

  static Future<void> _evictPackWorkers(String modelId) {
    final pool = SherpaOnnxOfflineSpeechProvider.warmPool;
    if (modelId == OfflineModelCatalog.punctCtTransformerZhEnInt8.modelId) return pool.evictAll();
    return pool.evictModel(modelId);
  }

  static List<OfflineModelManifest> _asrCandidates(
    String effectiveAsrLanguage, {
    required bool isDesktop,
    required int totalRamBytes,
  }) {
    const gib = 1024 * 1024 * 1024;
    final highMem = isDesktop || totalRamBytes >= 11 * gib;
    const xAsr480ms = OfflineModelCatalog.xAsr480msZhEnPunctInt8;
    const paraformerGeneral = OfflineModelCatalog.paraformerZhGeneralInt8;
    const parakeetV3 = OfflineModelCatalog.parakeetTdt06bV3Int8;
    const nemotronEn = OfflineModelCatalog.nemotronStreamingEn06bInt8;
    const senseVoice = OfflineModelCatalog.senseVoiceSmallInt8;
    const parakeetEn = OfflineModelCatalog.parakeetTdt110mEnInt8;
    const dolphinSmall = OfflineModelCatalog.dolphinSmallCtcInt8;
    const peel46 = OfflineModelCatalog.peelListen1_46mbEnInt8;
    const peel71 = OfflineModelCatalog.peelListen1_71mbEnInt8;
    final short = resolveEffectiveAsrLanguage(configuredSourceLanguage: effectiveAsrLanguage);
    final tiny = TinyAsrModelCatalog.packForLanguage(short)?.manifest;
    return switch (short) {
      'en' =>
        highMem
            ? [nemotronEn, peel71, peel46, parakeetV3, parakeetEn, senseVoice, ?tiny]
            : [peel46, peel71, parakeetEn, senseVoice, nemotronEn, parakeetV3, ?tiny],
      'zh' => const [xAsr480ms, paraformerGeneral, senseVoice, dolphinSmall],
      'ja' || 'ko' || 'yue' => [?tiny, senseVoice, dolphinSmall],
      'es' || 'it' || 'pt' || 'fr' || 'de' || 'ru' || 'uk' => [?tiny, parakeetV3, dolphinSmall],
      'th' || 'lo' || 'vi' || 'ar' || 'id' || 'ms' || 'hi' || 'mr' || 'ur' => [?tiny, dolphinSmall],
      'auto' => const [
        senseVoice,
        peel46,
        xAsr480ms,
        paraformerGeneral,
        parakeetEn,
        parakeetV3,
        dolphinSmall,
        ...TinyAsrModelCatalog.tinyAsrManifests,
        nemotronEn,
      ],
      _ => [
        if (parakeetV3.supportedSourceLanguages.contains(short)) parakeetV3,
        if (senseVoice.supportedSourceLanguages.contains(short)) senseVoice,
        if (dolphinSmall.supportedSourceLanguages.contains(short)) dolphinSmall,
      ],
    };
  }

  /// Prefers a committed pin, then Hy-MT3 (HY-MT1.5 is retired).
  ({String modelId, String path})? resolveInstalledHyMtModelRaw() {
    final candidates = [OfflineModelCatalog.hyMt3_18bQ4Km.modelId];
    if (candidates.remove(_preferredHyMtModelId)) candidates.insert(0, _preferredHyMtModelId);
    for (final modelId in candidates) {
      final path = packManager.resolveGgufModelPath(modelId);
      if (path != null) return (modelId: modelId, path: path);
    }
    return null;
  }

  /// Selected GGUF path regardless of the enable switch.
  String? resolveInstalledHyMtModelPathRaw() => resolveInstalledHyMtModelRaw()?.path;

  /// Selected GGUF path when enabled.
  String? resolveInstalledHyMtModelPath() => _hyMtEnabled ? resolveInstalledHyMtModelPathRaw() : null;

  /// Selected embedded model ID when enabled.
  String? resolveInstalledHyMtModelId() => _hyMtEnabled ? resolveInstalledHyMtModelRaw()?.modelId : null;

  /// Whether an embedded model is installed, even if disabled.
  bool get hasInstalledHyMtFile => resolveInstalledHyMtModelPathRaw() != null;

  /// Whether an embedded model is installed and enabled.
  bool get hasInstalledHyMtModel => resolveInstalledHyMtModelPath() != null;

  /// Reserves one thread for speech recognition on Android and smaller CPUs.
  static int resolveHyMtThreads({required TargetPlatform platform, required bool asrActive, int? cpuCores}) {
    if (platform == TargetPlatform.android) {
      const budget = OfflineGuardrailSpec.maxSharedThreads;
      return asrActive ? (budget - 1).clamp(1, budget) : budget;
    }
    if ((cpuCores ?? Platform.numberOfProcessors) >= 8) return 4;
    return asrActive ? 1 : 2;
  }

  /// Resolves the installed model and its share of the inference threads.
  ///
  /// Pass [asrRunning] as false for text-only probes and idle speech sessions.
  ({String path, String modelId, int threads})? resolveHyMtConfig(
    TranslationPreferences prefs,
    String asrLanguage, {
    List<ZipformerBundlePaths>? candidates,
    bool asrRunning = true,
  }) {
    final model = _hyMtEnabled ? resolveInstalledHyMtModelRaw() : null;
    if (model == null) return null;
    final threads = resolveHyMtThreads(
      platform: defaultTargetPlatform,
      asrActive:
          asrRunning &&
          prefs.inputSource != TranslationInputSource.existingSubtitleOnly &&
          (candidates ?? resolveReadyAsrCandidates(asrLanguage)).isNotEmpty,
    );
    return (path: model.path, modelId: model.modelId, threads: threads);
  }

  /// Checks native translation availability only on Apple platforms.
  Future<bool> supportsAppleTranslation(AppleTranslationBridge apple) async =>
      (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS) &&
      await apple.isSupported();

  /// Installed language detector for automatic TinyASR decoding.
  String? resolveInstalledTinyLidPath() => packManager.resolveTinyLidModelPath();

  /// Path to the committed CT-Transformer model, when installed.
  String? resolveInstalledPunctuationPath() =>
      packManager.resolvePunctuationModelPath(OfflineModelCatalog.punctCtTransformerZhEnInt8.modelId);

  /// Whether punctuation restoration is available on disk.
  bool get hasInstalledPunctuationModel => resolveInstalledPunctuationPath() != null;

  /// Hardware changes candidate order only, so any tier suffices for a support check.
  static bool supportsLocalAsrForLanguage(String sourceLanguage) =>
      _asrCandidates(sourceLanguage, isDesktop: false, totalRamBytes: 0).isNotEmpty;

  /// Returns complete, committed bundles in language-specific startup order,
  /// honoring a manually pinned [preferredAsrModelId] when compatible with [sourceLanguage].
  List<ZipformerBundlePaths> resolveReadyAsrCandidates(String sourceLanguage) {
    final candidates = _asrCandidates(
      sourceLanguage,
      isDesktop: isDesktopPlatform,
      totalRamBytes: detectedTotalRamBytes,
    );
    final lid = resolveEffectiveAsrLanguage(configuredSourceLanguage: sourceLanguage) == 'auto'
        ? resolveInstalledTinyLidPath()
        : null;
    final ready = [
      for (final spec in candidates)
        if (packManager.resolveZipformerBundle(spec.modelId) case final bundle?)
          ZipformerBundlePaths(
            modelId: spec.modelId,
            encoder: bundle.encoder,
            decoder: bundle.decoder,
            joiner: bundle.joiner,
            tokens: bundle.tokens,
            modelType: bundle.modelType,
            bpeVocab: packManager.resolvePeelBpeVocabPath(spec.modelId) ?? '',
            tinyLidModelPath: bundle.modelType == 'tinyasr_tzf' ? lid : null,
          ),
    ];
    final pref = _preferredAsrModelId;
    if (pref.isNotEmpty) {
      final idx = ready.indexWhere((b) => b.modelId == pref);
      if (idx > 0) {
        final chosen = ready.removeAt(idx);
        ready.insert(0, chosen);
      }
    }
    return ready;
  }

  /// Resolves the highest-priority installed bundle for [sourceLanguage].
  ZipformerBundlePaths? resolveInstalledAsrBundle({String sourceLanguage = 'auto'}) =>
      resolveReadyAsrCandidates(sourceLanguage).firstOrNull;

  /// Identifies the recognizer and its speech detection and punctuation configuration.
  String? activeAsrRuntimeKey({required ZipformerBundlePaths? selected, required String effectiveAsrLanguage}) =>
      selected == null
      ? null
      : '${selected.modelId}:${bundleFingerprint(selected.modelId) ?? ''}:$effectiveAsrLanguage:'
            '${bundleFingerprint(OfflineModelCatalog.punctCtTransformerZhEnInt8.modelId) ?? ''}:'
            '${effectiveAsrLanguage == 'auto' ? (bundleFingerprint(OfflineModelCatalog.tinylidV10.modelId) ?? '') : ''}:'
            '${sileroVadPath != null ? 'vad1' : 'vad0'}';

  /// Committed SHA-256 fingerprint for [modelId], used to detect same-ID bundle updates.
  String? bundleFingerprint(String modelId) => packManager.installedBundleFingerprint(modelId);

  /// Whether at least one verified on-device streaming ASR bundle is installed on disk.
  bool get hasInstalledAsrBundle => resolveInstalledAsrBundle() != null;

  /// Estimated RAM (bytes) for the single actively loaded model [modelId] (0 if none loaded).
  int estimatedMemoryForActiveModel(String? modelId) {
    if (modelId == null || modelId.isEmpty) return 0;
    final st = _packStatuses[modelId];
    if (st != null) return st.spec.estimatedMemoryBytes;
    for (final spec in OfflineModelCatalog.allRunnableModels) {
      if (spec.modelId == modelId) return spec.estimatedMemoryBytes;
    }
    return 0;
  }

  /// Estimated RAM (bytes) required by the single active ASR model for [sourceLanguage]
  /// plus HY-MT KV cache when [includeHyMt] is active (defaults to installed status).
  int estimatedRunningRamBytesFor({String sourceLanguage = 'auto', bool? includeHyMt}) {
    final activeAsr = resolveInstalledAsrBundle(sourceLanguage: sourceLanguage);
    var ram = activeAsr == null ? 0 : estimatedMemoryForActiveModel(activeAsr.modelId);
    if ((activeAsr?.modelType == 'paraformer' || activeAsr?.modelType == 'dolphin') && hasInstalledPunctuationModel) {
      ram += OfflineModelCatalog.punctCtTransformerZhEnInt8.estimatedMemoryBytes;
    }
    final hyModel = (includeHyMt ?? _hyMtEnabled) ? resolveInstalledHyMtModelRaw() : null;
    if (includeHyMt ?? (hyModel != null)) {
      ram += estimatedMemoryForActiveModel(hyModel?.modelId ?? OfflineModelCatalog.hyMt3_18bQ4Km.modelId);
    }
    return ram;
  }

  /// Estimated RAM (bytes) required by the default active ASR model + HY-MT KV cache (when installed).
  int get estimatedRunningRamBytes => estimatedRunningRamBytesFor();

  /// Clears leftover `.part` temporary download files without touching installed models.
  Future<int> clearTempCache() async {
    final freed = await packManager.clearTempCache();
    _statusIsError = false;
    _statusMessage = freed > 0 ? '已清理临时下载缓存 ${(freed / (1024 * 1024)).toStringAsFixed(1)} MB（已安装模型未受影响）' : '当前无残留临时缓存';
    onChanged();
    return freed;
  }

  /// Safely deletes retired legacy model directories/files left over from older versions.
  Future<int> clearRetiredLegacyModels() async {
    final freed = await packManager.clearRetiredLegacyModels();
    _packDiskBytes = await packManager.totalDiskBytes();
    _retiredLegacyBytes = await packManager.scanRetiredLegacyBytes();
    final remaining = _retiredLegacyBytes;
    _statusIsError = remaining > 0;
    _statusMessage = remaining > 0
        ? freed > 0
              ? '已清理 ${(freed / (1024 * 1024)).toStringAsFixed(1)} MB，仍有 ${(remaining / (1024 * 1024)).toStringAsFixed(1)} MB 被占用未清理'
              : '旧版模型文件当前被占用（剩余 ${(remaining / (1024 * 1024)).toStringAsFixed(1)} MB），请稍后重试'
        : freed > 0
        ? '已清理旧版淘汰模型残留 ${(freed / (1024 * 1024)).toStringAsFixed(1)} MB（当前已装模型未受影响）'
        : '当前无旧版淘汰模型残留';
    onChanged();
    return freed;
  }
}
