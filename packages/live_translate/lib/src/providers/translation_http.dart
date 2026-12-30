import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/contracts/translation_sync_isolation.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Lightweight HTTP response returned by [TranslationHttpClient].
final class TranslationHttpResponse {
  /// Creates an HTTP response snapshot.
  const new({required this.statusCode, required this.body, this.headers = const {}, this.latencyMs = 0});

  /// HTTP response status code.
  final int statusCode;

  /// Decoded UTF-8 response body.
  final String body;

  /// Lowercased flattened response headers.
  final Map<String, String> headers;

  /// Measured request round-trip latency in milliseconds.
  final int latencyMs;

  /// Whether [statusCode] is in `200..299`.
  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}

/// Single Server-Sent Events (SSE) payload yielded by [StreamingTranslationHttpClient].
final class TranslationSseEvent {
  /// Creates an SSE event snapshot.
  const new({required this.data, this.event = '', this.elapsedMs = 0});

  /// Raw UTF-8 payload following `data:`.
  final String data;

  /// Optional SSE event type following `event:`.
  final String event;

  /// Elapsed milliseconds since request dispatch.
  final int elapsedMs;
}

/// Injectable HTTP transport abstraction for all translation providers.
abstract interface class TranslationHttpClient {
  /// Issues an HTTP GET request.
  Future<TranslationHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  });

  /// Issues an HTTP POST request with JSON [body].
  Future<TranslationHttpResponse> postJson(
    Uri uri,
    TranslationJson body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  });

  /// Issues an HTTP POST `multipart/form-data` request (used for Whisper audio chunks).
  Future<TranslationHttpResponse> postMultipart(
    Uri uri, {
    required Map<String, String> fields,
    required String fileField,
    required String filename,
    required String contentType,
    required Uint8List fileBytes,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  });
}

/// Extended [TranslationHttpClient] supporting zero-latency SSE token streaming
/// and persistent TCP/TLS connection prewarming.
abstract interface class StreamingTranslationHttpClient implements TranslationHttpClient {
  /// Issues an HTTP POST JSON request expecting `text/event-stream` (`data: ...`) lines.
  Stream<TranslationSseEvent> postJsonSse(
    Uri uri,
    TranslationJson body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  });

  /// Pre-warms DNS/TCP/TLS connection pool to [uri] so the first live caption skips handshake cost.
  Future<void> warmUp(Uri uri, {Map<String, String> headers = const {}, Duration timeout = const Duration(seconds: 6)});
}

/// Awaitable, bounded WebSocket duplex providing real downstream backpressure.
abstract interface class BackpressureDuplex implements TranslationTextDuplex {
  /// Writes binary bytes asynchronously under bounded send buffer backpressure.
  Future<void> writeAsync(List<int> data);

  /// Writes UTF-8 text asynchronously under bounded send buffer backpressure.
  Future<void> sendTextAsync(String text);
}

/// Serializes and bounds outgoing `dart:io` [WebSocket] writes via `addStream`.
final class BoundedWebSocketWriter {
  /// Creates a bounded WebSocket writer wrapping [_ws].
  new(this._ws, {this.maxPendingBytes = 256 * 1024, this.writeTimeout = const Duration(seconds: 10), this.isCancelled});

  final WebSocket _ws;

  /// Maximum queued write buffer bytes before raising overloaded error.
  final int maxPendingBytes;

  /// Per-frame socket write timeout.
  final Duration writeTimeout;

  /// Optional external cancellation predicate checked right before socket write.
  final bool Function()? isCancelled;

  Future<void> _tail = Future<void>.value();
  int _pendingBytes = 0;
  bool _closed = false;

  /// Currently pending buffered bytes awaiting socket flush.
  int get pendingBytes => _pendingBytes;

  bool get _isAborted => _closed || (isCancelled?.call() ?? false);

  /// Serializes and awaits sending [payload] of [byteLength] bytes.
  Future<void> sendPayload(Object payload, int byteLength) {
    if (_isAborted) {
      return Future<void>.error(const TranslationError(TranslationErrorKind.cancelled, 'WebSocket 已关闭或已取消'));
    }
    if (_pendingBytes + byteLength > maxPendingBytes) {
      return Future<void>.error(
        const TranslationError(TranslationErrorKind.overloaded, 'WebSocket 发送缓冲区达到上限，触发背压保护', retryable: true),
      );
    }
    _pendingBytes += byteLength;
    final next = _tail.then((_) async {
      if (_isAborted) {
        _pendingBytes = (_pendingBytes - byteLength).clamp(0, maxPendingBytes);
        throw const TranslationError(TranslationErrorKind.cancelled, 'WebSocket 已关闭或已取消');
      }
      try {
        await _ws.addStream(Stream<Object>.value(payload)).timeout(writeTimeout);
      } on TimeoutException {
        markClosed();
        unawaited(_ws.close().catchError((Object _) {}));
        rethrow;
      } finally {
        _pendingBytes = (_pendingBytes - byteLength).clamp(0, maxPendingBytes);
      }
    });
    _tail = next.catchError((Object _) {});
    return next;
  }

  /// Marks this writer closed so queued writes abort without touching the socket.
  void markClosed() {
    _closed = true;
    _pendingBytes = 0;
  }
}

/// Computes normalized lowercase hex SHA-256 fingerprint of a DER X.509 certificate.
String certificateSha256Hex(X509Certificate cert) => sha256.convert(cert.der).toString().toLowerCase();

/// Normalizes a user-configured TLS fingerprint (strips optional `sha256:` prefix & colons).
String normalizeTlsFingerprint(String raw) =>
    raw.trim().toLowerCase().replaceFirst(RegExp('^sha-?256:'), '').replaceAll(':', '').replaceAll(' ', '');

/// Builds an `HttpClient` enforcing optional peer certificate SHA-256 pinning
/// and tuned for persistent low-latency keep-alive pooling.
HttpClient createPinnedHttpClient({String? expectedTlsFingerprint}) {
  final client = HttpClient()
    ..idleTimeout = const Duration(seconds: 60)
    ..maxConnectionsPerHost = 6
    ..connectionTimeout = const Duration(seconds: 6)
    ..autoUncompress = true
    ..findProxy = (uri) => isLoopbackUri(uri) ? 'DIRECT' : HttpClient.findProxyFromEnvironment(uri);
  final expected = expectedTlsFingerprint == null ? '' : normalizeTlsFingerprint(expectedTlsFingerprint);
  if (expected.isNotEmpty) {
    client
      ..badCertificateCallback = ((cert, host, port) => certificateSha256Hex(cert) == expected)
      ..connectionFactory = (uri, proxyHost, proxyPort) async {
        if (uri.scheme.toLowerCase() != 'https') {
          throw const HandshakeException('服务端 TLS 证书指纹校验仅支持 HTTPS 连接');
        }
        // dart:io establishes the TLS tunnel after CONNECT for proxy connections.
        if (proxyHost != null) return await Socket.startConnect(proxyHost, proxyPort!);
        final task = await SecureSocket.startConnect(
          uri.host,
          uri.port,
          onBadCertificate: (cert) => certificateSha256Hex(cert) == expected,
        );
        // Trusted certificates skip onBadCertificate. Check before HttpClient can write.
        final verified = task.socket.then((socket) {
          final cert = socket.peerCertificate;
          if (cert == null || certificateSha256Hex(cert) != expected) {
            socket.destroy();
            throw const HandshakeException('服务端 TLS 证书指纹校验失败');
          }
          return socket;
        });
        return ConnectionTask.fromSocket(verified, task.cancel);
      };
  }
  return client;
}

/// Default `dart:io` [HttpClient]-backed implementation with single end-to-end deadline,
/// cooperative cancellation via [TranslationCancelToken], bounded response size,
/// persistent keep-alive pooling, SSE streaming, and TLS pinning.
final class IoTranslationHttpClient implements StreamingTranslationHttpClient {
  /// Creates an IO HTTP client.
  new({HttpClient? client, this.maxResponseBytes = 4 * 1024 * 1024, this.expectedTlsFingerprint})
    : _ownsClient = client == null,
      _client = client ?? createPinnedHttpClient(expectedTlsFingerprint: expectedTlsFingerprint);

  final HttpClient _client;
  final bool _ownsClient;

  /// Maximum allowed response body size in bytes (default 4 MiB).
  final int maxResponseBytes;

  /// Optional peer certificate SHA-256 fingerprint for HTTPS pinning.
  final String? expectedTlsFingerprint;

  String _pinFor(Uri uri) {
    final pin = normalizeTlsFingerprint(expectedTlsFingerprint ?? '');
    if (pin.isNotEmpty && uri.scheme.toLowerCase() != 'https') {
      throw const TranslationError(TranslationErrorKind.authentication, '服务端 TLS 证书指纹校验仅支持 HTTPS 连接');
    }
    return pin;
  }

  /// Closes the owned underlying [HttpClient].
  void close({bool force = false}) {
    if (_ownsClient) _client.close(force: force);
  }

  @override
  Future<TranslationHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  }) => _execute(
    uri: uri,
    open: () => _client.getUrl(uri),
    headers: headers,
    timeout: timeout,
    timeoutMessage: '请求超时',
    cancelToken: cancelToken,
  );

  @override
  Future<TranslationHttpResponse> postJson(
    Uri uri,
    TranslationJson body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) {
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(body)));
    return _execute(
      uri: uri,
      open: () => _client.postUrl(uri),
      headers: headers,
      contentType: ContentType.json.value,
      bodyBytes: bytes,
      timeout: timeout,
      timeoutMessage: '翻译请求超时',
      cancelToken: cancelToken,
    );
  }

  @override
  Future<TranslationHttpResponse> postMultipart(
    Uri uri, {
    required Map<String, String> fields,
    required String fileField,
    required String filename,
    required String contentType,
    required Uint8List fileBytes,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) {
    String escape(String value) => value.replaceAll('"', '%22').replaceAll('\r', '%0D').replaceAll('\n', '%0A');
    final boundary = '----PureLiveTranslate${DateTime.now().microsecondsSinceEpoch}';
    final payload = BytesBuilder(copy: false);

    for (final entry in fields.entries) {
      payload.add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="${escape(entry.key)}"\r\n\r\n'
          '${entry.value}\r\n',
        ),
      );
    }
    payload
      ..add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="${escape(fileField)}"; filename="${escape(filename)}"\r\n'
          'Content-Type: $contentType\r\n\r\n',
        ),
      )
      ..add(fileBytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    return _execute(
      uri: uri,
      open: () => _client.postUrl(uri),
      headers: headers,
      contentType: 'multipart/form-data; boundary=$boundary',
      bodyBytes: payload.takeBytes(),
      timeout: timeout,
      timeoutMessage: '语音上传请求超时',
      cancelToken: cancelToken,
    );
  }

  Future<TranslationHttpResponse> _execute({
    required Uri uri,
    required Future<HttpClientRequest> Function() open,
    required Map<String, String> headers,
    required Duration timeout,
    required String timeoutMessage,
    String? contentType,
    Uint8List? bodyBytes,
    TranslationCancelToken? cancelToken,
  }) async {
    if (cancelToken != null && cancelToken.isCancelled) {
      throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
    }

    final pin = _pinFor(uri);
    final sw = Stopwatch()..start();
    HttpClientRequest? req;
    StreamSubscription<List<int>>? respSub;
    Completer<String>? activeBodyDone;
    var timedOut = false;
    var cancelled = false;

    void onCancelled() {
      cancelled = true;
      try {
        req?.abort(const TranslationError(TranslationErrorKind.cancelled, '请求已取消'));
      } on Object {
        // Ignore abort errors on already-closed requests.
      }
      unawaited(respSub?.cancel().catchError((Object _) {}));
      final bodyDone = activeBodyDone;
      if (bodyDone != null && !bodyDone.isCompleted) {
        bodyDone.completeError(const TranslationError(TranslationErrorKind.cancelled, '请求已取消'));
      }
    }

    cancelToken?.addListener(onCancelled);

    final timer = Timer(timeout, () {
      timedOut = true;
      try {
        req?.abort(TimeoutException(timeoutMessage, timeout));
      } on Object {
        // Ignore abort errors on already-closed requests.
      }
      unawaited(respSub?.cancel().catchError((Object _) {}));
    });

    Duration remaining() {
      final left = timeout - sw.elapsed;
      return left <= Duration.zero ? const Duration(milliseconds: 1) : left;
    }

    try {
      req = await open().timeout(remaining());
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        req.abort(const TranslationError(TranslationErrorKind.cancelled, '请求已取消'));
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }
      if (timedOut) {
        req.abort(TimeoutException(timeoutMessage, timeout));
        throw TranslationError(TranslationErrorKind.timeout, timeoutMessage, retryable: true);
      }

      headers.forEach(req.headers.set);
      if (contentType != null) req.headers.set(HttpHeaders.contentTypeHeader, contentType);
      if (bodyBytes != null) {
        req
          ..contentLength = bodyBytes.length
          ..add(bodyBytes);
      }

      final resp = await req.close().timeout(remaining());
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }

      if (pin.isNotEmpty && (resp.certificate == null || certificateSha256Hex(resp.certificate!) != pin)) {
        await resp.listen(null).cancel();
        throw const TranslationError(TranslationErrorKind.authentication, '服务端 TLS 证书指纹校验失败');
      }

      final builder = BytesBuilder(copy: false);
      final bodyDone = Completer<String>();
      activeBodyDone = bodyDone;
      respSub = resp.listen(
        (chunk) {
          if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
            unawaited(respSub?.cancel().catchError((Object _) {}));
            if (!bodyDone.isCompleted) {
              bodyDone.completeError(const TranslationError(TranslationErrorKind.cancelled, '请求已取消'));
            }
            return;
          }
          if (timedOut) {
            unawaited(respSub?.cancel().catchError((Object _) {}));
            if (!bodyDone.isCompleted) {
              bodyDone.completeError(TranslationError(TranslationErrorKind.timeout, timeoutMessage, retryable: true));
            }
            return;
          }
          if (builder.length + chunk.length > maxResponseBytes) {
            unawaited(respSub?.cancel().catchError((Object _) {}));
            if (!bodyDone.isCompleted) {
              bodyDone.completeError(const TranslationError(TranslationErrorKind.protocol, '翻译服务端响应体超出安全上限'));
            }
            return;
          }
          builder.add(chunk);
        },
        onError: (Object e) {
          if (!bodyDone.isCompleted) bodyDone.completeError(e);
        },
        onDone: () {
          if (!bodyDone.isCompleted) {
            bodyDone.complete(utf8.decode(builder.takeBytes(), allowMalformed: true));
          }
        },
        cancelOnError: true,
      );

      final text = await bodyDone.future.timeout(remaining());
      sw.stop();
      return TranslationHttpResponse(
        statusCode: resp.statusCode,
        body: text,
        headers: _flattenHeaders(resp.headers),
        latencyMs: sw.elapsedMilliseconds,
      );
    } on TranslationError {
      rethrow;
    } on TimeoutException {
      try {
        req?.abort();
      } on Object {
        // Ignore abort errors.
      }
      throw TranslationError(TranslationErrorKind.timeout, timeoutMessage, retryable: true);
    } on HandshakeException catch (e) {
      throw TranslationError(
        TranslationErrorKind.authentication,
        'TLS 握手失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
      );
    } on SocketException catch (e) {
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }
      throw TranslationError(
        TranslationErrorKind.network,
        '网络连接失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } on HttpException catch (e) {
      if (cancelled || (cancelToken != null && cancelToken.isCancelled)) {
        throw const TranslationError(TranslationErrorKind.cancelled, '请求已取消');
      }
      throw TranslationError(
        TranslationErrorKind.network,
        'HTTP 传输异常: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } finally {
      timer.cancel();
      cancelToken?.removeListener(onCancelled);
      unawaited(respSub?.cancel().catchError((Object _) {}));
    }
  }

  @override
  Future<void> warmUp(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 6),
  }) async {
    HttpClientRequest? req;
    try {
      _pinFor(uri);
      req = await _client.openUrl('HEAD', uri).timeout(timeout)
        ..persistentConnection = true;
      headers.forEach(req.headers.set);
      final resp = await req.close().timeout(timeout);
      await resp.drain<void>().timeout(timeout);
    } on Object {
      try {
        req?.abort();
      } on Object {
        // Warm-up is strictly best-effort and never surfaces transport failures.
      }
    }
  }

  @override
  Stream<TranslationSseEvent> postJsonSse(
    Uri uri,
    TranslationJson body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    Duration? idleTimeout,
    TranslationCancelToken? cancelToken,
  }) {
    final output = StreamController<TranslationSseEvent>();
    final sw = Stopwatch();
    HttpClientRequest? request;
    StreamSubscription<Object?>? subscription;
    Timer? deadline;
    Timer? idle;
    const expired = TranslationError(TranslationErrorKind.timeout, '流式翻译请求超时', retryable: true);
    const cancelled = TranslationError(TranslationErrorKind.cancelled, '请求已取消');
    const limit = Duration(seconds: 15);
    final wait = idleTimeout ?? (timeout < limit ? timeout : limit);

    late void Function() cancel;

    void finish([Object? error]) {
      if (output.isClosed) return;
      deadline?.cancel();
      idle?.cancel();
      cancelToken?.removeListener(cancel);
      if (subscription == null) request?.abort();
      unawaited(subscription?.cancel().catchError((Object _) {}));
      if (error != null) {
        output.addError(
          error is TranslationError
              ? error
              : TranslationError(
                  error is HandshakeException ? TranslationErrorKind.authentication : TranslationErrorKind.network,
                  TranslationSyncIsolation.redactDiagnostic(error.toString()),
                  retryable: error is! HandshakeException,
                ),
        );
      }
      unawaited(output.close());
    }

    void resetIdle() {
      idle?.cancel();
      idle = Timer(wait, () => finish(expired));
    }

    Future<void> start() async {
      sw.start();
      deadline = Timer(timeout, () => finish(expired));
      cancelToken?.addListener(cancel);
      if (output.isClosed) return;
      try {
        final pin = _pinFor(uri);
        final bytes = utf8.encode(jsonEncode(body));
        final req = request = await _client.postUrl(uri);
        if (output.isClosed) return req.abort();
        headers.forEach(req.headers.set);
        req
          ..headers.set(HttpHeaders.contentTypeHeader, ContentType.json.value)
          ..headers.set(HttpHeaders.acceptHeader, 'text/event-stream')
          ..contentLength = bytes.length
          ..add(bytes);
        resetIdle();
        final resp = await req.close();
        final mismatch = pin.isNotEmpty && (resp.certificate == null || certificateSha256Hex(resp.certificate!) != pin);
        if (output.isClosed || mismatch) {
          await resp.listen(null).cancel();
          return finish(const TranslationError(TranslationErrorKind.authentication, '服务端 TLS 证书指纹校验失败'));
        }
        resetIdle();
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          final data = BytesBuilder(copy: false);
          final cap = maxResponseBytes.clamp(0, 65536);
          void fail() => finish(
            mapHttpError(
              TranslationHttpResponse(
                statusCode: resp.statusCode,
                headers: _flattenHeaders(resp.headers),
                body: utf8.decode(data.takeBytes(), allowMalformed: true),
              ),
            ),
          );
          subscription = resp.listen(
            (chunk) {
              resetIdle();
              final left = cap - data.length;
              data.add(chunk.length > left ? chunk.sublist(0, left) : chunk);
              if (data.length >= cap) fail();
            },
            onDone: fail,
            onError: finish,
          );
          return;
        }
        var size = 0;
        final chunks = resp.map((chunk) {
          resetIdle();
          size += chunk.length;
          if (size > maxResponseBytes) {
            throw const TranslationError(TranslationErrorKind.protocol, '流式翻译响应超出安全上限');
          }
          return chunk;
        });
        subscription = decodeSse(
          utf8.decoder.bind(chunks),
          clock: sw,
        ).listen(output.add, onDone: finish, onError: finish);
      } on Object catch (e) {
        finish(e);
      }
    }

    cancel = () => finish(cancelled);
    output
      ..onListen = start
      ..onPause = (() => subscription?.pause())
      ..onResume = (() => subscription?.resume())
      ..onCancel = finish;
    return output.stream;
  }

  static Map<String, String> _flattenHeaders(HttpHeaders headers) {
    final map = <String, String>{};
    headers.forEach((name, values) {
      if (values.isNotEmpty) map[name.toLowerCase()] = values.join(', ');
    });
    return map;
  }
}

/// Frames decoded SSE text, including a final unterminated event.
Stream<TranslationSseEvent> decodeSse(Stream<String> text, {Stopwatch? clock}) {
  final data = <String>[];
  var event = '';
  void dispatch(EventSink<TranslationSseEvent> sink) {
    if (data.isNotEmpty) {
      sink.add(TranslationSseEvent(data: data.join('\n'), event: event, elapsedMs: clock?.elapsedMilliseconds ?? 0));
    }
    data.clear();
    event = '';
  }

  return text
      .transform(const LineSplitter())
      .transform(
        StreamTransformer.fromHandlers(
          handleData: (line, sink) {
            if (line.isEmpty) return dispatch(sink);
            final colon = line.indexOf(':');
            if (colon == 0) return;
            final field = colon < 0 ? line : line.substring(0, colon);
            final value = colon < 0 ? '' : line.substring(colon + (line.startsWith(' ', colon + 1) ? 2 : 1));
            if (field == 'data') data.add(value);
            if (field == 'event') event = value;
          },
          handleDone: (sink) {
            dispatch(sink);
            sink.close();
          },
        ),
      );
}

/// Parses Retry-After seconds, HTTP dates and Groq request reset durations.
Duration? parseRetryAfterHeader(Map<String, String> headers, {DateTime? now}) {
  final values = {for (final e in headers.entries) e.key.toLowerCase(): e.value.trim()};
  final retry = values['retry-after'];
  if (retry != null) {
    final seconds = int.tryParse(retry);
    if (seconds != null && seconds >= 0) return Duration(seconds: seconds);
    try {
      final delay = HttpDate.parse(retry).difference(now ?? DateTime.now());
      return delay.isNegative ? Duration.zero : delay;
    } on Exception {
      // Fall through to the provider-specific reset header.
    }
  }
  final reset = values['x-ratelimit-reset-requests'];
  if (reset == null || reset.isEmpty) return null;
  final match = RegExp(r'^(?:(\d+)m)?(?:(\d+(?:\.\d+)?)s)?(?:(\d+)ms)?$').firstMatch(reset);
  if (match == null) return null;
  return Duration(
    minutes: int.tryParse(match[1] ?? '') ?? 0,
    milliseconds: (double.parse(match[2] ?? '0') * 1000).round() + (int.tryParse(match[3] ?? '') ?? 0),
  );
}

/// Maps HTTP error responses into typed [TranslationError] values with redaction before truncation.
TranslationError mapHttpError(TranslationHttpResponse resp) {
  final retryAfter = parseRetryAfterHeader(resp.headers);

  final redactedFull = TranslationSyncIsolation.redactDiagnostic(resp.body);
  final snippet = redactedFull.length > 240 ? '${redactedFull.substring(0, 240)}…' : redactedFull;

  return switch (resp.statusCode) {
    401 => TranslationError(TranslationErrorKind.authentication, '鉴权失败，请检查 API Key 或配对令牌', statusCode: resp.statusCode),
    403 => TranslationError(TranslationErrorKind.permission, '无权访问该模型或接口（或鉴权未通过）', statusCode: resp.statusCode),
    402 || 456 => TranslationError(TranslationErrorKind.quotaExceeded, '账户额度已用尽', statusCode: resp.statusCode),
    429 => TranslationError(
      TranslationErrorKind.rateLimited,
      '请求过于频繁，已触发限流',
      statusCode: resp.statusCode,
      retryAfter: retryAfter,
      retryable: true,
    ),
    408 => TranslationError(TranslationErrorKind.timeout, '服务端响应超时', statusCode: resp.statusCode, retryable: true),
    >= 500 && < 600 => TranslationError(
      TranslationErrorKind.overloaded,
      '翻译服务暂时过载 (${resp.statusCode})',
      retryAfter: retryAfter,
      statusCode: resp.statusCode,
      retryable: true,
    ),
    _ => TranslationError(
      TranslationErrorKind.protocol,
      '服务返回异常 (${resp.statusCode}): $snippet',
      statusCode: resp.statusCode,
    ),
  };
}

/// Safely extracts an integer from untrusted JSON.
int? safeJsonInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.round();
  return null;
}

/// Safely extracts a finite double from untrusted JSON.
double? safeJsonDouble(Object? raw) => raw is num && raw.isFinite ? raw.toDouble() : null;

/// Safely extracts a string from untrusted JSON.
String? safeJsonString(Object? raw) => raw is String ? raw : null;

/// Encodes raw PCM16LE bytes into a RIFF/WAVE container for Whisper chunk uploads.
Uint8List encodePcm16LeToWav(Uint8List pcmBytes, {required int sampleRate, required int channels}) {
  const bitsPerSample = 16;
  final byteRate = sampleRate * channels * (bitsPerSample ~/ 8);
  final blockAlign = channels * (bitsPerSample ~/ 8);
  final dataSize = pcmBytes.length;
  final totalSize = 44 + dataSize;
  final out = Uint8List(totalSize);
  final view = ByteData.sublistView(out);

  out
    ..setRange(0, 4, const [0x52, 0x49, 0x46, 0x46])
    ..setRange(8, 12, const [0x57, 0x41, 0x56, 0x45])
    ..setRange(12, 16, const [0x66, 0x6D, 0x74, 0x20])
    ..setRange(36, 40, const [0x64, 0x61, 0x74, 0x61])
    ..setRange(44, totalSize, pcmBytes);
  view
    ..setUint32(4, 36 + dataSize, Endian.little)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, channels, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, byteRate, Endian.little)
    ..setUint16(32, blockAlign, Endian.little)
    ..setUint16(34, bitsPerSample, Endian.little)
    ..setUint32(40, dataSize, Endian.little);
  return out;
}

/// Joins [baseUri] cleanly with a relative API path such as `/chat/completions`.
Uri joinApiPath(Uri baseUri, String relativePath) {
  final basePath = baseUri.path.endsWith('/') ? baseUri.path.substring(0, baseUri.path.length - 1) : baseUri.path;
  final cleanRel = relativePath.startsWith('/') ? relativePath : '/$relativePath';
  return baseUri.replace(path: '$basePath$cleanRel');
}

/// Returns `true` if [uri] targets local loopback (`127.0.0.1`, `localhost`, `::1`).
bool isLoopbackUri(Uri uri) {
  final h = uri.host.toLowerCase();
  return h == 'localhost' || h == '127.0.0.1' || h == '::1' || h.startsWith('127.');
}
