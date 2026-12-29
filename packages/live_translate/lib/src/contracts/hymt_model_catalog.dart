import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';

/// Verified Hy-MT GGUF manifests for the embedded and desktop runtimes.
abstract final class HyMtModelCatalog {
  static const int _mib = 1024 * 1024;
  static const int _gib = 1024 * _mib;
  static const _sources = ['auto', 'en', 'ja', 'ko', 'es', 'fr', 'de', 'ru', 'th', 'vi', 'id', 'zh'];
  static const _targets = ['zh-CN', 'zh-TW', 'en', 'ja', 'ko'];

  /// Default embedded model with memory-mapped weights.
  static const hyMt3_18bQ4Km = OfflineModelManifest(
    modelId: 'hy-mt3-1.8b-q4km',
    displayName: 'Hy-MT3-1.8B Q4_K_M',
    kind: OfflineModelKind.textTranslation,
    version: '3.0.0',
    runtimeVersion: 'purelive-llama-1.0',
    supportedSourceLanguages: _sources,
    supportedTargetLanguages: _targets,
    downloadBytes: 1348432160,
    installedBytes: 1348432160,
    estimatedMemoryBytes: 140 * _mib,
    minimumRamBytes: 8 * _gib,
    license: 'Apache-2.0',
    sha256: '93cd6b4fe363c44acbee6339906f02ab4fb77baf7be957c02c8beb82a81dcb2e',
    source: 'Tencent-Hunyuan/Hy-MT3-1.8B-GGUF',
  );

  /// Dense desktop model served by llama-server.
  static const hyMt3_7bQ4Km = OfflineModelManifest(
    modelId: 'hy-mt3-7b-q4km',
    displayName: 'Hy-MT3-7B Q4_K_M',
    kind: OfflineModelKind.textTranslation,
    version: '3.0.0',
    runtimeVersion: 'desktop-llama-server',
    supportedSourceLanguages: _sources,
    supportedTargetLanguages: _targets,
    downloadBytes: 5145531232,
    installedBytes: 5145531232,
    estimatedMemoryBytes: 5400 * _mib,
    minimumRamBytes: 16 * _gib,
    minimumVramBytes: 6 * _gib,
    license: 'Apache-2.0',
    sha256: 'd6fcb9b3049840cc3576a54dd5911db97fec534801a2905478ede89438e3b174',
    source: 'Tencent-Hunyuan/Hy-MT3-7B-GGUF',
  );

  /// Mixture-of-experts model for workstation and home servers.
  static const hyMt3_30bA3bQ4Km = OfflineModelManifest(
    modelId: 'hy-mt3-30b-a3b-q4km',
    displayName: 'Hy-MT3-30B-A3B Q4_K_M',
    kind: OfflineModelKind.textTranslation,
    version: '3.0.0',
    runtimeVersion: 'desktop-llama-server',
    supportedSourceLanguages: _sources,
    supportedTargetLanguages: _targets,
    downloadBytes: 19502694048,
    installedBytes: 19502694048,
    estimatedMemoryBytes: 20000 * _mib,
    minimumRamBytes: 32 * _gib,
    minimumVramBytes: 22 * _gib,
    license: 'Apache-2.0',
    sha256: '80ef034681ce0dddce4f194a3bc225e60dbdb4b487ec2f794465b78f6f5385f9',
    source: 'Tencent-Hunyuan/Hy-MT3-30B-A3B-GGUF',
  );

  /// Embedded rollback model for existing installations.
  static const hyMt15_18bQ4Km = OfflineModelManifest(
    modelId: 'hy-mt1.5-1.8b-q4km',
    displayName: '腾讯混元 HY-MT1.5 1.8B（旗舰离线神经翻译 · 字幕组级画质 · 魔搭国内直连）',
    kind: OfflineModelKind.textTranslation,
    version: '1.5.0',
    runtimeVersion: 'purelive-llama-1.0',
    supportedSourceLanguages: _sources,
    supportedTargetLanguages: _targets,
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

  /// Legacy desktop manifest retained for existing callers.
  static const hyMt15_7bQ4Km = OfflineModelManifest(
    modelId: 'hy-mt1.5-7b-q4km',
    displayName: '腾讯混元 HY-MT1.5 7B Q4_K_M（电脑端旗舰 · WMT25 冠军 · 独显/Apple Silicon）',
    kind: OfflineModelKind.textTranslation,
    version: '1.5.0',
    runtimeVersion: 'desktop-llama-server',
    supportedSourceLanguages: _sources,
    supportedTargetLanguages: _targets,
    downloadBytes: 4624649312,
    installedBytes: 4624649312,
    estimatedMemoryBytes: 4800 * _mib,
    minimumRamBytes: 16 * 1024 * _mib,
    referenceRtf: 0.05,
    license: 'Tencent-HY-Community',
    sha256: 'c5bf8bcd304f3e50c1ba184b7fdce66c17eb904f8638d723749ea9e10115a1be',
    source: 'Tencent-Hunyuan/HY-MT1.5-7B-GGUF',
  );
}
