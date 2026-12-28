import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';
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
  bool _hyMtEnabled = true;

  /// User-pinned offline ASR model ID (`''` = automatic smart selection).
  String get preferredAsrModelId => _preferredAsrModelId;

  /// Whether installed HY-MT1.5-1.8B neural MT is enabled (when false, uses pure ML Kit).
  bool get hyMtEnabled => _hyMtEnabled;

  /// Hydrates device-local model preference overrides at startup without extra notifications.
  void hydrateLocalOverrides({String preferredAsrModelId = '', bool hyMtEnabled = true}) {
    _preferredAsrModelId = preferredAsrModelId.trim();
    _hyMtEnabled = hyMtEnabled;
  }

  /// Sets or clears (`''`) the manually preferred offline ASR model ID.
  void setPreferredAsrModelId(String modelId) {
    final clean = modelId.trim();
    if (_preferredAsrModelId == clean) return;
    _preferredAsrModelId = clean;
    onChanged();
  }

  /// Enables or disables the on-device HY-MT1.5-1.8B model without deleting it from disk.
  void setHyMtEnabled({required bool enabled}) {
    if (_hyMtEnabled == enabled) return;
    _hyMtEnabled = enabled;
    onChanged();
  }

  static const int _expectedSileroVadBytes = 643854;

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

  /// Extracted on-disk path to bundled Silero VAD v5 (`silero_vad.onnx`), if extracted.
  String? get sileroVadPath => _sileroVadPath;

  /// Ensures the bundled MIT Silero VAD v5 ONNX model (`629 KB`) is extracted to
  /// app-private storage so background ASR isolates can run neural speech endpointing.
  Future<String?> ensureBundledSileroVadPath() async {
    final cached = _sileroVadPath;
    if (cached != null && File(cached).existsSync()) return cached;
    try {
      final outDir = packManager.rootDir;
      if (!outDir.existsSync()) outDir.createSync(recursive: true);
      final target = File('${outDir.path}${Platform.pathSeparator}silero_vad_v5.onnx');
      if (target.existsSync() && target.lengthSync() == _expectedSileroVadBytes) {
        return _sileroVadPath = target.absolute.path;
      }
      final data = await rootBundle.load('assets/models/silero_vad.onnx');
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      if (bytes.isEmpty) return null;
      final tmp = File('${target.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      if (target.existsSync()) target.deleteSync();
      tmp.renameSync(target.path);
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
    await packManager.delete(modelId);
    await refresh();
    _statusIsError = false;
    _statusMessage = '已清理模型文件，释放存储空间';
    onChanged();
  }

  static List<OfflineModelManifest> _asrCandidates(String sourceLanguage) {
    const parakeetV3 = OfflineModelCatalog.parakeetTdt06bV3Int8;
    const nemotronEn = OfflineModelCatalog.nemotronStreamingEn06bInt8;
    const senseVoice = OfflineModelCatalog.senseVoiceSmallInt8;
    const parakeetEn = OfflineModelCatalog.parakeetTdt110mEnInt8;
    const kroko = OfflineModelCatalog.streamingZipformerEnKroko;
    const chinese = OfflineModelCatalog.streamingZipformerZh2025;
    const korean = OfflineModelCatalog.streamingZipformerKo2024;
    const multi = OfflineModelCatalog.streamingZipformerMultilingual8;
    const english = OfflineModelCatalog.streamingZipformerEn20m;
    const bilingual = OfflineModelCatalog.streamingZipformerInt8;
    final short = sourceLanguage.trim().toLowerCase().split(RegExp('[-_]')).first;
    return switch (short) {
      'en' => const [nemotronEn, parakeetV3, parakeetEn, senseVoice, kroko, english, bilingual, multi],
      'zh' || 'yue' => const [senseVoice, chinese, bilingual, multi],
      'ja' => const [senseVoice, multi],
      'ko' => const [senseVoice, korean],
      'auto' ||
      '' => const [senseVoice, parakeetV3, nemotronEn, parakeetEn, kroko, multi, bilingual, chinese, english, korean],
      _ => [
        if (parakeetV3.supportedSourceLanguages.contains(short)) parakeetV3,
        if (senseVoice.supportedSourceLanguages.contains(short)) senseVoice,
        if (multi.supportedSourceLanguages.contains(short)) multi,
      ],
    };
  }

  /// Resolves the verified on-disk `.gguf` path for Tencent HY-MT1.5-1.8B Q4_K_M if installed,
  /// regardless of whether the user temporarily disabled HY-MT1.5 in favor of pure ML Kit.
  String? resolveInstalledHyMtModelPathRaw() =>
      packManager.resolveGgufModelPath(OfflineModelCatalog.hyMt15_18bQ4Km.modelId);

  /// Resolves the verified on-disk `.gguf` path for Tencent HY-MT1.5-1.8B Q4_K_M when installed AND enabled.
  String? resolveInstalledHyMtModelPath() => _hyMtEnabled ? resolveInstalledHyMtModelPathRaw() : null;

  /// Whether the HY-MT1.5-1.8B `.gguf` file exists & is verified on disk (even if toggled OFF).
  bool get hasInstalledHyMtFile => resolveInstalledHyMtModelPathRaw() != null;

  /// Whether the flagship HY-MT1.5-1.8B offline neural translation model is installed & enabled.
  bool get hasInstalledHyMtModel => resolveInstalledHyMtModelPath() != null;

  /// Whether the catalog has an ASR model for [sourceLanguage].
  static bool supportsLocalAsrForLanguage(String sourceLanguage) => _asrCandidates(sourceLanguage).isNotEmpty;

  /// Returns complete, committed bundles in language-specific startup order,
  /// honoring a manually pinned [preferredAsrModelId] when compatible with [sourceLanguage].
  List<ZipformerBundlePaths> resolveReadyAsrCandidates(String sourceLanguage) {
    final ready = [
      for (final spec in _asrCandidates(sourceLanguage))
        if (packManager.resolveZipformerBundle(spec.modelId) case final bundle?)
          ZipformerBundlePaths(
            modelId: spec.modelId,
            encoder: bundle.encoder,
            decoder: bundle.decoder,
            joiner: bundle.joiner,
            tokens: bundle.tokens,
            modelType: bundle.modelType,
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

  /// Changes when any candidate is installed, replaced, removed or reprioritized.
  String? asrFingerprint(List<ZipformerBundlePaths> candidates) =>
      candidates.isEmpty ? null : candidates.map((b) => '${b.modelId}:${bundleFingerprint(b.modelId) ?? ''}').join('|');

  /// Committed SHA-256 fingerprint for [modelId], used to detect same-ID bundle updates.
  String? bundleFingerprint(String modelId) => packManager.installedBundleFingerprint(modelId);

  /// Whether at least one verified on-device streaming ASR bundle is installed on disk.
  bool get hasInstalledAsrBundle => resolveInstalledAsrBundle() != null;

  /// Estimated RAM (bytes) for the single actively loaded ASR model [modelId] (0 if none loaded).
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
  /// plus HY-MT1.5 KV cache when [includeHyMt] is active (defaults to installed status).
  int estimatedRunningRamBytesFor({String sourceLanguage = 'auto', bool? includeHyMt}) {
    final activeAsr = resolveInstalledAsrBundle(sourceLanguage: sourceLanguage);
    var ram = activeAsr == null ? 0 : estimatedMemoryForActiveModel(activeAsr.modelId);
    if (includeHyMt ?? hasInstalledHyMtModel) {
      ram += OfflineModelCatalog.hyMt15_18bQ4Km.estimatedMemoryBytes;
    }
    return ram;
  }

  /// Estimated RAM (bytes) required by the default active ASR model + HY-MT1.5 KV cache (when installed).
  int get estimatedRunningRamBytes => estimatedRunningRamBytesFor();

  /// Clears leftover `.part` temporary download files without touching installed models.
  Future<int> clearTempCache() async {
    final freed = await packManager.clearTempCache();
    _statusIsError = false;
    _statusMessage = freed > 0 ? '已清理临时下载缓存 ${(freed / (1024 * 1024)).toStringAsFixed(1)} MB（已安装模型未受影响）' : '当前无残留临时缓存';
    onChanged();
    return freed;
  }
}
