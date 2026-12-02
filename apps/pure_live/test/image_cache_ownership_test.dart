import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:pure_live/app/image_cache.dart';
import 'package:pure_live/app/image_downloads.dart';

const _wait = Duration(seconds: 5);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides? previousOverrides;
  setUp(() {
    previousOverrides = HttpOverrides.current;
    // Test the real worker path, rather than selecting the HttpOverrides seam.
    HttpOverrides.global = null;
  });
  tearDown(() => HttpOverrides.global = previousOverrides);

  test('managed memory identity reads the existing canonical disk entry without HTTP', () async {
    final lab = await _OwnershipLab.start();
    addTearDown(lab.close);
    const path = '/already-cached.png';
    final url = lab.url(path);
    const canonical = 'existing-original-disk-key';
    final bytes = Uint8List.fromList([8, 6, 7, 5, 3, 0, 9]);
    final original = await lab.manager.putFile(
      url,
      bytes,
      key: canonical,
      eTag: 'existing-etag',
      maxAge: const Duration(hours: 1),
      fileExtension: 'png',
    );
    final owner = lab.acquire(path, key: canonical);
    expect(owner.cacheKey, isNot(canonical));
    expect(IsolateImageFileService.canonicalManagedKey(owner.cacheKey), canonical);
    final read = lab.stream(path, key: owner.cacheKey, headers: owner.headers);
    final result = await read.done.timeout(_wait);
    expect(result.error, isNull);
    expect(result.file, isNotNull);
    expect(result.file!.source, FileSource.Cache);
    expect(result.file!.file.path, original.path);
    expect(await result.file!.file.readAsBytes(), orderedEquals(bytes));
    final raw = await lab.manager.getFileFromCache(canonical);
    final managed = await lab.manager.getFileFromCache(owner.cacheKey);
    expect(raw!.file.path, original.path);
    expect(managed!.file.path, original.path);
    expect(await managed.file.readAsBytes(), orderedEquals(bytes));
    expect(lab.seen, isEmpty, reason: 'the managed prefix must not cause a second disk namespace or cache miss');
    expect(lab.service.activeDownloads, 0);
  });

  for (final directDownload in [false, true]) {
    test(
      directDownload
          ? 'an unmanaged direct download pins shared work after the managed owner leaves'
          : 'an unmanaged stream pins shared work after the managed owner leaves',
      () async {
        final lab = await _OwnershipLab.start();
        addTearDown(lab.close);
        const path = '/shared-pin.png';
        lab.hold(path);
        final owner = lab.acquire(path);
        final managed = lab.stream(path, key: owner.cacheKey, headers: owner.headers);
        await lab.received(path);
        final unmanaged = directDownload
            ? lab.download(path, key: lab.url(path))
            : lab.stream(path, key: lab.url(path));
        // The public async* bridge takes its pin before the cache lookup.
        await _flushMetadata();
        owner.dispose();
        await managed.cancel().timeout(_wait);
        lab.release(path);
        final result = await unmanaged.done.timeout(_wait);
        expect(result.error, isNull);
        expect(result.file, isNotNull);
        expect(await result.file!.file.readAsBytes(), orderedEquals(_body(1)));
        expect(lab.count(path), 1, reason: 'both memory namespaces must share the canonical WebHelper work');
        final disk = await lab.manager.getFileFromCache(lab.url(path));
        expect(await disk!.file.readAsBytes(), orderedEquals(_body(1)));
        expect(lab.service.pendingRequests, 0);
      },
    );
  }

  test('the manager ownership marker and byte limit never reach the loopback server', () async {
    final lab = await _OwnershipLab.start();
    addTearDown(lab.close);
    const path = '/private-marker.png';
    final owner = lab.acquire(path, key: 'canonical-with-private-marker');
    final read = lab.stream(
      path,
      key: owner.cacheKey,
      headers: {'x-normal-image-header': 'preserved', ...owner.headers, imageDownloadLimitHeader: '4096'},
    );
    final result = await read.done.timeout(_wait);
    expect(result.error, isNull);
    expect(result.file, isNotNull);
    final request = lab.seen.single;
    expect(request.headers[imageDownloadKeyHeader], isNull);
    expect(request.headers[imageDownloadLimitHeader], isNull);
    expect(request.headers['x-normal-image-header'], 'preserved');
    expect(request.path, path);
  });

  test('different cache epochs keep separate disk contents for the same source URL', () async {
    final lab = await _OwnershipLab.start();
    addTearDown(lab.close);
    const path = '/same-address.png';
    final url = lab.url(path);
    final keyOne = const LiveUiConfig(imageCacheEpoch: 1).imageCacheKey(url);
    final keyTwo = const LiveUiConfig(imageCacheEpoch: 2).imageCacheKey(url);
    expect(keyOne, isNot(keyTwo));
    final first = lab.acquire(path, key: keyOne);
    final firstRead = lab.stream(path, key: first.cacheKey, headers: first.headers);
    final firstResult = await firstRead.done.timeout(_wait);
    expect(firstResult.error, isNull);
    expect(await firstResult.file!.file.readAsBytes(), orderedEquals(_body(1)));
    first.dispose();

    final second = lab.acquire(path, key: keyTwo);
    expect(second.cacheKey, isNot(first.cacheKey));
    final secondRead = lab.stream(path, key: second.cacheKey, headers: second.headers);
    final secondResult = await secondRead.done.timeout(_wait);
    expect(secondResult.error, isNull);
    expect(await secondResult.file!.file.readAsBytes(), orderedEquals(_body(2)));
    expect(secondResult.file!.file.path, isNot(firstResult.file!.file.path));
    expect(lab.count(path), 2);
    final oldDisk = await lab.manager.getFileFromCache(keyOne);
    final newDisk = await lab.manager.getFileFromCache(keyTwo);
    expect(await oldDisk!.file.readAsBytes(), orderedEquals(_body(1)));
    expect(await newDisk!.file.readAsBytes(), orderedEquals(_body(2)));

    final back = lab.acquire(path, key: keyOne);
    final backRead = lab.stream(path, key: back.cacheKey, headers: back.headers);
    final backResult = await backRead.done.timeout(_wait);
    expect(backResult.error, isNull);
    expect(await backResult.file!.file.readAsBytes(), orderedEquals(_body(1)));
    expect(lab.count(path), 2, reason: 'returning to the first epoch should reuse its original disk entry');
  });

  test('disposing the installed manager settles held and queued reads with no downloader jobs left', () async {
    final lab = await _OwnershipLab.start(slots: 1);
    addTearDown(lab.close);
    const activePath = '/dispose-active.png';
    const queuedPath = '/dispose-queued.png';
    lab.hold(activePath);
    final activeOwner = lab.acquire(activePath);
    final active = lab.stream(activePath, key: activeOwner.cacheKey, headers: activeOwner.headers);
    await lab.received(activePath);
    final queuedOwner = lab.acquire(queuedPath);
    final queued = lab.stream(queuedPath, key: queuedOwner.cacheKey, headers: queuedOwner.headers);
    await _flushMetadata();
    expect(lab.service.activeDownloads, 1);
    expect(lab.service.pendingRequests, greaterThanOrEqualTo(1));
    await lab.disposeManager().timeout(_wait);
    for (final read in [active, queued]) {
      final result = await read.done.timeout(_wait);
      expect(result.file, isNull);
      expect(result.error, isNotNull);
    }
    expect(lab.service.activeDownloads, 0);
    expect(lab.service.pendingRequests, 0);
    expect(lab.count(queuedPath), 0);
    // The held server response has not been opened by the test. Completion is
    // from manager/worker disposal, rather than an artificial successful reply.
  });
}

// These tests exercise cache bytes only; they intentionally do not decode PNGs.
List<int> _body(int ordinal) => [31, 41, 59, ordinal];

Future<void> _flushMetadata() async {
  for (var i = 0; i < 16; i++) {
    await Future<void>.value();
  }
}

typedef _ReadResult = ({FileInfo? file, Object? error});

final class _CacheRead {
  new stream(Stream<FileResponse> stream) {
    _subscription = stream.listen(
      (event) {
        if (event is FileInfo) _file = event;
      },
      onError: (Object error, StackTrace _) => _error = error,
      onDone: () => _finish((file: _file, error: _error)),
    );
  }

  new download(Future<FileInfo> future) {
    unawaited(
      future.then<void>(
        (file) => _finish((file: file, error: null)),
        onError: (Object error, StackTrace _) => _finish((file: null, error: error)),
      ),
    );
  }

  final _done = Completer<_ReadResult>();
  StreamSubscription<FileResponse>? _subscription;
  FileInfo? _file;
  Object? _error;

  Future<_ReadResult> get done => _done.future;

  void _finish(_ReadResult result) {
    if (!_done.isCompleted) _done.complete(result);
  }

  Future<void> cancel() async {
    await _subscription?.cancel();
    _finish((file: null, error: StateError('read released')));
  }
}

final class _Seen {
  new(this.path, this.headers);
  final String path;
  final Map<String, String> headers;
}

final class _OwnershipLab {
  new _(this.server, this.manager, this.service, this.factory, this.previousManager);

  static Future<_OwnershipLab> start({int slots = 2}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final service = IsolateImageFileService(
      directiveFor: (_) => 'DIRECT',
      connectTimeout: const Duration(seconds: 2),
      maxConcurrentDownloads: slots,
    );
    final previous = AppImageCache.manager;
    BaseCacheManager? installed;
    AppImageCache.manager = null;
    try {
      final port = server.port;
      installed = AppImageCache.install(
        () => Config(
          'ownership-$port',
          repo: NonStoringObjectProvider(),
          fileSystem: MemoryCacheSystem(),
          fileService: service,
        ),
      );
      final factory = AppImageCache.imageRequestFactory;
      if (factory == null) throw StateError('Installed image manager did not expose its ownership bridge');
      final lab = _OwnershipLab._(server, installed, service, factory, previous);
      server.listen((request) => unawaited(lab._answer(request)));
      return lab;
    } on Object {
      try {
        await installed?.dispose();
        await service.dispose();
        await server.close(force: true);
      } finally {
        AppImageCache.manager = previous;
      }
      rethrow;
    }
  }

  final HttpServer server;
  final BaseCacheManager manager;
  final IsolateImageFileService service;
  final LiveImageRequestFactory factory;
  final BaseCacheManager? previousManager;
  final seen = <_Seen>[];
  final _reads = <_CacheRead>[];
  final _owners = <LiveImageRequestHandle>[];
  final _held = <String>{};
  final _released = <String>{};
  final _gates = <String, List<Completer<void>>>{};
  final _received = <String, Completer<void>>{};
  bool _managerDisposed = false;
  Future<void>? _closing;

  String url(String path) => Uri(scheme: 'http', host: '127.0.0.1', port: server.port, path: path).toString();

  int count(String path) => seen.where((request) => request.path == path).length;

  void hold(String path) => _held.add(path);

  Future<void> received(String path) {
    if (count(path) > 0) return Future<void>.value();
    return (_received[path] ??= Completer<void>()).future.timeout(_wait);
  }

  void release(String path) {
    _released.add(path);
    for (final gate in _gates[path] ?? <Completer<void>>[]) {
      if (!gate.isCompleted) gate.complete();
    }
  }

  LiveImageRequestHandle acquire(String path, {String? key}) {
    final owner = factory(url: url(path), cacheKey: key ?? url(path));
    _owners.add(owner);
    return owner;
  }

  _CacheRead stream(String path, {String? key, Map<String, String>? headers}) {
    final read = _CacheRead.stream(manager.getFileStream(url(path), key: key, headers: headers));
    _reads.add(read);
    return read;
  }

  _CacheRead download(String path, {String? key}) {
    final read = _CacheRead.download(manager.downloadFile(url(path), key: key));
    _reads.add(read);
    return read;
  }

  Future<void> _answer(HttpRequest request) async {
    try {
      final path = request.uri.path;
      final headers = <String, String>{};
      request.headers.forEach((key, values) => headers[key.toLowerCase()] = values.join(','));
      seen.add(_Seen(path, headers));
      final ordinal = count(path);
      final arrived = _received.remove(path);
      if (arrived != null && !arrived.isCompleted) arrived.complete();
      final body = _body(ordinal);
      request.response.headers
        ..contentType = ContentType('image', 'png')
        ..set(HttpHeaders.cacheControlHeader, 'max-age=3600')
        ..set(HttpHeaders.etagHeader, 'reply-$ordinal');
      request.response.contentLength = body.length;
      if (_held.contains(path) && !_released.contains(path)) {
        final gate = Completer<void>();
        (_gates[path] ??= []).add(gate);
        request.response.add(body.take(1).toList());
        await request.response.flush();
        await gate.future;
        request.response.add(body.skip(1).toList());
      } else {
        request.response.add(body);
      }
      await request.response.close();
    } on Object {
      // Client cancellation is expected in the disposal case.
    }
  }

  Future<void> disposeManager() async {
    if (_managerDisposed) return;
    _managerDisposed = true;
    await manager.dispose();
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    try {
      for (final owner in _owners) {
        owner.dispose();
      }
      for (final read in _reads) {
        await read.cancel().timeout(_wait);
      }
    } finally {
      // Cleanup can unblock a red case, but only after the test's assertions.
      // The disposal test itself never releases its held HTTP response.
      _held.forEach(release);
      try {
        await server.close(force: true).timeout(_wait);
      } finally {
        try {
          await disposeManager().timeout(_wait);
        } finally {
          try {
            await service.dispose().timeout(_wait);
          } finally {
            AppImageCache.manager = previousManager;
          }
        }
      }
    }
  }
}
