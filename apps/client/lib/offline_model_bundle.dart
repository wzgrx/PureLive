part of 'translation_host.dart';

/// Versions have disjoint directories. Only a complete, renamed directory can
/// be opened by inference. A crash never mixes files from two releases.
final class OfflineModelBundle {
  OfflineModelBundle(this.directory, this.release);

  final Directory directory;
  final OfflineModelRelease release;
  Directory _version(String prefix) => Directory.fromUri(
    directory.uri.resolve('$prefix-${release.model.sha256}/'),
  );
  Directory get _pending => _version('pending');
  Directory get _ready => _version('bundle');

  static Future<FileSystemEntityType> _type(FileSystemEntity file) =>
      FileSystemEntity.type(file.path, followLinks: false);

  static Future<void> _ensurePlain(Directory dir) async {
    await dir.create(recursive: true);
    if (!await _plainDirectory(dir)) {
      throw const FormatException('Invalid model directory');
    }
  }

  Future<int> partialBytes() async {
    if (!await _plainDirectory(directory) || !await _plainDirectory(_pending)) {
      return 0;
    }
    int n = 0;
    for (final part in release.files) {
      final f = File.fromUri(_pending.uri.resolve(part.name));
      if (await _type(f) == FileSystemEntityType.file) {
        final size = await f.length();
        if (size <= part.bytes) n += size;
      }
    }
    return n;
  }

  /// The local receipt never supplies expected hashes or paths.
  Future<Map<String, String>?> verifiedPaths() async {
    if (!await _plainDirectory(directory) || !await _plainDirectory(_ready)) {
      return null;
    }
    final receipt = File.fromUri(_ready.uri.resolve('manifest.json'));
    if (await _type(receipt) != FileSystemEntityType.file ||
        await receipt.length() != utf8.encode(release.receipt).length ||
        await _modelDigest(receipt) != release.model.sha256 ||
        !await _onlyExpectedFiles(_ready)) return null;
    final paths = <String, String>{};
    for (final part in release.files) {
      final f = File.fromUri(_ready.uri.resolve(part.name));
      if (await _type(f) != FileSystemEntityType.file ||
          await f.length() != part.bytes || await _modelDigest(f) != part.digest) {
        return null;
      }
      paths[part.name] = f.path;
    }
    return Map.unmodifiable(paths);
  }

  Future<bool> install(OfflineModelTransfer transfer, {
    Future<void> Function(Map<String, String> paths)? trial,
  }) async {
    if (transfer.paused) return false;
    await _ensurePlain(directory);
    await _ensurePlain(_pending);
    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 15);
    transfer._client = client;
    try {
      final base = Uri.parse(release.model.source);
      int done = 0;
      for (final part in release.files) {
        final f = File.fromUri(_pending.uri.resolve(part.name));
        final type = await _type(f);
        if (type != FileSystemEntityType.notFound &&
            type != FileSystemEntityType.file) return false;
        final last = done + part.bytes == release.model.downloadBytes;
        if (!await _receiveModelFile(
          client: client, uri: base.resolve(part.name), partialWeight: f,
          authBytes: part.bytes, authSha: part.digest, transfer: transfer,
          metadata: part.name.endsWith('.txt') || part.name.endsWith('.json'),
          completed: done, last: last,
        )) return false;
        done += part.bytes;
        if (!last) transfer._report(done);
      }
      if (transfer.paused || done != release.model.downloadBytes) return false;
      final receipt = File.fromUri(_pending.uri.resolve('manifest.json'));
      final type = await _type(receipt);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) return false;
      await receipt.writeAsString(release.receipt, flush: true);
      if (transfer.paused || !await _onlyExpectedFiles(_pending)) return false;
      if (trial != null) {
        await trial({
          for (final file in release.files)
            file.name: File.fromUri(_pending.uri.resolve(file.name)).path,
        });
        if (transfer.paused) return false;
      }
      // An earlier verified release has a different digest and stays intact.
      // Only a damaged copy of this exact release may be replaced.
      if (await _plainDirectory(_ready)) {
        if (await verifiedPaths() != null) {
          await _pending.delete(recursive: true);
          return true;
        }
        if (transfer.paused) return false;
        await _ready.delete(recursive: true);
      }
      if (transfer.paused) return false;
      await _pending.rename(_ready.path);
      return true;
    } finally {
      transfer._client = null;
      client.close(force: true);
    }
  }

  Future<bool> _onlyExpectedFiles(Directory dir) async {
    final expected = {'manifest.json', for (final f in release.files) f.name};
    await for (final item in dir.list(followLinks: false)) {
      if (item is! File || !expected.remove(item.uri.pathSegments.last)) {
        return false;
      }
    }
    return expected.isEmpty;
  }

  static final _pendingName = RegExp(r'^pending-[a-f0-9]{64}$');

  static Future<void> clearPartials(Directory directory) async {
    if (!await _plainDirectory(directory)) return;
    await for (final dir in directory.list(followLinks: false)) {
      if (dir is Directory &&
          _pendingName.hasMatch(dir.uri.pathSegments.where((s) => s.isNotEmpty).last)) {
        await dir.delete(recursive: true);
      }
    }
  }
}
