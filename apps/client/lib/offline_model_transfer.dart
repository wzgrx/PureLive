part of 'translation_host.dart';

const _maxWeightSize = OfflineModelRelease.maxBytes;
final _modelName = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,95}$');

Future<bool> _plainDirectory(Directory directory) async =>
    await FileSystemEntity.type(directory.path, followLinks: false) ==
        FileSystemEntityType.directory;

Future<String> _modelDigest(File file) {
  final path = file.path;
  return Isolate.run(() async => (await sha256.bind(File(path).openRead()).single).toString());
}

/// One transfer owns one request. Pause closes the socket and retains a prefix.
/// The whole file must match the catalog digest before installation.
final class OfflineModelTransfer {
  OfflineModelTransfer({this.onProgress, this.onVerify});
  final void Function(int bytes)? onProgress;
  final void Function(int bytes)? onVerify;
  final _elapsed = Stopwatch()..start();
  HttpClient? _client;
  bool _paused = false;
  bool get paused => _paused;
  int _bytes = 0;
  int get bytes => _bytes;
  void pause() {
    _paused = true;
    _client?.close(force: true);
  }
  void _report(int bytes) {
    _bytes = bytes;
    if (!_paused && _elapsed.elapsedMilliseconds >= 200) {
      _elapsed.reset();
      onProgress?.call(bytes);
    }
  }
  void _verify(int bytes) {
    _bytes = bytes;
    if (!_paused) onVerify?.call(bytes);
  }
}

/// Validates one pinned artifact. A prefix is never promoted by itself.
Future<bool> _receiveModelFile({
  required HttpClient client,
  required Uri uri,
  required File partialWeight,
  required int authBytes,
  required String authSha,
  required OfflineModelTransfer? transfer,
  int completed = 0,
  bool metadata = false,
  bool last = true,
}) async {
  if (transfer?.paused == true) return false;
  var offset = await partialWeight.exists() ? await partialWeight.length() : 0;
  if (offset > 0 && (authBytes == 0 || offset > authBytes)) {
    await partialWeight.delete();
    offset = 0;
  }
  if (offset == 0 || offset != authBytes) {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    request.headers.set('Accept-Encoding', 'identity');
    if (offset > 0) request.headers.set('Range', 'bytes=$offset-');
    final response = await request.close().timeout(const Duration(seconds: 30));
    final end = authBytes - 1;
    if (offset > 0 && response.statusCode == 416) {
      // A stale partial must not pin the transfer in a failing retry loop.
      await partialWeight.delete();
      return false;
    }
    if (response.statusCode == HttpStatus.ok) {
      offset = 0; // A server ignoring Range must replace the prefix.
    } else if (response.statusCode != HttpStatus.partialContent || offset == 0 ||
        response.headers.value('content-range') != 'bytes $offset-$end/$authBytes') {
      return false;
    }
    final mime = (response.headers.contentType?.mimeType ?? '').toLowerCase();
    if (mime.contains('html') || mime.contains('xml') ||
        (!metadata && (mime.startsWith('text/') || mime.contains('json'))) ||
        (response.headers.value('content-encoding') ?? 'identity') != 'identity') {
      return false;
    }
    final limit = authBytes > 0 ? authBytes : _maxWeightSize;
    final length = response.contentLength;
    if (length == 0 || length > limit - offset ||
        (length > 0 && authBytes > 0 && length != authBytes - offset)) {
      return false;
    }
    if (transfer?.paused == true) return false;
    final file = await partialWeight.open(mode: offset == 0 ? FileMode.write : FileMode.append);
    try {
      transfer?._report(completed + offset);
      await for (final chunk in response.timeout(const Duration(seconds: 25))) {
        if (transfer?.paused == true) return false;
        if (offset + chunk.length > limit) throw const FormatException('Oversize model');
        await file.writeFrom(chunk);
        offset += chunk.length;
        transfer?._report(completed + offset);
      }
      await file.flush();
    } finally {
      await file.close();
    }
  }
  if (transfer?.paused == true) return false;
  if (offset <= 0 || (authBytes > 0 && offset != authBytes)) {
    throw const FormatException('Incomplete model');
  }
  if (last) transfer?._verify(completed + offset);
  if (await _modelDigest(partialWeight) != authSha) {
    await partialWeight.delete();
    return false;
  }
  if (transfer?.paused == true) return false;
  return true;
}

/// Production offline model installer for the PureLive AI edition (P1-6 / P1-12).
/// Streams weights from a configured HTTPS model mirror/manifest into `.partial`
/// files, enforces authoritative SHA-256 verification (NEVER self-hashes an
/// unverified body!), rejects HTML/text error responses and size mismatches,
/// writes `manifest.json`, and atomically commits.
Future<bool> installOfflineModelFromManifest(
  OfflineModelItem item,
  Directory targetDir, {
  Library? settings,
  OfflineModelManifest? manifest,
  String? expectedSha256,
  int? expectedBytes,
  OfflineModelTransfer? transfer,
  bool allowInsecureLoopbackForTest = false,
}) async {
  if (!_modelName.hasMatch(item.id) || transfer?.paused == true ||
      (manifest != null && manifest.modelId != item.id)) return false;
  // P1-6: Require an authoritative 64-hex expected SHA-256 from catalog/caller!
  final resolvedManifest =
      manifest ??
      (settings != null
          ? TranslationPreferences.fromLibrary(settings).offlineCatalog
                .where((m) => m.modelId == item.id)
                .firstOrNull
          : null);
  final rawUrl = (resolvedManifest?.source ?? item.subtitle).trim();
  final uri = Uri.tryParse(rawUrl);
  final isAllowedLoopbackHttp =
      allowInsecureLoopbackForTest &&
      uri != null &&
      uri.scheme == 'http' &&
      (uri.host == '127.0.0.1' || uri.host == 'localhost');
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
      uri.hasFragment || (uri.scheme != 'https' && !isAllowedLoopbackHttp)) {
    return false;
  }

  final authSha = (expectedSha256 ?? resolvedManifest?.sha256 ?? '')
      .trim()
      .toLowerCase();
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(authSha)) {
    return false;
  }
  final authBytes = expectedBytes ?? resolvedManifest?.downloadBytes ?? 0;

  if (authBytes < 0 || authBytes > _maxWeightSize) return false;
  final client = HttpClient()
    ..autoUncompress = false
    ..connectionTimeout = const Duration(seconds: 15);
  transfer?._client = client;
  final partialWeight = File(
    '${targetDir.path}${Platform.pathSeparator}${item.id}.onnx.partial',
  );
  final finalWeight = File(
    '${targetDir.path}${Platform.pathSeparator}${item.id}.onnx',
  );
  final partialManifest = File(
    '${targetDir.path}${Platform.pathSeparator}manifest.json.partial',
  );
  final finalManifest = File(
    '${targetDir.path}${Platform.pathSeparator}manifest.json',
  );
  final backupWeight = File('${finalWeight.path}.bak');
  var backedUpWeight = false;
  var committedWeight = false;
  try {
    await targetDir.create(recursive: true);
    if (!await _plainDirectory(targetDir)) return false;
    for (final file in [partialWeight, partialManifest, finalWeight, finalManifest, backupWeight]) {
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type != FileSystemEntityType.notFound && type != FileSystemEntityType.file) {
        return false;
      }
    }
    if (!await _receiveModelFile(
      client: client, uri: uri, partialWeight: partialWeight,
      authBytes: authBytes, authSha: authSha, transfer: transfer,
    )) return false;
    final manifestJson = jsonEncode({
      'modelId': item.id,
      'files': [
        {'name': '${item.id}.onnx', 'sha256': authSha},
      ],
    });
    await partialManifest.writeAsString(manifestJson, flush: true);
    if (transfer?.paused == true) throw const FormatException('Model install paused');
    // P1-6: Preserve any pre-existing healthy `finalWeight` in `.bak` across dual-rename
    // so a failed manifest commit restores the previous installation cleanly!
    if (await finalWeight.exists()) {
      if (await backupWeight.exists()) await backupWeight.delete();
      await finalWeight.rename(backupWeight.path);
      backedUpWeight = true;
    }
    await partialWeight.rename(finalWeight.path);
    committedWeight = true;
    await partialManifest.rename(finalManifest.path);
    if (backedUpWeight && await backupWeight.exists()) {
      try {
        await backupWeight.delete();
      } catch (_) {}
    }
    return true;
  } catch (_) {
    try {
      if (committedWeight && await finalWeight.exists()) {
        await finalWeight.delete();
      }
      if (backedUpWeight && await backupWeight.exists()) {
        await backupWeight.rename(finalWeight.path);
      }
      if (transfer?.paused != true && await partialWeight.exists()) await partialWeight.delete();
      if (await partialManifest.exists()) await partialManifest.delete();
    } catch (_) {}
    return false;
  } finally {
    transfer?._client = null;
    client.close(force: true);
  }
}

/// Pending weights are written in place and promoted by rename on the same
/// volume. Allow room for receipts and filesystem allocation granularity.
int modelStagingBytes(int total, int resumable) =>
    total - resumable.clamp(0, total).toInt() + 1024 * 1024;

/// Only one admission / transfer / trial may spend the device budget at once.
/// Cancelling a waiter neither interrupts the owner nor blocks later requests.
final class OfflineInstallQueue {
  OfflineModelTransfer? _owner;
  final _waiting = <OfflineModelTransfer, Completer<bool>>{};

  Future<bool> acquire(OfflineModelTransfer request) {
    if (request.paused) return Future.value(false);
    if (_owner == null) {
      _owner = request;
      return Future.value(true);
    }
    return (_waiting[request] ??= Completer<bool>()).future;
  }

  void cancel(OfflineModelTransfer request) {
    request.pause();
    _waiting.remove(request)?.complete(false);
  }

  void release(OfflineModelTransfer request) {
    if (!identical(request, _owner)) return;
    _owner = null;
    while (_waiting.isNotEmpty) {
      final next = _waiting.keys.first;
      final ticket = _waiting.remove(next)!;
      if (next.paused) {
        ticket.complete(false);
        continue;
      }
      _owner = next;
      ticket.complete(true);
      break;
    }
  }
}
