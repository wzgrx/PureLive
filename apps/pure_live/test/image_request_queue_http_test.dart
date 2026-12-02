// Issue #304 real loopback transport regressions; original baseline was 4 red / 2 green.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/app/image_downloads.dart';

const _deadline = Duration(seconds: 3);
const _pngBase64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
typedef _Result = ({FileInfo? file, Object? error});

// Deliberately one adapter, so owner-aware implementations do not require
// rewriting a fake model instead of testing the real downloader/cache.
_Watch _watch(_Lab lab, String path, {String? key}) {
  final url = lab.url(path);
  final lease = lab.service.acquire(url: url, key: key ?? url);
  final result = _Watch(lab.manager.getFileStream(url, key: key, headers: lease.headers), lease);
  lab.watches.add(result);
  return result;
}

final class _Watch {
  new(Stream<FileResponse> stream, this.lease) {
    subscription = stream.listen(
      (response) {
        if (response is FileInfo) _file = response;
      },
      onError: (Object error, StackTrace stack) => _error = error,
      onDone: () {
        if (!_done.isCompleted) _done.complete((file: _file, error: _error));
      },
    );
  }

  final ImageDownloadLease lease;
  late final StreamSubscription<FileResponse> subscription;
  final _done = Completer<_Result>();
  FileInfo? _file;
  Object? _error;
  bool _released = false;

  Future<_Result> get done => _done.future;

  Future<void> release() async {
    if (_released) return;
    _released = true;
    lease.dispose();
    await subscription.cancel();
    if (!_done.isCompleted) _done.complete((file: null, error: StateError('owner released')));
  }
}

final class _Lab {
  new _(this.server, this.manager, this.service);

  static Future<_Lab> start({int slots = 10}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final service = IsolateImageFileService(
      directiveFor: (_) => 'DIRECT',
      maxConcurrentDownloads: slots,
      connectTimeout: const Duration(seconds: 2),
    );
    final manager = CacheManager(
      Config(
        'issue304-${server.port}',
        fileService: service,
        repo: NonStoringObjectProvider(),
        fileSystem: MemoryCacheSystem(),
      ),
    );
    final lab = _Lab._(server, manager, service);
    server.listen((request) => unawaited(lab._answer(request)));
    return lab;
  }

  final HttpServer server;
  final CacheManager manager;
  final IsolateImageFileService service;
  final watches = <_Watch>[];
  final held = <String>{};
  final holdFirst = <String>{};
  final failFirst = <String>{};
  final seen = <String, int>{};
  final _waiters = <(String, int), Completer<void>>{};
  final _gates = <String, List<Completer<void>>>{};
  bool _closing = false;

  String url(String path) => 'http://127.0.0.1:${server.port}$path';

  Future<void> received(String path, {int occurrence = 1}) {
    if ((seen[path] ?? 0) >= occurrence) return Future<void>.value();
    return (_waiters[(path, occurrence)] ??= Completer<void>()).future.timeout(_deadline);
  }

  void releaseResponse(String path) {
    for (final gate in _gates[path] ?? <Completer<void>>[]) {
      if (!gate.isCompleted) gate.complete();
    }
  }

  Future<void> _answer(HttpRequest request) async {
    final path = request.uri.path;
    final ordinal = seen.update(path, (count) => count + 1, ifAbsent: () => 1);
    final waiter = _waiters.remove((path, ordinal));
    if (waiter != null && !waiter.isCompleted) waiter.complete();
    try {
      final body = [...base64Decode(_pngBase64), ordinal];
      request.response.headers
        ..contentType = ContentType('image', 'png')
        ..set(HttpHeaders.cacheControlHeader, 'max-age=3600');
      if (failFirst.contains(path) && ordinal == 1) {
        request.response.statusCode = HttpStatus.serviceUnavailable;
        await request.response.close();
        return;
      }
      request.response.contentLength = body.length;
      if (!_closing && (held.contains(path) || (holdFirst.contains(path) && ordinal == 1))) {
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
      // A fixed implementation is expected to abort abandoned slow responses.
      // Server-side abort errors are not application errors in this fixture.
    }
  }

  Future<void> close() async {
    _closing = true;
    _gates.keys.forEach(releaseResponse);
    for (final watch in watches) {
      await watch.release();
    }
    // A last fast item drains the manager's FIFO on the unfixed baseline,
    // avoiding intentionally held requests escaping a red assertion's cleanup.
    try {
      await manager.downloadFile(url('/cleanup.png')).timeout(const Duration(seconds: 5));
    } on Object {
      // Preserve the primary red assertion rather than a secondary cleanup one.
    }
    await server.close(force: true);
    await service.dispose();
    await manager.dispose();
  }
}

Future<void> _fill(_Lab lab, String site, int count) async {
  for (var i = 0; i < count; i++) {
    final path = '/$site/$i.png';
    lab.held.add(path);
    _watch(lab, path);
  }
  await Future.wait([for (var i = 0; i < count; i++) lab.received('/$site/$i.png')]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides? savedOverrides;
  setUp(() {
    // Existing image_cache_test.dart uses the same override clearing to cover
    // the real worker path; _RealHttp would silently select _fetchHere instead.
    savedOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });
  tearDown(() => HttpOverrides.global = savedOverrides);

  test('304: A/B abandonment frees all occupied slots for current C', () async {
    final lab = await _Lab.start();
    addTearDown(lab.close);
    await _fill(lab, 'a', 10);
    for (var i = 0; i < 10; i++) {
      lab.held.add('/b/$i.png');
      _watch(lab, '/b/$i.png');
    }
    for (final watch in [...lab.watches]) {
      await watch.release();
    }
    final current = _watch(lab, '/c/current.png');
    // No old response is released by the server. C must be independent of it.
    await lab.received('/c/current.png');
    final result = await current.done.timeout(_deadline);
    expect(result.error, isNull);
    expect(result.file, isNotNull);
    expect(
      lab.seen.keys.where((path) => path.startsWith('/b/')),
      isEmpty,
      reason: 'abandoned queued B must not start ahead of C',
    );
  });

  test('304: queued stale B is skipped when one occupied slot opens', () async {
    final lab = await _Lab.start();
    addTearDown(lab.close);
    await _fill(lab, 'a', 10);
    final oldQueued = <_Watch>[];
    for (var i = 0; i < 10; i++) {
      lab.held.add('/b/$i.png');
      oldQueued.add(_watch(lab, '/b/$i.png'));
    }
    for (final watch in oldQueued) {
      await watch.release();
    }
    final current = _watch(lab, '/c/current.png');
    lab.releaseResponse('/a/0.png');
    await lab.received('/c/current.png');
    expect((await current.done.timeout(_deadline)).file, isNotNull);
    expect(lab.seen.keys.where((path) => path.startsWith('/b/')), isEmpty);
  });

  test('304 protection: same URL survives one owner leaving and transfers once', () async {
    final lab = await _Lab.start();
    addTearDown(lab.close);
    const path = '/shared.png';
    lab.held.add(path);
    final tabOwner = _watch(lab, path);
    final stillVisibleOwner = _watch(lab, path);
    await lab.received(path);
    await tabOwner.release();
    lab.releaseResponse(path);
    final result = await stillVisibleOwner.done.timeout(_deadline);
    expect(result.error, isNull);
    expect(result.file, isNotNull);
    expect(lab.seen[path], 1);
  });

  test('304: unrelated static visible image remains owned during fast switch', () async {
    final lab = await _Lab.start();
    addTearDown(lab.close);
    const staticPath = '/static/visible.png';
    lab.held.add(staticPath);
    final staticOwner = _watch(lab, staticPath);
    await lab.received(staticPath);
    final previousLength = lab.watches.length;
    await _fill(lab, 'a', 9);
    for (final watch in lab.watches.skip(previousLength).toList()) {
      await watch.release();
    }
    final current = _watch(lab, '/c/current.png');
    await lab.received('/c/current.png');
    expect((await current.done.timeout(_deadline)).file, isNotNull);
    // A global abort/reset workaround would break this still-visible owner.
    lab.releaseResponse(staticPath);
    final staticResult = await staticOwner.done.timeout(_deadline);
    expect(staticResult.error, isNull);
    expect(staticResult.file, isNotNull);
    expect(lab.seen[staticPath], 1);
  });

  test('304: explicit epoch refresh gets new bytes without old slot or late poisoning', () async {
    final lab = await _Lab.start(slots: 1);
    addTearDown(lab.close);
    const path = '/epoch/shared.png';
    lab.holdFirst.add(path);
    final old = _watch(lab, path);
    await lab.received(path);
    await old.release();
    await lab.manager.emptyCache();
    final nextKey = '${lab.url(path)}#1';
    final current = _watch(lab, path, key: nextKey);
    await lab.received(path, occurrence: 2);
    final result = await current.done.timeout(_deadline);
    expect(result.error, isNull);
    expect(await result.file!.file.readAsBytes(), [...base64Decode(_pngBase64), 2]);
    lab.releaseResponse(path);
    // A queued barrier lets a late old reply finish before checking the new key.
    await lab.manager.downloadFile(lab.url('/epoch/barrier.png')).timeout(_deadline);
    final cached = await lab.manager.getFileFromCache(nextKey);
    expect(cached, isNotNull);
    expect(await cached!.file.readAsBytes(), [...base64Decode(_pngBase64), 2]);
  });

  test('304 protection: offline response does not poison a fresh same-key retry', () async {
    final lab = await _Lab.start();
    addTearDown(lab.close);
    const path = '/retry.png';
    lab.failFirst.add(path);
    final failed = await _watch(lab, path).done.timeout(_deadline);
    expect(failed.file, isNull);
    expect(failed.error, isNotNull);
    final retry = await _watch(lab, path).done.timeout(_deadline);
    expect(retry.error, isNull);
    expect(retry.file, isNotNull);
    expect(lab.seen[path], 2);
  });
}
