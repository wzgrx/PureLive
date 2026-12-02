import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:pure_live/app/image_request_broker.dart';

export 'package:pure_live/app/image_request_broker.dart'
    show ImageDownloadLease, ImageDownloadRetiredException, imageDownloadKeyHeader;

/// Private transport hint, removed before contacting the image server.
const String imageDownloadLimitHeader = 'x-purelive-image-byte-limit';

/// Isolated image transport with UI-owned, bounded, preemptible logical jobs.
///
/// CacheManager's FIFO admission delegates to the broker. Its large admission
/// threshold is not a socket limit: the broker alone admits at most
/// [maxConcurrentDownloads] physical attempts. Each active attempt owns a
/// client, so cancellation cannot close another image's active connection.
final class IsolateImageFileService extends FileService {
  /// Creates the shared service; existing proxy and connection options remain.
  new({
    required this.directiveFor,
    this.connectTimeout = const Duration(seconds: 15),
    this.maxConcurrentDownloads = 10,
    this.maxPendingRequests = 1024,
    this.requestLifetime = const Duration(minutes: 2),
  }) {
    _broker = ImageRequestBroker<_Reply>(
      startAttempt: _startAttempt,
      maxConcurrentDownloads: maxConcurrentDownloads,
      maxPendingRequests: maxPendingRequests,
      requestLifetime: requestLifetime,
    );
    // No upstream FIFO may keep invisible logical jobs ahead of our scheduler.
    // Requests over the broker's finite capacity settle immediately instead.
    concurrentFetches = 0x7fffffff;
  }

  /// Proxy directive read when the effective logical request is created.
  final String Function(Uri url) directiveFor;

  /// Connection establishment deadline.
  final Duration connectTimeout;

  /// Maximum physical transports, including cancellation acknowledgement.
  final int maxConcurrentDownloads;

  /// Maximum unfinished logical jobs.
  final int maxPendingRequests;

  /// Includes all queued, paused and running time; never reset by preemption.
  final Duration requestLifetime;

  /// Deadline for one physical download attempt.
  static const Duration timeout = Duration(seconds: 60);

  late final ImageRequestBroker<_Reply> _broker;
  final _local = <_TransportAttempt>{};
  _Worker? _worker;
  Future<void>? _disposing;
  bool _disposed = false;

  /// Acquires one active UI owner's lease using the existing disk-cache key.
  ImageDownloadLease acquire({required String url, required String key}) => _broker.acquire(url: url, key: key);

  /// The original disk key of a managed memory key, otherwise null.
  static String? canonicalManagedKey(String? key) => ImageRequestBroker.canonicalManagedKey(key);

  /// Whether [key] belongs to the managed memory namespace.
  static bool isManagedKey(String? key) => ImageRequestBroker.isManagedKey(key);

  /// Real attempts, including those waiting for their cancellation reply.
  int get activeDownloads => _broker.activeCount;

  /// All unfinished logical requests, including paused requests.
  int get pendingRequests => _broker.pendingCount;

  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) async {
    if (_disposed) throw const ImageDownloadRetiredException(reason: 'disposed');
    final clean = <String, String>{};
    String? hint;
    String? limit;
    for (final entry in (headers ?? const <String, String>{}).entries) {
      final name = entry.key.toLowerCase();
      if (name == imageDownloadKeyHeader) {
        hint = entry.value;
      } else if (name == imageDownloadLimitHeader) {
        limit = entry.value;
      } else {
        clean[name] = entry.value;
      }
    }
    final managed = isManagedKey(hint) ? hint : null;
    final requested = int.tryParse(limit ?? '');
    final request = ImageDownloadRequest(
      url: url,
      canonicalKey: canonicalManagedKey(hint) ?? hint ?? url,
      managedKey: managed,
      headers: clean,
      directive: directiveFor(Uri.parse(url)),
      maxBytes: requested == null ? 16 * 1024 * 1024 : requested.clamp(1, 16 * 1024 * 1024),
    );
    final reply = await _broker.request(request);
    if (_disposed) throw ImageDownloadRetiredException(reason: 'disposed', cacheKey: managed);
    // The transferable is materialized once in _Worker. Coalesced consumers can
    // independently read the same immutable bytes without materializing twice.
    return HttpGetResponse(
      http.StreamedResponse(
        Stream<List<int>>.value(reply.bytes),
        reply.status,
        contentLength: reply.bytes.length,
        headers: reply.headers,
        request: http.Request('GET', Uri.parse(url)),
      ),
    );
  }

  ImageDownloadAttempt<_Reply> _startAttempt(ImageDownloadRequest request) {
    // HttpOverrides is the existing test seam; real TLS remains on the worker.
    if (HttpOverrides.current != null) {
      final client = HttpClient()
        ..connectionTimeout = connectTimeout
        ..findProxy = (_) => request.directive;
      final attempt = _TransportAttempt(client, request);
      _local.add(attempt);
      final result = attempt.result.whenComplete(() {
        _local.remove(attempt);
      });
      return ImageDownloadAttempt(result: result, cancel: attempt.cancel);
    }
    return (_worker ??= _Worker(connectTimeout, maxConcurrentDownloads)).start(request);
  }

  /// Closes every owned transport, retires pending jobs and ends the isolate.
  Future<void> dispose() => _disposing ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    final drained = _broker.dispose();
    for (final attempt in _local.toList()) {
      attempt.cancel();
    }
    await _worker?.dispose();
    await drained;
    _local.clear();
  }
}

typedef _Reply = ({int status, Map<String, String> headers, Uint8List bytes});

final class _AttemptCancelled implements Exception {
  const new();
}

/// A client is exclusive until this attempt completes; only success can return
/// it to an idle pool. Closing it covers pre-connect, headers and body reads.
final class _TransportAttempt {
  new(this.client, this.request, {this.onReusable}) {
    _timer = Timer(IsolateImageFileService.timeout, () {
      _stop(TimeoutException('image download', IsolateImageFileService.timeout));
    });
    unawaited(_run());
  }

  final HttpClient client;
  final ImageDownloadRequest request;
  final void Function(HttpClient)? onReusable;
  final _done = Completer<_Reply>();
  late final Timer _timer;
  bool _finished = false;

  Future<_Reply> get result => _done.future;

  void cancel() => _stop(const _AttemptCancelled());

  void _stop(Object error) {
    if (_finished) return;
    _finished = true;
    _timer.cancel();
    client.close(force: true);
    _done.completeError(error);
  }

  Future<void> _run() async {
    try {
      final reply = await _download(client, request, () => _finished);
      if (_finished) return;
      _finished = true;
      _timer.cancel();
      if (onReusable case final reusable?) {
        reusable(client);
      } else {
        client.close();
      }
      _done.complete(reply);
    } on Object catch (error) {
      if (_finished) return;
      _stop(
        error is _ImageTooLarge
            ? const HttpException('image exceeds byte limit')
            : const HttpException('image download failed'),
      );
    }
  }
}

final class _ImageTooLarge implements Exception {
  const new();
}

Future<_Reply> _download(HttpClient client, ImageDownloadRequest job, bool Function() stopped) async {
  final request = await client.getUrl(Uri.parse(job.url));
  if (stopped()) {
    request.abort();
    throw const _AttemptCancelled();
  }
  job.headers.forEach(request.headers.set);
  final response = await request.close();
  if (stopped()) throw const _AttemptCancelled();
  if (response.contentLength > job.maxBytes) throw const _ImageTooLarge();
  final body = BytesBuilder(copy: false);
  await for (final chunk in response) {
    if (stopped()) throw const _AttemptCancelled();
    if (body.length + chunk.length > job.maxBytes) throw const _ImageTooLarge();
    body.add(chunk);
  }
  if (stopped()) throw const _AttemptCancelled();
  final headers = <String, String>{};
  response.headers.forEach((name, values) => headers[name.toLowerCase()] = values.join(','));
  return (
    status: response.statusCode,
    headers: Map<String, String>.unmodifiable(headers),
    bytes: body.takeBytes().asUnmodifiableView(),
  );
}

final class _Pending {
  new(this.id);
  final int id;
  final done = Completer<_Reply>();
  bool sent = false;
  bool cancelled = false;
}

/// Main-isolate mailbox only; networking and idle reuse stay on the worker.
final class _Worker {
  new(this.connectTimeout, this.maxIdleClients);

  final Duration connectTimeout;
  final int maxIdleClients;
  final _waiting = <int, _Pending>{};
  int _next = 0;
  bool _disposed = false;
  Future<SendPort>? _port;
  Future<Isolate>? _isolateFuture;
  Isolate? _isolate;
  SendPort? _readyPort;
  ReceivePort? _inbox;
  Completer<SendPort>? _ready;
  final _shutdown = Completer<void>();
  Future<void>? _disposing;

  ImageDownloadAttempt<_Reply> start(ImageDownloadRequest request) {
    final pending = _Pending(_next++);
    _waiting[pending.id] = pending;
    unawaited(_send(pending, request));
    return ImageDownloadAttempt(result: pending.done.future, cancel: () => _cancel(pending));
  }

  Future<void> _send(_Pending pending, ImageDownloadRequest request) async {
    try {
      if (_disposed) throw const _AttemptCancelled();
      final port = await (_port ??= _spawn());
      if (_disposed || pending.cancelled || !identical(_waiting[pending.id], pending)) return;
      pending.sent = true;
      port.send(('fetch', pending.id, request.url, request.headers, request.directive, request.maxBytes));
    } on Object {
      if (identical(_waiting.remove(pending.id), pending)) {
        pending.done.completeError(
          _disposed ? const _AttemptCancelled() : const HttpException('image worker unavailable'),
        );
      }
    }
  }

  void _cancel(_Pending pending) {
    if (pending.cancelled || !identical(_waiting[pending.id], pending)) return;
    pending.cancelled = true;
    if (pending.sent) {
      _readyPort?.send(('cancel', pending.id));
    } else {
      _waiting.remove(pending.id);
      pending.done.completeError(const _AttemptCancelled());
    }
  }

  Future<SendPort> _spawn() async {
    final inbox = _inbox = ReceivePort();
    final ready = _ready = Completer<SendPort>();
    // A child can exit before Isolate.spawn's future resolves.
    unawaited(ready.future.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
    inbox.listen((message) {
      if (!identical(_inbox, inbox)) return;
      switch (message) {
        case final SendPort port:
          _readyPort = port;
          if (!ready.isCompleted) ready.complete(port);
          if (_disposed) port.send(('shutdown',));
        case (
          'ok',
          final int id,
          final int status,
          final Map<String, String> headers,
          final TransferableTypedData bytes,
        ):
          final pending = _waiting.remove(id);
          if (pending == null) return;
          if (pending.cancelled) {
            pending.done.completeError(const _AttemptCancelled());
          } else {
            pending.done.complete((
              status: status,
              headers: Map<String, String>.unmodifiable(headers),
              bytes: bytes.materialize().asUint8List().asUnmodifiableView(),
            ));
          }
        case ('error', final int id, final String kind):
          final error = switch (kind) {
            'cancelled' => const _AttemptCancelled(),
            'timeout' => TimeoutException('image download', IsolateImageFileService.timeout),
            'size' => const HttpException('image exceeds byte limit'),
            _ => const HttpException('image download failed'),
          };
          _waiting.remove(id)?.done.completeError(error);
        case ('shutdown',):
          if (!_shutdown.isCompleted) _shutdown.complete();
        case null:
          _fail();
      }
    });
    try {
      final spawn = _isolateFuture = Isolate.spawn(
        _main,
        (inbox.sendPort, connectTimeout, maxIdleClients),
        onExit: inbox.sendPort,
        debugName: 'image downloads',
      );
      final isolate = _isolate = await spawn;
      if (_disposed) {
        isolate.kill(priority: Isolate.immediate);
        throw const _AttemptCancelled();
      }
      return await ready.future;
    } on Object {
      if (identical(_inbox, inbox)) _fail();
      rethrow;
    }
  }

  void _fail() {
    final pending = _waiting.values.toList();
    _waiting.clear();
    for (final item in pending) {
      item.done.completeError(_disposed ? const _AttemptCancelled() : const HttpException('image worker ended'));
    }
    if (_ready case final ready? when !ready.isCompleted) {
      ready.completeError(const HttpException('image worker ended'));
    }
    _port = null;
    _readyPort = null;
    _inbox?.close();
    _inbox = null;
    if (_disposed && !_shutdown.isCompleted) _shutdown.complete();
  }

  Future<void> dispose() => _disposing ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    if (_isolateFuture case final spawned?) {
      try {
        _isolate ??= await spawned;
      } on Object {
        // Spawn failure has no child to stop.
      }
    }
    final port = _readyPort;
    if (port != null) {
      port.send(('shutdown',));
      try {
        await _shutdown.future.timeout(const Duration(seconds: 1));
      } on TimeoutException {
        // The owned isolate is killed below even if its mailbox never replies.
      }
    }
    _isolate?.kill(priority: Isolate.immediate);
    _fail();
  }

  static void _main((SendPort, Duration, int) setup) {
    final (reply, connectTimeout, maxIdleClients) = setup;
    final inbox = ReceivePort();
    final active = <int, _TransportAttempt>{};
    final pool = _IdlePool(connectTimeout, maxIdleClients);
    reply.send(inbox.sendPort);
    inbox.listen((message) {
      switch (message) {
        case (
          'fetch',
          final int id,
          final String url,
          final Map<String, String> headers,
          final String directive,
          final int maxBytes,
        ):
          final request = ImageDownloadRequest(
            url: url,
            canonicalKey: url,
            managedKey: null,
            headers: headers,
            directive: directive,
            maxBytes: maxBytes,
          );
          final attempt = _TransportAttempt(
            pool.take(directive),
            request,
            onReusable: (client) => pool.put(directive, client),
          );
          active[id] = attempt;
          unawaited(
            attempt.result.then<void>(
              (result) {
                if (!identical(active.remove(id), attempt)) return;
                reply.send(('ok', id, result.status, result.headers, TransferableTypedData.fromList([result.bytes])));
              },
              onError: (Object error, StackTrace _) {
                if (!identical(active.remove(id), attempt)) return;
                final kind = error is _AttemptCancelled
                    ? 'cancelled'
                    : error is TimeoutException
                    ? 'timeout'
                    : error is HttpException && error.message == 'image exceeds byte limit'
                    ? 'size'
                    : 'network';
                reply.send(('error', id, kind));
              },
            ),
          );
        case ('cancel', final int id):
          active[id]?.cancel();
        case ('shutdown',):
          for (final attempt in active.values.toList()) {
            attempt.cancel();
          }
          pool.dispose();
          inbox.close();
          reply.send(('shutdown',));
          Isolate.exit();
      }
    });
  }
}

final class _IdleClient {
  new(this.directive, this.client);
  final String directive;
  final HttpClient client;
  Timer? expiry;
}

/// No client in this pool is simultaneously owned by an active attempt.
final class _IdlePool {
  new(this.connectTimeout, this.maximum);

  final Duration connectTimeout;
  final int maximum;
  final _idle = <_IdleClient>[];

  HttpClient take(String directive) {
    final index = _idle.indexWhere((entry) => entry.directive == directive);
    if (index >= 0) {
      final entry = _idle.removeAt(index);
      entry.expiry?.cancel();
      return entry.client;
    }
    return HttpClient()
      ..idleTimeout = const Duration(seconds: 30)
      ..connectionTimeout = connectTimeout
      ..findProxy = (_) => directive;
  }

  void put(String directive, HttpClient client) {
    if (_idle.length >= maximum) {
      final oldest = _idle.removeAt(0);
      oldest.expiry?.cancel();
      oldest.client.close(force: true);
    }
    final entry = _IdleClient(directive, client);
    _idle.add(entry);
    entry.expiry = Timer(const Duration(seconds: 30), () {
      if (_idle.remove(entry)) client.close(force: true);
    });
  }

  void dispose() {
    for (final entry in _idle) {
      entry.expiry?.cancel();
      entry.client.close(force: true);
    }
    _idle.clear();
  }
}
