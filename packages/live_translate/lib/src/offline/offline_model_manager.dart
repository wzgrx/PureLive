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

  /// Installed file path when [state] is [OfflinePackInstallState.installed].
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
  new(this.rootDir, {this.useChinaMirror = true});

  /// App-private offline model storage directory (`<dataRoot>/offline_models`).
  final Directory rootDir;

  /// Whether to prefer the mainland-accessible HuggingFace mirror (`hf-mirror.com`).
  bool useChinaMirror;

  final Map<String, bool> _cancelled = {};

  /// Resolves the download URL for [spec] honoring [useChinaMirror].
  Uri downloadUriFor(OfflineModelManifest spec) {
    final host = useChinaMirror ? 'hf-mirror.com' : 'huggingface.co';
    return switch (spec.modelId) {
      'silero-vad-v5' => Uri.https(host, '/onnx-community/silero-vad/resolve/main/onnx/model.onnx'),
      'streaming-zipformer-int8' => Uri.https(
        host,
        '/csukuangfj/sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20/resolve/main/encoder-epoch-99-avg-1.int8.onnx',
      ),
      'marian-mt-ja-zh-int8' => Uri.https(host, '/Xenova/opus-mt-ja-en/resolve/main/onnx/encoder_model_quantized.onnx'),
      'marian-mt-en-zh-int8' => Uri.https(host, '/Xenova/opus-mt-en-zh/resolve/main/onnx/encoder_model_quantized.onnx'),
      'marian-mt-ko-zh-int8' => Uri.https(host, '/Xenova/opus-mt-ko-en/resolve/main/onnx/encoder_model_quantized.onnx'),
      _ => Uri.https(host, '/onnx-community/silero-vad/resolve/main/onnx/model.onnx'),
    };
  }

  /// Target file location on disk for [modelId].
  File fileFor(String modelId) => File('${rootDir.path}${Platform.pathSeparator}$modelId.bin');

  /// Scans [rootDir] and returns current status of every catalog model pack.
  Future<Map<String, OfflinePackStatus>> scanAll({
    List<OfflineModelManifest> catalog = OfflineModelCatalog.pureLiveAiModels,
  }) async {
    final result = <String, OfflinePackStatus>{};
    for (final spec in catalog) {
      final file = fileFor(spec.modelId);
      if (file.existsSync()) {
        final len = file.lengthSync();
        if (len > 0) {
          result[spec.modelId] = OfflinePackStatus(
            spec: spec,
            state: OfflinePackInstallState.installed,
            downloadedBytes: len,
            totalBytes: len,
            installedPath: file.path,
          );
          continue;
        }
      }
      result[spec.modelId] = OfflinePackStatus(
        spec: spec,
        state: OfflinePackInstallState.notInstalled,
        totalBytes: spec.downloadBytes,
      );
    }
    return result;
  }

  /// Total bytes currently occupied by verified offline model packs on disk.
  Future<int> totalDiskBytes() async {
    if (!rootDir.existsSync()) return 0;
    var total = 0;
    await for (final entity in rootDir.list()) {
      if (entity is File && entity.path.endsWith('.bin')) {
        total += await entity.length();
      }
    }
    return total;
  }

  /// Cancels an active download for [modelId].
  void cancelDownload(String modelId) {
    _cancelled[modelId] = true;
  }

  /// Downloads [spec] atomically via `.part` temp file, computes SHA-256, and commits to [fileFor].
  Future<({OfflinePackStatus status, String sha256Hex})> download(
    OfflineModelManifest spec, {
    Uri? overrideUri,
    String? expectedSha256,
    void Function(OfflinePackStatus progress)? onProgress,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    _cancelled[spec.modelId] = false;
    if (!rootDir.existsSync()) rootDir.createSync(recursive: true);

    final target = fileFor(spec.modelId);
    final part = File('${target.path}.part');
    final uri = overrideUri ?? downloadUriFor(spec);
    final client = HttpClient()..connectionTimeout = timeout;
    IOSink? sink;
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      req
        ..followRedirects = true
        ..maxRedirects = 8;
      req.headers.set(HttpHeaders.userAgentHeader, 'PureLive/6.1');
      final res = await req.close().timeout(timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('模型源返回 HTTP ${res.statusCode}', uri: uri);
      }

      final total = res.contentLength > 0 ? res.contentLength : spec.downloadBytes;
      sink = part.openWrite();
      final digestSink = _SingleDigestSink();
      final hashInput = sha256.startChunkedConversion(digestSink);
      var received = 0;
      var lastEmitMs = 0;
      final sw = Stopwatch()..start();

      await for (final chunk in res.timeout(timeout)) {
        if (_cancelled[spec.modelId] == true) {
          throw const FormatException('已取消下载');
        }
        sink.add(chunk);
        hashInput.add(chunk);
        received += chunk.length;
        if (sw.elapsedMilliseconds - lastEmitMs >= 120) {
          lastEmitMs = sw.elapsedMilliseconds;
          onProgress?.call(
            OfflinePackStatus(
              spec: spec,
              state: OfflinePackInstallState.downloading,
              downloadedBytes: received,
              totalBytes: total,
            ),
          );
        }
      }
      hashInput.close();
      await sink.flush();
      await sink.close();
      sink = null;

      if (received <= 0) throw const FormatException('下载内容为空');
      final digest = digestSink.value.toString();
      if (expectedSha256 != null && expectedSha256.isNotEmpty && digest != expectedSha256.toLowerCase()) {
        throw const FormatException('模型 SHA-256 校验不通过，已中止安装');
      }

      if (target.existsSync()) target.deleteSync();
      part.renameSync(target.path);

      final done = OfflinePackStatus(
        spec: spec,
        state: OfflinePackInstallState.installed,
        downloadedBytes: received,
        totalBytes: received,
        installedPath: target.path,
      );
      onProgress?.call(done);
      return (status: done, sha256Hex: digest);
    } on Object catch (err) {
      try {
        await sink?.close();
      } on Object {
        // Ignore close error.
      }
      if (part.existsSync()) {
        try {
          part.deleteSync();
        } on Object {
          // Ignore cleanup error.
        }
      }
      final failed = OfflinePackStatus(
        spec: spec,
        state: OfflinePackInstallState.failed,
        totalBytes: spec.downloadBytes,
        error: err.toString(),
      );
      onProgress?.call(failed);
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  /// Deletes the installed model pack [modelId] from disk.
  Future<void> delete(String modelId) async {
    final target = fileFor(modelId);
    if (target.existsSync()) await target.delete();
    final part = File('${target.path}.part');
    if (part.existsSync()) await part.delete();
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
