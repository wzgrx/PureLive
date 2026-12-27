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

  static const _names = [
    'encoder-epoch-99-avg-1.int8.onnx',
    'decoder-epoch-99-avg-1.int8.onnx',
    'joiner-epoch-99-avg-1.int8.onnx',
    'tokens.txt',
  ];

  // In _names order. Pin both the upstream LFS objects and the raw vocabulary,
  // so a mirror returning an HTML error with HTTP 200 cannot activate a pack.
  static const _checksums = {
    'streaming-zipformer-en-20m': [
      '3810755ce7c3ab26b42a8bcf39d191308fa27fb0f53358823ba46141d03b7eb3',
      '21e2a2acd961b3ac72f55be2f10f1a285e1b0b0ba010d7c0b6eab141411b163c',
      'e085d73b593cf9b0707f370dbd656d58327d3fe36d80d849202ef81df02cb01e',
      '49e3c2646595fd907228b3c6787069658f67b17377c60aeb8619c4551b2316fb',
    ],
    'streaming-zipformer-int8': [
      '8fa764187a261844f859d7143ebaa563af5d10adfece4c18a8f414c88cba2a9b',
      '1a70c593d71e53f023f5f55b0b4cfff5055abb786ee3992e5f63dc2e273cc4fa',
      '1ed689c5ed19dbaa725d9d191bb4822b5f4855a39e1ffd28cbc1f340d25b2ee0',
      'a8e0e4ec53810e433789b54a5c0134a7eaa2ffca595a6334d54c00da858841d3',
    ],
  };
  final _active = <String, _Transfer>{};
  final _writing = <String>{};

  /// Single-file URL or first (encoder) URL for a Zipformer package.
  Uri downloadUriFor(OfflineModelManifest spec) {
    final host = useChinaMirror ? 'hf-mirror.com' : 'huggingface.co';
    if (_checksums.containsKey(spec.modelId)) {
      final repo = switch (spec.modelId) {
        'streaming-zipformer-en-20m' => 'csukuangfj/sherpa-onnx-streaming-zipformer-en-20M-2023-02-17',
        'streaming-zipformer-int8' => 'csukuangfj/sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20',
        _ => spec.source,
      };
      return Uri.https(host, '/$repo/resolve/main/${_names.first}');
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
    if (!_checksums.containsKey(modelId)) return null;
    final dir = Directory(_base(modelId));
    if (!File('${dir.path}/.ready').existsSync()) return null;
    for (final name in _names) {
      final file = File('${dir.path}/$name');
      if (!file.existsSync() || file.lengthSync() == 0) return null;
    }
    return dir;
  }

  /// Resolves all four absolute paths together, never a partial set.
  ({String encoder, String decoder, String joiner, String tokens})? resolveZipformerBundle(String modelId) {
    final dir = installedBundleDir(modelId);
    if (dir == null) return null;
    String path(int index) => '${dir.absolute.path}/${_names[index]}';
    return (encoder: path(0), decoder: path(1), joiner: path(2), tokens: path(3));
  }

  int _bundleBytes(Directory dir) => _names.fold(0, (sum, name) => sum + File('${dir.path}/$name').lengthSync());

  /// Scans installed packages. A legacy standalone encoder cannot run ASR.
  Future<Map<String, OfflinePackStatus>> scanAll({
    List<OfflineModelManifest> catalog = OfflineModelCatalog.pureLiveAiModels,
  }) async {
    final result = <String, OfflinePackStatus>{};
    for (final spec in catalog) {
      final dir = installedBundleDir(spec.modelId);
      final file = fileFor(spec.modelId);
      final single = !_checksums.containsKey(spec.modelId) && file.existsSync();
      final bytes = dir != null ? _bundleBytes(dir) : (single ? file.lengthSync() : 0);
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
    for (final id in _checksums.keys) {
      if (installedBundleDir(id) case final dir?) total += _bundleBytes(dir);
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
    final hashes = _checksums[id];
    final bundle = hashes != null;
    final stage = Directory('$base.staging');
    final target = fileFor(id);
    final transfer = _active[id] = _Transfer(timeout, proxyResolver: proxyResolver);
    final parts = <File>[];
    var received = 0;
    var total = bundle ? spec.installedBytes : spec.downloadBytes;
    final timer = Stopwatch()..start();
    try {
      rootDir.createSync(recursive: true);
      if (bundle) stage.createSync();
      final uri = overrideUri ?? downloadUriFor(spec);
      final digests = <Digest>[];
      final paths = bundle ? _names : [target.uri.pathSegments.last];
      for (final (index, name) in paths.indexed) {
        final file = bundle ? File('${stage.path}${Platform.pathSeparator}$name') : target;
        final part = File('${file.path}.part');
        parts.add(part);
        _writing.add(part.absolute.path);
        final source = bundle ? uri.resolve(name) : uri;
        final digest = await transfer.fetch(source, part, (size, length) {
          received += size;
          if (!bundle && length > 0) total = length;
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
        if (overrideUri == null && hashes != null && digest.toString() != hashes[index]) {
          throw FormatException('$name SHA-256 校验失败');
        }
        digests.add(digest);
      }
      final hash = (bundle ? sha256.convert([for (final d in digests) ...d.bytes]) : digests.single).toString();
      final expected = expectedSha256 ?? spec.sha256;
      if (expected.isNotEmpty && hash != expected.toLowerCase()) throw const FormatException('模型 SHA-256 校验失败');
      transfer.check();
      for (final part in parts) {
        part.renameSync(part.path.substring(0, part.path.length - 5));
      }
      if (bundle) _activate(stage, Directory(base), hash);
      final done = OfflinePackStatus(
        spec: spec,
        state: OfflinePackInstallState.installed,
        downloadedBytes: received,
        totalBytes: received,
        installedPath: bundle ? base : target.path,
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
        if (bundle && stage.existsSync()) stage.deleteSync(recursive: true);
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
    if (!_checksums.containsKey(modelId)) return;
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
        await next.drain<void>();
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
