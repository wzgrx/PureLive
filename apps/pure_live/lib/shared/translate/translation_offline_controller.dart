import 'dart:async';
import 'dart:io';

import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/offline_sherpa_speech.dart';
import 'package:pure_live/platform/offline_translate.dart';

/// Stateful coordinator for on-device offline neural language packs (Android ML Kit)
/// and open-source downloadable VAD/ASR/MT model packs on disk.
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

  /// Whether Android on-device ML Kit neural translation is available.
  bool get nativeSupported => _nativeSupported;

  /// Installed ML Kit BCP-47 language codes (`zh`, `ja`, `ko`, `en`, ...).
  Set<String> get installedLanguages => Set.unmodifiable(_installedLangs);

  /// BCP-47 language codes currently being downloaded.
  Set<String> get downloadingLanguages => Set.unmodifiable(_downloadingLangs);

  /// Download/install status of each open-source VAD/ASR/MT pack on disk.
  Map<String, OfflinePackStatus> get packStatuses => Map.unmodifiable(_packStatuses);

  /// Total bytes occupied by downloaded open-source packs on disk.
  int get packDiskBytes => _packDiskBytes;

  /// Whether mainland mirror (`hf-mirror.com`) is enabled for open-source packs.
  bool get useChinaMirror => packManager.useChinaMirror;

  /// Latest operational message for offline model management.
  String? get statusMessage => _statusMessage;

  /// Whether [statusMessage] is an error.
  bool get statusIsError => _statusIsError;

  /// Refreshes both ML Kit installed languages and on-disk open-source packs.
  Future<void> refresh() async {
    _nativeSupported = await bridge.isSupported();
    _installedLangs = _nativeSupported ? await bridge.listInstalled() : const {};
    final catalog = [
      OfflineModelCatalog.streamingZipformerEn20m,
      ...OfflineModelCatalog.pureLiveAiModels.where(
        (m) => m.modelId != OfflineModelCatalog.streamingZipformerEn20m.modelId,
      ),
    ];
    _packStatuses = await packManager.scanAll(catalog: catalog);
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
    if (_downloadingLangs.contains(langCode)) return;
    _downloadingLangs.add(langCode);
    _statusIsError = false;
    _statusMessage = '正在下载离线神经翻译语言包（$langCode，约 30 MB）…';
    onChanged();
    try {
      await bridge.downloadModel(langCode);
      _installedLangs = await bridge.listInstalled();
      _statusIsError = false;
      _statusMessage = '离线语言包（$langCode）下载完成，已可断网实时翻译';
    } on Object catch (e) {
      _statusIsError = true;
      _statusMessage = '离线语言包（$langCode）下载失败：$e';
    } finally {
      _downloadingLangs.remove(langCode);
      onChanged();
    }
  }

  /// Deletes an Android ML Kit offline neural translation language pack.
  Future<void> deleteLanguage(String langCode) async {
    try {
      await bridge.deleteModel(langCode);
      _installedLangs = await bridge.listInstalled();
      _statusIsError = false;
      _statusMessage = '已删除离线语言包（$langCode）';
    } on Object catch (e) {
      _statusIsError = true;
      _statusMessage = '删除离线语言包失败：$e';
    }
    onChanged();
  }

  /// Downloads an open-source VAD/ASR/MT model pack with live progress & SHA-256 verification.
  Future<void> downloadPack(OfflineModelManifest spec) async {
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
    await packManager.delete(modelId);
    await refresh();
    _statusIsError = false;
    _statusMessage = '已清理模型文件，释放存储空间';
    onChanged();
  }

  /// Resolves the fastest installed streaming Zipformer ASR bundle on disk (`en-20m` preferred).
  ZipformerBundlePaths? resolveInstalledAsrBundle() {
    for (final id in const ['streaming-zipformer-en-20m', 'streaming-zipformer-int8']) {
      final bundle = packManager.resolveZipformerBundle(id);
      if (bundle != null) {
        return ZipformerBundlePaths(
          modelId: id,
          encoder: bundle.encoder,
          decoder: bundle.decoder,
          joiner: bundle.joiner,
          tokens: bundle.tokens,
        );
      }
    }
    return null;
  }

  /// Whether at least one on-device streaming ASR model bundle is installed and ready.
  bool get hasInstalledAsrBundle => resolveInstalledAsrBundle() != null;

  /// Estimated RAM (bytes) required by currently installed runnable offline packs.
  int get estimatedRunningRamBytes {
    var ram = 0;
    for (final st in _packStatuses.values) {
      if (st.state == OfflinePackInstallState.installed) {
        ram += st.spec.estimatedMemoryBytes;
      }
    }
    return ram;
  }

  /// Clears leftover `.part` temporary download files without touching installed models.
  Future<int> clearTempCache() async {
    final freed = await packManager.clearTempCache();
    _statusIsError = false;
    _statusMessage = freed > 0 ? '已清理临时下载缓存 ${(freed / (1024 * 1024)).toStringAsFixed(1)} MB（已安装模型未受影响）' : '当前无残留临时缓存';
    onChanged();
    return freed;
  }
}
