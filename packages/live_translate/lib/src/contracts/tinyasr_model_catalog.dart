import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';

/// A gzip download and its independently pinned installed component.
final class TinyAsrGzipPackSpec {
  /// Pins both representations of a single model.
  const new(this.manifest, this.localFile, this.gzipSha256, this.rawSha256);

  /// Installed model metadata.
  final OfflineModelManifest manifest;

  /// Flat filename in the installed bundle.
  final String localFile;

  /// SHA-256 of the downloaded gzip stream.
  final String gzipSha256;

  /// SHA-256 of the decompressed file.
  final String rawSha256;

  /// Catalog identifier.
  String get modelId => manifest.modelId;

  /// Repository-relative download path.
  String get remoteFile => 'models/$localFile.gz';

  /// Exact compressed length.
  int get gzipBytes => manifest.downloadBytes;

  /// Exact installed length.
  int get rawBytes => manifest.installedBytes;
}

/// Lightweight transducers, language identification and TinyASR v10 packs.
abstract final class TinyAsrModelCatalog {
  static const int _mib = 1024 * 1024;
  static const int _ram = 4 * 1024 * _mib;

  /// Default lightweight English transducer.
  static const peelListen1_46mbEnInt8 = OfflineModelManifest(
    modelId: 'peel-listen-1-46mb-int8',
    displayName: 'Peel Listen 1 46MB EN（默认轻量英文 · 实测 44 MB · 热词增强 · Apache-2.0）',
    kind: OfflineModelKind.streamingAsr,
    version: '1.0.0',
    runtimeVersion: 'sherpa-onnx-2.0',
    supportedSourceLanguages: ['en'],
    supportedTargetLanguages: [],
    downloadBytes: 45988134,
    installedBytes: 45988134,
    estimatedMemoryBytes: 130 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.025,
    license: 'Apache-2.0',
    sha256: '572a925d42ca7d9fd2be0ca111db404d2bd9b8d5790f84ea425f05c27a8f1119',
    source: 'BananaPeelLabs/peel-listen-1',
    isMeasuredLocally: true,
  );

  /// Higher accuracy English transducer.
  static const peelListen1_71mbEnInt8 = OfflineModelManifest(
    modelId: 'peel-listen-1-71mb-int8',
    displayName: 'Peel Listen 1 71MB EN（高精度轻量英文 · 实测 68 MB · 热词增强 · Apache-2.0）',
    kind: OfflineModelKind.streamingAsr,
    version: '1.0.0',
    runtimeVersion: 'sherpa-onnx-2.0',
    supportedSourceLanguages: ['en'],
    supportedTargetLanguages: [],
    downloadBytes: 70747135,
    installedBytes: 70747135,
    estimatedMemoryBytes: 160 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.032,
    license: 'Apache-2.0',
    sha256: '54a355a2ad30fc1ab0975874b98111fbbb0bf027d9acdd9387ff38dec13dad80',
    source: 'BananaPeelLabs/peel-listen-1',
    isMeasuredLocally: true,
  );

  /// Language detector for automatic routing.
  static const tinylidV10 = OfflineModelManifest(
    modelId: 'tinylid-v10',
    displayName: 'TinyLID v10 极速语种路由（3.7 MB · 78 语种 · 复用单一 Silero VAD · Apache-2.0）',
    kind: OfflineModelKind.languageIdentification,
    version: '10.0.0',
    runtimeVersion: 'purelive-tinyasr-1.0',
    supportedSourceLanguages: ['auto'],
    supportedTargetLanguages: [],
    downloadBytes: 3877996,
    installedBytes: 4443098,
    estimatedMemoryBytes: 36 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.005,
    license: 'Apache-2.0',
    sha256: '0d60a51872fb58dec13f5f8261e97068a5f624f7479f9a2ec6726b05b0d44de8',
    source: 'TelegramMessenger/TinyASR',
    isMeasuredLocally: true,
  );

  static const _ja = OfflineModelManifest(
    modelId: 'tinyasr-ja',
    displayName: 'TinyASR v10 JA',
    kind: OfflineModelKind.streamingAsr,
    version: '10.0.0',
    runtimeVersion: 'purelive-tinyasr-1.0',
    supportedSourceLanguages: ['ja'],
    supportedTargetLanguages: [],
    downloadBytes: 38764152,
    installedBytes: 43302166,
    estimatedMemoryBytes: 96 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.025,
    license: 'Apache-2.0',
    sha256: '31b168006bc11ac1ca80180db4883fe68ac80bda01d13c6251a45916c463bfae',
    source: 'TelegramMessenger/TinyASR',
    isMeasuredLocally: true,
  );

  static const _ko = OfflineModelManifest(
    modelId: 'tinyasr-ko',
    displayName: 'TinyASR v10 KO',
    kind: OfflineModelKind.streamingAsr,
    version: '10.0.0',
    runtimeVersion: 'purelive-tinyasr-1.0',
    supportedSourceLanguages: ['ko'],
    supportedTargetLanguages: [],
    downloadBytes: 37771646,
    installedBytes: 42241406,
    estimatedMemoryBytes: 96 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.025,
    license: 'Apache-2.0',
    sha256: 'd9cd92825ada748294e6b0fd6d9e588eb0013883d53c1600f0b9d8e8d5be9e9e',
    source: 'TelegramMessenger/TinyASR',
    isMeasuredLocally: true,
  );

  static const _yue = OfflineModelManifest(
    modelId: 'tinyasr-yue',
    displayName: 'TinyASR v10 YUE',
    kind: OfflineModelKind.streamingAsr,
    version: '10.0.0',
    runtimeVersion: 'purelive-tinyasr-1.0',
    supportedSourceLanguages: ['yue'],
    supportedTargetLanguages: [],
    downloadBytes: 39728127,
    installedBytes: 44359429,
    estimatedMemoryBytes: 96 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.025,
    license: 'Apache-2.0',
    sha256: '275c4bbd8f76fe0f2e83f444cad5d7e265eaac27a048614e898bac3dcd11c6be',
    source: 'TelegramMessenger/TinyASR',
    isMeasuredLocally: true,
  );

  static const _enEsItPt = OfflineModelManifest(
    modelId: 'tinyasr-en-es-it-pt',
    displayName: 'TinyASR v10 EN-ES-IT-PT',
    kind: OfflineModelKind.streamingAsr,
    version: '10.0.0',
    runtimeVersion: 'purelive-tinyasr-1.0',
    supportedSourceLanguages: ['en', 'es', 'it', 'pt'],
    supportedTargetLanguages: [],
    downloadBytes: 32201841,
    installedBytes: 36923569,
    estimatedMemoryBytes: 96 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.025,
    license: 'Apache-2.0',
    sha256: 'c6019c0b6b51a831b57f994012f0212ec9a548cdee539fd24d2e1cf77fac0ad9',
    source: 'TelegramMessenger/TinyASR',
    isMeasuredLocally: true,
  );

  static const _frDe = OfflineModelManifest(
    modelId: 'tinyasr-fr-de',
    displayName: 'TinyASR v10 FR-DE',
    kind: OfflineModelKind.streamingAsr,
    version: '10.0.0',
    runtimeVersion: 'purelive-tinyasr-1.0',
    supportedSourceLanguages: ['fr', 'de'],
    supportedTargetLanguages: [],
    downloadBytes: 32274593,
    installedBytes: 37013290,
    estimatedMemoryBytes: 96 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.025,
    license: 'Apache-2.0',
    sha256: '8728335237d2923c0e98427f880130d1da51bfba2557f8b0d863561558f869ff',
    source: 'TelegramMessenger/TinyASR',
    isMeasuredLocally: true,
  );

  static const _enRuUk = OfflineModelManifest(
    modelId: 'tinyasr-en-ru-uk',
    displayName: 'TinyASR v10 EN-RU-UK',
    kind: OfflineModelKind.streamingAsr,
    version: '10.0.0',
    runtimeVersion: 'purelive-tinyasr-1.0',
    supportedSourceLanguages: ['en', 'ru', 'uk'],
    supportedTargetLanguages: [],
    downloadBytes: 33400935,
    installedBytes: 38257705,
    estimatedMemoryBytes: 96 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.025,
    license: 'Apache-2.0',
    sha256: '3c7dfca9ac38dbe211b8cfc906c323e24a2e3a58e7ac7e4c2b6e4cff452122eb',
    source: 'TelegramMessenger/TinyASR',
    isMeasuredLocally: true,
  );

  static const _thLo = OfflineModelManifest(
    modelId: 'tinyasr-th-lo',
    displayName: 'TinyASR v10 TH-LO',
    kind: OfflineModelKind.streamingAsr,
    version: '10.0.0',
    runtimeVersion: 'purelive-tinyasr-1.0',
    supportedSourceLanguages: ['th', 'lo'],
    supportedTargetLanguages: [],
    downloadBytes: 36804870,
    installedBytes: 41183271,
    estimatedMemoryBytes: 96 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.025,
    license: 'Apache-2.0',
    sha256: '43d5a0c6314a017d7b9bbabcba19e6e0f521058b7ec42976d3216ef3bca376f6',
    source: 'TelegramMessenger/TinyASR',
    isMeasuredLocally: true,
  );

  static const _vi = OfflineModelManifest(
    modelId: 'tinyasr-vi',
    displayName: 'TinyASR v10 VI',
    kind: OfflineModelKind.streamingAsr,
    version: '10.0.0',
    runtimeVersion: 'purelive-tinyasr-1.0',
    supportedSourceLanguages: ['vi'],
    supportedTargetLanguages: [],
    downloadBytes: 36794068,
    installedBytes: 41179177,
    estimatedMemoryBytes: 96 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.025,
    license: 'Apache-2.0',
    sha256: 'e6f70cf1f3cbf44a50b5a85f262dd8551d2f2190712a50a963c63cf98a3ee842',
    source: 'TelegramMessenger/TinyASR',
    isMeasuredLocally: true,
  );

  static const _ar = OfflineModelManifest(
    modelId: 'tinyasr-ar',
    displayName: 'TinyASR v10 AR',
    kind: OfflineModelKind.streamingAsr,
    version: '10.0.0',
    runtimeVersion: 'purelive-tinyasr-1.0',
    supportedSourceLanguages: ['ar'],
    supportedTargetLanguages: [],
    downloadBytes: 31288180,
    installedBytes: 47732701,
    estimatedMemoryBytes: 96 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.025,
    license: 'Apache-2.0',
    sha256: '34e46eef28d00b07d1af15a2067cb58c2e575c573c357824fce02e344ce08bbb',
    source: 'TelegramMessenger/TinyASR',
    isMeasuredLocally: true,
  );

  static const _idMs = OfflineModelManifest(
    modelId: 'tinyasr-id-ms',
    displayName: 'TinyASR v10 ID-MS',
    kind: OfflineModelKind.streamingAsr,
    version: '10.0.0',
    runtimeVersion: 'purelive-tinyasr-1.0',
    supportedSourceLanguages: ['id', 'ms'],
    supportedTargetLanguages: [],
    downloadBytes: 31307736,
    installedBytes: 37020915,
    estimatedMemoryBytes: 96 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.025,
    license: 'Apache-2.0',
    sha256: '0c100ac236c65b5a5a2aae659df6c7f55459010ff622fa21c6a650ef8bf7ab46',
    source: 'TelegramMessenger/TinyASR',
    isMeasuredLocally: true,
  );

  static const _hiMrUr = OfflineModelManifest(
    modelId: 'tinyasr-hi-mr-ur',
    displayName: 'TinyASR v10 HI-MR-UR',
    kind: OfflineModelKind.streamingAsr,
    version: '10.0.0',
    runtimeVersion: 'purelive-tinyasr-1.0',
    supportedSourceLanguages: ['hi', 'mr', 'ur'],
    supportedTargetLanguages: [],
    downloadBytes: 31845582,
    installedBytes: 42916681,
    estimatedMemoryBytes: 96 * _mib,
    minimumRamBytes: _ram,
    referenceRtf: 0.025,
    license: 'Apache-2.0',
    sha256: 'dfdac80001dfdbbd85f432fae561c2a99b8b2191f4ecab6dacba7288b81babc1',
    source: 'TelegramMessenger/TinyASR',
    isMeasuredLocally: true,
  );

  /// English transducers in increasing size order.
  static const List<OfflineModelManifest> peelModels = [peelListen1_46mbEnInt8, peelListen1_71mbEnInt8];

  /// Curated TinyASR v10 manifests.
  static const List<OfflineModelManifest> tinyAsrManifests = [
    _ja,
    _ko,
    _yue,
    _enEsItPt,
    _frDe,
    _enRuUk,
    _thLo,
    _vi,
    _ar,
    _idMs,
    _hiMrUr,
  ];

  static const _lid = TinyAsrGzipPackSpec(
    tinylidV10,
    'tinylid.bin',
    '40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876',
    'fd4535843d26625a3267b5ca269e145007c62188da718672930bb409653e64bc',
  );

  /// TinyASR downloads in language routing order.
  static const tinyAsrPacks = [
    TinyAsrGzipPackSpec(
      _ja,
      'ja.tzf',
      'a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7',
      'a26b9d0a81371d26fd8bb53feff6488051496d9843da86a74f5838dc560b6da8',
    ),
    TinyAsrGzipPackSpec(
      _ko,
      'ko.tzf',
      '90628502ceb88b0d06f7d47a0d01f2a2c5be7ff5df940050c8a58837396a24f0',
      'e35c44fd5da9f41daed7a7a2f18ef5cf3c00946a828de698258a28dce367dc4b',
    ),
    TinyAsrGzipPackSpec(
      _yue,
      'yue.tzf',
      '8e7cce5aed5c546930259bb7f0eb5073b72194c2a403775b5b30e00c32fec29e',
      'a1976fee77ded43003a17bfd6c77645b264c79b3d09543e2bb07d26fa648132c',
    ),
    TinyAsrGzipPackSpec(
      _enEsItPt,
      'en-es-it-pt.tzf',
      '7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20',
      '93d31b5893148bc52012611ad0075fd84d1b51eee5b32bac8fca39fa1c8afdf3',
    ),
    TinyAsrGzipPackSpec(
      _frDe,
      'fr-de.tzf',
      'bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226',
      '18d414e8063fc51930fde88790432d1072043f8a23962c494371471d3cdbb4dc',
    ),
    TinyAsrGzipPackSpec(
      _enRuUk,
      'en-ru-uk.tzf',
      '5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53',
      '78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69',
    ),
    TinyAsrGzipPackSpec(
      _thLo,
      'th-lo.tzf',
      '0293cfe94a3a344c308365e348570427d6436f7bcc737da961d69eedc4c2b7d8',
      '2d80ed75a6ac3e7e7bf7a584f8ec3c879e82f100e5d0a5559147623e1764a42e',
    ),
    TinyAsrGzipPackSpec(
      _vi,
      'vi.tzf',
      '57435cb0ccc03aabd571b15fe550dcb5474f7abc75d4e7f541aaa7d5cf6d25fe',
      '6c4f2ad58ad6444bae8c636c98d0ed6ef8305f266bac5769d948dcb366ade31f',
    ),
    TinyAsrGzipPackSpec(
      _ar,
      'ar.tzf',
      'ab77dcb6a17fd2b4b0d0ecf1534f6b1147ab28dbabcd6e5a4c4340bdd5eeb4e3',
      '9d7104277ee5cb5e6e2b66ad135ea1eea841ea43b1eb4108227e1ad47bcfaf41',
    ),
    TinyAsrGzipPackSpec(
      _idMs,
      'id-ms.tzf',
      '5f4dc3a9a59b4ffbac3dfcef3cbd487c1859cb3967f38c1400e7a85230ae7eac',
      '6cf71c6dff66da4e56b82cba4aa1b2042674cd3da3ba599e84e9fdf9b3533b3b',
    ),
    TinyAsrGzipPackSpec(
      _hiMrUr,
      'hi-mr-ur.tzf',
      'e3e961db0dfb0fc7508b70015280a1e7aae97d5a458840ca08b7d475e59a94ed',
      '8b936c34c4aa1857425c016e5e304db87419129d3509835fd539ade5ddd4a133',
    ),
  ];

  /// All compressed downloads, including TinyLID.
  static final Map<String, TinyAsrGzipPackSpec> gzipSpecsById = Map.unmodifiable({
    for (final pack in [_lid, ...tinyAsrPacks]) pack.modelId: pack,
  });

  /// Returns the first curated pack covering the primary language tag.
  static TinyAsrGzipPackSpec? packForLanguage(String lang) {
    final code = lang.trim().toLowerCase().split(RegExp('[-_]')).first;
    for (final pack in tinyAsrPacks) {
      if (pack.manifest.supportedSourceLanguages.contains(code)) return pack;
    }
    return null;
  }
}
