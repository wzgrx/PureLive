import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:meta/meta.dart';

/// Current download/install status of an open-source offline model pack on disk.
enum OfflinePackInstallState {
  /// Not present on device storage.
  notInstalled,

  /// Currently downloading over HTTP with live progress.
  downloading,

  /// Downloaded and verified on device storage.
  installed,

  /// Download or verification failed.
  failed,
}

/// Live status snapshot of a single downloadable offline model asset.
@immutable
final class OfflinePackStatus {
  /// Creates a status snapshot.
  const new({
    required this.spec,
    required this.state,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.installedPath,
    this.error,
  });

  /// Catalog descriptor.
  final OfflineModelManifest spec;

  /// Current install state.
  final OfflinePackInstallState state;

  /// Bytes written so far (or installed bytes on disk).
  final int downloadedBytes;

  /// Expected total bytes (`spec.downloadBytes` or HTTP Content-Length).
  final int totalBytes;

  /// Installed file or bundle directory path when [state] is [OfflinePackInstallState.installed].
  final String? installedPath;

  /// Human-readable failure reason when [state] is [OfflinePackInstallState.failed].
  final String? error;

  /// Normalized progress in `[0.0, 1.0]`.
  double get progress {
    if (state == OfflinePackInstallState.installed) return 1;
    final denom = totalBytes > 0 ? totalBytes : spec.downloadBytes;
    if (denom <= 0) return 0;
    return (downloadedBytes / denom).clamp(0.0, 1.0);
  }
}

final class _BundleSpec {
  const new(this.repo, this.modelType, this.files, this.hashes, {this.sizes, this.chinaBaseUrl, this.globalBaseUrl});

  final String repo;
  final String modelType;

  // For 4-file ASR bundles: encoder, decoder, joiner, vocabulary order.
  // For 1-file GGUF translation bundles: single `.gguf` file.
  final List<String> files;
  final List<String> hashes;
  final List<int>? sizes;
  final String? chinaBaseUrl;
  final String? globalBaseUrl;
}

/// Real on-disk downloader, SHA-256 verifier, and storage manager for open-source
/// offline VAD/ASR/MT model packs (`Silero VAD`, `sherpa-onnx` Zipformer, `MarianMT`).
final class OfflineModelPackManager {
  /// Creates a manager storing verified model packs inside [rootDir].
  new(this.rootDir, {this.useChinaMirror = true, this.proxyResolver});

  /// App-private offline model storage directory (`<dataRoot>/offline_models`).
  final Directory rootDir;

  /// Whether to prefer the mainland-accessible HuggingFace mirror (`hf-mirror.com`).
  bool useChinaMirror;

  /// Optional proxy resolver (`PROXY host:port; DIRECT` or `DIRECT`) for downloads.
  final String Function(Uri uri)? proxyResolver;

  static const _legacyFiles = [
    'encoder-epoch-99-avg-1.int8.onnx',
    'decoder-epoch-99-avg-1.int8.onnx',
    'joiner-epoch-99-avg-1.int8.onnx',
    'tokens.txt',
  ];

  static final Map<String, _BundleSpec> _bundles = {
    OfflineModelCatalog.senseVoiceSmallInt8.modelId: _BundleSpec(
      OfflineModelCatalog.senseVoiceSmallInt8.source,
      'sense_voice',
      const ['model.int8.onnx', 'tokens.txt'],
      const [
        'c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51',
        'f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc',
      ],
      sizes: const [239233841, 315894],
    ),
    OfflineModelCatalog.parakeetTdt06bV3Int8.modelId: _BundleSpec(
      OfflineModelCatalog.parakeetTdt06bV3Int8.source,
      'nemo_transducer',
      const ['encoder.int8.onnx', 'decoder.int8.onnx', 'joiner.int8.onnx', 'tokens.txt'],
      const [
        '75746d7d8c3c386eb12e4a853f97bc821c577f2635aba078777ed3466c5dfd2f',
        '0222a86147299d4dee90edf95b6d13827edb42ad8b7c9cf0b2582f030937c0b5',
        'cbd02f3696e9944970111fb439d9c3fd365a80374565f13f2b9c7007d253fc98',
        'd58544679ea4bc6ac563d1f545eb7d474bd6cfa467f0a6e2c1dc1c7d37e3c35d',
      ],
      sizes: const [653312901, 11845274, 6355277, 93939],
    ),
    OfflineModelCatalog.nemotronStreamingEn06bInt8.modelId: _BundleSpec(
      OfflineModelCatalog.nemotronStreamingEn06bInt8.source,
      'online_nemo_transducer',
      const ['encoder.int8.onnx', 'decoder.int8.onnx', 'joiner.int8.onnx', 'tokens.txt'],
      const [
        '2f6ae81fe4ccd69ef04cdf048ecd49628e2d3148a6195e152a91b4d2497952dc',
        '1fb1795cb46e7d0e99b2e096eae83f7e324294e895975a1a894b0384cbbe37f6',
        'a3f41dccc0f67f37e4210051d1c39a29d473c841cfc32fe574135bac890db91d',
        'dc0b4584ab2e4ddbf888425c076c61b736e7356a015250db7d307e6f1a8188ff',
      ],
      sizes: const [652916830, 7257753, 1735862, 8952],
    ),
    OfflineModelCatalog.parakeetTdt110mEnInt8.modelId: _BundleSpec(
      OfflineModelCatalog.parakeetTdt110mEnInt8.source,
      'nemo_transducer',
      const ['encoder.int8.onnx', 'decoder.int8.onnx', 'joiner.int8.onnx', 'tokens.txt'],
      const [
        '0f35509ddeb9b39002fb077d979a9fe74f06eb0bc4dd5c34f512f82e5111d657',
        'f7c331c5504c2e593c76ed22b728e3f554af6c4a383dde862e719ced08b1da19',
        'bf7dff69e9f2cdbe9943d70da358f38b361c115ba0105bae7e908e0d6ec782f6',
        '450e56bd2f036fe5b6aa821865838cc5aa9d8b0106134ce9a9ba0664abe6cd10',
      ],
      sizes: const [131113202, 3955863, 1411403, 9953],
    ),
    OfflineModelCatalog.hyMt15_18bQ4Km.modelId: _BundleSpec(
      OfflineModelCatalog.hyMt15_18bQ4Km.source,
      'gguf_hymt',
      const ['HY-MT1.5-1.8B-Q4_K_M.gguf'],
      const ['4383ac0c3c8e476de98ff979c2a3f069f8c4fb385e7860cf2d28da896cc477c7'],
      sizes: const [1133080512],
      chinaBaseUrl: 'https://www.modelscope.cn/models/Tencent-Hunyuan/HY-MT1.5-1.8B-GGUF/resolve/master/',
      globalBaseUrl: 'https://huggingface.co/tencent/HY-MT1.5-1.8B-GGUF/resolve/main/',
    ),
    OfflineModelCatalog.streamingZipformerEnKroko.modelId: _BundleSpec(
      OfflineModelCatalog.streamingZipformerEnKroko.source,
      'zipformer2',
      const ['encoder.onnx', 'decoder.onnx', 'joiner.onnx', 'tokens.txt'],
      const [
        'd4881c57449d581e0770fd53fa66c2fdc6cd167d92ece7c715e603defc96d9d4',
        '455ba38466fce8d5a57e7db68a323b684079ca4d9e1dd93a740d9b2429aae3b1',
        'd406f616736350e2a7df3e39398b78eb2fc1a2ca6973a19d3853fa3227e25b52',
        '396dbeb5f4858875690716084f54e90d339679d0ba3e6b5b584f3d7589254d2d',
      ],
    ),
    OfflineModelCatalog.streamingZipformerZh2025.modelId: _BundleSpec(
      OfflineModelCatalog.streamingZipformerZh2025.source,
      'zipformer2',
      const ['encoder.int8.onnx', 'decoder.onnx', 'joiner.int8.onnx', 'tokens.txt'],
      const [
        '5ac51e27981bb4dab01bb9be4958453ba50c3b61c063ddda0eab23fd3671aa4f',
        '06522ad63cec0fdf6809f4e1db9bb4f7d710c34582e3b35db62ac60eccafac7e',
        'b34584dc6f561089e1d747fedebb3765f2caa72c927ef54d7ca55e5ae40a814b',
        '6193c7ea1c96d0d9a1e9652789b40d13a8a913b434a5451e93158f5a09fd6652',
      ],
      sizes: const [161141793, 5165083, 1033416, 20628],
    ),
    OfflineModelCatalog.streamingZipformerKo2024.modelId: _BundleSpec(
      OfflineModelCatalog.streamingZipformerKo2024.source,
      'zipformer',
      _legacyFiles,
      const [
        '8d0b1aa24fbedd4e3948564ab7facd151b8ce9b0c48fc987c541de2de3af5697',
        '68ea197936aabd249f38b53a87c775422bca64428ad4427d0e6e8092593e71fb',
        '128b80a66a1f718488af8560f9d15895109b99ff3e573f0a0130e03774ef1ced',
        '016bdf0965029263b7ad01b742366ee542ef0bef38261510e8176ff6f2e9e668',
      ],
      sizes: const [126968852, 2844692, 2581421, 60246],
    ),
    OfflineModelCatalog.streamingZipformerMultilingual8.modelId: _BundleSpec(
      OfflineModelCatalog.streamingZipformerMultilingual8.source,
      'zipformer2',
      const [
        'encoder-epoch-75-avg-11-chunk-16-left-128.int8.onnx',
        'decoder-epoch-75-avg-11-chunk-16-left-128.onnx',
        'joiner-epoch-75-avg-11-chunk-16-left-128.int8.onnx',
        'tokens.txt',
      ],
      const [
        'f9001ed7a9e46d0294438c1a30cd7c72d1cc4bdd4e7880edbcda36f67081e32e',
        '7ebc63f34b21c8efb4a41a5a2eee7fe1448829ce0230ecc5369e67fc14d90d48',
        'db88e3172323551abaa99b91b18fb422a27ea4a834fd0db10389f9478816f917',
        '784f24950f6bcce1b0021035632dd60fd4617ecd8ca0581ab57d7b39d77ba5ab',
      ],
    ),
    OfflineModelCatalog.streamingZipformerEn20m.modelId: _BundleSpec(
      OfflineModelCatalog.streamingZipformerEn20m.source,
      'zipformer',
      _legacyFiles,
      const [
        '3810755ce7c3ab26b42a8bcf39d191308fa27fb0f53358823ba46141d03b7eb3',
        '21e2a2acd961b3ac72f55be2f10f1a285e1b0b0ba010d7c0b6eab141411b163c',
        'e085d73b593cf9b0707f370dbd656d58327d3fe36d80d849202ef81df02cb01e',
        '49e3c2646595fd907228b3c6787069658f67b17377c60aeb8619c4551b2316fb',
      ],
    ),
    OfflineModelCatalog.streamingZipformerInt8.modelId: _BundleSpec(
      OfflineModelCatalog.streamingZipformerInt8.source,
      'zipformer',
      _legacyFiles,
      const [
        '8fa764187a261844f859d7143ebaa563af5d10adfece4c18a8f414c88cba2a9b',
        '1a70c593d71e53f023f5f55b0b4cfff5055abb786ee3992e5f63dc2e273cc4fa',
        '1ed689c5ed19dbaa725d9d191bb4822b5f4855a39e1ffd28cbc1f340d25b2ee0',
        'a8e0e4ec53810e433789b54a5c0134a7eaa2ffca595a6334d54c00da858841d3',
      ],
    ),
  };

  /// Pinned component digests in encoder, decoder, joiner and vocabulary order.
  @visibleForTesting
  static List<String> bundleChecksums(String modelId) => _bundles[modelId]?.hashes ?? const [];

  final _active = <String, _Transfer>{};
  final _writing = <String>{};

  /// Single-file URL or first (encoder/gguf) URL for a managed offline package.
  Uri downloadUriFor(OfflineModelManifest spec) {
    final host = useChinaMirror ? 'hf-mirror.com' : 'huggingface.co';
    final bundle = _bundles[spec.modelId];
    if (bundle != null) {
      final customBase = useChinaMirror ? bundle.chinaBaseUrl : bundle.globalBaseUrl;
      if (customBase != null && customBase.isNotEmpty) {
        return Uri.parse(customBase).resolve(bundle.files.first);
      }
      return Uri.https(host, '/${bundle.repo}/resolve/main/${bundle.files.first}');
    }
    final path = switch (spec.modelId) {
      'marian-mt-ja-zh-int8' => 'Xenova/opus-mt-ja-en/resolve/main/onnx/encoder_model_quantized.onnx',
      'marian-mt-en-zh-int8' => 'Xenova/opus-mt-en-zh/resolve/main/onnx/encoder_model_quantized.onnx',
      'marian-mt-ko-zh-int8' => 'Xenova/opus-mt-ko-en/resolve/main/onnx/encoder_model_quantized.onnx',
      _ => 'onnx-community/silero-vad/resolve/main/onnx/model.onnx',
    };
    return Uri.https(host, '/$path');
  }

  String _base(String id) {
    if (!RegExp(r'^[a-zA-Z0-9_-][a-zA-Z0-9_.-]*$').hasMatch(id)) throw ArgumentError.value(id, 'modelId');
    return '${rootDir.path}${Platform.pathSeparator}$id';
  }

  /// Legacy single-file location, including for previously downloaded ASR encoders.
  File fileFor(String modelId) => File('${_base(modelId)}.bin');

  /// Returns only complete, committed bundles.
  Directory? installedBundleDir(String modelId) {
    final bundle = _bundles[modelId];
    if (bundle == null) return null;
    final dir = Directory(_base(modelId));
    if (!File('${dir.path}/.ready').existsSync()) return null;
    for (final name in bundle.files) {
      final file = File('${dir.path}/$name');
      if (!file.existsSync() || file.lengthSync() == 0) return null;
    }
    return dir;
  }

  /// Resolves verified ASR model paths (4-file Transducer/Zipformer OR 2-file SenseVoice), never a partial set.
  ({String encoder, String decoder, String joiner, String tokens, String modelType})? resolveZipformerBundle(
    String modelId,
  ) {
    final bundle = _bundles[modelId];
    if (bundle == null) return null;
    final dir = installedBundleDir(modelId);
    if (dir == null) return null;
    String path(int index) => '${dir.absolute.path}/${bundle.files[index]}';
    if (bundle.modelType == 'sense_voice' && bundle.files.length >= 2) {
      return (encoder: path(0), decoder: '', joiner: '', tokens: path(1), modelType: bundle.modelType);
    }
    if (bundle.files.length < 4) return null;
    return (encoder: path(0), decoder: path(1), joiner: path(2), tokens: path(3), modelType: bundle.modelType);
  }

  /// Resolves the verified `.gguf` model path for a committed single-file GGUF translation bundle.
  String? resolveGgufModelPath(String modelId) {
    final bundle = _bundles[modelId];
    if (bundle == null || bundle.files.length != 1 || !bundle.files.first.endsWith('.gguf')) return null;
    final dir = installedBundleDir(modelId);
    if (dir == null) return null;
    return '${dir.absolute.path}/${bundle.files.first}';
  }

  int _bundleBytes(String id, Directory dir) =>
      _bundles[id]!.files.fold(0, (sum, name) => sum + File('${dir.path}/$name').lengthSync());

  /// Returns the committed bundle SHA-256 fingerprint for [modelId], or null if not installed.
  String? installedBundleFingerprint(String modelId) {
    final dir = installedBundleDir(modelId);
    if (dir == null) return null;
    final ready = File('${dir.path}/.ready');
    if (!ready.existsSync()) return null;
    try {
      final hash = ready.readAsStringSync().trim();
      return hash.isNotEmpty ? hash : null;
    } on Object {
      return null;
    }
  }

  /// Scans installed runnable ASR bundles. Legacy standalone encoders cannot run ASR.
  Future<Map<String, OfflinePackStatus>> scanAll({
    List<OfflineModelManifest> catalog = OfflineModelCatalog.runnableAsrModels,
  }) async {
    final result = <String, OfflinePackStatus>{};
    for (final spec in catalog) {
      final dir = installedBundleDir(spec.modelId);
      final file = fileFor(spec.modelId);
      final single = !_bundles.containsKey(spec.modelId) && file.existsSync();
      final bytes = dir != null ? _bundleBytes(spec.modelId, dir) : (single ? file.lengthSync() : 0);
      result[spec.modelId] = OfflinePackStatus(
        spec: spec,
        state: bytes > 0 ? OfflinePackInstallState.installed : OfflinePackInstallState.notInstalled,
        downloadedBytes: bytes,
        totalBytes: bytes > 0 ? bytes : spec.downloadBytes,
        installedPath: bytes > 0 ? dir?.path ?? file.path : null,
      );
    }
    return result;
  }

  /// Recursively counts standalone binaries and committed bundle contents.
  Future<int> totalDiskBytes() async {
    if (!rootDir.existsSync()) return 0;
    var total = 0;
    await for (final entry in rootDir.list(recursive: true, followLinks: false)) {
      if (entry is File && entry.path.endsWith('.bin') && entry.existsSync()) total += entry.lengthSync();
    }
    for (final id in _bundles.keys) {
      if (installedBundleDir(id) case final dir?) total += _bundleBytes(id, dir);
    }
    return total;
  }

  /// Reclaims abandoned partial files only, excluding current writes and links.
  Future<int> clearTempCache() async {
    if (!rootDir.existsSync()) return 0;
    var bytes = 0;
    await for (final file in rootDir.list(recursive: true, followLinks: false)) {
      if (file is! File || !file.path.endsWith('.part') || _writing.contains(file.absolute.path)) continue;
      if (!file.existsSync()) continue;
      final size = file.lengthSync();
      file.deleteSync();
      bytes += size;
    }
    return bytes;
  }

  /// Aborts open sockets as well as pending commits.
  void cancelDownload(String modelId) => _active[modelId]?.cancel();

  /// Downloads into sibling partials. For bundles [overrideUri] is the directory
  /// URL and [expectedSha256] hashes the concatenated binary component digests.
  Future<({OfflinePackStatus status, String sha256Hex})> download(
    OfflineModelManifest spec, {
    Uri? overrideUri,
    String? expectedSha256,
    void Function(OfflinePackStatus progress)? onProgress,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final id = spec.modelId;
    final base = _base(id);
    if (_active.containsKey(id)) throw StateError('模型正在下载');
    final bundle = _bundles[id];
    if (bundle == null) {
      throw UnsupportedError('模型 $id 当前版本无本地推理运行时支持，已禁止下载');
    }
    final stage = Directory('$base.staging');
    final transfer = _active[id] = _Transfer(timeout, proxyResolver: proxyResolver);
    final parts = <File>[];
    var received = 0;
    final total = spec.installedBytes;
    final timer = Stopwatch()..start();
    try {
      rootDir.createSync(recursive: true);
      stage.createSync();
      final uri = overrideUri ?? downloadUriFor(spec);
      final digests = <Digest>[];
      for (final (index, name) in bundle.files.indexed) {
        final file = File('${stage.path}${Platform.pathSeparator}$name');
        final part = File('${file.path}.part');
        parts.add(part);
        _writing.add(part.absolute.path);
        final source = uri.resolve(name);
        final digest = await transfer.fetch(source, part, (size, _) {
          received += size;
          if (timer.elapsedMilliseconds < 120) return;
          timer.reset();
          onProgress?.call(
            OfflinePackStatus(
              spec: spec,
              state: OfflinePackInstallState.downloading,
              downloadedBytes: received,
              totalBytes: total,
            ),
          );
        });
        final size = bundle.sizes?[index];
        if (overrideUri == null && size != null && part.lengthSync() != size) {
          throw FormatException('$name size mismatch');
        }
        if (overrideUri == null && digest.toString() != bundle.hashes[index]) {
          throw FormatException('$name SHA-256 校验失败');
        }
        digests.add(digest);
      }
      final hash = sha256.convert([for (final d in digests) ...d.bytes]).toString();
      final expected = expectedSha256 ?? spec.sha256;
      if (expected.isNotEmpty && hash != expected.toLowerCase()) throw const FormatException('模型 SHA-256 校验失败');
      transfer.check();
      for (final part in parts) {
        part.renameSync(part.path.substring(0, part.path.length - 5));
      }
      _activate(stage, Directory(base), hash);
      final done = OfflinePackStatus(
        spec: spec,
        state: OfflinePackInstallState.installed,
        downloadedBytes: received,
        totalBytes: received,
        installedPath: base,
      );
      onProgress?.call(done);
      return (status: done, sha256Hex: hash);
    } on Object catch (error) {
      onProgress?.call(OfflinePackStatus(spec: spec, state: OfflinePackInstallState.failed, error: error.toString()));
      rethrow;
    } finally {
      try {
        for (final part in parts) {
          _writing.remove(part.absolute.path);
          if (part.existsSync()) part.deleteSync();
        }
        if (stage.existsSync()) stage.deleteSync(recursive: true);
      } finally {
        _active.remove(id);
        transfer.close();
      }
    }
  }

  void _activate(Directory stage, Directory target, String hash) {
    File('${stage.path}/.ready').writeAsStringSync(hash, flush: true);
    final old = Directory('${target.path}.previous');
    if (old.existsSync()) old.deleteSync(recursive: true);
    if (target.existsSync()) target.renameSync(old.path);
    try {
      stage.renameSync(target.path);
    } on Object {
      if (old.existsSync()) old.renameSync(target.path);
      rethrow;
    }
    if (old.existsSync()) old.deleteSync(recursive: true);
  }

  /// Deletes the standalone model, its partial and any corresponding bundle.
  Future<void> delete(String modelId) async {
    final transfer = _active[modelId];
    if (transfer != null) {
      transfer.cancel();
      await transfer.done.future;
    }
    final file = fileFor(modelId);
    for (final f in [file, File('${file.path}.part')]) {
      if (f.existsSync()) f.deleteSync();
    }
    if (!_bundles.containsKey(modelId)) return;
    for (final suffix in ['', '.staging', '.previous']) {
      final dir = Directory('${_base(modelId)}$suffix');
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  }
}

final class _Transfer {
  new(this.timeout, {String Function(Uri uri)? proxyResolver}) : client = HttpClient()..connectionTimeout = timeout {
    if (proxyResolver != null) {
      client.findProxy = proxyResolver;
    }
  }
  final Duration timeout;
  final HttpClient client;
  final done = Completer<void>();
  bool cancelled = false;

  void check() {
    if (cancelled) throw const FormatException('已取消下载');
  }

  void cancel() {
    cancelled = true;
    client.close(force: true);
  }

  void close() {
    client.close(force: true);
    done.complete();
  }

  Future<Digest> fetch(Uri uri, File part, void Function(int, int) progress) async {
    check();
    var current = uri;
    HttpClientResponse? res;
    for (var hop = 0; hop < 10; hop++) {
      check();
      final req = await client.getUrl(current).timeout(timeout);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader, 'PureLive/6.1');
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final next = await req.close().timeout(timeout);
      final code = next.statusCode;
      if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
        final loc = next.headers.value(HttpHeaders.locationHeader);
        await next.drain<void>().timeout(timeout);
        if (loc == null || loc.trim().isEmpty) {
          throw HttpException('模型源重定向缺少 Location (HTTP $code)', uri: current);
        }
        current = current.resolve(loc.trim());
        continue;
      }
      res = next;
      break;
    }
    final response = res;
    if (response == null) {
      throw HttpException('模型源重定向次数过多', uri: current);
    }
    if (response.statusCode != HttpStatus.ok) throw HttpException('模型源返回 HTTP ${response.statusCode}', uri: current);
    final result = _SingleDigestSink();
    final input = sha256.startChunkedConversion(result);
    final sink = part.openWrite();
    var bytes = 0;
    try {
      await sink.addStream(
        response.timeout(timeout).map((chunk) {
          check();
          bytes += chunk.length;
          input.add(chunk);
          progress(chunk.length, response.contentLength);
          return chunk;
        }),
      );
      input.close();
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (bytes == 0 || (response.contentLength >= 0 && bytes != response.contentLength)) {
      throw const FormatException('下载内容为空或不完整');
    }
    return result.value;
  }
}

final class _SingleDigestSink implements Sink<Digest> {
  Digest? _value;

  Digest get value => _value!;

  @override
  void add(Digest data) => _value = data;

  @override
  void close() {}
}
